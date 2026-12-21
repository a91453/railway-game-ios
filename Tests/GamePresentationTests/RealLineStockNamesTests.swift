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
            (Map3DGuidedMonorail.key, "Monorail train", "單軌列車", "モノレール"),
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
}
