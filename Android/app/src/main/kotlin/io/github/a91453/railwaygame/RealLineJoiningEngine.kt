package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.HighSpeedDemoEngine.Span
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldPath
import io.github.a91453.railwaygame.HighSpeedDemoEngine.WorldVector
import io.github.a91453.railwaygame.HighSpeedDemoEngine.orRefuse
import io.github.a91453.railwaygame.HighSpeedDemoEngine.refusing
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference
import java.util.TreeMap
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decision 2204: 1:1 Android port of iOS's `GamePresentation/RealLineJoining.swift`:
 * how a real line bought later is joined to another line's track. A line
 * leaving another's at a shared island (decisions 862, 885, 1067), one running
 * on from another's end (decisions 1032, 1279, 1301), one leaving a street the
 * two share (decision 1255), and one that runs on another's track between its
 * own stations over two flying junctions (decisions 1281, 1289, 1307, 1397).
 *
 * What the file reads of others on iOS is ported here only as far as it reads
 * it: a piece of track to lay ([Piece]) and where a line joins ([Joining]) of
 * `RealLineAcquisition.swift`, the shared stretches of
 * `RealLineSharedCorridor.swift` ([SharedCorridorSpec], [SharedCorridor]) and
 * `NetworkBuilding.groundCover(of:)`. The plane geometry is
 * [HighSpeedDemoEngine]'s, the game's state and commands decision 2197's.
 *
 * The real lines' own catalogue and drawings are not on Android yet, so what
 * Swift reads off a `RealBranchLine` or the traced railways is an argument:
 * [LineEnds] for [joinedTracks], [CorridorLine] and the drawn ways for
 * [corridorPlan].
 */
internal object RealLineJoiningEngine {
    // region Constants

    private const val METRE = CatalogWorldFrame.UNITS_PER_METRE

    /** iOS `HighSpeedDemo.trackOffset`. */
    private const val TRACK_OFFSET = HighSpeedDemoEngine.TRACK_OFFSET

    private const val SPLIT = GameWorldEngine.MINIMUM_SPLIT_PIECE

    /** How far the track of a line leaving another's runs on along that track's way first (`RealLineAcquisition.joinLead`). */
    const val JOIN_LEAD = 30 * METRE

    /** iOS `RealLineAcquisition.junctionReach`: how far a station's point may be from the one asked for. */
    const val JUNCTION_REACH = 450 * METRE

    /** iOS `RealLineLaying.laneReach`. */
    const val LANE_REACH = 40 * METRE

    /** iOS `NetworkDiamond.minimumSine`: a diamond is laid no flatter than 1 in 4. */
    const val MINIMUM_SINE = 0.25

    /** Decision 1255: `throughNear`, `throughAcross`, `throughOffset`, `throughEase`, `throughShared`, `throughBack`. */
    const val THROUGH_NEAR = 120 * METRE
    const val THROUGH_ACROSS = 180 * METRE
    const val THROUGH_OFFSET = 10 * METRE
    const val THROUGH_EASE = 45 * METRE
    const val THROUGH_SHARED = 211 * METRE
    const val THROUGH_BACK = 280 * METRE

    /** Decision 2386: how far past the station [partingSplit] follows the two drawings, how far apart they have parted, and how far on it tries its turnouts. */
    const val PARTING_REACH = 1_200 * METRE
    const val PARTING_APART = 0.75 * METRE
    const val PARTING_TRIES = 100 * METRE

    /** Decisions 1032, 1279: how far from its station the track run on past its platforms may end (`continuingReach`). */
    const val CONTINUING_REACH = 1_000 * METRE

    /** Decision 1281: 17 degrees' cosine, sine and the tangent of its half (`corridorCrossing`). */
    const val CROSSING_COSINE = 0.956305
    const val CROSSING_SINE = 0.292372
    const val CROSSING_HALF_TANGENT = 0.149451

    /** Decision 1281: how far a line's own track is from the other's for the two to be joined (`corridorApart`). */
    val CORRIDOR_APART = Span(7 * METRE, 60 * METRE)

    /** Decision 2612: how far apart the outer two of four tracks are, from between stations (15 m) to two islands (27 m) (`corridorOuterApart`). */
    val CORRIDOR_OUTER_APART = Span(12 * METRE, 30 * METRE)

    /** Decision 2612: how much further on than it need be a track of a junction may come onto the other line's, for a node that one has (`corridorNodeReach`). */
    const val CORRIDOR_NODE_REACH = 320 * METRE

    /** Decision 1281: `corridorTogether`, `corridorStep`, `corridorLeast`, `corridorTries`. */
    const val CORRIDOR_TOGETHER = 25 * METRE
    const val CORRIDOR_STEP = 60 * METRE
    const val CORRIDOR_LEAST = 4_000 * METRE

    /** Decision 2386: how far from the station two hosts share their tracks may meet (`corridorChainReach`). */
    const val CORRIDOR_CHAIN_REACH = 1_000 * METRE
    const val CORRIDOR_TRIES = 36

    /**
     * Decision 2305: `corridorTurnoutStep`, `corridorTurnoutTries`, `corridorTurnoutApart`, `corridorTurnoutLengths`,
     * `corridorTurnoutNodes`, `corridorTurnoutParts` and `corridorTurnoutBeside`.
     */
    const val TURNOUT_STEP = 20 * METRE
    const val TURNOUT_TRIES = 150
    val TURNOUT_APART = Span(4.6 * METRE, 10 * METRE)
    val TURNOUT_LENGTHS = listOf(150, 200, 250).map { it * METRE }
    val TURNOUT_NODES = Span(140 * METRE, 380 * METRE)
    const val TURNOUT_PARTS = 5_000 * METRE
    const val TURNOUT_BESIDE = 200 * METRE

    /** How far beside a path a point of another track counts as crossing it (`crossingReach`), and the highest rise (`TrackRise.highest`). */
    private const val CROSSING_REACH = TRACK_OFFSET + 4 * METRE
    private const val HIGHEST_RISE = 56 * METRE

    /** The hosts of iOS `RealBranchLine.partingLines`. */
    private val PARTING_HOSTS = setOf("jrwest:R", "nankai:NK")

    /** Decision 1281: how the nearer track passes over the other line's two (`corridorFlyover`). */
    const val FLYOVER_HEIGHT = 9 * METRE
    const val FLYOVER_STRIDE = 64 * METRE
    const val FLYOVER_STRIDES = 24
    const val FLYOVER_GRADE = 0.028
    const val FLYOVER_STEEPEST = 0.034
    const val FLYOVER_BESIDE = TRACK_OFFSET
    const val FLYOVER_TURNOUT = 80 * METRE

    // endregion

    // region What the file reads of `RealLineAcquisition.swift`

    /** A node of a piece built before (`RealLineAcquisition.NodeAt`). */
    data class NodeAt(val piece: Int, val node: Int)

    /** A stretch of track to lay (`RealLineAcquisition.Piece`). */
    data class Piece(
        val nodes: List<WorldCoordinate>,
        val start: NodeAt?,
        val end: NodeAt?,
        val curves: List<TrackClearanceCurve>,
        val distances: List<Double>,
        val structure: TrackProfileStructure,
        val together: Boolean,
        val ground: List<CatalogPlanPoint>,
        /** Whether its first node is one the world already has. */
        val startsOnTrack: Boolean? = null,
        /** Its nodes that stand on a track the world already has, which is split there. */
        val crossings: List<Int>? = null,
        /** What carries each edge, where some differ from [structure]. */
        val structures: List<TrackProfileStructure>? = null,
        val mountain: Boolean? = null,
        val folds: List<Fold>? = null,
        val gaps: List<Gap>? = null,
        val lane: LineRunsEngine.RunLane? = null,
        val up: Boolean? = null,
    ) {
        data class Fold(val edge: Int, val turnout: Int)

        data class Gap(val from: Int, val to: Int)

        /**
         * Decision 1255: the piece with its first node taken from [start] and
         * its last from [end] (`with(start:end:)`); as on iOS, without its lane.
         */
        fun with(start: NodeAt?, end: NodeAt?): Piece = copy(start = start, end = end, lane = null, up = null)
    }

    /** A line whose trains run on the track of [line] as far as its stop [stop] (`RealLineAcquisition.Joining`). */
    data class Joining(
        val line: String,
        val stop: Int,
        /** The station's platform on the track left, by its edge's far node. */
        val at: WorldCoordinate,
        /** The platform track its trains coming back take there; `null` where they take [at]'s both ways. */
        val inbound: WorldCoordinate? = null,
    )

    /** What the file reads of a line's real timetable (iOS `RealLineRuns`). */
    data class LineRuns(
        val stops: List<String>,
        /** The trainsets standing at each station at midnight. */
        val overnight: Map<String, Int> = emptyMap(),
        /** The tracks with a platform each station needs. */
        val tracks: Map<String, Int> = emptyMap(),
    )

    /** Where GameCore surveys the ground under an edge: the middle of each pricing length (`NetworkBuilding.surveyedPoints(of:)`). */
    fun surveyedPoints(geometry: TrackGeometry): List<CatalogPlanPoint> {
        val points = ArrayList<CatalogPlanPoint>()
        var start = 0L
        while (start < geometry.length) {
            val end = min(geometry.length, start + GameEconConstructionCosts.TRACK_PRICING_LENGTH)
            points += geometry.location((start + end) / 2).position.plan
            start = end
        }
        return points
    }

    /** [surveyedPoints], and a corner of the square round each wherever it is in another block (`NetworkBuilding.groundCover(of:)`). */
    fun groundCover(geometry: TrackGeometry): List<CatalogPlanPoint> {
        val surveyed = surveyedPoints(geometry)
        val half = GameEconConstructionCosts.TRACK_PRICING_LENGTH / 2 + METRE.toLong()
        fun block(point: CatalogPlanPoint) = LandBlock(point.y / LandBlocksEngine.BLOCK_LENGTH, point.x / LandBlocksEngine.BLOCK_LENGTH)
        val blocks = surveyed.mapTo(HashSet(), ::block)
        val corners = ArrayList<CatalogPlanPoint>()
        for (point in surveyed) {
            for (dx in longArrayOf(-half, half)) {
                for (dy in longArrayOf(-half, half)) {
                    val corner = CatalogPlanPoint(point.x + dx, point.y + dy)
                    // West or north of the world's origin is off the map.
                    if (corner.x < 0 || corner.y < 0 || !blocks.add(block(corner))) continue
                    corners += corner
                }
            }
        }
        return surveyed + corners
    }

    // endregion

    // region Reading the world

    private fun geometry(world: GameWorldEngine.GameWorld, id: TrackEdgeID): TrackGeometry? = world.network.geometry(id)

    private fun platforms(world: GameWorldEngine.GameWorld, id: StationID): List<TrackPlatform> = world.network.platformsOf(id)

    private fun acquisition(world: GameWorldEngine.GameWorld, realLine: String): LineAcquisitionEngine.LineAcquisition? =
        world.acquisitions.firstOrNull { it.realLine == realLine }

    private fun line(world: GameWorldEngine.GameWorld, id: Long?): GameWorldEngine.ServiceLine? =
        id?.let { GameWorldEngine.line(world, GameWorldEngine.LineID(it)) }

    private fun WorldCoordPlanVector.vector(): WorldVector = WorldVector(dx.toDouble(), dy.toDouble())

    private fun preferences(line: GameWorldEngine.ServiceLine): List<LineRoutePreference> =
        line.routePreferences + line.patterns.flatMap { it.routePreferences }

    /** The company's station nearest [point], no depot, within [JUNCTION_REACH]. */
    private fun station(world: GameWorldEngine.GameWorld, point: WorldVector): Station? =
        world.stations.filter { !it.isDepot && (WorldVector(it.point) - point).length <= JUNCTION_REACH }
            .minByOrNull { (WorldVector(it.point) - point).length }

    /** What the route search reads of [world] (`GameWorld.path(from:toStation:)`): its network and its lines, never its trains. */
    internal fun ways(world: GameWorldEngine.GameWorld): ServicePathEngine.World {
        val network = world.network
        fun span(span: TrackSpan) = LoopCrossingResource.Span(span.edge.number, span.start, span.end)
        return ServicePathEngine.World(
            base = DepotEngine.World(
                network = GameWorldEngine.toRailwayTrainsNetwork(network).ways,
                stations = world.stations.map { DeadlockDetStation(it.id.rawValue, it.isDepot) },
                lines = world.lines.map { DepotEngine.Line(toEmptyRun(it), it.depots.map { depot -> depot.rawValue }) },
                now = world.clock.now,
                isTrafficControlEnabled = world.isTrafficControlEnabled,
                blockSections = world.blockSections,
                flexDispatch = world.flexDispatch,
                passesHeldTrains = world.passesHeldTrains,
            ),
            geometry = KeepLeftNetwork(
                nodes = network.nodes.map { node ->
                    KeepLeftNode(
                        node.id.number, node.position,
                        node.ends.map { end -> KeepLeftNodeEnd(end.edge.number, end.direction, end.exits.map { it.number }) },
                    )
                },
                edges = network.edges.map { KeepLeftEdge(it.id.number, it.from.number, it.to.number) },
            ),
            speeds = CurveSpeedNetwork(network.edges.map { CurveSpeedEdge(it.id.number, it.length, it.speedLimits) }),
            keepLeft = world.keepLeft,
            curveSpeedLimits = world.curveSpeedLimits,
            linesKeepingRight = world.lines.filter { it.keepsRight }.mapTo(HashSet()) { it.id.rawValue },
            closed = network.closedEdges.mapTo(HashSet()) { it.number },
            closing = network.closingEdges.mapTo(HashSet()) { it.number },
            foulingSpans = network.foulingSpans.entries.associate { (key, others) -> span(key) to others.mapTo(HashSet(), ::span) },
        )
    }

    private fun toEmptyRun(line: GameWorldEngine.ServiceLine): EmptyRunPlatLine = EmptyRunPlatLine(
        id = line.id.rawValue,
        stops = line.stops.map { it.rawValue },
        routePreferences = line.routePreferences.map { it.toEmptyRunPlat() },
        patterns = line.patterns.map { pattern ->
            EmptyRunPlatPattern(pattern.calls, pattern.routePreferences.map { it.toEmptyRunPlat() }, pattern.trains.map { it.rawValue })
        },
        trains = line.trains.map { it.rawValue },
        isRing = line.isRing,
        runs = line.runs.map { run ->
            EmptyRunPlatLineRun(
                run.from, run.to, run.times.map { EmptyRunPlatRunTime(it.arrival, it.departure) }, run.days, run.way, run.passes,
                run.lane?.toEmptyRunPlat(),
            )
        },
        runDays = line.runDays,
        runHours = line.runHours?.let { EmptyRunPlatRunHours(it.first, it.last) },
    )

    private fun traversal(way: InterlockingTraversal): TrackTraversal = TrackTraversal(
        TrackEdgeID(way.edge),
        if (way.direction == InterlockingDirection.FORWARD) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD,
    )

    // endregion

