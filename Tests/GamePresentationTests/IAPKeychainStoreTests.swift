import Foundation
@testable import GamePresentation
import XCTest
#if canImport(Security)
import Security
#endif

// Decision 1825: how the two items are protected and an earlier build's
// brought over (R-08), and the coordinator with its Keychain calls off the
// main thread (R-07). The Keychain is a stand-in that answers as the
// system's does.

// MARK: - Test doubles

/// The system's Keychain as a table, with statuses the test decides.
private final class FakeKeychainItems: IAPKeychainItemsProtocol, @unchecked Sendable {
    struct Entry: Equatable {
        var data: Data
        var accessibility: IAPKeychainAccessibility?
    }

    private let lock = NSLock()
    private var entries: [IAPKeychainItemID: Entry] = [:]
    private var calls: [String] = []
    private var refusals: [String: Int32] = [:]
    private var syncingIsRefused = false

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// `call` is "copy", "update", "protect" (an update with no data) or "add".
    private func answer(_ call: String, _ item: IAPKeychainItemID, _ body: () -> Int32) -> Int32 {
        calls.append(call)
        if item.synchronizable, syncingIsRefused { return IAPKeychainStatus.missingEntitlement }
        return refusals[call] ?? body()
    }

    func copy(_ item: IAPKeychainItemID) -> IAPKeychainCopyResult {
        locked {
            let status = answer("copy", item) { entries[item] == nil ? IAPKeychainStatus.itemNotFound : IAPKeychainStatus.success }
            guard status == IAPKeychainStatus.success, let entry = entries[item] else { return .failed(status: status) }
            return .found(entry.data, accessibility: entry.accessibility)
        }
    }

    func update(_ item: IAPKeychainItemID, data: Data?, accessibility: IAPKeychainAccessibility) -> Int32 {
        locked {
            answer(data == nil ? "protect" : "update", item) {
                guard var entry = entries[item] else { return IAPKeychainStatus.itemNotFound }
                if let data { entry.data = data }
                entry.accessibility = accessibility
                entries[item] = entry
                return IAPKeychainStatus.success
            }
        }
    }

    func add(_ item: IAPKeychainItemID, data: Data, accessibility: IAPKeychainAccessibility) -> Int32 {
        locked {
            answer("add", item) {
                guard entries[item] == nil else { return IAPKeychainStatus.duplicateItem }
                entries[item] = Entry(data: data, accessibility: accessibility)
                return IAPKeychainStatus.success
            }
        }
    }

    func seed(_ item: IAPKeychainItemID, _ data: Data, _ accessibility: IAPKeychainAccessibility?) {
        locked { entries[item] = Entry(data: data, accessibility: accessibility) }
    }

    func refuse(_ call: String, with status: Int32?) { locked { refusals[call] = status } }
    func refuseSyncing() { locked { syncingIsRefused = true } }
    func entry(_ item: IAPKeychainItemID) -> Entry? { locked { entries[item] } }
    var count: Int { locked { entries.count } }

    /// The calls since this was last asked.
    func takeCalls() -> [String] {
        locked {
            defer { calls = [] }
            return calls
        }
    }
}

/// A Keychain that notes which thread asks and in what order, can fail, and
/// can keep its callers waiting.
private final class WatchedKeychain: IAPKeychainStoreProtocol, @unchecked Sendable {
    struct Failure: Error {}

    private let lock = NSLock()
    private var storage: [String: Data] = [:]
    private var log: [String] = []
    private var callsOnTheMainThread = 0
    private var readsFail = false
    private var writesFail = false
    private var gate: DispatchSemaphore?

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func enter(_ call: String) {
        let gate = locked { () -> DispatchSemaphore? in
            log.append(call)
            if Thread.isMainThread { callsOnTheMainThread += 1 }
            return self.gate
        }
        if let gate {
            gate.wait()
            gate.signal()
        }
    }

    func readData(forKey key: String) throws -> Data? {
        enter("read \(key)")
        return try locked {
            if readsFail { throw Failure() }
            return storage[key]
        }
    }

