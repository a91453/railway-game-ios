package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decisions 366, 542 and 1199): headway and
 * live overtake planning plus mid-leg siding / straight-track rerouting, a 1:1
 * port of `Sources/GameCore/Railway/HeadwayOvertake.swift` over plain values.
 *
 * When a faster service behind would catch a slower one along a shared corridor
 * within 25 km, the slower service stands aside at the last usable siding
 * before the catch point (or else the first within 25 km after it), releasing
 * 30 seconds after the faster train passes and held at most 300 seconds past
 * scheduled departure. Trains already travelling toward an overtake station
 * can turn aside into a loop ([HeadwayOvertakeEngine.standingAsideOnTheWay])
 * or return to the straight through track ([HeadwayOvertakeEngine.keepingStraightOnTheWay]).
 *
 * GameCore stays the sole authority for a running game. Whole numbers only;
 * where Swift traps on 64-bit overflow this throws [ArithmeticException].
 * Change iOS first: tests lock the Swift source.
 */

/** Kind of scheduled traffic wait (`ScheduledTrafficWait.Kind`). */
internal enum class HeadwayOvWaitKind(override val rawValue: String) : MultiRegionRawValue {
    MEET("meet"),
    OVERTAKE("overtake"),
}

/** A derived instruction to wait at a station for another service (`ScheduledTrafficWait`). */
internal data class HeadwayOvScheduledWait(
    val train: Long,
    val station: Long,
    val stop: Int,
    val cycle: Long,
    val other: Long,
    val otherStop: Int,
    val otherCycle: Long,
    val kind: HeadwayOvWaitKind,
    val departure: GameTime,
    val clearance: Long,
    val hold: Long? = null,
)

/**
 * An actual station visit recorded on a train (`TrafficVisit`, Codable).
 * Encodes keys `arrival`, `cycle`, `departure` (omitted when `null`), `station`, `stop`.
 */
internal data class HeadwayOvTrafficVisit(
    val station: Long,
    val stop: Int,
    val cycle: Long,
    val arrival: GameTime,
    val departure: GameTime? = null,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "stop" to MultiRegionJson.number(stop.toLong()),
        "cycle" to MultiRegionJson.number(cycle),
        "arrival" to MultiRegionJson.number(arrival.seconds),
        "departure" to departure?.let { MultiRegionJson.number(it.seconds) },
    )

    companion object {
        fun fromJson(value: JsonValue): HeadwayOvTrafficVisit {
            val obj = MultiRegionJsonObject(value)
            val dep = obj.optional("departure")?.let { GameTime(MultiRegionJson.asLong(it)) }
            return HeadwayOvTrafficVisit(
                station = obj.long("station"),
                stop = obj.int("stop"),
                cycle = obj.long("cycle"),
                arrival = GameTime(obj.long("arrival")),
                departure = dep,
            )
        }
    }
}

/** Execution phase of a train (`TrainExecution`). */
internal sealed interface HeadwayOvExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : HeadwayOvExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : HeadwayOvExecution
}

/** One scheduled stop in a train's timetable (`ScheduledStop`). */
internal data class HeadwayOvStop(
    val station: Long,
    val arrival: GameTime,
    val departure: GameTime,
)

/** Observed arrival/departure times on a train (`ServiceTimes`, fields read here). */
internal data class HeadwayOvTimes(
    val arrival: GameTime,
    val departure: GameTime? = null,
)

/** Position of a train's head on an edge (`TrainPosition.onEdge`). */
internal data class HeadwayOvPosition(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** Active path movement fields on a train (`TrainMovement`). */
internal data class HeadwayOvMovement(
    val edges: List<Long> = emptyList(),
    val cursor: Int = 0,
    val end: Long? = null,
) {
    val remainingEdges: List<Long>
        get() = if (edges.isEmpty()) emptyList() else edges.subList(cursor, edges.size)
}

/** A chosen scheduled path (`TrainPath`, fields read by `follow` and overtake checks). */
internal data class HeadwayOvPath(
    val traversals: List<InterlockingTraversal>,
    val end: Long? = null,
)

/** A train snapshot as read by headway overtake rules (`Train`). */
internal data class HeadwayOvTrain(
    val id: Long,
    val position: HeadwayOvPosition? = null,
    val movement: HeadwayOvMovement = HeadwayOvMovement(),
    val execution: HeadwayOvExecution? = null,
    val times: HeadwayOvTimes? = null,
    val timetable: List<HeadwayOvStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val isDeadheading: Boolean = false,
    val trafficVisits: List<HeadwayOvTrafficVisit> = emptyList(),
) {
    /** `Train.scheduledDeparture(of:cycle:)`. */
    fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
        val dep = timetable[stop].departure
        val period = timetablePeriod ?: return dep
        if (cycle <= 0L) return dep
        return GameTime(Math.addExact(dep.seconds, Math.multiplyExact(cycle, period)))
    }

    /** `Train.scheduledArrival(of:cycle:)`. */
    fun scheduledArrival(stop: Int, cycle: Long): GameTime {
        val arr = timetable[stop].arrival
        val period = timetablePeriod ?: return arr
        if (cycle <= 0L) return arr
        return GameTime(Math.addExact(arr.seconds, Math.multiplyExact(cycle, period)))
    }
}

