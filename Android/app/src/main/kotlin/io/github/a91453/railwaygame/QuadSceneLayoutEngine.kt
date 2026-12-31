package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.SwiftNumbers
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.ExpressSide
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadSection
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackOrder
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackRole
import kotlin.math.abs
import kotlin.math.sqrt

/*
 * Decision 2199 (Android port of ARCHITECTURE decision 1366): the shared static
 * 3D scene of a four-track corridor,
 * `Sources/Map3DTrackLayout/QuadSceneLayout.swift`, rule for rule: its
 * specification and signature, sampled track, shared and split decks, outer
 * barriers, 32 m piers that keep clear of the tracks below, and island and side
 * platforms with open and closed faces.
 *
 * Every type is nested inside [QuadSceneLayoutEngine]. [World] is the read-only
 * part of `GameWorld` the rules ask, with the corridors registered for it (iOS
 * keeps those in a task local). Lengths are scene metres in single precision, as
 * in Swift: every step is one of IEEE 754's five exactly rounded operations, in
 * Swift's order, and [Float] constants are the narrowed ones of
 * [Map3DTrackLayoutEngine]. Where Swift stops on a precondition this throws
 * [IllegalArgumentException], on an integer overflow [ArithmeticException].
 * GameCore stays the one authority for a running game, and nothing in the app
 * reads this yet. Change iOS first: the tests lock the Swift source.
 */

/** Decks, barriers, piers and platforms of a four-track corridor (`QuadSceneLayout.swift`). */
internal object QuadSceneLayoutEngine {
    private val RAIL_LIFT: Float = Map3DTrackLayoutEngine.RAIL_LIFT_METRES.toFloat()
    private val BED_DROP: Float = Map3DTrackLayoutEngine.BED_DROP_METRES.toFloat()
    private val METRE: Double = WorldCoordinate.UNITS_PER_METRE.toDouble()

    // region Specification

    /** A point or vector in scene metres (`QuadSceneVec3`: `x` east, `y` up, `z` south). */
    data class Vec3(val x: Float, val y: Float, val z: Float) {
        operator fun plus(other: Vec3): Vec3 = Vec3(x + other.x, y + other.y, z + other.z)

        operator fun minus(other: Vec3): Vec3 = Vec3(x - other.x, y - other.y, z - other.z)

        operator fun times(factor: Float): Vec3 = Vec3(x * factor, y * factor, z * factor)

        val length: Float get() = sqrt(x * x + y * y + z * z)

        val horizontalLength: Float get() = sqrt(x * x + z * z)

        /** The way in plan, of length 1, or `null` when it is (nearly) upright or nothing. */
        val normalizedHorizontal: Vec3?
            get() {
                val size = horizontalLength
                return if (size > 1e-6f) Vec3(x / size, 0f, z / size) else null
            }

        /** The right-hand side in plan: `(-z, 0, x)`. */
        val horizontalRight: Vec3 get() = Vec3(-z, 0f, x)

        fun dotHorizontal(other: Vec3): Float = x * other.x + z * other.z

        /** As Swift compares numbers: the two zeros are equal, not-a-number equals nothing. */
        override fun equals(other: Any?): Boolean = other is Vec3 && x == other.x && y == other.y && z == other.z

        override fun hashCode(): Int = ((x + 0f).hashCode() * 31 + (y + 0f).hashCode()) * 31 + (z + 0f).hashCode()
    }

    /** Outer edge protection along a shared viaduct (`QuadSceneBarrier`). */
    enum class Barrier {
        /** Standard railway concrete parapet. */
        PARAPET,

        /** Urban opaque sound barrier, in panels. */
        NOISE_BARRIER,
        ;

        val height: Float
            get() = when (this) {
                PARAPET -> Map3DTrackLayoutEngine.PARAPET_HEIGHT_METRES
                NOISE_BARRIER -> Map3DTrackLayoutEngine.NOISE_BARRIER_HEIGHT_METRES
            }.toFloat()

        val width: Float get() = Map3DTrackLayoutEngine.PARAPET_WIDTH_METRES.toFloat()

        companion object {
            val PANEL_SPACING: Float = Map3DTrackLayoutEngine.NOISE_BARRIER_PANEL_SPACING_METRES.toFloat()
        }
    }

    /** Whether passengers board at one face of a platform (`QuadSceneBoardRule`). */
    sealed interface BoardRule {
        /** Open to passengers: a yellow strip along the edge. */
        data object Open : BoardRule

        /** Always fenced off: a safety fence and no yellow strip. */
        data object Closed : BoardRule

        /** Open at peak times only: fenced unless [active]. */
        data class PeakOnly(val active: Boolean = false) : BoardRule

        val isBoardingOpen: Boolean
            get() = when (this) {
                Open -> true
                Closed -> false
                is PeakOnly -> active
            }
    }

    /** One track-facing edge of a platform (`QuadScenePlatformFace`). */
    @ConsistentCopyVisibility
    data class PlatformFace private constructor(
        val faceID: String,
        val edge: TrackEdgeID,
        val boardRule: BoardRule,
        /** From this track toward the platform: 1 to the right, -1 to the left. */
        val railSide: Float,
        /** Platform edge setback from the track's centreline. */
        val edgeClearance: Float,
        /** Further setback on a tight curve, 0 or more. */
        val curveExtraClearance: Float,
        /** Platform top above the rail top. */
        val platformHeight: Float,
        /**
         * Where the platform lies along [edge] in metres; when `null` the
         * station's [TrackPlatform] on the edge says, or the opposite face.
         */
        val chainageRange: ClosedFloatingPointRange<Double>?,
    ) {
        val effectiveEdgeClearance: Float get() = edgeClearance + curveExtraClearance

        companion object {
            operator fun invoke(
                faceID: String,
                edge: TrackEdgeID,
                boardRule: BoardRule = BoardRule.Open,
                railSide: Float = 1f,
                edgeClearance: Float = Map3DTrackLayoutEngine.PLATFORM_EDGE_CLEARANCE_METRES.toFloat(),
                curveExtraClearance: Float = 0f,
                platformHeight: Float = Map3DTrackLayoutEngine.PLATFORM_HEIGHT_METRES.toFloat(),
                chainageRange: ClosedFloatingPointRange<Double>? = null,
            ): PlatformFace {
                require(chainageRange == null || chainageRange.start <= chainageRange.endInclusive) { "A chainage range runs upward" }
                return PlatformFace(
                    faceID = faceID,
                    edge = edge,
                    boardRule = boardRule,
                    railSide = if (railSide >= 0) 1f else -1f,
                    edgeClearance = edgeClearance,
                    curveExtraClearance = SwiftNumbers.max(0f, curveExtraClearance),
                    platformHeight = platformHeight,
                    chainageRange = chainageRange,
                )
            }
        }
    }

    /** An island (two opposite faces) or a side platform (one face) (`QuadScenePlatform`). */
    data class Platform(
        val station: StationID,
        val level: Long = 0,
        val islandID: String,
        val structure: TrackProfileStructure,
        val faces: List<PlatformFace>,
    ) {
        val isIsland: Boolean get() = faces.size >= 2

        val edges: Set<TrackEdgeID> get() = faces.mapTo(LinkedHashSet()) { it.edge }
    }

    /** One of the four tracks and the edges it is made of (`QuadSceneLayoutSpec.TrackSlot`). */
    data class TrackSlot(val track: QuadTrackRole, val edges: List<TrackEdgeID>)

