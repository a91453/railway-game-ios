package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.Loop
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry.Path

internal object RealLineAcquisitionStations {
    private const val MARGIN = 16 * METRE
    private const val GAP = 30 * METRE
    val SCISSORS_LENGTH = kotlin.math.sqrt(4 * 160.0 * 5 - 25) * METRE

    data class Scissors(val span: ClosedRange<Double>, val join: Pair<Double, Double>)
    data class Throat(
        val sides: List<Loop>, val deepest: Int, val straight: Boolean, val endsHere: Boolean,
        val station: ClosedRange<Double>? = null, val level: ClosedRange<Double>? = null,
        val forced: List<Double>? = null, val attached: List<Loop>? = null, val attachedLevel: Int? = null, val scissors: Boolean = false,
    )
    val declared = mapOf(
        ("thsr_sched:THSR" to "左營") to Throat(
            listOf(Loop(-5.0 * METRE, 1), Loop(11.0 * METRE, 2), Loop(16.0 * METRE, 3), Loop(27.0 * METRE, 4), Loop(-16.0 * METRE, 2), Loop(-21.0 * METRE, 3)),
            4, true, false, attached = listOf(Loop(11.0 * METRE, 2), Loop(16.0 * METRE, 3), Loop(27.0 * METRE, 4), Loop(-11.0 * METRE, 2, true), Loop(-16.0 * METRE, 3, true)),
            attachedLevel = 1, scissors = true,
        ),
        ("tra:宜蘭線" to "蘇澳") to Throat(
            listOf(Loop(-5.0 * METRE, 1), Loop(11.0 * METRE, 1)),
            1, true, false, attached = listOf(Loop(11.0 * METRE, 1)),
            attachedLevel = 1, scissors = true,
        ),
        ("tra:北迴線" to "蘇澳新") to Throat(
            listOf(Loop(-5.0 * METRE, 1), Loop(6.0 * METRE, 2), Loop(-11.0 * METRE, 2), Loop(12.0 * METRE, 3), Loop(-17.0 * METRE, 3), Loop(18.0 * METRE, 4), Loop(-23.0 * METRE, 4)),
            4, true, false, attached = listOf(Loop(6.0 * METRE, 2), Loop(-6.0 * METRE, 2, true), Loop(12.0 * METRE, 3), Loop(-12.0 * METRE, 3, true), Loop(18.0 * METRE, 4), Loop(-18.0 * METRE, 4, true)),
            attachedLevel = 1, scissors = true,
        ),
        ("krtc:KR" to "岡山車站") to Throat(
            listOf(Loop(-5.0 * METRE, 1)),
            1, true, false, attached = emptyList(),
            attachedLevel = 1, scissors = true,
        ),
        ("ntdlrt:V" to "崁頂") to Throat(
            listOf(Loop(-5.0 * METRE, 1), Loop(6.0 * METRE, 1), Loop(-11.0 * METRE, 2)),
            2, true, false, attached = listOf(Loop(6.0 * METRE, 1), Loop(-6.0 * METRE, 2, true)),
            attachedLevel = 1, scissors = true,
        ),
        ("ntdlrt:VB" to "淡水漁人碼頭") to Throat(
            listOf(Loop(-5.0 * METRE, 1), Loop(6.0 * METRE, 2), Loop(-11.0 * METRE, 2)),
            2, true, false, attached = listOf(Loop(6.0 * METRE, 2), Loop(-6.0 * METRE, 2, true)),
            attachedLevel = 1, scissors = true,
        ),
        ("ntalrt:K" to "十四張") to Throat(
            listOf(Loop(-5.0 * METRE, 1)),
            1, true, true, attached = emptyList(),
            attachedLevel = 1, scissors = true,
        ),
        ("kyushushinkansen:KS" to "博多") to Throat(
            listOf(Loop(11.0 * METRE, 1), Loop(-5.0 * METRE, 1), Loop(-16.0 * METRE, 2), Loop(-21.0 * METRE, 3), Loop(-32.0 * METRE, 4)),
            4, false, false, attached = listOf(Loop(11.0 * METRE, 1), Loop(-11.0 * METRE, 2, true), Loop(-16.0 * METRE, 3, true), Loop(-27.0 * METRE, 4, true)),
            attachedLevel = 1, scissors = false,
        ),
        ("sanyoshinkansen:SYK" to "新大阪") to Throat(
            listOf(Loop(15.0 * METRE, 1), Loop(-5.0 * METRE, 1), Loop(-20.2 * METRE, 2), Loop(-25.2 * METRE, 3), Loop(-40.2 * METRE, 4)),
            4, false, false, attached = listOf(Loop(15.0 * METRE, 1), Loop(-15.2 * METRE, 2, true), Loop(-20.2 * METRE, 3, true), Loop(-35.2 * METRE, 4, true)),
            attachedLevel = 1, scissors = false,
        ),
    )

