package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.sqrtf
import io.github.a91453.railwaygame.Map3DFollowEngine.whole
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion

/*
 * Decision 2213 (Android 1:1 port of `Sources/GamePresentation/Map3DStreaming.swift`,
 * 1,137 lines, Swift 6.4.4): the 3D map's scene as a window of chunks that
 * slides with the camera (decision 358): which chunks to build next, in which
 * block and how fully, which to let go, and what a short memory changes.
 *
 * It says what to build; building it is the caller's. Nothing in the app reads
 * this yet. Every type lives inside the object. Change iOS first: the tests
 * lock the Swift source.
 */
internal object Map3DStreamingEngine {
    // region The numbers

    /** `Map3DScene.chunkSize` and `detailRadius`, in metres. */
    const val CHUNK_SIZE: Float = 512f
    const val DETAIL_RADIUS: Float = 2_000f

    /** How far round the camera's target chunks are kept whatever its motion, in metres. */
    const val AROUND: Float = 3_000f

    /** How far ahead of the target's motion chunks are built (`Map3DScene.reach`), and how wide the strip is each side. */
    const val AHEAD: Float = 6_000f
    const val AHEAD_WIDTH: Float = 1_500f

    /** How much further than they are kept chunks are let go, in metres. */
    const val SLACK: Float = 1_024f

    /** Slower than this, in metres a second, the target counts as still. */
    const val STILL: Float = 2f

    /** The most chunks a build takes at once: a block of five by five. */
    const val BLOCK_SIDE: Int = 5

    /** How much further each way than the chunks it keeps a block is built, in metres. */
    const val APRON: Double = 256.0

    /** Decision 578: how far round a stop ahead chunks are built before the train gets there, and must stand to go there. */
    const val STATION_RADIUS: Float = 1_024f
    const val STATION_READY: Float = 512f

    /** Decision 714: how far above and below the target the ground of a chunk not built yet is taken to lie. */
    const val RELIEF: Float = 600f

    /** Decision 861: how far down the way ahead the city is built in full, in metres. */
    const val IN_FULL_AHEAD: Float = AHEAD + SLACK

    /** Faster than this, in metres a second, nothing is built or let go. */
    const val FASTEST: Float = 1_000f

    /** How often the window plans while nothing has just been built, in seconds. */
    const val INTERVAL: Double = 0.25

    /**
     * The most blocks built at once, a second only within [HURRY]; and the
     * most in an emergency. They are equal in Swift, so the third block its
     * comments speak of is never started. Kept as it is.
     */
    const val BUILDERS: Int = 2
    const val EMERGENCY_BUILDERS: Int = 2
    const val HURRY: Float = 4_500f
    const val EMERGENCY_DISTANCE: Float = 2_500f
    const val URGENT_BLOCK_SIDE: Int = 3
    const val EMERGENCY_COARSE_DISTANCE: Float = 2_000f
    const val URGENT_SPEED: Float = 150f

    /** When memory runs short while moving, chunks more than this far behind are let go first, in metres. */
    const val REAR_KEEP_ON_MEMORY_SHED: Float = 1_024f

    private const val METRE: Double = 64.0

    // endregion

    // region Values

    /** Scene x and z (Swift's `SIMD2<Float>`). */
    data class Vec2(val x: Float, val y: Float) {
        operator fun plus(b: Vec2): Vec2 = Vec2(x + b.x, y + b.y)

        operator fun plus(s: Float): Vec2 = Vec2(x + s, y + s)

        operator fun minus(b: Vec2): Vec2 = Vec2(x - b.x, y - b.y)

        operator fun times(b: Vec2): Vec2 = Vec2(x * b.x, y * b.y)

        operator fun times(s: Float): Vec2 = Vec2(x * s, y * s)

        operator fun div(s: Float): Vec2 = Vec2(x / s, y / s)

        val sum: Float get() = x + y
        val length: Float get() = sqrtf(x * x + y * y)

        fun clamped(low: Vec2, high: Vec2): Vec2 = Vec2(least(most(x, low.x), high.x), least(most(y, low.y), high.y))

        companion object {
            val ZERO = Vec2(0f, 0f)
        }
    }

    /** A chunk's place, by column and row of [CHUNK_SIZE] from the scene's origin; ordered by row, then column. */
    data class Key(val column: Int, val row: Int) : Comparable<Key> {
        override fun compareTo(other: Key): Int = if (row != other.row) row.compareTo(other.row) else column.compareTo(other.column)

        /** The north-west corner of its square, scene x and z. */
        internal val low: Vec2 get() = Vec2(column.toFloat() * CHUNK_SIZE, row.toFloat() * CHUNK_SIZE)

        internal val centre: Vec2 get() = Vec2((column.toFloat() + 0.5f) * CHUNK_SIZE, (row.toFloat() + 0.5f) * CHUNK_SIZE)
    }

    /** What to do next: the chunks to build, the most wanted first, and those to let go. */
    data class Plan(val build: List<Key>, val drop: List<Key>)

    /** What a step says: the chunks to let go now, and the block to start building. */
    data class Step(val drop: List<Key>, val build: List<Key>)

    data class BlockShape(val columns: Int, val rows: Int)

    /** Where the camera's target may be, in the scene's metres. */
    data class Ground(val minX: Float, val maxX: Float, val minZ: Float, val maxZ: Float)

