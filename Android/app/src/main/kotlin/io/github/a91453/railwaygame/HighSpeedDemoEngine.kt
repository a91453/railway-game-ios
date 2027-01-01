package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2204: 1:1 Android port of iOS's `GamePresentation/HighSpeedDemo.swift`
 * (decisions 170, 197, 221, 228, 240, 279, 281, 325, 618, 661, 741, 2354): the
 * real Taiwan High Speed Rail as the player buys it, in a whole-Taiwan game of
 * its own ([make] and [bought]); and a real line's demo laid out from a
 * [RealLineDemoSpec], the Yilan Line's, as the game's own track beside its real
 * alignment, with its loops, crossovers, end tracks, depots, lines and the sets
 * that run the real day ([Layout]).
 *
 * What the file reads of others on iOS is ported here only as far as it reads
 * it: the plane geometry and the track plan of `RealWorldDemo.swift`
 * ([WorldVector], [WorldPath], [TrackPlan], [Track]) and the day of
 * `HighSpeedTimetable.swift` ([HighSpeedTimetable]). [RealLineDemoSpec] and
 * the Yilan Line's data are decision 2126's, not declared again.
 *
 * What Android does not have yet is asked of the caller: a new game, running
 * it and reading its land ([DemoHost]), and the heights of a track over real
 * ground ([Surroundings], iOS `TrackRise`, `HeightGrid`, `RealRailStructures`).
 *
 * Where Swift stops the app (`preconditionFailure`) this throws
 * [IllegalStateException]. A command that is refused half way leaves the world
 * as far as it was built, as Swift's `inout` does.
 */
internal object HighSpeedDemoEngine {
    // region Constants

    private const val METRE = CatalogWorldFrame.UNITS_PER_METRE

    /** How far apart the two tracks' centre lines are (`trackOffset`). */
    const val TRACK_OFFSET = 5.0 * METRE

    /** iOS `PlatformTrackLayout.island.spacing`: 11 m. */
    const val ISLAND_SPACING: Long = 704L

    /** Decision 741: how much further apart than [TRACK_OFFSET] the tracks either side of an island stand (`islandGap`). */
    const val ISLAND_GAP = ISLAND_SPACING.toDouble() - TRACK_OFFSET

    /** How long the ramps of the up track and the loops are (`rampLength`). */
    const val RAMP_LENGTH = 100.0 * METRE

    /** How long each siding of a depot takes to move a track's width out (`yardStep`). */
    const val YARD_STEP = 60.0 * METRE

    /** How far beyond a turnback station's loops its crossovers begin, and how long they are (`crossoverReach`). */
    const val CROSSOVER_REACH = 100.0 * METRE

    /** How far apart a station's platforms are staggered along the line (`platformStagger`). */
    const val PLATFORM_STAGGER: Long = 640L

    /** The stations' names in the data, north to south (`stationNames`). */
    val STATION_NAMES: List<String> = listOf("南港", "台北", "板橋", "桃園", "新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南", "左營")

    /** How far either side of the down track the ground is read (`groundReach`). */
    const val GROUND_REACH = 128.0 * METRE

    /** The sidings a depot has beyond one for each set there on the first night (`spareSidings`). */
    const val SPARE_SIDINGS = 1

    /** The minute the game opens at (`opensAt`), and the minute the land round the stations is read in (`landAt`). */
    const val OPENS_AT: Long = 7 * 60
    const val LAND_AT: Long = 5 * 60 + 30

    /** iOS `RealWorldDemo.shortestEdge` and `sharpestTurn`. */
    const val SHORTEST_EDGE = 30.0 * METRE
    private const val SHARPEST_TURN = 60.0 * PI / 180

    /** iOS `RealWorldDemo.stationReach`: how far a level stretch may stand from what it asks. */
    const val STATION_REACH = 8.0 * METRE

    /** iOS `TrackRise`: `greatestEdgeRise`, `carriedHeight`, `carriedDepth`, `carriedInset`, `shortestCarried`. */
    const val GREATEST_EDGE_RISE: Long = 1L shl 13
    const val CARRIED_HEIGHT = 10.0 * METRE
    const val CARRIED_DEPTH = 13.0 * METRE
    const val CARRIED_INSET = 64.0 * METRE
    const val SHORTEST_CARRIED = 160.0 * METRE

    /** iOS `ConstructionCosts.newGame`. */
    val NEW_GAME_COSTS = WorldRuleConstructionCosts(
        track = Money(480_000L), station = Money(60_000_000L), train = Money(45_000_000L), car = Money(12_000_000L),
    )

    /** The world's frame, the whole of Taiwan's (`frame`). */
    val frame: CatalogWorldFrame get() = RealLineDemos.frame

    /**
     * Decision 741: how far out from the down track an end's [k]th track (from
     * 1) on a side stands, its tracks paired round [islands] island platforms
     * (`endTrackOffset(_:east:islands:)`).
     */
    fun endTrackOffset(k: Int, east: Boolean, islands: Int): Double {
        var out = 0.0
        for (j in 1..max(k, 1)) {
            // The pair whose second track `j` is, and its turn.
            val turn: Int? = if (east) (if (j % 2 == 1) j - 1 else null) else (if (j % 2 == 0) j - 1 else null)
            out = out + TRACK_OFFSET + (if (turn != null && turn < islands) ISLAND_GAP else 0.0)
        }
        return out
    }

    /** How many of an end's [tracks] beside the down track lie on each side of it (`endTrackSides(_:)`). */
    fun endTrackSides(tracks: Int): RealLineDemoSpec.TrackSides = RealLineDemoSpec.TrackSides(east = tracks / 2, west = (tracks - 1) / 2)

    /** Why the demo cannot be built from the real data (`Failure`). */
    enum class Failure {
        /** The railways have no such line, or not its stations, or it cannot be laid. */
        NO_HIGH_SPEED_RAIL,

        /** The railways have no day of its trains. */
        NO_TIMETABLE,

        /** Decision 661: the depots have no room for the sets at night, or keep a line the timetable does not have. */
        DEPOTS_DO_NOT_FIT,
    }

    /** Swift's `throws(Failure)`. */
    sealed interface Outcome<out T> {
        data class Done<out T>(val value: T) : Outcome<T>

        data class Failed(val failure: Failure) : Outcome<Nothing>
    }

    private class FailureException(val failure: Failure) : RuntimeException(null, null, false, false)

    /** A command refused inside a chain of them: caught by [refusing], never seen outside the two engines. */
    internal class RefusedException(val error: GameError) : RuntimeException(null, null, false, false)

    /** Swift's `try`: the value, or out to the nearest [refusing]. */
    internal fun <T> GameErrorOutcome<T>.orRefuse(): T = when (this) {
        is GameErrorOutcome.Done -> value
        is GameErrorOutcome.Refused -> throw RefusedException(error)
    }

    /** Swift's `throws(GameError)` body. */
    internal inline fun <T> refusing(body: () -> T): GameErrorOutcome<T> = try {
        GameErrorOutcome.Done(body())
    } catch (refused: RefusedException) {
        GameErrorOutcome.Refused(refused.error)
    }

    // endregion

    // region Plane geometry (`RealWorldDemo.swift`)

    /** A closed stretch along a path (`ClosedRange<Double>`). */
    data class Span(val lower: Double, val upper: Double) {
        init {
            require(lower <= upper) { "A stretch ends no sooner than it begins." }
        }

        fun contains(value: Double): Boolean = lower <= value && value <= upper

        fun overlaps(other: Span): Boolean = upper >= other.lower && other.upper >= lower
    }

    /** A point or direction in the world's plan, in world units (`WorldVector`). */
    data class WorldVector(val x: Double, val y: Double) {
        constructor(point: CatalogPlanPoint) : this(point.x.toDouble(), point.y.toDouble())

        constructor(point: CatalogWorldVector) : this(point.x, point.y)

        /** The nearest whole point. */
        val plan: CatalogPlanPoint get() = CatalogPlanPoint(roundedHalfAway(x).toLong(), roundedHalfAway(y).toLong())

        /** The nearest whole point, at height [z]. */
        fun coordinate(z: Long = 0L): WorldCoordinate = WorldCoordinate(roundedHalfAway(x).toLong(), roundedHalfAway(y).toLong(), z)

        val length: Double get() = sqrt(x * x + y * y)

        val reversed: WorldVector get() = WorldVector(-x, -y)

        val unit: WorldVector
            get() {
                val length = length
                return if (length > 0) WorldVector(x / length, y / length) else this
            }

        /** The direction a quarter turn from this one. */
        val normal: WorldVector get() = WorldVector(-y, x)

        operator fun plus(other: WorldVector): WorldVector = WorldVector(x + other.x, y + other.y)

        operator fun minus(other: WorldVector): WorldVector = WorldVector(x - other.x, y - other.y)

        operator fun times(k: Double): WorldVector = WorldVector(x * k, y * k)

        fun dot(other: WorldVector): Double = x * other.x + y * other.y

        /** The angle between two directions, 0 to π. */
        fun angle(to: WorldVector): Double = acos(max(-1.0, min(1.0, unit.dot(to.unit))))

        fun distance(a: WorldVector, b: WorldVector): Double {
            val along = b - a
            val squared = along.dot(along)
            val t = if (squared > 0) max(0.0, min(1.0, (this - a).dot(along) / squared)) else 0.0
            return (a + along * t - this).length
        }
    }

    /** How far along a path its point nearest a place lies, and how far that is from the place. */
    data class Nearest(val along: Double, val away: Double)

    /** A line through points in the plan, measured along its length (`WorldPath`). */
    class WorldPath(points: List<WorldVector>) {
        /** The points, without those that repeat the one before to within a centimetre. */
        val points: List<WorldVector>

        /** The distance along the path to each point. */
        val distances: List<Double>

        init {
            val kept = ArrayList<WorldVector>(points.size)
            for (point in points) if (kept.isEmpty() || (kept.last() - point).length >= 0.64) kept += point
            val along = ArrayList<Double>(kept.size)
            along += 0.0
            for (index in 1 until kept.size) along += along.last() + (kept[index] - kept[index - 1]).length
            this.points = kept
            distances = along
        }

        val length: Double get() = distances.last()

        /** The point [at] along the path, the ends beyond it (`point(at:)`). */
        fun point(at: Double): WorldVector {
            val distance = min(max(at, 0.0), length)
            val index = lastIndex(distance)
            if (index < 0 || index >= points.size - 1) return points[points.size - 1]
            val a = distances[index]
            val b = distances[index + 1]
            val t = if (b > a) (distance - a) / (b - a) else 0.0
            return points[index] + (points[index + 1] - points[index]) * t
        }

        private fun lastIndex(atMost: Double): Int {
            var low = 0
            var high = distances.size
            while (low < high) {
                val middle = low + (high - low) / 2
                if (distances[middle] <= atMost) low = middle + 1 else high = middle
            }
            return low - 1
        }

        /** The way the path runs [at] along it: its chord [TANGENT_REACH] either way (`tangent(at:)`). */
        fun tangent(at: Double): WorldVector = (point(at + TANGENT_REACH) - point(at - TANGENT_REACH)).unit

        /** How far along the path its point nearest [point] lies (`project(_:)`). */
        fun project(point: WorldVector): Double = nearest(point).along

        /** The point of the path nearest [point], the first of equals (`nearest(_:)`). */
        fun nearest(point: WorldVector): Nearest {
            var bestAlong = 0.0
            var bestAway = Double.POSITIVE_INFINITY
            for (index in 0 until points.size - 1) {
                val away = measure(index, point)
                if (away.away < bestAway) {
                    bestAlong = away.along
                    bestAway = away.away
                }
            }
            return Nearest(bestAlong, bestAway)
        }

