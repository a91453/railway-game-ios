import Foundation
@testable import GamePresentation
import XCTest

final class MapPackStorageAdvisorTests: XCTestCase {
    private typealias Advisor = MapPackStorageAdvisor
    private typealias Pack = Advisor.Pack
    private let gib: Int64 = 1_073_741_824

    private func summary(
        _ packs: [Pack] = [], taiwan: Int64 = 200_000_000, free: Int64 = 4_294_967_296,
        playing: OverseasMap? = nil, language: DisplayLanguage = .english
    ) -> Advisor.ViewData {
        Advisor.summary(
            taiwanBytes: taiwan, packs: packs, playing: playing,
            device: DeviceStorageSnapshot(freeBytes: free, appContainerBytes: 0, network: .offline, isLowPowerMode: false),
            language: language
        )
    }

    func testTierBoundariesAndDisplayUnits() {
        let cases: [(Int64, String, String)] = [
            (2 * gib - 1, "Limited", "1.07 GB"),
            (2 * gib, "Standard", "3.22 GB"),
            (8 * gib, "Standard", "3.22 GB"),
            (8 * gib + 1, "Ample", "6.44 GB"),
        ]
        for (free, tier, quota) in cases {
            let data = summary(free: free)
            XCTAssertEqual(data.tier, "Device space · \(tier)")
            XCTAssertEqual(data.usage, "200 MB / \(quota)")
            XCTAssertEqual(data.hint, .healthy)
            XCTAssertNil(data.cleanupHint)
        }
        XCTAssertEqual(summary(free: gib, language: .traditionalChinese).tier, "裝置空間 · 吃緊")
        XCTAssertEqual(summary(free: 2 * gib, language: .traditionalChinese).tier, "裝置空間 · 標準")
        XCTAssertEqual(summary(free: 9 * gib, language: .traditionalChinese).tier, "裝置空間 · 充裕")
        XCTAssertEqual(summary(taiwan: gib / 2, free: gib).fraction, 0.5)
        XCTAssertEqual(summary(taiwan: 0).fraction, 0)
        XCTAssertEqual(summary(taiwan: 2 * gib, free: gib).fraction, 1)
        XCTAssertEqual(Advisor.capacity(1), "<1 MB")
        XCTAssertEqual(Advisor.capacity(0), "0 MB")
    }

    func testOnlyActivePartsCountAndSizesCannotOverflow() {
        let files: [String: Int64] = ["base": 10, "a/grid": 15, "a/tiles": 25, "b/tiles": 50]
        XCTAssertEqual(Advisor.listedBytes(files, activeParts: []), 10)
        XCTAssertEqual(Advisor.listedBytes(files, activeParts: ["a"]), 50)
        XCTAssertEqual(Advisor.listedBytes(files, activeParts: nil), 100)
        XCTAssertEqual(Advisor.listedBytes(["a": .max, "b": 1, "c": -5], activeParts: nil), .max)
    }

    func testRegionMappingAndActiveSaveBinding() throws {
        let mappings: [(OverseasMap, MapPackRegion)] = [
            (.hongKong, .hongKong), (.rovaniemi, .finland), (.fukuoka, .fukuoka), (.kansai, .jpKansai),
        ]
        for (city, region) in mappings {
            let packs = [Pack(city: city, status: .downloaded, bytes: gib)]
            let records = Advisor.records(taiwanBytes: 123, packs: packs, playing: city)
            XCTAssertEqual(records.map(\.region), [.taiwan, region])
            XCTAssertTrue(try XCTUnwrap(records.last).isBoundToSave)
            XCTAssertTrue(OfflineMapCacheBudgetEngine.planEviction(
                neededBytes: gib, installed: records, activeRegion: nil
            ).candidates.isEmpty)
            let data = summary(packs, free: 1, playing: city)
            XCTAssertEqual(data.hint, .lowDeviceSpace)
            XCTAssertNil(data.cleanupHint)
        }
        let refused = Pack(city: .kansai, status: .refused(.damaged("file")), bytes: 10)
        XCTAssertNil(summary([refused], playing: .kansai).cleanupHint)
    }

    func testCarriedAndBusyPacksCountWithoutOfferingRemoval() {
        let packs = [
            Pack(city: .hongKong, status: .bundled, bytes: 10_000_000, carried: true),
            Pack(city: .rovaniemi, status: .downloading, bytes: 20_000_000),
            Pack(city: .fukuoka, status: .downloaded, bytes: 30_000_000, partDownloading: true),
            Pack(city: .kansai, status: .notAsked, bytes: 90_000_000),
        ]
        let data = summary(packs, free: 0)
        XCTAssertEqual(data.usage, "260 MB / 1.07 GB")
        XCTAssertNil(data.cleanupHint)
        for status in [MapPackStatus.removed, .notAsked, .bundled, .failed("offline"), .downloading] {
            XCTAssertEqual(summary([Pack(city: .hongKong, status: status, bytes: 0)]), summary())
        }
    }

