package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ScheduledTrafficEngine.Context
import io.github.a91453.railwaygame.ScheduledTrafficEngine.Memo
import io.github.a91453.railwaygame.ScheduledTrafficEngine.PointIndex
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficPlan
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficPoint
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficService
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficTrain
import io.github.a91453.railwaygame.ScheduledTrafficEngine.World
import io.github.a91453.railwaygame.ScheduledTrafficEngine.seconds

/*
 * Decision 2196 (Android 1:1 port of ARCHITECTURE decision 60 and those after
 * it): `Sources/GameCore/Railway/ScheduledOvertakeTracks.swift`, rule for rule,
 * over plain values.
 *
 * Which track of a station a train standing aside can wait on: through which
 * berths another can pass it, whether one is left free by every train near
 * there at the time, and the way to it.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * world; whole numbers only. A [TrafficPlan] keeps what has been worked out, as
 * Swift's `inout` one does. The questions asked with an index of the points at
 * each station and those that scan every point answer the same, which GameCore's
 * `AnswerAudit` checks and this port's tests check instead. Change iOS first:
 * the tests lock the Swift source.
 */

/** The tracks scheduled trains wait and pass on (`ScheduledOvertakeTracks.swift`). */
internal object ScheduledOvertakeTracksEngine {
    /** The most berths of a station an overtake is planned over. */
    private const val MAXIMUM_TRACKS: Int = 30

    /** Seconds kept clear before and after a train that waits, and after one that passes. */
    private const val MARGIN: Long = 30L

    /** A way through a berth of a station: the track a train there covers, and the track it uses to come and go (`TrafficTrack`). */
    data class TrafficTrack(
        val berth: EmptyRunPlatBerth,
        val body: Set<LoopCrossingResource>,
        val route: Set<LoopCrossingResource>,
    )

    /** A point of a service of a plan (`TrafficMoveKey`). */
    data class MoveKey(val service: Int, val point: Int)

    /** Where trains come from and go to that move alike through a station (`TrafficMoveSignature`). */
    data class MoveSignature(val station: Long, val calls: Boolean, val before: Long?, val after: Long?)

    // region One service at one berth

    /** Where [service] sets off from point [k] standing at [berth]: turned round at a call marked to reverse (`trafficDeparture(_:at:berth:)`). */
    fun trafficDeparture(world: World, service: TrafficService, k: Int, berth: EmptyRunPlatBerth): EmptyRunPlatPosition {
        val point = service.points[k]
        val place = EmptyRunPlatPlacement(EmptyRunPlatPosition(berth.traversal, berth.offset), emptyList(), service.train.length)
        val reverses = point.calls && service.train.timetable[point.stop].reverses
        return if (reverses) ServicePathEngine.turnedRound(world.ways, place).position else place.position
    }

    /** The way from [start] to [berth] at [to]: along the line's own route where it has one, else the shortest. */
    private fun way(
        world: World,
        service: TrafficService,
        to: TrafficPoint,
        start: EmptyRunPlatPosition,
        berth: EmptyRunPlatBerth,
    ): EmptyRunPlatPath? = ScheduledTrafficEngine.preferredTrafficPath(world, service, to, start, berth)
        ?: ServicePathEngine.trafficPath(world.ways, start, to.station, service.train.length, only = berth)

