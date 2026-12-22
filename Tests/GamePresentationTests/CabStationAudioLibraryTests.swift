#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1240 (`PR-A0b`): verifies all 1,684 pre-synthesized station-name
/// `.m4a` clips across Taiwan (`Bundle.module`) and overseas MapPacks
/// (`fukuoka`, `hongkong`, `rovaniemi` packed binary extraction & caching),
/// 100% coverage of real railway stations, same-name homograph disambiguation,
/// cross-region isolation, and custom-station TTS fallback.
final class CabStationAudioLibraryTests: XCTestCase {
    private var tempDirectories: [URL] = []

    override func tearDown() {
        MapPackDownloads.forget(.hongKong)
        MapPackDownloads.forget(.fukuoka)
        MapPackDownloads.forget(.kansai)
        MapPackDownloads.forget(.rovaniemi)
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        super.tearDown()
    }

    private func makeTempDirectory(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    private func makeLibrary(cacheDir: URL? = nil) throws -> CabStationAudioLibrary {
        let cache = try cacheDir ?? makeTempDirectory(prefix: "CabStationCache")
        return CabStationAudioLibrary(
            mapPackProvider: { HongKongRailwaysTests.pack($0) },
            cacheDirectory: cache
        )
    }

    func testTaiwanBundleHas1034ValidM4AFilesAndCoversAllTaiwanStations() throws {
        let library = CabStationAudioLibrary.shared
        XCTAssertEqual(library.entryCount(for: .taiwan), 1_034)

        let entries = library.entries(for: .taiwan)
        XCTAssertEqual(entries.filter { $0.language == .zhTW }.count, 517)
        XCTAssertEqual(entries.filter { $0.language == .enUS }.count, 517)

        let taiwanRoot = try XCTUnwrap(
            CabAnnouncerAudio.resourceBundle.url(
                forResource: CabStationAudioLibrary.resourceRootDirectory,
                withExtension: nil
            )?.appendingPathComponent(CabStationAudioLibrary.taiwanSubdirectory, isDirectory: true)
        )

        var totalAudioBytes: Int64 = 0
        for entry in entries {
            let directURL = taiwanRoot.appendingPathComponent(entry.file)
            let data = try Data(contentsOf: directURL)
            XCTAssertEqual(Int64(data.count), entry.sizeBytes, entry.file)
            XCTAssertGreaterThan(data.count, 100, entry.file)
            XCTAssertEqual(String(data: data.subdata(in: 4..<8), encoding: .ascii), "ftyp", entry.file)
            totalAudioBytes += Int64(data.count)

            let context = CabStationAudioContext(
                region: .taiwan,
                systemID: entry.systems.first,
                stationCoordinates: entry.coordinate.map { [entry.writtenText: $0] } ?? [:]
            )
            XCTAssertTrue(
                library.hasEntry(for: entry.writtenText, language: entry.language, context: context),
                "missing lookup for \(entry.writtenText) (\(entry.language.bcp47))"
            )
            let resolvedURL = try XCTUnwrap(
                library.audioURL(for: entry.writtenText, language: entry.language, context: context),
                "missing audio URL for \(entry.writtenText)"
            )
            XCTAssertEqual(resolvedURL.lastPathComponent, directURL.lastPathComponent, entry.file)
        }
        XCTAssertEqual(totalAudioBytes, 8_605_519)

        // Verify 100% of stations in Taiwan's station_names.json resolve cleanly.
        let stationNamesData = try BundledRealData.file("station_names", "json")
        struct StationNamesFile: Decodable {
            let systems: [String: [String: [String: String]]]
        }
        let decoded = try JSONDecoder().decode(StationNamesFile.self, from: stationNamesData)
        for (systemID, stations) in decoded.systems {
            for (stationName, _) in stations {
                let context = CabStationAudioContext(region: .taiwan, systemID: systemID)
                XCTAssertNotNil(
                    library.audioURL(for: stationName, language: .zhTW, context: context),
                    "Taiwan zh-TW missing \(systemID) \(stationName)"
                )
                XCTAssertNotNil(
                    library.audioURL(for: stationName, language: .enUS, context: context),
                    "Taiwan en-US missing \(systemID) \(stationName)"
                )
            }
        }
    }

    func testOverseasPackedBinaryLibrariesExtractReuseCacheAndMatchAll674Clips() throws {
        let cacheDir = try makeTempDirectory(prefix: "CabStationOverseasCache")
        let library = try makeLibrary(cacheDir: cacheDir)

        let expectations: [(region: RailDiscoveryRegion, city: OverseasMap, localLang: CabSpeechLanguage, count: Int, audioBytes: Int64)] = [
            (.kyushu, .fukuoka, .jaJP, 472, 4_493_387),
            // Decision 1303: Kansai's 134 stations (99 initial + 35 Hanwa/Kanku), in Japanese and English.
            (.kansai, .kansai, .jaJP, 268, 2_147_677),
            (.hongKong, .hongKong, .zhHK, 194, 1_510_593),
            (.rovaniemi, .rovaniemi, .fiFI, 8, 57_617),
        ]

        for item in expectations {
            XCTAssertEqual(library.entryCount(for: item.region), item.count, "\(item.region)")
            let entries = library.entries(for: item.region)
            XCTAssertEqual(entries.filter { $0.language == item.localLang }.count, item.count / 2)
            XCTAssertEqual(entries.filter { $0.language == .enUS }.count, item.count / 2)

            var regionBytes: Int64 = 0
            for entry in entries {
                let context = CabStationAudioContext(
                    region: item.region,
                    systemID: entry.systems.first,
                    stationCoordinates: entry.coordinate.map { [entry.writtenText: $0] } ?? [:]
                )
                let extractedURL = try XCTUnwrap(
                    library.audioURL(for: entry.writtenText, language: entry.language, context: context),
                    "failed to extract \(item.region)/\(entry.file)"
                )
                XCTAssertEqual(extractedURL.lastPathComponent, URL(fileURLWithPath: entry.file).lastPathComponent, entry.file)
                XCTAssertTrue(
                    extractedURL.standardizedFileURL.path.hasPrefix(cacheDir.appendingPathComponent(item.city.packFolder).standardizedFileURL.path),
                    "expected cache path under \(item.city.packFolder), got \(extractedURL.path)"
                )
                let data = try Data(contentsOf: extractedURL)
                XCTAssertEqual(Int64(data.count), entry.sizeBytes, entry.file)
                XCTAssertEqual(String(data: data.subdata(in: 4..<8), encoding: .ascii), "ftyp", entry.file)
                regionBytes += Int64(data.count)
            }
            XCTAssertEqual(regionBytes, item.audioBytes, "\(item.region)")

            // Check every station, including spoken forms for names added after the recorded pack.
            let pack = try XCTUnwrap(HongKongRailwaysTests.pack(item.city))
            struct OverseasNamesFile: Decodable {
                let systems: [String: [String: [String: String]]]
            }
            let names = try JSONDecoder().decode(OverseasNamesFile.self, from: pack.file("station_names", "json"))
            let newSystems: Set<String> = item.city == .kansai ? ["hanshin", "kintetsu", "keihan", "nankai"] : []
            let recorded = Set(names.systems.filter { !newSystems.contains($0.key) }.flatMap { $0.value.keys })
            var spoken = Set<String>()
            for (systemID, stations) in names.systems {
                for (stationName, labels) in stations {
                    if newSystems.contains(systemID), !recorded.contains(stationName) {
                        spoken.insert(stationName)
                        let ja = CabSpeechLanguage.jaJP.spokenName(stationName)
                        let en = CabSpeechLanguage.enUS.spokenName(stationName)
                        XCTAssertTrue(ja.contains { !$0.isASCII }, stationName)
                        XCTAssertTrue(!en.isEmpty && en.allSatisfy(\.isASCII), stationName)
                        for label in [try XCTUnwrap(labels["ja"]), try XCTUnwrap(labels["en"])] {
                            XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName(label), ja, stationName)
                            XCTAssertEqual(CabSpeechLanguage.enUS.spokenName(label), en, stationName)
                        }
                        continue
                    }
                    let context = CabStationAudioContext(region: item.region, systemID: systemID)
                    XCTAssertNotNil(
                        library.audioURL(for: stationName, language: item.localLang, context: context),
                        "\(item.region) \(item.localLang.bcp47) missing \(systemID) \(stationName)"
                    )
                    XCTAssertNotNil(
                        library.audioURL(for: stationName, language: .enUS, context: context),
                        "\(item.region) en-US missing \(systemID) \(stationName)"
                    )
                }
            }
            // Hanshin's and Kintetsu's 55 (decision 1333), Keihan's 44 and
            // Nankai's 39 (decision 1349).
            XCTAssertEqual(spoken.count, item.city == .kansai ? 55 + 44 + 39 : 0)
        }

        // Verify cache reuse and automatic re-extraction if cached file size mismatches.
        let hakataContext = CabStationAudioContext(region: .kyushu, systemID: "fksubway")
        let hakataURL = try XCTUnwrap(library.audioURL(for: "博多", language: .jaJP, context: hakataContext))
        let originalData = try Data(contentsOf: hakataURL)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: hakataURL.path)
        let reusedURL = try XCTUnwrap(library.audioURL(for: "博多", language: .jaJP, context: hakataContext))
        XCTAssertEqual(reusedURL, hakataURL)
        let reusedAttrs = try FileManager.default.attributesOfItem(atPath: reusedURL.path)
        XCTAssertEqual(
            (reusedAttrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0,
            1_700_000_000,
            accuracy: 1.0,
            "a cached clip that is still the pack's must be reused without rewriting"
        )

        // Corrupt cached size -> automatically re-extracted to exact original bytes.
        try Data([0x00, 0x01]).write(to: hakataURL)
        let repairedURL = try XCTUnwrap(library.audioURL(for: "博多", language: .jaJP, context: hakataContext))
        XCTAssertEqual(try Data(contentsOf: repairedURL), originalData)
    }

