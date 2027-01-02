package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry as Geometry
import io.github.a91453.railwaygame.RealLineAcquisitionStations as Stations

/** Track and platform construction in drawing order, before the service reverses the stops. */
internal object RealLineAcquisitionLaying {
    fun prune(pieces: MutableList<Build.Piece>, mains: IntRange, stretches: List<ClosedRange<Double>>) {
        for (main in mains) {
            val piece = pieces.getOrNull(main) ?: continue
            if (piece.folds != null || piece.gaps != null || piece.crossings != null || piece.curves.size < 2) continue
            val named = pieces.flatMap { listOfNotNull(it.start, it.end) }.filter { it.piece == main }.map { it.node }.toSet()
            val kept = mutableListOf(0)
            val curves = mutableListOf<TrackClearanceCurve>()
            val structures = mutableListOf<TrackProfileStructure>()
            for ((i, curve) in piece.curves.withIndex()) {
                val at = piece.distances[i]
                val structure = piece.structures?.get(i) ?: piece.structure
                val drop = i > 0 && i !in named && structures.last() == structure &&
                    stretches.any { it.start + 1 < at && at < it.endInclusive - 1 }
                val merged = if (!drop) null else Geometry.merged(piece.nodes[kept.last()], curves.last(),
                    piece.nodes[i], curve, piece.nodes[i + 1])
                if (merged != null) curves[curves.lastIndex] = merged else {
                    if (i > 0) kept += i
                    curves += curve
                    structures += structure
                }
            }
            kept += piece.nodes.lastIndex
            if (kept.size == piece.nodes.size) continue
            pieces[main] = piece.copy(nodes = kept.map { piece.nodes[it] }, distances = kept.map { piece.distances[it] },
                curves = curves, structures = structures.takeIf { piece.structures != null })
            val place = kept.withIndex().associate { it.value to it.index }
            fun move(at: Build.NodeAt?) = if (at?.piece != main) at else at.copy(node = place.getValue(at.node))
            for ((i, p) in pieces.withIndex()) pieces[i] = p.copy(start = move(p.start), end = move(p.end))
        }
    }

    private fun depotCrossovers(main: Geometry.TrackPlan, turnouts: List<Turnout>, pieces: MutableList<Build.Piece>): Boolean {
        for (turnout in turnouts.filter { it.exit == Exit.DOUBLE }) {
            val marks = turnout.marks
            val second = (1 until pieces.size).firstOrNull { i ->
                marks.all { d -> pieces[i].distances.any { kotlin.math.abs(it - d) < 1 } }
            } ?: return false
            for (i in listOf(0, marks.size - 2)) {
                val a = main.index(marks[i]) ?: return false
                val b = main.index(marks[i + 1]) ?: return false
                val reverse = turnout.first == (i == 0)
                fun other(index: Int) = Build.NodeAt(second, pieces[second].distances.indexOfFirst {
                    kotlin.math.abs(it - main.distances[index]) < 1
                })
                val offsets = if (reverse) listOf(-OFFSET, 0.0) else listOf(0.0, -OFFSET)
                pieces += main.beside(listOf(a, b), offsets, false).piece(
                    if (reverse) other(a) else Build.NodeAt(0, a), if (reverse) Build.NodeAt(0, b) else other(b), true,
                )
            }
        }
        return true
    }

    private const val GAP = 30 * METRE
    private const val OFFSET = 5 * METRE
    data class Second(val a: Double, val b: Double, val out: Double, val back: Double, val stops: IntRange) {
        val marks get() = listOf(a, a + out, b - back, b)
        fun contains(low: Double, high: Double) = low > a + out + GAP && high < b - back - GAP
    }
    data class Island(
        val a: Double, val low: Double, val high: Double, val b: Double, val out: Double = 6 * METRE,
        /** Decision 2305: out to the far side of another line's two tracks, over ramps with nodes along them. */
        val isSpread: Boolean = false,
    )

    /**
     * How far past its usual offset the second track stands [distance] along (iOS `islandOut`): out to an island's
     * width round a station, or (decision 2305) to the far side of another line's two tracks.
     */
    fun islandOut(islands: List<Island>, distance: Double): Double {
        val island = islands.firstOrNull { distance > it.a && distance < it.b } ?: return 0.0
        val t = minOf((distance - island.a) / (island.low - island.a), (island.b - distance) / (island.b - island.high)).coerceIn(0.0, 1.0)
        return island.out * t * t * (3 - 2 * t)
    }

    /** Decision 2305: how fast it goes out there on a spread's ramps (iOS `spreadSlope`). */
    fun spreadSlope(islands: List<Island>, distance: Double): Double {
        val island = islands.firstOrNull { it.isSpread && distance > it.a && distance < it.b } ?: return 0.0
        val ramp = when {
            distance < island.low -> island.low - island.a
            distance > island.high -> island.high - island.b
            else -> return 0.0
        }
        val t = (distance - (if (ramp > 0) island.a else island.b)) / ramp
        return island.out * 6 * t * (1 - t) / ramp
    }
    data class Crossover(val low: Double, val high: Double, val facing: Boolean)
    data class End(val at: Double, val short: Boolean)
    data class Section(val starts: End?, val ends: End?)
    data class ThroatTrack(val stop: Int, val join: Double, val ramp: Double, val low: Double, val high: Double)
    data class Junctions(
        val seconds: List<Second>, val islands: List<Island>, val crossovers: List<Crossover>,
        val forced: List<Double>, val turnouts: List<Turnout> = emptyList(), val throat: ThroatTrack? = null,
        val express: Express? = null,
    )
    /** Decision 2549: a line's fast trains' tracks, and the loops they run into at its first stop and its last. */
    data class Express(val pair: QuadExpressPair, val first: Stations.Span, val last: Stations.Span)
    data class Connections(
        val fromEnd: Boolean = false, val leavesThrough: Boolean = false,
        val first: Pair<Double, Double>? = null, val last: Pair<Double, Double>? = null,
        val sections: List<Section> = emptyList(), val throatTurnouts: List<Double> = emptyList(),
        val occupied: List<ClosedRange<Double>> = emptyList(), val sites: Sites? = null,
    )