    // region Leaving a street the two lines share (decision 1255)

    /** A turnout: a point on the company's track, and the way the track runs there. */
    data class Turnout(val at: WorldCoordinate, val way: WorldVector)

    /** Where a line leaves the other's track to the right (what `throughSplit` answers). */
    class ThroughSplit(
        val path: WorldPath,
        val first: Turnout,
        val second: Turnout,
        /** The near track's edges, which the second track crosses. */
        val crossed: Set<TrackEdgeID>,
        /** Decision 2386: how far along [path] the second track crosses the near one, and the height there. */
        val crossing: Pair<Double, Long>? = null,
    )

    /**
     * Decision 1255: where on the company's track [theirs] a line leaving it
     * to the right leaves it, past the station whose platform tracks end at
     * [near] and [across] (`throughSplit(traced:near:across:theirs:end:in:)`).
     */
    fun throughSplit(
        traced: WorldPath,
        near: WorldCoordinate,
        across: WorldCoordinate,
        theirs: Set<TrackEdgeID>,
        end: List<WorldVector>,
        world: GameWorldEngine.GameWorld,
    ): ThroughSplit? {
        if (traced.length <= THROUGH_BACK + 60 * METRE) return null
        val start = WorldVector(near.plan)
        // The side it leaves to: away from the far track.
        val side = if (traced.tangent(0.0).normal.dot(WorldVector(across.plan) - start) > 0) -1.0 else 1.0
        val first = onTrack(traced.point(THROUGH_NEAR), theirs, world) ?: return null
        val second = onTrack(
            traced.point(THROUGH_ACROSS) - traced.tangent(THROUGH_ACROSS).normal * (side * TRACK_OFFSET), theirs, world,
        ) ?: return null
        if (first.edge == second.edge) return null
        // The near track's edges: those within the stretch whose middle lies on the drawing.
        val nearEdges = theirs.filterTo(HashSet()) { id ->
            val points = geometry(world, id)?.points ?: return@filterTo false
            val middle = points.getOrNull(points.size / 2) ?: return@filterTo false
            val point = WorldVector(middle.plan)
            (point - start).length < THROUGH_BACK + 60 * METRE && traced.nearest(point).away < 1.5 * METRE
        }
        if (first.edge !in nearEdges || second.edge in nearEdges) return null
        val points = arrayListOf(WorldVector(first.at.plan))
        val from = THROUGH_NEAR + 12 * METRE
        var count = 0
        while (from + count * (10 * METRE) <= THROUGH_BACK) {
            val distance = from + count * (10 * METRE)
            val share = when {
                distance < THROUGH_NEAR + THROUGH_EASE -> (distance - THROUGH_NEAR) / THROUGH_EASE
                distance <= THROUGH_SHARED -> 1.0
                else -> max(0.0, (THROUGH_BACK - distance) / (THROUGH_BACK - THROUGH_SHARED))
            }
            points += traced.point(distance) + traced.tangent(distance).normal * (side * THROUGH_OFFSET * share)
            count += 1
        }
        for (index in traced.points.indices) if (traced.distances[index] > THROUGH_BACK) points += traced.points[index]
        return ThroughSplit(WorldPath(points + end), Turnout(first.at, first.way), Turnout(second.at, second.way), nearEdges)
    }

    /**
     * Decision 2386: where on the company's track [theirs] a line drawn on it
     * past the station it leaves (Kansai's two airport lines) leaves it to the
     * right: where the two drawings part, clear of the crossovers its trains
     * turn back over, not at a set distance as [throughSplit]. Its first track
     * runs straight on along its drawing [traced] as the near track turns away
     * from under it; its second from the far track beside, over the near one on
     * a diamond (`partingSplit(traced:near:across:theirs:end:in:)`).
     */
    fun partingSplit(
        traced: WorldPath,
        near: WorldCoordinate,
        across: WorldCoordinate,
        theirs: Set<TrackEdgeID>,
        end: List<WorldVector>,
        world: GameWorldEngine.GameWorld,
    ): ThroughSplit? {
        val start = WorldVector(near.plan)
        val side = if (traced.tangent(0.0).normal.dot(WorldVector(across.plan) - start) > 0) -1.0 else 1.0
        val reach = min(PARTING_REACH, traced.length - 200 * METRE)
        if (reach <= 0) return null
        val tracks = theirs.sorted().mapNotNull { id ->
            val path = WorldPath((geometry(world, id) ?: return@mapNotNull null).points.map { WorldVector(it.plan) })
            if (path.nearest(start).away < reach + path.length) id to path else null
        }
        val step = 5 * METRE
        var parts = -1.0
        var count = 0
        while (count * step <= reach) {
            val point = traced.point(count * step)
            if (tracks.any { it.second.nearest(point).away < PARTING_APART }) parts = count * step
            count += 1
        }
        if (parts < 0 || parts >= reach - step) return null
        // The first's turnout, there or the nearest before it that fits.
        var turnout: TrackPoint? = null
        var firstAlong = 0.0
        count = 0
        while (turnout == null && count * step <= min(PARTING_TRIES, parts)) {
            firstAlong = parts - count * step
            turnout = onTrack(traced.point(firstAlong), theirs, world, orLeft = true)
            count += 1
        }
        val first = turnout ?: return null
        // The track across, and the near one's edges from the turnout on.
        fun lies(track: WorldPath, offset: Double) = listOf(0.0, 0.25, 0.5, 0.75, 1.0).any { share ->
            val point = track.point(track.length * share)
            val on = traced.nearest(point)
            on.along > firstAlong - track.length && on.along > 0 && on.along < parts + PARTING_APART &&
                abs((point - traced.point(on.along)).dot(traced.tangent(on.along).normal) + side * offset) < 1.5 * METRE
        }
        val nearEdges = tracks.filter { lies(it.second, 0.0) }.mapTo(HashSet()) { it.first }
        nearEdges += first.edge
        val far = tracks.filter { it.first !in nearEdges && lies(it.second, TRACK_OFFSET) }
        val farEdges = far.mapTo(HashSet()) { it.first }
        // The second's turnout, the nearest to the first's from which it crosses the near track no flatter than a diamond may be laid.
        count = 0
        while (count * step <= PARTING_TRIES) {
            val along = parts + count * step
            count += 1
            val point = traced.point(along)
            val nearest = far.map { (_, track) -> track.point(track.nearest(point).along) }.minByOrNull { (it - point).length } ?: continue
            val second = onTrack(nearest, farEdges, world, orLeft = true) ?: continue
            val way = if (second.way.dot(traced.tangent(along)) > 0) second.way else second.way.reversed
            val from = WorldVector(second.at.plan)
            for (metres in 30..75 step 5) {
                val ahead = metres * METRE
                val onto = traced.point(along + ahead) - traced.tangent(along + ahead).normal * (side * TRACK_OFFSET)
                val handle = (onto - from).length / 3
                val curve = TrackClearanceCurve.Cubic((from + way * handle).plan, (onto - traced.tangent(along + ahead) * handle).plan)
                val shape = TrackGeometry.of(second.at, onto.coordinate(second.at.z), curve) ?: continue
                val drawn = WorldPath(shape.points.map { WorldVector(it.plan) })
                val crossing = nearEdges.sorted().firstNotNullOfOrNull { flatCrossing(drawn, it, world, orLeft = true) } ?: continue
                if (crossing.along <= HighSpeedDemoEngine.SHORTEST_EDGE / 2 || crossing.along >= drawn.length - 5 * METRE) continue
                val points = arrayListOf(WorldVector(first.at.plan))
                for (index in traced.points.indices) if (traced.distances[index] > firstAlong + 12 * METRE) points += traced.points[index]
                val path = WorldPath(points + end)
                return ThroughSplit(path, Turnout(first.at, first.way), Turnout(second.at, second.way), nearEdges,
                    path.nearest(WorldVector(crossing.at.plan)).along to crossing.at.z)
            }
        }
        return null
    }

    /** A point of the company's track, the way it runs there, and its edge. */
    data class TrackPoint(val at: WorldCoordinate, val way: WorldVector, val edge: TrackEdgeID)

    /**
     * Decision 1255: the point of the company's track [among] nearest [point],
     * sampled every half metre (`onTrack(nearest:among:in:)`); `null` within a
     * junction's reach of either of the edge's ends, or more than 3 m off.
     * Decision 1297: the edge with the lowest ID wins a tie.
     * Decision 2386: with [orLeft], at the plain node standing there (joining
     * two edges, within a metre): where the line's own turnout was, its
     * purchase taken back and made again.
     */
    fun onTrack(point: WorldVector, among: Set<TrackEdgeID>, world: GameWorldEngine.GameWorld, orLeft: Boolean = false): TrackPoint? {
        var least = Double.POSITIVE_INFINITY
        var best: TrackPoint? = null
        var bestChainage = 0L
        var bestLength = 0L
        for (id in among.sorted()) {
            val geometry = geometry(world, id) ?: continue
            var chainage = -32L
            while (chainage + 32 <= geometry.length) {
                chainage += 32
                val location = geometry.location(chainage)
                val distance = (WorldVector(location.position.plan) - point).length
                if (distance < least) {
                    least = distance
                    best = TrackPoint(location.position, location.direction.vector().unit, id)
                    bestChainage = chainage
                    bestLength = geometry.length
                }
            }
        }
        val found = best
        val edge = found?.let { world.network.edge(it.edge) }
        if (orLeft && edge != null && least <= 3 * METRE) {
            for ((end, id) in listOf(0L to edge.from, bestLength to edge.to)) {
                if (abs(bestChainage - end) >= SPLIT) continue
                val node = world.network.node(id) ?: continue
                if (node.ends.size != 2 || (WorldVector(node.position.plan) - WorldVector(found.at.plan)).length > METRE) continue
                return TrackPoint(node.position, found.way, found.edge)
            }
        }
        return best?.takeIf { least <= 3 * METRE && bestChainage >= SPLIT && bestLength - bestChainage >= SPLIT }
    }

    /** The piece laid over a diamond, and the first of the old piece's nodes it keeps. */
    data class CrossingPiece(val piece: Piece, val kept: Int)

    private fun bezier(p: List<WorldVector>, t: Double): WorldVector {
        val u = 1 - t
        return p[0] * (u * u * u) + p[1] * (3 * u * u * t) + p[2] * (3 * u * t * t) + p[3] * (t * t * t)
    }

    /** Splits the cubic [q] at [s]: its left and its right. */
    private fun split(q: List<WorldVector>, s: Double): Pair<List<WorldVector>, List<WorldVector>> {
        fun lerp(x: WorldVector, y: WorldVector): WorldVector = x + (y - x) * s
        val a1 = lerp(q[0], q[1])
        val b1 = lerp(q[1], q[2])
        val c1 = lerp(q[2], q[3])
        val a2 = lerp(a1, b1)
        val b2 = lerp(b1, c1)
        val mid = lerp(a2, b2)
        return listOf(q[0], a1, a2, mid) to listOf(mid, b2, c1, q[3])
    }

    /**
     * Decision 1255: the second track [piece] of a line leaving the other's
     * to the right, laid from [start] on the other line's far track over one
     * of its near track's edges [crossed] on a diamond, onto the piece 20 to
     * 80 m on (`crossingFromAcross(_:from:over:in:)`).
     */
    fun crossingFromAcross(piece: Piece, start: Turnout, crossed: Set<TrackEdgeID>, world: GameWorldEngine.GameWorld): CrossingPiece? {
        val from = WorldVector(start.at.plan)
        val over = crossed.sorted()
        for (edge in 0 until min(piece.nodes.size - 1, piece.curves.size)) {
            val a = WorldVector(piece.nodes[edge].plan)
            val b = WorldVector(piece.nodes[edge + 1].plan)
            val controls = when (val curve = piece.curves[edge]) {
                is TrackClearanceCurve.Cubic -> listOf(a, WorldVector(curve.control1), WorldVector(curve.control2), b)
                TrackClearanceCurve.Straight -> listOf(a, a + (b - a) * (1.0 / 3), a + (b - a) * (2.0 / 3), b)
            }
            for (step in 1 until 40) {
                val t = step.toDouble() / 40
                val onto = bezier(controls, t)
                val ahead = (onto - from).length
                if (ahead < 20 * METRE || ahead > 80 * METRE) continue
                val tangent = (bezier(controls, min(1.0, t + 0.001)) - bezier(controls, max(0.0, t - 0.001))).unit
                val way = if ((onto - from).dot(start.way) > 0) start.way else start.way.reversed
                if (tangent.dot(way) <= 0) continue
                val reach = ahead / 3
                val p = listOf(from, from + way * reach, onto - tangent * reach, onto)
                val z = piece.nodes[edge].z + ((piece.nodes[edge + 1].z - piece.nodes[edge].z).toDouble() * t).toLong()
                val ontoAt = onto.coordinate(z)
                val geometry = TrackGeometry.of(start.at, ontoAt, TrackClearanceCurve.Cubic(p[1].plan, p[2].plan)) ?: continue
                val drawn = WorldPath(geometry.points.map { WorldVector(it.plan) })
                val found = over.firstNotNullOfOrNull { id ->
                    flatCrossing(drawn, id, world)?.takeIf { it.along > 2 * METRE && it.along < drawn.length - 2 * METRE }
                } ?: continue
                // The Bézier parameter at the crossing: the nearest of fine samples, so the two halves meet there with one tangent.
                val target = WorldVector(found.at.plan)
                var s = 0.5
                var best = Double.POSITIVE_INFINITY
                for (k in 0..4000) {
                    val u = k.toDouble() / 4000
                    val d = (bezier(p, u) - target).length
                    if (d < best) {
                        best = d
                        s = u
                    }
                }
                val (left, right) = split(p, s)
                val rest = split(controls, t).second
                // Both halves' handles on one line through the crossing as laid, on the crossed track.
                var cross = found.at
                val under = edgeUnder(found.at, world)
                val crossedGeometry = under?.let { geometry(world, it.edge) }
                if (under != null && crossedGeometry != null) {
                    val point = crossedGeometry.location(under.distance).position
                    cross = WorldCoordinate(point.x, point.y, found.at.z)
                }
                val x = WorldVector(cross.plan)
                val through = (right[1] - left[2]).unit
                val inHandle = x - through * (left[3] - left[2]).length
                val outHandle = x + through * (right[1] - right[0]).length
                val base = piece.distances.firstOrNull() ?: 0.0
                val laid = Piece(
                    nodes = listOf(start.at, cross, ontoAt) + piece.nodes.drop(edge + 1),
                    start = null,
                    end = piece.end,
                    curves = listOf(
                        TrackClearanceCurve.Cubic(left[1].plan, inHandle.plan),
                        TrackClearanceCurve.Cubic(outHandle.plan, right[2].plan),
                        TrackClearanceCurve.Cubic(rest[1].plan, rest[2].plan),
                    ) + piece.curves.drop(edge + 1),
                    distances = listOf(base, base + (target - from).length, base + drawn.length) + piece.distances.drop(edge + 1),
                    structure = piece.structure,
                    together = piece.together,
                    ground = listOf(start.at.plan, cross.plan, ontoAt.plan) + groundCover(geometry) + piece.ground,
                    crossings = listOf(0, 1),
                    structures = piece.structures?.let { listOf(it[edge], it[edge], it[edge]) + it.drop(edge + 1) },
                    mountain = piece.mountain,
                )
                return CrossingPiece(laid, edge + 1)
            }
        }
        return null
    }

