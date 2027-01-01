// Decision 1673 (docs/decisions/1673.md): IAP-2, the StoreKit 2 transaction
// coordinator for the single non-consumable "Unlock All Maps" (IAP-0 options
// 1A/2A/3A/4A/5A, decisions 1649, 1656 and 1660).
//
// Three layers, all in this one file:
//
// 1. `IAPStoreConfiguration`: the only place that holds the three values the
//    owner still has to confirm (product identifier, Family Sharing, first
//    locked build) and the paywall switch. The paywall is OFF by default: with
//    it off every region is open and the coordinator never calls the store or
//    the Keychain.
// 2. `IAPStoreClientProtocol` / `IAPKeychainStoreProtocol` /
//    `IAPCoordinatorClockProtocol`: what the coordinator needs from StoreKit 2,
//    the Keychain and the clock, as injectable cross-platform protocols.
// 3. `AppStoreIAPCoordinator`: the `@MainActor` state machine. It decides
//    nothing about entitlements itself: every verdict comes from
//    `AppStoreIAPEntitlementEngine` (ledger merge, purchase guard, free starter
//    claim, restore, offline access), `AppStoreOriginalBuildGate` (legacy
//    build exemption, evidence-based downgrade) and
//    `AppStoreStarterRegionInferenceEngine` (five-layer starter inference).
//
// The real StoreKit 2 adapter (`LiveStoreKit2Client`) is compiled only where
// StoreKit exists and the app runs (`canImport(StoreKit) && os(iOS)`); Linux
// and macOS SwiftPM builds see pure Foundation code.
//
// Invariants (tested in AppStoreIAPCoordinatorTests):
// - Paywall off, or a configuration that fails validation: everything open.
// - At most one purchase or restore is in flight; a second tap starts nothing.
// - A cancelled purchase is never an error.
// - Only a verified, unrevoked transaction of the configured product unlocks;
//   an unverified one neither grants nor revokes and is never finished.
// - Access is only taken away on evidence (a revocation, a store sync that
//   answered and no longer lists the purchase, or a verified app transaction
//   from another store environment); a network failure never does.
// - A purchase cached under one store environment (sandbox, Xcode, production)
//   unlocks nothing in another (decision 1836).
// - A transaction is finished only after what it changed was written, or its
//   write was tried; every other verified one is released (decision 1825).
// - Existing saves always open and save (4A), whatever the entitlement.
// - Snapshots and the audit trail carry no transaction identifier, signed
//   payload or free-form store text.

import Foundation
#if canImport(StoreKit) && os(iOS)
import StoreKit
#endif

// MARK: - Configuration

/// Why an `IAPStoreConfiguration` cannot be used to lock anything.
public enum IAPStoreConfigurationIssue: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case emptyProductID
    case malformedProductID
    case invalidFirstLockedBuild
    case negativeEntitlementCacheTTL
    case nonPositivePurchaseTimeout
}

/// Every store value the release decides, in one immutable place. Raising the
/// game to 0.8.0 means editing `IAPStoreConfiguration.current` and nothing else.
public struct IAPStoreConfiguration: Sendable, Equatable, Hashable, Codable {
    /// PENDING OWNER DECISION 1: the App Store Connect identifier of the single
    /// non-consumable. Never sent to the store while the paywall is off.
    public var allRegionsProductID: String
    /// PENDING OWNER DECISION 2: whether a `familyShared` transaction unlocks.
    /// Must equal the product's Family Sharing setting in App Store Connect
    /// (which cannot be turned off again once on).
    public var familySharingEnabled: Bool
    /// PENDING OWNER DECISION 3: the first build that locks regions. A player
    /// whose original production build is lower keeps everything for free.
    /// `nil`: no build is exempt.
    public var firstLockedBuild: Int?
    /// How long a store confirmation counts as fresh. Staleness only asks for a
    /// quiet re-read; it never locks a bought region.
    public var entitlementCacheTTLSeconds: Int64
    /// How long a purchase or restore may stay unanswered before the interface
    /// is released. A late answer is still applied.
    public var purchaseTimeoutSeconds: Int64
    /// The master switch. `false` (0.7.0): every region is free and the
    /// coordinator is inert.
    public var isPaywallEnabled: Bool

    public init(
        allRegionsProductID: String,
        familySharingEnabled: Bool,
        firstLockedBuild: Int?,
        entitlementCacheTTLSeconds: Int64 = IAPStoreConfiguration.defaultEntitlementCacheTTLSeconds,
        purchaseTimeoutSeconds: Int64 = IAPStoreConfiguration.defaultPurchaseTimeoutSeconds,
        isPaywallEnabled: Bool = false
    ) {
        self.allRegionsProductID = allRegionsProductID
        self.familySharingEnabled = familySharingEnabled
        self.firstLockedBuild = firstLockedBuild
        self.entitlementCacheTTLSeconds = entitlementCacheTTLSeconds
        self.purchaseTimeoutSeconds = purchaseTimeoutSeconds
        self.isPaywallEnabled = isPaywallEnabled
    }

    public static let defaultEntitlementCacheTTLSeconds: Int64 = 86_400
    public static let defaultPurchaseTimeoutSeconds: Int64 = 120
    /// Stands in until App Store Connect has the real identifier.
    public static let placeholderAllRegionsProductID = "unlock_all_maps"

    /// The configuration the app ships with. THE ONE PLACE TO EDIT FOR 0.8.0:
    /// set the three confirmed values, then turn `isPaywallEnabled` on.
    public static let current = IAPStoreConfiguration(
        allRegionsProductID: placeholderAllRegionsProductID,
        familySharingEnabled: false,
        firstLockedBuild: nil,
        entitlementCacheTTLSeconds: defaultEntitlementCacheTTLSeconds,
        purchaseTimeoutSeconds: defaultPurchaseTimeoutSeconds,
        isPaywallEnabled: false
    )

    /// Empty when the configuration may lock regions.
    public var validationIssues: [IAPStoreConfigurationIssue] {
        var issues: [IAPStoreConfigurationIssue] = []
        if allRegionsProductID.isEmpty {
            issues.append(.emptyProductID)
        } else if !Self.isWellFormedProductID(allRegionsProductID) {
            issues.append(.malformedProductID)
        }
        if let firstLockedBuild, firstLockedBuild <= 1 { issues.append(.invalidFirstLockedBuild) }
        if entitlementCacheTTLSeconds < 0 { issues.append(.negativeEntitlementCacheTTL) }
        if purchaseTimeoutSeconds <= 0 { issues.append(.nonPositivePurchaseTimeout) }
        return issues
    }

    /// The paywall only locks when it is switched on AND the configuration is
    /// valid. A broken configuration fails open: players are never put behind
    /// a wall they cannot buy their way through.
    public var isPaywallActive: Bool { isPaywallEnabled && validationIssues.isEmpty }

    /// ASCII letters, digits, `.`, `_` and `-`; 1 to 255 characters.
    public static func isWellFormedProductID(_ identifier: String) -> Bool {
        let bytes = Array(identifier.utf8)
        guard (1...255).contains(bytes.count) else { return false }
        return bytes.allSatisfy(isSafeTokenByte)
    }

    static func isSafeTokenByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"):
            return true
        default:
            return false
        }
    }
}

// MARK: - Store client values

/// A transaction StoreKit 2 verified, as plain values. Times are whole Unix
/// seconds; `purchaseDate` is the ORIGINAL purchase date, which does not move
/// when the same purchase is delivered again.
public struct IAPVerifiedTransaction: Sendable, Equatable, Hashable, Codable {
    public var productID: String
    public var transactionID: UInt64
    public var originalID: UInt64
    public var purchaseDate: Int64
    /// Set when Apple refunded the purchase or the family share ended.
    public var revocationDate: Int64?
    public var isUpgraded: Bool
    public var ownershipType: AppStorePaidOwnershipKind

    public init(
        productID: String,
        transactionID: UInt64,
        originalID: UInt64,
        purchaseDate: Int64,
        revocationDate: Int64? = nil,
        isUpgraded: Bool = false,
        ownershipType: AppStorePaidOwnershipKind = .purchased
    ) {
        self.productID = productID
        self.transactionID = transactionID
        self.originalID = originalID
        self.purchaseDate = purchaseDate
        self.revocationDate = revocationDate
        self.isUpgraded = isUpgraded
        self.ownershipType = ownershipType
    }
}

/// What the store answers to a purchase, or delivers later. (Named apart from
/// decision 1522's ledger record `IAPTransactionEvent`, which this is mapped
/// into.)
public enum IAPStoreTransactionEvent: Sendable, Equatable, Hashable, Codable {
    case verified(IAPVerifiedTransaction)
    /// The signature check failed: never trusted, to grant or to revoke.
    case unverified(productID: String, reason: String)
    /// Ask to Buy or another deferred approval: not an error, nothing charged yet.
    case pending
    /// The player closed the sheet: not an error either.
    case userCancelled
    case networkError
    case storeUnavailable
}

/// What the store page shows. The price is the store's own localized text.
public struct IAPStoreProductInfo: Sendable, Equatable, Hashable, Codable {
    public var productID: String
    public var displayName: String
    public var displayPrice: String
    public var isFamilyShareable: Bool

    public init(productID: String, displayName: String, displayPrice: String, isFamilyShareable: Bool) {
        self.productID = productID
        self.displayName = displayName
        self.displayPrice = displayPrice
        self.isFamilyShareable = isFamilyShareable
    }
}

public enum IAPStoreProductFetchResult: Sendable, Equatable {
    case found(IAPStoreProductInfo)
    case notFound
    case networkError
    case storeUnavailable
}

/// The answer to Restore Purchases. `synced` means the store itself answered:
/// its list is complete for this Apple Account.
public enum IAPStoreSyncResult: Sendable, Equatable {
    case synced([IAPStoreTransactionEvent])
    case userCancelled
    case networkError
    case storeUnavailable
}

/// The device's current entitlements. An empty list here proves nothing (the
/// local store cache can be cold), so it never takes access away.
public enum IAPStoreEntitlementsResult: Sendable, Equatable {
    case entitlements([IAPStoreTransactionEvent])
    case networkError
    case storeUnavailable
}

public enum IAPStoreAppTransactionResult: Sendable, Equatable {
    case verified(originalAppVersion: String?, environment: AppStoreTransactionEnvironment)
    case unverified
    case unavailable
}

extension AppStoreTransactionEnvironment {
    /// Decision 1844: the number the game knows a store transaction by, for
    /// its `id` and its `originalID` alike. Xcode's local store counts from 0,
    /// which the coordinator refuses as malformed, so there every number moves
    /// up by one. Everywhere else it is the store's own, 0 included.
    ///
    /// Two numbers never become the same one, and none becomes the ledger's
    /// pending placeholder: the last number below it, with nowhere left to
    /// go, takes the 0 and is refused.
    func transactionNumber(_ storeID: UInt64) -> UInt64 {
        let placeholder = UInt64(AppStoreIAPCoordinator.pendingPlaceholderTransactionID)
        guard self == .xcode, storeID < placeholder else { return storeID }
        return storeID + 1 < placeholder ? storeID + 1 : 0
    }
}

