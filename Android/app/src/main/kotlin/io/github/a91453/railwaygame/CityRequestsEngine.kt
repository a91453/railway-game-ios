package io.github.a91453.railwaygame

/*
 * Decisions 2164 and 2172 (iOS decisions 162, 174, 183, 499, 551 and 1107): the city's
 * requests and subsidies. A 1:1 port of GameCore's `Economy/Requests.swift`:
 * errands with a deadline, a clear reward and no fine.
 *
 * On the first of every calendar month up to three offers of different kinds
 * are drawn from the world's seed and the month; one not taken lapses when the
 * next month's are drawn. The city trusts the company with 0 to 5 stars, 1 at
 * first, and with 1 + ⌊trust / 2⌋ requests in hand at a time. Every managed
 * midnight judges them: one met is paid on the first of the next month and
 * earns a star; one past its deadline costs a star and nothing else.
 *
 * Pure values, whole numbers only: what Swift reads and moves on a
 * `GameWorld`, this takes as a [CityRequestsWorld] and answers as a new one.
 * GameCore stays the one authority for a world's requests, and nothing in the
 * app reads this yet. Where Swift traps, this throws. Change iOS first: the
 * tests read the Swift source.
 */

/** What the city asks for (iOS `CityRequestKind`), in Swift's order. */
internal enum class CityRequestKind(override val rawValue: String) : MultiRegionRawValue {
    /** A station within 800 m of a settlement that has none, called at ten times a day. */
    NEW_STATION("newStation"),

    /** A station's planned daily trips up by two fifths. */
    STATION_RIDERS("stationRiders"),

    /** The network's best day of paying passengers up by a quarter. */
    NETWORK_RIDERS("networkRiders"),

    /** Tons of building materials brought by rail to a station short of them. */
    MATERIALS("materials"),

    /** The residents round a station up by a fifth. */
    POPULATION("population"),

    /** Tourists to a sight. */
    TOURISM("tourism"),
}

/** One request: offered, in hand, or done (iOS `CityRequest`). */
internal data class CityRequest(
    val id: Long,
    val kind: CityRequestKind,
    /** The settlement's middle, for a new station. */
    val point: CityPlanPoint? = null,
    /** The station, for riders, materials and population. */
    val station: Long? = null,
    /** The sight, for tourism. */
    val attraction: Long? = null,
    /** What it measured when offered; 0 for the counted kinds (materials, tourism). */
    val baseline: Long,
    /** What [progress] must reach. */
    val target: Long,
    val reward: Money,
    /** The days it allows from the day it is accepted. */
    val days: Long,
    val offeredDay: Long,
    /** The day it was accepted, or `null` for an offer. */
    val acceptedDay: Long? = null,
    /** How far it has come, as last judged. */
    val progress: Long = 0L,
    /** For a new station, the calls of the day so far at each station within reach: a midnight reads and clears them. */
    val callsToday: Map<Long, Long> = emptyMap(),
) : MultiRegionEncodable {
    /** The last day it can be met on, once accepted. */
    val deadline: Long? get() = acceptedDay?.let { Math.subtractExact(Math.addExact(it, days), 1L) }

    /** `"callsToday"` is `[[station, calls], …]`, by ascending station. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "kind" to kind.toJson(),
        "x" to point?.let { MultiRegionJson.number(it.x) },
        "y" to point?.let { MultiRegionJson.number(it.y) },
        "station" to station?.let(MultiRegionJson::number),
        "attraction" to attraction?.let(MultiRegionJson::number),
        "baseline" to unlessZero(baseline),
        "target" to MultiRegionJson.number(target),
        "reward" to reward.toJson(),
        "days" to MultiRegionJson.number(days),
        "offeredDay" to MultiRegionJson.number(offeredDay),
        "acceptedDay" to acceptedDay?.let(MultiRegionJson::number),
        "progress" to unlessZero(progress),
        "callsToday" to if (callsToday.isEmpty()) {
            null
        } else {
            JsonValue.Array(callsToday.toSortedMap().map { (station, calls) -> MultiRegionJson.numbers(listOf(station, calls)) })
        },
    )

    companion object {
        private fun unlessZero(value: Long): JsonValue? = if (value == 0L) null else MultiRegionJson.number(value)

        /** Reads a request, its reward times [scale] (see [MoneyEngine]); its bounds are [CityRequestsEngine.problem]'s to check. */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): CityRequest {
            val members = MultiRegionJsonObject(json)
            fun optional(key: String): Long? = members.optional(key)?.let(MultiRegionJson::asLong)
            val calls = LinkedHashMap<Long, Long>()
            val pairs = members.optional("callsToday")
                ?.let { MultiRegionJson.list(it) { pair -> MultiRegionJson.list(pair, MultiRegionJson::asLong) } }.orEmpty()
            for (pair in pairs) {
                if (pair.size != 2 || calls.put(pair[0], pair[1]) != null) {
                    throw MultiRegionDecodingException("Each call count is a station and a number, once each.")
                }
            }
            return CityRequest(
                id = members.long("id"),
                kind = members.enum("kind"),
                point = if ("x" in members.keys || "y" in members.keys) CityPlanPoint(members.long("x"), members.long("y")) else null,
                station = optional("station"),
                attraction = optional("attraction"),
                baseline = optional("baseline") ?: 0L,
                target = members.long("target"),
                reward = MoneyEngine.required(members, "reward", scale),
                days = members.long("days"),
                offeredDay = members.long("offeredDay"),
                acceptedDay = optional("acceptedDay"),
                progress = optional("progress") ?: 0L,
                callsToday = calls,
            )
        }
    }
}