    fun secondTracks(
        input: Stations.LayoutInput, positions: List<Stations.Position>, connections: Connections,
    ): List<Second>? {
        val legs = input.legs
        if (if (legs.isEmpty()) !input.line.isDoubleTrack else legs.none { it >= 2 }) return emptyList()
        val ramp = input.ramp
        val spans = positions.map { it.station }
        // Decision 2549: past its fast track's turnout too.
        val lead = if (input.quad == null) 0.0 else GAP
        val start = connections.first?.first ?: if (connections.leavesThrough || connections.fromEnd) {
            spans.first().start
        } else spans.first().endInclusive + GAP + lead
        val end = connections.last?.first ?: (spans.last().start - GAP - lead)
        val out = connections.first?.second ?: if (connections.fromEnd || input.line.id == "keihan:KH") GAP else ramp
        if (end - start <= 2 * ramp + GAP) return null
        val runs = mutableListOf<IntRange>()
        if (legs.isEmpty()) runs.add(spans.indices) else {
            if (legs.size + 1 != spans.size) return null
            var first = 0
            for (i in legs.indices) {
                if (legs[i] < 2) first = i + 1
                else if (i == legs.lastIndex || legs[i + 1] < 2) runs.add(first..i + 1)
            }
        }
        val result = mutableListOf<Second>()
        for ((index, run) in runs.withIndex()) {
            var a = start
            var b = end
            var sOut = out
            if (run.first > 0) {
                a = spans[run.first].start - GAP - ramp
                sOut = ramp
                if (a <= spans[run.first - 1].endInclusive + GAP) return null
            }
            if (run.last < spans.lastIndex) {
                b = spans[run.last].endInclusive + GAP + ramp
                if (b >= spans[run.last + 1].start - GAP) return null
            }
            connections.sections.getOrNull(index)?.let { section ->
                section.starts?.let {
                    sOut = ramp
                    if (it.short) {
                        a = it.at
                        if (a <= spans[run.first].endInclusive + GAP) return null
                    } else {
                        a = minOf(a, it.at)
                        if (run.first == 0 || a <= spans[run.first - 1].endInclusive + GAP) return null
                    }
                }
                section.ends?.let {
                    if (it.short) {
                        b = it.at
                        if (b >= spans[run.last].start - GAP) return null
                    } else {
                        b = maxOf(b, it.at)
                        if (run.last == spans.lastIndex || b >= spans[run.last + 1].start - GAP) return null
                    }
                }
                if (b - a <= sOut + ramp + GAP) return null
            }
            if (result.isNotEmpty() && a <= result.last().b + GAP) return null
            var back = if (b == end) connections.last?.second ?: ramp else ramp
            for (j in connections.throatTurnouts) {
                if (j > a + 2 * GAP && j <= a + sOut + GAP) sOut = minOf(sOut, maxOf(GAP, j - a - GAP - METRE))
                if (j < b - 2 * GAP && j >= b - back - GAP) back = minOf(back, maxOf(GAP, b - j - GAP - METRE))
            }
            if (b - a <= sOut + back + GAP) return null
            result.add(Second(a, b, sOut, back, run))
        }
        return result
    }

    /** Projected root and bearing of a yard whose surveyed points are within the map. */
    data class Site(
        val name: String, val root: Double, val side: Double, val ramp: Double,
        val tracedWay: Double? = null, val throat: Boolean = false, val mayLeaveFirst: Boolean = false,
        val clearAtFirst: Boolean? = null,
        /** Decision 2416: [RealLineDepotEngine.Site.farCrossoverFurther], in the plan's units. */
        val farCrossoverFurther: Double = 0.0,
    )
    enum class Exit { DOUBLE, THROAT, SINGLE }
    data class Turnout(
        val site: Site, val at: Double, val first: Boolean, val exit: Exit,
        val marks: List<Double> = if (exit == Exit.DOUBLE) RealLineDepotEngine.marks(at, site.ramp) else listOf(at),
        val second: RealLineDepotTraceEngine.SecondTurnout? = null,
    )
    data class Sites(val list: List<Site>, val length: Double, val leadsAndLoops: List<ClosedRange<Double>>)

    fun ringTurnouts(sites: Sites, spans: List<ClosedRange<Double>>): List<Turnout> {
        val taken = spans.toMutableList()
        fun free(range: ClosedRange<Double>) = range.start > GAP && range.endInclusive < sites.length - GAP &&
            taken.none { it.start <= range.endInclusive && range.start <= it.endInclusive }
        val result = mutableListOf<Turnout>()
        for ((index, site) in sites.list.withIndex()) {
            val j = site.root
            if (site.tracedWay == null) {
                if (site.side >= 0 && (index == 0 || !site.mayLeaveFirst)) continue
                val marks = RealLineDepotEngine.marks(j, 40 * METRE)
                val reach = marks.first()..marks.last()
                if (!free(reach)) continue
                result += Turnout(site, j, site.side >= 0, Exit.DOUBLE, marks)
                taken += reach
            } else {
                var before = j - GAP
                var after = j + GAP
                repeat(4) {
                    spans.firstOrNull { it.start <= before && it.endInclusive >= before - site.ramp }?.let { before = it.start - GAP }
                    spans.firstOrNull { it.start <= after + site.ramp && it.endInclusive >= after }?.let { after = it.endInclusive + GAP }
                }
                val reaches = listOf((before - site.ramp)..before, (j - GAP)..(j + GAP), after..(after + site.ramp))
                if (!reaches.all(::free)) continue
                result += Turnout(site, j, site.side > 0, Exit.DOUBLE, listOf(before - site.ramp, before, j, after, after + site.ramp))
                taken += reaches
            }
        }
        return result
    }