    /** A chunk and how soon it is wanted, or how far it is, in metres. */
    internal data class Ranked(val key: Key, val by: Float)

    private val soonestFirst = Comparator<Ranked> { a, b ->
        if (a.by < b.by) -1 else if (a.by > b.by) 1 else a.key.compareTo(b.key)
    }

    private fun List<Ranked>.inOrder(): List<Key> = sortedWith(soonestFirst).map { it.key }

    private fun flat(point: Point): Vec2 = Vec2(point.x, point.z)

    /** Swift's `Int(_:)` of a rounded number: an index past 32 bits throws. */
    private fun index(value: Double): Int = Math.toIntExact(whole(value))

    // endregion

    // region The grid (`Map3DStreaming`)

    /** Whether the 3D map of a world builds ahead as its camera moves: only a real-world map's. */
    fun streams(world: GameWorldEngine.GameWorld): Boolean = world.geoAnchor != null

    /** The chunks of a map: its scene's origin and its extent from above, world units. */
    data class Grid(val originX: Double, val originY: Double, val map: WorldRegion) {
        /** The chunk scene point [point] is in. */
        fun key(point: Point): Key = Key(
            index(StrictMath.floor((point.x / CHUNK_SIZE).toDouble())),
            index(StrictMath.floor((point.z / CHUNK_SIZE).toDouble())),
        )

        /** [key]'s square, world units. */
        fun region(key: Key): WorldRegion {
            val side = CHUNK_SIZE.toDouble() * METRE
            val minX = originX + key.column.toDouble() * side
            val minY = originY + key.row.toDouble() * side
            return WorldRegion(minX, minY, minX + side, minY + side)
        }

        /** The smallest region holding [keys]' squares; `null` for none. */
        fun region(keys: Iterable<Key>): WorldRegion? {
            var box: WorldRegion? = null
            for (key in keys) {
                val square = region(key)
                val was = box
                box = if (was == null) {
                    square
                } else {
                    WorldRegion(
                        least(was.minX, square.minX),
                        least(was.minY, square.minY),
                        most(was.maxX, square.maxX),
                        most(was.maxY, square.maxY),
                    )
                }
            }
            return box
        }

        /** The chunks whose squares [region] holds whole. */
        fun keysWithin(region: WorldRegion): Set<Key> {
            val side = CHUNK_SIZE.toDouble() * METRE
            val firstColumn = index(StrictMath.ceil((region.minX - originX) / side))
            val firstRow = index(StrictMath.ceil((region.minY - originY) / side))
            val lastColumn = index(StrictMath.floor((region.maxX - originX) / side)) - 1
            val lastRow = index(StrictMath.floor((region.maxY - originY) / side)) - 1
            val keys = LinkedHashSet<Key>()
            for (row in firstRow..lastRow) {
                for (column in firstColumn..lastColumn) keys.add(Key(column, row))
            }
            return keys
        }

        /** Decision 578: the chunks on the map within [radius] metres of [point], the nearest first. */
        fun area(point: Point, radius: Float): List<Key> {
            val centre = key(point)
            val span = index(StrictMath.ceil((radius / CHUNK_SIZE).toDouble())) + 1
            val keys = ArrayList<Ranked>()
            for (row in centre.row - span..centre.row + span) {
                for (column in centre.column - span..centre.column + span) {
                    val key = Key(column, row)
                    val distance = distance(key, point)
                    if (distance <= radius && isOnMap(key)) keys.add(Ranked(key, distance))
                }
            }
            return keys.inOrder()
        }

        /** Whether any of [key]'s square is on the map. */
        fun isOnMap(key: Key): Boolean {
            val square = region(key)
            return square.maxX > map.minX && square.minX < map.maxX && square.maxY > map.minY && square.minY < map.maxY
        }

