package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TimetableAnomalyConstants as C

/**
 * Decision 1720: the train diagram's service diagnostics, a port of iOS
 * `Sources/GamePresentation/TrainDiagramAnomalyAdvisor.swift` (decision 1620)
 * with the parts of the engine it runs on,
 * `TimetableAnomalyRerouteEngine.swift` and the contract values of
 * `TimetableAnomalyRerouteSpec.swift` (decision 1521): bunching, a stop
 * between stations, a short terminal turnaround, the severity ladder, and
 * the regional delay refunds and reputation points. The detour ranking of
 * decision 1521 is not used by the diagram and is not ported. Whole numbers
 * in `Long` as Swift's 64-bit `Int`. Pure Kotlin: the caller hands in the
 * diagram's samples and trips; nothing here reads GameCore.
 */

// MARK: - Contract values (decision 1521)

object TimetableAnomalyConstants {
    const val BUNCHING_HEADWAY_PERMILLE = 400L
    const val BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC = 180L
    const val STALL_WARNING_SEC = 360L
    const val DEADLOCK_RED_LINE_SEC = 600L
    const val WARNING_IMPACT_SEC = 300L
    const val CRITICAL_IMPACT_SEC = 900L
    const val WARNING_ANOMALY_COUNT = 2
    const val CRITICAL_ANOMALY_COUNT = 3
    const val MAX_PENALTY_PER_INCIDENT = 25L
    const val PERMILLE_DENOMINATOR = 1_000L
    const val MAXIMUM_INPUT_VALUE = 1_000_000_000L

    /** GameCore's `ServiceDwell.terminalMinimum`: a metro terminal's 42 s (420 tenths). */
    const val TERMINAL_MINIMUM_SEC = 42L
}

enum class TimetableAnomalyKind(val raw: String) {
    HEADWAY_BUNCHING("headwayBunching"),
    TERMINAL_TURNAROUND_SHORTFALL("terminalTurnaroundShortfall"),
    MISSED_TRANSFER_CASCADE("missedTransferCascade"),
    PROLONGED_SECTION_STALL("prolongedSectionStall"),
}

/** The four-step severity, in rising order. */
enum class TimetableAnomalySeverity(val raw: String) {
    NORMAL("normal"),
    ADVISORY("advisory"),
    WARNING("warning"),
    CRITICAL("critical"),
}

data class TimetableAnomalyObservation(
    val kind: TimetableAnomalyKind,
    val subjectId: String,
    val scheduledHeadwaySec: Long = 0,
    val measuredHeadwaySec: Long = 0,
    val arrivalSec: Long = 0,
    val minimumTurnaroundSec: Long = 0,
    val nextDepartureSec: Long = 0,
    val feederArrivalSec: Long = 0,
    val minimumWalkSec: Long = 0,
    val connectingDepartureSec: Long = 0,
    val maximumWaitGraceSec: Long = 0,
    val stallSec: Long = 0,
    val isInStation: Boolean = false,
) {
    companion object {
        fun bunching(id: String, scheduledHeadwaySec: Long, measuredHeadwaySec: Long) = TimetableAnomalyObservation(
            TimetableAnomalyKind.HEADWAY_BUNCHING, id,
            scheduledHeadwaySec = scheduledHeadwaySec, measuredHeadwaySec = measuredHeadwaySec,
        )

        fun turnaround(id: String, arrivalSec: Long, minimumTurnaroundSec: Long, nextDepartureSec: Long) =
            TimetableAnomalyObservation(
                TimetableAnomalyKind.TERMINAL_TURNAROUND_SHORTFALL, id,
                arrivalSec = arrivalSec, minimumTurnaroundSec = minimumTurnaroundSec, nextDepartureSec = nextDepartureSec,
            )

        fun transfer(
            id: String, feederArrivalSec: Long, minimumWalkSec: Long, connectingDepartureSec: Long, maximumWaitGraceSec: Long,
        ) = TimetableAnomalyObservation(
            TimetableAnomalyKind.MISSED_TRANSFER_CASCADE, id,
            feederArrivalSec = feederArrivalSec, minimumWalkSec = minimumWalkSec,
            connectingDepartureSec = connectingDepartureSec, maximumWaitGraceSec = maximumWaitGraceSec,
        )

        fun stall(id: String, stallSec: Long, isInStation: Boolean) = TimetableAnomalyObservation(
            TimetableAnomalyKind.PROLONGED_SECTION_STALL, id, stallSec = stallSec, isInStation = isInStation,
        )
    }
}

