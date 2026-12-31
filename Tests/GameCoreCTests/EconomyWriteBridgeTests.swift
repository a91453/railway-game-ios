import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 2475: the books told through the C interface are what iOS's
/// economy panel shows, its commands are GameCore's own, loans are signed and
/// repaid only at the terms shown, and a refusal leaves every byte of the save.
final class EconomyWriteBridgeTests: XCTestCase {
    private struct Credit: Decodable { let limit, outstanding, maximumPrincipal: Money; let freeSlots: Int }

    /// `EconomyDetail` of Android's `EconomyBridge.kt`.
    private struct Books: Decodable {
        struct Step: Decodable { let amount, dailyInterest: Money }
        struct Loan: Decodable { let owed, step, maximum, dailyInterest: Money; let rateBasisPoints, yearDays: Int64; let next: Step? }
        struct Contract: Decodable {
            let loan: TermLoan
            let dueDay, elapsedDays: Int64
            let accruedInterest, penalty, repaymentInterest, shortfall: Money
        }
        struct Fares: Decodable { let isSet: Bool; let rules: FareRules; let baseline: Money }
        struct Pass: Decodable {
            let price: Money?
            let suggestedPrice, sales, journeyFares, rideFares: Money
            let isAvailable: Bool
            let sold, rides: Int64
        }
        struct Pending: Decodable { let fareRevenue: Money; let fareTrips: Int64 }
        struct Report: Decodable { let current, previous: FinanceSummary }

        let schema, day, second, nextTermLoanId: Int64
        let cash: Money
        let unlimitedFunds: Bool
        let mode: EconomyMode
        let loan: Loan
        let termLoanBlocked: String?
        let termLoanCredit: Credit
        let termLoans: [Contract]
        let fares: Fares
        let dayPass: Pass
        let pending: Pending
        let reports: [String: Report]
        let ledger: [LedgerEntry]
    }

    private struct Offers: Decodable {
        struct Quote: Decodable { let years, rate, dueDay: Int64; let interest: Money }

        let schema, day, nextTermLoanId: Int64
        let principal: Money
        let unlimitedFunds: Bool
        let termLoanBlocked: String?
        let termLoanCredit: Credit
        let quotes: [Quote]
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// A closed year with the loan and a full ledger; tourists with a day
    /// pass; two term loans.
    private static let samples = ["v16-assets-closed-year", "v68-day-pass", "v93-term-loans"]
    private static let step = CompanyAccounts.loanStep.amount

