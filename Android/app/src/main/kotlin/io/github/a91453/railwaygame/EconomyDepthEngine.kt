package io.github.a91453.railwaygame

/*
 * Decision 2143 (iOS decision 1802): the deeper economy's switch, its climb
 * and punctuality bonuses, its midnight and what it keeps. A 1:1 port of
 * GameCore's `Economy/EconomyDepth.swift`; the government contracts it holds
 * are decision 2137's `GovernmentContractsEngine.kt`.
 *
 * Off in a new world and in saves from before it: a world without it charges
 * and pays exactly what it did. Nothing here takes money away: a descent and
 * a late train earn at least what they earned without it.
 *
 * Pure values and whole numbers, in thousandths where a share is meant: a
 * state and a snapshot of the world go in and a new state comes out. GameCore
 * stays the one authority, and nothing in the app reads this yet. Where
 * Swift's arithmetic traps, this throws [ArithmeticException]. Stations and
 * lines are their IDs' raw values, distances and heights world units. Change
 * iOS first: the tests read the Swift source.
 */

/** A step of the punctuality bonus: from [punctuality] thousandths on time, [share] thousandths of the day's fares. */
internal data class EconDepthPunctualityStep(val punctuality: Long, val share: Long)

/** The rules of the climb and punctuality bonuses. */
internal object EconomyDepthRules {
    /** How many metres of level track a metre of climb counts as. */
    const val CLIMB_FACTOR = 10L

    /** The most a climb adds, in thousandths. */
    const val MAXIMUM_CLIMB_PERMILLE = 500L

    /** The trips a line must finish in a day for a punctuality bonus. */
    const val PUNCTUALITY_TRIPS = 20L

    /** The punctuality, in thousandths, from which each share of the day's fares is paid, the best first. */
    val PUNCTUALITY_BONUSES: List<EconDepthPunctualityStep> = listOf(
        EconDepthPunctualityStep(990L, 50L),
        EconDepthPunctualityStep(950L, 30L),
    )

    /** The most a line's punctuality bonus comes to in a day, before the region's multiplier: NT$100,000. */
    val MAXIMUM_PUNCTUALITY_BONUS = Money(10_000_000L)

    /** How much more the region's prices let a world pay. */
    val REGION_MULTIPLIERS: LongRange = 1L..4L

    /**
     * What climbing [climb] over a straight line of [distance] adds, in
     * thousandths, rounded down: nothing for a descent or for no distance, at
     * most [MAXIMUM_CLIMB_PERMILLE].
     */
    fun climbPermille(climb: Long, distance: Long): Long {
        if (climb <= 0L || distance <= 0L) return 0L
        // Beyond the cap the quotient is not needed, so nothing overflows.
        if (climb >= distance) return MAXIMUM_CLIMB_PERMILLE
        return minOf(MAXIMUM_CLIMB_PERMILLE, Math.multiplyExact(Math.multiplyExact(CLIMB_FACTOR, climb), 1_000L) / distance)
    }

    /** [distance] with what the climb adds to it, rounded down. */
    fun billedDistance(distance: Long, climbPermille: Long): Long =
        Math.addExact(distance, Math.multiplyExact(distance, climbPermille) / 1_000L)

    /** The bonus of a line that took [fares] in a day of [trips] trips, [late] of them late, in whole dollars, half up. */
    fun punctualityBonus(fares: Money, trips: Long, late: Long, regionMultiplier: Long): Money {
        if (trips < PUNCTUALITY_TRIPS || fares <= Money.ZERO) return Money.ZERO
        val punctuality = Math.multiplyExact(Math.subtractExact(trips, late), 1_000L) / trips
        val share = PUNCTUALITY_BONUSES.firstOrNull { punctuality >= it.punctuality }?.share ?: return Money.ZERO
        return minOf(
            GovernmentContracts.roundedDollars(Math.multiplyExact(fares.amount, share), 100L * 1_000L),
            Money(Math.multiplyExact(MAXIMUM_PUNCTUALITY_BONUS.amount, regionMultiplier)),
        )
    }
}