    func testDamagedThenPartialBeforeOptionalRemovalAndLowSpaceWins() throws {
        let packs = [
            Pack(city: .kansai, status: .downloaded, bytes: 80_000_000),
            Pack(city: .fukuoka, status: .refused(.incomplete("file")), bytes: 20_000_000),
            Pack(city: .hongKong, status: .refused(.damaged("file")), bytes: 10_000_000),
        ]
        let data = summary(packs)
        XCTAssertEqual(data.hint, .brokenPacksFound)
        let advice = try XCTUnwrap(data.cleanupHint)
        XCTAssertEqual(advice, "Hong Kong (10 MB) · Download Again\nJapan · Kyushu (20 MB) · Download Again")
        XCTAssertEqual(summary(Array(packs.reversed())), data)
        let low = summary(packs, free: gib - 1)
        XCTAssertEqual(low.hint, .lowDeviceSpace)
        XCTAssertTrue(try XCTUnwrap(low.cleanupHint).hasSuffix("Remove Japan · Kansai below to free about 80 MB."))
        let unknown = summary([Pack(city: .hongKong, status: .refused(.incomplete("file")), bytes: 0)])
        XCTAssertEqual(unknown.hint, .brokenPacksFound)
        XCTAssertEqual(unknown.cleanupHint, "Hong Kong · Download Again")
    }

    func testEvictionStopsAtTargetAndOmitsPlayingMap() {
        let packs = [
            Pack(city: .hongKong, status: .downloaded, bytes: 200_000_000, lastAccessSeconds: 30),
            Pack(city: .kansai, status: .earlier, bytes: 400_000_000, lastAccessSeconds: 10),
            Pack(city: .fukuoka, status: .downloaded, bytes: 300_000_000, lastAccessSeconds: 20),
        ]
        let data = summary(packs, free: gib, playing: .kansai)
        XCTAssertEqual(data.hint, .cleanupSuggested)
        XCTAssertEqual(data.fraction, 1)
        XCTAssertEqual(data.cleanupHint, """
            Remove Japan · Kyushu below to free about 300 MB.
            Remove Hong Kong below to free about 200 MB.
            """)
        let first = "Remove Japan · Kansai below to free about 400 MB."
        XCTAssertEqual(summary(packs, free: gib).cleanupHint, first)
        XCTAssertEqual(summary(packs).cleanupHint, "If needed, remove Japan · Kansai below to free about 400 MB.")
    }

    func testEachLanguageHasItsOwnTitleTierHintAndAction() throws {
        let packs = [Pack(city: .fukuoka, status: .downloaded, bytes: 50_000_000)]
        let languages: [(DisplayLanguage, StorageHintLanguage, String, String, String)] = [
            (.english, .english, "Offline map storage", "Limited", "Remove Japan · Kyushu"),
            (.traditionalChinese, .traditionalChinese, "離線地圖儲存空間", "吃緊", "在下方刪除日本・九州地圖"),
            (.japanese, .japanese, "オフライン地図のストレージ", "少なめ", "日本・九州の地図を削除"),
        ]
        for (language, hintLanguage, title, tier, action) in languages {
            let low = summary(packs, free: 0, language: language)
            XCTAssertEqual(Advisor.title(in: language), title)
            XCTAssertTrue(low.tier.contains(tier))
            XCTAssertEqual(low.hintText, StorageHint.lowDeviceSpace.text(hintLanguage))
            XCTAssertTrue(try XCTUnwrap(low.cleanupHint).contains(action))
            XCTAssertEqual(summary(language: language).hintText, StorageHint.healthy.text(hintLanguage))
            XCTAssertFalse(Advisor.unavailable(in: language).isEmpty)
            if language != .english {
                XCTAssertNotEqual(Advisor.unavailable(in: language), Advisor.unavailable(in: .english))
                for free in [gib, 2 * gib, 9 * gib] {
                    XCTAssertNotEqual(summary(free: free, language: language).tier, summary(free: free).tier)
                }
                let broken = Pack(city: .fukuoka, status: .refused(.damaged("file")), bytes: 123)
                let repair = try XCTUnwrap(summary([broken], language: language).cleanupHint)
                XCTAssertFalse(repair.contains("Download Again"))
            }
        }
    }

    func testSettingsCardRefreshesFromStatusAndKeepsRemovalInExistingRows() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/SettingsView.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private var mapSection: some View"))
        let rows = try XCTUnwrap(source.range(of: "ForEach(OverseasMap.", range: start.upperBound..<source.endIndex))
        let section = source[start.upperBound..<rows.lowerBound]
        XCTAssertTrue(section.contains("languageChoice.appleLanguages"))
        XCTAssertTrue(section.contains("MapPackStorageSummary(playing: playingMapPack, revision: mapPackQueueChanges, language: storageLanguage)"))
        let status = try XCTUnwrap(source.range(of: "MapPackDownloads.statusChanged", range: rows.upperBound..<source.endIndex))
        let progress = try XCTUnwrap(source.range(of: "MapPackDownloads.progressChanged", range: status.upperBound..<source.endIndex))
        XCTAssertTrue(source[status.upperBound..<progress.lowerBound].contains("mapPackQueueChanges += 1"))
        let card = try XCTUnwrap(source.range(of: "private struct MapPackStorageSummary: View"))
        let end = try XCTUnwrap(source.range(of: "\n}\n", range: card.upperBound..<source.endIndex))
        let body = source[card.upperBound..<end.lowerBound]
        for required in [
            "settings.mapPack.storageSummary", "settings.mapPack.storageCleanupHint", ".monospacedDigit()",
            "ProgressView(value:", ".task(id: RefreshKey(revision: revision, language: language))", "await MapPackStorageAdvisor.load", "Task.isCancelled",
        ] {
            XCTAssertTrue(body.contains(required), required)
        }
        for forbidden in ["Button(", "MapPackDownloader", "session.world", "ViewThatFits", "ForEach", ".foregroundColor", "FileManager"] {
            XCTAssertFalse(body.contains(forbidden), forbidden)
        }
        XCTAssertTrue(source.contains(".confirmationDialog(Text(verbatim: MapPackChoices.confirmation(city"))
        XCTAssertTrue(source.contains("await MapPackDownloader.remove(city)"))
    }
}
