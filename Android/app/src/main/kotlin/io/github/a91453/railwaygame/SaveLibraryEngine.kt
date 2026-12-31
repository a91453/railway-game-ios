package io.github.a91453.railwaygame

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.attribute.BasicFileAttributes
import java.security.MessageDigest
import java.util.UUID
import kotlin.math.floor

/*
 * Decision 2203 (Android 1:1 port of `Sources/GamePresentation/SaveLibrary.swift`,
 * 1,758 lines, Swift 6.4.4, together with its tight internal collaborators
 * `SaveHeaderScanner` and `NewsLog` recovery): save folder listing, autosave
 * slot rotation (decision 192), player save naming & sorting (decision 184),
 * versioned manual save rows & atomic multi-delete with rollback/tidyUp
 * (decision 502), O(1)-memory streaming header & autosave-map scanner
 * (decision 1456), `HeaderCache` (decision 497), `HeldSave` & `WorldDigest`
 * duplicate detection (decision 1596), `SaveSummary` (decision 499 legacy ×3
 * scaling), `SavedMap` (pre-v6 LegacyGrid bounds), `SaveError` messages, and
 * export / ISO-8601 / relative-time formatting.
 *
 * All new types are nested inside [SaveLibraryEngine] to guarantee zero top-level
 * symbol collisions with existing engines or parallel branches. Reuses existing
 * GameCore & presentation ports (`GameWorldEngine`, `GameWorldCodableEngine`,
 * `SavedGameEngine`, `DisplayTextEngine`, `GameCalendar`, `GameClock`,
 * `GameEconomy`, `GameTime`, `Money`, `CatalogWorldBounds`, `WorldBoundsEngine`,
 * `GeoAnchor`, `MultiRegionJson`, `MultiRegionJsonObject`, `JsonValue`) without
 * modifying any existing file.
 *
 * Pure JDK 17 deterministic (zero `java.time`, zero `BreakIterator`, zero `Locale`
 * or `SimpleDateFormat`). Swift remains the authoritative source; change iOS
 * first (tests lock the Swift source SHA-256).
 */

internal object SaveLibraryEngine {
    // region Constants

    /** Periodic autosaves kept beside `autosave.json` (`SaveLibrary.autosaveSlots`, decision 192). */
    const val AUTOSAVE_SLOTS: Int = 5

    /** Total versions a manual save row keeps: listed + two earlier (`SaveLibrary.versionsKept`, decision 502). */
    const val VERSIONS_KEPT: Int = 3

    /** Maximum character count kept for a save's player-given name (`SaveLibrary.maximumNameLength`). */
    const val MAXIMUM_NAME_LENGTH: Int = 60

    /** `"app"` field written into every save file (`SaveLibrary.appName`). */
    const val APP_NAME: String = "RailwayGame"

    /** Latest autosave filename (`SaveLibrary.autosaveFile`). */
    const val AUTOSAVE_FILE: String = "autosave.json"

    /** Prefix of rotating autosave slots (`SaveLibrary.slotPrefix`). */
    const val SLOT_PREFIX: String = "autosave-"

    /** Sidecar news log suffix (`SaveLibrary.newsSuffix`). */
    const val NEWS_SUFFIX: String = ".news.json"

    /** Sidecar player name suffix (`SaveLibrary.nameSuffix`). */
    const val NAME_SUFFIX: String = ".name"

    /** Subdirectory storing earlier versions of manual rows (`SaveLibrary.versionsFolder`). */
    const val VERSIONS_FOLDER: String = "Versions"

    /** Staging subdirectory for all-or-nothing deletion (`SaveLibrary.deletingFolder`). */
    const val DELETING_FOLDER: String = "Deleting"

    /** Prefix marking a completed delete folder safe to remove (`SaveLibrary.donePrefix`). */
    const val DONE_PREFIX: String = "done-"

    /** Filename inside `Versions/<stem>/` holding the game as last left without saving (`SaveLibrary.autosaveVersionName`). */
    const val AUTOSAVE_VERSION_NAME: String = "autosave.json"

    /** On-disk `HeaderCache` schema format (`HeaderCache.format`, decision 502). */
    const val HEADER_CACHE_FORMAT: Int = 2

    /** News log schema version (`NewsLog.version`). */
    const val NEWS_LOG_VERSION: Int = 1

    /** Maximum items kept in a news log (`NewsLog.capacity`). */
    const val NEWS_LOG_CAPACITY: Int = 300

    private const val SCAN_CHUNK_SIZE: Int = 65_536
    private const val SCAN_MAX_SCALAR_BYTES: Int = 16_384
    private const val SCAN_MAX_SUMMARY_BYTES: Int = 65_536
    private const val SCAN_MAX_KEY_BYTES: Int = 4_096
    private const val SCAN_MAX_DEPTH: Int = 2_048

    // endregion

    // region Brand, Kind, Order, SaveError

    /** Neutral public brand metadata matching `GameBrand.neutral`. */
    data class Brand(
        val english: String = "Railway Game",
        val chinese: String = "鐵道遊戲",
        val japanese: String = "鉄道ゲーム",
        val saveExtension: String = "railwaygame",
    )

    val NEUTRAL_BRAND: Brand = Brand()

    /** Whether a save is an autosave or a player-created manual save (`SaveLibrary.Kind`). */
    enum class Kind {
        AUTOSAVE,
        MANUAL,
    }

    /** How a list of saves is ordered (`SaveLibrary.Order`, decision 184). */
    enum class Order(val rawValue: String) {
        NEWEST("newest"),
        OLDEST("oldest"),
        NAME("name"),
        ;

        fun displayName(language: DisplayTextEngine.DisplayLanguage): String = when (this) {
            NEWEST -> language.pick("Newest first", "最新的在前", "新しい順")
            OLDEST -> language.pick("Oldest first", "最舊的在前", "古い順")
            NAME -> language.pick("By name", "依名稱", "名前順")
        }
    }

    /** Why a save cannot be loaded or written (`SaveError`). */
    sealed interface SaveError {
        data object NotASave : SaveError
        data class NewerVersion(val version: Int) : SaveError
        data object Damaged : SaveError
        data object FileSystem : SaveError
        data object TooLarge : SaveError

        fun playerMessage(
            language: DisplayTextEngine.DisplayLanguage,
            brand: Brand = NEUTRAL_BRAND,
        ): String = when (this) {
            NotASave -> language.pick(
                "That file is not a save of ${brand.english}.",
                "這個檔案不是《${brand.chinese}》的存檔。",
                "このファイルは${brand.english}のセーブデータではありません。",
            )

            is NewerVersion -> language.pick(
                "That save comes from a newer version of the game. Update the app to load it.",
                "這個存檔來自較新版本的遊戲，請更新 App 後再讀取。",
                "このセーブデータは新しいバージョンのゲームのものです。読み込むにはアプリをアップデートしてください。",
            )

            Damaged -> language.pick(
                "That save is damaged and cannot be loaded.",
                "這個存檔已損壞，無法讀取。",
                "このセーブデータは破損しているため読み込めません。",
            )

            FileSystem -> language.pick(
                "The save could not be read or written. Try again.",
                "無法讀寫存檔，請再試一次。",
                "セーブデータを読み書きできませんでした。もう一度お試しください。",
            )

            TooLarge -> language.pick(
                "That file is too large to be a save of ${brand.english}.",
                "這個檔案太大，不是《${brand.chinese}》的存檔。",
                "このファイルは大きすぎるため、${brand.english}のセーブデータではありません。",
            )
        }
    }

    /** Typed exception carrying [SaveError], mirroring Swift `throws(SaveError)`. */
    class SaveLibraryException(val error: SaveError) : Exception(error.toString())

    /** Result of reading a header or autosave map (`Result<T, SaveError>`). */
    sealed interface SaveOutcome<out T> {
        data class Success<out T>(val value: T) : SaveOutcome<T>
        data class Failure(val error: SaveError) : SaveOutcome<Nothing>

        fun getOrThrow(): T = when (this) {
            is Success -> value
            is Failure -> throw SaveLibraryException(error)
        }
    }

    // endregion

    // region Pure-integer UTC / ISO-8601 / Clock / Relative Time helpers (zero java.time)

    private fun pad2(v: Long): String = if (v < 10L) "0$v" else "$v"

    private fun pad4(v: Long): String {
        val negative = v < 0L
        val absVal = if (negative) -v else v
        val s = absVal.toString().padStart(4, '0')
        return if (negative) "-$s" else s
    }

    /** Decomposes whole Unix epoch seconds into UTC (year, month, day, hour, minute, second). */
    data class CivilDateTime(
        val year: Long,
        val month: Int,
        val day: Int,
        val hour: Int,
        val minute: Int,
        val second: Int,
    )

    fun civilUtc(wholeEpochSeconds: Long): CivilDateTime {
        val days = GameTime.floorDivide(wholeEpochSeconds, 86_400L)
        val secOfDay = wholeEpochSeconds - days * 86_400L
        val civil = GameCalendar.civilFromDays(days)
        val hour = (secOfDay / 3_600L).toInt()
        val minute = ((secOfDay % 3_600L) / 60L).toInt()
        val second = (secOfDay % 60L).toInt()
        return CivilDateTime(civil.year, civil.month.toInt(), civil.day.toInt(), hour, minute, second)
    }

    /** Truncates Unix epoch seconds toward `-Infinity` to whole seconds (matching Swift ISO8601 / DateFormatter). */
    fun wholeEpochSeconds(epochSeconds: Double): Long = floor(epochSeconds).toLong()

    /** Formats [epochSeconds] as ISO-8601 UTC (`"yyyy-MM-dd'T'HH:mm:ssZ"`, matching Swift `.iso8601`). */
    fun formatIso8601(epochSeconds: Double): String {
        val dt = civilUtc(wholeEpochSeconds(epochSeconds))
        return "${pad4(dt.year)}-${pad2(dt.month.toLong())}-${pad2(dt.day.toLong())}T" +
            "${pad2(dt.hour.toLong())}:${pad2(dt.minute.toLong())}:${pad2(dt.second.toLong())}Z"
    }

    /**
     * Parses an ISO-8601 / RFC 3339 date-time string (`YYYY-MM-DDTHH:MM:SS[Z|±HH:MM]`)
     * into Unix epoch seconds without using `java.time`. Returns `null` if invalid.
     */
    fun parseIso8601(text: String): Double? {
        // Minimum length: "2026-10-02T12:00:00Z" (20 chars)
        if (text.length < 20) return null
        fun parseDigits(start: Int, count: Int): Int? {
            if (start + count > text.length) return null
            var v = 0
            for (i in start until start + count) {
                val c = text[i]
                if (c !in '0'..'9') return null
                v = v * 10 + (c - '0')
            }
            return v
        }
        val year = parseDigits(0, 4)?.toLong() ?: return null
        if (text[4] != '-') return null
        val month = parseDigits(5, 2) ?: return null
        if (text[7] != '-') return null
        val day = parseDigits(8, 2) ?: return null
        if (text[10] != 'T' && text[10] != 't') return null
        val hour = parseDigits(11, 2) ?: return null
        if (text[13] != ':') return null
        val minute = parseDigits(14, 2) ?: return null
        if (text[16] != ':') return null
        val second = parseDigits(17, 2) ?: return null

        if (month !in 1..12) return null
        val isLeap = year % 4L == 0L && (year % 100L != 0L || year % 400L == 0L)
        val maxDay = when (month) {
            2 -> if (isLeap) 29 else 28
            4, 6, 9, 11 -> 30
            else -> 31
        }
        if (day !in 1..maxDay) return null
        if (hour !in 0..23 || minute !in 0..59 || second !in 0..59) return null

        val idx = 19
        val tzOffsetSeconds: Long = when {
            idx == text.length - 1 && (text[idx] == 'Z' || text[idx] == 'z') -> 0L
            (text[idx] == '+' || text[idx] == '-') && text.length == idx + 6 && text[idx + 3] == ':' -> {
                val sign = if (text[idx] == '+') 1L else -1L
                val tzH = parseDigits(idx + 1, 2) ?: return null
                val tzM = parseDigits(idx + 4, 2) ?: return null
                if (tzH !in 0..23 || tzM !in 0..59) return null
                sign * (tzH.toLong() * 3_600L + tzM.toLong() * 60L)
            }
            (text[idx] == '+' || text[idx] == '-') && text.length == idx + 5 -> {
                val sign = if (text[idx] == '+') 1L else -1L
                val tzH = parseDigits(idx + 1, 2) ?: return null
                val tzM = parseDigits(idx + 3, 2) ?: return null
                if (tzH !in 0..23 || tzM !in 0..59) return null
                sign * (tzH.toLong() * 3_600L + tzM.toLong() * 60L)
            }
            else -> return null
        }

        val days = GameCalendar.daysFromCivil(year, month.toLong(), day.toLong())
        val epoch = days * 86_400L + hour.toLong() * 3_600L + minute.toLong() * 60L + second.toLong() - tzOffsetSeconds
        return epoch.toDouble()
    }

    /** UTC filename stamp `"yyyy-MM-dd HHmmss"` (`SaveLibrary.stamp(_:)`). */
    fun stamp(epochSeconds: Double): String {
        val dt = civilUtc(wholeEpochSeconds(epochSeconds))
        return "${pad4(dt.year)}-${pad2(dt.month.toLong())}-${pad2(dt.day.toLong())} " +
            "${pad2(dt.hour.toLong())}${pad2(dt.minute.toLong())}${pad2(dt.second.toLong())}"
    }

    /** Wall clock `"HH:mm"` in a fixed time-zone offset in seconds (`SaveLibrary.clockText(_:timeZone:)`). */
    fun clockText(epochSeconds: Double, timeZoneOffsetSeconds: Int = 0): String {
        val adjusted = wholeEpochSeconds(epochSeconds) + timeZoneOffsetSeconds.toLong()
        val dt = civilUtc(adjusted)
        return "${pad2(dt.hour.toLong())}:${pad2(dt.minute.toLong())}"
    }

    /**
     * Relative elapsed time text (`SaveLibrary.agoText(from:to:in:)`, decision 192).
     * Under 45 s -> "just now", then minutes < 60, hours < 24, then days, rounded half-away-from-zero.
     */
    fun agoText(
        fromEpochSeconds: Double,
        toEpochSeconds: Double,
        language: DisplayTextEngine.DisplayLanguage,
    ): String {
        val elapsed = maxOf(0.0, toEpochSeconds - fromEpochSeconds)
        val seconds = DisplayTextEngine.swiftRoundedToLong(elapsed)
        if (seconds < 45L) return language.pick("just now", "剛剛", "たった今")
        val minutes = (seconds + 30L) / 60L
        if (minutes < 60L) return language.pick("$minutes min ago", "$minutes 分鐘前", "${minutes}分前")
        val hours = (minutes + 30L) / 60L
        if (hours < 24L) return language.pick("$hours h ago", "$hours 小時前", "${hours}時間前")
        val days = (hours + 12L) / 24L
        return language.pick("$days d ago", "$days 天前", "${days}日前")
    }

