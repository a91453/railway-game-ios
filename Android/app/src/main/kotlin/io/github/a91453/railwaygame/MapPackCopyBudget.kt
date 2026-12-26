package io.github.a91453.railwaygame

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale
import java.util.UUID

// Decision 2108: Android 1:1 pure-Kotlin port of iOS `MapPackCopyBudget.swift`
// (Decision 1812 F4/F5 and Decision 1828 L3-01/L3-06/L3-08) plus the manifest
// byte-size helpers (`listedFileSizes`, `baseBytes`, `partBytes`) tested with
// it. Pure Kotlin: zero Android/Compose imports, zero external JSON library.

/** Persistence seam for [MapPackCopyBudget] (mirrors iOS `UserDefaults` storage). */
internal interface MapPackCopyBudgetStore {
    fun load(key: String): String?
    fun save(key: String, value: String)
}

/** In-memory store for JVM tests and ephemeral sessions. */
internal class InMemoryMapPackCopyBudgetStore : MapPackCopyBudgetStore {
    private val values = LinkedHashMap<String, String>()

    override fun load(key: String): String? = values[key]

    override fun save(key: String, value: String) {
        values[key] = value
    }
}

/**
 * Daily byte budget and safe-copy contract for map pack local copies
 * (Android 1:1 port of iOS Decision 1812 F4/F5 and Decision 1828).
 *
 * - Per-pack daily cap: [PER_PACK_MULTIPLIER] (`2×`) the pack's listed manifest
 *   byte size (when known).
 * - App-wide daily cap: [APP_WIDE_DAILY_LIMIT_BYTES] (800 MB; 450 MB before decision 2266).
 * - Resets automatically whenever the UTC calendar day advances.
 */