    // endregion

    // region Leaving a shared station (decisions 862, 885, 1067)

    /** Where a line leaves the company's station (what `leavingNode` answers). */
    data class Leaving(
        val station: StationID,
        val node: WorldCoordinate,
        val way: WorldVector,
        /** The far end of the platform track across the station, and the edge it runs on along. */
        val across: Across,
        val onward: TrackEdgeID,
    ) {
        data class Across(val node: WorldCoordinate, val way: WorldVector, val onward: TrackEdgeID)
    }

    private class LeavingCandidate(val node: WorldCoordinate, val way: WorldVector, val onward: WorldVector, val edge: TrackEdgeID)

    /**
     * Where a line leaves the company's station nearest [point] toward [next]
     * (`leavingNode(at:toward:in:)`): the far end of the platform track on the
     * side the line leaves toward, and of the one across the station.
     */
    fun leavingNode(point: WorldVector, next: WorldVector, world: GameWorldEngine.GameWorld): Leaving? {
        val station = station(world, point) ?: return null
        val centre = WorldVector(station.point)
        val candidates = ArrayList<LeavingCandidate>()
        for (platform in platforms(world, station.id)) {
            val edge = world.network.edge(platform.edge) ?: continue
            val geometry = geometry(world, platform.edge) ?: continue
            for (atEnd in listOf(true, false)) {
                val id = if (atEnd) edge.to else edge.from
                val node = world.network.node(id) ?: continue
                val along = geometry.location(if (atEnd) geometry.length else 0L).direction.vector().unit
                val way = if (atEnd) along else along.reversed
                val position = WorldVector(node.position.plan)
                if (way.dot(next - position) <= 0) continue
                val other = world.network.edges.filter { it.id != edge.id && (it.from == id || it.to == id) }.singleOrNull() ?: continue
                val far = world.network.node(if (other.from == id) other.to else other.from) ?: continue
                candidates += LeavingCandidate(node.position, way, (WorldVector(far.position.plan) - position).unit, other.id)
            }
        }
        if (candidates.size <= 1) return null
        val zero = WorldVector(0.0, 0.0)
        val way = candidates.fold(zero) { sum, candidate -> sum + candidate.way }.unit
        val onward = candidates.fold(zero) { sum, candidate -> sum + candidate.onward }.unit
        val lateral = way.normal
        // Positive where the line leaves to the lateral's side of the way the station's track runs on.
        val leaves = ((next - centre).unit - onward).dot(lateral)
        if (leaves == 0.0) return null
        // `+ 0.0`: 0 and -0 are equal to Swift's `<`, not to Kotlin's order.
        fun side(candidate: LeavingCandidate): Double = (WorldVector(candidate.node.plan) - centre).dot(lateral) * leaves + 0.0
        val best = candidates.maxBy(::side)
        val far = candidates.minBy(::side)
        if (far.node == best.node) return null
        return Leaving(station.id, best.node, best.way, Leaving.Across(far.node, far.way, far.edge), best.edge)
    }

    /**
     * Where the trains of a line laid only from where it leaves the other's
     * track stand overnight, by its stops' names
     * (`overnightOnOwnTrack(_:stops:tracks:elsewhere:)`).
     */
    fun overnightOnOwnTrack(full: LineRuns, stops: List<String>, tracks: Map<String, Int>, elsewhere: Int = 0): Map<String, Int> {
        var left = full.overnight.values.sum() - elsewhere
        val last = stops.lastOrNull() ?: return emptyMap()
        val standing = LinkedHashMap<String, Int>()
        val atEnd = min(left, tracks[last] ?: 1)
        standing[last] = atEnd
        left -= atEnd
        for (name in stops.drop(1).dropLast(1).reversed()) {
            if (left <= 0) continue
            standing[name] = 1
            left -= 1
        }
        return standing.filterValues { it > 0 }
    }

    /**
     * The platforms a line on the track of the line it joins takes at that
     * line's stations, by the line's stops
     * (`routesOnTrack(of:stations:keepingRight:in:)`).
     */
    fun routesOnTrack(
        joins: Joining,
        stations: List<StationID>,
        world: GameWorldEngine.GameWorld,
        keepingRight: Boolean = true,
    ): GameErrorOutcome<List<LineRoutePreference>> {
        val refused = GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        // Decision 1032: at its first stop, the other line's platforms it takes there, both ways.
        if (joins.stop == 0) {
            if (stations.size <= 1) return refused
            val other = acquisition(world, joins.line)?.line ?: return refused
            var platforms = platformsAtJoinedEnd(stations[0], GameWorldEngine.LineID(other), world)
            val end = stations.size - 1
            var leaving = leavingWalk(joins.inbound ?: joins.at, joins.line, stations[1], end, end - 1, world)
            // Decision 2386: Kansai's airport lines turn back on the loops beside the platform that walk begins on, and a walk
            // holds only for a train on it: only the platform it leads to is named. The outer loop first, whose turnout is the
            // farther out: a train to or from it takes less of the main line.
            val walk = leaving
            if (walk != null && joins.line in PARTING_HOSTS && platforms.none { it.edge == walk.tracks.firstOrNull()?.edge }) {
                leaving = LineRoutePreference(walk.from, walk.to, platform = walk.platform)
                platforms = platforms.reversed()
            }
            val platform = platforms.firstOrNull() ?: return refused
            return GameErrorOutcome.Done(
                listOfNotNull(LineRoutePreference(end - 1, end, platform = platform, alternates = platforms.drop(1)), leaving),
            )
        }
        fun platform(node: WorldCoordinate): TrackPlatform? = platforms(world, stations[joins.stop]).firstOrNull { platform ->
            world.network.edge(platform.edge)?.let { edge -> listOf(edge.from, edge.to).any { world.network.node(it)?.position == node } } ?: false
        }
        if (joins.stop !in stations.indices) return refused
        val other = line(world, acquisition(world, joins.line)?.line) ?: return refused
        val first = platform(joins.at) ?: return refused
        val second = if (joins.inbound == null) first else platform(joins.inbound) ?: return refused
        val lineStops = stations.reversed()
        val leaving = lineStops.size - 1 - joins.stop
        // Decisions 885, 1067: coming back from its terminal's side on the second track when keeping right, or on the first keeping left.
        val routes = listOf(leaving - 1, leaving + 1).filter { it in lineStops.indices }
            .mapTo(ArrayList()) { LineRoutePreference(it, leaving, platform = if ((it < leaving) == keepingRight) second else first) }
        val before = stations.take(joins.stop).toSet()
        for (route in other.routePreferences) {
            if (route.from !in other.stops.indices || route.to !in other.stops.indices) continue
            val to = other.stops[route.to]
            if (to !in before) continue
            val i = lineStops.indexOf(other.stops[route.from])
            val j = lineStops.indexOf(to)
            if (i < 0 || j < 0 || abs(i - j) != 1) continue
            if (joins.line == HANSHIN_MAIN && j == lineStops.size - 1) {
                val turnbacks = amagasakiTurnbacks(world, to)
                val turnback = turnbacks.firstOrNull() ?: return refused
                routes += LineRoutePreference(i, j, platform = turnback, alternates = turnbacks.drop(1))
                continue
            }
            // Decision 1307: with its lane.
            routes += LineRoutePreference(i, j, route.tracks, route.platform, route.alternates, route.lane)
        }
        return GameErrorOutcome.Done(routes)
    }

    private const val HANSHIN_MAIN = "hanshin:HS"
    private const val HANSHIN_NAMBA = "hanshin:HSN"

    /**
     * Decision 2386: the legs of a line calling at [stops] into its stop [to],
     * which stands on the platforms of the first of [hosts] that calls there:
     * each way at the platform the host's trains take coming in most nearly the
     * same way, with the ones it lists after it
     * (`routesOnHosts(_:to:stops:runs:in:)`).
     */
    fun routesOnHosts(
        hosts: List<GameWorldEngine.ServiceLine>,
        to: Int,
        stops: List<StationID>,
        runs: List<LineRunsEngine.LineRun>,
        world: GameWorldEngine.GameWorld,
    ): List<LineRoutePreference> {
        val here = stops.getOrNull(to)?.let { GameWorldEngine.station(world, it) }?.let { WorldVector(it.point) } ?: return emptyList()
        val host = hosts.firstOrNull { stops[to] in it.stops } ?: return emptyList()
        val at = host.stops.indexOf(stops[to])
        fun way(other: StationID): WorldVector? {
            val there = GameWorldEngine.station(world, other)?.let { WorldVector(it.point) } ?: return null
            return if ((here - there).length > 0) (here - there).unit else null
        }
        val legs = host.routePreferences.filter { it.to == at && it.from in host.stops.indices }
            .mapNotNull { leg -> way(host.stops[leg.from])?.let { leg to it } }
        val sources = sortedSetOf(to - 1, to + 1)
        for (run in runs) {
            if (run.from == to || to in run.passes || min(run.from, run.to) > to || max(run.from, run.to) < to) continue
            val back = if (run.to >= run.from) to - 1 downTo run.from else to + 1..run.from
            back.firstOrNull { it !in run.passes }?.let(sources::add)
        }
        return sources.filter { it in stops.indices }.mapNotNull { from ->
            val mine = way(stops[from]) ?: return@mapNotNull null
            val best = legs.maxByOrNull { it.second.dot(mine) } ?: return@mapNotNull null
            LineRoutePreference(from, to, platform = best.first.platform, alternates = best.first.alternates)
        }
    }

    /** The two loops outside the Main Line's through platforms (`amagasakiTurnbacks(in:at:)`). */
    fun amagasakiTurnbacks(world: GameWorldEngine.GameWorld, station: StationID): List<TrackPlatform> {
        val main = line(world, acquisition(world, HANSHIN_MAIN)?.line) ?: return emptyList()
        val through = main.routePreferences.mapTo(HashSet()) { it.platform }
        return platforms(world, station).filter { it !in through }.sortedBy { it.edge }
    }

    /**
     * Decision 1032: the leg [from] to [to] of a line whose own two tracks
     * start at [node], the end of [realLine]'s track, named by its walk
     * (`leavingWalk(from:off:to:leg:in:)`).
     */
    fun leavingWalk(node: WorldCoordinate, realLine: String, next: StationID, from: Int, to: Int, world: GameWorldEngine.GameWorld): LineRoutePreference? {
        val theirs = acquisition(world, realLine)?.track.orEmpty().toSet()
        val end = world.network.nodes.firstOrNull { it.position == node } ?: return null
        val edge = world.network.edges.firstOrNull { it.id in theirs && (it.from == end.id || it.to == end.id) } ?: return null
        val first = TrackTraversal(edge.id, if (edge.to == end.id) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD)
        val path = ServicePathEngine.path(ways(world), EmptyRunPlatPosition(first.toInterlocking(), 0L), next.rawValue) ?: return null
        val walk = listOf(first) + path.traversals.map(::traversal)
        val platform = platforms(world, next).firstOrNull { it.edge == walk.last().edge } ?: return null
        return LineRoutePreference(from, to, walk, platform)
    }

    // endregion

    // region Running on from another line's end (decisions 1032, 1279, 1301)

    /** Where a line whose first stop is on another's track joins it (what `continuingNode` answers). */
    data class Continuing(
        val station: StationID,
        val node: WorldCoordinate,
        val way: WorldVector,
        /** Decision 1279: the end of the other track, on the left of the way; `null` with one track running on. */
        val inbound: WorldCoordinate?,
    )

    private class RunOn(val node: WorldCoordinate, val way: WorldVector)

    /**
     * Decision 1032: the end of the track that runs out of the company's
     * station nearest [point] toward [next], past its platform tracks
     * (`continuingNode(at:toward:on:in:)`); only [on]'s track where given.
     */
    fun continuingNode(point: WorldVector, next: WorldVector, world: GameWorldEngine.GameWorld, on: Set<TrackEdgeID>? = null): Continuing? {
        val network = world.network
        val station = station(world, point) ?: return null
        val platformEdges = platforms(world, station.id).map { it.edge }.filterTo(LinkedHashSet()) { on?.contains(it) ?: true }
        if (platformEdges.isEmpty()) return null
        // Decision 1301: measured from the joined line's own platforms.
        val centres = platformEdges.mapNotNull { id ->
            val edge = network.edge(id) ?: return@mapNotNull null
            val from = network.node(edge.from) ?: return@mapNotNull null
            val to = network.node(edge.to) ?: return@mapNotNull null
            (WorldVector(from.position.plan) + WorldVector(to.position.plan)) * 0.5
        }
        val centre = if (centres.isEmpty()) {
            WorldVector(station.point)
        } else {
            centres.fold(WorldVector(0.0, 0.0)) { sum, at -> sum + at } * (1 / centres.size.toDouble())
        }
        fun near(id: TrackNodeID): Boolean = network.node(id)?.let { (WorldVector(it.position.plan) - centre).length <= CONTINUING_REACH } ?: false
        // Whether the track from a node reaches a platform track of the station without leaving its reach.
        fun reachesPlatform(start: TrackNodeID): Boolean {
            val seen = hashSetOf(start)
            val queue = arrayListOf(start)
            while (queue.isNotEmpty()) {
                val id = queue.removeAt(queue.size - 1)
                for (end in network.node(id)?.ends.orEmpty()) {
                    if (end.edge in platformEdges) return true
                    val found = network.edge(end.edge) ?: continue
                    val other = if (found.from == id) found.to else found.from
                    if (near(other) && seen.add(other)) queue += other
                }
            }
            return false
        }
        var best: RunOn? = null
        var least = Double.POSITIVE_INFINITY
        val ends = ArrayList<RunOn>()
        for (node in network.nodes) {
            if (node.ends.size != 1 || !near(node.id)) continue
            val edge = network.edge(node.ends[0].edge) ?: continue
            if (edge.id in platformEdges || on?.contains(edge.id) == false) continue
            val geometry = geometry(world, edge.id) ?: continue
            val atEnd = edge.to == node.id
            val along = geometry.location(if (atEnd) geometry.length else 0L).direction.vector().unit
            val way = if (atEnd) along else along.reversed
            val position = WorldVector(node.position.plan)
            val toward = next - position
            // Out of the station toward the next stop.
            if (toward.length <= 0 || way.dot(toward.unit) <= 0.5 || (position - centre).dot(toward.unit) <= 0) continue
            val away = (position - centre).length
            if (!reachesPlatform(node.id)) continue
            val end = RunOn(node.position, way)
            ends += end
            if (away >= least) continue
            least = away
            best = end
        }
        if (best == null) return null
        // Decision 1279: the other track's end, a track's spacing or so across the way from it.
        val at = WorldVector(best.node.plan)
        val other = ends.filter { end ->
            val across = WorldVector(end.node.plan) - at
            end.node != best.node && abs(across.dot(best.way)) < 30 * METRE && abs(across.dot(best.way.normal)) < 3 * TRACK_OFFSET
        }.minByOrNull { (WorldVector(it.node.plan) - at).length } ?: return Continuing(station.id, best.node, best.way, null)
        // The second track is laid on the left of the way, so it starts from the end on that side.
        return if ((WorldVector(other.node.plan) - at).dot(best.way.normal) < 0) {
            Continuing(station.id, best.node, best.way, other.node)
        } else {
            Continuing(station.id, other.node, other.way, best.node)
        }
    }

