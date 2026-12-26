package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToLong

/**
 * Decision 2254 (`HighSpeedStationHeights`): how high the tracks of Taiwan
 * High Speed Rail's stations on viaducts really stand, metres over the ground.
 */
internal object HighSpeedStationHeights {
    data class Station(val name: String, val latitude: Double, val longitude: Double, val track: Double)

    const val system = "thsr_sched"
    val stations = listOf(
        Station("新竹", 24.808441, 121.04026, 9.95),
        Station("苗栗", 24.605448, 120.825272, 11.55),
        Station("台中", 24.112484, 120.615967, 17.55),
        Station("彰化", 23.874327, 120.574608, 12.15),
        Station("雲林", 23.736231, 120.416512, 11.15),
        Station("嘉義", 23.459507, 120.323257, 12.15),
        Station("台南", 22.925077, 120.286201, 11.65),
    )
    const val level = 320.0
    const val climb = 1_200.0
    const val reach = 60.0

    /** How much of a station's height the line has [distance] metres from its middle. */
    fun share(distance: Double): Double {
        val run = min(1.0, max(0.0, (abs(distance) - level) / climb))
        return 1 - run * run * (3 - 2 * run)
    }

    /** The height of the track [height] up, near the stations' (distance, track), metres: never lower. */
    fun raised(height: Double, stations: List<Pair<Double, Double>>): Double =
        stations.fold(height) { best, (distance, track) -> max(best, height + (track - height) * share(distance)) }
}

/** Decision 2210. Distances and heights are in world units throughout. */
internal object RealWorldDemoGroundEngine {
    const val metre = 64.0
    const val rulingGrade = 0.025
    const val spacing = 8 * metre
    const val smoothing = 160 * metre
    const val highSpeedSmoothing = 480 * metre
    const val highSpeedEnvelope = 192 * metre
    const val highSpeedEvening = 240 * metre
    const val eveningPasses = 6
    const val waterClearance = 5 * metre
    const val underWater = 12 * metre
    const val highest = 56 * metre
    val slack = listOf(0.0, 4 * metre, 8 * metre, 12 * metre)
    const val nodeReach = 60 * metre
    const val greatestEdgeRise = 8192L
    const val deepNodeReach = 1000 * metre
    const val fit = metre
    const val carriedHeight = 10 * metre
    const val carriedDepth = 13 * metre
    const val carriedInset = 64 * metre
    const val carriedApproach = 64 * metre
    const val shortestCarried = 160 * metre
    val surfaceBand = -10.5 * metre..7.5 * metre
    const val boundPiece = 256 * metre

    data class Level(
        val range: ClosedFloatingPointRange<Double>, val low: Double, val high: Double = low,
        val staysUnder: Boolean = false, val firm: Boolean = false,
    )
    enum class Kind { bridge, tunnel }
    /** Decision 2254: a high-speed station on a viaduct, held level [height] over the ground at [at]. */
    data class Stand(val range: ClosedFloatingPointRange<Double>, val at: Double, val height: Double)
    class Carried(
        val range: ClosedFloatingPointRange<Double>, val kind: Kind, length: Double? = null, val rail: Double? = null,
        val stands: List<Stand> = emptyList(),
    ) {
        val length = max(length ?: 0.0, range.endInclusive - range.start)
        val isLong get() = length >= shortestCarried
    }
    data class Gentler(val range: ClosedFloatingPointRange<Double>, val share: Double)
    data class Asked(
        val distances: List<Double>, val ground: List<Double>, val wet: List<Boolean>,
        val levels: List<Level> = emptyList(), val grade: Double = rulingGrade, val carried: List<Carried> = emptyList(),
        val slack: List<Double> = RealWorldDemoGroundEngine.slack, val sunk: Boolean = false,
        val smooth: Boolean = false, val taut: Boolean = false, val held: List<ClosedFloatingPointRange<Double>> = emptyList(),
        val gentler: List<Gentler> = emptyList(),
    )

    fun samples(length: Double, levels: List<Level>): List<Double> {
        val grid = (0..max(1, ceil(length / spacing).toInt())).map { min(it * spacing, length) }
        val ends = levels.flatMap { listOf(it.range.start, it.range.endInclusive) }.filter { it in 0.0..length }.toSet()
        val result = mutableListOf<Double>()
        for (x in (grid + ends).sorted()) {
            if (result.isEmpty() || x - result.last() > 0.5) result.add(x)
            else if (x in ends) result[result.lastIndex] = x
        }
        return result
    }

    private data class Band(val low: Double, val high: Double, val rail: Double? = null) {
        val onGround get() = low == surfaceBand.start && high == surfaceBand.endInclusive
    }
    /** [shoulder]: decision 2254's vertical curve down from a high-speed station, the least height at each index. */
    private data class Bound(val indices: IntRange, val band: Band, val shoulder: List<Double>? = null)

    const val standRadius = 25_000 * metre

