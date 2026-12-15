// Decision 1569 (docs/decisions/1569.md): StoreKit 2 family sharing
// inheritance, the cross-device sync of the one free region, Ask to Buy, an
// Apple account switch, and the lossless read-only preservation of a region
// whose entitlement was refunded, expired or left with the family. Pure
// values only: the five entitlement origins in hierarchy order, the
// revocation reasons, the rejections, the region statuses and what each one
// lets the player do, the exactMath and gameDefault values still waiting for
// the owner, twelve App Store scenarios and sixteen standard cases whose
// verbatim output `AppStoreStoreKitFamilyRevocationEngine` and
// `tools/ui-checks/appstore_storekit_family_revocation_audit.py` both
// recompute.
//
// Nothing here talks to StoreKit and nothing reads it yet. Every quantity is
// an integer: seconds, counts and enum states. No wall clock is read: the
// current second is passed in. Decision 1522's `IAP*` types are not reused
// or renamed; this contract sits beside them.

import Foundation

/// The five map regions, in the fixed order every list is printed in.
public enum StoreKitFamilyRevocationRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case japanKansai
    case japanTokyo
    case japanNagoya
    case hongKong
}

/// Where an entitlement comes from. The case order is the hierarchy: when
/// several origins grant one region, the first one is the one shown.
public enum StoreKitFamilyRevocationOrigin: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// One region bought by this Apple account (ownership type purchased).
    case directPurchase
    /// Every region bought at once by this Apple account.
    case bundleAllRegions
    /// A purchase the family organizer shares (ownership type familyShared).
    case familyShared
    /// A promotion or a TestFlight build; may end.
    case promoOrTestFlight
    /// The one region the player chose for free.
    case freeStarterPick

    /// Position in the hierarchy; lower wins.
    public var rank: Int {
        switch self {
        case .directPurchase: return 0
        case .bundleAllRegions: return 1
        case .familyShared: return 2
        case .promoOrTestFlight: return 3
        case .freeStarterPick: return 4
        }
    }

    /// Paid by this account itself: only these release the free pick, since a
    /// family or a promotion can go away.
    public var isOwnPaid: Bool { self == .directPurchase || self == .bundleAllRegions }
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

/// What a region is to the player right now.
public enum StoreKitFamilyRevocationRegionStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Entitled: everything allowed.
    case playable
    /// Not entitled, but the local save has built lines there: opened, run and
    /// kept as it is; only new lines and new trains wait for the entitlement.
    case preservedReadOnly
    /// Not entitled and nothing built there.
    case locked

    public var canOpenSave: Bool { self != .locked }
    public var canOperateExistingLines: Bool { self != .locked }
    public var keepsHistoryAndRecords: Bool { true }
    public var canBuyNewLine: Bool { self == .playable }
    public var canBuyNewTrain: Bool { self == .playable }
    public var canExpandNetwork: Bool { self == .playable }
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

/// The gate before asking StoreKit to buy.
public enum StoreKitFamilyRevocationPurchaseGate: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case allowed
    case alreadyEntitled
    case awaitingParentBlocked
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

/// One StoreKit 2 transaction delivery, already turned into plain values.
public struct StoreKitFamilyRevocationGrant: Sendable, Equatable, Hashable, Codable {
    public var transactionID: String
    /// The account the transaction belongs to (appAccountToken or the signed-in Apple account).
    public var accountToken: String
    public var origin: StoreKitFamilyRevocationOrigin
    public var scope: StoreKitFamilyRevocationScope
    public var purchasedAtSec: Int64
    public var verifiedAtSec: Int64
    /// The device that sent a free pick; empty for anything else.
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
    /// Inside the cooldown after a revocation: the unsaved session may still be written once.
    public var unsavedTrialFlushAllowed: Bool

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

/// Whether a value is arithmetic that cannot change or a default the owner may change.
public enum StoreKitFamilyRevocationValueBasis: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case exactMath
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

/// The registry: constants, the values waiting for the owner, the scenarios and the cases.
public enum AppStoreStoreKitFamilyRevocationSpec: Sendable {
    // exactMath
    public static let secondsPerDay: Int64 = 86_400

    // gameDefault
    public static let askToBuyHoldWindowSec: Int64 = 86_400
    public static let familyExitCooldownSec: Int64 = 259_200
    public static let freePickConflictWindowSec: Int64 = 600