    // MARK: - Decision 1827: the cache is checked by content

    /// The counterexample a size check lets through: as many bytes, not the
    /// same ones.
    func testACachedClipOfTheSameSizeButOtherBytesIsExtractedAgain() throws {
        let library = try makeLibrary()
        let context = CabStationAudioContext(region: .hongKong)
        let url = try XCTUnwrap(library.audioURL(for: "金鐘", language: .zhHK, context: context))
        let original = try Data(contentsOf: url)

        var stale = original
        stale[stale.count / 2] ^= 0xff
        XCTAssertEqual(stale.count, original.count)
        XCTAssertNotEqual(stale, original)
        try stale.write(to: url)

        let again = try XCTUnwrap(library.audioURL(for: "金鐘", language: .zhHK, context: context))
        XCTAssertEqual(again, url)
        XCTAssertEqual(try Data(contentsOf: again), original)
    }

    /// A clip re-recorded to the same length arrives in a new pack: it
    /// replaces the cached one, and the clip that did not change is kept.
    func testANewPackReplacesOnlyTheClipsWhoseContentChanged() throws {
        let cacheDir = try makeTempDirectory(prefix: "CabStationUpdatedPack")
        let (oldA, newA, sameB) = (Data("first take".utf8), Data("other take".utf8), Data("unchanged".utf8))
        XCTAssertEqual(oldA.count, newA.count)
        let context = CabStationAudioContext(region: .hongKong)

        let before = try makePack(clips: ["甲": oldA, "乙": sameB])
        let first = CabStationAudioLibrary(mapPackProvider: { _ in before }, cacheDirectory: cacheDir)
        let urlA = try XCTUnwrap(first.audioURL(for: "甲", language: .zhHK, context: context))
        let urlB = try XCTUnwrap(first.audioURL(for: "乙", language: .zhHK, context: context))
        XCTAssertEqual(try Data(contentsOf: urlA), oldA)
        try backdate(urlA)
        try backdate(urlB)

        // The app opened again with the new pack and the cache of the old.
        let after = try makePack(clips: ["甲": newA, "乙": sameB])
        let second = CabStationAudioLibrary(mapPackProvider: { _ in after }, cacheDirectory: cacheDir)
        XCTAssertEqual(second.audioURL(for: "甲", language: .zhHK, context: context), urlA)
        XCTAssertEqual(second.audioURL(for: "乙", language: .zhHK, context: context), urlB)
        XCTAssertEqual(try Data(contentsOf: urlA), newA)
        XCTAssertFalse(try isBackdated(urlA), "the changed clip is written again")
        XCTAssertEqual(try Data(contentsOf: urlB), sameB)
        XCTAssertTrue(try isBackdated(urlB), "the unchanged clip is not")
    }

