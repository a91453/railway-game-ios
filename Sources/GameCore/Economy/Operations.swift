// Fares and running costs on the world (G1c, ARCHITECTURE decision 36),
// ported from the owner's `Ci/` reference's legacy economy path
// (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`):
//
// - a passenger pays once, as they board, the fare of the straight-line
//   distance from their origin to their destination
//   (`updateTrainAtStation`'s `fareTrips`, `metroEconomyAccrueHourlyFare`:
//   `fareRevenue += Math.round(count × fare)`, in whole dollars);
// - every departure of a line's train counts, with the distance to its
//   next stop, the passengers on board and the seats
//   (`metroEconomyAccrueDeparture`);
// - each hour is settled into one row (`metroEconomySettleHourlyIfNeeded`):
//   operating `round(75·departures + 42·train-km + 18·stations)`,
//   maintenance `round(12·route-km + 9·train-km + 8·trains)`, in dollars;
// - each day's end writes energy `round(220·route-km + 360·trains)` and
//   staff `round(620·stations + 480·trains)`
//   (`metroEconomySettleDailyForEndedDay`), with the balance allowed to go
//   below zero;
// - since decision 131 (native: the reference has no tax), each day's end
//   also pays half of what the day made before tax beyond $100,000.
//
// Decision 499: amounts are New Taiwan dollars at 3 to the reference's
// dollar, so every rate above is written times 3 below (225·departures,
// 1,860·stations, …) and rounds to whole New Taiwan dollars.
//
// Nothing happens in the free economy mode, the default.

extension GameWorld {
    // MARK: - Commands

    /// Sets the economy mode (see ``EconomyMode``). Becoming managed opens
    /// the accounts now: the first hour is settled at the next full hour.
    /// Switching to `free` keeps the accounts as they are; nothing is
    /// accrued or settled until the mode is `management` again. Free.
    public mutating func setEconomyMode(_ mode: EconomyMode) {
        if mode == .management, accounts.mode != .management {
            forgetEarlierRequestCalls(lastOpened: accounts.openedAt)
            accounts.openedAt = clock.now
        }
        accounts.mode = mode
        passengerPlan = PassengerPlanCache()
        // Phase 6b: a managed company's land sets its ridership.
        refreshLandDemand()
    }

    /// Turns unlimited funds on or off (decision 200, after the
    /// reference's creative mode, `创意模式`): while on, building and buying
    /// cost nothing and are never refused for want of money, and nothing
    /// settled moves the balance; fares, costs and the rest of the rules
    /// run and are recorded as ever. Free.
    public mutating func setUnlimitedFunds(_ on: Bool) {
        economy.unlimitedFunds = on
    }

    /// The cash a ``pricingCopy()`` holds: more than anything costs.
    public static let pricingBalance = Money(1 << 60)

    /// A copy of this world holding ``pricingBalance`` (decision 245), to
    /// measure what a command costs in all: a command of several steps is
    /// refused at the first step the cash left after the others does not
    /// cover, saying only that step's price. Its balance before less its
    /// balance after is the whole price; with unlimited funds, nothing.
    /// Only for measuring and throwing away: the game never plays on it.
    public func pricingCopy() -> GameWorld {
        var copy = self
        copy.economy.fundForPricing()
        return copy
    }

    /// Decision 1919: this world, built up from a ``pricingCopy()`` of
    /// `original`, as the same steps on `original` itself leave it: its
    /// cash is `original`'s less what the steps cost. So a purchase that
    /// was built once to be priced is not built again to be made.
    ///
    /// `nil` where `original` might refuse a step the pricing copy took:
    /// its cash does not cover them all; or a building of the company's
    /// came down on the way, which can pay some of its price back
    /// (decision 1800), so that a step in between could find less than what
    /// is left after the last. Only for steps that take nothing else down.
    public func paid(from original: GameWorld) -> GameWorld? {
        let cost = Self.pricingBalance - economy.balance
        guard cost >= .zero, placedBuildings.count == original.placedBuildings.count else { return nil }
        var purse = original.economy
        guard (try? purse.spend(cost)) != nil else { return nil }
        var world = self
        world.economy = purse
        return world
    }

    /// A ``pricingCopy()`` for previewing track while it is being laid
    /// (decision 521, cause two): its steps leave the passengers alone, as
    /// the steps of an edit made as one do (``editTrackAsOne(_:)``,
    /// decision 275), and nothing sends away the ones left unserved after
    /// them. A step's price, refusal, geometry and cleared buildings never
    /// depend on the passengers, so it measures them as ``pricingCopy()``
    /// does, without going through every waiting group after each step.
    /// Only for measuring and throwing away: the game never plays on it,
    /// and its passengers are not what the command leaves.
    public func trackPreviewCopy() -> GameWorld {
        var copy = pricingCopy()
        copy.trackEditDepth += 1
        return copy
    }

    /// Sets the network's fare rules. From then on fares change demand
    /// (see ``FareRules/demandFactor(fare:)``) while the company is managed.
    /// Free.
    ///
    /// - Throws: ``GameError/invalidFareRules`` for rules
    ///   ``FareRules/isValid`` refuses.
    public mutating func setFareRules(_ rules: FareRules) throws(GameError) {
        guard rules.isValid else { throw .invalidFareRules }
        accounts.fareRules = rules
        passengerPlan = PassengerPlanCache()
    }

