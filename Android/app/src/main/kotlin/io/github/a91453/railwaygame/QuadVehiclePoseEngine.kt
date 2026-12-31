package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.SwiftNumbers
import kotlin.math.sqrt

/*
 * Decision 2199 (Android port of ARCHITECTURE decisions 1355 and 1366): the
 * per-car pose of a train on a four-track line,
 * `Sources/Map3DTrackLayout/QuadVehiclePose.swift`, rule for rule.
 *
 * - A train travels on its own traversed track; the added lateral offset is 0.
 * - Each car's two ends (or bogie centres) are sampled by chainage along the
 *   train's spine; its way is the chord between them, its centre their midpoint.
 * - Height is read at each sample's chainage on that spine, never by the
 *   nearest point in plan, so a crossing above or below never pulls a car.
 * - Going the other way walks the same track in reverse and changes no side.
 *
 * Every type is nested inside [QuadVehiclePoseEngine]. [World] is the read-only
 * part of `GameWorld` that [worldPath] asks. Floating point is IEEE 754's five
 * exactly rounded operations in Swift's order. Where Swift traps on an integer
 * overflow this throws [ArithmeticException]. GameCore stays the one authority
 * for a running game, and nothing in the app reads this yet ([QuadCarPoseBridge]
 * reads the native buffer). Change iOS first: the tests lock the Swift source.
 */

/** Per-car 3D poses along a train's own track (`QuadVehiclePose`, decision 1355). */
internal object QuadVehiclePoseEngine {
    private val METRE: Double = WorldCoordinate.UNITS_PER_METRE.toDouble()

    /** A direction in world plan (`x` east, `y` south): Swift's `(x: Double, y: Double)`. */
    data class PlanDirection(val x: Double, val y: Double)

    /** A 3D point in world units (`Point3D`: `x` east, `y` south, `z` up; 64 units a metre). */
    data class Point3D(val x: Double, val y: Double, val z: Double) {
        constructor(coordinate: WorldCoordinate) :
            this(coordinate.x.toDouble(), coordinate.y.toDouble(), coordinate.z.toDouble())

        /** Distance seen from above, in world units (`horizontalDistance(to:)`). */
        fun horizontalDistance(other: Point3D): Double {
            val dx = other.x - x
            val dy = other.y - y
            return sqrt(dx * dx + dy * dy)
        }

        /** Distance in space, in world units (`distance3D(to:)`). */
        fun distance3D(other: Point3D): Double {
            val dx = other.x - x
            val dy = other.y - y
            val dz = other.z - z
            return sqrt(dx * dx + dy * dy + dz * dz)
        }

        /** From this point at `t = 0` to [other] at `t = 1` (`interpolated(to:t:)`). */
        fun interpolated(other: Point3D, t: Double): Point3D =
            Point3D(x + (other.x - x) * t, y + (other.y - y) * t, z + (other.z - z) * t)

        /** `midpoint(to:)`. */
        fun midpoint(other: Point3D): Point3D =
            Point3D((x + other.x) * 0.5, (y + other.y) * 0.5, (z + other.z) * 0.5)

        /** As Swift compares numbers: the two zeros are equal, not-a-number equals nothing. */
        override fun equals(other: Any?): Boolean = other is Point3D && x == other.x && y == other.y && z == other.z

        override fun hashCode(): Int = ((x + 0.0).hashCode() * 31 + (y + 0.0).hashCode()) * 31 + (z + 0.0).hashCode()
    }

    /** A point in scene metres (`ScenePoint`: `x` east, `y` up, `z` south). */
    data class ScenePoint(val x: Float, val y: Float, val z: Float) {
        /** As Swift compares numbers: the two zeros are equal, not-a-number equals nothing. */
        override fun equals(other: Any?): Boolean = other is ScenePoint && x == other.x && y == other.y && z == other.z

        override fun hashCode(): Int = ((x + 0f).hashCode() * 31 + (y + 0f).hashCode()) * 31 + (z + 0f).hashCode()

