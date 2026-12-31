package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.KansaiWave3JRStationStatus.EXISTING
import io.github.a91453.railwaygame.KansaiWave3JRStationStatus.NEW
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.HIGH
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.LOW
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.MEDIUM
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.ELEVATED
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.GROUND
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.UNDERGROUND

/*
 * Decision 2114: the Android 1:1 copy of iOS's decision 1471
 * (`Sources/GamePresentation/KansaiWave3JRWiringSpec.swift`), the last group of
 * Kansai Wave 3 lines — JR West's three: the Gakkentoshi (Katamachi) Line
 * `jrwest:H`, the JR Tozai Line `jrwest:HZ` and the JR Takarazuka (Fukuchiyama)
 * Line `jrwest:G`, the `3B` block of decision 1369's contract
 * (`tools/kansai-map/kansai_wave3_spec.json`) and the lines decision 1435 drew
 * (`tools/kansai-map/kansai_wave3b_lines.json`), row for row.
 *
 * With them: the stations that are one station with a line on sale
 * (`KansaiWave3JRJoin`), the level declarations the purchase will need and
 * which of them must stand alike or one over another
 * (`KansaiWave3JRTrackLevels`), the Tozai Line's trains running through onto
 * the other two (`KansaiWave3JRThroughRun`), the Takarazuka Line's trains on
 * the Kyoto-Kobe Line's track from Osaka to Amagasaki
 * (`KansaiWave3JRSharedTrack`), what each line needs on sale before it
 * (`KansaiWave3JRPrerequisite`), the stations that must stay apart
 * (`KansaiWave3JRStationBoundary`), the single track from Kizu to Matsuiyamate
 * and where trains pass on it (`KansaiWave3JRSingleTrackContract`) and the
 * Japanese readings (`KansaiWave3JRPronunciationOverrides`).
 * `KansaiWave3JRWiringChecker` holds them to each other and to decisions
 * 1380's and 1381's tables.
 *
 * Data and pure rules only: nothing here lays track, sells a line, changes a
 * map pack, a save, GameCore or `RealTrackLevel.declared`.
 * `KansaiWave3JRWiringSpecTest` reads the Swift sources and repository JSON
 * directly and holds every table, reading, constant and rule to them.
 */

// MARK: - Supporting value types (prefixed to avoid collisions with future specs)

/**
 * The parts of the keys these tables are written in: a line `system:id`, a
 * station body `operator|name`, a row `system:id|code` and a level key
 * `system:id|name` (mirrors iOS `KansaiWave3BKey`).
 */
internal object KansaiWave3JRKey {
    /** What stands before the first [separator] of [key]; [key] where it has none. */
    fun head(key: String, separator: Char): String {
        val index = key.indexOf(separator)
        return if (index < 0) key else key.substring(0, index)
    }

    /** What stands after the first [separator] of [key]; [key] where it has none. */
    fun tail(key: String, separator: Char): String {
        val index = key.indexOf(separator)
        return if (index < 0) key else key.substring(index + 1)
    }

    /** The railway system of a line, a row or a level key. */
    fun system(key: String): String = head(head(key, '|'), ':')

    /** The line of a row or a level key. */
    fun line(key: String): String = head(key, '|')

    /** The operator of a station body. */
    fun bodyOperator(key: String): String = head(key, '|')

    /** The station name of a station body or a level key, the code of a row. */
    fun name(key: String): String = tail(key, '|')
}

/** How far apart a track's rails are, in millimetres (mirrors GameCore `RailGauge`, decision 970). */
internal enum class KansaiWave3JRRailGauge(val millimetres: Int) {
    /** The Alishan Forest Railway's 762 mm. */
    FOREST(762),

    /** The Taiwan Railway's and Japan's conventional lines' 1,067 mm. */
    CAPE(1_067),

    /** Standard gauge, 1,435 mm. */
    STANDARD(1_435),

    /** Finland's 1,524 mm. */
    BROAD(1_524),
    ;

    companion object {
        fun fromMillimetres(mm: Int): KansaiWave3JRRailGauge? =
            entries.firstOrNull { it.millimetres == mm }
    }
}

/** How a Kansai line takes its power (mirrors iOS `KansaiPowerSupply`, decision 1391). */
internal enum class KansaiWave3JRPowerSupply(val rawValue: String) {
    /** 750 V DC from a third rail. */
    DC750_THIRD_RAIL("dc750ThirdRail"),

    /** 1,500 V DC from overhead wire. */
    DC1500_OVERHEAD("dc1500Overhead"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): KansaiWave3JRPowerSupply? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** What a train needs of the track and what a line gives it (mirrors iOS `KansaiTraction`, decision 1391). */
internal data class KansaiWave3JRTraction(
    val gauge: KansaiWave3JRRailGauge,
    val power: KansaiWave3JRPowerSupply,
) {
    companion object {
        /** 1,435 mm, 750 V third rail: the Osaka Metro's and the Kita-Osaka Kyuko's. */
        val METRO_THIRD_RAIL = KansaiWave3JRTraction(KansaiWave3JRRailGauge.STANDARD, KansaiWave3JRPowerSupply.DC750_THIRD_RAIL)

        /** 1,435 mm, 1,500 V overhead: Hankyu, Hanshin, Kintetsu, the Sakaisuji Line. */
        val STANDARD_OVERHEAD = KansaiWave3JRTraction(KansaiWave3JRRailGauge.STANDARD, KansaiWave3JRPowerSupply.DC1500_OVERHEAD)

        /** 1,067 mm, 1,500 V overhead: JR West's conventional lines (and Nankai). */
        val CAPE_OVERHEAD = KansaiWave3JRTraction(KansaiWave3JRRailGauge.CAPE, KansaiWave3JRPowerSupply.DC1500_OVERHEAD)
    }
}

/** Where a real line's track is at a place: under the ground, on it, or over it on a viaduct (mirrors iOS `RealTrackLevel`). */
internal enum class KansaiWave3JRTrackLevel(val rawValue: Int, val contractName: String) {
    UNDERGROUND(-1, "underground"),
    GROUND(0, "ground"),
    ELEVATED(1, "elevated"),
    ;

