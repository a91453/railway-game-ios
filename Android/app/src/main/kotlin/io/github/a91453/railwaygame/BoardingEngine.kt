package io.github.a91453.railwaygame

/*
 * Decision 2187 (iOS decisions 35, 39, 49, 133, 155, 172, 255 and 912):
 * boarding, alighting and capacity, a 1:1 port of GameCore's
 * `Passenger/Boarding.swift`. A train at a stop first lets off those who ride
 * there, then takes on those waiting for its line and direction whose
 * destination it calls at before it next turns round, the farthest first, up to
 * its room; those a full train leaves behind are counted as refused.
 *
 * Everything is nested in [BoardingEngine], so the package gains one name. The
 * waiting are decision 2177's [StationPassengers], their journeys decision
 * 2157's [PaxJourney], and the fares and the counts go through
 * [OperationsEngine] and [LineAccountsEngine].
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place
 * comes back as a new value. GameCore stays the one authority for a world, and
 * nothing in the app reads this yet. What Swift asks of the network (whether a
 * leg is served, how long a change or a walk takes) is asked of [World]; what
 * it counts for other files (requests, contracts, the buses' riders, the trip
 * log) comes back as [Event]s, in Swift's order. IDs are their raw values.
 * Where Swift traps this throws. Change iOS first: the tests read the Swift
 * source.
 */

/** The rules of who rides a train. */
internal object BoardingEngine {
    /** How many passengers a standard car is rated for (iOS `Train.ratedCapacityPerCar`). */
    const val RATED_CAPACITY_PER_CAR: Long = 320L

    /** How many a car takes at most: its rated capacity x 1.1 (iOS `Train.capacityPerCar`). */
    const val CAPACITY_PER_CAR: Long = 352L

    /** The least time a change of trains takes, seconds (iOS `PassengerTransferRules.minimumChangeSeconds`). */
    const val MINIMUM_CHANGE_SECONDS: Long = PlatTransferRules.MINIMUM_CHANGE_SECONDS

    // region Values

    /** Passengers riding a train together: from the same station to the same destination (iOS `RidingGroup`). */
    data class RidingGroup(
        /** The original station, whose ledger counts the full journey. */
        val origin: Long,
        val destination: Long,
        /** How many, at least 1. */
        val count: Long,
        /** The chosen route, later rides included; `null` for a direct-trip passenger from an older save. */
        val journey: PaxJourney? = null,
    ) : MultiRegionEncodable {
        internal fun ridesAs(origin: Long, destination: Long, journey: PaxJourney?): Boolean =
            this.origin == origin && this.destination == destination && this.journey == journey

        /** Whether it is listed after riders from [origin] to [destination]. */
        internal fun isAfter(origin: Long, destination: Long): Boolean =
            this.origin > origin || (this.origin == origin && this.destination > destination)

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "origin" to MultiRegionJson.number(origin),
            "destination" to MultiRegionJson.number(destination),
            "count" to MultiRegionJson.number(count),
            "journey" to journey?.toJson(),
        )