    /** What the file reads of a real line's measured depot (`RealLineDepotSite`): its names, and the end whose trains it stables. */
    data class DepotSite(val english: String, val chinese: String, val stablesFor: String?)

    /** iOS's `RealLineDepotSite`s that stable an end's trains (`stablesFor`), by the real line. */
    val STABLING_SITES: Map<String, List<DepotSite>> = mapOf(
        "krtc:KR" to listOf(
            DepotSite("Kaohsiung South Depot", "高雄捷運南機廠", "小港"),
            DepotSite("Kaohsiung North Depot", "高雄捷運北機廠", "岡山車站"),
        ),
        "trtc:Y" to listOf(
            DepotSite("Shisizhang Depot", "十四張機廠", "大坪林"),
        ),
        "kyushushinkansen:KS" to listOf(
            DepotSite("Sendai Sidings", "川內留置線", "鹿兒島中央"),
            DepotSite("Hakata General Rolling Stock Depot", "博多綜合車輛所", "博多"),
        ),
        "kyushushinkansen:KS2" to listOf(
            DepotSite("Kumamoto General Depot", "熊本綜合車輛所", "熊本"),
        ),
        "tokaidoshinkansen:TK" to listOf(
            DepotSite("Torikai Depot", "鳥飼車輛基地", "新大阪"),
        ),
        "sanyoshinkansen:SYK" to listOf(
            DepotSite("Shin-Osaka Sidings", "新大阪引上線", "新大阪"),
        ),
        "kintetsu:A" to listOf(
            DepotSite("Saidaiji Depot", "西大寺檢車區", "大阪難波"),
        ),
        "thsr_sched:THSR" to listOf(
            DepotSite("Zuoying Depot", "左營機廠", "左營"),
        ),
        "tra:北迴線" to listOf(
            DepotSite("Hualien Depot", "花蓮機務段", "花蓮"),
        ),
        "tra:臺東線" to listOf(
            DepotSite("Taitung Depot", "臺東機務分段", "臺東"),
        ),
    )

    /** Decision 1279: [line]'s depots that stable the trains of its end [name] overnight (`depotsStabling(_:of:in:)`). */
    fun depotsStabling(
        name: String,
        line: GameWorldEngine.LineID,
        world: GameWorldEngine.GameWorld,
        sites: (String) -> List<DepotSite> = { STABLING_SITES[it].orEmpty() },
    ): List<StationID> {
        val realLine = world.acquisitions.firstOrNull { it.line == line.rawValue }?.realLine ?: return emptyList()
        val depots = GameWorldEngine.line(world, line)?.depots ?: return emptyList()
        val names = sites(realLine).filter { it.stablesFor == name }.flatMapTo(HashSet()) { listOf(it.english, it.chinese) }
        return depots.filter { depot -> world.stations.any { it.id == depot && it.name in names } }
    }

    /**
     * Decision 1032: the platforms of [station] that the trains of a line
     * joining [line]'s track there take, best first, at most as many as a leg
     * may name (`platformsAtJoinedEnd(station:line:in:)`).
     */
    fun platformsAtJoinedEnd(station: StationID, line: GameWorldEngine.LineID, world: GameWorldEngine.GameWorld): List<TrackPlatform> {
        val most = LineRoutePreferenceEngine.MAXIMUM_ALTERNATES + 1
        val other = GameWorldEngine.line(world, line) ?: return emptyList()
        // On that line's own track: at a station other lines stop at too, not theirs.
        val track = world.acquisitions.firstOrNull { it.line == line.rawValue }?.track.orEmpty().toSet()
        val all = platforms(world, station).filter { it.edge in track }
        val theirs = preferences(other).flatMap { listOf(it.platform) + it.alternates }.filter { it.station == station.rawValue }
        val reference = theirs.firstOrNull() ?: return emptyList()
        val location = (geometry(world, reference.edge) ?: return emptyList()).location((reference.start + reference.end) / 2)
        val origin = WorldVector(location.position.plan)
        val normal = location.direction.vector().unit.normal
        val taken = theirs.mapTo(HashSet()) { it.edge }
        val sides = all.filter { it.edge !in taken }.mapNotNull { platform ->
            val geometry = geometry(world, platform.edge) ?: return@mapNotNull null
            val middle = WorldVector(geometry.location((platform.start + platform.end) / 2).position.plan)
            platform to (middle - origin).dot(normal)
        }
        // Both ladders at Osaka-Namba lead on to Kintetsu: its first departure uses the spare platform on the outer ladder.
        if (acquisition(world, HANSHIN_NAMBA)?.line == line.rawValue) {
            return sides.sortedByDescending { it.first.edge }.take(most).map { it.first }
        }
        val right = sides.filter { it.second > 0 }
        val left = sides.filter { it.second < 0 }
        return (if (right.size >= left.size) right else left).sortedBy { abs(it.second) }.take(most).map { it.first }
    }

    /**
     * Another line whose trains stop at a platform on the track bought with
     * line [id], or one laid onto that track between its own stations
     * (`lineRunning(onTrackOf:in:)`, decision 1289), if any.
     */
    fun lineRunning(id: GameWorldEngine.LineID, world: GameWorldEngine.GameWorld): GameWorldEngine.ServiceLine? {
        val bought = world.acquisitions.firstOrNull { it.line == id.rawValue } ?: return null
        val track = bought.track?.toSet() ?: return null
        if (track.isEmpty()) return null
        val stopping = world.lines.firstOrNull { other -> other.id != id && preferences(other).any { it.platform.edge in track } }
        if (stopping != null) return stopping
        for (guest in world.acquisitions) {
            val specs = SharedCorridorSpec.declaredOf(guest.realLine).filter { it.host == bought.realLine }
            if (specs.isEmpty()) continue
            val line = line(world, guest.line) ?: continue
            val own = guest.track?.toSet() ?: continue
            if (line.id != id && passes(line, own, track, world, specs.flatMap { it.junctionStops })) return line
        }
        return null
    }

    /**
     * Decision 1289: whether the trains of [line], whose purchase laid the
     * track [own], run over [track] between two of its stops next to each
     * other, either way, the stops named [first] tried first
     * (`passes(_:laidOn:over:first:in:)`). Decision 2305: two stops its own
     * track joins from platform to platform are not asked, so that of two
     * lines each declared on the other's only the one laid onto it holds it.
     */
    fun passes(
        line: GameWorldEngine.ServiceLine,
        own: Set<TrackEdgeID>,
        track: Set<TrackEdgeID>,
        world: GameWorldEngine.GameWorld,
        first: List<String> = emptyList(),
    ): Boolean {
        val meet = world.network.nodes.any { node -> node.ends.any { it.edge in own } && node.ends.any { it.edge in track } }
        if (!meet) return false
        val whole = joined(own, world)
        fun pieces(stop: StationID) = platforms(world, stop).mapNotNullTo(HashSet()) { whole[it.edge] }
        val named = line.stops.filterTo(HashSet()) { stop -> GameWorldEngine.station(world, stop)?.let { it.name in first } == true }
        val legs = line.stops.zipWithNext().filter { (a, b) -> pieces(a).none { it in pieces(b) } }.flatMap { (a, b) -> listOf(a to b, b to a) }
        val ways = ways(world)
        for ((from, to) in legs.filter { it.first in named } + legs.filter { it.first !in named }) {
            for (platform in platforms(world, from)) {
                if (platform.edge !in own) continue
                for (direction in TrackEdgeDirection.entries) {
                    val offset = if (direction == TrackEdgeDirection.FORWARD) {
                        platform.end
                    } else {
                        (world.network.lengthOfEdge(platform.edge) ?: 0L) - platform.start
                    }
                    val start = EmptyRunPlatPosition(TrackTraversal(platform.edge, direction).toInterlocking(), offset)
                    if (ServicePathEngine.path(ways, start, to.rawValue)?.traversals?.any { TrackEdgeID(it.edge) in track } == true) return true
                }
            }
        }
        return false
    }

    /** Decision 2305: which of [edges] are joined to one another at nodes, by those edges alone: one number a joined piece (`joined(_:in:)`). */
    private fun joined(edges: Set<TrackEdgeID>, world: GameWorldEngine.GameWorld): Map<TrackEdgeID, Int> {
        val meeting = HashMap<TrackEdgeID, HashSet<TrackEdgeID>>()
        for (node in world.network.nodes) {
            val here = node.ends.map { it.edge }.filter { it in edges }
            for (edge in here) meeting.getOrPut(edge) { HashSet() } += here
        }
        val piece = HashMap<TrackEdgeID, Int>()
        for (first in edges.sorted()) {
            if (first in piece) continue
            val number = piece.size
            piece[first] = number
            val open = arrayListOf(first)
            while (open.isNotEmpty()) {
                for (next in meeting[open.removeAt(open.size - 1)].orEmpty()) if (next !in piece) {
                    piece[next] = number
                    open += next
                }
            }
        }
        return piece
    }

    // endregion

    // region Crossing on the flat (decision 885)

    /** Where a path crosses a track: how far along the path, and the point on the track, at its height. */
    data class Crossing(val along: Double, val at: WorldCoordinate)

    /** Where a segment meets an edge; [crossing] is `null` where it may not cross it there (Swift's `.some(nil)`). */
    private class Met(val crossing: Crossing?)

    /**
     * Where [path] first crosses edge [crossed], or the next edge past a plain
     * node of an earlier diamond (`flatCrossing(of:with:in:)`); `null` where it
     * does not, crosses flatter than [MINIMUM_SINE] or too near an end.
     * Decision 2386: with [orLeft], also where it crosses beside the plain
     * node its diamond left, not only at it: asked only whether it may cross
     * there, before its second track is laid to that node.
     */
    fun flatCrossing(path: WorldPath, crossed: TrackEdgeID, world: GameWorldEngine.GameWorld, orLeft: Boolean = false): Crossing? {
        val edge = world.network.edge(crossed) ?: return null
        val edges = arrayListOf(crossed)
        val far = world.network.node(edge.to)
        if (far != null && far.ends.size == 2) far.ends.firstOrNull { it.edge != crossed }?.let { edges += it.edge }
        val tracks = edges.mapNotNull { id ->
            val track = geometry(world, id) ?: return@mapNotNull null
            world.network.edge(id)?.let { it to track }
        }
        for (index in 0 until path.points.size - 1) {
            for ((under, track) in tracks) crossing(path, index, under, track, orLeft, world)?.let { return it.crossing }
        }
        return null
    }

    private fun crossing(
        path: WorldPath, index: Int, edge: RailwayNetworkEngine.TrackEdge, track: TrackGeometry, orLeft: Boolean, world: GameWorldEngine.GameWorld,
    ): Met? {
        val a = path.points[index]
        val r = path.points[index + 1] - a
        for (segment in 0 until track.points.size - 1) {
            val c = WorldVector(track.points[segment].plan)
            val s = WorldVector(track.points[segment + 1].plan) - c
            val denominator = r.x * s.y - r.y * s.x
            val lengths = r.length * s.length
            if (lengths <= 0 || denominator == 0.0) continue
            val u = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / denominator
            val v = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / denominator
            if (u < 0 || u > 1 || v < 0 || v > 1) continue
            val start = track.distances[segment].toDouble()
            val end = track.distances[segment + 1].toDouble()
            val chainage = roundedHalfAway(start + v * (end - start)).toLong()
            if (abs(denominator) < MINIMUM_SINE * lengths) return Met(null)
            val point = c + s * v
            val along = path.distances[index] + u * r.length
            val here = Crossing(along, point.coordinate(track.height(chainage)))
            // At a plain node of the track's already (bought again).
            val near = if (chainage < SPLIT) edge.from else if (abs(chainage - track.length) < SPLIT) edge.to else null
            if (near != null) {
                val node = world.network.node(near)
                if (node == null || node.ends.size != 2) return Met(null)
                if (orLeft) return Met(here)
                if ((WorldVector(node.position.plan) - point).length > METRE) return Met(null)
                return Met(Crossing(along, node.position))
            }
            return Met(here)
        }
        return null
    }

    /** An edge and how far along it. */
    data class EdgeAt(val edge: TrackEdgeID, val distance: Long)

    /** A rectangle of the plan, its sides included (iOS `PlanRect`). */
    data class Box(val minX: Long, val minY: Long, val maxX: Long, val maxY: Long)

    /** The edge of [world] a node at [position] stands on, the one passing nearest within a metre (`edge(under:in:reach:)`). */
    fun edgeUnder(position: WorldCoordinate, world: GameWorldEngine.GameWorld, reach: Map<TrackEdgeID, Box> = emptyMap()): EdgeAt? {
        val point = WorldVector(position.plan)
        var best: EdgeAt? = null
        var least = Double.POSITIVE_INFINITY
        for (edge in world.network.edges) {
            val box = reach[edge.id]
            if (box != null && (position.x < box.minX || position.x > box.maxX || position.y < box.minY || position.y > box.maxY)) continue
            val track = geometry(world, edge.id) ?: continue
            for (segment in 0 until track.points.size - 1) {
                val c = WorldVector(track.points[segment].plan)
                val s = WorldVector(track.points[segment + 1].plan) - c
                val length = s.length
                if (length <= 0) continue
                val t = min(1.0, max(0.0, (point - c).dot(s) / (length * length)))
                val away = (c + s * t - point).length
                if (away > METRE || away >= least) continue
                val start = track.distances[segment].toDouble()
                val end = track.distances[segment + 1].toDouble()
                best = EdgeAt(edge.id, roundedHalfAway(start + t * (end - start)).toLong())
                least = away
            }
        }
        return best
    }

    // endregion

    // region More tracks at a shared end; runs that turn there

    /** What [joinedTracks] reads of the real lines (iOS `RealBranchLine` and its station layouts). */
    interface LineEnds {
        /** Whether the line is an urban one that is laid after no other (`isUrban`, `after == nil`). */
        fun isLaidFirst(line: String): Boolean

        /** The lines sold that share [line] and leave its track at a station (`shares`, `leavesAt`), urban then overseas. */
        fun leaving(line: String): List<String>

        /** The real timetable of [other] through onto [line], or its own (`metroRuns`). */
        fun runs(other: String, line: String): LineRuns?