    func writeData(_ data: Data, forKey key: String) throws {
        enter("write \(key)")
        try locked {
            if writesFail { throw Failure() }
            storage[key] = data
        }
    }

    /// Every call waits from here until the gate is opened.
    func close() { locked { gate = DispatchSemaphore(value: 0) } }
    func open() { locked { gate }?.signal() }

    func note(_ line: String) { locked { log.append(line) } }
    func seed(_ data: Data?, forKey key: String) { locked { storage[key] = data } }
    func data(forKey key: String) -> Data? { locked { storage[key] } }
    var calls: [String] { locked { log } }
    var mainThreadCalls: Int { locked { callsOnTheMainThread } }
    var failReads: Bool {
        get { locked { readsFail } }
        set { locked { readsFail = newValue } }
    }
    var failWrites: Bool {
        get { locked { writesFail } }
        set { locked { writesFail = newValue } }
    }
}

/// A store that notes in the Keychain's log when a transaction is finished.
@MainActor
private final class NotingStoreClient: IAPStoreClientProtocol {
    let keychain: WatchedKeychain
    var purchaseResult: IAPStoreTransactionEvent = .storeUnavailable
    var entitlementsResult: IAPStoreEntitlementsResult = .networkError
    var syncResult: IAPStoreSyncResult = .networkError

    init(keychain: WatchedKeychain) { self.keychain = keychain }

    func fetchProduct(productID: String) async -> IAPStoreProductFetchResult { .notFound }
    func purchase(productID: String) async -> IAPStoreTransactionEvent { purchaseResult }
    func syncAndRestore() async -> IAPStoreSyncResult { syncResult }
    func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult { entitlementsResult }
    func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult { .unavailable }
    nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> { AsyncStream { _ in } }
    func finish(transactionID: UInt64) async { keychain.note("finish \(transactionID)") }
}

// MARK: - The items

final class IAPKeychainStoreTests: XCTestCase {
    private static let freeMap = AppStoreIAPCoordinator.freeMapKeychainKey
    private static let state = AppStoreIAPCoordinator.stateKeychainKey
    private let ledgerItem = IAPKeychainItemID(service: "test.iap", account: state, synchronizable: false)
    private let freeMapItem = IAPKeychainItemID(service: "test.iap", account: freeMap, synchronizable: true)

    private func store(_ items: FakeKeychainItems, fallsBack: Bool = false) -> IAPKeychainStore {
        IAPKeychainStore(service: "test.iap", synchronizableKeys: [Self.freeMap], items: items, fallsBackToLocalItems: fallsBack)
    }

    func testTheLedgerStaysOnThisDeviceAndTheFreePickSyncs() throws {
        let items = FakeKeychainItems(), store = store(items)
        XCTAssertNil(try store.readData(forKey: Self.state))
        XCTAssertNil(try store.readData(forKey: Self.freeMap))
        try store.writeData(Data("ledger".utf8), forKey: Self.state)
        try store.writeData(Data("kansai".utf8), forKey: Self.freeMap)

        XCTAssertEqual(items.entry(ledgerItem), .init(data: Data("ledger".utf8), accessibility: .afterFirstUnlockThisDeviceOnly))
        XCTAssertEqual(items.entry(freeMapItem), .init(data: Data("kansai".utf8), accessibility: .afterFirstUnlock))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(try store.readData(forKey: Self.state), Data("ledger".utf8))
        XCTAssertEqual(try store.readData(forKey: Self.freeMap), Data("kansai".utf8))
    }

    func testAnEarlierBuildsLedgerIsReadAndKeptToThisDeviceInPlace() throws {
        for earlier in [IAPKeychainAccessibility.afterFirstUnlock, nil] {
            let items = FakeKeychainItems(), saved = Data("bought before the update".utf8)
            items.seed(ledgerItem, saved, earlier)

            XCTAssertEqual(try store(items).readData(forKey: Self.state), saved)
            XCTAssertEqual(items.takeCalls(), ["copy", "protect"], "changed in place, never removed or added again")
            XCTAssertEqual(items.entry(ledgerItem), .init(data: saved, accessibility: .afterFirstUnlockThisDeviceOnly))

            // Once is enough.
            XCTAssertEqual(try store(items).readData(forKey: Self.state), saved)
            XCTAssertEqual(items.takeCalls(), ["copy"])
        }
    }

