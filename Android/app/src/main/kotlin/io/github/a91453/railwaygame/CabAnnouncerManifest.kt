package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phrase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Segment
import io.github.a91453.railwaygame.CabAnnouncerEngine.SpeechLanguage
import io.github.a91453.railwaygame.CabAnnouncerEngine.StationAudioContext
import io.github.a91453.railwaygame.RailDiscoveryEngine.Coordinate
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import io.github.a91453.railwaygame.RailDiscoveryEngine.SwiftText
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2487: pure Kotlin cabin announcer asset manifest parser, multi-region
 * station audio index, and common phrase path resolver (zero `android.*` /
 * `androidx.*` imports), aligned 1:1 with iOS `CabAnnouncerAudio.swift` and
 * `CabStationAudioLibrary.swift`.
 *
 * Packaging layout across the five real-world regions:
 * - Common phrases (87 clips across 5 languages): `CabAnnouncer/<bcp47>/<slot>.m4a`
 * - Taiwan stations (`bundleFiles`): `CabStations/taiwan/manifest.json` + individual `.m4a`
 * - Overseas stations (`packedBinary` in regional packs):
 *   `{fukuoka,hongkong,kansai,rovaniemi}/cab_stations_index.json` + `cab_stations.bin`
 */
internal object CabAnnouncerManifest {
    /** Root folder for bundled 5-language common PA phrases (`CabAnnouncerAudio.resourceRootDirectory`). */
    const val PHRASE_RESOURCE_ROOT: String = "CabAnnouncer"

    /** Root folder for file-backed station audio (`CabStationAudioLibrary.resourceRootDirectory`). */
    const val STATION_RESOURCE_ROOT: String = "CabStations"

    /** Taiwan subfolder under [STATION_RESOURCE_ROOT]. */
    const val TAIWAN_SUBDIRECTORY: String = "taiwan"

    /** Manifest filename inside Taiwan's file-backed station audio folder. */
    const val TAIWAN_MANIFEST_FILE_NAME: String = "manifest.json"

    /** Index filename inside each overseas region's pack. */
    const val OVERSEAS_INDEX_FILE_NAME: String = "cab_stations_index.json"

    /** Packed binary audio blob filename inside each overseas region's pack. */
    const val OVERSEAS_BINARY_FILE_NAME: String = "cab_stations.bin"

    /** Default map-pack assets prefix for overseas packed binaries. */
    const val MAP_PACKS_ASSET_ROOT: String = "mappacks"

    /** iOS `GameAudio.cabAnnouncementVolume`: PA loudness before the user's effects slider. */
    const val CAB_ANNOUNCEMENT_BASE_VOLUME: Float = 0.72f

    /** iOS `GameAudio.cabChimeVolume`: gentle 1-bar chime sitting under spoken announcements. */
    const val CAB_CHIME_BASE_VOLUME: Float = 0.42f

    /** iOS `CabChime.speechLeadInSeconds`: 1.25 s lead-in after chime onset before voice starts. */
    const val CAB_CHIME_LEAD_IN_MS: Long = 1_250L

    /** iOS `CabPAFilterSpec` acoustic shaping constants. */
    const val PA_HIGH_PASS_HZ: Float = 280f
    const val PA_LOW_PASS_HZ: Float = 3_600f
    const val PA_FILTER_BANDWIDTH_OCTAVES: Float = 0.7f
    const val PA_REVERB_WET_DRY_MIX_PERCENT: Float = 12f
    const val PA_BUS_SAMPLE_RATE_HZ: Int = 48_000

    private const val EARTH_RADIUS_METRES: Double = 6_378_137.0
    private val SAFE_SLOT_REGEX = Regex("^[A-Za-z0-9][A-Za-z0-9_-]*$")
    private val HEX_DIGITS = charArrayOf('0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f')

    private val PHRASE_BY_RAW_VALUE: Map<String, Phrase> = Phrase.entries.associateBy { it.rawValue }

    private val SPEECH_LANGUAGE_BY_TAG: Map<String, SpeechLanguage> = buildMap {
        for (lang in SpeechLanguage.entries) {
            put(normalizeLocaleTag(lang.bcp47), lang)
        }
    }

    /** Storage layout declared by a region's station audio manifest (`manifest.storage`). */
    enum class StorageKind(val rawValue: String) {
        BUNDLE_FILES("bundleFiles"),
        PACKED_BINARY("packedBinary"),
        ;

        companion object {
            fun fromRaw(raw: String): StorageKind? = entries.firstOrNull { it.rawValue == raw.trim() }
        }
    }

    /** Regional packaging specification mapping a [Region] to its manifest and folder names. */
    data class RegionAudioSpec(
        val region: Region,
        val manifestRegion: String,
        val packFolder: String,
        val storage: StorageKind,
        val manifestFileName: String,
    )