enum class TimetableDelayRegion(val raw: String, val currencyUnit: String) {
    TAIWAN("taiwan", "TWD"),
    JAPAN("japan", "JPY"),
    HONG_KONG("hongKong", "HKD-cent"),
    FINLAND("finland", "EUR-cent"),
}

enum class TimetableDelayServiceCategory(val raw: String, val regions: List<TimetableDelayRegion>) {
    TAIWAN_INTERCITY("taiwanIntercity", listOf(TimetableDelayRegion.TAIWAN)),
    JAPAN_EXPRESS("japanExpress", listOf(TimetableDelayRegion.JAPAN)),
    URBAN_METRO("urbanMetro", listOf(TimetableDelayRegion.TAIWAN, TimetableDelayRegion.JAPAN, TimetableDelayRegion.HONG_KONG)),
    FINLAND_RAIL("finlandRail", listOf(TimetableDelayRegion.FINLAND)),
}

enum class TimetableRefundBase(val raw: String) { NONE("none"), WHOLE_FARE("wholeFare"), EXPRESS_SURCHARGE("expressSurcharge") }

data class TimetableRefundTier(
    val category: TimetableDelayServiceCategory,
    val lowerMin: Long,
    val upperMinExclusive: Long?,
    val refundPermille: Long,
    val base: TimetableRefundBase,
    val issuesCertificate: Boolean,
    val reputationBonusPoints: Long,
) {
    fun contains(delayMin: Long): Boolean = delayMin >= lowerMin && (upperMinExclusive?.let { delayMin < it } ?: true)
}

data class TimetableReputationRule(val category: TimetableDelayServiceCategory, val minutesPerPoint: Long)

data class TimetableDelayIncident(
    val region: TimetableDelayRegion,
    val category: TimetableDelayServiceCategory,
    val delayMin: Long,
    val wholeFareMinor: Long,
    val expressSurchargeMinor: Long,
)

/** Why the engine refused an input (iOS `TimetableAnomalyRerouteError`, the cases the diagram can meet). */
sealed class TimetableAnomalyError(message: String) : Exception(message) {
    class OutOfRange(val field: String) : TimetableAnomalyError("outOfRange $field")
    class RegionCategoryMismatch(val region: TimetableDelayRegion, val category: TimetableDelayServiceCategory) :
        TimetableAnomalyError("regionCategoryMismatch ${region.raw} ${category.raw}")
    class MissingReputationRule(val category: TimetableDelayServiceCategory) :
        TimetableAnomalyError("missingReputationRule ${category.raw}")
    class OverlappingTiers(val category: TimetableDelayServiceCategory, val minute: Long) :
        TimetableAnomalyError("overlappingTiers ${category.raw} $minute")
}

object TimetableAnomalyRegistry {
    private val T = TimetableDelayServiceCategory.TAIWAN_INTERCITY
    private val J = TimetableDelayServiceCategory.JAPAN_EXPRESS
    private val U = TimetableDelayServiceCategory.URBAN_METRO
    private val F = TimetableDelayServiceCategory.FINLAND_RAIL

    val refundTiers: List<TimetableRefundTier> = listOf(
        TimetableRefundTier(T, 30, 60, 500, TimetableRefundBase.WHOLE_FARE, false, 3),
        TimetableRefundTier(T, 60, null, 1_000, TimetableRefundBase.WHOLE_FARE, false, 6),
        TimetableRefundTier(J, 120, null, 1_000, TimetableRefundBase.EXPRESS_SURCHARGE, false, 8),
        TimetableRefundTier(U, 20, null, 0, TimetableRefundBase.NONE, true, 5),
        TimetableRefundTier(F, 60, 120, 250, TimetableRefundBase.WHOLE_FARE, false, 2),
        TimetableRefundTier(F, 120, null, 500, TimetableRefundBase.WHOLE_FARE, false, 4),
    )

    val reputationRules: List<TimetableReputationRule> = listOf(
        TimetableReputationRule(T, 5),
        TimetableReputationRule(J, 10),
        TimetableReputationRule(U, 2),
        TimetableReputationRule(F, 10),
    )
}

// MARK: - The engine (iOS TimetableAnomalyRerouteEngine, detection and compensation)

object TimetableAnomalyEngine {
    data class DetectedAnomaly(
        val kind: TimetableAnomalyKind,
        val subjectId: String,
        /** The headway lost, the turnaround short, the transfer missed by, the stall. */
        val impactSec: Long,
        /** Bunching only: the measured headway in permille of the timetabled. */
        val headwayPermille: Long?,
        /** Stall only: seconds left before the red line (0 once reached). */
        val leadSec: Long?,
    )