        internal fun measure(index: Int, point: WorldVector): Nearest {
            val a = points[index]
            val b = points[index + 1]
            val alongX = b.x - a.x
            val alongY = b.y - a.y
            val squared = alongX * alongX + alongY * alongY
            val t = if (squared > 0) max(0.0, min(1.0, ((point.x - a.x) * alongX + (point.y - a.y) * alongY) / squared)) else 0.0
            val dx = a.x + alongX * t - point.x
            val dy = a.y + alongY * t - point.y
            return Nearest(distances[index] + t * (distances[index + 1] - distances[index]), sqrt(dx * dx + dy * dy))
        }

        /** The path's points from [from] to [to] along it, the ends included (`points(from:to:)`). */
        fun points(from: Double, to: Double): List<WorldVector> {
            val a = min(max(from, 0.0), length)
            val b = min(max(to, 0.0), length)
            val inner = ArrayList<WorldVector>()
            inner += point(a)
            var index = lastIndex(a) + 1
            while (index < points.size && distances[index] < b) {
                if (distances[index] > a) inner += points[index]
                index += 1
            }
            inner += point(b)
            return inner
        }

        /** The path's segments by square cells of the plan, to ask only the few near a point (`WorldPath.Near`). */
        class Near(val path: WorldPath, val reach: Double) {
            private val cell: Double = max(reach, 1.0)
            private val cells = HashMap<Long, MutableList<Int>>()

            init {
                val points = path.points
                for (index in 0 until points.size - 1) {
                    val a = points[index]
                    val b = points[index + 1]
                    for (column in span(min(a.x, b.x), max(a.x, b.x))) {
                        for (row in span(min(a.y, b.y), max(a.y, b.y))) cells.getOrPut(key(column, row)) { ArrayList() } += index
                    }
                }
            }

            /** What [WorldPath.nearest] answers when its nearest point is within [reach]; `null` when it is further. */
            fun nearest(point: WorldVector): Nearest? {
                val margin = reach + 0.64
                var best = Nearest(0.0, Double.POSITIVE_INFINITY)
                var segment = -1
                for (column in span(point.x - margin, point.x + margin)) {
                    for (row in span(point.y - margin, point.y + margin)) {
                        for (index in cells[key(column, row)] ?: continue) {
                            val here = path.measure(index, point)
                            if (here.away < best.away || (here.away == best.away && index < segment)) {
                                best = here
                                segment = index
                            }
                        }
                    }
                }
                return best.takeIf { it.away <= reach }
            }

            private fun span(low: Double, high: Double): LongRange = floor(low / cell).toLong()..floor(high / cell).toLong()

            private fun key(column: Long, row: Long): Long = column * 4_294_967_296L + row
        }

        companion object {
            /** How far either way [tangent] looks (`tangentReach`). */
            const val TANGENT_REACH = 25.0 * METRE
        }
    }

    /** The four control points of a cubic. */
    data class Cubic(val p0: WorldVector, val p1: WorldVector, val p2: WorldVector, val p3: WorldVector)

    // endregion

    // region Heights over the ground, asked of the caller

    /** The heights of a track along a path (what `TrackPlan` reads of iOS's `TrackRise`). */
    interface TrackRise {
        /** Whether a straight grade from [from] to [to] keeps within [within] of the line. */
        fun fits(from: Double, to: Double, within: Double): Boolean

        /** The height of a node [at] along the path. */
        fun node(at: Double): Long

        /** Whether a node may stand there, near enough the ground. */
        fun allowsNode(at: Double): Boolean

        /** Decision 975: whether a node may stand there deep under the ground. */
        fun allowsDeepNode(at: Double): Boolean
    }

    /** What carries a stretch of the real line (`RealRailStructures.Kind`). */
    enum class CarriedKind { BRIDGE, TUNNEL }

    /** A stretch the real line runs on a bridge or in a tunnel (`TrackRise.Carried`). */
    data class Carried(val range: Span, val kind: CarriedKind, val length: Double = range.upper - range.lower, val rail: Double? = null)

    /** A stretch of the path that is level, somewhere from [low] to [high] (`TrackRise.Level`). */
    data class RiseLevel(val range: Span, val low: Double, val high: Double)

    /** The real ground and the real line's structures, and the line of heights laid over them. */
    interface Surroundings {
        /** The heights of [blocks] (`HeightGrid.ground(of:frame:)`). */
        fun ground(blocks: List<LandBlock>, frame: CatalogWorldFrame): List<GroundBlock>

        /** The real structures of [system] along [path] (`RealRailStructures.stretches(along:frame:system:)`). */
        fun stretches(path: WorldPath, frame: CatalogWorldFrame, system: String): List<Carried>

        /** `TrackRise(path:ground:water:levels:carried:smooth:taut:)` with no water, smooth and taut; `null` where no line fits. */
        fun rise(path: WorldPath, ground: (WorldVector) -> Double, levels: List<RiseLevel>, carried: List<Carried>): TrackRise?
    }

    /** What [rise] found: the heights, and the ground read for them. */
    class Risen(val rise: TrackRise?, val ground: List<GroundBlock>)

    /**
     * The heights of a track along [path] over the real ground (decision 279,
     * `rise(along:levels:railways:system:heights:frame:)`): each of [levels]
     * level within [STATION_REACH] of the ground, or of a viaduct's height or
     * a tunnel's depth where the real one is in one.
     */
    fun rise(path: WorldPath, levels: List<Span>, system: String, surroundings: Surroundings, frame: CatalogWorldFrame): Risen {
        val points = ArrayList<CatalogPlanPoint>()
        // `stride(from: 0, through:, by:)`: each step from its count, not added up.
        val step = 32 * METRE
        var count = 0
        while (count * step <= path.length) {
            val distance = count * step
            val point = path.point(distance)
            val side = path.tangent(distance).normal
            for (reach in listOf(-GROUND_REACH, 0.0, GROUND_REACH)) points += (point + side * reach).plan
            count += 1
        }
        val mapped = landed(GroundEngine.mapGround(Ground.FLAT, hasTrack = false))
        val read = surroundings.ground(GroundEngine.missingBlocks(mapped, frame.bounds, points), frame)
        val ground = landed(GroundEngine.setGround(mapped, frame.bounds, hasTrack = false, blocks = read))
        fun height(point: WorldVector): Double = (GroundEngine.height(ground, frame.bounds, point.plan) ?: 0L).toDouble()
        val carried = surroundings.stretches(path, frame, system)
        fun inner(kind: CarriedKind): List<Span> =
            carried.filter { it.kind == kind && it.range.upper - it.range.lower >= SHORTEST_CARRIED }
                .map { Span(it.range.lower + CARRIED_INSET, it.range.upper - CARRIED_INSET) }
        val viaducts = inner(CarriedKind.BRIDGE)
        val tunnels = inner(CarriedKind.TUNNEL)
        val asked = levels.map { range ->
            val middle = (range.lower + range.upper) / 2
            var at = height(path.point(middle))
            if (viaducts.any { it.contains(middle) }) {
                at += CARRIED_HEIGHT + STATION_REACH
            } else if (tunnels.any { it.contains(middle) }) {
                at -= CARRIED_DEPTH + STATION_REACH
            }
            RiseLevel(range, at - STATION_REACH, at + STATION_REACH)
        }
        val rise = surroundings.rise(path, ::height, asked, carried) ?: return Risen(null, emptyList())
        return Risen(rise, read.sortedBy { it.block })
    }

    private fun <T> landed(outcome: LandBlockOutcome<T>): T = when (outcome) {
        is LandBlockOutcome.Done -> outcome.value
        is LandBlockOutcome.Refused -> error("The demo's ground does not read: ${outcome.error}")
    }

    // endregion

    // region Laying track (`RealWorldDemo.TrackPlan`, `RealWorldDemo.Track`)

    /** A planned node, and the way the track runs there. */
    data class PlanNode(val point: CatalogPlanPoint, val direction: WorldVector)

