package io.github.a91453.railwaygame

import java.util.Locale
import kotlin.math.roundToLong

/**
 * Decision 1724: what the finance and line panels show from the three
 * operations advisors of decision 1720, built from what those panels already
 * read (the economy summary, the line summary and stops, the train diagram's
 * live trains). Pure Kotlin, JVM-testable: the cards only lay these states
 * out; every number and every advisor sentence is decided here.
 */
object OperationalAdvisorLanguage {
    /** The advisors' language for a locale's language code ("zh", "ja", anything else English). */
    fun of(languageCode: String?): AdvisorLanguage =
        when (languageCode?.lowercase(Locale.ROOT)?.substringBefore('-')?.substringBefore('_')) {
            "zh" -> AdvisorLanguage.TRADITIONAL_CHINESE
            "ja" -> AdvisorLanguage.JAPANESE
            else -> AdvisorLanguage.ENGLISH
        }
}

// MARK: - E-ticket clearing (decision 1623)

/** One operator's share of the day's card takings. */
data class FinanceClearingAllocationRow(val name: String, val amountText: String, val permille: Int)

/** The e-ticket clearing card of the finance panel. */
sealed interface FinanceClearingCardState {
    /** No fare has been taken today yet: the card says so and shows no split. */
    data object NoFaresYet : FinanceClearingCardState

    data class Ready(
        val systemName: String,
        val basis: String,
        val grossText: String,
        val feeLabel: String,
        val feeText: String,
        val netLabel: String,
        val netText: String,
        /** What the operators keep, in permille of the takings (the bar). */
        val netPermille: Int,
        val splitLabel: String,
        val allocations: List<FinanceClearingAllocationRow>,
        val ruleSummary: String,
        val summary: TodayICClearingSummary,
    ) : FinanceClearingCardState
}

object FinanceClearingPresenter {
    /** `part` of `whole` in permille, 0..1000, never overflowing. */
    fun permille(part: Long, whole: Long): Int {
        if (whole <= 0L || part <= 0L) return 0
        if (part >= whole) return 1000
        val value = java.math.BigInteger.valueOf(part).multiply(java.math.BigInteger.valueOf(1000L))
            .divide(java.math.BigInteger.valueOf(whole))
        return value.toInt().coerceIn(0, 1000)
    }

    /**
     * The card for today's economy: its fare-paying trips and its takings,
     * as decision 1623's estimate counts them. `null` before the world has
     * given a summary.
     */
    fun present(
        economy: WorldEconomySummary?,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): FinanceClearingCardState? {
        val e = economy ?: return null
        return present(e.todayFareTrips, e.todayRevenueCents, region, language)
    }

    /** The card for today's trip log, settled as iOS `TripSettlements` does. */
    fun present(
        trips: List<SettlementTripRecord>,
        nowSeconds: Long,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): FinanceClearingCardState {
        val settled = TripSettlementAdvisor.settle(trips, nowSeconds)
        return present(settled.completed.toLong(), settled.faresCents, region, language)
    }

    fun present(
        completed: Long,
        faresCents: Long,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): FinanceClearingCardState {
        val count = completed.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt()
        val summary = TodayICClearingSummary.estimate(region, count, faresCents, language)
            ?: return FinanceClearingCardState.NoFaresYet
        return FinanceClearingCardState.Ready(
            systemName = summary.systemName,
            basis = summary.basis,
            grossText = summary.amountText(summary.gross),
            feeLabel = summary.feeLabel,
            feeText = summary.amountText(summary.clearingFee),
            netLabel = summary.netLabel,
            netText = summary.amountText(summary.operatorNet),
            netPermille = permille(summary.operatorNet, summary.gross),
            splitLabel = summary.splitLabel,
            allocations = summary.allocations.map {
                FinanceClearingAllocationRow(it.name, summary.amountText(it.amountCents), permille(it.amountCents, summary.operatorNet))
            },
            ruleSummary = summary.ruleSummary,
            summary = summary,
        )
    }
}

// MARK: - Replacement buses and turnbacks (decision 1631)

/** Why a line is out of service. */
enum class LineDisruptionCause {
    /** The player suspended it. */
    PAUSED,

    /** Its trains are assigned and it is in service hours, yet none runs. */
    NOT_RUNNING,
}

/** How far the trains still on the line can turn back beside the cut. */
enum class TurnbackCoverage { BOTH_ENDS, ONE_END, NONE }

/** A stop of the line as the bridge estimate reads it. */
data class LineDisruptionStop(
    val name: String,
    /** Scene position in metres. */
    val x: Float,
    val z: Float,
    val waitingForLine: Long,
)

data class LineDisruptionEstimateRow(
    val id: String,
    val corridor: String,
    val busesNeeded: Long,
    val busesDispatched: Long,
    val busShortfall: Long,
    /** Minutes between coaches, rounded up; `null` when none can run. */
    val busHeadwayMinutes: Long?,
    val seatsPerHour: Long,
    val strandedPax: Long,
    val guidance: BusBridgeGuidance,
    val turnback: TurnbackCoverage,
    val trainsetsAssigned: Long,
    val trainsetsNeeded: Long,
    val fleetText: String,
    val guidanceText: String,
    val turnbackText: String,
    val settlementText: String,
)

data class LineDisruptionAdvisoryState(
    val lineIndex: Int,
    val lineName: String,
    val cause: LineDisruptionCause,
    val isDrill: Boolean,
    val title: String,
    val note: String,
    val estimates: List<LineDisruptionEstimateRow>,
)

object LineDisruptionPresenter {
    /**
     * Why [line] is out of service, or `null` when it runs or only sleeps.
     * `operating` is the dispatch state's answer for this line when the
     * panel has one. A line outside its service hours (the list's "Off
     * hours") is not a disruption.
     */
    fun cause(line: LineSummary, operating: Boolean? = null): LineDisruptionCause? {
        if (line.isFreight || line.stopCount < 2) return null
        if (operating == false) return LineDisruptionCause.PAUSED
        val inServiceHours = line.serviceLevel != ServiceLevelKind.CLOSED
        if (inServiceHours && line.assignedTrains > 0 && line.activeTrains == 0 && !line.isOpenNow) {
            return LineDisruptionCause.NOT_RUNNING
        }
        return null
    }

