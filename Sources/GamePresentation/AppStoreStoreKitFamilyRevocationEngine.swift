// Decision 1569, aligned by Decision 1649 (docs/decisions/1649.md): the
// deterministic, integer-only engine of the StoreKit 2 family sharing,
// local/Keychain free-pick sync and IAP-0 option 4A revocation preservation
// contract. Every answer is derived from a `StoreKitFamilyRevocationLedger`
// alone: deliveries are validated, merged by transaction (idempotent, order
// independent), filtered to the signed-in account, and turned into a snapshot
// that never deletes a save and keeps existing saves readable, playable and
// saveable while locking only new games in non-free regions.
//
// `tools/ui-checks/appstore_storekit_family_revocation_audit.py` is an
// independent Python copy of these rules; the sixteen standard cases must
// print the same lines in both.

import Foundation

/// A malformed standard-case script (never a player-facing error).
public enum StoreKitFamilyRevocationScriptError: Error, Sendable, Equatable, Hashable {
    case unknownCommand(String)
    case wrongArgumentCount(String)
    case notAnInteger(String)
    case unknownToken(String)
    case unknownCase(String)
}

/// Deliveries after validation and merging.
public struct StoreKitFamilyRevocationMergeResult: Sendable, Equatable, Hashable {
    /// One merged grant per trusted transaction ID (earliest verification kept).
    public var grants: [String: StoreKitFamilyRevocationGrant]
    /// The winning revocation per transaction ID: earliest time, then reason order.
    public var revocations: [String: StoreKitFamilyRevocationRevocation]
    /// Sorted by id, then reason.
    public var rejected: [StoreKitFamilyRevocationRejectedRecord]
}

public enum AppStoreStoreKitFamilyRevocationEngine: Sendable {
    public typealias Region = StoreKitFamilyRevocationRegion
    public typealias Origin = StoreKitFamilyRevocationOrigin
    public typealias Scope = StoreKitFamilyRevocationScope
    public typealias Grant = StoreKitFamilyRevocationGrant
    public typealias Revocation = StoreKitFamilyRevocationRevocation
    public typealias Ledger = StoreKitFamilyRevocationLedger
    public typealias Snapshot = StoreKitFamilyRevocationSnapshot
    typealias Spec = AppStoreStoreKitFamilyRevocationSpec

    static let blankToken = "<blank>"

    // MARK: - Validation and merging

    static func isBlank(_ text: String) -> Bool {
        text.allSatisfy { character in character == " " }
    }

    static func shownID(_ transactionID: String) -> String {
        isBlank(transactionID) ? blankToken : transactionID
    }

    /// Why a delivery is not trusted, or nil.
    public static func validate(_ grant: Grant) -> StoreKitFamilyRevocationRejection? {
        if isBlank(grant.transactionID) { return .emptyTransactionID }
        if isBlank(grant.accountToken) { return .emptyAccountToken }
        if grant.purchasedAtSec < 0 || grant.verifiedAtSec < 0 { return .negativeTimestamp }
        if grant.verifiedAtSec < grant.purchasedAtSec { return .verifiedBeforePurchase }
        switch (grant.origin, grant.scope) {
        case (.freeStarterPick, .allRegions), (.bundleAllRegions, .region), (.familyShared, .region):
            return .scopeMismatch
        default:
            return nil
        }
    }

    static func sameTransaction(_ left: Grant, _ right: Grant) -> Bool {
        left.accountToken == right.accountToken && left.origin == right.origin && left.scope == right.scope
            && left.purchasedAtSec == right.purchasedAtSec && left.deviceID == right.deviceID
    }

    static func reasonIndex(_ reason: StoreKitFamilyRevocationReason) -> Int {
        StoreKitFamilyRevocationReason.allCases.firstIndex(of: reason) ?? 0
    }

