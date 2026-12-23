import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1413 (App Store 1.0 B05/B06/P02/P03): a map pack's file at its
/// listed size is read only when it is whole and of its kind
/// (``MapPackFileCheck``); a damaged one is refused, listed for a clean
/// retry whose failures stay retryable; and the downloads' waiting line
/// passes on through cancels and failures without asking twice.
final class MapPackIntegrityAndQueueTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() {
        for city in OverseasMap.allCases {
            MapPackDownloads.forget(city)
            for part in city.parts { MapPackDownloads.forget(part) }
        }
        MapPackDownloads.setAsker(nil)
        MapPackDownloads.setPartAsker(nil)
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        super.tearDown()
    }

    private func folder(_ name: String) throws -> URL {
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("mappack-1413-\(UUID().uuidString)")
        folders.append(top)
        let folder = top.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func packsFolder() -> URL {
        BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("MapPacks")
    }

    /// A copy of the real Hong Kong pack, as the download leaves it.
    private func hongKongCopy() throws -> URL {
        let target = try folder("unused").deletingLastPathComponent().appendingPathComponent("hongkong")
        try FileManager.default.copyItem(at: Self.packsFolder().appendingPathComponent("hongkong"), to: target)
        return target
    }

    /// `url`'s bytes from `start` (a fraction of its length) to its end
    /// set to zeros: cut short and padded to its size, as an interrupted
    /// write leaves it.
    private func zeroTail(_ url: URL, from start: Double) throws {
        var data = try Data(contentsOf: url)
        let from = Int(Double(data.count) * start)
        data.replaceSubrange(from ..< data.count, with: Data(count: data.count - from))
        try data.write(to: url)
        MapPackFileCheck.forget(url)
    }

    // MARK: - Every real pack's file passes

    /// No false alarm: every file every real pack lists (4 cities and
    /// their 12 prefectures) is sound, so a good download is never
    /// refused.
    func testEveryFileOfTheRealPacksIsSound() throws {
        let packs = Self.packsFolder()
        var checked = 0
        for city in OverseasMap.allCases {
            let root = packs.appendingPathComponent(city.packFolder)
            guard let manifest = try? Data(contentsOf: root.appendingPathComponent("pack.json")) else { continue }
            for name in MapPackDownloads.listedFileSizes(in: manifest).keys.sorted() {
                let url = MapPack.place(of: name, root: root)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                XCTAssertNil(MapPackFileCheck.problem(name: name, at: url), "\(city.packFolder) \(name)")
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 130, "the 139 files the packs list")
    }

    /// Decision 1792: every shipped map pack's `pack.json` must match the exact
    /// disk byte size of every listed file (including prefecture part folders),
    /// have a top-level `bytes` equal to their sum, leave no unlisted file on
    /// disk, and pass `MapPackDownloads.use` / `usePart` with zero refusals.
    /// Guards against editing a pack file (e.g. `station_names.json`) without
    /// updating `pack.json`, which made Release iOS refuse downloads with
    /// `.incomplete(...)`.
    func testEveryShippedMapPackManifestMatchesDiskBytesAndPassesUse() throws {
        struct ShippedManifest: Decodable {
            struct Entry: Decodable {
                let bytes: Int64
            }

            let id: String
            let bytes: Int64
            let files: [String: Entry]
        }

        let packs = Self.packsFolder()
        let fileManager = FileManager.default
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) {
            let root = packs.appendingPathComponent(city.packFolder)
            let manifestURL = root.appendingPathComponent("pack.json")
            let manifestData = try Data(contentsOf: manifestURL)
            let manifest = try JSONDecoder().decode(ShippedManifest.self, from: manifestData)
            XCTAssertEqual(manifest.id, city.packFolder, "\(city.packFolder)/pack.json id mismatch")
            XCTAssertFalse(manifest.files.isEmpty, "\(city.packFolder)/pack.json lists no files")

            var listedSum: Int64 = 0
            var listedPaths: Set<String> = []
            for (name, entry) in manifest.files.sorted(by: { $0.key < $1.key }) {
                let url = MapPack.place(of: name, root: root)
                XCTAssertTrue(
                    fileManager.fileExists(atPath: url.path),
                    "\(city.packFolder)/pack.json lists \(name), but the file is missing on disk"
                )
                let attributes = try fileManager.attributesOfItem(atPath: url.path)
                let diskBytes = try XCTUnwrap(
                    (attributes[.size] as? NSNumber)?.int64Value,
                    "\(city.packFolder) \(name): unreadable size"
                )
                XCTAssertEqual(
                    entry.bytes,
                    diskBytes,
                    "\(city.packFolder)/pack.json lists \(name) as \(entry.bytes) B, but disk file is \(diskBytes) B"
                )
                listedSum += entry.bytes
                listedPaths.insert(url.resolvingSymlinksInPath().standardizedFileURL.path)
            }
            XCTAssertEqual(
                manifest.bytes,
                listedSum,
                "\(city.packFolder)/pack.json top-level bytes \(manifest.bytes) != sum of listed files \(listedSum)"
            )

            // Every regular file in the city folder and its part folders (other
            // than `pack.json` itself) must be listed in `pack.json`.
            let manifestPath = manifestURL.resolvingSymlinksInPath().standardizedFileURL.path
            for folderName in [city.packFolder] + city.partFolders {
                let folder = packs.appendingPathComponent(folderName)
                var isDir: ObjCBool = false
                XCTAssertTrue(
                    fileManager.fileExists(atPath: folder.path, isDirectory: &isDir) && isDir.boolValue,
                    "\(city.packFolder): expected folder \(folderName) on disk"
                )
                let walker = try XCTUnwrap(
                    fileManager.enumerator(
                        at: folder,
                        includingPropertiesForKeys: [.isRegularFileKey],
                        options: []
                    ),
                    "\(folderName): failed to enumerate directory"
                )
                for case let url as URL in walker {
                    let values = try url.resourceValues(forKeys: [.isRegularFileKey])
                    guard values.isRegularFile == true else { continue }
                    let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
                    if resolved == manifestPath { continue }
                    XCTAssertTrue(
                        listedPaths.contains(resolved),
                        "\(city.packFolder): disk file \(folderName)/\(url.lastPathComponent) is not listed in pack.json"
                    )
                }
            }

            // Direct `use` and `usePart` verification against the shipped manifest.
            let locator: MapPackDownloads.Locator = { MapPack.place(of: $0, root: root) }
            let cityRefusal = MapPackDownloads.use(city, locators: [locator], expected: manifestData)
            XCTAssertNil(
                cityRefusal,
                "\(city.packFolder): MapPackDownloads.use refused with \(String(describing: cityRefusal)) (\(MapPackDownloads.clue(city) ?? ""))"
            )
            XCTAssertEqual(MapPackDownloads.damagedFiles(city), [], "\(city.packFolder): damaged files")
            if city.supportsPartDownloads {
                XCTAssertEqual(
                    MapPack.current(city)?.activeParts,
                    Set(city.partFolders),
                    "\(city.packFolder): expected all part folders active after use"
                )
            }
            for part in city.parts {
                let partRefusal = MapPackDownloads.usePart(part, locators: [locator], expected: manifestData)
                XCTAssertNil(
                    partRefusal,
                    "\(part.folder): MapPackDownloads.usePart refused with \(String(describing: partRefusal)) (\(MapPackDownloads.clue(part) ?? ""))"
                )
                XCTAssertEqual(MapPackDownloads.damagedFiles(part), [], "\(part.folder): damaged files")
            }
            MapPackDownloads.forget(city)
        }
    }

    // MARK: - Each kind of file, sound and damaged at the same size

    func testAJSONFileCutShortOrZeroedAtItsSizeIsDamaged() {
        let sound = MapPackFixtures.json(bytes: 200)
        XCTAssertEqual(sound.count, 200)
        XCTAssertNil(MapPackFileCheck.problem(name: "hkmtr.json", data: sound))
        XCTAssertNil(MapPackFileCheck.problem(name: "track_lines.geojson", data: Data("[1, 2]".utf8)))
        var zeroed = sound
        zeroed.replaceSubrange(120 ..< 200, with: Data(count: 80))
        XCTAssertEqual(zeroed.count, sound.count, "same size")
        XCTAssertNotNil(MapPackFileCheck.problem(name: "hkmtr.json", data: zeroed))
        var overwritten = sound
        overwritten.replaceSubrange(50 ..< 60, with: Data(repeating: 0x7B, count: 10))
        XCTAssertNotNil(MapPackFileCheck.problem(name: "hkmtr.json", data: overwritten))
        XCTAssertNotNil(MapPackFileCheck.problem(name: "hkmtr.json", data: Data(#""a string""#.utf8)), "not an object or a list")
        XCTAssertNotNil(MapPackFileCheck.problem(name: "hkmtr.json", data: Data()), "empty")
    }

    func testAPMTilesArchiveCutShortOrZeroedIsDamaged() {
        let sound = MapPackFixtures.pmtiles(bytes: 400)
        XCTAssertNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: sound))
        // Cut short (its tile data runs past its end).
        XCTAssertNotNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: sound.prefix(300)))
        // Same size, its last tile zeroed.
        var zeroed = sound
        zeroed.replaceSubrange(300 ..< 400, with: Data(count: 100))
        XCTAssertNotNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: zeroed))
        // Same size, its header zeroed: all zeros.
        XCTAssertNotNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: Data(count: 400)))
        // Same size, its root directory overwritten.
        var overwritten = sound
        overwritten[127] = 0
        XCTAssertNotNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: overwritten))
        // A section whose length points past the end.
        var stretched = sound
        stretched[64] = 0xFF
        XCTAssertNotNil(MapPackFileCheck.problem(name: "basemap.pmtiles", data: stretched))
    }

    func testAGridFileCutShortOrZeroedIsDamaged() {
        for (magic, version) in [("TWHG", 1), ("TWLC", 1), ("HKRL", 1), ("STRL", 2)] {
            let sound = MapPackFixtures.grid(bytes: 300, magic: magic, version: version)
            XCTAssertEqual(sound.count, 300)
            XCTAssertNil(MapPackFileCheck.problem(name: "heights.dat", data: sound), magic)
            var zeroed = sound
            zeroed.replaceSubrange(200 ..< 300, with: Data(count: 100))
            XCTAssertNotNil(MapPackFileCheck.problem(name: "heights.dat", data: zeroed), "\(magic): its last row zeroed")
            XCTAssertNotNil(MapPackFileCheck.problem(name: "heights.dat", data: sound.prefix(250)), "\(magic): cut short")
        }
        XCTAssertNotNil(MapPackFileCheck.problem(name: "road_levels.dat", data: MapPackFixtures.grid(bytes: 300, magic: "STRL", version: 1)), "another version")
        XCTAssertNotNil(MapPackFileCheck.problem(name: "road_levels.dat", data: Data(count: 300)), "all zeros")
        var random = Data(count: 300)
        for index in random.indices { random[index] = UInt8(truncatingIfNeeded: index &* 131 &+ 7) }
        XCTAssertNotNil(MapPackFileCheck.problem(name: "road_levels.dat", data: random), "garbage")
    }

    func testAStationAudioFileCutShortOrZeroedIsDamaged() {
        let sound = MapPackFixtures.audio(bytes: 400)
        XCTAssertNil(MapPackFileCheck.problem(name: "cab_stations.bin", data: sound))
        var zeroed = sound
        zeroed.replaceSubrange(200 ..< 400, with: Data(count: 200))
        XCTAssertNotNil(MapPackFileCheck.problem(name: "cab_stations.bin", data: zeroed), "its second clip zeroed")
        XCTAssertNotNil(MapPackFileCheck.problem(name: "cab_stations.bin", data: sound.prefix(390)), "cut short")
        XCTAssertNotNil(MapPackFileCheck.problem(name: "cab_stations.bin", data: Data(count: 400)), "all zeros")
    }

    func testAFileOfAnotherKindIsDamagedOnlyWhenZeroed() {
        XCTAssertNil(MapPackFileCheck.problem(name: "notes.txt", data: Data("hello".utf8)))
        XCTAssertNotNil(MapPackFileCheck.problem(name: "notes.txt", data: Data(count: 500)))
    }

    /// A file's answer is kept while it is unchanged, and found again once
    /// it changes (size or date) or is forgotten.
    func testTheAnswerFollowsTheFile() throws {
        let file = try folder("kept").appendingPathComponent("water.json")
        try MapPackFixtures.json(bytes: 100).write(to: file)
        XCTAssertNil(MapPackFileCheck.problem(name: "water.json", at: file))
        try Data(count: 100).write(to: file)
        MapPackFileCheck.forget(file)
        XCTAssertNotNil(MapPackFileCheck.problem(name: "water.json", at: file))
        XCTAssertEqual(MapPackFileCheck.problem(name: "water.json", at: file.appendingPathExtension("gone")), "unreadable")
    }

    // MARK: - A damaged download is not read

    /// B06: the real Hong Kong pack with one file cut short and padded to
    /// its size is refused, not read; the problem report names it; mended,
    /// it is read.
    func testARealPackWithAFileDamagedAtItsSizeIsRefused() throws {
        let root = try hongKongCopy()
        let manifest = try Data(contentsOf: root.appendingPathComponent("pack.json"))
        for name in ["hkmtr.json", "heights.dat", "basemap.pmtiles", "cab_stations.bin"] {
            let file = root.appendingPathComponent(name)
            let original = try Data(contentsOf: file)
            try zeroTail(file, from: 0.5)
            XCTAssertEqual(try Data(contentsOf: file).count, original.count, "\(name): same size")
            XCTAssertEqual(MapPackDownloads.use(.hongKong, root: root, bundled: nil), .damaged(name))
            XCTAssertNil(MapPackDownloads.pack(.hongKong), "\(name): not read")
            XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong).map(\.lastPathComponent), [name])
            XCTAssertTrue(MapPackDownloads.clue(.hongKong)?.contains("damaged: \(name)") == true, MapPackDownloads.clue(.hongKong) ?? "")
            // Held against the app's own `pack.json`, too.
            XCTAssertEqual(
                MapPackDownloads.use(.hongKong, locators: [{ MapPack.place(of: $0, root: root) }], expected: manifest),
                .damaged(name)
            )
            try original.write(to: file)
            MapPackFileCheck.forget(file)
            XCTAssertNil(MapPackDownloads.use(.hongKong, root: root, bundled: nil), "\(name): mended")
            XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong), [])
            MapPackDownloads.forget(.hongKong)
        }
        // The settings and a problem report say it cannot be used.
        MapPackDownloads.note(.hongKong, .refused(.damaged("hkmtr.json")))
        XCTAssertEqual(MapPackStatus.refused(.damaged("hkmtr.json")).text(in: .english, carried: false), "Couldn't use the download")
        XCTAssertEqual(MapPackChoices.offer(.hongKong, status: .refused(.damaged("hkmtr.json")), carried: false, playing: false), .download)
        XCTAssertEqual(MapPackChoices.launchStep(refusal: .damaged("hkmtr.json"), wanted: false, onDevice: false), .fetch)
        XCTAssertTrue(MapPackDownloads.report(of: [.hongKong])?.contains("not used: damaged") == true)
    }

    /// A damaged copy at an earlier place does not shadow a sound one at a
    /// later place (the app's own copy, decision 819's locators): the sound
    /// one is read, and the damaged one is kept for the clean retry.
    func testADamagedCopyDoesNotShadowASoundOne() throws {
        let sound = try hongKongCopy()
        let damaged = try folder("hongkong")
        try FileManager.default.copyItem(at: sound.appendingPathComponent("pack.json"), to: damaged.appendingPathComponent("pack.json"))
        try FileManager.default.copyItem(at: sound.appendingPathComponent("water.json"), to: damaged.appendingPathComponent("water.json"))
        try zeroTail(damaged.appendingPathComponent("water.json"), from: 0.9)
        let locators: [MapPackDownloads.Locator] = [
            { MapPack.place(of: $0, root: damaged) },
            { MapPack.place(of: $0, root: sound) },
        ]
        XCTAssertNil(MapPackDownloads.use(.hongKong, locators: locators, expected: nil))
        XCTAssertEqual(MapPack.current(.hongKong)?.url(of: "water.json").standardizedFileURL, sound.appendingPathComponent("water.json").standardizedFileURL)
        XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong).map(\.standardizedFileURL), [damaged.appendingPathComponent("water.json").standardizedFileURL])
    }

    /// A prefecture whose file is damaged is refused by itself, left out
    /// of the city's map at the city's look, and not taken as an earlier
    /// version either (the audit's `expected: nil` path).
    func testADamagedPrefectureIsLeftOutAndRefused() throws {
        let fixture = try MapPackFixtures.fukuoka(in: folder("fukuoka"))
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        XCTAssertNil(MapPackDownloads.use(.fukuoka, root: fixture.root, bundled: nil))
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, ["fukuoka-saga"])

        let sagaMap = fixture.saga.appendingPathComponent("basemap.pmtiles")
        try zeroTail(sagaMap, from: 0.7)
        XCTAssertEqual(MapPackDownloads.usePart(saga, root: fixture.root, expected: fixture.manifest), .damaged("fukuoka-saga/basemap.pmtiles"))
        XCTAssertEqual(MapPackDownloads.usePart(saga, root: fixture.root, expected: nil), .damaged("fukuoka-saga/basemap.pmtiles"), "nor as an earlier version")
        XCTAssertEqual(MapPackDownloads.damagedFiles(saga).map(\.lastPathComponent), ["basemap.pmtiles"])
        XCTAssertTrue(MapPackDownloads.clue(saga)?.hasPrefix("damaged: fukuoka-saga/basemap.pmtiles") == true)

        // The city's next look leaves the damaged prefecture out, though it
        // was taken before.
        XCTAssertNil(MapPackDownloads.use(.fukuoka, root: fixture.root, bundled: nil))
        XCTAssertEqual(MapPack.current(.fukuoka)?.activeParts, [])
        XCTAssertEqual(MapPack.current(.fukuoka)?.baseMapFiles.count, 1)
        XCTAssertEqual(MapPackDownloads.damagedFiles(saga).map(\.lastPathComponent), ["basemap.pmtiles"])

        // An earlier version's file, sound and of at least half the size,
        // is still taken without the app's `pack.json` (decision 1331).
        try MapPackFixtures.pmtiles(bytes: 400, fill: 5).write(to: sagaMap)
        MapPackFileCheck.forget(sagaMap)
        XCTAssertEqual(MapPackDownloads.usePart(saga, root: fixture.root, expected: fixture.manifest), .differsFromBundled)
        XCTAssertNil(MapPackDownloads.usePart(saga, root: fixture.root, expected: nil))
        XCTAssertEqual(MapPackDownloads.damagedFiles(saga), [])
    }

    // MARK: - The clean retry

    /// P03: the damaged files in the app's own folder are removed for a
    /// fresh copy; one that will not go stays listed and is said in the
    /// report, so a retry tries it again; one in the system's download is
    /// left to fetching the pack whole.
    func testTheCleanRetryRemovesOnlyTheAppsCopiesAndKeepsFailuresRetryable() throws {
        let system = try hongKongCopy()
        let copies = try folder("hongkong")
        for name in ["pack.json", "hkmtr.json", "water.json"] {
            try FileManager.default.copyItem(at: system.appendingPathComponent(name), to: copies.appendingPathComponent(name))
        }
        try zeroTail(copies.appendingPathComponent("hkmtr.json"), from: 0.5)
        try zeroTail(copies.appendingPathComponent("water.json"), from: 0.5)
        try zeroTail(system.appendingPathComponent("water.json"), from: 0.5)
        let locators: [MapPackDownloads.Locator] = [
            { MapPack.place(of: $0, root: copies) },
            { MapPack.place(of: $0, root: system) },
        ]
        XCTAssertEqual(MapPackDownloads.use(.hongKong, locators: locators, expected: nil), .damaged("water.json"))
        XCTAssertEqual(Set(MapPackDownloads.damagedFiles(.hongKong).map(\.lastPathComponent)), ["hkmtr.json", "water.json"])
        XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong).count, 3, "both copies of water.json and the app's hkmtr.json")

        // The first try: hkmtr.json will not go.
        let stuck = copies.appendingPathComponent("hkmtr.json").standardizedFileURL
        let first = MapPackDownloads.removeDamagedFiles(.hongKong, within: [copies]) { url in
            if url.standardizedFileURL == stuck { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: url)
        }
        XCTAssertFalse(first.isComplete)
        XCTAssertEqual(first.failed.map(\.lastPathComponent), ["hkmtr.json"])
        XCTAssertEqual(first.removed.map(\.lastPathComponent), ["water.json"])
        XCTAssertEqual(first.notOwned.map(\.standardizedFileURL), [system.appendingPathComponent("water.json").standardizedFileURL])
        XCTAssertTrue(FileManager.default.fileExists(atPath: stuck.path), "not taken for gone")
        XCTAssertFalse(FileManager.default.fileExists(atPath: copies.appendingPathComponent("water.json").path))
        XCTAssertTrue(MapPackDownloads.clue(.hongKong)?.contains("could not remove 1 damaged file(s), retry") == true)
        XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong).count, 2, "the stuck one and the system's stay listed")

        // A remover that says nothing and leaves the file failed too.
        let silent = MapPackDownloads.removeDamagedFiles(.hongKong, within: [copies]) { _ in }
        XCTAssertEqual(silent.failed.map(\.lastPathComponent), ["hkmtr.json"])

        // The retry: it goes.
        let second = MapPackDownloads.removeDamagedFiles(.hongKong, within: [copies])
        XCTAssertTrue(second.isComplete)
        XCTAssertEqual(second.removed.map(\.lastPathComponent), ["hkmtr.json"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stuck.path))
        XCTAssertEqual(MapPackDownloads.damagedFiles(.hongKong).map(\.lastPathComponent), ["water.json"], "the system's, for a whole fetch")
    }

    // MARK: - The waiting line (B05, P02)

    /// A, B and C asked at once; B cancelled while it waits; A fails and
    /// gives its turn back: C runs, B never does, and nothing waits twice.
    func testACancelledWaiterIsSkippedAndAFailureGivesTheTurnOn() {
        var queue = MapPackDownloadQueue<String>()
        XCTAssertTrue(queue.ask("A"))
        XCTAssertFalse(queue.ask("B"))
        XCTAssertFalse(queue.ask("C"))
        XCTAssertFalse(queue.ask("C"), "asked again")
        XCTAssertFalse(queue.ask("B"), "asked again")
        XCTAssertEqual(queue.waiting, ["B", "C"])
        XCTAssertTrue(queue.cancel("B"))
        XCTAssertEqual(queue.position(of: "C"), 0)
        // A's try failed: its turn is given back however it ended.
        XCTAssertEqual(queue.finish("A"), "C")
        XCTAssertEqual(queue.running, "C")
        XCTAssertEqual(queue.waiting, [])
        // A tries again after its pause: it waits behind C, once.
        XCTAssertFalse(queue.ask("A"))
        XCTAssertFalse(queue.ask("A"))
        XCTAssertEqual(queue.waiting, ["A"])
        // A finish of one that does not run moves nothing.
        XCTAssertNil(queue.finish("B"))
        XCTAssertNil(queue.finish("A"))
        XCTAssertEqual(queue.running, "C")
        XCTAssertEqual(queue.finish("C"), "A")
        XCTAssertNil(queue.finish("A"))
        XCTAssertNil(queue.running)
    }

    /// The line with a map and its prefectures: the map removed while
    /// its prefectures wait takes them out (the app's cancel of a city
    /// does), and the next map runs.
    func testAMapsPrefecturesLeaveTheLineWithIt() {
        let kansai = OverseasMap.kansai
        var queue = MapPackDownloadQueue<String>()
        XCTAssertTrue(queue.ask("hongkong"))
        XCTAssertFalse(queue.ask(kansai.packFolder))
        for folder in kansai.partFolders { XCTAssertFalse(queue.ask(folder)) }
        XCTAssertFalse(queue.ask("rovaniemi"))
        XCTAssertTrue(queue.cancel(kansai.packFolder))
        for folder in kansai.partFolders { XCTAssertTrue(queue.cancel(folder)) }
        XCTAssertEqual(queue.waiting, ["rovaniemi"])
        XCTAssertEqual(queue.finish("hongkong"), "rovaniemi")
    }

    /// A prefecture of a map the player removed is not asked for by itself
    /// (opening a save there, buying land there): asking would fetch the
    /// removed map again. The map's own prefectures stand as not asked for
    /// then, as the app leaves them.
    func testAPrefectureOfARemovedMapIsNotAskedForByItself() {
        let asked = Asked()
        MapPackDownloads.setPartAsker { asked.add($0.folder) }
        MapPackDownloads.setAsker { asked.add($0.packFolder) }
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        MapPackDownloads.note(.fukuoka, .removed)
        MapPackDownloads.note(saga, .notAsked)
        XCTAssertFalse(MapPackDownloads.ask(.fukuoka))
        XCTAssertFalse(MapPackDownloads.ask(saga))
        XCTAssertEqual(asked.all, [])
        // Downloaded again in the settings, its prefectures are asked for.
        MapPackDownloads.note(.fukuoka, .downloading)
        XCTAssertTrue(MapPackDownloads.ask(saga))
        XCTAssertEqual(asked.all, ["fukuoka-saga"])
        // A prefecture the player removed is not asked for either.
        MapPackDownloads.note(saga, .removed)
        XCTAssertFalse(MapPackDownloads.ask(saga))
        // One refused as damaged is asked for again (a clean fetch).
        MapPackDownloads.note(saga, .refused(.damaged("fukuoka-saga/basemap.pmtiles")))
        XCTAssertTrue(MapPackDownloads.ask(saga))
        XCTAssertEqual(asked.all, ["fukuoka-saga", "fukuoka-saga"])
    }

    /// The waiting mark follows the status: only a download waits, and one
    /// that ends (fails, is refused, is cancelled) no longer says it waits.
    func testTheWaitingMarkEndsWithTheDownload() {
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        MapPackDownloads.noteQueued(.kansai, true)
        XCTAssertFalse(MapPackDownloads.isQueued(.kansai), "not downloading")
        MapPackDownloads.note(.kansai, .downloading)
        MapPackDownloads.note(saga, .downloading)
        MapPackDownloads.noteQueued(.kansai, true)
        MapPackDownloads.noteQueued(saga, true)
        XCTAssertTrue(MapPackDownloads.isQueued(.kansai))
        XCTAssertTrue(MapPackDownloads.report(of: [.kansai, .fukuoka])?.contains("(queued)") == true)
        MapPackDownloads.note(.kansai, .failed("stalled: no progress for 60 s at 1%"))
        MapPackDownloads.note(saga, .notAsked)
        XCTAssertFalse(MapPackDownloads.isQueued(.kansai))
        XCTAssertFalse(MapPackDownloads.isQueued(saga))
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: MapPackDownloads.status(.kansai), carried: false, playing: false), .retry)
    }

    /// P03: a removal that did not all go is said in the problem report, not
    /// taken for removed; once it goes, the mark is gone.
    func testARemovalThatDidNotAllGoIsReported() {
        let saga = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        MapPackDownloads.note(.fukuoka, .removed)
        MapPackDownloads.note(saga, .failed("remove: NSCocoaErrorDomain (513)"))
        MapPackDownloads.noteRemoval(.fukuoka, failed: true)
        MapPackDownloads.noteRemoval(saga, failed: true)
        let report = MapPackDownloads.report(of: [.fukuoka]) ?? ""
        XCTAssertTrue(report.contains("removed by the player (removal did not all go)"), report)
        XCTAssertTrue(report.contains("(removal failed)"), report)
        MapPackDownloads.noteRemoval(.fukuoka, failed: false)
        MapPackDownloads.noteRemoval(saga, failed: false)
        XCTAssertFalse(MapPackDownloads.report(of: [.fukuoka])?.contains("removal") == true)
    }
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []

    func add(_ name: String) {
        lock.lock()
        asked.append(name)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }
}

