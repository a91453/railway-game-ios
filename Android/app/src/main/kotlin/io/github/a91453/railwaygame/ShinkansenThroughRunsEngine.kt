package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.sqrt

/** Decision 2212. The world supplies geometry and existing GameCore paths in network order. */
internal object ShinkansenThroughRunsEngine {
    const val realLineID = "kyushushinkansen:THROUGH"
    val kyushuStopNames = listOf("熊本", "久留米", "新鳥栖", "博多")
    const val kagoshimaChuoName = "鹿兒島中央"
    const val kagoshimaSets = 5
    const val kokuraSets = 2
    const val hakataToKokuraSeconds = 17 * 60L
    const val intermediateDwellSeconds = 60L
    const val hakataDwellSeconds = 120L
    const val mizuhoEachWay = 8
    const val sakuraEachWay = 17
    const val color = 0x9B2D6D
    enum class Language {
        english, traditionalChinese, japanese;
        fun text(en: String, zh: String, ja: String) = when (this) {
            english -> en
            traditionalChinese -> zh
            japanese -> ja
        }
    }
    fun lineName(language: Language) = when (language) {
        Language.english -> "Sanyo–Kyushu Shinkansen (Mizuho / Sakura)"
        Language.traditionalChinese -> "山陽・九州新幹線（瑞穗／櫻花）"
        Language.japanese -> "山陽・九州新幹線（みずほ・さくら）"
    }

    data class Time(val arrival: Long, val departure: Long = arrival)
    data class Run(val from: Int, val to: Int, val times: List<Time>, val days: Int = 127,
                   val passes: List<Int> = emptyList(), val way: String? = null, val lane: String? = null) {
        val calls get() = (if (from < to) from..to else from downTo to).filterNot { it in passes }
    }

    private fun <T> lex(a: List<T>, b: List<T>, order: Comparator<T>): Int {
        for (i in 0 until minOf(a.size, b.size)) {
            val c = order.compare(a[i], b[i])
            if (c != 0) return c
        }
        return a.size.compareTo(b.size)
    }

    val runOrder = compareBy<Run>({ it.times.first().departure }, { it.from }, { it.to }, { it.days })
        .thenComparator { a, b -> lex(a.times, b.times, compareBy({ it.arrival }, { it.departure })) }
        .thenComparator { a, b -> lex(a.passes, b.passes, naturalOrder()) }

    private fun scheduled(start: Long, legs: List<Long>, dwell: List<Long>, end: Int, reverse: Boolean,
                          passes: List<Int> = emptyList()): Run {
        val times = mutableListOf(Time(start))
        for ((i, length) in legs.withIndex()) {
            val arrival = times.last().departure + length
            times += Time(arrival, arrival + dwell.getOrElse(i) { 0L })
        }
        return if (reverse) Run(end, 0, times, passes = passes.reversed()) else Run(0, end, times, passes = passes)
    }

    fun runPrecedes(lhs: Run, rhs: Run) = runOrder.compare(lhs, rhs) < 0
    val depotOrder = compareBy<Pair<Int, Double>>({ it.second }, { it.first })
    fun depotPrecedes(lhs: Pair<Int, Double>, rhs: Pair<Int, Double>) = depotOrder.compare(lhs, rhs) < 0

    fun makeRuns() = buildList {
        for (h in 6 until 6 + sakuraEachWay) {
            add(scheduled(h * 3600L + 600, listOf(1560, 300, 660, hakataToKokuraSeconds), listOf(intermediateDwellSeconds, intermediateDwellSeconds, hakataDwellSeconds), 4, false))
            add(scheduled(h * 3600L + 1380, listOf(hakataToKokuraSeconds, 660, 300, 1560), listOf(hakataDwellSeconds, intermediateDwellSeconds, intermediateDwellSeconds), 4, true))
        }
        for (i in 0 until mizuhoEachWay) {
            val hour = (6 + 2 * i) * 3600L
            add(scheduled(hour + 2280, listOf(2280, hakataToKokuraSeconds), listOf(hakataDwellSeconds), 4, false, listOf(1, 2)))
            add(scheduled(hour + 6960, listOf(hakataToKokuraSeconds, 2280), listOf(hakataDwellSeconds), 4, true, listOf(1, 2)))
        }
    }.sortedWith(runOrder)

