package io.github.a91453.railwaygame

/*
 * Decision 2182 (iOS decisions 36, 67, 131, 162, 168, 179, 180, 200, 209, 245,
 * 325, 499, 521, 715, 734, 736, 828, 1138, 1800, 1802 and 1919): fares,
 * borrowing and repayment, hourly and daily settlements, depot rest credits,
 * crowding metrics, and account validation. A 1:1 port of GameCore's
 * `Economy/Operations.swift`.
 *
 * Pure values and whole numbers only: what Swift reads and moves on a
 * `GameWorld`, this takes as an [OperationsWorld] and answers as a new one.
 * GameCore stays the one authority for a world; nothing in the app reads this
 * yet. Subsystems whose own rules live in other engines (term loans, station
 * upkeep, property, tourism, day passes, buses, cableways, ferries, station
 * commerce, city requests, economy depth, asset depreciation, annual tax
 * payments and year closing) can be wired via [OperationsDayHooks]. Where Swift
 * traps on overflow, this throws [ArithmeticException]. Change iOS first: the
 * tests read the Swift source.
 */

/** A station as `Operations.swift` reads it. */
internal data class OperationsStation(
    val id: Long,
    val point: CatalogPlanPoint,
    /** Whether it is an outside connection (iOS `isOutsideConnection(_:)`). */
    val isOutsideConnection: Boolean = false,
    /** Rail heights at the middle of each platform, for the climb bonus (iOS decision 1802). */
    val platformHeights: List<Long?> = emptyList(),
    /** Whether this station is a depot, and how many platforms/sidings it has (iOS decision 209). */
    val isDepot: Boolean = false,
    val platformCount: Long = 0L,
)

/** A service line as `Operations.swift`'s `fixedAssets` and `countDepotHour` read it. */
internal data class OperationsLine(
    val id: Long,
    /** Station IDs in stop order (duplicates allowed; distinct count is used for fixed assets). */
    val stops: List<Long>,
    /** Whether the line's service 0 journey is a ring (all legs) vs linear (first half of legs). */
    val isRing: Boolean = false,
    /** Distances of each leg in the line's service 0 journey, or `null` if the line cannot be driven. */
    val journeyLegDistances: List<Long>? = null,
    /** For each service (0 = main, 1.. = patterns), `max(peak, offPeak, low)` trains in service. */
    val serviceMaxTrains: List<Long> = emptyList(),
    /** Train IDs per service (in service order), used when `rollingStockEconomics` is on. */
    val serviceTrains: List<List<Long>> = emptyList(),
    /** All trains assigned to this line (iOS `line.assignedTrains`). */
    val assignedTrains: List<Long> = emptyList(),
    /** Whether this line has any depots (`!line.depots.isEmpty`). */
    val hasDepots: Boolean = false,
    /** Whether this line was bought on the state's track (iOS decision 828). */
    val isStateTrack: Boolean = false,
)

/** A train as `Operations.swift` reads it. */
internal data class OperationsTrain(
    val id: Long,
    /** Rated passenger capacity (positive). */
    val ratedCapacity: Long,
    /** Running-cost weight in thousandths of a standard train (`RollingStock.weight(of:cars:)`). */
    val operatingWeight: Long = 1_000L,
    /** Line IDs whose depot this train is currently standing in (`isInDepot(train, of: line)`). */
    val inDepotOfLines: Set<Long> = emptySet(),
)

/** Passengers currently aboard a train (iOS `GameWorld.riders` element). */
internal data class OperationsRider(
    val train: Long,
    val count: Long,
)

/** One line's fixed assets at the moment of a settlement (iOS `GameWorld.LineAssets`). */
internal data class OperationsLineAssets(
    val id: Long,
    val stations: Long,
    val routeLength: Long,
    val trains: Long,
    val trainWeight: Long,
) {
    fun toLineAccountsAssets(): LineAccountsAssets =
        LineAccountsAssets(line = id, stations = stations, routeLength = routeLength, trainWeight = trainWeight)
}

/** The network's fixed assets at the moment of a settlement (iOS `GameWorld.FixedAssets`). */
internal data class OperationsFixedAssets(
    val stations: Long,
    val routeLength: Long,
    val trains: Long,
    val trainWeight: Long,
    val lines: List<OperationsLineAssets>,
)

/** A fuel-price spell active on a day (iOS `FuelSpell.index`, in thousandths). */
internal data class OperationsFuelSpell(val index: Long)

/**
 * Optional subsystem hooks invoked at the exact points `Operations.swift`'s
 * `settleDay` calls into other modules. Defaults are no-ops so pure operations
 * rules can be tested standalone or composed with the other ported engines.
 */