/// Decision 1413: small files of each kind the map packs hold, whole and
/// of an exact size, for the tests.
enum MapPackFixtures {
    /// A JSON object padded with spaces to `bytes`.
    static func json(bytes: Int) -> Data {
        var text = #"{"stations":[1,2,3],"name":"test"}"#
        text += String(repeating: " ", count: max(0, bytes - text.utf8.count))
        return Data(text.utf8)
    }

    private static func appendLittle(_ data: inout Data, _ value: UInt64, _ size: Int) {
        for byte in 0 ..< size { data.append(UInt8(truncatingIfNeeded: value >> (8 * UInt64(byte)))) }
    }

    /// A PMTiles v3 archive of `bytes` (at least 130): a gzip-marked root
    /// directory of two bytes and tile data to its end, of `fill`.
    static func pmtiles(bytes: Int, fill: UInt8 = 7) -> Data {
        precondition(bytes >= 130)
        var data = Data("PMTiles".utf8)
        data.append(3)
        appendLittle(&data, 127, 8) // root directory
        appendLittle(&data, 2, 8)
        appendLittle(&data, 129, 8) // metadata
        appendLittle(&data, 0, 8)
        appendLittle(&data, 129, 8) // leaf directories
        appendLittle(&data, 0, 8)
        appendLittle(&data, 129, 8) // tile data
        appendLittle(&data, UInt64(bytes - 129), 8)
        data.append(Data(count: 96 - data.count)) // tile counts
        data.append(contentsOf: [1, 2, 2, 1, 0, 14]) // clustered, compressions, type, zooms
        data.append(Data(count: 127 - data.count))
        data.append(contentsOf: [0x1F, 0x8B])
        data.append(Data(repeating: fill, count: bytes - 129))
        return data
    }

