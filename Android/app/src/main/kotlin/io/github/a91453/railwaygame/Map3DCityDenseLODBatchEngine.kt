package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DCityDenseLODBatchRegistry as Registry

/*
 * Decision 2072: the Android copy of iOS's decision 1512 engine
 * (Sources/GamePresentation/Map3DCityDenseLODBatchEngine.swift). It picks a dense
 * city building's distance tier (with hysteresis and the hero landmark's longer
 * reach), merges a frame's instances into batches per pass, counts the
 * triple-buffered instance ring's bytes, and holds the frame to its device's draw
 * call, triangle and ring budget, climbing the downgrade ladder until the frame
 * fits. Every number it uses comes from the registry; it writes none of its own.
 *
 * Where a sum or product does not fit 64 bits, Swift stops the app; here it is an
 * ArithmeticException, never a wrong answer.
 */

/**
 * One merged instanced draw: one pass, mesh, tier and material bucket, at most
 * [Map3DCityDenseLODBatchRegistry.MAX_INSTANCES_PER_BATCH] instances.
 */
internal data class Map3DCityDenseInstancedDrawBatch(
    val pass: Map3DCityDenseRenderPass,
    val meshAssetID: Long,
    val lodTier: Map3DCityDenseLODTier,
    val materialBucketID: Long,
    val instanceCount: Long,
    /** The batch's first instance in the frame's slot, in bytes (page aligned). */
    val byteOffset: Long,
)

/** One group already given its tier, ready to batch. */
internal data class Map3DCityDenseDrawItem(
    val pass: Map3DCityDenseRenderPass,
    val meshAssetID: Long,
    val lodTier: Map3DCityDenseLODTier,
    val materialBucketID: Long,
    val instanceCount: Long,
    val trianglesPerInstance: Long,
)

/** A frame's batches and what was turned away. */
internal data class Map3DCityDenseBatchPlan(
    /** In pass order, then by mesh, tier and material bucket. */
    val batches: List<Map3DCityDenseInstancedDrawBatch>,
    /** Items whose material bucket belongs to another pass. */
    val rejected: List<Map3DCityDenseDrawItem>,
    /** Triangles of the accepted, drawn items. */
    val triangles: Long,
    /** One ring slot: every batch rounded up to whole pages. */
    val frameBytes: Long,
    /** All ring slots. */
    val ringBytes: Long,
) {
    val rejectedInstances: Long get() = rejected.fold(0L) { sum, item -> Math.addExact(sum, item.instanceCount) }
}

/** The gate's word on one frame. */
internal data class Map3DCityDenseGateResult(
    val verdict: Map3DCityDenseBudgetVerdict,
    /** The ladder's steps this verdict calls for, in order. */
    val recommended: List<Map3DCityDenseDowngradeStep>,
)

/** A frame measured at one rung of the ladder. */
internal data class Map3DCityDenseFrameMeasure(
    val drawCalls: Long,
    val triangles: Long,
    val frameBytes: Long,
    val ringBytes: Long,
    val batches: Long,
    val verdict: Map3DCityDenseBudgetVerdict,
)

/** What a scenario's run gives. */
internal data class Map3DCityDenseScenarioOutcome(
    /** Instances at each tier before the ladder, nearest first. */
    val instancesPerTier: List<Long>,
    val rejectedInstances: Long,
    val initial: Map3DCityDenseFrameMeasure,
    val applied: List<Map3DCityDenseDowngradeStep>,
    val final: Map3DCityDenseFrameMeasure,
)

internal object Map3DCityDenseLODBatchEngine {
    // 1. The tier

    /** The distance from which a building is culled. */
    fun cullMeters(isHeroLandmark: Boolean): Long =
        if (isHeroLandmark) Registry.HERO_LANDMARK_CULL_METERS else Registry.FAR_MASSING_MAX_METERS

    /** The tier's range in metres, from the first up to but not including the second, which is null for `culled`. */
    fun range(
        tier: Map3DCityDenseLODTier,
        isHeroLandmark: Boolean,
        nearMaxMeters: Long = Registry.NEAR_DETAILED_MAX_METERS,
    ): Pair<Long, Long?> = when (tier) {
        Map3DCityDenseLODTier.NEAR_DETAILED -> 0L to nearMaxMeters
        Map3DCityDenseLODTier.MID_SIMPLIFIED -> nearMaxMeters to Registry.MID_SIMPLIFIED_MAX_METERS
        Map3DCityDenseLODTier.FAR_MASSING_BOX -> Registry.MID_SIMPLIFIED_MAX_METERS to cullMeters(isHeroLandmark)
        Map3DCityDenseLODTier.CULLED -> cullMeters(isHeroLandmark) to null
    }