    /** The static 3D layout of one four-track corridor (`QuadSceneLayoutSpec`). */
    data class LayoutSpec(
        val id: String,
        val order: QuadTrackOrder = QuadTrackOrder.Directional(ExpressSide.OUTER),
        val section: QuadSection = QuadSection.THROUGH,
        val gauge: RailGauge = RailGauge.CAPE,
        val barrier: Barrier = Barrier.PARAPET,
        val tracks: List<TrackSlot>,
        val urbanBarrierEdges: Set<TrackEdgeID> = emptySet(),
        val slabTrack: Boolean = false,
        val slabEdges: Set<TrackEdgeID> = emptySet(),
        val auxiliaryEdges: Set<TrackEdgeID> = emptySet(),
        val platforms: List<Platform> = emptyList(),
        val overheadEnabled: Boolean = true,
    ) {
        /** Least width of a deck carrying all four tracks at one height, in metres. */
        val baselineDeckWidth: Float
            get() {
                val deck = Map3DTrackLayoutEngine.Layout.Quad(section).deck
                return (deck.endInclusive - deck.start).toFloat()
            }

        /** From a track's centreline to each rail's, in metres. */
        val railHalfSpanMetres: Float get() = Map3DTrackLayoutEngine.railHalfSpan(gauge).toFloat()

        /** The edges of the four tracks. */
        val allEdges: Set<TrackEdgeID> get() = tracks.flatMapTo(LinkedHashSet()) { it.edges }

        /** [allEdges] and the auxiliary ones. */
        val allOwnedEdges: Set<TrackEdgeID> get() = allEdges + auxiliaryEdges

        /** The stations with a platform here. */
        val coveredStations: Set<StationID> get() = platforms.mapTo(LinkedHashSet()) { it.station }

        fun barrierKind(edge: TrackEdgeID): Barrier = if (edge in urbanBarrierEdges) Barrier.NOISE_BARRIER else barrier

        fun isSlab(edge: TrackEdgeID): Boolean = slabTrack || edge in slabEdges
    }

    /**
     * The part of `GameWorld` these rules read: its network and stations, and
     * the corridors registered for it, which iOS keeps in the task local
     * `QuadSceneLayoutRegistry.injected`. None registered, by default, is a
     * world without four-track scenes.
     */
    class World(
        val network: RailwayNetworkEngine.RailwayNetwork,
        val stations: List<Station> = emptyList(),
        val injected: List<LayoutSpec> = emptyList(),
    )

    // endregion

    // region Registry

    /** Which corridors a world has, and a number that changes when their scene does (`QuadSceneLayoutRegistry`). */
    object Registry {
        /** FNV-1a's own numbers, taken a whole 64-bit word at a time as Swift does. */
        private class Hash {
            var value: Long = -0x340d_631b_7bdd_dcdbL // 0xCBF29CE484222325
                private set

            fun mix(word: Long) {
                value = (value xor word) * 0x0000_0100_0000_01B3L
            }

            fun mix(text: String) {
                for (byte in text.encodeToByteArray()) mix(byte.toLong() and 0xFF)
            }

            fun mix(number: Float) = mix(number.toRawBits().toLong() and 0xFFFF_FFFFL)

            fun mix(flag: Boolean) = mix(if (flag) 1L else 0L)

            fun mix(edges: Collection<TrackEdgeID>) {
                mix(edges.size.toLong())
                for (edge in edges) mix(edge.number)
            }

            fun mix(position: WorldCoordinate) {
                mix(position.x)
                mix(position.y)
                mix(position.z)
            }
        }

        /** The registered corridors with a track or auxiliary edge in [world] (`activeSpecs(in:)`). */
        fun activeSpecs(world: World): List<LayoutSpec> {
            if (world.injected.isEmpty()) return emptyList()
            val existing = world.network.edges.mapTo(HashSet()) { it.id }
            return world.injected.filter { spec ->
                spec.tracks.any { slot -> slot.edges.any { it in existing } } || spec.auxiliaryEdges.any { it in existing }
            }
        }

        /**
         * A signature of [world]'s corridors, the edges they own and the
         * platforms they cover (`signature(in:)`): 0 only when it has none.
         */
        fun signature(world: World): ULong {
            val specs = activeSpecs(world)
            if (specs.isEmpty()) return 0uL
            val hash = Hash()
            hash.mix(specs.size.toLong())
            val ownedEdges = HashSet<TrackEdgeID>()
            val coveredStations = HashSet<Long>()
            for (spec in specs) {
                hash.mix(fingerprint(spec).toLong())
                ownedEdges += spec.allOwnedEdges
                spec.coveredStations.mapTo(coveredStations) { it.rawValue }
            }
            val network = world.network
            hash.mix(ownedEdges.size.toLong())
            for (id in ownedEdges.sorted()) {
                hash.mix(id.number)
                val edge = network.edge(id)
                hash.mix(edge != null)
                if (edge == null) continue
                hash.mix(edge.length)
                network.node(edge.from)?.let { hash.mix(it.position) }
                network.node(edge.to)?.let { hash.mix(it.position) }
                val spans = edge.sectionSpans
                hash.mix(spans.size.toLong())
                for (span in spans) {
                    hash.mix(span.start)
                    hash.mix(span.end)
                    hash.mix(
                        when (span.kind) {
                            TrackSectionKind.SURFACE -> 101L
                            TrackSectionKind.EMBANKMENT -> 102L
                            TrackSectionKind.CUTTING -> 103L
                            TrackSectionKind.VIADUCT -> 104L
                            TrackSectionKind.BRIDGE -> 105L
                            TrackSectionKind.TUNNEL -> 106L
                        },
                    )
                }
            }
            val relevant = network.platforms.filter { it.edge in ownedEdges || it.station in coveredStations }.sorted()
            hash.mix(relevant.size.toLong())
            for (platform in relevant) {
                hash.mix(platform.station)
                hash.mix(platform.edge.number)
                hash.mix(platform.start)
                hash.mix(platform.end)
            }
            // Decision 2205: a signal station has no platform to draw.
            for (station in world.stations) {
                if (station.isSignal && station.id.rawValue in coveredStations) hash.mix(station.id.rawValue)
            }
            return if (hash.value == 0L) 1uL else hash.value.toULong()
        }

        /** A fingerprint of one [spec] by itself (`fingerprint(of:)`). */
        fun fingerprint(spec: LayoutSpec): ULong {
            val hash = Hash()
            hash.mix(spec.id)
            hash.mix(0xFF)
            hash.mix(
                when (spec.section) {
                    QuadSection.THROUGH -> 1L
                    QuadSection.SINGLE_ISLAND -> 2L
                    QuadSection.TWIN_ISLANDS -> 3L
                    QuadSection.TRIPLE_ISLANDS -> 4L
                },
            )
            hash.mix(
                when (val order = spec.order) {
                    is QuadTrackOrder.Directional -> if (order.express == ExpressSide.OUTER) 11L else 12L
                    is QuadTrackOrder.ByLine -> if (order.left == LineRunsEngine.RunLane.EXPRESS) 13L else 14L
                },
            )
            hash.mix(spec.gauge.millimetres.toLong())
            hash.mix(if (spec.barrier == Barrier.PARAPET) 31L else 32L)
            hash.mix(spec.tracks.size.toLong())
            for (slot in spec.tracks) {
                hash.mix(slot.track.lane == LineRunsEngine.RunLane.EXPRESS)
                hash.mix(slot.track.up)
                hash.mix(slot.edges)
            }
            hash.mix(spec.urbanBarrierEdges.sorted())
            hash.mix(if (spec.slabTrack) 41L else 40L)
            hash.mix(if (spec.overheadEnabled) 51L else 50L)
            hash.mix(spec.slabEdges.sorted())
            hash.mix(spec.auxiliaryEdges.sorted())
            hash.mix(spec.platforms.size.toLong())
            for (platform in spec.platforms) {
                hash.mix(platform.station.rawValue)
                hash.mix(platform.level)
                hash.mix(
                    when (platform.structure) {
                        TrackProfileStructure.SURFACE -> 61L
                        TrackProfileStructure.ELEVATED -> 62L
                        TrackProfileStructure.BRIDGE -> 63L
                        TrackProfileStructure.TUNNEL -> 64L
                        TrackProfileStructure.AUTOMATIC -> 65L
                    },
                )
                hash.mix(platform.islandID)
                hash.mix(0xFE)
                hash.mix(platform.faces.size.toLong())
                for (face in platform.faces) {
                    hash.mix(face.faceID)
                    hash.mix(0xFD)
                    hash.mix(face.edge.number)
                    hash.mix(face.boardRule.isBoardingOpen)
                    hash.mix(face.railSide >= 0)
                    hash.mix(face.effectiveEdgeClearance)
                    hash.mix(face.platformHeight)
                    val range = face.chainageRange
                    hash.mix(range != null)
                    if (range != null) {
                        hash.mix(range.start.toRawBits())
                        hash.mix(range.endInclusive.toRawBits())
                    }
                }
            }
            return hash.value.toULong()
        }
    }