    /** How many tracks an end of an urban line has room for beside its own (`endStationSides(of:name:loops:layout:).count`). */
    fun mostEndLoops(line: RealBranchLine, name: String): Int {
        declared[line.id to name]?.let { return it.sides.size }
        Engine.realLoops(line.system, line.network, name, true)?.let { return it.size }
        val levels = line.stationLayout.ends(line, name).endLevels
        return if (name in line.islandStations(emptySet())) levels + 2 else 2 * levels
    }

    fun trackLegs(line: RealBranchLine): List<Int> {
        val cuts = when (line.id) {
            "nagasakitram:5" -> listOf("螢茶屋", "大浦海岸通", "石橋")
            "tra:臺東線" -> listOf("臺東", "山里", "東里", "玉里", "三民", "瑞穗", "光復", "壽豐", "花蓮")
            "tra:南迴線" -> listOf("枋寮", "枋野", "大武", "臺東")
            "tra:屏東線" -> listOf("新左營", "潮州", "南州", "林邊", "枋寮")
            else -> return emptyList()
        }
        val reverse = line.stops.firstOrNull() == cuts.last()
        val stops = if (reverse) line.stops.reversed() else line.stops
        if (stops.firstOrNull() != cuts.first() || stops.lastOrNull() != cuts.last()) return emptyList()
        val legs = mutableListOf<Int>()
        for ((i, pair) in cuts.zipWithNext().withIndex()) {
            val count = stops.lastIndexOf(pair.second) - stops.indexOf(pair.first)
            if (count <= 0 || pair.first !in stops) return emptyList()
            repeat(count) { legs += if ((i % 2 == 0) == (line.id != "tra:南迴線")) 2 else 1 }
        }
        if (legs.size != stops.lastIndex) return emptyList()
        return if (reverse) legs.reversed() else legs
    }