    /**
     * Track to lay along a path (`RealWorldDemo.TrackPlan`), as far as this
     * file lays it: without the loose first edge, the close stretches, the
     * given ends, the folds and the short bridges, which the demos never ask.
     */
    class TrackPlan private constructor(
        val path: WorldPath,
        /** Each node, along the path. */
        val distances: List<Double>,
        val nodes: List<PlanNode>,
        val curves: List<TrackClearanceCurve.Cubic>,
        /** The height of each node, in world units: 0 on flat ground. */
        val heights: List<Long>,
        /** What carries each edge. */
        val structure: TrackProfileStructure,
    ) {
        /** Each edge's length, as the game works it out (`lengths`). */
        val lengths: List<Long>
            get() = curves.indices.mapNotNull { index ->
                val from = nodes[index].point
                val to = nodes[index + 1].point
                TrackGeometry.of(WorldCoordinate(from.x, from.y), WorldCoordinate(to.x, to.y), curves[index])?.length
            }

        /** The place of node [index], at its height. */
        fun coordinate(index: Int): WorldCoordinate = WorldCoordinate(nodes[index].point.x, nodes[index].point.y, heights[index])

        /**
         * Builds the track, from [start] and to [end] if they are built
         * (`build(in:start:end:together:gauge:)`); [together], its edges as one
         * command.
         */
        fun build(
            world: GameWorldEngine.GameWorld,
            start: TrackNodeID? = null,
            end: TrackNodeID? = null,
            together: Boolean = false,
            gauge: TrackGauge? = null,
            ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
        ): GameErrorOutcome<Track> = refusing {
            val ids = nodes.indices.map { index ->
                when {
                    index == 0 && start != null -> start
                    index == nodes.size - 1 && end != null -> end
                    else -> GameWorldOperationsEngine.buildTrackNode(world, coordinate(index)).orRefuse()
                }
            }
            // Decision 970: built from its start, so track it ends at gives its gauge too.
            val laid = gauge ?: start?.let { world.network.gauge(it) } ?: end?.let { world.network.gauge(it) }
            val edges = if (together) {
                GameWorldOperationsEngine.buildTrackEdges(
                    world,
                    curves.mapIndexed { index, curve ->
                        RailwayNetworkEngine.TrackEdgePlan(ids[index], ids[index + 1], curve, structure = structure, gauge = laid)
                    },
                    ops,
                ).orRefuse()
            } else {
                curves.mapIndexed { index, curve ->
                    GameWorldOperationsEngine.buildTrackEdge(
                        world, ids[index], ids[index + 1], curve, structure = structure, gauge = laid, ops = ops,
                    ).orRefuse()
                }
            }
            Track(this, ids, edges)
        }

        companion object {
            /**
             * Track along [path] with nodes at the [forced] distances and
             * wherever the fit needs one, never within a platform [avoiding]
             * or its margin (`init(_:forced:avoiding:…)`).
             */
            fun along(
                path: WorldPath,
                forced: List<Double>,
                avoiding: List<Span>,
                rise: TrackRise? = null,
                structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
                tolerance: Double,
                longestEdge: Double,
                heightFit: Double,
            ): TrackPlan {
                val keepOut = avoiding.map { Span(it.lower - RealLineDemoSpec.PLATFORM_MARGIN, it.upper + RealLineDemoSpec.PLATFORM_MARGIN) }
                fun cubic(a: Double, b: Double): Cubic {
                    val p0 = path.point(a)
                    val p3 = path.point(b)
                    val handle = (b - a) / 3
                    return Cubic(p0, p0 + path.tangent(a) * handle, p3 - path.tangent(b) * handle, p3)
                }
                // Splits until every piece is close enough to the path.
                val cuts = ArrayList<Double>()
                fun split(a: Double, b: Double) {
                    val length = b - a
                    val turn = path.tangent(a).angle(path.tangent(b))
                    val near = deviation(cubic(a, b), path, a, b) <= tolerance
                    val level = rise?.fits(a, b, heightFit) ?: true
                    // Decision 975: and no edge rises more than GameCore takes.
                    val low = rise?.let { abs(it.node(b) - it.node(a)) <= GREATEST_EDGE_RISE } ?: true
                    if (length <= longestEdge && turn <= SHARPEST_TURN && near && level && low) return
                    if (length <= 2 * SHORTEST_EDGE) return
                    var cut = (a + b) / 2
                    val zone = keepOut.firstOrNull { it.contains(cut) }
                    if (zone != null) {
                        cut = when {
                            zone.lower > a + SHORTEST_EDGE -> zone.lower
                            zone.upper < b - SHORTEST_EDGE -> zone.upper
                            else -> return
                        }
                    }
                    if (rise != null && !rise.allowsNode(cut)) {
                        // The nearest place a node may stand, every 16 m either way.
                        val step = 16 * METRE
                        val middle = cut
                        val place = (1..(length / step).toInt()).asSequence()
                            .flatMap { sequenceOf(middle - it.toDouble() * step, middle + it.toDouble() * step) }
                            .firstOrNull { at ->
                                at > a + SHORTEST_EDGE && at < b - SHORTEST_EDGE && rise.allowsNode(at) && keepOut.none { it.contains(at) }
                            }
                        if (place != null) {
                            cut = place
                        } else if (low || !rise.allowsDeepNode(cut)) {
                            return
                        }
                    }
                    split(a, cut)
                    cuts += cut
                    split(cut, b)
                }
                // `Set`: one of each, and 0 and -0 are one.
                val nodesAt = forced.map { it + 0.0 }.distinct().sorted()
                val all = ArrayList<Double>()
                for (index in 0 until nodesAt.size - 1) {
                    all += nodesAt[index]
                    split(nodesAt[index], nodesAt[index + 1])
                }
                all += cuts
                all += nodesAt.last()
                all.sort()
                val nodes = all.map { PlanNode(path.point(it).plan, path.tangent(it)) }
                val curves = (0 until all.size - 1).map { index ->
                    val handle = (all[index + 1] - all[index]) / 3
                    val c1 = WorldVector(nodes[index].point) + nodes[index].direction * handle
                    val c2 = WorldVector(nodes[index + 1].point) - nodes[index + 1].direction * handle
                    TrackClearanceCurve.Cubic(c1.plan, c2.plan)
                }
                return TrackPlan(path, all, nodes, curves, all.map { rise?.node(it) ?: 0L }, structure)
            }

            /**
             * Track beside [plan] (`init(beside:at:offsets:following:)`): a node
             * at each of its nodes [at], [offsets] to the side, and cubic edges
             * that leave and reach each along [plan]'s way there. [following],
             * the handles grow and shrink with the chord where two nodes in a
             * row stand off by the same (decisions 535, 726).
             */
            fun beside(
                plan: TrackPlan, at: List<Int>, offsets: List<Double>, following: Boolean = false, slopes: List<Double> = emptyList(),
            ): TrackPlan {
                val distances = at.map { plan.distances[it] }
                val nodes = at.indices.map { place ->
                    val node = plan.nodes[at[place]]
                    val direction = node.direction.unit
                    val slope = if (slopes.isEmpty()) 0.0 else slopes[place]
                    PlanNode(
                        (WorldVector(node.point) + direction.normal * offsets[place]).plan,
                        if (slope == 0.0) direction else (direction + direction.normal * slope).unit,
                    )
                }
                val curves = (0 until distances.size - 1).map { index ->
                    var handle = (distances[index + 1] - distances[index]) / 3
                    val same = following && offsets[index] == offsets[index + 1]
                    val from = WorldVector(nodes[index].point)
                    val to = WorldVector(nodes[index + 1].point)
                    if (same) {
                        val chord = (WorldVector(plan.nodes[at[index + 1]].point) - WorldVector(plan.nodes[at[index]].point)).length
                        val beside = (to - from).length
                        if (chord > 0) handle *= beside / chord
                    }
                    var handles = handle to handle
                    if (same && at[index + 1] == at[index] + 1) {
                        // Each end's handle fitted to keep it the offset off the other's edge.
                        val curve = plan.curves[at[index]]
                        val main = Cubic(
                            WorldVector(plan.nodes[at[index]].point), WorldVector(curve.control1),
                            WorldVector(curve.control2), WorldVector(plan.nodes[at[index + 1]].point),
                        )
                        handles = fittedHandles(main, from, nodes[index].direction, to, nodes[index + 1].direction, abs(offsets[index]), handle)
                    }
                    TrackClearanceCurve.Cubic(
                        (from + nodes[index].direction * handles.first).plan, (to - nodes[index + 1].direction * handles.second).plan,
                    )
                }
                return TrackPlan(plan.path, distances, nodes, curves, at.map { plan.heights[it] }, plan.structure)
            }

            /** How far [curve] strays from running [offset] off [main], sampled at sixteenths (`strayFromOffset(_:main:offset:)`). */
            fun strayFromOffset(curve: Cubic, main: List<WorldVector>, offset: Double): Double {
                var farthest = 0.0
                for (step in 1 until 16) {
                    val away = nearest(point(curve, step.toDouble() / 16), main)
                    farthest = max(farthest, abs(away - offset))
                }
                return farthest
            }

            private fun nearest(point: WorldVector, line: List<WorldVector>): Double {
                var nearest = Double.POSITIVE_INFINITY
                for (index in 0 until line.size - 1) nearest = min(nearest, point.distance(line[index], line[index + 1]))
                return nearest
            }

            /** The point of [curve] at [t] (`point(on:at:)`). */
            fun point(curve: Cubic, t: Double): WorldVector {
                val u = 1 - t
                return curve.p0 * (u * u * u) + curve.p1 * (3 * u * u * t) + curve.p2 * (3 * u * t * t) + curve.p3 * (t * t * t)
            }

            /**
             * The handles, from [start] and to [end], of a cubic [offset]
             * beside [main] (`fittedHandles(beside:from:_:to:_:offset:handle:)`):
             * [handle] at both where that keeps within half a metre, otherwise
             * the pair within 5 % of it that strays least.
             */
            fun fittedHandles(
                main: Cubic,
                start: WorldVector,
                startWay: WorldVector,
                end: WorldVector,
                endWay: WorldVector,
                offset: Double,
                handle: Double,
            ): Pair<Double, Double> {
                val samples = (0..128).map { point(main, it.toDouble() / 128) }
                fun stray(h1: Double, h2: Double): Double =
                    strayFromOffset(Cubic(start, start + startWay * h1, end - endWay * h2, end), samples, offset)
                var best = handle to handle
                var least = stray(handle, handle)
                if (least <= 0.5 * METRE) return best
                var centre = best
                for (step in doubleArrayOf(0.005, 0.0005)) {
                    for (i in -10..10) {
                        for (j in -10..10) {
                            val h1 = centre.first + handle * step * i.toDouble()
                            val h2 = centre.second + handle * step * j.toDouble()
                            val stray = stray(h1, h2)
                            if (stray < least) {
                                best = h1 to h2
                                least = stray
                            }
                        }
                    }
                    centre = best
                }
                return best
            }

            /** How far [curve] strays from [path] between [a] and [b], sampled at sixteenths (`deviation(of:from:between:and:)`). */
            fun deviation(curve: Cubic, path: WorldPath, a: Double, b: Double): Double {
                val points = path.points(a, b)
                var farthest = 0.0
                for (step in 1 until 16) farthest = max(farthest, nearest(point(curve, step.toDouble() / 16), points))
                return farthest
            }
        }
    }

    /** Track built from a plan: its nodes and edges (`RealWorldDemo.Track`). */
    class Track(val plan: TrackPlan, val nodes: List<TrackNodeID>, val edges: List<TrackEdgeID>) {
        /** The node [at] along the path, if one stands there (`node(at:)`). */
        fun node(at: Double): TrackNodeID? = plan.distances.indexOfFirst { abs(it - at) < 1 }.takeIf { it >= 0 }?.let { nodes[it] }

        /** The edge [at] along the path is on, and how far along the edge it is, in the edge's own length (`edge(at:in:)`). */
        fun edge(at: Double, world: GameWorldEngine.GameWorld): Pair<TrackEdgeID, Long> {
            val distances = plan.distances
            val index = max(0, min(edges.size - 1, distances.indexOfLast { it <= at }))
            val a = distances[index]
            val b = distances[index + 1]
            val length = (world.network.lengthOfEdge(edges[index]) ?: 0L).toDouble()
            return edges[index] to roundedHalfAway((at - a) / (b - a) * length).toLong()
        }
    }

    // endregion

    // region The real day (`HighSpeedTimetable.swift`)

    /** One day's trains of a scheduled system (iOS `RealDailySchedule`, as far as the demos read it). */
    data class DailySchedule(val trains: List<Train>) {
        data class Stop(val name: String, val arrivalSecond: Long, val departureSecond: Long, /** Whether the train stops, not just passes. */ val stops: Boolean)

        data class Train(val stops: List<Stop>, /** The model the data names, when it names one. */ val model: String? = null)
    }

    /** A set at midnight: the station it stands at, whether its first run leaves southbound, and the second it leaves. */
    data class OvernightSet(val station: Int, val southbound: Boolean, val leaving: Long)

    /** One of the demo's lines (`HighSpeedTimetable.Line`). */
    data class TimetableLine(
        val english: String,
        val chinese: String,
        /** Its stops, by station index. */
        val stops: List<Int>,
        /** Its runs, the real trains' and the positioning runs, by first departure. */
        val runs: List<LineRunsEngine.LineRun>,
        /** How many of [runs] are positioning runs. */
        val positioning: Int,
        /** Its sets at midnight, the earliest to leave first. */
        val overnight: List<OvernightSet>,
    ) {
        /** How many sets it needs. */
        val sets: Int get() = overnight.size
    }

    /**
     * The real day as the demo's lines run it (`HighSpeedTimetable`, decision
     * 197): each real train on the line that takes the fewest calls to add or
     * drop, with the positioning runs and the sets each line needs to run the
     * same day again and again.
     */
    class HighSpeedTimetable(schedule: DailySchedule, names: List<String>, distances: List<Double>, kinds: List<RealLineDemoSpec.Kind>) {
        val lines: List<TimetableLine>

        private class Call(val station: Int, val arrival: Long, val departure: Long)

        private class Train(val calls: List<Call>, val passes: Map<Int, Long>)

        private class Ready(val at: Long, val stop: Int)

        init {
            val trains = kinds.map { ArrayList<Train>() }
            for (train in schedule.trains) {
                val calls = train.stops.filter { it.stops }.mapNotNull { stop ->
                    names.indexOf(stop.name).takeIf { it >= 0 }?.let { Call(it, stop.arrivalSecond, stop.departureSecond) }
                }
                val passes = HashMap<Int, Long>()
                for (stop in train.stops) {
                    if (stop.stops) continue
                    val station = names.indexOf(stop.name)
                    if (station >= 0) passes[station] = stop.arrivalSecond
                }
                if (calls.size < 2) continue
                val low = calls.minOf { it.station }
                val high = calls.maxOf { it.station }
                val called = calls.map { it.station }.toSet()
                var best = -1
                var bestChanges = 0
                var bestAdded = 0
                for ((kind, line) in kinds.withIndex()) {
                    if (low !in line.stops || high !in line.stops) continue
                    val models = line.models
                    if (models != null && (train.model == null || train.model !in models)) continue
                    if (line.endToEnd && (low != line.stops.first() || high != line.stops.last())) continue
                    val between = line.stops.filter { it in low..high }.toSet()
                    val added = (between - called).size
                    val changes = added + (called - between).size
                    if (best < 0 || changes < bestChanges || (changes == bestChanges && added < bestAdded)) {
                        best = kind
                        bestChanges = changes
                        bestAdded = added
                    }
                }
                if (best >= 0) trains[best] += Train(calls, passes)
            }
            lines = kinds.mapIndexed { kind, line -> line(line, trains[kind], distances) }
        }

