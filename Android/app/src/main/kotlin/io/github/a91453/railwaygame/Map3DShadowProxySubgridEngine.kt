package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DShadowProxySubgridCaseKind as CaseKind
import io.github.a91453.railwaygame.Map3DShadowProxySubgridDeviceClass as DeviceClass
import io.github.a91453.railwaygame.Map3DShadowProxySubgridLedgerState as State
import io.github.a91453.railwaygame.Map3DShadowProxySubgridRangeMode as RangeMode
import io.github.a91453.railwaygame.Map3DShadowProxySubgridRegistry as R

/*
 * Decision 2056: the Android copy of iOS's decision 1576
 * (Sources/GamePresentation/Map3DShadowProxySubgridEngine.swift), the formulas
 * of [Map3DShadowProxySubgridRegistry]. No floating point, no clock, no
 * rendering, no state kept between calls: the same inputs give the same figures
 * as on iOS, from any thread. Functions have their Swift names, and where Swift
 * returns a tuple there is a small class. `Int` is `Long` and `UInt64` is
 * `ULong`; division truncates toward zero, as Swift's `/` does.
 *
 * An input Swift stops the app on (a negative chunk row, say) throws here,
 * except that a sum past 64 bits wraps round. No figure of a map comes near.
 */

/** One building of a chunk, in metres from the chunk's north-west corner. */
internal data class Map3DShadowProxySubgridLot(
    /** Its place among the lots tried in its chunk. */
    val id: Long,
    val minX: Long,
    val minZ: Long,
    val maxX: Long,
    val maxZ: Long,
    val heightMeters: Long,
    /** A tower on a podium: two boxes. */
    val stepped: Boolean,
    /** The Morton code of its 64 m square (by its middle). */
    val mortonCode: Long,
)

/** One 64 m square's slice of a chunk's shadow proxy index buffer. */
internal data class Map3DShadowProxySubgridCell(
    val mortonCode: Long,
    /** From [indexStart] until before [indexStart] + [indexCount] of the chunk's proxy indices. */
    val indexStart: Long,
    val indexCount: Long,
    /**
     * The union of its buildings' footprints (which may reach past the square)
     * and their greatest height; all zero when it has none.
     */
    val minX: Long,
    val minZ: Long,
    val maxX: Long,
    val maxZ: Long,
    val maxHeightMeters: Long,
)

/** A chunk as built: its lots, its proxy's 64 squares in Morton order and the bytes of each part. */
internal data class Map3DShadowProxySubgridChunk(
    val column: Long,
    val row: Long,
    val lots: List<Map3DShadowProxySubgridLot>,
    val cells: List<Map3DShadowProxySubgridCell>,
    val proxyIndices: Long,
    val proxyBytes: Long,
    val bodyBytes: Long,
    val detailBytes: Long,
    val detailVertices: Long,
    /** The indices a shadow pass of the full meshes, body and detail, draws of this chunk's buildings. */
    val baselineIndices: Long,
    /** The indices of the bodies alone. */
    val bodyIndices: Long,
    val maxHeightMeters: Long,
    /** What is kept once the detail is dropped. */
    val summaryBytes: Long,
    /** FNV-1a 64 of the lots the detail is replayed from. */
    val digest: ULong,
)

/** What is kept of a chunk's dropped detail: enough to replay it. */
internal data class Map3DShadowProxySubgridDetailSummary(
    val column: Long,
    val row: Long,
    val seed: ULong,
    val lots: Long,
    val detailTriangles: Long,
    val digest: ULong,
)

/** The ranges a shadow pass draws of one chunk's proxy. */
internal data class Map3DShadowProxySubgridRangePlan(
    /** Index ranges, each from its start until before its end, in index order. */
    val ranges: List<ClosedOpenRange>,
    /** The chosen squares' own indices. */
    val exactIndices: Long,
    /** Runs before merging down to the limit. */
    val rawRuns: Long,
) {
    data class ClosedOpenRange(
        val start: Long,
        val end: Long,
    )

    val drawnIndices: Long get() = ranges.sumOf { it.end - it.start }
}

/** The shadow pass at a scenario's last frame, over the chunks with a body. */
internal data class Map3DShadowProxySubgridShadowTotals(
    val selectedCells: Long,
    val nonEmptyCells: Long,
    val ranges: Long,
    val drawnIndices: Long,
    val exactIndices: Long,
    val baselineIndices: Long,
    val bodyIndices: Long,
    val savingsPermille: Long,
    val bodyOnlySavingsPermille: Long,
)

/** A scenario's run, frame by frame. */
internal data class Map3DShadowProxySubgridRun(
    val chunks: Long,
    val lots: Long,
    val firstChunkDigest: ULong,
    val shadow: Map3DShadowProxySubgridShadowTotals,
    val peakBytes: Long,
    val finalBytes: Long,
    val state: State,
    val transitions: Long,
    val sheddingFrames: Long,
    val loads: Long,
    val drops: Long,
    val dropUsMax: Long,
    val dropDeferredFrames: Long,
    val rebuilds: Long,
    val rebuildUsMax: Long,
    val rebuildDeferredFrames: Long,
    val detailMisses: Long,
    val summaryBytes: Long,
    /** The states frame by frame. */
    val states: List<State>,
)

internal object Map3DShadowProxySubgridEngine {
    /** A square of the 8 x 8 grid. */
    data class Square(val column: Long, val row: Long)

    /** [splitMix]'s next state and its output. */
    data class Draw(val state: ULong, val value: ULong)

    data class Shape(val triangles: Long, val indices: Long, val vertices: Long)

