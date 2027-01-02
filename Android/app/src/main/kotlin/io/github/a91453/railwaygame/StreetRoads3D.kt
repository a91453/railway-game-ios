package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Lane
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Path
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.SignalRoad
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.hasScooterBox
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decision 2335: the roads GameCoreC drew, read back from its mesh as
 * [RailTracks3D] reads the rails, for [Map3DStreetLifeEngine]'s vehicles. Only
 * where a road can be seen and driven: not where the ground rises over it, nor
 * where a building stands on it. Most maps have none, and so no street traffic.
 *
 * A road's top is one square of the mesh (`Scene3DMesh.addBeam`): left then right
 * at its start, right then left at its end.
 */
internal class StreetRoads3D private constructor(private val roads: List<Road>) {
    /** A solid thing's box in the scene, metres: a landmark whose mesh is not read. */
    data class Box(val minX: Float, val minY: Float, val minZ: Float, val maxX: Float, val maxY: Float, val maxZ: Float)

    /** A mesh as it is drawn, [indexCount] indices from its first; [vertices] of 36 bytes. */
    class Solid(val vertices: ByteBuffer, val vertexCount: Int, val indices: ByteBuffer, val indexCount: Int) {
        constructor(mesh: PackedMesh3D) : this(mesh.vertices, mesh.vertexCount, mesh.indices, mesh.indexCount)
    }

    /**
     * A straight road from a to b; [blocked] holds the stretches along it no one can drive.
     * [laid] is its surface where it follows the ground (decision 2403); without it, it rises evenly.
     */
    private class Road(
        val ax: Float, val ay: Float, val az: Float, val bx: Float, val by: Float, val bz: Float, val half: Float,
        private val laid: RoadLand3D.Avenue? = null,
    ) {
        val length = hypot(bx - ax, bz - az)
        val dirX = (bx - ax) / length
        val dirZ = (bz - az) / length
        val rise = (by - ay) / length
        val blocked = ArrayList<FloatArray>()

        /** The stretches with something over them, higher than a bridge has to be. */
        val covered = ArrayList<FloatArray>()

        /** The band its cars and scooters fill on either side, metres from its middle. */
        val inner = half * 0.5f - CAR_HALF
        val outer = half * 0.5f + SCOOTER_OUT

        fun along(x: Float, z: Float): Float = (x - ax) * dirX + (z - az) * dirZ
        fun across(x: Float, z: Float): Float = (z - az) * dirX - (x - ax) * dirZ
        fun x(along: Float, across: Float = 0f): Float = ax + dirX * along - dirZ * across
        fun z(along: Float, across: Float = 0f): Float = az + dirZ * along + dirX * across
        fun y(along: Float): Float = laid?.heightAt(along) ?: (ay + rise * along)

        /** Its middle from [from] to [to] metres along it, a point wherever its surface bends. */
        fun path(from: Float, to: Float): Path {
            val bends = laid?.along?.filter { it > from + 0.1f && it < to - 0.1f } ?: emptyList()
            return Path((listOf(from) + bends + to).flatMap { listOf(x(it), y(it) + LIFT, z(it)) }.toFloatArray())
        }

        /** The stretches left between [blocked] and [more], each at least [LEAST_STRETCH]. */
        fun open(more: List<FloatArray>): List<FloatArray> {
            val out = ArrayList<FloatArray>()
            var from = 0f
            for (stretch in (blocked + more).sortedBy { it[0] } + listOf(floatArrayOf(length, length))) {
                val to = min(stretch[0], length)
                if (to - from >= LEAST_STRETCH && !isIndoors(from, to)) out += floatArrayOf(from, to)
                from = max(from, stretch[1])
            }
            return out
        }

        /** Between a building's walls there is a roof all the way; under a bridge it is soon behind. */
        private fun isIndoors(from: Float, to: Float): Boolean {
            var under = 0f
            var at = from
            for (roof in covered.sortedBy { it[0] }) {
                val end = min(roof[1], to)
                if (end > at) under += end - max(roof[0], at).coerceAtMost(end)
                at = max(at, end)
            }
            return under > (to - from) * INDOORS
        }
    }

    val isEmpty: Boolean get() = roads.isEmpty()