    data class Slot(val north: Boolean, val minute: Long, val dwell: Long)
    val kagoshimaRuns = listOf(
        Slot(true, 432, 120), Slot(true, 466, 120), Slot(true, 590, 120), Slot(true, 619, 120), Slot(true, 671, 120),
        Slot(true, 731, 120), Slot(true, 751, 120), Slot(true, 802, 300), Slot(true, 851, 120), Slot(true, 871, 120),
        Slot(true, 931, 120), Slot(true, 1031, 120), Slot(true, 1051, 120), Slot(true, 1091, 120), Slot(true, 1151, 120),
        Slot(true, 1175, 120), Slot(true, 1203, 270), Slot(true, 1254, 120), Slot(true, 1295, 120), Slot(true, 1307, 120),
        Slot(false, 424, 120), Slot(false, 442, 240), Slot(false, 488, 120), Slot(false, 544, 120), Slot(false, 664, 120),
        Slot(false, 682, 240), Slot(false, 724, 120), Slot(false, 784, 120), Slot(false, 802, 240), Slot(false, 862, 240),
        Slot(false, 904, 120), Slot(false, 964, 120), Slot(false, 982, 240), Slot(false, 1086, 120), Slot(false, 1102, 240),
        Slot(false, 1164, 360), Slot(false, 1206, 120), Slot(false, 1254, 120), Slot(false, 1260, 120), Slot(false, 1306, 120),
    )
    data class Taken(val runs: List<Run>, val taken: List<Int>)
    fun takenRuns(line: Line, kagoshima: Int, hakata: Int): Taken {
        val kokura = abs(hakata - kagoshima) + 1
        val taken = mutableSetOf<Int>()
        val runs = mutableListOf<Run>()
        for (slot in kagoshimaRuns) {
            val index = line.runs.indices.firstOrNull {
                val r = line.runs[it]
                it !in taken && r.way == null && r.times.isNotEmpty() && if (slot.north) {
                    r.from == kagoshima && r.to == hakata && r.times.last().arrival / 60 == slot.minute
                } else r.from == hakata && r.to == kagoshima && r.times.first().departure / 60 == slot.minute
            } ?: continue
            taken += index
            val r = line.runs[index]
            val passes = r.passes.map { if (kagoshima < hakata) it - kagoshima else kagoshima - it }
            if (slot.north) {
                val a = r.times.last().arrival
                val d = a + slot.dwell
                runs += Run(0, kokura, r.times.dropLast(1) + Time(a, d) + Time(d + hakataToKokuraSeconds), r.days, passes)
            } else {
                val d = r.times.first().departure
                val a = d - slot.dwell
                runs += Run(kokura, 0, listOf(Time(a - hakataToKokuraSeconds), Time(a, d)) + r.times.drop(1), r.days, passes)
            }
        }
        return Taken(runs.sortedWith(runOrder), taken.sorted())
    }

    data class Vector(val x: Double, val y: Double) {
        operator fun minus(b: Vector) = Vector(x - b.x, y - b.y)
        fun dot(b: Vector) = x * b.x + y * b.y
        fun distance(b: Vector) = (this - b).let { sqrt(it.dot(it)) }
    }
    data class Edge(val id: Int, val from: Int, val to: Int, val length: Long)
    data class Step(val edge: Int, val forward: Boolean)
    data class Platform(val station: Int, val edge: Int, val start: Long, val end: Long) {
        val mid get() = (start + end) / 2
    }
    data class Route(val from: Int, val to: Int, val platform: Platform, val alternates: List<Platform> = emptyList(),
                     val tracks: List<Step> = emptyList())
    data class Line(val id: Int, val stops: List<Int>, val runs: List<Run>, val track: Set<Int> = emptySet(),
                    val depots: List<Int> = emptyList(), val routes: List<Route> = emptyList(),
                    val patternRoutes: List<Route> = emptyList())
    data class PieceAt(val piece: Int, val distance: Double)
    data class Start(val name: String, val forward: Boolean, val onPlatform: Platform? = null,
                     val at: PieceAt = PieceAt(0, 0.0))
    data class Service(val realLine: String, val lineName: String, val color: Int, val beforeJoin: List<Int>,
                       val runs: List<Run>, val cars: Int, val trains: List<Start>, val depots: List<Int>?,
                       val takesRuns: List<Int>? = null, val ownStops: List<Int> = listOf(1), val trainType: String = "highSpeed")
    data class Train(val edge: Int?, val trail: List<Int>, val remaining: List<Int>, val reservedSpans: List<Int>)
    interface World {
        val lines: Map<String, Line>
        val acquisitions: Map<String, Int>
        val edges: List<Edge>
        val trains: List<Train>
        fun name(id: Int): String?
        fun position(id: Int): Vector?
        fun direction(edge: Int, distance: Long): Vector?
        fun middle(p: Platform): Vector?
        fun platforms(station: Int): List<Platform>
        fun platformLength(cars: Int): Long
        fun hakataDepots(line: Int): Set<Int>
        fun joinedEnd(station: Int, line: Int): List<Platform>
        fun path(start: Step, offset: Long, station: Int, length: Long): List<Step>?
        fun trainName(line: String, number: Int, language: Language): String =
            language.text("$line Train $number", "${line}列車 $number", "$line ${number}列車")
    }

