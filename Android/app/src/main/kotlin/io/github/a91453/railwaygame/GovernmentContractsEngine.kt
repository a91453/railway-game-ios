package io.github.a91453.railwaygame

/*
 * Decision 2137 (iOS decision 1802): the government's contracts, a 1:1 port of
 * GameCore's `Economy/GovernmentContracts.swift`. A deadline, a clear reward
 * and no fine; drawn on the first of the month from the world's seed and the
 * month; paid on the first of the next.
 *
 * - A rural branch: keep a losing line through thinly peopled places running,
 *   and half of each day's loss is made good.
 * - An airport link: run trains from an airport often enough, straight to
 *   where many people live.
 * - Low emission: run a line that had diesel trains without them, and part of
 *   what the new ones cost is paid.
 *
 * Pure values and whole numbers: a state and a snapshot of the world go in and
 * a new state comes out. GameCore stays the only authority of a game's
 * contracts; nothing in the app reads this yet and no save holds it. Where
 * Swift's arithmetic traps, this throws [ArithmeticException]. IDs are `Long`,
 * as Swift's `Int` is 64 bits wide. Change iOS first: the tests read the Swift
 * sources.
 */

/** What the government contracts for, in the order Swift's `allCases` gives. */
internal enum class GovernmentContractKind(override val rawValue: String) : MultiRegionRawValue {
    RURAL_BRANCH("ruralBranch"),
    AIRPORT_LINK("airportLink"),
    LOW_EMISSION("lowEmission"),
}

/** The contracts' rules. Money is before the region's multiplier. */
internal object GovernmentContracts {
    /** The contracts the company may hold at once. */
    const val CAPACITY = 2
    const val KEPT_RESULTS = 20

    /**
     * The days after a contract failed before its like is offered again: a
     * rural branch's for the same line, low emission's for any.
     */
    const val COOLDOWN_DAYS = 30L

    // The rural branch.

    /** A stop is thinly peopled with fewer residents and jobs than this within 800 m (`CityRequests.settlementPeople`). */
    const val RURAL_PEOPLE = 3_000L

    /** The days the line's own profit is looked at. */
    const val RURAL_LOSS_DAYS = 7L

    /** The runs a day, one way each: about eight each way. */
    const val RURAL_RUNS = 16L

    /** The days in a row short of runs that end it. */
    const val RURAL_SHORT_DAYS = 3L

    /** The percent of a day's loss paid. */
    const val RURAL_LOSS_PERCENT = 50L
    val RURAL_DAILY_LIMIT = Money(5_000_000)
    val RURAL_LIMIT = Money(900_000_000)

    // The airport link.

    /** The passenger trains a day from one station in walking reach. */
    const val LINK_DEPARTURES = 36L

    /** The residents within 800 m of a station it must run straight to. */
    const val LINK_RESIDENTS = 20_000L
    val LINK_BASE = Money(300_000_000)

    /** What each air passenger of a year adds: NT$0.2. */
    const val LINK_CENTS_PER_PASSENGER = 20L
    val LINK_LIMIT = Money(1_500_000_000)

    // Low emission.

    /** The trains a line must have to be asked. */
    const val LOW_EMISSION_TRAINS = 2

    /** The percent of the new trains' price paid. */
    const val LOW_EMISSION_PERCENT = 30L
    val LOW_EMISSION_FLOOR = Money(100_000_000)
    val LOW_EMISSION_LIMIT = Money(1_500_000_000)

    // GameCore's own limits the rules lean on.

    /** The most a count holds (`GameWorld.maximumHourly`). */
    const val MAXIMUM_COUNT = 1L shl 40

    /** The most a sum of money holds (`GameWorld.maximumAccrued`). */
    const val MAXIMUM_ACCRUED = 1L shl 50

    /** Walking reach, 800 m in world units (`Land.catchmentRadius`). */
    const val CATCHMENT_RADIUS = 51_200L
    const val SECONDS_PER_DAY = 86_400L

    /** The days a contract of [kind] allows, from the day after it is taken. */
    fun days(kind: GovernmentContractKind): Long = when (kind) {
        GovernmentContractKind.RURAL_BRANCH -> 180
        GovernmentContractKind.AIRPORT_LINK -> 150
        GovernmentContractKind.LOW_EMISSION -> 120
    }

    /** The days in a row that meet a contract of [kind]; `null` for the rural branch, which runs to its last day. */
    fun daysInARow(kind: GovernmentContractKind): Long? = when (kind) {
        GovernmentContractKind.RURAL_BRANCH -> null
        GovernmentContractKind.AIRPORT_LINK -> 7
        GovernmentContractKind.LOW_EMISSION -> 30
    }

    /** The most a contract of [kind] pays, before the region's multiplier. */
    fun limit(kind: GovernmentContractKind): Money = when (kind) {
        GovernmentContractKind.RURAL_BRANCH -> RURAL_LIMIT
        GovernmentContractKind.AIRPORT_LINK -> LINK_LIMIT
        GovernmentContractKind.LOW_EMISSION -> LOW_EMISSION_LIMIT
    }