    companion object {
        fun fromRawValue(rawValue: Int): KansaiWave3JRTrackLevel? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromContractName(name: String): KansaiWave3JRTrackLevel? =
            entries.firstOrNull { it.contractName == name }

        /** Snapshot of `RealTrackLevel.declared` from `RealLineSharedCorridor.swift` (locked in tests). */
        val declared: Map<String, KansaiWave3JRLevel> = linkedMapOf(
            "jrwest:A|新大阪" to KansaiWave3JRLevel(GROUND, 0),
            "osakametro:M|新大阪" to KansaiWave3JRLevel(ELEVATED, 0),
            "sanyoshinkansen:SYK|新大阪" to KansaiWave3JRLevel(ELEVATED, 1),
            "tokaidoshinkansen:TK|新大阪" to KansaiWave3JRLevel(ELEVATED, 1),
            "osakametro:M|梅田" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "hankyu:HK|大阪梅田" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:A|大阪" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:O|大阪" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:A|京都" to KansaiWave3JRLevel(GROUND, 0),
            "tokaidoshinkansen:TK|京都" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:HRK|京都" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:HRK|新大阪" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:HRK|大阪" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "osakametro:M|天王寺" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "jrwest:O|天王寺" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:HRK|天王寺" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:R|天王寺" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:R|日根野" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:S|日根野" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:HRK|日根野" to KansaiWave3JRLevel(GROUND, 0),
            "jrwest:O|西九條" to KansaiWave3JRLevel(ELEVATED, 0),
            "hanshin:HSN|西九條" to KansaiWave3JRLevel(ELEVATED, 1),
            "kintetsu:A|鶴橋" to KansaiWave3JRLevel(ELEVATED, 0),
            "jrwest:O|鶴橋" to KansaiWave3JRLevel(ELEVATED, 1),
            "hanshin:HS|大阪梅田" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "osakametro:M|難波" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "hanshin:HSN|大阪難波" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "kintetsu:A|大阪難波" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "jrwest:O|京橋" to KansaiWave3JRLevel(ELEVATED, 0),
            "keihan:KH|京橋" to KansaiWave3JRLevel(ELEVATED, 1),
            "jrwest:O|新今宮" to KansaiWave3JRLevel(ELEVATED, 0),
            "nankai:NK|新今宮" to KansaiWave3JRLevel(ELEVATED, 1),
            "keihan:KH|淀屋橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "keihan:KHN|浪花橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "keihan:KHN|大江橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "trtc:R|民權西路" to KansaiWave3JRLevel(UNDERGROUND, 1),
            "trtc:O_LUZHOU|民權西路" to KansaiWave3JRLevel(UNDERGROUND, 0),
            "trtc:O_XINZHUANG|民權西路" to KansaiWave3JRLevel(UNDERGROUND, 0),
        )

        fun declared(line: String, station: String): KansaiWave3JRLevel? = declared["$line|$station"]
    }
}

/**
 * A stretch of a real line that runs on another line's track (mirrors iOS
 * `SharedCorridorSpec`, decision 1264).
 */
internal data class KansaiWave3JRSharedCorridorSpec(
    val line: String,
    val host: String,
    val merge: Junction,
    val diverge: Junction,
    val tracks: Int = 2,
    val calls: List<String> = emptyList(),
    val overtaking: List<Overtaking> = emptyList(),
) {
    sealed interface Junction {
        data object LineStart : Junction
        data object LineEnd : Junction
        data class Past(val station: String) : Junction
        data class Before(val station: String) : Junction
        data class TracesMeet(val after: String, val before: String) : Junction
    }

    data class Overtaking(
        val station: String,
        val through: String,
        val stopping: String,
    )

    /** The stations its junctions are named by: the shared track begins or ends beside them. */
    val junctionStops: List<String>
        get() = listOf(merge, diverge).flatMap { junction ->
            when (junction) {
                Junction.LineStart, Junction.LineEnd -> emptyList()
                is Junction.Past -> listOf(junction.station)
                is Junction.Before -> listOf(junction.station)
                is Junction.TracesMeet -> listOf(junction.after, junction.before)
            }
        }
}

/** A stretch of a real line with the same number of main tracks (mirrors iOS `TrackSegmentSpec`). */
internal data class KansaiWave3JRTrackSegmentSpec(
    val from: String,
    val to: String,
    val tracks: Int,
) {
    val isDoubleTrack: Boolean get() = tracks >= 2
}

/** How many main tracks a real line has, stretch by stretch (mirrors iOS `RealLineTrackProfile`). */
internal data class KansaiWave3JRTrackProfile(
    val lines: List<String>,
    val segments: List<KansaiWave3JRTrackSegmentSpec>,
) {
    sealed interface Issue {
        data object NoSegments : Issue
        data class UnknownStation(val station: String) : Issue
        data class DuplicateStation(val station: String) : Issue
        data class Backwards(val from: String, val to: String) : Issue
        data class Tracks(val count: Int, val from: String, val to: String) : Issue
        data class NoQuadSpec(val from: String, val to: String) : Issue
        data class QuadMeetsSingle(val at: String) : Issue
        data class NotFromTheFirstStop(val station: String) : Issue
        data class NotToTheLastStop(val station: String) : Issue
        data class NotContiguous(val after: String, val next: String) : Issue
    }

    /** A station where the number of main tracks changes. */
    data class Cut(
        val stop: Int,
        val name: String,
        val before: Int,
        val after: Int,
    ) {
        val doubleBefore: Boolean get() = before > after
    }

    /** A stretch of single track between two places trains can pass at, or from one to an end of the line. */
    data class SingleTrackBlock(
        val from: Int,
        val to: Int,
        val deadEnd: Boolean,
    ) {
        /** The least time between two trains the same way through it, with a train the other way between them. */
        fun leastHeadway(run: Long, turn: Long = 0L): Long = 2L * run + if (deadEnd) turn else 0L
    }

    /** What is wrong with this profile for a line whose stations are [stops]. */
    fun issues(stops: List<String>): List<Issue> {
        if (segments.isEmpty()) return listOf(Issue.NoSegments)
        val found = mutableListOf<Issue>()
        if (segments.any { it.tracks == 4 }) {
            val seen = mutableSetOf<String>()
            for (stop in stops) {
                if (!seen.add(stop)) found.add(Issue.DuplicateStation(stop))
            }
        }
        for (segment in segments) {
            if (segment.tracks !in VALID_TRACK_COUNTS) {
                found.add(Issue.Tracks(segment.tracks, segment.from, segment.to))
            }
            if (segment.tracks == 4) {
                found.add(Issue.NoQuadSpec(segment.from, segment.to))
            }
            val from = stops.indexOf(segment.from)
            if (from < 0) {
                found.add(Issue.UnknownStation(segment.from))
                continue
            }
            val to = stops.lastIndexOf(segment.to)
            if (to < 0) {
                found.add(Issue.UnknownStation(segment.to))
                continue
            }
            if (to <= from) found.add(Issue.Backwards(segment.from, segment.to))
        }
        if (stops.isNotEmpty() && segments.first().from != stops.first()) {
            found.add(Issue.NotFromTheFirstStop(segments.first().from))
        }
        if (stops.isNotEmpty() && segments.last().to != stops.last()) {
            found.add(Issue.NotToTheLastStop(segments.last().to))
        }
        for (index in 0 until segments.size - 1) {
            val before = segments[index]
            val next = segments[index + 1]
            if (before.to != next.from) found.add(Issue.NotContiguous(before.to, next.from))
            if (setOf(before.tracks, next.tracks) == setOf(1, 4)) found.add(Issue.QuadMeetsSingle(before.to))
        }
        return found
    }

    /** The main tracks of each leg of a line whose stations are [stops]; `null` where the profile does not fit. */
    fun legs(stops: List<String>): List<Int>? {
        if (stops.size < 2 || issues(stops).isNotEmpty()) return null
        val legs = IntArray(stops.size - 1)
        for (segment in segments) {
            val from = stops.indexOf(segment.from)
            val to = stops.lastIndexOf(segment.to)
            if (from < 0 || to < 0) return null
            for (leg in from until to) legs[leg] = segment.tracks
        }
        return if (legs.any { it == 0 }) null else legs.toList()
    }

    /** The tracks every stretch has, where they all have as many; `null` for a mixed one. */
    val uniformTracks: Int?
        get() {
            val first = segments.firstOrNull() ?: return null
            return if (segments.all { it.tracks == first.tracks }) first.tracks else null
        }

    /** The stations where the track count changes, in the line's order. */
    fun cuts(stops: List<String>): List<Cut> {
        val legs = legs(stops) ?: return emptyList()
        return (1 until legs.size).mapNotNull { leg ->
            if (legs[leg - 1] == legs[leg]) null else Cut(stop = leg, name = stops[leg], before = legs[leg - 1], after = legs[leg])
        }
    }

    /** The stations of the line's single stretches where two trains can pass each other, by index. */
    fun passingStops(stops: List<String>, tracks: Map<String, Int>): List<Int> {
        val legs = legs(stops) ?: return emptyList()
        return stops.indices.filter { stop ->
            val before = if (stop > 0) legs[stop - 1] else null
            val after = if (stop < legs.size) legs[stop] else null
            if (before != 1 && after != 1) {
                false
            } else {
                (tracks[stops[stop]] ?: 1) >= 2 || (before ?: 0) >= 2 || (after ?: 0) >= 2
            }
        }
    }

    /** The line's single stretches as blocks, in its order. */
    fun singleTrackBlocks(stops: List<String>, tracks: Map<String, Int>): List<SingleTrackBlock> {
        val legs = legs(stops) ?: return emptyList()
        val passing = passingStops(stops, tracks).toSet()
        val blocks = mutableListOf<SingleTrackBlock>()
        var start: Int? = null
        for (leg in legs.indices) {
            if (legs[leg] != 1) {
                start = null
                continue
            }
            val from = start ?: leg
            val ends = leg == legs.lastIndex || legs[leg + 1] != 1 || (leg + 1) in passing
            if (!ends) {
                start = from
                continue
            }
            val deadEnd = (from == 0 && 0 !in passing) || (leg + 1 == stops.lastIndex && (leg + 1) !in passing)
            blocks.add(SingleTrackBlock(from = from, to = leg + 1, deadEnd = deadEnd))
            start = null
        }
        return blocks
    }

    companion object {
        private val VALID_TRACK_COUNTS = setOf(1, 2, 4)

        /** The profile of a line with [tracks] main tracks all its way, from its first station to its last. */
        fun uniform(line: String, from: String, to: String, tracks: Int): KansaiWave3JRTrackProfile =
            KansaiWave3JRTrackProfile(
                lines = listOf(line),
                segments = listOf(KansaiWave3JRTrackSegmentSpec(from = from, to = to, tracks = tracks)),
            )
    }
}

// MARK: - Core Wave 3 JR wiring spec (decision 1471)

/** How likely a station name is to be misread by a Japanese voice. */
internal enum class KansaiWave3JRTTSRisk(val rawValue: String) {
    LOW("低"),
    MEDIUM("中"),
    HIGH("高"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): KansaiWave3JRTTSRisk? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Whom a station row belongs to (decision 1369 §1): a station these lines build, or one the map already has. */
internal enum class KansaiWave3JRStationStatus(val rawValue: String) {
    NEW("new"),
    EXISTING("existing"),
    SHARED("shared"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): KansaiWave3JRStationStatus? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** One station of a JR line, as the contract lists it. */
internal data class KansaiWave3JRStation(
    /** JR West's station number (with the contract's `Z` for the Tozai Line's row of Kyobashi). */
    val code: String,
    /** The Traditional Chinese name, also the station's voice key. */
    val zhKey: String,
    val jaName: String,
    val enName: String,
    /** The reading in hiragana (the long-vowel mark allowed). */
    val hiraganaReading: String,
    val ttsRisk: KansaiWave3JRTTSRisk,
    /** The station body, `jrwest|<zhKey>`: rows with one key are one station. */
    val canonicalStationKey: String,
    val status: KansaiWave3JRStationStatus,
) {
    /** What a Japanese voice is given: the reading where the name is at risk, the name itself otherwise (`writtenText_ja`). */
    val writtenTextJa: String get() = if (ttsRisk == LOW) jaName else hiraganaReading
}

/** A JR line, its stations in the contract's order. */
internal data class KansaiWave3JRLine(
    val id: String,
    val zhName: String,
    val jaName: String,
    val enName: String,
    val stations: List<KansaiWave3JRStation>,
) {
    /** `jrwest`. */
    val system: String get() = KansaiWave3JRKey.system(id)

    /** `<line>|<code>`, the contract's row reference. */
    fun row(station: KansaiWave3JRStation): String = "$id|${station.code}"

    /** `<line>|<zhKey>`, the key of `RealTrackLevel.declared`. */
    fun levelKey(station: KansaiWave3JRStation): String = "$id|${station.zhKey}"

    /** Its stops by their Chinese names, as a sold line's are. */
    val stops: List<String> get() = stations.map { it.zhKey }

    /** Its two ends' rows: where the purchase takes a station near the first stop as its own. */
    val endRows: List<String> get() = listOfNotNull(stations.firstOrNull(), stations.lastOrNull()).map { row(it) }
}

internal object KansaiWave3JRWiringSpec {
    val gakkentoshi = KansaiWave3JRLine(
        id = "jrwest:H",
        zhName = "JR 學研都市線",
        jaName = "学研都市線",
        enName = "Gakkentoshi Line",
        stations = listOf(
            KansaiWave3JRStation("JR-H18", "木津", "木津", "Kizu", "きづ", HIGH, "jrwest|木津", NEW),
            KansaiWave3JRStation("JR-H19", "西木津", "西木津", "Nishikizu", "にしきづ", MEDIUM, "jrwest|西木津", NEW),
            KansaiWave3JRStation("JR-H20", "祝園", "祝園", "Hosono", "ほうその", HIGH, "jrwest|祝園", NEW),
            KansaiWave3JRStation("JR-H21", "下狛", "下狛", "Shimokoma", "しもこま", HIGH, "jrwest|下狛", NEW),
            KansaiWave3JRStation("JR-H22", "JR三山木", "JR三山木", "JR Miyamaki", "じぇいあーるみやまき", HIGH, "jrwest|JR三山木", NEW),
            KansaiWave3JRStation("JR-H23", "同志社前", "同志社前", "Doshishamae", "どうししゃまえ", HIGH, "jrwest|同志社前", NEW),
            KansaiWave3JRStation("JR-H24", "京田邊", "京田辺", "Kyotanabe", "きょうたなべ", MEDIUM, "jrwest|京田邊", NEW),
            KansaiWave3JRStation("JR-H25", "大住", "大住", "Osumi", "おおすみ", HIGH, "jrwest|大住", NEW),
            KansaiWave3JRStation("JR-H26", "松井山手", "松井山手", "Matsuiyamate", "まついやまて", MEDIUM, "jrwest|松井山手", NEW),
            KansaiWave3JRStation("JR-H27", "長尾", "長尾", "Nagao", "ながお", MEDIUM, "jrwest|長尾", NEW),
            KansaiWave3JRStation("JR-H28", "藤阪", "藤阪", "Fujisaka", "ふじさか", MEDIUM, "jrwest|藤阪", NEW),
            KansaiWave3JRStation("JR-H29", "津田", "津田", "Tsuda", "つだ", MEDIUM, "jrwest|津田", NEW),
            KansaiWave3JRStation("JR-H30", "河內磐船", "河内磐船", "Kawachi-Iwafune", "かわちいわふね", HIGH, "jrwest|河內磐船", NEW),
            KansaiWave3JRStation("JR-H31", "星田", "星田", "Hoshida", "ほしだ", HIGH, "jrwest|星田", NEW),
            KansaiWave3JRStation("JR-H32", "寢屋川公園", "寝屋川公園", "Neyagawa-Koen", "ねやがわこうえん", MEDIUM, "jrwest|寢屋川公園", NEW),
            KansaiWave3JRStation("JR-H33", "忍之丘", "忍ケ丘", "Shinobugaoka", "しのぶがおか", HIGH, "jrwest|忍之丘", NEW),
            KansaiWave3JRStation("JR-H34", "四條畷", "四条畷", "Shijonawate", "しじょうなわて", HIGH, "jrwest|四條畷", NEW),
            KansaiWave3JRStation("JR-H35", "野崎", "野崎", "Nozaki", "のざき", MEDIUM, "jrwest|野崎", NEW),
            KansaiWave3JRStation("JR-H36", "住道", "住道", "Suminodo", "すみのどう", HIGH, "jrwest|住道", NEW),
            KansaiWave3JRStation("JR-H37", "鴻池新田", "鴻池新田", "Konoike-shinden", "こうのいけしんでん", MEDIUM, "jrwest|鴻池新田", NEW),
            KansaiWave3JRStation("JR-H38", "德庵", "徳庵", "Tokuan", "とくあん", HIGH, "jrwest|德庵", NEW),
            KansaiWave3JRStation("JR-H39", "放出", "放出", "Hanaten", "はなてん", HIGH, "jrwest|放出", NEW),
            KansaiWave3JRStation("JR-H40", "鴫野", "鴫野", "Shigino", "しぎの", HIGH, "jrwest|鴫野", NEW),
            KansaiWave3JRStation("JR-H41", "京橋", "京橋", "Kyobashi", "きょうばし", LOW, "jrwest|京橋", EXISTING),
        ),
    )

