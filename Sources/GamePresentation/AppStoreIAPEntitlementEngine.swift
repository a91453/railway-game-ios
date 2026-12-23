// Decision 1522, aligned by Decision 1649 (docs/decisions/1649.md) and
// Decision 1656 (docs/decisions/1656.md): the deterministic engine behind
// `AppStoreIAPEntitlementRegistry`. It resolves the five-layer local/Keychain
// free-starter fallback (without relying on a Price Tier 0 App Store
// non-consumable), merges StoreKit transactions (idempotent, order-free,
// signatures filtered, refunds applied), derives what the player owns under
// the single-bundle 1A lineup, guards purchases against charging twice and
// blocks reclaiming refunded regions as free starters, keeps refunded regions'
// existing saves playable and saveable while locking only non-free new games
// (4A, zero save deletion), decides offline play and the Restore Purchases
// result, and runs the sixteen standard cases.
//
// No StoreKit, no clock, no randomness: the caller passes every transaction,
// fallback input and timestamp. Integer arithmetic only.

import Foundation

/// One transaction after every delivery of it was merged.
public struct IAPMergedRecord: Sendable, Equatable, Codable {
    public var key: IAPTransactionKey
    public var product: IAPProduct
    public var state: IAPTransactionState

    public init(key: IAPTransactionKey, product: IAPProduct, state: IAPTransactionState) {
        self.key = key
        self.product = product
        self.state = state
    }
}

public struct IAPMergeResult: Sendable, Equatable, Codable {
    /// Sorted by key.
    public var records: [IAPMergedRecord]
    /// Keys whose every delivery failed verification or was malformed.
    public var rejectedKeyCount: Int
    /// Keys whose verified deliveries named different products: none is trusted.
    public var conflictingKeyCount: Int
}

/// Where a region's ownership comes from; ownership is the union.
public struct IAPRegionOwnership: Sendable, Equatable, Codable {
    public var region: IAPRegion
    public var viaStarter: Bool
    public var viaBundle: Bool

    public var isOwned: Bool { viaStarter || viaBundle }
}

public struct IAPRegionSave: Sendable, Equatable, Codable {
    public var region: IAPRegion
    public var status: IAPSaveStatus
    /// Always `.keepUntouched`.
    public var fileAction: IAPSaveFileAction
}

/// Everything the game reads about purchases, derived from a ledger.
public struct IAPEntitlementSnapshot: Sendable, Equatable, Codable {
    /// In `IAPRegion.allCases` order.
    public var ownedRegions: [IAPRegion]
    public var ownership: [IAPRegionOwnership]
    /// The free starter region in force (five-layer local/Keychain fallback,
    /// falling back to the earliest verified local starter record if present).
    public var starterRegion: IAPRegion?
    /// Which fallback layer supplied `starterRegion` (or `.unselectedFirstLaunch`).
    public var starterSource: IAPStarterRegionSource
    /// Once resolved from any fallback layer or verified starter record, no second free pick.
    public var starterRegionLocked: Bool
    public var bundleActive: Bool
    /// Waiting for a parent, and not otherwise owned: show the hint, keep locked.
    public var pendingProducts: [IAPProduct]
    /// Bought by this Apple Account, then refunded. A family share that ended
    /// is not one (decision 1856): it costs no free pick.
    public var revokedProducts: [IAPProduct]
    /// Every region, in order.
    public var saves: [IAPRegionSave]
    public var rejectedKeyCount: Int
    public var conflictingKeyCount: Int
    /// Verified, non-revoked StoreKit paid purchases (what a restore brings back).
    public var verifiedActiveCount: Int

    /// Regions covered by any revoked/refunded product, in `IAPRegion.allCases` order.
    public var revokedRegions: [IAPRegion] {
        var covered: Set<IAPRegion> = []
        for product in revokedProducts {
            if let region = product.region {
                covered.insert(region)
            } else {
                covered.formUnion(IAPRegion.allCases)
            }
        }
        return IAPRegion.allCases.filter { covered.contains($0) }
    }
}

public struct IAPPurchaseDecision: Sendable, Equatable, Codable {
    public var product: IAPProduct
    public var verdict: IAPPurchaseVerdict
    /// What starting this purchase may charge; 0 whenever it is blocked or free.
    public var chargeMinorUnits: Int64
}

public struct IAPStarterClaimResult: Sendable, Equatable, Codable {
    public var verdict: IAPPurchaseVerdict
    public var ledger: IAPLedger
}

public struct IAPRestoreResult: Sendable, Equatable, Codable {
    public var outcome: IAPRestoreOutcome
    public var ledger: IAPLedger
}

