package io.github.a91453.railwaygame

/*
 * Decision 2138 (iOS decision 179): what each line carried, took in and cost
 * each day, for the last 30 days, and how many people got on and off at each
 * station today and yesterday. A 1:1 port of GameCore's
 * `Economy/LineAccounts.swift`.
 *
 * The company's books stay the authority: this is a breakdown of them. Every
 * amount is a share of a figure the company wrote, apportioned by the largest
 * remainder in whole dollars, so on any settled day the lines add up to the
 * company's day.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as new
 * accounts. GameCore stays the one authority for a world's accounts, and
 * nothing in the app reads this yet. Lines and stations are their IDs' raw
 * values, distances world units, amounts [Money]. Where Swift traps on
 * overflow this throws an [ArithmeticException]. Change iOS first: the tests
 * read the Swift source.
 */

/** What one line did over some span: a day of it, or the hour in progress. */
internal data class LineTally(
    /** People who got on one of its trains (a transfer counts on each line). */
    val boardings: Long = 0L,
    /** Trains that left a stop for the next. */
    val departures: Long = 0L,
    /** Distance its trains ran, in world units, empty runs included. */
    val trainDistance: Long = 0L,
    /** Of [trainDistance], the empty runs to an end of the line, in world units. */
    val deadheadDistance: Long = 0L,
    /** The fullest a train was as it left a stop, in thousandths of its rated capacity. */
    val peakLoad: Long = 0L,
    /** Its share of the fares, whole dollars in cents. */
    val fareRevenue: Money = Money.ZERO,
    val operatingCost: Money = Money.ZERO,
    val maintenanceCost: Money = Money.ZERO,
    val energyCost: Money = Money.ZERO,
    val staffCost: Money = Money.ZERO,
    /** Trips that reached their last call: what its punctuality is counted from. */
    val trips: Long = 0L,
    /** Of [trips], those more than [LineAccountsEngine.PUNCTUAL_SECONDS] late. */
    val lateTrips: Long = 0L,
) : MultiRegionEncodable {
    /** The trips on time, in thousandths of [trips], or `null` with none counted. */
    val punctualityPermille: Long?
        get() = if (trips > 0L) Math.multiplyExact(Math.subtractExact(trips, lateTrips), 1_000L) / trips else null

    val totalCost: Money get() = operatingCost + maintenanceCost + energyCost + staffCost

    /**
     * Fares less the line's own running costs: not the company's profit (no
     * interest, buildings or tax) and not the cash the day moved.
     */
    val profit: Money get() = fareRevenue - totalCost

    val isEmpty: Boolean get() = this == EMPTY

    /** The two together; the peak is the higher of them. */
    operator fun plus(other: LineTally): LineTally = LineTally(
        boardings = Math.addExact(boardings, other.boardings),
        departures = Math.addExact(departures, other.departures),
        trainDistance = Math.addExact(trainDistance, other.trainDistance),
        deadheadDistance = Math.addExact(deadheadDistance, other.deadheadDistance),
        peakLoad = maxOf(peakLoad, other.peakLoad),
        fareRevenue = fareRevenue + other.fareRevenue,
        operatingCost = operatingCost + other.operatingCost,
        maintenanceCost = maintenanceCost + other.maintenanceCost,
        energyCost = energyCost + other.energyCost,
        staffCost = staffCost + other.staffCost,
        trips = Math.addExact(trips, other.trips),
        lateTrips = Math.addExact(lateTrips, other.lateTrips),
    )

    /** Whether every figure is within bounds, and every amount whole dollars. */
    val isValid: Boolean
        get() {
            val counts = listOf(boardings, departures, trainDistance, deadheadDistance, peakLoad, trips, lateTrips)
            val money = listOf(fareRevenue, operatingCost, maintenanceCost, energyCost, staffCost)
            val limit = LineAccountsEngine.MAXIMUM_HOURLY
            return counts.all { it in 0L..limit } &&
                deadheadDistance <= trainDistance && lateTrips <= trips &&
                money.all { it.amount in 0L..limit * 100L && it.amount % 100L == 0L }
        }

    /** Every figure; `"trips"` and `"lateTrips"` only when there are trips. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "boardings" to MultiRegionJson.number(boardings),
        "departures" to MultiRegionJson.number(departures),
        "trainDistance" to MultiRegionJson.number(trainDistance),
        "deadheadDistance" to MultiRegionJson.number(deadheadDistance),
        "peakLoad" to MultiRegionJson.number(peakLoad),
        "fareRevenue" to fareRevenue.toJson(),
        "operatingCost" to operatingCost.toJson(),
        "maintenanceCost" to maintenanceCost.toJson(),
        "energyCost" to energyCost.toJson(),
        "staffCost" to staffCost.toJson(),
        "trips" to if (trips > 0L) MultiRegionJson.number(trips) else null,
        "lateTrips" to if (trips > 0L) MultiRegionJson.number(lateTrips) else null,
    )

    companion object {
        val EMPTY = LineTally()

        fun fromJson(json: JsonValue): LineTally {
            val members = MultiRegionJsonObject(json)
            // Missing is 0, but a null is refused, as Swift's `contains` and `decode` do.
            fun counted(key: String): Long = if (key in members.keys) members.long(key) else 0L
            return LineTally(
                boardings = members.long("boardings"),
                departures = members.long("departures"),
                trainDistance = members.long("trainDistance"),
                deadheadDistance = members.long("deadheadDistance"),
                peakLoad = members.long("peakLoad"),
                fareRevenue = Money.fromJson(members.value("fareRevenue")),
                operatingCost = Money.fromJson(members.value("operatingCost")),
                maintenanceCost = Money.fromJson(members.value("maintenanceCost")),
                energyCost = Money.fromJson(members.value("energyCost")),
                staffCost = Money.fromJson(members.value("staffCost")),
                trips = counted("trips"),
                lateTrips = counted("lateTrips"),
            )
        }
    }
}

/** One day of a line's records. */
internal data class LineDay(val day: Long, val tally: LineTally) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("day" to MultiRegionJson.number(day), "tally" to tally.toJson())

    companion object {
        fun fromJson(json: JsonValue): LineDay {
            val members = MultiRegionJsonObject(json)
            return LineDay(day = members.long("day"), tally = LineTally.fromJson(members.value("tally")))
        }
    }
}