    /** What a link to an airport of [yearlyPassengers] pays. */
    fun linkReward(yearlyPassengers: Long, regionMultiplier: Long): Money {
        // Beyond the limit the rest is not needed, so nothing overflows.
        val passengers = minOf(yearlyPassengers, LINK_LIMIT.amount)
        val added = Math.multiplyExact(passengers, LINK_CENTS_PER_PASSENGER)
        val reward = minOf(Math.addExact(LINK_BASE.amount, added), LINK_LIMIT.amount)
        return times(wholeDollars(reward), regionMultiplier)
    }

    /** What a day's [loss] earns a rural branch that has earned [earned]. */
    fun ruralSubsidy(loss: Money, earned: Money, regionMultiplier: Long): Money {
        if (loss <= Money.ZERO) return Money.ZERO
        val half = roundedDollars(Math.multiplyExact(loss.amount, RURAL_LOSS_PERCENT), 100 * 100)
        val left = times(RURAL_LIMIT, regionMultiplier) - earned
        return maxOf(Money.ZERO, minOf(half, times(RURAL_DAILY_LIMIT, regionMultiplier), left))
    }

    /** What new trains that cost [purchases] earn. */
    fun lowEmissionReward(purchases: Money, regionMultiplier: Long): Money {
        val share = roundedDollars(Math.multiplyExact(purchases.amount, LOW_EMISSION_PERCENT), 100 * 100)
        return times(minOf(maxOf(share, LOW_EMISSION_FLOOR), LOW_EMISSION_LIMIT), regionMultiplier)
    }

    /** [money] by the region's multiplier. */
    fun times(money: Money, regionMultiplier: Long): Money = Money(Math.multiplyExact(money.amount, regionMultiplier))

    /** [cents] in whole dollars, half up (`GameWorld.wholeDollars`). */
    fun wholeDollars(cents: Long): Money = Money(Math.multiplyExact(Math.floorDiv(Math.addExact(cents, 50L), 100L), 100L))

    /** [numerator] / [denominator] dollars, half up to whole dollars, in cents (`GameWorld.roundedDollars`). */
    fun roundedDollars(numerator: Long, denominator: Long): Money {
        val doubled = Math.addExact(Math.multiplyExact(2L, numerator), denominator)
        return Money(Math.multiplyExact(Math.floorDiv(doubled, Math.multiplyExact(2L, denominator)), 100L))
    }

    /** [total] and [amount] together, stopping at the most a save holds (`GameWorld.accrued`). */
    fun accrued(total: Money, amount: Money): Money =
        Money(minOf(Math.addExact(total.amount, amount.amount), MAXIMUM_ACCRUED / 100 * 100))
}

/** One contract: offered, in hand, or done. */
internal data class GovernmentContract(
    val id: Long,
    val kind: GovernmentContractKind,
    /** The line, for a rural branch and low emission. */
    val line: Long? = null,
    /** The airport's number, for a link. */
    val airport: Long? = null,
    /** The most it pays. */
    val reward: Money,
    val offeredDay: Long,
    /** The game second it was taken, or `null` for an offer. */
    val acceptedAt: Long? = null,
    /** The days run as asked: in all for a rural branch, in a row for the others. */
    val progress: Long = 0,
    /** The days in a row a rural branch has been short of runs. */
    val shortDays: Long = 0,
    /** What it has earned so far, paid or owed. */
    val earned: Money = Money.ZERO,
    /** The runs begun today on a rural branch. */
    val runsToday: Long = 0,
    /** Whether a train that burns fuel left a stop today on a low-emission line. */
    val dieselToday: Boolean = false,
    /** Whether any other train did. */
    val otherToday: Boolean = false,
) : MultiRegionEncodable {
    /** The day it was taken. */
    val acceptedDay: Long? get() = acceptedAt?.let { Math.floorDiv(it, GovernmentContracts.SECONDS_PER_DAY) }

    /** The last day it is judged on, once taken: it runs from the day after. */
    val deadline: Long? get() = acceptedDay?.let { Math.addExact(it, GovernmentContracts.days(kind)) }

    fun clearedDay(): GovernmentContract = copy(runsToday = 0, dieselToday = false, otherToday = false)

    /** As iOS's `encode(to:)`: what holds nothing is left out. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "kind" to kind.toJson(),
        "line" to line?.let(MultiRegionJson::number),
        "airport" to airport?.let(MultiRegionJson::number),
        "reward" to reward.toJson(),
        "offeredDay" to MultiRegionJson.number(offeredDay),
        "acceptedAt" to acceptedAt?.let(MultiRegionJson::number),
        "progress" to progress.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "shortDays" to shortDays.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "earned" to earned.takeIf { it != Money.ZERO }?.toJson(),
        "runsToday" to runsToday.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "dieselToday" to JsonValue.Bool(true).takeIf { dieselToday },
        "otherToday" to JsonValue.Bool(true).takeIf { otherToday },
    )

    companion object {
        /** As iOS's `init(from:)`: throws [MultiRegionDecodingException] for what is missing or of another type. */
        fun fromJson(json: JsonValue): GovernmentContract = MultiRegionJsonObject(json).let {
            fun long(key: String): Long? = it.optional(key)?.let(MultiRegionJson::asLong)
            fun flag(key: String): Boolean = it.optional(key) != null && it.bool(key)
            GovernmentContract(
                id = it.long("id"),
                kind = it.enum("kind"),
                line = long("line"),
                airport = long("airport"),
                reward = Money.fromJson(it.value("reward")),
                offeredDay = it.long("offeredDay"),
                acceptedAt = long("acceptedAt"),
                progress = long("progress") ?: 0,
                shortDays = long("shortDays") ?: 0,
                earned = it.optional("earned")?.let(Money::fromJson) ?: Money.ZERO,
                runsToday = long("runsToday") ?: 0,
                dieselToday = flag("dieselToday"),
                otherToday = flag("otherToday"),
            )
        }
    }
}

