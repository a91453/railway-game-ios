package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Decision 2376: the letters of the trains' lit destination signs, as
 * `Android/glyphs/pack_board_glyphs.py` packs iOS's at build time.
 */
internal object TrainBoardGlyphFile {
    const val ASSET = "glyphs/board_glyphs.bin"

    /** `"RGBG"` read as a little-endian `Int`. */
    private const val MAGIC = 0x47424752
    private const val VERSION = 1
    private const val HEADER = 12

    /** The letters, or `null` when [bytes] are not all of such a file. */
    fun decode(bytes: ByteArray): Map3DBoardGlyphs? {
        if (bytes.size < HEADER) return null
        val head = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        if (head.getInt(0) != MAGIC || head.getShort(4).toInt() != VERSION) return null
        val glyphs = head.getShort(6).toInt() and 0xFFFF
        // One cut short is not read, so a cut file has fewer than it says.
        val read = Map3DBoardGlyphs(bytes.copyOfRange(HEADER, bytes.size))
        return read.takeIf { glyphs > 0 && it.count == glyphs }
    }
}
