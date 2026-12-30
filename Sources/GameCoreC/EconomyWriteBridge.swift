import GameCore

// Decision 2475: the economy panel through the C interface: the company's
// books, and setting fares, borrowing, repaying and selling a day pass.
//
// Every amount is whole cents, `Money.amount` as a save has it, never
// multiplied or divided here. The books' statements, ledger rows, loans and
// fare rules have a save's own keys, which Android's ports already read.
//
// The commands are GameCore's, run on a copy of the world that takes its
// place only when all went well, so a refusal leaves every byte. A loan is
// signed or repaid only at the terms the player was shown (decision 1351):
// what the command came to on the copy is compared with them. They also tell
// a second tap from a first: the loan owed, or the number the next contract
// gets, has moved on by then.

/// The terms shown are no longer the ones in force; the world is as it was.
/// The books or the quotes are to be read again and shown.
public let rgStatusStaleQuote: Int32 = 8
/// A fare, price, amount or term GameCore does not take, or more than the
/// bank lends now: `invalidFareRules`, `invalidLoanAmount`, `invalidTermLoan`.
public let rgStatusInvalidAmount: Int32 = 9
/// Free play borrows nothing: `GameError.loanNeedsManagement`.
public let rgStatusNeedsManagement: Int32 = 10
/// Not with unlimited funds: `GameError.loanNeedsLimitedFunds`.
public let rgStatusNeedsLimitedFunds: Int32 = 11

/// How many Int64 a distance fare step is: from and to in metres, and fare.
public let fareBandStride = 3
/// The `to` of the last step, which has no end.
public let fareBandOpenEnd: Int64 = -1

// MARK: - Reading

private func json(_ money: Money) -> TelemetryJSON { .int(money.amount) }

private func json(_ rules: FareRules) -> TelemetryJSON {
    switch rules {
    case .flat(let fare):
        return .object([("mode", .string("flat")), ("fare", json(fare))])
    case .distance(let bands):
        return .object([("mode", .string("distance")), ("bands", .array(bands.map { band in
            var members = [("fromMeters", TelemetryJSON.int(band.fromMeters)), ("fare", json(band.fare))]
            // Left out of the last step, as a save does.
            if let end = band.toMeters { members.append(("toMeters", .int(end))) }
            return .object(members)
        }))])
    }
}

private func json(_ summary: FinanceSummary) -> TelemetryJSON {
    .object([
        ("index", .int(summary.index)),
        ("fareRevenue", json(summary.fareRevenue)),
        ("operatingCost", json(summary.operatingCost)),
        ("maintenanceCost", json(summary.maintenanceCost)),
        ("energyCost", json(summary.energyCost)),
        ("staffCost", json(summary.staffCost)),
        ("interestCost", json(summary.interestCost)),
        ("depreciationCost", json(summary.depreciationCost)),
        ("writeOffCost", json(summary.writeOffCost)),
        ("capitalSpending", json(summary.capitalSpending)),
        ("loanBorrowed", json(summary.loanBorrowed)),
        ("loanRepaid", json(summary.loanRepaid)),
        ("propertyRevenue", json(summary.propertyRevenue)),
        ("propertyCost", json(summary.propertyCost)),
        ("saleProceeds", json(summary.saleProceeds)),
        ("saleBookValue", json(summary.saleBookValue)),
        ("taxCost", json(summary.taxCost)),
        ("freightRevenue", json(summary.freightRevenue)),
        ("exportRevenue", json(summary.exportRevenue)),
        ("storageRent", json(summary.storageRent)),
    ])
}

private func json(_ entry: LedgerEntry) -> TelemetryJSON {
    .object([
        ("kind", .string(entry.kind.rawValue)),
        ("time", .int(entry.time.seconds)),
        ("amount", json(entry.amount)),
        ("breakdown", .array(entry.breakdown.map { .object([("item", .string($0.item.rawValue)), ("amount", json($0.amount))]) })),
    ])
}

