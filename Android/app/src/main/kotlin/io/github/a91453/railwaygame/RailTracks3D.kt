package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Decision 1972: the drawn rails, read back from the mesh GameCoreC made as
 * [TerrainHeights3D] reads its ground, for where the track goes ahead of a
 * followed train ([TrackWay]) and whether it runs on a steel bridge. GameCore's C
 * interface tells neither. Tunnels are not drawn, so a way ends at a portal.
 *
 * `Scene3DMesh.addBeam` and `addQuadRibbon` give a rail's top as one square, left
 * then right at its start, right then left at its end, all of [RAIL_TOP]; a
 * bridge's deck has its two sides of [STEEL], each its bottom then its top.
 */
internal class RailTracks3D private constructor(
    /** Six numbers each: start x, z, end x, z, and the heights of both ends (a deck side's top). */
    private val rails: Segments,
    private val decks: Segments,
) : TrackWay {
    /** Where [postsAt] puts nothing: scene x and z of each station. */
    var stations: List<StationPlace> = emptyList()

    /** The land's height, to tell a viaduct; `null` when it is not known. */
    var ground: TerrainHeights3D? = null

    val railCount: Int get() = rails.count
    val deckCount: Int get() = decks.count

    /** The middle of the track nearest [place], facing its way; `null` with no pair of rails there. */
    fun trackAt(place: TrackPoint): TrackPoint? {
        val rightX = -sin(place.yaw)
        val rightZ = cos(place.yaw)
        var left = Double.NEGATIVE_INFINITY
        var right = Double.POSITIVE_INFINITY
        var leftHeight = 0.0
        var rightHeight = 0.0
        var yaw = place.yaw
        rails.near(place, TRACK_SEARCH) { aside, y, turned ->
            if (abs(y - place.y) <= SAME_LEVEL) {
                if (aside in -FARTHEST_RAIL..0.0 && aside > left) {
                    left = aside
                    leftHeight = y
                    yaw = place.yaw + turned
                }
                if (aside in 0.0..FARTHEST_RAIL && aside < right) {
                    right = aside
                    rightHeight = y
                }
            }
        }
        if (right - left !in NARROWEST_TRACK..WIDEST_TRACK) return null
        val middle = (left + right) / 2
        // Decision 2349: the inner rail's of a canted curve, which stays where the level track's is.
        return TrackPoint(place.x + rightX * middle, min(leftHeight, rightHeight), place.z + rightZ * middle, yaw)
    }

    /** How far the middle of the next track is on either side, metres; infinite with none within [BESIDE_REACH]. */
    class Beside(val left: Double, val right: Double)

    /** Decision 2035: what runs beside the track at [place]; `null` when that track is not drawn (in a tunnel). */
    fun tracksBeside(place: TrackPoint): Beside? {
        val own = trackAt(place) ?: return null
        var left = Double.POSITIVE_INFINITY
        var right = Double.POSITIVE_INFINITY
        rails.near(own, BESIDE_REACH) { aside, y, _ ->
            // The nearer rail of its pair: its own two are a gauge's half out.
            if (abs(y - own.y) <= SAME_LEVEL && abs(aside) > FARTHEST_RAIL) {
                if (aside < 0) left = min(left, -aside + STANDARD_HALF) else right = min(right, aside + STANDARD_HALF)
            }
        }
        return Beside(left, right)
    }

    override fun ahead(from: TrackPoint, metres: Double): TrackPoint? {
        var at = trackAt(from) ?: return null
        var left = metres
        while (left > 1e-9) {
            val step = min(left, STEP_METRES)
            at = trackAt(StraightWay.ahead(at, step)) ?: return null
            left -= step
        }
        return at
    }

    override fun postsAt(place: TrackPoint): FlowPosts? {
        for (station in stations) {
            if (hypot(station.sceneX - place.x, station.sceneZ - place.z) < PLATFORM_METRES) return null
        }
        val offsets = ArrayList<Double>()
        rails.near(place, OUTERMOST_SEARCH) { aside, y, _ -> if (abs(y - place.y) <= SAME_LEVEL) offsets += aside }
        val isElevated = isElevated(place) || isOnBridge(place)
        // The inside of a viaduct's parapet is 2.4 m out, its top 0.75 m over the rails.
        val out = if (isElevated) 2.6 else FlowPosts.GROUND.right
        return FlowPosts(
            left = outermost(offsets, -1.0) + out,
            right = outermost(offsets, 1.0) + out,
            foot = if (isElevated) -0.3f else FlowPosts.GROUND.foot,
            top = if (isElevated) 1.2f else FlowPosts.GROUND.top,
        )
    }

    /** The middle of the last of the tracks side by side on [side] (-1 left, 1 right), metres out. */
    private fun outermost(offsets: List<Double>, side: Double): Double {
        var middle = 0.0
        while (true) {
            // The next track's nearer rail is past this one's own and within a wide pair's reach.
            val next = offsets.map { it * side }.filter { it > middle + WIDEST_TRACK / 2 && it < middle + NEXT_TRACK }.minOrNull() ?: return middle
            middle = next + STANDARD_HALF
            if (middle > OUTERMOST_SEARCH - NEXT_TRACK) return middle
        }
    }

    /** Whether the track stands over the land as GameCoreC draws a viaduct: more than 3.5 m. */
    fun isElevated(place: TrackPoint): Boolean {
        val land = ground?.heightAt(place.x, place.z) ?: return false
        return land.isFinite() && place.y - land > ELEVATED_METRES
    }

    /** Whether [place] is on a steel bridge: its deck's side runs along, its top just under the rails. */
    fun isOnBridge(place: TrackPoint): Boolean {
        var isOn = false
        decks.near(place, DECK_SEARCH) { _, top, _ -> if (place.y - top in 0.0..DECK_DEPTH) isOn = true }
        return isOn
    }

    /** Pieces of line in squares of [CELL] metres, so that only those near a place are looked at. */
    private class Segments {
        var count = 0
            private set
        private var numbers = FloatArray(6 * 1024)
        private var minX = 0f
        private var minZ = 0f
        private var columns = 0
        private var rows = 0
        private var heads = IntArray(0)
        private var next = IntArray(0)
        private var segmentOf = IntArray(0)

        fun add(ax: Float, az: Float, bx: Float, bz: Float, ay: Float, by: Float) {
            if (!(ax.isFinite() && az.isFinite() && bx.isFinite() && bz.isFinite() && ay.isFinite() && by.isFinite())) return
            if ((count + 1) * 6 > numbers.size) numbers = numbers.copyOf(numbers.size * 2)
            val at = count * 6
            numbers[at] = ax
            numbers[at + 1] = az
            numbers[at + 2] = bx
            numbers[at + 3] = bz
            numbers[at + 4] = ay
            numbers[at + 5] = by
            count += 1
        }

        /** Puts them in their squares, once all are added. */
        fun sort() {
            if (count == 0) return
            var maxX = Float.NEGATIVE_INFINITY
            var maxZ = Float.NEGATIVE_INFINITY
            minX = Float.POSITIVE_INFINITY
            minZ = Float.POSITIVE_INFINITY
            for (one in 0 until count) for (end in 0..1) {
                minX = min(minX, numbers[one * 6 + end * 2])
                maxX = max(maxX, numbers[one * 6 + end * 2])
                minZ = min(minZ, numbers[one * 6 + end * 2 + 1])
                maxZ = max(maxZ, numbers[one * 6 + end * 2 + 1])
            }
            columns = min(((maxX - minX) / CELL).toInt() + 1, MOST_CELLS)
            rows = min(((maxZ - minZ) / CELL).toInt() + 1, MOST_CELLS)
            heads = IntArray(columns * rows) { -1 }
            next = IntArray(count * 2)
            segmentOf = IntArray(count * 2)
            var entries = 0
            for (one in 0 until count) {
                val at = one * 6
                for (row in rowOf(min(numbers[at + 1], numbers[at + 3]))..rowOf(max(numbers[at + 1], numbers[at + 3]))) {
                    for (column in columnOf(min(numbers[at], numbers[at + 2]))..columnOf(max(numbers[at], numbers[at + 2]))) {
                        if (entries == next.size) {
                            next = next.copyOf(entries * 2)
                            segmentOf = segmentOf.copyOf(entries * 2)
                        }
                        next[entries] = heads[row * columns + column]
                        segmentOf[entries] = one
                        heads[row * columns + column] = entries++
                    }
                }
            }
        }

        private fun columnOf(x: Float): Int = ((x - minX) / CELL).toInt().coerceIn(0, columns - 1)
        private fun rowOf(z: Float): Int = ((z - minZ) / CELL).toInt().coerceIn(0, rows - 1)

        /**
         * Tells [each] piece running [place]'s way (or back) right beside it within
         * [reach] metres: how far to the right, how high there, and how much it
         * turns from that way. One in two squares may be told twice.
         */
        inline fun near(place: TrackPoint, reach: Double, each: (aside: Double, y: Double, turned: Double) -> Unit) {
            if (count == 0 || !place.x.isFinite() || !place.z.isFinite()) return
            val forwardX = cos(place.yaw)
            val forwardZ = sin(place.yaw)
            for (row in rowOf((place.z - reach).toFloat())..rowOf((place.z + reach).toFloat())) {
                for (column in columnOf((place.x - reach).toFloat())..columnOf((place.x + reach).toFloat())) {
                    var entry = heads[row * columns + column]
                    while (entry >= 0) {
                        val at = segmentOf[entry] * 6
                        entry = next[entry]
                        val ax = numbers[at] - place.x
                        val az = numbers[at + 1] - place.z
                        val dx = (numbers[at + 2] - numbers[at]).toDouble()
                        val dz = (numbers[at + 3] - numbers[at + 1]).toDouble()
                        val along = dx * forwardX + dz * forwardZ
                        val across = dz * forwardX - dx * forwardZ
                        if (abs(along) < 1e-3 || abs(across) > abs(along) * MOST_TURN) continue
                        // Where the piece crosses the line straight out from the place.
                        val share = -(ax * forwardX + az * forwardZ) / along
                        if (share < -JOIN || share > 1 + JOIN) continue
                        val aside = az * forwardX - ax * forwardZ + across * share
                        if (abs(aside) > reach) continue
                        each(aside, numbers[at + 4] + (numbers[at + 5] - numbers[at + 4]) * share, atan2(across / along, 1.0))
                    }
                }
            }
        }
    }

    companion object {
        /** `Scene3DPalette.railTop` and `steel`, as `rgb` packs them (red in the lowest byte). */
        const val RAIL_TOP_HEX = 0xC9CED4
        const val STEEL_HEX = 0x8A9099
        private val RAIL_TOP = packed(RAIL_TOP_HEX)
        private val STEEL = packed(STEEL_HEX)

        /** `addTracks`: a track this far over the land is drawn on a viaduct. */
        const val ELEVATED_METRES = 3.5

        /** How far across a platform is looked for (iOS's `nearestTracks`). */
        const val BESIDE_REACH = 15.0

        /** Half a platform (48 m), a car's length more on either side. */
        const val PLATFORM_METRES = 70.0

        private const val VERTEX_BYTES = 36
        private const val COLOUR_AT = 20
        private const val STEP_METRES = 5.0
        private const val CELL = 32f
        private const val MOST_CELLS = 1024

        /** A piece turned from the way by more than this (tangent) is another track's; and how far past its ends it still counts. */
        private const val MOST_TURN = 0.2
        private const val JOIN = 0.03
        private const val SAME_LEVEL = 1.5
        private const val TRACK_SEARCH = 1.6
        private const val FARTHEST_RAIL = 1.5
        private const val NARROWEST_TRACK = 0.6
        private const val WIDEST_TRACK = 1.85
        private const val STANDARD_HALF = 0.72
        private const val NEXT_TRACK = 5.5
        private const val OUTERMOST_SEARCH = 24.0
        private const val DECK_SEARCH = 12.0

        /** How far under the rails a deck's or its girder's top may be. */
        private const val DECK_DEPTH = 1.0

        private fun packed(hex: Int): Int =
            (hex shr 16 and 0xFF) or (hex and 0xFF00) or (hex and 0xFF shl 16) or (0xFF shl 24)

        /** The rails and steel decks in the mesh of [vertexCount] packed vertices. Takes a while: off the main thread. */
        fun of(vertices: ByteBuffer, vertexCount: Int): RailTracks3D {
            val data = vertices.duplicate().order(ByteOrder.nativeOrder())
            val count = min(vertexCount, data.limit() / VERTEX_BYTES)
            val rails = Segments()
            val decks = Segments()
            fun x(vertex: Int) = data.getFloat(vertex * VERTEX_BYTES)
            fun y(vertex: Int) = data.getFloat(vertex * VERTEX_BYTES + 4)
            fun z(vertex: Int) = data.getFloat(vertex * VERTEX_BYTES + 8)
            fun colour(vertex: Int) = data.getInt(vertex * VERTEX_BYTES + COLOUR_AT)
            var at = 0
            while (at + 4 <= count) {
                val colour = colour(at)
                val isSquare = (colour == RAIL_TOP || colour == STEEL) &&
                    colour(at + 1) == colour && colour(at + 2) == colour && colour(at + 3) == colour
                if (!isSquare) {
                    at += 1
                    continue
                }
                if (colour == RAIL_TOP) {
                    val width = hypot(x(at + 1) - x(at), z(at + 1) - z(at))
                    if (width in 0.05f..0.4f) {
                        rails.add(
                            (x(at) + x(at + 1)) / 2, (z(at) + z(at + 1)) / 2, (x(at + 3) + x(at + 2)) / 2, (z(at + 3) + z(at + 2)) / 2,
                            // Decision 2349: its middle's: a canted rail's top leans.
                            (y(at) + y(at + 1)) / 2, (y(at + 3) + y(at + 2)) / 2,
                        )
                    }
                } else {
                    // Standing up: its bottom's two ends, then the same two at its top.
                    val stands = hypot(x(at + 3) - x(at), z(at + 3) - z(at)) < 0.05f && y(at + 3) - y(at) > 0.4f
                    if (stands && hypot(x(at + 1) - x(at), z(at + 1) - z(at)) >= 1f) {
                        decks.add(x(at), z(at), x(at + 1), z(at + 1), y(at + 3), y(at + 2))
                    }
                }
                at += 4
            }
            rails.sort()
            decks.sort()
            return RailTracks3D(rails, decks)
        }
    }
}