/** One line's records: its last days, and the hour in progress. */
internal data class LineRecords(
    val line: Long,
    /** Ascending by day, at most [LineAccounts.KEPT_DAYS]. */
    val days: List<LineDay> = emptyList(),
    /** The hour in progress, settled into a day at the next full hour. */
    val pending: LineTally = LineTally.EMPTY,
) : MultiRegionEncodable {
    /** With [tally] added to [day], and only the last days kept. */
    fun record(tally: LineTally, day: Long): LineRecords {
        if (tally.isEmpty) return this
        if (days.any { it.day == day }) {
            return copy(days = days.map { if (it.day == day) it.copy(tally = it.tally + tally) else it })
        }
        return copy(days = (days + LineDay(day, tally)).sortedBy { it.day }.takeLast(LineAccounts.KEPT_DAYS))
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "line" to MultiRegionJson.number(line),
        "days" to MultiRegionJson.array(days),
        "pending" to pending.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): LineRecords {
            val members = MultiRegionJsonObject(json)
            return LineRecords(
                line = members.long("line"),
                days = members.list("days", LineDay::fromJson),
                pending = LineTally.fromJson(members.value("pending")),
            )
        }
    }
}

/**
 * How many got on and off at a station on a day, and how many of those who got
 * off changed there to another train.
 */
