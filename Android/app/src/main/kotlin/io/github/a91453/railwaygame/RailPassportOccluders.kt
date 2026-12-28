package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Ground
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import kotlin.math.abs
import kotlin.math.ceil
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2323: what may stand between the camera and a landmark, as the boxes
 * [PhotoPostcardSightlineEngine] asks for: the real buildings' own outlines, the drawn city's boxes,
 * and the ground where it rises into the view. The same as iOS's decision 2322
 * (`Sources/GamePresentation/RailPassportOccluders.swift`), sum by sum; what iOS reads out of its
 * scene is given here by whoever draws one. Change iOS first: the tests hold it to its answers.
 */
internal object RailPassportOccluders {
    /** Nothing this near the eye hides a landmark, metres: a train at a platform is under its station's own roof. */
    private const val CLEAR_OF_EYE = 15f

    /** How far to either side of the line of sight buildings are read, metres, and the line's pieces (iOS's `Map3DCableRoofs`). */
    private const val BESIDE_LINE = 12f
    private const val PIECE = 500f

    /** The longest step along a ray near the eye, metres, the share of the distance it grows by, and how often it is halved (`Map3DPick`). */
    private const val NEAR_STEP = 3f
    private const val STEP_SHARE = 0.004f
    private const val HALVINGS = 12

    data class Corner(val x: Float, val z: Float)

    /** A real building: its outline in the scene's metres, and how high its roof is. */
    data class Roof(val ring: List<Corner>, val top: Float)

    /** An outline's sides along the map's axes. */
    private class Sides(ring: List<Corner>) {
        val minX = ring.fold(Float.POSITIVE_INFINITY) { low, corner -> least(low, corner.x) }
        val maxX = ring.fold(Float.NEGATIVE_INFINITY) { high, corner -> most(high, corner.x) }
        val minZ = ring.fold(Float.POSITIVE_INFINITY) { low, corner -> least(low, corner.z) }
        val maxZ = ring.fold(Float.NEGATIVE_INFINITY) { high, corner -> most(high, corner.z) }
    }

    /**
     * What of [roofs], the drawn [city]'s boxes and the [ground] may hide [landmark] from [eye]. The
     * landmark's own outline is among the real buildings and hides nothing.
     */
    fun between(eye: Point, landmark: Sight.Landmark, roofs: List<Roof>, city: List<Sight.Occluder>, ground: Ground): List<Sight.Occluder> {
        val aim = landmark.middle
        val boxes = ArrayList<Sight.Occluder>()
        val line = pieces(eye, aim)
        for ((index, roof) in roofs.withIndex()) {
            val sides = Sides(roof.ring)
            if (line.none { (low, high) -> sides.minX <= high.x && sides.maxX >= low.x && sides.minZ <= high.z && sides.maxZ >= low.z }) continue
            // Asked of the whole building: the landmark's own outline is no slice of it in the way.
            if (!isRound(roof.ring, landmark.foot)) boxes += boxes(roof.ring, roof.top, "building-$index")
        }
        val low = Point(least(eye.x, aim.x), 0f, least(eye.z, aim.z))
        val high = Point(most(eye.x, aim.x), 0f, most(eye.z, aim.z))
        city.filterTo(boxes) { it.maximum.x >= low.x && it.minimum.x <= high.x && it.maximum.z >= low.z && it.minimum.z <= high.z }
        val standing = boxes.filterNot { isPassedOver(it, eye, landmark) }
        return hill(eye, landmark, ground)?.let { standing + it } ?: standing
    }

    /** The low and high corners round each piece of the line of sight. */
    private fun pieces(eye: Point, aim: Point): List<Pair<Point, Point>> {
        val line = aim - eye
        val count = maxOf(1, ceil(line.length / PIECE).toInt())
        return List(count) {
            val p = eye + line * (it.toFloat() / count.toFloat())
            val q = eye + line * ((it + 1).toFloat() / count.toFloat())
            Point(least(p.x, q.x) - BESIDE_LINE, 0f, least(p.z, q.z) - BESIDE_LINE) to
                Point(most(p.x, q.x) + BESIDE_LINE, 0f, most(p.z, q.z) + BESIDE_LINE)
        }
    }