    /// Sets the city's fare baseline (see ``CompanyAccounts/fareBaseline``):
    /// the reference picks it by city (`metroFareDemandBaselineForCity`,
    /// 0.75 for its default city, 5.50 for the most expensive). Free.
    ///
    /// - Throws: ``GameError/invalidFareRules`` for a baseline outside 0.01
    ///   to ``FareRules/maximumFare``.
    public mutating func setFareBaseline(_ baseline: Money) throws(GameError) {
        guard (Money(1)...FareRules.maximumFare).contains(baseline) else { throw .invalidFareRules }
        accounts.fareBaseline = baseline
        passengerPlan = PassengerPlanCache()
    }

    /// Sets the high-speed fare table (decision 325): a trip that rides a
    /// high-speed line between two stations of it pays the table's fare
    /// in place of the kilometres' (decision 168). Replaces the table; an
    /// empty one goes back to the kilometres. Free.
    ///
    /// - Throws: ``GameError/unknownStation(_:)`` for a station the world
    ///   does not have, or ``GameError/invalidFareRules`` for a pair of one
    ///   station, a pair twice, or a fare outside 0.01 to
    ///   ``FareRules/maximumFare``.
    public mutating func setHighSpeedFares(_ fares: [HighSpeedFare]) throws(GameError) {
        for fare in fares {
            for id in [fare.from, fare.to] where station(id: id) == nil { throw .unknownStation(id) }
        }
        let table = fares.sorted { $0.key < $1.key }
        guard HighSpeedFare.isTable(table) else { throw .invalidFareRules }
        accounts.highSpeedFares = table
    }

    /// Decision 499: a world saved before version 76 kept the real
    /// high-speed fares at NT$10 to its dollar, read times 3 like every
    /// amount; this makes each the real table's New Taiwan dollars, times
    /// 10 in all (exact: each was read as a multiple of 3). A fare that
    /// would pass ``FareRules/maximumFare`` stays as it is.
    mutating func convertHighSpeedFaresToNewTaiwanDollars() {
        accounts.highSpeedFares = accounts.highSpeedFares.map { pair in
            let fare = pair.fare.amount / 3 * 10
            return fare <= FareRules.maximumFare.amount ? HighSpeedFare(between: pair.from, and: pair.to, fare: Money(fare)) : pair
        }
    }

    /// Borrows `amount` from the bank (decision 67): the balance goes up by
    /// it and the loan with it, and interest is paid on the loan every
    /// midnight. Only a managed company borrows, in whole
    /// ``CompanyAccounts/loanStep``s, up to ``CompanyAccounts/maximumLoan``
    /// in all.
    ///
    /// - Throws, checked in this order: ``GameError/loanNeedsManagement``,
    ///   ``GameError/loanNeedsLimitedFunds`` with unlimited funds (the
    ///   loan would go up and no money come in; decision 715, section 8),
    ///   or ``GameError/invalidLoanAmount``.
    public mutating func borrow(_ amount: Money) throws(GameError) {
        guard accounts.mode == .management else { throw .loanNeedsManagement }
        guard !economy.unlimitedFunds else { throw .loanNeedsLimitedFunds }
        guard Self.isLoanStep(amount), amount <= CompanyAccounts.maximumLoan - accounts.loan,
              economy.balance.amount <= Self.maximumBalance - amount.amount else { throw .invalidLoanAmount }
        accounts.loan = accounts.loan + amount
        economy.earn(amount)
        bookLoan(borrowed: amount)
    }

    /// Repays `amount` of the loan from the balance (decision 67), in whole
    /// ``CompanyAccounts/loanStep``s and no more than is owed. Allowed in
    /// free play too, so a company that stopped being managed can still
    /// clear its debt.
    ///
    /// - Throws, checked in this order: ``GameError/invalidLoanAmount``,
    ///   ``GameError/loanNeedsLimitedFunds`` with unlimited funds (the
    ///   loan would go down and no money leave; decision 715, section 8),
    ///   or ``GameError/insufficientFunds(required:available:)`` when the
    ///   balance is less than `amount`.
    public mutating func repayLoan(_ amount: Money) throws(GameError) {
        guard Self.isLoanStep(amount), amount <= accounts.loan else { throw .invalidLoanAmount }
        guard !economy.unlimitedFunds else { throw .loanNeedsLimitedFunds }
        try economy.spend(amount)
        accounts.loan = accounts.loan - amount
        bookLoan(repaid: amount)
    }

    private static func isLoanStep(_ amount: Money) -> Bool {
        amount > .zero && amount.amount % CompanyAccounts.loanStep.amount == 0
    }

    // MARK: - Queries