    private func load(_ data: Data) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(data.withUnsafeBytes { worldLoad($0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), nil, 0) })
        let raw = UInt(bitPattern: handle)
        addTeardownBlock {
            if let ptr = UnsafeMutableRawPointer(bitPattern: raw) {
                worldFree(ptr)
            }
        }
        return handle
    }

    private func open(_ name: String) throws -> UnsafeMutableRawPointer {
        try load(Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(name).json")))
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    /// A new Taiwan game of NT$150,000,000, managed, changed by `change`
    /// before the bridge opens it.
    private func company(_ change: (inout GameWorld) throws -> Void = { _ in }) throws -> UnsafeMutableRawPointer {
        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        var world = try world(made)
        try change(&world)
        return try load(JSONEncoder().encode(SavedGame(world: world)))
    }

    /// The length asked first, then the whole; `nil` for -1.
    private func text(_ call: (UnsafeMutablePointer<CChar>?, Int32) -> Int32) -> Data? {
        let length = call(nil, 0)
        guard length >= 0 else {
            XCTAssertEqual(length, -1)
            return nil
        }
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(call(&buffer, length + 1), length, "the same answer again")
        XCTAssertEqual(buffer[Int(length)], 0)
        return Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })
    }

    private func booksText(_ handle: UnsafeMutableRawPointer?) -> Data? { text { worldEconomyDetailJSON(handle, $0, $1) } }

    private func books(_ handle: UnsafeMutableRawPointer) throws -> Books {
        try JSONDecoder().decode(Books.self, from: XCTUnwrap(booksText(handle)))
    }

    private func offersText(_ handle: UnsafeMutableRawPointer?, _ principal: Int64) -> Data? {
        text { worldTermLoanQuotesJSON(handle, principal, $0, $1) }
    }

    private func offers(_ handle: UnsafeMutableRawPointer, _ principal: Int64) throws -> Offers {
        try JSONDecoder().decode(Offers.self, from: XCTUnwrap(offersText(handle, principal)))
    }

    /// Signs at the terms of `offers` for `years`.
    private func sign(_ handle: UnsafeMutableRawPointer, _ offers: Offers, years: Int64) throws -> Int32 {
        let quote = try XCTUnwrap(offers.quotes.first { $0.years == years })
        return worldTakeTermLoan(handle, offers.principal.amount, years, offers.nextTermLoanId, quote.rate, quote.interest.amount, quote.dueDay)
    }

    private func nextDay(_ handle: UnsafeMutableRawPointer) {
        XCTAssertEqual(worldSetSpeed(handle, 6_000), 1)
        XCTAssertEqual(worldAdvance(handle, 144), 1)
    }

    /// `command` gives `status` and changes no byte of the save.
    private func refused(_ handle: UnsafeMutableRawPointer, _ status: Int32, _ why: String = "", line: UInt = #line, _ command: () -> Int32) {
        let before = save(handle)
        XCTAssertEqual(command(), status, why, line: line)
        XCTAssertEqual(save(handle), before, why, line: line)
    }

    /// `command` goes through and does to the world what `expected` does.
    private func done(_ handle: UnsafeMutableRawPointer, line: UInt = #line, _ expected: (inout GameWorld) throws -> Void, _ command: () -> Int32) throws {
        var world = try world(handle)
        try expected(&world)
        XCTAssertEqual(command(), rgStatusOk, line: line)
        XCTAssertEqual(try self.world(handle), world, "GameCore's own command, saved and read back", line: line)
    }

    // MARK: - The books

    private func check(_ books: Books, _ world: GameWorld, _ name: String) {
        let accounts = world.accounts, board = world.termLoanBoard(), card = DayPassCard(world: world)
        XCTAssertEqual(books.schema, 1, name)
        XCTAssertEqual(books.day, world.clock.now.seconds / 86_400, name)
        XCTAssertEqual(books.second, world.clock.now.seconds, name)
        XCTAssertEqual(books.cash, world.economy.balance, name)
        XCTAssertEqual(books.unlimitedFunds, world.economy.unlimitedFunds, name)
        XCTAssertEqual(books.mode, accounts.mode, name)

        XCTAssertEqual(books.loan.owed, accounts.loan, name)
        XCTAssertEqual(books.loan.step, CompanyAccounts.loanStep, name)
        XCTAssertEqual(books.loan.maximum, CompanyAccounts.maximumLoan, name)
        XCTAssertEqual(books.loan.rateBasisPoints, CompanyAccounts.interestBasisPoints, name)
        XCTAssertEqual(books.loan.yearDays, CompanyAccounts.interestYearDays, name)
        XCTAssertEqual(books.loan.dailyInterest, GameWorld.dailyLoanInterest(on: accounts.loan), name)
        XCTAssertEqual(books.loan.next?.amount, world.loanPreview()?.amount, name)
        XCTAssertEqual(books.loan.next?.dailyInterest, world.loanPreview()?.dailyInterest, name)

        check(books.termLoanCredit, books.termLoanBlocked, board, name)
        XCTAssertEqual(books.nextTermLoanId, accounts.nextTermLoanID, name)
        XCTAssertEqual(books.termLoans.map(\.loan), board.contracts.map(\.loan), name)
        for (told, contract) in zip(books.termLoans, board.contracts) {
            XCTAssertEqual(told.dueDay, contract.loan.dueDay, name)
            XCTAssertEqual(told.elapsedDays, contract.repayment.elapsedDays, name)
            XCTAssertEqual(told.accruedInterest, contract.repayment.accruedInterest, name)
            XCTAssertEqual(told.penalty, contract.repayment.penalty, name)
            XCTAssertEqual(told.repaymentInterest, contract.repayment.interest, name)
            XCTAssertEqual(told.shortfall, contract.shortfall, name)
        }

        XCTAssertEqual(books.fares.isSet, accounts.fareRules != nil, name)
        XCTAssertEqual(books.fares.rules, accounts.effectiveFareRules, name)
        XCTAssertEqual(books.fares.baseline, accounts.fareBaseline, name)
        XCTAssertEqual(books.dayPass.price, card.price, name)
        XCTAssertEqual(books.dayPass.suggestedPrice, card.suggestedPrice, name)
        XCTAssertEqual(books.dayPass.isAvailable, card.isAvailable, name)
        XCTAssertEqual(books.dayPass.sold, card.today.sold, name)
        XCTAssertEqual(books.dayPass.sales, card.today.sales, name)
        XCTAssertEqual(books.dayPass.journeyFares, card.today.journeyFares, name)
        XCTAssertEqual(books.dayPass.rides, card.today.rides, name)
        XCTAssertEqual(books.dayPass.rideFares, card.today.rideFares, name)

        XCTAssertEqual(books.pending.fareRevenue, accounts.pending.fareRevenue, name)
        XCTAssertEqual(books.pending.fareTrips, accounts.pending.fareTrips, name)
        XCTAssertEqual(books.reports.count, FinancePeriod.allCases.count, name)
        for period in FinancePeriod.allCases {
            let report = world.financeReport(period)
            XCTAssertEqual(books.reports[period.rawValue]?.current, report.current, "\(name) \(period)")
            XCTAssertEqual(books.reports[period.rawValue]?.previous, report.previous, "\(name) \(period)")
        }
        XCTAssertEqual(books.ledger, accounts.entries.map { LedgerEntry(kind: $0.kind, time: $0.time, amount: $0.amount, breakdown: $0.breakdown) }, name)
    }

    private func check(_ credit: Credit, _ blocked: String?, _ board: TermLoanBoard, _ name: String) {
        XCTAssertEqual(credit.limit, board.credit.limit, name)
        XCTAssertEqual(credit.outstanding, board.credit.outstanding, name)
        XCTAssertEqual(credit.freeSlots, board.credit.freeSlots, name)
        XCTAssertEqual(credit.maximumPrincipal, board.credit.maximumPrincipal, name)
        XCTAssertEqual(blocked, board.blocked.map { "\($0)" }, name)
    }

    func testTheBooksAreWhatIOSsPanelReads() throws {
        var rows = 0, passes = 0, contracts = 0, owing = 0
        for name in Self.samples + ["v13-city-buildings", "v47-tourism", "v92-assisted-run", "v127-freight-export", "v131-economy-depth"] {
            let handle = try open(name)
            let before = save(handle)
            let read = try books(handle)
            check(read, try world(handle), name)
            _ = offersText(handle, Self.step)
            XCTAssertEqual(save(handle), before, "\(name): reading changes nothing")
            rows += read.ledger.count
            passes += read.dayPass.price == nil ? 0 : 1
            contracts += read.termLoans.count
            owing += read.loan.owed == .zero ? 0 : 1
        }
        XCTAssertGreaterThan(rows, 60)
        XCTAssertGreaterThan(passes, 0)
        XCTAssertGreaterThan(contracts, 1)
        XCTAssertGreaterThan(owing, 0)
        for rule in [{ $0.setUnlimitedFunds(true) }, { $0.setEconomyMode(.free) }] as [(inout GameWorld) -> Void] {
            let handle = try company { rule(&$0) }
            check(try books(handle), try world(handle), "\(try world(handle).accounts.mode)")
        }
    }

    /// Decision 1736's convention: never past the buffer, never half a snapshot.
    func testABufferTooSmallGetsNoHalfOfIt() throws {
        let handle = try open(Self.samples[2])
        for call in [{ worldEconomyDetailJSON(handle, $0, $1) }, { worldTermLoanQuotesJSON(handle, Self.step, $0, $1) }]
            as [(UnsafeMutablePointer<CChar>?, Int32) -> Int32] {
            let length = call(nil, 0)
            XCTAssertGreaterThan(length, 0)
            for capacity in [Int32(-1), 0, 1, length / 2, length, length + 1] {
                var buffer = [CChar](repeating: 0x55, count: Int(length) + 17)
                XCTAssertEqual(call(&buffer, capacity), length)
                let written = capacity > length ? Int(length) + 1 : capacity > 0 ? 1 : 0
                XCTAssertTrue(buffer[written...].allSatisfy { $0 == 0x55 }, "\(capacity)")
                if written > 0 { XCTAssertEqual(buffer[written - 1], 0) }
            }
        }
        XCTAssertNil(booksText(nil))
        XCTAssertNil(offersText(nil, Self.step))
    }

    func testNoWorldIsNoTarget() {
        var band: [Int64] = [0, -1, 1_500]
        XCTAssertEqual(worldSetFlatFare(nil, 1_500), rgStatusInvalidTarget)
        XCTAssertEqual(worldSetDistanceFares(nil, &band, 1), rgStatusInvalidTarget)
        XCTAssertEqual(worldSetDistanceFares(nil, nil, 0), rgStatusInvalidTarget)
        XCTAssertEqual(worldSetDayPass(nil, 1, 4_500), rgStatusInvalidTarget)
        XCTAssertEqual(worldBorrow(nil, Self.step, 0, 0), rgStatusInvalidTarget)
        XCTAssertEqual(worldRepayLoan(nil, Self.step, 0), rgStatusInvalidTarget)
        XCTAssertEqual(worldTakeTermLoan(nil, Self.step, 1, 1, 0, 0, 0), rgStatusInvalidTarget)
        XCTAssertEqual(worldRepayTermLoan(nil, 1, 0, 0), rgStatusInvalidTarget)
    }

    // MARK: - Fares and the day pass

    private func packed(_ bands: [FareBand]) -> [Int64] {
        bands.flatMap { [$0.fromMeters, $0.toMeters ?? fareBandOpenEnd, $0.fare.amount] }
    }

    func testFaresAreSetAsGameCoreSetsThem() throws {
        let handle = try open(Self.samples[1])
        for fare in [Int64(0), 1, 2_500, FareRules.maximumFare.amount] {
            try done(handle, { try $0.setFareRules(.flat(Money(fare))) }, { worldSetFlatFare(handle, fare) })
            XCTAssertEqual(try books(handle).fares.rules, .flat(Money(fare)))
        }
        for fare in [-1, FareRules.maximumFare.amount + 1, .max, .min] {
            refused(handle, rgStatusInvalidAmount, "\(fare)") { worldSetFlatFare(handle, fare) }
        }

        // The most steps, each a metre long.
        let most = (0..<Int64(FareRules.maximumBands)).map { FareBand(fromMeters: $0, toMeters: $0 == 63 ? nil : $0 + 1, fare: Money($0)) }
        for bands in [FareRules.standardBands, FareRules.distanceBands(startingAt: Money(2_000), baseline: .init(1_500)), most,
                      [FareBand(fromMeters: 0, toMeters: nil, fare: .zero)]] {
            let steps = packed(bands)
            try done(handle, { try $0.setFareRules(.distance(bands)) }, { worldSetDistanceFares(handle, steps, Int32(bands.count)) })
            XCTAssertEqual(try books(handle).fares.rules, .distance(bands))
        }
        let wrong: [(String, [Int64])] = [
            ("not from 0", [1, -1, 100]), ("no open end", [0, 5, 100]), ("an open end before the last", [0, -1, 100, 5, -1, 200]),
            ("a gap", [0, 5, 100, 6, -1, 200]), ("ends before it starts", [0, 5, 100, 5, 4, 100, 4, -1, 200]), ("a fare below 0", [0, -1, -1]),
            ("a fare too high", [0, -1, .max]), ("too far", [0, .max, 100, .max, -1, 100]), ("an end below 0", [0, -2, 100, -2, -1, 100]),
        ]
        for (why, steps) in wrong {
            refused(handle, rgStatusInvalidAmount, why) { worldSetDistanceFares(handle, steps, Int32(steps.count / 3)) }
        }
        let long = packed(most) + [64, -1, 100]
        for count in [Int32(0), -1, 65, .max, .min] {
            refused(handle, rgStatusInvalidAmount, "\(count) steps") { worldSetDistanceFares(handle, long, count) }
        }
        refused(handle, rgStatusInvalidAmount, "no steps") { worldSetDistanceFares(handle, nil, 1) }
    }

    func testADayPassIsSoldAtWholeDollarsOrNotAtAll() throws {
        let handle = try open(Self.samples[1])
        for price in [Int64(100), 4_500, FareRules.maximumFare.amount] {
            try done(handle, { try $0.setDayPass(Money(price)) }, { worldSetDayPass(handle, 1, price) })
            check(try books(handle), try world(handle), "\(price)")
        }
        for price in [Int64(0), -100, 99, 150, FareRules.maximumFare.amount + 100, .max, .min] {
            refused(handle, rgStatusInvalidAmount, "\(price)") { worldSetDayPass(handle, 1, price) }
        }
        try done(handle, { try $0.setDayPass(nil) }, { worldSetDayPass(handle, 0, -7) })
        XCTAssertNil(try books(handle).dayPass.price)
        check(try books(handle), try world(handle), "stopped")
    }

    // MARK: - The loan

    func testTheLoanIsBorrowedToItsMostAndRepaid() throws {
        let handle = try company()
        var steps = 0
        while let next = try books(handle).loan.next {
            let owed = try books(handle).loan.owed.amount, quote = try XCTUnwrap(world(handle).loanStepQuoteSnapshot())
            XCTAssertEqual(next.dailyInterest, quote.dailyInterest)
            // iOS takes the same quote for current, and no other.
            XCTAssertTrue(try world(handle).validateLoanStepQuote(quote).isCurrent)
            refused(handle, rgStatusStaleQuote, "another interest") { worldBorrow(handle, Self.step, owed, next.dailyInterest.amount + 1) }
            try done(handle, { try $0.borrow(next.amount) }, { worldBorrow(handle, next.amount.amount, owed, next.dailyInterest.amount) })
            if steps < 3 {
                refused(handle, rgStatusStaleQuote, "a second tap") { worldBorrow(handle, next.amount.amount, owed, next.dailyInterest.amount) }
            }
            steps += 1
        }
        let most = CompanyAccounts.maximumLoan.amount
        XCTAssertEqual(steps, Int(most / Self.step))
        XCTAssertEqual(try books(handle).loan.owed.amount, most)
        refused(handle, rgStatusInvalidAmount, "at the most") { worldBorrow(handle, Self.step, most, 0) }

        try done(handle, { try $0.repayLoan(Money(Self.step * 2)) }, { worldRepayLoan(handle, Self.step * 2, most) })
        refused(handle, rgStatusStaleQuote, "a second tap") { worldRepayLoan(handle, Self.step * 2, most) }
        for amount in [Int64(0), -Self.step, 1, Self.step + 1, most, .max, .min] {
            refused(handle, rgStatusInvalidAmount, "\(amount)") { worldRepayLoan(handle, amount, most - Self.step * 2) }
        }
        for amount in [Int64(0), -Self.step, 1, Self.step + 1, Self.step * 3, .max, .min] {
            refused(handle, rgStatusInvalidAmount, "\(amount)") { worldBorrow(handle, amount, most - Self.step * 2, 0) }
        }
        try done(handle, { try $0.repayLoan(Money(most - Self.step * 2)) }, { worldRepayLoan(handle, most - Self.step * 2, most - Self.step * 2) })
        XCTAssertEqual(try books(handle).loan.owed, .zero)
        refused(handle, rgStatusInvalidAmount, "nothing owed") { worldRepayLoan(handle, Self.step, 0) }
    }

    func testFreePlayUnlimitedFundsAndAnEmptyPurseAreSaidApart() throws {
        let owing: (inout GameWorld) throws -> Void = {
            try $0.borrow(CompanyAccounts.loanStep)
            try $0.takeTermLoan(principal: CompanyAccounts.loanStep, years: 1)
        }
        let free = try company { try owing(&$0); $0.setEconomyMode(.free) }
        refused(free, rgStatusNeedsManagement) { worldBorrow(free, Self.step, Self.step, 0) }
        refused(free, rgStatusNeedsManagement) { worldTakeTermLoan(free, Self.step, 1, 2, 0, 0, 0) }
        XCTAssertEqual(try offers(free, Self.step).termLoanBlocked, "freePlay")
        XCTAssertTrue(try offers(free, Self.step).quotes.isEmpty)
        // What is owed can still be repaid.
        try done(free, { try $0.repayLoan(CompanyAccounts.loanStep) }, { worldRepayLoan(free, Self.step, Self.step) })
        let interest = try XCTUnwrap(books(free).termLoans.first).repaymentInterest.amount
        try done(free, { try $0.repayTermLoanEarly(1) }, { worldRepayTermLoan(free, 1, 0, interest) })

        let unlimited = try company { try owing(&$0); $0.setUnlimitedFunds(true) }
        refused(unlimited, rgStatusNeedsLimitedFunds) { worldBorrow(unlimited, Self.step, Self.step, 0) }
        refused(unlimited, rgStatusNeedsLimitedFunds) { worldRepayLoan(unlimited, Self.step, Self.step) }
        refused(unlimited, rgStatusNeedsLimitedFunds) { worldTakeTermLoan(unlimited, Self.step, 1, 2, 0, 0, 0) }
        refused(unlimited, rgStatusNeedsLimitedFunds) { worldRepayTermLoan(unlimited, 1, 0, interest) }
        XCTAssertNil(try books(unlimited).loan.next)

        // Spent on shops and stations until neither can be paid back.
        let debt = Self.step * 3
        let poor = try company { world in
            for _ in 0..<3 { try world.borrow(CompanyAccounts.loanStep) }
            try world.takeTermLoan(principal: Money(debt), years: 1)
            let id = try world.buildStation(named: "Main", at: PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)).id
            while world.economy.balance.amount >= debt {
                if world.economy.canAfford(StationCommerceLevel.convenienceStore.price) {
                    try world.buildStationCommerce(at: id)
                    try world.demolishStationCommerce(at: id)
                } else {
                    try world.buildStation(named: "S\(world.stations.count)", at: PlanPoint(x: Int64(world.stations.count) * 20_000, y: 20_000))
                }
            }
        }
        refused(poor, rgStatusInsufficientFunds) { worldRepayLoan(poor, debt, debt) }
        let contract = try XCTUnwrap(books(poor).termLoans.first)
        XCTAssertGreaterThan(contract.shortfall, .zero)
        refused(poor, rgStatusInsufficientFunds) { worldRepayTermLoan(poor, 1, contract.elapsedDays, contract.repaymentInterest.amount) }
    }

    // MARK: - Term loans

    func testATermLoanIsSignedOnlyAsQuoted() throws {
        let handle = try company()
        for years in Int64(1)...CompanyAccounts.longestTermLoan {
            let principal = Self.step * years
            let offers = try offers(handle, principal), world = try world(handle)
            check(offers.termLoanCredit, offers.termLoanBlocked, world.termLoanBoard(), "\(years)")
            XCTAssertEqual(offers.quotes.map(\.years), Array(1...CompanyAccounts.longestTermLoan))
            for quote in offers.quotes {
                let shown = try XCTUnwrap(world.termLoanQuoteSnapshot(principal: Money(principal), years: quote.years))
                XCTAssertEqual([offers.day, quote.rate, quote.interest.amount, quote.dueDay], [shown.day, shown.rate, shown.interest.amount, shown.dueDay])
            }
            let quote = offers.quotes[Int(years) - 1], id = offers.nextTermLoanId
            for (index, terms) in [[id + 1, 0, 0, 0], [id, 1, 0, 0], [id, 0, -100, 0], [id, 0, 0, 1]].enumerated() {
                refused(handle, rgStatusStaleQuote, "term \(index)") {
                    worldTakeTermLoan(handle, principal, years, terms[0], quote.rate + terms[1], quote.interest.amount + terms[2], quote.dueDay + terms[3])
                }
            }
            try done(handle, { try $0.takeTermLoan(principal: Money(principal), years: years) }, { try! sign(handle, offers, years: years) })
            refused(handle, rgStatusStaleQuote, "a second tap") { try! sign(handle, offers, years: years) }
        }
        XCTAssertEqual(try books(handle).termLoans.count, 10)
        check(try books(handle), try world(handle), "ten contracts")
        for (principal, years) in [(Int64(0), Int64(1)), (-Self.step, 1), (Self.step + 1, 1), (Self.step, 0), (Self.step, 11), (.max, 1), (.min, 1),
                                   (Self.step, .max), (Self.step, .min), (.max / Self.step * Self.step, 10)] {
            refused(handle, rgStatusInvalidAmount, "\(principal) for \(years)") { worldTakeTermLoan(handle, principal, years, 11, 0, 0, 0) }
            if (1...10).contains(years) { XCTAssertTrue(try offers(handle, principal).quotes.isEmpty, "\(principal)") }
        }
        // The most the bank lends, and a step more.
        let most = try books(handle).termLoanCredit.maximumPrincipal.amount
        XCTAssertGreaterThan(most, 0)
        XCTAssertEqual(try offers(handle, most).quotes.count, 10)
        XCTAssertTrue(try offers(handle, most + Self.step).quotes.isEmpty)
    }

    /// Past midnight the due day and an early repayment's interest are others:
    /// what iOS calls changed, this calls stale, and the terms read anew hold.
    func testQuotesPastMidnightAreStale() throws {
        let handle = try company { try $0.takeTermLoan(principal: Money(Self.step * 10), years: 1) }
        let offers = try offers(handle, Self.step * 2), contract = try XCTUnwrap(books(handle).termLoans.first)
        let signing = try XCTUnwrap(world(handle).termLoanQuoteSnapshot(principal: Money(Self.step * 2), years: 3))
        let repaying = try XCTUnwrap(world(handle).termLoanRepaymentSnapshot(for: 1))

        // Later the same day nothing has changed.
        XCTAssertEqual(worldSetSpeed(handle, 6_000), 1)
        XCTAssertEqual(worldAdvance(handle, 6), 1)
        XCTAssertTrue(try world(handle).validateTermLoanQuote(signing).isCurrent)
        XCTAssertTrue(try world(handle).validateTermLoanRepaymentQuote(repaying).isCurrent)
        let sameDay = try load(save(handle))
        XCTAssertEqual(try sign(sameDay, offers, years: 3), rgStatusOk)
        XCTAssertEqual(worldRepayTermLoan(sameDay, 1, contract.elapsedDays, contract.repaymentInterest.amount), rgStatusOk)

        nextDay(handle)
        XCTAssertFalse(try world(handle).validateTermLoanQuote(signing).isCurrent)
        XCTAssertFalse(try world(handle).validateTermLoanRepaymentQuote(repaying).isCurrent)
        refused(handle, rgStatusStaleQuote, "signing") { try! sign(handle, offers, years: 3) }
        refused(handle, rgStatusStaleQuote, "repaying") { worldRepayTermLoan(handle, 1, contract.elapsedDays, contract.repaymentInterest.amount) }

        let again = try XCTUnwrap(books(handle).termLoans.first)
        XCTAssertEqual(again.elapsedDays, contract.elapsedDays + 1)
        try done(handle, { try $0.repayTermLoanEarly(1) }, { worldRepayTermLoan(handle, 1, again.elapsedDays, again.repaymentInterest.amount) })
        for id in [Int64(1), 0, -1, 99, .max, .min] {
            refused(handle, rgStatusInvalidTarget, "\(id) is not owed") { worldRepayTermLoan(handle, id, again.elapsedDays, again.repaymentInterest.amount) }
        }
        let fresh = try self.offers(handle, Self.step * 2)
        try done(handle, { try $0.takeTermLoan(principal: Money(Self.step * 2), years: 3) }, { try! sign(handle, fresh, years: 3) })
    }

    func testTheBankSaysWhyItLendsNoMore() throws {
        let full = try company { world in
            for _ in 0..<CompanyAccounts.termLoanSlots { try world.takeTermLoan(principal: CompanyAccounts.loanStep, years: 1) }
        }
        XCTAssertEqual(try offers(full, Self.step).termLoanBlocked, "full")
        XCTAssertEqual(try books(full).termLoans.count, CompanyAccounts.termLoanSlots)
        refused(full, rgStatusInvalidAmount) { worldTakeTermLoan(full, Self.step, 1, 51, 0, 0, 0) }

        let lent = try company { world in try world.takeTermLoan(principal: world.termLoanCredit().maximumPrincipal, years: 10) }
        XCTAssertEqual(try offers(lent, Self.step).termLoanBlocked, "noCredit")
        check(try books(lent), try world(lent), "no credit")
        refused(lent, rgStatusInvalidAmount) { worldTakeTermLoan(lent, Self.step, 1, 2, 0, 0, 0) }
    }

    // MARK: - Android's samples

    /// What Android's tests read (`EconomyBridgeTest.kt`) without the
    /// library; `ECONOMY_JSON_NEW=1` writes them anew.
    func testAndroidsSamplesAreWhatTheInterfaceSays() throws {
        let folder = Self.root.appendingPathComponent("Android/app/src/test/resources/economy")
        var said = try Self.samples.map { ("books-\($0).json", booksText(try open($0))) }
        let company = try company()
        said.append(("offers.json", offersText(company, Self.step * 10)))
        said.append(("offers-none.json", offersText(try open(Self.samples[0]), .max)))
        for (name, text) in said {
            let text = try XCTUnwrap(text, name) + Data("\n".utf8), file = folder.appendingPathComponent(name)
            if ProcessInfo.processInfo.environment["ECONOMY_JSON_NEW"] == "1" {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try text.write(to: file)
            }
            XCTAssertEqual(try Data(contentsOf: file), text, "\(name): ECONOMY_JSON_NEW=1 writes it anew")
        }
    }
}
