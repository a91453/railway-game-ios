package io.github.a91453.railwaygame

/**
 * Decision 1727: overtaking at passing loops, a port of iOS
 * `Sources/GamePresentation/OvertakeLoopPriorityAdvisor.swift` (decision
 * 1632) with the engine it runs on, `OvertakeLoopPriorityEngine.swift`, and
 * the contract values of `OvertakeLoopPrioritySpec.swift` (decision 1545):
 * the escape-ahead margin, the refuge hold, the cross-platform timed
 * transfer, the siding's effective length, the emergency main track and the
 * pocket-siding lockout, all on whole numbers, and the report's sentences.
 *
 * iOS finds the pair on the train diagram's timetables and the station's
 * track platforms. Android has the line's stops and the trains on the track
 * ([OvertakeCorridorTrain]: where they are, which way they head, what tier
 * their line is); [OvertakeLoopPriorityAdvisor.report] pairs a slower train
 * with a faster one closing on it from behind and evaluates the station
 * ahead of the slower one exactly as iOS evaluates its pair. Pure Kotlin.
 */

// MARK: - Contract values (decision 1545)

object OvertakeLoopPrioritySpec {
    const val METERS_PER_KILOMETER = 1_000
    const val SECONDS_PER_HOUR = 3_600
    const val PERMILLE_DENOMINATOR = 1_000
    const val DOUBLE_ISLAND_MIN_TRACKS = 4
    const val DEFAULT_PASS_AHEAD_MARGIN_SEC = 45
    const val REFUGE_SWITCH_CLEARANCE_SEC = 30
    const val TIMED_TRANSFER_WINDOW_SEC = 90
    const val REFUGE_REENTRY_HEADWAY_SEC = 60
    const val HEAVY_FREIGHT_MIN_CLIMB_GRADE_PERMILLE = 15
    const val HEAVY_FREIGHT_MIN_CLIMB_LENGTH_M = 3_000
    const val HEAVY_FREIGHT_CLIMB_PRIORITY_BONUS_SEC = 40
    const val MIN_EMERGENCY_MAIN_TRACKS = 1
    const val POCKET_SIDING_LOCKOUT_THRESHOLD_PERMILLE = 1_000
    const val MAX_UPSTREAM_HOLD_SEC = 600

    /** GameCore's `ServiceLine.minimumHeadwayMinutes` (2), in seconds. */
    const val MINIMUM_HEADWAY_SEC = 120
}

enum class TrainServiceClass(val raw: String) {
    LOCAL("local"),
    FREIGHT_LIGHT("freightLight"),
    FREIGHT_HEAVY("freightHeavy"),
    RAPID("rapid"),
    EXPRESS("express"),
    LIMITED_EXPRESS("limitedExpress"),
    ;

    val isFreight: Boolean get() = this == FREIGHT_LIGHT || this == FREIGHT_HEAVY

    /** iOS `faster(_:than:)`'s rank: freight 0, local 1, rapid 2, express 3, limited express 4. */
    val rank: Int
        get() = when (this) {
            FREIGHT_LIGHT, FREIGHT_HEAVY -> 0
            LOCAL -> 1
            RAPID -> 2
            EXPRESS -> 3
            LIMITED_EXPRESS -> 4
        }
}

data class StationRefugeProfile(
    val stationId: String,
    val stationName: String,
    val totalTracks: Int,
    val mainTracks: Int,
    val occupiedMainTracks: Int,
    val sidingTracks: Int,
    val occupiedSidingTracks: Int,
    val sidingEffectiveLengthM: Int,
    val isDoubleIslandPlatform: Boolean,
    val isPocketSiding: Boolean,
)

data class OvertakeEvaluationInput(
    val caseId: String,
    val corridorName: String,
    val slowTrainClass: TrainServiceClass,
    val expressTrainClass: TrainServiceClass,
    val slowTrainLengthM: Int,
    val distanceToNextRefugeM: Int,
    val slowRunToNextRefugeSec: Int,
    val expressRunToNextRefugeSec: Int,
    val slowAvgSpeedKmh: Int,
    val expressAvgSpeedKmh: Int,
    val currentLeadSec: Int,
    val minHeadwaySec: Int,
    val passAheadMarginSec: Int,
    val switchClearanceSec: Int,
    val slowScheduledDwellSec: Int,
    val expressStopsAtCurrentStation: Boolean,
    val expressDwellAtCurrentStationSec: Int,
    val requestTimedTransfer: Boolean,
    val climbGradePermille: Int,
    val climbLengthM: Int,
    val currentStation: StationRefugeProfile,
    val nextRefugeStation: StationRefugeProfile?,
)

enum class OvertakeStatusCode(val raw: String) {
    OK_ESCAPE_AHEAD("okEscapeAhead"),
    OK_TIMED_TRANSFER_REFUGE("okTimedTransferRefuge"),
    OK_PASS_THROUGH_REFUGE("okPassThroughRefuge"),
    OK_SKIP_SHORT_SIDING_TO_NEXT("okSkipShortSidingToNext"),
    OK_UPSTREAM_HOLD_DEADLOCK_GUARD("okUpstreamHoldDeadlockGuard"),
    DEGRADED_TRANSFER_BROKEN_TO_PASS_REFUGE("degradedTransferBrokenToPassRefuge"),
    REJECTED_NO_EMERGENCY_MAIN_TRACK("rejectedNoEmergencyMainTrack"),
    REJECTED_ALL_SIDINGS_EXCEEDED_LENGTH("rejectedAllSidingsExceededLength"),
    REJECTED_INVALID_INPUT("rejectedInvalidInput"),
}