    // endregion

    // region Track sampling

    /** An edge's centre line in scene metres (`QuadSceneTrackSampler`). */
    object TrackSampler {
        /**
         * The rail top from [start] to [end] along [geometry], in world units
         * held to the edge: every vertex of the line, and points between any two
         * further apart than [maxStepMetres]. Empty when there is no stretch.
         */
        fun sample(
            geometry: TrackGeometry,
            start: Long,
            end: Long,
            originX: Double,
            originY: Double,
            railLift: Float = RAIL_LIFT,
            maxStepMetres: Double = 16.0,
        ): List<Vec3> {
            val from = maxOf(0L, minOf(geometry.length, start))
            val to = maxOf(from, minOf(geometry.length, end))
            if (to <= from) return emptyList()
            val maxStepUnits = maxOf(1L, SwiftNumbers.roundedToLong(maxStepMetres * METRE))

            val chainages = ArrayList<Long>()
            chainages += from
            geometry.distances.filterTo(chainages) { it > from && it < to }
            chainages += to

            val result = ArrayList<Vec3>(chainages.size * 2)
            fun add(distance: Long) {
                val position = geometry.location(distance).position
                val point = Vec3(
                    ((position.x.toDouble() - originX) / METRE).toFloat(),
                    (position.z.toDouble() / METRE).toFloat() + railLift,
                    ((position.y.toDouble() - originY) / METRE).toFloat(),
                )
                val last = result.lastOrNull()
                if (last == null || !((point - last).length < 1e-4f)) result += point
            }
            for ((index, current) in chainages.withIndex()) {
                if (index > 0) {
                    val previous = chainages[index - 1]
                    val span = current - previous
                    if (span > maxStepUnits) {
                        val parts = SwiftNumbers.roundedUpToLong(span.toDouble() / maxStepUnits.toDouble())
                        for (step in 1 until parts) add(previous + Math.multiplyExact(span, step) / parts)
                    }
                }
                add(current)
            }
            return result
        }
    }

    // endregion

    // region Decks, barriers and piers

    /** One stretch of a corridor's track off the ground (`QuadSceneSpan`): [grounds] is the ground under each point. */
    data class Span(
        val groupID: String,
        val slotIndex: Int,
        val edgeID: TrackEdgeID,
        val points: List<Vec3>,
        val grounds: List<Float>,
        val kind: TrackSectionKind,
        val barrier: Barrier,
    )

    /** A slice across a deck (`QuadSceneDeckSection`); offsets are metres to the right of [spine]. */
    data class DeckSection(
        /** Chainage along the spine, in metres. */
        val s: Float,
        val spine: Vec3,
        val forward: Vec3,
        val right: Vec3,
        val leftEdge: Float,
        val rightEdge: Float,
        val deckMid: Float,
        val deckWidth: Float,
        val railY: Float,
        val ground: Float,
        val trackOffsets: List<Float>,
        val girderOffsets: List<Float>,
        val barrier: Barrier,
    )

    /**
     * One row of piers (`QuadScenePierRow`): two legs under a deck of three or
     * four tracks, one under fewer, or a portal of two astride a lower track.
     */
    data class PierRow(
        val s: Float,
        val forward: Vec3,
        val right: Vec3,
        val topY: Float,
        val capFootY: Float,
        val capCenter: Vec3,
        val capWidth: Float,
        val capAlong: Float,
        val capDepth: Float,
        val legFeet: List<Vec3>,
        val pierAlong: Float,
        val pierAcross: Float,
        val isPortal: Boolean,
    )

    /** One continuous deck (`QuadSceneDeckRun`): all four tracks at one height, or part of them split off. */
    data class DeckRun(
        val groupID: String,
        val slotIndices: List<Int>,
        val kind: TrackSectionKind,
        val sections: List<DeckSection>,
        val barrier: Barrier,
        val girderCount: Int,
        val piers: List<PierRow>,
        /** Whether it carries fewer than four tracks. */
        val isDetached: Boolean,
    ) {
        val minDeckWidth: Float get() = SwiftNumbers.least(sections.map { it.deckWidth }) ?: 0f

        val maxDeckWidth: Float get() = SwiftNumbers.greatest(sections.map { it.deckWidth }) ?: 0f
    }

    private fun either(a: Barrier, b: Barrier): Barrier =
        if (a == Barrier.NOISE_BARRIER || b == Barrier.NOISE_BARRIER) Barrier.NOISE_BARRIER else Barrier.PARAPET

    /** [value] held to 0 to 1. */
    private fun unit(value: Float): Float = SwiftNumbers.min(SwiftNumbers.max(value, 0f), 1f)

    /** The points between [previous] and [current], none further than [maxStep] apart, then [current]. */
    private fun addDense(into: MutableList<Float>, previous: Float?, current: Float, maxStep: Float) {
        if (previous != null) {
            val span = current - previous
            if (span > maxStep) {
                val count = SwiftNumbers.roundedUpToLong((span / maxStep).toDouble())
                for (step in 1 until count) into += previous + span * step.toFloat() / count.toFloat()
            }
        }
        into += current
    }

    /**
     * Where along the piece from [a] to [b], number [index] of a line ending
     * with number [last], a plane across [forward] at [origin] cuts it: 0 to 1,
     * or `null`. A line that ends within 0.25 m of the plane counts as reaching it.
     */
    private fun crossing(a: Vec3, b: Vec3, index: Int, last: Int, origin: Vec3, forward: Vec3): Float? {
        val da = (a - origin).dotHorizontal(forward)
        val db = (b - origin).dotHorizontal(forward)
        return if ((da <= 0 && db >= 0) || (da >= 0 && db <= 0)) {
            val denom = db - da
            if (abs(denom) > 1e-6f) unit(-da / denom) else 0f
        } else if (index == 1 && abs(da) <= 0.25f) {
            0f
        } else if (index == last && abs(db) <= 0.25f) {
            1f
        } else {
            null
        }
    }

    /** Shared and split decks, outer barriers and 32 m piers (`QuadSceneDeckSolver`). */
    object DeckSolver {
        private class Sample(val point: Vec3, val ground: Float, val barrier: Barrier)