    val tozai = KansaiWave3JRLine(
        id = "jrwest:HZ",
        zhName = "JR 東西線",
        jaName = "JR東西線",
        enName = "JR Tozai Line",
        stations = listOf(
            KansaiWave3JRStation("JR-H41Z", "京橋", "京橋", "Kyobashi", "きょうばし", LOW, "jrwest|京橋", EXISTING),
            KansaiWave3JRStation("JR-H42", "大阪城北詰", "大阪城北詰", "Osakajo-kitazume", "おおさかじょうきたづめ", MEDIUM, "jrwest|大阪城北詰", NEW),
            KansaiWave3JRStation("JR-H43", "大阪天滿宮", "大阪天満宮", "Osaka Temmangu", "おおさかてんまんぐう", MEDIUM, "jrwest|大阪天滿宮", NEW),
            KansaiWave3JRStation("JR-H44", "北新地", "北新地", "Kitashinchi", "きたしんち", MEDIUM, "jrwest|北新地", NEW),
            KansaiWave3JRStation("JR-H45", "新福島", "新福島", "Shin-Fukushima", "しんふくしま", MEDIUM, "jrwest|新福島", NEW),
            KansaiWave3JRStation("JR-H46", "海老江", "海老江", "Ebie", "えびえ", HIGH, "jrwest|海老江", NEW),
            KansaiWave3JRStation("JR-H47", "御幣島", "御幣島", "Mitejima", "みてじま", HIGH, "jrwest|御幣島", NEW),
            KansaiWave3JRStation("JR-H48", "加島", "加島", "Kashima", "かしま", MEDIUM, "jrwest|加島", NEW),
            KansaiWave3JRStation("JR-H49", "尼崎", "尼崎", "Amagasaki", "あまがさき", LOW, "jrwest|尼崎", EXISTING),
        ),
    )

    val takarazuka = KansaiWave3JRLine(
        id = "jrwest:G",
        zhName = "JR 寶塚線",
        jaName = "JR宝塚線",
        enName = "JR Takarazuka Line",
        stations = listOf(
            KansaiWave3JRStation("JR-G47", "大阪", "大阪", "Osaka", "おおさか", LOW, "jrwest|大阪", EXISTING),
            KansaiWave3JRStation("JR-G48", "塚本", "塚本", "Tsukamoto", "つかもと", MEDIUM, "jrwest|塚本", EXISTING),
            KansaiWave3JRStation("JR-G49", "尼崎", "尼崎", "Amagasaki", "あまがさき", LOW, "jrwest|尼崎", EXISTING),
            KansaiWave3JRStation("JR-G50", "塚口", "塚口", "Tsukaguchi", "つかぐち", HIGH, "jrwest|塚口", NEW),
            KansaiWave3JRStation("JR-G51", "猪名寺", "猪名寺", "Inadera", "いなでら", HIGH, "jrwest|猪名寺", NEW),
            KansaiWave3JRStation("JR-G52", "伊丹", "伊丹", "Itami", "いたみ", MEDIUM, "jrwest|伊丹", NEW),
            KansaiWave3JRStation("JR-G53", "北伊丹", "北伊丹", "Kita-Itami", "きたいたみ", MEDIUM, "jrwest|北伊丹", NEW),
            KansaiWave3JRStation("JR-G54", "川西池田", "川西池田", "Kawanishi-Ikeda", "かわにしいけだ", MEDIUM, "jrwest|川西池田", NEW),
            KansaiWave3JRStation("JR-G55", "中山寺", "中山寺", "Nakayamadera", "なかやまでら", HIGH, "jrwest|中山寺", NEW),
            KansaiWave3JRStation("JR-G56", "寶塚", "宝塚", "Takarazuka", "たからづか", MEDIUM, "jrwest|寶塚", NEW),
            KansaiWave3JRStation("JR-G57", "生瀨", "生瀬", "Namaze", "なまぜ", HIGH, "jrwest|生瀨", NEW),
            KansaiWave3JRStation("JR-G58", "西宮名鹽", "西宮名塩", "Nishinomiya-Najio", "にしのみやなじお", HIGH, "jrwest|西宮名鹽", NEW),
            KansaiWave3JRStation("JR-G59", "武田尾", "武田尾", "Takedao", "たけだお", HIGH, "jrwest|武田尾", NEW),
            KansaiWave3JRStation("JR-G60", "道場", "道場", "Dojo", "どうじょう", MEDIUM, "jrwest|道場", NEW),
            KansaiWave3JRStation("JR-G61", "三田", "三田", "Sanda", "さんだ", HIGH, "jrwest|三田", NEW),
            KansaiWave3JRStation("JR-G62", "新三田", "新三田", "Shin-Sanda", "しんさんだ", HIGH, "jrwest|新三田", NEW),
            KansaiWave3JRStation("JR-G63", "廣野", "広野", "Hirono", "ひろの", HIGH, "jrwest|廣野", NEW),
            KansaiWave3JRStation("JR-G64", "相野", "相野", "Aino", "あいの", HIGH, "jrwest|相野", NEW),
            KansaiWave3JRStation("JR-G65", "藍本", "藍本", "Aimoto", "あいもと", HIGH, "jrwest|藍本", NEW),
            KansaiWave3JRStation("JR-G66", "草野", "草野", "Kusano", "くさの", MEDIUM, "jrwest|草野", NEW),
            KansaiWave3JRStation("JR-G67", "古市", "古市", "Furuichi", "ふるいち", HIGH, "jrwest|古市", NEW),
            KansaiWave3JRStation("JR-G68", "南矢代", "南矢代", "Minami-Yashiro", "みなみやしろ", HIGH, "jrwest|南矢代", NEW),
            KansaiWave3JRStation("JR-G69", "篠山口", "篠山口", "Sasayamaguchi", "ささやまぐち", HIGH, "jrwest|篠山口", NEW),
        ),
    )

    /** The three lines in the contract's order. */
    val lines: List<KansaiWave3JRLine> = listOf(gakkentoshi, tozai, takarazuka)

    /**
     * 56 rows: 50 stations the three lines build, 6 rows on stations of lines
     * on sale (Kyobashi twice, Amagasaki twice, Osaka, Tsukamoto), none on a
     * station another row builds.
     */
    const val EXPECTED_ROWS = 56
    const val EXPECTED_NEW_STATIONS = 50
    val expectedNewByLine: Map<String, Int> = linkedMapOf(
        "jrwest:H" to 23,
        "jrwest:HZ" to 7,
        "jrwest:G" to 20,
    )

    /** All three run 1,067 mm track under a 1,500 V wire, as the lines they join and run onto (decision 1391). */
    val traction: KansaiWave3JRTraction = KansaiWave3JRTraction.CAPE_OVERHEAD

    /** The lines on sale a row of these lines is one station with (`tools/kansai-map/kansai_contracts.py` `ON_SALE`). */
    val joinedLinesOnSale: List<String> = listOf("jrwest:A", "jrwest:O", "jrwest:HRK")

    /** How near a station of the company's a line's first stop takes it as its own (`RealLineAcquisition.junctionReach`), in metres. */
    const val JUNCTION_REACH_METRES = 450
}

// MARK: - Joins

/** Rows that are one station body (the contract's `shared`): each a station of a line on sale, which every JR row of it reuses. */
internal data class KansaiWave3JRJoin(
    val canonicalStationKey: String,
    /** `<line>|<code>` of every row, these lines' and the lines on sale's, in the contract's order. */
    val members: List<String>,
) {
    companion object {
        val wave3JR: List<KansaiWave3JRJoin> = listOf(
            // Kyobashi: the Gakkentoshi and Tozai Lines' ground platforms under
            // the Loop Line's viaduct (Keihan's is over it, one station by
            // decision 1349's storeys).
            KansaiWave3JRJoin(
                canonicalStationKey = "jrwest|京橋",
                members = listOf("jrwest:H|JR-H41", "jrwest:HZ|JR-H41Z", "jrwest:O|JR-O08"),
            ),
            // Amagasaki: the Tozai Line's end beside the Kyoto-Kobe Line, where
            // the Takarazuka Line turns north.
            KansaiWave3JRJoin(
                canonicalStationKey = "jrwest|尼崎",
                members = listOf("jrwest:HZ|JR-H49", "jrwest:G|JR-G49", "jrwest:A|JR-A49"),
            ),
            KansaiWave3JRJoin(
                canonicalStationKey = "jrwest|大阪",
                members = listOf("jrwest:G|JR-G47", "jrwest:A|JR-A47", "jrwest:O|JR-O11", "jrwest:HRK|JR-HRK03"),
            ),
            KansaiWave3JRJoin(
                canonicalStationKey = "jrwest|塚本",
                members = listOf("jrwest:G|JR-G48", "jrwest:A|JR-A48"),
            ),
        )
    }
}

// MARK: - Levels

/** A level and tier as `RealTrackLevel.declared` holds them. */
internal data class KansaiWave3JRLevel(
    val level: KansaiWave3JRTrackLevel,
    val tier: Int,
)

/** Of two lines' platforms at one station, which stands under the other. */
internal data class KansaiWave3JRLevelOrder(
    val station: String,
    /** The level keys, `<line>|<zhKey>`. */
    val lower: String,
    val upper: String,
)

/**
 * The level declarations the three lines' wiring adds to `RealTrackLevel.declared`,
 * the line-station pairs it leaves out, and which platforms stand alike or one
 * over another.
 */
internal object KansaiWave3JRTrackLevels {
    /** The contract's `trackLevels` of the three lines. */
    val contracted: Map<String, KansaiWave3JRLevel> = linkedMapOf(
        // Osaka: beside the Kyoto-Kobe and Loop Lines on their viaduct.
        "jrwest:G|大阪" to KansaiWave3JRLevel(ELEVATED, 0),
        // Kyobashi: on the ground under the Loop Line.
        "jrwest:H|京橋" to KansaiWave3JRLevel(GROUND, 0),
        "jrwest:HZ|京橋" to KansaiWave3JRLevel(GROUND, 0),
        // Amagasaki: three lines' platforms side by side on the ground.
        "jrwest:HZ|尼崎" to KansaiWave3JRLevel(GROUND, 0),
        "jrwest:G|尼崎" to KansaiWave3JRLevel(GROUND, 0),
        // Kitashinchi, under the ground, its own station beside Umeda's.
        "jrwest:HZ|北新地" to KansaiWave3JRLevel(UNDERGROUND, 0),
    )

