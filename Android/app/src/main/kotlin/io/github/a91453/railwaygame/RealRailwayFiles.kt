package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning.Call
import io.github.a91453.railwaygame.RealLineDepotEngine.Geo
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

// Decision 2291: the iOS app's own real railway files (`RealRailways.swift`, `RealTimetables.swift`,
// `RealStationData.swift`, `RealRidership.swift`, `RealPlatformEnds.swift`), read as they are.

/** A file that is not what it should be: nothing of it is used. */
internal class RealRailwayFileException(message: String) : Exception(message)

/**
 * Reads a JSON file front to back without keeping it as a tree: a map's timetables are 4 MB, and as
 * a tree of values they would take many times that on a phone.
 */
internal class RealRailwayJson(private val bytes: ByteArray) {
    private var at = 0
    private val names = HashMap<String, String>()

    private fun fail(why: String): Nothing = throw RealRailwayFileException("$why at byte $at")

    private fun peek(): Int {
        while (at < bytes.size && bytes[at].toInt().let { it == 32 || it in 9..10 || it == 13 }) at++
        return if (at < bytes.size) bytes[at].toInt() else fail("The file ends")
    }

    private fun take(character: Char): Boolean = (peek() == character.code).also { if (it) at++ }
    private fun need(character: Char) {
        if (!take(character)) fail("Expected $character")
    }

    /** Each member of the object here; [body] reads or skips its value. */
    fun members(body: (String) -> Unit) {
        need('{')
        if (take('}')) return
        do {
            val name = text()
            need(':')
            body(name)
        } while (take(','))
        need('}')
    }

    /** Each value of the list here; [body] reads or skips it. */
    fun each(body: () -> Unit) {
        need('[')
        if (take(']')) return
        do body() while (take(','))
        need(']')
    }

    fun <T> list(read: () -> T): List<T> = ArrayList<T>().also { list -> each { list += read() } }
    fun <T> map(read: () -> T): Map<String, T> = LinkedHashMap<String, T>().also { map -> members { map[it] = read() } }

    fun isText() = peek() == '"'.code
    fun isNull() = peek() == 'n'.code

    /** The text here; the same text is the same object each time, as a station's name is written thousands of times. */
    fun text(): String {
        need('"')
        val start = at
        while (at < bytes.size && bytes[at] != '"'.code.toByte() && bytes[at] != '\\'.code.toByte()) at++
        if (at >= bytes.size) fail("A text does not end")
        val plain = String(bytes, start, at - start, Charsets.UTF_8)
        if (bytes[at] == '"'.code.toByte()) {
            at++
            return names.getOrPut(plain) { plain }
        }
        val text = StringBuilder(plain)
        while (true) {
            if (at >= bytes.size) fail("A text does not end")
            when (bytes[at].toInt()) {
                '"'.code -> {
                    at++
                    return text.toString()
                }
                '\\'.code -> {
                    val escape = bytes.getOrNull(at + 1)?.toInt()?.toChar() ?: fail("A text does not end")
                    at += 2
                    when (escape) {
                        '"', '\\', '/' -> text.append(escape)
                        'b' -> text.append('\b')
                        'f' -> text.append('\u000C')
                        'n' -> text.append('\n')
                        'r' -> text.append('\r')
                        't' -> text.append('\t')
                        'u' -> {
                            if (at + 4 > bytes.size) fail("A text does not end")
                            text.append((String(bytes, at, 4, Charsets.US_ASCII).toIntOrNull(16) ?: fail("Not a character")).toChar())
                            at += 4
                        }
                        else -> fail("Not an escape")
                    }
                }
                else -> {
                    val from = at
                    while (at < bytes.size && bytes[at] != '"'.code.toByte() && bytes[at] != '\\'.code.toByte()) at++
                    text.append(String(bytes, from, at - from, Charsets.UTF_8))
                }
            }
        }
    }

    fun textOrNull(): String? = if (isText()) text() else null.also { skip() }

    private fun number(): String {
        peek()
        val start = at
        while (at < bytes.size && bytes[at].toInt().toChar().let { it in '0'..'9' || it == '-' || it == '+' || it == '.' || it == 'e' || it == 'E' }) at++
        if (at == start) fail("Expected a number")
        return String(bytes, start, at - start, Charsets.US_ASCII)
    }

    fun double(): Double = number().toDoubleOrNull()?.takeIf { it.isFinite() } ?: fail("Not a number")

    fun long(): Long = number().toLongOrNull() ?: fail("Not a whole number")