/** How a contract ended. */
internal data class GovernmentContractResult(
    val contract: GovernmentContract,
    val succeeded: Boolean,
    /** The day it was met or lapsed, or was given up. */
    val day: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "contract" to contract.toJson(),
        "succeeded" to JsonValue.Bool(succeeded),
        "day" to MultiRegionJson.number(day),
    )

    companion object {
        fun fromJson(json: JsonValue): GovernmentContractResult = MultiRegionJsonObject(json).let {
            GovernmentContractResult(GovernmentContract.fromJson(it.value("contract")), it.bool("succeeded"), it.long("day"))
        }
    }
}

/** What the contracts keep: their part of GameCore's `EconomyDepth`. */
internal data class GovernmentContractsState(
    /** What the contracts are drawn from. */
    val seed: UInt,
    /** What the region's prices multiply the limits by, 1 to 4. */
    val regionMultiplier: Long,
    /** The day the deeper economy was turned on. */
    val startedDay: Long,
    /** This month's contract on offer, if any. */
    val offer: GovernmentContract? = null,
    /** The contracts in hand, at most [GovernmentContracts.CAPACITY], by ID. */
    val active: List<GovernmentContract> = emptyList(),
    /** The last [GovernmentContracts.KEPT_RESULTS] results, oldest first. */
    val results: List<GovernmentContractResult> = emptyList(),
    /** What the contracts have earned and is not yet paid. */
    val owed: Money = Money.ZERO,
    /** What the contracts have paid so far, in all. */
    val paid: Money = Money.ZERO,
    /** The passenger trains that left each station in walking reach of an airport today, by station. */
    val airportDepartures: Map<Long, Long> = emptyMap(),
    /** The airports a station in walking reach has served as well as a link must on some day. */
    val servedAirports: Set<Long> = emptySet(),
    /** The airports a link was ever offered for: each once a game. */
    val offeredAirports: Set<Long> = emptySet(),
    /** The next contract ID to hand out. */
    val nextID: Long = 1,
) {
    fun recorded(contract: GovernmentContract, succeeded: Boolean, day: Long): GovernmentContractsState =
        copy(results = (results + GovernmentContractResult(contract, succeeded, day)).takeLast(GovernmentContracts.KEPT_RESULTS))
}

/** How a train runs, compared by its values as GameCore's `TrainPerformance` is. */
internal data class GovernmentContractsPerformance(
    val acceleration: Long,
    val braking: Long,
    val topSpeed: Long,
    val alternativeAcceleration: Long? = null,
    val alternativeBraking: Long? = null,
    val coast: Coast? = null,
) {
    data class Coast(val deceleration: Long, val speedRatio: Long)

    companion object {
        val DIESEL_EXPRESS = GovernmentContractsPerformance(500, 3000, 110)
        val DIESEL_RAILCAR = GovernmentContractsPerformance(1500, 2448, 110)
        val FOREST_RAILWAY = GovernmentContractsPerformance(700, 1100, 45)
        val R100_CHU_KUANG = GovernmentContractsPerformance(583, 2600, 100)
        val R200_CHU_KUANG = GovernmentContractsPerformance(920, 2600, 110)
        val STEAM = GovernmentContractsPerformance(400, 1200, 40)
        val MIDSUMMER_FORMOSA = GovernmentContractsPerformance(502, 2600, 100)

        /** How the diesel trains run. */
        val DIESEL = setOf(DIESEL_EXPRESS, DIESEL_RAILCAR, FOREST_RAILWAY, R100_CHU_KUANG, R200_CHU_KUANG)
    }
}

