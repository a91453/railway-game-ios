package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.roundToInt

/*
 * Decision 2474: dynamic car counts (1–16 cars) for Android's live 3D train
 * consists. Replaces the fixed 4-car pool creation in `FilamentMap3D` so
 * 1-car railcars allocate 1 entity instead of 4 and 6/8/12/16-car consists
 * render their full formation without truncation, while keeping per-frame
 * Filament entity creation bounded and triangle counts exact.
 *
 * Pure Kotlin (zero `android.*` imports), so every invariant runs on the JVM.
 */

/** Smallest valid car count for a live 3D train consist (single-car railcar / locomotive). */
internal const val MIN_LIVE_CONSIST_CARS = 1

/** Fallback car count when neither poses nor frame metadata give a valid positive count. */
internal const val DEFAULT_LIVE_CONSIST_CARS = 4

/** Largest car count for a live 3D train consist (covers up to 16-car Tokaido Shinkansen). */
internal const val MAX_LIVE_CONSIST_CARS = 16

/** Default car-to-car pitch (metres) used when frame pitch is missing or non-finite. */
internal const val DEFAULT_LIVE_CAR_PITCH_METRES = 20.5f

/** Minimum car pitch (metres) in straight fallback placement so bundled ~20 m models do not overlap. */
internal const val MIN_STRAIGHT_CAR_PITCH_METRES = 18.0f

/** Upper sanity bound on car pitch (metres) so corrupted frame metadata cannot overflow reach math. */
internal const val MAX_CAR_PITCH_METRES = 40.0f

/**
 * Maximum new Filament car entities created across all live pools in one frame.
 * Matches the historical worst case of [TRAIN_MODELS_MADE_PER_FRAME] (16) × 4 cars = 64,
 * preventing frame drops when many 12-car or 16-car consists enter view at once.
 */
internal const val MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME =
    TRAIN_MODELS_MADE_PER_FRAME * DEFAULT_LIVE_CONSIST_CARS

/**
 * Entity-reuse plan for resizing one consist from its current [EntityResizePlan.slots] to a new
 * car count. Every valid existing entity ID appears either once in [slots] or once in [destroy],
 * never both and never lost.
 */
internal class EntityResizePlan(
    /** One entry per target car: an existing entity ID to reuse, or [NEW_ENTITY] to allocate. */
    val slots: IntArray,
    /** Existing entity IDs no longer needed; callers must unmount boards before destroying them. */
    val destroy: IntArray,
    /** Number of entries in [slots] equal to [NEW_ENTITY]. */
    val createdCount: Int,
) {
    companion object {
        /** Sentinel matching Filament's null entity ID (valid Filament entities are never 0). */
        const val NEW_ENTITY = 0
    }
}

/** Summary of work performed during one frame's live-pool reconciliation. */
internal data class PoolReconcileStats(
    val createdCarEntities: Int,
    val createdConsists: Int,
    val resizedConsists: Int,
    val destroyedConsists: Int,
) {
    companion object {
        val NO_OP = PoolReconcileStats(
            createdCarEntities = 0,
            createdConsists = 0,
            resizedConsists = 0,
            destroyedConsists = 0,
        )
    }
}

/**
 * Pure Kotlin sizing, orientation, reach and entity-reuse helpers for live 3D train consists
 * (decision 2474).
 */
internal object DynamicConsistSizing {
    /**
     * Target car count for one live train: prefers [posesCount] when `> 0`, otherwise rounds
     * finite positive [frameCars], clamped to `[MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS]`.
     * Non-finite, zero, or negative inputs fall back to [DEFAULT_LIVE_CONSIST_CARS].
     */
    fun desiredCars(posesCount: Int, frameCars: Float): Int {
        if (posesCount > 0) return posesCount.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        if (!frameCars.isFinite() || frameCars <= 0f) return DEFAULT_LIVE_CONSIST_CARS
        if (frameCars >= MAX_LIVE_CONSIST_CARS.toFloat()) return MAX_LIVE_CONSIST_CARS
        val rounded = frameCars.roundToInt()
        return if (rounded <= 0) {
            DEFAULT_LIVE_CONSIST_CARS
        } else {
            rounded.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        }
    }