    func testALedgerThatCannotBeChangedYetIsStillReadAndTriedAgain() throws {
        let items = FakeKeychainItems(), store = store(items), saved = Data("bought".utf8)
        items.seed(ledgerItem, saved, .afterFirstUnlock)
        items.refuse("protect", with: -25308) // errSecInteractionNotAllowed
        for _ in 0..<2 {
            XCTAssertEqual(try store.readData(forKey: Self.state), saved)
            XCTAssertEqual(items.takeCalls(), ["copy", "protect"])
            XCTAssertEqual(items.entry(ledgerItem), .init(data: saved, accessibility: .afterFirstUnlock))
        }
        // The next write changes it too.
        try store.writeData(Data("newer".utf8), forKey: Self.state)
        XCTAssertEqual(items.takeCalls(), ["update"])
        XCTAssertEqual(items.entry(ledgerItem), .init(data: Data("newer".utf8), accessibility: .afterFirstUnlockThisDeviceOnly))
    }

    func testTheSyncedFreePickIsNeverKeptToThisDevice() throws {
        let items = FakeKeychainItems(), store = store(items)
        items.seed(freeMapItem, Data("hongKong".utf8), .afterFirstUnlock)
        XCTAssertEqual(try store.readData(forKey: Self.freeMap), Data("hongKong".utf8))
        XCTAssertEqual(items.takeCalls(), ["copy"])
        try store.writeData(Data("taiwan".utf8), forKey: Self.freeMap)
        XCTAssertEqual(items.entry(freeMapItem)?.accessibility, .afterFirstUnlock)
    }

    func testAnythingButNotFoundThrows() {
        let items = FakeKeychainItems(), store = store(items)
        items.refuse("copy", with: -25308)
        XCTAssertThrowsError(try store.readData(forKey: Self.state)) {
            XCTAssertEqual($0 as? IAPKeychainStore.KeychainError, .unhandledStatus(-25308))
        }
        XCTAssertEqual(items.takeCalls(), ["copy"], "nothing is written over what was not seen")
        items.refuse("update", with: -25308)
        XCTAssertThrowsError(try store.writeData(Data([1]), forKey: Self.state))
        items.refuse("update", with: nil)
        items.refuse("add", with: -34018)
        XCTAssertThrowsError(try store.writeData(Data([1]), forKey: Self.state))
        XCTAssertEqual(items.count, 0)
    }

    func testAKeychainThatWillNotSyncIsUsedLocallyOnlyWhereAllowed() throws {
        let items = FakeKeychainItems()
        items.refuseSyncing()
        XCTAssertThrowsError(try store(items).readData(forKey: Self.freeMap))
        XCTAssertThrowsError(try store(items).writeData(Data("taiwan".utf8), forKey: Self.freeMap))

        let simulator = store(items, fallsBack: true)
        XCTAssertNil(try simulator.readData(forKey: Self.freeMap))
        try simulator.writeData(Data("taiwan".utf8), forKey: Self.freeMap)
        XCTAssertEqual(try simulator.readData(forKey: Self.freeMap), Data("taiwan".utf8))
        XCTAssertEqual(items.count, 1)
    }

    #if canImport(Security)
    func testTheStatusesAreTheSystems() {
        XCTAssertEqual(IAPKeychainStatus.success, errSecSuccess)
        XCTAssertEqual(IAPKeychainStatus.duplicateItem, errSecDuplicateItem)
        XCTAssertEqual(IAPKeychainStatus.itemNotFound, errSecItemNotFound)
        XCTAssertEqual(IAPKeychainStatus.missingEntitlement, errSecMissingEntitlement)
    }
    #endif

