package io.github.a91453.railwaygame

import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import io.github.a91453.railwaygame.Map3DCorridorRegion as Region
import io.github.a91453.railwaygame.SanyoPhase4WiringProblem as Problem

/*
 * Decision 2111: the Sanyo map's Phase 4 contract, row by row the same as iOS's
 * (Sources/GamePresentation/SanyoPhase4WiringSpec.swift, decision 1481) and the JSON
 * both are held to (tools/sanyo-map/sanyo_phase4_spec.json).
 *
 * The Sanyo Shinkansen's twelve stations from Shin-Kobe to Shin-Iwakuni, the Okayama
 * and Hiroshima depots, the six standard daytime stopping patterns, the eleven
 * conventional, tram and guideway lines round the two cities with the five kinds of
 * track and power they run on, the dates the 2026 map is pinned to, the PLATEAU tiles
 * to fetch and what is still to be settled. SanyoPhase4WiringChecker holds them to
 * each other.
 *
 * Data and checks only, on iOS too: nothing here lays track, sells a line, adds a map
 * or is written to a save, and no screen reads it. SanyoPhase4WiringSpecTest reads the
 * Swift file and holds this one to it, so change the two together.
 */

/**
 * How likely a station name is to be misread by a voice: high where a voice is known to
 * read it wrong, medium where it may, low otherwise.
 */
internal enum class SanyoPhase4TTSRisk(val rawValue: String) {
    HIGH("high"),
    MEDIUM("medium"),
    LOW("low"),
}

/** The language a voice override is for. */
internal enum class SanyoPhase4VoiceLanguage(val rawValue: String) {
    JA("ja"),
    ZH("zh"),
}

// Stations

/** How a station's platforms stand. */
internal enum class SanyoPhase4PlatformForm(val rawValue: String) {
    /** Two side platforms (相対式). */
    OPPOSED("opposed"),

    /** Island platforms (島式). */
    ISLAND("island"),

    /** One island and one side platform. */
    ISLAND_AND_OPPOSED("islandAndOpposed"),
}

/** Whether a station has through tracks a train that does not stop takes. */
internal enum class SanyoPhase4Passing(val rawValue: String) {
    /** None: every train stops. */
    ABSENT("none"),
    PRESENT("present"),

    /** Not settled from the public sources; waits for an aerial photograph or the operator's track plan. */
    UNCERTAIN("uncertain"),
}

/** A numbered platform track and what it is used for. */
internal data class SanyoPhase4TrackNumber(val number: Int, val role: String)

/** A Shinkansen station's track layout. */
internal data class SanyoPhase4Layout(
    val form: SanyoPhase4PlatformForm,
    /** Platform faces (面). */
    val platforms: Int,
    /** Tracks beside a platform (線). */
    val platformTracks: Int,
    val passing: SanyoPhase4Passing,
    /** Through tracks; `null` while [passing] is uncertain. */
    val passingTracks: Int?,
    /** Platform and through tracks; `null` while [passing] is uncertain. */
    val totalTracks: Int?,
    /** Whether every train stops: the contract's word, checked against the stopping patterns. */
    val allTrainsStop: Boolean,
    val trackNumbers: List<SanyoPhase4TrackNumber> = emptyList(),
    val platformLengthM: Int? = null,
    val maxCars: Int? = null,
    /** Room kept for a bigger station, platforms then tracks. */
    val reservedPlatforms: Int? = null,
    val reservedPlatformTracks: Int? = null,
)

/** The PLATEAU data of a station's city. */
internal data class SanyoPhase4Plateau(
    val fiscalYears: List<Int>,
    val version: String?,
    /** The levels of detail confirmed round the station. */
    val lods: List<String>,
    /** Whether LOD2 round the station is confirmed or still to be looked up. */
    val lod2Confirmed: Boolean,
    val lod1AreaKm2: Double?,
    val lod2AreaKm2: Double?,
    /** A milestone the data is older than ([SanyoPhase4Milestone.id]). */
    val predates: String?,
)

/** A station's third-level grid square (JIS X 0410) and the squares round it that are fetched with it. */
internal data class SanyoPhase4MeshCell(val station: String, val extra: List<String>, val lat: Double, val lon: Double) {
    /** Every square to fetch, the station's first. */
    val cells: List<String> get() = listOf(station) + extra
}

/** One of the twelve Sanyo Shinkansen stations of Phase 4. */
internal data class SanyoPhase4Station(
    /** The contract's key. */
    val id: String,
    val ja: String,
    val zh: String,
    val en: String,
    /** The reading in hiragana. */
    val kana: String,
    /** Operating kilometres from Shin-Osaka. */
    val km: Double,
    /** JR West's conventional-line station numbers. */
    val jrCodes: List<String>,
    /** Other operators' numbers, `<operator>|<line>|<code>`. */
    val otherCodes: List<String>,
    /** The map the station lies on, by the border portals. */
    val region: Region,
    /** The map pack that already has it, if any. */
    val currentGameMap: String?,
    /** The opening date, `yyyy` or `yyyy-mm-dd`, where the contract gives it. */
    val opened: String?,
    val layout: SanyoPhase4Layout,
    /** Down trains stopping an hour in the day (13–14 o'clock). */
    val tphMin: Int,
    val tphMax: Int,
    /** Trains ending here that hour on top of the range. */
    val extraTerminatingTph: Int,
    val municipalityCode: String,
    val municipalityJA: String,
    val plateau: SanyoPhase4Plateau?,
    val mesh: SanyoPhase4MeshCell?,
    val ttsJA: SanyoPhase4TTSRisk,
    val ttsZH: SanyoPhase4TTSRisk,
) {
    /** What a Japanese voice is given: the reading where the name is at risk, the name itself otherwise. */
    val writtenTextJa: String get() = if (ttsJA == SanyoPhase4TTSRisk.LOW) ja else kana
}

/** A station a voice must be told how to say. */
internal data class SanyoPhase4VoiceOverride(
    val station: String,
    val language: SanyoPhase4VoiceLanguage,
    val writeAs: String,
    val misreadings: List<String>,
)

// Depots

/** Which side of its station a depot lies. */
internal enum class SanyoPhase4Side(val rawValue: String) {
    EAST("east"),
    WEST("west"),
}

/** Arrival and departure tracks of one length. */
internal data class SanyoPhase4ArrivalTracks(val numbers: List<Int>, val cars: Int)

/** A Shinkansen depot of the line, a branch of the Hakata General Depot. */
internal data class SanyoPhase4Depot(
    val id: String,
    val ja: String,
    val formerJA: String,
    val parentJA: String,
    val operatorJA: String,
    /** The station its trains leave from ([SanyoPhase4Station.id]). */
    val station: String,
    val side: SanyoPhase4Side,
    val locationJA: String,
    val inspectionTracks: Int,
    val stablingTracks: Int,
    val testTracks: Int,
    val arrivalTracks: List<SanyoPhase4ArrivalTracks>,
    /** Whether trainsets are assigned to it; `null` where the contract says nothing. */
    val assignsSets: Boolean?,
    val duties: List<String>,
    val access: String,
) {
    val arrivalTrackCount: Int get() = arrivalTracks.sumOf { it.numbers.size }
}

// Stopping patterns

/** A train of the standard daytime hour, and where it stops between Shin-Kobe and Shin-Iwakuni. */
internal data class SanyoPhase4StoppingPattern(
    val id: String,
    val typeJA: String,
    val from: String,
    val to: String,
    /** The minute past the hour it leaves Shin-Osaka, where the contract gives it. */
    val shinOsakaMinute: Int?,
    /** The train numbers' form (`6x`, `7xx`), where the contract gives it. */
    val trainNumber: String?,
    val cars: Int,
    /** Whether it comes in through the eastern end (from Shin-Osaka). */
    val entersFromEast: Boolean,
    /** Whether it runs on past the western end (towards Hakata). */
    val exitsToWest: Boolean,
    /** The stations it stops at, east to west ([SanyoPhase4Station.id]). */
    val stops: List<String>,
    val note: String?,
)

// Traction

/** How a train takes its current. */
internal enum class SanyoPhase4Collection(val rawValue: String) {
    OVERHEAD("overhead"),
    SIDE_RAIL("sideRail"),
}

/** What holds a train on its way. */
internal enum class SanyoPhase4Guidance(val rawValue: String) {
    STEEL_RAIL("steelRail"),
    RUBBER_TYRE_SIDE_GUIDE("rubberTyreSideGuide"),
}

/** Why a train of one class cannot run on another's track. */
internal enum class SanyoPhase4TractionMismatch(val rawValue: String) {
    GUIDANCE("guidance"),
    GAUGE("gauge"),
    LOADING("loading"),
    CURRENT("current"),
    VOLTAGE("voltage"),
    FREQUENCY("frequency"),
    COLLECTION("collection"),
}

/** How big a train a track's clearances take (GameCore's `LoadingGauge`). */
internal enum class SanyoPhase4LoadingGauge(val rawValue: String) {
    CONVENTIONAL("conventional"),
    SHINKANSEN("shinkansen"),
}

/**
 * What the checker needs of GameCore's `TrackGauge`: track of one rail gauge, how big a
 * train it takes, and the gauge a bought real line is laid at. GameCore decides what is
 * laid; this copy only answers the checker.
 */
