package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DCoastUnderpassRegistry as R

/*
 * Decision 2051: iOS's `Map3DCoastUnderpassEngine` (decision 1509): the integer
 * rules over [Map3DCoastUnderpassRegistry]. Every function is pure, with no Android
 * in it, so the same inputs print the same digest line here, on iOS and in
 * `tools/map3d-preview/coast_underpass_elevation_audit.py`.
 *
 * Where a sum or product does not fit 64 bits, Swift stops the app; here it is an
 * ArithmeticException, never a wrong answer.
 *
 * Nothing on the 3D map asks it yet: decision 2051 says how that is to come.
 */

/** What can be wrong with a coast water sample. */
internal enum class Map3DCoastDatumIssue(val rawValue: String) {
    EMPTY_SHORE("emptyShore"),
}

/** A water sample put on the datum. */
internal data class Map3DCoastDatumResult(
    val levelMM: Long,
    val faultCornersDropped: Int,
    val clampedToSea: Boolean,
    val tideSnapped: Boolean,
    val issues: List<Map3DCoastDatumIssue>,
)

/** What can be wrong with an underpass, in the order they are reported. */
internal enum class Map3DUnderpassIssue(val rawValue: String) {
    INVALID_GEOMETRY("invalidGeometry"),
    CLEARANCE_CONFLICT("clearanceConflict"),
    FLOOD_RISK_UNPROTECTED("floodRiskUnprotected"),
    FREEBOARD_VIOLATION("freeboardViolation"),
    RAMP_TOO_STEEP("rampTooSteep"),
}

/** An underpass checked. */
internal data class Map3DUnderpassResult(
    val headroomMM: Long,
    val requiredStackMM: Long,
    /** Local water plus the tide band; null when no water is near. */
    val floodLineMM: Long?,
    val steepestRampPermille: Long,
    val issues: List<Map3DUnderpassIssue>,
)

/** How a pier keeps off a carriageway, most preferred first. */
internal enum class Map3DPierAvoidanceStrategy(val rawValue: String) {
    KEEP_IN_PLACE("keepInPlace"),
    SLIDE_ALONG_SPAN("slideAlongSpan"),
    HAMMERHEAD_ASIDE("hammerheadAside"),
    PORTAL_FRAME("portalFrame"),
    COLLISION_BLOCKED("collisionBlocked"),
}

/** A pier's way off the carriageway. */
internal data class Map3DPierAvoidanceResult(
    val intrusionMM: Long,
    val strategy: Map3DPierAvoidanceStrategy,
    val slideMM: Long,
    val offsetMM: Long,
    val portalSpanMM: Long,
)

/** Whether two piers stand as one. */
internal enum class Map3DPierMergeVerdict(val rawValue: String) {
    MERGE("merge"),
    TOO_CLOSE("tooClose"),
    TOO_FAR("tooFar"),
    NOT_PARALLEL("notParallel"),

    /** A railway's pier and a road's are never one pier. */
    RAILWAY_AND_ROAD_MERGE_FORBIDDEN("railwayAndRoadMergeForbidden"),

    /** Two railway piers: decision 1417's viaduct rules decide. */
    RAILWAY_PAIR_DEFERRED_TO_DECISION1417("railwayPairDeferredToDecision1417"),
}

/** What can be wrong with a row of the handoff index, in the order a row's issues are reported. */
internal enum class Map3DTerminalHandoffIssue(val rawValue: String) {
    DUPLICATE_HANDOFF_KEY("duplicateHandoffKey"),
    INVALID_LENGTH("invalidLength"),
    INVALID_THROAT_LOCK_GROUP("invalidThroatLockGroup"),
    TURNBACK_ON_UNIDIRECTIONAL_TRACK("turnbackOnUnidirectionalTrack"),
    DEAD_END_WITHOUT_TURNBACK("deadEndWithoutTurnback"),
    TRAIN_TOO_LONG_FOR_PLATFORM("trainTooLongForPlatform"),
    INSUFFICIENT_OVERRUN_MARGIN("insufficientOverrunMargin"),
}

/** One issue found in the index, with the row's key. */
internal data class Map3DTerminalHandoffFinding(val issue: Map3DTerminalHandoffIssue, val key: Map3DTerminalHandoffKey)

/** The answer to a lookup. */
internal sealed interface Map3DTerminalHandoffLookup {
    data class Found(val entry: Map3DTerminalHandoffEntry) : Map3DTerminalHandoffLookup
    data object Missing : Map3DTerminalHandoffLookup
    data class Rejected(val issue: Map3DTerminalHandoffIssue) : Map3DTerminalHandoffLookup
}