    /**
     * The way through [berth] for [service] at point [j], from the point before
     * and on to the next; `null` when there is none, or one over 400 m longer
     * than planned (`trafficTrack(_:at:berth:)`).
     */
    fun trafficTrack(world: World, service: TrafficService, j: Int, berth: EmptyRunPlatBerth): TrafficTrack? {
        val points = service.points
        val train = service.train
        val body = if (j == 0 && train.position == EmptyRunPlatPosition(berth.traversal, berth.offset)) {
            world.base.bodyStretches(train.train)
        } else {
            listOf(EmptyRunPlatStretch(berth.traversal, Math.subtractExact(berth.offset, train.length), berth.offset))
        }
        val stretches = body.toMutableList()
        var distance = 0L
        var normal = 0L
        fun follow(from: EmptyRunPlatPosition, to: TrafficPoint, at: EmptyRunPlatBerth): Boolean {
            val path = way(world, service, to, from, at) ?: return false
            stretches += ScheduledTrafficEngine.trafficStretches(world, from, path)
            distance = Math.addExact(distance, path.distance)
            normal = Math.addExact(normal, to.distance)
            return true
        }
        if (j > 0 && !follow(trafficDeparture(world, service, j - 1, points[j - 1].berth), points[j], berth)) return null
        if (j + 1 < points.size && !follow(trafficDeparture(world, service, j, berth), points[j + 1], points[j + 1].berth)) return null
        if (distance > Math.addExact(normal, ScheduledTrafficEngine.DETOUR_ALLOWANCE)) return null
        return TrafficTrack(berth, ServicePathEngine.cover(world.ways, body), ServicePathEngine.cover(world.ways, stretches))
    }

    /**
     * Where [service] would stop at point [j] keeping to neither side: the
     * main track, where a train keeping left takes a loop beside it
     * (`trafficStraightBerth(_:at:)`).
     */
    fun trafficStraightBerth(world: World, service: TrafficService, j: Int): EmptyRunPlatBerth {
        val points = service.points
        val point = points[j]
        if (!world.ways.keepLeft || j == 0) return point.berth
        fun isLoop(berth: EmptyRunPlatBerth): Boolean = ServicePathEngine.isPassingLoop(world.ways, berth.traversal.edge)
        if (!point.calls && !isLoop(point.berth)) return point.berth
        val start = trafficDeparture(world, service, j - 1, points[j - 1].berth)
        val eligible = if (j < points.size - 1 && ServicePathEngine.stationAvoidsPassingLoops(world.ways, point.station) &&
            (!point.calls || isLoop(point.berth))
        ) {
            ServicePathEngine.berths(world.ways, point.station, service.train.length).filterNot(::isLoop).toSet().ifEmpty { null }
        } else {
            null
        }
        val path = ServicePathEngine.trafficPath(
            world.ways, start, point.station, service.train.length, eligible = eligible, keepingLeft = false,
        ) ?: return point.berth
        val last = path.traversals.lastOrNull() ?: start.traversal
        val length = world.network.edge(last.edge)?.length ?: return point.berth
        return EmptyRunPlatBerth(last, path.end ?: length)
    }

    /** The ways [service] goes along track to [berth] at point [j] and on from it (`trafficTrackDirections(_:at:berth:)`). */
    fun trafficTrackDirections(world: World, service: TrafficService, j: Int, berth: EmptyRunPlatBerth): Set<InterlockingTraversal> {
        val directions = LinkedHashSet<InterlockingTraversal>()
        val points = service.points
        fun follow(from: EmptyRunPlatPosition, to: TrafficPoint, at: EmptyRunPlatBerth) {
            val path = way(world, service, to, from, at) ?: return
            ScheduledTrafficEngine.trafficStretches(world, from, path).filter { it.to > it.from }.mapTo(directions) { it.traversal }
        }
        val position = trafficDeparture(world, service, j, berth)
        if (j > 0) follow(trafficDeparture(world, service, j - 1, points[j - 1].berth), points[j], berth)
        if (j + 1 < points.size) follow(position, points[j + 1], points[j + 1].berth)
        return directions
    }

    /** The ways [service] goes along track, at every point as planned (`trafficNominalDirections(_:)`). */
    fun trafficNominalDirections(world: World, service: TrafficService): Set<InterlockingTraversal> =
        service.points.indices.flatMapTo(LinkedHashSet()) { trafficTrackDirections(world, service, it, service.points[it].berth) }

    // endregion

    // region Kept with the plan