internal data class SanyoPhase4TrackGauge(
    val rail: FreightTonnageGauge,
    val loading: SanyoPhase4LoadingGauge = SanyoPhase4LoadingGauge.CONVENTIONAL,
) {
    companion object {
        val CAPE = SanyoPhase4TrackGauge(FreightTonnageGauge.CAPE_1067)
        val STANDARD = SanyoPhase4TrackGauge(FreightTonnageGauge.STANDARD_1435)
        val SHINKANSEN = SanyoPhase4TrackGauge(FreightTonnageGauge.STANDARD_1435, SanyoPhase4LoadingGauge.SHINKANSEN)
        val FOREST = SanyoPhase4TrackGauge(FreightTonnageGauge.NARROW_762)
        val BROAD = SanyoPhase4TrackGauge(FreightTonnageGauge.BROAD_1524)

        /**
         * GameCore's `TrackGauge.ofRealLine`: by a line's name in the app's data; `null` for a system the game does not know,
         * and for a name with nothing before its first colon or a second colon right after it (decision 2194).
         */
        fun ofRealLine(name: String): SanyoPhase4TrackGauge? {
            val parts = name.split(':', limit = 2)
            val line = parts.getOrNull(1)
            if (line?.startsWith(':') == true) return null
            return when (parts.first()) {
                "tra", "tra_sched", "jrkyushu" -> CAPE
                "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen" -> SHINKANSEN
                "jrwest", "nankai", "jreast" -> CAPE
                "afr", "afr_sched" -> FOREST
                "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "hkmtr", "kumamotocity", "nagasakitram", "kagoshimatram",
                "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
                -> STANDARD
                "kintetsu" -> if (line in listOf("F", "N", "O", "P")) CAPE else STANDARD
                "vr" -> BROAD
                "fksubway" -> if (line == "N") STANDARD else CAPE
                else -> null
            }
        }
    }
}

/** The five kinds of track and power of the Sanyo map. */
internal enum class SanyoPhase4TractionClass(
    val rawValue: String,
    val gaugeMm: Int?,
    val loading: SanyoPhase4LoadingGauge?,
    val volts: Int,
    /** The gauge the game lays a line of this class at; `null` for the guideway, which the game has no track for. */
    val trackGauge: SanyoPhase4TrackGauge?,
) {
    /** 1,435 mm at the Shinkansen's loading gauge, 25 kV 60 Hz overhead. */
    SHINKANSEN("shinkansen-ac25000-60hz-overhead", 1_435, SanyoPhase4LoadingGauge.SHINKANSEN, 25_000, SanyoPhase4TrackGauge.SHINKANSEN),

    /** 1,067 mm, 1,500 V DC overhead: JR West's conventional lines. */
    CAPE_DC1500("cape-dc1500-overhead", 1_067, SanyoPhase4LoadingGauge.CONVENTIONAL, 1_500, SanyoPhase4TrackGauge.CAPE),

    /** 1,067 mm, 600 V DC overhead: the Okayama trams. */
    CAPE_DC600("cape-dc600-overhead", 1_067, SanyoPhase4LoadingGauge.CONVENTIONAL, 600, SanyoPhase4TrackGauge.CAPE),

    /** 1,435 mm, 600 V DC overhead: the Hiroshima trams. */
    STANDARD_DC600("standard-dc600-overhead", 1_435, SanyoPhase4LoadingGauge.CONVENTIONAL, 600, SanyoPhase4TrackGauge.STANDARD),

    /** Rubber tyres between side guides, 750 V DC from a side rail: the Astram Line. No rails, so no gauge. */
    RUBBER_DC750("rubber-dc750-side-rail", null, null, 750, null),
    ;

    /** Whether the current is alternating. */
    val isAC: Boolean get() = this == SHINKANSEN

    /** The frequency of an alternating current. */
    val hz: Int? get() = if (isAC) 60 else null

    val collection: SanyoPhase4Collection
        get() = if (this == RUBBER_DC750) SanyoPhase4Collection.SIDE_RAIL else SanyoPhase4Collection.OVERHEAD

    val guidance: SanyoPhase4Guidance
        get() = if (this == RUBBER_DC750) SanyoPhase4Guidance.RUBBER_TYRE_SIDE_GUIDE else SanyoPhase4Guidance.STEEL_RAIL

    /** Everything that keeps a train of this class off [other]'s track; empty when it may run there. */
    fun mismatches(other: SanyoPhase4TractionClass): List<SanyoPhase4TractionMismatch> = buildList {
        if (guidance != other.guidance) add(SanyoPhase4TractionMismatch.GUIDANCE)
        if (gaugeMm != other.gaugeMm) add(SanyoPhase4TractionMismatch.GAUGE)
        if (loading != other.loading) add(SanyoPhase4TractionMismatch.LOADING)
        if (isAC != other.isAC) add(SanyoPhase4TractionMismatch.CURRENT)
        if (volts != other.volts) add(SanyoPhase4TractionMismatch.VOLTAGE)
        if (hz != other.hz) add(SanyoPhase4TractionMismatch.FREQUENCY)
        if (collection != other.collection) add(SanyoPhase4TractionMismatch.COLLECTION)
    }

    fun canShareTrack(other: SanyoPhase4TractionClass): Boolean = mismatches(other).isEmpty()

    /**
     * Whether a check of the rail gauge alone would let the two share track though they
     * cannot: the same gauge, different power, or a guideway the game would not tell from
     * rails.
     */
    fun isGaugeOnlyBlindSpot(other: SanyoPhase4TractionClass): Boolean = when {
        this == other -> false
        guidance != other.guidance -> true
        else -> gaugeMm == other.gaugeMm && !canShareTrack(other)
    }
}

/** Which city a regional line belongs to. */
internal enum class SanyoPhase4Area(val rawValue: String) {
    OKAYAMA("okayama"),
    HIROSHIMA("hiroshima"),
}

/** A train a regional line runs. */
internal data class SanyoPhase4Stock(
    val series: String,
    val nickname: String?,
    val operatorJA: String,
    val carsMin: Int?,
    val carsMax: Int?,
    /** Another series whose 3D body this one may share, with another livery. */
    val sharedBodyWith: String?,
    /** The day it took over the line's service, where the contract gives it. */
    val since: String?,
)

/** A train a line no longer runs. */
internal data class SanyoPhase4Retired(val series: String, val date: String)

internal enum class SanyoPhase4DayType(val rawValue: String) {
    DAILY("daily"),
    WEEKDAY("weekday"),
    HOLIDAY("holiday"),
}

internal enum class SanyoPhase4Direction(val rawValue: String) {
    BOTH("both"),
    DOWN("down"),
    UP("up"),
    ROUND_TRIP("roundTrip"),
}

/** How often a line runs over one section. */
internal data class SanyoPhase4Service(
    val section: String,
    val dayType: SanyoPhase4DayType,
    val direction: SanyoPhase4Direction,
    val tphMin: Int? = null,
    val tphMax: Int? = null,
    val headwayMin: Double? = null,
    val trainsPerDay: Int? = null,
)

/** A conventional, tram or guideway line round Okayama or Hiroshima. */
internal data class SanyoPhase4RegionalLine(
    val id: String,
    val operatorJA: String,
    val area: SanyoPhase4Area,
    val traction: SanyoPhase4TractionClass,
    val nameJA: String,
    val nameZH: String,
    val nameEN: String,
    /** JR West's line letters, where the line has them. */
    val lineSymbols: List<String>,
    /** Its two ends; none for a network (the Hiroshima city tram). */
    val termini: List<String>,
    val lengthKm: Double?,
    val stops: Int?,
    val singleTrack: Boolean,
    /** The shortest and longest trains it runs, where stock is coupled. */
    val formationMin: Int?,
    val formationMax: Int?,
    val stock: List<SanyoPhase4Stock>,
    val retired: List<SanyoPhase4Retired>,
    val service: List<SanyoPhase4Service>,
) {
    /** The system, the part of the id before the colon. */
    val system: String get() = id.split(':').firstOrNull { it.isNotEmpty() } ?: id
}

/** Two lines whose trains run onto each other's track. */
internal data class SanyoPhase4ThroughRun(val lineA: String, val lineB: String, val section: String)

/** Two classes that must never share track, and why. */
internal data class SanyoPhase4ForbiddenPair(val a: SanyoPhase4TractionClass, val b: SanyoPhase4TractionClass, val reason: String)

// Milestones

internal enum class SanyoPhase4MilestoneStatus(val rawValue: String) {
    OPENED("opened"),
    PLANNED("planned"),
}

/** A dated change to the network the 2026 map is pinned against. */
internal data class SanyoPhase4Milestone(
    val id: String,
    /** `yyyy-mm-dd`, or `yyyy-mm` for a month announced ahead. */
    val date: String,
    val status: SanyoPhase4MilestoneStatus,
    /** `station:<id>` or `line:<id>`. */
    val subject: String,
    val ja: String,
    val zh: String,
) {
    /** Whether it is part of the 2026 map: on or before the baseline day. */
    val isInBaseline: Boolean get() = date <= SanyoPhase4WiringSpec.BASELINE_DATE

    val year: Int get() = date.take(4).toIntOrNull() ?: 0
}

// Pending

/** Something the contract leaves open on purpose. */
internal data class SanyoPhase4PendingItem(val scope: String, val field: String, val resolveWhen: String)

// The tables

private typealias Area = SanyoPhase4Area
private typealias DayType = SanyoPhase4DayType
private typealias Direction = SanyoPhase4Direction
private typealias Form = SanyoPhase4PlatformForm
private typealias Passing = SanyoPhase4Passing
private typealias Risk = SanyoPhase4TTSRisk
private typealias Track = SanyoPhase4TrackNumber
private typealias Traction = SanyoPhase4TractionClass
private typealias Voice = SanyoPhase4VoiceLanguage

/** A name in the game's three languages. */
internal data class SanyoPhase4Names(val ja: String, val zh: String, val en: String)

internal object SanyoPhase4WiringSpec {
    /** iOS's decision, the contract's own. */
    const val DECISION = 1481
    val REGION = Region.JP_SANYO
    const val BASELINE_YEAR = 2026
    const val BASELINE_DATE = "2026-12-14"
    const val EAST_PORTAL = "portal-sanyo-kansai"
    const val WEST_PORTAL = "portal-kanmon"