/// What the bank lends on term loans now, for the books and the quotes both.
private func bankMembers(_ world: GameWorld) -> [(String, TelemetryJSON)] {
    let credit = world.termLoanCredit()
    // iOS's `TermLoanBoard.Blocked`, in its order.
    let blocked: String? = if world.accounts.mode != .management {
        "freePlay"
    } else if credit.freeSlots == 0 {
        "full"
    } else if credit.maximumPrincipal < CompanyAccounts.loanStep {
        "noCredit"
    } else {
        nil
    }
    return [
        ("schema", .int(advisorTelemetrySchema)),
        ("day", .int(worldDayIndex(world.clock.now.seconds))),
        ("unlimitedFunds", .bool(world.economy.unlimitedFunds)),
        ("nextTermLoanId", .int(world.accounts.nextTermLoanID)),
        ("termLoanBlocked", .optional(blocked)),
        ("termLoanCredit", .object([
            ("limit", json(credit.limit)), ("outstanding", json(credit.outstanding)),
            ("freeSlots", .int(Int64(credit.freeSlots))), ("maximumPrincipal", json(credit.maximumPrincipal)),
        ])),
    ]
}

/// The interest `amount` more of the loan adds to each midnight's.
private func addedInterest(_ amount: Money, to loan: Money) -> Money {
    GameWorld.dailyLoanInterest(on: loan + amount) - GameWorld.dailyLoanInterest(on: loan)
}

private func loanJSON(_ world: GameWorld) -> TelemetryJSON {
    let owed = world.accounts.loan, step = CompanyAccounts.loanStep
    var copy = world
    let next: TelemetryJSON
    do {
        try copy.borrow(step)
        next = .object([("amount", json(step)), ("dailyInterest", json(addedInterest(step, to: owed)))])
    } catch {
        next = .null
    }
    return .object([
        ("owed", json(owed)),
        ("step", json(step)),
        ("maximum", json(CompanyAccounts.maximumLoan)),
        ("rateBasisPoints", .int(CompanyAccounts.interestBasisPoints)),
        ("yearDays", .int(CompanyAccounts.interestYearDays)),
        ("dailyInterest", json(GameWorld.dailyLoanInterest(on: owed))),
        ("next", next),
    ])
}

/// The term loans, the soonest due first, each with what paying it back today costs.
private func contractsJSON(_ world: GameWorld) -> TelemetryJSON {
    let balance = world.economy.balance
    return .array(world.accounts.termLoans.sorted { ($0.dueDay, $0.id) < ($1.dueDay, $1.id) }.compactMap { loan in
        guard let quote = try? world.termLoanRepaymentQuote(loan.id) else { return nil }
        return .object([
            ("loan", .object([
                ("id", .int(loan.id)), ("principal", json(loan.principal)), ("interest", json(loan.interest)),
                ("rate", .int(loan.rate)), ("years", .int(loan.years)), ("borrowedDay", .int(loan.borrowedDay)),
            ])),
            ("dueDay", .int(loan.dueDay)),
            ("elapsedDays", .int(quote.elapsedDays)),
            ("accruedInterest", json(quote.accruedInterest)),
            ("penalty", json(quote.penalty)),
            ("repaymentInterest", json(quote.interest)),
            ("shortfall", json(max(.zero, quote.total - balance))),
        ])
    })
}

private func dayPassJSON(_ world: GameWorld) -> TelemetryJSON {
    let price = world.accounts.dayPass
    // iOS's `DayPassCard.sellable(_:)`: the nearest whole dollar, NT$1 to NT$500.
    let dollars = (DayPass.suggestedPrice(for: world.accounts.effectiveFareRules).amount + 50) / 100
    let today = world.dayPassToday()
    return .object([
        ("price", .optional(price?.amount)),
        ("suggestedPrice", .int(price?.amount ?? min(max(dollars, 1), 500) * 100)),
        ("isAvailable", .bool(world.accounts.mode == .management && world.tourism != nil)),
        ("sold", .int(today.sold)),
        ("sales", json(today.sales)),
        ("journeyFares", json(today.journeyFares)),
        ("rides", .int(today.rides)),
        ("rideFares", json(today.rideFares)),
    ])
}