    /** [trafficTrack], kept (`keptTrafficTrack(_:service:at:berth:)`). */
    fun keptTrafficTrack(world: World, plan: TrafficPlan, s: Int, j: Int, berth: EmptyRunPlatBerth): TrafficTrack? {
        val service = plan.services[s]
        val train = service.train
        val kept = plan.kept[train.id] ?: return trafficTrack(world, service, j, berth)
        val standing = j == 0 && train.position == EmptyRunPlatPosition(berth.traversal, berth.offset)
        val query = ScheduledTrafficEngine.KeptQuery(j, berth, if (standing) train.train.trailEdges else null)
        return kept.tracks.getOrPut(query) {
            if (standing) {
                DepotEngine.Kept(trafficTrack(world, service, j, berth))
            } else {
                val answers = plan.trackSpecs.getOrPut(trackSpec(world, service, j, berth)) { TrackAnswers() }
                answers.track ?: DepotEngine.Kept(trafficTrack(world, service, j, berth)).also { answers.track = it }
            }
        }.value
    }

    /**
     * Decision 2543: what [trafficTrack] and [trafficTrackDirections] read of a
     * service at a point besides the network and the lines, but for a train
     * standing at its first: where it comes from and goes on to, and the line's
     * chosen ways there, never whose train it is (`TrafficTrackSpec`).
     */
    data class TrackSpec(val station: Long, val berth: EmptyRunPlatBerth, val length: Long, val before: Way?, val after: Way?) {
        /** The way from the point before, or on to the point after. */
        data class Way(
            val station: Long,
            val berth: EmptyRunPlatBerth,
            val reverses: Boolean,
            val distance: Long,
            val preference: LineRoutePreferenceEngine.LineRoutePreference?,
        )
    }

    /** What is kept for a [TrackSpec], each once asked for (`TrafficTrackAnswers`). */
    class TrackAnswers {
        internal var track: DepotEngine.Kept<TrafficTrack>? = null
        internal var directions: Set<InterlockingTraversal>? = null
    }

    /** `trafficTrackSpec(_:at:berth:)`. */
    private fun trackSpec(world: World, service: TrafficService, j: Int, berth: EmptyRunPlatBerth): TrackSpec {
        val points = service.points
        fun turns(k: Int): Boolean = points[k].calls && service.train.timetable[points[k].stop].reverses
        fun chosen(k: Int): LineRoutePreferenceEngine.LineRoutePreference? =
            if (points[k].stop > 0) ScheduledTrafficEngine.routePreference(world, service.train, points[k].stop - 1, points[k].stop) else null
        return TrackSpec(
            points[j].station,
            berth,
            service.train.length,
            before = if (j > 0) TrackSpec.Way(points[j - 1].station, points[j - 1].berth, turns(j - 1), points[j].distance, chosen(j)) else null,
            after = if (j + 1 < points.size) {
                TrackSpec.Way(points[j + 1].station, points[j + 1].berth, turns(j), points[j + 1].distance, chosen(j + 1))
            } else {
                null
            },
        )
    }

    /** [trafficTrackDirections], kept in [plan] by what it reads (`specDirections(_:service:at:berth:)`). */
    private fun specDirections(world: World, plan: TrafficPlan, service: TrafficService, j: Int, berth: EmptyRunPlatBerth): Set<InterlockingTraversal> {
        val answers = plan.trackSpecs.getOrPut(trackSpec(world, service, j, berth)) { TrackAnswers() }
        return answers.directions ?: trafficTrackDirections(world, service, j, berth).also { answers.directions = it }
    }

    /** [trafficTrackDirections], kept (`keptTrackDirections(_:service:at:berth:)`). */
    fun keptTrackDirections(world: World, plan: TrafficPlan, s: Int, j: Int, berth: EmptyRunPlatBerth): Set<InterlockingTraversal> {
        val service = plan.services[s]
        val kept = plan.kept[service.train.id] ?: return trafficTrackDirections(world, service, j, berth)
        return kept.directions.getOrPut(ScheduledTrafficEngine.KeptQuery(j, berth, null)) { specDirections(world, plan, service, j, berth) }
    }