    private val REGION_SPECS: Map<Region, RegionAudioSpec> = mapOf(
        Region.TAIWAN to RegionAudioSpec(
            region = Region.TAIWAN,
            manifestRegion = "taiwan",
            packFolder = TAIWAN_SUBDIRECTORY,
            storage = StorageKind.BUNDLE_FILES,
            manifestFileName = TAIWAN_MANIFEST_FILE_NAME,
        ),
        Region.KYUSHU to RegionAudioSpec(
            region = Region.KYUSHU,
            manifestRegion = "fukuoka",
            packFolder = "fukuoka",
            storage = StorageKind.PACKED_BINARY,
            manifestFileName = OVERSEAS_INDEX_FILE_NAME,
        ),
        Region.KANSAI to RegionAudioSpec(
            region = Region.KANSAI,
            manifestRegion = "kansai",
            packFolder = "kansai",
            storage = StorageKind.PACKED_BINARY,
            manifestFileName = OVERSEAS_INDEX_FILE_NAME,
        ),
        Region.HONG_KONG to RegionAudioSpec(
            region = Region.HONG_KONG,
            manifestRegion = "hongkong",
            packFolder = "hongkong",
            storage = StorageKind.PACKED_BINARY,
            manifestFileName = OVERSEAS_INDEX_FILE_NAME,
        ),
        Region.ROVANIEMI to RegionAudioSpec(
            region = Region.ROVANIEMI,
            manifestRegion = "rovaniemi",
            packFolder = "rovaniemi",
            storage = StorageKind.PACKED_BINARY,
            manifestFileName = OVERSEAS_INDEX_FILE_NAME,
        ),
    )

    /** One pre-recorded station-name clip entry from `manifest.json` / `cab_stations_index.json`. */
    data class StationClipEntry(
        val stationKey: String,
        val language: SpeechLanguage,
        val file: String,
        val writtenText: String,
        val aliases: List<String>,
        val sizeBytes: Long,
        val durationSec: Double,
        val sha256: String,
        val offset: Long? = null,
        val length: Long? = null,
        val systems: List<String> = emptyList(),
        val latitude: Double? = null,
        val longitude: Double? = null,
    ) {
        /** Duration rounded to whole milliseconds, never negative. */
        val durationMillis: Long
            get() = if (durationSec.isFinite() && durationSec > 0.0) {
                (durationSec * 1_000.0).roundToLong().coerceAtLeast(0L)
            } else {
                0L
            }

        /** Packed byte slice length (prefers explicit `length`, falls back to `sizeBytes`). */
        val effectiveLengthBytes: Long
            get() = length ?: sizeBytes

        /** Finite WGS-84 coordinate if both latitude and longitude are present and in range. */
        val coordinate: Coordinate?
            get() {
                val lat = latitude ?: return null
                val lon = longitude ?: return null
                return if (lat.isFinite() && lon.isFinite() && lat in -90.0..90.0 && lon in -180.0..180.0) {
                    Coordinate(lat, lon)
                } else {
                    null
                }
            }

        /** Whether this entry's packed slice fits cleanly inside a `cab_stations.bin` of [binarySizeBytes]. */
        fun hasValidPackedSlice(binarySizeBytes: Long): Boolean {
            val start = offset ?: return false
            val span = effectiveLengthBytes
            if (start < 0L || span <= 0L || binarySizeBytes <= 0L) return false
            return start <= binarySizeBytes && span <= binarySizeBytes - start
        }
    }

    /** Parsed station audio manifest for one region. */
    data class StationManifest(
        val version: Int,
        val region: String,
        val storage: StorageKind,
        val fileCount: Int,
        val totalBytes: Long,
        val entries: List<StationClipEntry>,
    ) {
        val resolvedRegion: Region? get() = regionFromManifestId(region)
    }

    /** Resolved station audio target ready for playback or asset extraction. */
    data class ResolvedStationClip(
        val region: Region,
        val storage: StorageKind,
        val entry: StationClipEntry,
        val assetPath: String,
        val relativeFile: String,
        val byteOffset: Long?,
        val byteLength: Long,
        val durationMillis: Long,
        val sha256: String,
    )

    // region Region & common phrase path helpers

    fun specFor(region: Region): RegionAudioSpec = REGION_SPECS.getValue(region)

    fun regionFromManifestId(raw: String): Region? = when (SwiftText.lowercased(SwiftText.trimmed(raw))) {
        "taiwan" -> Region.TAIWAN
        "fukuoka", "kyushu" -> Region.KYUSHU
        "kansai", "jp-kansai" -> Region.KANSAI
        "hongkong", "hong_kong" -> Region.HONG_KONG
        "rovaniemi" -> Region.ROVANIEMI
        else -> null
    }

    /** Audio filename including `.m4a` extension (`CabSpeechPhrase.fileName`). */
    fun phraseFileName(phrase: Phrase): String = "${phrase.rawValue}.m4a"

    /** Relative path inside `CabAnnouncer/` (`"<bcp47>/<slot>.m4a"`, `CabSpeechPhrase.relativePath`). */
    fun phraseRelativePath(phrase: Phrase): String = "${phrase.language.bcp47}/${phraseFileName(phrase)}"

    /** Full asset path for a typed [Phrase] (`"CabAnnouncer/<bcp47>/<slot>.m4a"`). */
    fun phraseAssetPath(phrase: Phrase, rootDir: String = PHRASE_RESOURCE_ROOT): String {
        val cleanRoot = normalizeRootPrefix(rootDir)
        return if (cleanRoot.isEmpty()) phraseRelativePath(phrase) else "$cleanRoot/${phraseRelativePath(phrase)}"
    }

