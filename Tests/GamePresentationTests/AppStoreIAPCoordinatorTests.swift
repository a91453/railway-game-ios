import Foundation
@testable import GamePresentation
import XCTest

// Decision 1673: the StoreKit 2 transaction coordinator, driven by a store
// client, a Keychain and a clock the tests control. No test touches StoreKit
// or the wall clock, so every one runs the same on Linux and on Apple
// platforms.

// MARK: - Test doubles

/// A store whose every answer the test decides, and which can hold a purchase
/// or a restore open until the test resolves it.
@MainActor
final class MockIAPStoreClient: IAPStoreClientProtocol {
    var productResult: IAPStoreProductFetchResult = .found(
        IAPStoreProductInfo(productID: "unlock_all_maps", displayName: "Unlock All Maps", displayPrice: "NT$150", isFamilyShareable: false)
    )
    var purchaseResult: IAPStoreTransactionEvent = .storeUnavailable
    var holdPurchases = false
    var syncResult: IAPStoreSyncResult = .synced([])
    var holdSync = false
    var entitlementsResult: IAPStoreEntitlementsResult = .entitlements([])
    var appTransactionResult: IAPStoreAppTransactionResult = .unavailable

    private(set) var fetchProductCalls: [String] = []
    private(set) var purchaseCalls: [String] = []
    private(set) var syncCallCount = 0
    private(set) var entitlementsCallCount = 0
    private(set) var appTransactionCallCount = 0
    private(set) var finishedTransactionIDs: [UInt64] = []
    private(set) var releasedTransactionIDs: [UInt64] = []
    private(set) var updatesStreamCount = 0

    private var purchaseWaiters: [CheckedContinuation<IAPStoreTransactionEvent, Never>] = []
    private var syncWaiters: [CheckedContinuation<IAPStoreSyncResult, Never>] = []
    private var updateContinuations: [AsyncStream<IAPStoreTransactionEvent>.Continuation] = []

    /// Every call that reaches the store.
    var totalStoreCalls: Int {
        fetchProductCalls.count + purchaseCalls.count + syncCallCount + entitlementsCallCount
            + appTransactionCallCount + finishedTransactionIDs.count + updatesStreamCount
    }

    var heldPurchaseCount: Int { purchaseWaiters.count }
    var heldSyncCount: Int { syncWaiters.count }

    func fetchProduct(productID: String) async -> IAPStoreProductFetchResult {
        fetchProductCalls.append(productID)
        return productResult
    }

    func purchase(productID: String) async -> IAPStoreTransactionEvent {
        purchaseCalls.append(productID)
        guard holdPurchases else { return purchaseResult }
        return await withCheckedContinuation { purchaseWaiters.append($0) }
    }

    func syncAndRestore() async -> IAPStoreSyncResult {
        syncCallCount += 1
        guard holdSync else { return syncResult }
        return await withCheckedContinuation { syncWaiters.append($0) }
    }

    func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult {
        entitlementsCallCount += 1
        return entitlementsResult
    }

    func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult {
        appTransactionCallCount += 1
        return appTransactionResult
    }

    nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> {
        // The coordinator lives on the main actor and calls this from there.
        MainActor.assumeIsolated {
            updatesStreamCount += 1
            let (stream, continuation) = AsyncStream<IAPStoreTransactionEvent>.makeStream()
            updateContinuations.append(continuation)
            return stream
        }
    }

    func finish(transactionID: UInt64) async {
        finishedTransactionIDs.append(transactionID)
    }

    func release(transactionID: UInt64) async {
        releasedTransactionIDs.append(transactionID)
    }

    func resolvePurchase(_ event: IAPStoreTransactionEvent) {
        guard !purchaseWaiters.isEmpty else { return }
        purchaseWaiters.removeFirst().resume(returning: event)
    }

    func resolveSync(_ result: IAPStoreSyncResult) {
        guard !syncWaiters.isEmpty else { return }
        syncWaiters.removeFirst().resume(returning: result)
    }

    /// What `Transaction.updates` would deliver in the background.
    func deliverUpdate(_ event: IAPStoreTransactionEvent) {
        for continuation in updateContinuations { continuation.yield(event) }
    }
}

/// The Keychain as a dictionary that can be told to fail.
final class InMemoryIAPKeychainStore: IAPKeychainStoreProtocol, @unchecked Sendable {
    struct Failure: Error {}

    private let lock = NSLock()
    private var storage: [String: Data] = [:]
    private var readsFail = false
    private var writesFail = false
    private var reads = 0
    private var writes = 0

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    func readData(forKey key: String) throws -> Data? {
        try locked {
            reads += 1
            if readsFail { throw Failure() }
            return storage[key]
        }
    }

    func writeData(_ data: Data, forKey key: String) throws {
        try locked {
            writes += 1
            if writesFail { throw Failure() }
            storage[key] = data
        }
    }

    var failReads: Bool {
        get { locked { readsFail } }
        set { locked { readsFail = newValue } }
    }

    var failWrites: Bool {
        get { locked { writesFail } }
        set { locked { writesFail = newValue } }
    }

    var readCount: Int { locked { reads } }
    var writeCount: Int { locked { writes } }

    func data(forKey key: String) -> Data? { locked { storage[key] } }