enum class OvertakeAction(val raw: String) {
    ESCAPE_TO_NEXT_REFUGE("escapeToNextRefuge"),
    TIMED_TRANSFER_REFUGE("timedTransferRefuge"),
    PASS_THROUGH_REFUGE("passThroughRefuge"),
    SKIP_TO_NEXT_LONG_SIDING("skipToNextLongSiding"),
    HOLD_AT_UPSTREAM_STATION("holdAtUpstreamStation"),
    REJECT_INPUT("rejectInput"),
}

enum class OvertakeDecisionFlag(val raw: String) {
    INVALID_TRAIN_LENGTH("invalidTrainLength"),
    INVALID_DISTANCE("invalidDistance"),
    INVALID_SPEED_OR_RUN_TIME("invalidSpeedOrRunTime"),
    INVALID_TIMING_PARAMETER("invalidTimingParameter"),
    INVALID_GRADE_PARAMETER("invalidGradeParameter"),
    INVALID_STATION_TOPOLOGY("invalidStationTopology"),
    HEAVY_FREIGHT_CLIMB_PRIORITY_APPLIED("heavyFreightClimbPriorityApplied"),
    EMERGENCY_MAIN_TRACK_VIOLATED("emergencyMainTrackViolated"),
    CROSS_PLATFORM_TRANSFER_GUARANTEED("crossPlatformTransferGuaranteed"),
    TIMED_TRANSFER_BROKEN("timedTransferBroken"),
    NO_SIDING_AVAILABLE("noSidingAvailable"),
    SIDING_LENGTH_EXCEEDED("sidingLengthExceeded"),
    SIDING_FULL_LOCKOUT("sidingFullLockout"),
    POCKET_SIDING_BLOCKED("pocketSidingBlocked"),
    SKIP_SHORT_SIDING_TO_FAR_STATION("skipShortSidingToFarStation"),
    EXPRESS_CAUTIONED_BEHIND_FREIGHT("expressCautionedBehindFreight"),
    EXCESSIVE_HOLD_WARNING("excessiveHoldWarning"),
}

data class OvertakeDecisionResult(
    val statusCode: OvertakeStatusCode,
    val selectedAction: OvertakeAction,
    val slowExtraHoldSec: Int,
    val expressClearMarginSec: Int,
    val flags: List<OvertakeDecisionFlag>,
)

// MARK: - The engine (decision 1545)

object OvertakeLoopPriorityEngine {
    private const val FNV_OFFSET_BASIS: Long = -3750763034362895579L // 14_695_981_039_346_656_037
    private const val FNV_PRIME: Long = 1_099_511_628_211L

    /** `ceil(distanceM * 3600 / (speedKmh * 1000))`. */
    fun derivedRunTimeSec(distanceM: Int, speedKmh: Int): Int {
        val numerator = distanceM * OvertakeLoopPrioritySpec.SECONDS_PER_HOUR
        val denominator = speedKmh * OvertakeLoopPrioritySpec.METERS_PER_KILOMETER
        return (numerator + denominator - 1) / denominator
    }

    /** Siding occupancy in permille; no siding reports 1000. */
    fun sidingOccupancyPermille(station: StationRefugeProfile): Int {
        if (station.sidingTracks <= 0) return OvertakeLoopPrioritySpec.PERMILLE_DENOMINATOR
        return station.occupiedSidingTracks * OvertakeLoopPrioritySpec.PERMILLE_DENOMINATOR / station.sidingTracks
    }

    fun isValidStationTopology(station: StationRefugeProfile): Boolean {
        if (station.totalTracks <= 0) return false
        if (station.mainTracks <= 0) return false
        if (station.sidingTracks < 0) return false
        if (station.mainTracks + station.sidingTracks != station.totalTracks) return false
        if (station.occupiedMainTracks < 0 || station.occupiedMainTracks > station.mainTracks) return false
        if (station.occupiedSidingTracks < 0 || station.occupiedSidingTracks > station.sidingTracks) return false
        if (station.sidingEffectiveLengthM < 0) return false
        if (station.sidingTracks == 0 && station.sidingEffectiveLengthM > 0) return false
        return true
    }

    fun canStationAcceptSidingRefuge(station: StationRefugeProfile, trainLengthM: Int): Boolean {
        val freeMain = station.mainTracks - station.occupiedMainTracks
        if (freeMain < OvertakeLoopPrioritySpec.MIN_EMERGENCY_MAIN_TRACKS) return false
        if (station.sidingTracks <= 0) return false
        if (sidingOccupancyPermille(station) >= OvertakeLoopPrioritySpec.POCKET_SIDING_LOCKOUT_THRESHOLD_PERMILLE) return false
        return trainLengthM <= station.sidingEffectiveLengthM
    }