    /// The fare a passenger from `origin` to `destination` pays: the rule's
    /// fare for the straight-line distance between the stations' points, or
    /// 5 if that is 0 or less, and ``outsideFare`` more to or from an outside
    /// connection (decision 137). With `highSpeed`, a trip that rides a
    /// high-speed line (decision 168), the kilometres' fare
    /// (``HighSpeed/fare(squaredDistance:)``) if it is more; or, between
    /// two stations of the high-speed fare table (decision 325), the
    /// table's fare. With `stateTrack`, a trip that rides a line bought on
    /// the state's track (decision 828), the kilometre fare
    /// (``LineAcquisition/stateTrackFare(squaredDistance:)``) if it is more.
    /// `nil` for the same station or an unknown one.
    public func tripFare(from origin: StationID, to destination: StationID, highSpeed: Bool = false, stateTrack: Bool = false) -> Money? {
        guard origin != destination, let squared = squaredDistance(from: origin, to: destination) else { return nil }
        var fare = FareRules.charged(accounts.effectiveFareRules.fare(squaredDistance: squared))
        // Decision 168: a trip that rides a high-speed line pays the
        // high-speed fare, if that is more than the network's.
        // Decision 325: a pair of the real fare table pays its fare, as the
        // real line charges it, however it compares with the network's.
        if highSpeed {
            fare = accounts.highSpeedFare(between: origin, and: destination) ?? max(fare, HighSpeed.fare(squaredDistance: squared))
        }
        // Decision 828: a trip that rides a line on the state's track pays
        // the kilometre fare, if that is more.
        if stateTrack {
            fare = max(fare, LineAcquisition.stateTrackFare(squaredDistance: squared))
        }
        guard isOutsideConnection(origin) || isOutsideConnection(destination) else { return fare }
        return fare + outsideFare
    }

    /// The finance report's statements for `period`: the one containing
    /// the current day and the one before.
    public func financeReport(_ period: FinancePeriod) -> (current: FinanceSummary, previous: FinanceSummary) {
        accounts.report(period, day: dayIndex(of: clock.now))
    }

    /// The square of the straight-line distance between two stations'
    /// points, in world units, exactly (Stage F3d; until then it was the
    /// distance between the 1024-unit tiles under them). Stations stand in
    /// the world's bounds, so each difference is below 2^25 and the sum of
    /// the squares below 2^51.
    func squaredDistance(from origin: StationID, to destination: StationID) -> Int64? {
        guard let a = station(id: origin), let b = station(id: destination) else { return nil }
        let dx = a.point.x - b.point.x
        let dy = a.point.y - b.point.y
        return dx * dx + dy * dy
    }

    /// How much of the pair's demand its fare keeps, in thousandths, or
    /// `nil` while fares do not change demand: the company is free, or the
    /// player never set fare rules.
    func demandFactor(from origin: StationID, to destination: StationID) -> Int64? {
        guard accounts.mode == .management, accounts.fareRules != nil, origin != destination,
              let squared = squaredDistance(from: origin, to: destination)
        else { return nil }
        // The reference's demand reads the rule's fare, before the minimum.
        return FareRules.demandFactor(fare: accounts.effectiveFareRules.fare(squaredDistance: squared), baseline: accounts.fareBaseline)
    }

    // MARK: - Accrual

    /// `amount` at `fareClass` thousandths (decision 1138), rounded half
    /// up, and no more than the hour holds (``maximumHourly``): the whole
    /// and the rest are multiplied apart, so no product overflows for any
    /// class a train may have.
    static func classed(_ amount: Int64, fareClass: Int64) -> Int64 {
        guard fareClass != Train.standardFareClass else { return amount }
        let capped = min(max(0, amount), maximumHourly)
        return capped / 1_000 * fareClass + (capped % 1_000 * fareClass + 500) / 1_000
    }

    /// `count` passengers from `origin` to `destination` boarded: they pay
    /// the fare now, in whole dollars (`Math.round(count × fare)`). The
    /// hour's fares and counts stop at ``maximumHourly``, the most a save
    /// holds: the largest fare the commands take, ``FareRules/maximumFare``,
    /// reaches it with about a thousand boarders, far beyond any real fare.
    /// Returns what was added to the hour's fares (decision 179 shares it
    /// among the lines).
    ///
    /// Decision 1138: at `fareClass` thousandths of the fare, the class of
    /// the train they boarded (``Train/fareClass``), the group's fares
    /// rounded to whole dollars together as before.
    ///
    /// Decision 1802: and with what the climb adds
    /// (``climbPermille(from:to:)``), which moves no demand either.
    @discardableResult
    mutating func chargeFares(_ count: Int64, from origin: StationID, to destination: StationID, highSpeed: Bool = false,
                              stateTrack: Bool = false, fareClass: Int64 = Train.standardFareClass) -> Money {
        guard accounts.mode == .management, count > 0,
              let fare = tripFare(from: origin, to: destination, highSpeed: highSpeed, stateTrack: stateTrack) else { return .zero }
        let before = accounts.pending.fareRevenue
        // Decision 1800: at the world's revenue modifier, which moves what
        // is paid and not the demand; capped as the hour is.
        let classed = Self.classed(count * fare.amount, fareClass: fareClass)
        let climbed = Self.classed(classed, fareClass: 1_000 + climbPermille(from: origin, to: destination))
        let charged = min(ruleModifiers.revenue(Money(climbed)), Money(Self.maximumHourly))
        let fares = before.amount + Self.wholeDollars(charged.amount).amount
        accounts.pending.fareRevenue = Money(min(fares, Self.maximumHourly / 100 * 100))
        accounts.pending.fareTrips = min(accounts.pending.fareTrips + count, Self.maximumHourly)
        return accounts.pending.fareRevenue - before
    }