    /** Decision 2254 (`TrackRise.shoulders`): the vertical curves down either side of a high-speed station. */
    private fun shoulders(
        rail: Double, range: ClosedFloatingPointRange<Double>, stretch: Carried, d: List<Double>, floor: List<Double>,
    ): List<Bound> {
        fun height(i: Int): Double? {
            val past = max(range.start - d[i], d[i] - range.endInclusive)
            val height = rail - past * past / (2 * standRadius)
            val isOn = d[i] in stretch.range.start + carriedInset..stretch.range.endInclusive - carriedInset
            return if (isOn && height > floor[i] + carriedHeight) height else null
        }
        val held = d.indices.filter { d[it] in range }
        val before = generateSequence(held.first() - 1) { it - 1 }.takeWhile { it >= 0 }.map(::height).takeWhile { it != null }.map { it!! }.toList()
        val after = generateSequence(held.last() + 1) { it + 1 }.takeWhile { it < d.size }.map(::height).takeWhile { it != null }.map { it!! }.toList()
        val free = Band(Double.NEGATIVE_INFINITY, Double.POSITIVE_INFINITY)
        return listOf(held.first() - before.size to before.reversed(), held.last() + 1 to after).filter { it.second.isNotEmpty() }
            .map { (start, heights) -> Bound(start until start + heights.size, free, heights) }
    }

    private fun bounds(q: Asked, wet: List<Boolean>): List<Bound> {
        if (q.carried.isEmpty()) return emptyList()
        val d = q.distances
        val near = BooleanArray(d.size)
        for (order in listOf(d.indices, d.indices.reversed())) {
            var last = Double.NEGATIVE_INFINITY
            for (i in order) {
                if (wet[i]) last = d[i]
                if (abs(d[i] - last) <= carriedInset) near[i] = true
            }
        }
        val inf = Double.POSITIVE_INFINITY
        fun band(i: Int): Band? {
            val x = d[i]
            for (c in q.carried) if (c.rail != null && x in c.range.start - spacing..c.range.endInclusive + spacing)
                return Band(-inf, inf, c.rail)
            for (c in q.carried) if (c.isLong && x in c.range.start + carriedInset..c.range.endInclusive - carriedInset)
                return if (c.kind == Kind.bridge) Band(carriedHeight, inf) else Band(-inf, -carriedDepth)
            if (near[i] || q.levels.any { x in it.range }) return null
            for (c in q.carried) {
                val reach = if (c.isLong) carriedApproach else carriedInset
                if (x in c.range.start - reach..c.range.endInclusive + reach) return null
            }
            return Band(surfaceBand.start, surfaceBand.endInclusive)
        }
        val each = d.indices.map(::band)
        return buildList {
            var start = 0
            for (i in d.indices) {
                if (i == d.lastIndex || each[i + 1] != each[start] || d[i + 1] - d[start] > boundPiece) {
                    each[start]?.let { add(Bound(start..i, it)) }
                    start = i + 1
                }
            }
        }
    }

