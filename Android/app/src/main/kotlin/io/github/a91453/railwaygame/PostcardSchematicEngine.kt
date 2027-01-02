package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

// Decision 2350: the postcard's network as an official route map draws it,
// every stroke level, upright or at 45° (an octilinear schematic). This is
// iOS's `PostcardSchematic.swift` line for line: the same input gives the
// same picture, so a change here is a change there, and the golden table in
// both tests says when they part.
//
// The steps: (A) the lines' stations and the edges between them become key
// stations (ends, junctions, interchanges, sharp corners) and the segments
// between them; (B) the key stations go on a grid of whole cells in the
// order they lie in on the map, and each segment takes a path of legs in
// the eight directions; (C) lines sharing a segment stand side by side,
// joined at the bends so every leg keeps its direction; (D) the dots, the
// ends' badges and the names, none over another.
//
// Only + - * / and square roots, no trigonometry, no random numbers and no
// order taken from a hash table. The game's y runs south, as a picture's
// does, so north stays up.

/**
 * The stations and lines a schematic is drawn from. The order of either
 * list, and the way round a line's stops are written, change nothing.
 */
data class PostcardSchematicInput(val stations: List<Station>, val lines: List<Line>) {
    /** A station, [x] metres east and [y] metres south. A depot is no stop: it is left out of every line. */
    data class Station(val id: Long, val name: String, val x: Double, val y: Double, val isDepot: Boolean = false)

    /** A line: its badge's code and colour, and its stops' IDs in order; a ring runs on from the last to the first. */
    data class Line(val id: Long, val code: String, val rgb: Int, val isRing: Boolean = false, val stops: List<Long>)
}

/** The schematic, in points of a map of the size asked for. */
data class PostcardSchematicResult(
    val strokes: List<Stroke>,
    val dots: List<Dot>,
    val badges: List<Badge>,
    val labels: List<Label>,
    /** The measures this map is drawn with. */
    val density: PostcardSchematicEngine.Density,
    /** The card this network asks for: tall when its lines are more than a tenth taller than they are wide. */
    val aspectShape: Shape,
    /** The box round everything drawn. */
    val bounds: ScreenFrame,
    /**
     * What the best of the layouts tried still gets wrong; 0 on a map that
     * keeps every rule (stations too close, segments on top of each other,
     * a badge with no room).
     */
    val violations: Int,
) {
    /** The names' type size on this map. */
    val labelSize: Double get() = density.labelSize

    /** The least distance this map keeps between two stations. */
    val minimumSpacing: Double get() = density.minimumSpacing

    enum class Shape { TALL, WIDE }

    /** One line's stroke. Every step from a point to the next is level, upright or at 45°. */
    data class Stroke(
        val line: Long,
        val rgb: Int,
        val width: Double,
        val points: List<ScreenPoint>,
        /** How round the corner at each point is, 0 for a square one; the first and last 0 unless [isClosed]. */
        val cornerRadii: List<Double>,
        /** Whether the last point joins the first (a ring); the first point is not written again. */
        val isClosed: Boolean,
    )

    /** A station's mark: a dot, or, where several lines call, a white capsule from [from] to [to] across them. */
    data class Dot(
        val station: Long,
        val from: ScreenPoint,
        val to: ScreenPoint,
        val lineCount: Int,
        /** Whether it is drawn large, over the others: an interchange, and on a map of more than 40 stations a line's end too. */
        val isHub: Boolean,
    ) {
        val isInterchange: Boolean get() = lineCount > 1
        val center: ScreenPoint get() = ScreenPoint((from.x + to.x) / 2, (from.y + to.y) / 2)
    }

    /** The square badge at a line's end; its code is written dark on a pale colour. */
    data class Badge(
        val line: Long,
        val station: Long,
        val code: String,
        val rgb: Int,
        val wantsDarkText: Boolean,
        val frame: ScreenFrame,
    )

    /** A station's name. */
    data class Label(
        val station: Long,
        val name: String,
        /** The plate before it is turned; it turns about its middle. */
        val frame: ScreenFrame,
        /** 0, or 45: turned so the name climbs to the right. */
        val angle: Int,
        /** The short leader from the dot to the plate, for a name that had no room beside its station. */
        val leader: List<ScreenPoint>?,
        /** Whether it is written bold: an end or an interchange, on a map of more than 40 stations. */
        val isHub: Boolean,
    )
}

object PostcardSchematicEngine {
    // iOS `PostcardNetwork`'s measures, in points, on a map of up to 40
    // stations; a larger one's are finer ([Density]).
    const val SHARED_LINE_WIDTH = 2.6
    const val LINE_SPACING = 3.4
    const val SINGLE_LINE_WIDTH = 4.0
    const val DOT_RADIUS = 2.6
    const val DOT_EDGE = 1.1
    const val PLATE_PADDING_X = 3.0
    const val PLATE_PADDING_Y = 2.5
    const val BADGE_SIZE = 7.0

    /** How close to the map's edge anything may come. */
    const val EDGE_INSET = 6.0

    /** The longest leader. */
    const val LEADER_LIMIT = 12.0

    /** The most grids tried for the names left out. */
    internal const val TRY_LIMIT = 40

    enum class Names { ALL, ALTERNATE, KEY_ONLY }

    /** The measures, which names are tried and what goes first, by how many stations there are (decision 2610). */
    data class Density(
        val labelSize: Double,
        val minimumSpacing: Double,
        val names: Names,
        /** Whether a name may be turned by 45°. */
        val slants: Boolean,
        /** Whether the interchanges of the most lines are named first, not the ends, and stand out from the other stations with the ends. */
        val ranksHubs: Boolean,
        val sharedLineWidth: Double,
        val lineSpacing: Double,
        val singleLineWidth: Double,
        val hubDotRadius: Double,
        val hubDotEdge: Double,
        /** A plain station's mark, within its line on a crowded map, so that a row of them does not hide it. */
        val plainDotRadius: Double,
        val plainDotEdge: Double,
        val badgeSize: Double,
        /** The longest leader. */
        val leaderLimit: Double,
        /** Whether a leader may run over a line, for a name with no other place. */
        val leadsOverLines: Boolean,
    ) {
        companion object {
            fun of(stations: Int): Density = when {
                stations <= 40 -> Density(
                    labelSize = 8.5, minimumSpacing = 9.0, names = Names.ALL, slants = false, ranksHubs = false,
                    sharedLineWidth = 2.6, lineSpacing = 3.4, singleLineWidth = 4.0,
                    hubDotRadius = 2.6, hubDotEdge = 1.1, plainDotRadius = 2.0, plainDotEdge = 0.9,
                    badgeSize = 7.0, leaderLimit = 12.0, leadsOverLines = false,
                )
                stations <= 80 -> Density(
                    labelSize = 7.5, minimumSpacing = 7.0, names = Names.ALL, slants = true, ranksHubs = true,
                    sharedLineWidth = 2.5, lineSpacing = 3.2, singleLineWidth = 3.8,
                    hubDotRadius = 2.5, hubDotEdge = 1.0, plainDotRadius = 1.65, plainDotEdge = 0.75,
                    badgeSize = 6.8, leaderLimit = 14.0, leadsOverLines = false,
                )
                stations <= 150 -> Density(
                    labelSize = 7.0, minimumSpacing = 5.5, names = Names.ALTERNATE, slants = true, ranksHubs = true,
                    sharedLineWidth = 2.3, lineSpacing = 2.9, singleLineWidth = 3.4,
                    hubDotRadius = 2.3, hubDotEdge = 0.95, plainDotRadius = 1.25, plainDotEdge = 0.55,
                    badgeSize = 6.4, leaderLimit = 16.0, leadsOverLines = false,
                )
                else -> Density(
                    labelSize = 6.8, minimumSpacing = 4.5, names = Names.KEY_ONLY, slants = true, ranksHubs = true,
                    sharedLineWidth = 2.15, lineSpacing = 2.65, singleLineWidth = 3.0,
                    hubDotRadius = 2.2, hubDotEdge = 0.9, plainDotRadius = 0.95, plainDotEdge = 0.4,
                    badgeSize = 6.0, leaderLimit = 18.0, leadsOverLines = true,
                )
            }
        }
    }

    /** With more lines than this, one from a large interchange to a quiet end has its badge at that end alone. */
    internal const val CROWDED_LINES = 8

    /** The width and height of the plate [name] needs: a CJK character an em wide, others about 0.6 em. */
    internal fun plateSize(name: String, size: Double): Pair<Double, Double> {
        var em = 0.0
        var index = 0
        while (index < name.length) {
            val scalar = name.codePointAt(index)
            em += if (scalar >= 0x2E80) 1.0 else 0.6
            index += Character.charCount(scalar)
        }
        return Pair(em * size + 2 * PLATE_PADDING_X, size + 2 * PLATE_PADDING_Y)
    }

    /** How long a leader may be on the largest maps, points, for a name with no nearer place. */
    internal const val FAR_LEADER_LIMIT = 40.0

    /** Corner radius of a stroke among [lines] lines side by side. */
    internal fun cornerRadius(lines: Int, spacing: Double = LINE_SPACING): Double = 4.0 + (max(lines, 1) - 1).toDouble() * spacing / 2