    /** The lanes to drive, none under [boxes]: a town's main roads, as busy as a town centre's, with [area]'s vehicles. */
    fun lanes(boxes: List<Box>, area: TrafficArea): List<Lane> {
        val open = roads.map { road -> road.open(boxes.mapNotNull { under(road, it) }) }
        return roads.indices.flatMap { index ->
            val road = roads[index]
            val stops = crossings(index, open, area.region)
            open[index].map { (from, to) ->
                Lane(
                    path = road.path(from, to),
                    half = road.half,
                    twoWay = true,
                    speed = Map3DStreetLifeEngine.mainRoadSpeed(LIMIT),
                    perHundred = PER_HUNDRED,
                    scooters = true,
                    seedX = road.x(from).roundToInt(),
                    seedZ = road.z(from).roundToInt(),
                    buses = true,
                    area = area,
                    stops = stops.filter { it.at >= from + LEAST_BEFORE_STOP && it.at <= to - LEAST_BEFORE_STOP }.map { it.copy(at = it.at - from) },
                )
            }
        }
    }

    private fun under(road: Road, box: Box): FloatArray? {
        val xs = floatArrayOf(box.minX, box.maxX)
        val zs = floatArrayOf(box.minZ, box.maxZ)
        val along = xs.flatMap { x -> zs.map { z -> road.along(x, z) } }
        val across = xs.flatMap { x -> zs.map { z -> road.across(x, z) } }
        val from = max(along.min(), 0f)
        val to = min(along.max(), road.length)
        if (from >= to) return null
        val ground = road.y((from + to) / 2)
        if (box.minY > ground + CLEAR_TO || box.maxY < ground + CLEAR_FROM) return null
        // A box is wider than what stands in it: it blocks the road once one side's whole band is in it.
        val blocks = listOf(road.inner to road.outer, -road.outer to -road.inner).any { across.min() <= it.first && across.max() >= it.second }
        return if (blocks) floatArrayOf(from - MARGIN, to + MARGIN) else null
    }

    /** Where road [index]'s traffic stops for the others that cross it on the level, metres along it. */
    private fun crossings(index: Int, open: List<List<FloatArray>>, region: StreetRegion): List<Stop> {
        val road = roads[index]
        return roads.indices.filter { it != index }.flatMap { other ->
            val cross = roads[other]
            val turn = road.dirX * cross.dirZ - road.dirZ * cross.dirX
            // As on iOS, two roads this nearly in line are one.
            if (abs(road.dirX * cross.dirX + road.dirZ * cross.dirZ) > IN_LINE) return@flatMap emptyList()
            val at = ((cross.ax - road.ax) * cross.dirZ - (cross.az - road.az) * cross.dirX) / turn
            val there = cross.along(road.x(at), road.z(at))
            fun isOpen(road: Int, along: Float, half: Float) = open[road].any { along >= it[0] - half && along <= it[1] + half }
            val meets = isOpen(index, at, cross.half) && isOpen(other, there, road.half) && abs(road.y(at) - cross.y(there)) < ON_THE_LEVEL
            if (!meets) return@flatMap emptyList()
            val main = if (abs(road.half - cross.half) > SAME_WIDTH) road.half > cross.half else index < other
            val signal = if (main) SignalRoad.MAIN else SignalRoad.CROSS
            val group = Map3DStreetStopsEngine.group(road.x(at).toDouble(), road.z(at).toDouble())
            // Decision 2351: where iOS paints the stop line: farther off a road crossed at a slant, behind the scooter box.
            val clear = cross.half.toDouble() / max(0.5, abs(turn).toDouble())
            val before = Map3DRoadMarkingsEngine.approach(clear, hasScooterBox(KIND, isRamp = false, region)).stop
            listOf(Stop((at - before).toFloat(), 1f, signal, group, KIND), Stop((at + before).toFloat(), -1f, signal, group, KIND))
        }
    }