        companion object {
            /** Worked out in double precision, then narrowed, with the rail's lift added once (`from(world:...)`). */
            fun from(point: Point3D, originX: Double, originY: Double, railLiftMetres: Double = 0.0): ScenePoint = ScenePoint(
                x = ((point.x - originX) / METRE).toFloat(),
                y = (point.z / METRE + railLiftMetres).toFloat(),
                z = ((point.y - originY) / METRE).toFloat(),
            )
        }
    }

    /** One sampled point along a [Path] (`Sample`). */
    data class Sample(
        val point: Point3D,
        /** Horizontal chainage along the path from its start, in world units. */
        val chainage: Double,
        val segmentIndex: Int,
        /** The edge carrying this segment, when recorded. */
        val edge: TrackEdgeID? = null,
    )

    /** Part of a path: its points and the edge of each segment (what `sliced(from:to:)` returns). */
    private class Slice(val points: List<Point3D>, val edges: List<TrackEdgeID?>)

    /**
     * An ordered 3D polyline indexed by cumulative chainage in plan, in world
     * units, with each segment's edge when known (`Path`). A point in the same
     * place in plan as the one kept before it is dropped.
     */
    class Path(points: List<Point3D>, segmentEdges: List<TrackEdgeID?>? = null) {
        val points: List<Point3D>

        /** Strictly increasing chainages, one a point. */
        val distances: List<Double>

        /** One a segment, `null` where not recorded. */
        val segmentEdges: List<TrackEdgeID?>

        init {
            val kept = ArrayList<Point3D>(points.size)
            val distances = ArrayList<Double>(points.size)
            val edges = ArrayList<TrackEdgeID?>(points.size)
            for ((index, point) in points.withIndex()) {
                val last = kept.lastOrNull()
                if (last != null) {
                    val step = last.horizontalDistance(point)
                    if (!(step > 0)) continue
                    distances += distances[distances.size - 1] + step
                    edges += if (segmentEdges != null && index - 1 < segmentEdges.size) segmentEdges[index - 1] else null
                } else {
                    distances += 0.0
                }
                kept += point
            }
            this.points = kept
            this.distances = distances
            this.segmentEdges = edges
        }

        /** Length in plan, in world units. */
        val length: Double get() = distances.lastOrNull() ?: 0.0

        /** The position and edge at chainage [distance], held to the path's ends (`sample(at:)`). */
        fun sample(distance: Double): Sample? {
            val first = points.firstOrNull() ?: return null
            if (points.size <= 1) return Sample(first, chainage = 0.0, segmentIndex = 0)
            val s = held(distance)
            val index = segmentIndex(s)
            val span = distances[index + 1] - distances[index]
            val t = if (span > 0) (s - distances[index]) / span else 0.0
            return Sample(points[index].interpolated(points[index + 1], t), s, index, segmentEdges.getOrNull(index))
        }

        /** Height at chainage [distance], in world units (`height(at:)`). */
        fun height(distance: Double): Double? = sample(distance)?.point?.z

        /**
         * Height of the nearest point to ([x], [y]) on the segments within
         * [window] of [chainage] only, so tracks one above the other at one
         * place in plan stay apart (`height(nearX:y:chainage:window:)`).
         */
        fun height(x: Double, y: Double, chainage: Double, window: Double): Double? {
            val first = points.firstOrNull() ?: return null
            if (points.size <= 1) return first.z
            val clampedWindow = SwiftNumbers.max(window, 0.0)
            val low = chainage - clampedWindow
            val high = chainage + clampedWindow
            var bestDistanceSq = Double.POSITIVE_INFINITY
            var bestHeight: Double? = null
            for (index in 0 until points.size - 1) {
                val s0 = distances[index]
                val s1 = distances[index + 1]
                if (!(s1 >= low && s0 <= high)) continue
                val a = points[index]
                val b = points[index + 1]
                val dx = b.x - a.x
                val dy = b.y - a.y
                val squared = dx * dx + dy * dy
                val t = if (squared > 0) {
                    SwiftNumbers.min(SwiftNumbers.max(((x - a.x) * dx + (y - a.y) * dy) / squared, 0.0), 1.0)
                } else {
                    0.0
                }
                val px = a.x + dx * t - x
                val py = a.y + dy * t - y
                val distSq = px * px + py * py
                if (distSq < bestDistanceSq) {
                    bestDistanceSq = distSq
                    bestHeight = a.z + (b.z - a.z) * t
                }
            }
            return bestHeight ?: height(chainage)
        }