    fun evaluate(input: OvertakeEvaluationInput): OvertakeDecisionResult {
        val spec = OvertakeLoopPrioritySpec
        firstValidationFailure(input)?.let { flag ->
            return OvertakeDecisionResult(OvertakeStatusCode.REJECTED_INVALID_INPUT, OvertakeAction.REJECT_INPUT, 0, 0, listOf(flag))
        }

        val slowRunSec = if (input.slowRunToNextRefugeSec > 0) {
            input.slowRunToNextRefugeSec
        } else {
            derivedRunTimeSec(input.distanceToNextRefugeM, input.slowAvgSpeedKmh)
        }
        val expressRunSec = if (input.expressRunToNextRefugeSec > 0) {
            input.expressRunToNextRefugeSec
        } else {
            derivedRunTimeSec(input.distanceToNextRefugeM, input.expressAvgSpeedKmh)
        }
        val expressDepartureOffsetSec = input.currentLeadSec + input.expressDwellAtCurrentStationSec
        val catchUpLossSec = slowRunSec - expressRunSec
        val margin = expressDepartureOffsetSec - catchUpLossSec - input.minHeadwaySec - input.switchClearanceSec

        val flags = ArrayList<OvertakeDecisionFlag>()
        val climbBonusApplied = input.slowTrainClass == TrainServiceClass.FREIGHT_HEAVY &&
            input.climbGradePermille >= spec.HEAVY_FREIGHT_MIN_CLIMB_GRADE_PERMILLE &&
            input.climbLengthM >= spec.HEAVY_FREIGHT_MIN_CLIMB_LENGTH_M
        if (climbBonusApplied) flags.add(OvertakeDecisionFlag.HEAVY_FREIGHT_CLIMB_PRIORITY_APPLIED)
        val threshold = if (climbBonusApplied) {
            maxOf(0, input.passAheadMarginSec - spec.HEAVY_FREIGHT_CLIMB_PRIORITY_BONUS_SEC)
        } else {
            input.passAheadMarginSec
        }
        val canEscape = margin >= threshold && margin >= 0

        val current = input.currentStation
        if (current.mainTracks - current.occupiedMainTracks < spec.MIN_EMERGENCY_MAIN_TRACKS) {
            flags.add(OvertakeDecisionFlag.EMERGENCY_MAIN_TRACK_VIOLATED)
            return OvertakeDecisionResult(
                OvertakeStatusCode.REJECTED_NO_EMERGENCY_MAIN_TRACK, OvertakeAction.HOLD_AT_UPSTREAM_STATION, 0, margin, flags,
            )
        }

        val hasSiding = current.sidingTracks > 0
        val sidingFull = !hasSiding ||
            sidingOccupancyPermille(current) >= spec.POCKET_SIDING_LOCKOUT_THRESHOLD_PERMILLE
        val fitsLength = hasSiding && input.slowTrainLengthM <= current.sidingEffectiveLengthM
        val canTimedTransfer = current.isDoubleIslandPlatform &&
            current.totalTracks >= spec.DOUBLE_ISLAND_MIN_TRACKS &&
            input.expressStopsAtCurrentStation &&
            !input.slowTrainClass.isFreight &&
            input.currentLeadSec >= 0
        val baselineHold = maxOf(0, expressDepartureOffsetSec) + spec.REFUGE_REENTRY_HEADWAY_SEC

        // Case 1: a guaranteed cross-platform timed transfer here.
        if (input.requestTimedTransfer && hasSiding && fitsLength && !sidingFull && canTimedTransfer) {
            val hold = maxOf(input.currentLeadSec + spec.TIMED_TRANSFER_WINDOW_SEC, baselineHold)
            flags.add(OvertakeDecisionFlag.CROSS_PLATFORM_TRANSFER_GUARANTEED)
            if (hold > spec.MAX_UPSTREAM_HOLD_SEC) flags.add(OvertakeDecisionFlag.EXCESSIVE_HOLD_WARNING)
            return OvertakeDecisionResult(
                OvertakeStatusCode.OK_TIMED_TRANSFER_REFUGE, OvertakeAction.TIMED_TRANSFER_REFUGE, hold, margin, flags,
            )
        }

        // Case 2: enough margin to run ahead.
        if (canEscape) {
            if (input.requestTimedTransfer) {
                if (!canTimedTransfer) flags.add(OvertakeDecisionFlag.TIMED_TRANSFER_BROKEN)
                if (!hasSiding) {
                    flags.add(OvertakeDecisionFlag.NO_SIDING_AVAILABLE)
                } else {
                    if (!fitsLength) flags.add(OvertakeDecisionFlag.SIDING_LENGTH_EXCEEDED)
                    if (sidingFull) {
                        flags.add(OvertakeDecisionFlag.SIDING_FULL_LOCKOUT)
                        if (current.isPocketSiding) flags.add(OvertakeDecisionFlag.POCKET_SIDING_BLOCKED)
                    }
                }
            }
            return OvertakeDecisionResult(OvertakeStatusCode.OK_ESCAPE_AHEAD, OvertakeAction.ESCAPE_TO_NEXT_REFUGE, 0, margin, flags)
        }

        // Case 3a: a free siding long enough here.
        if (hasSiding && fitsLength && !sidingFull) {
            if (input.requestTimedTransfer) {
                flags.add(OvertakeDecisionFlag.TIMED_TRANSFER_BROKEN)
                if (baselineHold > spec.MAX_UPSTREAM_HOLD_SEC) flags.add(OvertakeDecisionFlag.EXCESSIVE_HOLD_WARNING)
                return OvertakeDecisionResult(
                    OvertakeStatusCode.DEGRADED_TRANSFER_BROKEN_TO_PASS_REFUGE, OvertakeAction.PASS_THROUGH_REFUGE,
                    baselineHold, margin, flags,
                )
            }
            if (baselineHold > spec.MAX_UPSTREAM_HOLD_SEC) flags.add(OvertakeDecisionFlag.EXCESSIVE_HOLD_WARNING)
            return OvertakeDecisionResult(
                OvertakeStatusCode.OK_PASS_THROUGH_REFUGE, OvertakeAction.PASS_THROUGH_REFUGE, baselineHold, margin, flags,
            )
        }

        // Case 3b: the train is longer than the siding here.
        if (hasSiding && !fitsLength) {
            if (input.requestTimedTransfer) flags.add(OvertakeDecisionFlag.TIMED_TRANSFER_BROKEN)
            flags.add(OvertakeDecisionFlag.SIDING_LENGTH_EXCEEDED)
            if (sidingFull) {
                flags.add(OvertakeDecisionFlag.SIDING_FULL_LOCKOUT)
                if (current.isPocketSiding) flags.add(OvertakeDecisionFlag.POCKET_SIDING_BLOCKED)
            }
            val next = input.nextRefugeStation
            if (next != null && canStationAcceptSidingRefuge(next, input.slowTrainLengthM)) {
                flags.add(OvertakeDecisionFlag.SKIP_SHORT_SIDING_TO_FAR_STATION)
                if (margin < 0) flags.add(OvertakeDecisionFlag.EXPRESS_CAUTIONED_BEHIND_FREIGHT)
                return OvertakeDecisionResult(
                    OvertakeStatusCode.OK_SKIP_SHORT_SIDING_TO_NEXT, OvertakeAction.SKIP_TO_NEXT_LONG_SIDING, 0, margin, flags,
                )
            }
            if (baselineHold > spec.MAX_UPSTREAM_HOLD_SEC) flags.add(OvertakeDecisionFlag.EXCESSIVE_HOLD_WARNING)
            return OvertakeDecisionResult(
                OvertakeStatusCode.REJECTED_ALL_SIDINGS_EXCEEDED_LENGTH, OvertakeAction.HOLD_AT_UPSTREAM_STATION,
                baselineHold, margin, flags,
            )
        }

        // Case 3c: no siding, or every siding full.
        if (input.requestTimedTransfer) flags.add(OvertakeDecisionFlag.TIMED_TRANSFER_BROKEN)
        if (!hasSiding) {
            flags.add(OvertakeDecisionFlag.NO_SIDING_AVAILABLE)
        } else {
            flags.add(OvertakeDecisionFlag.SIDING_FULL_LOCKOUT)
            if (current.isPocketSiding) flags.add(OvertakeDecisionFlag.POCKET_SIDING_BLOCKED)
        }
        if (baselineHold > spec.MAX_UPSTREAM_HOLD_SEC) flags.add(OvertakeDecisionFlag.EXCESSIVE_HOLD_WARNING)
        return OvertakeDecisionResult(
            OvertakeStatusCode.OK_UPSTREAM_HOLD_DEADLOCK_GUARD, OvertakeAction.HOLD_AT_UPSTREAM_STATION, baselineHold, margin, flags,
        )
    }