    companion object {
        /** GameCoreC's mesh does not say a road's class: each is taken for a primary one, its scooter box and its lanes' width too. */
        val KIND = RoadKind.PRIMARY

        /** iOS's `Map3DRoads`: such a road's limit, km/h, and its vehicles each way every 100 m where the town is busiest. */
        const val LIMIT = 50f
        const val PER_HUNDRED = 4f

        /** Half a bus and the room beside it, and out to the far side of the scooters. */
        private const val CAR_HALF = 1.5f
        private const val SCOOTER_OUT = 1.7f

        /** The wheels this far over the asphalt. */
        private const val LIFT = 0.02f

        /** What is between these heights over the road, metres, stands in the way: under them a kerb, over them a bridge. */
        private const val CLEAR_FROM = 0.6f
        private const val CLEAR_TO = 4f
        private const val MARGIN = 3f
        private const val HIGHEST_ROOF = 600f
        private const val INDOORS = 0.8f

        /** No shorter stretch has traffic: longer than a building between whose two walls it would lie. */
        const val LEAST_STRETCH = 60f

        /** From a stop line's middle to the end of the road, iOS's `stopDepth + 8`. */
        private const val LEAST_BEFORE_STOP = 8.4f

        /** The cosine of the angle from which two roads are one, as iOS takes a junction's arms. */
        private const val IN_LINE = 0.98f
        private const val ON_THE_LEVEL = 1.5f

        /** Two roads as wide as one another but for what is lost reading them back at their slants, metres. */
        private const val SAME_WIDTH = 0.01f
        private const val GROUND_STEP = 6f

        private const val VERTEX_BYTES = 36
        private const val SURFACE_AT = 32

        /** `RGVertexSurface.road`. */
        private const val ROAD = 2

        /**
         * The roads of [land], whose terrain is [ground], and what of it and of [others] stands on them. Takes a while:
         * off the main thread. With [laid] they are those, and [land] is what is drawn of it round them.
         */
        fun of(
            land: Solid, ground: TerrainHeights3D?, laid: List<RoadLand3D.Avenue>? = null, others: () -> List<Solid> = { emptyList() },
        ): StreetRoads3D {
            val roads = laid?.mapNotNull {
                val first = it.heights.firstOrNull() ?: return@mapNotNull null
                val last = it.heights.lastOrNull() ?: return@mapNotNull null
                Road(it.ax, first, it.az, it.bx, last, it.bz, it.half, it)
            }?.filter { it.length >= LEAST_STRETCH && it.inner > 0 } ?: read(land)
            if (roads.isEmpty()) return StreetRoads3D(roads)
            for (road in roads) if (ground != null) blockUnderGround(road, ground, isCut = laid != null)
            for (solid in listOf(land) + others()) blockUnder(roads, solid)
            return StreetRoads3D(roads)
        }

        private fun read(land: Solid): List<Road> {
            val data = land.vertices.duplicate().order(ByteOrder.nativeOrder())
            val count = min(land.vertexCount, data.limit() / VERTEX_BYTES)
            fun number(vertex: Int, axis: Int) = data.getFloat(vertex * VERTEX_BYTES + axis * 4)
            val roads = ArrayList<Road>()
            var at = 0
            while (at + 4 <= count) {
                if ((0..3).any { data.get((at + it) * VERTEX_BYTES + SURFACE_AT).toInt() != ROAD }) {
                    at += 1
                    continue
                }
                fun middle(one: Int, other: Int, axis: Int) = (number(at + one, axis) + number(at + other, axis)) / 2
                val road = Road(
                    middle(0, 1, 0), middle(0, 1, 1), middle(0, 1, 2), middle(3, 2, 0), middle(3, 2, 1), middle(3, 2, 2),
                    half = hypot(number(at + 1, 0) - number(at, 0), number(at + 1, 2) - number(at, 2)) / 2,
                )
                if (road.length.isFinite() && road.length >= LEAST_STRETCH && road.inner > 0) roads += road
                at += 4
            }
            return roads
        }

        /** Where the land is over the road and not cut away ([isCut]), or there is none. */
        private fun blockUnderGround(road: Road, ground: TerrainHeights3D, isCut: Boolean) {
            val sides = floatArrayOf(-road.outer, -road.inner, road.inner, road.outer)
            var from = -1f
            var at = 0f
            while (true) {
                val isOver = at < road.length && sides.any { side ->
                    // Outside the land the height is not a number, and so not under the road.
                    val height = ground.heightAt(road.x(at, side).toDouble(), road.z(at, side).toDouble())
                    if (isCut) height.isNaN() else !(height < road.y(at))
                }
                if (isOver && from < 0) from = at
                if (!isOver && from >= 0) {
                    road.blocked += floatArrayOf(from - GROUND_STEP, at + MARGIN)
                    from = -1f
                }
                if (at >= road.length) return
                at += GROUND_STEP
            }
        }

        private fun blockUnder(roads: List<Road>, solid: Solid) {
            val vertices = solid.vertices.duplicate().order(ByteOrder.nativeOrder())
            val indices = solid.indices.duplicate().order(ByteOrder.nativeOrder())
            val x = FloatArray(3)
            val y = FloatArray(3)
            val z = FloatArray(3)
            val clip = Clip()
            for (triangle in 0 until solid.indexCount / 3) {
                for (corner in 0..2) {
                    val at = indices.getInt((triangle * 3 + corner) * 4) * VERTEX_BYTES
                    x[corner] = vertices.getFloat(at)
                    y[corner] = vertices.getFloat(at + 4)
                    z[corner] = vertices.getFloat(at + 8)
                }
                // Lying flat is a floor, a roof or the land; what stands has sides.
                val isFlat = y[0] == y[1] && y[1] == y[2]
                for (road in roads) {
                    for (side in SIDES) {
                        fun cut(low: Float, high: Float): Boolean {
                            clip.start()
                            for (corner in 0..2) {
                                val along = road.along(x[corner], z[corner])
                                clip.add(along, road.across(x[corner], z[corner]) * side, y[corner] - road.y(along))
                            }
                            return clip.keep(0, 0f, road.length) && clip.keep(1, road.inner, road.outer) && clip.keep(2, low, high)
                        }
                        if (!isFlat && cut(CLEAR_FROM, CLEAR_TO)) add(road.blocked, clip.low(0) - MARGIN, clip.high(0) + MARGIN)
                        if (cut(CLEAR_TO, HIGHEST_ROOF)) add(road.covered, clip.low(0), clip.high(0))
                    }
                }
            }
        }

        private fun add(stretches: MutableList<FloatArray>, from: Float, to: Float) {
            val last = stretches.lastOrNull()
            // One wall's two triangles, and a thing's many: mostly the same stretch again.
            if (last != null && from <= last[1] && to >= last[0]) {
                last[0] = min(last[0], from)
                last[1] = max(last[1], to)
            } else {
                stretches += floatArrayOf(from, to)
            }
        }

        private val SIDES = floatArrayOf(1f, -1f)
    }