    data class Radii(val body: Long, val detail: Long)

    /** How many of a queue's costs a slice took, and their sum. */
    data class Slice(val taken: Long, val spent: Long)

    private data class Point(val x: Long, val z: Long)

    /** Swift's `UInt64(value)`, which stops at a negative one. */
    private fun unsigned(value: Long): ULong {
        require(value >= 0) { "negative: $value" }
        return value.toULong()
    }

    /** Swift's `0..<count`, which stops at a negative count. */
    private fun upTo(count: Long): LongRange {
        require(count >= 0) { "negative: $count" }
        return 0L..<count
    }

    // 1. Morton order on the 8 x 8 grid

    /**
     * The Z-order code of the square ([column], [row]): the column's bits on
     * the even places, the row's on the odd ones; `null` off the grid.
     */
    fun mortonEncode(column: Long, row: Long): Long? {
        if (column !in 0..<R.SUBGRID_CELLS_PER_SIDE || row !in 0..<R.SUBGRID_CELLS_PER_SIDE) return null
        var code = 0L
        for (bit in 0..<R.MORTON_BITS_PER_AXIS) {
            code = code or (((column shr bit) and 1) shl (bit + bit))
            code = code or (((row shr bit) and 1) shl (bit + bit + 1))
        }
        return code
    }

    /** The square of a Z-order code; `null` past the grid. */
    fun mortonDecode(code: Long): Square? {
        if (code !in 0..<R.SUBGRID_CELL_COUNT) return null
        var column = 0L
        var row = 0L
        for (bit in 0..<R.MORTON_BITS_PER_AXIS) {
            column = column or (((code shr (bit + bit)) and 1) shl bit)
            row = row or (((code shr (bit + bit + 1)) and 1) shl bit)
        }
        return Square(column, row)
    }

    // Lots

    /** SplitMix64: the next state and its output. */
    fun splitMix(state: ULong): Draw {
        val next = state + R.SPLIT_MIX_INCREMENT
        var z = next
        z = (z xor (z shr R.SPLIT_MIX_SHIFT_A)) * R.SPLIT_MIX_MULTIPLIER_A
        z = (z xor (z shr R.SPLIT_MIX_SHIFT_B)) * R.SPLIT_MIX_MULTIPLIER_B
        return Draw(next, z xor (z shr R.SPLIT_MIX_SHIFT_C))
    }

    fun chunkSeed(seed: ULong, column: Long, row: Long): ULong =
        seed + unsigned(row) * R.CHUNK_SEED_ROW_MULTIPLIER + unsigned(column) * R.CHUNK_SEED_COLUMN_MULTIPLIER

    /** The buildings of one chunk, in the order they were tried; those in an empty square are not built. */
    fun lots(
        seed: ULong, lots: Long, steppedPermille: Long, emptyCellMask: ULong, maxHeightMeters: Long, column: Long, row: Long,
    ): List<Map3DShadowProxySubgridLot> {
        val size = unsigned(R.CHUNK_SIZE_METERS)
        val span = unsigned(R.LOT_HALF_SPAN_METERS)
        val heights = unsigned(maxHeightMeters - R.LOT_MIN_HEIGHT_METERS + 1)
        var state = chunkSeed(seed, column, row)
        val out = mutableListOf<Map3DShadowProxySubgridLot>()
        for (id in upTo(lots)) {
            val drawn = splitMix(state)
            state = drawn.state
            var v = drawn.value
            val cx = (v % size).toLong()
            v /= size
            val cz = (v % size).toLong()
            v /= size
            val halfWidth = R.LOT_HALF_MIN_METERS + (v % span).toLong()
            v /= span
            val halfDepth = R.LOT_HALF_MIN_METERS + (v % span).toLong()
            v /= span
            val height = R.LOT_MIN_HEIGHT_METERS + (v % heights).toLong()
            v /= heights
            val stepped = (v % unsigned(R.PERMILLE_BASE)).toLong() < steppedPermille
            val cellColumn = cx / R.SUBGRID_CELL_METERS
            val cellRow = cz / R.SUBGRID_CELL_METERS
            if ((emptyCellMask shr (cellRow * R.SUBGRID_CELLS_PER_SIDE + cellColumn).toInt()) and 1uL == 1uL) continue
            out.add(
                Map3DShadowProxySubgridLot(
                    id, minX = max(cx - halfWidth, 0), minZ = max(cz - halfDepth, 0),
                    maxX = min(cx + halfWidth, R.CHUNK_SIZE_METERS), maxZ = min(cz + halfDepth, R.CHUNK_SIZE_METERS),
                    heightMeters = height, stepped = stepped, mortonCode = mortonEncode(cellColumn, cellRow) ?: 0,
                ),
            )
        }
        return out
    }

    /** Triangles, indices and corners of one building's shadow proxy. */
    fun proxyShape(stepped: Boolean): Shape =
        if (stepped) {
            Shape(R.STEPPED_BOX_TRIANGLES, R.STEPPED_BOX_INDICES, R.STEPPED_BOX_VERTICES)
        } else {
            Shape(R.SINGLE_BOX_TRIANGLES, R.SINGLE_BOX_INDICES, R.SINGLE_BOX_VERTICES)
        }