    /// A line's train left a stop for its next, `distance` world units
    /// away, with `passengers` on board and `seats` rated; each count stops
    /// at its bound, as the fares do.
    /// With rolling-stock economics on (decision 180) the company's
    /// distance counts `operatingPermille` thousandths of itself, the train
    /// type's weight, rounded down; the line's own keeps the real distance.
    mutating func countDeparture(distance: Int64, passengers: Int64, seats: Int64, on line: LineID? = nil, operatingPermille: Int64 = 1_000) {
        guard accounts.mode == .management else { return }
        if let line { countLineDeparture(on: line, distance: distance, passengers: passengers, seats: seats) }
        accounts.pending.departures = min(accounts.pending.departures + 1, Self.maximumDepartures)
        let weighted = operatingPermille == 1_000 ? distance : distance * operatingPermille / 1_000
        accounts.pending.trainDistance = min(accounts.pending.trainDistance + weighted, Self.maximumHourly)
        accounts.pending.passengers = min(accounts.pending.passengers + passengers, Self.maximumHourly)
        accounts.pending.seats = min(accounts.pending.seats + seats, Self.maximumHourly)
    }

    /// `cents` rounded half up to whole dollars, in cents.
    static func wholeDollars(_ cents: Int64) -> Money {
        Money(CompanyAccounts.floorDivide(cents + 50, 100) * 100)
    }

    /// `numerator / denominator` dollars, rounded half up to whole dollars,
    /// in cents: the reference's `Math.round` on a sum it computed in
    /// floating point, here exactly.
    static func roundedDollars(_ numerator: Int64, over denominator: Int64) -> Money {
        Money(CompanyAccounts.floorDivide(2 * numerator + denominator, 2 * denominator) * 100)
    }

    // MARK: - Settlement

    /// The network's fixed assets at the moment of a settlement: its
    /// stations (each line's own, once each: a station two lines call at
    /// counts for both, as the reference counts each line's stations,
    /// `metroEconomyFixedAssets`), its route
    /// length (each line's own service, out to its far end, or once round
    /// a ring, in world units; 0 for one that cannot be driven) and its
    /// trains (each
    /// service's most at any level).
    struct FixedAssets {
        let stations: Int64
        let routeLength: Int64
        let trains: Int64
        /// What the trains weigh in running costs, in thousandths of a
        /// standard train: 1,000 each in a world without rolling-stock
        /// economics; with it (decision 180), each train that is on a line
        /// weighs its cars by its type (``RollingStock/weight(of:cars:)``),
        /// whether or not the line has it in service now. A train on no line
        /// costs nothing to run, as before.
        let trainWeight: Int64
        /// The same, line by line (decision 179): they add up to the totals.
        let lines: [LineAssets]
    }

    struct LineAssets {
        let id: LineID
        let stations: Int64
        let routeLength: Int64
        let trains: Int64
        /// Its trains' weight, as ``FixedAssets/trainWeight`` (decision 180).
        let trainWeight: Int64
    }

    func fixedAssets(memo: inout DispatchMemo) -> FixedAssets {
        var stations: Int64 = 0
        var length: Int64 = 0
        var trains: Int64 = 0
        var weight: Int64 = 0
        var perLine: [LineAssets] = []
        // Decision 828: the lines bought on the state's track.
        let onStateTrack = Set(acquisitions.filter(\.stateTrack).compactMap(\.line))
        for line in lines {
            var lineLength: Int64 = 0
            var lineTrains: Int64 = 0
            var lineWeight: Int64 = 0
            stations += Int64(Set(line.stops).count)
            let journey: LineJourney?
            if let known = memo.journeys[line.id]?[0] {
                journey = known
            } else {
                journey = self.journey(of: line, service: 0)
                memo.journeys[line.id, default: [:]][0] = journey
            }
            if let journey {
                // A ring's journey is one lap (see ``LineJourney/legs``), its
                // whole route, as the reference measures a ring closed.
                let route = journey.isRing ? journey.legs[...] : journey.legs.prefix(journey.legs.count / 2)
                lineLength = route.reduce(0) { $0 + $1.path.distance }
                // Decision 828: the state keeps a bought line's track; the
                // line pays the access charge, a share of what keeping it
                // would cost.
                if onStateTrack.contains(line.id) {
                    lineLength = lineLength * LineAcquisition.stateTrackAccessPermille / 1_000
                }
                length += lineLength
            }
            for service in 0..<line.serviceCount {
                let counts = service == 0 ? line.trainsInService : line.patterns[service - 1].trainsInService
                lineTrains += Int64(max(counts.peak, counts.offPeak, counts.low))
                if rollingStockEconomics {
                    for id in line.trains(ofService: service) {
                        if let train = train(id: id) { lineWeight += RollingStock.weight(of: train.type, cars: train.cars) }
                    }
                }
            }
            trains += lineTrains
            if !rollingStockEconomics { lineWeight = lineTrains * 1_000 }
            weight += lineWeight
            perLine.append(LineAssets(
                id: line.id, stations: Int64(Set(line.stops).count), routeLength: lineLength, trains: lineTrains, trainWeight: lineWeight
            ))
        }
        return FixedAssets(stations: stations, routeLength: length, trains: trains, trainWeight: weight, lines: perLine)
    }

    /// World units in a kilometre.
    static let unitsPerKilometre: Int64 = 1_000 * WorldCoordinate.unitsPerMetre