/** What a world with the deeper economy keeps. */
internal data class EconomyDepth(
    /** What the contracts are drawn from. */
    val seed: UInt,
    /** What the region's prices multiply the bonuses' and contracts' limits by, set when the world is made. */
    val regionMultiplier: Long,
    /** The day it was turned on. */
    val startedDay: Long,
    /** This month's contract on offer, if any. */
    val offer: GovernmentContract? = null,
    /** The contracts in hand, at most [GovernmentContracts.CAPACITY], by ID. */
    val active: List<GovernmentContract> = emptyList(),
    /** The last [GovernmentContracts.KEPT_RESULTS] results, oldest first. */
    val results: List<GovernmentContractResult> = emptyList(),
    /** What the contracts have earned and is not yet paid: paid on the first of the month. */
    val owed: Money = Money.ZERO,
    /** What the contracts have paid so far, in all. */
    val paid: Money = Money.ZERO,
    /** What punctuality has paid so far, in all. */
    val punctualityPaid: Money = Money.ZERO,
    /** The passenger trains that left each station in walking reach of an airport today, by station. */
    val airportDepartures: Map<Long, Long> = emptyMap(),
    /** The airports a station in walking reach has served as well as a link must on some day. */
    val servedAirports: Set<Long> = emptySet(),
    /** The airports a link was ever offered for: each once a game. */
    val offeredAirports: Set<Long> = emptySet(),
    /** The next contract ID to hand out. */
    val nextID: Long = 1L,
) : MultiRegionEncodable {
    /** Its contracts' part, as decision 2137's engine takes it. */
    val contracts: GovernmentContractsState
        get() = GovernmentContractsState(
            seed, regionMultiplier, startedDay, offer, active, results, owed, paid, airportDepartures, servedAirports, offeredAirports, nextID,
        )

    /** With its contracts' part as [state] leaves it; punctuality's part is its own. */
    fun withContracts(state: GovernmentContractsState): EconomyDepth = copy(
        offer = state.offer,
        active = state.active,
        results = state.results,
        owed = state.owed,
        paid = state.paid,
        airportDepartures = state.airportDepartures,
        servedAirports = state.servedAirports,
        offeredAirports = state.offeredAirports,
        nextID = state.nextID,
    )

    /** As iOS's `encode(to:)`: every key but the seed, the multiplier, the first day and the next ID left out while it holds nothing. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "seed" to MultiRegionJson.number(seed.toLong()),
        "regionMultiplier" to MultiRegionJson.number(regionMultiplier),
        "startedDay" to MultiRegionJson.number(startedDay),
        "offer" to offer?.toJson(),
        "active" to active.takeIf { it.isNotEmpty() }?.let(MultiRegionJson::array),
        "results" to results.takeIf { it.isNotEmpty() }?.let(MultiRegionJson::array),
        "owed" to owed.takeIf { it != Money.ZERO }?.toJson(),
        "paid" to paid.takeIf { it != Money.ZERO }?.toJson(),
        "punctualityPaid" to punctualityPaid.takeIf { it != Money.ZERO }?.toJson(),
        // `[[station, trains], …]`, by ascending station.
        "airportDepartures" to airportDepartures.takeIf { it.isNotEmpty() }?.let { departures ->
            JsonValue.Array(departures.keys.sorted().map { MultiRegionJson.numbers(listOf(it, departures.getValue(it))) })
        },
        "servedAirports" to servedAirports.takeIf { it.isNotEmpty() }?.let { MultiRegionJson.numbers(it.sorted()) },
        "offeredAirports" to offeredAirports.takeIf { it.isNotEmpty() }?.let { MultiRegionJson.numbers(it.sorted()) },
        "nextID" to MultiRegionJson.number(nextID),
    )

    companion object {
        /** As iOS's `init(from:)`: throws [MultiRegionDecodingException] for what is missing, of another type or out of range. */
        fun fromJson(json: JsonValue): EconomyDepth = MultiRegionJsonObject(json).let {
            val seed = it.long("seed")
            if (seed !in 0L..UInt.MAX_VALUE.toLong()) throw MultiRegionDecodingException("\"seed\" is out of range.")
            val departures = LinkedHashMap<Long, Long>()
            for (pair in it.optional("airportDepartures")?.let { value -> MultiRegionJson.list(value) { item -> MultiRegionJson.list(item, MultiRegionJson::asLong) } }.orEmpty()) {
                if (pair.size != 2 || pair[0] in departures) {
                    throw MultiRegionDecodingException("Each count is a station and its trains, once each.")
                }
                departures[pair[0]] = pair[1]
            }
            fun money(key: String): Money = it.optional(key)?.let(Money::fromJson) ?: Money.ZERO
            fun numbers(key: String): Set<Long> = it.optional(key)?.let { value -> MultiRegionJson.list(value, MultiRegionJson::asLong) }.orEmpty().toSet()
            EconomyDepth(
                seed = seed.toUInt(),
                regionMultiplier = it.long("regionMultiplier"),
                startedDay = it.long("startedDay"),
                offer = it.optional("offer")?.let(GovernmentContract::fromJson),
                active = it.optional("active")?.let { value -> MultiRegionJson.list(value, GovernmentContract::fromJson) }.orEmpty(),
                results = it.optional("results")?.let { value -> MultiRegionJson.list(value, GovernmentContractResult::fromJson) }.orEmpty(),
                owed = money("owed"),
                paid = money("paid"),
                punctualityPaid = money("punctualityPaid"),
                airportDepartures = departures,
                servedAirports = numbers("servedAirports"),
                offeredAirports = numbers("offeredAirports"),
                nextID = it.long("nextID"),
            )
        }
    }
}

