package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog

/**
 * Decision 1744: points the bundled 2D style (`assets/basemap/style-*.json`,
 * Taiwan's tiles) at a launch map's own, as iOS's `BaseMapStyle.style`
 * builds it for a pack:
 *
 * - `sources.openmaptiles.url` becomes the pack's base map;
 * - `sources.terrain.url` its hill shading, and `sources.terrain.attribution`
 *   that shading's source (decision 1762), or, for a pack without one, the
 *   terrain source and every layer drawing from it go (iOS draws no shading
 *   then);
 * - each installed prefecture part is a source of its own,
 *   `openmaptiles-1`, `openmaptiles-2`…, drawn by a copy of every
 *   `openmaptiles` layer (`<id>-1`…) right after it, so a part's water lies
 *   under every part's roads (iOS decision 991).
 *
 * Taiwan's sources, or a style that cannot be read, come back unchanged.
 * Plain Kotlin with its own small JSON reader and writer, so it runs in a JVM
 * test without Android's `org.json`.
 */
object TrainMapStyleRewriter {
    const val VECTOR_SOURCE = "openmaptiles"
    const val TERRAIN_SOURCE = "terrain"

    fun rewrite(styleJson: String, sources: ResolvedBasemapSources): String {
        if (sources.isBundledTaiwan) return styleJson
        val style = runCatching { StyleJson.parse(styleJson) }.getOrNull() as? MutableMap<*, *> ?: return styleJson
        @Suppress("UNCHECKED_CAST")
        val root = style as MutableMap<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val styleSources = root["sources"] as? MutableMap<String, Any?> ?: return styleJson
        @Suppress("UNCHECKED_CAST")
        val vector = styleSources[VECTOR_SOURCE] as? MutableMap<String, Any?> ?: return styleJson
        vector["url"] = sources.basemapUrl

        @Suppress("UNCHECKED_CAST")
        var layers = (root["layers"] as? List<Any?>)?.toMutableList() ?: mutableListOf()
        val terrainUrl = sources.terrainUrl
        @Suppress("UNCHECKED_CAST")
        val terrain = styleSources[TERRAIN_SOURCE] as? MutableMap<String, Any?>
        if (terrainUrl != null && terrain != null) {
            terrain["url"] = terrainUrl
            // Decision 1762: the shading's own source in MapLibre's attribution.
            terrain["attribution"] = DataSourceCreditsCatalog.terrainAttribution(sources.regionId)
        } else if (terrainUrl == null) {
            styleSources.remove(TERRAIN_SOURCE)
            layers = layers.filterNot { (it as? Map<*, *>)?.get("source") == TERRAIN_SOURCE }.toMutableList()
        }

        if (sources.partUrls.isNotEmpty()) {
            sources.partUrls.forEachIndexed { index, url ->
                val part = LinkedHashMap<String, Any?>(vector)
                part["url"] = url
                styleSources["$VECTOR_SOURCE-${index + 1}"] = part
            }
            layers = layers.flatMap { layer ->
                val map = layer as? Map<*, *>
                val id = map?.get("id") as? String
                if (map == null || id == null || map["source"] != VECTOR_SOURCE) {
                    listOf(layer)
                } else {
                    listOf(layer) + sources.partUrls.indices.map { index ->
                        @Suppress("UNCHECKED_CAST")
                        LinkedHashMap(map as Map<String, Any?>).apply {
                            put("id", "$id-${index + 1}")
                            put("source", "$VECTOR_SOURCE-${index + 1}")
                        }
                    }
                }
            }.toMutableList()
        }
        root["layers"] = layers
        return StyleJson.write(root)
    }
}

/** A JSON number kept as written, so a rewrite never changes a value's digits. */
@JvmInline
internal value class StyleJsonNumber(val text: String)

/**
 * Decision 1744: the least JSON reader and writer the style needs (the
 * telemetry's `MiniJson` refuses fractions and cannot write): objects
 * keep their keys' order (as [LinkedHashMap]), numbers their text
 * ([StyleJsonNumber]). Throws [IllegalArgumentException] for text that is not JSON.
 */
internal object StyleJson {
    fun parse(text: String): Any? {
        val reader = Reader(text)
        reader.skipSpace()
        val value = reader.value()
        reader.skipSpace()
        require(reader.atEnd) { "Trailing text at ${reader.position}" }
        return value
    }

    fun write(value: Any?): String = StringBuilder().also { write(value, it) }.toString()