    /**
     * Whether car [carIndex] of a [cars]-car consist is rotated 180° in straight fallback
     * placement. A single-car train ([cars] == 1) always faces forward; a set with its own tail
     * mesh ([hasOwnTail]) already orients its rear car backwards.
     */
    fun straightCarFlipped(carIndex: Int, cars: Int, hasOwnTail: Boolean): Boolean =
        cars > 1 && carIndex == cars - 1 && !hasOwnTail

    /**
     * Whether model [entity] of an [entityCount]-model consist is rotated 180° when placed from
     * per-car poses. A set with its own tail mesh keeps its rear car unflipped only when
     * [entityCount] > 1 (a 1-car consist uses its cab mesh, not its tail mesh).
     */
    fun poseCarFlipped(
        entity: Int,
        entityCount: Int,
        poseCount: Int,
        pose: CarPose3DV1,
        hasOwnTail: Boolean,
    ): Boolean {
        val isOwnTail = entityCount > 1 && entity == entityCount - 1 && hasOwnTail
        return !isOwnTail && carPoseFlippedFor(entity, entityCount, poseCount, pose)
    }

    /**
     * Finite, bounded car pitch (metres) for straight fallback placement. Guards against `NaN`,
     * `Infinity`, zero, negative, or outlandishly large frame values.
     */
    fun safeStraightCarPitch(
        framePitch: Float,
        fallbackPitch: Float = DEFAULT_LIVE_CAR_PITCH_METRES,
    ): Float {
        val safeFallback = if (fallbackPitch.isFinite() && fallbackPitch > 0f) {
            fallbackPitch.coerceIn(MIN_STRAIGHT_CAR_PITCH_METRES, MAX_CAR_PITCH_METRES)
        } else {
            DEFAULT_LIVE_CAR_PITCH_METRES
        }
        if (!framePitch.isFinite() || framePitch <= 0f) return safeFallback
        return framePitch.coerceIn(MIN_STRAIGHT_CAR_PITCH_METRES, MAX_CAR_PITCH_METRES)
    }

    /**
     * Safe upper bound on how far (metres) a consist's cars extend from its head, used to cull
     * destination boards without dropping tail cars of 12-car / 16-car trains and without letting
     * `NaN` or `Infinity` corrupt reach comparisons.
     */
    fun consistReachLengthMetres(
        drawnCars: Int,
        frameCars: Float,
        fallbackPitch: Float = DEFAULT_LIVE_CAR_PITCH_METRES,
        framePitch: Float = Float.NaN,
    ): Float {
        val safeDrawn = drawnCars.coerceIn(0, MAX_LIVE_CONSIST_CARS)
        val safeFrameCars = if (frameCars.isFinite() && frameCars > 0f) {
            minOf(frameCars, MAX_LIVE_CONSIST_CARS.toFloat())
        } else {
            0f
        }
        val cars = maxOf(safeDrawn.toFloat(), safeFrameCars)
        val basePitch = if (fallbackPitch.isFinite() && fallbackPitch > 0f) {
            fallbackPitch.coerceAtMost(MAX_CAR_PITCH_METRES)
        } else {
            DEFAULT_LIVE_CAR_PITCH_METRES
        }
        val pitch = if (framePitch.isFinite() && framePitch > 0f) {
            maxOf(basePitch, framePitch.coerceAtMost(MAX_CAR_PITCH_METRES))
        } else {
            basePitch
        }
        return cars * pitch
    }