    fun trackRise(asked: Asked): TrackRise? {
        val d = asked.distances
        val g = asked.ground
        fun first(past: (Double) -> Boolean): Int {
            var a = 0
            var b = d.size
            while (a < b) {
                val m = (a + b) / 2
                if (past(d[m])) b = m else a = m + 1
            }
            return a
        }
        val within = asked.levels.map { level ->
            first { it >= level.range.start } until first { it > level.range.endInclusive }
        }
        val target = average(g, d, if (asked.smooth && !asked.taut) highSpeedSmoothing else smoothing)
        fun smoothed(pick: (Double, Double) -> Double) =
            if (asked.smooth) average(envelope(g, d, highSpeedEnvelope, pick), d, highSpeedEnvelope) else g
        val floor = smoothed(::max)
        val ceiling = smoothed(::min)
        // Decision 2254: a high-speed station's stretch held level at the
        // real one's height, after every landmark's deck, within what the
        // station's own level leaves it; not where the viaduct is as high
        // already.
        val shoulders = mutableListOf<Bound>()
        val q = asked.copy(carried = asked.carried + asked.carried.flatMap { c -> c.stands.map { c to it } }.mapNotNull { (stretch, stand) ->
            val highest = d.indices.filter { d[it] in stand.range }.maxOfOrNull { floor[it] } ?: return@mapNotNull null
            val middle = d.indices.minBy { abs(d[it] - stand.at) }
            val rail = asked.levels.filter { it.range.start <= stand.range.endInclusive && stand.range.start <= it.range.endInclusive }
                .fold(g[middle] + stand.height) { height, level -> min(max(height, level.low), level.high) }
            if (rail <= highest + carriedHeight) return@mapNotNull null
            shoulders += shoulders(rail, stand.range, stretch, d, floor)
            Carried(stand.range, Kind.bridge, rail = rail)
        })
        val steps = DoubleArray(d.size)
        for (i in 1 until d.size) {
            var share = 1.0
            for (s in q.gentler) if (s.range.endInclusive > d[i - 1] && s.range.start < d[i]) share = min(share, s.share)
            steps[i] = q.grade * share * (d[i] - d[i - 1])
        }
        for (span in within) for (i in span.drop(1)) steps[i] = 0.0
        val runs = mutableListOf<IntRange>()
        for (i in d.indices) if (q.wet[i]) {
            if (runs.isNotEmpty() && runs.last().last >= i - 2) runs[runs.lastIndex] = runs.last().first..i
            else runs.add(i..i)
        }
        val under = runs.indices.filter { n ->
            q.sunk && q.carried.any { it.kind == Kind.tunnel && it.isLong &&
                it.range.start <= d[runs[n].first] && d[runs[n].last] <= it.range.endInclusive }
        }
        val wet = q.wet.toMutableList()
        for (n in under) for (i in runs[n]) wet[i] = false
        val bounds = bounds(q, wet) + shoulders
        for (extra in q.slack) {
            val baseLow = DoubleArray(d.size) { Double.NEGATIVE_INFINITY }
            val baseHigh = DoubleArray(d.size) { g[it] + highest }
            for ((n, level) in q.levels.withIndex()) {
                val widen = if (level.low < level.high && !level.firm) extra else 0.0
                for (i in within[n]) {
                    baseLow[i] = max(baseLow[i], level.low - widen)
                    baseHigh[i] = min(baseHigh[i], level.high + if (level.staysUnder) 0.0 else widen)
                }
            }
            val kept = bounds.toMutableList()
            val tunnels = under.toMutableSet()
            while (true) {
                val low = baseLow.copyOf()
                val high = baseHigh.copyOf()
                for ((span, band, shoulder) in kept) for (i in span) {
                    if (shoulder != null) {
                        low[i] = max(low[i], shoulder[i - span.first])
                        continue
                    }
                    low[i] = max(low[i], band.rail ?: ((if (band.onGround) g else floor)[i] + band.low))
                    high[i] = min(high[i], band.rail ?: ((if (band.onGround) g else ceiling)[i] + band.high))
                }
                for ((n, run) in runs.withIndex()) {
                    for (i in max(0, run.first - 1)..min(d.lastIndex, run.last + 1)) {
                        if (n in tunnels) high[i] = min(high[i], g[i] - underWater)
                        else low[i] = max(low[i], g[i] + waterClearance)
                    }
                }
                val lo = low.copyOf()
                val hi = high.copyOf()
                propagate(lo, hi, steps)
                val stuck = d.indices.firstOrNull { lo[it] > hi[it] + 1e-6 }
                if (stuck == null) {
                    val heights = solve(q, target, lo, hi, steps)
                    return TrackRise(d, heights, g, q.levels.mapIndexed { n, level ->
                        level.range to (within[n].firstOrNull()?.let { heights[it] } ?: level.low)
                    })
                }
                // Locate the two original constraints responsible for the propagated conflict.
                val reach = DoubleArray(d.size)
                for (i in 1 until d.size) reach[i] = reach[i - 1] + steps[i]
                val a = d.indices.maxBy { low[it] - abs(reach[stuck] - reach[it]) }
                val b = d.indices.minBy { high[it] + abs(reach[stuck] - reach[it]) }
                val conflicts = kept.filter { a in it.indices || b in it.indices }
                if (conflicts.isNotEmpty()) {
                    val surface = conflicts.filter { it.band.onGround }
                    val over = conflicts.filter { q.sunk && it.band.high == Double.POSITIVE_INFINITY }
                    // Decision 2236: of a landmark's deck and what is beside it,
                    // the other's: a viaduct comes down to the bridge.
                    val besideDeck = conflicts.filter { it.band.rail == null }
                    val first = when {
                        surface.isNotEmpty() -> surface
                        besideDeck.isNotEmpty() && besideDeck.size < conflicts.size -> besideDeck
                        over.isEmpty() || over.size == conflicts.size -> conflicts
                        else -> over
                    }
                    kept.removeAll(first.toSet())
                    continue
                }
                val nearest = runs.indices.filterNot { it in tunnels }.minByOrNull {
                    min(abs(runs[it].first - stuck), abs(runs[it].last - stuck))
                } ?: break
                tunnels.add(nearest)
            }
        }
        return null
    }

    private fun propagate(low: DoubleArray, high: DoubleArray, steps: DoubleArray) {
        fun tighten(i: Int, j: Int, step: Double) {
            low[i] = max(low[i], low[j] - step)
            high[i] = min(high[i], high[j] + step)
        }
        for (i in 1 until low.size) tighten(i, i - 1, steps[i])
        for (i in low.lastIndex downTo 1) tighten(i - 1, i, steps[i])
    }

    private fun solve(q: Asked, target: List<Double>, lo: DoubleArray, hi: DoubleArray, steps: DoubleArray): List<Double> {
        fun nearest(values: List<Double>): List<Double> = buildList {
            for (i in lo.indices) {
                val a = if (i == 0) lo[i] else max(lo[i], last() - steps[i])
                val b = if (i == 0) hi[i] else min(hi[i], last() + steps[i])
                add(min(max(values[i], a), max(a, b)))
            }
        }
        var h = nearest(target)
        val d = q.distances
        if (q.taut) {
            for (i in d.indices) if (i == 0 || i == d.lastIndex || steps[i] == 0.0 || steps[i + 1] == 0.0 ||
                q.held.any { d[i] in it }) {
                lo[i] = h[i]
                hi[i] = h[i]
            }
            propagate(lo, hi, steps)
            h = nearest(taut(h, d, lo.asList(), hi.asList()))
        }
        if (q.smooth || q.taut) repeat(eveningPasses) {
            h = nearest(average(h, d, highSpeedEvening).mapIndexed { i, v -> min(max(v, lo[i]), hi[i]) })
        }
        return h
    }