    /** iOS `LineBadge.wantsDarkMark(on:)`: whether a white mark on [rgb] would be under 3:1. */
    internal fun wantsDarkMark(rgb: Int): Boolean {
        fun channel(shift: Int): Double {
            val c = ((rgb shr shift) and 0xFF).toDouble() / 255
            return if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
        val luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        return 1.05 / (luminance + 0.05) < 3
    }

    fun layout(input: PostcardSchematicInput, width: Double, height: Double): PostcardSchematicResult {
        val network = SchematicNetwork(input)
        val density = Density.of(network.stations.size)
        fun lay(fineness: Int, exits: Boolean, widened: List<SchematicRouter.Gap>): SchematicDrawing {
            val router = SchematicRouter(network, fineness, exits, widened, density)
            return SchematicDrawing(network, router, density, width, height)
        }
        // The grids tried, in a fixed order: the first that keeps every rule
        // and names every end and interchange, else the one that misses
        // least. The two finest only while a rule is still broken.
        var drawing = lay(1, true, emptyList())
        var fineness = 1
        var exits = true
        search@ for (finer in 1..4) {
            if (finer > 2 && drawing.violations == 0) break
            for (assigned in listOf(true, false)) {
                if (drawing.isComplete) break@search
                if (finer == 1 && assigned) continue
                val next = lay(finer, assigned, emptyList())
                if (next.isBetter(drawing)) {
                    drawing = next
                    fineness = finer
                    exits = assigned
                }
            }
        }
        // Then the gaps beside each end and interchange still without a name
        // are widened one at a time, keeping each that leaves fewer without.
        val widened = mutableListOf<SchematicRouter.Gap>()
        var tries = 0
        var isBetter = true
        while (isBetter && drawing.violations == 0 && drawing.unnamed.isNotEmpty()) {
            isBetter = false
            search@ for (station in drawing.unnamed) {
                for (gap in drawing.gaps(station)) {
                    if (tries == TRY_LIMIT) break@search
                    tries += 1
                    val next = lay(fineness, exits, widened + gap)
                    if (next.violations <= drawing.violations && next.unnamed.size < drawing.unnamed.size) {
                        drawing = next
                        widened.add(gap)
                        isBetter = true
                        break@search
                    }
                }
            }
        }
        return PostcardSchematicResult(
            strokes = drawing.strokes,
            dots = drawing.dots,
            badges = drawing.badges,
            labels = drawing.labels,
            density = density,
            aspectShape = if (drawing.gridHeight > drawing.gridWidth * 1.1) PostcardSchematicResult.Shape.TALL else PostcardSchematicResult.Shape.WIDE,
            bounds = drawing.bounds,
            violations = drawing.violations,
        )
    }
}

// MARK: - The eight directions

/** The eight directions, counted from east anticlockwise as they look on the map: east, north-east, north… (y runs south). */
internal object Octilinear {
    val dx = intArrayOf(1, 1, 0, -1, -1, -1, 0, 1)
    val dy = intArrayOf(0, -1, -1, -1, 0, 1, 1, 1)

    /** Half the square root of 2. */
    const val HALF = 0.7071067811865476
    val unitX = doubleArrayOf(1.0, HALF, 0.0, -HALF, -1.0, -HALF, 0.0, HALF)
    val unitY = doubleArrayOf(0.0, -HALF, -1.0, -HALF, 0.0, HALF, 1.0, HALF)

    /** How many eighths of a turn lie between two directions, 0 to 4. */
    fun turn(a: Int, b: Int): Int {
        val d = (a - b + 8) % 8
        return min(d, 8 - d)
    }

    /**
     * An angle's stand-in, 0 up to 8 the way the directions count, exact at
     * each of them and rising between, without trigonometry.
     */
    fun pseudoAngle(x: Double, y: Double): Double {
        val ax = abs(x)
        val ay = abs(y)
        if (ax + ay == 0.0) return 0.0
        val quarter = 2 * ay / (ax + ay)
        if (y <= 0) return if (x >= 0) quarter else 4 - quarter
        return if (x < 0) 4 + quarter else if (quarter == 0.0) 0.0 else 8 - quarter
    }
}

// MARK: - Step A: key stations and the segments between them

/** The network as key stations joined by segments. */
internal class SchematicNetwork(input: PostcardSchematicInput) {
    class Segment(
        /** Its stations' indices, a key station at each end. */
        val stations: List<Int>,
        /** The lines over it, by index, ascending. */
        val lines: List<Int>,
    ) {
        /** How many station distances each step counts for. */
        var weights: List<Double> = emptyList()
        var weight = 0.0
        val first: Int get() = stations[0]
        val last: Int get() = stations[stations.size - 1]
    }

    class Line(
        val input: PostcardSchematicInput.Line,
        /** Its stops' station indices, depots and repeats left out, the same whichever way round they were written. */
        var stops: List<Int>,
        val isRing: Boolean,
    )

    /** One line's run over one segment. */
    class Run(val segment: Int, val isForward: Boolean)

    private class Edge(val a: Int, val b: Int, val lines: MutableList<Int>)

    private class Neighbour(val station: Int, val edge: Int)

    val stations: List<PostcardSchematicInput.Station>
    val lines = mutableListOf<Line>()

    /** How many lines call at each station. */
    val callCounts: IntArray

    /** Whether each station is the end of a line that is no ring. */
    val isTerminus: BooleanArray
    val isKey: BooleanArray
    var segments: MutableList<Segment> = mutableListOf()
        private set

    /** The segments at each station, ascending (only a key station's ends matter). */
    val segmentsAt: List<MutableList<Int>>

    /** Each line's way over the segments, from its first stop. */
    val runs = mutableListOf<List<Run>>()

    /** The middle of the distances between neighbouring stations, in metres. */
    var medianDistance = 1.0
        private set

    private val edges = mutableListOf<Edge>()
    private val edgeIndex = HashMap<Long, Int>()
    private val neighbours: List<MutableList<Neighbour>>

    init {
        val sorted = input.stations.filter { !it.isDepot && it.x.isFinite() && it.y.isFinite() }
            .sortedWith(compareBy({ it.id }, { it.x }, { it.y }))
        val kept = mutableListOf<PostcardSchematicInput.Station>()
        for (station in sorted) if (kept.lastOrNull()?.id != station.id) kept.add(station)
        stations = kept
        callCounts = IntArray(kept.size)
        isTerminus = BooleanArray(kept.size)
        isKey = BooleanArray(kept.size)
        segmentsAt = List(kept.size) { mutableListOf() }
        neighbours = List(kept.size) { mutableListOf() }

        val indices = HashMap<Long, Int>()
        for ((index, station) in kept.withIndex()) indices[station.id] = index
        readLines(input.lines, indices)
        joinEdges()
        findKeyStations()
        traceSegments()
        splitLoops()
        weighSegments()
        followLines()
    }

    private fun readLines(input: List<PostcardSchematicInput.Line>, indices: Map<Long, Int>) {
        for (line in input.sortedBy { it.id }) {
            if (lines.lastOrNull()?.input?.id == line.id) continue
            var stops = mutableListOf<Int>()
            for (id in line.stops) {
                val index = indices[id] ?: continue
                if (stops.lastOrNull() != index) stops.add(index)
            }
            var isRing = line.isRing
            if (isRing) {
                while (stops.size > 1 && stops.first() == stops.last()) stops.removeAt(stops.size - 1)
                isRing = stops.size > 2
            }
            if (isRing) {
                stops = fromLeast(stops)
            } else if (stops.isNotEmpty() && stops.first() > stops.last()) {
                stops.reverse()
            }
            lines.add(Line(line, stops, isRing))
        }
        // A line left with one stop goes nowhere, so it is not drawn.
        for (line in lines) {
            if (line.stops.size < 2) continue
            for (stop in line.stops.toSet()) callCounts[stop] += 1
            if (!line.isRing) {
                isTerminus[line.stops[0]] = true
                isTerminus[line.stops[line.stops.size - 1]] = true
            }
        }
    }

    /** A ring's stops from the least of them, towards its lesser neighbour. */
    private fun fromLeast(stops: List<Int>): MutableList<Int> {
        var start = 0
        for (index in 1 until stops.size) if (stops[index] < stops[start]) start = index
        val count = stops.size
        val forward = stops[(start + 1) % count] <= stops[(start + count - 1) % count]
        return MutableList(count) { stops[(start + (if (forward) it else count - it)) % count] }
    }

    /** The steps of a line: from each stop to the next, round a ring too. */
    private fun steps(line: Line): Int = if (line.stops.size < 2) 0 else if (line.isRing) line.stops.size else line.stops.size - 1

    private fun edgeKey(a: Int, b: Int): Long = min(a, b).toLong() * stations.size + max(a, b)

    private fun joinEdges() {
        for ((index, line) in lines.withIndex()) {
            for (step in 0 until steps(line)) {
                val from = line.stops[step]
                val to = line.stops[(step + 1) % line.stops.size]
                val a = min(from, to)
                val b = max(from, to)
                val known = edgeIndex[edgeKey(a, b)]
                if (known != null) {
                    if (edges[known].lines.last() != index) edges[known].lines.add(index)
                } else {
                    edgeIndex[edgeKey(a, b)] = edges.size
                    neighbours[a].add(Neighbour(b, edges.size))
                    neighbours[b].add(Neighbour(a, edges.size))
                    edges.add(Edge(a, b, mutableListOf(index)))
                }
            }
        }
        for (around in neighbours) around.sortBy { it.station }
        val distances = edges.map { distance(stations[it.a], stations[it.b]) }.filter { it > 0 }.sorted()
        if (distances.isNotEmpty()) medianDistance = distances[(distances.size - 1) / 2]
    }