        companion object {
            /** How soon a set that ends a run may take the next (`turnaround`). */
            const val TURNAROUND: Long = 10 * 60

            /** How far ahead a set's own line is looked at (`lookahead`). */
            const val LOOKAHEAD: Long = 2 * 3_600

            /** How long after it is ready a positioning run leaves (`positioningDelay`). */
            const val POSITIONING_DELAY: Long = 5 * 60

            private val byDeparture = compareBy<LineRunsEngine.LineRun>({ it.times[0].departure }, { it.from })

            /** One line's runs, positioning runs and sets (`line(_:trains:distances:)`). */
            private fun line(kind: RealLineDemoSpec.Kind, trains: List<Train>, distances: List<Double>): TimetableLine {
                val stops = kind.stops
                val lead = LineRunsEngine.EARLIEST_DISPATCH
                val real = trains.map { run(it, stops, distances) }.sortedWith(byDeparture)

                // A positioning run copies the times of a real train calling at all the line's stops, the same way.
                fun template(southbound: Boolean): LineRunsEngine.LineRun? =
                    real.firstOrNull { it.isOutbound == southbound && setOf(it.from, it.to) == setOf(0, stops.size - 1) }
                val south = template(southbound = true)
                val north = template(southbound = false)
                fun positioning(from: Int, to: Int, leaving: Long): LineRunsEngine.LineRun {
                    val southbound = from < to
                    val template = checkNotNull(if (southbound) south else north) {
                        "No train of ${kind.english} calls at all its stops ${if (southbound) "southbound" else "northbound"}"
                    }
                    val start = template.calls.indexOf(from)
                    val end = template.calls.indexOf(to)
                    val shift = leaving - template.times[start].departure
                    val times = template.times.subList(start, end + 1)
                        .map { LineRunsEngine.LineRunTime(it.arrival + shift, it.departure + shift) }.toMutableList()
                    times[0] = LineRunsEngine.LineRunTime(leaving, leaving)
                    times[times.size - 1] = LineRunsEngine.LineRunTime(times.last().arrival, times.last().arrival)
                    return LineRunsEngine.LineRun(from, to, times)
                }

                // Where the day leaves sets to spare and where it ends short.
                val spare = IntArray(stops.size)
                val short = IntArray(stops.size)
                for (run in real) {
                    short[run.from] += 1
                    spare[run.to] += 1
                }
                for (index in stops.indices) {
                    val net = spare[index] - short[index]
                    spare[index] = max(0, net)
                    short[index] = max(0, -net)
                }

                // The day in time order: sets ready at each stop, and runs taking them; a run that finds none takes one standing there
                // since midnight.
                val ready = stops.map { ArrayDeque<Long>() }
                val arriving = ArrayList<Ready>()
                val overnight = ArrayList<OvernightSet>()
                val runs = ArrayList(real)
                var positioned = 0
                fun arrive(at: Long, stop: Int) {
                    val index = arriving.indexOfFirst { it.at > at || (it.at == at && it.stop > stop) }
                    arriving.add(if (index >= 0) index else arriving.size, Ready(at, stop))
                }

                // How many sets the stop needs over the next two hours beyond those arriving.
                fun wanted(stop: Int, time: Long): Int {
                    val events = ArrayList<Pair<Long, Int>>()
                    for (run in real) {
                        val at = run.times[0].departure - lead
                        if (run.from == stop && at in time..time + LOOKAHEAD) events += at to -1
                    }
                    for (set in arriving) if (set.stop == stop && set.at <= time + LOOKAHEAD) events += set.at to 1
                    events.sortWith(compareBy({ it.first }, { -it.second }))
                    var balance = 0
                    var need = 0
                    for (event in events) {
                        balance += event.second
                        need = max(need, -balance)
                    }
                    return need
                }

                fun settle(until: Long) {
                    while (arriving.isNotEmpty() && arriving[0].at <= until) {
                        val set = arriving.removeAt(0)
                        ready[set.stop].addLast(set.at)
                        if (spare[set.stop] <= 0 || ready[set.stop].size <= wanted(set.stop, set.at)) continue
                        // The stop short of the most sets, the first of equals.
                        val target = short.indices.filter { short[it] > 0 }.maxWithOrNull(compareBy({ short[it] }, { -it })) ?: continue
                        spare[set.stop] -= 1
                        short[target] -= 1
                        ready[set.stop].removeAt(ready[set.stop].size - 1)
                        val leg = positioning(set.stop, target, set.at + POSITIONING_DELAY)
                        runs += leg
                        positioned += 1
                        arrive(leg.times.last().arrival + TURNAROUND, target)
                    }
                }
                for (run in real) {
                    val leaving = run.times[0].departure
                    settle(leaving - lead)
                    if (ready[run.from].isEmpty()) {
                        overnight += OvernightSet(stops[run.from], run.isOutbound, leaving)
                    } else {
                        ready[run.from].removeAt(0)
                    }
                    arrive(run.times.last().arrival + TURNAROUND, run.to)
                }
                settle(Long.MAX_VALUE)
                // What the day still leaves to spare runs back at night, after the last set there is ready.
                for (from in spare.indices) {
                    while (spare[from] > 0) {
                        val target = short.indices.firstOrNull { short[it] > 0 } ?: break
                        val last = ready[from].lastOrNull() ?: break
                        spare[from] -= 1
                        short[target] -= 1
                        ready[from].removeAt(ready[from].size - 1)
                        runs += positioning(from, target, last + POSITIONING_DELAY)
                        positioned += 1
                    }
                }
                runs.sortWith(byDeparture.thenBy { it.to })
                return TimetableLine(
                    kind.english, kind.chinese, stops, runs, positioned, overnight.sortedWith(compareBy({ it.leaving }, { it.station })),
                )
            }

            /** A real train as a run of the line: a stop it passes timed when it passes, or between its calls either side by distance. */
            private fun run(train: Train, stops: List<Int>, distances: List<Double>): LineRunsEngine.LineRun {
                val calls = train.calls
                val southbound = calls.first().station < calls.last().station
                val from = stops.indexOf(calls.first().station)
                val to = stops.indexOf(calls.last().station)
                val times = LineRunsEngine.LineRun(from, to, emptyList()).calls.map { index ->
                    val station = stops[index]
                    val call = calls.firstOrNull { it.station == station }
                    val passing = train.passes[station]
                    if (call != null) {
                        LineRunsEngine.LineRunTime(call.arrival, call.departure)
                    } else if (passing != null) {
                        LineRunsEngine.LineRunTime(passing, passing)
                    } else {
                        val before = calls.last { if (southbound) it.station < station else it.station > station }
                        val after = calls.first { if (southbound) it.station > station else it.station < station }
                        val share = (distances[station] - distances[before.station]) / (distances[after.station] - distances[before.station])
                        val time = before.departure + roundedHalfAway((after.arrival - before.departure).toDouble() * share).toLong()
                        LineRunsEngine.LineRunTime(time, time)
                    }
                }
                return LineRunsEngine.LineRun(from, to, times)
            }
        }
    }

    // endregion

    // region The layout

    /** The real data a layout is worked out from (iOS `RealRailways`): the lines, the stations, and the day of the spec's system. */
    class DemoRailways(
        val railways: RealLineDemoRailways,
        val schedule: DailySchedule?,
        /** What a station is called on the screen (`RealRailways.Station.name(in:)`). */
        val stationName: (RealLineDemoRailways.Station, AdvisorLanguage) -> String = { station, _ -> station.id.substringAfter('|') },
    )

    /** A real station: the data's, and where it is in the world (`Stop`). */
    class Stop(val station: RealLineDemoRailways.Station, val point: WorldVector)

    /** Two tracks side by side, the down one's and the up one's. */
    class Pair2<T>(val down: T, val up: T)

    /** A depot as laid out (`HighSpeedDemo.Depot`, decisions 221, 281, 618, 634). */
    class Depot(
        val real: RealLineDemoDepot,
        /** Where its sidings leave the down track (or its [lead]) and where they end, along the down track's path. */
        val entry: Double,
        val deadEnd: Double,
        /** Decision 281: its own track beside the down track from the south end's throat to [entry]. */
        val lead: TrackPlan?,
        /** Each side's sidings, the nearest the down track first. */
        val east: List<TrackPlan>,
        val west: List<TrackPlan>,
        /** The stations whose sets stand here, by index. */
        val serving: List<Int>,
        val platformLength: Long,
    ) {
        /** Whether the sidings run south of where they leave the down track. */
        val southward: Boolean get() = deadEnd > entry

        /** Where the platform of each siding lies along the down track's path. */
        val platform: Span
            get() {
                val length = platformLength.toDouble()
                return if (southward) {
                    Span(deadEnd - RealLineDemoSpec.PLATFORM_MARGIN - length, deadEnd - RealLineDemoSpec.PLATFORM_MARGIN)
                } else {
                    Span(deadEnd + RealLineDemoSpec.PLATFORM_MARGIN, deadEnd + RealLineDemoSpec.PLATFORM_MARGIN + length)
                }
            }
    }

    private class Ladder(
        val real: RealLineDemoDepot,
        val entry: Double,
        val deadEnd: Double,
        val east: Int,
        val west: Int,
        val serving: List<Int>,
    ) {
        val way: Double get() = if (deadEnd > entry) 1.0 else -1.0
    }

    private data class Turn(val north: Boolean, val south: Boolean)

    /** Works out where everything goes (`Layout.init(railways:spec:heights:)`); [surroundings], `null` for flat ground. */
    fun layout(railways: DemoRailways, spec: RealLineDemoSpec, surroundings: Surroundings? = null): Outcome<Layout> = try {
        Outcome.Done(Layout(railways, spec, surroundings))
    } catch (failed: FailureException) {
        Outcome.Failed(failed.failure)
    }

    /**
     * Where everything goes (`HighSpeedDemo.Layout`), worked out before
     * anything is built, so the game can start with what it costs: [plan], the
     * down track on the real alignment, and [up], the up track beside it.
     */
    class Layout internal constructor(railways: DemoRailways, val spec: RealLineDemoSpec, surroundings: Surroundings?) {
        val plan: TrackPlan
        val up: TrackPlan

        /** Each station's loops between the ends, by the station's index. */
        val loops: Map<Int, Pair2<TrackPlan>>

        /** The second loops outside them, where sets turn back and stand. */
        val outerLoops: Map<Int, Pair2<TrackPlan>>

        /** The crossovers of the stations where sets turn back, from the up track to the down track. */
        val crossovers: Map<Int, List<TrackPlan>>

        /** Where each station where sets turn back reaches, from its north crossover to its south one. */
        val turnbackReach: Map<Int, Span>

        /** Each end's tracks beside the down track (decision 228), east then west. */
        val endTracks: RealLineDemoSpec.Ends<List<TrackPlan>>