    /** The contract's `trackLevels` of a line on sale these lines meet, not yet in the game's. */
    val neighbours: Map<String, KansaiWave3JRLevel> = linkedMapOf(
        "jrwest:A|尼崎" to KansaiWave3JRLevel(GROUND, 0),
    )

    /** Written for a boundary: decision 1381's (`KansaiWave3BTrackLevels.proposed`) for Ebie beside the Sennichimae Line's Nodahanshin. */
    val proposed: Map<String, KansaiWave3JRLevel> = linkedMapOf(
        "jrwest:HZ|海老江" to KansaiWave3JRLevel(UNDERGROUND, 0),
    )

    /** All three. */
    val declared: Map<String, KansaiWave3JRLevel> = LinkedHashMap<String, KansaiWave3JRLevel>().apply {
        putAll(contracted)
        for ((key, value) in neighbours) putIfAbsent(key, value)
        for ((key, value) in proposed) putIfAbsent(key, value)
    }

    /** The contract's `undeclared` of the three lines: JR's and Hankyu's Takarazuka are two stations and neither is declared (decision 1380). */
    val undeclared: List<String> = listOf(
        "jrwest:G|寶塚",
    )

    /** Platforms of one station that stand at one level and tier, side by side (decision 848). */
    val alike: List<List<String>> = listOf(
        listOf("jrwest:G|大阪", "jrwest:A|大阪", "jrwest:O|大阪"),
        listOf("jrwest:H|京橋", "jrwest:HZ|京橋"),
        listOf("jrwest:HZ|尼崎", "jrwest:G|尼崎", "jrwest:A|尼崎"),
    )

    /** Platforms one over another. */
    val orders: List<KansaiWave3JRLevelOrder> = listOf(
        // Kyobashi's three levels: JR's two lines on the ground, the Loop Line
        // across over them, Keihan over that (decision 1349).
        KansaiWave3JRLevelOrder(station = "京橋", lower = "jrwest:H|京橋", upper = "jrwest:O|京橋"),
        KansaiWave3JRLevelOrder(station = "京橋", lower = "jrwest:HZ|京橋", upper = "jrwest:O|京橋"),
        KansaiWave3JRLevelOrder(station = "京橋", lower = "jrwest:O|京橋", upper = "keihan:KH|京橋"),
        // Osaka: Haruka under the ground (decision 1303), the Takarazuka Line
        // up beside the Kyoto-Kobe Line.
        KansaiWave3JRLevelOrder(station = "大阪", lower = "jrwest:HRK|大阪", upper = "jrwest:G|大阪"),
    )

    /** What the game declares today, from `RealTrackLevel.declared`. */
    val existing: Map<String, KansaiWave3JRLevel> get() = KansaiWave3JRTrackLevel.declared

    /** What decisions 1380 and 1381 declare for their lines and their neighbours, once wired (locked in tests). */
    val otherWaves: Map<String, KansaiWave3JRLevel> = linkedMapOf(
        "hankyu:HKKB|大阪梅田" to KansaiWave3JRLevel(ELEVATED, 0),
        "hankyu:HKTB|大阪梅田" to KansaiWave3JRLevel(ELEVATED, 0),
        "osakametro:T|東梅田" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:T|天滿橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:T|谷町四丁目" to KansaiWave3JRLevel(UNDERGROUND, 1),
        "osakametro:T|天王寺" to KansaiWave3JRLevel(UNDERGROUND, -1),
        "osakametro:C|弁天町" to KansaiWave3JRLevel(ELEVATED, 1),
        "osakametro:C|本町" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:C|谷町四丁目" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:C|森之宮" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:Y|本町" to KansaiWave3JRLevel(UNDERGROUND, 1),
        "osakametro:Y|西梅田" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:Y|難波" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:M|本町" to KansaiWave3JRLevel(UNDERGROUND, 1),
        "jrwest:HZ|北新地" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "jrwest:O|弁天町" to KansaiWave3JRLevel(ELEVATED, 0),
        "jrwest:O|森之宮" to KansaiWave3JRLevel(ELEVATED, 0),
        "osakametro:S|難波" to KansaiWave3JRLevel(UNDERGROUND, -1),
        "osakametro:K|日本橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:S|日本橋" to KansaiWave3JRLevel(UNDERGROUND, -1),
        "osakametro:S|鶴橋" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:C|九條" to KansaiWave3JRLevel(ELEVATED, 0),
        "hanshin:HSN|九條" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:S|野田阪神" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "hanshin:HS|野田" to KansaiWave3JRLevel(ELEVATED, 0),
        "jrwest:HZ|海老江" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "osakametro:K|天下茶屋" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "hanshin:HS|神戶三宮" to KansaiWave3JRLevel(UNDERGROUND, 0),
        "hankyu:HKKB|神戶三宮" to KansaiWave3JRLevel(ELEVATED, 0),
        "jrwest:A|三之宮" to KansaiWave3JRLevel(ELEVATED, 0),
        "nankai:NK|難波" to KansaiWave3JRLevel(ELEVATED, 0),
    )

    /** What decisions 1380 and 1381 leave out or measure first (locked in tests). */
    val otherWavesUndeclared: List<String> = listOf(
        "hankyu:HKTB|寶塚",
        "jrwest:G|寶塚",
        "hankyu:HK|十三",
        "hankyu:HKKB|十三",
        "hankyu:HKTB|十三",
        "osakametro:C|堺筋本町",
        "osakametro:M|大國町",
        "osakametro:Y|大國町",
        "hankyu:HK|淡路",
        "osakametro:K|堺筋本町",
        "osakametro:C|阿波座",
        "osakametro:S|阿波座",
        "osakametro:K|天神橋筋六丁目",
        "osakametro:K|南森町",
        "osakametro:S|谷町九丁目",
        "osakametro:K|動物園前",
    )
}

// MARK: - Through running and shared track

/** A line's trains running on from its end onto another line, at a station both have. */
internal data class KansaiWave3JRThroughRun(
    val from: String,
    val onto: String,
    /** The station, by its Chinese name: an end of [from]. */
    val at: String,
    /** The contract's `shared` key holding both lines there. */
    val sharedKey: String,
    /** [onto]'s next stop the through trains run to. */
    val onwardTo: String,
) {
    companion object {
        val wave3JR: List<KansaiWave3JRThroughRun> = listOf(
            // The Tozai Line's trains go on as Gakkentoshi Line trains at
            // Kyobashi, and on to the Takarazuka Line northward at Amagasaki.
            KansaiWave3JRThroughRun(from = "jrwest:HZ", onto = "jrwest:H", at = "京橋", sharedKey = "jrwest|京橋", onwardTo = "鴫野"),
            KansaiWave3JRThroughRun(from = "jrwest:HZ", onto = "jrwest:G", at = "尼崎", sharedKey = "jrwest|尼崎", onwardTo = "塚口"),
        )
    }
}

/** A line's trains on another line's track, calling at its platforms. */
internal data class KansaiWave3JRSharedTrack(
    val line: String,
    val host: String,
    /** The stops it shares, in its own order, from its first: the host's stops, one after another. */
    val calls: List<String>,
    /** The host's main tracks there. */
    val tracks: Int,
) {
    /**
     * As decision 1264's corridor would say it: from the line's start to just
     * past its last call. Not in `SharedCorridorSpec.declared`: nothing lays it yet.
     */
    val corridor: KansaiWave3JRSharedCorridorSpec
        get() = KansaiWave3JRSharedCorridorSpec(
            line = line,
            host = host,
            merge = KansaiWave3JRSharedCorridorSpec.Junction.LineStart,
            diverge = KansaiWave3JRSharedCorridorSpec.Junction.Past(calls.lastOrNull() ?: ""),
            tracks = tracks,
            calls = calls,
        )

    companion object {
        /**
         * The Takarazuka Line's trains from Osaka by Tsukamoto to Amagasaki run
         * on the Kyoto-Kobe Line's four tracks (decision 1435's `trackSections`),
         * and leave them past Amagasaki for Tsukaguchi.
         */
        val takarazukaOnKyotoKobe = KansaiWave3JRSharedTrack(
            line = "jrwest:G",
            host = "jrwest:A",
            calls = listOf("大阪", "塚本", "尼崎"),
            tracks = 4,
        )

        val wave3JR: List<KansaiWave3JRSharedTrack> = listOf(takarazukaOnKyotoKobe)
    }
}

/** What must be on sale before a line can be wired, and the ends it is sold between. */
internal data class KansaiWave3JRPrerequisite(
    val line: String,
    val from: String,
    val to: String,
    /** Lines on sale whose station a row of the line is. */
    val joinsOnSale: List<String>,
    /** The line whose track it runs on, if any. */
    val runsOn: String?,
    /** Lines of this group its trains run on to (`KansaiWave3JRThroughRun`). */
    val runsThroughOnto: List<String>,
) {
    companion object {
        val wave3JR: List<KansaiWave3JRPrerequisite> = listOf(
            KansaiWave3JRPrerequisite(
                line = "jrwest:H",
                from = "木津",
                to = "京橋",
                joinsOnSale = listOf("jrwest:O"),
                runsOn = null,
                runsThroughOnto = emptyList(),
            ),
            KansaiWave3JRPrerequisite(
                line = "jrwest:HZ",
                from = "京橋",
                to = "尼崎",
                joinsOnSale = listOf("jrwest:O", "jrwest:A"),
                runsOn = null,
                runsThroughOnto = listOf("jrwest:H", "jrwest:G"),
            ),
            KansaiWave3JRPrerequisite(
                line = "jrwest:G",
                from = "大阪",
                to = "篠山口",
                joinsOnSale = listOf("jrwest:A", "jrwest:O", "jrwest:HRK"),
                runsOn = "jrwest:A",
                runsThroughOnto = emptyList(),
            ),
        )
    }
}

// MARK: - Single track

/**
 * The Gakkentoshi Line is single from Kizu to Matsuiyamate and double from
 * there to Kyobashi (decision 1435's `trackSections`, after Kizugawa City).
 * Of the single stretch's stations only Hosono, JR Miyamaki, Kyotanabe and
 * Osumi have a loop where trains pass; Nishikizu, Shimokoma and Doshishamae
 * have one track, and so has Kizu for this line's trains.
 */
internal data class KansaiWave3JRSingleTrackContract(
    val line: String,
    val profile: KansaiWave3JRTrackProfile,
    /** Tracks at the single stretch's stations: the main track and its loops. */
    val stationTracks: Map<String, Int>,
    /** Where the double track ends and most trains from Kyobashi turn. */
    val cut: String,
) {
    /** The stations two trains pass at, by their names. */
    fun passingStations(stops: List<String>): List<String> =
        profile.passingStops(stops, stationTracks).map { stops[it] }

    /** The single stretch's blocks. */
    fun blocks(stops: List<String>): List<KansaiWave3JRTrackProfile.SingleTrackBlock> =
        profile.singleTrackBlocks(stops, stationTracks)

    /**
     * The least time between two trains the same way over the single stretch,
     * run as a single line is (one train the other way between them): twice the
     * longest block's run, stops on the way and, at a dead end, a turn.
     * `runs[i]` is leg `i`'s seconds.
     */
    fun leastHeadway(stops: List<String>, runs: List<Long>, dwell: Long, turn: Long): Long? {
        if (runs.size != stops.size - 1) return null
        return blocks(stops).maxOfOrNull { block ->
            var run = 0L
            for (leg in block.from until block.to) run += runs[leg]
            run += dwell * (block.to - block.from - 1).toLong()
            block.leastHeadway(run = run, turn = turn)
        }
    }

    companion object {
        val gakkentoshi = KansaiWave3JRSingleTrackContract(
            line = "jrwest:H",
            profile = KansaiWave3JRTrackProfile(
                lines = listOf("jrwest:H"),
                segments = listOf(
                    KansaiWave3JRTrackSegmentSpec(from = "木津", to = "松井山手", tracks = 1),
                    KansaiWave3JRTrackSegmentSpec(from = "松井山手", to = "京橋", tracks = 2),
                ),
            ),
            stationTracks = linkedMapOf(
                "木津" to 1,
                "西木津" to 1,
                "祝園" to 2,
                "下狛" to 1,
                "JR三山木" to 2,
                "同志社前" to 1,
                "京田邊" to 2,
                "大住" to 2,
            ),
            cut = "松井山手",
        )
    }
}

// MARK: - Readings

/**
 * The Japanese readings of the three lines' medium- and high-risk station
 * names, by each name a saved station may bear (Traditional Chinese and
 * Japanese), in the form `CabAnnouncerPronunciation` keeps for Kansai. None of
 * them is in the announcer's table yet.
 */
internal object KansaiWave3JRPronunciationOverrides {
    data class Entry(
        val zhKey: String,
        val jaName: String,
        val reading: String,
        val risk: KansaiWave3JRTTSRisk,
        /** The line whose row names the station first. */
        val line: String,
    )