    /** Builds a chunk of a scenario: lots sorted by (Morton code, id) into one proxy index buffer, a slice for each of the 64 squares. */
    fun chunk(scenario: Map3DShadowProxySubgridScenario, column: Long, row: Long): Map3DShadowProxySubgridChunk {
        val sorted = lots(
            scenario.seed, scenario.lots, scenario.steppedPermille, scenario.emptyCellMask, scenario.maxHeightMeters, column, row,
        ).sortedWith(compareBy({ it.mortonCode }, { it.id }))
        val cells = mutableListOf<Map3DShadowProxySubgridCell>()
        var start = 0L
        var k = 0
        var bodyTriangles = 0L
        var detailTriangles = 0L
        var proxyIndices = 0L
        var proxyVertices = 0L
        var baseline = 0L
        var bodyIndices = 0L
        for (code in 0..<R.SUBGRID_CELL_COUNT) {
            var cell = Map3DShadowProxySubgridCell(code, start, 0, 0, 0, 0, 0, 0)
            while (k < sorted.size && sorted[k].mortonCode == code) {
                val lot = sorted[k]
                val shape = proxyShape(lot.stepped)
                proxyVertices += shape.vertices
                val body = if (lot.stepped) scenario.bodyTrianglesStepped else scenario.bodyTrianglesSingle
                bodyTriangles += body
                detailTriangles += scenario.detailTriangles
                baseline += (body + scenario.detailTriangles) * R.INDICES_PER_TRIANGLE
                bodyIndices += body * R.INDICES_PER_TRIANGLE
                cell = if (cell.indexCount == 0L) {
                    cell.copy(
                        indexCount = shape.indices, minX = lot.minX, minZ = lot.minZ, maxX = lot.maxX, maxZ = lot.maxZ,
                        maxHeightMeters = lot.heightMeters,
                    )
                } else {
                    cell.copy(
                        indexCount = cell.indexCount + shape.indices,
                        minX = min(cell.minX, lot.minX), minZ = min(cell.minZ, lot.minZ),
                        maxX = max(cell.maxX, lot.maxX), maxZ = max(cell.maxZ, lot.maxZ),
                        maxHeightMeters = max(cell.maxHeightMeters, lot.heightMeters),
                    )
                }
                k += 1
            }
            cells.add(cell)
            start += cell.indexCount
            proxyIndices += cell.indexCount
        }
        val triangleBytes = R.INDICES_PER_TRIANGLE * (R.SCENE_VERTEX_STRIDE_BYTES + R.INDEX_BYTES)
        return Map3DShadowProxySubgridChunk(
            column, row, lots = sorted, cells = cells, proxyIndices = proxyIndices,
            proxyBytes = proxyVertices * R.PROXY_VERTEX_STRIDE_BYTES + proxyIndices * R.INDEX_BYTES,
            bodyBytes = bodyTriangles * triangleBytes, detailBytes = detailTriangles * triangleBytes,
            detailVertices = detailTriangles * R.INDICES_PER_TRIANGLE, baselineIndices = baseline, bodyIndices = bodyIndices,
            maxHeightMeters = sorted.maxOfOrNull { it.heightMeters } ?: 0,
            summaryBytes = R.DETAIL_SUMMARY_BYTES_PER_CHUNK + R.DETAIL_SUMMARY_BYTES_PER_LOT * sorted.size,
            digest = lotDigest(sorted, column, row, scenario.detailTriangles),
        )
    }

    /** FNV-1a 64 of a chunk's lots, the detail's replay key. */
    fun lotDigest(lots: List<Map3DShadowProxySubgridLot>, column: Long, row: Long, detailTriangles: Long): ULong =
        fnv1a64(
            lots.joinToString("\n", prefix = "$column,$row,$detailTriangles\n") { lot ->
                "${lot.id}:${lot.minX},${lot.minZ},${lot.maxX},${lot.maxZ},${lot.heightMeters},${if (lot.stepped) 1 else 0},${lot.mortonCode}"
            },
        )

    // 2. Detail summary and replay

    fun detailSummary(chunk: Map3DShadowProxySubgridChunk, scenario: Map3DShadowProxySubgridScenario) =
        Map3DShadowProxySubgridDetailSummary(
            chunk.column, chunk.row, scenario.seed, lots = chunk.lots.size.toLong(),
            detailTriangles = scenario.detailTriangles, digest = chunk.digest,
        )

    /**
     * Rebuilds the lots from a summary and its scenario and hashes them: the
     * same digest means the same detail comes back.
     */
    fun replayDigest(summary: Map3DShadowProxySubgridDetailSummary, scenario: Map3DShadowProxySubgridScenario): ULong =
        lotDigest(chunk(scenario, summary.column, summary.row).lots, summary.column, summary.row, summary.detailTriangles)

    // 1. The shadow pass

    /** The asked half side clamped to 220 to 1,800 m, as iOS's `Map3DSunShadow`. */
    fun clampExtent(meters: Long): Long = min(max(meters, R.SHADOW_EXTENT_MIN_METERS), R.SHADOW_EXTENT_MAX_METERS)

    /** The half side of the ground box the turned shadow square can cover. */
    fun cover(meters: Long): Long = clampExtent(meters) * R.SHADOW_COVER_PERMILLE / R.PERMILLE_BASE

    /** How far past its footprint a building of [height] can cast. */
    fun casterMargin(height: Long): Long = height * R.CASTER_REACH_PERMILLE / R.PERMILLE_BASE

    /**
     * Whether the chunk (with its casters' reach) meets the square round
     * ([x], [z]): a pass of the full meshes then draws its whole city.
     */
    fun meetsRegion(chunk: Map3DShadowProxySubgridChunk, x: Long, z: Long, cover: Long): Boolean {
        val west = chunk.column * R.CHUNK_SIZE_METERS
        val north = chunk.row * R.CHUNK_SIZE_METERS
        val margin = casterMargin(chunk.maxHeightMeters)
        return west - margin <= x + cover && west + R.CHUNK_SIZE_METERS + margin >= x - cover &&
            north - margin <= z + cover && north + R.CHUNK_SIZE_METERS + margin >= z - cover
    }

