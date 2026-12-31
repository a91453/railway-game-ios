package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine as Render
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine.Alignment
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine.Box
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine.Index
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine.Span
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine.Viaduct
import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.SwiftNumbers
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Barrier
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckSolver
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Platform
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformFace
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Vec3
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.sqrt

/** Decision 2215. Projected snapshot lines include the rail lift. Origins are in world units. */
internal object Map3DQuadTrackPlatformsOverheadEngine {
    private const val PORTAL_SPACING = 40f
    private const val PORTAL_MAST_WIDTH = .24f
    private const val PORTAL_EDGE_INSET = .54f
    private const val ISLAND_GAP = 9f
    private const val FENCE_INSET = .22f
    private const val FENCE_HEIGHT = 1.15f
    private const val FENCE_POST_SPACING = 2.5f
    private val metre = WorldCoordinate.UNITS_PER_METRE.toDouble()
    private fun up(y: Float) = Vec3(0f, y, 0f)
    private fun TrackProfileStructure.raised() = this == TrackProfileStructure.ELEVATED || this == TrackProfileStructure.BRIDGE
    private fun TrackSectionKind.raised() = this == TrackSectionKind.VIADUCT || this == TrackSectionKind.BRIDGE

    enum class Suppression {
        NONE, ELEVATED, ALL;

        fun suppresses(structure: TrackProfileStructure) = when (this) {
            NONE -> false
            ELEVATED -> structure.raised()
            ALL -> structure != TrackProfileStructure.TUNNEL
        }
    }

    data class Key(val station: StationID, val edge: TrackEdgeID)
    data class SnapshotPlatform(val key: Key, val line: List<Vec3>, val structure: TrackProfileStructure)
    data class SlabKey(val station: StationID, val level: Long, val id: String, val startMM: Long, val endMM: Long)
    data class Side(val line: List<Vec3>, val side: Float, val top: Float)
    data class Clearance(val line: List<Vec3>, val half: Float, val above: Float = 5f, val ground: Float = 0f, val below: Float = .3f)
    data class Guide(val key: Key, val line: List<Vec3>, val offset: Float)
    data class Drops(val left: List<Float>, val right: List<Float>)
    data class Laid(
        val key: Key, val line: List<Vec3>, val offset: Float, val width: Float, val structure: TrackProfileStructure,
        val island: Boolean, val drops: Drops?, val stripOffset: Float, val stripLift: Float,
    ) {
        val onDeck = structure.raised()
        val outside = !island && structure == TrackProfileStructure.SURFACE
        val stripWidth = .3f
        val nightLit = true
    }
    data class Fence(val line: List<Vec3>, val offset: Float, val height: Float, val posts: List<Box>) {
        val rails = listOf(.08f to (height + FENCE_HEIGHT), .06f to (height + FENCE_HEIGHT * .54f))
    }
    data class BuiltPlatform(
        val island: Platform, val startMetres: Float, val endMetres: Float, val spine: List<Vec3>,
        val widths: List<Float>, val offset: Float, val edgeClearance: Float, val platformHeight: Float,
        val suppressedByLandmark: Boolean, val platformLinesRecorded: Int, val openFaceGuideCount: Int,
        val closedFaceFenceCount: Int, val drops: Drops?,
    ) {
        val minWidth = widths.min()
        val maxWidth = widths.max()
        val slabEmitted = !suppressedByLandmark
        val depth = platformHeight + .35f
        val lit = slabEmitted && openFaceGuideCount > 0

        // Builder.addPlatformEnds uses the standard height even for a custom face.
        val ends: List<List<Vec3>> get() {
            if (!slabEmitted) return emptyList()
            val right = across(spine)
            return listOf(0, spine.lastIndex).map { i ->
                val top = spine[i] + up(1.15f)
                val l = top + right[i] * (offset - widths[i] * .5f)
                val r = top + right[i] * (offset + widths[i] * .5f)
                val leftFoot = l - up(drops?.left?.get(i) ?: depth)
                val rightFoot = r - up(drops?.right?.get(i) ?: depth)
                if (i == 0) listOf(leftFoot, rightFoot, r, l) else listOf(rightFoot, leftFoot, l, r)
            }
        }
        val closedFaceLifeCount = 0
        val closedFacePropCount = 0
        val usedPlatformDeck = false
    }
    data class LandmarkAlignment(
        val landmarkID: String, val station: StationID, val structure: TrackProfileStructure,
        val suppressionRule: Suppression, val slabsEmitted: Int, val platformLinesRecorded: Int,
        val openFaceGuidesRecorded: Int, val closedFaceGuidesRecorded: Int, val edgeClearances: List<Float>,
    ) {
        val suppressesStructure = suppressionRule.suppresses(structure)
    }