    /// Clips an earlier build cached have nothing beside them that says what
    /// they are: they are checked against the pack's index where they lie,
    /// so an update extracts none of them again and adds no file.
    func testClipsCachedByAnEarlierBuildAreKept() throws {
        let cacheDir = try makeTempDirectory(prefix: "CabStationEarlierCache")
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let binary = try Data(contentsOf: pack.url(of: CabStationAudioLibrary.overseasBinaryFileName))
        struct Index: Decodable {
            struct Entry: Decodable {
                let writtenText: String
                let language: CabSpeechLanguage
                let file: String
                let offset: Int
                let length: Int
            }
            let entries: [Entry]
        }
        let index = try JSONDecoder().decode(
            Index.self, from: Data(contentsOf: pack.url(of: CabStationAudioLibrary.overseasIndexFileName))
        )
        let earlier = index.entries.filter { $0.language == .zhHK }.prefix(20)
        XCTAssertEqual(earlier.count, 20)
        let regionDir = cacheDir.appendingPathComponent(OverseasMap.hongKong.packFolder)
        for entry in earlier {
            let url = regionDir.appendingPathComponent(entry.file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try binary.subdata(in: entry.offset..<entry.offset + entry.length).write(to: url)
            try backdate(url)
        }
        let filesBefore = try FileManager.default.subpathsOfDirectory(atPath: cacheDir.path).sorted()

        let library = try makeLibrary(cacheDir: cacheDir)
        for entry in earlier {
            let url = try XCTUnwrap(library.audioURL(
                for: entry.writtenText, language: .zhHK, context: CabStationAudioContext(region: .hongKong)
            ), entry.writtenText)
            XCTAssertTrue(try isBackdated(url), "\(entry.file) was written again")
        }
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: cacheDir.path).sorted(), filesBefore)
    }

    /// A pack whose audio is not what its index says gives no clip (the
    /// station is spoken by the system voice) and leaves the cache alone.
    func testAPackWhoseAudioDoesNotMatchItsIndexIsNotCached() throws {
        let cacheDir = try makeTempDirectory(prefix: "CabStationDamagedPack")
        let pack = try makePack(clips: ["甲": Data("as indexed".utf8)], binary: Data("not at all".utf8))
        let library = CabStationAudioLibrary(mapPackProvider: { _ in pack }, cacheDirectory: cacheDir)
        let context = CabStationAudioContext(region: .hongKong)
        XCTAssertTrue(library.hasEntry(for: "甲", language: .zhHK, context: context))
        XCTAssertNil(library.audioURL(for: "甲", language: .zhHK, context: context))
        let files = try FileManager.default.subpathsOfDirectory(atPath: cacheDir.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".m4a") || $0.hasSuffix(".tmp") }, [])
    }

    /// FIPS 180-4's examples, and the lengths where the padding takes another
    /// block (digests from Python's `hashlib`).
    func testSHA256MatchesKnownDigests() {
        let known: [(message: Data, digest: String)] = [
            (Data(), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            (Data("abc".utf8), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            (
                Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8),
                "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
            ),
            (Data(repeating: 0x61, count: 55), "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"),
            (Data(repeating: 0x61, count: 56), "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a"),
            (Data(repeating: 0x61, count: 63), "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34"),
            (Data(repeating: 0x61, count: 64), "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"),
            (Data(repeating: 0x61, count: 119), "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb"),
            (Data(repeating: 0x61, count: 120), "2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c"),
        ]
        for (message, digest) in known {
            XCTAssertEqual(CabStationAudioSHA256.hexDigest(of: message), digest, "\(message.count) bytes")
            XCTAssertTrue(CabStationAudioSHA256.matches(message, hexDigest: digest.uppercased()))
        }
        // A slice's indices do not start at 0.
        XCTAssertEqual(CabStationAudioSHA256.hexDigest(of: Data("xxabc".utf8).dropFirst(2)), known[1].digest)
    }

    /// A Hong Kong pack of made-up clips, `binary` in place of their bytes
    /// when given.
    private func makePack(clips: [String: Data], binary: Data? = nil) throws -> MapPack {
        let root = try makeTempDirectory(prefix: "CabStationPack")
        var packed = Data()
        var entries: [[String: Any]] = []
        for (name, clip) in clips.sorted(by: { $0.key < $1.key }) {
            entries.append([
                "stationKey": name, "language": CabSpeechLanguage.zhHK.rawValue, "file": "zh-HK/\(name).m4a",
                "writtenText": name, "aliases": [String](), "sizeBytes": clip.count, "durationSec": 1.0,
                "sha256": CabStationAudioSHA256.hexDigest(of: clip), "offset": packed.count, "length": clip.count,
            ])
            packed.append(clip)
        }
        let index: [String: Any] = ["version": 1, "region": "hongkong", "storage": "packed", "entries": entries]
        try JSONSerialization.data(withJSONObject: index)
            .write(to: root.appendingPathComponent(CabStationAudioLibrary.overseasIndexFileName))
        try (binary ?? packed).write(to: root.appendingPathComponent(CabStationAudioLibrary.overseasBinaryFileName))
        return MapPack(root: root)
    }

    private static let longAgo = Date(timeIntervalSince1970: 1_700_000_000)

    private func backdate(_ url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: Self.longAgo], ofItemAtPath: url.path)
    }

    private func isBackdated(_ url: URL) throws -> Bool {
        let date = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        return abs(try XCTUnwrap(date).timeIntervalSince(Self.longAgo)) < 1
    }

    func testHomographDisambiguationAcrossSystemsAndCoordinates() throws {
        let library = try makeLibrary()

        // 1. Taiwan `市政府`: Taipei Metro (mrt/trtc) vs Taichung Metro (tmrt)
        for taipeiSys in ["mrt", "trtc"] {
            let ctx = CabStationAudioContext(region: .taiwan, systemID: taipeiSys)
            XCTAssertEqual(
                library.audioURL(for: "市政府", language: .zhTW, context: ctx)?.lastPathComponent,
                "tw_taipei_city_hall_154c04.m4a"
            )
            XCTAssertEqual(
                library.audioURL(for: "市政府", language: .enUS, context: ctx)?.lastPathComponent,
                "en_taipei_city_hall_154c04.m4a"
            )
        }
        let tmrtCtx = CabStationAudioContext(region: .taiwan, systemID: "tmrt")
        XCTAssertEqual(
            library.audioURL(for: "市政府", language: .zhTW, context: tmrtCtx)?.lastPathComponent,
            "tw_taichung_city_hall_70bb68.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "市政府", language: .enUS, context: tmrtCtx)?.lastPathComponent,
            "en_taichung_city_hall_70bb68.m4a"
        )
        // Coordinate-only disambiguation on custom line without systemID:
        let taipeiCoordCtx = CabStationAudioContext(
            region: .taiwan,
            stationCoordinates: ["市政府": CabStationAudioContext.Coordinate(latitude: 25.0412, longitude: 121.5657)]
        )
        XCTAssertEqual(
            library.audioURL(for: "市政府", language: .enUS, context: taipeiCoordCtx)?.lastPathComponent,
            "en_taipei_city_hall_154c04.m4a"
        )
        let taichungCoordCtx = CabStationAudioContext(
            region: .taiwan,
            stationCoordinates: ["市政府": CabStationAudioContext.Coordinate(latitude: 24.1620, longitude: 120.6490)]
        )
        XCTAssertEqual(
            library.audioURL(for: "市政府", language: .enUS, context: taichungCoordCtx)?.lastPathComponent,
            "en_taichung_city_hall_70bb68.m4a"
        )

        // 2. Taiwan `美術館`: Kaohsiung LRT (krtc) vs TRA (tra / tra_sched), plus `臺鐵美術館`
        let krtcCtx = CabStationAudioContext(region: .taiwan, systemID: "krtc")
        XCTAssertEqual(
            library.audioURL(for: "美術館", language: .zhTW, context: krtcCtx)?.lastPathComponent,
            "tw_kaohsiung_museum_of_fine_arts_54a694.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "美術館", language: .enUS, context: krtcCtx)?.lastPathComponent,
            "en_kaohsiung_museum_of_fine_arts_54a694.m4a"
        )
        for traSys in ["tra", "tra_sched"] {
            let ctx = CabStationAudioContext(region: .taiwan, systemID: traSys)
            XCTAssertEqual(
                library.audioURL(for: "美術館", language: .zhTW, context: ctx)?.lastPathComponent,
                "tw_museum_of_fine_arts_be1075.m4a"
            )
            XCTAssertEqual(
                library.audioURL(for: "美術館", language: .enUS, context: ctx)?.lastPathComponent,
                "en_museum_of_fine_arts_be1075.m4a"
            )
        }
        XCTAssertEqual(
            library.audioURL(for: "臺鐵美術館", language: .enUS, context: krtcCtx)?.lastPathComponent,
            "en_tra_museum_of_fine_arts_59c961.m4a"
        )

        // 3. Kyushu `別府`: Fukuoka City Subway (Befu) vs JR Kyushu (Beppu)
        let fkCtx = CabStationAudioContext(region: .kyushu, systemID: "fksubway")
        XCTAssertEqual(
            library.audioURL(for: "別府", language: .jaJP, context: fkCtx)?.lastPathComponent,
            "ja_befu_c47700.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "別府", language: .enUS, context: fkCtx)?.lastPathComponent,
            "en_befu_c47700.m4a"
        )
        let jrCtx = CabStationAudioContext(region: .kyushu, systemID: "jrkyushu")
        XCTAssertEqual(
            library.audioURL(for: "別府", language: .jaJP, context: jrCtx)?.lastPathComponent,
            "ja_beppu_54d8ef.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "別府", language: .enUS, context: jrCtx)?.lastPathComponent,
            "en_beppu_54d8ef.m4a"
        )
        let beppuCoordCtx = CabStationAudioContext(
            region: .kyushu,
            stationCoordinates: ["別府": CabStationAudioContext.Coordinate(latitude: 33.2799, longitude: 131.5005)]
        )
        XCTAssertEqual(
            library.audioURL(for: "別府", language: .jaJP, context: beppuCoordCtx)?.lastPathComponent,
            "ja_beppu_54d8ef.m4a"
        )

        // 4. Exact station-key specificity (`左營` vs `左營(舊城)`, `台北` vs `臺北`, HK `茘`/`荔`)
        XCTAssertEqual(
            library.audioURL(for: "左營", language: .zhTW, context: CabStationAudioContext(region: .taiwan))?.lastPathComponent,
            "tw_zuoying_b1d690.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "左營(舊城)", language: .zhTW, context: CabStationAudioContext(region: .taiwan))?.lastPathComponent,
            "tw_zuoying_c45b90.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "台北", language: .zhTW, context: CabStationAudioContext(region: .taiwan))?.lastPathComponent,
            "tw_taipei_8008e5.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "臺北", language: .zhTW, context: CabStationAudioContext(region: .taiwan))?.lastPathComponent,
            "tw_taipei_139097.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "茘景", language: .zhHK, context: CabStationAudioContext(region: .hongKong))?.lastPathComponent,
            "hk_lai_king_cf3386.m4a"
        )
        XCTAssertEqual(
            library.audioURL(for: "荔景", language: .zhHK, context: CabStationAudioContext(region: .hongKong))?.lastPathComponent,
            "hk_lai_king_cf3386.m4a"
        )
    }

    func testRegionIsolationCustomStationFallbackAndDynamicMapPackReload() throws {
        let library = try makeLibrary()

        // Cross-region isolation: Hong Kong / Kyushu / Rovaniemi stations must not resolve on Taiwan.
        let taiwanCtx = CabStationAudioContext(region: .taiwan)
        XCTAssertNil(library.audioURL(for: "Central", language: .enUS, context: taiwanCtx))
        XCTAssertNil(library.audioURL(for: "University", language: .enUS, context: taiwanCtx))
        XCTAssertNil(library.audioURL(for: "Hakata", language: .enUS, context: taiwanCtx))
        XCTAssertNil(library.audioURL(for: "Rovaniemi", language: .enUS, context: taiwanCtx))
        XCTAssertNil(library.audioURL(for: "博多", language: .jaJP, context: taiwanCtx))

        // Player-custom or blank station names return nil (falling back to ranked system TTS).
        for custom in ["風鈴谷", "望海鎮", "EndStation", "", "   \n"] {
            for region: RailDiscoveryRegion? in [.taiwan, .kyushu, .hongKong, .rovaniemi, nil] {
                for lang in CabSpeechLanguage.allCases {
                    XCTAssertNil(
                        library.audioURL(for: custom, language: lang, context: CabStationAudioContext(region: region)),
                        "\(custom) unexpectedly resolved in \(String(describing: region)) \(lang.bcp47)"
                    )
                }
            }
        }

        // Dynamic MapPackDownloads reload & Decision 819 scattered file locations:
        let cacheDir = try makeTempDirectory(prefix: "CabStationDynamicCache")
        let dynamicLibrary = CabStationAudioLibrary(
            mapPackProvider: { MapPack.current($0) },
            cacheDirectory: cacheDir
        )
        let hkCtx = CabStationAudioContext(region: .hongKong)
        // Tests process carries no bundled Hong Kong pack -> nil before download arrives.
        XCTAssertNil(dynamicLibrary.audioURL(for: "金鐘", language: .zhHK, context: hkCtx))

        let downloadedDir = try makeTempDirectory(prefix: "DownloadedHK")
        let hkSource = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let hkCopy = downloadedDir.appendingPathComponent("hongkong")
        try FileManager.default.copyItem(at: hkSource.root, to: hkCopy)
        XCTAssertNil(MapPackDownloads.use(.hongKong, root: hkCopy, bundled: nil))

        let admiraltyURL = try XCTUnwrap(dynamicLibrary.audioURL(for: "金鐘", language: .zhHK, context: hkCtx))
        XCTAssertEqual(admiraltyURL.lastPathComponent, "hk_admiralty_28c471.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: admiraltyURL.path))

        // Decision 819 scattered `locatedFiles`: index & binary located outside pack root.
        let scatteredDir = try makeTempDirectory(prefix: "ScatteredHK")
        let scatteredIndex = scatteredDir.appendingPathComponent("custom_index.json")
        let scatteredBin = scatteredDir.appendingPathComponent("custom_audio.bin")
        try FileManager.default.copyItem(at: hkSource.url(of: CabStationAudioLibrary.overseasIndexFileName), to: scatteredIndex)
        try FileManager.default.copyItem(at: hkSource.url(of: CabStationAudioLibrary.overseasBinaryFileName), to: scatteredBin)
        let scatteredPack = MapPack(
            root: try makeTempDirectory(prefix: "EmptyRoot"),
            files: [
                CabStationAudioLibrary.overseasIndexFileName: scatteredIndex,
                CabStationAudioLibrary.overseasBinaryFileName: scatteredBin,
            ]
        )
        let scatteredLibrary = CabStationAudioLibrary(
            mapPackProvider: { $0 == .hongKong ? scatteredPack : nil },
            cacheDirectory: try makeTempDirectory(prefix: "ScatteredCache")
        )
        let centralURL = try XCTUnwrap(scatteredLibrary.audioURL(for: "中環", language: .zhHK, context: hkCtx))
        XCTAssertEqual(centralURL.lastPathComponent, "hk_central_3511aa.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: centralURL.path))
    }

#if canImport(AVFoundation)
    func testRepresentativeStationClipsAcrossAllFourRegionsDecodeToPABusFormat() throws {
        let library = try makeLibrary()
        let targetFormat = try XCTUnwrap(
            AVAudioFormat(standardFormatWithSampleRate: CabPAFilterSpec.busSampleRateHz, channels: 2)
        )
        let samples: [(name: String, lang: CabSpeechLanguage, ctx: CabStationAudioContext)] = [
            ("桃園", .zhTW, CabStationAudioContext(region: .taiwan)),
            ("桃園", .enUS, CabStationAudioContext(region: .taiwan)),
            ("市政府", .zhTW, CabStationAudioContext(region: .taiwan, systemID: "trtc")),
            ("市政府", .zhTW, CabStationAudioContext(region: .taiwan, systemID: "tmrt")),
            ("博多", .jaJP, CabStationAudioContext(region: .kyushu)),
            ("博多", .enUS, CabStationAudioContext(region: .kyushu)),
            ("別府", .enUS, CabStationAudioContext(region: .kyushu, systemID: "fksubway")),
            ("別府", .enUS, CabStationAudioContext(region: .kyushu, systemID: "jrkyushu")),
            ("金鐘", .zhHK, CabStationAudioContext(region: .hongKong)),
            ("金鐘", .enUS, CabStationAudioContext(region: .hongKong)),
            ("Rovaniemi", .fiFI, CabStationAudioContext(region: .rovaniemi)),
            ("Kemijärvi", .enUS, CabStationAudioContext(region: .rovaniemi)),
        ]

        for sample in samples {
            let url = try XCTUnwrap(library.audioURL(for: sample.name, language: sample.lang, context: sample.ctx))
            let file = try AVAudioFile(forReading: url)
            XCTAssertGreaterThan(file.length, 0)
            XCTAssertEqual(file.processingFormat.sampleRate, 24_000, accuracy: 1.0)
            XCTAssertEqual(file.processingFormat.channelCount, 1)

            let sourceFrames = AVAudioFrameCount(file.length)
            let sourceBuffer = try XCTUnwrap(
                AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: sourceFrames)
            )
            try file.read(into: sourceBuffer)
            let converter = try XCTUnwrap(AVAudioConverter(from: file.processingFormat, to: targetFormat))
            converter.channelMap = [0, 0]
            let estimated = AVAudioFrameCount(ceil(Double(sourceBuffer.frameLength) * 2.0)) + 512
            let outputBuffer = try XCTUnwrap(
                AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: estimated)
            )
            var supplied = false
            var conversionError: NSError?
            let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
                if supplied {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return sourceBuffer
            }
            XCTAssertNil(conversionError)
            XCTAssertNotEqual(status, .error)
            XCTAssertGreaterThan(outputBuffer.frameLength, 0)
        }
    }
#endif
}
