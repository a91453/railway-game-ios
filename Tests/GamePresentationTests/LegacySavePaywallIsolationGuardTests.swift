import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1827: a save the player already has always opens, whatever they
/// have bought. The source of the reading path never names the paywall, and
/// saves on every region's map open, play on and save while each is locked.
@MainActor
final class LegacySavePaywallIsolationGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - The source of the reading path

    /// The files a save is read by, each with declarations that show the
    /// reading is still there: moved elsewhere, this list must follow it.
    private static let readingPath: [(file: String, declarations: [String])] = [
        ("Sources/GamePresentation/SaveLibrary.swift", [
            "public func entries() -> [Entry]",
            "public func load(_ entry: Entry) throws(SaveError) -> GameWorld",
            "static func decodeFile(_ data: Data) throws(SaveError) -> SaveFile",
        ]),
        ("Sources/GamePresentation/SaveHeaderScanner.swift", [
            "static func scan(url: URL, includeAutosaveMap: Bool) throws -> ScanResult",
        ]),
        ("Sources/GameCore/World/SavedGame.swift", [
            "public init(from decoder: any Decoder) throws",
        ]),
    ]

    /// What the reading path may not name, in code, text or a comment alike.
    /// "Purchase" alone is not here: a save also holds the lines and
    /// buildings the company bought.
    private static let forbidden: [(name: String, pattern: String)] = [
        ("AppStore types (AppStoreIAPCoordinator, …)", #"AppStore"#),
        ("IAP types (IAPStoreConfiguration, IAPKeychainStore, …)", #"\bIAP[A-Z]"#),
        ("paywall (isPaywallEnabled, isPaywallActive, …)", #"(?i)paywall"#),
        ("entitlement", #"(?i)entitlement"#),
        ("the product (unlock_all_maps)", #"(?i)unlock_?all"#),
        ("StoreKit", #"(?i)storekit"#),
        ("the launcher's unlocking (mapUnlock, MapUnlockCopy, pendingUnlock)", #"(?i)mapUnlock|pendingUnlock"#),
        ("a region's access (newGameAccess, canStartNewGame, canOpenExistingSave)", #"(?i)newGameAccess|canStartNewGame|canOpenExistingSave"#),
    ]

    /// Every line of `source` that names something forbidden, as
    /// "<line>: <what>".
    private func violations(in source: String) -> [String] {
        source.components(separatedBy: "\n").enumerated().flatMap { index, line in
            Self.forbidden.filter { line.range(of: $0.pattern, options: .regularExpression) != nil }
                .map { "\(index + 1): \($0.name)" }
        }
    }

    func testTheReadingPathNeverNamesThePaywall() throws {
        for (file, declarations) in Self.readingPath {
            let source = try read(file)
            for declaration in declarations {
                XCTAssertTrue(source.contains(declaration), "\(file) no longer reads saves by \"\(declaration)\": point this guard at what does")
            }
            XCTAssertEqual(violations(in: source), [], "\(file): opening a save must not depend on what was bought")
        }
    }

    /// The guard turns red: each of these, put at the start of the real
    /// `load(_:)`, is found on its line.
    func testAPaywallCheckPutIntoLoadIsFound() throws {
        let source = try read("Sources/GamePresentation/SaveLibrary.swift")
        let load = "public func load(_ entry: Entry) throws(SaveError) -> GameWorld {\n"
        let start = try XCTUnwrap(source.range(of: load))
        let line = source[..<start.upperBound].components(separatedBy: "\n").count
        for bad in [
            "        guard coordinator is AppStoreIAPCoordinator else { throw .fileSystem }",
            "        if IAPStoreConfiguration.current.isPaywallEnabled { throw .fileSystem }",
            "        guard launcher?.isPaywallActive != true else { throw .fileSystem }",
            "        guard entitlement.isValid else { throw .damaged }",
            "        guard hasEntitlement(for: entry) else { throw .damaged }",
            "        guard bought.contains(\"unlock_all_maps\") else { throw .damaged }",
            "        guard Store.unlockAllMaps else { throw .damaged }",
            "        let keychain = IAPKeychainStore()",
            "        import StoreKit",
            "        guard mapUnlock == nil else { throw .damaged }",
            "        guard access.canOpenExistingSave else { try? delete(entry); throw .damaged }",
        ] {
            let found = violations(in: source.replacingCharacters(in: start, with: load + bad + "\n"))
            XCTAssertFalse(found.isEmpty, "not found: \(bad)")
            XCTAssertTrue(found.allSatisfy { $0.hasPrefix("\(line): ") }, "\(bad) is on line \(line), found \(found)")
        }
    }

    /// Words a save's own data and its migrations use are not the paywall.
    func testTheGameOwnPurchasesAreNotThePaywall() {
        XCTAssertEqual(violations(in: """
        // Version 78 to 79: a purchase without `"track"` laid none
        let bought = world.acquisitions.filter { $0.kind == .railway }
        case unlimitedFunds, airRoutes
        """), [])
    }

    /// The names the task forbids are the paywall's real ones: renamed
    /// there, the guard must learn the new name rather than pass on nothing.
    func testTheForbiddenNamesAreThePaywallsOwn() throws {
        let paywall = try read("Sources/GamePresentation/AppStoreIAPCoordinator.swift")
        for name in ["AppStoreIAPCoordinator", "IAPStoreConfiguration", "isPaywallEnabled", "Entitlement", "unlock_all_maps", "canOpenExistingSave"] {
            XCTAssertTrue(paywall.contains(name), name)
            XCTAssertFalse(violations(in: name).isEmpty, name)
        }
    }

    // MARK: - What the player sees

    private static let productID = "unlock_all_maps"

    @MainActor
    private final class StubStoreClient: IAPStoreClientProtocol {
        func fetchProduct(productID: String) async -> IAPStoreProductFetchResult { .notFound }
        func purchase(productID: String) async -> IAPStoreTransactionEvent {
            .verified(IAPVerifiedTransaction(productID: productID, transactionID: 9_001, originalID: 9_001, purchaseDate: 1_700_000_100))
        }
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
        private let failsToRead: Bool

        init(failsToRead: Bool) { self.failsToRead = failsToRead }

        func readData(forKey key: String) throws -> Data? {
            if failsToRead { throw ReadFailure() }
            return lock.withLock { store[key] }
        }

        func writeData(_ data: Data, forKey key: String) throws {
            lock.withLock { store[key] = data }
        }
    }

    @MainActor
    private final class StubClock: IAPCoordinatorClockProtocol {
        func nowUnixSeconds() -> Int64 { 1_700_000_300 }
        func sleep(seconds: Int64) async throws { try await Task.sleep(for: .seconds(seconds)) }
    }

    /// The two states with every region locked and none left to pick.
    private enum Locked: CaseIterable {
        /// Bought, then refunded, with no free region picked.
        case refunded
        /// The keychain cannot be read, so nothing bought is known.
        case keychainUnreadable
    }

    private func launcher(over directory: URL, data: RealWorldData, _ state: Locked) async -> GameLauncher {
        let coordinator = AppStoreIAPCoordinator(
            configuration: IAPStoreConfiguration(
                allRegionsProductID: Self.productID, familySharingEnabled: false, firstLockedBuild: nil, isPaywallEnabled: true
            ),
            client: StubStoreClient(), keychain: StubKeychain(failsToRead: state == .keychainUnreadable), clock: StubClock()
        )
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData { data }.value
        launcher.mapUnlock = coordinator
        await coordinator.start(localEvidence: AppStoreStarterInferenceInput(
            launcherPreferencesFreeMapID: nil, keychainFreeMapID: nil, airRoutesOpenedMapIDs: [], saveCandidates: []
        ))
        if state == .refunded {
            let bought = await coordinator.purchaseAllRegions()
            XCTAssertEqual(bought, .purchased)
            await coordinator.handleTransactionUpdate(.verified(IAPVerifiedTransaction(
                productID: Self.productID, transactionID: 9_002, originalID: 9_001,
                purchaseDate: 1_700_000_100, revocationDate: 1_700_000_200
            )))
        }
        return launcher
    }

    /// A committed save of an earlier version, in the file the app keeps it
    /// in; the game's own bytes are not touched.
    private func install(_ fixture: String, as file: String, in directory: URL, at date: Date) throws -> GameWorld {
        let game = try Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(fixture)"))
        let world = try JSONDecoder().decode(SavedGame.self, from: game).world
        let summary = try JSONEncoder().encode(SaveSummary(world: world))
        var data = Data(#"{"app":"\#(SaveLibrary.appName)","savedAt":"\#(ISO8601DateFormatter().string(from: date))","summary":"#.utf8)
        data += summary + Data(#","game":"#.utf8) + game + Data("}".utf8)
        try data.write(to: directory.appendingPathComponent(file))
        return world
    }

    /// The player's saves of four earlier versions, one on each region's
    /// map, with every region locked: each is listed without a problem,
    /// opens as the player's own game (not a look at one, with no word of
    /// buying), plays on, and saves over its own row. The file is as it was
    /// after opening, and none goes away.
    func testEarlierSavesOpenPlayAndSaveWithEveryRegionLocked() async throws {
        let saves: [(fixture: String, version: Int, mapID: String)] = [
            ("v4-real-world-demo-90-minutes.json", 4, "taiwan"),
            ("v107-full-end-south-island.json", 107, "hongKong"),
            ("v113-grown-map.json", 113, "fukuoka"),
            ("v130-kansai-shinkansen-bought.json", 130, "kansai"),
        ]
        let date = Date(timeIntervalSince1970: 1_760_000_000)
        let data = RealWorldData.load(overseas: [.hongKong, .kansai], pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        for state in Locked.allCases {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("LegacySavePaywall-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            var worlds: [String: GameWorld] = [:]
            for save in saves {
                worlds[save.fixture] = try install(save.fixture, as: save.fixture, in: directory, at: date)
            }

            let launcher = await launcher(over: directory, data: data, state)
            XCTAssertTrue(launcher.isPaywallActive)
            launcher.refresh()
            XCTAssertEqual(launcher.entries.count, saves.count)

            for (index, save) in saves.enumerated() {
                let what = "\(save.fixture), \(state)"
                XCTAssertNotEqual(launcher.newGameAccess(forMapID: save.mapID), .open, "\(what): a new game there is locked")
                XCTAssertEqual(launcher.mapUnlock?.canStartNewGame(in: try XCTUnwrap(AppStoreStarterRegionInferenceEngine.region(forMapID: save.mapID))), false, what)

                let file = directory.appendingPathComponent(save.fixture)
                let bytes = try Data(contentsOf: file)
                let entry = try XCTUnwrap(launcher.entries.first { $0.id == save.fixture }, what)
                XCTAssertNil(entry.problem, what)
                XCTAssertEqual(entry.listedVersion, save.version, what)

                // Opens, as the player's own game.
                let opened = date.addingTimeInterval(Double(index + 1) * 600)
                await launcher.load(entry, at: opened)?.value
                let session = try XCTUnwrap(launcher.session, what)
                XCTAssertNil(launcher.pendingUnlock, what)
                XCTAssertFalse(launcher.holdsUnplayableGame, what)
                XCTAssertFalse(launcher.isLookingAtSharedNetwork, what)
                XCTAssertEqual(session.world.geoAnchor, worlds[save.fixture]?.geoAnchor, what)
                XCTAssertEqual(session.world.stations.count, worlds[save.fixture]?.stations.count, what)
                XCTAssertEqual(session.world.lines.count, worlds[save.fixture]?.lines.count, what)
                XCTAssertEqual(try Data(contentsOf: file), bytes, "\(what): opening leaves the file as it was")

                // Plays on.
                let before = session.world.clock.now
                session.setSpeed(.normal)
                session.advance(ticks: 3)
                let played = session.world.clock.now
                XCTAssertGreaterThan(played.seconds, before.seconds, what)

                // Saves over its own row, and is read back.
                await launcher.saveCurrentGame(at: opened.addingTimeInterval(60)).value
                XCTAssertEqual(session.message?.kind, .success, what)
                let saved = try XCTUnwrap(launcher.entries.first { $0.id == save.fixture }, "\(what): the row is still there")
                XCTAssertNil(saved.problem, what)
                XCTAssertEqual(saved.listedVersion, SavedGame.currentVersion, what)
                XCTAssertEqual(try SaveLibrary(directory: directory).load(saved).clock.now, played, what)
                XCTAssertNil(launcher.pendingUnlock, what)
                launcher.returnToStart()
                XCTAssertNil(launcher.session, what)
            }
            launcher.refresh()
            for save in saves {
                XCTAssertTrue(launcher.entries.contains { $0.id == save.fixture && $0.problem == nil }, "\(save.fixture), \(state)")
            }

            // Continue goes on with the last one, too.
            await launcher.continueGame(at: date.addingTimeInterval(36_000))?.value
            XCTAssertNotNil(launcher.session, "\(state)")
            XCTAssertNil(launcher.pendingUnlock, "\(state)")
        }
    }

    // MARK: - The decision

    func testDecisionHasNumberAndTitle() throws {
        XCTAssertNotNil(try read("docs/decisions/1827.md").range(of: #"^### 1827\. [^\s]"#, options: .regularExpression))
    }
}