    fun turnouts(
        sites: Sites, seconds: List<Second>, spans: List<ClosedRange<Double>>, ramp: Double, platform: Double,
        taken: MutableList<ClosedRange<Double>>, forced: MutableList<Double>, throats: List<RealLineDepotEngine.Throat> = emptyList(),
    ): List<Turnout> {
        val result = mutableListOf<Turnout>()
        for (site in sites.list.sortedBy { it.tracedWay != null }) {
            if (site.tracedWay == null && site.side >= 0 && !site.mayLeaveFirst) continue
            val j = site.root
            // Decision 2386: a crossover may stand in a station's throat among loops on the other side of the line from the
            // lead (iOS `RealLineDepotLayout.marks(at:ramp:side:clearOf:)`).
            val stations = throats.ifEmpty { spans.map { RealLineDepotEngine.Throat(it, it, emptyList()) } }
            val marks = if (site.tracedWay == null) RealLineDepotEngine.marks(j, site.ramp)
            else RealLineDepotEngine.marks(j, site.ramp, site.side, stations, site.farCrossoverFurther) ?: continue
            val reach = marks.first()..marks.last()
            val second = seconds.firstOrNull { reach.start > it.a + ramp + GAP && reach.endInclusive < it.b - ramp - GAP } ?: continue
            val busy = if (site.tracedWay == null) spans + taken else taken
            if (busy.any { it.start <= reach.endInclusive && reach.start <= it.endInclusive }) continue
            forced.addAll(marks)
            if (site.tracedWay == null && site.clearAtFirst != null) {
                val clear = platform + 16 * METRE + GAP
                val at = if (site.clearAtFirst) reach.start - clear else reach.endInclusive + clear
                if (at > second.a + ramp + GAP && at < second.b - ramp - GAP && spans.none { at in it }) forced.add(at)
            }
            result.add(Turnout(site, j, if (site.tracedWay == null) site.side >= 0 else site.side > 0, Exit.DOUBLE, marks))
            taken += if (site.farCrossoverFurther > 0) listOf(marks[0]..j, marks[3]..marks[5]) else listOf(reach)
        }
        for (throat in listOf(true, false)) for (site in sites.list) {
            val way = site.tracedWay ?: continue
            if (throat && !site.throat) continue
            if (result.any { it.site.name == site.name && (throat || it.site.tracedWay != null) }) continue
            val busy = spans + taken + sites.leadsAndLoops + if (throat) emptyList() else seconds.map { it.a..it.b }
            var j = site.root
            fun blocked() = busy.firstOrNull { it.start - GAP < j && j < it.endInclusive + GAP }
            if (throat) {
                if (seconds.none { it.contains(j, j) }) continue
            } else {
                for (step in 0 until 8) {
                    val block = blocked() ?: break
                    j = if (way > 0) block.endInclusive + GAP else block.start - GAP
                }
                if (j <= GAP || j >= sites.length - GAP) continue
            }
            if (blocked() != null) continue
            forced.add(j)
            taken.add((j - GAP)..(j + GAP))
            result.add(Turnout(site, j, site.side > 0, if (throat) Exit.THROAT else Exit.SINGLE))
        }
        return result
    }

    fun junctions(
        input: Stations.LayoutInput, positions: List<Stations.Position>, turning: Set<String>, connections: Connections,
    ): Junctions? {
        val seconds = secondTracks(input, positions, connections) ?: return null
        val ramp = input.ramp
        val taken = connections.occupied.toMutableList()
        val islands = mutableListOf<Island>()
        val crossovers = mutableListOf<Crossover>()
        val forced = seconds.flatMap { it.marks }.toMutableList()
        val spans = positions.map { it.station }
        fun free(low: Double, high: Double, except: Int? = null): Boolean {
            fun overlaps(range: ClosedRange<Double>) = range.start <= high && range.endInclusive >= low
            return spans.indices.none { it != except && overlaps(spans[it]) } && taken.none(::overlaps)
        }
        for (i in 1 until spans.lastIndex) {
            if (!input.stations[i].island) continue
            val span = spans[i]
            val a = span.start - ramp
            val b = span.endInclusive + ramp
            if (seconds.none { it.contains(a - GAP, b + GAP) } || !free(a - GAP, b + GAP, i)) continue
            forced.addAll(listOf(a, b))
            islands.add(Island(a, span.start, span.endInclusive, b))
            taken.add((a - GAP)..(b + GAP))
        }
        val line = input.line
        val yards = connections.sites?.let {
            val throats = positions.map { p ->
                RealLineDepotEngine.Throat(p.station, p.zone, p.loops.map { l ->
                    RealLineDepotEngine.ThroatLoop(l.range.start, l.range.endInclusive, l.loop.offset, l.loop.second)
                })
            }
            turnouts(it, seconds, spans, ramp, line.platformLength(input.real).toDouble(), taken, forced, throats)
        }.orEmpty()
        if (input.turnsBackBetween && seconds.isNotEmpty()) {
            // Decision 2386: the Hanwa Line's are longer (iOS `turnbackCrossover`).
            val crossover = if (line.id == "jrwest:R") 125 * METRE else ramp
            val stops = (turning + line.othersTurnBackAt).map { line.stops.indexOf(it) }.filter { it in 1 until spans.lastIndex }.sorted()
            for (i in stops) {
                val span = spans[i]
                val facing = line.isTaoyuanAirport && line.stops[i] == "機場第一航廈站"
                val before = span.start - 2 * GAP
                val after = span.endInclusive + 2 * GAP
                for (side in listOf(Crossover(before - crossover, before, false), Crossover(after, after + crossover, facing))) {
                    // Decision 2416: a whole edge past a depot's switch that others' crossovers may stand beside.
                    val past = yards.firstOrNull { it.site.farCrossoverFurther > 0 && kotlin.math.abs(side.low - it.at) < GAP }
                        ?.let { it.at + GAP + 1 - side.low } ?: 0.0
                    val c = side.copy(low = side.low + past, high = side.high + past)
                    val low = c.low - GAP
                    val high = c.high + GAP
                    if (seconds.none { it.contains(c.low, c.high) } || !free(low, high)) {
                        if (c.facing) return null
                        continue
                    }
                    crossovers.add(c)
                    forced.addAll(listOf(c.low, c.high))
                    taken.add(low..high)
                }
            }
        }
        val throat = positions.indexOfFirst { it.throatJoin != null }.takeIf { it >= 0 }?.let { i ->
            val position = positions[i]
            val (join, rise) = requireNotNull(position.throatJoin)
            val low = if (i == 0) spans[i].start - 2 * GAP - ramp else spans[i].endInclusive + 2 * GAP
            val high = low + ramp
            if (low <= GAP || high >= position.pathLength - GAP || !free(low - GAP, high + GAP)) return null
            forced.addAll(listOf(low, high, if (i == 0) join - rise else join + rise, join,
                position.zone.start - 16 * METRE, position.zone.endInclusive + 16 * METRE))
            ThroatTrack(i, join, rise, low, high)
        }
        val express = input.quad?.let { expressPair(it, input, positions, seconds) ?: return null }
        return Junctions(seconds, islands, crossovers, forced, yards, throat, express)
    }

    private fun expressPair(
        quad: QuadTrackSpec, input: Stations.LayoutInput, positions: List<Stations.Position>, seconds: List<Second>,
    ): Express? {
        val second = seconds.singleOrNull() ?: return null
        val first = positions.first().loops.filter { it.loop.offset > 0 }.maxByOrNull { it.loop.offset } ?: return null
        val last = positions.last().loops.filter { it.loop.offset < 0 }.minByOrNull { it.loop.offset } ?: return null
        val pair = QuadExpressPair.of(
            quad, input.line.stops, positions.map { it.station }, second.a, second.b,
            QuadExpressPair.Arrival(first.range.endInclusive, first.loop.offset), QuadExpressPair.Arrival(last.range.start, last.loop.offset), GAP, input.ramp,
        ) ?: return null
        return Express(pair, first, last)
    }