    const val SHINKANSEN_ID = "sanyoshinkansen:SY"
    const val SHINKANSEN_OPERATOR_JA = "西日本旅客鉄道"
    val SHINKANSEN_NAMES = SanyoPhase4Names(ja = "山陽新幹線", zh = "山陽新幹線", en = "Sanyo Shinkansen")
    const val SHINKANSEN_KM_ORIGIN = "新大阪"
    val SHINKANSEN_TRACTION = Traction.SHINKANSEN
    const val SHINKANSEN_MAX_KMH = 300

    /** A neighbouring grid square closer than this to the station is fetched with it. */
    const val MUST_FETCH_WITHIN_M = 100.0

    // Stations

    val STATIONS: List<SanyoPhase4Station> = listOf(
        SanyoPhase4Station(
            id = "shin-kobe", ja = "新神戸", zh = "新神戶", en = "Shin-Kobe", kana = "しんこうべ", km = 32.6,
            jrCodes = emptyList(), otherCodes = listOf("神戸市交通局|西神・山手線|S02"), region = Region.JP_KANSAI, currentGameMap = "kansai", opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.ABSENT, passingTracks = 0, totalTracks = 2,
                allTrainsStop = true,
            ),
            tphMin = 5, tphMax = 7, extraTerminatingTph = 0, municipalityCode = "28100", municipalityJA = "神戸市", plateau = null,
            mesh = SanyoPhase4MeshCell(station = "52350145", extra = emptyList(), lat = 34.70463, lon = 135.19577), ttsJA = Risk.MEDIUM,
            ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "nishi-akashi", ja = "西明石", zh = "西明石", en = "Nishi-Akashi", kana = "にしあかし", km = 54.8,
            jrCodes = listOf("JR-A74"), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = "kansai", opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "28203", municipalityJA = "明石市", plateau = null,
            mesh = null, ttsJA = Risk.MEDIUM, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "himeji", ja = "姫路", zh = "姬路", en = "Himeji", kana = "ひめじ", km = 85.9,
            jrCodes = listOf("JR-A85"), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = "kansai", opened = null,
            layout = SanyoPhase4Layout(
                form = Form.ISLAND_AND_OPPOSED, platforms = 2, platformTracks = 3, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 5,
                allTrainsStop = false,
                trackNumbers = listOf(Track(11, "上行"), Track(12, "下行"), Track(13, "下行")),
            ),
            tphMin = 2, tphMax = 2, extraTerminatingTph = 0, municipalityCode = "28201", municipalityJA = "姫路市",
            plateau = SanyoPhase4Plateau(
                fiscalYears = listOf(2023), version = "v4", lods = listOf("LOD1", "LOD2"), lod2Confirmed = true, lod1AreaKm2 = null,
                lod2AreaKm2 = null, predates = null,
            ),
            mesh = SanyoPhase4MeshCell(station = "52341595", extra = listOf("52341585", "52341594"), lat = 34.82627, lon = 134.69045),
            ttsJA = Risk.LOW, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "aioi", ja = "相生", zh = "相生", en = "Aioi", kana = "あいおい", km = 105.9,
            jrCodes = emptyList(), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "28208", municipalityJA = "相生市", plateau = null,
            mesh = null, ttsJA = Risk.HIGH, ttsZH = Risk.HIGH,
        ),
        SanyoPhase4Station(
            id = "okayama", ja = "岡山", zh = "岡山", en = "Okayama", kana = "おかやま", km = 160.9,
            jrCodes = listOf("JR-S01", "JR-W01", "JR-M01", "JR-L01", "JR-U01", "JR-N01", "JR-V01"), otherCodes = emptyList(),
            region = Region.JP_SANYO, currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.ISLAND, platforms = 2, platformTracks = 4, passing = Passing.ABSENT, passingTracks = 0, totalTracks = 4,
                allTrainsStop = true,
                trackNumbers = listOf(Track(21, "副本線"), Track(22, "本線"), Track(23, "本線"), Track(24, "副本線")),
            ),
            tphMin = 6, tphMax = 7, extraTerminatingTph = 0, municipalityCode = "33100", municipalityJA = "岡山市",
            plateau = SanyoPhase4Plateau(
                fiscalYears = listOf(2025), version = null, lods = emptyList(), lod2Confirmed = false, lod1AreaKm2 = null, lod2AreaKm2 = null,
                predates = null,
            ),
            mesh = SanyoPhase4MeshCell(station = "51337793", extra = listOf("52330703"), lat = 34.66642, lon = 133.91811), ttsJA = Risk.LOW,
            ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "shin-kurashiki", ja = "新倉敷", zh = "新倉敷", en = "Shin-Kurashiki", kana = "しんくらしき", km = 186.7,
            jrCodes = listOf("JR-W07"), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "33202", municipalityJA = "倉敷市",
            plateau = SanyoPhase4Plateau(
                fiscalYears = listOf(2024), version = null, lods = emptyList(), lod2Confirmed = false, lod1AreaKm2 = null, lod2AreaKm2 = null,
                predates = null,
            ),
            mesh = null, ttsJA = Risk.LOW, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "fukuyama", ja = "福山", zh = "福山", en = "Fukuyama", kana = "ふくやま", km = 217.7,
            jrCodes = listOf("JR-W14", "JR-X14"), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
                platformLengthM = 410, maxCars = 16,
            ),
            tphMin = 4, tphMax = 4, extraTerminatingTph = 0, municipalityCode = "34207", municipalityJA = "福山市",
            plateau = SanyoPhase4Plateau(
                fiscalYears = listOf(2020), version = null, lods = emptyList(), lod2Confirmed = false, lod1AreaKm2 = null, lod2AreaKm2 = null,
                predates = null,
            ),
            mesh = SanyoPhase4MeshCell(station = "51335288", extra = listOf("51335289"), lat = 34.48905, lon = 133.36173), ttsJA = Risk.LOW,
            ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "shin-onomichi", ja = "新尾道", zh = "新尾道", en = "Shin-Onomichi", kana = "しんおのみち", km = 235.1,
            jrCodes = emptyList(), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = "1988",
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "34205", municipalityJA = "尾道市", plateau = null,
            mesh = null, ttsJA = Risk.HIGH, ttsZH = Risk.LOW,
        ),
        // Whether Mihara has through tracks is not settled: the kodama
        // waits nine minutes here, which a station without them could not
        // let a nozomi pass.
        SanyoPhase4Station(
            id = "mihara", ja = "三原", zh = "三原", en = "Mihara", kana = "みはら", km = 245.6,
            jrCodes = listOf("JR-X20", "JR-G16", "JR-Y31"), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.UNCERTAIN, passingTracks = null, totalTracks = null,
                allTrainsStop = false,
                trackNumbers = listOf(Track(6, "往広島"), Track(7, "往岡山")), platformLengthM = 410,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "34204", municipalityJA = "三原市", plateau = null,
            mesh = null, ttsJA = Risk.LOW, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "higashi-hiroshima", ja = "東広島", zh = "東廣島", en = "Higashi-Hiroshima", kana = "ひがしひろしま", km = 276.5,
            jrCodes = emptyList(), otherCodes = emptyList(), region = Region.JP_SANYO, currentGameMap = null, opened = "1988",
            layout = SanyoPhase4Layout(
                form = Form.OPPOSED, platforms = 2, platformTracks = 2, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 4,
                allTrainsStop = false,
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "34212", municipalityJA = "東広島市", plateau = null,
            mesh = null, ttsJA = Risk.LOW, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "hiroshima", ja = "広島", zh = "廣島", en = "Hiroshima", kana = "ひろしま", km = 305.8,
            jrCodes = listOf("JR-G01", "JR-R01", "JR-B01", "JR-P01", "JR-Y01"), otherCodes = listOf("広島電鉄|市内線|M1"), region = Region.JP_SANYO,
            currentGameMap = null, opened = null,
            layout = SanyoPhase4Layout(
                form = Form.ISLAND, platforms = 2, platformTracks = 4, passing = Passing.ABSENT, passingTracks = 0, totalTracks = 4,
                allTrainsStop = true,
                trackNumbers = listOf(Track(11, "島式"), Track(12, "島式"), Track(13, "島式"), Track(14, "島式")),
                reservedPlatforms = 4, reservedPlatformTracks = 6,
            ),
            tphMin = 4, tphMax = 6, extraTerminatingTph = 1, municipalityCode = "34100", municipalityJA = "広島市",
            plateau = SanyoPhase4Plateau(
                fiscalYears = listOf(2024, 2022), version = null, lods = listOf("LOD1", "LOD2", "LOD3"), lod2Confirmed = true, lod1AreaKm2 = 7.0,
                lod2AreaKm2 = 1.5,
                predates = "hiroshima-minamoa",
            ),
            mesh = SanyoPhase4MeshCell(station = "51324388", extra = listOf("51324378", "51324387", "51324377"), lat = 34.40021, lon = 132.47557),
            ttsJA = Risk.LOW, ttsZH = Risk.LOW,
        ),
        SanyoPhase4Station(
            id = "shin-iwakuni", ja = "新岩国", zh = "新岩國", en = "Shin-Iwakuni", kana = "しんいわくに", km = 350.0,
            jrCodes = emptyList(), otherCodes = emptyList(), region = Region.FUKUOKA, currentGameMap = "fukuoka", opened = "1975-03-10",
            layout = SanyoPhase4Layout(
                form = Form.ISLAND_AND_OPPOSED, platforms = 2, platformTracks = 3, passing = Passing.PRESENT, passingTracks = 2, totalTracks = 5,
                allTrainsStop = false,
                trackNumbers = listOf(Track(1, "島式"), Track(2, "島式"), Track(3, "相對式")),
            ),
            tphMin = 1, tphMax = 1, extraTerminatingTph = 0, municipalityCode = "35208", municipalityJA = "岩国市", plateau = null,
            mesh = null, ttsJA = Risk.MEDIUM, ttsZH = Risk.LOW,
        ),
    )

    // Voice overrides

    val VOICE_OVERRIDES: List<SanyoPhase4VoiceOverride> = listOf(
        SanyoPhase4VoiceOverride(station = "shin-kobe", language = Voice.JA, writeAs = "しんこうべ", misreadings = listOf("かんべ", "ごうど")),
        SanyoPhase4VoiceOverride(station = "nishi-akashi", language = Voice.JA, writeAs = "にしあかし", misreadings = listOf("にしめいせき")),
        SanyoPhase4VoiceOverride(station = "aioi", language = Voice.JA, writeAs = "あいおい", misreadings = listOf("そうせい", "あいしょう")),
        SanyoPhase4VoiceOverride(station = "aioi", language = Voice.ZH, writeAs = "香生", misreadings = listOf("xiàng shēng")),
        SanyoPhase4VoiceOverride(station = "shin-onomichi", language = Voice.JA, writeAs = "しんおのみち", misreadings = listOf("おどう", "びどう")),
        SanyoPhase4VoiceOverride(station = "shin-iwakuni", language = Voice.JA, writeAs = "しんいわくに", misreadings = listOf("がんこく")),
    )

    // Depots

    val DEPOTS: List<SanyoPhase4Depot> = listOf(
        SanyoPhase4Depot(
            id = "okayama", ja = "博多総合車両所岡山支所", formerJA = "岡山新幹線運転所", parentJA = "博多総合車両所", operatorJA = "西日本旅客鉄道",
            station = "okayama", side = SanyoPhase4Side.WEST, locationJA = "岡山市北区北長瀬本町（岡山駅西側）",
            inspectionTracks = 2, stablingTracks = 14, testTracks = 0,
            arrivalTracks = emptyList(), assignsSets = false, duties = listOf("仕業検査", "交番検査", "ATC 検査"), access = "17 號通路線接保守基地",
        ),
        SanyoPhase4Depot(
            id = "hiroshima", ja = "博多総合車両所広島支所", formerJA = "広島新幹線運転所", parentJA = "博多総合車両所", operatorJA = "西日本旅客鉄道",
            station = "hiroshima", side = SanyoPhase4Side.EAST, locationJA = "広島市東区（芸備線矢賀駅北側）",
            inspectionTracks = 2, stablingTracks = 8, testTracks = 1,
            arrivalTracks = listOf(
                SanyoPhase4ArrivalTracks(numbers = listOf(12, 13, 14, 15, 16, 17), cars = 8),
                SanyoPhase4ArrivalTracks(numbers = listOf(18, 19, 20), cars = 16),
            ),
            assignsSets = null, duties = emptyList(), access = "広島駅東側的上下本線之間以單線出入線分出",
        ),
    )

    // Stopping patterns

    val STOPPING_PATTERNS: List<SanyoPhase4StoppingPattern> = listOf(
        SanyoPhase4StoppingPattern(
            id = "nozomiHakataA", typeJA = "のぞみ", from = "東京", to = "博多", shinOsakaMinute = 2, trainNumber = null, cars = 16,
            entersFromEast = true, exitsToWest = true, stops = listOf("shin-kobe", "okayama", "fukuyama", "hiroshima"), note = null,
        ),
        SanyoPhase4StoppingPattern(
            id = "nozomiHakataB", typeJA = "のぞみ", from = "東京", to = "博多", shinOsakaMinute = 41, trainNumber = null, cars = 16,
            entersFromEast = true, exitsToWest = true, stops = listOf("shin-kobe", "okayama", "hiroshima"), note = null,
        ),
        SanyoPhase4StoppingPattern(
            id = "nozomiHiroshima", typeJA = "のぞみ", from = "東京", to = "広島", shinOsakaMinute = 17, trainNumber = "6x", cars = 16,
            entersFromEast = true, exitsToWest = false, stops = listOf("shin-kobe", "himeji", "okayama", "hiroshima"), note = "広島終到",
        ),
        SanyoPhase4StoppingPattern(
            id = "sakura", typeJA = "さくら", from = "新大阪", to = "鹿児島中央", shinOsakaMinute = null, trainNumber = null, cars = 8,
            entersFromEast = true, exitsToWest = true, stops = listOf("shin-kobe", "okayama", "fukuyama", "hiroshima"), note = "部分早晚班加停姫路",
        ),
        SanyoPhase4StoppingPattern(
            id = "hikariOkayama", typeJA = "ひかり", from = "東京", to = "岡山", shinOsakaMinute = 59, trainNumber = "7xx", cars = 16,
            entersFromEast = true, exitsToWest = false, stops = listOf("shin-kobe", "nishi-akashi", "himeji", "aioi", "okayama"),
            note = "岡山終到；白天取代新大阪–岡山間こだま",
        ),
        SanyoPhase4StoppingPattern(
            id = "kodamaSanyo", typeJA = "こだま", from = "岡山", to = "博多", shinOsakaMinute = null, trainNumber = null, cars = 8,
            entersFromEast = false, exitsToWest = true,
            stops = listOf("okayama", "shin-kurashiki", "fukuyama", "shin-onomichi", "mihara", "higashi-hiroshima", "hiroshima", "shin-iwakuni"),
            note = "岡山起各站停",
        ),
    )

    /** The pattern that stops at every station of its run. */
    const val ALL_STATIONS_PATTERN = "kodamaSanyo"

    // Regional lines

    val REGIONAL_LINES: List<SanyoPhase4RegionalLine> = listOf(
        SanyoPhase4RegionalLine(
            id = "jrwest:sanyo-okayama", operatorJA = "西日本旅客鉄道", area = Area.OKAYAMA, traction = Traction.CAPE_DC1500,
            nameJA = "山陽本線（岡山地区）", nameZH = "JR 山陽本線（岡山地區）", nameEN = "JR Sanyo Line (Okayama area)",
            lineSymbols = listOf("S", "W"), termini = listOf("姫路", "三原"), lengthKm = null, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "227系500番台", nickname = "Urara", operatorJA = "西日本旅客鉄道", carsMin = 2, carsMax = 3, sharedBodyWith = "227系0番台",
                    since = null,
                ),
            ),
            retired = emptyList(), service = emptyList(),
        ),
        SanyoPhase4RegionalLine(
            id = "jrwest:marine-liner", operatorJA = "西日本旅客鉄道", area = Area.OKAYAMA, traction = Traction.CAPE_DC1500,
            nameJA = "快速マリンライナー（宇野線・瀬戸大橋線）", nameZH = "快速 Marine Liner（宇野線・瀨戶大橋線）",
            nameEN = "Rapid Marine Liner (Uno and Seto-Ohashi Lines)",
            lineSymbols = listOf("M"), termini = listOf("岡山", "高松"), lengthKm = null, stops = null, singleTrack = false, formationMin = 5,
            formationMax = 9,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "223系5000番台", nickname = null, operatorJA = "西日本旅客鉄道", carsMin = 2, carsMax = 2, sharedBodyWith = null, since = null,
                ),
                SanyoPhase4Stock(
                    series = "5000系", nickname = null, operatorJA = "四国旅客鉄道", carsMin = 3, carsMax = 3, sharedBodyWith = null, since = null,
                ),
            ),
            retired = emptyList(),
            service = listOf(
                SanyoPhase4Service(section = "岡山–高松", dayType = DayType.DAILY, direction = Direction.BOTH, tphMin = 2, tphMax = 2),
                SanyoPhase4Service(section = "岡山–高松", dayType = DayType.DAILY, direction = Direction.DOWN, trainsPerDay = 38),
                SanyoPhase4Service(section = "岡山–高松", dayType = DayType.DAILY, direction = Direction.UP, trainsPerDay = 35),
            ),
        ),
        SanyoPhase4RegionalLine(
            id = "jrwest:yakumo", operatorJA = "西日本旅客鉄道", area = Area.OKAYAMA, traction = Traction.CAPE_DC1500,
            nameJA = "特急やくも（伯備線）", nameZH = "特急八雲（伯備線）", nameEN = "Limited Express Yakumo (Hakubi Line)",
            lineSymbols = listOf("V"), termini = listOf("倉敷", "伯耆大山"), lengthKm = null, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "273系", nickname = null, operatorJA = "西日本旅客鉄道", carsMin = 4, carsMax = 4, sharedBodyWith = null, since = "2024-04-06",
                ),
            ),
            retired = emptyList(),
            service = listOf(SanyoPhase4Service(section = "岡山–伯耆大山", dayType = DayType.DAILY, direction = Direction.ROUND_TRIP, trainsPerDay = 15)),
        ),
        SanyoPhase4RegionalLine(
            id = "okaden:higashiyama", operatorJA = "岡山電気軌道", area = Area.OKAYAMA, traction = Traction.CAPE_DC600,
            nameJA = "東山本線", nameZH = "岡山電氣軌道東山本線", nameEN = "Okaden Higashiyama Main Line",
            lineSymbols = emptyList(), termini = listOf("岡山駅前", "東山・おかでんミュージアム駅"), lengthKm = 3.1, stops = 10, singleTrack = false,
            formationMin = null, formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "9200形", nickname = "MOMO", operatorJA = "岡山電気軌道", carsMin = 2, carsMax = 2, sharedBodyWith = null, since = null,
                ),
            ),
            retired = emptyList(),
            service = listOf(
                SanyoPhase4Service(section = "岡山駅前–東山・おかでんミュージアム駅", dayType = DayType.WEEKDAY, direction = Direction.BOTH, headwayMin = 6.0),
            ),
        ),
        SanyoPhase4RegionalLine(
            id = "okaden:seikibashi", operatorJA = "岡山電気軌道", area = Area.OKAYAMA, traction = Traction.CAPE_DC600,
            nameJA = "清輝橋線", nameZH = "岡山電氣軌道清輝橋線", nameEN = "Okaden Seikibashi Line",
            lineSymbols = emptyList(), termini = listOf("柳川", "清輝橋"), lengthKm = 1.6, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = emptyList(), retired = emptyList(),
            service = listOf(SanyoPhase4Service(section = "岡山駅前–清輝橋", dayType = DayType.WEEKDAY, direction = Direction.BOTH, headwayMin = 12.0)),
        ),
        SanyoPhase4RegionalLine(
            id = "jrwest:sanyo-hiroshima", operatorJA = "西日本旅客鉄道", area = Area.HIROSHIMA, traction = Traction.CAPE_DC1500,
            nameJA = "山陽本線（広島地区）", nameZH = "JR 山陽本線（廣島地區）", nameEN = "JR Sanyo Line (Hiroshima area)",
            lineSymbols = listOf("G", "R"), termini = listOf("福山", "新山口"), lengthKm = null, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "227系0番台", nickname = "Red Wing", operatorJA = "西日本旅客鉄道", carsMin = 2, carsMax = 3, sharedBodyWith = "227系500番台",
                    since = null,
                ),
            ),
            retired = emptyList(), service = emptyList(),
        ),
        SanyoPhase4RegionalLine(
            id = "jrwest:kabe", operatorJA = "西日本旅客鉄道", area = Area.HIROSHIMA, traction = Traction.CAPE_DC1500,
            nameJA = "可部線", nameZH = "JR 可部線", nameEN = "JR Kabe Line",
            lineSymbols = listOf("B"), termini = listOf("横川", "あき亀山"), lengthKm = null, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "227系", nickname = null, operatorJA = "西日本旅客鉄道", carsMin = 2, carsMax = 4, sharedBodyWith = null, since = null,
                ),
            ),
            retired = emptyList(),
            service = listOf(
                SanyoPhase4Service(section = "広島–緑井", dayType = DayType.DAILY, direction = Direction.BOTH, tphMin = 3, tphMax = 3),
                SanyoPhase4Service(section = "緑井–あき亀山", dayType = DayType.DAILY, direction = Direction.BOTH, tphMin = 2, tphMax = 2),
            ),
        ),
        SanyoPhase4RegionalLine(
            id = "jrwest:kure", operatorJA = "西日本旅客鉄道", area = Area.HIROSHIMA, traction = Traction.CAPE_DC1500,
            nameJA = "呉線", nameZH = "JR 吳線", nameEN = "JR Kure Line",
            lineSymbols = listOf("Y"), termini = listOf("三原", "海田市"), lengthKm = 87.0, stops = null, singleTrack = true, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "227系", nickname = null, operatorJA = "西日本旅客鉄道", carsMin = 2, carsMax = 6, sharedBodyWith = null, since = null,
                ),
            ),
            retired = emptyList(),
            service = listOf(
                SanyoPhase4Service(section = "三原–広", dayType = DayType.DAILY, direction = Direction.BOTH, tphMin = 1, tphMax = 1),
                SanyoPhase4Service(section = "広–広島", dayType = DayType.DAILY, direction = Direction.BOTH, tphMin = 1, tphMax = 2),
            ),
        ),
        SanyoPhase4RegionalLine(
            id = "hiroden:city", operatorJA = "広島電鉄", area = Area.HIROSHIMA, traction = Traction.STANDARD_DC600,
            nameJA = "市内線", nameZH = "廣島電鐵市內線", nameEN = "Hiroden City Lines",
            lineSymbols = emptyList(), termini = emptyList(), lengthKm = 19.0, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "5100形", nickname = null, operatorJA = "広島電鉄", carsMin = null, carsMax = null, sharedBodyWith = null, since = null,
                ),
                SanyoPhase4Stock(
                    series = "5200形", nickname = null, operatorJA = "広島電鉄", carsMin = null, carsMax = null, sharedBodyWith = null, since = null,
                ),
                SanyoPhase4Stock(
                    series = "5000形", nickname = null, operatorJA = "広島電鉄", carsMin = null, carsMax = null, sharedBodyWith = null, since = null,
                ),
                SanyoPhase4Stock(
                    series = "1000形", nickname = null, operatorJA = "広島電鉄", carsMin = null, carsMax = null, sharedBodyWith = null, since = null,
                ),
            ),
            retired = emptyList(),
            service = listOf(
                SanyoPhase4Service(section = "循環線", dayType = DayType.WEEKDAY, direction = Direction.BOTH, headwayMin = 25.0),
                SanyoPhase4Service(section = "循環線", dayType = DayType.HOLIDAY, direction = Direction.BOTH, headwayMin = 45.0),
            ),
        ),
        SanyoPhase4RegionalLine(
            id = "hiroden:miyajima", operatorJA = "広島電鉄", area = Area.HIROSHIMA, traction = Traction.STANDARD_DC600,
            nameJA = "宮島線", nameZH = "廣島電鐵宮島線", nameEN = "Hiroden Miyajima Line",
            lineSymbols = emptyList(), termini = listOf("広電西広島", "広電宮島口"), lengthKm = 16.1, stops = null, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = emptyList(), retired = emptyList(), service = emptyList(),
        ),
        SanyoPhase4RegionalLine(
            id = "astram:1", operatorJA = "広島高速交通", area = Area.HIROSHIMA, traction = Traction.RUBBER_DC750,
            nameJA = "アストラムライン（広島新交通1号線）", nameZH = "Astram Line（廣島新交通 1 號線）", nameEN = "Astram Line",
            lineSymbols = emptyList(), termini = listOf("本通", "広域公園前"), lengthKm = 18.4, stops = 22, singleTrack = false, formationMin = null,
            formationMax = null,
            stock = listOf(
                SanyoPhase4Stock(
                    series = "7000系", nickname = null, operatorJA = "広島高速交通", carsMin = 6, carsMax = 6, sharedBodyWith = null, since = null,
                ),
            ),
            retired = listOf(SanyoPhase4Retired(series = "6000系", date = "2025-05-18")),
            service = listOf(SanyoPhase4Service(section = "本通–広域公園前", dayType = DayType.DAILY, direction = Direction.BOTH, headwayMin = 10.0)),
        ),
    )

    // Shared track

    val THROUGH_RUNNING: List<SanyoPhase4ThroughRun> = listOf(
        SanyoPhase4ThroughRun(lineA = "jrwest:yakumo", lineB = "jrwest:sanyo-okayama", section = "岡山–倉敷"),
        SanyoPhase4ThroughRun(lineA = "okaden:seikibashi", lineB = "okaden:higashiyama", section = "岡山駅前–柳川"),
        SanyoPhase4ThroughRun(lineA = "jrwest:kabe", lineB = "jrwest:sanyo-hiroshima", section = "広島–横川"),
        SanyoPhase4ThroughRun(lineA = "jrwest:kure", lineB = "jrwest:sanyo-hiroshima", section = "海田市–広島"),
        SanyoPhase4ThroughRun(lineA = "hiroden:miyajima", lineB = "hiroden:city", section = "広島駅–広電西広島（2 號系統）"),
    )

    val FORBIDDEN_SHARED_TRACK: List<SanyoPhase4ForbiddenPair> = listOf(
        SanyoPhase4ForbiddenPair(a = Traction.STANDARD_DC600, b = Traction.SHINKANSEN, reason = "同為 1435 mm，但 DC 600 V 對 AC 25 kV 60 Hz，車輛限界也不同"),
        SanyoPhase4ForbiddenPair(a = Traction.CAPE_DC600, b = Traction.CAPE_DC1500, reason = "同為 1067 mm，但 DC 600 V 對 DC 1500 V"),
        SanyoPhase4ForbiddenPair(a = Traction.RUBBER_DC750, b = Traction.SHINKANSEN, reason = "膠輪側方導軌，不是鋼軌"),
        SanyoPhase4ForbiddenPair(a = Traction.RUBBER_DC750, b = Traction.CAPE_DC1500, reason = "膠輪側方導軌，不是鋼軌"),
        SanyoPhase4ForbiddenPair(a = Traction.RUBBER_DC750, b = Traction.CAPE_DC600, reason = "膠輪側方導軌，不是鋼軌"),
        SanyoPhase4ForbiddenPair(a = Traction.RUBBER_DC750, b = Traction.STANDARD_DC600, reason = "膠輪側方導軌，不是鋼軌"),
    )

    // Milestones

    val MILESTONES: List<SanyoPhase4Milestone> = listOf(
        SanyoPhase4Milestone(
            id = "hiroshima-minamoa", date = "2025-03-24", status = SanyoPhase4MilestoneStatus.OPENED, subject = "station:hiroshima",
            ja = "JR 広島駅新駅ビル minamoa 開業", zh = "JR 廣島站新站房 minamoa 開業",
        ),
        SanyoPhase4Milestone(
            id = "hiroden-ekimae-ohashi", date = "2025-08-03", status = SanyoPhase4MilestoneStatus.OPENED, subject = "line:hiroden:city",
            ja = "広電 駅前大橋ルート開業、電車が JR 広島駅 2 階へ直進", zh = "廣電「站前大橋路線」開業，電車高架直入 JR 廣島站 2 樓",
        ),
        SanyoPhase4Milestone(
            id = "hiroden-loop", date = "2026-03-28", status = SanyoPhase4MilestoneStatus.OPENED, subject = "line:hiroden:city",
            ja = "広電 循環線開業", zh = "廣電「循環線」開業",
        ),
        SanyoPhase4Milestone(
            id = "okaden-station-plaza", date = "2027-03", status = SanyoPhase4MilestoneStatus.PLANNED, subject = "line:okaden:higashiyama",
            ja = "岡山電気軌道 駅前広場乗り入れ（予定）", zh = "岡山電軌站前廣場延伸（預定，2026 基線未完工）",
        ),
    )

    // Pending

    val PENDING: List<SanyoPhase4PendingItem> = listOf(
        SanyoPhase4PendingItem(scope = "station:mihara", field = "layout.passing", resolveWhen = "航照或 JR 西日本構內圖確認有無通過線"),
        SanyoPhase4PendingItem(scope = "station:fukuyama", field = "daytimeDownTph", resolveWhen = "時刻表逐班核對：6 種標準模式在福山只有 3 班，第 4 班屬哪一種"),
        SanyoPhase4PendingItem(
            scope = "stations", field = "lat/lon",
            resolveWhen = "開山陽地圖包時量 7 座站（西明石、相生、新倉敷、新尾道、三原、東広島、新岩国）的月台中心",
        ),
        SanyoPhase4PendingItem(scope = "plateau:okayama", field = "lod2", resolveWhen = "下載岡山市 2025 年度 PLATEAU 確認站周邊 LOD2"),
        SanyoPhase4PendingItem(scope = "plateau:shin-kurashiki", field = "lod2", resolveWhen = "下載倉敷市 2024 年度 PLATEAU 確認站周邊 LOD2"),
        SanyoPhase4PendingItem(scope = "plateau:fukuyama", field = "lod2", resolveWhen = "下載福山市 2020 年度 PLATEAU 確認站周邊 LOD2"),
        SanyoPhase4PendingItem(scope = "plateau:hiroshima", field = "predates", resolveWhen = "PLATEAU 更新到 minamoa 之後，或另建新站房模型"),
        SanyoPhase4PendingItem(scope = "depot:okayama", field = "stablingTracks.cars", resolveWhen = "構內圖確認 14 股電留線各可停幾輛"),
        SanyoPhase4PendingItem(scope = "milestone:okaden-station-plaza", field = "date", resolveWhen = "岡山電気軌道公告開業日"),
        SanyoPhase4PendingItem(scope = "game", field = "TrackGauge.ofRealLine", resolveWhen = "開地圖包時登錄 okaden（1067）、hiroden（1435）；astram 不登錄"),
        SanyoPhase4PendingItem(scope = "game", field = "guideway", resolveWhen = "遊戲有膠輪新交通軌道型別時接 astram:1"),
        SanyoPhase4PendingItem(scope = "line:jrwest:sanyo-okayama", field = "service", resolveWhen = "時刻表定班距"),
        SanyoPhase4PendingItem(scope = "line:jrwest:sanyo-hiroshima", field = "service", resolveWhen = "時刻表定班距"),
        SanyoPhase4PendingItem(scope = "line:hiroden:miyajima", field = "service", resolveWhen = "時刻表定班距"),
        SanyoPhase4PendingItem(scope = "line:okaden:seikibashi", field = "stock", resolveWhen = "與東山本線共用車隊，確認專用車"),
        SanyoPhase4PendingItem(scope = "line:hiroden:miyajima", field = "stock", resolveWhen = "與市內線直通共用車隊，確認專用車"),
    )}