    /** The one-line summary iOS, the docs and the Python audit share. */
    fun canonicalSummary(result: OvertakeDecisionResult): String {
        val flags = if (result.flags.isEmpty()) "none" else result.flags.joinToString(",") { it.raw }
        return "status=${result.statusCode.raw}|action=${result.selectedAction.raw}|hold=${result.slowExtraHoldSec}" +
            "|margin=${result.expressClearMarginSec}|flags=$flags"
    }

    /** 64-bit FNV-1a of `text`'s UTF-8, as 16 lowercase hex digits. */
    fun fnv1a64Hex(text: String): String {
        var hash = FNV_OFFSET_BASIS
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = hash xor (byte.toLong() and 0xFF)
            hash *= FNV_PRIME
        }
        return java.lang.Long.toHexString(hash).padStart(16, '0')
    }

    private fun firstValidationFailure(input: OvertakeEvaluationInput): OvertakeDecisionFlag? {
        if (input.slowTrainLengthM <= 0) return OvertakeDecisionFlag.INVALID_TRAIN_LENGTH
        if (input.distanceToNextRefugeM <= 0) return OvertakeDecisionFlag.INVALID_DISTANCE
        if (input.slowRunToNextRefugeSec < 0 || input.expressRunToNextRefugeSec < 0 ||
            input.slowAvgSpeedKmh <= 0 || input.expressAvgSpeedKmh <= 0
        ) {
            return OvertakeDecisionFlag.INVALID_SPEED_OR_RUN_TIME
        }
        if (input.minHeadwaySec <= 0 || input.passAheadMarginSec < 0 || input.switchClearanceSec < 0 ||
            input.slowScheduledDwellSec < 0 || input.expressDwellAtCurrentStationSec < 0
        ) {
            return OvertakeDecisionFlag.INVALID_TIMING_PARAMETER
        }
        if (input.climbGradePermille < 0 || input.climbLengthM < 0) return OvertakeDecisionFlag.INVALID_GRADE_PARAMETER
        if (!isValidStationTopology(input.currentStation)) return OvertakeDecisionFlag.INVALID_STATION_TOPOLOGY
        val next = input.nextRefugeStation
        if (next != null && !isValidStationTopology(next)) return OvertakeDecisionFlag.INVALID_STATION_TOPOLOGY
        return null
    }
}