    private fun distance(a: PostcardSchematicInput.Station, b: PostcardSchematicInput.Station): Double =
        sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))

    private fun findKeyStations() {
        for (index in stations.indices) {
            val around = neighbours[index]
            isKey[index] = if (isTerminus[index] || around.size != 2) {
                true
            } else if (edges[around[0].edge].lines != edges[around[1].edge].lines) {
                true
            } else {
                turnsSharply(index, around[0].station, around[1].station)
            }
        }
        // Where a line turns back on the way it came.
        for (line in lines) {
            val count = line.stops.size
            for (step in 0 until steps(line)) {
                if (!line.isRing && step == 0) continue
                if (line.stops[(step + count - 1) % count] == line.stops[(step + 1) % count]) isKey[line.stops[step]] = true
            }
        }
    }

    /** Whether the way through a station turns by more than 70°. */
    private fun turnsSharply(station: Int, from: Int, to: Int): Boolean {
        val at = stations[station]
        val a = stations[from]
        val b = stations[to]
        val inX = at.x - a.x
        val inY = at.y - a.y
        val outX = b.x - at.x
        val outY = b.y - at.y
        val lengths = sqrt((inX * inX + inY * inY) * (outX * outX + outY * outY))
        // The cosine of 70°.
        return lengths > 0 && inX * outX + inY * outY < 0.3420201433256687 * lengths
    }

    private fun trace(start: Int, first: Neighbour, used: BooleanArray): Segment {
        val chain = mutableListOf(start, first.station)
        var edge = first.edge
        used[edge] = true
        while (!isKey[chain[chain.size - 1]]) {
            val around = neighbours[chain[chain.size - 1]]
            val next = if (around[0].edge == edge) around[1] else around[0]
            edge = next.edge
            used[edge] = true
            chain.add(next.station)
        }
        return Segment(chain, edges[edge].lines)
    }

    private fun traceSegments() {
        segments = mutableListOf()
        val used = BooleanArray(edges.size)
        for (station in stations.indices) {
            if (!isKey[station]) continue
            for (next in neighbours[station]) if (!used[next.edge]) segments.add(trace(station, next, used))
        }
        // A ring with no key station starts at its least one.
        for (station in stations.indices) {
            if (isKey[station] || used[neighbours[station][0].edge]) continue
            isKey[station] = true
            segments.add(trace(station, neighbours[station][0], used))
        }
    }

    /**
     * Makes the middle station a key one of a segment that ends where it
     * began, then of segments joining the same two stations, so that each
     * goes its own way round.
     */
    private fun splitLoops() {
        while (true) {
            val middles = mutableListOf<Int>()
            for (segment in segments) {
                if (segment.stations.size > 2 && segment.first == segment.last) middles.add(segment.stations[segment.stations.size / 2])
            }
            if (middles.isEmpty()) {
                val joined = HashMap<Long, Int>()
                for (segment in segments) joined[edgeKey(segment.first, segment.last)] = (joined[edgeKey(segment.first, segment.last)] ?: 0) + 1
                for (segment in segments) {
                    if (segment.stations.size > 2 && (joined[edgeKey(segment.first, segment.last)] ?: 0) > 1) {
                        middles.add(segment.stations[segment.stations.size / 2])
                    }
                }
            }
            if (middles.isEmpty()) break
            for (middle in middles) isKey[middle] = true
            traceSegments()
        }
    }

    private fun weighSegments() {
        for ((index, segment) in segments.withIndex()) {
            segmentsAt[segment.first].add(index)
            segmentsAt[segment.last].add(index)
        }
        for (segment in segments) {
            val weights = MutableList(segment.stations.size - 1) { 1.0 }
            // The first station out of a large hub stands twice as far, clear
            // of the others round it.
            if (segmentsAt[segment.first].size >= 5) weights[0] = 2.0
            if (segmentsAt[segment.last].size >= 5) weights[weights.size - 1] = 2.0
            segment.weights = weights
            segment.weight = weights.fold(0.0) { sum, weight -> sum + weight }
        }
    }

    private fun followLines() {
        val placeSegment = IntArray(edges.size)
        val placePosition = IntArray(edges.size)
        for ((index, segment) in segments.withIndex()) {
            for (position in 0 until segment.stations.size - 1) {
                val edge = edgeIndex.getValue(edgeKey(segment.stations[position], segment.stations[position + 1]))
                placeSegment[edge] = index
                placePosition[edge] = position
            }
        }
        for (line in lines) {
            // A ring is followed from a key station.
            if (line.isRing) {
                val start = line.stops.indexOfFirst { isKey[it] }
                if (start >= 0) line.stops = line.stops.drop(start) + line.stops.take(start)
            }
            val way = mutableListOf<Run>()
            for (step in 0 until steps(line)) {
                val from = line.stops[step]
                if (!isKey[from]) continue
                val edge = edgeIndex.getValue(edgeKey(from, line.stops[(step + 1) % line.stops.size]))
                way.add(Run(placeSegment[edge], segments[placeSegment[edge]].stations[placePosition[edge]] == from))
            }
            runs.add(way)
        }
    }
}

// MARK: - Step B: the grid and the segments' paths

/**
 * The key stations on a grid of whole cells and each segment's path over it.
 * [fineness] cells make the least distance between two stations.
 */