    data class AnomalyReport(
        val severity: TimetableAnomalySeverity,
        val anomalies: List<DetectedAnomaly>,
        val maxImpactSec: Long,
    )

    data class CompensationResult(
        val refundPermille: Long,
        val base: TimetableRefundBase,
        /** In the region's smallest currency unit, rounded down. */
        val amountMinor: Long,
        val issuesCertificate: Boolean,
        val reputationPenaltyPoints: Long,
    )

    /** The anomaly an observation shows, or `null`; throws for an input out of range. */
    fun detect(observation: TimetableAnomalyObservation): DetectedAnomaly? {
        validate(observation)
        val o = observation
        return when (o.kind) {
            TimetableAnomalyKind.HEADWAY_BUNCHING -> {
                if (o.scheduledHeadwaySec < C.BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC) return null
                if (o.measuredHeadwaySec * C.PERMILLE_DENOMINATOR >= C.BUNCHING_HEADWAY_PERMILLE * o.scheduledHeadwaySec) return null
                val permille = o.measuredHeadwaySec * C.PERMILLE_DENOMINATOR / o.scheduledHeadwaySec
                DetectedAnomaly(o.kind, o.subjectId, o.scheduledHeadwaySec - o.measuredHeadwaySec, permille, null)
            }
            TimetableAnomalyKind.TERMINAL_TURNAROUND_SHORTFALL -> {
                val shortfall = o.arrivalSec + o.minimumTurnaroundSec - o.nextDepartureSec
                if (shortfall <= 0) null else DetectedAnomaly(o.kind, o.subjectId, shortfall, null, null)
            }
            TimetableAnomalyKind.MISSED_TRANSFER_CASCADE -> {
                val missedBy = o.feederArrivalSec + o.minimumWalkSec - (o.connectingDepartureSec + o.maximumWaitGraceSec)
                if (missedBy <= 0) null else DetectedAnomaly(o.kind, o.subjectId, missedBy, null, null)
            }
            TimetableAnomalyKind.PROLONGED_SECTION_STALL -> {
                if (o.isInStation || o.stallSec < C.STALL_WARNING_SEC) return null
                val lead = maxOf(0L, C.DEADLOCK_RED_LINE_SEC - o.stallSec)
                DetectedAnomaly(o.kind, o.subjectId, o.stallSec, null, lead)
            }
        }
    }

    /**
     * Critical: a stall at the red line, three anomalies or 900 s of impact;
     * warning: any stall, two anomalies or 300 s; advisory: anything else
     * found; normal: nothing found.
     */
    fun severity(anomalies: List<DetectedAnomaly>): TimetableAnomalySeverity {
        if (anomalies.isEmpty()) return TimetableAnomalySeverity.NORMAL
        val maxImpact = anomalies.maxOf { it.impactSec }
        val stalls = anomalies.filter { it.kind == TimetableAnomalyKind.PROLONGED_SECTION_STALL }
        val redLine = stalls.any { it.impactSec >= C.DEADLOCK_RED_LINE_SEC }
        if (redLine || anomalies.size >= C.CRITICAL_ANOMALY_COUNT || maxImpact >= C.CRITICAL_IMPACT_SEC) {
            return TimetableAnomalySeverity.CRITICAL
        }
        if (stalls.isNotEmpty() || anomalies.size >= C.WARNING_ANOMALY_COUNT || maxImpact >= C.WARNING_IMPACT_SEC) {
            return TimetableAnomalySeverity.WARNING
        }
        return TimetableAnomalySeverity.ADVISORY
    }

    fun classify(observations: List<TimetableAnomalyObservation>): AnomalyReport {
        val found = observations.mapNotNull { detect(it) }
        return AnomalyReport(severity(found), found, found.maxOfOrNull { it.impactSec } ?: 0L)
    }

    /** The tier a delay falls in, or `null` below the first. */
    fun refundTier(
        category: TimetableDelayServiceCategory,
        delayMin: Long,
        tiers: List<TimetableRefundTier> = TimetableAnomalyRegistry.refundTiers,
    ): TimetableRefundTier? {
        val matching = tiers.filter { it.category == category && it.contains(delayMin) }
        if (matching.size > 1) throw TimetableAnomalyError.OverlappingTiers(category, delayMin)
        return matching.firstOrNull()
    }