    fun taut(heights: List<Double>, distances: List<Double>, low: List<Double>, high: List<Double>): List<Double> {
        val last = distances.lastIndex
        if (last < 2) return heights
        val result = heights.toMutableList()
        var apex = 0
        var height = heights[0]
        while (apex < last) {
            var floor = Double.NEGATIVE_INFINITY
            var ceiling = Double.POSITIVE_INFINITY
            var a = apex + 1
            var b = a
            var end = last
            var next = heights[last]
            for (i in apex + 1..last) {
                val run = distances[i] - distances[apex]
                val lower = ((if (i == last) heights[i] else low[i]) - height) / run
                val upper = ((if (i == last) heights[i] else high[i]) - height) / run
                if (lower > ceiling) {
                    end = b
                    next = high[b]
                    break
                }
                if (upper < floor) {
                    end = a
                    next = low[a]
                    break
                }
                if (lower >= floor) {
                    floor = lower
                    a = i
                }
                if (upper <= ceiling) {
                    ceiling = upper
                    b = i
                }
            }
            val slope = (next - height) / (distances[end] - distances[apex])
            for (i in apex + 1..end) result[i] = height + slope * (distances[i] - distances[apex])
            apex = end
            height = next
        }
        return result
    }

    fun average(values: List<Double>, distances: List<Double>, reach: Double): List<Double> {
        var low = 0
        var high = 0
        return distances.map { x ->
            while (distances[low] < x - reach) low++
            while (high < distances.lastIndex && distances[high + 1] <= x + reach) high++
            var sum = 0.0
            for (i in low..high) sum += values[i]
            sum / (high - low + 1)
        }
    }

    fun envelope(values: List<Double>, distances: List<Double>, reach: Double, pick: (Double, Double) -> Double): List<Double> {
        val queue = ArrayDeque<Int>()
        var next = 0
        return distances.map { x ->
            while (next < distances.size && distances[next] <= x + reach) {
                while (queue.isNotEmpty() && pick(values[queue.last()], values[next]) == values[next]) queue.removeLast()
                queue.addLast(next++)
            }
            while (distances[queue.first()] < x - reach) queue.removeFirst()
            values[queue.first()]
        }
    }

    data class TrackRise(
        val distances: List<Double>, val heights: List<Double>, val ground: List<Double>,
        val levels: List<Pair<ClosedFloatingPointRange<Double>, Double>>,
    ) {
        private fun sample(x: Double): Int {
            var a = 0
            var b = distances.lastIndex
            while (a < b) {
                val m = (a + b + 1) / 2
                if (distances[m] <= x) a = m else b = m - 1
            }
            return a
        }
        private fun interpolate(values: List<Double>, x: Double): Double {
            val i = min(sample(x), distances.size - 2)
            if (i < 0) return values.first()
            val a = distances[i]
            val b = distances[i + 1]
            val t = if (b > a) ((x - a) / (b - a)).coerceIn(0.0, 1.0) else 0.0
            return values[i] + (values[i + 1] - values[i]) * t
        }
        fun height(x: Double) = levels.firstOrNull { x in it.first }?.second ?: interpolate(heights, x)
        fun node(x: Double): Long {
            val h = height(x)
            return if (h < 0) -(-h).roundToLong() else h.roundToLong()
        }
        fun allowsNode(x: Double) = abs(height(x) - interpolate(ground, x)) <= nodeReach
        fun allowsDeepNode(x: Double) = height(x) - interpolate(ground, x) in -deepNodeReach..nodeReach
        fun fits(a: Double, b: Double, limit: Double = fit): Boolean {
            val start = height(a)
            val end = height(b)
            for (i in sample(a) until distances.size) {
                val x = distances[i]
                if (x >= b) break
                if (x > a && abs(start + (end - start) * (x - a) / (b - a) - height(x)) > limit) return false
            }
            return true
        }
    }

    // WorldPath, TrackPlan and GameWorld belong to other modules in Swift.
    // The caller supplies their operations and the frame-projected railway data.
    const val runOn = 300 * metre
    const val baduJunction = 250 * metre
    const val besideLongestEdge = 100 * metre
    const val partingReach = 330 * metre
    const val groundLoopOffset = 6 * metre
    const val stationReach = 8 * metre
    val serviceHours = 300 to 1440
    const val loopReach = 200 * metre
    const val loopRamp = 100 * metre
    const val besideReach = 1300 * metre
    const val platformMargin = 16 * metre
    const val cars = 3
    const val platformLength = 4096L