// MARK: - Injectable protocols

/// Everything the coordinator asks of StoreKit 2. No method throws: a failure
/// is a value, so no store error text can leak into the game.
public protocol IAPStoreClientProtocol: Sendable {
    /// `Product.products(for:)`.
    func fetchProduct(productID: String) async -> IAPStoreProductFetchResult
    /// `Product.purchase()`.
    func purchase(productID: String) async -> IAPStoreTransactionEvent
    /// `AppStore.sync()`, then the account's transactions, revoked ones included.
    func syncAndRestore() async -> IAPStoreSyncResult
    /// `Transaction.currentEntitlements`, revoked transactions included when known.
    func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult
    /// `AppTransaction.shared`.
    func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult
    /// `Transaction.updates`.
    func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent>
    /// `Transaction.finish()` for a transaction delivered earlier.
    func finish(transactionID: UInt64) async
    /// Decision 1825: the coordinator will not finish this delivery (another
    /// product, or numbers that make no sense). The client lets go of what it
    /// keeps for it; the store still counts it as unfinished.
    func release(transactionID: UInt64) async
}

extension IAPStoreClientProtocol {
    /// Nothing to do for a client that keeps nothing.
    public func release(transactionID: UInt64) async {}
}

/// The Keychain, reduced to what the coordinator stores: the free starter map
/// (five-layer fallback, layer 2) and its entitlement cache.
public protocol IAPKeychainStoreProtocol: Sendable {
    /// `nil` when nothing is stored; throws when the Keychain cannot be read.
    func readData(forKey key: String) throws -> Data?
    func writeData(_ data: Data, forKey key: String) throws
}

/// The clock, so tests decide what time it is and when a timeout fires.
@MainActor
public protocol IAPCoordinatorClockProtocol: Sendable {
    func nowUnixSeconds() -> Int64
    /// Returns after `seconds`; throws when the task is cancelled first.
    func sleep(seconds: Int64) async throws
}

public struct IAPSystemClock: IAPCoordinatorClockProtocol {
    public nonisolated init() {}

    public func nowUnixSeconds() -> Int64 {
        let seconds = Date().timeIntervalSince1970.rounded(.down)
        guard seconds.isFinite, seconds >= 0, seconds < 9_000_000_000_000 else { return 0 }
        return Int64(seconds)
    }

    public func sleep(seconds: Int64) async throws {
        let bounded = UInt64(min(max(seconds, 0), 31_536_000))
        try await Task.sleep(nanoseconds: bounded * 1_000_000_000)
    }
}

// MARK: - Coordinator values

/// What could not be done. A cancelled purchase and a pending approval are
/// not failures and never appear here.
public enum IAPCoordinatorFailure: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case networkUnavailable
    case storeUnavailable
    case verificationFailed
    /// The store answered with a transaction that grants nothing (revoked,
    /// another product, or a family share while Family Sharing is off).
    case purchaseNotGranted
    /// No answer in time. If the purchase completes later it still unlocks.
    case timedOut
}

/// What the store screen shows.
public enum IAPCoordinatorPhase: Sendable, Equatable, Codable {
    case idle
    case purchasing
    case restoring
    /// The last purchase waits for a parent or the bank.
    case awaitingApproval
    case purchaseCompleted
    case restoreCompleted(IAPRestoreOutcome)
    case failed(IAPCoordinatorFailure)
}

public enum IAPPurchaseFlowResult: Sendable, Equatable {
    case purchased
    case awaitingApproval
    case userCancelled
    /// Decided before the store was asked: already owned, or already waiting.
    case blocked(IAPPurchaseVerdict)
    /// Another purchase or restore is running: this tap started nothing.
    case ignoredOperationInFlight
    case paywallDisabled
    case failed(IAPCoordinatorFailure)

    /// Only a failure may show an error message (Guideline 3.1.1).
    public var shouldPresentError: Bool {
        if case .failed = self { return true }
        return false
    }
}

public enum IAPRestoreFlowResult: Sendable, Equatable {
    case completed(IAPRestoreOutcome)
    case userCancelled
    case ignoredOperationInFlight
    case paywallDisabled
}

public enum IAPRefreshFlowResult: Sendable, Equatable {
    case refreshed
    /// The store could not be reached: the cache stands as it was.
    case keptCacheStoreUnreachable
    case ignoredRefreshInFlight
    case paywallDisabled
}

public enum IAPStarterClaimFlowResult: Sendable, Equatable {
    /// `mapIDForLocalPreferences` is what the app writes to its own launcher
    /// preference (layer 1); the Keychain (layer 2) is already written, or
    /// its write is queued off the main thread.
    case claimed(region: IAPRegion, mapIDForLocalPreferences: String)
    case blocked(IAPPurchaseVerdict)
    /// The Keychain could not be read, so whether a free region was already
    /// chosen is unknown: nothing is spent or overwritten blind. Try again.
    case storageUnavailable
    case paywallDisabled
}

/// Why a region is open or closed.
public enum IAPRegionAccessOrigin: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case paywallDisabled
    case legacyFreeAccess
    case purchasedBundle
    case familySharedBundle
    case freeStarter
    /// This account's purchase was refunded: existing saves go on, new games
    /// are locked, and the region is no free pick. After a family share ends
    /// a region is `.locked`, as never bought (decision 1856).
    case revokedExistingSavesOnly
    case locked
}

public struct IAPRegionAccess: Sendable, Equatable, Hashable, Codable {
    public var region: IAPRegion
    public var origin: IAPRegionAccessOrigin
    public var canStartNewGame: Bool
    /// Always `true` (4A): no entitlement change closes a save.
    public var canOpenExistingSave: Bool
    /// Always `true` (4A).
    public var canSaveExistingGame: Bool
}

/// Why access was lost, for the one-time notice.
public enum IAPEntitlementLossCause: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case refunded
    case familySharingExited
    /// The store answered a restore and this Apple Account has no purchase.
    case notOwnedConfirmed
}

public enum IAPProductAvailability: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case notLoaded
    case loading
    case available
    case notFound
    case unavailable
}

public enum IAPStorageHealth: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case healthy
    /// The Keychain could not be read: the cache on disk is left untouched
    /// until a read succeeds.
    case readFailed
    /// The last write failed: the state lives in memory and is written again
    /// at the next change.
    case writeFailed
}

/// A closed vocabulary for a failed signature check; the store's own text is
/// never kept.
public enum IAPVerificationFailureReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case revokedCertificate
    case invalidCertificateChain
    case invalidDeviceVerification
    case invalidEncoding
    case invalidSignature
    case missingRequiredProperties
    case other

    public init(storeReason: String) {
        self = Self.allCases.first { $0 != .other && $0.rawValue == storeReason } ?? .other
    }
}

public enum IAPAuditKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case coordinatorStarted
    case paywallDisabledNoOp
    case configurationInvalidFailOpen
    case persistedStateLoaded
    case persistedStateCorruptRecovered
    case storageReadFailed
    case storageWriteFailed
    case storageRecovered
    case starterResolved
    case starterLatched
    case starterClaimed
    case starterClaimBlocked
    case productLoaded
    case productUnavailable
    case familySharingConfigurationMismatch
    case purchaseStarted
    case purchaseBlocked
    case duplicateRequestIgnored
    case purchaseCancelled
    case purchaseFailed
    case purchaseTimedOut
    case latePurchaseResult
    case restoreStarted
    case restoreCompleted
    case restoreCancelled
    case restoreKeptLocalCache
    case refreshCompleted
    case refreshKeptCache
    case entitlementGranted
    case entitlementRevoked
    case entitlementPending
    case unverifiedRejected
    case foreignProductIgnored
    case familySharedIgnored
    case upgradedIgnored
    case malformedRejected
    case staleEntitlementDropped
    case legacyFreeAccessGranted
    case legacyFreeAccessNotGranted
    case transactionFinished
    case storeEventIgnored
}

/// One line of the audit trail. `detail` is assembled from enum names and
/// small integers only.
public struct IAPAuditEntry: Sendable, Equatable, Hashable, Codable {
    public var sequence: Int
    public var atUnixSec: Int64
    public var kind: IAPAuditKind
    public var detail: String
}

/// Everything a store screen needs, already decided: the screen binds to it
/// and holds no rule of its own.
public struct IAPCoordinatorSnapshot: Sendable, Equatable, Codable {
    public var isPaywallActive: Bool
    public var configurationIssues: [IAPStoreConfigurationIssue]
    public var phase: IAPCoordinatorPhase
    public var isBusy: Bool
    /// Every region, in `IAPRegion.allCases` order.
    public var regions: [IAPRegionAccess]
    public var unlockOrigin: AppStoreEffectiveUnlockOrigin
    public var starterRegion: IAPRegion?
    public var starterSource: IAPStarterRegionSource
    /// Regions the free pick may still take, in `IAPRegion.allCases` order.
    public var claimableStarterRegions: [IAPRegion]
    /// Show the free pick (there is something left to choose).
    public var needsStarterSelection: Bool
    /// The starter's map identifier, for the app to mirror into its own
    /// launcher preference (layer 1).
    public var starterMapIDForLocalPreferences: String?
    public var isAwaitingApproval: Bool
    /// A purchase timed out and has not answered yet; it may still complete.
    public var isPurchaseStillProcessing: Bool
    public var purchaseVerdict: IAPPurchaseVerdict
    public var canPurchase: Bool
    public var canRestore: Bool
    public var product: IAPStoreProductInfo?
    public var productAvailability: IAPProductAvailability
    public var revokedRegions: [IAPRegion]
    /// Set once when paid access is lost; cleared by `acknowledgeEntitlementLossNotice()`.
    public var entitlementLossNotice: IAPEntitlementLossCause?
    public var offlineAccess: IAPOfflineAccess?
    public var lastVerifiedAtUnixSec: Int64
    public var needsRefresh: Bool
    public var storageHealth: IAPStorageHealth
    public var storeEnvironment: AppStoreTransactionEnvironment?
    public var rejectedUnverifiedCount: Int
    public var auditTrail: [IAPAuditEntry]

    public func access(for region: IAPRegion) -> IAPRegionAccess? {
        regions.first { $0.region == region }
    }

    /// Regions where a new game may start, in `IAPRegion.allCases` order.
    public var newGameRegions: [IAPRegion] {
        regions.filter(\.canStartNewGame).map(\.region)
    }
}