/** A station berth (`Berth`, traversal read here). */
internal data class HeadwayOvBerth(val traversal: InterlockingTraversal)

/** One nominal station point along a traffic service (`GameWorld.TrafficPoint`). */
internal data class HeadwayOvPoint(
    val station: Long,
    val stop: Int,
    val cycle: Long,
    val arrival: Long,
    val departure: Long,
    val calls: Boolean,
    val berth: HeadwayOvBerth,
    val distance: Long,
)

/** A service in a traffic plan (`GameWorld.TrafficService`). */
internal data class HeadwayOvService(
    val train: HeadwayOvTrain,
    val points: List<HeadwayOvPoint>,
)

/** Traffic plan snapshot (`GameWorld.TrafficPlan`). */
internal data class HeadwayOvPlan(
    val services: List<HeadwayOvService> = emptyList(),
    val waits: List<HeadwayOvScheduledWait> = emptyList(),
)

/** Current progress of a service along its points (`progress(of:)`). */
internal data class HeadwayOvProgress(
    val point: Int,
    val waiting: Boolean,
    val late: Long,
)

/** Proposed overtake wait returned by `headwayOvertake`. */
internal data class HeadwayOvProposal(
    val point: Int,
    val wait: HeadwayOvScheduledWait,
    val pass: Long,
)

/** Reservation outcome (`GameWorld.Reserving`). */
internal sealed interface HeadwayOvReserving {
    data class Granted(val train: HeadwayOvTrain) : HeadwayOvReserving

    data class Held(val by: Long) : HeadwayOvReserving
}

/** Line membership as read by headway overtakes (`ServiceLine`). */
internal data class HeadwayOvLine(
    /** Service 0 trains (`line.trains`). */
    val trains: List<Long> = emptyList(),
    /** Pattern trains (`line.patterns[i].trains`). */
    val patternTrains: List<List<Long>> = emptyList(),
    /** Whether `!line.runs.isEmpty`. */
    val hasRuns: Boolean = false,
) {
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOfService(service: Int): List<Long> = if (service == 0) trains else patternTrains[service - 1]
}

/** World snapshot read by headway overtake rules (`GameWorld`). */
internal data class HeadwayOvWorld(
    val lines: List<HeadwayOvLine> = emptyList(),
    val keepLeft: Boolean = false,
    val isTrafficControlEnabled: Boolean = false,
    val blockSections: Boolean = false,
    /** Platform edge IDs of each station (`network.platforms(of:).map(\.edge)`). */
    val stationPlatforms: Map<Long, Set<Long>> = emptyMap(),
)

/** External corridor, siding, pathfinding and reservation queries. */
internal interface HeadwayOvOps {
    /** `keptStraightBerth(&plan, service: service, at: pointIndex)`. */
    fun keptStraightBerth(plan: HeadwayOvPlan, service: Int, at: Int): HeadwayOvBerth

    /** `trafficStraightBerth(service, at: pointIndex)`. */
    fun trafficStraightBerth(service: HeadwayOvService, at: Int): HeadwayOvBerth

    /** `trafficHasSiding(at: point, train: train, known: &plan.hasSiding)`. */
    fun trafficHasSiding(point: HeadwayOvPoint, train: HeadwayOvTrain): Boolean

    /** `overtakeTrackFree(&plan, service: service, at: pointIndex, departure: departure, index: index)`. */
    fun overtakeTrackFree(plan: HeadwayOvPlan, service: Int, at: Int, departure: Long): Boolean

    /** `scheduledPath(for: train, from: position, to: station, plan: plan, memo: &memo)?.path`. */
    fun scheduledPath(
        train: HeadwayOvTrain,
        from: HeadwayOvPosition,
        toStation: Long,
        plan: HeadwayOvPlan,
    ): HeadwayOvPath?