        /** The ordered points from chainage [start] to [end], held to the path (`polyline(from:to:)`). */
        fun polyline(start: Double, end: Double): List<Point3D> {
            if (points.size <= 1) return points
            val a = held(start)
            val b = SwiftNumbers.min(SwiftNumbers.max(end, a), length)
            val first = sample(a)?.point ?: return emptyList()
            val last = sample(b)?.point ?: return emptyList()
            val result = mutableListOf(first)
            var index = segmentIndex(a) + 1
            while (index < points.size && distances[index] < b) {
                if (distances[index] > a) result += points[index]
                index += 1
            }
            result += last
            return result
        }

        /** The way in plan at [distance], toward increasing chainage, of length 1 (`tangentPlan(at:)`). */
        fun tangentPlan(distance: Double): PlanDirection? {
            if (points.size <= 1) return null
            val index = segmentIndex(held(distance))
            val a = points[index]
            val b = points[index + 1]
            return unitPlan(b.x - a.x, b.y - a.y)
        }

        /** The part from [start] to [end], keeping each segment's edge (`sliced(from:to:)`). */
        private fun sliced(start: Double, end: Double): Slice {
            if (points.size <= 1) return Slice(points, emptyList())
            val a = held(start)
            val b = SwiftNumbers.min(SwiftNumbers.max(end, a), length)
            val firstSample = sample(a) ?: return Slice(emptyList(), emptyList())
            val lastSample = sample(b) ?: return Slice(emptyList(), emptyList())
            val outPoints = mutableListOf(firstSample.point)
            val outEdges = mutableListOf<TrackEdgeID?>()
            var seg = firstSample.segmentIndex
            var nextVertex = seg + 1
            while (nextVertex < points.size && distances[nextVertex] < b) {
                if (distances[nextVertex] > a) {
                    outPoints += points[nextVertex]
                    outEdges += segmentEdges.getOrNull(seg)
                }
                seg = nextVertex
                nextVertex += 1
            }
            if (outPoints.last().horizontalDistance(lastSample.point) > 0) {
                outPoints += lastSample.point
                // As Swift has it: the edge the sample names, which is the next one's where b falls on a vertex.
                outEdges += lastSample.edge
            }
            return Slice(outPoints, outEdges)
        }

        private fun held(distance: Double): Double = SwiftNumbers.min(SwiftNumbers.max(distance, 0.0), length)

        private fun segmentIndex(distance: Double): Int {
            var low = 0
            var high = points.size - 1
            while (high - low > 1) {
                val mid = (low + high) / 2
                if (distances[mid] <= distance) low = mid else high = mid
            }
            return low
        }

        override fun equals(other: Any?): Boolean = other is Path &&
            points == other.points && distances == other.distances && segmentEdges == other.segmentEdges

        override fun hashCode(): Int = (points.hashCode() * 31 + distances.hashCode()) * 31 + segmentEdges.hashCode()