extension AppStoreTransactionEnvironment {
    /// The same fact in the deep-link sandbox guard's vocabulary (decision
    /// 1565), for `DeepLinkSandboxLaunchSignals.storeEnvironment`.
    public var deepLinkSandboxStoreEnvironment: DeepLinkSandboxStoreEnvironment {
        switch self {
        case .production: return .production
        case .sandbox: return .sandbox
        case .xcode: return .xcode
        }
    }
}

// MARK: - Coordinator

/// The StoreKit 2 transaction coordinator. All state lives on the main actor;
/// every `await` re-reads it afterwards, and every store event is applied
/// through one idempotent path, so deliveries may arrive in any order and any
/// number of times.
@MainActor
public final class AppStoreIAPCoordinator {
    public nonisolated static let freeMapKeychainKey = "iap.freeMap.v1"
    public nonisolated static let stateKeychainKey = "iap.coordinatorState.v1"
    public static let auditTrailCapacity = 64
    static let persistedSchemaVersion = 1
    /// The ledger key of the one pending request (the store gives a pending
    /// purchase no identifier). No real transaction uses this number.
    nonisolated static let pendingPlaceholderTransactionID = Int64.max

    public let configuration: IAPStoreConfiguration
    /// Called after every change, with the new snapshot.
    public var onSnapshotChange: (@MainActor (IAPCoordinatorSnapshot) -> Void)?
    /// The last five-layer inference, with its skipped candidates, for diagnostics.
    public private(set) var lastStarterInference: AppStoreStarterInferenceResult?

    private typealias Engine = AppStoreIAPEntitlementEngine
    private typealias StarterEngine = AppStoreStarterRegionInferenceEngine

    private let client: any IAPStoreClientProtocol
    private let keychainIO: IAPKeychainIO
    private let clock: any IAPCoordinatorClockProtocol

    // Entitlement state (persisted).
    private var ledger = IAPLedger()
    private var cachedUnlock = AppStoreCachedUnlockState()
    private var ownershipByOriginalID: [Int64: AppStorePaidOwnershipKind] = [:]
    private var pendingSinceUnixSec: Int64?
    private var entitlementLossNotice: IAPEntitlementLossCause?
    private var storeEnvironment: AppStoreTransactionEnvironment?

    // Decision 1836: which environment the cache is from (never persisted).
    /// This launch's app transaction has named `storeEnvironment`.
    private var isStoreEnvironmentConfirmed = false
    /// Purchases known only from the cache: this launch's store has not
    /// delivered them.
    private var cacheOnlyOriginalIDs: Set<Int64> = []

    // Starter inputs.
    private var localEvidence = AppStoreStarterInferenceInput()
    private var keychainFreeMapID: String?

    // Flow state (never persisted).
    private var phase: IAPCoordinatorPhase = .idle
    private var phaseGeneration = 0
    private var inFlight: InFlightOperation?
    private var nextGeneration = 1
    private var purchaseStillProcessing = false
    private var isRefreshing = false
    private var isPrepared = false
    private var updatesTask: Task<Void, Never>?
    private var product: IAPStoreProductInfo?
    private var productAvailability: IAPProductAvailability = .notLoaded
    private var offlineAccess: IAPOfflineAccess?
    private var rejectedUnverifiedCount = 0

    // Storage bookkeeping.
    private var storageHealth: IAPStorageHealth = .healthy
    private var stateReadFailed = false
    private var freeMapReadFailed = false
    /// What the Keychain holds of each key, or will once the queued writes are done.
    private var lastPersisted: [StorageKey: Data] = [:]
    /// Keys whose last write failed.
    private var failedWrites: Set<StorageKey> = []
    /// Background mode only: writes not done yet, oldest first, and the tasks
    /// that work through them and read again what could not be read.
    private var queuedWrites: [QueuedWrite] = []
    private var writeTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?

    private var auditTrail: [IAPAuditEntry] = []
    private var auditSequence = 0

    public init(
        configuration: IAPStoreConfiguration = .current,
        client: any IAPStoreClientProtocol,
        keychain: any IAPKeychainStoreProtocol,
        clock: any IAPCoordinatorClockProtocol = IAPSystemClock(),
        keychainIOMode: IAPKeychainIOMode = .platformDefault
    ) {
        self.configuration = configuration
        self.client = client
        keychainIO = IAPKeychainIO(store: keychain, mode: keychainIOMode)
        self.clock = clock
    }

    /// Whether anything can be locked at all.
    public var isPaywallActive: Bool { configuration.isPaywallActive }

    // MARK: Lifecycle

    /// Call once at launch, and again whenever the local starter evidence
    /// (launcher preference, opened air routes, saves) changes. Loads the
    /// cache, resolves the free starter, starts listening for transactions
    /// and re-reads the store. Offline, the cache stands.
    public func start(localEvidence: AppStoreStarterInferenceInput = AppStoreStarterInferenceInput()) async {
        self.localEvidence = localEvidence
        guard isPaywallActive else {
            if !isPrepared {
                isPrepared = true
                audit(configuration.isPaywallEnabled ? .configurationInvalidFailOpen : .paywallDisabledNoOp, "op=start")
            }
            publish()
            return
        }
        if isPrepared {
            resolveStarter()
            persist()
        } else {
            await prepare()
        }
        startListeningForTransactionUpdates()
        publish()
        await refreshEntitlements()
    }

    /// Stops listening for transactions. `start` listens again.
    public func stop() {
        updatesTask?.cancel()
        updatesTask = nil
    }

    /// Decision 1825: loads the cache without holding the main thread. A free
    /// pick made during the wait has loaded it already; then this read, which
    /// may be older, is dropped.
    private func prepare() async {
        guard !isPrepared else { return }
        guard keychainIO.mode == .background else { return prepareNow() }
        let freeMap = await keychainIO.read(StorageKey.freeMap.item)
        let state = await keychainIO.read(StorageKey.state.item)
        guard !isPrepared else { return }
        prepare(freeMap: freeMap, state: state)
    }

    /// The same for a caller that must answer at once (the free pick): in the
    /// background mode it waits for the Keychain only if tapped before the
    /// launch's own read is back.
    private func prepareNow() {
        guard !isPrepared else { return }
        prepare(freeMap: keychainIO.readNow(StorageKey.freeMap.item), state: keychainIO.readNow(StorageKey.state.item))
    }

    private func prepare(freeMap: IAPKeychainRead, state: IAPKeychainRead) {
        isPrepared = true
        loadPersistedState(freeMap: freeMap, state: state)
        applyFamilySharingPolicyToCache()
        resyncPaidOwnership()
        resolveStarter()
        audit(.coordinatorStarted, "familySharing=\(configuration.familySharingEnabled ? 1 : 0) legacyCutoff=\(configuration.firstLockedBuild.map(String.init) ?? "none")")
        persist()
    }

    private func startListeningForTransactionUpdates() {
        guard updatesTask == nil else { return }
        let stream = client.transactionUpdatesStream()
        updatesTask = Task { @MainActor [weak self] in
            for await event in stream {
                guard let self else { return }
                await self.handleTransactionUpdate(event)
            }
        }
    }

    // MARK: Snapshot and access

    public func snapshot() -> IAPCoordinatorSnapshot {
        let now = clock.nowUnixSeconds()
        let judged = evaluationLedger(nowSec: now)
        let engineSnapshot = Engine.snapshot(of: judged)
        let active = isPaywallActive
        let legacy = cachedUnlock.legacyFreeAccessVerified
        let verdict = purchaseVerdict()
        let claimable = active && !legacy
            ? IAPRegion.allCases.filter { Engine.claimStarter($0, ledger: judged).verdict == .allowedFreeClaim }
            : []
        return IAPCoordinatorSnapshot(
            isPaywallActive: active,
            configurationIssues: configuration.validationIssues,
            phase: phase,
            isBusy: inFlight != nil,
            regions: IAPRegion.allCases.map { regionAccess($0, engineSnapshot: engineSnapshot) },
            unlockOrigin: active ? cachedUnlock.effectiveOrigin : .locked,
            starterRegion: active ? engineSnapshot.starterRegion : nil,
            starterSource: active ? engineSnapshot.starterSource : .unselectedFirstLaunch,
            claimableStarterRegions: claimable,
            needsStarterSelection: !claimable.isEmpty,
            starterMapIDForLocalPreferences: active ? engineSnapshot.starterRegion.map(StarterEngine.canonicalAirMapID(for:)) : nil,
            isAwaitingApproval: active && isPendingActive(nowSec: now) && !engineSnapshot.bundleActive,
            isPurchaseStillProcessing: purchaseStillProcessing,
            purchaseVerdict: verdict,
            canPurchase: active && inFlight == nil && !purchaseStillProcessing && verdict == .allowedPurchase,
            canRestore: active && inFlight == nil,
            product: product,
            productAvailability: productAvailability,
            revokedRegions: active ? engineSnapshot.revokedRegions : [],
            entitlementLossNotice: entitlementLossNotice,
            offlineAccess: offlineAccess,
            lastVerifiedAtUnixSec: ledger.lastVerifiedAtUnixSec,
            needsRefresh: active && isCacheStale(nowSec: now),
            storageHealth: storageHealth,
            storeEnvironment: storeEnvironment,
            rejectedUnverifiedCount: rejectedUnverifiedCount,
            auditTrail: auditTrail
        )
    }

    /// What `region` allows right now.
    public func access(for region: IAPRegion) -> IAPRegionAccess {
        let engineSnapshot = Engine.snapshot(of: evaluationLedger(nowSec: clock.nowUnixSeconds()))
        return regionAccess(region, engineSnapshot: engineSnapshot)
    }

    public func canStartNewGame(in region: IAPRegion) -> Bool {
        access(for: region).canStartNewGame
    }

    /// Always `true`: IAP-0 option 4A. A refund, a family exit, an account
    /// switch or a broken cache never closes a save the player already has.
    public func canOpenExistingSave(in region: IAPRegion) -> Bool {
        access(for: region).canOpenExistingSave
    }

    private func regionAccess(_ region: IAPRegion, engineSnapshot: IAPEntitlementSnapshot) -> IAPRegionAccess {
        let origin: IAPRegionAccessOrigin
        if !isPaywallActive {
            origin = .paywallDisabled
        } else if cachedUnlock.legacyFreeAccessVerified {
            origin = .legacyFreeAccess
        } else if engineSnapshot.bundleActive {
            origin = cachedUnlock.paidOwnership == .familyShared ? .familySharedBundle : .purchasedBundle
        } else if engineSnapshot.starterRegion == region {
            origin = .freeStarter
        } else if engineSnapshot.revokedRegions.contains(region) {
            origin = .revokedExistingSavesOnly
        } else {
            origin = .locked
        }
        let open = origin != .revokedExistingSavesOnly && origin != .locked
        return IAPRegionAccess(
            region: region,
            origin: origin,
            canStartNewGame: open,
            canOpenExistingSave: true,
            canSaveExistingGame: true
        )
    }