    data class Point(val x: Double, val y: Double) {
        fun plan() = Position(round(x), round(y))
        private fun round(v: Double) = if (v < 0) -(-v).roundToLong() else v.roundToLong()
    }
    data class Position(val x: Long, val y: Long)
    interface WorldPath {
        val length: Double
        fun point(at: Double): Point
        fun project(point: Point): Double
        fun points(from: Double, to: Double): List<Point>
        fun offset(from: Double, to: Double, by: Double, ramp: Double): WorldPath
    }
    data class Stop(val id: String, val name: String, val point: Point)
    data class Call(val station: String, val arrival: Long, val departure: Long)
    data class Run(val calls: List<Call>, val days: List<Int>)
    data class RealRuns(val overnight: Map<String, Int>, val stops: List<String>, val runs: List<Run>)
    data class Railways(
        val lines: List<Pair<String, WorldPath>>, val stations: List<Stop>,
        val smoothed: (List<Point>) -> WorldPath, val pingxiRuns: RealRuns? = null,
        val stretches: (WorldPath, String) -> List<Carried> = { _, _ -> emptyList() },
    )
    class GroundRoutes(private val railways: Railways) {
        private fun line(prefix: String) = railways.lines.first { it.first.startsWith(prefix) }.second
        private fun stops(vararg names: String) = names.map { name -> railways.stations.first { it.id == "tra_sched|$name" } }
        val mainStops = stops("七堵", "八堵", "暖暖", "四腳亭", "瑞芳", "猴硐", "三貂嶺", "牡丹")
        val trunkStops = stops("八堵", "三坑", "基隆")
        val pingxiStops = stops("大華", "十分", "望古", "嶺腳", "平溪", "菁桐")
        val shenaoStops = stops("海科館", "八斗子")
        val mainLoops = setOf("七堵", "四腳亭", "瑞芳", "猴硐", "三貂嶺", "牡丹")
        val trunkLoops = setOf("三坑")
        val pingxiLoops = setOf("十分")
        val pingxiRuns = railways.pingxiRuns
        val main: WorldPath
        val trunk: WorldPath
        val pingxi: WorldPath
        val shenao: WorldPath
        val trunkJunction: Double

        init {
            val north = line("縱貫線北段")
            val yilan = line("宜蘭線")
            val p = line("平溪線")
            val s = line("深澳線")
            val badu = north.project(mainStops[1].point)
            val parting = north.point(badu + baduJunction)
            val west = north.points(badu + baduJunction, north.project(mainStops.first().point) + runOn).reversed()
            val east = yilan.points(yilan.project(mainStops.last().point) - runOn, yilan.length).reversed()
            main = railways.smoothed(west + east)
            trunkJunction = main.project(parting)
            trunk = railways.smoothed(listOf(main.point(trunkJunction)) + north.points(0.0, badu + 150 * metre).reversed())
            val start = main.point(main.project(mainStops[6].point) + loopReach)
            pingxi = railways.smoothed(listOf(start) + p.points(p.project(start) + 230 * metre, p.length).drop(1))
            val beside = main.point(main.project(mainStops[4].point) - loopReach)
            shenao = railways.smoothed(listOf(beside) + s.points(s.project(beside) + 120 * metre, s.length).drop(1))
        }
        fun carried(path: WorldPath) = railways.stretches(path, "tra_sched")
        val groundPoints get() = buildList {
            val step = 32 * metre
            val reach = 16 * metre
            for (path in listOf(main, trunk, pingxi, shenao)) for (i in 0..(path.length / step).toInt()) {
                val p = path.point(i * step)
                for (dx in listOf(-reach, reach)) for (dy in listOf(-reach, reach)) add(Point(p.x + dx, p.y + dy).plan())
            }
        }
    }

    fun trackRise(
        path: WorldPath, ground: (Point) -> Double, water: (Point) -> Boolean, levels: List<Level>,
        grade: Double = rulingGrade, carried: List<Carried> = emptyList(), slack: List<Double> = this.slack,
        sunk: Boolean = false, smooth: Boolean = false, taut: Boolean = false,
        held: List<ClosedFloatingPointRange<Double>> = emptyList(), gentler: List<Gentler> = emptyList(),
    ): TrackRise? {
        val d = samples(path.length, levels)
        val points = d.map(path::point)
        return trackRise(Asked(d, points.map(ground), points.map(water), levels, grade, carried, slack,
            sunk, smooth, taut, held, gentler))
    }

    data class Junction(val host: Int, val at: Double)
    data class Node(val point: Position, val direction: Point)
    data class PlanRequest(
        val path: WorldPath, val forced: List<Double>, val avoiding: List<ClosedFloatingPointRange<Double>>,
        val close: List<ClosedFloatingPointRange<Double>>, val start: Node?, val end: Node?, val rise: TrackRise,
        val looseUntil: Double = 0.0, val closeLongestEdge: Double? = null,
        val shortBridges: List<ClosedFloatingPointRange<Double>> = emptyList(), val structure: String = "automatic",
    )
    interface TrackPlan {
        val path: WorldPath
        val distances: List<Double>
        val heights: List<Long>
        val edgeCount: Int
        fun node(at: Double): Node
    }
    interface Planner {
        val mapped: Boolean
        fun groundHeight(point: Position): Long
        fun isWater(point: Position): Boolean
        fun shortBridges(carried: List<Carried>, length: Double, forced: List<Double>,
            keepOut: List<ClosedFloatingPointRange<Double>>, rise: TrackRise): List<ClosedFloatingPointRange<Double>>
        fun plan(request: PlanRequest): TrackPlan
    }
    data class Piece(val plan: TrackPlan, val start: Junction?, val end: Junction?)
    data class Platform(val stop: Stop, val piece: Int, val zone: ClosedFloatingPointRange<Double>)
    data class Start(val piece: Int, val zone: ClosedFloatingPointRange<Double>, val forward: Boolean = true)
    data class LineRun(val from: Int, val to: Int, val times: List<Pair<Long, Long>>, val days: Int)
    data class Service(
        val names: Pair<String, String>, val stops: List<String>, val starts: List<Start>,
        val platforms: Map<String, Int> = emptyMap(), val runs: List<LineRun> = emptyList(),
    )