/** A train as the contracts see it. */
internal data class GovernmentContractsTrain(
    val id: Long,
    /** Its type's code (GameCore `TrainType`), or `null` for a train without one. */
    val typeCode: String? = null,
    val performance: GovernmentContractsPerformance,
) {
    /**
     * Whether it burns diesel: by its type, or for a train without one by how
     * it runs. Steam is neither diesel nor clean: see [burnsFuel].
     */
    val isDiesel: Boolean
        get() = if (typeCode != null) typeCode in DIESEL_CODES else performance in GovernmentContractsPerformance.DIESEL

    /** Whether it burns any fuel on board, diesel or coal: what a low-emission line runs without. */
    val burnsFuel: Boolean
        get() = when {
            isDiesel -> true
            typeCode != null -> typeCode in STEAM_CODES
            else -> performance == GovernmentContractsPerformance.STEAM || performance == GovernmentContractsPerformance.MIDSUMMER_FORMOSA
        }

    companion object {
        val DIESEL_CODES = setOf("R100CK", "R200CK", "BLUE", "ALISHAN", "DR3100", "DR1000")
        val STEAM_CODES = setOf("STEAM", "SUMMER")
    }
}

/** A line's extra service: the indices in the line's stops it calls at, and its own trains. */
internal data class GovernmentContractsPattern(val calls: List<Int>, val trains: List<Long>)

/** What a line's own record says it made on a day. */
internal data class GovernmentContractsLineDay(val day: Long, val profit: Money)

/** A line as the contracts see it. */
internal data class GovernmentContractsLine(
    val id: Long,
    /** The stations it stops at, in order. */
    val stops: List<Long>,
    /** The trains of its own service, which calls at every stop. */
    val trains: List<Long> = emptyList(),
    val patterns: List<GovernmentContractsPattern> = emptyList(),
    val isFreight: Boolean = false,
    val isRing: Boolean = false,
    /** Whether it runs to a timetable of its own runs. */
    val hasRuns: Boolean = false,
    /** Whether it runs on mountain track (`GameWorld.runsOnMountainTrack`). */
    val runsOnMountainTrack: Boolean = false,
    /** Whether it is a real line bought (`GameWorld.acquisitions`). */
    val isAcquired: Boolean = false,
    /** Its last days' records (`GameWorld.lineDays`). */
    val days: List<GovernmentContractsLineDay> = emptyList(),
) {
    val serviceCount: Int get() = 1 + patterns.size

    /** Every train of its own service or of a pattern, by ID. */
    val assignedTrains: List<Long> get() = (trains + patterns.flatMap { it.trains }).sorted()

    fun trainsOfService(service: Int): List<Long> = if (service == 0) trains else patterns[service - 1].trains

    fun callsOfService(service: Int): List<Int> = if (service == 0) stops.indices.toList() else patterns[service - 1].calls
}

/** A station: where it stands and who lives and works within 800 m of it (`GameWorld.landCatchment`). */
internal data class GovernmentContractsStation(val id: Long, val x: Long, val y: Long, val residents: Long = 0, val jobs: Long = 0)

/** An airport: where its terminal stands and how many fly from it. */
internal data class GovernmentContractsAirport(
    val id: Long,
    val x: Long,
    val y: Long,
    val dailyPassengers: Long,
    /** Each destination's passengers of a year; empty while the map names none. */
    val destinationsYearlyPassengers: List<Long> = emptyList(),
) {
    /** The air passengers of a year: its destinations' together, or a year of its average day while the map names none. */
    val yearlyAirPassengers: Long
        get() {
            val named = destinationsYearlyPassengers.fold(0L) { total, passengers ->
                Math.addExact(total, minOf(passengers, GovernmentContracts.MAXIMUM_COUNT))
            }
            return if (named > 0) named else Math.multiplyExact(minOf(dailyPassengers, GovernmentContracts.MAXIMUM_COUNT), 365L)
        }
}

/** What an entry of the company's books bought: only a train and its cars count here. */
internal enum class GovernmentContractsAssetKind { TRAIN, CARS, OTHER }

/** An entry of the company's books (GameCore `AssetRecord`). */
internal data class GovernmentContractsAsset(
    val kind: GovernmentContractsAssetKind,
    /** The train's ID, for a train and its cars. */
    val owner: Long,
    /** The game second it was bought. */
    val acquired: Long,
    val cost: Money,
)

/** What the rules read of the world, taken from GameCore at one moment. */
internal data class GovernmentContractsWorld(
    /** The clock, in game seconds. */
    val now: Long,
    /** In GameCore's order, which the draw picks by. */
    val lines: List<GovernmentContractsLine> = emptyList(),
    val trains: List<GovernmentContractsTrain> = emptyList(),
    val stations: List<GovernmentContractsStation> = emptyList(),
    /** In GameCore's order, which the draw picks by. */
    val airports: List<GovernmentContractsAirport> = emptyList(),
    val assets: List<GovernmentContractsAsset> = emptyList(),
) {
    /** The clock's day. */
    val today: Long get() = Math.floorDiv(now, GovernmentContracts.SECONDS_PER_DAY)

    fun line(id: Long): GovernmentContractsLine? = lines.firstOrNull { it.id == id }

    fun train(id: Long): GovernmentContractsTrain? = trains.firstOrNull { it.id == id }

    fun station(id: Long): GovernmentContractsStation? = stations.firstOrNull { it.id == id }
}