        /** The tracks beside the first that [line]'s end [name] can be laid with (`endStationSides(of:name:loops:layout:).count`). */
        fun sideTracks(line: String, name: String, isFirst: Boolean): Int
    }

    /**
     * [runs] of [line] with more tracks at an end that a line bought after it
     * runs on to over its track (`RealBranchLine.joinedTracks(_:in:)`): enough
     * for both lines' trains the real timetables leave there at midnight.
     */
    fun joinedTracks(line: String, runs: LineRuns, lines: LineEnds): LineRuns {
        val first = runs.stops.firstOrNull()
        if (first == null || !lines.isLaidFirst(line)) return runs
        val tracks = LinkedHashMap(runs.tracks)
        for (other in lines.leaving(line)) {
            val full = lines.runs(other, line) ?: continue
            for (name in setOf(first, runs.stops.last())) {
                val theirs = full.overnight[name] ?: continue
                if (theirs <= 0) continue
                val most = 1 + lines.sideTracks(line, name, isFirst = name == first)
                val wanted = min(most, max(runs.tracks[name] ?: 1, runs.overnight[name] ?: 0) + theirs)
                tracks[name] = max(runs.tracks[name] ?: 1, wanted)
            }
        }
        return runs.copy(tracks = tracks)
    }

    /** Decision 1255: the runs of [other] that start or end at [station], by their place in its runs (`runsTurning(at:of:)`). */
    fun runsTurning(station: StationID, other: GameWorldEngine.ServiceLine): List<Int> = other.runs.indices.filter { index ->
        val run = other.runs[index]
        run.from != run.to && run.from in other.stops.indices && run.to in other.stops.indices &&
            (other.stops[run.from] == station || other.stops[run.to] == station)
    }

    // endregion

    // region A line on another's track (`RealLineSharedCorridor.swift`)

    /** A stretch of a real line that runs on another line's track (`SharedCorridorSpec`). */
    data class SharedCorridorSpec(
        /** The line that runs on the other's track. */
        val line: String,
        /** The line whose track it is. */
        val host: String,
        /** Where the line comes onto it, going up the line's own stops, and where it leaves it. */
        val merge: Junction,
        val diverge: Junction,
        /** The shared track's main tracks. */
        val tracks: Int = 2,
        /** The stations on the shared track the line's trains call at. */
        val calls: List<String> = emptyList(),
        val overtaking: List<Overtaking> = emptyList(),
        /**
         * Decision 2305: whether one line's two tracks stand outside the other's at both ends of the
         * stretch, so each joins the one of its own way by a turnout ([corridorTurnouts]).
         */
        val joinsByTurnouts: Boolean = false,
        /** Decision 2305: whether it is laid so under the simple rules too. */
        val sharesUnderSimpleRules: Boolean = false,
        /** Decision 2305: the lane the line is laid in where it cannot be laid on the other's track, which stands on its own real way. */
        val besideHost: OverseasMapsEngine.RealLineLane? = null,
        /** Decision 2386: whether it comes onto the other's track from under its viaduct ([corridorJunction]). */
        val mergesFromBelow: Boolean = false,
        /** Decision 2386: the lane the line comes up to the other's track in, as [besideHost] is where the other is not bought. */
        val approach: OverseasMapsEngine.RealLineLane? = null,
        /**
         * Decision 2612: whether it runs on the fast pair of a line of four
         * tracks, the outer two, each of its tracks onto the one of its own
         * way; only where that line has them ([hasTracks]).
         */
        val onExpressPair: Boolean = false,
        /** Decision 2612: how far apart, in metres, the two drawn ways still count as one track; `null` for [CORRIDOR_TOGETHER]. */
        val together: Double? = null,
    ) {
        /**
         * Decision 2386: where it ends past a station the line calls at on the
         * other's platforms, the same stretch ending before that station
         * (`leavingBeforeItsLastCall`); `null` for any other.
         */
        val leavingBeforeItsLastCall: SharedCorridorSpec?
            get() = (diverge as? Junction.Past)?.takeIf { calls.lastOrNull() == it.name }
                ?.let { copy(diverge = Junction.Before(it.name), calls = calls.dropLast(1)) }

        /** Where the line comes onto the other's track, or leaves it. */
        sealed interface Junction {
            data object LineStart : Junction

            data object LineEnd : Junction

            /** Just past this station. */
            data class Past(val name: String) : Junction

            /** Just before this station. */
            data class Before(val name: String) : Junction

            /** Where their drawn ways come together or part, between these two stations. */
            data class TracesMeet(val after: String, val before: String) : Junction

            /** Decision 2612: so many [metres] past this station, where the two are still drawn side by side. */
            data class Beyond(val name: String, val metres: Double) : Junction
        }

        /** A station on the shared track with two tracks more. */
        data class Overtaking(val station: String, val through: String, val stopping: String)

        /** The stations its junctions are named by (`junctionStops`). */
        val junctionStops: List<String>
            get() = listOf(merge, diverge).flatMap { junction ->
                when (junction) {
                    Junction.LineStart, Junction.LineEnd -> emptyList()
                    is Junction.Past -> listOf(junction.name)
                    is Junction.Before -> listOf(junction.name)
                    is Junction.TracesMeet -> listOf(junction.after, junction.before)
                    is Junction.Beyond -> listOf(junction.name)
                }
            }

        companion object {
            /** Hong Kong's Airport Express on the Tung Chung Line's track (`airportExpressOnTungChung`). */
            val AIRPORT_EXPRESS_ON_TUNG_CHUNG = SharedCorridorSpec(
                "hkmtr:AEL", "hkmtr:TCL", Junction.Past("青衣"), Junction.TracesMeet("欣澳", "東涌"),
                overtaking = listOf(Overtaking("欣澳", through = "hkmtr:AEL", stopping = "hkmtr:TCL")),
            )

            /** The Nagasaki tramway's Route 5 on Route 3's track (`nagasakiRoute5OnRoute3`). */
            val NAGASAKI_ROUTE_5_ON_ROUTE_3 = SharedCorridorSpec(
                "nagasakitram:5", "nagasakitram:3", Junction.LineStart, Junction.TracesMeet("諏訪神社", "市役所"),
                calls = listOf("螢茶屋", "新中川町", "新大工町", "諏訪神社"),
            )

            /** Route 5 on Route 1's track (`nagasakiRoute5OnRoute1`). */
            val NAGASAKI_ROUTE_5_ON_ROUTE_1 = SharedCorridorSpec(
                "nagasakitram:5", "nagasakitram:1", Junction.Past("西濱町"), Junction.TracesMeet("新地中華街", "醫療中心"),
                calls = listOf("新地中華街"),
            )

            /** Decision 2612: Haruka on the JR Kyoto Line's fast pair from past Kyoto to past Suita (`harukaOnKyoto`). */
            val HARUKA_ON_KYOTO = SharedCorridorSpec(
                "jrwest:HRK", "jrwest:A", Junction.Past("京都"), Junction.Beyond("吹田", metres = 1_700.0),
                onExpressPair = true, together = 42.0,
            )

            /** Decision 2386: Haruka on the Hanwa Line's track from past Tennoji through Hineno (`harukaOnHanwa`). */
            val HARUKA_ON_HANWA = SharedCorridorSpec(
                "jrwest:HRK", "jrwest:R", Junction.TracesMeet("天王寺", "美章園"), Junction.Past("日根野"),
                calls = listOf("日根野"),
                besideHost = OverseasMapsEngine.RealLineLane(beside = "jrwest:R", offset = 35.0, turnCosine = 0.92),
                mergesFromBelow = true,
                approach = OverseasMapsEngine.RealLineLane(beside = "jrwest:R", offset = 15.0, turnCosine = 0.92),
            )

            /** Decision 1303: Haruka on the Kansai Airport Line's track (`harukaOnKanku`). */
            val HARUKA_ON_KANKU = SharedCorridorSpec("jrwest:HRK", "jrwest:S", Junction.Past("日根野"), Junction.LineEnd)

            /** Decision 2305: Nankai's Airport Line and JR's Kansai Airport Line on Sky Gate Bridge R (`nankaiOnKanku`). */
            val NANKAI_ON_KANKU = SharedCorridorSpec(
                "nankai:NKA", "jrwest:S", Junction.Past("臨空城"), Junction.Before("關西機場"),
                joinsByTurnouts = true, sharesUnderSimpleRules = true,
            )

            /** The same with Nankai's bought first (`kankuOnNankai`). */
            val KANKU_ON_NANKAI = SharedCorridorSpec(
                "jrwest:S", "nankai:NKA", Junction.Past("臨空城"), Junction.Before("關西機場"),
                joinsByTurnouts = true, sharesUnderSimpleRules = true,
                besideHost = OverseasMapsEngine.RealLineLane(beside = "nankai:NKA", offset = -25.0, turnCosine = 0.5),
            )

            /** The real stretches of shared track (`declared`). */
            val DECLARED: List<SharedCorridorSpec> =
                listOf(
                    AIRPORT_EXPRESS_ON_TUNG_CHUNG, NAGASAKI_ROUTE_5_ON_ROUTE_3, NAGASAKI_ROUTE_5_ON_ROUTE_1,
                    HARUKA_ON_KYOTO, HARUKA_ON_HANWA, HARUKA_ON_KANKU, NANKAI_ON_KANKU, KANKU_ON_NANKAI,
                )

            /** The stretches [line] runs on another's track, in its order (`declared(of:)`). */
            fun declaredOf(line: String): List<SharedCorridorSpec> = DECLARED.filter { it.line == line }
        }
    }

    /** A line as it is drawn in the plan: its way and where its stations are (`DrawnLine`). */
    class DrawnLine(val path: WorldPath, val stops: List<Pair<String, WorldVector>>) {
        fun point(name: String): WorldVector? = stops.firstOrNull { it.first == name }?.second
    }

    /** Where a line comes onto another's track and leaves it, worked out from the two drawn ways (`SharedCorridor`, decision 1264). */
    object SharedCorridor {
        /** A junction of the two lines (`Place`). */
        data class Place(val lineAlong: Double, val hostAlong: Double, val point: WorldVector, val way: WorldVector, val gap: Double)

        sealed interface Issue {
            data class UnknownStation(val name: String) : Issue

            data class TracesNeverMeet(val after: String, val before: String) : Issue

            data object Backwards : Issue

            data class Apart(val lineAlong: Double, val by: Double) : Issue

            data class CallOutside(val name: String) : Issue
        }

        data class Solution(
            val spec: SharedCorridorSpec,
            /** Where it comes onto the track, and where it leaves it; `null` where it begins or ends on it. */
            val merge: Place?,
            val diverge: Place?,
            /** The stretch along the line's own way. */
            val from: Double,
            val to: Double,
            /** The other line's stations on the stretch, in the line's order. */
            val sharedStops: List<String>,
            /** The most the two drawn ways stand apart inside it. */
            val widest: Double,
            val issues: List<Issue>,
        )

        private class At(val at: Double, val together: Double, val isEnd: Boolean)

        /** The stretch [spec] says, between [line] and [host] as drawn (`solve(_:line:host:reach:clear:step:)`). */
        fun solve(spec: SharedCorridorSpec, line: DrawnLine, host: DrawnLine, reach: Double, clear: Double, step: Double = 10 * METRE): Solution {
            val issues = ArrayList<Issue>()
            val near = WorldPath.Near(host.path, reach)
            fun gap(along: Double): Double? = near.nearest(line.path.point(along))?.away
            fun along(name: String): Double? {
                val point = line.point(name) ?: host.point(name)
                if (point == null) {
                    issues += Issue.UnknownStation(name)
                    return null
                }
                return line.path.nearest(point).along
            }

            // Between a sample where the ways are together and one where they are not, where they part to within half a metre.
            fun edge(together: Double, apart: Double): Double {
                var low = together
                var high = apart
                while (abs(high - low) > METRE / 2) {
                    val middle = (low + high) / 2
                    if (gap(middle) != null) low = middle else high = middle
                }
                return low
            }

            // How far the ways stay together from `start` toward `limit`.
            fun together(start: Double, limit: Double): Double? {
                if (gap(start) == null) return null
                val direction = if (limit >= start) 1.0 else -1.0
                var last = start
                while (abs(limit - last) > 0) {
                    val next = if (abs(limit - last) <= step) limit else last + direction * step
                    if (gap(next) == null) return edge(last, next)
                    last = next
                }
                return limit
            }

            // Each junction: where along the line it is, and from where on the ways must be together.
            fun place(junction: SharedCorridorSpec.Junction, merging: Boolean): At? = when (junction) {
                SharedCorridorSpec.Junction.LineStart -> At(0.0, 0.0, true)
                SharedCorridorSpec.Junction.LineEnd ->
                    At(line.path.length, line.stops.lastOrNull()?.let { line.path.nearest(it.second).along } ?: line.path.length, true)
                is SharedCorridorSpec.Junction.Past -> along(junction.name)?.let { min(it + clear, line.path.length) }?.let { At(it, it, false) }
                is SharedCorridorSpec.Junction.Before -> along(junction.name)?.let { max(it - clear, 0.0) }?.let { At(it, it, false) }
                is SharedCorridorSpec.Junction.Beyond ->
                    along(junction.name)?.let { min(it + junction.metres * METRE, line.path.length) }?.let { At(it, it, false) }
                is SharedCorridorSpec.Junction.TracesMeet -> {
                    val low = along(junction.after)
                    val high = if (low == null) null else along(junction.before)
                    if (low == null || high == null) {
                        null
                    } else {
                        val met = if (merging) together(high, low) else together(low, high)
                        if (met == null) {
                            issues += Issue.TracesNeverMeet(junction.after, junction.before)
                            null
                        } else {
                            At(
                                if (merging) max(min(met, high - clear), min(low + clear, high)) else min(max(met, low + clear), max(high - clear, low)),
                                met, false,
                            )
                        }
                    }
                }
            }
            val merge = place(spec.merge, merging = true)
            val diverge = place(spec.diverge, merging = false)
            if (merge == null || diverge == null) return Solution(spec, null, null, 0.0, 0.0, emptyList(), 0.0, issues)
            if (diverge.at <= merge.at) issues += Issue.Backwards
            fun found(place: At): Place? {
                if (place.isEnd) return null
                val onHost = host.path.nearest(line.path.point(place.at))
                val hostWay = host.path.tangent(onHost.along)
                val way = if (hostWay.dot(line.path.tangent(place.at)) >= 0) hostWay else hostWay.reversed
                return Place(place.at, onHost.along, host.path.point(onHost.along), way, onHost.away)
            }
            // Together all the way between where they met and where they part.
            var widest = 0.0
            var sample = max(merge.at, merge.together)
            val high = min(diverge.at, diverge.together)
            while (sample <= high) {
                val away = gap(sample)
                if (away == null) {
                    issues += Issue.Apart(sample, host.path.nearest(line.path.point(sample)).away)
                    break
                }
                widest = max(widest, away)
                sample += step
            }
            val shared = host.stops.mapNotNull { (name, point) ->
                val on = line.path.nearest(point)
                if (on.away <= reach && on.along >= merge.at && on.along <= diverge.at) name to on.along else null
            }.sortedBy { it.second }.map { it.first }
            for (name in spec.calls) if (name !in shared) issues += Issue.CallOutside(name)
            return Solution(spec, found(merge), found(diverge), merge.at, diverge.at, shared, widest, issues)
        }
    }