    /** Decision 2549: the track of its fast trains going [up] the way, or down it, outside the line's second track or [main], and the nodes of [main] it is laid by. */
    private fun expressPlan(main: Geometry.TrackPlan, junctions: Junctions, up: Boolean): Pair<Geometry.TrackPlan, List<Int>>? {
        val pair = junctions.express?.pair ?: return null
        val indices = pair.beside(main.distances, up) ?: return null
        val leaves = if (up) indices.first() else indices.last()
        return main.beside(indices, indices.map { node ->
            if (node == leaves) return@map 0.0
            val distance = main.distances[node]
            val out = pair.out(up, distance)
            if (up) -OFFSET - islandOut(junctions.islands, distance) - out else out
        }, true) to indices
    }

    data class Parallel(val plan: Geometry.TrackPlan, val indices: List<Int>, val start: Build.NodeAt?, val end: Build.NodeAt?)

    fun secondPlan(main: Geometry.TrackPlan, second: Second, islands: List<Island>, leavesThrough: Boolean): Parallel? {
        val a = main.index(second.a) ?: return null
        val b = main.index(second.b) ?: return null
        val inner = main.index(second.a + second.out) ?: return null
        val outer = main.index(second.b - second.back) ?: return null
        val ownStart = leavesThrough || second.out == 0.0
        val ownEnd = second.back == 0.0
        if ((a >= inner && second.out != 0.0) || inner > outer || (outer >= b && !ownEnd)) return null
        val indices = buildList {
            if (!ownStart) add(a)
            addAll((if (ownStart) a else inner)..outer)
            if (!ownEnd) add(b)
        }
        val offsets = indices.map { i ->
            if ((i == a && !ownStart) || (i == b && !ownEnd)) return@map 0.0
            -OFFSET - islandOut(islands, main.distances[i])
        }
        return Parallel(
            main.beside(indices, offsets, true, indices.map { -spreadSlope(islands, main.distances[it]) }), indices,
            if (ownStart) null else Build.NodeAt(0, a), if (ownEnd) null else Build.NodeAt(0, b),
        )
    }

    fun quadPlans(
        main: Geometry.TrackPlan, tracks: List<RealLineAcquisitionRoutes.Track>,
        offset: (RealLineAcquisitionRoutes.Track, Double) -> Double,
    ) = tracks.map { track -> main.beside(main.distances.indices.toList(), main.distances.map { offset(track, it) }, true) }

    fun groundCover(geometry: TrackGeometry): List<CatalogPlanPoint> {
        val surveyed = NetworkSessionEngine.surveyedPoints(geometry)
        val half = GameEconConstructionCosts.TRACK_PRICING_LENGTH / 2 + WorldCoordinate.UNITS_PER_METRE
        fun block(point: CatalogPlanPoint) = point.y / LandBlocksEngine.BLOCK_LENGTH to point.x / LandBlocksEngine.BLOCK_LENGTH
        val blocks = surveyed.map(::block).toMutableSet()
        val corners = mutableListOf<CatalogPlanPoint>()
        for (point in surveyed) for (dx in listOf(-half, half)) for (dy in listOf(-half, half)) {
            val corner = CatalogPlanPoint(point.x + dx, point.y + dy)
            if (corner.x >= 0 && corner.y >= 0 && blocks.add(block(corner))) corners.add(corner)
        }
        return surveyed + corners
    }

    private fun Geometry.TrackPlan.piece(start: Build.NodeAt?, end: Build.NodeAt?, together: Boolean): Build.Piece {
        val coordinates = coordinates()
        val ground = curves.indices.flatMap { i ->
            val geometry = TrackGeometry.of(coordinates[i], coordinates[i + 1], curves[i])
            listOf(coordinates[i].plan, coordinates[i + 1].plan) + geometry?.let(::groundCover).orEmpty()
        }
        return Build.Piece(coordinates, curves, distances, TrackProfileStructure.AUTOMATIC, together, ground, start, end)
    }

    data class Tracks(
        val pieces: List<Build.Piece>, val platforms: List<Build.Platform>,
        /** Decision 2549: by the stop, the piece a fast track runs into there. */
        val expressEnds: Map<Int, Int> = emptyMap(),
    ) {
        /** The platforms its stopping trains stand at. */
        val stopping get() = platforms.filter { pieces[it.at.piece].lane != LineRunsEngine.RunLane.EXPRESS && expressEnds[it.stop] != it.at.piece }

        /** The platform its fast trains going [up] the way stand at there. */
        fun express(stop: Int, up: Boolean) = platforms.firstOrNull {
            it.stop == stop && (pieces[it.at.piece].run { lane == LineRunsEngine.RunLane.EXPRESS && this.up == up } || expressEnds[stop] == it.at.piece)
        }
    }

    fun zigzagPositions(input: Stations.LayoutInput, z: Geometry.Zigzag): List<Stations.Position> {
        val length = input.line.platformLength(input.real)
        val half = length / 2.0
        val layout = RealLineAcquisitionEngine.Layout.lightRail.holding(half)
        return z.at.mapIndexed { i, at ->
            val loop = input.stations[i].tracks > 1
            val reach = if (loop) layout.reach(1) else half + 16 * METRE
            val range = (at - reach)..(at + reach)
            val leg = z.legs[i]
            val start = if (z.legs.getOrNull(i + 1) == leg + 1) z.turnouts[leg] else range.start
            val loops = if (loop) listOf(Stations.Span(RealLineAcquisitionEngine.Loop(layout.loopOffset, 1),
                range, layout.ramp(1), 0)) else emptyList()
            Stations.Position(at, length, (at - half)..(at + half), range, start..range.endInclusive,
                listOf(start, range.start, range.endInclusive), loops, false, pathLength = z.paths[leg].length)
        }
    }

    // Decision 1268. A flat first profile can collapse several turns of a spiral onto one level.
    fun zigzagTiers(
        crossings: List<Pair<Double, Double>>, legs: List<Pair<Double, Double>>, rise: Geometry.Rise,
        keep: Double, grade: Double,
    ): List<Geometry.Level> {
        val short = keep - METRE / 8
        if (crossings.all { (a, b) -> kotlin.math.abs(rise.height(b) - rise.height(a)) >= short } &&
            legs.all { (a, h) -> kotlin.math.abs(rise.height(a) - h) >= short }) return emptyList()
        val points = (crossings.flatMap { listOf(it.first, it.second) } + legs.map { it.first }).distinct().sorted()
        val sign = if (crossings.count { (a, b) -> rise.height(b) >= rise.height(a) } * 2 >= crossings.size) 1.0 else -1.0
        val heights = points.associateWith { sign * rise.height(it) }.toMutableMap()
        val (above, below) = legs.partition { (a, h) -> heights.getValue(a) >= sign * h }
        for (pass in 0 until 2 * points.size + 8) {
            val before = heights.toMap()
            for ((a, b) in crossings) heights[b] = maxOf(heights.getValue(b), heights.getValue(a) + keep)
            for ((a, h) in above) heights[a] = maxOf(heights.getValue(a), sign * h + keep)
            for ((a, b) in points.zipWithNext()) heights[b] = maxOf(heights.getValue(b), heights.getValue(a))
            for (a in points) for (b in points) if (b > a) {
                val climb = grade * 0.75 * maxOf(0.0, b - a - 18 * METRE)
                heights[a] = maxOf(heights.getValue(a), heights.getValue(b) - climb)
            }
            for ((a, h) in below) heights[a] = minOf(heights.getValue(a), sign * h - keep)
            if (heights == before) break
        }
        return points.map { a -> (sign * heights.getValue(a)).let { Geometry.Level(a, it, it) } }
    }