    /** One entry per station name, in line order. */
    val entries: List<Entry> get() = collect(KansaiWave3JRWiringSpec.lines)

    fun collect(lines: List<KansaiWave3JRLine>): List<Entry> {
        val seen = mutableSetOf<String>()
        val result = mutableListOf<Entry>()
        for (line in lines) {
            for (station in line.stations) {
                if (station.ttsRisk != LOW && seen.add(station.zhKey)) {
                    result.add(
                        Entry(
                            zhKey = station.zhKey,
                            jaName = station.jaName,
                            reading = station.writtenTextJa,
                            risk = station.ttsRisk,
                            line = line.id,
                        ),
                    )
                }
            }
        }
        return result
    }

    /** Display name (either language) to what the voice is given. */
    val japanese: Map<String, String> get() = table(entries)

    fun table(entries: List<Entry>): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        for (entry in entries) {
            for (key in listOf(entry.zhKey, entry.jaName)) {
                if (key != entry.reading) result[key] = entry.reading
            }
        }
        return result
    }

    /**
     * Hiragana, the long-vowel mark between two of them allowed (the contract's
     * form, mirroring `KansaiWave3BPronunciationOverrides.isHiragana`).
     */
    fun isHiragana(text: String): Boolean {
        if (text.isEmpty()) return false
        val scalars = ArrayList<Int>(text.length)
        var offset = 0
        while (offset < text.length) {
            val cp = Character.codePointAt(text, offset)
            scalars.add(cp)
            offset += Character.charCount(cp)
        }
        if (scalars.first() == 0x30FC || scalars.last() == 0x30FC) return false
        var afterMark = false
        for (scalar in scalars) {
            val isMark = scalar == 0x30FC
            if (!isMark && scalar !in 0x3041..0x3096) return false
            if (isMark && afterMark) return false
            afterMark = isMark
        }
        return true
    }

    /** The names the work order names as the riskiest to read. */
    val watched: List<String> = listOf("放出", "四條畷", "同志社前", "住道", "鴻池新田", "海老江", "加島", "北伊丹", "道場")