    fun compensate(incident: TimetableDelayIncident): CompensationResult {
        validate(incident)
        val rule = TimetableAnomalyRegistry.reputationRules.firstOrNull { it.category == incident.category }
        if (rule == null || rule.minutesPerPoint <= 0) throw TimetableAnomalyError.MissingReputationRule(incident.category)
        val tier = refundTier(incident.category, incident.delayMin)
        val base = tier?.base ?: TimetableRefundBase.NONE
        val refundPermille = tier?.refundPermille ?: 0L
        val amountBase = when (base) {
            TimetableRefundBase.NONE -> 0L
            TimetableRefundBase.WHOLE_FARE -> incident.wholeFareMinor
            TimetableRefundBase.EXPRESS_SURCHARGE -> incident.expressSurchargeMinor
        }
        val amount = amountBase * refundPermille / C.PERMILLE_DENOMINATOR
        val points = minOf(C.MAX_PENALTY_PER_INCIDENT, incident.delayMin / rule.minutesPerPoint + (tier?.reputationBonusPoints ?: 0L))
        return CompensationResult(refundPermille, base, amount, tier?.issuesCertificate ?: false, points)
    }

    /** The audit line of an anomaly case of decision 1521. */
    fun formatAnomalies(id: String, observations: List<TimetableAnomalyObservation>): String {
        val report = classify(observations)
        val items = report.anomalies.joinToString("; ") { anomaly ->
            var text = "${anomaly.kind.raw} ${anomaly.subjectId}"
            anomaly.headwayPermille?.let { text += " headway=$it‰" }
            text += " impact=${anomaly.impactSec}s"
            anomaly.leadSec?.let { text += " lead=${it}s" }
            text
        }
        return "$id anomaly severity=${report.severity.raw} count=${report.anomalies.size} maxImpact=${report.maxImpactSec}s [$items]"
    }

    /** The audit line of a refund case of decision 1521. */
    fun formatRefund(id: String, incident: TimetableDelayIncident): String {
        val result = compensate(incident)
        return "$id refund region=${incident.region.raw} category=${incident.category.raw} delay=${incident.delayMin}min " +
            "tier=${result.refundPermille}‰ base=${result.base.raw} amount=${result.amountMinor} ${incident.region.currencyUnit} " +
            "certificate=${if (result.issuesCertificate) "yes" else "no"} reputation=-${result.reputationPenaltyPoints}"
    }

    private fun checkRange(value: Long, field: String) {
        if (value < 0 || value > C.MAXIMUM_INPUT_VALUE) throw TimetableAnomalyError.OutOfRange(field)
    }

    private fun validate(o: TimetableAnomalyObservation) {
        checkRange(o.scheduledHeadwaySec, "scheduledHeadwaySec")
        checkRange(o.measuredHeadwaySec, "measuredHeadwaySec")
        checkRange(o.arrivalSec, "arrivalSec")
        checkRange(o.minimumTurnaroundSec, "minimumTurnaroundSec")
        checkRange(o.nextDepartureSec, "nextDepartureSec")
        checkRange(o.feederArrivalSec, "feederArrivalSec")
        checkRange(o.minimumWalkSec, "minimumWalkSec")
        checkRange(o.connectingDepartureSec, "connectingDepartureSec")
        checkRange(o.maximumWaitGraceSec, "maximumWaitGraceSec")
        checkRange(o.stallSec, "stallSec")
    }

    private fun validate(incident: TimetableDelayIncident) {
        checkRange(incident.delayMin, "delayMin")
        checkRange(incident.wholeFareMinor, "wholeFareMinor")
        checkRange(incident.expressSurchargeMinor, "expressSurchargeMinor")
        if (incident.region !in incident.category.regions) {
            throw TimetableAnomalyError.RegionCategoryMismatch(incident.region, incident.category)
        }
    }
}

// MARK: - The diagram's inputs (iOS TrainDiagram's Point, Running and Trip)

/** A point of the diagram: seconds of game time, and the station row (fractions between rows). */
data class AnomalyDiagramPoint(val time: Long, val place: Double)

/** A train running a trip now (iOS `TrainDiagram.Running`). */
data class AnomalyDiagramRunning(
    val trainId: Long,
    val name: String,
    /** Whole seconds behind its timetable, 0 when on time or early. */
    val lateSeconds: Long,
) {
    val lateMinutes: Long get() = minOf(lateSeconds, 24L * 3600L) / 60
    val isLate: Boolean get() = lateMinutes >= 1
}

/** One timetabled trip of the diagram (iOS `TrainDiagram.Trip`). */
data class AnomalyDiagramTrip(
    val id: String,
    val trainId: Long?,
    val name: String,
    val service: Int,
    val isEmptyRun: Boolean,
    val lines: List<List<AnomalyDiagramPoint>>,
)