    /** The Morton codes of the chunk's built squares that (with their casters' reach) meet the square round ([x], [z]). */
    fun selectedCells(chunk: Map3DShadowProxySubgridChunk, x: Long, z: Long, cover: Long): List<Long> {
        val west = chunk.column * R.CHUNK_SIZE_METERS
        val north = chunk.row * R.CHUNK_SIZE_METERS
        return chunk.cells.filter { cell ->
            val margin = casterMargin(cell.maxHeightMeters)
            cell.indexCount > 0 &&
                west + cell.minX - margin <= x + cover && west + cell.maxX + margin >= x - cover &&
                north + cell.minZ - margin <= z + cover && north + cell.maxZ + margin >= z - cover
        }.map { it.mortonCode }
    }

    /**
     * The index ranges of the chosen squares: runs of adjacent slices (an empty
     * square between two chosen ones is no gap), then either one range over
     * all, or the two runs with the smallest gap merged (the first such pair on
     * a tie) until at most `MAX_MERGED_RANGES` are left.
     */
    fun ranges(cells: List<Map3DShadowProxySubgridCell>, selected: List<Long>, mode: RangeMode): Map3DShadowProxySubgridRangePlan {
        val runs = mutableListOf<Map3DShadowProxySubgridRangePlan.ClosedOpenRange>()
        var exact = 0L
        for (code in selected.sorted()) {
            val cell = cells[Math.toIntExact(code)]
            if (cell.indexCount <= 0) continue
            exact += cell.indexCount
            val end = cell.indexStart + cell.indexCount
            val last = runs.lastOrNull()
            if (last != null && last.end == cell.indexStart) {
                runs[runs.lastIndex] = last.copy(end = end)
            } else {
                runs.add(Map3DShadowProxySubgridRangePlan.ClosedOpenRange(cell.indexStart, end))
            }
        }
        val raw = runs.size.toLong()
        if (mode == RangeMode.SINGLE_DRAW_RANGE && runs.isNotEmpty()) {
            val whole = runs.first().copy(end = runs.last().end)
            runs.clear()
            runs.add(whole)
        }
        while (runs.size > R.MAX_MERGED_RANGES) {
            var best = 0
            for (index in 1..<runs.size - 1) {
                if (runs[index + 1].start - runs[index].end < runs[best + 1].start - runs[best].end) best = index
            }
            runs[best] = runs[best].copy(end = runs[best + 1].end)
            runs.removeAt(best + 1)
        }
        return Map3DShadowProxySubgridRangePlan(runs, exactIndices = exact, rawRuns = raw)
    }

    // 3. The ledger

    /** The body and detail radii of a device in a state. */
    fun radii(device: DeviceClass, state: State): Radii {
        val budget = R.budget(device)
        return when (state) {
            State.NORMAL -> Radii(budget.bodyRadiusMeters, budget.detailRadiusMeters)
            State.SHEDDING_ACTIVE -> Radii(
                budget.bodyRadiusMeters * R.SHEDDING_BODY_RADIUS_PERMILLE / R.PERMILLE_BASE,
                budget.detailRadiusMeters * R.SHEDDING_DETAIL_RADIUS_PERMILLE / R.PERMILLE_BASE,
            )
            State.EMERGENCY_SHEDDING -> Radii(
                budget.bodyRadiusMeters * R.EMERGENCY_BODY_RADIUS_PERMILLE / R.PERMILLE_BASE,
                budget.detailRadiusMeters * R.EMERGENCY_DETAIL_RADIUS_PERMILLE / R.PERMILLE_BASE,
            )
        }
    }

    /**
     * The gate: over the threshold starts shedding, over the hard ceiling is an
     * emergency; shedding ends only at or under the threshold less the band,
     * and an emergency eases to shedding at or under the hard ceiling less the
     * band. Exactly at a limit is not over it.
     */
    fun transition(device: DeviceClass, state: State, totalBytes: Long, hysteresisMiB: Long = R.HYSTERESIS_MIB): State {
        val budget = R.budget(device)
        val mib = R.MEBIBYTE_BYTES
        val over = totalBytes > budget.thresholdMiB * mib
        val aboveHard = totalBytes > budget.hardCeilingMiB * mib
        val released = totalBytes <= (budget.thresholdMiB - hysteresisMiB) * mib
        return when (state) {
            State.NORMAL -> if (aboveHard) State.EMERGENCY_SHEDDING else if (over) State.SHEDDING_ACTIVE else State.NORMAL
            State.SHEDDING_ACTIVE -> if (aboveHard) State.EMERGENCY_SHEDDING else if (released) State.NORMAL else State.SHEDDING_ACTIVE
            State.EMERGENCY_SHEDDING -> when {
                released -> State.NORMAL
                totalBytes <= (budget.hardCeilingMiB - hysteresisMiB) * mib -> State.SHEDDING_ACTIVE
                else -> State.EMERGENCY_SHEDDING
            }
        }
    }

    /**
     * The most the ledger may hold after a detail rebuild: the threshold for
     * detail near the camera, the release level for a prefetch ahead.
     */
    fun admission(device: DeviceClass, near: Boolean, hysteresisMiB: Long = R.HYSTERESIS_MIB): Long {
        val threshold = R.budget(device).thresholdMiB
        return (if (near) threshold else threshold - hysteresisMiB) * R.MEBIBYTE_BYTES
    }

