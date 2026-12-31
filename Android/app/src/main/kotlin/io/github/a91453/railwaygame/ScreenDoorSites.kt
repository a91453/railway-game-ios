package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

// Decision 2035: where on the drawn land a world's platform screen doors
// ([ScreenDoorPlan]) stand, their meshes, and when those are made anew. No
// Filament in it, so the JVM tests walk it.

/**
 * A station's paving as GameCoreC drew it (`Scene3DBuilder.addStations`): a box
 * [LENGTH] by [WIDTH] about [x], [z], its top at [top], running the level way
 * [alongX], [alongZ]. That is all there is to stand on: a longer platform's ends
 * and a farther track's platform are not drawn.
 */
internal data class DrawnPaving(val x: Float, val z: Float, val top: Float, val alongX: Float, val alongZ: Float) {
    /** Whether ([atX], [atZ]) is on it, clear of its rim. */
    fun holds(atX: Float, atZ: Float): Boolean {
        val dx = atX - x
        val dz = atZ - z
        return abs(dx * alongX + dz * alongZ) <= LENGTH / 2 - RIM && abs(dz * alongX - dx * alongZ) <= WIDTH / 2 - RIM
    }

    companion object {
        const val LENGTH = 96f
        const val WIDTH = 12.4f
        private const val RIM = 0.1f

        /** `Scene3DPalette.platform`, as `rgb` packs it (red in the lowest byte). */
        const val PAVING_HEX = 0xDCD6C8
        private const val PAVING = (PAVING_HEX shr 16 and 0xFF) or (PAVING_HEX and 0xFF00) or (PAVING_HEX and 0xFF shl 16) or (0xFF shl 24)

        /** The paving of every station in the mesh of [vertexCount] packed vertices. Takes a while: off the main thread. */
        fun of(vertices: ByteBuffer, vertexCount: Int): List<DrawnPaving> {
            val data = vertices.duplicate().order(ByteOrder.nativeOrder())
            val bytes = PlatformScreenDoors3D.VERTEX_BYTES
            val count = min(vertexCount, data.limit() / bytes)
            fun number(vertex: Int, axis: Int) = data.getFloat(vertex * bytes + axis * 4)
            fun isPaving(vertex: Int) = data.getInt(vertex * bytes + COLOUR_AT) == PAVING
            val found = ArrayList<DrawnPaving>()
            var at = 0
            while (at + 4 <= count) {
                if (!(isPaving(at) && isPaving(at + 1) && isPaving(at + 2) && isPaving(at + 3))) {
                    at += 1
                    continue
                }
                // `addBox`'s top goes round from a corner: across it, along it, and back.
                val alongX = number(at + 3, 0) - number(at, 0)
                val alongZ = number(at + 3, 2) - number(at, 2)
                val length = hypot(alongX, alongZ)
                val width = hypot(number(at + 1, 0) - number(at, 0), number(at + 1, 2) - number(at, 2))
                if (abs(length - LENGTH) < 0.05f && abs(width - WIDTH) < 0.05f) {
                    found += DrawnPaving(
                        (number(at, 0) + number(at + 2, 0)) / 2, (number(at, 2) + number(at + 2, 2)) / 2, number(at, 1),
                        alongX / length, alongZ / length,
                    )
                }
                at += 4
            }
            return found
        }

        private const val COLOUR_AT = 20
    }
}