public struct IAPAccessResult: Sendable, Equatable, Codable {
    public var network: IAPNetwork
    public var access: IAPOfflineAccess
    /// Whole days since the last confirmation (0 if the clock went backwards).
    public var elapsedDays: Int64
    /// Every owned region stays playable, online or offline.
    public var playableRegions: [IAPRegion]
    public var ledger: IAPLedger
}

public enum IAPScriptError: Error, Sendable, Equatable {
    case unknownCommand(String)
    case badArguments(String)
}

public enum AppStoreIAPEntitlementEngine {
    // MARK: Five-layer starter fallback

    /// Resolves the free starter region strictly by the five-layer fallback order:
    /// 1. `launcherPreferencesFreeMap`
    /// 2. `keychainFreeMap`
    /// 3. `airRoutesOpenedFirst`
    /// 4. `earliestRealWorldSave`
    /// 5. `unselectedFirstLaunch`
    public static func resolveStarter(from input: IAPStarterFallbackInput) -> IAPStarterResolution {
        if let region = input.launcherPreferencesFreeMap {
            return IAPStarterResolution(region: region, source: .launcherPreferencesFreeMap)
        }
        if let region = input.keychainFreeMap {
            return IAPStarterResolution(region: region, source: .keychainFreeMap)
        }
        if let region = input.airRoutesOpenedFirst {
            return IAPStarterResolution(region: region, source: .airRoutesOpenedFirst)
        }
        if let region = input.earliestRealWorldSave {
            return IAPStarterResolution(region: region, source: .earliestRealWorldSave)
        }
        return IAPStarterResolution(region: nil, source: .unselectedFirstLaunch)
    }

    // MARK: Merge

    /// Merge precedence: the higher rank wins for one key, whatever the
    /// order of delivery, so a merge is a maximum and replays change nothing.
    /// An unverified delivery has the lowest rank and is dropped before the
    /// maximum is taken: a forged revocation cannot revoke either.
    // stateRank:begin
    public static func stateRank(_ state: IAPTransactionState) -> Int {
        switch state {
        case .unverifiedSignatureRejected: return 0
        case .pendingAskToBuy: return 1
        case .verifiedActive: return 2
        case .revokedRefunded: return 3
        }
    }
    // stateRank:end

    public static func merge(_ events: [IAPTransactionEvent]) -> IAPMergeResult {
        var groups: [IAPTransactionKey: [IAPTransactionEvent]] = [:]
        for event in events {
            groups[event.key, default: []].append(event)
        }
        var records: [IAPMergedRecord] = []
        var rejected = 0
        var conflicts = 0
        for key in groups.keys.sorted() {
            let trusted = (groups[key] ?? []).filter {
                $0.state != .unverifiedSignatureRejected && $0.key.isWellFormed && $0.product.isWellFormed
            }
            guard let first = trusted.first else {
                rejected += 1
                continue
            }
            if trusted.contains(where: { $0.product != first.product }) {
                conflicts += 1
                continue
            }
            var state = first.state
            for event in trusted where stateRank(event.state) > stateRank(state) {
                state = event.state
            }
            records.append(IAPMergedRecord(key: key, product: first.product, state: state))
        }
        return IAPMergeResult(records: records, rejectedKeyCount: rejected, conflictingKeyCount: conflicts)
    }

    // MARK: Entitlements