    /** A triangle cut down to a box: along the road, across it and up from it. */
    private class Clip {
        private var points = FloatArray(3 * MOST)
        private var cut = FloatArray(3 * MOST)
        private var count = 0

        fun start() {
            count = 0
        }

        fun add(along: Float, across: Float, up: Float) {
            points[count * 3] = along
            points[count * 3 + 1] = across
            points[count * 3 + 2] = up
            count += 1
        }

        fun low(axis: Int): Float = (0 until count).minOf { points[it * 3 + axis] }
        fun high(axis: Int): Float = (0 until count).maxOf { points[it * 3 + axis] }

        /** Cuts off what is not from [low] to [high] by [axis]; `false` when nothing is left. */
        fun keep(axis: Int, low: Float, high: Float): Boolean {
            // Most triangles are nowhere near: told without cutting.
            var least = Float.POSITIVE_INFINITY
            var most = Float.NEGATIVE_INFINITY
            for (at in 0 until count) {
                least = min(least, points[at * 3 + axis])
                most = max(most, points[at * 3 + axis])
            }
            if (!(least < high && most > low)) return false
            if (least < low) half(axis, low, 1f)
            if (most > high) half(axis, high, -1f)
            return count > 0
        }

        private fun half(axis: Int, edge: Float, side: Float) {
            var kept = 0
            for (at in 0 until count) {
                val next = (at + 1) % count
                val from = (points[at * 3 + axis] - edge) * side
                val to = (points[next * 3 + axis] - edge) * side
                if (from >= 0) {
                    for (each in 0..2) cut[kept * 3 + each] = points[at * 3 + each]
                    kept += 1
                }
                if (from >= 0 != to >= 0) {
                    val share = from / (from - to)
                    for (each in 0..2) cut[kept * 3 + each] = points[at * 3 + each] + (points[next * 3 + each] - points[at * 3 + each]) * share
                    kept += 1
                }
            }
            points = cut.also { cut = points }
            count = kept
        }

        companion object {
            /** A triangle cut by six planes has at most nine corners. */
            private const val MOST = 12
        }
    }
}
