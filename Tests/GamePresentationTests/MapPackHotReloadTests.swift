import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1812 (P0-C, P1-D, P1-F, M3): verifies 2D MapLibre style
/// generation hot-reload (H1/H2), `noteUnreadable` manifest invalidation (H5),
/// held-game reload messaging & unreadable message tracking (H3/H4), subtle
/// post-update/redownload Settings hint, non-blocking reload passes (H9), and
/// `.alwaysMapped` overseas `.dat` loading (M3).
@MainActor
final class MapPackHotReloadTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() async throws {
        for city in OverseasMap.allCases {
            MapPackDownloads.forget(city)
            MapPackDownloads.note(city, .bundled)
        }
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
    }

    private func folder(_ prefix: String = "hotreload") -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MapPackHotReloadTests-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        folders.append(url)
        return url
    }

    private nonisolated static func manifest(_ city: OverseasMap) -> Data? {
        try? HongKongRailwaysTests.pack(city)?.file("pack", "json")
    }

    private nonisolated static func data(_ pack: @escaping @Sendable (OverseasMap) -> MapPack?) -> RealWorldData {
        RealWorldData.load(overseas: [.hongKong, .rovaniemi], pack: pack, manifest: manifest, file: RealWorldDataLoadTests.file)
    }

    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - P0-C (H1 + H2): 2D MapLibre PMTiles style hot-reload

    func testSamePathWithIncrementedGenerationProducesFreshStyleURLAndPrunesOldStyleFile() throws {
        let caches = folder("styles")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)

        let sameTiles = URL(fileURLWithPath: "/ApplicationSupport/MapPackCopies/MapPacks/fukuoka/basemap.pmtiles")
        let sameTerrain = URL(fileURLWithPath: "/ApplicationSupport/MapPackCopies/MapPacks/fukuoka/terrain.pmtiles")
        let city = BaseMapStyle.StyleCity(name: "fukuoka", tiles: sameTiles, terrain: sameTerrain, parts: [])
        let glyphs = "file:///app/BaseMap/fonts/{fontstack}/{range}.pbf"
        var written: [String: String] = [:]

        let gen1Address = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: city,
            dark: false,
            glyphs: glyphs,
            generation: 1
        ))
        let gen1URL = try XCTUnwrap(URL(string: gen1Address))
        XCTAssertTrue(FileManager.default.fileExists(atPath: gen1URL.path))

        // Unrelated dark mode file must stay intact when light mode refreshes.
        let darkAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: city,
            dark: true,
            glyphs: glyphs,
            generation: 1
        ))
        let darkURL = try XCTUnwrap(URL(string: darkAddress))
        XCTAssertTrue(FileManager.default.fileExists(atPath: darkURL.path))

        // Redownloading to the exact same path bumps generation (1 -> 2), yielding
        // a brand-new filename/URL so MapLibre reopens the replaced PMTiles inode.
        let gen2Address = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: city,
            dark: false,
            glyphs: glyphs,
            generation: 2
        ))
        XCTAssertNotEqual(gen2Address, gen1Address)
        let gen2URL = try XCTUnwrap(URL(string: gen2Address))
        XCTAssertTrue(FileManager.default.fileExists(atPath: gen2URL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: gen1URL.path), "obsolete generation style JSON must be pruned")
        XCTAssertFalse(written.values.contains(gen1Address), "pruned style key must be removed from written cache")
        XCTAssertTrue(FileManager.default.fileExists(atPath: darkURL.path), "other mode style stays intact")
    }

    func testOSMMapBackgroundObservesStatusChangedAndPassesGeneration() throws {
        let view = try Self.source("RailwayGameApp/Views/OSMMapBackground.swift")
        XCTAssertTrue(view.contains("MapPackDownloads.statusChanged"), "H2: OSMMapBackground must observe statusChanged")
        XCTAssertTrue(view.contains("mapPackChanges: mapPackChanges"), "H2: any pack's change must still have SwiftUI call updateUIView")
        XCTAssertTrue(view.contains("let generation = BaseMapStyle.generation(of: city?.city)"), "Decision 1831: the generation is the shown map's own")
        XCTAssertFalse(view.contains("generation: Int = MapPackDownloads.changes"), "Decision 1831: no style falls back to every map's count")
        XCTAssertTrue(view.contains("generation: generation"), "H1: BaseMapFiles.styleAddress must forward generation to BaseMapStyle")
    }

    // MARK: - Decision 1831: each map's style follows its own pack

    /// The light style's address of each map as it would be drawn now, by
    /// its name, Taiwan's too. The tiles' places never change here, so only
    /// the generation can move an address.
    private func styleAddresses(in caches: URL, written: inout [String: String]) throws -> [String: String] {
        let shown: [OverseasMap?] = OverseasMap.allCases + [nil]
        var addresses: [String: String] = [:]
        for city in shown {
            addresses[city?.rawValue ?? "taiwan"] = try XCTUnwrap(BaseMapStyle.styleFileAddress(
                in: caches,
                written: &written,
                taiwan: city == nil,
                taiwanTiles: URL(fileURLWithPath: "/app/BaseMap/taiwan.pmtiles"),
                city: city.map {
                    BaseMapStyle.StyleCity(
                        name: $0.rawValue, tiles: URL(fileURLWithPath: "/MapPacks/\($0.packFolder)/basemap.pmtiles"), terrain: nil, parts: []
                    )
                },
                dark: false,
                glyphs: "file:///app/BaseMap/fonts/{fontstack}/{range}.pbf",
                generation: BaseMapStyle.generation(of: city)
            ))
        }
        return addresses
    }

    /// A small whole pack of `city`, with `part`'s files when given.
    private func smallPack(_ city: OverseasMap, part: MapPackPart? = nil) throws -> URL {
        let root = folder(city.packFolder).appendingPathComponent(city.packFolder)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try MapPackFixtures.pmtiles(bytes: 200, fill: 1).write(to: root.appendingPathComponent("basemap.pmtiles"))
        var files = #""basemap.pmtiles":{"bytes":200}"#
        if let part {
            let name = "\(part.folder)/basemap.pmtiles"
            let place = MapPack.place(of: name, root: root)
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try MapPackFixtures.pmtiles(bytes: 300, fill: 2).write(to: place)
            files += #","\#(name)":{"bytes":300}"#
        }
        try Data(#"{"id":"\#(city.packFolder)","files":{\#(files)}}"#.utf8).write(to: root.appendingPathComponent("pack.json"))
        return root
    }

    /// L3-07: a download of Kyushu's map moved every map's style address,
    /// so the map being played was loaded again from nothing.
    func testAPacksChangeMovesOnlyItsOwnMapsStyleURL() throws {
        let caches = folder("styles-by-map")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        var written: [String: String] = [:]
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        let kyushu = try smallPack(.fukuoka, part: saga)
        let manifest = try Data(contentsOf: kyushu.appendingPathComponent("pack.json"))
        let hongKong = try smallPack(.hongKong)

        var addresses = try styleAddresses(in: caches, written: &written)
        XCTAssertEqual(Set(addresses.keys), ["hongKong", "rovaniemi", "fukuoka", "kansai", "tokyo", "taiwan"])

        /// Does `step`, which changes `changed`'s pack, or none's for `nil`.
        func check(_ step: String, changes changed: OverseasMap?, _ body: () throws -> Void) throws {
            let all = MapPackDownloads.changes
            let counts = Dictionary(uniqueKeysWithValues: OverseasMap.allCases.map { ($0, MapPackDownloads.changeCount(of: $0)) })
            try body()
            XCTAssertEqual(MapPackDownloads.changes, all + (changed == nil ? 0 : 1), "\(step): every map's count")
            let now = try styleAddresses(in: caches, written: &written)
            for city in OverseasMap.allCases {
                XCTAssertEqual(MapPackDownloads.changeCount(of: city), counts[city]! + (city == changed ? 1 : 0), "\(step): \(city)")
            }
            for (map, address) in now {
                if map == changed?.rawValue {
                    XCTAssertNotEqual(address, addresses[map], "\(step): \(map) must be loaded again")
                } else {
                    XCTAssertEqual(address, addresses[map], "\(step): \(map) must stay as it is")
                }
            }
            addresses = now
        }

        try check("Kyushu taken", changes: .fukuoka) {
            XCTAssertNil(MapPackDownloads.use(.fukuoka, locators: [{ MapPack.place(of: $0, root: kyushu) }], expected: manifest, removedParts: [saga.folder]))
        }
        try check("Kyushu taken again unchanged", changes: nil) {
            XCTAssertNil(MapPackDownloads.use(.fukuoka, locators: [{ MapPack.place(of: $0, root: kyushu) }], expected: manifest, removedParts: [saga.folder]))
        }
        try check("Saga taken", changes: .fukuoka) {
            XCTAssertNil(MapPackDownloads.usePart(saga, root: kyushu, expected: manifest))
        }
        try check("Hong Kong taken", changes: .hongKong) {
            XCTAssertNil(MapPackDownloads.use(.hongKong, root: hongKong, bundled: nil))
        }
        try check("Saga removed", changes: .fukuoka) { MapPackDownloads.forget(saga) }
        try check("Kyushu unreadable", changes: .fukuoka) { MapPackDownloads.noteUnreadable(.fukuoka) }
        // The same files at the same place, as after Download Again.
        try check("Kyushu downloaded again", changes: .fukuoka) {
            XCTAssertNil(MapPackDownloads.use(.fukuoka, root: kyushu, bundled: nil))
        }
        try check("Kyushu's base fetched whole", changes: .fukuoka) { MapPackDownloads.forgetBase(.fukuoka) }
        try check("Kyushu forgotten with nothing taken", changes: nil) { MapPackDownloads.forget(.fukuoka) }
        try check("Hong Kong removed", changes: .hongKong) { MapPackDownloads.forget(.hongKong) }
    }

    func testMapsWithoutADownloadedPackHaveNoGeneration() throws {
        XCTAssertNil(MapPackDownloads.use(.fukuoka, root: try smallPack(.fukuoka), bundled: nil))
        XCTAssertGreaterThan(MapPackDownloads.changes, 0)
        XCTAssertEqual(BaseMapStyle.generation(of: nil), 0)
        XCTAssertEqual(BaseMapStyle.generation(of: .fukuoka), MapPackDownloads.changeCount(of: .fukuoka))
    }

    // MARK: - P1-D (H5): `noteUnreadable` invalidates manifest so identical redownload reloads

    func testNoteUnreadableClearsTakenManifestSoIdenticalRedownloadTriggersHasUnread() throws {
        let bundled = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let copyRoot = folder("hk").appendingPathComponent("hongkong")
        try FileManager.default.createDirectory(at: copyRoot.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bundled.root, to: copyRoot)

        XCTAssertNil(MapPackDownloads.use(.hongKong, root: copyRoot, bundled: bundled))
        MapPackDownloads.note(.hongKong, .downloaded)
        MapPackDownloads.noteRead()
        XCTAssertFalse(MapPackDownloads.hasUnread)

        let beforeUnreadable = MapPackDownloads.changes
        MapPackDownloads.noteUnreadable(.hongKong)
        XCTAssertEqual(MapPackDownloads.status(.hongKong), .refused(.noManifest))
        XCTAssertEqual(MapPackDownloads.changes, beforeUnreadable + 1)
        XCTAssertTrue(MapPackDownloads.hasUnread)

        // Calling noteUnreadable again while already .refused must NOT advance changes (prevents reload loops).
        MapPackDownloads.noteRead()
        MapPackDownloads.noteUnreadable(.hongKong)
        XCTAssertEqual(MapPackDownloads.changes, beforeUnreadable + 1)
        XCTAssertFalse(MapPackDownloads.hasUnread)

        // Re-taking the exact same folder and identical pack.json must advance changes and flip hasUnread.
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: copyRoot, bundled: bundled))
        XCTAssertEqual(MapPackDownloads.changes, beforeUnreadable + 2)
        XCTAssertTrue(MapPackDownloads.hasUnread)
    }

    // MARK: - P1-D (H3 + H4): held-game reopen message & unreadable tracking

    func testHeldUnreadableGameSurfacesDownloadedReopenTextAfterReloadWhileKeepingSaveGuard() async throws {
        let directory = folder("save")
        let setup = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await setup.loadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        XCTAssertTrue(setup.startOverseasMap(.rovaniemi), setup.message?.text ?? "")
        setup.returnToStart()

        // Create a damaged pack whose pack.json lacks an extent.
        let damagedRoot = folder("damaged").appendingPathComponent("rovaniemi", isDirectory: true)
        try FileManager.default.createDirectory(at: damagedRoot, withIntermediateDirectories: true)
        try Data(#"{"id":"rovaniemi","files":{}}"#.utf8).write(to: damagedRoot.appendingPathComponent("pack.json"))
        let damaged = MapPack(root: damagedRoot)

        // Open the saved Rovaniemi game before real-world data loads (held-game scenario).
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let session = try XCTUnwrap(launcher.session)

        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? damaged : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertEqual(launcher.unplayableGame, UnplayableMap(city: .rovaniemi, reason: .unreadable))
        XCTAssertTrue(launcher.holdsUnplayableGame)
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .traditionalChinese))

        // While still refused, refreshMapPackMessage preserves the unreadable notice (H4).
        launcher.refreshMapPackMessage()
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .traditionalChinese))

        // Once the player starts downloading again, message tracks live progress.
        MapPackDownloads.note(.rovaniemi, .downloading)
        MapPackDownloads.noteProgress(.rovaniemi, 0.45)
        launcher.refreshMapPackMessage()
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.notDownloadedText(.downloading, in: .traditionalChinese, percent: 45))

        // Once the repaired pack reloads, unplayableGame stays held for save safety
        // and BOTH launcher.message and session.message show downloadedReopenText (H3).
        await launcher.reloadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        XCTAssertTrue(launcher.holdsUnplayableGame, "save safety stays enforced until player reopens via Continue")
        let expected = OverseasMap.rovaniemi.downloadedReopenText(in: .traditionalChinese)
        XCTAssertEqual(launcher.message, StatusMessage(kind: .success, text: expected))
        XCTAssertEqual(session.message, StatusMessage(kind: .success, text: expected))
    }

    func testHeldGameSurfacesDownloadedReopenTextEvenIfLauncherMessageWasCleared() async throws {
        let directory = folder("save-cleared")
        let setup = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        await setup.loadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        XCTAssertTrue(setup.startOverseasMap(.rovaniemi), setup.message?.text ?? "")
        setup.returnToStart()

        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        launcher.readsSavesAtOnce = true
        launcher.continueGame()
        let session = try XCTUnwrap(launcher.session)

        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? nil : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertEqual(launcher.unplayableGame, UnplayableMap(city: .rovaniemi, reason: .notDownloaded))
        // Clear launcher.message so mapPackMessage tracking is dropped.
        launcher.message = nil

        await launcher.reloadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        let expected = OverseasMap.rovaniemi.downloadedReopenText(in: .english)
        XCTAssertEqual(launcher.message, StatusMessage(kind: .success, text: expected))
        XCTAssertEqual(session.message, StatusMessage(kind: .success, text: expected))
    }

    func testStartScreenUnreadableMessageTransitionsToDownloadedTextOnReload() async throws {
        let damagedRoot = folder("start-damaged").appendingPathComponent("rovaniemi", isDirectory: true)
        try FileManager.default.createDirectory(at: damagedRoot, withIntermediateDirectories: true)
        try Data(#"{"id":"rovaniemi","files":{}}"#.utf8).write(to: damagedRoot.appendingPathComponent("pack.json"))
        let damaged = MapPack(root: damagedRoot)

        let launcher = GameLauncher(library: SaveLibrary(directory: folder("start-saves")), language: .english)
        await launcher.loadRealWorldData {
            Self.data { $0 == .rovaniemi ? damaged : HongKongRailwaysTests.pack($0) }
        }.value
        XCTAssertFalse(launcher.startOverseasMap(.rovaniemi))
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.unreadableText(in: .english))

        await launcher.reloadRealWorldData { Self.data(HongKongRailwaysTests.pack) }.value
        XCTAssertEqual(
            launcher.message,
            StatusMessage(kind: .success, text: OverseasMap.rovaniemi.downloadedText(in: .english))
        )
    }

    // MARK: - P1-D: Gentle trilingual post-update/redownload Settings hint

    func testGentlePostUpdateHintShowsOnlyWhenRefreshedInAllThreeLanguages() {
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")

        // Clean first-time download (refreshed == false): no hint.
        XCTAssertNil(MapPackChoices.note(.remove, .fukuoka, in: .traditionalChinese, refreshed: false))
        XCTAssertNil(MapPackChoices.note(.remove, .fukuoka, in: .english, refreshed: false))
        XCTAssertNil(MapPackChoices.note(.remove, .fukuoka, in: .japanese, refreshed: false))
        XCTAssertNil(MapPackChoices.note(.remove, saga, in: .traditionalChinese, refreshed: false))

        // Updated or redownloaded (refreshed == true): exact trilingual copy.
        let zh = "已更新；若未立即生效，重新開啟遊戲即可完整套用。"
        let en = "Updated. Reopen the game if the map does not refresh."
        let ja = "更新しました。地図が反映されない場合はゲームを再起動してください。"
        XCTAssertEqual(MapPackChoices.note(.remove, .fukuoka, in: .traditionalChinese, refreshed: true), zh)
        XCTAssertEqual(MapPackChoices.note(.remove, .fukuoka, in: .english, refreshed: true), en)
        XCTAssertEqual(MapPackChoices.note(.remove, .fukuoka, in: .japanese, refreshed: true), ja)
        XCTAssertEqual(MapPackChoices.note(.remove, saga, in: .traditionalChinese, refreshed: true), zh)
        XCTAssertEqual(MapPackChoices.note(.remove, saga, in: .english, refreshed: true), en)
        XCTAssertEqual(MapPackChoices.note(.remove, saga, in: .japanese, refreshed: true), ja)

        // Tracked flag clears automatically when status leaves `.downloaded`.
        XCTAssertFalse(MapPackDownloads.wasRefreshed(.fukuoka))
        MapPackDownloads.noteRefreshed(.fukuoka, true)
        MapPackDownloads.note(.fukuoka, .downloaded)
        XCTAssertTrue(MapPackDownloads.wasRefreshed(.fukuoka))
        MapPackDownloads.note(.fukuoka, .downloading)
        XCTAssertFalse(MapPackDownloads.wasRefreshed(.fukuoka))
    }

    // MARK: - P1-F (H9) & M3: Non-blocking reload & overseas `.dat` `.alwaysMapped`

    func testReloadPassSkipsWaitForAnswers() throws {
        let app = try Self.source("RailwayGameApp/App/RailwayGameApp.swift")
        XCTAssertTrue(app.contains("reloadRealWorldData { RailwayGameApp.bundledRealWorldData(waitForDownloads: false) }"))
        XCTAssertTrue(app.contains("if waitForDownloads, MapPackDownloader.isAvailable"))
    }

    func testOverseasDatFilesUseAlwaysMappedAndLoadCleanly() throws {
        let overseasSource = try Self.source("Sources/GamePresentation/OverseasMaps.swift")
        XCTAssertTrue(overseasSource.contains("options: ext == \"dat\" ? .alwaysMapped : []"))

        let hkPack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let hkGround = try OverseasGround(city: .hongKong, pack: hkPack)
        XCTAssertNotNil(hkGround.heights)
        XCTAssertNotNil(hkGround.landCover)
        XCTAssertNotNil(hkGround.heights?.footbridges)
        XCTAssertNotNil(hkGround.heights?.slopes)

        let rvPack = try XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi))
        let rvGround = try OverseasGround(city: .rovaniemi, pack: rvPack)
        XCTAssertNotNil(rvGround.heights)
        XCTAssertNotNil(rvGround.heights?.streetLevels)
    }
}