    // 4. Frame slices

    /** Takes costs in order; the first is always taken, so the queue moves; stops at the first that does not fit. */
    fun slice(costs: List<Long>, budget: Long): Slice {
        var spent = 0L
        var taken = 0L
        for (cost in costs) {
            if (taken > 0 && spent + cost > budget) break
            spent += cost
            taken += 1
        }
        return Slice(taken, spent)
    }

    fun dropCost(bytes: Long): Long = R.DROP_FIXED_COST_US + bytes / R.DROP_BYTES_PER_MICROSECOND

    fun rebuildCost(vertices: Long): Long = R.REBUILD_FIXED_COST_US + vertices / R.REBUILD_VERTICES_PER_MICROSECOND

    /**
     * Rebuilds of these vertex counts, queued, a frame's slice at a time; a
     * rebuild longer than a slice goes on in the next frame. The microseconds
     * of each frame.
     */
    fun rebuildFrames(vertices: List<Long>): List<Long> {
        val costs = vertices.map(::rebuildCost)
        val progress = LongArray(costs.size)
        val done = BooleanArray(costs.size)
        val frames = mutableListOf<Long>()
        while (false in done) {
            var available = R.REBUILD_SLICE_BUDGET_US
            for (k in costs.indices) {
                if (done[k]) continue
                if (available == 0L) break
                val remaining = costs[k] - progress[k]
                if (remaining > available) {
                    progress[k] += available
                    available = 0
                    break
                }
                available -= remaining
                done[k] = true
            }
            frames.add(R.REBUILD_SLICE_BUDGET_US - available)
        }
        return frames
    }

    /** Metres a train at [speedKmh] covers in the lookahead. */
    fun lookaheadMeters(speedKmh: Long): Long =
        speedKmh * R.PREFETCH_LOOKAHEAD_SECONDS * R.METRES_PER_KILOMETRE / R.SECONDS_PER_HOUR

    /** Millimetres covered in [frames] frames, from frame 0 (no drift). */
    fun positionMillimetres(speedKmh: Long, frames: Long): Long =
        speedKmh * R.FRAME_MILLISECONDS * frames * R.METRES_PER_KILOMETRE / R.SECONDS_PER_HOUR

    /** The square of the distance from ([x], [z]) to the chunk's nearest point. */
    fun nearestSquared(chunk: Map3DShadowProxySubgridChunk, x: Long, z: Long): Long {
        val west = chunk.column * R.CHUNK_SIZE_METERS
        val north = chunk.row * R.CHUNK_SIZE_METERS
        val dx = maxOf(west - x, 0, x - west - R.CHUNK_SIZE_METERS)
        val dz = maxOf(north - z, 0, z - north - R.CHUNK_SIZE_METERS)
        return dx * dx + dz * dz
    }

    fun spikeMiB(scenario: Map3DShadowProxySubgridScenario, frame: Long): Long {
        if (scenario.spikeMiB <= 0) return 0
        val phase = if (scenario.spikePeriodFrames > 0) frame % scenario.spikePeriodFrames else frame
        require(scenario.spikeFromFrame <= scenario.spikeUntilFrame) { "a spike that ends before it begins" }
        return if (phase in scenario.spikeFromFrame..<scenario.spikeUntilFrame) scenario.spikeMiB else 0
    }

    // The run

    private class Want(
        val body: Boolean,
        val detail: Boolean,
        val nearSquared: Long,
        val aheadSquared: Long,
        val near: Boolean,
    )

    /** A detail to load: near the camera first ([rank] 0), then nearest. */
    private class Load(val rank: Int, val distance: Long, val row: Long, val column: Long, val k: Int)

    private val loadOrder = compareBy<Load>({ it.rank }, { it.distance }, { it.row }, { it.column })

    /** A segment to release: [segment] 0 is a detail and 1 a body, [seen] 0 is out of view, [far] the distance's negative. */
    private class Drop(val segment: Int, val seen: Int, val far: Long, val row: Long, val column: Long, val k: Int, val bytes: Long)

    private val dropOrder = compareBy<Drop>({ it.segment }, { it.seen }, { it.far }, { it.row }, { it.column })