    fun int(): Int = long().let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) it.toInt() else fail("A number out of range") }

    private fun word(word: String): Boolean {
        peek()
        if (at + word.length > bytes.size || word.indices.any { bytes[at + it] != word[it].code.toByte() }) return false
        at += word.length
        return true
    }

    fun boolean(): Boolean = if (word("true")) true else if (word("false")) false else fail("Expected true or false")

    fun skip() {
        when (peek().toChar()) {
            '{' -> members { skip() }
            '[' -> each { skip() }
            '"' -> text()
            't', 'f' -> boolean()
            'n' -> if (!word("null")) fail("Not a value")
            else -> double()
        }
    }

    /** Nothing may follow the file's one value. */
    fun end() {
        while (at < bytes.size) if (bytes[at].toInt().let { it != 32 && it !in 9..10 && it != 13 }) fail("Something follows the file") else at++
    }

    /** GeoJSON's `[longitude, latitude]`, or `[latitude, longitude]` where [latitudeFirst]. */
    fun geo(latitudeFirst: Boolean = false): Geo {
        val pair = list(::double)
        if (pair.size != 2) fail("Not a place")
        val place = if (latitudeFirst) Geo(pair[0], pair[1]) else Geo(pair[1], pair[0])
        if (place.latitude !in -90.0..90.0 || place.longitude !in -180.0..180.0) fail("Not a place on the Earth")
        return place
    }

    companion object {
        fun <T> read(bytes: ByteArray, body: RealRailwayJson.() -> T): T = RealRailwayJson(bytes).run { body().also { end() } }
    }
}

