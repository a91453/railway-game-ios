import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 992: a new game on Hong Kong's map starts with the four tiles
/// with the most people and buys the rest; Hong Kong's and Japan's maps can
/// be opened whole instead, counting no achievements; Rovaniemi stays
/// whole and counted; an old Hong Kong game stays whole and counted.
///
/// SPLIT-HOTSPOTS-2: each map's tests are in a file of its own,
/// ``OverseasStartLandHongKongTests``, ``OverseasStartLandJapanTests`` and
/// ``OverseasStartLandRovaniemiTests``; what every map shares stays here.
@MainActor
final class OverseasStartLandTests: XCTestCase {
    // MARK: - Achievements

    /// A map opened whole counts no achievements, and their list says so;
    /// the same network on a map bought tile by tile counts them.
    func testAWholeMapCountsNoAchievements() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OverseasStartLand-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var counted = try newGameLine(through: [towns[0], towns[1]])
        try counted.advance(ticks: 2 * 1_440)
        var whole = counted
        try whole.openWholeMap()
        launcher.checkAchievements(of: GameSession(world: whole, language: .english))
        XCTAssertEqual(launcher.achievements.count, 0, "a whole map earns nothing")
        launcher.checkAchievements(of: GameSession(world: counted, language: .english))
        XCTAssertTrue(launcher.achievements.unlocked.keys.contains("firstFare"))

        XCTAssertEqual(
            GameMenuLayout.achievementsNote(unlimitedFunds: false, wholeMap: true, in: .traditionalChinese), "整張全開的地圖不計成就。"
        )
        XCTAssertNil(GameMenuLayout.achievementsNote(unlimitedFunds: false, wholeMap: false, in: .english))
    }

    // MARK: - Decision 1423: the places to begin round, in Japanese

    /// The places each map of Japan names to begin round, as its pack
    /// writes them: English, Traditional Chinese, and what Japanese writes.
    private static let japaneseStarts: [(city: OverseasMap, places: [(english: String, chinese: String, japanese: String)])] = [
        (.kansai, [
            ("Osaka", "大阪", "大阪"), ("Kyoto", "京都", "京都"), ("Kobe", "神戶", "神戸"),
            ("Nara", "奈良", "奈良"), ("Otsu", "大津", "大津"), ("Wakayama", "和歌山", "和歌山"),
        ]),
        (.fukuoka, [
            ("Fukuoka", "福岡", "福岡"), ("Saga", "佐賀", "佐賀"), ("Kumamoto", "熊本", "熊本"), ("Nagasaki", "長崎", "長崎"),
            ("Kagoshima", "鹿兒島", "鹿児島"), ("Shimonoseki", "下關", "下関"), ("Oita", "大分", "大分"), ("Miyazaki", "宮崎", "宮崎"),
        ]),
    ]

    private func starts(of city: OverseasMap) throws -> [MapPack.Layout.Start] {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(city), "\(city)")
        return try XCTUnwrap(MapPack.Layout(manifest: pack.file("pack", "json")), "\(city)").starts
    }

    /// Decision 1423: a place to begin round reads in Japanese as Japanese
    /// writes it (神戸, not Kobe and not the Chinese 神戶), with no Latin
    /// letter left; English and Chinese keep the pack's own names. Every
    /// place a bundled pack names has a Japanese name of its own.
    func testAPlaceToBeginRoundHasItsJapaneseName() throws {
        for (city, places) in Self.japaneseStarts {
            let starts = try starts(of: city)
            XCTAssertEqual(starts.map(\.englishName), places.map(\.english), "\(city)")
            XCTAssertEqual(starts.map { $0.placeName(in: .english) }, places.map(\.english), "\(city)")
            XCTAssertEqual(starts.map { $0.placeName(in: .traditionalChinese) }, places.map(\.chinese), "\(city)")
            XCTAssertEqual(starts.map { $0.placeName(in: .japanese) }, places.map(\.japanese), "\(city)")
            for start in starts {
                XCTAssertNotNil(MapPack.Layout.Start.japaneseNames[start.englishName], "\(start.englishName) has no Japanese name")
                let japanese = start.placeName(in: .japanese)
                XCTAssertFalse(japanese.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic }, japanese)
            }
        }
        // A place a later pack names before it has a name here falls back
        // to the table, then to the English, never to nothing.
        let later = MapPack.Layout.Start(name: "某地", englishName: "Somewhere New", coordinate: .init(latitude: 0, longitude: 0))
        XCTAssertEqual(later.placeName(in: .japanese), "Somewhere New")
        XCTAssertEqual(later.placeName(in: .traditionalChinese), "某地")
    }

    /// Decision 1423: the map picker's rows in Japanese: 「大阪から開始」,
    /// not "Osakaから開始", on both maps of Japan; the English and Chinese
    /// rows are as they were.
    func testTheStartRowsNameTheirPlaceInJapanese() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OverseasStartLand-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .japanese)
        await launcher.loadRealWorldData {
            RealWorldData.load(overseas: [.fukuoka, .kansai], pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        }.value
        let maps: [(city: OverseasMap, english: String, chinese: String, japanese: String)] = [
            (.kansai, "Japan · Kansai", "日本・京阪神", "日本・京阪神"), (.fukuoka, "Japan · Kyushu", "日本・九州", "日本・九州"),
        ]
        for map in maps {
            let places = try XCTUnwrap(Self.japaneseStarts.first { $0.city == map.city }).places
            let row = OverseasMapRow(city: map.city, closed: nil)
            let japanese = launcher.overseasStartRows(for: row, in: .japanese)
            XCTAssertEqual(japanese.map(\.name), places.map { "\(map.japanese)：\($0.japanese)から開始" }, "\(map.city)")
            for (index, start) in japanese.enumerated() {
                for place in places {
                    XCTAssertFalse(start.name.contains(place.english), start.name)
                }
                // The first row keeps the map's own summary, which may
                // name a railway as it writes itself (Osaka Metro).
                guard index > 0 else { continue }
                XCTAssertEqual(start.summary, "\(places[index].japanese)周辺の約33 × 33 kmから始め、鉄道の成長に合わせて残りの地図を買い足します。")
            }
            XCTAssertEqual(launcher.overseasStartRows(for: row, in: .english).map(\.name), places.map { "\(map.english): start in \($0.english)" }, "\(map.city)")
            XCTAssertEqual(launcher.overseasStartRows(for: row, in: .traditionalChinese).map(\.name), places.map { "\(map.chinese)：從\($0.chinese)開始" }, "\(map.city)")
        }
    }
}