    /// The engine's purchase guard, after the two things it cannot know.
    /// Decision 1791: judges the persisted `ledger` (without the Ask to Buy
    /// placeholder) so a pending approval never blocks another attempt —
    /// StoreKit does not notify the app when a parent declines, and lists each
    /// request separately without double charging.
    private func purchaseVerdict() -> IAPPurchaseVerdict {
        guard isPaywallActive else { return .notPurchasable }
        // A legacy player already has everything: never charge for it.
        if cachedUnlock.legacyFreeAccessVerified { return .alreadyOwnedBlocked }
        return Engine.evaluatePurchase(.bundle, ledger: ledger).verdict
    }

    // MARK: Phase acknowledgement

    /// The player dismissed a result or an error: back to idle. Does nothing
    /// while a purchase or restore is running.
    public func acknowledgePhase() {
        guard inFlight == nil, phase != .idle else { return }
        phase = .idle
        phaseGeneration = 0
        publish()
    }

    /// The player saw the notice that paid access was lost.
    public func acknowledgeEntitlementLossNotice() {
        guard entitlementLossNotice != nil else { return }
        entitlementLossNotice = nil
        persist()
        publish()
    }

    // MARK: Product

    /// Loads the product's name and localized price for the store screen.
    @discardableResult
    public func loadProduct() async -> IAPStoreProductFetchResult? {
        guard isPaywallActive else {
            audit(.paywallDisabledNoOp, "op=loadProduct")
            return nil
        }
        guard productAvailability != .loading else { return nil }
        productAvailability = .loading
        publish()
        let result = await client.fetchProduct(productID: configuration.allRegionsProductID)
        switch result {
        case .found(let info):
            product = info
            productAvailability = .available
            audit(.productLoaded, "familyShareable=\(info.isFamilyShareable ? 1 : 0)")
            if info.isFamilyShareable != configuration.familySharingEnabled {
                audit(.familySharingConfigurationMismatch, "store=\(info.isFamilyShareable ? 1 : 0) configuration=\(configuration.familySharingEnabled ? 1 : 0)")
            }
        case .notFound:
            productAvailability = .notFound
            audit(.productUnavailable, "reason=notFound")
        case .networkError:
            productAvailability = product == nil ? .unavailable : .available
            audit(.productUnavailable, "reason=networkError")
        case .storeUnavailable:
            productAvailability = product == nil ? .unavailable : .available
            audit(.productUnavailable, "reason=storeUnavailable")
        }
        publish()
        return result
    }

    // MARK: Purchase

    /// Buys "Unlock All Maps". At most one purchase or restore runs at a time;
    /// a tap while one runs returns `.ignoredOperationInFlight` and reaches no
    /// store call. Cancelling is silent; a deferred approval is not an error.
    @discardableResult
    public func purchaseAllRegions() async -> IAPPurchaseFlowResult {
        guard isPaywallActive else {
            audit(.paywallDisabledNoOp, "op=purchase")
            return .paywallDisabled
        }
        await prepare()
        guard inFlight == nil, !purchaseStillProcessing else {
            audit(.duplicateRequestIgnored, "op=purchase running=\(inFlight?.kind.rawValue ?? "purchaseStillProcessing")")
            return .ignoredOperationInFlight
        }
        let verdict = purchaseVerdict()
        guard verdict == .allowedPurchase else {
            audit(.purchaseBlocked, "verdict=\(verdict.rawValue)")
            publish()
            return .blocked(verdict)
        }

        let generation = beginOperation(.purchase, phase: .purchasing)
        audit(.purchaseStarted, "generation=\(generation)")
        publish()

        let client = self.client
        let productID = configuration.allRegionsProductID
        let outcome = await race(
            timeoutSeconds: configuration.purchaseTimeoutSeconds,
            onLateValue: { [weak self] event in
                await self?.handleLatePurchaseResult(event, generation: generation)
            },
            operation: { await client.purchase(productID: productID) }
        )

        let result: IAPPurchaseFlowResult
        switch outcome {
        case .timedOut:
            purchaseStillProcessing = true
            audit(.purchaseTimedOut, "generation=\(generation)")
            result = .failed(.timedOut)
        case .value(let event):
            result = await applyPurchaseEvent(event)
        }
        endOperation(generation, phase: Self.phase(after: result))
        publish()
        return result
    }

    private func applyPurchaseEvent(_ event: IAPStoreTransactionEvent) async -> IAPPurchaseFlowResult {
        switch event {
        case .verified, .unverified, .pending:
            let ingested = ingest(event, source: .purchase)
            await persistAndSettle()
            await finish(ingested)
            switch ingested.disposition {
            case .granted: return .purchased
            case .pending: return .awaitingApproval
            case .rejectedUnverified:
                audit(.purchaseFailed, "failure=\(IAPCoordinatorFailure.verificationFailed.rawValue)")
                return .failed(.verificationFailed)
            case .revoked, .ignored:
                audit(.purchaseFailed, "failure=\(IAPCoordinatorFailure.purchaseNotGranted.rawValue)")
                return .failed(.purchaseNotGranted)
            }
        case .userCancelled:
            audit(.purchaseCancelled, "error=0")
            return .userCancelled
        case .networkError:
            reconcile(.unavailableOffline)
            audit(.purchaseFailed, "failure=\(IAPCoordinatorFailure.networkUnavailable.rawValue)")
            return .failed(.networkUnavailable)
        case .storeUnavailable:
            reconcile(.unavailableOffline)
            audit(.purchaseFailed, "failure=\(IAPCoordinatorFailure.storeUnavailable.rawValue)")
            return .failed(.storeUnavailable)
        }
    }

    /// The store answered a purchase after its timeout. A verified purchase
    /// still unlocks and is finished; the screen changes only if it still
    /// shows that purchase's timeout.
    private func handleLatePurchaseResult(_ event: IAPStoreTransactionEvent, generation: Int) async {
        purchaseStillProcessing = false
        audit(.latePurchaseResult, "generation=\(generation) event=\(Self.label(of: event))")
        let result = await applyPurchaseEvent(event)
        if inFlight == nil, phaseGeneration == generation {
            phase = Self.phase(after: result)
        }
        publish()
    }

    private static func phase(after result: IAPPurchaseFlowResult) -> IAPCoordinatorPhase {
        switch result {
        case .purchased: return .purchaseCompleted
        case .awaitingApproval: return .awaitingApproval
        case .failed(let failure): return .failed(failure)
        case .userCancelled, .blocked, .ignoredOperationInFlight, .paywallDisabled: return .idle
        }
    }

    // MARK: Restore

    /// Restore Purchases. The store's answer is complete for this Apple
    /// Account: purchases it lists are unlocked, revocations it lists are
    /// applied, and a cached purchase it no longer lists is dropped. With no
    /// network, or no answer in time, the cache stands.
    @discardableResult
    public func restorePurchases() async -> IAPRestoreFlowResult {
        guard isPaywallActive else {
            audit(.paywallDisabledNoOp, "op=restore")
            return .paywallDisabled
        }
        await prepare()
        guard inFlight == nil else {
            audit(.duplicateRequestIgnored, "op=restore running=\(inFlight?.kind.rawValue ?? "none")")
            return .ignoredOperationInFlight
        }
        let generation = beginOperation(.restore, phase: .restoring)
        audit(.restoreStarted, "generation=\(generation)")
        publish()

        let client = self.client
        let outcome = await race(
            timeoutSeconds: configuration.purchaseTimeoutSeconds,
            onLateValue: { [weak self] sync in
                await self?.handleLateRestoreResult(sync)
            },
            operation: { await client.syncAndRestore() }
        )

        let result: IAPRestoreFlowResult
        switch outcome {
        case .timedOut:
            result = .completed(keepLocalCacheAfterUnreachableRestore(reason: "timedOut"))
        case .value(let sync):
            result = await applySyncResult(sync)
        }
        switch result {
        case .completed(let restoreOutcome):
            endOperation(generation, phase: .restoreCompleted(restoreOutcome))
        case .userCancelled, .ignoredOperationInFlight, .paywallDisabled:
            endOperation(generation, phase: .idle)
        }
        publish()
        return result
    }

    private func handleLateRestoreResult(_ sync: IAPStoreSyncResult) async {
        _ = await applySyncResult(sync)
        publish()
    }

    private func applySyncResult(_ sync: IAPStoreSyncResult) async -> IAPRestoreFlowResult {
        switch sync {
        case .userCancelled:
            audit(.restoreCancelled, "error=0")
            return .userCancelled
        case .networkError:
            return .completed(keepLocalCacheAfterUnreachableRestore(reason: "networkError"))
        case .storeUnavailable:
            return .completed(keepLocalCacheAfterUnreachableRestore(reason: "storeUnavailable"))
        case .synced(let events):
            let now = clock.nowUnixSeconds()
            let ledgerBefore = ledger
            let hadPaidAccess = Engine.snapshot(of: ledger).bundleActive
            // One entry that fails verification makes the whole answer
            // unfit to prove that something is NOT owned.
            let provesAbsence = !events.contains { event in
                if case .unverified = event { return true }
                return false
            }
            if provesAbsence { dropEntitlementsMissing(from: events) }

            var fetched: [IAPTransactionEvent] = []
            var ingested: [IngestResult] = []
            for event in events {
                let result = ingest(event, source: .restore)
                if let ledgerEvent = result.ledgerEvent { fetched.append(ledgerEvent) }
                ingested.append(result)
            }
            let engineResult = Engine.restorePurchases(ledger: ledgerBefore, network: .online, fetched: fetched, nowSec: now)
            ledger.lastVerifiedAtUnixSec = max(ledger.lastVerifiedAtUnixSec, engineResult.ledger.lastVerifiedAtUnixSec)
            offlineAccess = .verifiedOnline
            resyncPaidOwnership()
            if hadPaidAccess, !Engine.snapshot(of: ledger).bundleActive, entitlementLossNotice == nil,
               !cachedUnlock.legacyFreeAccessVerified {
                entitlementLossNotice = .notOwnedConfirmed
            }
            await persistAndSettle()
            for result in ingested { await finish(result) }
            // "No purchases" is only said when the answer could prove it.
            let outcome: IAPRestoreOutcome = !provesAbsence && engineResult.outcome == .noPurchasesFound
                ? .networkUnavailableKeptLocalCache
                : engineResult.outcome
            audit(.restoreCompleted, "outcome=\(outcome.label) provesAbsence=\(provesAbsence ? 1 : 0)")
            return .completed(outcome)
        }
    }

    private func keepLocalCacheAfterUnreachableRestore(reason: String) -> IAPRestoreOutcome {
        let now = clock.nowUnixSeconds()
        let engineResult = Engine.restorePurchases(ledger: ledger, network: .offline, fetched: [], nowSec: now)
        reconcile(.unavailableOffline)
        offlineAccess = Engine.evaluateAccess(ledger: ledger, network: .offline, nowSec: now).access
        audit(.restoreKeptLocalCache, "reason=\(reason)")
        return engineResult.outcome
    }

