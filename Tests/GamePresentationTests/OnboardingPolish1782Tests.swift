import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1782 (`FIRST-15-MIN-ONBOARDING-POLISH`): unit tests for
/// loan-aware acquisition shortfall copy, rounded step loan planning, and
/// one-tap borrow-and-buy acquisition via existing `.borrow` + acquire commands.
@MainActor
final class OnboardingPolish1782Tests: XCTestCase {
    private static let step = CompanyAccounts.loanStep // NT$300,000 = 30_000_000 cents

    private func syntheticOffer(total: Money) -> (line: RealLineOffer, bundle: RealLineBundleOffer) {
        let branch = RealBranchLine(network: "TEST", english: "Test Line", chinese: "測試線", stops: ["甲", "乙"])
        let price = RealLineAcquisitionPrice(land: .zero, building: total, trains: .zero, riders: .zero)
        let offer = RealLineOffer(line: branch, acquisition: nil, price: price, problem: nil)
        let bundle = RealLineBundleOffer(bundle: RealLineBundle([branch]), offers: [offer])
        return (offer, bundle)
    }

    // MARK: - RealLineLoanPlan calculation

    func testLoanPlanRoundsUpShortfallToLoanStepAndComputesDailyInterest() {
        let price = Money(100_000_000) // NT$1,000,000

        // NT$100,000 (10 萬) short -> borrow NT$300,000 (30 萬, 1 step).
        let smallShort = RealLineLoanPlan.plan(
            price: price,
            cash: Money(90_000_000),
            availableLoan: CompanyAccounts.maximumLoan
        )
        XCTAssertEqual(smallShort?.borrowAmount, Self.step)
        XCTAssertEqual(smallShort?.dailyInterest, GameWorld.dailyLoanInterest(on: Self.step))

        // Exact NT$300,000 (30 萬) short -> borrow NT$300,000 (1 step).
        let exactStep = RealLineLoanPlan.plan(
            price: price,
            cash: Money(70_000_000),
            availableLoan: CompanyAccounts.maximumLoan
        )
        XCTAssertEqual(exactStep?.borrowAmount, Self.step)

        // NT$300,000.01 short -> rounds up to NT$600,000 (2 steps).
        let justOverOneStep = RealLineLoanPlan.plan(
            price: price,
            cash: Money(69_999_999),
            availableLoan: CompanyAccounts.maximumLoan
        )
        XCTAssertEqual(justOverOneStep?.borrowAmount, Money(60_000_000))
        XCTAssertEqual(justOverOneStep?.dailyInterest, GameWorld.dailyLoanInterest(on: Money(60_000_000)))

        // Incremental daily interest respects existing debt.
        let existing = Money(300_000_000)
        let withExistingDebt = RealLineLoanPlan.plan(
            price: price,
            cash: Money(90_000_000),
            availableLoan: CompanyAccounts.maximumLoan - existing,
            currentLoan: existing
        )
        XCTAssertEqual(withExistingDebt?.borrowAmount, Self.step)
        XCTAssertEqual(
            withExistingDebt?.dailyInterest,
            GameWorld.dailyLoanInterest(on: existing + Self.step) - GameWorld.dailyLoanInterest(on: existing)
        )

        // Negative cash balance counts full gap (price - cash).
        let negativeCash = RealLineLoanPlan.plan(
            price: Money(10_000_000),
            cash: Money(-10_000_000),
            availableLoan: CompanyAccounts.maximumLoan
        )
        XCTAssertEqual(negativeCash?.borrowAmount, Self.step)
    }

    func testLoanPlanReturnsNilWhenCashCoversOrExceedsLimit() {
        let price = Money(100_000_000)

        // Cash already enough (equal or greater).
        XCTAssertNil(RealLineLoanPlan.plan(price: price, cash: price, availableLoan: CompanyAccounts.maximumLoan))
        XCTAssertNil(RealLineLoanPlan.plan(price: price, cash: Money(120_000_000), availableLoan: CompanyAccounts.maximumLoan))

        // Shortfall directly exceeds available loan.
        XCTAssertNil(RealLineLoanPlan.plan(
            price: Money(2_000_000_000),
            cash: Money(100_000_000),
            availableLoan: CompanyAccounts.maximumLoan
        ))

        // Shortfall <= available loan, but rounding up to loanStep exceeds available loan.
        XCTAssertNil(RealLineLoanPlan.plan(
            price: price,
            cash: Money(90_000_000), // NT$100,000 short -> rounds up to NT$300,000
            availableLoan: Money(20_000_000) // NT$200,000 remaining
        ))

        // Zero available loan or non-positive step.
        XCTAssertNil(RealLineLoanPlan.plan(price: price, cash: Money(90_000_000), availableLoan: .zero))
        XCTAssertNil(RealLineLoanPlan.plan(price: price, cash: Money(90_000_000), availableLoan: Self.step, step: .zero))
    }