/** How a request ended (iOS `CityRequestResult`). */
internal data class CityRequestResult(
    val request: CityRequest,
    val succeeded: Boolean,
    /** The day it was met or lapsed, or was given up. */
    val day: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "request" to request.toJson(),
        "succeeded" to JsonValue.Bool(succeeded),
        "day" to MultiRegionJson.number(day),
    )

    companion object {
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): CityRequestResult {
            val members = MultiRegionJsonObject(json)
            return CityRequestResult(
                request = CityRequest.fromJson(members.value("request"), scale),
                succeeded = members.bool("succeeded"),
                day = members.long("day"),
            )
        }
    }
}

/** The city's requests of the company (iOS `CityRequests`). */
internal data class CityRequests(
    val seed: UInt,
    /** 0 to [MAXIMUM_TRUST] stars. */
    val trust: Long = STARTING_TRUST,
    /** This month's offers, at most [MAXIMUM_OFFERS], of different kinds. */
    val offers: List<CityRequest> = emptyList(),
    /** The requests in hand, at most [capacity], by ID. */
    val active: List<CityRequest> = emptyList(),
    /** The last [KEPT_RESULTS] results, oldest first. */
    val results: List<CityRequestResult> = emptyList(),
    /** The subsidies met and not yet paid: paid on the first of the month. */
    val owed: Money = Money.ZERO,
    /** Every subsidy paid so far. */
    val paid: Money = Money.ZERO,
    /** The most paying passengers of any day so far. */
    val bestDayTrips: Long = 0L,
    val nextID: Long = 1L,
) : MultiRegionEncodable {
    /** The requests the company may hold at once. */
    val capacity: Long get() = capacity(trust)

    /** With [result] kept, of the last [KEPT_RESULTS], and the trust moved a star. */
    fun record(result: CityRequestResult): CityRequests = copy(
        results = (results + result).takeLast(KEPT_RESULTS),
        trust = (trust + if (result.succeeded) 1L else -1L).coerceIn(0L, MAXIMUM_TRUST),
    )

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "seed" to MultiRegionJson.number(seed.toLong()),
        "trust" to MultiRegionJson.number(trust),
        "offers" to if (offers.isEmpty()) null else MultiRegionJson.array(offers),
        "active" to if (active.isEmpty()) null else MultiRegionJson.array(active),
        "results" to if (results.isEmpty()) null else MultiRegionJson.array(results),
        "owed" to MoneyEngine.unlessZero(owed),
        "paid" to MoneyEngine.unlessZero(paid),
        "bestDayTrips" to if (bestDayTrips == 0L) null else MultiRegionJson.number(bestDayTrips),
        "nextID" to MultiRegionJson.number(nextID),
    )

    companion object {
        const val STARTING_TRUST: Long = 1L
        const val MAXIMUM_TRUST: Long = 5L
        const val MAXIMUM_OFFERS: Int = 3
        const val KEPT_RESULTS: Int = 20

        /** How far a station counts as serving a place: 800 m. */
        const val REACH: Long = LandValWorld.CATCHMENT_RADIUS
        const val SETTLEMENT_PEOPLE: Long = 3_000L
        const val SETTLEMENT_CALLS: Long = 10L
        const val STATION_TRIPS_FLOOR: Long = 500L
        const val NETWORK_TRIPS_FLOOR: Long = 200L
        const val POPULATION_FLOOR: Long = 1_000L

        /** The most a request pays: NT$30 million. */
        val MAXIMUM_REWARD = Money(3_000_000_000L)

        /** The requests the company may hold at once at [trust]. */
        fun capacity(trust: Long): Long = 1L + trust / 2L

        /** The days a request of [kind] allows. */
        fun days(kind: CityRequestKind): Long = when (kind) {
            CityRequestKind.NEW_STATION, CityRequestKind.NETWORK_RIDERS, CityRequestKind.TOURISM -> 90L
            CityRequestKind.STATION_RIDERS -> 60L
            CityRequestKind.MATERIALS -> 45L
            CityRequestKind.POPULATION -> 120L
        }

        /** `value × numerator / denominator`, rounded up. */
        fun ceiling(value: Long, numerator: Long, denominator: Long): Long =
            Math.subtractExact(Math.addExact(Math.multiplyExact(value, numerator), denominator), 1L) / denominator

        /** [dollars] dollars, at least [floor] dollars and at most [MAXIMUM_REWARD]. */
        fun reward(dollars: Long, floor: Long = 0L): Money =
            minOf(Money(Math.multiplyExact(maxOf(dollars, floor), 100L)), MAXIMUM_REWARD)

        /** Reads the requests, their amounts times [scale] (see [MoneyEngine]). */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): CityRequests {
            val members = MultiRegionJsonObject(json)
            fun requests(key: String): List<CityRequest> =
                members.optional(key)?.let { MultiRegionJson.list(it) { item -> CityRequest.fromJson(item, scale) } }.orEmpty()
            val seed = members.long("seed")
            if (seed !in 0L..UInt.MAX_VALUE.toLong()) throw MultiRegionDecodingException("\"seed\" is out of range.")
            return CityRequests(
                seed = seed.toUInt(),
                trust = members.long("trust"),
                offers = requests("offers"),
                active = requests("active"),
                results = members.optional("results")
                    ?.let { MultiRegionJson.list(it) { item -> CityRequestResult.fromJson(item, scale) } }.orEmpty(),
                owed = MoneyEngine.ifPresent(members, "owed", scale),
                paid = MoneyEngine.ifPresent(members, "paid", scale),
                bestDayTrips = members.optional("bestDayTrips")?.let(MultiRegionJson::asLong) ?: 0L,
                nextID = members.long("nextID"),
            )
        }
    }
}