    // endregion

    // region SaveSummary

    /**
     * Save metadata shown in lists without decoding the full world (`SaveSummary`).
     */
    data class SaveSummary(
        val seconds: Long,
        val balance: Long,
        val stations: Int,
        val lines: Int,
        val trains: Int,
        val realWorld: Boolean? = null,
        val unlimitedFunds: Boolean? = null,
    ) : MultiRegionEncodable {
        private fun fundsText(currency: DisplayTextEngine.DisplayCurrency): String =
            if (unlimitedFunds == true) "∞" else currency.moneyText(Money(balance))

        /** `"Year 1 · Jan 3 (Wed) 14:20 · Funds NT$ 12,345"` (`SaveSummary.dateAndFundsText(in:)`). */
        fun dateAndFundsText(
            language: DisplayTextEngine.DisplayLanguage,
            currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
        ): String {
            val date = DisplayTextEngine.gameTimeCalendarText(GameTime(seconds), language)
            val money = fundsText(currency)
            return language.pick(
                "$date · Funds $money",
                "$date · 資金 $money",
                "$date · 資金 $money",
            )
        }

        /**
         * Built network summary (`SaveSummary.networkText(in:)`).
         * Mirrors Swift's `switch language { case .english, .japanese: ... case .traditionalChinese: ... }`.
         */
        fun networkText(language: DisplayTextEngine.DisplayLanguage): String {
            val parts = ArrayList<String>(4)
            if (realWorld == true) parts.add(language.pick("Real-world map", "實景地圖", "実在の地図"))
            when (language) {
                DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.JAPANESE -> {
                    fun count(n: Int, one: String, many: String): String = if (n == 1) "1 $one" else "$n $many"
                    parts.add(count(stations, "station", "stations"))
                    parts.add(count(lines, "line", "lines"))
                    parts.add(count(trains, "train", "trains"))
                }

                DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE -> {
                    parts.add("$stations 座車站")
                    parts.add("$lines 條路線")
                    parts.add("$trains 列列車")
                }
            }
            return parts.joinToString(" · ")
        }

        /**
         * Full one-line summary (`SaveSummary.text(in:)`).
         * Mirrors Swift's `switch language { case .english, .japanese: ... case .traditionalChinese: ... }`.
         */
        fun text(
            language: DisplayTextEngine.DisplayLanguage,
            currency: DisplayTextEngine.DisplayCurrency = DisplayTextEngine.DisplayCurrency.TWD,
        ): String {
            val time = DisplayTextEngine.gameTimeDisplayText(GameTime(seconds), language)
            val money = fundsText(currency)
            val parts = ArrayList<String>(6)
            if (realWorld == true) parts.add(language.pick("Real-world map", "實景地圖", "実在の地図"))
            parts.add(time)
            parts.add(money)
            when (language) {
                DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.JAPANESE -> {
                    fun count(n: Int, one: String, many: String): String = if (n == 1) "1 $one" else "$n $many"
                    parts.add(count(stations, "station", "stations"))
                    parts.add(count(lines, "line", "lines"))
                    parts.add(count(trains, "train", "trains"))
                }

                DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE -> {
                    parts.add("$stations 座車站")
                    parts.add("$lines 條路線")
                    parts.add("$trains 列列車")
                }
            }
            return parts.joinToString(" · ")
        }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "seconds" to MultiRegionJson.number(seconds),
            "balance" to MultiRegionJson.number(balance),
            "stations" to MultiRegionJson.number(stations.toLong()),
            "lines" to MultiRegionJson.number(lines.toLong()),
            "trains" to MultiRegionJson.number(trains.toLong()),
            "realWorld" to realWorld?.let { JsonValue.Bool(it) },
            "unlimitedFunds" to unlimitedFunds?.let { JsonValue.Bool(it) },
            "newTaiwanDollars" to JsonValue.Bool(true),
        )