    private val platformOrder = compareBy<Platform>({ it.edge }, { it.start })
    private fun World.free(id: Int, track: Set<Int>?, cars: Int, full: Boolean): List<Platform> {
        val occupied = trains.flatMap { t ->
            if (t.edge == null) emptyList() else if (!full) listOf(t.edge)
            else listOf(t.edge) + t.trail + t.remaining + t.reservedSpans
        }.toSet()
        return platforms(id).filter {
            (track == null || it.edge in track) && it.edge !in occupied && it.end - it.start >= platformLength(cars)
        }.sortedWith(platformOrder)
    }

    fun planToKagoshima(key: String, platforms: List<PieceAt>, used: Int, language: Language, world: World): Service? {
        val line = world.lines[key] ?: return null
        val h = line.stops.indexOfFirst { world.name(it) == "博多" }
        val k = line.stops.indexOfFirst { world.name(it) == kagoshimaChuoName }
        if (h < 0 || k < 0 || h == k) return null
        val stops = (if (k < h) k..h else k downTo h).map { line.stops[it] }
        val origin = world.position(stops.first()) ?: return null
        val (runs, taken) = takenRuns(line, k, h)
        val spare = platforms.drop(used).take(kokuraSets)
        if (runs.isEmpty() || taken.size >= line.runs.size || spare.size != kokuraSets) return null
        val excluded = world.hakataDepots(line.id)
        val depots = line.depots.filterNot { it in excluded }.mapNotNull { id ->
            world.position(id)?.let { id to it.distance(origin) }
        }.sortedWith(depotOrder).map { it.first }
        val berths = depots.flatMap { world.free(it, null, 8, true) }.take(kagoshimaSets)
        val terminal = world.free(stops.first(), line.track, 8, true).takeLast(kagoshimaSets - berths.size)
        if (terminal.size + berths.size < kagoshimaSets) return null
        val north = (world.position(stops[1]) ?: return null) - origin
        val name = lineName(language)
        fun train(i: Int) = world.trainName(name, i + 1, language)
        val starts = (berths + terminal).mapIndexed { i, p ->
            Start(train(i), i < berths.size || (world.direction(p.edge, p.mid)?.dot(north) ?: 1.0) > 0, p)
        } + spare.mapIndexed { i, p -> Start(train(i + kagoshimaSets), false, at = p) }
        return Service(realLineID, name, color, stops, runs, 8, starts,
            if (depots.isEmpty()) null else depots + excluded.sorted(), taken)
    }