    fun zigzagTracks(
        d: RealLineAcquisitionPlanning.Drawing, z: Geometry.Zigzag, positions: List<Stations.Position>,
    ): Tracks? {
        val pieces = mutableListOf<Build.Piece>()
        val plans = mutableListOf<Geometry.TrackPlan>()
        val rises = mutableListOf<Geometry.Rise>()
        val grade = d.layout.line.rulingGrade
        val keep = TrackProfileStructure.OVERHEAD_CLEARANCE + 2 * METRE
        for ((i, path) in z.paths.withIndex()) {
            val local = positions.filterIndexed { index, _ -> z.legs[index] == i }
            val heights = local.map { p ->
                val height = d.ground(path.point(p.at))
                var highest = Double.NEGATIVE_INFINITY
                var at = p.zone.start
                while (at <= p.zone.endInclusive) {
                    highest = maxOf(highest, d.ground(path.point(at)))
                    at += 8 * METRE
                }
                val low = maxOf(height - 24 * METRE, minOf(highest - 10 * METRE, height - 8 * METRE))
                Stations.Height(low, height + 8 * METRE, false, false)
            }
            val ref = if (i == 0) null else Build.NodeAt(i - 1, plans.last().index(z.turnouts[i - 1]) ?: return null)
            val start = ref?.let { plans.last().nodes[it.node] }?.let {
                it.copy(direction = CatalogWorldVector(-it.direction.x, -it.direction.y))
            }
            val forced = listOf(0.0, path.length) + local.flatMap { it.forced } + listOfNotNull(z.turnouts.getOrNull(i))
            val close = local.flatMap { it.loops.map { loop -> loop.range } }
            val crossings = mutableListOf<Geometry.Level>()
            val gentler = mutableListOf<Geometry.GradeLimit>()
            fun solve() = d.rise(RealLineAcquisitionPlanning.ProfileRequest(path, local, heights, grade, crossings.toList(),
                gentler.toList(), start?.height))
            fun clear(at: Double, other: Double, over: Boolean) {
                val low = if (over) other + keep else other - keep - 1000 * METRE
                crossings += Geometry.Level(at, low, low + 1000 * METRE)
            }
            val initial = solve() ?: return null
            val self = Geometry.zigzagCrossings(path)
            val legs = mutableListOf<Pair<Double, Double>>()
            for ((a, b) in self) {
                val x = initial.height(a)
                val y = initial.height(b)
                val delta = if (y >= x) keep / 2 else -keep / 2
                clear(a, (x + y) / 2.0 + delta, y < x)
                clear(b, (x + y) / 2.0 - delta, y >= x)
            }
            for (earlier in 0 until i) for ((a, b) in Geometry.zigzagCrossings(path, z.paths[earlier])) {
                if (earlier == i - 1 && a <= 80 * METRE) continue
                val other = rises[earlier].height(b)
                legs += a to other
                clear(a, other, initial.height(a) >= other)
            }
            fun lay(firstAttempt: Int): Pair<Geometry.TrackPlan, Geometry.Rise>? {
                gentler.clear()
                var best: Pair<Geometry.TrackPlan, Geometry.Rise>? = null
                for (attempt in firstAttempt..5) {
                    val rise = if (attempt == 0 && crossings.isEmpty()) initial else solve() ?: break
                    if (start != null && start.height != rise.node(0.0)) break
                    val plan = Geometry.trackPlan(path, forced, local.map { it.zone }, close, rise, start)
                    if (plan.steep(0.068).isEmpty()) best = plan to rise
                    val limits = plan.steep(minOf(grade, 0.068))
                    if (limits.isEmpty()) break
                    gentler += limits
                }
                return best
            }
            val first = lay(if (crossings.isEmpty()) 0 else 1) ?: return null
            val tiers = zigzagTiers(self, legs, first.second, keep, grade)
            val (plan, rise) = if (tiers.isEmpty()) first else {
                crossings.clear()
                crossings += tiers
                lay(0) ?: first
            }
            plans += plan
            rises += rise
            pieces += plan.piece(ref, null, false).copy(mountain = true)
        }
        val platforms = positions.mapIndexed { i, p -> Build.Platform(i, Build.PieceAt(z.legs[i], p.zone.start), p.length) }.toMutableList()
        for ((i, p) in positions.withIndex()) for (loop in p.loops) {
            val leg = z.legs[i]
            val path = Geometry.offset(z.paths[leg], loop)
            val main = plans[leg]
            val a = main.index(loop.range.start) ?: return null
            val b = main.index(loop.range.endInclusive) ?: return null
            val at = (path.length - p.length) / 2
            val track = Geometry.trackPlan(path, listOf(0.0, path.length), listOf(at..(at + p.length)), listOf(0.0..path.length),
                Geometry.LevelRise(main.nodes[a].height), main.nodes[a], main.nodes[b])
            platforms += Build.Platform(i, Build.PieceAt(pieces.size, at), p.length)
            pieces += track.piece(Build.NodeAt(leg, a), Build.NodeAt(leg, b), true).copy(mountain = true)
        }
        return Tracks(pieces, platforms)
    }