// Grid squares

/** A grid square's row and column, counted from 0° N, 100° E. */
internal data class SanyoPhase4MeshIndex(val row: Int, val column: Int)

/** Metres from a point to its square's four edges. */
internal data class SanyoPhase4MeshEdges(val south: Double, val north: Double, val west: Double, val east: Double)

/** Third-level grid squares (JIS X 0410): 30″ of latitude by 45″ of longitude, about 1 km square in Japan. */
internal object SanyoPhase4Mesh {
    const val EARTH_M = 6_371_008.8

    fun indices(lat: Double, lon: Double): SanyoPhase4MeshIndex =
        SanyoPhase4MeshIndex(floor(lat * 120).toInt(), floor((lon - 100) * 80).toInt())

    /** The eight-digit code of the square at [row], [column]. */
    fun code(row: Int, column: Int): String =
        String.format(Locale.ROOT, "%02d%02d", row / 80, column / 80) + "${row % 80 / 10}${column % 80 / 10}${row % 10}${column % 10}"

    fun code(lat: Double, lon: Double): String = indices(lat, lon).let { code(it.row, it.column) }

    /** The row and column of an eight-digit code; `null` for anything else. */
    fun indices(of: String): SanyoPhase4MeshIndex? {
        val digits = of.map { Character.digit(it, 10) }
        if (digits.size != 8 || digits.any { it < 0 }) return null
        return SanyoPhase4MeshIndex(
            row = (digits[0] * 10 + digits[1]) * 80 + digits[4] * 10 + digits[6],
            column = (digits[2] * 10 + digits[3]) * 80 + digits[5] * 10 + digits[7],
        )
    }

