import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1707 (`A11Y-10-P2-STATION-NAMES-AND-VO-HYGIENE`): the station
/// and line names that had no English or Japanese, the Kyushu and Yamaguchi
/// readings the Japanese announcer still gave as kanji, and the VoiceOver
/// labels and hints that followed the system language instead of the game's.
final class StationNamesAndVoiceOverHygieneTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private typealias Names = [String: [String: [String: String]]]

    private func names(_ path: String) throws -> (systems: Names, routes: Names) {
        let data = try Data(contentsOf: Self.root.appendingPathComponent(path))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let systems = try XCTUnwrap(object["systems"] as? Names)
        let routes = object["routes"] as? Names ?? [:]
        return (systems, routes)
    }

    // MARK: - Names

    func testTaiwanHasZuoyingOldCityAndOneJapaneseZuoying() throws {
        let taiwan = try names("RailwayGameApp/Resources/RealRailways/station_names.json")
        let oldCity = try XCTUnwrap(taiwan.systems["tra_sched"]?["左營(舊城)"])
        XCTAssertEqual(oldCity["en"], "Zuoying (Jiucheng)")
        XCTAssertEqual(oldCity["ja"], "左営(旧城)")
        XCTAssertEqual(taiwan.systems["thsr_sched"]?["左營"]?["ja"], "左営")
        XCTAssertEqual(taiwan.systems["tra_sched"]?["左營"]?["ja"], "左営")
    }

    func testRovaniemiStationsAndLinesHaveJapanese() throws {
        let rovaniemi = try names("RailwayGameApp/Resources/MapPacks/rovaniemi/station_names.json")
        let stations = try XCTUnwrap(rovaniemi.systems["vr"])
        let expected = ["羅瓦涅米": "ロヴァニエミ", "凱米耶爾維": "ケミヤルヴィ", "穆羅拉": "ムーロラ", "米西": "ミシ"]
        XCTAssertEqual(Set(stations.keys), Set(expected.keys))
        for (station, japanese) in expected {
            XCTAssertEqual(stations[station]?["ja"], japanese, station)
            // The written name is the announcer's reading.
            XCTAssertEqual(CabAnnouncerPronunciation.spoken(station, for: .japanese), japanese, station)
        }
        for (line, entry) in try XCTUnwrap(rovaniemi.routes["vr"]) {
            XCTAssertFalse((entry["ja"] ?? "").isEmpty, line)
        }
    }

    func testFukuokaSubwayLinesHaveJapanese() throws {
        let fukuoka = try names("RailwayGameApp/Resources/MapPacks/fukuoka/station_names.json")
        let lines = try XCTUnwrap(fukuoka.routes["fksubway"])
        for line in ["空港線", "箱崎線", "七隈線"] {
            XCTAssertEqual(lines[line]?["ja"], line, line)
        }
        for (system, routes) in fukuoka.routes {
            for (line, entry) in routes {
                XCTAssertFalse((entry["ja"] ?? "").isEmpty, "\(system) \(line)")
            }
        }
    }

    // MARK: - Readings

    func testKyushuAndYamaguchiReadingsAreKana() {
        let readings = [
            "厚狹": "あさ", "厚狭": "あさ",
            "德山": "とくやま", "徳山": "とくやま",
            "朽網": "くさみ", "杵築": "きつき", "諫早": "いさはや",
            "姪濱": "めいのはま", "姪浜": "めいのはま",
            "浅海井": "あざむい", "淺海井": "あざむい",
            "土々呂": "ととろ", "土土呂": "ととろ",
            "佐志生": "さしう", "杉塘": "すぎども", "段山町": "だにやままち",
            "神水交差点": "くわみずこうさてん", "神水交差點": "くわみずこうさてん",
        ]
        for (name, kana) in readings {
            let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
            XCTAssertEqual(spoken, kana, name)
            XCTAssertTrue(spoken.unicodeScalars.allSatisfy { (0x3040...0x309F).contains($0.value) }, "\(name) → \(spoken)")
        }
        // The Chinese announcer keeps its own homophones.
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("杵築", for: .traditionalChinese), "杵竹")
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("諫早", for: .traditionalChinese), "見早")
    }

    // MARK: - VoiceOver in the game's language

    static let voiceOverFiles = [
        "ContentView", "HUDView", "ControlPanel", "TrainControls", "InspectorView",
        "StationPanel", "NetworkOverview", "TimetableEditor", "LinesPanel",
        "MapView", "MiniMapView",
    ]

    func testVoiceOverLabelsAndHintsFollowTheGameLanguage() throws {
        // A string literal there (including in a ternary) is a LocalizedStringKey:
        // it follows the system's language, not the one chosen in the game.
        let literal = try NSRegularExpression(pattern: #"\.accessibility(Label|Hint|Value)\(\s*(?:[^()\n]*\?\s*)?(?:Text\(\s*)?""#)
        for file in Self.voiceOverFiles {
            let url = Self.root.appendingPathComponent("RailwayGameApp/Views/\(file).swift")
            let source = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(source.startIndex..., in: source)
            let lines = literal.matches(in: source, range: range).map { match -> Int in
                source[..<Range(match.range, in: source)!.lowerBound].reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
            }
            XCTAssertEqual(lines, [], "\(file).swift has VoiceOver text in the system's language at lines \(lines)")
        }
    }

    func testVoiceOverSentencesHaveJapanese() {
        let table = TranslationTable.japanese
        XCTAssertEqual(DisplayLanguage.japanese.text("Game menu", "遊戲選單"), "ゲームメニュー")
        XCTAssertEqual(table.translate("Speed: 2×"), "速度：2×")
        XCTAssertEqual(table.translate("Edit stop 3, 博多"), "停車駅 3（博多）を編集")
        XCTAssertEqual(table.translate("Choose a station"), "駅を選択")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text("Dismiss message", "關閉訊息"), "關閉訊息")
        // Decision 1775: pause/resume, controls toggle, map layers, and zoom controls.
        XCTAssertEqual(DisplayLanguage.japanese.text("Resume", "繼續"), "再開")
        XCTAssertEqual(DisplayLanguage.japanese.text("Pause", "暫停"), "一時停止")
        XCTAssertEqual(DisplayLanguage.japanese.text("Hide Controls", "收起控制項"), "操作を隠す")
        XCTAssertEqual(DisplayLanguage.japanese.text("Show Controls", "展開控制項"), "操作を表示")
        XCTAssertEqual(DisplayLanguage.japanese.text("Map Layers", "地圖圖層"), "地図レイヤー")
        XCTAssertEqual(DisplayLanguage.japanese.text("Zoom out", "縮小"), "縮小")
        XCTAssertEqual(DisplayLanguage.japanese.text("Zoom in", "放大"), "拡大")
    }
}