    /// The settlements due at the start of the minute from `now`: the hour
    /// that ended, if `now` is on the hour, then the day that ended, if
    /// `now` is midnight (the reference settles the hour before the day).
    mutating func settleAccounts(at now: GameTime, memo: inout DispatchMemo) {
        guard accounts.mode == .management, now.seconds % GameTime.secondsPerHour == 0, let opened = accounts.openedAt, opened < now else { return }
        accounts.openedAt = now
        let assets = fixedAssets(memo: &memo)
        settleHour(at: now, assets: assets)
        if now.seconds % GameTime.secondsPerDay == 0 {
            settleDay(endingBefore: now, assets: assets)
        }
    }

    private mutating func settleHour(at now: GameTime, assets: FixedAssets) {
        let pending = accounts.pending
        let km = Self.unitsPerKilometre
        // 75·departures + 42·train-km + 18·stations, over 64000.
        let operating = ruleModifiers.otherCost(Self.roundedDollars(
            (225 * pending.departures + 54 * assets.stations) * km + 126 * pending.trainDistance, over: km
        ))
        // The trains' weight is in thousandths, so the sum is over a
        // thousand kilometres' worth of units; a world without rolling-stock
        // economics weighs 1,000 a train and rounds as it always did.
        // Decision 1800: at the world's modifier, still whole dollars, which
        // the lines share.
        let maintenance = Self.wholeDollars(ruleModifiers.maintenanceCost(
            Self.roundedDollars((36 * assets.routeLength + 27 * pending.trainDistance) * 1_000 + 24 * assets.trainWeight * km, over: km * 1_000)
        ).amount)
        accounts.pending = .empty
        countDepotHour(assets: assets)
        // Decision 179: the lines' shares of the hour.
        settleLineHour(day: dayIndex(of: GameTime(seconds: now.seconds - GameTime.secondsPerMinute)), assets: assets, operating: operating, maintenance: maintenance)
        // Decision 2194: trips count on their day even in an hour that
        // neither earned nor cost anything.
        guard pending.fareRevenue > .zero || operating > .zero || maintenance > .zero || pending.fareTrips > 0 else { return }
        let breakdown = [
            LedgerLine(item: .fareRevenue, amount: pending.fareRevenue),
            LedgerLine(item: .operatingCost, amount: .zero - operating),
            LedgerLine(item: .maintenanceCost, amount: .zero - maintenance),
        ]
        let amount = pending.fareRevenue - operating - maintenance
        // The hour belongs to the day it ran in: the reference settles the
        // hour that ends at midnight before the day turns.
        let day = dayIndex(of: GameTime(seconds: now.seconds - GameTime.secondsPerMinute))
        write(LedgerEntry(kind: .hourlyNet, time: now, amount: amount, breakdown: breakdown, crowding: crowding()), day: day)
        accounts.addTrips(pending.fareTrips, day: day)
    }