    data class Data(
        val point: CatalogWorldVector, val tracks: Int, val tier: Int? = null, val measured: Double? = null,
        val folded: Double? = null, val realEnds: Pair<CatalogWorldVector, CatalogWorldVector>? = null,
        val island: Boolean = false, val interchange: Double? = null, val throat: Throat? = null,
    )
    data class Span(
        val loop: Loop, val range: ClosedRange<Double>, val ramp: Double, val open: Int,
    )
    data class Position(
        val at: Double, val length: Long, val zone: ClosedRange<Double>, val station: ClosedRange<Double>,
        val level: ClosedRange<Double>, val forced: List<Double>, val loops: List<Span>, val second: Boolean,
        val throatJoin: Pair<Double, Double>? = null, val pathLength: Double = 0.0, val scissors: Scissors? = null,
    )
    data class LayoutInput(
        val line: RealBranchLine, val stations: List<Data>, val real: Boolean, val blockSections: Boolean,
        val hasExpresses: Boolean, val joined: Boolean = false, val crossing: Double? = null,
        val legs: List<Int> = emptyList(), val shortOf: Set<Int> = emptySet(), val sanyoAfterTokaido: Boolean = false,
        /**
         * Decision 2386: the station it is laid at without the loops its airport line stands on: that line, bought before
         * it, has platforms and a way out of its own there (iOS `hasNoRoomForAirportLine(_:at:)`).
         */
        val noRoomAt: String? = null,
        /** Decision 2549: the line's four-track stretch, where its fast trains' own pair of tracks is laid. */
        val quad: QuadTrackSpec? = null,
    ) {
        /** Its crossovers at Izumisano are the Airport Line's (decision 2386). */
        val turnsBackBetween get() = line.turnsBackBetween && (line.id != "nankai:NK" || noRoomAt == null)
        private val double = if (legs.isEmpty()) line.isDoubleTrack else legs.any { it >= 2 }
        private val names = line.stops
        private val half = line.platformLength(real) / 2.0
        private val layout = line.stationLayout.holding(half).ends(line)
        private val short = real && line.keepsEndsShort(blockSections)
        private val endsAddMargin = line.straightensItsLoops || line.isTaiwanHighSpeedRail || line.isTRATrunkLine
        private val base = names.map { line.platformLength(real, it) }
        private val target = names.mapIndexed { i, name -> line.platformLength(real, name, stations[i].tier, stations[i].measured) }
        val ramp = if (line.stationLayout == Engine.Layout.streetTram) 40 * METRE else 100 * METRE

        private fun between(i: Int) = double && i > 0 && i < names.lastIndex && i !in shortOf &&
            (legs.isEmpty() || legs[i - 1] >= 2 || legs[i] >= 2)
        private fun endsHere(i: Int) = line.endsAtItsPlatforms(names[i]) ||
            (sanyoAfterTokaido && names[i] == "新大阪") || stations[i].throat?.endsHere == true
        private fun open(i: Int) = when {
            !endsHere(i) -> 0
            i == 0 -> -1
            i == names.lastIndex -> 1
            else -> 0
        }
        private fun longer(i: Int) = (line.id == "hanshin:HS" && names[i] in setOf("尼崎", "大物")) ||
            (line.id == "kyushushinkansen:KS" && names[i] == "博多")

        private fun stationLayout(i: Int, h: Double): Engine.Layout {
            val basic = line.stationLayout
            val needsMargin = longer(i) || (!endsAddMargin && h + MARGIN > basic.loopReach - basic.loopRamp)
            val straight = stations[i].throat?.straight == true
            val extra = (if (needsMargin || straight) MARGIN else 0.0) + when {
                straight -> 25 * METRE
                line.id == "tra:南迴線" -> 15 * METRE
                line.isTRATrunkLine -> 25 * METRE
                else -> 0.0
            }
            val held = basic.holding(h + extra).ends(line, names[i])
            return if (short && i == 0) held.shortened(h) else held
        }

        fun runOnLength(i: Int, crossover: Boolean): Double {
            val h = target[i] / 2.0
            val useHeld = target[i] > base[i] || longer(i) || stations[i].throat != null ||
                line.id in setOf("hanshin:HSN", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK") ||
                line.isTaiwanHighSpeedRail || line.isTRATrunkLine
            val ends = if (useHeld) stationLayout(i, h) else line.stationLayout
            val depth = maxOf(ends.endLevels, stations[i].throat?.deepest ?: 0)
            val past = ends.reach(depth) + 60 * METRE + if (crossover) 160 * METRE else 0.0
            if (endsHere(i)) return h + MARGIN
            if (line.id == "tra:屏東線" && names[i] == "枋寮") return ends.reach(1) + 20 * METRE
            return if (line.runsOnOnlyPastItsLoops) past else maxOf(260 * METRE, past)
        }

        private fun endSides(i: Int, count: Int): List<Loop> {
            val data = stations[i]
            data.throat?.let { return it.sides }
            if (count == 1 && !data.island && data.interchange != null && !line.isUrban && (i == 0 || i == names.lastIndex)) {
                return listOf(Loop(data.interchange * 4.5 * METRE, 1))
            }
            Engine.realLoops(line.system, line.network, names[i], true)?.let { return it }
            if (data.island && (line.isUrban || count <= 2)) {
                return listOf(Loop(11 * METRE, 1)) + (2..layout.endLevels + 2).map {
                    Loop(-(16 * METRE + (it - 2) * layout.loopOffset), if (line.isUrban) it else it - 1)
                }
            }
            return (1..layout.endLevels).flatMap { listOf(Loop(it * layout.loopOffset, it), Loop(-it * layout.loopOffset, it)) }
        }

        fun extent(i: Int): ClosedRange<Double> {
            val data = stations[i]
            if (i == 0 || i == stations.lastIndex) {
                val count = maxOf(0, data.tracks - 1)
                val offsets = endSides(i, count).take(count).map { it.offset } + 0.0
                return offsets.min()..offsets.max()
            }
            QuadTrackSpec.declared(line.id)?.stations?.firstOrNull { it.name == names[i] }?.let { return it.extent }
            val second = if (!between(i)) 0.0 else (if (data.island) 11 else 5) * METRE
            val sides = loops(i).orEmpty()
            val left = second + (sides.filter { it.second }.maxOfOrNull { -it.offset } ?: 0.0)
            return -left..maxOf(0.0, sides.filterNot { it.second }.maxOfOrNull { it.offset } ?: 0.0)
        }

        private fun loops(i: Int): List<Loop>? {
            if (joined && i == 0) return emptyList()
            stations[i].throat?.attached?.let { return it }
            val second = between(i)
            if (second) {
                if (names[i] != noRoomAt) Engine.realLoops(line.system, line.network, names[i], false)?.let { return it }
                if (hasExpresses && names[i] in line.overtakeStations) {
                    return listOf(Loop(layout.loopOffset, 1), Loop(-layout.loopOffset, 1, true))
                }
            }
            val count = stations[i].tracks - if (second) 2 else 1
            if (count <= 0) return emptyList()
            val sides = if (second) listOf(Loop(layout.loopOffset, 1)) else endSides(i, count)
            return if (count <= sides.size) sides.take(count) else null
        }

        fun fold(path: Path): RealLineAcquisitionGeometry.FoldedWay? {
            if (double || joined) return null
            val stops = turningStops().map { i ->
                val count = stations[i].tracks - 1
                val h = target[i] / 2.0
                val level = endSides(i, count).take(maxOf(0, count)).maxOfOrNull { it.level } ?: 1
                stations[i].point to if (count > 0) stationLayout(i, h).reach(level) else h + MARGIN
            }
            return RealLineAcquisitionGeometry.folded(path, stops, layout.loopOffset + 2 * METRE, layout.ramp(1))
        }

        fun turningStops() = names.indices.filter {
            line.id == "jrkyushu:HH" && it in 1 until names.lastIndex && names[it] in setOf("立野", "立野折返線")
        }

        fun positions(path: Path, align: Boolean): List<Position>? {
            val points = stations.map { data ->
                data.folded?.let { Engine.Station(it, 0.0) } ?: path.nearest(data.point).let { Engine.Station(it.along, it.away) }
            }
            if (points.drop(if (joined && line.partsFromItsDrawing) 1 else 0).any { it.away > 150 * METRE } || points.zipWithNext().any { it.first.along >= it.second.along }) return null
            val ends = stations.mapIndexed { i, data ->
                val pair = data.realEnds ?: return@mapIndexed null
                if (!align || (joined && i == 0) || data.folded != null) return@mapIndexed null
                val a = path.nearest(pair.first)
                val b = path.nearest(pair.second)
                if (maxOf(a.away, b.away) > 80 * METRE) null else minOf(a.along, b.along) to maxOf(a.along, b.along)
            }
            if (line.isRing) {
                return Engine.alignedStations(points, ends, half, path.length, half + MARGIN + GAP + METRE, 2 * (half + MARGIN))
                    .map { station ->
                        val at = station.along
                        val span = (at - half - MARGIN)..(at + half + MARGIN)
                        Position(at, line.platformLength(real), (at - half)..(at + half), span, span,
                            listOf(span.start, span.endInclusive), emptyList(), true, pathLength = path.length)
                    }
            }
            val along = Engine.alignedStations(
                points, ends, half, path.length, maxOf(half + MARGIN, layout.reach(maxOf(1, layout.endLevels))),
                2 * (half + MARGIN) + 2 * layout.loopReach,
            ).map { it.along }
            val sides = names.indices.map { loops(it) ?: return null }
            val lengths = if (target.indices.none { target[it] > base[it] }) target else {
                val levels = sides.mapIndexed { i, loops ->
                    if (joined && i == 0) 0 else stations[i].throat?.deepest ?: loops.maxOfOrNull { it.level } ?: 0
                }
                val clearances = (0 until names.lastIndex).map { i ->
                    val needsRamp = double && (i == 0 || i + 1 == names.lastIndex || between(i) != between(i + 1) ||
                        turnsBackBetween || stations[i].island || stations[i + 1].island)
                    2 * GAP + if (needsRamp) ramp else 0.0
                }
                Engine.clampedPlatformLengths(along, path.length, base, target, levels, names.indices.map(::open), joined, clearances, ::stationLayout)
            }
            return names.indices.map { i ->
                val at = along[i]
                val h = lengths[i] / 2.0
                val held = stationLayout(i, h)
                val shift = if (short && i == names.lastIndex) held.lastEndShift(h, line.platformLength(false, names[i]) / 2.0) else 0.0
                val leaving = joined && i == 0
                val zone = if (leaving) at..at else (at + shift - h)..(at + shift + h)
                // Decision 2386: a station's between the ends that end short, at its platforms.
                val endsShort = if (between(i) && names[i] != noRoomAt) Engine.loopsEndShort(line.system, line.network, names[i]) else 0
                val open = if (endsShort != 0) endsShort else open(i)
                val low = if (endsShort < 0) zone.start - MARGIN else if (open < 0) 0.0 else Double.NEGATIVE_INFINITY
                val high = if (endsShort > 0) zone.endInclusive + MARGIN else if (open > 0) path.length else Double.POSITIVE_INFINITY
                val spans = sides[i].map {
                    val reach = held.reach(it.level)
                    Span(it, maxOf(low, at - reach)..minOf(high, at + reach), held.ramp(it.level), open)
                }
                val own = when {
                    spans.isNotEmpty() -> spans.maxBy { it.loop.level }.range
                    leaving -> at..maxOf(at + GAP, (crossing ?: at) + GAP)
                    else -> (zone.start - MARGIN)..(zone.endInclusive + MARGIN)
                }
                val throat = stations[i].throat
                if (throat?.scissors == true && throat.attachedLevel != null && throat.attached != null) {
                    val second = throat.attachedLevel
                    val deepest = throat.attached.maxOfOrNull { it.level }
                    val inward = deepest?.let(held::reach) ?: (h + MARGIN)
                    val outward = if (throat.endsHere) Double.POSITIVE_INFINITY else held.reach(maxOf(deepest ?: 0, second))
                    val sign = if (i == 0) 1 else -1
                    val near = at + sign * inward
                    val clear = near + if (deepest == null) 0.0 else sign * GAP
                    val far = clear + sign * SCISSORS_LENGTH
                    val span = minOf(clear, far)..maxOf(clear, far)
                    val station = if (i == 0) maxOf(0.0, at - outward)..near else near..minOf(path.length, at + outward)
                    val level = minOf(station.start, span.start)..maxOf(station.endInclusive, span.endInclusive)
                    val join = if (throat.endsHere) (if (i == 0) 0.0 else path.length) to 0.0
                        else (at - sign * held.reach(second)) to held.ramp(second)
                    val marks = spans.flatMap { listOf(it.range.start, it.range.endInclusive) } +
                        listOf(station.start, station.endInclusive, span.start, span.endInclusive) + listOfNotNull(join.first.takeUnless { throat.endsHere })
                    return@map Position(at, lengths[i], zone, station, level, marks, spans, true,
                        pathLength = path.length, scissors = Scissors(span, join))
                }
                val forced = spans.flatMap {
                    if (endsShort < 0) listOf(it.range.endInclusive) else if (endsShort > 0) listOf(it.range.start) else listOf(it.range.start, it.range.endInclusive)
                } +
                    (throat?.forced ?: listOf(own.start, own.endInclusive))
                Position(at, lengths[i], zone, throat?.station ?: own, throat?.level ?: own, forced, spans, between(i),
                    throat?.attachedLevel?.let { level ->
                        (at + (if (i == 0) 1 else -1) * held.reach(level)) to held.ramp(level)
                    }, path.length)
            }
        }
    }

    enum class Storey { GROUND, ELEVATED, UNDERGROUND }
    data class HeightData(
        val ground: Double, val shared: Boolean = false, val sharedHeight: Double? = null, val viaductHeight: Double? = null,
        val declaredGround: Boolean = false, val otherElevated: Boolean = false, val storey: Storey? = null,
        val storeyHeight: Double? = null, val landmarkHeight: Double? = null, val joinedHeight: Double? = null,
    )
    data class Height(val low: Double, val high: Double, val staysUnder: Boolean, val followed: Boolean)

    fun heights(
        line: RealBranchLine, along: List<Double>, data: List<HeightData>, carried: List<Engine.Carried>,
        raiseShared: Boolean, following: Set<Int>?, mapped: Boolean, viaducts: Boolean = true,
    ): List<Height> {
        fun sunk(i: Int, before: Double?, after: Double?) = Engine.isSunk(along[i], before, after, carried)
        val strict = along.indices.map {
            (line.system == "keihan" && line.stops[it] == "天滿橋") || sunk(it, along.getOrNull(it - 1), along.getOrNull(it + 1))
        }
        fun under(i: Int) = strict[i] || (data[i].sharedHeight ?: Double.POSITIVE_INFINITY) <= data[i].ground - 12 * METRE
        return along.indices.map { i ->
            val at = along[i]
            val name = line.stops[i]
            val d = data[i]
            val airport = (line.id == "jrwest:S" || line.id == "nankai:NKA") && (name == "臨空城" || name == "關西機場")
            val up = raiseShared && d.shared && d.storey == null && !airport
            val before = along.getOrNull(i - 1)
            val after = along.getOrNull(i + 1)
            val raised = when {
                d.storey != null -> d.storey == Storey.ELEVATED
                airport && name == "臨空城" -> true
                d.declaredGround -> up
                else -> viaducts && (up || Engine.isRaised(at, before, after, carried))
            }
            val below = strict[i] || (before != null && after != null &&
                ((under(i - 1) && sunk(i, null, after)) || (under(i + 1) && sunk(i, before, null))))
            val underground = if (d.storey != null) d.storey == Storey.UNDERGROUND else !raised && below
            val low = d.ground + METRE * when {
                raised -> if (up) 16 else 10
                underground -> -29
                else -> -8
            }
            val high = if (mapped && underground && line.id == "keihan:KH" && name in setOf("出町柳", "天滿橋")) {
                d.ground - 15 * METRE
            } else low + 16 * METRE
            val belowTram = line.id == "tra:屏東線" && name in setOf("鼓山", "科工館")
            val normal = d.sharedHeight?.takeIf {
                !belowTram && !raised && (it in low..high || it in (d.ground - 29 * METRE)..(d.ground + 8 * METRE))
            }
            val elevated = d.viaductHeight?.takeIf {
                (following == null || i in following) && !up && !underground && (!d.declaredGround || !d.otherElevated) &&
                    (raised || d.sharedHeight == null)
            }
            val fixed = when {
                i == 0 && d.joinedHeight != null -> d.joinedHeight
                d.storey != null && d.storey != Storey.GROUND -> d.storeyHeight?.plus(if (line.id == "keihan:KH" && name == "京橋") 2 * METRE else 0.0)
                d.landmarkHeight != null -> d.landmarkHeight
                d.storey != null -> null
                else -> elevated ?: normal
            }
            val followed = elevated != null && d.storey == null && d.landmarkHeight == null && !(i == 0 && d.joinedHeight != null)
            Height(fixed ?: low, fixed ?: high, underground, followed)
        }
    }
}