    /// Validates every delivery, merges repeats of one transaction and keeps the
    /// earliest revocation. The result does not depend on delivery order.
    public static func merge(grants: [Grant], revocations: [Revocation]) -> StoreKitFamilyRevocationMergeResult {
        var rejected: [StoreKitFamilyRevocationRejectedRecord] = []
        var groups: [String: [Grant]] = [:]
        for grant in grants {
            if let reason = validate(grant) {
                rejected.append(StoreKitFamilyRevocationRejectedRecord(id: shownID(grant.transactionID), reason: reason))
            } else {
                groups[grant.transactionID, default: []].append(grant)
            }
        }
        var merged: [String: Grant] = [:]
        for transactionID in groups.keys.sorted() {
            let items = groups[transactionID] ?? []
            guard let first = items.first else { continue }
            if items.contains(where: { item in !sameTransaction(item, first) }) {
                rejected.append(StoreKitFamilyRevocationRejectedRecord(id: transactionID, reason: .conflictingDuplicate))
                continue
            }
            var grant = first
            grant.verifiedAtSec = items.map { item in item.verifiedAtSec }.min() ?? first.verifiedAtSec
            merged[transactionID] = grant
        }
        var winning: [String: Revocation] = [:]
        for revocation in revocations {
            let id = "revoke." + shownID(revocation.transactionID)
            if isBlank(revocation.transactionID) {
                rejected.append(StoreKitFamilyRevocationRejectedRecord(id: id, reason: .emptyTransactionID))
            } else if revocation.revokedAtSec < 0 {
                rejected.append(StoreKitFamilyRevocationRejectedRecord(id: id, reason: .negativeTimestamp))
            } else if let grant = merged[revocation.transactionID] {
                if revocation.revokedAtSec < grant.purchasedAtSec {
                    rejected.append(StoreKitFamilyRevocationRejectedRecord(id: id, reason: .revocationBeforePurchase))
                } else if let current = winning[revocation.transactionID] {
                    let candidate = (revocation.revokedAtSec, reasonIndex(revocation.reason))
                    let held = (current.revokedAtSec, reasonIndex(current.reason))
                    if candidate < held { winning[revocation.transactionID] = revocation }
                } else {
                    winning[revocation.transactionID] = revocation
                }
            } else {
                rejected.append(StoreKitFamilyRevocationRejectedRecord(id: id, reason: .unknownTransaction))
            }
        }
        rejected.sort { left, right in
            left.id != right.id ? left.id < right.id : left.reason.rawValue < right.reason.rawValue
        }
        return StoreKitFamilyRevocationMergeResult(grants: merged, revocations: winning, rejected: rejected)
    }

    // MARK: - Snapshot

    /// The merged view of one ledger with the helpers every rule shares.
    struct LedgerView {
        let merged: StoreKitFamilyRevocationMergeResult
        let now: Int64
        let account: String
        /// The signed-in account's trusted grants, sorted by transaction ID.
        let current: [Grant]

        init(_ ledger: Ledger) {
            merged = AppStoreStoreKitFamilyRevocationEngine.merge(grants: ledger.grants, revocations: ledger.revocations)
            now = ledger.effectiveNowSec
            account = ledger.accountToken
            let all = merged.grants
            current = all.keys.sorted().compactMap { key in all[key] }.filter { grant in
                grant.accountToken == ledger.accountToken
            }
        }

        func isRevoked(_ grant: Grant) -> Bool { merged.revocations[grant.transactionID] != nil }

        func revokedAt(_ grant: Grant) -> Int64? { merged.revocations[grant.transactionID]?.revokedAtSec }

        var paid: [Grant] { current.filter { grant in grant.origin.isOwnPaid } }

        /// Paid by this account at or before `time`, refunded or not.
        func everPaid(_ region: Region, at time: Int64) -> Bool {
            paid.contains { grant in grant.scope.covers(region) && grant.verifiedAtSec <= time }
        }

        /// Paid by this account and not yet revoked at `time`.
        func activePaid(_ region: Region, at time: Int64) -> Bool {
            paid.contains { grant in
                guard grant.scope.covers(region), grant.verifiedAtSec <= time else { return false }
                guard let revoked = revokedAt(grant) else { return true }
                return time < revoked
            }
        }

