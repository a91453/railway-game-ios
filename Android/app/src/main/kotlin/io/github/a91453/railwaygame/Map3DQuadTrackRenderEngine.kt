package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.SwiftNumbers
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Barrier
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckRun
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckSection
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckSolver
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.LayoutSpec
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PierRow
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Platform
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.TrackSlot
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Vec3
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.ExpressSide
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadSection
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackOrder
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackRole
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.sqrt

/** Decision 2215. Scene metres, after projection. Mesh calls become immutable geometry records. */
internal object Map3DQuadTrackRenderEngine {
    enum class TrackKind { BALLAST, SLAB, THIRD_RAIL, RUBBER, EMBEDDED, WIRED_METRO }

    data class Look(
        val deckWidth: Float, val slabDepth: Float, val girderWidth: Float, val girderDepth: Float,
        val span: Float, val along: Float, val across: Float, val capDepth: Float, val capAlong: Float,
    )

    enum class Viaduct(val code: Long, private val standard: Look) {
        RAILWAY(21, Look(5f, .5f, 2.8f, 1.8f, 32f, 1.6f, 2.2f, 1.2f, 1.6f)),
        HIGH_SPEED(22, Look(8.5f, .45f, 2.6f, 3.25f, 35f, 3f, 4.4f, 1.6f, 3f)),
        METRO(23, Look(4.4f, .4f, 2.2f, 1.8f, 30f, 1.8f, 1.8f, 1.6f, 2f));

        fun look(kind: TrackSectionKind) = if (this == RAILWAY && kind == TrackSectionKind.BRIDGE) {
            Look(5f, .4f, 4.6f, 1.2f, 63f, 2.4f, 3.2f, 0f, 0f)
        } else standard
    }

    data class Group(val spec: LayoutSpec, val viaduct: Viaduct = Viaduct.RAILWAY) {
        fun resolvedTrackKind(edge: TrackEdgeID) = if (spec.isSlab(edge)) TrackKind.SLAB else TrackKind.BALLAST

        companion object {
            fun from(mains: List<QuadTrackRole>, edges: List<List<TrackEdgeID>>, template: Group): Group? {
                if (mains.size != 4 || edges.size != 4) return null
                return template.copy(spec = template.spec.copy(tracks = mains.zip(edges, ::TrackSlot)))
            }
        }
    }

    data class Member(val group: Group, val slotIndex: Int, val track: QuadTrackRole)

    class Index(val groups: List<Group>) {
        private val main = mutableMapOf<TrackEdgeID, Member>()
        private val auxiliary = mutableMapOf<TrackEdgeID, Group>()
        val islands = groups.flatMap { it.spec.platforms }
        private val byEdge = islands.flatMap { island -> island.faces.map { it.edge to island } }
            .groupBy({ it.first }, { it.second })

        init {
            for (group in groups) {
                for ((index, slot) in group.spec.tracks.withIndex()) {
                    for (edge in slot.edges) main[edge] = Member(group, index, slot.track)
                }
                for (edge in group.spec.auxiliaryEdges) if (edge !in main) auxiliary[edge] = group
            }
        }

        fun member(edge: TrackEdgeID) = main[edge]
        fun groupForAuxiliary(edge: TrackEdgeID) = auxiliary[edge]
        fun owns(edge: TrackEdgeID) = edge in main || edge in auxiliary
        fun explicitTrackKind(edge: TrackEdgeID) = (main[edge]?.group ?: auxiliary[edge])?.resolvedTrackKind(edge)
        fun islands(edge: TrackEdgeID): List<Platform> = byEdge[edge].orEmpty()
        fun covers(station: StationID, edge: TrackEdgeID) = islands(edge).any { it.station == station }
    }

    class Registry(local: List<Group> = emptyList(), shared: List<LayoutSpec> = emptyList()) {
        private val localIDs = local.map { it.spec.id }.toSet()
        val resolvedInjected = local + shared.filter { it.id !in localIDs }.map { Group(it) }
        fun activeGroups(existing: Set<TrackEdgeID>) = resolvedInjected.filter { it.spec.allOwnedEdges.any(existing::contains) }
        fun index(snapshotEdges: Set<TrackEdgeID>) = activeGroups(snapshotEdges).takeIf { it.isNotEmpty() }?.let(::Index)
        fun signature(worldEdges: Set<TrackEdgeID>) = activeGroups(worldEdges).map(::fingerprint)
    }