    /// The app once had a store of its own by this name; one there again would
    /// be taken before this one, and its rules with it.
    func testTheAppUsesThisStoreAndHasNoneOfItsOwn() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp")
        let start = try String(contentsOf: app.appendingPathComponent("App/RailwayGameApp.swift"), encoding: .utf8)
        XCTAssertTrue(start.contains("IAPKeychainStore(synchronizableKeys: [AppStoreIAPCoordinator.freeMapKeychainKey])"))
        XCTAssertFalse(start.contains("keychainIOMode"), "the app takes the platform's own mode")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(source.contains("SecItem"), file.lastPathComponent)
            XCTAssertFalse(source.contains("struct IAPKeychainStore"), file.lastPathComponent)
        }
    }
}

// MARK: - Off the main thread

@MainActor
final class IAPKeychainBackgroundTests: XCTestCase {
    private static let freeMap = AppStoreIAPCoordinator.freeMapKeychainKey
    private static let state = AppStoreIAPCoordinator.stateKeychainKey

    private func make(_ keychain: WatchedKeychain) -> (coordinator: AppStoreIAPCoordinator, client: NotingStoreClient) {
        let client = NotingStoreClient(keychain: keychain)
        let coordinator = AppStoreIAPCoordinator(
            configuration: AppStoreIAPCoordinatorTests.paywalled, client: client, keychain: keychain,
            clock: ManualIAPClock(now: AppStoreIAPCoordinatorTests.startTime), keychainIOMode: .background
        )
        return (coordinator, client)
    }

    private func bought(_ id: UInt64 = 1001, revoked: Int64? = nil) -> IAPStoreTransactionEvent {
        .verified(IAPVerifiedTransaction(productID: AppStoreIAPCoordinatorTests.productID, transactionID: id, originalID: id,
                                         purchaseDate: 5000, revocationDate: revoked))
    }

    private func origins(_ coordinator: AppStoreIAPCoordinator) -> Set<IAPRegionAccessOrigin> {
        Set(coordinator.snapshot().regions.map(\.origin))
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<5000 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTFail("timed out waiting for \(what)")
    }

    func testTheModesOfThePlatforms() {
        #if os(iOS)
        XCTAssertEqual(IAPKeychainIOMode.platformDefault, .background)
        #else
        XCTAssertEqual(IAPKeychainIOMode.platformDefault, .inline)
        #endif
    }

    func testCallsAreMadeOneAtATimeInOrderOffTheMainThread() async {
        let keychain = WatchedKeychain(), io = IAPKeychainIO(store: keychain, mode: .background)
        for number in 0..<50 {
            let wrote = await io.write(Data([UInt8(number)]), "k\(number % 5)")
            XCTAssertTrue(wrote)
        }
        let read = await io.read("k4")
        XCTAssertEqual(read, .read(Data([49])))
        XCTAssertEqual(keychain.calls, (0..<50).map { "write k\($0 % 5)" } + ["read k4"])
        XCTAssertEqual(keychain.mainThreadCalls, 0)

        // From many tasks at once, each call is whole.
        await withTaskGroup(of: Bool.self) { group in
            for number in 0..<100 { group.addTask { await io.write(Data(repeating: UInt8(number), count: 64), "shared") } }
            for await wrote in group { XCTAssertTrue(wrote) }
        }
        guard case .read(let data?) = io.readNow("shared") else { return XCTFail("nothing was written") }
        XCTAssertEqual(Set(data).count, 1)

        keychain.failReads = true
        keychain.failWrites = true
        let failed = await io.read("k4"), refused = await io.write(Data(), "k4")
        XCTAssertEqual(failed, .failed)
        XCTAssertFalse(refused)
    }