        /// Paid by this account and not revoked at all.
        func activePaidNow(_ region: Region) -> Bool {
            paid.contains { grant in grant.scope.covers(region) && !isRevoked(grant) }
        }
    }

    static func region(of grant: Grant) -> Region? {
        if case .region(let region) = grant.scope { return region }
        return nil
    }

    static func precedes(_ left: Grant, _ right: Grant) -> Bool {
        if left.verifiedAtSec != right.verifiedAtSec { return left.verifiedAtSec < right.verifiedAtSec }
        if left.deviceID != right.deviceID { return left.deviceID < right.deviceID }
        return left.transactionID < right.transactionID
    }

    /// Resolves every device's local/Keychain free picks: the earliest verified
    /// pick holds the slot; a pick of a region already paid is released; a
    /// holder whose region became paid is released while paid and returns if
    /// the bundle is later refunded (preserving the original starter pick).
    static func resolvePicks(_ view: LedgerView) -> (holder: Grant?, records: [StoreKitFamilyRevocationPickRecord]) {
        let picks = view.current.filter { grant in grant.origin == .freeStarterPick && !view.isRevoked(grant) }
            .sorted(by: precedes)
        var verdicts: [String: StoreKitFamilyRevocationPickVerdict] = [:]
        var holder: Grant?
        for pick in picks {
            guard let region = Self.region(of: pick) else { continue }
            if view.everPaid(region, at: pick.verifiedAtSec) {
                verdicts[pick.transactionID] = .released
                continue
            }
            if let held = holder, let heldRegion = Self.region(of: held) {
                if view.activePaid(heldRegion, at: pick.verifiedAtSec) {
                    verdicts[held.transactionID] = .released
                    holder = pick
                    verdicts[pick.transactionID] = .winner
                } else if pick.verifiedAtSec - held.verifiedAtSec <= Spec.freePickConflictWindowSec {
                    verdicts[pick.transactionID] = .concurrentLost
                } else {
                    verdicts[pick.transactionID] = .lateDuplicate
                }
            } else {
                holder = pick
                verdicts[pick.transactionID] = .winner
            }
        }
        if let held = holder, let heldRegion = Self.region(of: held), view.activePaidNow(heldRegion) {
            verdicts[held.transactionID] = .released
            holder = nil
        }
        let records = picks.compactMap { pick -> StoreKitFamilyRevocationPickRecord? in
            guard let region = Self.region(of: pick), let verdict = verdicts[pick.transactionID] else { return nil }
            return StoreKitFamilyRevocationPickRecord(
                transactionID: pick.transactionID, region: region, deviceID: pick.deviceID,
                verifiedAtSec: pick.verifiedAtSec, verdict: verdict
            )
        }
        return (holder, records)
    }