    fun throatCrossovers(junctions: Junctions, positions: List<Stations.Position>, keepsRight: Boolean): Junctions {
        val crosses = junctions.crossovers.toMutableList()
        val forced = junctions.forced.toMutableList()
        for (turn in junctions.turnouts) {
            if (turn.exit != Exit.THROAT || turn.second != null) continue
            val way = turn.site.tracedWay ?: continue
            val near = turn.at - way * GAP
            val far = near - way * turn.site.ramp
            val a = minOf(near, far)
            val b = maxOf(near, far)
            val low = a - GAP
            val high = b + GAP
            if (junctions.seconds.none { it.contains(low, high) }) continue
            fun busy(start: Double, end: Double) = start <= high && end >= low
            // Decision 2548: clear of an end station's own scissors and loops too, as on iOS (Zuoying's).
            if (positions.any { p ->
                    busy(p.station.start, p.station.endInclusive) || p.loops.any { busy(it.range.start, it.range.endInclusive) } ||
                        p.scissors?.span?.let { busy(it.start - GAP, it.endInclusive + GAP) } == true
                } ||
                junctions.turnouts.any { it !== turn && busy(it.marks.first(), it.marks.last()) } ||
                crosses.any { busy(it.low - GAP, it.high + GAP) } ||
                junctions.islands.any { busy(it.a, it.b) }) continue
            val fromFirst = (near < far) == turn.first
            crosses += Crossover(a, b, keepsRight == fromFirst)
            forced += listOf(near, far)
        }
        return junctions.copy(crossovers = crosses, forced = forced)
    }

    fun ringTracks(
        ring: Geometry.Ring, positions: List<Stations.Position>, junctions: Junctions,
        rise: Geometry.Rise, seamRise: Geometry.Rise,
    ): Tracks? {
        val path = ring.path
        val ramp = 150 * METRE
        val island = ring.island?.let { index ->
            val span = positions[index].station
            val a = span.start - ramp
            val b = span.endInclusive + ramp
            span.takeIf {
                a > GAP && b < path.length - GAP &&
                    junctions.turnouts.none { it.marks.first() <= b && it.marks.last() >= a } &&
                    positions.indices.none { i -> i != index && positions[i].station.start <= b && positions[i].station.endInclusive >= a }
            }
        }
        val marks = listOf(0.0, path.length) + positions.flatMap { it.forced } + junctions.forced +
            if (island == null) emptyList() else listOf(island.start - ramp, island.endInclusive + ramp)
        val main = Geometry.trackPlan(path, marks, positions.map { it.zone }, emptyList(), rise)
        val second = main.beside(main.nodes.indices.toList(), main.distances.map { d ->
            val t = if (island == null) 0.0 else (1 + minOf(d - island.start, island.endInclusive - d) / ramp).coerceIn(0.0, 1.0)
            -OFFSET - (16.8 * METRE - OFFSET) * t * t * (3 - 2 * t)
        }, true)
        val seam = Geometry.trackPlan(ring.seam, listOf(0.0, ring.seam.length), emptyList(), listOf(0.0..ring.seam.length),
            seamRise, main.nodes.last(), main.nodes.first())
        val parallel = seam.beside(seam.nodes.indices.toList(), seam.nodes.map { -OFFSET }, true)
        fun close(plan: Geometry.TrackPlan, piece: Int) =
            plan.piece(Build.NodeAt(piece, main.nodes.lastIndex), Build.NodeAt(piece, 0), true)
        val pieces = mutableListOf(main.piece(null, null, false), second.piece(null, null, true), close(seam, 0), close(parallel, 1))
        if (!depotCrossovers(main, junctions.turnouts, pieces)) return null
        return Tracks(pieces, positions.flatMapIndexed { i, p ->
            listOf(0, 1).map { Build.Platform(i, Build.PieceAt(it, p.zone.start), p.length) }
        })
    }

    /**
     * Decision 2580: the stretches of every track too steep, as iOS's `relayGentler` adds them up: a second track that
     * cannot be laid (`null`) leaves out the second tracks' only, never the fast trains' ([express]).
     */
    fun steepStretches(
        main: List<Geometry.GradeLimit>, seconds: List<List<Geometry.GradeLimit>?>, express: List<Geometry.GradeLimit>,
    ): List<Geometry.GradeLimit> = main + (if (seconds.any { it == null }) emptyList() else seconds.filterNotNull().flatten()) + express