    /// A grid in the heights file's form of `bytes` (at least 49): one row
    /// of `bytes - 48` heights rising by a metre.
    static func grid(bytes: Int, magic: String = "TWHG", version: Int = 1) -> Data {
        precondition(bytes >= 49)
        let columns = bytes - 48
        var data = Data(magic.utf8)
        appendLittle(&data, UInt64(version), 2)
        appendLittle(&data, 0, 2)
        appendLittle(&data, (25.0).bitPattern, 8)
        appendLittle(&data, (121.0).bitPattern, 8)
        appendLittle(&data, (0.001).bitPattern, 8)
        appendLittle(&data, 1, 4)
        appendLittle(&data, UInt64(columns), 4)
        appendLittle(&data, 0, 4)
        appendLittle(&data, UInt64(columns), 4)
        data.append(Data(repeating: 2, count: columns))
        return data
    }

    /// Two audio clips' boxes (`ftyp`, `mdat` each) filling `bytes` (at
    /// least 64), as station names' audio is laid end to end.
    static func audio(bytes: Int) -> Data {
        precondition(bytes >= 64)
        func box(_ type: String, _ size: Int) -> Data {
            var data = Data()
            for byte in (0 ..< 4).reversed() { data.append(UInt8(truncatingIfNeeded: size >> (8 * byte))) }
            data.append(contentsOf: type.utf8)
            data.append(Data(repeating: 0x41, count: size - 8))
            return data
        }
        let half = bytes / 2
        return box("ftyp", 16) + box("mdat", half - 16) + box("ftyp", 16) + box("mdat", bytes - half - 16)
    }

    /// A Fukuoka pack with one prefecture (Saga) whole: its folders and
    /// its `pack.json`.
    static func fukuoka(in root: URL) throws -> (root: URL, saga: URL, manifest: Data) {
        let saga = root.deletingLastPathComponent().appendingPathComponent("fukuoka-saga")
        try FileManager.default.createDirectory(at: saga, withIntermediateDirectories: true)
        let files: [(String, Data)] = [
            ("basemap.pmtiles", pmtiles(bytes: 300)),
            ("road_levels.dat", grid(bytes: 200, magic: "STRL", version: 2)),
            ("water.json", json(bytes: 120)),
            ("fukuoka-saga/basemap.pmtiles", pmtiles(bytes: 500)),
            ("fukuoka-saga/buildings.pmtiles", pmtiles(bytes: 260, fill: 9)),
        ]
        let listed = files.map { #""\#($0.0)":{"bytes":\#($0.1.count)}"# }.joined(separator: ",")
        let manifest = Data(#"{"id":"fukuoka","files":{\#(listed)}}"#.utf8)
        try manifest.write(to: root.appendingPathComponent("pack.json"))
        for (name, data) in files {
            try data.write(to: MapPack.place(of: name, root: root))
        }
        return (root, saga, manifest)
    }
}
