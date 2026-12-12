import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1351 (`LEGACY-UX-LOAN-FREIGHT-HKAE-POLISH`):
/// 1. Presentation-layer stale-quote protection for term loans, early
///    repayments and revolving loan steps.
/// 2. Read-only freight fill-up and next-delivery ETA estimates (E07 essence).
/// 3. Hong Kong Airport Express shared-corridor acquisition card notice across
///    English, Traditional Chinese and Japanese (realistic vs simple rules).
final class LegacyOpsUX1351Tests: XCTestCase {
    private static let step = CompanyAccounts.loanStep
    private static let trackLine = TestLine(tiles: 9, row: 1)
    private static let alpha = StationID(rawValue: 1)
    private static let beta = StationID(rawValue: 2)

    private func loanWorld(balance: Money = 2_000_000_000, trainCost: Money = 5_000) throws -> GameWorld {
        var world = GameWorld(
            bounds: try WorldBounds(width: 8_192, height: 6_144),
            economy: GameEconomy(balance: balance, costs: ConstructionCosts(track: 100, station: 1_000, train: trainCost)),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        return world
    }

    private func freightWorld(industrialJobs: Int64 = 100) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 9_216, height: 2_048),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        try Self.trackLine.build(in: &world)
        try Self.trackLine.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        try Self.trackLine.buildStation(named: "Beta", beside: 5, at: 0, in: &world)
        if industrialJobs > 0 {
            try world.setLand([LandCell(row: 0, column: 0, use: .industrial, residents: 0, jobs: industrialJobs)])
        }
        world.enableFreight()
        return world
    }

    // MARK: - 1. Loan Stale-Quote Protection

    @MainActor
    func testTermLoanQuoteSameDayAdvanceIsNotBlocked() throws {
        var world = try loanWorld()
        let snapshot = try XCTUnwrap(world.termLoanQuoteSnapshot(principal: Money(300_000_000), years: 2))
        // Advancing within the same day without material change must not falsely block.
        try world.advance(ticks: 30)
        XCTAssertEqual(world.validateTermLoanQuote(snapshot), .current)
        XCTAssertNil(TermLoanQuoteCheck.current.noticeText(in: .english))

        let session = GameSession(world: world)
        let result = session.takeTermLoan(matching: snapshot)
        XCTAssertEqual(result, .current)
        XCTAssertEqual(session.world.accounts.termLoans.count, 1)
        XCTAssertEqual(session.world.accounts.termLoans.first?.principal, Money(300_000_000))
        XCTAssertEqual(session.message?.kind, .success)
    }

    @MainActor
    func testTermLoanQuoteCrossingMidnightFlagsUpdatedDueDayAndBlocksStaleSign() throws {
        var world = try loanWorld()
        let snapshot = try XCTUnwrap(world.termLoanQuoteSnapshot(principal: Money(300_000_000), years: 2))
        try world.advance(ticks: 1_440)

        let check = world.validateTermLoanQuote(snapshot)
        guard case .updated(let refreshed, let reasons) = check else {
            return XCTFail("Expected updated quote after crossing midnight, got \(check)")
        }
        XCTAssertTrue(reasons.contains(.dueDayChanged))
        XCTAssertEqual(refreshed.dueDay, snapshot.dueDay + 1)
        XCTAssertEqual(refreshed.principal, snapshot.principal)

        // All three languages provide distinct, non-empty notices.
        let en = try XCTUnwrap(check.noticeText(in: .english))
        let zh = try XCTUnwrap(check.noticeText(in: .traditionalChinese))
        let ja = try XCTUnwrap(check.noticeText(in: .japanese))
        XCTAssertTrue(en.contains("Quote updated"))
        XCTAssertTrue(zh.contains("報價已更新"))
        XCTAssertNotEqual(ja, en)

        // Session refuses the stale quote without borrowing, then accepts the refreshed quote.
        let session = GameSession(world: world, language: .traditionalChinese)
        let blocked = session.takeTermLoan(matching: snapshot)
        XCTAssertFalse(blocked.isCurrent)
        XCTAssertTrue(session.world.accounts.termLoans.isEmpty)
        XCTAssertEqual(session.message?.kind, .failure)

        let signed = session.takeTermLoan(matching: refreshed)
        XCTAssertEqual(signed, .current)
        XCTAssertEqual(session.world.accounts.termLoans.count, 1)
    }

    @MainActor
    func testTermLoanQuoteCreditDropClampsAndRejectsStalePrincipal() throws {
        // Start with NT$20,000,000 balance (max credit NT$9,900,000), then spend NT$10,000,000 on a train.
        // Note: a new train is booked as an asset at purchase cost, so reduce equity by borrowing a
        // term loan first so remaining credit shrinks below the previously quoted maximum.
        var world = try loanWorld(balance: 2_000_000_000)
        let maxPrincipal = world.termLoanBoard().credit.maximumPrincipal
        let snapshot = try XCTUnwrap(world.termLoanQuoteSnapshot(principal: maxPrincipal, years: 1))

        // Another loan uses part of the credit limit while the player stayed on the panel.
        try world.takeTermLoan(principal: Money(300_000_000), years: 1)
        let check = world.validateTermLoanQuote(snapshot)
        guard case .updated(let refreshed, let reasons) = check else {
            return XCTFail("Expected clamped principal update, got \(check)")
        }
        XCTAssertTrue(reasons.contains(.principalClamped))
        XCTAssertLessThan(refreshed.principal, snapshot.principal)

        let session = GameSession(world: world)
        let blocked = session.takeTermLoan(matching: snapshot)
        XCTAssertFalse(blocked.isCurrent)
        XCTAssertEqual(session.world.accounts.termLoans.count, 1, "stale confirmation must not sign a second loan")
    }

    func testTermLoanQuoteDetectsRateDriftAndUnavailableStates() throws {
        var world = try loanWorld()
        let live = try XCTUnwrap(world.termLoanQuoteSnapshot(principal: Money(300_000_000), years: 2))
        let staleRate = TermLoanQuoteSnapshot(
            day: live.day,
            principal: live.principal,
            years: live.years,
            rate: live.rate - 10,
            interest: live.interest,
            dueDay: live.dueDay,
            maximumPrincipal: live.maximumPrincipal,
            freeSlots: live.freeSlots
        )
        let rateCheck = world.validateTermLoanQuote(staleRate)
        guard case .updated(_, let reasons) = rateCheck else {
            return XCTFail("Expected rate drift to trigger update")
        }
        XCTAssertTrue(reasons.contains(.rateChanged))
        XCTAssertNotEqual(rateCheck.noticeText(in: .japanese), rateCheck.noticeText(in: .english))

        // Free play makes the quote unavailable.
        world.setEconomyMode(.free)
        let freeCheck = world.validateTermLoanQuote(live)
        XCTAssertEqual(freeCheck, .unavailable(.freePlay))
        XCTAssertNotEqual(freeCheck.noticeText(in: .japanese), freeCheck.noticeText(in: .english))

        // Exhausting credit limit makes the quote unavailable (.noCredit).
        var exhausted = try loanWorld()
        try exhausted.takeTermLoan(principal: exhausted.termLoanBoard().credit.maximumPrincipal, years: 1)
        let noCredit = exhausted.validateTermLoanQuote(live)
        XCTAssertEqual(noCredit, .unavailable(.noCredit))
        XCTAssertNotEqual(noCredit.noticeText(in: .japanese), noCredit.noticeText(in: .english))
    }

    @MainActor
    func testTermLoanEarlyRepaymentQuoteGuardHandlesMidnightAndShortfall() throws {
        var world = try loanWorld(balance: 2_000_000_000, trainCost: 2_100_000_000)
        try world.takeTermLoan(principal: Money(300_000_000), years: 2)
        let snapshot = try XCTUnwrap(world.termLoanRepaymentSnapshot(for: 1))

        // Same-day advance stays valid.
        try world.advance(ticks: 15)
        XCTAssertEqual(world.validateTermLoanRepaymentQuote(snapshot), .current)

        // Crossing 7 days changes elapsed days & early repayment cost.
        try world.advance(ticks: 7 * 1_440)
        let staleCheck = world.validateTermLoanRepaymentQuote(snapshot)
        guard case .updated(let refreshed) = staleCheck else {
            return XCTFail("Expected updated repayment quote after 7 days, got \(staleCheck)")
        }
        XCTAssertGreaterThan(refreshed.total, snapshot.total)
        XCTAssertNotEqual(staleCheck.noticeText(in: .japanese), staleCheck.noticeText(in: .english))

        let session = GameSession(world: world)
        XCTAssertFalse(session.repayTermLoanEarly(matching: snapshot).isCurrent)
        XCTAssertEqual(session.world.accounts.termLoans.count, 1)

        // Insufficient cash after buying an expensive train is caught with shortfall.
        var cashShort = world
        try cashShort.purchaseTrain(named: "Expensive")
        let shortCheck = cashShort.validateTermLoanRepaymentQuote(refreshed)
        guard case .insufficientFunds(let shortfall, _) = shortCheck else {
            return XCTFail("Expected insufficient funds, got \(shortCheck)")
        }
        XCTAssertGreaterThan(shortfall, .zero)
        XCTAssertNotEqual(shortCheck.noticeText(in: .japanese), shortCheck.noticeText(in: .english))

        // Repaying with the refreshed quote succeeds, and a duplicate submission sees .alreadySettled.
        XCTAssertEqual(session.repayTermLoanEarly(matching: refreshed), .current)
        XCTAssertTrue(session.world.accounts.termLoans.isEmpty)
        let duplicate = session.repayTermLoanEarly(matching: refreshed)
        XCTAssertEqual(duplicate, .alreadySettled)
        XCTAssertNotEqual(duplicate.noticeText(in: .japanese), duplicate.noticeText(in: .english))
    }

    @MainActor
    func testRevolvingLoanStepQuoteGuardRejectsDriftedInterest() throws {
        var world = try loanWorld()
        let live = try XCTUnwrap(world.loanStepQuoteSnapshot())
        XCTAssertEqual(world.validateLoanStepQuote(live), .current)

        let drifted = LoanStepQuoteSnapshot(
            day: live.day,
            amount: live.amount,
            dailyInterest: live.dailyInterest + Money(100),
            currentLoan: live.currentLoan
        )
        let check = world.validateLoanStepQuote(drifted)
        guard case .updated(let refreshed) = check else {
            return XCTFail("Expected updated revolving loan quote, got \(check)")
        }
        XCTAssertEqual(refreshed, live)
        XCTAssertNotEqual(check.noticeText(in: .japanese), check.noticeText(in: .english))

        let session = GameSession(world: world)
        XCTAssertFalse(session.borrowLoanStep(matching: drifted).isCurrent)
        XCTAssertEqual(session.world.accounts.loan, .zero)

        XCTAssertEqual(session.borrowLoanStep(matching: refreshed), .current)
        XCTAssertEqual(session.world.accounts.loan, Self.step)

        world.setEconomyMode(.free)
        let unavailable = world.validateLoanStepQuote(live)
        XCTAssertEqual(unavailable, .unavailable)
        XCTAssertNotEqual(unavailable.noticeText(in: .japanese), unavailable.noticeText(in: .english))
    }

    // MARK: - 2. Freight Full-Warehouse & Next-Delivery ETA (E07)

    func testFreightDurationFormattingAcrossLanguages() {
        XCTAssertEqual(FreightForecastDuration.text(minutes: 0, in: .english), "1 min")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 45, in: .traditionalChinese), "45 分鐘")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 120, in: .english), "2 h")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 150, in: .traditionalChinese), "2 小時 30 分")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 2_880, in: .english), "2 d")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 2_880, in: .japanese), "2日")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 3_060, in: .traditionalChinese), "2 天 3 小時")
        XCTAssertEqual(FreightForecastDuration.text(minutes: 3_060, in: .japanese), "2日3時間")
    }

    func testFreightYardForecastBoundariesEmptyWaitingFullAndNoSupply() throws {
        // 100 industrial jobs -> 50 t/day supply, stockLimit = 2,000 t.
        var world = try freightWorld(industrialJobs: 100)
        XCTAssertNil(world.freightYardForecast(at: Self.alpha))
        try world.buildFreightFacility(at: Self.alpha)

        // Empty unserved yard: 2,000 t / 50 t/day = 40 days = 57,600 min.
        let empty = try XCTUnwrap(world.freightYardForecast(at: Self.alpha))
        XCTAssertEqual(empty.remainingCapacity, Freight.stockLimit)
        XCTAssertEqual(empty.dailySupplyTons, 50)
        XCTAssertEqual(empty.dailyHaulageTons, 0)
        XCTAssertEqual(empty.minutesUntilFull, 57_600)
        XCTAssertNil(empty.nextDeliveryMinutes)
        XCTAssertFalse(empty.isFull)
        XCTAssertNotEqual(empty.summaryText(in: .japanese), empty.summaryText(in: .english))
        // Empty unserved yard keeps original two-line freightYardText.
        XCTAssertEqual(
            world.freightYardText(at: Self.alpha, in: .english)?.components(separatedBy: "\n").count,
            2
        )

        // Half-full waiting yard: 1,000 t remaining -> 20 days = 28,800 min, shown in freightYardText.
        world.freight?.facilities[0].stock = 1_000
        let half = try XCTUnwrap(world.freightYardForecast(at: Self.alpha))
        XCTAssertEqual(half.remainingCapacity, 1_000)
        XCTAssertEqual(half.minutesUntilFull, 28_800)
        XCTAssertEqual(
            world.freightYardText(at: Self.alpha, in: .english)?.components(separatedBy: "\n").count,
            3
        )

        // Full yard: 0 t free, minutesUntilFull == 0.
        world.freight?.facilities[0].stock = Freight.stockLimit
        let full = try XCTUnwrap(world.freightYardForecast(at: Self.alpha))
        XCTAssertTrue(full.isFull)
        XCTAssertEqual(full.remainingCapacity, 0)
        XCTAssertEqual(full.minutesUntilFull, 0)
        XCTAssertTrue(full.summaryText(in: .english).contains("Yard full"))
        XCTAssertTrue(full.summaryText(in: .traditionalChinese).contains("貨場已滿"))
        XCTAssertNotEqual(full.summaryText(in: .japanese), full.summaryText(in: .english))

        // Yard with no nearby industry and no freight line: never fills.
        var noIndustry = try freightWorld(industrialJobs: 0)
        try noIndustry.buildFreightFacility(at: Self.alpha)
        let quiet = try XCTUnwrap(noIndustry.freightYardForecast(at: Self.alpha))
        XCTAssertNil(quiet.minutesUntilFull)
        XCTAssertNil(quiet.nextDeliveryMinutes)
        XCTAssertNotEqual(quiet.summaryText(in: .japanese), quiet.summaryText(in: .english))
    }

    func testFreightLineAndYardForecastWithScheduledTrain() throws {
        var world = try freightWorld(industrialJobs: 100)
        try world.buildFreightFacility(at: Self.alpha)
        try world.buildFreightFacility(at: Self.beta)
        let line = try world.createLine(named: "Goods", stops: [Self.alpha, Self.beta]).id
        try world.setLineFreight(line, to: true)
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "F1").id
        try world.setTrainCars(train, to: 3)
        try world.assignTrain(train, to: line)

        let lineForecast = try XCTUnwrap(world.freightLineForecast(line))
        XCTAssertEqual(lineForecast.trainCount, 1)
        XCTAssertEqual(lineForecast.perTrainCapacity, 120)
        XCTAssertNotNil(lineForecast.headwayMinutes)
        XCTAssertNotNil(lineForecast.nextDeliveryMinutes)
        XCTAssertGreaterThan(lineForecast.dailyHaulageTons, 50)
        XCTAssertNil(lineForecast.soonestFullYardMinutes, "haulage exceeds 50 t/day supply")

        let yardForecast = try XCTUnwrap(world.freightYardForecast(at: Self.alpha))
        XCTAssertNil(yardForecast.minutesUntilFull)
        XCTAssertEqual(yardForecast.nextDeliveryMinutes, lineForecast.nextDeliveryMinutes)
        XCTAssertNotEqual(yardForecast.summaryText(in: .japanese), yardForecast.summaryText(in: .english))
        XCTAssertNotEqual(lineForecast.summaryText(in: .japanese), lineForecast.summaryText(in: .english))

        // Economy panel one-line summary and freightLineText surface the forecast.
        let economyLine = try XCTUnwrap(world.freightForecastSummaryText(in: .traditionalChinese))
        XCTAssertTrue(economyLine.contains("Alpha"))
        let lineText = try XCTUnwrap(world.freightLineText(line, in: .traditionalChinese))
        XCTAssertTrue(lineText.contains("下班送達約"))
        XCTAssertNotEqual(world.freightLineText(line, in: .japanese), world.freightLineText(line, in: .english))
    }

    // MARK: - 3. Hong Kong Airport Express Shared-Corridor Acquisition Note

    func testHongKongAirportExpressCorridorNoteTrilingualAndRuleAware() throws {
        let ael = RealBranchLine(
            network: "AEL",
            english: "Airport Express",
            chinese: "機場快綫",
            stops: ["香港", "九龍", "青衣", "機場", "博覽館"],
            system: "hkmtr"
        )
        let tcl = RealBranchLine(
            network: "TCL",
            english: "Tung Chung Line",
            chinese: "東涌綫",
            stops: ["香港", "九龍", "奧運", "南昌", "荔景", "青衣", "欣澳", "東涌"],
            system: "hkmtr"
        )
        let drl = RealBranchLine(
            network: "DRL",
            english: "Disneyland Resort Line",
            chinese: "迪士尼綫",
            stops: ["欣澳", "迪士尼"],
            system: "hkmtr"
        )
        let pingxi = RealBranchLine(
            network: "PINGXI",
            english: "Pingxi Line",
            chinese: "平溪線",
            stops: ["瑞芳", "十分", "菁桐"]
        )

        let bundled = RealLineBundle([tcl, ael])
        let soloAEL = RealLineBundle([ael])
        let soloTCL = RealLineBundle([tcl])
        let soloDRL = RealLineBundle([drl])
        let soloPingxi = RealLineBundle([pingxi])

        // Realistic signalling (blockSections == true): shared track west of Tsing Yi across Tsing Ma Bridge.
        let realisticZH = try XCTUnwrap(bundled.corridorNoteText(blockSections: true, in: .traditionalChinese))
        let realisticEN = try XCTUnwrap(bundled.corridorNoteText(blockSections: true, in: .english))
        let realisticJA = try XCTUnwrap(bundled.corridorNoteText(blockSections: true, in: .japanese))
        XCTAssertEqual(realisticZH, "寫實號誌規則下，若已擁有東涌綫，青衣以西會與東涌綫共用軌道過青馬大橋。")
        XCTAssertTrue(realisticEN.contains("Tung Chung Line"))
        XCTAssertTrue(realisticEN.contains("Tsing Ma Bridge"))
        XCTAssertNotEqual(realisticJA, realisticEN)
        XCTAssertTrue(realisticJA.contains("東涌線"))
        XCTAssertTrue(realisticJA.contains("青馬大橋"))
        XCTAssertEqual(soloAEL.corridorNoteText(blockSections: true, in: .traditionalChinese), realisticZH)

        // Simple rules (blockSections == false): independent track, no false shared-track promise.
        let simpleZH = try XCTUnwrap(bundled.corridorNoteText(blockSections: false, in: .traditionalChinese))
        let simpleEN = try XCTUnwrap(bundled.corridorNoteText(blockSections: false, in: .english))
        let simpleJA = try XCTUnwrap(bundled.corridorNoteText(blockSections: false, in: .japanese))
        XCTAssertTrue(simpleZH.contains("簡單規則"))
        XCTAssertTrue(simpleZH.contains("不與東涌綫共軌"))
        XCTAssertTrue(simpleEN.contains("simple rules"))
        XCTAssertTrue(simpleEN.contains("does not share track"))
        XCTAssertNotEqual(simpleJA, simpleEN)
        XCTAssertTrue(simpleJA.contains("簡易ルール"))

        // Non-AEL bundles return nil.
        XCTAssertNil(soloTCL.corridorNoteText(blockSections: true, in: .traditionalChinese))
        XCTAssertNil(soloDRL.corridorNoteText(blockSections: true, in: .english))
        XCTAssertNil(soloPingxi.corridorNoteText(blockSections: false, in: .japanese))

        // Offer and bundle-offer wrappers delegate consistently.
        let offer = RealLineOffer(line: ael, acquisition: nil, price: nil, problem: nil)
        let bundleOffer = RealLineBundleOffer(bundle: soloAEL, offers: [offer])
        XCTAssertEqual(offer.corridorNoteText(blockSections: true, in: .traditionalChinese), realisticZH)
        XCTAssertEqual(bundleOffer.corridorNoteText(blockSections: false, in: .english), simpleEN)
        let tclOffer = RealLineOffer(line: tcl, acquisition: nil, price: nil, problem: nil)
        XCTAssertNil(tclOffer.corridorNoteText(blockSections: true, in: .english))
    }
}