internal class SchematicRouter(
    private val network: SchematicNetwork,
    val fineness: Int,
    assignsExits: Boolean,
    widened: List<Gap>,
    private val density: PostcardSchematicEngine.Density,
) {
    class Leg(val direction: Int, val length: Int)

    class Path(val legs: List<Leg> = emptyList(), val cost: Long = Long.MAX_VALUE)

    /** The gap after a row, or a column, of the key stations' order. */
    class Gap(val isRow: Boolean, val index: Int)

    /** Each key station's row and column in the order, before the gaps. */
    val rowRanks = IntArray(network.stations.size)
    val columnRanks = IntArray(network.stations.size)
    var rowCount = 0
        private set
    var columnCount = 0
        private set

    /** Each station's cell; only a key station has one. */
    val column = IntArray(network.stations.size)
    val row = IntArray(network.stations.size)

    /** Each segment's legs, from its first station to its last. */
    val paths = Array(network.segments.size) { Path() }

    /** Steps of the grid two segments both take. */
    var overlaps = 0
        private set

    /** The sum of the paths' costs. */
    var cost = 0L
        private set

    private var width = 0
    private var height = 0

    /** The direction each segment should leave its first and its last station in, or -1. */
    private val firstExits = IntArray(network.segments.size) { -1 }
    private val lastExits = IntArray(network.segments.size) { -1 }

    // What is on the grid now, by cell.
    private var station = IntArray(0)
    private var stationNear = IntArray(0)
    private var covered = IntArray(0)
    private var near = IntArray(0)

    /** Diagonal steps by the cell at their upper left: [falling] runs down to the right, [rising] up to the right. */
    private var falling = IntArray(0)
    private var rising = IntArray(0)

    init {
        placeStations(widened)
        if (assignsExits) assignExits()
        route()
    }

    // MARK: The grid

    /**
     * Puts each key station in a row and a column in the order it lies in
     * from the north and the west, then widens the gaps until every segment
     * has room for its stations.
     */
    private fun placeStations(widened: List<Gap>) {
        val keys = network.stations.indices.filter { network.isKey[it] }
        if (keys.isEmpty()) return
        val stations = network.stations
        val rowStarts = mutableListOf<Double>()
        val columnStarts = mutableListOf<Double>()
        for (key in keys.sortedWith(compareBy({ stations[it].y }, { stations[it].x }, { it }))) {
            if (rowStarts.isEmpty() || stations[key].y - rowStarts.last() >= 150) rowStarts.add(stations[key].y)
            row[key] = rowStarts.size - 1
        }
        val rowsTaken = mutableListOf<Int>()
        for (key in keys.sortedWith(compareBy({ stations[it].x }, { stations[it].y }, { it }))) {
            // Two stations never share a cell: the second starts a column.
            if (columnStarts.isEmpty() || stations[key].x - columnStarts.last() >= 150 || row[key] in rowsTaken) {
                columnStarts.add(stations[key].x)
                rowsTaken.clear()
            }
            column[key] = columnStarts.size - 1
            rowsTaken.add(row[key])
        }
        val rowGaps = gaps(rowStarts)
        val columnGaps = gaps(columnStarts)
        for (key in keys) {
            if (network.segmentsAt[key].size < 5) continue
            for (gap in listOf(row[key] - 1, row[key])) if (gap in rowGaps.indices) rowGaps[gap] = max(rowGaps[gap], 3)
            for (gap in listOf(column[key] - 1, column[key])) if (gap in columnGaps.indices) columnGaps[gap] = max(columnGaps[gap], 3)
        }
        for (gap in widened) {
            if (gap.isRow) rowGaps[gap.index] += fineness else columnGaps[gap.index] += fineness
        }
        widen(rowGaps, columnGaps)
        for (key in keys) {
            rowRanks[key] = row[key]
            columnRanks[key] = column[key]
        }
        rowCount = rowStarts.size
        columnCount = columnStarts.size

        // Room round the grid for the ways round.
        val border = 6 * fineness + 2
        val rows = mutableListOf(border)
        val columns = mutableListOf(border)
        for (gap in rowGaps) rows.add(rows.last() + gap)
        for (gap in columnGaps) columns.add(columns.last() + gap)
        for (key in keys) {
            row[key] = rows[row[key]]
            column[key] = columns[column[key]]
        }
        width = columns.last() + border + 1
        height = rows.last() + border + 1
        station = IntArray(width * height) { -1 }
        stationNear = IntArray(width * height)
        covered = IntArray(width * height)
        near = IntArray(width * height)
        falling = IntArray(width * height)
        rising = IntArray(width * height)
        for (key in keys) {
            station[row[key] * width + column[key]] = key
            stamp(stationNear, column[key], row[key], fineness, 1)
        }
    }

    /** The cells between neighbouring rows (or columns): their distance in the network's usual station distances, 1 to 4 of them. */
    private fun gaps(starts: List<Double>): IntArray {
        if (starts.size < 2) return IntArray(0)
        return IntArray(starts.size - 1) { index ->
            val cells = floor(fineness.toDouble() * (starts[index + 1] - starts[index]) / network.medianDistance + 0.5)
            min(max(cells, 1.0), (4 * fineness).toDouble()).toInt()
        }
    }

    /**
     * Widens, a cell at a time, the gap that gives the most segments still
     * too short more length (the narrowest of those), until none is.
     */
    private fun widen(rowGaps: IntArray, columnGaps: IntArray) {
        for (round in 0 until 400 * fineness) {
            val rowNeeds = IntArray(rowGaps.size)
            val columnNeeds = IntArray(columnGaps.size)
            var isShort = false
            for (segment in network.segments) {
                val a = segment.first
                val b = segment.last
                val columns = min(column[a], column[b]) until max(column[a], column[b])
                val rows = min(row[a], row[b]) until max(row[a], row[b])
                var across = 0
                var down = 0
                for (gap in columns) across += columnGaps[gap]
                for (gap in rows) down += rowGaps[gap]
                val length = max(across, down).toDouble() + 0.41421356237309515 * min(across, down).toDouble()
                if (length + 1e-9 >= segment.weight * fineness.toDouble() || (columns.isEmpty() && rows.isEmpty())) continue
                isShort = true
                // Along the way the segment really runs, so a line down an
                // island stays one.
                val from = network.stations[a]
                val to = network.stations[b]
                if (rows.isEmpty() || (!columns.isEmpty() && abs(to.x - from.x) >= abs(to.y - from.y))) {
                    for (gap in columns) columnNeeds[gap] += 1
                } else {
                    for (gap in rows) rowNeeds[gap] += 1
                }
            }
            if (!isShort) break
            var most = 0
            var narrowest = 0
            var choice = 0
            for ((index, need) in columnNeeds.withIndex()) {
                if (need > most || (need == most && need > 0 && columnGaps[index] < narrowest)) {
                    most = need
                    narrowest = columnGaps[index]
                    choice = index
                }
            }
            for ((index, need) in rowNeeds.withIndex()) {
                if (need > most || (need == most && need > 0 && rowGaps[index] < narrowest)) {
                    most = need
                    narrowest = rowGaps[index]
                    choice = columnGaps.size + index
                }
            }
            if (choice < columnGaps.size) columnGaps[choice] += 1 else rowGaps[choice - columnGaps.size] += 1
        }
    }

    // MARK: The ways out of a hub

    /**
     * Gives each segment at a key station of three to eight its own way out,
     * keeping the order they lie in round it, with the least turning in all;
     * of equals, the first in the directions' order.
     */
    private fun assignExits() {
        for (key in network.stations.indices) {
            val around = network.segmentsAt[key]
            if (!network.isKey[key] || around.size !in 3..8) continue
            val wanted = around.map { segment ->
                val other = otherEnd(segment, key)
                Pair(Octilinear.pseudoAngle((column[other] - column[key]).toDouble(), (row[other] - row[key]).toDouble()), segment)
            }.sortedWith(compareBy({ it.first }, { it.second }))
            var best = emptyList<Int>()
            var bestCost = Double.POSITIVE_INFINITY
            for (mask in 0 until 256) {
                if (Integer.bitCount(mask) != around.size) continue
                val ways = (0 until 8).filter { (mask shr it) and 1 == 1 }
                for (shift in ways.indices) {
                    val choice = wanted.indices.map { ways[(it + shift) % ways.size] }
                    var cost = 0.0
                    for ((index, way) in choice.withIndex()) {
                        val turned = abs(wanted[index].first - way.toDouble())
                        cost += min(turned, 8 - turned)
                    }
                    if (cost < bestCost - 1e-9 || (cost < bestCost + 1e-9 && precedes(choice, best))) {
                        best = choice
                        bestCost = cost
                    }
                }
            }
            for ((index, want) in wanted.withIndex()) {
                if (network.segments[want.second].first == key) firstExits[want.second] = best[index] else lastExits[want.second] = best[index]
            }
        }
    }

    /** Whether [a] comes before [b], element by element. */
    private fun precedes(a: List<Int>, b: List<Int>): Boolean {
        for (index in 0 until min(a.size, b.size)) if (a[index] != b[index]) return a[index] < b[index]
        return a.size < b.size
    }

    private fun otherEnd(segment: Int, key: Int): Int {
        val chain = network.segments[segment]
        return if (chain.first == key) chain.last else chain.first
    }

    // MARK: The paths

    private fun route() {
        val segments = network.segments
        val order = segments.indices.sortedWith(compareBy({ -segments[it].lines.size }, { -segments[it].stations.size }, { it }))
        for (segment in order) {
            paths[segment] = bestPath(segment)
            mark(segment, 1)
        }
        // Taken up and laid again, now that the others are there.
        for (round in 0 until 4) {
            var changed = false
            for (segment in order) {
                mark(segment, -1)
                val old = price(paths[segment].legs, segment, Long.MAX_VALUE)
                val new = bestPath(segment)
                if (new.cost < old) {
                    paths[segment] = new
                    changed = true
                }
                mark(segment, 1)
            }
            if (!changed) break
        }
        for (segment in order) {
            mark(segment, -1)
            cost += price(paths[segment].legs, segment, Long.MAX_VALUE)
            mark(segment, 1)
        }
        countOverlaps()
    }

    /**
     * The cheapest of a segment's ways: straight, or one leg level or upright
     * between two at 45° or the other way about; only when those meet
     * something, the same with a push of 1 to 6 stations' distance out of
     * either end or both.
     */
    private fun bestPath(segment: Int): Path {
        val from = network.segments[segment].first
        val to = network.segments[segment].last
        val x = column[to] - column[from]
        val y = row[to] - row[from]
        var best = Path()
        fun consider(proposed: List<Leg>) {
            val legs = joined(proposed) ?: return
            val cost = price(legs, segment, best.cost)
            if (cost < best.cost) best = Path(legs, cost)
        }
        val long = max(abs(x), abs(y))
        val short = min(abs(x), abs(y))
        for (first in 0..(long - short)) consider(straightFirst(x, y, first))
        for (first in 1 until short) consider(slantFirst(x, y, first))
        if (best.cost < TROUBLE) return best
        for (push in 1..6) {
            val length = push * fineness
            for (direction in 0 until 8) {
                val out = listOf(Leg(direction, length))
                val back = listOf(Leg((direction + 4) % 8, length))
                val restX = x - Octilinear.dx[direction] * length
                val restY = y - Octilinear.dy[direction] * length
                val rest = max(abs(restX), abs(restY)) - min(abs(restX), abs(restY))
                for (first in if (rest == 0) listOf(0) else listOf(0, rest)) {
                    consider(out + straightFirst(restX, restY, first))
                    consider(straightFirst(restX, restY, first) + out)
                }
                for (first in if (long == short) listOf(0) else listOf(0, long - short)) {
                    consider(out + straightFirst(x, y, first) + back)
                }
            }
        }
        // Nothing keeps to the gentle turns: the plain way.
        if (best.legs.isEmpty()) best = Path(straightFirst(x, y, long - short).filter { it.length > 0 }, best.cost)
        return best
    }

    private fun straightWay(x: Int, y: Int): Int = if (abs(x) >= abs(y)) (if (x > 0) 0 else 4) else if (y < 0) 2 else 6

    private fun slantWay(x: Int, y: Int): Int = if (x > 0) (if (y < 0) 1 else 7) else if (y < 0) 3 else 5

    /** [first] cells level or upright, the whole slant, then the rest. */
    private fun straightFirst(x: Int, y: Int, first: Int): List<Leg> {
        val long = max(abs(x), abs(y))
        val short = min(abs(x), abs(y))
        val straight = straightWay(x, y)
        return listOf(Leg(straight, first), Leg(slantWay(x, y), short), Leg(straight, long - short - first))
    }

    /** [first] cells of the slant, the whole straight, then the rest of it. */
    private fun slantFirst(x: Int, y: Int, first: Int): List<Leg> {
        val long = max(abs(x), abs(y))
        val short = min(abs(x), abs(y))
        val slant = slantWay(x, y)
        return listOf(Leg(slant, first), Leg(straightWay(x, y), long - short), Leg(slant, short - first))
    }

    /**
     * [legs] without the empty ones and with those in one direction made one;
     * `null` when any two turn by more than 90°, or none is left.
     */
    private fun joined(legs: List<Leg>): List<Leg>? {
        val result = mutableListOf<Leg>()
        for (leg in legs) {
            if (leg.length <= 0) continue
            val last = result.lastOrNull()
            if (last != null) {
                if (last.direction == leg.direction) {
                    result[result.size - 1] = Leg(last.direction, last.length + leg.length)
                    continue
                }
                if (Octilinear.turn(last.direction, leg.direction) > 2) return null
            }
            result.add(leg)
        }
        return result.ifEmpty { null }
    }

    /**
     * What a path costs: 10 for every crossing, more on another station or
     * along another segment, 1 for coming near; then, worth less than any of
     * those, its bends and its length. Gives up past [limit].
     */
    private fun price(legs: List<Leg>, segment: Int, limit: Long): Long {
        val from = network.segments[segment].first
        val to = network.segments[segment].last
        val endX = column[to]
        val endY = row[to]
        val startX = column[from]
        val startY = row[from]
        var x = startX
        var y = startY
        var cost = 0L
        var touches = 0L
        // Round its own ends a segment is always near the others there.
        val clear = 2 * fineness
        for ((index, leg) in legs.withIndex()) {
            cost += leg.length * (if (leg.direction % 2 == 0) 2 else 3)
            if (index > 0) cost += if (Octilinear.turn(legs[index - 1].direction, leg.direction) == 1) 25 else 60
            if (leg.length < fineness && network.segments[segment].lines.size > 1) cost += 30
            val dx = Octilinear.dx[leg.direction]
            val dy = Octilinear.dy[leg.direction]
            for (step in 0 until leg.length) {
                if (dx != 0 && dy != 0) {
                    val corner = min(y, y + dy) * width + min(x, x + dx)
                    cost += (if (dx == dy) rising[corner] else falling[corner]) * CROSSING
                }
                x += dx
                y += dy
                if (x == endX && y == endY) continue
                val cell = y * width + x
                if (station[cell] >= 0) cost += 3 * CROSSING
                cost += covered[cell] * CROSSING
                val offStart = max(abs(x - startX), abs(y - startY))
                val offEnd = max(abs(x - endX), abs(y - endY))
                if (offStart > clear && offEnd > clear) touches += near[cell]
                val others = stationNear[cell] - (if (offStart <= fineness) 1 else 0) - (if (offEnd <= fineness) 1 else 0)
                if (others > 0) cost += others * 300L
            }
            if (cost >= limit) return cost
        }
        cost += (touches + 2 * fineness) / (3 * fineness) * TROUBLE
        if (legs.isEmpty()) return cost
        val outWay = legs[0].direction
        val inWay = (legs[legs.size - 1].direction + 4) % 8
        if (firstExits[segment] >= 0) cost += Octilinear.turn(outWay, firstExits[segment]) * 90
        if (lastExits[segment] >= 0) cost += Octilinear.turn(inWay, lastExits[segment]) * 90
        cost += turning(from, outWay, segment) + turning(to, inWay, segment)
        return cost
    }

    /** What the lines' turns at a key station cost, from this segment into each other one laid that shares a line with it. */
    private fun turning(key: Int, direction: Int, segment: Int): Long {
        var cost = 0L
        for (other in network.segmentsAt[key]) {
            val legs = paths[other].legs
            if (other == segment || legs.isEmpty()) continue
            val way = if (network.segments[other].first == key) legs[0].direction else (legs[legs.size - 1].direction + 4) % 8
            val apart = Octilinear.turn(direction, way)
            if (apart == 0) cost += 2 * CROSSING
            if (network.segments[segment].lines.none { it in network.segments[other].lines }) continue
            when (apart) {
                3 -> cost += 25
                2 -> cost += 100
                1 -> cost += 400
            }
        }
        return cost
    }

    /** Puts a segment's path on the grid, or takes it off. */
    private fun mark(segment: Int, change: Int) {
        var x = column[network.segments[segment].first]
        var y = row[network.segments[segment].first]
        // Lines side by side are wider than one.
        val extra = (network.segments[segment].lines.size - 1).toDouble() * density.lineSpacing / 2
        val reach = fineness + floor(extra * fineness.toDouble() / density.minimumSpacing).toInt()
        val legs = paths[segment].legs
        for ((index, leg) in legs.withIndex()) {
            val dx = Octilinear.dx[leg.direction]
            val dy = Octilinear.dy[leg.direction]
            for (step in 0 until leg.length) {
                if (dx != 0 && dy != 0) {
                    val corner = min(y, y + dy) * width + min(x, x + dx)
                    if (dx == dy) falling[corner] += change else rising[corner] += change
                }
                x += dx
                y += dy
                if (index == legs.size - 1 && step == leg.length - 1) continue
                covered[y * width + x] += change
                stamp(near, x, y, reach, change)
            }
        }
    }

    private fun stamp(field: IntArray, x: Int, y: Int, reach: Int, change: Int) {
        for (cellY in max(y - reach, 0)..min(y + reach, height - 1)) {
            for (cellX in max(x - reach, 0)..min(x + reach, width - 1)) field[cellY * width + cellX] += change
        }
    }

    private fun countOverlaps() {
        // Each step by its lesser cell and its way: level, falling, upright,
        // rising.
        val taken = BooleanArray(width * height * 4)
        for ((index, segment) in network.segments.withIndex()) {
            var x = column[segment.first]
            var y = row[segment.first]
            for (leg in paths[index].legs) {
                val dx = Octilinear.dx[leg.direction]
                val dy = Octilinear.dy[leg.direction]
                for (count in 0 until leg.length) {
                    val isBackward = leg.direction in 3..6
                    val cell = if (isBackward) (y + dy) * width + x + dx else y * width + x
                    val step = cell * 4 + leg.direction % 4
                    if (taken[step]) overlaps += 1
                    taken[step] = true
                    x += dx
                    y += dy
                }
            }
        }
    }

    private companion object {
        /** A path dearer than this meets another or comes too near one. */
        const val TROUBLE = 1_000L
        const val CROSSING = 10 * TROUBLE
    }
}