    /// What the player has now. Pure: the same ledger always gives the same snapshot.
    public static func snapshot(of ledger: Ledger) -> Snapshot {
        let view = LedgerView(ledger)
        let (holder, picks) = resolvePicks(view)
        let holderRegion = holder.flatMap { grant in Self.region(of: grant) }
        let active = view.current.filter { grant in !view.isRevoked(grant) }

        var regions: [StoreKitFamilyRevocationRegionState] = []
        for region in Region.allCases {
            var granted = Set(active.filter { grant in
                grant.origin != .freeStarterPick && grant.scope.covers(region)
            }.map { grant in grant.origin })
            if holderRegion == region { granted.insert(.freeStarterPick) }
            let origins = Origin.allCases.filter { origin in granted.contains(origin) }
            let status: StoreKitFamilyRevocationRegionStatus
            if !origins.isEmpty {
                status = .playable
            } else if ledger.savesWithContent.contains(region) {
                status = .existingSavePlayableNewGameLocked
            } else {
                status = .locked
            }
            let notice = status != .playable && view.current.contains { grant in
                guard grant.origin != .freeStarterPick, grant.scope.covers(region),
                      let revoked = view.revokedAt(grant) else { return false }
                return view.now - revoked < Spec.familyExitCooldownSec
            }
            regions.append(StoreKitFamilyRevocationRegionState(
                region: region, status: status, origins: origins, revocationNoticeWindowActive: notice
            ))
        }

        let asks = ledger.asks.filter { ask in ask.accountToken == ledger.accountToken }.sorted { left, right in
            left.submittedAtSec != right.submittedAtSec
                ? left.submittedAtSec < right.submittedAtSec : left.scope.token < right.scope.token
        }.map { ask -> StoreKitFamilyRevocationAskRecord in
            let approved = active.contains { grant in
                guard grant.origin.isOwnPaid, grant.verifiedAtSec >= ask.submittedAtSec else { return false }
                switch ask.scope {
                case .allRegions: return grant.scope == .allRegions
                case .region(let region): return grant.scope.covers(region)
                }
            }
            let state: StoreKitFamilyRevocationAskState
            if approved {
                state = .approved
            } else if view.now - ask.submittedAtSec < Spec.askToBuyHoldWindowSec {
                state = .awaitingParent
            } else {
                state = .expired
            }
            return StoreKitFamilyRevocationAskRecord(scope: ask.scope, submittedAtSec: ask.submittedAtSec, state: state)
        }

        let revoked = view.merged.revocations.keys.sorted().compactMap { key -> StoreKitFamilyRevocationRevokedRecord? in
            guard let revocation = view.merged.revocations[key], let grant = view.merged.grants[key],
                  grant.accountToken == ledger.accountToken else { return nil }
            return StoreKitFamilyRevocationRevokedRecord(
                transactionID: key, reason: revocation.reason, revokedAtSec: revocation.revokedAtSec
            )
        }
        let isolated = view.merged.grants.values.filter { grant in grant.accountToken != ledger.accountToken }.count

        return Snapshot(
            nowSec: view.now, accountToken: ledger.accountToken, regions: regions, pickHolder: holderRegion,
            picks: picks, asks: asks, revoked: revoked, rejected: view.merged.rejected,
            isolatedTransactionCount: isolated
        )
    }

    // MARK: - Gates

    /// Before asking StoreKit to buy (IAP-0 option 1A). Single-region packs
    /// are not offered. The all-regions bundle is not sold again when already
    /// granted by own purchase or family sharing; a promotion or TestFlight
    /// grant does not block purchasing; an active Ask to Buy is not asked twice.
    public static func purchaseGate(for scope: Scope, in ledger: Ledger) -> StoreKitFamilyRevocationPurchaseGate {
        guard case .allRegions = scope else {
            return .singleRegionPackNotOffered
        }
        let snapshot = Self.snapshot(of: ledger)
        let strong: Set<Origin> = [.bundleAllRegions, .familyShared]
        if snapshot.regions.allSatisfy({ entry in !strong.isDisjoint(with: entry.origins) }) {
            return .alreadyEntitled
        }
        if snapshot.asks.contains(where: { ask in ask.scope == .allRegions && ask.state == .awaitingParent }) {
            return .awaitingParentBlocked
        }
        return .allowed
    }

    /// Before choosing the free region now.
    public static func pickGate(for region: Region, in ledger: Ledger) -> StoreKitFamilyRevocationPickGate {
        let snapshot = Self.snapshot(of: ledger)
        if snapshot.state(of: region)?.primaryOrigin != nil { return .alreadyEntitled }
        if LedgerView(ledger).everPaid(region, at: ledger.effectiveNowSec) { return .refundedRegionNotEligible }
        if snapshot.pickHolder != nil { return .slotLocked }
        return .allowed
    }

    /// What the player is told after StoreKit answers a purchase.
    public static func notice(for outcome: StoreKitFamilyRevocationPurchaseOutcome) -> StoreKitFamilyRevocationNotice {
        switch outcome {
        case .success: return .unlocked
        case .pending: return .awaitingParentApproval
        case .userCancelled: return .none
        case .failed: return .retryLater
        }
    }