    /// The store answered and its list is complete: a cached active purchase
    /// it does not mention is no longer this Apple Account's. Revoked records
    /// stay (they keep a refunded region from becoming a free pick).
    private func dropEntitlementsMissing(from events: [IAPStoreTransactionEvent]) {
        var reported: Set<Int64> = []
        for event in events {
            guard case .verified(let transaction) = event,
                  transaction.productID == configuration.allRegionsProductID,
                  let originalID = Int64(exactly: transaction.originalID) else { continue }
            reported.insert(originalID)
        }
        let stale = Set(
            Engine.merge(ledger.events).records
                .filter { $0.product == .bundle && $0.state == .verifiedActive && !reported.contains($0.key.originalTransactionID) }
                .map(\.key)
        )
        guard !stale.isEmpty else { return }
        ledger.events.removeAll { stale.contains($0.key) }
        for key in stale { ownershipByOriginalID[key.originalTransactionID] = nil }
        let reconciliation = reconcile(.notOwnedConfirmed)
        audit(.staleEntitlementDropped, "count=\(stale.count) \(reconciliation.diagnosticReason)")
    }

    // MARK: Refresh

    /// Re-reads the original app transaction (legacy exemption) and the
    /// device's entitlements. Nothing here can take access away except a
    /// verified revocation: an empty or failed read leaves the cache as it is.
    @discardableResult
    public func refreshEntitlements() async -> IAPRefreshFlowResult {
        guard isPaywallActive else { return .paywallDisabled }
        await prepare()
        guard !isRefreshing else { return .ignoredRefreshInFlight }
        isRefreshing = true
        defer { isRefreshing = false }

        // Asked once per launch, since the cache may be from another
        // environment; not of a legacy player, who has everything anyway.
        var droppedForeignCache = false
        if storeEnvironment == nil
            || (!cachedUnlock.legacyFreeAccessVerified && (configuration.firstLockedBuild != nil || !isStoreEnvironmentConfirmed)) {
            droppedForeignCache = applyAppTransaction(await client.fetchOriginalAppTransaction())
        }

        let entitlements = await client.currentVerifiedEntitlements()
        let now = clock.nowUnixSeconds()
        let result: IAPRefreshFlowResult
        switch entitlements {
        case .entitlements(let events):
            var ingested: [IngestResult] = []
            for event in events { ingested.append(ingest(event, source: .refresh)) }
            // Only now is it known whether this environment has a purchase.
            if droppedForeignCache { resolveStarter() }
            let access = Engine.evaluateAccess(ledger: ledger, network: .online, nowSec: now)
            ledger.lastVerifiedAtUnixSec = access.ledger.lastVerifiedAtUnixSec
            offlineAccess = access.access
            await persistAndSettle()
            for item in ingested { await finish(item) }
            audit(.refreshCompleted, "events=\(events.count)")
            result = .refreshed
        case .networkError, .storeUnavailable:
            reconcile(.unavailableOffline)
            offlineAccess = Engine.evaluateAccess(ledger: ledger, network: .offline, nowSec: now).access
            await persistAndSettle()
            audit(.refreshKeptCache, "access=\(offlineAccess?.rawValue ?? "none")")
            result = .keptCacheStoreUnreachable
        }
        publish()
        return result
    }

    /// Refreshes only when the last confirmation is older than the cache TTL
    /// (or the clock went backwards). Returns `nil` when still fresh.
    @discardableResult
    public func refreshIfStale() async -> IAPRefreshFlowResult? {
        guard isPaywallActive else { return .paywallDisabled }
        guard isCacheStale(nowSec: clock.nowUnixSeconds()) else { return nil }
        return await refreshEntitlements()
    }

    private func isCacheStale(nowSec: Int64) -> Bool {
        let last = ledger.lastVerifiedAtUnixSec
        guard last > 0, nowSec >= last else { return true }
        return nowSec - last >= configuration.entitlementCacheTTLSeconds
    }

    /// Whether the cache was from another environment and was dropped.
    private func applyAppTransaction(_ result: IAPStoreAppTransactionResult) -> Bool {
        var droppedForeignCache = false
        switch result {
        case .verified(let originalAppVersion, let environment):
            if let cached = storeEnvironment, cached != environment {
                dropCachedEntitlements(from: cached, to: environment)
                droppedForeignCache = true
            }
            storeEnvironment = environment
            isStoreEnvironmentConfirmed = true
            let reconciliation = reconcile(.appTransaction(originalAppVersion: originalAppVersion, environment: environment))
            if case .grantedLegacyFreeAccess = reconciliation.transition {
                audit(.legacyFreeAccessGranted, reconciliation.diagnosticReason)
            } else {
                audit(.legacyFreeAccessNotGranted, reconciliation.diagnosticReason)
            }
        case .unverified:
            let reconciliation = reconcile(.unverifiedSignature)
            audit(.legacyFreeAccessNotGranted, reconciliation.diagnosticReason)
        case .unavailable:
            let reconciliation = reconcile(.unavailableOffline)
            audit(.legacyFreeAccessNotGranted, reconciliation.diagnosticReason)
        }
        return droppedForeignCache
    }

    /// Decision 1836: a TestFlight (sandbox) purchase stays in the Keychain
    /// when the App Store build replaces it, and the production store never
    /// sends its revocation. What only the cache knows goes; what this launch's
    /// store delivered, the free starter and every save stay.
    private func dropCachedEntitlements(from cached: AppStoreTransactionEnvironment, to environment: AppStoreTransactionEnvironment) {
        ledger.events.removeAll { $0.product == .bundle && cacheOnlyOriginalIDs.contains($0.key.originalTransactionID) }
        for originalID in cacheOnlyOriginalIDs { ownershipByOriginalID[originalID] = nil }
        ledger.lastVerifiedAtUnixSec = 0
        pendingSinceUnixSec = nil
        entitlementLossNotice = nil
        resyncPaidOwnership()
        audit(.staleEntitlementDropped, "count=\(cacheOnlyOriginalIDs.count) cached=\(cached.rawValue) current=\(environment.rawValue)")
        cacheOnlyOriginalIDs = []
    }

    // MARK: Background transactions

    /// One delivery of `Transaction.updates`: an approved Ask to Buy, a
    /// purchase made on another device, a refund, a family share ending.
    /// A verified one is applied, saved and finished.
    public func handleTransactionUpdate(_ event: IAPStoreTransactionEvent) async {
        guard isPaywallActive else { return }
        await prepare()
        switch event {
        case .verified, .unverified:
            let ingested = ingest(event, source: .updates)
            await persistAndSettle()
            await finish(ingested)
        case .pending, .userCancelled, .networkError, .storeUnavailable:
            // Only a purchase can be pending or cancelled; the stream carries
            // transactions.
            audit(.storeEventIgnored, "source=updates event=\(Self.label(of: event))")
        }
        publish()
    }

    // MARK: Free starter

    /// Decision 2552: whether it is known if a free region was already chosen,
    /// for a caller that asks before it claims. Claims and writes nothing; a
    /// Keychain read that failed at launch is tried again, as a claim does.
    public func canReadStarterRegion() -> Bool {
        guard isPaywallActive, freeMapReadFailed else { return true }
        retryFailedReads()
        guard !freeMapReadFailed else { return false }
        updateStorageHealth()
        publish()
        return true
    }

    /// The one free region. The engine decides (already owned, refunded
    /// region, already chosen); an allowed claim is written to the Keychain
    /// and returned for the app's own preference. No store call, no charge.
    @discardableResult
    public func claimStarterRegion(_ region: IAPRegion) -> IAPStarterClaimFlowResult {
        guard isPaywallActive else {
            audit(.paywallDisabledNoOp, "op=claimStarter")
            return .paywallDisabled
        }
        prepareNow()
        retryFailedReads()
        guard !freeMapReadFailed else {
            audit(.starterClaimBlocked, "region=\(region.rawValue) verdict=storageUnavailable")
            return .storageUnavailable
        }
        if cachedUnlock.legacyFreeAccessVerified {
            audit(.starterClaimBlocked, "region=\(region.rawValue) verdict=\(IAPPurchaseVerdict.alreadyOwnedBlocked.rawValue)")
            return .blocked(.alreadyOwnedBlocked)
        }
        let claim = Engine.claimStarter(region, ledger: evaluationLedger(nowSec: clock.nowUnixSeconds()))
        guard claim.verdict == .allowedFreeClaim else {
            audit(.starterClaimBlocked, "region=\(region.rawValue) verdict=\(claim.verdict.rawValue)")
            publish()
            return .blocked(claim.verdict)
        }
        ledger.starterFallback = claim.ledger.starterFallback
        let mapID = StarterEngine.canonicalAirMapID(for: region)
        keychainFreeMapID = mapID
        localEvidence.launcherPreferencesFreeMapID = mapID
        localEvidence.keychainFreeMapID = mapID
        audit(.starterClaimed, "region=\(region.rawValue)")
        persist()
        publish()
        return .claimed(region: region, mapIDForLocalPreferences: mapID)
    }

    /// Five-layer inference. Layers 1 and 2 are explicit picks and stand even
    /// after a refund (the pick came first). Layers 3 and 4 are inferred from
    /// play history, which only means "played for free" while no paid
    /// purchase is on record: once one is (active or refunded), history is
    /// not read, so a region played under a purchase that is later refunded
    /// never turns into the free pick (nor one played under a family share
    /// that ended: the player picks, decision 1856). A pick inferred from
    /// history is latched into the Keychain so it cannot drift afterwards.
    private func resolveStarter() {
        var input = localEvidence
        if input.keychainFreeMapID == nil { input.keychainFreeMapID = keychainFreeMapID }
        // Cold start: what was resolved before stands when today's evidence is missing.
        if input.launcherPreferencesFreeMapID == nil, let region = ledger.starterFallback.launcherPreferencesFreeMap {
            input.launcherPreferencesFreeMapID = StarterEngine.canonicalAirMapID(for: region)
        }
        if input.keychainFreeMapID == nil, let region = ledger.starterFallback.keychainFreeMap {
            input.keychainFreeMapID = StarterEngine.canonicalAirMapID(for: region)
        }

        var explicit = input
        explicit.airRoutesOpenedMapIDs = []
        explicit.saveCandidates = []
        explicit.revokedRegions = []
        var result = StarterEngine.inferStarterRegion(from: explicit)
        let hasPaidRecord = ledger.events.contains { $0.product == .bundle }
        if result.outcome.region == nil, !hasPaidRecord {
            var history = input
            history.revokedRegions = []
            result = StarterEngine.inferStarterRegion(from: history)
        }
        lastStarterInference = result
        ledger.starterFallback = result.fallbackInput
        audit(.starterResolved, result.outcome.region.map { "region=\($0.rawValue) source=\(result.outcome.source.rawValue)" } ?? "source=\(result.outcome.source.rawValue)")

        // Layer 2 is not written while its stored value is unknown.
        guard let region = result.outcome.region, !freeMapReadFailed else { return }
        let mapID = StarterEngine.canonicalAirMapID(for: region)
        switch result.outcome.source {
        case .airRoutesOpenedFirst, .earliestRealWorldSave:
            keychainFreeMapID = mapID
            ledger.starterFallback.keychainFreeMap = region
            audit(.starterLatched, "region=\(region.rawValue) from=\(result.outcome.source.rawValue)")
        case .launcherPreferencesFreeMap:
            // Layer 1 won: keep layer 2 in step so a reinstall finds it.
            if keychainFreeMapID == nil {
                keychainFreeMapID = mapID
                ledger.starterFallback.keychainFreeMap = region
            }
        case .keychainFreeMap, .unselectedFirstLaunch:
            break
        }
    }