        companion object {
            /**
             * One spine from the train's front to its back (`spine(ahead:behind:...)`),
             * from [ahead] (head first, going forward) and [behind] (head first,
             * going back), carried on straight where the track is too short.
             * [lead] is how far the nose stands before the head, [needed] the
             * least length of the result.
             */
            fun spine(
                ahead: List<Point3D>,
                behind: List<Point3D>,
                heading: PlanDirection,
                lead: Double,
                needed: Double,
                aheadEdges: List<TrackEdgeID?>? = null,
                behindEdges: List<TrackEdgeID?>? = null,
            ): Path? {
                val head = behind.firstOrNull() ?: ahead.firstOrNull() ?: return null
                val forward = unitPlan(heading.x, heading.y)
                    ?: backwardTangent(behind)?.let { PlanDirection(-it.x, -it.y) }
                    ?: PlanDirection(1.0, 0.0)
                var points: MutableList<Point3D> = mutableListOf()
                var edges: MutableList<TrackEdgeID?> = mutableListOf()
                val clampedLead = SwiftNumbers.max(lead, 0.0)
                if (clampedLead > 0) {
                    val aheadPath = Path(ahead, aheadEdges)
                    if (aheadPath.length >= clampedLead) {
                        val forwardSlice = aheadPath.sliced(0.0, clampedLead)
                        points = forwardSlice.points.reversed().toMutableList()
                        edges = forwardSlice.edges.reversed().toMutableList()
                    } else {
                        points = mutableListOf(
                            Point3D(head.x + forward.x * clampedLead, head.y + forward.y * clampedLead, head.z),
                        )
                    }
                }
                val behindPath = Path(behind, behindEdges)
                val firstBehind = behindPath.points.firstOrNull()
                if (points.isEmpty()) {
                    points = behindPath.points.toMutableList()
                    edges = behindPath.segmentEdges.toMutableList()
                } else if (firstBehind != null) {
                    if (points.last().horizontalDistance(firstBehind) > 0) {
                        points += firstBehind
                        edges += null
                    }
                    for (index in 1 until behindPath.points.size) {
                        points += behindPath.points[index]
                        edges += behindPath.segmentEdges.getOrNull(index - 1)
                    }
                }
                val built = Path(points, edges)
                val tail = built.points.lastOrNull()
                if (!(built.length < needed) || tail == null) return built
                val back = backwardTangent(behindPath.points) ?: PlanDirection(-forward.x, -forward.y)
                val rest = needed - built.length
                val extended = Point3D(tail.x + back.x * rest, tail.y + back.y * rest, tail.z)
                return Path(built.points + extended, built.segmentEdges + listOf<TrackEdgeID?>(null))
            }

            private fun unitPlan(x: Double, y: Double): PlanDirection? {
                val size = sqrt(x * x + y * y)
                return if (size > 0) PlanDirection(x / size, y / size) else null
            }

            /** The way of the last 20 m of [points], toward the last one. */
            private fun backwardTangent(points: List<Point3D>): PlanDirection? {
                val path = Path(points)
                val tail = path.points.lastOrNull() ?: return null
                val span = 20.0 * METRE
                val from = path.sample(SwiftNumbers.max(0.0, path.length - span))?.point ?: return null
                return unitPlan(tail.x - from.x, tail.y - from.y)
            }
        }
    }

    /** One car of a formation, in world units (`CarSpec`). */
    data class CarSpec(
        val length: Double,
        val gap: Double = 0.0,
        /** From each end of the car in to its bogie's pivot; 0 samples at the car's ends. */
        val bogieInset: Double = 0.0,
    )

    /** A car's front, back and centre in scene metres (what `sceneGeometry(...)` returns). */
    data class SceneGeometry(val front: ScenePoint, val back: ScenePoint, val center: ScenePoint)

    /** One car's pose on its own track, in world units (`CarPose`). */
    data class CarPose(
        val carIndex: Int,
        /** The leading end of the car. */
        val front: Point3D,
        /** The trailing end of the car. */
        val back: Point3D,
        /** The front bogie on the rail; [front] when there is no inset. */
        val frontSample: Point3D,
        /** The back bogie on the rail; [back] when there is no inset. */
        val backSample: Point3D,
        val center: Point3D,
        /** From [back] toward [front], of length 1: yaw and pitch together. */
        val forward3D: Point3D,
        val headingX: Double,
        val headingY: Double,
        /** Rise over plan length, positive when climbing forward. */
        val grade: Double,
        val frontChainage: Double,
        val backChainage: Double,
        val frontEdge: TrackEdgeID?,
        val backEdge: TrackEdgeID?,
        /** Always 0: the car stands on its own track. */
        val appliedLateralOffset: Double,
        /** Whether it runs against its edge's direction; no side is changed for it. */
        val isReversed: Boolean,
    ) {
        /** The car in scene metres; the centre is worked out from the narrowed ends (`sceneGeometry(...)`). */
        fun sceneGeometry(originX: Double, originY: Double, railLiftMetres: Double): SceneGeometry {
            val sceneFront = ScenePoint.from(front, originX, originY, railLiftMetres)
            val sceneBack = ScenePoint.from(back, originX, originY, railLiftMetres)
            return SceneGeometry(
                front = sceneFront,
                back = sceneBack,
                center = ScenePoint(
                    x = (sceneFront.x + sceneBack.x) * 0.5f,
                    y = (sceneFront.y + sceneBack.y) * 0.5f,
                    z = (sceneFront.z + sceneBack.z) * 0.5f,
                ),
            )
        }
    }