        private class Chain(val groupID: String, val slotIndex: Int, val kind: TrackSectionKind, val samples: List<Sample>) {
            private val minX = SwiftNumbers.least(samples.map { it.point.x }) ?: 0f
            private val maxX = SwiftNumbers.greatest(samples.map { it.point.x }) ?: 0f
            private val minZ = SwiftNumbers.least(samples.map { it.point.z }) ?: 0f
            private val maxZ = SwiftNumbers.greatest(samples.map { it.point.z }) ?: 0f

            val horizontalLength: Float
                get() {
                    var total = 0f
                    for (index in 1 until samples.size) total += (samples[index].point - samples[index - 1].point).horizontalLength
                    return total
                }

            fun overlaps(other: Chain, margin: Float): Boolean =
                maxX + margin >= other.minX && minX - margin <= other.maxX &&
                    maxZ + margin >= other.minZ && minZ - margin <= other.maxZ

            fun reversed(): Chain = Chain(groupID, slotIndex, kind, samples.reversed())
        }

        private class CrossTrack(val point: Vec3, val offset: Float, val ground: Float, val barrier: Barrier)

        private class StationSlice(
            val s: Float,
            val origin: Vec3,
            val forward: Vec3,
            val right: Vec3,
            val tracks: Map<Int, CrossTrack>,
        )

        private class RunSpan(val slots: List<Int>, val startSlice: Int, val endSlice: Int)

        /** A place on a line and the way it runs there (what `samplePolyline` returns). */
        internal class Frame(val point: Vec3, val forward: Vec3)

        private val slotLists: Comparator<List<Int>> = Comparator { a, b ->
            val shared = minOf(a.size, b.size)
            val at = (0 until shared).firstOrNull { a[it] != b[it] }
            if (at == null) a.size.compareTo(b.size) else a[at].compareTo(b[at])
        }

        /**
         * Every deck of [spans], corridor by corridor (`solveRuns(...)`).
         * [baselineWidths] is each corridor's least deck width (20 m when not
         * given), [lowerTracks] the lines piers must keep clear of, and
         * [groundHeight] the ground at a place in plan.
         */
        fun solveRuns(
            spans: List<Span>,
            baselineWidths: Map<String, Float>,
            lowerTracks: List<List<Vec3>>,
            groundHeight: (Float, Float) -> Float,
        ): List<DeckRun> = spans.groupBy { it.groupID }.flatMap { (groupID, groupSpans) ->
            val baseline = baselineWidths[groupID] ?: 20f
            clusterChains(stitchChains(groupSpans)).flatMap { solveCluster(it, baseline, lowerTracks, groundHeight) }
        }

        /** Joins each track's spans end to end into as few lines as they make. */
        private fun stitchChains(spans: List<Span>): List<Chain> {
            val chains = ArrayList<Chain>()
            val grouped = spans.filter { it.points.size > 1 && it.points.size == it.grounds.size }
                .groupBy { it.slotIndex to it.kind }
            for ((key, list) in grouped) {
                val remaining = list.mapTo(ArrayList()) { span ->
                    span.points.zip(span.grounds) { point, ground -> Sample(point, ground, span.barrier) }
                }
                while (remaining.isNotEmpty()) {
                    var current = remaining.removeAt(0)
                    var index = 0
                    while (index < remaining.size) {
                        val joined = join(current, remaining[index])
                        if (joined == null) {
                            index += 1
                        } else {
                            current = joined
                            remaining.removeAt(index)
                            index = 0
                        }
                    }
                    if (current.size > 1) chains += Chain(list[0].groupID, key.first, key.second, current)
                }
            }
            return chains
        }

        /** [current] with [next] joined on at whichever ends lie within 0.25 m, or `null`. */
        private fun join(current: List<Sample>, next: List<Sample>): List<Sample>? {
            val eps = 0.25f
            val nextFirst = next.first().point
            val nextLast = next.last().point
            val first = current.first().point
            val last = current.last().point
            return when {
                (nextFirst - last).length < eps -> current + next.drop(1)
                (nextLast - last).length < eps -> current + next.reversed().drop(1)
                (nextLast - first).length < eps -> next.dropLast(1) + current
                (nextFirst - first).length < eps -> next.reversed().dropLast(1) + current
                else -> null
            }
        }

        /** Lines of one structure whose boxes lie within 40 m of each other, in order of their tracks. */
        private fun clusterChains(chains: List<Chain>): List<List<Chain>> {
            val visited = BooleanArray(chains.size)
            val clusters = ArrayList<List<Chain>>()
            for (start in chains.indices) {
                if (visited[start]) continue
                visited[start] = true
                val cluster = mutableListOf(chains[start])
                var next = 0
                while (next < cluster.size) {
                    val base = cluster[next]
                    next += 1
                    for (other in chains.indices) {
                        if (!visited[other] && chains[other].kind == base.kind && base.overlaps(chains[other], margin = 40f)) {
                            visited[other] = true
                            cluster += chains[other]
                        }
                    }
                }
                clusters += cluster.sortedBy { it.slotIndex }
            }
            return clusters
        }

        private fun solveCluster(
            rawCluster: List<Chain>,
            baselineWidth: Float,
            lowerTracks: List<List<Vec3>>,
            groundHeight: (Float, Float) -> Float,
        ): List<DeckRun> {
            val lengths = rawCluster.map { it.horizontalLength }
            var spineIndex = 0
            for (index in rawCluster.indices) {
                val best: Float = lengths[spineIndex]
                val length: Float = lengths[index]
                val isLonger = if (best != length) best < length else rawCluster[spineIndex].slotIndex > rawCluster[index].slotIndex
                if (isLonger) spineIndex = index
            }
            val spineEnds = rawCluster[spineIndex].samples
            val refDir = (spineEnds.last().point - spineEnds.first().point).normalizedHorizontal ?: return emptyList()
            val chains = rawCluster.map { chain ->
                val run = chain.samples.last().point - chain.samples.first().point
                if (run.dotHorizontal(refDir) < 0) chain.reversed() else chain
            }

            val spine = chains[spineIndex].samples.map { it.point }
            val spineDist = horizontalDistances(spine)
            val totalLength = spineDist.last()
            if (!(totalLength > 0.1f)) return emptyList()

            val sampledStations = sampleStations(chains, spine, spineDist, totalLength)
            if (sampledStations.size < 2) return emptyList()
            val slices = sampledStations.mapNotNull { s ->
                val frame = samplePolyline(spine, spineDist, s) ?: return@mapNotNull null
                val right = frame.forward.horizontalRight
                val tracks = HashMap<Int, CrossTrack>()
                for (chain in chains) {
                    intersectTransverse(chain, frame.point, frame.forward, right)?.let { tracks[chain.slotIndex] = it }
                }
                StationSlice(s, frame.point, frame.forward, right, tracks)
            }
            if (slices.size < 2) return emptyList()

            val built = ArrayList<DeckRun>()
            for (run in runSpans(slices)) {
                val sections = (run.startSlice..run.endSlice).mapNotNull { deckSection(slices[it], run.slots, baselineWidth) }
                if (sections.size < 2) continue
                val isDetached = run.slots.size < 4
                built += DeckRun(
                    groupID = rawCluster[0].groupID,
                    slotIndices = run.slots,
                    kind = rawCluster[0].kind,
                    sections = sections,
                    barrier = sections.fold(Barrier.PARAPET) { barrier, section -> either(barrier, section.barrier) },
                    girderCount = if (sections[0].trackOffsets.size >= 3) 2 else 1,
                    piers = solvePiers(sections, isDetached, lowerTracks, groundHeight),
                    isDetached = isDetached,
                )
            }
            return built
        }