// region What the requests read of a world

/** A station: its ID and point, whether it takes passengers, and its planned daily trips (`null` without demand). */
internal data class CityRequestsStation(
    val id: Long,
    val point: CityPlanPoint,
    /** iOS `allowsService(at:)`. */
    val allowsService: Boolean = true,
    val dailyTrips: Long? = null,
)

/** A line: whether it carries freight, and the stations its trains call at (iOS `hasTrainsCalling(at:)`; none without trains). */
internal data class CityRequestsLine(val isFreight: Boolean, val stationsCalled: Set<Long>)

/** A sight, for the tourism requests. */
internal data class CityRequestsSight(
    val id: Long,
    val point: CityPlanPoint,
    /** The level of its souvenir shop, 0 for none. */
    val souvenir: Int = 0,
    /** The tourists of the day before. */
    val yesterday: Long = 0L,
    /** Whether a station serves it (iOS `servingStation(at:)`). */
    val isServed: Boolean = false,
    /** iOS `touristsExpected(for:onDay:)`. */
    val expected: (day: Long) -> Long = { 0L },
)

/** The slice of a world the city's requests read and move. */
internal data class CityRequestsWorld(
    val requests: CityRequests? = null,
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val clock: GameTime = GameTime.ZERO,
    val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
    /** In the world's order. */
    val stations: List<CityRequestsStation> = emptyList(),
    val lines: List<CityRequestsLine> = emptyList(),
    /** By ascending row and then column (iOS `Land.cells`). */
    val land: List<CityLandCell> = emptyList(),
    /** The company's latest days (iOS `CompanyAccounts.days`). */
    val days: List<GameGoalDay> = emptyList(),
    /** The stations short of building materials, or `null` without freight and building materials (iOS `lastShort`). */
    val shortOfMaterials: List<Long>? = null,
    /** `null` without tourism. */
    val sights: List<CityRequestsSight>? = null,
) {
    /** iOS `GameWorld.dayIndex(of:)`, now. */
    val today: Long get() = GameTime.floorDivide(clock.seconds, GameTime.SECONDS_PER_DAY)

    fun station(id: Long): CityRequestsStation? = stations.firstOrNull { it.id == id }

    fun sight(id: Long): CityRequestsSight? = sights?.firstOrNull { it.id == id }
}

// endregion

/** What a command on the requests came to. */
internal sealed interface CityRequestsOutcome {
    data class Done(val world: CityRequestsWorld) : CityRequestsOutcome

    /** iOS `GameError.cityRequestsNotEnabled`. */
    data object NotEnabled : CityRequestsOutcome

    /** iOS `GameError.unknownCityRequest(_:)`. */
    data class UnknownRequest(val id: Long) : CityRequestsOutcome