    /** `reserving(moved, following: following, memo: &memo)`. */
    fun reserving(train: HeadwayOvTrain, following: Boolean): HeadwayOvReserving
}

/** Headway and live overtake rules (decisions 366, 542 and 1199). */
internal object HeadwayOvertakeEngine {
    /** Maximum overtake wait past scheduled departure: 300 s (`GameWorld.timetabledOvertakeHold`). */
    const val TIMETABLED_OVERTAKE_HOLD: Long = 300L

    /** Overtake search window along the corridor: 25 km (`25 * 64_000` world units). */
    const val OVERTAKE_LOOKAHEAD: Long = 25L * 64_000L

    /** Release clearance after the faster train passes: 30 seconds. */
    const val OVERTAKE_CLEARANCE: Long = 30L

    /** `GameWorld.followsRealTimetable(_:)`: true iff a line with runs contains `train.id` in service 0. */
    fun followsRealTimetable(world: HeadwayOvWorld, train: HeadwayOvTrain): Boolean =
        world.lines.any { it.hasRuns && train.id in it.trains }

    /** `GameWorld.follow(_:_:)`: replaces movement edges/end and resets cursor to 0. */
    fun follow(path: HeadwayOvPath, train: HeadwayOvTrain): HeadwayOvTrain =
        train.copy(
            movement = train.movement.copy(
                edges = path.traversals.map { it.edge },
                end = path.end,
                cursor = 0,
            ),
        )

    /**
     * Decision 366 & 1199: plans headway overtakes across eligible services in
     * [plan], returning the updated plan with any new waits appended
     * (`GameWorld.planHeadwayOvertakes(_:index:)`).
     */
    fun planHeadwayOvertakes(
        world: HeadwayOvWorld,
        plan: HeadwayOvPlan,
        ops: HeadwayOvOps,
    ): HeadwayOvPlan {
        val headway = HashSet<Long>()
        for (line in world.lines) {
            for (service in 0 until line.serviceCount) {
                headway.addAll(line.trainsOfService(service))
            }
        }
        val eligible = ArrayList<Int>()
        val progresses = HashMap<Int, HeadwayOvProgress>()
        for (s in plan.services.indices) {
            val train = plan.services[s].train
            if (train.id !in headway || train.timetablePeriod != null || train.isDeadheading) continue
            val prog = progress(plan.services[s]) ?: continue
            eligible.add(s)
            progresses[s] = prog
        }
        if (eligible.size < 2) return plan
        val byStation = HashMap<Long, MutableList<Int>>()
        val realTimetable = HashMap<Int, Boolean>(eligible.size)
        for (s in eligible) {
            realTimetable[s] = followsRealTimetable(world, plan.services[s].train)
            val seen = HashSet<Long>()
            for (p in plan.services[s].points) {
                if (seen.add(p.station)) {
                    byStation.getOrPut(p.station) { ArrayList() }.add(s)
                }
            }
        }
        val proposals = ArrayList<PendingProposal>()
        for (slow in eligible) {
            val at = plan.services[slow].points[progresses.getValue(slow).point].station
            val candidates = byStation[at] ?: continue
            val slowReal = realTimetable.getValue(slow)
            for (fast in candidates) {
                if (fast == slow) continue
                val proposal = headwayOvertake(
                    world = world,
                    plan = plan,
                    slow = slow,
                    fast = fast,
                    ops = ops,
                    progresses = progresses,
                    timetabled = slowReal || realTimetable.getValue(fast),
                ) ?: continue
                // One wait at a point: for the train that comes first.
                val old = proposals.indexOfFirst { it.slow == slow && it.point == proposal.point }
                if (old >= 0) {
                    if (proposal.pass < proposals[old].pass) {
                        proposals[old] = PendingProposal(slow, proposal.point, proposal.wait, proposal.pass)
                    }
                } else {
                    proposals.add(PendingProposal(slow, proposal.point, proposal.wait, proposal.pass))
                }
            }
        }
        val waits = plan.waits.toMutableList()
        for (proposal in proposals) {
            val wait = proposal.wait
            val exists = waits.any {
                it.train == wait.train && it.station == wait.station && it.stop == wait.stop && it.cycle == wait.cycle
            }
            if (!exists) waits.add(wait)
        }
        return plan.copy(waits = waits)
    }

