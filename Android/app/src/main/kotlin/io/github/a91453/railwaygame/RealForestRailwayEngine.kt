package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.DailySchedule
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationStation
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainPerformance
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.swiftMax
import io.github.a91453.railwaygame.RealTrainMotionEngine.swiftMin

/**
 * Exact port of `RealForestRailway.swift` (decision 2463): the Alishan Forest Railway's own trains
 * before the player buys it, on its lines as the trains run them, with their three dead ends and the
 * main line on to Alishan.
 */
internal object RealForestRailwayEngine {
    const val SYSTEM = "afr"
    const val MAIN_LINE = "AFR_MAIN"
    const val SHENMU_LINE = "AFR_SHENMU"
    const val ZHAOPING_LINE = "AFR_ZHAOPING"
    const val CHIAYI = "嘉義"
    const val ALISHAN = "阿里山"
    const val ZHAOPING = "沼平"
    val TURNBACKS = listOf("第一分道", "第二分道", "神木")
    const val MAIN_NAME = "阿里山林鐵本線"
    val CHIAYI_END = Coordinate(latitude = 23.4805, longitude = 120.442224)
    const val HALF_TRAIN = 0.038
    const val JOIN_REACH = 0.06
    const val CORNER_REACH = 0.1
    const val CLEAR_SECONDS = 60
    val FIRST_LEG = mapOf(SHENMU_LINE to 3, ZHAOPING_LINE to 4)

    /**
     * The lines sold as one (`RealBranchLine.zigzags`): the forest railway, laid along its main line
     * and the Shenmu Line.
     */
    val SOLD_ALONG = mapOf("afr:AFR_ALISHAN" to listOf(MAIN_LINE, SHENMU_LINE))

    /** `RealTrainTraffic.realLines(ofBought:)`. */
    fun realLines(bought: Set<String>): Set<String> = bought + bought.flatMap { id ->
        SOLD_ALONG[id].orEmpty().map { "${id.substringBefore(':')}:$it" }
    }

    // region The lines as the trains run them

    private class Tail(val into: List<Coordinate>, val out: List<Coordinate>)

    fun runningLines(lines: List<OperationLine>): List<OperationLine> {
        fun shape(id: String): List<Coordinate>? = lines.firstOrNull { it.id == id }?.shape?.takeIf { it.size >= 2 }
        val main = lines.firstOrNull { it.id == MAIN_LINE } ?: return lines
        val drawn = RealLineShape.of(main.shape) ?: return lines
        val start = drawn.points.indices.takeWhile { drawn.cumulativeKm[it] < 1.0 }
            .minByOrNull { RealLineShape.haversineKm(drawn.points[it], CHIAYI_END) } ?: return lines
        val shenmuShape = shape(SHENMU_LINE) ?: return lines
        val zhaopingShape = shape(ZHAOPING_LINE) ?: return lines
        val stub = shape("AFR_YARD_$ALISHAN") ?: return lines
        val first = corner(TURNBACKS[0], main, drawn) ?: return lines
        val second = corner(TURNBACKS[1], main, drawn) ?: return lines
        if (start + 1 >= first || first >= second) return lines
        val last = drawn.points.size - 1
        val junctions = listOf(drawn.points[first], drawn.points[second], drawn.points[last])
        val tails = TURNBACKS.zip(junctions).map { (name, junction) ->
            val into = shape("AFR_YARD_$name") ?: return lines
            val out = shape("AFR_YARD_${name}_2") ?: return lines
            Tail(oriented(into, junction), oriented(out, junction).reversed())
        }
        val platform = oriented(stub, shenmuShape.last())

        val toAlishan = joined(joined(tails[2].out, shenmuShape), platform)
        val legs = listOf(
            joined(listOf(CHIAYI_END) + drawn.points.subList(start + 1, first + 1), tails[0].into),
            joined(joined(tails[0].out, drawn.points.subList(first, second + 1)), tails[1].into),
            joined(joined(tails[1].out, drawn.points.subList(second, last + 1)), tails[2].into),
            toAlishan,
        )
        val points = ArrayList<Coordinate>()
        val ends = ArrayList<Int>()
        for (leg in legs) {
            points += if (points.isEmpty()) leg else leg.drop(1)
            ends += points.size - 1
        }
        val whole = RealLineShape.of(points) ?: return lines
        val turns = ends.dropLast(1).map { whole.cumulativeKm[it] }
        fun shift(from: Int, to: Int): Double {
            val middle = (from + to) / 2
            val at = points.indexOf(drawn.points[middle])
            return if (at < 0) 0.0 else whole.cumulativeKm[at] - drawn.cumulativeKm[middle]
        }
        val shifts = listOf(shift(start + 1, first), shift(first, second), shift(second, last))
        val corners = listOf(drawn.cumulativeKm[first], drawn.cumulativeKm[second])
        val stations = main.stations.map { station ->
            val turn = TURNBACKS.indexOf(station.name)
            if (turn >= 0) return@map station.copy(distanceKm = turns[turn])
            if (station.name == CHIAYI) return@map station.copy(distanceKm = 0.0)
            val km = station.distanceKm ?: 0.0
            station.copy(distanceKm = km + shifts[corners.count { it < km }])
        }.toMutableList()
        lines.firstOrNull { it.id == SHENMU_LINE }?.stations?.firstOrNull { it.name == ALISHAN }
            ?.let { stations += it.copy(distanceKm = whole.lengthKm) }

        return lines.map { line ->
            when (line.id) {
                MAIN_LINE -> line.copy(name = line.name.replace("本線", MAIN_NAME), stations = stations, shape = points, turnsBackAt = turns)
                SHENMU_LINE -> {
                    val along = RealLineShape.of(toAlishan) ?: return@map line
                    line.copy(stations = line.stations.map { it.copy(distanceKm = if (it.name == ALISHAN) along.lengthKm else 0.0) }, shape = toAlishan)
                }
                ZHAOPING_LINE -> {
                    val way = joined(platform.reversed(), zhaopingShape)
                    val along = RealLineShape.of(way) ?: return@map line
                    val own = RealLineShape.of(zhaopingShape) ?: return@map line
                    val same = way.indexOf(zhaopingShape[zhaopingShape.size / 2])
                    if (same < 0) return@map line
                    val moved = along.cumulativeKm[same] - own.cumulativeKm[zhaopingShape.size / 2]
                    fun place(station: OperationStation): Double = when (station.name) {
                        ALISHAN -> 0.0
                        ZHAOPING -> along.lengthKm
                        else -> (station.distanceKm ?: 0.0) + moved
                    }
                    line.copy(stations = line.stations.map { it.copy(distanceKm = place(it)) }, shape = way)
                }
                else -> line
            }
        }
    }