    // MARK: Ingest (the one path every store event takes)

    private enum EventSource: String {
        case purchase
        case updates
        case refresh
        case restore
    }

    private enum IngestDisposition {
        /// The bundle is active after this event.
        case granted
        /// A revocation was recorded, or an older revocation outranks this event.
        case revoked
        case pending
        case rejectedUnverified
        /// Verified but not ours to act on: another product, a superseded
        /// transaction, a family share while Family Sharing is off, bad numbers.
        case ignored
    }

    private struct IngestResult {
        var disposition: IngestDisposition
        var ledgerEvent: IAPTransactionEvent?
        var transactionIDToFinish: UInt64?
        /// Left unfinished: the client lets go of it (decision 1825).
        var transactionIDToRelease: UInt64?
    }

    private func ingest(_ event: IAPStoreTransactionEvent, source: EventSource) -> IngestResult {
        switch event {
        case .verified(let transaction):
            return ingestVerified(transaction, source: source)
        case .unverified(_, let reason):
            rejectedUnverifiedCount += 1
            reconcile(.unverifiedSignature)
            audit(.unverifiedRejected, "source=\(source.rawValue) reason=\(IAPVerificationFailureReason(storeReason: reason).rawValue)")
            return IngestResult(disposition: .rejectedUnverified)
        case .pending:
            let now = clock.nowUnixSeconds()
            if !isPendingActive(nowSec: now) { pendingSinceUnixSec = max(0, now) }
            reconcile(.pendingAskToBuy)
            audit(.entitlementPending, "source=\(source.rawValue)")
            return IngestResult(disposition: .pending)
        case .userCancelled, .networkError, .storeUnavailable:
            audit(.storeEventIgnored, "source=\(source.rawValue) event=\(Self.label(of: event))")
            return IngestResult(disposition: .ignored)
        }
    }

    private func ingestVerified(_ transaction: IAPVerifiedTransaction, source: EventSource) -> IngestResult {
        guard transaction.productID == configuration.allRegionsProductID else {
            // Left unfinished: a build that knows this product may want it.
            audit(.foreignProductIgnored, "source=\(source.rawValue)")
            return IngestResult(disposition: .ignored, transactionIDToRelease: transaction.transactionID)
        }
        guard let originalID = Int64(exactly: transaction.originalID), originalID > 0,
              originalID != Self.pendingPlaceholderTransactionID,
              transaction.transactionID > 0, transaction.purchaseDate >= 0 else {
            audit(.malformedRejected, "source=\(source.rawValue)")
            return IngestResult(disposition: .ignored, transactionIDToRelease: transaction.transactionID)
        }
        if transaction.isUpgraded {
            audit(.upgradedIgnored, "source=\(source.rawValue)")
            return IngestResult(disposition: .ignored, transactionIDToFinish: transaction.transactionID)
        }
        if transaction.ownershipType == .familyShared, !configuration.familySharingEnabled {
            // Never granted, so its revocation revokes nothing either.
            audit(.familySharedIgnored, "source=\(source.rawValue) revoked=\(transaction.revocationDate == nil ? 0 : 1)")
            return IngestResult(disposition: .ignored, transactionIDToFinish: transaction.transactionID)
        }

        let wasAwaitingApproval = phase == .awaitingApproval || pendingSinceUnixSec != nil
        let hadPaidAccess = Engine.snapshot(of: ledger).bundleActive
        let key = canonicalKey(originalID: originalID, purchaseDate: transaction.purchaseDate)
        let revoked = transaction.revocationDate != nil
        let ledgerEvent = IAPTransactionEvent(key: key, product: .bundle, state: revoked ? .revokedRefunded : .verifiedActive)
        if !ledger.events.contains(ledgerEvent) { ledger.events.append(ledgerEvent) }
        // Decision 1856: once this account's own purchase, always so: its
        // refund never passes for a family share that ended.
        let ownership = ownershipByOriginalID[originalID] == .purchased ? .purchased : transaction.ownershipType
        ownershipByOriginalID[originalID] = ownership
        cacheOnlyOriginalIDs.remove(originalID)

        let reconciliation: AppStoreEntitlementReconciliation
        let cause: AppStoreRevocationCause = ownership == .familyShared ? .familySharingExited : .refunded
        if revoked {
            reconciliation = reconcile(.revoked(cause: cause))
        } else {
            reconciliation = reconcile(.verifiedActive(ownership: ownership))
        }
        resyncPaidOwnership()
        let hasPaidAccess = Engine.snapshot(of: ledger).bundleActive

        if hasPaidAccess {
            pendingSinceUnixSec = nil
            entitlementLossNotice = nil
        } else if hadPaidAccess, !cachedUnlock.legacyFreeAccessVerified {
            entitlementLossNotice = cause == .familySharingExited ? .familySharingExited : .refunded
        }

        let disposition: IngestDisposition
        if revoked {
            disposition = .revoked
            audit(.entitlementRevoked, "source=\(source.rawValue) cause=\(cause.rawValue) paidAccess=\(hasPaidAccess ? 1 : 0) \(reconciliation.diagnosticReason)")
        } else if hasPaidAccess {
            disposition = .granted
            audit(.entitlementGranted, "source=\(source.rawValue) \(reconciliation.diagnosticReason)")
            // An approval or a late purchase that arrives in the background
            // completes the purchase the screen is still waiting on.
            if source != .purchase, inFlight == nil,
               wasAwaitingApproval || phase == .failed(.timedOut) {
                phase = .purchaseCompleted
                phaseGeneration = 0
            }
        } else {
            // An old "active" delivery of a transaction already revoked.
            disposition = .revoked
            audit(.entitlementRevoked, "source=\(source.rawValue) cause=supersededByRevocation paidAccess=0")
        }
        return IngestResult(disposition: disposition, ledgerEvent: ledgerEvent, transactionIDToFinish: transaction.transactionID)
    }

    /// One ledger key per original transaction: a later delivery of the same
    /// purchase reuses the first key even if its date differs, so a revocation
    /// always lands on the purchase it revokes.
    private func canonicalKey(originalID: Int64, purchaseDate: Int64) -> IAPTransactionKey {
        if let existing = ledger.events.first(where: { $0.product == .bundle && $0.key.originalTransactionID == originalID }) {
            return existing.key
        }
        return IAPTransactionKey(originalTransactionID: originalID, purchaseTimestampSec: purchaseDate)
    }

    /// The last step of every verified delivery: finished, or let go of.
    private func finish(_ ingested: IngestResult) async {
        if let released = ingested.transactionIDToRelease { await client.release(transactionID: released) }
        guard let transactionID = ingested.transactionIDToFinish else { return }
        await client.finish(transactionID: transactionID)
        audit(.transactionFinished, "count=1")
    }

    // MARK: Derivation helpers

    @discardableResult
    private func reconcile(_ evidence: AppStoreEntitlementEvidence) -> AppStoreEntitlementReconciliation {
        let reconciliation = AppStoreOriginalBuildGate.reconcileEntitlement(
            cached: cachedUnlock,
            evidence: evidence,
            firstLockedBuild: configuration.firstLockedBuild
        )
        cachedUnlock = reconciliation.nextState
        return reconciliation
    }

    /// The ledger is the truth for paid access: with two purchases on record,
    /// revoking the older one must not take away the newer one.
    private func resyncPaidOwnership() {
        let active = Engine.merge(ledger.events).records.filter { $0.product == .bundle && $0.state == .verifiedActive }
        guard !active.isEmpty else {
            cachedUnlock.paidOwnership = nil
            return
        }
        let kinds = active.compactMap { ownershipByOriginalID[$0.key.originalTransactionID] }
        cachedUnlock.paidOwnership = kinds.contains(.purchased) || kinds.isEmpty ? .purchased : .familyShared
    }

    /// With Family Sharing off, a cached family share is not honoured.
    private func applyFamilySharingPolicyToCache() {
        guard !configuration.familySharingEnabled else { return }
        let shared = Set(ownershipByOriginalID.filter { $0.value == .familyShared }.keys)
        guard !shared.isEmpty else { return }
        ledger.events.removeAll { $0.product == .bundle && shared.contains($0.key.originalTransactionID) }
        for originalID in shared { ownershipByOriginalID[originalID] = nil }
        audit(.familySharedIgnored, "source=cache count=\(shared.count)")
    }

    private func isPendingActive(nowSec: Int64) -> Bool {
        guard let since = pendingSinceUnixSec else { return false }
        let (difference, overflow) = nowSec.subtractingReportingOverflow(since)
        let elapsed = overflow ? Int64.max : max(0, difference)
        return elapsed < AppStoreStoreKitFamilyRevocationSpec.askToBuyHoldWindowSec
    }

    /// The ledger the engine judges: the stored one, which of its purchases
    /// a family member shared (decision 1856: from the ownership kept beside
    /// it, so a cache written before knows too) and, while an approval is
    /// awaited, the one pending request.
    private func evaluationLedger(nowSec: Int64) -> IAPLedger {
        var copy = ledger
        copy.familySharedOriginalIDs = Set(ownershipByOriginalID.filter { $0.value == .familyShared }.keys)
        if isPendingActive(nowSec: nowSec), let since = pendingSinceUnixSec {
            copy.events.append(
                IAPTransactionEvent(id: Self.pendingPlaceholderTransactionID, at: max(0, since), .bundle, .pendingAskToBuy)
            )
        }
        return copy
    }

    // MARK: Single flight and timeout

    private enum OperationKind: String {
        case purchase
        case restore
    }

    private struct InFlightOperation {
        var kind: OperationKind
        var generation: Int
    }

    private func beginOperation(_ kind: OperationKind, phase newPhase: IAPCoordinatorPhase) -> Int {
        let generation = nextGeneration
        nextGeneration += 1
        inFlight = InFlightOperation(kind: kind, generation: generation)
        phase = newPhase
        phaseGeneration = generation
        return generation
    }