    /** Looks up a typed [Phrase] by its canonical raw slot identifier, or `null`. */
    fun phraseByRawValue(rawValue: String): Phrase? = PHRASE_BY_RAW_VALUE[SwiftText.trimmed(rawValue)]

    /**
     * Resolves an asset path by raw slot ID and [language] (`CabAnnouncerAudio.url(forSlot:language:)`),
     * returning `null` if [slotId] is blank or contains unsafe path characters.
     */
    fun phraseAssetPath(
        slotId: String,
        language: SpeechLanguage,
        rootDir: String = PHRASE_RESOURCE_ROOT,
    ): String? {
        val cleanSlot = SwiftText.trimmed(slotId)
        if (!SAFE_SLOT_REGEX.matches(cleanSlot)) return null
        val cleanRoot = normalizeRootPrefix(rootDir)
        val rel = "${language.bcp47}/$cleanSlot.m4a"
        return if (cleanRoot.isEmpty()) rel else "$cleanRoot/$rel"
    }

    /** All 87 bundled common phrase asset paths in declaration order. */
    fun allPhraseAssetPaths(rootDir: String = PHRASE_RESOURCE_ROOT): List<String> =
        Phrase.entries.map { phraseAssetPath(it, rootDir) }

    fun speechLanguageFromBcp47(raw: String): SpeechLanguage? = SPEECH_LANGUAGE_BY_TAG[normalizeLocaleTag(raw)]

    /** Ordered region search list matching iOS `CabStationAudioLibrary.searchRegions(for:context:)`. */
    fun searchRegions(language: SpeechLanguage, context: StationAudioContext): List<Region> {
        context.region?.let { return listOf(it) }
        return when (language) {
            SpeechLanguage.ZH_TW -> listOf(Region.TAIWAN)
            SpeechLanguage.JA_JP -> listOf(Region.KYUSHU, Region.KANSAI)
            SpeechLanguage.ZH_HK -> listOf(Region.HONG_KONG)
            SpeechLanguage.FI_FI -> listOf(Region.ROVANIEMI)
            SpeechLanguage.EN_US -> listOf(Region.TAIWAN, Region.HONG_KONG, Region.KYUSHU, Region.KANSAI, Region.ROVANIEMI)
        }
    }

    /** Normalized railway system ID matching iOS `CabStationAudioLibrary.canonicalSystemID(_:)`. */
    fun canonicalSystemId(rawId: String): String = when (SwiftText.lowercased(SwiftText.trimmed(rawId))) {
        "trtc", "mrt" -> "mrt"
        "tra", "tra_sched" -> "tra"
        "thsr", "thsr_sched" -> "thsr"
        "afr", "afr_sched" -> "afr"
        else -> SwiftText.lowercased(SwiftText.trimmed(rawId))
    }

    /**
     * Chooses the effective TTS speech language for dynamic text (`CabVoiceSelection.effectiveSpeechLanguage`).
     * When an `en-US` track contains CJK characters, delegates to [primaryLanguage] so English voices do not drop them.
     */
    fun effectiveSpeechLanguage(
        requested: SpeechLanguage,
        text: String,
        primaryLanguage: SpeechLanguage?,
    ): SpeechLanguage {
        if (requested == SpeechLanguage.EN_US &&
            primaryLanguage != null &&
            primaryLanguage != SpeechLanguage.EN_US &&
            containsCJKScript(text)
        ) {
            return primaryLanguage
        }
        return requested
    }

    /** Returns `true` if [text] contains Hiragana, Katakana, or Han ideographs (`CabVoiceSelection.containsCJKScript`). */
    fun containsCJKScript(text: String): Boolean {
        var index = 0
        while (index < text.length) {
            val cp = text.codePointAt(index)
            if (cp in 0x3040..0x309F ||
                cp in 0x30A0..0x30FF ||
                cp in 0x3400..0x4DBF ||
                cp in 0x4E00..0x9FFF ||
                cp in 0xF900..0xFAFF ||
                cp in 0x20000..0x2A6DF
            ) {
                return true
            }
            index += Character.charCount(cp)
        }
        return false
    }

    /** Rejects blank paths, absolute paths, backslashes, NUL bytes, and `.` / `..` traversal segments. */
    fun isSafeRelativePath(path: String): Boolean {
        if (path.isEmpty() || path.startsWith('/') || path.endsWith('/') || '\\' in path || '\u0000' in path) {
            return false
        }
        val segments = path.split('/')
        return segments.isNotEmpty() && segments.all { seg ->
            seg.isNotEmpty() && seg != "." && seg != ".." && !seg.any { it.code < 0x20 }
        }
    }