    /**
     * Runs a scenario frame by frame. Each frame: the gate from the ledger; the
     * bodies wanted (round the camera or the point ahead) loaded at once, as
     * streaming does; unwanted detail, then unwanted bodies, released within
     * the slice (out of view first, farthest first); then, unless in an
     * emergency, wanted detail rebuilt within its slice, near the camera first,
     * as far as the admission allows.
     */
    fun run(
        scenario: Map3DShadowProxySubgridScenario, lookahead: Boolean = true, hysteresisMiB: Long = R.HYSTERESIS_MIB,
    ): Map3DShadowProxySubgridRun {
        val device = scenario.device
        val size = R.CHUNK_SIZE_METERS
        val half = size shr 1
        val lag = R.RESIDENCY_HYSTERESIS_METERS
        val chunks = upTo(scenario.rows).flatMap { j ->
            upTo(scenario.columns).map { i -> chunk(scenario, scenario.originColumn + i, scenario.originRow + j) }
        }
        val n = chunks.size
        val hx = scenario.headingX
        val hz = scenario.headingZ
        val ahead = if (lookahead) lookaheadMeters(scenario.speedKmh) else 0
        val body = BooleanArray(n)
        val detail = BooleanArray(n)
        val kept = BooleanArray(n)
        val progress = LongArray(n)
        var segments = 0L
        var state = State.NORMAL
        var transitions = 0L
        var sheddingFrames = 0L
        var loads = 0L
        var drops = 0L
        var dropUsMax = 0L
        var dropDeferredFrames = 0L
        var rebuilds = 0L
        var rebuildUsMax = 0L
        var rebuildDeferredFrames = 0L
        var detailMisses = 0L
        val states = mutableListOf<State>()

        fun base(frame: Long): Long = (scenario.fixedResidentMiB + spikeMiB(scenario, frame)) * R.MEBIBYTE_BYTES
        fun position(frame: Long): Point {
            val moved = positionMillimetres(scenario.speedKmh, frame) / R.METRES_PER_KILOMETRE
            return Point(scenario.startX + hx * moved, scenario.startZ + hz * moved)
        }
        fun wants(k: Int, p: Point, q: Point, radii: Radii): Want {
            val dp = nearestSquared(chunks[k], p.x, p.z)
            val dq = if (state == State.EMERGENCY_SHEDDING) dp else nearestSquared(chunks[k], q.x, q.z)
            val lb = radii.body + if (body[k]) lag else 0
            val ld = radii.detail + if (detail[k]) lag else 0
            val wb = dp < lb * lb || dq < lb * lb
            val near = wb && dp < ld * ld
            val wd = near || (wb && state == State.NORMAL && dq < ld * ld)
            return Want(wb, wd, dp, dq, near)
        }
        fun load(k: Int, want: Want) =
            Load(if (want.near) 0 else 1, min(want.nearSquared, want.aheadSquared), chunks[k].row, chunks[k].column, k)

        // Warm start: the first build loads every wanted body, then the wanted
        // detail, near first, as far as the admission allows.
        var p = position(0)
        var q = Point(p.x + hx * ahead, p.z + hz * ahead)
        var radii = radii(device, state)
        val first = mutableListOf<Load>()
        for (k in 0..<n) {
            val want = wants(k, p, q, radii)
            if (want.body) {
                body[k] = true
                segments += chunks[k].bodyBytes + chunks[k].proxyBytes
            }
            if (want.detail) first.add(load(k, want))
        }
        for (entry in first.sortedWith(loadOrder)) {
            val k = entry.k
            if (base(0) + segments + chunks[k].detailBytes > admission(device, entry.rank == 0, hysteresisMiB)) continue
            detail[k] = true
            segments += chunks[k].detailBytes
        }
        var peakBytes = base(0) + segments

        for (frame in upTo(scenario.frames)) {
            p = position(frame)
            q = Point(p.x + hx * ahead, p.z + hz * ahead)
            val next = transition(device, state, base(frame) + segments, hysteresisMiB)
            if (next != state) transitions += 1
            state = next
            states.add(state)
            if (state != State.NORMAL) sheddingFrames += 1
            radii = radii(device, state)
            val info = List(n) { k ->
                val want = wants(k, p, q, radii)
                if (want.body && !body[k]) {
                    body[k] = true
                    segments += chunks[k].bodyBytes + chunks[k].proxyBytes
                    loads += 1
                }
                want
            }

            // Releases: detail before bodies, out of view first, farthest first.
            val queue = mutableListOf<Drop>()
            for (k in 0..<n) {
                val chunk = chunks[k]
                val centreX = chunk.column * size + half
                val centreZ = chunk.row * size + half
                val inView = (centreX - p.x) * hx + (centreZ - p.z) * hz >= 0 || info[k].nearSquared < radii.detail * radii.detail
                val seen = if (inView) 1 else 0
                if (detail[k] && !info[k].detail) {
                    queue.add(Drop(0, seen, -info[k].nearSquared, chunk.row, chunk.column, k, chunk.detailBytes))
                }
                if (body[k] && !info[k].body) {
                    queue.add(Drop(1, seen, -info[k].nearSquared, chunk.row, chunk.column, k, chunk.bodyBytes + chunk.proxyBytes))
                }
            }
            queue.sortWith(dropOrder)
            val budget = if (state == State.EMERGENCY_SHEDDING) R.EMERGENCY_DROP_SLICE_BUDGET_US else R.DROP_SLICE_BUDGET_US
            val dropped = slice(queue.map { dropCost(it.bytes) }, budget)
            if (dropped.taken < queue.size) dropDeferredFrames += 1
            for (drop in queue.take(dropped.taken.toInt())) {
                segments -= drop.bytes
                if (drop.segment == 1) {
                    body[drop.k] = false
                } else {
                    detail[drop.k] = false
                    kept[drop.k] = true
                }
            }
            drops += dropped.taken
            dropUsMax = max(dropUsMax, dropped.spent)

            // Rebuilds: near the camera first, then nearest, within the slice.
            for (k in 0..<n) if (!info[k].detail) progress[k] = 0
            if (state != State.EMERGENCY_SHEDDING) {
                val wanted = (0..<n).filter { k -> info[k].detail && body[k] && !detail[k] }
                    .map { k -> load(k, info[k]) }.sortedWith(loadOrder)
                var available = R.REBUILD_SLICE_BUDGET_US
                var done = 0
                for (entry in wanted) {
                    if (available == 0L) break
                    val k = entry.k
                    if (base(frame) + segments + chunks[k].detailBytes > admission(device, info[k].near, hysteresisMiB)) continue
                    val remaining = rebuildCost(chunks[k].detailVertices) - progress[k]
                    if (remaining > available) {
                        progress[k] += available
                        available = 0
                        break
                    }
                    available -= remaining
                    progress[k] = 0
                    detail[k] = true
                    kept[k] = false
                    segments += chunks[k].detailBytes
                    done += 1
                }
                if (done < wanted.size) rebuildDeferredFrames += 1
                rebuilds += done
                rebuildUsMax = max(rebuildUsMax, R.REBUILD_SLICE_BUDGET_US - available)
            }
            detailMisses += (0..<n).count { k -> body[k] && !detail[k] && info[k].nearSquared < radii.detail * radii.detail }
            peakBytes = max(peakBytes, base(frame) + segments)
        }

        val last = max(scenario.frames - 1, 0)
        p = position(last)
        return Map3DShadowProxySubgridRun(
            chunks = n.toLong(), lots = chunks.sumOf { it.lots.size.toLong() }, firstChunkDigest = chunks.firstOrNull()?.digest ?: 0uL,
            shadow = shadowTotals(chunks.filterIndexed { k, _ -> body[k] }, p, cover(scenario.shadowExtentMeters), scenario.rangeMode),
            peakBytes = peakBytes, finalBytes = base(last) + segments, state = state, transitions = transitions,
            sheddingFrames = sheddingFrames, loads = loads, drops = drops, dropUsMax = dropUsMax, dropDeferredFrames = dropDeferredFrames,
            rebuilds = rebuilds, rebuildUsMax = rebuildUsMax, rebuildDeferredFrames = rebuildDeferredFrames, detailMisses = detailMisses,
            summaryBytes = chunks.filterIndexed { k, _ -> kept[k] }.sumOf { it.summaryBytes }, states = states,
        )
    }

