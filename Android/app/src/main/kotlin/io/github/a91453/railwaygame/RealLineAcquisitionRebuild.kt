package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldOperationsEngine as Ops
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Offer
import io.github.a91453.railwaygame.RealLineJoiningEngine.SharedCorridorSpec
import kotlin.math.abs

internal object RealLineAcquisitionRebuild {
    /** Without the edges a line or train still runs over ([left]). */
    data class Left(val own: List<TrackEdgeID>, val hung: List<TrackEdgeID>, val shared: List<TrackEdgeID>)

    private fun trackLeft(world: GameWorld, realLine: String): List<TrackEdgeID> =
        world.leftTrack.firstOrNull { it.realLine == realLine }?.edges.orEmpty().filter { world.network.edge(it) != null }

    private fun isBought(world: GameWorld, realLine: String) = world.acquisitions.any { it.realLine == realLine }

    /** The real lines sharing their first stations with [line], either way (`RealLineClearing.sharingLines(of:)`). */
    fun sharingLines(line: RealBranchLine): List<String> = Engine.urbanLines.flatMap { rail ->
        val shared = rail.shares ?: return@flatMap emptyList()
        val one = "${Engine.dataSystem(rail.system)}:${rail.network}"
        listOfNotNull(shared.takeIf { one == line.id && it != line.id }, one.takeIf { shared == line.id && it != line.id })
    }.plus(
        // Decision 2305: two lines each laid onto the other's track, whichever is bought second.
        SharedCorridorSpec.declaredOf(line.id).map { it.host }.filter { host -> SharedCorridorSpec.declaredOf(host).any { it.host == line.id } },
    ).distinct()

    /** Decision 1289: the track removed lines left that had been laid onto another line's between its stations. */
    private fun corridorTrackLeft(world: GameWorld): Set<TrackEdgeID> = SharedCorridorSpec.DECLARED
        .filter { it.calls.isEmpty() && !isBought(world, it.line) }.flatMapTo(HashSet()) { trackLeft(world, it.line) }

    /**
     * For each edge the number of its piece of track: a train on one piece never gets onto another
     * (`RealLineClearing.pieces(in:)`). What [corridorTrackLeft] finds is pieces of its own.
     */
    private fun pieces(world: GameWorld): Map<TrackEdgeID, Int> {
        val apart = corridorTrackLeft(world)
        val edges = world.network.edges
        val meeting = HashMap<TrackNodeID, MutableList<RailwayNetworkEngine.TrackEdge>>()
        for (edge in edges) for (node in listOf(edge.from, edge.to)) meeting.getOrPut(node) { mutableListOf() }.add(edge)
        val pieces = HashMap<TrackEdgeID, Int>()
        var count = 0
        for (first in edges) {
            if (first.id in pieces) continue
            val reached = ArrayDeque(listOf(first))
            while (reached.isNotEmpty()) {
                val edge = reached.removeLast()
                if (edge.id in pieces) continue
                pieces[edge.id] = count
                (meeting[edge.from].orEmpty() + meeting[edge.to].orEmpty())
                    .filterTo(reached) { it.id !in pieces && (it.id in apart) == (edge.id in apart) }
            }
            count++
        }
        return pieces
    }

