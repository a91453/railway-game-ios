package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationCutaway.Bounds
import io.github.a91453.railwaygame.StationCutaway.Part
import io.github.a91453.railwaygame.StationCutaway.Piece
import io.github.a91453.railwaygame.StationCutaway.Point
import io.github.a91453.railwaygame.StationCutaway.StoreyID
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

// Decision 1853: the demonstration station's model as the cutaway draws it.
// Pure Kotlin, so the JVM tests read the packed file the app carries.

/** One group of the station's model: `storey|part|material`, its points and its triangles (three indices each). */
class CutawayMeshGroup(val storey: String, val part: String, val material: String, val points: List<Point>, val triangles: IntArray)

/** One piece ready for Filament: [CutawayMeshes.VERTEX_BYTES] a vertex, 16-bit indices. */
class CutawayMeshPiece(
    val piece: Piece,
    val vertexCount: Int,
    val indexCount: Int,
    val vertices: ByteBuffer,
    val indices: ByteBuffer,
)

object CutawayMeshes {
    /** Written by `Android/cutaway/pack_station_mesh.py` as the app is built. */
    const val ASSET = "cutaway/minquan_west.bin"

    /** Position (3 floats) and sRGB colour with alpha (4 bytes). */
    const val VERTEX_BYTES = 16

    /** Reads the packed groups; a file that is not whole throws. */
    fun decode(raw: ByteArray): List<CutawayMeshGroup> {
        val file = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
        require(raw.size >= 8 && String(raw, 0, 4, Charsets.US_ASCII) == "SCUT") { "not a station mesh" }
        file.position(4)
        require(file.short.toInt() == 1) { "unknown station mesh version" }
        val groups = List(file.short.toInt() and 0xFFFF) {
            val name = ByteArray(file.get().toInt() and 0xFF).also(file::get).toString(Charsets.UTF_8).split('|')
            require(name.size == 3) { "a group's name has ${name.size} parts" }
            val end = file.int + file.position()
            val points = List(file.short.toInt() and 0xFFFF) { Point(file.short / 100f, file.short / 100f, file.short / 100f) }
            val triangles = IntArray((file.short.toInt() and 0xFFFF) * 3) { file.short.toInt() and 0xFFFF }
            require(file.position() == end) { "$name does not end where it says" }
            require(triangles.all { it in points.indices }) { "$name has a corner that is not there" }
            CutawayMeshGroup(name[0], name[1], name[2], points, triangles)
        }
        require(!file.hasRemaining()) { "bytes after the last group" }
        return groups
    }

    /**
     * The groups as pieces: those a view takes ([Part.ofModel]), in their
     * colours, each face with its own shade. What is looked through is cut in
     * two along [StationCutaway.Plan.sections] of its storey's line, the near
     * side and the far side of it, so that each takes its own place in the order.
     */
    fun pieces(groups: List<CutawayMeshGroup>, plan: StationCutaway.Plan): List<CutawayMeshPiece> = groups.flatMap { group ->
        val part = Part.ofModel(group.part) ?: return@flatMap emptyList()
        val storey = StoreyID(group.storey)
        if (plan.storey(storey) == null || group.triangles.isEmpty()) return@flatMap emptyList()
        val opacity = opacity(group.part, group.material)
        val all = group.triangles.indices step 3
        val sides = if (opacity < 1f) {
            val across = plan.sections.getOrNull(if (storey == StoreyID.B2 || storey == StoreyID.B3) 1 else 0) ?: Point(1f, 0f, 0f)
            val middles = group.points.map(across::dot).let { (it.min() + it.max()) / 2 }
            all.partition { at ->
                (0..2).sumOf { across.dot(group.points[group.triangles[at + it]]).toDouble() } / 3 < middles
            }.toList().filter { it.isNotEmpty() }
        } else {
            listOf(all.toList())
        }
        sides.map { build(group, it, storey, part, opacity) }
    }