    func string(forKey key: String) -> String? {
        data(forKey: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    func seed(_ data: Data, forKey key: String) { locked { storage[key] = data } }
}

/// A clock that only moves when the test moves it, and whose sleepers only
/// wake when the test fires them.
@MainActor
final class ManualIAPClock: IAPCoordinatorClockProtocol {
    var now: Int64
    private(set) var requestedSleeps: [Int64] = []
    private var sleepers: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var nextSleeperID = 0

    init(now: Int64) {
        self.now = now
    }

    var sleeperCount: Int { sleepers.count }

    func nowUnixSeconds() -> Int64 { now }

    func sleep(seconds: Int64) async throws {
        requestedSleeps.append(seconds)
        nextSleeperID += 1
        let id = nextSleeperID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    sleepers[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancelSleeper(id) }
        }
    }

    private func cancelSleeper(_ id: Int) {
        sleepers.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    /// The timeout elapses.
    func fireSleepers() {
        let waiting = sleepers
        sleepers = [:]
        for continuation in waiting.values { continuation.resume() }
    }
}

// MARK: - Tests

@MainActor
final class AppStoreIAPCoordinatorTests: XCTestCase {
    static let productID = "unlock_all_maps"
    static let startTime: Int64 = 100_000

    /// What 0.8.0 would switch on: the paywall, nothing else decided.
    static let paywalled = IAPStoreConfiguration(
        allRegionsProductID: productID,
        familySharingEnabled: false,
        firstLockedBuild: nil,
        entitlementCacheTTLSeconds: 3600,
        purchaseTimeoutSeconds: 60,
        isPaywallEnabled: true
    )

    struct Harness {
        let client: MockIAPStoreClient
        let keychain: InMemoryIAPKeychainStore
        let clock: ManualIAPClock
        let coordinator: AppStoreIAPCoordinator
    }

    private func makeHarness(
        _ configuration: IAPStoreConfiguration = AppStoreIAPCoordinatorTests.paywalled,
        keychain: InMemoryIAPKeychainStore = InMemoryIAPKeychainStore(),
        now: Int64 = AppStoreIAPCoordinatorTests.startTime
    ) -> Harness {
        let client = MockIAPStoreClient()
        let clock = ManualIAPClock(now: now)
        let coordinator = AppStoreIAPCoordinator(configuration: configuration, client: client, keychain: keychain, clock: clock)
        return Harness(client: client, keychain: keychain, clock: clock, coordinator: coordinator)
    }

    private func configuration(
        familySharing: Bool = false,
        firstLockedBuild: Int? = nil
    ) -> IAPStoreConfiguration {
        var configuration = Self.paywalled
        configuration.familySharingEnabled = familySharing
        configuration.firstLockedBuild = firstLockedBuild
        return configuration
    }

    private func verified(
        _ transactionID: UInt64 = 1001,
        original: UInt64? = nil,
        at purchaseDate: Int64 = 5000,
        revoked revocationDate: Int64? = nil,
        ownership: AppStorePaidOwnershipKind = .purchased,
        product: String = AppStoreIAPCoordinatorTests.productID,
        upgraded: Bool = false
    ) -> IAPStoreTransactionEvent {
        .verified(
            IAPVerifiedTransaction(
                productID: product,
                transactionID: transactionID,
                originalID: original ?? transactionID,
                purchaseDate: purchaseDate,
                revocationDate: revocationDate,
                isUpgraded: upgraded,
                ownershipType: ownership
            )
        )
    }

    private var unverified: IAPStoreTransactionEvent {
        .unverified(productID: Self.productID, reason: "invalidSignature")
    }

    private func save(_ mapID: String, row: String = "save-2026-01-01 000000.json") -> AppStoreSaveCandidate {
        AppStoreSaveCandidate(id: row, row: row, mapID: mapID)
    }

    /// Lets every task already scheduled on the main actor run.
    private func settle() async {
        for _ in 0..<200 { await Task.yield() }
    }

    private func waitUntil(
        _ what: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        for attempt in 0..<4000 {
            if condition() { return }
            if attempt < 400 {
                await Task.yield()
            } else {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        XCTFail("timed out waiting for \(what)", file: file, line: line)
    }

    private func origins(_ coordinator: AppStoreIAPCoordinator) -> [IAPRegionAccessOrigin] {
        coordinator.snapshot().regions.map(\.origin)
    }

    private func auditKinds(_ coordinator: AppStoreIAPCoordinator) -> [IAPAuditKind] {
        coordinator.snapshot().auditTrail.map(\.kind)
    }

    /// IAP-0 option 4A, asked of every region.
    private func assertExistingSavesStayOpen(
        _ coordinator: AppStoreIAPCoordinator,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for access in coordinator.snapshot().regions {
            XCTAssertTrue(access.canOpenExistingSave, "\(access.region) must open", file: file, line: line)
            XCTAssertTrue(access.canSaveExistingGame, "\(access.region) must save", file: file, line: line)
            XCTAssertTrue(coordinator.canOpenExistingSave(in: access.region), file: file, line: line)
        }
    }

    private let allRegions = IAPRegion.allCases
    private func every(_ origin: IAPRegionAccessOrigin) -> [IAPRegionAccessOrigin] {
        Array(repeating: origin, count: IAPRegion.allCases.count)
    }

    // MARK: Configuration

    func testShippingConfigurationKeepsThePaywallOff() {
        let current = IAPStoreConfiguration.current
        XCTAssertFalse(current.isPaywallEnabled)
        XCTAssertFalse(current.isPaywallActive)
        XCTAssertEqual(current.validationIssues, [])
        XCTAssertEqual(current.allRegionsProductID, IAPStoreConfiguration.placeholderAllRegionsProductID)
        XCTAssertFalse(current.familySharingEnabled)
        XCTAssertNil(current.firstLockedBuild)
        XCTAssertEqual(current.entitlementCacheTTLSeconds, 86_400)
        XCTAssertEqual(current.purchaseTimeoutSeconds, 120)
    }

    func testConfigurationValidationNamesEveryBadValue() {
        var configuration = Self.paywalled
        XCTAssertEqual(configuration.validationIssues, [])
        XCTAssertTrue(configuration.isPaywallActive)

        configuration.allRegionsProductID = ""
        XCTAssertEqual(configuration.validationIssues, [.emptyProductID])
        XCTAssertFalse(configuration.isPaywallActive)

        configuration.allRegionsProductID = "unlock all maps!"
        configuration.firstLockedBuild = 1
        configuration.entitlementCacheTTLSeconds = -1
        configuration.purchaseTimeoutSeconds = 0
        XCTAssertEqual(
            configuration.validationIssues,
            [.malformedProductID, .invalidFirstLockedBuild, .negativeEntitlementCacheTTL, .nonPositivePurchaseTimeout]
        )

        XCTAssertTrue(IAPStoreConfiguration.isWellFormedProductID("overseas_maps"))
        XCTAssertTrue(IAPStoreConfiguration.isWellFormedProductID("com.example.game.unlock-all"))
        XCTAssertFalse(IAPStoreConfiguration.isWellFormedProductID("地圖"))
        XCTAssertFalse(IAPStoreConfiguration.isWellFormedProductID(String(repeating: "a", count: 256)))
    }

    func testConfigurationCodableRoundTrip() throws {
        let configuration = self.configuration(familySharing: true, firstLockedBuild: 176)
        let decoded = try JSONDecoder().decode(IAPStoreConfiguration.self, from: JSONEncoder().encode(configuration))
        XCTAssertEqual(decoded, configuration)
    }

    // MARK: Paywall off

    func testPaywallOffOpensEveryRegionAndNeverTouchesStoreOrKeychain() async {
        let harness = makeHarness(.current)
        let coordinator = harness.coordinator

        await coordinator.start(localEvidence: AppStoreStarterInferenceInput(saveCandidates: [save("kansai")]))
        let purchase = await coordinator.purchaseAllRegions()
        let restore = await coordinator.restorePurchases()
        let refresh = await coordinator.refreshEntitlements()
        let stale = await coordinator.refreshIfStale()
        let product = await coordinator.loadProduct()
        await coordinator.handleTransactionUpdate(verified(revoked: 9000))
        await settle()

        XCTAssertEqual(purchase, .paywallDisabled)
        XCTAssertEqual(restore, .paywallDisabled)
        XCTAssertEqual(refresh, .paywallDisabled)
        XCTAssertEqual(stale, .paywallDisabled)
        XCTAssertNil(product)
        XCTAssertEqual(coordinator.claimStarterRegion(.taiwan), .paywallDisabled)

        XCTAssertEqual(harness.client.totalStoreCalls, 0)
        XCTAssertEqual(harness.keychain.readCount, 0)
        XCTAssertEqual(harness.keychain.writeCount, 0)

        let snapshot = coordinator.snapshot()
        XCTAssertFalse(snapshot.isPaywallActive)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.paywallDisabled))
        XCTAssertEqual(snapshot.newGameRegions, allRegions)
        XCTAssertEqual(snapshot.phase, .idle)
        XCTAssertFalse(snapshot.canPurchase)
        XCTAssertFalse(snapshot.canRestore)
        XCTAssertFalse(snapshot.needsStarterSelection)
        XCTAssertEqual(snapshot.revokedRegions, [])
        XCTAssertNil(snapshot.starterRegion)
        assertExistingSavesStayOpen(coordinator)
    }

    func testBrokenConfigurationFailsOpenInsteadOfLockingPlayers() async {
        var broken = Self.paywalled
        broken.allRegionsProductID = ""
        let harness = makeHarness(broken)

        await harness.coordinator.start()
        let purchase = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(purchase, .paywallDisabled)
        XCTAssertEqual(origins(harness.coordinator), every(.paywallDisabled))
        XCTAssertEqual(harness.coordinator.snapshot().configurationIssues, [.emptyProductID])
        XCTAssertTrue(auditKinds(harness.coordinator).contains(.configurationInvalidFailOpen))
        XCTAssertEqual(harness.client.totalStoreCalls, 0)
    }

    // MARK: Purchase

    func testFirstPurchaseUnlocksEveryRegionFinishesAndPersists() async {
        let harness = makeHarness()
        let coordinator = harness.coordinator
        await coordinator.start()

        let before = coordinator.snapshot()
        XCTAssertEqual(before.regions.map(\.origin), every(.locked))
        XCTAssertEqual(before.newGameRegions, [])
        XCTAssertTrue(before.canPurchase)
        XCTAssertEqual(before.purchaseVerdict, .allowedPurchase)
        XCTAssertTrue(before.needsStarterSelection)
        XCTAssertEqual(before.claimableStarterRegions, allRegions)

        harness.client.purchaseResult = verified(1001)
        let result = await coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .purchased)
        XCTAssertFalse(result.shouldPresentError)
        XCTAssertEqual(harness.client.purchaseCalls, [Self.productID])
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])

        let after = coordinator.snapshot()
        XCTAssertEqual(after.phase, .purchaseCompleted)
        XCTAssertFalse(after.isBusy)
        XCTAssertEqual(after.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(after.newGameRegions, allRegions)
        XCTAssertEqual(after.unlockOrigin, .purchased)
        XCTAssertEqual(after.purchaseVerdict, .alreadyOwnedBlocked)
        XCTAssertFalse(after.canPurchase)
        XCTAssertFalse(after.needsStarterSelection)
        XCTAssertEqual(after.storageHealth, .healthy)
        XCTAssertNotNil(harness.keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey))

