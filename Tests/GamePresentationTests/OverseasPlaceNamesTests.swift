import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1248 (`OVERSEAS-PLACE-NAMES-HK-FI-JP-1218`): commercially safe
/// overseas place names (`place_names.json`) for Hong Kong, Rovaniemi (Lapland),
/// and Fukuoka (Kyushu + Yamaguchi), trilingual resolution, coarse vs detailed
/// granularity, `GameLauncher.placeNames(for:)`, and statutory credits.
@MainActor
final class OverseasPlaceNamesTests: XCTestCase {
    private static func bundledOverseas(_ city: OverseasMap) throws -> PlaceNames {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(city))
        let data = try pack.file("place_names", "json")
        return try PlaceNames(data: data)
    }

    func testBackwardCompatibilityWithTaiwanAndOptionalJapaneseNames() throws {
        let directory = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld")
        let data = try Data(contentsOf: directory.appendingPathComponent("taiwan_place_names.json"))
        let taiwan = try PlaceNames(data: data)
        XCTAssertFalse(taiwan.namesInLatin)
        XCTAssertGreaterThan(taiwan.townships.count, 300)

        let taipei = try XCTUnwrap(taiwan.township(containing: .init(latitude: 25.0478, longitude: 121.5170)))
        XCTAssertNil(taipei.japanese)
        XCTAssertEqual(taipei.name(in: .traditionalChinese), taipei.chinese)

        let name = PlaceNames.Name(chinese: "福岡市博多區", english: "Hakata Ward, Fukuoka", japanese: "福岡市博多区")
        XCTAssertEqual(name.name(in: .traditionalChinese), "福岡市博多區")
        XCTAssertEqual(name.name(in: .english), "Hakata Ward, Fukuoka")
        XCTAssertEqual(name.name(in: .japanese), "福岡市博多区")
        XCTAssertTrue(name.isShown(in: .japanese))
    }

    func testHongKongPlaceNamesAndBilingualCurrentLocation() throws {
        let hk = try Self.bundledOverseas(.hongKong)
        XCTAssertFalse(hk.namesInLatin)
        XCTAssertEqual(hk.townships.count, 18)
        XCTAssertGreaterThanOrEqual(hk.settlements.count, 300)
        XCTAssertGreaterThanOrEqual(hk.wards.count, 1_200)

        // Over Tsim Sha Tsui waterfront (away from MTR station 350 m reach): detailed -> settlement, coarse -> YTM District.
        let tst = RealRailways.Coordinate(latitude: 22.2945, longitude: 114.1725)
        var hint: Int? = nil
        let detailedZh = CurrentPlaceName.resolve(coordinate: tst, railways: nil, placeNames: hk, language: .traditionalChinese, granularity: .detailed, townshipHintIndex: &hint)
        XCTAssertEqual(detailedZh?.primary, "尖沙咀")
        XCTAssertEqual(detailedZh?.secondary, "Tsim Sha Tsui")

        let coarseEn = CurrentPlaceName.resolve(coordinate: tst, railways: nil, placeNames: hk, language: .english, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseEn?.primary, "Yau Tsim Mong District")
        XCTAssertEqual(coarseEn?.secondary, "油尖旺區")

        let coarseJa = CurrentPlaceName.resolve(coordinate: tst, railways: nil, placeNames: hk, language: .japanese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseJa?.primary, "Yau Tsim Mong District")
        XCTAssertEqual(coarseJa?.secondary, "油尖旺區")
    }

    func testRovaniemiPlaceNamesRespectNamesInLatin() throws {
        let fi = try Self.bundledOverseas(.rovaniemi)
        XCTAssertTrue(fi.namesInLatin)
        XCTAssertEqual(fi.townships.count, 21)
        XCTAssertGreaterThan(fi.settlements.count, 900)

        let muurola = RealRailways.Coordinate(latitude: 66.37498, longitude: 25.38182)
        var hint: Int? = nil
        let muurolaZh = CurrentPlaceName.resolve(coordinate: muurola, railways: nil, placeNames: fi, language: .traditionalChinese, granularity: .detailed, townshipHintIndex: &hint)
        XCTAssertEqual(muurolaZh?.primary, "穆羅拉")
        XCTAssertEqual(muurolaZh?.secondary, "Muurola")

        let muurolaEn = CurrentPlaceName.resolve(coordinate: muurola, railways: nil, placeNames: fi, language: .english, granularity: .detailed, townshipHintIndex: &hint)
        XCTAssertEqual(muurolaEn?.primary, "Muurola")
        XCTAssertNil(muurolaEn?.secondary, "Latin-script places suppress Chinese secondary subtitle in English")

        let rovaniemiCenter = RealRailways.Coordinate(latitude: 66.5039, longitude: 25.7294)
        let coarseZh = CurrentPlaceName.resolve(coordinate: rovaniemiCenter, railways: nil, placeNames: fi, language: .traditionalChinese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseZh?.primary, "羅瓦涅米")
        XCTAssertEqual(coarseZh?.secondary, "Rovaniemi")

        let coarseJa = CurrentPlaceName.resolve(coordinate: rovaniemiCenter, railways: nil, placeNames: fi, language: .japanese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseJa?.primary, "Rovaniemi")
        XCTAssertNil(coarseJa?.secondary)
    }

    func testFukuokaPlaceNamesTrilingualMunicipalitiesWardsAndDistricts() throws {
        let jp = try Self.bundledOverseas(.fukuoka)
        XCTAssertFalse(jp.namesInLatin)
        XCTAssertEqual(jp.townships.count, 247)
        XCTAssertGreaterThan(jp.settlements.count, 2_000)

        // Coarse mode in Hakata Ward, Fukuoka: displays all three scripts natively.
        let hakata = RealRailways.Coordinate(latitude: 33.5897, longitude: 130.4207)
        var hint: Int? = nil
        let coarseZh = CurrentPlaceName.resolve(coordinate: hakata, railways: nil, placeNames: jp, language: .traditionalChinese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseZh?.primary, "福岡市博多區")
        XCTAssertEqual(coarseZh?.secondary, "Hakata Ward, Fukuoka")

        let coarseEn = CurrentPlaceName.resolve(coordinate: hakata, railways: nil, placeNames: jp, language: .english, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseEn?.primary, "Hakata Ward, Fukuoka")
        XCTAssertEqual(coarseEn?.secondary, "福岡市博多区")

        let coarseJa = CurrentPlaceName.resolve(coordinate: hakata, railways: nil, placeNames: jp, language: .japanese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseJa?.primary, "福岡市博多区")
        XCTAssertEqual(coarseJa?.secondary, "Hakata Ward, Fukuoka")

        let detailedJa = CurrentPlaceName.resolve(coordinate: hakata, railways: nil, placeNames: jp, language: .japanese, granularity: .detailed, townshipHintIndex: &hint)
        XCTAssertEqual(detailedJa?.primary, "博多駅中央街")
        XCTAssertEqual(detailedJa?.secondary, "Hakataeki Chuogai")

        // Verify Shinjitai-to-Traditional-Chinese fixes (e.g. 戸 -> 戶, 筑 stays 筑).
        let tobata = jp.townships.first { $0.name.japanese == "北九州市戸畑区" }
        XCTAssertEqual(tobata?.name.chinese, "北九州市戶畑區")
        XCTAssertEqual(tobata?.name.english, "Tobata Ward, Kitakyushu")
        let chikugo = jp.townships.first { $0.name.japanese == "筑後市" }
        XCTAssertEqual(chikugo?.name.chinese, "筑後市")
    }

    func testKansaiPlaceNamesTrilingualMunicipalitiesWardsAndDistricts() throws {
        let kansai = try Self.bundledOverseas(.kansai)
        XCTAssertFalse(kansai.namesInLatin)
        XCTAssertEqual(kansai.townships.count, 201)
        XCTAssertGreaterThan(kansai.settlements.count, 2_500)
        XCTAssertGreaterThan(kansai.wards.count, 6_000)

        // Coarse mode in Kita Ward, Osaka: displays all three scripts natively.
        let umeda = RealRailways.Coordinate(latitude: 34.7024, longitude: 135.4959)
        var hint: Int? = nil
        let coarseZh = CurrentPlaceName.resolve(coordinate: umeda, railways: nil, placeNames: kansai, language: .traditionalChinese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseZh?.primary, "大阪市北區")
        XCTAssertEqual(coarseZh?.secondary, "Kita Ward, Osaka")

        let coarseEn = CurrentPlaceName.resolve(coordinate: umeda, railways: nil, placeNames: kansai, language: .english, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseEn?.primary, "Kita Ward, Osaka")
        XCTAssertEqual(coarseEn?.secondary, "大阪市北区")

        let coarseJa = CurrentPlaceName.resolve(coordinate: umeda, railways: nil, placeNames: kansai, language: .japanese, granularity: .coarse, townshipHintIndex: &hint)
        XCTAssertEqual(coarseJa?.primary, "大阪市北区")
        XCTAssertEqual(coarseJa?.secondary, "Kita Ward, Osaka")

        // All six Kansai prefectures present with Traditional Chinese names.
        let counties = Set(kansai.townships.compactMap(\.county))
        XCTAssertEqual(counties, ["滋賀縣", "京都府", "大阪府", "兵庫縣", "奈良縣", "和歌山縣"])

        let ground = try KansaiRailwaysTests.ground()
        XCTAssertEqual(ground.placeNames?.townships.count, 201)
    }

    func testOverseasGroundLoadsPlaceNamesAndLauncherSelectsPerWorld() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let ground = try OverseasGround(city: .hongKong, pack: pack)
        XCTAssertEqual(ground.placeNames?.townships.count, 18)

        let taiwanData = try Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_place_names.json"))
        let taiwanPlaceNames = try PlaceNames(data: taiwanData)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OverseasPlaceNamesTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        launcher.placeNames = taiwanPlaceNames
        launcher.overseasGrounds = [ground]

        var hkWorld = GameWorld(bounds: ground.layout.bounds, economy: GameEconomy(balance: 1_000_000_000))
        hkWorld.geoAnchor = ground.layout.anchor
        XCTAssertEqual(launcher.placeNames(for: hkWorld)?.townships.count, 18)

        let blankWorld = GameWorld(bounds: try WorldBounds(width: 2_048 * 64, height: 2_048 * 64), economy: GameEconomy(balance: 1_000_000_000))
        XCTAssertEqual(launcher.placeNames(for: blankWorld)?.townships.count, taiwanPlaceNames.townships.count)
    }

    func testAllThreeMapsCreditPlaceNameSourcesInAllLanguages() throws {
        for language in DisplayLanguage.allCases {
            let hkCredits = DataSourceCredits.sections(in: language, overseas: [.hongKong]).flatMap(\.credits)
            XCTAssertTrue(hkCredits.contains { $0.id == "hongKongPlaceNames" && $0.notice.contains("CSDI") }, "\(language)")

            let fiCredits = DataSourceCredits.sections(in: language, overseas: [.rovaniemi]).flatMap(\.credits)
            XCTAssertTrue(fiCredits.contains { $0.id == "rovaniemiPlaceNames" && $0.notice.contains("4.0") }, "\(language)")

            let jpCredits = DataSourceCredits.sections(in: language, overseas: [.fukuoka]).flatMap(\.credits)
            XCTAssertTrue(jpCredits.contains { $0.id == "fukuokaPlaceNames" && $0.notice.contains("e-Stat") && $0.notice.contains("PDL 1.0") }, "\(language)")

            let kansaiCredits = DataSourceCredits.sections(in: language, overseas: [.kansai]).flatMap(\.credits)
            XCTAssertTrue(kansaiCredits.contains { $0.id == "kansaiPlaceNames" && $0.notice.contains("e-Stat") && $0.notice.contains("PDL 1.0") }, "\(language)")
        }
    }
}