    fun edgeDistancesM(lat: Double, lon: Double): SanyoPhase4MeshEdges {
        val metresPerDegree = EARTH_M * PI / 180
        val rowFraction = lat * 120 - floor(lat * 120)
        val columnFraction = (lon - 100) * 80 - floor((lon - 100) * 80)
        val northSouth = metresPerDegree / 120
        val eastWest = metresPerDegree * cos(lat * PI / 180) / 80
        return SanyoPhase4MeshEdges(
            south = rowFraction * northSouth,
            north = (1 - rowFraction) * northSouth,
            west = columnFraction * eastWest,
            east = (1 - columnFraction) * eastWest,
        )
    }

    /** The squares a point within [withinM] of an edge or corner must be fetched with, its own first. */
    fun required(lat: Double, lon: Double, withinM: Double): List<String> {
        val (row, column) = indices(lat, lon)
        val edges = edgeDistancesM(lat, lon)
        val rows = buildList {
            add(0)
            if (edges.south < withinM) add(-1)
            if (edges.north < withinM) add(1)
        }
        val columns = buildList {
            add(0)
            if (edges.west < withinM) add(-1)
            if (edges.east < withinM) add(1)
        }
        return rows.flatMap { dRow -> columns.map { dColumn -> code(row + dRow, column + dColumn) } }
    }