        companion object {
            fun fromWorld(world: GameWorldEngine.GameWorld): SaveSummary = SaveSummary(
                seconds = world.clock.now.seconds,
                balance = world.economy.balance.amount,
                stations = world.stations.size,
                lines = world.lines.size,
                trains = world.trains.size,
                realWorld = if (world.geoAnchor == null) null else true,
                unlimitedFunds = if (world.economy.unlimitedFunds) true else null,
            )

            /**
             * Decodes [SaveSummary] matching `SaveSummary.init(from:)` rule for rule,
             * including decision 499's ×3 conversion when `"newTaiwanDollars"` is absent or `false`.
             */
            fun fromJson(json: JsonValue): SaveSummary {
                val obj = MultiRegionJsonObject(json)
                val seconds = obj.long("seconds")
                val rawBalance = obj.long("balance")
                val isNtd = obj.optional("newTaiwanDollars")?.let {
                    (it as? JsonValue.Bool)?.value
                        ?: throw MultiRegionDecodingException("\"newTaiwanDollars\" is not true or false.")
                } == true
                val balance = if (isNtd) {
                    rawBalance
                } else {
                    try {
                        Math.multiplyExact(rawBalance, 3L)
                    } catch (_: ArithmeticException) {
                        throw MultiRegionDecodingException("The balance is too large to convert.")
                    }
                }
                val stations = obj.int("stations")
                val lines = obj.int("lines")
                val trains = obj.int("trains")
                val realWorld = obj.optional("realWorld")?.let {
                    (it as? JsonValue.Bool)?.value
                        ?: throw MultiRegionDecodingException("\"realWorld\" is not true or false.")
                }
                val unlimitedFunds = obj.optional("unlimitedFunds")?.let {
                    (it as? JsonValue.Bool)?.value
                        ?: throw MultiRegionDecodingException("\"unlimitedFunds\" is not true or false.")
                }
                return SaveSummary(
                    seconds = seconds,
                    balance = balance,
                    stations = stations,
                    lines = lines,
                    trains = trains,
                    realWorld = realWorld,
                    unlimitedFunds = unlimitedFunds,
                )
            }
        }
    }

    // endregion

    // region Entry, SlotWrite, AutosaveStamp, SavedMap, LatestAutosave

    /** A save file entry listed by [SaveLibrary] (`SaveLibrary.Entry`). */
    data class Entry(
        val id: String,
        val kind: Kind,
        val savedAt: Double?,
        val summary: SaveSummary?,
        val problem: SaveError?,
        val name: String? = null,
        val row: String? = null,
        val earlierVersions: Int = 0,
        val listedVersion: Int? = null,
        val listedBytes: Long? = null,
    ) {
        /** Rotating autosave slot number, or `null` (`Entry.slot`). */
        val slot: Int? get() = slotNumber(id)

        /** Relative elapsed time since [savedAt], or `null` (`Entry.savedAgoText(at:in:)`). */
        fun savedAgoText(nowEpochSeconds: Double, language: DisplayTextEngine.DisplayLanguage): String? =
            savedAt?.let { agoText(it, nowEpochSeconds, language) }

        companion object {
            /** Mirrors Swift `Entry.init`, normalizing `row` for manual saves via `rowOf(id)`. */
            fun make(
                id: String,
                kind: Kind,
                savedAt: Double?,
                summary: SaveSummary?,
                problem: SaveError?,
                name: String? = null,
                row: String? = null,
                earlierVersions: Int = 0,
                listedVersion: Int? = null,
                listedBytes: Long? = null,
            ): Entry = Entry(
                id = id,
                kind = kind,
                savedAt = savedAt,
                summary = summary,
                problem = problem,
                name = name,
                row = if (kind == Kind.MANUAL) rowOf(id) else row,
                earlierVersions = earlierVersions,
                listedVersion = listedVersion,
                listedBytes = listedBytes,
            )
        }
    }

    /** Result of writing a rotating autosave slot (`SaveLibrary.SlotWrite`). */
    data class SlotWrite(
        val entry: Entry,
        val removed: List<String>,
    )

    /** File identity stamp for `autosave.json` (`SaveLibrary.AutosaveStamp`, decision 1343). */
    data class AutosaveStamp(
        val fileNumber: Long?,
        val size: Long?,
        val modifiedEpochSeconds: Double?,
    )

    /** Map identity extracted from a save without decoding stations/trains (`SavedMap`, decisions 1343 & 1397). */
    data class SavedMap(
        val bounds: CatalogWorldBounds,
        val geoAnchor: GeoAnchor?,
        val geoAnchorBounds: CatalogWorldBounds?,
    ) {
        companion object {
            fun fromWorld(world: GameWorldEngine.GameWorld): SavedMap = SavedMap(
                bounds = world.bounds,
                geoAnchor = world.geoAnchor,
                geoAnchorBounds = world.geoAnchorBounds,
            )

            /**
             * Decodes [SavedMap] matching `SavedMap.init(from:)` rule for rule,
             * including pre-version-6 `LegacyGrid` validation.
             */
            fun fromJson(json: JsonValue): SavedMap {
                val world = MultiRegionJsonObject(json)
                // Validate required shape of stations, trains, clock, economy, nextStationID, nextTrainID
                if (world.value("stations") !is JsonValue.Array) throw SaveLibraryException(SaveError.Damaged)
                if (world.value("trains") !is JsonValue.Array) throw SaveLibraryException(SaveError.Damaged)
                try {
                    GameClock.fromJson(world.value("clock"))
                    GameEconomy.fromJson(world.value("economy"))
                } catch (_: Exception) {
                    throw SaveLibraryException(SaveError.Damaged)
                }
                val nextStationId = try { world.long("nextStationID") } catch (_: Exception) { throw SaveLibraryException(SaveError.Damaged) }
                val nextTrainId = try { world.long("nextTrainID") } catch (_: Exception) { throw SaveLibraryException(SaveError.Damaged) }
                val hasBounds = "bounds" in world.keys
                val hasMap = "map" in world.keys
                if (nextStationId <= 0L || nextTrainId <= 0L || hasBounds == hasMap) {
                    throw SaveLibraryException(SaveError.Damaged)
                }
                val bounds: CatalogWorldBounds = if (hasBounds) {
                    try {
                        WorldBoundsEngine.fromJson(world.value("bounds"))
                    } catch (_: Exception) {
                        throw SaveLibraryException(SaveError.Damaged)
                    }
                } else {
                    try {
                        val grid = MultiRegionJsonObject(world.value("map"))
                        val width = grid.int("width")
                        val height = grid.int("height")
                        val hasTiles = "tiles" in grid.keys
                        val hasOccupied = "occupied" in grid.keys
                        if (width !in 1..1_024 || height !in 1..1_024 || hasTiles == hasOccupied) {
                            throw SaveLibraryException(SaveError.Damaged)
                        }
                        val entries = (grid.value(if (hasTiles) "tiles" else "occupied") as? JsonValue.Array)
                            ?: throw SaveLibraryException(SaveError.Damaged)
                        val expected = if (hasTiles) width * height else 0
                        if (entries.items.size != expected) throw SaveLibraryException(SaveError.Damaged)
                        val wUnits = width.toLong() * 1_024L
                        val hUnits = height.toLong() * 1_024L
                        if (!WorldBoundsEngine.isValidSide(wUnits) || !WorldBoundsEngine.isValidSide(hUnits)) {
                            throw SaveLibraryException(SaveError.Damaged)
                        }
                        CatalogWorldBounds(width = wUnits, height = hUnits)
                    } catch (e: SaveLibraryException) {
                        throw e
                    } catch (_: Exception) {
                        throw SaveLibraryException(SaveError.Damaged)
                    }
                }
                val geoAnchor = if ("geoAnchor" in world.keys) {
                    try {
                        GeoAnchorEngine.fromJson(world.value("geoAnchor"))
                    } catch (_: Exception) {
                        throw SaveLibraryException(SaveError.Damaged)
                    }
                } else {
                    null
                }
                val geoAnchorBounds = if ("geoAnchorBounds" in world.keys) {
                    val v = world.optional("geoAnchorBounds")
                    if (v == null) {
                        null
                    } else {
                        try {
                            WorldBoundsEngine.fromJson(v)
                        } catch (_: Exception) {
                            throw SaveLibraryException(SaveError.Damaged)
                        }
                    }
                } else {
                    null
                }
                if (geoAnchorBounds != null) {
                    if (geoAnchor == null ||
                        geoAnchorBounds == bounds ||
                        geoAnchorBounds.width > bounds.width ||
                        geoAnchorBounds.height > bounds.height
                    ) {
                        throw SaveLibraryException(SaveError.Damaged)
                    }
                }
                return SavedMap(bounds = bounds, geoAnchor = geoAnchor, geoAnchorBounds = geoAnchorBounds)
            }
        }
    }

    /** Latest autosave stamp paired with its map read result (`SaveLibrary.LatestAutosave`). */
    data class LatestAutosave(
        val stamp: AutosaveStamp,
        val map: SaveOutcome<SavedMap>,
    )

    // endregion

    // region NewsLog sidecar recovery & persistence (supporting SaveLibrary.news / save / decodeWithNews)

    /** News log sidecar data (`NewsLog`), supporting strict decode and partial recovery (decisions 1818 & 1856). */
    data class NewsLogData(
        val items: List<JsonValue> = emptyList(),
        val nextID: Long = 1L,
        val readThrough: Long = 0L,
        val baseline: JsonValue? = null,
        val isDemo: Boolean = false,
        val demoLines: Set<Long> = emptySet(),
        val highestCompanyTitle: String? = null,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "version" to MultiRegionJson.number(NEWS_LOG_VERSION.toLong()),
            "items" to JsonValue.Array(items),
            "nextID" to MultiRegionJson.number(nextID),
            "readThrough" to MultiRegionJson.number(readThrough),
            "baseline" to baseline,
            "isDemo" to if (isDemo) JsonValue.Bool(true) else null,
            "demoLines" to if (demoLines.isEmpty()) null else MultiRegionJson.numbers(demoLines.sorted()),
            "highestCompanyTitle" to highestCompanyTitle?.let(MultiRegionJson::text),
        )

        companion object {
            val EMPTY: NewsLogData = NewsLogData()

            private val KNOWN_CATEGORIES: Set<String> = setOf(
                "advice", "success", "failure", "goal", "scenario", "yearEnd", "monthly",
                "land", "holiday", "typhoon", "fuel", "growth", "materials", "debt",
                "deadline", "achievement", "newTrain", "opening",
            )

            private val KNOWN_TITLE_BY_RAW: Map<Long, String> = mapOf(
                0L to "localLine",
                1L to "regionalRailway",
                2L to "commuterNetwork",
                3L to "metroOperator",
                4L to "nationalCarrier",
                5L to "transportEmpire",
            )

            private fun parseItemId(item: JsonValue): Long? {
                val obj = (item as? JsonValue.Object)?.members ?: return null
                val id = (obj["id"] as? JsonValue.Number)?.value ?: return null
                if ((obj["day"] as? JsonValue.Number) == null) return null
                val cat = (obj["category"] as? JsonValue.Text)?.value ?: return null
                if (cat !in KNOWN_CATEGORIES) return null
                return id
            }

            private fun decodeTitle(obj: MultiRegionJsonObject): String? {
                val raw = obj.optional("highestCompanyTitle") ?: return null
                return when (raw) {
                    is JsonValue.Text -> raw.value.takeIf { it.isNotEmpty() }
                    is JsonValue.Number -> KNOWN_TITLE_BY_RAW[raw.value]
                    else -> null
                }
            }

            fun decodeStrict(json: JsonValue): NewsLogData {
                val obj = MultiRegionJsonObject(json)
                val version = obj.long("version")
                if (version > NEWS_LOG_VERSION.toLong()) {
                    throw MultiRegionDecodingException("A later version of the news log.")
                }
                val rawItems = (obj.value("items") as? JsonValue.Array)?.items
                    ?: throw MultiRegionDecodingException("Expected items array.")
                val nextID = obj.long("nextID")
                val readThrough = obj.long("readThrough")
                val ids = rawItems.map { parseItemId(it) ?: throw MultiRegionDecodingException("Invalid news item.") }
                val limit = Long.MAX_VALUE / 2L
                val descending = (0 until ids.size - 1).all { ids[it] > ids[it + 1] }
                val validOrder = ids.size <= NEWS_LOG_CAPACITY &&
                    descending &&
                    nextID >= 1L && nextID < limit &&
                    ids.all { it >= 1L } &&
                    (ids.firstOrNull()?.let { it < nextID } ?: true) &&
                    ((readThrough in 0L until nextID) || readThrough == 0L)
                if (!validOrder) {
                    throw MultiRegionDecodingException("The news log is out of order.")
                }
                val baseline = obj.optional("baseline")
                val isDemo = obj.optional("isDemo")?.let {
                    (it as? JsonValue.Bool)?.value ?: throw MultiRegionDecodingException("Invalid isDemo.")
                } ?: false
                val demoLines = obj.optional("demoLines")?.let {
                    MultiRegionJson.list(it, MultiRegionJson::asLong).toSet()
                } ?: emptySet()
                val title = decodeTitle(obj)
                return NewsLogData(
                    items = rawItems,
                    nextID = nextID,
                    readThrough = readThrough,
                    baseline = baseline,
                    isDemo = isDemo,
                    demoLines = demoLines,
                    highestCompanyTitle = title,
                )
            }

            /** Recovers as much of a damaged news log as possible (`NewsLog.Recovered` / `recovering(from:)`). */
            fun decodeRecoveredOrNull(json: JsonValue): NewsLogData? {
                try {
                    return decodeStrict(json)
                } catch (_: Exception) {
                    // Fall through to field-by-field recovery
                }
                val obj = try {
                    MultiRegionJsonObject(json)
                } catch (_: Exception) {
                    return null
                }
                val title = decodeTitle(obj)
                val isDemo = (obj.optional("isDemo") as? JsonValue.Bool)?.value ?: false
                val version = (obj.optional("version") as? JsonValue.Number)?.value
                if (version != null && version > NEWS_LOG_VERSION.toLong()) {
                    val partial = NewsLogData(isDemo = isDemo, highestCompanyTitle = title)
                    return if (partial == EMPTY) null else partial
                }
                val limit = Long.MAX_VALUE / 2L
                val validItems = ArrayList<JsonValue>()
                val validIds = ArrayList<Long>()
                val rawArr = (obj.optional("items") as? JsonValue.Array)?.items.orEmpty()
                for (entry in rawArr) {
                    val id = parseItemId(entry)
                    if (id != null) {
                        validItems.add(entry)
                        validIds.add(id)
                    }
                }
                val itemsKept = if (
                    validIds.size <= NEWS_LOG_CAPACITY &&
                    validIds.all { it in 1L until (limit - 1L) } &&
                    (0 until validIds.size - 1).all { validIds[it] > validIds[it + 1] }
                ) {
                    validItems
                } else {
                    emptyList()
                }
                val newest = if (itemsKept.isEmpty()) 0L else validIds.first()
                val rawNextId = (obj.optional("nextID") as? JsonValue.Number)?.value ?: 0L
                val nextId = if (rawNextId > newest && rawNextId < limit) rawNextId else newest + 1L
                val rawRead = (obj.optional("readThrough") as? JsonValue.Number)?.value ?: -1L
                val readThrough = if (rawRead in 0L until nextId) rawRead else nextId - 1L
                val baseline = obj.optional("baseline")
                val demoLines = (obj.optional("demoLines") as? JsonValue.Array)?.items
                    ?.mapNotNull { (it as? JsonValue.Number)?.value }
                    ?.toSet()
                    ?: emptySet()
                val recovered = NewsLogData(
                    items = itemsKept,
                    nextID = nextId,
                    readThrough = readThrough,
                    baseline = baseline,
                    isDemo = isDemo,
                    demoLines = demoLines,
                    highestCompanyTitle = title,
                )
                return if (recovered == EMPTY) null else recovered
            }

            fun recovering(bytes: ByteArray): NewsLogData {
                val json = try {
                    MultiRegionJson.parse(bytes.decodeToString())
                } catch (_: Exception) {
                    return EMPTY
                }
                return decodeRecoveredOrNull(json) ?: EMPTY
            }
        }
    }

    // endregion

    // region SaveHeaderScanner (1:1 port of streaming O(1)-memory byte scanner, decision 1456 & 1595)

    /** Result of streaming a save file's header (`SaveHeaderScanner.ScanResult`). */
    data class ScanResult(
        val headerJson: ByteArray,
        val autosaveMapJson: ByteArray?,
        val worldByteRange: LongRange?,
        val duplicateBoundsAndMap: Boolean,
        val legacyMapFailure: Boolean,
    ) {
        override fun equals(other: Any?): Boolean =
            other is ScanResult &&
                headerJson.contentEquals(other.headerJson) &&
                (autosaveMapJson?.contentEquals(other.autosaveMapJson) ?: (other.autosaveMapJson == null)) &&
                worldByteRange == other.worldByteRange &&
                duplicateBoundsAndMap == other.duplicateBoundsAndMap &&
                legacyMapFailure == other.legacyMapFailure

        override fun hashCode(): Int {
            var r = headerJson.contentHashCode()
            r = 31 * r + (autosaveMapJson?.contentHashCode() ?: 0)
            r = 31 * r + (worldByteRange?.hashCode() ?: 0)
            r = 31 * r + duplicateBoundsAndMap.hashCode()
            r = 31 * r + legacyMapFailure.hashCode()
            return r
        }
    }

    private class ScanInvalidJsonException : Exception()
    private class ScanIoException : Exception()

    private class CapturedFields {
        var app: ByteArray? = null
        var savedAt: ByteArray? = null
        var summary: ByteArray? = null
        var row: ByteArray? = null
        var saveVersion: ByteArray? = null
        var worldRange: LongRange? = null

        var sawWorldObject: Boolean = false
        var sawNonObjectWorld: Boolean = false
        var clock: ByteArray? = null
        var economy: ByteArray? = null
        var nextStationID: ByteArray? = null
        var nextTrainID: ByteArray? = null
        var bounds: ByteArray? = null
        var geoAnchor: ByteArray? = null
        var geoAnchorBounds: ByteArray? = null
        var stationsArray: Boolean? = null
        var trainsArray: Boolean? = null

        var sawMap: Boolean = false
        var mapValid: Boolean = false
        var mapWidth: ByteArray? = null
        var mapHeight: ByteArray? = null
        var hasTiles: Boolean = false
        var tilesCount: Int = 0
        var hasOccupied: Boolean = false
        var occupiedCount: Int = 0
    }

    private enum class ScannerFrame {
        OBJECT_KEY_OR_END,
        OBJECT_KEY,
        OBJECT_COLON,
        OBJECT_COMMA_OR_END,
        ARRAY_VALUE_OR_END,
        ARRAY_VALUE,
        ARRAY_COMMA_OR_END,
    }

    private class ByteCursor(private val readChunk: () -> ByteArray?) {
        private var buffer: ByteArray = ByteArray(0)
        private var length: Int = 0
        private var index: Int = 0
        private var consumedFromPriorChunks: Long = 0L
        private var reachedEOF: Boolean = false

        private var captureBuffer: ByteArray? = null
        private var captureSize: Int = 0
        private var captureLimit: Int = 0
        private var captureOverflowed: Boolean = false

        val isCapturing: Boolean get() = captureBuffer != null
        val offset: Long get() = consumedFromPriorChunks + index.toLong()

        fun beginCapture(limit: Int) {
            captureBuffer = ByteArray(minOf(limit, 512))
            captureSize = 0
            captureLimit = limit
            captureOverflowed = false
        }

        fun endCapture(): ByteArray? {
            val out = if (!captureOverflowed && captureBuffer != null) {
                captureBuffer!!.copyOf(captureSize)
            } else {
                null
            }
            captureBuffer = null
            captureSize = 0
            captureLimit = 0
            captureOverflowed = false
            return out
        }

        fun peek(): Int {
            if (index < length) return buffer[index].toInt() and 0xFF
            if (!refill()) return -1
            return buffer[index].toInt() and 0xFF
        }

        fun advance(): Int {
            val b = peek()
            if (b < 0) return -1
            index += 1
            val cap = captureBuffer
            if (cap != null && !captureOverflowed) {
                if (captureSize < captureLimit) {
                    if (captureSize == cap.size) {
                        val grown = minOf(captureLimit, maxOf(cap.size * 2, captureSize + 1))
                        captureBuffer = cap.copyOf(grown)
                    }
                    captureBuffer!![captureSize++] = b.toByte()
                } else {
                    captureOverflowed = true
                    captureBuffer = ByteArray(0)
                    captureSize = 0
                }
            }
            return b
        }

        fun skipWhitespace() {
            while (true) {
                val b = peek()
                if (b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D) {
                    advance()
                } else {
                    return
                }
            }
        }

        fun skipPlainStringAsciiBytesIfPossible(): Boolean {
            if (index >= length && !refill()) return false
            val start = index
            var i = start
            val end = length
            while (i < end) {
                val b = buffer[i].toInt() and 0xFF
                if (b < 0x20 || b >= 0x80 || b == 0x22 || b == 0x5C) break
                i += 1
            }
            if (i <= start) return false
            index = i
            return i == end
        }

        private fun refill(): Boolean {
            if (reachedEOF) return false
            consumedFromPriorChunks += length.toLong()
            index = 0
            length = 0
            val next = try {
                readChunk()
            } catch (_: Exception) {
                throw ScanIoException()
            }
            if (next == null || next.isEmpty()) {
                reachedEOF = true
                return false
            }
            buffer = next
            length = next.size
            return true
        }
    }

    /** Streams a save file's header from [file] (`SaveHeaderScanner.scan(url:includeAutosaveMap:)`). */
    fun scanHeader(file: File, includeAutosaveMap: Boolean): ScanResult {
        val stream = try {
            FileInputStream(file)
        } catch (_: IOException) {
            throw ScanIoException()
        }
        stream.use { input ->
            val chunk = ByteArray(SCAN_CHUNK_SIZE)
            return scanHeader(includeAutosaveMap = includeAutosaveMap) {
                val n = input.read(chunk)
                if (n <= 0) null else chunk.copyOf(n)
            }
        }
    }

    /** Streams a save file's header from [data] (`SaveHeaderScanner.scan(data:includeAutosaveMap:)`). */
    fun scanHeader(data: ByteArray, includeAutosaveMap: Boolean): ScanResult? {
        var offset = 0
        val total = data.size
        return try {
            scanHeader(includeAutosaveMap = includeAutosaveMap) {
                if (offset >= total) {
                    null
                } else {
                    val end = minOf(total, offset + SCAN_CHUNK_SIZE)
                    val slice = data.copyOfRange(offset, end)
                    offset = end
                    slice
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    /** Streams a save file's header from arbitrary chunks (`SaveHeaderScanner.scan(readChunk:includeAutosaveMap:)`). */
    fun scanHeader(includeAutosaveMap: Boolean, readChunk: () -> ByteArray?): ScanResult {
        val cursor = ByteCursor(readChunk)
        val fields = CapturedFields()
        cursor.skipWhitespace()
        if (cursor.peek() != 0x7B) throw ScanInvalidJsonException()
        scanRootObject(cursor, fields, includeAutosaveMap)
        cursor.skipWhitespace()
        if (cursor.peek() != -1) throw ScanInvalidJsonException()

        val headerJson = assembleHeaderJson(fields)
        val worldRange = fields.worldRange
        if (!includeAutosaveMap) {
            return ScanResult(
                headerJson = headerJson,
                autosaveMapJson = null,
                worldByteRange = worldRange,
                duplicateBoundsAndMap = false,
                legacyMapFailure = false,
            )
        }
        val duplicateBoundsAndMap = fields.bounds != null && fields.sawMap
        var legacyFailure = false
        var syntheticBounds: ByteArray? = null
        if (fields.bounds == null && fields.sawMap) {
            val resolved = validatedLegacyBounds(fields)
            if (resolved != null) {
                syntheticBounds = resolved
            } else {
                legacyFailure = true
            }
        }
        val mapJson = assembleAutosaveMapJson(fields, syntheticBounds)
        return ScanResult(
            headerJson = headerJson,
            autosaveMapJson = mapJson,
            worldByteRange = worldRange,
            duplicateBoundsAndMap = duplicateBoundsAndMap,
            legacyMapFailure = legacyFailure,
        )
    }

    private fun validatedLegacyBounds(fields: CapturedFields): ByteArray? {
        if (!fields.mapValid) return null
        val widthData = fields.mapWidth ?: return null
        val heightData = fields.mapHeight ?: return null
        val width = parsePlainInt(widthData) ?: return null
        val height = parsePlainInt(heightData) ?: return null
        if (width !in 1..1_024 || height !in 1..1_024 || fields.hasTiles == fields.hasOccupied) return null
        val expected = if (fields.hasTiles) width * height else 0
        val actual = if (fields.hasTiles) fields.tilesCount else fields.occupiedCount
        if (actual != expected) return null
        return """{"width":${width.toLong() * 1_024L},"height":${height.toLong() * 1_024L}}""".encodeToByteArray()
    }

    private fun parsePlainInt(bytes: ByteArray): Int? {
        val v = try {
            MultiRegionJson.asLong(MultiRegionJson.parse(bytes.decodeToString()))
        } catch (_: Exception) {
            return null
        }
        return if (v in Int.MIN_VALUE..Int.MAX_VALUE) v.toInt() else null
    }

    private fun scanRootObject(cursor: ByteCursor, fields: CapturedFields, includeAutosaveMap: Boolean) {
        scanObject(cursor) { key ->
            when (key) {
                "app" -> fields.app = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "savedAt" -> fields.savedAt = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "summary" -> fields.summary = scanCapturedValue(cursor, SCAN_MAX_SUMMARY_BYTES)
                "row" -> fields.row = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "game" -> {
                    cursor.skipWhitespace()
                    if (cursor.peek() == 0x7B) {
                        scanGameObject(cursor, fields, includeAutosaveMap)
                    } else {
                        skipValue(cursor)
                    }
                }

                else -> skipValue(cursor)
            }
        }
    }

    private fun scanGameObject(cursor: ByteCursor, fields: CapturedFields, includeAutosaveMap: Boolean) {
        scanObject(cursor) { key ->
            when (key) {
                "saveVersion" -> fields.saveVersion = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "world" -> {
                    cursor.skipWhitespace()
                    val start = cursor.offset
                    if (includeAutosaveMap) {
                        if (cursor.peek() == 0x7B) {
                            fields.sawWorldObject = true
                            fields.sawNonObjectWorld = false
                            scanWorldObject(cursor, fields)
                        } else {
                            fields.sawNonObjectWorld = true
                            skipValue(cursor)
                        }
                    } else {
                        skipValue(cursor)
                    }
                    val end = cursor.offset
                    fields.worldRange = if (end > start) start until end else LongRange.EMPTY
                }

                else -> skipValue(cursor)
            }
        }
    }

    private fun scanWorldObject(cursor: ByteCursor, fields: CapturedFields) {
        scanObject(cursor) { key ->
            when (key) {
                "clock" -> fields.clock = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "economy" -> fields.economy = scanCapturedValue(cursor, SCAN_MAX_SUMMARY_BYTES)
                "nextStationID" -> fields.nextStationID = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "nextTrainID" -> fields.nextTrainID = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "bounds" -> fields.bounds = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "geoAnchor" -> fields.geoAnchor = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "geoAnchorBounds" -> fields.geoAnchorBounds = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "stations" -> fields.stationsArray = skipValueCheckingIsArray(cursor)
                "trains" -> fields.trainsArray = skipValueCheckingIsArray(cursor)
                "map" -> {
                    fields.sawMap = true
                    cursor.skipWhitespace()
                    if (cursor.peek() == 0x7B) {
                        fields.mapValid = true
                        scanLegacyMapObject(cursor, fields)
                    } else {
                        fields.mapValid = false
                        skipValue(cursor)
                    }
                }

                else -> skipValue(cursor)
            }
        }
    }

    private fun scanLegacyMapObject(cursor: ByteCursor, fields: CapturedFields) {
        scanObject(cursor) { key ->
            when (key) {
                "width" -> fields.mapWidth = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "height" -> fields.mapHeight = scanCapturedValue(cursor, SCAN_MAX_SCALAR_BYTES)
                "tiles" -> {
                    fields.hasTiles = true
                    val count = countTopLevelArrayElements(cursor)
                    if (count != null) fields.tilesCount = count else fields.mapValid = false
                }

                "occupied" -> {
                    fields.hasOccupied = true
                    val count = countTopLevelArrayElements(cursor)
                    if (count != null) fields.occupiedCount = count else fields.mapValid = false
                }

                else -> skipValue(cursor)
            }
        }
    }

    private fun assembleHeaderJson(fields: CapturedFields): ByteArray {
        val out = ArrayList<Byte>(256)
        out.add(0x7B.toByte())
        var first = true
        fun appendEntry(key: String, raw: ByteArray?) {
            if (raw == null) return
            if (!first) out.add(0x2C.toByte())
            first = false
            out.add(0x22.toByte())
            for (b in key.encodeToByteArray()) out.add(b)
            out.add(0x22.toByte())
            out.add(0x3A.toByte())
            for (b in raw) out.add(b)
        }
        appendEntry("app", fields.app)
        appendEntry("savedAt", fields.savedAt)
        appendEntry("summary", fields.summary)
        fields.saveVersion?.let { sv ->
            val game = ArrayList<Byte>(sv.size + 18)
            game.add(0x7B.toByte())
            for (b in "\"saveVersion\":".encodeToByteArray()) game.add(b)
            for (b in sv) game.add(b)
            game.add(0x7D.toByte())
            appendEntry("game", game.toByteArray())
        }
        appendEntry("row", fields.row)
        out.add(0x7D.toByte())
        return out.toByteArray()
    }

    private fun assembleAutosaveMapJson(fields: CapturedFields, legacyBounds: ByteArray?): ByteArray? {
        if (!fields.sawWorldObject || fields.sawNonObjectWorld) return null
        val out = ArrayList<Byte>(256)
        out.add(0x7B.toByte())
        var first = true
        fun appendEntry(key: String, raw: ByteArray?) {
            if (raw == null) return
            if (!first) out.add(0x2C.toByte())
            first = false
            out.add(0x22.toByte())
            for (b in key.encodeToByteArray()) out.add(b)
            out.add(0x22.toByte())
            out.add(0x3A.toByte())
            for (b in raw) out.add(b)
        }
        appendEntry("clock", fields.clock)
        appendEntry("economy", fields.economy)
        appendEntry("nextStationID", fields.nextStationID)
        appendEntry("nextTrainID", fields.nextTrainID)
        appendEntry("bounds", fields.bounds ?: legacyBounds)
        appendEntry("geoAnchor", fields.geoAnchor)
        appendEntry("geoAnchorBounds", fields.geoAnchorBounds)
        fields.stationsArray?.let { isArr ->
            appendEntry("stations", (if (isArr) "[]" else "null").encodeToByteArray())
        }
        fields.trainsArray?.let { isArr ->
            appendEntry("trains", (if (isArr) "[]" else "null").encodeToByteArray())
        }
        out.add(0x7D.toByte())
        return out.toByteArray()
    }

    private fun scanObject(cursor: ByteCursor, onMember: (String) -> Unit) {
        cursor.skipWhitespace()
        if (cursor.advance() != 0x7B) throw ScanInvalidJsonException()
        cursor.skipWhitespace()
        if (cursor.peek() == 0x7D) {
            cursor.advance()
            return
        }
        while (true) {
            cursor.skipWhitespace()
            val key = scanKeyString(cursor) ?: throw ScanInvalidJsonException()
            cursor.skipWhitespace()
            if (cursor.advance() != 0x3A) throw ScanInvalidJsonException()
            onMember(key)
            cursor.skipWhitespace()
            val sep = cursor.advance()
            if (sep == 0x7D) return
            if (sep != 0x2C) throw ScanInvalidJsonException()
        }
    }

    private fun scanKeyString(cursor: ByteCursor): String? {
        cursor.skipWhitespace()
        if (cursor.peek() != 0x22) return null
        cursor.beginCapture(SCAN_MAX_KEY_BYTES)
        val sawEscape = scanJsonString(cursor)
        val raw = cursor.endCapture() ?: return ""
        if (!sawEscape) {
            if (raw.size < 2) throw ScanInvalidJsonException()
            return raw.copyOfRange(1, raw.size - 1).decodeToString()
        }
        return try {
            MultiRegionJson.asText(MultiRegionJson.parse(raw.decodeToString()))
        } catch (_: Exception) {
            null
        }
    }

    private fun scanCapturedValue(cursor: ByteCursor, limit: Int): ByteArray? {
        cursor.skipWhitespace()
        cursor.beginCapture(limit)
        skipValue(cursor)
        return cursor.endCapture()
    }

    private fun skipValueCheckingIsArray(cursor: ByteCursor): Boolean {
        cursor.skipWhitespace()
        val isArray = cursor.peek() == 0x5B
        skipValue(cursor)
        return isArray
    }

    private fun countTopLevelArrayElements(cursor: ByteCursor): Int? {
        cursor.skipWhitespace()
        if (cursor.peek() != 0x5B) {
            skipValue(cursor)
            return null
        }
        return scanCompositeValue(cursor, countRootArrayElements = true)
    }

    private fun skipValue(cursor: ByteCursor) {
        cursor.skipWhitespace()
        val next = cursor.peek()
        if (next < 0) throw ScanInvalidJsonException()
        if (next == 0x7B || next == 0x5B) {
            scanCompositeValue(cursor, countRootArrayElements = false)
        } else {
            scanScalar(cursor, next)
        }
    }

    private fun scanCompositeValue(cursor: ByteCursor, countRootArrayElements: Boolean): Int {
        val opener = cursor.advance()
        if (opener < 0) throw ScanInvalidJsonException()
        val stack = ArrayList<ScannerFrame>(16)
        stack.add(if (opener == 0x7B) ScannerFrame.OBJECT_KEY_OR_END else ScannerFrame.ARRAY_VALUE_OR_END)
        var rootElementCount = 0

        fun pushOrScanValue(afterOpening: Int) {
            if (afterOpening == 0x7B || afterOpening == 0x5B) {
                if (stack.size >= SCAN_MAX_DEPTH) throw ScanInvalidJsonException()
                cursor.advance()
                stack.add(if (afterOpening == 0x7B) ScannerFrame.OBJECT_KEY_OR_END else ScannerFrame.ARRAY_VALUE_OR_END)
            } else {
                scanScalar(cursor, afterOpening)
            }
        }

        while (stack.isNotEmpty()) {
            cursor.skipWhitespace()
            val b = cursor.peek()
            if (b < 0) throw ScanInvalidJsonException()
            val top = stack.size - 1
            when (stack[top]) {
                ScannerFrame.OBJECT_KEY_OR_END -> {
                    when (b) {
                        0x7D -> {
                            cursor.advance()
                            stack.removeAt(top)
                        }

                        0x22 -> {
                            scanJsonString(cursor)
                            stack[top] = ScannerFrame.OBJECT_COLON
                        }

                        else -> throw ScanInvalidJsonException()
                    }
                }

                ScannerFrame.OBJECT_KEY -> {
                    if (b != 0x22) throw ScanInvalidJsonException()
                    scanJsonString(cursor)
                    stack[top] = ScannerFrame.OBJECT_COLON
                }

                ScannerFrame.OBJECT_COLON -> {
                    if (b != 0x3A) throw ScanInvalidJsonException()
                    cursor.advance()
                    cursor.skipWhitespace()
                    val valByte = cursor.peek()
                    if (valByte < 0) throw ScanInvalidJsonException()
                    stack[top] = ScannerFrame.OBJECT_COMMA_OR_END
                    pushOrScanValue(valByte)
                }

                ScannerFrame.OBJECT_COMMA_OR_END -> {
                    when (b) {
                        0x2C -> {
                            cursor.advance()
                            stack[top] = ScannerFrame.OBJECT_KEY
                        }

                        0x7D -> {
                            cursor.advance()
                            stack.removeAt(top)
                        }

                        else -> throw ScanInvalidJsonException()
                    }
                }

                ScannerFrame.ARRAY_VALUE_OR_END -> {
                    if (b == 0x5D) {
                        cursor.advance()
                        stack.removeAt(top)
                    } else {
                        if (countRootArrayElements && stack.size == 1) rootElementCount += 1
                        stack[top] = ScannerFrame.ARRAY_COMMA_OR_END
                        pushOrScanValue(b)
                    }
                }

                ScannerFrame.ARRAY_VALUE -> {
                    if (countRootArrayElements && stack.size == 1) rootElementCount += 1
                    stack[top] = ScannerFrame.ARRAY_COMMA_OR_END
                    pushOrScanValue(b)
                }

                ScannerFrame.ARRAY_COMMA_OR_END -> {
                    when (b) {
                        0x2C -> {
                            cursor.advance()
                            stack[top] = ScannerFrame.ARRAY_VALUE
                        }

                        0x5D -> {
                            cursor.advance()
                            stack.removeAt(top)
                        }

                        else -> throw ScanInvalidJsonException()
                    }
                }
            }
        }
        return rootElementCount
    }

    private fun scanScalar(cursor: ByteCursor, firstByte: Int) {
        when (firstByte) {
            0x22 -> scanJsonString(cursor)
            0x74 -> consumeExact(cursor, 0x74, 0x72, 0x75, 0x65)
            0x66 -> consumeExact(cursor, 0x66, 0x61, 0x6C, 0x73, 0x65)
            0x6E -> consumeExact(cursor, 0x6E, 0x75, 0x6C, 0x6C)
            0x2D, in 0x30..0x39 -> scanJsonNumber(cursor)
            else -> throw ScanInvalidJsonException()
        }
    }

    private fun consumeExact(cursor: ByteCursor, vararg expected: Int) {
        for (e in expected) {
            if (cursor.advance() != e) throw ScanInvalidJsonException()
        }
    }

    private fun scanJsonNumber(cursor: ByteCursor) {
        if (cursor.peek() == 0x2D) cursor.advance()
        val firstDigit = cursor.advance()
        when {
            firstDigit == 0x30 -> {
                val next = cursor.peek()
                if (next in 0x30..0x39) throw ScanInvalidJsonException()
            }

            firstDigit in 0x31..0x39 -> {
                while (cursor.peek() in 0x30..0x39) cursor.advance()
            }

            else -> throw ScanInvalidJsonException()
        }
        if (cursor.peek() == 0x2E) {
            cursor.advance()
            val fracFirst = cursor.advance()
            if (fracFirst !in 0x30..0x39) throw ScanInvalidJsonException()
            while (cursor.peek() in 0x30..0x39) cursor.advance()
        }
        val exp = cursor.peek()
        if (exp == 0x65 || exp == 0x45) {
            cursor.advance()
            val sign = cursor.peek()
            if (sign == 0x2B || sign == 0x2D) cursor.advance()
            val expFirst = cursor.advance()
            if (expFirst !in 0x30..0x39) throw ScanInvalidJsonException()
            while (cursor.peek() in 0x30..0x39) cursor.advance()
        }
    }

    private fun scanJsonString(cursor: ByteCursor): Boolean {
        var sawEscape = false
        if (cursor.advance() != 0x22) throw ScanInvalidJsonException()
        while (true) {
            if (!cursor.isCapturing && cursor.skipPlainStringAsciiBytesIfPossible()) continue
            val b = cursor.advance()
            if (b < 0) throw ScanInvalidJsonException()
            if (b == 0x22) return sawEscape
            if (b < 0x20) throw ScanInvalidJsonException()
            if (b == 0x5C) {
                sawEscape = true
                when (cursor.advance()) {
                    0x22, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74 -> Unit
                    0x75 -> {
                        repeat(4) {
                            val h = cursor.advance()
                            if (!isHexDigit(h)) throw ScanInvalidJsonException()
                        }
                    }

                    else -> throw ScanInvalidJsonException()
                }
            } else if (b >= 0x80) {
                validateUtf8Sequence(cursor, b)
            }
        }
    }

    private fun validateUtf8Sequence(cursor: ByteCursor, lead: Int) {
        if (lead <= 0xC1) throw ScanInvalidJsonException()
        if (lead <= 0xDF) {
            val b1 = cursor.advance()
            if (b1 !in 0x80..0xBF) throw ScanInvalidJsonException()
        } else if (lead <= 0xEF) {
            val b1 = cursor.advance()
            if (b1 !in 0x80..0xBF) throw ScanInvalidJsonException()
            if (lead == 0xE0 && b1 < 0xA0) throw ScanInvalidJsonException()
            if (lead == 0xED && b1 > 0x9F) throw ScanInvalidJsonException()
            val b2 = cursor.advance()
            if (b2 !in 0x80..0xBF) throw ScanInvalidJsonException()
        } else if (lead <= 0xF4) {
            val b1 = cursor.advance()
            if (b1 !in 0x80..0xBF) throw ScanInvalidJsonException()
            if (lead == 0xF0 && b1 < 0x90) throw ScanInvalidJsonException()
            if (lead == 0xF4 && b1 > 0x8F) throw ScanInvalidJsonException()
            val b2 = cursor.advance()
            val b3 = cursor.advance()
            if (b2 !in 0x80..0xBF || b3 !in 0x80..0xBF) throw ScanInvalidJsonException()
        } else {
            throw ScanInvalidJsonException()
        }
    }

    private fun isHexDigit(b: Int): Boolean =
        b in 0x30..0x39 || b in 0x41..0x46 || b in 0x61..0x66

    /**
     * Compares two files (or byte ranges inside them) in O(1) memory (`SaveHeaderScanner.equalStreams`).
     */
    fun equalStreams(
        lhs: File,
        lhsRange: LongRange? = null,
        rhs: File,
        rhsRange: LongRange? = null,
    ): Boolean {
        val left = try { RandomAccessFile(lhs, "r") } catch (_: IOException) { return false }
        return left.use { l ->
            val right = try { RandomAccessFile(rhs, "r") } catch (_: IOException) { return false }
            right.use { r ->
                val lhsLen = if (lhsRange != null) {
                    if (lhsRange.isEmpty()) 0L else (lhsRange.last - lhsRange.first + 1L)
                } else {
                    null
                }
                val rhsLen = if (rhsRange != null) {
                    if (rhsRange.isEmpty()) 0L else (rhsRange.last - rhsRange.first + 1L)
                } else {
                    null
                }
                if (lhsLen != null && rhsLen != null && lhsLen != rhsLen) return@use false
                val lhsStart = lhsRange?.first ?: 0L
                val rhsStart = rhsRange?.first ?: 0L
                try {
                    if (lhsStart > 0L) l.seek(lhsStart)
                    if (rhsStart > 0L) r.seek(rhsStart)
                } catch (_: IOException) {
                    return@use false
                }
                var lhsRemaining = lhsLen ?: Long.MAX_VALUE
                var rhsRemaining = rhsLen ?: Long.MAX_VALUE
                val bufL = ByteArray(SCAN_CHUNK_SIZE)
                val bufR = ByteArray(SCAN_CHUNK_SIZE)
                while (lhsRemaining > 0L && rhsRemaining > 0L) {
                    val askL = minOf(SCAN_CHUNK_SIZE.toLong(), lhsRemaining).toInt()
                    val askR = minOf(SCAN_CHUNK_SIZE.toLong(), rhsRemaining).toInt()
                    val readL = try { readUpTo(l, bufL, askL) } catch (_: IOException) { return@use false }
                    val readR = try { readUpTo(r, bufR, askR) } catch (_: IOException) { return@use false }
                    if (readL != readR) return@use false
                    for (i in 0 until readL) {
                        if (bufL[i] != bufR[i]) return@use false
                    }
                    if (readL == 0) {
                        return@use (lhsRange == null && rhsRange == null) || (lhsRemaining == 0L && rhsRemaining == 0L)
                    }
                    if (lhsRemaining != Long.MAX_VALUE) lhsRemaining -= readL.toLong()
                    if (rhsRemaining != Long.MAX_VALUE) rhsRemaining -= readR.toLong()
                    if (lhsRange == null && readL < askL) {
                        val tailL = try { l.read() } catch (_: IOException) { return@use false }
                        val tailR = try { r.read() } catch (_: IOException) { return@use false }
                        return@use tailL == -1 && tailR == -1
                    }
                }
                lhsRemaining == rhsRemaining
            }
        }
    }

    private fun readUpTo(file: RandomAccessFile, buf: ByteArray, maxBytes: Int): Int {
        var total = 0
        while (total < maxBytes) {
            val n = file.read(buf, total, maxBytes - total)
            if (n <= 0) break
            total += n
        }
        return total
    }

    // endregion

    // region Header, SaveFile, HeaderCache, WorldDigest, HeldSave

    /** Minimal save header decoded from [SaveHeaderScanner] (`Header`). */
    data class Header(
        val app: String,
        val savedAt: Double,
        val summary: SaveSummary,
        val saveVersion: Int,
        val row: String? = null,
    ) : MultiRegionEncodable {
        val problem: SaveError?
            get() {
                if (app != APP_NAME) return SaveError.NotASave
                if (saveVersion > SavedGameEngine.CURRENT_VERSION) return SaveError.NewerVersion(saveVersion)
                return null
            }

        /** Header normalized to whole ISO-8601 seconds (`Header.asRead`). */
        val asRead: Header
            get() = copy(savedAt = wholeEpochSeconds(savedAt).toDouble())

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "app" to MultiRegionJson.text(app),
            "savedAt" to MultiRegionJson.text(formatIso8601(savedAt)),
            "summary" to summary.toJson(),
            "game" to MultiRegionJson.obj("saveVersion" to MultiRegionJson.number(saveVersion.toLong())),
            "row" to row?.let(MultiRegionJson::text),
        )

        companion object {
            fun fromJson(json: JsonValue): Header {
                val obj = MultiRegionJsonObject(json)
                val app = obj.text("app")
                val savedAt = parseIso8601(obj.text("savedAt"))
                    ?: throw MultiRegionDecodingException("Invalid ISO-8601 savedAt.")
                val summary = SaveSummary.fromJson(obj.value("summary"))
                val gameObj = MultiRegionJsonObject(obj.value("game"))
                val saveVersion = gameObj.int("saveVersion")
                val row = (obj.optional("row") as? JsonValue.Text)?.value
                return Header(app = app, savedAt = savedAt, summary = summary, saveVersion = saveVersion, row = row)
            }
        }
    }

    /** Complete decoded save file (`SaveFile`). */
    data class SaveFile(
        val app: String,
        val savedAt: Double,
        val summary: SaveSummary,
        val world: GameWorldEngine.GameWorld,
        val news: NewsLogData? = null,
        val company: String? = null,
        val row: String? = null,
    )

    /** Canonical world digest for O(1)-world-at-a-time deduplication (`SaveLibrary.WorldDigest`, decision 1596). */
    data class WorldDigest(
        val length: Int,
        val sha256: String,
    )

    /** Computes [WorldDigest] from the canonical sorted-keys encoding of `SavedGame(world)`. */
    fun digest(world: GameWorldEngine.GameWorld): WorldDigest {
        val json = SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(world)) {
            GameWorldCodableEngine.encodeToJson(it)
        }
        val bytes = json.encodeToByteArray()
        return WorldDigest(length = bytes.size, sha256 = sha256Hex(bytes))
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val hex = "0123456789abcdef"
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes)
        val out = StringBuilder(hash.size * 2)
        for (b in hash) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    /**
     * Save file compared against others by [holdSameGame] (`SaveLibrary.HeldSave`, decision 1596):
     * header scanned once on construction; full world decoded at most once into [WorldDigest].
     */
    class HeldSave(val file: File) {
        val scan: ScanResult?
        val header: Header?
        private var digest: WorldDigest? = null
        private var digestRead: Boolean = false
        var decodes: Int = 0
            private set

        init {
            val s = try {
                scanHeader(file, includeAutosaveMap = false)
            } catch (_: Exception) {
                null
            }
            scan = s
            header = if (s != null) {
                when (val h = headerFromScan(s)) {
                    is SaveOutcome.Success -> h.value
                    is SaveOutcome.Failure -> null
                }
            } else {
                null
            }
        }

        fun worldDigest(): WorldDigest? {
            if (!digestRead) {
                digestRead = true
                decodes += 1
                digest = try {
                    val world = decode(file.readBytes())
                    digest(world)
                } catch (_: Exception) {
                    null
                }
            }
            return digest
        }
    }

    /**
     * Checks whether [first] and [second] hold the exact same world (`SaveLibrary.holdSameGame(_:_:)`):
     * 1) summary mismatch -> `false` (0 decodes),
     * 2) same `saveVersion >= 1` and equal raw `"world"` byte ranges -> `true` (0 decodes),
     * 3) decode each in turn into [WorldDigest] and compare.
     */
    fun holdSameGame(first: HeldSave, second: HeldSave): Boolean {
        val scanA = first.scan ?: return false
        val scanB = second.scan ?: return false
        val headerA = first.header ?: return false
        val headerB = second.header ?: return false
        if (headerA.summary != headerB.summary) return false
        val rangeA = scanA.worldByteRange
        val rangeB = scanB.worldByteRange
        if (headerA.saveVersion == headerB.saveVersion &&
            headerA.saveVersion >= 1 &&
            rangeA != null && rangeB != null &&
            equalStreams(first.file, rangeA, second.file, rangeB)
        ) {
            return true
        }
        val one = first.worldDigest() ?: return false
        val other = second.worldDigest() ?: return false
        return one == other
    }

    private fun holdSameGame(fileA: File, fileB: File): Boolean =
        holdSameGame(HeldSave(fileA), HeldSave(fileB))

    /** File identity stamp for [HeaderCache] (`HeaderCache.Stamp`, decision 497). */
    data class CacheStamp(
        val size: Long,
        val modifiedMillis: Long,
        val fileKeyHash: Long,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "size" to MultiRegionJson.number(size),
            "modifiedMillis" to MultiRegionJson.number(modifiedMillis),
            "fileKeyHash" to MultiRegionJson.number(fileKeyHash),
        )

        companion object {
            fun of(file: File): CacheStamp? {
                return try {
                    val attrs = Files.readAttributes(file.toPath(), BasicFileAttributes::class.java)
                    if (!attrs.isRegularFile) return null
                    val keyHash = fileKeyHash(attrs.fileKey())
                    CacheStamp(
                        size = attrs.size(),
                        modifiedMillis = attrs.lastModifiedTime().toMillis(),
                        fileKeyHash = keyHash,
                    )
                } catch (_: Exception) {
                    null
                }
            }

            fun fromJson(json: JsonValue): CacheStamp {
                val obj = MultiRegionJsonObject(json)
                return CacheStamp(
                    size = obj.long("size"),
                    modifiedMillis = obj.long("modifiedMillis"),
                    fileKeyHash = obj.long("fileKeyHash"),
                )
            }
        }
    }

    private fun fileKeyHash(key: Any?): Long {
        if (key == null) return 0L
        val text = key.toString()
        var h = 1_469_598_103_934_665_603L
        for (ch in text) {
            h = (h xor ch.code.toLong()) * 1_099_511_628_211L
        }
        return h
    }

    /** In-memory + optional on-disk header cache (`HeaderCache`, decision 497 & 502). */
    internal class HeaderCache(private val directory: File?) {
        private val lock = Any()
        private val known = HashMap<String, Pair<CacheStamp, SaveOutcome<Header>>>()
        private var readCount = 0

        val reads: Int get() = synchronized(lock) { readCount }

        fun header(name: String, stamped: CacheStamp): SaveOutcome<Header>? {
            synchronized(lock) {
                val entry = known[name]
                if (entry != null && entry.first == stamped) return entry.second
            }
            val dir = directory ?: return null
            val cacheFile = File(dir, name)
            val kept = try {
                if (!cacheFile.isFile) return null
                val obj = MultiRegionJsonObject(MultiRegionJson.parse(cacheFile.readText()))
                val format = obj.int("format")
                if (format != HEADER_CACHE_FORMAT) return null
                val stamp = CacheStamp.fromJson(obj.value("stamp"))
                if (stamp != stamped) return null
                val header = Header.fromJson(obj.value("header"))
                if (header.saveVersion > SavedGameEngine.CURRENT_VERSION) return null
                header
            } catch (_: Exception) {
                return null
            }
            val outcome = SaveOutcome.Success(kept)
            synchronized(lock) { known[name] = stamped to outcome }
            return outcome
        }

        fun keep(header: SaveOutcome<Header>, name: String, stamped: CacheStamp?, read: Boolean) {
            synchronized(lock) {
                if (read) readCount += 1
                if (stamped != null) {
                    known[name] = stamped to header
                } else {
                    known.remove(name)
                }
            }
            val dir = directory ?: return
            val file = File(dir, name)
            if (stamped == null || header !is SaveOutcome.Success) {
                file.delete()
                return
            }
            try {
                file.parentFile?.mkdirs()
                val keptJson = MultiRegionJson.encode(
                    MultiRegionJson.obj(
                        "format" to MultiRegionJson.number(HEADER_CACHE_FORMAT.toLong()),
                        "stamp" to stamped.toJson(),
                        "header" to header.value.toJson(),
                    ),
                )
                writeAtomic(file, keptJson.encodeToByteArray())
            } catch (_: Exception) {
                file.delete()
            }
        }

        fun forget(allBut: Set<String>) {
            synchronized(lock) {
                known.entries.removeAll { (k, _) -> !k.contains('/') && k !in allBut }
            }
            val dir = directory ?: return
            val files = dir.list() ?: return
            for (file in files) {
                if (file.endsWith(".json") && file !in allBut) {
                    File(dir, file).delete()
                }
            }
        }
    }

    // endregion

    // region Pure naming, autosave-slot, row/version & sorting rules

    /** Sidecar name file for [name] (`SaveLibrary.nameFile(of:)`). */
    fun nameFile(name: String): String =
        (if (name.endsWith(".json")) name.removeSuffix(".json") else name) + NAME_SUFFIX

    /** Sidecar news log file for [name] (`SaveLibrary.newsFile(of:)`). */
    fun newsFile(name: String): String =
        (if (name.endsWith(".json")) name.removeSuffix(".json") else name) + NEWS_SUFFIX

    /** Whether [name] is the latest autosave or a numbered autosave slot (`SaveLibrary.isAutosave(_:)`). */
    fun isAutosave(name: String): Boolean = name == AUTOSAVE_FILE || slotNumber(name) != null

    /**
     * Slot number `n` of `autosave-<n>.json`, or `null` (`SaveLibrary.slotNumber(of:)`).
     * Mirrors Swift verbatim: ASCII digits only (`'0'..'9'`), non-empty, fitting in signed 64-bit `Int` (returns `Int?`).
     */
    fun slotNumber(name: String): Int? {
        if (!name.startsWith(SLOT_PREFIX) || !name.endsWith(".json")) return null
        val digits = name.substring(SLOT_PREFIX.length, name.length - ".json".length)
        if (digits.isEmpty() || !digits.all { it in '0'..'9' }) return null
        return digits.toIntOrNull()
    }

    /** Filename for autosave slot [number] (`SaveLibrary.slotFile(_:)`). */
    fun slotFile(number: Int): String = "$SLOT_PREFIX$number.json"

    /** Version number `n > 0` of `<n>.json` (not `.news.json`), or `null` (`SaveLibrary.versionNumber(of:)`). */
    fun versionNumber(file: String): Int? {
        if (!file.endsWith(".json") || file.endsWith(NEWS_SUFFIX)) return null
        val digits = file.removeSuffix(".json")
        if (digits.isEmpty() || !digits.all { it in '0'..'9' }) return null
        val number = digits.toIntOrNull() ?: return null
        return if (number > 0) number else null
    }

    /** Validates that [name] can name a manual save row (`SaveLibrary.validRow(_:)`). */
    fun validRow(name: String): String? {
        if (!name.endsWith(".json") ||
            name.endsWith(NEWS_SUFFIX) ||
            name.contains('/') ||
            name.startsWith('.') ||
            name == ".json" ||
            isAutosave(name)
        ) {
            return null
        }
        return name
    }

    /** Row that [name] belongs to: itself or `Versions/<stem>/<n|autosave>.json`; `null` for autosaves (`SaveLibrary.row(of:)`). */
    fun rowOf(name: String): String? {
        if (isAutosave(name)) return null
        val parts = name.split('/')
        if (parts.size == 3 &&
            parts[0] == VERSIONS_FOLDER &&
            (versionNumber(parts[2]) != null || parts[2] == AUTOSAVE_VERSION_NAME)
        ) {
            return validRow(parts[1] + ".json")
        }
        return validRow(name)
    }

    /** `Versions/<stem>` (`SaveLibrary.versionsPath(of:)`). */
    fun versionsPath(row: String): String = "$VERSIONS_FOLDER/${row.removeSuffix(".json")}"

    /** `Versions/<stem>/<number>.json` (`SaveLibrary.versionFile(_:of:)`). */
    fun versionFile(number: Int, row: String): String = "${versionsPath(row)}/$number.json"

    /** `Versions/<stem>/autosave.json` (`SaveLibrary.autosaveVersionFile(of:)`). */
    fun autosaveVersionFile(row: String): String = "${versionsPath(row)}/$AUTOSAVE_VERSION_NAME"

    private fun isSwiftNewline(cp: Int): Boolean =
        cp == 0x000A || cp == 0x000B || cp == 0x000C || cp == 0x000D ||
            cp == 0x0085 || cp == 0x2028 || cp == 0x2029

    private fun isSwiftWhitespaceOrNewline(cp: Int): Boolean =
        isSwiftNewline(cp) || cp == 0x0009 || cp == 0x0020 || cp == 0x00A0 ||
            cp == 0x1680 || cp in 0x2000..0x200A || cp == 0x202F || cp == 0x205F || cp == 0x3000

    /**
     * Cleans [text] into a single-line trimmed save name of at most [MAXIMUM_NAME_LENGTH]
     * characters, or `null` when empty (`SaveLibrary.cleanName(_:)`).
     */
    fun cleanName(text: String): String? {
        val parts = ArrayList<String>()
        val current = StringBuilder()
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            val step = Character.charCount(cp)
            if (isSwiftNewline(cp)) {
                if (current.isNotEmpty()) {
                    parts.add(current.toString())
                    current.setLength(0)
                }
            } else {
                current.appendCodePoint(cp)
            }
            i += step
        }
        if (current.isNotEmpty()) parts.add(current.toString())
        val joined = parts.joinToString(" ")
        var start = 0
        while (start < joined.length) {
            val cp = joined.codePointAt(start)
            if (!isSwiftWhitespaceOrNewline(cp)) break
            start += Character.charCount(cp)
        }
        var end = joined.length
        while (end > start) {
            val cp = joined.codePointBefore(end)
            if (!isSwiftWhitespaceOrNewline(cp)) break
            end -= Character.charCount(cp)
        }
        if (start >= end) return null
        val trimmed = joined.substring(start, end)
        val count = trimmed.codePointCount(0, trimmed.length)
        if (count <= MAXIMUM_NAME_LENGTH) return trimmed
        val cutIndex = trimmed.offsetByCodePoints(0, MAXIMUM_NAME_LENGTH)
        return trimmed.substring(0, cutIndex)
    }

    /**
     * Orders entries as `SaveLibrary.entries()` does (`SaveLibrary.listed(_:)`):
     * autosaves first, then newest `savedAt` first, then autosave latest/highest slot,
     * then ascending `id` (unreadable entries last, by `id`).
     */
    fun listed(entries: List<Entry>): List<Entry> = entries.sortedWith { lhs, rhs ->
        val lhsAuto = lhs.kind == Kind.AUTOSAVE
        val rhsAuto = rhs.kind == Kind.AUTOSAVE
        if (lhsAuto != rhsAuto) return@sortedWith if (lhsAuto) -1 else 1
        val leftDate = lhs.savedAt
        val rightDate = rhs.savedAt
        when {
            leftDate != null && rightDate != null && leftDate != rightDate -> rightDate.compareTo(leftDate)
            leftDate != null && rightDate == null -> -1
            leftDate == null && rightDate != null -> 1
            else -> {
                if (lhsAuto && rhsAuto && lhs.slot != rhs.slot) {
                    val ls = lhs.slot ?: Int.MAX_VALUE
                    val rs = rhs.slot ?: Int.MAX_VALUE
                    rs.compareTo(ls)
                } else {
                    lhs.id.compareTo(rhs.id)
                }
            }
        }
    }

    /**
     * Orders [entries] by [order] (`SaveLibrary.sorted(_:by:)`):
     * autosaves always group 0, readable manual saves group 1, unreadable manual saves group 2.
     */
    fun sorted(entries: List<Entry>, order: Order): List<Entry> {
        fun group(e: Entry): Int = when {
            e.kind == Kind.AUTOSAVE -> 0
            e.savedAt == null -> 2
            else -> 1
        }
        return entries.withIndex().sortedWith { lhs, rhs ->
            val left = lhs.value
            val right = rhs.value
            val gDiff = group(left).compareTo(group(right))
            if (gDiff != 0) return@sortedWith gDiff
            when (order) {
                Order.NEWEST -> Unit
                Order.OLDEST -> {
                    val a = left.savedAt
                    val b = right.savedAt
                    if (a != null && b != null && a != b) return@sortedWith a.compareTo(b)
                }

                Order.NAME -> {
                    val a = left.name.orEmpty()
                    val b = right.name.orEmpty()
                    if (a.isEmpty() != b.isEmpty()) return@sortedWith if (a.isNotEmpty()) -1 else 1
                    val cmp = naturalStandardCompare(a, b)
                    if (cmp != 0) return@sortedWith cmp
                }
            }
            lhs.index.compareTo(rhs.index)
        }.map { it.value }
    }

    /**
     * Deterministic natural Finder-style comparator approximating Foundation's
     * `localizedStandardCompare` without locale/ICU drift: case-insensitive ASCII
     * comparison with numeric runs compared numerically (`"Save 2" < "Save 10"`).
     */
    fun naturalStandardCompare(a: String, b: String): Int {
        var ia = 0
        var ib = 0
        var firstCaseDiff = 0
        while (ia < a.length && ib < b.length) {
            val ca = a[ia]
            val cb = b[ib]
            if (ca in '0'..'9' && cb in '0'..'9') {
                val startA = ia
                while (ia < a.length && a[ia] in '0'..'9') ia++
                val startB = ib
                while (ib < b.length && b[ib] in '0'..'9') ib++
                var nzA = startA
                while (nzA < ia && a[nzA] == '0') nzA++
                var nzB = startB
                while (nzB < ib && b[nzB] == '0') nzB++
                val lenA = ia - nzA
                val lenB = ib - nzB
                if (lenA != lenB) return lenA.compareTo(lenB)
                for (k in 0 until lenA) {
                    val d = a[nzA + k].compareTo(b[nzB + k])
                    if (d != 0) return d
                }
                val rawLenDiff = (ia - startA).compareTo(ib - startB)
                if (rawLenDiff != 0 && firstCaseDiff == 0) firstCaseDiff = rawLenDiff
            } else {
                val la = if (ca in 'A'..'Z') (ca.code + 32).toChar() else ca
                val lb = if (cb in 'A'..'Z') (cb.code + 32).toChar() else cb
                if (la != lb) return la.compareTo(lb)
                if (ca != cb && firstCaseDiff == 0) {
                    // Lowercase sorts before uppercase in Finder / ICU UCA default
                    firstCaseDiff = if (ca in 'a'..'z' && cb in 'A'..'Z') -1 else if (ca in 'A'..'Z' && cb in 'a'..'z') 1 else ca.compareTo(cb)
                }
                ia++
                ib++
            }
        }
        if (ia != a.length || ib != b.length) return (a.length - ia).compareTo(b.length - ib)
        return firstCaseDiff
    }

    // endregion

    // region Encoding / Decoding SaveFile, Header, AutosaveMap

    /** Encodes a save file (`SaveLibrary.encode(_:news:company:row:at:)`). */
    fun encode(
        world: GameWorldEngine.GameWorld,
        news: NewsLogData? = null,
        company: String? = null,
        row: String? = null,
        atEpochSeconds: Double,
    ): ByteArray = encodeFile(
        SaveFile(
            app = APP_NAME,
            savedAt = atEpochSeconds,
            summary = SaveSummary.fromWorld(world),
            world = world,
            news = news,
            company = company,
            row = row,
        ),
    )

    internal fun encodeFile(file: SaveFile): ByteArray {
        return try {
            val savedGameJson = SavedGameEngine.encode(SavedGameEngine.SavedGame(file.world)) {
                GameWorldCodableEngine.encodeToJson(it)
            }
            val root = MultiRegionJson.obj(
                "app" to MultiRegionJson.text(file.app),
                "savedAt" to MultiRegionJson.text(formatIso8601(file.savedAt)),
                "summary" to file.summary.toJson(),
                "game" to savedGameJson,
                "news" to file.news?.toJson(),
                "company" to file.company?.let(MultiRegionJson::text),
                "row" to file.row?.let(MultiRegionJson::text),
            )
            MultiRegionJson.encode(root).encodeToByteArray()
        } catch (_: Exception) {
            throw SaveLibraryException(SaveError.Damaged)
        }
    }

    /** Decodes a world from save bytes (`SaveLibrary.decode(_:)`). */
    fun decode(data: ByteArray): GameWorldEngine.GameWorld = decodeWithNews(data).first

    /** Decodes a world and optional news log (`SaveLibrary.decodeWithNews(_:)`). */
    fun decodeWithNews(data: ByteArray): Pair<GameWorldEngine.GameWorld, NewsLogData?> {
        val file = decodeFile(data)
        return file.world to file.news
    }

    /** Decodes the whole save file (`SaveLibrary.decodeFile(_:)`). */
    fun decodeFile(data: ByteArray): SaveFile {
        headerOf(data).getOrThrow()
        val root = try {
            MultiRegionJsonObject(MultiRegionJson.parse(data.decodeToString()))
        } catch (_: Exception) {
            throw SaveLibraryException(SaveError.Damaged)
        }
        return try {
            val app = root.text("app")
            val savedAt = parseIso8601(root.text("savedAt"))
                ?: throw SaveLibraryException(SaveError.Damaged)
            val summary = SaveSummary.fromJson(root.value("summary"))
            val savedGame = SavedGameEngine.decode(root.value("game"), worldMigrationHooks())
            val news = root.optional("news")?.let { NewsLogData.decodeRecoveredOrNull(it) }
            val company = (root.optional("company") as? JsonValue.Text)?.value
            val row = (root.optional("row") as? JsonValue.Text)?.value
            SaveFile(
                app = app,
                savedAt = savedAt,
                summary = summary,
                world = savedGame.world,
                news = news,
                company = company,
                row = row,
            )
        } catch (e: SaveLibraryException) {
            throw e
        } catch (_: Exception) {
            throw SaveLibraryException(SaveError.Damaged)
        }
    }

    private fun worldMigrationHooks(): SavedGameEngine.MigrationHooks<GameWorldEngine.GameWorld> =
        object : SavedGameEngine.MigrationHooks<GameWorldEngine.GameWorld> {
            override fun decodeWorld(
                json: JsonValue,
                moneyDecodingScale: Long,
                madeBeforeSpacing: Boolean,
            ): GameWorldEngine.GameWorld =
                GameWorldCodableEngine.decode(
                    json = json,
                    madeBeforeSpacing = madeBeforeSpacing,
                )

            override fun seedBoughtTilesRoads(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun convertHighSpeedFaresToNewTaiwanDollars(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun reclassifyNightMarkets(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun reclassifySightKinds(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun reclassifyHarbours(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun layGuideways(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
            override fun layGauges(world: GameWorldEngine.GameWorld): GameWorldEngine.GameWorld = world
        }

    fun headerOf(data: ByteArray): SaveOutcome<Header> {
        val scan = scanHeader(data, includeAutosaveMap = false) ?: return SaveOutcome.Failure(SaveError.NotASave)
        return headerFromScan(scan)
    }

    fun headerOfFile(file: File): SaveOutcome<Header>? {
        val scan = try {
            scanHeader(file, includeAutosaveMap = false)
        } catch (_: ScanIoException) {
            return null
        } catch (_: Exception) {
            return SaveOutcome.Failure(SaveError.NotASave)
        }
        return headerFromScan(scan)
    }

    internal fun headerFromScan(scan: ScanResult): SaveOutcome<Header> {
        val header = try {
            Header.fromJson(MultiRegionJson.parse(scan.headerJson.decodeToString()))
        } catch (_: Exception) {
            return SaveOutcome.Failure(SaveError.NotASave)
        }
        val problem = header.problem
        return if (problem != null) SaveOutcome.Failure(problem) else SaveOutcome.Success(header)
    }

    fun autosaveMapOfFile(file: File): SaveOutcome<SavedMap> {
        val scan = try {
            scanHeader(file, includeAutosaveMap = true)
        } catch (_: ScanIoException) {
            return SaveOutcome.Failure(SaveError.FileSystem)
        } catch (_: Exception) {
            return SaveOutcome.Failure(SaveError.NotASave)
        }
        val header = try {
            Header.fromJson(MultiRegionJson.parse(scan.headerJson.decodeToString()))
        } catch (_: Exception) {
            return SaveOutcome.Failure(SaveError.NotASave)
        }
        val problem = header.problem
        if (problem != null) return SaveOutcome.Failure(problem)
        if (header.saveVersion < 1 || scan.duplicateBoundsAndMap || scan.legacyMapFailure) {
            return SaveOutcome.Failure(SaveError.Damaged)
        }
        val mapBytes = scan.autosaveMapJson ?: return SaveOutcome.Failure(SaveError.Damaged)
        val world = try {
            SavedMap.fromJson(MultiRegionJson.parse(mapBytes.decodeToString()))
        } catch (_: Exception) {
            return SaveOutcome.Failure(SaveError.Damaged)
        }
        if (header.summary.realWorld == true && world.geoAnchor == null) {
            return SaveOutcome.Failure(SaveError.Damaged)
        }
        return SaveOutcome.Success(world)
    }

    /** Exports [world] to `<exportRoot>/Exports/<brand.english> <stamp>.<brand.saveExtension>` (`SaveLibrary.exportFile`). */
    fun exportFile(
        world: GameWorldEngine.GameWorld,
        news: NewsLogData? = null,
        company: String? = null,
        atEpochSeconds: Double,
        tempDirectory: File = File(System.getProperty("java.io.tmpdir") ?: "/tmp"),
        brand: Brand = NEUTRAL_BRAND,
    ): File {
        val data = encode(world = world, news = news, company = company, row = null, atEpochSeconds = atEpochSeconds)
        val folder = File(tempDirectory, "Exports")
        val target = File(folder, "${brand.english} ${stamp(atEpochSeconds)}.${brand.saveExtension}")
        try {
            folder.mkdirs()
            writeAtomic(target, data)
        } catch (_: Exception) {
            throw SaveLibraryException(SaveError.FileSystem)
        }
        return target
    }

    // endregion

    // region File I/O helpers

    private fun writeAtomic(target: File, data: ByteArray) {
        val parent = target.parentFile
        if (parent != null && !parent.exists() && !parent.mkdirs() && !parent.isDirectory) {
            throw IOException("Cannot create directory ${parent.path}")
        }
        val tmp = File(parent ?: File("."), ".tmp-${target.name}-${UUID.randomUUID()}")
        try {
            FileOutputStream(tmp).use { it.write(data) }
            try {
                Files.move(tmp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
            } catch (_: Exception) {
                Files.move(tmp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
        } catch (e: Exception) {
            tmp.delete()
            throw e
        }
    }

    private fun movePath(from: File, to: File) {
        if (!from.exists()) throw IOException("Source does not exist: ${from.path}")
        if (to.exists()) throw IOException("Destination already exists: ${to.path}")
        to.parentFile?.mkdirs()
        Files.move(from.toPath(), to.toPath())
    }

    private fun copyFile(from: File, to: File) {
        if (!from.isFile) throw IOException("Source file does not exist: ${from.path}")
        to.parentFile?.mkdirs()
        Files.copy(from.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING)
    }

    private fun deleteRecursively(file: File): Boolean {
        if (!file.exists()) return false
        return file.deleteRecursively()
    }

    // endregion

    // region SaveLibrary class (stateful folder manager)

    /**
     * Manages all saves inside [directory] (`SaveLibrary`, Stage C4 & decisions 184, 192, 497, 502, 1343, 1456, 1596, 1890).
     */
    class SaveLibrary(
        val directory: File,
        headersDirectory: File? = null,
        private val tempDirectory: File = File(System.getProperty("java.io.tmpdir") ?: "/tmp"),
        private val brand: Brand = NEUTRAL_BRAND,
        private val clock: () -> Double = { System.currentTimeMillis().toDouble() / 1_000.0 },
    ) {
        private val headers: HeaderCache = HeaderCache(headersDirectory)

        /** How many save files the library has scanned whole for headers (`SaveLibrary.headersRead`). */
        val headersRead: Int get() = headers.reads

        /** Test hook: members whose move fails inside [delete] (`SaveLibrary.failingMoves`). */
        val failingMoves: MutableSet<String> = HashSet()

        /** Test hook: members whose rollback move fails inside [delete] (`SaveLibrary.failingReturns`). */
        val failingReturns: MutableSet<String> = HashSet()

        private fun fileOf(name: String): File = File(directory, name)

        // MARK: Listing

        /** Lists every save in [directory] (`SaveLibrary.entries()`). */
        fun entries(): List<Entry> {
            tidyUp()
            val names = directory.list()?.toList().orEmpty()
            val saves = names.filter { it.endsWith(".json") && !it.endsWith(NEWS_SUFFIX) }
            headers.forget(saves.toSet())
            return listed(saves.map(::entryNamed))
        }

        /** Lists only autosaves (`SaveLibrary.autosaves()`). */
        fun autosaves(): List<Entry> = listed(autosaveFiles().map(::entryNamed))

        /** Newest loadable autosave (`SaveLibrary.newestAutosave()`). */
        fun newestAutosave(): Entry? = newestCandidates().firstOrNull { it.problem == null }

        private fun newestCandidates(): List<Entry> {
            val files = autosaveFiles()
            val highest = files.mapNotNull(::slotNumber).maxOrNull()?.let(::slotFile)
            val picked = listOfNotNull(AUTOSAVE_FILE, highest).filter { it in files }
            return listed(picked.map(::entryNamed))
        }

        private fun entryNamed(name: String): Entry {
            val kind = if (isAutosave(name)) Kind.AUTOSAVE else Kind.MANUAL
            val stamp = CacheStamp.of(fileOf(name))
            val header = cachedHeader(name, stamp)
                ?: return Entry.make(
                    id = name,
                    kind = kind,
                    savedAt = null,
                    summary = null,
                    problem = SaveError.FileSystem,
                    listedBytes = stamp?.size,
                )
            val given = playerName(name)
            val versions = if (kind == Kind.MANUAL) versionFiles(name).size else 0
            return when (header) {
                is SaveOutcome.Success -> Entry.make(
                    id = name,
                    kind = kind,
                    savedAt = header.value.savedAt,
                    summary = header.value.summary,
                    problem = null,
                    name = given,
                    row = header.value.row?.let(::validRow),
                    earlierVersions = versions,
                    listedVersion = header.value.saveVersion,
                    listedBytes = stamp?.size,
                )

                is SaveOutcome.Failure -> Entry.make(
                    id = name,
                    kind = kind,
                    savedAt = null,
                    summary = null,
                    problem = header.error,
                    name = given,
                    earlierVersions = versions,
                    listedBytes = stamp?.size,
                )
            }
        }

        private fun cachedHeader(name: String, stamp: CacheStamp?): SaveOutcome<Header>? {
            if (stamp != null) {
                val known = headers.header(name, stamp)
                if (known != null) return known
            }
            val header = headerOfFile(fileOf(name)) ?: return null
            headers.keep(header, name, stamp, read = true)
            return header
        }

        // MARK: Names

        private fun playerName(file: String): String? {
            val f = fileOf(nameFile(file))
            if (!f.isFile) return null
            val text = try { f.readText(Charsets.UTF_8) } catch (_: Exception) { return null }
            return cleanName(text)
        }

        /** Renames a manual save (decision 184) (`SaveLibrary.rename(_:to:)`). */
        fun rename(entry: Entry, to: String): Entry {
            if (entry.kind != Kind.MANUAL) throw SaveLibraryException(SaveError.FileSystem)
            val file = fileOf(nameFile(entry.id))
            val cleaned = cleanName(to)
            try {
                if (cleaned != null) {
                    writeAtomic(file, cleaned.encodeToByteArray())
                } else if (file.exists()) {
                    if (!file.delete()) throw IOException("Could not delete name file.")
                }
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            return Entry.make(
                id = entry.id,
                kind = entry.kind,
                savedAt = entry.savedAt,
                summary = entry.summary,
                problem = entry.problem,
                name = cleaned,
                row = entry.row,
                earlierVersions = entry.earlierVersions,
                listedVersion = entry.listedVersion,
                listedBytes = entry.listedBytes,
            )
        }

        // MARK: Loading and saving

        /** Loads the world in [entry] (`SaveLibrary.load(_:)`). */
        fun load(entry: Entry): GameWorldEngine.GameWorld {
            val data = try {
                fileOf(entry.id).readBytes()
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            return decode(data)
        }

        /** Saves [world] as autosave or manual save (`SaveLibrary.save(_:news:as:at:named:row:)`). */
        fun save(
            world: GameWorldEngine.GameWorld,
            news: NewsLogData? = null,
            kind: Kind,
            atEpochSeconds: Double,
            named: String? = null,
            row: String? = null,
        ): Entry {
            val validRow = row?.let(::validRow)
            val name = if (kind == Kind.AUTOSAVE) AUTOSAVE_FILE else (validRow ?: freeName(atEpochSeconds))
            val writtenBytes: Long
            try {
                directory.mkdirs()
                val staged = if (kind == Kind.MANUAL) stageVersion(name) else false
                try {
                    val data = encode(
                        world = world,
                        news = null,
                        company = null,
                        row = if (kind == Kind.AUTOSAVE) validRow else null,
                        atEpochSeconds = atEpochSeconds,
                    )
                    writeAtomic(fileOf(name), data)
                    writtenBytes = data.size.toLong()
                } catch (e: Exception) {
                    if (staged) unstageVersion(name)
                    throw e
                }
                if (staged) {
                    try { commitVersion(name) } catch (_: Exception) {}
                }
            } catch (e: SaveLibraryException) {
                throw e
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            if (news != null) {
                try {
                    writeAtomic(fileOf(newsFile(name)), MultiRegionJson.encode(news.toJson()).encodeToByteArray())
                } catch (_: Exception) {}
            }
            val summary = SaveSummary.fromWorld(world)
            val header = Header(
                app = APP_NAME,
                savedAt = atEpochSeconds,
                summary = summary,
                saveVersion = SavedGameEngine.CURRENT_VERSION,
                row = if (kind == Kind.AUTOSAVE) validRow else null,
            ).asRead
            headers.keep(SaveOutcome.Success(header), name, CacheStamp.of(fileOf(name)), read = false)
            val entry = Entry.make(
                id = name,
                kind = kind,
                savedAt = atEpochSeconds,
                summary = summary,
                problem = null,
                name = playerName(name),
                row = validRow,
                earlierVersions = if (kind == Kind.MANUAL) versionFiles(name).size else 0,
                listedVersion = SavedGameEngine.CURRENT_VERSION,
                listedBytes = writtenBytes,
            )
            if (kind != Kind.MANUAL || named == null) return entry
            return try {
                rename(entry, named)
            } catch (_: Exception) {
                entry
            }
        }

        /** Writes the next rotating autosave slot (`SaveLibrary.saveAutosaveSlot`, decisions 192 & 1343). */
        fun saveAutosaveSlot(
            world: GameWorldEngine.GameWorld,
            news: NewsLogData? = null,
            atEpochSeconds: Double,
            row: String? = null,
            sparing: String? = null,
        ): SlotWrite {
            if (GameWorldCodableEngine.invariantViolation(world) != null) {
                throw SaveLibraryException(SaveError.Damaged)
            }
            val validRow = row?.let(::validRow)
            val data = encode(world = world, news = null, company = null, row = validRow, atEpochSeconds = atEpochSeconds)
            val name = slotFile(nextSlot())
            try {
                directory.mkdirs()
                writeAtomic(fileOf(name), data)
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            if (news != null) {
                try {
                    writeAtomic(fileOf(newsFile(name)), MultiRegionJson.encode(news.toJson()).encodeToByteArray())
                } catch (_: Exception) {}
            }
            val removed = pruneSlots(sparing?.let(::slotNumber))
            return SlotWrite(
                entry = Entry.make(
                    id = name,
                    kind = Kind.AUTOSAVE,
                    savedAt = atEpochSeconds,
                    summary = SaveSummary.fromWorld(world),
                    problem = null,
                    row = validRow,
                    listedVersion = SavedGameEngine.CURRENT_VERSION,
                    listedBytes = data.size.toLong(),
                ),
                removed = removed,
            )
        }

        /** Moves `autosave.json` to the next slot (`SaveLibrary.keepLatestAutosaveInSlot`). */
        fun keepLatestAutosaveInSlot(sparing: String? = null) {
            val latest = fileOf(AUTOSAVE_FILE)
            if (!latest.exists()) return
            val name = slotFile(nextSlot())
            try {
                movePath(latest, fileOf(name))
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            try { movePath(fileOf(newsFile(AUTOSAVE_FILE)), fileOf(newsFile(name))) } catch (_: Exception) {}
            pruneSlots(sparing?.let(::slotNumber))
        }

        /** Moves `autosave.json` aside from the rotating slots (`SaveLibrary.keepLatestAutosaveApart`, decision 1343). */
        fun keepLatestAutosaveApart() {
            val latest = fileOf(AUTOSAVE_FILE)
            if (!latest.exists()) return
            val held = entryNamed(AUTOSAVE_FILE)
            val row = held.row
            if (held.problem == null && row != null && fileOf(row).exists()) {
                try {
                    keepInRow(held, row)
                    latest.delete()
                    fileOf(newsFile(AUTOSAVE_FILE)).delete()
                    return
                } catch (e: SaveLibraryException) {
                    if (e.error != SaveError.Damaged) throw e
                }
            }
            val name = freeName(held.savedAt ?: clock())
            try {
                movePath(latest, fileOf(name))
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            try { movePath(fileOf(newsFile(AUTOSAVE_FILE)), fileOf(newsFile(name))) } catch (_: Exception) {}
        }

        /** Current file stamp of `autosave.json` (`SaveLibrary.latestAutosaveStamp()`). */
        fun latestAutosaveStamp(): AutosaveStamp? {
            val latest = fileOf(AUTOSAVE_FILE)
            if (!latest.exists()) return null
            val attrs = try {
                Files.readAttributes(latest.toPath(), BasicFileAttributes::class.java)
            } catch (_: Exception) {
                return null
            }
            return AutosaveStamp(
                fileNumber = fileKeyHash(attrs.fileKey()),
                size = attrs.size(),
                modifiedEpochSeconds = attrs.lastModifiedTime().toMillis().toDouble() / 1_000.0,
            )
        }

        /** Reads only the map metadata of `autosave.json` (`SaveLibrary.latestAutosave(known:)`). */
        fun latestAutosave(known: GameWorldEngine.GameWorld? = null): LatestAutosave? {
            val stamp = latestAutosaveStamp() ?: return null
            if (known != null) return LatestAutosave(stamp = stamp, map = SaveOutcome.Success(SavedMap.fromWorld(known)))
            return LatestAutosave(stamp = stamp, map = autosaveMapOfFile(fileOf(AUTOSAVE_FILE)))
        }

        /** Archives newest autosave (and any broken candidate) before a fresh game (`SaveLibrary.archiveAutosave()`). */
        fun archiveAutosave(): Entry? {
            val candidates = newestCandidates()
            val newest = candidates.firstOrNull { it.problem == null }
            val kept = candidates.filter { it == newest || it.problem != null }.mapTo(HashSet()) { it.id }
            val files = autosaveFiles()
            var keptIn: String? = null
            for (entry in candidates) {
                if (entry.id !in kept) continue
                val row = entry.row
                if (entry == newest && row != null && fileOf(row).exists()) {
                    keptIn = keepInRow(entry, row)
                    continue
                }
                val name = freeName(entry.savedAt ?: clock())
                try {
                    movePath(fileOf(entry.id), fileOf(name))
                } catch (_: Exception) {
                    throw SaveLibraryException(SaveError.FileSystem)
                }
                if (entry == newest) keptIn = name
                try { movePath(fileOf(newsFile(entry.id)), fileOf(newsFile(name))) } catch (_: Exception) {}
            }
            for (name in files) {
                if (name !in kept || (newest?.id == name && newest.row != null)) {
                    fileOf(name).delete()
                    fileOf(newsFile(name)).delete()
                }
            }
            val n = newest ?: return null
            val target = keptIn ?: return null
            return Entry.make(id = target, kind = Kind.MANUAL, savedAt = n.savedAt, summary = n.summary, problem = null)
        }

        /** Reads the news log beside [entry], recovering partial data if damaged (`SaveLibrary.news(for:)`). */
        fun news(entry: Entry): NewsLogData {
            val file = fileOf(newsFile(entry.id))
            if (!file.isFile) return NewsLogData.EMPTY
            val bytes = try { file.readBytes() } catch (_: Exception) { return NewsLogData.EMPTY }
            return NewsLogData.recovering(bytes)
        }

        /** Exports [entry] as a shareable file (`SaveLibrary.exportFile(of:)`). */
        fun exportFile(entry: Entry): File =
            exportFile(
                world = load(entry),
                news = news(entry),
                company = null,
                atEpochSeconds = entry.savedAt ?: clock(),
                tempDirectory = tempDirectory,
                brand = brand,
            )

        // MARK: Atomic Deletion & tidyUp (decision 502)

        fun delete(entry: Entry) = delete(listOf(entry))

        /** Deletes [entries] all-or-nothing, rolling back on any move failure (`SaveLibrary.delete(_:)`). */
        fun delete(entries: List<Entry>) {
            val aside = File(fileOf(DELETING_FOLDER), UUID.randomUUID().toString())
            val moved = ArrayList<Triple<File, File, String>>()
            try {
                aside.mkdirs()
                for ((index, entry) in entries.withIndex()) {
                    val folder = File(aside, index.toString())
                    folder.mkdirs()
                    val members = ArrayList<String>(4)
                    members.add(entry.id)
                    members.add(newsFile(entry.id))
                    members.add(nameFile(entry.id))
                    if (entry.kind == Kind.MANUAL && entry.row != null && entry.row == entry.id) {
                        members.add(versionsPath(entry.row))
                    }
                    for ((number, member) in members.withIndex()) {
                        val from = fileOf(member)
                        if (number != 0 && !from.exists()) continue
                        val to = File(folder, member)
                        to.parentFile?.mkdirs()
                        if (member in failingMoves) throw SaveLibraryException(SaveError.FileSystem)
                        movePath(from, to)
                        moved.add(Triple(from, to, member))
                    }
                }
            } catch (_: Exception) {
                var allBack = true
                for ((from, to, member) in moved.asReversed()) {
                    try {
                        if (member in failingReturns) throw SaveLibraryException(SaveError.FileSystem)
                        movePath(to, from)
                    } catch (_: Exception) {
                        allBack = false
                    }
                }
                if (allBack) removeSetAside(aside)
                throw SaveLibraryException(SaveError.FileSystem)
            }
            removeSetAside(aside)
        }

        private fun removeSetAside(aside: File) {
            val done = File(aside.parentFile, DONE_PREFIX + aside.name)
            val renamed = try {
                movePath(aside, done)
                true
            } catch (_: Exception) {
                false
            }
            if (renamed) {
                deleteRecursively(done)
            } else {
                deleteRecursively(aside)
            }
            removeIfEmpty(fileOf(DELETING_FOLDER))
        }

        private fun removeIfEmpty(folder: File) {
            if (folder.isDirectory && folder.list()?.isEmpty() == true) {
                folder.delete()
            }
        }

        private fun tidyUp() {
            val deleting = fileOf(DELETING_FOLDER)
            for (aside in deleting.list().orEmpty()) {
                val folder = File(deleting, aside)
                if (aside.startsWith(DONE_PREFIX)) {
                    deleteRecursively(folder)
                    continue
                }
                for (index in folder.list().orEmpty()) {
                    val entryDir = File(folder, index)
                    val members = ArrayList<String>()
                    for (item in entryDir.list().orEmpty()) {
                        if (item != VERSIONS_FOLDER) members.add(item)
                    }
                    val versions = File(entryDir, VERSIONS_FOLDER)
                    for (stem in versions.list().orEmpty()) {
                        members.add("$VERSIONS_FOLDER/$stem")
                    }
                    for (member in members) {
                        val dest = fileOf(member)
                        if (!dest.exists()) {
                            try {
                                dest.parentFile?.mkdirs()
                                movePath(File(entryDir, member), dest)
                            } catch (_: Exception) {}
                        }
                    }
                    removeIfEmpty(versions)
                    removeIfEmpty(entryDir)
                }
                removeIfEmpty(folder)
            }
            removeIfEmpty(deleting)
            val versions = fileOf(VERSIONS_FOLDER)
            for (stem in versions.list().orEmpty()) {
                if (!fileOf("$stem.json").exists()) {
                    deleteRecursively(File(versions, stem))
                }
            }
        }

        // MARK: Rows & versions (decision 502)

        private fun versionNumbers(row: String): List<Int> {
            if (validRow(row) == null) return emptyList()
            val files = fileOf(versionsPath(row)).list()?.toList().orEmpty()
            return files.mapNotNull(::versionNumber).sorted()
        }

        private fun versionFiles(row: String): List<String> {
            if (validRow(row) == null) return emptyList()
            val numbered = versionNumbers(row).map { versionFile(it, row) }
            val left = autosaveVersionFile(row)
            return if (fileOf(left).exists()) numbered + left else numbered
        }

        /** Earlier versions of [entry]'s row, newest first (`SaveLibrary.earlierVersions(of:)`). */
        fun earlierVersions(entry: Entry): List<Entry> {
            val row = entry.row
            if (entry.kind != Kind.MANUAL || row == null) return emptyList()
            val versions = versionFiles(row).map { entryOfVersion(it, row) }
            return versions.withIndex().sortedWith { a, b ->
                val x = a.value.savedAt
                val y = b.value.savedAt
                when {
                    x != null && y != null && x != y -> y.compareTo(x)
                    x != null && y == null -> -1
                    x == null && y != null -> 1
                    else -> a.index.compareTo(b.index)
                }
            }.map { it.value }
        }

        private fun entryOfVersion(name: String, row: String): Entry {
            val stamp = CacheStamp.of(fileOf(name))
            val scanned = headerOfFile(fileOf(name))
                ?: return Entry.make(
                    id = name,
                    kind = Kind.MANUAL,
                    savedAt = null,
                    summary = null,
                    problem = SaveError.FileSystem,
                    listedBytes = stamp?.size,
                )
            return when (scanned) {
                is SaveOutcome.Success -> Entry.make(
                    id = name,
                    kind = Kind.MANUAL,
                    savedAt = scanned.value.savedAt,
                    summary = scanned.value.summary,
                    problem = null,
                    name = playerName(row),
                    listedVersion = scanned.value.saveVersion,
                    listedBytes = stamp?.size,
                )

                is SaveOutcome.Failure -> Entry.make(
                    id = name,
                    kind = Kind.MANUAL,
                    savedAt = null,
                    summary = null,
                    problem = scanned.error,
                    name = playerName(row),
                    listedBytes = stamp?.size,
                )
            }
        }

        private fun incomingOf(row: String): Pair<File, File> {
            val folder = fileOf(versionsPath(row))
            return File(folder, "incoming.json") to File(folder, "incoming$NEWS_SUFFIX")
        }

        private fun stageVersion(row: String): Boolean {
            try {
                commitVersion(row)
            } catch (_: Exception) {
                unstageVersion(row)
            }
            val current = fileOf(row)
            if (!current.exists()) {
                deleteRecursively(fileOf(versionsPath(row)))
                return false
            }
            val keptFile = fileOf(versionFile(1, row))
            if (keptFile.exists() && (equalStreams(keptFile, rhs = current) || holdSameGame(keptFile, current))) {
                return false
            }
            val (incomingSave, incomingNews) = incomingOf(row)
            incomingSave.parentFile?.mkdirs()
            incomingNews.delete()
            val curNews = fileOf(newsFile(row))
            if (curNews.isFile) {
                try { copyFile(curNews, incomingNews) } catch (_: Exception) {}
            }
            val staged = File(incomingSave.parentFile, "staging.json")
            staged.delete()
            copyFile(current, staged)
            incomingSave.delete()
            movePath(staged, incomingSave)
            return true
        }

        private fun unstageVersion(row: String) {
            val (incomingSave, incomingNews) = incomingOf(row)
            incomingSave.delete()
            incomingNews.delete()
        }

        private fun commitVersion(row: String) {
            val (incomingSave, incomingNews) = incomingOf(row)
            if (!incomingSave.exists()) return
            val older = VERSIONS_KEPT - 1
            if (older <= 0) {
                unstageVersion(row)
                return
            }
            fun vFile(n: Int): File = fileOf(versionFile(n, row))
            fun vNews(n: Int): File = fileOf(newsFile(versionFile(n, row)))
            if (vFile(1).exists()) {
                for (n in versionNumbers(row).asReversed()) {
                    if (n >= older) {
                        if (!vFile(n).delete()) throw IOException("Failed to remove old version $n")
                        vNews(n).delete()
                    }
                }
                for (n in versionNumbers(row).asReversed()) {
                    movePath(vFile(n), vFile(n + 1))
                    vNews(n + 1).delete()
                    if (vNews(n).exists()) {
                        try { movePath(vNews(n), vNews(n + 1)) } catch (_: Exception) {}
                    }
                }
            }
            vNews(1).delete()
            if (incomingNews.exists()) {
                try { movePath(incomingNews, vNews(1)) } catch (_: Exception) {}
            }
            movePath(incomingSave, vFile(1))
        }

        /** Keeps this device's copy as earlier version 1 before sync replacement (`SaveLibrary.keepBeforeReplacing(_:)`). */
        fun keepBeforeReplacing(name: String) {
            val row = validRow(name) ?: return
            if (stageVersion(row)) commitVersion(row)
        }

        /** Moves a row's versions and updates autosave row pointers after conflict (`SaveLibrary.moveRow(from:to:)`). */
        fun moveRow(from: String, to: String) {
            val f = validRow(from) ?: return
            val t = validRow(to) ?: return
            if (f == t) return
            val versions = fileOf(versionsPath(f))
            if (versions.exists()) {
                val moved = fileOf(versionsPath(t))
                deleteRecursively(moved)
                movePath(versions, moved)
            }
            for (name in autosaveFiles()) {
                val data = try { fileOf(name).readBytes() } catch (_: Exception) { continue }
                val file = try { decodeFile(data) } catch (_: Exception) { continue }
                if (file.row != f) continue
                val renamed = encodeFile(file.copy(row = t))
                writeAtomic(fileOf(name), renamed)
            }
        }

        private fun keepInRow(entry: Entry, row: String): String {
            val source = fileOf(entry.id)
            if (!source.isFile || !source.canRead()) throw SaveLibraryException(SaveError.FileSystem)
            val held = HeldSave(source)
            for (name in listOf(row) + versionFiles(row)) {
                val heldFile = fileOf(name)
                if (!heldFile.exists()) continue
                val kept = HeldSave(heldFile)
                if (holdSameGame(held, kept)) return name
            }
            val data = try {
                source.readBytes()
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            val name = autosaveVersionFile(row)
            try {
                val file = decodeFile(data)
                val versionData = encodeFile(
                    SaveFile(
                        app = file.app,
                        savedAt = file.savedAt,
                        summary = file.summary,
                        world = file.world,
                        news = null,
                        company = null,
                        row = null,
                    ),
                )
                fileOf(versionsPath(row)).mkdirs()
                writeAtomic(fileOf(name), versionData)
                fileOf(newsFile(name)).delete()
                val srcNews = fileOf(newsFile(entry.id))
                if (srcNews.isFile) {
                    try { copyFile(srcNews, fileOf(newsFile(name))) } catch (_: Exception) {}
                }
            } catch (e: SaveLibraryException) {
                throw e
            } catch (_: Exception) {
                throw SaveLibraryException(SaveError.FileSystem)
            }
            return name
        }

        // MARK: Autosave slot helpers & row allocation

        private fun autosaveFiles(): List<String> =
            directory.list()?.filter(::isAutosave).orEmpty()

        private fun slotNumbers(): List<Int> =
            autosaveFiles().mapNotNull(::slotNumber).sorted()

        private fun nextSlot(): Int = (slotNumbers().lastOrNull() ?: 0) + 1

        private fun pruneSlots(spared: Int? = null): List<String> {
            val numbers = slotNumbers()
            val kept = ArrayList(if (numbers.size <= AUTOSAVE_SLOTS) numbers else numbers.takeLast(AUTOSAVE_SLOTS))
            if (spared != null && spared in numbers && spared !in kept && kept.isNotEmpty()) {
                kept.removeAt(0)
                kept.add(spared)
            }
            val removed = numbers.filter { it !in kept }.map(::slotFile)
            for (name in removed) {
                fileOf(name).delete()
                fileOf(newsFile(name)).delete()
                fileOf(nameFile(name)).delete()
            }
            return removed
        }

        /** Allocates a free manual row filename (`SaveLibrary.newRow(at:besides:)`). */
        fun newRow(atEpochSeconds: Double, besides: List<String> = emptyList()): String =
            freeName(atEpochSeconds, besides)

        private fun freeName(atEpochSeconds: Double, besides: List<String> = emptyList()): String {
            val stem = "save-${stamp(atEpochSeconds)}"
            var name = "$stem.json"
            var number = 2
            while (fileOf(name).exists() || name in besides) {
                name = "$stem-$number.json"
                number += 1
            }
            return name
        }
    }

    // endregion
}