/** One platform's doors on the land. [platform] is what [PlatformScreenDoors3D] makes of it; two alike are the same doors. */
internal data class ScreenDoorSite(
    /** The middle of the track beside them, at the paving's height. */
    val line: List<ScenePoint>,
    val doors: PlatformScreenDoors3D.Doors,
    val formations: List<PlatformScreenDoors3D.Formation>,
    val stands: Set<PlatformScreenDoors3D.Stand>,
    /** 1 for a platform on the right of the track, -1 on its left. */
    val side: Int,
    /** How much of the platform is paved, metres from its start. */
    val from: Float,
    val to: Float,
) {
    val middle: ScenePoint get() = line[line.size / 2]

    val platform: PlatformScreenDoors3D.Platform
        get() = PlatformScreenDoors3D.Platform(
            line = FloatArray(line.size * 3) { at -> line[at / 3].let { if (at % 3 == 0) it.x else if (at % 3 == 1) it.y else it.z } },
            doors = doors, formations = formations, stands = stands,
            edge = side * PLATFORM_EDGE, isOnRight = side > 0, from = from, to = to,
        )

    companion object {
        /** `Map3DScene.Builder.platformEdge`, `platformWidth` and `narrowestPlatform`, metres. */
        const val PLATFORM_EDGE = 1.6f
        const val PLATFORM_WIDTH = 3.2f
        const val NARROWEST = 2f

        /** `addStations`: how far over the rails its paving is. */
        const val PAVING_OVER_RAILS = 0.9f

        /** The most meshes made of one land, each [PlatformScreenDoors3D.MOST_TRIANGLES] at most. */
        const val MOST_MESHES = 4

        private const val SAME_STATION = 1f
        private const val SAME_HEIGHT = 0.6f
        private const val STEP = 0.5f

        /** The doors of [plan] on the land of [paving] and [rails], in the plan's order. Off the main thread. */
        fun of(plan: ScreenDoorPlan, paving: List<DrawnPaving>, rails: RailTracks3D): List<ScreenDoorSite> {
            if (plan.platforms.isEmpty() || paving.isEmpty()) return emptyList()
            val stations = plan.platforms.groupBy { it.station }
            return plan.platforms.mapNotNull { platform ->
                val doors = platform.doors ?: return@mapNotNull null
                val floor = paving.firstOrNull { hypot(it.x - platform.stationX, it.z - platform.stationZ) < SAME_STATION }
                    ?: return@mapNotNull null
                val middle = platform.line[platform.line.size / 2]
                // In a cutting the paving is on the ground, over its track (decision 2289: a station in a tunnel has none).
                if (abs(floor.top - middle.y - PAVING_OVER_RAILS) > SAME_HEIGHT) return@mapNotNull null
                val side = sideOf(platform, stations.getValue(platform.station), rails) ?: return@mapNotNull null
                val paved = pavedPart(platform.line, side * (PLATFORM_EDGE + PlatformScreenDoors3D.SET_BACK), floor) ?: return@mapNotNull null
                ScreenDoorSite(
                    platform.line.map { it.copy(y = floor.top) }, doors, platform.formations, platform.stands, side,
                    paved.start, paved.endInclusive,
                )
            }
        }

        /**
         * Which side of its track [platform] is on, as iOS's `platformPlacing` has
         * it: towards the station's next platform across an island, else on the left
         * unless only the right has the room. `null` with no room, or no track drawn.
         */
        private fun sideOf(platform: ScreenDoorPlatform, station: List<ScreenDoorPlatform>, rails: RailTracks3D): Int? {
            val line = platform.line
            val at = line.size / 2
            val middle = line[at]
            val before = line[if (at + 1 < line.size) at else at - 1]
            val after = line[if (at + 1 < line.size) at + 1 else at]
            val yaw = atan2((after.z - before.z).toDouble(), (after.x - before.x).toDouble())
            val beside = rails.tracksBeside(TrackPoint(middle.x.toDouble(), middle.y.toDouble(), middle.z.toDouble(), yaw)) ?: return null
            fun next(side: Int) = if (side > 0) beside.right else beside.left
            val rightX = -sin(yaw)
            val rightZ = cos(yaw)
            val across = station.filter { it.edge != platform.edge }.map { other ->
                val there = other.line[other.line.size / 2]
                (there.x - middle.x) * rightX + (there.z - middle.z) * rightZ
            }
            val partner = across
                .filter { abs(it) < RailTracks3D.BESIDE_REACH && abs(abs(it) - next(if (it >= 0) 1 else -1)) < 1 }
                .filter { abs(it) / 2 >= NARROWEST / 2 + PLATFORM_EDGE }
                .minByOrNull { abs(it) }
            if (partner != null) return if (partner >= 0) 1 else -1
            fun room(side: Int) = min(PLATFORM_WIDTH.toDouble(), next(side) - 2 * PLATFORM_EDGE)
            val side = if (room(-1) < PLATFORM_WIDTH && room(1) > room(-1)) 1 else -1
            return side.takeIf { room(it) >= NARROWEST }
        }

        /** The longest stretch of [line] beside which [across] metres to its right is on [floor], metres from its start. */
        private fun pavedPart(line: List<ScenePoint>, across: Float, floor: DrawnPaving): ClosedFloatingPointRange<Float>? {
            var best: ClosedFloatingPointRange<Float>? = null
            var start = Float.NaN
            var end = Float.NaN
            fun close() {
                if (end - start >= PlatformScreenDoors3D.OPENING && end - start > (best?.let { it.endInclusive - it.start } ?: 0f)) best = start..end
                start = Float.NaN
            }
            var gone = 0f
            for ((a, b) in line.zipWithNext()) {
                val dx = b.x - a.x
                val dz = b.z - a.z
                val size = hypot(dx, dz)
                if (!(size > 0f)) continue
                val steps = (size / STEP).toInt() + 1
                for (step in 0..steps) {
                    val share = step.toFloat() / steps
                    val isPaved = floor.holds(a.x + dx * share - dz / size * across, a.z + dz * share + dx / size * across)
                    if (isPaved) {
                        end = gone + size * share
                        if (start.isNaN()) start = end
                    } else if (!start.isNaN()) {
                        close()
                    }
                }
                gone += size
            }
            if (!start.isNaN()) close()
            return best
        }

        /**
         * The meshes of [sites], the nearest to ([centreX], [centreZ]) first: as many
         * stations in each as fit, and no more than [MOST_MESHES]. Off the main thread.
         */
        fun meshes(
            sites: List<ScreenDoorSite>, centreX: Float, centreZ: Float, maxTriangles: Int = PlatformScreenDoors3D.MOST_TRIANGLES,
        ): List<PackedMesh3D> {
            var left = sites.sortedBy { hypot(it.middle.x - centreX, it.middle.z - centreZ) }.map { it.platform }
            val made = ArrayList<PackedMesh3D>()
            while (left.isNotEmpty() && made.size < MOST_MESHES) {
                val batch = PlatformScreenDoors3D.build(left, maxTriangles)
                if (batch.taken == 0) break
                batch.mesh?.let(made::add)
                left = left.drop(batch.taken)
            }
            return made
        }
    }
}