    /** The lines of the list that are out of service, in the list's order. */
    fun disruptedLines(lines: List<LineSummary>): List<LineSummary> = lines.filter { cause(it) != null }

    /**
     * Decision 1724: a line out of service end to end, as the advisor's
     * network snapshot. Its stops get ids by their order (a ring's repeated
     * first station stays two calls); the one journey of the open line is
     * every leg in order, all of it lost now, so the advisor sees one cut
     * from the first stop to the last; every rider waiting for the line
     * waits at the cut; a full day's boardings stand in for the day's trips.
     */
    fun wholeLineNetwork(line: LineSummary, stops: List<LineDisruptionStop>): BusBridgeNetwork {
        val ids = stops.indices.map { it.toLong() }
        val legs = (0 until stops.size - 1).map { i ->
            val dx = (stops[i + 1].x - stops[i].x).toDouble()
            val dz = (stops[i + 1].z - stops[i].z).toDouble()
            val metres = kotlin.math.sqrt(dx * dx + dz * dz).let { if (it.isFinite()) it.roundToLong() else 0L }
            BusBridgeJourneyLeg(i, i + 1, metres.coerceIn(0L, BusBridgeConstants.MAXIMUM_INPUT_VALUE) *
                TrackClosureBusBridgeAdvisor.UNITS_PER_METRE)
        }
        val broken = legs.flatMap { listOf(BusBridgeLeg(it.from, it.to), BusBridgeLeg(it.to, it.from)) }
        val stranded = stops.fold(0L) { sum, stop ->
            (sum + stop.waitingForLine.coerceAtLeast(0L)).coerceAtMost(BusBridgeConstants.MAXIMUM_INPUT_VALUE)
        }
        val daily = (if (line.yesterdayBoardings > 0L) line.yesterdayBoardings else line.todayBoardings)
            .coerceIn(0L, BusBridgeConstants.MAXIMUM_INPUT_VALUE * 24L)
        val first = ids.firstOrNull()
        val last = ids.lastOrNull()
        return BusBridgeNetwork(
            lines = listOf(
                BusBridgeLine(
                    id = line.id,
                    name = line.name,
                    stops = ids,
                    isFreight = line.isFreight,
                    isHighSpeed = line.isHighSpeed,
                    isRing = false,
                    assignedTrains = line.assignedTrains,
                    current = BusBridgeDrivenParts(emptyList(), broken),
                    open = BusBridgeDrivenParts(listOf(BusBridgeJourney(legs, false, 0L, 0L)), emptyList()),
                    peakHeadway = line.headwayMinutes.takeIf { it > 0L },
                ),
            ),
            stations = stops.mapIndexed { i, stop -> i.toLong() to stop.name }.toMap(),
            hasClosure = true,
            waiting = if (first != null && last != null && stranded > 0L) {
                mapOf(first to listOf(BusBridgeWaitingGroup(line.id, last, stranded)))
            } else {
                emptyMap()
            },
            dailyTrips = if (first != null) mapOf(first to daily) else emptyMap(),
            isTaiwan = false,
        )
    }

    /** The card for a line out of service end to end, or `null` when it runs. */
    fun present(
        line: LineSummary,
        stops: List<LineDisruptionStop>,
        operating: Boolean?,
        language: AdvisorLanguage,
    ): LineDisruptionAdvisoryState? {
        val cause = cause(line, operating) ?: return null
        return present(wholeLineNetwork(line, stops), line.id, line.index, line.name, cause, language)
            // A line the estimate cannot size still says it is out of service.
            ?: LineDisruptionAdvisoryState(line.index, line.name, cause, false, "", "", emptyList())
    }

    /**
     * The card from a network snapshot with the line's real closures (a cut
     * between two stations leaves trains to turn back at both ends). Only
     * this line's estimates; `null` when the advisor has none for it.
     */
    fun present(
        network: BusBridgeNetwork,
        lineId: Long,
        lineIndex: Int,
        lineName: String,
        cause: LineDisruptionCause,
        language: AdvisorLanguage,
    ): LineDisruptionAdvisoryState? {
        val advisor = TrackClosureBusBridgeAdvisor.advise(network, language) ?: return null
        val prefix = "line-$lineId-"
        val estimates = if (advisor.isDrill) advisor.estimates else advisor.estimates.filter { it.id.startsWith(prefix) }
        if (estimates.isEmpty()) return null
        return LineDisruptionAdvisoryState(
            lineIndex = lineIndex,
            lineName = lineName,
            cause = cause,
            isDrill = advisor.isDrill,
            title = advisor.title(language),
            note = advisor.note(language),
            estimates = estimates.map { row(it, language) },
        )
    }

    private fun row(estimate: TrackClosureBusBridgeAdvisor.Estimate, language: AdvisorLanguage): LineDisruptionEstimateRow {
        val fleet = estimate.bridge.fleet
        val plan = estimate.turnback
        val coverage = when {
            plan == null -> TurnbackCoverage.NONE
            plan.south != null && estimate.secondStation != null -> TurnbackCoverage.BOTH_ENDS
            else -> TurnbackCoverage.ONE_END
        }
        val sides = listOfNotNull(plan?.north, plan?.south?.takeIf { coverage == TurnbackCoverage.BOTH_ENDS })
        return LineDisruptionEstimateRow(
            id = estimate.id,
            corridor = estimate.corridor,
            busesNeeded = fleet.requiredBuses,
            busesDispatched = fleet.dispatchedBuses,
            busShortfall = fleet.shortfallBuses,
            busHeadwayMinutes = fleet.headwaySec?.let { BusBridgeEngine.ceilDiv(it, 60L) },
            seatsPerHour = fleet.hourlyCapacityPax,
            strandedPax = estimate.request.strandedPax,
            guidance = estimate.bridge.guidance,
            turnback = coverage,
            trainsetsAssigned = sides.sumOf { it.trainsetsAssigned },
            trainsetsNeeded = sides.sumOf { it.trainsetsNeeded },
            fleetText = estimate.fleetText(language),
            guidanceText = estimate.guidanceText(language),
            turnbackText = estimate.turnbackText(language),
            settlementText = estimate.settlementText(language),
        )
    }
}