/** What a command came to: the new state, or why nothing changed (GameCore's `GameError`). */
internal sealed interface GovernmentContractsOutcome {
    data class Done(val state: GovernmentContractsState) : GovernmentContractsOutcome

    /** The deeper economy is off (`cityRequestsNotEnabled`). */
    data object NotEnabled : GovernmentContractsOutcome

    /** No such contract (`unknownCityRequest`). */
    data class Unknown(val id: Long) : GovernmentContractsOutcome

    /** Too many in hand (`cityRequestLimitReached`). */
    data class LimitReached(val limit: Int) : GovernmentContractsOutcome
}

/** What a midnight left: the new state, and what was paid (zero but on the first of a month). */
internal data class GovernmentContractsSettlement(val state: GovernmentContractsState, val payment: Money)

/** Numbers drawn from a seed by name: 32-bit FNV-1a over `seed|key` (GameCore `SeedDraw`). */
internal data class GovernmentContractsDraw(val seed: UInt) {
    fun hash(key: String): UInt {
        var value = 2_166_136_261u
        for (byte in "$seed|$key".encodeToByteArray()) {
            value = value xor byte.toUByte().toUInt()
            value *= 16_777_619u
        }
        return value
    }

    /** An index of a list of [count], from the hash of [key]. */
    fun index(key: String, count: Int): Int = (hash(key).toLong() % count).toInt()
}

/** The commands, the counting, the midnight and the draw. Every function leaves what it is given as it was. */
internal object GovernmentContractsEngine {
    // region Commands

    /** Takes on contract [id] on offer at [now], in game seconds: it runs from tomorrow. A `null` state is the rules off. */
    fun accept(state: GovernmentContractsState?, id: Long, now: Long): GovernmentContractsOutcome {
        if (state == null) return GovernmentContractsOutcome.NotEnabled
        val contract = state.offer?.takeIf { it.id == id } ?: return GovernmentContractsOutcome.Unknown(id)
        if (state.active.size >= GovernmentContracts.CAPACITY) return GovernmentContractsOutcome.LimitReached(GovernmentContracts.CAPACITY)
        return GovernmentContractsOutcome.Done(
            state.copy(offer = null, active = (state.active + contract.copy(acceptedAt = now)).sortedBy { it.id }),
        )
    }

    /**
     * Turns down contract [id] on offer, which goes; or gives up contract [id]
     * in hand, which fails now. Nothing is fined, and what a rural branch has
     * earned stays owed.
     */
    fun decline(state: GovernmentContractsState?, id: Long, now: Long): GovernmentContractsOutcome {
        if (state == null) return GovernmentContractsOutcome.NotEnabled
        if (state.offer?.id == id) return GovernmentContractsOutcome.Done(state.copy(offer = null))
        val index = state.active.indexOfFirst { it.id == id }
        if (index < 0) return GovernmentContractsOutcome.Unknown(id)
        val kept = state.active.filterIndexed { at, _ -> at != index }
        val day = Math.floorDiv(now, GovernmentContracts.SECONDS_PER_DAY)
        return GovernmentContractsOutcome.Done(state.copy(active = kept).recorded(state.active[index], succeeded = false, day = day))
    }

    // endregion

    // region Counting

    /**
     * Passenger train [train] of [line] leaves stop [stop] of its [timetable]
     * (the stations it calls at, out and back) for its next: counted for the
     * airport it leaves from and for the contracts in hand about its line. As
     * in GameCore, the caller leaves out freight and empty runs.
     */
    fun countDeparture(
        state: GovernmentContractsState,
        world: GovernmentContractsWorld,
        train: GovernmentContractsTrain,
        timetable: List<Long>,
        stop: Int,
        line: GovernmentContractsLine,
    ): GovernmentContractsState {
        val station = timetable[stop]
        val departures = if (world.airports.any { isInReach(world, station, it) }) {
            state.airportDepartures + (station to counted(state.airportDepartures[station] ?: 0))
        } else {
            state.airportDepartures
        }
        val active = state.active.map { contract ->
            if (contract.line != line.id) return@map contract
            when (contract.kind) {
                GovernmentContractKind.RURAL_BRANCH -> {
                    // A run is one way: a round trip begins another at its far end.
                    val turnsHere = !line.isRing && !line.hasRuns && timetable.size > 2 && stop == (timetable.size - 1) / 2
                    if (stop == 0 || turnsHere) contract.copy(runsToday = counted(contract.runsToday)) else contract
                }
                GovernmentContractKind.LOW_EMISSION ->
                    if (train.burnsFuel) contract.copy(dieselToday = true) else contract.copy(otherToday = true)
                GovernmentContractKind.AIRPORT_LINK -> contract
            }
        }
        return state.copy(active = active, airportDepartures = departures)
    }

