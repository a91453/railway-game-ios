import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class TodayICClearingSummaryTests: XCTestCase {
    private func checkConservation(_ summary: TodayICClearingSummary, gross: Money) {
        XCTAssertEqual(summary.gross, gross)
        XCTAssertEqual(summary.operatorNet + summary.clearingFee, gross)
        XCTAssertEqual(summary.allocations.reduce(Money.zero) { $0 + $1.amount }, summary.operatorNet)
        XCTAssertTrue(summary.allocations.allSatisfy { $0.amount >= .zero })
    }

    func testRegionalCardsFeesAndLargestRemainders() throws {
        let cases: [(RailDiscoveryRegion?, RailICFareClearingCardSystem, String, Int, Money)] = [
            (nil, .easyCardNTD, "悠遊卡", 20, 201),
            (.taiwan, .easyCardNTD, "悠遊卡", 20, 201),
            (.hongKong, .octopusHKD, "八達通", 15, 151),
            (.kansai, .manacaSuicaJPY, "ICOCA 卡", 10, 100),
            (.kyushu, .manacaSuicaJPY, "SUGOCA／nimoca", 10, 100),
            (.rovaniemi, .walttiEUR, "Waltti 卡", 5, 50),
        ]
        let registry = RailICFareClearingRegistry.standard
        for (region, system, name, rate, fee) in cases {
            let summary = try XCTUnwrap(TodayICClearingSummary(
                region: region, completed: 27, fares: 10_099, language: .traditionalChinese
            ))
            XCTAssertEqual(summary.systemName, name)
            XCTAssertEqual(summary.feePermille, rate)
            XCTAssertEqual(summary.clearingFee, fee)
            XCTAssertEqual(summary.basis, "27 班全額刷卡試算")
            XCTAssertEqual(summary.splitLabel, region == .kansai || region == .kyushu
                           ? "跨區 IC 拆帳示意（起步票價模型）" : "依起步票價拆帳示例")
            let rule = try XCTUnwrap(registry.cardRule(system))
            XCTAssertTrue(summary.ruleSummary.contains("\(rule.sameStationWindowSec / 60) 分鐘"))
            let weights = registry.operators.filter { $0.system == system }.map(\.baseFareMinor)
            let expected = RailICFareClearingGateEngine.allocate(Int(summary.operatorNet.amount), weights: weights)
            XCTAssertEqual(summary.allocations.map { Int($0.amount.amount) }, expected)
            checkConservation(summary, gross: 10_099)
        }
    }

    func testNoRevenueOrNoCompletedTripGivesNoRow() throws {
        let world = try makeWorld()
        XCTAssertNil(TodayICClearingSummary(world: world, settled: TripSettlements(world: world), language: .english))
        XCTAssertNil(TodayICClearingSummary(region: .hongKong, completed: 9, fares: .zero, language: .japanese))
        XCTAssertNil(TodayICClearingSummary(region: .taiwan, completed: 0, fares: 500, language: .english))
    }

    func testOneCentAndMaximumRevenue() throws {
        // The two Finnish starting fares tie. The first operator gets the odd cent.
        let tiny = try XCTUnwrap(TodayICClearingSummary(
            region: .rovaniemi, completed: 1, fares: 1, language: .english
        ))
        XCTAssertEqual(tiny.allocations.map(\.amount), [Money(1), .zero])
        XCTAssertEqual(tiny.clearingFee, .zero)
        XCTAssertEqual(tiny.basis, "Estimate if all 1 trip paid by card")
        XCTAssertTrue(tiny.splitText(in: .twd).contains(Money(1).centsText(in: .twd)))
        let maximum = Money(Int64.max)
        for region in RailDiscoveryRegion.allCases {
            let summary = try XCTUnwrap(TodayICClearingSummary(
                region: region, completed: 1, fares: maximum, language: .japanese
            ))
            checkConservation(summary, gross: maximum)
            let product = Int64.max.multipliedFullWidth(by: Int64(summary.feePermille))
            XCTAssertEqual(summary.clearingFee.amount, Int64(1_000).dividingFullWidth(product).quotient)
        }
    }

    func testAllCardLabelsAndOperatorNamesAreLocalized() throws {
        for region in RailDiscoveryRegion.allCases {
            func strings(_ language: DisplayLanguage) throws -> [String] {
                let row = try XCTUnwrap(TodayICClearingSummary(
                    region: region, completed: 3, fares: 100_000, language: language
                ))
                return [row.systemName, row.basis, row.netLabel, row.feeLabel, row.splitLabel, row.ruleSummary]
                    + row.allocations.map(\.name)
            }
            let english = try strings(.english)
            XCTAssertEqual(english[1], "Estimate if all 3 trips paid by card")
            XCTAssertTrue(english.allSatisfy { !$0.isEmpty })
            for language in [DisplayLanguage.traditionalChinese, .japanese] {
                let localized = try strings(language)
                XCTAssertEqual(localized.count, english.count)
                for (text, fallback) in zip(localized, english) {
                    XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    XCTAssertNotEqual(text, fallback)
                }
            }
        }
    }

    func testPanelCachesClearingWithTripsAndShowsItBeforeEntries() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/TodaySettlementsSection.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        let update = try XCTUnwrap(source.range(of: "if cache.minute != minute {"))
        let stamp = try XCTUnwrap(source[update.upperBound...].range(of: "cache.minute = minute"))
        let refresh = source[update.upperBound..<stamp.lowerBound]
        XCTAssertTrue(refresh.contains("cache.icClearing = TodayICClearingSummary("))
        XCTAssertEqual(source.components(separatedBy: "TodayICClearingSummary(").count, 2)
        let totals = try XCTUnwrap(source.range(of: "summary(settled, language: language)"))
        let entries = try XCTUnwrap(source[totals.upperBound...].range(of: "ForEach(settled.entries)"))
        XCTAssertTrue(source[totals.upperBound..<entries.lowerBound].contains("if let clearing = cache.icClearing"))
        let declaration = try XCTUnwrap(source.range(of: "private struct ICClearingRow: View {"))
        let row = source[declaration.upperBound...]
        XCTAssertTrue(row.contains(#".accessibilityIdentifier("goals.settlements.icClearing")"#))
        XCTAssertTrue(row.contains(".monospacedDigit()"))
        XCTAssertTrue(row.contains(".foregroundStyle(Theme."))
        XCTAssertTrue(row.contains(".fixedSize(horizontal: false, vertical: true)"))
        for forbidden in ["session.", "ForEach(", "ViewThatFits", ".foregroundColor(", ".lineLimit(1)"] {
            XCTAssertFalse(row.contains(forbidden), forbidden)
        }
    }
}
