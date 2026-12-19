// Decision 1569, aligned by Decision 1649 (docs/decisions/1649.md): StoreKit 2
// family sharing inheritance, the cross-device sync of the one free region
// (persisted via the five-layer local/Keychain fallback, never an Apple Price
// Tier 0 IAP), Ask to Buy, an Apple account switch, and the IAP-0 option 4A
// preservation rule after a refund, expiry or family exit: existing saves stay
// fully readable, playable and saveable, while only starting new games in
// non-free regions is locked.
//
// Pure values only: the four launch 4-pick-1 regions, the four entitlement
// origins in hierarchy order (single non-consumable bundle under IAP-0 option
// 1A), the revocation reasons, the rejections, the region statuses and what
// each one lets the player do, the exactMath / ownerDecided / gameDefault
// tables, twelve App Store scenarios and sixteen standard cases whose verbatim
// output `AppStoreStoreKitFamilyRevocationEngine` and
// `tools/ui-checks/appstore_storekit_family_revocation_audit.py` both
// recompute.
//
// Nothing here talks to StoreKit and nothing reads it yet. Every quantity is
// an integer: seconds, counts and enum states. No wall clock is read: the
// current second is passed in. Decision 1522's `IAP*` types are not reused
// or renamed; this contract sits beside them.

import Foundation

/// The four launch real-world 4-pick-1 map regions, in the fixed order every
/// list is printed in. Rovaniemi is always playable and excluded; unlaunched
/// expansion regions are added only when their map packs ship (Apple 2.3.1(a)).
public enum StoreKitFamilyRevocationRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case hongKong
    case kyushuYamaguchi
    case kansai
}

/// Where an entitlement comes from (IAP-0 option 1A: single non-consumable
/// bundle; no single-region packs). The case order is the hierarchy: when
/// several origins grant one region, the first one is the one shown.
public enum StoreKitFamilyRevocationOrigin: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The single non-consumable "Unlock All Maps" bought by this Apple account.
    case bundleAllRegions
    /// "Unlock All Maps" shared by the family organizer (ownership type familyShared).
    case familyShared
    /// A promotion or a TestFlight build; may end.
    case promoOrTestFlight
    /// The one region the player chose for free (five-layer local/Keychain fallback,
    /// not an Apple Price Tier 0 non-consumable).
    case freeStarterPick

    /// Position in the hierarchy; lower wins.
    public var rank: Int {
        switch self {
        case .bundleAllRegions: return 0
        case .familyShared: return 1
        case .promoOrTestFlight: return 2
        case .freeStarterPick: return 3
        }
    }

    /// Paid by this account itself: only own paid purchase supersedes the free
    /// pick while active, since a family share or promotion can go away.
    public var isOwnPaid: Bool { self == .bundleAllRegions }
}

/// What one grant covers.
public enum StoreKitFamilyRevocationScope: Sendable, Equatable, Hashable, Codable {
    case allRegions
    case region(StoreKitFamilyRevocationRegion)

    public func covers(_ region: StoreKitFamilyRevocationRegion) -> Bool {
        switch self {
        case .allRegions: return true
        case .region(let own): return own == region
        }
    }

    /// `all` or the region's name, as the scripts and the printed lines write it.
    public var token: String {
        switch self {
        case .allRegions: return "all"
        case .region(let region): return region.rawValue
        }
    }

    public init?(token: String) {
        if token == "all" {
            self = .allRegions
        } else if let region = StoreKitFamilyRevocationRegion(rawValue: token) {
            self = .region(region)
        } else {
            return nil
        }
    }
}

/// Why StoreKit took an entitlement back (`revocationDate` set).
public enum StoreKitFamilyRevocationReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Apple refunded the purchase.
    case refunded
    /// The organizer stopped sharing, or this member left the family.
    case familySharingExited
    /// A promotion or a TestFlight build ended.
    case entitlementExpired
}

/// Why a delivery was not trusted. A rejected delivery grants and revokes nothing.
public enum StoreKitFamilyRevocationRejection: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case emptyTransactionID
    case emptyAccountToken
    case negativeTimestamp
    case verifiedBeforePurchase
    case scopeMismatch
    case conflictingDuplicate
    case unknownTransaction
    case revocationBeforePurchase
}