// MARK: - Train diagram diagnostics (decision 1620)

/** The kinds of pill the banner shows. */
enum class DiagramAnomalyPillKind { BUNCHING, HEADWAY_GAP, TURNAROUND, STALL, TRANSFER }

data class DiagramAnomalyPill(
    val kind: DiagramAnomalyPillKind,
    val count: Int,
    val severity: TimetableAnomalySeverity,
    val maxImpactSec: Long,
)

/** One line under the pills: who, and what was found. */
data class DiagramAnomalyLine(val title: String, val detail: String, val severity: TimetableAnomalySeverity)

data class DiagramAnomalySummaryState(
    val status: Status,
    val severity: TimetableAnomalySeverity,
    val title: String,
    /** The advisor's badge ("Normal", "Warning · 2"). */
    val badge: String,
    val pills: List<DiagramAnomalyPill>,
    val lines: List<DiagramAnomalyLine>,
    /** Trains whose place and direction were read. */
    val trainsChecked: Int,
    val thresholds: String,
) {
    enum class Status {
        /** Closed now, no headway to compare with, or fewer than two stops. */
        NO_SERVICE,
        HEALTHY,
        ANOMALIES,
    }

    val anomalyCount: Int get() = pills.sumOf { it.count }
}

object DiagramAnomalyPresenter {
    /** Lines under the pills, at most. */
    const val MAX_LINES = 3

    /** A gap this many times the headway or more is a hole in the service. */
    const val GAP_FACTOR = 2L

    /** A gap this many times the headway or more is a warning, not an advisory. */
    const val GAP_WARNING_FACTOR = 3L

    /** A train standing within this of either end (fraction of the line) is laying over. */
    const val LAYOVER_EDGE = 0.002f

    /** A live train with its estimated departure from its first stop and arrival at its last. */
    data class Run(
        val trainId: Long,
        val name: String,
        val outbound: Boolean,
        val departed: Long,
        val arrives: Long,
    )

    /**
     * Seconds after leaving the first stop of its direction that a run is at
     * [progress] (0 there, 1 at the last stop), at [segment] seconds between
     * stops and [dwell] at each one between.
     */
    fun elapsedAt(progress: Float, rows: FloatArray, segment: DoubleArray, dwell: Double): Double {
        val points = LineDiagramMath.tripPoints(0.0, rows, segment, dwell)
        if (points.isEmpty()) return 0.0
        val p = progress.coerceIn(0f, 1f)
        for (i in 0 until points.size - 1) {
            val (t0, y0) = points[i]
            val (t1, y1) = points[i + 1]
            if (y1 == y0) {
                if (p == y0) return t0
                continue
            }
            if (p in minOf(y0, y1)..maxOf(y0, y1)) {
                val f = ((p - y0) / (y1 - y0)).toDouble()
                return t0 + (t1 - t0) * f
            }
        }
        return points.last().first
    }

    /**
     * The live trains of [diagram] as runs: where each left its first stop
     * and when it reaches its last, from its place and the cadence's run
     * times. Trains with no direction, or standing at either end, are left out.
     */
    fun runs(
        diagram: LineDiagram,
        segment: DoubleArray,
        nowSeconds: Long,
        names: (Long) -> String = { "#$it" },
        dwell: Double = LineDiagramMath.DWELL_SECONDS,
    ): List<Run> {
        val stationY = FloatArray(diagram.stations.size) { diagram.stations[it].y }
        if (stationY.size < 2 || segment.size != stationY.size - 1) return emptyList()
        // Progress along each direction, 0 at its first stop.
        val outboundRows = FloatArray(stationY.size) { stationY[it] }
        val reversedSegment = segment.reversedArray()
        val inboundRows = FloatArray(stationY.size) { 1f - stationY[stationY.size - 1 - it] }
        val outboundTotal = elapsedAt(1f, outboundRows, segment, dwell)
        val inboundTotal = elapsedAt(1f, inboundRows, reversedSegment, dwell)
        val out = ArrayList<Run>()
        for (train in diagram.liveTrains) {
            val direction = train.direction ?: continue
            val outbound = direction == DiagramDirection.OUTBOUND
            val progress = if (outbound) train.y else 1f - train.y
            if (!train.moving && (progress <= LAYOVER_EDGE || progress >= 1f - LAYOVER_EDGE)) continue
            val elapsed = if (outbound) {
                elapsedAt(progress, outboundRows, segment, dwell)
            } else {
                elapsedAt(progress, inboundRows, reversedSegment, dwell)
            }
            val total = if (outbound) outboundTotal else inboundTotal
            if (!elapsed.isFinite() || !total.isFinite() || total <= 0.0) continue
            val departed = nowSeconds - elapsed.roundToLong()
            val arrives = nowSeconds + (total - elapsed).roundToLong().coerceAtLeast(0L)
            out.add(Run(train.trainId, names(train.trainId), outbound, departed, maxOf(arrives, departed + 1L)))
        }
        return out
    }

    /**
     * The first departure the other way from the end [run] reaches, at or
     * after its arrival: the cadence leaves the first stop on the clock every
     * [headway] from midnight and the last stop half a headway later.
     */
    fun nextOppositeDeparture(run: Run, headway: Long, nowSeconds: Long, timeOfDaySeconds: Double): Long {
        val midnight = nowSeconds - LineDiagramMath.wrapSecondsOfDay(timeOfDaySeconds).toLong()
        val phase = if (run.outbound) headway / 2L else 0L
        val since = run.arrives - midnight - phase
        val k = Math.floorDiv(since + headway - 1L, headway)
        return midnight + phase + k * headway
    }