/** A line's real trains (`RealLineRuns`): its stations, each day's runs and where the trains stand at midnight. */
internal class RealLineRuns(
    val stops: List<String>, val overnight: Map<String, Int>, val tracks: Map<String, Int>, val ring: Boolean, val runs: List<Run>,
    /** Decision 2549: the trains of the fast lane that stand for the night on its own tracks, by the station: how many there face the line's last stop, and how many its first. */
    val expressOvernight: Map<String, List<Int>> = emptyMap(),
) {
    /** A train's calls: at the station `stops[at[i]]` from `times[2 * i]` to `times[2 * i + 1]`, seconds past midnight. */
    class Run(
        val train: String, val at: IntArray, val times: LongArray, val days: Int, val positioning: Boolean,
        val way: EmptyRunPlatRingDirection?, val passes: IntArray, val kind: String?, val lane: LineRunsEngine.RunLane?,
    ) {
        /** `RealLineRuns.Run.lineRun(stops:)`, with the rule of `stoppingPasses(stops:)`. */
        fun call(lastStop: Int): Call {
            val from = at.first()
            val passing = if (lane == null && at.size > 1 && from != 0 && from != lastStop) passes.filter { it != at[1] } else passes.toList()
            val stopping = if (passing.isEmpty()) at.indices.toList() else at.indices.filter { at[it] !in passing }
            return Call(
                LineRunsEngine.LineRun(
                    from, at.last(), stopping.map { LineRunsEngine.LineRunTime(times[2 * it], times[2 * it + 1]) }, days, way, passing, lane,
                ),
                positioning, train, kind.orEmpty(),
            )
        }
    }

    /** Every run as the game runs it on the line. */
    fun calls(): List<Call> = runs.map { it.call(stops.lastIndex) }

    fun with(tracks: Map<String, Int>) = RealLineRuns(stops, overnight, tracks, ring, runs, expressOvernight)

    companion object {
        /** `RealLineRuns.branchLines(data:)`: the lines of `tra_branch_runs.json` by their network. */
        fun branchLines(bytes: ByteArray): Map<String, RealLineRuns> = read(bytes) { names -> names["network"] }

        /** `RealLineRuns.metroLines(data:)`: the lines of `metro_runs.json` by their purchase, `id after host`, `id through host` or `id to station`. */
        fun metroLines(bytes: ByteArray): Map<String, RealLineRuns> = read(bytes) { names ->
            val id = names["id"]
            listOf("after", "through", "to").firstNotNullOfOrNull { word -> names[word]?.let { "$id $word $it" } } ?: id
        }.mapValues { (name, runs) -> runs.with(runs.tracks + Engine.realTracks(name).filterKeys { it in runs.stops }) }

        private fun read(bytes: ByteArray, name: (Map<String, String>) -> String?): Map<String, RealLineRuns> {
            val lines = LinkedHashMap<String, RealLineRuns>()
            RealRailwayJson.read(bytes) {
                members { member ->
                    if (member != "lines") skip() else each {
                        val (names, runs) = line()
                        lines[name(names) ?: throw RealRailwayFileException("A line has no name")] = runs
                    }
                }
            }
            if (lines.isEmpty()) throw RealRailwayFileException("The file has no lines")
            return lines
        }

        private class RawRun(
            val train: String, val stations: List<String>, val times: LongArray, val days: Int, val positioning: Boolean,
            val way: String?, val passes: List<String>, val kind: String?, val lane: String?,
        )

        private fun RealRailwayJson.line(): Pair<Map<String, String>, RealLineRuns> {
            val names = HashMap<String, String>()
            var stops = emptyList<String>()
            var overnight = emptyMap<String, Int>()
            var expressOvernight = emptyMap<String, List<Int>>()
            var tracks = emptyMap<String, Int>()
            var ring = false
            var runs = emptyList<RawRun>()
            members { member ->
                when (member) {
                    "id", "network", "after", "through", "to" -> textOrNull()?.let { names[member] = it }
                    "stops" -> stops = list(::text)
                    "overnight" -> overnight = map(::int)
                    "expressOvernight" -> expressOvernight = map { list(::int) }
                    "tracks" -> tracks = map(::int)
                    "loop" -> ring = boolean()
                    "runs" -> runs = list { run() }
                    else -> skip()
                }
            }
            val index = stops.withIndex().associate { it.value to it.index }
            fun stop(name: String) = index[name] ?: throw RealRailwayFileException("$name is not one of the line's stations")
            if (stops.size < 2 || index.size != stops.size || runs.isEmpty()) throw RealRailwayFileException("A line has no stations or no runs")
            return names to RealLineRuns(stops, overnight, tracks, ring, runs.map { run ->
                val at = IntArray(run.stations.size) { stop(run.stations[it]) }
                val passes = IntArray(run.passes.size) { stop(run.passes[it]) }
                val way = when (run.way) {
                    "inner" -> EmptyRunPlatRingDirection.INNER
                    "outer" -> EmptyRunPlatRingDirection.OUTER
                    null -> null
                    else -> throw RealRailwayFileException("Train ${run.train} goes neither way round")
                }
                val lane = run.lane?.let { name ->
                    LineRunsEngine.RunLane.entries.firstOrNull { it.rawValue == name } ?: throw RealRailwayFileException("Train ${run.train}'s lane is unknown")
                }
                if ((way != null) != ring || (lane != null && ring) || at.size < 2 || passes.any { it !in at.drop(1).dropLast(1) }) {
                    throw RealRailwayFileException("Train ${run.train}'s way, lane or passes do not fit the line")
                }
                Run(run.train, at, run.times, run.days, run.positioning, way, passes, run.kind, lane)
            }, expressOvernight)
        }

        private fun RealRailwayJson.run(): RawRun {
            var train = ""
            val stations = ArrayList<String>()
            val times = ArrayList<Long>()
            var days = 0
            var positioning = false
            var way: String? = null
            var passes = emptyList<String>()
            var kind: String? = null
            var lane: String? = null
            members { member ->
                when (member) {
                    "train" -> train = text()
                    "calls" -> each {
                        var part = 0
                        each { if (part++ == 0) stations += text() else times += long() }
                        if (part != 3) throw RealRailwayFileException("Train $train's call is not a station, an arrival and a departure")
                    }
                    "days" -> days = list(::int).fold(0) { all, day ->
                        if (day !in 0..6) throw RealRailwayFileException("Train $train runs on no day of the week")
                        all or (1 shl day)
                    }
                    "positioning" -> positioning = boolean()
                    "way" -> way = textOrNull()
                    "passes" -> passes = list(::text)
                    "type" -> kind = textOrNull()
                    "lane" -> lane = textOrNull()
                    else -> skip()
                }
            }
            return RawRun(train, stations, times.toLongArray(), days, positioning, way, passes, kind, lane)
        }
    }
}