    public static func snapshot(of ledger: IAPLedger) -> IAPEntitlementSnapshot {
        let merged = merge(ledger.events)
        let records = merged.records
        // Decision 1856: a family share that ended was never this account's
        // purchase, so it is no refund and costs no free pick.
        func isEndedFamilyShare(_ record: IAPMergedRecord) -> Bool {
            record.state == .revokedRefunded && record.product.isStoreKitProduct
                && ledger.familySharedOriginalIDs.contains(record.key.originalTransactionID)
        }

        let fallback = resolveStarter(from: ledger.starterFallback)
        let paidStoreKit = records.filter {
            $0.product.isStoreKitProduct && ($0.state == .verifiedActive || $0.state == .revokedRefunded)
                && !isEndedFamilyShare($0)
        }
        let starters = records.filter { $0.product.kind == .starterFreeRegion }
        let effectiveStarterEvent = starters
            .filter { starter in
                guard starter.state == .verifiedActive else { return false }
                return !paidStoreKit.contains { paid in
                    paid.key.purchaseTimestampSec <= starter.key.purchaseTimestampSec
                }
            }
            .min { lhs, rhs in
                if lhs.key.purchaseTimestampSec != rhs.key.purchaseTimestampSec {
                    return lhs.key.purchaseTimestampSec < rhs.key.purchaseTimestampSec
                }
                return lhs.key.originalTransactionID < rhs.key.originalTransactionID
            }
        let starterRegion: IAPRegion?
        let starterSource: IAPStarterRegionSource
        if let region = fallback.region {
            starterRegion = region
            starterSource = fallback.source
        } else if let region = effectiveStarterEvent?.product.region {
            starterRegion = region
            starterSource = .keychainFreeMap
        } else {
            starterRegion = nil
            starterSource = .unselectedFirstLaunch
        }
        let starterLocked = fallback.isLocked
            || effectiveStarterEvent != nil
            || starters.contains { $0.state == .revokedRefunded }

        let active = records.filter { $0.state == .verifiedActive }
        let activeStoreKit = active.filter { $0.product.isStoreKitProduct }
        let bundleActive = activeStoreKit.contains { $0.product.kind == .allRegionsBundle }

        let ownership = IAPRegion.allCases.map { region in
            IAPRegionOwnership(
                region: region,
                viaStarter: starterRegion == region,
                viaBundle: bundleActive
            )
        }
        let owned = ownership.filter(\.isOwned).map(\.region)
        let ownedSet = Set(owned)

        let withdrawnRecords = records.filter { $0.state == .revokedRefunded }
        let revokedRecords = withdrawnRecords.filter { !isEndedFamilyShare($0) }
        // Refunded or no longer shared, what was played goes on (4A).
        var withdrawnRegions: Set<IAPRegion> = []
        for record in withdrawnRecords {
            if let region = record.product.region {
                withdrawnRegions.insert(region)
            } else {
                withdrawnRegions.formUnion(IAPRegion.allCases)
            }
        }
        let saves = IAPRegion.allCases.map { region -> IAPRegionSave in
            let status: IAPSaveStatus
            if ownedSet.contains(region) {
                status = .playable
            } else if withdrawnRegions.contains(region) {
                status = .existingSavePlayableNewGameLocked
            } else {
                status = .notOwned
            }
            return IAPRegionSave(region: region, status: status, fileAction: .keepUntouched)
        }

        let pending = records
            .filter { $0.state == .pendingAskToBuy }
            .map(\.product)
            .filter { !isOwned($0, owned: ownedSet) }
        return IAPEntitlementSnapshot(
            ownedRegions: owned,
            ownership: ownership,
            starterRegion: starterRegion,
            starterSource: starterSource,
            starterRegionLocked: starterLocked,
            bundleActive: bundleActive,
            pendingProducts: sortedUnique(pending),
            revokedProducts: sortedUnique(revokedRecords.map(\.product)),
            saves: saves,
            rejectedKeyCount: merged.rejectedKeyCount,
            conflictingKeyCount: merged.conflictingKeyCount,
            verifiedActiveCount: activeStoreKit.count
        )
    }

    /// A starter is owned when its region is; the bundle when all launch regions are.
    static func isOwned(_ product: IAPProduct, owned: Set<IAPRegion>) -> Bool {
        if let region = product.region { return owned.contains(region) }
        return owned.count == IAPRegion.allCases.count
    }

    static func sortedUnique(_ products: [IAPProduct]) -> [IAPProduct] {
        Array(Set(products)).sorted { $0.sortIndex < $1.sortIndex }
    }

    // MARK: Purchase guard

    /// Decided before StoreKit is asked to charge anything.
    public static func evaluatePurchase(_ product: IAPProduct, ledger: IAPLedger) -> IAPPurchaseDecision {
        let snap = snapshot(of: ledger)
        let owned = Set(snap.ownedRegions)
        func blocked(_ verdict: IAPPurchaseVerdict) -> IAPPurchaseDecision {
            IAPPurchaseDecision(product: product, verdict: verdict, chargeMinorUnits: 0)
        }
        guard product.isWellFormed, product.isStoreKitProduct else { return blocked(.notPurchasable) }
        if isOwned(product, owned: owned) { return blocked(.alreadyOwnedBlocked) }
        if snap.pendingProducts.contains(product) { return blocked(.awaitingApprovalBlocked) }
        return IAPPurchaseDecision(
            product: product,
            verdict: .allowedPurchase,
            chargeMinorUnits: AppStoreIAPEntitlementRegistry.allRegionsBundlePriceMinorUnits
        )
    }