    /** Services eligible for headway overtake pairing (`GameWorld.headwayEligible(_:)`). */
    fun headwayEligible(world: HeadwayOvWorld, plan: HeadwayOvPlan): List<Int> {
        val headway = HashSet<Long>()
        for (line in world.lines) {
            for (service in 0 until line.serviceCount) {
                headway.addAll(line.trainsOfService(service))
            }
        }
        return plan.services.indices.filter { s ->
            val train = plan.services[s].train
            train.id in headway && train.timetablePeriod == null && !train.isDeadheading && progress(plan.services[s]) != null
        }
    }

    /** Current progress of [service] along its traffic points (`GameWorld.progress(of:)`). */
    fun progress(service: HeadwayOvService): HeadwayOvProgress? {
        val train = service.train
        val execution = train.execution ?: return null
        val times = train.times ?: return null
        return when (execution) {
            is HeadwayOvExecution.WaitingAtStop -> {
                val point = service.points.indexOfFirst { it.calls && it.stop == execution.stop && it.cycle == execution.cycle }
                if (point < 0) return null
                val late = maxOf(0L, Math.subtractExact(times.arrival.seconds, train.scheduledArrival(execution.stop, execution.cycle).seconds))
                HeadwayOvProgress(point, waiting = true, late = late)
            }
            is HeadwayOvExecution.TravellingToStop -> {
                if (execution.stop <= 0) return null
                val departure = times.departure ?: return null
                val point = service.points.indexOfFirst { it.calls && it.stop == execution.stop - 1 && it.cycle == execution.cycle }
                if (point < 0) return null
                val late = maxOf(0L, Math.subtractExact(departure.seconds, train.scheduledDeparture(execution.stop - 1, execution.cycle).seconds))
                HeadwayOvProgress(point, waiting = false, late = late)
            }
        }
    }

    /**
     * Decision 366: the wait of service [slow] for [fast] behind it, the point
     * it is at, and when [fast] is expected to pass there
     * (`GameWorld.headwayOvertake(_:slow:fast:progresses:timetabled:index:)`).
     */
    fun headwayOvertake(
        world: HeadwayOvWorld,
        plan: HeadwayOvPlan,
        slow: Int,
        fast: Int,
        ops: HeadwayOvOps,
        progresses: Map<Int, HeadwayOvProgress> = emptyMap(),
        timetabled: Boolean? = null,
    ): HeadwayOvProposal? {
        val l = plan.services[slow]
        val x = plan.services[fast]
        val lp = progresses[slow] ?: progress(l) ?: return null
        val fp = progresses[fast] ?: progress(x) ?: return null
        val arrived = l.train.times?.arrival ?: return null
        val at = l.points[lp.point]
        val start = x.points.indices.firstOrNull { it >= fp.point && x.points[it].station == at.station } ?: return null
        if (!sameTrafficCorridor(world, plan, slow, lp.point, fast, start, ops)) return null
        val startPoint = x.points[start]
        if (x.train.trafficVisits.any {
                it.station == at.station && it.stop == startPoint.stop && it.cycle == startPoint.cycle && it.departure != null
            }
        ) {
            return null
        }
        if (start == fp.point && fp.waiting) {
            if (lp.waiting && Math.addExact(at.departure, lp.late) >= Math.addExact(startPoint.departure, fp.late)) {
                return null
            }
        } else if (start == fp.point) {
            if (lp.waiting) return null
            val left = l.train.times.departure ?: return null
            val followed = x.train.times?.departure ?: return null
            if (left >= followed) return null
        } else {
            if (start <= fp.point) return null
            val arrivesAtOrAfter = Math.addExact(startPoint.arrival, fp.late) >= arrived.seconds
            if (!arrivesAtOrAfter && !keptBehind(world, plan, slow, lp, fast, fp, start, ops)) return null
        }
        val common = ArrayList<Pair<Int, Int>>()
        common.add(lp.point to start)
        while (true) {
            val (lastL, lastX) = common.last()
            if (lastL + 1 >= l.points.size || lastX + 1 >= x.points.size) break
            if (l.points[lastL + 1].station != x.points[lastX + 1].station) break
            if (!sameTrafficCorridor(world, plan, slow, lastL + 1, fast, lastX + 1, ops)) break
            common.add((lastL + 1) to (lastX + 1))
        }
        val isTimetabled = timetabled ?: (followsRealTimetable(world, l.train) || followsRealTimetable(world, x.train))
        var caught: Int? = null
        var look = 0L
        for (n in common.indices) {
            val (cl, cx) = common[n]
            if (n > 0) look = Math.addExact(look, l.points[cl].distance)
            if (look > OVERTAKE_LOOKAHEAD) break
            if (n == 0 && !lp.waiting) continue
            val leaves = Math.addExact(l.points[cl].departure, lp.late)
            if (Math.addExact(x.points[cx].arrival, fp.late) < leaves &&
                (!isTimetabled || (Math.addExact(x.points[cx].departure, fp.late) < leaves && cx + 1 < x.points.size))
            ) {
                caught = n
                break
            }
        }
        if (caught == null) return null

        fun choosable(n: Int): Boolean {
            val p = l.points[common[n].first]
            if (n != 0) return p.stop > at.stop
            if (!lp.waiting) return false
            val standing = l.train.position?.traversal ?: return false
            return standing.edge != startPoint.berth.traversal.edge &&
                standing.edge != ops.keptStraightBerth(plan, slow, lp.point).traversal.edge
        }

        fun usable(n: Int): Boolean {
            val (cl, cx) = common[n]
            if (!choosable(n)) return false
            if (!ops.trafficHasSiding(l.points[cl], l.train)) return false
            val neededDeparture = maxOf(
                l.points[cl].departure,
                Math.addExact(
                    Math.subtractExact(Math.addExact(x.points[cx].departure, fp.late), lp.late),
                    OVERTAKE_CLEARANCE,
                ),
            )
            return ops.overtakeTrackFree(plan, slow, cl, neededDeparture)
        }

        var chosen: Int? = (caught downTo 0).firstOrNull { usable(it) }
        if (chosen == null) {
            var ahead = 0L
            for (n in (caught + 1)..common.lastIndex) {
                ahead = Math.addExact(ahead, l.points[common[n].first].distance)
                if (ahead > OVERTAKE_LOOKAHEAD) break
                if (usable(n)) {
                    chosen = n
                    break
                }
            }
        }
        if (chosen == null) return null
        val (cl, cx) = common[chosen]
        val p = l.points[cl]
        val q = x.points[cx]
        val wait = HeadwayOvScheduledWait(
            train = l.train.id,
            station = p.station,
            stop = p.stop,
            cycle = p.cycle,
            other = x.train.id,
            otherStop = q.stop,
            otherCycle = q.cycle,
            kind = HeadwayOvWaitKind.OVERTAKE,
            departure = GameTime(p.departure),
            clearance = OVERTAKE_CLEARANCE,
            hold = TIMETABLED_OVERTAKE_HOLD,
        )
        return HeadwayOvProposal(cl, wait, Math.addExact(q.arrival, fp.late))
    }