/// What a region is to the player right now (Decision 1649, aligned to IAP-0 option 4A).
public enum StoreKitFamilyRevocationRegionStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Entitled: existing saves and starting new games are both allowed.
    case playable
    /// Not entitled, but local saves exist in this region: existing saves stay
    /// fully readable, playable and saveable (never read-only, zero deletion);
    /// only starting a new game in this non-free region is locked until entitled.
    case existingSavePlayableNewGameLocked
    /// Not entitled and no local save in this region: new games locked.
    case locked

    public var canOpenSave: Bool { self != .locked }
    public var canOperateExistingLines: Bool { self != .locked }
    public var canSaveExistingGame: Bool { self != .locked }
    public var keepsHistoryAndRecords: Bool { true }
    public var canBuyNewLine: Bool { self != .locked }
    public var canBuyNewTrain: Bool { self != .locked }
    public var canExpandNetwork: Bool { self != .locked }
    public var canStartNewGame: Bool { self == .playable }
}

/// How one free pick came out after every device's picks were merged.
public enum StoreKitFamilyRevocationPickVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Holds the free slot.
    case winner
    /// Its region is (or was, when it was picked) paid by this account: it never holds the slot.
    case released
    /// Another device picked first within the conflict window.
    case concurrentLost
    /// Picked after the window, when the slot was already held.
    case lateDuplicate
}

/// An Ask to Buy request as the player sees it.
public enum StoreKitFamilyRevocationAskState: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Waiting for a parent: a quiet badge, never a failure.
    case awaitingParent
    /// The approved purchase has arrived.
    case approved
    /// The hold window passed with no purchase: the badge goes away quietly.
    case expired
}

/// The gate before asking StoreKit to buy (IAP-0 option 1A: only allRegions is sold).
public enum StoreKitFamilyRevocationPurchaseGate: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case allowed
    case alreadyEntitled
    case awaitingParentBlocked
    /// Single-region packs are not offered under the single-bundle 1A lineup.
    case singleRegionPackNotOffered
}

/// The gate before choosing the free region.
public enum StoreKitFamilyRevocationPickGate: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case allowed
    case alreadyEntitled
    case refundedRegionNotEligible
    case slotLocked
}

/// What StoreKit answered a purchase with.
public enum StoreKitFamilyRevocationPurchaseOutcome: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case success
    case pending
    case userCancelled
    case failed
}

/// What the player is told about a purchase outcome.
public enum StoreKitFamilyRevocationNotice: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case unlocked
    case awaitingParentApproval
    case none
    case retryLater

    /// Only a real failure is shown as an error; waiting for a parent never is.
    public var isError: Bool { self == .retryLater }
}

/// One StoreKit 2 transaction delivery (or synced local/Keychain free-starter
/// pick record), already turned into plain values.
public struct StoreKitFamilyRevocationGrant: Sendable, Equatable, Hashable, Codable {
    public var transactionID: String
    /// The account the transaction belongs to (appAccountToken or the signed-in Apple account).
    public var accountToken: String
    public var origin: StoreKitFamilyRevocationOrigin
    public var scope: StoreKitFamilyRevocationScope
    public var purchasedAtSec: Int64
    public var verifiedAtSec: Int64
    /// The device that sent a local/Keychain free pick; empty for StoreKit grants.
    public var deviceID: String

    public init(
        transactionID: String, accountToken: String, origin: StoreKitFamilyRevocationOrigin,
        scope: StoreKitFamilyRevocationScope, purchasedAtSec: Int64, verifiedAtSec: Int64, deviceID: String = ""
    ) {
        self.transactionID = transactionID
        self.accountToken = accountToken
        self.origin = origin
        self.scope = scope
        self.purchasedAtSec = purchasedAtSec
        self.verifiedAtSec = verifiedAtSec
        self.deviceID = deviceID
    }
}

/// A `revocationDate` StoreKit delivered for one transaction.
public struct StoreKitFamilyRevocationRevocation: Sendable, Equatable, Hashable, Codable {
    public var transactionID: String
    public var revokedAtSec: Int64
    public var reason: StoreKitFamilyRevocationReason

    public init(transactionID: String, revokedAtSec: Int64, reason: StoreKitFamilyRevocationReason) {
        self.transactionID = transactionID
        self.revokedAtSec = revokedAtSec
        self.reason = reason
    }
}

