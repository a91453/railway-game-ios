package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.Bounds
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Color
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Dir
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Mesh
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadBed
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadRiseResult
import io.github.a91453.railwaygame.Map3DRoadBedEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Surface
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vec3
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vertex
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2219 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadMarkings.swift`,
 * Decisions 355 / 429 / 445 / 447 / 596 / 732 / 802 / 846 / 918 / 920 / 921 / 923 / 949 / 1392 / 2288 / 2313):
 * junction discovery, roundabout detection, divided-road cluster consolidation, crosswalks,
 * stop lines, lane arrows, scooter/turn boxes, kerbs, painted walkways, give-way triangles,
 * overlap caps, one-way broken lane dashes, street stops, and street-name signs.
 *
 * Pure deterministic JVM 17 rules only — no `HashMap`/`HashSet`, no wall-clock or UUID APIs.
 */
internal object Map3DRoadMarkingsEngine {
    // region Constants (locked against Map3DRoadMarkings.swift)

    const val CROSSWALK_DEPTH: Double = 3.6
    const val KERB_GAP: Double = 3.0
    const val STOP_GAP: Double = 2.0
    const val STOP_DEPTH: Double = 0.4
    const val CROSSWALK_PITCH: Double = 0.8

    /** Decision 2351: as deep as two rows of scooters with the stop line behind it, on the arms the queue has one on. */
    const val SCOOTER_BOX_DEPTH: Double = 4.0
    const val SCOOTER_BOX_FRONT: Double = 0.2
    const val SCOOTER_BOX_SIDE: Double = 0.15

    const val TURN_BOX_HALF: Double = 4.0
    const val TURN_BOX_DEPTH: Double = 2.0
    const val TURN_BOX_WIDTH: Double = 3.0
    const val TURN_BOX_GAP: Double = 0.5

    const val KERB_WIDTH: Double = 0.1
    const val KERB_INSET: Double = 0.15
    const val RED_NEAR_JUNCTION: Double = 10.0

    const val ARROW_LENGTH: Double = 5.0
    const val ARROW_WIDTH: Double = 1.7
    const val ARROW_GAP: Double = 3.0

    const val WALK_GAP: Double = 0.4
    const val APPROACH_CHORD: Double = 12.0
    const val LANE_STOP_CLEAR: Double = 1.0

    const val WALKWAY_BAND: Double = 1.2
    const val WALKWAY_LINE: Double = 0.1
    const val WALKWAY_INSET: Double = 0.05
    const val KERB_PIECE: Double = 64.0

    const val RING_SAME: Double = 5.0
    const val RING_APPROACH: Double = 60.0
    const val RING_RADII_MIN: Double = 5.0
    const val RING_RADII_MAX: Double = 60.0
    const val RING_REACH: Double = 16.0
    const val RING_SAMPLES: Int = 12
    const val RING_FOUND: Int = 10

    const val SEGMENTS_SIDE: Double = 32.0
    const val LANE_LINE_WIDTH: Double = 0.1

    /** Decision 2313: how much of a lane a road may be short of its last one and still have it. */
    const val LANE_SHORTFALL: Double = 0.15
    const val LINK_REACH: Double = 35.0
    const val CAP_RADIUS: Double = 40.0

    const val STREET_NAME_BACK: Double = 1.2
    const val STREET_NAME_OUT: Double = 1.0
    const val STREET_NAME_APART: Double = 40.0

    const val GIVE_WAY_WIDTH: Double = 0.5
    const val GIVE_WAY_LENGTH: Double = 0.6
    const val GIVE_WAY_GAP_ACROSS: Double = 0.4
    const val GIVE_WAY_GAP: Double = 0.3
    const val GIVE_WAY_INSET: Double = 0.3

    // Builder constants
    const val JUNCTION_CAP_LIFT: Float = 0.2775f
    const val CENTRE_LINE_LIFT: Float = 0.280f
    const val PROP_RISE: Float = 0.3f

    val PAINT: UInt = Color.PAINT
    val KERB_RED: UInt = Color.BARRIER_RED
    val WALKWAY_GREEN: UInt = Color.WALKWAY_GREEN

    const val FINNISH_SHELTER_PAVEMENT: Double = 2.5
    const val FINNISH_SHELTER_BACK: Double = 1.0
    const val FINNISH_SHELTER_AHEAD: Double = 2.2
    const val STOP_CLEAR_OF_JUNCTIONS: Double = 30.0
    const val POST_BOX_SHARE: Float = 0.3f

    val VENDING_COLOURS: List<UInt> = listOf(0xECEDEAu, 0xC8433Fu, 0x3F6FA8u, 0xE8DDBFu).map { Color.paleCity(Color.rgb(it)) }

    const val STREET_NAME_PLATE_HEIGHT: Float = 0.3f
    const val STREET_NAME_PLATE_DEPTH: Float = 0.03f
    const val STREET_NAME_PLATE_FOOT: Float = 2.3f
    const val STREET_NAME_PLATE_LONGEST: Float = 1.4f
    const val STREET_NAME_PLATE_SHORTEST: Float = 0.5f
    const val STREET_NAME_LETTERS: Float = 0.2f
    const val STREET_NAME_EDGE: Float = 0.02f
    const val STREET_NAME_MARGIN: Float = 0.06f

    const val SIGNAL_GROUPS: Int = 4
    const val BOARD_GLYPHS_GRID: Int = 16
    const val BICYCLE_PUBLIC_SHARE: Float = 0.4f
    const val BICYCLE_ROW_PAVEMENT: Double = 2.5
    const val BICYCLE_RACK_AHEAD: Double = 6.2
    const val BICYCLE_RACK_FROM_BACK: Double = 1.0
    const val BICYCLE_BESIDE_HOOP: Double = 0.3

    // endregion

    // region Types

    enum class SignalRoad { MAIN, CROSS }

    enum class BicycleUnit { BICYCLE, PUBLIC_BIKE }

    data class ParkedBicycle(val unit: BicycleUnit, val ahead: Double, val fromBack: Double, val across: Boolean)

    sealed interface Kind {
        data object Crosswalk : Kind
        data object StopLine : Kind
        data class Arrow(val left: Boolean, val mirrored: Boolean = false) : Kind
        data class ScooterBox(val turn: Boolean) : Kind
        data class Kerb(val red: Boolean) : Kind
        data class WalkwayMark(val line: Boolean) : Kind
        data object GiveWay : Kind
    }

    enum class Walkway { PAVEMENT, PAINTED, SHARED, NONE }

    data class ClosedRangeDouble(val lowerBound: Double, val upperBound: Double) {
        fun contains(value: Double): Boolean = value >= lowerBound && value <= upperBound
    }

    data class Mark(
        val kind: Kind,
        val centre: Point,
        val along: Point,
        val length: Double,
        val width: Double,
        val onDeck: Boolean = false,
        val anchor: Point? = null,
    )

    data class Signal(val foot: Point, val along: Point, val road: SignalRoad, val group: Int)

    data class StreetName(val foot: Point, val along: Point, val name: String)

    data class CrossingSign(val foot: Point, val along: Point)

    data class Walk(val foot: Point, val facing: Point, val road: SignalRoad, val group: Int)

    /** Where an approach's traffic stops for its signal, the way it goes, and its road's class, which the scooter box goes by. */
    data class Stop(val point: Point, val along: Point, val road: SignalRoad, val group: Int, val kind: RoadKind)

    data class Crossing(val centre: Point, val out: Point, val half: Double, val road: SignalRoad, val group: Int)

    data class Ring(val centre: Point, val radius: Double)

    sealed interface Layout {
        data object Signals : Layout
        data class RingLayout(val along: Set<Int>) : Layout
        data object Bare : Layout
    }

    data class JunctionCap(val centre: Point, val ring: List<Point>, val kind: RoadKind)

    data class PlaceResult(val point: Point, val out: Point)

    data class Arm(
        val road: Int,
        val kind: RoadKind,
        val onDeck: Boolean = false,
        val points: List<Point>,
        val at: Double,
        val forward: Boolean,
        val oneway: Boolean = false,
        val name: String? = null,
    ) {
        val half: Double get() = kind.width(ramp = false).toDouble() / 2.0

        val length: Double
            get() {
                var sum = 0.0
                for (i in 0 until points.size - 1) sum += distance(points[i], points[i + 1])
                return sum
            }

        fun place(d: Double): PlaceResult? {
            var left = d
            for (i in 0 until points.size - 1) {
                val a = points[i]
                val b = points[i + 1]
                val segLen = distance(a, b)
                if (!(segLen > 1e-6)) continue
                val out = Point((b.x - a.x) / segLen, (b.z - a.z) / segLen)
                if (left <= segLen) return PlaceResult(Point(a.x + out.x * left, a.z + out.z * left), out)
                left -= segLen
            }
            return null
        }

        fun point(at: Double): Point {
            var left = SwiftMath.max(0.0, at)
            for (i in 0 until points.size - 1) {
                val a = points[i]
                val b = points[i + 1]
                val segLen = distance(a, b)
                if (!(segLen > 1e-6)) continue
                if (left <= segLen) {
                    val t = left / segLen
                    return Point(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
                }
                left -= segLen
            }
            return points.lastOrNull() ?: Point(0.0, 0.0)
        }

        fun heading(at: Double, chord: Double = APPROACH_CHORD): Point? {
            val total = length
            if (!(total > 1e-6)) return null
            val span = SwiftMath.min(chord, total)
            val from = SwiftMath.min(SwiftMath.max(0.0, at - span / 2.0), total - span)
            val a = point(from)
            val b = point(from + span)
            val dx = b.x - a.x
            val dz = b.z - a.z
            val run = sqrt(dx * dx + dz * dz)
            if (!(run > 1e-6)) return place(SwiftMath.min(SwiftMath.max(0.0, at), total))?.out
            return Point(dx / run, dz / run)
        }
    }

    class Segments(private val roads: List<Road>) {
        private var squares: LinkedHashMap<Long, MutableList<Pair<Point, Point>>>? = null

        private fun square(column: Int, row: Int): Long =
            (column.toLong() shl 32) xor (row.toLong() and 0xFFFF_FFFFL)

        fun near(p: Point, within: Double): Boolean {
            if (squares == null) {
                val made = LinkedHashMap<Long, MutableList<Pair<Point, Point>>>()
                for (road in roads) {
                    if (road.points.size < 2) continue
                    for (i in 0 until road.points.size - 1) {
                        val a = road.points[i]
                        val b = road.points[i + 1]
                        val colMin = SwiftMath.floorInt(SwiftMath.min(a.x, b.x) / SEGMENTS_SIDE)
                        val colMax = SwiftMath.floorInt(SwiftMath.max(a.x, b.x) / SEGMENTS_SIDE)
                        val rowMin = SwiftMath.floorInt(SwiftMath.min(a.z, b.z) / SEGMENTS_SIDE)
                        val rowMax = SwiftMath.floorInt(SwiftMath.max(a.z, b.z) / SEGMENTS_SIDE)
                        val colCount = colMax - colMin + 1
                        val rowCount = rowMax - rowMin + 1
                        if (colCount * rowCount > 400) continue
                        for (column in colMin..colMax) {
                            for (row in rowMin..rowMax) {
                                made.getOrPut(square(column, row)) { mutableListOf() }.add(a to b)
                            }
                        }
                    }
                }
                squares = made
            }
            val map = squares ?: return false
            val colMin = SwiftMath.floorInt((p.x - within) / SEGMENTS_SIDE)
            val colMax = SwiftMath.floorInt((p.x + within) / SEGMENTS_SIDE)
            val rowMin = SwiftMath.floorInt((p.z - within) / SEGMENTS_SIDE)
            val rowMax = SwiftMath.floorInt((p.z + within) / SEGMENTS_SIDE)
            for (column in colMin..colMax) {
                for (row in rowMin..rowMax) {
                    for ((a, b) in map[square(column, row)].orEmpty()) {
                        if (distanceToSegment(p, a, b) <= within) return true
                    }
                }
            }
            return false
        }
    }

    data class CircleResult(val centre: Point, val radius: Double)

    data class FoundJunction(val point: Point, val arms: List<Arm>)

    class RoadMarkings(
        val region: StreetRegion = StreetRegion.TAIWAN,
        val marks: MutableList<Mark> = mutableListOf(),
        val signals: MutableList<Signal> = mutableListOf(),
        val walks: MutableList<Walk> = mutableListOf(),
        val stops: MutableList<Stop> = mutableListOf(),
        val crossings: MutableList<Crossing> = mutableListOf(),
        val crossingSigns: MutableList<CrossingSign> = mutableListOf(),
        val giveWaySigns: MutableList<CrossingSign> = mutableListOf(),
        val streetNames: MutableList<StreetName> = mutableListOf(),
        val junctions: MutableList<Point> = mutableListOf(),
        val roundabouts: MutableList<Ring> = mutableListOf(),
        val cuts: MutableMap<Int, MutableList<ClosedRangeDouble>> = LinkedHashMap(),
        val kerbCuts: MutableMap<Int, MutableList<ClosedRangeDouble>> = LinkedHashMap(),
        val caps: MutableList<JunctionCap> = mutableListOf(),
        val laneCuts: MutableMap<Int, MutableList<ClosedRangeDouble>> = LinkedHashMap(),
    ) {
        fun centreLines(of: Road, number: Int): List<List<Point>> =
            pieces(of, cuts[number].orEmpty())

        fun laneLinePieces(of: Road, number: Int): List<List<Point>> =
            pieces(of, cuts[number].orEmpty() + laneCuts[number].orEmpty())
    }

    // endregion

    // region Static rules & geometric helpers

    fun hasCentreLine(road: Road): Boolean =
        !road.isRamp && (road.kind == RoadKind.TRUNK || road.kind == RoadKind.PRIMARY ||
            road.kind == RoadKind.SECONDARY || road.kind == RoadKind.TERTIARY)

    fun walkway(road: Road): Walkway {
        if (road.isRamp || road.bridgeLevel != 0) return Walkway.NONE
        return when (road.kind) {
            RoadKind.TRUNK, RoadKind.PRIMARY, RoadKind.SECONDARY, RoadKind.TERTIARY -> Walkway.PAVEMENT
            RoadKind.MINOR -> Walkway.PAINTED
            RoadKind.SERVICE -> Walkway.SHARED
            RoadKind.MOTORWAY -> Walkway.NONE
        }
    }

    fun walkwaySide(way: Point): Double = if (way.x * 0.94 - way.z * 0.34 >= 0.0) 1.0 else -1.0

    fun walkwaySide(road: Road): Double {
        val first = road.points.firstOrNull() ?: return 1.0
        val last = road.points.lastOrNull() ?: return 1.0
        var dx = last.x - first.x
        var dz = last.z - first.z
        if (sqrt(dx * dx + dz * dz) < 1.0) {
            for (i in 0 until road.points.size - 1) {
                val a = road.points[i]
                val b = road.points[i + 1]
                if (distance(a, b) > 0.01) {
                    dx = b.x - a.x
                    dz = b.z - a.z
                    break
                }
            }
        }
        return walkwaySide(Point(dx, dz))
    }

    fun kerbed(road: Road): Boolean = hasCentreLine(road) && road.bridgeLevel == 0

    fun ringSlack(ring: Ring): Double = SwiftMath.max(3.0, ring.radius / 4.0)

    fun layout(at: Point, arms: List<Arm>, rings: List<Ring>): Layout {
        var approach = false
        for (ring in rings) {
            val off = distance(at, ring.centre) - ring.radius
            val slack = ringSlack(ring)
            if (abs(off) <= slack) {
                val along = LinkedHashSet<Int>()
                for (index in arms.indices) {
                    val out = arms[index].place(SwiftMath.min(6.0, arms[index].length))?.point ?: continue
                    if (abs(distance(out, ring.centre) - ring.radius) <= slack) along.add(index)
                }
                return Layout.RingLayout(along)
            }
            if (off > 0.0 && off <= RING_APPROACH) approach = true
        }
        return if (approach) Layout.Bare else Layout.Signals
    }

    fun circle(a: Point, b: Point, c: Point): CircleResult? {
        val bx = b.x - a.x
        val bz = b.z - a.z
        val cx = c.x - a.x
        val cz = c.z - a.z
        val d = 2.0 * (bx * cz - bz * cx)
        if (!(abs(d) > 1e-6)) return null
        val b2 = bx * bx + bz * bz
        val c2 = cx * cx + cz * cz
        val ux = (cz * b2 - bz * c2) / d
        val uz = (bx * c2 - cx * b2) / d
        return CircleResult(Point(a.x + ux, a.z + uz), sqrt(ux * ux + uz * uz))
    }

    fun fit(points: List<Point>): CircleResult? {
        if (points.size < 3) return null
        val origin = points[0]
        val m = Array(3) { DoubleArray(3) }
        val v = DoubleArray(3)
        for (p in points) {
            val x = p.x - origin.x
            val z = p.z - origin.z
            val row = doubleArrayOf(x, z, 1.0)
            val r = -(x * x + z * z)
            for (a in 0 until 3) {
                v[a] += row[a] * r
                for (b in 0 until 3) m[a][b] += row[a] * row[b]
            }
        }
        fun det(mat: Array<DoubleArray>): Double =
            mat[0][0] * (mat[1][1] * mat[2][2] - mat[1][2] * mat[2][1]) -
                mat[0][1] * (mat[1][0] * mat[2][2] - mat[1][2] * mat[2][0]) +
                mat[0][2] * (mat[1][0] * mat[2][1] - mat[1][1] * mat[2][0])
        val d = det(m)
        if (!(abs(d) > 1e-9)) return null
        val solved = DoubleArray(3)
        for (column in 0 until 3) {
            val replaced = Array(3) { r -> m[r].copyOf() }
            for (row in 0 until 3) replaced[row][column] = v[row]
            solved[column] = det(replaced) / d
        }
        val cx = -solved[0] / 2.0
        val cz = -solved[1] / 2.0
        val squared = cx * cx + cz * cz - solved[2]
        if (!(squared > 0.0)) return null
        return CircleResult(Point(origin.x + cx, origin.z + cz), sqrt(squared))
    }

    fun ring(at: Point, arms: List<Arm>, near: (Point, Double) -> Boolean): Ring? {
        val circles = arms.map { arm ->
            val reach = SwiftMath.min(RING_REACH, arm.length)
            if (reach < 6.0) return@map null
            val middle = arm.place(reach / 2.0)?.point ?: return@map null
            val end = arm.place(reach)?.point ?: return@map null
            val c = circle(at, middle, end) ?: return@map null
            if (c.radius >= RING_RADII_MIN && c.radius <= RING_RADII_MAX) c else null
        }
        for (i in arms.indices) {
            val a = circles[i] ?: continue
            for (j in (i + 1) until arms.size) {
                val b = circles[j] ?: continue
                val larger = SwiftMath.max(a.radius, b.radius)
                if (!(distance(a.centre, b.centre) <= 2.0 + 0.25 * larger && abs(a.radius - b.radius) <= 0.3 * larger)) continue
                val samples = mutableListOf(at)
                for (arm in listOf(arms[i], arms[j])) {
                    val reach = SwiftMath.min(RING_REACH, arm.length)
                    var d = 2.0
                    while (d <= reach) {
                        arm.place(d)?.point?.let(samples::add)
                        d += 2.0
                    }
                }
                val fitted = fit(samples) ?: continue
                if (!(fitted.radius >= RING_RADII_MIN && fitted.radius <= RING_RADII_MAX)) continue
                val reach = SwiftMath.max(3.0, fitted.radius / 5.0)
                var foundCount = 0
                for (index in 0 until RING_SAMPLES) {
                    val angle = index.toDouble() / RING_SAMPLES.toDouble() * 2.0 * Math.PI
                    val pt = Point(fitted.centre.x + SwiftMath.cos(angle) * fitted.radius, fitted.centre.z + SwiftMath.sin(angle) * fitted.radius)
                    if (near(pt, reach)) foundCount += 1
                }
                if (foundCount < RING_FOUND) continue
                return Ring(fitted.centre, fitted.radius)
            }
        }
        return null
    }

    fun distanceToSegment(p: Point, a: Point, b: Point): Double {
        val dx = b.x - a.x
        val dz = b.z - a.z
        val length = dx * dx + dz * dz
        val t = if (length > 1e-12) SwiftMath.min(1.0, SwiftMath.max(0.0, ((p.x - a.x) * dx + (p.z - a.z) * dz) / length)) else 0.0
        return distance(p, Point(a.x + dx * t, a.z + dz * t))
    }

    fun laneDashAndGap(region: StreetRegion): Pair<Double, Double> =
        if (region == StreetRegion.JAPAN) 5.0 to 5.0 else 4.0 to 6.0

    fun lanes(oneWayWidth: Double): Int = maxOf(1, minOf(3, (oneWayWidth / 3.2).toInt()))

    /** The lanes of a one-way road: how many, and how wide each is, metres. */
    data class Lanes(val count: Int, val width: Double)

    /** Exact port of `lanes(oneWayWidth:region:kind:)` (decision 2313): the region's lane width, or the road's share where that is less. */
    fun lanes(oneWayWidth: Double, region: StreetRegion, kind: RoadKind): Lanes {
        val lane = region.laneWidth(kind).toDouble()
        val count = maxOf(1, minOf(3, (oneWayWidth / lane + LANE_SHORTFALL).toInt()))
        return Lanes(count, SwiftMath.min(lane, oneWayWidth / count.toDouble()))
    }

    /** Decision 2313: with its [kind], lanes as wide as the region's; without, one each 3.2 m, sharing the whole width. */
    fun laneLines(
        along: List<Point>,
        width: Double,
        region: StreetRegion = StreetRegion.TAIWAN,
        kind: RoadKind? = null,
    ): List<List<Point>> {
        val (laneDash, laneGap) = laneDashAndGap(region)
        val (laneCount, laneWidth) = if (kind != null) {
            lanes(width, region, kind)
        } else {
            val plain = lanes(width)
            Lanes(plain, width / plain.toDouble())
        }
        val period = laneDash + laneGap
        if (laneCount <= 1 || along.size < 2) return emptyList()
        val dashes = mutableListOf<List<Point>>()
        for (i in 0 until along.size - 1) {
            val a = along[i]
            val b = along[i + 1]
            val length = distance(a, b)
            if (!(length > 1e-6)) continue
            val alongX = (b.x - a.x) / length
            val alongZ = (b.z - a.z) / length
            val leftX = alongZ
            val leftZ = -alongX
            val start = a.x * alongX + a.z * alongZ
            val end = start + length
            for (line in 1 until laneCount) {
                val offset = (line.toDouble() - laneCount.toDouble() / 2.0) * laneWidth
                val across = a.x * leftX + a.z * leftZ + offset
                fun pt(s: Double): Point = Point(leftX * across + alongX * s, leftZ * across + alongZ * s)
                var on = StrictMath.floor(start / period) * period
                while (on < end) {
                    val from = SwiftMath.max(on, start)
                    val to = SwiftMath.min(on + laneDash, end)
                    if (to - from > 1e-6) dashes.add(listOf(pt(from), pt(to)))
                    on += period
                }
            }
        }
        return dashes
    }

    fun link(arm: Arm, to: List<Point>): Double? {
        val start = arm.points.firstOrNull() ?: return null
        var walked = 0.0
        for (i in 0 until arm.points.size - 1) {
            if (walked > LINK_REACH) return null
            val a = arm.points[i]
            val b = arm.points[i + 1]
            val length = distance(a, b)
            for (p in to) {
                if (!(distance(p, start) > 1.0 && distanceToSegment(p, a, b) < 1.0)) continue
                val t = if (length > 1e-9) ((p.x - a.x) * (b.x - a.x) + (p.z - a.z) * (b.z - a.z)) / (length * length) else 0.0
                val at = walked + SwiftMath.max(0.0, SwiftMath.min(1.0, t)) * length
                if (at <= LINK_REACH) return at
            }
            walked += length
        }
        return null
    }

    fun clusters(found: List<FoundJunction>, layouts: List<Layout>): List<List<Int>> {
        val parent = IntArray(found.size) { it }
        fun root(start: Int): Int {
            var i = start
            while (parent[i] != i) {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        fun square(p: Point): Pair<Int, Int> = SwiftMath.floorInt(p.x / LINK_REACH) to SwiftMath.floorInt(p.z / LINK_REACH)
        val squares = LinkedHashMap<Long, MutableList<Int>>()
        for ((index, junction) in found.withIndex()) {
            if (layouts[index] != Layout.Signals) continue
            val (column, row) = square(junction.point)
            val key = (column.toLong() shl 32) xor (row.toLong() and 0xFFFF_FFFFL)
            squares.getOrPut(key) { mutableListOf() }.add(index)
        }
        val divided = found.map { j -> j.arms.any { it.oneway } }
        for ((index, junction) in found.withIndex()) {
            if (layouts[index] != Layout.Signals) continue
            val (column, row) = square(junction.point)
            val near = mutableListOf<Int>()
            for (c in (column - 1)..(column + 1)) {
                for (r in (row - 1)..(row + 1)) {
                    val key = (c.toLong() shl 32) xor (r.toLong() and 0xFFFF_FFFFL)
                    squares[key]?.let(near::addAll)
                }
            }
            near.removeAll { it == index || !(divided[it] || divided[index]) }
            if (near.isEmpty()) continue
            val points = near.map { found[it].point }
            for (arm in junction.arms) {
                if (link(arm, points) == null) continue
                val start = arm.points.firstOrNull() ?: continue
                for (k in near.indices) {
                    val other = near[k]
                    val p = points[k]
                    if (distance(p, start) > 1.0 && link(arm, listOf(p)) != null) {
                        parent[root(other)] = root(index)
                    }
                }
            }
        }
        val groups = LinkedHashMap<Int, MutableList<Int>>()
        val order = mutableListOf<Int>()
        for (index in found.indices) {
            val r = root(index)
            if (groups[r] == null) order.add(r)
            groups.getOrPut(r) { mutableListOf() }.add(index)
        }
        return order.mapNotNull { groups[it] }
    }

    fun laneCutReach(arm: Arm, reach: Double, region: StreetRegion): Double {
        val (dash, gap) = laneDashAndGap(region)
        val period = dash + gap
        var walked = 0.0
        for (i in 0 until arm.points.size - 1) {
            val a = arm.points[i]
            val b = arm.points[i + 1]
            val length = distance(a, b)
            if (!(length > 1e-6)) continue
            if (reach > walked + length) {
                walked += length
                continue
            }
            val p = if (arm.forward) a else b
            val q = if (arm.forward) b else a
            val ux = (q.x - p.x) / length
            val uz = (q.z - p.z) / length
            val t = (reach - walked) / length
            val s = (a.x + (b.x - a.x) * t) * ux + (a.z + (b.z - a.z) * t) * uz
            val phase = s - StrictMath.floor(s / period) * period
            if (!(phase > 1e-9 && phase < dash)) return reach
            return SwiftMath.min(walked + length, reach + if (arm.forward) dash - phase else phase)
        }
        return reach
    }

    fun capReach(index: Int, arms: List<Arm>, outs: List<Point>): Double {
        var reach = 0.0
        for ((other, crossing) in arms.withIndex()) {
            if (other == index || dot(outs[index], outs[other]) < -0.9) continue
            val sine = SwiftMath.max(0.5, abs(outs[index].x * outs[other].z - outs[index].z * outs[other].x))
            reach = SwiftMath.max(reach, (crossing.half + arms[index].half * abs(dot(outs[index], outs[other]))) / sine)
        }
        return SwiftMath.min(reach, arms[index].length)
    }

    fun cap(centre: Point, arms: List<Arm>, outs: List<Point>): JunctionCap? {
        if (arms.size < 3 || outs.size != arms.size) return null
        val order = arms.indices.sortedWith { a, b ->
            val aa = SwiftMath.atan2(outs[a].z, outs[a].x)
            val ab = SwiftMath.atan2(outs[b].z, outs[b].x)
            if (aa < ab) -1 else if (aa > ab) 1 else 0
        }
        val ring = mutableListOf<Point>()
        fun addPt(p: Point) {
            if (ring.isNotEmpty() && distance(ring[ring.size - 1], p) < 0.01) return
            ring.add(p)
        }
        val reaches = DoubleArray(arms.size) { capReach(it, arms, outs) }
        if (reaches.none { it > 0.01 }) return null
        for ((place, index) in order.withIndex()) {
            val arm = arms[index]
            val out = outs[index]
            val normal = Point(-out.z, out.x)
            val start = arm.points.firstOrNull() ?: centre
            val reach = reaches[index]
            val half = arm.half
            val mouth = Point(start.x + out.x * reach, start.z + out.z * reach)
            addPt(Point(mouth.x - normal.x * half, mouth.z - normal.z * half))
            addPt(Point(mouth.x + normal.x * half, mouth.z + normal.z * half))
            val next = order[(place + 1) % order.size]
            val other = outs[next]
            var gap = SwiftMath.atan2(other.z, other.x) - SwiftMath.atan2(out.z, out.x)
            if (gap <= 0.0) gap += 2.0 * Math.PI
            if (!(gap >= 35.0 * Math.PI / 180.0 && gap <= 170.0 * Math.PI / 180.0)) continue
            val otherNormal = Point(-other.z, other.x)
            val otherStart = arms[next].points.firstOrNull() ?: centre
            val edge = Point(start.x + normal.x * half, start.z + normal.z * half)
            val otherEdge = Point(otherStart.x - otherNormal.x * arms[next].half, otherStart.z - otherNormal.z * arms[next].half)
            val det = out.x * (-other.z) - out.z * (-other.x)
            if (!(abs(det) > 1e-6)) continue
            val dx = otherEdge.x - edge.x
            val dz = otherEdge.z - edge.z
            val t = (dx * (-other.z) - dz * (-other.x)) / det
            val s = (out.x * dz - out.z * dx) / det
            if (!(t >= -0.01 && t <= reach + 0.01 && s >= -0.01 && s <= reaches[next] + 0.01)) continue
            addPt(Point(edge.x + out.x * t, edge.z + out.z * t))
        }
        if (ring.size > 1 && distance(ring[0], ring[ring.size - 1]) < 0.01) ring.removeAt(ring.size - 1)
        if (ring.size < 3 || !ring.all { distance(it, centre) <= CAP_RADIUS }) return null
        for (i in ring.indices) {
            val a = ring[i]
            val b = ring[(i + 1) % ring.size]
            val turn = (a.x - centre.x) * (b.z - centre.z) - (a.z - centre.z) * (b.x - centre.x)
            if (!(turn > -1e-6)) return null
        }
        var main = 0
        for (i in 1 until arms.size) {
            if (arms[i].half > arms[main].half) main = i
        }
        return JunctionCap(centre, ring, arms[main].kind)
    }

    fun pieces(road: Road, leaving: List<ClosedRangeDouble>): List<List<Point>> {
        if (leaving.isEmpty()) return listOf(road.points)
        val result = mutableListOf<List<Point>>()
        var piece = mutableListOf<Point>()
        fun isCut(d: Double): Boolean = leaving.any { it.contains(d) }
        var travelled = 0.0
        for (i in 0 until road.points.size - 1) {
            val a = road.points[i]
            val b = road.points[i + 1]
            val length = distance(a, b)
            val stops = mutableListOf(0.0, length)
            for (range in leaving) {
                for (edge in listOf(range.lowerBound, range.upperBound)) {
                    if (edge > travelled && edge < travelled + length) stops.add(edge - travelled)
                }
            }
            stops.sort()
            for (k in 0 until stops.size - 1) {
                val from = stops[k]
                val to = stops[k + 1]
                if (!(to - from > 1e-6)) continue
                fun pt(d: Double): Point {
                    val t = if (length > 0.0) d / length else 0.0
                    return Point(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
                }
                if (isCut(travelled + (from + to) / 2.0)) {
                    if (piece.size >= 2) result.add(piece)
                    piece = mutableListOf()
                } else {
                    if (piece.isEmpty()) piece.add(pt(from))
                    piece.add(pt(to))
                }
            }
            travelled += length
        }
        if (piece.size >= 2) result.add(piece)
        return result
    }

    fun key(point: Point): Long =
        (SwiftMath.roundHalfAwayLong(point.x * 2.0) shl 32) xor
            (SwiftMath.roundHalfAwayLong(point.z * 2.0) and 0xFFFF_FFFFL)

    fun distance(a: Point, b: Point): Double =
        sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))

    fun dot(a: Point, b: Point): Double = a.x * b.x + a.z * b.z

    fun inside(p: Point, bounds: Bounds): Boolean = SwiftMath.inside(p, bounds)

    fun signalGroup(at: Point): Int {
        val r = SwiftMath.map3DRandom(
            SwiftMath.roundHalfAwayLong(at.x).toInt(),
            SwiftMath.roundHalfAwayLong(at.z).toInt(),
            salt = 429,
        )
        return minOf(SIGNAL_GROUPS - 1, (r * SIGNAL_GROUPS.toFloat()).toInt())
    }

    fun pedestrianGroup(junction: Int, road: SignalRoad): Int =
        junction + if (road == SignalRoad.CROSS) SIGNAL_GROUPS else 0

    fun junctionAsphalt(kind: RoadKind): UInt = Color.shaded(kind.roadColor(), 0.96f)

    fun stopSpacing(kind: RoadKind): Double? = when (kind) {
        RoadKind.TRUNK, RoadKind.PRIMARY, RoadKind.SECONDARY -> 420.0
        RoadKind.TERTIARY -> 260.0
        RoadKind.MOTORWAY, RoadKind.MINOR, RoadKind.SERVICE -> null
    }

    fun parkedBicycles(pavement: Double, region: StreetRegion, randomAny: Float, randomKind: Float, randomCount: Float): List<ParkedBicycle> {
        if (!(randomAny < region.stopRackShare && pavement >= BICYCLE_ROW_PAVEMENT)) return emptyList()
        val load = if (region.hasPublicBicycles && randomKind < BICYCLE_PUBLIC_SHARE) {
            List(3) { BicycleUnit.PUBLIC_BIKE }
        } else {
            List(if (randomCount < 0.5f) 2 else 3) { BicycleUnit.BICYCLE }
        }
        val hoops = doubleArrayOf(-1.0, 0.0, 1.0)
        val count = minOf(load.size, hoops.size)
        return (0 until count).map { i ->
            ParkedBicycle(load[i], BICYCLE_RACK_AHEAD + hoops[i] + BICYCLE_BESIDE_HOOP, BICYCLE_RACK_FROM_BACK, across = true)
        }
    }

    // endregion

    // region RoadMarkings construction (Map3DRoadMarkings.init)

    private class PointBucket(val point: Point, val entries: MutableList<Pair<Int, Int>> = mutableListOf())

    private fun pointsOf(roads: List<Road>, including: (Road) -> Boolean): LinkedHashMap<Long, PointBucket> {
        val at = LinkedHashMap<Long, PointBucket>()
        for ((number, road) in roads.withIndex()) {
            if (!including(road) || road.points.size < 2) continue
            val seen = LinkedHashSet<Long>()
            for ((index, point) in road.points.withIndex()) {
                val k = key(point)
                if (!seen.add(k)) continue
                at.getOrPut(k) { PointBucket(point) }.entries.add(number to index)
            }
        }
        return at
    }

    fun build(
        roads: List<Road>,
        origin: Point = Point(0.0, 0.0),
        region: StreetRegion = StreetRegion.TAIWAN,
        joining: Boolean = true,
    ): RoadMarkings {
        val result = RoadMarkings(region = region)
        // Decision 2288: only roads on the ground make a junction or are an arm of one.
        val at = pointsOf(roads) { hasCentreLine(it) && it.bridgeLevel == 0 }
        val alongMap = LinkedHashMap<Int, List<Double>>()
        fun lengths(roadIndex: Int): List<Double> {
            alongMap[roadIndex]?.let { return it }
            val pts = roads[roadIndex].points
            val sums = ArrayList<Double>(pts.size)
            sums.add(0.0)
            for (i in 0 until pts.size - 1) sums.add(sums[sums.size - 1] + distance(pts[i], pts[i + 1]))
            alongMap[roadIndex] = sums
            return sums
        }

        fun buildArms(entries: List<Pair<Int, Int>>): List<Arm> {
            val arms = mutableListOf<Arm>()
            for ((roadIdx, index) in entries) {
                val pts = roads[roadIdx].points
                val sums = lengths(roadIdx)
                for (forward in listOf(true, false)) {
                    val way = if (forward) pts.subList(index, pts.size).toList() else pts.subList(0, index + 1).asReversed().toList()
                    if (way.size < 2) continue
                    val arm = Arm(
                        road = roadIdx,
                        kind = roads[roadIdx].kind,
                        onDeck = roads[roadIdx].bridgeLevel > 0,
                        points = way,
                        at = sums[index],
                        forward = forward,
                        oneway = roads[roadIdx].oneway,
                        name = roads[roadIdx].name,
                    )
                    val out = arm.place(SwiftMath.min(6.0, arm.length))?.out ?: continue
                    val duplicate = arms.any { other ->
                        other.place(SwiftMath.min(6.0, other.length))?.let { dot(it.out, out) > 0.98 } ?: false
                    }
                    if (duplicate) continue
                    arms.add(arm)
                }
            }
            return arms
        }

        val near = Segments(roads)
        val found = mutableListOf<FoundJunction>()
        for (k in at.keys.sorted()) {
            val bucket = at[k] ?: continue
            val point = bucket.point
            val entries = bucket.entries
            if (entries.size < 2 || entries.none { inside(point, roads[it.first].bounds) }) continue
            val arms = buildArms(entries)
            if (arms.size < 3) continue
            result.junctions.add(point)
            found.add(FoundJunction(point, arms))
            if (!region.signalsRoundabouts) {
                val r = ring(point, arms) { p, within -> near.near(p, within) }
                if (r != null && result.roundabouts.none { distance(it.centre, r.centre) < RING_SAME }) {
                    result.roundabouts.add(r)
                }
            }
        }

        val layouts = found.map { layout(it.point, it.arms, result.roundabouts) }
        // Decision 2288: the bridge that ends at each junction (one that runs on over it goes out two ways).
        val decks = pointsOf(roads) { hasCentreLine(it) && it.bridgeLevel > 0 }
        val landings = found.map { junction ->
            val over = buildArms(decks[key(junction.point)]?.entries.orEmpty())
            if (over.size == 1) over else emptyList()
        }
        val clusterList = if (joining) clusters(found, layouts) else found.indices.map { listOf(it) }
        for (cluster in clusterList) {
            if (cluster.size == 1) {
                val f = found[cluster[0]]
                val group = signalGroup(Point(f.point.x + origin.x, f.point.z + origin.z))
                addJunction(result, f.arms, group = group, layout = layouts[cluster[0]], merged = false, landings = landings[cluster[0]])
                continue
            }
            val members = cluster.map { found[it].point }
            val outer = mutableListOf<Arm>()
            for (idx in cluster) {
                for (arm in found[idx].arms) {
                    val reach = link(arm, members)
                    if (reach != null) {
                        val range = if (arm.forward) ClosedRangeDouble(arm.at, arm.at + reach) else ClosedRangeDouble(arm.at - reach, arm.at)
                        result.cuts.getOrPut(arm.road) { mutableListOf() }.add(range)
                    } else {
                        outer.add(arm)
                    }
                }
            }
            var sumX = 0.0
            var sumZ = 0.0
            for (m in members) {
                sumX += m.x
                sumZ += m.z
            }
            val centre = Point(sumX / members.size.toDouble(), sumZ / members.size.toDouble())
            val group = signalGroup(Point(centre.x + origin.x, centre.z + origin.z))
            addJunction(result, outer, group = group, layout = Layout.Signals, merged = true, landings = cluster.flatMap { landings[it] })
        }

        // Kerb cuts where any ground road meets a kerbed / painted-walkway road.
        val ground = pointsOf(roads) { it.bridgeLevel == 0 }
        for (k in ground.keys.sorted()) {
            val bucket = ground[k] ?: continue
            val point = bucket.point
            val entries = bucket.entries
            if (entries.size < 2 || entries.none { inside(point, roads[it.first].bounds) }) continue
            val arms = buildArms(entries)
            if (arms.size < 3) continue
            val outs = arms.map { it.place(SwiftMath.min(6.0, it.length))?.out ?: Point(1.0, 0.0) }
            for ((number, arm) in arms.withIndex()) {
                if (!(kerbed(roads[arm.road]) || walkway(roads[arm.road]) == Walkway.PAINTED)) continue
                var mouth = 0.0
                for ((other, crossing) in arms.withIndex()) {
                    if (other == number || dot(outs[number], outs[other]) < -0.9) continue
                    val sine = SwiftMath.max(0.5, abs(outs[number].x * outs[other].z - outs[number].z * outs[other].x))
                    mouth = SwiftMath.max(mouth, (crossing.half + 1.0) / sine)
                }
                val cut = SwiftMath.min(arm.length, mouth)
                val range = if (arm.forward) ClosedRangeDouble(arm.at, arm.at + cut) else ClosedRangeDouble(arm.at - cut, arm.at)
                result.kerbCuts.getOrPut(arm.road) { mutableListOf() }.add(range)
            }
        }
        for ((number, road) in roads.withIndex()) {
            if (kerbed(road)) addKerbs(result, road, number, lengths(number))
        }
        for ((number, road) in roads.withIndex()) {
            if (region.hasPaintedWalkways && walkway(road) == Walkway.PAINTED && road.points.size >= 2) {
                addWalkway(result, road, number, lengths(number))
            }
        }
        return result
    }

    private fun addWalkway(target: RoadMarkings, road: Road, number: Int, sums: List<Double>) {
        val cut = target.kerbCuts[number].orEmpty()
        val half = road.kind.width(ramp = false).toDouble() / 2.0
        val side = walkwaySide(road)
        val outer = half - WALKWAY_INSET - WALKWAY_LINE / 2.0
        val inner = outer - WALKWAY_LINE - WALKWAY_BAND
        val band = (outer + inner) / 2.0
        for (index in 0 until road.points.size - 1) {
            val a = road.points[index]
            val b = road.points[index + 1]
            val length = distance(a, b)
            val start = sums[index]
            if (!(length > 0.01)) continue
            val stops = mutableListOf(0.0, length)
            for (range in cut) {
                for (edge in listOf(range.lowerBound, range.upperBound)) {
                    if (edge > start && edge < start + length) stops.add(edge - start)
                }
            }
            var piece = 0.0
            while (piece + KERB_PIECE < length) {
                piece += KERB_PIECE
                stops.add(piece)
            }
            stops.sort()
            val way = Point((b.x - a.x) / length, (b.z - a.z) / length)
            val right = Point(-way.z * side, way.x * side)
            for (k in 0 until stops.size - 1) {
                val from = stops[k]
                val to = stops[k + 1]
                if (!(to - from > 0.5)) continue
                val centre = Point(a.x + way.x * (from + to) / 2.0, a.z + way.z * (from + to) / 2.0)
                if (cut.any { it.contains(start + (from + to) / 2.0) } || !inside(centre, road.bounds)) continue
                fun at(by: Double, fromPt: Point = centre): Point = Point(fromPt.x + right.x * by, fromPt.z + right.z * by)
                target.marks.add(Mark(Kind.WalkwayMark(line = false), at(band), way, to - from, WALKWAY_BAND, anchor = at(band, a)))
                for (edge in listOf(outer, inner)) {
                    target.marks.add(Mark(Kind.WalkwayMark(line = true), at(edge), way, to - from, WALKWAY_LINE, anchor = at(edge, a)))
                }
            }
        }
    }

    private fun addKerbs(target: RoadMarkings, road: Road, number: Int, sums: List<Double>) {
        val region = target.region
        if (!region.hasKerbLines) return
        val cut = target.kerbCuts[number].orEmpty() + target.cuts[number].orEmpty()
        val red = cut.map { ClosedRangeDouble(it.lowerBound - RED_NEAR_JUNCTION, it.upperBound + RED_NEAR_JUNCTION) }
        val allRed = region.hasRedKerbs && (road.kind == RoadKind.TRUNK || road.kind == RoadKind.PRIMARY)
        val offset = road.kind.width(ramp = false).toDouble() / 2.0 - KERB_INSET
        for (index in 0 until road.points.size - 1) {
            val a = road.points[index]
            val b = road.points[index + 1]
            val length = distance(a, b)
            val start = sums[index]
            if (!(length > 0.01)) continue
            val stops = mutableListOf(0.0, length)
            for (range in cut + red) {
                for (edge in listOf(range.lowerBound, range.upperBound)) {
                    if (edge > start && edge < start + length) stops.add(edge - start)
                }
            }
            var piece = 0.0
            while (piece + KERB_PIECE < length) {
                piece += KERB_PIECE
                stops.add(piece)
            }
            stops.sort()
            val way = Point((b.x - a.x) / length, (b.z - a.z) / length)
            val right = Point(-way.z, way.x)
            for (k in 0 until stops.size - 1) {
                val from = stops[k]
                val to = stops[k + 1]
                if (!(to - from > 0.05)) continue
                val middle = start + (from + to) / 2.0
                val centre = Point(a.x + way.x * (from + to) / 2.0, a.z + way.z * (from + to) / 2.0)
                if (cut.any { it.contains(middle) } || !inside(centre, road.bounds)) continue
                val isRed = allRed || (region.hasRedKerbs && red.any { it.contains(middle) })
                for (side in listOf(1.0, -1.0)) {
                    target.marks.add(
                        Mark(
                            kind = Kind.Kerb(red = isRed),
                            centre = Point(centre.x + right.x * side * offset, centre.z + right.z * side * offset),
                            along = way,
                            length = to - from,
                            width = KERB_WIDTH,
                            anchor = Point(a.x + right.x * side * offset, a.z + right.z * side * offset),
                        ),
                    )
                }
            }
        }
    }

    /**
     * Decision 2351: how far out of a junction an approach's paint is: the crossing's middle, the first line before it
     * (the scooter box's front, or the cars' stop line where there is none) and the middle of the cars' stop line.
     */
    data class Approach(val crosswalk: Double, val front: Double, val stop: Double)

    /** An approach's paint where the crossing roads' kerbs are [clear] metres out, a scooter box ahead of the cars where [boxed]. */
    fun approach(clear: Double, boxed: Boolean): Approach {
        val crosswalk = clear + KERB_GAP + CROSSWALK_DEPTH / 2.0
        val front = crosswalk + CROSSWALK_DEPTH / 2.0 + STOP_GAP
        return Approach(crosswalk, front, front + (if (boxed) SCOOTER_BOX_DEPTH else 0.0) + STOP_DEPTH / 2.0)
    }

    private fun addJunction(
        target: RoadMarkings,
        arms: List<Arm>,
        group: Int,
        layout: Layout = Layout.Signals,
        merged: Boolean = false,
        landings: List<Arm> = emptyList(),
    ) {
        val region = target.region
        val outs = arms.map { it.heading(0.0) ?: it.place(SwiftMath.min(6.0, it.length))?.out ?: Point(1.0, 0.0) }
        if (region.hasStreetNameSigns && layout != Layout.Bare) addStreetNames(target, arms, outs)
        // Decision 2288: a bridge ending here gets nothing, but its centre line stops short of the crossing roads.
        for (landing in landings) {
            val out = landing.heading(0.0) ?: continue
            var clear = 0.0
            for ((other, crossing) in arms.withIndex()) {
                if (!(dot(out, outs[other]) >= -0.9)) continue
                clear = SwiftMath.max(clear, crossing.half / SwiftMath.max(0.5, abs(out.x * outs[other].z - out.z * outs[other].x)))
            }
            val cut = SwiftMath.min(landing.length, clear + KERB_GAP + CROSSWALK_DEPTH)
            target.cuts.getOrPut(landing.road) { mutableListOf() }.add(
                if (landing.forward) ClosedRangeDouble(landing.at, landing.at + cut) else ClosedRangeDouble(landing.at - cut, landing.at),
            )
        }
        val onRing = layout is Layout.RingLayout
        if (!merged && !onRing && arms.none { it.onDeck }) {
            val start = arms.firstOrNull()?.points?.firstOrNull()
            if (start != null) {
                cap(start, arms, outs)?.let(target.caps::add)
            }
        }
        var main = 0
        for (i in 1 until arms.size) {
            if (arms[i].half > arms[main].half) main = i
        }
        for ((number, arm) in arms.withIndex()) {
            var clear = 0.0
            for ((other, crossing) in arms.withIndex()) {
                if (other == number) continue
                val sine = SwiftMath.max(0.5, abs(outs[number].x * outs[other].z - outs[number].z * outs[other].x))
                if (dot(outs[number], outs[other]) < -0.9) continue
                if (merged && dot(outs[number], outs[other]) > 0.9) continue
                clear = SwiftMath.max(clear, crossing.half / sine)
            }
            val boxed = Map3DTrafficSignalQueueEngine.hasScooterBox(arm.kind, isRamp = false, region)
            val (crosswalk, front, stop) = approach(clear, boxed)
            val arrow = stop + STOP_DEPTH / 2.0 + ARROW_GAP + ARROW_LENGTH / 2.0
            val length = arm.length
            val cut = SwiftMath.min(length, crosswalk + CROSSWALK_DEPTH / 2.0)
            val cutRange = if (arm.forward) ClosedRangeDouble(arm.at, arm.at + cut) else ClosedRangeDouble(arm.at - cut, arm.at)
            target.cuts.getOrPut(arm.road) { mutableListOf() }.add(cutRange)
            when (layout) {
                Layout.Signals -> Unit
                is Layout.RingLayout -> {
                    if (layout.along.contains(number) || length < crosswalk + CROSSWALK_DEPTH + 4.0) continue
                    val zebra = arm.place(crosswalk) ?: continue
                    val zebraOut = arm.heading(crosswalk) ?: zebra.out
                    target.marks.add(
                        Mark(
                            kind = Kind.Crosswalk,
                            centre = zebra.point,
                            along = Point(-zebraOut.x, -zebraOut.z),
                            length = CROSSWALK_DEPTH,
                            width = 2.0 * arm.half,
                            onDeck = arm.onDeck,
                        ),
                    )
                    if (region.paintsGiveWayLines) addGiveWay(target, arm, clear)
                    if (region.hasFinnishFurniture) {
                        val kerb = arm.half + SwiftMath.max(0.5, SwiftMath.min(1.0, arm.kind.sidewalk().toDouble() * 0.3))
                        val keep = region.trafficSide.toDouble()
                        for (way in listOf(Point(-zebraOut.x, -zebraOut.z), zebraOut)) {
                            val back = CROSSWALK_DEPTH / 2.0 + 0.5
                            val local = if (dot(way, zebraOut) > 0.0) zebra.out else Point(-zebra.out.x, -zebra.out.z)
                            val foot = Point(
                                zebra.point.x - local.x * back - local.z * keep * kerb,
                                zebra.point.z - local.z * back + local.x * keep * kerb,
                            )
                            target.crossingSigns.add(CrossingSign(foot, way))
                        }
                    }
                    continue
                }
                Layout.Bare -> continue
            }
            if (length < stop + STOP_DEPTH + 8.0) continue
            val zebra = arm.place(crosswalk) ?: continue
            val line = arm.place(stop) ?: continue
            val half = arm.half
            fun toward(out: Point): Point = Point(-out.x, -out.z)
            val keep = region.trafficSide.toDouble()
            fun right(way: Point): Point = Point(-way.z * keep, way.x * keep)
            fun moved(p: Point, way: Point, by: Double): Point = Point(p.x + way.x * by, p.z + way.z * by)
            fun inward(d: Double, local: Point): Point = toward(arm.heading(d) ?: local)
            val zebraOut = arm.heading(crosswalk) ?: zebra.out
            target.marks.add(
                Mark(
                    kind = Kind.Crosswalk,
                    centre = zebra.point,
                    along = toward(zebraOut),
                    length = CROSSWALK_DEPTH,
                    width = 2.0 * half,
                    onDeck = arm.onDeck,
                ),
            )
            val way = inward(stop, line.out)
            val kerb = half + SwiftMath.max(0.5, SwiftMath.min(1.0, arm.kind.sidewalk().toDouble() * 0.3))
            val road = if (abs(dot(outs[number], outs[main])) >= 0.7) SignalRoad.MAIN else SignalRoad.CROSS
            val incomingStart = if (arm.oneway) -half else 0.0
            val incomingWidth = if (arm.oneway) 2.0 * half else half
            if (arm.oneway && arm.forward) {
                val reach = laneCutReach(arm, cut, region)
                val range = if (arm.forward) ClosedRangeDouble(arm.at, arm.at + reach) else ClosedRangeDouble(arm.at - reach, arm.at)
                target.laneCuts.getOrPut(arm.road) { mutableListOf() }.add(range)
                target.crossings.add(
                    Crossing(zebra.point, zebraOut, half, if (road == SignalRoad.MAIN) SignalRoad.CROSS else SignalRoad.MAIN, group),
                )
                addWalks(target, arm, crosswalk, kerb, road, group)
                continue
            }
            target.marks.add(
                Mark(
                    kind = Kind.StopLine,
                    centre = moved(line.point, right(way), incomingStart + incomingWidth / 2.0),
                    along = way,
                    length = STOP_DEPTH,
                    width = incomingWidth - 0.3,
                    onDeck = arm.onDeck,
                ),
            )
            if (arm.oneway) {
                val reach = laneCutReach(arm, SwiftMath.min(length, stop + STOP_DEPTH / 2.0 + LANE_STOP_CLEAR), region)
                val range = if (arm.forward) ClosedRangeDouble(arm.at, arm.at + reach) else ClosedRangeDouble(arm.at - reach, arm.at)
                target.laneCuts.getOrPut(arm.road) { mutableListOf() }.add(range)
            }
            val inner = incomingStart + 0.3
            val outer = half - KERB_INSET - KERB_WIDTH / 2.0 - 0.1
            if (boxed) {
                val ahead = arm.place(front + SCOOTER_BOX_FRONT / 2.0)
                val middle = arm.place(front + SCOOTER_BOX_DEPTH / 2.0)
                if (ahead != null && middle != null) {
                    val frontWay = inward(front + SCOOTER_BOX_FRONT / 2.0, ahead.out)
                    target.marks.add(
                        Mark(
                            kind = Kind.ScooterBox(turn = false),
                            centre = moved(ahead.point, right(frontWay), (inner + outer) / 2.0),
                            along = frontWay,
                            length = SCOOTER_BOX_FRONT,
                            width = outer - inner,
                            onDeck = arm.onDeck,
                        ),
                    )
                    val sideWay = inward(front + SCOOTER_BOX_DEPTH / 2.0, middle.out)
                    for (edge in listOf(inner + SCOOTER_BOX_SIDE / 2.0, outer - SCOOTER_BOX_SIDE / 2.0)) {
                        target.marks.add(
                            Mark(
                                kind = Kind.ScooterBox(turn = false),
                                centre = moved(middle.point, right(sideWay), edge),
                                along = sideWay,
                                length = SCOOTER_BOX_DEPTH,
                                width = SCOOTER_BOX_SIDE,
                                onDeck = arm.onDeck,
                            ),
                        )
                    }
                }
            }
            if (region.hasScooterBoxes && arm.half >= TURN_BOX_HALF && outs.indices.any { it != number && abs(dot(outs[it], outs[number])) < 0.7 }) {
                val turnPos = crosswalk - CROSSWALK_DEPTH / 2.0 - TURN_BOX_GAP - TURN_BOX_DEPTH / 2.0
                val box = arm.place(turnPos)
                if (box != null) {
                    val boxWay = inward(turnPos, box.out)
                    val width = SwiftMath.min(TURN_BOX_WIDTH, outer - inner)
                    val edge = SCOOTER_BOX_SIDE
                    val middle = outer - width / 2.0
                    val parts = listOf(
                        doubleArrayOf(TURN_BOX_DEPTH / 2.0 - edge / 2.0, middle, edge, width),
                        doubleArrayOf(-TURN_BOX_DEPTH / 2.0 + edge / 2.0, middle, edge, width),
                        doubleArrayOf(0.0, outer - edge / 2.0, TURN_BOX_DEPTH, edge),
                        doubleArrayOf(0.0, outer - width + edge / 2.0, TURN_BOX_DEPTH, edge),
                    )
                    for (p in parts) {
                        target.marks.add(
                            Mark(
                                kind = Kind.ScooterBox(turn = true),
                                centre = moved(moved(box.point, right(boxWay), p[1]), boxWay, p[0]),
                                along = boxWay,
                                length = p[2],
                                width = p[3],
                                onDeck = arm.onDeck,
                            ),
                        )
                    }
                }
            }
            if (length >= arrow + ARROW_LENGTH / 2.0 + 3.0) {
                val place = arm.place(arrow)
                if (place != null) {
                    val arrowWay = inward(arrow, place.out)
                    // Decision 2313: a one-way road's lanes as wide as the region's, in the middle of the road.
                    val oneWay = lanes(incomingWidth, region, arm.kind)
                    val laneCount = if (arm.oneway) oneWay.count else if (half >= 5.0) 2 else 1
                    val laneWidth = if (arm.oneway) oneWay.width else incomingWidth / laneCount.toDouble()
                    val first = incomingStart + (incomingWidth - laneWidth * laneCount.toDouble()) / 2.0
                    for (idx in 0 until laneCount) {
                        target.marks.add(
                            Mark(
                                kind = Kind.Arrow(left = laneCount > 1 && idx == 0, mirrored = region.keepsLeft),
                                centre = moved(place.point, right(arrowWay), first + (idx.toDouble() + 0.5) * laneWidth),
                                along = arrowWay,
                                length = ARROW_LENGTH,
                                width = ARROW_WIDTH,
                                onDeck = arm.onDeck,
                            ),
                        )
                    }
                }
            }
            target.signals.add(Signal(moved(line.point, right(toward(line.out)), kerb), way, road, group))
            target.stops.add(Stop(line.point, way, road, group, arm.kind))
            target.crossings.add(
                Crossing(zebra.point, zebraOut, half, if (road == SignalRoad.MAIN) SignalRoad.CROSS else SignalRoad.MAIN, group),
            )
            addWalks(target, arm, crosswalk, kerb, road, group)
        }
    }

    private fun addWalks(target: RoadMarkings, arm: Arm, crosswalk: Double, kerb: Double, road: SignalRoad, group: Int) {
        val dist = crosswalk + CROSSWALK_DEPTH / 2.0 + WALK_GAP
        val end = arm.place(dist) ?: return
        val keep = target.region.trafficSide.toDouble()
        val out = arm.heading(dist) ?: end.out
        val across = Point(out.z * keep, -out.x * keep)
        val kerbSide = Point(end.out.z * keep, -end.out.x * keep)
        val walkRoad = if (road == SignalRoad.MAIN) SignalRoad.CROSS else SignalRoad.MAIN
        for (side in listOf(1.0, -1.0)) {
            target.walks.add(
                Walk(
                    foot = Point(end.point.x + kerbSide.x * side * kerb, end.point.z + kerbSide.z * side * kerb),
                    facing = Point(-across.x * side, -across.z * side),
                    road = walkRoad,
                    group = group,
                ),
            )
        }
    }

    private fun addStreetNames(target: RoadMarkings, arms: List<Arm>, outs: List<Point>) {
        val uniqueNames = LinkedHashSet<String>()
        for (arm in arms) arm.name?.let(uniqueNames::add)
        if (uniqueNames.size < 2) return
        val done = LinkedHashSet<String>()
        for ((number, arm) in arms.withIndex()) {
            val name = arm.name ?: continue
            if (!done.add(name)) continue
            var clear = 0.0
            for ((other, crossing) in arms.withIndex()) {
                if (other == number || dot(outs[number], outs[other]) < -0.9) continue
                val sine = SwiftMath.max(0.5, abs(outs[number].x * outs[other].z - outs[number].z * outs[other].x))
                clear = SwiftMath.max(clear, crossing.half / sine)
            }
            val back = clear + STREET_NAME_BACK
            if (arm.length < back + 2.0) continue
            val place = arm.place(back) ?: continue
            val keep = target.region.trafficSide.toDouble()
            val left = Point(place.out.z * keep, -place.out.x * keep)
            val out = arm.half + STREET_NAME_OUT
            val foot = Point(place.point.x + left.x * out, place.point.z + left.z * out)
            if (target.streetNames.any { it.name == name && distance(it.foot, foot) < STREET_NAME_APART }) continue
            target.streetNames.add(StreetName(foot, place.out, name))
        }
    }

    private fun addGiveWay(target: RoadMarkings, arm: Arm, edge: Double) {
        if (arm.oneway && arm.forward) return
        val middle = edge + GIVE_WAY_GAP + GIVE_WAY_LENGTH / 2.0
        if (arm.length < middle + GIVE_WAY_LENGTH) return
        val place = arm.place(middle) ?: return
        val way = Point(-place.out.x, -place.out.z)
        val keep = target.region.trafficSide.toDouble()
        val right = Point(-way.z * keep, way.x * keep)
        val inner = if (arm.oneway) -arm.half + GIVE_WAY_INSET else GIVE_WAY_INSET
        val outer = arm.half - GIVE_WAY_INSET
        val count = (((outer - inner) + GIVE_WAY_GAP_ACROSS) / (GIVE_WAY_WIDTH + GIVE_WAY_GAP_ACROSS)).toInt()
        if (count < 1) return
        val pitch = if (count > 1) (outer - inner - GIVE_WAY_WIDTH) / (count - 1).toDouble() else 0.0
        for (index in 0 until count) {
            val across = if (count > 1) inner + GIVE_WAY_WIDTH / 2.0 + index.toDouble() * pitch else (inner + outer) / 2.0
            target.marks.add(
                Mark(
                    kind = Kind.GiveWay,
                    centre = Point(place.point.x + right.x * across, place.point.z + right.z * across),
                    along = way,
                    length = GIVE_WAY_LENGTH,
                    width = GIVE_WAY_WIDTH,
                    onDeck = arm.onDeck,
                ),
            )
        }
        if (target.region.hasFinnishFurniture) {
            val kerb = arm.half + SwiftMath.max(0.5, SwiftMath.min(1.0, arm.kind.sidewalk().toDouble() * 0.3))
            target.giveWaySigns.add(CrossingSign(Point(place.point.x + right.x * kerb, place.point.z + right.z * kerb), way))
        }
    }

    // endregion

    // region Scene builder geometry & furniture placement (addRoadMarkings, addStreetStops, addStreetNameSigns)

    data class GlyphRect(val x: Int, val y: Int, val width: Int, val height: Int)
    data class GlyphLayout(val width: Int, val rectangles: List<GlyphRect>)

    data class PropInstance(
        val model: Int,
        val transform: List<Float>,
        val stripeR: Float,
        val stripeG: Float,
        val stripeB: Float,
        val group: Int = 0,
    ) {
        companion object {
            fun prop(index: Int, foot: Vec3, forward: Vec3, scale: Float, tint: UInt, group: Int = 0): PropInstance {
                val along = Vec3(forward.x, 0f, forward.z).normalized ?: Vec3(1f, 0f, 0f)
                val left = Vec3(along.z, 0f, -along.x)
                val up = along.cross(left)
                val x = along * scale
                val y = left * scale
                val z = up * scale
                fun ch(shift: Int): Float = ((tint shr shift) and 0xFFu).toFloat() / 255f
                return PropInstance(
                    model = index,
                    transform = listOf(x.x, x.y, x.z, 0f, y.x, y.y, y.z, 0f, z.x, z.y, z.z, 0f, foot.x, foot.y, foot.z, 1f),
                    stripeR = ch(0),
                    stripeG = ch(8),
                    stripeB = ch(16),
                    group = group,
                )
            }
        }
    }

    data class WalkModelIds(
        val head: Int,
        val tens: Int,
        val ones: Int,
        val plainByRegion: (StreetRegion) -> Int,
    )

    data class StreetModelCatalog(
        val signalGo: Int? = null,
        val signalStop: Int? = null,
        val hongKongSignals: Map<SignalRoad, Int> = emptyMap(),
        val finlandSignals: Map<SignalRoad, Int> = emptyMap(),
        val japanSignals: Map<SignalRoad, Int> = emptyMap(),
        val finlandCrossingSign: Int? = null,
        val finlandGiveWaySign: Int? = null,
        val finlandBusStop: Int? = null,
        val finlandShelter: Int? = null,
        val japanBusStop: Int? = null,
        val busStopShelter: Int? = null,
        val busStopPole: Int? = null,
        val postBoxes: Int? = null,
        val bikeRack: Int? = null,
        val bicycleModels: Map<BicycleUnit, Int> = emptyMap(),
        val vending: Int? = null,
        val walkModels: WalkModelIds? = null,
        val clearableStreetFurnitureModels: Set<Int> = emptySet(),
    )

    class SceneBuilder(
        val originX: Double = 0.0,
        val originY: Double = 0.0,
        val streetLifeRegion: StreetRegion = StreetRegion.TAIWAN,
        val drawnGround: (Float, Float) -> Float = { _, _ -> 0f },
        val roadRise: (Point, Dir?, Boolean) -> RoadRiseResult = { _, _, _ -> RoadRiseResult(0f, false) },
        val givesWay: (Point, Dir) -> Boolean = { _, _ -> false },
        val raisedCuts: (Point, Point, Point, Dir, Boolean) -> List<Double> = { _, _, _, _, _ -> emptyList() },
        val bedCuts: (Point, Point, Dir, Boolean) -> List<Double> = { _, _, _, _ -> emptyList() },
        val roadBed: RoadBed = RoadBed(),
        val trenches: Trenches = Trenches.EMPTY,
        val furnitureFoot: (Point, Boolean) -> Vec3? = { p, _ ->
            Vec3(p.x.toFloat(), drawnGround(p.x.toFloat(), p.z.toFloat()) + Map3DRoadBedEngine.SIDEWALK_LIFT, p.z.toFloat())
        },
        val models: StreetModelCatalog = StreetModelCatalog(),
        val glyphLayout: (String) -> GlyphLayout = { GlyphLayout(0, emptyList()) },
        val nearMeshes: MutableMap<ChunkKey, Mesh> = LinkedHashMap(),
        val closeMeshes: MutableMap<ChunkKey, Mesh> = LinkedHashMap(),
        val props: MutableMap<ChunkKey, MutableList<PropInstance>> = LinkedHashMap(),
    ) {
        private fun chunkKey(scene: Vec3): ChunkKey = ChunkKey(
            SwiftMath.floorFloatToInt(scene.x / Map3DRoadBedEngine.CHUNK_SIZE),
            SwiftMath.floorFloatToInt(scene.z / Map3DRoadBedEngine.CHUNK_SIZE),
        )

        private fun gridLine(index: Int, origin: Double): Double =
            (index.toDouble() * Map3DRoadBedEngine.LAND_CELL_LENGTH - origin) / Map3DRoadBedEngine.METRE

        private fun gridCell(value: Double, origin: Double): Int =
            SwiftMath.floorInt((origin + value * Map3DRoadBedEngine.METRE) / Map3DRoadBedEngine.LAND_CELL_LENGTH)

        private fun mergedCuts(cuts: List<Double>, extra: List<Double>): List<Double> {
            if (extra.isEmpty()) return cuts
            val kept = mutableListOf<Double>()
            for (cut in (cuts + extra).sorted()) {
                if (kept.isEmpty() || cut - kept[kept.size - 1] > 1e-9) kept.add(cut)
            }
            return kept
        }

        private fun nearMeshAt(scene: Vec3, build: (Mesh) -> Unit) {
            build(nearMeshes.getOrPut(chunkKey(scene)) { Mesh() })
        }

        private fun closeMeshAt(scene: Vec3, build: (Mesh) -> Unit) {
            build(closeMeshes.getOrPut(chunkKey(scene)) { Mesh() })
        }

        fun addRoadMarkings(markings: RoadMarkings) {
            addJunctionCaps(markings.caps)
            for (mark in markings.marks) {
                when (val kind = mark.kind) {
                    Kind.Crosswalk -> {
                        val uMax = SwiftMath.max(1.0, SwiftMath.roundHalfAwayDouble(mark.width / CROSSWALK_PITCH))
                        addMark(mark, RoadKind.PRIMARY.roadColor(), Surface.CROSSWALK.toFloat(), 0.0 to uMax, 0.0 to 1.0)
                    }
                    Kind.StopLine, is Kind.ScooterBox ->
                        addMark(mark, PAINT, Surface.VERTEX_ROAD_MARKING, 0.0 to 1.0, 0.0 to 1.0)
                    is Kind.Kerb ->
                        addMark(mark, if (kind.red) KERB_RED else Color.CENTRE_LINE, Surface.VERTEX_ROAD_MARKING, 0.0 to 1.0, 0.0 to 1.0)
                    is Kind.WalkwayMark ->
                        addMark(mark, if (kind.line) PAINT else WALKWAY_GREEN, Surface.VERTEX_ROAD_MARKING, 0.0 to 1.0, 0.0 to 1.0)
                    Kind.GiveWay ->
                        addMark(mark, PAINT, Surface.VERTEX_ROAD_MARKING, 0.0 to 1.0, 0.0 to 1.0, pointed = true)
                    is Kind.Arrow -> {
                        val u = if (kind.left) 0.5 to 1.0 else 0.0 to 0.5
                        val mapped = if (kind.mirrored) u.second to u.first else u
                        addMark(mark, RoadKind.PRIMARY.roadColor(), Surface.LANE_ARROWS.toFloat(), mapped, 0.0 to 1.0)
                    }
                }
            }
        }

        fun addJunctionCaps(caps: List<JunctionCap>) {
            for (cap in caps) {
                var level = true
                for (p in listOf(cap.centre) + cap.ring) {
                    val rise = roadRise(p, null, false)
                    if (rise.onBridge || !(abs(rise.rise) < 1e-4f) || roadBed.level(p, null, onDeck = false) != null ||
                        trenches.piece(p) != null
                    ) {
                        level = false
                        break
                    }
                }
                if (!level) continue
                val colour = junctionAsphalt(cap.kind)
                for (i in cap.ring.indices) {
                    val a = cap.ring[i]
                    val b = cap.ring[(i + 1) % cap.ring.size]
                    addMarkPiece(listOf(cap.centre, a, b), colour, Surface.VERTEX_ROAD, { 0f to 0f }, { JUNCTION_CAP_LIFT }, null)
                }
            }
        }

        private fun addMark(
            mark: Mark,
            colour: UInt,
            layer: Float,
            u: Pair<Double, Double>,
            v: Pair<Double, Double>,
            pointed: Boolean = false,
        ) {
            val along = mark.along
            val right = Point(-along.z, along.x)
            val halfLength = mark.length / 2.0
            val halfWidth = mark.width / 2.0
            fun texture(p: Point): Pair<Float, Float> {
                val dx = p.x - mark.centre.x
                val dz = p.z - mark.centre.z
                val across = (dx * right.x + dz * right.z) / mark.width + 0.5
                val forth = (dx * along.x + dz * along.z) / mark.length + 0.5
                return (u.first + (u.second - u.first) * across).toFloat() to
                    (v.first + (v.second - v.first) * (1.0 - forth)).toFloat()
            }
            val way = Dir(mark.along.x, mark.along.z)
            val back = Point(mark.centre.x - along.x * halfLength, mark.centre.z - along.z * halfLength)
            val front = Point(mark.centre.x + along.x * halfLength, mark.centre.z + along.z * halfLength)
            fun at(t: Double): Point = Point(back.x + (front.x - back.x) * t, back.z + (front.z - back.z) * t)
            val cuts = mergedCuts(
                mergedCuts(listOf(0.0, 1.0), raisedCuts(back, front, mark.anchor ?: back, way, mark.onDeck)),
                bedCuts(back, front, way, mark.onDeck),
            )
            for (k in 0 until cuts.size - 1) {
                val t0 = cuts[k]
                val t1 = cuts[k + 1]
                if (!(t1 - t0 > 1e-9)) continue
                val middle = at((t0 + t1) / 2.0)
                if (roadRise(middle, way, mark.onDeck).onBridge || givesWay(middle, way)) continue
                val riseA = roadRise(at(t0), way, mark.onDeck).rise
                val riseB = roadRise(at(t1), way, mark.onDeck).rise
                val from = (t0 - 0.5) * mark.length
                val to = (t1 - 0.5) * mark.length
                fun share(b: Double): Double = if (pointed) SwiftMath.min(1.0, SwiftMath.max(0.0, (b + halfLength) / mark.length)) else 1.0
                val rawOffsets = listOf(
                    -share(from) to from,
                    share(from) to from,
                    share(to) to to,
                    -share(to) to to,
                )
                val corners = rawOffsets.map { (a, b) ->
                    Point(mark.centre.x + right.x * a * halfWidth + along.x * b, mark.centre.z + right.z * a * halfWidth + along.z * b)
                }.toMutableList()
                if (share(from) == 0.0) corners.removeAt(0)
                fun lift(p: Point): Float {
                    val s = if (to - from > 1e-9) (((p.x - mark.centre.x) * along.x + (p.z - mark.centre.z) * along.z) - from) / (to - from) else 0.0
                    return CENTRE_LINE_LIFT + riseA + (riseB - riseA) * SwiftMath.min(1.0, SwiftMath.max(0.0, s)).toFloat()
                }
                val bedA = roadBed.level(at(t0), way, mark.onDeck)
                val bedB = roadBed.level(at(t1), way, mark.onDeck)
                val bedFn: ((Point) -> Float)? = if (bedA != null && bedB != null) {
                    { p ->
                        val s = if (to - from > 1e-9) (((p.x - mark.centre.x) * along.x + (p.z - mark.centre.z) * along.z) - from) / (to - from) else 0.0
                        bedA + (bedB - bedA) * SwiftMath.min(1.0, SwiftMath.max(0.0, s)).toFloat()
                    }
                } else {
                    null
                }
                addMarkPiece(corners, colour, layer, ::texture, ::lift, bedFn)
            }
        }

        private fun addMarkFan(points: List<Vertex>, mesh: Mesh) {
            for (index in 1 until points.size - 1) {
                var v0 = points[0]
                var v1 = points[index]
                var v2 = points[index + 1]
                var normal = (v1.position - v0.position).cross(v2.position - v0.position).normalized ?: continue
                if (normal.y < 0f) {
                    val tmp = v1
                    v1 = v2
                    v2 = tmp
                    normal = normal * -1f
                }
                mesh.appendTriangle(
                    v0.copy(nx = normal.x, ny = normal.y, nz = normal.z),
                    v1.copy(nx = normal.x, ny = normal.y, nz = normal.z),
                    v2.copy(nx = normal.x, ny = normal.y, nz = normal.z),
                )
            }
        }

        private fun addMarkPiece(
            corners: List<Point>,
            colour: UInt,
            layer: Float,
            texture: (Point) -> Pair<Float, Float>,
            lift: (Point) -> Float,
            bed: ((Point) -> Float)? = null,
        ) {
            if (bed != null) {
                val points = corners.map { p ->
                    val (tu, tv) = texture(p)
                    Vertex(p.x.toFloat(), bed(p) + lift(p), p.z.toFloat(), 0f, 1f, 0f, colour, tu, tv, layer)
                }
                var sumX = 0.0
                var sumZ = 0.0
                for (c in corners) {
                    sumX += c.x
                    sumZ += c.z
                }
                val middle = Vec3((sumX / corners.size.toDouble()).toFloat(), 0f, (sumZ / corners.size.toDouble()).toFloat())
                nearMeshAt(middle) { addMarkFan(points, it) }
                return
            }
            var minX = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var minZ = Double.POSITIVE_INFINITY
            var maxZ = Double.NEGATIVE_INFINITY
            for (c in corners) {
                minX = SwiftMath.min(minX, c.x)
                maxX = SwiftMath.max(maxX, c.x)
                minZ = SwiftMath.min(minZ, c.z)
                maxZ = SwiftMath.max(maxZ, c.z)
            }
            val rowMin = gridCell(minZ, originY)
            val rowMax = gridCell(maxZ, originY)
            val colMin = gridCell(minX, originX)
            val colMax = gridCell(maxX, originX)
            for (row in rowMin..rowMax) {
                val top = gridLine(row, originY)
                val bottom = gridLine(row + 1, originY)
                for (column in colMin..colMax) {
                    val west = gridLine(column, originX)
                    val east = gridLine(column + 1, originX)
                    for (side in listOf(1.0, -1.0)) {
                        val clipped = clipRings(
                            listOf(corners),
                            listOf(
                                { it.z - top },
                                { bottom - it.z },
                                { it.x - west },
                                { east - it.x },
                                { side * ((it.z - top) - (it.x - west)) },
                            ),
                        )
                        val ring = clipped.firstOrNull() ?: continue
                        if (ring.size < 3) continue
                        val points = ring.map { p ->
                            val x = p.x.toFloat()
                            val z = p.z.toFloat()
                            val (tu, tv) = texture(p)
                            Vertex(x, drawnGround(x, z) + lift(p), z, 0f, 1f, 0f, colour, tu, tv, layer)
                        }
                        val middle = Vec3(((west + east) / 2.0).toFloat(), 0f, ((top + bottom) / 2.0).toFloat())
                        nearMeshAt(middle) { addMarkFan(points, it) }
                    }
                }
            }
        }

        private fun clipRings(rings: List<List<Point>>, keeps: List<(Point) -> Double>): List<List<Point>> {
            val result = mutableListOf<List<Point>>()
            for ((index, ring) in rings.withIndex()) {
                var clipped = ring
                for (keep in keeps) {
                    clipped = clip(clipped, keep)
                    if (clipped.size < 3) break
                }
                if (clipped.size < 3 || abs(ringArea(clipped)) < 0.01) {
                    if (index == 0) return emptyList()
                    continue
                }
                result.add(clipped)
            }
            return result
        }

        private fun clip(ring: List<Point>, keep: (Point) -> Double): List<Point> {
            if (ring.isEmpty()) return emptyList()
            var previous = ring[ring.size - 1]
            val out = ArrayList<Point>(ring.size + 4)
            var previousSide = keep(previous)
            for (point in ring) {
                val side = keep(point)
                if ((side >= 0.0) != (previousSide >= 0.0)) {
                    val t = previousSide / (previousSide - side)
                    out.add(Point(previous.x + (point.x - previous.x) * t, previous.z + (point.z - previous.z) * t))
                }
                if (side >= 0.0) out.add(point)
                previous = point
                previousSide = side
            }
            return out
        }

        private fun ringArea(ring: List<Point>): Double {
            if (ring.isEmpty()) return 0.0
            var previous = ring[ring.size - 1]
            var sum = 0.0
            for (point in ring) {
                sum += previous.x * point.z - point.x * previous.z
                previous = point
            }
            return sum / 2.0
        }

        private fun clearStreetFurniture(foot: Vec3, clearing: Float) {
            val k = chunkKey(foot)
            val list = props[k] ?: return
            val clearable = models.clearableStreetFurnitureModels
            val c2 = clearing * clearing
            props[k] = list.filter { instance ->
                if (!clearable.contains(instance.model)) return@filter true
                val dx = instance.transform[12] - foot.x
                val dz = instance.transform[14] - foot.z
                dx * dx + dz * dz >= c2
            }.toMutableList()
        }

        private fun place(
            model: Int,
            at: Point,
            forward: Point,
            clearing: Float,
            tint: UInt,
            group: Int = 0,
        ) {
            if (!(roadRise(at, null, false).rise < PROP_RISE)) return
            val foot = furnitureFoot(at, false) ?: return
            val k = chunkKey(foot)
            clearStreetFurniture(foot, clearing)
            val instance = PropInstance.prop(model, foot, Vec3(forward.x.toFloat(), 0f, forward.z.toFloat()), 1f, tint, group)
            props.getOrPut(k) { mutableListOf() }.add(instance)
        }

        private fun <T> pick(choices: List<T>, share: Float): T =
            choices[minOf(choices.size - 1, maxOf(0, (share * choices.size.toFloat()).toInt()))]

        /**
         * Exact 1:1 port of `Map3DScene.Builder.addStreetStops(_:markings:)`.
         * Note: preserves Swift's use of `streetLifeRegion` for post boxes and bicycles vs
         * `markings.region` for signals, shelters, and vending machines.
         */
        fun addStreetStops(roads: List<Road>, markings: RoadMarkings) {
            val white = Color.rgb(0xFFFFFFu)
            for (signal in markings.signals) {
                val finland = if (markings.region.hasFinnishFurniture) models.finlandSignals[signal.road] else null
                val hongKong = if (markings.region.standsSignalsAtKerb) models.hongKongSignals[signal.road] else null
                val japan = if (markings.region.hasJapaneseSignals) models.japanSignals[signal.road] else null
                val defaultSig = if (signal.road == SignalRoad.MAIN) models.signalGo else models.signalStop
                val model = finland ?: hongKong ?: japan ?: defaultSig ?: continue
                place(model, signal.foot, signal.along, clearing = 1.5f, tint = white, group = signal.group)
            }
            models.finlandCrossingSign?.let { model ->
                for (sign in markings.crossingSigns) place(model, sign.foot, sign.along, clearing = 1f, tint = white)
            }
            models.finlandGiveWaySign?.let { model ->
                for (sign in markings.giveWaySigns) place(model, sign.foot, sign.along, clearing = 1f, tint = white)
            }
            models.walkModels?.let { walking ->
                val countdown = markings.region.hasCountdownBoxes
                for (walk in markings.walks) {
                    val forward = Point(-walk.facing.z, walk.facing.x)
                    val group = pedestrianGroup(walk.group, walk.road)
                    if (!countdown) {
                        place(walking.plainByRegion(markings.region), walk.foot, forward, clearing = 1f, tint = white, group = group)
                        continue
                    }
                    place(walking.head, walk.foot, forward, clearing = 1f, tint = white, group = group)
                    place(walking.tens, walk.foot, forward, clearing = 0f, tint = white, group = group)
                    place(walking.ones, walk.foot, forward, clearing = 0f, tint = white, group = group)
                }
            }
            val east = originX / Map3DRoadBedEngine.METRE
            val south = originY / Map3DRoadBedEngine.METRE
            fun nearJunction(p: Point): Boolean = markings.junctions.any { distance(it, p) < STOP_CLEAR_OF_JUNCTIONS }
            for (road in roads) {
                val spacing = stopSpacing(road.kind)
                // Decision 2288: none along a bridge.
                if (road.isRamp || road.bridgeLevel != 0 || road.points.size < 2 || spacing == null) continue
                val width = road.kind.width(ramp = false).toDouble()
                val pavement = road.kind.sidewalk().toDouble()
                val start = road.points[0]
                val phase = SwiftMath.map3DRandom(
                    SwiftMath.roundHalfAwayLong(start.x + east).toInt(),
                    SwiftMath.roundHalfAwayLong(start.z + south).toInt(),
                    salt = 355,
                ).toDouble()
                var travelled = 0.0
                for (i in 0 until road.points.size - 1) {
                    val a = road.points[i]
                    val b = road.points[i + 1]
                    val length = distance(a, b)
                    if (length > 0.01) {
                        val along = Point((b.x - a.x) / length, (b.z - a.z) / length)
                        val left = Point(along.z, -along.x)
                        var spot = StrictMath.ceil((travelled - phase * spacing) / spacing) * spacing + phase * spacing
                        while (spot < travelled + length) {
                            val currentSpot = spot
                            spot += spacing
                            val t = currentSpot - travelled
                            val centre = Point(a.x + along.x * t, a.z + along.z * t)
                            if (!inside(centre, road.bounds) || nearJunction(centre)) continue
                            val side = if (SwiftMath.roundHalfAwayLong(currentSpot / spacing) % 2L == 0L) 1.0 else -1.0
                            val forward = if (side > 0.0) Point(-along.x, -along.z) else along
                            fun out(by: Double, ahead: Double = 0.0): Point =
                                Point(centre.x + left.x * by * side + along.x * ahead, centre.z + left.z * by * side + along.z * ahead)
                            val seedX = SwiftMath.roundHalfAwayLong((centre.x + east) * 2.0).toInt()
                            val seedZ = SwiftMath.roundHalfAwayLong((centre.z + south) * 2.0).toInt()
                            val ownSign = when {
                                markings.region.hasFinnishFurniture -> models.finlandBusStop
                                markings.region.hasJapaneseFurniture -> models.japanBusStop
                                else -> null
                            }
                            val sheltered = pavement >= 2.5 && ownSign == null
                            if (ownSign != null) {
                                place(ownSign, out(width / 2.0 + 0.45, ahead = -1.5), forward, clearing = 1f, tint = white)
                                if (markings.region.hasFinnishFurniture && pavement >= FINNISH_SHELTER_PAVEMENT) {
                                    models.finlandShelter?.let { shelter ->
                                        place(
                                            shelter,
                                            out(width / 2.0 + pavement - FINNISH_SHELTER_BACK, ahead = FINNISH_SHELTER_AHEAD),
                                            forward,
                                            clearing = 2.6f,
                                            tint = white,
                                        )
                                    }
                                }
                            } else if (sheltered) {
                                models.busStopShelter?.let { model ->
                                    place(model, out(width / 2.0 + pavement - 1.05), forward, clearing = 3f, tint = white)
                                }
                            } else {
                                models.busStopPole?.let { model ->
                                    place(model, out(width / 2.0 + 0.45, ahead = -1.5), forward, clearing = 1f, tint = white)
                                }
                            }
                            if (streetLifeRegion.hasTaiwanPostBoxes && SwiftMath.map3DRandom(seedX, seedZ, salt = 358) < POST_BOX_SHARE) {
                                models.postBoxes?.let { model ->
                                    place(
                                        model,
                                        out(width / 2.0 + pavement - 0.4, ahead = if (sheltered) -3.6 else -3.0),
                                        forward,
                                        clearing = 1.2f,
                                        tint = white,
                                    )
                                }
                            }
                            val outward = Point(left.x * side, left.z * side)
                            val bicycles = parkedBicycles(
                                pavement,
                                streetLifeRegion,
                                SwiftMath.map3DRandom(seedX, seedZ, salt = 359),
                                SwiftMath.map3DRandom(seedX, seedZ, salt = 360),
                                SwiftMath.map3DRandom(seedX, seedZ, salt = 361),
                            )
                            if (bicycles.isNotEmpty()) {
                                models.bikeRack?.let { rack ->
                                    place(
                                        rack,
                                        out(width / 2.0 + pavement - BICYCLE_RACK_FROM_BACK, ahead = BICYCLE_RACK_AHEAD),
                                        outward,
                                        clearing = 1.5f,
                                        tint = white,
                                    )
                                    for (bike in bicycles) {
                                        val bikeModel = models.bicycleModels[bike.unit] ?: continue
                                        place(
                                            bikeModel,
                                            out(width / 2.0 + pavement - bike.fromBack, ahead = bike.ahead),
                                            outward,
                                            clearing = 0.5f,
                                            tint = white,
                                        )
                                    }
                                }
                            }
                            if (sheltered && !(SwiftMath.map3DRandom(seedX, seedZ, salt = 356) < 0.4f)) continue
                            if (markings.region.hasVendingMachines) {
                                models.vending?.let { model ->
                                    val tint = pick(VENDING_COLOURS, SwiftMath.map3DRandom(seedX, seedZ, salt = 357))
                                    place(
                                        model,
                                        out(width / 2.0 + pavement - 0.6, ahead = if (pavement >= 2.5) 3.4 else 0.0),
                                        forward,
                                        clearing = 1.2f,
                                        tint = tint,
                                    )
                                }
                            }
                        }
                    }
                    travelled += length
                }
            }
        }

        fun addStreetNameSigns(markings: RoadMarkings) {
            for (sign in markings.streetNames) {
                if (!(roadRise(sign.foot, null, false).rise < PROP_RISE)) continue
                val along = Vec3(sign.along.x.toFloat(), 0f, sign.along.z.toFloat()).normalized ?: continue
                val text = glyphLayout(sign.name)
                if (text.width <= 0) continue
                val foot = furnitureFoot(sign.foot, false) ?: continue
                clearStreetFurniture(foot, 1f)
                closeMeshAt(foot) { mesh -> addStreetNameSign(mesh, foot, along, text) }
            }
        }
    }

    fun addStreetNameSign(mesh: Mesh, foot: Vec3, along: Vec3, text: GlyphLayout) {
        val grid = BOARD_GLYPHS_GRID.toFloat()
        val cell = SwiftMath.min(
            STREET_NAME_LETTERS / grid,
            (STREET_NAME_PLATE_LONGEST - 2f * STREET_NAME_MARGIN) / text.width.toFloat(),
        )
        val length = SwiftMath.max(STREET_NAME_PLATE_SHORTEST, text.width.toFloat() * cell + 2f * STREET_NAME_MARGIN)
        val height = STREET_NAME_PLATE_HEIGHT
        val depth = STREET_NAME_PLATE_DEPTH
        mesh.addBox(
            base = foot,
            forward = along,
            length = 0.06f,
            width = 0.06f,
            height = STREET_NAME_PLATE_FOOT + height,
            top = Color.STEEL,
            side = Color.STEEL,
        )
        val plate = foot + Vec3(0f, STREET_NAME_PLATE_FOOT, 0f)
        mesh.addBox(
            base = plate,
            forward = along,
            length = length,
            width = depth,
            height = height,
            top = Color.CANOPY,
            side = Color.CANOPY,
        )
        for (side in listOf(1f, -1f)) {
            val out = Vec3(-along.z * side, 0f, along.x * side)
            val right = Vec3(out.z, 0f, -out.x)
            val face = plate + out * (depth / 2f + 0.004f)
            fun quad(x0: Float, y0: Float, x1: Float, y1: Float) {
                fun corner(x: Float, y: Float): Vec3 = face + right * x + Vec3(0f, y, 0f)
                mesh.addQuad(corner(x0, y0), corner(x1, y0), corner(x1, y1), corner(x0, y1), color = Color.SIDEWALK)
            }
            val half = length / 2f
            val edge = STREET_NAME_EDGE
            val inset = 0.015f
            quad(-half + inset, height - inset - edge, half - inset, height - inset)
            quad(-half + inset, inset, half - inset, inset + edge)
            quad(-half + inset, inset + edge, -half + inset + edge, height - inset - edge)
            quad(half - inset - edge, inset + edge, half - inset, height - inset - edge)
            val left = -text.width.toFloat() * cell / 2f
            val top = height / 2f + grid * cell / 2f
            for (r in text.rectangles) {
                val x0 = left + r.x.toFloat() * cell
                val y1 = top - r.y.toFloat() * cell
                quad(x0, y1 - r.height.toFloat() * cell, x0 + r.width.toFloat() * cell, y1)
            }
        }
    }

    // endregion
}