    /** The tier by distance alone. */
    fun rawTier(
        distanceMeters: Long,
        isHeroLandmark: Boolean,
        nearMaxMeters: Long = Registry.NEAR_DETAILED_MAX_METERS,
    ): Map3DCityDenseLODTier {
        val d = maxOf(0, distanceMeters)
        return when {
            d < nearMaxMeters -> Map3DCityDenseLODTier.NEAR_DETAILED
            d < Registry.MID_SIMPLIFIED_MAX_METERS -> Map3DCityDenseLODTier.MID_SIMPLIFIED
            d < cullMeters(isHeroLandmark) -> Map3DCityDenseLODTier.FAR_MASSING_BOX
            else -> Map3DCityDenseLODTier.CULLED
        }
    }

    /**
     * The tier to draw at: the previous tier is kept while the distance is within
     * [Map3DCityDenseLODBatchRegistry.LOD_HYSTERESIS_METERS] of its range
     * (`lower - band <= d < upper + band`), else the tier by distance. A hero
     * landmark is never culled short of its reach.
     */
    fun evaluateTier(distanceMeters: Long, previousTier: Map3DCityDenseLODTier?, isHeroLandmark: Boolean): Map3DCityDenseLODTier {
        val d = maxOf(0, distanceMeters)
        var tier = rawTier(d, isHeroLandmark)
        if (previousTier != null && previousTier != tier) {
            val band = Registry.LOD_HYSTERESIS_METERS
            val (lower, upper) = range(previousTier, isHeroLandmark)
            if (d >= lower - band && (upper == null || d < upper + band)) tier = previousTier
        }
        if (isHeroLandmark && tier == Map3DCityDenseLODTier.CULLED && d < Registry.HERO_LANDMARK_CULL_METERS) {
            tier = Map3DCityDenseLODTier.FAR_MASSING_BOX
        }
        return tier
    }

    // 2. Batches and the ring

    /** [bytes] rounded up to a whole number of ring pages. */
    fun pageAligned(bytes: Long): Long {
        val page = Registry.RING_PAGE_ALIGNMENT_BYTES
        return (Math.addExact(bytes, page) - 1) / page * page
    }

    /** One batch's bytes in a ring slot. */
    fun batchBytes(instanceCount: Long): Long = pageAligned(Math.multiplyExact(instanceCount, Registry.INSTANCE_STRIDE_BYTES))

    /** Whether [item] may be drawn in its pass: its material bucket must belong to the same pass. */
    fun accepts(item: Map3DCityDenseDrawItem): Boolean = Registry.pass(ofMaterialBucket = item.materialBucketID) == item.pass

    private data class Key(val pass: Map3DCityDenseRenderPass, val mesh: Long, val tier: Map3DCityDenseLODTier, val material: Long)

    private val keyOrder = compareBy<Key>({ it.pass.rank }, { it.mesh }, { it.tier.rank }, { it.material })

    /**
     * Merges [items] by `(pass, meshAssetID, lodTier, materialBucketID)`, leaves
     * out culled items, turns away items of another pass's material, splits each
     * key into batches of at most
     * [Map3DCityDenseLODBatchRegistry.MAX_INSTANCES_PER_BATCH] and lays them out on
     * page boundaries.
     */
    fun batch(items: List<Map3DCityDenseDrawItem>): Map3DCityDenseBatchPlan {
        val totals = mutableMapOf<Key, Long>()
        val rejected = mutableListOf<Map3DCityDenseDrawItem>()
        var triangles = 0L
        for (item in items) {
            if (item.lodTier == Map3DCityDenseLODTier.CULLED || item.instanceCount <= 0) continue
            if (!accepts(item)) {
                rejected += item
                continue
            }
            val key = Key(item.pass, item.meshAssetID, item.lodTier, item.materialBucketID)
            totals[key] = Math.addExact(totals[key] ?: 0L, item.instanceCount)
            triangles = Math.addExact(triangles, Math.multiplyExact(item.instanceCount, item.trianglesPerInstance))
        }
        val batches = mutableListOf<Map3DCityDenseInstancedDrawBatch>()
        var offset = 0L
        for ((key, total) in totals.toSortedMap(keyOrder)) {
            var left = total
            while (left > 0) {
                val count = minOf(left, Registry.MAX_INSTANCES_PER_BATCH)
                batches += Map3DCityDenseInstancedDrawBatch(key.pass, key.mesh, key.tier, key.material, count, byteOffset = offset)
                offset = Math.addExact(offset, batchBytes(count))
                left -= count
            }
        }
        return Map3DCityDenseBatchPlan(
            batches = batches,
            rejected = rejected,
            triangles = triangles,
            frameBytes = offset,
            ringBytes = Math.multiplyExact(offset, Registry.TRIPLE_BUFFER_SLOT_COUNT),
        )
    }