/// An Ask to Buy request sent to a parent.
public struct StoreKitFamilyRevocationAskRequest: Sendable, Equatable, Hashable, Codable {
    public var accountToken: String
    public var scope: StoreKitFamilyRevocationScope
    public var submittedAtSec: Int64

    public init(accountToken: String, scope: StoreKitFamilyRevocationScope, submittedAtSec: Int64) {
        self.accountToken = accountToken
        self.scope = scope
        self.submittedAtSec = submittedAtSec
    }
}

/// Everything the device keeps: deliveries, revocations, asks, which regions
/// the local save has built in, the signed-in account and the monotonic time.
public struct StoreKitFamilyRevocationLedger: Sendable, Equatable, Hashable, Codable {
    public var accountToken: String
    /// Never moves backward (exactMath `monotonicEffectiveTime`).
    public var effectiveNowSec: Int64
    public var grants: [StoreKitFamilyRevocationGrant]
    public var revocations: [StoreKitFamilyRevocationRevocation]
    public var asks: [StoreKitFamilyRevocationAskRequest]
    public var savesWithContent: Set<StoreKitFamilyRevocationRegion>

    public init(
        accountToken: String, effectiveNowSec: Int64 = 0, grants: [StoreKitFamilyRevocationGrant] = [],
        revocations: [StoreKitFamilyRevocationRevocation] = [], asks: [StoreKitFamilyRevocationAskRequest] = [],
        savesWithContent: Set<StoreKitFamilyRevocationRegion> = []
    ) {
        self.accountToken = accountToken
        self.effectiveNowSec = effectiveNowSec
        self.grants = grants
        self.revocations = revocations
        self.asks = asks
        self.savesWithContent = savesWithContent
    }
}

/// One region in a snapshot.
public struct StoreKitFamilyRevocationRegionState: Sendable, Equatable, Hashable, Codable {
    public var region: StoreKitFamilyRevocationRegion
    public var status: StoreKitFamilyRevocationRegionStatus
    /// Every origin granting it now, in hierarchy order; the first is the one shown.
    public var origins: [StoreKitFamilyRevocationOrigin]
    /// Inside the post-revocation notice window: surface the one-time notice
    /// explaining that existing saves stay playable and saveable while new
    /// games in non-free regions are locked (4A).
    public var revocationNoticeWindowActive: Bool

    public var primaryOrigin: StoreKitFamilyRevocationOrigin? { origins.first }
}

/// One free pick and how it came out.
public struct StoreKitFamilyRevocationPickRecord: Sendable, Equatable, Hashable, Codable {
    public var transactionID: String
    public var region: StoreKitFamilyRevocationRegion
    public var deviceID: String
    public var verifiedAtSec: Int64
    public var verdict: StoreKitFamilyRevocationPickVerdict
}

/// One Ask to Buy request and its state now.
public struct StoreKitFamilyRevocationAskRecord: Sendable, Equatable, Hashable, Codable {
    public var scope: StoreKitFamilyRevocationScope
    public var submittedAtSec: Int64
    public var state: StoreKitFamilyRevocationAskState
}

/// One rejected delivery (`revoke.` before a revocation's transaction).
public struct StoreKitFamilyRevocationRejectedRecord: Sendable, Equatable, Hashable, Codable {
    public var id: String
    public var reason: StoreKitFamilyRevocationRejection
}

/// One revoked transaction of the signed-in account.
public struct StoreKitFamilyRevocationRevokedRecord: Sendable, Equatable, Hashable, Codable {
    public var transactionID: String
    public var reason: StoreKitFamilyRevocationReason
    public var revokedAtSec: Int64
}

/// What the player has right now, derived from the ledger alone.
public struct StoreKitFamilyRevocationSnapshot: Sendable, Equatable, Hashable, Codable {
    public var nowSec: Int64
    public var accountToken: String
    public var regions: [StoreKitFamilyRevocationRegionState]
    public var pickHolder: StoreKitFamilyRevocationRegion?
    public var picks: [StoreKitFamilyRevocationPickRecord]
    public var asks: [StoreKitFamilyRevocationAskRecord]
    public var revoked: [StoreKitFamilyRevocationRevokedRecord]
    public var rejected: [StoreKitFamilyRevocationRejectedRecord]
    /// Valid transactions of other accounts, kept apart and never counted.
    public var isolatedTransactionCount: Int

