package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DTerrainGovernorRegistry as Registry
import io.github.a91453.railwaygame.Map3DTerrainGovernorSpec as Spec

/*
 * Decision 2043: iOS's `Map3DTerrainGovernorEngine` (decision 1507): the
 * two-level terrain choice, the track profile check and a simulation of the tile
 * load queue with its decode workers. Whole numbers only, no state between calls
 * and no Android in it, so the same inputs print the same summary line here, on
 * iOS and in `tools/map3d-preview/terrain_patch_tile_governor_audit.py`.
 *
 * Nothing loads a tile through it yet: decision 2043 says how the 3D map is to.
 */

/** How a tile's drawn heights are stored. */
internal enum class Map3DTerrainCompressionMode(val rawValue: String) {
    COARSE_PLUS_PATCHES("coarsePlusPatches"),
    FULL_GRID("fullGrid"),
}

/** Why a tile fell back to the full grid. */
internal enum class Map3DTerrainFallbackReason(val rawValue: String) {
    NONE("none"),
    RATIO_GUARD("ratioGuard"),
    RESIDUAL_OVERFLOW("residualOverflow"),
}

/** What makes a terrain tile unacceptable. */
internal enum class Map3DTerrainTileIssue(val rawValue: String) {
    PATCH_COUNT_MISMATCH("patchCountMismatch"),
    TILE_BOUNDARY_TEAR("tileBoundaryTear"),
    TILE_BOUNDARY_ERROR("tileBoundaryError"),
    COAST_TOLERANCE_EXCEEDED("coastToleranceExceeded"),
    STEEP_SLOPE_TOLERANCE_EXCEEDED("steepSlopeToleranceExceeded"),
    PLAIN_TOLERANCE_EXCEEDED("plainToleranceExceeded"),
}

/**
 * What the track profile check finds. Only [TRACK_READS_VISUAL_TERRAIN] is a hard
 * violation; the others ask the drawn ground for a fix (retaining wall, abutment,
 * trimmed ground) and never move the track.
 */
internal enum class Map3DTrackIsolationIssue(val rawValue: String) {
    TRACK_READS_VISUAL_TERRAIN("trackReadsVisualTerrain"),
    FORMATION_GAP_NEEDS_RETAINING_WALL("formationGapNeedsRetainingWall"),
    PLATFORM_GAP_NEEDS_EDGE_TRIM("platformGapNeedsEdgeTrim"),
    BRIDGE_DECK_INTRUSION("bridgeDeckIntrusion"),
    TUNNEL_COVER_EXPOSED("tunnelCoverExposed"),
}

/** What the tile load simulation finds. */
internal enum class Map3DTileLifecycleIssue(val rawValue: String) {
    EVENTS_OUT_OF_ORDER("eventsOutOfOrder"),
    CONCURRENCY_EXCEEDED("concurrencyExceeded"),
    WORKERS_RETAINED_AFTER_DRAIN("workersRetainedAfterDrain"),
    BUFFERS_RETAINED_AFTER_DRAIN("buffersRetainedAfterDrain"),
    NOT_DRAINED("notDrained"),
}

internal data class Map3DTerrainCompressionResult(
    val id: String,
    val mode: Map3DTerrainCompressionMode,
    val reason: Map3DTerrainFallbackReason,
    val activePatches: Int,
    val compressedPayloadBytes: Long,
    val storedPayloadBytes: Long,
    val savedBytes: Long,
    val savedPermille: Long,
    /** The bound of the reconstruction error by class; `null` when the tile has no patch of the class. */
    val coastErrorMm: Long?,
    val steepSlopeErrorMm: Long?,
    val plainErrorMm: Long?,
    val edgeErrorMm: Long,
    val edgeTearMm: Long,
    val issues: List<Map3DTerrainTileIssue>,
) {
    val accepted: Boolean get() = issues.isEmpty()
}

internal data class Map3DTrackIsolationResult(
    val id: String,
    val structure: Map3DTrackStructure,
    /** Always the authoritative heights' gradient. */
    val gradientPermille: Long,
    /** What the gradient would be if it were read from the drawn ground. */
    val visualGradientPermille: Long,
    val maxVisualDeltaMm: Long,
    val issues: List<Map3DTrackIsolationIssue>,
) {
    val hardViolation: Boolean get() = Map3DTrackIsolationIssue.TRACK_READS_VISUAL_TERRAIN in issues
    val needsVisualFix: Boolean get() = issues.any { it != Map3DTrackIsolationIssue.TRACK_READS_VISUAL_TERRAIN }
}

