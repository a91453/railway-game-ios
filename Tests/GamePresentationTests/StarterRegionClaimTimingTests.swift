import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2552: the free starter region is taken as a game begins on it,
/// never while its map is still being built: a loading stopped, or a game
/// that could not begin, leaves the player's pick as it was.
@MainActor
final class StarterRegionClaimTimingTests: XCTestCase {
    @MainActor
    private final class StubStoreClient: IAPStoreClientProtocol {
        func fetchProduct(productID: String) async -> IAPStoreProductFetchResult { .notFound }
        func purchase(productID: String) async -> IAPStoreTransactionEvent { .userCancelled }
        func syncAndRestore() async -> IAPStoreSyncResult { .synced([]) }
        func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult { .entitlements([]) }
        func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult { .unavailable }
        nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> { AsyncStream { $0.finish() } }
        func finish(transactionID: UInt64) async {}
    }

    private final class StubKeychain: IAPKeychainStoreProtocol, @unchecked Sendable {
        struct ReadFailure: Error {}
        private let lock = NSLock()
        private var store: [String: Data] = [:]
        private var reading = true

        var failsToRead: Bool {
            get { lock.withLock { !reading } }
            set { lock.withLock { reading = !newValue } }
        }
        var contents: [String: Data] { lock.withLock { store } }

        func readData(forKey key: String) throws -> Data? {
            try lock.withLock {
                guard reading else { throw ReadFailure() }
                return store[key]
            }
        }

        func writeData(_ data: Data, forKey key: String) throws {
            lock.withLock { store[key] = data }
        }
    }

    @MainActor
    private final class StubClock: IAPCoordinatorClockProtocol {
        func nowUnixSeconds() -> Int64 { 1_700_000_000 }
        func sleep(seconds: Int64) async throws { try await Task.sleep(for: .seconds(seconds)) }
    }

    nonisolated private static let data = RealWorldData.load(
        overseas: [.hongKong, .rovaniemi], pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file
    )
    private let taipei = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!
    private let freeMapKey = AppStoreIAPCoordinator.freeMapKeychainKey

    private struct Game {
        let launcher: GameLauncher
        let coordinator: AppStoreIAPCoordinator
        let keychain: StubKeychain
        let directory: URL
    }

    /// A player who has picked no region, the paywall on unless `paywall` is off.
    private func newPlayer(paywall: Bool = true, keychain: StubKeychain = StubKeychain()) async -> Game {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StarterRegionClaimTimingTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let coordinator = AppStoreIAPCoordinator(
            configuration: IAPStoreConfiguration(
                allRegionsProductID: "unlock_all_maps", familySharingEnabled: false, firstLockedBuild: nil, isPaywallEnabled: paywall
            ),
            client: StubStoreClient(), keychain: keychain, clock: StubClock()
        )
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData { Self.data }.value
        launcher.mapUnlock = coordinator
        await coordinator.start(localEvidence: launcher.starterEvidence())
        return Game(launcher: launcher, coordinator: coordinator, keychain: keychain, directory: directory)
    }

    /// Nothing is taken: not in the coordinator, the preferences or the
    /// Keychain, and each region can still be the free one.
    private func assertNothingTaken(_ game: Game, _ when: String, line: UInt = #line) {
        let snapshot = game.coordinator.snapshot()
        XCTAssertNil(snapshot.starterRegion, when, line: line)
        XCTAssertEqual(Set(snapshot.claimableStarterRegions), Set(IAPRegion.allCases), when, line: line)
        XCTAssertNil(game.launcher.preferences.freeMap, when, line: line)
        XCTAssertNil(game.keychain.contents[freeMapKey], when, line: line)
        for (id, region) in [("taiwan", IAPRegion.taiwan), ("hongKong", .hongKong), ("kansai", .kansai), ("fukuoka", .kyushuYamaguchi)] {
            XCTAssertEqual(game.launcher.newGameAccess(forMapID: id), .needsFreePick(region), "\(when): \(id)", line: line)
        }
    }

    private func assertTaken(_ region: IAPRegion, _ id: String, _ game: Game, line: UInt = #line) {
        XCTAssertEqual(game.coordinator.snapshot().starterRegion, region, line: line)
        XCTAssertEqual(game.launcher.preferences.freeMap, id, line: line)
        XCTAssertEqual(game.keychain.contents[freeMapKey], Data(id.utf8), line: line)
    }

    /// A last game's autosave that cannot be kept (its folder cannot be
    /// written), so no new game can begin; `false` puts the folder back.
    private func blockSaves(_ blocked: Bool, in game: Game) throws {
        try FileManager.default.setAttributes([.posixPermissions: blocked ? 0o500 : 0o700], ofItemAtPath: game.directory.path)
    }

