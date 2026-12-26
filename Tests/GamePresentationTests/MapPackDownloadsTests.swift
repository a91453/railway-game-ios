import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 776: a map pack downloaded apart from the app is read only when
/// it is whole, of the right city and, while the app still carries the
/// city's pack, the same as the bundled one.
final class MapPackDownloadsTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() {
        MapPackDownloads.forget(.hongKong)
        MapPackDownloads.forget(.rovaniemi)
        MapPackDownloads.forget(.fukuoka)
        MapPackDownloads.setAsker(nil)
        MapPackDownloads.setPartAsker(nil)
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        super.tearDown()
    }

    private var bundled: MapPack {
        get throws { try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong)) }
    }

    /// A copy of the bundled Hong Kong pack in a folder of its own, as the
    /// download leaves it.
    private func downloaded() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mappack-\(UUID().uuidString)").appendingPathComponent("hongkong")
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        folders.append(folder.deletingLastPathComponent())
        try FileManager.default.copyItem(at: try bundled.root, to: folder)
        return folder
    }

    func testAWholeDownloadIsReadInsteadOfTheBundledPack() throws {
        let root = try downloaded()
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: try bundled))
        XCTAssertEqual(MapPack.current(.hongKong)?.root, root)
        // It is read as the bundled one is.
        XCTAssertEqual(try MapPack.current(.hongKong)?.extent(), try bundled.extent())
        XCTAssertNotNil(MapPack.current(.hongKong)?.baseMapFile)
        // Decision 858: forgotten, the app's own is read again, and the
        // tests' process, like the app people install, carries none.
        MapPackDownloads.forget(.hongKong)
        XCTAssertNil(MapPack.bundled(.hongKong))
        XCTAssertNil(MapPack.current(.hongKong))
    }

    /// Decision 1451: 0.7.0 (172) took the same pack again after every
    /// failed update, and each time moved `changes` and with it the 3D
    /// scene's key, starting the whole scene's build again. A pack taken
    /// again unchanged moves nothing; another folder or another
    /// `pack.json` does.
    func testThePackTakenAgainUnchangedDoesNotMoveChanges() throws {
        let root = try downloaded()
        let start = MapPackDownloads.changes
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 1, "taken the first time")
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: nil))
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 1, "the same pack again")
        XCTAssertEqual(MapPack.current(.hongKong)?.root, root)

        // Another folder (another version's files) is a change.
        let other = try downloaded()
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: other, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 2)
        XCTAssertEqual(MapPack.current(.hongKong)?.root, other)
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: other, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 2)

        // The same folder whose pack.json was replaced where it lay is a
        // change too.
        let manifestURL = other.appendingPathComponent("pack.json")
        var manifest = try Data(contentsOf: manifestURL)
        manifest.append(contentsOf: Array("\n".utf8))
        try manifest.write(to: manifestURL)
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: other, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 3)

        // Forgotten and taken again: both move it, as before.
        MapPackDownloads.forget(.hongKong)
        XCTAssertEqual(MapPackDownloads.changes, start + 4)
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: other, bundled: nil))
        XCTAssertEqual(MapPackDownloads.changes, start + 5)
    }

    func testReadsTheSameNeedsTheSameFolderFilesPartsAndManifest() {
        let root = URL(fileURLWithPath: "/tmp/a/hongkong"), file = URL(fileURLWithPath: "/tmp/x/basemap.pmtiles")
        let pack = MapPack(root: root, files: ["basemap.pmtiles": file], activeParts: [])
        let json = Data("{}".utf8)
        XCTAssertTrue(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: pack, manifest: json))
        XCTAssertFalse(MapPackDownloads.readsTheSame(nil, takenManifest: json, as: pack, manifest: json), "nothing taken before")
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: nil, as: pack, manifest: json))
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: pack, manifest: nil), "an unread pack.json")
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: pack, manifest: Data("{ }".utf8)))
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: MapPack(root: URL(fileURLWithPath: "/tmp/b/hongkong"), files: ["basemap.pmtiles": file], activeParts: []), manifest: json))
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: MapPack(root: root, files: [:], activeParts: []), manifest: json))
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: MapPack(root: root, files: ["basemap.pmtiles": file], activeParts: ["x"]), manifest: json))
        XCTAssertFalse(MapPackDownloads.readsTheSame(pack, takenManifest: json, as: MapPack(root: root, files: ["basemap.pmtiles": file], activeParts: nil), manifest: json))
    }

    /// DEBUG-150: 0.6.0 (150) on the owner's iPhone found no file of any
    /// pack where the system said it was. The shared folder is searched for
    /// them by their path from `MapPacks`, the newest copy kept, and a pack
    /// found so is taken.
    func testAPackFoundOnlyBySearchingTheSharedFolderIsTaken() throws {
        let shared = FileManager.default.temporaryDirectory.appendingPathComponent("shared-\(UUID().uuidString)")
        folders.append(shared)
        let older = shared.appendingPathComponent("v6/Payload/MapPacks/hongkong")
        let newer = shared.appendingPathComponent("v7/x/MapPacks/hongkong")
        for folder in [older, newer] {
            try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: try bundled.root, to: folder)
        }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: older.appendingPathComponent("pack.json").path)
        // A copy keeps its file's date on macOS, so the newer one is dated too.
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: newer.appendingPathComponent("pack.json").path)
        try Data("x".utf8).write(to: shared.appendingPathComponent("unrelated.txt"))

        let files = MapPackDownloads.mapPackFiles(under: shared)
        XCTAssertEqual(files["MapPacks/hongkong/pack.json"]?.standardizedFileURL.path, newer.appendingPathComponent("pack.json").standardizedFileURL.path)
        XCTAssertNil(files["unrelated.txt"])
        XCTAssertTrue(MapPackDownloads.describeMapPackFiles(files).contains("(hongkong)"), MapPackDownloads.describeMapPackFiles(files))
        XCTAssertEqual(MapPackDownloads.describeMapPackFiles([:]), "no MapPacks files in the shared folder")

        // The system gives nothing; the search finds every file.
        let locators: [MapPackDownloads.Locator] = [
            { _ in nil },
            { files["MapPacks/hongkong/\($0)"] },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, bundled: try bundled))
        XCTAssertNotNil(MapPack.current(.hongKong)?.baseMapFile)

        // Nothing anywhere: the refusal's clue says what was seen.
        MapPackDownloads.forget(.hongKong)
        XCTAssertEqual(MapPackDownloads.use(.hongKong, locators: [{ _ in nil }], bundled: try bundled), .noManifest)
        MapPackDownloads.addToClue(.hongKong, "url(for:) said nothing")
        let clue = try XCTUnwrap(MapPackDownloads.clue(.hongKong))
        XCTAssertTrue(clue.hasPrefix("pack.json looked for at nowhere; url(for:) said nothing"), clue)
    }

    /// Decision 819 (MAPPACK-FIX): an Apple-hosted asset pack hands out a
    /// URL per file (`AssetPackManager.url(for:)`); the folder of the one
    /// it gave for `pack.json` need not hold the rest. On the owner's
    /// iPhone (0.6.0 (136)) that folder held `pack.json` alone, and the
    /// pack was refused at the first file it lists. Each file is looked
    /// for in turn until one is found at its listed size.
    func testAPackWhoseFilesLieApartFromItsManifestIsRead() throws {
        let whole = try downloaded()
        let names = try FileManager.default.contentsOfDirectory(atPath: whole.path).sorted()
        // `pack.json` alone in a folder, as the device had it.
        let manifestOnly = whole.deletingLastPathComponent().appendingPathComponent("manifest-only").appendingPathComponent("hongkong")
        try FileManager.default.createDirectory(at: manifestOnly, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: whole.appendingPathComponent("pack.json"), to: manifestOnly.appendingPathComponent("pack.json"))
        // Every other file in a folder of its own.
        var apart: [String: URL] = [:]
        for name in names where name != "pack.json" {
            let folder = whole.deletingLastPathComponent().appendingPathComponent("apart-\(name)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: whole.appendingPathComponent(name), to: folder.appendingPathComponent(name))
            apart[name] = folder.appendingPathComponent(name)
        }
        try FileManager.default.removeItem(at: whole)

        // Read from the manifest's folder alone, it is the device's refusal.
        let listedFiles = apart.count
        XCTAssertEqual(MapPackDownloads.use(.hongKong, root: manifestOnly, bundled: try bundled), .incomplete("airfields.json"))
        XCTAssertNil(MapPackDownloads.root(.hongKong))
        let clue = try XCTUnwrap(MapPackDownloads.clue(.hongKong))
        XCTAssertTrue(clue.contains("found 0 of \(listedFiles) files"), clue)
        XCTAssertTrue(clue.contains("manifest-only/hongkong (1 item)"), clue)

        // Looked for one by one, it is taken, and read from where each lies.
        let locators: [MapPackDownloads.Locator] = [
            { manifestOnly.appendingPathComponent($0) },
            { apart[$0] },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, bundled: try bundled))
        XCTAssertNil(MapPackDownloads.clue(.hongKong))
        let pack = try XCTUnwrap(MapPack.current(.hongKong))
        XCTAssertEqual(pack.root, manifestOnly)
        XCTAssertEqual(pack.baseMapFile, apart["basemap.pmtiles"])
        XCTAssertEqual(pack.buildingsFile, apart["buildings.pmtiles"])
        XCTAssertEqual(pack.terrainFile, apart["terrain.pmtiles"])
        XCTAssertEqual(try pack.extent(), try bundled.extent())
        XCTAssertNotNil(pack.airfields())
        XCTAssertEqual(try pack.file("hkmtr", "json"), try bundled.file("hkmtr", "json"))

        // A file no locator finds is named, with what each one found.
        apart["water.json"] = nil
        XCTAssertEqual(MapPackDownloads.use(.hongKong, locators: locators, bundled: try bundled), .incomplete("water.json"))
        let missing = try XCTUnwrap(MapPackDownloads.clue(.hongKong))
        XCTAssertTrue(missing.contains("found \(listedFiles - 1) of \(listedFiles) files (0, \(listedFiles - 1) by locator)"), missing)
    }

    /// CRASH-159: 0.6.0 (159) stopped on a player's iPhone while it looked
    /// for a downloaded pack's files: the locator that found a file was
    /// asked for it a second time, and its second answer was unwrapped by
    /// force. The system's `url(for:)` need not answer the same twice (it
    /// failed for the owner in 150 and 151), so here the first locator
    /// answers each file once and then nothing. Each locator is asked once
    /// per file, and what it answered is taken.
    func testALocatorThatAnswersOnlyOnceIsAskedOnceAndTaken() throws {
        let whole = try downloaded()
        let elsewhere = whole.deletingLastPathComponent().appendingPathComponent("elsewhere").appendingPathComponent("hongkong")
        try FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: whole, to: elsewhere)
        final class Asked: @unchecked Sendable {
            var counts: [Int: [String: Int]] = [:]
        }
        let asked = Asked()
        let locators: [MapPackDownloads.Locator] = [
            { name in
                asked.counts[0, default: [:]][name, default: 0] += 1
                return asked.counts[0]?[name] == 1 ? whole.appendingPathComponent(name) : nil
            },
            { name in
                asked.counts[1, default: [:]][name, default: 0] += 1
                return elsewhere.appendingPathComponent(name)
            },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, bundled: try bundled))
        let pack = try XCTUnwrap(MapPack.current(.hongKong))
        XCTAssertEqual(pack.root, whole)
        XCTAssertEqual(pack.baseMapFile, whole.appendingPathComponent("basemap.pmtiles"))
        let listed = pack.listedFiles
        XCTAssertFalse(listed.isEmpty)
        for name in listed {
            XCTAssertEqual(asked.counts[0]?[name], 1, name)
            XCTAssertNil(asked.counts[1]?[name], name)
        }
    }

    /// REVIEW-L27 P3-1 (MAP-PACK-ONCE): the open cities' packs are asked
    /// at every read, and ``MapPackDownloads/changes`` moves when a
    /// download is taken or forgotten, so what the app keeps (the
    /// airfields) is read again from a pack downloaded after the first
    /// read; a refused download or forgetting none leaves it as it was.
    func testTheOpenCitiesPacksFollowADownloadTakenAfterTheFirstRead() throws {
        let first = MapPack.currentOpen()
        XCTAssertEqual(first.map(\.root).first { $0.lastPathComponent == "hongkong" }, MapPack.bundled(.hongKong)?.root)
        let before = MapPackDownloads.changes

        let root = try downloaded()
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: try bundled))
        XCTAssertEqual(MapPackDownloads.changes, before + 1)
        XCTAssertTrue(MapPack.currentOpen().contains { $0.root == root })
        XCTAssertEqual(MapPack.currentOpen().count, first.count + 1, "the tests' process carries no pack (decision 858)")

        let cut = try downloaded()
        try FileManager.default.removeItem(at: cut.appendingPathComponent("pack.json"))
        XCTAssertEqual(MapPackDownloads.use(.hongKong, root: cut, bundled: try bundled), .noManifest)
        XCTAssertEqual(MapPackDownloads.changes, before + 1)

        MapPackDownloads.forget(.hongKong)
        XCTAssertEqual(MapPackDownloads.changes, before + 2)
        XCTAssertFalse(MapPack.currentOpen().contains { $0.root == root })
        MapPackDownloads.forget(.hongKong)
        XCTAssertEqual(MapPackDownloads.changes, before + 2)
    }

    func testTheBundledPackIsReadWithoutADownload() {
        XCTAssertNil(MapPackDownloads.root(.hongKong))
        XCTAssertEqual(MapPack.current(.hongKong)?.root, MapPack.bundled(.hongKong)?.root)
    }

    func testEveryFileThePackListsMustBeThereAtItsSize() throws {
        let root = try downloaded()
        try FileManager.default.removeItem(at: root.appendingPathComponent("buildings.pmtiles"))
        XCTAssertEqual(MapPackDownloads.use(.hongKong, root: root, bundled: try bundled), .incomplete("buildings.pmtiles"))
        XCTAssertNil(MapPackDownloads.root(.hongKong))

        let cut = try downloaded()
        let file = cut.appendingPathComponent("hkmtr.json")
        try Data(try Data(contentsOf: file).dropLast()).write(to: file)
        XCTAssertEqual(MapPackDownloads.check(.hongKong, root: cut, bundled: nil), .incomplete("hkmtr.json"))
    }

    func testAFolderWithoutAPackOrOfAnotherCityIsRefused() throws {
        let root = try downloaded()
        let manifest = root.appendingPathComponent("pack.json")
        let text = try String(contentsOf: manifest, encoding: .utf8)
        try text.replacingOccurrences(of: #""id":"hongkong""#, with: #""id":"kinmen""#).write(to: manifest, atomically: true, encoding: .utf8)
        XCTAssertEqual(MapPackDownloads.check(.hongKong, root: root, bundled: nil), .otherCity("kinmen"))
        try FileManager.default.removeItem(at: manifest)
        XCTAssertEqual(MapPackDownloads.check(.hongKong, root: root, bundled: nil), .noManifest)
    }

    /// While the app carries the city, an older or newer download than the
    /// app's is not read; once the app no longer carries it, a whole
    /// download is.
    func testADownloadUnlikeTheBundledPackIsReadOnlyWhenTheAppHasNone() throws {
        let root = try downloaded()
        let manifest = root.appendingPathComponent("pack.json")
        var text = try String(contentsOf: manifest, encoding: .utf8)
        text = text.replacingOccurrences(of: #""english":"Hong Kong""#, with: #""english":"Hong Kong ""#)
        try text.write(to: manifest, atomically: true, encoding: .utf8)
        XCTAssertEqual(MapPackDownloads.use(.hongKong, root: root, bundled: try bundled), .differsFromBundled)
        XCTAssertNil(MapPackDownloads.root(.hongKong))
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: nil))
        XCTAssertEqual(MapPackDownloads.root(.hongKong), root)
    }

    // MARK: - Decision 858: the app carries pack.json alone

    /// A folder with a pack's `pack.json` and none of its files, as the
    /// app people install carries each city, is not a pack to read; with
    /// every file it lists it is.
    func testAFolderWithItsPackJSONAloneIsNotAPack() throws {
        let whole = try downloaded()
        XCTAssertTrue(MapPack.isWhole(whole))
        let alone = whole.deletingLastPathComponent().appendingPathComponent("alone")
        try FileManager.default.createDirectory(at: alone, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: whole.appendingPathComponent("pack.json"), to: alone.appendingPathComponent("pack.json"))
        XCTAssertFalse(MapPack.isWhole(alone))
        try FileManager.default.removeItem(at: whole.appendingPathComponent("water.json"))
        XCTAssertFalse(MapPack.isWhole(whole))
        XCTAssertFalse(MapPack.isWhole(whole.appendingPathComponent("nowhere")))
    }

    /// The download is held against the app's own copy of `pack.json`
    /// (`expected`), which the app carries without the pack's files: the
    /// same is taken; another version is refused, and taken only when
    /// asked for with no `pack.json` to hold it against (the listed one
    /// did not come, and the app has no pack of its own to read).
    func testADownloadIsHeldAgainstTheAppsPackJSON() throws {
        let expected = try bundled.file("pack", "json")
        let root = try downloaded()
        let locators: [MapPackDownloads.Locator] = [{ root.appendingPathComponent($0) }]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, expected: expected))
        XCTAssertEqual(MapPackDownloads.root(.hongKong), root)
        MapPackDownloads.forget(.hongKong)

        let manifest = root.appendingPathComponent("pack.json")
        var text = try String(contentsOf: manifest, encoding: .utf8)
        text = text.replacingOccurrences(of: #""english":"Hong Kong""#, with: #""english":"Hong Kong ""#)
        try text.write(to: manifest, atomically: true, encoding: .utf8)
        XCTAssertEqual(MapPackDownloads.use(.hongKong, locators: locators, expected: expected), .differsFromBundled)
        XCTAssertNil(MapPack.current(.hongKong))
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, expected: nil))
        XCTAssertEqual(MapPack.current(.hongKong)?.root, root)
    }

    /// MAP-PACK-UPDATE (0.6.0 (163), Bug B): a stale `pack.json` in an
    /// earlier locator (e.g. `url(for:)` or shared folder) must not shadow a
    /// later locator (e.g. `Copier` via `descriptor(for:)`) that holds the
    /// expected `pack.json`, nor mix its same-sized stale files into the
    /// matched pack; when no locator matches, the clue records what every
    /// locator saw.
    func testAStaleEarlierLocatorDoesNotShadowALaterMatchingPack() throws {
        let expected = try bundled.file("pack", "json")
        let stale = try downloaded()
        let fresh = try downloaded()

        // Make `stale`'s `pack.json` differ from `expected`, and alter
        // `hkmtr.json` with the exact same byte count to ensure stale files
        // are never mixed into the matched pack.
        let staleManifest = stale.appendingPathComponent("pack.json")
        var manifestText = try String(contentsOf: staleManifest, encoding: .utf8)
        manifestText = manifestText.replacingOccurrences(of: #""english":"Hong Kong""#, with: #""english":"Hong Kong ""#)
        try manifestText.write(to: staleManifest, atomically: true, encoding: .utf8)

        let staleHkmtr = stale.appendingPathComponent("hkmtr.json")
        var staleBytes = try Data(contentsOf: staleHkmtr)
        XCTAssertFalse(staleBytes.isEmpty)
        staleBytes[0] = staleBytes[0] == UInt8(ascii: "{") ? UInt8(ascii: " ") : UInt8(ascii: "{")
        try staleBytes.write(to: staleHkmtr)

        let locators: [MapPackDownloads.Locator] = [
            { stale.appendingPathComponent($0) },
            { fresh.appendingPathComponent($0) },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, expected: expected))
        let pack = try XCTUnwrap(MapPack.current(.hongKong))
        XCTAssertEqual(pack.root, fresh)
        XCTAssertEqual(try pack.file("hkmtr", "json"), try bundled.file("hkmtr", "json"), "must read fresh's file, not stale's same-sized file")

        // When the first locator already matches, later locators are not
        // touched (avoiding unnecessary Copier work).
        MapPackDownloads.forget(.hongKong)
        var secondCalled = false
        let fastPathLocators: [MapPackDownloads.Locator] = [
            { fresh.appendingPathComponent($0) },
            { _ in
                secondCalled = true
                return nil
            },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: fastPathLocators, expected: expected))
        XCTAssertFalse(secondCalled)

        // When no locator matches `expected`, every locator's `pack.json`
        // byte count is reported in the clue.
        MapPackDownloads.forget(.hongKong)
        let stale2 = try downloaded()
        let stale2Manifest = stale2.appendingPathComponent("pack.json")
        var manifest2Text = try String(contentsOf: stale2Manifest, encoding: .utf8)
        manifest2Text = manifest2Text.replacingOccurrences(of: #""english":"Hong Kong""#, with: #""english":"Hong Kong  ""#)
        try manifest2Text.write(to: stale2Manifest, atomically: true, encoding: .utf8)
        let bothStale: [MapPackDownloads.Locator] = [
            { stale.appendingPathComponent($0) },
            { stale2.appendingPathComponent($0) },
        ]
        XCTAssertEqual(MapPackDownloads.use(.hongKong, locators: bothStale, expected: expected), .differsFromBundled)
        let clue = try XCTUnwrap(MapPackDownloads.clue(.hongKong))
        XCTAssertTrue(clue.contains("#0:"), clue)
        XCTAssertTrue(clue.contains("#1:"), clue)
        XCTAssertTrue(clue.contains("the app's \(expected.count) B"), clue)
    }

    /// Where a city's map lies is known from its `pack.json` alone, and is
    /// where its ground lies once its pack is read.
    func testACitysPlaceIsKnownFromItsPackJSON() throws {
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) {
            let pack = try XCTUnwrap(HongKongRailwaysTests.pack(city))
            let place = try XCTUnwrap(OverseasPlace(city: city, manifest: try pack.file("pack", "json")))
            let ground = try OverseasGround(city: city, pack: pack)
            XCTAssertEqual(place.anchor, ground.anchor)
            XCTAssertEqual(place.bounds, ground.bounds)
            XCTAssertTrue(place.holds(GameWorld.newOverseasGame(ground)))
            XCTAssertFalse(place.holds(GameWorld.newWholeTaiwanGame()))
        }
        XCTAssertNil(OverseasPlace(city: .hongKong, manifest: Data("{}".utf8)))
    }

    /// The real-world data waits for the downloads' answers, and no longer
    /// than it is told to.
    func testTheReadWaitsForTheDownloadsAnswers() {
        XCTAssertTrue(MapPackDownloads.waitForAnswers([], timeout: 0))
        let began = Date()
        XCTAssertFalse(MapPackDownloads.waitForAnswers([.hongKong], timeout: 0.2), "not begun is not answered")
        XCTAssertLessThan(Date().timeIntervalSince(began), 2)
        MapPackDownloads.note(.hongKong, .downloading)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { MapPackDownloads.note(.hongKong, .failed("offline")) }
        XCTAssertTrue(MapPackDownloads.waitForAnswers([.hongKong], timeout: 5))
        XCTAssertLessThan(Date().timeIntervalSince(began), 3)
        for answered in [MapPackStatus.downloaded, .earlier, .refused(.noManifest)] {
            MapPackDownloads.note(.hongKong, answered)
            XCTAssertTrue(MapPackDownloads.waitForAnswers([.hongKong], timeout: 0))
        }
    }

    /// A pack taken after the data was read is unread until the next read.
    func testAPackTakenAfterTheReadIsUnread() throws {
        MapPackDownloads.noteRead()
        XCTAssertFalse(MapPackDownloads.hasUnread)
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: try downloaded(), bundled: nil))
        XCTAssertTrue(MapPackDownloads.hasUnread)
        MapPackDownloads.noteRead()
        XCTAssertFalse(MapPackDownloads.hasUnread)
    }

    /// What the settings say of a city the app does not carry, and of one
    /// read from a version the app does not list.
    func testTheSettingsSayNotDownloadedOfACityTheAppDoesNotCarry() {
        XCTAssertFalse(OverseasMap.hongKong.isCarried, "the tests' process carries no pack")
        for status in [MapPackStatus.bundled, .failed("no network")] {
            XCTAssertEqual(status.text(in: .english, carried: false), "Not downloaded")
            XCTAssertEqual(status.text(in: .traditionalChinese, carried: false), "尚未下載")
        }
        // Decision 1331: one that came and cannot be used says so.
        XCTAssertEqual(MapPackStatus.refused(.noManifest).text(in: .english, carried: false), "Couldn't use the download")
        XCTAssertEqual(MapPackStatus.refused(.noManifest).text(in: .traditionalChinese, carried: false), "下載的資料無法使用")
        XCTAssertEqual(MapPackStatus.downloading.text(in: .traditionalChinese, carried: false), "下載中")
        // MAP-PACK-UPDATE: and that a new version is out.
        XCTAssertEqual(MapPackStatus.earlier.text(in: .traditionalChinese, carried: false), "有新版")
        XCTAssertEqual(MapPackStatus.earlier.reportText, "used: not the version the app lists")
    }

    /// The asset pack's manifest holds the city's folder at the path the
    /// app asks for, under the ID the app asks for. Decision 789: an open
    /// city's; a city not open yet has none, so no release uploads its
    /// pack and no device fetches it before it can be played. Decision
    /// 818: Rovaniemi's is open, so it has one (the app still carries its
    /// pack, as Hong Kong's).
    func testTheAssetPackManifestMatchesWhatTheAppAsksFor() throws {
        let repository = BundledRealData.directory.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for city in OverseasMap.allCases where !OverseasMaps.open.contains(city) {
            XCTAssertFalse(FileManager.default.fileExists(atPath: repository.appendingPathComponent("RailwayGameApp/AssetPacks/\(city.packFolder).json").path), city.packFolder)
        }
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) {
            let file = repository.appendingPathComponent("RailwayGameApp/AssetPacks/\(city.packFolder).json")
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            XCTAssertEqual(object["assetPackID"] as? String, city.assetPackID)
            let selectors = try XCTUnwrap(object["fileSelectors"] as? [[String: String]])
            XCTAssertEqual(selectors, [["directory": "MapPacks/\(city.packFolder)"]])
            XCTAssertEqual(city.assetPackManifestPath, "MapPacks/\(city.packFolder)/pack.json")
            // Decision 1118: a map downloaded only at the player's word
            // says so; the others come with the app's installation.
            let policy = try XCTUnwrap(object["downloadPolicy"] as? [String: Any])
            let asked = city.downloadsOnDemand ? "onDemand" : "prefetch"
            XCTAssertEqual(Array(policy.keys), [asked], city.packFolder)
            if city.downloadsOnDemand { XCTAssertEqual((policy[asked] as? [String: Any])?.count, 0, "an empty object") }
            // Decision 991: each part of the city's map an asset pack of its
            // own, its folder beside the city's.
            XCTAssertEqual(city.assetPackIDs, [city.assetPackID] + city.partFolders.map { "mappack-\($0)" })
            for part in city.partFolders {
                let file = repository.appendingPathComponent("RailwayGameApp/AssetPacks/\(part).json")
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any], part)
                XCTAssertEqual(object["assetPackID"] as? String, "mappack-\(part)")
                XCTAssertEqual(object["fileSelectors"] as? [[String: String]], [["directory": "MapPacks/\(part)"]])
                // Decision 1118: every part comes as the map's own pack does.
                XCTAssertEqual((object["downloadPolicy"] as? [String: Any]).map { Array($0.keys) }, [asked], part)
                XCTAssertEqual(city.assetPackPath(of: "\(part)/basemap.pmtiles"), "MapPacks/\(part)/basemap.pmtiles")
            }
            XCTAssertEqual(city.assetPackPath(of: "pack.json"), city.assetPackManifestPath)
        }
        // No manifest of a pack the app does not ask for.
        let asked = OverseasMap.allCases.filter(OverseasMaps.open.contains).flatMap(\.assetPackIDs)
        let manifests = try FileManager.default.contentsOfDirectory(atPath: repository.appendingPathComponent("RailwayGameApp/AssetPacks").path)
            .filter { $0.hasSuffix(".json") }
        XCTAssertEqual(manifests.count, asked.count)
        XCTAssertEqual(OverseasMap.fukuoka.partFolders, ["fukuoka-saga", "fukuoka-kumamoto", "fukuoka-nagasaki", "fukuoka-kagoshima", "fukuoka-yamaguchi", "fukuoka-oita", "fukuoka-miyazaki"])
    }

    /// Decision 991: a pack whose map is cut into parts lists their files
    /// with the part's folder in the name; they are looked for in that
    /// folder beside the pack's, read the pack's own first, and the pack is
    /// whole only with every part's.
    func testThePartsOfAPacksMapAreReadFromTheirFoldersBesideIt() throws {
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("mappack-parts-\(UUID().uuidString)")
        folders.append(top)
        let root = top.appendingPathComponent("city"), part = top.appendingPathComponent("city-south")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: part, withIntermediateDirectories: true)
        let manifest = #"{"files":{"basemap.pmtiles":{"bytes":1},"city-south/basemap.pmtiles":{"bytes":1},"city-south/buildings.pmtiles":{"bytes":1}}}"#
        try Data(manifest.utf8).write(to: root.appendingPathComponent("pack.json"))
        try Data([1]).write(to: root.appendingPathComponent("basemap.pmtiles"))
        try Data([2]).write(to: part.appendingPathComponent("basemap.pmtiles"))
        XCTAssertEqual(MapPack.place(of: "city-south/basemap.pmtiles", root: root).standardizedFileURL, part.appendingPathComponent("basemap.pmtiles").standardizedFileURL)
        XCTAssertEqual(MapPack.place(of: "basemap.pmtiles", root: root), root.appendingPathComponent("basemap.pmtiles"))
        XCTAssertFalse(MapPack.isWhole(root), "a part's file is missing")
        try Data([3]).write(to: part.appendingPathComponent("buildings.pmtiles"))
        XCTAssertTrue(MapPack.isWhole(root))

        let pack = MapPack(root: root)
        XCTAssertEqual(pack.listedFiles, ["basemap.pmtiles", "city-south/basemap.pmtiles", "city-south/buildings.pmtiles"])
        XCTAssertEqual(pack.baseMapFiles.map { try? Data(contentsOf: $0) }, [Data([1]), Data([2])], "the pack's own first")
        XCTAssertEqual(pack.buildingsFiles.map { try? Data(contentsOf: $0) }, [Data([3])], "the parts' alone when the pack has none")
        // A file handed out where it lies (decision 819) is read from there.
        let elsewhere = top.appendingPathComponent("elsewhere.pmtiles")
        try Data([4]).write(to: elsewhere)
        let located = MapPack(root: root, files: ["city-south/basemap.pmtiles": elsewhere])
        XCTAssertEqual(located.baseMapFiles.map { try? Data(contentsOf: $0) }, [Data([1]), Data([4])])
    }

    /// Decision 776, later: the app keeps how each download stands; the
    /// settings say only what the game reads, a problem report says why.
    func testTheStatusOfADownloadIsKeptAndToldInTwoWays() {
        XCTAssertEqual(MapPackDownloads.status(.hongKong), .bundled)
        XCTAssertEqual(OverseasMap.hongKong.mapPackTitle(in: .english), "Hong Kong Map")
        XCTAssertEqual(OverseasMap.hongKong.mapPackTitle(in: .traditionalChinese), "香港地圖")
        XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong bundled")
        XCTAssertNil(MapPackDownloads.report(of: []))

        let heard = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        MapPackDownloads.note(.hongKong, .downloading)
        wait(for: [heard], timeout: 1)
        XCTAssertEqual(MapPackDownloads.status(.hongKong), .downloading)

        let told: [(MapPackStatus, String, String, String)] = [
            (.bundled, "Built-in data", "使用內建資料", "bundled"),
            (.downloading, "Downloading", "下載中", "downloading"),
            (.downloaded, "Downloaded", "已下載", "used"),
            (.refused(.incomplete("basemap.pmtiles")), "Built-in data", "使用內建資料", #"not used: incomplete("basemap.pmtiles")"#),
            (.refused(.differsFromBundled), "Built-in data", "使用內建資料", "not used: differsFromBundled"),
            (.failed("no network"), "Built-in data", "使用內建資料", "not fetched: no network"),
        ]
        for (status, english, chinese, report) in told {
            MapPackDownloads.note(.hongKong, status)
            XCTAssertEqual(MapPackDownloads.status(.hongKong), status)
            XCTAssertEqual(status.text(in: .english), english)
            XCTAssertEqual(status.text(in: .traditionalChinese), chinese)
            XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong \(report)")
        }
        // A long error is cut, not carried whole.
        XCTAssertEqual(MapPackStatus.failed(String(repeating: "x", count: 800)).reportText.count, "not fetched: ".count + 600)
        // The open cities are what a report lists unasked.
        XCTAssertEqual(MapPackDownloads.report(), "mappack-hongkong not fetched: no network; mappack-rovaniemi bundled; mappack-fukuoka bundled; mappack-kansai bundled")
        MapPackDownloads.note(.fukuoka, .notAsked)
        XCTAssertEqual(MapPackDownloads.report(of: [.fukuoka]), "mappack-fukuoka not asked for yet")

        // Decision 2266: one waiting for the copy budget says what was seen,
        // and does not send the player to reinstall the app for it.
        MapPackDownloads.note(.hongKong, .copyPaused)
        MapPackDownloads.addToClue(.hongKong, "NSCocoaErrorDomain (513); daily copy budget reached")
        XCTAssertEqual(
            MapPackDownloads.report(of: [.hongKong]),
            "mappack-hongkong not copied yet: today's copy budget is used up (NSCocoaErrorDomain (513); daily copy budget reached)"
        )
        XCTAssertNil(MapPackDownloads.trouble(.hongKong))
        XCTAssertFalse(MapPackDownloads.needsReinstall([.hongKong]))

        MapPackDownloads.forget(.hongKong)
        XCTAssertEqual(MapPackDownloads.status(.hongKong), .bundled)
    }

    /// MAP-PACK-COPY: a download read another way than the usual (its
    /// files copied out of the system's) says so in a problem report, and
    /// only while it is the one taken.
    func testHowADownloadWasReadIsToldInAProblemReport() {
        MapPackDownloads.noteWay(.hongKong, "copied 16 files")
        MapPackDownloads.note(.hongKong, .downloaded)
        XCTAssertEqual(MapPackDownloads.way(.hongKong), "copied 16 files")
        XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong used (copied 16 files)")
        MapPackDownloads.note(.hongKong, .earlier)
        XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong used: not the version the app lists (copied 16 files)")
        // Not said of a download that is not read.
        MapPackDownloads.note(.hongKong, .failed("no network"))
        XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong not fetched: no network")
        MapPackDownloads.noteWay(.hongKong, nil)
        MapPackDownloads.note(.hongKong, .downloaded)
        XCTAssertEqual(MapPackDownloads.report(of: [.hongKong]), "mappack-hongkong used")
        MapPackDownloads.noteWay(.hongKong, "copied 1 file")
        MapPackDownloads.forget(.hongKong)
        XCTAssertNil(MapPackDownloads.way(.hongKong))
    }

    /// MAP-PACK-UPDATE (0.6.0 (163)): after a player-asked update still gets
    /// an earlier version from the server, that state is kept across
    /// background retries, appears in problem reports, and clears once the
    /// new version arrives or the pack is removed/forgotten.
    func testUpdateStillEarlierIsKeptReportedAndClearedWhenResolved() {
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(.hongKong))

        let heard = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        MapPackDownloads.noteUpdateStillEarlier(.hongKong, true)
        wait(for: [heard], timeout: 1)
        XCTAssertTrue(MapPackDownloads.updateStillEarlier(.hongKong))
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(.fukuoka))

        // Reported when earlier, both with a custom way and by fallback when way is nil.
        MapPackDownloads.note(.hongKong, .earlier)
        XCTAssertEqual(
            MapPackDownloads.report(of: [.hongKong]),
            "mappack-hongkong used: not the version the app lists (server still gave an earlier version after update)"
        )
        MapPackDownloads.noteWay(.hongKong, "fetched whole at the player's word; server still gave an earlier version")
        XCTAssertEqual(
            MapPackDownloads.report(of: [.hongKong]),
            "mappack-hongkong used: not the version the app lists (fetched whole at the player's word; server still gave an earlier version)"
        )

        // Survives a background retry (.downloading -> .earlier).
        MapPackDownloads.note(.hongKong, .downloading)
        XCTAssertTrue(MapPackDownloads.updateStillEarlier(.hongKong))
        MapPackDownloads.note(.hongKong, .earlier)
        XCTAssertTrue(MapPackDownloads.updateStillEarlier(.hongKong))

        // Cleared once the new version arrives.
        MapPackDownloads.note(.hongKong, .downloaded)
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(.hongKong))

        // Also cleared on removal or forget.
        MapPackDownloads.noteUpdateStillEarlier(.hongKong, true)
        MapPackDownloads.note(.hongKong, .removed)
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(.hongKong))

        MapPackDownloads.noteUpdateStillEarlier(.hongKong, true)
        MapPackDownloads.forget(.hongKong)
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(.hongKong))
    }

    // MARK: - Decision 1118: a pack that comes only at the player's word

    /// Japan's map, some 150 MB, is downloaded only once the player asks
    /// for it; Hong Kong's and Rovaniemi's come with the app.
    func testOnlyJapansMapWaitsForThePlayersWord() {
        XCTAssertEqual(OverseasMap.allCases.filter(\.downloadsOnDemand), [.fukuoka, .kansai, .tokyo])
        XCTAssertFalse(OverseasMaps.open.contains(.tokyo), "Tokyo's when it opens (decision 1855)")
    }

    /// The real-world data does not wait for a pack that waits for the
    /// player's word, nor for one being downloaded at their word that is
    /// not on the device: only for what the device may already hold.
    func testTheReadDoesNotWaitForAPackThatIsNotOnTheDevice() {
        XCTAssertFalse(MapPackDownloads.waitForAnswers([.fukuoka], timeout: 0), "not looked for yet")
        MapPackDownloads.note(.fukuoka, .notAsked)
        XCTAssertTrue(MapPackDownloads.waitForAnswers([.fukuoka], timeout: 0))
        XCTAssertFalse(MapPackStatus.notAsked.isWaiting)

        MapPackDownloads.note(.fukuoka, .downloading)
        XCTAssertFalse(MapPackDownloads.waitForAnswers([.fukuoka], timeout: 0), "a new version of one on the device is waited for")
        MapPackDownloads.note(.hongKong, .downloading)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { MapPackDownloads.noteAbsent(.fukuoka) }
        XCTAssertFalse(MapPackDownloads.waitForAnswers([.fukuoka, .hongKong], timeout: 0.5), "Hong Kong's is still waited for")
        XCTAssertTrue(MapPackDownloads.waitForAnswers([.fukuoka], timeout: 0))
        MapPackDownloads.forget(.fukuoka)
        XCTAssertFalse(MapPackDownloads.waitForAnswers([.fukuoka], timeout: 0))
    }

    func testRetryDirectionsMatchTheAvailableAction() {
        let stopped = MapPackStatus.failed(MapPackStall(seconds: 60, percent: 1).description)
        for city in OverseasMap.allCases {
            for status in [stopped, .failed("offline"), .refused(.noManifest)] {
                for (language, retry) in [(DisplayLanguage.english, "Tap here to try again"), (.traditionalChinese, "點這裡再試一次"), (.japanese, "ここをタップして再試行")] {
                    let row = city.notDownloadedText(status, in: language, canTap: true)
                    XCTAssertTrue(row.contains(retry), row)
                    XCTAssertFalse(city.notDownloadedText(status, in: language).contains(retry))
                }
            }
            XCTAssertTrue(city.notDownloadedText(stopped, in: .english).contains("Settings"))
            XCTAssertTrue(city.notDownloadedText(.removed, in: .traditionalChinese).contains("設定"))
            XCTAssertTrue(city.notDownloadedText(.refused(.noManifest), in: .english, canTap: true).contains("saves"))
        }
    }

    /// Asking for a map fetches its pack only when it waits for the
    /// player's word or did not come; not one that is here, coming, not
    /// looked for yet, or removed by the player; and nothing in an app
    /// that downloads none.
    func testAskingFetchesOnlyAPackThatIsNeitherHereNorComing() {
        MapPackDownloads.note(.fukuoka, .notAsked)
        XCTAssertFalse(MapPackDownloads.ask(.fukuoka), "an app that downloads nothing")
        let asked = NSLock(), count = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        count.initialize(to: 0)
        defer { count.deallocate() }
        nonisolated(unsafe) let counted = count
        MapPackDownloads.setAsker { _ in asked.withLock { counted.pointee += 1 } }
        var expected = 0
        for status in [MapPackStatus.notAsked, .failed("offline"), .refused(.noManifest), .refused(.differsFromBundled)] {
            MapPackDownloads.note(.fukuoka, status)
            XCTAssertTrue(MapPackDownloads.ask(.fukuoka), "\(status)")
            expected += 1
            XCTAssertEqual(asked.withLock { counted.pointee }, expected)
        }
        for status in [MapPackStatus.bundled, .downloading, .downloaded, .earlier, .removed] {
            MapPackDownloads.note(.fukuoka, status)
            XCTAssertFalse(MapPackDownloads.ask(.fukuoka), "\(status)")
        }
        XCTAssertEqual(asked.withLock { counted.pointee }, expected)
        MapPackDownloads.setAsker(nil)
        MapPackDownloads.note(.fukuoka, .notAsked)
        XCTAssertFalse(MapPackDownloads.ask(.fukuoka))
    }

    /// How much of a download has come is kept while it is downloading,
    /// never goes back, stays below 100 until the pack is taken, and is
    /// told as it moves.
    func testADownloadsProgressIsKeptWhileItDownloads() {
        XCTAssertNil(MapPackDownloads.percent(.fukuoka))
        MapPackDownloads.noteProgress(.fukuoka, 0.5)
        XCTAssertNil(MapPackDownloads.percent(.fukuoka), "not downloading")
        MapPackDownloads.note(.fukuoka, .downloading)
        XCTAssertNil(MapPackDownloads.percent(.fukuoka))
        let heard = expectation(forNotification: MapPackDownloads.progressChanged, object: nil)
        MapPackDownloads.noteProgress(.fukuoka, 0.416)
        wait(for: [heard], timeout: 1)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 41)
        MapPackDownloads.noteProgress(.fukuoka, 0.2)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 41)
        MapPackDownloads.noteProgress(.fukuoka, .nan)
        MapPackDownloads.noteProgress(.fukuoka, 1)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 99)
        XCTAssertNil(MapPackDownloads.percent(.hongKong))
        MapPackDownloads.note(.fukuoka, .failed("offline"))
        XCTAssertNil(MapPackDownloads.percent(.fukuoka), "the next try starts again")
    }

    /// MAP-PACK-99: the first launch after an update of the app. The
    /// earlier version of the pack is on the device, so making sure of it
    /// counts as all come (99%); the new version's download that follows
    /// starts from nothing rather than stand at 99% to its end.
    func testANewVersionsDownloadStartsItsProgressAgain() {
        MapPackDownloads.note(.fukuoka, .downloading)
        MapPackDownloads.restartProgress(.fukuoka)
        XCTAssertNil(MapPackDownloads.percent(.fukuoka))
        MapPackDownloads.noteProgress(.fukuoka, 1)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 99, "the earlier version, on the device")
        // The app says the same once more as it asks for the new version.
        MapPackDownloads.note(.fukuoka, .downloading)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 99)
        let heard = expectation(forNotification: MapPackDownloads.progressChanged, object: nil)
        MapPackDownloads.restartProgress(.fukuoka)
        wait(for: [heard], timeout: 1)
        XCTAssertNil(MapPackDownloads.percent(.fukuoka))
        XCTAssertEqual(MapPackDownloads.status(.fukuoka), .downloading)
        MapPackDownloads.noteProgress(.fukuoka, 0.12)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 12)
        MapPackDownloads.noteProgress(.fukuoka, 1)
        XCTAssertEqual(MapPackDownloads.percent(.fukuoka), 99)
    }

    /// What the player reads of a pack that waits for their word: in the
    /// settings, and under its row in the map picker.
    func testTheWordsOfAPackThatWaitsForThePlayersWord() throws {
        let zh = DisplayLanguage.traditionalChinese
        XCTAssertEqual(MapPackStatus.notAsked.text(in: zh, carried: false), "尚未下載")
        XCTAssertEqual(MapPackStatus.notAsked.text(in: .english, carried: false), "Not downloaded")
        XCTAssertEqual(MapPackStatus.downloading.text(in: zh, carried: false, percent: 42), "下載中 42%")
        XCTAssertEqual(MapPackStatus.downloading.text(in: .english, carried: false, percent: 42), "Downloading 42%")
        XCTAssertEqual(MapPackStatus.downloading.text(in: .japanese, carried: false, percent: 42), "ダウンロード中 42%")
        XCTAssertEqual(MapPackStatus.downloaded.text(in: zh, carried: false, percent: 42), "已下載")
        XCTAssertEqual(
            OverseasMap.fukuoka.notDownloadedText(.notAsked, in: zh, megabytes: 153), "日本・九州的地圖還沒下載（約 153 MB）。點這裡開始下載。"
        )
        XCTAssertEqual(
            OverseasMap.fukuoka.notDownloadedText(.notAsked, in: .english, megabytes: 153),
            "The map of Japan · Kyushu is not on this device yet (about 153 MB). Tap here to download it."
        )
        XCTAssertEqual(OverseasMap.fukuoka.notDownloadedText(.notAsked, in: zh), "日本・九州的地圖還沒下載。點這裡開始下載。")
        XCTAssertEqual(
            OverseasMap.fukuoka.notDownloadedText(.downloading, in: zh, percent: 7), "日本・九州的地圖下載中（7%），下載完就可以玩。"
        )
        XCTAssertEqual(OverseasMap.fukuoka.notDownloadedText(.earlier, in: zh, percent: 7), "日本・九州的地圖下載中，下載完就可以玩。")
        for language in [DisplayLanguage.japanese] {
            XCTAssertFalse(OverseasMap.fukuoka.notDownloadedText(.notAsked, in: language, megabytes: 153).contains("Tap here"))
            XCTAssertFalse(OverseasMap.fukuoka.notDownloadedText(.downloading, in: language, percent: 7).contains("downloading"))
        }
    }

    /// How large a pack is, by what its `pack.json` lists: Japan's whole
    /// map, every prefecture's part with it, well over a hundred
    /// megabytes; Hong Kong's some twenty-three.
    func testAPacksSizeIsWhatItsPackJSONLists() throws {
        let japan = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)?.file("pack", "json"))
        let megabytes = try XCTUnwrap(MapPackDownloads.megabytes(listedIn: japan))
        XCTAssertGreaterThan(megabytes, 120)
        XCTAssertLessThan(megabytes, 400)
        let hongKong = try XCTUnwrap(MapPackDownloads.megabytes(listedIn: try bundled.file("pack", "json")))
        XCTAssertTrue((10 ... 30).contains(hongKong), "\(hongKong)")
        XCTAssertNil(MapPackDownloads.megabytes(listedIn: Data("{}".utf8)))
        XCTAssertNil(OverseasMap.fukuoka.downloadMegabytes, "the tests' process carries no pack.json")
    }

    // MARK: - Decision 1229: independent per-part Japan prefecture downloads

    /// Multi-part city (Japan) becomes ready with base files alone; missing,
    /// corrupt, or removed prefecture part folders are cleanly omitted from
    /// `activeParts` and never read by `baseMapFiles`/`buildingsFiles`.
    /// `usePart` and `forget(_ part:)` dynamically add/remove single parts,
    /// increment `changes`, and post `statusChanged`.
    func testMultiPartCityLoadsBaseAloneAndActivatesOrForgetsPartsIndependently() throws {
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("mappack-split-\(UUID().uuidString)")
        folders.append(top)
        let root = top.appendingPathComponent("fukuoka")
        let sagaFolder = top.appendingPathComponent("fukuoka-saga")
        let kumamotoFolder = top.appendingPathComponent("fukuoka-kumamoto")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        // Decision 1413: files whole and of their kind (MapPackFileCheck),
        // each of its own size.
        let manifestText = """
        {"id":"fukuoka","files":{"basemap.pmtiles":{"bytes":200},"buildings.pmtiles":{"bytes":300},"road_levels.dat":{"bytes":400},"fukuoka-saga/basemap.pmtiles":{"bytes":500},"fukuoka-saga/buildings.pmtiles":{"bytes":600},"fukuoka-kumamoto/basemap.pmtiles":{"bytes":700}}}
        """
        let manifestData = Data(manifestText.utf8)
        try manifestData.write(to: root.appendingPathComponent("pack.json"))
        try MapPackFixtures.pmtiles(bytes: 200, fill: 1).write(to: root.appendingPathComponent("basemap.pmtiles"))
        try MapPackFixtures.pmtiles(bytes: 300, fill: 2).write(to: root.appendingPathComponent("buildings.pmtiles"))
        try MapPackFixtures.grid(bytes: 400, magic: "STRL", version: 2).write(to: root.appendingPathComponent("road_levels.dat"))

        // Missing base file still refuses the city.
        try FileManager.default.removeItem(at: root.appendingPathComponent("road_levels.dat"))
        XCTAssertEqual(MapPackDownloads.use(.fukuoka, root: root, bundled: nil), .incomplete("road_levels.dat"))
        try MapPackFixtures.grid(bytes: 400, magic: "STRL", version: 2).write(to: root.appendingPathComponent("road_levels.dat"))

        // Missing optional part folders DO NOT fail city readiness.
        XCTAssertNil(MapPackDownloads.use(.fukuoka, root: root, bundled: nil))
        let baseOnly = try XCTUnwrap(MapPack.current(.fukuoka))
        XCTAssertEqual(baseOnly.activeParts, [])
        XCTAssertEqual(baseOnly.baseMapFiles.count, 1)
        XCTAssertEqual(baseOnly.buildingsFiles.count, 1)

        // Even if a corrupt/partial Saga folder lies on disk, activeParts stays empty
        // and files(named:) ignores it.
        try FileManager.default.createDirectory(at: sagaFolder, withIntermediateDirectories: true)
        try MapPackFixtures.pmtiles(bytes: 500, fill: 9).write(to: sagaFolder.appendingPathComponent("basemap.pmtiles"))
        XCTAssertNil(MapPackDownloads.use(.fukuoka, root: root, bundled: nil))
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, [])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 1)

        // Complete Saga folder is excluded when listed in `removedParts`.
        try MapPackFixtures.pmtiles(bytes: 600, fill: 8).write(to: sagaFolder.appendingPathComponent("buildings.pmtiles"))
        XCTAssertNil(MapPackDownloads.use(.fukuoka, locators: [{ MapPack.place(of: $0, root: root) }], expected: manifestData, removedParts: ["fukuoka-saga"]))
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, [])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 1)

        // Activating Saga via `usePart` updates activeParts, increments changes, and posts statusChanged.
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        let kumamoto = MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto")
        XCTAssertEqual(saga.assetPackID, "mappack-fukuoka-saga")

        let changesBeforeSaga = MapPackDownloads.changes
        let addedSaga = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        XCTAssertNil(MapPackDownloads.usePart(saga, root: root, expected: manifestData))
        wait(for: [addedSaga], timeout: 1)
        XCTAssertEqual(MapPackDownloads.changes, changesBeforeSaga + 1)
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, ["fukuoka-saga"])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 2)
        XCTAssertEqual(MapPack.current(.fukuoka)?.buildingsFiles.count, 2)
        // Decision 1451: Saga taken again where it lay does not move changes.
        XCTAssertNil(MapPackDownloads.usePart(saga, root: root, expected: manifestData))
        XCTAssertEqual(MapPackDownloads.changes, changesBeforeSaga + 1)
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, ["fukuoka-saga"])

        // Kumamoto missing -> .incomplete; wrong size -> .differsFromBundled; expected == nil -> accepted (.earlier fallback).
        // Decision 1331: but not one cut to less than half its listed size.
        XCTAssertEqual(MapPackDownloads.usePart(kumamoto, root: root, expected: manifestData), .incomplete("fukuoka-kumamoto/basemap.pmtiles"))
        try FileManager.default.createDirectory(at: kumamotoFolder, withIntermediateDirectories: true)
        try MapPackFixtures.pmtiles(bytes: 300, fill: 4).write(to: kumamotoFolder.appendingPathComponent("basemap.pmtiles"))
        XCTAssertEqual(MapPackDownloads.usePart(kumamoto, root: root, expected: manifestData), .differsFromBundled)
        XCTAssertEqual(MapPackDownloads.usePart(kumamoto, root: root, expected: nil), .incomplete("fukuoka-kumamoto/basemap.pmtiles"))
        try MapPackFixtures.pmtiles(bytes: 400, fill: 4).write(to: kumamotoFolder.appendingPathComponent("basemap.pmtiles"))
        XCTAssertEqual(MapPackDownloads.usePart(kumamoto, root: root, expected: manifestData), .differsFromBundled)
        XCTAssertNil(MapPackDownloads.usePart(kumamoto, root: root, expected: nil))
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, ["fukuoka-saga", "fukuoka-kumamoto"])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 3)

        // Forgetting Saga removes ONLY Saga from activeParts and located files, leaving Kumamoto intact.
        let changesBeforeForget = MapPackDownloads.changes
        let forgotSaga = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        MapPackDownloads.forget(saga)
        wait(for: [forgotSaga], timeout: 1)
        XCTAssertEqual(MapPackDownloads.changes, changesBeforeForget + 1)
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, ["fukuoka-kumamoto"])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 2)
        XCTAssertEqual(MapPack.current(.fukuoka)?.buildingsFiles.count, 1)
    }

    /// Decision 1229: base/part size helpers match Japan's real `pack.json`,
    /// per-part progress/status/asker work independently, and `report(of:)`
    /// includes compact non-`notAsked` part summaries while preserving the
    /// `mappack-fukuoka <status>` prefix.
    func testBaseAndPartMegabytesAndPerPartDownloadState() throws {
        XCTAssertTrue(OverseasMap.fukuoka.supportsPartDownloads)
        XCTAssertFalse(OverseasMap.hongKong.supportsPartDownloads)
        XCTAssertFalse(OverseasMap.rovaniemi.supportsPartDownloads)
        XCTAssertEqual(OverseasMap.fukuoka.parts.map(\.folder), OverseasMap.fukuoka.partFolders)

        let japan = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)?.file("pack", "json"))
        let baseMB = try XCTUnwrap(MapPackDownloads.baseMegabytes(listedIn: japan))
        XCTAssertTrue((90 ... 110).contains(baseMB), "base pack ~97 MB, got \(baseMB)")
        var partSum = 0
        for folder in OverseasMap.fukuoka.partFolders {
            let mb = try XCTUnwrap(MapPackDownloads.partMegabytes(folder, listedIn: japan), folder)
            XCTAssertTrue((25 ... 60).contains(mb), "\(folder): \(mb) MB")
            partSum += mb
        }
        let totalMB = try XCTUnwrap(MapPackDownloads.megabytes(listedIn: japan))
        XCTAssertLessThanOrEqual(abs((baseMB + partSum) - totalMB), 5)
        XCTAssertNil(MapPackDownloads.partMegabytes("no-such-part", listedIn: japan))
        XCTAssertNil(MapPackDownloads.baseMegabytes(listedIn: Data("{}".utf8)))

        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        let kumamoto = MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto")
        MapPackDownloads.note(.fukuoka, .downloaded)
        MapPackDownloads.note(saga, .notAsked)
        MapPackDownloads.note(kumamoto, .notAsked)
        XCTAssertEqual(MapPackDownloads.report(of: [.fukuoka]), "mappack-fukuoka used")

        // Per-part asker & progress.
        final class PartRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var held: [MapPackPart] = []
            var list: [MapPackPart] { lock.withLock { held } }
            func add(_ part: MapPackPart) { lock.withLock { held.append(part) } }
        }
        let recorder = PartRecorder()
        MapPackDownloads.setPartAsker { part in recorder.add(part) }
        XCTAssertTrue(MapPackDownloads.ask(saga))
        XCTAssertEqual(recorder.list, [saga])

        MapPackDownloads.note(saga, .downloading)
        XCTAssertFalse(MapPackDownloads.ask(saga), "already downloading")
        MapPackDownloads.noteProgress(saga, 0.543)
        XCTAssertEqual(MapPackDownloads.percent(saga), 54)
        MapPackDownloads.restartProgress(saga)
        XCTAssertNil(MapPackDownloads.percent(saga))

        MapPackDownloads.note(saga, .downloaded)
        MapPackDownloads.note(kumamoto, .downloading)
        XCTAssertEqual(
            MapPackDownloads.report(of: [.fukuoka]),
            "mappack-fukuoka used [saga: used, kumamoto: downloading]"
        )

        MapPackDownloads.noteUpdateStillEarlier(kumamoto, true)
        MapPackDownloads.note(kumamoto, .earlier)
        XCTAssertTrue(MapPackDownloads.updateStillEarlier(kumamoto))
        XCTAssertEqual(
            MapPackDownloads.report(of: [.fukuoka]),
            "mappack-fukuoka used [saga: used, kumamoto: used: not the version the app lists (server still gave an earlier version after update)]"
        )
        MapPackDownloads.note(kumamoto, .removed)
        XCTAssertFalse(MapPackDownloads.updateStillEarlier(kumamoto))
        XCTAssertFalse(MapPackDownloads.ask(kumamoto), "removed by player")
    }

    /// Decision 1428: a PMTiles archive whose gzip root directory is one
    /// byte is damaged, and when that byte is the file's last, finding so
    /// reads nothing past the end (it stopped the app).
    func testAPMTilesRootDirectoryOfOneByteIsDamagedAndNotReadPastTheEnd() {
        let problem = "its root directory is shorter than a gzip header (cut short)"
        let sound = MapPackFixtures.pmtiles(bytes: 200)
        XCTAssertNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: sound))
        // The root directory the file's last byte, the tile data before it.
        var last = sound
        last[8] = 199
        last[16] = 1
        last[56] = 127
        last[64] = 72
        last[199] = 0x1F
        XCTAssertEqual(last.count, 200)
        XCTAssertEqual(MapPackFileCheck.problem(name: "basemap.pmtiles", data: last), problem)
        // One byte where it was, the byte after it another section's.
        var short = sound
        short[16] = 1
        XCTAssertEqual(MapPackFileCheck.problem(name: "basemap.pmtiles", data: short), problem)
    }
}