    /**
     * Whether point [i] of service [a] and point [j] of service [b] share the
     * same directional corridor (`GameWorld.sameTrafficCorridor(_:_:_:_:_:)`).
     */
    fun sameTrafficCorridor(
        world: HeadwayOvWorld,
        plan: HeadwayOvPlan,
        a: Int,
        i: Int,
        b: Int,
        j: Int,
        ops: HeadwayOvOps,
    ): Boolean {
        val pa = plan.services[a].points[i]
        val pb = plan.services[b].points[j]
        if (pa.berth.traversal == pb.berth.traversal) return true
        if (!world.keepLeft || pa.station != pb.station || pa.calls == pb.calls) return false
        return ops.keptStraightBerth(plan, a, i).traversal == ops.keptStraightBerth(plan, b, j).traversal
    }

    /**
     * Decision 542: whether fast service [f] is physically kept behind slow
     * service [s] along a siding-free shared track segment
     * (`GameWorld.keptBehind(_:_:_:_:_:plan:)`).
     */
    fun keptBehind(
        world: HeadwayOvWorld,
        plan: HeadwayOvPlan,
        s: Int,
        lp: HeadwayOvProgress,
        f: Int,
        fp: HeadwayOvProgress,
        start: Int,
        ops: HeadwayOvOps,
    ): Boolean {
        val l = plan.services[s]
        val x = plan.services[f]
        val from = x.points[fp.point]
        if (!lp.waiting) return false
        val back = (0 until lp.point).lastOrNull { l.points[it].station == from.station } ?: return false
        if (start - fp.point != lp.point - back) return false
        for (k in 1..(lp.point - back)) {
            val a = l.points[back + k]
            val b = x.points[fp.point + k]
            if (a.station != b.station || !sameTrafficCorridor(world, plan, s, back + k, f, fp.point + k, ops)) {
                return false
            }
            if (k < lp.point - back && ops.trafficHasSiding(a, l.train)) return false
        }
        if (fp.waiting) return true
        val left = x.train.times?.departure ?: return false
        return left.seconds > Math.addExact(l.points[back].departure, lp.late)
    }