    // endregion

    // region The junctions of a shared stretch (decision 1281)

    /** A point on a track of the company's (`OnTrack`). */
    data class OnTrack(
        /** Where: at the track's height there, or the node's it is. */
        val at: WorldCoordinate,
        /** The way the track runs there, of its two the one asked for. */
        val way: WorldVector,
        /** Whether the track may be cut there, or has a plain node there already. */
        val cuts: Boolean,
    ) {
        val point: WorldVector get() = WorldVector(at.plan)
    }

    /** A track abreast of a point, and how far to the left (negative) or right of the way it lies. */
    data class Abreast(val on: OnTrack, val side: Double)

    /** The two tracks abreast of a point: the nearer and the further. */
    data class TrackPair(val near: OnTrack, val far: OnTrack, val side: Double, val apart: Double)

    /**
     * The track of another line a line is joined to, read once, with points along it every 4 m (`TrackSamples`).
     * Decision 2612: [isOuterPair] whether the line joins the outer two of its four tracks, not its only two.
     */
    class TrackSamples(track: Set<TrackEdgeID>, world: GameWorldEngine.GameWorld, val isOuterPair: Boolean = false) {
        private class Sample(val chainage: Long, val point: WorldVector)

        private class PlainEnd(val chainage: Long, val at: WorldCoordinate)

        private class Edge(val geometry: TrackGeometry, val coarse: List<Sample>, val low: WorldVector, val high: WorldVector, val plainEnds: List<PlainEnd>)

        private val edges: List<Edge> = track.sorted().mapNotNull { id ->
            val geometry = geometry(world, id) ?: return@mapNotNull null
            val edge = world.network.edge(id) ?: return@mapNotNull null
            if (geometry.length <= 0) return@mapNotNull null
            val coarse = ArrayList<Sample>()
            var chainage = 0L
            while (chainage < geometry.length) {
                coarse += Sample(chainage, WorldVector(geometry.location(chainage).position.plan))
                chainage += STEP
            }
            coarse += Sample(geometry.length, WorldVector(geometry.location(geometry.length).position.plan))
            val plainEnds = listOf(0L to edge.from, geometry.length to edge.to).mapNotNull { (at, end) ->
                world.network.node(end)?.takeIf { node -> node.ends.size == 2 && node.ends.all { it.edge in track } }?.let { PlainEnd(at, it.position) }
            }
            Edge(
                geometry, coarse,
                WorldVector(coarse.minOf { it.point.x }, coarse.minOf { it.point.y }), WorldVector(coarse.maxOf { it.point.x }, coarse.maxOf { it.point.y }),
                plainEnds,
            )
        }

        /**
         * The tracks abreast of [point], square to [way], that run along it no
         * further than [reach] off, nearest first, two edges of one track
         * counted once (`abreast(of:way:reach:)`).
         */
        fun abreast(point: WorldVector, way: WorldVector, reach: Double): List<Abreast> {
            val normal = way.normal
            val found = ArrayList<Abreast>()
            for (edge in edges) {
                if (point.x < edge.low.x - reach || point.x > edge.high.x + reach || point.y < edge.low.y - reach || point.y > edge.high.y + reach) continue
                // The point of the edge nearest the line through `point` square to `way`, among those within reach.
                var near = -1L
                var nearAlong = Double.POSITIVE_INFINITY
                for (sample in edge.coarse) {
                    val delta = sample.point - point
                    if (delta.length > reach + STEP.toDouble()) continue
                    val along = abs(delta.dot(way))
                    if (along < nearAlong) {
                        near = sample.chainage
                        nearAlong = along
                    }
                }
                if (near < 0) continue
                var best = -1L
                var bestAlong = Double.POSITIVE_INFINITY
                var chainage = max(0L, near - STEP)
                while (chainage <= min(edge.geometry.length, near + STEP)) {
                    val along = abs((WorldVector(edge.geometry.location(chainage).position.plan) - point).dot(way))
                    if (along < bestAlong) {
                        best = chainage
                        bestAlong = along
                    }
                    chainage += FINE
                }
                if (best < 0 || bestAlong > METRE / 2) continue
                val location = edge.geometry.location(best)
                val along = location.direction.vector().unit
                if (abs(along.dot(way)) < 0.98) continue
                val side = (WorldVector(location.position.plan) - point).dot(normal)
                if (abs(side) > reach) continue
                var at = location.position
                var cuts = best >= SPLIT && edge.geometry.length - best >= SPLIT
                // The node an earlier junction left on the track, a plain one, where it is cut again.
                val end = edge.plainEnds.firstOrNull { abs(it.chainage - best) < SPLIT }
                if (end != null) {
                    cuts = (WorldVector(end.at.plan) - WorldVector(at.plan)).length <= 2 * METRE
                    if (cuts) at = end.at
                }
                found += Abreast(OnTrack(at, if (along.dot(way) >= 0) along else along.reversed, cuts), side)
            }
            found.sortBy { abs(it.side) }
            val tracks = ArrayList<Abreast>()
            for (track in found) if (tracks.none { abs(it.side - track.side) < 1.5 * METRE }) tracks += track
            return tracks
        }

        /** Decision 2305: the plain nodes the tracks have already, the ends an earlier line may be joined at. */
        val plainNodes: List<WorldVector> get() = edges.flatMap { edge -> edge.plainEnds.map { WorldVector(it.at.plan) } }

        /** Decision 2305: how high the tracks lie within [reach] of [path] past [start], the lowest at each place along it. */
        fun heights(path: WorldPath, reach: Double, start: Double): Map<Double, Double> {
            val found = TreeMap<Double, Double>()
            for (edge in edges) {
                for (sample in edge.coarse) {
                    val on = path.nearest(sample.point)
                    if (on.away > reach || on.along <= start || on.along >= path.length) continue
                    found.merge(on.along, edge.geometry.location(sample.chainage).position.z.toDouble(), ::minOf)
                }
            }
            return found
        }

        /**
         * The two tracks abreast of [point] where the line has two and no more, both on one side of it
         * (`pair(abreastOf:way:)`). Decision 2612: of four, the outer two.
         */
        fun pair(point: WorldVector, way: WorldVector): TrackPair? {
            if (isOuterPair) {
                val tracks = abreast(point, way, CORRIDOR_APART.upper + CORRIDOR_OUTER_APART.upper)
                if (tracks.size != 4) return null
                val near = tracks.first()
                val far = tracks.last()
                if (tracks.any { it.side * near.side <= 0 }) return null
                val apart = abs(far.side - near.side)
                return if (CORRIDOR_OUTER_APART.contains(apart)) TrackPair(near.on, far.on, near.side, apart) else null
            }
            val tracks = abreast(point, way, CORRIDOR_APART.upper + 2 * TRACK_OFFSET)
            if (tracks.size != 2 || tracks[0].side * tracks[1].side <= 0) return null
            val apart = abs(tracks[1].side - tracks[0].side)
            if (apart < 3.5 * METRE || apart > 12 * METRE) return null
            return TrackPair(tracks[0].on, tracks[1].on, tracks[0].side, apart)
        }

        private companion object {
            const val FINE = 8L
            const val STEP = 256L
        }
    }

    /** Where a line leaves its own track for the other's, and where it is back on its own (`CorridorPlan`). */
    class CorridorPlan(
        /** The stretches it runs over, one after another (decision 2386), and the track of each one's host. */
        val chain: List<SharedCorridorSpec>,
        val tracks: List<TrackSamples>,
        /** Along the line's way: its own track ends at [from], and starts again at [to]. */
        val from: Double,
        val to: Double,
        val merge: CorridorJunction,
        /** `null` when it ends on the host. */
        val diverge: CorridorJunction?,
        /** Decision 2386: the line's stops on the hosts' platforms, by their index in its timetable. */
        val onHosts: Set<Int> = emptySet(),
        /** Decision 2305: past [to], where the other's track passes over the line's, the heights the line is held under it at. */
        val under: List<HighSpeedDemoEngine.RiseLevel> = emptyList(),
    ) {
        /** Decision 2386: the line whose platforms its stop [stop], called [name], stands at (`host(ofStop:named:)`). */
        fun host(stop: Int, name: String): String? =
            if (stop in onHosts) (chain.firstOrNull { name in it.calls } ?: chain.lastOrNull())?.host else null
    }

    /** Decision 2305: the levels 10 m under each of [tracks] over [path] past [start] (`corridorUnder(_:along:past:)`). */
    fun corridorUnder(tracks: TrackSamples, path: WorldPath, start: Double): List<HighSpeedDemoEngine.RiseLevel> {
        val keep = TrackProfileStructure.OVERHEAD_CLEARANCE + 2 * METRE
        return tracks.heights(path, CROSSING_REACH, start).map { (along, height) ->
            HighSpeedDemoEngine.RiseLevel(Span(along, along), height - keep - HIGHEST_RISE, height - keep)
        }
    }

    /**
     * Decision 2386: the stretches of shared track [line] is laid onto, in the
     * order it runs over them (`corridorSpecs(of:)`), but one whose host is a
     * four-track line (decision 1307) whose fast pair it is not said to run on
     * ([SharedCorridorSpec.onExpressPair], decision 2612).
     */
    fun corridorSpecs(line: String, isQuadTrack: (String) -> Boolean = { false }): List<SharedCorridorSpec> =
        SharedCorridorSpec.declaredOf(line).filter { it.onExpressPair || !isQuadTrack(it.host) }

    /**
     * Decision 2612: whether the company's line [spec] runs on has the tracks
     * it asks for (`hasTracks(for:in:)`): a fast pair has trains on it. A JR
     * Kyoto Line bought on two tracks has none, and Haruka keeps its own.
     */
    fun hasTracks(spec: SharedCorridorSpec, world: GameWorldEngine.GameWorld): Boolean =
        !spec.onExpressPair || line(world, acquisition(world, spec.host)?.line)?.let(::preferences).orEmpty().any { it.lane == LineRunsEngine.RunLane.EXPRESS }

    /**
     * Decision 2612: the lines [realLine], laid with [track], runs on the track
     * of, for their legs (`corridorHosts(of:laidWith:in:)`): as declared, but
     * one whose fast pair it may run on only where it is joined to it.
     */
    fun corridorHosts(realLine: String, track: Set<TrackEdgeID>, world: GameWorldEngine.GameWorld): List<SharedCorridorSpec> =
        SharedCorridorSpec.declaredOf(realLine).filter { spec ->
            if (!spec.onExpressPair) return@filter true
            val host = acquisition(world, spec.host)?.track?.toSet() ?: return@filter false
            world.network.nodes.any { node -> node.ends.any { it.edge in track } && node.ends.any { it.edge in host } }
        }

    /**
     * Decision 2416: whether the company's line [host] has the passing loops
     * its trains stand aside in for those that run through on its track
     * (`standsAside(on:in:)`): not a Hanwa Line bought before them.
     */
    fun standsAside(world: GameWorldEngine.GameWorld, host: String): Boolean {
        if (host != "jrwest:R") return true
        val line = acquisition(world, host)?.line?.let { GameWorldEngine.line(world, GameWorldEngine.LineID(it)) } ?: return true
        return line.stops.all { stop ->
            GameWorldEngine.station(world, stop)?.name !in RealLineAcquisitionEngine.hanwaPassingStations ||
                platforms(world, stop).size >= 4
        }
    }

    /**
     * Decision 2386: [specs] as they are run over one after another without
     * leaving the shared track between, where [isJoined] says the two hosts'
     * tracks meet at the station (`corridorChains(_:isJoined:)`).
     */
    fun corridorChains(
        specs: List<SharedCorridorSpec>,
        isJoined: (host: String, next: String, station: String) -> Boolean,
    ): List<List<SharedCorridorSpec>> {
        val chains = ArrayList<MutableList<SharedCorridorSpec>>()
        for (spec in specs) {
            val last = chains.lastOrNull()?.last()
            val past = last?.diverge as? SharedCorridorSpec.Junction.Past
            if (last != null && past != null && spec.merge == past && past.name in last.calls && isJoined(last.host, spec.host, past.name)) {
                chains.last() += spec
            } else {
                chains += arrayListOf(spec)
            }
        }
        return chains
    }

    /** Decision 2386: whether the tracks of the company's lines [host] and [next] meet at a node near [point] (`corridorHostsMeet(_:_:at:)`). */
    fun corridorHostsMeet(host: String, next: String, point: WorldVector, world: GameWorldEngine.GameWorld): Boolean {
        val one = acquisition(world, host)?.track?.toSet() ?: return false
        val other = acquisition(world, next)?.track?.toSet() ?: return false
        return world.network.nodes.any { node ->
            (WorldVector(node.position.plan) - point).length <= CORRIDOR_CHAIN_REACH &&
                node.ends.any { it.edge in one } && node.ends.any { it.edge in other }
        }
    }

    /** What [corridorPlan] reads of the line bought (iOS `RealBranchLine`). */
    data class CorridorLine(
        val id: String,
        val isDoubleTrack: Boolean,
        val keepsRight: Boolean,
        /** How long its platforms are in this world (`platformLength(real:)`). */
        val platformLength: Long,
        /** Its stops' names, in its timetable's order. */
        val stops: List<String>,
    )

    /**
     * Decision 2386: every stretch of [line] laid along [path] that runs on
     * another line's track, in the line's order, each clear of the one before
     * (`corridorPlans(for:runs:path:spans:busy:second:spread:ramp:…)`): hosts
     * joined to each other as one ([isJoined]), else each alone, and one that
     * cannot end past the station it calls at ending before it.
     *
     * [spans] are its stations' stretches by stop, [busy] what else of its own
     * stands along the way, [second] its second track's stretch. [hostKeepsRight]
     * and [drawn] answer for a line's ID (`RealBranchLine.keepsRight(realLine:)`,
     * `drawnWayAndStops(of:…)`); [sharesCorridors] is the session's switch.
     */
    fun corridorPlans(
        line: CorridorLine,
        path: WorldPath,
        spans: List<Span>,
        busy: List<Span>,
        second: Span,
        ramp: Double,
        world: GameWorldEngine.GameWorld,
        hostKeepsRight: (String) -> Boolean,
        drawn: (String) -> DrawnLine?,
        sharesCorridors: Boolean = true,
        /** How far past its usual offset the second track stands there (`islandOut`). */
        spread: (Double) -> Double = { 0.0 },
        /** Whether a line's lane lies on another's drawing along the stretch they share (`RealLineLane.shared`). */
        lanesShared: (String) -> Boolean = { id -> OverseasMapsEngine.lanes(id).any { it.shared != null } },
        /** Whether two hosts' tracks meet at a station of both ([corridorHostsMeet]). */
        isJoined: (host: String, next: String, station: String) -> Boolean = { _, _, _ -> false },
    ): List<CorridorPlan> {
        if (!sharesCorridors || !line.isDoubleTrack) return emptyList()
        val owned = corridorSpecs(line.id).filter {
            (world.blockSections || it.sharesUnderSimpleRules) && it.tracks == 2 && hostKeepsRight(it.host) == line.keepsRight &&
                standsAside(world, it.host) && hasTracks(it, world) && acquisition(world, it.host)?.track?.isNotEmpty() == true
        }
        fun plan(chain: List<SharedCorridorSpec>) = corridorPlan(line, chain, path, spans, busy, second, ramp, world, drawn, spread, lanesShared)
        val plans = ArrayList<CorridorPlan>()
        fun add(chain: List<SharedCorridorSpec>): Boolean {
            val found = plan(chain) ?: chain.last().leavingBeforeItsLastCall?.let { plan(chain.dropLast(1) + it) } ?: return false
            if (plans.lastOrNull()?.let { it.to >= found.from } == true) return false
            plans += found
            return true
        }
        for (chain in corridorChains(owned, isJoined)) if (!add(chain) && chain.size > 1) for (spec in chain) add(listOf(spec))
        return plans
    }