    class GroundLayout(val routes: GroundRoutes, private val world: Planner) {
        private val levels = mutableMapOf<String, Double>()
        private val loops = mutableMapOf<String, Start>()
        private val second = mutableMapOf<String, Start>()
        private val starts = mutableMapOf<Pair<String, Int>, Start>()
        private val laid = mutableListOf<Piece>()
        private val placed = mutableListOf<Platform>()
        val pieces: List<Piece> get() = laid
        val platforms: List<Platform> get() = placed
        val services: List<Service>

        private fun ground(p: Point) = world.groundHeight(p.plan()).toDouble()
        private fun water(p: Point) = world.mapped && world.isWater(p.plan())
        private fun zone(path: WorldPath, stop: Stop? = null): ClosedFloatingPointRange<Double> {
            val half = platformLength / 2.0
            val room = half + platformMargin
            val middle = if (stop == null) path.length / 2 else min(max(path.project(stop.point), room), path.length - room)
            return middle - half..middle + half
        }

        private fun lay(
            path: WorldPath, stops: List<Stop>, loopNames: Set<String>, secondLoops: Set<String> = emptySet(),
            junctions: List<Double> = emptyList(), host: Junction? = null, looseUntil: Double = 0.0,
            close: List<ClosedFloatingPointRange<Double>> = emptyList(),
            spans: Map<String, ClosedFloatingPointRange<Double>> = emptyMap(),
        ): Int {
            val zones = stops.map { zone(path, it) }
            val forced = (listOf(0.0, path.length) + junctions).toMutableList()
            val ends = mutableListOf<Pair<Stop, ClosedFloatingPointRange<Double>>>()
            val flat = stops.mapIndexed { i, stop ->
                val at = path.project(stop.point)
                val span = if (stop.name in loopNames) {
                    (at - loopReach..at + loopReach).also { ends.add(stop to it) }
                } else spans[stop.id] ?: (zones[i].start - platformMargin..zones[i].endInclusive + platformMargin)
                forced.addAll(listOf(span.start, span.endInclusive))
                levels[stop.id]?.let { Level(span, it) } ?: ground(path.point(at)).let {
                    Level(span, it - stationReach, it + stationReach)
                }
            }.toMutableList()
            val start = host?.let {
                val plan = laid[it.host].plan
                val node = plan.node(it.at)
                val index = plan.distances.indexOfFirst { d -> abs(d - it.at) < 1 }
                check(index >= 0) { "A junction is not a node" }
                flat.add(Level(0.0..0.0, plan.heights[index].toDouble()))
                val ahead = path.point(min(path.length, 50 * metre))
                val dir = node.direction
                if ((ahead.x - node.point.x) * dir.x + (ahead.y - node.point.y) * dir.y >= 0) node
                else node.copy(direction = Point(-dir.x, -dir.y))
            }
            val carried = routes.carried(path)
            val rise = checkNotNull(trackRise(path, ::ground, ::water, flat, carried = carried))
            val bridges = world.shortBridges(carried, path.length, forced, zones, rise)
            forced.addAll(bridges.flatMap { listOf(it.start, it.endInclusive) })
            for ((i, stop) in stops.withIndex()) if (stop.id !in levels) {
                levels[stop.id] = rise.node(flat[i].range.start).toDouble()
            }
            val plan = world.plan(PlanRequest(path, forced, zones, close + ends.map { it.second }, start, null, rise,
                looseUntil, besideLongestEdge, bridges))
            val index = laid.size
            laid.add(Piece(plan, host, null))
            for ((stop, zone) in stops.zip(zones)) {
                placed.add(Platform(stop, index, zone))
                starts[stop.id to index] = Start(index, zone)
            }
            for (offset in listOf(groundLoopOffset, -groundLoopOffset)) for ((stop, span) in ends) {
                if (offset < 0 && stop.name !in secondLoops) continue
                val a = span.start
                val b = span.endInclusive
                val loop = path.offset(a, b, offset, loopRamp)
                val level = Level(0.0..loop.length, rise.node(a).toDouble())
                val loopRise = checkNotNull(trackRise(loop, ::ground, ::water, listOf(level)))
                val zone = zone(loop)
                val request = PlanRequest(loop, listOf(0.0, loop.length), listOf(zone), listOf(level.range),
                    plan.node(a), plan.node(b), loopRise)
                laid.add(Piece(world.plan(request), Junction(index, a), Junction(index, b)))
                placed.add(Platform(stop, laid.lastIndex, zone))
                (if (offset > 0) loops else second)[stop.id] = Start(laid.lastIndex, zone)
            }
            return index
        }

