package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Decision 2376: what a lit destination sign is drawn with, in the 3D map's own vertices
 * (`GameCoreNative.VERTEX_3D_BYTES`), all of it glowing. x to the reader's right, y up, z towards them.
 */
internal object TrainBoardMesh {
    /** Amber, as the platforms' boards (`#FFA000`), and the box behind the letters. */
    const val AMBER = 0xFFA000

    /** Decision 2387: a full-colour sign's white letters and face (iOS's `Map3DPalette.boardWhite`). */
    const val WHITE = 0xFFF6E8
    const val BOX = 0x141414

    /** The most rectangles a text's mesh has, 2 triangles each; one with more is shown in parts ([TrainBoardScript]). */
    const val MOST_RECTANGLES = 150

    /** [line]'s dots, one unit each, about the middle of its width and height, lit in [colour]. */
    fun letters(line: Map3DBoardGlyphs.Line, colour: Int = AMBER): PackedMesh3D {
        val writer = Writer(line.rectangles.size)
        val left = -line.width / 2f
        val top = Map3DBoardGlyphs.GRID / 2f
        for (r in line.rectangles) {
            val x = left + r.x
            val y = top - r.y
            writer.quad(
                colour, 0f, 0f, 1f,
                x, y - r.height, 0f, x + r.width, y - r.height, 0f, x + r.width, y, 0f, x, y, 0f,
            )
        }
        return writer.mesh("train_board_letters")
    }

    /** A box 1 by 1 by 1 whose lit face, in [colour], is at z 0 and whose dark sides go back into the car: no gap shows behind a sign on curved glass. */
    fun box(colour: Int = AMBER): PackedMesh3D {
        val writer = Writer(5)
        val h = 0.5f
        writer.quad(colour, 0f, 0f, 1f, -h, -h, 0f, h, -h, 0f, h, h, 0f, -h, h, 0f)
        writer.quad(BOX, 1f, 0f, 0f, h, -h, 0f, h, -h, -1f, h, h, -1f, h, h, 0f)
        writer.quad(BOX, -1f, 0f, 0f, -h, -h, -1f, -h, -h, 0f, -h, h, 0f, -h, h, -1f)
        writer.quad(BOX, 0f, 1f, 0f, -h, h, 0f, h, h, 0f, h, h, -1f, -h, h, -1f)
        writer.quad(BOX, 0f, -1f, 0f, -h, -h, -1f, h, -h, -1f, h, -h, 0f, -h, -h, 0f)
        return writer.mesh("train_board_box")
    }

    private class Writer(quads: Int) {
        private val vertices = ByteBuffer.allocateDirect(quads * 4 * Scene3DAsset.VERTEX_STRIDE_BYTES).order(ByteOrder.nativeOrder())
        private val indices = ByteBuffer.allocateDirect(quads * 6 * 4).order(ByteOrder.nativeOrder())
        private val low = FloatArray(3) { Float.POSITIVE_INFINITY }
        private val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
        private var count = 0

        /** Four [corners] (x, y, z each), anticlockwise as seen from where they face. */
        fun quad(colour: Int, nx: Float, ny: Float, nz: Float, vararg corners: Float) {
            val tangent = SantaSleighMesh.tangent(nx, ny, nz)
            for (corner in 0 until 4) {
                for (axis in 0..2) {
                    val place = corners[corner * 3 + axis]
                    vertices.putFloat(place)
                    low[axis] = minOf(low[axis], place)
                    high[axis] = maxOf(high[axis], place)
                }
                tangent.forEach(vertices::putShort)
                vertices.putInt((colour shr 16 and 0xFF) or (colour and 0xFF00) or (colour and 0xFF shl 16) or (0xFF shl 24))
                vertices.putFloat(0f).putFloat(0f)
                vertices.putInt(Map3DShaderContract.SURF_GLOWING)
            }
            for (corner in intArrayOf(0, 1, 2, 0, 2, 3)) indices.putInt(count + corner)
            count += 4
        }

        fun mesh(name: String): PackedMesh3D {
            vertices.flip()
            indices.flip()
            return PackedMesh3D(name, count, count / 4 * 6, low[0], low[1], low[2], high[0], high[1], high[2], vertices, indices)
        }
    }
}