    /** Lowercase hexadecimal SHA-256 digest of [bytes] (1:1 with iOS decision 1827 cache integrity check). */
    fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        val chars = CharArray(digest.size * 2)
        for (i in digest.indices) {
            val v = digest[i].toInt() and 0xFF
            chars[i * 2] = HEX_DIGITS[v ushr 4]
            chars[i * 2 + 1] = HEX_DIGITS[v and 0x0F]
        }
        return String(chars)
    }

    /** Haversine distance in metres between two WGS-84 coordinates. */
    fun approximateMetresBetween(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val rLat1 = lat1 * PI / 180.0
        val rLat2 = lat2 * PI / 180.0
        val dLat = (lat2 - lat1) * PI / 180.0
        val dLon = (lon2 - lon1) * PI / 180.0
        val sinLat = sin(dLat / 2.0)
        val sinLon = sin(dLon / 2.0)
        val a = sinLat * sinLat + cos(rLat1) * cos(rLat2) * sinLon * sinLon
        val c = 2.0 * atan2(sqrt(max(0.0, a)), sqrt(max(0.0, 1.0 - a)))
        return EARTH_RADIUS_METRES * c
    }

    // endregion

    // region JSON manifest parsing (uses existing pure-Kotlin RealRailwayJson)

    /** Parses `manifest.json` or `cab_stations_index.json` UTF-8 bytes, throwing [IllegalArgumentException] on invalid root schema. */
    fun parseManifest(bytes: ByteArray): StationManifest {
        val cleanBytes = stripUtf8Bom(bytes)
        if (cleanBytes.isEmpty()) throw IllegalArgumentException("Station audio manifest is empty.")
        try {
            return RealRailwayJson.read(cleanBytes) {
                var version: Int? = null
                var region: String? = null
                var storage: StorageKind? = null
                var fileCount: Int? = null
                var totalBytes: Long? = null
                var rawEntries: List<RawEntry>? = null

                members { key ->
                    when (key) {
                        "version" -> version = int()
                        "region" -> region = text()
                        "storage" -> storage = StorageKind.fromRaw(text())
                        "fileCount" -> fileCount = int()
                        "totalBytes" -> totalBytes = long()
                        "entries" -> rawEntries = list { readRawEntry() }
                        else -> skip()
                    }
                }

                val parsedVersion = version?.takeIf { it > 0 }
                    ?: throw IllegalArgumentException("Manifest version is missing or non-positive.")
                val parsedRegion = region?.let(SwiftText::trimmed)?.takeIf { it.isNotEmpty() }
                    ?: throw IllegalArgumentException("Manifest region is missing or blank.")
                val parsedStorage = storage
                    ?: throw IllegalArgumentException("Manifest storage kind is missing or unsupported.")
                val entriesList = rawEntries
                    ?: throw IllegalArgumentException("Manifest entries array is missing.")

                val validEntries = ArrayList<StationClipEntry>(entriesList.size)
                for (raw in entriesList) {
                    val entry = raw.toValidEntry(parsedStorage) ?: continue
                    validEntries += entry
                }
                StationManifest(
                    version = parsedVersion,
                    region = parsedRegion,
                    storage = parsedStorage,
                    fileCount = fileCount?.takeIf { it >= 0 } ?: validEntries.size,
                    totalBytes = totalBytes?.takeIf { it >= 0L } ?: validEntries.sumOf { it.sizeBytes },
                    entries = validEntries,
                )
            }
        } catch (error: RealRailwayFileException) {
            throw IllegalArgumentException("Malformed station audio manifest JSON: ${error.message}", error)
        }
    }

    /** Parses a JSON string into a [StationManifest], throwing [IllegalArgumentException] on invalid schema. */
    fun parseManifest(jsonText: String): StationManifest = parseManifest(jsonText.toByteArray(Charsets.UTF_8))

    /** Safe non-throwing variant returning `null` if [bytes] is `null`, empty, or malformed. */
    fun parseManifestOrNull(bytes: ByteArray?): StationManifest? {
        if (bytes == null || bytes.isEmpty()) return null
        return try {
            parseManifest(bytes)
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    /** Safe non-throwing variant returning `null` if [jsonText] is `null`, blank, or malformed. */
    fun parseManifestOrNull(jsonText: String?): StationManifest? {
        if (jsonText.isNullOrBlank()) return null
        return parseManifestOrNull(jsonText.toByteArray(Charsets.UTF_8))
    }

    private data class RawEntry(
        val stationKey: String?,
        val language: String?,
        val file: String?,
        val writtenText: String?,
        val aliases: List<String>,
        val sizeBytes: Long?,
        val durationSec: Double?,
        val sha256: String?,
        val offset: Long?,
        val length: Long?,
        val systems: List<String>,
        val latitude: Double?,
        val longitude: Double?,
    ) {
        fun toValidEntry(storage: StorageKind): StationClipEntry? {
            val cleanKey = stationKey?.let(SwiftText::trimmed)?.takeIf { it.isNotEmpty() } ?: return null
            val parsedLang = language?.let(::speechLanguageFromBcp47) ?: return null
            val cleanFile = file?.trim()?.takeIf(::isSafeRelativePath) ?: return null
            val cleanWritten = writtenText?.let(SwiftText::trimmed)?.takeIf { it.isNotEmpty() } ?: return null
            val bytes = sizeBytes?.takeIf { it > 0L } ?: return null
            val duration = durationSec?.takeIf { it.isFinite() && it >= 0.0 } ?: return null
            val hash = sha256?.trim()?.lowercase().orEmpty()
            val cleanAliases = aliases.map(SwiftText::trimmed).filter { it.isNotEmpty() }.distinct()
            val cleanSystems = systems.map(SwiftText::trimmed).filter { it.isNotEmpty() }.distinct()
            val cleanLat = latitude?.takeIf { it.isFinite() && it in -90.0..90.0 }
            val cleanLon = longitude?.takeIf { it.isFinite() && it in -180.0..180.0 }

            if (storage == StorageKind.PACKED_BINARY) {
                val start = offset ?: return null
                val span = length ?: bytes
                if (start < 0L || span <= 0L || start > Long.MAX_VALUE - span) return null
            }

            return StationClipEntry(
                stationKey = cleanKey,
                language = parsedLang,
                file = cleanFile,
                writtenText = cleanWritten,
                aliases = cleanAliases,
                sizeBytes = bytes,
                durationSec = duration,
                sha256 = hash,
                offset = offset,
                length = length,
                systems = cleanSystems,
                latitude = cleanLat,
                longitude = cleanLon,
            )
        }
    }

    private fun RealRailwayJson.readRawEntry(): RawEntry {
        var stationKey: String? = null
        var language: String? = null
        var file: String? = null
        var writtenText: String? = null
        var aliases: List<String> = emptyList()
        var sizeBytes: Long? = null
        var durationSec: Double? = null
        var sha256: String? = null
        var offset: Long? = null
        var length: Long? = null
        var systems: List<String> = emptyList()
        var latitude: Double? = null
        var longitude: Double? = null

        members { key ->
            when (key) {
                "stationKey" -> stationKey = textOrNull()
                "language" -> language = textOrNull()
                "file" -> file = textOrNull()
                "writtenText" -> writtenText = textOrNull()
                "aliases" -> aliases = if (isNull()) {
                    skip()
                    emptyList()
                } else {
                    list { textOrNull().orEmpty() }
                }
                "sizeBytes" -> sizeBytes = if (isNull()) {
                    skip()
                    null
                } else {
                    long()
                }
                "durationSec" -> durationSec = if (isNull()) {
                    skip()
                    null
                } else {
                    double()
                }
                "sha256" -> sha256 = textOrNull()
                "offset" -> offset = if (isNull()) {
                    skip()
                    null
                } else {
                    long()
                }
                "length" -> length = if (isNull()) {
                    skip()
                    null
                } else {
                    long()
                }
                "systems" -> systems = if (isNull()) {
                    skip()
                    emptyList()
                } else {
                    list { textOrNull().orEmpty() }
                }
                "latitude" -> latitude = if (isNull()) {
                    skip()
                    null
                } else {
                    double()
                }
                "longitude" -> longitude = if (isNull()) {
                    skip()
                    null
                } else {
                    double()
                }
                else -> skip()
            }
        }
        return RawEntry(
            stationKey = stationKey,
            language = language,
            file = file,
            writtenText = writtenText,
            aliases = aliases,
            sizeBytes = sizeBytes,
            durationSec = durationSec,
            sha256 = sha256,
            offset = offset,
            length = length,
            systems = systems,
            latitude = latitude,
            longitude = longitude,
        )
    }

    private fun stripUtf8Bom(bytes: ByteArray): ByteArray =
        if (bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() &&
            bytes[1] == 0xBB.toByte() &&
            bytes[2] == 0xBF.toByte()
        ) {
            bytes.copyOfRange(3, bytes.size)
        } else {
            bytes
        }

    private fun normalizeLocaleTag(tag: String): String =
        SwiftText.lowercased(SwiftText.trimmed(tag)).replace('_', '-')

    internal fun normalizeRootPrefix(rootDir: String): String =
        rootDir.trim().trim('/')

    // endregion
}

/**
 * Pre-indexed single-region station audio lookup table matching iOS
 * `CabStationAudioLibrary.RegionIndex` (3-tier exact → alias → lowercased alias
 * matching with NFC canonicalization, Hong Kong `茘`→`荔` normalization, and
 * railway system ID + coordinate homograph disambiguation).
 */
internal class CabStationManifestIndex(val manifest: CabAnnouncerManifest.StationManifest) {
    private val exactByLanguage: Map<SpeechLanguage, Map<String, List<Int>>>
    private val aliasByLanguage: Map<SpeechLanguage, Map<String, List<Int>>>
    private val lowercasedAliasByLanguage: Map<SpeechLanguage, Map<String, List<Int>>>

    val entryCount: Int get() = manifest.entries.size

    init {
        val exact = LinkedHashMap<SpeechLanguage, LinkedHashMap<String, MutableList<Int>>>()
        val alias = LinkedHashMap<SpeechLanguage, LinkedHashMap<String, MutableList<Int>>>()
        val lowercased = LinkedHashMap<SpeechLanguage, LinkedHashMap<String, MutableList<Int>>>()

        fun appendUnique(
            table: MutableMap<SpeechLanguage, LinkedHashMap<String, MutableList<Int>>>,
            language: SpeechLanguage,
            rawKey: String,
            index: Int,
        ) {
            val trimmed = SwiftText.canonical(SwiftText.trimmed(rawKey))
            if (trimmed.isEmpty()) return
            val byKey = table.getOrPut(language) { LinkedHashMap() }
            val list = byKey.getOrPut(trimmed) { ArrayList(2) }
            if (index !in list) list += index
        }

        manifest.entries.forEachIndexed { index, entry ->
            appendUnique(exact, entry.language, entry.stationKey, index)
            appendUnique(exact, entry.language, entry.writtenText, index)

            appendUnique(alias, entry.language, entry.stationKey, index)
            appendUnique(alias, entry.language, entry.writtenText, index)
            for (alt in entry.aliases) {
                appendUnique(alias, entry.language, alt, index)
            }

            val allKeys = ArrayList<String>(2 + entry.aliases.size)
            allKeys += entry.stationKey
            allKeys += entry.writtenText
            allKeys += entry.aliases
            for (key in allKeys) {
                val lower = SwiftText.lowercased(SwiftText.canonical(SwiftText.trimmed(key)))
                if (lower.isEmpty()) continue
                val byKey = lowercased.getOrPut(entry.language) { LinkedHashMap() }
                val list = byKey.getOrPut(lower) { ArrayList(2) }
                if (index !in list) list += index
            }
        }

        exactByLanguage = exact
        aliasByLanguage = alias
        lowercasedAliasByLanguage = lowercased
    }

    /** Returns all manifest entries recorded in [language]. */
    fun entriesFor(language: SpeechLanguage): List<CabAnnouncerManifest.StationClipEntry> =
        manifest.entries.filter { it.language == language }

    /** Returns `true` if a clip exists for [rawStationName] in [language] under [context]. */
    fun hasEntry(
        rawStationName: String,
        language: SpeechLanguage,
        context: StationAudioContext = StationAudioContext(),
    ): Boolean = lookup(rawStationName, language, context) != null

    /**
     * Resolves the best matching [CabAnnouncerManifest.StationClipEntry] for
     * [rawStationName] in [language] using optional railway system and
     * geographic coordinate hints in [context], or `null` if unrecorded.
     */
    fun lookup(
        rawStationName: String,
        language: SpeechLanguage,
        context: StationAudioContext = StationAudioContext(),
    ): CabAnnouncerManifest.StationClipEntry? {
        val trimmed = SwiftText.trimmed(rawStationName)
        if (trimmed.isEmpty()) return null

        val canonicalTrimmed = SwiftText.canonical(trimmed)
        val kangxiNormalized = SwiftText.canonical(SwiftText.replace(trimmed, '茘', '荔'))
        val keysToTry = if (canonicalTrimmed == kangxiNormalized) {
            listOf(canonicalTrimmed)
        } else {
            listOf(canonicalTrimmed, kangxiNormalized)
        }

        val indices = candidateIndices(keysToTry, language)
        if (indices.isEmpty()) return null

        var candidates = indices.map { manifest.entries[it] }
        if (candidates.size == 1) return candidates[0]

        // 1. Disambiguate homographs by normalized railway system ID (e.g. mrt/trtc vs tmrt, fksubway vs jrkyushu).
        val rawSystem = context.systemId?.let(SwiftText::trimmed).orEmpty()
        if (rawSystem.isNotEmpty()) {
            val targetSystem = CabAnnouncerManifest.canonicalSystemId(rawSystem)
            val systemMatches = candidates.filter { entry ->
                entry.systems.any { CabAnnouncerManifest.canonicalSystemId(it) == targetSystem }
            }
            if (systemMatches.size == 1) return systemMatches[0]
            if (systemMatches.isNotEmpty()) candidates = systemMatches
        }

        // 2. Disambiguate homographs by WGS-84 coordinate proximity (custom lines calling at real stations).
        val coord = findCoordinate(context.stationCoordinates, rawStationName, trimmed, canonicalTrimmed, kangxiNormalized)
        if (coord != null &&
            coord.latitude.isFinite() &&
            coord.longitude.isFinite() &&
            coord.latitude in -90.0..90.0 &&
            coord.longitude in -180.0..180.0
        ) {
            var best: CabAnnouncerManifest.StationClipEntry? = null
            var bestDistance = Double.POSITIVE_INFINITY
            for (entry in candidates) {
                val entryCoord = entry.coordinate ?: continue
                val distance = CabAnnouncerManifest.approximateMetresBetween(
                    coord.latitude,
                    coord.longitude,
                    entryCoord.latitude,
                    entryCoord.longitude,
                )
                if (distance < bestDistance) {
                    bestDistance = distance
                    best = entry
                }
            }
            if (best != null) return best
        }

        return candidates[0]
    }

    private fun candidateIndices(keysToTry: List<String>, language: SpeechLanguage): List<Int> {
        val exactMap = exactByLanguage[language]
        if (exactMap != null) {
            for (key in keysToTry) {
                val hits = exactMap[key]
                if (!hits.isNullOrEmpty()) return hits
            }
        }
        val aliasMap = aliasByLanguage[language]
        if (aliasMap != null) {
            for (key in keysToTry) {
                val hits = aliasMap[key]
                if (!hits.isNullOrEmpty()) return hits
            }
        }
        val lowerMap = lowercasedAliasByLanguage[language]
        if (lowerMap != null) {
            for (key in keysToTry) {
                val hits = lowerMap[SwiftText.lowercased(key)]
                if (!hits.isNullOrEmpty()) return hits
            }
        }
        return emptyList()
    }

    private fun findCoordinate(
        coords: Map<String, Coordinate>,
        rawName: String,
        trimmed: String,
        canonicalTrimmed: String,
        kangxiNormalized: String,
    ): Coordinate? {
        if (coords.isEmpty()) return null
        coords[rawName]?.let { return it }
        coords[trimmed]?.let { return it }
        coords[canonicalTrimmed]?.let { return it }
        coords[kangxiNormalized]?.let { return it }
        for ((k, v) in coords) {
            val canonicalKey = SwiftText.canonical(SwiftText.trimmed(k))
            if (canonicalKey == canonicalTrimmed || canonicalKey == kangxiNormalized) return v
        }
        return null
    }
}

/**
 * Multi-region cabin announcer library combining the 87 common PA phrases and
 * up to all five real-world regions' pre-recorded station-name manifests.
 *
 * Strictly enforces cross-region isolation whenever [StationAudioContext.region]
 * is supplied and resolves [CabAnnouncerEngine.Announcement] segments into
 * ordered [CabAnnouncementClip] sequences ready for [CabAnnouncerPlaybackQueue].
 */
internal class CabAnnouncerManifestLibrary(
    private val indices: Map<Region, CabStationManifestIndex>,
    private val phraseRootDir: String = CabAnnouncerManifest.PHRASE_RESOURCE_ROOT,
    private val stationRootDir: String = CabAnnouncerManifest.STATION_RESOURCE_ROOT,
    private val mapPacksRootDir: String = CabAnnouncerManifest.MAP_PACKS_ASSET_ROOT,
) {
    /** Number of station clip entries loaded for [region], or `0` if unavailable. */
    fun entryCount(region: Region): Int = indices[region]?.entryCount ?: 0

    /** Regions currently loaded in this library. */
    val loadedRegions: Set<Region> get() = indices.keys

    /** Parsed manifest for [region], or `null` if not loaded. */
    fun manifestFor(region: Region): CabAnnouncerManifest.StationManifest? = indices[region]?.manifest

    /** Whether [rawStationName] has a pre-recorded clip in [language] under [context]. */
    fun hasStation(
        rawStationName: String,
        language: SpeechLanguage,
        context: StationAudioContext = StationAudioContext(),
    ): Boolean = resolveStation(rawStationName, language, context) != null

    /**
     * Resolves [rawStationName] in [language] using [context] (region isolation,
     * railway system ID, and coordinate proximity), returning `null` if absent.
     */
    fun resolveStation(
        rawStationName: String,
        language: SpeechLanguage,
        context: StationAudioContext = StationAudioContext(),
    ): CabAnnouncerManifest.ResolvedStationClip? {
        if (SwiftText.trimmed(rawStationName).isEmpty()) return null
        for (region in CabAnnouncerManifest.searchRegions(language, context)) {
            val index = indices[region] ?: continue
            val entry = index.lookup(rawStationName, language, context) ?: continue
            val spec = CabAnnouncerManifest.specFor(region)
            val assetPath = buildStationAssetPath(index.manifest.storage, spec.packFolder, entry.file)
            return CabAnnouncerManifest.ResolvedStationClip(
                region = region,
                storage = index.manifest.storage,
                entry = entry,
                assetPath = assetPath,
                relativeFile = entry.file,
                byteOffset = if (index.manifest.storage == CabAnnouncerManifest.StorageKind.PACKED_BINARY) entry.offset else null,
                byteLength = entry.effectiveLengthBytes,
                durationMillis = entry.durationMillis,
                sha256 = entry.sha256,
            )
        }
        return null
    }

    /** Resolves a bundled common [Phrase] to an [CabAnnouncementClip.AssetAudio]. */
    fun resolvePhrase(phrase: Phrase): CabAnnouncementClip.AssetAudio = CabAnnouncementClip.AssetAudio(
        assetPath = CabAnnouncerManifest.phraseAssetPath(phrase, phraseRootDir),
        language = phrase.language,
    )

    /** Resolves one [Segment] into a playable [CabAnnouncementClip], or `null` for zero-duration pauses / blank text. */
    fun resolveSegment(
        segment: Segment,
        context: StationAudioContext = StationAudioContext(),
        primaryLanguage: SpeechLanguage? = null,
    ): CabAnnouncementClip? = when (segment) {
        is Segment.Phrase -> resolvePhrase(segment.phrase)
        is Segment.Pause -> if (segment.milliseconds > 0) CabAnnouncementClip.Pause(segment.milliseconds.toLong()) else null
        is Segment.StationName -> {
            val resolved = resolveStation(segment.rawName, segment.language, context)
            val spoken = SwiftText.trimmed(segment.spokenText).ifEmpty { SwiftText.trimmed(segment.rawName) }
            if (resolved != null) {
                resolvedClipToPlaybackClip(resolved, spoken)
            } else {
                if (spoken.isEmpty()) {
                    null
                } else {
                    val effectiveLang = CabAnnouncerManifest.effectiveSpeechLanguage(
                        requested = segment.language,
                        text = spoken,
                        primaryLanguage = primaryLanguage,
                    )
                    CabAnnouncementClip.SpokenText(text = spoken, language = effectiveLang)
                }
            }
        }
        is Segment.SpokenText -> {
            val text = SwiftText.trimmed(segment.text)
            if (text.isEmpty()) {
                null
            } else {
                val effectiveLang = CabAnnouncerManifest.effectiveSpeechLanguage(
                    requested = segment.language,
                    text = text,
                    primaryLanguage = primaryLanguage,
                )
                CabAnnouncementClip.SpokenText(text = text, language = effectiveLang)
            }
        }
    }

    /** Converts a full [Announcement] into an ordered list of [CabAnnouncementClip]s ready for queuing. */
    fun resolveClips(announcement: Announcement): List<CabAnnouncementClip> {
        val primaryLanguage = announcement.speechLanguages.firstOrNull()
            ?: announcement.segments.firstNotNullOfOrNull(::segmentLanguage)
        if (announcement.segments.isNotEmpty()) {
            return announcement.segments.mapNotNull { segment ->
                resolveSegment(segment, announcement.stationAudioContext, primaryLanguage)
            }
        }
        val fallbackText = SwiftText.trimmed(announcement.text)
        if (fallbackText.isEmpty()) return emptyList()
        val fallbackLang = CabAnnouncerManifest.speechLanguageFromBcp47(announcement.voiceLanguage)
            ?: primaryLanguage
            ?: SpeechLanguage.EN_US
        return listOf(CabAnnouncementClip.SpokenText(text = fallbackText, language = fallbackLang))
    }

    private fun resolvedClipToPlaybackClip(resolved: CabAnnouncerManifest.ResolvedStationClip, spoken: String): CabAnnouncementClip =
        when (resolved.storage) {
            CabAnnouncerManifest.StorageKind.BUNDLE_FILES -> CabAnnouncementClip.AssetAudio(
                assetPath = resolved.assetPath,
                language = resolved.entry.language,
                estimatedDurationMs = resolved.durationMillis,
                spoken = spoken,
            )
            CabAnnouncerManifest.StorageKind.PACKED_BINARY -> CabAnnouncementClip.PackedAudio(
                binaryAssetPath = resolved.assetPath,
                relativeFile = resolved.relativeFile,
                offsetBytes = resolved.byteOffset ?: 0L,
                lengthBytes = resolved.byteLength,
                sha256 = resolved.sha256,
                language = resolved.entry.language,
                estimatedDurationMs = resolved.durationMillis,
                spoken = spoken,
            )
        }

    private fun buildStationAssetPath(
        storage: CabAnnouncerManifest.StorageKind,
        packFolder: String,
        relativeFile: String,
    ): String = when (storage) {
        CabAnnouncerManifest.StorageKind.BUNDLE_FILES -> {
            val root = CabAnnouncerManifest.normalizeRootPrefix(stationRootDir)
            if (root.isEmpty()) "$packFolder/$relativeFile" else "$root/$packFolder/$relativeFile"
        }
        CabAnnouncerManifest.StorageKind.PACKED_BINARY -> {
            val root = CabAnnouncerManifest.normalizeRootPrefix(mapPacksRootDir)
            val tail = "$packFolder/${CabAnnouncerManifest.OVERSEAS_BINARY_FILE_NAME}"
            if (root.isEmpty()) tail else "$root/$tail"
        }
    }

    private fun segmentLanguage(segment: Segment): SpeechLanguage? = when (segment) {
        is Segment.Phrase -> segment.phrase.language
        is Segment.StationName -> segment.language
        is Segment.SpokenText -> segment.language
        is Segment.Pause -> null
    }

    companion object {
        /** Empty library (phrases still resolve; all stations fall back to [CabAnnouncementClip.SpokenText]). */
        val EMPTY: CabAnnouncerManifestLibrary = CabAnnouncerManifestLibrary(emptyMap())

        /** Builds a library from parsed regional manifests. */
        fun fromManifests(
            manifests: Map<Region, CabAnnouncerManifest.StationManifest>,
            phraseRootDir: String = CabAnnouncerManifest.PHRASE_RESOURCE_ROOT,
            stationRootDir: String = CabAnnouncerManifest.STATION_RESOURCE_ROOT,
            mapPacksRootDir: String = CabAnnouncerManifest.MAP_PACKS_ASSET_ROOT,
        ): CabAnnouncerManifestLibrary = CabAnnouncerManifestLibrary(
            indices = manifests.mapValues { (_, manifest) -> CabStationManifestIndex(manifest) },
            phraseRootDir = phraseRootDir,
            stationRootDir = stationRootDir,
            mapPacksRootDir = mapPacksRootDir,
        )
    }
}
