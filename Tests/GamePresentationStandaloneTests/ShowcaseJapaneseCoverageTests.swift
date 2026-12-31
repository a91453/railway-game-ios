@testable import GamePresentation
import XCTest

/// Decision 1749: every train in the garage (``Map3DShowcase/catalog``)
/// has a Japanese name of its own in the translation table, so a Japanese
/// player never reads a raw English name or a half-English one built by
/// the table's pattern match; the East Asian buildings credit reads in
/// Japanese; and the Traditional Chinese names of the Tokyo Metro 1000 and
/// 2000 series and the Aonami line 1000 carry no Japanese kana.
final class ShowcaseJapaneseCoverageTests: XCTestCase {
    private let table = TranslationTable.japanese

    func testEveryShowcaseEntryHasItsOwnJapaneseName() {
        XCTAssertFalse(Map3DShowcase.catalog.isEmpty)
        for entry in Map3DShowcase.catalog {
            XCTAssertTrue(table.has(DisplayTextTemplate(verbatim: entry.english)),
                          "no Japanese for the garage's \(entry.key): \(entry.english)")
        }
    }

    func testTheNamesThatFellBackNowReadInJapanese() {
        let expected: [String: String] = [
            "Taipei Metro Circular line 610": "台北MRT環状線 610",
            "Taipei Metro Wenhu line VAL256": "台北MRT文湖線 VAL256",
            "Taipei Metro Wenhu line Type 370": "台北MRT文湖線 370型",
            "Kaohsiung Metro Red and Orange lines": "高雄MRTレッドライン・オレンジライン",
            "EMU3000 Tze-Chiang": "EMU3000 新自強号",
            "THSR 700T": "台湾高鉄 700T",
            "JR Kyushu 885 series": "JR九州 885系",
            "Hong Kong Tung Chung line train": "香港東涌線の車両",
            "Finnish intercity, Sr2 electric": "フィンランドのインターシティ（Sr2電気機関車）",
        ]
        let names = Dictionary(Map3DShowcase.catalog.map { ($0.english, $0) }, uniquingKeysWith: { first, _ in first })
        for (english, japanese) in expected {
            let entry = names[english]
            XCTAssertNotNil(entry, "\(english) is no longer in the garage")
            XCTAssertEqual(entry?.name(in: .japanese), japanese)
        }
        let leftovers = ["Circular line", "Red and Orange", "Wenhu line", "Tze-Chiang", "series", " train", "Light Rail", " freight"]
        for entry in Map3DShowcase.catalog {
            let japanese = entry.name(in: .japanese)
            for word in leftovers {
                XCTAssertFalse(japanese.contains(word), "\(entry.key)'s Japanese keeps English \"\(word)\": \(japanese)")
            }
        }
    }

    func testEastAsianBuildingsCreditReadsInJapanese() {
        XCTAssertEqual(DisplayLanguage.japanese.text("East Asian buildings", "東亞建物資料"), "東アジア建物データ")
        let sections = [DataSourceCredits.peopleSection(in: .japanese), DataSourceCredits.fukuokaSection(in: .japanese)]
        let links = sections.flatMap(\.credits).flatMap(\.links).filter { $0.url == DataSourceCredits.eastAsianBuildingsURL }
        XCTAssertFalse(links.isEmpty)
        for link in links {
            XCTAssertEqual(link.title, "東アジア建物データ")
        }
    }

    func testTraditionalChineseNamesCarryNoKana() throws {
        let expected = [
            (Map3DTokyoMetro1000.key, "東京地下鐵 1000 系"),
            (Map3DTokyoMetro2000.key, "東京地下鐵 2000 系"),
            (Map3DAonami1000.key, "青波線 1000 形"),
        ]
        for (key, chinese) in expected {
            let entry = try XCTUnwrap(Map3DShowcase.entry(key))
            XCTAssertEqual(entry.name(in: .traditionalChinese), chinese)
            XCTAssertEqual(RealLineStock.name(ofSet: key, in: .traditionalChinese), chinese)
            let kana = chinese.unicodeScalars.filter { (0x3040...0x30FF).contains($0.value) }
            XCTAssertTrue(kana.isEmpty, "\(key)'s Traditional Chinese name has kana: \(chinese)")
        }
    }
}