    private func endOperation(_ generation: Int, phase newPhase: IAPCoordinatorPhase) {
        guard inFlight?.generation == generation else { return }
        inFlight = nil
        phase = newPhase
        phaseGeneration = generation
    }

    private enum RaceOutcome<Value: Sendable>: Sendable {
        case value(Value)
        case timedOut
    }

    @MainActor
    private final class RaceState<Value: Sendable> {
        var continuation: CheckedContinuation<RaceOutcome<Value>, Never>?
        /// The caller is running again after the race.
        var callerResumed = false
        /// The answer came after the timeout fired but before the caller ran
        /// again: the caller takes it instead of reporting a timeout.
        var overtakingValue: Value?
    }

    /// Waits for `operation` or the timeout, whichever comes first. The
    /// operation is never cancelled (a store sheet cannot be); when it
    /// answers after the caller was told of the timeout, its value goes to
    /// `onLateValue`. Every answer is delivered exactly once, to one of the two.
    private func race<Value: Sendable>(
        timeoutSeconds: Int64,
        onLateValue: @escaping @Sendable @MainActor (Value) async -> Void,
        operation: @escaping @Sendable () async -> Value
    ) async -> RaceOutcome<Value> {
        let state = RaceState<Value>()
        let clock = self.clock
        let outcome: RaceOutcome<Value> = await withCheckedContinuation { continuation in
            state.continuation = continuation
            var watchdog: Task<Void, Never>?
            if timeoutSeconds > 0 {
                watchdog = Task { @MainActor in
                    do {
                        try await clock.sleep(seconds: timeoutSeconds)
                    } catch {
                        return
                    }
                    guard let waiting = state.continuation else { return }
                    state.continuation = nil
                    waiting.resume(returning: .timedOut)
                }
            }
            let armedWatchdog = watchdog
            Task { @MainActor in
                let value = await operation()
                armedWatchdog?.cancel()
                if let waiting = state.continuation {
                    state.continuation = nil
                    waiting.resume(returning: .value(value))
                } else if !state.callerResumed {
                    state.overtakingValue = value
                } else {
                    await onLateValue(value)
                }
            }
        }
        state.callerResumed = true
        if case .timedOut = outcome, let value = state.overtakingValue {
            state.overtakingValue = nil
            return .value(value)
        }
        return outcome
    }

    // MARK: Persistence

    private enum StorageKey: String {
        case freeMap
        case state

        /// Its key in the Keychain.
        var item: String { self == .freeMap ? freeMapKeychainKey : stateKeychainKey }
    }

    private struct QueuedWrite {
        var key: StorageKey
        var data: Data
    }

    private struct OwnershipRecord: Codable, Equatable {
        var originalTransactionID: Int64
        var ownership: AppStorePaidOwnershipKind
    }

    private struct PersistedState: Codable, Equatable {
        var schemaVersion: Int
        var ledger: IAPLedger
        var legacyFreeAccessVerified: Bool
        var ownership: [OwnershipRecord]
        var pendingSinceUnixSec: Int64?
        var entitlementLossNotice: IAPEntitlementLossCause?
        var storeEnvironment: AppStoreTransactionEnvironment?
    }

    private var persistedState: PersistedState {
        PersistedState(
            schemaVersion: Self.persistedSchemaVersion,
            ledger: ledger,
            legacyFreeAccessVerified: cachedUnlock.legacyFreeAccessVerified,
            ownership: ownershipByOriginalID.keys.sorted().compactMap { originalID in
                ownershipByOriginalID[originalID].map { OwnershipRecord(originalTransactionID: originalID, ownership: $0) }
            },
            pendingSinceUnixSec: pendingSinceUnixSec,
            entitlementLossNotice: entitlementLossNotice,
            storeEnvironment: storeEnvironment
        )
    }

    private static func encode(_ state: PersistedState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(state)
    }

    private struct SchemaVersionHeader: Decodable {
        var schemaVersion: Int
    }

    private enum PersistedStateDecodeResult {
        case loaded(PersistedState)
        case futureSchema(Int)
        case corrupt
    }

    /// Decision 1801: inspects `schemaVersion` before full decoding so a cache
    /// written by a newer build (`schemaVersion > persistedSchemaVersion`) is
    /// kept read-only rather than treated as corrupt and overwritten.
    private static func decode(_ data: Data) -> PersistedStateDecodeResult {
        if let header = try? JSONDecoder().decode(SchemaVersionHeader.self, from: data),
           header.schemaVersion > persistedSchemaVersion {
            return .futureSchema(header.schemaVersion)
        }
        guard let state = try? JSONDecoder().decode(PersistedState.self, from: data),
              state.schemaVersion == persistedSchemaVersion else {
            return .corrupt
        }
        return .loaded(state)
    }

    /// The free map a stored value names, if it is one of ours.
    private func adoptFreeMap(_ data: Data?) {
        guard let data, let mapID = String(data: data, encoding: .utf8), StarterEngine.region(forMapID: mapID) != nil else { return }
        keychainFreeMapID = mapID
        lastPersisted[.freeMap] = data
    }

    private func loadPersistedState(freeMap: IAPKeychainRead, state: IAPKeychainRead) {
        switch freeMap {
        case .read(let data):
            adoptFreeMap(data)
        case .failed:
            freeMapReadFailed = true
            storageHealth = .readFailed
            audit(.storageReadFailed, "key=freeMap")
        }
        switch state {
        case .read(nil):
            break
        case .read(let data?):
            switch Self.decode(data) {
            case .loaded(let state):
                adopt(state)
                lastPersisted[.state] = data
                audit(.persistedStateLoaded, "events=\(ledger.events.count)")
            case .futureSchema(let version):
                // Decision 1801: keep newer-schema caches read-only so a
                // downgraded build never overwrites a newer build's ledger.
                stateReadFailed = true
                storageHealth = .readFailed
                audit(.storageReadFailed, "key=state schema=\(version)")
            case .corrupt:
                // Unreadable or older-schema cache: start clean, the store rebuilds it.
                audit(.persistedStateCorruptRecovered, "bytes=\(data.count)")
            }
        case .failed:
            stateReadFailed = true
            storageHealth = .readFailed
            audit(.storageReadFailed, "key=state")
        }
    }

    /// Only what this coordinator ever writes is taken back in: well-formed
    /// bundle records that are active or revoked.
    private static func sanitized(_ events: [IAPTransactionEvent]) -> [IAPTransactionEvent] {
        var kept: [IAPTransactionEvent] = []
        for event in events where event.key.isWellFormed
            && event.product == .bundle
            && event.key.originalTransactionID != pendingPlaceholderTransactionID
            && (event.state == .verifiedActive || event.state == .revokedRefunded)
            && !kept.contains(event) {
            kept.append(event)
        }
        return kept
    }

    private func adopt(_ state: PersistedState) {
        ledger = IAPLedger(
            events: Self.sanitized(state.ledger.events),
            starterFallback: state.ledger.starterFallback,
            lastVerifiedAtUnixSec: max(0, state.ledger.lastVerifiedAtUnixSec)
        )
        cachedUnlock = AppStoreCachedUnlockState(paidOwnership: nil, legacyFreeAccessVerified: state.legacyFreeAccessVerified)
        ownershipByOriginalID = [:]
        for record in state.ownership { ownershipByOriginalID[record.originalTransactionID] = record.ownership }
        pendingSinceUnixSec = state.pendingSinceUnixSec.map { max(0, $0) }
        entitlementLossNotice = state.entitlementLossNotice
        storeEnvironment = state.storeEnvironment
        cacheOnlyOriginalIDs = Set(ledger.events.map(\.key.originalTransactionID))
    }

    /// The cache on disk became readable again after a failed read: join it
    /// with what was learned meanwhile. Joining ledgers is safe, since merging
    /// is idempotent and a revocation always outranks a grant.
    private func mergeRecovered(_ state: PersistedState) {
        // Decision 1836: of another environment's cache only the free starter
        // and the legacy exemption (production evidence only) are taken over.
        let isForeign = isStoreEnvironmentConfirmed && state.storeEnvironment != nil && state.storeEnvironment != storeEnvironment
        if isForeign {
            audit(.staleEntitlementDropped, "count=\(state.ledger.events.count) cached=\(state.storeEnvironment?.rawValue ?? "none") current=\(storeEnvironment?.rawValue ?? "none")")
        } else {
            mergeRecoveredEntitlements(state)
        }
        if ledger.starterFallback.launcherPreferencesFreeMap == nil {
            ledger.starterFallback.launcherPreferencesFreeMap = state.ledger.starterFallback.launcherPreferencesFreeMap
        }
        if ledger.starterFallback.keychainFreeMap == nil {
            ledger.starterFallback.keychainFreeMap = state.ledger.starterFallback.keychainFreeMap
        }
        if state.legacyFreeAccessVerified { cachedUnlock.legacyFreeAccessVerified = true }
        if storeEnvironment == nil { storeEnvironment = state.storeEnvironment }
        applyFamilySharingPolicyToCache()
        resyncPaidOwnership()
        audit(.storageRecovered, "key=state events=\(ledger.events.count)")
    }

    private func mergeRecoveredEntitlements(_ state: PersistedState) {
        let delivered = Set(ledger.events.map(\.key.originalTransactionID))
        for event in Self.sanitized(state.ledger.events) where !ledger.events.contains(event) {
            ledger.events.append(event)
        }
        cacheOnlyOriginalIDs = Set(ledger.events.map(\.key.originalTransactionID)).subtracting(delivered)
        ledger.lastVerifiedAtUnixSec = max(ledger.lastVerifiedAtUnixSec, state.ledger.lastVerifiedAtUnixSec)
        for record in state.ownership
        where ownershipByOriginalID[record.originalTransactionID] == nil || record.ownership == .purchased {
            ownershipByOriginalID[record.originalTransactionID] = record.ownership
        }
        if pendingSinceUnixSec == nil { pendingSinceUnixSec = state.pendingSinceUnixSec.map { max(0, $0) } }
        if entitlementLossNotice == nil { entitlementLossNotice = state.entitlementLossNotice }
    }

    /// A read that failed at launch is tried again before anything is written
    /// over what it would have returned.
    private func retryFailedReads() {
        guard freeMapReadFailed || stateReadFailed else { return }
        applyRetriedReads(
            freeMap: freeMapReadFailed ? keychainIO.readNow(StorageKey.freeMap.item) : nil,
            state: stateReadFailed ? keychainIO.readNow(StorageKey.state.item) : nil
        )
    }

    /// The same without holding the main thread; what could not be written
    /// meanwhile is written once the answer is in.
    private func retryFailedReadsInBackground() {
        guard recoveryTask == nil else { return }
        let retriesFreeMap = freeMapReadFailed, retriesState = stateReadFailed
        recoveryTask = Task { @MainActor in
            let freeMap = retriesFreeMap ? await keychainIO.read(StorageKey.freeMap.item) : nil
            let state = retriesState ? await keychainIO.read(StorageKey.state.item) : nil
            recoveryTask = nil
            applyRetriedReads(freeMap: freeMap, state: state)
            writeChanges()
            publish()
        }
    }