    /** The end of Swift's `run`: the shadow pass round [p] over the chunks with a body. */
    private fun shadowTotals(
        resident: List<Map3DShadowProxySubgridChunk>, p: Point, reach: Long, mode: RangeMode,
    ): Map3DShadowProxySubgridShadowTotals {
        var selectedCells = 0L
        var nonEmptyCells = 0L
        var ranges = 0L
        var drawn = 0L
        var exact = 0L
        var baseline = 0L
        var bodies = 0L
        for (chunk in resident) {
            if (!meetsRegion(chunk, p.x, p.z, reach)) continue
            val chosen = selectedCells(chunk, p.x, p.z, reach)
            val plan = ranges(chunk.cells, chosen, mode)
            selectedCells += chosen.size
            nonEmptyCells += chunk.cells.count { it.indexCount > 0 }
            ranges += plan.ranges.size
            drawn += plan.drawnIndices
            exact += plan.exactIndices
            baseline += chunk.baselineIndices
            bodies += chunk.bodyIndices
        }
        return Map3DShadowProxySubgridShadowTotals(
            selectedCells, nonEmptyCells, ranges, drawnIndices = drawn, exactIndices = exact,
            baselineIndices = baseline, bodyIndices = bodies,
            savingsPermille = if (baseline > 0) (baseline - drawn) * R.PERMILLE_BASE / baseline else 0,
            bodyOnlySavingsPermille = if (bodies > 0) (bodies - drawn) * R.PERMILLE_BASE / bodies else 0,
        )
    }

    // Summaries

    /** A scenario's line: the run with the lookahead, and the detail misses without it. */
    fun summary(scenario: Map3DShadowProxySubgridScenario): String {
        val r = run(scenario)
        val without = run(scenario, lookahead = false).detailMisses
        val mib = R.MEBIBYTE_BYTES
        val s = r.shadow
        return "device=${scenario.device.rawValue};chunks=${r.chunks};lots=${r.lots};firstChunk=${hex(r.firstChunkDigest)};" +
            "shadow=cells:${s.selectedCells}/${s.nonEmptyCells},ranges:${s.ranges},drawn:${s.drawnIndices}," +
            "exact:${s.exactIndices},baseline:${s.baselineIndices},savings:${s.savingsPermille}," +
            "bodyOnlySavings:${s.bodyOnlySavingsPermille};" +
            "peakMiB=${r.peakBytes / mib};finalMiB=${r.finalBytes / mib};state=${r.state.rawValue};" +
            "transitions=${r.transitions};sheddingFrames=${r.sheddingFrames};loads=${r.loads};drops=${r.drops};" +
            "dropUsMax=${r.dropUsMax};dropDeferred=${r.dropDeferredFrames};rebuilds=${r.rebuilds};" +
            "rebuildUsMax=${r.rebuildUsMax};rebuildDeferred=${r.rebuildDeferredFrames};detailMisses=${r.detailMisses};" +
            "missesWithoutLookahead=$without;summaryBytes=${r.summaryBytes}"
    }

    private fun codes(lo: Long, hi: Long): List<Long> {
        val value = unsigned(lo) or (unsigned(hi) shl (R.SUBGRID_CELL_COUNT shr 1).toInt())
        return (0..<R.SUBGRID_CELL_COUNT).filter { code -> (value shr code.toInt()) and 1uL == 1uL }
    }