    // Presentation mixes the viaduct and omits railSide, unlike the shared layout registry.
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
    }

    fun fingerprint(group: Group): ULong {
        val spec = group.spec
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
        hash.mix(group.viaduct.code)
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

    data class CarPose(
        val train: TrainID, val carIndex: Int, val front: Vec3, val back: Vec3,
        val centre: Vec3, val forward: Vec3, val lateralOffset: Float = 0f,
    )

    /** Supply Map3DTrains.cars and the scene projection with its fallback height. */
    fun <T : Any> carPoses(
        train: TrainID, cars: List<List<T>>, project: (T) -> Vec3, embeddedRailY: (Vec3) -> Float? = { null },
    ): List<CarPose> {
        fun rail(point: T): Vec3 {
            val p = project(point) + Vec3(0f, .85f, 0f)
            return embeddedRailY(p)?.let { p.copy(y = it) } ?: p
        }
        return cars.mapIndexedNotNull { i, car ->
            if (car.isEmpty()) return@mapIndexedNotNull null
            val a = rail(car.first())
            val b = rail(car.last())
            val along = a - b
            if (along.length > 1f) CarPose(train, i, a, b, (a + b) * .5f, normalized(along) ?: Vec3(0f, 0f, -1f)) else null
        }
    }

    data class Span(
        val group: Group, val slotIndex: Int, val edgeID: TrackEdgeID, val points: List<Vec3>,
        val kind: TrackSectionKind, val barrier: Barrier = group.spec.barrierKind(edgeID),
        val grounds: List<Float> = List(points.size) { 0f }, val viaduct: Viaduct = group.viaduct,
        val lineIndex: Int = slotIndex,
    )

    /** A crossing already located by the scene, with the two horizontal unit directions. */
    data class Diamond(
        val point: Vec3, val first: Vec3, val second: Vec3, val firstGauge: Float = 1.067f, val secondGauge: Float = 1.067f,
    )

    private fun cutDiamonds(line: List<Vec3>, offset: Float, diamonds: List<Diamond>): List<List<Vec3>> {
        if (diamonds.isEmpty()) return listOf(line)
        val travelled = mutableListOf(0f)
        for (i in 1 until line.size) travelled += travelled.last() + (line[i] - line[i - 1]).horizontalLength
        val total = travelled.last()
        val gaps = mutableListOf<ClosedFloatingPointRange<Float>>()
        for (start in listOf(true, false)) {
            val end = if (start) line.first() else line.last()
            val next = if (start) line[1] else line[line.lastIndex - 1]
            val crossing = diamonds.firstOrNull {
                (it.point - end).horizontalLength < .05f && abs(it.point.y - end.y) < .5f
            } ?: continue
            val chord = direction(next - end) ?: continue
            val first = crossing.first
            val second = crossing.second
            val way = listOf(first, first * -1f, second, second * -1f).maxBy { it.dotHorizontal(chord) }
            val isFirst = abs(way.dotHorizontal(first)) > abs(way.dotHorizontal(second))
            val normal = (if (isFirst) second else first).horizontalRight
            val across = way.horizontalRight * (if (start) offset else -offset)
            val towards = way.dotHorizontal(normal)
            val sine = abs(towards)
            if (sine <= .01f) continue
            val half = ((if (isFirst) crossing.secondGauge else crossing.firstGauge) + .14f) / 2
            val corner = listOf(half, -half).map { (it - across.dotHorizontal(normal)) / towards }
                .filter { it > 0 }.minOrNull() ?: continue
            val near = corner - (.14f / 2 + .05f) / sine
            val far = corner - .14f / 2 / sine
            if (near > 0) gaps += if (start) near..far else (total - far)..(total - near)
        }
        if (gaps.isEmpty()) return listOf(line)
        fun point(distance: Float): Vec3 {
            val i = (travelled.indices.firstOrNull { travelled[it] >= distance } ?: line.lastIndex).coerceAtLeast(1)
            val length = travelled[i] - travelled[i - 1]
            val share = if (length > 0) (distance - travelled[i - 1]) / length else 0f
            return line[i - 1] + (line[i] - line[i - 1]) * unit(share)
        }
        var from = 0f
        val pieces = mutableListOf<List<Vec3>>()
        for (gap in gaps.sortedBy { it.start } + listOf(total..total)) {
            val to = minOf(gap.start, total)
            if (to - from > .01f) {
                pieces += listOf(point(from)) + line.filterIndexed { i, _ -> travelled[i] > from && travelled[i] < to } + point(to)
            }
            from = maxOf(from, gap.endInclusive)
        }
        return pieces
    }

    data class Ribbon(val width: Float, val offset: Float, val lift: Float, val depth: Float = 0f)
    data class Rail(val line: List<Vec3>, val offset: Float, val width: Float = .14f, val depth: Float = .2f)
    data class Bed(
        val line: List<Vec3>, val track: TrackKind, val railOffset: Float, val rails: List<Rail>,
        val width: Float = 3.4f, val lift: Float = -.21f, val depth: Float = .14f,
    ) {
        val nearDetails = if (track == TrackKind.SLAB) listOf(
            Ribbon(2.6f, 0f, -.2f, .35f - .2f), Ribbon(.3f, -railOffset, -.2f + .02f), Ribbon(.3f, railOffset, -.2f + .02f),
        ) else emptyList()
        val embeddedSurface = if (track == TrackKind.EMBEDDED) listOf(
            Ribbon(.25f, -(2.9f + .25f) / 2, 0f, .35f), Ribbon(.25f, (2.9f + .25f) / 2, 0f, .35f), Ribbon(2.9f, 0f, -.04f),
        ) else emptyList()
    }

    class Scene(
        val ground: (Float, Float) -> Float = { _, _ -> 0f },
        val drawnGround: (Float, Float) -> Float = ground,
        val diamonds: List<Diamond> = emptyList(),
        val lowerTracks: List<List<Vec3>> = emptyList(),
        val excluded: (Vec3) -> Boolean = { false },
        val hangsFromCables: (Float, Float) -> Boolean = { _, _ -> false },
        val roadBlocks: (Vec3, Vec3, Float, Float) -> Boolean = { _, _, _, _ -> false },
    ) {
        val pending = mutableListOf<Span>()
        val beds = mutableListOf<Bed>()
        val builtRuns = mutableListOf<BuiltRun>()

        fun addQuadTrackElevatedSpan(
            points: List<Vec3>, member: Member, edge: TrackEdgeID, kind: TrackSectionKind,
            viaduct: Viaduct, track: TrackKind, gauges: List<Float>,
        ) {
            if (points.size < 2) return
            pending += Span(member.group, member.slotIndex, edge, points, kind,
                grounds = points.map { ground(it.x, it.z) }, viaduct = viaduct)
            val offset = (gauges.first() + .14f) / 2
            var start = 0
            var length = 0f
            for (i in 1 until points.size) {
                length += (points[i] - points[i - 1]).length
                if (length < 256 && i != points.lastIndex) continue
                val piece = points.subList(start, i + 1).toList()
                val rails = listOf(-1f, 1f).flatMap { side ->
                    cutDiamonds(piece, side * offset, diamonds).map { Rail(it, side * offset) } +
                        gauges.drop(1).map { Rail(piece, side * (it + .14f) / 2) }
                }
                beds += Bed(piece, track, offset, rails)
                start = i
                length = 0f
            }
        }

        fun addQuadViaducts() {
            val groups = pending.groupBy { it.group.spec.id }
            pending.clear()
            for (group in groups.values) for (cluster in clusters(group, false)) {
                val alignment = Alignment.create(cluster, false) ?: continue
                val slices = alignment.stations().mapNotNull(alignment::slice)
                for (run in runSpans(slices)) {
                    val first = cluster.first().span
                    val sections = (run.startSlice..run.endSlice).mapNotNull {
                        deckSection(slices[it], run.slots, first.group.spec.baselineDeckWidth)
                    }
                    if (sections.size >= 2) builtRuns += emit(first, run.slots, sections, this)
                }
            }
        }
    }

    fun normalized(v: Vec3): Vec3? = v.length.let { if (it > 0 && it.isFinite()) v * (1f / it) else null }
    fun direction(v: Vec3) = normalized(v.copy(y = 0f))
    // Swift hypotf rounds once at Float precision. Squaring in Double also keeps
    // every finite Float input in range, unlike the scene vector's Float length.
    fun planLength(dx: Float, dz: Float) = sqrt(dx.toDouble() * dx + dz.toDouble() * dz).toFloat()

    fun distances(points: List<Vec3>): List<Float> {
        var total = 0f
        return points.mapIndexed { i, point ->
            if (i > 0) total += planLength(point.x - points[i - 1].x, point.z - points[i - 1].z)
            total
        }
    }
    private fun either(a: Barrier, b: Barrier): Barrier =
        if (a == Barrier.NOISE_BARRIER || b == Barrier.NOISE_BARRIER) Barrier.NOISE_BARRIER else Barrier.PARAPET

    /** [value] held to 0 to 1. */
    private fun unit(value: Float): Float = SwiftNumbers.min(SwiftNumbers.max(value, 0f), 1f)

    /** The points between [previous] and [current], none further than [maxStep] apart, then [current]. */
    fun addDense(into: MutableList<Float>, previous: Float?, current: Float, maxStep: Float) {
        if (previous != null) {
            val span = current - previous
            if (span > maxStep) {
                val count = SwiftNumbers.roundedUpToLong((span / maxStep).toDouble())
                for (step in 1 until count) into += previous + span * step.toFloat() / count.toFloat()
            }
        }
        into += current
    }

    private fun crossing(a: Vec3, b: Vec3, index: Int, last: Int, origin: Vec3, forward: Vec3, tolerance: Float): Float? {
        val da = (a - origin).dotHorizontal(forward)
        val db = (b - origin).dotHorizontal(forward)
        return if ((da <= 0 && db >= 0) || (da >= 0 && db <= 0)) {
            val denom = db - da
            if (abs(denom) > 1e-6f) unit(-da / denom) else 0f
        } else if (index == 1 && abs(da) <= tolerance) {
            0f
        } else if (index == last && abs(db) <= tolerance) {
            1f
        } else {
            null
        }
    }

    class Sample(val point: Vec3, val ground: Float, val barrier: Barrier)

    class Chain(val span: Span, val samples: List<Sample>) {
        val slotIndex get() = span.slotIndex
        val kind get() = span.kind
        val noise = samples.any { it.barrier == Barrier.NOISE_BARRIER }
        private val minX = SwiftNumbers.least(samples.map { it.point.x }) ?: 0f
        private val maxX = SwiftNumbers.greatest(samples.map { it.point.x }) ?: 0f
        private val minZ = SwiftNumbers.least(samples.map { it.point.z }) ?: 0f
        private val maxZ = SwiftNumbers.greatest(samples.map { it.point.z }) ?: 0f

        val horizontalLength: Float
            get() {
                var total = 0f
                for (index in 1 until samples.size) {
                    val v = samples[index].point - samples[index - 1].point
                    total += planLength(v.x, v.z)
                }
                return total
            }

        fun overlaps(other: Chain, margin: Float): Boolean =
            maxX + margin >= other.minX && minX - margin <= other.maxX &&
                maxZ + margin >= other.minZ && minZ - margin <= other.maxZ

        fun reversed(): Chain = Chain(span, samples.reversed())
    }

    class CrossTrack(val point: Vec3, val offset: Float, val ground: Float, val barrier: Barrier)

    class StationSlice(
        val s: Float,
        val origin: Vec3,
        val forward: Vec3,
        val right: Vec3,
        val tracks: Map<Int, CrossTrack>,
    )

    class RunSpan(val slots: List<Int>, val startSlice: Int, val endSlice: Int)

    /** A place on a line and the way it runs there (what `samplePolyline` returns). */
    internal data class Frame(val point: Vec3, val forward: Vec3)

    private val slotLists: Comparator<List<Int>> = Comparator { a, b ->
        val shared = minOf(a.size, b.size)
        val at = (0 until shared).firstOrNull { a[it] != b[it] }
        if (at == null) a.size.compareTo(b.size) else a[at].compareTo(b[at])
    }

    /** Called once per group. Wires cross changes of viaduct style, slabs do not. */
    fun clusters(spans: List<Span>, overhead: Boolean): List<List<Chain>> {
        val chains = ArrayList<Chain>()
        val grouped = spans.filter { it.points.size > 1 }
            .groupBy { Triple(it.slotIndex, it.kind, if (overhead) null else it.viaduct) }
        for (list in grouped.values) {
            val remaining = list.mapTo(ArrayList()) { span ->
                if (overhead) span.points.map { Sample(it, 0f, span.barrier) }
                else span.points.zip(span.grounds) { point, ground -> Sample(point, ground, span.barrier) }
            }
            while (remaining.isNotEmpty()) {
                var current = remaining.removeAt(0)
                var index = 0
                while (index < remaining.size) {
                    val candidate = remaining[index]
                    val joined = if (current.isEmpty() || candidate.isEmpty()) null else join(current, candidate)
                    if (joined == null) {
                        index += 1
                    } else {
                        current = joined
                        remaining.removeAt(index)
                        index = 0
                    }
                }
                // Swift keeps the first span's line index even for disconnected chains.
                if (current.size > 1) chains += Chain(list[0], current)
            }
        }
        return clusterChains(chains, overhead)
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
    private fun clusterChains(chains: List<Chain>, overhead: Boolean): List<List<Chain>> {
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
                    if (!visited[other] && chains[other].kind == base.kind &&
                        (overhead || chains[other].span.viaduct == base.span.viaduct) && base.overlaps(chains[other], margin = 40f)) {
                        visited[other] = true
                        cluster += chains[other]
                    }
                }
            }
            clusters += cluster.sortedBy { it.slotIndex }
        }
        return clusters
    }



    /** Longest chain, then lowest slot. Reverse the others into its direction
     * before projecting vertices and intersecting the transverse planes. */
    class Alignment private constructor(
        val chains: List<Chain>, val spine: List<Vec3>, val spineDist: List<Float>,
        val refDir: Vec3, val overhead: Boolean,
    ) {
        val totalLength = spineDist.last()

        companion object {
            fun create(rawCluster: List<Chain>, overhead: Boolean): Alignment? {
                val lengths = rawCluster.map { it.horizontalLength }
                var spineIndex = 0
                for (index in rawCluster.indices) {
                    val best: Float = lengths[spineIndex]
                    val length: Float = lengths[index]
                    val isLonger = if (best != length) best < length else rawCluster[spineIndex].slotIndex > rawCluster[index].slotIndex
                    if (isLonger) spineIndex = index
                }
                val spineEnds = rawCluster[spineIndex].samples
                val refDir = direction(spineEnds.last().point - spineEnds.first().point) ?: return null
                val chains = rawCluster.map { chain ->
                    val run = chain.samples.last().point - chain.samples.first().point
                    if (run.dotHorizontal(refDir) < 0) chain.reversed() else chain
                }

                val spine = chains[spineIndex].samples.map { it.point }
                val spineDist = distances(spine)
                val totalLength = spineDist.last()
                if (!(totalLength > (if (overhead) .5f else .1f))) return null

                return Alignment(chains, spine, spineDist, refDir, overhead)
            }
        }

        fun slice(s: Float): StationSlice? {
            val frame = samplePolyline(spine, spineDist, s) ?: return null
            val right = frame.forward.horizontalRight
            val tracks = mutableMapOf<Int, CrossTrack>()
            for (chain in chains) {
                val hit = intersectTransverse(chain.samples, frame.point, frame.forward, right, overhead, chain.noise) ?: continue
                tracks[chain.slotIndex] = hit
            }
            return StationSlice(s, frame.point, frame.forward, right, tracks)
        }

        fun stations(control: List<Float> = spineDist): List<Float> {
            val raw = ArrayList(control)
            for (chain in chains) {
                for (sample in chain.samples) {
                    val projected = DeckSolver.projectOntoPolyline(sample.point, spine, spineDist) ?: continue
                    raw += SwiftNumbers.min(SwiftNumbers.max(projected, 0f), totalLength)
                }
            }
            raw.sortWith(SwiftNumbers.ascending)
            val stations = apart(raw)
            if (totalLength - stations.last() > 0.05f) stations += totalLength
            if (overhead) return stations
            val dense = ArrayList<Float>()
            for ((index, s) in stations.withIndex()) addDense(dense, if (index > 0) stations[index - 1] else null, s, maxStep = 16f)
            return dense
        }
    }
    /** The stretches of slices over which the same tracks share a deck, by where they start and then by track. */
    fun runSpans(slices: List<StationSlice>): List<RunSpan> {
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

    /** Portal walls and the concrete deck must widen around the same centre. */
    fun deckEdges(first: Float, last: Float, count: Int, baselineWidth: Float): Pair<Float, Float> {
        val shoulder = Map3DTrackLayoutEngine.DECK_SHOULDER_METRES.toFloat()
        var leftEdge = first - shoulder
        var rightEdge = last + shoulder
        if (count == 4) {
            val rawWidth = rightEdge - leftEdge
            if (rawWidth < baselineWidth) {
                val expand = (baselineWidth - rawWidth) * 0.5f
                leftEdge -= expand
                rightEdge += expand
            }
        }
        return leftEdge to rightEdge
    }

    /** The deck under [slots] at [slice], or `null` when one of them is not there. */
    private fun deckSection(slice: StationSlice, slots: List<Int>, baselineWidth: Float): DeckSection? {
        val members = slots.mapNotNull { slice.tracks[it] }.sortedWith { a, b -> SwiftNumbers.ascending.compare(a.offset, b.offset) }
        if (members.size != slots.size || members.isEmpty()) return null
        val (leftEdge, rightEdge) = deckEdges(members.first().offset, members.last().offset, members.size, baselineWidth)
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

    /** The two girders under three or more tracks: midway in each pair, or under the third of three. */
    private fun girderPair(offsets: List<Float>): List<Float> {
        val count = offsets.size
        return listOf(
            (offsets[0] + offsets[1]) * 0.5f,
            if (count == 3) offsets[2] else (offsets[count - 2] + offsets[count - 1]) * 0.5f,
        )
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
        val forward = direction(b - a) ?: return null
        return Frame(a + (b - a) * t, forward)
    }

    /** Where [samples] crosses the slice at [origin], nearest to it and within 45 m. */
    fun intersectTransverse(
        samples: List<Sample>, origin: Vec3, forward: Vec3, right: Vec3, overhead: Boolean, noise: Boolean = false,
    ): CrossTrack? {
        var bestLateral = 0f
        var best: CrossTrack? = null
        for (index in 1 until samples.size) {
            val a = samples[index - 1]
            val b = samples[index]
            val t = crossing(a.point, b.point, index, samples.size - 1, origin, forward, if (overhead) .5f else .25f) ?: continue
            val point = a.point + (b.point - a.point) * t
            val offset = (point - origin).dotHorizontal(right)
            val lateral = abs(offset)
            if (!(lateral <= 45f)) continue
            if (best == null || lateral < bestLateral) {
                bestLateral = lateral
                best = CrossTrack(point, offset, a.ground + (b.ground - a.ground) * t,
                    if (overhead && noise) Barrier.NOISE_BARRIER else either(a.barrier, b.barrier))
            }
        }
        return best
    }

    fun apart(sorted: List<Float>): MutableList<Float> {
        val kept = ArrayList<Float>()
        for (s: Float in sorted) if (kept.isEmpty() || !(s - kept.last() < 0.25f)) kept += s
        return kept
    }

    data class Box(val base: Vec3, val forward: Vec3, val length: Float, val width: Float, val height: Float)
    data class Piece(
        val sections: List<DeckSection>, val walls: List<Pair<Float, Float>>,
        val ribs: List<Box>, val shadowRows: List<List<Vec3>>, val darkness: Float = .26f,
    )
    data class BuiltRun(
        val deck: DeckRun, val look: Look, val pieces: List<Piece>, val ends: List<List<Vec3>>,
    ) {
        val slabLift = -.35f
        val girderLift = slabLift - look.slabDepth
        val girderDepth = look.girderDepth - look.slabDepth
        val barrierLift = slabLift + deck.barrier.height
        val barrierSideCount = 2
        val pierRowCount = deck.piers.size
        val shadowStripCount = if (pieces.any { it.shadowRows.isNotEmpty() }) 1 else 0
        val pierLegCount = deck.piers.sumOf { it.legFeet.size }
        val boxes = deck.piers.flatMap { row ->
            row.legFeet.map { Box(it, row.forward, row.pierAlong, row.pierAcross, maxOf(row.capFootY - it.y, .1f)) } +
                Box(row.capCenter, row.forward, row.capAlong, row.capWidth, row.capDepth)
        }
    }

    private fun DeckSection.at(offset: Float, y: Float) =
        Vec3(spine.x + right.x * offset, y, spine.z + right.z * offset)

    private fun emit(span: Span, slots: List<Int>, sections: List<DeckSection>, scene: Scene): BuiltRun {
        val look = span.viaduct.look(span.kind)
        val barrier = sections.fold(Barrier.PARAPET) { b, s -> either(b, s.barrier) }
        val pieces = mutableListOf<Piece>()
        var start = 0
        for (i in 1 until sections.size) {
            if (sections[i].s - sections[start].s < 256 && i != sections.lastIndex) continue
            val slice = sections.subList(start, i + 1)
            start = i
            val height = slice.fold(0f) { sum, s -> sum + (s.railY - s.ground) } / slice.size
            val spread = minOf(5f, 1.5f + height * .15f)
            val rows = if (height <= 2) emptyList() else slice.map { s ->
                listOf(s.leftEdge - spread, s.leftEdge, s.rightEdge, s.rightEdge + spread).map {
                    val p = s.spine + s.right * it
                    p.copy(y = scene.drawnGround(p.x, p.z) + .4f)
                }
            }
            fun walls(s: DeckSection) = s.leftEdge + barrier.width * .5f to s.rightEdge - barrier.width * .5f
            val ribs = mutableListOf<Box>()
            if (barrier == Barrier.NOISE_BARRIER) {
                val bay = Barrier.PANEL_SPACING
                var at = ceil(slice.first().s / bay) * bay
                while (at <= slice.last().s) {
                    val s = interpolate(slice, at)
                    for (off in walls(s).toList()) {
                        ribs += Box(s.at(off, s.railY - .35f), s.forward, .14f, barrier.width + .06f, barrier.height)
                    }
                    at += bay
                }
            }
            pieces += Piece(slice, slice.map(::walls), ribs, rows)
        }
        val ends = listOf(sections.first(), sections.last()).mapIndexed { i, s ->
            val top = s.railY - .35f
            val a = if (i == 0) s.rightEdge else s.leftEdge
            val b = if (i == 0) s.leftEdge else s.rightEdge
            listOf(s.at(a, top - look.slabDepth), s.at(b, top - look.slabDepth), s.at(b, top), s.at(a, top))
        }
        val detached = slots.size < 4
        val deck = DeckRun(span.group.spec.id, slots, span.kind, sections, barrier, if (slots.size >= 3) 2 else 1,
            piers(sections, detached, look, scene), detached)
        return BuiltRun(deck, look, pieces, ends)
    }

    private fun interpolate(sections: List<DeckSection>, s: Float): DeckSection {
        val first = sections.first()
        if (s <= first.s) return first
        if (s >= sections.last().s) return sections.last()
        val i = sections.indexOfFirst { it.s >= s }
        val a = sections[i - 1]
        val b = sections[i]
        val gap = b.s - a.s
        val t = if (gap > 1e-5f) unit((s - a.s) / gap) else 0f
        fun mix(x: Float, y: Float) = x + (y - x) * t
        val forward = normalized(a.forward * (1 - t) + b.forward * t) ?: a.forward
        val offsets = a.trackOffsets.zip(b.trackOffsets, ::mix)
        val mid = mix(a.deckMid, b.deckMid)
        return DeckSection(s, a.spine + (b.spine - a.spine) * t, forward, forward.horizontalRight,
            mix(a.leftEdge, b.leftEdge), mix(a.rightEdge, b.rightEdge), mid, mix(a.deckWidth, b.deckWidth),
            mix(a.railY, b.railY), mix(a.ground, b.ground), offsets,
            if (offsets.size >= 3) girderPair(offsets) else listOf(mid), either(a.barrier, b.barrier))
    }

    private fun piers(sections: List<DeckSection>, detached: Boolean, look: Look, scene: Scene): List<PierRow> {
        val first = sections.first().s
        val last = sections.last().s
        val span = look.span
        val candidates = mutableListOf<Float>()
        var at = maxOf(span * .5f, ceil((first - span * .5f) / span) * span + span * .5f)
        while (at < last - 2) {
            if (at > first + 2) candidates += at
            at += span
        }
        if (candidates.isEmpty() && last - first >= 8) candidates += (first + last) * .5f
        fun middle(s: DeckSection) = s.at(s.deckMid, s.railY - .35f - look.girderDepth)
        fun clear(s: DeckSection, offsets: List<Float>): Boolean = offsets.all { offset ->
            val foot = s.at(offset, s.ground)
            !scene.roadBlocks(foot, s.forward, look.along * .5f, look.across * .5f) &&
                scene.lowerTracks.none { track ->
                    (1 until track.size).any { i ->
                        val a = track[i - 1]
                        val b = track[i]
                        val delta = b - a
                        val square = delta.dotHorizontal(delta)
                        val t = if (square > 1e-6f) unit((foot - a).dotHorizontal(delta) / square) else 0f
                        val diff = a + delta * t - foot
                        maxOf(a.y, b.y) < s.railY - 1f && planLength(diff.x, diff.z) < 3.5f
                    }
                }
        }
        return candidates.mapNotNull { target ->
            var s = interpolate(sections, target)
            val mid = middle(s)
            if (scene.excluded(mid) || scene.hangsFromCables(mid.x, mid.z)) return@mapNotNull null
            var offsets = s.girderOffsets
            var portal = false
            if (!clear(s, offsets)) {
                var found = false
                var delta = 1f
                search@ while (delta <= span * .3f) {
                    for (sign in listOf(1f, -1f)) {
                        val shifted = target + sign * delta
                        if (shifted < first + 1 || shifted > last - 1) continue
                        val candidate = interpolate(sections, shifted)
                        if (!scene.excluded(middle(candidate)) && clear(candidate, candidate.girderOffsets)) {
                            s = candidate
                            offsets = s.girderOffsets
                            found = true
                            break@search
                        }
                    }
                    delta++
                }
                if (!found) {
                    if (!detached) return@mapNotNull null
                    offsets = (8..32).map { listOf(s.deckMid - it * .5f, s.deckMid + it * .5f) }
                        .firstOrNull { clear(s, it) } ?: return@mapNotNull null
                    portal = true
                }
            }
            val top = middle(s).y
            val depth = maxOf(look.capDepth, 1.2f)
            val feet = offsets.map {
                val p = s.at(it, 0f)
                p.copy(y = scene.drawnGround(p.x, p.z) + .4f)
            }
            if (top - feet.maxOf { it.y } <= .5f) return@mapNotNull null
            val gap = offsets.max() - offsets.min()
            val width = when {
                portal -> gap + look.across
                offsets.size >= 2 -> minOf(s.deckWidth, gap + look.across + 2.8f)
                else -> minOf(s.deckWidth, maxOf(5f, look.across + 2.8f))
            }
            PierRow(s.s, s.forward, s.right, top, top - depth, s.at((offsets.min() + offsets.max()) * .5f, top - depth),
                width, maxOf(look.capAlong, look.along), depth, feet, look.along, look.across, portal)
        }
    }
}