    // 3. The budget gate

    /**
     * The verdict of a frame on [deviceClass]: over any hard limit (the ring's
     * included) is `exceededForceBoxFallback`, else over a soft limit is
     * `throttleLodBias`.
     */
    fun gate(deviceClass: Map3DCityDenseDeviceClass, drawCalls: Long, triangles: Long, ringBytes: Long): Map3DCityDenseGateResult {
        val budget = Registry.budget(deviceClass)
        val steps = Map3DCityDenseDowngradeStep.entries
        if (drawCalls > budget.maxDrawCallsHard || triangles > budget.maxTrianglesHard || ringBytes > budget.maxInstanceRingBytesHard) {
            return Map3DCityDenseGateResult(Map3DCityDenseBudgetVerdict.EXCEEDED_FORCE_BOX_FALLBACK, steps)
        }
        if (drawCalls > budget.maxDrawCallsSoft || triangles > budget.maxTrianglesSoft) {
            return Map3DCityDenseGateResult(Map3DCityDenseBudgetVerdict.THROTTLE_LOD_BIAS, steps.dropLast(1))
        }
        return Map3DCityDenseGateResult(Map3DCityDenseBudgetVerdict.WITHIN_BUDGET, emptyList())
    }

    // 4. A scenario

    /**
     * The tier of [group] with the first [level] steps of the ladder taken. The
     * ladder moves only opaque structures; trains and glass keep theirs.
     */
    fun tier(group: Map3DCityDenseInstanceGroup, level: Int): Map3DCityDenseLODTier {
        val base = evaluateTier(group.distanceMeters, group.previousTier, group.isHeroLandmark)
        if (group.pass != Map3DCityDenseRenderPass.OPAQUE_STRUCTURE || base == Map3DCityDenseLODTier.CULLED) return base
        if (level >= Map3DCityDenseDowngradeStep.entries.size) return Map3DCityDenseLODTier.FAR_MASSING_BOX
        if (level > Map3DCityDenseDowngradeStep.SHRINK_NEAR_RADIUS.ordinal && base == Map3DCityDenseLODTier.NEAR_DETAILED &&
            group.distanceMeters >= Registry.SHRUNK_NEAR_RADIUS_METERS
        ) {
            return Map3DCityDenseLODTier.FAR_MASSING_BOX
        }
        if (level > Map3DCityDenseDowngradeStep.DEMOTE_MID_TO_FAR_MASSING.ordinal && base == Map3DCityDenseLODTier.MID_SIMPLIFIED) {
            return Map3DCityDenseLODTier.FAR_MASSING_BOX
        }
        return base
    }

    /** The frame of [scenario] with the first [level] steps taken. */
    fun measure(scenario: Map3DCityDenseViewScenario, level: Int): Pair<Map3DCityDenseFrameMeasure, Map3DCityDenseBatchPlan> {
        val items = scenario.groups.map { group ->
            val tier = tier(group, level)
            Map3DCityDenseDrawItem(
                group.pass, group.meshAssetID, tier, group.materialBucketID, group.instanceCount, group.trianglesPerInstance(tier),
            )
        }
        val plan = batch(items)
        val drawCalls = Math.addExact(scenario.fixedDrawCalls, plan.batches.size.toLong())
        val triangles = Math.addExact(scenario.fixedTriangles, plan.triangles)
        val verdict = gate(scenario.deviceClass, drawCalls, triangles, plan.ringBytes).verdict
        return Map3DCityDenseFrameMeasure(
            drawCalls = drawCalls,
            triangles = triangles,
            frameBytes = plan.frameBytes,
            ringBytes = plan.ringBytes,
            batches = plan.batches.size.toLong(),
            verdict = verdict,
        ) to plan
    }