/** One map's real railways: what a purchase reads of `RealRailways`. */
internal class RealRailwayData(
    /** Every piece of line drawn, in the files' order. */
    val lines: List<Line>,
    /** By system and Chinese name, `mrt|淡水`. */
    val stations: Map<String, Station>,
    /** Each line's own stops, by its key (`mrt|R`) and Chinese name. */
    val stops: Map<String, Map<String, Geo>>,
    val branchRuns: Map<String, RealLineRuns>, val metroRuns: Map<String, RealLineRuns>, val structures: List<Structure>,
    /** The real platforms from end to end, by line and station, `hankyu:HK|大阪梅田`. */
    val platformEnds: Map<String, Pair<Geo, Geo>>,
    val traStations: TraStations? = null, private val riders: Map<String, Map<String, Long>> = emptyMap(),
) {
    class Line(val system: String, val key: String, val name: String, val points: List<Geo>)
    class Station(val system: String, val chinese: String, val english: String?, val japanese: String?, val point: Geo) {
        /** `RealRailways.Station.name(in:)`. */
        fun name(language: AdvisorLanguage): String = when {
            language == AdvisorLanguage.JAPANESE && japanese != null -> japanese
            language == AdvisorLanguage.TRADITIONAL_CHINESE || english == null -> chinese
            '_' !in english -> english
            else -> "${english.substringBefore('_')} (${english.substringAfter('_').replace('_', ' ')})"
        }
    }

    class Structure(val system: String, val tunnel: Boolean, val points: List<Geo>)

    /** Taiwan Railway's station classes and measured platforms (`RealStationData`). */
    class TraStations(
        private val tiers: Map<String, Int>, private val codes: Map<String, String>, private val lengths: Map<String, Double>,
        private val byTier: List<Double>,
    ) {
        private fun <V> lookup(name: String, values: Map<String, V>): V? {
            values[name]?.let { return it }
            values[name.replace('台', '臺')]?.let { return it }
            val key = key(name)
            return values.keys.filter { key(it) == key }.minOrNull()?.let(values::get)
        }

        private fun key(name: String) = when (val key = SeasonalTourismStationKey.normalized(name).replace('（', '(').replace('）', ')')) {
            "新城(太魯閣)" -> "新城"
            "左營(舊城)" -> "左營"
            else -> key
        }

        fun code(station: String) = lookup(station, codes)
        fun tier(station: String) = lookup(station, tiers)

        /** The measured platforms' length in metres, or the usual one of a station of its class. */
        fun platformMetres(station: String) = lookup(station, lengths) ?: tier(station)?.let(byTier::getOrNull)?.takeIf { it > 0 && it <= LONGEST }
    }

    /** `RealRidership.riders(of:data:)`: people a day at [station] of [system]; `null` where nobody counted. */
    fun riders(system: String, station: String): Long? {
        val key = if (system == "tra_sched") traStations?.code(station) ?: return null else SeasonalTourismStationKey.stationKey(station)
        return RIDERS[system].orEmpty().mapNotNull { riders[it]?.get(key) }.maxOrNull()
    }

    /** `RealBranchLine.metroRuns(of:after:in:)`. */
    fun metroRuns(id: String, after: String?) = after?.let { metroRuns["$id after $it"] } ?: metroRuns[id]

    companion object {
        /** The longest platform believed (`RealStationData.maximumValidPlatformLengthMetres`). */
        const val LONGEST = 2_000.0
        const val LINES = "track_lines.geojson"
        const val STATIONS = "track_stations.geojson"
        const val NAMES = "station_names.json"
        const val METRO_RUNS = "metro_runs.json"
        const val STRUCTURES = "rail_structures.json"
        const val PLATFORM_ENDS = "real_platforms.json"
        const val BRANCH_RUNS = "tra_branch_runs.json"
        const val CLASSES = "tra_station_class.json"
        const val PLATFORMS = "tra_platforms.json"
        const val CODES = "tra_station_info.json"

        /** What each map's own folder has, Taiwan's and every other. */
        val MAP_FILES = listOf(LINES, STATIONS, NAMES, METRO_RUNS, STRUCTURES)

        /** The files counting riders, by system. */
        val RIDERS = mapOf(
            "tra_sched" to listOf("tra_ridership.json"), "thsr_sched" to listOf("thsr_ridership.json"),
            "mrt" to listOf("trtc_ridership.json", "ntmc_circular_ridership.json"), "krtc" to listOf("krtc_ridership.json"),
            "tmrt" to listOf("tmrt_ridership.json"), "tymc" to listOf("tymc_ridership.json"), "ntdlrt" to listOf("ntdlrt_ridership.json"),
            "ntalrt" to listOf("ntalrt_ridership.json"), "sanying" to listOf("sanying_ridership.json"),
        )

        /** Taiwan's folder in full: what the game installs. */
        val TAIWAN_FILES = MAP_FILES + listOf(PLATFORM_ENDS, BRANCH_RUNS, CLASSES, PLATFORMS, CODES) + RIDERS.values.flatten()

        /**
         * One map's railways out of its own files, [own], and those the game installs, [installed]
         * (the measured platforms are one file for every map). Throws where a file is missing or wrong.
         */
        fun read(taiwan: Boolean, own: (String) -> ByteArray?, installed: (String) -> ByteArray?): RealRailwayData {
            fun file(name: String, from: (String) -> ByteArray?) = from(name) ?: throw RealRailwayFileException("$name is missing")
            fun <T> json(name: String, from: (String) -> ByteArray?, body: RealRailwayJson.() -> T): T = try {
                RealRailwayJson.read(file(name, from), body)
            } catch (wrong: RealRailwayFileException) {
                throw RealRailwayFileException("$name: ${wrong.message}")
            }

            val lines = ArrayList<Line>()
            json(LINES, own) {
                features { sys, name, key, points -> lines += Line(sys, key, name, points) }
            }
            val names = names(file(NAMES, own))
            val stations = LinkedHashMap<String, Station>()
            val stops = HashMap<String, MutableMap<String, Geo>>()
            json(STATIONS, own) {
                features { sys, name, key, points ->
                    val (english, japanese) = names[sys]?.get(name) ?: (null to null)
                    val stationKey = "$sys|$name"
                    if (stationKey !in stations) stations[stationKey] = Station(sys, name, english, japanese, points.first())
                    val lineStops = stops.getOrPut(key) { LinkedHashMap() }
                    if (name !in lineStops) lineStops[name] = points.first()
                }
            }
            if (lines.isEmpty() || stations.isEmpty() || lines.any { it.points.size < 2 }) throw RealRailwayFileException("The map has no lines or no stations")
            val structures = json(STRUCTURES, own) {
                var found = emptyList<Structure>()
                members { member ->
                    if (member != "structures") skip() else found = list {
                        var system = ""
                        var kind = ""
                        var points = emptyList<Geo>()
                        members {
                            when (it) {
                                "system" -> system = text()
                                "kind" -> kind = text()
                                "points" -> points = list { geo() }
                                else -> skip()
                            }
                        }
                        if (kind != "bridge" && kind != "tunnel" || points.size < 2) throw RealRailwayFileException("A structure is neither a bridge nor a tunnel")
                        Structure(system, kind == "tunnel", points)
                    }
                }
                found
            }
            val ends = json(PLATFORM_ENDS, installed) {
                var ends = emptyMap<String, List<Double>>()
                members { if (it == "platforms") ends = map { list(::double) } else skip() }
                ends.filterValues { it.size == 4 }.mapValues { (_, at) -> Geo(at[0], at[1]) to Geo(at[2], at[3]) }
            }
            fun <T> runs(name: String, from: (String) -> ByteArray?, body: (ByteArray) -> T): T = try {
                body(file(name, from))
            } catch (wrong: RealRailwayFileException) {
                throw RealRailwayFileException("$name: ${wrong.message}")
            }
            val metro = runs(METRO_RUNS, own, RealLineRuns::metroLines)
            if (!taiwan) return RealRailwayData(lines, stations, stops, emptyMap(), metro, structures, ends)

            val tiers = json(CLASSES, own) { map(::text) }.mapNotNull { (name, grade) -> TIERS[grade]?.let { name to it } }.toMap()
            val codes = json(CODES, own) {
                map {
                    var id = ""
                    members { if (it == "id") id = text() else skip() }
                    id
                }
            }
            var byTier = emptyList<Double>()
            val lengths = HashMap<String, Double>()
            json(PLATFORMS, own) {
                members { member ->
                    when (member) {
                        "estLenByTier" -> byTier = list(::double)
                        // The measured first; a station only estimated takes the estimate, as Swift reads them.
                        "stations", "derived" -> for ((name, at) in map { list { geo(latitudeFirst = true) } }) {
                            if (at.size != 2) continue
                            val metres = metres(at[0], at[1])
                            if (metres > 0 && metres <= LONGEST) lengths[name] = metres
                        }
                        else -> skip()
                    }
                }
            }
            val riders = RIDERS.values.flatten().associateWith { name ->
                val byName = name != "tra_ridership.json"
                json(name, own) {
                    val counts = HashMap<String, Long>()
                    members { member ->
                        if (member != "riders") skip() else for ((station, count) in map(::long)) {
                            val key = if (byName) SeasonalTourismStationKey.stationKey(station) else station
                            counts[key] = max(counts[key] ?: 0L, count)
                        }
                    }
                    counts
                }
            }
            return RealRailwayData(
                lines, stations, stops, runs(BRANCH_RUNS, own, RealLineRuns::branchLines), metro, structures, ends,
                TraStations(tiers, codes, lengths, byTier), riders,
            )
        }

        /** Every station's English and Japanese names, by system and Chinese name. */
        private fun names(file: ByteArray): Map<String, Map<String, Pair<String?, String?>>> = try {
            RealRailwayJson.read(file) {
                var systems = emptyMap<String, Map<String, Pair<String?, String?>>>()
                members { member ->
                    if (member != "systems") skip() else systems = map {
                        map {
                            var en: String? = null
                            var ja: String? = null
                            members {
                                when (it) {
                                    "en" -> en = textOrNull()
                                    "ja" -> ja = textOrNull()
                                    else -> skip()
                                }
                            }
                            en to ja
                        }
                    }
                }
                systems
            }
        } catch (wrong: RealRailwayFileException) {
            throw RealRailwayFileException("$NAMES: ${wrong.message}")
        }

        /**
         * One map's real stations alone, in the files' order, without the lines and timetables a
         * purchase reads (decision 2323). Throws where a file is missing or wrong.
         */
        fun stations(own: (String) -> ByteArray?): List<Station> {
            fun file(name: String) = own(name) ?: throw RealRailwayFileException("$name is missing")
            val names = names(file(NAMES))
            val stations = LinkedHashMap<String, Station>()
            RealRailwayJson.read(file(STATIONS)) {
                features { sys, name, _, points ->
                    val (english, japanese) = names[sys]?.get(name) ?: (null to null)
                    val stationKey = "$sys|$name"
                    if (stationKey !in stations) stations[stationKey] = Station(sys, name, english, japanese, points.first())
                }
            }
            return stations.values.toList()
        }

        private val TIERS = mapOf("特等" to 0, "一等" to 1, "二等" to 2, "三等" to 3, "簡易" to 4, "甲簡" to 4, "乙簡" to 4, "招呼" to 4)

        /** `RealRailways.Coordinate.distance(to:)`. */
        fun metres(a: Geo, b: Geo): Double {
            val turn = PI / 180
            val north = sin((b.latitude - a.latitude) * turn / 2)
            val east = sin((b.longitude - a.longitude) * turn / 2)
            val x = north * north + cos(a.latitude * turn) * cos(b.latitude * turn) * east * east
            return 6_378_137.0 * 2 * atan2(sqrt(x), sqrt(max(0.0, 1 - x)))
        }

        /** Each GeoJSON feature's system, name, line key and points (one for a station). */
        private fun RealRailwayJson.features(body: (String, String, String, List<Geo>) -> Unit) = members { member ->
            if (member != "features") skip() else each {
                var system = ""
                var name = ""
                var key = ""
                var points = emptyList<Geo>()
                members { part ->
                    when (part) {
                        "properties" -> members {
                            when (it) {
                                "sys" -> system = text()
                                "name" -> name = text()
                                "lineKey" -> key = text()
                                else -> skip()
                            }
                        }
                        "geometry" -> {
                            var type = ""
                            members {
                                when (it) {
                                    "type" -> type = text()
                                    "coordinates" -> points = if (type == "Point") listOf(geo()) else list { geo() }
                                    else -> skip()
                                }
                            }
                        }
                        else -> skip()
                    }
                }
                if (system.isEmpty() || key.isEmpty() || points.isEmpty()) throw RealRailwayFileException("A feature has no system, line or place")
                body(system, name, key, points)
            }
        }
    }
}

