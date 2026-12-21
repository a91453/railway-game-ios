@testable import GamePresentation
import XCTest

/// Decision 1775: every real-world railway line on sale outside Hong Kong has a
/// Japanese name in Japanese UI (Taiwan and Rovaniemi lines via the Japanese
/// translation table, keeping `RealBranchLine.japaneseNames` strictly for Japan
/// overseas lines per `JapaneseGameTests`).
final class RealLineJapaneseNamesTests: XCTestCase {
    func testEveryNonHongKongRealLineHasAJapaneseName() {
        for (network, pair) in RealBranchLine.names {
            let line = RealBranchLine(
                network: network,
                english: pair.english,
                chinese: pair.chinese,
                stops: [],
                system: "tra",
                tier: .branch
            )
            let japanese = line.name(in: .japanese)
            XCTAssertFalse(japanese.isEmpty, "tra|\(network)")
            XCTAssertNotEqual(japanese, line.name(in: .english), "tra|\(network) (\(pair.english)) fell back to English")
        }

        for row in RealBranchLine.urbanLines {
            let line = RealBranchLine(
                network: row.network,
                english: row.english,
                chinese: row.chinese,
                stops: [],
                system: row.system,
                tier: row.tier
            )
            let japanese = line.name(in: .japanese)
            XCTAssertFalse(japanese.isEmpty, "\(row.system)|\(row.network)")
            XCTAssertNotEqual(japanese, line.name(in: .english), "\(row.system)|\(row.network) (\(row.english)) fell back to English")
        }

        for row in RealBranchLine.overseasLines where row.system != "hkmtr" {
            let line = RealBranchLine(
                network: row.network,
                english: row.english,
                chinese: row.chinese,
                stops: [],
                system: row.system,
                tier: row.tier
            )
            let japanese = line.name(in: .japanese)
            XCTAssertFalse(japanese.isEmpty, "\(row.system)|\(row.network)")
            XCTAssertNotEqual(japanese, line.name(in: .english), "\(row.system)|\(row.network) (\(row.english)) fell back to English")
        }
    }

    func testFourteenTaiwanAndRovaniemiLinesHaveExpectedJapaneseNames() {
        let expected: [(system: String, network: String, english: String, chinese: String, japanese: String)] = [
            ("tra", "JIJI", "Jiji Line", "集集線", "集集線"),
            ("tra", "NEIWAN", "Neiwan Line", "內灣線", "内湾線"),
            ("tra", "LIUJIA", "Liujia Line", "六家線", "六家線"),
            ("tra", "SHALUN", "Shalun Line", "沙崙線", "沙崙線"),
            ("ntdlrt", "V", "Danhai LRT Green Mountain Line", "淡海輕軌綠山線", "淡海ライトレール緑山線"),
            ("ntdlrt", "VB", "Danhai LRT Blue Coast Line", "淡海輕軌藍海線", "淡海ライトレール藍海線"),
            ("ntalrt", "K", "Ankeng LRT", "安坑輕軌", "安坑ライトレール"),
            ("mrt", "R_XBT", "Xinbeitou Branch Line", "新北投支線", "新北投支線"),
            ("mrt", "G_XBT", "Xiaobitan Branch Line", "小碧潭支線", "小碧潭支線"),
            ("sanying", "LB", "Sanying Line", "三鶯線", "三鶯線"),
            ("mrt", "BR", "Wenhu Line", "文湖線", "文湖線"),
            ("krtc", "C", "Kaohsiung Circular Light Rail", "高雄環狀輕軌", "高雄ライトレール環状線"),
            ("vr", "KJA", "Kemijärvi Line", "凱米耶爾維線", "ケミヤルヴィ線"),
            ("vr", "MUL", "Rovaniemi–Muurola", "羅瓦涅米—穆羅拉", "ロヴァニエミ〜ムーロラ"),
            ("kyushushinkansen", "KS2", "Kyushu Shinkansen (Shin-Minamata)", "九州新幹線（新水俁）", "九州新幹線（新水俣）"),
            ("osakametro", "M", "Midosuji Line", "御堂筋線", "御堂筋線"),
            ("jrwest", "A", "JR Kyoto and Kobe Lines", "JR 京都・神戶線", "JR京都線・JR神戸線"),
            ("hankyu", "HK", "Hankyu Kyoto Main Line", "阪急京都本線", "阪急京都本線"),
        ]

        for item in expected {
            let line = RealBranchLine(
                network: item.network,
                english: item.english,
                chinese: item.chinese,
                stops: [],
                system: item.system,
                tier: .branch
            )
            XCTAssertEqual(line.name(in: .japanese), item.japanese, "\(item.system)|\(item.network)")
        }
    }

    func testHongKongLinesKeepEnglishNamesInJapanese() {
        let hkLines = RealBranchLine.overseasLines.filter { $0.system == "hkmtr" }
        XCTAssertEqual(hkLines.count, 12)
        for row in hkLines {
            let line = RealBranchLine(
                network: row.network,
                english: row.english,
                chinese: row.chinese,
                stops: [],
                system: row.system,
                tier: row.tier
            )
            XCTAssertEqual(line.name(in: .japanese), row.english, "hkmtr|\(row.network)")
        }
    }
}