/**
 * What GameCore keeps behind one pointer on its world (iOS `WorldExtrasBox`):
 * the deeper economy and the world's rule modifiers, or nothing at all while
 * both are as in a new world, so two worlds alike compare alike.
 */
internal class EconDepthWorldExtras private constructor(
    val economyDepth: EconomyDepth?,
    val ruleModifiers: WorldRuleModifiers,
) {
    override fun equals(other: Any?): Boolean =
        this === other || (other is EconDepthWorldExtras && economyDepth == other.economyDepth && ruleModifiers == other.ruleModifiers)

    override fun hashCode(): Int = 31 * economyDepth.hashCode() + ruleModifiers.hashCode()

    companion object {
        /** The extras, or `null` while there is no deeper economy and the rules are standard. */
        fun make(economyDepth: EconomyDepth?, ruleModifiers: WorldRuleModifiers): EconDepthWorldExtras? =
            if (economyDepth != null || ruleModifiers != WorldRuleModifiers.STANDARD) EconDepthWorldExtras(economyDepth, ruleModifiers) else null
    }
}

/** A station as the climb sees it: where it stands, and the rail height at the middle of each of its platforms (`null` where the track has none). */
internal data class EconDepthStation(
    val id: Long,
    val x: Long,
    val y: Long,
    val platformHeights: List<Long?> = emptyList(),
)

/** A line as punctuality sees it. */
internal data class EconDepthLine(val id: Long, val isFreight: Boolean = false)

/** What turning the deeper economy on or off came to: the new state, and whether express cargo goes back to goods. */
internal data class EconDepthSwitch(val state: EconomyDepth?, val dropsExpress: Boolean)

/**
 * What a midnight left: the new state, and the `monthlySubsidy` rows to
 * write, in order, each at the midnight's time on the day that ended
 * (punctuality first, then the contracts' month).
 */
internal data class EconDepthSettlement(val state: EconomyDepth?, val subsidies: List<Money>)

/** The switch, the climb, punctuality, the midnight and the check. Every function leaves what it is given as it was. */
internal object EconomyDepthEngine {
    // region The switch

    /**
     * Turns the deeper economy on or off at [now]. Free. Turned on, its
     * contracts are drawn from [seed] and its limits multiplied by
     * [regionMultiplier], brought into [EconomyDepthRules.REGION_MULTIPLIERS];
     * a world that has it on keeps what it has. Turned off, its contracts and
     * what they were owed are forgotten, and the caller turns express cargo
     * back into goods ([EconDepthSwitch.dropsExpress]).
     */
    fun setEnabled(current: EconomyDepth?, enabled: Boolean, now: GameTime, seed: UInt = 0u, regionMultiplier: Long = 1L): EconDepthSwitch {
        if (enabled == (current != null)) return EconDepthSwitch(current, dropsExpress = false)
        if (!enabled) return EconDepthSwitch(null, dropsExpress = true)
        val range = EconomyDepthRules.REGION_MULTIPLIERS
        val today = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
        return EconDepthSwitch(
            EconomyDepth(seed, minOf(maxOf(regionMultiplier, range.first), range.last), today),
            dropsExpress = false,
        )
    }

    // endregion

    // region Climbing

    /** The height of the rails at [station]: the lowest of its platforms' middles; `null` for a station with none on the track. */
    fun platformRailHeight(station: EconDepthStation?): Long? = station?.platformHeights?.filterNotNull()?.minOrNull()