/** The real lines and trains the 2D and 3D maps run (`RealRailwayOperations.system(_:from:)`, `RealDailySchedule(data:)`). */
internal object RealOperationFiles {
    /** A system's lines, as `<key>.json` has them; a shape with a point that is no place drops the shape, not the line. */
    fun system(key: String, bytes: ByteArray): RealTrainMotionEngine.OperationSystem = RealRailwayJson.read(bytes) {
        var name: String? = null
        var lines: List<RealTrainMotionEngine.OperationLine>? = null
        members {
            when (it) {
                "system" -> name = textOrNull()
                "lines" -> lines = list { line() }
                else -> skip()
            }
        }
        RealTrainMotionEngine.OperationSystem(key, name ?: key.uppercase(), lines ?: throw RealRailwayFileException("$key.json has no lines"))
    }

    /** A scheduled system's day of trains (`afr-schedule.json`, decision 2463; `thsr-schedule.json`). */
    fun schedule(bytes: ByteArray): RealTrainMotionEngine.DailySchedule = RealRailwayJson.read(bytes) {
        var system: String? = null
        var trains: List<RealTrainMotionEngine.DailySchedule.Train>? = null
        members {
            when (it) {
                "system" -> system = text()
                "trains" -> trains = list { train() }
                else -> skip()
            }
        }
        RealTrainMotionEngine.DailySchedule(
            system ?: throw RealRailwayFileException("The schedule names no system"),
            trains ?: throw RealRailwayFileException("The schedule has no trains"),
        )
    }