    /** Whether two squares touch at an edge or a corner. */
    fun areNeighbours(a: String, b: String): Boolean {
        val p = indices(a) ?: return false
        val q = indices(b) ?: return false
        return a != b && abs(p.row - q.row) <= 1 && abs(p.column - q.column) <= 1
    }
}

// Checker

/** What the checker finds wrong. */
internal sealed interface SanyoPhase4WiringProblem {
    data class Count(val at: String) : Problem
    data class Duplicate(val at: String) : Problem
    data class EmptyField(val at: String) : Problem
    data class NotHiragana(val at: String) : Problem
    data class EnglishHyphen(val at: String) : Problem
    data class Kilometres(val at: String) : Problem
    data class Region(val at: String) : Problem
    data class Layout(val at: String) : Problem
    data class Pattern(val at: String) : Problem
    data class AllStopSkipped(val pattern: String, val station: String) : Problem
    data class PassedWithoutPassingTrack(val pattern: String, val station: String) : Problem
    data class TrainsPerHour(val at: String) : Problem
    data class Depot(val at: String) : Problem
    data class Voice(val at: String) : Problem
    data class AnnouncerConflict(val at: String) : Problem
    data class Traction(val at: String) : Problem
    data class ForbiddenUnlisted(val a: String, val b: String) : Problem
    data class ForbiddenWrong(val a: String, val b: String) : Problem
    data class ThroughRun(val lineA: String, val lineB: String) : Problem
    data class GameGauge(val at: String) : Problem
    data class Line(val at: String) : Problem
    data class Milestone(val at: String) : Problem
    data class Plateau(val at: String) : Problem
    data class Mesh(val at: String) : Problem
    data class PendingMissing(val at: String) : Problem
    data class PendingUnknown(val at: String) : Problem
}