    /** The square of the straight-line distance between two stations, or `null` if either is missing. */
    fun squaredDistance(stations: List<EconDepthStation>, origin: Long, destination: Long): Long? {
        val a = stations.firstOrNull { it.id == origin } ?: return null
        val b = stations.firstOrNull { it.id == destination } ?: return null
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /**
     * What the climb from station [origin] to station [destination] adds to a
     * fare and to the distance cargo pays for, in thousandths: 0 while the
     * deeper economy is off, downhill, and where a station has no platform.
     */
    fun climbPermille(depth: EconomyDepth?, stations: List<EconDepthStation>, origin: Long, destination: Long): Long {
        if (depth == null || origin == destination) return 0L
        val low = platformRailHeight(stations.firstOrNull { it.id == origin }) ?: return 0L
        val high = platformRailHeight(stations.firstOrNull { it.id == destination }) ?: return 0L
        if (high <= low) return 0L
        val squared = squaredDistance(stations, origin, destination) ?: return 0L
        require(squared >= 0L) { "squareRoot needs a non-negative value" }
        return EconomyDepthRules.climbPermille(Math.subtractExact(high, low), Map3DStationWalkEngine.isqrt(squared))
    }

    // endregion

    // region Punctuality

    /**
     * What [line]'s punctuality on [day] is worth: nothing while the deeper
     * economy or the line accounts are off, for a missing or freight line,
     * and without realistic operation, which alone counts trips.
     */
    fun punctualityBonus(depth: EconomyDepth?, line: EconDepthLine?, lineAccounts: LineAccounts?, day: Long): Money {
        if (depth == null || line == null || line.isFreight) return Money.ZERO
        val tally = LineAccountsEngine.lineDays(lineAccounts, line.id).firstOrNull { it.day == day }?.tally ?: return Money.ZERO
        return EconomyDepthRules.punctualityBonus(tally.fareRevenue, tally.trips, tally.lateTrips, depth.regionMultiplier)
    }

    // endregion

    // region The midnight

    /**
     * The deeper economy's midnight, the end of [day] (iOS
     * `settleEconomyDepth`): the lines' punctuality of the day is paid, the
     * contracts in hand are judged, and as the next day begins a month what
     * they earned is paid and the month's contract drawn. Managed midnights
     * only; [lines] in GameCore's order.
     */
    fun settle(
        depth: EconomyDepth?,
        lines: List<EconDepthLine>,
        lineAccounts: LineAccounts?,
        contractsWorld: GovernmentContractsWorld,
        day: Long,
    ): EconDepthSettlement {
        if (depth == null) return EconDepthSettlement(null, emptyList())
        val subsidies = mutableListOf<Money>()
        val bonus = lines.fold(Money.ZERO) { total, line -> total + punctualityBonus(depth, line, lineAccounts, day) }
        var state = depth
        if (bonus > Money.ZERO) {
            state = state.copy(punctualityPaid = accrued(state.punctualityPaid, bonus))
            subsidies += bonus
        }
        val settled = GovernmentContractsEngine.settleMidnight(state.contracts, contractsWorld, day)
        state = state.withContracts(settled.state)
        if (settled.payment > Money.ZERO) subsidies += settled.payment
        return EconDepthSettlement(state, subsidies)
    }

    /** [total] and [amount] together, stopping at the most a save holds (`GameWorld.accrued`). */
    fun accrued(total: Money, amount: Money): Money = GovernmentContracts.accrued(total, amount)

    // endregion

    // region Validation

    /**
     * Why what the deeper economy keeps breaks a rule at [now], or `null`
     * (iOS `economyDepthProblem`). [stations] are the world's station IDs;
     * [hasExpress] whether express cargo is in the yards or on board, and
     * [expressLoadedHours] the hour each freight group was loaded, if it was.
     * For tests and debugging: never shown to players.
     */
    fun problem(
        depth: EconomyDepth?,
        now: GameTime,
        stations: Set<Long>,
        hasExpress: Boolean = false,
        expressLoadedHours: List<Long?> = emptyList(),
    ): String? {
        if (depth == null) return if (hasExpress) "Express cargo needs a world with the deeper economy." else null
        val today = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
        if (depth.regionMultiplier !in EconomyDepthRules.REGION_MULTIPLIERS || depth.startedDay > today) {
            return "The deeper economy's region multiplier is 1 to 4, and it began by today."
        }
        val hour = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_HOUR)
        if (!expressLoadedHours.all { (it ?: hour) <= hour }) return "Express cargo was loaded by now."
        for (money in listOf(depth.owed, depth.paid, depth.punctualityPaid)) {
            if (money < Money.ZERO || money.amount % 100L != 0L || money.amount > GovernmentContracts.MAXIMUM_ACCRUED) {
                return "What the deeper economy owes and has paid is whole dollars, none negative."
            }
        }
        if (!depth.airportDepartures.all { (station, trains) -> station in stations && trains in 1L..GovernmentContracts.MAXIMUM_COUNT }) {
            return "The trains counted for an airport left a station that exists."
        }
        return GovernmentContractsEngine.problem(depth.contracts, now.seconds)
    }

    // endregion
}