    private fun <T> RealRailwayJson.orNull(read: () -> T): T? = if (isNull()) null.also { skip() } else read()

    private fun RealRailwayJson.line(): RealTrainMotionEngine.OperationLine {
        var id: String? = null
        var name: String? = null
        var color: String? = null
        var peak: Int? = null
        var offPeak: Int? = null
        var estimated = false
        var stations: List<RealTrainMotionEngine.OperationStation>? = null
        var dwell: List<Int>? = null
        var runs: List<Int?>? = null
        var loop = false
        var shape: List<List<Double>> = emptyList()
        members { member ->
            when (member) {
                "id" -> id = text()
                "name" -> name = text()
                "color" -> color = textOrNull()
                "peakHeadwaySec" -> peak = orNull(::int)
                "offpeakHeadwaySec" -> offPeak = orNull(::int)
                "headway_estimated" -> estimated = orNull(::boolean) ?: false
                "stations" -> stations = list { station() }
                "dwellSec" -> dwell = orNull { list(::int) }
                "segs" -> runs = orNull {
                    list {
                        var run: Int? = null
                        members { if (it == "run") run = orNull(::int) else skip() }
                        run
                    }
                }
                "loop" -> loop = orNull(::boolean) ?: false
                "shape" -> shape = orNull { list { list(::double) } }.orEmpty()
                else -> skip()
            }
        }
        return RealTrainMotionEngine.OperationLine(
            id = id ?: throw RealRailwayFileException("A line has no id"),
            name = name ?: throw RealRailwayFileException("A line has no name"),
            color = color,
            peakHeadwaySec = peak,
            offpeakHeadwaySec = offPeak,
            isHeadwayEstimated = estimated,
            stations = stations ?: throw RealRailwayFileException("A line has no stations"),
            dwellSec = dwell,
            segmentRunSec = runs,
            isLoop = loop,
            shape = if (shape.all { it.size >= 2 }) shape.map { RealTrainMotionEngine.Coordinate(it[0], it[1]) } else emptyList(),
        )
    }