internal class MapPackCopyBudget(
    dayKey: String = "",
    appWideBytes: Long = 0L,
    bytesByPack: Map<String, Long> = emptyMap(),
) {
    /** Decision 1828 (L3-06): what to do with a copy the app already holds. */
    enum class HeldCopy(val rawValue: String) {
        /** Read it as it is. */
        REUSE("reuse"),

        /** Same size from another (or unknown) version: compare bytes once. */
        COMPARE_CONTENTS("compareContents"),

        /** Copy the file afresh. */
        REPLACE("replace"),
    }

    /** `"YYYY-MM-DD"` key for the day the current counters belong to. */
    var dayKey: String = dayKey
        private set

    /** Total bytes written across all packs during [dayKey]. */
    var appWideBytes: Long = appWideBytes
        private set

    private val _bytesByPack: LinkedHashMap<String, Long> = LinkedHashMap(bytesByPack)

    /** Bytes written per pack folder (`fukuoka`, `fukuoka-saga`, etc.) during [dayKey]. */
    val bytesByPack: Map<String, Long>
        get() = LinkedHashMap(_bytesByPack)

    /** Resets daily counters whenever [now] falls on a different calendar day than [dayKey]. */
    fun resetIfNewDay(now: Instant, zone: ZoneId = UTC_ZONE) {
        val today = dayKey(now, zone)
        if (dayKey != today) {
            dayKey = today
            appWideBytes = 0L
            _bytesByPack.clear()
        }
    }

    /**
     * Whether writing [bytes] for [pack] (whose manifest lists [manifestBytes])
     * stays within both the per-pack cap (`2 × manifestBytes`) and the app-wide
     * daily cap (`800 MB`). Automatically resets on a new day.
     */
    fun canWrite(
        bytes: Long,
        pack: String,
        manifestBytes: Long,
        now: Instant,
        zone: ZoneId = UTC_ZONE,
    ): Boolean {
        resetIfNewDay(now, zone)
        if (bytes < 0L) return false
        if (bytes == 0L) return true
        val nextAppWide = addCheckingOverflow(appWideBytes, bytes) ?: return false
        if (nextAppWide > APP_WIDE_DAILY_LIMIT_BYTES) return false
        if (manifestBytes > 0L) {
            val currentPack = _bytesByPack[pack] ?: 0L
            val nextPack = addCheckingOverflow(currentPack, bytes) ?: return false
            if (nextPack > perPackLimit(manifestBytes)) return false
        }
        return true
    }

    /** Records [bytes] written for [pack] during [now]'s calendar day. */
    fun recordWrite(
        bytes: Long,
        pack: String,
        now: Instant,
        zone: ZoneId = UTC_ZONE,
    ) {
        resetIfNewDay(now, zone)
        if (bytes <= 0L) return
        appWideBytes = addCheckingOverflow(appWideBytes, bytes) ?: Long.MAX_VALUE
        val currentPack = _bytesByPack[pack] ?: 0L
        _bytesByPack[pack] = addCheckingOverflow(currentPack, bytes) ?: Long.MAX_VALUE
    }

    /** Bytes recorded so far today for [pack] (`0` if [now] is a new day). */
    fun bytesWritten(pack: String, now: Instant, zone: ZoneId = UTC_ZONE): Long {
        if (dayKey != dayKey(now, zone)) return 0L
        return _bytesByPack[pack] ?: 0L
    }

    /**
     * Whether [pack] has already reached either its per-pack daily cap or the
     * app-wide daily cap as of [now].
     */
    fun isExhausted(
        pack: String,
        manifestBytes: Long,
        now: Instant,
        zone: ZoneId = UTC_ZONE,
    ): Boolean {
        if (dayKey != dayKey(now, zone)) return false
        if (appWideBytes >= APP_WIDE_DAILY_LIMIT_BYTES) return true
        if (manifestBytes > 0L && (_bytesByPack[pack] ?: 0L) >= perPackLimit(manifestBytes)) {
            return true
        }
        return false
    }

    /** Encodes this daily ledger as JSON matching iOS `Codable` field names. */
    fun encodeJson(): String {
        val sb = StringBuilder()
        sb.append("{\"dayKey\":")
        appendJsonString(sb, dayKey)
        sb.append(",\"appWideBytes\":")
        sb.append(appWideBytes)
        sb.append(",\"bytesByPack\":{")
        val sortedKeys = _bytesByPack.keys.sorted()
        sortedKeys.forEachIndexed { index, key ->
            if (index > 0) sb.append(',')
            appendJsonString(sb, key)
            sb.append(':')
            sb.append(_bytesByPack.getValue(key))
        }
        sb.append("}}")
        return sb.toString()
    }

    /** Persists the daily copy ledger to [store] under [DEFAULTS_KEY]. */
    fun save(store: MapPackCopyBudgetStore) {
        store.save(DEFAULTS_KEY, encodeJson())
    }

    fun copy(): MapPackCopyBudget = MapPackCopyBudget(
        dayKey = dayKey,
        appWideBytes = appWideBytes,
        bytesByPack = LinkedHashMap(_bytesByPack),
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is MapPackCopyBudget) return false
        return dayKey == other.dayKey &&
            appWideBytes == other.appWideBytes &&
            _bytesByPack == other._bytesByPack
    }

    override fun hashCode(): Int {
        var result = dayKey.hashCode()
        result = 31 * result + appWideBytes.hashCode()
        result = 31 * result + _bytesByPack.hashCode()
        return result
    }

    override fun toString(): String =
        "MapPackCopyBudget(dayKey=$dayKey, appWideBytes=$appWideBytes, bytesByPack=$_bytesByPack)"

    companion object {
        /** Per-pack daily multiplier over the pack's listed manifest bytes. */
        const val PER_PACK_MULTIPLIER: Long = 2L

        /** App-wide daily copy ceiling across all map packs (800 MB); decision 2266: every shipped pack in one day is some 600 MB. */
        const val APP_WIDE_DAILY_LIMIT_BYTES: Long = 800_000_000L

        /** Retention window before pruning unused copy folders (24 hours). */
        const val UNUSED_COPY_RETENTION_SECONDS: Long = 86_400L

        /** Persistence key storing the JSON-encoded daily copy ledger. */
        const val DEFAULTS_KEY: String = "mapPacks.copyBudget.v1"

        /** UTC zone used for deterministic daily rollovers. */
        val UTC_ZONE: ZoneId = ZoneOffset.UTC

        /** Formats [date] into a `"YYYY-MM-DD"` calendar day key. */
        fun dayKey(date: Instant, zone: ZoneId = UTC_ZONE): String {
            val zoned = date.atZone(zone)
            return String.format(Locale.ROOT, "%04d-%02d-%02d", zoned.year, zoned.monthValue, zoned.dayOfMonth)
        }

        /**
         * Daily byte cap for a single pack whose manifest lists [manifestBytes].
         * When `manifestBytes <= 0` or multiplication overflows, falls back to
         * [APP_WIDE_DAILY_LIMIT_BYTES].
         */
        fun perPackLimit(manifestBytes: Long): Long {
            if (manifestBytes <= 0L) return APP_WIDE_DAILY_LIMIT_BYTES
            return if (manifestBytes > Long.MAX_VALUE / PER_PACK_MULTIPLIER) {
                APP_WIDE_DAILY_LIMIT_BYTES
            } else {
                manifestBytes * PER_PACK_MULTIPLIER
            }
        }

        /**
         * Decision 1812 (F5): whether an unused copy folder last touched at
         * [modifiedAt] is old enough (`>= 24 hours`) to be pruned.
         */
        fun shouldPruneUnusedCopy(modifiedAt: Instant?, now: Instant): Boolean {
            if (modifiedAt == null) return true
            return Duration.between(modifiedAt, now) >= Duration.ofSeconds(UNUSED_COPY_RETENTION_SECONDS)
        }

        /**
         * Decision 1828 (L3-06): whether a held copy of [heldBytes] from
         * [heldVersion] stands for the source of [sourceBytes] in [currentVersion].
         */
        fun heldCopy(
            heldBytes: Long?,
            sourceBytes: Long?,
            heldVersion: Int?,
            currentVersion: Int?,
        ): HeldCopy {
            if (heldBytes == null || sourceBytes == null || sourceBytes <= 0L || heldBytes != sourceBytes) {
                return HeldCopy.REPLACE
            }
            if (currentVersion == null || heldVersion == currentVersion) {
                return HeldCopy.REUSE
            }
            return HeldCopy.COMPARE_CONTENTS
        }

        /**
         * Decision 1828 (L3-06): whether [writtenBytes] are the whole of a
         * source of [sourceBytes] (`null`: source size unknown).
         */
        fun isWholeCopy(writtenBytes: Long, sourceBytes: Long?): Boolean {
            if (sourceBytes == null) return true
            return writtenBytes == sourceBytes
        }

        /**
         * Decision 1828 (L3-01): bytes committed when replacing the held copy
         * of [name]: its own [bytes] plus every other file in the same pack
         * folder not already held at its [listed] size.
         */
        fun bytesToUpdate(
            name: String,
            bytes: Long,
            listed: Map<String, Long>,
            heldBytes: (String) -> Long?,
        ): Long {
            fun folder(entry: String): String = if ('/' in entry) entry.substringBefore('/') else ""
            val own = folder(name)
            var sum = bytes
            for ((key, value) in listed) {
                if (key != name && folder(key) == own && heldBytes(key) != value) {
                    sum += value
                }
            }
            return sum
        }

        /** Decision 1828 (L3-06): staging filename scoped to [run]. */
        fun stagingName(run: String): String =
            "staging-$run-${UUID.randomUUID().toString().uppercase(Locale.ROOT)}"

        /** Decision 1828 (L3-06): staging files left behind by earlier launches. */
        fun leftoverStagings(names: List<String>, run: String): List<String> =
            names.filter { it.startsWith("staging-") && !it.startsWith("staging-$run-") }

        /** Decision 2266: player-facing Settings note when today's copy budget holds no more. */
        fun dailyCopyLimitNote(language: AdvisorLanguage): String = language.pick(
            english = "Daily map copy limit reached. Remaining updates will resume tomorrow.",
            chinese = "今日地圖複製額度已達上限，剩餘更新請明天再試。",
            japanese = "本日の地図データのコピー上限に達しました。残りの更新は明日再開します。",
        )

        /** Decision 1828 (L3-08): player-facing Settings note when a pack was fetched whole as often as a day allows. */
        fun exhaustedNote(language: AdvisorLanguage): String = language.pick(
            english = "Too many map retries today. Copy paused until tomorrow.",
            chinese = "今天已重試多次，暫停複製地圖資料。請明天再試。",
            japanese = "本日の地図データの再試行上限に達したため、コピーを一時停止しています。明日もう一度お試しください。",
        )

        /** Decodes a persisted JSON ledger, or `null` if malformed. */
        fun decodeJson(json: String?): MapPackCopyBudget? {
            if (json.isNullOrBlank()) return null
            val root = MinimalJsonReader(json).parseRoot() as? Map<*, *> ?: return null
            val dayKey = root["dayKey"] as? String ?: return null
            val appWideBytes = root["appWideBytes"] as? Long ?: return null
            val rawMap = root["bytesByPack"] as? Map<*, *> ?: return null
            val bytesByPack = LinkedHashMap<String, Long>(rawMap.size)
            for ((k, v) in rawMap) {
                val packKey = k as? String ?: return null
                val packBytes = v as? Long ?: return null
                bytesByPack[packKey] = packBytes
            }
            return MapPackCopyBudget(dayKey = dayKey, appWideBytes = appWideBytes, bytesByPack = bytesByPack)
        }

        /** Loads the persisted daily copy ledger from [store], defaulting to an empty ledger. */
        fun load(store: MapPackCopyBudgetStore): MapPackCopyBudget =
            decodeJson(store.load(DEFAULTS_KEY)) ?: MapPackCopyBudget()

        /**
         * Mirrors iOS `MapPackDownloads.listedFileSizes(in:)`: expected byte
         * sizes from `pack.json`'s `files` table, or empty if unreadable.
         */
        fun listedFileSizes(manifestJson: String): Map<String, Long> {
            val root = MinimalJsonReader(manifestJson).parseRoot() as? Map<*, *> ?: return emptyMap()
            if (root["id"] !is String) return emptyMap()
            val files = root["files"] as? Map<*, *> ?: return emptyMap()
            val out = LinkedHashMap<String, Long>(files.size)
            for ((name, rawEntry) in files) {
                val fileName = name as? String ?: return emptyMap()
                val entry = rawEntry as? Map<*, *> ?: return emptyMap()
                val bytes = entry["bytes"] as? Long ?: return emptyMap()
                out[fileName] = bytes
            }
            return out
        }

        /** Mirrors iOS `MapPackDownloads.baseBytes(listedIn:)`: total listed bytes of base files (no `/`). */
        fun baseBytes(manifestJson: String): Long =
            listedFileSizes(manifestJson).entries.fold(0L) { sum, (name, bytes) ->
                if ('/' in name) sum else sum + bytes
            }

        /** Mirrors iOS `MapPackDownloads.partBytes(_:listedIn:)`: total listed bytes of part [folder]. */
        fun partBytes(folder: String, manifestJson: String): Long {
            val prefix = "$folder/"
            return listedFileSizes(manifestJson).entries.fold(0L) { sum, (name, bytes) ->
                if (name.startsWith(prefix)) sum + bytes else sum
            }
        }

        private fun addCheckingOverflow(a: Long, b: Long): Long? {
            val result = a + b
            return if (((a xor result) and (b xor result)) < 0L) null else result
        }

        private fun appendJsonString(sb: StringBuilder, text: String) {
            sb.append('"')
            for (ch in text) {
                when (ch) {
                    '"' -> sb.append("\\\"")
                    '\\' -> sb.append("\\\\")
                    '\b' -> sb.append("\\b")
                    '\u000C' -> sb.append("\\f")
                    '\n' -> sb.append("\\n")
                    '\r' -> sb.append("\\r")
                    '\t' -> sb.append("\\t")
                    else -> if (ch.code < 0x20) {
                        sb.append(String.format(Locale.ROOT, "\\u%04x", ch.code))
                    } else {
                        sb.append(ch)
                    }
                }
            }
            sb.append('"')
        }
    }
}