/** A handoff index and what was wrong with the rows it was built from. */
internal data class Map3DTerminalHandoffIndexBuild(val index: Map3DTerminalHandoffIndex, val findings: List<Map3DTerminalHandoffFinding>)

/** The handoff index: one map from the composite key to its row, so a lookup is one hash; [sortedKeys] gives a fixed order. */
internal data class Map3DTerminalHandoffIndex(val rows: Map<Map3DTerminalHandoffKey, Map3DTerminalHandoffEntry> = emptyMap()) {
    val count: Int get() = rows.size
    val sortedKeys: List<Map3DTerminalHandoffKey> get() = rows.keys.sorted()

    /** The row of [key] for a train [trainLengthMM] long: rejected when the train is longer than the platform's effective length. */
    fun lookupTerminalHandoff(key: Map3DTerminalHandoffKey, trainLengthMM: Long): Map3DTerminalHandoffLookup {
        val entry = rows[key] ?: return Map3DTerminalHandoffLookup.Missing
        if (trainLengthMM > entry.effectiveLengthMM) {
            return Map3DTerminalHandoffLookup.Rejected(Map3DTerminalHandoffIssue.TRAIN_TOO_LONG_FOR_PLATFORM)
        }
        return Map3DTerminalHandoffLookup.Found(entry)
    }

    companion object {
        /** Builds the index from [entries] in order; a key already there keeps its first row and the later one is only a finding. */
        fun build(entries: List<Map3DTerminalHandoffEntry>): Map3DTerminalHandoffIndexBuild {
            val rows = HashMap<Map3DTerminalHandoffKey, Map3DTerminalHandoffEntry>()
            val findings = mutableListOf<Map3DTerminalHandoffFinding>()
            for (entry in entries) {
                if (entry.key in rows) {
                    findings += Map3DTerminalHandoffFinding(Map3DTerminalHandoffIssue.DUPLICATE_HANDOFF_KEY, entry.key)
                    continue
                }
                rows[entry.key] = entry
                for (issue in Map3DCoastUnderpassEngine.rowIssues(entry)) findings += Map3DTerminalHandoffFinding(issue, entry.key)
            }
            return Map3DTerminalHandoffIndexBuild(Map3DTerminalHandoffIndex(rows), findings)
        }
    }
}

internal object Map3DCoastUnderpassEngine {
    /** `a / b` rounded up, for `a >= 0`, `b > 0`. */
    fun ceilDiv(a: Long, b: Long): Long = sub(add(a, b), 1) / b

    // region 1. Coast datum and underpasses

    /**
     * Decision 1057's level water on the sea datum. Open water at or below the tide
     * band is the sea itself (0 mm). A closed lake takes its lowest shore corner,
     * leaving out corners more than `SHORE_FAULT_THRESHOLD_MM` below the shore's
     * lower median (holes in the elevation data), and never lies below the sea datum.
     */
    fun coastalDatum(sample: Map3DCoastWaterSample): Map3DCoastDatumResult = when (sample.kind) {
        Map3DCoastWaterKind.OPEN_SEA, Map3DCoastWaterKind.TIDAL_ESTUARY, Map3DCoastWaterKind.RIVER -> {
            val snapped = sample.rawLevelMM <= R.SEA_DATUM_MM + R.TIDE_BAND_MM
            Map3DCoastDatumResult(
                levelMM = if (snapped) R.SEA_DATUM_MM else sample.rawLevelMM,
                faultCornersDropped = 0, clampedToSea = false, tideSnapped = snapped, issues = emptyList(),
            )
        }
        Map3DCoastWaterKind.CLOSED_LAKE -> if (sample.shoreCornersMM.isEmpty()) {
            Map3DCoastDatumResult(
                R.SEA_DATUM_MM, faultCornersDropped = 0, clampedToSea = false, tideSnapped = false,
                issues = listOf(Map3DCoastDatumIssue.EMPTY_SHORE),
            )
        } else {
            val sorted = sample.shoreCornersMM.sorted()
            val median = sorted[(sorted.size - 1) / 2]
            val kept = sorted.filter { sub(median, it) <= R.SHORE_FAULT_THRESHOLD_MM }
            val lowest = kept[0]
            val clamped = lowest < R.SEA_DATUM_MM
            Map3DCoastDatumResult(
                levelMM = if (clamped) R.SEA_DATUM_MM else lowest,
                faultCornersDropped = sorted.size - kept.size, clampedToSea = clamped, tideSnapped = false, issues = emptyList(),
            )
        }
    }

