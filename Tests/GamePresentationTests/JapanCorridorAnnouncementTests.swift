import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1487: ``JapanCorridorAnnouncementSpec`` against
/// `tools/japan-corridor/tts_announcement_spec.json` row by row, against
/// decision 1476's Nagoya Wave 1 and decision 1478's Tokyo Wave 1 and 2,
/// and its four announcements in three languages, each in its own script.
final class JapanCorridorAnnouncementTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let spec = JapanCorridorAnnouncementSpec.standard

    private func json() throws -> JapanCorridorAnnouncementSpec {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("tools/japan-corridor/tts_announcement_spec.json"))
        return try JSONDecoder().decode(JapanCorridorAnnouncementSpec.self, from: data)
    }

    private func index(_ spec: JapanCorridorAnnouncementSpec, _ key: String) throws -> Int {
        try XCTUnwrap(spec.entries.firstIndex { $0.stationKey == key }, key)
    }

    // MARK: - The table

    func testJSONMatchesSwiftRowByRow() throws {
        let decoded = try json()
        XCTAssertEqual(decoded.entries.count, Self.spec.entries.count)
        for (fromJSON, fromSwift) in zip(decoded.entries, Self.spec.entries) {
            XCTAssertEqual(fromJSON, fromSwift, fromSwift.stationKey)
        }
        XCTAssertEqual(decoded.shinkansenOrder, Self.spec.shinkansenOrder)
        XCTAssertEqual(decoded.languages, Self.spec.languages)
        XCTAssertEqual(decoded.templates, Self.spec.templates)
        XCTAssertEqual(decoded.corridors, Self.spec.corridors)
        XCTAssertEqual(decoded.areas, Self.spec.areas)
        XCTAssertEqual(decoded.tunnels, Self.spec.tunnels)
        XCTAssertEqual(decoded.borders, Self.spec.borders)
        XCTAssertEqual(decoded.scriptMarkers, Self.spec.scriptMarkers)
        XCTAssertEqual(decoded, Self.spec)
    }

    func testCounts() {
        let entries = Self.spec.entries
        XCTAssertEqual(entries.count, JapanCorridorAnnouncementSpec.expectedEntries)
        XCTAssertEqual(entries.filter { $0.source == .shinkansen }.count, 35)
        XCTAssertEqual(entries.filter { $0.source == .nagoyaWave1 }.count, 22)
        XCTAssertEqual(entries.filter { $0.source == .tokyoWave12 }.count, 74)
        XCTAssertEqual(Self.spec.shinkansenOrder.first, "jp-tokyo:東京")
        XCTAssertEqual(Self.spec.shinkansenOrder.last, "fukuoka:博多")
        XCTAssertEqual(Self.spec.templates.count, 12)
    }

    func testTableIsConsistent() {
        XCTAssertEqual(Self.spec.validate(), [])
    }

    func testAgreesWithNagoyaAndTokyoWiringSpecs() {
        XCTAssertEqual(Self.spec.validateAgainstWaveWiringSpecs(), [])
        let keys = Set(Self.spec.entries.map(\.stationKey))
        let nagoya = NagoyaWave1Voice.keys.filter { $0.risk != .low }
        XCTAssertEqual(nagoya.count, 22)
        for key in nagoya {
            XCTAssertTrue(keys.contains("jp-nagoya:\(key.jaName)"), key.jaName)
        }
        let tokyo = TokyoWave12VoiceKey.wave12.filter { $0.risk != .low }
        XCTAssertEqual(tokyo.count, 74)
        for key in tokyo {
            XCTAssertTrue(keys.contains("jp-tokyo:\(key.key)"), key.key)
        }
    }

    func testShinkansenStationsTheMapPacksName() throws {
        let shinkansen = Dictionary(
            Self.spec.entries.filter { $0.source == .shinkansen }.map { ($0.zhName, $0) }, uniquingKeysWith: { first, _ in first }
        )
        var compared = 0
        for pack in ["kansai", "fukuoka"] {
            let url = Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(pack)/station_names.json")
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
            let systems = try XCTUnwrap((object as? [String: Any])?["systems"] as? [String: Any], pack)
            for system in ["tokaidoshinkansen", "sanyoshinkansen"] {
                for (zh, value) in (systems[system] as? [String: Any]) ?? [:] {
                    let names = try XCTUnwrap(value as? [String: Any], zh)
                    let entry = try XCTUnwrap(shinkansen[zh], "\(pack)|\(system)|\(zh)")
                    XCTAssertEqual(entry.jaName, names["ja"] as? String, zh)
                    XCTAssertEqual(entry.enName, names["en"] as? String, zh)
                    compared += 1
                }
            }
        }
        XCTAssertGreaterThan(compared, 0)
    }

    // MARK: - Spoken forms

    func testAioi() {
        let key = "jp-sanyo:相生"
        XCTAssertEqual(Self.spec.spokenText(forStationKey: key, language: .ja), "あいおい")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: key, language: .zhHant), "香生")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: key, language: .en), "Aioi")
    }

    func testRiskDecidesTheJapaneseForm() {
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "fukuoka:博多", language: .ja), "博多")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-tokyo:日暮里", language: .ja), "にっぽり")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-tokyo:御徒町", language: .ja), "おかちまち")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-kansai:米原", language: .ja), "まいばら")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-nagoya:御器所", language: .ja), "ごきそ")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-tokyo:馬喰町", language: .ja), "ばくろちょう")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-nagoya:高畑", language: .zhHant), "高田")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-nagoya:名古屋城", language: .en), "Nagoyajo")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-nagoya:蒲郡", language: .en), "Gamagori")
        XCTAssertEqual(Self.spec.spokenText(forStationKey: "jp-kansai:新神戸", language: .en), "Shin-Kobe")
        XCTAssertNil(Self.spec.spokenText(forStationKey: "jp-tokyo:神田", language: .ja))
        XCTAssertEqual(JapanCorridorLanguage(DisplayLanguage.japanese), .ja)
        XCTAssertEqual(JapanCorridorLanguage(DisplayLanguage.traditionalChinese), .zhHant)
        XCTAssertEqual(JapanCorridorLanguage(DisplayLanguage.english), .en)
    }

    // MARK: - Announcements

    func testEveryAnnouncementIsInItsOwnScript() {
        let spec = Self.spec
        let lines = spec.corridors.map(\.name)
        let area = spec.areas[0].name
        let tunnel = spec.tunnels[0].spokenName
        for entry in spec.entries {
            for language in JapanCorridorLanguage.allCases {
                let said = entry.spoken(language)
                for kind in JapanCorridorAnnouncementKind.allCases {
                    for door in [JapanCorridorDoorSide.left, .right] {
                        let reference = "\(kind.rawValue)|\(language.rawValue)|\(entry.stationKey)|\(door.rawValue)"
                        guard let text = spec.renderAnnouncement(
                            kind: kind, stationKey: entry.stationKey, language: language, doorSide: door,
                            transferLines: lines, nextCorridorName: area, tunnelName: tunnel
                        ) else {
                            XCTFail(reference)
                            continue
                        }
                        XCTAssertTrue(text.contains(said), reference)
                        XCTAssertTrue(spec.isPure(text, language), reference)
                        switch language {
                        case .ja:
                            XCTAssertFalse(text.unicodeScalars.contains(where: JapanCorridorAnnouncementSpec.isLatinLetter), reference)
                            if entry.jaRisk != .low { XCTAssertFalse(text.contains(entry.jaName), reference) }
                        case .zhHant:
                            XCTAssertFalse(text.unicodeScalars.contains(where: JapanCorridorAnnouncementSpec.isKana), reference)
                        case .en:
                            XCTAssertTrue(JapanCorridorAnnouncementSpec.isASCII(text), reference)
                        }
                    }
                }
            }
        }
    }

    func testSentences() {
        let spec = Self.spec
        let lines = spec.corridors.map(\.name)
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-sanyo:相生", language: .ja, doorSide: .left),
            "まもなく、あいおいです。お出口は左側です。"
        )
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-sanyo:相生", language: .zhHant, doorSide: .right),
            "列車即將抵達香生。請由右側車門下車。"
        )
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-sanyo:相生", language: .en, doorSide: .left),
            "We will soon arrive at Aioi. The doors on the left side will open."
        )
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-kansai:新大阪", language: .ja, transferLines: Array(lines.prefix(2))),
            "まもなく、新大阪です。東海道新幹線、山陽新幹線は、お乗り換えです。"
        )
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-kansai:新大阪", language: .en, transferLines: lines),
            "We will soon arrive at Shin-Osaka. Please change here for Tokaido Shinkansen line, Sanyo Shinkansen line and Kyushu Shinkansen line."
        )
        XCTAssertEqual(
            spec.renderAnnouncement(kind: .terminatingStation, stationKey: "fukuoka:博多", language: .zhHant, doorSide: .right),
            "列車即將抵達終點站博多，請記得攜帶您的隨身物品。請由右側車門下車。"
        )
        XCTAssertEqual(
            spec.throughBorderAnnouncement(portalID: "portal-tokaido-east", entering: .jpTokyo, nextStationKey: "jp-tokyo:熱海", language: .ja),
            "この列車は、まもなくしんたんなトンネルを通過し、首都圏に入ります。次は、あたみに停まります。"
        )
        XCTAssertEqual(
            spec.throughBorderAnnouncement(portalID: "portal-tokaido-east", entering: .jpTokyo, nextStationKey: "jp-tokyo:熱海", language: .en),
            "This train will soon pass through the Shin-Tanna Tunnel and enter the Tokyo area. The next stop is Atami."
        )
        XCTAssertEqual(
            spec.throughBorderAnnouncement(portalID: "portal-tokaido-central", entering: .jpNagoya, nextStationKey: "jp-nagoya:岐阜羽島", language: .zhHant),
            "本列車即將進入東海地區。下一停靠站，岐阜羽島。"
        )
    }

    func testEveryBorderBothWays() throws {
        let spec = Self.spec
        let order = spec.shinkansenOrder
        let regions = order.compactMap { spec.entry(forStationKey: $0)?.regionID }
        XCTAssertEqual(regions.count, order.count)
        for border in spec.borders {
            for (entering, leaving) in [(border.fromRegion, border.toRegion), (border.toRegion, border.fromRegion)] {
                let regionOrder = JapanCorridorAnnouncementSpec.regions
                let a = try XCTUnwrap(regionOrder.firstIndex(of: entering))
                let b = try XCTUnwrap(regionOrder.firstIndex(of: leaving))
                // The first stop in the region entered, coming from the one left.
                let walk = a > b ? Array(order.indices) : Array(order.indices.reversed())
                let first = try XCTUnwrap(walk.first { regions[$0] == entering }.map { order[$0] }, border.portalID)
                for language in JapanCorridorLanguage.allCases {
                    XCTAssertNotNil(
                        spec.throughBorderAnnouncement(portalID: border.portalID, entering: entering, nextStationKey: first, language: language),
                        "\(border.portalID)|\(entering.rawValue)|\(language.rawValue)"
                    )
                }
            }
        }
        // The next stop must be in the region entered; Hokuriku's portal is
        // not the Shinkansen's.
        XCTAssertNil(spec.throughBorderAnnouncement(portalID: "portal-tokaido-east", entering: .jpTokyo, nextStationKey: "jp-nagoya:三島", language: .en))
        XCTAssertNil(spec.throughBorderAnnouncement(portalID: "portal-hokuriku-south", entering: .jpKansai, nextStationKey: "jp-kansai:京都", language: .en))
    }

    func testGuards() {
        let spec = Self.spec
        let japaneseOnly = JapanCorridorLocalizedName(ja: "京浜東北線", zhHant: "京浜東北線", en: "Keihin-Tohoku Line")
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-tokyo:新橋", language: .zhHant, transferLines: [japaneseOnly]))
        let chineseInJapanese = JapanCorridorLocalizedName(ja: "東海道新幹線鐵路", zhHant: "東海道新幹線", en: "Tokaido Shinkansen line")
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-tokyo:新橋", language: .ja, transferLines: [chineseInJapanese]))
        let kanjiInEnglish = JapanCorridorLocalizedName(ja: "東海道新幹線", zhHant: "東海道新幹線", en: "東海道 line")
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-tokyo:新橋", language: .en, transferLines: [kanjiInEnglish]))
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingInterchange, stationKey: "jp-tokyo:新橋", language: .en))
        XCTAssertNil(spec.renderAnnouncement(kind: .shinkansenThroughBorder, stationKey: "jp-tokyo:熱海", language: .en))
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-tokyo:神田", language: .ja))
        XCTAssertTrue(spec.isPure("まもなく、あいおいです。", .ja))
        XCTAssertFalse(spec.isPure("まもなく、新神戶です。", .ja))
        XCTAssertFalse(spec.isPure("列車即將抵達あいおい。", .zhHant))
        XCTAssertFalse(spec.isPure("We will soon arrive at Ōbu.", .en))
        XCTAssertFalse(spec.isPure("We will soon arrive at {station}.", .en))
    }

    func testDeterministicAndCodable() throws {
        let spec = Self.spec
        let lines = spec.corridors.map(\.name)
        for entry in spec.entries {
            for language in JapanCorridorLanguage.allCases {
                let once = spec.renderAnnouncement(kind: .approachingInterchange, stationKey: entry.stationKey, language: language, doorSide: .left, transferLines: lines)
                let again = spec.renderAnnouncement(kind: .approachingInterchange, stationKey: entry.stationKey, language: language, doorSide: .left, transferLines: lines)
                XCTAssertNotNil(once, entry.stationKey)
                XCTAssertEqual(once, again, entry.stationKey)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(spec)
        XCTAssertEqual(try JSONDecoder().decode(JapanCorridorAnnouncementSpec.self, from: data), spec)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(JapanCorridorAnnouncementSpec.self, from: data)), data)
        let aioi = try XCTUnwrap(spec.entry(forStationKey: "jp-sanyo:相生"))
        XCTAssertEqual(try JSONDecoder().decode(JapanCorridorPronunciation.self, from: encoder.encode(aioi)), aioi)
    }

    // MARK: - Broken tables

    func testBrokenTablesAreCaught() throws {
        var spec = Self.spec
        let row1 = try index(spec, "jp-sanyo:相生")
        spec.entries[row1].jaHiragana = "あい生"
        XCTAssertTrue(spec.validate().contains(.notReading("jp-sanyo:相生")))

        spec = Self.spec
        let row2 = try index(spec, "jp-tokyo:鶯谷")
        spec.entries[row2].enDisplay = "うぐいすだに"
        XCTAssertTrue(spec.validate().contains(.enDisplayNotASCII("jp-tokyo:鶯谷")))
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-tokyo:鶯谷", language: .en))

        spec = Self.spec
        let row3 = try index(spec, "jp-nagoya:金城ふ頭")
        spec.entries[row3].zhName = "金城ふ頭"
        XCTAssertTrue(spec.validate().contains(.zhHasKana("jp-nagoya:金城ふ頭")))

        spec = Self.spec
        let row4 = try index(spec, "jp-tokyo:日暮里")
        spec.entries.append(spec.entries[row4])
        XCTAssertTrue(spec.validate().contains(.duplicateKey("jp-tokyo:日暮里")))

        spec = Self.spec
        let row5 = try index(spec, "jp-nagoya:八事")
        spec.entries.remove(at: row5)
        XCTAssertTrue(spec.validateAgainstWaveWiringSpecs().contains(.missingWaveEntry("jp-nagoya:八事")))
        XCTAssertTrue(spec.validate().contains(.countMismatch("entries 135")))

        spec = Self.spec
        let row6 = try index(spec, "jp-tokyo:三田")
        spec.entries[row6].jaHiragana = "さんだ"
        XCTAssertTrue(spec.validateAgainstWaveWiringSpecs().contains(.waveMismatch("jp-tokyo:三田", "jaHiragana")))

        spec = Self.spec
        let row7 = try index(spec, "jp-tokyo:駒込")
        spec.entries[row7].jaRisk = .high
        XCTAssertTrue(spec.validateAgainstWaveWiringSpecs().contains(.waveMismatch("jp-tokyo:駒込", "jaRisk")))

        spec = Self.spec
        let row8 = try index(spec, "jp-nagoya:高畑")
        spec.entries[row8].zhOverride = nil
        XCTAssertTrue(spec.validate().contains(.script("zh|jp-nagoya:高畑")))
        XCTAssertNil(spec.renderAnnouncement(kind: .approachingStation, stationKey: "jp-nagoya:高畑", language: .zhHant))

        spec = Self.spec
        let row9 = try index(spec, "fukuoka:小倉")
        spec.entries[row9].jaHiragana = "おぐら"
        XCTAssertTrue(spec.validateAgainstWaveWiringSpecs().contains(.announcerConflict("ja|fukuoka:小倉")))

        spec = Self.spec
        let row10 = try index(spec, "jp-nagoya:浜松")
        spec.entries[row10].zhName = "浜松"
        XCTAssertTrue(spec.validateAgainstWaveWiringSpecs().contains(.plateauMismatch("jp-nagoya:浜松")))

        spec = Self.spec
        spec.borders[0].toRegion = .jpKansai
        XCTAssertTrue(spec.validate().contains(.border("portal-kanmon")))

        spec = Self.spec
        let terminating = try XCTUnwrap(spec.templates.firstIndex { $0.kind == .terminatingStation && $0.language == .ja })
        spec.templates[terminating].body = "まもなく、終點、{station}です。"
        XCTAssertTrue(spec.validate().contains(.script("ja|まもなく、終點、{station}です。")))
        XCTAssertNil(spec.renderAnnouncement(kind: .terminatingStation, stationKey: "fukuoka:博多", language: .ja))
    }
}