        /** The real depots, north to south. */
        val depots: List<Depot>

        /** The crossovers from the up track to the down track north of a depot beside the line. */
        val depotCrossovers: List<TrackPlan>
        val stops: List<Stop>
        val platforms: List<Span>
        val timetable: HighSpeedTimetable

        /** Where the up track leaves the down track in the north and joins it again in the south. */
        val junctions: RealLineDemoSpec.Ends<Double>

        /** The ground it is laid over (decision 279): none when it is flat. */
        val ground: List<GroundBlock>

        init {
            val frame = HighSpeedDemoEngine.frame
            val points = spec.path(railways.railways, frame).map(::WorldVector)
            stops = spec.stationNames.mapNotNull { name ->
                railways.railways.stations.firstOrNull { it.id == "${spec.stationIDPrefix}$name" }?.let {
                    Stop(it, WorldVector(frame.worldPosition(it.coordinate.latitude, it.coordinate.longitude)))
                }
            }
            if (points.size <= 1 || stops.size != spec.stationNames.size) throw FailureException(Failure.NO_HIGH_SPEED_RAIL)
            val schedule = railways.schedule ?: throw FailureException(Failure.NO_TIMETABLE)
            val depotLines = spec.depots.map { it.lineIndices(spec.kinds) }
            // Decision 661: every line a depot keeps is one of the kinds.
            if (spec.depots.indices.any { spec.depots[it].lines != null && depotLines[it] == null }) throw FailureException(Failure.DEPOTS_DO_NOT_FIT)
            val path = WorldPath(points)
            val platforms = stops.map { platformZone(path, it.point, spec.platformLength) }
            this.platforms = platforms
            val middles = platforms.map { (it.lower + it.upper) / 2 }
            timetable = HighSpeedTimetable(schedule, spec.stationNames, middles, spec.kinds)
            val last = platforms.size - 1

            // The sets each station has at night, and where sets turn back between the ends.
            val standing = IntArray(platforms.size)
            for (line in timetable.lines) for (set in line.overnight) standing[set.station] += 1
            val turns = sortedMapOf<Int, Turn>()
            for (line in timetable.lines) {
                for ((place, station) in line.stops.withIndex()) {
                    fun more(southbound: Boolean): Boolean =
                        line.runs.count { it.from == place && it.isOutbound == southbound } > line.runs.count { it.to == place && it.isOutbound == southbound }
                    val north = more(southbound = false)
                    val south = more(southbound = true)
                    if ((!north && !south) || station == 0 || station == last) continue
                    val turn = turns[station] ?: Turn(north = false, south = false)
                    turns[station] = Turn(turn.north || north, turn.south || south)
                }
            }

            // Decision 221: the depots, where OpenStreetMap has them along the line, and how far to its side.
            val along = ArrayList<Double>()
            val side = ArrayList<Double>()
            for (depot in spec.depots) {
                val point = WorldVector(frame.worldPosition(depot.latitude, depot.longitude))
                val at = path.project(point)
                along += at + depot.shift
                side += (point - path.point(at)).dot(path.tangent(at).normal)
            }
            // Decision 618: a depot of a fixed size takes as many as it has sidings, the rest the next nearest.
            val serving = spec.depots.map { ArrayList<Int>() }
            val keeping = IntArray(spec.depots.size)
            val nearestDepot = sortedMapOf<Int, Int>()
            for (station in standing.indices) {
                if (standing[station] <= 0) continue
                val nearest = spec.depots.indices.sortedWith(compareBy({ abs(along[it] - middles[station]) }, { it }))
                nearestDepot[station] = nearest[0]
                // The nearest serves it though full, or kept for other lines.
                serving[nearest[0]] += station
                for ((kind, line) in timetable.lines.withIndex()) {
                    var left = line.overnight.count { it.station == station }
                    for (depot in nearest) {
                        if (left <= 0 || depotLines[depot]?.contains(kind) == false) continue
                        val room = spec.depots[depot].sidings?.let { it - keeping[depot] } ?: left
                        if (room <= 0) continue
                        val taken = min(room, left)
                        if (station !in serving[depot]) serving[depot] += station
                        keeping[depot] += taken
                        left -= taken
                    }
                    // Decision 661: more sets at night than the depots keeping their lines have room for.
                    if (left != 0) throw FailureException(Failure.DEPOTS_DO_NOT_FIT)
                }
            }
            // Decision 228: a station whose sets stand at night in the depot beyond the north end turns them north there and back.
            for (index in along.indices) {
                if (along[index] >= platforms[0].lower) continue
                for ((station, nearest) in nearestDepot) {
                    if (nearest == index && station != 0 && station != last) turns[station] = Turn(north = true, south = turns[station]?.south ?: false)
                }
            }
            val turnbacks = turns.keys.toList()
            val between = (1 until last).toList()
            // A turnback station with more sets at night than its loops take has a second loop beside each.
            val outer = turnbacks.filter { standing[it] > 2 }

            val ramp = RAMP_LENGTH
            val margin = RealLineDemoSpec.PLATFORM_MARGIN
            val step = YARD_STEP
            val reach = CROSSOVER_REACH
            val sides = spec.endTrackSides
            val northReach = max(sides.north.east, sides.north.west)
            val southReach = max(sides.south.east, sides.south.west)
            require(northReach >= 1 && southReach >= 1) { "Each end has a track beside the down track." }
            // The turnouts a ramp beyond each end's tracks, the up track's ramps a ramp long.
            val junctions = RealLineDemoSpec.Ends(
                north = platforms[0].upper + margin + (northReach.toDouble() + 1) * ramp,
                south = platforms[last].lower - margin - (southReach.toDouble() + 1) * ramp,
            )
            this.junctions = junctions
            val upNorth = junctions.north + ramp
            val upSouth = junctions.south - ramp
            fun loopNodes(zone: Span): List<Double> =
                listOf(zone.lower - margin - ramp, zone.lower - margin, zone.upper + margin, zone.upper + margin + ramp)
            fun outerEnds(station: Int): Pair<Double, Double> {
                val nodes = loopNodes(platforms[station])
                return if (station in outer) nodes[0] - ramp to nodes[3] + ramp else nodes[0] to nodes[3]
            }
            fun crossoverNodes(station: Int): List<List<Double>> {
                val (north, south) = outerEnds(station)
                val turn = turns.getValue(station)
                return (if (turn.north) listOf(listOf(north - 2 * reach, north - reach)) else emptyList()) +
                    (if (turn.south) listOf(listOf(south + reach, south + 2 * reach)) else emptyList())
            }

            // Where each depot's sidings leave the down track and end, and how many on each side.
            val ladders = spec.depots.indices.mapNotNull { index ->
                if (keeping[index] <= 0) return@mapNotNull null
                val real = spec.depots[index]
                val sets = real.sidings ?: (keeping[index] + spec.spareSidings)
                if (along[index] < platforms[0].lower) {
                    // Beyond the north end: both sides of the down track, running north from a ramp short of the platform.
                    val east = (sets + 1) / 2
                    val entry = platforms[0].lower - margin - (northReach.toDouble() + 1) * ramp
                    return@mapNotNull Ladder(real, entry, entry - east.toDouble() * step - spec.sidingRun, east, sets / 2, serving[index])
                }
                // Beside the line, on the down track's side; entered from the way of the stations it serves.
                check(side[index] < 0) { "${real.english} is not on the down track's side" }
                val away = if (along[index] > middles[serving[index][0]]) 1.0 else -1.0
                val extent = sets.toDouble() * step + spec.sidingRun
                val deadEnd = along[index] + away * (real.trackLength?.let { it / 2 } ?: (extent / 2))
                Ladder(real, deadEnd - away * extent, deadEnd, sets, 0, serving[index])
            }
            // The crossover from the up track to a depot south of a station between the ends, or of a fixed size beside the line.
            val crossingInto = ladders
                .filter { ladder -> ladder.deadEnd > ladder.entry && (ladder.serving.all { it in between } || ladder.real.sidings != null) }
                .map { if (it.real.sidings != null) listOf(it.entry - reach, it.entry) else listOf(it.entry - 2 * reach, it.entry - reach) }
            fun depotNodes(ladder: Ladder): List<Double> {
                val far = ladder.deadEnd - ladder.way * (2 * margin + spec.platformLength.toDouble())
                return (0..max(ladder.east, ladder.west)).map { ladder.entry + ladder.way * it.toDouble() * step } + listOf(far, ladder.deadEnd)
            }
            // Decision 281: a depot north of the south end that keeps only its sets has its own track from the end's throat.
            val throat = platforms[last].lower - margin - (southReach.toDouble() + 0.5) * ramp
            fun leads(ladder: Ladder): Boolean =
                spec.depotLeads && ladder.serving == listOf(last) && ladder.deadEnd < ladder.entry && ladder.west == 0 && ladder.entry < throat - ramp

            val forced = arrayListOf(0.0, path.length, junctions.north, upNorth, upSouth, junctions.south)
            for (station in between) forced += loopNodes(platforms[station])
            for (station in outer) forced += outerEnds(station).toList()
            for (station in turnbacks) forced += crossoverNodes(station).flatten()
            // Decision 228: the ends' tracks' nodes, `k` ramps out for the `k`th on a side.
            fun endNodes(zone: Span, northward: Boolean, count: Int): List<Double> {
                val nodes = (1..count).map { zone.lower - margin - it.toDouble() * ramp } + listOf(zone.lower - margin, zone.upper + margin)
                return if (northward) nodes else nodes + (1..count).map { zone.upper + margin + it.toDouble() * ramp }
            }
            forced += endNodes(platforms[0], northward = false, count = northReach)
            forced += endNodes(platforms[last], northward = true, count = southReach)
            for (ladder in ladders) forced += depotNodes(ladder)
            forced += crossingInto.flatten()
            if (ladders.any(::leads)) forced += listOf(throat, throat - ramp)

            // Decision 279: over the ground, the stations' platforms and the depots' sidings level.
            val risen = if (spec.followsRealStructures && surroundings != null) {
                val levels = platforms.map { Span(it.lower - margin, it.upper + margin) } + ladders.map { ladder ->
                    val nodes = depotNodes(ladder)
                    val far = nodes[nodes.size - 2]
                    Span(min(far, ladder.deadEnd), max(far, ladder.deadEnd))
                }
                rise(path, levels, spec.system, surroundings, frame)
            } else {
                null
            }
            ground = risen?.ground ?: emptyList()
            val plan = TrackPlan.along(
                path, forced, platforms, risen?.rise,
                if (risen?.rise == null) TrackProfileStructure.SURFACE else TrackProfileStructure.AUTOMATIC,
                spec.tolerance, spec.longestEdge, spec.heightFit,
            )
            this.plan = plan
            fun index(distance: Double): Int {
                val index = plan.distances.indexOfFirst { abs(it - distance) < 1 }
                check(index >= 0) { "No node of the down track at $distance" }
                return index
            }
            // Beside every node of the down track from the end of one ramp to the start of the other.
            val inner = (index(upNorth)..index(upSouth)).toList()
            val offset = TRACK_OFFSET
            up = TrackPlan.beside(
                plan, listOf(index(junctions.north)) + inner + index(junctions.south), listOf(0.0) + inner.map { offset } + 0.0,
            )
            // Decision 741: at a station whose real platforms are islands each loop stands an island's width out from its main track.
            fun island(station: Int): Double = if (station in spec.islandPlatforms) ISLAND_GAP else 0.0
            fun outerIsland(station: Int): Double = if (station in spec.outerIslandPlatforms) ISLAND_GAP else 0.0
            fun pair(at: List<Int>, out: Double): Pair2<TrackPlan> = Pair2(
                down = TrackPlan.beside(plan, at, listOf(0.0, -out, -out, 0.0)),
                up = TrackPlan.beside(plan, at, listOf(offset, offset + out, offset + out, offset)),
            )
            loops = between.associateWith { station ->
                val out = offset + island(station)
                pair(loopNodes(platforms[station]).map(::index), out)
            }
            outerLoops = outer.associateWith { station ->
                val nodes = loopNodes(platforms[station])
                val (north, south) = outerEnds(station)
                pair(listOf(north, nodes[1], nodes[2], south).map(::index), 2 * offset + island(station) + outerIsland(station))
            }
            // Decision 228: the ends' tracks, the `k`th on a side `k` tracks' widths out (east is the down track's left: negative).
            fun ends(zone: Span, count: RealLineDemoSpec.TrackSides, islands: Int, through: Boolean): List<TrackPlan> =
                listOf(count.east to -1.0, count.west to 1.0).flatMap { (tracks, way) ->
                    (1..tracks).map { k ->
                        // Decision 741: paired round island platforms.
                        val out = way * endTrackOffset(k, east = way < 0, islands = islands)
                        val away = k.toDouble() * ramp
                        val distances = listOf(zone.lower - margin - away, zone.lower - margin, zone.upper + margin) +
                            (if (through) listOf(zone.upper + margin + away) else emptyList())
                        val offsets = listOf(0.0, out, out) + (if (through) listOf(0.0) else emptyList())
                        if (!spec.rampsFollowTrack) return@map TrackPlan.beside(plan, distances.map(::index), offsets)
                        // Decision 240: on a curve a ramp's one edge would cut across the curving down track; through each of its nodes
                        // on the way out, it follows it.
                        val at = ArrayList<Int>()
                        val outs = ArrayList<Double>()
                        for (leg in 0 until distances.size - 1) {
                            for (node in index(distances[leg]) until index(distances[leg + 1])) {
                                val share = (plan.distances[node] - distances[leg]) / (distances[leg + 1] - distances[leg])
                                at += node
                                outs += offsets[leg] + (offsets[leg + 1] - offsets[leg]) * share
                            }
                        }
                        TrackPlan.beside(plan, at + index(distances.last()), outs + offsets.last())
                    }
                }
            endTracks = RealLineDemoSpec.Ends(
                north = ends(platforms[0], sides.north, spec.endIslands.north, through = true),
                south = ends(platforms[last], sides.south, spec.endIslands.south, through = false),
            )
            turnbackReach = turnbacks.associateWith { station ->
                val nodes = crossoverNodes(station).flatten() + outerEnds(station).toList()
                Span(nodes.min(), nodes.max())
            }
            crossovers = turnbacks.associateWith { station ->
                crossoverNodes(station).map { TrackPlan.beside(plan, it.map(::index), listOf(offset, 0.0)) }
            }
            depotCrossovers = crossingInto.map { TrackPlan.beside(plan, it.map(::index), listOf(offset, 0.0)) }
            // A depot's siding `k` (from 1) on a side: from the one before it `k - 1` steps in from the entry, out to its place a step on,
            // and beside the down track's every node from there to the dead end; its nodes in order along the path.
            depots = ladders.map { ladder ->
                val way = ladder.way
                val leading = leads(ladder)
                fun siding(k: Int, side: Double): TrackPlan {
                    val branch = index(ladder.entry + way * (k - 1).toDouble() * step)
                    val out = index(ladder.entry + way * k.toDouble() * step)
                    val end = index(ladder.deadEnd)
                    val beside = if (way > 0) (out..end).toList() else (end..out).reversed().toList()
                    val at = listOf(branch) + beside
                    val offsets = listOf(side * (if (leading && k == 1) 1 else k - 1).toDouble() * offset) + beside.map { side * k.toDouble() * offset }
                    return if (way > 0) TrackPlan.beside(plan, at, offsets) else TrackPlan.beside(plan, at.reversed(), offsets.reversed())
                }
                // The lead: beside the down track's every node from the entry to a ramp short of the throat, then in to it.
                val lead = if (leading) (index(ladder.entry)..index(throat - ramp)).toList() + index(throat) else emptyList()
                Depot(
                    real = ladder.real, entry = ladder.entry, deadEnd = ladder.deadEnd,
                    lead = if (leading) TrackPlan.beside(plan, lead, lead.dropLast(1).map { -offset } + 0.0) else null,
                    east = (1..ladder.east).map { siding(it, -1.0) },
                    west = (1..ladder.west).map { siding(it, 1.0) },
                    serving = ladder.serving, platformLength = spec.platformLength,
                )
            }
        }