    /** The poses of a whole formation (`FormationPose`): one source for drawing, the camera and picking. */
    data class FormationPose(val cars: List<CarPose>) {
        val headNose: Point3D
        val headHeadingX: Double
        val headHeadingY: Double
        val headGrade: Double
        val middle: Point3D
        val totalLength: Double
        val appliedLateralOffset: Double get() = 0.0

        init {
            val first = cars.firstOrNull()
            headNose = first?.front ?: Point3D(0.0, 0.0, 0.0)
            headHeadingX = first?.headingX ?: 1.0
            headHeadingY = first?.headingY ?: 0.0
            headGrade = first?.grade ?: 0.0
            if (first == null) {
                middle = Point3D(0.0, 0.0, 0.0)
                totalLength = 0.0
            } else {
                var sumX = 0.0
                var sumY = 0.0
                var sumZ = 0.0
                var span = 0.0
                var previousEnd = first.front
                for (car in cars) {
                    sumX += car.center.x
                    sumY += car.center.y
                    sumZ += car.center.z
                    span += previousEnd.distance3D(car.back)
                    previousEnd = car.back
                }
                val inv = 1.0 / cars.size.toDouble()
                middle = Point3D(sumX * inv, sumY * inv, sumZ * inv)
                totalLength = span
            }
        }
    }

    /**
     * Every car of a formation along [path], the front of car 0 at
     * [startChainage] and the rest behind it (`evaluate(path:cars:...)`).
     * [realLengthCap] shrinks a longer formation to it; without one,
     * [scaleToFitBound] does so when it is more than 10 m too long.
     */
    fun evaluate(
        path: Path,
        cars: List<CarSpec>,
        startChainage: Double = 0.0,
        realLengthCap: Double? = null,
        scaleToFitBound: Double? = null,
        isReversed: Boolean = false,
    ): FormationPose? {
        if (cars.isEmpty() || path.points.size < 2) return null
        var whole = 0.0
        for ((index, car) in cars.withIndex()) {
            whole += car.length + if (index < cars.size - 1) car.gap else 0.0
        }
        if (!(whole > 0)) return null

        val scale = if (realLengthCap != null) {
            if (whole > realLengthCap) realLengthCap / whole else 1.0
        } else if (scaleToFitBound != null) {
            val halfStandard = 10.0 * METRE
            if (whole > scaleToFitBound + halfStandard) scaleToFitBound / whole else 1.0
        } else {
            1.0
        }

        var cursor = startChainage
        val poses = ArrayList<CarPose>(cars.size)
        for ((index, spec) in cars.withIndex()) {
            val carLength = spec.length * scale
            val carGap = (if (index < cars.size - 1) spec.gap else 0.0) * scale
            val frontS = cursor
            val backS = cursor + carLength
            cursor = backS + carGap

            val inset = SwiftNumbers.max(0.0, SwiftNumbers.min(spec.bogieInset * scale, carLength * 0.45))
            val frontSample = path.sample(frontS + inset) ?: continue
            val backSample = path.sample(backS - inset) ?: continue

            val dx = frontSample.point.x - backSample.point.x
            val dy = frontSample.point.y - backSample.point.y
            val dz = frontSample.point.z - backSample.point.z
            val len3D = sqrt(dx * dx + dy * dy + dz * dz)
            if (!(len3D > 1e-6)) continue
            val forward = Point3D(dx / len3D, dy / len3D, dz / len3D)
            val horizLen = sqrt(dx * dx + dy * dy)
            val isPlanar = horizLen > 1e-6

            val center = frontSample.point.midpoint(backSample.point)
            val frontPoint: Point3D
            val backPoint: Point3D
            if (inset > 0) {
                val half = carLength * 0.5
                frontPoint = Point3D(center.x + forward.x * half, center.y + forward.y * half, center.z + forward.z * half)
                backPoint = Point3D(center.x - forward.x * half, center.y - forward.y * half, center.z - forward.z * half)
            } else {
                frontPoint = frontSample.point
                backPoint = backSample.point
            }

            poses += CarPose(
                carIndex = index,
                front = frontPoint,
                back = backPoint,
                frontSample = frontSample.point,
                backSample = backSample.point,
                center = center,
                forward3D = forward,
                headingX = if (isPlanar) dx / horizLen else 1.0,
                headingY = if (isPlanar) dy / horizLen else 0.0,
                grade = if (isPlanar) dz / horizLen else 0.0,
                frontChainage = frontS,
                backChainage = backS,
                frontEdge = frontSample.edge,
                backEdge = backSample.edge,
                appliedLateralOffset = 0.0,
                isReversed = isReversed,
            )
        }
        return if (poses.isEmpty()) null else FormationPose(poses)
    }