    /**
     * The advisor's inputs for [runs]: per direction, in order of leaving,
     * the k-th run holds the k-th slot of the cadence after the first, so the
     * timetabled gap between neighbours is one headway and the measured gap
     * is how far apart they really left. Each run's one trip leaves its slot,
     * reaches its last stop when the run will, and (not on a ring) goes on
     * the other way at the cadence's next departure from there. No train's
     * lateness is known here, so none is late.
     */
    fun advisorInputs(
        runs: List<Run>,
        headway: Long,
        lastRow: Int,
        isRing: Boolean,
        nowSeconds: Long,
        timeOfDaySeconds: Double,
    ): Pair<List<DiagramAnomalySample>, List<AnomalyDiagramTrip>> {
        val samples = ArrayList<DiagramAnomalySample>()
        val trips = ArrayList<AnomalyDiagramTrip>()
        for (outbound in listOf(true, false)) {
            val ordered = runs.filter { it.outbound == outbound }.sortedWith(compareBy({ it.departed }, { it.trainId }))
            val first = ordered.firstOrNull() ?: continue
            ordered.forEachIndexed { k, run ->
                val slot = first.departed + k * headway
                if (slot == run.arrives) return@forEachIndexed
                val start = if (outbound) 0 else lastRow
                val end = if (outbound) lastRow else 0
                val points = mutableListOf(
                    AnomalyDiagramPoint(slot, start.toDouble()),
                    AnomalyDiagramPoint(run.arrives, end.toDouble()),
                )
                if (!isRing && lastRow >= 1) {
                    val next = nextOppositeDeparture(run, headway, nowSeconds, timeOfDaySeconds)
                    val after = if (outbound) lastRow - 1 else 1
                    points.add(AnomalyDiagramPoint(next, end.toDouble()))
                    points.add(AnomalyDiagramPoint(next + 1L, after.toDouble()))
                }
                trips.add(AnomalyDiagramTrip("run-${run.trainId}", run.trainId, run.name, 0, false, listOf(points)))
                samples.add(
                    DiagramAnomalySample(
                        running = AnomalyDiagramRunning(run.trainId, run.name, 0L),
                        scheduledArrival = run.arrives,
                        lastDeparture = run.departed,
                    ),
                )
            }
        }
        return samples to trips
    }

    /** Neighbours of one direction that left [GAP_FACTOR] headways apart or more (Android's own check). */
    fun gaps(runs: List<Run>, headway: Long): List<Pair<Run, Long>> {
        if (headway < TimetableAnomalyConstants.BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC) return emptyList()
        val out = ArrayList<Pair<Run, Long>>()
        for (outbound in listOf(true, false)) {
            val ordered = runs.filter { it.outbound == outbound }.sortedWith(compareBy({ it.departed }, { it.trainId }))
            for ((a, b) in ordered.zipWithNext()) {
                val measured = b.departed - a.departed
                if (measured >= GAP_FACTOR * headway) out.add(b to measured - headway)
            }
        }
        return out
    }

    private fun pillKind(kind: TimetableAnomalyKind): DiagramAnomalyPillKind = when (kind) {
        TimetableAnomalyKind.HEADWAY_BUNCHING -> DiagramAnomalyPillKind.BUNCHING
        TimetableAnomalyKind.TERMINAL_TURNAROUND_SHORTFALL -> DiagramAnomalyPillKind.TURNAROUND
        TimetableAnomalyKind.PROLONGED_SECTION_STALL -> DiagramAnomalyPillKind.STALL
        TimetableAnomalyKind.MISSED_TRANSFER_CASCADE -> DiagramAnomalyPillKind.TRANSFER
    }

    /**
     * The banner for a line's diagram. [inService] is the diagram's own
     * "draw the cadence" answer; [headwayMinutes] the line's (none: nothing
     * to compare against).
     */
    fun present(
        diagram: LineDiagram,
        stops: List<DiagramStopInput>,
        headwayMinutes: Long,
        speedKmh: Double,
        inService: Boolean,
        nowSeconds: Long,
        timeOfDaySeconds: Double,
        isRing: Boolean,
        isFreight: Boolean,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
        names: (Long) -> String = { "#$it" },
    ): DiagramAnomalySummaryState {
        val segment = LineDiagramMath.segmentSeconds(LineDiagramMath.cumulativeDistances(stops), speedKmh)
        val headway = headwayMinutes * 60L
        val runs = if (inService && headwayMinutes > 0L && diagram.drawable) {
            runs(diagram, segment, nowSeconds, names)
        } else {
            emptyList()
        }
        val (samples, trips) = advisorInputs(runs, headway, diagram.stations.size - 1, isRing, nowSeconds, timeOfDaySeconds)
        val report = TrainDiagramAnomalyAdvisor.report(
            samples, trips, diagram.stations.size - 1, isRing, isFreight, region, language,
        )
        if (!inService || headwayMinutes <= 0L || !diagram.drawable) {
            return DiagramAnomalySummaryState(
                DiagramAnomalySummaryState.Status.NO_SERVICE, TimetableAnomalySeverity.NORMAL, report.title,
                report.badge, emptyList(), emptyList(), 0, report.thresholds,
            )
        }
        val gaps = gaps(runs, headway)
        val pills = report.anomalies.groupBy { pillKind(it.kind) }.map { (kind, items) ->
            DiagramAnomalyPill(kind, items.size, items.maxOf { it.severity }, items.maxOf { it.impactSec })
        }.toMutableList()
        if (gaps.isNotEmpty()) {
            val worst = gaps.maxOf { it.second }
            val severity = if (gaps.any { it.second + headway >= GAP_WARNING_FACTOR * headway }) {
                TimetableAnomalySeverity.WARNING
            } else {
                TimetableAnomalySeverity.ADVISORY
            }
            pills.add(DiagramAnomalyPill(DiagramAnomalyPillKind.HEADWAY_GAP, gaps.size, severity, worst))
        }
        pills.sortWith(compareByDescending<DiagramAnomalyPill> { it.severity }.thenBy { it.kind })
        val severity = pills.maxOfOrNull { it.severity } ?: TimetableAnomalySeverity.NORMAL
        val lines = report.anomalies
            .sortedWith(compareByDescending<TrainDiagramAnomalyReport.Item> { it.severity }.thenByDescending { it.impactSec })
            .take(MAX_LINES)
            .map { DiagramAnomalyLine(it.title, it.detail, it.severity) }
        return DiagramAnomalySummaryState(
            status = if (pills.isEmpty()) DiagramAnomalySummaryState.Status.HEALTHY else DiagramAnomalySummaryState.Status.ANOMALIES,
            severity = severity,
            title = report.title,
            badge = report.badge,
            pills = pills,
            lines = lines,
            trainsChecked = runs.size,
            thresholds = report.thresholds,
        )
    }
}