    /** iOS `GameError.cityRequestLimitReached(limit:)`. */
    data class LimitReached(val limit: Long) : CityRequestsOutcome
}

/** The row a month's subsidies are booked as (iOS `LedgerEntry`, `monthlySubsidy`), and the day it is booked on. */
internal data class CityRequestsLedgerRow(val time: GameTime, val amount: Money, val day: Long) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to MultiRegionJson.text("monthlySubsidy"),
        "time" to time.toJson(),
        "amount" to amount.toJson(),
        "breakdown" to JsonValue.Array(
            listOf(MultiRegionJson.obj("item" to MultiRegionJson.text("subsidy"), "amount" to amount.toJson())),
        ),
    )
}

/** The world after a midnight, and the row it wrote, if any. */
internal data class CityRequestsMidnight(val world: CityRequestsWorld, val row: CityRequestsLedgerRow?)

/** A settlement with no station: its middle, and the residents and jobs round it. */
internal data class CityRequestsSettlement(val point: CityPlanPoint, val people: Long)

/** The rules of `Requests.swift`'s `GameWorld` extension, on values. */
internal object CityRequestsEngine {
    /** iOS `GameWorld.maximumAccrued`: 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** iOS `Tourism.maximumSouvenirLevel`. */
    const val MAXIMUM_SOUVENIR_LEVEL: Int = 2

    /** iOS `LandDemand.upgradesPerStation`. */
    const val UPGRADES_PER_STATION: Long = 2L

    /** The m² of floor a ton of building materials makes (iOS `Freight.floorPerTon`). */
    const val FLOOR_PER_TON: Long = 200L

    /** The longest a request in a save may allow, in days. */
    const val MAXIMUM_DAYS: Long = 360L

    /** iOS `WorldCoordinate.limit`: 2^29. */
    private const val COORDINATE_LIMIT: Long = 1L shl 29

    /** The side, in cells, of the squares the land is summed in to find a settlement: 768 m. */
    private const val SQUARE_SIDE: Int = 12

    // region Commands

    /**
     * Turns the city's requests on, drawn from [seed], or off with `null`.
     * Turning them on starts at one star of trust and draws this month's
     * offers at once; turning them off forgets them, and what was owed.
     */
    fun setCityRequests(world: CityRequestsWorld, seed: UInt?): CityRequestsWorld {
        if (seed == null) return world.copy(requests = null)
        val requests = CityRequests(seed = seed, bestDayTrips = world.days.maxOfOrNull { it.fareTrips } ?: 0L)
        val today = world.today
        return drawCityRequests(world.copy(requests = requests), month = GameCalendar.monthIndex(ofDay = today), day = today)
    }

    /** Takes on offer [id]: its days run from today. */
    fun acceptRequest(world: CityRequestsWorld, id: Long): CityRequestsOutcome {
        val requests = world.requests ?: return CityRequestsOutcome.NotEnabled
        val offer = requests.offers.firstOrNull { it.id == id } ?: return CityRequestsOutcome.UnknownRequest(id)
        if (requests.active.size >= requests.capacity) return CityRequestsOutcome.LimitReached(requests.capacity)
        val accepted = offer.copy(acceptedDay = world.today, progress = measure(world, offer))
        return CityRequestsOutcome.Done(
            world.copy(
                requests = requests.copy(
                    offers = requests.offers - offer,
                    active = (requests.active + accepted).sortedBy { it.id },
                ),
            ),
        )
    }

    /** Turns down offer [id], which goes; or gives up request [id] in hand, which fails now and costs a star. */
    fun declineRequest(world: CityRequestsWorld, id: Long): CityRequestsOutcome {
        val requests = world.requests ?: return CityRequestsOutcome.NotEnabled
        requests.offers.firstOrNull { it.id == id }?.let { offer ->
            return CityRequestsOutcome.Done(world.copy(requests = requests.copy(offers = requests.offers - offer)))
        }
        val given = requests.active.firstOrNull { it.id == id } ?: return CityRequestsOutcome.UnknownRequest(id)
        val left = requests.copy(active = requests.active - given)
            .record(CityRequestResult(request = given, succeeded = false, day = world.today))
        return CityRequestsOutcome.Done(world.copy(requests = left))
    }

    // endregion

    // region Queries

    /** The request with [id], offered or in hand. */
    fun cityRequest(world: CityRequestsWorld, id: Long): CityRequest? =
        world.requests?.let { requests -> (requests.offers + requests.active).firstOrNull { it.id == id } }