internal data class StationFlowDay(
    val station: Long,
    val day: Long,
    val boarded: Long = 0L,
    val alighted: Long = 0L,
    /**
     * Of [alighted], those who waited here for their next leg: counted again
     * in [boarded] when they board, so one person.
     */
    val transferred: Long = 0L,
) : MultiRegionEncodable {
    /** The people who passed through: those who got on or off, a change counted once. */
    val people: Long get() = Math.subtractExact(Math.addExact(boarded, alighted), transferred)

    /** `"transferred"` is left out when nobody changed. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "day" to MultiRegionJson.number(day),
        "boarded" to MultiRegionJson.number(boarded),
        "alighted" to MultiRegionJson.number(alighted),
        "transferred" to if (transferred != 0L) MultiRegionJson.number(transferred) else null,
    )

    companion object {
        fun fromJson(json: JsonValue): StationFlowDay {
            val members = MultiRegionJsonObject(json)
            return StationFlowDay(
                station = members.long("station"),
                day = members.long("day"),
                boarded = members.long("boarded"),
                alighted = members.long("alighted"),
                transferred = members.optional("transferred")?.let(MultiRegionJson::asLong) ?: 0L,
            )
        }
    }
}

/** Every line's records and the stations' flows. */
internal data class LineAccounts(
    /** Ascending by line. */
    val lines: List<LineRecords> = emptyList(),
    /** Station flows of today and yesterday, ascending by station, then day. */
    val flows: List<StationFlowDay> = emptyList(),
) : MultiRegionEncodable {
    fun records(line: Long): LineRecords? = lines.firstOrNull { it.line == line }

    /** With [line]'s records as [change] makes them, begun empty if it has none (iOS `index(of:)`). */
    fun update(line: Long, change: (LineRecords) -> LineRecords = { it }): LineAccounts = copy(
        lines = if (records(line) == null) {
            (lines + change(LineRecords(line))).sortedBy { it.line }
        } else {
            lines.map { if (it.line == line) change(it) else it }
        },
    )

    /** With [line]'s hour in progress as [change] makes it. */
    fun count(line: Long, change: (LineTally) -> LineTally): LineAccounts =
        update(line) { it.copy(pending = change(it.pending)) }

    /** With these people counted at [station] on [day], and the days before yesterday forgotten. */
    fun countFlow(station: Long, day: Long, boarded: Long = 0L, alighted: Long = 0L, transferred: Long = 0L): LineAccounts {
        val kept = flows.filter { it.day >= day - 1L }
        val limit = LineAccountsEngine.MAXIMUM_HOURLY
        return when {
            kept.any { it.station == station && it.day == day } -> copy(
                flows = kept.map { flow ->
                    if (flow.station != station || flow.day != day) return@map flow
                    val off = minOf(Math.addExact(flow.alighted, alighted), limit)
                    flow.copy(
                        boarded = minOf(Math.addExact(flow.boarded, boarded), limit),
                        alighted = off,
                        transferred = minOf(Math.addExact(flow.transferred, transferred), off),
                    )
                },
            )
            // A change is counted after the alighting it follows, so the day's
            // record is there; without it there is no one to count.
            transferred > 0L -> copy(flows = kept)
            else -> copy(
                flows = (kept + StationFlowDay(station, day, boarded = boarded, alighted = alighted))
                    .sortedWith(compareBy({ it.station }, { it.day })),
            )
        }
    }

    /** Whether every record is well formed and belongs to one of [lineIDs] and [stationIDs]. */
    fun isValid(lineIDs: Set<Long>, stationIDs: Set<Long>): Boolean {
        val limit = LineAccountsEngine.MAXIMUM_HOURLY
        val ordered = lines.zipWithNext().all { (earlier, later) -> earlier.line < later.line }
        val recordsOK = lines.all { records ->
            records.line in lineIDs && records.pending.isValid &&
                records.days.size <= KEPT_DAYS &&
                records.days.zipWithNext().all { (earlier, later) -> earlier.day < later.day } &&
                records.days.all { it.tally.isValid }
        }
        val flowsOK = flows.zipWithNext().all { (earlier, later) ->
            earlier.station < later.station || (earlier.station == later.station && earlier.day < later.day)
        } && flows.all {
            it.station in stationIDs && it.boarded in 0L..limit && it.alighted in 0L..limit &&
                it.transferred in 0L..it.alighted
        }
        return ordered && recordsOK && flowsOK
    }

    override fun toJson(): JsonValue =
        MultiRegionJson.obj("lines" to MultiRegionJson.array(lines), "stations" to MultiRegionJson.array(flows))

    companion object {
        /** Days of records kept for a line. */
        const val KEPT_DAYS: Int = 30

        fun fromJson(json: JsonValue): LineAccounts {
            val members = MultiRegionJsonObject(json)
            return LineAccounts(
                lines = members.list("lines", LineRecords::fromJson),
                flows = members.list("stations", StationFlowDay::fromJson),
            )
        }

        /**
         * [total] shared out among [weights] in proportion, by the largest
         * remainder (ties to the earlier), so the shares add up to [total]
         * exactly. All zero if there is nothing to share or no weight.
         */
        fun apportion(total: Long, weights: List<Long>): List<Long> {
            val sum = weights.fold(0L, Math::addExact)
            if (total <= 0L || sum <= 0L) return List(weights.size) { 0L }
            return requireNotNull(MultiRegionFareSettlementEngine.largestRemainderSplit(total, weights)) {
                "A weight is never below zero."
            }
        }
    }
}

/** What a settlement reads of one line (iOS `GameWorld.LineAssets`). */
internal data class LineAccountsAssets(
    val line: Long,
    /** The stations it calls at, once each. */
    val stations: Long,
    /** In world units. */
    val routeLength: Long,
    /** What its trains weigh in running costs, in thousandths of a standard train. */
    val trainWeight: Long,
)

/** One leg of a journey: the line it rides and how far apart its ends are. */
internal data class LineAccountsFareLeg(
    val line: Long,
    /** The straight line between its stations, squared, in world units; `null` when one of them is gone. */
    val squaredDistance: Long?,
)

/** A line's weight in sharing a fare. */
internal data class LineAccountsFareWeight(val line: Long, val weight: Long)

/** What sharing a fare leaves: the accounts, and what the credited line gained. */
internal data class LineAccountsFareShare(val accounts: LineAccounts?, val credited: Money)

/** How many got on and off at a station. */
internal data class LineAccountsStationCount(val boarded: Long, val alighted: Long)

/**
 * The rules of the line accounts that Swift keeps on `GameWorld`, on values.
 * Accounts that are `null` are off, and stay off: nothing is recorded.
 * `managed` says whether the company is a managed one; only that one counts.
 */
internal object LineAccountsEngine {
    /** The most any count holds (iOS `GameWorld.maximumHourly`): 2^40. */
    const val MAXIMUM_HOURLY: Long = 1L shl 40

    /** The most departures counted (iOS `GameWorld.maximumDepartures`): 2^30. */
    const val MAXIMUM_DEPARTURES: Long = 1L shl 30

    /** A trip later than this is late (iOS `GameWorld.punctualSeconds`). */
    const val PUNCTUAL_SECONDS: Long = 5L * GameTime.SECONDS_PER_MINUTE

    /** World units in a kilometre (iOS `GameWorld.unitsPerKilometre`). */
    const val UNITS_PER_KILOMETRE: Long = 64_000L

    /** What a station's staff costs a day, in New Taiwan dollars. */
    const val STATION_STAFF_DOLLARS: Long = 1_860L

    /** What every journey weighs, for each rider. */
    const val FARE_WEIGHT_SCALE: Long = 1_000_000L

    /**
     * The accounts turned on or off: on begins them empty, or leaves them as
     * they are; off drops them (and in GameCore the trip log kept with them).
     */
    fun setEnabled(accounts: LineAccounts?, enabled: Boolean): LineAccounts? =
        if (enabled) accounts ?: LineAccounts() else null

    // region Queries

    /** The day of the game [time] is in. */
    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /**
     * The last days of [line], oldest first, up to the day in progress: empty
     * without the accounts, or for a line with no records.
     */
    fun lineDays(accounts: LineAccounts?, line: Long): List<LineDay> = accounts?.records(line)?.days.orEmpty()

    /** What [line] did on the day before [now]'s, or `null` if it has no record of it. */
    fun lineYesterday(accounts: LineAccounts?, line: Long, now: GameTime): LineTally? {
        val yesterday = dayIndex(now) - 1L
        return lineDays(accounts, line).firstOrNull { it.day == yesterday }?.tally
    }

    /** How many got on and off at [station] yesterday. */
    fun stationFlowYesterday(accounts: LineAccounts?, station: Long, now: GameTime): LineAccountsStationCount {
        val flow = stationFlow(accounts, station, dayIndex(now) - 1L) ?: return LineAccountsStationCount(0L, 0L)
        return LineAccountsStationCount(flow.boarded, flow.alighted)
    }

    /** What got on, off and changed at [station] on [day], if the day is still kept (today and yesterday). */
    fun stationFlow(accounts: LineAccounts?, station: Long, day: Long): StationFlowDay? =
        accounts?.flows?.firstOrNull { it.station == station && it.day == day }

    // endregion

    // region Recording

    /** [count] got on at [station], a train of [line], or of none. */
    fun countBoarding(
        accounts: LineAccounts?,
        managed: Boolean,
        count: Long,
        line: Long?,
        station: Long,
        now: GameTime,
    ): LineAccounts? {
        if (accounts == null || !managed || count <= 0L) return accounts
        val counted = if (line == null) accounts else accounts.count(line) { it.copy(boardings = capped(it.boardings, count)) }
        return counted.countFlow(station, dayIndex(now), boarded = count)
    }

    fun countAlighting(accounts: LineAccounts?, managed: Boolean, count: Long, station: Long, now: GameTime): LineAccounts? {
        if (accounts == null || !managed || count <= 0L) return accounts
        return accounts.countFlow(station, dayIndex(now), alighted = count)
    }

    /**
     * [count] who got off at [station] wait there for their next train:
     * counted once, though they board again.
     */
    fun countTransfer(accounts: LineAccounts?, managed: Boolean, count: Long, station: Long, now: GameTime): LineAccounts? {
        if (accounts == null || !managed || count <= 0L) return accounts
        return accounts.countFlow(station, dayIndex(now), transferred = count)
    }

    /** A train of [line] with [passengers] aboard left a stop for the next, [distance] away. */
    fun countDeparture(
        accounts: LineAccounts?,
        managed: Boolean,
        line: Long,
        distance: Long,
        passengers: Long,
        seats: Long,
    ): LineAccounts? {
        if (accounts == null || !managed) return accounts
        return accounts.count(line) {
            it.copy(
                departures = capped(it.departures, 1L, MAXIMUM_DEPARTURES),
                trainDistance = capped(it.trainDistance, distance),
                peakLoad = if (seats > 0L) {
                    maxOf(it.peakLoad, minOf(Math.multiplyExact(1_000L, passengers) / seats, MAXIMUM_HOURLY))
                } else {
                    it.peakLoad
                },
            )
        }
    }

    /**
     * A trip of [line] reached its last call [late] seconds after its
     * scheduled arrival (negative when early).
     */
    fun countTrip(accounts: LineAccounts?, managed: Boolean, line: Long, late: Long): LineAccounts? {
        if (accounts == null || !managed) return accounts
        return accounts.count(line) {
            val trips = capped(it.trips, 1L)
            it.copy(trips = trips, lateTrips = if (late > PUNCTUAL_SECONDS) capped(it.lateTrips, 1L, trips) else it.lateTrips)
        }
    }

    /** Of the distance a train of [line] runs, [distance] is an empty run to an end of it. */
    fun countDeadhead(accounts: LineAccounts?, managed: Boolean, distance: Long, line: Long): LineAccounts? {
        if (accounts == null || !managed) return accounts
        return accounts.count(line) {
            it.copy(deadheadDistance = capped(it.deadheadDistance, distance, capped(it.trainDistance, distance)))
        }
    }

    /**
     * [fare] just charged for boarders whose journeys ride the lines of
     * [weights], one entry a line: shared among them. Answers too what line
     * [credited] was given of it, exactly what its accounts gained.
     */
    fun shareFare(
        accounts: LineAccounts?,
        managed: Boolean,
        fare: Money,
        weights: List<LineAccountsFareWeight>,
        credited: Long? = null,
    ): LineAccountsFareShare {
        if (accounts == null || !managed || fare <= Money.ZERO || weights.isEmpty()) {
            return LineAccountsFareShare(accounts, Money.ZERO)
        }
        val ordered = weights.sortedBy { it.line }
        val shares = LineAccounts.apportion(fare.amount / 100L, ordered.map { it.weight })
        var book: LineAccounts = accounts
        var given = Money.ZERO
        for ((entry, share) in ordered.zip(shares)) {
            if (share <= 0L) continue
            book = book.count(entry.line) {
                val revenue = Money(capped(it.fareRevenue.amount, Math.multiplyExact(share, 100L), MAXIMUM_HOURLY / 100L * 100L))
                if (entry.line == credited) given = revenue - it.fareRevenue
                it.copy(fareRevenue = revenue)
            }
        }
        return LineAccountsFareShare(book, given)
    }

    /**
     * The weights that share a journey's fare among its [legs]' lines: each
     * leg's straight-line length, scaled so that every journey weighs the
     * same, times [count] riders; the one line's alone without a journey of
     * more than one leg ([line], the boarded train's, without a journey).
     * Ascending by line; Swift answers them in no order, and sharing sorts.
     */
    fun fareWeights(legs: List<LineAccountsFareLeg>?, line: Long?, count: Long): List<LineAccountsFareWeight> {
        if (legs == null || legs.size <= 1) {
            val only = legs?.firstOrNull()?.line ?: line ?: return emptyList()
            return listOf(LineAccountsFareWeight(only, Math.multiplyExact(count, FARE_WEIGHT_SCALE)))
        }
        val lengths = legs.map { leg ->
            val squared = leg.squaredDistance ?: 1L
            require(squared >= 0L) { "A squared distance is never below zero." }
            maxOf(1L, Map3DStationWalkEngine.isqrt(squared))
        }
        val total = lengths.fold(0L, Math::addExact)
        val byLine = sortedMapOf<Long, Long>()
        for ((leg, length) in legs.zip(lengths)) {
            val weight = Math.multiplyExact(count, Math.multiplyExact(FARE_WEIGHT_SCALE, length) / total)
            byLine[leg.line] = Math.addExact(byLine[leg.line] ?: 0L, weight)
        }
        return byLine.filterValues { it > 0L }.map { (id, weight) -> LineAccountsFareWeight(id, weight) }
    }

    // endregion

    // region Settling

    /**
     * An hour of [day] is settled: the pending counts of each line of [owned]
     * join the day, with its share of the hour's [operating] and
     * [maintenance] cost.
     */
    fun settleHour(
        accounts: LineAccounts?,
        day: Long,
        owned: List<LineAccountsAssets>,
        operating: Money,
        maintenance: Money,
    ): LineAccounts? {
        if (accounts == null) return null
        val km = UNITS_PER_KILOMETRE
        val pendings = owned.map { accounts.records(it.line)?.pending ?: LineTally.EMPTY }
        // 75·departures + 18·stations + 42·train-km.
        val operatingShares = LineAccounts.apportion(
            operating.amount / 100L,
            owned.zip(pendings) { entry, tally ->
                sum(times(sum(times(75L, tally.departures), times(18L, entry.stations)), km), times(42L, tally.trainDistance))
            },
        )
        // 12·route-km + 9·train-km + 8·trains, the trains in thousandths.
        val maintenanceShares = LineAccounts.apportion(
            maintenance.amount / 100L,
            owned.zip(pendings) { entry, tally ->
                sum(
                    times(sum(times(12L, entry.routeLength), times(9L, tally.trainDistance)), 1_000L),
                    times(times(8L, entry.trainWeight), km),
                )
            },
        )
        return owned.foldIndexed(accounts) { index, book, entry ->
            val tally = pendings[index].copy(
                operatingCost = dollars(operatingShares[index]),
                maintenanceCost = dollars(maintenanceShares[index]),
            )
            book.update(entry.line) { it.copy(pending = LineTally.EMPTY).record(tally, day) }
        }
    }

    /**
     * [day] is settled: each line of [owned]'s share of the day's energy and
     * of its [trainStaff], and its own stations' staff at the world's [rules].
     */
    fun settleDay(
        accounts: LineAccounts?,
        day: Long,
        owned: List<LineAccountsAssets>,
        routeEnergy: Money,
        trainEnergy: Money,
        trainStaff: Money,
        rules: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    ): LineAccounts? {
        if (accounts == null) return null
        val weights = owned.map { it.trainWeight }
        val routeShares = LineAccounts.apportion(routeEnergy.amount / 100L, owned.map { it.routeLength })
        val trainShares = LineAccounts.apportion(trainEnergy.amount / 100L, weights)
        val staffShares = LineAccounts.apportion(trainStaff.amount / 100L, weights)
        return owned.foldIndexed(accounts) { index, book, entry ->
            val tally = LineTally(
                energyCost = dollars(sum(routeShares[index], trainShares[index])),
                staffCost = rules.otherCost(dollars(times(STATION_STAFF_DOLLARS, entry.stations))) + dollars(staffShares[index]),
            )
            book.update(entry.line) { it.record(tally, day) }
        }
    }

    /** [line]'s [day] books [fee], its share of its monthly fee, as upkeep. */
    fun recordFee(accounts: LineAccounts?, fee: Money, line: Long, day: Long): LineAccounts? =
        accounts?.update(line) { it.record(LineTally(maintenanceCost = fee), day) }

    /** Without the records of [line]: it is gone. */
    fun removeLine(accounts: LineAccounts?, line: Long): LineAccounts? =
        accounts?.copy(lines = accounts.lines.filterNot { it.line == line })

    /** Without how many got on and off at [station]: it is gone. */
    fun removeStation(accounts: LineAccounts?, station: Long): LineAccounts? =
        accounts?.copy(flows = accounts.flows.filterNot { it.station == station })

    // endregion

    private fun capped(value: Long, more: Long, limit: Long = MAXIMUM_HOURLY): Long = minOf(Math.addExact(value, more), limit)

    private fun sum(a: Long, b: Long): Long = Math.addExact(a, b)

    private fun times(a: Long, b: Long): Long = Math.multiplyExact(a, b)

    private fun dollars(whole: Long): Money = Money(Math.multiplyExact(whole, 100L))
}