/// The company's books: what iOS's economy panel reads of the world.
func economyDetailJSON(_ world: GameWorld) -> String {
    let accounts = world.accounts
    return TelemetryJSON.object(bankMembers(world) + [
        ("second", .int(world.clock.now.seconds)),
        ("cash", json(world.economy.balance)),
        ("mode", .string(accounts.mode.rawValue)),
        ("loan", loanJSON(world)),
        ("termLoans", contractsJSON(world)),
        ("fares", .object([
            ("isSet", .bool(accounts.fareRules != nil)), ("rules", json(accounts.effectiveFareRules)), ("baseline", json(accounts.fareBaseline)),
        ])),
        ("dayPass", dayPassJSON(world)),
        // Charged since the last hour was settled: in no report yet.
        ("pending", .object([("fareRevenue", json(accounts.pending.fareRevenue)), ("fareTrips", .int(accounts.pending.fareTrips))])),
        ("reports", .object(FinancePeriod.allCases.map { period in
            let report = world.financeReport(period)
            return (period.rawValue, .object([("current", json(report.current)), ("previous", json(report.previous))]))
        })),
        // In the order written, the latest last.
        ("ledger", .array(accounts.entries.map(json))),
    ]).text
}

/// ``economyDetailJSON(_:)`` as UTF-8 JSON under decision 1736's buffer convention.
@c(rg_world_economy_detail_json)
public func worldEconomyDetailJSON(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32) -> Int32 {
    emitTelemetry(WorldBox.from(handle).map { economyDetailJSON($0.world) }, to: out, capacity: capacity)
}

/// What a term loan of `principal` cents would be if signed now, for each
/// term the bank offers it for: no quote at all for an amount it does not
/// lend. Decision 1736's buffer convention.
@c(rg_world_term_loan_quotes_json)
public func worldTermLoanQuotesJSON(
    _ handle: UnsafeMutableRawPointer?, _ principal: Int64, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    let json = WorldBox.from(handle).map { box in
        TelemetryJSON.object(bankMembers(box.world) + [
            ("principal", .int(principal)),
            ("quotes", .array((1...CompanyAccounts.longestTermLoan).compactMap { years in
                guard let quote = try? box.world.termLoanQuote(principal: Money(principal), years: years) else { return nil }
                return .object([
                    ("years", .int(years)), ("rate", .int(quote.rate)), ("interest", json(quote.interest)), ("dueDay", .int(quote.dueDay)),
                ])
            })),
        ]).text
    }
    return emitTelemetry(json, to: out, capacity: capacity)
}

// MARK: - Commands

/// Runs `command` on a copy of the world, which takes the world's place only
/// when nothing was refused and `isAsShown`, given the world before and
/// after, holds.
private func change(
    _ handle: UnsafeMutableRawPointer?,
    isAsShown: (_ before: GameWorld, _ after: GameWorld) -> Bool = { _, _ in true },
    _ command: (inout GameWorld) throws(GameError) -> Void
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    var draft = box.world
    do {
        try command(&draft)
    } catch {
        return switch error {
        case .insufficientFunds: rgStatusInsufficientFunds
        case .invalidFareRules, .invalidLoanAmount, .invalidTermLoan: rgStatusInvalidAmount
        case .loanNeedsManagement: rgStatusNeedsManagement
        case .loanNeedsLimitedFunds: rgStatusNeedsLimitedFunds
        default: rgStatusFailed
        }
    }
    guard isAsShown(box.world, draft) else { return rgStatusStaleQuote }
    box.world = draft
    // No track, station or line changed, and no line's price depends on the
    // cash: only the save's bytes are out of date.
    box.invalidateSaveCache()
    return rgStatusOk
}

/// Charges every trip `fare` cents (``GameWorld/setFareRules(_:)``).
@c(rg_world_set_flat_fare)
public func worldSetFlatFare(_ handle: UnsafeMutableRawPointer?, _ fare: Int64) -> Int32 {
    change(handle) { world throws(GameError) in try world.setFareRules(.flat(Money(fare))) }
}