internal data class Map3DTileLifecycleResult(
    val id: String,
    val tier: Map3DTileLoadDeviceTier,
    val cap: Int,
    val peakActive: Int,
    val peakWorkers: Int,
    val peakBufferBytes: Long,
    val throttled: Boolean,
    val installed: Int,
    val discarded: Int,
    val failed: Int,
    val cancelled: Int,
    val rejected: Int,
    /** When the queue last became empty with nothing decoding; `null` if it never did. */
    val drainMs: Long?,
    val residualWorkers: Int,
    val residualBufferBytes: Long,
    val issues: List<Map3DTileLifecycleIssue>,
)

/** A standard case with the engine's line. */
internal data class Map3DTerrainGovernorCaseOutcome(val standardCase: Map3DTerrainGovernorStandardCase, val actual: String?) {
    val matches: Boolean get() = actual == standardCase.expected
}

internal object Map3DTerrainGovernorEngine {
    val terrainSummaryKeys = listOf("mode", "reason", "active", "payload", "saved", "permille", "coast", "steep", "plain", "edge", "tear", "issues")
    val trackSummaryKeys = listOf("structure", "gradient", "visualGradient", "delta", "issues", "hard")
    val lifecycleSummaryKeys = listOf(
        "tier", "cap", "peakActive", "peakWorkers", "peakBuffer", "throttled", "installed", "discarded", "failed",
        "cancelled", "rejected", "drainMs", "residualWorkers", "residualBuffer", "issues",
    )

    // region 1. Two-level terrain

    /** The payload of a coarse grid with [activePatches] patches, without the 16-byte tile header both modes share. */
    fun compressedPayloadBytes(activePatches: Int): Long = Spec.COARSE_BYTES + activePatches * Spec.PATCH_BYTES

    /**
     * Whether a compressed payload must fall back to the full grid: at or above
     * the ratio threshold of the full grid's bytes. The threshold is at most
     * 1,000 permille, so a stored tile is never larger than its full grid.
     */
    fun exceedsRatioGuard(compressedPayloadBytes: Long): Boolean =
        compressedPayloadBytes * 1_000 >= Spec.FULL_GRID_BYTES * Spec.COMPRESSION_RATIO_THRESHOLD_PERMILLE

    /** A residual of [errorMm] in quanta, rounded half up. */
    fun residualQuanta(errorMm: Long): Long = (errorMm + Spec.HALF_QUANTUM_MM) / Spec.HEIGHT_QUANTUM_MM