    fun plan(key: String, platforms: List<PieceAt>, used: Int, language: Language, world: World): Service? {
        planToKagoshima(key, platforms, used, language, world)?.let { return it }
        val line = world.lines[key] ?: return null
        val stops = kyushuStopNames.map { name ->
            line.stops.firstOrNull { world.name(it) == name } ?: return null
        }
        val origin = world.position(stops[0]) ?: return null
        val north = (world.position(stops[1]) ?: return null) - origin
        val spare = platforms.getOrNull(used) ?: return null
        val depot = line.depots.filter { world.position(it) != null && world.free(it, null, 8, false).size >= 3 }
            .minByOrNull { world.position(it)!!.distance(origin) }
        val berths = if (depot != null) world.free(depot, null, 8, false).take(3)
            else world.free(stops.first(), line.track, 8, false).takeLast(3)
        if (berths.size < 3) return null
        val name = lineName(language)
        val starts = berths.mapIndexed { i, p ->
            Start(world.trainName(name, i + 1, language), depot != null ||
                (world.direction(p.edge, p.mid) ?: return null).dot(north) > 0, p)
        } + Start(world.trainName(name, 4, language), false, at = spare)
        return Service(realLineID, name, color, stops, makeRuns(), 8, starts, depot?.let { listOf(it) })
    }

    fun walk(target: Platform, base: List<Step>, world: World): List<Step>? {
        if (base.lastOrNull()?.edge == target.edge) return base
        // A single nonmatching step has no prefix to trim. Swift's 1...0 traps here.
        for (trim in 1..minOf(6, base.size - 1)) {
            val prefix = base.dropLast(trim)
            val queue = ArrayDeque<List<Step>>()
            queue.add(listOf(prefix.last()))
            val seen = mutableSetOf(prefix.last())
            while (queue.isNotEmpty()) {
                val path = queue.removeFirst()
                val step = path.last()
                val edge = world.edges.firstOrNull { it.id == step.edge } ?: continue
                val exit = if (step.forward) edge.to else edge.from
                val v = world.direction(edge.id, if (step.forward) edge.length else 0) ?: continue
                for (next in world.edges) {
                    if (next.id == edge.id || (next.from != exit && next.to != exit)) continue
                    val forward = next.from == exit
                    val w = world.direction(next.id, if (forward) 0 else next.length) ?: continue
                    if (!(v.dot(w) * (if (step.forward == forward) 1 else -1) > 0)) continue
                    val move = Step(next.id, forward)
                    if (move.edge == target.edge) return prefix.dropLast(1) + path + move
                    if (path.size < 8 && seen.add(move)) queue.add(path + move)
                }
            }
        }
        return null
    }

    private fun route(from: Int, to: Int, ordered: List<Platform>, tracks: List<Step> = emptyList()) =
        Route(from, to, ordered.first(), ordered.drop(1).take(3), tracks)