    /**
     * Decision 1281: the stretch of [line] laid along [path] on the track of
     * one host after another ([chain], decision 2386), between two junctions at
     * the first places along that fit, calling at the hosts' platforms on the
     * way (`corridorPlan(for:chain:runs:path:spans:busy:second:spread:ramp:…)`);
     * `null` where the line is laid on a way of its own.
     */
    private fun corridorPlan(
        line: CorridorLine,
        chain: List<SharedCorridorSpec>,
        path: WorldPath,
        spans: List<Span>,
        busy: List<Span>,
        second: Span,
        ramp: Double,
        world: GameWorldEngine.GameWorld,
        drawn: (String) -> DrawnLine?,
        spread: (Double) -> Double,
        lanesShared: (String) -> Boolean,
    ): CorridorPlan? {
        val spec = chain.firstOrNull() ?: return null
        val last = chain.last()
        val own = drawn(line.id) ?: return null
        val clear = line.platformLength.toDouble() / 2 + RealLineDemoSpec.PLATFORM_MARGIN
        val solutions = chain.map { each ->
            val other = drawn(each.host) ?: return null
            SharedCorridor.solve(each, own, other, each.together?.let { it * METRE } ?: CORRIDOR_TOGETHER, clear).also { if (it.issues.isNotEmpty()) return null }
        }
        val gap = HighSpeedDemoEngine.SHORTEST_EDGE
        val from = when (val merge = spec.merge) {
            is SharedCorridorSpec.Junction.Past -> (spans.getOrNull(line.stops.indexOf(merge.name)) ?: return null).upper + gap
            is SharedCorridorSpec.Junction.TracesMeet -> {
                val meets = path.nearest((solutions.first().merge ?: return null).point)
                if (meets.away > 2 * LANE_REACH) return null
                meets.along
            }
            else -> return null
        }
        val lineEnds = last.diverge == SharedCorridorSpec.Junction.LineEnd
        val high = when (val diverge = last.diverge) {
            SharedCorridorSpec.Junction.LineEnd -> second.upper - ramp - gap
            // Past the station, as far as the two are drawn together.
            is SharedCorridorSpec.Junction.Past ->
                min((spans.getOrNull(line.stops.indexOf(diverge.name)) ?: return null).upper + CORRIDOR_TRIES * CORRIDOR_STEP, second.upper - ramp - gap)
            is SharedCorridorSpec.Junction.TracesMeet, is SharedCorridorSpec.Junction.Before, is SharedCorridorSpec.Junction.Beyond -> {
                val parts = path.nearest((solutions.last().diverge ?: return null).point)
                if (parts.away > 2 * LANE_REACH) return null
                min(parts.along, second.upper - ramp - gap)
            }
            SharedCorridorSpec.Junction.LineStart -> return null
        }
        // The stops on the hosts' platforms, and what of the line's own is laid at the others.
        val calls = chain.flatMapTo(HashSet()) { it.calls }
        val onHosts = line.stops.indices.filterTo(LinkedHashSet()) { line.stops[it] in calls || lineEnds && it == line.stops.size - 1 }
        fun isClear(stretch: Span): Boolean = spans.withIndex().none { (index, span) -> index !in onHosts && span.overlaps(stretch) } &&
            busy.none { range -> range.overlaps(stretch) && onHosts.none { spans[it].lower <= range.lower && range.upper <= spans[it].upper } } &&
            onHosts.all { stretch.lower < spans[it].lower && (lineEnds || spans[it].upper < stretch.upper) }
        val samples = chain.map { TrackSamples((acquisition(world, it.host)?.track.orEmpty()).toSet(), world, isOuterPair = it.onExpressPair) }
        val cuts = CorridorCuts(world)
        fun secondTrack(at: Double) = path.point(at) - path.tangent(at).normal * (TRACK_OFFSET + spread(at))
        fun junction(along: Double, onward: Boolean, atNodes: Boolean): CorridorJunction? {
            val tangent = path.tangent(along)
            // The second track's own way, which a ramp of its turns off the first's.
            val ahead = (secondTrack(along + METRE) - secondTrack(along - METRE)).unit
            val found = corridorJunction(
                if (onward) spec else last, merging = onward, first = path.point(along), second = secondTrack(along),
                way = if (onward) tangent else tangent.reversed, secondWay = if (onward) ahead else ahead.reversed,
                tracks = if (onward) samples.first() else samples.last(), isOnlyAtNodes = atNodes,
            )
            return found?.takeIf { cuts.mayBeCut(near = it.onNear.at, far = it.onFar.at) }
        }
        val low = max(from, second.lower + ramp + gap)
        fun search(spec: SharedCorridorSpec, onward: Boolean, place: (Double) -> Double, within: (Double) -> Boolean): Pair<Double, CorridorJunction>? {
            val step = if (spec.joinsByTurnouts) TURNOUT_STEP else CORRIDOR_STEP
            val tries = if (spec.joinsByTurnouts) TURNOUT_TRIES else CORRIDOR_TRIES
            // Decision 2305: first onto nodes the other's track has already, which cuts no track a train is on or on its way over.
            // Decision 2612: nor a fast pair's, whose trains, a stop or two in 20 km, are nearly always on their way over it.
            for (atNodes in if (spec.joinsByTurnouts || spec.onExpressPair) listOf(true, false) else listOf(false)) {
                for (tried in 0 until tries) {
                    val along = place(tried.toDouble() * step)
                    if (!within(along)) break
                    junction(along, onward, atNodes)?.let { return along to it }
                }
            }
            return null
        }
        val (mergeAt, merge) = search(spec, onward = true, { low + it }, { it < high }) ?: return null
        if (lineEnds) {
            if (path.length <= mergeAt + CORRIDOR_LEAST || !isClear(Span(mergeAt, path.length))) return null
            return CorridorPlan(chain, samples, mergeAt, path.length, merge, null, onHosts)
        }
        // Each of the line's tracks onto the same one of the other's at both ends, and nothing of its own between them.
        val (divergeAt, diverge) = search(last, onward = false, { high - it }, { it > mergeAt + CORRIDOR_LEAST }) ?: return null
        if (merge.nearIsFirst != diverge.nearIsFirst || !isClear(Span(mergeAt, divergeAt))) return null
        val under = if (last.joinsByTurnouts && lanesShared(last.host)) corridorUnder(samples.last(), path, divergeAt + TURNOUT_BESIDE) else emptyList()
        return CorridorPlan(chain, samples, mergeAt, divergeAt, merge, diverge, onHosts, under)
    }

    /**
     * Decision 2386: the junction [spec] asks for, [merging] where it comes onto the track: turnouts, where the two
     * lines' tracks stand one's outside the other's, or the flying one (`corridorJunction(of:merging:first:second:…)`).
     */
    fun corridorJunction(
        spec: SharedCorridorSpec, merging: Boolean, first: WorldVector, second: WorldVector, way: WorldVector, secondWay: WorldVector,
        tracks: TrackSamples, isOnlyAtNodes: Boolean = false,
    ): CorridorJunction? = when {
        spec.joinsByTurnouts -> corridorTurnouts(first, second, way, secondWay, tracks, isOnlyAtNodes)
        spec.onExpressPair -> corridorJunction(first, second, way, tracks, atNodes = true)
            ?: if (isOnlyAtNodes) null else corridorJunction(first, second, way, tracks)
        else -> corridorJunction(first, second, way, tracks, isBelow = merging && spec.mergesFromBelow)
    }

    /** Decision 2305: whether [spec]'s line leaves the other's track again between two stations (`divergesBetweenStations(_:)`). */
    fun divergesBetweenStations(spec: SharedCorridorSpec): Boolean =
        spec.diverge is SharedCorridorSpec.Junction.TracesMeet || spec.diverge is SharedCorridorSpec.Junction.Before ||
            spec.diverge is SharedCorridorSpec.Junction.Beyond

    /**
     * Decision 2305: the junction of a line's two tracks, at [first] and
     * [second] and running [way], with the two of [tracks], where one line's
     * two stand outside the other's: each comes onto the one of its own way
     * across nothing (`corridorTurnouts(first:second:way:secondWay:tracks:isOnlyAtNodes:)`),
     * [secondWay] the second's own way there. `null` where they do not stand so,
     * or one may not be cut. Only onto nodes that track has already with [isOnlyAtNodes].
     */
    fun corridorTurnouts(
        first: WorldVector, second: WorldVector, way: WorldVector, secondWay: WorldVector, tracks: TrackSamples, isOnlyAtNodes: Boolean = false,
    ): CorridorJunction? {
        val secondSide = (second - first).dot(way.normal)
        fun pair(point: WorldVector): Pair<Abreast, Abreast>? {
            val abreast = tracks.abreast(point, way, CORRIDOR_APART.upper).sortedBy { it.side }
            if (abreast.size != 2) return null
            return if (secondSide < 0) abreast[1] to abreast[0] else abreast[0] to abreast[1]
        }
        val (hereFirst, hereSecond) = pair(first) ?: return null
        val toFirst = hereFirst.side
        val toSecond = hereSecond.side - secondSide
        if (toFirst * toSecond >= 0 || !TURNOUT_APART.contains(abs(toFirst)) || !TURNOUT_APART.contains(abs(toSecond))) return null

        // Whether a turnout's track stays on its own side of the other's, parting from it all the way as a curve does.
        fun parts(start: WorldVector, startWay: WorldVector, end: OnTrack, isFirst: Boolean): Boolean {
            val reach = (end.point - start).length / 3
            val one = start + startWay * reach
            val other = end.point - end.way * reach
            val ownSide = if (isFirst) toFirst else toSecond
            // Decision 2386: to where the two are too near their node to be checked against each other.
            return ((0 until 17).map { 0.05 + it * 0.05 } + (0 until 20).map { 0.9 + it * 0.005 }).all { t ->
                val u = 1 - t
                val point = start * (u * u * u) + one * (3 * u * u * t) + other * (3 * u * t * t) + end.point * (t * t * t)
                if (t >= 0.9 && (end.point - point).length <= RailwayNetworkEngine.JUNCTION_ZONE.toDouble()) return@all true
                val beside = pair(point) ?: return@all false
                val away = (end.point - point).length
                val side = if (isFirst) beside.first.side else beside.second.side
                side * ownSide > 0 && abs(side) >= away * away / (2 * TURNOUT_PARTS)
            }
        }
        val here = hereFirst.on
        // Its own nodes ahead first, the nearest first.
        val nodes = tracks.plainNodes.filter { node ->
            val ahead = node - here.point
            TURNOUT_NODES.contains(ahead.dot(here.way)) && abs(ahead.dot(here.way.normal)) < abs(toFirst) + TURNOUT_APART.upper
        }.sortedBy { (it - here.point).length }
        val places = nodes.map { it to true } + (if (isOnlyAtNodes) emptyList() else TURNOUT_LENGTHS).map { (here.point + here.way * it) to false }
        for ((place, isNode) in places) {
            val (thereFirst, thereSecond) = pair(place) ?: continue
            if (!thereFirst.on.cuts || !thereSecond.on.cuts) continue
            if (isNode && (thereFirst.on.point !in nodes || thereSecond.on.point !in nodes)) continue
            if (!parts(first, way, thereFirst.on, true) || !parts(second, secondWay, thereSecond.on, false)) continue
            // Neither is the nearer: the first is called so.
            return CorridorJunction(true, here.at.z, emptyList(), thereFirst.on, emptyList(), thereSecond.on)
        }
        return null
    }

    /** A flying junction between a line's two tracks and another line's (`CorridorJunction`). */
    data class CorridorJunction(
        /** Whether the line's first track is the one nearer the other line's, which passes over its two. */
        val nearIsFirst: Boolean,
        /** The height the line's own tracks come to the junction at. */
        val height: Long,
        /** The nearer track's way on: up, over the other line's two, down beyond them, onto its far one ([onFar]). */
        val over: List<Via>,
        val onFar: OnTrack,
        /** The further track's: on beside the climb, then across onto the near track ([onNear]). */
        val under: List<Via>,
        val onNear: OnTrack,
    ) {
        /** A node of a joining track and the way the track runs there. */
        data class Via(val at: WorldCoordinate, val way: WorldVector)
    }

    /** The other line's tracks some way on, and the place in the nearer track's lane abreast of them. */
    private class Place(val lane: WorldVector, val way: WorldVector, val near: OnTrack, val far: OnTrack, val inward: WorldVector, val between: Double)

    private class RampNode(val place: Place, val over: Double)