    fun compress(tile: Map3DTerrainTileScenario): Map3DTerrainCompressionResult {
        val refined = tile.buckets.filter { it.coarseErrorMm > it.terrain.toleranceMm }
        val active = refined.sumOf { it.patches }
        val overflows = refined.any { residualQuanta(it.coarseErrorMm) > Spec.RESIDUAL_MAX_QUANTA }
        val compressed = compressedPayloadBytes(active)
        val reason = when {
            overflows -> Map3DTerrainFallbackReason.RESIDUAL_OVERFLOW
            exceedsRatioGuard(compressed) -> Map3DTerrainFallbackReason.RATIO_GUARD
            else -> Map3DTerrainFallbackReason.NONE
        }
        val isFull = reason != Map3DTerrainFallbackReason.NONE
        val stored = if (isFull) Spec.FULL_GRID_BYTES else compressed
        val saved = Spec.FULL_GRID_BYTES - stored

        /** The worst error left in the patches of [terrain], `null` without any. */
        fun worst(terrain: Map3DTerrainPatchTerrain): Long? = tile.buckets
            .filter { it.terrain == terrain && it.patches > 0 }
            .maxOfOrNull {
                val isRefined = isFull || it.coarseErrorMm > terrain.toleranceMm
                // From 0, as iOS: a class is never better than exact.
                max(0L, if (isRefined) min(it.coarseErrorMm, Spec.HALF_QUANTUM_MM) else it.coarseErrorMm)
            }
        val coast = worst(Map3DTerrainPatchTerrain.COAST)
        val steepSlope = worst(Map3DTerrainPatchTerrain.STEEP_SLOPE)
        val plain = worst(Map3DTerrainPatchTerrain.PLAIN)

        val issues = buildList {
            if (tile.buckets.sumOf { it.patches } != Spec.PATCH_COUNT) add(Map3DTerrainTileIssue.PATCH_COUNT_MISMATCH)
            if (tile.edgeTearMm > Spec.BOUNDARY_TEAR_TOLERANCE_MM) add(Map3DTerrainTileIssue.TILE_BOUNDARY_TEAR)
            if (tile.edgeCoarseErrorMm > Spec.TILE_BOUNDARY_EDGE_TOLERANCE_MM) add(Map3DTerrainTileIssue.TILE_BOUNDARY_ERROR)
            if ((coast ?: 0) > Spec.COAST_TOLERANCE_MM) add(Map3DTerrainTileIssue.COAST_TOLERANCE_EXCEEDED)
            if ((steepSlope ?: 0) > Spec.STEEP_SLOPE_TOLERANCE_MM) add(Map3DTerrainTileIssue.STEEP_SLOPE_TOLERANCE_EXCEEDED)
            if ((plain ?: 0) > Spec.PLAIN_TOLERANCE_MM) add(Map3DTerrainTileIssue.PLAIN_TOLERANCE_EXCEEDED)
        }
        return Map3DTerrainCompressionResult(
            id = tile.id,
            mode = if (isFull) Map3DTerrainCompressionMode.FULL_GRID else Map3DTerrainCompressionMode.COARSE_PLUS_PATCHES,
            reason = reason,
            activePatches = active,
            compressedPayloadBytes = compressed,
            storedPayloadBytes = stored,
            savedBytes = saved,
            savedPermille = saved * 1_000 / Spec.FULL_GRID_BYTES,
            coastErrorMm = coast,
            steepSlopeErrorMm = steepSlope,
            plainErrorMm = plain,
            edgeErrorMm = tile.edgeCoarseErrorMm,
            edgeTearMm = tile.edgeTearMm,
            issues = issues,
        )
    }

    // endregion

    // region 2. Track profile isolation

    fun verifyTrackProfileIsolation(probe: Map3DTrackProfileProbe): Map3DTrackIsolationResult {
        val delta = max(abs(probe.visualStartMm - probe.authoritativeStartMm), abs(probe.visualEndMm - probe.authoritativeEndMm))
        val issues = buildList {
            if (probe.trackReadsVisualTerrain) add(Map3DTrackIsolationIssue.TRACK_READS_VISUAL_TERRAIN)
            when (probe.structure) {
                Map3DTrackStructure.AT_GRADE ->
                    if (delta > Spec.AT_GRADE_TOLERANCE_MM) add(Map3DTrackIsolationIssue.FORMATION_GAP_NEEDS_RETAINING_WALL)
                Map3DTrackStructure.EMBANKMENT ->
                    if (delta > Spec.EMBANKMENT_TOLERANCE_MM) add(Map3DTrackIsolationIssue.FORMATION_GAP_NEEDS_RETAINING_WALL)
                Map3DTrackStructure.PLATFORM ->
                    if (delta > Spec.PLATFORM_TOLERANCE_MM) add(Map3DTrackIsolationIssue.PLATFORM_GAP_NEEDS_EDGE_TRIM)
                Map3DTrackStructure.BRIDGE ->
                    if (probe.visualStartMm > probe.authoritativeStartMm - Spec.BRIDGE_DECK_CLEARANCE_MM ||
                        probe.visualEndMm > probe.authoritativeEndMm - Spec.BRIDGE_DECK_CLEARANCE_MM
                    ) {
                        add(Map3DTrackIsolationIssue.BRIDGE_DECK_INTRUSION)
                    }
                Map3DTrackStructure.TUNNEL ->
                    if (probe.visualStartMm < probe.authoritativeStartMm + Spec.TUNNEL_COVER_MM ||
                        probe.visualEndMm < probe.authoritativeEndMm + Spec.TUNNEL_COVER_MM
                    ) {
                        add(Map3DTrackIsolationIssue.TUNNEL_COVER_EXPOSED)
                    }
            }
        }
        return Map3DTrackIsolationResult(
            id = probe.id,
            structure = probe.structure,
            // Truncated towards zero, as Swift divides.
            gradientPermille = (probe.authoritativeEndMm - probe.authoritativeStartMm) * 1_000 / probe.runMm,
            visualGradientPermille = (probe.visualEndMm - probe.visualStartMm) * 1_000 / probe.runMm,
            maxVisualDeltaMm = delta,
            issues = issues,
        )
    }