    /** Where [request] is on the map, or `null` for the whole network (or a station or sight gone). */
    fun location(world: CityRequestsWorld, request: CityRequest): CityPlanPoint? = when {
        request.point != null -> request.point
        request.station != null -> world.station(request.station)?.point
        request.attraction != null -> world.sight(request.attraction)?.point
        else -> null
    }

    /** Whether a passenger line with trains calls at station [id] and it takes passengers. */
    fun isServedStation(world: CityRequestsWorld, id: Long): Boolean =
        world.station(id)?.allowsService == true && world.lines.any { !it.isFreight && id in it.stationsCalled }

    /** The residents of the land round station [id], or `null` for no such station (iOS `landCatchment(of:)`). */
    fun residents(world: CityRequestsWorld, id: Long): Long? =
        world.station(id)?.let { station -> near(world, station.point).fold(0L) { sum, cell -> Math.addExact(sum, cell.residents) } }

    /** What [request] measures now; for the counted kinds, what it has counted. */
    fun measure(world: CityRequestsWorld, request: CityRequest): Long = when (request.kind) {
        CityRequestKind.NEW_STATION, CityRequestKind.MATERIALS, CityRequestKind.TOURISM, CityRequestKind.NETWORK_RIDERS ->
            request.progress
        CityRequestKind.STATION_RIDERS -> request.station?.let { world.station(it)?.dailyTrips } ?: 0L
        CityRequestKind.POPULATION -> request.station?.let { residents(world, it) } ?: 0L
    }

    /** The cells whose middles lie closer than 800 m to [point] (iOS `Land.forEachCell(within:of:)`). */
    private fun near(world: CityRequestsWorld, point: CityPlanPoint): List<CityLandCell> {
        val limits = -COORDINATE_LIMIT..COORDINATE_LIMIT
        if (point.x !in limits || point.y !in limits) return emptyList()
        return world.land.filter { it.column >= 0 && squaredDistance(middle(it), point) < CityRequests.REACH * CityRequests.REACH }
    }

    private fun middle(cell: CityLandCell): CityPlanPoint = CityPlanPoint(
        x = cell.column * LandValWorld.CELL_LENGTH + LandValWorld.CELL_LENGTH / 2L,
        y = cell.row * LandValWorld.CELL_LENGTH + LandValWorld.CELL_LENGTH / 2L,
    )

