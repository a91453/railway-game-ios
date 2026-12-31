package io.github.a91453.railwaygame

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream

/**
 * Decision 2012: a PMTiles v3 archive (https://github.com/protomaps/PMTiles)
 * read tile by tile, as iOS's `PMTilesArchive` does; the 2D map's MapLibre
 * reads the same file by itself. [source] is usually a file mapped read-only
 * and is not changed. May be read from any thread. Pure Kotlin; throws
 * [BrokenTilesException] or another [java.io.IOException] for what it cannot read.
 */
class PmtilesArchive(source: ByteBuffer) {
    private val data: ByteBuffer = source.slice()
    private val rootOffset: Long
    private val rootLength: Long
    private val leafOffset: Long
    private val tileOffset: Long
    private val directoryCompression: Int
    private val tileCompression: Int
    val minimumZoom: Int
    val maximumZoom: Int

    init {
        val head = data.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        if (head.limit() < RegionalBasemapPackLocator.PMTILES_HEADER_BYTES) throw BrokenTilesException("too short")
        if (!MAGIC.indices.all { head.get(it) == MAGIC[it] } || head.get(MAGIC.size).toInt() != 3) {
            throw BrokenTilesException("not a PMTiles v3 archive")
        }
        rootOffset = head.getLong(8)
        rootLength = head.getLong(16)
        leafOffset = head.getLong(40)
        tileOffset = head.getLong(56)
        directoryCompression = head.get(97).toInt()
        tileCompression = head.get(98).toInt()
        minimumZoom = head.get(100).toInt()
        maximumZoom = head.get(101).toInt()
        if (minimumZoom < 0 || minimumZoom > maximumZoom || maximumZoom > 31) throw BrokenTilesException("zooms of no map")
        if (directoryCompression !in NONE..GZIP || tileCompression !in NONE..GZIP) throw BrokenTilesException("packed in another way")
    }

    /** Entry `i`: [runs]`[i]` tiles from [ids]`[i]` on share [lengths]`[i]` bytes at [offsets]`[i]`; a run of 0 is another directory. */
    private class Directory(val ids: LongArray, val runs: IntArray, val lengths: IntArray, val offsets: LongArray)

    /** The directories unpacked before, by where they lie: a tile is found through two or three. */
    private val directories = HashMap<Long, Directory>()

    /** The tile's bytes, unpacked; `null` when the archive has none there. [y] counts from the north. */
    fun tile(zoom: Int, x: Int, y: Int): ByteArray? {
        if (zoom !in minimumZoom..maximumZoom || x < 0 || y < 0 || x >= 1L shl zoom || y >= 1L shl zoom) return null
        val id = tileId(zoom, x, y)
        var directory = directory(rootOffset, rootLength)
        repeat(DEEPEST) {
            // The last entry that starts at the tile or before it.
            val found = directory.ids.binarySearch(id)
            val entry = if (found >= 0) found else -found - 2
            if (entry < 0) return null
            val run = directory.runs[entry]
            if (run > 0) {
                if (id - directory.ids[entry] >= run) return null
                return unpack(bytes(tileOffset, directory.offsets[entry], directory.lengths[entry].toLong()), tileCompression)
            }
            directory = directory(sum(leafOffset, directory.offsets[entry]), directory.lengths[entry].toLong())
        }
        return null
    }

    private fun directory(offset: Long, length: Long): Directory {
        synchronized(directories) { directories[offset] }?.let { return it }
        val read = readDirectory(unpack(bytes(0, offset, length), directoryCompression))
        synchronized(directories) {
            if (directories.size >= MOST_DIRECTORIES) directories.clear()
            directories[offset] = read
        }
        return read
    }

    private fun readDirectory(bytes: ByteArray): Directory {
        val reader = WireReader(bytes)
        val count = reader.count()
        if (count > bytes.size) throw BrokenTilesException("more entries than bytes")
        var last = 0L
        val ids = LongArray(count) {
            last = sum(last, reader.varint())
            last
        }
        val runs = IntArray(count) { reader.count() }
        val lengths = IntArray(count) { reader.count() }
        val offsets = LongArray(count)
        for (i in 0 until count) {
            val value = reader.varint()
            offsets[i] = when {
                value != 0L -> value - 1
                i > 0 -> sum(offsets[i - 1], lengths[i - 1].toLong())
                else -> throw BrokenTilesException("an entry after nothing")
            }
        }
        return Directory(ids, runs, lengths, offsets)
    }

    private fun sum(a: Long, b: Long): Long {
        if (a < 0 || b < 0 || a > Long.MAX_VALUE - b) throw BrokenTilesException("a place past every file")
        return a + b
    }

    private fun bytes(base: Long, offset: Long, length: Long): ByteArray {
        val start = sum(base, offset)
        if (sum(start, length) > data.limit()) throw BrokenTilesException("cut short")
        val from = data.duplicate()
        from.position(start.toInt())
        return ByteArray(length.toInt()).also { from.get(it) }
    }

    private fun unpack(bytes: ByteArray, compression: Int): ByteArray {
        if (compression == NONE) return bytes
        val out = ByteArrayOutputStream(bytes.size * 3)
        val buffer = ByteArray(1 shl 14)
        GZIPInputStream(ByteArrayInputStream(bytes), buffer.size).use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                out.write(buffer, 0, read)
                if (out.size() > MOST_UNPACKED) throw BrokenTilesException("too big")
            }
        }
        return out.toByteArray()
    }

    companion object {
        private val MAGIC = "PMTiles".toByteArray(Charsets.US_ASCII)
        private const val NONE = 1
        private const val GZIP = 2
        private const val DEEPEST = 4
        private const val MOST_DIRECTORIES = 256

        /** Far more than any tile is: past it the bytes are not a tile's. */
        private const val MOST_UNPACKED = 32 shl 20

        /** A tile's number along the Hilbert curve of its zoom, after every tile of the zooms before it (the specification's). */
        internal fun tileId(zoom: Int, x: Int, y: Int): Long {
            var column = x.toLong()
            var row = y.toLong()
            var distance = 0L
            var side = (1L shl zoom) shr 1
            while (side > 0) {
                val right = if (column and side != 0L) 1L else 0L
                val down = if (row and side != 0L) 1L else 0L
                distance += side * side * ((3 * right) xor down)
                if (down == 0L) {
                    if (right == 1L) {
                        column = side - 1 - column
                        row = side - 1 - row
                    }
                    val turned = column
                    column = row
                    row = turned
                }
                side = side shr 1
            }
            return ((1L shl (2 * zoom)) - 1) / 3 + distance
        }
    }
}
