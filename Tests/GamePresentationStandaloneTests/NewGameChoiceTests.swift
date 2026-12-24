import GameCore
@testable import GamePresentation
import XCTest

/// Decision 316: the new game's page, the maps it lists and what it says
/// of them and of the options both start with.
final class NewGameChoiceTests: XCTestCase {
    /// Blank first, then real-world: one card each, each its own
    /// identifier.
    func testThePageListsBothMaps() {
        XCTAssertEqual(NewGameChoice.allCases, [.blank, .realWorld])
        XCTAssertEqual(NewGameChoice.allCases.map(\.identifier), ["newGame.blank", "newGame.realWorld"])
        XCTAssertEqual(NewGameChoice.blank.title(in: .english), "Blank Map")
        XCTAssertEqual(NewGameChoice.realWorld.title(in: .traditionalChinese), "實景地圖")
        XCTAssertEqual(NewGameChoice.entryDetail(in: .english), "A blank map, a real place, or a challenge with goals")
        XCTAssertEqual(NewGameChoice.entryDetail(in: .traditionalChinese), "空白地圖、真實地點，或有目標的挑戰")
    }

    /// A blank map's card says its cash, from the options; a real-world
    /// map's says where it is.
    func testTheCardsSayWhatTheyStartWith() {
        var options = NewGameOptions()
        XCTAssertEqual(NewGameChoice.blank.detail(in: .english, options: options), "An empty map and \(Money(900_000_000).moneyTextWithReference(in: .english)) to build with")
        XCTAssertEqual(NewGameChoice.blank.detail(in: .traditionalChinese, options: options), "空白地圖，起始資金 \(Money.currencySymbol) 900 萬")
        options.difficulty = .easy
        XCTAssertEqual(NewGameChoice.blank.detail(in: .english, options: options), "An empty map and \(Money(1_500_000_000).moneyTextWithReference(in: .english)) to build with")
        options.funds = .unlimited
        XCTAssertEqual(NewGameChoice.blank.detail(in: .traditionalChinese, options: options), "空白地圖，資金無限")
        XCTAssertEqual(NewGameChoice.realWorld.detail(in: .english, options: options), "Build on a map of a real place")
        XCTAssertEqual(NewGameChoice.realWorld.detail(in: .traditionalChinese, options: options), "在真實地點的地圖上建造")
    }

    /// Decision 1423: in Japanese a blank map's card has the amount alone,
    /// in a Japanese sentence: the English interface's "(≈ US$…)" was
    /// written into it. English keeps its US dollar figure and Chinese its
    /// 萬.
    func testTheBlankMapsCashInJapaneseHasNoUSDollarFigure() {
        var options = NewGameOptions()
        for difficulty in NewGameOptions.Difficulty.allCases {
            options.difficulty = difficulty
            let cash = options.startingBalance
            let japanese = NewGameChoice.blank.detail(in: .japanese, options: options)
            XCTAssertEqual(japanese, "白紙の地図と建設資金 \(cash.moneyText)", "\(difficulty)")
            XCTAssertFalse(japanese.contains("US$"), japanese)
            XCTAssertFalse(japanese.contains("≈"), japanese)
            XCTAssertEqual(NewGameChoice.startingCashText(cash, in: .japanese), cash.moneyText)
            XCTAssertEqual(NewGameChoice.startingCashText(cash, in: .english), cash.moneyTextWithReference(in: .english))
            XCTAssertEqual(NewGameChoice.startingCashText(cash, in: .traditionalChinese), cash.compactText(in: .traditionalChinese))
        }
        options.difficulty = .standard
        if DisplayCurrency.active == .twd {
            XCTAssertTrue(NewGameChoice.blank.detail(in: .english, options: options).contains("US$"), "English keeps its reference")
        }
        options.funds = .unlimited
        XCTAssertEqual(NewGameChoice.blank.detail(in: .japanese, options: options), "資金無制限の白紙の地図")
    }

    /// The options' row says the rules, difficulty and cash, and the note
    /// under it that both maps start with them.
    func testTheOptionsRowSaysBothMapsUseIt() {
        var options = NewGameOptions()
        XCTAssertEqual(NewGameChoice.optionsSummary(options, in: .english), "New Game Options · Simple · Standard · \(Money(900_000_000).moneyText)")
        XCTAssertEqual(NewGameChoice.optionsSummary(options, in: .traditionalChinese), "新遊戲選項 · 簡單規則 · 標準 · \(Money.currencySymbol) 900 萬")
        options.funds = .unlimited
        XCTAssertEqual(NewGameChoice.optionsSummary(options, in: .english), "New Game Options · Simple · Standard · ∞")
        XCTAssertEqual(NewGameChoice.optionsNote(in: .english), "Both maps start with these options.")
        XCTAssertEqual(NewGameChoice.optionsNote(in: .traditionalChinese), "兩種地圖都套用這些選項。")
    }
}