    public static let pendingAssumptions: [StoreKitFamilyRevocationPendingAssumption] = [
        StoreKitFamilyRevocationPendingAssumption(key: "monotonicEffectiveTime", basis: .exactMath, value: "now' = max(now, input), input < 0 rejected", note: "A clock moved backward never reopens a window or un-expires an ask."),
        StoreKitFamilyRevocationPendingAssumption(key: "entitlementUnion", basis: .exactMath, value: "entitled = union(scope of active grants of the account) + pick holder", note: "Order and repetition of deliveries change nothing."),
        StoreKitFamilyRevocationPendingAssumption(key: "originHierarchy", basis: .exactMath, value: "directPurchase < bundleAllRegions < familyShared < promoOrTestFlight < freeStarterPick", note: "The first origin granting a region is the one shown."),
        StoreKitFamilyRevocationPendingAssumption(key: "earliestVerifiedPickWins", basis: .exactMath, value: "sort picks by (verifiedAtSec, deviceID, transactionID)", note: "Every device converges on the same holder."),
        StoreKitFamilyRevocationPendingAssumption(key: "singleFreeHolder", basis: .exactMath, value: "count(regions shown as freeStarterPick) <= 1", note: "Per account."),
        StoreKitFamilyRevocationPendingAssumption(key: "paidRegionNeverRevertsToFree", basis: .exactMath, value: "pick of a region paid at or before its time is released forever", note: "A refund never turns a bought region into the free one."),
        StoreKitFamilyRevocationPendingAssumption(key: "revocationEarliestSticky", basis: .exactMath, value: "revokedAt = min over deliveries, ties by reason order", note: "Once revoked, a transaction stays revoked."),
        StoreKitFamilyRevocationPendingAssumption(key: "saveFilesNeverDeleted", basis: .exactMath, value: "saveFilesDeletedByEngine = 0; a region with a save is never locked", note: "Revocation means preservedReadOnly, not loss."),
        StoreKitFamilyRevocationPendingAssumption(key: "askToBuyHoldWindowSec", basis: .gameDefault, value: "86400", note: "How long an Ask to Buy badge waits for a parent."),
        StoreKitFamilyRevocationPendingAssumption(key: "familyExitCooldownSec", basis: .gameDefault, value: "259200", note: "After a revocation or family exit, how long an unsaved session may still be written."),
        StoreKitFamilyRevocationPendingAssumption(key: "freePickConflictWindowSec", basis: .gameDefault, value: "600", note: "Two devices picking within this are a sync conflict, later is a duplicate."),
    ]

    public static let scenarios: [StoreKitFamilyRevocationScenario] = [
        StoreKitFamilyRevocationScenario(id: "S01", title: "A family member inherits every region, leaves, and keeps the Taiwan and Kansai saves read-only", caseIDs: ["C01"]),
        StoreKitFamilyRevocationScenario(id: "S02", title: "iPhone and iPad claim different free regions at the same time", caseIDs: ["C02", "C03"]),
        StoreKitFamilyRevocationScenario(id: "S03", title: "A direct purchase or the bundle releases the free slot", caseIDs: ["C04", "C05"]),
        StoreKitFamilyRevocationScenario(id: "S04", title: "The bundle is refunded while one region was bought on its own", caseIDs: ["C06"]),
        StoreKitFamilyRevocationScenario(id: "S05", title: "The whole bundle is revoked and the free region comes back", caseIDs: ["C07"]),
        StoreKitFamilyRevocationScenario(id: "S06", title: "Ask to Buy before and after the parent approves", caseIDs: ["C08"]),
        StoreKitFamilyRevocationScenario(id: "S07", title: "Ask to Buy runs out quietly and a clock moved back does not revive it", caseIDs: ["C09"]),
        StoreKitFamilyRevocationScenario(id: "S08", title: "Switching Apple accounts keeps the two pools apart", caseIDs: ["C10"]),
        StoreKitFamilyRevocationScenario(id: "S09", title: "Negative times, a revocation before the purchase and a blank transaction are refused", caseIDs: ["C11"]),
        StoreKitFamilyRevocationScenario(id: "S10", title: "Repeated and conflicting deliveries of one transaction", caseIDs: ["C12"]),
        StoreKitFamilyRevocationScenario(id: "S11", title: "Leaving the family or a TestFlight build ending keeps the own regions", caseIDs: ["C13", "C14"]),
        StoreKitFamilyRevocationScenario(id: "S12", title: "Cooldown edge, a monotonic clock and a refunded region that cannot be the free one", caseIDs: ["C15", "C16"]),
    ]