    /**
     * Runs [scenario]: measures it, then takes the ladder's steps one at a time
     * until it is within budget or no step is left.
     */
    fun run(scenario: Map3DCityDenseViewScenario): Map3DCityDenseScenarioOutcome {
        val perTier = MutableList(Map3DCityDenseLODTier.entries.size) { 0L }
        for (group in scenario.groups) {
            val rank = tier(group, level = 0).rank
            perTier[rank] = Math.addExact(perTier[rank], group.instanceCount)
        }
        val (initial, plan) = measure(scenario, level = 0)
        var final = initial
        var level = 0
        val steps = Map3DCityDenseDowngradeStep.entries
        while (final.verdict != Map3DCityDenseBudgetVerdict.WITHIN_BUDGET && level < steps.size) {
            level += 1
            final = measure(scenario, level).first
        }
        return Map3DCityDenseScenarioOutcome(perTier, plan.rejectedInstances, initial, applied = steps.take(level), final = final)
    }

    // 5. The verbatim strings

    fun list(steps: List<Map3DCityDenseDowngradeStep>): String = if (steps.isEmpty()) "none" else steps.joinToString(",") { it.rawValue }

    /** A scenario's run as one line, compared verbatim with its `expected`. */
    fun summary(outcome: Map3DCityDenseScenarioOutcome): String {
        val tiers = listOf("near", "mid", "far", "culled").zip(outcome.instancesPerTier).joinToString(",") { (name, count) -> "$name:$count" }
        val a = outcome.initial
        val b = outcome.final
        return "tiers=$tiers;batches=${a.batches};drawCalls=${a.drawCalls};triangles=${a.triangles}" +
            ";frameBytes=${a.frameBytes};ringBytes=${a.ringBytes};rejected=${outcome.rejectedInstances}" +
            ";verdict=${a.verdict.rawValue};applied=${list(outcome.applied)};final=${b.verdict.rawValue}" +
            ";finalDrawCalls=${b.drawCalls};finalTriangles=${b.triangles};finalRingBytes=${b.ringBytes}"
    }

    /** A standard case's result as one line, compared verbatim with its `expected`. */
    fun outcome(check: Map3DCityDenseVerificationCase): String = when (check.kind) {
        Map3DCityDenseCaseKind.LOD_TIER -> "tier=${tier(check).rawValue}"
        Map3DCityDenseCaseKind.BATCH_SPLIT -> {
            val batches = plan(check).batches
            "batches=${batches.size};sizes=${batches.joinToString(",") { "${it.instanceCount}" }}"
        }
        Map3DCityDenseCaseKind.RING_BYTES -> plan(check).let { "frameBytes=${it.frameBytes};ringBytes=${it.ringBytes}" }
        Map3DCityDenseCaseKind.CROSS_PASS_MIX -> plan(check).let {
            "batches=${it.batches.size};rejectedItems=${it.rejected.size};rejectedInstances=${it.rejectedInstances}"
        }
        Map3DCityDenseCaseKind.BUDGET_GATE -> {
            val result = gate(check.deviceClass, check.drawCalls, check.triangles, check.ringBytes)
            "verdict=${result.verdict.rawValue};recommended=${list(result.recommended)}"
        }
    }

    private fun tier(check: Map3DCityDenseVerificationCase) =
        evaluateTier(check.distanceMeters, check.previousTier, check.isHeroLandmark)

    private fun plan(check: Map3DCityDenseVerificationCase) = batch(
        listOf(
            Map3DCityDenseDrawItem(
                check.pass, meshAssetID = 1, tier(check), check.materialBucketID, check.instanceCount, trianglesPerInstance = 1,
            ),
        ),
    )

    /**
     * Every scenario and case whose result is not its `expected`, as
     * `id: got … expected …`; empty when all match. iOS's takes no tables: here a
     * test may pass wrong ones to see them named.
     */
    fun mismatches(
        scenarios: List<Map3DCityDenseViewScenario> = Registry.scenarios,
        cases: List<Map3DCityDenseVerificationCase> = Registry.cases,
    ): List<String> {
        val answers = scenarios.map { Triple(it.id, summary(run(it)), it.expected) } + cases.map { Triple(it.id, outcome(it), it.expected) }
        return answers.filter { (_, got, expected) -> got != expected }.map { (id, got, expected) -> "$id: got $got expected $expected" }
    }
}