    /**
     * The edges some line or train runs over (`RealLineClearing.edgesInUse(in:)`): the platforms it
     * calls at, the ways between its stops, to and from its depots, and the routes it keeps to. A
     * line whose trains all stand on the track runs only over the pieces they stand on; any other
     * may yet run anywhere.
     */
    fun edgesInUse(world: GameWorld): Set<TrackEdgeID> {
        val used = HashSet<TrackEdgeID>()
        val pieces = pieces(world)
        val ways = RealLineJoiningEngine.ways(world)
        val memo = ServicePathEngine.PathMemo()
        fun reach(trains: List<TrainID>): Set<Int>? = trains.map { id ->
            val at = world.trains.firstOrNull { it.id == id }?.position ?: return null
            pieces[at.traversal.edge] ?: return null
        }.toSet().ifEmpty { null }
        fun within(edge: TrackEdgeID, reach: Set<Int>?): Boolean {
            val piece = pieces[edge]
            return reach == null || piece == null || piece in reach
        }
        fun platforms(station: StationID, reach: Set<Int>?) =
            world.network.platforms.filter { it.station == station.rawValue && within(it.edge, reach) }
        fun call(stations: List<StationID>, reach: Set<Int>?) {
            for (station in stations.toSet()) platforms(station, reach).mapTo(used) { it.edge }
        }
        fun connect(from: StationID, to: StationID, reach: Set<Int>?) {
            for (platform in platforms(from, reach)) for (direction in TrackEdgeDirection.entries) {
                val offset = if (direction == TrackEdgeDirection.FORWARD) platform.end
                else (world.network.lengthOfEdge(platform.edge) ?: 0L) - platform.start
                val start = EmptyRunPlatPosition(TrackTraversal(platform.edge, direction).toInterlocking(), offset)
                ServicePathEngine.path(ways, start, to.rawValue, 0L, memo)?.traversals.orEmpty()
                    .map { TrackEdgeID(it.edge) }.filterTo(used) { within(it, reach) }
            }
        }
        fun bothWays(stops: List<StationID>, reach: Set<Int>?) {
            for ((from, to) in stops.zipWithNext()) if (from != to) {
                connect(from, to, reach)
                connect(to, from, reach)
            }
        }
        for (line in world.lines) {
            val reach = reach(line.assignedTrains)
            call(line.stops + line.depots, reach)
            bothWays(line.stops, reach)
            for (pattern in line.patterns) bothWays(pattern.calls.mapNotNull(line.stops::getOrNull), reach)
            for (route in line.routePreferences + line.patterns.flatMap { it.routePreferences }) route.tracks.mapTo(used) { it.edge }
            for (depot in line.depots) for (end in listOfNotNull(line.stops.firstOrNull(), line.stops.lastOrNull())) {
                bothWays(listOf(depot, end), reach)
            }
        }
        for (train in world.trains) {
            val stops = train.timetable.map { it.station }
            val reach = reach(listOf(train.id))
            call(stops, reach)
            bothWays(if (train.timetablePeriod != null && stops.size > 1) stops + stops.first() else stops, reach)
        }
        return used
    }

    /**
     * Decision 528: the track [line], and the lines sharing its first stations, left when they were
     * removed, but for what is still run over; `null` for none (`RealLineClearing.left(in:for:)`).
     * Decision 1289: `hung` is the track of lines laid onto it, still joined to what it left.
     */
    fun left(world: GameWorld, line: RealBranchLine): Left? {
        val mine = trackLeft(world, line.id)
        val theirs = sharingLines(line).flatMap { trackLeft(world, it) }
        if (mine.isEmpty() && theirs.isEmpty()) return null
        val used = edgesInUse(world)
        val own = mine.filter { it !in used }
        val hung = LinkedHashSet<TrackEdgeID>()
        if (own.isNotEmpty()) {
            fun ends(id: TrackEdgeID) = world.network.edge(id)?.let { listOf(it.from, it.to) }.orEmpty()
            val nodes = own.flatMapTo(HashSet(), ::ends)
            for (spec in SharedCorridorSpec.DECLARED) {
                if (spec.host != line.id || spec.calls.isNotEmpty() || isBought(world, spec.line)) continue
                val edges = trackLeft(world, spec.line).filter { it !in used && it !in own }
                if (edges.any { edge -> ends(edge).any(nodes::contains) }) hung += edges
            }
        }
        val shared = theirs.filter { it !in used && it !in own && it !in hung }.distinct()
        return if (own.isEmpty() && shared.isEmpty()) null else Left(own, hung.toList(), shared)
    }