    private fun build(group: CutawayMeshGroup, corners: List<Int>, storey: StoreyID, part: Part, opacity: Float): CutawayMeshPiece {
        val rgb = colour(group.material)
        val alpha = (opacity * 255).roundToInt()
        val indices = ByteBuffer.allocateDirect(corners.size * 3 * 2).order(ByteOrder.nativeOrder())
        // A corner is kept once for each shade it is seen in.
        val known = HashMap<Long, Int>()
        val points = ArrayList<Point>()
        val shades = ArrayList<Int>()
        for (at in corners) {
            val (a, b, c) = List(3) { group.points[group.triangles[at + it]] }
            val shade = shade(a, b, c)
            for (corner in 0..2) {
                val point = group.triangles[at + corner]
                val index = known.getOrPut(point.toLong() shl 8 or shade.toLong()) {
                    points += group.points[point]
                    shades += shade
                    points.size - 1
                }
                indices.putShort(index.toShort())
            }
        }
        check(points.size <= 0x10000) { "too many corners in one piece" }
        val vertices = ByteBuffer.allocateDirect(points.size * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        points.forEachIndexed { index, point ->
            vertices.putFloat(point.x).putFloat(point.y).putFloat(point.z)
            putColour(vertices, rgb, shades[index] / 255f, alpha)
        }
        vertices.flip()
        indices.flip()
        val low = Point(points.minOf { it.x }, points.minOf { it.y }, points.minOf { it.z })
        val high = Point(points.maxOf { it.x }, points.maxOf { it.y }, points.maxOf { it.z })
        return CutawayMeshPiece(Piece(storey, part, Bounds(low, high), opacity), points.size, corners.size * 3, vertices, indices)
    }

    private fun putColour(into: ByteBuffer, rgb: Int, shade: Float, alpha: Int) {
        for (shift in intArrayOf(16, 8, 0)) into.put(((rgb shr shift and 0xFF) * shade).roundToInt().coerceIn(0, 255).toByte())
        into.put(alpha.toByte())
    }

    /** How bright a face is, 0–255: the tops brightest, the undersides darkest, the sides by the way they face. */
    private fun shade(a: Point, b: Point, c: Point): Int {
        val (u, v) = (b - a) to (c - a)
        val n = Point(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x).normalized ?: return 255
        val side = 0.78f + 0.10f * (0.6f * n.x + 0.8f * n.z)
        val level = if (n.y >= 0) 1f else 0.62f
        val up = abs(n.y)
        return ((side * (1 - up) + level * up) * 255).roundToInt().coerceIn(0, 255)
    }

    /**
     * How much of a group shows: the shell and the covers are faint, the glass
     * lets most through, what people walk on and hold is whole.
     */
    internal fun opacity(part: String, material: String): Float = when {
        part == "dwall" -> 0.16f
        part == "wall" -> 0.30f
        part == "ceil" || part == "mep" -> 0.12f
        part == "roof" && material == "white" -> 0.30f
        material in GLASS -> 0.30f
        else -> 1f
    }

    private val GLASS = setOf("roofglass", "pavglass", "glass", "gateO", "liftglass")

    /** Each of the model's materials in the 3D map's colours (`Map3DMinquanWestStation.palette`). */
    internal val COLOURS: Map<String, Int> = mapOf(
        "white" to 0xEDEFF0, "granite" to 0xDDD2BE, "floor1" to 0xCFCBC2,
        "blackg" to 0x2B2F36, "steel" to 0x2B2F36, "rail" to 0x2B2F36, "boothb" to 0x2B2F36,
        "mull" to 0xC8CDD2, "gatefix" to 0xC8CDD2, "steelL" to 0x8A9099,
        "roofglass" to 0x9DB3C2, "pavglass" to 0x9DB3C2, "glass" to 0x9DB3C2, "gateO" to 0x9DB3C2, "liftglass" to 0x9DB3C2,
        "liftcar" to 0x4A72A8, "fare" to 0x26385C, "room" to 0x6D8E82,
        "red" to 0xCF162A, "lineR" to 0xCF162A, "lineO" to 0xF0B847, "yellow" to 0xF2C94C,
        "floorR" to 0xDCD6C8, "floorO" to 0xDCD6C8, "floorB2" to 0xE3DCCB,
        "bed" to 0x7E786D, "conc" to 0xCFCBC2, "ceil" to 0x6E7487, "mep" to 0x6E7487,
        "wallB2" to 0xA9AFBE, "wallR" to 0xC8573F, "wallO" to 0xC8A24E,
        "tubeR" to 0xC8573F, "tubeO" to 0xC8A24E,
        "esc" to 0x6F6A64, "escbody" to 0x8A9099, "stair" to 0xBFBBB2,
    )

    private fun colour(material: String): Int = COLOURS[material] ?: 0xCFCBC2

    // region The walk

    /** Corners and indices of one leg of the walk: a box. */
    const val LEG_VERTICES = 8
    const val LEG_INDICES = 36

    /** The indices of [legs] boxes ([legVertices]). */
    fun legIndices(legs: Int): ByteBuffer {
        val out = ByteBuffer.allocateDirect(legs * LEG_INDICES * 2).order(ByteOrder.nativeOrder())
        for (leg in 0 until legs) for (index in BOX) out.putShort((leg * LEG_VERTICES + index).toShort())
        out.flip()
        return out
    }

    /**
     * The walk as a rod along each leg of [line], [halfWidth] metres to each
     * side and past each end, so that the corners meet. Always as many bytes
     * for as many legs, so the buffer is filled again as the storeys move.
     */
    fun legVertices(line: StationCutaway.Polyline, halfWidth: Float, rgb: Int): ByteBuffer {
        val legs = (line.points.size - 1).coerceAtLeast(0)
        val out = ByteBuffer.allocateDirect(legs * LEG_VERTICES * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        for (leg in 0 until legs) {
            val (from, to) = line.points[leg] to line.points[leg + 1]
            val way = (to - from).normalized ?: Point(1f, 0f, 0f)
            // Level and across the leg; any level way across an upright one.
            val across = Point(-way.z, 0f, way.x).normalized ?: Point(1f, 0f, 0f)
            val over = Point(
                across.y * way.z - across.z * way.y,
                across.z * way.x - across.x * way.z,
                across.x * way.y - across.y * way.x,
            )
            for (end in 0..1) for (side in listOf(-1f to -1f, 1f to -1f, 1f to 1f, -1f to 1f)) {
                val middle = if (end == 0) from - way * halfWidth else to + way * halfWidth
                val p = middle + across * (side.first * halfWidth) + over * (side.second * halfWidth)
                out.putFloat(p.x).putFloat(p.y).putFloat(p.z)
                putColour(out, rgb, 1f, 255)
            }
        }
        out.flip()
        return out
    }

    private val BOX = intArrayOf(
        0, 1, 2, 0, 2, 3, 4, 6, 5, 4, 7, 6,
        0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2, 2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0,
    )

    /** A ball around the origin, for the light that runs along the walk. */
    fun ball(radius: Float, rgb: Int, rings: Int = 8, sides: Int = 12): Pair<ByteBuffer, ByteBuffer> {
        val vertices = ByteBuffer.allocateDirect((rings + 1) * (sides + 1) * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        for (ring in 0..rings) for (side in 0..sides) {
            val (up, round) = Math.PI * ring / rings to 2 * Math.PI * side / sides
            vertices.putFloat((radius * sin(up) * cos(round)).toFloat())
                .putFloat((radius * cos(up)).toFloat())
                .putFloat((radius * sin(up) * sin(round)).toFloat())
            putColour(vertices, rgb, 1f, 255)
        }
        val indices = ByteBuffer.allocateDirect(rings * sides * 6 * 2).order(ByteOrder.nativeOrder())
        for (ring in 0 until rings) for (side in 0 until sides) {
            val a = ring * (sides + 1) + side
            val b = a + sides + 1
            for (index in intArrayOf(a, b, a + 1, a + 1, b, b + 1)) indices.putShort(index.toShort())
        }
        vertices.flip()
        indices.flip()
        return vertices to indices
    }

    // endregion
}