    /** Whether [box] is left out: at the camera, or the landmark's own ground, which the map draws with the landmark. */
    fun isPassedOver(box: Sight.Occluder, eye: Point, landmark: Sight.Landmark): Boolean {
        fun distance(point: Point): Float {
            val x = most(most(box.minimum.x - point.x, 0f), point.x - box.maximum.x)
            val z = most(most(box.minimum.z - point.z, 0f), point.z - box.maximum.z)
            return StrictMath.hypot(x.toDouble(), z.toDouble()).toFloat()
        }
        return distance(eye) < CLEAR_OF_EYE || distance(landmark.foot) <= 0f
    }

    /** Whether the outline goes round [point], by its sides along the map's axes. */
    fun isRound(ring: List<Corner>, point: Point): Boolean {
        val sides = Sides(ring)
        return point.x >= sides.minX && point.x <= sides.maxX && point.z >= sides.minZ && point.z <= sides.maxZ
    }

    /** The first ground the line of sight meets before the landmark, as a box round where it does. */
    fun hill(eye: Point, landmark: Sight.Landmark, ground: Ground): Sight.Occluder? {
        val line = landmark.middle - eye
        val reach = line.length - landmark.width / 2f
        if (!(reach > CLEAR_OF_EYE && eye.y > ground.height(eye.x, eye.z))) return null
        val way = line.normalized ?: Point(0f, -1f, 0f)
        val at = eye + way * (under(eye, way, ground, reach) ?: return null)
        // As wide as one square of the ground's heights.
        val half = 32f
        return Sight.Occluder.of("ground", Point(at.x - half, at.y - 1_000f, at.z - half), Point(at.x + half, at.y + 1f, at.z + half))
    }

    /** How far from [eye] along [way] it first goes under [ground], metres, within [reach]; `null` if it does not. */
    private fun under(eye: Point, way: Point, ground: Ground, reach: Float): Float? {
        fun above(t: Float): Float {
            val p = eye + way * t
            return p.y - ground.height(p.x, p.z)
        }
        var low = 0f
        if (above(low) <= 0f) return 0f
        while (low < reach) {
            val high = least(low + most(NEAR_STEP, low * STEP_SHARE), reach)
            if (above(high) <= 0f) {
                var a = low
                var b = high
                repeat(HALVINGS) {
                    val middle = (a + b) / 2f
                    if (above(middle) <= 0f) b = middle else a = middle
                }
                return b
            }
            low = high
        }
        return null
    }

    /**
     * A building's outline as boxes along the map's axes: one where it stands along them, and else
     * slices of it, so that a street beside a building turned across the map stays open.
     */
    fun boxes(ring: List<Corner>, top: Float, id: String): List<Sight.Occluder> {
        if (ring.size < 3) return emptyList()
        val sides = Sides(ring)
        val wide = sides.maxX - sides.minX
        val deep = sides.maxZ - sides.minZ
        if (!(wide > 0f && deep > 0f)) return emptyList()
        fun box(minX: Float, maxX: Float, minZ: Float, maxZ: Float) =
            Sight.Occluder.of(id, Point(minX, top - 1_000f, minZ), Point(maxX, top, maxZ))
        var area = 0f
        for ((i, a) in ring.withIndex()) {
            val b = ring[(i + 1) % ring.size]
            area += (a.x - sides.minX) * (b.z - sides.minZ) - (b.x - sides.minX) * (a.z - sides.minZ)
        }
        val slices = minOf(12, ceil(deep / 6f).toInt())
        if (!(abs(area) / 2f < 0.85f * wide * deep && slices > 1)) return listOf(box(sides.minX, sides.maxX, sides.minZ, sides.maxZ))
        return (0 until slices).mapNotNull { slice ->
            val from = sides.minZ + deep * slice.toFloat() / slices.toFloat()
            val to = sides.minZ + deep * (slice + 1).toFloat() / slices.toFloat()
            var low = Float.POSITIVE_INFINITY
            var high = Float.NEGATIVE_INFINITY
            fun reach(x: Float) {
                low = least(low, x)
                high = most(high, x)
            }
            for ((i, a) in ring.withIndex()) {
                val b = ring[(i + 1) % ring.size]
                if (!(most(a.z, b.z) >= from && least(a.z, b.z) <= to)) continue
                // Where the wall is inside the slice.
                for (z in floatArrayOf(least(most(a.z, from), to), least(most(b.z, from), to))) {
                    if (a.z == b.z) {
                        reach(a.x)
                        reach(b.x)
                    } else {
                        reach(a.x + (b.x - a.x) * (z - a.z) / (b.z - a.z))
                    }
                }
            }
            if (low < high) box(low, high, from, to) else null
        }
    }
}