        /** Where along the spine to cut across: at every vertex of every track, 0.25 m to 16 m apart. */
        private fun sampleStations(chains: List<Chain>, spine: List<Vec3>, spineDist: List<Float>, totalLength: Float): List<Float> {
            val raw = ArrayList(spineDist)
            for (chain in chains) {
                for (sample in chain.samples) {
                    val projected = projectOntoPolyline(sample.point, spine, spineDist) ?: continue
                    raw += SwiftNumbers.min(SwiftNumbers.max(projected, 0f), totalLength)
                }
            }
            raw.sortWith(SwiftNumbers.ascending)
            val stations = apart(raw)
            if (totalLength - stations.last() > 0.05f) stations += totalLength
            val dense = ArrayList<Float>()
            for ((index, s) in stations.withIndex()) addDense(dense, if (index > 0) stations[index - 1] else null, s, maxStep = 16f)
            return dense
        }

        /** The stretches of slices over which the same tracks share a deck, by where they start and then by track. */
        private fun runSpans(slices: List<StationSlice>): List<RunSpan> {
            val active = LinkedHashMap<List<Int>, Int>()
            val completed = ArrayList<RunSpan>()
            for (interval in 0 until slices.size - 1) {
                val a = slices[interval]
                val b = slices[interval + 1]
                val shared = a.tracks.keys.filter { it in b.tracks }.sorted()
                val clusters = if (shared.isEmpty()) emptyList() else coLevelClusters(shared, a, b)
                for (slots in active.keys - clusters.toSet()) {
                    completed += RunSpan(slots, active.getValue(slots), interval)
                    active -= slots
                }
                for (slots in clusters) if (slots !in active) active[slots] = interval
            }
            for ((slots, start) in active) completed += RunSpan(slots, start, slices.size - 1)
            return completed.sortedWith(compareBy<RunSpan> { it.startSlice }.thenBy(slotLists) { it.slots })
        }

        /** The deck under [slots] at [slice], or `null` when one of them is not there. */
        private fun deckSection(slice: StationSlice, slots: List<Int>, baselineWidth: Float): DeckSection? {
            val members = slots.mapNotNull { slice.tracks[it] }.sortedWith { a, b -> SwiftNumbers.ascending.compare(a.offset, b.offset) }
            if (members.size != slots.size || members.isEmpty()) return null
            val shoulder = Map3DTrackLayoutEngine.DECK_SHOULDER_METRES.toFloat()
            var leftEdge = members.first().offset - shoulder
            var rightEdge = members.last().offset + shoulder
            if (members.size == 4) {
                val rawWidth = rightEdge - leftEdge
                if (rawWidth < baselineWidth) {
                    val expand = (baselineWidth - rawWidth) * 0.5f
                    leftEdge -= expand
                    rightEdge += expand
                }
            }
            val deckMid = (leftEdge + rightEdge) * 0.5f
            val railY = SwiftNumbers.least(members.map { it.point.y }) ?: slice.origin.y
            val offsets = members.map { it.offset }
            return DeckSection(
                s = slice.s,
                spine = Vec3(slice.origin.x, railY, slice.origin.z),
                forward = slice.forward,
                right = slice.right,
                leftEdge = leftEdge,
                rightEdge = rightEdge,
                deckMid = deckMid,
                deckWidth = rightEdge - leftEdge,
                railY = railY,
                ground = members.fold(0f) { sum, member -> sum + member.ground } / members.size.toFloat(),
                trackOffsets = offsets,
                girderOffsets = if (offsets.size >= 3) girderPair(offsets) else listOf(deckMid),
                barrier = members.fold(Barrier.PARAPET) { barrier, member -> either(barrier, member.barrier) },
            )
        }

        /**
         * The tracks of [slots] that share a deck between two slices: within
         * 0.5 m of each other's height at both, and no further than 18 m from
         * the next one across.
         */
        private fun coLevelClusters(slots: List<Int>, sliceA: StationSlice, sliceB: StationSlice): List<List<Int>> {
            val tolerance = Map3DTrackLayoutEngine.CO_LEVEL_TOLERANCE_METRES.toFloat()
            val maxGap = Map3DTrackLayoutEngine.MAX_ADJACENT_GAP_METRES.toFloat()
            val parent = IntArray(slots.size) { it }
            fun find(x: Int): Int {
                var v = x
                while (parent[v] != v) {
                    parent[v] = parent[parent[v]]
                    v = parent[v]
                }
                return v
            }
            fun height(slice: StationSlice, index: Int): Float = slice.tracks.getValue(slots[index]).point.y
            fun middle(slot: Int): Float = (sliceA.tracks.getValue(slot).offset + sliceB.tracks.getValue(slot).offset) * 0.5f
            for (i in slots.indices) {
                for (j in i + 1 until slots.size) {
                    if (abs(height(sliceA, i) - height(sliceA, j)) <= tolerance && abs(height(sliceB, i) - height(sliceB, j)) <= tolerance) {
                        val a = find(i)
                        val b = find(j)
                        if (a != b) parent[b] = a
                    }
                }
            }
            val result = ArrayList<List<Int>>()
            for (group in slots.indices.groupBy(::find).values) {
                val ordered = group.map { slots[it] }.sortedWith { a, b ->
                    val order = SwiftNumbers.ascending.compare(middle(a), middle(b))
                    if (order != 0) order else a.compareTo(b)
                }
                var current = mutableListOf(ordered[0])
                for (index in 1 until ordered.size) {
                    if (abs(middle(ordered[index]) - middle(ordered[index - 1])) <= maxGap) {
                        current += ordered[index]
                    } else {
                        result += current.sorted()
                        current = mutableListOf(ordered[index])
                    }
                }
                result += current.sorted()
            }
            return result.sortedWith(slotLists)
        }

        /**
         * The piers of a deck, every 32 m: a row whose legs would stand within
         * 3.5 m of a lower track slides up to 9.6 m along, a split-off deck then
         * tries a portal, and a row that still has no room is left out.
         */
        private fun solvePiers(
            sections: List<DeckSection>,
            isDetached: Boolean,
            lowerTracks: List<List<Vec3>>,
            groundHeight: (Float, Float) -> Float,
        ): List<PierRow> {
            val first = sections.first().s
            val last = sections.last().s
            if (!(last > first)) return emptyList()
            val span = Map3DTrackLayoutEngine.PIER_SPAN_METRES.toFloat()
            val candidates = ArrayList<Float>()
            val phase = Math.ceil(((first - span * 0.5f) / span).toDouble()).toFloat() * span + span * 0.5f
            var s = SwiftNumbers.max(span * 0.5f, phase)
            while (s < last - 2) {
                if (s > first + 2) candidates += s
                s += span
            }
            if (candidates.isEmpty() && last - first >= 8) candidates += (first + last) * 0.5f
            return candidates.mapNotNull { pierRow(sections, it, isDetached, lowerTracks, groundHeight) }
        }

        private fun foot(section: DeckSection, offset: Float, y: Float): Vec3 =
            Vec3(section.spine.x + section.right.x * offset, y, section.spine.z + section.right.z * offset)

        private fun areLegsClear(section: DeckSection, offsets: List<Float>, lowerTracks: List<List<Vec3>>): Boolean {
            val clearance = Map3DTrackLayoutEngine.LOWER_TRACK_CLEARANCE_METRES.toFloat()
            return offsets.all { offset ->
                val foot = foot(section, offset, section.ground)
                lowerTracks.none { track ->
                    (1 until track.size).any { index ->
                        val a = track[index - 1]
                        val b = track[index]
                        SwiftNumbers.max(a.y, b.y) < section.railY - 1f && horizontalDistance(foot, a, b) < clearance
                    }
                }
            }
        }

