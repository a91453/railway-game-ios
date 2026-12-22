import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1827: a save is the player's. Reading, listing, continuing,
/// importing and writing one never asks what was bought, so no purchase
/// state, refund or store failure can refuse a save, delete it or make it
/// read-only.
///
/// Two halves: the source of those paths names nothing of the paywall (with
/// the counterexamples that prove the check can fail), and old saves go
/// through them unharmed in every purchase state.
@MainActor
final class LegacySavePaywallIsolationGuardTests: XCTestCase {
    // MARK: - The check

    struct Violation: Hashable, CustomStringConvertible {
        let line: Int
        let symbol: String
        var description: String { "line \(line): \(symbol)" }
    }

    /// What only the paywall names, whatever the case: its words, StoreKit's,
    /// and the launcher's gates for new games.
    private static let forbidden = try! NSRegularExpression(
        pattern: [
            "AppStore\\w*", "\\bIAP\\w*", "\\bStoreKit\\w*", "\\w*paywall\\w*", "\\w*entitlement\\w*",
            "unlock_all_maps", "\\bmapUnlock\\w*", "\\btakeMap\\b", "\\bnewGameAccess\\b", "\\bcanStartNewGame\\b",
            "\\bpendingUnlock\\b", "\\bcanLoadAndPlayExistingSave\\b",
        ].joined(separator: "|"),
        options: [.caseInsensitive]
    )