/**
 * The call a train is approaching (or occupying), in the same cycle as
 * [AnomalyDiagramTrip.lines]. Actual times refer to this call and the one before.
 */
data class DiagramAnomalySample(
    val running: AnomalyDiagramRunning,
    val scheduledArrival: Long,
    val lastDeparture: Long? = null,
    val arrived: Long? = null,
    val heldBetweenStops: Boolean = false,
    val express: Boolean = false,
)

/** What of a train type decides an express (iOS `TrainType`). */
data class AnomalyTrainTypeTraits(val isHighSpeed: Boolean, val isRailwayFamily: Boolean, val fareClass: Long)

// MARK: - The report (iOS TrainDiagramAnomalyReport)

data class TrainDiagramAnomalyReport(
    val severity: TimetableAnomalySeverity,
    val badge: String,
    val title: String,
    val anomalies: List<Item>,
    val compensationTitle: String,
    val compensation: List<Compensation>,
    val compensationRules: String?,
    val thresholdsTitle: String,
    val thresholds: String,
) {
    data class Item(
        val id: String,
        val kind: TimetableAnomalyKind,
        val severity: TimetableAnomalySeverity,
        val impactSec: Long,
        val title: String,
        val detail: String,
    )

    data class Compensation(val id: Long, val summary: String, val refundPercent: Long, val penaltyPoints: Long)
}

object TrainDiagramAnomalyAdvisor {
    /**
     * iOS `report(for:in:language:)`'s per-train step: the sample of one
     * running train, or `null` when it is running empty or has no timetable
     * call. `stopArrival` is the timetabled arrival of the call it is at or
     * heading for, `cycle` and `period` its timetable cycle; `arrivedAt` is
     * set while it waits at that stop; a train between stops with no running
     * curve, or standing still, counts as held.
     */
    fun sample(
        running: AnomalyDiagramRunning,
        isDeadheading: Boolean,
        stopArrival: Long?,
        cycle: Long,
        period: Long?,
        lastDeparture: Long?,
        arrivedAt: Long?,
        hasRunCurve: Boolean,
        movementRate: Long,
        express: Boolean,
    ): DiagramAnomalySample? {
        if (isDeadheading || stopArrival == null) return null
        val due = stopArrival + cycle * (period ?: 0L)
        // A delay carried out of a station alone is not a stall. Without a
        // running curve, lateness is the proxy for a hold.
        val held = arrivedAt == null && (!hasRunCurve || movementRate == 0L)
        return DiagramAnomalySample(running, due, lastDeparture, arrivedAt, held, express)
    }

    fun isExpress(type: AnomalyTrainTypeTraits?, highSpeedLine: Boolean): Boolean {
        if (type == null) return highSpeedLine
        return highSpeedLine || type.isHighSpeed || (type.isRailwayFamily && type.fareClass > 1_000)
    }

    fun delayRegion(region: AdvisorRailRegion?): TimetableDelayRegion = when (region) {
        AdvisorRailRegion.TAIWAN, null -> TimetableDelayRegion.TAIWAN
        AdvisorRailRegion.KYUSHU, AdvisorRailRegion.KANSAI -> TimetableDelayRegion.JAPAN
        AdvisorRailRegion.HONG_KONG -> TimetableDelayRegion.HONG_KONG
        AdvisorRailRegion.ROVANIEMI -> TimetableDelayRegion.FINLAND
    }

    fun category(region: TimetableDelayRegion, express: Boolean): TimetableDelayServiceCategory = when (region) {
        TimetableDelayRegion.TAIWAN ->
            if (express) TimetableDelayServiceCategory.TAIWAN_INTERCITY else TimetableDelayServiceCategory.URBAN_METRO
        TimetableDelayRegion.JAPAN ->
            if (express) TimetableDelayServiceCategory.JAPAN_EXPRESS else TimetableDelayServiceCategory.URBAN_METRO
        TimetableDelayRegion.HONG_KONG -> TimetableDelayServiceCategory.URBAN_METRO
        TimetableDelayRegion.FINLAND -> TimetableDelayServiceCategory.FINLAND_RAIL
    }

    /**
     * A shared destination in one direction and service pattern. Departures
     * on the same leg are compared directly; across legs, arrivals at the
     * same end shifted by each train's live delay, as the chart does.
     */
    private data class Approach(
        val sample: DiagramAnomalySample,
        val service: Int,
        val outbound: Boolean,
        val end: Int,
        val due: Long,
        val expected: Long,
        val from: Int,
        val departure: Long,
        val turnaround: Long?,
    )

    private val approachOrder = compareBy<Approach>(
        { it.service }, { it.end }, { if (it.outbound) 1 else 0 }, { it.expected }, { it.sample.running.trainId },
    )