    private mutating func settleDay(endingBefore now: GameTime, assets counted: FixedAssets) {
        let km = Self.unitsPerKilometre
        // Decision 209: the trains' hours in their depots pay no energy or
        // crew.
        let assets = restingInDepots(counted)
        // The day's last minute.
        let time = GameTime(seconds: now.seconds - GameTime.secondsPerMinute)
        let day = dayIndex(of: time)
        // Each part is rounded on its own; the total is the rounded sum, as
        // in the reference, so they may differ by a dollar.
        var routeEnergy = Self.roundedDollars(660 * assets.routeLength, over: km)
        var trainEnergy = Self.roundedDollars(1_080 * assets.trainWeight, over: 1_000)
        // Decision 162: a fuel spell makes the day's energy dearer or
        // cheaper, each part rounded to whole dollars and the row their sum
        // (a ledger row is its breakdown's sum).
        if let index = fuelSpell(onDay: day)?.index {
            routeEnergy = Self.roundedDollars(660 * assets.routeLength * index, over: km * 1_000)
            trainEnergy = Self.roundedDollars(1_080 * assets.trainWeight * index, over: 1_000_000)
        }
        // Decision 1800: nothing in a world without costs.
        routeEnergy = ruleModifiers.otherCost(routeEnergy)
        trainEnergy = ruleModifiers.otherCost(trainEnergy)
        let energy = routeEnergy + trainEnergy
        if energy > .zero {
            write(LedgerEntry(
                kind: .dailyEnergy, time: time, amount: .zero - energy,
                breakdown: [LedgerLine(item: .routeEnergy, amount: .zero - routeEnergy), LedgerLine(item: .trainEnergy, amount: .zero - trainEnergy)]
            ), day: day)
        }
        // Decision 67: the day's interest on what is owed at midnight, 5 % a
        // banker's 360-day year, rounded to whole dollars.
        let interest = Self.dailyLoanInterest(on: accounts.loan)
        if interest > .zero {
            write(LedgerEntry(
                kind: .dailyInterest, time: time, amount: .zero - interest,
                breakdown: [LedgerLine(item: .loanInterest, amount: .zero - interest)]
            ), day: day)
        }
        // Decision 715: the term loans that fall due as the next day begins.
        settleTermLoans(day: day, time: time)
        let trainStaff = ruleModifiers.otherCost(Self.roundedDollars(1_440 * assets.trainWeight, over: 1_000))
        settleLineDay(day: day, assets: assets, routeEnergy: routeEnergy, trainEnergy: trainEnergy, trainStaff: trainStaff)
        // Decision 223: the trip log keeps the day that ended and the new
        // one.
        dropTrips(before: day)
        let stationStaff = ruleModifiers.otherCost(Money(1_860 * assets.stations * 100))
        let staff = stationStaff + trainStaff
        if staff > .zero {
            write(LedgerEntry(
                kind: .dailyStaff, time: time, amount: .zero - staff,
                breakdown: [
                    LedgerLine(item: .stationStaff, amount: .zero - stationStaff),
                    LedgerLine(item: .trainStaff, amount: .zero - trainStaff),
                ]
            ), day: day)
        }
        // Decision 209: the depots' sidings. Decision 2194: in whole dollars
        // at the world's modifier, as the hour's maintenance is.
        let depotFee = Self.wholeDollars(ruleModifiers.maintenanceCost(Money(Self.depotSidingDailyFee.amount * depotSidingCount())).amount)
        if depotFee > .zero {
            write(LedgerEntry(
                kind: .dailyDepot, time: time, amount: .zero - depotFee,
                breakdown: [LedgerLine(item: .depotUpkeep, amount: .zero - depotFee)]
            ), day: day)
        }
        // Decision 736: with the annual taxes, the stations' upkeep by
        // the length of their platforms.
        settleStationUpkeep(day: day, time: time)
        // Decision 993: a thirtieth of the monthly fee of each line bought
        // with one.
        settleLineFees(day: day, time: time)
        // Decision 94: the company's buildings' rent, upkeep and tax.
        settleProperty(day: day, time: time)
        settleTourism(day: day, time: time)
        settleDayPasses(day: day, time: time)
        settleBuses(day: day, time: time)
        settleCableways(day: day, time: time)
        settleFerries(day: day, time: time)
        settleStationCommerce(day: day, time: time)
        settleUnderground(day: day, time: time)
        // Decision 183: the city's requests are judged, and as a month
        // begins its subsidies paid and its new requests drawn, before the
        // day's tax: a subsidy is taxable profit.
        judgeCityRequests(endingWith: day, time: time)
        // Decision 1802: the lines' punctuality and the government's
        // contracts, taxable likewise.
        settleEconomyDepth(day: day, time: time)
        // Phase 7a: the assets are written down for the day, then the day's
        // profit is taxed (decision 131) or, with the annual taxes, the
        // year before's tax paid when due (decision 734), then a year's
        // last day closes the year.
        depreciateAssets(day: day)
        if !annualTaxes {
            let tax = ruleModifiers.otherCost(Self.dailyTax(on: accounts.report(.day, day: day).current.profitBeforeTax))
            if tax > .zero {
                write(LedgerEntry(
                    kind: .dailyTax, time: time, amount: .zero - tax,
                    breakdown: [LedgerLine(item: .incomeTax, amount: .zero - tax)]
                ), day: day)
            }
        }
        payTaxesDue(day: day, time: time)
        closeYear(endingWith: day)
        // Decision 86: the goals are judged once the day is settled.
        judgeScenario(endingWith: day)
        // Decision 1072: the optional long-term career goal is judged at midnight too.
        judgeCareerGoal(endingWith: day)
        // Decision 160: the best day, for the tiles of the map it opens.
        recordBestDay(endingWith: day)
    }

    /// Decision 209: adds the hour that ended to each line's hours in its
    /// depot (``CompanyAccounts/depotHours``): with rolling-stock
    /// economics, the weight of its trains standing in the depot; without,
    /// a standard train for each train it plans to run (see
    /// ``FixedAssets``) that its trains out of the depot fall short of.
    private mutating func countDepotHour(assets: FixedAssets) {
        for (line, counted) in zip(lines, assets.lines) where !line.depots.isEmpty {
            var parked = 0, resting: Int64 = 0
            for id in line.assignedTrains {
                guard let train = train(id: id), isInDepot(train, of: line) else { continue }
                parked += 1
                resting += RollingStock.weight(of: train.type, cars: train.cars)
            }
            guard parked > 0 else { continue }
            if !rollingStockEconomics {
                let out = Int64(line.assignedTrains.count - parked)
                resting = max(0, counted.trains - out) * 1_000
            }
            // Capped as a save is checked, so the world always saves.
            resting = min(resting, counted.trainWeight, Self.maximumHourly)
            guard resting > 0 else { continue }
            if let index = accounts.depotHours.firstIndex(where: { $0.line == line.id }) {
                accounts.depotHours[index].weightHours = min(accounts.depotHours[index].weightHours + resting, Self.maximumHourly)
            } else {
                accounts.depotHours.append(DepotHours(line: line.id, weightHours: resting))
                accounts.depotHours.sort { $0.line < $1.line }
            }
        }
    }

    /// `assets` with each line's trains weighing less by its day's hours
    /// in its depot (decision 209), a day's weight for 24 of them, never
    /// below nothing; the hours are cleared. `assets` itself when no train
    /// stood in a depot.
    private mutating func restingInDepots(_ assets: FixedAssets) -> FixedAssets {
        guard !accounts.depotHours.isEmpty else { return assets }
        let hours = accounts.depotHours
        accounts.depotHours = []
        let lines = assets.lines.map { line -> LineAssets in
            guard let resting = hours.first(where: { $0.line == line.id })?.weightHours else { return line }
            let weight = max(0, line.trainWeight - resting / 24)
            return LineAssets(id: line.id, stations: line.stations, routeLength: line.routeLength, trains: line.trains, trainWeight: weight)
        }
        return FixedAssets(
            stations: assets.stations, routeLength: assets.routeLength, trains: assets.trains,
            trainWeight: lines.reduce(0) { $0 + $1.trainWeight }, lines: lines
        )
    }