    /** The vertical clearance a road class needs. */
    fun clearanceMM(roadClass: Map3DUnderpassRoadClass): Long = when (roadClass) {
        Map3DUnderpassRoadClass.ARTERIAL -> R.ARTERIAL_CLEARANCE_MM
        Map3DUnderpassRoadClass.URBAN -> R.URBAN_CLEARANCE_MM
        Map3DUnderpassRoadClass.LIGHT -> R.LIGHT_CLEARANCE_MM
    }

    /** The steepest approach grade a road class may have. */
    fun rampLimitPermille(roadClass: Map3DUnderpassRoadClass): Long =
        if (roadClass == Map3DUnderpassRoadClass.LIGHT) R.MAX_LIGHT_RAMP_PERMILLE else R.MAX_MOTOR_RAMP_PERMILLE

    /** Pavement, clearance and deck slab: how far the overhead top must stand above the floor. */
    fun requiredStackMM(roadClass: Map3DUnderpassRoadClass): Long = R.PAVEMENT_MM + clearanceMM(roadClass) + R.DECK_SLAB_MM

    /**
     * Checks an underpass: its headroom under the deck slab, its approach grades
     * (rounded up, so a grade over the limit by any part of a permille is caught)
     * and, where water is near, that a floor below the water plus the tide band has
     * a flood gate and pump whose crest clears that line by the coastal freeboard.
     */
    fun validateUnderpass(input: Map3DUnderpassInput): Map3DUnderpassResult {
        val issues = mutableListOf<Map3DUnderpassIssue>()
        val headroom = sub(sub(input.overheadTopMM, R.DECK_SLAB_MM), add(input.floorMM, R.PAVEMENT_MM))
        var steepest = 0L
        var badRamp = input.ramps.isEmpty()
        for (ramp in input.ramps) {
            if (ramp.runMM <= 0 || ramp.dropMM < 0) {
                badRamp = true
                continue
            }
            steepest = max(steepest, ceilDiv(mul(ramp.dropMM, 1_000), ramp.runMM))
        }
        if (badRamp) issues += Map3DUnderpassIssue.INVALID_GEOMETRY
        if (headroom < clearanceMM(input.roadClass)) issues += Map3DUnderpassIssue.CLEARANCE_CONFLICT
        val floodLine = input.localWaterLevelMM?.let { add(it, R.TIDE_BAND_MM) }
        if (floodLine != null && input.floorMM < floodLine) {
            if (!input.hasFloodGateAndPump) {
                issues += Map3DUnderpassIssue.FLOOD_RISK_UNPROTECTED
            } else if (input.floodGateCrestMM < add(floodLine, R.COASTAL_FREEBOARD_MM)) {
                issues += Map3DUnderpassIssue.FREEBOARD_VIOLATION
            }
        }
        if (steepest > rampLimitPermille(input.roadClass)) issues += Map3DUnderpassIssue.RAMP_TOO_STEEP
        return Map3DUnderpassResult(headroom, requiredStackMM(input.roadClass), floodLine, steepest, issues)
    }

    // endregion

    // region 2. Piers

    /** How far the pier's foot, widened by the carriageway clearance, runs into the carriageway across the line; 0 when it is clear. */
    fun intrusionMM(input: Map3DPierAvoidanceInput): Long {
        val reach = add(input.footHalfAcrossMM, R.CARRIAGEWAY_CLEARANCE_MM)
        return max(0, sub(min(reach, input.roadRightMM), max(-reach, input.roadLeftMM)))
    }