        /** The sets the timetable needs, every line's (`sets`). */
        val sets: Int get() = timetable.lines.sumOf { it.sets }

        /** The cars of every set the timetable needs (`setCars`). */
        val setCars: List<Int> get() = timetable.lines.zip(spec.kinds).flatMap { (line, kind) -> List(line.sets) { kind.cars } }

        /** Every piece of track beside the down track (`pieces`). */
        val pieces: List<TrackPlan>
            get() = buildList {
                add(up)
                for (pair in loops.values + outerLoops.values) {
                    add(pair.down)
                    add(pair.up)
                }
                for (crossing in crossovers.values) addAll(crossing)
                addAll(depotCrossovers)
                addAll(endTracks.north)
                addAll(endTracks.south)
                for (depot in depots) {
                    addAll(depot.east)
                    addAll(depot.west)
                }
                for (depot in depots) depot.lead?.let { add(it) }
            }

        /**
         * What building it costs a new game (`cost(eventSeed:)`, decision 279):
         * flat, at [NEW_GAME_COSTS]; over its ground, priced edge by edge in
         * the world [over] gives, a new game with that ground read.
         */
        fun cost(over: () -> GameWorldEngine.GameWorld): Money {
            if (ground.isEmpty()) return cost(NEW_GAME_COSTS)
            val world = over()
            val priced = GameWorldEngine.toTrackSectionsWorld(world)
            var track = 0L
            for (piece in listOf(plan) + pieces) {
                for ((index, curve) in piece.curves.withIndex()) {
                    val price = TrackSectionsEngine.trackEdgePrice(
                        priced, piece.coordinate(index), piece.coordinate(index + 1), curve, structure = piece.structure,
                    )
                    track = Math.addExact(
                        track,
                        when (price) {
                            is GameErrorOutcome.Done -> price.value.amount
                            is GameErrorOutcome.Refused -> error("The demo's track cannot be priced: ${price.error}")
                        },
                    )
                }
            }
            return Money(Math.addExact(track, bought(world.economy.costs)))
        }

        /** What building it costs at [costs], every track on the ground (`cost(at:)`). */
        fun cost(costs: WorldRuleConstructionCosts): Money {
            val priced = GameEconConstructionCosts.TRACK_PRICING_LENGTH
            val lengths = (plan.lengths + pieces.flatMap { it.lengths })
                .sumOf { max(1L, (it + priced - 1) / priced) * TrackProfileStructure.SURFACE.costFactor }
            return Money(Math.addExact(Math.multiplyExact(lengths, costs.track.amount), bought(costs)))
        }

        private fun bought(costs: WorldRuleConstructionCosts): Long =
            (stops.size + depots.size).toLong() * costs.station.amount + setCars.sumOf { costs.train.amount + (it - 1).toLong() * costs.car.amount }

        /**
         * Builds it (`build(in:language:)`): the down track, the up track from
         * turnout to turnout, the loops, the crossovers, the depots' sidings,
         * the stations and their platforms, the depots, and the lines.
         */
        fun build(
            world: GameWorldEngine.GameWorld,
            language: AdvisorLanguage,
            stationName: (RealLineDemoRailways.Station, AdvisorLanguage) -> String,
            ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
        ): GameErrorOutcome<Built> = refusing {
            fun TrackPlan.lay(start: TrackNodeID? = null, end: TrackNodeID? = null, gauge: TrackGauge? = null): Track =
                build(world, start, end, gauge = gauge, ops = ops).orRefuse()
            fun node(track: Track, distance: Double): TrackNodeID = checkNotNull(track.node(distance)) { "No node at $distance" }
            fun first(plan: TrackPlan): Double = plan.distances.first()
            fun last(plan: TrackPlan): Double = plan.distances.last()
            fun between(track: Track, piece: TrackPlan): Track = piece.lay(node(track, first(piece)), node(track, last(piece)))

            val down = plan.lay(gauge = spec.gauge?.let { TrackGauge.fromRollingStock(it) })
            val upTrack = up.lay(node(down, junctions.north), node(down, junctions.south))
            val builtLoops = loops.toSortedMap().mapValues { (_, loop) -> Pair2(between(down, loop.down), between(upTrack, loop.up)) }
            val builtOuter = outerLoops.toSortedMap().mapValues { (_, loop) -> Pair2(between(down, loop.down), between(upTrack, loop.up)) }
            val crossoverEdges = ArrayList<TrackEdgeID>()
            fun cross(crossover: TrackPlan) {
                crossoverEdges += crossover.lay(node(upTrack, first(crossover)), node(down, last(crossover))).edges
            }
            for (station in crossovers.toSortedMap().values) station.forEach(::cross)
            // Decision 228: each end's tracks from the down track, through the north's to it again, the south's to their ends.
            val northTracks = endTracks.north.map { between(down, it) }
            val southTracks = endTracks.south.map { it.lay(node(down, first(it))) }
            depotCrossovers.forEach(::cross)
            // Decision 281: each depot's lead, from the down track in the south end's throat.
            val leads = depots.map { depot -> depot.lead?.let { it.lay(end = node(down, last(it))) } }

            // Each siding from the one before it, at its branching node.
            fun sidings(side: List<TrackPlan>, southward: Boolean, lead: Track?): List<Track> {
                val tracks = ArrayList<Track>()
                for (plan in side) {
                    val from = tracks.lastOrNull() ?: lead ?: down
                    tracks += if (southward) plan.lay(start = node(from, first(plan))) else plan.lay(end = node(from, last(plan)))
                }
                return tracks
            }
            val sidings = depots.zip(leads).map { (depot, lead) -> sidings(depot.east, depot.southward, lead) to sidings(depot.west, depot.southward, null) }

            fun platform(station: StationID, track: Track, zone: Span, shift: Long = 0L): TrackPlatform {
                val (edge, offset) = track.edge(zone.lower, world)
                val start = offset + shift
                val end = start + spec.platformLength
                GameWorldOperationsEngine.addTrackPlatform(world, station, edge, start, end, ops).orRefuse()
                return TrackPlatform(station.rawValue, edge, start, end)
            }
            val ids = ArrayList<StationID>()
            val platformsOf = HashMap<Int, Built.Platforms>()
            val ends = HashMap<Int, List<TrackPlatform>>()
            for ((index, stop) in stops.withIndex()) {
                val zone = platforms[index]
                val middle = plan.path.point((zone.lower + zone.upper) / 2)
                val id = GameWorldOperationsEngine.buildStation(world, stationName(stop.station, language), middle.plan, ops).orRefuse().id
                val loop = builtLoops[index]
                if (loop != null) {
                    val stagger = PLATFORM_STAGGER
                    val outer = builtOuter[index]?.let {
                        val downOuter = platform(id, it.down, zone, stagger)
                        Pair2(downOuter, platform(id, it.up, zone, 2 * stagger))
                    }
                    // Staggered north to south: down, down loop, up loop, up (decision 197).
                    val onDown = platform(id, down, zone)
                    val onUp = platform(id, upTrack, zone, 3 * stagger)
                    val onDownLoop = platform(id, loop.down, zone, stagger)
                    platformsOf[index] = Built.Platforms(onDown, onUp, onDownLoop, platform(id, loop.up, zone, 2 * stagger), outer)
                } else {
                    // An end: a platform on the down track and one on each of its tracks beside it (decision 228).
                    ends[index] = (listOf(down) + (if (index == 0) northTracks else southTracks)).map { platform(id, it, zone) }
                }
                ids += id
            }
            // Decision 221: each depot, a station by its sidings with a platform on each, the nearest the down track first, each side by turns.
            val builtDepots = ArrayList<Built.Depot>()
            for ((depot, tracks) in depots.zip(sidings)) {
                val (east, west) = tracks
                val order = (0 until max(east.size, west.size)).flatMap { listOfNotNull(east.getOrNull(it), west.getOrNull(it)) }
                val middle = plan.path.point((depot.entry + depot.deadEnd) / 2)
                val id = GameWorldOperationsEngine.buildStation(world, depot.real.title(language), middle.plan, ops).orRefuse().id
                val berths = order.map { platform(id, it, depot.platform) }
                GameWorldOperationsEngine.setStationDepot(world, id, true, ops).orRefuse()
                builtDepots += Built.Depot(id, berths, depot.southward, depot.serving, depot.real.lineIndices(spec.kinds))
            }
            // Decision 325: the real fare between each two stations.
            spec.fares?.let { fares ->
                setHighSpeedFares(
                    world,
                    ids.indices.flatMap { i ->
                        (i + 1 until ids.size).map { j -> HighSpeedFare.between(ids[i].rawValue, ids[j].rawValue, Money(fares[i][j])) }
                    },
                ).orRefuse()
            }
            val turnouts = RealLineDemoSpec.Ends(
                north = plan.distances.indexOfFirst { abs(it - junctions.north) < 1 }, south = plan.distances.indexOfFirst { abs(it - junctions.south) < 1 },
            )
            run(
                world, language, spec, timetable, ids, platformsOf, ends, Through(down, upTrack, builtLoops, turnouts), builtDepots, ops,
            ).orRefuse()
            Built(
                down = down, up = upTrack, loops = builtLoops.values.toList(), outerLoops = builtOuter.values.toList(),
                crossovers = crossoverEdges, depots = builtDepots,
                sidings = sidings.flatMap { it.first + it.second } + leads.filterNotNull(), ends = northTracks + southTracks,
            )
        }
    }