// MARK: - The advisor (decision 1632)

/** iOS `OvertakeLoopPriorityReport`: one pair, the plain dispatch and the optional timed connection. */
data class OvertakeLoopPriorityReport(
    val title: String,
    val corridor: String,
    val trains: String,
    val recommendation: String,
    val timing: String,
    val transfer: String?,
    val clearance: String,
    val warning: String?,
    val decision: OvertakeDecisionResult,
    val connection: OvertakeDecisionResult?,
    /** No platform count was known for the station: the report assumed [OvertakeLoopPriorityAdvisor.ASSUMED_PLATFORMS]. */
    val layoutAssumed: Boolean,
)

/** A stop of the corridor: its name, station index, scene position (metres) and platforms when known. */
data class OvertakeCorridorStop(
    val name: String,
    val stationIndex: Int,
    val x: Float,
    val z: Float,
    val platformCount: Int? = null,
)

/** A train on the track near the corridor, as the 3D frame and its line give it. */
data class OvertakeCorridorTrain(
    val trainId: Long,
    /** Its line's name (iOS writes the trip's or line's name). */
    val name: String,
    val lineIndex: Int,
    val tier: TrainServiceClass,
    /** Its average speed between stops, stops included, km/h. */
    val speedKmh: Int,
    val lengthMetres: Int,
    val x: Float,
    val z: Float,
    val yawRadians: Float,
    val moving: Boolean,
    /** It calls at every stop of this corridor (a train of the shown line does). */
    val callsAtCorridorStops: Boolean,
)

object OvertakeLoopPriorityAdvisor {
    /** How far from the stops' line a train of another line may run and still share the corridor. */
    const val CORRIDOR_TOLERANCE_METRES = 40.0

    /** A stopped train this close to a stop stands at it. */
    const val AT_STOP_METRES = 60.0

    /** The dwell a calling train makes (decision 1715's diagram uses the same 30 s). */
    const val DWELL_SECONDS = 30

    /** The platforms assumed where none is known: two main tracks and no siding. */
    const val ASSUMED_PLATFORMS = 2

    /** The effective length of a siding (the decision 1545 audit's Taoyuan, 260 m). */
    const val ASSUMED_SIDING_METRES = 260

    /** How far a heading must lie along the corridor to name its direction (as the diagram, decision 1715). */
    private const val DIRECTION_COSINE = 0.2

    /** iOS `tier(of:on:skips:lane:)` read from a line's own flags and name, for a train whose type Android does not know. */
    fun tierOf(isFreight: Boolean, isHighSpeed: Boolean, name: String, code: String): TrainServiceClass {
        if (isFreight) return TrainServiceClass.FREIGHT_LIGHT
        if (isHighSpeed) return TrainServiceClass.LIMITED_EXPRESS
        val text = "$name $code".lowercase()
        if (listOf("快速", "rapid", "區間快", "区間快速").any { text.contains(it) }) return TrainServiceClass.RAPID
        return when (TrainVariantResolver.fromLine(name, code, isHighSpeed, isFreight)) {
            TrainModelVariant.INTERCITY -> TrainServiceClass.LIMITED_EXPRESS
            TrainModelVariant.EXPRESS -> TrainServiceClass.EXPRESS
            TrainModelVariant.COMMUTER, null -> TrainServiceClass.LOCAL
        }
    }

    /** The game's average speed of a tier between stops, stops included (km/h); a high-speed line runs at the diagram's 200. */
    fun speedKmh(tier: TrainServiceClass, isHighSpeed: Boolean): Int = when {
        isHighSpeed -> LineDiagramMath.HIGH_SPEED_KMH.toInt()
        else -> when (tier) {
            TrainServiceClass.FREIGHT_LIGHT, TrainServiceClass.FREIGHT_HEAVY -> 40
            TrainServiceClass.LOCAL -> LineDiagramMath.COMMUTER_KMH.toInt()
            TrainServiceClass.RAPID -> 60
            TrainServiceClass.EXPRESS -> 75
            TrainServiceClass.LIMITED_EXPRESS -> 90
        }
    }

    private class Placed(
        val train: OvertakeCorridorTrain,
        val along: Double,
        val outbound: Boolean,
    )

    private class Candidate(
        val slow: Placed,
        val fast: Placed,
        val current: Int,
        val finish: Int,
        val slowArrival: Int,
        val slowDeparture: Int,
        val fastArrival: Int,
        val key: List<Long>,
    )