    // MARK: - Ledger changes

    /// Moves time forward only; a negative input is refused and changes nothing.
    public static func advance(_ ledger: Ledger, to nowSec: Int64) -> (Ledger, StoreKitFamilyRevocationRejection?) {
        guard nowSec >= 0 else { return (ledger, .negativeTimestamp) }
        var next = ledger
        next.effectiveNowSec = max(ledger.effectiveNowSec, nowSec)
        return (next, nil)
    }

    /// Sends an Ask to Buy request when the purchase gate allows it.
    public static func submitAsk(_ ledger: Ledger, scope: Scope) -> (Ledger, StoreKitFamilyRevocationPurchaseGate) {
        let gate = purchaseGate(for: scope, in: ledger)
        guard gate == .allowed else { return (ledger, gate) }
        var next = ledger
        next.asks.append(StoreKitFamilyRevocationAskRequest(
            accountToken: ledger.accountToken, scope: scope, submittedAtSec: ledger.effectiveNowSec
        ))
        return (next, gate)
    }

    /// Records this device's local/Keychain free pick when the pick gate allows it.
    public static func pickFree(_ ledger: Ledger, region: Region, deviceID: String) -> (Ledger, StoreKitFamilyRevocationPickGate) {
        let gate = pickGate(for: region, in: ledger)
        guard gate == .allowed else { return (ledger, gate) }
        var next = ledger
        let now = ledger.effectiveNowSec
        next.grants.append(Grant(
            transactionID: "pick.\(deviceID).\(now)", accountToken: ledger.accountToken, origin: .freeStarterPick,
            scope: .region(region), purchasedAtSec: now, verifiedAtSec: now, deviceID: deviceID
        ))
        return (next, gate)
    }

    static func reversed(_ ledger: Ledger) -> Ledger {
        var other = ledger
        other.grants.reverse()
        other.revocations.reverse()
        other.asks.reverse()
        return other
    }

    // MARK: - Invariants

    /// Every exactMath and 4A rule a snapshot must satisfy; empty when it does.
    public static func invariantViolations(of snapshot: Snapshot, ledger: Ledger) -> [String] {
        var found: [String] = []
        let view = LedgerView(ledger)
        let freeShown = snapshot.regions.filter { entry in entry.primaryOrigin == .freeStarterPick }
        if freeShown.count > 1 { found.append("singleFreeHolder") }
        if let shown = freeShown.first, shown.region != snapshot.pickHolder { found.append("holderMismatch") }
        for entry in snapshot.regions {
            if view.activePaidNow(entry.region),
               entry.status != .playable || entry.origins.contains(.freeStarterPick) {
                found.append("paidRegionNeverRevertsToFree:\(entry.region.rawValue)")
            }
            if ledger.savesWithContent.contains(entry.region) {
                let canContinue = entry.status.canOpenSave && entry.status.canOperateExistingLines
                    && entry.status.canSaveExistingGame && entry.status.canBuyNewLine
                    && entry.status.canBuyNewTrain && entry.status.canExpandNetwork
                if entry.status == .locked || !canContinue {
                    found.append("saveFilesNeverDeleted:\(entry.region.rawValue)")
                }
            }
            if entry.status == .existingSavePlayableNewGameLocked {
                if !ledger.savesWithContent.contains(entry.region) || entry.status.canStartNewGame {
                    found.append("existingSaveStatusMismatch:\(entry.region.rawValue)")
                }
            }
            if (entry.status == .playable) == entry.origins.isEmpty { found.append("entitlementUnion:\(entry.region.rawValue)") }
            if entry.status.canStartNewGame != (entry.status == .playable) {
                found.append("newGameGateMismatch:\(entry.region.rawValue)")
            }
            if entry.revocationNoticeWindowActive, entry.status == .playable {
                found.append("noticeOnPlayable:\(entry.region.rawValue)")
            }
        }
        let union = Set(view.current.filter { grant in grant.origin != .freeStarterPick && !view.isRevoked(grant) }
            .flatMap { grant in Region.allCases.filter { region in grant.scope.covers(region) } })
            .union(snapshot.pickHolder.map { region in [region] } ?? [])
        let playable = Set(snapshot.regions.filter { entry in entry.status == .playable }.map { entry in entry.region })
        if union != playable { found.append("entitlementUnion") }
        if snapshot.nowSec != ledger.effectiveNowSec || snapshot.nowSec < 0 { found.append("monotonicEffectiveTime") }
        if snapshot.saveFilesDeletedByEngine != 0 { found.append("saveFilesDeletedByEngine") }
        if snapshot != Self.snapshot(of: reversed(ledger)) { found.append("orderIndependence") }
        return found
    }