    func testAPurchaseIsWrittenBeforeItIsFinishedAndNeverFromTheMainThread() async {
        let keychain = WatchedKeychain()
        let (coordinator, client) = make(keychain)
        await coordinator.start()
        client.purchaseResult = bought()
        let result = await coordinator.purchaseAllRegions()

        XCTAssertEqual(result, .purchased)
        XCTAssertEqual(origins(coordinator), [.purchasedBundle])
        XCTAssertEqual(coordinator.snapshot().storageHealth, .healthy)
        XCTAssertEqual(keychain.calls.suffix(2), ["write \(Self.state)", "finish 1001"])
        XCTAssertEqual(keychain.mainThreadCalls, 0)

        // A refund in the background, and the next launch without a network.
        await coordinator.handleTransactionUpdate(bought(revoked: 9000))
        XCTAssertEqual(keychain.calls.suffix(2), ["write \(Self.state)", "finish 1001"])
        let (relaunched, _) = make(keychain)
        await relaunched.start()
        XCTAssertEqual(origins(relaunched), [.revokedExistingSavesOnly])
        XCTAssertTrue(relaunched.snapshot().regions.allSatisfy(\.canOpenExistingSave))
        XCTAssertEqual(keychain.mainThreadCalls, 0)
    }

    func testBothModesEndInTheSameStoredState() async {
        var stored: [[Data?]] = []
        for mode in [IAPKeychainIOMode.inline, .background] {
            let keychain = WatchedKeychain(), client = NotingStoreClient(keychain: keychain)
            let coordinator = AppStoreIAPCoordinator(
                configuration: AppStoreIAPCoordinatorTests.paywalled, client: client, keychain: keychain,
                clock: ManualIAPClock(now: AppStoreIAPCoordinatorTests.startTime), keychainIOMode: mode
            )
            await coordinator.start(localEvidence: AppStoreStarterInferenceInput(launcherPreferencesFreeMapID: "kansai"))
            client.purchaseResult = bought()
            _ = await coordinator.purchaseAllRegions()
            await coordinator.handleTransactionUpdate(bought(revoked: 9000))
            coordinator.acknowledgeEntitlementLossNotice()
            client.syncResult = .synced([bought(1002)])
            _ = await coordinator.restorePurchases()
            stored.append([keychain.data(forKey: Self.freeMap), keychain.data(forKey: Self.state)])
        }
        XCTAssertNotNil(stored[0][0])
        XCTAssertNotNil(stored[0][1])
        XCTAssertEqual(stored[0], stored[1])
    }

    func testASlowKeychainDoesNotHoldTheMainThread() async {
        let keychain = WatchedKeychain()
        keychain.seed(Data("kansai".utf8), forKey: Self.freeMap)
        keychain.close()
        let (coordinator, _) = make(keychain)
        let start = Task { @MainActor in await coordinator.start() }
        await waitUntil("the first read") { !keychain.calls.isEmpty }

        // The read is still waiting, and the main actor is here to ask.
        XCTAssertEqual(keychain.calls, ["read \(Self.freeMap)"])
        XCTAssertNil(coordinator.snapshot().starterRegion)
        XCTAssertTrue(coordinator.snapshot().regions.allSatisfy(\.canOpenExistingSave))

        keychain.open()
        await start.value
        XCTAssertEqual(coordinator.snapshot().starterRegion, .kansai)
        XCTAssertEqual(keychain.mainThreadCalls, 0)
    }

    /// A free pick tapped before the launch's read is back must not spend a
    /// pick already spent.
    func testAFreePickBeforeTheLaunchReadIsBackReadsFirst() async {
        let keychain = WatchedKeychain()
        keychain.seed(Data("kansai".utf8), forKey: Self.freeMap)
        keychain.close()
        let (coordinator, _) = make(keychain)
        let start = Task { @MainActor in await coordinator.start() }
        await waitUntil("the first read") { !keychain.calls.isEmpty }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { keychain.open() }

        XCTAssertEqual(coordinator.claimStarterRegion(.taiwan), .blocked(.starterAlreadyLockedBlocked))
        await start.value
        XCTAssertEqual(coordinator.snapshot().starterRegion, .kansai)
        XCTAssertEqual(keychain.data(forKey: Self.freeMap), Data("kansai".utf8))
        XCTAssertEqual(coordinator.snapshot().auditTrail.filter { $0.kind == .coordinatorStarted }.count, 1, "loaded once")
    }