        companion object {
            /** Reads a group; refuses a count no train holds and a group riding to where it came from. */
            fun fromJson(json: JsonValue): RidingGroup {
                val members = MultiRegionJsonObject(json)
                val group = RidingGroup(
                    origin = members.long("origin"),
                    destination = members.long("destination"),
                    count = members.long("count"),
                    journey = members.optional("journey")?.let(PaxJourney::fromJson),
                )
                if (group.count !in 1L..AssetsEngine.MAXIMUM_CARS * CAPACITY_PER_CAR) {
                    throw MultiRegionDecodingException("A riding group has 1 to a full train's passengers.")
                }
                val journey = group.journey
                if (group.origin == group.destination && journey == null) {
                    throw MultiRegionDecodingException("A riding group rides to another station.")
                }
                if (journey != null && (journey.origin != group.origin || journey.leg.to != group.destination)) {
                    throw MultiRegionDecodingException("A riding group's current journey leg must match its train destination.")
                }
                return group
            }
        }
    }

    /** Everyone riding one train (iOS `TrainRiders`). */
    data class TrainRiders(
        val train: Long,
        /** By ascending origin and then destination, at most one for each pair and journey, never empty in a world. */
        val groups: List<RidingGroup>,
    ) : MultiRegionEncodable {
        /** How many ride the train. */
        val count: Long get() = groups.total { it.count }

        /** With [count] more from [origin] to [destination], the groups kept in order. */
        fun adding(count: Long, origin: Long, destination: Long, journey: PaxJourney? = null): TrainRiders {
            val index = groups.indexOfFirst { it.ridesAs(origin, destination, journey) }
            val next = groups.toMutableList()
            if (index >= 0) {
                next[index] = next[index].copy(count = Math.addExact(next[index].count, count))
            } else {
                next.addBefore(RidingGroup(origin, destination, count, journey)) { it.isAfter(origin, destination) }
            }
            return copy(groups = next)
        }

        override fun toJson(): JsonValue =
            MultiRegionJson.obj("train" to MultiRegionJson.number(train), "groups" to MultiRegionJson.array(groups))

        companion object {
            /** Reads a train's riders; refuses none, and groups out of order or twice. */
            fun fromJson(json: JsonValue): TrainRiders {
                val members = MultiRegionJsonObject(json)
                val riders = TrainRiders(members.long("train"), members.list("groups", RidingGroup::fromJson))
                if (riders.groups.isEmpty()) throw MultiRegionDecodingException("A train without riders is not saved.")
                val inOrder = riders.groups.zipWithNext().all { (a, b) ->
                    b.isAfter(a.origin, a.destination) || (a.origin == b.origin && a.destination == b.destination && a.journey != b.journey)
                }
                if (!inOrder) {
                    throw MultiRegionDecodingException("Riding groups must be ordered by origin and destination, without duplicate journeys.")
                }
                if (riders.groups.distinctBy { it.copy(count = 1L) }.size != riders.groups.size) {
                    throw MultiRegionDecodingException("A train must not repeat a riding journey.")
                }
                return riders
            }
        }
    }

    /** A call of a train's timetable, as boarding reads it (iOS `ScheduledStop`). */
    data class Call(val station: Long, val reverses: Boolean = false)

    /** A train, as boarding reads it. */
    data class Train(
        val id: Long,
        val timetable: List<Call>,
        /** What its service is doing; `null` when it runs none. */
        val execution: ServiceDwellExecution? = null,
        /** What it is rated for and what it takes at most. */
        val ratedCapacity: Long,
        val capacity: Long,
        val isDeadheading: Boolean = false,
        val fareClass: Long = OperationsEngine.STANDARD_FARE_CLASS,
        /** What its type costs to run, in thousandths (iOS `RollingStock.pricing(of:).operatingPermille`). */
        val operatingPermille: Long = 1_000L,
    )

    /** A line, as boarding reads it. */
    data class Line(
        val id: Long,
        val stops: List<Long>,
        /** The trains of its own service, in its order, and then of each pattern. */
        val trains: List<Long> = emptyList(),
        val patterns: List<List<Long>> = emptyList(),
        val isRing: Boolean = false,
        val isFreight: Boolean = false,
        /** Whether it runs a timetable rather than a headway (iOS `hasRuns`). */
        val hasRuns: Boolean = false,
        /** Whether it pays the high-speed fare (decision 168), or the state track's (decision 828). */
        val isHighSpeed: Boolean = false,
        val isStateTrack: Boolean = false,
    ) {
        internal fun runs(train: Long): Boolean = train in trains || patterns.any { train in it }

        /** The index of [station] among the stops, if it is a stop exactly once. */
        internal fun uniqueStop(station: Long): Int? = stops.indices.singleOrNull { stops[it] == station }
    }

    /** A station, as boarding reads it. */
    data class Station(
        val id: Long,
        /** Whether anyone may get on or off here (iOS `StationOperationMode.allowsService`). */
        val allowsService: Boolean = true,
        /** How many may wait here (iOS `stationCapacity(of:)`). */
        val capacity: Long = StationPassengers.CAPACITY,
    )

    /** The part of a `GameWorld` boarding reads and changes. */
    data class World(
        /** By ascending station and by ascending train. */
        val passengers: List<StationPassengers> = emptyList(),
        val riders: List<TrainRiders> = emptyList(),
        val trains: List<Train> = emptyList(),
        val lines: List<Line> = emptyList(),
        val stations: List<Station> = emptyList(),
        /** The clock, the accounts, the lines' accounts, the fares and where the stations stand. */
        val operations: OperationsWorld = OperationsWorld(),
        /** Trips that start anywhere on a line (decision 172). */
        val flexDispatch: Boolean = false,
        /** Whether settlements ask for things (iOS `cityRequests != nil`). */
        val hasCityRequests: Boolean = false,
        /** Whether a later ride can still be taken (iOS `isServed(_:memo:)`). */
        val isServed: (PaxJourneyLeg) -> Boolean = { true },
        /** The least time from a ride to the next at one station (iOS `platformChange(from:to:).minimumSeconds`). */
        val platformChangeSeconds: (ridden: PaxJourneyLeg, next: PaxJourneyLeg) -> Long = { _, _ -> MINIMUM_CHANGE_SECONDS },
        /** The walk from a station to another (iOS `walkingTransfer(from:to:)?.seconds`), or `null` when there is none. */
        val walkSeconds: (from: Long, to: Long) -> Long? = { _, _ -> null },
    ) {
        fun train(id: Long): Train? = trains.firstOrNull { it.id == id }

        fun line(id: Long): Line? = lines.firstOrNull { it.id == id }

        fun station(id: Long): Station? = stations.firstOrNull { it.id == id }

        /** The line train [id] is assigned to. */
        internal fun lineOf(id: Long): Line? = lines.firstOrNull { it.runs(id) }

        /** The index of the pattern train [id] is assigned to; `null` on a line's own service. */
        internal fun patternOf(id: Long): Long? =
            lines.firstNotNullOfOrNull { line -> line.patterns.indexOfFirst { id in it }.takeIf { it >= 0 } }?.toLong()

        /** Whether a journey may go on from [previous] to [next]: from the same station, or by a walk. */
        internal fun connects(previous: PaxJourneyLeg, next: PaxJourneyLeg): Boolean =
            previous.to == next.from || walkSeconds(previous.to, next.from) != null

        internal fun connects(journey: PaxJourney): Boolean =
            journey.legs.drop(journey.current).zipWithNext().all { (a, b) -> connects(a, b) }
    }

    /** What boarding tells the rules of other files, which count it if they have anything to count. */
    sealed interface Event {
        /** An empty run of [distance] (iOS `countDeadhead(_:of:)`); the lines' accounts have it already. */
        data class Deadhead(val train: Long, val distance: Long) : Event

        /** A passenger train left [station] for its next stop (iOS `countRequestCall(at:)`). */
        data class RequestCall(val station: Long) : Event

        /** The same for the government's contracts (iOS `countContractDeparture(of:from:on:)`). */
        data class ContractDeparture(val train: Long, val stop: Int, val line: Long) : Event

        /** [count] set out from [station] or ended their journey there (iOS `countBusRiders`, `countCablewayRiders`, `countFerryRiders`). */
        data class FeederRiders(val count: Long, val station: Long) : Event

        /** A train's trip took on [boarded], and its line was given [fare] of what they paid (iOS `creditTrip(of:fare:boarded:)`). */
        data class TripCredit(val train: Long, val fare: Money, val boarded: Long) : Event
    }

    /** The world after a train called, how many it exchanged (the larger of those off and on, or tons), and what to tell others. */
    data class Outcome(val world: World, val moved: Long = 0L, val events: List<Event> = emptyList())

    // endregion

    // region Queries

    /** The passengers riding train [id], by ascending origin and then destination. */
    fun riders(world: World, id: Long): List<RidingGroup> = world.riders.firstOrNull { it.train == id }?.groups.orEmpty()

    /** How many passengers ride train [id]. */
    fun riderCount(world: World, id: Long): Long = world.riders.firstOrNull { it.train == id }?.count ?: 0L

    /** The timetable entries [train] calls at after leaving [stop], up to and including the end of its direction. */
    fun callsAhead(world: World, train: Train, stop: Int): IntRange = closed(stop + 1, directionEnd(world, train, stop + 1))

    /**
     * The entry at or after [stop] where the passengers' direction of [train]
     * ends: a run's last entry; on a line that is no ring, the round trip's far
     * end and then its last entry; for any other train the first entry where it
     * turns round, or its last.
     */
    fun directionEnd(world: World, train: Train, stop: Int): Int {
        val last = train.timetable.size - 1
        val line = world.lineOf(train.id)
        if (line != null && line.hasRuns) return last
        if (line != null && !line.isRing) {
            val farEnd = last / 2
            return if (stop <= farEnd) farEnd else last
        }
        return closed(stop, last).firstOrNull { train.timetable[it].reverses } ?: last
    }

    /** Swift's `first...last`, which traps when it runs backwards. */
    private fun closed(first: Int, last: Int): IntRange {
        require(first <= last) { "A range runs forwards." }
        return first..last
    }

    /** The timetable entries [train]'s riders may still ride to; `null` for a train running no service. */
    private fun riderReach(world: World, train: Train): IntRange? = when (val execution = train.execution) {
        is ServiceDwellExecution.WaitingAtStop ->
            closed(execution.stop, directionEnd(world, train, minOf(execution.stop + 1, train.timetable.size - 1)))
        is ServiceDwellExecution.TravellingToStop -> closed(execution.stop, directionEnd(world, train, execution.stop))
        null -> null
    }

    // endregion

    // region Commands

    /**
     * Train [id] has just left stop [stop] of its service: if it is full it
     * counts those it leaves behind as refused, and a line's train counts its
     * departure. [distance] is how far it runs to its next call, in world units;
     * `null` when its service ends here instead.
     */
    fun serve(world: World, id: Long, stop: Int, distance: Long?): Outcome = Working(world).run {
        serve(id, stop, distance)
        outcome(0L)
    }

    /**
     * The exchange of train [index] at stop [stop] of its timetable, as its
     * doors finish opening: those riding here get off, and so does anyone still
     * on board where its direction or its service ends; then, unless it is the
     * last stop, it takes on passengers. [cargo] is what a freight line's train
     * exchanged ([FreightEngine.exchangeCargo]), and then its riders of an older
     * save leave it.
     */
    fun exchangePassengers(world: World, index: Int, stop: Int, cargo: Long? = null): Outcome = Working(world).run {
        outcome(exchange(world.trains[index], stop, cargo))
    }

    /** [train], waiting at stop [stop] with its doors open, takes on the passengers it may. */
    fun boardPassengers(world: World, train: Train, stop: Int): Outcome = Working(world).run { outcome(board(train, stop)) }

    /** Every rider of train [id] leaves it, abandoned: its service ended before it reached their destinations. */
    fun abandonRiders(world: World, id: Long): World = Working(world).run {
        abandonRiders(id)
        world()
    }

    /** After a command that can move where a running train's direction ends: riders going beyond the new end leave it, abandoned. */
    fun abandonStrandedRiders(world: World): World = Working(world).run {
        abandonStrandedRiders()
        world()
    }

    // endregion

    // region Validation

    /** Why the riders break a rule, or `null`. */
    fun riderProblem(world: World): String? {
        if (!world.riders.zipWithNext().all { (a, b) -> a.train < b.train }) {
            return "Riders must be listed once for each train, by ascending train."
        }
        val riding = HashMap<Long, Long>()
        for (entry in world.riders) {
            val id = entry.train
            val train = world.train(id)
            val ahead = train?.let { riderReach(world, it) } ?: return "Passengers ride train $id, which runs no service."
            if (entry.count > train.capacity) return "More passengers ride train $id than it takes."
            for (group in entry.groups) {
                if (world.passengers.none { it.station == group.origin }) {
                    return "Passengers ride train $id from station ${group.origin}, which released none."
                }
                if (ahead.none { train.timetable[it].station == group.destination }) {
                    return "Passengers ride train $id to a station it does not call at before it turns round."
                }
                if (group.journey != null && !world.connects(group.journey)) {
                    return "Passengers ride train $id on a journey whose next ride starts out of walking reach."
                }
                riding.merge(group.origin, group.count, Math::addExact)
            }
        }
        val waiting = HashMap<Long, Long>()
        for (record in world.passengers) {
            for (group in record.waiting) waiting.merge(group.journey?.origin ?: record.station, group.count, Math::addExact)
        }
        for (record in world.passengers) {
            val unaccounted = listOf(record.arrived, record.overflowed, record.abandoned, record.gaveUp).fold(record.released, Math::subtractExact)
            if (unaccounted != Math.addExact(waiting[record.station] ?: 0L, riding[record.station] ?: 0L)) {
                return "Station ${record.station}'s passengers do not add up to those it released."
            }
        }
        return null
    }

    // endregion

    // region Working

    private inline fun <T> List<T>.total(value: (T) -> Long): Long = fold(0L) { sum, item -> Math.addExact(sum, value(item)) }

    /** Puts [item] before the first that comes after it, or at the end. */
    private inline fun <T> MutableList<T>.addBefore(item: T, isAfter: (T) -> Boolean): Int {
        val at = indexOfFirst(isAfter).takeIf { it >= 0 } ?: size
        add(at, item)
        return at
    }

    /** Boarders who pay their fare together: to one destination, on a journey that rides a high-speed or a state-track line or not. */
    private data class FarePayers(val destination: Long, val highSpeed: Boolean, val stateTrack: Boolean) : Comparable<FarePayers> {
        override fun compareTo(other: FarePayers): Int = compareValuesBy(this, other, { it.destination }, { it.highSpeed }, { it.stateTrack })
    }

    /** The record of the station a train calls at, and the groups waiting there it may take on, in boarding order. */
    private class BoardingPlan(val record: Int, val eligible: List<Int>)

    /** A world being changed, as Swift's `mutating` functions change it; what it started from stays as it was. */
    private class Working(private val base: World) {
        private val passengers = base.passengers.toMutableList()
        private val riders = base.riders.toMutableList()
        private var operations = base.operations
        private val events = ArrayList<Event>()

        private val now: GameTime get() = operations.clock
        private val isManaged: Boolean get() = operations.accounts.mode == EconomyMode.MANAGEMENT

        fun world(): World = base.copy(passengers = passengers.toList(), riders = riders.toList(), operations = operations)

        fun outcome(moved: Long): Outcome = Outcome(world(), moved, events.toList())

        private fun countRiding(train: Long): Long = riders.firstOrNull { it.train == train }?.count ?: 0L

        private fun setRiders(slot: Int, groups: List<RidingGroup>) {
            if (groups.isEmpty()) riders.removeAt(slot) else riders[slot] = riders[slot].copy(groups = groups)
        }

        /** The index of [station]'s record, which every rider's origin has. */
        private fun recordOf(station: Long): Int =
            passengers.indexOfFirst { it.station == station }.also { check(it >= 0) { "Station $station has no passenger record." } }

        private fun abandon(count: Long, origin: Long) {
            val at = recordOf(origin)
            passengers[at] = passengers[at].with(abandoned = Math.addExact(passengers[at].abandoned, count))
        }

        private fun arrive(count: Long, origin: Long) {
            val at = recordOf(origin)
            passengers[at] = passengers[at].with(arrived = Math.addExact(passengers[at].arrived, count))
        }

        private fun account(change: (LineAccounts?) -> LineAccounts?) {
            operations = operations.copy(lineAccounts = change(operations.lineAccounts))
        }

        private fun tellFeeders(count: Long, station: Long) {
            if (count > 0L) events += Event.FeederRiders(count, station)
        }

        fun serve(id: Long, stop: Int, distance: Long?) {
            val train = base.train(id)
            val line = base.lineOf(id)
            // An empty run to a line's end is counted for its line.
            if (distance != null && train != null && train.isDeadheading && line != null) {
                account { LineAccountsEngine.countDeadhead(it, isManaged, distance, line.id) }
                events += Event.Deadhead(id, distance)
            }
            if ((passengers.isEmpty() && riders.isEmpty() && !isManaged) || train == null) return
            if (stop < train.timetable.size - 1) refuseLeftBehind(train, stop)
            if (distance == null || line == null) return
            val permille = if (operations.rollingStockEconomics) train.operatingPermille else 1_000L
            operations = OperationsEngine.countDeparture(
                operations, distance, passengers = countRiding(id), seats = train.ratedCapacity, line = line.id, operatingPermille = permille,
            )
            if (train.isDeadheading || line.isFreight) return
            if (base.hasCityRequests) events += Event.RequestCall(train.timetable[stop].station)
            if (operations.economyDepth != null) events += Event.ContractDeparture(id, stop, line.id)
        }

        fun exchange(train: Train, stop: Int, cargo: Long?): Long {
            if (cargo != null) {
                abandonRiders(train.id)
                return cargo
            }
            if (passengers.isEmpty() && riders.isEmpty()) return 0L
            val here = train.timetable[stop].station
            val isLast = stop == train.timetable.size - 1
            // Nobody gets on or off at a closed station, but nobody rides on
            // past where the train's direction ends, or past the closed
            // station they ride to, either: their trip is abandoned there.
            val isOpen = base.station(here)?.allowsService ?: false
            var alighted = 0L
            // Those whose journey ends here, and those who wait here for their next train.
            var arrived = 0L
            var changing = 0L
            val slot = riders.indexOfFirst { it.train == train.id }
            if (slot >= 0) {
                // A train turned back short no longer calls where some ride to.
                val ahead = if (isLast) emptySet() else callsAhead(base, train, stop).map { train.timetable[it].station }.toSet()
                val kept = ArrayList<RidingGroup>()
                for (group in riders[slot].groups) {
                    val isHere = group.destination == here
                    if (isHere && isOpen) {
                        val next = group.journey?.next
                        if (next != null) {
                            changing = Math.addExact(changing, enqueueTransfer(group.count, next, here, group.journey.leg))
                        } else {
                            arrive(group.count, group.origin)
                            arrived = Math.addExact(arrived, group.count)
                        }
                    } else if (isHere || isLast || stop == directionEnd(base, train, stop) || group.destination !in ahead) {
                        abandon(group.count, group.origin)
                    } else {
                        kept += group
                        continue
                    }
                    alighted = Math.addExact(alighted, group.count)
                }
                setRiders(slot, kept)
            }
            account { LineAccountsEngine.countAlighting(it, isManaged, alighted, here, now) }
            tellFeeders(arrived, here)
            account { LineAccountsEngine.countTransfer(it, isManaged, changing, here, now) }
            val boarded = if (isLast || !isOpen) 0L else board(train, stop)
            return maxOf(alighted, boarded)
        }

        /** Which way along [line], no ring, [train] goes as it leaves [stop]. */
        private fun direction(line: Line, train: Train, stop: Int): PaxJourneyDirection {
            fun way(outbound: Boolean) = if (outbound) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
            val here = train.timetable[stop].station
            val next = train.timetable[stop + 1].station
            // A run goes one way, the way its stops go along the line's.
            if (line.hasRuns && here in line.stops && next in line.stops) return way(line.stops.indexOf(here) < line.stops.indexOf(next))
            // A trip may start at the line's last stop, or at one its line has since been edited to.
            if (base.flexDispatch && !line.hasRuns) {
                val from = line.uniqueStop(here)
                val to = line.uniqueStop(next)
                if (from != null && to != null) return way(from < to)
            }
            return way(stop < (train.timetable.size - 1) / 2)
        }

        /** Which way round [ring] [train] goes, as the direction those waiting for it have: inbound the outer way. */
        private fun ringDirection(ring: Line, train: Train, stop: Int): PaxJourneyDirection {
            fun way(outer: Boolean) = if (outer) PaxJourneyDirection.INBOUND else PaxJourneyDirection.OUTBOUND
            if (ring.hasRuns) {
                // A run goes its way round, across the seam as anywhere else.
                val here = ring.stops.indexOf(train.timetable[stop].station)
                val next = ring.stops.indexOf(train.timetable[stop + 1].station)
                return way(here >= 0 && next >= 0 && next != (here + 1) % ring.stops.size)
            }
            // The lap tells by its second call, unless it starts elsewhere than at the first stop.
            if (train.timetable.size > 1 && (!base.flexDispatch || train.timetable[0].station == ring.stops[0]) && ring.stops.size > 1) {
                val second = train.timetable[1].station
                val isInner = second == ring.stops[1]
                if (isInner != (second == ring.stops.last())) return way(!isInner)
            }
            // Its place among the ring's trains; one of a pattern has none.
            val place = ring.trains.indexOf(train.id)
            return way(place >= 0 && place % 2 != 0)
        }

        private fun boardingPlan(train: Train, stop: Int): BoardingPlan? {
            if (stop >= train.timetable.size - 1 || train.isDeadheading) return null
            val line = base.lineOf(train.id) ?: return null
            if (line.isFreight) return null
            val here = train.timetable[stop].station
            val record = passengers.indexOfFirst { it.station == here }
            if (record < 0) return null
            val direction = if (line.isRing) ringDirection(line, train, stop) else direction(line, train, stop)
            val pattern = base.patternOf(train.id)
            // How far along each destination is: the first call at it.
            val reach = HashMap<Long, Int>()
            for (call in callsAhead(base, train, stop)) reach.putIfAbsent(train.timetable[call].station, call)
            val waiting = passengers[record].waiting
            val eligible = waiting.indices.filter { index ->
                val group = waiting[index]
                if (group.line != line.id || group.destination !in reach || (group.readyAt != null && group.readyAt > now)) return@filter false
                val leg = group.journey?.leg ?: return@filter line.isRing || group.direction == direction
                leg.from == here && leg.pattern == pattern && group.direction == direction
            }.sortedByDescending { reach.getValue(waiting[it].destination) }
            return BoardingPlan(record, eligible)
        }

        fun board(train: Train, stop: Int): Long {
            val plan = boardingPlan(train, stop)
            if (plan == null || plan.eligible.isEmpty()) return 0L
            val record = passengers[plan.record]
            val here = record.station
            var room = maxOf(0L, Math.subtractExact(train.capacity, countRiding(train.id)))
            if (room <= 0L) return 0L
            val line = base.lineOf(train.id)
            val taken = HashMap<Int, Long>()
            var boarded = 0L
            var boarding = riders.firstOrNull { it.train == train.id } ?: TrainRiders(train.id, emptyList())
            val paying = sortedMapOf<FarePayers, Long>()
            val shares = HashMap<FarePayers, MutableList<LineAccountsFareWeight>>()
            for (index in plan.eligible) {
                if (room <= 0L) break
                val group = record.waiting[index]
                val count = minOf(group.count, room)
                taken[index] = count
                room -= count
                boarded = Math.addExact(boarded, count)
                boarding = boarding.adding(count, group.journey?.origin ?: here, group.destination, group.journey)
                if (group.journey != null && group.journey.current != 0) continue
                val ridden = group.journey?.legs?.map { it.line } ?: listOf(group.line)
                val payers = FarePayers(
                    destination = group.journey?.destination ?: group.destination,
                    highSpeed = ridden.any { base.line(it)?.isHighSpeed == true },
                    stateTrack = ridden.any { base.line(it)?.isStateTrack == true },
                )
                paying.merge(payers, count, Math::addExact)
                if (operations.lineAccounts != null) {
                    val legs = group.journey?.legs?.map {
                        LineAccountsFareLeg(it.line, OperationsEngine.squaredDistance(operations, it.from, it.to))
                    }
                    shares.getOrPut(payers) { ArrayList() } += LineAccountsEngine.fareWeights(legs, line?.id, count)
                }
            }
            // Each destination's boarders pay together, rounded to whole dollars, at the class of the train they board.
            var tripFare = Money.ZERO
            for ((payers, count) in paying) {
                val charged = OperationsEngine.chargeFares(
                    operations, count, here, payers.destination, payers.highSpeed, payers.stateTrack, train.fareClass,
                )
                operations = charged.world
                val weights = shares[payers] ?: continue
                val merged = weights.groupBy { it.line }.map { (id, entries) -> LineAccountsFareWeight(id, entries.total { it.weight }) }
                val shared = LineAccountsEngine.shareFare(operations.lineAccounts, isManaged, charged.added, merged, credited = line?.id)
                account { shared.accounts }
                tripFare += shared.credited
            }
            events += Event.TripCredit(train.id, tripFare, boarded)
            account { LineAccountsEngine.countBoarding(it, isManaged, boarded, line?.id, here, now) }
            tellFeeders(paying.values.fold(0L, Math::addExact), here)
            passengers[plan.record] = record.board(taken)
            val slot = riders.indexOfFirst { it.train == train.id }
            if (slot >= 0) riders[slot] = boarding else riders.addBefore(boarding) { it.train > train.id }
            if (passengers[plan.record].isEmpty) passengers.removeAt(plan.record)
            return boarded
        }

        /**
         * [count] who got off at [alighting] after riding [ridden] wait for
         * [journey]'s leg: there, or at the station a walk away where it starts.
         * Those whose next leg is gone or out of reach, or who find no room to
         * wait, leave. Answers how many wait at [alighting] itself.
         */
        private fun enqueueTransfer(count: Long, journey: PaxJourney, alighting: Long, ridden: PaxJourneyLeg): Long {
            val leg = journey.leg
            val station = leg.from
            val seconds = if (station != alighting) {
                base.walkSeconds(alighting, station)?.let { maxOf(MINIMUM_CHANGE_SECONDS, it) }
            } else if (ridden.line == leg.line) {
                0L
            } else {
                base.platformChangeSeconds(ridden, leg)
            }
            val isTaken = seconds != null && base.line(leg.line)?.isFreight == false &&
                journey.legs.drop(journey.current).all(base.isServed) && base.connects(journey)
            // A change that ends past the end of time is as good as gone.
            val ready = if (seconds == null || !isTaken) null else now.seconds + seconds
            if (seconds == null || ready == null || ((now.seconds xor ready) and (seconds xor ready)) < 0L) {
                abandon(count, journey.origin)
                return 0L
            }
            var slot = passengers.indexOfFirst { it.station == station }
            if (slot < 0) slot = passengers.addBefore(StationPassengers(station)) { it.station > station }
            val capacity = base.station(station)?.capacity ?: StationPassengers.CAPACITY
            val admission = passengers[slot].enqueueTransfer(count, journey, now, GameTime(ready), capacity)
            passengers[slot] = admission.record
            abandon(Math.subtractExact(count, admission.admitted), journey.origin)
            return if (station == alighting) admission.admitted else 0L
        }

        /** [train], leaving stop [stop] full, counts those still waiting there that it could have taken as refused. */
        private fun refuseLeftBehind(train: Train, stop: Int) {
            if (Math.subtractExact(train.capacity, countRiding(train.id)) > 0L) return
            val plan = boardingPlan(train, stop)
            if (plan == null || plan.eligible.isEmpty()) return
            val record = passengers[plan.record]
            passengers[plan.record] = record.refuse(plan.eligible.total { record.waiting[it].count })
        }

        fun abandonRiders(id: Long) {
            val slot = riders.indexOfFirst { it.train == id }
            if (slot < 0) return
            for (group in riders[slot].groups) abandon(group.count, group.origin)
            riders.removeAt(slot)
        }

        fun abandonStrandedRiders() {
            for (slot in riders.indices.reversed()) {
                val train = base.train(riders[slot].train) ?: continue
                val ahead = riderReach(base, train) ?: continue
                // A walk on the journey's way may have gone too.
                val (kept, stranded) = riders[slot].groups.partition { group ->
                    ahead.any { train.timetable[it].station == group.destination } && (group.journey == null || base.connects(group.journey))
                }
                for (group in stranded) abandon(group.count, group.origin)
                setRiders(slot, kept)
            }
        }
    }

    // endregion
}