    /** `GameWorld.setHighSpeedFares(_:)` on the whole world (decision 325). */
    private fun setHighSpeedFares(world: GameWorldEngine.GameWorld, fares: List<HighSpeedFare>): GameErrorOutcome<Unit> {
        for (fare in fares) {
            for (id in listOf(fare.from, fare.to)) {
                if (GameWorldEngine.station(world, StationID(id)) == null) return GameErrorOutcome.Refused(GameError.UnknownStation(id))
            }
        }
        val table = fares.sortedBy { it.key }
        if (!HighSpeedFare.isTable(table)) return GameErrorOutcome.Refused(GameError.InvalidFareRules)
        world.accounts = world.accounts.copy(highSpeedFares = table)
        return GameErrorOutcome.Done(Unit)
    }

    /**
     * The two through tracks and the loops beside them, for an express's way
     * along them (`Through`, decision 228); [turnouts], the down track's nodes
     * where the up track leaves and joins it, by their place along it.
     */
    class Through(
        val down: Track,
        val up: Track,
        /** The loops of the stations between the ends, by station. */
        val loops: Map<Int, Pair2<Track>>,
        val turnouts: RealLineDemoSpec.Ends<Int>,
    ) {
        /** The edges of [track] from [a] to [b] along the path, north to south (`piece(_:from:to:)`). */
        private fun piece(track: Track, a: Double, b: Double): List<TrackEdgeID> {
            val d = track.plan.distances
            val i = track.edges.indices.firstOrNull { d[it] >= a - 1 } ?: return emptyList()
            val j = track.edges.indices.lastOrNull { d[it + 1] <= b + 1 } ?: return emptyList()
            return if (i <= j) track.edges.subList(i, j + 1) else emptyList()
        }

        /** Southbound from [start] to [end], each a platform on the down track or on a down loop (`southbound(from:to:)`). */
        fun southbound(start: TrackPlatform, end: TrackPlatform): List<TrackTraversal> {
            val edges = ArrayList<TrackEdgeID>()
            val from: Double
            val leaving = loops.values.firstOrNull { start.edge in it.down.edges }?.down
            if (leaving != null) {
                edges += leaving.edges.drop(leaving.edges.indexOf(start.edge))
                from = leaving.plan.distances.last()
            } else {
                val i = down.edges.indexOf(start.edge)
                if (i < 0) return emptyList()
                from = down.plan.distances[i]
            }
            val reaching = loops.values.firstOrNull { end.edge in it.down.edges }?.down
            if (reaching != null) {
                edges += piece(down, from, reaching.plan.distances[0])
                edges += reaching.edges.take(reaching.edges.indexOf(end.edge) + 1)
            } else {
                val j = down.edges.indexOf(end.edge)
                if (j < 0) return emptyList()
                edges += piece(down, from, down.plan.distances[j + 1])
            }
            return edges.map { TrackTraversal(it, TrackEdgeDirection.FORWARD) }
        }

        /**
         * Northbound from [start] to [end] (`northbound(from:to:)`): up to the
         * south turnout or off the up loop it starts on, along the up track,
         * and onto the up loop it ends on or the down track again from the
         * north turnout.
         */
        fun northbound(start: TrackPlatform, end: TrackPlatform): List<TrackTraversal> {
            val edges = ArrayList<TrackEdgeID>()
            val from: Double
            val leaving = loops.values.firstOrNull { start.edge in it.up.edges }?.up
            val onDown = down.edges.indexOf(start.edge)
            if (leaving != null) {
                edges += leaving.edges.take(leaving.edges.indexOf(start.edge) + 1).reversed()
                from = leaving.plan.distances[0]
            } else if (onDown >= 0) {
                edges += down.edges.subList(turnouts.south, onDown + 1).reversed()
                from = up.plan.distances.last()
            } else {
                val i = up.edges.indexOf(start.edge)
                if (i < 0) return emptyList()
                from = up.plan.distances[i + 1]
            }
            val reaching = loops.values.firstOrNull { end.edge in it.up.edges }?.up
            val toDown = down.edges.indexOf(end.edge)
            if (reaching != null) {
                edges += piece(up, reaching.plan.distances.last(), from).reversed()
                edges += reaching.edges.drop(reaching.edges.indexOf(end.edge)).reversed()
            } else if (toDown >= 0) {
                edges += piece(up, up.plan.distances[0], from).reversed()
                edges += down.edges.subList(toDown, turnouts.north).reversed()
            } else {
                val j = up.edges.indexOf(end.edge)
                if (j < 0) return emptyList()
                edges += piece(up, up.plan.distances[j], from).reversed()
            }
            return edges.map { TrackTraversal(it, TrackEdgeDirection.BACKWARD) }
        }
    }

    /** The tracks as built (`Built`). */
    class Built(
        val down: Track,
        val up: Track,
        val loops: List<Pair2<Track>>,
        val outerLoops: List<Pair2<Track>>,
        /** The turnback stations' crossovers and those into the depots. */
        val crossovers: List<TrackEdgeID>,
        val depots: List<Depot>,
        /** Every depot's sidings, then the leads. */
        val sidings: List<Track>,
        /** The ends' tracks beside the down track, the north's then the south's. */
        val ends: List<Track>,
    ) {
        /** A station's platforms: on the two through tracks, on its two loops and on its second loops if it has them. */
        class Platforms(
            val down: TrackPlatform,
            val up: TrackPlatform,
            val downLoop: TrackPlatform,
            val upLoop: TrackPlatform,
            val outer: Pair2<TrackPlatform>?,
        )

        /** A depot as built (decision 221). */
        class Depot(
            val station: StationID,
            val berths: List<TrackPlatform>,
            val southward: Boolean,
            val serving: List<Int>,
            /** The lines whose sets it keeps, by index; `null`, every line's. */
            val lines: List<Int>?,
        )
    }

    /**
     * Where a station's platforms lie along [path], staggered: centred on the
     * point of the path nearest the station, moved in from either end of the
     * path (`platformZone(on:at:length:)`).
     */
    fun platformZone(path: WorldPath, point: WorldVector, length: Long): Span {
        val half = (length + 3 * PLATFORM_STAGGER).toDouble() / 2
        val room = half + RealLineDemoSpec.PLATFORM_MARGIN
        val middle = min(max(path.project(point), room), path.length - room)
        return Span(middle - half, middle + half)
    }

    // endregion

    // region The lines

    private class Placing(val train: TrainID, val leaving: Long, val kind: Int)