    /** [trafficStraightBerth], kept (`keptStraightBerth(_:service:at:)`). */
    fun keptStraightBerth(world: World, plan: TrafficPlan, s: Int, j: Int): EmptyRunPlatBerth {
        val service = plan.services[s]
        val kept = plan.kept[service.train.id] ?: return trafficStraightBerth(world, service, j)
        return kept.straight.getOrPut(j) { trafficStraightBerth(world, service, j) }
    }

    /** [trafficNominalDirections], kept (`trafficNominalDirections(_:service:)`). */
    fun trafficNominalDirections(world: World, plan: TrafficPlan, s: Int): Set<InterlockingTraversal> {
        val service = plan.services[s]
        val kept = plan.kept[service.train.id]
        kept?.nominal?.let { return it }
        val key = ScheduledTrafficEngine.Nominal(
            train = service.train.id,
            length = service.train.length,
            timetable = service.train.timetable,
            points = service.points.map { ScheduledTrafficEngine.Nominal.Point(it.station, it.stop, it.calls, it.berth) },
        )
        val directions = plan.nominal.getOrPut(key) {
            service.points.indices.flatMapTo(LinkedHashSet()) { specDirections(world, plan, service, it, service.points[it].berth) }
        }
        kept?.nominal = directions
        return directions
    }

    /** How many services go against each way along a track (`trafficOppositeCounts(_:)`). */
    fun trafficOppositeCounts(world: World, plan: TrafficPlan): Map<InterlockingTraversal, Int> {
        plan.opposite?.let { return it }
        val counts = HashMap<InterlockingTraversal, Int>()
        for (s in plan.services.indices) {
            for (way in trafficNominalDirections(world, plan, s)) counts.merge(EmptyRunPlatNetwork.reverseTraversal(way), 1, Int::plus)
        }
        plan.opposite = counts
        return counts
    }

    // endregion

    // region The ways through a station

    /**
     * The ways services of [plan] go through the station of point [j] of
     * service [s], from the same station to the same one
     * (`trafficMoves(_:service:at:index:)`; without [index] by a scan of every
     * point, `trafficMoves(_:service:at:)`).
     */
    fun trafficMoves(world: World, plan: TrafficPlan, s: Int, j: Int, index: PointIndex? = null): List<TrafficTrack> {
        val key = MoveKey(s, j)
        plan.moves[key]?.let { return it }
        val signature = signature(plan.services[s].points, j)
        if (index != null) {
            plan.movesBySignature[signature]?.let { kept ->
                plan.moves[key] = kept
                return kept
            }
        }
        val moves = ArrayList<TrafficTrack>()
        for ((n, k) in index?.pointsAt(signature.station) ?: everyPoint(plan)) {
            val source = plan.services[n]
            if (source.points[k].station != signature.station || signature(source.points, k) != signature) continue
            val move = keptTrafficTrack(world, plan, n, k, standingBerth(world, source, k) ?: source.points[k].berth) ?: continue
            if (moves.none { it.route == move.route }) moves += move
        }
        if (index != null) plan.movesBySignature[signature] = moves
        plan.moves[key] = moves
        return moves
    }

    private fun signature(points: List<TrafficPoint>, k: Int): MoveSignature =
        MoveSignature(points[k].station, points[k].calls, points.getOrNull(k - 1)?.station, points.getOrNull(k + 1)?.station)

    private fun everyPoint(plan: TrafficPlan): List<ScheduledTrafficEngine.Found> =
        plan.services.flatMapIndexed { n, service -> service.points.indices.map { ScheduledTrafficEngine.Found(n, it) } }

    /** Where the train of [service] stands, when it has yet to leave its first call and point [k] is that; else `null`. */
    private fun standingBerth(world: World, service: TrafficService, k: Int): EmptyRunPlatBerth? {
        val train = service.train
        if (k != 0 || train.execution?.stop != 0 || !world.base.isStopped(train.train, service.points[k].station)) return null
        return train.position?.let { EmptyRunPlatBerth(it.traversal, it.offset) }
    }