    /**
     * Decision 1281: the junction of a line's two tracks, at [first] and
     * [second] and running [way] there, with the two tracks of [tracks] they
     * run along (`corridorJunction(first:second:way:tracks:isBelow:atNodes:)`).
     * Decision 2612: with [atNodes], each track comes onto the other line's at a
     * node that one has, at most [CORRIDOR_NODE_REACH] further on than it would,
     * so nothing of that line's is cut.
     */
    fun corridorJunction(
        first: WorldVector, second: WorldVector, way: WorldVector, tracks: TrackSamples, isBelow: Boolean = false, atNodes: Boolean = false,
    ): CorridorJunction? {
        val abreast = tracks.pair(first, way) ?: return null
        val secondSide = (second - first).dot(way.normal)
        // Both of the line's tracks on one side of the other's.
        val fromFirst = abs(abreast.side)
        val fromSecond = abs(abreast.side - secondSide)
        if ((abreast.side - secondSide) * abreast.side <= 0) return null
        val nearIsFirst = fromFirst < fromSecond
        val apart = min(fromFirst, fromSecond)
        val spacing = abs(secondSide)
        if (!CORRIDOR_APART.contains(apart)) return null
        fun on(fromLane: WorldVector, fromWay: WorldVector, distance: Double): Place? {
            var lane = fromLane
            var heading = fromWay
            var left = distance
            var place: Place
            do {
                val step = min(left, FLYOVER_STRIDE)
                val pair = tracks.pair(lane + heading * step, heading) ?: return null
                val along = pair.near.way
                val across = pair.far.point - pair.near.point
                val inward = (across - along * across.dot(along)).unit
                lane = pair.near.point - inward * apart
                heading = along
                place = Place(lane, along, pair.near, pair.far, inward, pair.apart)
                left -= step
            } while (left > 0.5)
            return place
        }

        // A ramp's nodes, a stride apart, each with how far over the other line's track there.
        fun ramp(from: Place, up: Boolean): List<RampNode>? {
            val nodes = ArrayList<RampNode>()
            var last = from
            var left = FLYOVER_HEIGHT
            while (left > 0) {
                if (nodes.size >= FLYOVER_STRIDES) return null
                val next = on(last.lane, last.way, FLYOVER_STRIDE) ?: return null
                val rise = (if (up) next.near.at.z - last.near.at.z else last.far.at.z - next.far.at.z).toDouble()
                left -= min(left, max(0.0, min(FLYOVER_GRADE * FLYOVER_STRIDE, FLYOVER_STEEPEST * FLYOVER_STRIDE - rise)))
                nodes += RampNode(next, if (up) FLYOVER_HEIGHT - left else left)
                last = next
            }
            return nodes
        }
        fun raised(point: WorldVector, z: Long, by: Double = 0.0): WorldCoordinate = point.coordinate(z + by.toLong())
        val start = on(if (nearIsFirst) first else second, way, 0.0) ?: return null
        // Decision 2386: up from under the other's viaduct, its nearer track across under the two first.
        if (isBelow) {
            fun rise(from: Place, track: (Place) -> OnTrack): List<RampNode>? {
                val nodes = ArrayList<RampNode>()
                var last = from
                var left = FLYOVER_HEIGHT
                while (left > 0) {
                    if (nodes.size >= FLYOVER_STRIDES) return null
                    val next = on(last.lane, last.way, FLYOVER_STRIDE) ?: return null
                    val climbs = (track(next).at.z - track(last).at.z).toDouble()
                    left -= min(left, max(0.0, min(FLYOVER_GRADE * FLYOVER_STRIDE, FLYOVER_STEEPEST * FLYOVER_STRIDE - climbs)))
                    nodes += RampNode(next, left)
                    last = next
                }
                return nodes
            }
            val below = on(start.lane, start.way, apart / CROSSING_HALF_TANGENT) ?: return null
            val beyond = on(below.lane, below.way, (below.between + FLYOVER_BESIDE) / CROSSING_HALF_TANGENT) ?: return null
            val farClimb = rise(beyond) { it.far } ?: return null
            val head = farClimb.last().place
            val turns = on(head.lane, head.way, FLYOVER_TURNOUT)?.takeIf { it.far.cuts } ?: return null
            val nearClimb = rise(start) { it.near } ?: return null
            val top = nearClimb.last().place
            val across = on(top.lane, top.way, apart / CROSSING_HALF_TANGENT) ?: return null
            val joins = on(across.lane, across.way, across.between / CROSSING_HALF_TANGENT)?.takeIf { it.near.cuts } ?: return null
            fun crossing(place: Place) = (place.way * CROSSING_COSINE + place.inward * CROSSING_SINE).unit
            return CorridorJunction(
                nearIsFirst = nearIsFirst,
                height = start.near.at.z - FLYOVER_HEIGHT.toLong(),
                over = listOf(
                    CorridorJunction.Via(raised(below.near.point, below.near.at.z, -FLYOVER_HEIGHT), crossing(below)),
                    CorridorJunction.Via(raised(beyond.far.point + beyond.inward * FLYOVER_BESIDE, beyond.far.at.z, -FLYOVER_HEIGHT), beyond.way),
                ) + farClimb.map {
                    CorridorJunction.Via(raised(it.place.far.point + it.place.inward * FLYOVER_BESIDE, it.place.far.at.z, -it.over), it.place.way)
                },
                onFar = turns.far,
                under = nearClimb.map { CorridorJunction.Via(raised(it.place.lane - it.place.inward * spacing, it.place.near.at.z, -it.over), it.place.way) } +
                    CorridorJunction.Via(raised(across.near.point - across.inward * spacing, across.near.at.z), crossing(across)),
                onNear = joins.near,
            )
        }
        // Decision 2612: the first node of the other line's `track` from `least` on past `place`, no further than
        // CORRIDOR_NODE_REACH, and no other within `turn` short of it, which the joining track would pass too near: how far on.
        fun node(past: Place, least: Double, turn: Double, track: (Place) -> OnTrack): Double? {
            val here = track(past)
            val ends = tracks.plainNodes
            val ahead = ends.map { it to (it - here.point).dot(here.way) }.filter { it.second >= least && it.second <= least + CORRIDOR_NODE_REACH }.sortedBy { it.second }
            for ((point, along) in ahead) {
                // The way bends on the stretch: once more from abreast of it.
                val near = on(past.lane, past.way, along) ?: continue
                val distance = along + (point - track(near).point).dot(track(near).way)
                if (distance < least) continue
                val there = on(past.lane, past.way, distance) ?: continue
                if (!track(there).cuts || (track(there).point - point).length >= 1) continue
                val isAlone = ends.none { other ->
                    val between = point - other
                    val short = between.dot(track(there).way)
                    short > 1 && short < turn && abs(between.dot(track(there).way.normal)) < 2 * METRE
                }
                if (isAlone) return distance
            }
            return null
        }

        // Decision 2612: the places a stride apart along the lane from `place` as far as `distance` on, the last there; none for less than half one.
        fun along(place: Place, distance: Double): List<Place>? {
            val count = (distance / FLYOVER_STRIDE).roundToInt()
            val places = ArrayList<Place>()
            var last = place
            repeat(max(0, count)) {
                last = on(last.lane, last.way, distance / count) ?: return null
                places += last
            }
            return places
        }
        val climb = ramp(start, up = true) ?: return null
        val top = climb.last().place
        val crest = on(top.lane, top.way, apart / CROSSING_HALF_TANGENT) ?: return null
        // Decision 2612: the further track comes across its own distance from the near one, which with four tracks is not the far one's from it.
        val turn = (if (tracks.isOuterPair) spacing else crest.between) / CROSSING_HALF_TANGENT
        var onto = crest
        var beside = emptyList<Place>()
        if (atNodes) {
            val distance = node(top, apart / CROSSING_HALF_TANGENT + turn, turn) { it.near } ?: return null
            onto = on(top.lane, top.way, distance - turn) ?: return null
            beside = along(top, distance - turn - apart / CROSSING_HALF_TANGENT) ?: return null
        }
        val joins = on(onto.lane, onto.way, turn)?.takeIf { it.near.cuts } ?: return null
        val beyond = on(crest.lane, crest.way, (crest.between + FLYOVER_BESIDE) / CROSSING_HALF_TANGENT) ?: return null
        val descent = ramp(beyond, up = false) ?: return null
        val foot = descent.last().place
        var outside = emptyList<Place>()
        var toTurns = FLYOVER_TURNOUT
        if (atNodes) {
            toTurns = node(foot, FLYOVER_TURNOUT, FLYOVER_TURNOUT) { it.far } ?: return null
            outside = along(foot, toTurns - FLYOVER_TURNOUT) ?: return null
        }
        val turns = on(foot.lane, foot.way, toTurns)?.takeIf { it.far.cuts } ?: return null
        fun across(place: Place) = (place.way * CROSSING_COSINE + place.inward * CROSSING_SINE).unit
        return CorridorJunction(
            nearIsFirst = nearIsFirst,
            height = start.near.at.z,
            over = climb.map { CorridorJunction.Via(raised(it.place.lane, it.place.near.at.z, it.over), it.place.way) } +
                CorridorJunction.Via(raised(crest.near.point, crest.near.at.z, FLYOVER_HEIGHT), across(crest)) +
                CorridorJunction.Via(raised(beyond.far.point + beyond.inward * FLYOVER_BESIDE, beyond.far.at.z, FLYOVER_HEIGHT), beyond.way) +
                descent.map {
                    CorridorJunction.Via(raised(it.place.far.point + it.place.inward * FLYOVER_BESIDE, it.place.far.at.z, it.over), it.place.way)
                } +
                outside.map { CorridorJunction.Via(raised(it.far.point + it.inward * FLYOVER_BESIDE, it.far.at.z), it.way) },
            onFar = turns.far,
            under = (climb.map { it.place } + beside).map { CorridorJunction.Via(raised(it.lane - it.inward * spacing, it.near.at.z), it.way) } +
                CorridorJunction.Via(raised(onto.near.point - onto.inward * spacing, onto.near.at.z), across(onto)),
            onNear = joins.near,
        )
    }

    /**
     * Decision 1281: [preferences] of a line calling at [stops], with each leg
     * into a station that has another line's platforms too given the line's
     * other platforms there as a list; decision 1336, a lane's legs their own
     * lane's only (`keptToOwnPlatforms(_:stops:on:in:)`); decision 2305, into the
     * end of the line, whose legs name the one platform, those on [track], its own.
     */
    fun keptToOwnPlatforms(
        preferences: List<LineRoutePreference>,
        stops: List<StationID>,
        network: RailwayNetworkEngine.RailwayNetwork,
        track: Set<TrackEdgeID> = emptySet(),
    ): List<LineRoutePreference> {
        val own = HashMap<Pair<Int, LineRunsEngine.RunLane?>, LinkedHashSet<TrackPlatform>>()
        for (preference in preferences) {
            val into = own.getOrPut(preference.to to preference.lane) { LinkedHashSet() }
            into += preference.platform
            into += preference.alternates
        }
        return preferences.map { preference ->
            if (preference.alternates.isNotEmpty() || preference.to !in stops.indices) return@map preference
            val mine = own.getValue(preference.to to preference.lane)
            if (network.platformsOf(stops[preference.to]).all { it in mine }) return@map preference
            val others = mine.filter { it != preference.platform }
                .ifEmpty { network.platformsOf(stops[preference.to]).filter { it != preference.platform && it.edge in track } }
                .take(LineRoutePreferenceEngine.MAXIMUM_ALTERNATES)
            if (others.isEmpty()) preference else preference.copy(alternates = others)
        }
    }

    /** `GameWorld.pricingCopy()`: a copy with a purse that covers any price. */
    fun pricingCopy(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld =
        world.deepCopy().also { it.economy = it.economy.fundedForPricing() }

    /** `GameWorld.trackPreviewCopy()` (decision 1889): a [pricingCopy] whose track commands leave the passengers alone. */
    fun trackPreviewCopy(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = pricingCopy(world).also { it.trackEditDepth += 1 }

    /**
     * Whether the other line's two tracks may be cut at a junction's ends
     * (`CorridorCuts`, decision 1397): every trial starts from the same uncut
     * network, and none sees an earlier one's cut. The world must stay as it
     * is while this is used.
     */
    class CorridorCuts(
        private val world: GameWorldEngine.GameWorld,
        private val ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
        private val pricingCopy: (GameWorldEngine.GameWorld) -> GameWorldEngine.GameWorld = ::trackPreviewCopy,
    ) {
        private val funded by lazy(LazyThreadSafetyMode.NONE) { pricingCopy(world) }
        private val nodes by lazy(LazyThreadSafetyMode.NONE) { world.network.nodes.mapTo(HashSet()) { it.position } }

        // A cubic stays inside its control points' box; the full metre on either side. An edge a split makes has none, and is always read.
        private val reach: Map<TrackEdgeID, Box> by lazy(LazyThreadSafetyMode.NONE) {
            val margin = METRE.toLong()
            val boxes = HashMap<TrackEdgeID, Box>()
            for (edge in world.network.edges) {
                val a = world.network.node(edge.from)?.position ?: continue
                val b = world.network.node(edge.to)?.position ?: continue
                val points = listOf(a.plan, b.plan) + edge.curve.controlPoints
                boxes[edge.id] = Box(
                    points.minOf { it.x } - margin, points.minOf { it.y } - margin, points.maxOf { it.x } + margin, points.maxOf { it.y } + margin,
                )
            }
            boxes
        }

        fun mayBeCut(near: WorldCoordinate, far: WorldCoordinate): Boolean {
            val cutNear = near !in nodes
            if (!cutNear && far in nodes) return true
            val first = edgeUnder(if (cutNear) near else far, world, reach) ?: return false
            if (GameWorldOperationsEngine.trackEdgeSplitRefusal(world, first.edge, first.distance) != null) return false
            val trial = funded.deepCopy()
            if (GameWorldOperationsEngine.splitTrackEdge(trial, first.edge, first.distance, ops) is GameErrorOutcome.Refused) return false
            // The near split may have supplied the node or replaced the edge under the far point.
            if (!cutNear || trial.network.nodes.any { it.position == far }) return true
            val second = edgeUnder(far, trial, reach) ?: return false
            return GameWorldOperationsEngine.splitTrackEdge(trial, second.edge, second.distance, ops) is GameErrorOutcome.Done
        }
    }

    /** The end of one of the line's own tracks at a junction: where, the way toward the junction, and its node. */
    data class OwnEnd(val at: WorldCoordinate, val way: WorldVector, val node: NodeAt)

    /**
     * Decision 1281: the two pieces of [junction], from the line's own tracks'
     * nodes [first] and [second], each ending on the other line's track, laid
     * as [like] is, the further track's first
     * (`corridorPieces(_:first:second:like:)`).
     */
    fun corridorPieces(junction: CorridorJunction, first: OwnEnd, second: OwnEnd, like: Piece): List<Piece>? {
        fun piece(start: OwnEnd, via: List<CorridorJunction.Via>, end: OnTrack): Piece? {
            val stations = listOf(CorridorJunction.Via(start.at, start.way)) + via + CorridorJunction.Via(end.at, end.way)
            val curves = ArrayList<TrackClearanceCurve>()
            val distances = arrayListOf(0.0)
            val ground = stations.mapTo(ArrayList()) { it.at.plan }
            for ((a, b) in stations.zipWithNext()) {
                val from = WorldVector(a.at.plan)
                val to = WorldVector(b.at.plan)
                val reach = (to - from).length / 3
                val curve = TrackClearanceCurve.Cubic((from + a.way * reach).plan, (to - b.way * reach).plan)
                if (reach <= 0) return null
                val geometry = TrackGeometry.of(a.at, b.at, curve) ?: return null
                curves += curve
                distances += distances.last() + geometry.length.toDouble()
                ground += groundCover(geometry)
            }
            return Piece(
                nodes = stations.map { it.at }, start = start.node, end = null, curves = curves, distances = distances,
                structure = like.structure, together = false, ground = ground, crossings = listOf(stations.size - 1), mountain = like.mountain,
            )
        }
        val outer = piece(if (junction.nearIsFirst) second else first, junction.under, junction.onNear) ?: return null
        val inner = piece(if (junction.nearIsFirst) first else second, junction.over, junction.onFar) ?: return null
        return listOf(outer, inner)
    }

    // endregion
}