    public static let standardCases: [StoreKitFamilyRevocationStandardCase] = [
        StoreKitFamilyRevocationStandardCase(
            id: "C01",
            title: "Family-shared bundle, then the member leaves the family",
            script: "now 1000; grant f1 A familyShared all 100 100 -; save taiwan; save japanKansai; snap; revoke f1 2000 familySharingExited; now 2000; snap; now 300000; snap",
            expected: "C01|snap now=1000 acct=A play=taiwan/familyShared,japanKansai/familyShared,japanTokyo/familyShared,japanNagoya/familyShared,hongKong/familyShared readonly=- flush=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=2000 acct=A play=- readonly=taiwan,japanKansai flush=taiwan,japanKansai pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0|snap now=300000 acct=A play=- readonly=taiwan,japanKansai flush=- pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C02",
            title: "iPhone first by three seconds: Taiwan holds, iPad's Kansai save stays read-only",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick japanKansai 103 103 iPad; save japanKansai; snap; replay",
            expected: "C02|snap now=1000 acct=A play=taiwan/freeStarterPick readonly=japanKansai flush=- pick=held:taiwan picks=p1:winner,p2:concurrentLost asks=- revoked=- rejected=- isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C03",
            title: "Equal times break by device; a pick past the window is a late duplicate",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick japanKansai 100 100 iPad; grant p3 A freeStarterPick hongKong 800 800 Mac; save taiwan; snap; pick japanTokyo iPhone",
            expected: "C03|snap now=1000 acct=A play=japanKansai/freeStarterPick readonly=taiwan flush=- pick=held:japanKansai picks=p2:winner,p1:concurrentLost,p3:lateDuplicate asks=- revoked=- rejected=- isolated=0 deleted=0|pick japanTokyo=slotLocked"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C04",
            title: "The bundle releases the free Taiwan pick",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; snap; pick hongKong iPhone; buy all",
            expected: "C04|snap now=1000 acct=A play=taiwan/bundleAllRegions,japanKansai/bundleAllRegions,japanTokyo/bundleAllRegions,japanNagoya/bundleAllRegions,hongKong/bundleAllRegions readonly=- flush=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|pick hongKong=alreadyEntitled|buy all=alreadyEntitled"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C05",
            title: "A direct buy elsewhere releases Kansai, Tokyo becomes free, Kansai refund stays read-only",
            script: "now 300; grant p1 A freeStarterPick japanKansai 100 100 iPad; grant d1 A directPurchase japanKansai 200 200 -; pick japanTokyo iPhone; save japanKansai; snap; revoke d1 400 refunded; now 500; snap; pick japanKansai iPhone",
            expected: "C05|pick japanTokyo=allowed|snap now=300 acct=A play=japanKansai/directPurchase,japanTokyo/freeStarterPick readonly=- flush=- pick=held:japanTokyo picks=p1:released,pick.iPhone.300:winner asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=500 acct=A play=japanTokyo/freeStarterPick readonly=japanKansai flush=japanKansai pick=held:japanTokyo picks=p1:released,pick.iPhone.300:winner asks=- revoked=d1:refunded rejected=- isolated=0 deleted=0|pick japanKansai=refundedRegionNotEligible"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C06",
            title: "Bundle refunded, Kansai bought on its own stays playable",
            script: "now 1000; grant d1 A directPurchase japanKansai 100 100 -; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save japanKansai; save hongKong; snap; revoke b1 1000 refunded; snap",
            expected: "C06|snap now=1000 acct=A play=taiwan/bundleAllRegions,japanKansai/directPurchase,japanTokyo/bundleAllRegions,japanNagoya/bundleAllRegions,hongKong/bundleAllRegions readonly=- flush=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=japanKansai/directPurchase readonly=taiwan,hongKong flush=taiwan,hongKong pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C07",
            title: "Whole bundle revoked: Taiwan returns as the free region, Tokyo read-only",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save japanTokyo; snap; revoke b1 500 refunded; snap; replay",
            expected: "C07|snap now=1000 acct=A play=taiwan/bundleAllRegions,japanKansai/bundleAllRegions,japanTokyo/bundleAllRegions,japanNagoya/bundleAllRegions,hongKong/bundleAllRegions readonly=- flush=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick readonly=japanTokyo flush=japanTokyo pick=held:taiwan picks=p1:winner asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C08",
            title: "Ask to Buy waits without an error, then the approved bundle arrives",
            script: "acct kid; now 1000; grant p1 kid freeStarterPick taiwan 100 100 iPad; ask all; outcome pending; buy all; buy hongKong; snap; grant b1 kid bundleAllRegions all 5000 5000 -; now 5000; snap; buy all",
            expected: "C08|ask all=awaitingParent error=0|outcome pending=awaitingParentApproval error=0|buy all=awaitingParentBlocked|buy hongKong=allowed|snap now=1000 acct=kid play=taiwan/freeStarterPick readonly=- flush=- pick=held:taiwan picks=p1:winner asks=all:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=5000 acct=kid play=taiwan/bundleAllRegions,japanKansai/bundleAllRegions,japanTokyo/bundleAllRegions,japanNagoya/bundleAllRegions,hongKong/bundleAllRegions readonly=- flush=- pick=open picks=p1:released asks=all:approved revoked=- rejected=- isolated=0 deleted=0|buy all=alreadyEntitled"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C09",
            title: "Ask to Buy expires at the window edge, a clock moved back keeps it expired",
            script: "now 1000; ask hongKong; now 87399; snap; now 87400; snap; buy hongKong; now 2000; snap; outcome userCancelled; outcome failed",
            expected: "C09|ask hongKong=awaitingParent error=0|snap now=87399 acct=A play=- readonly=- flush=- pick=open picks=- asks=hongKong:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=87400 acct=A play=- readonly=- flush=- pick=open picks=- asks=hongKong:expired revoked=- rejected=- isolated=0 deleted=0|buy hongKong=allowed|snap now=87400 acct=A play=- readonly=- flush=- pick=open picks=- asks=hongKong:expired revoked=- rejected=- isolated=0 deleted=0|outcome userCancelled=none error=0|outcome failed=retryLater error=1"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C10",
            title: "Account B sees none of account A's grants; A's saves stay read-only",
            script: "grant d1 A directPurchase taiwan 100 100 -; grant f1 A familyShared all 100 100 -; save taiwan; save hongKong; acct B; now 1000; snap; pick japanTokyo iPad; snap; acct A; snap",
            expected: "C10|snap now=1000 acct=B play=- readonly=taiwan,hongKong flush=- pick=open picks=- asks=- revoked=- rejected=- isolated=2 deleted=0|pick japanTokyo=allowed|snap now=1000 acct=B play=japanTokyo/freeStarterPick readonly=taiwan,hongKong flush=- pick=held:japanTokyo picks=pick.iPad.1000:winner asks=- revoked=- rejected=- isolated=2 deleted=0|snap now=1000 acct=A play=taiwan/directPurchase,japanKansai/familyShared,japanTokyo/familyShared,japanNagoya/familyShared,hongKong/familyShared readonly=- flush=- pick=open picks=- asks=- revoked=- rejected=- isolated=1 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C11",
            title: "Blank, negative, early revocation, scope, early verification and unknown deliveries",
            script: "now 1000; grant <blank> A directPurchase taiwan 100 100 -; grant t2 A directPurchase japanTokyo -5 10 -; grant t3 A directPurchase hongKong 100 100 -; revoke t3 50 refunded; grant t4 A bundleAllRegions taiwan 100 100 -; grant t5 A directPurchase japanNagoya 300 200 -; grant t6 <blank> directPurchase japanKansai 100 100 -; revoke t9 500 refunded; now -7; snap",
            expected: "C11|now=rejected:negativeTimestamp|snap now=1000 acct=A play=hongKong/directPurchase readonly=- flush=- pick=open picks=- asks=- revoked=- rejected=<blank>:emptyTransactionID,revoke.t3:revocationBeforePurchase,revoke.t9:unknownTransaction,t2:negativeTimestamp,t4:scopeMismatch,t5:verifiedBeforePurchase,t6:emptyAccountToken isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C12",
            title: "Redelivery merges, a conflicting duplicate is dropped, the earliest revocation wins",
            script: "grant d1 A directPurchase taiwan 100 150 -; grant d1 A directPurchase taiwan 100 100 -; grant d2 A directPurchase japanTokyo 100 100 -; grant d2 A directPurchase hongKong 100 100 -; revoke d1 300 refunded; revoke d1 200 familySharingExited; revoke d1 200 refunded; now 1000; save taiwan; save japanTokyo; snap; replay",
            expected: "C12|snap now=1000 acct=A play=- readonly=taiwan,japanTokyo flush=taiwan pick=open picks=- asks=- revoked=d1:refunded rejected=d2:conflictingDuplicate isolated=0 deleted=0|replay=stable"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C13",
            title: "Leaving the family keeps the free Taiwan and the bought Hong Kong",
            script: "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant f1 A familyShared all 150 150 -; grant d1 A directPurchase hongKong 200 200 -; save taiwan; save japanKansai; save hongKong; save japanNagoya; snap; revoke f1 1000 familySharingExited; snap",
            expected: "C13|snap now=1000 acct=A play=taiwan/familyShared,japanKansai/familyShared,japanTokyo/familyShared,japanNagoya/familyShared,hongKong/directPurchase readonly=- flush=- pick=held:taiwan picks=p1:winner asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick,hongKong/directPurchase readonly=japanKansai,japanNagoya flush=japanKansai,japanNagoya pick=held:taiwan picks=p1:winner asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C14",
            title: "A TestFlight grant ends; the free pick is then still open",
            script: "now 1000; grant tf1 A promoOrTestFlight all 100 100 -; save japanNagoya; snap; buy japanTokyo; pick taiwan iPhone; revoke tf1 1000 entitlementExpired; snap; pick taiwan iPhone; snap",
            expected: "C14|snap now=1000 acct=A play=taiwan/promoOrTestFlight,japanKansai/promoOrTestFlight,japanTokyo/promoOrTestFlight,japanNagoya/promoOrTestFlight,hongKong/promoOrTestFlight readonly=- flush=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|buy japanTokyo=allowed|pick taiwan=alreadyEntitled|snap now=1000 acct=A play=- readonly=japanNagoya flush=japanNagoya pick=open picks=- asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0|pick taiwan=allowed|snap now=1000 acct=A play=taiwan/freeStarterPick readonly=japanNagoya flush=japanNagoya pick=held:taiwan picks=pick.iPhone.1000:winner asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C15",
            title: "Cooldown edge and a clock moved back",
            script: "grant d1 A directPurchase japanTokyo 100 100 -; save japanTokyo; revoke d1 1000 refunded; now 260199; snap; now 260200; snap; now 5000; snap; now -3",
            expected: "C15|snap now=260199 acct=A play=- readonly=japanTokyo flush=japanTokyo pick=open picks=- asks=- revoked=d1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- readonly=japanTokyo flush=- pick=open picks=- asks=- revoked=d1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- readonly=japanTokyo flush=- pick=open picks=- asks=- revoked=d1:refunded rejected=- isolated=0 deleted=0|now=rejected:negativeTimestamp"
        ),
        StoreKitFamilyRevocationStandardCase(
            id: "C16",
            title: "A refunded region is never the free one; re-buying is allowed",
            script: "grant d1 A directPurchase japanKansai 100 100 -; revoke d1 200 refunded; grant p9 A freeStarterPick japanKansai 250 250 iPad; now 300; save japanKansai; pick japanKansai iPhone; pick japanTokyo iPhone; snap; buy japanKansai; replay",
            expected: "C16|pick japanKansai=refundedRegionNotEligible|pick japanTokyo=allowed|snap now=300 acct=A play=japanTokyo/freeStarterPick readonly=japanKansai flush=japanKansai pick=held:japanTokyo picks=p9:released,pick.iPhone.300:winner asks=- revoked=d1:refunded rejected=- isolated=0 deleted=0|buy japanKansai=allowed|replay=stable"
        ),
    ]

    /// FNV-1a 64 of the sixteen expected lines joined with a line feed.
    public static let standardCasesDigestFNV1a64: UInt64 = 0xc2a04bb3c90893d0
}
