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
        XCTAssertEqual(totalAudioBytes, 8_731_219)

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

    /// What a clip says, by its file's name without the check at its end: 台中
    /// of the High Speed Rail and 臺中 of the TRA are two files of one name.
    private static func spoken(_ clip: URL) -> String {
        String(clip.lastPathComponent.prefix(while: { $0 != "." }).split(separator: "_").dropLast().joined(separator: "_"))
    }

    /// Decision 2615: a station's English or Japanese name, as the game shows it
    /// in those languages, finds a clip that says what its Chinese name's does, in
    /// Taiwan and in Rovaniemi alike.
    func testEveryNameOfAStationInTheThreeLanguagesFindsTheSameClip() throws {
        struct StationNamesFile: Decodable {
            let systems: [String: [String: [String: String]]]
        }
        let library = try makeLibrary()
        let pack = HongKongRailwaysTests.pack(.rovaniemi)
        let maps: [(RailDiscoveryRegion, Data, [CabSpeechLanguage], Int)] = [
            (.taiwan, try BundledRealData.file("station_names", "json"), [.zhTW, .enUS], 546),
            (.rovaniemi, try XCTUnwrap(pack).file("station_names", "json"), [.fiFI, .enUS], 4),
        ]
        for (region, data, voices, count) in maps {
            let systems = try JSONDecoder().decode(StationNamesFile.self, from: data).systems
            XCTAssertEqual(systems.values.map(\.count).reduce(0, +), count, "\(region)")
            for (systemID, stations) in systems {
                let context = CabStationAudioContext(region: region, systemID: systemID)
                for (chinese, names) in stations {
                    for voice in voices {
                        let clip = try XCTUnwrap(library.audioURL(for: chinese, language: voice, context: context), "\(systemID) \(chinese)")
                        for language in ["en", "ja"] {
                            let name = try XCTUnwrap(names[language], "\(systemID) \(chinese) \(language)")
                            let found = library.audioURL(for: name, language: voice, context: context)
                            XCTAssertEqual(found.map(Self.spoken), Self.spoken(clip), "\(systemID) \(chinese): \(name), \(voice)")
                        }
                    }
                }
            }
        }
    }

    func testOverseasPackedBinaryLibrariesExtractReuseCacheAndMatchAll674Clips() throws {
        let cacheDir = try makeTempDirectory(prefix: "CabStationOverseasCache")
        let library = try makeLibrary(cacheDir: cacheDir)

        let expectations: [(region: RailDiscoveryRegion, city: OverseasMap, localLang: CabSpeechLanguage, count: Int, audioBytes: Int64)] = [
            (.kyushu, .fukuoka, .jaJP, 472, 4_155_853),
            // Decision 2297: Kansai's 272 stations (134 JR/Metro/Hankyu + 138 Hanshin/Kintetsu/Keihan/Nankai), in Japanese and English.
            (.kansai, .kansai, .jaJP, 544, 4_309_515),
            (.hongKong, .hongKong, .zhHK, 194, 1_360_286),
            (.rovaniemi, .rovaniemi, .fiFI, 8, 59_824),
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

            // Check every station resolves to pre-recorded audio across all five regions (decision 2297),
            // while still verifying spoken-name overrides for Kansai private-rail stations.
            let pack = try XCTUnwrap(HongKongRailwaysTests.pack(item.city))
            struct OverseasNamesFile: Decodable {
                let systems: [String: [String: [String: String]]]
            }
            let names = try JSONDecoder().decode(OverseasNamesFile.self, from: pack.file("station_names", "json"))
            let kansaiPrivateSystems: Set<String> = item.city == .kansai ? ["hanshin", "kintetsu", "keihan", "nankai"] : []
            let nonPrivate = Set(names.systems.filter { !kansaiPrivateSystems.contains($0.key) }.flatMap { $0.value.keys })
            var spokenChecked = Set<String>()
            for (systemID, stations) in names.systems {
                for (stationName, labels) in stations {
                    if kansaiPrivateSystems.contains(systemID), !nonPrivate.contains(stationName) {
                        spokenChecked.insert(stationName)
                        let ja = CabSpeechLanguage.jaJP.spokenName(stationName)
                        let en = CabSpeechLanguage.enUS.spokenName(stationName)
                        XCTAssertTrue(ja.contains { !$0.isASCII }, stationName)
                        XCTAssertTrue(!en.isEmpty && en.allSatisfy(\.isASCII), stationName)
                        for label in [try XCTUnwrap(labels["ja"]), try XCTUnwrap(labels["en"])] {
                            XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName(label), ja, stationName)
                            XCTAssertEqual(CabSpeechLanguage.enUS.spokenName(label), en, stationName)
                        }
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
            // Nankai's 39 (decision 1349) are all now pre-recorded in Kansai's pack (decision 2297).
            XCTAssertEqual(spokenChecked.count, item.city == .kansai ? 55 + 44 + 39 : 0)
        }

        // Verify cache reuse and automatic re-extraction if the cached file's size or content mismatches.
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
            "a cached clip whose hash matches must be reused without rewriting"
        )

        // Corrupt cached size -> automatically re-extracted to exact original bytes.
        try Data([0x00, 0x01]).write(to: hakataURL)
        let repairedURL = try XCTUnwrap(library.audioURL(for: "博多", language: .jaJP, context: hakataContext))
        XCTAssertEqual(try Data(contentsOf: repairedURL), originalData)

        // Decision 1827: one byte changed, the size the same -> extracted again.
        var sameSize = originalData
        sameSize[sameSize.count / 2] ^= 0xFF
        try sameSize.write(to: hakataURL)
        let restoredURL = try XCTUnwrap(library.audioURL(for: "博多", language: .jaJP, context: hakataContext))
        XCTAssertEqual(try Data(contentsOf: restoredURL), originalData)
    }

    // MARK: - Decision 1827: the cache is compared by content

    /// Two recordings of the same length, their hashes worked out outside
    /// the game (`sha256sum`).
    private static let firstClip = (data: Data("first recording of Hakata".utf8), sha256: "c54929dbbd5771aa70fd75d67295843e4d20dda7317e15aa70711c709900401f")
    private static let laterClip = (data: Data("later recording of Hakata".utf8), sha256: "ce275add3fb4d0124b8770bfd208a90fcb2d1fe2553109afecda5d70074a9ac7")
    private static let clipFile = "ja-JP/ja_hakata.m4a"

    /// A Kyushu pack of two clips: Hakata's as `binary` holds it and the
    /// index names it by `sha256`, and one never asked for.
    private func makeSmallPack(binary: Data, sha256: String) throws -> MapPack {
        let root = try makeTempDirectory(prefix: "CabStationSmallPack")
        func entry(_ key: String, file: String, offset: Int) -> String {
            #"{"stationKey":"\#(key)","language":"ja-JP","file":"\#(file)","writtenText":"\#(key)","aliases":[],"#
                + #""sizeBytes":\#(binary.count),"durationSec":1,"sha256":"\#(sha256)","offset":\#(offset),"length":\#(binary.count)}"#
        }
        let entries = [entry("博多", file: Self.clipFile, offset: 0), entry("天神", file: "ja-JP/ja_tenjin.m4a", offset: binary.count)]
        let index = #"{"version":1,"region":"fukuoka","storage":"packedBinary","entries":[\#(entries.joined(separator: ","))]}"#
        try Data(index.utf8).write(to: root.appendingPathComponent(CabStationAudioLibrary.overseasIndexFileName))
        try (binary + binary).write(to: root.appendingPathComponent(CabStationAudioLibrary.overseasBinaryFileName))
        return MapPack(root: root)
    }

    private func hakata(in pack: MapPack, cache: URL) -> URL? {
        CabStationAudioLibrary(mapPackProvider: { $0 == .fukuoka ? pack : nil }, cacheDirectory: cache)
            .audioURL(for: "博多", language: .jaJP, context: CabStationAudioContext(region: .kyushu))
    }

    private func keepClip(_ data: Data, in cache: URL) throws -> URL {
        let url = cache.appendingPathComponent(OverseasMap.fukuoka.packFolder).appendingPathComponent(Self.clipFile)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func files(under folder: URL) -> [String] {
        (FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? [])
            .filter { name in
                var isFolder: ObjCBool = false
                return FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path, isDirectory: &isFolder) && !isFolder.boolValue
            }
            .sorted()
    }

    /// The counterexample a comparison of sizes lets through: the pack's clip
    /// is recorded again, exactly as long as the one the device keeps.
    func testKeptClipOfTheSameSizeButOtherContentIsExtractedAgain() throws {
        XCTAssertEqual(Self.firstClip.data.count, Self.laterClip.data.count)
        let cache = try makeTempDirectory(prefix: "CabStationSameSize")

        let first = try XCTUnwrap(hakata(in: makeSmallPack(binary: Self.firstClip.data, sha256: Self.firstClip.sha256), cache: cache))
        XCTAssertEqual(try Data(contentsOf: first), Self.firstClip.data)

        let later = try XCTUnwrap(hakata(in: makeSmallPack(binary: Self.laterClip.data, sha256: Self.laterClip.sha256), cache: cache))
        XCTAssertEqual(later.standardizedFileURL, first.standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: later), Self.laterClip.data, "the clip of the pack before is out of date")
        XCTAssertEqual(files(under: cache).count, 1, "nothing half written is left")
    }

    /// A clip an earlier build kept (it wrote the same file and nothing
    /// beside it) is reused as it is, and no other clip is read ahead. The
    /// pack's binary is zeros here, so a clip taken from it would show.
    func testKeptClipWhoseHashMatchesIsReusedWithoutReadingThePack() throws {
        let cache = try makeTempDirectory(prefix: "CabStationEarlierBuild")
        let kept = try keepClip(Self.firstClip.data, in: cache)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: kept.path)
        let before = files(under: cache)

        let pack = try makeSmallPack(binary: Data(count: Self.firstClip.data.count), sha256: Self.firstClip.sha256)
        for _ in 0..<2 {
            let url = try XCTUnwrap(hakata(in: pack, cache: cache))
            XCTAssertEqual(url.standardizedFileURL, kept.standardizedFileURL)
        }
        XCTAssertEqual(try Data(contentsOf: kept), Self.firstClip.data)
        let written = try FileManager.default.attributesOfItem(atPath: kept.path)[.modificationDate] as? Date
        XCTAssertEqual(try XCTUnwrap(written).timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(files(under: cache), before)
    }

    /// An index and a binary that do not belong together: the clip is not
    /// played and not kept, so the system voice says the name.
    func testClipThatIsNotTheOneTheIndexNamesIsNeitherPlayedNorKept() throws {
        let cache = try makeTempDirectory(prefix: "CabStationMixedPack")
        let mixed = try makeSmallPack(binary: Self.firstClip.data, sha256: Self.laterClip.sha256)
        XCTAssertNil(hakata(in: mixed, cache: cache))
        XCTAssertEqual(files(under: cache), [])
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