    // MARK: - Printed lines

    static func joined(_ items: [String]) -> String {
        items.isEmpty ? "-" : items.joined(separator: ",")
    }

    /// The one-line form the standard cases pin.
    public static func format(_ snapshot: Snapshot) -> String {
        let regions = snapshot.regions
        let parts = [
            "snap",
            "now=\(snapshot.nowSec)",
            "acct=\(snapshot.accountToken)",
            "play=" + joined(regions.filter { entry in entry.status == .playable }.map { entry in
                "\(entry.region.rawValue)/\(entry.primaryOrigin?.rawValue ?? "-")"
            }),
            "existingSave=" + joined(regions.filter { entry in entry.status == .existingSavePlayableNewGameLocked }.map { entry in
                entry.region.rawValue
            }),
            "notice=" + joined(regions.filter { entry in entry.revocationNoticeWindowActive }.map { entry in entry.region.rawValue }),
            "pick=" + (snapshot.pickHolder.map { region in "held:" + region.rawValue } ?? "open"),
            "picks=" + joined(snapshot.picks.map { record in "\(record.transactionID):\(record.verdict.rawValue)" }),
            "asks=" + joined(snapshot.asks.map { record in "\(record.scope.token):\(record.state.rawValue)" }),
            "revoked=" + joined(snapshot.revoked.map { record in "\(record.transactionID):\(record.reason.rawValue)" }),
            "rejected=" + joined(snapshot.rejected.map { record in "\(record.id):\(record.reason.rawValue)" }),
            "isolated=\(snapshot.isolatedTransactionCount)",
            "deleted=\(snapshot.saveFilesDeletedByEngine)",
        ]
        return parts.joined(separator: " ")
    }

    // MARK: - Scripts

    static func integer(_ token: String) throws -> Int64 {
        let digits = token.hasPrefix("-") ? String(token.dropFirst()) : token
        guard !digits.isEmpty, digits.allSatisfy({ character in character >= "0" && character <= "9" }),
              let value = Int64(token) else {
            throw StoreKitFamilyRevocationScriptError.notAnInteger(token)
        }
        return value
    }

    static func regionToken(_ token: String) throws -> Region {
        guard let region = Region(rawValue: token) else { throw StoreKitFamilyRevocationScriptError.unknownToken(token) }
        return region
    }

    static func scopeToken(_ token: String) throws -> Scope {
        guard let scope = Scope(token: token) else { throw StoreKitFamilyRevocationScriptError.unknownToken(token) }
        return scope
    }

    static func text(_ token: String) -> String { token == blankToken ? "" : token }

    static let arity: [String: Int] = [
        "acct": 1, "now": 1, "grant": 7, "revoke": 3, "save": 1, "ask": 1, "buy": 1, "pick": 2,
        "outcome": 1, "snap": 0, "replay": 0,
    ]

    /// Runs one script and returns the ledger after every command.
    public static func ledgers(afterEachCommandOf script: String) throws -> [Ledger] {
        try execute(script).ledgers
    }

    /// Runs one standard-case script: `caseID|output|output…`.
    public static func run(caseID: String, script: String) throws -> String {
        ([caseID] + (try execute(script).output)).joined(separator: "|")
    }