        /**
         * Decision 714: the chunks on the map whose ground [camera] sees within
         * [sight] of its target, the nearest first; with [slack], were their
         * squares that much wider each way. None while the view sees no
         * further than [AROUND].
         */
        fun seen(camera: Camera, slack: Float = 0f): List<Key> {
            val reach = sight(camera)
            if (!(reach > AROUND)) return emptyList()
            val target = camera.target
            val matrix = camera.viewProjection
            val low = key(Point(target.x - reach - slack, 0f, target.z - reach - slack))
            val high = key(Point(target.x + reach + slack, 0f, target.z + reach + slack))
            val keys = ArrayList<Ranked>()
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    val key = Key(column, row)
                    val distance = distance(key, target)
                    if (!(distance <= reach + slack && isOnMap(key))) continue
                    if (sees(key, target, slack, matrix)) keys.add(Ranked(key, distance))
                }
            }
            return keys.inOrder()
        }

        /** Whether [camera] sees any of [key]'s ground, however far from its target. */
        fun isSeen(key: Key, camera: Camera, slack: Float = 0f): Boolean = sees(key, camera.target, slack, camera.viewProjection)

        private fun sees(key: Key, target: Point, slack: Float, matrix: Map3DFollowEngine.Matrix): Boolean {
            val x = key.low.x
            val z = key.low.y
            return Camera.sees(
                minimum = Point(x - slack, target.y - RELIEF, z - slack),
                maximum = Point(x + CHUNK_SIZE + slack, target.y + RELIEF, z + CHUNK_SIZE + slack),
                matrix = matrix,
            )
        }

        /** Decision 714: the map from above in the scene's metres. */
        val ground: Ground
            get() = Ground(
                ((map.minX - originX) / METRE).toFloat(),
                ((map.maxX - originX) / METRE).toFloat(),
                ((map.minY - originY) / METRE).toFloat(),
                ((map.maxY - originY) / METRE).toFloat(),
            )

        /**
         * How soon [key] is wanted with the target at [target] moving at
         * [velocity], as a distance in metres; `null` when it is not wanted.
         * Within [AROUND], its distance; in the strip ahead, its distance
         * along the motion.
         */
        internal fun wantedIn(key: Key, target: Point, velocity: Vec2, slack: Float = 0f): Float? {
            val low = key.low
            val high = low + CHUNK_SIZE
            val at = flat(target)
            val distance = (at.clamped(low, high) - at).length
            val best = if (distance <= AROUND + slack) distance else null
            val speed = velocity.length
            if (!(speed >= STILL)) return best
            val forward = velocity / speed
            // The square's nearest point to the line ahead, sampled along it.
            var along = 0f
            while (along <= AHEAD + slack) {
                val point = at + forward * along
                val gap = (point.clamped(low, high) - point).length
                if (gap <= AHEAD_WIDTH + slack) return least(best ?: Float.POSITIVE_INFINITY, most(along, distance))
                along += CHUNK_SIZE / 2f
            }
            return best
        }

        /** The chunks wanted round [target] moving at [velocity], on the map, the soonest first. */
        fun wanted(target: Point, velocity: Vec2): List<Key> = wantedWithin(0f, target, velocity).inOrder()

        internal fun wantedWithin(slack: Float, target: Point, velocity: Vec2): List<Ranked> {
            val reach = most(AROUND, AHEAD + AHEAD_WIDTH) + slack
            val low = key(Point(target.x - reach, 0f, target.z - reach))
            val high = key(Point(target.x + reach, 0f, target.z + reach))
            val wanted = ArrayList<Ranked>()
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    val key = Key(column, row)
                    if (!isOnMap(key)) continue
                    val soon = wantedIn(key, target, velocity, slack) ?: continue
                    wanted.add(Ranked(key, soon))
                }
            }
            return wanted
        }

        /**
         * The wanted chunks neither [built] nor [building], the soonest first;
         * and those [built] no longer wanted even [SLACK] further out, nor
         * round the [stops] ahead (decision 578).
         */
        fun plan(
            target: Point,
            velocity: Vec2,
            built: Set<Key>,
            building: Set<Key> = emptySet(),
            stops: List<Point> = emptyList(),
        ): Plan {
            val build = wanted(target, velocity).filter { it !in built && it !in building }
            val kept = wantedWithin(SLACK, target, velocity).mapTo(HashSet()) { it.key }
            for (stop in stops) kept.addAll(area(stop, STATION_RADIUS + SLACK))
            return Plan(build, built.filter { it !in kept }.sorted())
        }
    }

    /** Decision 368: how far [point] is from [key]'s square, seen from above, in metres (0 in it). */
    fun distance(key: Key, point: Point): Float {
        val low = key.low
        val at = flat(point)
        return (at.clamped(low, low + CHUNK_SIZE) - at).length
    }

    /** Decision 714: how far from its target [camera]'s view is built and kept, in metres. */
    fun sight(camera: Camera): Float = camera.distance * 1.1f

    // endregion

    // region Blocks

    /** The next block to build: the first of [wanted], and those wanted with it in the [side] square round it, sorted. */
    fun block(wanted: List<Key>, side: Int = BLOCK_SIDE): List<Key> {
        val first = wanted.firstOrNull() ?: return emptyList()
        val reach = side / 2
        return wanted
            .filter { kotlin.math.abs(it.column - first.column) <= reach && kotlin.math.abs(it.row - first.row) <= reach }
            .sorted()
    }

    /** Decision 861: the same, filled from [fill], in the [side] square holding the first and the most of [fill]. */
    fun block(wanted: List<Key>, fill: Set<Key>, side: Int = BLOCK_SIDE): List<Key> = block(wanted, fill, side, side)

    /**
     * Of the [columns] by [rows] rectangles holding [wanted]'s first, the one
     * holding the most of [fill] and [wanted], then the most of [wanted], then
     * the one most nearly round the first; every chunk of both in it, sorted.
     */
    fun block(wanted: List<Key>, fill: Set<Key>, columns: Int, rows: Int): List<Key> {
        val first = wanted.firstOrNull() ?: return emptyList()
        val spanX = maxOf(1, columns)
        val spanY = maxOf(1, rows)
        val soon = wanted.toHashSet()
        val every = soon + fill
        fun holds(key: Key, column: Int, row: Int): Boolean =
            key.column >= column && key.column < column + spanX && key.row >= row && key.row < row + spanY
        var best: Candidate? = null
        for (row in first.row - spanY + 1..first.row) {
            for (column in first.column - spanX + 1..first.column) {
                var filled = 0
                var wantedIn = 0
                for (key in every) {
                    if (!holds(key, column, row)) continue
                    filled += 1
                    if (key in soon) wantedIn += 1
                }
                val off = kotlin.math.abs(column + spanX / 2 - first.column) + kotlin.math.abs(row + spanY / 2 - first.row)
                val next = Candidate(column, row, filled, wantedIn, off)
                // The first of equals stays.
                if (best == null || next.beats(best)) best = next
            }
        }
        val chosen = best ?: return listOf(first)
        return every.filter { holds(it, chosen.column, chosen.row) }.sorted()
    }

    private data class Candidate(val column: Int, val row: Int, val filled: Int, val soon: Int, val off: Int) {
        fun beats(other: Candidate): Boolean = when {
            filled != other.filled -> filled > other.filled
            soon != other.soon -> soon > other.soon
            else -> off < other.off
        }
    }

    /** The block for missing ground close ahead: long along a cardinal run, three by three on a slant. */
    fun urgentBlockShape(velocity: Vec2, rescue: Boolean): BlockShape {
        val ax = kotlin.math.abs(velocity.x)
        val az = kotlin.math.abs(velocity.y)
        if (ax >= 2f * az && ax > 0f) return if (rescue) BlockShape(3, 2) else BlockShape(4, 2)
        if (az >= 2f * ax && az > 0f) return if (rescue) BlockShape(2, 3) else BlockShape(2, 4)
        return BlockShape(URGENT_BLOCK_SIDE, URGENT_BLOCK_SIDE)
    }

    // endregion

    // region The way ahead (decision 861)

    /** The far end of the way [target] moving at [velocity] is on, [IN_FULL_AHEAD] ahead; `null` while it stands still. */
    fun way(target: Point, velocity: Vec2): Point? {
        val speed = velocity.length
        if (!(speed >= STILL)) return null
        val end = flat(target) + velocity / speed * IN_FULL_AHEAD
        return Point(end.x, target.y, end.y)
    }

    /** How far [key]'s square is from the way from [start] to [end] ([start] alone without it), in metres. */
    fun distanceToWay(key: Key, start: Point, end: Point?): Float {
        if (end == null) return distance(key, start)
        val low = key.low
        val high = low + CHUNK_SIZE
        val a = flat(start)
        val b = flat(end)
        val d = b - a
        // Whether the way crosses the square (Liang–Barsky).
        var t0 = 0f
        var t1 = 1f
        var crosses = true
        val ps = floatArrayOf(-d.x, d.x, -d.y, d.y)
        val qs = floatArrayOf(a.x - low.x, high.x - a.x, a.y - low.y, high.y - a.y)
        for (i in 0 until 4) {
            val p = ps[i]
            val q = qs[i]
            if (p == 0f) {
                if (q < 0f) crosses = false
            } else if (p < 0f) {
                t0 = most(t0, q / p)
            } else {
                t1 = least(t1, q / p)
            }
        }
        if (crosses && t0 <= t1) return 0f
        fun toSquare(point: Vec2): Float = (point.clamped(low, high) - point).length
        fun toWay(point: Vec2): Float {
            val length = (d * d).sum
            val t = if (length > 0f) least(most(((point - a) * d).sum / length, 0f), 1f) else 0f
            return (a + d * t - point).length
        }
        var nearest = toSquare(a)
        nearest = least(nearest, toSquare(b))
        nearest = least(nearest, toWay(low))
        nearest = least(nearest, toWay(high))
        nearest = least(nearest, toWay(Vec2(low.x, high.y)))
        return least(nearest, toWay(Vec2(high.x, low.y)))
    }

    /** Whether [key] is within [DETAIL_RADIUS] of the way ahead: built in full however far. Never while still. */
    fun isOnTheWay(key: Key, target: Point, velocity: Vec2): Boolean {
        val end = way(target, velocity) ?: return false
        return distanceToWay(key, target, end) <= DETAIL_RADIUS
    }

    /** Decision 1408: whether [key] lies behind [target] on a way running [forward] (a unit vector). */
    internal fun isBehind(key: Key, target: Point, forward: Vec2): Boolean {
        if (!(distance(key, target) > REAR_KEEP_ON_MEMORY_SHED)) return false
        return ((key.centre - flat(target)) * forward).sum < -REAR_KEEP_ON_MEMORY_SHED
    }

    // endregion

    // region Memory (decisions 1359, 1408, 1690)

    data class MemoryThresholds(val warning: ULong, val critical: ULong)

    enum class MemoryPressure {
        NORMAL,
        WARNING,
        CRITICAL,
        ;

        companion object {
            /** A level is left only with this part of its threshold more headroom than the threshold. */
            const val RECOVERY_DIVISOR: ULong = 4uL
            const val DEFAULT_WARNING: ULong = 1_048_576_000uL
            const val DEFAULT_CRITICAL: ULong = 524_288_000uL
            const val LEAST_WARNING: ULong = 419_430_400uL
            const val LEAST_CRITICAL: ULong = 262_144_000uL

            /** The headroom of each level for an app that may use [limit] bytes: 22 % and 12 % of it, within bounds. */
            fun thresholds(limit: ULong?): MemoryThresholds {
                if (limit == null || limit == 0uL) return MemoryThresholds(DEFAULT_WARNING, DEFAULT_CRITICAL)
                return MemoryThresholds(
                    minOf(DEFAULT_WARNING, maxOf(limit / 100uL * 22uL, LEAST_WARNING)),
                    minOf(DEFAULT_CRITICAL, maxOf(limit / 100uL * 12uL, LEAST_CRITICAL)),
                )
            }

            /** The level with [available] bytes free (0: unknown), [was] the level before; a warning stays ten seconds. */
            fun of(
                available: ULong,
                seconds: Double = 0.0,
                lastWarning: Double? = null,
                was: MemoryPressure = NORMAL,
                limit: ULong? = null,
            ): MemoryPressure {
                val (warning, critical) = thresholds(limit)
                val leaveCritical = critical + critical / RECOVERY_DIVISOR
                val leaveWarning = warning + warning / RECOVERY_DIVISOR
                return when {
                    available > 0uL && available < (if (was == CRITICAL) leaveCritical else critical) -> CRITICAL
                    available > 0uL && available < (if (was == NORMAL) warning else leaveWarning) -> WARNING
                    lastWarning != null && seconds - lastWarning < 10.0 -> WARNING
                    else -> NORMAL
                }
            }
        }
    }

    // endregion

    // region Motion

    /** The camera target's motion, smoothed over about [SMOOTHING] seconds; each update gives the next. */
    data class Motion(val velocity: Vec2 = Vec2.ZERO, private val last: Vec2? = null, private val seconds: Double = 0.0) {
        fun updated(target: Point, at: Double): Motion {
            val point = flat(target)
            val next = Motion(velocity, point, at)
            if (last == null) return next
            val elapsed = at - seconds
            if (!(elapsed > 0.0)) return next
            val moved = point - last
            if (moved.length > JUMP) return next.copy(velocity = Vec2.ZERO)
            val now = moved / elapsed.toFloat()
            val weight = least(1.0, elapsed / SMOOTHING).toFloat()
            return next.copy(velocity = velocity + (now - velocity) * weight)
        }

        companion object {
            const val SMOOTHING: Double = 0.5

            /** A jump further than this in one step (metres) is the camera sent somewhere, not moving. */
            const val JUMP: Float = 2_000f
        }
    }

    // endregion

    // region The window (`Map3DStreaming.Window`)

    /**
     * The chunks a 3D map has and is building, and what to do next as its
     * camera moves. Swift's is a value: [copy] is what assigning it there does.
     * For one thread. Swift's `init(scene:…)` is this one with the scene's
     * region and its simplified chunks.
     */
    class Window private constructor(
        val grid: Grid,
        val generation: Int,
        private val ownScene: MutableSet<Key>,
        private val letGone: MutableSet<Key>,
        private val whole: MutableSet<Key>,
        private val old: MutableSet<Key>,
        private val simplified: MutableSet<Key>,
        private var behind: Set<Key>,
        private val inFlight: MutableList<InFlight>,
    ) {
        private data class InFlight(val keys: List<Key>, val around: Point, val ahead: Point?, val coarseOnly: Boolean)

        /**
         * The window of a scene of [region], the [generation]th built, whose
         * chunks at [coarse] are simplified; [kept] are kept from the scene
         * before and built again in time, [freshKept] (decision 1183) stay as
         * they are, simplified where in [keptCoarse].
         */
        constructor(
            grid: Grid,
            region: WorldRegion,
            generation: Int = 0,
            kept: Set<Key> = emptySet(),
            coarse: Set<Key> = emptySet(),
            freshKept: Set<Key> = emptySet(),
            keptCoarse: Set<Key> = emptySet(),
        ) : this(grid, generation, HashSet(), HashSet(), HashSet(), HashSet(), HashSet(), emptySet(), ArrayList()) {
            val within = grid.keysWithin(region)
            val fresh = freshKept - within
            ownScene.addAll(within)
            old.addAll(kept - within - fresh)
            whole.addAll(within + old + fresh)
            simplified.addAll((coarse intersect within) + (keptCoarse intersect fresh))
        }

        /** The scene's own whole chunks. */
        val scene: Set<Key> get() = ownScene

        /** Decision 711: the scene's chunks let go when memory ran short. */
        val gone: Set<Key> get() = letGone

        /** The chunks built whole, in the scene or since. */
        val built: Set<Key> get() = whole

        /** Of them, those kept from before the scene was built anew. */
        val stale: Set<Key> get() = old

        /** Of them, those built without the city in full. */
        val coarse: Set<Key> get() = simplified

        /** Decision 1408: let go behind a moving target; not planned again while still behind it out of sight. */
        val leftBehind: Set<Key> get() = behind

        /** The chunks being built. */
        val building: List<Key> get() = inFlight.flatMap { it.keys }

        var motion: Motion = Motion()
            private set

        /** Whether building is to run at raised priority. */
        val isUrgent: Boolean get() = motion.velocity.length >= URGENT_SPEED || inFlight.size > 1

        /** Whether the newest block is one of ground, track and far city only. */
        var buildingCoarseOnly: Boolean = false
            private set

        /** Where the newest block is built in full round, and to where the way ahead of it runs. */
        var buildingAround: Point = Point.ZERO
            private set
        var buildingAhead: Point? = null
            private set
        private var planned: Double? = null
        private var lastPressure = MemoryPressure.NORMAL

        fun copy(): Window {
            val twin = Window(
                grid, generation, HashSet(ownScene), HashSet(letGone), HashSet(whole), HashSet(old), HashSet(simplified),
                behind, ArrayList(inFlight),
            )
            twin.motion = motion
            twin.buildingCoarseOnly = buildingCoarseOnly
            twin.buildingAround = buildingAround
            twin.buildingAhead = buildingAhead
            twin.planned = planned
            twin.lastPressure = lastPressure
            return twin
        }

        private fun start(block: List<Key>, around: Point, ahead: Point?, coarseOnly: Boolean) {
            inFlight.add(InFlight(block, around, ahead, coarseOnly))
            buildingAround = around
            buildingAhead = ahead
            buildingCoarseOnly = coarseOnly
        }

        /**
         * The target is at [target] at time [seconds]: what to let go now, and
         * the block to start building. Plans every [INTERVAL], at once after a
         * block is built or the memory's level changes; nothing while the
         * target runs faster than [FASTEST].
         *
         * [stops]: the points the followed train runs to, built round once
         * nothing the target wants is missing (decision 578). [ahead]: the way
         * the followed vehicle runs (583). [sight]: how far the camera sees
         * (711). [camera]: what it sees is built and kept too (714), none
         * built without [room]. [priority]: the player's edits, built first
         * (1232).
         */
        fun step(
            target: Point,
            seconds: Double,
            stops: List<Point> = emptyList(),
            ahead: Vec2? = null,
            sight: Float = 0f,
            camera: Camera? = null,
            room: Boolean = true,
            priority: Set<Key> = emptySet(),
            memory: MemoryPressure = MemoryPressure.NORMAL,
        ): Step {
            motion = motion.updated(target, seconds)
            val before = planned
            if (memory == lastPressure && before != null && seconds - before < INTERVAL) return Step(emptyList(), emptyList())
            planned = seconds
            lastPressure = memory
            // Shed before admitting work, even on a camera jump or with
            // builders already running.
            val limited = memory != MemoryPressure.NORMAL
            val drop = ArrayList<Key>()
            if (limited) {
                drop.addAll(shed(target, 0f, camera, ahead, critical = memory == MemoryPressure.CRITICAL))
                if (memory == MemoryPressure.CRITICAL || inFlight.isNotEmpty()) return Step(drop, emptyList())
            }
            val hasRoom = room && !limited
            val side = if (limited) URGENT_BLOCK_SIDE else BLOCK_SIDE
            // Avoid prefetching a distant station just shed for headroom.
            val ahead578 = if (limited) emptyList() else stops
            val velocity = velocity(motion.velocity, ahead)
            val speed = velocity.length
            if (!(speed <= FASTEST)) return Step(drop, emptyList())
            val plan = grid.plan(target, velocity, whole, building.toHashSet(), ahead578)
            var missing = plan.build
            keepLeftBehind(target, velocity, camera)
            // While memory or the buffers' budget is short and the target
            // really moves, nothing behind it out of sight is worth building.
            val passed = if (!hasRoom && motion.velocity.length >= STILL && speed >= STILL) velocity / speed else null
            fun isPassed(key: Key): Boolean {
                if (passed == null || !isBehind(key, target, passed)) return false
                return !(camera != null && grid.isSeen(key, camera, SLACK))
            }
            if (passed != null) behind = behind + missing.filter { it !in behind && isPassed(it) }
            if (behind.isNotEmpty()) missing = missing.filter { it !in behind }
            // Decision 714: what the camera sees is kept.
            val inSight = if (camera == null) emptySet() else grid.seen(camera, SLACK).toHashSet()
            drop.addAll(plan.drop.filter { it !in ownScene && it !in inSight })
            for (key in drop) {
                whole.remove(key)
                old.remove(key)
                simplified.remove(key)
            }
            val underway = building.toHashSet()
            val way = way(target, velocity)

            // Zero-void rescue: at high speed, ground close ahead not built yet
            // (even if in a slow full block) gets one simplified block.
            if (speed >= URGENT_SPEED && inFlight.none { it.coarseOnly }) {
                val candidates = LinkedHashSet(missing)
                for (block in inFlight) candidates.addAll(block.keys)
                val imminent = ArrayList<Ranked>()
                for (key in candidates) {
                    if (key in whole || isPassed(key)) continue
                    val soon = grid.wantedIn(key, target, velocity) ?: continue
                    if (soon <= EMERGENCY_COARSE_DISTANCE) imminent.add(Ranked(key, soon))
                }
                if (imminent.isNotEmpty()) {
                    val shape = urgentBlockShape(velocity, rescue = true)
                    val rescue = block(imminent.inOrder(), emptySet(), shape.columns, shape.rows)
                    start(rescue, target, way, coarseOnly = true)
                    return Step(drop, rescue)
                }
            }
            val fullInFlight = inFlight.count { !it.coarseOnly }
            if (fullInFlight >= EMERGENCY_BUILDERS) return Step(drop, emptyList())
            fun nearest(keys: Iterable<Key>): List<Key> = keys.map { Ranked(it, distance(it, target)) }.inOrder()
            // Decision 1232: the player's edits outside the scene at once, in a
            // tight block.
            if (priority.isNotEmpty()) {
                val edits = nearest(
                    priority.filter { key ->
                        key !in whole && key !in underway && grid.isOnMap(key) &&
                            (distance(key, target) <= AROUND + SLACK || (camera != null && grid.isSeen(key, camera, SLACK)))
                    },
                )
                if (edits.isNotEmpty()) {
                    val block = block(edits, side)
                    start(block, target, way, coarseOnly = false)
                    return Step(drop, block)
                }
            }
            val needsEmergencySlot = fullInFlight >= BUILDERS
            // The coarse chunks to build in full: near the target and on the
            // way ahead, the soonest reached first.
            val upgrade = simplified.mapNotNull { key ->
                if (key in underway || isPassed(key)) return@mapNotNull null
                val distance = distance(key, target)
                when {
                    distance <= DETAIL_RADIUS -> Ranked(key, distance)
                    isOnTheWay(key, target, velocity) -> Ranked(key, grid.wantedIn(key, target, velocity) ?: distance)
                    else -> null
                }
            }.sortedWith(soonestFirst)
            val upgradeKeys = upgrade.map { it.key }
            // The block filled with the chunks wanted a little later, while
            // there is room; or, reached sooner than the first missing chunk,
            // the coarse ones.
            val missingSoonest = missing.firstOrNull()?.let { grid.wantedIn(it, target, velocity) } ?: Float.POSITIVE_INFINITY
            val isEmergency = speed >= STILL && missingSoonest <= EMERGENCY_DISTANCE
            val shape = if (isEmergency) urgentBlockShape(velocity, rescue = false) else BlockShape(BLOCK_SIDE, BLOCK_SIDE)
            val fill = HashSet<Key>()
            if (hasRoom && !isEmergency) {
                for ((key, _) in grid.wantedWithin(SLACK, target, velocity)) {
                    if (key !in whole && key !in underway && key !in behind && !isPassed(key)) fill.add(key)
                }
            }
            var block = block(missing, fill, minOf(side, shape.columns), minOf(side, shape.rows))
            var soonest = missingSoonest
            var coarseOnly = false
            var around = target
            var wayEnd = way
            if (isEmergency && speed >= URGENT_SPEED && missingSoonest <= EMERGENCY_COARSE_DISTANCE) {
                coarseOnly = true
            } else if (upgrade.isNotEmpty() && upgrade.first().by < soonest) {
                block = block(upgradeKeys, side)
                soonest = upgrade.first().by
            }
            // While a block is built, a second one only when the target is
            // about to reach what it holds.
            if (fullInFlight > 0) {
                val threshold = if (needsEmergencySlot) EMERGENCY_DISTANCE else HURRY
                if (!(speed >= STILL && soonest <= threshold && block.isNotEmpty())) return Step(drop, emptyList())
                if (needsEmergencySlot && missing.isEmpty()) return Step(drop, emptyList())
                start(block, around, wayEnd, coarseOnly)
                return Step(drop, block)
            }
            val stopKeys = ahead578.flatMap { stop -> grid.area(stop, STATION_RADIUS).map { it to stop } }
            if (block.isEmpty()) {
                // Decision 578: the chunks round the stops ahead, missing or
                // simplified, the nearest to a stop first.
                val wanting = stopKeys.filter { (key, _) -> key !in underway && (key !in whole || key in simplified) }
                block = block(wanting.map { it.first })
                val first = block.firstOrNull()
                val stop = wanting.firstOrNull { it.first == first }?.second
                if (stop != null) {
                    around = stop
                    wayEnd = null
                }
            }
            // Decision 714: what the camera sees and is not there.
            if (block.isEmpty() && hasRoom && camera != null) block = block(grid.seen(camera).filter { it !in whole })
            // Decision 368: the coarse chunks near the target and on its way in full.
            if (block.isEmpty()) block = block(upgradeKeys, side)
            // The kept chunks again, the soonest first.
            if (block.isEmpty()) block = block(grid.wanted(target, velocity).filter { it in old && !isPassed(it) }, side)
            // Defer distant simplification and refilling the outer scene.
            if (block.isEmpty() && limited) return Step(drop, emptyList())
            if (block.isEmpty()) {
                // Decision 368: the chunks in full left far behind simplified
                // again; moving, only the scene's own, and not on the way.
                val atStops = stopKeys.mapTo(HashSet()) { it.first }
                block = block(
                    nearest(
                        whole.filter {
                            it !in simplified && it !in old && it !in atStops &&
                                distance(it, target) > DETAIL_RADIUS + SLACK && (speed < STILL || it in ownScene) &&
                                !isOnTheWay(it, target, velocity) && !isPassed(it)
                        },
                    ),
                )
            }
            if (block.isEmpty() && letGone.isNotEmpty()) {
                // Decision 711: the scene's chunks let go, where the camera
                // now sees.
                block = block(
                    nearest(
                        letGone.filter { key ->
                            val distance = distance(key, target)
                            key !in whole && key !in behind && !isPassed(key) && distance <= sight &&
                                (camera == null || distance <= AROUND || grid.isSeen(key, camera, SLACK))
                        },
                    ),
                )
            }
            if (block.isNotEmpty()) start(block, around, wayEnd, coarseOnly)
            return Step(drop, block)
        }

        /**
         * Decision 711: memory runs short, or the buffers are over budget:
         * every chunk farther than [radius] metres from [target] (no nearer
         * than [AROUND]) is let go, the farthest first. With [camera], those it
         * does not see instead, and what lies behind a moving target (1408).
         */
        fun shed(target: Point, radius: Float, camera: Camera? = null, ahead: Vec2? = null, critical: Boolean = false): List<Key> {
            val reach = most(radius, AROUND)
            val velocity = velocity(motion.velocity, ahead)
            val speed = velocity.length
            val underway = building.toHashSet()
            val all = whole.filter { it !in underway }.map { Ranked(it, distance(it, target)) }
            val candidates = if (critical && camera != null) {
                // Keep the ground under the train and what is on screen.
                all.filter { it.by > REAR_KEEP_ON_MEMORY_SHED && !grid.isSeen(it.key, camera) }
            } else if (camera != null) {
                val kept = grid.wantedWithin(SLACK, target, velocity).mapTo(HashSet()) { it.key }
                val passing = motion.velocity.length >= STILL && speed >= STILL
                val forward = if (passing) velocity / speed else null
                all.filter { entry ->
                    val isBehind = forward != null && isBehind(entry.key, target, forward)
                    (isBehind || (entry.by > AROUND && entry.key !in kept)) && !grid.isSeen(entry.key, camera, SLACK)
                }
            } else if (speed >= STILL) {
                // What is left behind and off to the sides, not the way ahead.
                val forward = velocity / speed
                val keptAhead = grid.wantedWithin(0f, target, velocity).mapTo(HashSet()) { it.key }
                all.filter { entry ->
                    val along = ((entry.key.centre - flat(target)) * forward).sum
                    when {
                        entry.by <= REAR_KEEP_ON_MEMORY_SHED -> false
                        along < -REAR_KEEP_ON_MEMORY_SHED -> true
                        entry.key in keptAhead -> false
                        else -> entry.by > reach
                    }
                }
            } else {
                all.filter { it.by > reach }
            }
            val far = candidates.sortedWith { a, b -> soonestFirst.compare(b, a) }.map { it.key }
            letGo(far)
            if (speed >= STILL) {
                val forward = velocity / speed
                behind = behind + far.filter { isBehind(it, target, forward) }
            }
            keepLeftBehind(target, velocity, camera)
            return far
        }

        /** Decision 1408: [leftBehind] kept to the chunks still behind, out of sight, not built since and near enough. */
        private fun keepLeftBehind(target: Point, velocity: Vec2, camera: Camera?) {
            if (behind.isEmpty()) return
            val speed = velocity.length
            if (!(speed >= STILL)) {
                behind = emptySet()
                return
            }
            val forward = velocity / speed
            behind = behind.filterTo(HashSet()) { key ->
                key !in whole && isBehind(key, target, forward) && distance(key, target) <= AROUND + SLACK &&
                    !(camera != null && grid.isSeen(key, camera, SLACK))
            }
        }

        /** Decision 711: [keys] are no longer held, but for those being built. */
        fun letGo(keys: Iterable<Key>) {
            val left = keys.toHashSet()
            left.removeAll(building.toHashSet())
            for (key in left) {
                if (key in ownScene) letGone.add(key)
                whole.remove(key)
                old.remove(key)
                simplified.remove(key)
                ownScene.remove(key)
            }
        }

        /** Decision 578: whether the chunks round [point] are all built, as far as [STATION_READY]. */
        fun isBuilt(point: Point): Boolean = grid.area(point, STATION_READY).all { it in whole }

        /** Decision 606: the same, with none of them simplified. */
        fun isBuiltInFull(point: Point): Boolean = grid.area(point, STATION_READY).all { it in whole && it !in simplified }

        /** A queued build lost its memory budget before it started: its chunks are wanted again. */
        fun abandon(keys: List<Key>, generation: Int, coarseOnly: Boolean) {
            if (generation != this.generation) return
            inFlight.removeAll { it.keys == keys && it.coarseOnly == coarseOnly }
        }

        /** The block [keys] built for the [generation]th scene is done: whether to place it. */
        fun finished(keys: List<Key>, generation: Int, coarseOnly: Boolean? = null): Boolean {
            if (generation != this.generation) return false
            var index = inFlight.indexOfFirst { it.keys == keys && (coarseOnly == null || it.coarseOnly == coarseOnly) }
            if (index < 0) index = inFlight.indexOfFirst { it.keys == keys }
            if (index < 0) return false
            val done = inFlight.removeAt(index)
            planned = null
            // Never let a coarse-first rescue block overwrite chunks a
            // concurrent full block already finished.
            if (done.coarseOnly && keys.all { it in whole && it !in simplified }) return false
            for (key in keys) {
                val wasBuilt = !whole.add(key)
                old.remove(key)
                if (letGone.remove(key)) ownScene.add(key)
                if (done.coarseOnly) {
                    if (!wasBuilt) simplified.add(key)
                } else if (distanceToWay(key, done.around, done.ahead) > DETAIL_RADIUS) {
                    simplified.add(key)
                } else {
                    simplified.remove(key)
                }
            }
            behind = behind - keys.toHashSet()
            return true
        }

        companion object {
            /** Decision 583: the velocity the plan reads: [ahead]'s way, at least twice [STILL]; [motion] without it. */
            fun velocity(motion: Vec2, ahead: Vec2?): Vec2 {
                if (ahead == null || !(ahead.length > 0f)) return motion
                return ahead / ahead.length * most(motion.length, 2f * STILL)
            }
        }
    }

    // endregion

    // region Handing a block over

    /**
     * Decision 1408: each of [built] made ready by [make] and let go of before
     * the next is made, in order; [built] is left empty.
     */
    fun <Built, Ready : Any> handOver(built: MutableList<Built>, make: (Built) -> Ready?): List<Ready> {
        val ready = ArrayList<Ready>(built.size)
        // Taken from the end, so turned round first.
        built.reverse()
        while (built.isNotEmpty()) {
            val made = make(built.removeAt(built.lastIndex))
            if (made != null) ready.add(made)
        }
        return ready
    }

    // endregion
}