    /** A case's outcome. */
    fun outcome(check: Map3DShadowProxySubgridCase): String {
        val x = check.inputs
        return when (check.kind) {
            CaseKind.MORTON_ENCODE -> "code=${mortonEncode(x[0], x[1]) ?: "nil"}"
            CaseKind.MORTON_DECODE -> mortonDecode(x[0])?.let { "column=${it.column};row=${it.row}" } ?: "nil"
            CaseKind.MORTON_BIJECTION -> {
                val side = R.SUBGRID_CELLS_PER_SIDE
                val codes = mutableListOf<Long>()
                var back = 0
                for (row in 0..<side) {
                    for (column in 0..<side) {
                        val code = mortonEncode(column, row) ?: continue
                        codes.add(code)
                        if (mortonDecode(code) == Square(column, row)) back += 1
                    }
                }
                val rejected = listOf(mortonEncode(side, 0), mortonEncode(0, -1), mortonDecode(R.SUBGRID_CELL_COUNT)).count { it == null }
                "cells=${codes.size};distinct=${codes.toSet().size};roundTrip=$back;rejected=$rejected"
            }
            CaseKind.PROXY_BOX -> {
                val one = proxyShape(stepped = false)
                val two = proxyShape(stepped = true)
                val triangles = x[0] * one.triangles + x[1] * two.triangles
                val indices = x[0] * one.indices + x[1] * two.indices
                val vertices = x[0] * one.vertices + x[1] * two.vertices
                "triangles=$triangles;indices=$indices;vertices=$vertices;" +
                    "bytes=${vertices * R.PROXY_VERTEX_STRIDE_BYTES + indices * R.INDEX_BYTES}"
            }
            CaseKind.RANGE_MERGE -> {
                // Single (1) or merged, indices a built square, the chosen
                // squares' mask (low, high word), the built squares' mask.
                fun input(index: Int) = x.getOrElse(index) { 0 }
                val perSquare = input(1)
                val chosen = codes(input(2), input(3))
                val built = codes(input(4), input(5)).toSet()
                var start = 0L
                val cells = (0..<R.SUBGRID_CELL_COUNT).map { code ->
                    val count = if (code in built) perSquare else 0
                    Map3DShadowProxySubgridCell(code, start, count, 0, 0, 0, 0, 0).also { start += count }
                }
                val plan = ranges(cells, chosen, if (input(0) == 1L) RangeMode.SINGLE_DRAW_RANGE else RangeMode.MERGED_RANGES)
                val spans = plan.ranges.joinToString(",") { "${it.start}..${it.end}" }
                "runs=${plan.rawRuns};ranges=${plan.ranges.size};spans=$spans;drawn=${plan.drawnIndices};" +
                    "exact=${plan.exactIndices};waste=${plan.drawnIndices - plan.exactIndices}"
            }
            CaseKind.EXTENT_CLAMP -> "extents=${x.joinToString(",") { "${clampExtent(it)}" }};cover=${x.joinToString(",") { "${cover(it)}" }}"
            CaseKind.RESIDENCY -> {
                val radii = radii(DeviceClass.entries[Math.toIntExact(x[0])], State.entries[Math.toIntExact(x[1])])
                val lag = R.RESIDENCY_HYSTERESIS_METERS
                val parts = x.drop(2).chunked(3).filter { it.size == 3 }.joinToString(",") { (distance, bodyResident, detailResident) ->
                    val lb = radii.body + if (bodyResident == 1L) lag else 0
                    val ld = radii.detail + if (detailResident == 1L) lag else 0
                    val wb = distance < lb
                    val wd = wb && distance < ld
                    "$distance:${if (wd) "body+detail" else if (wb) "body" else "none"}"
                }
                "radii=${radii.body}/${radii.detail};$parts"
            }
            CaseKind.LEDGER -> {
                val device = DeviceClass.entries[Math.toIntExact(x[0])]
                var state = State.NORMAL
                var moves = 0
                val states = x.drop(1).map { value ->
                    val next = transition(device, state, value * R.MEBIBYTE_BYTES)
                    if (next != state) moves += 1
                    state = next
                    state.rawValue
                }
                "states=${states.joinToString(",")};transitions=$moves"
            }
            CaseKind.DROP_SLICE -> {
                val result = slice(x.drop(1), budget = x[0])
                "taken=${result.taken};spentUs=${result.spent};deferred=${x.size - 1 - result.taken}"
            }
            CaseKind.REBUILD_SLICE -> {
                val frames = rebuildFrames(x)
                "costs=${x.joinToString(",") { "${rebuildCost(it)}" }};frames=${frames.size};spentUs=${frames.joinToString(",")}"
            }
            CaseKind.LOOKAHEAD ->
                "lookahead=${x.joinToString(",") { "${lookaheadMeters(it)}" }};" +
                    "millimetresPerFrame=${x.joinToString(",") { "${positionMillimetres(it, frames = 1)}" }}"
        }
    }

    // Digest

    fun fnv1a64(text: String): ULong {
        var hash = R.FNV_OFFSET_BASIS
        for (byte in text.encodeToByteArray()) {
            hash = hash xor byte.toUByte().toULong()
            hash *= R.FNV_PRIME
        }
        return hash
    }

    /** Sixteen lower-case hex digits. */
    fun hex(value: ULong): String = value.toString(R.HEX_RADIX).padStart(R.DIGEST_HEX_DIGITS, '0')

    /** Every scenario's and case's line, `<id> <outcome>`, as computed now. */
    fun lines(): List<String> =
        R.SCENARIOS.map { "${it.id} ${summary(it)}" } + R.CASES.map { "${it.id} ${outcome(it)}" }

    /** FNV-1a 64 of [lines] joined by a line feed. */
    fun digest(lines: List<String>): String = hex(fnv1a64(lines.joinToString("\n")))

    /** The scenarios and cases whose computed line differs from the registry's; only the tests hand it other tables. */
    fun mismatches(
        scenarios: List<Map3DShadowProxySubgridScenario> = R.SCENARIOS, cases: List<Map3DShadowProxySubgridCase> = R.CASES,
    ): List<String> =
        scenarios.filter { summary(it) != it.expected }.map { it.id } + cases.filter { outcome(it) != it.expected }.map { it.id }
}