    private fun write(value: Any?, out: StringBuilder) {
        when (value) {
            null -> out.append("null")
            is Boolean -> out.append(value)
            is StyleJsonNumber -> out.append(value.text)
            is Number -> out.append(value.toString())
            is String -> writeString(value, out)
            is Map<*, *> -> {
                out.append('{')
                var first = true
                for ((key, item) in value) {
                    if (!first) out.append(',')
                    first = false
                    writeString(key.toString(), out)
                    out.append(':')
                    write(item, out)
                }
                out.append('}')
            }
            is List<*> -> {
                out.append('[')
                value.forEachIndexed { index, item ->
                    if (index > 0) out.append(',')
                    write(item, out)
                }
                out.append(']')
            }
            else -> writeString(value.toString(), out)
        }
    }

    private fun writeString(text: String, out: StringBuilder) {
        out.append('"')
        for (ch in text) {
            when (ch) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (ch < ' ' || ch == '\u2028' || ch == '\u2029') {
                    out.append("\\u")
                    for (shift in intArrayOf(12, 8, 4, 0)) out.append("0123456789abcdef"[(ch.code shr shift) and 0xF])
                } else {
                    out.append(ch)
                }
            }
        }
        out.append('"')
    }

    private class Reader(val text: String) {
        var position = 0
        val atEnd: Boolean get() = position >= text.length

        fun skipSpace() {
            while (!atEnd && text[position] in " \t\r\n") position++
        }

        private fun fail(what: String): Nothing = throw IllegalArgumentException("$what at $position")

        fun value(): Any? {
            if (atEnd) fail("Unexpected end")
            return when (val ch = text[position]) {
                '{' -> obj()
                '[' -> array()
                '"' -> string()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> if (ch == '-' || ch in '0'..'9') number() else fail("Unexpected '$ch'")
            }
        }

        private fun literal(word: String, result: Any?): Any? {
            if (!text.startsWith(word, position)) fail("Expected $word")
            position += word.length
            return result
        }

        private fun obj(): MutableMap<String, Any?> {
            position++
            val result = LinkedHashMap<String, Any?>()
            skipSpace()
            if (!atEnd && text[position] == '}') {
                position++
                return result
            }
            while (true) {
                skipSpace()
                if (atEnd || text[position] != '"') fail("Expected a key")
                val key = string()
                skipSpace()
                if (atEnd || text[position] != ':') fail("Expected ':'")
                position++
                skipSpace()
                result[key] = value()
                skipSpace()
                if (atEnd) fail("Unclosed object")
                when (text[position++]) {
                    ',' -> continue
                    '}' -> return result
                    else -> fail("Expected ',' or '}'")
                }
            }
        }

        private fun array(): MutableList<Any?> {
            position++
            val result = ArrayList<Any?>()
            skipSpace()
            if (!atEnd && text[position] == ']') {
                position++
                return result
            }
            while (true) {
                skipSpace()
                result.add(value())
                skipSpace()
                if (atEnd) fail("Unclosed array")
                when (text[position++]) {
                    ',' -> continue
                    ']' -> return result
                    else -> fail("Expected ',' or ']'")
                }
            }
        }

        private fun string(): String {
            position++
            val out = StringBuilder()
            while (true) {
                if (atEnd) fail("Unclosed string")
                val ch = text[position++]
                when {
                    ch == '"' -> return out.toString()
                    ch == '\\' -> {
                        if (atEnd) fail("Unclosed escape")
                        when (val escaped = text[position++]) {
                            '"', '\\', '/' -> out.append(escaped)
                            'b' -> out.append('\b')
                            'f' -> out.append('\u000C')
                            'n' -> out.append('\n')
                            'r' -> out.append('\r')
                            't' -> out.append('\t')
                            'u' -> {
                                if (position + 4 > text.length) fail("Short \\u escape")
                                val code = text.substring(position, position + 4).toIntOrNull(16) ?: fail("Bad \\u escape")
                                out.append(code.toChar())
                                position += 4
                            }
                            else -> fail("Bad escape")
                        }
                    }
                    ch < ' ' -> fail("Control character in string")
                    else -> out.append(ch)
                }
            }
        }

        private fun number(): StyleJsonNumber {
            val start = position
            if (text[position] == '-') position++
            if (atEnd || text[position] !in '0'..'9') fail("Bad number")
            while (!atEnd && text[position] in "0123456789.eE+-") position++
            val raw = text.substring(start, position)
            if (raw.toDoubleOrNull() == null) fail("Bad number")
            return StyleJsonNumber(raw)
        }
    }
}