    /**
     * Exact number of new car entities that must be created to resize a consist from [oldCars]
     * to [newCars] while reusing every existing entity whose [WornTrainModels.Car] role still
     * appears in the target formation.
     */
    fun newEntitiesNeeded(
        oldCars: Int,
        newCars: Int,
        hasMiddle: Boolean,
        hasTail: Boolean,
    ): Int {
        val safeOld = oldCars.coerceAtLeast(0)
        val safeNew = newCars.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        if (safeOld == safeNew) return 0
        var oldCab = 0
        var oldMid = 0
        var oldTail = 0
        for (i in 0 until safeOld) {
            when (WornTrainModels.carAt(i, safeOld, hasMiddle, hasTail)) {
                WornTrainModels.Car.CAB -> oldCab++
                WornTrainModels.Car.MIDDLE -> oldMid++
                WornTrainModels.Car.TAIL -> oldTail++
            }
        }
        var newCab = 0
        var newMid = 0
        var newTail = 0
        for (i in 0 until safeNew) {
            when (WornTrainModels.carAt(i, safeNew, hasMiddle, hasTail)) {
                WornTrainModels.Car.CAB -> newCab++
                WornTrainModels.Car.MIDDLE -> newMid++
                WornTrainModels.Car.TAIL -> newTail++
            }
        }
        return maxOf(0, newCab - oldCab) + maxOf(0, newMid - oldMid) + maxOf(0, newTail - oldTail)
    }

    /**
     * Largest car count between [oldCars] and [targetCars] reachable from [oldCars] while creating
     * at most [maxNewEntities] new car entities. Used only when a tight custom per-frame budget
     * cannot fund the full jump in a single frame so forward progress is still guaranteed.
     */
    fun largestAffordableCars(
        oldCars: Int,
        targetCars: Int,
        maxNewEntities: Int,
        hasMiddle: Boolean,
        hasTail: Boolean,
    ): Int {
        val safeOld = oldCars.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        val safeTarget = targetCars.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        val budget = maxNewEntities.coerceAtLeast(0)
        if (safeTarget <= safeOld) {
            return if (newEntitiesNeeded(safeOld, safeTarget, hasMiddle, hasTail) <= budget) safeTarget else safeOld
        }
        for (candidate in safeTarget downTo safeOld + 1) {
            if (newEntitiesNeeded(safeOld, candidate, hasMiddle, hasTail) <= budget) {
                return candidate
            }
        }
        return safeOld
    }

    /**
     * Builds an [EntityResizePlan] that maps [oldEntities] onto [newCars] slots by matching each
     * car's [WornTrainModels.Car] role in order (preserving front/rear cab and leading middle
     * entities so mounted destination boards remain stable when growing). Any unmatched non-zero
     * entity is placed in [EntityResizePlan.destroy].
     */
    fun planEntityResize(
        oldEntities: IntArray,
        newCars: Int,
        hasMiddle: Boolean,
        hasTail: Boolean,
    ): EntityResizePlan {
        val targetCars = newCars.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        val oldCars = oldEntities.size
        val cabQueue = IntArray(oldCars)
        val midQueue = IntArray(oldCars)
        val tailQueue = IntArray(oldCars)
        var cabCount = 0
        var midCount = 0
        var tailCount = 0
        for (i in 0 until oldCars) {
            val entity = oldEntities[i]
            if (entity == EntityResizePlan.NEW_ENTITY) continue
            when (WornTrainModels.carAt(i, oldCars, hasMiddle, hasTail)) {
                WornTrainModels.Car.CAB -> cabQueue[cabCount++] = entity
                WornTrainModels.Car.MIDDLE -> midQueue[midCount++] = entity
                WornTrainModels.Car.TAIL -> tailQueue[tailCount++] = entity
            }
        }
        var cabHead = 0
        var midHead = 0
        var tailHead = 0
        val slots = IntArray(targetCars)
        var created = 0
        for (i in 0 until targetCars) {
            val reused = when (WornTrainModels.carAt(i, targetCars, hasMiddle, hasTail)) {
                WornTrainModels.Car.CAB -> if (cabHead < cabCount) cabQueue[cabHead++] else EntityResizePlan.NEW_ENTITY
                WornTrainModels.Car.MIDDLE -> if (midHead < midCount) midQueue[midHead++] else EntityResizePlan.NEW_ENTITY
                WornTrainModels.Car.TAIL -> if (tailHead < tailCount) tailQueue[tailHead++] else EntityResizePlan.NEW_ENTITY
            }
            slots[i] = reused
            if (reused == EntityResizePlan.NEW_ENTITY) created++
        }
        val leftoverCount = (cabCount - cabHead) + (midCount - midHead) + (tailCount - tailHead)
        val destroy = IntArray(leftoverCount)
        var out = 0
        while (cabHead < cabCount) destroy[out++] = cabQueue[cabHead++]
        while (midHead < midCount) destroy[out++] = midQueue[midHead++]
        while (tailHead < tailCount) destroy[out++] = tailQueue[tailHead++]
        return EntityResizePlan(slots = slots, destroy = destroy, createdCount = created)
    }
}

