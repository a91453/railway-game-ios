package io.github.a91453.railwaygame

import java.io.IOException

// Decision 2012: a Mapbox Vector Tile 2.1 (https://github.com/mapbox/vector-tile-spec),
// read as iOS's `VectorTile` does: the least of protocol buffers a tile uses,
// and of its layers only those asked for. Pure Kotlin.

/** Tiles that cannot be read: not an archive, cut short, damaged, or packed in a way not known here. */
class BrokenTilesException(message: String) : IOException(message)

/** The layers of a tile by their names. */
class VectorTile private constructor(val layers: Map<String, Layer>) {
    enum class Kind { UNKNOWN, POINT, LINE, POLYGON }

    /** [extent] is how many units a side of the tile has. */
    class Layer(val name: String, val extent: Int, val features: List<Feature>)

    class Feature(
        val kind: Kind,
        /** Each a String, a Double or a Boolean. */
        private val properties: Map<String, Any>,
        /** A point's, a line's or a ring's points as x, y pairs; a ring's first is not repeated. */
        val parts: List<IntArray>,
    ) {
        fun string(key: String): String? = properties[key] as? String

        fun number(key: String): Double? = properties[key] as? Double
    }

    companion object {
        /** The layers of [bytes] named in [wanted]; throws [BrokenTilesException] for what is not a tile. */
        fun read(bytes: ByteArray, wanted: Set<String>): VectorTile {
            val layers = LinkedHashMap<String, Layer>()
            val reader = WireReader(bytes)
            while (!reader.isAtEnd) {
                val key = reader.count()
                if (key == LAYER) layer(reader.field(), wanted)?.let { layers[it.name] = it } else reader.skip(key and 7)
            }
            return VectorTile(layers)
        }

        private const val LAYER = 3 shl 3 or 2

        private fun layer(reader: WireReader, wanted: Set<String>): Layer? {
            var name = ""
            var extent = 4096
            val features = ArrayList<WireReader>()
            val keys = ArrayList<String>()
            val values = ArrayList<Any>()
            while (!reader.isAtEnd) {
                when (val key = reader.count()) {
                    1 shl 3 or 2 -> {
                        name = reader.field().text()
                        if (name !in wanted) return null
                    }
                    2 shl 3 or 2 -> features.add(reader.field())
                    3 shl 3 or 2 -> keys.add(reader.field().text())
                    4 shl 3 or 2 -> values.add(value(reader.field()))
                    5 shl 3 -> extent = reader.count()
                    else -> reader.skip(key and 7)
                }
            }
            if (name !in wanted) return null
            return Layer(name, extent, features.map { feature(it, keys, values) })
        }

        private fun value(reader: WireReader): Any {
            var value: Any = ""
            while (!reader.isAtEnd) {
                when (val key = reader.count()) {
                    1 shl 3 or 2 -> value = reader.field().text()
                    2 shl 3 or 5 -> value = Float.fromBits(reader.fixed(4).toInt()).toDouble()
                    3 shl 3 or 1 -> value = Double.fromBits(reader.fixed(8))
                    4 shl 3, 5 shl 3 -> value = reader.varint().toDouble()
                    6 shl 3 -> value = reader.varint().let { (it ushr 1) xor -(it and 1) }.toDouble()
                    7 shl 3 -> value = reader.varint() != 0L
                    else -> reader.skip(key and 7)
                }
            }
            return value
        }

        private fun feature(reader: WireReader, keys: List<String>, values: List<Any>): Feature {
            val properties = HashMap<String, Any>()
            var kind = Kind.UNKNOWN
            var parts = emptyList<IntArray>()
            while (!reader.isAtEnd) {
                when (val key = reader.count()) {
                    2 shl 3 or 2 -> {
                        val tags = reader.field()
                        while (!tags.isAtEnd) {
                            val name = keys.getOrNull(tags.count())
                            val value = if (tags.isAtEnd) null else values.getOrNull(tags.count())
                            if (name == null || value == null) throw BrokenTilesException("a tag of nothing")
                            properties[name] = value
                        }
                    }
                    3 shl 3 -> kind = Kind.entries.getOrElse(reader.count()) { Kind.UNKNOWN }
                    4 shl 3 or 2 -> parts = parts(reader.field())
                    else -> reader.skip(key and 7)
                }
            }
            return Feature(kind, properties, parts)
        }

        private fun parts(commands: WireReader): List<IntArray> {
            val parts = ArrayList<IntArray>()
            var part = IntArray(16)
            var used = 0
            var x = 0
            var y = 0
            fun end() {
                if (used > 0) parts.add(part.copyOf(used))
                used = 0
            }
            fun delta(): Int = commands.varint().toInt().let { (it ushr 1) xor -(it and 1) }
            while (!commands.isAtEnd) {
                val command = commands.varint().toInt()
                val count = command ushr 3
                when (command and 7) {
                    MOVE_TO, LINE_TO -> {
                        if (command and 7 == MOVE_TO) end()
                        // A count too big runs out of bytes: every point is read, none made up.
                        repeat(count) {
                            x += delta()
                            y += delta()
                            if (used == part.size) part = part.copyOf(used * 2)
                            part[used] = x
                            part[used + 1] = y
                            used += 2
                        }
                    }
                    CLOSE_PATH -> end()
                    else -> throw BrokenTilesException("a command of no kind")
                }
            }
            end()
            return parts
        }

        private const val MOVE_TO = 1
        private const val LINE_TO = 2
        private const val CLOSE_PATH = 7
    }
}

/** Protocol buffers' wire format in [bytes] from [at] to [end], as much of it as tiles use. */
internal class WireReader(private val bytes: ByteArray, private var at: Int = 0, private val end: Int = bytes.size) {
    val isAtEnd: Boolean get() = at >= end

    fun varint(): Long {
        var value = 0L
        var shift = 0
        while (at < end && shift < 64) {
            val byte = bytes[at++].toInt()
            value = value or ((byte and 0x7F).toLong() shl shift)
            if (byte >= 0) return value
            shift += 7
        }
        throw BrokenTilesException("a number cut short")
    }

    /** A number of things, a length or a key: never below 0. */
    fun count(): Int {
        val value = varint()
        if (value !in 0..Int.MAX_VALUE) throw BrokenTilesException("a count too big")
        return value.toInt()
    }

    fun field(): WireReader {
        val length = count()
        if (length > end - at) throw BrokenTilesException("a field cut short")
        at += length
        return WireReader(bytes, at - length, at)
    }

    /** All that is left, as text. */
    fun text(): String = String(bytes, at, end - at, Charsets.UTF_8).also { at = end }

    /** The next [size] bytes, the least first. */
    fun fixed(size: Int): Long {
        if (size > end - at) throw BrokenTilesException("a number cut short")
        var value = 0L
        for (i in 0 until size) value = value or ((bytes[at + i].toLong() and 0xFF) shl (8 * i))
        at += size
        return value
    }

    fun skip(wire: Int) {
        when (wire) {
            0 -> varint()
            1 -> fixed(8)
            2 -> field()
            5 -> fixed(4)
            else -> throw BrokenTilesException("a field of no kind")
        }
    }
}