    /** Swift `Int(exactly:)` of a row. */
    private fun exactRow(place: Double): Int? {
        if (!place.isFinite() || place != Math.floor(place)) return null
        if (place < Int.MIN_VALUE.toDouble() || place > Int.MAX_VALUE.toDouble()) return null
        return place.toInt()
    }

    private fun approach(sample: DiagramAnomalySample, trips: List<AnomalyDiagramTrip>, lastRow: Int, isRing: Boolean): Approach? {
        for (trip in trips) {
            for (points in trip.lines) {
                val call = points.indexOfFirst { it.time == sample.scheduledArrival }
                if (call <= 0) continue
                val from = exactRow(points[call - 1].place) ?: continue
                val to = exactRow(points[call].place) ?: continue
                if (from == to) continue
                val outbound = to > from
                var end = to
                var arrival = call
                var departure = call
                for (index in (call + 1) until points.size) {
                    val row = exactRow(points[index].place) ?: return null
                    if (row != end) {
                        if ((row > end) != outbound) break
                        end = row
                        arrival = index
                    }
                    departure = index
                }
                val due = points[arrival].time
                val estimate = try {
                    Math.addExact(due, sample.running.lateSeconds)
                } catch (ignored: ArithmeticException) {
                    return null
                }
                val atEnd = arrival == call
                val expected = if (atEnd) sample.arrived ?: estimate else estimate
                // Only a continued trip in the opposite direction proves this
                // train works the departure. Unassigned runs are never paired.
                val turns = !isRing && (end == 0 || end == lastRow) && departure + 1 < points.size
                return Approach(
                    sample, trip.service, outbound, end, due, expected, from, points[call - 1].time,
                    if (turns) points[departure].time - due else null,
                )
            }
        }
        return null
    }

    fun report(
        samples: List<DiagramAnomalySample>,
        trips: List<AnomalyDiagramTrip>,
        lastRow: Int,
        isRing: Boolean = false,
        freight: Boolean = false,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): TrainDiagramAnomalyReport {
        val copy = DiagramAnomalyCopy(language)
        val area = delayRegion(region)
        val byTrain = LinkedHashMap<Long, MutableList<AnomalyDiagramTrip>>()
        for (trip in trips) {
            if (trip.isEmptyRun) continue
            val train = trip.trainId ?: continue
            byTrain.getOrPut(train) { mutableListOf() }.add(trip)
        }
        val found = mutableListOf<TimetableAnomalyEngine.DetectedAnomaly>()
        val items = mutableListOf<TrainDiagramAnomalyReport.Item>()
        val refunds = mutableListOf<TrainDiagramAnomalyReport.Compensation>()
        val approaches = mutableListOf<Approach>()

        fun check(observation: TimetableAnomalyObservation, names: String, measuredDepartures: Boolean = false) {
            val hit = try {
                TimetableAnomalyEngine.detect(observation)
            } catch (ignored: TimetableAnomalyError) {
                null
            } ?: return
            found.add(hit)
            val severity = TimetableAnomalyEngine.severity(listOf(hit))
            items.add(
                TrainDiagramAnomalyReport.Item(
                    id = "${hit.kind.raw}-${hit.subjectId}", kind = hit.kind, severity = severity, impactSec = hit.impactSec,
                    title = "${copy.status(severity)} · $names", detail = copy.detail(hit, measuredDepartures),
                ),
            )
        }

        for (sample in samples) {
            val train = sample.running
            val id = train.trainId.toString()
            if (sample.heldBetweenStops) {
                check(TimetableAnomalyObservation.stall(id, train.lateSeconds, sample.arrived != null), train.name)
            }
            if (!freight && train.isLate) compensation(sample, area, copy)?.let(refunds::add)
            val leg = approach(sample, byTrain[train.trainId].orEmpty(), lastRow, isRing) ?: continue
            approaches.add(leg)
            val dwell = leg.turnaround
            if (dwell != null) {
                // Relative times keep the engine's inputs bounded even in old
                // worlds and credit an early arrival with extra dwell.
                val start = minOf(leg.expected, leg.due)
                check(
                    TimetableAnomalyObservation.turnaround(
                        id, leg.expected - start, C.TERMINAL_MINIMUM_SEC, leg.due - start + dwell,
                    ),
                    train.name,
                )
            }
        }

        approaches.sortWith(approachOrder)
        for ((a, b) in approaches.zipWithNext()) {
            if (a.service != b.service || a.end != b.end || a.outbound != b.outbound) continue
            val first = a.sample.running
            val second = b.sample.running
            val left = a.sample.lastDeparture
            val next = b.sample.lastDeparture
            val planned: Long
            val measured: Long
            val measuredDepartures: Boolean
            if (a.from == b.from && left != null && next != null) {
                planned = kotlin.math.abs(b.departure - a.departure)
                measured = kotlin.math.abs(next - left)
                measuredDepartures = true
            } else {
                planned = kotlin.math.abs(b.due - a.due)
                measured = b.expected - a.expected
                measuredDepartures = false
            }
            check(
                TimetableAnomalyObservation.bunching("${first.trainId}-${second.trainId}", planned, measured),
                "${first.name} · ${second.name}", measuredDepartures,
            )
        }
        val severity = TimetableAnomalyEngine.severity(found)
        return TrainDiagramAnomalyReport(
            severity = severity,
            badge = copy.badge(severity, items.size, refunds.size),
            title = copy.title,
            anomalies = items,
            compensationTitle = copy.compensationTitle(area, refunds.isEmpty()),
            compensation = refunds,
            compensationRules = if (freight) null else copy.rules(area),
            thresholdsTitle = copy.thresholdsTitle,
            thresholds = copy.thresholds,
        )
    }