    /** leaving is RealLineLaying.leavingWalk for inbound (or at), evaluated for the Kokura leg. */
    fun routePreferences(stops: List<Int>, key: String, kokura: List<Platform>, world: World,
                         between: Boolean = false, runs: List<Run> = emptyList(), inbound: Boolean = false,
                         leaving: Route? = null): List<Route> {
        val line = requireNotNull(world.lines[key]) { "invalidTrackGeometry" }
        require(stops.size >= 5) { "invalidTrackGeometry" }
        val k = stops.lastIndex
        val h = k - 1
        val joined = world.joinedEnd(stops[h], line.id)
        require(joined.isNotEmpty()) { "invalidTrackGeometry" }
        fun pick(vararg indices: Int) = indices.toList().mapNotNull { joined.getOrNull(it) }
        val own = (line.routes + line.patternRoutes).flatMap { listOf(it.platform) + it.alternates }
            .filter { inbound && it.station == stops[h] && it !in joined }.distinct()
        val north = own + pick(1, 0, 2, 3)
        val into = if (stops.size == 5) listOf(2, 0) else runs.filter { it.from < it.to }.mapNotNull {
            val calls = it.calls
            calls.getOrNull(calls.indexOf(h) - 1)
        }.distinct().sorted()
        val result = mutableListOf(route(k, h, pick(2, 3, 1, 0)))
        result += into.map { route(it, h, north) }
        if (between && kokura.size >= 4) {
            result += route(h, k, listOf(kokura[3], kokura[2], kokura[1]))
        } else if (leaving != null) {
            val primary = leaving.platform
            val target = if (kokura.size >= 4) kokura.drop(2).firstOrNull { it != primary } ?: kokura[2] else primary
            val walk = if (target != primary) walk(target, leaving.tracks, world) else null
            val others = kokura.filter { it != primary }.reversed()
            result += if (walk != null) route(h, k, listOf(target) + others.filter { it != target } + primary, walk)
                else route(h, k, listOf(primary) + others, leaving.tracks)
        } else if (kokura.isNotEmpty()) result += route(h, k, kokura.reversed())

        val hakata = line.stops.indexOf(stops[h])
        val end = line.stops.indexOf(stops[0])
        fun all(station: Int) = world.platforms(station).filter { it.edge in line.track }
        if (stops.size > 5) {
            require(hakata >= 0 && end >= 0) { "invalidTrackGeometry" }
            fun mapped(i: Int) = if (end < hakata) i - end else end - i
            for (r in line.routes) {
                val from = mapped(r.from)
                val to = mapped(r.to)
                if (from in 0..h && to in 1 until h)
                    result += r.copy(from = from, to = to, tracks = if (from == h) emptyList() else r.tracks)
            }
            val theirs = line.routes.filter { it.to == end }.flatMap { listOf(it.platform) + it.alternates }.toSet()
            val (used, unused) = all(stops[0]).partition { it in theirs }
            val anchors = used.mapNotNull(world::middle)
            val ordered = unused.sortedByDescending { p ->
                world.middle(p)?.let { point -> anchors.minOfOrNull { it.distance(point) } } ?: 0.0
            } + used
            if (ordered.isNotEmpty()) {
                val froms = runs.filter { it.to == 0 }.mapNotNull { it.calls.dropLast(1).lastOrNull() }
                for (from in froms.distinct().sorted()) result += route(from, 0, ordered)
            }
            return result
        }

        val increasing = maxOf(0, hakata) > maxOf(0, end)
        fun side(from: Int, to: Int, loopFirst: Boolean): Route? {
            val station = stops[to]
            val index = line.stops.indexOf(station)
            if (index < 0) return null
            fun preference(northbound: Boolean) = line.routes.firstOrNull {
                it.to == index && (it.from < it.to) == (northbound == increasing)
            }
            val base = preference(from < to)?.copy(from = from, to = to, tracks = emptyList()) ?: return null
            val main = base.platform
            val opposite = preference(from > to)?.platform ?: return base
            val at = world.middle(main) ?: return base
            val across = (world.middle(opposite) ?: return base) - at
            val loops = all(station).filter { p ->
                p != main && world.middle(p)?.let { (it - at).dot(across) <= 0 } == true
            }.sortedWith(platformOrder)
            if (loops.isEmpty()) return base
            return route(from, to, if (loopFirst) loops + main else listOf(main) + loops)
        }
        result += listOfNotNull(side(0, 1, false), side(1, 2, true), side(3, 2, true), side(2, 1, false))
        val terminal = side(1, 0, true) ?: all(stops[0]).sortedWith(platformOrder).reversed()
            .takeIf { it.isNotEmpty() }?.let { route(1, 0, it) }
        if (terminal != null) result += listOf(terminal, terminal.copy(from = 3))
        return result
    }

    object KansaiShinkansenThroughRuns {
        const val realLineID = "tokaidoshinkansen:THROUGH"
        const val sanyoRealLine = "sanyoshinkansen:SYK"
        const val color = 0x005BAC
        const val shinKobeToShinOsakaSeconds = 694L
        const val shinOsakaToKyotoSeconds = 794L
        const val runsEachWay = 18
        const val shinOsakaDwellSeconds = 120L
        private val hours = 6 until 6 + runsEachWay
        val eastTakenDepartures = hours.map { it * 3600L + 900 }
        val westTakenDepartures = hours.map { it * 3600L + 1800 }
        fun lineName(language: Language) = when (language) {
            Language.english -> "Tokaido–Sanyo Shinkansen (Nozomi / Hikari)"
            Language.traditionalChinese -> "東海道・山陽新幹線（希望／光）"
            Language.japanese -> "東海道・山陽新幹線（のぞみ・ひかり）"
        }

        fun makeRuns() = hours.flatMap { h ->
            listOf(scheduled(h * 3600L + 900, listOf(shinKobeToShinOsakaSeconds, shinOsakaToKyotoSeconds), listOf(shinOsakaDwellSeconds), 2, false),
                scheduled(h * 3600L + 1200, listOf(shinOsakaToKyotoSeconds, shinKobeToShinOsakaSeconds), listOf(shinOsakaDwellSeconds), 2, true))
        }