/**
 * Pure Kotlin coordinator that matches this frame's drawn trains to pooled consists, reorders
 * active consists to the front of each kind's pool, evicts idle consists past [targets], resizes
 * mismatched consists in-place, and paces new car-entity allocations within [maxNewCarEntities].
 *
 * Reuses its small scratch arrays between frames so steady-state frames perform zero allocations.
 */
internal class DynamicConsistPoolCoordinator(private val kindCount: Int) {
    init {
        require(kindCount > 0) { "kindCount must be positive" }
    }

    private val fastCursor = IntArray(kindCount)
    private val demandCounts = IntArray(kindCount)
    private val demandOffsets = IntArray(kindCount)
    private val demandWrite = IntArray(kindCount)
    private val maxActiveCars = IntArray(kindCount)
    private val serveLimits = IntArray(kindCount)
    private val kindCursor = IntArray(kindCount)
    private val kindStopped = BooleanArray(kindCount)
    private var flatDemandTrainIds = LongArray(0)
    private var flatDemandCars = IntArray(0)

    /**
     * Reconciles [pools] against this frame's priority-ordered demands (`0 until drawnCount`) and
     * per-kind pool caps [targets] (from [pooledModelTargets]).
     *
     * Guarantees:
     * - No consist is dropped without calling [destroy];
     * - After return, `pools[kind].size <= targets[kind]` for every kind (provided
     *   `targets[kind] >= 0`);
     * - The first `min(demandCount, pools[kind].size)` entries of `pools[kind]` correspond in
     *   order to that kind's demands in `0 until drawnCount`;
     * - Total newly created car entities across all kinds never exceeds [maxNewCarEntities].
     */
    fun <C : Any> reconcile(
        pools: Array<ArrayList<C>>,
        targets: IntArray,
        drawnCount: Int,
        drawnKinds: IntArray,
        drawnTrainIds: LongArray,
        drawnCars: IntArray,
        kindAvailable: (kind: Int) -> Boolean,
        hasMiddle: (kind: Int) -> Boolean,
        hasTail: (kind: Int) -> Boolean,
        carsOf: (consist: C) -> Int,
        trainIdOf: (consist: C) -> Long,
        create: (kind: Int, cars: Int) -> C,
        resize: (kind: Int, consist: C, newCars: Int) -> C,
        destroy: (kind: Int, consist: C) -> Unit,
        maxNewCarEntities: Int = MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME,
    ): PoolReconcileStats {
        require(pools.size == kindCount && targets.size == kindCount) {
            "pools (${pools.size}) and targets (${targets.size}) must match kindCount ($kindCount)"
        }
        val safeDrawn = drawnCount.coerceIn(0, minOf(drawnKinds.size, drawnTrainIds.size, drawnCars.size))

        // Zero-allocation steady-state fast path: nothing to evict, grow, reorder, or resize.
        if (isSteadyState(pools, targets, safeDrawn, drawnKinds, drawnTrainIds, drawnCars, kindAvailable, carsOf, trainIdOf)) {
            return PoolReconcileStats.NO_OP
        }

        demandCounts.fill(0)
        maxActiveCars.fill(0)
        var totalDemands = 0
        for (place in 0 until safeDrawn) {
            val kind = drawnKinds[place]
            if (kind !in 0 until kindCount || !kindAvailable(kind)) continue
            val cars = drawnCars[place].coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
            demandCounts[kind] += 1
            if (cars > maxActiveCars[kind]) maxActiveCars[kind] = cars
            totalDemands += 1
        }
        if (flatDemandTrainIds.size < totalDemands) {
            flatDemandTrainIds = LongArray(totalDemands)
            flatDemandCars = IntArray(totalDemands)
        }
        var offset = 0
        var anyKindGrew = false
        for (kind in 0 until kindCount) {
            demandOffsets[kind] = offset
            demandWrite[kind] = offset
            offset += demandCounts[kind]
            if (demandCounts[kind] > pools[kind].size) anyKindGrew = true
        }
        for (place in 0 until safeDrawn) {
            val kind = drawnKinds[place]
            if (kind !in 0 until kindCount || !kindAvailable(kind)) continue
            val writeAt = demandWrite[kind]++
            flatDemandTrainIds[writeAt] = drawnTrainIds[place]
            flatDemandCars[writeAt] = drawnCars[place].coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        }

        var remainingCarBudget = maxNewCarEntities.coerceAtLeast(0)
        var createdCarEntities = 0
        var createdConsists = 0
        var resizedConsists = 0
        var destroyedConsists = 0

        val matchedByKind = Array(kindCount) { IntArray(0) }
        val usedByKind = Array(kindCount) { BooleanArray(0) }
        val evictedByKind = Array(kindCount) { BooleanArray(0) }
        val nextPools = Array(kindCount) { ArrayList<C>() }

        // Phase 1: match existing consists to each kind's demands and evict excess idle consists
        // past targets[kind] before allocating anything new.
        for (kind in 0 until kindCount) {
            val pool = pools[kind]
            val available = kindAvailable(kind)
            val targetCount = if (available) targets[kind].coerceAtLeast(0) else 0
            val pCount = pool.size
            val dCount = if (available) demandCounts[kind] else 0
            val serveLimit = minOf(dCount, targetCount)
            serveLimits[kind] = serveLimit
            val matched = IntArray(serveLimit) { -1 }
            val used = BooleanArray(pCount)
            val evicted = BooleanArray(pCount)
            matchedByKind[kind] = matched
            usedByKind[kind] = used
            evictedByKind[kind] = evicted

            if (serveLimit > 0 && pCount > 0) {
                val base = demandOffsets[kind]
                val mid = hasMiddle(kind)
                val tail = hasTail(kind)

                // Pass 1: exact trainId + exact car count (preserves entity IDs and mounted boards).
                for (d in 0 until serveLimit) {
                    val wantId = flatDemandTrainIds[base + d]
                    if (wantId < 0L) continue
                    val wantCars = flatDemandCars[base + d]
                    for (p in 0 until pCount) {
                        if (!used[p] && trainIdOf(pool[p]) == wantId && carsOf(pool[p]) == wantCars) {
                            matched[d] = p
                            used[p] = true
                            break
                        }
                    }
                }
                // Pass 2: exact car count (zero entity creation or destruction).
                for (d in 0 until serveLimit) {
                    if (matched[d] >= 0) continue
                    val wantCars = flatDemandCars[base + d]
                    for (p in 0 until pCount) {
                        if (!used[p] && carsOf(pool[p]) == wantCars) {
                            matched[d] = p
                            used[p] = true
                            break
                        }
                    }
                }
                // Pass 3: closest existing consist (fewest new entities, then same trainId, then smallest delta).
                for (d in 0 until serveLimit) {
                    if (matched[d] >= 0) continue
                    val wantId = flatDemandTrainIds[base + d]
                    val wantCars = flatDemandCars[base + d]
                    var bestP = -1
                    var bestCost = Int.MAX_VALUE
                    var bestAffinity = Int.MAX_VALUE
                    var bestDelta = Int.MAX_VALUE
                    for (p in 0 until pCount) {
                        if (used[p]) continue
                        val oldCars = carsOf(pool[p])
                        val cost = DynamicConsistSizing.newEntitiesNeeded(oldCars, wantCars, mid, tail)
                        val affinity = if (wantId >= 0L && trainIdOf(pool[p]) == wantId) 0 else 1
                        val delta = abs(oldCars - wantCars)
                        if (cost < bestCost ||
                            (cost == bestCost && affinity < bestAffinity) ||
                            (cost == bestCost && affinity == bestAffinity && delta < bestDelta)
                        ) {
                            bestP = p
                            bestCost = cost
                            bestAffinity = affinity
                            bestDelta = delta
                        }
                    }
                    if (bestP >= 0) {
                        matched[d] = bestP
                        used[bestP] = true
                    }
                }
            }

            // Evict excess idle consists above targetCount immediately.
            var toEvict = pCount - targetCount
            if (toEvict > 0) {
                for (p in pCount - 1 downTo 0) {
                    if (toEvict == 0) break
                    if (!used[p]) {
                        destroy(kind, pool[p])
                        evicted[p] = true
                        destroyedConsists += 1
                        toEvict -= 1
                    }
                }
                // Defensive guard if a caller ever passes targetCount < matchedCount.
                for (d in serveLimit - 1 downTo 0) {
                    if (toEvict == 0) break
                    val p = matched[d]
                    if (p >= 0 && !evicted[p]) {
                        destroy(kind, pool[p])
                        evicted[p] = true
                        matched[d] = -1
                        destroyedConsists += 1
                        toEvict -= 1
                    }
                }
            }
        }

        // Phase 2: fulfill active demands in global priority order (followed train & nearest first).
        kindCursor.fill(0)
        kindStopped.fill(false)
        var anyActiveDeferred = false

        fun resizeWithinBudget(kind: Int, consist: C, wantCars: Int): C {
            val oldCars = carsOf(consist)
            if (oldCars == wantCars) return consist
            val mid = hasMiddle(kind)
            val tail = hasTail(kind)
            val cost = DynamicConsistSizing.newEntitiesNeeded(oldCars, wantCars, mid, tail)
            if (cost == 0) {
                resizedConsists += 1
                return resize(kind, consist, wantCars)
            }
            if (cost <= remainingCarBudget) {
                remainingCarBudget -= cost
                createdCarEntities += cost
                resizedConsists += 1
                return resize(kind, consist, wantCars)
            }
            if (createdCarEntities == 0 && remainingCarBudget > 0) {
                val stepCars = DynamicConsistSizing.largestAffordableCars(oldCars, wantCars, remainingCarBudget, mid, tail)
                if (stepCars != oldCars) {
                    val stepCost = DynamicConsistSizing.newEntitiesNeeded(oldCars, stepCars, mid, tail)
                    remainingCarBudget -= stepCost
                    createdCarEntities += stepCost
                    resizedConsists += 1
                    if (stepCars != wantCars) anyActiveDeferred = true
                    return resize(kind, consist, stepCars)
                }
            }
            anyActiveDeferred = true
            return consist
        }

        for (place in 0 until safeDrawn) {
            val kind = drawnKinds[place]
            if (kind !in 0 until kindCount || !kindAvailable(kind)) continue
            val d = kindCursor[kind]
            val limit = serveLimits[kind]
            if (d >= limit || kindStopped[kind]) {
                if (d < demandCounts[kind]) anyActiveDeferred = true
                continue
            }
            val wantCars = drawnCars[place].coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
            val matched = matchedByKind[kind]
            val pool = pools[kind]
            val p = matched[d]
            if (p >= 0) {
                matched[d] = -1
                nextPools[kind].add(resizeWithinBudget(kind, pool[p], wantCars))
                kindCursor[kind] = d + 1
            } else {
                if (wantCars <= remainingCarBudget) {
                    val created = create(kind, wantCars)
                    remainingCarBudget -= wantCars
                    createdCarEntities += wantCars
                    createdConsists += 1
                    nextPools[kind].add(created)
                    kindCursor[kind] = d + 1
                } else if (createdCarEntities == 0 && remainingCarBudget > 0) {
                    val partialCars = remainingCarBudget.coerceIn(MIN_LIVE_CONSIST_CARS, wantCars)
                    val created = create(kind, partialCars)
                    remainingCarBudget -= partialCars
                    createdCarEntities += partialCars
                    createdConsists += 1
                    if (partialCars != wantCars) anyActiveDeferred = true
                    nextPools[kind].add(created)
                    kindCursor[kind] = d + 1
                } else {
                    // Budget exhausted for a new consist: steal the lowest-priority matched consist
                    // from a later demand of the same kind so this higher-priority train is still drawn.
                    var stolenSlot = -1
                    for (d2 in limit - 1 downTo d + 1) {
                        if (matched[d2] >= 0) {
                            stolenSlot = d2
                            break
                        }
                    }
                    if (stolenSlot >= 0) {
                        val stolenP = matched[stolenSlot]
                        matched[stolenSlot] = -1
                        nextPools[kind].add(resizeWithinBudget(kind, pool[stolenP], wantCars))
                        kindCursor[kind] = d + 1
                        anyActiveDeferred = true
                    } else {
                        kindStopped[kind] = true
                        anyActiveDeferred = true
                    }
                }
            }
        }

        // Phase 3: reattach surviving idle consists (never leaking any entity), commit pools, and
        // optionally pre-warm step-padded spares with leftover car-entity budget.
        for (kind in 0 until kindCount) {
            val pool = pools[kind]
            val next = nextPools[kind]
            val matched = matchedByKind[kind]
            val used = usedByKind[kind]
            val evicted = evictedByKind[kind]
            // Any consist still referenced in matched (defensive) + surviving unused idle consists.
            for (d in matched.indices) {
                val p = matched[d]
                if (p >= 0 && !evicted[p]) {
                    next.add(pool[p])
                }
            }
            for (p in pool.indices) {
                if (!used[p] && !evicted[p]) {
                    next.add(pool[p])
                }
            }
            pool.clear()
            pool.addAll(next)
        }

        if (anyKindGrew && !anyActiveDeferred && remainingCarBudget > 0) {
            for (kind in 0 until kindCount) {
                if (!kindAvailable(kind) || demandCounts[kind] <= 0) continue
                val pool = pools[kind]
                val targetCount = targets[kind].coerceAtLeast(0)
                if (pool.size >= targetCount) continue
                val spareCars = maxActiveCars[kind].coerceIn(MIN_LIVE_CONSIST_CARS, DEFAULT_LIVE_CONSIST_CARS)
                while (pool.size < targetCount && remainingCarBudget >= spareCars) {
                    pool.add(create(kind, spareCars))
                    remainingCarBudget -= spareCars
                    createdCarEntities += spareCars
                    createdConsists += 1
                }
            }
        }

        return PoolReconcileStats(
            createdCarEntities = createdCarEntities,
            createdConsists = createdConsists,
            resizedConsists = resizedConsists,
            destroyedConsists = destroyedConsists,
        )
    }

    private fun <C : Any> isSteadyState(
        pools: Array<ArrayList<C>>,
        targets: IntArray,
        safeDrawn: Int,
        drawnKinds: IntArray,
        drawnTrainIds: LongArray,
        drawnCars: IntArray,
        kindAvailable: (kind: Int) -> Boolean,
        carsOf: (consist: C) -> Int,
        trainIdOf: (consist: C) -> Long,
    ): Boolean {
        for (kind in 0 until kindCount) {
            val size = pools[kind].size
            if (size > targets[kind].coerceAtLeast(0)) return false
            if (!kindAvailable(kind) && size > 0) return false
        }
        fastCursor.fill(0)
        for (place in 0 until safeDrawn) {
            val kind = drawnKinds[place]
            if (kind !in 0 until kindCount || !kindAvailable(kind)) continue
            val slot = fastCursor[kind]
            val pool = pools[kind]
            if (slot >= pool.size) return false
            val consist = pool[slot]
            val wantCars = drawnCars[place].coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
            if (carsOf(consist) != wantCars) return false
            val wantId = drawnTrainIds[place]
            if (wantId >= 0L && trainIdOf(consist) != wantId) return false
            fastCursor[kind] = slot + 1
        }
        return true
    }
}