    private fun corner(name: String, line: OperationLine, drawn: RealLineShape): Int? {
        val km = line.stations.firstOrNull { it.name == name }?.distanceKm ?: return null
        var best: Int? = null
        var sharpest = Double.NEGATIVE_INFINITY
        for (index in 1 until drawn.points.size - 1) {
            if (StrictMath.abs(drawn.cumulativeKm[index] - km) > CORNER_REACH) continue
            val turn = turn(drawn.points[index - 1], drawn.points[index], drawn.points[index + 1])
            if (turn > sharpest) {
                sharpest = turn
                best = index
            }
        }
        return best
    }

    private fun oriented(points: List<Coordinate>, junction: Coordinate): List<Coordinate> =
        if (RealLineShape.haversineKm(points.first(), junction) <= RealLineShape.haversineKm(points.last(), junction)) points else points.reversed()

    fun turn(a: Coordinate, b: Coordinate, c: Coordinate): Double {
        val east = StrictMath.cos(b.latitude * Math.PI / 180.0)
        val ux = (b.longitude - a.longitude) * east
        val uy = b.latitude - a.latitude
        val vx = (c.longitude - b.longitude) * east
        val vy = c.latitude - b.latitude
        if ((ux == 0.0 && uy == 0.0) || (vx == 0.0 && vy == 0.0)) return 0.0
        return StrictMath.abs(StrictMath.atan2(ux * vy - uy * vx, ux * vx + uy * vy)) * 180.0 / Math.PI
    }

    fun joined(a: List<Coordinate>, b: List<Coordinate>): List<Coordinate> {
        var best = Double.POSITIVE_INFINITY
        var bestI = -1
        var bestJ = -1
        var cutA = 0.0
        var i = a.size - 1
        while (i >= 1 && cutA <= JOIN_REACH) {
            var cutB = 0.0
            var j = 0
            while (j <= b.size - 2 && cutB <= JOIN_REACH) {
                if (a[i] != b[j]) {
                    val cost = swiftMax(turn(a[i - 1], a[i], b[j]), turn(a[i], b[j], b[j + 1])) + (cutA + cutB) * 1_000.0
                    if (cost < best) {
                        best = cost
                        bestI = i
                        bestJ = j
                    }
                }
                cutB += RealLineShape.haversineKm(b[j], b[j + 1])
                j += 1
            }
            cutA += RealLineShape.haversineKm(a[i - 1], a[i])
            i -= 1
        }
        if (bestI < 0) return a + b
        return a.subList(0, bestI + 1) + b.subList(bestJ, b.size)
    }