    // endregion

    // region 3. Tile load queue and worker reclamation

    fun simulate(scenario: Map3DTileLifecycleScenario): Map3DTileLifecycleResult {
        val cap = scenario.tier.maxConcurrentLoads
        val isGoverned = scenario.policy == Map3DTileLoadPolicy.GOVERNED
        val grace = Spec.WORKER_RECLAIM_GRACE_MS
        val scratch = Spec.DECODE_SCRATCH_BYTES_PER_WORKER

        var isInScene = true
        var generation = 0
        // Kotlin's own ArrayDeque, not a list: a list's removeFirst and removeLast are Java 21's, which older Android has not.
        val pending = ArrayDeque<Int>() // The generation of each queued tile, oldest first.
        val active = ArrayDeque<Int>() // The generation of each decoding tile, oldest first.
        val idle = ArrayDeque<Long>() // When each idle worker became idle.
        var installed = 0
        var discarded = 0
        var failed = 0
        var cancelled = 0
        var rejected = 0
        var peakActive = 0
        var peakWorkers = 0
        var isThrottled = false
        var isOutOfOrder = false
        var isDrained = false
        var drainMs: Long? = null
        var last = 0L

        fun enqueue(count: Int) {
            if (isInScene) pending.addAll(List(count) { generation }) else rejected += count
        }

        /** Takes the newest [count] tiles off the queue. */
        fun cancel(count: Int) {
            repeat(count) { pending.removeLast() }
            cancelled += count
        }

        for (event in scenario.events) {
            val now = event.atMs
            if (now < last) isOutOfOrder = true
            last = max(last, now)
            if (isGoverned) idle.removeAll { it + grace <= now }

            when (event.kind) {
                Map3DTileLoadEventKind.ENQUEUE -> enqueue(event.count)
                Map3DTileLoadEventKind.COMPLETE, Map3DTileLoadEventKind.DECODE_FAILURE ->
                    repeat(min(event.count, active.size)) {
                        val tileGeneration = active.removeFirst()
                        when {
                            event.kind == Map3DTileLoadEventKind.DECODE_FAILURE -> failed += 1
                            tileGeneration == generation && isInScene -> installed += 1
                            else -> discarded += 1
                        }
                        idle.addLast(now)
                    }
                Map3DTileLoadEventKind.CANCEL -> cancel(min(event.count, pending.size))
                Map3DTileLoadEventKind.SWITCH_TO_NEAR_VIEW -> {
                    cancel(pending.size)
                    enqueue(event.count)
                }
                Map3DTileLoadEventKind.FAST_CITY_SWITCH -> {
                    cancel(pending.size)
                    generation += 1
                    isInScene = true
                    enqueue(event.count)
                }
                Map3DTileLoadEventKind.EXIT_3D -> {
                    cancel(pending.size)
                    generation += 1
                    isInScene = false
                }
                Map3DTileLoadEventKind.ENTER_3D -> isInScene = true
                Map3DTileLoadEventKind.TICK -> Unit
            }

            // A waiting tile takes an idle worker before a new one is made.
            while (pending.isNotEmpty() && (!isGoverned || active.size < cap)) {
                active.addLast(pending.removeFirst())
                idle.removeLastOrNull()
            }
            if (pending.isNotEmpty()) isThrottled = true
            peakActive = max(peakActive, active.size)
            peakWorkers = max(peakWorkers, active.size + idle.size)
            val isEmpty = pending.isEmpty() && active.isEmpty()
            if (isEmpty && !isDrained) drainMs = now
            isDrained = isEmpty
        }

        val residual = active.size + idle.size
        val drainedAt = drainMs
        val issues = buildList {
            if (isOutOfOrder) add(Map3DTileLifecycleIssue.EVENTS_OUT_OF_ORDER)
            if (peakActive > cap) add(Map3DTileLifecycleIssue.CONCURRENCY_EXCEEDED)
            if (isDrained && drainedAt != null && last >= drainedAt + grace) {
                if (residual > 0) add(Map3DTileLifecycleIssue.WORKERS_RETAINED_AFTER_DRAIN)
                if (residual * scratch > 0) add(Map3DTileLifecycleIssue.BUFFERS_RETAINED_AFTER_DRAIN)
            }
            if (!isDrained) add(Map3DTileLifecycleIssue.NOT_DRAINED)
        }
        return Map3DTileLifecycleResult(
            id = scenario.id,
            tier = scenario.tier,
            cap = cap,
            peakActive = peakActive,
            peakWorkers = peakWorkers,
            peakBufferBytes = peakWorkers * scratch,
            throttled = isThrottled,
            installed = installed,
            discarded = discarded,
            failed = failed,
            cancelled = cancelled,
            rejected = rejected,
            drainMs = drainMs,
            residualWorkers = residual,
            residualBufferBytes = residual * scratch,
            issues = issues,
        )
    }