        coordinator.acknowledgePhase()
        XCTAssertEqual(coordinator.snapshot().phase, .idle)
    }

    func testPurchasePublishesPurchasingThenCompleted() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        var phases: [IAPCoordinatorPhase] = []
        harness.coordinator.onSnapshotChange = { phases.append($0.phase) }

        harness.client.holdPurchases = true
        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the store purchase to start") { harness.client.heldPurchaseCount == 1 }

        let during = harness.coordinator.snapshot()
        XCTAssertEqual(during.phase, .purchasing)
        XCTAssertTrue(during.isBusy)
        XCTAssertFalse(during.canPurchase)
        XCTAssertFalse(during.canRestore)

        harness.client.resolvePurchase(verified())
        let result = await purchase.value
        XCTAssertEqual(result, .purchased)

        var distinct: [IAPCoordinatorPhase] = []
        for phase in phases where distinct.last != phase { distinct.append(phase) }
        XCTAssertEqual(distinct, [.purchasing, .purchaseCompleted])
    }

    func testDoubleTapStartsOnlyOneStorePurchase() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true

        let first = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the store purchase to start") { harness.client.heldPurchaseCount == 1 }

        let second = await harness.coordinator.purchaseAllRegions()
        let third = await harness.coordinator.purchaseAllRegions()
        let restore = await harness.coordinator.restorePurchases()

        XCTAssertEqual(second, .ignoredOperationInFlight)
        XCTAssertEqual(third, .ignoredOperationInFlight)
        XCTAssertEqual(restore, .ignoredOperationInFlight)
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)
        XCTAssertEqual(harness.client.syncCallCount, 0)
        XCTAssertEqual(harness.coordinator.snapshot().phase, .purchasing)

        harness.client.resolvePurchase(verified())
        let result = await first.value
        XCTAssertEqual(result, .purchased)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
        XCTAssertEqual(auditKinds(harness.coordinator).filter { $0 == .duplicateRequestIgnored }.count, 3)
    }

    func testDoubleTapOnRestoreStartsOnlyOneSyncAndBlocksPurchase() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdSync = true

        let first = Task { await harness.coordinator.restorePurchases() }
        await waitUntil("the store sync to start") { harness.client.heldSyncCount == 1 }
        XCTAssertEqual(harness.coordinator.snapshot().phase, .restoring)

        let second = await harness.coordinator.restorePurchases()
        let purchase = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(second, .ignoredOperationInFlight)
        XCTAssertEqual(purchase, .ignoredOperationInFlight)
        XCTAssertEqual(harness.client.syncCallCount, 1)
        XCTAssertEqual(harness.client.purchaseCalls, [])

        harness.client.resolveSync(.synced([verified()]))
        let result = await first.value
        XCTAssertEqual(result, .completed(.restoredCount(1)))
    }

    func testUserCancelledIsSilentAndLeavesNoError() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = .userCancelled

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .userCancelled)
        XCTAssertFalse(result.shouldPresentError)
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .idle)
        XCTAssertTrue(snapshot.canPurchase)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(harness.client.finishedTransactionIDs, [])
        XCTAssertFalse(snapshot.auditTrail.contains { $0.kind == .purchaseFailed })
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .purchaseCancelled && $0.detail == "error=0" })
    }

    func testNetworkAndStoreFailuresAreRecoverable() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        harness.client.purchaseResult = .networkError
        let offline = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(offline, .failed(.networkUnavailable))
        XCTAssertTrue(offline.shouldPresentError)
        XCTAssertEqual(harness.coordinator.snapshot().phase, .failed(.networkUnavailable))
        XCTAssertTrue(harness.coordinator.snapshot().canPurchase)

        harness.client.purchaseResult = .storeUnavailable
        let unavailable = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(unavailable, .failed(.storeUnavailable))
        XCTAssertEqual(origins(harness.coordinator), every(.locked))

        harness.client.purchaseResult = verified()
        let retried = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(retried, .purchased)
        XCTAssertEqual(harness.client.purchaseCalls.count, 3)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
    }

    func testUnverifiedPurchaseNeverUnlocksAndIsNeverFinished() async {
        let keychain = InMemoryIAPKeychainStore()
        let harness = makeHarness(keychain: keychain)
        await harness.coordinator.start()
        harness.client.purchaseResult = unverified

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .failed(.verificationFailed))
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(snapshot.unlockOrigin, .locked)
        XCTAssertEqual(snapshot.rejectedUnverifiedCount, 1)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [])

        // Nothing of it reached the cache either.
        let relaunched = makeHarness(keychain: keychain)
        relaunched.client.entitlementsResult = .networkError
        await relaunched.coordinator.start()
        XCTAssertEqual(origins(relaunched.coordinator), every(.locked))
    }

    func testOwnedBundleIsNeverChargedTwice() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified()
        _ = await harness.coordinator.purchaseAllRegions()

        let again = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(again, .blocked(.alreadyOwnedBlocked))
        XCTAssertFalse(again.shouldPresentError)
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)
    }

    func testVerifiedTransactionOfAnotherProductUnlocksNothing() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(product: "some_other_product")

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .failed(.purchaseNotGranted))
        XCTAssertEqual(origins(harness.coordinator), every(.locked))
        XCTAssertEqual(harness.client.finishedTransactionIDs, [])
        XCTAssertTrue(auditKinds(harness.coordinator).contains(.foreignProductIgnored))
    }

    func testMalformedTransactionNumbersAreRejected() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(7, original: 0))
        await harness.coordinator.handleTransactionUpdate(verified(8, original: UInt64.max))
        await harness.coordinator.handleTransactionUpdate(verified(9, original: UInt64(Int64.max)))
        await harness.coordinator.handleTransactionUpdate(verified(0, original: 10))
        await harness.coordinator.handleTransactionUpdate(verified(11, at: -5))

        XCTAssertEqual(origins(harness.coordinator), every(.locked))
        XCTAssertEqual(harness.client.finishedTransactionIDs, [])
        XCTAssertEqual(auditKinds(harness.coordinator).filter { $0 == .malformedRejected }.count, 5)
    }

    /// Decision 1825 (R-05): the live client keeps every verified transaction
    /// it hands out until it is finished or released, so each delivery ends in
    /// exactly one of the two, whichever way it came and whatever it was.
    func testEveryVerifiedDeliveryIsFinishedOrReleasedExactlyOnce() async {
        let odd: [(event: IAPStoreTransactionEvent, id: UInt64, finished: Bool)] = [
            (verified(1), 1, true),
            (verified(2, revoked: 6000), 2, true),
            (verified(3, upgraded: true), 3, true),
            (verified(4, ownership: .familyShared), 4, true),
            (verified(5, product: "some_other_product"), 5, false),
            (verified(6, original: 0), 6, false),
            (verified(7, at: -5), 7, false),
        ]
        let finished = odd.filter(\.finished).map(\.id), released = odd.filter { !$0.finished }.map(\.id)

        let updates = makeHarness()
        await updates.coordinator.start()
        for delivery in odd { await updates.coordinator.handleTransactionUpdate(delivery.event) }
        await updates.coordinator.handleTransactionUpdate(unverified)
        XCTAssertEqual(updates.client.finishedTransactionIDs, finished)
        XCTAssertEqual(updates.client.releasedTransactionIDs, released)

        let refresh = makeHarness()
        refresh.client.entitlementsResult = .entitlements(odd.map(\.event) + [unverified])
        await refresh.coordinator.start()
        XCTAssertEqual(refresh.client.finishedTransactionIDs, finished)
        XCTAssertEqual(refresh.client.releasedTransactionIDs, released)

        let restore = makeHarness()
        await restore.coordinator.start()
        restore.client.syncResult = .synced(odd.map(\.event))
        _ = await restore.coordinator.restorePurchases()
        XCTAssertEqual(restore.client.finishedTransactionIDs, finished)
        XCTAssertEqual(restore.client.releasedTransactionIDs, released)

        for delivery in odd {
            let purchase = makeHarness()
            await purchase.coordinator.start()
            purchase.client.purchaseResult = delivery.event
            _ = await purchase.coordinator.purchaseAllRegions()
            XCTAssertEqual(purchase.client.finishedTransactionIDs, delivery.finished ? [delivery.id] : [])
            XCTAssertEqual(purchase.client.releasedTransactionIDs, delivery.finished ? [] : [delivery.id])
        }
    }

    func testUpgradedTransactionGrantsNothing() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(1001, upgraded: true))

        XCTAssertEqual(origins(harness.coordinator), every(.locked))
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
    }

    func testPurchaseAnsweredWithARevokedTransactionGrantsNothing() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001, revoked: 6000)

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .failed(.purchaseNotGranted))
        XCTAssertEqual(harness.coordinator.snapshot().newGameRegions, [])
        XCTAssertEqual(harness.coordinator.snapshot().revokedRegions, allRegions)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
    }

    func testBackgroundUnlockDuringAPurchaseSurvivesItsCancellation() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true
        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the store purchase to start") { harness.client.heldPurchaseCount == 1 }

        await harness.coordinator.handleTransactionUpdate(verified(2002))
        XCTAssertEqual(harness.coordinator.snapshot().phase, .purchasing)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))

        harness.client.resolvePurchase(.userCancelled)
        let result = await purchase.value
        XCTAssertEqual(result, .userCancelled)
        XCTAssertEqual(harness.coordinator.snapshot().phase, .idle)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
    }

    // MARK: Ask to Buy

    func testPendingApprovalIsNotAnErrorAndDoesNotBlockAnotherRequest() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = .pending

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .awaitingApproval)
        XCTAssertFalse(result.shouldPresentError)
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .awaitingApproval)
        XCTAssertTrue(snapshot.isAwaitingApproval)
        XCTAssertEqual(snapshot.purchaseVerdict, .allowedPurchase)
        XCTAssertTrue(snapshot.canPurchase)
        XCTAssertTrue(snapshot.canRestore)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(harness.client.finishedTransactionIDs, [])

        // Decision 1791: StoreKit does not notify the app when a parent
        // declines Ask to Buy, and lists repeated attempts without double
        // charging, so a second request reaches the store cleanly.
        let second = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(second, .awaitingApproval)
        XCTAssertEqual(harness.client.purchaseCalls.count, 2)

        // Waiting for a parent does not take the free pick away.
        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.taiwan),
            .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan")
        )
    }

    func testApprovalArrivingInTheBackgroundUnlocksAndFinishes() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = .pending
        _ = await harness.coordinator.purchaseAllRegions()

        harness.client.deliverUpdate(verified(2001, at: 7000))
        await waitUntil("the approved transaction to be finished") { harness.client.finishedTransactionIDs == [2001] }

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .purchaseCompleted)
        XCTAssertFalse(snapshot.isAwaitingApproval)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.purchaseVerdict, .alreadyOwnedBlocked)
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)
    }

    func testPendingSurvivesRelaunchAndExpiresAfterTheHoldWindow() async {
        let keychain = InMemoryIAPKeychainStore()
        let first = makeHarness(keychain: keychain)
        await first.coordinator.start()
        first.client.purchaseResult = .pending
        _ = await first.coordinator.purchaseAllRegions()

        let relaunched = makeHarness(keychain: keychain, now: Self.startTime + 100)
        await relaunched.coordinator.start()
        XCTAssertEqual(relaunched.coordinator.snapshot().phase, .idle)
        XCTAssertTrue(relaunched.coordinator.snapshot().isAwaitingApproval)
        XCTAssertTrue(relaunched.coordinator.snapshot().canPurchase)
        relaunched.client.purchaseResult = .pending
        let retry = await relaunched.coordinator.purchaseAllRegions()
        XCTAssertEqual(retry, .awaitingApproval)
        XCTAssertEqual(relaunched.client.purchaseCalls, [Self.productID])

        let window = AppStoreStoreKitFamilyRevocationSpec.askToBuyHoldWindowSec
        relaunched.clock.now = Self.startTime + window - 1
        XCTAssertTrue(relaunched.coordinator.snapshot().isAwaitingApproval)
        relaunched.clock.now = Self.startTime + window
        XCTAssertFalse(relaunched.coordinator.snapshot().isAwaitingApproval)
        XCTAssertTrue(relaunched.coordinator.snapshot().canPurchase)

        relaunched.client.purchaseResult = verified()
        let bought = await relaunched.coordinator.purchaseAllRegions()
        XCTAssertEqual(bought, .purchased)
    }

    func testUpdatesStreamCarryingNoTransactionChangesNothing() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        for event in [IAPStoreTransactionEvent.pending, .userCancelled, .networkError, .storeUnavailable] {
            await harness.coordinator.handleTransactionUpdate(event)
        }

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .idle)
        XCTAssertFalse(snapshot.isAwaitingApproval)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(snapshot.auditTrail.filter { $0.kind == .storeEventIgnored }.count, 4)
    }

    // MARK: Refund, revocation and 4A

    func testRefundLocksNewGamesButExistingSavesStayPlayable() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.revokedExistingSavesOnly))
        XCTAssertEqual(snapshot.newGameRegions, [])
        XCTAssertEqual(snapshot.revokedRegions, allRegions)
        XCTAssertEqual(snapshot.unlockOrigin, .locked)
        XCTAssertEqual(snapshot.entitlementLossNotice, .refunded)
        XCTAssertTrue(snapshot.canPurchase, "a refunded player may buy again")
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001, 1001])
        for region in allRegions {
            XCTAssertFalse(harness.coordinator.canStartNewGame(in: region))
        }
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testRefundedRegionCannotBeClaimedAsTheFreeStarter() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        for region in allRegions {
            XCTAssertEqual(harness.coordinator.claimStarterRegion(region), .blocked(.refundedRegionNotEligible))
        }
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.claimableStarterRegions, [])
        XCTAssertFalse(snapshot.needsStarterSelection)
        XCTAssertNil(snapshot.starterRegion)
        XCTAssertNil(harness.keychain.data(forKey: AppStoreIAPCoordinator.freeMapKeychainKey))
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testStarterChosenBeforeThePurchaseSurvivesItsRefund() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.taiwan),
            .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan")
        )
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        XCTAssertEqual(
            origins(harness.coordinator),
            [.freeStarter, .revokedExistingSavesOnly, .revokedExistingSavesOnly, .revokedExistingSavesOnly]
        )
        XCTAssertEqual(harness.coordinator.snapshot().newGameRegions, [.taiwan])
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.hongKong), .blocked(.refundedRegionNotEligible))
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testBuyingAgainAfterARefundRestoresAccess() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        harness.client.purchaseResult = verified(1002, at: 9500)
        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .purchased)
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertNil(snapshot.entitlementLossNotice)
        XCTAssertEqual(harness.client.purchaseCalls.count, 2)
    }

    func testRevokingAnOlderPurchaseDoesNotRevokeANewerOne() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(2002, at: 7000))
        await harness.coordinator.handleTransactionUpdate(verified(1001, at: 5000, revoked: 6000))

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.unlockOrigin, .purchased)
        XCTAssertNil(snapshot.entitlementLossNotice)
        XCTAssertEqual(snapshot.purchaseVerdict, .alreadyOwnedBlocked)
    }

    func testRevocationLandsOnItsPurchaseEvenWhenTheDateDiffers() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(1001, at: 5000))
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        await harness.coordinator.handleTransactionUpdate(verified(1001, at: 5003, revoked: 9000))

        XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
    }

    func testEntitlementLossNoticeIsRaisedOnce() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(1001))
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))
        XCTAssertEqual(harness.coordinator.snapshot().entitlementLossNotice, .refunded)

        harness.coordinator.acknowledgeEntitlementLossNotice()
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)

        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))
        await harness.coordinator.handleTransactionUpdate(verified(1001))
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)
        XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
    }

    func testUnverifiedDeliveryCanNeitherGrantNorRevoke() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(unverified)
        XCTAssertEqual(origins(harness.coordinator), every(.locked))

        await harness.coordinator.handleTransactionUpdate(verified(1001))
        await harness.coordinator.handleTransactionUpdate(unverified)

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.rejectedUnverifiedCount, 2)
        XCTAssertEqual(snapshot.revokedRegions, [])
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
    }

    // MARK: Family Sharing

    func testFamilyShareUnlocksWhenFamilySharingIsOn() async {
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.familySharedBundle))
        XCTAssertEqual(snapshot.unlockOrigin, .familyShared)
        XCTAssertEqual(snapshot.newGameRegions, allRegions)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [3001])
    }

    func testFamilyShareIsRefusedWhenFamilySharingIsOff() async {
        let harness = makeHarness(configuration(familySharing: false))
        await harness.coordinator.start()

        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))

        var snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(snapshot.unlockOrigin, .locked)
        XCTAssertTrue(snapshot.canPurchase)
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .familySharedIgnored })
        XCTAssertEqual(harness.client.finishedTransactionIDs, [3001])

        // Never granted, so its end revokes nothing and costs no free pick.
        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))
        snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.revokedRegions, [])
        XCTAssertNil(snapshot.entitlementLossNotice)
        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.kansai),
            .claimed(region: .kansai, mapIDForLocalPreferences: "kansai")
        )
    }

    func testLeavingTheFamilyLocksNewGamesAndKeepsSaves() async {
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))

        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))

        // Decision 1856: as never bought, not as refunded.
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertEqual(snapshot.newGameRegions, [])
        XCTAssertEqual(snapshot.revokedRegions, [])
        XCTAssertEqual(snapshot.unlockOrigin, .locked)
        XCTAssertEqual(snapshot.entitlementLossNotice, .familySharingExited)
        XCTAssertTrue(snapshot.canPurchase)
        assertExistingSavesStayOpen(harness.coordinator)
    }

    /// Decision 1856: a family member who never bought and never picked keeps
    /// the one free pick after the share ends, and is not told of a refund.
    func testLeavingTheFamilyKeepsTheOneFreePick() async {
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.kansai), .blocked(.alreadyOwnedBlocked))

        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))

        let left = harness.coordinator.snapshot()
        XCTAssertEqual(left.claimableStarterRegions, allRegions)
        XCTAssertTrue(left.needsStarterSelection)
        XCTAssertNil(left.starterRegion)
        for language in DisplayLanguage.allCases {
            let refunded = MapUnlockCopy.freeNoneRefunded(in: language)
            XCTAssertEqual(MapUnlockCopy.pickerHint(for: left, in: language), MapUnlockCopy.freeHintPicker(in: language))
            XCTAssertNotEqual(MapUnlockCopy.settingsStatus(for: left, in: language), refunded)
            XCTAssertNotEqual(MapUnlockCopy.pickerRowStatus(for: left, in: language), refunded)
        }

        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.kansai),
            .claimed(region: .kansai, mapIDForLocalPreferences: "kansai")
        )
        XCTAssertEqual(harness.coordinator.snapshot().newGameRegions, [.kansai])
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.taiwan), .blocked(.starterAlreadyLockedBlocked), "one pick only")
        // The end of the share delivered again changes nothing.
        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))
        XCTAssertEqual(harness.coordinator.snapshot().newGameRegions, [.kansai])
        assertExistingSavesStayOpen(harness.coordinator)
    }

    /// Decision 1856: a pick made before joining stands, and is the only one.
    func testAPickMadeBeforeTheFamilyShareIsTheOnlyOneAfterIt() async {
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()
        _ = harness.coordinator.claimStarterRegion(.taiwan)
        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))
        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))

        XCTAssertEqual(origins(harness.coordinator), [.freeStarter, .locked, .locked, .locked])
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.kansai), .blocked(.starterAlreadyLockedBlocked))
    }

    /// Decision 1856: whoever bought and was refunded gets no free pick from
    /// joining and leaving a family, in whichever order the store tells it.
    func testLeavingTheFamilyNeverForgivesARefund() async {
        let refund = verified(1001, revoked: 6000)
        let shared = verified(3001, at: 7000, ownership: .familyShared)
        let ended = verified(3001, at: 7000, revoked: 8000, ownership: .familyShared)
        for order in [[refund, shared, ended], [shared, refund, ended], [shared, ended, refund], [ended, refund]] {
            let harness = makeHarness(configuration(familySharing: true))
            await harness.coordinator.start()
            for event in order { await harness.coordinator.handleTransactionUpdate(event) }

            XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
            XCTAssertEqual(harness.coordinator.snapshot().claimableStarterRegions, [])
            for region in allRegions {
                XCTAssertEqual(harness.coordinator.claimStarterRegion(region), .blocked(.refundedRegionNotEligible))
            }
            assertExistingSavesStayOpen(harness.coordinator)
        }

        // One and the same purchase, its refund delivered as a family share's.
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(1001))
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 6000, ownership: .familyShared))
        XCTAssertEqual(harness.coordinator.snapshot().entitlementLossNotice, .refunded)
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.taiwan), .blocked(.refundedRegionNotEligible))
    }

    /// Decision 1856: told apart after a relaunch too, from the cache alone,
    /// whose format is the one before: a build before 1856 wrote the same.
    /// What was played under the share never becomes the pick by itself.
    func testAnEndedFamilyShareIsToldFromARefundInTheCache() async throws {
        let keychain = InMemoryIAPKeychainStore()
        let first = makeHarness(configuration(familySharing: true), keychain: keychain)
        await first.coordinator.start()
        await first.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))
        await first.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))
        let data = try XCTUnwrap(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("familySharedOriginalIDs"))

        let relaunched = makeHarness(configuration(familySharing: true), keychain: keychain)
        relaunched.client.entitlementsResult = .networkError
        await relaunched.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(airRoutesOpenedMapIDs: ["hongKong"], saveCandidates: [save("kansai")])
        )
        XCTAssertNil(relaunched.coordinator.snapshot().starterRegion)
        XCTAssertEqual(relaunched.coordinator.snapshot().claimableStarterRegions, allRegions)

        // A record whose ownership is not on file counts as a refund.
        var state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        state["ownership"] = [Any]()
        let unknown = InMemoryIAPKeychainStore()
        unknown.seed(try JSONSerialization.data(withJSONObject: state), forKey: AppStoreIAPCoordinator.stateKeychainKey)
        let strict = makeHarness(configuration(familySharing: true), keychain: unknown)
        strict.client.entitlementsResult = .networkError
        await strict.coordinator.start()
        XCTAssertEqual(strict.coordinator.claimStarterRegion(.taiwan), .blocked(.refundedRegionNotEligible))
    }

    func testOwnPurchaseOutlivesTheFamilyShareEnding() async {
        let harness = makeHarness(configuration(familySharing: true))
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))
        await harness.coordinator.handleTransactionUpdate(verified(1001, at: 6000))
        XCTAssertEqual(harness.coordinator.snapshot().unlockOrigin, .purchased)

        await harness.coordinator.handleTransactionUpdate(verified(3001, revoked: 8000, ownership: .familyShared))

        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)
    }

    func testCachedFamilyShareIsDroppedWhenFamilySharingIsOff() async {
        let keychain = InMemoryIAPKeychainStore()
        let sharing = makeHarness(configuration(familySharing: true), keychain: keychain)
        await sharing.coordinator.start()
        await sharing.coordinator.handleTransactionUpdate(verified(3001, ownership: .familyShared))
        XCTAssertEqual(origins(sharing.coordinator), every(.familySharedBundle))

        let notSharing = makeHarness(configuration(familySharing: false), keychain: keychain)
        notSharing.client.entitlementsResult = .networkError
        await notSharing.coordinator.start()

        XCTAssertEqual(origins(notSharing.coordinator), every(.locked))
        XCTAssertEqual(notSharing.coordinator.snapshot().revokedRegions, [])
    }

    // MARK: Offline and cache

    func testOfflineColdStartKeepsThePurchasedRegions() async {
        let keychain = InMemoryIAPKeychainStore()
        let online = makeHarness(keychain: keychain)
        await online.coordinator.start()
        online.client.purchaseResult = verified()
        _ = await online.coordinator.purchaseAllRegions()

        let tenDays: Int64 = 10 * 86_400
        let offline = makeHarness(keychain: keychain, now: Self.startTime + tenDays)
        offline.client.entitlementsResult = .networkError
        offline.client.syncResult = .networkError
        await offline.coordinator.start()

        var snapshot = offline.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.offlineAccess, .cachedPlayable)
        XCTAssertEqual(snapshot.lastVerifiedAtUnixSec, Self.startTime)
        XCTAssertTrue(snapshot.needsRefresh)

        let refresh = await offline.coordinator.refreshEntitlements()
        XCTAssertEqual(refresh, .keptCacheStoreUnreachable)
        let restore = await offline.coordinator.restorePurchases()
        XCTAssertEqual(restore, .completed(.networkUnavailableKeptLocalCache))

        snapshot = offline.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.phase, .restoreCompleted(.networkUnavailableKeptLocalCache))
    }

    func testOfflineColdStartKeepsTheFreeStarter() async {
        let keychain = InMemoryIAPKeychainStore()
        let online = makeHarness(keychain: keychain)
        await online.coordinator.start()
        XCTAssertEqual(
            online.coordinator.claimStarterRegion(.hongKong),
            .claimed(region: .hongKong, mapIDForLocalPreferences: "hongKong")
        )

        let offline = makeHarness(keychain: keychain)
        offline.client.entitlementsResult = .storeUnavailable
        await offline.coordinator.start()

        let snapshot = offline.coordinator.snapshot()
        XCTAssertEqual(snapshot.starterRegion, .hongKong)
        XCTAssertEqual(snapshot.starterSource, .launcherPreferencesFreeMap)
        XCTAssertEqual(snapshot.newGameRegions, [.hongKong])
        XCTAssertEqual(snapshot.access(for: .hongKong)?.origin, .freeStarter)
        XCTAssertEqual(offline.coordinator.claimStarterRegion(.taiwan), .blocked(.starterAlreadyLockedBlocked))
    }

    func testAnEmptyEntitlementReadNeverDowngrades() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified()
        _ = await harness.coordinator.purchaseAllRegions()

        harness.client.entitlementsResult = .entitlements([])
        let result = await harness.coordinator.refreshEntitlements()

        XCTAssertEqual(result, .refreshed)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)
    }

    func testRefreshAppliesARefundTheStoreReports() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        harness.client.entitlementsResult = .entitlements([verified(1001, revoked: 9000)])
        _ = await harness.coordinator.refreshEntitlements()

        XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
        XCTAssertEqual(harness.coordinator.snapshot().entitlementLossNotice, .refunded)
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testCorruptCacheRecoversAndIsRebuiltFromTheStore() async {
        let keychain = InMemoryIAPKeychainStore()
        keychain.seed(Data("{ not a cache".utf8), forKey: AppStoreIAPCoordinator.stateKeychainKey)
        keychain.seed(Data("kansai".utf8), forKey: AppStoreIAPCoordinator.freeMapKeychainKey)
        let harness = makeHarness(keychain: keychain)
        harness.client.entitlementsResult = .entitlements([verified(1001)])

        await harness.coordinator.start()

        let snapshot = harness.coordinator.snapshot()
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .persistedStateCorruptRecovered })
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.starterRegion, .kansai)
        XCTAssertEqual(snapshot.starterSource, .keychainFreeMap)
        XCTAssertEqual(snapshot.storageHealth, .healthy)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
        let rewritten = keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey) ?? Data()
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: rewritten))
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testCacheFromOlderSchemaIsNotTrustedAndRecoversCleanly() async {
        let keychain = InMemoryIAPKeychainStore()
        keychain.seed(Data(#"{"schemaVersion":0}"#.utf8), forKey: AppStoreIAPCoordinator.stateKeychainKey)
        let harness = makeHarness(keychain: keychain)

        await harness.coordinator.start()

        XCTAssertTrue(auditKinds(harness.coordinator).contains(.persistedStateCorruptRecovered))
        XCTAssertEqual(origins(harness.coordinator), every(.locked))
        XCTAssertEqual(harness.coordinator.snapshot().storageHealth, .healthy)
    }

    /// Decision 1801 (PATCH-5 / R-09): a Keychain ledger written by a newer
    /// build (`schemaVersion > persistedSchemaVersion`) is treated as read-only
    /// (`stateReadFailed = true`) rather than corrupt, so a downgraded build
    /// never overwrites the newer build's persisted state while still allowing
    /// online entitlements and free-starter claims to operate cleanly.
    func testFutureSchemaCacheIsReadOnlyAndNeverOverwritten() async {
        let payloads = [
            Data(#"{"schemaVersion":999}"#.utf8),
            Data(#"{"schemaVersion":2,"futureField":"v2-only","ledger":{"events":[]}}"#.utf8),
        ]
        for futurePayload in payloads {
            let keychain = InMemoryIAPKeychainStore()
            keychain.seed(futurePayload, forKey: AppStoreIAPCoordinator.stateKeychainKey)
            let writesBefore = keychain.writeCount

            let harness = makeHarness(keychain: keychain)
            harness.client.entitlementsResult = .networkError
            await harness.coordinator.start()

            var snapshot = harness.coordinator.snapshot()
            XCTAssertEqual(origins(harness.coordinator), every(.locked))
            XCTAssertEqual(snapshot.storageHealth, .readFailed)
            XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .storageReadFailed && $0.detail.contains("schema=") })
            XCTAssertFalse(auditKinds(harness.coordinator).contains(.persistedStateCorruptRecovered))
            XCTAssertEqual(keychain.writeCount, writesBefore, "must not overwrite newer schema payload on launch")
            XCTAssertEqual(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey), futurePayload)

            // Online refresh and purchase update in-memory access cleanly, yet
            // still never overwrite the newer-schema Keychain payload.
            harness.client.entitlementsResult = .entitlements([verified(1001)])
            let refresh = await harness.coordinator.refreshEntitlements()
            XCTAssertEqual(refresh, .refreshed)
            XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
            XCTAssertEqual(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey), futurePayload)
            XCTAssertEqual(keychain.writeCount, writesBefore)

            // Restore and starter-claim persistence on freeMap stay independent
            // and never clobber `stateKeychainKey`.
            harness.client.syncResult = .synced([])
            _ = await harness.coordinator.restorePurchases()
            XCTAssertEqual(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey), futurePayload)

            // Separate freeMap key remains writable when unclaimed.
            let starterClaim = harness.coordinator.claimStarterRegion(.taiwan)
            XCTAssertEqual(starterClaim, .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan"))
            XCTAssertEqual(keychain.string(forKey: AppStoreIAPCoordinator.freeMapKeychainKey), "taiwan")
            XCTAssertEqual(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey), futurePayload)
            snapshot = harness.coordinator.snapshot()
            XCTAssertEqual(snapshot.storageHealth, .readFailed)
            assertExistingSavesStayOpen(harness.coordinator)
        }
    }

    func testUnreadableKeychainIsNeverOverwrittenAndRecovers() async {
        let keychain = InMemoryIAPKeychainStore()
        let first = makeHarness(keychain: keychain)
        await first.coordinator.start()
        first.client.purchaseResult = verified()
        _ = await first.coordinator.purchaseAllRegions()
        let saved = keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey)
        XCTAssertNotNil(saved)

        keychain.failReads = true
        let writesBefore = keychain.writeCount
        let relaunched = makeHarness(keychain: keychain)
        relaunched.client.entitlementsResult = .networkError
        await relaunched.coordinator.start()

        XCTAssertEqual(relaunched.coordinator.snapshot().storageHealth, .readFailed)
        XCTAssertEqual(keychain.writeCount, writesBefore, "nothing is written over a cache that was never read")
        XCTAssertEqual(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey), saved)
        XCTAssertEqual(relaunched.coordinator.claimStarterRegion(.taiwan), .storageUnavailable)
        assertExistingSavesStayOpen(relaunched.coordinator)

        keychain.failReads = false
        _ = await relaunched.coordinator.refreshEntitlements()

        let snapshot = relaunched.coordinator.snapshot()
        XCTAssertEqual(snapshot.storageHealth, .healthy)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .storageRecovered })
    }

    func testFailedKeychainWriteKeepsTheGrantAndIsRetried() async {
        let keychain = InMemoryIAPKeychainStore()
        keychain.failWrites = true
        let harness = makeHarness(keychain: keychain)
        await harness.coordinator.start()
        harness.client.purchaseResult = verified()

        let result = await harness.coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .purchased)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        XCTAssertEqual(harness.coordinator.snapshot().storageHealth, .writeFailed)
        XCTAssertNil(keychain.data(forKey: AppStoreIAPCoordinator.stateKeychainKey))

        keychain.failWrites = false
        _ = await harness.coordinator.refreshEntitlements()
        XCTAssertEqual(harness.coordinator.snapshot().storageHealth, .healthy)

        let relaunched = makeHarness(keychain: keychain)
        relaunched.client.entitlementsResult = .networkError
        await relaunched.coordinator.start()
        XCTAssertEqual(origins(relaunched.coordinator), every(.purchasedBundle))
    }

    func testCacheTTLAsksForARefreshAndNeverLocks() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified()
        _ = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(harness.client.entitlementsCallCount, 1)
        XCTAssertFalse(harness.coordinator.snapshot().needsRefresh)

        harness.clock.now = Self.startTime + 3599
        let fresh = await harness.coordinator.refreshIfStale()
        XCTAssertNil(fresh)
        XCTAssertEqual(harness.client.entitlementsCallCount, 1)

        harness.clock.now = Self.startTime + 3600
        XCTAssertTrue(harness.coordinator.snapshot().needsRefresh)
        let stale = await harness.coordinator.refreshIfStale()
        XCTAssertEqual(stale, .refreshed)
        XCTAssertEqual(harness.client.entitlementsCallCount, 2)
        XCTAssertEqual(harness.coordinator.snapshot().lastVerifiedAtUnixSec, Self.startTime + 3600)

        // Four hundred days without a network: stale, still playable.
        harness.clock.now += 400 * 86_400
        harness.client.entitlementsResult = .networkError
        let offline = await harness.coordinator.refreshIfStale()
        XCTAssertEqual(offline, .keptCacheStoreUnreachable)
        XCTAssertEqual(harness.coordinator.snapshot().offlineAccess, .cachedPlayable)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))

        // A clock set back is stale too, and locks nothing either.
        harness.clock.now = 50
        XCTAssertTrue(harness.coordinator.snapshot().needsRefresh)
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
    }

    // MARK: Legacy players

    func testPlayerFromBeforeTheFirstLockedBuildKeepsEverythingAndIsNeverCharged() async {
        let harness = makeHarness(configuration(firstLockedBuild: 176))
        harness.client.appTransactionResult = .verified(originalAppVersion: "175", environment: .production)

        await harness.coordinator.start()

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.legacyFreeAccess))
        XCTAssertEqual(snapshot.newGameRegions, allRegions)
        XCTAssertEqual(snapshot.unlockOrigin, .legacyFreeAccess)
        XCTAssertEqual(snapshot.storeEnvironment, .production)
        XCTAssertEqual(snapshot.purchaseVerdict, .alreadyOwnedBlocked)
        XCTAssertFalse(snapshot.canPurchase)
        XCTAssertFalse(snapshot.needsStarterSelection)

        let purchase = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(purchase, .blocked(.alreadyOwnedBlocked))
        XCTAssertEqual(harness.client.purchaseCalls, [])
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.taiwan), .blocked(.alreadyOwnedBlocked))
    }

    func testLegacyExemptionIsDeniedWithoutProductionEvidenceBelowTheCutoff() async {
        let cases: [(Int?, IAPStoreAppTransactionResult)] = [
            (176, .verified(originalAppVersion: "175", environment: .sandbox)),
            (176, .verified(originalAppVersion: "175", environment: .xcode)),
            (176, .verified(originalAppVersion: "176", environment: .production)),
            (176, .verified(originalAppVersion: "1.0", environment: .production)),
            (176, .verified(originalAppVersion: nil, environment: .production)),
            (176, .unverified),
            (176, .unavailable),
            (nil, .verified(originalAppVersion: "100", environment: .production)),
        ]
        for (cutoff, appTransaction) in cases {
            let harness = makeHarness(configuration(firstLockedBuild: cutoff))
            harness.client.appTransactionResult = appTransaction
            await harness.coordinator.start()
            XCTAssertEqual(origins(harness.coordinator), every(.locked), "\(String(describing: cutoff)) \(appTransaction)")
            XCTAssertEqual(harness.coordinator.snapshot().unlockOrigin, .locked)
        }
    }

    func testLegacyAccessSurvivesARefundAndAnOfflineRelaunch() async {
        let keychain = InMemoryIAPKeychainStore()
        let harness = makeHarness(configuration(firstLockedBuild: 176), keychain: keychain)
        harness.client.appTransactionResult = .verified(originalAppVersion: "120", environment: .production)
        await harness.coordinator.start()
        await harness.coordinator.handleTransactionUpdate(verified(1001))
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        XCTAssertEqual(origins(harness.coordinator), every(.legacyFreeAccess))
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)

        let offline = makeHarness(configuration(firstLockedBuild: 176), keychain: keychain)
        offline.client.entitlementsResult = .networkError
        await offline.coordinator.start()
        XCTAssertEqual(origins(offline.coordinator), every(.legacyFreeAccess))
        XCTAssertEqual(offline.client.appTransactionCallCount, 0, "already proven: not asked again")
    }

    // MARK: Free starter

    func testStarterIsInferredAlongTheFiveLayersInOrder() async {
        // Layer 4: the earliest real-world save.
        let fromSave = makeHarness()
        await fromSave.coordinator.start(localEvidence: AppStoreStarterInferenceInput(saveCandidates: [save("kansai")]))
        XCTAssertEqual(
            fromSave.coordinator.lastStarterInference?.outcome,
            .inferred(region: .kansai, source: .earliestRealWorldSave)
        )
        XCTAssertEqual(fromSave.coordinator.snapshot().newGameRegions, [.kansai])

        // Layer 3 beats layer 4; the always-free map is skipped.
        let fromAirRoutes = makeHarness()
        await fromAirRoutes.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(
                airRoutesOpenedMapIDs: ["rovaniemi", "fukuoka"],
                saveCandidates: [save("kansai")]
            )
        )
        XCTAssertEqual(
            fromAirRoutes.coordinator.lastStarterInference?.outcome,
            .inferred(region: .kyushuYamaguchi, source: .airRoutesOpenedFirst)
        )

        // Layer 2 beats layers 3 and 4.
        let keychain = InMemoryIAPKeychainStore()
        keychain.seed(Data("hongKong".utf8), forKey: AppStoreIAPCoordinator.freeMapKeychainKey)
        let fromKeychain = makeHarness(keychain: keychain)
        await fromKeychain.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(airRoutesOpenedMapIDs: ["fukuoka"], saveCandidates: [save("kansai")])
        )
        XCTAssertEqual(
            fromKeychain.coordinator.lastStarterInference?.outcome,
            .inferred(region: .hongKong, source: .keychainFreeMap)
        )

        // Layer 1 beats everything, and leaves the Keychain as it was.
        let fromPreferences = makeHarness(keychain: keychain)
        await fromPreferences.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(
                launcherPreferencesFreeMapID: "taiwan",
                airRoutesOpenedMapIDs: ["fukuoka"],
                saveCandidates: [save("kansai")]
            )
        )
        XCTAssertEqual(fromPreferences.coordinator.snapshot().starterRegion, .taiwan)
        XCTAssertEqual(fromPreferences.coordinator.snapshot().starterSource, .launcherPreferencesFreeMap)
        XCTAssertEqual(keychain.string(forKey: AppStoreIAPCoordinator.freeMapKeychainKey), "hongKong")

        // Layer 5: nothing known, the player picks.
        let unselected = makeHarness()
        await unselected.coordinator.start()
        XCTAssertEqual(unselected.coordinator.lastStarterInference?.outcome, .needsUserSelection)
        XCTAssertTrue(unselected.coordinator.snapshot().needsStarterSelection)
        XCTAssertEqual(unselected.coordinator.snapshot().claimableStarterRegions, allRegions)
    }

    func testStarterInferredFromHistoryIsLatchedIntoTheKeychain() async {
        let keychain = InMemoryIAPKeychainStore()
        let harness = makeHarness(keychain: keychain)
        await harness.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(airRoutesOpenedMapIDs: ["fukuoka"])
        )

        XCTAssertEqual(keychain.string(forKey: AppStoreIAPCoordinator.freeMapKeychainKey), "fukuoka")
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.starterRegion, .kyushuYamaguchi)
        XCTAssertEqual(snapshot.starterSource, .keychainFreeMap)
        XCTAssertEqual(snapshot.starterMapIDForLocalPreferences, "fukuoka")
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .starterLatched })

        // The history changes afterwards; the pick does not.
        let relaunched = makeHarness(keychain: keychain)
        await relaunched.coordinator.start(
            localEvidence: AppStoreStarterInferenceInput(airRoutesOpenedMapIDs: ["kansai"])
        )
        XCTAssertEqual(relaunched.coordinator.snapshot().starterRegion, .kyushuYamaguchi)
        XCTAssertEqual(relaunched.coordinator.claimStarterRegion(.kansai), .blocked(.starterAlreadyLockedBlocked))
    }

    func testClaimingTheStarterWritesTheKeychainAndSpendsThePick() async {
        let harness = makeHarness()
        await harness.coordinator.start()

        let claim = harness.coordinator.claimStarterRegion(.kyushuYamaguchi)

        XCTAssertEqual(claim, .claimed(region: .kyushuYamaguchi, mapIDForLocalPreferences: "fukuoka"))
        XCTAssertEqual(harness.keychain.string(forKey: AppStoreIAPCoordinator.freeMapKeychainKey), "fukuoka")
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.newGameRegions, [.kyushuYamaguchi])
        XCTAssertEqual(snapshot.access(for: .kyushuYamaguchi)?.origin, .freeStarter)
        XCTAssertEqual(snapshot.starterMapIDForLocalPreferences, "fukuoka")
        XCTAssertFalse(snapshot.needsStarterSelection)
        XCTAssertTrue(snapshot.canPurchase, "the free pick does not hide the purchase")

        XCTAssertEqual(harness.coordinator.claimStarterRegion(.taiwan), .blocked(.starterAlreadyLockedBlocked))
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.kyushuYamaguchi), .blocked(.alreadyOwnedBlocked))
        XCTAssertEqual(harness.client.purchaseCalls, [], "a free pick is never a store transaction")
    }

    func testHistoryPlayedUnderAPurchaseNeverBecomesTheFreePick() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        // The player opened Kansai while owning the bundle, then relaunched.
        let history = AppStoreStarterInferenceInput(airRoutesOpenedMapIDs: ["kansai"], saveCandidates: [save("kansai")])
        await harness.coordinator.start(localEvidence: history)
        XCTAssertNil(harness.coordinator.snapshot().starterRegion)
        XCTAssertNil(harness.keychain.data(forKey: AppStoreIAPCoordinator.freeMapKeychainKey))

        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))
        await harness.coordinator.start(localEvidence: history)

        XCTAssertNil(harness.coordinator.snapshot().starterRegion)
        XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
        XCTAssertEqual(harness.coordinator.claimStarterRegion(.kansai), .blocked(.refundedRegionNotEligible))
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testStarterInferredBeforeThePurchaseSurvivesItsRefund() async {
        let harness = makeHarness()
        let history = AppStoreStarterInferenceInput(saveCandidates: [save("taiwan")])
        await harness.coordinator.start(localEvidence: history)
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        await harness.coordinator.start(localEvidence: history)

        XCTAssertEqual(harness.coordinator.snapshot().starterRegion, .taiwan)
        XCTAssertEqual(harness.coordinator.snapshot().newGameRegions, [.taiwan])
    }

    // MARK: Restore

    func testRestoreOnANewDeviceBringsThePurchaseBack() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.syncResult = .synced([verified(1001)])

        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .completed(.restoredCount(1)))
        XCTAssertEqual(harness.client.syncCallCount, 1)
        XCTAssertEqual(harness.client.finishedTransactionIDs, [1001])
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .restoreCompleted(.restoredCount(1)))
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(snapshot.offlineAccess, .verifiedOnline)
    }

    func testRestoreWithNothingToRestoreIsAPlainOutcomeNotAnError() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.syncResult = .synced([])

        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .completed(.noPurchasesFound))
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .restoreCompleted(.noPurchasesFound))
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
        XCTAssertNil(snapshot.entitlementLossNotice)
        XCTAssertTrue(snapshot.needsStarterSelection)
        XCTAssertTrue(snapshot.canPurchase)
    }

    func testRestoreWithoutANetworkKeepsTheLocalCache() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.hongKong),
            .claimed(region: .hongKong, mapIDForLocalPreferences: "hongKong")
        )
        harness.client.purchaseResult = verified()
        _ = await harness.coordinator.purchaseAllRegions()

        harness.client.syncResult = .networkError
        let offline = await harness.coordinator.restorePurchases()
        XCTAssertEqual(offline, .completed(.networkUnavailableKeptLocalCache))
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))

        harness.client.syncResult = .storeUnavailable
        let unavailable = await harness.coordinator.restorePurchases()
        XCTAssertEqual(unavailable, .completed(.networkUnavailableKeptLocalCache))
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        XCTAssertEqual(harness.coordinator.snapshot().starterRegion, .hongKong)
    }

    func testRestoreAfterARefundDoesNotGrantAgain() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()
        await harness.coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))

        harness.client.syncResult = .synced([verified(1001, revoked: 9000)])
        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .completed(.noPurchasesFound))
        XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))

        // A device that never saw the purchase learns of the refund the same way.
        let fresh = makeHarness()
        await fresh.coordinator.start()
        fresh.client.syncResult = .synced([verified(1001, revoked: 9000)])
        let freshResult = await fresh.coordinator.restorePurchases()
        XCTAssertEqual(freshResult, .completed(.noPurchasesFound))
        XCTAssertEqual(fresh.coordinator.snapshot().revokedRegions, allRegions)
        XCTAssertEqual(fresh.coordinator.claimStarterRegion(.taiwan), .blocked(.refundedRegionNotEligible))
    }

    func testCancellingTheRestoreSignInIsSilent() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.syncResult = .userCancelled

        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .userCancelled)
        XCTAssertEqual(harness.coordinator.snapshot().phase, .idle)
        XCTAssertTrue(harness.coordinator.snapshot().canRestore)
    }

    func testRestoreThatNoLongerListsThePurchaseDropsItButKeepsSavesAndStarter() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        XCTAssertEqual(
            harness.coordinator.claimStarterRegion(.taiwan),
            .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan")
        )
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        // Another Apple Account is signed in now: the store answers, with nothing.
        harness.client.syncResult = .synced([])
        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .completed(.noPurchasesFound))
        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.regions.map(\.origin), [.freeStarter, .locked, .locked, .locked])
        XCTAssertEqual(snapshot.unlockOrigin, .locked)
        XCTAssertEqual(snapshot.entitlementLossNotice, .notOwnedConfirmed)
        XCTAssertEqual(snapshot.revokedRegions, [])
        XCTAssertTrue(snapshot.canPurchase)
        assertExistingSavesStayOpen(harness.coordinator)
    }

    func testRestoreWithAnUnverifiedEntryProvesNothingAndKeepsTheCache() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(1001)
        _ = await harness.coordinator.purchaseAllRegions()

        harness.client.syncResult = .synced([unverified])
        let result = await harness.coordinator.restorePurchases()

        XCTAssertEqual(result, .completed(.networkUnavailableKeptLocalCache))
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
        XCTAssertNil(harness.coordinator.snapshot().entitlementLossNotice)
        XCTAssertEqual(harness.coordinator.snapshot().rejectedUnverifiedCount, 1)
    }

    // MARK: Timeout

    func testPurchaseTimeoutReleasesTheScreenAndALateSuccessStillUnlocks() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true

        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the purchase and its watchdog to start") {
            harness.client.heldPurchaseCount == 1 && harness.clock.sleeperCount == 1
        }
        XCTAssertEqual(harness.clock.requestedSleeps.last, 60)

        harness.clock.fireSleepers()
        let result = await purchase.value

        XCTAssertEqual(result, .failed(.timedOut))
        var snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .failed(.timedOut))
        XCTAssertFalse(snapshot.isBusy)
        XCTAssertTrue(snapshot.isPurchaseStillProcessing)
        XCTAssertFalse(snapshot.canPurchase, "the first purchase is still open at the store")
        XCTAssertTrue(snapshot.canRestore)

        let secondTap = await harness.coordinator.purchaseAllRegions()
        XCTAssertEqual(secondTap, .ignoredOperationInFlight)
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)

        harness.client.resolvePurchase(verified(1001))
        await waitUntil("the late purchase to be finished") { harness.client.finishedTransactionIDs == [1001] }
        await waitUntil("the screen to show the purchase") { harness.coordinator.snapshot().phase == .purchaseCompleted }

        snapshot = harness.coordinator.snapshot()
        XCTAssertFalse(snapshot.isPurchaseStillProcessing)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
    }

    func testLateCancellationAfterATimeoutClearsTheError() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true
        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the purchase and its watchdog to start") {
            harness.client.heldPurchaseCount == 1 && harness.clock.sleeperCount == 1
        }
        harness.clock.fireSleepers()
        _ = await purchase.value

        harness.client.resolvePurchase(.userCancelled)
        await waitUntil("the late cancellation to be applied") { !harness.coordinator.snapshot().isPurchaseStillProcessing }

        let snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.phase, .idle)
        XCTAssertTrue(snapshot.canPurchase)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
    }

    /// The timeout and the store's answer land in the same instant. Whichever
    /// the main actor runs first, the purchase is applied exactly once and
    /// nothing is left waiting.
    func testAPurchaseAnsweredAsTheTimeoutFiresIsNeverLost() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true
        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the purchase and its watchdog to start") {
            harness.client.heldPurchaseCount == 1 && harness.clock.sleeperCount == 1
        }

        harness.clock.fireSleepers()
        harness.client.resolvePurchase(verified(1001))
        let result = await purchase.value

        XCTAssertTrue(result == .purchased || result == .failed(.timedOut), "\(result)")
        await waitUntil("the purchase to be finished") { harness.client.finishedTransactionIDs == [1001] }
        await waitUntil("the screen to show the purchase") { harness.coordinator.snapshot().phase == .purchaseCompleted }
        let snapshot = harness.coordinator.snapshot()
        XCTAssertFalse(snapshot.isPurchaseStillProcessing)
        XCTAssertFalse(snapshot.isBusy)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)
    }

    func testACancellationAsTheTimeoutFiresLeavesThePurchaseButtonUsable() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdPurchases = true
        let purchase = Task { await harness.coordinator.purchaseAllRegions() }
        await waitUntil("the purchase and its watchdog to start") {
            harness.client.heldPurchaseCount == 1 && harness.clock.sleeperCount == 1
        }

        harness.clock.fireSleepers()
        harness.client.resolvePurchase(.userCancelled)
        let result = await purchase.value

        XCTAssertTrue(result == .userCancelled || result == .failed(.timedOut), "\(result)")
        await waitUntil("the cancellation to be applied") {
            let snapshot = harness.coordinator.snapshot()
            return !snapshot.isPurchaseStillProcessing && snapshot.phase == .idle
        }
        let snapshot = harness.coordinator.snapshot()
        XCTAssertTrue(snapshot.canPurchase)
        XCTAssertEqual(snapshot.regions.map(\.origin), every(.locked))
    }

    func testRestoreTimeoutKeepsTheCacheAndALateAnswerStillApplies() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.holdSync = true

        let restore = Task { await harness.coordinator.restorePurchases() }
        await waitUntil("the sync and its watchdog to start") {
            harness.client.heldSyncCount == 1 && harness.clock.sleeperCount == 1
        }
        harness.clock.fireSleepers()
        let result = await restore.value

        XCTAssertEqual(result, .completed(.networkUnavailableKeptLocalCache))
        XCTAssertEqual(origins(harness.coordinator), every(.locked))
        XCTAssertFalse(harness.coordinator.snapshot().isBusy)

        harness.client.resolveSync(.synced([verified(1001)]))
        await waitUntil("the late restore to be finished") { harness.client.finishedTransactionIDs == [1001] }
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
    }

    // MARK: Lifecycle

    func testStartListensOnceAndStopStopsListening() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        await harness.coordinator.start()
        XCTAssertEqual(harness.client.updatesStreamCount, 1)

        harness.coordinator.stop()
        await settle()
        harness.client.deliverUpdate(verified(1001))
        await settle()
        XCTAssertEqual(origins(harness.coordinator), every(.locked))

        await harness.coordinator.start()
        XCTAssertEqual(harness.client.updatesStreamCount, 2)
        harness.client.deliverUpdate(verified(1001))
        await waitUntil("the update to be finished") { harness.client.finishedTransactionIDs == [1001] }
        XCTAssertEqual(origins(harness.coordinator), every(.purchasedBundle))
    }

    func testProductInfoIsLoadedForTheStoreScreen() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        XCTAssertEqual(harness.coordinator.snapshot().productAvailability, .notLoaded)

        let found = await harness.coordinator.loadProduct()
        XCTAssertEqual(harness.client.fetchProductCalls, [Self.productID])
        var snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.productAvailability, .available)
        XCTAssertEqual(snapshot.product?.displayPrice, "NT$150")
        XCTAssertEqual(found, harness.client.productResult)
        XCTAssertFalse(snapshot.auditTrail.contains { $0.kind == .familySharingConfigurationMismatch })

        // A failed reload keeps the price already shown.
        harness.client.productResult = .networkError
        _ = await harness.coordinator.loadProduct()
        snapshot = harness.coordinator.snapshot()
        XCTAssertEqual(snapshot.productAvailability, .available)
        XCTAssertEqual(snapshot.product?.displayPrice, "NT$150")

        harness.client.productResult = .notFound
        _ = await harness.coordinator.loadProduct()
        XCTAssertEqual(harness.coordinator.snapshot().productAvailability, .notFound)

        // The store's Family Sharing setting differs from the configuration.
        harness.client.productResult = .found(
            IAPStoreProductInfo(productID: Self.productID, displayName: "Unlock All Maps", displayPrice: "NT$150", isFamilyShareable: true)
        )
        _ = await harness.coordinator.loadProduct()
        XCTAssertTrue(auditKinds(harness.coordinator).contains(.familySharingConfigurationMismatch))
    }

    // MARK: Invariants

    func testSnapshotCarriesNoTransactionIdentifierOrStoreText() async throws {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified(987_654_321_012, original: 876_543_210_987)
        _ = await harness.coordinator.purchaseAllRegions()
        await harness.coordinator.handleTransactionUpdate(
            .unverified(productID: Self.productID, reason: "eyJhbGciOiJFUzI1NiJ9.c2lnbmVkUGF5bG9hZA.c2lnbmF0dXJl")
        )
        await harness.coordinator.handleTransactionUpdate(verified(987_654_321_012, original: 876_543_210_987, revoked: 9000))

        let snapshot = harness.coordinator.snapshot()
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        for secret in ["987654321012", "876543210987", "eyJhbGci", "c2lnbmVkUGF5bG9hZA", "c2lnbmF0dXJl"] {
            XCTAssertFalse(json.contains(secret), secret)
        }

        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 =._-()")
        for entry in snapshot.auditTrail {
            XCTAssertTrue(entry.detail.allSatisfy(allowed.contains), "\(entry.kind): \(entry.detail)")
        }
        XCTAssertTrue(snapshot.auditTrail.contains { $0.kind == .unverifiedRejected && $0.detail.hasSuffix("reason=other") })
        XCTAssertEqual(IAPVerificationFailureReason(storeReason: "invalidSignature"), .invalidSignature)
        XCTAssertEqual(IAPVerificationFailureReason(storeReason: "other"), .other)
        XCTAssertEqual(IAPVerificationFailureReason(storeReason: "anything else"), .other)
    }

    func testAnyOrderAndAnyRepetitionOfDeliveriesEndsInTheSameState() async {
        let active1 = verified(1001, at: 5000)
        let revoked1 = verified(1001, at: 5000, revoked: 6000)
        let active2 = verified(1002, at: 7000)
        let orders: [[IAPStoreTransactionEvent]] = [
            [active1, revoked1, active2],
            [active2, revoked1, active1],
            [revoked1, active1, active2, unverified],
            [active2, active1, unverified, revoked1, active1, revoked1],
            [revoked1, active2, active2, active1],
        ]
        var seen: [IAPCoordinatorSnapshot] = []
        for order in orders {
            let harness = makeHarness()
            await harness.coordinator.start()
            for event in order { await harness.coordinator.handleTransactionUpdate(event) }
            for event in order.reversed() { await harness.coordinator.handleTransactionUpdate(event) }
            seen.append(harness.coordinator.snapshot())
        }
        for snapshot in seen {
            XCTAssertEqual(snapshot.regions, seen[0].regions)
            XCTAssertEqual(snapshot.unlockOrigin, .purchased)
            XCTAssertEqual(snapshot.revokedRegions, seen[0].revokedRegions)
            XCTAssertEqual(snapshot.purchaseVerdict, .alreadyOwnedBlocked)
            XCTAssertEqual(snapshot.regions.map(\.origin), every(.purchasedBundle))
        }

        // The same purchase, delivered in either order with its refund, is refunded.
        for order in [[active1, revoked1], [revoked1, active1], [revoked1, active1, active1]] {
            let harness = makeHarness()
            await harness.coordinator.start()
            for event in order { await harness.coordinator.handleTransactionUpdate(event) }
            XCTAssertEqual(origins(harness.coordinator), every(.revokedExistingSavesOnly))
            XCTAssertEqual(harness.coordinator.snapshot().unlockOrigin, .locked)
        }
    }

    func testTwoCoordinatorsFedTheSameScriptAgreeExactly() async {
        var snapshots: [IAPCoordinatorSnapshot] = []
        for _ in 0..<2 {
            let harness = makeHarness()
            await harness.coordinator.start(localEvidence: AppStoreStarterInferenceInput(saveCandidates: [save("hongKong")]))
            harness.client.purchaseResult = .pending
            _ = await harness.coordinator.purchaseAllRegions()
            await harness.coordinator.handleTransactionUpdate(verified(2001))
            harness.client.syncResult = .synced([verified(2001, revoked: 9000)])
            _ = await harness.coordinator.restorePurchases()
            snapshots.append(harness.coordinator.snapshot())
        }
        XCTAssertEqual(snapshots[0], snapshots[1])
        XCTAssertEqual(snapshots[0].regions.map(\.origin), [.revokedExistingSavesOnly, .freeStarter, .revokedExistingSavesOnly, .revokedExistingSavesOnly])
    }

    func testExistingSavesStayOpenThroughEveryState() async {
        let harness = makeHarness(configuration(familySharing: true))
        let coordinator = harness.coordinator
        assertExistingSavesStayOpen(coordinator)

        await coordinator.start()
        assertExistingSavesStayOpen(coordinator)

        harness.client.purchaseResult = .pending
        _ = await coordinator.purchaseAllRegions()
        assertExistingSavesStayOpen(coordinator)

        await coordinator.handleTransactionUpdate(unverified)
        assertExistingSavesStayOpen(coordinator)

        await coordinator.handleTransactionUpdate(verified(1001))
        assertExistingSavesStayOpen(coordinator)

        await coordinator.handleTransactionUpdate(verified(1001, revoked: 9000))
        assertExistingSavesStayOpen(coordinator)

        await coordinator.handleTransactionUpdate(verified(3001, at: 9100, ownership: .familyShared))
        await coordinator.handleTransactionUpdate(verified(3001, at: 9100, revoked: 9200, ownership: .familyShared))
        assertExistingSavesStayOpen(coordinator)

        harness.client.syncResult = .synced([])
        _ = await coordinator.restorePurchases()
        assertExistingSavesStayOpen(coordinator)

        harness.client.syncResult = .networkError
        harness.client.entitlementsResult = .storeUnavailable
        _ = await coordinator.restorePurchases()
        _ = await coordinator.refreshEntitlements()
        assertExistingSavesStayOpen(coordinator)
        XCTAssertEqual(coordinator.snapshot().newGameRegions, [])
        XCTAssertEqual(AppStoreIAPEntitlementRegistry.saveFilesDeletedByEngine, 0)
    }

    func testAuditTrailIsBoundedAndNumberedInOrder() async {
        let harness = makeHarness()
        await harness.coordinator.start()
        harness.client.purchaseResult = verified()
        _ = await harness.coordinator.purchaseAllRegions()
        for _ in 0..<100 { _ = await harness.coordinator.purchaseAllRegions() }

        let trail = harness.coordinator.snapshot().auditTrail
        XCTAssertEqual(trail.count, AppStoreIAPCoordinator.auditTrailCapacity)
        XCTAssertEqual(trail.last?.kind, .purchaseBlocked)
        for (earlier, later) in zip(trail, trail.dropFirst()) {
            XCTAssertEqual(later.sequence, earlier.sequence + 1)
        }
        XCTAssertEqual(harness.client.purchaseCalls.count, 1)
    }

    func testSnapshotCodableRoundTrip() async throws {
        let harness = makeHarness(configuration(firstLockedBuild: 176))
        harness.client.appTransactionResult = .verified(originalAppVersion: "200", environment: .sandbox)
        await harness.coordinator.start(localEvidence: AppStoreStarterInferenceInput(saveCandidates: [save("taiwan")]))
        _ = await harness.coordinator.loadProduct()
        harness.client.syncResult = .synced([verified(1001)])
        _ = await harness.coordinator.restorePurchases()

        let snapshot = harness.coordinator.snapshot()
        let decoded = try JSONDecoder().decode(IAPCoordinatorSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.phase, .restoreCompleted(.restoredCount(1)))
    }

    func testStoreEnvironmentFeedsTheDeepLinkSandboxGuard() async {
        XCTAssertEqual(AppStoreTransactionEnvironment.production.deepLinkSandboxStoreEnvironment, .production)
        XCTAssertEqual(AppStoreTransactionEnvironment.sandbox.deepLinkSandboxStoreEnvironment, .sandbox)
        XCTAssertEqual(AppStoreTransactionEnvironment.xcode.deepLinkSandboxStoreEnvironment, .xcode)

        let harness = makeHarness()
        harness.client.appTransactionResult = .verified(originalAppVersion: "1.0", environment: .sandbox)
        await harness.coordinator.start()

        guard let environment = harness.coordinator.snapshot().storeEnvironment else {
            return XCTFail("the app transaction's environment is kept")
        }
        let signals = DeepLinkSandboxLaunchSignals(
            buildChannel: .appStoreRelease,
            storeEnvironment: environment.deepLinkSandboxStoreEnvironment,
            reviewDemoRequested: false
        )
        XCTAssertEqual(AppStoreDeepLinkSandboxGuardEngine.resolveEnvironment(signals), .storeKitSandbox)
        XCTAssertEqual(
            AppStoreDeepLinkSandboxGuardRegistry.allowedPackIDs,
            [IAPProduct.bundle.key],
            "the one product the coordinator sells is the one a deep link may open"
        )
    }

    /// Decision 1801 (PATCH-7 / R-06): guards that `IAPStoreModel` tracks
    /// `isSheetVisible` and suppresses stale `notice` writes when `buy()` or
    /// sheet-initiated `restore()` finishes after `MapUnlockSheet` has closed,
    /// while `MapUnlockSheet` updates visibility on appear/disappear.
    func testMapUnlockSheetVisibilityPreventsStaleNoticesAfterDismissal() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let modelSource = try String(
            contentsOf: repoRoot.appendingPathComponent("RailwayGameApp/App/IAPStoreModel.swift"),
            encoding: .utf8
        )
        let sheetSource = try String(
            contentsOf: repoRoot.appendingPathComponent("RailwayGameApp/Views/MapUnlockSheet.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(modelSource.contains("private(set) var isSheetVisible = false"))
        XCTAssertTrue(modelSource.contains("func sheetDidAppear()"))
        XCTAssertTrue(modelSource.contains("func sheetDidDisappear()"))
        XCTAssertTrue(modelSource.contains("guard isSheetVisible, sheetSession == session else { return }"))
        XCTAssertTrue(sheetSource.contains("store.sheetDidAppear()"))
        XCTAssertTrue(sheetSource.contains("store.sheetDidDisappear()"))
        XCTAssertTrue(sheetSource.contains("store.restore(requiresSheetVisible: true)"))
    }
}