    /**
     * Readings from decisions 1380 and 1381 (Wave 3A merged with Wave 3B,
     * keeping Wave 3A on collision; locked in tests against both Swift specs).
     */
    val otherWavesJapanese: Map<String, String> = linkedMapOf(
        "箕面萱野" to "みのおかやの", "箕面船場阪大前" to "みのおせんばはんだいまえ", "千里中央" to "せんりちゅうおう", "桃山台" to "ももやまだい",
        "綠地公園" to "りょくちこうえん", "緑地公園" to "りょくちこうえん", "江坂" to "えさか", "十三" to "じゅうそう",
        "神崎川" to "かんざきがわ", "園田" to "そのだ", "塚口" to "つかぐち", "武庫之莊" to "むこのそう",
        "武庫之荘" to "むこのそう", "西宮北口" to "にしのみやきたぐち", "夙川" to "しゅくがわ", "蘆屋川" to "あしやがわ",
        "芦屋川" to "あしやがわ", "岡本" to "おかもと", "御影" to "みかげ", "六甲" to "ろっこう",
        "王子公園" to "おうじこうえん", "春日野道" to "かすがのみち", "三國" to "みくに", "三国" to "みくに",
        "庄內" to "しょうない", "庄内" to "しょうない", "服部天神" to "はっとりてんじん", "曾根" to "そね",
        "曽根" to "そね", "岡町" to "おかまち", "豐中" to "とよなか", "豊中" to "とよなか",
        "螢池" to "ほたるがいけ", "蛍池" to "ほたるがいけ", "石橋阪大前" to "いしばしはんだいまえ", "池田" to "いけだ",
        "川西能勢口" to "かわにしのせぐち", "雲雀丘花屋敷" to "ひばりがおかはなやしき", "山本" to "やまもと", "中山觀音" to "なかやまかんのん",
        "中山観音" to "なかやまかんのん", "賣布神社" to "めふじんじゃ", "売布神社" to "めふじんじゃ", "清荒神" to "きよしこうじん",
        "寶塚" to "たからづか", "宝塚" to "たからづか", "大日" to "だいにち", "守口" to "もりぐち",
        "太子橋今市" to "たいしばしいまいち", "千林大宮" to "せんばやしおおみや", "關目高殿" to "せきめたかどの", "関目高殿" to "せきめたかどの",
        "野江內代" to "のえうちんだい", "野江内代" to "のえうちんだい", "都島" to "みやこじま", "天神橋筋六丁目" to "てんじんばしすじろくちょうめ",
        "中崎町" to "なかざきちょう", "東梅田" to "ひがしうめだ", "南森町" to "みなみもりまち", "天滿橋" to "てんまばし",
        "天満橋" to "てんまばし", "谷町四丁目" to "たにまちよんちょうめ", "谷町六丁目" to "たにまちろくちょうめ", "谷町九丁目" to "たにまちきゅうちょうめ",
        "四天王寺前夕陽丘" to "してんのうじまえゆうひがおか", "四天王寺前夕陽ケ丘" to "してんのうじまえゆうひがおか", "天王寺" to "てんのうじ", "阿倍野" to "あべの",
        "文之里" to "ふみのさと", "文の里" to "ふみのさと", "田邊" to "たなべ", "田辺" to "たなべ",
        "駒川中野" to "こまがわなかの", "平野" to "ひらの", "喜連瓜破" to "きれうりわり", "出戶" to "でと",
        "出戸" to "でと", "長原" to "ながはら", "八尾南" to "やおみなみ", "夢洲" to "ゆめしま",
        "宇宙廣場" to "こすもすくえあ", "コスモスクエア" to "こすもすくえあ", "大阪港" to "おおさかこう", "朝潮橋" to "あさしおばし",
        "弁天町" to "べんてんちょう", "九條" to "くじょう", "九条" to "くじょう", "阿波座" to "あわざ",
        "本町" to "ほんまち", "堺筋本町" to "さかいすじほんまち", "綠橋" to "みどりばし", "緑橋" to "みどりばし",
        "深江橋" to "ふかえばし", "高井田" to "たかいだ", "長田" to "ながた", "西梅田" to "にしうめだ",
        "肥後橋" to "ひごばし", "四橋" to "よつばし", "四ツ橋" to "よつばし", "花園町" to "はなぞのちょう",
        "岸里" to "きしのさと", "玉出" to "たまで", "北加賀屋" to "きたかがや", "住之江公園" to "すみのえこうえん",
        "扇町" to "おうぎまち", "長堀橋" to "ながほりばし", "日本橋" to "にっぽんばし", "惠美須町" to "えびすちょう",
        "恵美須町" to "えびすちょう", "天下茶屋" to "てんがちゃや", "野田阪神" to "のだはんしん", "玉川" to "たまがわ",
        "西長堀" to "にしながほり", "鶴橋" to "つるはし", "今里" to "いまざと", "新深江" to "しんふかえ",
        "小路" to "しょうじ", "北巽" to "きたたつみ", "南巽" to "みなみたつみ", "近鐵日本橋" to "きんてつにっぽんばし",
        "近鉄日本橋" to "きんてつにっぽんばし", "大阪上本町" to "おおさかうえほんまち", "布施" to "ふせ", "河內永和" to "かわちえいわ",
        "河内永和" to "かわちえいわ", "河內小阪" to "かわちこさか", "河内小阪" to "かわちこさか", "八戶之里" to "やえのさと",
        "八戸ノ里" to "やえのさと", "河內花園" to "かわちはなぞの", "河内花園" to "かわちはなぞの", "瓢簞山" to "ひょうたんやま",
        "瓢箪山" to "ひょうたんやま", "枚岡" to "ひらおか", "額田" to "ぬかた", "石切" to "いしきり",
        "富雄" to "とみお", "菖蒲池" to "あやめいけ", "大和西大寺" to "やまとさいだいじ", "新大宮" to "しんおおみや",
        "姬島" to "ひめじま", "姫島" to "ひめじま", "千船" to "ちぶね", "杭瀨" to "くいせ",
        "杭瀬" to "くいせ", "大物" to "だいもつ", "出屋敷" to "でやしき", "尼崎泳池前" to "あまがさきせんたーぷーるまえ",
        "尼崎センタープール前" to "あまがさきせんたーぷーるまえ", "武庫川" to "むこがわ", "鳴尾・武庫川女子大前" to "なるお・むこがわじょしだいまえ", "甲子園" to "こうしえん",
        "久壽川" to "くすがわ", "久寿川" to "くすがわ", "今津" to "いまづ", "香櫨園" to "こうろえん",
        "打出" to "うちで", "青木" to "おおぎ", "魚崎" to "うおざき", "石屋川" to "いしやがわ",
        "新在家" to "しんざいけ", "出來島" to "できじま", "出来島" to "できじま", "福" to "ふく",
        "傳法" to "でんぽう", "伝法" to "でんぽう", "巨蛋前" to "どーむまえ", "ドーム前" to "どーむまえ",
    )
}

// MARK: - Boundaries

/**
 * Two station bodies that must never be merged, and how the purchase is kept
 * from merging them.
 *
 * The purchase takes a station within 450 m of a line's first stop as that
 * stop's own unless both are declared with no name in common
 * (`RealStationIdentity`), and a station of a stop's own name within 450 m of
 * any stop (decision 400); a stop between the ends meets a station of another
 * name only by its name.
 */
internal data class KansaiWave3JRStationBoundary(
    val name: String,
    val ours: String,
    val theirs: String,
    /** `<line>|<code>` of the JR row and of the other station's row (a line on sale's by `<line>|<zhKey>` where the contract has no row). */
    val ourRow: String,
    val theirRow: String,
    /** The distance between the two stations' coordinates in the map pack or the contract; `null` where one of the two has none yet. */
    val candidateMetres: Int?,
    val safeguard: Safeguard,
) {
    sealed interface Safeguard {
        /** Whether it keeps a line's end from taking the other station, within reach, as its own. */
        val holdsAtAnEnd: Boolean

        /** Both stations are declared, under different names. */
        data class DeclaredLevels(val ours: String, val theirs: String) : Safeguard {
            override val holdsAtAnEnd: Boolean get() = true
        }

        /** One name, neither declared (decision 1380's Takarazuka). */
        data class BothUndeclared(val ours: String, val theirs: String) : Safeguard {
            override val holdsAtAnEnd: Boolean get() = false
        }

        /** Further apart than the junction reach. */
        data object BeyondReach : Safeguard {
            override val holdsAtAnEnd: Boolean get() = true
        }

        /** Different names, neither row an end of its line. */
        data object DistinctNames : Safeguard {
            override val holdsAtAnEnd: Boolean get() = false
        }
    }

    val sameName: Boolean get() = KansaiWave3JRKey.name(ours) == KansaiWave3JRKey.name(theirs)

    companion object {
        /** Kitashinchi and Osaka among Umeda's stations; Osaka is the Takarazuka Line's first stop. */
        val umeda: List<KansaiWave3JRStationBoundary> = listOf(
            KansaiWave3JRStationBoundary(
                name = "北新地≠JR大阪",
                ours = "jrwest|北新地",
                theirs = "jrwest|大阪",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "jrwest:G|JR-G47",
                candidateMetres = 437,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "jrwest:G|大阪"),
            ),
            KansaiWave3JRStationBoundary(
                name = "北新地≠阪急大阪梅田",
                ours = "jrwest|北新地",
                theirs = "hankyu|大阪梅田",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "hankyu:HKKB|HK-01K",
                candidateMetres = 783,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "hankyu:HKKB|大阪梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "北新地≠阪神大阪梅田",
                ours = "jrwest|北新地",
                theirs = "hanshin|大阪梅田",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "hanshin:HS|大阪梅田",
                candidateMetres = 344,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "hanshin:HS|大阪梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "北新地≠梅田",
                ours = "jrwest|北新地",
                theirs = "osakametro|梅田",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "osakametro:M|梅田",
                candidateMetres = 564,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "osakametro:M|梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "北新地≠東梅田",
                ours = "jrwest|北新地",
                theirs = "osakametro|東梅田",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "osakametro:T|T20",
                candidateMetres = 344,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "osakametro:T|東梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "北新地≠西梅田",
                ours = "jrwest|北新地",
                theirs = "osakametro|西梅田",
                ourRow = "jrwest:HZ|JR-H44",
                theirRow = "osakametro:Y|Y11",
                candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|北新地", theirs = "osakametro:Y|西梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "JR大阪≠阪神大阪梅田",
                ours = "jrwest|大阪",
                theirs = "hanshin|大阪梅田",
                ourRow = "jrwest:G|JR-G47",
                theirRow = "hanshin:HS|大阪梅田",
                candidateMetres = 224,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:G|大阪", theirs = "hanshin:HS|大阪梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "JR大阪≠梅田",
                ours = "jrwest|大阪",
                theirs = "osakametro|梅田",
                ourRow = "jrwest:G|JR-G47",
                theirRow = "osakametro:M|梅田",
                candidateMetres = 330,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:G|大阪", theirs = "osakametro:M|梅田"),
            ),
            KansaiWave3JRStationBoundary(
                name = "JR大阪≠阪急大阪梅田",
                ours = "jrwest|大阪",
                theirs = "hankyu|大阪梅田",
                ourRow = "jrwest:G|JR-G47",
                theirRow = "hankyu:HKKB|HK-01K",
                candidateMetres = 511,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:G|大阪", theirs = "hankyu:HKKB|大阪梅田"),
            ),
        )

        val others: List<KansaiWave3JRStationBoundary> = listOf(
            KansaiWave3JRStationBoundary(
                name = "新福島≠JR福島",
                ours = "jrwest|新福島",
                theirs = "jrwest|福島",
                ourRow = "jrwest:HZ|JR-H45",
                theirRow = "jrwest:O|福島",
                candidateMetres = 298,
                safeguard = Safeguard.DistinctNames,
            ),
            KansaiWave3JRStationBoundary(
                name = "新福島≠阪神福島",
                ours = "jrwest|新福島",
                theirs = "hanshin|福島",
                ourRow = "jrwest:HZ|JR-H45",
                theirRow = "hanshin:HS|福島",
                candidateMetres = 291,
                safeguard = Safeguard.DistinctNames,
            ),
            KansaiWave3JRStationBoundary(
                name = "海老江≠野田阪神",
                ours = "jrwest|海老江",
                theirs = "osakametro|野田阪神",
                ourRow = "jrwest:HZ|JR-H46",
                theirRow = "osakametro:S|S11",
                candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "jrwest:HZ|海老江", theirs = "osakametro:S|野田阪神"),
            ),
            KansaiWave3JRStationBoundary(
                name = "海老江≠阪神野田",
                ours = "jrwest|海老江",
                theirs = "hanshin|野田",
                ourRow = "jrwest:HZ|JR-H46",
                theirRow = "hanshin:HS|野田",
                candidateMetres = 354,
                safeguard = Safeguard.DistinctNames,
            ),
            KansaiWave3JRStationBoundary(
                name = "大阪天滿宮≠南森町",
                ours = "jrwest|大阪天滿宮",
                theirs = "osakametro|南森町",
                ourRow = "jrwest:HZ|JR-H43",
                theirRow = "osakametro:T|T21",
                candidateMetres = 293,
                safeguard = Safeguard.DistinctNames,
            ),
            KansaiWave3JRStationBoundary(
                name = "JR尼崎≠阪神尼崎",
                ours = "jrwest|尼崎",
                theirs = "hanshin|尼崎",
                ourRow = "jrwest:HZ|JR-H49",
                theirRow = "hanshin:HS|尼崎",
                candidateMetres = 2001,
                safeguard = Safeguard.BeyondReach,
            ),
            KansaiWave3JRStationBoundary(
                name = "JR塚口≠阪急塚口",
                ours = "jrwest|塚口",
                theirs = "hankyu|塚口",
                ourRow = "jrwest:G|JR-G50",
                theirRow = "hankyu:HKKB|HK-06",
                candidateMetres = 822,
                safeguard = Safeguard.BeyondReach,
            ),
            KansaiWave3JRStationBoundary(
                name = "川西池田≠川西能勢口",
                ours = "jrwest|川西池田",
                theirs = "hankyu|川西能勢口",
                ourRow = "jrwest:G|JR-G54",
                theirRow = "hankyu:HKTB|HK-50",
                candidateMetres = 417,
                safeguard = Safeguard.DistinctNames,
            ),
            KansaiWave3JRStationBoundary(
                name = "中山寺≠中山觀音",
                ours = "jrwest|中山寺",
                theirs = "hankyu|中山觀音",
                ourRow = "jrwest:G|JR-G55",
                theirRow = "hankyu:HKTB|HK-53",
                candidateMetres = 532,
                safeguard = Safeguard.BeyondReach,
            ),
            KansaiWave3JRStationBoundary(
                name = "JR寶塚≠阪急寶塚",
                ours = "jrwest|寶塚",
                theirs = "hankyu|寶塚",
                ourRow = "jrwest:G|JR-G56",
                theirRow = "hankyu:HKTB|HK-56",
                candidateMetres = 202,
                safeguard = Safeguard.BothUndeclared(ours = "jrwest:G|寶塚", theirs = "hankyu:HKTB|寶塚"),
            ),
        )

        val wave3JR: List<KansaiWave3JRStationBoundary> = umeda + others

        /** The contract's `separate` groups with a station of these lines: no two keys of a group are one station. */
        val contractSeparateGroups: List<List<String>> = listOf(
            listOf("hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"),
            listOf("hankyu|寶塚", "jrwest|寶塚"),
            listOf("hankyu|塚口", "jrwest|塚口"),
            listOf("jrwest|尼崎", "hanshin|尼崎"),
        )

        /** Groups written here, likewise (decision 1381's Nodahanshin group among them). */
        val writtenSeparateGroups: List<List<String>> = listOf(
            listOf("jrwest|新福島", "jrwest|福島", "hanshin|福島"),
            listOf("osakametro|野田阪神", "hanshin|野田", "jrwest|海老江"),
            listOf("jrwest|大阪天滿宮", "osakametro|南森町"),
            listOf("jrwest|川西池田", "hankyu|川西能勢口"),
            listOf("jrwest|中山寺", "hankyu|中山觀音"),
        )

        val separateGroups: List<List<String>> = contractSeparateGroups + writtenSeparateGroups
    }
}

// MARK: - Checker

/** What the checker finds wrong. */
internal sealed interface KansaiWave3JRWiringProblem {
    data class DuplicateCode(val reference: String) : KansaiWave3JRWiringProblem
    data class EmptyField(val reference: String) : KansaiWave3JRWiringProblem
    data class NotHiragana(val reference: String) : KansaiWave3JRWiringProblem
    data class CountMismatch(val detail: String) : KansaiWave3JRWiringProblem

    /** Two station bodies that must stay apart are one. */
    data class Merged(val first: String, val second: String) : KansaiWave3JRWiringProblem
    data class JoinBroken(val detail: String) : KansaiWave3JRWiringProblem
    data class UnjoinedRow(val reference: String) : KansaiWave3JRWiringProblem

    /** A level key names a station its line does not have. */
    data class UnknownStation(val key: String) : KansaiWave3JRWiringProblem
    data class MissingLevel(val key: String) : KansaiWave3JRWiringProblem

    /** Two tables, or a table and the game, declare one key differently. */
    data class LevelConflict(val key: String) : KansaiWave3JRWiringProblem
    data class MustStayUndeclared(val key: String) : KansaiWave3JRWiringProblem