    /// `nil` for what was not read again. What another retry has recovered
    /// since is left alone.
    private func applyRetriedReads(freeMap: IAPKeychainRead?, state: IAPKeychainRead?) {
        if freeMapReadFailed, let freeMap {
            switch freeMap {
            case .read(let data):
                freeMapReadFailed = false
                adoptFreeMap(data)
                resolveStarter()
                audit(.storageRecovered, "key=freeMap")
            case .failed:
                storageHealth = .readFailed
            }
        }
        if stateReadFailed, let state {
            switch state {
            case .read(nil):
                stateReadFailed = false
            case .read(let data?):
                switch Self.decode(data) {
                case .loaded(let recovered):
                    stateReadFailed = false
                    mergeRecovered(recovered)
                case .futureSchema:
                    // Decision 1801: keep read-only while a newer-schema
                    // payload remains in the Keychain.
                    storageHealth = .readFailed
                case .corrupt:
                    stateReadFailed = false
                    audit(.persistedStateCorruptRecovered, "bytes=\(data.count)")
                }
            case .failed:
                storageHealth = .readFailed
            }
        }
    }

    /// Writes what changed. A failure never loses the in-memory state and is
    /// tried again at the next change. In the background mode the writes are
    /// queued, and `settleStorage` waits for them.
    private func persist() {
        guard isPaywallActive else { return }
        if freeMapReadFailed || stateReadFailed {
            if keychainIO.mode == .background { retryFailedReadsInBackground() } else { retryFailedReads() }
        }
        writeChanges()
    }

    /// Decision 1825: a transaction is finished only after this, so the store
    /// never drops one whose effect is still on its way to the Keychain.
    private func persistAndSettle() async {
        persist()
        await settleStorage()
    }

    /// Waits for the background reads and writes under way; none in the inline mode.
    private func settleStorage() async {
        while let task = recoveryTask ?? writeTask { await task.value }
    }

    private func writeChanges() {
        if !freeMapReadFailed, let mapID = keychainFreeMapID { write(Data(mapID.utf8), .freeMap) }
        // Still unreadable: do not overwrite a cache that was never seen.
        if !stateReadFailed {
            if let data = try? Self.encode(persistedState) {
                write(data, .state)
            } else {
                writeEnded(.state, succeeded: false)
            }
        }
        updateStorageHealth()
    }

    private func write(_ data: Data, _ key: StorageKey) {
        guard data != lastPersisted[key] else { return }
        guard keychainIO.mode == .background else {
            let succeeded = keychainIO.writeNow(data, key.item)
            if succeeded { lastPersisted[key] = data }
            writeEnded(key, succeeded: succeeded)
            return
        }
        lastPersisted[key] = data
        // One not begun is out of date; the one under way is `writeTask`'s.
        queuedWrites.removeAll { $0.key == key }
        queuedWrites.append(QueuedWrite(key: key, data: data))
        guard writeTask == nil else { return }
        writeTask = Task { @MainActor in
            let healthBefore = storageHealth
            while !queuedWrites.isEmpty {
                let next = queuedWrites.removeFirst()
                let succeeded = await keychainIO.write(next.data, next.key.item)
                // Written again at the next change, unless a newer one is queued.
                if !succeeded, lastPersisted[next.key] == next.data { lastPersisted[next.key] = nil }
                writeEnded(next.key, succeeded: succeeded)
            }
            writeTask = nil
            updateStorageHealth()
            if storageHealth != healthBefore { publish() }
        }
    }

    private func writeEnded(_ key: StorageKey, succeeded: Bool) {
        if succeeded {
            failedWrites.remove(key)
        } else {
            failedWrites.insert(key)
            storageHealth = .writeFailed
            audit(.storageWriteFailed, "key=\(key.rawValue)")
        }
    }

    private func updateStorageHealth() {
        guard writeTask == nil, !freeMapReadFailed, !stateReadFailed, failedWrites.isEmpty else { return }
        storageHealth = .healthy
    }

    // MARK: Audit and publishing

    private func audit(_ kind: IAPAuditKind, _ detail: String) {
        auditSequence += 1
        auditTrail.append(IAPAuditEntry(sequence: auditSequence, atUnixSec: clock.nowUnixSeconds(), kind: kind, detail: detail))
        if auditTrail.count > Self.auditTrailCapacity {
            auditTrail.removeFirst(auditTrail.count - Self.auditTrailCapacity)
        }
    }

    private func publish() {
        onSnapshotChange?(snapshot())
    }

    private static func label(of event: IAPStoreTransactionEvent) -> String {
        switch event {
        case .verified: return "verified"
        case .unverified: return "unverified"
        case .pending: return "pending"
        case .userCancelled: return "userCancelled"
        case .networkError: return "networkError"
        case .storeUnavailable: return "storeUnavailable"
        }
    }
}

// MARK: - Live StoreKit 2 adapter

#if canImport(StoreKit) && os(iOS)

/// The real store. An actor, because it keeps the transactions it handed out
/// so `finish(transactionID:)` can finish them. It holds no rule: it turns
/// StoreKit 2 values into `IAPStoreTransactionEvent`s and nothing else.
///
/// Not exercised by the package's tests (StoreKit needs a device or a
/// StoreKit configuration); the coordinator's tests use a mock of the same
/// protocol.
public actor LiveStoreKit2Client: IAPStoreClientProtocol {
    /// Handed out and not yet finished or released, by the number the
    /// coordinator was given (`number(of:)`). Every verified delivery ends in
    /// one of the two (decision 1825), so nothing stays here.
    private var delivered: [UInt64: Transaction] = [:]

    public init() {}

    public func fetchProduct(productID: String) async -> IAPStoreProductFetchResult {
        do {
            guard let product = try await Product.products(for: [productID]).first(where: { $0.id == productID }) else {
                return .notFound
            }
            return .found(
                IAPStoreProductInfo(
                    productID: product.id,
                    displayName: product.displayName,
                    displayPrice: product.displayPrice,
                    isFamilyShareable: product.isFamilyShareable
                )
            )
        } catch {
            return Self.isNetworkFailure(error) ? .networkError : .storeUnavailable
        }
    }

    public func purchase(productID: String) async -> IAPStoreTransactionEvent {
        do {
            guard let product = try await Product.products(for: [productID]).first(where: { $0.id == productID }) else {
                return .storeUnavailable
            }
            switch try await product.purchase() {
            case .success(let verification):
                return record(verification)
            case .pending:
                return .pending
            case .userCancelled:
                return .userCancelled
            @unknown default:
                return .storeUnavailable
            }
        } catch {
            if Self.isUserCancellation(error) { return .userCancelled }
            return Self.isNetworkFailure(error) ? .networkError : .storeUnavailable
        }
    }

    public func syncAndRestore() async -> IAPStoreSyncResult {
        do {
            try await AppStore.sync()
        } catch {
            if Self.isUserCancellation(error) { return .userCancelled }
            return Self.isNetworkFailure(error) ? .networkError : .storeUnavailable
        }
        return .synced(await collectEntitlementEvents())
    }

    public func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult {
        .entitlements(await collectEntitlementEvents())
    }

    public func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult {
        do {
            switch try await AppTransaction.shared {
            case .verified(let appTransaction):
                return .verified(
                    originalAppVersion: appTransaction.originalAppVersion,
                    environment: Self.environment(appTransaction.environment)
                )
            case .unverified:
                return .unverified
            }
        } catch {
            return .unavailable
        }
    }

    public nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> {
        AsyncStream { continuation in
            let listener = Task {
                for await verification in Transaction.updates {
                    let event = await self.record(verification)
                    // Nobody listens any more, so nobody will finish it: the
                    // store delivers it again at the next launch.
                    if case .terminated = continuation.yield(event), case .verified(let transaction) = event {
                        await self.release(transactionID: transaction.transactionID)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in listener.cancel() }
        }
    }

    public func finish(transactionID: UInt64) async {
        guard let transaction = delivered.removeValue(forKey: transactionID) else { return }
        await transaction.finish()
    }

    public func release(transactionID: UInt64) async {
        delivered[transactionID] = nil
    }

    /// Current entitlements, then every revoked transaction on record
    /// (`currentEntitlements` leaves a refunded purchase out, and the
    /// coordinator needs to see the refund).
    private func collectEntitlementEvents() async -> [IAPStoreTransactionEvent] {
        var events: [IAPStoreTransactionEvent] = []
        var seen: Set<UInt64> = []
        for await verification in Transaction.currentEntitlements {
            if case .verified(let transaction) = verification { seen.insert(Self.number(of: transaction)) }
            events.append(record(verification))
        }
        for await verification in Transaction.all {
            guard case .verified(let transaction) = verification,
                  transaction.revocationDate != nil,
                  seen.insert(Self.number(of: transaction)).inserted else { continue }
            events.append(record(verification))
        }
        return events
    }

    private func record(_ verification: VerificationResult<Transaction>) -> IAPStoreTransactionEvent {
        switch verification {
        case .verified(let transaction):
            let transactionID = Self.number(of: transaction)
            delivered[transactionID] = transaction
            return .verified(
                IAPVerifiedTransaction(
                    productID: transaction.productID,
                    transactionID: transactionID,
                    originalID: Self.environment(transaction.environment).transactionNumber(transaction.originalID),
                    purchaseDate: Self.unixSeconds(transaction.originalPurchaseDate),
                    revocationDate: transaction.revocationDate.map(Self.unixSeconds),
                    isUpgraded: transaction.isUpgraded,
                    ownershipType: transaction.ownershipType == .familyShared ? .familyShared : .purchased
                )
            )
        case .unverified(let transaction, let error):
            return .unverified(productID: transaction.productID, reason: String(describing: error))
        }
    }

    /// The one number a transaction goes by outside this actor (decision 1844).
    private static func number(of transaction: Transaction) -> UInt64 {
        environment(transaction.environment).transactionNumber(transaction.id)
    }

    private static func unixSeconds(_ date: Date) -> Int64 {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        guard seconds.isFinite, seconds >= 0, seconds < 9_000_000_000_000 else { return 0 }
        return Int64(seconds)
    }

    private static func environment(_ environment: AppStore.Environment) -> AppStoreTransactionEnvironment {
        if environment == .production { return .production }
        if environment == .xcode { return .xcode }
        return .sandbox
    }

    private static func isUserCancellation(_ error: any Error) -> Bool {
        if let storeError = error as? StoreKitError, case .userCancelled = storeError { return true }
        return false
    }

    private static func isNetworkFailure(_ error: any Error) -> Bool {
        if let storeError = error as? StoreKitError, case .networkError = storeError { return true }
        return error is URLError
    }
}

#endif