    fun tracks(
        input: Stations.LayoutInput, path: Geometry.Path, positions: List<Stations.Position>, junctions: Junctions,
        leavesThrough: Boolean, extra: List<Double>, grade: Double, rise: Geometry.Rise,
        details: Details = Details(), relay: (List<Geometry.GradeLimit>) -> Geometry.Rise?,
    ): Tracks? {
        val line = listOf(0.0, path.length) + positions.flatMap { it.forced } + junctions.forced + extra
        // Decision 2549: a node the line has there already, but for the rounding, is that one.
        val forced = junctions.express?.pair?.forced.orEmpty().fold(line) { nodes, at ->
            if (nodes.any { kotlin.math.abs(it - at) < QuadExpressPair.SAME_NODE }) nodes else nodes + at
        }
        val close = positions.flatMap { p -> p.loops.map { it.range } } + details.besideFolds
        val marks = forced + details.folds.flatMap { listOf(it.turnout, it.tail, it.onward) } +
            listOfNotNull(details.crossing?.first, details.corridor?.from, details.corridor?.to) +
            details.parting?.let { listOf(it.first, it.first + PARTING_LEVEL) }.orEmpty()
        fun mainPlan(profile: Geometry.Rise) = Geometry.trackPlan(path, marks, positions.map { it.zone }, close, profile, details.join, folds = details.folds)
        fun parallel(main: Geometry.TrackPlan) = junctions.seconds.mapIndexed { i, second ->
            secondPlan(main, second, junctions.islands, i == 0 && leavesThrough)
        }
        var profile = rise
        var main = mainPlan(profile)
        var seconds = parallel(main)
        val gentler = mutableListOf<Geometry.GradeLimit>()
        for (attempt in 0 until 4) {
            val steep = steepStretches(
                main.steep(grade), seconds.map { it?.plan?.steep(grade) },
                listOf(true, false).flatMap { expressPlan(main, junctions, it)?.first?.steep(grade).orEmpty() },
            )
            if (steep.isEmpty()) break
            profile = relay(gentler + steep) ?: break
            gentler.addAll(steep)
            main = mainPlan(profile)
            seconds = parallel(main)
        }
        if (seconds.any { it == null }) return null
        val pieces = mutableListOf(main.piece(null, null, false))
        val platforms = mutableListOf<Build.Platform>()
        fun platform(stop: Int, piece: Int, distance: Double) {
            platforms.add(Build.Platform(stop, Build.PieceAt(piece, distance), positions[stop].length))
        }
        for ((i, p) in positions.withIndex()) if (i != 0 || !input.joined) platform(i, 0, p.zone.start)
        for ((index, second) in seconds.filterNotNull().withIndex()) {
            pieces.add(second.plan.piece(second.start, second.end, true))
            for ((i, p) in positions.withIndex()) {
                if (p.second && (seconds.size == 1 || i in junctions.seconds[index].stops)) platform(i, pieces.lastIndex, p.zone.start)
            }
        }
        fun onSecond(node: Int): Build.NodeAt? {
            for ((i, second) in seconds.withIndex()) {
                val at = second?.indices?.indexOf(node) ?: continue
                if (at >= 0) return Build.NodeAt(i + 1, at)
            }
            return null
        }
        val throatNodes = junctions.throat?.let { track ->
            val join = main.index(track.join) ?: return null
            val first = track.stop == 0
            val indices = (if (first) 0..join else join..main.nodes.lastIndex).toList()
            if (indices.size < 2) return null
            val offsets = indices.map {
                val delta = main.distances[it] - track.join
                val t = ((if (first) -delta else delta) / track.ramp).coerceIn(0.0, 1.0)
                -OFFSET * t * t * (3 - 2 * t)
            }
            val ref = Build.NodeAt(0, join)
            pieces.add(main.beside(indices, offsets, true).piece(ref.takeUnless { first }, ref.takeIf { first }, true))
            platform(track.stop, pieces.lastIndex, positions[track.stop].zone.start)
            indices.mapIndexed { local, node -> node to Build.NodeAt(pieces.lastIndex, local) }.toMap()
        }.orEmpty()
        val loopsLaid = mutableMapOf<Stations.Span, Triple<Int, Geometry.TrackPlan, ClosedRange<Double>>>()
        for ((i, p) in positions.withIndex()) for (loop in p.loops) {
            val both = junctions.throat?.stop == i
            val tail = p.scissors?.join?.second?.let { it > 0 } == true
            val startBase = 0.0.takeIf { loop.loop.second && ((both && i != 0) || (tail && i == 0)) }
            val endBase = 0.0.takeIf { loop.loop.second && ((both && i == 0) || (tail && i != 0)) }
            val loopPath = Geometry.offset(path, loop, startBase, endBase)
            val a = loop.range.start
            val b = loop.range.endInclusive
            val height = profile.node(if (loop.open < 0) b else a)
            fun join(at: Double): Pair<Build.NodeAt, Geometry.Node>? {
                val index = main.index(at) ?: return null
                val first = !loop.loop.second || (at == a && startBase != null) || (at == b && endBase != null)
                val ref = when {
                    first -> Build.NodeAt(0, index)
                    junctions.throat?.stop == i -> throatNodes[index] ?: return null
                    else -> onSecond(index) ?: return null
                }
                val node = main.nodes[index]
                if (first) return ref to node
                val tangent = path.tangent(at)
                val point = CatalogWorldVector(node.point.x + tangent.y * OFFSET, node.point.y - tangent.x * OFFSET).plan
                return ref to node.copy(point = point)
            }
            val start = if (loop.open < 0) null else join(a) ?: return null
            val end = if (loop.open > 0) null else join(b) ?: return null
            val middle = when {
                loop.open == 0 -> loopPath.length / 2
                loop.open > 0 -> p.at - a
                else -> loopPath.length - (b - p.at)
            }
            val h = if (input.line.stationLayout == RealLineAcquisitionEngine.Layout.streetTram) p.length / 2.0 else maxOf(p.length / 2.0, 2048.0)
            val shift = p.zone.start + p.length / 2.0 - p.at
            val zone = (middle + shift - h)..(middle + shift + h)
            val plan = Geometry.trackPlan(
                loopPath, listOf(0.0, loopPath.length), listOf(zone), listOf(0.0..loopPath.length),
                Geometry.LevelRise(height), start?.second, end?.second,
            )
            pieces.add(plan.piece(start?.first, end?.first, true))
            platform(i, pieces.lastIndex, zone.start)
            if (loop === junctions.express?.first || loop === junctions.express?.last) loopsLaid[loop] = Triple(pieces.lastIndex, plan, zone)
        }
        // Decision 2549: each fast track a piece of its own, off the first track past one end and into the other's
        // outermost loop, at the end of its platform.
        val expressEnds = mutableMapOf<Int, Int>()
        junctions.express?.let { express ->
            for (up in listOf(false, true)) {
                val (plan, beside) = expressPlan(main, junctions, up) ?: return null
                val into = if (up) express.last else express.first
                val (loop, its, zone) = loopsLaid[into] ?: return null
                val node = (if (up) its.distances.indexOfLast { it < zone.start + 1 } else its.distances.indexOfFirst { it > zone.endInclusive - 1 })
                    .takeIf { it >= 0 } ?: return null
                val turnout = Build.NodeAt(0, if (up) beside.first() else beside.last())
                val platform = Build.NodeAt(loop, node)
                expressEnds[if (up) positions.lastIndex else 0] = loop
                for (stop in express.pair.platformStops) platform(stop, pieces.size, positions[stop].zone.start)
                pieces.add(plan.reaching(its.nodes[node], into.range.start + its.distances[node], up)
                    .piece(if (up) turnout else platform, if (up) platform else turnout, true).copy(lane = LineRunsEngine.RunLane.EXPRESS, up = up))
            }
        }
        for (c in junctions.crossovers) {
            val a = main.index(c.low) ?: return null
            val b = main.index(c.high) ?: return null
            val from = onSecond(a) ?: return null
            val to = onSecond(b) ?: return null
            if (from.piece != to.piece) return null
            val reverse = input.line.keepsRight != c.facing
            val offsets = if (reverse) listOf(-OFFSET, 0.0) else listOf(0.0, -OFFSET)
            pieces.add(main.beside(listOf(a, b), offsets, false).piece(
                if (reverse) from else Build.NodeAt(0, a), if (reverse) Build.NodeAt(0, b) else to, true,
            ))
        }
        junctions.throat?.let { track ->
            val a = main.index(track.low) ?: return null
            val b = main.index(track.high) ?: return null
            val first = track.stop == 0
            val offsets = if (first) listOf(0.0, -OFFSET) else listOf(-OFFSET, 0.0)
            val start = if (first) Build.NodeAt(0, a) else throatNodes[a] ?: return null
            val end = if (first) throatNodes[b] ?: return null else Build.NodeAt(0, b)
            pieces.add(main.beside(listOf(a, b), offsets, false).piece(start, end, true))
        }
        if (details.folds.isNotEmpty()) {
            val folded = details.folds.map {
                val turnout = main.index(it.turnout) ?: return null
                val tail = main.index(it.tail) ?: return null
                if (main.index(it.onward) != tail + 1) return null
                Build.Fold(tail, turnout)
            }
            pieces[0] = pieces[0].copy(folds = folded)
        }
        for (scissors in positions.mapNotNull { it.scissors }) {
            val i = seconds.indexOfFirst { it?.plan?.index(scissors.span.start) != null && it.plan.index(scissors.span.endInclusive) != null }
            if (i < 0) return null
            pieces += Geometry.diagonals(main, requireNotNull(seconds[i]).plan, i + 1, scissors.span) ?: return null
        }
        if (!depotCrossovers(main, junctions.turnouts, pieces)) return null
        if (!details.attach(pieces)) return null
        pieces.addAll(details.extras)
        val corridor = details.corridor
        if (corridor != null && !corridor.apply(pieces, platforms, positions)) return null
        val throats = positions.mapNotNull { p ->
            p.scissors?.let { minOf(p.at, it.span.start)..maxOf(p.at, it.span.endInclusive) }
        }
        if (throats.isNotEmpty()) prune(pieces, 0..seconds.size, throats)
        return Tracks(pieces, platforms, expressEnds)
    }