    /** Station [id] has been removed. */
    fun forgetAirportDepartures(state: GovernmentContractsState, id: Long): GovernmentContractsState =
        if (id in state.airportDepartures) state.copy(airportDepartures = state.airportDepartures - id) else state

    private fun counted(count: Long): Long = minOf(Math.addExact(count, 1L), GovernmentContracts.MAXIMUM_COUNT)

    private fun isInReach(world: GovernmentContractsWorld, station: Long, airport: GovernmentContractsAirport): Boolean {
        val point = world.station(station) ?: return false
        val dx = Math.subtractExact(point.x, airport.x)
        val dy = Math.subtractExact(point.y, airport.y)
        val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
        return squared <= GovernmentContracts.CATCHMENT_RADIUS * GovernmentContracts.CATCHMENT_RADIUS
    }

    // endregion

    // region Midnight

    /**
     * The contracts' part of the midnight that ends day [day] (GameCore
     * `settleEconomyDepth`): they are judged, and as the next day begins a
     * month what they earned is paid and the month's contract drawn.
     */
    fun settleMidnight(state: GovernmentContractsState, world: GovernmentContractsWorld, day: Long): GovernmentContractsSettlement {
        val judged = judge(state, world, day)
        val next = Math.addExact(day, 1L)
        val date = GameHolidayCalendar.dateOfDay(next)
        if (date.day != 1) return GovernmentContractsSettlement(judged, Money.ZERO)
        val payment = maxOf(judged.owed, Money.ZERO)
        val paid = if (payment > Money.ZERO) {
            judged.copy(paid = GovernmentContracts.accrued(judged.paid, payment), owed = Money.ZERO)
        } else {
            judged
        }
        val month = 12 * date.year + (date.month - 1)
        return GovernmentContractsSettlement(draw(paid, world, month = month, day = next), payment)
    }

    /** Judges the contracts in hand at the end of day [day], and notes which airports are served. */
    fun judge(state: GovernmentContractsState, world: GovernmentContractsWorld, day: Long): GovernmentContractsState {
        var next = state
        val kept = mutableListOf<GovernmentContract>()
        for (contract in state.active) {
            // It runs from the day after it was taken.
            val accepted = contract.acceptedDay
            if (accepted == null || accepted >= day) {
                kept += if (accepted == day) contract.clearedDay() else contract
                continue
            }
            val judgement = judgeOne(contract, state, world, day)
            next = next.copy(owed = judgement.earnings.fold(next.owed, GovernmentContracts::accrued))
            val cleared = judgement.contract.clearedDay()
            if (judgement.succeeded != null) next = next.recorded(cleared, judgement.succeeded, day) else kept += cleared
        }
        val served = world.airports.filter { airport ->
            state.airportDepartures.any { (station, trains) ->
                trains >= GovernmentContracts.LINK_DEPARTURES && isInReach(world, station, airport)
            }
        }.map { it.id }
        return next.copy(active = kept, servedAirports = next.servedAirports + served, airportDepartures = emptyMap())
    }

    /** A contract after a day: met or failed, or `null` while it goes on, and what the day earned. */
    private class Judgement(val contract: GovernmentContract, val succeeded: Boolean?, val earnings: List<Money> = emptyList())

    private fun judgeOne(
        contract: GovernmentContract,
        state: GovernmentContractsState,
        world: GovernmentContractsWorld,
        day: Long,
    ): Judgement {
        val isLast = day >= (contract.deadline ?: day)
        val progressed = when (contract.kind) {
            GovernmentContractKind.RURAL_BRANCH -> {
                val line = passengerLine(contract, world) ?: return Judgement(contract, false)
                if (contract.runsToday < GovernmentContracts.RURAL_RUNS) {
                    val short = contract.copy(shortDays = Math.addExact(contract.shortDays, 1L))
                    if (short.shortDays >= GovernmentContracts.RURAL_SHORT_DAYS) return Judgement(short, false)
                    return Judgement(short, if (isLast) true else null)
                }
                val profit = line.days.firstOrNull { it.day == day }?.profit ?: Money.ZERO
                val subsidy = GovernmentContracts.ruralSubsidy(Money.ZERO - profit, contract.earned, state.regionMultiplier)
                val run = contract.copy(shortDays = 0, progress = Math.addExact(contract.progress, 1L), earned = contract.earned + subsidy)
                return Judgement(run, if (isLast) true else null, listOf(subsidy))
            }
            GovernmentContractKind.AIRPORT_LINK -> {
                val airport = world.airports.firstOrNull { it.id == contract.airport } ?: return Judgement(contract, false)
                state.airportDepartures.any { (station, trains) ->
                    trains >= GovernmentContracts.LINK_DEPARTURES && isInReach(world, station, airport) &&
                        runsStraightToManyPeople(world, station)
                }
            }
            GovernmentContractKind.LOW_EMISSION -> {
                passengerLine(contract, world) ?: return Judgement(contract, false)
                contract.otherToday && !contract.dieselToday
            }
        }
        val counted = contract.copy(progress = if (progressed) Math.addExact(contract.progress, 1L) else 0)
        val needed = GovernmentContracts.daysInARow(contract.kind)
        if (needed != null && counted.progress >= needed) {
            val earned = if (contract.kind == GovernmentContractKind.AIRPORT_LINK) {
                contract.reward
            } else {
                GovernmentContracts.lowEmissionReward(cleanTrainsBought(world, contract), state.regionMultiplier)
            }
            return Judgement(counted.copy(earned = counted.earned + earned), true, listOf(earned))
        }
        return Judgement(counted, if (isLast) false else null)
    }