        init {
            val r = routes
            val badu = r.mainStops[1]
            val sandiaoling = r.main.project(r.mainStops[6].point) + loopReach
            val ruifang = r.main.project(r.mainStops[4].point) - loopReach
            val real = r.pingxiRuns
            val main = lay(r.main, r.mainStops, r.mainLoops, if (real == null) emptySet() else setOf("瑞芳"),
                listOf(r.trunkJunction, sandiaoling, ruifang),
                close = listOf(ruifang - besideReach..ruifang, sandiaoling..sandiaoling + partingReach),
                spans = mapOf(badu.id to (r.trunkJunction..zone(r.main, badu).endInclusive + platformMargin)))
            val trunk = lay(r.trunk, r.trunkStops, r.trunkLoops, host = Junction(main, r.trunkJunction),
                looseUntil = 120 * metre, spans = mapOf(badu.id to (0.0..zone(r.trunk, badu).endInclusive + platformMargin)))
            val pingxi = lay(r.pingxi, r.pingxiStops, r.pingxiLoops, host = Junction(main, sandiaoling),
                looseUntil = 260 * metre, close = listOf(0.0..partingReach))
            val shenao = lay(r.shenao, r.shenaoStops, emptySet(), host = Junction(main, ruifang),
                looseUntil = 300 * metre, close = listOf(0.0..besideReach))
            val ids = r.mainStops.map { it.id }
            val hub = ids[4]
            val mudan = ids[7]
            val yilanStarts = listOf(starts.getValue(mudan to main).copy(forward = false)) +
                if (real == null) listOf(loops.getValue(mudan).copy(forward = false)) else emptyList()
            val yilan = Service("Yilan Line" to "宜蘭線", ids.reversed(), yilanStarts)
            val names = "Pingxi Line" to "平溪線"
            services = buildList {
                if (real != null) {
                    val everyStop = r.mainStops + r.pingxiStops + r.shenaoStops
                    fun id(name: String) = everyStop.first { it.name == name }.id
                    val overnight = real.overnight.toSortedMap().flatMap { (name, count) ->
                        val stop = id(name)
                        val start = second[stop] ?: loops[stop] ?: starts[stop to pingxi] ?: starts.getValue(stop to shenao)
                        List(count) { start }
                    }
                    val runs = real.runs.map { run ->
                        fun at(call: Call) = real.stops.indexOf(call.station).also { check(it >= 0) }
                        LineRun(at(run.calls.first()), at(run.calls.last()), run.calls.map { it.arrival to it.departure },
                            run.days.fold(0) { mask, day -> mask or (1 shl day) })
                    }
                    add(Service(names, real.stops.map(::id), overnight,
                        second[hub]?.let { mapOf(hub to it.piece) }.orEmpty(), runs))
                    add(yilan)
                } else {
                    add(Service(names, ids.slice(4..6) + r.pingxiStops.map { it.id },
                        listOf(starts.getValue(hub to main), loops.getValue(hub))))
                    add(yilan)
                    add(Service("Shenao Line" to "深澳線", r.shenaoStops.reversed().map { it.id } + hub,
                        listOf(starts.getValue(r.shenaoStops[1].id to shenao).copy(forward = false))))
                }
                add(Service("Western Trunk Line" to "縱貫線", listOf(ids.first()) + r.trunkStops.map { it.id },
                    listOf(starts.getValue(ids.first() to main)), mapOf(badu.id to trunk)))
            }
        }

        fun cost(inWorld: GameWorld): Long {
            val prices = inWorld.costs
            var total = platforms.map { it.stop.id }.toSet().size * prices.station
            total += services.sumOf { it.starts.size } * (prices.train + (cars - 1) * prices.car)
            for (piece in pieces) {
                val plan = piece.plan
                for (i in 0 until plan.edgeCount) total += inWorld.trackEdgePrice(plan, i)
            }
            return total
        }