// MARK: - Steps C and D: what is drawn

/**
 * A shape's extent across the four ways the map's edges run: along x, y,
 * x + y and x - y. Two shapes whose edges all run those ways are apart
 * exactly when one of the four tells them apart.
 */
internal class SchematicZone(
    val minX: Double,
    val maxX: Double,
    val minY: Double,
    val maxY: Double,
    private val minSum: Double,
    private val maxSum: Double,
    private val minDifference: Double,
    private val maxDifference: Double,
) {
    fun overlaps(other: SchematicZone): Boolean =
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY &&
            minSum < other.maxSum && other.minSum < maxSum &&
            minDifference < other.maxDifference && other.minDifference < maxDifference

    companion object {
        /** A plate [width] by [height] about ([x], [y]), upright or turned to climb by 45°. */
        fun plate(x: Double, y: Double, width: Double, height: Double, isSlanted: Boolean): SchematicZone {
            val w = width / 2
            val h = height / 2
            val level = if (isSlanted) Octilinear.HALF * (w + h) else w
            val upright = if (isSlanted) level else h
            val sum = if (isSlanted) 2 * Octilinear.HALF * h else w + h
            val difference = if (isSlanted) 2 * Octilinear.HALF * w else sum
            return SchematicZone(
                x - level, x + level, y - upright, y + upright,
                x + y - sum, x + y + sum, x - y - difference, x - y + difference,
            )
        }

        /** A stroke from [a] to [b] with [pad] on every side. */
        fun stroke(a: ScreenPoint, b: ScreenPoint, pad: Double): SchematicZone {
            val slanted = pad * 2 * Octilinear.HALF
            return SchematicZone(
                min(a.x, b.x) - pad, max(a.x, b.x) + pad, min(a.y, b.y) - pad, max(a.y, b.y) + pad,
                min(a.x + a.y, b.x + b.y) - slanted, max(a.x + a.y, b.x + b.y) + slanted,
                min(a.x - a.y, b.x - b.y) - slanted, max(a.x - a.y, b.x - b.y) + slanted,
            )
        }
    }
}