    fun clear(world: GameWorld, edges: List<TrackEdgeID>): GameErrorOutcome<Unit> {
        val taken = edges.toSet()
        val platforms = edges.flatMap(world.network::platformsOn)
        val nodes = world.network.nodes.filter { it.ends.isNotEmpty() && it.ends.all { end -> end.edge in taken } }
        val called = world.lines.flatMap { it.stops + it.depots }.toSet() + world.trains.flatMap { t -> t.timetable.map { it.station } }
        val emptied = platforms.map { StationID(it.station) }.toSet()
        val stations = world.stations.filter { s ->
            s.isDepot && s.id in emptied && s.id !in called && world.network.platforms.none { it.station == s.id.rawValue && it.edge !in taken }
        }
        for (p in platforms) {
            val removed = Ops.removeTrackPlatform(world, StationID(p.station), p.edge, p.start)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        var left = edges
        while (left.isNotEmpty()) {
            var failure: GameErrorOutcome.Refused? = null
            val kept = mutableListOf<TrackEdgeID>()
            for (edge in left) {
                val result = Ops.removeTrackEdge(world, edge)
                if (result is GameErrorOutcome.Refused) {
                    if (failure == null) failure = result
                    kept.add(edge)
                }
            }
            if (failure != null && kept.size == left.size) return failure
            left = kept
        }
        for (node in nodes) {
            val removed = Ops.removeTrackNode(world, node.id)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        for (station in stations) {
            val removed = Ops.removeStation(world, station.id)
            if (removed is GameErrorOutcome.Refused) return removed
        }
        return GameErrorOutcome.Done(Unit)
    }

    private fun points(id: TrackEdgeID, world: GameWorld): List<WorldCoordinate> {
        val edge = world.network.edge(id) ?: return emptyList()
        val from = world.network.node(edge.from)?.position ?: return emptyList()
        val to = world.network.node(edge.to)?.position ?: return emptyList()
        return TrackGeometry.of(from, to, edge.curve, edge.profile)?.points ?: listOf(from, to)
    }

    private fun overlapping(candidates: List<TrackEdgeID>, world: GameWorld, laid: GameWorld, before: Set<TrackEdgeID>): List<TrackEdgeID> {
        val reach = 2 * RailwayNetworkEngine.TRACK_SPACING
        val grid = mutableMapOf<Pair<Long, Long>, MutableList<WorldCoordinate>>()
        fun key(p: WorldCoordinate) = Math.floorDiv(p.x, reach) to Math.floorDiv(p.y, reach)
        for (edge in laid.network.edges) if (edge.id !in before) {
            for (p in points(edge.id, laid)) grid.getOrPut(key(p)) { mutableListOf() }.add(p)
        }
        fun near(p: WorldCoordinate): Boolean {
            val (x, y) = key(p)
            for (i in x - 1..x + 1) for (j in y - 1..y + 1) for (q in grid[i to j].orEmpty()) {
                val dx = q.x - p.x
                val dy = q.y - p.y
                if (dx * dx + dy * dy <= reach * reach && abs(q.z - p.z) <= 384) return true
            }
            return false
        }
        return candidates.filter { points(it, world).any(::near) }
    }

    fun offer(
        world: GameWorld, line: RealBranchLine, env: Build.Environment, landCheckOnly: Boolean,
        laying: (GameWorld, Boolean) -> Offer,
    ): Offer {
        val initial = laying(world, false)
        if (landCheckOnly || initial.acquisition != null) return initial
        val left = left(world, line) ?: return initial
        val own = left.own + left.hung
        var clearing = own + left.shared
        if (clearing.isEmpty()) return initial
        fun draft() = world.deepCopy().also { it.economy = it.economy.fundedForPricing() }
        fun again(edges: List<TrackEdgeID>): Pair<Offer, GameWorld> {
            val copy = draft()
            val result = clear(copy, edges)
            if (result is GameErrorOutcome.Refused) return Offer(line, problem = Planning.Problem.BUILD, error = result.error) to copy
            val laid = laying(copy, false)
            if (laid.acquisition == null) {
                val stood = laying(copy, true)
                if (stood.acquisition != null) return stood to copy
            }
            return laid to copy
        }
        val (relaid, cleared) = again(clearing)
        var acquisition = relaid.acquisition ?: return relaid
        if (left.shared.isNotEmpty()) {
            val before = cleared.network.edges.map { it.id }.toSet()
            val taking = when (val built = Build.build(acquisition, cleared, env, recording = false)) {
                is GameErrorOutcome.Done -> overlapping(left.shared, world, built.value.world, before)
                is GameErrorOutcome.Refused -> left.shared
            }.toMutableList()
            for (i in 0..left.shared.size) {
                val tried = own + taking
                val probe = draft()
                val removed = clear(probe, tried)
                val result = if (removed is GameErrorOutcome.Refused) removed else Build.build(acquisition, probe, env, recording = false)
                if (result is GameErrorOutcome.Done) {
                    if (tried.isNotEmpty() && tried != clearing) {
                        again(tried).first.acquisition?.let {
                            acquisition = it
                            clearing = tried
                        }
                    }
                    break
                }
                val blocking = when (val error = (result as GameErrorOutcome.Refused).error) {
                    is GameError.TrackConflict -> TrackEdgeID(error.edge)
                    is GameError.TrackTooClose -> TrackEdgeID(error.edge)
                    else -> break
                }
                if (blocking !in left.shared || blocking in taking) break
                taking.add(blocking)
            }
        }
        val bought = acquisition.copy(clearing = clearing)
        return when (val result = Build.build(bought, draft(), env)) {
            is GameErrorOutcome.Done -> Offer(line, bought, result.value.price)
            is GameErrorOutcome.Refused -> Offer(line, problem = Planning.Problem.BUILD, error = result.error)
        }
    }
}