    /**
     * Decision 542: reroutes a travelling non-real-timetable train onto a side
     * berth for a planned overtake with a hold
     * (`GameWorld.standingAsideOnTheWay(_:plan:memo:)`).
     */
    fun standingAsideOnTheWay(
        world: HeadwayOvWorld,
        train: HeadwayOvTrain,
        plan: HeadwayOvPlan,
        ops: HeadwayOvOps,
    ): HeadwayOvReserving? {
        if (!world.isTrafficControlEnabled || followsRealTimetable(world, train)) return null
        val exec = train.execution as? HeadwayOvExecution.TravellingToStop ?: return null
        val stop = exec.stop
        val cycle = exec.cycle
        val position = train.position ?: return null
        val traversal = position.traversal
        val wait = plan.waits.firstOrNull {
            it.train == train.id && it.kind == HeadwayOvWaitKind.OVERTAKE && it.hold != null &&
                it.stop == stop && it.cycle == cycle
        } ?: return null
        if (train.trafficVisits.any { it.station == wait.station && it.stop == stop && it.cycle == cycle }) return null
        val s = plan.services.indexOfFirst { it.train.id == train.id }
        if (s < 0) return null
        val j = plan.services[s].points.indexOfFirst {
            it.station == wait.station && it.stop == stop && it.cycle == cycle
        }
        if (j < 0) return null
        val call = train.timetable[stop].station
        val straight = ops.trafficStraightBerth(plan.services[s], j).traversal.edge
        val end = train.movement.remainingEdges.lastOrNull() ?: traversal.edge
        if (wait.station == call && end != straight) return null
        val chosen = ops.scheduledPath(train, position, call, plan) ?: return null
        val chosenEnd = chosen.traversals.lastOrNull()?.edge ?: traversal.edge
        if (chosenEnd == straight) return null
        if (chosenEnd == end && chosen.end == train.movement.end) return null
        if (chosenEnd !in world.stationPlatforms[wait.station].orEmpty()) return null
        val moved = follow(chosen, train)
        return ops.reserving(moved, following = world.blockSections)
    }

    /**
     * Decision 542: reroutes a travelling passing train back onto the straight
     * through track past a station where another train stands aside for it
     * (`GameWorld.keepingStraightOnTheWay(_:plan:memo:)`).
     */
    fun keepingStraightOnTheWay(
        world: HeadwayOvWorld,
        train: HeadwayOvTrain,
        plan: HeadwayOvPlan,
        ops: HeadwayOvOps,
    ): HeadwayOvReserving? {
        if (!world.isTrafficControlEnabled) return null
        val exec = train.execution as? HeadwayOvExecution.TravellingToStop ?: return null
        val stop = exec.stop
        val cycle = exec.cycle
        val position = train.position ?: return null
        val traversal = position.traversal
        if (plan.waits.none { it.other == train.id && it.hold != null && it.otherStop == stop && it.otherCycle == cycle }) {
            return null
        }
        val s = plan.services.indexOfFirst { it.train.id == train.id }
        if (s < 0) return null
        val service = plan.services[s]
        val ahead = train.movement.remainingEdges.toSet()
        val j = service.points.indices.firstOrNull { idx ->
            val p = service.points[idx]
            if (p.calls || p.stop != stop || p.cycle != cycle) return@firstOrNull false
            if (plan.waits.none {
                    it.other == train.id && it.kind == HeadwayOvWaitKind.OVERTAKE && it.hold != null &&
                        it.station == p.station && it.otherStop == stop && it.otherCycle == cycle
                }
            ) {
                return@firstOrNull false
            }
            if (train.trafficVisits.any { it.station == p.station && it.stop == stop && it.cycle == cycle }) {
                return@firstOrNull false
            }
            world.stationPlatforms[p.station].orEmpty().any { it in ahead }
        } ?: return null
        val straight = ops.trafficStraightBerth(service, j).traversal.edge
        if (straight == traversal.edge || straight in ahead) return null
        val chosen = ops.scheduledPath(train, position, train.timetable[stop].station, plan) ?: return null
        if (chosen.traversals.none { it.edge == straight }) return null
        val moved = follow(chosen, train)
        return ops.reserving(moved, following = world.blockSections)
    }

    private data class PendingProposal(
        val slow: Int,
        val point: Int,
        val wait: HeadwayOvScheduledWait,
        val pass: Long,
    )
}