        fun replacedSanyoRuns(line: Line, kobe: Int, osaka: Int) = line.runs.indices.filter {
            val r = line.runs[it]
            val d = r.times.firstOrNull()?.departure
            r.way == null && ((r.from == kobe && r.to == osaka && d in eastTakenDepartures) ||
                (r.from == osaka && r.to == kobe && d in westTakenDepartures))
        }

        fun runsGivenBack(id: Int, world: World): Pair<Int, List<Run>>? {
            if (world.acquisitions[realLineID] != id) return null
            val line = world.lines[sanyoRealLine] ?: return null
            val k = line.stops.indexOfFirst { world.name(it) == "新神戶" }
            val o = line.stops.indexOfFirst { world.name(it) == "新大阪" }
            if (line.id == id || k < 0 || o < 0 || k == o) return null
            val given = mutableListOf<Run>()
            for ((from, to, departures) in listOf(Triple(k, o, eastTakenDepartures), Triple(o, k, westTakenDepartures))) {
                val same = line.runs.filter { it.way == null && it.from == from && it.to == to && it.times.isNotEmpty() }
                val template = same.minByOrNull { it.times.first().departure } ?: continue
                val existing = same.map { it.times.first().departure }.toSet()
                for (d in departures.filterNot { it in existing }) {
                    val shift = d - template.times.first().departure
                    given += template.copy(times = template.times.map { Time(it.arrival + shift, it.departure + shift) })
                }
            }
            return if (given.isEmpty()) null else line.id to given
        }

        fun plan(key: String, spare: List<PieceAt>, language: Language, world: World): Service? {
            val line = world.lines[key] ?: return null
            val k = line.stops.indexOfFirst { world.name(it) == "新神戶" }
            val o = line.stops.indexOfFirst { world.name(it) == "新大阪" }
            if (k < 0 || o < 0 || k == o || spare.size < 2) return null
            val stops = listOf(line.stops[k], line.stops[o])
            val east = (world.position(stops[1]) ?: return null) - (world.position(stops[0]) ?: return null)
            val taken = replacedSanyoRuns(line, k, o)
            if (taken.size >= line.runs.size) return null
            val berth = world.free(stops[0], line.track, 16, true).lastOrNull()
            val v = berth?.let { world.direction(it.edge, it.mid) }
            val name = lineName(language)
            fun train(i: Int) = world.trainName(name, i, language)
            val first = if (v != null) Start(train(1), v.dot(east) > 0, berth)
                else Start(train(1), true, at = spare.getOrNull(2) ?: return null)
            val starts = listOf(first) + spare.take(2).mapIndexed { i, p -> Start(train(i + 2), true, at = p) }
            return Service(realLineID, name, color, stops, makeRuns(), 16, starts,
                line.depots.ifEmpty { null }, taken.ifEmpty { null })
        }

        fun routePreferences(stops: List<Int>, key: String, kyoto: List<Platform>, world: World): List<Route> {
            val line = requireNotNull(world.lines[key]) { "invalidTrackGeometry" }
            require(stops.size == 3) { "invalidTrackGeometry" }
            val east = world.joinedEnd(stops[1], line.id)
            require(east.isNotEmpty()) { "invalidTrackGeometry" }
            fun all(id: Int) = world.platforms(id).filter { it.edge in line.track }
            val west = all(stops[1]).filterNot { it in east } + east
            val kobe = all(stops[0]).sortedWith(platformOrder)
            val path = kobe.lastOrNull()?.let {
                val start = Step(it.edge, true)
                world.path(start, it.end, stops[1], world.platformLength(16))?.let { steps ->
                    walk(east.first(), listOf(start) + steps, world)
                }
            }.orEmpty()
            val routes = mutableListOf(route(0, 1, east, path), route(2, 1, west))
            if (kyoto.isNotEmpty()) routes += route(1, 2, if (kyoto.size >= 4) listOf(kyoto[3], kyoto[1]) else kyoto)
            if (kobe.isNotEmpty()) routes += route(1, 0, if (kobe.size >= 4) listOf(kobe[3]) else kobe.reversed())
            return routes
        }
    }
}