    /// The engine never deletes or rewrites a save file, whatever happens.
    public var saveFilesDeletedByEngine: Int { 0 }

    public func state(of region: StoreKitFamilyRevocationRegion) -> StoreKitFamilyRevocationRegionState? {
        regions.first { entry in entry.region == region }
    }
}

/// Whether a rule is immutable arithmetic, ratified by owner (IAP-0), or a
/// tunable default timing window.
public enum StoreKitFamilyRevocationValueBasis: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case exactMath
    case ownerDecided
    case gameDefault
}

public struct StoreKitFamilyRevocationPendingAssumption: Sendable, Equatable, Hashable, Codable {
    public var key: String
    public var basis: StoreKitFamilyRevocationValueBasis
    public var value: String
    public var note: String
}

public struct StoreKitFamilyRevocationScenario: Sendable, Equatable, Hashable, Codable {
    public var id: String
    public var title: String
    public var caseIDs: [String]
}

public struct StoreKitFamilyRevocationStandardCase: Sendable, Equatable, Hashable, Codable {
    public var id: String
    public var title: String
    public var script: String
    public var expected: String
}

/// The registry: constants, exactMath/ownerDecided/gameDefault rules, scenarios and cases.
public enum AppStoreStoreKitFamilyRevocationSpec: Sendable {
    public static let decisionNumber: Int64 = 1569
    public static let alignedDecisionNumber: Int64 = 1649

    // exactMath
    public static let secondsPerDay: Int64 = 86_400

    // gameDefault
    public static let askToBuyHoldWindowSec: Int64 = 86_400
    public static let familyExitCooldownSec: Int64 = 259_200
    public static let freePickConflictWindowSec: Int64 = 600

    public static let pendingAssumptions: [StoreKitFamilyRevocationPendingAssumption] = [
        StoreKitFamilyRevocationPendingAssumption(key: "monotonicEffectiveTime", basis: .exactMath, value: "now' = max(now, input), input < 0 rejected", note: "A clock moved backward never reopens a notice window or un-expires an ask."),
        StoreKitFamilyRevocationPendingAssumption(key: "entitlementUnion", basis: .exactMath, value: "entitled = union(scope of active grants of the account) + pick holder", note: "Order and repetition of deliveries change nothing."),
        StoreKitFamilyRevocationPendingAssumption(key: "originHierarchy", basis: .exactMath, value: "bundleAllRegions < familyShared < promoOrTestFlight < freeStarterPick", note: "The first origin granting a region is the one shown."),
        StoreKitFamilyRevocationPendingAssumption(key: "earliestVerifiedPickWins", basis: .exactMath, value: "sort picks by (verifiedAtSec, deviceID, transactionID)", note: "Every device converges on the same holder."),
        StoreKitFamilyRevocationPendingAssumption(key: "singleFreeHolder", basis: .exactMath, value: "count(regions shown as freeStarterPick) <= 1", note: "Per account."),
        StoreKitFamilyRevocationPendingAssumption(key: "paidRegionNeverRevertsToFree", basis: .exactMath, value: "pick of a region paid at or before its time is released forever", note: "A refund never turns a bought region into the free one."),
        StoreKitFamilyRevocationPendingAssumption(key: "revocationEarliestSticky", basis: .exactMath, value: "revokedAt = min over deliveries, ties by reason order", note: "Once revoked, a transaction stays revoked."),
        StoreKitFamilyRevocationPendingAssumption(key: "saveFilesNeverDeleted", basis: .exactMath, value: "saveFilesDeletedByEngine = 0; existing saves stay playable and saveable", note: "IAP-0 4A: revocation locks only non-free new games, never existing saves."),
        StoreKitFamilyRevocationPendingAssumption(key: "productLineup", basis: .ownerDecided, value: "singleAllRegionsBundle", note: "IAP-0 1A: only the single non-consumable allRegions bundle is sold."),
        StoreKitFamilyRevocationPendingAssumption(key: "revokedSavePolicy", basis: .ownerDecided, value: "existingSavePlayableNewGameLocked", note: "IAP-0 4A: existing saves stay readable, playable and saveable; only new games lock."),
        StoreKitFamilyRevocationPendingAssumption(key: "starterRegionPersistence", basis: .ownerDecided, value: "fiveLayerLocalKeychainFallback", note: "IAP-0 / 107: free starter comes from 5-layer local/Keychain fallback, never a Price Tier 0 IAP."),
        StoreKitFamilyRevocationPendingAssumption(key: "askToBuyHoldWindowSec", basis: .gameDefault, value: "86400", note: "How long an Ask to Buy badge waits for a parent."),
        StoreKitFamilyRevocationPendingAssumption(key: "familyExitCooldownSec", basis: .gameDefault, value: "259200", note: "After a revocation or family exit, how long the one-time revocation notice window stays active; existing saves stay saveable forever."),
        StoreKitFamilyRevocationPendingAssumption(key: "freePickConflictWindowSec", basis: .gameDefault, value: "600", note: "Two devices picking within this are a sync conflict, later is a duplicate."),
    ]