    static func execute(_ script: String) throws -> (output: [String], ledgers: [Ledger]) {
        var ledger = Ledger(accountToken: "A")
        var output: [String] = []
        var ledgers: [Ledger] = []
        for command in script.components(separatedBy: "; ") {
            let parts = command.components(separatedBy: " ")
            let name = parts[0]
            let args = Array(parts.dropFirst())
            guard let expected = arity[name] else { throw StoreKitFamilyRevocationScriptError.unknownCommand(name) }
            guard args.count == expected else { throw StoreKitFamilyRevocationScriptError.wrongArgumentCount(command) }
            switch name {
            case "acct":
                guard !isBlank(text(args[0])) else { throw StoreKitFamilyRevocationScriptError.unknownToken(args[0]) }
                ledger.accountToken = args[0]
            case "now":
                let (next, rejection) = advance(ledger, to: try integer(args[0]))
                ledger = next
                if let rejection { output.append("now=rejected:\(rejection.rawValue)") }
            case "grant":
                guard let origin = Origin(rawValue: args[2]) else { throw StoreKitFamilyRevocationScriptError.unknownToken(args[2]) }
                ledger.grants.append(Grant(
                    transactionID: text(args[0]), accountToken: text(args[1]), origin: origin,
                    scope: try scopeToken(args[3]), purchasedAtSec: try integer(args[4]),
                    verifiedAtSec: try integer(args[5]), deviceID: args[6] == "-" ? "" : args[6]
                ))
            case "revoke":
                guard let reason = StoreKitFamilyRevocationReason(rawValue: args[2]) else {
                    throw StoreKitFamilyRevocationScriptError.unknownToken(args[2])
                }
                ledger.revocations.append(Revocation(
                    transactionID: text(args[0]), revokedAtSec: try integer(args[1]), reason: reason
                ))
            case "save":
                ledger.savesWithContent.insert(try regionToken(args[0]))
            case "ask":
                let (next, gate) = submitAsk(ledger, scope: try scopeToken(args[0]))
                ledger = next
                output.append(gate == .allowed ? "ask \(args[0])=awaitingParent error=0" : "ask \(args[0])=\(gate.rawValue)")
            case "buy":
                output.append("buy \(args[0])=\(purchaseGate(for: try scopeToken(args[0]), in: ledger).rawValue)")
            case "pick":
                let region = try regionToken(args[0])
                guard args[1] != "-" else { throw StoreKitFamilyRevocationScriptError.unknownToken(args[1]) }
                let (next, gate) = pickFree(ledger, region: region, deviceID: args[1])
                ledger = next
                output.append("pick \(region.rawValue)=\(gate.rawValue)")
            case "outcome":
                guard let outcome = StoreKitFamilyRevocationPurchaseOutcome(rawValue: args[0]) else {
                    throw StoreKitFamilyRevocationScriptError.unknownToken(args[0])
                }
                let shown = notice(for: outcome)
                output.append("outcome \(args[0])=\(shown.rawValue) error=\(shown.isError ? 1 : 0)")
            case "snap":
                output.append(format(snapshot(of: ledger)))
            default:
                let forward = format(snapshot(of: ledger))
                let backward = format(snapshot(of: reversed(ledger)))
                output.append("replay=" + (forward == backward ? "stable" : "unstable"))
            }
            ledgers.append(ledger)
        }
        return (output, ledgers)
    }

    /// The sixteen standard cases recomputed, in registry order.
    public static func standardCaseLines() throws -> [String] {
        try Spec.standardCases.map { entry in try run(caseID: entry.id, script: entry.script) }
    }

    /// Runs one standard case by ID.
    public static func run(caseID: String) throws -> String {
        guard let entry = Spec.standardCases.first(where: { candidate in candidate.id == caseID }) else {
            throw StoreKitFamilyRevocationScriptError.unknownCase(caseID)
        }
        return try run(caseID: entry.id, script: entry.script)
    }

    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}