    /** Platforms said to stand alike do not. */
    data class NotAlike(val key: String) : KansaiWave3JRWiringProblem
    data class WrongOrder(val station: String) : KansaiWave3JRWiringProblem
    data class ReadingConflict(val key: String) : KansaiWave3JRWiringProblem
    data class UnsafeBoundary(val name: String) : KansaiWave3JRWiringProblem
    data class ThroughBroken(val detail: String) : KansaiWave3JRWiringProblem
    data class SharedTrackBroken(val detail: String) : KansaiWave3JRWiringProblem
    data class PrerequisiteBroken(val line: String) : KansaiWave3JRWiringProblem

    /** The single stretch is laid double, or the double one single. */
    data class DoubleOnSingle(val detail: String) : KansaiWave3JRWiringProblem
    data class SingleOnDouble(val detail: String) : KansaiWave3JRWiringProblem
    data class NoPassingStation(val detail: String) : KansaiWave3JRWiringProblem
}

internal data class KansaiWave3JRWiringChecker(
    val lines: List<KansaiWave3JRLine> = KansaiWave3JRWiringSpec.lines,
    val joins: List<KansaiWave3JRJoin> = KansaiWave3JRJoin.wave3JR,
    val levels: Map<String, KansaiWave3JRLevel> = KansaiWave3JRTrackLevels.declared,
    val undeclared: List<String> = KansaiWave3JRTrackLevels.undeclared,
    val existingLevels: Map<String, KansaiWave3JRLevel> = KansaiWave3JRTrackLevels.existing,
    val otherWaveLevels: Map<String, KansaiWave3JRLevel> = KansaiWave3JRTrackLevels.otherWaves,
    val otherWaveUndeclared: List<String> = KansaiWave3JRTrackLevels.otherWavesUndeclared,
    val alike: List<List<String>> = KansaiWave3JRTrackLevels.alike,
    val orders: List<KansaiWave3JRLevelOrder> = KansaiWave3JRTrackLevels.orders,
    val through: List<KansaiWave3JRThroughRun> = KansaiWave3JRThroughRun.wave3JR,
    val sharedTracks: List<KansaiWave3JRSharedTrack> = KansaiWave3JRSharedTrack.wave3JR,
    val prerequisites: List<KansaiWave3JRPrerequisite> = KansaiWave3JRPrerequisite.wave3JR,
    val boundaries: List<KansaiWave3JRStationBoundary> = KansaiWave3JRStationBoundary.wave3JR,
    val separateGroups: List<List<String>> = KansaiWave3JRStationBoundary.separateGroups,
    val singleTrack: KansaiWave3JRSingleTrackContract = KansaiWave3JRSingleTrackContract.gakkentoshi,
    /** The stops of the lines on sale they meet, by line. */
    val onSaleStops: Map<String, List<String>> = emptyMap(),
    /** Readings other tables give names (decisions 1380 and 1381). */
    val otherReadings: Map<String, String> = KansaiWave3JRPronunciationOverrides.otherWavesJapanese,
) {
    private val rows: List<Pair<KansaiWave3JRLine, KansaiWave3JRStation>>
        get() = lines.flatMap { line -> line.stations.map { line to it } }

    private fun stationRow(reference: String): KansaiWave3JRStation? {
        for (line in lines) {
            line.stations.firstOrNull { line.row(it) == reference }?.let { return it }
        }
        return null
    }

    private fun level(key: String): KansaiWave3JRLevel? =
        levels[key] ?: existingLevels[key] ?: otherWaveLevels[key]

    /** Everything wrong with the tables, each problem once. */
    fun problems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        found += rowProblems()
        found += countProblems()
        found += joinProblems()
        found += levelProblems()
        found += throughProblems()
        found += sharedTrackProblems()
        found += prerequisiteProblems()
        found += boundaryProblems()
        found += separationProblems()
        found += readingProblems()
        found += singleTrackProblems()
        return found.distinct()
    }

    /** Rows: unique codes, no blank field, hiragana readings, each JR's station by its Chinese name. */
    private fun rowProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        for (line in lines) {
            val codes = mutableSetOf<String>()
            for (station in line.stations) {
                val reference = line.row(station)
                if (!codes.add(station.code)) found.add(KansaiWave3JRWiringProblem.DuplicateCode(reference))
                val fields = listOf(
                    station.code,
                    station.zhKey,
                    station.jaName,
                    station.enName,
                    station.hiraganaReading,
                    station.canonicalStationKey,
                )
                if (fields.any { it.all(Char::isWhitespace) }) found.add(KansaiWave3JRWiringProblem.EmptyField(reference))
                if (!KansaiWave3JRPronunciationOverrides.isHiragana(station.hiraganaReading)) {
                    found.add(KansaiWave3JRWiringProblem.NotHiragana(reference))
                }
                val natural = "${line.system}|${station.zhKey}"
                if (station.canonicalStationKey != natural) {
                    found.add(KansaiWave3JRWiringProblem.Merged(natural, station.canonicalStationKey))
                }
            }
        }
        return found
    }

    private fun countProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val all = rows
        if (all.size != KansaiWave3JRWiringSpec.EXPECTED_ROWS) {
            found.add(KansaiWave3JRWiringProblem.CountMismatch("rows ${all.size}"))
        }
        val newRows = all.filter { it.second.status == NEW }
        if (newRows.size != KansaiWave3JRWiringSpec.EXPECTED_NEW_STATIONS) {
            found.add(KansaiWave3JRWiringProblem.CountMismatch("new ${newRows.size}"))
        }
        if (newRows.map { it.second.canonicalStationKey }.toSet().size != newRows.size) {
            found.add(KansaiWave3JRWiringProblem.CountMismatch("new rows sharing a body"))
        }
        for (line in lines) {
            if (line.stations.count { it.status == NEW } != KansaiWave3JRWiringSpec.expectedNewByLine[line.id]) {
                found.add(KansaiWave3JRWiringProblem.CountMismatch(line.id))
            }
        }
        return found
    }

    /** Joins: every JR row a join names is that body and `existing`, the other members are lines on sale of one operator, and every row that builds nothing is in one. */
    private fun joinProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val own = lines.map { it.id }.toSet()
        val joinedRows = mutableSetOf<String>()
        for (join in joins) {
            val body = KansaiWave3JRKey.bodyOperator(join.canonicalStationKey)
            if (join.members.any { KansaiWave3JRKey.system(it) != body }) {
                found.add(KansaiWave3JRWiringProblem.JoinBroken(join.canonicalStationKey))
            }
            val ours = join.members.filter { KansaiWave3JRKey.line(it) in own }
            val theirs = join.members.filter { KansaiWave3JRKey.line(it) !in own }
            if (ours.isEmpty() || theirs.isEmpty()) {
                found.add(KansaiWave3JRWiringProblem.JoinBroken(join.canonicalStationKey))
            }
            for (member in theirs) {
                if (KansaiWave3JRKey.line(member) !in KansaiWave3JRWiringSpec.joinedLinesOnSale) {
                    found.add(KansaiWave3JRWiringProblem.JoinBroken(member))
                }
            }
            for (member in ours) {
                joinedRows.add(member)
                val station = stationRow(member)
                if (station?.canonicalStationKey != join.canonicalStationKey || station.status != EXISTING) {
                    found.add(KansaiWave3JRWiringProblem.JoinBroken(member))
                }
            }
        }
        for ((line, station) in rows) {
            if (station.status != NEW && line.row(station) !in joinedRows) {
                found.add(KansaiWave3JRWiringProblem.UnjoinedRow(line.row(station)))
            }
        }
        val byBody = mutableMapOf<String, MutableList<String>>()
        for ((line, station) in rows) {
            byBody.getOrPut(station.canonicalStationKey) { mutableListOf() }.add(line.row(station))
        }
        for ((body, members) in byBody.entries.sortedBy { it.key }) {
            if (members.size > 1) {
                val named = joins.firstOrNull { it.canonicalStationKey == body }?.members.orEmpty()
                if (!members.all { it in named }) found.add(KansaiWave3JRWiringProblem.JoinBroken(body))
            }
        }
        return found
    }

    /** Levels: these agree with the game's and with decisions 1380's and 1381's, the left-out stay out everywhere, each own key names a station of its line, alike platforms are alike and stacked ones in order. */
    private fun levelProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        for ((key, wanted) in levels.entries.sortedBy { it.key }) {
            existingLevels[key]?.let { have ->
                if (have != wanted) found.add(KansaiWave3JRWiringProblem.LevelConflict(key))
            }
            otherWaveLevels[key]?.let { other ->
                if (other != wanted) found.add(KansaiWave3JRWiringProblem.LevelConflict(key))
            }
            if (key in otherWaveUndeclared) found.add(KansaiWave3JRWiringProblem.MustStayUndeclared(key))
        }
        for (key in undeclared) {
            if (levels[key] != null || existingLevels[key] != null || otherWaveLevels[key] != null) {
                found.add(KansaiWave3JRWiringProblem.MustStayUndeclared(key))
            }
        }
        for (key in levels.keys.sorted() + undeclared) {
            val line = lines.firstOrNull { it.id == KansaiWave3JRKey.line(key) } ?: continue
            if (KansaiWave3JRKey.name(key) !in line.stops) found.add(KansaiWave3JRWiringProblem.UnknownStation(key))
        }
        for (group in alike) {
            val declared = group.mapNotNull { level(it) }
            if (declared.size != group.size) {
                for (key in group) {
                    if (level(key) == null) found.add(KansaiWave3JRWiringProblem.MissingLevel(key))
                }
            } else if (declared.toSet().size > 1) {
                found.add(KansaiWave3JRWiringProblem.NotAlike(group[0]))
            }
        }
        for (order in orders) {
            val lower = level(order.lower)
            if (lower == null) {
                found.add(KansaiWave3JRWiringProblem.MissingLevel(order.lower))
                continue
            }
            val upper = level(order.upper)
            if (upper == null) {
                found.add(KansaiWave3JRWiringProblem.MissingLevel(order.upper))
                continue
            }
            val cmp = if (lower.level.rawValue != upper.level.rawValue) {
                lower.level.rawValue.compareTo(upper.level.rawValue)
            } else {
                lower.tier.compareTo(upper.tier)
            }
            if (cmp >= 0) found.add(KansaiWave3JRWiringProblem.WrongOrder(order.station))
        }
        return found
    }

    /** Through runs: from an end of one line onto a stop of the other, joined in one body, on one level, and on to the stop next to it. */
    private fun throughProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        for (run in through) {
            val name = "${run.from}>${run.onto}@${run.at}"
            val from = lines.firstOrNull { it.id == run.from }
            val onto = lines.firstOrNull { it.id == run.onto }
            if (from == null || onto == null) {
                found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
                continue
            }
            if (from.stops.firstOrNull() != run.at && from.stops.lastOrNull() != run.at) {
                found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
            }
            val index = onto.stops.indexOf(run.at)
            if (index < 0) {
                found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
                continue
            }
            val neighbours = listOf(index - 1, index + 1).filter { it in onto.stops.indices }.map { onto.stops[it] }
            if (run.onwardTo !in neighbours) found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
            val join = joins.firstOrNull { it.canonicalStationKey == run.sharedKey }
            if (
                join == null ||
                join.members.none { KansaiWave3JRKey.line(it) == run.from } ||
                join.members.none { KansaiWave3JRKey.line(it) == run.onto }
            ) {
                found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
                continue
            }
            val a = level("${run.from}|${run.at}")
            val b = level("${run.onto}|${run.at}")
            if (a == null || a != b) found.add(KansaiWave3JRWiringProblem.ThroughBroken(name))
        }
        return found
    }

    /** Shared track: the calls are the line's first stops and the host's, one after another, each a join, on one level with the host's. */
    private fun sharedTrackProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        for (shared in sharedTracks) {
            val name = "${shared.line} on ${shared.host}"
            val line = lines.firstOrNull { it.id == shared.line }
            if (line == null || shared.calls.isEmpty()) {
                found.add(KansaiWave3JRWiringProblem.SharedTrackBroken(name))
                continue
            }
            if (line.stops.take(shared.calls.size) != shared.calls) {
                found.add(KansaiWave3JRWiringProblem.SharedTrackBroken(name))
            }
            val host = onSaleStops[shared.host]
            if (host != null) {
                val start = host.indexOf(shared.calls[0])
                if (start < 0 || host.drop(start).take(shared.calls.size) != shared.calls) {
                    found.add(KansaiWave3JRWiringProblem.SharedTrackBroken(name))
                    continue
                }
            }
            if (shared.tracks !in VALID_SHARED_TRACK_COUNTS) {
                found.add(KansaiWave3JRWiringProblem.SharedTrackBroken(name))
            }
            for (call in shared.calls) {
                val joined = joins.any { join ->
                    KansaiWave3JRKey.name(join.canonicalStationKey) == call &&
                        join.members.any { KansaiWave3JRKey.line(it) == shared.line } &&
                        join.members.any { KansaiWave3JRKey.line(it) == shared.host }
                }
                if (!joined) found.add(KansaiWave3JRWiringProblem.SharedTrackBroken("$name $call"))
                if (level("${shared.line}|$call") != level("${shared.host}|$call")) {
                    found.add(KansaiWave3JRWiringProblem.SharedTrackBroken("$name $call"))
                }
            }
        }
        return found
    }

    /** Prerequisites: the ends are the line's, and the lines on sale it needs are exactly those its joins name. */
    private fun prerequisiteProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val own = lines.map { it.id }.toSet()
        for (line in lines) {
            val need = prerequisites.firstOrNull { it.line == line.id }
            if (need == null) {
                found.add(KansaiWave3JRWiringProblem.PrerequisiteBroken(line.id))
                continue
            }
            if (need.from != line.stops.firstOrNull() || need.to != line.stops.lastOrNull()) {
                found.add(KansaiWave3JRWiringProblem.PrerequisiteBroken(line.id))
            }
            val joined = mutableListOf<String>()
            for (join in joins) {
                if (join.members.any { KansaiWave3JRKey.line(it) == line.id }) {
                    for (member in join.members) {
                        val other = KansaiWave3JRKey.line(member)
                        if (other !in own && other !in joined) joined.add(other)
                    }
                }
            }
            if (joined.toSet() != need.joinsOnSale.toSet() || joined.size != need.joinsOnSale.size) {
                found.add(KansaiWave3JRWiringProblem.PrerequisiteBroken(line.id))
            }
            val host = need.runsOn
            if (host != null && sharedTracks.none { it.line == line.id && it.host == host }) {
                found.add(KansaiWave3JRWiringProblem.PrerequisiteBroken(line.id))
            }
            val onto = through.filter { it.from == line.id }.map { it.onto }
            if (onto.toSet() != need.runsThroughOnto.toSet()) {
                found.add(KansaiWave3JRWiringProblem.PrerequisiteBroken(line.id))
            }
        }
        return found
    }

    private fun boundaryProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val reach = KansaiWave3JRWiringSpec.JUNCTION_REACH_METRES
        val ends = lines.flatMap { it.endRows }.toSet()
        for (boundary in boundaries) {
            if (boundary.ours == boundary.theirs) {
                found.add(KansaiWave3JRWiringProblem.Merged(boundary.ours, boundary.theirs))
            }
            val station = stationRow(boundary.ourRow)
            if (station != null) {
                if (station.canonicalStationKey != boundary.ours) {
                    found.add(KansaiWave3JRWiringProblem.Merged(boundary.ours, station.canonicalStationKey))
                }
            } else {
                found.add(KansaiWave3JRWiringProblem.JoinBroken(boundary.ourRow))
            }
            for (join in joins) {
                if (boundary.ourRow in join.members && boundary.theirRow in join.members) {
                    found.add(KansaiWave3JRWiringProblem.Merged(boundary.ours, boundary.theirs))
                }
            }
            val near = boundary.candidateMetres?.let { it <= reach } ?: true
            when (val safeguard = boundary.safeguard) {
                is KansaiWave3JRStationBoundary.Safeguard.DeclaredLevels -> {
                    for (key in listOf(safeguard.ours, safeguard.theirs)) {
                        if (level(key) == null) found.add(KansaiWave3JRWiringProblem.MissingLevel(key))
                    }
                    if (boundary.sameName || KansaiWave3JRKey.name(safeguard.ours) == KansaiWave3JRKey.name(safeguard.theirs)) {
                        found.add(KansaiWave3JRWiringProblem.UnsafeBoundary(boundary.name))
                    }
                }
                is KansaiWave3JRStationBoundary.Safeguard.BothUndeclared -> {
                    for (key in listOf(safeguard.ours, safeguard.theirs)) {
                        if (level(key) != null) found.add(KansaiWave3JRWiringProblem.MustStayUndeclared(key))
                    }
                    if (safeguard.ours !in undeclared && safeguard.ours !in otherWaveUndeclared) {
                        found.add(KansaiWave3JRWiringProblem.MustStayUndeclared(safeguard.ours))
                    }
                    if (safeguard.theirs !in undeclared && safeguard.theirs !in otherWaveUndeclared) {
                        found.add(KansaiWave3JRWiringProblem.MustStayUndeclared(safeguard.theirs))
                    }
                }
                KansaiWave3JRStationBoundary.Safeguard.BeyondReach -> {
                    if (near) found.add(KansaiWave3JRWiringProblem.UnsafeBoundary(boundary.name))
                }
                KansaiWave3JRStationBoundary.Safeguard.DistinctNames -> {
                    if (boundary.sameName || boundary.ourRow in ends || boundary.theirRow in ends) {
                        found.add(KansaiWave3JRWiringProblem.UnsafeBoundary(boundary.name))
                    }
                }
            }
            // A line's end takes a station within reach as its own unless both
            // are declared.
            val atEnd = boundary.ourRow in ends || boundary.theirRow in ends
            if (atEnd && near && !boundary.safeguard.holdsAtAnEnd) {
                found.add(KansaiWave3JRWiringProblem.UnsafeBoundary(boundary.name))
            }
        }
        return found
    }

    /** No join puts two keys of a separate group in one station, and no group names a station twice. */
    private fun separationProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        for (group in separateGroups) {
            if (group.toSet().size != group.size) found.add(KansaiWave3JRWiringProblem.Merged(group[0], group[0]))
        }
        for (join in joins) {
            val keys = mutableSetOf(join.canonicalStationKey)
            for (member in join.members) {
                stationRow(member)?.let { station ->
                    keys.add("${KansaiWave3JRKey.system(member)}|${station.zhKey}")
                    keys.add(station.canonicalStationKey)
                }
            }
            for (group in separateGroups) {
                val inside = group.filter { it in keys }
                if (inside.size > 1) found.add(KansaiWave3JRWiringProblem.Merged(inside[0], inside[1]))
            }
        }
        return found
    }

    /** Readings: one reading and one risk per name, here and against the other waves' tables. */
    private fun readingProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val readings = mutableMapOf<String, String>()
        val risks = mutableMapOf<String, KansaiWave3JRTTSRisk>()
        for ((_, station) in rows) {
            risks[station.zhKey]?.let { earlier ->
                if (earlier != station.ttsRisk) found.add(KansaiWave3JRWiringProblem.ReadingConflict(station.zhKey))
            }
            risks[station.zhKey] = station.ttsRisk
            for (key in listOf(station.zhKey, station.jaName)) {
                readings[key]?.let { earlier ->
                    if (earlier != station.hiraganaReading) found.add(KansaiWave3JRWiringProblem.ReadingConflict(key))
                }
                readings[key] = station.hiraganaReading
                if (station.ttsRisk != LOW) {
                    otherReadings[key]?.let { other ->
                        if (other != station.writtenTextJa) found.add(KansaiWave3JRWiringProblem.ReadingConflict(key))
                    }
                }
            }
        }
        val table = KansaiWave3JRPronunciationOverrides.table(KansaiWave3JRPronunciationOverrides.collect(lines))
        for ((name, reading) in table) {
            if (table[reading] != null) found.add(KansaiWave3JRWiringProblem.ReadingConflict(name))
        }
        return found
    }

    /** The single stretch: one track from the line's start to the cut and two beyond, as the profile lays it; every block between two places trains pass, and none of them a double leg. */
    private fun singleTrackProblems(): List<KansaiWave3JRWiringProblem> {
        val found = mutableListOf<KansaiWave3JRWiringProblem>()
        val line = lines.firstOrNull { it.id == singleTrack.line }
            ?: return listOf(KansaiWave3JRWiringProblem.NoPassingStation(singleTrack.line))
        val stops = line.stops
        val legs = singleTrack.profile.legs(stops)
        val cut = stops.indexOf(singleTrack.cut)
        if (legs == null || cut < 0) return listOf(KansaiWave3JRWiringProblem.NoPassingStation(singleTrack.line))
        for (leg in legs.indices) {
            val name = "${stops[leg]}-${stops[leg + 1]}"
            if (leg < cut && legs[leg] != 1) found.add(KansaiWave3JRWiringProblem.DoubleOnSingle(name))
            if (leg >= cut && legs[leg] != 2) found.add(KansaiWave3JRWiringProblem.SingleOnDouble(name))
        }
        val cuts = singleTrack.profile.cuts(stops)
        if (cuts.map { it.name } != listOf(singleTrack.cut)) {
            found.add(KansaiWave3JRWiringProblem.DoubleOnSingle(singleTrack.cut))
        }
        for (name in singleTrack.stationTracks.keys.sorted()) {
            val index = stops.indexOf(name)
            if (index < 0) {
                found.add(KansaiWave3JRWiringProblem.UnknownStation("${line.id}|$name"))
                continue
            }
            if (index >= cut) found.add(KansaiWave3JRWiringProblem.SingleOnDouble(name))
        }
        val passing = singleTrack.passingStations(stops).toSet()
        if (singleTrack.cut !in passing) found.add(KansaiWave3JRWiringProblem.NoPassingStation(singleTrack.cut))
        if (passing.size < 2) found.add(KansaiWave3JRWiringProblem.NoPassingStation(line.id))
        return found
    }

    companion object {
        private val VALID_SHARED_TRACK_COUNTS = setOf(2, 4)
    }
}