    func testLoanPlanRespectsWorldModeAndUnlimitedFunds() {
        let price = Money(100_000_000)
        var world = GameWorld.newGame(balance: Money(90_000_000))
        // New games start in management mode with full loan capacity.
        XCTAssertEqual(world.accounts.mode, .management)
        XCTAssertEqual(world.availableLoan, CompanyAccounts.maximumLoan)
        XCTAssertEqual(RealLineLoanPlan.plan(price: price, in: world)?.borrowAmount, Self.step)

        // Free play cannot borrow.
        world.setEconomyMode(.free)
        XCTAssertEqual(world.availableLoan, .zero)
        XCTAssertNil(RealLineLoanPlan.plan(price: price, in: world))

        // Unlimited funds cannot borrow either.
        world.setEconomyMode(.management)
        world.setUnlimitedFunds(true)
        XCTAssertEqual(world.availableLoan, .zero)
        XCTAssertNil(RealLineLoanPlan.plan(price: price, in: world))
    }

    // MARK: - Loan-aware shortfallText (3 scenarios + backwards compatibility + JA)

    func testShortfallTextCoversBorrowableInsufficientAndNoLimitCases() throws {
        let total = Money(100_000_000) // NT$1,000,000
        let balance = Money(80_000_000) // NT$200,000 short
        let (lineOffer, bundleOffer) = syntheticOffer(total: total)

        // Cash enough -> nil for both overloads.
        XCTAssertNil(lineOffer.shortfallText(balance: total, in: .traditionalChinese))
        XCTAssertNil(lineOffer.shortfallText(balance: total, availableLoan: Self.step, in: .traditionalChinese))
        XCTAssertNil(bundleOffer.shortfallText(balance: total, in: .english))
        XCTAssertNil(bundleOffer.shortfallText(balance: total, availableLoan: Self.step, in: .english))

        // Backwards-compatible balance-only overload stays concise.
        let short = Money(20_000_000).moneyText
        XCTAssertEqual(lineOffer.shortfallText(balance: balance, in: .traditionalChinese), "還差 \(short)。")
        XCTAssertEqual(bundleOffer.shortfallText(balance: balance, in: .english), "\(short) short of the price.")

        // 1) Can borrow enough (short NT$200,000, available NT$1,500,000).
        let ample = Money(150_000_000)
        let zhCanBorrow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: ample, in: .traditionalChinese))
        XCTAssertTrue(zhCanBorrow.contains("還差 \(short)"), zhCanBorrow)
        XCTAssertTrue(zhCanBorrow.contains(ample.moneyText), zhCanBorrow)
        XCTAssertTrue(zhCanBorrow.contains("財務"), zhCanBorrow)
        XCTAssertEqual(lineOffer.shortfallText(balance: balance, availableLoan: ample, in: .traditionalChinese), zhCanBorrow)

        let enCanBorrow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: ample, in: .english))
        XCTAssertTrue(enCanBorrow.contains("\(short) short of the price."), enCanBorrow)
        XCTAssertTrue(enCanBorrow.contains(ample.moneyText), enCanBorrow)
        XCTAssertTrue(enCanBorrow.contains("Finance"), enCanBorrow)

        let jaCanBorrow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: ample, in: .japanese))
        XCTAssertNotEqual(jaCanBorrow, enCanBorrow)
        XCTAssertTrue(jaCanBorrow.contains("財務"), jaCanBorrow)
        XCTAssertTrue(jaCanBorrow.contains(ample.moneyText), jaCanBorrow)

        // 2) Some loan capacity remains, but borrowing it all still falls short.
        let tooLow = Money(10_000_000) // NT$100,000 remaining vs NT$200,000 short
        let zhTooLow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: tooLow, in: .traditionalChinese))
        XCTAssertTrue(zhTooLow.contains("還差 \(short)"), zhTooLow)
        XCTAssertTrue(zhTooLow.contains(tooLow.moneyText), zhTooLow)
        XCTAssertTrue(zhTooLow.contains("仍不足"), zhTooLow)
        XCTAssertEqual(lineOffer.shortfallText(balance: balance, availableLoan: tooLow, in: .traditionalChinese), zhTooLow)

        let enTooLow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: tooLow, in: .english))
        XCTAssertTrue(enTooLow.contains("not enough"), enTooLow)
        XCTAssertTrue(enTooLow.contains(tooLow.moneyText), enTooLow)

        let jaTooLow = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: tooLow, in: .japanese))
        XCTAssertNotEqual(jaTooLow, enTooLow)
        XCTAssertTrue(jaTooLow.contains("全額借りても足りません"), jaTooLow)

        // 3) No loan capacity left (availableLoan == 0).
        let zhNoLoan = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: .zero, in: .traditionalChinese))
        XCTAssertTrue(zhNoLoan.contains("還差 \(short)"), zhNoLoan)
        XCTAssertTrue(zhNoLoan.contains("已達貸款上限"), zhNoLoan)
        XCTAssertEqual(lineOffer.shortfallText(balance: balance, availableLoan: .zero, in: .traditionalChinese), zhNoLoan)

        let enNoLoan = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: .zero, in: .english))
        XCTAssertTrue(enNoLoan.contains("Loan limit reached"), enNoLoan)

        let jaNoLoan = try XCTUnwrap(bundleOffer.shortfallText(balance: balance, availableLoan: .zero, in: .japanese))
        XCTAssertNotEqual(jaNoLoan, enNoLoan)
        XCTAssertTrue(jaNoLoan.contains("融資上限"), jaNoLoan)

        // Button title and interest note translate in Japanese without fallback.
        let plan = try XCTUnwrap(RealLineLoanPlan.plan(price: total, cash: balance, availableLoan: ample))
        XCTAssertNotEqual(plan.buttonTitle(in: .japanese), plan.buttonTitle(in: .english))
        XCTAssertNotEqual(plan.interestNote(in: .japanese), plan.interestNote(in: .english))
    }

    // MARK: - End-to-end GameWorld borrow + acquire

    func testBorrowAndAcquireRealLinesBorrowsExactStepAndBuysLine() throws {
        // Lay out Pingxi Line to measure its exact real price first.
        let probe = try RealLineAcquisitionTests.game(round: "PINGXI", rules: .simple)
        let pingxi = try XCTUnwrap(probe.buyableRealLines.first { $0.network == "PINGXI" })
        let probeBundle = probe.realLineBundle(of: pingxi)
        let probeOffer = probe.realLineBundleOffer(for: probeBundle)
        let price = try XCTUnwrap(probeOffer.price?.total)

        // Start a fresh management-mode game NT$100,000 (10 萬) short of the price.
        let shortfall = Money(10_000_000)
        let session = try RealLineAcquisitionTests.game(round: "PINGXI", balance: price - shortfall, rules: .simple)
        session.world.setEconomyMode(.management)
        let bundle = session.realLineBundle(of: pingxi)
        let offer = session.realLineBundleOffer(for: bundle)
        XCTAssertNil(offer.problem)
        XCTAssertEqual(offer.price?.total, price)

        let plan = try XCTUnwrap(offer.loanPlan(in: session.world))
        XCTAssertEqual(plan.borrowAmount, Self.step, "NT$100,000 short rounds up to one NT$300,000 loan step")
        XCTAssertEqual(plan.dailyInterest, GameWorld.dailyLoanInterest(on: Self.step))

        // Direct acquisition without borrowing is refused for want of funds.
        XCTAssertFalse(session.acquireRealLines(offer))
        XCTAssertNil(session.world.acquisition(of: "tra:PINGXI"))
        XCTAssertEqual(session.world.accounts.loan, .zero)

        // One-tap borrow-and-buy borrows NT$300,000 via existing `.borrow` and buys the line.
        XCTAssertTrue(session.borrowAndAcquireRealLines(offer), session.message?.text ?? "")
        XCTAssertNotNil(session.world.acquisition(of: "tra:PINGXI"))
        XCTAssertEqual(session.world.accounts.loan, Self.step)
        XCTAssertEqual(session.world.economy.balance, Self.step - shortfall)
        XCTAssertEqual(session.world.lines.count, 1)

        // Verify only existing PlayerCommand cases (.edit(.borrow) then .acquireRealLine) were logged.
        let nonRefused = session.commandLog.entries.filter { !$0.refused }.map(\.action)
        guard nonRefused.count >= 2 else {
            return XCTFail("Expected borrow + acquire commands in log, got \(nonRefused)")
        }
        XCTAssertEqual(nonRefused[nonRefused.count - 2], .command(.edit(.borrow(Self.step))))
        if case .command(.acquireRealLine) = nonRefused[nonRefused.count - 1] {
            // Expected existing single-line acquisition command.
        } else {
            XCTFail("Expected .acquireRealLine command, got \(nonRefused[nonRefused.count - 1])")
        }
    }
}