/**
 * Self-contained RFC 8259 JSON parser returning `Map<String, Any?>`,
 * `List<Any?>`, `String`, `Long`, `Double`, `Boolean`, or `null`.
 * Avoids Android's `org.json` stub in pure JVM unit tests.
 */
private class MinimalJsonReader(private val text: String) {
    private var pos = 0

    fun parseRoot(): Any? {
        return try {
            skipWhitespace()
            val value = parseValue()
            skipWhitespace()
            if (pos != text.length) null else value
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private fun parseValue(): Any? {
        skipWhitespace()
        if (pos >= text.length) throw IllegalArgumentException("EOF")
        return when (text[pos]) {
            '{' -> parseObject()
            '[' -> parseArray()
            '"' -> parseString()
            't' -> parseLiteral("true", true)
            'f' -> parseLiteral("false", false)
            'n' -> parseLiteral("null", null)
            '-', in '0'..'9' -> parseNumber()
            else -> throw IllegalArgumentException("Unexpected char at $pos")
        }
    }

    private fun parseObject(): Map<String, Any?> {
        pos++ // '{'
        skipWhitespace()
        val map = LinkedHashMap<String, Any?>()
        if (pos < text.length && text[pos] == '}') {
            pos++
            return map
        }
        while (true) {
            skipWhitespace()
            if (pos >= text.length || text[pos] != '"') throw IllegalArgumentException("Expected key")
            val key = parseString()
            skipWhitespace()
            if (pos >= text.length || text[pos] != ':') throw IllegalArgumentException("Expected ':'")
            pos++
            map[key] = parseValue()
            skipWhitespace()
            if (pos >= text.length) throw IllegalArgumentException("Unterminated object")
            when (text[pos]) {
                ',' -> pos++
                '}' -> {
                    pos++
                    return map
                }
                else -> throw IllegalArgumentException("Expected ',' or '}'")
            }
        }
    }

    private fun parseArray(): List<Any?> {
        pos++ // '['
        skipWhitespace()
        val list = ArrayList<Any?>()
        if (pos < text.length && text[pos] == ']') {
            pos++
            return list
        }
        while (true) {
            list.add(parseValue())
            skipWhitespace()
            if (pos >= text.length) throw IllegalArgumentException("Unterminated array")
            when (text[pos]) {
                ',' -> pos++
                ']' -> {
                    pos++
                    return list
                }
                else -> throw IllegalArgumentException("Expected ',' or ']'")
            }
        }
    }

    private fun parseString(): String {
        pos++ // '"'
        val sb = StringBuilder()
        while (pos < text.length) {
            val ch = text[pos++]
            when (ch) {
                '"' -> return sb.toString()
                '\\' -> {
                    if (pos >= text.length) throw IllegalArgumentException("Unterminated escape")
                    when (val esc = text[pos++]) {
                        '"', '\\', '/' -> sb.append(esc)
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000C')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> {
                            if (pos + 4 > text.length) throw IllegalArgumentException("Short unicode escape")
                            val code = text.substring(pos, pos + 4).toIntOrNull(16)
                                ?: throw IllegalArgumentException("Invalid unicode escape")
                            sb.append(code.toChar())
                            pos += 4
                        }
                        else -> throw IllegalArgumentException("Unknown escape")
                    }
                }
                else -> if (ch.code < 0x20) throw IllegalArgumentException("Control char") else sb.append(ch)
            }
        }
        throw IllegalArgumentException("Unterminated string")
    }

    private fun parseLiteral(literal: String, value: Any?): Any? {
        if (!text.startsWith(literal, pos)) throw IllegalArgumentException("Expected $literal")
        pos += literal.length
        return value
    }

    private fun parseNumber(): Number {
        val start = pos
        if (text[pos] == '-') pos++
        if (pos >= text.length) throw IllegalArgumentException("Empty number")
        if (text[pos] == '0') {
            pos++
        } else if (text[pos] in '1'..'9') {
            while (pos < text.length && text[pos] in '0'..'9') pos++
        } else {
            throw IllegalArgumentException("Invalid number")
        }
        var isFloat = false
        if (pos < text.length && text[pos] == '.') {
            isFloat = true
            pos++
            if (pos >= text.length || text[pos] !in '0'..'9') throw IllegalArgumentException("Invalid fraction")
            while (pos < text.length && text[pos] in '0'..'9') pos++
        }
        if (pos < text.length && (text[pos] == 'e' || text[pos] == 'E')) {
            isFloat = true
            pos++
            if (pos < text.length && (text[pos] == '+' || text[pos] == '-')) pos++
            if (pos >= text.length || text[pos] !in '0'..'9') throw IllegalArgumentException("Invalid exponent")
            while (pos < text.length && text[pos] in '0'..'9') pos++
        }
        val slice = text.substring(start, pos)
        return if (isFloat) {
            slice.toDoubleOrNull() ?: throw IllegalArgumentException("Invalid double")
        } else {
            slice.toLongOrNull() ?: throw IllegalArgumentException("Invalid long")
        }
    }

    private fun skipWhitespace() {
        while (pos < text.length && (text[pos] == ' ' || text[pos] == '\n' || text[pos] == '\r' || text[pos] == '\t')) {
            pos++
        }
    }
}
