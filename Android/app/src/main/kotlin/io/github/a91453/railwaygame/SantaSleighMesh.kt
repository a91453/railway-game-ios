package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Decision 1973: the studio's reindeer sleigh (iOS `Map3DReindeer.Unit.sleigh`),
 * read from the bytes `Android/sleigh/pack_sleigh_mesh.py` packs at build time
 * into the vertices the 3D map draws: x ahead, y up, z to the right, metres.
 * The reindeer's nose and the sleigh's lantern glow at night by themselves.
 */
internal object SantaSleighMesh {
    const val ASSET = "sleigh/santa_sleigh.bin"

    /** iOS's `Map3DReindeer.sleighPalette`: fur, mane, legs, antler, dark, red, gold, white, skin, wood, coat, nose, lantern. */
    val PALETTE = intArrayOf(
        0x8A6A4F, 0xE3DCCB, 0x5A4E4A, 0x5A4E4A, 0x2B2F36, 0xC1272F, 0xF2C94C, 0xF7F7F4, 0xEAD9BF, 0x9A7657, 0x2F6DB5, 0xE0392C, 0xFFE2A6,
    )
    private const val FIRST_LAMP = 11

    /** `SURF_GLOWING` in `map3d_vertex.mat`. */
    private const val GLOWING = 4
    private const val VERTEX_BYTES = 36

    /** The mesh, or `null` when [bytes] are not one. */
    fun decode(bytes: ByteArray): PackedMesh3D? {
        val source = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        if (bytes.size < 4) return null
        val points = source.getShort(0).toInt() and 0xFFFF
        val from = 2 + 6 * points
        if (bytes.size < from + 2) return null
        val triangles = source.getShort(from).toInt() and 0xFFFF
        if (triangles == 0 || bytes.size != from + 2 + 7 * triangles) return null

        // The studio's x ahead, y left, z up turned to x ahead, y up, z right.
        val places = FloatArray(points * 3)
        for (point in 0 until points) {
            places[point * 3] = source.getShort(2 + point * 6) / 1_000f
            places[point * 3 + 1] = source.getShort(6 + point * 6) / 1_000f
            places[point * 3 + 2] = -source.getShort(4 + point * 6) / 1_000f
        }
        val vertices = ByteBuffer.allocateDirect(triangles * 3 * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        val indices = ByteBuffer.allocateDirect(triangles * 3 * 4).order(ByteOrder.nativeOrder())
        val low = FloatArray(3) { Float.POSITIVE_INFINITY }
        val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
        val corners = IntArray(3)
        var count = 0
        for (triangle in 0 until triangles) {
            val at = from + 2 + triangle * 7
            for (corner in 0..2) {
                corners[corner] = source.getShort(at + corner * 2).toInt() and 0xFFFF
                if (corners[corner] >= points) return null
            }
            val paint = bytes[at + 6].toInt() and 0xFF
            if (paint >= PALETTE.size) return null
            fun edge(corner: Int, axis: Int) = places[corners[corner] * 3 + axis] - places[corners[0] * 3 + axis]
            val nx = edge(1, 1) * edge(2, 2) - edge(1, 2) * edge(2, 1)
            val ny = edge(1, 2) * edge(2, 0) - edge(1, 0) * edge(2, 2)
            val nz = edge(1, 0) * edge(2, 1) - edge(1, 1) * edge(2, 0)
            val size = sqrt(nx * nx + ny * ny + nz * nz)
            if (!(size > 0f)) continue
            val tangent = tangent(nx / size, ny / size, nz / size)
            val colour = PALETTE[paint]
            for (corner in corners) {
                for (axis in 0..2) {
                    val place = places[corner * 3 + axis]
                    vertices.putFloat(place)
                    low[axis] = minOf(low[axis], place)
                    high[axis] = maxOf(high[axis], place)
                }
                tangent.forEach(vertices::putShort)
                vertices.putInt((colour shr 16 and 0xFF) or (colour and 0xFF00) or (colour and 0xFF shl 16) or (0xFF shl 24))
                vertices.putFloat(0f).putFloat(0f)
                vertices.putInt(if (paint >= FIRST_LAMP) GLOWING else 0)
                indices.putInt(count++)
            }
        }
        if (count == 0) return null
        vertices.flip()
        indices.flip()
        return PackedMesh3D("santa_sleigh", count, count, low[0], low[1], low[2], high[0], high[1], high[2], vertices, indices)
    }

    /** GameCoreC's `encodeTangentQuaternion` for a unit normal. */
    private fun tangent(x: Float, y: Float, z: Float): ShortArray {
        if (z <= -0.9999f) return shortArrayOf(Short.MAX_VALUE, 0, 0, 0)
        val scale = 1f / sqrt(2f * (1f + z))
        fun short(value: Float) = (value * 32_767f).roundToInt().coerceIn(-32_767, 32_767).toShort()
        return shortArrayOf(short(-y * scale), short(x * scale), 0, short((1f + z) * scale))
    }
}