        private fun legOffsets(section: DeckSection): List<Float> =
            if (section.trackOffsets.size >= 3) girderPair(section.trackOffsets) else listOf(section.deckMid)

        /** The nearest place to [target], 2 m at a time and forward first, where the deck's own legs stand clear. */
        private fun slide(sections: List<DeckSection>, target: Float, lowerTracks: List<List<Vec3>>): DeckSection? {
            val maxSlide = Map3DTrackLayoutEngine.PIER_SPAN_METRES.toFloat() * 0.3f
            var delta = 2f
            while (delta <= maxSlide) {
                for (sign in floatArrayOf(1f, -1f)) {
                    val shifted = target + sign * delta
                    if (!(shifted >= sections.first().s + 1 && shifted <= sections.last().s - 1)) continue
                    val candidate = interpolateSection(sections, shifted) ?: continue
                    if (areLegsClear(candidate, legOffsets(candidate), lowerTracks)) return candidate
                }
                delta += 2f
            }
            return null
        }

        /** Two legs as close to the deck's middle as stand clear, 4 m to 10 m out. */
        private fun portal(section: DeckSection, lowerTracks: List<List<Vec3>>): List<Float>? {
            var out = Map3DTrackLayoutEngine.LOWER_TRACK_CLEARANCE_METRES.toFloat() + 0.5f
            while (out <= 10f) {
                val legs = listOf(section.deckMid - out, section.deckMid + out)
                if (areLegsClear(section, legs, lowerTracks)) return legs
                out += 0.5f
            }
            return null
        }

        private fun pierRow(
            sections: List<DeckSection>,
            target: Float,
            isDetached: Boolean,
            lowerTracks: List<List<Vec3>>,
            groundHeight: (Float, Float) -> Float,
        ): PierRow? {
            val pierAlong = Map3DTrackLayoutEngine.PIER_ALONG_METRES.toFloat()
            val pierAcross = Map3DTrackLayoutEngine.PIER_ACROSS_METRES.toFloat()
            val capDepth = Map3DTrackLayoutEngine.PIER_CAP_DEPTH_METRES.toFloat()
            var section = interpolateSection(sections, target) ?: return null
            var offsets = legOffsets(section)
            var isPortal = false
            if (!areLegsClear(section, offsets, lowerTracks)) {
                val slid = slide(sections, target, lowerTracks)
                if (slid != null) {
                    section = slid
                    offsets = legOffsets(slid)
                } else {
                    offsets = (if (isDetached) portal(section, lowerTracks) else null) ?: return null
                    isPortal = true
                }
            }

            val topY = section.railY - BED_DROP - Map3DTrackLayoutEngine.GIRDER_DEPTH_METRES.toFloat()
            val capFootY = topY - capDepth
            val feet = offsets.map { offset ->
                val place = foot(section, offset, 0f)
                Vec3(place.x, groundHeight(place.x, place.z), place.z)
            }
            val highestFoot = SwiftNumbers.greatest(feet.map { it.y }) ?: return null
            if (!(topY - highestFoot > 0.5f)) return null

            val minOff = SwiftNumbers.least(offsets) ?: section.deckMid
            val maxOff = SwiftNumbers.greatest(offsets) ?: section.deckMid
            return PierRow(
                s = section.s,
                forward = section.forward,
                right = section.right,
                topY = topY,
                capFootY = capFootY,
                capCenter = foot(section, (minOff + maxOff) * 0.5f, capFootY),
                capWidth = if (isPortal) {
                    (maxOff - minOff) + pierAcross
                } else if (offsets.size >= 2) {
                    SwiftNumbers.min(section.deckWidth, (maxOff - minOff) + pierAcross + 2.8f)
                } else {
                    SwiftNumbers.min(section.deckWidth, SwiftNumbers.max(5f, pierAcross + 2.8f))
                },
                capAlong = SwiftNumbers.max(Map3DTrackLayoutEngine.PIER_CAP_ALONG_METRES.toFloat(), pierAlong),
                capDepth = capDepth,
                legFeet = feet,
                pierAlong = pierAlong,
                pierAcross = pierAcross,
                isPortal = isPortal,
            )
        }

        /** The deck at chainage [s], between the two sections around it (`interpolateSection(_:at:)`). */
        fun interpolateSection(sections: List<DeckSection>, s: Float): DeckSection? {
            val first = sections.firstOrNull() ?: return null
            val last = sections.last()
            if (s <= first.s) return first
            if (s >= last.s) return last
            var index = 1
            while (index < sections.size - 1 && sections[index].s < s) index += 1
            val a = sections[index - 1]
            val b = sections[index]
            val span = b.s - a.s
            val t = if (span > 1e-5f) unit((s - a.s) / span) else 0f
            fun between(x: Float, y: Float): Float = x + (y - x) * t
            val forward = (a.forward * (1 - t) + b.forward * t).normalizedHorizontal ?: a.forward
            return DeckSection(
                s = s,
                spine = a.spine + (b.spine - a.spine) * t,
                forward = forward,
                right = forward.horizontalRight,
                leftEdge = between(a.leftEdge, b.leftEdge),
                rightEdge = between(a.rightEdge, b.rightEdge),
                deckMid = between(a.deckMid, b.deckMid),
                deckWidth = between(a.deckWidth, b.deckWidth),
                railY = between(a.railY, b.railY),
                ground = between(a.ground, b.ground),
                trackOffsets = a.trackOffsets.zip(b.trackOffsets, ::between),
                girderOffsets = a.girderOffsets.zip(b.girderOffsets, ::between),
                barrier = either(a.barrier, b.barrier),
            )
        }

        /** The two girders under three or more tracks: midway in each pair, or under the third of three. */
        private fun girderPair(offsets: List<Float>): List<Float> {
            val count = offsets.size
            return listOf(
                (offsets[0] + offsets[1]) * 0.5f,
                if (count == 3) offsets[2] else (offsets[count - 2] + offsets[count - 1]) * 0.5f,
            )
        }

        /** Distance in plan along [polyline] to each of its points (`horizontalDistances(along:)`). */
        internal fun horizontalDistances(polyline: List<Vec3>): List<Float> {
            val distances = ArrayList<Float>(polyline.size)
            for ((index, point) in polyline.withIndex()) {
                distances += if (index == 0) 0f else distances[index - 1] + (point - polyline[index - 1]).horizontalLength
            }
            return distances
        }