    private fun RealRailwayJson.station(): RealTrainMotionEngine.OperationStation {
        var name: String? = null
        var latitude: Double? = null
        var longitude: Double? = null
        var km: Double? = null
        var dwell: Int? = null
        members {
            when (it) {
                "name" -> name = text()
                "lat" -> latitude = double()
                "lon" -> longitude = double()
                "d" -> km = orNull(::double)
                "dwell" -> dwell = orNull(::int)
                else -> skip()
            }
        }
        return RealTrainMotionEngine.OperationStation(
            name ?: throw RealRailwayFileException("A station has no name"),
            latitude ?: throw RealRailwayFileException("A station has no place"),
            longitude ?: throw RealRailwayFileException("A station has no place"), km, dwell,
        )
    }

    private fun RealRailwayJson.train(): RealTrainMotionEngine.DailySchedule.Train {
        var number: String? = null
        var model: String? = null
        var stops: List<RealTrainMotionEngine.DailySchedule.Stop>? = null
        members {
            when (it) {
                "train" -> number = text()
                "carName" -> model = textOrNull()
                "stops" -> stops = list { stop() }
                else -> skip()
            }
        }
        return RealTrainMotionEngine.DailySchedule.Train(
            number ?: throw RealRailwayFileException("A train has no number"),
            stops ?: throw RealRailwayFileException("A train has no stops"), model,
        )
    }

    private fun RealRailwayJson.stop(): RealTrainMotionEngine.DailySchedule.Stop {
        var name: String? = null
        var latitude: Double? = null
        var longitude: Double? = null
        var arrival: Int? = null
        var departure: Int? = null
        var stops = true
        members {
            when (it) {
                "name" -> name = text()
                "lat" -> latitude = double()
                "lon" -> longitude = double()
                "arrSec" -> arrival = int()
                "depSec" -> departure = int()
                "stop" -> stops = orNull(::boolean) ?: true
                else -> skip()
            }
        }
        return RealTrainMotionEngine.DailySchedule.Stop(
            name ?: throw RealRailwayFileException("A stop has no name"),
            RealTrainMotionEngine.Coordinate(
                latitude ?: throw RealRailwayFileException("A stop has no place"), longitude ?: throw RealRailwayFileException("A stop has no place"),
            ),
            arrival ?: throw RealRailwayFileException("A stop has no time"), departure ?: throw RealRailwayFileException("A stop has no time"), stops,
        )
    }
}