    // endregion

    // region The trains

    fun trains(line: OperationLine, among: List<OperationLine>, trains: List<DailySchedule.Train>): List<DailySchedule.Train> {
        val names = LinkedHashMap<String, Set<String>>()
        for (each in among) names.putIfAbsent(each.id, each.stations.mapTo(LinkedHashSet()) { it.name })
        return trains.filter { train ->
            train.stops.size >= 2 &&
                among.filter { each -> train.stops.all { it.name in names.getValue(each.id) } }.minByOrNull { it.stations.size }?.id == line.id
        }
    }

    fun runs(
        trains: List<DailySchedule.Train>,
        among: List<DailySchedule.Train>,
        line: OperationLine,
        stationKm: List<Double>,
        lengthKm: Double,
    ): RealTrainTraffic.Runs? {
        val kmByName = LinkedHashMap<String, Double>()
        for ((station, km) in line.stations.zip(stationKm)) kmByName.putIfAbsent(station.name, km)
        val made = trains.mapNotNull { train -> run(train, among, line, kmByName, lengthKm)?.let { Triple(train.number, it, train.number as String?) } }
        return if (made.isEmpty()) null else RealTrainTraffic.Runs.keyedNamed(made)
    }

    private fun run(
        train: DailySchedule.Train,
        among: List<DailySchedule.Train>,
        line: OperationLine,
        kmByName: Map<String, Double>,
        lengthKm: Double,
    ): RealTrainRun? {
        val places = train.stops.mapNotNull { kmByName[it.name] }
        if (places.size != train.stops.size || places.isEmpty() || places.first() == places.last()) return null
        val passing = turnbackTimes(train, places, line.turnsBackAt, passingTimes(train, among))
        val way = if (places.last() > places.first()) 1.0 else -1.0
        val stops = ArrayList<RealTrainRun.Stop>()
        for ((index, stop) in train.stops.withIndex()) {
            val isEnd = index == 0 || index == train.stops.size - 1
            val turns = !isEnd && places[index] in line.turnsBackAt
            if (!stop.stops && !isEnd && !turns && passing[index] == null) continue
            val arrival = passing[index] ?: stop.arrivalSecond
            val departure = passing[index] ?: stop.departureSecond
            if (turns) {
                stops += RealTrainRun.Stop(places[index] - way * HALF_TRAIN, arrival, departure)
                stops += RealTrainRun.Stop(places[index] + way * HALF_TRAIN, departure, departure)
            } else {
                stops += RealTrainRun.Stop(swiftMin(swiftMax(places[index], HALF_TRAIN), lengthKm - HALF_TRAIN), arrival, departure)
            }
        }
        val last = train.stops.last()
        val before = train.stops[train.stops.size - 2].name
        val next = among.mapNotNull { other ->
            val first = other.stops.firstOrNull()
            if (other.number == train.number || first == null || other.stops.size < 2 || first.name != last.name || other.stops[1].name != before ||
                first.arrivalSecond < last.arrivalSecond || first.arrivalSecond > last.departureSecond
            ) null else first.arrivalSecond
        }.minOrNull()
        if (next != null) {
            val end = stops.removeAt(stops.size - 1)
            stops += RealTrainRun.Stop(end.km, end.arrival, next)
        }
        return RealTrainRun.of(stops, RealTrainPerformance.FOREST, yieldsAtEnd = next != null)
    }

    fun passingTimes(train: DailySchedule.Train, among: List<DailySchedule.Train>): Map<Int, Int> {
        val times = LinkedHashMap<Int, Int>()
        val stops = train.stops
        if (stops.size <= 2) return times
        for (other in among) {
            if (other.number == train.number) continue
            for (index in 1 until stops.size - 1) {
                if (stops[index].stops) continue
                val at = other.stops.indexOfFirst { it.name == stops[index].name }
                if (at <= 0) continue
                val wait = other.stops[at]
                val before = stops[index - 1]
                val after = stops[index + 1]
                if (wait.departureSecond <= wait.arrivalSecond || other.stops[at - 1].name != after.name) continue
                if (at < other.stops.size - 1) {
                    if (other.stops[at + 1].name != before.name || wait.arrivalSecond <= before.departureSecond ||
                        wait.departureSecond >= after.arrivalSecond
                    ) continue
                    times[index] = (wait.arrivalSecond + wait.departureSecond) / 2
                } else if (stops[index].arrivalSecond >= wait.arrivalSecond - CLEAR_SECONDS &&
                    stops[index].arrivalSecond <= wait.departureSecond + CLEAR_SECONDS &&
                    wait.departureSecond + CLEAR_SECONDS < after.arrivalSecond
                ) {
                    times[index] = maxOf(times[index] ?: 0, wait.departureSecond + CLEAR_SECONDS)
                }
            }
        }
        return times
    }