/// Charges by distance: `count` steps of `[fromMetres, toMetres, fareCents]`
/// at `bands`, the last to ``fareBandOpenEnd``.
@c(rg_world_set_distance_fares)
public func worldSetDistanceFares(_ handle: UnsafeMutableRawPointer?, _ bands: UnsafePointer<Int64>?, _ count: Int32) -> Int32 {
    // Before any is read: GameCore takes no more than this.
    guard let bands, (1...FareRules.maximumBands).contains(Int(count)) else {
        return handle == nil ? rgStatusInvalidTarget : rgStatusInvalidAmount
    }
    let rules = FareRules.distance((0..<Int(count)).map { index in
        let step = bands + index * fareBandStride
        return FareBand(fromMeters: step[0], toMeters: step[1] == fareBandOpenEnd ? nil : step[1], fare: Money(step[2]))
    })
    return change(handle) { world throws(GameError) in try world.setFareRules(rules) }
}

/// Sells a day pass at `price` cents, or none when `onSale` is 0, whatever
/// the price (``GameWorld/setDayPass(_:)``).
@c(rg_world_set_day_pass)
public func worldSetDayPass(_ handle: UnsafeMutableRawPointer?, _ onSale: Int32, _ price: Int64) -> Int32 {
    change(handle) { world throws(GameError) in try world.setDayPass(onSale == 0 ? nil : Money(price)) }
}

/// Borrows `amount` cents of the loan, shown to the player with `shownOwed`
/// owed and to add `shownInterest` a day.
@c(rg_world_borrow)
public func worldBorrow(_ handle: UnsafeMutableRawPointer?, _ amount: Int64, _ shownOwed: Int64, _ shownInterest: Int64) -> Int32 {
    change(handle) { before, _ in
        before.accounts.loan.amount == shownOwed && addedInterest(Money(amount), to: before.accounts.loan).amount == shownInterest
    } _: { world throws(GameError) in
        try world.borrow(Money(amount))
    }
}

/// Repays `amount` cents of the loan, shown to the player with `shownOwed` owed.
@c(rg_world_repay_loan)
public func worldRepayLoan(_ handle: UnsafeMutableRawPointer?, _ amount: Int64, _ shownOwed: Int64) -> Int32 {
    change(handle) { before, _ in before.accounts.loan.amount == shownOwed } _: { world throws(GameError) in
        try world.repayLoan(Money(amount))
    }
}

/// Signs a term loan of `principal` cents for `years`, only as contract
/// `shownID` at the rate, interest and due day shown.
@c(rg_world_take_term_loan)
public func worldTakeTermLoan(
    _ handle: UnsafeMutableRawPointer?, _ principal: Int64, _ years: Int64,
    _ shownID: Int64, _ shownRate: Int64, _ shownInterest: Int64, _ shownDueDay: Int64
) -> Int32 {
    change(handle) { _, after in
        guard let signed = after.accounts.termLoans.last else { return false }
        return signed.id == shownID && signed.rate == shownRate && signed.interest.amount == shownInterest && signed.dueDay == shownDueDay
    } _: { world throws(GameError) in
        try world.takeTermLoan(principal: Money(principal), years: years)
    }
}

/// Pays term loan `id` back early, only for the interest shown after the days
/// shown. `rgStatusInvalidTarget` when it is no longer owed.
@c(rg_world_repay_term_loan)
public func worldRepayTermLoan(_ handle: UnsafeMutableRawPointer?, _ id: Int64, _ shownElapsedDays: Int64, _ shownInterest: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let quote = try? box.world.termLoanRepaymentQuote(id) else { return rgStatusInvalidTarget }
    return change(handle) { _, _ in
        quote.elapsedDays == shownElapsedDays && quote.interest.amount == shownInterest
    } _: { world throws(GameError) in
        try world.repayTermLoanEarly(id)
    }
}