/**
 * Decision 1972: the post [OpticalFlow3D] stands beside the way: white, with an
 * amber plate near its top toward the train on both sides. A metre high, to be
 * stretched to the height it shows; 0.24 m along the track (local x), 0.12 across.
 */
internal object FlowPostMesh {
    const val HALF_ALONG = 0.12f
    const val HALF_ACROSS = 0.06f
    private const val BODY = 0xD6D9D6
    private const val PLATE = 0xF29429
    private const val VERTEX_BYTES = 36

    fun build(): PackedMesh3D {
        // Sides and top of the post, and the plate's sides a hair outside them.
        val squares = 5 + 4
        val vertices = ByteBuffer.allocateDirect(squares * 4 * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        val indices = ByteBuffer.allocateDirect(squares * 6 * 4).order(ByteOrder.nativeOrder())
        var first = 0
        fun square(normal: IntArray, colour: Int, corners: Array<FloatArray>) {
            val tangent = tangentOf(normal)
            for (corner in corners) {
                corner.forEach(vertices::putFloat)
                tangent.forEach(vertices::putShort)
                vertices.putInt((colour shr 16 and 0xFF) or (colour and 0xFF00) or (colour and 0xFF shl 16) or (0xFF shl 24))
                vertices.putFloat(0f).putFloat(0f)
                vertices.putInt(0)
            }
            for (index in intArrayOf(0, 1, 2, 0, 2, 3)) indices.putInt(first + index)
            first += 4
        }
        fun sides(along: Float, across: Float, low: Float, high: Float, colour: Int) {
            fun wall(normal: IntArray, ax: Float, az: Float, bx: Float, bz: Float) = square(
                normal, colour,
                arrayOf(floatArrayOf(ax, low, az), floatArrayOf(bx, low, bz), floatArrayOf(bx, high, bz), floatArrayOf(ax, high, az)),
            )
            wall(intArrayOf(0, 0, -1), along, -across, -along, -across)
            wall(intArrayOf(1, 0, 0), along, across, along, -across)
            wall(intArrayOf(0, 0, 1), -along, across, along, across)
            wall(intArrayOf(-1, 0, 0), -along, -across, -along, across)
        }
        sides(HALF_ALONG, HALF_ACROSS, 0f, 1f, BODY)
        square(
            intArrayOf(0, 1, 0), BODY,
            arrayOf(
                floatArrayOf(-HALF_ALONG, 1f, -HALF_ACROSS), floatArrayOf(-HALF_ALONG, 1f, HALF_ACROSS),
                floatArrayOf(HALF_ALONG, 1f, HALF_ACROSS), floatArrayOf(HALF_ALONG, 1f, -HALF_ACROSS),
            ),
        )
        sides(HALF_ALONG + 0.005f, HALF_ACROSS + 0.005f, 0.84f, 0.95f, PLATE)
        vertices.flip()
        indices.flip()
        return PackedMesh3D(
            "flow_post", squares * 4, squares * 6,
            -HALF_ALONG - 0.005f, 0f, -HALF_ACROSS - 0.005f, HALF_ALONG + 0.005f, 1f, HALF_ACROSS + 0.005f, vertices, indices,
        )
    }

    /** `encodeTangentQuaternion` for one of the six ways a box faces. */
    private fun tangentOf(normal: IntArray): ShortArray {
        val (x, y, z) = normal
        val half = 23_170
        return when {
            z == 1 -> shortArrayOf(0, 0, 0, Short.MAX_VALUE)
            z == -1 -> shortArrayOf(Short.MAX_VALUE, 0, 0, 0)
            else -> shortArrayOf((-y * half).toShort(), (x * half).toShort(), 0, half.toShort())
        }
    }
}
