package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.CHUNK_SIZE
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Dir
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ElevatedLook
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Mesh
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Road
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vec3
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Decision 2425 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadBridgePiers.swift`, decisions 391 / 607 /
 * 865 / 869 / 944 / 1417 / 1790 / 2384): what holds up a raised road. Under a deck clear of the ground a girder with
 * its parapets and piers; where it is lower, walls down to the ground.
 *
 * Decision 1790's twin merge and slides follow slop-taipei's `build-elevated.mjs` (MIT, Copyright (c) 2026 Mr.doob),
 * as Swift's do.
 *
 * Not ported, on purpose:
 * - `markRaisedDeck(along:)`: it only tells iOS's night lighting which chunks lie near a raised deck
 *   (decision 1400's overhead map), a map Android's renderer does not have.
 * - the expansion joints Swift lays in the same pass: [Map3DRoadBridgeBuilderEngine.Builder.expansionJoints] finds
 *   them, and laying them here too would draw each twice.
 * - `state.elevated.rampWallFeet`, which only iOS's tests read.
 *
 * Pure deterministic JVM 17 rules only — no `HashMap`/`HashSet`, no wall-clock or UUID APIs.
 */
internal object Map3DRoadBridgePiersEngine {
    // region Constants (locked against Map3DRoadBridgePiers)

    /** Decision 1417: how far apart across two close side-by-side decks' piers are one wall pier, metres. */
    const val REACH: Float = 7f
    const val NEAREST: Float = 1.5f

    /** How far the decks run from the same way, as a cosine. */
    const val PARALLEL: Float = 0.9f

    /** Decision 1790: the most two opposing carriageways of one road lie apart and still share a middle pier, metres. */
    const val TWIN_MERGE_REACH: Float = 22f
    const val TWIN_PARALLEL: Float = 0.9063f
    const val TWIN_MAX_HEIGHT_DIFF: Float = 2f

    /** Decision 1790: the least room under the girder of a slid or shared pier, metres. */
    const val MIN_UNDERSIDE: Float = 2.5f
    const val MAX_TWIN_COLUMN: Float = 3.6f

    /** Decision 1790: how far along the deck a blocked pier is moved, in the order tried, metres. */
    val SLIDE_OFFSETS: List<Float> = listOf(10f, -10f, 20f, -20f)
    const val MIN_PIER_SPACING: Float = 12f
    const val TWIN_DEDUPE_SPACING: Float = 21f

    /** Decision 2384: the room a column leaves to narrow water, and the furthest from its middle any asks for it, metres. */
    const val WATER_CLEAR: Float = 2f
    val WIDEST_REACH: Float = (ElevatedLook.ROAD_BRIDGE.column + REACH) / 2f + WATER_CLEAR

    /** Decision 2384: the longest span narrow water may leave between two piers, metres. */
    val MAX_SPAN: Double = 2.0 * ElevatedLook.ROAD_BRIDGE.pierSpacing.toDouble()

    /** Decision 1790: the room left outside a crossing road's edge, metres (`Map3DPierRoads.clear`). */
    const val ROAD_CLEARANCE: Double = 0.1
    const val CELL: Float = 32f

    // endregion

    // region Types

    /** Decision 1790: another place along the same clear deck, [offset] metres on, tried when the first is blocked. */
    data class Slide(val offset: Float, val position: Vec3, val deckTop: Float, val forward: Vec3, val anchor: Vec3)

    /** Decision 1790: a piece of a deck clear of the ground, for finding the opposing carriageway beside a pier. */
    data class DeckSegment(val a: Vec3, val b: Vec3, val width: Float, val kind: RoadKind, val isRamp: Boolean, val level: Int, val deckId: Int)

    /**
     * A pier asked for: its [foot] on the ground under the deck's middle, the deck's top there (the road's lift taken
     * off), the way the deck runs, how wide it is, and the point whose chunk draws the pier. A caller of decision 1417's
     * rules gives these five alone.
     */
    data class Request(
        val foot: Vec3,
        val deckTop: Float,
        val forward: Vec3,
        val width: Float,
        val anchor: Vec3,
        val kind: RoadKind? = null,
        val isRamp: Boolean = false,
        val level: Int = 1,
        val deckId: Int = -1,
        val nominalValid: Boolean = true,
        val slides: List<Slide> = emptyList(),
        /** Decision 2384: whether narrow water alone keeps its first place from standing. */
        val blockedByWaterOnly: Boolean = false,
        /** Decision 2384: how far along its road it is, and the stretch of deck it holds up; `null` when nothing asks how long the spans are. */
        val station: Double = 0.0,
        val stretch: ClosedFloatingPointRange<Double>? = null,
    )

    /** A pier as it stands. [lowTop]: the lower deck's top when it stands under two. [requests]: the one it stands for, or the two sharing it. */
    data class Standing(
        val foot: Vec3,
        val deckTop: Float,
        val lowTop: Float,
        val forward: Vec3,
        val column: Float,
        val cap: Float,
        val anchor: Vec3,
        val requests: List<Int>,
        val isTwinMerged: Boolean = false,
        val slideOffset: Float = 0f,
    )

    private class Twin(val deckTop: Float, val width: Float, val lateral: Float)
    private class TwinGeometry(val middle: Vec3, val column: Float, val cap: Float)
    private class ClosePair(val index: Int, val lateral: Float, val ahead: Float, val sameDir: Boolean)

    // endregion

    // region Piers (Map3DRoadBridgePiers)

    private fun key(p: Vec3): ChunkKey = ChunkKey(SwiftMath.floorFloatToInt(p.x / CELL), SwiftMath.floorFloatToInt(p.z / CELL))

    private fun level(v: Vec3): Vec3? = Vec3(v.x, 0f, v.z).normalized

    private fun acrossOf(forward: Vec3): Vec3 = Vec3(-forward.z, 0f, forward.x)

    /** The items of [cells] in the nine squares round [home], as Swift walks them. */
    private inline fun around(cells: Map<ChunkKey, List<Int>>, home: ChunkKey, visit: (Int) -> Unit) {
        for (dc in -1..1) {
            for (dr in -1..1) {
                cells[ChunkKey(home.column + dc, home.row + dr)]?.forEach(visit)
            }
        }
    }

    /** Exact port of `twinGeometry(position:across:lateral:widthA:widthB:look:)`: the middle pier under two opposing carriageways. */
    private fun twinGeometry(position: Vec3, across: Vec3, lateral: Float, widthA: Float, widthB: Float, look: ElevatedLook): TwinGeometry {
        val low = SwiftMath.min(-widthA * 0.35f, lateral - widthB * 0.35f)
        val high = SwiftMath.max(widthA * 0.35f, lateral + widthB * 0.35f)
        val middle = Vec3(position.x, 0f, position.z) + across * ((low + high) / 2f)
        val column = SwiftMath.min(SwiftMath.max(look.column, abs(lateral) * 0.2f), MAX_TWIN_COLUMN)
        return TwinGeometry(middle, column, high - low)
    }

    /**
     * Decision 1417: the piers of a scene's road bridges, asked for as each deck is laid and stood together once all
     * are, so two decks side by side stand on one pier. Asked in the order of the scene's roads: what stands first
     * keeps what comes after it off.
     */
    class Piers {
        private val asked = mutableListOf<Request>()
        private val deckSegments = mutableListOf<DeckSegment>()
        private val deckCells = LinkedHashMap<ChunkKey, MutableList<Int>>()

        val isEmpty: Boolean get() = asked.isEmpty()

        fun ask(request: Request) {
            asked.add(request)
        }

        fun addDeckSegment(segment: DeckSegment) {
            val index = deckSegments.size
            deckSegments.add(segment)
            val low = key(Vec3(SwiftMath.min(segment.a.x, segment.b.x), 0f, SwiftMath.min(segment.a.z, segment.b.z)))
            val high = key(Vec3(SwiftMath.max(segment.a.x, segment.b.x), 0f, SwiftMath.max(segment.a.z, segment.b.z)))
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    deckCells.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(index)
                }
            }
        }

        /** Exact port of `projectTwin(from:…)`: the nearest opposing carriageway of the same road beside [position]. */
        private fun projectTwin(position: Vec3, deckTop: Float, forward: Vec3, across: Vec3, kind: RoadKind, isRamp: Boolean, deckId: Int): Twin? {
            val seen = LinkedHashSet<Int>()
            var best: Twin? = null
            around(deckCells, key(position)) { number ->
                if (!seen.add(number)) return@around
                val segment = deckSegments[number]
                if (segment.deckId == deckId || segment.kind != kind || segment.isRamp != isRamp) return@around
                val sx = segment.b.x - segment.a.x
                val sz = segment.b.z - segment.a.z
                val len2 = sx * sx + sz * sz
                if (!(len2 > 1e-4f)) return@around
                val dot = (sx * forward.x + sz * forward.z) / sqrt(len2)
                if (!(dot <= -TWIN_PARALLEL)) return@around
                val rawT = ((position.x - segment.a.x) * sx + (position.z - segment.a.z) * sz) / len2
                val q = segment.a + (segment.b - segment.a) * SwiftMath.min(SwiftMath.max(rawT, 0f), 1f)
                val ox = q.x - position.x
                val oz = q.z - position.z
                if (!(abs(ox * forward.x + oz * forward.z) <= 2f)) return@around
                val lateral = ox * across.x + oz * across.z
                if (!(abs(lateral) >= NEAREST && abs(lateral) <= TWIN_MERGE_REACH)) return@around
                if (!(abs(q.y - deckTop) <= TWIN_MAX_HEIGHT_DIFF)) return@around
                val kept = best
                if (kept == null || abs(lateral) < abs(kept.lateral)) best = Twin(q.y, segment.width, lateral)
            }
            return best
        }

        /**
         * Exact port of `standing(look:ground:wetGround:roadClear:)`: the piers as they stand, in the order asked.
         *
         * 1. Decision 1417's wall piers under two decks 1.5–7 m apart, sliding together when blocked;
         * 2. decision 1790's middle piers under two opposing carriageways;
         * 3. a deck's own, sliding ±10 or ±20 m along it when blocked;
         * 4. decision 2384: [ground] is `null` over narrow water too. One with no dry place is left out while the span
         *    over the gap is [MAX_SPAN] or less, else stands in the water after all, on [wetGround], last of all.
         */
        fun standing(
            look: ElevatedLook,
            ground: (foot: Vec3, column: Float) -> Float?,
            wetGround: (foot: Vec3, column: Float) -> Float? = { _, _ -> null },
            roadClear: (foot: Vec3, forward: Vec3, halfAlong: Float, halfAcross: Float) -> Boolean = { _, _, _, _ -> true },
        ): List<Standing> {
            val cells = LinkedHashMap<ChunkKey, MutableList<Int>>()
            for ((index, request) in asked.withIndex()) cells.getOrPut(key(request.foot)) { mutableListOf() }.add(index)
            val used = BooleanArray(asked.size)
            val stood = mutableListOf<Standing>()
            val emittedCells = LinkedHashMap<ChunkKey, MutableList<Int>>()
            // Decision 2384: how far along each road something holds it up, and the requests that found no dry place.
            val held = LinkedHashMap<Int, MutableList<Double>>()
            val leftOut = mutableListOf<Int>()

            /** A pier at [foot] holds up the road of request [index] too. */
            fun hold(index: Int, foot: Vec3) {
                val request = asked[index]
                if (request.stretch == null) return
                val way = level(request.forward) ?: return
                held.getOrPut(request.deckId) { mutableListOf() }
                    .add(request.station + ((foot.x - request.foot.x) * way.x + (foot.z - request.foot.z) * way.z).toDouble())
            }

            fun record(pier: Standing) {
                emittedCells.getOrPut(key(pier.foot)) { mutableListOf() }.add(stood.size)
                stood.add(pier)
                for (index in pier.requests) {
                    if (index == pier.requests[0] && asked[index].stretch != null) {
                        held.getOrPut(asked[index].deckId) { mutableListOf() }.add(asked[index].station + pier.slideOffset.toDouble())
                    } else {
                        hold(index, pier.foot)
                    }
                }
            }

            /** What holds up request [index]'s road nearest before [here], metres along it. */
            fun heldBefore(request: Request, stretch: ClosedFloatingPointRange<Double>, here: Double): Double {
                var before = stretch.start
                var any = false
                for (at in held[request.deckId].orEmpty()) {
                    if (at < here && at >= stretch.start && (!any || at > before)) {
                        before = at
                        any = true
                    }
                }
                return before
            }

            /**
             * Decision 2384: whether the span round [station] of request [index]'s road, with a pier there or (`null`)
             * none, is longer than [MAX_SPAN]: to what stands before it, and to the next pier asked for ([next]) or
             * what stands after it.
             */
            fun tooLong(index: Int, station: Double?, next: Boolean): Boolean {
                val request = asked[index]
                val stretch = request.stretch ?: return false
                val here = station ?: request.station
                val before = heldBefore(request, stretch, here)
                var after = stretch.endInclusive
                for (at in held[request.deckId].orEmpty()) if (at > here && at <= stretch.endInclusive && at < after) after = at
                if (next) after = SwiftMath.min(after, request.station + look.pierSpacing.toDouble())
                if (station == null) return after - before > MAX_SPAN + 0.01
                return SwiftMath.max(station - before, after - station) > MAX_SPAN + 0.01
            }

            fun twinConsumed(at: Vec3, forward: Vec3): Int? {
                around(emittedCells, key(at)) { number ->
                    val e = stood[number]
                    if (!e.isTwinMerged) return@around
                    val ef = level(e.forward) ?: return@around
                    if (!(ef.x * forward.x + ef.z * forward.z <= -TWIN_PARALLEL)) return@around
                    val ox = at.x - e.foot.x
                    val oz = at.z - e.foot.z
                    val alongDist = abs(ox * forward.x + oz * forward.z)
                    val acrossDist = abs(ox * -forward.z + oz * forward.x)
                    if (alongDist < TWIN_DEDUPE_SPACING && acrossDist < 4.5f) return number
                }
                return null
            }

            fun tooCloseToEmitted(at: Vec3, forward: Vec3): Boolean {
                around(emittedCells, key(at)) { number ->
                    val e = stood[number]
                    val ef = level(e.forward) ?: return@around
                    if (!(abs(ef.x * forward.x + ef.z * forward.z) >= PARALLEL)) return@around
                    val ox = at.x - e.foot.x
                    val oz = at.z - e.foot.z
                    val alongDist = abs(ox * forward.x + oz * forward.z)
                    val acrossDist = abs(ox * -forward.z + oz * forward.x)
                    if (alongDist < MIN_PIER_SPACING && acrossDist < 3.5f) return true
                }
                return false
            }

            /** Decision 1417: the request nearest along the deck beside request [index], of those [free], whose pier is one with it. */
            fun closePair(index: Int, forward: Vec3, across: Vec3, free: (Int) -> Boolean): ClosePair? {
                val request = asked[index]
                var found: ClosePair? = null
                around(cells, key(request.foot)) { other ->
                    if (!free(other)) return@around
                    val candidate = asked[other]
                    if (!(abs(candidate.deckTop - request.deckTop) < look.parapet)) return@around
                    val way = level(candidate.forward) ?: return@around
                    val dot = way.x * forward.x + way.z * forward.z
                    if (!(abs(dot) >= PARALLEL)) return@around
                    val offset = candidate.foot - request.foot
                    val lateral = offset.x * across.x + offset.z * across.z
                    val ahead = abs(offset.x * forward.x + offset.z * forward.z)
                    if (!(abs(lateral) >= NEAREST && abs(lateral) <= REACH && ahead <= look.pierSpacing / 2f &&
                            ahead < (found?.ahead ?: Float.POSITIVE_INFINITY))
                    ) {
                        return@around
                    }
                    found = ClosePair(other, lateral, ahead, dot >= 0f)
                }
                return found
            }

            /** Decision 1417: the wall pier under both decks of a close pair where they were asked for, on [floor]; `null` where it cannot stand. */
            fun wallPier(index: Int, pair: ClosePair, forward: Vec3, across: Vec3, floor: (Vec3, Float) -> Float?): Standing? {
                val request = asked[index]
                val other = asked[pair.index]
                val low = SwiftMath.min(-request.width * look.capShare / 2f, pair.lateral - other.width * look.capShare / 2f)
                val high = SwiftMath.max(request.width * look.capShare / 2f, pair.lateral + other.width * look.capShare / 2f)
                val between = (request.foot + other.foot) * 0.5f
                val middle = between + across * ((low + high) / 2f - pair.lateral / 2f)
                val column = look.column + abs(pair.lateral)
                val lowTop = SwiftMath.min(request.deckTop, other.deckTop)
                val level = floor(middle, column) ?: return null
                if (!(lowTop - 0.04f - look.girderDepth - look.capHeight - level > 0.3f)) return null
                if (!roadClear(middle, forward, look.column / 2f, column / 2f)) return null
                return Standing(
                    foot = Vec3(middle.x, level, middle.z), deckTop = SwiftMath.max(request.deckTop, other.deckTop), lowTop = lowTop,
                    forward = request.forward, column = column, cap = high - low, anchor = request.anchor, requests = listOf(index, pair.index),
                )
            }

            /** Decision 1790: a close pair's wall pier moved along both decks together. */
            fun slidWallPier(index: Int, pair: ClosePair): Standing? {
                val request = asked[index]
                val other = asked[pair.index]
                if (request.slides.isEmpty() || other.slides.isEmpty()) return null
                for (ds in SLIDE_OFFSETS) {
                    val otherDs = if (pair.sameDir) ds else -ds
                    val a = request.slides.firstOrNull { it.offset == ds } ?: continue
                    val b = other.slides.firstOrNull { it.offset == otherDs } ?: continue
                    val forward = level(a.forward) ?: continue
                    val across = acrossOf(forward)
                    val offset = b.position - a.position
                    val lateral = offset.x * across.x + offset.z * across.z
                    if (!(abs(lateral) >= NEAREST && abs(lateral) <= REACH)) continue
                    val low = SwiftMath.min(-request.width * look.capShare / 2f, lateral - other.width * look.capShare / 2f)
                    val high = SwiftMath.max(request.width * look.capShare / 2f, lateral + other.width * look.capShare / 2f)
                    val between = (a.position + b.position) * 0.5f
                    val middle = between + across * ((low + high) / 2f - lateral / 2f)
                    val column = look.column + abs(lateral)
                    val lowTop = SwiftMath.min(a.deckTop, b.deckTop)
                    if (tooCloseToEmitted(middle, forward)) continue
                    if (request.blockedByWaterOnly && tooLong(index, request.station + ds.toDouble(), next = true)) continue
                    val level = ground(middle, column) ?: continue
                    if (!(lowTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE)) continue
                    if (!roadClear(middle, forward, look.column / 2f, column / 2f)) continue
                    return Standing(
                        foot = Vec3(middle.x, level, middle.z), deckTop = SwiftMath.max(a.deckTop, b.deckTop), lowTop = lowTop,
                        forward = a.forward, column = column, cap = high - low, anchor = a.anchor, requests = listOf(index, pair.index),
                        slideOffset = ds,
                    )
                }
                return null
            }

            fun nominal(request: Request): Slide =
                Slide(0f, Vec3(request.foot.x, 0f, request.foot.z), request.deckTop, request.forward, request.anchor)

            fun twinOf(request: Request, probe: Slide, forward: Vec3): Twin? = request.kind?.let {
                projectTwin(probe.position, probe.deckTop, forward, acrossOf(forward), it, request.isRamp, request.deckId)
            }

            fun twinStanding(index: Int, probe: Slide, twin: Twin, geometry: TwinGeometry, level: Float): Standing = Standing(
                foot = Vec3(geometry.middle.x, level, geometry.middle.z), deckTop = SwiftMath.max(probe.deckTop, twin.deckTop),
                lowTop = SwiftMath.min(probe.deckTop, twin.deckTop), forward = probe.forward, column = geometry.column, cap = geometry.cap,
                anchor = probe.anchor, requests = listOf(index), isTwinMerged = true, slideOffset = probe.offset,
            )

            /** Step 2a: decision 1790's middle pier under two opposing carriageways; `true` where one holds request [index] up. */
            fun placesTwin(index: Int, forward: Vec3): Boolean {
                val request = asked[index]
                if (deckSegments.isEmpty() || request.kind == null) return false
                // Swift asks from the foot itself; only `x` and `z` of it are read.
                val first = twinOf(request, nominal(request), forward) ?: return false
                for (probe in listOf(nominal(request)) + request.slides) {
                    val way = level(probe.forward) ?: continue
                    val twin = (if (probe.offset == 0f) first else twinOf(request, probe, way)) ?: continue
                    val geometry = twinGeometry(probe.position, acrossOf(way), twin.lateral, request.width, twin.width, look)
                    val other = twinConsumed(geometry.middle, way)
                    if (other != null) {
                        hold(index, stood[other].foot)
                        return true
                    }
                    if (tooCloseToEmitted(geometry.middle, way)) continue
                    if (probe.offset != 0f && request.blockedByWaterOnly && tooLong(index, request.station + probe.offset.toDouble(), next = true)) continue
                    val lowTop = SwiftMath.min(probe.deckTop, twin.deckTop)
                    val level = ground(geometry.middle, geometry.column) ?: continue
                    if (!(lowTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE)) continue
                    if (!roadClear(geometry.middle, way, look.column / 2f, geometry.column / 2f)) continue
                    record(twinStanding(index, probe, twin, geometry, level))
                    return true
                }
                return false
            }

            /** Step 2b: the same between two requests, where no deck was recorded. */
            fun pairsTwin(index: Int, forward: Vec3, across: Vec3): Boolean {
                if (deckSegments.isNotEmpty()) return false
                val request = asked[index]
                var found = -1
                var lateral = 0f
                var nearest = Float.POSITIVE_INFINITY
                around(cells, key(request.foot)) { other ->
                    if (used[other]) return@around
                    val candidate = asked[other]
                    if (request.kind != null && candidate.kind != null && request.kind != candidate.kind) return@around
                    if (candidate.isRamp != request.isRamp) return@around
                    if (!(abs(candidate.deckTop - request.deckTop) <= TWIN_MAX_HEIGHT_DIFF)) return@around
                    val way = level(candidate.forward) ?: return@around
                    if (!(way.x * forward.x + way.z * forward.z <= -TWIN_PARALLEL)) return@around
                    val offset = candidate.foot - request.foot
                    val aside = offset.x * across.x + offset.z * across.z
                    val ahead = abs(offset.x * forward.x + offset.z * forward.z)
                    if (!(abs(aside) >= NEAREST && abs(aside) <= TWIN_MERGE_REACH && ahead <= look.pierSpacing / 2f && ahead < nearest)) return@around
                    found = other
                    lateral = aside
                    nearest = ahead
                }
                if (found < 0) return false
                val other = asked[found]
                val between = (request.foot + other.foot) * 0.5f
                val low = SwiftMath.min(-request.width * 0.35f, lateral - other.width * 0.35f)
                val high = SwiftMath.max(request.width * 0.35f, lateral + other.width * 0.35f)
                val middle = between + across * ((low + high) / 2f - lateral / 2f)
                val column = SwiftMath.min(SwiftMath.max(look.column, abs(lateral) * 0.2f), MAX_TWIN_COLUMN)
                val lowTop = SwiftMath.min(request.deckTop, other.deckTop)
                if (!request.nominalValid || !other.nominalValid) return false
                val level = ground(middle, column) ?: return false
                if (!(lowTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE)) return false
                if (!roadClear(middle, forward, look.column / 2f, column / 2f)) return false
                used[found] = true
                record(
                    Standing(
                        foot = Vec3(middle.x, level, middle.z), deckTop = SwiftMath.max(request.deckTop, other.deckTop), lowTop = lowTop,
                        forward = request.forward, column = column, cap = high - low, anchor = request.anchor, requests = listOf(index, found),
                        isTwinMerged = true,
                    ),
                )
                return true
            }

            /** Step 3's slide: a deck's own pier moved along it. */
            fun slides(index: Int): Boolean {
                val request = asked[index]
                for (slide in request.slides) {
                    val forward = level(slide.forward) ?: continue
                    if (tooCloseToEmitted(slide.position, forward)) continue
                    if (request.blockedByWaterOnly && tooLong(index, request.station + slide.offset.toDouble(), next = true)) continue
                    val level = ground(slide.position, look.column) ?: continue
                    if (!(slide.deckTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE)) continue
                    if (!roadClear(slide.position, forward, look.column / 2f, look.column / 2f)) continue
                    record(
                        Standing(
                            foot = Vec3(slide.position.x, level, slide.position.z), deckTop = slide.deckTop, lowTop = slide.deckTop,
                            forward = slide.forward, column = look.column, cap = request.width * look.capShare, anchor = slide.anchor,
                            requests = listOf(index), slideOffset = slide.offset,
                        ),
                    )
                    return true
                }
                return false
            }

            for ((index, request) in asked.withIndex()) {
                if (used[index]) continue
                used[index] = true
                val alone = Standing(
                    foot = request.foot, deckTop = request.deckTop, lowTop = request.deckTop, forward = request.forward, column = look.column,
                    cap = request.width * look.capShare, anchor = request.anchor, requests = listOf(index),
                )
                val forward = level(request.forward)
                if (forward == null) {
                    if (request.nominalValid) record(alone)
                    continue
                }
                val across = acrossOf(forward)

                // Step 1: decision 1417's wall pier, where asked for, then moved, then each its own.
                val pair = closePair(index, forward, across) { !used[it] }
                if (pair != null) {
                    val wall = (if (request.nominalValid && asked[pair.index].nominalValid) wallPier(index, pair, forward, across, ground) else null)
                        ?: slidWallPier(index, pair)
                    if (wall != null) {
                        used[pair.index] = true
                        record(wall)
                        continue
                    }
                    if (request.nominalValid && roadClear(request.foot, forward, look.column / 2f, look.column / 2f)) {
                        record(alone)
                        continue
                    }
                }
                // Step 2: decision 1790's middle pier.
                if (placesTwin(index, forward) || pairsTwin(index, forward, across)) continue
                // Step 3: its own.
                if (request.nominalValid && roadClear(request.foot, forward, look.column / 2f, look.column / 2f)) {
                    record(alone)
                    continue
                }
                if (!slides(index)) leftOut.add(index)
            }

            // Step 4: decision 2384: of those left out where the span over the gap would be too long, the furthest along
            // the road the span before it still reaches stands in the water, first where it was asked for, then where it
            // may slide; and, should that one not stand after all, the others.
            val waiting = LinkedHashSet(leftOut)

            /** Whether one further along request [index]'s road will do for it. */
            fun isSparedByLater(index: Int): Boolean {
                val request = asked[index]
                val stretch = request.stretch ?: return false
                val before = heldBefore(request, stretch, request.station)
                return waiting.any { later ->
                    val other = asked[later]
                    if (other.deckId != request.deckId || !other.blockedByWaterOnly || !(other.station > request.station) ||
                        other.station !in stretch || !(other.station - before <= MAX_SPAN + 0.01)
                    ) {
                        return@any false
                    }
                    val way = level(other.forward) ?: return@any false
                    roadClear(other.foot, way, look.column / 2f, look.column / 2f)
                }
            }

            /** Decision 2384: the pier of request [index], no place of which is dry, in the water: with its neighbour's as one where they would be. */
            fun standInWater(index: Int) {
                val request = asked[index]
                val facing = level(request.forward)
                if (request.blockedByWaterOnly && facing != null) {
                    val across = acrossOf(facing)
                    val pair = closePair(index, facing, across) { it in waiting && asked[it].blockedByWaterOnly }
                    val wall = pair?.let { wallPier(index, it, facing, across, wetGround) }
                    if (wall != null) {
                        waiting.remove(pair.index)
                        record(wall)
                        return
                    }
                }
                val isTwin = facing != null && twinOf(request, nominal(request), facing) != null
                for (probe in listOf(nominal(request)) + request.slides) {
                    val forward = level(probe.forward) ?: continue
                    // The middle one of two carriageways, as both had it.
                    val twin = if (isTwin) twinOf(request, probe, forward) else null
                    if (twin != null) {
                        val geometry = twinGeometry(probe.position, acrossOf(forward), twin.lateral, request.width, twin.width, look)
                        val other = twinConsumed(geometry.middle, forward)
                        if (other != null) {
                            hold(index, stood[other].foot)
                            return
                        }
                        val lowTop = SwiftMath.min(probe.deckTop, twin.deckTop)
                        val level = if (tooCloseToEmitted(geometry.middle, forward)) null else wetGround(geometry.middle, geometry.column)
                        if (level != null && lowTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE &&
                            roadClear(geometry.middle, forward, look.column / 2f, geometry.column / 2f)
                        ) {
                            record(twinStanding(index, probe, twin, geometry, level))
                            return
                        }
                    }
                    if (tooCloseToEmitted(probe.position, forward)) continue
                    val level = wetGround(probe.position, look.column) ?: continue
                    if (!(probe.offset == 0f || probe.deckTop - 0.04f - look.girderDepth - level >= MIN_UNDERSIDE)) continue
                    if (!roadClear(probe.position, forward, look.column / 2f, look.column / 2f)) continue
                    record(
                        Standing(
                            foot = Vec3(probe.position.x, level, probe.position.z), deckTop = probe.deckTop, lowTop = probe.deckTop,
                            forward = probe.forward, column = look.column, cap = request.width * look.capShare, anchor = probe.anchor,
                            requests = listOf(index), slideOffset = probe.offset,
                        ),
                    )
                    return
                }
            }

            for (spares in listOf(true, false)) {
                for (index in leftOut) {
                    if (index !in waiting || !tooLong(index, null, next = false) || (spares && isSparedByLater(index))) continue
                    waiting.remove(index)
                    standInWater(index)
                }
            }
            return stood
        }
    }

    // endregion

    // region Meshes (Map3DMesh.addGirder, addPier)

    /**
     * Decision 391: a girder [ElevatedLook.girderDepth] deep under [deck] (the deck's top along its middle) and [width]
     * wide, with its parapets: along the lines of [parapets] on each side (left, right of the way), or the whole deck's
     * when `null`.
     */
    fun addGirder(mesh: Mesh, deck: List<Vec3>, width: Float, look: ElevatedLook, parapets: List<List<List<Vec3>>>? = null) {
        if (deck.size <= 1) return
        mesh.addRibbon(
            along = deck, width = width, lift = -0.04f, depth = look.girderDepth, top = look.colour, side = look.colour,
            topPaint = look.paint, sidePaint = look.paint,
        )
        // Its underside, which the camera sees from the street.
        val across = Mesh.acrossDirections(deck)
        val drop = Vec3(0f, -0.04f - look.girderDepth, 0f)
        val half = width / 2f
        for (index in 1 until deck.size) {
            val a = deck[index - 1] + drop
            val b = deck[index] + drop
            mesh.addQuad(
                a - across[index - 1] * half, b - across[index] * half, b + across[index] * half, a + across[index - 1] * half,
                color = look.colour, paint = look.paint,
            )
        }
        for ((number, side) in SIDES.withIndex()) {
            for (run in parapets?.get(number) ?: listOf(deck)) {
                mesh.addRibbon(
                    along = run, width = 0.3f, offset = side * (width / 2f - 0.15f), lift = look.parapet, depth = look.parapet + 0.04f,
                    top = look.colour, side = look.colour, topPaint = look.paint, sidePaint = look.paint,
                )
            }
        }
    }

    /**
     * Decision 391: [pier] from its foot on the ground up to the girder: a column under a cap. Under two decks one cap
     * reaches from under the lower girder up to the higher. `false`, and nothing added, where there is no room for it.
     */
    fun addPier(mesh: Mesh, pier: Standing, look: ElevatedLook): Boolean {
        val under = pier.lowTop - 0.04f - look.girderDepth
        val cap = under - look.capHeight
        if (!(cap - pier.foot.y > 0.3f)) return false
        mesh.addBox(
            base = pier.foot, forward = pier.forward, length = look.column, width = pier.column, height = cap - pier.foot.y,
            top = look.colour, side = look.colour, frontPaint = look.paint, flankPaint = look.paint, capped = false,
        )
        mesh.addBox(
            base = Vec3(pier.foot.x, cap, pier.foot.z), forward = pier.forward, length = look.capAlong, width = pier.cap,
            height = look.capHeight + (pier.deckTop - pier.lowTop), top = look.colour, side = look.colour,
            frontPaint = look.paint, flankPaint = look.paint,
        )
        return true
    }

    /** Left and right of the way. */
    private val SIDES: List<Float> = listOf(-1f, 1f)

    private fun append(to: Mesh, part: Mesh) {
        val base = to.vertices.size.toUInt()
        to.vertices.addAll(part.vertices)
        for (index in part.indices) to.indices.add(base + index)
    }

    // endregion

    // region Builder (Map3DScene.Builder's extension)

    /**
     * What holds up the raised roads of [bridges], into [meshes] by the 512 m chunk. [bed] and [bridges] are of one
     * scene: the same [Map3DRoadBedEngine.RoadBed], as Swift has only one.
     *
     * No pier stands under a landmark's bridge or one hung from cables, but only where [bridges] was told of them
     * (`suspensionBridges`, `archBridges`, `hangsFromCables`): with none given, piers stand there too.
     */
    class Builder(
        private val bridges: Map3DRoadBridgeBuilderEngine.Builder,
        private val bed: Map3DRoadBedEngine.Builder,
        val meshes: MutableMap<ChunkKey, Mesh> = LinkedHashMap(),
    ) {
        private val feet = mutableListOf<Vec3>()

        /** The foot of each pier drawn, in the order they stand. */
        val pierFeet: List<Vec3> get() = feet

        /** The road's middle every step, at its height, and whether it is a deck clear of the ground there. */
        private class Sample(val at: Point, val top: Vec3, val rise: Float, val clear: Boolean, val travelled: Double, val corner: Boolean)

        private fun chunkOf(p: Vec3): ChunkKey =
            ChunkKey(SwiftMath.floorFloatToInt(p.x / CHUNK_SIZE), SwiftMath.floorFloatToInt(p.z / CHUNK_SIZE))

        private fun meshAt(chunk: ChunkKey): Mesh = meshes.getOrPut(chunk) { Mesh() }

        /**
         * Exact port of `addRoadBridges(_:look:)`: under each raised road of [roads] a girder and piers where it is on a
         * bridge and stands clear of the ground, walls down to the ground where it is lower or only a street lifted to
         * one. Each tile's share, laid every [Map3DRealGroundEngine.RAISED_STEP] metres from the road's first point and
         * a pier every [ElevatedLook.pierSpacing] from it, so a chunk built apart draws what the whole scene does. The
         * piers stand once every deck is laid. All of a scene's roads go in one call, in the map's order.
         */
        fun addRoadBridges(roads: List<Road>, look: ElevatedLook = ElevatedLook.ROAD_BRIDGE) {
            if (bridges.roadBridges.isEmpty && !bridges.hasRoadGrade) return
            require(bed.roadBed === bridges.roadBed || (bed.roadBed.isEmpty && bridges.roadBed.isEmpty)) { "one scene has one road bed" }
            val piers = Piers()
            for ((roadIndex, road) in roads.withIndex()) if (road.points.size >= 2) addRoadBridge(roadIndex, road, look, piers)
            addRoadBridgePiers(piers, look)
        }

        private fun addRoadBridge(roadIndex: Int, road: Road, look: ElevatedLook, piers: Piers) {
            if (!bridges.nearRaisedRoad(Point(road.points.minOf { it.x }, road.points.minOf { it.z }), Point(road.points.maxOf { it.x }, road.points.maxOf { it.z }))) return
            val width = road.kind.width(ramp = road.isRamp) + (if (road.isRamp) 0f else 2f * road.kind.sidewalk())
            val lift = road.kind.lift()
            val samples = samples(road, lift, look)
            // Every segment of it is shorter than a centimetre.
            if (samples.isEmpty()) return
            // A parapet or wall on each side (left, right of the way) only where no other road lies beside it at its height.
            val across = Mesh.acrossDirections(samples.map { it.top })
            val open = List(samples.size) { number ->
                val sample = samples[number]
                BooleanArray(SIDES.size) { side ->
                    if (!(sample.rise > 0.05f)) return@BooleanArray true
                    val probe = sample.top + across[number] * (SIDES[side] * (width / 2f + Map3DRoadBridgeBuilderEngine.BESIDE))
                    !bridges.roadBeside(Point(probe.x.toDouble(), probe.z.toDouble()), sample.at, sample.top.y, look.parapet)
                }
            }
            // Runs of the same kind in the same chunk, each step's middle in the road's tile.
            fun middle(index: Int): Point =
                Point((samples[index - 1].at.x + samples[index].at.x) / 2.0, (samples[index - 1].at.z + samples[index].at.z) / 2.0)
            fun isRaised(index: Int, middle: Point): Boolean =
                (samples[index - 1].rise > 0.05f || samples[index].rise > 0.05f) && SwiftMath.inside(middle, road.bounds)
            fun scene(p: Point): Vec3 = Vec3(p.x.toFloat(), 0f, p.z.toFloat())
            var index = 1
            while (index < samples.size) {
                val start = middle(index)
                if (!isRaised(index, start)) {
                    index += 1
                    continue
                }
                val first = index - 1
                val clear = samples[index - 1].clear && samples[index].clear
                val anchor = scene(start)
                val chunk = chunkOf(anchor)
                index += 1
                while (index < samples.size) {
                    val next = middle(index)
                    if (!isRaised(index, next) || (samples[index - 1].clear && samples[index].clear) != clear || chunkOf(scene(next)) != chunk) break
                    index += 1
                }
                val run = samples.subList(first, index)
                // The girder and walls only where the deck or the ground bends, at the road's corners and the run's ends:
                // a straight stretch is one piece.
                fun laid(part: List<Int>): List<Vec3> = part.indices
                    .filter { it == 0 || it == part.size - 1 || run[part[it]].corner || isBent(samples, first + part[it], lift) }
                    .map { run[part[it]].top }
                val line = laid(run.indices.toList())
                // Each side's parapet or walls on the stretches of the run where it stands, each laid as the girder is;
                // walls only a parapet's height or more over the ground: lower, the road meets the ground it lies on.
                val barriers = List(SIDES.size) { side ->
                    val stretches = mutableListOf<List<Int>>()
                    var stretch = mutableListOf<Int>()
                    for (number in run.indices) {
                        if (open[first + number][side] && (clear || run[number].rise >= look.parapet)) {
                            stretch.add(number)
                        } else {
                            if (stretch.size > 1) stretches.add(stretch)
                            stretch = mutableListOf()
                        }
                    }
                    if (stretch.size > 1) stretches.add(stretch)
                    stretches.map(::laid)
                }
                if (!clear) {
                    addRampWalls(barriers, line[line.size / 2], width, look)
                    continue
                }
                addGirder(meshAt(chunk), line, width, look, barriers)
                val deckLevel = minOf(maxOf(road.bridgeLevel, 1), Map3DRoadBridgeBuilderEngine.MAX_LEVEL)
                for (number in 1 until line.size) {
                    val a = line[number - 1]
                    val b = line[number]
                    piers.addDeckSegment(
                        DeckSegment(Vec3(a.x, a.y - lift, a.z), Vec3(b.x, b.y - lift, b.z), width, road.kind, road.isRamp, deckLevel, roadIndex),
                    )
                }
                // The whole clear stretch round this chunk's run, for sliding along.
                var clearStart = first
                while (clearStart > 0 && samples[clearStart - 1].clear) clearStart -= 1
                var clearEnd = first + run.size - 1
                while (clearEnd + 1 < samples.size && samples[clearEnd + 1].clear) clearEnd += 1
                // A pier wherever the road's way from its first point passes a spacing's middle.
                val spacing = look.pierSpacing.toDouble()
                for (number in 1 until run.size) {
                    val c = run[number - 1]
                    val d = run[number]
                    val mark = (StrictMath.ceil(c.travelled / spacing - 0.5) + 0.5) * spacing
                    if (!(mark < d.travelled || (mark == d.travelled && d.travelled == run[run.size - 1].travelled))) continue
                    val share = ((mark - c.travelled) / SwiftMath.max(d.travelled - c.travelled, 1e-9)).toFloat()
                    val top = c.top + (d.top - c.top) * share
                    val ground = roadPierGround(top.x, top.z, look.column)
                    piers.ask(
                        Request(
                            foot = Vec3(top.x, ground ?: openGround(top.x, top.z), top.z), deckTop = top.y - lift, forward = d.top - c.top,
                            width = width, anchor = anchor, kind = road.kind, isRamp = road.isRamp, level = deckLevel, deckId = roadIndex,
                            nominalValid = ground != null, slides = slideCandidates(samples, mark, clearStart, clearEnd, road, lift),
                            blockedByWaterOnly = ground == null && roadPierGround(top.x, top.z, look.column, inWater = true) != null,
                            station = mark, stretch = stretch(samples, mark, clearStart, clearEnd, road, look),
                        ),
                    )
                }
            }
        }

        private fun samples(road: Road, lift: Float, look: ElevatedLook): List<Sample> {
            val onDeck = road.bridgeLevel > 0
            val found = mutableListOf<Sample>()
            var travelled = 0.0
            for (index in 1 until road.points.size) {
                val a = road.points[index - 1]
                val b = road.points[index]
                val dx = b.x - a.x
                val dz = b.z - a.z
                val length = sqrt(dx * dx + dz * dz)
                if (length > 0.01) {
                    val along = Dir(dx / length, dz / length)
                    val steps = maxOf(1, SwiftMath.ceilInt(length / Map3DRealGroundEngine.RAISED_STEP))
                    for (step in (if (found.isEmpty()) 0 else 1)..steps) {
                        val t = step.toDouble() / steps.toDouble()
                        val p = Point(a.x + dx * t, a.z + dz * t)
                        val raised = bridges.roadRise(p, along, onDeck, requestedLevel = if (onDeck) road.bridgeLevel else null)
                        // Decision 865: on the road's bed.
                        val top = Vec3(p.x.toFloat(), bridges.roadGround(p, along, onDeck) + lift + raised.rise, p.z.toFloat())
                        found.add(
                            Sample(p, top, raised.rise, raised.onBridge && raised.rise >= look.girderDepth + 0.5f, travelled + length * t, step == steps),
                        )
                    }
                }
                travelled += length
            }
            return found
        }

        /** Whether the deck or the ground under it bends at sample [number], over a step, four or sixteen. */
        private fun isBent(samples: List<Sample>, number: Int, lift: Float): Boolean {
            fun ground(sample: Sample): Float = sample.top.y - lift - sample.rise
            val sample = samples[number]
            return Map3DRealGroundEngine.BEND_SCALES.any { scale ->
                if (number % scale != 0) return@any false
                if (number < scale || number + scale >= samples.size) return@any true
                val before = samples[number - scale]
                val after = samples[number + scale]
                Map3DRealGroundEngine.bends(listOf(before.top.y, sample.top.y, after.top.y)) ||
                    Map3DRealGroundEngine.bends(listOf(ground(before), ground(sample), ground(after)))
            }
        }

        /** Decision 1790: the places ±10 and ±20 m from [mark] along the clear stretch from sample [first] to [last]. */
        private fun slideCandidates(samples: List<Sample>, mark: Double, first: Int, last: Int, road: Road, lift: Float): List<Slide> {
            val least = samples[first].travelled + 2.0
            val most = samples[last].travelled - 2.0
            if (!(least <= most)) return emptyList()
            val found = mutableListOf<Slide>()
            for (offset in SLIDE_OFFSETS) {
                val target = mark + offset.toDouble()
                if (!(target >= least && target <= most)) continue
                var lo = first
                var hi = last
                while (lo + 1 < hi) {
                    val mid = (lo + hi) / 2
                    if (samples[mid].travelled < target) lo = mid else hi = mid
                }
                val a = samples[lo]
                val b = samples[hi]
                val span = SwiftMath.max(b.travelled - a.travelled, 1e-9)
                val share = SwiftMath.min(SwiftMath.max((target - a.travelled) / span, 0.0), 1.0).toFloat()
                val at = a.top + (b.top - a.top) * share
                if (!SwiftMath.inside(Point(at.x.toDouble(), at.z.toDouble()), road.bounds)) continue
                // Drawn by the chunk it moved to, which may be the next one.
                val position = Vec3(at.x, 0f, at.z)
                found.add(Slide(offset, position, at.y - lift, b.top - a.top, position))
            }
            return found
        }

        /**
         * Decision 2384: the stretch of deck round [mark] its piers hold up: to where it comes down onto its walls or
         * ends on the ground, and, where it goes on past this road's end, a pier's spacing past it.
         */
        private fun stretch(samples: List<Sample>, mark: Double, first: Int, last: Int, road: Road, look: ElevatedLook): ClosedFloatingPointRange<Double> {
            var low = last
            while (low > first && samples[low].travelled > mark) low -= 1
            var high = low
            while (low > first && SwiftMath.inside(samples[low - 1].at, road.bounds)) low -= 1
            while (high < last && SwiftMath.inside(samples[high + 1].at, road.bounds)) high += 1
            fun goesOn(number: Int, past: Int): Double {
                if (past in samples.indices && !samples[past].clear) return 0.0
                val at = samples[number].at
                val made = bridges.roadBridges
                val join = Map3DRoadBridgeBuilderEngine.JOIN
                val ends = made.endCells[Map3DRoadBridgeBuilderEngine.key(at.x, at.z)].orEmpty().any {
                    val end = made.ends[it].point
                    (end.x - at.x) * (end.x - at.x) + (end.z - at.z) * (end.z - at.z) <= join * join
                }
                return if (ends) 0.0 else look.pierSpacing.toDouble()
            }
            return samples[low].travelled - goesOn(low, low - 1)..samples[high].travelled + goesOn(high, high + 1)
        }

        /** Decision 1417 & 1790: [piers] stood, each in the chunk of its own anchor. */
        private fun addRoadBridgePiers(piers: Piers, look: ElevatedLook) {
            if (piers.isEmpty) return
            val standing = piers.standing(
                look,
                ground = { foot, column -> roadPierGround(foot.x, foot.z, column) },
                wetGround = { foot, column -> roadPierGround(foot.x, foot.z, column, inWater = true) },
                roadClear = ::isClearOfCrossingRoads,
            )
            for (pier in standing) {
                val built = Mesh()
                if (!addPier(built, pier, look)) continue
                feet.add(pier.foot)
                append(meshAt(chunkOf(pier.anchor)), built)
            }
        }

        /**
         * Exact port of `roadPierGround(x:z:column:inWater:)`: the open ground under a column at ([x], [z]); `null` by
         * the track, in a cutting, under a hung or landmark bridge, and in narrow water unless asked for ([inWater]).
         */
        fun roadPierGround(x: Float, z: Float, column: Float, inWater: Boolean = false): Float? {
            if (!inWater && bridges.roadBridges.isOverNarrowWater(x, z, column / 2f + WATER_CLEAR)) return null
            if (nearTrack(x, z, column / 2f + 3f) || cuttingFloor(x, z) != null) return null
            if (bridges.hangsFromCables(x, z) || bridges.standsOnArchBridge(x, z)) return null
            return openGround(x, z)
        }

        /**
         * `cutting(at:)`'s floor: the track's trench before a road bed's. Android has no track cutting yet, so the first
         * is empty there, and no motorway's (decision 834's `roadGrade.cuts`).
         */
        private fun cuttingFloor(x: Float, z: Float): Float? {
            val at = Point(x.toDouble(), z.toDouble())
            fun floor(trenches: Trenches): Float? = if (trenches.isEmpty) null else trenches.piece(at)?.let { trenches.pieces[it].floor }
            return floor(bridges.trackCover.trenches) ?: floor(bed.roadBed.cuts)
        }

        /** Exact port of `openGround(x:z:)`: the drawn ground, in a trench no higher than its floor. */
        private fun openGround(x: Float, z: Float): Float {
            val ground = bridges.drawnGround(x, z)
            val floor = cuttingFloor(x, z) ?: return ground
            return SwiftMath.min(ground, floor)
        }

        /**
         * Exact port of `roadPierClearOfCrossingRoads(x:z:forward:halfAlong:halfAcross:)` (decision 1790): whether a
         * column's foot is clear of every road on the ground but those running along under the deck, in whose middle it
         * may stand.
         */
        private fun isClearOfCrossingRoads(foot: Vec3, forward: Vec3, halfAlong: Float, halfAcross: Float): Boolean {
            val made = bridges.roadBridges
            if (made.groundCells.isEmpty()) return true
            val at = Point(foot.x.toDouble(), foot.z.toDouble())
            val widest = SwiftMath.max(halfAlong, halfAcross).toDouble()
            val pad = widest + ROAD_CLEARANCE + 1.0
            val low = Map3DRoadBridgeBuilderEngine.key(at.x - pad, at.z - pad)
            val high = Map3DRoadBridgeBuilderEngine.key(at.x + pad, at.z + pad)
            val fx = forward.x.toDouble()
            val fz = forward.z.toDouble()
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    for ((number, index) in made.groundCells[ChunkKey(column, row)].orEmpty()) {
                        val road = made.grounds[number]
                        val a = road.points[index - 1]
                        val b = road.points[index]
                        val dx = b.x - a.x
                        val dz = b.z - a.z
                        val length = sqrt(dx * dx + dz * dz)
                        if (!(length > 1e-6)) continue
                        val on = SwiftMath.nearest(at, a, b)
                        var reach = widest
                        if (on.distance > 1e-6) {
                            val nx = (at.x - on.point.x) / on.distance
                            val nz = (at.z - on.point.z) / on.distance
                            reach = abs(nx * fx + nz * fz) * halfAlong.toDouble() + abs(-nx * fz + nz * fx) * halfAcross.toDouble()
                        }
                        val laneHalf = road.kind.width(ramp = road.isRamp).toDouble() / 2.0
                        if (!(on.distance < laneHalf + reach + ROAD_CLEARANCE)) continue
                        if (abs((dx * fx + dz * fz) / length) >= PARALLEL.toDouble()) continue
                        return false
                    }
                }
            }
            return true
        }

        /**
         * Decision 391: the walls of a ramp (or a low deck) along the lines of [sides] (left, right of the way), its
         * top's middle, from its edges down into the open ground, in the chunk [at] is in.
         */
        private fun addRampWalls(sides: List<List<List<Vec3>>>, at: Vec3, width: Float, look: ElevatedLook) {
            val built = Mesh()
            for ((number, side) in SIDES.withIndex()) {
                for (line in sides[number]) {
                    if (line.size <= 1) continue
                    val across = Mesh.acrossDirections(line)
                    val edges = line.indices.map { line[it] + across[it] * (side * width / 2f) + Vec3(0f, -0.04f, 0f) }
                    val feet = edges.map { Vec3(it.x, openGround(it.x, it.z) - 0.3f, it.z) }
                    for (index in 1 until line.size) {
                        // Facing out from the road.
                        val a = if (side > 0f) index - 1 else index
                        val b = if (side > 0f) index else index - 1
                        built.addQuad(feet[a], feet[b], edges[b], edges[a], color = look.colour, paint = look.paint)
                    }
                }
            }
            if (built.vertices.isNotEmpty()) append(meshAt(chunkOf(at)), built)
        }

        /** Exact port of `nearTrack(x:z:within:)` (decision 391): whether ([x], [z]) lies [within] metres of the track out of a tunnel, seen from above. */
        private fun nearTrack(x: Float, z: Float, within: Float): Boolean {
            val low = Trenches.trackCoverKey(x - within, z - within)
            val high = Trenches.trackCoverKey(x + within, z + within)
            val at = Point(x.toDouble(), z.toDouble())
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    for (index in bridges.trackCover.cells[ChunkKey(column, row)].orEmpty()) {
                        val piece = bridges.trackCover.pieces[index]
                        if (piece.isTunnel) continue
                        val on = SwiftMath.nearest(
                            at, Point(piece.a.x.toDouble(), piece.a.z.toDouble()), Point(piece.b.x.toDouble(), piece.b.z.toDouble()),
                        )
                        if (on.distance <= within.toDouble()) return true
                    }
                }
            }
            return false
        }
    }

    // endregion
}