    /// The free first region (aligned to IAP-0 / 107 / Decision 1649 §5 /
    /// Decision 1656). Already owned: blocked (free pick not spent). Previously
    /// covered by a refunded/revoked grant (including a refunded all-regions
    /// bundle): blocked with `.refundedRegionNotEligible` (matching
    /// `AppStoreStoreKitFamilyRevocationEngine.pickGate`); a family share that
    /// ended blocks nothing (decision 1856). Already
    /// chosen/resolved via any fallback layer: blocked. Otherwise written to
    /// Layer 1 (`launcherPreferencesFreeMap`) and Layer 2 (`keychainFreeMap`),
    /// never creating a Price Tier 0 StoreKit transaction.
    public static func claimStarter(_ region: IAPRegion, ledger: IAPLedger) -> IAPStarterClaimResult {
        let snap = snapshot(of: ledger)
        if snap.ownedRegions.contains(region) {
            return IAPStarterClaimResult(verdict: .alreadyOwnedBlocked, ledger: ledger)
        }
        if snap.revokedRegions.contains(region) {
            return IAPStarterClaimResult(verdict: .refundedRegionNotEligible, ledger: ledger)
        }
        if snap.starterRegionLocked {
            return IAPStarterClaimResult(verdict: .starterAlreadyLockedBlocked, ledger: ledger)
        }
        var updated = ledger
        updated.starterFallback.launcherPreferencesFreeMap = region
        updated.starterFallback.keychainFreeMap = region
        return IAPStarterClaimResult(verdict: .allowedFreeClaim, ledger: updated)
    }

    // MARK: Restore and offline

    /// Offline: nothing is cleared. Online: StoreKit's transactions join the
    /// cache, and N counts verified, non-revoked StoreKit paid purchases
    /// (`allRegionsBundle`); free starter picks are never StoreKit transactions.
    public static func restorePurchases(
        ledger: IAPLedger,
        network: IAPNetwork,
        fetched: [IAPTransactionEvent],
        nowSec: Int64
    ) -> IAPRestoreResult {
        guard network == .online else {
            return IAPRestoreResult(outcome: .networkUnavailableKeptLocalCache, ledger: ledger)
        }
        let restored = merge(fetched).records.filter {
            $0.state == .verifiedActive && $0.product.isStoreKitProduct
        }.count
        var updated = ledger
        updated.events.append(contentsOf: fetched)
        updated.lastVerifiedAtUnixSec = max(ledger.lastVerifiedAtUnixSec, nowSec)
        return IAPRestoreResult(outcome: restored > 0 ? .restoredCount(restored) : .noPurchasesFound, ledger: updated)
    }

    /// Owned regions stay playable in every branch; only the label changes.
    public static func evaluateAccess(ledger: IAPLedger, network: IAPNetwork, nowSec: Int64) -> IAPAccessResult {
        let (difference, overflow) = nowSec.subtractingReportingOverflow(ledger.lastVerifiedAtUnixSec)
        let elapsed: Int64
        if overflow {
            elapsed = nowSec < ledger.lastVerifiedAtUnixSec ? 0 : Int64.max
        } else {
            elapsed = max(0, difference)
        }
        let days = elapsed / AppStoreIAPEntitlementRegistry.secondsPerDay
        let regions = snapshot(of: ledger).ownedRegions
        switch network {
        case .online:
            var updated = ledger
            updated.lastVerifiedAtUnixSec = max(ledger.lastVerifiedAtUnixSec, nowSec)
            return IAPAccessResult(network: network, access: .verifiedOnline, elapsedDays: days, playableRegions: regions, ledger: updated)
        case .offline:
            let access: IAPOfflineAccess = elapsed <= AppStoreIAPEntitlementRegistry.offlineGraceSeconds
                ? .cachedPlayable
                : .cachedPlayableReverifyWhenOnline
            return IAPAccessResult(network: network, access: access, elapsedDays: days, playableRegions: regions, ledger: ledger)
        }
    }

    // MARK: Standard cases

    static func list(_ items: [String]) -> String {
        items.isEmpty ? "-" : items.joined(separator: ",")
    }

    /// The one-line form the standard cases pin.
    public static func format(_ snap: IAPEntitlementSnapshot) -> String {
        let saves = snap.saves.filter { $0.status != .notOwned }.map { "\($0.region.rawValue):\($0.status.rawValue)" }
        return "snap owned=\(list(snap.ownedRegions.map(\.rawValue)))"
            + " starter=\(snap.starterRegion?.rawValue ?? "-")"
            + " source=\(snap.starterSource.rawValue)"
            + " locked=\(snap.starterRegionLocked ? 1 : 0)"
            + " bundle=\(snap.bundleActive ? 1 : 0)"
            + " pending=\(list(snap.pendingProducts.map(\.key)))"
            + " revoked=\(list(snap.revokedProducts.map(\.key)))"
            + " saves=\(list(saves))"
            + " rejected=\(snap.rejectedKeyCount)"
            + " conflicts=\(snap.conflictingKeyCount)"
    }