    private fun squaredDistance(a: CityPlanPoint, b: CityPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /** Whether the two points are within 800 m, the reach itself included. */
    private fun isWithinReach(a: CityPlanPoint, b: CityPlanPoint): Boolean =
        squaredDistance(a, b) <= CityRequests.REACH * CityRequests.REACH

    // endregion

    // region Counting

    /** With [change] made to each request in hand it is asked for. */
    private fun CityRequestsWorld.changing(change: (CityRequest) -> CityRequest): CityRequestsWorld =
        requests?.let { copy(requests = it.copy(active = it.active.map(change))) } ?: this

    /** A passenger line's train calls at [station]: it counts for each settlement's request in hand within reach. */
    fun countRequestCall(world: CityRequestsWorld, station: Long): CityRequestsWorld {
        val point = world.station(station)?.point ?: return world
        return world.changing { request ->
            if (request.kind != CityRequestKind.NEW_STATION || request.point == null || !isWithinReach(point, request.point)) {
                request
            } else {
                request.copy(callsToday = request.callsToday + (station to Math.addExact(request.callsToday[station] ?: 0L, 1L)))
            }
        }
    }

    /**
     * The company is managed again, its accounts last open on the day of
     * [lastOpened] (`null`: never). Free play has no midnight to read and
     * clear the day's calls, so calls counted before today are forgotten.
     */
    fun forgetEarlierRequestCalls(world: CityRequestsWorld, lastOpened: GameTime?): CityRequestsWorld {
        if (lastOpened != null && GameTime.floorDivide(lastOpened.seconds, GameTime.SECONDS_PER_DAY) == world.today) return world
        return world.changing { if (it.callsToday.isEmpty()) it else it.copy(callsToday = emptyMap()) }
    }

    /** [tons] of building materials were brought by rail to [station]. */
    fun countRequestMaterials(world: CityRequestsWorld, tons: Long, station: Long): CityRequestsWorld {
        if (tons <= 0L) return world
        return world.changing { request ->
            if (request.kind != CityRequestKind.MATERIALS || request.station != station) {
                request
            } else {
                request.copy(progress = minOf(Math.addExact(request.progress, tons), MAXIMUM_ACCRUED))
            }
        }
    }

    // endregion

    // region Midnight

    /**
     * Judges the requests in hand at the end of day [endingWith], then, as the
     * next day begins a month, pays what is owed (a row at [time]) and draws
     * the month's offers. Managed midnights only.
     */
    fun judgeCityRequests(world: CityRequestsWorld, endingWith: Long, time: GameTime): CityRequestsMidnight {
        var requests = world.requests ?: return CityRequestsMidnight(world, null)
        val trips = world.days.firstOrNull { it.day == endingWith }?.fareTrips ?: 0L
        val kept = mutableListOf<CityRequest>()
        for (inHand in requests.active) {
            // Taken at the minute of midnight, before it settled the day
            // before: judged from its own day.
            if (inHand.acceptedDay != null && inHand.acceptedDay > endingWith) {
                kept += inHand
                continue
            }
            val request = judged(world, inHand, trips)
            val deadline = request.deadline
            if (request.progress >= request.target) {
                requests = requests.copy(owed = requests.owed + request.reward)
                    .record(CityRequestResult(request = request, succeeded = true, day = endingWith))
            } else if (deadline != null && endingWith >= deadline) {
                requests = requests.record(CityRequestResult(request = request, succeeded = false, day = endingWith))
            } else {
                kept += request
            }
        }
        requests = requests.copy(active = kept, bestDayTrips = maxOf(requests.bestDayTrips, trips))
        val next = Math.addExact(endingWith, 1L)
        if (GameCalendar.date(ofDay = next).day != 1) return CityRequestsMidnight(world.copy(requests = requests), null)
        var row: CityRequestsLedgerRow? = null
        var economy = world.economy
        if (requests.owed > Money.ZERO) {
            row = CityRequestsLedgerRow(time = time, amount = requests.owed, day = endingWith)
            economy = economy.settled(row.amount)
            requests = requests.copy(paid = requests.paid + requests.owed, owed = Money.ZERO)
        }
        val paid = world.copy(requests = requests, economy = economy)
        return CityRequestsMidnight(drawCityRequests(paid, month = GameCalendar.monthIndex(ofDay = next), day = next), row)
    }

    /** [request] with how far it has come by the end of a day of [trips] paying passengers. */
    private fun judged(world: CityRequestsWorld, request: CityRequest, trips: Long): CityRequest = when (request.kind) {
        CityRequestKind.NEW_STATION -> request.copy(progress = request.callsToday.values.maxOrNull() ?: 0L, callsToday = emptyMap())
        CityRequestKind.NETWORK_RIDERS -> request.copy(progress = maxOf(request.progress, trips))
        CityRequestKind.TOURISM -> request.attraction?.let(world::sight)?.let { sight ->
            request.copy(progress = minOf(Math.addExact(request.progress, sight.yesterday), MAXIMUM_ACCRUED))
        } ?: request
        CityRequestKind.MATERIALS -> request
        CityRequestKind.STATION_RIDERS, CityRequestKind.POPULATION -> request.copy(progress = measure(world, request))
    }

    /**
     * Draws month [month]'s offers on day [day], replacing any left: the kinds
     * in an order hashed from the seed and the month, and of each the first
     * whose conditions hold, up to three.
     */
    fun drawCityRequests(world: CityRequestsWorld, month: Long, day: Long): CityRequestsWorld {
        val requests = world.requests ?: return world
        val draw = SeedDraw(requests.seed)
        // Stable: equal hashes keep the kinds' own order.
        val kinds = CityRequestKind.entries.sortedBy { draw.hash("requests.$month.order.${it.rawValue}") }
        val offers = mutableListOf<CityRequest>()
        var nextID = requests.nextID
        for (kind in kinds) {
            if (offers.size >= CityRequests.MAXIMUM_OFFERS) break
            offers += makeRequest(world, requests, kind, month, day, draw, nextID) ?: continue
            nextID = Math.addExact(nextID, 1L)
        }
        return world.copy(requests = requests.copy(offers = offers, nextID = nextID))
    }

    /** An offer of [kind], if its conditions hold, not for what a request in hand of the same kind already asks. */
    private fun makeRequest(
        world: CityRequestsWorld,
        requests: CityRequests,
        kind: CityRequestKind,
        month: Long,
        day: Long,
        draw: SeedDraw,
        id: Long,
    ): CityRequest? {
        val days = CityRequests.days(kind)
        val same = requests.active.filter { it.kind == kind }
        fun <T> roll(from: List<T>): T? =
            if (from.isEmpty()) null else from[draw.roll("requests.$month.${kind.rawValue}", 0L..from.size - 1L).toInt()]

        fun pick(candidates: List<Long>): Long? {
            val taken = same.mapNotNullTo(HashSet()) { it.station }
            return roll(candidates.filter { it !in taken })
        }

        fun served(): List<Long> = world.stations.map { it.id }.filter { isServedStation(world, it) }
        return when (kind) {
            CityRequestKind.NEW_STATION -> {
                val place = largestUnservedSettlement(world, avoiding = same.mapNotNull { it.point }) ?: return null
                val dollars = Math.addExact(900_000L, Math.multiplyExact(150L, place.people))
                CityRequest(
                    id = id, kind = kind, point = place.point, baseline = place.people, target = CityRequests.SETTLEMENT_CALLS,
                    reward = CityRequests.reward(dollars), days = days, offeredDay = day,
                )
            }
            CityRequestKind.STATION_RIDERS -> {
                val station = pick(served().filter { (world.station(it)?.dailyTrips ?: 0L) >= CityRequests.STATION_TRIPS_FLOOR })
                    ?: return null
                val trips = world.station(station)?.dailyTrips ?: return null
                val target = CityRequests.ceiling(trips, 14L, 10L)
                CityRequest(
                    id = id, kind = kind, station = station, baseline = trips, target = target,
                    reward = CityRequests.reward(Math.multiplyExact(120L, target - trips), floor = 600_000L),
                    days = days, offeredDay = day,
                )
            }
            CityRequestKind.NETWORK_RIDERS -> {
                val best = requests.bestDayTrips
                if (same.isNotEmpty() || best < CityRequests.NETWORK_TRIPS_FLOOR) return null
                val target = CityRequests.ceiling(best, 125L, 100L)
                CityRequest(
                    id = id, kind = kind, baseline = best, target = target,
                    reward = CityRequests.reward(Math.multiplyExact(60L, target - best), floor = 600_000L),
                    days = days, offeredDay = day,
                )
            }
            CityRequestKind.MATERIALS -> {
                val station = pick(world.shortOfMaterials.orEmpty().filter { world.station(it) != null }) ?: return null
                val tons = 7L * DAILY_MATERIALS_NEED
                CityRequest(
                    id = id, kind = kind, station = station, baseline = 0L, target = tons,
                    reward = CityRequests.reward(90L * tons, floor = 600_000L), days = days, offeredDay = day,
                )
            }
            CityRequestKind.POPULATION -> {
                val station = pick(served().filter { (residents(world, it) ?: 0L) >= CityRequests.POPULATION_FLOOR }) ?: return null
                val residents = residents(world, station) ?: return null
                val target = CityRequests.ceiling(residents, 12L, 10L)
                CityRequest(
                    id = id, kind = kind, station = station, baseline = residents, target = target,
                    reward = CityRequests.reward(Math.multiplyExact(300L, target - residents), floor = 3_000_000L),
                    days = days, offeredDay = day,
                )
            }
            CityRequestKind.TOURISM -> {
                val busy = same.mapNotNullTo(HashSet()) { it.attraction }
                // A sight served asks for a fifth more than it draws (a better
                // shop); one not yet served, three fifths of it (a station soon).
                val sight = roll(
                    world.sights.orEmpty().filter { it.id !in busy && (!it.isServed || it.souvenir < MAXIMUM_SOUVENIR_LEVEL) },
                ) ?: return null
                val expected = (day until day + days).fold(0L) { sum, on -> Math.addExact(sum, sight.expected(on)) }
                val target = maxOf(1L, CityRequests.ceiling(expected, if (sight.isServed) 1_200L else 600L, 1_000L))
                CityRequest(
                    id = id, kind = kind, attraction = sight.id, baseline = 0L, target = target,
                    reward = CityRequests.reward(Math.multiplyExact(30L, target), floor = 1_500_000L),
                    days = days, offeredDay = day,
                )
            }
        }
    }

    /** The tons [floors] new storeys of a cell take (iOS `Freight.materials(forFloors:)`). */
    private fun materials(floors: Long): Long = (floors * BuildingSaleCityBuilding.FLOOR_AREA + FLOOR_PER_TON - 1L) / FLOOR_PER_TON

    /** The building materials a growing station uses in a day at most: a new cell and its raises. */
    val DAILY_MATERIALS_NEED: Long = materials(BuildingSaleBuildingDensity.D1.floors) +
        UPGRADES_PER_STATION * materials(BuildingSaleBuildingDensity.D2.floors - BuildingSaleBuildingDensity.D1.floors)

    /**
     * The settlement with the most residents and jobs within 800 m of its
     * middle, at least 3,000, with no station within 800 m and not within
     * 800 m of a point in [avoiding]. The land is summed in squares of 12
     * cells (768 m); the twelve fullest are measured round their weighted
     * middles.
     */
    fun largestUnservedSettlement(world: CityRequestsWorld, avoiding: List<CityPlanPoint>): CityRequestsSettlement? {
        class Square(val key: Long) {
            var people = 0L
            var x = 0L
            var y = 0L
        }
        val squares = HashMap<Long, Square>()
        val cellsAcross = (world.bounds.width + LandValWorld.CELL_LENGTH - 1L) / LandValWorld.CELL_LENGTH
        val columns = cellsAcross / SQUARE_SIDE + 1L
        for (cell in world.land) {
            val people = Math.addExact(cell.residents, cell.jobs)
            if (people <= 0L) continue
            val key = (cell.row / SQUARE_SIDE) * columns + cell.column / SQUARE_SIDE
            val square = squares.getOrPut(key) { Square(key) }
            val middle = middle(cell)
            square.people = Math.addExact(square.people, people)
            square.x = Math.addExact(square.x, Math.multiplyExact(people, middle.x))
            square.y = Math.addExact(square.y, Math.multiplyExact(people, middle.y))
        }
        val fullest = squares.values.sortedWith(compareByDescending<Square> { it.people }.thenBy { it.key }).take(12)
        var best: CityRequestsSettlement? = null
        for (square in fullest) {
            val point = CityPlanPoint(x = square.x / square.people, y = square.y / square.people)
            if (world.stations.any { isWithinReach(it.point, point) } || avoiding.any { isWithinReach(it, point) }) continue
            val people = near(world, point).fold(0L) { sum, cell -> Math.addExact(sum, Math.addExact(cell.residents, cell.jobs)) }
            if (people >= CityRequests.SETTLEMENT_PEOPLE && people > (best?.people ?: 0L)) best = CityRequestsSettlement(point, people)
        }
        return best
    }

    // endregion

    // region Validation

    private fun Long.isAccrued(): Boolean = this in 0L..MAXIMUM_ACCRUED

    /** Why a save's requests break a rule, or `null` (iOS `cityRequestsProblem()`). */
    fun problem(world: CityRequestsWorld): String? {
        val requests = world.requests ?: return null
        val offers = requests.offers
        val active = requests.active
        if (requests.trust !in 0L..CityRequests.MAXIMUM_TRUST) return "The city's trust is 0 to 5 stars."
        if (offers.size > CityRequests.MAXIMUM_OFFERS || offers.distinctBy { it.kind }.size != offers.size ||
            active.size > CityRequests.capacity(CityRequests.MAXIMUM_TRUST) || requests.results.size > CityRequests.KEPT_RESULTS
        ) {
            return "The city offers at most three requests of different kinds, and keeps twenty results."
        }
        val ids = (offers + active).map { it.id }
        if (ids.toSet().size != ids.size || !ids.all { it >= 1L && it < requests.nextID } ||
            active.zipWithNext().any { (a, b) -> a.id >= b.id }
        ) {
            return "City requests are numbered once each, below the next ID."
        }
        for (request in offers + active + requests.results.map { it.request }) {
            if (!isWithinBounds(request, today = world.today)) {
                return "A city request's target, reward, days or progress are out of range."
            }
            if (!namesItsSubject(request, world.bounds)) return "A city request names what its kind asks about, and nothing else."
        }
        if (offers.any { it.acceptedDay != null } || active.any { it.acceptedDay == null }) {
            return "An offer is not accepted yet, and a request in hand is."
        }
        if (listOf(requests.owed, requests.paid).any { !it.amount.isAccrued() || it.amount % 100L != 0L } ||
            !requests.bestDayTrips.isAccrued()
        ) {
            return "The city's subsidies owed and paid are whole dollars, none negative."
        }
        return null
    }

    private fun isWithinBounds(request: CityRequest, today: Long): Boolean =
        request.target >= 1L && request.days in 1L..MAXIMUM_DAYS && request.offeredDay <= today &&
            request.reward >= Money.ZERO && request.reward <= CityRequests.MAXIMUM_REWARD && request.reward.amount % 100L == 0L &&
            request.progress.isAccrued() && request.baseline.isAccrued() && request.callsToday.values.all { it >= 0L } &&
            (request.acceptedDay == null || request.acceptedDay in request.offeredDay..today)

    private fun namesItsSubject(request: CityRequest, bounds: CatalogWorldBounds): Boolean {
        val point = request.point
        return when (request.kind) {
            CityRequestKind.NEW_STATION ->
                point != null && point.x in 0L until bounds.width && point.y in 0L until bounds.height &&
                    request.station == null && request.attraction == null
            CityRequestKind.NETWORK_RIDERS -> point == null && request.station == null && request.attraction == null
            CityRequestKind.TOURISM -> point == null && request.station == null && request.attraction != null
            CityRequestKind.STATION_RIDERS, CityRequestKind.MATERIALS, CityRequestKind.POPULATION ->
                point == null && request.station != null && request.attraction == null
        }
    }

    // endregion
}
