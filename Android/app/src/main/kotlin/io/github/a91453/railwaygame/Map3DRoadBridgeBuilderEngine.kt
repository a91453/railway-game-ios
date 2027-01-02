package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.BaseMapInput
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Dir
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ElevatedLook
import io.github.a91453.railwaygame.Map3DRoadBedEngine.GroundRoad
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadBed
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadGradeProfile
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadRiseResult
import io.github.a91453.railwaygame.Map3DRoadBedEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.TrackCover
import io.github.a91453.railwaygame.Map3DRoadBedEngine.TrackPiece
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vec3
import io.github.a91453.railwaygame.Map3DRoadBedEngine.WorldPoint2D
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2219 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadBridgeBuilder.swift`,
 * Decisions 375 / 391 / 607 / 822 / 834 / 865 / 869 / 873 / 876 / 944 / 1033 / 1051 / 1059 /
 * 1065 / 1196 / 1764 / 1790 / 1846 / 2342): bridge deck union-find, track/road/water/landmark clearances,
 * ramp distance Dijkstra, end dips, multi-level deck heights, track-crossing joins, spread ramps,
 * side-street joins, deck/piece/road rise queries, multi-level hand-over, and adjacent-road checks.
 * As Swift's `bridgeDecks(of:frame:)` does, [Builder.bridgeDecks] lays the parapets' street lights when the
 * decks are done (`Map3DRoadParapetLamps.swift`, decision 2342): [RoadBridges.parapetLights] (decision 2447).
 *
 * Decision 2362: the decks' expansion joints too (`Map3DRoadExpansionJoints.swift`, decision 2336, and
 * where `addRoadBridges(_:look:)` in `Map3DRoadBridgePiers.swift` asks for them).
 *
 * Decision 2384: decks held at their height over the sea. Decision 2425: and the narrow water under the
 * bridges (`addChannels(under:others:into:)`), which the road piers ([Map3DRoadBridgePiersEngine]) stand
 * clear of; no deck's height reads it.
 *
 * Pure deterministic JVM 17 rules only — no `HashMap`/`HashSet`, no wall-clock or UUID APIs.
 */
internal object Map3DRoadBridgeBuilderEngine {
    // region Constants (locked against Map3DRoadBridges / Map3DRoadBridgeBuilder / Map3DCrossings / Map3DRoadJunctions)

    const val EMBANKMENT: Float = 1f
    const val CELL: Double = 32.0
    const val JOIN: Double = 1.5
    const val ALONGSIDE: Double = 6.0
    const val LEVEL_GAP: Float = 0.5f
    const val LONGEST_LEVEL: Double = 150.0
    const val RAMP_SAMPLE: Double = 5.0
    const val CROSSING_SINE: Double = 0.34
    const val LEVEL_RISE: Float = 6f
    const val FIRST_LEVEL: Float = 9f
    const val MAX_LEVEL: Int = 5
    const val CULVERT: Double = 20.0
    const val PLATEAU: Float = 150f

    /** Decision 2384: how far over the ground a deck held level from uphill may stand unless it did before, metres. */
    const val ABSOLUTE_CAP: Float = 40f

    /** Decision 2384: the height over the ground a deck keeps where it is held level from downhill, metres. */
    const val ABSOLUTE_KEEP: Float = 5f

    /** Decision 2384: of what a deck is held higher by, how much goes on along its link roads, metres, giving way by [SLACK_GRADE]. */
    const val SLACK_MOST: Float = 1.5f
    const val SLACK_GRADE: Double = 0.01
    const val LIFT_SPACING: Double = 50.0
    const val WET_SQUARE: Double = 20.0
    const val WET_FLAT: Float = 15f
    const val OVER_WATER: Float = 6f
    const val WIDE_WATER: Double = 50.0
    const val WET_SPACING: Double = 10.0

    /** Decision 2384: the longest run of water along a bridge its piers stand clear of, metres. */
    const val NARROW_WATER: Double = 80.0

    /** Decision 2384: how far each side of a bridge's line its narrow water is taken to reach, metres. */
    const val CHANNEL_SIDE: Double = Map3DRoadBridgePiersEngine.TWIN_MERGE_REACH.toDouble() / 2.0
    const val DIP_CLEAR: Double = 10.0
    const val LINK_STEP: Float = 0.1f
    const val LINK_LANDS: Double = 20.0
    const val LINK_STOREY: Float = 4.8f
    const val CONTROL_REACH: Double = 8.0
    const val CONTROL_FLAT: Float = 35f
    const val OVER_TRACK: Float = Trenches.BRIDGE_DEPTH + 1.6f + 0.04f
    const val UNDER_VIADUCT: Float = 1.8f + 4.6f
    const val LONGEST_RAMP: Float = 420f
    const val BESIDE: Float = 1.5f
    const val SAME_LINE: Double = 0.3
    const val ALONG_TRACK: Double = 0.866

    const val BED_DROP: Float = Map3DRoadBedEngine.BED_DROP
    const val BED_BOTTOM: Float = 4.6f
    const val EMBEDDED_FLUSH_REACH: Float = 3.0f
    const val SUSPENSION_CORRIDOR: Float = 30f
    const val ARCH_ROAD_OVER: Float = 0.15f
    const val EMBEDDED_WIDTH: Float = 2.9f

    // Map3DRoadJunctions constants
    const val SPREAD_RISE: Float = 0.25f
    const val LONGEST_TAPER: Double = 150.0
    const val UNDER_DECK: Float = 5.5f
    const val STEEPEST_SPREAD: Float = 0.12f
    const val SIDE_STREET_RISE_MIN: Float = 0.5f
    const val SIDE_STREET_RISE_MAX: Float = 4.5f
    const val SIDE_STREET_STEP: Float = 2f

    // Expansion joints (`Map3DRoadExpansionJoints`, decision 2336)
    /** How far a joint keeps from the deck's ends, in spans: the abutment there has its own. */
    const val JOINT_END_SPANS: Double = 1.5
    /** A joint's strip along the road, metres. */
    const val JOINT_WIDTH: Float = 0.4f
    /** How high it lies over the bed and the deck's rise: 6 mm over the lane lines. */
    const val JOINT_LIFT: Float = Map3DRealGroundEngine.CENTRE_LINE_LIFT + 0.006f
    /** Steel, darkened by the road's dirt. */
    val JOINT_COLOUR: UInt = Map3DRoadBedEngine.Color.shaded(Map3DRoadBedEngine.Color.STEEL, 0.8f)
    /** Two triangles over [ExpansionJoint.corners], seen from above. */
    val JOINT_TRIANGLES: List<Int> = listOf(0, 1, 2, 0, 2, 3)

    data class TallestBridge(val name: String, val latitude: Double, val longitude: Double, val deck: Float)

    val TALLEST_FREEWAY_BRIDGES: List<TallestBridge> = listOf(
        TallestBridge("國六 國姓高架橋 P11", 23.987_28, 120.794_28, 265.55f),
        TallestBridge("國五 烏塗溪橋 P3", 24.988_46, 121.658_69, 165.53f),
        TallestBridge("國五 潭邊高架橋 P3", 25.012_25, 121.644_06, 143.66f),
        TallestBridge("國三 西湖溪橋 PN2", 24.558_42, 120.754_99, 63.72f),
        TallestBridge("國一 泰山林口雙層橋 P328", 25.062_71, 121.394_31, 169.19f),
    )

    // endregion

    // region Data models

    enum class Crossing {
        LEVEL,
        UNDER_VIADUCT,
        OVER_DEEP_CUTTING,
        OVER_CUTTING,
        OVER_EMBANKMENT,
        UNDER_EMBANKMENT,
        ALONGSIDE,
    }

    data class Meeting(val crossing: Crossing, val point: Point, val rail: Float, val ground: Float)

    /**
     * Decision 2256: [level] is the levels it holds, null for all: a floor, the bridges of this level and
     * higher; a ceiling, those lower than this one (which rides over a viaduct itself).
     */
    data class Bound(val point: Point, val height: Float, val isFloor: Boolean, val flat: Float = 0f, val level: Int? = null)

    /**
     * Decision 2384: [base] is the drawn ground at [point], metres over the sea, which [rise] stands on.
     * A reference point handed to [Builder.bridgeDecks] has none yet: it is measured there.
     */
    data class Lift(val point: Point, val rise: Float, val base: Float = Float.NEGATIVE_INFINITY)

    /**
     * Decision 2384: where a deck may stand no higher than [height], metres over the sea, going up from there at
     * its grade, unless its height over its own ground is more: where a bridge of it comes down to the ground,
     * and where it would stand [ABSOLUTE_CAP] up.
     */
    data class Limit(val point: Point, val height: Float)

    /** Decision 2256: [controls] are where a reference says the road stands up on a viaduct. */
    data class Deck(
        val lifts: List<Lift>,
        val grade: Float,
        val bounds: List<Bound>,
        val controls: List<Lift> = emptyList(),
        val limits: List<Limit> = emptyList(),
    )

    /** Decision 2384: [slack] is how much higher than its deck there it is taken to come down from, metres. */
    data class RampSample(val along: Double, val down: Double, val up: Double, val slack: Float = 0f)

    data class Ramp(val samples: List<RampSample>)

    data class LiftedSample(val along: Double, val rise: Float)

    data class Dip(val from: Double, val drop: Float, val flat: Double, val grade: Float)

    data class Piece(
        val kind: RoadKind,
        val points: List<Point>,
        val deck: Int,
        var opensFirst: Boolean = false,
        var opensLast: Boolean = false,
        var isRamp: Boolean = false,
        var ramp: Ramp? = null,
        var level: Int = 1,
        var ceiling: Float? = null,
        var lifted: List<LiftedSample> = emptyList(),
        val dips: MutableList<Dip> = mutableListOf(),
        /** Decision 2342 (LINK-ON-LINK): how high it stands to stay on the road it lies on. */
        var held: List<LiftedSample> = emptyList(),
    ) {
        fun hold(at: Double): Float {
            if (held.size < 2) return 0f
            var index = 1
            while (index < held.size - 1 && held[index].along < at) index += 1
            val before = held[index - 1]
            val after = held[index]
            val t = if (after.along > before.along) {
                SwiftMath.min(SwiftMath.max((at - before.along) / (after.along - before.along), 0.0), 1.0).toFloat()
            } else {
                0f
            }
            return before.rise + (after.rise - before.rise) * t
        }

        fun levelCap(at: Double): Float {
            val ceilVal = ceiling ?: Float.POSITIVE_INFINITY
            val first = lifted.firstOrNull() ?: return ceilVal
            var index = 1
            while (index < lifted.size - 1 && lifted[index].along < at) index += 1
            if (lifted.size < 2) return SwiftMath.max(ceilVal, first.rise)
            val before = lifted[index - 1]
            val after = lifted[index]
            val t = if (after.along > before.along) {
                SwiftMath.min(SwiftMath.max((at - before.along) / (after.along - before.along), 0.0), 1.0).toFloat()
            } else {
                0f
            }
            return SwiftMath.max(ceilVal, before.rise + (after.rise - before.rise) * t)
        }

        fun dip(at: Double): Float {
            var dip = 0f
            for (mark in dips) {
                dip = SwiftMath.max(dip, SwiftMath.min(mark.drop, mark.drop - mark.grade * (abs(at - mark.from) - mark.flat).toFloat()))
            }
            return dip
        }

        fun travelled(to: Point): Double {
            var bestDist = Double.POSITIVE_INFINITY
            var bestAlong = 0.0
            var travelled = 0.0
            for (i in 0 until points.size - 1) {
                val a = points[i]
                val b = points[i + 1]
                val length = sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))
                val on = SwiftMath.nearest(to, a, b)
                if (on.distance < bestDist) {
                    bestDist = on.distance
                    bestAlong = travelled + sqrt((on.point.x - a.x) * (on.point.x - a.x) + (on.point.z - a.z) * (on.point.z - a.z))
                }
                travelled += length
            }
            return bestAlong
        }

        fun point(along: Double): Point {
            var travelled = 0.0
            for (i in 0 until points.size - 1) {
                val a = points[i]
                val b = points[i + 1]
                val length = sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))
                if (travelled + length >= along && length > 1e-9) {
                    val t = SwiftMath.max(along - travelled, 0.0) / length
                    return Point(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t)
                }
                travelled += length
            }
            return points[points.size - 1]
        }
    }

    data class SegmentRef(val piece: Int, val index: Int)
    data class RoadSegRef(val road: Int, val index: Int)
    data class WaySpan(val from: Double, val to: Double)
    data class Opening(val point: Point, val half: Float)

    data class End(
        val point: Point,
        val outward: Point,
        val half: Float,
        val rise: Float,
        val grade: Float,
        var plateau: Float = 0f,
        var roads: List<RoadSegRef> = emptyList(),
        var ways: List<WaySpan> = emptyList(),
    )

    data class Join(
        val point: Point,
        val along: Point,
        val half: Float,
        val height: Float,
        val plateau: Float,
        val grade: Float,
        val reach: Float,
        var roads: List<RoadSegRef> = emptyList(),
        var ways: List<WaySpan> = emptyList(),
        var isBridge: Boolean = true,
    )

    data class RampWaySegment(val road: Int, val index: Int, val from: Double, val to: Double)
    data class RampWaysResult(val ways: List<RampWaySegment>, val merge: Double?)

    /** Decision 2384: narrow water along a bridge's line from [a] to [b], as far as [CHANNEL_SIDE] each side of it. */
    data class Channel(val a: Point, val b: Point)

    /**
     * Decision 2447: what `addRoadParapetLamps(_:)` adds to a scene: the [lamps] on the decks' parapets, their
     * [meshes] by chunk, for the full detail alone, and the [pools] of their light on the decks after dark, a
     * lamp's each. The pools are at the decks' heights already: whoever draws them lays none on the ground.
     */
    class ParapetLights(
        val lamps: List<Map3DRoadParapetLampsEngine.Lamp>,
        val meshes: Map<ChunkKey, Map3DRoadBedEngine.Mesh>,
        val pools: List<Map3DRealGroundEngine.PoolEmit>,
    ) {
        companion object {
            val NONE = ParapetLights(emptyList(), emptyMap(), emptyList())
        }
    }

    class RoadBridges(
        val pieces: MutableList<Piece> = mutableListOf(),
        val decks: MutableList<Deck> = mutableListOf(),
        val ends: MutableList<End> = mutableListOf(),
        var segments: MutableMap<ChunkKey, MutableList<SegmentRef>> = LinkedHashMap(),
        val endCells: MutableMap<ChunkKey, MutableList<Int>> = LinkedHashMap(),
        var grounds: List<GroundRoad> = emptyList(),
        val groundCells: MutableMap<ChunkKey, MutableList<RoadSegRef>> = LinkedHashMap(),
        val groundPoints: MutableMap<ChunkKey, MutableList<RoadSegRef>> = LinkedHashMap(),
        val joins: MutableList<Join> = mutableListOf(),
        val joinCells: MutableMap<ChunkKey, MutableList<Int>> = LinkedHashMap(),
        var openings: List<Opening> = emptyList(),
        val crossings: MutableMap<Crossing, Int> = LinkedHashMap(),
        val meetings: MutableList<Meeting> = mutableListOf(),
        /** Decision 2384: the narrow water under the bridges, by the [CELL] squares each stretch reaches: where no pier stands. */
        val channels: MutableMap<ChunkKey, MutableList<Channel>> = LinkedHashMap(),
        /** Decision 2447: the street lights on the decks' parapets. */
        var parapetLights: ParapetLights = ParapetLights.NONE,
    ) {
        val isEmpty: Boolean get() = pieces.isEmpty() && joins.isEmpty()

        /** Exact port of `isOverNarrowWater(x:z:within:)` (decision 2384): whether ([x], [z]) lies in narrow water under a bridge, or [within] metres of it. */
        fun isOverNarrowWater(x: Float, z: Float, within: Float): Boolean {
            if (channels.isEmpty()) return false
            val px = x.toDouble()
            val pz = z.toDouble()
            val room = within.toDouble()
            return channels[key(px, pz)].orEmpty().any { channel ->
                val dx = channel.b.x - channel.a.x
                val dz = channel.b.z - channel.a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 1e-6)) return@any false
                val along = ((px - channel.a.x) * dx + (pz - channel.a.z) * dz) / length
                val across = abs((px - channel.a.x) * dz - (pz - channel.a.z) * dx) / length
                along >= -room && along <= length + room && across <= CHANNEL_SIDE + room
            }
        }

        fun runOn(from: Point, axis: Point, reach: Double, first: List<Int> = emptyList()): List<RoadSegRef> {
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            val met = LinkedHashSet(first)
            val frontier = mutableListOf<Point>()
            if (first.isEmpty()) {
                frontier.add(from)
            } else {
                for (road in first) {
                    val pts = grounds[road].points
                    if (dist(pts[0], from) <= reach) frontier.add(pts[0])
                    if (dist(pts[pts.size - 1], from) <= reach) frontier.add(pts[pts.size - 1])
                }
            }
            var next = 0
            while (next < frontier.size) {
                val q = frontier[next]
                next += 1
                for ((road, index) in groundPoints[key(q.x, q.z)].orEmpty()) {
                    if (met.contains(road)) continue
                    val line = grounds[road].points
                    if (!(dist(line[index], q) <= JOIN)) continue
                    val leaves = listOf(-1, 1).any { step ->
                        var other = index + step
                        while (other + step in line.indices && dist(line[other], line[index]) < 5.0) other += step
                        if (other !in line.indices) return@any false
                        val length = dist(line[other], line[index])
                        length > 0.01 && abs((line[other].x - line[index].x) * axis.x + (line[other].z - line[index].z) * axis.z) / length >= 0.9
                    }
                    if (!leaves) continue
                    met.add(road)
                    if (dist(line[0], from) <= reach) frontier.add(line[0])
                    if (dist(line[line.size - 1], from) <= reach) frontier.add(line[line.size - 1])
                }
            }
            val out = mutableListOf<RoadSegRef>()
            for (road in met.sorted()) {
                val line = grounds[road].points
                val pad = half(grounds[road].kind).toDouble()
                for (i in 1 until line.size) {
                    if (SwiftMath.nearest(from, line[i - 1], line[i]).distance <= reach + pad) {
                        out.add(RoadSegRef(road, i))
                    }
                }
            }
            return out
        }

        fun rampWays(from: Point, axis: Point, reach: Double, first: List<Int> = emptyList()): RampWaysResult {
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            val found = LinkedHashMap<Int, LinkedHashMap<Int, WaySpan>>()
            data class FrontierItem(val point: Point, val way: Double, val heading: Point, val road: Int?, val end: Boolean)
            val frontier = mutableListOf<FrontierItem>()
            var merge: Double? = null

            fun heading(line: List<Point>, index: Int, step: Int): Point? {
                var other = index + step
                while (other + step in line.indices && dist(line[other], line[index]) < 5.0) other += step
                if (other !in line.indices) return null
                val length = dist(line[other], line[index])
                if (!(length > 0.01)) return null
                return Point((line[other].x - line[index].x) / length, (line[other].z - line[index].z) / length)
            }

            fun keep(road: Int, segment: Int, pair: WaySpan): Boolean {
                val kept = found[road]?.get(segment)
                if (kept != null && SwiftMath.min(kept.from, kept.to) <= SwiftMath.min(pair.from, pair.to) + 1e-6) return false
                found.getOrPut(road) { LinkedHashMap() }[segment] = pair
                return true
            }

            fun walk(road: Int, fromIndex: Int, step: Int, way: Double, back: Double = 0.0) {
                val line = grounds[road].points
                var travelled = way
                var at = fromIndex
                if (back > 0.0 && (at - step) in line.indices) {
                    val length = dist(line[at - step], line[at])
                    keep(
                        road,
                        if (step > 0) at else at - step,
                        if (step > 0) WaySpan(travelled - length, travelled) else WaySpan(travelled, travelled - length),
                    )
                    if (travelled <= reach) {
                        val behind = heading(line, at, -step)
                        if (behind != null) {
                            frontier.add(FrontierItem(line[at], travelled, Point(-behind.x, -behind.z), road, (at + step) !in line.indices))
                        }
                    }
                }
                while ((at + step) in line.indices && travelled <= reach) {
                    val next = at + step
                    val length = dist(line[at], line[next])
                    val improved = keep(
                        road,
                        if (step > 0) next else at,
                        if (step > 0) WaySpan(travelled, travelled + length) else WaySpan(travelled + length, travelled),
                    )
                    travelled += length
                    at = next
                    if (!improved) return
                    if (travelled <= reach) {
                        val b = heading(line, at, -step)
                        if (b != null) {
                            frontier.add(FrontierItem(line[at], travelled, Point(-b.x, -b.z), road, (at + step) !in line.indices))
                        }
                    }
                }
            }

            if (first.isEmpty()) {
                frontier.add(FrontierItem(from, 0.0, axis, null, true))
            } else {
                for (road in first) {
                    val line = grounds[road].points
                    if (line.size < 2) continue
                    var bestDist = Double.POSITIVE_INFINITY
                    var bestIndex = 1
                    var bestPoint = line[0]
                    for (index in 1 until line.size) {
                        val on = SwiftMath.nearest(from, line[index - 1], line[index])
                        if (on.distance < bestDist) {
                            bestDist = on.distance
                            bestIndex = index
                            bestPoint = on.point
                        }
                    }
                    for ((index, step) in listOf(bestIndex to 1, (bestIndex - 1) to -1)) {
                        val length = dist(bestPoint, line[index])
                        val out = if (length > 0.01) {
                            Point((line[index].x - bestPoint.x) / length, (line[index].z - bestPoint.z) / length)
                        } else {
                            heading(line, index, step)
                        } ?: continue
                        if (!(out.x * axis.x + out.z * axis.z >= 0.9)) continue
                        walk(road, index, step, bestDist + length, back = length)
                    }
                }
            }
            var next = 0
            while (next < frontier.size) {
                val q = frontier[next]
                next += 1
                for ((road, index) in groundPoints[key(q.point.x, q.point.z)].orEmpty()) {
                    if (road == q.road) continue
                    val line = grounds[road].points
                    val gap = dist(line[index], q.point)
                    if (!(gap <= JOIN)) continue
                    val link = grounds[road].isRamp
                    val inside = index != 0 && index != line.size - 1
                    if (!(link || q.end || !inside)) continue
                    for (step in listOf(-1, 1)) {
                        val leaves = heading(line, index, step) ?: continue
                        if (!(link || leaves.x * q.heading.x + leaves.z * q.heading.z >= 0.9)) continue
                        if (q.road != null && q.end && !link && inside) {
                            val back = heading(line, index, -step)
                            if (back != null && back.x * q.heading.x + back.z * q.heading.z <= -0.9) {
                                val cand = q.way + gap
                                merge = if (merge == null) cand else SwiftMath.min(merge, cand)
                                continue
                            }
                        }
                        walk(road, index, step, q.way + gap)
                    }
                }
            }
            val ways = mutableListOf<RampWaySegment>()
            for (road in found.keys.sorted()) {
                val segMap = found[road] ?: continue
                for (index in segMap.keys.sorted()) {
                    val pair = segMap[index] ?: continue
                    if (SwiftMath.min(pair.from, pair.to) <= reach) {
                        ways.add(RampWaySegment(road, index, pair.from, pair.to))
                    }
                }
            }
            return RampWaysResult(ways, merge)
        }

        fun rampWay(end: End, at: Point, along: Dir?): Double? = wayAlong(end.roads, end.ways, at, along)

        fun wayAlong(roads: List<RoadSegRef>, ways: List<WaySpan>, at: Point, along: Dir?): Double? {
            val cell = groundCells[key(at.x, at.z)].orEmpty()
            var nearest = Double.POSITIVE_INFINITY
            for ((number, index) in cell) {
                val line = grounds[number].points
                val a = line[index - 1]
                val b = line[index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 1e-6)) continue
                if (along != null && abs(dx * along.x + dz * along.z) / length < 0.9) continue
                nearest = SwiftMath.min(nearest, SwiftMath.nearest(at, a, b).distance)
            }
            var bestDot = 0.0
            if (along != null) {
                for ((number, index) in cell) {
                    val line = grounds[number].points
                    val a = line[index - 1]
                    val b = line[index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (!(length > 1e-6)) continue
                    val dot = abs(dx * along.x + dz * along.z) / length
                    if (!(dot >= 0.9 && SwiftMath.nearest(at, a, b).distance <= nearest + 0.25)) continue
                    bestDot = SwiftMath.max(bestDot, dot)
                }
            }
            var best: Double? = null
            val n = minOf(roads.size, ways.size)
            for (k in 0 until n) {
                val segment = roads[k]
                val way = ways[k]
                val road = grounds[segment.road]
                val a = road.points[segment.index - 1]
                val b = road.points[segment.index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val squared = dx * dx + dz * dz
                if (!(squared > 1e-9)) continue
                val off = SwiftMath.nearest(at, a, b).distance
                if (!(off <= half(road.kind, ramp = road.isRamp).toDouble() + 0.5 && off <= nearest + 0.25)) continue
                if (along != null) {
                    val dot = abs(dx * along.x + dz * along.z) / sqrt(squared)
                    if (!(dot >= 0.9 && dot >= bestDot - 0.005)) continue
                }
                val t = SwiftMath.min(SwiftMath.max(((at.x - a.x) * dx + (at.z - a.z) * dz) / squared, 0.0), 1.0)
                val here = abs(way.from + (way.to - way.from) * t)
                best = if (best == null) here else SwiftMath.min(best, here)
            }
            return best
        }

        fun isOn(p: Point, roads: List<RoadSegRef>): Boolean =
            roads.any { segment ->
                val road = grounds[segment.road]
                val line = road.points
                SwiftMath.nearest(p, line[segment.index - 1], line[segment.index]).distance <=
                    half(road.kind, ramp = road.isRamp).toDouble() + 0.5
            }

        fun points(of: Int, from: Double, forward: Boolean): List<Point> {
            val line = grounds[of].points
            val low = SwiftMath.floorInt(from)
            val share = from - low.toDouble()
            val start = if (low + 1 < line.size && share > 0.0) {
                val a = line[low]
                val b = line[low + 1]
                Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
            } else {
                line[minOf(low, line.size - 1)]
            }
            val rest = if (forward) {
                val startIdx = minOf(low + 1, line.size)
                line.subList(startIdx, line.size)
            } else {
                val endIdx = minOf(low, line.size - 1)
                val rev = line.subList(0, endIdx + 1).asReversed()
                if (share > 0.0) rev else rev.drop(1)
            }
            return listOf(start) + rest
        }
    }

    data class SuspensionBridgeInput(
        val roadClearance: Float?,
        val span: Float,
        val hungLower: Float,
        val hungUpper: Float,
        val pointAt: (along: Float, across: Float) -> Vec3,
        /** Decision 2447: from one anchorage to the other, where its road has no parapet lights. */
        val stretch: Map3DRoadParapetLampsEngine.SuspensionStretch,
    )

    data class ArchBridgeInput(
        val half: Float,
        val top: Float,
        val middle: Vec3,
        val piers: List<Float> = emptyList(),
        val pointAt: (along: Float) -> Vec3,
        val covers: (x: Float, z: Float) -> Boolean,
    )

    data class DeckCandidate(val deck: Int, val distance: Double, val piece: Int)

    /**
     * Decision 2336: one expansion joint, [station] metres along road number [road]: its strip's four corners on
     * the deck. Drawn close up only, with the road markings (`Map3DFarDetail.roadMarkings`), in [JOINT_COLOUR].
     */
    data class ExpansionJoint(val road: Int, val station: Double, val at: Point, val corners: List<Vec3>)

    // endregion

    // region Static rules (Map3DRoadBridges & Map3DCrossings)

    fun key(x: Double, z: Double): ChunkKey =
        ChunkKey(SwiftMath.floorInt(x / CELL), SwiftMath.floorInt(z / CELL))

    fun rise(ofLevel: Int): Float =
        FIRST_LEVEL + LEVEL_RISE * (minOf(maxOf(ofLevel, 1), MAX_LEVEL) - 1).toFloat()

    fun grade(kind: RoadKind): Float = when (kind) {
        RoadKind.MOTORWAY, RoadKind.TRUNK -> 0.05f
        RoadKind.PRIMARY, RoadKind.SECONDARY, RoadKind.TERTIARY -> 0.06f
        RoadKind.MINOR, RoadKind.SERVICE -> 0.08f
    }

    fun rampGrade(kind: RoadKind): Float = SwiftMath.max(grade(kind), 0.07f)

    fun sideStreetGrade(kind: RoadKind): Float = when (kind) {
        RoadKind.MOTORWAY, RoadKind.TRUNK -> 0.05f
        RoadKind.PRIMARY, RoadKind.SECONDARY -> 0.06f
        RoadKind.TERTIARY -> 0.08f
        RoadKind.MINOR, RoadKind.SERVICE -> 0.11f
    }

    fun half(kind: RoadKind): Float = kind.width(ramp = false) / 2f + kind.sidewalk()

    fun half(kind: RoadKind, ramp: Boolean): Float = if (ramp) kind.width(ramp = true) / 2f else half(kind)

    /** Exact port of `Map3DRoadExpansionJoints.spans(of:isRamp:)`: how many spans go between two joints. */
    fun jointSpans(kind: RoadKind, isRamp: Boolean): Int =
        if (!isRamp && (kind == RoadKind.MOTORWAY || kind == RoadKind.TRUNK)) 4 else 3

    /**
     * Exact port of `Map3DRoadExpansionJoints.stations(from:to:spacing:spans:)`: the joints of a deck clear of
     * the ground from [start] to [end], metres along its road, with a pier in the middle of each [spacing].
     */
    fun jointStations(start: Double, end: Double, spacing: Double, spans: Int): List<Double> {
        if (!(spacing > 0.0 && spans > 0 && end - start >= spans.toDouble() * spacing)) return emptyList()
        val margin = JOINT_END_SPANS * spacing
        val from = (StrictMath.ceil((start + margin) / spacing - 0.5) + 0.5) * spacing
        val step = spans.toDouble() * spacing
        val found = mutableListOf<Double>()
        var number = 0
        while (from + number.toDouble() * step <= end - margin) {
            found.add(from + number.toDouble() * step)
            number += 1
        }
        return found
    }

    fun merged(grade: Float, rise: Float, plateau: Float, merge: Double?): Float {
        if (merge == null || !(grade > 0f)) return grade
        val fall = merge.toFloat() - plateau
        if (!(fall >= 10f && rise / grade > fall)) return grade
        return rise / fall
    }

    fun wideWater(wet: List<Point>): List<Point> {
        val runs = mutableListOf<MutableList<Point>>()
        for (p in wet) {
            val lastRun = runs.lastOrNull()
            val last = lastRun?.lastOrNull()
            if (last != null && sqrt((p.x - last.x) * (p.x - last.x) + (p.z - last.z) * (p.z - last.z)) <= WET_SPACING * 1.5) {
                lastRun.add(p)
            } else {
                runs.add(mutableListOf(p))
            }
        }
        val out = mutableListOf<Point>()
        for (run in runs) {
            if (run.size.toDouble() * WET_SPACING >= WIDE_WATER) out.addAll(run)
        }
        return out
    }

    /** Exact port of `waterRuns(_:)`: [wet] cut where two points lie more than a spacing and a half apart. */
    fun waterRuns(wet: List<Point>): List<List<Point>> {
        val runs = mutableListOf<MutableList<Point>>()
        for (p in wet) {
            val last = runs.lastOrNull()?.last()
            if (last != null && sqrt((p.x - last.x) * (p.x - last.x) + (p.z - last.z) * (p.z - last.z)) <= WET_SPACING * 1.5) {
                runs.last().add(p)
            } else {
                runs.add(mutableListOf(p))
            }
        }
        return runs
    }

    /** Exact port of `narrowWater(_:)` (decision 2384): of [wet], the points in runs of [NARROW_WATER] or less. */
    fun narrowWater(wet: List<Point>): List<Point> =
        waterRuns(wet).filter { it.size.toDouble() * WET_SPACING <= NARROW_WATER }.flatten()

    fun ridesOver(a: Point, b: Point, level: Int, track: TrackPiece, room: Float): Boolean {
        val dx = b.x - a.x
        val dz = b.z - a.z
        val tx = (track.b.x - track.a.x).toDouble()
        val tz = (track.b.z - track.a.z).toDouble()
        val lengths = sqrt(dx * dx + dz * dz) * sqrt(tx * tx + tz * tz)
        if (!(lengths > 1e-9)) return false
        if (level <= 1 && room >= 0f) return false
        // Decision 2256: one crossing the track goes the way nearer its own level.
        if (!(abs(dx * tx + dz * tz) / lengths >= ALONG_TRACK)) {
            val over = room + track.underViaduct + OVER_TRACK
            return level > 1 && rise(level) - room > over - rise(level)
        }
        return rise(level) > room
    }

    fun trenchRim(bed: Float, ground: Float): Float = Trenches.FLOOR_REACH + ground - bed + Trenches.FLOOR_DROP

    fun roadMeetsTrack(
        sine: Float,
        viaduct: Boolean,
        bed: Float,
        ground: Float,
        roadLift: Float,
        inTrench: () -> Boolean,
    ): Crossing {
        if (!(sine >= 0.5f)) return Crossing.ALONGSIDE
        if (viaduct) return Crossing.UNDER_VIADUCT
        if (!bed.isFinite() || !ground.isFinite()) return Crossing.LEVEL
        if (bed <= ground - OVER_TRACK) return Crossing.OVER_DEEP_CUTTING
        if (trenchRim(bed, ground) > 0f && inTrench()) return Crossing.OVER_CUTTING
        if (!(bed - ground >= EMBANKMENT)) return Crossing.LEVEL
        return if (bed - ground >= UNDER_VIADUCT + roadLift) Crossing.UNDER_EMBANKMENT else Crossing.OVER_EMBANKMENT
    }

    fun handsOver(own: List<DeckCandidate>, candidates: List<DeckCandidate>, bridges: RoadBridges, at: Point): Boolean {
        if (own.size >= candidates.size || own.isEmpty()) return false
        var one = own[0]
        for (i in 1 until own.size) if (own[i].distance < one.distance) one = own[i]
        if (!own.all { it.piece == one.piece }) return false
        fun apart(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
        fun ends(piece: Int): List<Point> {
            val pts = bridges.pieces[piece].points
            if (pts.isEmpty()) return emptyList()
            return listOf(pts[0], pts[pts.size - 1])
        }
        return ends(one.piece).any { end ->
            apart(at, end) <= one.distance + 0.01 && candidates.any { other ->
                other.deck == one.deck &&
                    bridges.pieces[other.piece].level != bridges.pieces[one.piece].level &&
                    ends(other.piece).any { apart(it, end) <= JOIN }
            }
        }
    }

    fun bridgesNear(bridges: RoadBridges, key: ChunkKey, decks: Boolean, ends: Boolean, joins: Boolean): RoadBridges {
        if (decks && bridges.segments[key] != null) return bridges
        if (ends && bridges.endCells[key] != null) return bridges
        if (joins && bridges.joinCells[key] != null) return bridges
        return NO_BRIDGES
    }

    /** Only ever read: asked for at every point of every road with no bridge near. */
    private val NO_BRIDGES = RoadBridges()

    // endregion

    // region Bridge builder context (Map3DRoadBridgeBuilder.swift + Map3DRoadJunctions.swift)

    class Builder(
        val originX: Double = 0.0,
        val originY: Double = 0.0,
        val drawnGround: (Float, Float) -> Float = { _, _ -> 0f },
        val trackCover: TrackCover = TrackCover(),
        var roadBed: RoadBed = RoadBed(),
        var roadBridges: RoadBridges = RoadBridges(),
        val hasRoadGrade: Boolean = false,
        val roadGradeProfile: (Point, Dir?, Boolean) -> RoadGradeProfile? = { _, _, _ -> null },
        val roadGradeCells: Set<ChunkKey> = emptySet(),
        val suspensionBridges: () -> List<SuspensionBridgeInput> = { emptyList() },
        val archBridges: () -> List<ArchBridgeInput> = { emptyList() },
        val hangsFromCables: (Float, Float) -> Boolean = { _, _ -> false },
        val streetsRegion: StreetRegion = StreetRegion.TAIWAN,
    ) {
        fun roadGround(at: Point, along: Dir? = null, onDeck: Boolean, beyond: Double = 0.5): Float =
            roadBed.level(at, along, onDeck, beyond) ?: drawnGround(at.x.toFloat(), at.z.toFloat())

        private fun footOfArch(arch: ArchBridgeInput): Float {
            if (arch.piers.isEmpty()) return drawnGround(arch.middle.x, arch.middle.z)
            var best = Float.POSITIVE_INFINITY
            var any = false
            for (at in arch.piers) {
                val p = arch.pointAt(at)
                val g = drawnGround(p.x, p.z)
                if (!any || g < best) {
                    best = g
                    any = true
                }
            }
            return if (any) best else 0f
        }

        /**
         * Decision 2256: [references] are the reference deck points (Swift's `Map3DRoadOverpassControlPoints`)
         * in the scene's own metres, in the table's order.
         */
        fun bridgeDecks(
            map: BaseMapInput,
            worldPositionOfLatLon: ((Double, Double) -> WorldPoint2D)? = null,
            references: List<Lift> = emptyList(),
        ): RoadBridges {
            val result = RoadBridges()
            val bridges = map.bridges.filter { it.points.size >= 2 }
            val cells = LinkedHashMap<ChunkKey, MutableList<SegmentRef>>()
            for ((number, bridge) in bridges.withIndex()) {
                for (index in 1 until bridge.points.size) {
                    val a = bridge.points[index - 1]
                    val b = bridge.points[index]
                    val low = key(SwiftMath.min(a.x, b.x) - JOIN, SwiftMath.min(a.z, b.z) - JOIN)
                    val high = key(SwiftMath.max(a.x, b.x) + JOIN, SwiftMath.max(a.z, b.z) + JOIN)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            cells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(SegmentRef(number, index))
                        }
                    }
                }
            }

            fun others(p: Point, besides: Int): List<Int> {
                val found = LinkedHashSet<Int>()
                for ((piece, index) in cells[key(p.x, p.z)].orEmpty()) {
                    if (piece == besides || found.contains(piece)) continue
                    val pts = bridges[piece].points
                    if (SwiftMath.nearest(p, pts[index - 1], pts[index]).distance <= JOIN) found.add(piece)
                }
                return found.sorted()
            }

            val parent = IntArray(bridges.size) { it }
            fun root(start: Int): Int {
                var i = start
                while (parent[i] != i) {
                    parent[i] = parent[parent[i]]
                    i = parent[i]
                }
                return i
            }

            val openEnds = mutableListOf<Pair<Int, Boolean>>()
            for ((number, bridge) in bridges.withIndex()) {
                for (last in listOf(false, true)) {
                    val endPt = if (last) bridge.points[bridge.points.size - 1] else bridge.points[0]
                    val near = others(endPt, number)
                    for (other in near) parent[root(other)] = root(number)
                    if (near.isEmpty()) openEnds.add(number to last)
                }
            }

            // Decision 822: parallel bridges of same level within `alongside` for >= 30 m
            for ((number, bridge) in bridges.withIndex()) {
                val h = half(bridge.kind).toDouble()
                val runs = LinkedHashMap<Int, Int>()
                var travelled = 0.0
                for (i in 0 until bridge.points.size - 1) {
                    val a = bridge.points[i]
                    val b = bridge.points[i + 1]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (!(length > 0.01)) continue
                    var along = (10.0 - (travelled % 10.0)) % 10.0
                    while (along <= length) {
                        val p = Point(a.x + dx * along / length, a.z + dz * along / length)
                        val reach = h + half(RoadKind.MOTORWAY).toDouble() + ALONGSIDE
                        val low = key(p.x - reach, p.z - reach)
                        val high = key(p.x + reach, p.z + reach)
                        val seen = LinkedHashSet<Int>()
                        for (row in low.row..high.row) {
                            for (column in low.column..high.column) {
                                for ((other, index) in cells[ChunkKey(column, row)].orEmpty()) {
                                    if (other <= number || bridges[other].level != bridge.level || seen.contains(other)) continue
                                    val c = bridges[other].points[index - 1]
                                    val d = bridges[other].points[index]
                                    val ex = d.x - c.x
                                    val ez = d.z - c.z
                                    val span = sqrt(ex * ex + ez * ez)
                                    if (!(span > 0.01 && abs(ex * dx + ez * dz) / (span * length) >= 0.9)) continue
                                    val gap = SwiftMath.nearest(p, c, d).distance - h - half(bridges[other].kind).toDouble()
                                    if (gap <= ALONGSIDE) {
                                        seen.add(other)
                                        runs[other] = (runs[other] ?: 0) + 1
                                    }
                                }
                            }
                        }
                        along += 10.0
                    }
                    travelled += length
                }
                for ((other, count) in runs) {
                    if (count >= 4) parent[root(other)] = root(number)
                }
            }

            val deckOf = LinkedHashMap<Int, Int>()
            val members = mutableListOf<MutableList<Int>>()
            for (number in bridges.indices) {
                val top = root(number)
                val deckIdx = deckOf.getOrPut(top) {
                    val idx = members.size
                    members.add(mutableListOf())
                    idx
                }
                members[deckIdx].add(number)
            }

            val bounds = Array(members.size) { mutableListOf<Bound>() }
            val overCutting = Array(members.size) { mutableListOf<Point>() }
            val crossings = Array(members.size) { LinkedHashMap<ChunkKey, Point>() }
            fun cross(deck: Int, p: Point) {
                val k = ChunkKey(SwiftMath.floorInt(p.x / LIFT_SPACING), SwiftMath.floorInt(p.z / LIFT_SPACING))
                val kept = crossings[deck][k]
                if (kept != null && (kept.x < p.x || (kept.x == p.x && kept.z <= p.z))) return
                crossings[deck][k] = p
            }

            val alongTrack = Array(members.size) { LinkedHashMap<ChunkKey, Bound>() }
            // Decision 2256: where a deck passes under a viaduct.
            data class Under(val bound: Int, val over: Float, val level: Int)
            val passesUnder = Array(members.size) { mutableListOf<Under>() }
            if (!trackCover.isEmpty) {
                for ((number, bridge) in bridges.withIndex()) {
                    val deck = deckOf[root(number)] ?: continue
                    for (index in 1 until bridge.points.size) {
                        val a = bridge.points[index - 1]
                        val b = bridge.points[index]
                        val seen = LinkedHashSet<Int>()
                        val pad = half(bridge.kind)
                        val low = Trenches.trackCoverKey(SwiftMath.min(a.x, b.x).toFloat() - pad, SwiftMath.min(a.z, b.z).toFloat() - pad)
                        val high = Trenches.trackCoverKey(SwiftMath.max(a.x, b.x).toFloat() + pad, SwiftMath.max(a.z, b.z).toFloat() + pad)
                        for (row in low.row..high.row) {
                            for (column in low.column..high.column) {
                                for (track in trackCover.cells[ChunkKey(column, row)].orEmpty()) {
                                    if (!seen.add(track)) continue
                                    val piece = trackCover.pieces[track]
                                    if (piece.isViaduct && !piece.isTunnel) {
                                        val middle = Point((piece.a.x + piece.b.x).toDouble() / 2.0, (piece.a.z + piece.b.z).toDouble() / 2.0)
                                        val on = SwiftMath.nearest(middle, a, b)
                                        val bed = (piece.a.y + piece.b.y) / 2f - BED_DROP
                                        val room = bed - piece.underViaduct - bridge.kind.lift() -
                                            drawnGround(on.point.x.toFloat(), on.point.z.toFloat())
                                        if (on.distance <= half(bridge.kind).toDouble() &&
                                            ridesOver(a, b, bridge.level, piece, room)
                                        ) {
                                            val k = ChunkKey(
                                                SwiftMath.floorInt(on.point.x / LIFT_SPACING),
                                                SwiftMath.floorInt(on.point.z / LIFT_SPACING),
                                            )
                                            val hold = Bound(on.point, bed + OVER_TRACK, isFloor = true)
                                            val kept = alongTrack[deck][k]
                                            // The least level of those riding there.
                                            val least = minOf(kept?.level ?: bridge.level, bridge.level)
                                            val replace = if (kept == null) {
                                                true
                                            } else {
                                                kept.height < hold.height ||
                                                    (kept.height == hold.height && (kept.point.x < hold.point.x ||
                                                        (kept.point.x == hold.point.x && kept.point.z < hold.point.z)))
                                            }
                                            alongTrack[deck][k] = (if (replace || kept == null) hold else kept).copy(level = least)
                                            cross(deck, on.point)
                                        }
                                    }
                                    if (piece.isTunnel) continue
                                    val share = SwiftMath.crossing(
                                        a, b,
                                        Point(piece.a.x.toDouble(), piece.a.z.toDouble()),
                                        Point(piece.b.x.toDouble(), piece.b.z.toDouble()),
                                    ) ?: continue
                                    val at = Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
                                    // Preserves Swift's 3D `(piece.b - piece.a).length` denominator verbatim.
                                    val length = (piece.b - piece.a).length
                                    val t = if (length > 0f) {
                                        (((at.x - piece.a.x.toDouble()) * (piece.b.x - piece.a.x).toDouble() +
                                            (at.z - piece.a.z.toDouble()) * (piece.b.z - piece.a.z).toDouble()) /
                                            (length * length).toDouble()).toFloat()
                                    } else {
                                        0f
                                    }
                                    val bed = piece.a.y + (piece.b.y - piece.a.y) * SwiftMath.min(SwiftMath.max(t, 0f), 1f) - BED_DROP
                                    val ground = drawnGround(at.x.toFloat(), at.z.toFloat())
                                    if (bed <= ground - OVER_TRACK) {
                                        overCutting[deck].add(at)
                                    } else if (piece.isViaduct &&
                                        bed - piece.underViaduct - bridge.kind.lift() >= ground &&
                                        !ridesOver(a, b, bridge.level, piece, bed - piece.underViaduct - bridge.kind.lift() - ground)
                                    ) {
                                        passesUnder[deck].add(Under(bounds[deck].size, bed + OVER_TRACK, bridge.level))
                                        bounds[deck].add(Bound(at, bed - piece.underViaduct - bridge.kind.lift(), isFloor = false))
                                    } else {
                                        bounds[deck].add(
                                            Bound(at, bed + OVER_TRACK, isFloor = true, level = if (piece.isViaduct) bridge.level else null),
                                        )
                                        cross(deck, at)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            for (deck in members.indices) {
                for (k in alongTrack[deck].keys.sorted()) {
                    alongTrack[deck][k]?.let { bounds[deck].add(it) }
                }
                // Decision 2256: a bridge riding over one viaduct's track with no room to come down under the
                // next at its grade rides over that too; what passes under holds down no level riding over.
                val deckGrade = members[deck].map { grade(bridges[it].kind) }.minOrNull() ?: 0f
                val under = passesUnder[deck].toMutableList()
                val rides = bounds[deck].filter { it.isFloor && it.level != null }.toMutableList()
                while (true) {
                    val index = under.indexOfFirst { pass ->
                        val held = bounds[deck][pass.bound]
                        pass.level > 1 && rides.any { ride ->
                            val rideLevel = ride.level ?: return@any false
                            val dx = ride.point.x - held.point.x
                            val dz = ride.point.z - held.point.z
                            rideLevel <= pass.level && held.height + deckGrade * sqrt(dx * dx + dz * dz).toFloat() < ride.height
                        }
                    }
                    if (index < 0) break
                    val pass = under.removeAt(index)
                    val ride = Bound(bounds[deck][pass.bound].point, pass.over, isFloor = true, level = pass.level)
                    bounds[deck][pass.bound] = ride
                    rides.add(ride)
                    cross(deck, ride.point)
                }
                for (pass in under) {
                    bounds[deck][pass.bound] = bounds[deck][pass.bound].copy(
                        level = rides.mapNotNull { it.level }.filter { it > pass.level }.minOrNull(),
                    )
                }
            }

            // Ground roads & lower bridges
            val ground = LinkedHashMap<ChunkKey, MutableList<RoadSegRef>>()
            for ((number, road) in map.groundRoads.withIndex()) {
                if (road.points.size < 2) continue
                val line = road.points
                val pad = half(road.kind).toDouble()
                for (index in 1 until line.size) {
                    val a = line[index - 1]
                    val b = line[index]
                    val low = key(SwiftMath.min(a.x, b.x), SwiftMath.min(a.z, b.z))
                    val high = key(SwiftMath.max(a.x, b.x), SwiftMath.max(a.z, b.z))
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            ground.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(RoadSegRef(number, index))
                        }
                    }
                    val wLow = key(SwiftMath.min(a.x, b.x) - pad, SwiftMath.min(a.z, b.z) - pad)
                    val wHigh = key(SwiftMath.max(a.x, b.x) + pad, SwiftMath.max(a.z, b.z) + pad)
                    for (row in wLow.row..wHigh.row) {
                        for (column in wLow.column..wHigh.column) {
                            result.groundCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(RoadSegRef(number, index))
                        }
                    }
                }
            }
            result.grounds = map.groundRoads
            for ((number, road) in map.groundRoads.withIndex()) {
                if (road.points.size < 2) continue
                for ((index, p) in road.points.withIndex()) {
                    val low = key(p.x - JOIN, p.z - JOIN)
                    val high = key(p.x + JOIN, p.z + JOIN)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            result.groundPoints.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(RoadSegRef(number, index))
                        }
                    }
                }
            }

            val opens = LinkedHashSet<String>()
            for ((p, l) in openEnds) opens.add("$p $l")
            fun apart(p: Point, line: List<Point>, firstEnd: Boolean = true, lastEnd: Boolean = true): Boolean {
                fun far(q: Point): Boolean = (p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z) > 4.0
                return (!firstEnd || far(line[0])) && (!lastEnd || far(line[line.size - 1]))
            }
            for ((number, bridge) in bridges.withIndex()) {
                val deck = deckOf[root(number)] ?: continue
                val firstOpen = opens.contains("$number false")
                val lastOpen = opens.contains("$number true")
                for (index in 1 until bridge.points.size) {
                    val a = bridge.points[index - 1]
                    val b = bridge.points[index]
                    val low = key(SwiftMath.min(a.x, b.x), SwiftMath.min(a.z, b.z))
                    val high = key(SwiftMath.max(a.x, b.x), SwiftMath.max(a.z, b.z))
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            val k = ChunkKey(column, row)
                            val lines = mutableListOf<Pair<List<Point>, Int>>()
                            for (gRef in ground[k].orEmpty()) lines.add(map.groundRoads[gRef.road].points to gRef.index)
                            for (cRef in cells[k].orEmpty()) {
                                if (bridges[cRef.piece].level < bridge.level) lines.add(bridges[cRef.piece].points to cRef.index)
                            }
                            for ((line, at) in lines) {
                                val share = SwiftMath.crossing(a, b, line[at - 1], line[at]) ?: continue
                                val p = Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
                                val joined = bridge.points.any { (it.x - p.x) * (it.x - p.x) + (it.z - p.z) * (it.z - p.z) <= 4.0 }
                                if ((apart(p, line) || !joined) && apart(p, bridge.points, firstOpen, lastOpen)) {
                                    cross(deck, p)
                                }
                            }
                        }
                    }
                }
            }

            // Decision 607: viaduct running along a street/lower bridge for >= 30 m
            for ((number, bridge) in bridges.withIndex()) {
                val deck = deckOf[root(number)] ?: continue
                val h = bridge.kind.width(ramp = false).toDouble() / 2.0
                val run = mutableListOf<Point>()
                var travelled = 0.0
                for (i in 0 until bridge.points.size - 1) {
                    val a = bridge.points[i]
                    val b = bridge.points[i + 1]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (!(length > 0.01)) continue
                    var along = (10.0 - (travelled % 10.0)) % 10.0
                    while (along <= length) {
                        val p = Point(a.x + dx * along / length, a.z + dz * along / length)
                        val k = key(p.x, p.z)
                        val lines = mutableListOf<Triple<List<Point>, Int, Double>>()
                        for (gRef in ground[k].orEmpty()) {
                            lines.add(Triple(map.groundRoads[gRef.road].points, gRef.index, map.groundRoads[gRef.road].kind.width(ramp = false).toDouble() / 2.0))
                        }
                        for (cRef in cells[k].orEmpty()) {
                            if (bridges[cRef.piece].level < bridge.level) {
                                lines.add(Triple(bridges[cRef.piece].points, cRef.index, bridges[cRef.piece].kind.width(ramp = false).toDouble() / 2.0))
                            }
                        }
                        val under = lines.any { (line, idx, otherHalf) ->
                            val c = line[idx - 1]
                            val d = line[idx]
                            val ex = d.x - c.x
                            val ez = d.z - c.z
                            val span = sqrt(ex * ex + ez * ez)
                            span > 0.01 && abs(ex * dx + ez * dz) / (span * length) >= 0.9 &&
                                SwiftMath.nearest(p, c, d).distance <= SwiftMath.max(h, otherHalf)
                        }
                        if (under) {
                            run.add(p)
                        } else {
                            if (run.size >= 4) for (q in run) cross(deck, q)
                            run.clear()
                        }
                        along += 10.0
                    }
                    travelled += length
                }
                if (run.size >= 4) for (q in run) cross(deck, q)
            }

            // Over water
            val overWater = Array(members.size) { LinkedHashMap<ChunkKey, Pair<Point, Int>>() }
            for ((number, bridge) in bridges.withIndex()) {
                val deck = deckOf[root(number)] ?: continue
                for (p in wideWater(bridge.wet)) {
                    val k = ChunkKey(SwiftMath.floorInt(p.x / WET_SQUARE), SwiftMath.floorInt(p.z / WET_SQUARE))
                    val kept = overWater[deck][k]
                    if (kept != null) {
                        val keptBetterOrEq = kept.second > bridge.level ||
                            (kept.second == bridge.level && (-kept.first.x > -p.x ||
                                (-kept.first.x == -p.x && -kept.first.z >= -p.z)))
                        if (keptBetterOrEq) continue
                    }
                    overWater[deck][k] = p to bridge.level
                }
            }

            addChannels(bridges, ::others, result)
            addJoins(map, result)

            if (worldPositionOfLatLon != null) {
                for (tall in TALLEST_FREEWAY_BRIDGES) {
                    val world = worldPositionOfLatLon(tall.latitude, tall.longitude)
                    val p = Point((world.x - originX) / Map3DRoadBedEngine.METRE, (world.y - originY) / Map3DRoadBedEngine.METRE)
                    val near = mutableListOf<Pair<Int, Point>>()
                    for ((piece, index) in cells[key(p.x, p.z)].orEmpty()) {
                        if (bridges[piece].kind != RoadKind.MOTORWAY) continue
                        val pts = bridges[piece].points
                        val on = SwiftMath.nearest(p, pts[index - 1], pts[index])
                        if (on.distance <= 40.0) near.add(piece to on.point)
                    }
                    val top = near.maxOfOrNull { bridges[it.first].level }
                    if (top != null) {
                        for ((piece, point) in near) {
                            if (bridges[piece].level == top) {
                                deckOf[root(piece)]?.let { bounds[it].add(Bound(point, tall.deck, isFloor = true)) }
                            }
                        }
                    }
                }
            }

            // Decision 873: suspension bridges
            for (landmark in suspensionBridges()) {
                val clearance = landmark.roadClearance ?: continue
                val channel = landmark.pointAt(landmark.span / 2f, 0f)
                val height = drawnGround(channel.x, channel.z) + clearance
                val reach = SUSPENSION_CORRIDOR.toDouble()
                val spacing = 25f
                val holds = mutableListOf<Point>()
                val raised = LinkedHashSet<Int>()
                var station = landmark.hungLower
                while (station <= landmark.hungUpper + 0.01f) {
                    val at = landmark.pointAt(station, 0f)
                    val p = Point(at.x.toDouble(), at.z.toDouble())
                    holds.add(p)
                    val low = key(p.x - reach, p.z - reach)
                    val high = key(p.x + reach, p.z + reach)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for ((piece, index) in cells[ChunkKey(column, row)].orEmpty()) {
                                val pts = bridges[piece].points
                                if (SwiftMath.nearest(p, pts[index - 1], pts[index]).distance <= reach) {
                                    deckOf[root(piece)]?.let { raised.add(it) }
                                }
                            }
                        }
                    }
                    station += spacing
                }
                for (deck in raised.sorted()) {
                    for (holdPt in holds) bounds[deck].add(Bound(holdPt, height, isFloor = true, flat = reach.toFloat() + spacing / 2f))
                }
            }

            // Decision 944 / 1033: arch bridges
            val arches = archBridges()
            for (arch in arches) {
                val reach = SUSPENSION_CORRIDOR.toDouble()
                val spacing = 25f
                val flat = reach.toFloat() + spacing / 2f
                val last = arch.half - flat
                val water = footOfArch(arch)
                val holds = mutableListOf<Point>()
                val raised = LinkedHashMap<Int, RoadKind>()
                val count = SwiftMath.ceilFloatToInt(2f * last / spacing)
                for (step in 0..count) {
                    val at = arch.pointAt(-last + 2f * last * step.toFloat() / maxOf(count, 1).toFloat())
                    val p = Point(at.x.toDouble(), at.z.toDouble())
                    holds.add(p)
                    val low = key(p.x - reach, p.z - reach)
                    val high = key(p.x + reach, p.z + reach)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for ((piece, index) in cells[ChunkKey(column, row)].orEmpty()) {
                                val pts = bridges[piece].points
                                if (!(SwiftMath.nearest(p, pts[index - 1], pts[index]).distance <= reach)) continue
                                val deck = deckOf[root(piece)] ?: continue
                                val kind = bridges[piece].kind
                                if ((raised[deck]?.rawValue ?: -1) < kind.rawValue) raised[deck] = kind
                            }
                        }
                    }
                }
                for (deck in raised.keys.sorted()) {
                    val kind = raised[deck] ?: continue
                    val height = water + arch.top + ARCH_ROAD_OVER - kind.lift()
                    for (holdPt in holds) bounds[deck].add(Bound(holdPt, height, isFloor = true, flat = flat))
                }
            }

            // Decision 2256: the reference deck points by its bridges: on a main road's bridge of the highest
            // level there, at most as high as its own level, the highest one a LIFT_SPACING square.
            val carried = Array(members.size) { LinkedHashMap<ChunkKey, Lift>() }
            for (control in references) {
                val p = control.point
                var bestPiece = -1
                var bestDistance = 0.0
                var bestPoint = p
                for ((piece, index) in cells[key(p.x, p.z)].orEmpty()) {
                    val pts = bridges[piece].points
                    val on = SwiftMath.nearest(p, pts[index - 1], pts[index])
                    if (!(on.distance <= CONTROL_REACH)) continue
                    if (bestPiece >= 0) {
                        val kept = bridges[bestPiece].level
                        val level = bridges[piece].level
                        if (kept > level || (kept == level && (bestDistance < on.distance || (bestDistance == on.distance && bestPiece <= piece)))) continue
                    }
                    bestPiece = piece
                    bestDistance = on.distance
                    bestPoint = on.point
                }
                if (bestPiece < 0 || bridges[bestPiece].isRamp) continue
                val held = SwiftMath.min(control.rise, rise(bridges[bestPiece].level))
                val k = ChunkKey(SwiftMath.floorInt(bestPoint.x / LIFT_SPACING), SwiftMath.floorInt(bestPoint.z / LIFT_SPACING))
                val deck = deckOf[root(bestPiece)] ?: continue
                val kept = carried[deck][k]
                if (kept != null && (kept.rise > held || (kept.rise == held && (kept.point.x > bestPoint.x ||
                        (kept.point.x == bestPoint.x && kept.point.z >= bestPoint.z))))
                ) continue
                carried[deck][k] = Lift(bestPoint, held)
            }

            for ((deck, numbers) in members.withIndex()) {
                var length = 0.0
                for (number in numbers) {
                    val pts = bridges[number].points
                    for (i in 0 until pts.size - 1) {
                        val a = pts[i]
                        val b = pts[i + 1]
                        length += sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))
                    }
                }
                val level = numbers.maxOfOrNull { bridges[it].level } ?: 1
                var kind = RoadKind.MINOR
                if (numbers.isNotEmpty()) {
                    kind = bridges[numbers[0]].kind
                    for (k in 1 until numbers.size) {
                        val cand = bridges[numbers[k]].kind
                        if (cand.rawValue > kind.rawValue) kind = cand
                    }
                }
                val rise = rise(level)
                val cuttings = overCutting[deck]
                val nearSq = PLATEAU.toDouble() * PLATEAU.toDouble()
                if (length >= CULVERT) {
                    for (k in overWater[deck].keys.sorted()) {
                        val (wetPt, _) = overWater[deck][k] ?: continue
                        if (arches.any { it.covers(wetPt.x.toFloat(), wetPt.z.toFloat()) }) continue
                        val g = drawnGround(wetPt.x.toFloat(), wetPt.z.toFloat())
                        bounds[deck].add(Bound(wetPt, g + OVER_WATER, isFloor = true, flat = WET_FLAT))
                    }
                }
                val lifts = if (length < CULVERT) {
                    emptyList()
                } else {
                    crossings[deck].keys.sorted().mapNotNull { k ->
                        val pt = crossings[deck][k] ?: return@mapNotNull null
                        if (cuttings.any { (it.x - pt.x) * (it.x - pt.x) + (it.z - pt.z) * (it.z - pt.z) <= nearSq }) return@mapNotNull null
                        if (arches.any { it.covers(pt.x.toFloat(), pt.z.toFloat()) }) return@mapNotNull null
                        Lift(pt, rise, drawnGround(pt.x.toFloat(), pt.z.toFloat()))
                    }
                }
                // Decision 2256: nor a reference point on either.
                val controls = if (length < CULVERT) {
                    emptyList()
                } else {
                    carried[deck].keys.sorted().mapNotNull { k ->
                        val held = carried[deck][k] ?: return@mapNotNull null
                        held.copy(base = drawnGround(held.point.x.toFloat(), held.point.z.toFloat()))
                    }.filter { held ->
                        cuttings.none {
                            (it.x - held.point.x) * (it.x - held.point.x) + (it.z - held.point.z) * (it.z - held.point.z) <= nearSq
                        } && arches.none { it.covers(held.point.x.toFloat(), held.point.z.toFloat()) }
                    }
                }
                result.decks.add(Deck(lifts, grade(kind), bounds[deck], controls))
            }

            for ((number, bridge) in bridges.withIndex()) {
                result.pieces.add(
                    Piece(
                        kind = bridge.kind,
                        points = bridge.points,
                        deck = deckOf.getValue(root(number)),
                        isRamp = bridge.isRamp,
                        level = minOf(maxOf(bridge.level, 1), MAX_LEVEL),
                    ),
                )
            }
            result.segments = cells
            for ((number, last) in openEnds) {
                if (last) result.pieces[number].opensLast = true else result.pieces[number].opensFirst = true
            }

            // Decision 822 (part 3): lower-level open end under a higher bridge of same deck becomes ramp
            val turned = LinkedHashSet<Int>()
            for ((number, last) in openEnds) {
                if (bridges[number].isRamp) continue
                val bridge = bridges[number]
                val deck = deckOf[root(number)] ?: continue
                val end = if (last) bridge.points[bridge.points.size - 1] else bridge.points[0]
                val h = half(bridge.kind).toDouble()
                val reach = h + half(RoadKind.MOTORWAY).toDouble()
                val low = key(end.x - reach, end.z - reach)
                val high = key(end.x + reach, end.z + reach)
                var under = false
                for (row in low.row..high.row) {
                    if (under) break
                    for (column in low.column..high.column) {
                        if (under) break
                        for ((other, index) in cells[ChunkKey(column, row)].orEmpty()) {
                            val higher = bridges[other]
                            if (higher.level <= bridge.level || higher.isRamp || deckOf[root(other)] != deck) continue
                            val a = higher.points[index - 1]
                            val b = higher.points[index]
                            val dx = b.x - a.x
                            val dz = b.z - a.z
                            val span = dx * dx + dz * dz
                            if (!(span > 1e-6)) continue
                            val share = ((end.x - a.x) * dx + (end.z - a.z) * dz) / span
                            if (!(share >= 0.0 && share <= 1.0)) continue
                            if (SwiftMath.nearest(end, a, b).distance < h + half(higher.kind).toDouble()) {
                                under = true
                                break
                            }
                        }
                    }
                }
                if (under) {
                    result.pieces[number].isRamp = true
                    turned.add(number)
                }
            }

            for ((number, last) in openEnds) {
                val piece = result.pieces[number]
                val end = if (last) piece.points[piece.points.size - 1] else piece.points[0]
                // Over the drawn ground or the bed the road on from it runs on, the lower: it is asked for over either.
                var g = drawnGround(end.x.toFloat(), end.z.toFloat())
                if (!roadBed.isEmpty) g = SwiftMath.min(g, roadGround(end, null, onDeck = false))
                val deck = result.decks[piece.deck]
                val height = SwiftMath.max(g, liftedHeights(deck, end, g).first)
                result.decks[piece.deck] = deck.copy(limits = deck.limits + Limit(end, height))
            }
            // And where it stands as high as it may, the lowest a [LIFT_SPACING] square.
            val capped = List(result.decks.size) { LinkedHashMap<ChunkKey, Limit>() }
            for (piece in result.pieces) {
                val deck = result.decks[piece.deck]
                if (deck.lifts.isEmpty() && deck.controls.isEmpty()) continue
                var length = 0.0
                for (i in 0 until piece.points.size - 1) {
                    val a = piece.points[i]
                    val b = piece.points[i + 1]
                    length += sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z))
                }
                var along = 0.0
                while (along <= length) {
                    val p = piece.point(along)
                    along += WET_SQUARE
                    val g = drawnGround(p.x.toFloat(), p.z.toFloat())
                    val height = g + ABSOLUTE_CAP
                    val (relative, absolute) = liftedHeights(deck, p, g)
                    if (!(absolute > height && relative < height)) continue
                    val key = ChunkKey(SwiftMath.floorInt(p.x / LIFT_SPACING), SwiftMath.floorInt(p.z / LIFT_SPACING))
                    val kept = capped[piece.deck][key]
                    if (kept != null && compareValuesBy(kept, Limit(p, height), { it.height }, { it.point.x }, { it.point.z }) <= 0) continue
                    capped[piece.deck][key] = Limit(p, height)
                }
            }
            for ((number, found) in capped.withIndex()) {
                if (found.isEmpty()) continue
                val deck = result.decks[number]
                result.decks[number] = deck.copy(limits = deck.limits + found.keys.sorted().mapNotNull { found[it] })
            }
            rampDistances(result, turned, ::others)

            val highest = LinkedHashMap<Int, Int>()
            for (piece in result.pieces) highest[piece.deck] = maxOf(highest[piece.deck] ?: 0, piece.level)
            endDips(result, openEnds.filter { result.pieces[it.first].level == highest[result.pieces[it.first].deck] }, ::others)
            levelHeights(result, ::others)
            endDips(result, openEnds.filter { result.pieces[it.first].level != highest[result.pieces[it.first].deck] }, ::others)
            levelLinks(result, ::others)

            for ((number, last) in openEnds) {
                val points = bridges[number].points
                val end = if (last) points[points.size - 1] else points[0]
                val inner = if (last) points[points.size - 2] else points[1]
                val dx = end.x - inner.x
                val dz = end.z - inner.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 1e-6)) continue
                val groundBed = if (roadBed.isEmpty) drawnGround(end.x.toFloat(), end.z.toFloat()) else roadGround(end, null, onDeck = false)
                val rise = pieceRise(result, number, end, groundBed)
                if (!(rise > 0.05f)) continue
                val kind = bridges[number].kind
                val grade = if (result.pieces[number].isRamp) rampGrade(kind) else grade(kind)
                val outward = Point(dx / length, dz / length)
                val level = levelRun(end, outward, rise, (rise / grade).toDouble(), result).toDouble()
                val reach = (SwiftMath.min(rise / grade, LONGEST_RAMP) + half(kind)).toDouble() + 4.0 + level
                val low = key(end.x - reach, end.z - reach)
                val high = key(end.x + reach, end.z + reach)
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        result.endCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(result.ends.size)
                    }
                }
                val (ways, merge) = result.rampWays(end, outward, reach)
                val made = End(
                    point = end,
                    outward = outward,
                    half = half(kind),
                    rise = rise,
                    grade = merged(grade, rise, level.toFloat(), merge),
                    plateau = level.toFloat(),
                    roads = ways.map { RoadSegRef(it.road, it.index) },
                    ways = ways.map { WaySpan(it.from, it.to) },
                )
                result.ends.add(made)
            }

            spreadRamps(result)
            joinSideStreets(result)
            roadBridges = result
            addRoadParapetLamps(map.roads)
            return result
        }

        /** Exact port of `Map3DScene.Builder.addRoadParapetLamps(_:)` (decision 2342): the elevated [roads]' lights, and their light on the decks. */
        private fun addRoadParapetLamps(roads: List<Road>) {
            val lamps = Map3DRoadParapetLampsEngine.Builder(this, streetsRegion, suspensionBridges().map { it.stretch }).lamps(roads)
            if (lamps.isEmpty()) return
            roadBridges.parapetLights = ParapetLights(lamps, Map3DRoadParapetLampsEngine.meshes(lamps), Map3DRoadParapetLampsEngine.pools(lamps))
        }

        /**
         * Exact port of `addChannels(under:others:into:)` (decision 2384): the narrow water under [bridges], each run
         * from half a spacing before its first point over water to half a spacing past its last. A run cut where a tile
         * ends is counted whole: what a bridge joined end to end ([others]) has of the same water is added to it, so a
         * river's piers beside a tile's edge stay.
         */
        fun addChannels(bridges: List<Map3DRoadBedEngine.BridgeInput>, others: (Point, Int) -> List<Int>, result: RoadBridges) {
            fun distance(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))

            /** How far the water at [end] goes on along the bridges met there, metres, no further than makes it wide. */
            fun goesOn(end: Point, number: Int, seen: Set<Int>): Double {
                var most = 0.0
                for (other in others(end, number)) {
                    if (other in seen) continue
                    val points = bridges[other].points
                    val runs = waterRuns(bridges[other].wet)
                    val first = distance(points[0], end) <= JOIN
                    val last = distance(points[points.size - 1], end) <= JOIN
                    if (!first && !last) continue
                    val run = (if (first) runs.firstOrNull() else runs.lastOrNull()) ?: continue
                    if (!(distance(if (first) run[0] else run[run.size - 1], end) < WET_SPACING)) continue
                    var length = run.size.toDouble() * WET_SPACING
                    val far = if (first) points[points.size - 1] else points[0]
                    if (length <= NARROW_WATER && distance(if (first) run[run.size - 1] else run[0], far) < WET_SPACING) {
                        length += goesOn(far, other, seen + other)
                    }
                    most = SwiftMath.max(most, length)
                }
                return most
            }
            for ((number, bridge) in bridges.withIndex()) {
                val points = bridge.points
                for (run in waterRuns(narrowWater(bridge.wet))) {
                    var length = run.size.toDouble() * WET_SPACING
                    for ((wet, end) in listOf(run[0] to points[0], run[run.size - 1] to points[points.size - 1])) {
                        if (distance(wet, end) < WET_SPACING) length += goesOn(end, number, setOf(number))
                    }
                    if (!(length <= NARROW_WATER)) continue
                    // Along the bridge's own line, round its bends.
                    val piece = Piece(kind = bridge.kind, points = points, deck = 0)
                    val from = piece.travelled(run[0]) - WET_SPACING / 2.0
                    val to = piece.travelled(run[run.size - 1]) + WET_SPACING / 2.0
                    var travelled = 0.0
                    for (index in 1 until points.size) {
                        val a = points[index - 1]
                        val b = points[index]
                        val span = distance(a, b)
                        val low = SwiftMath.max(from - travelled, 0.0)
                        val high = SwiftMath.min(to - travelled, span)
                        travelled += span
                        if (!(span > 1e-6 && high > low)) continue
                        fun at(along: Double): Point = Point(a.x + (b.x - a.x) * along / span, a.z + (b.z - a.z) * along / span)
                        val channel = Channel(at(low), at(high))
                        val pad = CHANNEL_SIDE + Map3DRoadBridgePiersEngine.WIDEST_REACH.toDouble()
                        val west = key(SwiftMath.min(channel.a.x, channel.b.x) - pad, SwiftMath.min(channel.a.z, channel.b.z) - pad)
                        val east = key(SwiftMath.max(channel.a.x, channel.b.x) + pad, SwiftMath.max(channel.a.z, channel.b.z) + pad)
                        for (row in west.row..east.row) {
                            for (column in west.column..east.column) {
                                result.channels.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(channel)
                            }
                        }
                    }
                }
            }
        }

        fun levelRun(from: Point, outward: Point, rise: Float, reach: Double, bridges: RoadBridges): Float {
            var last = 0.0
            var out = 2.0
            while (out <= SwiftMath.min(reach, LONGEST_LEVEL + 2.0) && out - last <= 20.0) {
                val p = Point(from.x + outward.x * out, from.z + outward.z * out)
                for ((number, index) in bridges.segments[key(p.x, p.z)].orEmpty()) {
                    val piece = bridges.pieces[number]
                    val a = piece.points[index - 1]
                    val b = piece.points[index]
                    if (!(SwiftMath.nearest(p, a, b).distance <= half(piece.kind).toDouble() + 0.5)) continue
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = dx * dx + dz * dz
                    val share = if (length > 0.0) ((p.x - a.x) * dx + (p.z - a.z) * dz) / length else 0.5
                    if ((share < 0.0 && index == 1 && piece.opensFirst) ||
                        (share > 1.0 && index == piece.points.size - 1 && piece.opensLast)
                    ) {
                        continue
                    }
                    if (!(abs(pieceRise(bridges, number, p, roadGround(p, null, onDeck = false)) - rise) < LEVEL_GAP)) continue
                    last = out
                    break
                }
                out += 2.0
            }
            return if (last > LONGEST_LEVEL) 0f else last.toFloat()
        }

        fun addJoins(map: BaseMapInput, result: RoadBridges) {
            if (trackCover.isEmpty) return
            val found = mutableListOf<Join>()
            val openings = mutableListOf<Opening>()
            for ((number, road) in map.groundRoads.withIndex()) {
                if (road.points.size < 2) continue
                val line = road.points
                for (index in 1 until line.size) {
                    val a = line[index - 1]
                    val b = line[index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (!(length > 0.01)) continue
                    val seen = LinkedHashSet<Int>()
                    val low = Trenches.trackCoverKey(SwiftMath.min(a.x, b.x).toFloat(), SwiftMath.min(a.z, b.z).toFloat())
                    val high = Trenches.trackCoverKey(SwiftMath.max(a.x, b.x).toFloat(), SwiftMath.max(a.z, b.z).toFloat())
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for (track in trackCover.cells[ChunkKey(column, row)].orEmpty()) {
                                if (!seen.add(track)) continue
                                val piece = trackCover.pieces[track]
                                if (piece.isTunnel) continue
                                val c = Point(piece.a.x.toDouble(), piece.a.z.toDouble())
                                val d = Point(piece.b.x.toDouble(), piece.b.z.toDouble())
                                val share = SwiftMath.crossing(a, b, c, d) ?: continue
                                val at = Point(a.x + dx * share, a.z + dz * share)
                                fun far(q: Point): Boolean = (at.x - q.x) * (at.x - q.x) + (at.z - q.z) * (at.z - q.z) > 4.0
                                if (!far(line[0]) || !far(line[line.size - 1])) continue
                                // Preserves Swift's 3D `(piece.b - piece.a).length` verbatim.
                                val trackLength = (piece.b - piece.a).length
                                val sine = if (trackLength > 0f) {
                                    (abs(dx * (piece.b.z - piece.a.z).toDouble() - dz * (piece.b.x - piece.a.x).toDouble()) / length).toFloat() / trackLength
                                } else {
                                    0f
                                }
                                val t = if (trackLength > 0f) {
                                    (((at.x - c.x) * (d.x - c.x) + (at.z - c.z) * (d.z - c.z)) / (trackLength * trackLength).toDouble()).toFloat()
                                } else {
                                    0f
                                }
                                val rail = piece.a.y + (piece.b.y - piece.a.y) * SwiftMath.min(SwiftMath.max(t, 0f), 1f)
                                val bed = rail - BED_DROP
                                if (piece.isEmbedded && !piece.isViaduct && !roadBed.isEmpty) {
                                    val roadTop = roadGround(at, null, onDeck = false) + road.kind.lift()
                                    if (abs(rail - roadTop) < EMBEDDED_FLUSH_REACH) {
                                        result.crossings[Crossing.LEVEL] = (result.crossings[Crossing.LEVEL] ?: 0) + 1
                                        continue
                                    }
                                }
                                val surface = if (sine >= 0.5f) drawnGround(at.x.toFloat(), at.z.toFloat()) else Float.NaN
                                var crossing = roadMeetsTrack(sine, piece.isViaduct, bed, surface, road.kind.lift()) {
                                    trackCover.trenches.piece(at) != null
                                }
                                // Emulates Swift's `defer` recording after all branches below.
                                var record = true
                                try {
                                    val across: Float = when (crossing) {
                                        Crossing.ALONGSIDE, Crossing.UNDER_VIADUCT, Crossing.OVER_DEEP_CUTTING, Crossing.LEVEL -> continue
                                        Crossing.OVER_CUTTING -> trenchRim(bed, surface)
                                        Crossing.OVER_EMBANKMENT -> BED_BOTTOM / 2f + SwiftMath.min(bed - surface, 4.7f)
                                        Crossing.UNDER_EMBANKMENT -> {
                                            val bank = BED_BOTTOM / 2f + SwiftMath.min(bed - surface, 4.7f)
                                            val cosine = sqrt(1f - sine * sine)
                                            val middle = SwiftMath.nearest(at, c, d).point
                                            openings.add(Opening(middle, (half(road.kind) + 1f) / sine + bank * cosine / sine))
                                            continue
                                        }
                                    }
                                    val h = half(road.kind)
                                    val g = grade(road.kind)
                                    val plateau = (across + 2f) / sine + h * sqrt(1f - sine * sine) / sine
                                    if (!plateau.isFinite() || !(plateau > 0f)) {
                                        crossing = Crossing.LEVEL
                                        continue
                                    }
                                    var highest = bed
                                    val reachLow = Trenches.trackCoverKey(at.x.toFloat() - plateau, at.z.toFloat() - plateau)
                                    val reachHigh = Trenches.trackCoverKey(at.x.toFloat() + plateau, at.z.toFloat() + plateau)
                                    for (rRow in reachLow.row..reachHigh.row) {
                                        for (rCol in reachLow.column..reachHigh.column) {
                                            for (other in trackCover.cells[ChunkKey(rCol, rRow)].orEmpty()) {
                                                val near = trackCover.pieces[other]
                                                if (near.isTunnel || near.isViaduct) continue
                                                if (SwiftMath.nearest(
                                                        at,
                                                        Point(near.a.x.toDouble(), near.a.z.toDouble()),
                                                        Point(near.b.x.toDouble(), near.b.z.toDouble()),
                                                    ).distance > plateau.toDouble()
                                                ) {
                                                    continue
                                                }
                                                for (y in listOf(near.a.y, near.b.y)) {
                                                    if (abs(y - BED_DROP - bed) < 2f) highest = SwiftMath.max(highest, y - BED_DROP)
                                                }
                                            }
                                        }
                                    }
                                    val height = highest + OVER_TRACK
                                    val join = Join(
                                        point = at,
                                        along = Point(dx / length, dz / length),
                                        half = h,
                                        height = height,
                                        plateau = plateau,
                                        grade = g,
                                        reach = plateau + SwiftMath.min((height - surface) / g, LONGEST_RAMP),
                                    )
                                    join.roads = result.runOn(at, join.along, join.reach.toDouble(), listOf(number))
                                    if (crossing == Crossing.OVER_EMBANKMENT && liftedUnderViaduct(join, map)) {
                                        crossing = Crossing.UNDER_EMBANKMENT
                                        val bank = BED_BOTTOM / 2f + SwiftMath.min(bed - surface, 4.7f)
                                        val cosine = sqrt(1f - sine * sine)
                                        val middle = SwiftMath.nearest(at, c, d).point
                                        openings.add(Opening(middle, (half(road.kind) + 1f) / sine + bank * cosine / sine))
                                        continue
                                    }
                                    found.add(join)
                                } finally {
                                    if (record) {
                                        result.crossings[crossing] = (result.crossings[crossing] ?: 0) + 1
                                        if (crossing != Crossing.ALONGSIDE) {
                                            result.meetings.add(Meeting(crossing, at, rail, surface))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            val sortedJoins = found.sortedWith { u, v ->
                when {
                    u.point.x != v.point.x -> if (u.point.x < v.point.x) -1 else 1
                    u.point.z != v.point.z -> if (u.point.z < v.point.z) -1 else 1
                    u.height != v.height -> if (u.height < v.height) -1 else 1
                    else -> 0
                }
            }
            for (join in sortedJoins) {
                val reach = (join.reach + join.half).toDouble() + 4.0
                val low = key(join.point.x - reach, join.point.z - reach)
                val high = key(join.point.x + reach, join.point.z + reach)
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        result.joinCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(result.joins.size)
                    }
                }
                result.joins.add(join)
            }
            result.openings = openings.sortedWith { u, v ->
                when {
                    u.point.x != v.point.x -> if (u.point.x < v.point.x) -1 else 1
                    u.point.z != v.point.z -> if (u.point.z < v.point.z) -1 else 1
                    u.half != v.half -> if (u.half < v.half) -1 else 1
                    else -> 0
                }
            }
        }

        fun liftedUnderViaduct(join: Join, map: BaseMapInput): Boolean {
            for ((road, index) in join.roads) {
                val line = map.groundRoads[road].points
                if (index !in line.indices || index <= 0) continue
                val a = line[index - 1]
                val b = line[index]
                val low = Trenches.trackCoverKey(SwiftMath.min(a.x, b.x).toFloat(), SwiftMath.min(a.z, b.z).toFloat())
                val high = Trenches.trackCoverKey(SwiftMath.max(a.x, b.x).toFloat(), SwiftMath.max(a.z, b.z).toFloat())
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        for (track in trackCover.cells[ChunkKey(column, row)].orEmpty()) {
                            val piece = trackCover.pieces[track]
                            if (!piece.isViaduct || piece.isTunnel) continue
                            val c = Point(piece.a.x.toDouble(), piece.a.z.toDouble())
                            val d = Point(piece.b.x.toDouble(), piece.b.z.toDouble())
                            val share = SwiftMath.crossing(a, b, c, d) ?: continue
                            val at = Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
                            val away = sqrt((at.x - join.point.x) * (at.x - join.point.x) + (at.z - join.point.z) * (at.z - join.point.z)).toFloat()
                            val ground = drawnGround(at.x.toFloat(), at.z.toFloat())
                            val lifted = join.height - join.grade * SwiftMath.max(0f, away - join.plateau)
                            if (!(lifted > ground + 0.3f)) continue
                            val length = (piece.b - piece.a).length
                            val t = if (length > 0f) {
                                (((at.x - c.x) * (d.x - c.x) + (at.z - c.z) * (d.z - c.z)) / (length * length).toDouble()).toFloat()
                            } else {
                                0f
                            }
                            val rail = piece.a.y + (piece.b.y - piece.a.y) * SwiftMath.min(SwiftMath.max(t, 0f), 1f)
                            if (rail - BED_DROP - piece.underViaduct - map.groundRoads[road].kind.lift() < lifted) return true
                        }
                    }
                }
            }
            return false
        }

        /**
         * Decision 2384: how high what lifts [deck] holds it at [at], metres over the sea: by its height over
         * the ground [g] there, and by its height over the ground at each lift.
         */
        fun liftedHeights(deck: Deck, at: Point, g: Float): Pair<Float, Float> {
            var relative = Float.NEGATIVE_INFINITY
            var absolute = Float.NEGATIVE_INFINITY
            for (lift in deck.lifts) {
                val dist = sqrt((at.x - lift.point.x) * (at.x - lift.point.x) + (at.z - lift.point.z) * (at.z - lift.point.z)).toFloat()
                val give = deck.grade * SwiftMath.max(0f, dist - PLATEAU)
                relative = SwiftMath.max(relative, g + lift.rise - give)
                absolute = SwiftMath.max(absolute, lift.base + lift.rise - give)
            }
            for (control in deck.controls) {
                val dist = sqrt((at.x - control.point.x) * (at.x - control.point.x) + (at.z - control.point.z) * (at.z - control.point.z)).toFloat()
                val give = deck.grade * SwiftMath.max(0f, dist - CONTROL_FLAT)
                relative = SwiftMath.max(relative, g + control.rise - give)
                absolute = SwiftMath.max(absolute, control.base + control.rise - give)
            }
            return relative to absolute
        }

        /**
         * Decision 2384: what lifts it holds it at its height over the sea (`absolute`), not over the ground
         * under each point (`relative`), at most [ABSOLUTE_CAP] over the ground where it did not stand higher
         * before, and no lower than [ABSOLUTE_KEEP] where it did. Over the deck's bed when no [ground] is given. Where a bridge of it ends it stands no
         * higher than it did, and it leaves the cap at its grade ([Deck.limits]). [overGround] asks for its height until then alone.
         */
        fun deckRise(deck: Deck, at: Point, level: Int, ground: Float? = null, overGround: Boolean = false): Float {
            val g = ground ?: roadGround(at, null, onDeck = true)
            val (relative, lifted) = liftedHeights(deck, at, g)
            var absolute = lifted
            for ((point, height) in deck.limits) {
                val dist = sqrt((at.x - point.x) * (at.x - point.x) + (at.z - point.z) * (at.z - point.z)).toFloat()
                absolute = SwiftMath.min(absolute, SwiftMath.max(relative, height + deck.grade * dist))
            }
            var height = SwiftMath.max(g, SwiftMath.min(absolute, g + SwiftMath.max(ABSOLUTE_CAP, relative - g)))
            height = SwiftMath.max(height, SwiftMath.min(relative, g + ABSOLUTE_KEEP))
            if (overGround) height = SwiftMath.max(g, relative)
            for (bound in deck.bounds) {
                if (!bound.isFloor) continue
                val dist = sqrt((at.x - bound.point.x) * (at.x - bound.point.x) + (at.z - bound.point.z) * (at.z - bound.point.z)).toFloat()
                height = SwiftMath.max(height, bound.height - deck.grade * SwiftMath.max(0f, dist - bound.flat))
            }
            for (bound in deck.bounds) {
                if (bound.isFloor || level >= (bound.level ?: Int.MAX_VALUE)) continue
                val dist = sqrt((at.x - bound.point.x) * (at.x - bound.point.x) + (at.z - bound.point.z) * (at.z - bound.point.z)).toFloat()
                height = SwiftMath.min(height, bound.height + deck.grade * dist)
            }
            return SwiftMath.max(0f, height - g)
        }

        fun pieceRise(bridges: RoadBridges, piece: Int, at: Point, ground: Float? = null): Float =
            pieceRise(bridges, piece, at, deckRise(bridges.decks[bridges.pieces[piece].deck], at, bridges.pieces[piece].level, ground), null, ground)

        fun pieceRise(
            bridges: RoadBridges,
            piece: Int,
            at: Point,
            deckRise: Float,
            along: Double?,
            ground: Float? = null,
        ): Float {
            val p = bridges.pieces[piece]
            if (p.held.isEmpty()) return dippedRise(bridges, piece, at, deckRise, along, ground)
            val s = along ?: p.travelled(at)
            return SwiftMath.max(dippedRise(bridges, piece, at, deckRise, s, ground), SwiftMath.min(deckRise, p.hold(s)))
        }

        private fun dippedRise(
            bridges: RoadBridges,
            piece: Int,
            at: Point,
            deckRise: Float,
            along: Double?,
            ground: Float? = null,
        ): Float {
            val rise = levelRise(bridges, piece, at, deckRise, along, ground)
            val p = bridges.pieces[piece]
            if (!(rise > 0f) || p.dips.isEmpty()) return rise
            val deck = bridges.decks[p.deck]
            val s = along ?: p.travelled(at)
            val dip = p.dip(s)
            if (!(dip > 0f)) return rise
            return SwiftMath.max(SwiftMath.max(rise - dip, SwiftMath.min(rise, floorRise(deck, at, p.level, ground))), 0f)
        }

        fun levelRise(
            bridges: RoadBridges,
            piece: Int,
            at: Point,
            deckRise: Float,
            along: Double?,
            ground: Float? = null,
        ): Float {
            val p = bridges.pieces[piece]
            val deck = bridges.decks[p.deck]
            var rise = deckRise
            var sKnown = along
            val ceiling = p.ceiling
            if (ceiling != null && rise > ceiling) {
                var cap = ceiling
                if (p.lifted.isNotEmpty()) {
                    val s = sKnown ?: p.travelled(at)
                    sKnown = s
                    cap = p.levelCap(s)
                }
                if (cap < rise) rise = SwiftMath.max(cap, SwiftMath.min(rise, floorRise(deck, at, p.level, ground)))
            }
            val ramp = p.ramp
            if (ramp == null || !(rise > 0f) || ramp.samples.size < 2) return rise
            val s = sKnown ?: p.travelled(at)
            var index = 1
            while (index < ramp.samples.size - 1 && ramp.samples[index].along < s) index += 1
            val before = ramp.samples[index - 1]
            val after = ramp.samples[index]
            val t = if (after.along > before.along) SwiftMath.min(SwiftMath.max((s - before.along) / (after.along - before.along), 0.0), 1.0) else 0.0
            fun mix(a: Double, b: Double): Double = if (a.isFinite() && b.isFinite()) a + (b - a) * t else SwiftMath.min(a, b)
            val down = mix(before.down, after.down)
            val up = mix(before.up, after.up)
            if (!down.isFinite() || !up.isFinite()) return rise
            val g = grade(p.kind)
            val maxLifted = p.lifted.maxOfOrNull { it.rise }
            val top = (if (p.lifted.isEmpty()) rise else SwiftMath.max(rise, SwiftMath.min(deckRise, maxLifted ?: rise))) +
                before.slack + (after.slack - before.slack) * t.toFloat()
            val cap = if (down + up > 0.0) SwiftMath.max(down.toFloat() * g, top * (down / (down + up)).toFloat()) else 0f
            if (!(cap < rise)) return rise
            return SwiftMath.min(rise, SwiftMath.max(cap, floorRise(deck, at, p.level, ground)))
        }

        fun floorRise(deck: Deck, at: Point, level: Int, ground: Float? = null): Float {
            if (deck.bounds.none { it.isFloor }) return 0f
            val g = ground ?: roadGround(at, null, onDeck = true)
            var floor = 0f
            for (bound in deck.bounds) {
                if (!bound.isFloor || level < (bound.level ?: 0)) continue
                val dist = sqrt((at.x - bound.point.x) * (at.x - bound.point.x) + (at.z - bound.point.z) * (at.z - bound.point.z)).toFloat()
                floor = SwiftMath.max(floor, bound.height - deck.grade * SwiftMath.max(0f, dist - bound.flat) - g)
            }
            return floor
        }

        fun endDips(result: RoadBridges, ends: List<Pair<Int, Boolean>>, others: (Point, Int) -> List<Int>) {
            val gain = FIRST_LEVEL - LEVEL_RISE
            if (!(gain > 0f) || ends.isEmpty()) return
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            fun pieceLen(number: Int): Double {
                val pts = result.pieces[number].points
                var sum = 0.0
                for (i in 0 until pts.size - 1) sum += dist(pts[i], pts[i + 1])
                return sum
            }
            data class Plan(val piece: Int, val last: Boolean, val drop: Float, val flat: Double)
            val planned = mutableListOf<Plan>()
            for ((number, last) in ends) {
                val piece = result.pieces[number]
                val deck = result.decks[piece.deck]
                val pts = piece.points
                if (pts.size < 2 || deck.lifts.isEmpty()) continue
                val end = if (last) pts[pts.size - 1] else pts[0]
                val inner = if (last) pts[pts.size - 2] else pts[1]
                val dx = end.x - inner.x
                val dz = end.z - inner.z
                val span = sqrt(dx * dx + dz * dz)
                if (!(span > 1e-6)) continue
                val bed = roadGround(end, null, onDeck = false)
                val rise = pieceRise(result, number, end, bed)
                var nearest = Double.POSITIVE_INFINITY
                for (lift in deck.lifts) nearest = SwiftMath.min(nearest, dist(end, lift.point))
                val drop = SwiftMath.min(
                    SwiftMath.min(gain, deck.grade * SwiftMath.max(nearest - DIP_CLEAR, 0.0).toFloat()),
                    rise - floorRise(deck, end, piece.level, bed),
                )
                if (!(drop > 0.05f)) continue
                val run = levelRun(end, Point(dx / span, dz / span), rise, (rise / grade(piece.kind)).toDouble(), result)
                if (run == 0f) planned.add(Plan(number, last, drop, SwiftMath.max(nearest - PLATEAU.toDouble(), 0.0)))
            }
            if (planned.isEmpty()) return
            data class Touch(val piece: Int, val last: Boolean, val point: Point)
            val touching = LinkedHashMap<Int, MutableList<Touch>>()
            for ((number, piece) in result.pieces.withIndex()) {
                if (piece.points.size < 2) continue
                for ((last, endPt) in listOf(false to piece.points[0], true to piece.points[piece.points.size - 1])) {
                    for (other in others(endPt, number)) {
                        if (result.pieces[other].deck == piece.deck) {
                            touching.getOrPut(other) { mutableListOf() }.add(Touch(number, last, endPt))
                        }
                    }
                }
            }
            data class MarkItem(val piece: Int, val from: Double, val drop: Float, val flat: Double)
            // Decision 2256: how much lower than a main road of its deck a link road's bridge would stand where its
            // middle still lies on that road's surface; 0 off it, and not of besides, which come down with it.
            fun step(number: Int, along: Double, drop: Float, besides: Set<Int>): Float {
                val piece = result.pieces[number]
                val deck = result.decks[piece.deck]
                val q = piece.point(along)
                val reach = half(RoadKind.MOTORWAY).toDouble()
                val low = key(q.x - reach, q.z - reach)
                val high = key(q.x + reach, q.z + reach)
                val seen = LinkedHashSet<Int>()
                var most = 0f
                var own: Float? = null
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        for ((other, index) in result.segments[ChunkKey(column, row)].orEmpty()) {
                            val main = result.pieces[other]
                            if (main.deck != piece.deck || main.isRamp || besides.contains(other) || seen.contains(other)) continue
                            val a = main.points[index - 1]
                            val b = main.points[index]
                            val dx = b.x - a.x
                            val dz = b.z - a.z
                            val squared = dx * dx + dz * dz
                            if (!(squared > 1e-6 && SwiftMath.nearest(q, a, b).distance < half(main.kind).toDouble())) continue
                            // Beside it, not past one of its ends.
                            val share = ((q.x - a.x) * dx + (q.z - a.z) * dz) / squared
                            if ((share < 0.0 && index == 1) || (share > 1.0 && index == main.points.size - 1)) continue
                            seen.add(other)
                            val mine = own ?: levelRise(result, number, q, deckRise(deck, q, piece.level), along)
                            own = mine
                            val there = main.travelled(q)
                            val theirs = levelRise(result, other, q, deckRise(deck, q, main.level), there)
                            if (!(abs(mine - theirs) < LEVEL_GAP)) continue
                            most = SwiftMath.max(most, drop - main.dip(there))
                        }
                    }
                }
                return most
            }
            // The main roads' ends first: a link road ending beside one comes down with it.
            for (plan in planned.filter { !result.pieces[it.piece].isRamp } + planned.filter { result.pieces[it.piece].isRamp }) {
                val piece = result.pieces[plan.piece]
                val deck = result.decks[piece.deck]
                val whole = pieceLen(plan.piece)
                val inward = if (plan.last) -1.0 else 1.0
                val from = if (plan.last) whole else 0.0
                val turn = from + inward * SwiftMath.min(plan.flat, whole)
                val far = from + inward * SwiftMath.min(plan.flat + (plan.drop / deck.grade).toDouble(), whole)
                var g = deck.grade
                if (abs(far - turn) > 1.0) {
                    val nearPt = piece.point(turn)
                    val awayPt = piece.point(far)
                    // Decision 2384: by its height over the ground alone.
                    val falling = (levelRise(result, plan.piece, awayPt, deckRise(deck, awayPt, piece.level, overGround = true), far) -
                        levelRise(result, plan.piece, nearPt, deckRise(deck, nearPt, piece.level, overGround = true), turn)) / abs(far - turn).toFloat()
                    if (falling > 0.002f) {
                        g = (if (piece.isRamp) rampGrade(piece.kind) else deck.grade) - falling
                        if (!(g >= 0.005f)) continue
                    }
                }
                var drop = plan.drop
                var marks = mutableListOf<MarkItem>()
                while (drop > 0.05f) {
                    marks = mutableListOf()
                    var left = 0f
                    val seen = LinkedHashSet<Int>()
                    val queue = mutableListOf(MarkItem(plan.piece, if (plan.last) pieceLen(plan.piece) else 0.0, drop, plan.flat))
                    fun rest(item: MarkItem, along: Double): Pair<Float, Double> {
                        val gone = abs(along - item.from)
                        return SwiftMath.min(item.drop, item.drop - g * (gone - item.flat).toFloat()) to SwiftMath.max(item.flat - gone, 0.0)
                    }
                    while (queue.isNotEmpty()) {
                        var bestIdx = 0
                        for (i in 1 until queue.size) {
                            val b = queue[bestIdx]
                            val c = queue[i]
                            if (b.drop < c.drop || (b.drop == c.drop && -b.piece < -c.piece)) bestIdx = i
                        }
                        val item = queue.removeAt(bestIdx)
                        if (!seen.add(item.piece)) continue
                        marks.add(item)
                        val curPiece = result.pieces[item.piece]
                        val total = pieceLen(item.piece)
                        for ((at, pt) in listOf(0.0 to curPiece.points[0], total to curPiece.points[curPiece.points.size - 1])) {
                            val (rDrop, rFlat) = rest(item, at)
                            if (!(rDrop > 0.01f)) continue
                            for (other in others(pt, item.piece)) {
                                if (result.pieces[other].deck != curPiece.deck || seen.contains(other)) continue
                                val along = result.pieces[other].travelled(pt)
                                val otherWhole = pieceLen(other)
                                if (along <= JOIN) {
                                    queue.add(MarkItem(other, 0.0, rDrop, rFlat))
                                } else if (along >= otherWhole - JOIN) {
                                    queue.add(MarkItem(other, otherWhole, rDrop, rFlat))
                                } else {
                                    left = SwiftMath.max(left, rDrop)
                                }
                            }
                        }
                        for (touch in touching[item.piece].orEmpty()) {
                            if (seen.contains(touch.piece)) continue
                            val along = curPiece.travelled(touch.point)
                            if (!(along > JOIN && along < total - JOIN)) continue
                            val (rDrop, rFlat) = rest(item, along)
                            if (rDrop > 0.01f) {
                                queue.add(MarkItem(touch.piece, if (touch.last) pieceLen(touch.piece) else 0.0, rDrop, rFlat))
                            }
                        }
                    }
                    // Decision 2256: nor may any of the link roads coming down stand under the main road they lie on.
                    for (mark in marks) {
                        if (!result.pieces[mark.piece].isRamp) continue
                        val total = pieceLen(mark.piece)
                        val way = if (mark.from > 0.0) -1.0 else 1.0
                        var out = 0.0
                        while (out <= total) {
                            val (rDrop, _) = rest(mark, mark.from + way * out)
                            if (!(rDrop > LINK_STEP)) break
                            val under = step(mark.piece, mark.from + way * out, rDrop, seen)
                            if (under > LINK_STEP) left = SwiftMath.max(left, under)
                            out += RAMP_SAMPLE
                        }
                    }
                    if (!(left > 0f)) break
                    drop -= left
                }
                if (!(drop > 0.05f)) continue
                for (m in marks) result.pieces[m.piece].dips.add(Dip(m.from, m.drop, m.flat, g))
            }
        }

        fun levelHeights(result: RoadBridges, others: (Point, Int) -> List<Int>) {
            val top = LinkedHashMap<Int, Int>()
            for (piece in result.pieces) top[piece.deck] = maxOf(top[piece.deck] ?: 0, piece.level)
            val lower = result.pieces.indices.filter {
                val piece = result.pieces[it]
                piece.level < (top[piece.deck] ?: 0) && piece.points.size >= 2
            }
            if (lower.isEmpty()) return
            for (number in lower) result.pieces[number].ceiling = rise(result.pieces[number].level)
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))

            data class LookedSample(val along: Double, val point: Point, val direction: Point)
            val looked = LinkedHashMap<Int, MutableList<LookedSample>>()
            for (number in lower) {
                val piece = result.pieces[number]
                val found = mutableListOf<LookedSample>()
                var travelled = 0.0
                for (i in 0 until piece.points.size - 1) {
                    val a = piece.points[i]
                    val b = piece.points[i + 1]
                    val length = dist(a, b)
                    if (length > 1e-6) {
                        val direction = Point((b.x - a.x) / length, (b.z - a.z) / length)
                        var along = if (found.isEmpty()) 0.0 else RAMP_SAMPLE - (travelled % RAMP_SAMPLE)
                        while (along < length) {
                            found.add(LookedSample(travelled + along, Point(a.x + direction.x * along, a.z + direction.z * along), direction))
                            along += RAMP_SAMPLE
                        }
                    }
                    travelled += length
                }
                val last = found.lastOrNull()
                if (last != null && travelled > last.along + 1e-9) {
                    found.add(LookedSample(travelled, piece.points[piece.points.size - 1], last.direction))
                }
                if (found.isNotEmpty()) looked[number] = found
            }

            data class Touch(val piece: Int, val other: Int, val point: Point)
            val touches = mutableListOf<Touch>()
            for ((number, piece) in result.pieces.withIndex()) {
                if (piece.points.size < 2) continue
                for (end in listOf(piece.points[0], piece.points[piece.points.size - 1])) {
                    for (other in others(end, number)) {
                        if (result.pieces[other].deck != piece.deck) continue
                        if (looked[number] != null) touches.add(Touch(number, other, end))
                        if (looked[other] != null) touches.add(Touch(other, number, end))
                    }
                }
            }
            for (touch in touches) {
                val along = result.pieces[touch.piece].travelled(touch.point)
                val samples = looked[touch.piece] ?: continue
                if (samples.any { abs(it.along - along) < 0.05 }) continue
                val at = samples.indexOfFirst { it.along > along }.let { if (it < 0) samples.size else it }
                val direction = samples[maxOf(at - 1, 0)].direction
                samples.add(at, LookedSample(along, touch.point, direction))
            }

            data class BridgeCross(val piece: Int, val other: Int, val point: Point, val along: Double)
            val crossings = mutableListOf<BridgeCross>()
            for (number in lower) {
                val piece = result.pieces[number]
                var travelled = 0.0
                for (i in 0 until piece.points.size - 1) {
                    val a = piece.points[i]
                    val b = piece.points[i + 1]
                    val length = dist(a, b)
                    if (length > 1e-6) {
                        val low = key(SwiftMath.min(a.x, b.x), SwiftMath.min(a.z, b.z))
                        val high = key(SwiftMath.max(a.x, b.x), SwiftMath.max(a.z, b.z))
                        // By 64 bits, as Swift's: 32 run over past the 21,474th bridge.
                        val seen = LinkedHashSet<Long>()
                        for (row in low.row..high.row) {
                            for (column in low.column..high.column) {
                                for ((other, at) in result.segments[ChunkKey(column, row)].orEmpty()) {
                                    if (other == number) continue
                                    val them = result.pieces[other]
                                    if (them.deck != piece.deck || !seen.add(other * 100_000L + at)) continue
                                    val c = them.points[at - 1]
                                    val d = them.points[at]
                                    val span = dist(c, d)
                                    if (!(span > 1e-6)) continue
                                    val share = SwiftMath.crossing(a, b, c, d) ?: continue
                                    if (!(abs((b.x - a.x) * (d.z - c.z) - (b.z - a.z) * (d.x - c.x)) / (length * span) >= CROSSING_SINE)) continue
                                    val p = Point(a.x + (b.x - a.x) * share, a.z + (b.z - a.z) * share)
                                    val ends = listOf(piece.points[0], piece.points[piece.points.size - 1], them.points[0], them.points[them.points.size - 1])
                                    if (ends.any { dist(it, p) < 2.0 }) continue
                                    crossings.add(BridgeCross(number, other, p, travelled + share * length))
                                }
                            }
                        }
                    }
                    travelled += length
                }
            }
            for (crossing in crossings) {
                val samples = looked[crossing.piece] ?: continue
                if (samples.any { abs(it.along - crossing.along) < 0.05 }) continue
                val at = samples.indexOfFirst { it.along > crossing.along }.let { if (it < 0) samples.size else it }
                samples.add(at, LookedSample(crossing.along, crossing.point, samples[maxOf(at - 1, 0)].direction))
            }

            data class Hold(
                val sample: Int,
                val other: Int,
                val point: Point,
                val deck: Float,
                val along: Double,
                val crossing: Boolean,
                val own: Float,
            )
            val holds = LinkedHashMap<Int, MutableList<Hold>>()
            fun addHold(number: Int, index: Int, other: Int, point: Point, crossing: Boolean = false) {
                val deck = result.decks[result.pieces[other].deck]
                val d = deckRise(deck, point, result.pieces[other].level)
                holds.getOrPut(number) { mutableListOf() }.add(
                    Hold(index, other, point, d, result.pieces[other].travelled(point), crossing, if (crossing) deckRise(deck, point, result.pieces[number].level) else 0f),
                )
            }
            for (touch in touches) {
                val along = result.pieces[touch.piece].travelled(touch.point)
                val index = looked[touch.piece]?.indexOfFirst { abs(it.along - along) < 0.05 } ?: -1
                if (index >= 0) addHold(touch.piece, index, touch.other, touch.point)
            }
            for (crossing in crossings) {
                val index = looked[crossing.piece]?.indexOfFirst { abs(it.along - crossing.along) < 0.05 } ?: -1
                if (index >= 0) addHold(crossing.piece, index, crossing.other, crossing.point, crossing = true)
            }
            val meets = LinkedHashMap<Int, LinkedHashMap<Int, MutableList<Point>>>()
            for (touch in touches) {
                meets.getOrPut(touch.piece) { LinkedHashMap() }.getOrPut(touch.other) { mutableListOf() }.add(touch.point)
            }
            for (number in lower) {
                val samples = looked[number] ?: continue
                val piece = result.pieces[number]
                val h = half(piece.kind, ramp = piece.isRamp).toDouble()
                val reach = h + half(RoadKind.MOTORWAY).toDouble()
                for ((index, sample) in samples.withIndex()) {
                    val q = sample.point
                    val low = key(q.x - reach, q.z - reach)
                    val high = key(q.x + reach, q.z + reach)
                    val seen = LinkedHashSet<Int>()
                    seen.add(number)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for ((other, at) in result.segments[ChunkKey(column, row)].orEmpty()) {
                                val beside = result.pieces[other]
                                if (beside.deck != piece.deck || seen.contains(other)) continue
                                val c = beside.points[at - 1]
                                val d = beside.points[at]
                                val span = dist(c, d)
                                val on = SwiftMath.nearest(q, c, d)
                                val width = h + half(beside.kind, ramp = beside.isRamp).toDouble()
                                if (!(span > 1e-6 && on.distance < width)) continue
                                val alongFlag = abs(sample.direction.x * (d.z - c.z) - sample.direction.z * (d.x - c.x)) / span < CROSSING_SINE
                                val nearMeet = meets[number]?.get(other).orEmpty().any { dist(it, q) < width + RAMP_SAMPLE }
                                if (!(alongFlag || nearMeet)) continue
                                seen.add(other)
                                addHold(number, index, other, on.point)
                            }
                        }
                    }
                }
            }

            for (pass in 0 until 12) {
                var changed = false
                for (number in lower) {
                    val samples = looked[number] ?: continue
                    val found = holds[number] ?: continue
                    val piece = result.pieces[number]
                    val ceiling = piece.ceiling ?: continue
                    val need = FloatArray(samples.size)
                    for (hold in found) {
                        val r = pieceRise(result, hold.other, hold.point, hold.deck, hold.along)
                        if (hold.crossing) {
                            val mine = pieceRise(result, number, hold.point, hold.own, samples[hold.sample].along)
                            if (!(r - mine > 0.3f && r - mine < 4.8f)) continue
                        }
                        if (r > ceiling && r > need[hold.sample]) need[hold.sample] = r
                    }
                    if (!need.any { it > ceiling + 0.01f } && piece.lifted.isEmpty()) continue
                    val slope = rampGrade(piece.kind)
                    for (index in 1 until samples.size) {
                        need[index] = SwiftMath.max(need[index], need[index - 1] - slope * (samples[index].along - samples[index - 1].along).toFloat())
                    }
                    for (index in samples.size - 2 downTo 0) {
                        need[index] = SwiftMath.max(need[index], need[index + 1] - slope * (samples[index + 1].along - samples[index].along).toFloat())
                    }
                    var lifted = samples.indices.map { LiftedSample(samples[it].along, SwiftMath.max(need[it], ceiling)) }
                    if (lifted.none { it.rise > ceiling + 0.01f }) lifted = emptyList()
                    if (lifted.size == piece.lifted.size) {
                        lifted = lifted.indices.map { i ->
                            LiftedSample(lifted[i].along, SwiftMath.max(lifted[i].rise, piece.lifted[i].rise))
                        }
                    }
                    val grew = lifted.size != piece.lifted.size ||
                        lifted.indices.any { i -> lifted[i].rise > piece.lifted[i].rise + 0.05f }
                    if (grew) {
                        result.pieces[number].lifted = lifted
                        changed = true
                    }
                }
                if (!changed) break
            }
        }

        /** Decision 2342 (LINK-ON-LINK): exact port of `Map3DScene.Builder.levelLinks(into:others:)`. */
        fun levelLinks(result: RoadBridges, others: (Point, Int) -> List<Int>) {
            val links = result.pieces.indices.filter {
                result.pieces[it].isRamp && result.pieces[it].points.size >= 2 && result.decks[result.pieces[it].deck].lifts.isNotEmpty()
            }
            if (links.isEmpty()) return
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))

            data class Sample(val along: Double, val point: Point, val direction: Point)
            val samples = LinkedHashMap<Int, List<Sample>>()
            val rises = LinkedHashMap<Int, FloatArray>()
            for (number in links) {
                val piece = result.pieces[number]
                val found = mutableListOf<Sample>()
                var travelled = 0.0
                for (i in 0 until piece.points.size - 1) {
                    val a = piece.points[i]
                    val b = piece.points[i + 1]
                    val length = dist(a, b)
                    if (length > 1e-6) {
                        val direction = Point((b.x - a.x) / length, (b.z - a.z) / length)
                        var along = if (found.isEmpty()) 0.0 else RAMP_SAMPLE - (travelled % RAMP_SAMPLE)
                        while (along < length) {
                            found.add(Sample(travelled + along, Point(a.x + direction.x * along, a.z + direction.z * along), direction))
                            along += RAMP_SAMPLE
                        }
                    }
                    travelled += length
                }
                val last = found.lastOrNull() ?: continue
                if (travelled > last.along + 1e-9) found.add(Sample(travelled, piece.points[piece.points.size - 1], last.direction))
                if (found.size < 2) continue
                samples[number] = found
                val deck = result.decks[piece.deck]
                rises[number] = FloatArray(found.size) {
                    pieceRise(result, number, found[it].point, deckRise(deck, found[it].point, piece.level), found[it].along)
                }
            }
            fun rise(number: Int, along: Double): Float? {
                val found = samples[number] ?: return null
                val heights = rises[number] ?: return null
                var index = 1
                while (index < found.size - 1 && found[index].along < along) index += 1
                val before = found[index - 1].along
                val after = found[index].along
                val t = if (after > before) SwiftMath.min(SwiftMath.max((along - before) / (after - before), 0.0), 1.0).toFloat() else 0f
                return heights[index - 1] + (heights[index] - heights[index - 1]) * t
            }

            data class Hold(val sample: Int, val other: Int, val along: Double, val main: Float?)
            data class Lying(val sample: Int, val along: Double, val main: Float?, val gap: Float)
            data class Near(val distance: Double, val index: Int)
            val holds = LinkedHashMap<Int, MutableList<Hold>>()
            val reach = RoadKind.MOTORWAY.width(ramp = false).toDouble() / 2.0
            for (number in links) {
                val found = samples[number] ?: continue
                val own = rises[number] ?: continue
                val piece = result.pieces[number]
                val whole = found[found.size - 1].along
                val on = LinkedHashMap<Int, MutableList<Lying>>()
                for ((index, sample) in found.withIndex()) {
                    val q = sample.point
                    val low = key(q.x - reach, q.z - reach)
                    val high = key(q.x + reach, q.z + reach)
                    val best = LinkedHashMap<Int, Near>()
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for ((other, at) in result.segments[ChunkKey(column, row)].orEmpty()) {
                                if (other == number) continue
                                val them = result.pieces[other]
                                if (them.deck != piece.deck) continue
                                val off = SwiftMath.nearest(q, them.points[at - 1], them.points[at]).distance
                                if (!(off < them.kind.width(ramp = them.isRamp).toDouble() / 2.0)) continue
                                val kept = best[other]
                                if (kept != null && (kept.distance < off || kept.distance == off && kept.index <= at)) continue
                                best[other] = Near(off, at)
                            }
                        }
                    }
                    for (other in best.keys.sorted()) {
                        val near = best.getValue(other)
                        val them = result.pieces[other]
                        val a = them.points[near.index - 1]
                        val b = them.points[near.index]
                        val span = dist(a, b)
                        if (!(span > 1e-6) ||
                            !(abs(sample.direction.x * (b.z - a.z) - sample.direction.z * (b.x - a.x)) / span < CROSSING_SINE)
                        ) {
                            continue
                        }
                        val along = them.travelled(q)
                        val main = if (samples[other] == null) {
                            pieceRise(result, other, q, deckRise(result.decks[them.deck], q, them.level), along)
                        } else {
                            null
                        }
                        val theirs = main ?: rise(other, along) ?: continue
                        on.getOrPut(other) { mutableListOf() }.add(Lying(index, along, main, theirs - own[index]))
                    }
                }
                for (other in on.keys.sorted()) {
                    val lying = on.getValue(other)
                    if (piece.opensFirst && lying.minOf { found[it.sample].along } <= LINK_LANDS) continue
                    if (piece.opensLast && lying.maxOf { found[it.sample].along } >= whole - LINK_LANDS) continue
                    for (item in lying) {
                        if (item.gap > LINK_STEP && item.gap < LINK_STOREY) {
                            holds.getOrPut(number) { mutableListOf() }.add(Hold(item.sample, other, item.along, item.main))
                        }
                    }
                }
                for ((index, end) in listOf(0 to piece.points[0], found.size - 1 to piece.points[piece.points.size - 1])) {
                    for (other in others(end, number)) {
                        if (samples[other] == null || result.pieces[other].deck != piece.deck) continue
                        holds.getOrPut(number) { mutableListOf() }.add(Hold(index, other, result.pieces[other].travelled(end), null))
                    }
                }
            }
            for (number in links) {
                val found = samples[number] ?: continue
                val piece = result.pieces[number]
                for ((index, end) in listOf(0 to piece.points[0], found.size - 1 to piece.points[piece.points.size - 1])) {
                    for (other in others(end, number)) {
                        if (result.pieces[other].deck != piece.deck) continue
                        val theirs = samples[other] ?: continue
                        val along = result.pieces[other].travelled(end)
                        val nearest = theirs.indices.minByOrNull { abs(theirs[it].along - along) } ?: continue
                        holds.getOrPut(other) { mutableListOf() }.add(Hold(nearest, number, found[index].along, null))
                    }
                }
            }
            val moved = LinkedHashSet<Int>()
            for (pass in 0 until 12) {
                var changed = false
                for (number in links) {
                    val found = samples[number] ?: continue
                    val list = holds[number] ?: continue
                    val before = rises[number] ?: continue
                    val need = before.copyOf()
                    for (hold in list) {
                        val theirs = hold.main ?: rise(hold.other, hold.along) ?: continue
                        if (!(theirs - need[hold.sample] < LINK_STOREY)) continue
                        need[hold.sample] = SwiftMath.max(need[hold.sample], theirs)
                    }
                    if (need.indices.none { need[it] > before[it] + 0.05f }) continue
                    val slope = rampGrade(result.pieces[number].kind)
                    for (index in 1 until found.size) {
                        need[index] = SwiftMath.max(need[index], need[index - 1] - slope * (found[index].along - found[index - 1].along).toFloat())
                    }
                    for (index in found.size - 2 downTo 0) {
                        need[index] = SwiftMath.max(need[index], need[index + 1] - slope * (found[index + 1].along - found[index].along).toFloat())
                    }
                    rises[number] = need
                    moved.add(number)
                    changed = true
                }
                if (!changed) break
            }
            for (number in moved) {
                val found = samples.getValue(number)
                val heights = rises.getValue(number)
                result.pieces[number].held = found.indices.map { LiftedSample(found[it].along, heights[it]) }
            }
        }

        fun rampDistances(result: RoadBridges, turned: Set<Int>, others: (Point, Int) -> List<Int>) {
            val pieces = result.pieces
            val mains = LinkedHashSet<Int>()
            for (piece in pieces) if (!piece.isRamp) mains.add(piece.deck)
            val ramps = pieces.indices.filter {
                pieces[it].isRamp && mains.contains(pieces[it].deck) && pieces[it].points.size >= 2 && result.decks[pieces[it].deck].lifts.isNotEmpty()
            }
            if (ramps.isEmpty()) return
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            fun onMain(q: Point, deck: Int, halfW: Double): Int? {
                var found: Int? = null
                val reach = halfW + half(RoadKind.MOTORWAY).toDouble()
                val low = key(q.x - reach, q.z - reach)
                val high = key(q.x + reach, q.z + reach)
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        for ((number, index) in result.segments[ChunkKey(column, row)].orEmpty()) {
                            val piece = pieces[number]
                            if (piece.deck != deck || piece.isRamp) continue
                            if (SwiftMath.nearest(q, piece.points[index - 1], piece.points[index]).distance < halfW + half(piece.kind).toDouble()) {
                                found = maxOf(found ?: piece.level, piece.level)
                            }
                        }
                    }
                }
                return found
            }

            data class SampleNode(val piece: Int, val along: Double, val point: Point)
            val first = LinkedHashMap<Int, Int>()
            val finalIdx = LinkedHashMap<Int, Int>()
            val samples = mutableListOf<SampleNode>()
            for (number in ramps) {
                first[number] = samples.size
                val points = pieces[number].points
                var travelled = 0.0
                samples.add(SampleNode(number, 0.0, points[0]))
                for (i in 0 until points.size - 1) {
                    val a = points[i]
                    val b = points[i + 1]
                    val length = dist(a, b)
                    var along = RAMP_SAMPLE - (travelled % RAMP_SAMPLE)
                    while (along < length) {
                        samples.add(SampleNode(number, travelled + along, Point(a.x + (b.x - a.x) * along / length, a.z + (b.z - a.z) * along / length)))
                        along += RAMP_SAMPLE
                    }
                    travelled += length
                }
                val pieceFirst = first[number] ?: samples.size
                if (travelled > samples[samples.size - 1].along + 1e-9 || samples.size - pieceFirst < 2) {
                    samples.add(SampleNode(number, travelled, points[points.size - 1]))
                }
                finalIdx[number] = samples.size - 1
            }

            val edges = Array(samples.size) { mutableListOf<Pair<Int, Double>>() }
            val portals = mutableListOf<Int>()
            val junctions = mutableListOf<Int>()
            for (number in ramps) {
                val low = first[number] ?: continue
                val high = finalIdx[number] ?: continue
                for (node in low until high) {
                    val length = samples[node + 1].along - samples[node].along
                    edges[node].add((node + 1) to length)
                    edges[node + 1].add(node to length)
                }
                if (pieces[number].opensFirst) portals.add(low)
                if (pieces[number].opensLast) portals.add(high)
                for (node in listOf(low, high)) {
                    val p = samples[node].point
                    for (other in others(p, number)) {
                        if (pieces[other].deck != pieces[number].deck) continue
                        if (pieces[other].isRamp) {
                            val oLow = first[other]
                            val oHigh = finalIdx[other]
                            if (oLow != null && oHigh != null) {
                                val lowVal: Int = oLow
                                val highVal: Int = oHigh
                                val ends = listOf(lowVal, highVal).filter { dist(samples[it].point, p) <= JOIN }
                                for (otherNode in ends) edges[node].add(otherNode to 0.0)
                                if (ends.isEmpty()) {
                                    var nearest: Int = lowVal
                                    var nearestDist = dist(samples[lowVal].point, p)
                                    for (cand in (lowVal + 1)..highVal) {
                                        val d = dist(samples[cand].point, p)
                                        if (d < nearestDist) {
                                            nearestDist = d
                                            nearest = cand
                                        }
                                    }
                                    edges[node].add(nearest to nearestDist)
                                    edges[nearest].add(node to nearestDist)
                                }
                            }
                        } else {
                            junctions.add(node)
                        }
                    }
                }
            }
            if (portals.isEmpty()) return

            fun dijkstra(sources: List<Int>, start: Map<Int, Double> = emptyMap()): DoubleArray {
                val found = DoubleArray(samples.size) { Double.POSITIVE_INFINITY }
                val heapDist = mutableListOf<Double>()
                val heapNode = mutableListOf<Int>()
                fun less(a: Int, b: Int): Boolean =
                    heapDist[a] < heapDist[b] || (heapDist[a] == heapDist[b] && heapNode[a] < heapNode[b])
                fun swap(a: Int, b: Int) {
                    val td = heapDist[a]
                    heapDist[a] = heapDist[b]
                    heapDist[b] = td
                    val tn = heapNode[a]
                    heapNode[a] = heapNode[b]
                    heapNode[b] = tn
                }
                fun push(d: Double, node: Int) {
                    heapDist.add(d)
                    heapNode.add(node)
                    var child = heapDist.size - 1
                    while (child > 0 && less(child, (child - 1) / 2)) {
                        swap(child, (child - 1) / 2)
                        child = (child - 1) / 2
                    }
                }
                fun pop(): Pair<Double, Int> {
                    val top = heapDist[0] to heapNode[0]
                    val last = heapDist.size - 1
                    heapDist[0] = heapDist[last]
                    heapNode[0] = heapNode[last]
                    heapDist.removeAt(last)
                    heapNode.removeAt(last)
                    var pIdx = 0
                    while (true) {
                        var smallest = pIdx
                        val c1 = 2 * pIdx + 1
                        val c2 = 2 * pIdx + 2
                        if (c1 < heapDist.size && less(c1, smallest)) smallest = c1
                        if (c2 < heapDist.size && less(c2, smallest)) smallest = c2
                        if (smallest == pIdx) break
                        swap(pIdx, smallest)
                        pIdx = smallest
                    }
                    return top
                }
                val unique = LinkedHashSet(sources).sorted()
                for (src in unique) push(start[src] ?: 0.0, src)
                while (heapDist.isNotEmpty()) {
                    val (d, node) = pop()
                    if (!(d < found[node])) continue
                    found[node] = d
                    for ((nextNode, edgeLen) in edges[node]) {
                        if (d + edgeLen < found[nextNode]) push(d + edgeLen, nextNode)
                    }
                }
                return found
            }

            var down = dijkstra(portals)
            // Decision 2256: the way to the nearest open end of a link road that leaves its main road: not one going
            // on beside it, nor one ending where the main road's own bridge does.
            val mainEnds = mutableListOf<Pair<Int, Point>>()
            for (piece in pieces) {
                if (piece.isRamp) continue
                if (piece.opensFirst) mainEnds.add(piece.deck to piece.points[0])
                if (piece.opensLast) mainEnds.add(piece.deck to piece.points[piece.points.size - 1])
            }
            val leaving = portals.filter { node ->
                val piece = pieces[samples[node].piece]
                val inner = if (node == first[samples[node].piece]) node + 1 else node - 1
                val p = samples[node].point
                val q = samples[inner].point
                val length = dist(p, q)
                if (!(length > 1e-6)) return@filter true
                val on = Point(p.x + (p.x - q.x) / length * LINK_LANDS, p.z + (p.z - q.z) / length * LINK_LANDS)
                onMain(on, piece.deck, piece.kind.width(ramp = true).toDouble() / 2.0) == null &&
                    mainEnds.none { it.first == piece.deck && dist(it.second, p) <= LINK_LANDS }
            }
            val away = if (leaving.size == portals.size) down else dijkstra(leaving)
            for ((node, sample) in samples.withIndex()) {
                if (!down[node].isFinite()) continue
                val piece = pieces[sample.piece]
                val level = onMain(sample.point, piece.deck, piece.kind.width(ramp = true).toDouble() / 2.0) ?: continue
                val maxLift = result.decks[piece.deck].lifts.maxOfOrNull { it.rise } ?: 0f
                val rise = SwiftMath.min(maxLift.toDouble(), rise(level).toDouble())
                // Decision 2256: one whose middle is still on a main road of its own level always leaves it there.
                if (down[node] * rampGrade(piece.kind).toDouble() >= rise ||
                    (away[node] == down[node] && !turned.contains(sample.piece) && onMain(sample.point, piece.deck, 0.0) == piece.level)
                ) {
                    junctions.add(node)
                }
            }
            if (junctions.isEmpty()) return
            val up = dijkstra(junctions)
            val start = LinkedHashMap<Int, Double>()
            for (portal in portals) {
                if (!up[portal].isFinite()) continue
                val piece = pieces[samples[portal].piece]
                val rise = result.decks[piece.deck].lifts.maxOfOrNull { it.rise } ?: 0f
                val short = (rise / rampGrade(piece.kind)).toDouble() - up[portal]
                if (short > 1.0) start[portal] = SwiftMath.min(short, LONGEST_RAMP.toDouble())
            }
            if (start.isNotEmpty()) down = dijkstra(portals, start)
            // Decision 2384: what the decks are held higher by than over their own ground, going on along the link roads.
            val higher = FloatArray(samples.size) {
                val piece = pieces[samples[it].piece]
                val deck = result.decks[piece.deck]
                val more = deckRise(deck, samples[it].point, piece.level) - deckRise(deck, samples[it].point, piece.level, overGround = true)
                SwiftMath.min(SwiftMath.max(more, 0f), SLACK_MOST)
            }
            val held = higher.indices.filter { higher[it] > 0f }
            val from = LinkedHashMap<Int, Double>()
            for (node in held) from[node] = (SLACK_MOST - higher[node]).toDouble() / SLACK_GRADE
            val past = dijkstra(held, from)
            fun slack(node: Int): Float =
                if (past[node].isFinite()) SwiftMath.max(SLACK_MOST - (past[node] * SLACK_GRADE).toFloat() - higher[node], 0f) else 0f
            for (number in ramps) {
                val low = first[number] ?: continue
                val high = finalIdx[number] ?: continue
                var anyDown = false
                var anyUp = false
                for (n in low..high) {
                    if (down[n].isFinite()) anyDown = true
                    if (up[n].isFinite()) anyUp = true
                }
                if (!anyDown || !anyUp) continue
                result.pieces[number].ramp = Ramp((low..high).map { RampSample(samples[it].along, down[it], up[it], slack(it)) })
            }
        }

        fun underHigherDeck(p: Point, along: Dir, rise: Float): Boolean {
            val bridges = roadBridges
            val reach = half(RoadKind.MOTORWAY).toDouble()
            val low = key(p.x - reach, p.z - reach)
            val high = key(p.x + reach, p.z + reach)
            val seen = LinkedHashSet<Int>()
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    for ((number, index) in bridges.segments[ChunkKey(column, row)].orEmpty()) {
                        if (seen.contains(number)) continue
                        val piece = bridges.pieces[number]
                        val a = piece.points[index - 1]
                        val b = piece.points[index]
                        if (!(SwiftMath.nearest(p, a, b).distance <= half(piece.kind, ramp = piece.isRamp).toDouble())) continue
                        val dx = b.x - a.x
                        val dz = b.z - a.z
                        val length = sqrt(dx * dx + dz * dz)
                        if (!(length >= 1.0 && abs(dx * along.x + dz * along.z) / length >= 0.9)) continue
                        val share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (length * length)
                        if ((share < 0.0 && index == 1 && piece.opensFirst) ||
                            (share > 1.0 && index == piece.points.size - 1 && piece.opensLast)
                        ) {
                            continue
                        }
                        seen.add(number)
                        val over = pieceRise(bridges, number, p) - rise
                        if (over > 0.3f && over < 4.8f) return true
                    }
                }
            }
            return false
        }

        fun roadRise(at: Point, along: Dir?, onDeck: Boolean, requestedLevel: Int? = null): RoadRiseResult {
            if (roadBridges.isEmpty && !hasRoadGrade) return RoadRiseResult(0f, false)
            val k = key(at.x, at.z)
            val bridges = bridgesNear(roadBridges, k, decks = onDeck, ends = true, joins = !onDeck)
            var bestRise = 0f
            var bestOnBridge = false
            var bedCache: Float? = null
            fun ground(): Float {
                bedCache?.let { return it }
                val found = roadGround(at, along, onDeck)
                bedCache = found
                return found
            }

            val candidates = mutableListOf<DeckCandidate>()
            if (onDeck) {
                for ((number, index) in bridges.segments[k].orEmpty()) {
                    val piece = bridges.pieces[number]
                    val a = piece.points[index - 1]
                    val b = piece.points[index]
                    val dist = SwiftMath.nearest(at, a, b).distance
                    if (!(dist <= half(piece.kind).toDouble() + 0.5)) continue
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    val share = if (length > 0.0) ((at.x - a.x) * dx + (at.z - a.z) * dz) / (length * length) else 0.5
                    if ((share < 0.0 && index == 1 && piece.opensFirst) ||
                        (share > 1.0 && index == piece.points.size - 1 && piece.opensLast)
                    ) {
                        continue
                    }
                    if (along != null && !(length < 1.0 || abs(dx * along.x + dz * along.z) / length >= 0.9)) continue
                    candidates.add(DeckCandidate(piece.deck, dist, number))
                }
            }

            val nearest = LinkedHashMap<Int, Pair<Double, Int>>()
            val matched: List<DeckCandidate>? = if (requestedLevel != null && requestedLevel > 0) {
                val clamped = minOf(requestedLevel, MAX_LEVEL)
                val exact = candidates.filter { bridges.pieces[it.piece].level == clamped }
                if (exact.isEmpty() || handsOver(exact, candidates, bridges, at)) null else exact
            } else {
                null
            }
            val pickFrom = matched ?: candidates
            if (pickFrom.isNotEmpty()) {
                var closest = pickFrom[0]
                for (i in 1 until pickFrom.size) {
                    val c = pickFrom[i]
                    if (c.distance < closest.distance || (c.distance == closest.distance && c.piece < closest.piece)) {
                        closest = c
                    }
                }
                val level = bridges.pieces[closest.piece].level
                val hung = candidates.any { bridges.pieces[it.piece].level != level } && hangsFromCables(at.x.toFloat(), at.z.toFloat())
                val pool = if (hung) candidates else (matched ?: candidates.filter { bridges.pieces[it.piece].level == level })
                for (found in pool) {
                    val kept = nearest[found.deck]
                    if (kept != null && (kept.first < found.distance || (kept.first == found.distance && kept.second <= found.piece))) continue
                    nearest[found.deck] = found.distance to found.piece
                }
            }
            for (deck in nearest.keys.sorted()) {
                val found = nearest[deck] ?: continue
                bestRise = SwiftMath.max(bestRise, pieceRise(bridges, found.second, at, ground()))
                bestOnBridge = true
            }

            for (number in bridges.endCells[k].orEmpty()) {
                val end = bridges.ends[number]
                if (end.ways.isNotEmpty()) {
                    val out = bridges.rampWay(end, at, along) ?: continue
                    val fall = SwiftMath.max(out, 0.0).toFloat() - end.plateau
                    val rise = end.rise - end.grade * SwiftMath.max(fall, 0f)
                    if (!(fall <= LONGEST_RAMP && rise > 0f)) continue
                    bestRise = SwiftMath.max(bestRise, rise)
                    continue
                }
                val vx = at.x - end.point.x
                val vz = at.z - end.point.z
                val out = vx * end.outward.x + vz * end.outward.z
                if (!(out >= -1.0)) continue
                val lateral = abs(vx * end.outward.z - vz * end.outward.x)
                if (!(lateral <= end.half.toDouble() + 0.15 * SwiftMath.max(out, 0.0))) continue
                if (along != null && abs(along.x * end.outward.x + along.z * end.outward.z) < 0.9) continue
                val fall = SwiftMath.max(out, 0.0).toFloat() - end.plateau
                val rise = end.rise - end.grade * SwiftMath.max(fall, 0f)
                if (!(fall <= LONGEST_RAMP && rise > 0f && bridges.isOn(at, end.roads))) continue
                bestRise = SwiftMath.max(bestRise, rise)
            }

            if (!onDeck) {
                for (number in bridges.joinCells[k].orEmpty()) {
                    val join = bridges.joins[number]
                    if (join.ways.isNotEmpty()) {
                        val out = bridges.wayAlong(join.roads, join.ways, at, along) ?: continue
                        val dist = out.toFloat()
                        if (!(dist <= join.reach)) continue
                        val rise = join.height - join.grade * SwiftMath.max(0f, dist - join.plateau)
                        if (!(rise > 0f)) continue
                        bestRise = SwiftMath.max(bestRise, rise)
                        bestOnBridge = bestOnBridge || (join.isBridge && dist <= join.plateau)
                        continue
                    }
                    val vx = at.x - join.point.x
                    val vz = at.z - join.point.z
                    val out = abs(vx * join.along.x + vz * join.along.z).toFloat()
                    if (!(out <= join.reach && abs(vx * join.along.z - vz * join.along.x).toFloat() <= join.half + 0.5f + 0.1f * SwiftMath.max(0f, out - join.plateau))) continue
                    if (along != null && abs(along.x * join.along.x + along.z * join.along.z) < 0.9) continue
                    val rise = join.height - join.grade * SwiftMath.max(0f, out - join.plateau) - ground()
                    if (!(rise > 0f && bridges.isOn(at, join.roads))) continue
                    bestRise = SwiftMath.max(bestRise, rise)
                    bestOnBridge = bestOnBridge || (join.isBridge && out <= join.plateau)
                }
            }

            if (hasRoadGrade) {
                val graded = roadGradeProfile(at, along, onDeck)
                if (graded != null) {
                    val rise = graded.height - ground()
                    if (onDeck) {
                        bestRise = SwiftMath.max(bestRise, rise)
                        bestOnBridge = true
                    } else if (graded.inCut && bestRise <= 0f) {
                        bestRise = rise
                    } else if (rise > bestRise) {
                        bestRise = rise
                        bestOnBridge = bestOnBridge || rise >= ElevatedLook.ROAD_BRIDGE.girderDepth + 0.5f
                    }
                }
            }
            return RoadRiseResult(bestRise, bestOnBridge)
        }

        fun roadBeside(probe: Point, of: Point, at: Float, within: Float): Boolean {
            val k = key(probe.x, probe.z)
            val bridges = if (roadBridges.segments[k] == null && roadBridges.groundCells[k] == null) NO_BRIDGES else roadBridges
            fun covers(a: Point, b: Point, halfW: Float): Boolean =
                SwiftMath.nearest(probe, a, b).distance <= halfW.toDouble() &&
                    SwiftMath.nearest(of, a, b).distance > SAME_LINE
            for ((number, index) in bridges.segments[k].orEmpty()) {
                val piece = bridges.pieces[number]
                val a = piece.points[index - 1]
                val b = piece.points[index]
                if (!covers(a, b, half(piece.kind))) continue
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                val share = if (length > 0.0) ((probe.x - a.x) * dx + (probe.z - a.z) * dz) / (length * length) else 0.5
                if ((share < 0.0 && index == 1 && piece.opensFirst) ||
                    (share > 1.0 && index == piece.points.size - 1 && piece.opensLast)
                ) {
                    continue
                }
                val g = roadGround(probe, if (length > 0.01) Dir(dx / length, dz / length) else null, onDeck = true)
                val top = g + piece.kind.lift() + pieceRise(bridges, number, probe, g)
                if (abs(top - at) < within) return true
            }
            for ((number, index) in bridges.groundCells[k].orEmpty()) {
                val road = bridges.grounds[number]
                val a = road.points[index - 1]
                val b = road.points[index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (!(length > 0.01 && covers(a, b, half(road.kind, ramp = road.isRamp)))) continue
                val dir = Dir(dx / length, dz / length)
                val top = roadGround(probe, dir, onDeck = false) + road.kind.lift() + roadRise(probe, dir, onDeck = false).rise
                if (abs(top - at) < within) return true
            }
            return false
        }

        /** Exact port of `Map3DScene.Builder.standsOnArchBridge(x:z:)` (decision 944). */
        fun standsOnArchBridge(x: Float, z: Float): Boolean = archBridges().any { it.covers(x, z) }

        /**
         * Exact port of `Map3DScene.Builder.uncovered(_:rise:along:half:)`: how far left and right of [along] a
         * deck [half] metres wide each side is drawn, less what lies under another deck's edge.
         */
        fun uncovered(p: Point, rise: Float, along: Dir, half: Double): Pair<Double, Double> {
            fun covered(offset: Double): Boolean =
                underHigherDeck(Point(p.x + along.z * offset, p.z - along.x * offset), along, rise)
            val left = covered(half)
            val right = covered(-half)
            if (!left && !right) return half to half
            if (left && right) return if (covered(0.0)) 0.0 to 0.0 else half to half
            val sign = if (left) 1.0 else -1.0
            var inside = -half
            var outside = half
            if (covered(-sign * half * 0.999)) return 0.0 to 0.0
            repeat(7) {
                val middle = (inside + outside) / 2.0
                if (covered(sign * middle)) outside = middle else inside = middle
            }
            return if (left) inside to half else half to inside
        }

        /**
         * Decision 2336: the expansion joints of [roads]' decks, as `Map3DScene.Builder.addRoadBridges(_:look:)`
         * asks for them: every [Map3DRealGroundEngine.RAISED_STEP] metres of the road is looked at, and each
         * stretch of deck clear of the ground has its joints counted from the road's first point.
         */
        fun expansionJoints(roads: List<Road>, look: ElevatedLook = ElevatedLook.ROAD_BRIDGE): List<ExpansionJoint> {
            class Sample(val at: Point, val rise: Float, val clear: Boolean, val travelled: Double)
            val found = mutableListOf<ExpansionJoint>()
            for ((number, road) in roads.withIndex()) {
                val line = road.points
                if (line.size < 2 || road.bridgeLevel <= 0) continue
                val low = Point(line.minOf { it.x }, line.minOf { it.z })
                val high = Point(line.maxOf { it.x }, line.maxOf { it.z })
                if (!nearRaisedRoad(low, high)) continue
                val samples = mutableListOf<Sample>()
                var travelled = 0.0
                for (index in 1 until line.size) {
                    val a = line[index - 1]
                    val b = line[index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val length = sqrt(dx * dx + dz * dz)
                    if (length > 0.01) {
                        val along = Dir(dx / length, dz / length)
                        val steps = maxOf(1, SwiftMath.ceilInt(length / Map3DRealGroundEngine.RAISED_STEP))
                        for (step in (if (samples.isEmpty()) 0 else 1)..steps) {
                            val t = step.toDouble() / steps.toDouble()
                            val p = Point(a.x + dx * t, a.z + dz * t)
                            val raised = roadRise(p, along, onDeck = true, requestedLevel = road.bridgeLevel)
                            samples.add(Sample(p, raised.rise, raised.onBridge && raised.rise >= look.girderDepth + 0.5f, travelled + length * t))
                        }
                    }
                    travelled += length
                }
                val spacing = look.pierSpacing.toDouble()
                var first = 0
                while (first < samples.size) {
                    if (!samples[first].clear) {
                        first += 1
                        continue
                    }
                    var last = first
                    while (last + 1 < samples.size && samples[last + 1].clear) last += 1
                    val stations = jointStations(samples[first].travelled, samples[last].travelled, spacing, jointSpans(road.kind, road.isRamp))
                    for (index in first until last) {
                        val c = samples[index]
                        val d = samples[index + 1]
                        // Each step is laid by the tile its middle is in.
                        if (!SwiftMath.inside(Point((c.at.x + d.at.x) / 2.0, (c.at.z + d.at.z) / 2.0), road.bounds)) continue
                        for (station in stations) {
                            if (!(station >= c.travelled && station < d.travelled)) continue
                            val length = d.travelled - c.travelled
                            val share = (station - c.travelled) / length
                            val at = Point(c.at.x + (d.at.x - c.at.x) * share, c.at.z + (d.at.z - c.at.z) * share)
                            val along = Dir((d.at.x - c.at.x) / length, (d.at.z - c.at.z) / length)
                            val corners = jointCorners(at, along, c.rise + (d.rise - c.rise) * share.toFloat(), road) ?: continue
                            found.add(ExpansionJoint(number, station, at, corners))
                        }
                    }
                    first = last + 1
                }
            }
            return found
        }

        /** Exact port of `Map3DScene.Builder.addExpansionJoint(at:along:rise:road:)`'s corners; none under another deck's edge, nor on a cable-borne or landmark deck. */
        private fun jointCorners(p: Point, along: Dir, rise: Float, road: Road): List<Vec3>? {
            val half = road.kind.width(ramp = road.isRamp).toDouble() / 2.0
            if (hangsFromCables(p.x.toFloat(), p.z.toFloat()) || standsOnArchBridge(p.x.toFloat(), p.z.toFloat())) return null
            val (left, right) = uncovered(p, rise, along, half)
            if (!(left >= half && right >= half)) return null
            val bed = roadBed.level(p, along, onDeck = true)
            val reach = JOINT_WIDTH.toDouble() / 2.0
            return listOf(-reach to half, -reach to -half, reach to -half, reach to half).map { (forward, side) ->
                val x = (p.x + along.x * forward + along.z * side).toFloat()
                val z = (p.z + along.z * forward - along.x * side).toFloat()
                Vec3(x, (bed ?: drawnGround(x, z)) + JOINT_LIFT + rise, z)
            }
        }

        fun nearRaisedRoad(from: Point, to: Point): Boolean {
            if (roadBridges.isEmpty && !hasRoadGrade) return false
            val low = key(SwiftMath.min(from.x, to.x), SwiftMath.min(from.z, to.z))
            val high = key(SwiftMath.max(from.x, to.x), SwiftMath.max(from.z, to.z))
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    val k = ChunkKey(column, row)
                    if (roadBridges.segments[k] != null || roadBridges.endCells[k] != null || roadBridges.joinCells[k] != null) return true
                    if (roadGradeCells.contains(k)) return true
                }
            }
            return false
        }

        // MARK: - Map3DRoadJunctions helpers called by bridgeDecks

        private fun spreadRamps(result: RoadBridges) {
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            val grounds = result.grounds
            if (grounds.isEmpty() || (result.pieces.isEmpty() && result.joins.isEmpty())) return

            data class SurfaceSeg(val a: Point, val b: Point, val half: Double)
            data class JuncHit(val road: Int, val at: Double, val point: Point)

            fun surfaceOfPiece(number: Int): List<SurfaceSeg> {
                val piece = result.pieces[number]
                val h = piece.kind.width(ramp = false).toDouble() / 2.0
                return (0 until piece.points.size - 1).map { i -> SurfaceSeg(piece.points[i], piece.points[i + 1], h) }
            }

            fun openEndOfPiece(number: Int, p: Point): Boolean {
                val piece = result.pieces[number]
                return (piece.opensFirst && dist(p, piece.points[0]) <= JOIN) ||
                    (piece.opensLast && dist(p, piece.points[piece.points.size - 1]) <= JOIN)
            }

            fun junctionsOfPiece(number: Int): List<JuncHit> {
                val found = LinkedHashMap<String, JuncHit>()
                for (line in surfaceOfPiece(number)) {
                    val low = key(SwiftMath.min(line.a.x, line.b.x) - JOIN, SwiftMath.min(line.a.z, line.b.z) - JOIN)
                    val high = key(SwiftMath.max(line.a.x, line.b.x) + JOIN, SwiftMath.max(line.a.z, line.b.z) + JOIN)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            val k = ChunkKey(column, row)
                            for ((road, index) in result.groundPoints[k].orEmpty()) {
                                val p = grounds[road].points[index]
                                if (index != 0 && index != grounds[road].points.size - 1 && !openEndOfPiece(number, p)) continue
                                if (!(SwiftMath.nearest(p, line.a, line.b).distance <= JOIN)) continue
                                if (dist(p, line.a) > JOIN && dist(p, line.b) > JOIN) continue
                                found["$road $index"] = JuncHit(road, index.toDouble(), p)
                            }
                        }
                    }
                }
                return found.values.sortedWith { u, v ->
                    if (u.road != v.road) u.road.compareTo(v.road)
                    else if (u.at < v.at) -1 else if (u.at > v.at) 1 else 0
                }
            }

            val best = LinkedHashMap<String, Float>()
            for (pieceIdx in result.pieces.indices) {
                if (result.ends.size >= 200_000) break
                val lines = surfaceOfPiece(pieceIdx)
                val source = result.pieces[pieceIdx].deck
                for (junction in junctionsOfPiece(pieceIdx)) {
                    val height = pieceRise(result, pieceIdx, junction.point, roadGround(junction.point, null, onDeck = false))
                    if (!(height >= SPREAD_RISE)) continue
                    val kind = grounds[junction.road].kind
                    for (forward in listOf(true, false)) {
                        val way = result.points(junction.road, junction.at, forward)
                        if (way.size <= 1) continue
                        val away = way.drop(1).firstOrNull { dist(it, junction.point) >= 5.0 } ?: way[way.size - 1]
                        val length = dist(away, junction.point)
                        if (!(length > 0.5)) continue
                        val outward = Point((away.x - junction.point.x) / length, (away.z - junction.point.z) / length)
                        val bKey = "${junction.road} ${SwiftMath.roundHalfAwayLong(junction.point.x * 2.0)} ${SwiftMath.roundHalfAwayLong(junction.point.z * 2.0)} $forward"
                        if (!((best[bKey] ?: -1f) < height - 0.05f)) continue
                        best[bKey] = height
                        var taper = 0.0
                        var travelled = 0.0
                        walk@ for (i in 0 until way.size - 1) {
                            val a = way[i]
                            val b = way[i + 1]
                            val step = dist(a, b)
                            var done = 0.0
                            while (done < step && travelled + done <= LONGEST_TAPER) {
                                val p = Point(a.x + (b.x - a.x) * done / step, a.z + (b.z - a.z) * done / step)
                                if (!lines.any { SwiftMath.nearest(p, it.a, it.b).distance <= it.half }) break@walk
                                taper = travelled + done
                                done += 2.0
                            }
                            travelled += step
                        }
                        var g = grade(kind)
                        var fits = false
                        for (attempt in 0 until 4) {
                            var needed: Float? = null
                            var tr = 0.0
                            scan@ for (i in 0 until way.size - 1) {
                                val a = way[i]
                                val b = way[i + 1]
                                val step = dist(a, b)
                                var done = 0.0
                                while (done < step) {
                                    val d = tr + done
                                    val r = height - g * SwiftMath.max((d - taper).toFloat(), 0f)
                                    if (r < SPREAD_RISE || d > LONGEST_RAMP.toDouble() + taper) break@scan
                                    val q = Point(a.x + (b.x - a.x) * done / step, a.z + (b.z - a.z) * done / step)
                                    for ((number, index) in result.segments[key(q.x, q.z)].orEmpty()) {
                                        if (!(result.pieces[number].deck != source || d > taper + 10.0)) continue
                                        val piece = result.pieces[number]
                                        if (!(SwiftMath.nearest(q, piece.points[index - 1], piece.points[index]).distance <= piece.kind.width(ramp = false).toDouble() / 2.0)) {
                                            continue
                                        }
                                        val over = pieceRise(result, number, q, roadGround(q, null, onDeck = false))
                                        if (!(over - r > 0.5f && over - r < UNDER_DECK)) continue
                                        needed = (height - SwiftMath.max(over - UNDER_DECK, 0f)) / SwiftMath.max((d - taper).toFloat(), 1f)
                                        break@scan
                                    }
                                    done += 4.0
                                }
                                tr += step
                            }
                            val steeper = needed
                            if (steeper == null) {
                                fits = true
                                break
                            }
                            if (!(steeper <= STEEPEST_SPREAD && steeper > g)) break
                            g = steeper
                        }
                        if (!fits) continue
                        val reach = SwiftMath.min(height / g, LONGEST_RAMP).toDouble() + taper + half(kind).toDouble() + 4.0
                        val (ways, merge) = result.rampWays(junction.point, outward, reach, listOf(junction.road))
                        val end = End(
                            point = junction.point,
                            outward = outward,
                            half = half(kind),
                            rise = height,
                            grade = merged(g, height, taper.toFloat(), merge),
                            plateau = taper.toFloat(),
                            roads = ways.map { RoadSegRef(it.road, it.index) },
                            ways = ways.map { WaySpan(it.from, it.to) },
                        )
                        val low = key(junction.point.x - reach, junction.point.z - reach)
                        val high = key(junction.point.x + reach, junction.point.z + reach)
                        for (row in low.row..high.row) {
                            for (column in low.column..high.column) {
                                result.endCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(result.ends.size)
                            }
                        }
                        result.ends.add(end)
                    }
                }
            }
        }

        private fun joinSideStreets(result: RoadBridges) {
            fun dist(a: Point, b: Point): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z))
            val grounds = result.grounds
            if (grounds.isEmpty() || (result.ends.isEmpty() && result.joins.isEmpty())) return
            val hasEmbedded = trackCover.pieces.any { it.isEmbedded }
            fun hasEmbeddedTrack(segments: List<RoadSegRef>): Boolean {
                if (!hasEmbedded) return false
                for (segment in segments) {
                    val road = grounds[segment.road]
                    val a = road.points[segment.index - 1]
                    val b = road.points[segment.index]
                    val reach = (road.kind.width(ramp = road.isRamp) / 2f + EMBEDDED_WIDTH / 2f).toDouble()
                    val low = Trenches.trackCoverKey((SwiftMath.min(a.x, b.x) - reach).toFloat(), (SwiftMath.min(a.z, b.z) - reach).toFloat())
                    val high = Trenches.trackCoverKey((SwiftMath.max(a.x, b.x) + reach).toFloat(), (SwiftMath.max(a.z, b.z) + reach).toFloat())
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for (track in trackCover.cells[ChunkKey(column, row)].orEmpty()) {
                                val piece = trackCover.pieces[track]
                                if (!piece.isEmbedded) continue
                                val c = Point(piece.a.x.toDouble(), piece.a.z.toDouble())
                                val d = Point(piece.b.x.toDouble(), piece.b.z.toDouble())
                                if (SwiftMath.nearest(c, a, b).distance <= reach ||
                                    SwiftMath.nearest(d, a, b).distance <= reach ||
                                    SwiftMath.crossing(a, b, c, d) != null
                                ) {
                                    return true
                                }
                            }
                        }
                    }
                }
                return false
            }

            val best = LinkedHashMap<String, Join>()
            fun record(road: Int, at: Double, point: Point, rampRise: Float, rampHalf: Float) {
                if (!(rampRise >= SIDE_STREET_RISE_MIN && rampRise <= SIDE_STREET_RISE_MAX)) return
                val bKey = "$road ${SwiftMath.roundHalfAwayLong(point.x * 2.0)} ${SwiftMath.roundHalfAwayLong(point.z * 2.0)}"
                val existing = best[bKey]
                if (existing != null && existing.height >= rampRise) return
                val line = grounds[road].points
                if (line.size < 2) return
                val h = half(grounds[road].kind, ramp = grounds[road].isRamp)
                val g = sideStreetGrade(grounds[road].kind)
                val plateau = rampHalf
                val reach = plateau + rampRise / g
                val limit = reach.toDouble()
                val segments = mutableListOf<RoadSegRef>()
                val ways = mutableListOf<WaySpan>()
                val visited = LinkedHashSet<Int>()
                visited.add(road)
                val low = SwiftMath.floorInt(at)
                val share = at - low.toDouble()

                lateinit var walkBackward: (Int, Int, Double, Boolean) -> Unit
                lateinit var walkForward: (Int, Int, Double, Boolean) -> Unit

                fun continueFrom(endPoint: Point, dir: Point, start: Double) {
                    if (!(start < limit)) return
                    val lowCell = key(endPoint.x - JOIN, endPoint.z - JOIN)
                    val highCell = key(endPoint.x + JOIN, endPoint.z + JOIN)
                    for (row in lowCell.row..highCell.row) {
                        for (column in lowCell.column..highCell.column) {
                            for ((other, otherIndex) in result.groundPoints[ChunkKey(column, row)].orEmpty()) {
                                if (visited.contains(other)) continue
                                val otherLine = grounds[other].points
                                if (!(dist(otherLine[otherIndex], endPoint) <= JOIN)) continue
                                var aligned = false
                                for (neighbor in listOf(otherIndex - 1, otherIndex + 1)) {
                                    if (neighbor !in otherLine.indices) continue
                                    val dx = otherLine[neighbor].x - otherLine[otherIndex].x
                                    val dz = otherLine[neighbor].z - otherLine[otherIndex].z
                                    val len = sqrt(dx * dx + dz * dz)
                                    if (len > 0.01 && abs((dx * dir.x + dz * dir.z) / len) >= 0.9) {
                                        aligned = true
                                        break
                                    }
                                }
                                if (!aligned) continue
                                visited.add(other)
                                walkBackward(other, otherIndex, start, false)
                                walkForward(other, otherIndex + 1, start, false)
                            }
                        }
                    }
                }

                walkBackward = { current, index, start, allowContinue ->
                    val pts = grounds[current].points
                    var travelled = start
                    var i = index
                    var lastDir: Point? = null
                    while (i >= 1 && travelled < limit) {
                        val length = dist(pts[i - 1], pts[i])
                        if (length > 0.01) lastDir = Point((pts[i - 1].x - pts[i].x) / length, (pts[i - 1].z - pts[i].z) / length)
                        segments.add(RoadSegRef(current, i))
                        ways.add(WaySpan(-(travelled + length), -travelled))
                        travelled += length
                        i -= 1
                    }
                    if (allowContinue && i == 0 && travelled < limit && lastDir != null) {
                        continueFrom(pts[0], lastDir, travelled)
                    }
                }

                walkForward = { current, index, start, allowContinue ->
                    val pts = grounds[current].points
                    var travelled = start
                    var i = index
                    var lastDir: Point? = null
                    while (i < pts.size && travelled < limit) {
                        val length = dist(pts[i - 1], pts[i])
                        if (length > 0.01) lastDir = Point((pts[i].x - pts[i - 1].x) / length, (pts[i].z - pts[i - 1].z) / length)
                        segments.add(RoadSegRef(current, i))
                        ways.add(WaySpan(travelled, travelled + length))
                        travelled += length
                        i += 1
                    }
                    if (allowContinue && i == pts.size && travelled < limit && lastDir != null) {
                        continueFrom(pts[pts.size - 1], lastDir, travelled)
                    }
                }

                if (share > 1e-6 && low + 1 < line.size) {
                    val length = dist(line[low], line[low + 1])
                    segments.add(RoadSegRef(road, low + 1))
                    ways.add(WaySpan(-share * length, (1.0 - share) * length))
                    walkBackward(road, low, share * length, true)
                    walkForward(road, low + 2, (1.0 - share) * length, true)
                } else {
                    val vertex = minOf(maxOf(SwiftMath.roundHalfAwayLong(at).toInt(), 0), line.size - 1)
                    walkBackward(road, vertex, 0.0, true)
                    walkForward(road, vertex + 1, 0.0, true)
                }
                if (segments.isEmpty() || hasEmbeddedTrack(segments)) return
                best[bKey] = Join(
                    point = point,
                    along = Point(1.0, 0.0),
                    half = h,
                    height = rampRise,
                    plateau = plateau,
                    grade = g,
                    reach = reach,
                    roads = segments,
                    ways = ways,
                    isBridge = false,
                )
            }

            fun scan(a: Point, b: Point, rampHalf: Float, skip: Set<Int>, riseAt: (Point) -> Float?) {
                val low = key(SwiftMath.min(a.x, b.x) - JOIN, SwiftMath.min(a.z, b.z) - JOIN)
                val high = key(SwiftMath.max(a.x, b.x) + JOIN, SwiftMath.max(a.z, b.z) + JOIN)
                val seenPoints = LinkedHashSet<String>()
                val seenCrossings = LinkedHashSet<String>()
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        val k = ChunkKey(column, row)
                        for ((road, index) in result.groundPoints[k].orEmpty()) {
                            if (skip.contains(road)) continue
                            if (!seenPoints.add("$road $index")) continue
                            val p = grounds[road].points[index]
                            if (!(SwiftMath.nearest(p, a, b).distance <= JOIN)) continue
                            val r = riseAt(p) ?: continue
                            record(road, index.toDouble(), p, r, rampHalf)
                        }
                        for ((road, index) in result.groundCells[k].orEmpty()) {
                            if (skip.contains(road)) continue
                            if (!seenCrossings.add("$road $index")) continue
                            val points = grounds[road].points
                            val share = SwiftMath.crossing(points[index - 1], points[index], a, b) ?: continue
                            val p = Point(
                                points[index - 1].x + (points[index].x - points[index - 1].x) * share,
                                points[index - 1].z + (points[index].z - points[index - 1].z) * share,
                            )
                            val r = riseAt(p) ?: continue
                            record(road, (index - 1).toDouble() + share, p, r, rampHalf)
                        }
                    }
                }
            }

            for (end in result.ends) {
                val skip = LinkedHashSet<Int>()
                for (s in end.roads) skip.add(s.road)
                val hasWays = end.ways.size == end.roads.size
                for ((slot, segment) in end.roads.withIndex()) {
                    val rampRoad = grounds[segment.road]
                    val a = rampRoad.points[segment.index - 1]
                    val b = rampRoad.points[segment.index]
                    val dx = b.x - a.x
                    val dz = b.z - a.z
                    val squared = dx * dx + dz * dz
                    if (!(squared > 1e-9)) continue
                    val rampHalf = half(rampRoad.kind, ramp = rampRoad.isRamp)
                    val way = if (hasWays) end.ways[slot] else null
                    scan(a, b, rampHalf, skip) { p ->
                        val out = if (way != null) {
                            val t = SwiftMath.min(SwiftMath.max(((p.x - a.x) * dx + (p.z - a.z) * dz) / squared, 0.0), 1.0)
                            way.from + (way.to - way.from) * t
                        } else {
                            (p.x - end.point.x) * end.outward.x + (p.z - end.point.z) * end.outward.z
                        }
                        if (!(out >= -1.0)) return@scan null
                        val fall = SwiftMath.max(out, 0.0).toFloat() - end.plateau
                        if (!(fall <= LONGEST_RAMP)) return@scan null
                        end.rise - end.grade * SwiftMath.max(fall, 0f)
                    }
                }
            }

            val existingJoins = result.joins.toList()
            for (join in existingJoins) {
                val skip = LinkedHashSet<Int>()
                for (s in join.roads) skip.add(s.road)
                for (segment in join.roads) {
                    val rampRoad = grounds[segment.road]
                    val a = rampRoad.points[segment.index - 1]
                    val b = rampRoad.points[segment.index]
                    val rampHalf = half(rampRoad.kind, ramp = rampRoad.isRamp)
                    scan(a, b, rampHalf, skip) { p ->
                        val out = abs((p.x - join.point.x) * join.along.x + (p.z - join.point.z) * join.along.z).toFloat()
                        if (!(out <= join.reach)) return@scan null
                        join.height - join.grade * SwiftMath.max(0f, out - join.plateau) - roadGround(p, null, onDeck = false)
                    }
                }
            }

            var joins = best.values.sortedWith { u, v ->
                when {
                    u.point.x != v.point.x -> if (u.point.x < v.point.x) -1 else 1
                    u.point.z != v.point.z -> if (u.point.z < v.point.z) -1 else 1
                    u.height != v.height -> if (u.height < v.height) -1 else 1
                    else -> 0
                }
            }
            val lifted = LinkedHashMap<String, MutableList<Pair<Int, WaySpan>>>()
            for ((number, join) in joins.withIndex()) {
                val n = minOf(join.roads.size, join.ways.size)
                for (k in 0 until n) {
                    val segment = join.roads[k]
                    lifted.getOrPut("${segment.road} ${segment.index}") { mutableListOf() }.add(number to join.ways[k])
                }
            }
            val ramps = LinkedHashSet<Int>()
            for (end in result.ends) for (s in end.roads) ramps.add(s.road)
            for (j in existingJoins) for (s in j.roads) ramps.add(s.road)

            fun joinRise(join: Join, out: Double): Float =
                SwiftMath.max(0f, join.height - join.grade * SwiftMath.max(0f, abs(out).toFloat() - join.plateau))

            val kept = mutableListOf<Join>()
            for ((number, join) in joins.withIndex()) {
                val own = LinkedHashSet<Int>()
                for (s in join.roads) own.add(s.road)
                var steps = false
                val n = minOf(join.roads.size, join.ways.size)
                for (k in 0 until n) {
                    val segment = join.roads[k]
                    val way = join.ways[k]
                    val line = grounds[segment.road].points
                    val a = line[segment.index - 1]
                    val b = line[segment.index]
                    val segLen = dist(a, b)
                    if (!(segLen > 0.01)) continue
                    val low = key(SwiftMath.min(a.x, b.x) - JOIN, SwiftMath.min(a.z, b.z) - JOIN)
                    val high = key(SwiftMath.max(a.x, b.x) + JOIN, SwiftMath.max(a.z, b.z) + JOIN)
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            for ((other, index) in result.groundCells[ChunkKey(column, row)].orEmpty()) {
                                if (own.contains(other) || ramps.contains(other)) continue
                                val points = grounds[other].points
                                val c = points[index - 1]
                                val d = points[index]
                                val meets = mutableListOf<Pair<Double, Double>>()
                                val share = SwiftMath.crossing(a, b, c, d)
                                val there = SwiftMath.crossing(c, d, a, b)
                                if (share != null && there != null) meets.add(share to there)
                                for ((endPt, tVal) in listOf(c to 0.0, d to 1.0)) {
                                    val on = SwiftMath.nearest(endPt, a, b)
                                    if (on.distance <= 1.0) meets.add((dist(on.point, a) / segLen) to tVal)
                                }
                                for ((sVal, tVal) in meets) {
                                    val out = way.from + (way.to - way.from) * sVal
                                    if (!(abs(out).toFloat() > join.plateau + 1f)) continue
                                    var otherRise = 0f
                                    var anyOther = false
                                    for ((jIdx, jWay) in lifted["$other $index"].orEmpty()) {
                                        if (jIdx == number) continue
                                        val cand = joinRise(joins[jIdx], jWay.from + (jWay.to - jWay.from) * tVal)
                                        if (!anyOther || cand > otherRise) {
                                            otherRise = cand
                                            anyOther = true
                                        }
                                    }
                                    if (abs(joinRise(join, out) - otherRise) > SIDE_STREET_STEP) steps = true
                                }
                            }
                        }
                    }
                }
                if (!steps) kept.add(join)
            }
            joins = kept
            for (join in joins) {
                val reach = (join.reach + join.half).toDouble() + 4.0
                val low = key(join.point.x - reach, join.point.z - reach)
                val high = key(join.point.x + reach, join.point.z + reach)
                for (row in low.row..high.row) {
                    for (column in low.column..high.column) {
                        result.joinCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(result.joins.size)
                    }
                }
                result.joins.add(join)
            }
        }
    }

    // endregion
}