    /// A day's interest on `loan`: `loan × 5 % ÷ 360`, rounded half up to
    /// whole dollars (decision 67).
    public static func dailyLoanInterest(on loan: Money) -> Money {
        roundedDollars(loan.amount * CompanyAccounts.interestBasisPoints, over: 100 * 10_000 * CompanyAccounts.interestYearDays)
    }

    /// The tax on a day's profit before tax (decision 131): ``CompanyAccounts/taxPercent``
    /// of what is beyond ``CompanyAccounts/taxFreeProfit``, rounded half up
    /// to whole dollars; nothing on a loss or less.
    public static func dailyTax(on profit: Money) -> Money {
        guard profit > CompanyAccounts.taxFreeProfit else { return .zero }
        return roundedDollars((profit - CompanyAccounts.taxFreeProfit).amount * CompanyAccounts.taxPercent, over: 100 * 100)
    }

    /// Writes `entry` and moves the balance by its amount, which may take
    /// it below zero (`allowNegativeBalance`).
    mutating func write(_ entry: LedgerEntry, day: Int64) {
        economy.settle(entry.amount)
        accounts.record(entry, day: day)
    }

    func dayIndex(of time: GameTime) -> Int64 {
        CompanyAccounts.floorDivide(time.seconds, GameTime.secondsPerDay)
    }

    /// The network's crowding now (see ``CrowdingMetrics``).
    func crowding() -> CrowdingMetrics {
        let waiting = passengers.map(\.waitingCount)
        var full: Int64 = 0
        var load: Int64 = 0
        for entry in riders {
            guard let train = train(id: entry.train) else { continue }
            let count = entry.count
            if count >= train.ratedCapacity { full += 1 }
            load = max(load, (2_000 * count + train.ratedCapacity) / (2 * train.ratedCapacity))
        }
        return CrowdingMetrics(
            crowdedStations: Int64(waiting.count { $0 > CrowdingMetrics.crowdedWaiting }), fullTrains: full,
            maxWaiting: waiting.max() ?? 0, maxLoad: load
        )
    }

    // MARK: - Validation

    /// Why the accounts break a G1c rule, or `nil`: counts, amounts and the
    /// balance are within bounds, rows are not dated after now and are
    /// shaped as settlements write them, and days are in order, each once,
    /// none after today.
    func accountsProblem() -> String? {
        let pending = accounts.pending
        let counts = [pending.fareTrips, pending.trainDistance, pending.passengers, pending.seats, pending.fareRevenue.amount]
        guard counts.allSatisfy({ (0...Self.maximumHourly).contains($0) }), (0...Self.maximumDepartures).contains(pending.departures) else {
            return "The hour's accrued counts are out of range."
        }
        guard (-Self.maximumBalance...Self.maximumBalance).contains(economy.balance.amount) else { return "The balance is out of range." }
        guard pending.fareRevenue.amount % 100 == 0 else { return "The hour's fares must be whole dollars." }
        guard (Money(1)...FareRules.maximumFare).contains(accounts.fareBaseline) else { return "The fare baseline is out of range." }
        if let price = accounts.dayPass {
            guard (Money(100)...FareRules.maximumFare).contains(price), price.amount % 100 == 0 else { return "The day pass's price is out of range." }
        }
        guard (.zero...CompanyAccounts.maximumLoan).contains(accounts.loan),
              accounts.loan.amount % CompanyAccounts.loanStep.amount == 0 else {
            return "The loan must be whole loan steps, up to the most the bank lends."
        }
        if let problem = termLoansProblem() { return problem }
        guard [accounts.incomeTaxPayable, accounts.houseTaxPayable, accounts.landTaxPayable].allSatisfy({ (0...Self.maximumAccrued).contains($0.amount) }) else {
            return "The taxes owed are out of range."
        }
        guard accounts.entries.allSatisfy({ $0.time <= clock.now }) else { return "Ledger rows cannot be dated after now." }
        if let opened = accounts.openedAt {
            guard opened <= clock.now else { return "The accounts cannot open after now." }
        } else if accounts.mode == .management {
            return "Managed accounts must say when they opened."
        }
        guard accounts.entries.count <= CompanyAccounts.keptEntries, accounts.days.count <= CompanyAccounts.keptDays else {
            return "The accounts keep more rows or days than they may."
        }
        guard zip(accounts.days, accounts.days.dropFirst()).allSatisfy({ $0.day < $1.day }) else {
            return "Day accounts must be listed once each, by ascending day."
        }
        // Settlements book each row to the day it ran in, never a later one.
        guard accounts.days.last.map({ $0.day <= dayIndex(of: clock.now) }) ?? true else {
            return "Day accounts cannot be for a day after today."
        }
        let amounts = accounts.entries.flatMap { [$0.amount] + $0.breakdown.map(\.amount) }
            + accounts.days.flatMap {
                [$0.fareRevenue, $0.operatingCost, $0.maintenanceCost, $0.energyCost, $0.staffCost, $0.interestCost, $0.propertyRevenue, $0.propertyCost, $0.taxCost, $0.freightRevenue, $0.exportRevenue, $0.storageRent]
            }
        guard amounts.allSatisfy({ (-Self.maximumAccrued...Self.maximumAccrued).contains($0.amount) }) else { return "Ledger amounts are out of range." }
        guard accounts.days.allSatisfy({ (0...Self.maximumAccrued).contains($0.fareTrips) }) else { return "A day's trips are out of range." }
        guard accounts.days.allSatisfy({
            [$0.fareRevenue, $0.operatingCost, $0.maintenanceCost, $0.energyCost, $0.staffCost, $0.interestCost, $0.propertyRevenue, $0.propertyCost, $0.taxCost, $0.freightRevenue, $0.exportRevenue, $0.storageRent]
                .allSatisfy { $0 >= .zero }
        }) else {
            return "Day accounts cannot be negative."
        }
        // Decision 1151: each is a part of the day's freight or upkeep.
        guard accounts.days.allSatisfy({ $0.exportRevenue <= $0.freightRevenue && $0.storageRent <= $0.maintenanceCost }) else {
            return "A day's sales outside are part of its freight, and its storage rent of its upkeep."
        }
        guard accounts.entries.allSatisfy(Self.isWellFormed) else {
            return "A ledger row must have its kind's items, fares in and costs out, adding up to its amount."
        }
        return assetsProblem()
    }