// MARK: - Decision 1727: LED departure board, overtaking, traction power

/** One train row of the 3D frame ([WorldFrame.trains3d]) as the decision 1727 presenters read it. */
data class FrameTrainRow(
    val trainId: Long,
    val x: Float,
    val z: Float,
    val yawRadians: Float,
    val moving: Boolean,
    val deadhead: Boolean,
    val cars: Int,
    /** The formation's length, car ends included, whole metres rounded up (0 when not known). */
    val lengthMetres: Int,
)

object FrameTrainRows {
    private const val CARS_OFFSET = 6
    private const val PITCH_OFFSET = 7

    /** The first [count] rows of [trains3d] ([GameCoreNative.TRAIN_3D_STRIDE] floats each). */
    fun read(trains3d: FloatArray, count: Int): List<FrameTrainRow> {
        val rows = FleetOverviewMath.rowCount(trains3d, count)
        val out = ArrayList<FrameTrainRow>(rows)
        for (row in 0 until rows) {
            val base = row * GameCoreNative.TRAIN_3D_STRIDE
            val state = FleetOverviewMath.stateAt(trains3d, row)
            val carsRaw = trains3d[base + CARS_OFFSET]
            val pitchRaw = trains3d[base + PITCH_OFFSET]
            val cars = if (carsRaw.isFinite() && carsRaw > 0f) carsRaw.roundToLong().toInt() else 0
            val pitch = if (pitchRaw.isFinite() && pitchRaw > 0f) pitchRaw.toDouble() else 0.0
            out.add(
                FrameTrainRow(
                    trainId = trainIdAt(trains3d, row),
                    x = trains3d[base + 1],
                    z = trains3d[base + 3],
                    yawRadians = trains3d[base + 4],
                    moving = (state and 1) != 0,
                    deadhead = (state and 2) != 0,
                    cars = cars,
                    lengthMetres = kotlin.math.ceil(cars * pitch).toInt().coerceAtLeast(0),
                ),
            )
        }
        return out
    }
}

/** Decision 1727 (iOS decision 1628): the station panel's LED departure board. */
object StationDepartureBoardPresenter {
    private val shinkansenWords = listOf("新幹線", "shinkansen")

    /** A line Japan runs as a Shinkansen, by its name or code. */
    fun isShinkansen(line: LineSummary): Boolean {
        val text = "${line.name} ${line.code}".lowercase(Locale.ROOT)
        return shinkansenWords.any { text.contains(it) }
    }

    /**
     * The board of the station [detail] from its upcoming trains (their
     * line, destination, time to arrive and lateness). Android knows no
     * timetable seconds: a train's expected departure is now plus its time
     * to arrive (now for one at the platform), its scheduled one that less
     * its lateness. Down is towards a corridor station further from Tokyo,
     * else towards a station later in the map's list. [nowSeconds] is the
     * game clock; `null` keeps the board's times relative to 0.
     */
    fun present(
        detail: StationDetail,
        lines: List<LineSummary>,
        stations: List<StationPlace>,
        nowSeconds: Long?,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): StationDepartureBoard? {
        val byIndex = lines.associateBy { it.index }
        val serving = detail.servingLineIndices.mapNotNull { byIndex[it] }.filter { !it.isFreight }
        val highSpeed = serving.any { it.isHighSpeed }
        val shinkansen = serving.any { it.isHighSpeed && isShinkansen(it) }
        val corridorRegion = ShinkansenBoardRules.corridorRegion(region)
        val node = ShinkansenBoardRules.corridorNode(detail.name)
        val corridor = corridorRegion != null && node?.region == corridorRegion
        val now = nowSeconds ?: 0L
        val hereOnCorridor = ShinkansenBoardRules.corridorIndex(detail.name)
        val calls = detail.arrivals.mapNotNull { arrival ->
            val line = byIndex[arrival.lineIndex]
            if (line != null && line.isFreight) return@mapNotNull null
            val fast = line?.isHighSpeed == true || corridor
            if (!fast) return@mapNotNull null
            // A train ending here is an arrival, not a departure.
            if (arrival.destStationIndex < 0 || arrival.destStationIndex == detail.stationIndex) return@mapNotNull null
            val destination = stations.getOrNull(arrival.destStationIndex)?.name ?: return@mapNotNull null
            val thereOnCorridor = ShinkansenBoardRules.corridorIndex(destination)
            val down = if (hereOnCorridor != null && thereOnCorridor != null && hereOnCorridor != thereOnCorridor) {
                thereOnCorridor > hereOnCorridor
            } else {
                arrival.destStationIndex > detail.stationIndex
            }
            val direction = if (down) BoardDirection.WESTBOUND else BoardDirection.EASTBOUND
            val expected = now + if (arrival.isAtStation) 0L else maxOf(0L, arrival.etaSeconds)
            val japanese = corridor || (line != null && isShinkansen(line))
            DepartureBoardCall(
                id = "t${arrival.trainId}|${arrival.destStationIndex}",
                direction = direction,
                number = ShinkansenBoardRules.trainNumber(arrival.trainId.coerceIn(0L, 100_000L).toInt(), direction),
                japanese = japanese,
                trainId = arrival.trainId,
                destinationName = destination,
                scheduledSeconds = expected - maxOf(0L, arrival.latenessSeconds),
                expectedSeconds = expected,
            )
        }
        val station = DepartureBoardStation(
            name = detail.name,
            closed = detail.operationMode == StationOperationKind.CLOSED,
            isDepot = detail.isDepot,
            isSignal = detail.isSignal,
            platformCount = detail.platformCount,
        )
        return StationDepartureBoardAdvisor.board(station, highSpeed, shinkansen, corridor, calls, now, language)
    }
}