    public static let scenarios: [StoreKitFamilyRevocationScenario] = [
        StoreKitFamilyRevocationScenario(id: "S01", title: "A family member inherits all four launch regions, leaves, and keeps Taiwan and Kansai saves playable and saveable while non-free new games lock", caseIDs: ["C01"]),
        StoreKitFamilyRevocationScenario(id: "S02", title: "iPhone and iPad claim different free regions via Keychain sync at the same time", caseIDs: ["C02", "C03"]),
        StoreKitFamilyRevocationScenario(id: "S03", title: "Buying the single all-regions bundle supersedes the free slot, blocks single-region packs, and restores the original starter if refunded", caseIDs: ["C04", "C05"]),
        StoreKitFamilyRevocationScenario(id: "S04", title: "Own bundle refunded while family-shared bundle still keeps all four launch regions playable", caseIDs: ["C06"]),
        StoreKitFamilyRevocationScenario(id: "S05", title: "Whole bundle revoked and the prior free starter returns while other saves stay playable and saveable", caseIDs: ["C07"]),
        StoreKitFamilyRevocationScenario(id: "S06", title: "Ask to Buy on all-regions bundle before and after the parent approves", caseIDs: ["C08"]),
        StoreKitFamilyRevocationScenario(id: "S07", title: "Ask to Buy runs out quietly and a clock moved back does not revive it", caseIDs: ["C09"]),
        StoreKitFamilyRevocationScenario(id: "S08", title: "Switching Apple accounts isolates entitlement pools while existing saves stay playable and saveable", caseIDs: ["C10"]),
        StoreKitFamilyRevocationScenario(id: "S09", title: "Negative times, early revocation, single-region bundle/family scope mismatch and blank deliveries are refused", caseIDs: ["C11"]),
        StoreKitFamilyRevocationScenario(id: "S10", title: "Repeated and conflicting deliveries of one transaction", caseIDs: ["C12"]),
        StoreKitFamilyRevocationScenario(id: "S11", title: "Leaving the family or a TestFlight build ending keeps own starter and existing saves playable", caseIDs: ["C13", "C14"]),
        StoreKitFamilyRevocationScenario(id: "S12", title: "Notice window edge, monotonic clock and a refunded bundle preventing free-pick churn", caseIDs: ["C15", "C16"]),
    ]

