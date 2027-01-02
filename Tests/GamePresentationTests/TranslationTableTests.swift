import GameCore
@testable import GamePresentation
@testable import GameText
import XCTest

/// Decision 1034: Japanese is looked up by the English sentence's key, the
/// literal with `{n}` for each interpolation; a sentence the table has no
/// Japanese for shows its English.
final class TranslationTableTests: XCTestCase {
    func testTheKeyIsTheLiteralWithNumberedInterpolations() {
        let name = "Hakata", count = 3
        let template: DisplayTextTemplate = "\(count) trains at \(name) Station"
        XCTAssertEqual(template.text, "3 trains at Hakata Station")
        XCTAssertEqual(template.key, "{0} trains at {1} Station")
        XCTAssertEqual(template.arguments, ["3", "Hakata"])
        let plain: DisplayTextTemplate = "Net profit"
        XCTAssertEqual(plain.key, "Net profit")
        XCTAssertEqual(plain.text, "Net profit")
        XCTAssertEqual(plain.arguments, [])
    }

    func testEnglishAndChineseAreUnchanged() {
        let name = "Hakata"
        XCTAssertEqual(DisplayLanguage.english.text("Trains at \(name)", "\(name) 的列車"), "Trains at Hakata")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text("Trains at \(name)", "\(name) 的列車"), "Hakata 的列車")
        let built = "Built elsewhere"
        XCTAssertEqual(DisplayLanguage.english.text(built, "別處寫好"), built)
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text(built, "別處寫好"), "別處寫好")
    }

    func testJapaneseFallsBackToEnglishWithoutATableEntry() {
        let unlikely: DisplayTextTemplate = "A sentence no table will ever hold \(42)"
        XCTAssertFalse(TranslationTable.japanese.has(unlikely))
        XCTAssertEqual(DisplayLanguage.japanese.text("A sentence no table will ever hold \(42)", "中文"),
                       "A sentence no table will ever hold 42")
    }

    func testTheJapaneseMayReorderRepeatOrDropInterpolations() {
        let table = TranslationTable.parse("{0} trains at {1} Station\t{1}駅の列車 {0} 本\nEvery {0} {1}\t{0}日ごと\n")
        let template: DisplayTextTemplate = "\(3) trains at \("Hakata") Station"
        XCTAssertEqual(TranslationTable.render(table[template.key]!, template.arguments), "Hakata駅の列車 3 本")
        let days = [2].count + 1
        let plural: DisplayTextTemplate = "Every \(days) \(days == 1 ? "day" : "days")"
        XCTAssertEqual(TranslationTable.render(table[plural.key]!, plural.arguments), "2日ごと")
        // A Japanese naming an interpolation the English lacks is not used.
        XCTAssertNil(TranslationTable.render(TranslationTable.pieces(of: "{2}"), ["a"]))
    }

    func testTheTableFormatEscapesTabsLineBreaksAndBackslashes() {
        let table = TranslationTable.parse("Line\\none\tひと\\tつ\\\\\n{x} and {\tそのまま {x} {\n")
        XCTAssertEqual(TranslationTable.render(table["Line\none"]!, []), "ひと\tつ\\")
        XCTAssertEqual(TranslationTable.render(table["{x} and {"]!, []), "そのまま {x} {")
    }

    func testJaPicksJapanese() {
        XCTAssertEqual(DisplayLanguage(localization: "ja"), .japanese)
        XCTAssertEqual(DisplayLanguage(localization: "ja-JP"), .japanese)
        XCTAssertEqual(DisplayLanguage(localization: "zh-Hant"), .traditionalChinese)
        XCTAssertEqual(DisplayLanguage(localization: "en"), .english)
        XCTAssertEqual(DisplayLanguage.japanese.base, .english)
        XCTAssertEqual(DisplayLanguage.traditionalChinese.base, .traditionalChinese)
    }

    /// Every Japanese in the generated table names only interpolations its
    /// English has, so none of them falls back for a wrong `{n}`.
    func testEveryTableEntryUsesOnlyItsEnglishInterpolations() {
        for (key, pieces) in TranslationTable.japanese.entries {
            let count = key.components(separatedBy: "{").count - 1
            for case .argument(let n) in pieces {
                XCTAssertLessThan(n, count, "\(key): {\(n)}")
            }
        }
    }

    /// Decision 2615: "{0} {1}" says nothing of what it counts, yet the
    /// table had it as so many cars, and every sentence written with a
    /// number and an interpolated plural came out "…両" in Japanese.
    func testCountsSayWhatTheyCountInJapanese() {
        let table = TranslationTable.japanese
        XCTAssertNil(table.entries["{0} {1}"], "a key without words fits every pair")
        let ja = DisplayLanguage.japanese
        // The one that does count cars.
        XCTAssertEqual(Train.carsText(1, in: ja), "1両")
        XCTAssertEqual(Train.carsText(8, in: ja), "8両")
        // The clock keeps its time, and no car count follows the date.
        let day: Int64 = 491 * 86_400
        let morning = GameTime(seconds: day + 31_200)
        XCTAssertTrue(morning.calendarText(in: ja).hasSuffix(" 08:40"), morning.calendarText(in: ja))
        XCTAssertFalse(morning.calendarText(in: ja).contains("両"), morning.calendarText(in: ja))
        XCTAssertEqual(TermLoanBoard.yearsText(1, in: ja), "1年")
        XCTAssertEqual(TermLoanBoard.yearsText(5, in: ja), "5年")
        XCTAssertEqual(GameWorld.starsCount(100, in: ja), "星1個")
        XCTAssertEqual(GameWorld.starsCount(50, in: ja), "星0.5個")
        XCTAssertEqual(StationDemand.tripsText(1, in: ja), "1日1人")
        XCTAssertEqual(StationDemand.tripsText(1_200, in: ja), "1日1,200人")
        XCTAssertEqual(LevelServiceSummary(level: .peak, trains: 3, headway: 8, isRing: false).text(in: ja), "列車3本 · 8分間隔")
        for lesson in Lesson.all {
            let stars = lesson.starsText(in: ja)
            XCTAssertFalse(stars.contains("両") || stars.contains("day"), stars)
            XCTAssertEqual(stars.components(separatedBy: "日").count, 4, stars)
        }
    }

    /// Sharded sources combine identically to a single concatenated source,
    /// with zero lost or duplicated keys across the 6 alphabetical shards.
    func testJapaneseShardsAreDisjointAndRoundTripConsistently() {
        let shards: [(name: String, source: String, matches: (Character?) -> Bool)] = [
            ("Other", TranslationTable.japaneseSource_Other, { ch in
                guard let ascii = ch?.asciiValue else { return true }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return !(upper >= 65 && upper <= 90)
            }),
            ("A_C", TranslationTable.japaneseSource_A_C, { ch in
                guard let ascii = ch?.asciiValue else { return false }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return upper >= 65 && upper <= 67
            }),
            ("D_K", TranslationTable.japaneseSource_D_K, { ch in
                guard let ascii = ch?.asciiValue else { return false }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return upper >= 68 && upper <= 75
            }),
            ("L_O", TranslationTable.japaneseSource_L_O, { ch in
                guard let ascii = ch?.asciiValue else { return false }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return upper >= 76 && upper <= 79
            }),
            ("P_S", TranslationTable.japaneseSource_P_S, { ch in
                guard let ascii = ch?.asciiValue else { return false }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return upper >= 80 && upper <= 83
            }),
            ("T_Z", TranslationTable.japaneseSource_T_Z, { ch in
                guard let ascii = ch?.asciiValue else { return false }
                let upper = (ascii >= 97 && ascii <= 122) ? ascii - 32 : ascii
                return upper >= 84 && upper <= 90
            }),
        ]

        XCTAssertEqual(TranslationTable.japaneseSources.count, shards.count)

        var seen: Set<String> = []
        var totalLines = 0
        for shard in shards {
            let lines = shard.source.split(separator: "\n", omittingEmptySubsequences: true)
            XCTAssertFalse(lines.isEmpty, "Shard \(shard.name) should not be empty")
            totalLines += lines.count
            let parsed = TranslationTable.parse(shard.source)
            XCTAssertEqual(parsed.count, lines.count, "Duplicate key within shard \(shard.name)")
            for key in parsed.keys {
                XCTAssertTrue(
                    shard.matches(key.first),
                    "Key '\(key)' does not belong in shard \(shard.name)"
                )
                XCTAssertTrue(
                    seen.insert(key).inserted,
                    "Duplicate key '\(key)' across shards (found again in \(shard.name))"
                )
            }
        }

        XCTAssertGreaterThanOrEqual(TranslationTable.japanese.count, 4_438)
        XCTAssertEqual(seen.count, TranslationTable.japanese.count)
        XCTAssertEqual(totalLines, TranslationTable.japanese.count)

        // Aggregated japaneseSource produces the exact same entries dictionary.
        let joined = TranslationTable(source: TranslationTable.japaneseSource)
        XCTAssertEqual(joined.entries, TranslationTable.japanese.entries)
    }
}