/** Decision 1727 (iOS decision 1632): the train diagram's overtaking card. */
object OvertakeLoopPriorityPresenter {
    /** A line's tier as the overtaking rules rank it. */
    fun tierOf(line: LineSummary): TrainServiceClass =
        OvertakeLoopPriorityAdvisor.tierOf(line.isFreight, line.isHighSpeed, line.name, line.code)

    /**
     * The first upcoming overtake on [line]'s stops: its own trains and
     * every other line's trains running along its stops ([trains], the
     * frame's rows; [lineOf] tells a train's line). Trains running empty are
     * left out, as iOS leaves out empty runs. [platformCounts] gives the
     * stations' platforms where known (station index → count).
     */
    fun present(
        line: LineSummary,
        lines: List<LineSummary>,
        stops: List<DiagramStopInput>,
        trains: List<FrameTrainRow>,
        lineOf: (Long) -> Int?,
        timeOfDaySeconds: Double,
        platformCounts: Map<Int, Int>,
        language: AdvisorLanguage,
    ): OvertakeLoopPriorityReport? {
        if (line.isFreight || stops.size < 2) return null
        val byIndex = lines.associateBy { it.index }
        val corridorTrains = trains.mapNotNull { row ->
            if (row.deadhead) return@mapNotNull null
            val index = lineOf(row.trainId) ?: return@mapNotNull null
            val owner = (if (index == line.index) line else byIndex[index]) ?: return@mapNotNull null
            val tier = tierOf(owner)
            OvertakeCorridorTrain(
                trainId = row.trainId,
                name = owner.name,
                lineIndex = index,
                tier = tier,
                speedKmh = OvertakeLoopPriorityAdvisor.speedKmh(tier, owner.isHighSpeed),
                lengthMetres = row.lengthMetres,
                x = row.x,
                z = row.z,
                yawRadians = row.yawRadians,
                moving = row.moving,
                callsAtCorridorStops = index == line.index,
            )
        }
        val corridor = stops.map { stop ->
            OvertakeCorridorStop(stop.name, stop.stationIndex, stop.x, stop.z, platformCounts[stop.stationIndex])
        }
        val time = if (timeOfDaySeconds.isFinite()) timeOfDaySeconds.toLong() else 0L
        return OvertakeLoopPriorityAdvisor.report(line.index, corridor, corridorTrains, time, language)
    }
}

/** Decision 1727 (iOS decision 1633): the fleet overview's traction power card. */
object TractionPowerPresenter {
    private val metroWords = listOf(
        "捷運", "地下鐵", "地下鉄", "地铁", "メトロ", "輕軌", "轻轨", "路面電車", "文湖", "環狀",
        "mrt", "metro", "subway", "lrt", "light rail", "tram",
    )
    private val dieselWords = listOf(
        "柴油", "柴聯", "非電化", "阿里山", "平溪", "集集", "內灣", "深澳", "diesel", "alishan", "pingxi", "jiji", "neiwan",
    )

    /** What a train of [line] is for its supply; a train of no known line is unclassified. */
    fun kindOf(line: LineSummary?): TractionTrainKind {
        if (line == null) return TractionTrainKind.UNKNOWN
        if (line.isHighSpeed) return TractionTrainKind.HIGH_SPEED
        val text = "${line.name} ${line.code}".lowercase(Locale.ROOT)
        if (dieselWords.any { text.contains(it) }) return TractionTrainKind.DIESEL
        if (metroWords.any { text.contains(it) }) return TractionTrainKind.METRO
        return TractionTrainKind.LOCAL
    }

    /**
     * The report of the fleet overview's trains: each line's trains are the
     * kind its line is, a train of no known line is unclassified. [rows]
     * (the frame's trains, when the caller has them) give each formation's
     * cars and length; without them the regional examples use their
     * reference train. `null` with no train (iOS shows no card then).
     */
    fun present(
        overview: FleetOverview,
        lines: List<LineSummary>,
        rows: List<FrameTrainRow>,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): TractionPowerNeutralSectionAdvisor.Report? {
        val byIndex = lines.associateBy { it.index }
        val byId = rows.associateBy { it.trainId }
        fun train(id: Long, line: LineSummary?): TractionFleetTrain {
            val row = byId[id]
            return TractionFleetTrain(
                trainId = id,
                name = line?.name ?: "#$id",
                kind = kindOf(line),
                cars = row?.cars ?: 0,
                lengthMetres = row?.lengthMetres ?: 0,
            )
        }
        val fleet = ArrayList<TractionFleetTrain>()
        for (summary in overview.lines) {
            val line = byIndex[summary.lineIndex]
            summary.trainIds.forEach { fleet.add(train(it, line)) }
        }
        overview.unassignedTrainIds.forEach { fleet.add(train(it, null)) }
        return TractionPowerNeutralSectionAdvisor.report(fleet, TractionRegion.of(region), language)
    }
}

// MARK: - Decision 1729: HSR against flights, terminus turnaround, holiday operations

/** Decision 1729 (iOS decision 1616): the finance panel's corridor pricing card. */
data class HsrAirPricingCardState(
    val insight: CorridorPricingCompetitionInsight,
    /** True when fewer lines were measured than run passengers (only lines whose stops are known). */
    val partialNetwork: Boolean,
)

object HsrAirPricingPresenter {
    /** World units between two stations' scene positions (metres), squared. */
    fun squaredDistanceUnits(a: StationPlace, b: StationPlace): Long {
        val dx = Math.round(((a.sceneX - b.sceneX).toDouble()).takeIf { it.isFinite() } ?: 0.0) *
            TrackClosureBusBridgeAdvisor.UNITS_PER_METRE
        val dz = Math.round(((a.sceneZ - b.sceneZ).toDouble()).takeIf { it.isFinite() } ?: 0.0) *
            TrackClosureBusBridgeAdvisor.UNITS_PER_METRE
        return dx * dx + dz * dz
    }