    // MARK: - Taiwan, built with the loading screen

    func testCancellingRealWorldLoadDoesNotConsumeStarterRegion() async throws {
        let game = await newPlayer()
        let task = try XCTUnwrap(game.launcher.openRealWorldGame(at: taipei))
        XCTAssertNotNil(game.launcher.realWorldLoading)
        assertNothingTaken(game, "while it is built")
        game.launcher.cancelLoading()
        await task.value
        XCTAssertNil(game.launcher.session)
        XCTAssertNil(game.launcher.pendingUnlock)
        assertNothingTaken(game, "cancelled")

        // Another region can be the free one.
        XCTAssertTrue(game.launcher.startOverseasMap(.hongKong), game.launcher.message?.text ?? "")
        assertTaken(.hongKong, "hongKong", game)
        XCTAssertEqual(game.launcher.newGameAccess(forMapID: "taiwan"), .locked(.taiwan))
    }

    func testAFinishedLoadTakesTheStarterRegionAndLocksTheRest() async throws {
        let game = await newPlayer()
        await game.launcher.openRealWorldGame(at: taipei)?.value
        XCTAssertNotNil(game.launcher.session)
        assertTaken(.taiwan, "taiwan", game)

        // No second region is free; the one picked still opens.
        game.launcher.returnToStart()
        XCTAssertFalse(game.launcher.startOverseasMap(.hongKong))
        XCTAssertNil(game.launcher.session)
        XCTAssertEqual(game.launcher.pendingUnlock, .hongKong)
        game.launcher.pendingUnlock = nil
        game.launcher.startWholeTaiwan()
        XCTAssertNotNil(game.launcher.session)
        assertTaken(.taiwan, "taiwan", game)
    }

    /// A game started while the map is built stays, and the map not opened
    /// takes nothing.
    func testALoadOvertakenByAnotherGameTakesNothing() async throws {
        let game = await newPlayer()
        let task = try XCTUnwrap(game.launcher.openRealWorldGame(at: taipei))
        game.launcher.startNewGame()
        await task.value
        XCTAssertNil(game.launcher.session?.world.geoAnchor)
        assertNothingTaken(game, "overtaken")
    }

    /// The pick went elsewhere while the map was built: no game begins, the
    /// player is told, and no sheet is left waiting to be shown.
    func testARegionClosedWhileItIsBuiltDoesNotOpen() async throws {
        let game = await newPlayer()
        let task = try XCTUnwrap(game.launcher.openRealWorldGame(at: taipei))
        XCTAssertEqual(game.coordinator.claimStarterRegion(.kansai), .claimed(region: .kansai, mapIDForLocalPreferences: "kansai"))
        await task.value
        XCTAssertNil(game.launcher.session)
        XCTAssertNil(game.launcher.realWorldLoading)
        XCTAssertNil(game.launcher.pendingUnlock)
        XCTAssertEqual(game.launcher.message?.kind, .failure)
        XCTAssertEqual(game.launcher.message?.text, MapUnlockCopy.settingsStatusLocked(starterRegion: .kansai, in: .traditionalChinese))
        XCTAssertEqual(game.coordinator.snapshot().starterRegion, .kansai)
    }

    // MARK: - Overseas, and the other starts

    /// A city opens at once, with no loading screen to stop: what can end
    /// its opening is a pack not on the device, or a game that cannot begin.
    func testAnOverseasMapThatDoesNotOpenDoesNotConsumeStarterRegion() async throws {
        let game = await newPlayer()
        XCTAssertFalse(game.launcher.startOverseasMap(.kansai), "its pack is not here")
        assertNothingTaken(game, "no pack")
        // Nor does stopping a loading behind it.
        let task = try XCTUnwrap(game.launcher.openRealWorldGame(at: taipei))
        game.launcher.cancelLoading()
        XCTAssertFalse(game.launcher.startOverseasMap(.kansai))
        await task.value
        assertNothingTaken(game, "cancelled, no pack")
    }