    public static func format(_ decision: IAPPurchaseDecision) -> String {
        "buy \(decision.product.key)=\(decision.verdict.rawValue) charge=\(decision.chargeMinorUnits)"
    }

    public static func format(_ result: IAPAccessResult) -> String {
        "\(result.network.rawValue)=\(result.access.rawValue) days=\(result.elapsedDays) regions=\(list(result.playableRegions.map(\.rawValue)))"
    }

    /// Runs a standard-case script (commands split by ";"):
    /// `ev ID SEC PRODUCT STATE`, `fetch ID SEC PRODUCT STATE`, `verified SEC`,
    /// `fallback prefs|keychain|airroute|save REGION`, `claim REGION`,
    /// `buy PRODUCT`, `restore online|offline SEC`, `access online|offline SEC`,
    /// `replay`, `snap`.
    public static func run(caseID: String, script: String) throws -> String {
        var ledger = IAPLedger()
        var fetched: [IAPTransactionEvent] = []
        var output: [String] = [caseID]
        for command in script.split(separator: ";") {
            let words = command.split(separator: " ").map(String.init)
            guard let verb = words.first else { continue }
            let args = Array(words.dropFirst())
            switch verb {
            case "ev", "fetch":
                guard args.count == 4,
                      let id = Int64(args[0]), let sec = Int64(args[1]),
                      let product = IAPProduct(key: args[2]),
                      let state = IAPTransactionState(rawValue: args[3]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                let event = IAPTransactionEvent(id: id, at: sec, product, state)
                if verb == "ev" { ledger.events.append(event) } else { fetched.append(event) }
            case "verified":
                guard args.count == 1, let sec = Int64(args[0]) else { throw IAPScriptError.badArguments(String(command)) }
                ledger.lastVerifiedAtUnixSec = sec
            case "fallback":
                guard args.count == 2, let region = IAPRegion(rawValue: args[1]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                switch args[0] {
                case "prefs": ledger.starterFallback.launcherPreferencesFreeMap = region
                case "keychain": ledger.starterFallback.keychainFreeMap = region
                case "airroute": ledger.starterFallback.airRoutesOpenedFirst = region
                case "save": ledger.starterFallback.earliestRealWorldSave = region
                default: throw IAPScriptError.badArguments(String(command))
                }
            case "claim":
                guard args.count == 1, let region = IAPRegion(rawValue: args[0]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                let result = claimStarter(region, ledger: ledger)
                ledger = result.ledger
                output.append("claim \(region.rawValue)=\(result.verdict.rawValue)")
            case "buy":
                guard args.count == 1, let product = IAPProduct(key: args[0]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                output.append(format(evaluatePurchase(product, ledger: ledger)))
            case "restore":
                guard args.count == 2, let network = IAPNetwork(rawValue: args[0]), let sec = Int64(args[1]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                let result = restorePurchases(ledger: ledger, network: network, fetched: fetched, nowSec: sec)
                ledger = result.ledger
                fetched = []
                output.append("restore=\(result.outcome.label)")
            case "access":
                guard args.count == 2, let network = IAPNetwork(rawValue: args[0]), let sec = Int64(args[1]) else {
                    throw IAPScriptError.badArguments(String(command))
                }
                let result = evaluateAccess(ledger: ledger, network: network, nowSec: sec)
                ledger = result.ledger
                output.append(format(result))
            case "replay":
                guard args.isEmpty else { throw IAPScriptError.badArguments(String(command)) }
                let before = snapshot(of: ledger)
                ledger.events += ledger.events.reversed()
                output.append(snapshot(of: ledger) == before ? "replay=stable" : "replay=diverged")
            case "snap":
                guard args.isEmpty else { throw IAPScriptError.badArguments(String(command)) }
                output.append(format(snapshot(of: ledger)))
            default:
                throw IAPScriptError.unknownCommand(verb)
            }
        }
        return output.joined(separator: "|")
    }

    /// Every standard case's output, in registry order.
    public static func standardCaseLines() throws -> [String] {
        try AppStoreIAPEntitlementRegistry.standardCases.map { try run(caseID: $0.id, script: $0.script) }
    }

    /// FNV-1a 64 over UTF-8 bytes.
    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// The ids of standard cases whose output differs from `expected` (empty: all match).
    public static func selfCheck() -> [String] {
        AppStoreIAPEntitlementRegistry.standardCases.compactMap { item in
            let line = try? run(caseID: item.id, script: item.script)
            return line == item.expected ? nil : item.id
        }
    }
}