    /** [evaluate] for [count] cars of one length, the gap taken from the ends that couple (`evaluateUniform(...)`). */
    fun evaluateUniform(
        path: Path,
        count: Int,
        carLength: Double,
        gap: Double = 0.0,
        bogieInset: Double = 0.0,
        startChainage: Double = 0.0,
        isReversed: Boolean = false,
    ): FormationPose? {
        if (count <= 0 || !(carLength > 0)) return null
        val trim = SwiftNumbers.min(SwiftNumbers.max(gap, 0.0), carLength / 2) / 2
        val specs = List(count) { index ->
            val leadingTrim = if (index == 0) 0.0 else trim
            val trailingTrim = if (index == count - 1) 0.0 else trim
            CarSpec(
                length = carLength - leadingTrim - trailingTrim,
                gap = if (index < count - 1) 2 * trim else 0.0,
                bogieInset = bogieInset,
            )
        }
        return evaluate(path, specs, startChainage = startChainage, isReversed = isReversed)
    }

    // region Paths out of a world

    /** The part of `GameWorld` that [worldPath] reads: its network and its trains. */
    class World(
        val network: RailwayNetworkEngine.RailwayNetwork,
        val trains: List<Train> = emptyList(),
    ) {
        /** Where a train at [position] is and faces, or `null` off this world's track (`GameWorld.location(of:)`). */
        fun location(position: TrainCorePosition): TrackLocation? {
            if (!position.isWellFormed) return null
            val edge = network.edge(position.traversal.edge) ?: return null
            if (position.offset > edge.length) return null
            return network.geometry(edge.id)?.location(position.offset, position.traversal.direction.toInterlocking())
        }

        /** The traversals train [id] will enter after the one it is on, in order (`GameWorld.pathAhead(of:)`). */
        fun pathAhead(id: TrainID): List<TrackTraversal> {
            val train = trains.firstOrNull { it.id == id } ?: return emptyList()
            var arrival = train.position?.traversal ?: return emptyList()
            val path = mutableListOf<TrackTraversal>()
            for (edge in train.movement.remainingEdges) {
                val node = network.endNode(arrival) ?: break
                if (network.exits(at = node, arrivingBy = arrival.edge)?.contains(edge) != true) break
                arrival = network.traversalLeaving(edge = edge, node = node) ?: break
                path += arrival
            }
            return path
        }
    }

    /** A train's own track, both ways from its head (what `worldPath(...)` returns). */
    data class WorldPath(
        /** From the head going forward. */
        val ahead: List<Point3D>,
        val aheadEdges: List<TrackEdgeID?>,
        /** From the head going back. */
        val behind: List<Point3D>,
        val behindEdges: List<TrackEdgeID?>,
        val heading: PlanDirection,
        val isReversed: Boolean,
    )