    /// The last game's autosave cannot be kept, so no game may begin: none
    /// of the starts takes the region.
    func testAGameThatCannotBeginTakesNothing() async throws {
        let game = await newPlayer()
        game.launcher.startNewGame()
        game.launcher.returnToStart()
        try blockSaves(true, in: game)
        defer { try? blockSaves(false, in: game) }
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: game.directory.path), "the superuser writes anywhere")

        XCTAssertFalse(game.launcher.startOverseasMap(.hongKong))
        assertNothingTaken(game, "Hong Kong")
        game.launcher.startWholeTaiwan()
        assertNothingTaken(game, "the whole of Taiwan")
        game.launcher.startNewGame(at: taipei)
        assertNothingTaken(game, "a place in Taiwan")
        await game.launcher.openRealWorldGame(at: taipei)?.value
        assertNothingTaken(game, "a place in Taiwan, loaded")
        XCTAssertNil(game.launcher.session)
        XCTAssertEqual(game.launcher.message?.kind, .failure)

        try blockSaves(false, in: game)
        XCTAssertTrue(game.launcher.startOverseasMap(.hongKong), game.launcher.message?.text ?? "")
        assertTaken(.hongKong, "hongKong", game)
    }

    func testEveryStartThatOpensAtOnceTakesItsRegion() async {
        let whole = await newPlayer()
        whole.launcher.startWholeTaiwan()
        XCTAssertNotNil(whole.launcher.session)
        assertTaken(.taiwan, "taiwan", whole)

        let place = await newPlayer()
        place.launcher.startNewGame(at: taipei)
        XCTAssertNotNil(place.launcher.session)
        assertTaken(.taiwan, "taiwan", place)
    }

    /// Rovaniemi and a blank map are free: neither takes the pick.
    func testAMapAlwaysFreeTakesNothing() async {
        let game = await newPlayer()
        XCTAssertTrue(game.launcher.startOverseasMap(.rovaniemi), game.launcher.message?.text ?? "")
        assertNothingTaken(game, "Rovaniemi")
        game.launcher.startNewGame()
        assertNothingTaken(game, "a blank map")
    }

    /// A new game from a friend's network takes the region as it begins,
    /// not while its money is worked out; a save read back takes none.
    func testAFriendsNetworkTakesItsRegionAsItBegins() async throws {
        let game = await newPlayer()
        let network = try SharedNetwork(data: SaveLibrary.encode(GameWorld.newWholeTaiwanGame(), at: Date()))
        let task = game.launcher.play(network, as: .newGame)
        assertNothingTaken(game, "while it is made")
        await task.value
        XCTAssertNotNil(game.launcher.session)
        assertTaken(.taiwan, "taiwan", game)

        let other = await newPlayer()
        await other.launcher.play(network, as: .look).value
        XCTAssertNotNil(other.launcher.session)
        assertNothingTaken(other, "only looked at")
    }

    // MARK: - Asking

    /// Asking takes nothing, and an unreadable Keychain is said before a map
    /// is built; once it can be read again, the pick kept there counts.
    func testAskingWritesNothingAndKnowsTheKeychain() async {
        let game = await newPlayer()
        let before = game.keychain.contents
        XCTAssertTrue(game.launcher.canTakeMap("taiwan"))
        XCTAssertTrue(game.launcher.canTakeMap("hongKong"))
        XCTAssertEqual(game.keychain.contents, before)
        assertNothingTaken(game, "asked")

        let keychain = StubKeychain()
        try? keychain.writeData(Data("hongKong".utf8), forKey: freeMapKey)
        keychain.failsToRead = true
        let unread = await newPlayer(keychain: keychain)
        XCTAssertNil(unread.launcher.openRealWorldGame(at: taipei), "nothing is built")
        XCTAssertNil(unread.launcher.realWorldLoading)
        XCTAssertEqual(unread.launcher.message?.text, MapUnlockCopy.resultStorage(in: .traditionalChinese))
        keychain.failsToRead = false
        XCTAssertNil(unread.launcher.openRealWorldGame(at: taipei), "Hong Kong was the pick")
        XCTAssertEqual(unread.launcher.pendingUnlock, .taiwan)
        XCTAssertTrue(unread.launcher.canTakeMap("hongKong"))
        XCTAssertEqual(keychain.contents[freeMapKey], Data("hongKong".utf8))
    }

    /// Without the paywall the player's first real map (decision 712) is
    /// remembered by the same rule.
    func testWithoutThePaywallACancelledLoadOpensNoFirstMap() async throws {
        let game = await newPlayer(paywall: false)
        XCTAssertFalse(game.launcher.isPaywallActive)
        let task = try XCTUnwrap(game.launcher.openRealWorldGame(at: taipei))
        game.launcher.cancelLoading()
        await task.value
        XCTAssertEqual(game.launcher.preferences.airRoutesOpened ?? [], [])
        XCTAssertTrue(game.launcher.airRoutes.canStart("hongKong"), "still the first map to choose")
        await game.launcher.openRealWorldGame(at: taipei)?.value
        XCTAssertNotNil(game.launcher.session)
        XCTAssertEqual(game.launcher.preferences.airRoutesOpened, ["taiwan"])
        XCTAssertFalse(game.launcher.airRoutes.canStart("hongKong"))
    }
}