    /// The paywall symbols in `source`, comment lines left out: a comment may
    /// say that a save is never gated.
    nonisolated static func violations(in source: String) -> [Violation] {
        var found: [Violation] = []
        for (index, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let text = String(line)
            guard !text.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { continue }
            for match in forbidden.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { continue }
                found.append(Violation(line: index + 1, symbol: String(text[range])))
            }
        }
        return found
    }

    /// Every member function `name` of `source`, whole, overloads included:
    /// from its `func` line, indented once, to the brace that closes it at
    /// the same depth. Empty when there is none, which the guard refuses.
    nonisolated static func functions(named name: String, in source: String) -> [String] {
        var found: [String] = []
        var current: [Substring]?
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            if current == nil, line.hasPrefix("    "), !line.hasPrefix("     "),
               line.contains("func \(name)(") || line.contains("func \(name)<") {
                current = []
            }
            guard current != nil else { continue }
            current?.append(line)
            let isOneLine = current?.count == 1 && line.hasSuffix("}")
            if line == "    }" || isOneLine {
                found.append(current!.joined(separator: "\n"))
                current = nil
            }
        }
        return found
    }

    // MARK: - The sources

    private nonisolated static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private nonisolated static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Files that do nothing but read, list, sync and write saves.
    private nonisolated static let saveFiles = [
        "Sources/GameCore/World/SavedGame.swift",
        "Sources/GamePresentation/SaveLibrary.swift",
        "Sources/GamePresentation/SaveHeaderScanner.swift",
        "Sources/GamePresentation/SaveSync.swift",
        "Sources/GamePresentation/SaveMigrationIntegrityAdvisor.swift",
        "Sources/GamePresentation/SaveMigrationIntegrityEngine.swift",
        "Sources/GamePresentation/SaveMigrationIntegritySpec.swift",
    ]

    /// `GameLauncher` also starts new games, which the paywall does gate, so
    /// its save paths are read function by function.
    private nonisolated static let launcherFile = "Sources/GamePresentation/GameLauncher.swift"
    private nonisolated static let launcherSaveFunctions = [
        "continueGame", "load", "loadAutosave", "earlierVersions", "autosavesToGoBackTo", "importSave",
        "open", "begin", "unplayable", "refresh",
        "saveCurrentGame", "autosaveCurrentGame", "autosaveInBackground", "autosaveSlotInBackground",
    ]

    func testFilesThatReadAndWriteSavesNameNothingOfThePaywall() throws {
        for file in Self.saveFiles {
            XCTAssertEqual(Self.violations(in: try Self.source(file)), [], file)
        }
    }

    /// Decoding a save runs through all of GameCore, not only `SavedGame`.
    func testGameCoreNamesNothingOfThePaywall() throws {
        let folder = Self.root.appendingPathComponent("Sources/GameCore")
        let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        XCTAssertTrue(files.contains("World/SavedGame.swift"))
        for file in files {
            let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            XCTAssertEqual(Self.violations(in: text), [], file)
        }
    }

    func testTheLaunchersSavePathsNameNothingOfThePaywall() throws {
        let source = try Self.source(Self.launcherFile)
        for name in Self.launcherSaveFunctions {
            let bodies = Self.functions(named: name, in: source)
            XCTAssertFalse(bodies.isEmpty, "\(name) is gone from \(Self.launcherFile): name what reads saves now")
            for body in bodies {
                XCTAssertEqual(Self.violations(in: body), [], name)
            }
        }
        XCTAssertEqual(Self.functions(named: "importSave", in: source).count, 2, "both overloads are read")
    }

    // MARK: - Counterexamples: the check does fail

    /// A line of the paywall put in the real `SaveLibrary.load` is caught,
    /// whichever symbol it uses.
    func testAPaywallCheckPutInSaveLibraryLoadIsCaught() throws {
        let source = try Self.source("Sources/GamePresentation/SaveLibrary.swift")
        let opening = "    public func load(_ entry: Entry) throws(SaveError) -> GameWorld {\n"
        XCTAssertEqual(source.components(separatedBy: opening).count, 2, "SaveLibrary.load is not where this test looks")
        let lines: [(line: String, symbol: String)] = [
            ("guard AppStoreIAPCoordinator.shared.owns(entry) else { throw .fileSystem }", "AppStoreIAPCoordinator"),
            ("if IAPStoreConfiguration.current.isPaywallEnabled { throw .fileSystem }", "isPaywallEnabled"),
            ("guard entitlement == .purchased else { throw .fileSystem }", "entitlement"),
            ("guard hasActiveEntitlements else { throw .fileSystem }", "hasActiveEntitlements"),
            ("guard owned.contains(\"unlock_all_maps\") else { throw .fileSystem }", "unlock_all_maps"),
            ("guard status.canLoadAndPlayExistingSave else { throw .fileSystem }", "canLoadAndPlayExistingSave"),
        ]
        for (line, symbol) in lines {
            let broken = source.replacingOccurrences(of: opening, with: opening + "        \(line)\n")
            let found = Self.violations(in: broken)
            XCTAssertTrue(found.contains { $0.symbol == symbol }, "\(symbol) went through: \(found)")
        }
        XCTAssertEqual(Self.violations(in: "import StoreKit").map(\.symbol), ["StoreKit"])
    }

    /// The same for the launcher's `load`; and its `startOverseasMap`, whose
    /// new games really are gated, shows the check reads today's names.
    func testAPaywallCheckPutInTheLaunchersLoadIsCaught() throws {
        let source = try Self.source(Self.launcherFile)
        let opening = "    public func load(_ entry: SaveLibrary.Entry, at date: Date = Date()) -> Task<Void, Never>? {\n"
        XCTAssertEqual(source.components(separatedBy: opening).count, 2, "GameLauncher.load is not where this test looks")
        for (line, symbol) in [
            ("guard takeMap(entry.id) else { return nil }", "takeMap"),
            ("guard mapUnlock?.isPaywallActive != true else { return nil }", "mapUnlock"),
            ("pendingUnlock = .hongKong; return nil", "pendingUnlock"),
        ] {
            let broken = source.replacingOccurrences(of: opening, with: opening + "        \(line)\n")
            let found = Self.functions(named: "load", in: broken).flatMap(Self.violations)
            XCTAssertTrue(found.contains { $0.symbol == symbol }, "\(symbol) went through: \(found)")
        }

        let gated = Self.functions(named: "startOverseasMap", in: source).flatMap(Self.violations).map(\.symbol)
        XCTAssertTrue(Set(gated).isSuperset(of: ["isPaywallActive", "newGameAccess", "pendingUnlock", "takeMap"]), "\(gated)")
    }

    func testOnlyCommentLinesAreLeftOutAndAMissingFunctionIsNoticed() {
        XCTAssertEqual(Self.violations(in: "    /// The paywall never gates a save."), [])
        XCTAssertEqual(Self.violations(in: "let a = 1\nif isPaywallEnabled {} // why").map(\.description), ["line 2: isPaywallEnabled"])
        XCTAssertEqual(Self.functions(named: "load", in: "    func loadAll() {\n    }"), [])
    }

    // MARK: - What was bought

    enum PurchaseState: CaseIterable {
        case paywallOff
        case nothingPicked
        case taiwanPicked
        case purchased
        case refunded
        case keychainUnreadable
    }

    private final class StoreClient: IAPStoreClientProtocol {
        func fetchProduct(productID: String) async -> IAPStoreProductFetchResult { .notFound }
        func purchase(productID: String) async -> IAPStoreTransactionEvent { .verified(LegacySavePaywallIsolationGuardTests.bundle) }
        func syncAndRestore() async -> IAPStoreSyncResult { .networkError }
        func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult { .networkError }
        func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult { .unavailable }
        func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> { AsyncStream { $0.finish() } }
        func finish(transactionID: UInt64) async {}
    }

    private final class Keychain: IAPKeychainStoreProtocol, @unchecked Sendable {
        struct Unreadable: Error {}
        private let lock = NSLock()
        private var stored: [String: Data] = [:]
        private let isUnreadable: Bool

        init(isUnreadable: Bool) { self.isUnreadable = isUnreadable }

        func readData(forKey key: String) throws -> Data? {
            if isUnreadable { throw Unreadable() }
            return lock.withLock { stored[key] }
        }

        func writeData(_ data: Data, forKey key: String) throws {
            if isUnreadable { throw Unreadable() }
            lock.withLock { stored[key] = data }
        }
    }

    private nonisolated static let bundle = IAPVerifiedTransaction(
        productID: "unlock_all_maps", transactionID: 9001, originalID: 9001, purchaseDate: 1_700_000_100
    )

    /// A coordinator in `state`, checked to be in it: a new game on
    /// Fukuoka's map is refused in exactly the states that should refuse it.
    private func coordinator(in state: PurchaseState) async -> AppStoreIAPCoordinator {
        let coordinator = AppStoreIAPCoordinator(
            configuration: IAPStoreConfiguration(
                allRegionsProductID: "unlock_all_maps", familySharingEnabled: false, firstLockedBuild: nil,
                isPaywallEnabled: state != .paywallOff
            ),
            client: StoreClient(),
            keychain: Keychain(isUnreadable: state == .keychainUnreadable)
        )
        await coordinator.start()
        if [.taiwanPicked, .purchased, .refunded].contains(state) {
            XCTAssertEqual(coordinator.claimStarterRegion(.taiwan), .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan"))
        }
        if [.purchased, .refunded].contains(state) {
            let bought = await coordinator.purchaseAllRegions()
            XCTAssertEqual(bought, .purchased)
        }
        if state == .refunded {
            var refund = Self.bundle
            refund.transactionID = 9002
            refund.revocationDate = 1_700_000_200
            await coordinator.handleTransactionUpdate(.verified(refund))
        }
        XCTAssertEqual(coordinator.isPaywallActive, state != .paywallOff, "\(state)")
        return coordinator
    }

    private func checkNewGames(_ launcher: GameLauncher, in state: PurchaseState) {
        let access = launcher.newGameAccess(forMapID: "fukuoka")
        switch state {
        case .paywallOff, .purchased: XCTAssertEqual(access, .open, "\(state)")
        case .nothingPicked: XCTAssertEqual(access, .needsFreePick(.kyushuYamaguchi))
        case .taiwanPicked, .refunded: XCTAssertEqual(access, .locked(.kyushuYamaguchi), "\(state)")
        case .keychainUnreadable: XCTAssertNotEqual(access, .open)
        }
    }

    // MARK: - Old saves

    /// Committed saves of old versions: a demo of version 1, and games on
    /// Hong Kong's and Fukuoka's maps, which the paywall sells.
    private static let fixtures = ["v1-demo-90-minutes", "v107-full-end-south-island", "v113-grown-map"]
    private static let day = Date(timeIntervalSince1970: 1_760_000_000)

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LegacySavePaywall-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// The bytes of a save file of the player's holding fixture `name`, its
    /// game as committed.
    private static func saveFile(of name: String) throws -> (data: Data, world: GameWorld) {
        let game = try Data(contentsOf: root.appendingPathComponent("SaveFixtures/\(name).json"))
        let world = try JSONDecoder().decode(SavedGame.self, from: game).world
        let summary = String(decoding: try JSONEncoder().encode(SaveSummary(world: world)), as: UTF8.self)
        let text = """
        {"app":"\(SaveLibrary.appName)","savedAt":"\(ISO8601DateFormatter().string(from: day))",\
        "summary":\(summary),"game":\(String(decoding: game, as: UTF8.self))}
        """
        return (Data(text.utf8), world)
    }

    private static func contents(of folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".json") {
            files[name] = try Data(contentsOf: folder.appendingPathComponent(name))
        }
        return files
    }

    /// In every purchase state the library lists, loads, writes over and
    /// exports each old save; reading changes no file and none goes missing.
    func testSaveLibraryReadsAndWritesOldSavesInEveryPurchaseState() async throws {
        let saves = try Self.fixtures.map { (name: "save-\($0).json", save: try Self.saveFile(of: $0)) }
        for state in PurchaseState.allCases {
            let folder = try temporaryFolder()
            for (name, save) in saves { try save.data.write(to: folder.appendingPathComponent(name)) }
            let before = try Self.contents(of: folder)
            XCTAssertEqual(before.count, saves.count)

            // The library the app reads through, with the store set up.
            let launcher = GameLauncher(library: SaveLibrary(directory: folder), language: .english)
            let coordinator = await coordinator(in: state)
            defer { coordinator.stop() }
            launcher.mapUnlock = coordinator
            checkNewGames(launcher, in: state)
            let library = launcher.saveLibrary

            let entries = library.entries()
            XCTAssertEqual(Set(entries.map(\.id)), Set(saves.map(\.name)), "\(state)")
            for (name, save) in saves {
                let entry = try XCTUnwrap(entries.first { $0.id == name }, "\(state) \(name)")
                XCTAssertNil(entry.problem, "\(state) \(name)")
                XCTAssertEqual(try library.load(entry), save.world, "\(state) \(name)")
                XCTAssertEqual(try SaveLibrary.decode(Data(contentsOf: library.exportFile(of: entry))), save.world, "\(state) \(name)")
            }
            XCTAssertEqual(try Self.contents(of: folder), before, "\(state): reading changed a save")

            for (index, (name, save)) in saves.enumerated() {
                let path = folder.appendingPathComponent(name).path
                XCTAssertTrue(FileManager.default.isWritableFile(atPath: path), "\(state) \(name)")
                var world = save.world
                try world.advance(ticks: 60)
                XCTAssertNotEqual(world, save.world)
                let written = try library.save(world, as: .manual, at: Self.day.addingTimeInterval(Double(60 + index)), row: name)
                XCTAssertEqual(written.id, name, "\(state): not saved in its own row")
                XCTAssertEqual(try library.load(written), world, "\(state) \(name)")
                let earlier = try XCTUnwrap(library.earlierVersions(of: written).first, "\(state) \(name)")
                XCTAssertEqual(try library.load(earlier), save.world, "\(state) \(name): the old version is kept")
            }
            XCTAssertEqual(Set(library.entries().map(\.id)), Set(saves.map(\.name)), "\(state)")
        }
    }

    /// The launcher opens, saves, continues and imports a game on a locked
    /// map in the states that lock it, and never puts the purchase up.
    func testTheLauncherOpensSavesOnLockedMapsWhateverThePurchaseState() async throws {
        let saves = try Self.fixtures.dropFirst().map { (name: "save-\($0).json", save: try Self.saveFile(of: $0)) }
        for state in [PurchaseState.nothingPicked, .taiwanPicked, .refunded, .keychainUnreadable] {
            let folder = try temporaryFolder()
            for (name, save) in saves { try save.data.write(to: folder.appendingPathComponent(name)) }
            let before = try Self.contents(of: folder)
            let launcher = GameLauncher(library: SaveLibrary(directory: folder), language: .english)
            let coordinator = await coordinator(in: state)
            defer { coordinator.stop() }
            launcher.mapUnlock = coordinator
            checkNewGames(launcher, in: state)

            for (index, (name, save)) in saves.enumerated() {
                let at = Self.day.addingTimeInterval(Double(100 * (index + 1)))
                launcher.refresh()
                let entry = try XCTUnwrap(launcher.entries.first { $0.id == name }, "\(state) \(name)")
                await launcher.load(entry, at: at)?.value
                try checkOpen(launcher, save.world, "\(state) load \(name)")

                await launcher.saveCurrentGame(at: at.addingTimeInterval(10), named: "again").value
                XCTAssertEqual(launcher.session?.message?.kind, .success, "\(state) save \(name)")

                launcher.returnToStart()
                launcher.refresh()
                await launcher.continueGame(at: at.addingTimeInterval(20))?.value
                try checkOpen(launcher, save.world, "\(state) continue \(name)")

                launcher.returnToStart()
                await launcher.importSave(save.data)?.value
                try checkOpen(launcher, save.world, "\(state) import \(name)")
                launcher.returnToStart()
            }
            launcher.refresh()
            XCTAssertTrue(Set(launcher.entries.map(\.id)).isSuperset(of: before.keys), "\(state): a save is gone")
            XCTAssertTrue(launcher.entries.allSatisfy { $0.problem == nil }, "\(state)")
        }
    }

    private func checkOpen(_ launcher: GameLauncher, _ world: GameWorld, _ what: String) throws {
        let session = try XCTUnwrap(launcher.session, "\(what): \(launcher.message?.text ?? "no message")")
        XCTAssertNil(launcher.pendingUnlock, what)
        XCTAssertFalse(launcher.holdsUnplayableGame, what)
        XCTAssertEqual(session.world.geoAnchor, world.geoAnchor, what)
        XCTAssertEqual(session.world.lines.count, world.lines.count, what)
        XCTAssertEqual(session.world.stations.count, world.stations.count, what)
    }
}