    /**
     * The first upcoming overtake on the corridor of the line [lineIndex]
     * (iOS `report(for:in:language:)`), `null` when no slower train has a
     * faster one closing on it within [OvertakeLoopPrioritySpec.MAX_UPSTREAM_HOLD_SEC].
     * [timeOfDaySeconds] names the hour on the report.
     */
    fun report(
        lineIndex: Int,
        stops: List<OvertakeCorridorStop>,
        trains: List<OvertakeCorridorTrain>,
        timeOfDaySeconds: Long,
        language: AdvisorLanguage,
    ): OvertakeLoopPriorityReport? {
        if (stops.size < 2) return null
        val cumulative = DoubleArray(stops.size)
        for (i in 1 until stops.size) {
            val dx = (stops[i].x - stops[i - 1].x).toDouble()
            val dz = (stops[i].z - stops[i - 1].z).toDouble()
            val d = kotlin.math.sqrt(dx * dx + dz * dz)
            cumulative[i] = cumulative[i - 1] + if (d.isFinite()) d else 0.0
        }
        if (cumulative.last() <= 0.0) return null
        val placed = trains.mapNotNull { place(it, lineIndex, stops, cumulative) }
        if (placed.none { it.train.lineIndex == lineIndex }) return null
        if (placed.none { a -> placed.any { b -> b.train.tier != a.train.tier || b.train.speedKmh != a.train.speedKmh } }) return null

        var best: Candidate? = null
        for (slow in placed) {
            if (slow.train.lengthMetres <= 0) continue
            for (fast in placed) {
                if (fast === slow || fast.outbound != slow.outbound || fast.train.trainId == slow.train.trainId) continue
                if (slow.train.lineIndex != lineIndex && fast.train.lineIndex != lineIndex) continue
                if (fast.train.tier.isFreight || !faster(fast.train, slow.train)) continue
                // The faster train is behind the slower one.
                val behind = if (slow.outbound) fast.along < slow.along else fast.along > slow.along
                if (!behind) continue
                val pair = pair(slow, fast, stops, cumulative) ?: continue
                if (best == null || compareKeys(pair.key, best.key) < 0) best = pair
            }
        }
        val chosen = best ?: return null
        return evaluate(chosen, stops, cumulative, trains, timeOfDaySeconds, language)
    }

    private fun place(
        train: OvertakeCorridorTrain,
        lineIndex: Int,
        stops: List<OvertakeCorridorStop>,
        cumulative: DoubleArray,
    ): Placed? {
        if (!train.x.isFinite() || !train.z.isFinite() || !train.yawRadians.isFinite()) return null
        var bestDistance = Double.POSITIVE_INFINITY
        var bestSegment = 0
        var bestU = 0.0
        for (i in 0 until stops.size - 1) {
            val ax = stops[i].x.toDouble()
            val az = stops[i].z.toDouble()
            val dx = stops[i + 1].x - ax
            val dz = stops[i + 1].z - az
            val length2 = dx * dx + dz * dz
            val u = if (length2 > 0.0) (((train.x - ax) * dx + (train.z - az) * dz) / length2).coerceIn(0.0, 1.0) else 0.0
            val px = ax + dx * u - train.x
            val pz = az + dz * u - train.z
            val d = kotlin.math.sqrt(px * px + pz * pz)
            if (d < bestDistance) {
                bestDistance = d
                bestSegment = i
                bestU = u
            }
        }
        if (train.lineIndex != lineIndex && bestDistance > CORRIDOR_TOLERANCE_METRES) return null
        val dx = (stops[bestSegment + 1].x - stops[bestSegment].x).toDouble()
        val dz = (stops[bestSegment + 1].z - stops[bestSegment].z).toDouble()
        val length = kotlin.math.sqrt(dx * dx + dz * dz)
        if (length <= 0.0) return null
        val cosine = (kotlin.math.cos(train.yawRadians.toDouble()) * dx + kotlin.math.sin(train.yawRadians.toDouble()) * dz) / length
        val outbound = when {
            cosine > DIRECTION_COSINE -> true
            cosine < -DIRECTION_COSINE -> false
            else -> return null
        }
        val along = cumulative[bestSegment] + (cumulative[bestSegment + 1] - cumulative[bestSegment]) * bestU
        return Placed(train, along, outbound)
    }

    /** The next stop ahead of [slow] (where it may wait) and the one after (the next refuge), with the times to reach them. */
    private fun pair(slow: Placed, fast: Placed, stops: List<OvertakeCorridorStop>, cumulative: DoubleArray): Candidate? {
        val step = if (slow.outbound) 1 else -1
        val indices = if (slow.outbound) stops.indices.toList() else stops.indices.reversed()
        val standing = !slow.train.moving
        val current = indices.firstOrNull { i ->
            val ahead = (cumulative[i] - slow.along) * step
            ahead >= 0.0 || (standing && kotlin.math.abs(ahead) <= AT_STOP_METRES)
        } ?: return null
        val finish = current + step
        if (finish !in stops.indices) return null
        val slowDistance = maxOf(0.0, (cumulative[current] - slow.along) * step)
        val fastDistance = maxOf(0.0, (cumulative[current] - fast.along) * step)
        val slowArrival = secondsToRun(slowDistance, slow.train.speedKmh)
        val slowDeparture = slowArrival + DWELL_SECONDS
        val fastArrival = secondsToRun(fastDistance, fast.train.speedKmh)
        if (fastArrival < slowArrival) return null
        if (fastArrival - slowDeparture > OvertakeLoopPrioritySpec.MAX_UPSTREAM_HOLD_SEC) return null
        val platforms = stops[current].platformCount ?: ASSUMED_PLATFORMS
        if (platforms < 2) return null
        val key = listOf(if (platforms > 2) 0L else 1L, slowDeparture.toLong(), fastArrival.toLong(), slow.train.trainId, fast.train.trainId)
        return Candidate(slow, fast, current, finish, slowArrival, slowDeparture, fastArrival, key)
    }

    private fun compareKeys(a: List<Long>, b: List<Long>): Int {
        for (i in a.indices) {
            val c = a[i].compareTo(b[i])
            if (c != 0) return c
        }
        return 0
    }