/**
 * The doors in the scene: [upload] makes one mesh's part of it, [drop] gives it
 * back. They are made anew only for other [ScreenDoorSite]s than those standing,
 * so neither a frame, a tick nor the same land built again costs anything.
 */
internal class ScreenDoorLayer<Part>(private val upload: (PackedMesh3D) -> Part, private val drop: (Part) -> Unit) {
    private var sites: List<ScreenDoorSite> = emptyList()
    private val standing = ArrayList<Part>()
    val parts: List<Part> get() = standing

    /** Whether they are near enough to be drawn ([look]). */
    var isShown = true
        private set

    fun isStanding(next: List<ScreenDoorSite>): Boolean = next == sites

    /** Stands [next] in place of what there is, of their [meshes]. If one cannot be uploaded none is left, and the next call tries again. */
    fun stand(next: List<ScreenDoorSite>, meshes: List<PackedMesh3D>) {
        if (isStanding(next)) return
        clear()
        try {
            for (mesh in meshes) standing += upload(mesh)
        } catch (failure: Exception) {
            clear()
            throw failure
        }
        sites = next
    }

    fun clear() {
        sites = emptyList()
        for (part in standing) drop(part)
        standing.clear()
        isShown = true
    }

    /** Whether seeing them from ([x], [y], [z]) changes [isShown]: beyond [SEEN_METRES] of them all they are too small to see. */
    fun look(x: Double, y: Double, z: Double): Boolean {
        if (sites.isEmpty()) return false
        val reach = if (isShown) SEEN_METRES * 1.1 else SEEN_METRES
        val isNear = sites.any { site ->
            val dx = site.middle.x - x
            val dy = site.middle.y - y
            val dz = site.middle.z - z
            sqrt(dx * dx + dy * dy + dz * dz) < reach
        }
        if (isNear == isShown) return false
        isShown = isNear
        return true
    }

    companion object {
        /** A 1.2 m gate is about three pixels high from here. */
        const val SEEN_METRES = 1_200.0
    }
}