    /**
     * Decision 1052's order: keep the pier where it stands; slide it along the line
     * in whole slide steps up to `MAX_SLIDE_PERMILLE` of a span; stand it beside the
     * road within `HAMMERHEAD_REACH_MM` of the line's middle under a widened cap (the
     * nearer side); a portal frame with a leg beyond each edge within
     * `PORTAL_HALF_REACH_MM`; otherwise blocked, which the scene must not draw over
     * the road.
     */
    fun classifyPier(input: Map3DPierAvoidanceInput): Map3DPierAvoidanceResult {
        val intrusion = intrusionMM(input)
        fun answer(strategy: Map3DPierAvoidanceStrategy, slideMM: Long = 0, offsetMM: Long = 0, portalSpanMM: Long = 0) =
            Map3DPierAvoidanceResult(intrusion, strategy, slideMM, offsetMM, portalSpanMM)

        if (input.roadLeftMM >= input.roadRightMM || input.footHalfAcrossMM <= 0 || input.spanMM <= 0) {
            return answer(Map3DPierAvoidanceStrategy.COLLISION_BLOCKED)
        }
        if (intrusion == 0L) return answer(Map3DPierAvoidanceStrategy.KEEP_IN_PLACE)
        val need = input.alongClearSlideMM
        if (need != null && need >= 0) {
            val slide = mul(ceilDiv(need, R.SLIDE_STEP_MM), R.SLIDE_STEP_MM)
            if (mul(slide, 1_000) <= mul(input.spanMM, R.MAX_SLIDE_PERMILLE)) {
                return answer(Map3DPierAvoidanceStrategy.SLIDE_ALONG_SPAN, slideMM = slide)
            }
        }
        val leftSpot = sub(sub(input.roadLeftMM, R.CARRIAGEWAY_CLEARANCE_MM), input.footHalfAcrossMM)
        val rightSpot = add(add(input.roadRightMM, R.CARRIAGEWAY_CLEARANCE_MM), input.footHalfAcrossMM)
        val offset = min(distance(leftSpot), distance(rightSpot))
        if (offset <= R.HAMMERHEAD_REACH_MM) return answer(Map3DPierAvoidanceStrategy.HAMMERHEAD_ASIDE, offsetMM = offset)
        val leftLeg = sub(sub(input.roadLeftMM, R.CARRIAGEWAY_CLEARANCE_MM), R.PORTAL_LEG_HALF_MM)
        val rightLeg = add(add(input.roadRightMM, R.CARRIAGEWAY_CLEARANCE_MM), R.PORTAL_LEG_HALF_MM)
        if (sub(0, leftLeg) <= R.PORTAL_HALF_REACH_MM && rightLeg <= R.PORTAL_HALF_REACH_MM) {
            return answer(Map3DPierAvoidanceStrategy.PORTAL_FRAME, portalSpanMM = sub(rightLeg, leftLeg))
        }
        return answer(Map3DPierAvoidanceStrategy.COLLISION_BLOCKED)
    }

    /**
     * Whether two piers stand as one: never a railway's with a road's; two road piers
     * when they stand `MERGE_WINDOW_MIN_MM` to `MERGE_WINDOW_MAX_MM` apart and run
     * at least `MERGE_PARALLEL_PERMILLE` parallel.
     */
    fun mergeVerdict(input: Map3DPierMergeInput): Map3DPierMergeVerdict = when {
        input.firstOwner != input.secondOwner -> Map3DPierMergeVerdict.RAILWAY_AND_ROAD_MERGE_FORBIDDEN
        input.firstOwner == Map3DPierOwner.RAILWAY -> Map3DPierMergeVerdict.RAILWAY_PAIR_DEFERRED_TO_DECISION1417
        input.lateralSpacingMM < R.MERGE_WINDOW_MIN_MM -> Map3DPierMergeVerdict.TOO_CLOSE
        input.lateralSpacingMM > R.MERGE_WINDOW_MAX_MM -> Map3DPierMergeVerdict.TOO_FAR
        input.parallelPermille < R.MERGE_PARALLEL_PERMILLE -> Map3DPierMergeVerdict.NOT_PARALLEL
        else -> Map3DPierMergeVerdict.MERGE
    }

    // endregion

    // region 3. Terminal handoff index

    /** A row's own issues (not duplicates), in [Map3DTerminalHandoffIssue]'s order. */
    fun rowIssues(entry: Map3DTerminalHandoffEntry): List<Map3DTerminalHandoffIssue> = buildList {
        val deadEnd = entry.trackKind == Map3DTerminalTrackKind.DEAD_END_TERMINUS
        if (entry.effectiveLengthMM <= 0 || entry.plannedConsistLengthMM <= 0 || entry.overrunMarginMM < 0) {
            add(Map3DTerminalHandoffIssue.INVALID_LENGTH)
        }
        if (entry.throatLockGroupID <= 0) add(Map3DTerminalHandoffIssue.INVALID_THROAT_LOCK_GROUP)
        if (entry.supportsBidirectionalTurnback && !entry.isBidirectionalTrack) {
            add(Map3DTerminalHandoffIssue.TURNBACK_ON_UNIDIRECTIONAL_TRACK)
        }
        if (deadEnd && !entry.supportsBidirectionalTurnback) add(Map3DTerminalHandoffIssue.DEAD_END_WITHOUT_TURNBACK)
        if (entry.plannedConsistLengthMM > entry.effectiveLengthMM) add(Map3DTerminalHandoffIssue.TRAIN_TOO_LONG_FOR_PLATFORM)
        if (entry.overrunMarginMM < if (deadEnd) R.DEAD_END_OVERRUN_MARGIN_MM else R.THROUGH_OVERRUN_MARGIN_MM) {
            add(Map3DTerminalHandoffIssue.INSUFFICIENT_OVERRUN_MARGIN)
        }
    }