    /**
     * The track [train] stands on and will take, read from [world]
     * (`worldPath(of:in:aheadReach:behindReach:)`): [aheadReach] on from the
     * head, and its length and [behindReach] back. `null` when it is not placed
     * on this world's track.
     */
    fun worldPath(train: Train, world: World, aheadReach: Long, behindReach: Long): WorldPath? {
        val position = train.position ?: return null
        val head = world.location(position) ?: return null
        val headTraversal = position.traversal
        val network = world.network

        val dx = head.direction.dx.toDouble()
        val dy = head.direction.dy.toDouble()
        val size = sqrt(dx * dx + dy * dy)
        val heading = if (size > 0) PlanDirection(dx / size, dy / size) else PlanDirection(1.0, 0.0)

        val ahead = Walk(Point3D(head.position))
        if (aheadReach > 0) {
            var traversal = headTraversal
            var start = position.offset
            var remaining = aheadReach
            val planned = world.pathAhead(train.id).iterator()
            while (remaining > 0) {
                val geometry = network.geometry(traversal.edge) ?: break
                val end = minOf(geometry.length, Math.addExact(start, remaining))
                ahead.add(geometry, traversal, start, end)
                remaining -= end - start
                if (remaining <= 0) break
                val ways = network.transitions(traversal)
                val wanted = if (planned.hasNext()) planned.next() else null
                traversal = ways.firstOrNull { it == wanted } ?: ways.firstOrNull() ?: break
                start = 0
            }
        }

        val behind = Walk(Point3D(head.position))
        var traversal = headTraversal
        var start = position.offset
        var remaining = Math.addExact(train.length, maxOf(0L, behindReach))
        val trail = train.trailEdges.iterator()
        while (remaining > 0) {
            val geometry = network.geometry(traversal.edge) ?: break
            val end = maxOf(0L, Math.subtractExact(start, remaining))
            behind.add(geometry, traversal, start, end)
            remaining -= start - end
            if (remaining <= 0) break
            val edge = network.edge(traversal.edge) ?: break
            val node = network.node(edge.start(traversal.direction)) ?: break
            val id = (if (trail.hasNext()) trail.next() else node.ends.firstOrNull { traversal.edge in it.exits }?.edge) ?: break
            val behindEdge = network.edge(id) ?: break
            traversal = behindEdge.traversalLeaving(node.id)?.reversed ?: break
            start = behindEdge.length
        }

        return WorldPath(
            ahead = ahead.points,
            aheadEdges = ahead.edges,
            behind = behind.points,
            behindEdges = behind.edges,
            heading = heading,
            isReversed = headTraversal.direction == TrackEdgeDirection.BACKWARD,
        )
    }

    /** The points walked so far and the edge of each step (`appendWalk(...)`'s two `inout` lists). */
    private class Walk(head: Point3D) {
        val points: MutableList<Point3D> = mutableListOf(head)
        val edges: MutableList<TrackEdgeID?> = mutableListOf()

        /** Goes along [traversal] from [from] to [to], both measured the way it travels; [to] may be the lesser. */
        fun add(geometry: TrackGeometry, traversal: TrackTraversal, from: Long, to: Long) {
            val isForward = traversal.direction == TrackEdgeDirection.FORWARD
            val a = if (isForward) from else geometry.length - from
            val b = if (isForward) to else geometry.length - to
            val distances = geometry.distances
            if (a < b) {
                for (index in distances.indices) {
                    if (distances[index] > a && distances[index] < b) add(geometry.points[index], traversal.edge)
                }
            } else {
                for (index in distances.indices.reversed()) {
                    if (distances[index] < a && distances[index] > b) add(geometry.points[index], traversal.edge)
                }
            }
            add(geometry.location(b).position, traversal.edge)
        }

        private fun add(coordinate: WorldCoordinate, edge: TrackEdgeID) {
            val next = Point3D(coordinate)
            if (points.last().horizontalDistance(next) > 0) {
                points += next
                edges += edge
            }
        }
    }

    // endregion

    // region Who draws a line's trains

    /** Which vehicles stand for a real line in a frame (`VehicleSource`): one only, so buying it never shows two trains. */
    enum class VehicleSource { BOUGHT_PLAYER, QUAD_PREVIEW, BACKGROUND_REAL }

    /** What makes one place on a real line's layout unique at a handoff (`OwnershipKey`). */
    data class OwnershipKey(val realLineID: String, val layoutVersion: Long, val chainageMetres: Long)

    /** Bought trains go before a preview, a preview before the background's (`activeSource(for:...)`). */
    fun activeSource(
        realLineID: String,
        boughtRealLines: Set<String>,
        quadPreviewLines: Set<String> = emptySet(),
    ): VehicleSource = when (realLineID) {
        in boughtRealLines -> VehicleSource.BOUGHT_PLAYER
        in quadPreviewLines -> VehicleSource.QUAD_PREVIEW
        else -> VehicleSource.BACKGROUND_REAL
    }

    // endregion
}