        /** The distance along [polyline] of its nearest point to [p] in plan (`projectOntoPolyline(...)`). */
        internal fun projectOntoPolyline(p: Vec3, polyline: List<Vec3>, distances: List<Float>): Float? {
            var bestDistSq = Float.POSITIVE_INFINITY
            var bestS = 0f
            for (index in 1 until polyline.size) {
                val a = polyline[index - 1]
                val b = polyline[index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val lenSq = dx * dx + dz * dz
                if (!(lenSq > 1e-6f)) continue
                val t = unit(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq)
                val qx = a.x + dx * t - p.x
                val qz = a.z + dz * t - p.z
                val distSq = qx * qx + qz * qz
                if (distSq < bestDistSq) {
                    bestDistSq = distSq
                    bestS = distances[index - 1] + (distances[index] - distances[index - 1]) * t
                }
            }
            return if (bestDistSq.isFinite()) bestS else null
        }

        /** The point [s] along [polyline], held to its ends, and the way of the piece there (`samplePolyline(...)`). */
        internal fun samplePolyline(polyline: List<Vec3>, distances: List<Float>, s: Float): Frame? {
            if (polyline.size <= 1 || distances.isEmpty()) return null
            val clamped = SwiftNumbers.min(SwiftNumbers.max(s, 0f), distances.last())
            var index = 1
            while (index < polyline.size - 1 && distances[index] < clamped) index += 1
            val a = polyline[index - 1]
            val b = polyline[index]
            val span = distances[index] - distances[index - 1]
            val t = if (span > 1e-5f) unit((clamped - distances[index - 1]) / span) else 0f
            val forward = (b - a).normalizedHorizontal ?: return null
            return Frame(a + (b - a) * t, forward)
        }

        /** Where [chain] crosses the slice at [origin], nearest to it and within 45 m. */
        private fun intersectTransverse(chain: Chain, origin: Vec3, forward: Vec3, right: Vec3): CrossTrack? {
            val samples = chain.samples
            var bestLateral = 0f
            var best: CrossTrack? = null
            for (index in 1 until samples.size) {
                val a = samples[index - 1]
                val b = samples[index]
                val t = crossing(a.point, b.point, index, samples.size - 1, origin, forward) ?: continue
                val point = a.point + (b.point - a.point) * t
                val offset = (point - origin).dotHorizontal(right)
                val lateral = abs(offset)
                if (!(lateral <= 45f)) continue
                if (best == null || lateral < bestLateral) {
                    bestLateral = lateral
                    best = CrossTrack(point, offset, a.ground + (b.ground - a.ground) * t, either(a.barrier, b.barrier))
                }
            }
            return best
        }

        /** From [p] to the piece from [a] to [b] in plan (`horizontalDistance(_:toSegment:_:)`). */
        internal fun horizontalDistance(p: Vec3, a: Vec3, b: Vec3): Float {
            val dx = b.x - a.x
            val dz = b.z - a.z
            val lenSq = dx * dx + dz * dz
            if (!(lenSq > 1e-6f)) return (p - a).horizontalLength
            val t = unit(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq)
            val qx = a.x + dx * t - p.x
            val qz = a.z + dz * t - p.z
            return sqrt(qx * qx + qz * qz)
        }
    }

    /** [sorted] without what lies less than 0.25 m after the one kept before it. */
    private fun apart(sorted: List<Float>): MutableList<Float> {
        val kept = ArrayList<Float>()
        for (s: Float in sorted) if (kept.isEmpty() || !(s - kept.last() < 0.25f)) kept += s
        return kept
    }

    // endregion

    // region Platforms

    /** What stands along one face: a yellow strip when open, a safety fence when closed (`QuadScenePlatformFaceEdge`). */
    data class PlatformFaceEdge(
        val faceID: String,
        val edge: TrackEdgeID,
        /** The track's rail top along the face. */
        val line: List<Vec3>,
        /** From [line] to the right to the strip's or fence's middle, in metres. */
        val offset: Float,
        val isOpen: Boolean,
        val edgeClearance: Float,
        val platformHeight: Float,
    )

    /** One solved slab, cut where the two faces' lengths differ (`QuadScenePlatformSegment`). */
    data class PlatformSegment(
        val station: StationID,
        val level: Long,
        val islandID: String,
        val structure: TrackProfileStructure,
        val isIsland: Boolean,
        val startMetres: Float,
        val endMetres: Float,
        val spine: List<Vec3>,
        val widths: List<Float>,
        val slabOffsets: List<Float>,
        val platformHeight: Float,
        val slabDepth: Float,
        val openEdges: List<PlatformFaceEdge>,
        val closedFences: List<PlatformFaceEdge>,
    ) {
        val minWidth: Float get() = SwiftNumbers.least(widths) ?: 0f

        val maxWidth: Float get() = SwiftNumbers.greatest(widths) ?: 0f
    }

    /** Island and side platforms of the corridors (`QuadScenePlatformSolver`). */
    object PlatformSolver {
        private data class SlabKey(
            val station: StationID,
            val level: Long,
            val islandID: String,
            val startMillimetres: Long,
            val endMillimetres: Long,
        )

        /** What stays the same for every platform of one call. */
        private class Context(
            val world: World,
            val originX: Double,
            val originY: Double,
            val railLift: Float,
            val trackPlatforms: Map<Pair<Long, TrackEdgeID>, TrackPlatform>,
        ) {
            val seen = HashSet<SlabKey>()

            /** Whether a slab is the first with its station, level, name and ends. */
            fun isNew(platform: Platform, start: Float, end: Float): Boolean = seen.add(
                SlabKey(
                    platform.station,
                    platform.level,
                    platform.islandID,
                    SwiftNumbers.roundedToLong((start * 1_000).toDouble()),
                    SwiftNumbers.roundedToLong((end * 1_000).toDouble()),
                ),
            )

            fun line(geometry: TrackGeometry, start: Long, end: Long): List<Vec3>? =
                TrackSampler.sample(geometry, start, end, originX, originY, railLift).takeIf { it.size > 1 }

            fun geometry(edge: TrackEdgeID): TrackGeometry? = world.network.geometry(edge)?.takeIf { it.length > 0 }

            /** The whole of [edge]. */
            fun fullLine(edge: TrackEdgeID): List<Vec3>? = geometry(edge)?.let { line(it, 0, it.length) }

            /** The stretch of its edge [face] says it lies along, or the station's platform there. */
            fun faceLine(face: PlatformFace, station: StationID): List<Vec3>? {
                val geometry = geometry(face.edge) ?: return null
                val range = face.chainageRange
                if (range != null) {
                    val start = maxOf(0L, minOf(geometry.length, SwiftNumbers.roundedToLong(range.start * METRE)))
                    val end = maxOf(0L, minOf(geometry.length, SwiftNumbers.roundedToLong(range.endInclusive * METRE)))
                    return if (end > start) line(geometry, start, end) else null
                }
                val platform = trackPlatforms[station.rawValue to face.edge] ?: return null
                return line(geometry, platform.start, platform.end)
            }
        }

        /** Every platform of [specs] in scene metres (`solvePlatforms(...)`); signal boxes and tunnels have none. */
        fun solvePlatforms(
            specs: List<LayoutSpec>,
            world: World,
            originX: Double,
            originY: Double,
            railLift: Float = RAIL_LIFT,
        ): List<PlatformSegment> {
            val platforms = specs.flatMap { it.platforms }
            if (platforms.isEmpty()) return emptyList()
            val signalStations = world.stations.filter { it.isSignal }.mapTo(HashSet()) { it.id }
            val trackPlatforms = HashMap<Pair<Long, TrackEdgeID>, TrackPlatform>()
            for (platform in world.network.platforms) trackPlatforms.putIfAbsent(platform.station to platform.edge, platform)
            val context = Context(world, originX, originY, railLift, trackPlatforms)
            return platforms.flatMap { platform ->
                if (platform.station in signalStations || platform.structure == TrackProfileStructure.TUNNEL || platform.faces.isEmpty()) {
                    emptyList()
                } else if (platform.isIsland) {
                    solveIsland(platform, platform.faces[0], platform.faces[1], context)
                } else {
                    listOfNotNull(solveSide(platform, platform.faces[0], context))
                }
            }
        }

        /** Where [line] crosses the slice at [origin], nearest to it. */
        private fun transversePoint(line: List<Vec3>, origin: Vec3, forward: Vec3, right: Vec3): Vec3? {
            var bestLateral = 0f
            var best: Vec3? = null
            for (index in 1 until line.size) {
                val a = line[index - 1]
                val b = line[index]
                val t = crossing(a, b, index, line.size - 1, origin, forward) ?: continue
                val point = a + (b - a) * t
                val lateral = abs((point - origin).dotHorizontal(right))
                if (best == null || lateral < bestLateral) {
                    bestLateral = lateral
                    best = point
                }
            }
            return best
        }