    /** The contract's line, while it is there and carries passengers. */
    private fun passengerLine(contract: GovernmentContract, world: GovernmentContractsWorld): GovernmentContractsLine? =
        contract.line?.let(world::line)?.takeIf { !it.isFreight }

    /**
     * Whether a passenger service with trains calls at station [id] and at
     * another with [GovernmentContracts.LINK_RESIDENTS] residents near it.
     */
    private fun runsStraightToManyPeople(world: GovernmentContractsWorld, id: Long): Boolean = world.lines.any { line ->
        !line.isFreight && id in line.stops && (0 until line.serviceCount).any { service ->
            if (line.trainsOfService(service).isEmpty()) return@any false
            val calls = line.callsOfService(service).map { line.stops[it] }
            id in calls && calls.any { it != id && (world.station(it)?.residents ?: 0) >= GovernmentContracts.LINK_RESIDENTS }
        }
    }

    /** What the trains now on [contract]'s line that burn no fuel cost, of those bought since it was taken. */
    private fun cleanTrainsBought(world: GovernmentContractsWorld, contract: GovernmentContract): Money {
        val line = contract.line?.let(world::line) ?: return Money.ZERO
        val since = contract.acceptedAt ?: return Money.ZERO
        val clean = line.assignedTrains.filter { world.train(it)?.burnsFuel == false }.toSet()
        return world.assets
            .filter { it.kind != GovernmentContractsAssetKind.OTHER && it.owner in clean && it.acquired >= since }
            .fold(Money.ZERO) { total, asset -> total + asset.cost }
    }

    // endregion

    // region Drawing

    /**
     * Draws month [month]'s contract on day [day], replacing one left: the
     * kinds in an order hashed from the seed and the month, the first whose
     * conditions hold.
     */
    fun draw(state: GovernmentContractsState, world: GovernmentContractsWorld, month: Long, day: Long): GovernmentContractsState {
        val offer = drawOrder(state.seed, month).firstNotNullOfOrNull { makeContract(it, state, world, month, day) }
            ?: return state.copy(offer = null)
        return state.copy(
            offer = offer,
            nextID = Math.addExact(state.nextID, 1L),
            offeredAirports = state.offeredAirports + listOfNotNull(offer.airport),
        )
    }

    /** The order month [month] tries the kinds in; equal hashes keep the kinds' own order. */
    fun drawOrder(seed: UInt, month: Long): List<GovernmentContractKind> {
        val draw = GovernmentContractsDraw(seed)
        return GovernmentContractKind.entries.sortedBy { draw.hash("contracts.$month.order.${it.rawValue}") }
    }

    private fun makeContract(
        kind: GovernmentContractKind,
        state: GovernmentContractsState,
        world: GovernmentContractsWorld,
        month: Long,
        day: Long,
    ): GovernmentContract? {
        fun <Subject> pick(candidates: List<Subject>): Subject? =
            if (candidates.isEmpty()) {
                null
            } else {
                candidates[GovernmentContractsDraw(state.seed).index("contracts.$month.${kind.rawValue}", candidates.size)]
            }
        val resting = state.results
            .filter { it.contract.kind == kind && !it.succeeded && Math.subtractExact(day, it.day) < GovernmentContracts.COOLDOWN_DAYS }
            .map { it.contract }
        val taken = state.active.filter { it.kind == kind }
        val limit = GovernmentContracts.times(GovernmentContracts.limit(kind), state.regionMultiplier)
        return when (kind) {
            GovernmentContractKind.RURAL_BRANCH -> {
                val busy = (resting + taken).mapNotNull { it.line }.toSet()
                pick(world.lines.filter { it.id !in busy && isLosingRuralBranch(world, it, day) })
                    ?.let { GovernmentContract(state.nextID, kind, line = it.id, reward = limit, offeredDay = day) }
            }
            GovernmentContractKind.AIRPORT_LINK -> {
                // Which airports are served is known once a whole day was counted.
                if (day < Math.addExact(state.startedDay, 2L)) return null
                val known = state.offeredAirports + state.servedAirports
                pick(world.airports.filter { it.id !in known })?.let {
                    val reward = GovernmentContracts.linkReward(it.yearlyAirPassengers, state.regionMultiplier)
                    GovernmentContract(state.nextID, kind, airport = it.id, reward = reward, offeredDay = day)
                }
            }
            GovernmentContractKind.LOW_EMISSION -> {
                if (resting.isNotEmpty()) return null
                val busy = taken.mapNotNull { it.line }.toSet()
                pick(world.lines.filter { it.id !in busy && mayGiveUpDiesel(world, it) })
                    ?.let { GovernmentContract(state.nextID, kind, line = it.id, reward = limit, offeredDay = day) }
            }
        }
    }