    private fun secondsToRun(metres: Double, speedKmh: Int): Int {
        if (metres <= 0.0 || speedKmh <= 0) return 0
        return OvertakeLoopPriorityEngine.derivedRunTimeSec(kotlin.math.ceil(metres).toInt(), speedKmh)
    }

    /** iOS `faster(_:than:)`: a higher tier, or the same tier and a higher speed. */
    private fun faster(fast: OvertakeCorridorTrain, slow: OvertakeCorridorTrain): Boolean =
        fast.tier.rank > slow.tier.rank || (fast.tier == slow.tier && fast.speedKmh > slow.speedKmh)

    private fun evaluate(
        pair: Candidate,
        stops: List<OvertakeCorridorStop>,
        cumulative: DoubleArray,
        trains: List<OvertakeCorridorTrain>,
        timeOfDaySeconds: Long,
        language: AdvisorLanguage,
    ): OvertakeLoopPriorityReport? {
        val start = stops[pair.current]
        val finish = stops[pair.finish]
        // Other trains standing at the stop take its tracks; the slower train stands on a main track if it is there.
        val slowAtStart = !pair.slow.train.moving &&
            kotlin.math.abs(cumulative[pair.current] - pair.slow.along) <= AT_STOP_METRES
        val current = profile(start, trains, pair.slow.train.trainId, slowAtStart, checkIslands = true)
        val next = profile(finish, trains, pair.slow.train.trainId, slowStandsHere = false, checkIslands = false)
        val metres = kotlin.math.abs(cumulative[pair.finish] - cumulative[pair.current]).toInt()
        fun trial(transfer: Boolean) = OvertakeLoopPriorityEngine.evaluate(
            OvertakeEvaluationInput(
                caseId = "diagram",
                corridorName = start.name + " → " + finish.name,
                slowTrainClass = pair.slow.train.tier,
                expressTrainClass = pair.fast.train.tier,
                slowTrainLengthM = pair.slow.train.lengthMetres,
                distanceToNextRefugeM = metres,
                slowRunToNextRefugeSec = 0,
                expressRunToNextRefugeSec = 0,
                slowAvgSpeedKmh = maxOf(1, pair.slow.train.speedKmh),
                expressAvgSpeedKmh = maxOf(1, pair.fast.train.speedKmh),
                currentLeadSec = pair.fastArrival - pair.slowDeparture,
                minHeadwaySec = OvertakeLoopPrioritySpec.MINIMUM_HEADWAY_SEC,
                passAheadMarginSec = OvertakeLoopPrioritySpec.DEFAULT_PASS_AHEAD_MARGIN_SEC,
                switchClearanceSec = OvertakeLoopPrioritySpec.REFUGE_SWITCH_CLEARANCE_SEC,
                slowScheduledDwellSec = DWELL_SECONDS,
                expressStopsAtCurrentStation = pair.fast.train.callsAtCorridorStops,
                expressDwellAtCurrentStationSec = if (pair.fast.train.callsAtCorridorStops) DWELL_SECONDS else 0,
                requestTimedTransfer = transfer,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = current,
                nextRefugeStation = next,
            ),
        )
        val decision = trial(false)
        if (decision.selectedAction == OvertakeAction.REJECT_INPUT) return null
        val connection = if (pair.slow.train.tier.isFreight) null else trial(true)
        return describe(
            pair.slow.train, pair.fast.train, current, finish.name, decision, connection,
            timeOfDaySeconds + pair.slowDeparture, start.platformCount == null, language,
        )
    }

    /**
     * iOS `profile(_:in:occupied:own:length:...)` from what Android knows:
     * the platform count (else [ASSUMED_PLATFORMS]), two of them main tracks
     * and the rest sidings of [ASSUMED_SIDING_METRES]; other trains standing
     * at the stop fill the sidings first, the slower train's own track is a
     * main one. Four tracks or more pair as a double island.
     */
    fun profile(
        stop: OvertakeCorridorStop,
        trains: List<OvertakeCorridorTrain>,
        slowId: Long,
        slowStandsHere: Boolean,
        checkIslands: Boolean,
    ): StationRefugeProfile {
        val tracks = maxOf(2, stop.platformCount ?: ASSUMED_PLATFORMS)
        val main = 2
        val sidings = tracks - main
        val standing = trains.count { train ->
            train.trainId != slowId && !train.moving && nearStop(train, stop)
        }
        val occupiedSidings = minOf(sidings, standing)
        val own = if (slowStandsHere) 1 else 0
        val occupiedMain = minOf(main, standing - occupiedSidings + own)
        return StationRefugeProfile(
            stationId = stop.stationIndex.toString(),
            stationName = stop.name,
            totalTracks = tracks,
            mainTracks = main,
            occupiedMainTracks = occupiedMain,
            sidingTracks = sidings,
            occupiedSidingTracks = occupiedSidings,
            sidingEffectiveLengthM = if (sidings > 0) ASSUMED_SIDING_METRES else 0,
            isDoubleIslandPlatform = checkIslands && tracks >= OvertakeLoopPrioritySpec.DOUBLE_ISLAND_MIN_TRACKS &&
                occupiedSidings < sidings,
            isPocketSiding = false,
        )
    }

    private fun nearStop(train: OvertakeCorridorTrain, stop: OvertakeCorridorStop): Boolean {
        val dx = (train.x - stop.x).toDouble()
        val dz = (train.z - stop.z).toDouble()
        return kotlin.math.sqrt(dx * dx + dz * dz) <= AT_STOP_METRES
    }