    fun turnbackTimes(train: DailySchedule.Train, places: List<Double>, turnsBackAt: List<Double>, passing: Map<Int, Int>): Map<Int, Int> {
        val times = LinkedHashMap(passing)
        val performance = RealTrainPerformance.FOREST
        val stops = train.stops
        val lost = (1.0 / performance.acceleration + 1.0 / performance.braking) / 2.0
        fun isFree(index: Int) = index > 0 && index < stops.size - 1 && passing[index] == null && !stops[index].stops && places[index] in turnsBackAt
        fun isKept(index: Int) = index == 0 || index == stops.size - 1 || stops[index].stops || passing[index] != null
        var before = 0
        for (after in 1 until stops.size) {
            if (!isKept(after)) continue
            val from = before
            before = after
            val free = (from + 1 until after).filter(::isFree)
            if (free.isEmpty()) continue
            val marks = listOf(from) + free + after
            val start = passing[from] ?: stops[from].departureSecond
            val end = passing[after] ?: stops[after].arrivalSecond
            val seconds = listOf(start) + free.map { stops[it].arrivalSecond } + end
            val lengths = marks.zipWithNext { a, b -> StrictMath.abs(places[b] - places[a]) * 3_600.0 }
            val isShort = lengths.indices.any { leg ->
                val speed = swiftMin(performance.topSpeed, Math.sqrt(lengths[leg] / lost))
                speed > 0.0 && (seconds[leg + 1] - seconds[leg]).toDouble() < lengths[leg] / speed + lost * speed
            }
            if (!isShort) continue
            val whole = lengths.fold(0.0) { sum, length -> sum + length }
            val time = (end - start).toDouble()
            val each = lengths.size.toDouble() * lost
            val root = time * time - 4.0 * each * whole
            if (!(root > 0.0)) continue
            val speed = (time - Math.sqrt(root)) / (2.0 * each)
            var passed = start.toDouble()
            for ((leg, index) in free.withIndex()) {
                passed += lengths[leg] / speed + lost * speed
                times[index] = Math.round(passed).toInt()
            }
        }
        return times
    }

    // endregion

    /** `isPushed(line:km:way:)`, with `Map3DPushPull.locomotiveLeads(leg:up:)`'s rule. */
    fun isPushed(line: OperationLine, km: Double, way: Double): Boolean {
        val leg = (FIRST_LEG[line.id] ?: 0) + line.turnsBackAt.count { it <= km }
        val leads = (leg % 2 == 1) == (way >= 0.0)
        return !leads
    }

    /** `Map3DRealTrains.Course`: a dispatched path measured from one end to the other, going up the line. */
    class Course private constructor(private val pieces: List<Piece>, private val length: Double) {
        private class Piece(val track: Int, val from: Float, val to: Float, val start: Double, val end: Double)

        /** Where on which track [share] of the way up is. */
        fun place(share: Double): Pair<Int, Float> {
            val along = swiftMin(swiftMax(share, 0.0), 1.0) * length
            var low = 0
            var high = pieces.size - 1
            while (low < high) {
                val middle = (low + high) / 2
                if (pieces[middle].end < along) low = middle + 1 else high = middle
            }
            val piece = pieces[low]
            return piece.track to piece.from + (piece.to - piece.from) * ((along - piece.start) / (piece.end - piece.start)).toFloat()
        }

        companion object {
            fun of(runs: List<Map3DRealTrainsEngine.DispatchRun>, tracks: List<Map3DRealTrainsEngine.RailTrackEntry>, up: Boolean): Course? {
                val pieces = ArrayList<Piece>()
                var length = 0.0
                for (run in if (up) runs else runs.reversed()) {
                    val from = if (up) run.from else run.to
                    val to = if (up) run.to else run.from
                    val points = tracks[run.track].points
                    val step = if (to > from) 1 else -1
                    var at = from
                    while (at != to) {
                        val metres = RealLineShape.haversineKm(points[at], points[at + step]) * 1_000.0
                        if (metres > 0.0) {
                            pieces += Piece(run.track, at.toFloat(), (at + step).toFloat(), length, length + metres)
                            length += metres
                        }
                        at += step
                    }
                }
                return if (length > 0.0) Course(pieces, length) else null
            }
        }
    }
}