internal data class OperationsDayHooks(
    val settleTermLoans: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val dropTrips: (world: OperationsWorld, beforeDay: Long) -> OperationsWorld = { w, _ -> w },
    val settleStationUpkeep: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleLineFees: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleProperty: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleTourism: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleDayPasses: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleBuses: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleCableways: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleFerries: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleStationCommerce: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleUnderground: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val judgeCityRequests: (world: OperationsWorld, endingWith: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val settleEconomyDepth: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val depreciateAssets: (world: OperationsWorld, day: Long) -> OperationsWorld = { w, _ -> w },
    val payTaxesDue: (world: OperationsWorld, day: Long, time: GameTime) -> OperationsWorld = { w, _, _ -> w },
    val closeYear: (world: OperationsWorld, endingWith: Long) -> OperationsWorld = { w, _ -> w },
    val judgeScenario: (world: OperationsWorld, endingWith: Long) -> OperationsWorld = { w, _ -> w },
    val judgeCareerGoal: (world: OperationsWorld, endingWith: Long) -> OperationsWorld = { w, _ -> w },
    val recordBestDay: (world: OperationsWorld, endingWith: Long) -> OperationsWorld = { w, _ -> w },
) {
    companion object {
        val NONE = OperationsDayHooks()
    }
}

/** The slice of a world `Operations.swift` reads and mutates. */
internal data class OperationsWorld(
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val accounts: CompanyAccounts = CompanyAccounts(),
    val clock: GameTime = GameTime.ZERO,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val stations: List<OperationsStation> = emptyList(),
    val lines: List<OperationsLine> = emptyList(),
    val trains: List<OperationsTrain> = emptyList(),
    /** Waiting counts at each station entry (iOS `passengers.map(\.waitingCount)`). */
    val waitingCounts: List<Long> = emptyList(),
    val riders: List<OperationsRider> = emptyList(),
    val rollingStockEconomics: Boolean = false,
    val annualTaxes: Boolean = false,
    val economyDepth: EconomyDepth? = null,
    val lineAccounts: LineAccounts? = null,
    val placedBuildingCount: Int = 0,
    val trackEditDepth: Int = 0,
    val fuelSpell: (day: Long) -> OperationsFuelSpell? = { null },
) {
    fun station(id: Long): OperationsStation? = stations.firstOrNull { it.id == id }

    fun train(id: Long): OperationsTrain? = trains.firstOrNull { it.id == id }

    /** Total sidings across all depot stations (`depotSidingCount()`). */
    fun depotSidingCount(): Long =
        stations.filter { it.isDepot }.fold(0L) { sum, station -> Math.addExact(sum, station.platformCount) }
}

/** Result of [OperationsEngine.chargeFares]: the updated world and what was added to the hour's fares. */
internal data class OperationsFareChargeResult(
    val world: OperationsWorld,
    val added: Money,
)

/** The rules of `Economy/Operations.swift`, on values. */
internal object OperationsEngine {
    /** The cash a [pricingCopy] holds: more than anything costs (iOS `GameWorld.pricingBalance`). */
    val PRICING_BALANCE: Money = GameEconomy.PRICING_BALANCE

    /** World units in a kilometre: `1,000 × 64` (iOS `GameWorld.unitsPerKilometre`). */
    const val UNITS_PER_KILOMETRE: Long = 1_000L * WorldCoordinate.UNITS_PER_METRE

    /** Standard fare class in thousandths (iOS `Train.standardFareClass`). */
    const val STANDARD_FARE_CLASS: Long = 1_000L

    /** State-track access charge permille and kilometre fare (iOS `LineAcquisition`, decision 828). */
    const val STATE_TRACK_ACCESS_PERMILLE: Long = 10L
    const val STATE_TRACK_CENTS_PER_KILOMETRE: Long = 500L

    /** Daily fee per depot siding: NT$1,200 (iOS `GameWorld.depotSidingDailyFee`, decision 209). */
    val DEPOT_SIDING_DAILY_FEE = Money(120_000L)

    /** The largest count or amount a save may hold: 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** The largest an hour's count or fares may be: 2^40. */
    const val MAXIMUM_HOURLY: Long = 1L shl 40

    /** The largest departures count in an hour: 2^30. */
    const val MAXIMUM_DEPARTURES: Long = 1L shl 30

    /** The largest balance either way a save may hold: 2^62. */
    const val MAXIMUM_BALANCE: Long = 1L shl 62

    // region Commands

    /**
     * Sets the economy mode. Becoming managed opens the accounts now. The
     * caller forgets earlier request calls via [RequestsEngine.forgetEarlierRequestCalls]
     * (decision 2172), clears the passenger plan cache, and refreshes land demand.
     */
    fun setEconomyMode(world: OperationsWorld, mode: EconomyMode): OperationsWorld {
        val openedAt = if (mode == EconomyMode.MANAGEMENT && world.accounts.mode != EconomyMode.MANAGEMENT) {
            world.clock
        } else {
            world.accounts.openedAt
        }
        return world.copy(accounts = world.accounts.copy(mode = mode, openedAt = openedAt))
    }

    /** Turns unlimited funds on or off (iOS decision 200). */
    fun setUnlimitedFunds(world: OperationsWorld, on: Boolean): OperationsWorld =
        world.copy(economy = world.economy.copy(unlimitedFunds = on))

    /** A copy of [world] holding [PRICING_BALANCE] to measure a multi-step command's price (iOS decision 245). */
    fun pricingCopy(world: OperationsWorld): OperationsWorld =
        world.copy(economy = world.economy.fundedForPricing())

    /**
     * [preview], built up from a [pricingCopy] of [original], paid from
     * [original]'s purse (iOS decision 1919), or `null` if the cost is
     * negative, a building came down, or [original] cannot afford it.
     */
    fun paid(preview: OperationsWorld, original: OperationsWorld): OperationsWorld? {
        val cost = PRICING_BALANCE - preview.economy.balance
        if (cost < Money.ZERO || preview.placedBuildingCount != original.placedBuildingCount) return null
        val spent = original.economy.spend(cost) as? GameEconSpendOutcome.Done ?: return null
        return preview.copy(economy = spent.economy)
    }

    /** A [pricingCopy] for previewing track while it is being laid (iOS decision 521). */
    fun trackPreviewCopy(world: OperationsWorld): OperationsWorld =
        pricingCopy(world).copy(trackEditDepth = Math.addExact(world.trackEditDepth, 1))

    /** Sets the network's fare rules. Refused with [GameError.InvalidFareRules] if invalid. */
    fun setFareRules(world: OperationsWorld, rules: FareRules): GameErrorOutcome<OperationsWorld> {
        if (!rules.isValid) return GameErrorOutcome.Refused(GameError.InvalidFareRules)
        return GameErrorOutcome.Done(world.copy(accounts = world.accounts.copy(fareRules = rules)))
    }

    /** Sets the city's fare baseline. Refused with [GameError.InvalidFareRules] outside 0.01..[FareRules.MAXIMUM_FARE]. */
    fun setFareBaseline(world: OperationsWorld, baseline: Money): GameErrorOutcome<OperationsWorld> {
        if (baseline !in Money(1L)..FareRules.MAXIMUM_FARE) return GameErrorOutcome.Refused(GameError.InvalidFareRules)
        return GameErrorOutcome.Done(world.copy(accounts = world.accounts.copy(fareBaseline = baseline)))
    }

    /**
     * Sets the high-speed fare table (iOS decision 325). Refused with
     * [GameError.UnknownStation] for a missing station, or
     * [GameError.InvalidFareRules] for an invalid table.
     */
    fun setHighSpeedFares(world: OperationsWorld, fares: List<HighSpeedFare>): GameErrorOutcome<OperationsWorld> {
        for (fare in fares) {
            if (world.station(fare.from) == null) return GameErrorOutcome.Refused(GameError.UnknownStation(fare.from))
            if (world.station(fare.to) == null) return GameErrorOutcome.Refused(GameError.UnknownStation(fare.to))
        }
        val table = fares.sortedBy { it.key }
        if (!HighSpeedFare.isTable(table)) return GameErrorOutcome.Refused(GameError.InvalidFareRules)
        return GameErrorOutcome.Done(world.copy(accounts = world.accounts.copy(highSpeedFares = table)))
    }

    /** Converts pre-v76 real high-speed fares (read times 3) to New Taiwan dollars (times 10 in all, iOS decision 499). */
    fun convertHighSpeedFaresToNewTaiwanDollars(world: OperationsWorld): OperationsWorld {
        val converted = world.accounts.highSpeedFares.map { pair ->
            val fare = Math.multiplyExact(pair.fare.amount / 3L, 10L)
            if (fare <= FareRules.MAXIMUM_FARE.amount) {
                HighSpeedFare.between(pair.from, pair.to, Money(fare))
            } else {
                pair
            }
        }
        return world.copy(accounts = world.accounts.copy(highSpeedFares = converted))
    }

    /**
     * Borrows [amount] from the bank (iOS decision 67), in whole
     * [CompanyAccounts.LOAN_STEP]s up to [CompanyAccounts.MAXIMUM_LOAN].
     * Checked in order: management mode, limited funds, valid amount and room.
     */
    fun borrow(world: OperationsWorld, amount: Money): GameErrorOutcome<OperationsWorld> {
        if (world.accounts.mode != EconomyMode.MANAGEMENT) return GameErrorOutcome.Refused(GameError.LoanNeedsManagement)
        if (world.economy.unlimitedFunds) return GameErrorOutcome.Refused(GameError.LoanNeedsLimitedFunds)
        if (!isLoanStep(amount) || amount > CompanyAccounts.MAXIMUM_LOAN - world.accounts.loan ||
            world.economy.balance.amount > MAXIMUM_BALANCE - amount.amount
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidLoanAmount)
        }
        val nextAccounts = bookLoan(
            accounts = world.accounts.copy(loan = world.accounts.loan + amount),
            day = dayIndex(world.clock),
            borrowed = amount,
        )
        return GameErrorOutcome.Done(world.copy(economy = world.economy.earn(amount), accounts = nextAccounts))
    }

    /**
     * Repays [amount] of the revolving loan from the balance (iOS decision 67),
     * allowed in free play too. Checked in order: valid step within loan,
     * limited funds, sufficient balance.
     */
    fun repayLoan(world: OperationsWorld, amount: Money): GameErrorOutcome<OperationsWorld> {
        if (!isLoanStep(amount) || amount > world.accounts.loan) return GameErrorOutcome.Refused(GameError.InvalidLoanAmount)
        if (world.economy.unlimitedFunds) return GameErrorOutcome.Refused(GameError.LoanNeedsLimitedFunds)
        val spent = when (val outcome = world.economy.spend(amount)) {
            is GameEconSpendOutcome.Done -> outcome.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(outcome.required, outcome.available))
        }
        val nextAccounts = bookLoan(
            accounts = world.accounts.copy(loan = world.accounts.loan - amount),
            day = dayIndex(world.clock),
            repaid = amount,
        )
        return GameErrorOutcome.Done(world.copy(economy = spent, accounts = nextAccounts))
    }

    private fun isLoanStep(amount: Money): Boolean =
        amount > Money.ZERO && amount.amount % CompanyAccounts.LOAN_STEP.amount == 0L

    private fun bookLoan(
        accounts: CompanyAccounts,
        day: Long,
        borrowed: Money = Money.ZERO,
        repaid: Money = Money.ZERO,
    ): CompanyAccounts {
        if (accounts.mode != EconomyMode.MANAGEMENT) return accounts
        val booked = accounts.toAssetsAccounts().bookCapital(day) {
            it.copy(borrowed = it.borrowed + borrowed, repaid = it.repaid + repaid)
        }
        return accounts.copy(capitalDays = booked.capitalDays)
    }

    // endregion

    // region Queries

    /** The extra fare charged to or from an outside connection (iOS `GameWorld.outsideFare`). */
    fun outsideFare(accounts: CompanyAccounts): Money =
        Money(Math.multiplyExact(DistanceDemandEngine.OUTSIDE_FARE_MULTIPLE, accounts.fareBaseline.amount))

    /** The kilometre fare on state track (iOS `LineAcquisition.stateTrackFare(squaredDistance:)`, decision 828). */
    fun stateTrackFare(squaredDistance: Long): Money {
        val units = FixedPoint.squareRoot(maxOf(0L, squaredDistance))
        val dollars = Math.addExact(Math.multiplyExact(units, STATE_TRACK_CENTS_PER_KILOMETRE), 3_200_000L) / 6_400_000L
        return Money(Math.multiplyExact(dollars, 100L))
    }

    /**
     * The fare a passenger from [origin] to [destination] pays, or `null` for
     * the same station or an unknown one.
     */
    fun tripFare(
        world: OperationsWorld,
        origin: Long,
        destination: Long,
        highSpeed: Boolean = false,
        stateTrack: Boolean = false,
    ): Money? {
        if (origin == destination) return null
        val squared = squaredDistance(world, origin, destination) ?: return null
        var fare = FareRules.charged(world.accounts.effectiveFareRules.fare(squaredDistance = squared))
        if (highSpeed) {
            fare = world.accounts.highSpeedFare(between = origin, and = destination)
                ?: maxOf(fare, HighSpeedEngine.fare(squared))
        }
        if (stateTrack) {
            fare = maxOf(fare, stateTrackFare(squared))
        }
        val originOutside = world.station(origin)?.isOutsideConnection == true
        val destinationOutside = world.station(destination)?.isOutsideConnection == true
        return if (originOutside || destinationOutside) fare + outsideFare(world.accounts) else fare
    }

    /** The finance report's statements for [period]: current and previous. */
    fun financeReport(world: OperationsWorld, period: FinancePeriod): FinanceReport =
        world.accounts.report(period, day = dayIndex(world.clock))

    /** The square of the straight-line distance between two stations' points, in world units, or `null`. */
    fun squaredDistance(world: OperationsWorld, origin: Long, destination: Long): Long? {
        val a = world.station(origin) ?: return null
        val b = world.station(destination) ?: return null
        val dx = Math.subtractExact(a.point.x, b.point.x)
        val dy = Math.subtractExact(a.point.y, b.point.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /** How much of the pair's demand its fare keeps, in thousandths, or `null` while fares do not change demand. */
    fun demandFactor(world: OperationsWorld, origin: Long, destination: Long): Long? {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.accounts.fareRules == null || origin == destination) return null
        val squared = squaredDistance(world, origin, destination) ?: return null
        return FareRules.demandFactor(
            fare = world.accounts.effectiveFareRules.fare(squaredDistance = squared),
            baseline = world.accounts.fareBaseline,
        )
    }

    private fun climbPermille(world: OperationsWorld, origin: Long, destination: Long): Long {
        val depth = world.economyDepth ?: return 0L
        val econStations = world.stations.map { EconDepthStation(it.id, it.point.x, it.point.y, it.platformHeights) }
        return EconomyDepthEngine.climbPermille(depth, econStations, origin, destination)
    }

    // endregion

    // region Accrual

    /**
     * [amount] at [fareClass] thousandths (iOS decision 1138), rounded half up,
     * capped to `0..`[MAXIMUM_HOURLY] before scaling; unchanged at
     * [STANDARD_FARE_CLASS].
     */
    fun classed(amount: Long, fareClass: Long): Long {
        if (fareClass == STANDARD_FARE_CLASS) return amount
        val capped = minOf(maxOf(0L, amount), MAXIMUM_HOURLY)
        val whole = Math.multiplyExact(capped / 1_000L, fareClass)
        val rest = Math.addExact(Math.multiplyExact(capped % 1_000L, fareClass), 500L) / 1_000L
        return Math.addExact(whole, rest)
    }

    /**
     * [count] passengers from [origin] to [destination] boarded: charges the
     * fare into the hour's pending bucket in whole dollars, capped at
     * [MAXIMUM_HOURLY]. Returns the updated world and what was added.
     */
    fun chargeFares(
        world: OperationsWorld,
        count: Long,
        origin: Long,
        destination: Long,
        highSpeed: Boolean = false,
        stateTrack: Boolean = false,
        fareClass: Long = STANDARD_FARE_CLASS,
    ): OperationsFareChargeResult {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || count <= 0L) {
            return OperationsFareChargeResult(world, Money.ZERO)
        }
        val fare = tripFare(world, origin, destination, highSpeed = highSpeed, stateTrack = stateTrack)
            ?: return OperationsFareChargeResult(world, Money.ZERO)
        val before = world.accounts.pending.fareRevenue
        val classedAmount = classed(Math.multiplyExact(count, fare.amount), fareClass = fareClass)
        val climbed = classed(classedAmount, fareClass = Math.addExact(1_000L, climbPermille(world, origin, destination)))
        val charged = minOf(world.ruleModifiers.revenue(Money(climbed)), Money(MAXIMUM_HOURLY))
        val fares = Math.addExact(before.amount, wholeDollars(charged.amount).amount)
        val nextRevenue = Money(minOf(fares, MAXIMUM_HOURLY / 100L * 100L))
        val nextTrips = minOf(Math.addExact(world.accounts.pending.fareTrips, count), MAXIMUM_HOURLY)
        val nextPending = world.accounts.pending.copy(fareRevenue = nextRevenue, fareTrips = nextTrips)
        return OperationsFareChargeResult(
            world = world.copy(accounts = world.accounts.copy(pending = nextPending)),
            added = nextRevenue - before,
        )
    }

    /** A line's train left a stop for its next, [distance] world units away, with [passengers] aboard and [seats] rated. */
    fun countDeparture(
        world: OperationsWorld,
        distance: Long,
        passengers: Long,
        seats: Long,
        line: Long? = null,
        operatingPermille: Long = 1_000L,
    ): OperationsWorld {
        if (world.accounts.mode != EconomyMode.MANAGEMENT) return world
        val nextLineAccounts = if (line != null) {
            LineAccountsEngine.countDeparture(world.lineAccounts, managed = true, line = line, distance = distance, passengers = passengers, seats = seats)
        } else {
            world.lineAccounts
        }
        val pending = world.accounts.pending
        val weighted = if (operatingPermille == 1_000L) distance else Math.multiplyExact(distance, operatingPermille) / 1_000L
        val nextPending = pending.copy(
            departures = minOf(Math.addExact(pending.departures, 1L), MAXIMUM_DEPARTURES),
            trainDistance = minOf(Math.addExact(pending.trainDistance, weighted), MAXIMUM_HOURLY),
            passengers = minOf(Math.addExact(pending.passengers, passengers), MAXIMUM_HOURLY),
            seats = minOf(Math.addExact(pending.seats, seats), MAXIMUM_HOURLY),
        )
        return world.copy(accounts = world.accounts.copy(pending = nextPending), lineAccounts = nextLineAccounts)
    }

    /** [cents] rounded half up to whole dollars, in cents. */
    fun wholeDollars(cents: Long): Money =
        Money(Math.multiplyExact(CompanyAccounts.floorDivide(Math.addExact(cents, 50L), 100L), 100L))

    /** [numerator] / [denominator] dollars, rounded half up to whole dollars, in cents. */
    fun roundedDollars(numerator: Long, denominator: Long): Money {
        val doubledNum = Math.addExact(Math.multiplyExact(2L, numerator), denominator)
        val doubledDen = Math.multiplyExact(2L, denominator)
        return Money(Math.multiplyExact(CompanyAccounts.floorDivide(doubledNum, doubledDen), 100L))
    }

    // endregion

    // region Settlement

    /** The network's fixed assets at the moment of a settlement. */
    fun fixedAssets(world: OperationsWorld): OperationsFixedAssets {
        var stations = 0L
        var length = 0L
        var trains = 0L
        var weight = 0L
        val perLine = ArrayList<OperationsLineAssets>(world.lines.size)
        for (line in world.lines) {
            val lineStations = line.stops.toSet().size.toLong()
            stations = Math.addExact(stations, lineStations)
            var lineLength = 0L
            val legs = line.journeyLegDistances
            if (legs != null) {
                val route = if (line.isRing) legs else legs.subList(0, legs.size / 2)
                lineLength = route.fold(0L, Math::addExact)
                if (line.isStateTrack) {
                    lineLength = Math.multiplyExact(lineLength, STATE_TRACK_ACCESS_PERMILLE) / 1_000L
                }
                length = Math.addExact(length, lineLength)
            }
            var lineTrains = 0L
            var lineWeight = 0L
            for (service in line.serviceMaxTrains.indices) {
                lineTrains = Math.addExact(lineTrains, line.serviceMaxTrains[service])
                if (world.rollingStockEconomics && service < line.serviceTrains.size) {
                    for (trainID in line.serviceTrains[service]) {
                        val train = world.train(trainID) ?: continue
                        lineWeight = Math.addExact(lineWeight, train.operatingWeight)
                    }
                }
            }
            trains = Math.addExact(trains, lineTrains)
            if (!world.rollingStockEconomics) lineWeight = Math.multiplyExact(lineTrains, 1_000L)
            weight = Math.addExact(weight, lineWeight)
            perLine.add(
                OperationsLineAssets(
                    id = line.id,
                    stations = lineStations,
                    routeLength = lineLength,
                    trains = lineTrains,
                    trainWeight = lineWeight,
                ),
            )
        }
        return OperationsFixedAssets(
            stations = stations,
            routeLength = length,
            trains = trains,
            trainWeight = weight,
            lines = perLine,
        )
    }

    /**
     * The settlements due at the start of the minute from [now]: the hour that
     * ended if [now] is on the hour, then the day that ended if [now] is
     * midnight.
     */
    fun settleAccounts(
        world: OperationsWorld,
        now: GameTime,
        hooks: OperationsDayHooks = OperationsDayHooks.NONE,
    ): OperationsWorld {
        val opened = world.accounts.openedAt
        if (world.accounts.mode != EconomyMode.MANAGEMENT || now.seconds % GameTime.SECONDS_PER_HOUR != 0L ||
            opened == null || opened >= now
        ) {
            return world
        }
        var current = world.copy(accounts = world.accounts.copy(openedAt = now))
        val assets = fixedAssets(current)
        current = settleHour(current, now, assets)
        if (now.seconds % GameTime.SECONDS_PER_DAY == 0L) {
            current = settleDay(current, endingBefore = now, counted = assets, hooks = hooks)
        }
        return current
    }

    /** Settles the hour that ended at [now] given [assets]. */
    fun settleHour(world: OperationsWorld, now: GameTime, assets: OperationsFixedAssets): OperationsWorld {
        val pending = world.accounts.pending
        val km = UNITS_PER_KILOMETRE
        val operatingNum = Math.addExact(
            Math.multiplyExact(
                Math.addExact(Math.multiplyExact(225L, pending.departures), Math.multiplyExact(54L, assets.stations)),
                km,
            ),
            Math.multiplyExact(126L, pending.trainDistance),
        )
        val operating = world.ruleModifiers.otherCost(roundedDollars(operatingNum, km))
        val maintNum = Math.addExact(
            Math.multiplyExact(
                Math.addExact(Math.multiplyExact(36L, assets.routeLength), Math.multiplyExact(27L, pending.trainDistance)),
                1_000L,
            ),
            Math.multiplyExact(Math.multiplyExact(24L, assets.trainWeight), km),
        )
        val maintenance = wholeDollars(
            world.ruleModifiers.maintenanceCost(roundedDollars(maintNum, Math.multiplyExact(km, 1_000L))).amount,
        )
        var current = world.copy(accounts = world.accounts.copy(pending = HourlyAccrual.EMPTY))
        current = countDepotHour(current, assets)
        val day = dayIndex(GameTime(Math.subtractExact(now.seconds, GameTime.SECONDS_PER_MINUTE)))
        current = current.copy(
            lineAccounts = LineAccountsEngine.settleHour(
                accounts = current.lineAccounts,
                day = day,
                owned = assets.lines.map { it.toLineAccountsAssets() },
                operating = operating,
                maintenance = maintenance,
            ),
        )
        // Decision 2194: trips count on their day even in an hour that neither earned nor cost anything.
        val isEmptyHour = pending.fareRevenue <= Money.ZERO && operating <= Money.ZERO && maintenance <= Money.ZERO
        if (isEmptyHour && pending.fareTrips <= 0L) return current
        val breakdown = listOf(
            LedgerLine(LedgerItem.FARE_REVENUE, pending.fareRevenue),
            LedgerLine(LedgerItem.OPERATING_COST, Money.ZERO - operating),
            LedgerLine(LedgerItem.MAINTENANCE_COST, Money.ZERO - maintenance),
        )
        val amount = pending.fareRevenue - operating - maintenance
        current = write(
            current,
            LedgerEntry(
                kind = LedgerEntry.Kind.HOURLY_NET,
                time = now,
                amount = amount,
                breakdown = breakdown,
                crowding = crowding(current),
            ),
            day = day,
        )
        return current.copy(accounts = current.accounts.addingTrips(pending.fareTrips, day = day))
    }

    /** Settles the day ending before midnight [endingBefore] given [counted] assets and subsystem [hooks]. */
    fun settleDay(
        world: OperationsWorld,
        endingBefore: GameTime,
        counted: OperationsFixedAssets,
        hooks: OperationsDayHooks = OperationsDayHooks.NONE,
    ): OperationsWorld {
        val km = UNITS_PER_KILOMETRE
        val (afterDepot, assets) = restingInDepots(world, counted)
        var current = afterDepot
        val time = GameTime(Math.subtractExact(endingBefore.seconds, GameTime.SECONDS_PER_MINUTE))
        val day = dayIndex(time)
        var routeEnergy = roundedDollars(Math.multiplyExact(660L, assets.routeLength), km)
        var trainEnergy = roundedDollars(Math.multiplyExact(1_080L, assets.trainWeight), 1_000L)
        val spell = current.fuelSpell(day)
        if (spell != null) {
            routeEnergy = roundedDollars(
                Math.multiplyExact(Math.multiplyExact(660L, assets.routeLength), spell.index),
                Math.multiplyExact(km, 1_000L),
            )
            trainEnergy = roundedDollars(
                Math.multiplyExact(Math.multiplyExact(1_080L, assets.trainWeight), spell.index),
                1_000_000L,
            )
        }
        routeEnergy = current.ruleModifiers.otherCost(routeEnergy)
        trainEnergy = current.ruleModifiers.otherCost(trainEnergy)
        val energy = routeEnergy + trainEnergy
        if (energy > Money.ZERO) {
            current = write(
                current,
                LedgerEntry(
                    kind = LedgerEntry.Kind.DAILY_ENERGY,
                    time = time,
                    amount = Money.ZERO - energy,
                    breakdown = listOf(
                        LedgerLine(LedgerItem.ROUTE_ENERGY, Money.ZERO - routeEnergy),
                        LedgerLine(LedgerItem.TRAIN_ENERGY, Money.ZERO - trainEnergy),
                    ),
                ),
                day = day,
            )
        }
        val interest = dailyLoanInterest(current.accounts.loan)
        if (interest > Money.ZERO) {
            current = write(
                current,
                LedgerEntry(
                    kind = LedgerEntry.Kind.DAILY_INTEREST,
                    time = time,
                    amount = Money.ZERO - interest,
                    breakdown = listOf(LedgerLine(LedgerItem.LOAN_INTEREST, Money.ZERO - interest)),
                ),
                day = day,
            )
        }
        current = hooks.settleTermLoans(current, day, time)
        val trainStaff = current.ruleModifiers.otherCost(roundedDollars(Math.multiplyExact(1_440L, assets.trainWeight), 1_000L))
        current = current.copy(
            lineAccounts = LineAccountsEngine.settleDay(
                accounts = current.lineAccounts,
                day = day,
                owned = assets.lines.map { it.toLineAccountsAssets() },
                routeEnergy = routeEnergy,
                trainEnergy = trainEnergy,
                trainStaff = trainStaff,
                rules = current.ruleModifiers,
            ),
        )
        current = hooks.dropTrips(current, day)
        val stationStaff = current.ruleModifiers.otherCost(Money(Math.multiplyExact(Math.multiplyExact(1_860L, assets.stations), 100L)))
        val staff = stationStaff + trainStaff
        if (staff > Money.ZERO) {
            current = write(
                current,
                LedgerEntry(
                    kind = LedgerEntry.Kind.DAILY_STAFF,
                    time = time,
                    amount = Money.ZERO - staff,
                    breakdown = listOf(
                        LedgerLine(LedgerItem.STATION_STAFF, Money.ZERO - stationStaff),
                        LedgerLine(LedgerItem.TRAIN_STAFF, Money.ZERO - trainStaff),
                    ),
                ),
                day = day,
            )
        }
        // Decision 2194: in whole dollars whatever the maintenance modifier.
        val depotFee = wholeDollars(
            current.ruleModifiers.maintenanceCost(
                Money(Math.multiplyExact(DEPOT_SIDING_DAILY_FEE.amount, current.depotSidingCount())),
            ).amount,
        )
        if (depotFee > Money.ZERO) {
            current = write(
                current,
                LedgerEntry(
                    kind = LedgerEntry.Kind.DAILY_DEPOT,
                    time = time,
                    amount = Money.ZERO - depotFee,
                    breakdown = listOf(LedgerLine(LedgerItem.DEPOT_UPKEEP, Money.ZERO - depotFee)),
                ),
                day = day,
            )
        }
        current = hooks.settleStationUpkeep(current, day, time)
        current = hooks.settleLineFees(current, day, time)
        current = hooks.settleProperty(current, day, time)
        current = hooks.settleTourism(current, day, time)
        current = hooks.settleDayPasses(current, day, time)
        current = hooks.settleBuses(current, day, time)
        current = hooks.settleCableways(current, day, time)
        current = hooks.settleFerries(current, day, time)
        current = hooks.settleStationCommerce(current, day, time)
        current = hooks.settleUnderground(current, day, time)
        current = hooks.judgeCityRequests(current, day, time)
        current = hooks.settleEconomyDepth(current, day, time)
        current = hooks.depreciateAssets(current, day)
        if (!current.annualTaxes) {
            val tax = current.ruleModifiers.otherCost(
                dailyTax(current.accounts.report(FinancePeriod.DAY, day = day).current.profitBeforeTax),
            )
            if (tax > Money.ZERO) {
                current = write(
                    current,
                    LedgerEntry(
                        kind = LedgerEntry.Kind.DAILY_TAX,
                        time = time,
                        amount = Money.ZERO - tax,
                        breakdown = listOf(LedgerLine(LedgerItem.INCOME_TAX, Money.ZERO - tax)),
                    ),
                    day = day,
                )
            }
        }
        current = hooks.payTaxesDue(current, day, time)
        current = hooks.closeYear(current, day)
        current = hooks.judgeScenario(current, day)
        current = hooks.judgeCareerGoal(current, day)
        current = hooks.recordBestDay(current, day)
        return current
    }

    /** Records each line's parked train weight for the hour that ended (iOS decision 209). */
    fun countDepotHour(world: OperationsWorld, assets: OperationsFixedAssets): OperationsWorld {
        val depotHours = world.accounts.depotHours.toMutableList()
        for ((line, counted) in world.lines.zip(assets.lines)) {
            if (!line.hasDepots) continue
            var parked = 0
            var resting = 0L
            for (trainID in line.assignedTrains) {
                val train = world.train(trainID) ?: continue
                if (line.id !in train.inDepotOfLines) continue
                parked += 1
                resting = Math.addExact(resting, train.operatingWeight)
            }
            if (parked <= 0) continue
            if (!world.rollingStockEconomics) {
                val out = (line.assignedTrains.size - parked).toLong()
                resting = Math.multiplyExact(maxOf(0L, counted.trains - out), 1_000L)
            }
            resting = minOf(resting, minOf(counted.trainWeight, MAXIMUM_HOURLY))
            if (resting <= 0L) continue
            val index = depotHours.indexOfFirst { it.line == line.id }
            if (index >= 0) {
                val updated = minOf(Math.addExact(depotHours[index].weightHours, resting), MAXIMUM_HOURLY)
                depotHours[index] = depotHours[index].copy(weightHours = updated)
            } else {
                depotHours.add(DepotHours(line = line.id, weightHours = resting))
                depotHours.sortBy { it.line }
            }
        }
        return world.copy(accounts = world.accounts.copy(depotHours = depotHours))
    }

    /** Reduces each line's train weight by its day's depot hours (`resting / 24`) and clears `depotHours` (iOS decision 209). */
    fun restingInDepots(
        world: OperationsWorld,
        assets: OperationsFixedAssets,
    ): Pair<OperationsWorld, OperationsFixedAssets> {
        val hours = world.accounts.depotHours
        if (hours.isEmpty()) return world to assets
        val cleared = world.copy(accounts = world.accounts.copy(depotHours = emptyList()))
        val adjustedLines = assets.lines.map { line ->
            val resting = hours.firstOrNull { it.line == line.id }?.weightHours ?: return@map line
            val weight = maxOf(0L, line.trainWeight - resting / 24L)
            line.copy(trainWeight = weight)
        }
        val adjusted = OperationsFixedAssets(
            stations = assets.stations,
            routeLength = assets.routeLength,
            trains = assets.trains,
            trainWeight = adjustedLines.fold(0L) { sum, item -> Math.addExact(sum, item.trainWeight) },
            lines = adjustedLines,
        )
        return cleared to adjusted
    }

    /** A day's interest on [loan]: `loan × 5 % / 360`, rounded half up to whole dollars (iOS decision 67). */
    fun dailyLoanInterest(loan: Money): Money = roundedDollars(
        numerator = Math.multiplyExact(loan.amount, CompanyAccounts.INTEREST_BASIS_POINTS),
        denominator = 100L * 10_000L * CompanyAccounts.INTEREST_YEAR_DAYS,
    )

    /** The tax on a day's profit before tax (iOS decision 131): 50 % of the excess above NT$300,000, rounded half up to whole dollars. */
    fun dailyTax(profit: Money): Money {
        if (profit <= CompanyAccounts.TAX_FREE_PROFIT) return Money.ZERO
        return roundedDollars(
            numerator = Math.multiplyExact((profit - CompanyAccounts.TAX_FREE_PROFIT).amount, CompanyAccounts.TAX_PERCENT),
            denominator = 100L * 100L,
        )
    }

    /** Writes [entry] to the accounts and settles the balance by its amount, which may take it below zero. */
    fun write(world: OperationsWorld, entry: LedgerEntry, day: Long): OperationsWorld = world.copy(
        economy = world.economy.settled(entry.amount),
        accounts = world.accounts.recording(entry, day = day),
    )

    /** The day index of [time]: `floor(seconds / 86400)`. */
    fun dayIndex(time: GameTime): Long = CompanyAccounts.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /** The network's crowding now (iOS `GameWorld.crowding()`). */
    fun crowding(world: OperationsWorld): CrowdingMetrics {
        var full = 0L
        var load = 0L
        for (entry in world.riders) {
            val train = world.train(entry.train) ?: continue
            val count = entry.count
            if (count >= train.ratedCapacity) full = Math.addExact(full, 1L)
            val trainLoad = Math.addExact(Math.multiplyExact(2_000L, count), train.ratedCapacity) /
                Math.multiplyExact(2L, train.ratedCapacity)
            load = maxOf(load, trainLoad)
        }
        return CrowdingMetrics(
            crowdedStations = world.waitingCounts.count { it > CrowdingMetrics.CROWDED_WAITING }.toLong(),
            fullTrains = full,
            maxWaiting = world.waitingCounts.maxOrNull() ?: 0L,
            maxLoad = load,
        )
    }

    // endregion

    // region Validation

    /**
     * Why [world]'s accounts break a G1c rule, or `null` (iOS
     * `GameWorld.accountsProblem()`). Checks run in Swift's exact order;
     * [termLoansProblem] and [assetsProblem] default to validating term loans
     * via [TermLoansEngine.problem] and passing through an optional assets
     * check.
     */
    fun accountsProblem(
        world: OperationsWorld,
        termLoansProblem: (OperationsWorld) -> String? = ::defaultTermLoansProblem,
        assetsProblem: (OperationsWorld) -> String? = { null },
    ): String? {
        val accounts = world.accounts
        val pending = accounts.pending
        val pendingCounts = longArrayOf(
            pending.fareTrips,
            pending.trainDistance,
            pending.passengers,
            pending.seats,
            pending.fareRevenue.amount,
        )
        if (!pendingCounts.all { it in 0L..MAXIMUM_HOURLY } || pending.departures !in 0L..MAXIMUM_DEPARTURES) {
            return "The hour's accrued counts are out of range."
        }
        if (world.economy.balance.amount !in -MAXIMUM_BALANCE..MAXIMUM_BALANCE) {
            return "The balance is out of range."
        }
        if (pending.fareRevenue.amount % 100L != 0L) {
            return "The hour's fares must be whole dollars."
        }
        if (accounts.fareBaseline !in Money(1L)..FareRules.MAXIMUM_FARE) {
            return "The fare baseline is out of range."
        }
        val dayPass = accounts.dayPass
        if (dayPass != null && (dayPass !in Money(100L)..FareRules.MAXIMUM_FARE || dayPass.amount % 100L != 0L)) {
            return "The day pass's price is out of range."
        }
        if (accounts.loan !in Money.ZERO..CompanyAccounts.MAXIMUM_LOAN ||
            accounts.loan.amount % CompanyAccounts.LOAN_STEP.amount != 0L
        ) {
            return "The loan must be whole loan steps, up to the most the bank lends."
        }
        termLoansProblem(world)?.let { return it }
        if (listOf(accounts.incomeTaxPayable, accounts.houseTaxPayable, accounts.landTaxPayable)
                .any { it.amount !in 0L..MAXIMUM_ACCRUED }
        ) {
            return "The taxes owed are out of range."
        }
        if (!accounts.entries.all { it.time <= world.clock }) {
            return "Ledger rows cannot be dated after now."
        }
        val opened = accounts.openedAt
        if (opened != null) {
            if (opened > world.clock) return "The accounts cannot open after now."
        } else if (accounts.mode == EconomyMode.MANAGEMENT) {
            return "Managed accounts must say when they opened."
        }
        if (accounts.entries.size > CompanyAccounts.KEPT_ENTRIES || accounts.days.size > CompanyAccounts.KEPT_DAYS) {
            return "The accounts keep more rows or days than they may."
        }
        if (!accounts.days.zipWithNext().all { (a, b) -> a.day < b.day }) {
            return "Day accounts must be listed once each, by ascending day."
        }
        val today = dayIndex(world.clock)
        if (accounts.days.lastOrNull()?.let { it.day > today } == true) {
            return "Day accounts cannot be for a day after today."
        }
        val entryAmounts = accounts.entries.flatMap { entry -> listOf(entry.amount) + entry.breakdown.map { it.amount } }
        val dayAmounts = accounts.days.flatMap { day ->
            listOf(
                day.fareRevenue, day.operatingCost, day.maintenanceCost, day.energyCost, day.staffCost,
                day.interestCost, day.propertyRevenue, day.propertyCost, day.taxCost, day.freightRevenue,
                day.exportRevenue, day.storageRent,
            )
        }
        if ((entryAmounts + dayAmounts).any { it.amount !in -MAXIMUM_ACCRUED..MAXIMUM_ACCRUED }) {
            return "Ledger amounts are out of range."
        }
        if (accounts.days.any { it.fareTrips !in 0L..MAXIMUM_ACCRUED }) {
            return "A day's trips are out of range."
        }
        if (dayAmounts.any { it < Money.ZERO }) {
            return "Day accounts cannot be negative."
        }
        if (accounts.days.any { it.exportRevenue > it.freightRevenue || it.storageRent > it.maintenanceCost }) {
            return "A day's sales outside are part of its freight, and its storage rent of its upkeep."
        }
        if (!accounts.entries.all(::isWellFormed)) {
            return "A ledger row must have its kind's items, fares in and costs out, adding up to its amount."
        }
        return assetsProblem(world)
    }

    private fun defaultTermLoansProblem(world: OperationsWorld): String? {
        val book = TermLoanBook(
            managed = world.accounts.mode == EconomyMode.MANAGEMENT,
            unlimitedFunds = world.economy.unlimitedFunds,
            clockSeconds = world.clock.seconds,
            balance = world.economy.balance.amount,
            equity = 0L,
            loans = world.accounts.termLoans,
            nextTermLoanId = world.accounts.nextTermLoanID,
        )
        return TermLoansEngine.problem(book)
    }

    /**
     * Whether [entry] is shaped as settlements write it: its kind's items in
     * order, revenue items `>= 0` and cost items `<= 0`, adding up to its
     * amount, with crowding (none negative, capped at [MAXIMUM_ACCRUED]) only
     * on an `hourlyNet` row.
     */
    fun isWellFormed(entry: LedgerEntry): Boolean {
        val items: List<LedgerItem> = when (entry.kind) {
            LedgerEntry.Kind.HOURLY_NET -> listOf(LedgerItem.FARE_REVENUE, LedgerItem.OPERATING_COST, LedgerItem.MAINTENANCE_COST)
            LedgerEntry.Kind.DAILY_ENERGY -> listOf(LedgerItem.ROUTE_ENERGY, LedgerItem.TRAIN_ENERGY)
            LedgerEntry.Kind.DAILY_STAFF -> listOf(LedgerItem.STATION_STAFF, LedgerItem.TRAIN_STAFF)
            LedgerEntry.Kind.DAILY_INTEREST -> listOf(LedgerItem.LOAN_INTEREST)
            LedgerEntry.Kind.DAILY_PROPERTY -> listOf(LedgerItem.PROPERTY_RENT, LedgerItem.PROPERTY_UPKEEP, LedgerItem.PROPERTY_TAX)
            LedgerEntry.Kind.BUILDING_DEMOLITION -> listOf(LedgerItem.PROPERTY_DEMOLITION)
            LedgerEntry.Kind.DAILY_TAX -> listOf(LedgerItem.INCOME_TAX)
            LedgerEntry.Kind.HOURLY_FREIGHT -> listOf(LedgerItem.FREIGHT_REVENUE)
            LedgerEntry.Kind.DAILY_SUBSIDIARY -> listOf(LedgerItem.SUBSIDIARY_SALES, LedgerItem.SUBSIDIARY_COST)
            LedgerEntry.Kind.DAILY_TOURISM -> listOf(LedgerItem.TOURISM_REVENUE, LedgerItem.TOURISM_UPKEEP)
            LedgerEntry.Kind.MONTHLY_SUBSIDY -> listOf(LedgerItem.SUBSIDY)
            LedgerEntry.Kind.DAILY_DEPOT -> listOf(LedgerItem.DEPOT_UPKEEP)
            LedgerEntry.Kind.DAILY_STATION_COMMERCE -> listOf(LedgerItem.STATION_COMMERCE_REVENUE, LedgerItem.STATION_COMMERCE_UPKEEP)
            LedgerEntry.Kind.DAILY_DAY_PASS -> listOf(LedgerItem.DAY_PASS_SALES, LedgerItem.DAY_PASS_FARES)
            LedgerEntry.Kind.DAILY_BUSES -> listOf(LedgerItem.BUS_FARES, LedgerItem.BUS_RUNNING)
            LedgerEntry.Kind.DAILY_BUS_SUBSIDY -> listOf(LedgerItem.SUBSIDY)
            LedgerEntry.Kind.DAILY_CABLEWAYS -> listOf(LedgerItem.CABLEWAY_FARES, LedgerItem.CABLEWAY_RUNNING)
            LedgerEntry.Kind.DAILY_FERRIES -> listOf(LedgerItem.FERRY_FARES, LedgerItem.FERRY_RUNNING)
            LedgerEntry.Kind.DAILY_AIR_ROUTES -> listOf(LedgerItem.AIR_FARES, LedgerItem.AIR_RUNNING, LedgerItem.LANDING_FEES)
            LedgerEntry.Kind.DRIVEN_RUN -> listOf(LedgerItem.DRIVING_BONUS)
            LedgerEntry.Kind.ANNUAL_INCOME_TAX -> listOf(LedgerItem.INCOME_TAX)
            LedgerEntry.Kind.ANNUAL_HOUSE_TAX -> listOf(LedgerItem.HOUSE_TAX)
            LedgerEntry.Kind.ANNUAL_LAND_TAX -> listOf(LedgerItem.PROPERTY_TAX)
            LedgerEntry.Kind.DAILY_STATION_UPKEEP -> listOf(LedgerItem.STATION_UPKEEP)
            LedgerEntry.Kind.DAILY_LINE_FEE -> listOf(LedgerItem.LINE_FEE)
            LedgerEntry.Kind.HOURLY_EXPORT -> listOf(LedgerItem.EXPORT_REVENUE)
            LedgerEntry.Kind.DAILY_STORAGE -> listOf(LedgerItem.STORAGE_RENT)
            LedgerEntry.Kind.DAILY_UNDERGROUND ->
                listOf(LedgerItem.UNDERGROUND_MALL_REVENUE, LedgerItem.UNDERGROUND_MALL_UPKEEP, LedgerItem.VERTICAL_LINK_UPKEEP)
        }
        if (entry.breakdown.map { it.item } != items) return false
        var sum = 0L
        for (line in entry.breakdown) {
            val ok = if (isRevenueItem(line.item)) line.amount >= Money.ZERO else line.amount <= Money.ZERO
            if (!ok) return false
            sum = Math.addExact(sum, line.amount.amount)
        }
        if (sum != entry.amount.amount) return false
        val crowding = entry.crowding ?: return entry.kind != LedgerEntry.Kind.HOURLY_NET
        return entry.kind == LedgerEntry.Kind.HOURLY_NET &&
            crowding.crowdedStations in 0L..MAXIMUM_ACCRUED &&
            crowding.fullTrains in 0L..MAXIMUM_ACCRUED &&
            crowding.maxWaiting in 0L..MAXIMUM_ACCRUED &&
            crowding.maxLoad in 0L..MAXIMUM_ACCRUED
    }

    private fun isRevenueItem(item: LedgerItem): Boolean = when (item) {
        LedgerItem.FARE_REVENUE,
        LedgerItem.PROPERTY_RENT,
        LedgerItem.FREIGHT_REVENUE,
        LedgerItem.EXPORT_REVENUE,
        LedgerItem.SUBSIDIARY_SALES,
        LedgerItem.TOURISM_REVENUE,
        LedgerItem.STATION_COMMERCE_REVENUE,
        LedgerItem.UNDERGROUND_MALL_REVENUE,
        LedgerItem.SUBSIDY,
        LedgerItem.DAY_PASS_SALES,
        LedgerItem.BUS_FARES,
        LedgerItem.CABLEWAY_FARES,
        LedgerItem.FERRY_FARES,
        LedgerItem.AIR_FARES,
        LedgerItem.DRIVING_BONUS -> true
        else -> false
    }

    // endregion
}
