@testable import GameCore
import GamePresentation
import XCTest

/// Phase 7a (decision 85): the income statement, cash flows, balance sheet
/// and year-end report as the economy panel and the year-end sheet show
/// them, and the session noticing a year that closes while it runs.
final class FinancialStatementsTests: XCTestCase {
    private static let costs = ConstructionCosts(track: 9_000, station: 720_000, train: 360_000, car: 36_000)

    private func world() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384, height: 8_192), economy: GameEconomy(balance: 10_000_000, costs: Self.costs),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 4_096))
        try world.buildTrackEdge(from: a, to: b)
        try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_048))
        let train = try world.purchaseTrain(named: "T1").id
        try world.setTrainCars(train, to: 3)
        try world.borrow(CompanyAccounts.loanStep)
        return world
    }

    func testTheStatementsAddUpRowByRow() throws {
        var world = try world()
        try world.advance(ticks: 1_441)
        let report = world.financeReport(.day)
        let income = report.previous.incomeStatementRows(previous: nil, in: .english)
        XCTAssertEqual(income.map(\.title), [
            "Fares", "Operating", "Maintenance", "Energy", "Staff", "Operating profit", "Loan interest", "Depreciation",
            "Assets written off", "Net profit",
        ])
        XCTAssertEqual(income.last?.style, .total)
        XCTAssertEqual(income.last?.current, Money(-4_200 - 230))
        // Every item and the net profit: the items add up to it.
        let items = income.filter { $0.style == .item }.compactMap(\.current)
        XCTAssertEqual(items.reduce(Money.zero, +), income.last?.current)
        XCTAssertTrue(income.allSatisfy { $0.previous == nil })

        let cash = report.previous.cashFlowRows(previous: report.current, in: .traditionalChinese)
        XCTAssertEqual(cash.first, StatementRow(title: "營業活動之現金流量", current: nil, previous: nil, style: .section))
        XCTAssertEqual(cash.last?.title, "本期現金淨增減")
        XCTAssertEqual(cash.last?.current, Money(-4_200 - 1_224_000) + CompanyAccounts.loanStep)
        XCTAssertEqual(cash.last?.previous, .zero, "nothing yet today")
        let flows = cash.filter { $0.style == .item }.compactMap(\.current)
        XCTAssertEqual(flows.reduce(Money.zero, +), cash.last?.current)

        // Decision 123: with the cash at the end, the cash at the start and
        // at the end follow the net change, each period's start its end
        // less its change.
        let closing = Money(5_000_000)
        let inHand = report.previous.cashFlowRows(previous: report.current, closingCash: (closing, Money(4_000_000)), in: .english)
        XCTAssertEqual(inHand.dropLast(2).map(\.title), report.previous.cashFlowRows(previous: report.current, in: .english).map(\.title))
        XCTAssertEqual(inHand.suffix(2).map(\.title), ["Cash at the start", "Cash at the end"])
        XCTAssertEqual(inHand.last, StatementRow(title: "Cash at the end", current: closing, previous: Money(4_000_000), style: .total))
        XCTAssertEqual(inHand[inHand.count - 2].current, closing - report.previous.netCashFlow)
        XCTAssertEqual(inHand[inHand.count - 2].previous, Money(4_000_000) - report.current.netCashFlow)
        XCTAssertEqual(
            report.previous.cashFlowRows(previous: nil, closingCash: (closing, Money(1)), in: .english).last?.previous, nil,
            "no previous period, no previous cash"
        )

        let sheet = world.balanceSheet()
        let rows = sheet.rows(previous: nil, in: .english)
        XCTAssertEqual(rows.map(\.title), [
            "Assets", "Cash", "Track and structures", "Stations", "Trains and cars", "Total assets", "Liabilities and equity", "Loan",
            "Equity", "Total liabilities and equity",
        ])
        XCTAssertEqual(rows[5].current, rows[9].current, "assets equal liabilities and equity")
        XCTAssertEqual(rows[4].current, Money(432_000 - 120))
        XCTAssertEqual(sheet.depreciationText(of: .rollingStock, in: .english), "Trains and cars: cost \(Money(432_000).moneyText), written down \(Money(100).moneyText)")
        XCTAssertEqual(sheet.depreciationText(of: .stations, in: .traditionalChinese), "車站：成本 \(Money(720_000).moneyText)，累計折舊 \(Money(100).moneyText)")
        XCTAssertNil(world.unrecordedAssetsText(in: .english))
    }

    func testTaxShowsWhereThereWasSome() throws {
        // Decision 131: NT$750,000 of fares on a day with NT$42 of interest
        // and NT$2.30 of depreciation: NT$749,955.70 before tax, half of what
        // is beyond NT$300,000 in tax (decision 499: every amount times 3).
        var world = try world()
        try world.advance(ticks: 1)
        let fares = Money(75_000_000)
        world.write(LedgerEntry(
            kind: .hourlyNet, time: world.clock.now, amount: fares,
            breakdown: [
                LedgerLine(item: .fareRevenue, amount: fares), LedgerLine(item: .operatingCost, amount: .zero),
                LedgerLine(item: .maintenanceCost, amount: .zero),
            ],
            crowding: CrowdingMetrics(crowdedStations: 0, fullTrains: 0, maxWaiting: 0, maxLoad: 0)
        ), day: 0)
        try world.advance(ticks: 1_440)
        let report = world.financeReport(.day)
        let income = report.previous.incomeStatementRows(previous: report.current, in: .english)
        XCTAssertEqual(income.map(\.title), [
            "Fares", "Of which business tax", "Operating", "Maintenance", "Energy", "Staff", "Operating profit", "Loan interest", "Depreciation",
            "Assets written off", "Profit before tax", "Income tax", "Net profit",
        ])
        // Decision 739: five 105ths of the NT$750,000 of fares, NT$35,714,
        // shown and not added up.
        XCTAssertEqual(income[1], StatementRow(title: "Of which business tax", current: Money(3_571_400), previous: .zero, style: .note))
        XCTAssertEqual(income[10], StatementRow(title: "Profit before tax", current: Money(74_995_570), previous: .zero, style: .subtotal))
        XCTAssertEqual(income[11].current, Money(-22_497_800))
        XCTAssertEqual(income.last?.current, Money(74_995_570 - 22_497_800))
        let items = income.filter { $0.style == .item }.compactMap(\.current)
        XCTAssertEqual(items.reduce(Money.zero, +), income.last?.current)
        XCTAssertEqual(
            report.previous.incomeStatementRows(previous: nil, in: .traditionalChinese).suffix(3).map(\.title), ["稅前淨利", "營利事業所得稅", "本期淨利"]
        )

        let cash = report.previous.cashFlowRows(previous: report.current, in: .traditionalChinese)
        XCTAssertEqual(cash.map(\.title).prefix(6), ["營業活動之現金流量", "票價收入", "營運支出", "利息支出", "所得稅支出", "營業活動淨額"])
        XCTAssertEqual(cash[4].current, Money(-22_497_800))
        let flows = cash.filter { $0.style == .item }.compactMap(\.current)
        XCTAssertEqual(flows.reduce(Money.zero, +), cash.last?.current)
        // Decision 739: the simple rules' tax says it is the daily one.
        XCTAssertEqual(LedgerEntry.Kind.dailyTax.displayName(in: .traditionalChinese), "所得稅（每日結算）")
        XCTAssertEqual(LedgerItem.incomeTax.displayName(in: .english), "Income tax")
        XCTAssertEqual(
            CompanyAccounts.taxTermsText(in: .english), "Income tax (daily): 50% of each day's profit beyond \(Money(30_000_000).moneyText), paid at midnight"
        )
        XCTAssertEqual(CompanyAccounts.taxTermsText(in: .traditionalChinese), "所得稅（每日結算）：每天獲利超過 \(Money(30_000_000).moneyText) 的部分繳 50%，午夜支付")
    }

    func testAClosedYearHasItsTitleAndHeadline() throws {
        var world = try world()
        try world.advance(ticks: 365 * 1_440 + 1)
        let year = try XCTUnwrap(world.lastClosedYear)
        XCTAssertEqual(year.titleText(in: .english), "Year 1 closing")
        XCTAssertEqual(year.titleText(in: .traditionalChinese), "第 1 年度決算")
        // 365 days of NT$42 interest (decision 499: NT$14 times 3) and 230
        // cents of depreciation (this test's own costs, not scaled): NT$15,330
        // and NT$839.50, a loss of NT$16,169.50; equity NT$100,000 less that.
        XCTAssertEqual(year.headlineText(in: .english), "Net loss \(Money(1_616_950).moneyText) · equity \(Money(8_383_050).moneyText)")
        XCTAssertEqual(year.headlineText(in: .traditionalChinese), "本期淨損 \(Money(1_616_950).moneyText) · 權益 \(Money(8_383_050).moneyText)")
    }

    func testWhatWasBuiltBeforeCostsWereKeptIsNoted() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 16_384, height: 8_192), economy: GameEconomy(balance: 10_000_000, costs: Self.costs))
        try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_048))
        world.setEconomyMode(.management)
        XCTAssertEqual(world.unrecordedAssetsText(in: .english), "1 track, station or train items have no purchase cost on record and are listed at \(Money(0).moneyText).")
        XCTAssertEqual(world.unrecordedAssetsText(in: .traditionalChinese), "有 1 項軌道、車站或列車沒有購置成本紀錄，以 \(Money(0).moneyText) 列帳。")
    }

    @MainActor
    func testTheSessionNoticesAYearThatClosesWhileItRuns() throws {
        var world = try world()
        try world.advance(ticks: 364 * 1_440)
        world.setSpeed(.normal)
        let session = GameSession(world: world)
        // The secretary room (decision 175) would pause for a debt or a
        // month's close; this test is about the year.
        session.pausesForImportantEvents = false
        session.monthlyReportMode = .off
        XCTAssertNil(session.yearEndYear)
        // `normal` runs a game minute a 100 ms tick; five ticks a step.
        for _ in 0..<288 {
            session.advance(realElapsed: GameSession.maximumStepDuration)
            XCTAssertNil(session.yearEndYear)
        }
        // The step past midnight closes the year.
        session.advance(realElapsed: GameSession.maximumStepDuration)
        XCTAssertEqual(session.yearEndYear, 0)
        XCTAssertEqual(session.yearEndStatement, session.world.accounts.years.last)
        session.dismissYearEnd()
        XCTAssertNil(session.yearEndYear)
        XCTAssertNil(session.yearEndStatement)
        // A loaded game whose year closed before shows nothing.
        XCTAssertNil(GameSession(world: session.world).yearEndYear)
    }

    /// Decision 130: a period that sold a building shows what it brought in,
    /// its book value and the gain or loss in the income statement, and the
    /// cash in the investing activities; one that sold none shows neither.
    func testABuildingSoldShowsInBothStatements() throws {
        // A house on empty land, 2,048,000 + 256,000, sold at once for 95%
        // of its land, 243,200.
        var world = try makeWorld(width: 20_480, height: 20_480, balance: 100_000_000)
        world.setEconomyMode(.management)
        let id = try world.placeBuilding(.house, at: PlanPoint(x: 5_000, y: 5_000)).id
        let bought = world.financeReport(.day).current
        XCTAssertFalse(bought.incomeStatementRows(previous: nil, in: .english).map(\.title).contains("Buildings sold"))
        XCTAssertFalse(bought.cashFlowRows(previous: nil, in: .english).map(\.title).contains("Buildings sold"))
        try world.sellPlacedBuilding(id)
        let summary = world.financeReport(.day).current
        let income = summary.incomeStatementRows(previous: nil, in: .english)
        let rows = Dictionary(uniqueKeysWithValues: income.map { ($0.title, $0.current) })
        XCTAssertEqual(rows["Buildings sold"], 729_600)
        XCTAssertEqual(rows["Their book value"], -6_912_000)
        XCTAssertEqual(rows["Gain or loss on sale (realized)"], -6_182_400)
        XCTAssertEqual(rows["Net profit"], -6_182_400)
        XCTAssertEqual(income.last?.title, "Net profit")
        let cash = summary.cashFlowRows(previous: nil, in: .traditionalChinese)
        let investing = Dictionary(uniqueKeysWithValues: cash.map { ($0.title, $0.current) })
        XCTAssertEqual(investing["出售建物收入"], 729_600)
        XCTAssertEqual(investing["投資活動淨額"], 729_600 - 6_912_000)
        XCTAssertEqual(investing["本期現金淨增減"], world.economy.balance - 100_000_000)
        // A later period beside it shows the rows too, at 0.
        let next = world.accounts.report(.day, day: 1)
        XCTAssertEqual(next.current.incomeStatementRows(previous: next.previous, in: .traditionalChinese)
            .first { $0.title == "出售建物損益（已實現）" }?.previous, -6_182_400)
    }

    /// A player's report from an iPhone held sideways: the side panel's
    /// columns broke "$ 3,269,858" over two lines. An amount is shown in
    /// full, or short where the full ones do not fit, never broken.
    func testAnAmountIsInFullOrShortNeverBroken() {
        XCTAssertEqual(StatementRow.amountText(Money(326_985_800), short: false, in: .english), "\(Money(326_985_800).moneyText)")
        XCTAssertEqual(StatementRow.amountText(Money(326_985_800), short: true, in: .english), "\(TrainRoster.shortMoney(Money(330_000_000), in: .english))")
        XCTAssertEqual(StatementRow.amountText(Money(-420_586_700), short: false, in: .english), "\(Money(-420_586_700).moneyText)")
        XCTAssertEqual(StatementRow.amountText(Money(-420_586_700), short: true, in: .english), "\(TrainRoster.shortMoney(Money(-420_000_000), in: .english))")
        XCTAssertEqual(StatementRow.amountText(Money(-1_612_000), short: true, in: .english), "\(TrainRoster.shortMoney(Money(-1_600_000), in: .english))")
        XCTAssertEqual(StatementRow.amountText(.zero, short: true, in: .english), "\(TrainRoster.shortMoney(Money(0), in: .english))")
        XCTAssertEqual(StatementRow.amountText(nil, short: false, in: .english), "—")
        XCTAssertEqual(StatementRow.amountText(nil, short: true, in: .english), "—")
    }
    /// Decision 734: with the annual taxes the footer says how the year's
    /// tax is worked out, what this year owes so far and what is due, and
    /// the balance sheet lists the tax owed.
    func testTheAnnualTaxesAreExplainedAndOwed() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: Self.costs),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        world.setAnnualTaxes(true)
        try world.advance(ticks: 364 * 1_440 + 1)
        let fares = Money(90_000_000)
        world.write(LedgerEntry(
            kind: .hourlyNet, time: world.clock.now, amount: fares,
            breakdown: [
                LedgerLine(item: .fareRevenue, amount: fares), LedgerLine(item: .operatingCost, amount: .zero),
                LedgerLine(item: .maintenanceCost, amount: .zero),
            ],
            crowding: CrowdingMetrics(crowdedStations: 0, fullTrains: 0, maxWaiting: 0, maxLoad: 0)
        ), day: world.dayIndex(of: world.clock.now))
        XCTAssertEqual(
            world.taxTermsText(in: .traditionalChinese),
            "營利事業所得稅：每年結算一次，全年稅前淨利 \(Money(12_000_000).moneyText) 以下免稅，超過的課 20%，隔年 5 月底繳。今年到目前預估 \(Money(18_000_000).moneyText)"
                + "。房屋稅：車站與建物價值的 3%，5 月底繳；地價稅：買下土地的 1%，11 月底繳。照現在算：\(Money.zero.moneyText)、\(Money.zero.moneyText)"
        )
        try world.advance(ticks: 1_440)
        XCTAssertEqual(
            world.taxTermsText(in: .english),
            "Income tax: 20% of the year's profit before tax, none up to \(Money(12_000_000).moneyText), worked out as the year closes and paid at the end of month 5 of the next. This year so far: \(Money.zero.moneyText)"
                + ". House tax: 3% of the stations and buildings, paid at the end of month 5; land tax: 1% of the land bought, paid at the end of month 11. As things stand: \(Money.zero.moneyText) and \(Money.zero.moneyText)"
                + ". Due at the end of month 5: \(Money(18_000_000).moneyText)"
        )
        let rows = world.balanceSheet().rows(previous: world.lastClosedYear?.closing, in: .traditionalChinese)
        let owed = try XCTUnwrap(rows.first { $0.title == "應付稅款" })
        XCTAssertEqual(owed.current, Money(18_000_000))
        XCTAssertEqual(owed.previous, Money(18_000_000))
        XCTAssertEqual(rows.last?.current, world.balanceSheet().totalAssets)
        XCTAssertEqual(LedgerEntry.Kind.annualIncomeTax.displayName(in: .traditionalChinese), "營利事業所得稅（年度）")
        // Without them, the daily terms as before.
        world.setAnnualTaxes(false)
        XCTAssertEqual(world.taxTermsText(in: .english), CompanyAccounts.taxTermsText(in: .english))
    }
}