    /// Whether `entry` is shaped as settlements write it: its kind's items
    /// in order, fares 0 or more and costs 0 or less, adding up to its
    /// amount, with crowding (none of it negative) only on an hourly row.
    static func isWellFormed(_ entry: LedgerEntry) -> Bool {
        let items: [LedgerItem] = switch entry.kind {
        case .hourlyNet: [.fareRevenue, .operatingCost, .maintenanceCost]
        case .dailyEnergy: [.routeEnergy, .trainEnergy]
        case .dailyStaff: [.stationStaff, .trainStaff]
        case .dailyInterest: [.loanInterest]
        case .dailyProperty: [.propertyRent, .propertyUpkeep, .propertyTax]
        case .buildingDemolition: [.propertyDemolition]
        case .dailyTax: [.incomeTax]
        case .hourlyFreight: [.freightRevenue]
        case .dailySubsidiary: [.subsidiarySales, .subsidiaryCost]
        case .dailyTourism: [.tourismRevenue, .tourismUpkeep]
        case .monthlySubsidy: [.subsidy]
        case .dailyDepot: [.depotUpkeep]
        case .dailyStationCommerce: [.stationCommerceRevenue, .stationCommerceUpkeep]
        case .dailyDayPass: [.dayPassSales, .dayPassFares]
        case .dailyBuses: [.busFares, .busRunning]
        case .dailyBusSubsidy: [.subsidy]
        case .dailyCableways: [.cablewayFares, .cablewayRunning]
        case .dailyFerries: [.ferryFares, .ferryRunning]
        case .dailyAirRoutes: [.airFares, .airRunning, .landingFees]
        case .drivenRun: [.drivingBonus]
        case .annualIncomeTax: [.incomeTax]
        case .annualHouseTax: [.houseTax]
        case .annualLandTax: [.propertyTax]
        case .dailyStationUpkeep: [.stationUpkeep]
        case .dailyLineFee: [.lineFee]
        case .hourlyExport: [.exportRevenue]
        case .dailyStorage: [.storageRent]
        case .dailyUnderground: [.undergroundMallRevenue, .undergroundMallUpkeep, .verticalLinkUpkeep]
        }
        guard entry.breakdown.map(\.item) == items,
              entry.breakdown.allSatisfy({ $0.item == .fareRevenue || $0.item == .propertyRent || $0.item == .freightRevenue || $0.item == .exportRevenue || $0.item == .subsidiarySales || $0.item == .tourismRevenue || $0.item == .stationCommerceRevenue || $0.item == .undergroundMallRevenue || $0.item == .subsidy || $0.item == .dayPassSales || $0.item == .busFares || $0.item == .cablewayFares || $0.item == .ferryFares || $0.item == .airFares || $0.item == .drivingBonus ? $0.amount >= .zero : $0.amount <= .zero }),
              entry.breakdown.reduce(Int64(0), { $0 + $1.amount.amount }) == entry.amount.amount
        else { return false }
        guard let crowding = entry.crowding else { return entry.kind != .hourlyNet }
        return entry.kind == .hourlyNet
            && [crowding.crowdedStations, crowding.fullTrains, crowding.maxWaiting, crowding.maxLoad].allSatisfy { (0...maximumAccrued).contains($0) }
    }

    /// The largest count or amount a save may hold: far beyond any game.
    static let maximumAccrued: Int64 = 1 << 50
    /// The largest an hour's count or fares may be, and its departures:
    /// small enough that settling the hour, and a day of such hours, stays
    /// within ``maximumAccrued``.
    static let maximumHourly: Int64 = 1 << 40
    static let maximumDepartures: Int64 = 1 << 30
    /// The largest balance either way a save may hold, so that settling
    /// can never overflow it.
    static let maximumBalance: Int64 = 1 << 62
}