internal data class SanyoPhase4WiringChecker(
    val stations: List<SanyoPhase4Station> = SanyoPhase4WiringSpec.STATIONS,
    val voiceOverrides: List<SanyoPhase4VoiceOverride> = SanyoPhase4WiringSpec.VOICE_OVERRIDES,
    val depots: List<SanyoPhase4Depot> = SanyoPhase4WiringSpec.DEPOTS,
    val patterns: List<SanyoPhase4StoppingPattern> = SanyoPhase4WiringSpec.STOPPING_PATTERNS,
    val regionalLines: List<SanyoPhase4RegionalLine> = SanyoPhase4WiringSpec.REGIONAL_LINES,
    val throughRunning: List<SanyoPhase4ThroughRun> = SanyoPhase4WiringSpec.THROUGH_RUNNING,
    val forbidden: List<SanyoPhase4ForbiddenPair> = SanyoPhase4WiringSpec.FORBIDDEN_SHARED_TRACK,
    val milestones: List<SanyoPhase4Milestone> = SanyoPhase4WiringSpec.MILESTONES,
    val pending: List<SanyoPhase4PendingItem> = SanyoPhase4WiringSpec.PENDING,
    /** Whether to hold the voice overrides against [announcerSpoken]. */
    val checksAnnouncer: Boolean = true,
    /** Whether to hold the lines against [SanyoPhase4TrackGauge.ofRealLine]. */
    val checksGameGauge: Boolean = true,
    /**
     * What the cabin announcer is given to say for a name (iOS's
     * `CabAnnouncerPronunciation.spoken`). Android has no announcer yet, so every name is
     * said as written; the tests pass iOS's dictionary.
     */
    val announcerSpoken: (name: String, language: AdvisorLanguage) -> String = { name, _ -> name },
) {
    companion object {
        const val EXPECTED_STATIONS = 12
        const val EXPECTED_REGIONAL_LINES = 11

        /** The class every line of a system runs on. */
        val SYSTEM_TRACTION: Map<String, SanyoPhase4TractionClass> = mapOf(
            "jrwest" to Traction.CAPE_DC1500,
            "okaden" to Traction.CAPE_DC600,
            "hiroden" to Traction.STANDARD_DC600,
            "astram" to Traction.RUBBER_DC750,
        )
        val PREFIXES_TAKING_HYPHEN = listOf("Shin", "Higashi", "Nishi")
    }

    private fun has(scope: String, field: String): Boolean = pending.any { it.scope == scope && it.field == field }

    /** The stations a pattern runs through, in order, by index. */
    fun span(of: SanyoPhase4StoppingPattern): IntRange? {
        val stops = of.stops.map { stop -> stations.indexOfFirst { it.id == stop } }.filter { it >= 0 }
        if (stops.isEmpty()) return null
        val start = if (of.entersFromEast) 0 else stops.first()
        val end = if (of.exitsToWest) stations.lastIndex else stops.last()
        return if (start <= end) start..end else null
    }

    /** The patterns that end at [station] without running on. */
    fun terminating(station: String): List<SanyoPhase4StoppingPattern> =
        patterns.filter { !it.exitsToWest && it.stops.lastOrNull() == station }

    /** The patterns that start at [station] without coming in from the east. */
    fun originating(station: String): List<SanyoPhase4StoppingPattern> =
        patterns.filter { !it.entersFromEast && it.stops.firstOrNull() == station }

    /** Everything wrong, each thing once, in the order iOS finds it. */
    fun problems(): List<Problem> = buildList {
        checkStations(this)
        checkPatterns(this)
        checkDepots(this)
        checkVoice(this)
        checkTraction(this)
        checkLines(this)
        checkMilestones(this)
        checkPlateau(this)
        checkPendingScopes(this)
    }.distinct()

    // Stations

    private fun checkStations(found: MutableList<Problem>) {
        if (stations.size != EXPECTED_STATIONS) found += Problem.Count("stations ${stations.size}")
        val ids = mutableSetOf<String>()
        for (station in stations) {
            if (!ids.add(station.id)) found += Problem.Duplicate(station.id)
            val fields = listOf(station.id, station.ja, station.zh, station.en, station.kana, station.municipalityCode, station.municipalityJA)
            if (fields.any { it.isBlank() }) found += Problem.EmptyField(station.id)
            if (!station.kana.all { it in '\u3041'..'\u309F' || it == '\u30FC' }) found += Problem.NotHiragana(station.id)
            for (prefix in PREFIXES_TAKING_HYPHEN) {
                if (station.en.startsWith(prefix) && !station.en.startsWith("$prefix-")) found += Problem.EnglishHyphen(station.id)
            }
            if (station.municipalityCode.length != 5 || !station.municipalityCode.all { it.isDigit() }) {
                found += Problem.EmptyField("${station.id}.municipalityCode")
            }
            checkLayout(station, found)
            if (station.tphMin < 1 || station.tphMin > station.tphMax || station.extraTerminatingTph < 0) {
                found += Problem.TrainsPerHour(station.id)
            }
        }
        for ((a, b) in stations.zipWithNext()) {
            // Not `a.km >= b.km`: a distance that is not a number is out of order too.
            if (!(a.km < b.km)) found += Problem.Kilometres("${a.id}→${b.id}")
        }
        // Shin-Kobe is east of the Kobe Tunnel portal, on Kansai's map;
        // Shin-Iwakuni west of the Oze River portal, on Kyushu's.
        for ((index, station) in stations.withIndex()) {
            val wanted = when (index) {
                0 -> Region.JP_KANSAI
                stations.lastIndex -> Region.FUKUOKA
                else -> SanyoPhase4WiringSpec.REGION
            }
            if (station.region != wanted) found += Problem.Region(station.id)
        }
    }

    private fun checkLayout(station: SanyoPhase4Station, found: MutableList<Problem>) {
        val layout = station.layout
        val at = station.id
        val wrong = Problem.Layout(at)
        if (layout.platforms < 1 || layout.platformTracks < layout.platforms) found += wrong
        when (layout.passing) {
            Passing.ABSENT -> if (layout.passingTracks != 0 || !layout.allTrainsStop) found += wrong
            Passing.PRESENT -> if ((layout.passingTracks ?: 0) < 1) found += wrong
            Passing.UNCERTAIN -> {
                if (layout.passingTracks != null || layout.totalTracks != null) found += wrong
                if (!has("station:$at", "layout.passing")) found += Problem.PendingMissing("station:$at|layout.passing")
            }
        }
        if (layout.passingTracks != null && layout.totalTracks != layout.platformTracks + layout.passingTracks) found += wrong
        if (layout.trackNumbers.isNotEmpty()) {
            val numbers = layout.trackNumbers.map { it.number }
            if (numbers.size != layout.platformTracks || numbers.toSet().size != numbers.size) found += wrong
        }
        val tracks = when (layout.form) {
            Form.ISLAND -> layout.platforms * 2
            Form.OPPOSED -> layout.platforms
            Form.ISLAND_AND_OPPOSED -> layout.platforms + 1
        }
        if (layout.platformTracks != tracks) found += wrong
        if (layout.reservedPlatforms != null && layout.reservedPlatformTracks != null &&
            (layout.reservedPlatforms <= layout.platforms || layout.reservedPlatformTracks <= layout.platformTracks)
        ) {
            found += wrong
        }
    }

    // Patterns

    private fun checkPatterns(found: MutableList<Problem>) {
        val index = stations.withIndex().firstBy { it.value.id }.mapValues { it.value.index }
        val byID = stations.firstBy { it.id }
        val ids = mutableSetOf<String>()
        val minutes = mutableSetOf<Int>()
        for (pattern in patterns) {
            val wrong = Problem.Pattern(pattern.id)
            if (!ids.add(pattern.id)) found += Problem.Duplicate("pattern:${pattern.id}")
            val known = pattern.stops.mapNotNull { index[it] }
            if (known.size != pattern.stops.size || known.isEmpty()) {
                found += wrong
                continue
            }
            if (known != known.sorted() || known.toSet().size != known.size) found += wrong
            if (!pattern.entersFromEast && byID[pattern.stops.first()]?.ja != pattern.from) found += wrong
            if (!pattern.exitsToWest && byID[pattern.stops.last()]?.ja != pattern.to) found += wrong
            if (pattern.shinOsakaMinute != null && (pattern.shinOsakaMinute !in 0..<60 || !minutes.add(pattern.shinOsakaMinute))) found += wrong
            val span = span(pattern)
            if (span == null) {
                found += wrong
                continue
            }
            for (position in span) {
                val station = stations[position]
                if (station.id in pattern.stops) continue
                if (station.layout.allTrainsStop) found += Problem.AllStopSkipped(pattern.id, station.id)
                if (station.layout.passing == Passing.ABSENT) found += Problem.PassedWithoutPassingTrack(pattern.id, station.id)
                if (pattern.id == SanyoPhase4WiringSpec.ALL_STATIONS_PATTERN) found += Problem.AllStopSkipped(pattern.id, station.id)
            }
        }
        // Trains an hour: each pattern is one train; a station may have more than the
        // patterns show only where the contract says so.
        for (station in stations) {
            val stopping = patterns.count { station.id in it.stops } - station.extraTerminatingTph
            if (stopping > station.tphMax || terminating(station.id).size < station.extraTerminatingTph) {
                found += Problem.TrainsPerHour(station.id)
            }
            if (stopping < station.tphMin && !has("station:${station.id}", "daytimeDownTph")) {
                found += Problem.PendingMissing("station:${station.id}|daytimeDownTph")
            }
        }
    }

    // Depots

    private fun checkDepots(found: MutableList<Problem>) {
        val stationIDs = stations.map { it.id }.toSet()
        val ids = mutableSetOf<String>()
        for (depot in depots) {
            val wrong = Problem.Depot(depot.id)
            if (!ids.add(depot.id)) found += Problem.Duplicate("depot:${depot.id}")
            if (depot.station !in stationIDs) found += wrong
            if (depot.inspectionTracks < 1 || depot.stablingTracks < 1 || depot.testTracks < 0) found += wrong
            val numbers = depot.arrivalTracks.flatMap { it.numbers }
            if (numbers.toSet().size != numbers.size || depot.arrivalTracks.any { it.cars < 1 || it.numbers.isEmpty() }) found += wrong
        }
        // A train that turns inside the map needs a depot at that station, with room for
        // its length where the depot's tracks are known.
        for (station in stations) {
            val turning = terminating(station.id) + originating(station.id)
            if (turning.isEmpty()) continue
            val depot = depots.firstOrNull { it.station == station.id }
            if (depot == null) {
                found += Problem.Depot("none at ${station.id}")
                continue
            }
            if (depot.arrivalTracks.isEmpty()) continue
            for (pattern in turning) {
                if (depot.arrivalTracks.none { it.cars >= pattern.cars }) found += Problem.Depot("${depot.id} too short for ${pattern.id}")
            }
        }
    }

    // Voice

    private fun checkVoice(found: MutableList<Problem>) {
        val byID = stations.firstBy { it.id }
        val seen = mutableSetOf<String>()
        for (entry in voiceOverrides) {
            val key = "${entry.language.rawValue}|${entry.station}"
            val wrong = Problem.Voice(key)
            if (!seen.add(key)) found += Problem.Duplicate("voice:$key")
            val station = byID[entry.station]
            if (station == null) {
                found += wrong
                continue
            }
            if (entry.misreadings.isEmpty() || entry.writeAs in entry.misreadings || entry.writeAs.isEmpty()) found += wrong
            if (entry.language == Voice.JA && entry.writeAs != station.kana) found += wrong
            if (checksAnnouncer) {
                val name = if (entry.language == Voice.JA) station.ja else station.zh
                val language = if (entry.language == Voice.JA) AdvisorLanguage.JAPANESE else AdvisorLanguage.TRADITIONAL_CHINESE
                val spoken = announcerSpoken(name, language)
                if (spoken != name && spoken != entry.writeAs) found += Problem.AnnouncerConflict(key)
            }
        }
        for (station in stations) {
            for ((language, risk) in listOf(Voice.JA to station.ttsJA, Voice.ZH to station.ttsZH)) {
                val key = "${language.rawValue}|${station.id}"
                if ((risk != Risk.LOW) != (key in seen)) found += Problem.Voice(key)
            }
        }
    }

    // Traction

    private fun checkTraction(found: MutableList<Problem>) {
        for (a in Traction.entries) {
            for (b in Traction.entries.drop(a.ordinal + 1)) {
                val listed = forbidden.count { setOf(it.a, it.b) == setOf(a, b) }
                if (a.isGaugeOnlyBlindSpot(b) && listed == 0) found += Problem.ForbiddenUnlisted(a.rawValue, b.rawValue)
                if (listed > 1) found += Problem.Duplicate("forbidden:${a.rawValue}|${b.rawValue}")
            }
        }
        for (pair in forbidden) {
            // A class shares track with itself, so a pair of one class twice is wrong as well.
            if (pair.a.canShareTrack(pair.b) || pair.reason.isEmpty()) found += Problem.ForbiddenWrong(pair.a.rawValue, pair.b.rawValue)
        }
        val byID = regionalLines.firstBy { it.id }
        for (run in throughRunning) {
            val a = byID[run.lineA]
            val b = byID[run.lineB]
            if (a == null || b == null || a.id == b.id || !a.traction.canShareTrack(b.traction) ||
                forbidden.any { setOf(it.a, it.b) == setOf(a.traction, b.traction) }
            ) {
                found += Problem.ThroughRun(run.lineA, run.lineB)
            }
        }
        if (!checksGameGauge) return
        if (SanyoPhase4TrackGauge.ofRealLine(SanyoPhase4WiringSpec.SHINKANSEN_ID) != SanyoPhase4WiringSpec.SHINKANSEN_TRACTION.trackGauge) {
            found += Problem.GameGauge(SanyoPhase4WiringSpec.SHINKANSEN_ID)
        }
        for (line in regionalLines) {
            val gauge = SanyoPhase4TrackGauge.ofRealLine(line.id) ?: continue
            if (gauge != line.traction.trackGauge) found += Problem.GameGauge(line.id)
        }
    }

    // Lines

    private fun checkLines(found: MutableList<Problem>) {
        if (regionalLines.size != EXPECTED_REGIONAL_LINES) found += Problem.Count("regional lines ${regionalLines.size}")
        val ids = mutableSetOf<String>()
        for (line in regionalLines) {
            val wrong = Problem.Line(line.id)
            if (!ids.add(line.id)) found += Problem.Duplicate("line:${line.id}")
            if (':' !in line.id || line.nameJA.isEmpty() || line.nameZH.isEmpty() || line.nameEN.isEmpty()) found += Problem.EmptyField(line.id)
            if (line.termini.size != 0 && line.termini.size != 2) found += wrong
            if (line.lengthKm != null && line.lengthKm <= 0.0) found += wrong
            for (stock in line.stock) {
                val badStock = Problem.Line("${line.id}|${stock.series}")
                if (stock.carsMin != null && stock.carsMax != null && (stock.carsMin > stock.carsMax || stock.carsMin < 1)) found += badStock
                if ((stock.carsMin == null) != (stock.carsMax == null)) found += badStock
                if (stock.since != null && stock.since > SanyoPhase4WiringSpec.BASELINE_DATE) found += badStock
            }
            for (retired in line.retired) {
                if (retired.date > SanyoPhase4WiringSpec.BASELINE_DATE || line.stock.any { it.series == retired.series }) {
                    found += Problem.Line("${line.id}|${retired.series}")
                }
            }
            if (line.formationMin != null && line.formationMax != null) {
                if (line.formationMin != line.stock.sumOf { it.carsMin ?: 0 } || line.formationMax < line.formationMin) found += wrong
            }
            for (service in line.service) {
                val badService = Problem.Line("${line.id}|${service.section}")
                val given = listOf(service.tphMin, service.headwayMin, service.trainsPerDay).count { it != null }
                if (given != 1 || (service.tphMin != null) != (service.tphMax != null)) found += badService
                if (service.tphMin != null && service.tphMax != null && (service.tphMin > service.tphMax || service.tphMin < 1)) found += badService
            }
            if (line.service.isEmpty() && !has("line:${line.id}", "service")) found += Problem.PendingMissing("line:${line.id}|service")
            if (line.stock.isEmpty() && !has("line:${line.id}", "stock")) found += Problem.PendingMissing("line:${line.id}|stock")
            if (SYSTEM_TRACTION[line.system] != line.traction) found += Problem.Traction(line.id)
        }
        // Bodies shared between series point at each other.
        val allStock = regionalLines.flatMap { it.stock }
        val series = allStock.firstBy { it.series }
        for (stock in allStock) {
            if (stock.sharedBodyWith != null && series[stock.sharedBodyWith]?.sharedBodyWith != stock.series) {
                found += Problem.Line("sharedBody ${stock.series}")
            }
        }
        if (regionalLines.any { it.traction == Traction.RUBBER_DC750 } && !has("game", "guideway")) {
            found += Problem.PendingMissing("game|guideway")
        }
        if (!checksGameGauge) return
        val unregistered = regionalLines.any { it.traction.trackGauge != null && SanyoPhase4TrackGauge.ofRealLine(it.id) == null }
        if (unregistered && !has("game", "TrackGauge.ofRealLine")) found += Problem.PendingMissing("game|TrackGauge.ofRealLine")
        for (line in regionalLines) {
            if (line.traction.trackGauge == null && SanyoPhase4TrackGauge.ofRealLine(line.id) != null) found += Problem.GameGauge(line.id)
        }
    }

    // Milestones

    private fun checkMilestones(found: MutableList<Problem>) {
        val stationIDs = stations.map { it.id }.toSet()
        val lineIDs = regionalLines.map { it.id }.toSet()
        val ids = mutableSetOf<String>()
        for (milestone in milestones) {
            val wrong = Problem.Milestone(milestone.id)
            if (!ids.add(milestone.id)) found += Problem.Duplicate("milestone:${milestone.id}")
            val parts = milestone.date.split('-').filter { it.isNotEmpty() }
            if (parts.size !in 2..3 || parts.first().length != 4) found += wrong
            if ((milestone.status == SanyoPhase4MilestoneStatus.OPENED) != milestone.isInBaseline) found += wrong
            if (milestone.status == SanyoPhase4MilestoneStatus.PLANNED && !has("milestone:${milestone.id}", "date")) {
                found += Problem.PendingMissing("milestone:${milestone.id}|date")
            }
            if (milestone.status == SanyoPhase4MilestoneStatus.OPENED && parts.size != 3) found += wrong
            val subject = milestone.subject
            val known = when {
                subject.startsWith("station:") -> subject.removePrefix("station:") in stationIDs
                subject.startsWith("line:") -> subject.removePrefix("line:") in lineIDs
                else -> false
            }
            if (!known) found += wrong
        }
        for ((a, b) in milestones.zipWithNext()) {
            if (a.date >= b.date) found += Problem.Milestone("${a.id}→${b.id}")
        }
    }

    // PLATEAU and grid squares

    private fun checkPlateau(found: MutableList<Problem>) {
        val byMilestone = milestones.firstBy { it.id }
        for (station in stations) {
            val at = station.id
            val plateau = station.plateau
            if (plateau != null) {
                val wrong = Problem.Plateau(at)
                if (plateau.fiscalYears.isEmpty() || plateau.fiscalYears.any { it !in 2020..SanyoPhase4WiringSpec.BASELINE_YEAR }) found += wrong
                if (plateau.lod2Confirmed != ("LOD2" in plateau.lods)) found += wrong
                if (!plateau.lod2Confirmed && !has("plateau:$at", "lod2")) found += Problem.PendingMissing("plateau:$at|lod2")
                if (plateau.lod2AreaKm2 != null && !plateau.lod2Confirmed) found += wrong
                if (plateau.predates != null) {
                    val milestone = byMilestone[plateau.predates]
                    if (milestone?.status != SanyoPhase4MilestoneStatus.OPENED || plateau.fiscalYears.any { it > milestone.year }) found += wrong
                    if (!has("plateau:$at", "predates")) found += Problem.PendingMissing("plateau:$at|predates")
                }
            }
            val mesh = station.mesh ?: continue
            val wrong = Problem.Mesh(at)
            if (SanyoPhase4Mesh.code(mesh.lat, mesh.lon) != mesh.station) found += wrong
            val required = SanyoPhase4Mesh.required(mesh.lat, mesh.lon, withinM = SanyoPhase4WiringSpec.MUST_FETCH_WITHIN_M)
            if (!mesh.cells.containsAll(required)) found += wrong
            if (mesh.cells.toSet().size != mesh.cells.size) found += wrong
            for (cell in mesh.extra) {
                if (!SanyoPhase4Mesh.areNeighbours(cell, mesh.station)) found += Problem.Mesh("$at|$cell")
            }
        }
        if (stations.any { it.mesh == null } && !has("stations", "lat/lon")) found += Problem.PendingMissing("stations|lat/lon")
    }

    // Pending

    private fun checkPendingScopes(found: MutableList<Problem>) {
        val scopes = mapOf(
            "station" to stations.map { it.id },
            "plateau" to stations.map { it.id },
            "depot" to depots.map { it.id },
            "line" to regionalLines.map { it.id },
            "milestone" to milestones.map { it.id },
        )
        val seen = mutableSetOf<String>()
        for (item in pending) {
            val key = "${item.scope}|${item.field}"
            if (!seen.add(key)) found += Problem.Duplicate("pending:$key")
            val parts = splitOnce(item.scope)
            val known = when (val kind = parts.firstOrNull()) {
                "stations", "game" -> parts.size == 1
                else -> parts.size == 2 && parts[1] in scopes[kind].orEmpty()
            }
            if (!known || item.field.isEmpty() || item.resolveWhen.isEmpty()) found += Problem.PendingUnknown(key)
        }
    }
}

/** Each key's first element, as Swift's `Dictionary(_:uniquingKeysWith:)` is asked for; `associateBy` keeps the last. */
private fun <T> Iterable<T>.firstBy(key: (T) -> String): Map<String, T> = groupBy(key).mapValues { it.value.first() }

/** Swift's `split(separator: ":", maxSplits: 1)`: leading colons are dropped, and so is an empty rest. */
private fun splitOnce(text: String): List<String> {
    val rest = text.trimStart(':')
    return listOf(rest.substringBefore(':'), rest.substringAfter(':', "")).filter { it.isNotEmpty() }
}