    /** iOS `lengthUnits(of:in:)`: the line's length stop to stop along straight lines, in world units. */
    fun lengthUnits(stops: List<StationPlace>): Long {
        var total = 0L
        for (i in 1 until stops.size) {
            total += HSRAirCompetitionPricingAdvisor.squareRoot(squaredDistanceUnits(stops[i - 1], stops[i]))
        }
        return total
    }

    /**
     * Android's reading of iOS `averageDelay`: no trip log, so the trains
     * running now. Only the latest train's lateness is known, so the late
     * trains count as that late and the others as on time (an upper bound).
     */
    fun delay(line: LineSummary): Pair<Int, CorridorDelaySource> {
        if (line.activeTrains <= 0) return 0 to CorridorDelaySource.NoRecord
        val late = line.lateTrains.coerceIn(0, line.activeTrains).toLong()
        val total = line.maxLatenessSeconds.coerceAtLeast(0L).coerceAtMost(Long.MAX_VALUE / maxOf(1L, late)) * late
        return HSRAirCompetitionPricingAdvisor.averageDelayMinutes(total, line.activeTrains.toLong()) to
            CorridorDelaySource.TrainsRunning(line.activeTrains)
    }

    /**
     * The card for the longest passenger line whose stops are known
     * ([knownStops]: line index → its stops' stations in order). `null`
     * outside management (fares change no one's trip in free play), without
     * such a line, or when the line is neither high-speed nor long enough to
     * compare with flights. Fares are the game's standard ones: Android
     * cannot read the player's fare rules, so the fare on the card is the
     * fare charged now.
     */
    fun present(
        economy: WorldEconomySummary?,
        lines: List<LineSummary>,
        knownStops: Map<Int, List<StationPlace>>,
        language: AdvisorLanguage,
    ): HsrAirPricingCardState? {
        if (economy == null || !economy.managementMode) return null
        val passenger = lines.filter { !it.isFreight && it.stopCount >= 2 }
        var best: Pair<LineSummary, Long>? = null
        for (line in passenger) {
            val stops = knownStops[line.index] ?: continue
            val units = lengthUnits(stops)
            if (units <= 0L) continue
            val current = best
            if (current == null || units > current.second || (units == current.second && line.id < current.first.id)) {
                best = line to units
            }
        }
        val (line, units) = best ?: return null
        val stops = knownStops.getValue(line.index)
        val km = HSRAirCompetitionPricingAdvisor.kilometres(units)
        val serviceTier = OvertakeLoopPriorityPresenter.tierOf(line)
        val tier = HSRAirCompetitionPricingAdvisor.tierOf(
            isHighSpeed = line.isHighSpeed,
            limitedExpressFare = serviceTier == TrainServiceClass.LIMITED_EXPRESS,
            dearerThanStandard = serviceTier == TrainServiceClass.EXPRESS || serviceTier == TrainServiceClass.RAPID,
            mostStationsPassed = 0,
            km = km,
        ) ?: return null
        val pattern = HSRAirCompetitionPricingAdvisor.pattern(tier, 0, stops.size)
        // The trip the fare is read for: the first stop to the one farthest from it.
        val first = stops.first()
        val far = stops.maxByOrNull { squaredDistanceUnits(first, it) } ?: return null
        if (far === first || squaredDistanceUnits(first, far) == 0L) return null
        val fare = HSRAirCompetitionPricingAdvisor.defaultCorridorFareCents(squaredDistanceUnits(first, far), line.isHighSpeed)
        val (minutes, source) = delay(line)
        val insight = HSRAirCompetitionPricingAdvisor.insight(
            lineId = line.id,
            lineName = line.name,
            km = km,
            tier = tier,
            pattern = pattern,
            averageDelayMinutes = minutes,
            delaySource = source,
            fareNowCents = fare,
            fareProposedCents = fare,
            language = language,
        ) ?: return null
        if (!line.isHighSpeed && !insight.comparesWithFlights) return null
        return HsrAirPricingCardState(insight, partialNetwork = knownStops.keys.count { k -> passenger.any { it.index == k } } < passenger.size)
    }
}

/** Decision 1729 (iOS decision 1621): the line detail's terminus turnaround card. */
data class TimetableTurnaroundCardState(
    val summary: TimetableTurnaroundSummary,
    /** The platform's length is not known on Android: taken as long enough for the train. */
    val platformAssumed: Boolean,
    /** No train of the line was on the map: the formation is the game's usual length. */
    val carsAssumed: Boolean,
)

object TimetableTurnaroundPresenter {
    /** iOS `ServiceLine.terminalDwellMinutes` × 60: the least a line's trains stay at either end. */
    const val TERMINAL_DWELL_SECONDS = 120

    /** A formation's cars when none of the line's trains is on the map (the game's new trains). */
    const val USUAL_CARS = 6

    /**
     * iOS `stockClass(for:)` with the train type read from the line: a
     * high-speed line's trains are cleaned as limited expresses (iOS has no
     * high-speed profile), a metro or light rail's as urban commuters, an
     * express's as reserved-seat trains; other lines in Taiwan are local
     * trains, elsewhere urban commuters.
     */
    fun stockClassOf(line: LineSummary, region: AdvisorRailRegion?): TerminusTurnaroundStockClass {
        if (line.isHighSpeed) return TerminusTurnaroundStockClass.LIMITED_EXPRESS
        if (TractionPowerPresenter.kindOf(line) == TractionTrainKind.METRO) return TerminusTurnaroundStockClass.URBAN_COMMUTER
        return when (OvertakeLoopPriorityPresenter.tierOf(line)) {
            TrainServiceClass.LIMITED_EXPRESS, TrainServiceClass.EXPRESS -> TerminusTurnaroundStockClass.TRA_RESERVED
            else -> if (region == null || region == AdvisorRailRegion.TAIWAN) {
                TerminusTurnaroundStockClass.TRA_LOCAL
            } else {
                TerminusTurnaroundStockClass.URBAN_COMMUTER
            }
        }
    }

    /** The longest formation of [line]'s trains on the map, or `null` when none is. */
    fun cars(line: LineSummary, rows: List<FrameTrainRow>, lineOf: (Long) -> Int?): Int? =
        rows.filter { !it.deadhead && it.cars > 0 && lineOf(it.trainId) == line.index }.maxOfOrNull { it.cars }