    /**
     * The lines with their runs, the sets of each standing where its first
     * runs leave, and the rules that make them high-speed lines
     * (`run(in:language:spec:timetable:stations:platforms:ends:through:depots:)`).
     */
    fun run(
        world: GameWorldEngine.GameWorld,
        language: AdvisorLanguage,
        spec: RealLineDemoSpec,
        timetable: HighSpeedTimetable,
        stations: List<StationID>,
        platforms: Map<Int, Built.Platforms>,
        ends: Map<Int, List<TrackPlatform>>,
        through: Through,
        depots: List<Built.Depot>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> = refusing {
        // Traffic control is off (decision 197).
        GameWorldOperationsEngine.setTrafficControl(world, false, ops).orRefuse()
        val placing = HashMap<Int, MutableList<Placing>>()
        var number = 0
        for ((kind, timetableLine) in timetable.lines.withIndex()) {
            val stops = timetableLine.stops
            val kindSpec = spec.kinds[kind]
            val performance = TrainPerformance.fromRollingStockPerformance(kindSpec.performance)
            val line = GameWorldOperationsEngine.createLine(world, kindSpec.title(language), stops.map { stations[it] }).orRefuse().id
            GameWorldOperationsEngine.setLinePerformance(world, line, performance, ops).orRefuse()
            GameWorldOperationsEngine.setLineRuns(world, line, timetableLine.runs, ops).orRefuse()
            val calling = kind == 0
            // Decision 228: the sets call on the loops, but the expresses at the stations whose islands serve every track on the through ones.
            fun platform(stop: Int, onDown: Boolean): TrackPlatform? = platforms[stop]?.let {
                val passing = !calling && stop in spec.islandStations
                if (onDown) (if (passing) it.down else it.downLoop) else (if (passing) it.up else it.upLoop)
            }
            val preferences = ArrayList<LineRoutePreferenceEngine.LineRoutePreference>()
            for (from in 0 until stops.size - 1) {
                val to = from + 1
                val a = stops[from]
                val b = stops[to]
                if (calling) {
                    platform(b, onDown = true)?.let { preferences += LineRoutePreferenceEngine.LineRoutePreference(from, to, platform = it) }
                    platform(a, onDown = false)?.let { preferences += LineRoutePreferenceEngine.LineRoutePreference(to, from, platform = it) }
                    continue
                }
                // An express's leg passes stations whose loops may be the shorter way: it names its whole way along the through track.
                val south = platform(b, onDown = true) ?: ends[b]?.firstOrNull() ?: continue
                val north = platform(a, onDown = false) ?: ends[a]?.firstOrNull() ?: continue
                val start = platform(a, onDown = true) ?: ends[a]?.firstOrNull() ?: continue
                val end = platform(b, onDown = false) ?: ends[b]?.firstOrNull() ?: continue
                preferences += LineRoutePreferenceEngine.LineRoutePreference(from, to, through.southbound(start, south), south)
                preferences += LineRoutePreferenceEngine.LineRoutePreference(to, from, through.northbound(end, north), north)
            }
            GameWorldOperationsEngine.setLineRoutePreferences(world, line, preferences, ops = ops).orRefuse()
            // Decisions 221, 618: every line keeps its sets in the depots that keep its.
            GameWorldOperationsEngine.setLineDepots(world, line, depots.filter { it.lines?.contains(kind) != false }.map { it.station }).orRefuse()
            for (set in timetableLine.overnight) {
                number += 1
                val train = GameWorldOperationsEngine.purchaseTrain(world, kindSpec.set.title(number, language)).orRefuse().id
                GameWorldOperationsEngine.setTrainType(world, train, kindSpec.type?.let { TrainType.fromRollingStockType(it) }, ops).orRefuse()
                GameWorldOperationsEngine.setTrainCars(world, train, kindSpec.cars, ops).orRefuse()
                GameWorldOperationsEngine.setTrainPerformance(world, train, performance).orRefuse()
                GameWorldOperationsEngine.assignTrain(world, train, line, ops = ops).orRefuse()
                placing.getOrPut(set.station) { ArrayList() } += Placing(train, set.leaving, kind)
            }
        }
        // At midnight each set stands in the depot of the station its first run leaves, the earliest to leave nearest the down track.
        val placed = HashSet<TrainID>()
        for (depot in depots) {
            val sets = depot.serving.flatMap { placing[it].orEmpty() }
                .filter { it.train !in placed && depot.lines?.contains(it.kind) != false }
                .sortedWith(compareBy({ it.leaving }, { it.train }))
            for ((set, berth) in sets.zip(depot.berths)) {
                place(world, set.train, berth, southbound = !depot.southward, ops = ops).orRefuse()
                placed += set.train
            }
        }
    }

    /** Puts [train] at [platform], facing the way it leaves (`place(_:at:southbound:in:)`). */
    fun place(
        world: GameWorldEngine.GameWorld,
        train: TrainID,
        platform: TrackPlatform,
        southbound: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> = refusing {
        val length = world.network.lengthOfEdge(platform.edge) ?: return@refusing
        val offset = if (southbound) platform.end else length - platform.start
        val direction = if (southbound) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
        GameWorldOperationsEngine.placeTrain(world, train, TrainCorePosition(TrackTraversal(platform.edge, direction), offset), ops).orRefuse()
        GameWorldOperationsEngine.setTrainContinuation(world, train, emptyList(), offset, ops).orRefuse()
        GameWorldOperationsEngine.useTrainPerformanceForMovement(world, train).orRefuse()
    }

    // endregion

    // region The game

    /** What building the demo's game asks of the rest of the game, which Android does not run in Kotlin. */
    interface DemoHost {
        /**
         * A new whole-Taiwan game with [cost] on top of its money, its land read
         * in as it is needed (`GameWorld.newGame(…land: [])`, `setLandOnDemand()`).
         */
        fun newGame(cost: Money, eventSeed: UInt): GameWorldEngine.GameWorld

        /** `GameWorld.advance(ticks:)`. */
        fun advance(world: GameWorldEngine.GameWorld, ticks: Int): GameErrorOutcome<Unit>

        /** `GameSession.readLand(roundStationsOf:population:places:water:coverage:)`. */
        fun readLand(world: GameWorldEngine.GameWorld)

        /** The real ground (decision 279); `null` builds the demo flat. */
        val surroundings: Surroundings? get() = null

        val ops: GameWorldEngine.ExternalOps get() = GameWorldEngine.DefaultOps.INSTANCE
    }

    /**
     * The world a spec's demo is built in (`newWorld(paying:eventSeed:ground:)`): a
     * new whole-Taiwan game with [cost] on top of its money and [ground] read,
     * and the rules made after the demo was measured turned off.
     */
    fun newWorld(cost: Money, eventSeed: UInt, host: DemoHost, ground: List<GroundBlock> = emptyList()): GameWorldEngine.GameWorld {
        val world = host.newGame(cost, eventSeed)
        if (ground.isNotEmpty()) {
            val hasTrack = world.network.nodes.isNotEmpty()
            world.ground = landed(GroundEngine.mapGround(world.ground, hasTrack))
            world.ground = landed(GroundEngine.setGround(world.ground, world.bounds, hasTrack, ground))
        }
        world.doorCrowding = false
        world.rollingStockEconomics = false
        world.flexDispatch = false
        world.keepLeft = false
        if (world.realisticOperation) {
            world.realisticOperation = false
            world.clearRouteCaches()
        }
        world.blockSections = false
        if (world.curveSpeedLimits) {
            world.curveSpeedLimits = false
            world.clearRouteCaches()
        }
        world.realCarLengths = false
        if (world.tidalDemand) {
            world.tidalDemand = false
            world.clearPassengerPlan()
            host.ops.refreshLandDemand(world)
        }
        if (!world.realTransfers) {
            world.realTransfers = true
            world.clearPassengerPlan()
            host.ops.refreshLandDemand(world)
        }
        world.cityRequests = null
        return world
    }

    /**
     * Decision 2354: what [source] sells, bought with no monthly fee to pay (`RealLineLaying.waivesMonthlyFee`).
     * Decision 2548: and, as iOS's `bought(…realDepots:)`, with the line's own yards: with traffic control off, as
     * the demo has it, a train whose nearest depot is full goes to no other, and the last one in at night waits
     * outside Zuoying till morning.
     */
    class FreeOfMonthlyFee(
        environment: RealLineAcquisitionBuild.Environment, override val laysRealDepots: Boolean = false,
    ) : RealLineAcquisitionBuild.Environment by environment {
        override val waivesMonthlyFee get() = true
    }

    /**
     * The new whole-Taiwan game the High Speed Rail is bought in
     * (`newBuyersWorld(paying:eventSeed:grounded:)`): [cost] on top of a new
     * game's money, a new game's realistic rules, which [DemoHost.newGame]
     * begins with, and nothing the city asks for (decision 183).
     */
    private fun newBuyersWorld(cost: Money, eventSeed: UInt, host: DemoHost): GameWorldEngine.GameWorld {
        val world = host.newGame(cost, eventSeed)
        world.cityRequests = null
        if (host.surroundings != null) world.ground = landed(GroundEngine.mapGround(world.ground, world.network.nodes.isNotEmpty()))
        return world
    }

    /**
     * The High Speed Rail's demo at midnight, before its first set leaves
     * (`bought(in:railways:…eventSeed:)`, decision 2354): the line [source]
     * sells, laid and bought as the player buys it, for nothing: its price is
     * on top of a new game's money and it pays no monthly fee ([source]'s
     * environment is a [FreeOfMonthlyFee]); its trips pay the real fares
     * (decision 325) and traffic control is off (decision 197).
     */
    fun bought(host: DemoHost, source: RealLineSource, eventSeed: UInt = 1u): Outcome<GameWorldEngine.GameWorld> {
        require(source.environment.waivesMonthlyFee) { "The demo pays no monthly fee." }
        val empty = newBuyersWorld(Money(0L), eventSeed, host)
        val line = source.sale(empty).lines.firstOrNull { it.isTaiwanHighSpeedRail && it.stops == STATION_NAMES }
            ?: return Outcome.Failed(Failure.NO_HIGH_SPEED_RAIL)
        val offer = source.offer(empty, line)
        if (offer.problem == RealLineAcquisitionPlanning.Problem.MISSING_DATA) return Outcome.Failed(Failure.NO_TIMETABLE)
        val plan = offer.acquisition ?: return Outcome.Failed(Failure.NO_HIGH_SPEED_RAIL)
        val price = offer.price ?: return Outcome.Failed(Failure.NO_HIGH_SPEED_RAIL)
        val paid = newBuyersWorld(price.total, eventSeed, host)
        val built = refusing {
            val world = (offer.trial?.built(plan, paid) ?: RealLineAcquisitionBuild.build(plan, paid, source.environment).orRefuse()).world
            // The line runs from its last station to its first.
            val owned = world.acquisitions.firstOrNull { it.realLine == line.id }?.line
            val ids = world.lines.firstOrNull { it.id.rawValue == owned }?.stops.orEmpty().reversed()
            if (ids.size != STATION_NAMES.size) throw RefusedException(GameError.InvalidFareRules)
            setHighSpeedFares(
                world,
                ids.indices.flatMap { i ->
                    (i + 1 until ids.size).map { j ->
                        HighSpeedFare.between(ids[i].rawValue, ids[j].rawValue, Money(RealLineDemos.highSpeedFaresInDollars[i][j] * 100))
                    }
                },
            ).orRefuse()
            GameWorldOperationsEngine.setTrafficControl(world, false).orRefuse()
            world
        }
        check(built is GameErrorOutcome.Done) { "The high-speed demo no longer builds: $built" }
        return Outcome.Done(built.value)
    }

    /**
     * The High Speed Rail's demo (`make(in:railways:…eventSeed:)`, decision
     * 2354): [bought], run through the night and opened at 07:00.
     */
    fun make(host: DemoHost, source: RealLineSource, eventSeed: UInt = 1u): Outcome<GameWorldEngine.GameWorld> {
        val world = when (val made = bought(host, source, eventSeed)) {
            is Outcome.Done -> made.value
            is Outcome.Failed -> return made
        }
        val run = refusing {
            // Until the first sets leave nothing runs and no one is waiting, so the night passes before the land's people are read in.
            world.clock = world.clock.setSpeed(GameSpeed.FAST)
            host.advance(world, (LAND_AT / 10).toInt()).orRefuse()
            host.readLand(world)
            host.advance(world, ((OPENS_AT - LAND_AT) / 10).toInt()).orRefuse()
            world.clock = world.clock.setSpeed(GameSpeed.NORMAL)
        }
        check(run is GameErrorOutcome.Done) { "The high-speed demo no longer runs: $run" }
        return Outcome.Done(world)
    }

    /**
     * The demo of [spec]'s line (`make(_:in:railways:…eventSeed:)`): a new
     * whole-Taiwan game with the railway built, run through the night and
     * opened at the spec's minute of the first day.
     */
    fun make(
        railways: DemoRailways,
        language: AdvisorLanguage,
        host: DemoHost,
        spec: RealLineDemoSpec,
        eventSeed: UInt = 1u,
    ): Outcome<GameWorldEngine.GameWorld> {
        val layout = when (val made = layout(railways, spec, host.surroundings)) {
            is Outcome.Done -> made.value
            is Outcome.Failed -> return made
        }
        val cost = layout.cost(over = { newWorld(Money(0L), eventSeed, host, layout.ground) })
        val world = newWorld(cost, eventSeed, host, layout.ground)
        // Decision 240: the TRA demo's trains keep left (decision 202).
        world.keepLeft = spec.keepLeft
        val built = refusing {
            layout.build(world, language, railways.stationName, host.ops).orRefuse()
            // Until the first sets leave nothing runs and no one is waiting, so the night passes before the land's people are read in.
            world.clock = world.clock.setSpeed(GameSpeed.FAST)
            host.advance(world, (spec.landAt / 10).toInt()).orRefuse()
            host.readLand(world)
            host.advance(world, ((spec.opensAt - spec.landAt) / 10).toInt()).orRefuse()
            world.clock = world.clock.setSpeed(GameSpeed.NORMAL)
        }
        check(built is GameErrorOutcome.Done) { "The demo of ${spec.schedule} no longer builds: $built" }
        return Outcome.Done(world)
    }

    // endregion
}