    /** Every finding of an index built from [entries]; empty when it is clean. */
    fun validateTerminalIndex(entries: List<Map3DTerminalHandoffEntry>): List<Map3DTerminalHandoffFinding> =
        Map3DTerminalHandoffIndex.build(entries).findings

    // endregion

    // region 4. Standard cases

    /** The digest line of a standard case, as iOS and the checker write it. */
    fun digest(standard: Map3DCoastUnderpassCase): String = "${standard.id}|" + when (val case = standard.input) {
        is Map3DCoastUnderpassCaseInput.CoastDatum -> {
            val r = coastalDatum(case.sample)
            "coastDatum|levelMM=${r.levelMM}|faultCornersDropped=${r.faultCornersDropped}|clampedToSea=${r.clampedToSea}" +
                "|tideSnapped=${r.tideSnapped}|issues=${joined(r.issues.map { it.rawValue })}"
        }
        is Map3DCoastUnderpassCaseInput.Underpass -> {
            val r = validateUnderpass(case.input)
            "underpass|headroomMM=${r.headroomMM}|requiredStackMM=${r.requiredStackMM}|floodLineMM=${r.floodLineMM ?: "none"}" +
                "|steepestRampPermille=${r.steepestRampPermille}|issues=${joined(r.issues.map { it.rawValue })}"
        }
        is Map3DCoastUnderpassCaseInput.PierAvoidance -> {
            val r = classifyPier(case.input)
            "pierAvoidance|intrusionMM=${r.intrusionMM}|strategy=${r.strategy.rawValue}|slideMM=${r.slideMM}" +
                "|offsetMM=${r.offsetMM}|portalSpanMM=${r.portalSpanMM}"
        }
        is Map3DCoastUnderpassCaseInput.PierMerge ->
            "pierMerge|verdict=${mergeVerdict(case.input).rawValue}|spacingMM=${case.input.lateralSpacingMM}" +
                "|parallelPermille=${case.input.parallelPermille}"
        is Map3DCoastUnderpassCaseInput.TerminalIndex -> {
            val (index, findings) = Map3DTerminalHandoffIndex.build(case.input.entries)
            val lookup = when (val found = index.lookupTerminalHandoff(case.input.lookupKey, case.input.lookupTrainLengthMM)) {
                Map3DTerminalHandoffLookup.Missing -> "missing"
                is Map3DTerminalHandoffLookup.Rejected -> "rejected/${found.issue.rawValue}"
                is Map3DTerminalHandoffLookup.Found -> found.entry.let {
                    "${it.trackKind.rawValue}/turnback=${it.supportsBidirectionalTurnback}/lock=${it.throatLockGroupID}" +
                        "/effectiveMM=${it.effectiveLengthMM}/overrunMM=${it.overrunMarginMM}"
                }
            }
            "terminalIndex|entries=${index.count}|issues=${joined(findings.map { "${it.issue.rawValue}@${it.key.label}" })}|lookup=$lookup"
        }
    }

    /** The ids of the standard cases whose digest is not their expected line. */
    fun mismatchedCases(cases: List<Map3DCoastUnderpassCase> = R.cases): List<String> = cases.filter { digest(it) != it.expected }.map { it.id }

    private fun joined(parts: List<String>): String = if (parts.isEmpty()) "none" else parts.joinToString("+")

    // endregion

    private fun distance(fromMiddle: Long): Long = if (fromMiddle < 0) sub(0, fromMiddle) else fromMiddle
    private fun add(a: Long, b: Long): Long = Math.addExact(a, b)
    private fun sub(a: Long, b: Long): Long = Math.subtractExact(a, b)
    private fun mul(a: Long, b: Long): Long = Math.multiplyExact(a, b)
}