    /**
     * The berths service [s] can stand aside at, at point [j]: beside the one
     * it is planned to stop at, and that one too where its line sends it to a
     * siding, but none it would reach against trains on their usual way
     * (`trafficOvertakeTracks(_:service:at:index:)`).
     */
    fun trafficOvertakeTracks(world: World, plan: TrafficPlan, s: Int, j: Int, index: PointIndex? = null): List<TrafficTrack> {
        val key = MoveKey(s, j)
        plan.sidings[key]?.let { return it }
        val service = plan.services[s]
        val point = service.points[j]
        // Not kept: it changes once the train has left its first call.
        if (!ScheduledTrafficEngine.trafficHasSiding(world, point, service.train, plan.hasSiding)) return emptyList()
        val own = trafficNominalDirections(world, plan, s)
        val against = trafficOppositeCounts(world, plan)
        fun opposes(way: InterlockingTraversal): Boolean =
            (against[way] ?: 0) - (if (EmptyRunPlatNetwork.reverseTraversal(way) in own) 1 else 0) > 0 && way !in own
        val main = point.berth.traversal.edge
        val assignedSiding = trafficAssignedSiding(world, plan, s, j, index) || keptStraightBerth(world, plan, s, j).traversal.edge != main
        val tracks = ServicePathEngine.berths(world.ways, point.station, service.train.length).mapNotNull { berth ->
            if (berth.traversal.edge == main && !assignedSiding) return@mapNotNull null
            keptTrafficTrack(world, plan, s, j, berth)?.takeIf { keptTrackDirections(world, plan, s, j, berth).none(::opposes) }
        }
        plan.sidings[key] = tracks
        return tracks
    }

    /**
     * Whether the line of service [s] names the berth of point [j] while
     * another train goes the same way by another
     * (`trafficAssignedSiding(_:service:at:index:)`).
     */
    fun trafficAssignedSiding(world: World, plan: TrafficPlan, s: Int, j: Int, index: PointIndex? = null): Boolean {
        val service = plan.services[s]
        val points = service.points
        val p = points[j]
        if (p.stop <= 0 || j <= 0 || j + 1 >= points.size) return false
        val route = ScheduledTrafficEngine.routePreference(world, service.train, p.stop - 1, p.stop) ?: return false
        val named = route.platform.station == p.station && route.platform.edge.number == p.berth.traversal.edge ||
            TrackTraversal.fromInterlocking(p.berth.traversal) in route.tracks
        if (!named) return false
        return (index?.pointsAt(p.station) ?: everyPoint(plan)).any { (n, k) ->
            val other = plan.services[n]
            other.train.id != service.train.id && k > 0 && k + 1 < other.points.size && other.points[k].station == p.station &&
                other.points[k].berth.traversal.edge != p.berth.traversal.edge &&
                other.points[k - 1].station == points[j - 1].station && other.points[k + 1].station == points[j + 1].station
        }
    }

    /**
     * Whether service [s] can wait at point [j] until [departure] with a berth
     * left for it whichever way each other train there takes
     * (`overtakeTrackFree(_:service:at:departure:index:)`).
     */
    fun overtakeTrackFree(world: World, plan: TrafficPlan, s: Int, j: Int, departure: Long, index: PointIndex? = null): Boolean {
        val point = plan.services[s].points[j]
        val id = plan.services[s].train.id
        val tracks = trafficOvertakeTracks(world, plan, s, j, index)
        if (tracks.isEmpty() || tracks.size > MAXIMUM_TRACKS) return false
        val lo = seconds(point.arrival, -MARGIN)
        val hi = seconds(departure, MARGIN)
        // Each set of tracks (bit i for track i) the trains seen so far may take between them.
        var reach = setOf(0)
        val full = (1 shl tracks.size) - 1
        for ((other, k) in index?.pointsAt(point.station) ?: everyPoint(plan)) {
            if (other == s) continue
            val p = plan.services[other].points[k]
            if (p.station != point.station || p.departure < lo || p.arrival > hi) continue
            val peer = plan.services[other].train.id
            if (isWaiting(plan, peer, p)) {
                // One of two that both wait goes first: the first to come.
                if (p.arrival < point.arrival || p.arrival == point.arrival && peer < id) return false
                continue
            }
            val moves = trafficMoves(world, plan, other, k, index)
            if (moves.isEmpty()) return false
            val next = HashSet<Int>()
            for (move in moves) {
                var mask = 0
                for (i in tracks.indices) if (ServicePathEngine.fouls(world.ways, tracks[i].body, move.route)) mask = mask or (1 shl i)
                for (prior in reach) next += prior or mask
            }
            reach = next
            if (full in reach) return false
        }
        return full !in reach
    }