    /**
     * Whether [line] is a passenger line with trains, half its stations or
     * more thinly peopled, that lost money over the week before day [day].
     */
    private fun isLosingRuralBranch(world: GovernmentContractsWorld, line: GovernmentContractsLine, day: Long): Boolean {
        if (line.isFreight || line.assignedTrains.isEmpty()) return false
        val week = line.days.filter { it.day in Math.subtractExact(day, GovernmentContracts.RURAL_LOSS_DAYS) until day }
        if (week.size.toLong() != GovernmentContracts.RURAL_LOSS_DAYS) return false
        if (week.fold(Money.ZERO) { total, record -> total + record.profit } >= Money.ZERO) return false
        val stations = line.stops.toSet()
        val rural = stations.count { id ->
            world.station(id)?.let { Math.addExact(it.residents, it.jobs) < GovernmentContracts.RURAL_PEOPLE } ?: false
        }
        return 2 * rural >= stations.size
    }

    /**
     * Whether [line] could run without diesel trains and has some: one the
     * company laid itself, off mountain track. A real line bought is left out,
     * for the game does not know which of them have wires.
     */
    private fun mayGiveUpDiesel(world: GovernmentContractsWorld, line: GovernmentContractsLine): Boolean {
        val trains = line.assignedTrains.mapNotNull(world::train)
        return !line.isFreight && trains.size >= GovernmentContracts.LOW_EMISSION_TRAINS && trains.any { it.isDiesel } &&
            !line.isAcquired && !line.runsOnMountainTrack
    }

    // endregion

    // region Validation

    /**
     * Why the contracts kept break a rule at [now], or `null` (GameCore
     * `contractsProblem`). For tests and debugging: never shown to players.
     */
    fun problem(state: GovernmentContractsState, now: Long): String? {
        val today = Math.floorDiv(now, GovernmentContracts.SECONDS_PER_DAY)
        if (state.active.size > GovernmentContracts.CAPACITY || state.results.size > GovernmentContracts.KEPT_RESULTS) {
            return "The company holds at most two government contracts, and twenty results are kept."
        }
        val taken = state.active + state.results.map { it.contract }
        val all = listOfNotNull(state.offer) + taken
        val ids = all.map { it.id }
        if (ids.toSet().size != ids.size || !ids.all { it in 1 until maxOf(1, state.nextID) } ||
            !state.active.zipWithNext().all { (first, second) -> first.id < second.id }
        ) {
            return "Government contracts are numbered once each, below the next ID."
        }
        if (state.offer?.acceptedAt != null || taken.any { it.acceptedAt == null }) {
            return "A contract on offer is not taken yet, and one in hand or done was."
        }
        for (contract in all) {
            val namesItsSubject = when (contract.kind) {
                GovernmentContractKind.RURAL_BRANCH, GovernmentContractKind.LOW_EMISSION -> contract.line != null && contract.airport == null
                GovernmentContractKind.AIRPORT_LINK -> contract.line == null && contract.airport != null
            }
            if (!namesItsSubject) return "A government contract names the line or the airport its kind is about, and nothing else."
            if (!isInRange(contract, state.regionMultiplier, today, now)) {
                return "A government contract's reward, days or progress are out of range."
            }
        }
        if (state.results.any { it.day > today }) return "A government contract ended by today."
        return null
    }

    private fun isInRange(contract: GovernmentContract, regionMultiplier: Long, today: Long, now: Long): Boolean =
        contract.offeredDay <= today &&
            (contract.acceptedAt ?: now) <= now &&
            (contract.acceptedDay ?: contract.offeredDay) >= contract.offeredDay &&
            contract.reward > Money.ZERO &&
            contract.reward <= GovernmentContracts.times(GovernmentContracts.limit(contract.kind), regionMultiplier) &&
            contract.reward.amount % 100 == 0L &&
            contract.earned in Money.ZERO..contract.reward && contract.earned.amount % 100 == 0L &&
            contract.progress in 0..GovernmentContracts.days(contract.kind) &&
            contract.shortDays in 0..GovernmentContracts.RURAL_SHORT_DAYS &&
            contract.runsToday in 0..GovernmentContracts.MAXIMUM_COUNT

    // endregion
}