/** The operators' own colours (`RealRailways.System.all`, `everyOverseas`); none is made up. */
internal object RealRailwayColours {
    val systems = mapOf("tra_sched" to 0x005792, "thsr_sched" to 0xDB5009, "afr_sched" to 0xC41229)
    val lines = mapOf(
        "mrt|BR" to 0xC48C31, "mrt|R" to 0xE3002C, "mrt|R_XBT" to 0xF3A5A8,
        "mrt|G" to 0x008659, "mrt|G_XBT" to 0xDAE11B, "mrt|O_XINZHUANG" to 0xF8B61C,
        "mrt|O_LUZHOU" to 0xF8B61C, "mrt|BL" to 0x0070BD, "mrt|Y" to 0xFFDB00,
        "tymc|A" to 0x8246AF, "ntdlrt|V" to 0xFF2A00, "ntdlrt|VB" to 0xFF2A00,
        "ntalrt|K" to 0x9E925E, "sanying|LB" to 0x47C1E1, "krtc|KR" to 0xE30964,
        "krtc|KO" to 0xFF9500, "krtc|C" to 0x8FC31F, "tmrt|TG" to 0x84BD00,
        "hkmtr|AEL" to 0x00888A, "hkmtr|TCL" to 0xF7943E, "hkmtr|TML" to 0x923011,
        "hkmtr|EAL" to 0x53B7E8, "hkmtr|EAL_LMC" to 0x53B7E8, "hkmtr|TWL" to 0xED1D24,
        "hkmtr|ISL" to 0x007DC5, "hkmtr|KTL" to 0x00AB4E, "hkmtr|TKL" to 0x7D499D,
        "hkmtr|TKL_LHP" to 0x7D499D, "hkmtr|SIL" to 0xB6BD00, "hkmtr|DRL" to 0xF173AC,
        "vr|KJA" to 0x3FA535, "vr|MUL" to 0x1E6B3A, "fksubway|K" to 0xFF4500,
        "fksubway|H" to 0x0077CC, "fksubway|N" to 0x008000, "osakametro|M" to 0xE5171F,
        "kyushushinkansen|KS" to 0xC8102E, "kyushushinkansen|NK" to 0xA6192E, "jrkyushu|RK" to 0xFAAF18,
        "jrkyushu|HH" to 0x9C5B34, "jrkyushu|NP" to 0x2E6DB4, "jrkyushu|NS" to 0xD9381E,
        "sanyoshinkansen|SY" to 0x0072BC, "sanyoshinkansen|SYK" to 0x0072BC, "kumamotocity|A" to 0xE50014,
        "kumamotocity|B" to 0x005BAC, "nagasakitram|1" to 0x0079C3, "nagasakitram|3" to 0xE60012,
        "nagasakitram|5" to 0x6FBA2C, "kagoshimatram|1" to 0x0888C4, "kagoshimatram|2" to 0xE04C2A,
        "kitakyushumonorail|KM" to 0x3333FF, "tokaidoshinkansen|TK" to 0x0F4C9C, "jrwest|A" to 0x2D9CDB,
        "jrwest|O" to 0xEB6100, "jrwest|R" to 0xF39800, "jrwest|S" to 0x00A0E9,
        "jrwest|HRK" to 0x1D4E89, "hankyu|HK" to 0x21AB36, "hanshin|HS" to 0x0073BC,
        "hanshin|HSN" to 0x00A7A0, "kintetsu|A" to 0xD71920, "keihan|KH" to 0x008C60,
        "keihan|KHN" to 0x49AB89, "nankai|NK" to 0x0065AF, "nankai|NKA" to 0x8549A3,
    )

    fun of(system: String, key: String): GameWorldEngine.LineColor? = (systems[system] ?: lines[key])?.let(GameWorldEngine.LineColor::of)
}

/** Taiwan Railway's stations on one island between their two tracks (`RealStationPlatformTypes.island`, decision 760). */
internal object RealStationPlatformTypes {
    val island: Set<String> = listOf(
        "七堵", "三坑", "三義", "中壢", "中洲", "中里", "九曲堂", "九讚頭", "二水", "二結", "五堵", "佳冬", "保安", "光復", "內壢", "八堵", "六家",
        "加祿", "北埔", "北新竹", "北湖", "十分", "南州", "南平", "南樹林", "南港", "南靖", "吉安", "后里", "員林", "善化", "嘉義", "四腳亭", "埔心",
        "基隆", "壽豐", "外澳", "大林", "大湖", "大里", "太原", "太麻里", "宜蘭", "富岡", "富源", "屏東", "山佳", "山里", "岡山", "康樂", "彰化", "後壁",
        "後庄", "志學", "成功", "斗六", "斗南", "新埔", "新左營", "新市", "新烏日", "新營", "新竹", "新豐", "景美", "東竹", "松山", "板橋", "枋寮",
        "林內", "林邊", "林鳳營", "楊梅", "楠梓", "樹林", "橋頭", "民雄", "水里", "汐止", "沙崙", "沙鹿", "泰安", "浮洲", "湖口", "漢本", "潭子", "潮州",
        "濁水", "烏日", "牡丹", "猴硐", "瑞源", "瑞芳", "田中", "百福", "知本", "石城", "礁溪", "社頭", "福隆", "竹北", "竹南", "竹東", "美術館", "臺中",
        "臺中港", "臺北", "臺南", "臺東", "花壇", "花蓮", "苑裡", "苗栗", "萬榮", "萬華", "蘇澳", "蘇澳新", "西勢", "談文", "豐原", "路竹", "車埕",
        "追分", "通霄", "銅鑼", "關山", "隆田", "集集", "雙溪", "頭城", "香山", "高雄", "鳳山", "鶯歌", "龍井",
    ).mapTo(HashSet()) { "tra_sched|$it" }
}