        /** [s0], the [vertices] more than 0.1 m inside, and [s1], with points between any more than 16 m apart. */
        private fun stationsBetween(s0: Float, s1: Float, vertices: List<Float>): List<Float> {
            val dense = ArrayList<Float>()
            addDense(dense, null, s0, maxStep = 16f)
            var previous = s0
            for (vertex: Float in vertices) {
                if (vertex > s0 + 0.1f && vertex < s1 - 0.1f) {
                    addDense(dense, previous, vertex, maxStep = 16f)
                    previous = vertex
                }
            }
            addDense(dense, previous, s1, maxStep = 16f)
            return dense
        }

        /** Along [line] in plan, from [face]'s track to its strip when [isOpen] or its fence when not. */
        private fun faceEdge(face: PlatformFace, line: List<Vec3>, side: Float, isOpen: Boolean, platformHeight: Float): PlatformFaceEdge {
            val inset = if (isOpen) {
                Map3DTrackLayoutEngine.PLATFORM_YELLOW_STRIP_INSET_METRES
            } else {
                Map3DTrackLayoutEngine.CLOSED_FENCE_INSET_METRES
            }.toFloat()
            return PlatformFaceEdge(
                faceID = face.faceID,
                edge = face.edge,
                line = line,
                offset = side * (face.effectiveEdgeClearance + inset),
                isOpen = isOpen,
                edgeClearance = face.effectiveEdgeClearance,
                platformHeight = platformHeight,
            )
        }

        /** Where [line]'s ends fall along the reference line, when they are more than 0.5 m apart. */
        private fun projectedRange(line: List<Vec3>?, reference: List<Vec3>, distances: List<Float>): Pair<Float, Float>? {
            if (line == null) return null
            val s0 = DeckSolver.projectOntoPolyline(line.first(), reference, distances) ?: return null
            val s1 = DeckSolver.projectOntoPolyline(line.last(), reference, distances) ?: return null
            val low = SwiftNumbers.min(s0, s1)
            val high = SwiftNumbers.max(s0, s1)
            return if (high - low > 0.5f) low to high else null
        }

        /**
         * An island between two tracks, measured along the first one's edge and
         * cut where either face starts or ends: a face without its own stretch
         * takes the other's, and one that does not reach a slab is fenced there.
         */
        private fun solveIsland(island: Platform, faceA: PlatformFace, faceB: PlatformFace, context: Context): List<PlatformSegment> {
            val fullA = context.fullLine(faceA.edge) ?: return emptyList()
            val rawB = context.fullLine(faceB.edge) ?: return emptyList()
            val refDir = (fullA.last() - fullA.first()).normalizedHorizontal ?: return emptyList()
            val fullB = if ((rawB.last() - rawB.first()).dotHorizontal(refDir) < 0) rawB.reversed() else rawB

            val explicitA = context.faceLine(faceA, island.station)
            val explicitB = context.faceLine(faceB, island.station)
            if (explicitA == null && explicitB == null) return emptyList()
            val distA = DeckSolver.horizontalDistances(fullA)
            if (!(distA.last() > 0.5f)) return emptyList()
            val ownA = projectedRange(explicitA, fullA, distA)
            val ownB = projectedRange(explicitB, fullA, distA)
            val rangeA = ownA ?: ownB ?: return emptyList()
            val rangeB = ownB ?: rangeA

            val breaks = apart(listOf(rangeA.first, rangeA.second, rangeB.first, rangeB.second).sortedWith(SwiftNumbers.ascending))
            val clearA = faceA.effectiveEdgeClearance
            val clearB = faceB.effectiveEdgeClearance
            val height = SwiftNumbers.min(faceA.platformHeight, faceB.platformHeight)
            val narrowest = Map3DTrackLayoutEngine.NARROWEST_PLATFORM_METRES.toFloat()

            val segments = ArrayList<PlatformSegment>()
            for (index in 0 until breaks.size - 1) {
                val s0 = breaks[index]
                val s1 = breaks[index + 1]
                if (!(s1 - s0 > 0.5f)) continue
                val midS = (s0 + s1) * 0.5f
                val aActive = midS >= rangeA.first - 0.1f && midS <= rangeA.second + 0.1f
                val bActive = midS >= rangeB.first - 0.1f && midS <= rangeB.second + 0.1f
                if (!aActive && !bActive) continue
                if (!context.isNew(island, s0, s1)) continue

                val lineA = ArrayList<Vec3>()
                val lineB = ArrayList<Vec3>()
                val spine = ArrayList<Vec3>()
                val widths = ArrayList<Float>()
                var side = faceA.railSide
                for (s in stationsBetween(s0, s1, distA)) {
                    val frame = DeckSolver.samplePolyline(fullA, distA, s) ?: continue
                    val right = frame.forward.horizontalRight
                    val hit = transversePoint(fullB, frame.point, frame.forward, right) ?: continue
                    val lateral = (hit - frame.point).dotHorizontal(right)
                    val width = abs(lateral) - clearA - clearB
                    if (!(width >= narrowest)) continue
                    side = if (lateral >= 0) 1f else -1f
                    val edgeA = frame.point + right * (side * clearA)
                    val edgeB = hit - right * (side * clearB)
                    lineA += frame.point
                    lineB += hit
                    spine += Vec3((edgeA.x + edgeB.x) * 0.5f, SwiftNumbers.min(frame.point.y, hit.y), (edgeA.z + edgeB.z) * 0.5f)
                    widths += width
                }
                if (spine.size < 2) continue

                val faces = listOf(
                    faceEdge(faceA, lineA, side, aActive && faceA.boardRule.isBoardingOpen, height),
                    faceEdge(faceB, lineB, -side, bActive && faceB.boardRule.isBoardingOpen, height),
                )
                segments += PlatformSegment(
                    station = island.station,
                    level = island.level,
                    islandID = island.islandID,
                    structure = island.structure,
                    isIsland = true,
                    startMetres = s0,
                    endMetres = s1,
                    spine = spine,
                    widths = widths,
                    slabOffsets = List(spine.size) { 0f },
                    platformHeight = height,
                    slabDepth = height + BED_DROP,
                    openEdges = faces.filter { it.isOpen },
                    closedFences = faces.filterNot { it.isOpen },
                )
            }
            return segments
        }

        /** A platform of the standard width beside one track. */
        private fun solveSide(platform: Platform, face: PlatformFace, context: Context): PlatformSegment? {
            val line = context.faceLine(face, platform.station) ?: return null
            val length = DeckSolver.horizontalDistances(line).last()
            if (!(length > 0.5f)) return null
            if (!context.isNew(platform, 0f, length)) return null
            val width = Map3DTrackLayoutEngine.SIDE_PLATFORM_WIDTH_METRES.toFloat()
            val slabOffset = face.railSide * (face.effectiveEdgeClearance + width * 0.5f)
            val edge = faceEdge(face, line, face.railSide, face.boardRule.isBoardingOpen, face.platformHeight)
            return PlatformSegment(
                station = platform.station,
                level = platform.level,
                islandID = platform.islandID,
                structure = platform.structure,
                isIsland = false,
                startMetres = 0f,
                endMetres = length,
                spine = line,
                widths = List(line.size) { width },
                slabOffsets = List(line.size) { slabOffset },
                platformHeight = face.platformHeight,
                slabDepth = face.platformHeight + BED_DROP,
                openEdges = listOf(edge).filter { it.isOpen },
                closedFences = listOf(edge).filterNot { it.isOpen },
            )
        }
    }

    // endregion
}