    // Builder.sample takes 16 m steps from each vertex, then thins within 3 cm in three dimensions.
    private fun sample(geometry: TrackGeometry, start: Long, end: Long, x: Double, y: Double): List<Vec3> {
        if (end <= start) return emptyList()
        val step = (16 * metre).toLong()
        val points = mutableListOf(geometry.location(start).position)
        var next = start + step
        for (s in geometry.distances.filter { it > start && it < end } + end) {
            while (next < s) {
                points += geometry.location(next).position
                next += step
            }
            points += geometry.location(s).position
            next = s + step
        }
        fun vector(a: WorldCoordinate, b: WorldCoordinate) =
            doubleArrayOf((b.x - a.x).toDouble(), (b.y - a.y).toDouble(), (b.z - a.z).toDouble())
        fun dot(a: DoubleArray, b: DoubleArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
        var anchor = 0
        val kept = mutableListOf(points.first())
        for (i in 1 until points.lastIndex) {
            val chord = vector(points[anchor], points[i + 1])
            val length = sqrt(dot(chord, chord))
            if (length > 0 && length <= step && (anchor + 1..i).all {
                    val to = vector(points[anchor], points[it])
                    val along = dot(to, chord) / length
                    along in 0.0..length && dot(to, to) - along * along <= (.03 * metre) * (.03 * metre)
                }) continue
            kept += points[i]
            anchor = i
        }
        kept += points.last()
        return kept.map { Vec3(((it.x - x) / metre).toFloat(), (it.z / metre).toFloat() + .85f, ((it.y - y) / metre).toFloat()) }
    }

    private fun across(line: List<Vec3>): List<Vec3> {
        val parts = line.zipWithNext { a, b -> Render.direction(b - a) }
        var fallback = parts.filterNotNull().firstOrNull() ?: Vec3(0f, 0f, -1f)
        return line.indices.map {
            val a = parts.getOrNull(it - 1)
            val b = parts.getOrNull(it)
            fallback = Render.normalized((a ?: b ?: fallback) + (b ?: a ?: fallback)) ?: fallback
            fallback.horizontalRight
        }
    }

    private class Path(points: List<Vec3>) {
        private val kept = mutableListOf<Vec3>()
        private val distances = mutableListOf<Float>()
        val length get() = distances.lastOrNull() ?: 0f
        init {
            for (p in points) {
                val last = kept.lastOrNull()
                if (last != null && (last - p).length <= .05f) continue
                kept += p
                distances += if (last == null) 0f else length + (p - last).horizontalLength
            }
        }

        fun at(s: Float): Render.Frame {
            val d = s.coerceIn(0f, length)
            var lo = 0
            var hi = kept.lastIndex
            while (hi - lo > 1) {
                val mid = (lo + hi) / 2
                if (distances[mid] <= d) lo = mid else hi = mid
            }
            val span = distances[hi] - distances[lo]
            val t = if (span > 0) (d - distances[lo]) / span else 0f
            val v = kept[hi] - kept[lo]
            return Render.Frame(kept[lo] + v * t, Render.direction(v) ?: Vec3(1f, 0f, 0f))
        }
    }

    private data class FaceLine(val face: PlatformFace, val line: List<Vec3>, val side: Float, val active: Boolean) {
        val open = active && face.boardRule.isBoardingOpen
    }

    class Scene(
        val originX: Double = 0.0, val originY: Double = 0.0,
        val alignments: Map<TrackEdgeID, TrackGeometry> = emptyMap(),
        val platforms: List<SnapshotPlatform> = emptyList(),
        val signals: Set<StationID> = emptySet(),
        val contains: (Double, Double) -> Boolean = { _, _ -> true },
        val openGround: (Float, Float) -> Float = { _, _ -> 0f },
        val drawnGround: (Float, Float) -> Float = openGround,
        val roadSoffit: (Vec3) -> Float? = { null },
        val tracks: List<TrackLine> = emptyList(),
    ) {
        val seen = mutableSetOf<SlabKey>()
        val builtPlatforms = mutableListOf<BuiltPlatform>()
        val platformLines = mutableListOf<List<Vec3>>()
        val guides = mutableListOf<Guide>()
        val laid = mutableListOf<Laid>()
        val fences = mutableListOf<Fence>()
        val builtOverheads = mutableListOf<Overhead>()
        val wires = mutableListOf<Wire>()
        val hangers = mutableListOf<Hanger>()
        val masts = mutableListOf<Mast>()
        val steel = mutableListOf<Wire>()
        val boxes = mutableListOf<Box>()
        private val eligible = platforms.filter { it.line.size > 1 && it.structure != TrackProfileStructure.TUNNEL }
        // Slabs use the first matching snapshot entry. Station clearance uses the last.
        private val byKey = eligible.asReversed().associateBy { it.key }

        private fun visible(p: Vec3) = contains(originX + p.x * metre, originY + p.z * metre)
        private fun fullLine(edge: TrackEdgeID) = alignments[edge]?.let {
            sample(it, 0, it.length, originX, originY).takeIf { line -> line.size > 1 }
        }

        private fun faceLine(face: PlatformFace, station: StationID, cache: Map<Key, SnapshotPlatform> = byKey): List<Vec3>? {
            val range = face.chainageRange
            val geometry = alignments[face.edge]
            if (range == null || geometry == null) return cache[Key(station, face.edge)]?.line
            fun units(m: Double) = SwiftNumbers.roundedToLong(m * metre).coerceIn(0, geometry.length)
            return sample(geometry, units(range.start), units(range.endInclusive), originX, originY).takeIf { it.size > 1 }
        }

        fun quadPlatformSides(edge: TrackEdgeID, index: Index, cache: List<SnapshotPlatform> = platforms): List<Side>? {
            val islands = index.islands(edge)
            if (islands.isEmpty()) return null
            val result = mutableListOf<Side>()
            for (island in islands) {
                if (island.structure == TrackProfileStructure.TUNNEL) continue
                val face = island.faces.firstOrNull { it.edge == edge } ?: continue
                val other = island.faces.firstOrNull { it.edge != edge }
                val lineB = other?.let { b -> cache.firstOrNull { it.key == Key(island.station, b.edge) }?.line }
                for ((key, line) in cache) {
                    if (key != Key(island.station, edge) || line.size < 2) continue
                    var side = face.railSide
                    if (lineB != null && lineB.size > 1) {
                        val mid = line.size / 2
                        val lateral = (lineB[lineB.size / 2] - line[mid]).dotHorizontal(across(line)[mid])
                        if (abs(lateral) > .5f) side = if (lateral >= 0) 1f else -1f
                    }
                    result += Side(line, side, face.platformHeight)
                }
            }
            return result
        }

        fun addQuadStationRoomClearance(index: Index, min: Vec3, max: Vec3): List<Clearance> {
            val cache = eligible.associateBy { it.key }
            return index.islands.filter { it.structure != TrackProfileStructure.TUNNEL }.flatMap { island ->
                island.faces.mapNotNull { face ->
                    val line = faceLine(face, island.station, cache) ?: return@mapNotNull null
                    if (line.none { it.x in min.x - 20..max.x + 20 && it.z in min.z - 20..max.z + 20 }) null
                    else Clearance(line, maxOf(face.effectiveEdgeClearance + 3.2f, 5.5f))
                }
            }
        }

        fun quadStationLandmarkAlignment(
            station: StationID, structure: TrackProfileStructure, id: String, rule: Suppression, groups: List<Render.Group>,
        ): LandmarkAlignment {
            val matching = builtPlatforms.filter { it.island.station == station && it.island.structure == structure }
            val closed = groups.flatMap { it.spec.platforms }.filter { it.station == station && it.structure == structure }
                .flatMap { it.faces }.filterNot { it.boardRule.isBoardingOpen }.map { it.edge }.toSet()
            return LandmarkAlignment(id, station, structure, rule, matching.count { it.slabEmitted },
                matching.sumOf { it.platformLinesRecorded }, matching.sumOf { it.openFaceGuideCount },
                guides.count { it.key.station == station && it.key.edge in closed }, matching.map { it.edgeClearance })
        }

        private fun isNew(island: Platform, start: Float, end: Float) = seen.add(
            SlabKey(island.station, island.level, island.islandID, SwiftNumbers.roundedToLong((start * 1000).toDouble()),
                SwiftNumbers.roundedToLong((end * 1000).toDouble())),
        )

        fun addQuadPlatforms(index: Index, suppressed: Map<StationID, Suppression> = emptyMap()): Set<Key> {
            val handled = mutableSetOf<Key>()
            for (island in index.islands) {
                for (face in island.faces) handled += Key(island.station, face.edge)
                if (island.station in signals || island.structure == TrackProfileStructure.TUNNEL) continue
                val hidden = suppressed[island.station]?.suppresses(island.structure) == true
                val face = island.faces.firstOrNull() ?: continue
                if (island.isIsland) {
                    solveIsland(island, face, island.faces[1], hidden)
                } else {
                    val line = faceLine(face, island.station) ?: continue
                    if (line.none(::visible)) continue
                    val length = Render.distances(line).last()
                    if (length <= .5f || !isNew(island, 0f, length)) continue
                    emit(island, 0f, length, line, List(line.size) { 3.2f }, face.platformHeight,
                        listOf(FaceLine(face, line, face.railSide, true)), hidden)
                }
            }
            return handled
        }
        private fun stationsBetween(s0: Float, s1: Float, vertices: List<Float>): List<Float> {
            val dense = ArrayList<Float>()
            Render.addDense(dense, null, s0, maxStep = 16f)
            var previous = s0
            for (vertex: Float in vertices) {
                if (vertex > s0 + 0.25f && vertex < s1 - 0.25f) {
                    Render.addDense(dense, previous, vertex, maxStep = 16f)
                    previous = vertex
                }
            }
            Render.addDense(dense, previous, s1, maxStep = 16f)
            return dense
        }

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
        private fun solveIsland(island: Platform, faceA: PlatformFace, faceB: PlatformFace, hidden: Boolean) {
            val fullA = fullLine(faceA.edge) ?: return
            val rawB = fullLine(faceB.edge) ?: return
            val refDir = Render.direction(fullA.last() - fullA.first()) ?: return
            val fullB = if ((rawB.last() - rawB.first()).dotHorizontal(refDir) < 0) rawB.reversed() else rawB

            val samples = fullB.map { Render.Sample(it, 0f, Barrier.PARAPET) }
            val explicitA = faceLine(faceA, island.station)
            val explicitB = faceLine(faceB, island.station)
            if ((explicitA.orEmpty() + explicitB.orEmpty()).none(::visible)) return
            val distA = Render.distances(fullA)
            if (!(distA.last() > 0.5f)) return
            val ownA = projectedRange(explicitA, fullA, distA)
            val ownB = projectedRange(explicitB, fullA, distA)
            val rangeA = ownA ?: ownB ?: return
            val rangeB = ownB ?: rangeA

            val breaks = Render.apart(listOf(rangeA.first, rangeA.second, rangeB.first, rangeB.second).sortedWith(SwiftNumbers.ascending))
            val clearA = faceA.effectiveEdgeClearance
            val clearB = faceB.effectiveEdgeClearance
            val height = SwiftNumbers.min(faceA.platformHeight, faceB.platformHeight)
            val narrowest = Map3DTrackLayoutEngine.NARROWEST_PLATFORM_METRES.toFloat()

            for (index in 0 until breaks.size - 1) {
                val s0 = breaks[index]
                val s1 = breaks[index + 1]
                if (!(s1 - s0 > 0.5f)) continue
                val midS = (s0 + s1) * 0.5f
                val aActive = midS >= rangeA.first - 0.1f && midS <= rangeA.second + 0.1f
                val bActive = midS >= rangeB.first - 0.1f && midS <= rangeB.second + 0.1f
                if (!aActive && !bActive) continue
                if (!isNew(island, s0, s1)) continue

                val lineA = ArrayList<Vec3>()
                val lineB = ArrayList<Vec3>()
                val spine = ArrayList<Vec3>()
                val widths = ArrayList<Float>()
                var side = faceA.railSide
                for (s in stationsBetween(s0, s1, distA)) {
                    val frame = Render.samplePolyline(fullA, distA, s) ?: continue
                    val right = frame.forward.horizontalRight
                    val hit = Render.intersectTransverse(samples, frame.point, frame.forward, right, true)?.point ?: continue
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

                emit(island, s0, s1, spine, widths, height, listOf(
                    FaceLine(faceA, lineA, side, aActive), FaceLine(faceB, lineB, -side, bActive),
                ), hidden)
            }
        }

        private fun drops(line: List<Vec3>, offset: Float, widths: List<Float>, depth: Float): Drops {
            val right = across(line)
            fun edge(sign: Float): List<Float> {
                val points = line.indices.map { line[it] + right[it] * (offset + sign * (widths[it] * .5f)) }
                return points.mapIndexed { i, p ->
                    var ground = openGround(p.x, p.z)
                    for (j in listOf(i - 1, i + 1)) {
                        if (j !in points.indices) continue
                        val mid = (p + points[j]) * .5f
                        ground = minOf(ground, openGround(mid.x, mid.z))
                    }
                    maxOf(depth, line[i].y + 1.15f - (ground - .3f))
                }
            }
            return Drops(edge(-1f), edge(1f))
        }

        private fun emit(
            island: Platform, start: Float, end: Float, spine: List<Vec3>, widths: List<Float>,
            height: Float, faces: List<FaceLine>, hidden: Boolean,
        ) {
            val width = if (island.isIsland) widths.min() * .5f else 3.2f
            val offset = if (island.isIsland) 0f else faces.first().side * (faces.first().face.effectiveEdgeClearance + width * .5f)
            val drops = if (hidden || island.structure.raised()) null else drops(spine, offset, widths, height + .35f)
            for (entry in faces) {
                val (face, line, side, active) = entry
                val clear = face.effectiveEdgeClearance
                val key = Key(island.station, face.edge)
                if (active) platformLines += line
                if (entry.open) guides += Guide(key, line, side * clear)
                if (hidden) continue
                if (entry.open) {
                    laid += Laid(key, line, side * (clear + width * .5f), width, island.structure,
                        island.isIsland, if (island.isIsland) null else drops, side * (clear + .35f), height + .01f)
                } else {
                    val path = Path(line)
                    if (path.length < 1) continue
                    val inset = side * (clear + FENCE_INSET)
                    val count = maxOf(1, ceil(path.length / FENCE_POST_SPACING).toInt())
                    val posts = (0..count).map {
                        val at = path.at(minOf(path.length, path.length * it / count))
                        Box(at.point + at.forward.horizontalRight * inset + up(height), at.forward, .08f, .08f, FENCE_HEIGHT)
                    }
                    fences += Fence(line, inset, height, posts)
                }
            }
            builtPlatforms += BuiltPlatform(island, start, end, spine, widths, offset, faces.minOf { it.face.effectiveEdgeClearance },
                height, hidden, faces.count { it.active }, faces.count { it.open }, if (hidden) 0 else faces.count { !it.open }, drops)
        }

        private fun addHanger(p: Vec3, right: Vec3, contact: Vec3, roof: Float) {
            hangers += Hanger(p, right, contact, roof)
            val middle = p.copy(y = roof)
            val half = right * .9f
            val anchor = contact.copy(y = roof)
            steel += Wire(middle - half, middle + half, .08f)
            steel += Wire(anchor, anchor - up(.2f), .16f)
            steel += Wire(anchor - up(.2f), contact, .06f)
        }

        private fun addSinglePole(p: Vec3, forward: Vec3, right: Vec3, offset: Float, foot: Float, contact: Vec3) {
            val base = p.copy(y = foot) + right * offset
            boxes += Box(base, forward, .6f, .6f, .25f)
            boxes += Box(base, forward, .22f, .22f, p.y + 6.4f - foot)
            val arm = base.copy(y = p.y + 5.95f)
            val anchor = contact.copy(y = arm.y)
            val end = anchor - right * .3f
            val delta = end - arm
            steel += Wire(arm, end, .11f)
            steel += Wire(base.copy(y = p.y + 5.2f - .4f), arm + delta * .45f, .07f)
            steel += Wire(arm + delta * .08f, arm + delta * .2f, .16f)
            steel += Wire(anchor, contact, .06f)
        }

        private fun connect(points: List<Support>) {
            for (i in 1 until points.size) {
                val a = points[i - 1]
                val b = points[i]
                val sag = if (a.lowered || b.lowered) minOf(.35f,
                    minOf(a.messenger.y - a.contact.y, b.messenger.y - b.contact.y) * .5f) else .35f
                val mid = (a.messenger + b.messenger) * .5f - up(sag)
                wires += Wire(a.contact, b.contact)
                wires += Wire(a.messenger, mid)
                wires += Wire(mid, b.messenger)
            }
        }

        private fun tunnel(span: Span) {
            val path = Path(span.points)
            if (path.length < 1f) return
            val supports = mutableListOf(0f)
            while (path.length - supports.last() > .5f) {
                val last = supports.last()
                val from = path.at(last).point
                var end = minOf(last + 40f, path.length)
                while (end - last > 4) {
                    val right = Render.direction(path.at(end).point - from)?.horizontalRight ?: break
                    var probe = last + 2f
                    while (probe < end && abs((path.at(probe).point - from).dotHorizontal(right)) <= .3f) probe += 2
                    if (probe >= end) break
                    end -= 2
                }
                supports += end
            }
            connect(supports.mapIndexed { i, distance ->
                val (p, forward) = path.at(distance)
                val right = forward.horizontalRight
                val contact = p + right * stagger(i) + up(5.2f)
                val at = when (i) {
                    0 -> path.at(minOf(3f, path.length / 2)).point
                    supports.lastIndex -> path.at(maxOf(path.length - 3, path.length / 2)).point
                    else -> p
                }
                addHanger(at, right, contact + (at - p), at.y + 6f - .08f / 2)
                Support(contact, p + up(5.9f), false)
            })
        }

        val overheadSpans = mutableListOf<Span>()
        val overheadLineIndices = mutableSetOf<Int>()

        /** Same handoff as SceneTrack. The builder receives only enabled main tracks. */
        fun registerOverhead(span: Span, guided: Boolean = false) {
            if (guided || !span.group.spec.overheadEnabled) return
            overheadLineIndices += span.lineIndex
            overheadSpans += span
        }

        fun addQuadOverheadLines(spans: List<Span> = overheadSpans) {
            val (tunnels, open) = spans.partition { it.kind == TrackSectionKind.TUNNEL }
            tunnels.forEach(::tunnel)
            for (group in open.groupBy { it.group.spec.id }.values) for (cluster in Render.clusters(group, true)) {
                val axis = Alignment.create(cluster, true) ?: continue
                val start = axis.spine.first()
                val phase = ((originX / metre).toFloat() + start.x) * axis.refDir.x +
                    ((originY / metre).toFloat() + start.z) * axis.refDir.z
                val control = ticks(0f, axis.totalLength, phase, true)
                val slices = axis.stations(control).mapNotNull(axis::slice)
                for (run in Render.runSpans(slices)) {
                    val a = slices[run.startSlice].s
                    val b = slices[run.endSlice].s
                    if (b - a > .5f) emitRun(axis, phase, run.slots, a, b)
                }
            }
        }

        private fun ticks(a: Float, b: Float, phase: Float, control: Boolean): List<Float> {
            val stations = mutableListOf(a)
            var tick = ceil((phase + a) / PORTAL_SPACING) * PORTAL_SPACING
            while (if (control) tick <= phase + b + .01f else tick < phase + b - .01f) {
                val local = tick - phase
                if (local > a + .25f && local < b - .25f) stations += local
                tick += PORTAL_SPACING
            }
            stations += b
            return stations
        }

        private fun portals(axis: Alignment, a: Float, b: Float, phase: Float): List<Render.StationSlice> {
            val result = mutableListOf(a)
            fun point(s: Float) = Render.samplePolyline(axis.spine, axis.spineDist, s)?.point
            fun strays(from: Float, to: Float): Boolean {
                val p = point(from) ?: return false
                val q = point(to) ?: return false
                val right = Render.direction(q - p)?.horizontalRight ?: return false
                var probe = from + 2
                while (probe < to - .5f) {
                    val hit = point(probe)
                    if (hit != null && abs((hit - p).dotHorizontal(right)) > .3f) return true
                    probe += 2
                }
                return false
            }
            fun split(from: Float, to: Float) {
                val length = to - from
                if (length > 4 && (length > PORTAL_SPACING + .01f || strays(from, to))) {
                    val mid = (from + to) * .5f
                    split(from, mid)
                    split(mid, to)
                } else result += to
            }
            val raw = ticks(a, b, phase, false)
            for (i in 1 until raw.size) split(raw[i - 1], raw[i])
            return result.mapNotNull(axis::slice)
        }

        private fun projection(p: Vec3, a: Vec3, b: Vec3, limit: Float): Float? {
            val v = b - a
            val square = v.dotHorizontal(v)
            if (square <= 1e-6f) return null
            val t = ((p - a).dotHorizontal(v) / square).coerceIn(0f, 1f)
            val d = a + v * t - p
            return if (Render.planLength(d.x, d.z) <= limit) t else null
        }

        private fun hasPlatform(p: Vec3) = laid.any { platform ->
            val line = platform.line
            line.isNotEmpty() && abs(line.first().y - p.y) < 2f && (1 until line.size).any {
                projection(p, line[it - 1], line[it], abs(platform.offset) + platform.width * .5f + .5f) != null
            }
        }

        private fun upperSoffit(p: Vec3, own: Set<Int>): Float? {
            var lowest: Float? = null
            for ((i, track) in tracks.withIndex()) {
                if (i in own || !track.kind.raised()) continue
                val look = track.viaduct.look(track.kind)
                for (j in 1 until track.points.size) {
                    val a = track.points[j - 1]
                    val b = track.points[j]
                    if (minOf(a.y, b.y) <= p.y + 4) continue
                    val t = projection(p, a, b, look.deckWidth * .5f) ?: continue
                    val soffit = a.y + (b.y - a.y) * t - .35f - look.girderDepth
                    if (lowest == null || soffit < lowest) lowest = soffit
                }
            }
            return lowest
        }

        /** Lowered supports still carry wires but do not count toward portal spacing. */
        private fun emitRun(axis: Alignment, phase: Float, slots: List<Int>, start: Float, end: Float) {
            val slices = portals(axis, start, end, phase)
            if (slices.size < 2) return
            val span = axis.chains.first().span
            val elevated = span.kind.raised()
            val lines = slots.associateWith { slot -> axis.chains.first { it.slotIndex == slot }.span.lineIndex }
            val own = lines.values.toSet()
            val supports = slots.associateWith { mutableListOf<Support>() }
            val stations = mutableListOf<Float>()
            val positions = mutableListOf<Vec3>()
            val offsets = mutableListOf<Float>()
            var islands = 0
            var overlaps = 0
            var barrier = Barrier.PARAPET
            var leftWall = 0f..0f
            var rightWall = 0f..0f
            for ((order, slice) in slices.withIndex()) {
                val members = slots.mapNotNull { slot -> slice.tracks[slot]?.let { slot to it } }
                    .sortedWith { a, b -> SwiftNumbers.ascending.compare(a.second.offset, b.second.offset) }
                if (members.isEmpty()) continue
                val first = members.first().second
                val last = members.last().second
                val railY = members.minOf { it.second.point.y }
                barrier = if (members.any { it.second.barrier == Barrier.NOISE_BARRIER }) Barrier.NOISE_BARRIER else Barrier.PARAPET
                val low = members.mapNotNull { (_, member) ->
                    val p = member.point
                    listOfNotNull(roadSoffit(p), upperSoffit(p, own)).filter { it - p.y < 6.4f + .3f }.minOrNull()
                }.minOrNull()
                val contactHeight = if (low == null) 5.2f else maxOf(low - railY - .3f, 4.2f)
                val messengerHeight = if (low == null) 5.9f else contactHeight + .3f - .1f
                val contacts = members.map { (slot, member) ->
                    val contact = member.point + slice.right * stagger(order) + up(contactHeight)
                    supports.getValue(slot) += Support(contact, member.point + up(messengerHeight), low != null)
                    if (low != null) addHanger(member.point, slice.right, contact, low - .08f / 2)
                    contact
                }
                if (low != null) continue

                val (left, right) = Render.deckEdges(first.offset, last.offset, members.size, span.group.spec.baselineDeckWidth)
                val rib = if (barrier == Barrier.NOISE_BARRIER) .03f else 0f
                leftWall = (left - rib)..(left + barrier.width + rib)
                rightWall = (right - barrier.width - rib)..(right + rib)
                val l = if (elevated) left + PORTAL_EDGE_INSET else first.offset - 2.45f
                val r = if (elevated) right - PORTAL_EDGE_INSET else last.offset + 2.45f
                val single = members.size == 1
                val columns = mutableListOf<Float>()
                if (!single) {
                    columns += l
                    for (i in 1 until members.size) {
                        val a = members[i - 1].second.offset
                        val b = members[i].second.offset
                        if (b - a >= ISLAND_GAP) columns += (a + b) * .5f
                    }
                }
                columns += r
                val half = PORTAL_MAST_WIDTH * .5f
                val top = railY + 6.4f
                fun position(offset: Float, y: Float) = (slice.origin + slice.right * offset).copy(y = y)
                for ((i, off) in columns.withIndex()) {
                    val island = i > 0 && i < columns.lastIndex
                    if (island) islands++
                    if (elevated && listOf(leftWall, rightWall).any { off + half >= it.start && off - half <= it.endInclusive }) overlaps++
                    val pos = position(off, railY)
                    val onPlatform = island && hasPlatform(pos)
                    val foot = pos.copy(y = when {
                        onPlatform -> railY + 1.15f
                        elevated -> railY - .35f
                        else -> minOf(drawnGround(pos.x, pos.z), railY - .35f)
                    })
                    val deck = when {
                        !elevated -> null
                        single -> right - first.offset
                        else -> (right - left) * .5f
                    }
                    positions += foot
                    offsets += off
                    masts += Mast(lines.getValue(members.first().first), first.point, foot, top,
                        abs(off - first.offset) + half, deck, slice.forward, contacts.singleOrNull())
                    if (single) {
                        addSinglePole(first.point, slice.forward, slice.right, abs(off - first.offset), foot.y, contacts.first())
                    } else {
                        if (!onPlatform) boxes += Box(foot, slice.forward, .42f, .42f, .25f)
                        boxes += Box(foot, slice.forward, PORTAL_MAST_WIDTH, PORTAL_MAST_WIDTH, maxOf(top - foot.y, .5f))
                    }
                }
                if (!single) {
                    val beam = railY + 5.95f
                    val lo = position(l, beam)
                    val hi = position(l, top)
                    val loEnd = position(r, beam)
                    val hiEnd = position(r, top)
                    steel += Wire(lo, loEnd, .14f)
                    steel += Wire(hi, hiEnd, .14f)
                    val count = maxOf(2, SwiftNumbers.roundedToLong((maxOf(r - l, 1f) / 2.5f).toDouble()).toInt())
                    for (i in 1 until count) {
                        val t = i.toFloat() / count
                        steel += Wire(lo + (loEnd - lo) * t, hi + (hiEnd - hi) * t, .08f)
                    }
                    for (contact in contacts) {
                        val anchor = contact.copy(y = beam)
                        steel += Wire(anchor, anchor - up(.22f), .16f)
                        steel += Wire(anchor - up(.22f), contact, .06f)
                    }
                }
                stations += phase + slice.s
            }
            val lists = supports.values.filter { it.size >= 2 }
            lists.forEach(::connect)
            builtOverheads += Overhead(span.group.spec.id, slots, span.kind, lists.size, stations, positions, offsets,
                islands, overlaps, barrier, leftWall, rightWall)
        }
    }

    private fun stagger(order: Int) = if (order % 2 == 0) .2f else -.2f
    private data class Support(val contact: Vec3, val messenger: Vec3, val lowered: Boolean)
    data class TrackLine(val points: List<Vec3>, val kind: TrackSectionKind, val viaduct: Viaduct = Viaduct.RAILWAY)
    data class Wire(val from: Vec3, val to: Vec3, val thickness: Float = .07f)
    data class Hanger(val point: Vec3, val right: Vec3, val contact: Vec3, val roof: Float)
    data class Mast(
        val line: Int, val rails: Vec3, val foot: Vec3, val top: Float, val reach: Float,
        val deck: Float?, val forward: Vec3, val singlePoleContact: Vec3?,
    )
    data class Overhead(
        val groupID: String, val slotIndices: List<Int>, val kind: TrackSectionKind, val contactWireTrackCount: Int,
        val portalGlobalS: List<Float>, val mastPositions: List<Vec3>, val mastLateralOffsets: List<Float>,
        val islandMastCount: Int, val wallOverlaps: Int, val barrierKind: Barrier,
        val leftBarrierRange: ClosedFloatingPointRange<Float>, val rightBarrierRange: ClosedFloatingPointRange<Float>,
    ) {
        val messengerWireTrackCount = contactWireTrackCount
        val portalCount = portalGlobalS.size
        val edgeMastCount = mastPositions.size - islandMastCount
        val maxPortalSpacing = portalGlobalS.zipWithNext { a, b -> b - a }.fold(0f, ::maxOf)
    }
}
