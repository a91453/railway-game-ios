import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2496: the Japanese table has one sentence for each English key,
/// so "Free" and "Income" read as most of their screens mean them — a price
/// of nothing (無料) and the money earned (収入) — and the two screens that
/// meant something else have keys of their own: a platform with no train
/// ("Vacant", 空き) and the income statement's tab ("Income statement",
/// 損益計算書). English and Chinese keep their words where nothing moved.
final class WorldRulesJapaneseHomographTests: XCTestCase {
    private let table = TranslationTable.japanese

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func view(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    // MARK: - The money rules

    func testAPriceOfNothingIsFreeOfCharge() {
        XCTAssertEqual(WorldRuleSteps.shareText(0, isCost: true, in: .japanese), "無料")
        XCTAssertEqual(WorldRuleSteps.shareText(0, isCost: true, in: .english), "Free")
        XCTAssertEqual(WorldRuleSteps.shareText(0, isCost: true, in: .traditionalChinese), "免費")
        // Income of nothing is a share, not a price.
        XCTAssertEqual(WorldRuleSteps.shareText(0, isCost: false, in: .japanese), "0%")
        XCTAssertEqual(WorldRuleSteps.shareText(1_500, isCost: true, in: .japanese), "150%")
    }

    func testTheRevenueSliderReadsAsIncome() throws {
        let section = try view("WorldRulesSection.swift")
        XCTAssertTrue(section.contains(#"language.text("Income", "收入"), modifiers.revenueMultiplierPermille"#))
        XCTAssertEqual(DisplayLanguage.japanese.text("Income", "收入"), "収入")
        XCTAssertEqual(DisplayLanguage.english.text("Income", "收入"), "Income")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text("Income", "收入"), "收入")
    }

    // MARK: - The finance rings

    func testTheIncomeRingIsTitledIncome() {
        let income = FinanceComposition.ring(.income, hasRecords: true, [])
        XCTAssertEqual(income.title(in: .japanese), "収入")
        XCTAssertEqual(income.title(in: .english), "Income")
        XCTAssertEqual(income.title(in: .traditionalChinese), "收入")
        XCTAssertEqual(FinanceComposition.ring(.costs, hasRecords: true, []).title(in: .japanese), "費用")
    }

    // MARK: - The screens that meant something else

    func testAPlatformWithNoTrainStillReadsVacant() {
        let empty = StationOperations.Platform(
            number: 1, platform: TrackPlatform(station: StationID(rawValue: 1), edge: .edge(1), start: 0, end: 4_096),
            train: nil, trainName: nil, line: nil, lineColor: nil, cars: 0, destination: nil,
            busyPercent: nil, sampledMinutes: 0
        )
        XCTAssertEqual(empty.trainText(lineName: nil, in: .japanese), "空き")
        XCTAssertEqual(empty.trainText(lineName: nil, in: .traditionalChinese), "空著")
        XCTAssertEqual(empty.trainText(lineName: nil, in: .english), "Vacant")
    }

    func testTheIncomeStatementTabStillReadsAsTheStatement() throws {
        let panel = try view("EconomyPanel.swift")
        XCTAssertTrue(panel.contains(#"session.language.text("Income statement", "損益表")).tag(Statement.income)"#))
        XCTAssertFalse(panel.contains(#"text("Income", "損益表")"#))
        XCTAssertEqual(table.translate("Income statement"), "損益計算書")
    }

    /// The table's sentences for the two keys and their new neighbours.
    func testTheTableGivesEachKeyItsOwnSentence() {
        XCTAssertEqual(table.translate("Free"), "無料")
        XCTAssertEqual(table.translate("free"), "無料")
        XCTAssertEqual(table.translate("Income"), "収入")
        XCTAssertEqual(table.translate("income"), "収入")
        XCTAssertEqual(table.translate("Vacant"), "空き")
        XCTAssertEqual(table.translate("Free seat"), "空席")
    }
}