    // endregion

    // region Summary lines, the same as iOS's to the letter

    private fun line(subject: String, keys: List<String>, values: Map<String, Any?>): String =
        keys.joinToString(" ", prefix = "$subject ") { "$it=${values.getValue(it) ?: "-"}" }

    private fun list(issues: List<String>): String = issues.joinToString(",").ifEmpty { "none" }

    private fun yesNo(value: Boolean): String = if (value) "yes" else "no"

    fun summary(result: Map3DTerrainCompressionResult): String = line(
        result.id, terrainSummaryKeys,
        mapOf(
            "mode" to result.mode.rawValue, "reason" to result.reason.rawValue, "active" to result.activePatches,
            "payload" to result.storedPayloadBytes, "saved" to result.savedBytes, "permille" to result.savedPermille,
            "coast" to result.coastErrorMm, "steep" to result.steepSlopeErrorMm, "plain" to result.plainErrorMm,
            "edge" to result.edgeErrorMm, "tear" to result.edgeTearMm, "issues" to list(result.issues.map { it.rawValue }),
        ),
    )

    fun summary(result: Map3DTrackIsolationResult): String = line(
        result.id, trackSummaryKeys,
        mapOf(
            "structure" to result.structure.rawValue, "gradient" to result.gradientPermille,
            "visualGradient" to result.visualGradientPermille, "delta" to result.maxVisualDeltaMm,
            "issues" to list(result.issues.map { it.rawValue }), "hard" to yesNo(result.hardViolation),
        ),
    )

    fun summary(result: Map3DTileLifecycleResult): String = line(
        result.id, lifecycleSummaryKeys,
        mapOf(
            "tier" to result.tier.rawValue, "cap" to result.cap, "peakActive" to result.peakActive,
            "peakWorkers" to result.peakWorkers, "peakBuffer" to result.peakBufferBytes,
            "throttled" to yesNo(result.throttled), "installed" to result.installed,
            "discarded" to result.discarded, "failed" to result.failed, "cancelled" to result.cancelled,
            "rejected" to result.rejected, "drainMs" to result.drainMs,
            "residualWorkers" to result.residualWorkers, "residualBuffer" to result.residualBufferBytes,
            "issues" to list(result.issues.map { it.rawValue }),
        ),
    )

    /** The summary line of a terrain tile, track probe or lifecycle id; `null` for any other. */
    fun summary(forSubject: String): String? =
        Registry.terrainScenarios.firstOrNull { it.id == forSubject }?.let { summary(compress(it)) }
            ?: Registry.trackProbes.firstOrNull { it.id == forSubject }?.let { summary(verifyTrackProfileIsolation(it)) }
            ?: Registry.lifecycleScenarios.firstOrNull { it.id == forSubject }?.let { summary(simulate(it)) }

    // endregion

    // region 4. Standard cases

    fun evaluateStandardCases(): List<Map3DTerrainGovernorCaseOutcome> =
        Registry.standardCases.map { Map3DTerrainGovernorCaseOutcome(it, summary(forSubject = it.subject)) }

    // endregion
}