    func testAFreePickIsWrittenOffTheMainThread() async {
        let keychain = WatchedKeychain()
        let (coordinator, _) = make(keychain)
        await coordinator.start()
        XCTAssertEqual(coordinator.claimStarterRegion(.hongKong), .claimed(region: .hongKong, mapIDForLocalPreferences: "hongKong"))
        XCTAssertEqual(coordinator.snapshot().starterRegion, .hongKong)
        await waitUntil("the write") { keychain.data(forKey: Self.freeMap) == Data("hongKong".utf8) }
        XCTAssertEqual(keychain.mainThreadCalls, 0)
    }

    func testAFailedWriteKeepsThePurchaseAndIsTriedAgain() async {
        let keychain = WatchedKeychain()
        keychain.failWrites = true
        let (coordinator, client) = make(keychain)
        await coordinator.start()
        client.purchaseResult = bought()
        let result = await coordinator.purchaseAllRegions()
        XCTAssertEqual(result, .purchased)
        XCTAssertEqual(origins(coordinator), [.purchasedBundle])
        XCTAssertEqual(coordinator.snapshot().storageHealth, .writeFailed)
        XCTAssertNil(keychain.data(forKey: Self.state))

        keychain.failWrites = false
        _ = await coordinator.refreshEntitlements()
        XCTAssertEqual(coordinator.snapshot().storageHealth, .healthy)
        let (relaunched, _) = make(keychain)
        await relaunched.start()
        XCTAssertEqual(origins(relaunched), [.purchasedBundle])
        XCTAssertEqual(keychain.mainThreadCalls, 0)
    }

    func testWhatCouldNotBeReadIsNeverWrittenOverAndIsReadAgainInTheBackground() async {
        let keychain = WatchedKeychain()
        let (first, client) = make(keychain)
        await first.start()
        client.purchaseResult = bought()
        _ = await first.purchaseAllRegions()
        let saved = keychain.data(forKey: Self.state)
        XCTAssertNotNil(saved)

        keychain.failReads = true
        let (relaunched, _) = make(keychain)
        await relaunched.start()
        XCTAssertEqual(relaunched.snapshot().storageHealth, .readFailed)
        XCTAssertEqual(keychain.data(forKey: Self.state), saved)
        XCTAssertEqual(keychain.mainThreadCalls, 0)

        keychain.failReads = false
        _ = await relaunched.refreshEntitlements()
        XCTAssertEqual(relaunched.snapshot().storageHealth, .healthy)
        XCTAssertEqual(origins(relaunched), [.purchasedBundle])
        XCTAssertEqual(keychain.mainThreadCalls, 0)

        // A newer build's ledger stays as it is (decision 1801).
        let newer = Data(#"{"schemaVersion":999}"#.utf8)
        keychain.seed(newer, forKey: Self.state)
        let (older, olderClient) = make(keychain)
        olderClient.entitlementsResult = .entitlements([bought()])
        await older.start()
        XCTAssertEqual(origins(older), [.purchasedBundle])
        XCTAssertEqual(older.snapshot().storageHealth, .readFailed)
        XCTAssertEqual(keychain.data(forKey: Self.state), newer)
    }

    func testDeliveriesAtOnceAllEndInTheKeychain() async {
        let keychain = WatchedKeychain()
        let (coordinator, _) = make(keychain)
        await coordinator.start()
        await withTaskGroup(of: Void.self) { group in
            for id in 1...20 {
                let event = bought(UInt64(id), revoked: id.isMultiple(of: 2) ? 9000 : nil)
                group.addTask { await coordinator.handleTransactionUpdate(event) }
            }
        }
        let calls = keychain.calls
        XCTAssertEqual(calls.filter { $0.hasPrefix("finish") }.count, 20)
        let (relaunched, client) = make(keychain)
        client.entitlementsResult = .networkError
        await relaunched.start()
        XCTAssertEqual(origins(relaunched), [.purchasedBundle])
        for id in stride(from: 1, through: 19, by: 2) { await relaunched.handleTransactionUpdate(bought(UInt64(id), revoked: 9001)) }
        XCTAssertEqual(origins(relaunched), [.revokedExistingSavesOnly], "every one of the ten was kept")
        XCTAssertEqual(keychain.mainThreadCalls, 0)
    }
}