    /**
     * The turnaround at [line]'s last stop ([terminusName]) for its latest
     * train: iOS's estimate for a line without a timetable (the terminal
     * dwell, never less than two minutes) less that train's lateness. `null`
     * for a freight line, a ring (it never turns back) or fewer than two stops.
     */
    fun present(
        line: LineSummary,
        terminusName: String,
        cars: Int?,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): TimetableTurnaroundCardState? {
        if (line.isFreight || line.isRing || line.stopCount < 2) return null
        val stock = stockClassOf(line, region)
        val formation = (cars ?: USUAL_CARS).coerceIn(TimetableTurnaroundAdvisor.MINIMUM_CARS, TimetableTurnaroundAdvisor.MAXIMUM_CARS)
        val delay = if (line.lateTrains > 0) line.maxLatenessSeconds.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt() else 0
        val platform = TerminusTurnaroundCrewEngine.trainLengthM(formation, stock)
        val summary = TimetableTurnaroundAdvisor.summary(
            stock = stock,
            cars = formation,
            scheduledTurnaroundSec = TERMINAL_DWELL_SECONDS,
            arrivalDelaySec = delay,
            platformLengthM = platform,
            language = language,
            stationName = terminusName,
            estimated = true,
        ) ?: return null
        return TimetableTurnaroundCardState(summary, platformAssumed = true, carsAssumed = cars == null)
    }
}

/** Decision 1729 (iOS decision 1622): the station panel's holiday forecast. */
data class StationHolidayOpsCardState(
    val advisory: StationHolidayAdvisory,
    val lineIndex: Int,
    val daysAhead: Long,
)

object StationHolidayOpsPresenter {
    /** iOS `ServiceWindow.standard`: 06:00 to midnight. */
    const val FIRST_MINUTE = 360
    const val LAST_MINUTE = 1440

    /** iOS's load when no ordinary weekday is recorded: 900 permille. */
    const val USUAL_LOAD_PERMILLE = 900

    /** Terminal platforms where the line's ends are not known: two. */
    const val USUAL_TURNBACK_SLOTS = 2

    private val lightRailWords = listOf("輕軌", "轻轨", "路面電車", "lrt", "light rail", "tram")

    /** iOS `serviceClass(type:highSpeed:)` with the train type read from the line's kind and name. */
    fun serviceClassOf(line: LineSummary): MultiRegionHolidayServiceClass {
        val text = "${line.name} ${line.code}".lowercase(Locale.ROOT)
        val tier = OvertakeLoopPriorityPresenter.tierOf(line)
        return StationHolidayOperationsAdvisor.serviceClass(
            highSpeed = line.isHighSpeed,
            guidewayOrApm = lightRailWords.any { text.contains(it) },
            metro = TractionPowerPresenter.kindOf(line) == TractionTrainKind.METRO,
            dearerRailway = tier == TrainServiceClass.LIMITED_EXPRESS || tier == TrainServiceClass.EXPRESS,
        )
    }

    /**
     * One direction's trains over the standard service day: a timetabled
     * line's runs split between the two directions, else the day at the
     * line's headway (never under the game's two-minute least).
     */
    fun baseTrains(line: LineSummary): Int {
        if (line.hasRuns && line.runCount > 0) return (line.runCount + 1) / 2
        if (line.headwayMinutes <= 0L) return 0
        val headway = maxOf(line.headwayMinutes, StationHolidayOperationsAdvisor.MINIMUM_HEADWAY_MINUTES.toLong())
        return ((LAST_MINUTE - FIRST_MINUTE + headway - 1) / headway).toInt()
    }

    /** The station's busiest passenger line as iOS `primaryService` picks it (the lower id among equals). */
    fun primaryLine(detail: StationDetail, lines: List<LineSummary>): LineSummary? {
        val byIndex = lines.associateBy { it.index }
        return detail.servingLineIndices.mapNotNull { byIndex[it] }
            .filter { !it.isFreight && it.assignedTrains > 0 && baseTrains(it) > 0 }
            .sortedWith(compareByDescending<LineSummary> { baseTrains(it) }.thenBy { it.id })
            .firstOrNull()
    }

    fun service(line: LineSummary): StationHolidayOperationsAdvisor.Service = StationHolidayOperationsAdvisor.Service(
        name = line.name,
        serviceClass = serviceClassOf(line),
        baseTrains = baseTrains(line),
        firstMinute = FIRST_MINUTE,
        lastMinute = LAST_MINUTE,
        singleTrackSeconds = emptyList(),
        spareConsists = if (line.isOpenNow) (line.assignedTrains - line.activeTrains).coerceAtLeast(0) else 0,
        turnbackSlots = USUAL_TURNBACK_SLOTS,
        loadPermille = USUAL_LOAD_PERMILLE,
        stops = line.stopCount,
    )

    /**
     * The forecast for [detail] on game day [day] (`null` without a clock):
     * today's holiday or weekend, or the nearest holiday within the notice,
     * for the station's busiest line. A closed station, a depot or a signal
     * has none; nor has a map without a holiday profile (Rovaniemi). No
     * region follows Taiwan's calendar.
     */
    fun present(
        detail: StationDetail,
        lines: List<LineSummary>,
        day: Long?,
        region: AdvisorRailRegion?,
        language: AdvisorLanguage,
    ): StationHolidayOpsCardState? {
        val today = day ?: return null
        if (detail.isDepot || detail.isSignal || detail.operationMode == StationOperationKind.CLOSED) return null
        val map = region ?: AdvisorRailRegion.TAIWAN
        val event = StationHolidayOperationsAdvisor.event(map, today) ?: return null
        val line = primaryLine(detail, lines) ?: return null
        val advisory = StationHolidayOperationsAdvisor.advisory(event, service(line), language) ?: return null
        return StationHolidayOpsCardState(advisory, line.index, event.daysAhead)
    }

    /** Game day of the clock's [seconds]. */
    fun dayOf(seconds: Long): Long = Math.floorDiv(seconds, 86_400L)
}
