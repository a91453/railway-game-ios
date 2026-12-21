import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1765: every real line on sale, in all five launch regions,
/// names its trains in each language: each set it draws (its primary,
/// alternate and run sets, each variant of them, and a Taiwan trunk
/// line's limited express sets), and the line as a whole.
@MainActor
final class RealLineStockNamesTests: XCTestCase {
    /// Every real line the bundled data sells (``RealRailways/metroRuns``,
    /// ``RealRailways/branchRuns``, the High Speed Rail and the Alishan
    /// Forest Railway).
    private func linesOnSale() throws -> [String] {
        let railways = try BundledRealData.railways()
        var ids = Set(railways.metroRuns.keys.compactMap { $0.split(separator: " ").first.map(String.init) })
        ids.formUnion(railways.branchRuns.keys.map { "tra:\($0)" })
        ids.formUnion([ThsrSaleTests.id, AlishanSaleTests.id])
        return ids.sorted()
    }

    func testEveryLineOnSaleNamesEachSetItDraws() throws {
        let lines = try linesOnSale()
        XCTAssertGreaterThanOrEqual(lines.count, 69)
        for id in lines {
            guard let formation = RealLineStock.formation(ofRealLine: id) else { continue }
            var keys: Set<String> = [formation.key]
            if let alternate = formation.alternate { keys.insert(alternate) }
            keys.formUnion(formation.runs.values.map(\.key))
            for run in YilanLineExpressRuns.runs where id == RealBranchLine.yilanLine {
                keys.insert(Map3DRealTrains.traFormation(model: run.model)?.key ?? "")
            }
            for run in (TaiwanTrunkExpressRuns.byLine[id] ?? [:]).values.flatMap({ $0 }) {
                keys.insert(Map3DRealTrains.traFormation(model: run.model)?.key ?? "")
            }
            let variants = keys.union(keys.flatMap { key in (0..<40).map { Map3DTrainSet.variant(of: key, number: $0) } })
            for key in variants.sorted() {
                for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                    XCTAssertNotNil(RealLineStock.name(ofSet: key, in: language), "\(id): \(key) in \(language)")
                }
                Self.assertJapanese(RealLineStock.name(ofSet: key, in: .english), RealLineStock.name(ofSet: key, in: .traditionalChinese),
                                    RealLineStock.name(ofSet: key, in: .japanese), "\(id): \(key)")
            }
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                XCTAssertNotNil(RealLineStock.lineName(ofRealLine: id, in: language), "\(id) in \(language)")
            }
            Self.assertJapanese(RealLineStock.lineName(ofRealLine: id, in: .english), RealLineStock.lineName(ofRealLine: id, in: .traditionalChinese),
                                RealLineStock.lineName(ofRealLine: id, in: .japanese), id)
        }
    }

    /// Japanese is its own, not the English fallen back, but where the
    /// name is the same in every language (`N700S`).
    private static func assertJapanese(_ english: String?, _ chinese: String?, _ japanese: String?, _ what: String) {
        guard let english, let chinese, let japanese, english != chinese else { return }
        XCTAssertNotEqual(japanese, english, "\(what): Japanese falls back to English")
    }

    /// The names of the twelve sets that had none, in each language.
    func testTheSetsThatHadNoName() {
        let names: [(String, String, String, String)] = [
            (Map3DTHSR700T.key, "THSR 700T", "台灣高鐵 700T", "台湾高鉄 700T"),
            ("ALISHAN", "Alishan Forest Railway mountain train", "阿里山林鐵登山列車", "阿里山森林鉄道の登山列車"),
            (Map3DMTRAirportLine.expressKey, "Hong Kong Airport Express train", "香港機場快綫列車", "香港エアポート・エクスプレスの車両"),
            (Map3DMTRAirportLine.tungChungKey, "Hong Kong Tung Chung line train", "香港東涌綫列車", "香港東涌線の車両"),
            (Map3DMTREastRailLine.key, "Hong Kong East Rail line train", "香港東鐵綫列車", "香港東鉄線の車両"),
            (Map3DMTRUrbanLine.key, "Hong Kong urban line train", "香港市區綫列車", "香港MTR市街地路線の車両"),
            (Map3DMTRSouthIslandLine.key, "Hong Kong South Island line train", "香港南港島綫列車", "香港南港島線の車両"),
            (Map3DMTRDisneylandLine.key, "Hong Kong bay resort shuttle train", "香港海灣樂園接駁列車", "香港ベイリゾート連絡電車"),
            (Map3DFukuokaAirportLine.key, "Fukuoka subway Airport line train", "福岡市地鐵空港線列車", "福岡市地下鉄空港線の車両"),
            (Map3DFukuokaNanakumaLine.key, "Fukuoka subway Nanakuma line train", "福岡市地鐵七隈線列車", "福岡市地下鉄七隈線の車両"),
            (Map3DGuidedMonorail.key, "Kitakyushu Monorail 1000 series", "北九州單軌 1000 形", "北九州モノレール 1000形"),
            (Map3DFinlandSr2.key, "Finnish intercity, Sr2 electric", "芬蘭城際列車（Sr2 電力機車）", "フィンランドのインターシティ（Sr2電気機関車）"),
        ]
        for (key, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .english), english, key)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese, key)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .japanese), japanese, key)
        }
    }

    /// Decision 1755 retired the 700 series from the Tokaido and Sanyo
    /// Shinkansen: no line's name lists it.
    func testNoLineNamesTheRetiredSeries700() throws {
        for id in try linesOnSale() {
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                let name = RealLineStock.lineName(ofRealLine: id, in: language) ?? ""
                // The Hanshin 5700 series is no 700 series.
                let other = name.replacingOccurrences(of: "5700", with: "")
                XCTAssertFalse(other.contains("Series 700") || other.contains("700 系") || other.contains("700系"), "\(id): \(name)")
            }
        }
    }

    /// Decision 1783: Kitakyushu Monorail names its 1000 series in all three
    /// languages, Kumamoto City Tram's line stock name uses the system name
    /// without altering the garage's dedicated low-floor tram card, and
    /// Taiwan / Kansai stock names stay unchanged.
    func testKitakyushuMonorail1000AndKumamotoCityTramNamesPreserveShowcaseAndOtherRegions() throws {
        // Kitakyushu Monorail 1000 series (set and line names).
        let monorailNames: [(DisplayLanguage, String)] = [
            (.english, "Kitakyushu Monorail 1000 series"),
            (.traditionalChinese, "北九州單軌 1000 形"),
            (.japanese, "北九州モノレール 1000形"),
        ]
        for (language, expected) in monorailNames {
            XCTAssertEqual(RealLineStock.name(ofSet: Map3DGuidedMonorail.key, in: language), expected)
            XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DGuidedMonorail.key, in: language), expected)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: "kitakyushumonorail:KM", in: language), expected)
        }
        let monorailShowcase = try XCTUnwrap(Map3DShowcase.entry(Map3DGuidedMonorail.key))
        XCTAssertEqual(monorailShowcase.name(in: .english), "Monorail train")
        XCTAssertEqual(monorailShowcase.name(in: .traditionalChinese), "單軌列車")
        XCTAssertEqual(monorailShowcase.name(in: .japanese), "モノレール")

        // Kumamoto City Tram line stock name in all three languages.
        let kumamotoLineNames: [(DisplayLanguage, String)] = [
            (.english, "Kumamoto City Tram"),
            (.traditionalChinese, "熊本市電"),
            (.japanese, "熊本市電"),
        ]
        for (language, expected) in kumamotoLineNames {
            XCTAssertEqual(RealLineStock.lineName(ofSet: Map3DKumamotoTram.key, in: language), expected)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: "kumamotocity:A", in: language), expected)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: "kumamotocity:B", in: language), expected)
        }
        // Individual 0800 low-floor model name and garage showcase card stay intact.
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKumamotoTram.key, in: .english), "Kumamoto low-floor tram")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKumamotoTram.key, in: .traditionalChinese), "熊本市電低地板電車")
        XCTAssertEqual(RealLineStock.name(ofSet: Map3DKumamotoTram.key, in: .japanese), "熊本市電 超低床電車")
        let kumamotoShowcase = try XCTUnwrap(Map3DShowcase.entry(Map3DKumamotoTram.key))
        XCTAssertEqual(kumamotoShowcase.name(in: .english), "Kumamoto City Tram low-floor tram")
        XCTAssertEqual(kumamotoShowcase.name(in: .traditionalChinese), "熊本市電低地板電車")
        XCTAssertEqual(kumamotoShowcase.name(in: .japanese), "熊本市電 超低床電車")

        // Taiwan and Kansai real-line stock names remain unchanged.
        let preserved: [(String, String, String, String)] = [
            ("tra:NEIWAN", "DR1000 railcar", "DR1000 柴油客車", "DR1000形気動車"),
            ("trtc:BR", "Wenhu Line VAL256 / Type 370", "文湖線 VAL256／370 型", "文湖線 VAL256／370型"),
            ("hanshin:HS", "Hanshin Series 1000 / 5700 / 8000", "阪神 1000 系／5700 系／8000 系", "阪神1000系／5700系／8000系"),
            ("kintetsu:A", "Kintetsu Series 5820 / 9020 / 8A", "近鐵 5820 系／9020 系／8A 系", "近鉄5820系・9020系・8A系"),
            ("hankyu:HK", "Hankyu Series 2300 / 1300", "阪急 2300 系／1300 系", "阪急2300系／1300系"),
        ]
        for (line, english, chinese, japanese) in preserved {
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .english), english, line)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .traditionalChinese), chinese, line)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .japanese), japanese, line)
        }
    }
}