    /** iOS `describe(...)`: the report's sentences, word for word. */
    fun describe(
        slow: OvertakeCorridorTrain,
        fast: OvertakeCorridorTrain,
        current: StationRefugeProfile,
        destination: String,
        decision: OvertakeDecisionResult,
        connection: OvertakeDecisionResult?,
        departureSecondsOfDay: Long,
        layoutAssumed: Boolean,
        language: AdvisorLanguage,
    ): OvertakeLoopPriorityReport? {
        fun label(train: OvertakeCorridorTrain): String {
            val kind = when (train.tier) {
                TrainServiceClass.FREIGHT_LIGHT, TrainServiceClass.FREIGHT_HEAVY -> language.pick("Freight", "貨列", "貨物")
                TrainServiceClass.LOCAL -> language.pick("Local", "區間車", "各駅停車")
                TrainServiceClass.RAPID -> language.pick("Rapid", "快速", "快速")
                TrainServiceClass.EXPRESS -> language.pick("Express", "急行", "優等列車")
                TrainServiceClass.LIMITED_EXPRESS -> language.pick("Limited express", "特急", "特急")
            }
            return "${train.name} ($kind)"
        }
        val action = when (decision.selectedAction) {
            OvertakeAction.ESCAPE_TO_NEXT_REFUGE ->
                language.pick("Run ahead to $destination", "先跑到$destination", "${destination}まで先行")
            OvertakeAction.PASS_THROUGH_REFUGE, OvertakeAction.TIMED_TRANSFER_REFUGE ->
                language.pick("Wait here for the faster train", "在本站待避，讓快車先行", "この駅で後続の速い列車を待避")
            OvertakeAction.SKIP_TO_NEXT_LONG_SIDING ->
                language.pick("Use the longer siding at $destination", "改到${destination}的長副線待避", "${destination}の長い待避線で待避")
            OvertakeAction.HOLD_AT_UPSTREAM_STATION ->
                language.pick("Hold at the previous station", "在前一站等候", "一つ手前の駅で待機")
            OvertakeAction.REJECT_INPUT -> return null
        }
        val margin = decision.expressClearMarginSec
        val signed = if (margin > 0) "+$margin" else "$margin"
        val hold = decision.slowExtraHoldSec
        val transfer = connection?.let { trial ->
            if (OvertakeDecisionFlag.CROSS_PLATFORM_TRANSFER_GUARANTEED in trial.flags) {
                language.pick(
                    "Cross-platform connection possible with ${trial.slowExtraHoldSec} s of extra waiting.",
                    "慢車多等 ${trial.slowExtraHoldSec} 秒，可在同一月台對側接續。",
                    "先行列車があと${trial.slowExtraHoldSec}秒待てば、同じホームの向かい側で接続できます。",
                )
            } else {
                language.pick(
                    "No cross-platform connection for this pair.",
                    "這兩班車無法在同一月台對側接續。",
                    "この2列車は同じホームの向かい側では接続できません。",
                )
            }
        }
        val length = slow.lengthMetres
        val siding = current.sidingEffectiveLengthM
        val available = current.mainTracks - current.occupiedMainTracks
        val warning = when {
            OvertakeDecisionFlag.EMERGENCY_MAIN_TRACK_VIOLATED in decision.flags -> language.pick(
                "All main tracks are occupied. Keep one clear for emergencies.",
                "正線已滿，須保留一股緊急逃生正線。",
                "本線がすべて埋まっています。緊急時に備えて1線空けてください。",
            )
            current.sidingTracks == 0 -> language.pick("No siding at this station.", "本站無待避副線。", "この駅に待避線はありません。")
            current.sidingTracks == current.occupiedSidingTracks ->
                language.pick("All sidings are occupied.", "待避副線已滿。", "待避線がすべて埋まっています。")
            length > siding -> language.pick(
                "The train is too long for the siding.", "列車超過待避副線有效長。", "列車が待避線の有効長を超えています。",
            )
            else -> null
        }
        val time = ShinkansenBoardRules.hhmm(departureSecondsOfDay)
        return OvertakeLoopPriorityReport(
            title = language.pick("Overtaking margins and connections", "待避線緩急接續與超越餘裕顧問", "待避線での緩急接続と先行余裕"),
            corridor = "$time · ${current.stationName} → $destination",
            trains = language.pick(
                "${label(slow)} followed by ${label(fast)}",
                "${label(slow)} 在前，${label(fast)} 在後",
                "先行 ${label(slow)}・後続 ${label(fast)}",
            ),
            recommendation = action,
            timing = language.pick(
                "Run-ahead margin $signed s · Extra wait $hold s",
                "先跑餘裕 $signed 秒 · 額外等候 $hold 秒",
                "先行余裕 ${signed}秒・追加待ち時間 ${hold}秒",
            ),
            transfer = transfer,
            clearance = language.pick(
                "Estimates · Train $length m · Siding $siding m · Free main tracks $available",
                "估算 · 車長 $length 公尺 · 副線有效長 $siding 公尺 · 空正線 $available 股",
                "推定値・列車長 $length m・待避線有効長 $siding m・空いている本線 ${available}線",
            ),
            warning = warning,
            decision = decision,
            connection = connection,
            layoutAssumed = layoutAssumed,
        )
    }
}