    /** Decision 2386: how far on it is held at that height, till its second track lies beside its first. */
    const val PARTING_LEVEL = 30 * METRE

    data class Details(
        val folds: List<Geometry.Fold> = emptyList(), val besideFolds: List<ClosedRange<Double>> = emptyList(),
        val join: Geometry.Node? = null, val inbound: WorldCoordinate? = null, val split: Boolean = false,
        val crossing: Pair<Double, WorldCoordinate>? = null,
        /** Decision 2386: where its second track crosses the other line's near one on the way out, and the height there. */
        val parting: Pair<Double, Long>? = null,
        val fromAcross: ((Build.Piece) -> Pair<Build.Piece, Int>?)? = null,
        val extras: List<Build.Piece> = emptyList(), val corridor: Corridor? = null,
    ) {
        fun attach(pieces: MutableList<Build.Piece>): Boolean {
            val node = join ?: return true
            val main = pieces.first()
            val nodes = main.nodes.toMutableList()
            nodes[0] = WorldCoordinate(node.point.x, node.point.y, node.height)
            val index = crossing?.let { (at, position) ->
                val i = main.distances.indexOfFirst { kotlin.math.abs(it - at) < 1 }
                if (i in 1 until nodes.lastIndex) {
                    nodes[i] = position
                    i
                } else null
            }
            pieces[0] = main.copy(nodes = nodes, startsOnTrack = true.takeUnless { split },
                crossings = if (split) listOf(0) else index?.let { listOf(it) })
            if (inbound == null) return true
            val second = pieces.getOrNull(1)?.takeIf { it.start == null } ?: return fromAcross == null
            if (fromAcross != null) {
                val (laid, kept) = fromAcross.invoke(second) ?: return false
                pieces[1] = if (split) laid else laid.copy(startsOnTrack = true, crossings = listOf(1))
                for ((i, piece) in pieces.withIndex()) {
                    fun move(ref: Build.NodeAt?): Build.NodeAt? {
                        if (ref == null || ref.piece != 1 || ref.node == 0) return ref
                        return if (ref.node < kept) null else ref.copy(node = ref.node - kept + 3)
                    }
                    val start = move(piece.start)
                    val end = move(piece.end)
                    if ((start == null && piece.start != null) || (end == null && piece.end != null)) return false
                    pieces[i] = piece.copy(start = start, end = end)
                }
            } else {
                val next = second.nodes.getOrNull(1) ?: return true
                val old = second.curves.firstOrNull() as? TrackClearanceCurve.Cubic ?: return true
                val x = next.x.toDouble() - inbound.x
                val y = next.y.toDouble() - inbound.y
                val handle = kotlin.math.sqrt(x * x + y * y) / 3
                val c1 = CatalogWorldVector(inbound.x + node.direction.x * handle, inbound.y + node.direction.y * handle).plan
                val curve = TrackClearanceCurve.Cubic(c1, old.control2)
                val surveyed = TrackGeometry.of(inbound, next, curve)?.let(::groundCover).orEmpty()
                pieces[1] = second.copy(
                    nodes = listOf(inbound) + second.nodes.drop(1), curves = listOf(curve) + second.curves.drop(1),
                    ground = listOf(inbound.plan, next.plan) + surveyed + second.ground, startsOnTrack = true,
                )
            }
            return true
        }
    }

    data class Corridor(
        val from: Double, val to: Double, val diverges: Boolean,
        val junction: (List<Build.Piece>, Int, Int, Boolean) -> List<Build.Piece>?,
    ) {
        private fun truncate(piece: Build.Piece, node: Int, dropEnd: Boolean): Build.Piece {
            val nodes = piece.nodes.take(node + 1)
            val curves = piece.curves.take(node)
            val ground = curves.indices.flatMap { i ->
                val a = nodes[i]
                val b = nodes[i + 1]
                listOf(a.plan, b.plan) + TrackGeometry.of(a, b, curves[i])?.let(::groundCover).orEmpty()
            }
            return piece.copy(
                nodes = nodes, curves = curves, distances = piece.distances.take(node + 1),
                end = if (dropEnd) null else piece.end, ground = ground, crossings = piece.crossings?.filter { it <= node },
                structures = piece.structures?.take(node), gaps = emptyList(), lane = null, up = null,
            )
        }

        fun apply(
            pieces: MutableList<Build.Piece>, platforms: MutableList<Build.Platform>, positions: List<Stations.Position>,
        ): Boolean {
            if (pieces.size < 2) return false
            fun index(piece: Int, distance: Double) = pieces[piece].distances.indexOfFirst { kotlin.math.abs(it - distance) < 1 }
            val first = listOf(index(0, from), index(1, from))
            val last = listOf(index(0, to), index(1, to))
            for (i in 0..1) {
                if (first[i] !in 1 until pieces[i].nodes.lastIndex) return false
                if (diverges && last[i] !in (first[i] + 1) until pieces[i].nodes.lastIndex) return false
            }
            if (!diverges && from >= positions.last().zone.start) return false
            if (platforms.any {
                    val zone = positions[it.stop].zone
                    it.at.piece < 2 && (diverges || it.stop != positions.lastIndex) && zone.start <= to && zone.endInclusive >= from
                }) return false
            if (pieces.drop(2).any { piece ->
                    listOfNotNull(piece.start, piece.end).any {
                        it.piece in 0..1 && it.node >= first[it.piece] && (!diverges || it.node <= last[it.piece])
                    }
                }) return false
            val merge = junction(pieces, first[0], first[1], true) ?: return false
            if (diverges) {
                val leave = junction(pieces, last[0], last[1], false) ?: return false
                for (i in 0..1) pieces[i] = pieces[i].copy(gaps = listOf(Build.Gap(first[i], last[i])))
                pieces.addAll(merge)
                pieces.addAll(leave)
            } else {
                platforms.removeAll { it.stop == positions.lastIndex }
                for (i in 0..1) pieces[i] = truncate(pieces[i], first[i], i == 1)
                pieces.addAll(merge)
            }
            return true
        }
    }
}