    private fun compensation(
        sample: DiagramAnomalySample,
        region: TimetableDelayRegion,
        copy: DiagramAnomalyCopy,
    ): TrainDiagramAnomalyReport.Compensation? {
        val train = sample.running
        val category = category(region, sample.express)
        val minutes = train.lateMinutes
        val tier = try {
            TimetableAnomalyEngine.refundTier(category, minutes)
        } catch (ignored: TimetableAnomalyError) {
            null
        } ?: return null
        // The diagram has no ticket: only the share, the base and the points,
        // never a made-up fare or an amount of money.
        val incident = TimetableDelayIncident(region, category, minutes, 0, 0)
        val result = try {
            TimetableAnomalyEngine.compensate(incident)
        } catch (ignored: TimetableAnomalyError) {
            return null
        }
        val percent = result.refundPermille * 100 / C.PERMILLE_DENOMINATOR
        val text = copy.refund(minutes, tier.lowerMin, percent, result.base, result.reputationPenaltyPoints)
        return TrainDiagramAnomalyReport.Compensation(train.trainId, "${train.name} · $text", percent, result.reputationPenaltyPoints)
    }
}

/** The diagnostics' words in the three languages, as iOS writes them. */
private class DiagramAnomalyCopy(val language: AdvisorLanguage) {
    private fun localized(zh: String, en: String, ja: String) = language.pick(en, zh, ja)

    val title: String get() = localized("運行診斷", "Service diagnostics", "運行診断")
    val thresholdsTitle: String get() = localized("判斷門檻", "Alert thresholds", "判定基準")

    fun status(severity: TimetableAnomalySeverity): String = when (severity) {
        TimetableAnomalySeverity.NORMAL -> localized("運行正常", "Normal", "平常運転")
        TimetableAnomalySeverity.ADVISORY -> localized("提醒", "Advisory", "注意")
        TimetableAnomalySeverity.WARNING -> localized("警示", "Warning", "警戒")
        TimetableAnomalySeverity.CRITICAL -> localized("嚴重異常", "Critical", "重大異常")
    }

    fun badge(severity: TimetableAnomalySeverity, count: Int, refunds: Int): String {
        if (count > 0) return "${status(severity)} · $count"
        if (refunds > 0) return localized("誤點風險", "Delay risk", "遅延リスク") + " · $refunds"
        return status(TimetableAnomalySeverity.NORMAL)
    }

    fun detail(hit: TimetableAnomalyEngine.DetectedAnomaly, measuredDepartures: Boolean): String {
        val seconds = hit.impactSec
        return when (hit.kind) {
            TimetableAnomalyKind.HEADWAY_BUNCHING -> if (measuredDepartures) {
                localized(
                    "串車，實際發車間距比表定短 $seconds 秒",
                    "Bunching. Departures were $seconds s closer than scheduled.",
                    "団子運転。発車間隔が所定より${seconds}秒短縮",
                )
            } else {
                localized(
                    "串車，預估到達間距比表定短 $seconds 秒",
                    "Bunching. Arrivals estimated $seconds s closer than scheduled.",
                    "団子運転。到着間隔が所定より約${seconds}秒短縮する見込み",
                )
            }
            TimetableAnomalyKind.PROLONGED_SECTION_STALL -> localized(
                "疑似區間停滯，已誤點 $seconds 秒",
                "Possible stop between stations. $seconds s late.",
                "駅間停車の可能性。${seconds}秒の遅れ",
            )
            TimetableAnomalyKind.TERMINAL_TURNAROUND_SHORTFALL -> localized(
                "終點站折返時間估計不足 $seconds 秒",
                "Terminal turnaround short by an estimated $seconds s.",
                "終着駅での折り返し時間が約${seconds}秒不足",
            )
            TimetableAnomalyKind.MISSED_TRANSFER_CASCADE -> localized(
                "轉乘時間不足 $seconds 秒", "Connection short by $seconds s.", "乗り換え時間が${seconds}秒不足",
            )
        }
    }