    public static let standardCases: [StoreKitFamilyRevocationStandardCase] = [
        StoreKitFamilyRevocationStandardCase(
            id: "C01",
            title: "Family-shared bundle, then member leaves family (4A existing saves playable, new games locked)",
            script: "now 1000; grant f1 A familyShared all 100 100 -; save taiwan; save kansai; snap; revoke f1 2000 familySharingExited; now 2000; snap; now 300000; snap",
            expected: "C01|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=2000 acct=A play=- existingSave=taiwan,kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0|snap now=300000 acct=A play=- existingSave=taiwan,kansai notice=- pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C02",
            title: "iPhone first by three seconds: Taiwan holds, iPad's Kansai save stays playable with new games locked",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick kansai 103 103 iPad; save kansai; snap; replay",
            expected: "C02|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=kansai notice=- pick=held:taiwan picks=p1:winner,p2:concurrentLost asks=- revoked=- rejected=- isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C03",
            title: "Equal times break by device; a pick past the window is a late duplicate",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick kansai 100 100 iPad; grant p3 A freeStarterPick hongKong 800 800 Mac; save taiwan; snap; pick kyushuYamaguchi iPhone",
            expected: "C03|snap now=1000 acct=A play=kansai/freeStarterPick existingSave=taiwan notice=- pick=held:kansai picks=p2:winner,p1:concurrentLost,p3:lateDuplicate asks=- revoked=- rejected=- isolated=0 deleted=0|pick kyushuYamaguchi=slotLocked"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C04",
            title: "Single all-regions bundle releases the free Taiwan pick and single-region pack is not offered",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; snap; pick hongKong iPhone; buy all; buy kansai",
            expected: "C04|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|pick hongKong=alreadyEntitled|buy all=alreadyEntitled|buy kansai=singleRegionPackNotOffered"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C05",
            title: "Bundle refunded returns prior free Kansai pick while Kyushu-Yamaguchi save stays playable and ineligible as free",
            script: "now 300; grant p1 A freeStarterPick kansai 100 100 iPad; grant b1 A bundleAllRegions all 200 200 -; save kansai; save kyushuYamaguchi; snap; revoke b1 400 refunded; now 500; snap; pick kyushuYamaguchi iPhone",
            expected: "C05|snap now=300 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=500 acct=A play=kansai/freeStarterPick existingSave=kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi pick=held:kansai picks=p1:winner asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|pick kyushuYamaguchi=refundedRegionNotEligible"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C06",
            title: "Own bundle refunded while family-shared bundle still keeps all four launch regions playable",
            script: "now 1000; grant f1 A familyShared all 100 100 -; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save kansai; save hongKong; snap; revoke b1 1000 refunded; snap",
            expected: "C06|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C07",
            title: "Whole bundle revoked: prior Taiwan free starter returns, Hong Kong save stays playable with new games locked",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save hongKong; snap; revoke b1 500 refunded; snap; replay",
            expected: "C07|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=hongKong notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=p1:winner asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C08",
            title: "Ask to Buy waits without an error, rejects single-region pack, then the approved bundle arrives",
            script: "acct kid; now 1000; grant p1 kid freeStarterPick taiwan 100 100 iPad; ask all; outcome pending; buy all; buy hongKong; snap; grant b1 kid bundleAllRegions all 5000 5000 -; now 5000; snap; buy all",
            expected: "C08|ask all=awaitingParent error=0|outcome pending=awaitingParentApproval error=0|buy all=awaitingParentBlocked|buy hongKong=singleRegionPackNotOffered|snap now=1000 acct=kid play=taiwan/freeStarterPick existingSave=- notice=- pick=held:taiwan picks=p1:winner asks=all:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=5000 acct=kid play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=all:approved revoked=- rejected=- isolated=0 deleted=0|buy all=alreadyEntitled"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C09",
            title: "Ask to Buy on all-regions bundle expires at window edge; clock moved back keeps it expired",
            script: "now 1000; ask all; now 87399; snap; now 87400; snap; buy all; now 2000; snap; outcome userCancelled; outcome failed",
            expected: "C09|ask all=awaitingParent error=0|snap now=87399 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=87400 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:expired revoked=- rejected=- isolated=0 deleted=0|buy all=allowed|snap now=87400 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:expired revoked=- rejected=- isolated=0 deleted=0|outcome userCancelled=none error=0|outcome failed=retryLater error=1"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C10",
            title: "Account B sees none of account A's grants; A's existing saves stay playable with new games locked",
            script: "grant b1 A bundleAllRegions all 100 100 -; grant f1 A familyShared all 100 100 -; save taiwan; save hongKong; acct B; now 1000; snap; pick kyushuYamaguchi iPad; snap; acct A; snap",
            expected: "C10|snap now=1000 acct=B play=- existingSave=taiwan,hongKong notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=2 deleted=0|pick kyushuYamaguchi=allowed|snap now=1000 acct=B play=kyushuYamaguchi/freeStarterPick existingSave=taiwan,hongKong notice=- pick=held:kyushuYamaguchi picks=pick.iPad.1000:winner asks=- revoked=- rejected=- isolated=2 deleted=0|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=1 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C11",
            title: "Blank, negative, early revocation, single-region bundle/family scope mismatch, early verification and unknown deliveries",
            script: "now 1000; grant <blank> A bundleAllRegions all 100 100 -; grant t2 A bundleAllRegions all -5 10 -; grant t3 A promoOrTestFlight hongKong 100 100 -; revoke t3 50 refunded; grant t4 A bundleAllRegions taiwan 100 100 -; grant t5 A familyShared kansai 100 100 -; grant t6 A bundleAllRegions all 300 200 -; grant t7 <blank> bundleAllRegions all 100 100 -; revoke t9 500 refunded; now -7; snap",
            expected: "C11|now=rejected:negativeTimestamp|snap now=1000 acct=A play=hongKong/promoOrTestFlight existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=<blank>:emptyTransactionID,revoke.t3:revocationBeforePurchase,revoke.t9:unknownTransaction,t2:negativeTimestamp,t4:scopeMismatch,t5:scopeMismatch,t6:verifiedBeforePurchase,t7:emptyAccountToken isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C12",
            title: "Redelivery merges, a conflicting duplicate is dropped, the earliest revocation wins",
            script: "grant b1 A bundleAllRegions all 100 150 -; grant b1 A bundleAllRegions all 100 100 -; grant p2 A freeStarterPick kyushuYamaguchi 100 100 iPhone; grant p2 A freeStarterPick hongKong 100 100 iPhone; revoke b1 300 refunded; revoke b1 200 familySharingExited; revoke b1 200 refunded; now 1000; save taiwan; save kyushuYamaguchi; snap; replay",
            expected: "C12|snap now=1000 acct=A play=- existingSave=taiwan,kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=b1:refunded rejected=p2:conflictingDuplicate isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C13",
            title: "Leaving the family keeps the free Taiwan starter and keeps existing Hong Kong and Kansai saves playable",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant f1 A familyShared all 150 150 -; save taiwan; save hongKong; save kansai; snap; revoke f1 1000 familySharingExited; snap",
            expected: "C13|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=held:taiwan picks=p1:winner asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=hongKong,kansai notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=p1:winner asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C14",
            title: "A TestFlight grant allows buying all-regions; when it ends the free pick is still open and existing saves stay playable",
            script: "now 1000; grant tf1 A promoOrTestFlight all 100 100 -; save kyushuYamaguchi; snap; buy all; pick taiwan iPhone; revoke tf1 1000 entitlementExpired; snap; pick taiwan iPhone; snap",
            expected: "C14|snap now=1000 acct=A play=taiwan/promoOrTestFlight,hongKong/promoOrTestFlight,kyushuYamaguchi/promoOrTestFlight,kansai/promoOrTestFlight existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|buy all=allowed|pick taiwan=alreadyEntitled|snap now=1000 acct=A play=- existingSave=kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0|pick taiwan=allowed|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=kyushuYamaguchi notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=pick.iPhone.1000:winner asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C15",
            title: "Revocation notice window edge and monotonic clock rollback while existing save remains playable forever",
            script: "grant b1 A bundleAllRegions all 100 100 -; save kansai; revoke b1 1000 refunded; now 260199; snap; now 260200; snap; now 5000; snap; now -3",
            expected: "C15|snap now=260199 acct=A play=- existingSave=kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- existingSave=kansai notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- existingSave=kansai notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|now=rejected:negativeTimestamp"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C16",
            title: "A refunded bundle cannot be turned into a free pick; existing saves stay playable and re-buying all is allowed",
            script: "grant b1 A bundleAllRegions all 100 100 -; revoke b1 200 refunded; grant p9 A freeStarterPick kansai 250 250 iPad; now 300; save kansai; pick kansai iPhone; pick kyushuYamaguchi iPhone; snap; buy all; replay",
            expected: "C16|pick kansai=refundedRegionNotEligible|pick kyushuYamaguchi=refundedRegionNotEligible|snap now=300 acct=A play=- existingSave=kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=p9:released asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|buy all=allowed|replay=stable"
        ),
    ]

    /// FNV-1a 64 of the sixteen expected lines joined with a line feed.
    public static let standardCasesDigestFNV1a64: UInt64 = 0x7f5a6d50c8e8b9b0
}