    /** Whether [train] is planned to be overtaken at [point]. */
    private fun isWaiting(plan: TrafficPlan, train: Long, point: TrafficPoint): Boolean = plan.waits.any {
        it.kind == HeadwayOvWaitKind.OVERTAKE && it.train == train && it.station == point.station && it.stop == point.stop && it.cycle == point.cycle
    }

    // endregion

    /**
     * The way of [train] from [start] to [target] on the way to stop [stop]:
     * where it is to be overtaken there, to a berth no train passing through
     * meanwhile needs; `null` when there is none (`scheduledBerthPath(…)`).
     */
    fun scheduledBerthPath(
        world: World,
        train: TrafficTrain,
        start: EmptyRunPlatPosition,
        target: Long,
        stop: Int,
        normal: EmptyRunPlatPath,
        plan: TrafficPlan,
        berthPenalty: Map<EmptyRunPlatBerth, Long>,
        edgePenalty: Map<Long, Long>,
        memo: Memo = Memo(),
        context: Context,
    ): EmptyRunPlatPath? {
        val wait = plan.waits.firstOrNull {
            it.kind == HeadwayOvWaitKind.OVERTAKE && it.train == train.id && it.station == target && it.stop == stop
        }
        val s = plan.services.indexOfFirst { it.train.id == train.id }
        val j = if (wait == null || s < 0) {
            -1
        } else {
            plan.services[s].points.indexOfFirst { it.station == target && it.stop == stop && it.cycle == wait.cycle }
        }
        if (wait == null || j < 0) {
            return ServicePathEngine.trafficPath(world.ways, start, target, train.length, berthPenalty, edgePenalty)
        }
        val tracks = trafficOvertakeTracks(world, plan.copy(), s, j)
        val p = plan.services[s].points[j]
        val lo = seconds(p.arrival, -MARGIN)
        val hi = seconds(wait.departure.seconds, MARGIN)
        val avoid = HashSet<LoopCrossingResource>()
        for (peer in plan.services) {
            if (peer.train.id == train.id) continue
            for ((k, v) in peer.points.withIndex()) {
                if (v.station != target || v.departure < lo || v.arrival > hi) continue
                if (isWaiting(plan, peer.train.id, v) && (v.arrival > p.arrival || v.arrival == p.arrival && peer.train.id > train.id)) continue
                val berth = standingBerth(world, peer, k) ?: if (v.calls) v.berth else trafficStraightBerth(world, peer, k)
                avoid += (trafficTrack(world, peer, k, berth) ?: return null).route
            }
        }
        val candidate = train.copy(train = train.train.copy(position = start).withFollow(normal))
        val eligible = tracks.filter { !ServicePathEngine.fouls(world.ways, it.body, avoid) }.mapTo(LinkedHashSet()) { it.berth }
        val parts = context.berthOpposingParts(world, candidate, memo)
        return ServicePathEngine.trafficPath(
            world.ways, start, target, train.length, berthPenalty, edgePenalty, eligible = eligible,
            forbids = { way ->
                way !in parts.defaultWays && EmptyRunPlatNetwork.reverseTraversal(way).let { back -> parts.directions.any { back in it } }
            },
        )
    }
}