    fun compensationTitle(region: TimetableDelayRegion, empty: Boolean): String {
        val name = when (region) {
            TimetableDelayRegion.TAIWAN -> localized("台灣", "Taiwan", "台湾")
            TimetableDelayRegion.JAPAN -> localized("日本", "Japan", "日本")
            TimetableDelayRegion.HONG_KONG -> localized("香港", "Hong Kong", "香港")
            TimetableDelayRegion.FINLAND -> localized("芬蘭", "Finland", "フィンランド")
        }
        val caption = if (empty) {
            localized("未達補償門檻", "No compensation due", "補償基準未満")
        } else {
            localized("退費與聲譽風險試算", "Estimated refund and reputation risk", "払い戻しと評判への影響の試算")
        }
        return "$name · $caption"
    }

    fun rules(region: TimetableDelayRegion): String {
        val tiers = TimetableAnomalyRegistry.refundTiers.filter { region in it.category.regions }
        return tiers.joinToString("\n") { tier ->
            val service = when (tier.category) {
                TimetableDelayServiceCategory.TAIWAN_INTERCITY -> localized("城際", "Intercity", "都市間列車")
                TimetableDelayServiceCategory.JAPAN_EXPRESS -> localized("特急", "Express", "特急")
                TimetableDelayServiceCategory.URBAN_METRO -> localized("通勤", "Commuter", "通勤列車")
                TimetableDelayServiceCategory.FINLAND_RAIL -> localized("鐵路", "Rail", "鉄道")
            }
            val minutes = tier.lowerMin
            val delay = localized("滿 $minutes 分", "$minutes+ min", "${minutes}分以上")
            val percent = tier.refundPermille * 100 / C.PERMILLE_DENOMINATOR
            "$service · $delay · ${share(percent, tier.base)}"
        }
    }

    fun share(percent: Long, base: TimetableRefundBase): String = when (base) {
        TimetableRefundBase.WHOLE_FARE -> localized("退票價 $percent%", "$percent% of the fare", "運賃の$percent%を払い戻し")
        TimetableRefundBase.EXPRESS_SURCHARGE -> localized(
            "只退特急費 $percent%", "$percent% of the express surcharge only", "特急料金のみ$percent%を払い戻し",
        )
        TimetableRefundBase.NONE -> localized("開立誤點證明，不退費", "Delay certificate only, no refund", "遅延証明書のみ、払い戻しなし")
    }

    fun refund(minutes: Long, threshold: Long, percent: Long, base: TimetableRefundBase, points: Long): String {
        val share = share(percent, base)
        return localized(
            "誤點 $minutes 分，達 $threshold 分門檻。$share，聲譽 −$points",
            "$minutes min late ($threshold min threshold). $share. Reputation −$points",
            "${minutes}分遅延（基準${threshold}分）。$share。評判 −$points",
        )
    }

    val thresholds: String
        get() {
            val gap = C.BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC
            val percent = C.BUNCHING_HEADWAY_PERMILLE * 100 / C.PERMILLE_DENOMINATOR
            val stall = C.STALL_WARNING_SEC
            val critical = C.DEADLOCK_RED_LINE_SEC
            val turn = C.TERMINAL_MINIMUM_SEC
            return localized(
                "表定班距至少 $gap 秒，同向班距低於表定的 $percent% 即為串車。\n區間疑似停滯且誤點達 $stall 秒時警示，達 $critical 秒為嚴重異常。\n終點站折返至少需要 $turn 秒。",
                "Bunching occurs below $percent% of a scheduled gap of at least $gap s in the same direction.\nA possible stop between stations triggers a warning at $stall s late and becomes critical at $critical s.\nAllow at least $turn s to turn around.",
                "同方向の所定間隔が${gap}秒以上で、その$percent%未満なら団子運転です。\n駅間停車が疑われる場合、遅れが${stall}秒で警戒、${critical}秒で重大異常です。\n折り返しには最低${turn}秒必要です。",
            )
        }
}