        fun build(game: GameWorld) {
            val tracks = mutableListOf<Track>()
            fun node(junction: Junction?) = junction?.let { tracks[it.host].node(it.at) }
            for (piece in pieces) tracks.add(game.buildTrack(piece.plan, node(piece.start), node(piece.end), piece.end != null))
            val ids = mutableMapOf<String, Long>()
            for ((stop, piece, zone) in platforms) {
                val id = ids.getOrPut(stop.id) {
                    val middle = pieces[piece].plan.path.point((zone.start + zone.endInclusive) / 2)
                    game.buildStation(stop, middle.plan())
                }
                val (edge, offset) = tracks[piece].edge(zone.start)
                game.addPlatform(id, edge, offset, offset + platformLength)
            }
            for (stop in platforms.map { it.stop }.distinctBy { it.id }) {
                game.ridership(stop.name)?.let { game.setDemand(ids.getValue(stop.id), it) }
            }
            for (service in services) {
                val name = game.text(service.names.first, service.names.second)
                val line = game.createLine(name, service.stops.map(ids::getValue))
                val preferences = mutableListOf<Preference>()
                for ((to, station) in service.stops.withIndex()) {
                    val piece = service.platforms[station] ?: continue
                    val platform = game.platforms(ids.getValue(station)).firstOrNull { it.edge in tracks[piece].edges } ?: continue
                    for (from in listOf(to - 1, to + 1)) if (from in service.stops.indices)
                        preferences.add(Preference(from, to, platform))
                }
                if (preferences.isNotEmpty()) game.setPreferences(line, preferences)
                if (service.runs.isNotEmpty()) game.setRuns(line, service.runs)
                game.setServiceWindow(line, serviceHours)
                val count = service.starts.size
                game.setTrainsInService(line, count, count, count)
                for ((n, start) in service.starts.withIndex()) {
                    val train = game.purchaseTrain(game.text("$name Train ${n + 1}", "${name}列車 ${n + 1}"))
                    game.setCars(train, cars)
                    val (edge, at) = tracks[start.piece].edge(start.zone.start)
                    val length = game.edgeLength(edge) ?: 0L
                    val offset = if (start.forward) at + platformLength else length - at
                    game.placeTrain(train, edge, start.forward, offset)
                    game.setContinuation(train, emptyList(), offset)
                    game.setMovementRate(train, 512)
                    game.assignTrain(train, line)
                }
            }
        }
    }

    data class Costs(val station: Long, val train: Long, val car: Long)
    data class Demand(val kind: String, val trips: Long)
    data class BuiltPlatform(val edge: Long, val from: Long, val to: Long)
    data class Preference(val from: Int, val to: Int, val platform: BuiltPlatform)
    interface Track {
        val edges: List<Long>
        fun node(at: Double): Long
        fun edge(at: Double): Pair<Long, Long>
    }
    interface GameWorld : Planner {
        val costs: Costs
        // Uses the plan's adjacent coordinates, curve and resolved edge structure.
        fun trackEdgePrice(plan: TrackPlan, index: Int): Long
        fun buildTrack(plan: TrackPlan, start: Long?, end: Long?, together: Boolean): Track
        fun buildStation(stop: Stop, at: Position): Long
        fun addPlatform(station: Long, edge: Long, from: Long, to: Long)
        fun ridership(name: String): Demand?
        fun setDemand(station: Long, demand: Demand)
        fun text(english: String, chinese: String): String
        fun createLine(name: String, stops: List<Long>): Long
        fun platforms(station: Long): List<BuiltPlatform>
        fun setPreferences(line: Long, preferences: List<Preference>)
        fun setRuns(line: Long, runs: List<LineRun>)
        fun setServiceWindow(line: Long, hours: Pair<Int, Int>)
        fun setTrainsInService(line: Long, peak: Int, offPeak: Int, low: Int)
        fun purchaseTrain(name: String): Long
        fun setCars(train: Long, cars: Int)
        fun edgeLength(edge: Long): Long?
        fun placeTrain(train: Long, edge: Long, forward: Boolean, offset: Long)
        fun setContinuation(train: Long, along: List<Long>, stoppingAt: Long)
        fun setMovementRate(train: Long, rate: Int)
        fun assignTrain(train: Long, line: Long)
        fun setOption(option: Option, enabled: Boolean)
        fun setMapAttractions()
        fun setRealTransfers(enabled: Boolean)
        fun setCityRequests(seed: Long?)
        fun mapGround()
    }
    enum class Option {
        landDemand, distanceDemand, outsideConnections, doorCrowding, rollingStockEconomics,
        flexDispatch, keepLeft, realisticOperation, blockSections, curveSpeedLimits, realCarLengths, tidalDemand,
    }

    /** The factory binds language, anchor, land, water, steep cells and the optional height grid. */
    interface Factory<Block> {
        val startingBalance: Long
        val hasHeights: Boolean
        fun makeFlat(): GameWorld
        fun newGame(balance: Long): GameWorld
        fun missingGround(world: GameWorld, points: List<Position>): List<Block>
        fun sortedBlocks(world: GameWorld): List<Block>
        fun setGround(world: GameWorld, blocks: List<Block>)
    }
    fun openSightsAndTransfers(world: GameWorld) {
        world.setMapAttractions()
        world.setRealTransfers(true)
    }
    fun <Block> make(factory: Factory<Block>, railways: Railways): GameWorld {
        if (!factory.hasHeights) return factory.makeFlat().also(::openSightsAndTransfers)
        val routes = GroundRoutes(railways)
        fun world(balance: Long, blocks: List<Block>): GameWorld {
            val w = factory.newGame(balance)
            for (option in Option.entries) w.setOption(option, false)
            openSightsAndTransfers(w)
            w.setCityRequests(null)
            w.mapGround()
            if (blocks.isNotEmpty()) factory.setGround(w, blocks)
            return w
        }
        val planned = world(factory.startingBalance, emptyList())
        factory.setGround(planned, factory.missingGround(planned, routes.groundPoints))
        val layout = GroundLayout(routes, planned)
        val game = world(factory.startingBalance + layout.cost(planned), factory.sortedBlocks(planned))
        layout.build(game)
        return game
    }
}
