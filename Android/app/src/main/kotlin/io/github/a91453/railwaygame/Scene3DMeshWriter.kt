package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Decision 2403: a mesh in the 3D map's own vertices (`RGVertex3D`, 36 bytes), in buffers that
 * grow, for what is added to GameCoreC's land on this side.
 */
internal class Scene3DMeshWriter {
    var vertexCount = 0
        private set
    var indexCount = 0
        private set
    private var vertices = direct(1_024 * STRIDE)
    private var indices = direct(1_536 * Int.SIZE_BYTES)
    private val low = FloatArray(3) { Float.POSITIVE_INFINITY }
    private val high = FloatArray(3) { Float.NEGATIVE_INFINITY }

    /** One corner; [colour] red in its lowest byte, as the vertices have it. Its number. */
    fun vertex(x: Float, y: Float, z: Float, tangent: ShortArray, colour: Int, u: Float, v: Float, meta: Int): Int {
        if (vertices.remaining() < STRIDE) vertices = grown(vertices)
        vertices.putFloat(x).putFloat(y).putFloat(z)
        for (part in tangent) vertices.putShort(part)
        vertices.putInt(colour).putFloat(u).putFloat(v).putInt(meta)
        low[0] = minOf(low[0], x)
        low[1] = minOf(low[1], y)
        low[2] = minOf(low[2], z)
        high[0] = maxOf(high[0], x)
        high[1] = maxOf(high[1], y)
        high[2] = maxOf(high[2], z)
        vertexCount += 1
        return vertexCount - 1
    }

    fun triangle(a: Int, b: Int, c: Int) {
        if (indices.remaining() < 3 * Int.SIZE_BYTES) indices = grown(indices)
        indices.putInt(a).putInt(b).putInt(c)
        indexCount += 3
    }

    /**
     * A square whose front is the side [facing] points to, whichever way its corners go round;
     * none for one with no area. [from] and [to]: `u` of its first two corners and its last two.
     */
    fun quad(a: Point, b: Point, c: Point, d: Point, facing: Point, colour: Int, surface: Int, beat: Int = 0, from: Float = 0f, to: Float = 0f) {
        val normal = (c - a).cross(d - b).normalized ?: return
        val turned = normal.dot(facing) < 0f
        val n = if (turned) -normal else normal
        val tangent = SantaSleighMesh.tangent(n.x, n.y, n.z)
        val meta = surface or (beat shl 16)
        val first = vertexCount
        vertex(a.x, a.y, a.z, tangent, colour, from, a.y, meta)
        vertex(b.x, b.y, b.z, tangent, colour, from, b.y, meta)
        vertex(c.x, c.y, c.z, tangent, colour, to, c.y, meta)
        vertex(d.x, d.y, d.z, tangent, colour, to, d.y, meta)
        if (turned) {
            triangle(first, first + 2, first + 1)
            triangle(first, first + 3, first + 2)
        } else {
            triangle(first, first + 1, first + 2)
            triangle(first, first + 2, first + 3)
        }
    }

    /** `null` for one with nothing in it. */
    fun mesh(name: String): PackedMesh3D? {
        if (indexCount == 0) return null
        val shown = vertices.duplicate().order(ByteOrder.nativeOrder()).apply { flip() }
        val order = indices.duplicate().order(ByteOrder.nativeOrder()).apply { flip() }
        return PackedMesh3D(name, vertexCount, indexCount, low[0], low[1], low[2], high[0], high[1], high[2], shown, order)
    }

    companion object {
        const val STRIDE = Scene3DAsset.VERTEX_STRIDE_BYTES

        /** `RGVertexSurface`: concrete, and what is lit at night as tracks are. */
        const val SURF_PLAIN = 0
        const val SURF_ROAD = 2
        const val SURF_NIGHT_LIT = 3
        const val SURF_CONCRETE = 14

        /** 0xRRGGBB as the vertices have it, opaque. */
        fun colour(hex: Int): Int = (hex shr 16 and 0xFF) or (hex and 0xFF00) or (hex and 0xFF shl 16) or (0xFF shl 24)

        private fun direct(bytes: Int): ByteBuffer = ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder())

        private fun grown(full: ByteBuffer): ByteBuffer {
            full.flip()
            return direct(full.capacity() * 2).put(full)
        }
    }
}