/** One layout, fitted to the map and drawn. */
internal class SchematicDrawing(
    private val network: SchematicNetwork,
    private val router: SchematicRouter,
    private val density: PostcardSchematicEngine.Density,
    private val mapWidth: Double,
    private val mapHeight: Double,
) {
    val strokes = mutableListOf<PostcardSchematicResult.Stroke>()
    val dots = mutableListOf<PostcardSchematicResult.Dot>()
    val badges = mutableListOf<PostcardSchematicResult.Badge>()
    val labels = mutableListOf<PostcardSchematicResult.Label>()
    var bounds = ScreenFrame(0.0, 0.0, 0.0, 0.0)
        private set
    var violations = 0
        private set

    /** Ends and interchanges left without a name. */
    val unnamed = mutableListOf<Int>()

    /** The lines' extent, in cells. */
    var gridWidth = 0.0
        private set
    var gridHeight = 0.0
        private set

    /** Each station's middle, and the direction of the line through it. */
    private val places = Array(network.stations.size) { ScreenPoint(mapWidth / 2, mapHeight / 2) }
    private val ways = IntArray(network.stations.size)

    /** Half the length of each station's capsule. */
    private val reaches = DoubleArray(network.stations.size)

    /** Each segment's bends, its ends included, and its legs' directions. */
    private var bends: List<List<ScreenPoint>> = emptyList()
    private val directions = mutableListOf<List<Int>>()

    /**
     * Each length of leader tried and whether it is one over a line: the short
     * ones first, those over lines after the others.
     */
    private val leaders = (4..density.leaderLimit.toInt() step 2).map { Pair(false, it.toDouble()) }.let { short ->
        if (!density.leadsOverLines) return@let short
        val far = density.leaderLimit.toInt() + 2..PostcardSchematicEngine.FAR_LEADER_LIMIT.toInt() step 2
        short + short.map { (_, length) -> Pair(true, length) } + far.flatMap { listOf(Pair(false, it.toDouble()), Pair(true, it.toDouble())) }
    }

    private val strokeZones = mutableListOf<SchematicZone>()
    private val dotZones = mutableListOf<SchematicZone>()
    private val plateZones = mutableListOf<SchematicZone>()

    init {
        if (network.stations.isNotEmpty()) {
            fit()
            spreadStations()
            slideStations()
            drawStrokes()
            drawDots()
            placeHubNamesAndBadges()
            nameOthers()
            measureBounds()
            violations += router.overlaps + tooClose()
        }
    }

    /** Fewer broken rules, then fewer ends and interchanges unnamed, then the plainer paths. */
    fun isBetter(other: SchematicDrawing): Boolean {
        if (violations != other.violations) return violations < other.violations
        if (unnamed.size != other.unnamed.size) return unnamed.size < other.unnamed.size
        return router.cost < other.router.cost
    }

    val isComplete: Boolean get() = violations == 0 && unnamed.isEmpty()

    /** The gaps on the four sides of a key station. */
    fun gaps(station: Int): List<SchematicRouter.Gap> {
        if (!network.isKey[station]) return emptyList()
        val row = router.rowRanks[station]
        val column = router.columnRanks[station]
        val gaps = mutableListOf<SchematicRouter.Gap>()
        if (row > 0) gaps.add(SchematicRouter.Gap(true, row - 1))
        if (row < router.rowCount - 1) gaps.add(SchematicRouter.Gap(true, row))
        if (column > 0) gaps.add(SchematicRouter.Gap(false, column - 1))
        if (column < router.columnCount - 1) gaps.add(SchematicRouter.Gap(false, column))
        return gaps
    }

    // MARK: On the map

    /**
     * Fits the grid into the map: with room round it for names while the
     * stations keep their distance, with less when they would not.
     */
    private fun fit() {
        var minX = Int.MAX_VALUE
        var maxX = Int.MIN_VALUE
        var minY = Int.MAX_VALUE
        var maxY = Int.MIN_VALUE
        val corners = mutableListOf<List<Pair<Int, Int>>>()
        for ((index, segment) in network.segments.withIndex()) {
            var x = router.column[segment.first]
            var y = router.row[segment.first]
            val points = mutableListOf(Pair(x, y))
            for (leg in router.paths[index].legs) {
                x += Octilinear.dx[leg.direction] * leg.length
                y += Octilinear.dy[leg.direction] * leg.length
                points.add(Pair(x, y))
            }
            corners.add(points)
            directions.add(router.paths[index].legs.map { it.direction })
        }
        val keys = network.stations.indices.filter { network.isKey[it] }
        for ((x, y) in corners.flatten() + keys.map { Pair(router.column[it], router.row[it]) }) {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
        gridWidth = (maxX - minX).toDouble()
        gridHeight = (maxY - minY).toDouble()
        fun scale(marginX: Double, marginY: Double): Double =
            min((mapWidth - 2 * marginX) / max(gridWidth, 1.0), (mapHeight - 2 * marginY) / max(gridHeight, 1.0))
        val least = density.minimumSpacing * 1.02 / router.fineness.toDouble()
        var cell = scale(36.0, 28.0)
        if (cell < least) cell = max(cell, min(least, scale(18.0, 16.0)))
        // A tiny network is not blown up past this, nor a crowded one folded
        // past a point of nothing.
        cell = max(min(cell, 64 / router.fineness.toDouble()), 0.01)
        val left = (mapWidth - gridWidth * cell) / 2
        val top = (mapHeight - gridHeight * cell) / 2
        fun point(x: Int, y: Int) = ScreenPoint(left + (x - minX).toDouble() * cell, top + (y - minY).toDouble() * cell)
        bends = corners.map { points -> points.map { point(it.first, it.second) } }
        for (key in keys) places[key] = point(router.column[key], router.row[key])
    }

    /** The point [distance] along [segment], and its leg's direction. */
    private fun pointOn(segment: Int, distance: Double): Pair<ScreenPoint, Int> {
        val points = bends[segment]
        var left = distance
        for (leg in 0 until points.size - 1) {
            val length = distance(points[leg], points[leg + 1])
            if (left <= length || leg == points.size - 2) {
                val way = directions[segment][leg]
                return Pair(ScreenPoint(points[leg].x + Octilinear.unitX[way] * left, points[leg].y + Octilinear.unitY[way] * left), way)
            }
            left -= length
        }
        return Pair(points[0], 0)
    }

    private fun lengthOf(segment: Int): Double {
        var length = 0.0
        for (leg in 0 until bends[segment].size - 1) length += distance(bends[segment][leg], bends[segment][leg + 1])
        return length
    }

    /** Spreads each segment's stations over its path by their weights. */
    private fun spreadStations() {
        for ((index, segment) in network.segments.withIndex()) {
            if (segment.stations.size < 3) continue
            val unit = lengthOf(index) / segment.weight
            var along = 0.0
            for (position in 1 until segment.stations.size - 1) {
                along += segment.weights[position - 1] * unit
                val (place, way) = pointOn(index, along)
                places[segment.stations[position]] = place
                ways[segment.stations[position]] = way
            }
        }
        // A key station's line is that of the segment with the most lines.
        for (key in network.stations.indices) {
            if (!network.isKey[key]) continue
            var most = 0
            for (segment in network.segmentsAt[key]) {
                if (network.segments[segment].lines.size > most) {
                    most = network.segments[segment].lines.size
                    ways[key] = leaving(segment, network.segments[segment].first == key)
                }
            }
        }
    }

    /** The direction a segment leaves its first station in, or its last one back. */
    private fun leaving(segment: Int, isForward: Boolean): Int {
        val legs = directions[segment]
        return if (isForward) legs[0] else (legs[legs.size - 1] + 4) % 8
    }

    /**
     * Slides a station that stands too near another, or on another segment,
     * along its own by up to 45% of the distance to the next.
     */
    private fun slideStations() {
        val least = density.minimumSpacing
        for (round in 0 until 3) {
            var moved = false
            for ((index, segment) in network.segments.withIndex()) {
                if (segment.stations.size < 3) continue
                val unit = lengthOf(index) / segment.weight
                var along = 0.0
                for (position in 1 until segment.stations.size - 1) {
                    along += segment.weights[position - 1] * unit
                    val station = segment.stations[position]
                    var best = troubleAt(places[station], station, index, least)
                    if (best == 0) continue
                    for (step in 1..9) {
                        for (side in SIDES) {
                            val (place, way) = pointOn(index, along + side * step.toDouble() * 0.05 * unit)
                            val left = troubleAt(place, station, index, least)
                            if (left < best) {
                                best = left
                                places[station] = place
                                ways[station] = way
                                moved = true
                            }
                        }
                        if (best == 0) break
                    }
                }
            }
            if (!moved) break
        }
    }

    /**
     * How badly a station would stand at [place]: 2 for each other one too
     * near, 1 for each segment not its own it would seem to be on.
     */
    private fun troubleAt(place: ScreenPoint, station: Int, segment: Int, least: Double): Int {
        var trouble = 0
        for (other in places.indices) {
            if (other == station) continue
            val dx = places[other].x - place.x
            val dy = places[other].y - place.y
            if (dx * dx + dy * dy < (least + 1e-6) * (least + 1e-6)) trouble += 2
        }
        for (other in bends.indices) {
            if (other == segment) continue
            val clear = density.hubDotRadius + density.hubDotEdge + density.sharedLineWidth / 2 +
                (network.segments[other].lines.size - 1).toDouble() * density.lineSpacing / 2
            for (leg in 0 until bends[other].size - 1) {
                if (distanceToLeg(place, bends[other][leg], bends[other][leg + 1]) < clear) {
                    trouble += 1
                    break
                }
            }
        }
        return trouble
    }

    private fun tooClose(): Int {
        var pairs = 0
        for (a in places.indices) {
            for (b in a + 1 until places.size) if (distance(places[a], places[b]) < density.minimumSpacing - 1e-6) pairs += 1
        }
        return pairs
    }

    // MARK: Step C: the lines side by side

    /**
     * Whether each segment's lines are counted off to the left of the way
     * back over it rather than the way out: of the way that runs east, or
     * due north; and where lines run on side by side into the next segment,
     * of the same way through both, so that they never change sides.
     */
    private fun reversedSegments(): BooleanArray {
        val segments = network.segments
        val isReversed = BooleanArray(segments.size)
        val isSet = BooleanArray(segments.size)
        for (start in segments.indices) {
            if (isSet[start]) continue
            val from = bends[start].first()
            val to = bends[start].last()
            isReversed[start] = if (abs(to.x - from.x) > 1e-6) to.x < from.x else to.y > from.y
            isSet[start] = true
            val queue = mutableListOf(start)
            var head = 0
            while (head < queue.size) {
                val segment = queue[head]
                head += 1
                if (segments[segment].lines.size < 2) continue
                for ((end, key) in listOf(Pair(0, segments[segment].first), Pair(1, segments[segment].last))) {
                    for (next in network.segmentsAt[key]) {
                        if (isSet[next]) continue
                        val shared = segments[next].lines.count { it in segments[segment].lines }
                        if (shared < 2) continue
                        // Out of one at its last station, into the next at
                        // its first: the same way through both.
                        val runsOn = (end == 1) == (segments[next].first == key)
                        isReversed[next] = if (runsOn) isReversed[segment] else !isReversed[segment]
                        isSet[next] = true
                        queue.add(next)
                    }
                }
            }
        }
        return isReversed
    }

    private fun drawStrokes() {
        val isReversed = reversedSegments()
        val shared = network.segments.any { it.lines.size > 1 }
        val lineWidth = if (shared) density.sharedLineWidth else density.singleLineWidth
        for ((index, line) in network.lines.withIndex()) {
            val drawn = HashSet<Int>()
            var legs = mutableListOf<StrokeLeg>()
            var isWhole = true
            fun finish(isClosed: Boolean) {
                stroke(line.input, legs, lineWidth, isClosed)?.let(strokes::add)
                legs = mutableListOf()
            }
            for (run in network.runs[index]) {
                // A line back over its own way is drawn there once.
                if (!drawn.add(run.segment)) {
                    finish(false)
                    isWhole = false
                    continue
                }
                val lines = network.segments[run.segment].lines
                val rank = max(lines.indexOf(index), 0).toDouble() - (lines.size - 1).toDouble() / 2
                val offset = rank * density.lineSpacing * (if (isReversed[run.segment] == run.isForward) -1 else 1)
                val points = bends[run.segment]
                val legWays = directions[run.segment]
                for (position in legWays.indices) {
                    val leg = if (run.isForward) position else legWays.size - 1 - position
                    legs.add(
                        StrokeLeg(
                            from = if (run.isForward) points[leg] else points[leg + 1],
                            to = if (run.isForward) points[leg + 1] else points[leg],
                            direction = if (run.isForward) legWays[leg] else (legWays[leg] + 4) % 8,
                            offset = offset,
                            lines = lines.size,
                        ),
                    )
                }
            }
            finish(line.isRing && isWhole)
        }
        for (stroke in strokes) {
            for (index in 1 until stroke.points.size) {
                strokeZones.add(SchematicZone.stroke(stroke.points[index - 1], stroke.points[index], stroke.width / 2))
            }
            if (stroke.isClosed) strokeZones.add(SchematicZone.stroke(stroke.points.last(), stroke.points.first(), stroke.width / 2))
        }
    }

    /**
     * One leg of a line's stroke: the middle of its segment there, and how
     * far to the left of it, as it runs, the line stands.
     */
    private class StrokeLeg(val from: ScreenPoint, val to: ScreenPoint, val direction: Int, val offset: Double, val lines: Int) {
        /** [point] moved to the line's side: left of (x, y) on a map whose y runs down is (y, -x). */
        fun aside(point: ScreenPoint) =
            ScreenPoint(point.x + Octilinear.unitY[direction] * offset, point.y - Octilinear.unitX[direction] * offset)
    }

    private fun stroke(line: PostcardSchematicInput.Line, legs: List<StrokeLeg>, width: Double, isClosed: Boolean): PostcardSchematicResult.Stroke? {
        if (legs.isEmpty()) return null
        val points = mutableListOf<ScreenPoint>()
        val counts = mutableListOf<Int>()
        if (!isClosed) {
            points.add(legs.first().aside(legs.first().from))
            counts.add(0)
        }
        for (index in (if (isClosed) 0 else 1) until legs.size) {
            val a = legs[(index + legs.size - 1) % legs.size]
            val b = legs[index]
            for (point in joint(a, b)) {
                points.add(point)
                counts.add(max(a.lines, b.lines))
            }
        }
        if (!isClosed) {
            points.add(legs.last().aside(legs.last().to))
            counts.add(0)
        }
        // Each corner takes no more than half of the shorter side by it.
        val count = points.size
        val radii = points.indices.map { index ->
            if (counts[index] == 0) {
                0.0
            } else {
                val before = distance(points[index], points[(index + count - 1) % count])
                val after = distance(points[index], points[(index + 1) % count])
                min(PostcardSchematicEngine.cornerRadius(counts[index], density.lineSpacing), min(before, after) / 2)
            }
        }
        return PostcardSchematicResult.Stroke(line.id, line.rgb, width, points, radii, isClosed)
    }

    /**
     * The points that lead a stroke from leg [a] into leg [b]: where their
     * sides meet; for one straight on that changes its place among the
     * others, a short step at 45°; none where nothing changes.
     */
    private fun joint(a: StrokeLeg, b: StrokeLeg): List<ScreenPoint> {
        val ax = Octilinear.unitX[a.direction]
        val ay = Octilinear.unitY[a.direction]
        val bx = Octilinear.unitX[b.direction]
        val by = Octilinear.unitY[b.direction]
        val from = a.aside(b.from)
        val to = b.aside(b.from)
        val turn = Octilinear.turn(a.direction, b.direction)
        if (turn == 0) {
            val step = abs(b.offset - a.offset)
            if (step < 1e-9) return emptyList()
            return listOf(
                ScreenPoint(from.x - ax * step / 2, from.y - ay * step / 2),
                ScreenPoint(to.x + ax * step / 2, to.y + ay * step / 2),
            )
        }
        if (turn == 4) return if (distance(from, to) < 1e-9) listOf(from) else listOf(from, to)
        val along = ((to.x - from.x) * by - (to.y - from.y) * bx) / (ax * by - ay * bx)
        return listOf(ScreenPoint(from.x + ax * along, from.y + ay * along))
    }

    // MARK: Step D: dots, badges and names

    private fun drawDots() {
        for ((index, station) in network.stations.withIndex()) {
            val lines = network.callCounts[index]
            var bundle = 0
            if (network.isKey[index]) {
                for (segment in network.segmentsAt[index]) bundle = max(bundle, network.segments[segment].lines.size)
            } else {
                bundle = lines
            }
            // Lines that only cross make a short capsule, not a plain dot.
            reaches[index] = (max(bundle, min(lines, 2)) - 1).toDouble() * density.lineSpacing / 2
            if (reaches[index] < 0) reaches[index] = 0.0
            val place = places[index]
            val reach = reaches[index]
            val acrossX = Octilinear.unitY[ways[index]] * reach
            val acrossY = -Octilinear.unitX[ways[index]] * reach
            val dot = PostcardSchematicResult.Dot(
                station.id, ScreenPoint(place.x + acrossX, place.y + acrossY), ScreenPoint(place.x - acrossX, place.y - acrossY), lines,
                isHub = lines > 1 || density.ranksHubs && network.isTerminus[index],
            )
            dots.add(dot)
            dotZones.add(SchematicZone.stroke(dot.from, dot.to, density.hubDotRadius + density.hubDotEdge / 2))
        }
    }

    /** How far a station's mark reaches from its middle in a direction. */
    private fun reachOf(station: Int, direction: Int): Double {
        val across = abs(
            Octilinear.unitX[direction] * Octilinear.unitY[ways[station]] - Octilinear.unitY[direction] * Octilinear.unitX[ways[station]],
        )
        return across * reaches[station] + density.hubDotRadius + density.hubDotEdge / 2
    }

    private fun isInside(zone: SchematicZone): Boolean {
        val inset = PostcardSchematicEngine.EDGE_INSET
        return zone.minX >= inset && zone.minY >= inset && zone.maxX <= mapWidth - inset && zone.maxY <= mapHeight - inset
    }

    /**
     * The ends and interchanges in the order they are named in: the ends first
     * on a small map, where all have room; on a large one the interchanges of
     * the most lines, then of the most ways out.
     */
    private fun hubs(): List<Int> {
        val hubs = network.stations.indices.filter { network.isTerminus[it] } +
            network.stations.indices.filter { !network.isTerminus[it] && network.callCounts[it] > 1 }
        if (!density.ranksHubs) return hubs
        return hubs.sortedWith(
            compareByDescending<Int> { network.callCounts[it] }.thenByDescending { network.segmentsAt[it].size }
                .thenByDescending { network.isTerminus[it] }.thenBy { it },
        )
    }

    /** Whether line end [a] has fewer lines than [b], or as many and lies further from the middle of the map. */
    private fun isQuieter(a: Int, b: Int): Boolean {
        if (network.callCounts[a] != network.callCounts[b]) return network.callCounts[a] < network.callCounts[b]
        val middle = ScreenPoint(mapWidth / 2, mapHeight / 2)
        return distance(places[a], middle) > distance(places[b], middle) + 1e-6
    }

    /**
     * Names the ends and interchanges, and puts a badge at each end of every
     * line that is no ring. A name moves others out of its way where they
     * have somewhere else to go; a badge, which has fewer places, moves
     * names when it has no other.
     */
    private fun placeHubNamesAndBadges() {
        var named = mutableListOf<NamedPlace>()
        val waiting = mutableListOf<NamedPlace>()
        for (station in hubs()) {
            if (network.stations[station].name.isEmpty()) continue
            val name = NamedPlace(station, namePlaces(station, isAbove = true, mayLead = true), 0)
            // On a large map the quiet ends' names wait for the badges, which
            // belong right at the ends; not one the lines leave no place but
            // at the end of a longer leader.
            val waits = density.ranksHubs && network.callCounts[station] < 2 && name.places.any { !it.isFar }
            val seated = if (waits) null else seat(name, named, 1)
            if (seated == null) waiting.add(name) else named = seated
        }
        // Among many lines a large interchange keeps its room for its name: a
        // line has its badge right by its quieter end, the further out of two
        // alike, and one at the other only where there is room; with no room by
        // the quieter, one by the other does, before one far off.
        val isCrowded = network.lines.size > PostcardSchematicEngine.CROWDED_LINES
        val second = mutableListOf<Triple<Int, Int, Int>>()
        for ((index, line) in network.lines.withIndex()) {
            if (line.isRing || network.runs[index].isEmpty()) continue
            val first = network.runs[index].first()
            val last = network.runs[index].last()
            val start = line.stops.first()
            val end = line.stops.last()
            var ends = listOf(start to leaving(first.segment, first.isForward))
            if (end != start) ends = ends + (end to leaving(last.segment, !last.isForward))
            if (isCrowded && ends.size == 2) {
                if (isQuieter(end, start)) ends = ends.reversed()
                val (quiet, other) = ends
                val isOpen = network.callCounts[other.first] < 3
                if (drawBadge(line.input, quiet.first, (quiet.second + 4) % 8, named, waiting, keepsNames = true, isNear = true)) {
                    if (isOpen) second.add(Triple(index, other.first, other.second))
                    continue
                }
                if (isOpen && drawBadge(line.input, other.first, (other.second + 4) % 8, named, waiting, keepsNames = true, isNear = true)) continue
                ends = listOf(quiet)
            }
            for ((station, way) in ends) {
                if (!drawBadge(line.input, station, (way + 4) % 8, named, waiting, keepsNames = isCrowded, isNear = false)) violations += 1
            }
        }
        // The names moved, and those with no place before, once more, all
        // clear of the badges now.
        named = named.mapTo(mutableListOf(), ::clearOfPlates)
        for (name in waiting) {
            val seated = seat(clearOfPlates(name), named, 1)
            if (seated == null) unnamed.add(name.station) else named = seated
        }
        for ((line, station, way) in second) {
            drawBadge(network.lines[line].input, station, (way + 4) % 8, named, mutableListOf(), keepsNames = true, isNear = true)
        }
        for (name in named) add(name.station, name.place)
    }

    /** [name] with only the places clear of the badges, its own kept. */
    private fun clearOfPlates(name: NamedPlace): NamedPlace {
        val kept = mutableListOf<NamePlace>()
        var choice = 0
        for ((index, place) in name.places.withIndex()) {
            if (plateZones.any(place::meets)) continue
            if (index == name.choice) choice = kept.size
            kept.add(place)
        }
        return NamedPlace(name.station, kept, choice)
    }

    /**
     * Draws a line's badge past its end, or in the nearest free place round
     * it; failing that, where the fewest names must move: none of an
     * interchange of three lines or more, or at the end of a long leader, where
     * it [keepsNames], and none at all where it [isNear], which looks no further
     * than right by the end. Whether there was any place for it.
     */
    private fun drawBadge(
        line: PostcardSchematicInput.Line,
        station: Int,
        outward: Int,
        named: MutableList<NamedPlace>,
        waiting: MutableList<NamedPlace>,
        keepsNames: Boolean,
        isNear: Boolean,
    ): Boolean {
        val (textWidth, height) = PostcardSchematicEngine.plateSize(line.code, density.badgeSize)
        val width = max(textWidth, height)
        var found: SchematicZone? = null
        var fewest = Int.MAX_VALUE
        val taken = plateZones + dotZones + strokeZones

        /** Whether to look no further. */
        fun consider(center: ScreenPoint): Boolean {
            val zone = SchematicZone.plate(center.x, center.y, width, height, false)
            if (!isInside(zone) || taken.any { it.overlaps(zone) }) return false
            val inWay = named.filter { it.place.meets(zone) }
            if (inWay.any { isNear || keepsNames && (network.callCounts[it.station] >= 3 || it.place.isFar) }) return false
            val met = inWay.size
            if (met < fewest) {
                found = zone
                fewest = met
            }
            return met == 0
        }
        for ((gap, turn) in if (isNear) NEAR_BADGE_WAYS else BADGE_WAYS) {
            if (consider(beside(station, (outward + turn) % 8, 1 + gap, width, height))) break
        }
        if (found == null && !isNear) {
            // Many lines end here: between their strokes, further out.
            search@ for (ring in 1..10) {
                for (y in -ring..ring) {
                    for (x in -ring..ring) {
                        if (max(abs(x), abs(y)) != ring) continue
                        if (consider(ScreenPoint(places[station].x + 4 * x.toDouble(), places[station].y + 4 * y.toDouble()))) break@search
                    }
                }
            }
        }
        val zone = found ?: return false
        waiting.addAll(named.filter { it.place.meets(zone) })
        named.removeAll { it.place.meets(zone) }
        plateZones.add(zone)
        badges.add(
            PostcardSchematicResult.Badge(
                line.id, network.stations[station].id, line.code, line.rgb, PostcardSchematicEngine.wantsDarkMark(line.rgb),
                ScreenFrame(zone.minX, zone.minY, width, height),
            ),
        )
        return true
    }

    /**
     * The middle of an upright plate that stands [gap] off a station's mark
     * in a direction: its near side, or on a slant its near corner.
     */
    private fun beside(station: Int, direction: Int, gap: Double, width: Double, height: Double): ScreenPoint {
        val away = reachOf(station, direction) + gap
        return ScreenPoint(
            places[station].x + Octilinear.unitX[direction] * away + Octilinear.dx[direction].toDouble() * width / 2,
            places[station].y + Octilinear.unitY[direction] * away + Octilinear.dy[direction].toDouble() * height / 2,
        )
    }

    /** Names the other key stations, then the rest: every other one first, so that where room is short they stay even. */
    private fun nameOthers() {
        val order = mutableListOf<Pair<Int, Boolean>>()
        for (station in network.stations.indices) if (network.isKey[station]) order.add(Pair(station, true))
        val turns = when (density.names) {
            PostcardSchematicEngine.Names.ALL -> listOf(0, 1)
            PostcardSchematicEngine.Names.ALTERNATE -> listOf(0)
            PostcardSchematicEngine.Names.KEY_ONLY -> emptyList()
        }
        for (turn in turns) {
            for (segment in network.segments) {
                for (position in 1 until segment.stations.size - 1) {
                    if (position % 2 == turn) order.add(Pair(segment.stations[position], turn == 0))
                }
            }
        }
        for ((station, isAbove) in order) {
            if (network.stations[station].name.isEmpty() || network.isTerminus[station] || network.callCounts[station] > 1) continue
            namePlaces(station, isAbove, mayLead = false).firstOrNull()?.let { add(station, it) }
        }
    }

    /** Where a name could stand, clear of the lines, dots and badges. */
    private class NamePlace(
        val center: ScreenPoint,
        val width: Double,
        val height: Double,
        val isSlanted: Boolean,
        val leader: List<ScreenPoint>? = null,
        val isFar: Boolean = false,
    ) {
        val zone = SchematicZone.plate(center.x, center.y, width, height, isSlanted)
        val leaderZone = leader?.let { SchematicZone.stroke(it[0], it[1], 0.5) }

        fun meets(other: SchematicZone): Boolean = zone.overlaps(other) || (leaderZone?.overlaps(other) ?: false)

        fun meets(other: NamePlace): Boolean = meets(other.zone) || (other.leaderZone?.let { meets(it) } ?: false)
    }

    /** A name given one of its places. */
    private class NamedPlace(val station: Int, val places: List<NamePlace>, val choice: Int) {
        val place: NamePlace get() = places[choice]
    }

    /**
     * [named] with [name] in the first of its places no other name is in;
     * when there is none, the first whose names can all move elsewhere;
     * `null` when there is none of those either.
     */
    private fun seat(name: NamedPlace, named: List<NamedPlace>, depth: Int): MutableList<NamedPlace>? {
        for (choice in name.places.indices) {
            if (named.any { it.place.meets(name.places[choice]) }) continue
            return (named + NamedPlace(name.station, name.places, choice)).toMutableList()
        }
        if (depth == 0) return null
        for (choice in name.places.indices) {
            val place = name.places[choice]
            val (moved, rest) = named.partition { it.place.meets(place) }
            if (moved.size > 2) continue
            var seats: MutableList<NamedPlace>? = (rest + NamedPlace(name.station, name.places, choice)).toMutableList()
            for (other in moved) {
                // Its new place keeps off the one just taken.
                val left = other.places.filter { !it.meets(place) }
                seats = seat(NamedPlace(other.station, left, 0), seats.orEmpty(), depth - 1)
                if (seats == null) break
            }
            if (seats != null) return seats
        }
        return null
    }

    private fun add(station: Int, place: NamePlace) {
        plateZones.add(place.zone)
        place.leaderZone?.let(plateZones::add)
        labels.add(
            PostcardSchematicResult.Label(
                network.stations[station].id, network.stations[station].name,
                ScreenFrame(place.center.x - place.width / 2, place.center.y - place.height / 2, place.width, place.height),
                if (place.isSlanted) 45 else 0, place.leader,
                isHub = density.ranksHubs && (network.isTerminus[station] || network.callCounts[station] > 1),
            ),
        )
    }

    /**
     * The places a station's name could have, the best first: beside it, over
     * and under a level line by turns and to the sides of any other; then,
     * for a name that may, at the end of a short leader.
     */
    private fun namePlaces(station: Int, isAbove: Boolean, mayLead: Boolean): List<NamePlace> {
        val (width, height) = PostcardSchematicEngine.plateSize(network.stations[station].name, density.labelSize)
        val at = places[station]
        // Only what is near enough to be in the way.
        val far = reaches[station] + density.hubDotRadius + 2 * leaders.last().second + width
        val around = SchematicZone.stroke(at, at, far)
        val lines = strokeZones.filter { it.overlaps(around) }
        val plates = plateZones.filter { it.overlaps(around) }
        val marks = dotZones.indices.filter { dotZones[it].overlaps(around) }
        fun isFree(zone: SchematicZone): Boolean =
            isInside(zone) && lines.none { it.overlaps(zone) } && plates.none { it.overlaps(zone) } && marks.none { dotZones[it].overlaps(zone) }

        val found = mutableListOf<NamePlace>()
        fun consider(center: ScreenPoint, isSlanted: Boolean) {
            if (found.isNotEmpty() && !mayLead) return
            val place = NamePlace(center, width, height, isSlanted)
            if (!isFree(place.zone)) return
            // Never nearer another station than its own.
            val own = distanceToPlate(at, center, width, height, isSlanted)
            for (other in marks) {
                if (other != station && distanceToPlate(places[other], center, width, height, isSlanted) < own) return
            }
            found.add(place)
        }
        val up = listOf(2, 1, 3)
        val down = listOf(6, 7, 5)
        val order = if (ways[station] % 4 == 0) {
            (if (isAbove) up + down else down + up) + listOf(0, 4)
        } else {
            (if (isAbove) listOf(0, 4) else listOf(4, 0)) + listOf(1, 7, 3, 5, 2, 6)
        }
        for (gap in NAME_GAPS) {
            for (direction in order) {
                val center = beside(station, direction, gap, width, height)
                for (slide in if (direction % 2 == 0) SLIDES else NO_SLIDE) {
                    val isUpright = direction % 4 == 2
                    consider(
                        ScreenPoint(center.x + (if (isUpright) slide * width else 0.0), center.y + (if (isUpright) 0.0 else slide * height)),
                        false,
                    )
                }
            }
            for (direction in if (!density.slants) emptyList() else if (isAbove) listOf(1, 5) else listOf(5, 1)) {
                val away = reachOf(station, direction) + gap + width / 2
                consider(ScreenPoint(at.x + Octilinear.unitX[direction] * away, at.y + Octilinear.unitY[direction] * away), true)
            }
        }
        if (!mayLead) return found
        for ((overLines, length) in leaders) {
            for (direction in LEADER_WAYS) {
                val edge = reachOf(station, direction)
                val start = ScreenPoint(at.x + Octilinear.unitX[direction] * edge, at.y + Octilinear.unitY[direction] * edge)
                val tip = ScreenPoint(start.x + Octilinear.unitX[direction] * length, start.y + Octilinear.unitY[direction] * length)
                val line = SchematicZone.stroke(start, tip, 0.5)
                if (!isInside(line) || lines.any { it.overlaps(line) } != overLines || plates.any { it.overlaps(line) }) continue
                if (marks.any { it != station && dotZones[it].overlaps(line) }) continue
                // The plate takes the leader's tip at a corner or on a side.
                for (hold in listOf(direction, (direction + 1) % 8, (direction + 7) % 8)) {
                    for (slide in if (hold % 2 == 0) SLIDES else NO_SLIDE) {
                        val isUpright = hold % 4 == 2
                        val center = ScreenPoint(
                            tip.x + Octilinear.dx[hold].toDouble() * width / 2 + (if (isUpright) slide * width else 0.0),
                            tip.y + Octilinear.dy[hold].toDouble() * height / 2 + (if (isUpright) 0.0 else slide * height),
                        )
                        val place = NamePlace(center, width, height, false, listOf(start, tip), isFar = length > density.leaderLimit)
                        if (isFree(place.zone)) found.add(place)
                    }
                }
                if (density.slants && (direction == 1 || direction == 5)) {
                    val center = ScreenPoint(tip.x + Octilinear.unitX[direction] * width / 2, tip.y + Octilinear.unitY[direction] * width / 2)
                    val place = NamePlace(center, width, height, true, listOf(start, tip), isFar = length > density.leaderLimit)
                    if (isFree(place.zone)) found.add(place)
                }
            }
        }
        return found
    }

    private fun measureBounds() {
        var minX = Double.POSITIVE_INFINITY
        var minY = Double.POSITIVE_INFINITY
        var maxX = Double.NEGATIVE_INFINITY
        var maxY = Double.NEGATIVE_INFINITY
        for (zone in strokeZones + dotZones + plateZones) {
            minX = min(minX, zone.minX)
            minY = min(minY, zone.minY)
            maxX = max(maxX, zone.maxX)
            maxY = max(maxY, zone.maxY)
        }
        bounds = ScreenFrame(minX, minY, maxX - minX, maxY - minY)
    }

    companion object {
        private val SIDES = listOf(1.0, -1.0)
        private val SLIDES = listOf(0.0, 0.25, -0.25, 0.45, -0.45)
        private val NO_SLIDE = listOf(0.0)
        private val NAME_GAPS = listOf(0.6, 2.4, 4.2)
        private val LEADER_WAYS = listOf(1, 7, 3, 5, 0, 4, 2, 6)

        /** A badge's gaps and turns: straight on up to 5 points off, then round about ever further. */
        private val BADGE_WAYS = listOf(0.0, 2.0, 4.0).map { Pair(it, 0) } +
            (0..6).flatMap { ring -> listOf(0, 1, 7, 2, 6, 3, 5, 4).map { Pair(2 * ring.toDouble(), it) } }

        /** Those right by the end. */
        private val NEAR_BADGE_WAYS = BADGE_WAYS.take(3 + 2 * 8)

        fun distance(a: ScreenPoint, b: ScreenPoint): Double = sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))

        fun distanceToLeg(point: ScreenPoint, a: ScreenPoint, b: ScreenPoint): Double {
            val dx = b.x - a.x
            val dy = b.y - a.y
            val length = dx * dx + dy * dy
            val along = if (length > 0) min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0.0), 1.0) else 0.0
            return distance(point, ScreenPoint(a.x + along * dx, a.y + along * dy))
        }

        /** How far a plate about [center] is from [point], 0 inside it. */
        fun distanceToPlate(point: ScreenPoint, center: ScreenPoint, width: Double, height: Double, isSlanted: Boolean): Double {
            var x = point.x - center.x
            var y = point.y - center.y
            if (isSlanted) {
                val along = (x - y) * Octilinear.HALF
                y = (x + y) * Octilinear.HALF
                x = along
            }
            x = max(abs(x) - width / 2, 0.0)
            y = max(abs(y) - height / 2, 0.0)
            return sqrt(x * x + y * y)
        }
    }
}
