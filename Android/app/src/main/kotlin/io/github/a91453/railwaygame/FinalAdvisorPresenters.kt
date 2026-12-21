package io.github.a91453.railwaygame

import java.util.Locale

/**
 * Decision 1734: what the line, station, fleet and finance panels show from
 * the last four advisors of decision 1732 (line capacity, platform dwell, bus
 * operations, aircraft rotation), and the inputs the panels derive for the
 * freight and signalling cards of decision 1731. Pure Kotlin, JVM-testable:
 * every number is decided here; the cards ([io.github.a91453.railwaygame.ui.panels.LineCapacityCard]
 * and the rest) only lay the states out with the three languages' strings.
 *
 * Decision 1741: when GameCore's read-only snapshots of decision 1736 are
 * there ([LiveAdvisorTelemetry]), each card uses the live world: the line's
 * journey, the station's next train, the busiest bus route, the busiest air
 * route and the freight line's loads. Without them (a new, empty world, or
 * no native library) each card is worked out from what the panels already
 * read, and says it is an estimate.
 */

// MARK: - Line capacity (iOS decision 1315)

/** What holds a line's frequency down. */
enum class LineCapacityLimit { MINIMUM_HEADWAY, SINGLE_TRACK, SHARED_RING }

data class LineCapacityCardState(
    val current: LineCapacityAdvisor.Frequency,
    val addingOne: LineCapacityAdvisor.Frequency,
    val lineLimit: LineCapacityAdvisor.Frequency,
    val assigned: Int,
    val maximum: Int,
    /** One more train would run more often (not yet at the line's limit). */
    val roomToAdd: Boolean,
    val limit: LineCapacityLimit,
    /** The single-track block's first and last stop, for [LineCapacityLimit.SINGLE_TRACK]. */
    val corridorFrom: String?,
    val corridorTo: String?,
    /** The single-track block's tightest gap in minutes; `null` for no block. */
    val corridorHeadwayMinutes: Long?,
    val roundTripMinutes: Long,
    /** How long the new spacing takes to settle, whole minutes, rounded up. */
    val transitionMinutes: Long,
    /** Worked out from the line's current interval rather than GameCore's journey. */
    val estimated: Boolean,
)

object LineCapacityPresenter {
    /** The dwell at an intermediate stop the estimate assumes, seconds. */
    const val ESTIMATE_DWELL_SECONDS: Long = 30

    /** The dwell at a terminus the estimate assumes, seconds. */
    const val ESTIMATE_TERMINAL_DWELL_SECONDS: Long = 60

    /**
     * A line's snapshot from its summary alone: the round trip as its
     * interval times the trains each way, GameCore's open-line maximum
     * (`lineMaximumTrains` without blocks: the round trip over the 2-minute
     * minimum, doubled on a ring) and double track throughout. `null` for a
     * fixed timetable, no interval or no trains.
     */
    fun estimate(line: LineSummary, stopCount: Int): LineCapacitySnapshot? {
        if (line.hasRuns || line.headwayMinutes <= 0L || line.assignedTrains <= 0) return null
        val eachWay = if (line.isRing) line.assignedTrains / 2 else line.assignedTrains
        if (eachWay <= 0) return null
        val roundTripMinutes = line.headwayMinutes * eachWay
        if (roundTripMinutes <= 0L || roundTripMinutes > MAX_ROUND_TRIP_MINUTES) return null
        val maxEachWay = maxOf(1L, roundTripMinutes / LineCapacityAdvisor.MINIMUM_HEADWAY_MINUTES)
            .coerceAtMost(Int.MAX_VALUE / 2L).toInt()
        val stops = maxOf(2, stopCount)
        val segments = if (line.isRing) stops else stops - 1
        val roundTripSeconds = roundTripMinutes * LineCapacityAdvisor.SECONDS_PER_MINUTE
        val leg = roundTripSeconds / (2L * segments)
        return LineCapacitySnapshot(
            hasRuns = false,
            isRing = line.isRing,
            assignedTrainsets = line.assignedTrains,
            maximumTrainsets = if (line.isRing) maxEachWay * 2 else maxEachWay,
            roundTripSeconds = roundTripSeconds,
            legSeconds = List(2 * segments) { leg },
            dwellSeconds = ESTIMATE_DWELL_SECONDS,
            terminalDwellSeconds = ESTIMATE_TERMINAL_DWELL_SECONDS,
            trafficControlEnabled = false,
            trackCounts = List(segments) { 2 },
            canMeetAtStop = List(stops) { true },
        )
    }

    /** The card for [line] with [stopNames] in stop order; [snapshot] when GameCore gives one, else [estimate]. */
    fun present(line: LineSummary, stopNames: List<String>, snapshot: LineCapacitySnapshot? = null): LineCapacityCardState? {
        val used = snapshot ?: estimate(line, stopNames.size) ?: return null
        val advisor = LineCapacityAdvisor.advise(used) ?: return null
        val bottleneck = advisor.bottleneck
        val limit = when (bottleneck) {
            LineCapacityAdvisor.Bottleneck.MinimumHeadway -> LineCapacityLimit.MINIMUM_HEADWAY
            is LineCapacityAdvisor.Bottleneck.SharedSingleTrack -> LineCapacityLimit.SINGLE_TRACK
            LineCapacityAdvisor.Bottleneck.SharedRing -> LineCapacityLimit.SHARED_RING
        }
        val block = bottleneck as? LineCapacityAdvisor.Bottleneck.SharedSingleTrack
        fun stopName(index: Int): String = stopNames.getOrNull(index) ?: "#${index + 1}"
        return LineCapacityCardState(
            current = advisor.current,
            addingOne = advisor.addingOne,
            lineLimit = advisor.lineLimit,
            assigned = advisor.assignedTrainsets,
            maximum = advisor.maximumTrainsets,
            roomToAdd = advisor.marginalTPH > 0L,
            limit = limit,
            corridorFrom = block?.let { stopName(it.stops.first) },
            corridorTo = block?.let { stopName(it.stops.last) },
            corridorHeadwayMinutes = advisor.corridorLimit?.headwayMinutes,
            roundTripMinutes = used.roundTripMinutes,
            transitionMinutes = roundUpDiv(advisor.estimatedTransitionSeconds, LineCapacityAdvisor.SECONDS_PER_MINUTE),
            estimated = snapshot == null,
        )
    }

    /** No line's round trip is a week long; a damaged summary does not overflow. */
    private const val MAX_ROUND_TRIP_MINUTES: Long = 7L * 24 * 60
}

// MARK: - Platform dwell (iOS decision 1314)

data class StationDwellCardState(
    val alighting: Long,
    val boarding: Long,
    val standing: Long,
    val cars: Int,
    val carsAssumed: Boolean,
    val baselineWidthCm: Long,
    val proposedWidthCm: Long,
    val comparison: StationDwellAdvisor.Comparison,
    /** Decision 1741: worked out from GameCore's snapshot of the station rather than the estimate. */
    val live: Boolean = false,
) {
    val widenedByCm: Long get() = proposedWidthCm - baselineWidthCm
}

object StationDwellPresenter {
    /** Doors on each side of a car the estimate assumes. */
    const val DOORS_PER_CAR: Long = 4

    /** A train's length when none is due. */
    const val USUAL_CARS: Int = 6

    /** The widening the card tries, centimetres. */
    const val WIDENING_CM: Long = 100

    /** Riders standing by one door of a train full to its seated and standing capacity. */
    const val STANDING_AT_FULL_LOAD: Long = 10

    /**
     * The card for one door of the station's next train: those waiting for
     * it (the station's waiting riders over the lines that call there)
     * spread over its doors, those getting off in today's ratio of alighting
     * to boarding there, and those standing by the door from its load.
     * `null` for a depot, a signal box, or a station with no train due and
     * nobody waiting.
     */
    fun present(detail: StationDetail, live: StationDwellTelemetry? = null): StationDwellCardState? {
        if (detail.isDepot || detail.isSignal) return null
        LiveAdvisorInputs.stationDwell(detail, live)?.let { snapshot ->
            presentLive(detail, snapshot)?.let { return it }
        }
        val next = detail.arrivals
            .filter { it.etaSeconds >= 0L || it.isAtStation }
            .minWithOrNull(compareBy<StationArrivalInfo>({ if (it.isAtStation) 0 else 1 }, { it.etaSeconds }))
        val waiting = detail.waitingCount.coerceAtLeast(0L)
        if (next == null && waiting == 0L) return null
        val carsAssumed = next == null || next.cars <= 0
        val cars = if (carsAssumed) USUAL_CARS else next.cars
        val lines = maxOf(1, detail.servingLineIndices.size).toLong()
        val load = next?.loadPermille?.coerceIn(0L, 2_000L) ?: 0L
        return compare(detail, waiting, lines, cars, carsAssumed, load, live = false)
    }

    /**
     * Decision 1741: the card from GameCore's snapshot: those waiting at the
     * station over the lines it serves, the next train's own cars, and its
     * load as riders on board over its capacity. `null` for a freight train
     * due, or no train due and nobody waiting (the estimate then decides).
     */
    private fun presentLive(detail: StationDetail, snapshot: StationDwellTelemetry): StationDwellCardState? {
        if (snapshot.isDepot || snapshot.isSignal) return null
        val next = snapshot.nextTrain
        if (next != null && next.isFreight) return null
        val waiting = snapshot.waitingPassengers.coerceAtLeast(0L)
        if (next == null && waiting == 0L) return null
        val carsAssumed = next == null || next.cars <= 0
        val cars = if (carsAssumed) USUAL_CARS else next.cars
        val lines = maxOf(1, snapshot.servedLineCount).toLong()
        val load = if (next != null && next.capacity > 0L) {
            (next.boardedPassengers.coerceIn(0L, MAX_RIDERS) * 1_000L / next.capacity).coerceIn(0L, 2_000L)
        } else {
            0L
        }
        return compare(detail, waiting, lines, cars, carsAssumed, load, live = true)
    }

    private fun compare(
        detail: StationDetail,
        waiting: Long,
        lines: Long,
        cars: Int,
        carsAssumed: Boolean,
        load: Long,
        live: Boolean,
    ): StationDwellCardState? {
        val doors = cars * DOORS_PER_CAR
        val boarding = roundUpDiv(roundUpDiv(waiting, lines), doors).coerceAtMost(MAX_RIDERS)
        val alighting = if (detail.todayBoarded > 0L) {
            roundUpDiv(boarding * detail.todayAlighted.coerceIn(0L, MAX_RIDERS), detail.todayBoarded).coerceAtMost(MAX_RIDERS)
        } else {
            boarding
        }
        val standing = load * STANDING_AT_FULL_LOAD / 1_000
        val baseline = StationDwellAdvisor.DEFAULT_WIDTH_CM
        val proposed = baseline + WIDENING_CM
        val comparison = StationDwellAdvisor.compare(
            alighting = alighting,
            boarding = boarding,
            standing = standing,
            baselineWidthCM = baseline,
            proposedWidthCM = proposed,
            proposedBoarding = StationDwellAdvisor.Boarding.DUAL_SIDE,
        ) ?: return null
        return StationDwellCardState(alighting, boarding, standing, cars, carsAssumed, baseline, proposed, comparison, live)
    }

    /** The advisor accepts up to a million riders a door. */
    private const val MAX_RIDERS: Long = 1_000_000
}

// MARK: - Bus operations (iOS decision 1409)

data class BusOperatingCardState(
    val vehicle: BusOperatingVehicle,
    /** Where [vehicle] is in [BusOperatingVehicle.allCases]. */
    val vehicleIndex: Int,
    val vehicleCount: Int,
    val profile: BusOperatingProfile,
    /** `null` on a map with no height rule (Rovaniemi). */
    val clearance: ClearanceCheck?,
    val boarding: Long,
    val alighting: Long,
    val dwell: BusDwellEstimate,
    val routeMetres: Long,
    val departures: Long,
    val buses: Long,
    val daily: BusDailyOperatingEstimate,
    /** Decision 1741: the route is the world's busiest bus route rather than the 12 km example. */
    val liveRoute: Boolean = false,
) {
    val isPlanned: Boolean get() = vehicle is BusOperatingVehicle.Planned
}

object BusOperatingPresenter {
    /** The example route the card prices: 12 km. */
    const val ROUTE_METRES: Long = 12_000

    /** Its departures a day. */
    const val DEPARTURES: Long = 80

    /** The buses that run it. */
    const val BUSES: Long = 8

    /** The example stop: riders getting on and off. */
    const val STOP_BOARDING: Long = 10
    const val STOP_ALIGHTING: Long = 6

    /** The map's legal height limit for a double-decker, `null` where the advisor has none. */
    fun clearanceRegion(region: AdvisorRailRegion?): BusClearanceRegion? = when (region) {
        null, AdvisorRailRegion.TAIWAN -> BusClearanceRegion.TAIWAN_DOUBLE_DECKER
        AdvisorRailRegion.HONG_KONG -> BusClearanceRegion.HONG_KONG
        AdvisorRailRegion.KANSAI, AdvisorRailRegion.KYUSHU -> BusClearanceRegion.JAPAN_GENERAL_ROAD
        AdvisorRailRegion.ROVANIEMI -> null
    }

    /** [index] held within the vehicles, wrapping both ways. */
    fun wrap(index: Int): Int {
        val count = BusOperatingVehicle.allCases.size
        return ((index % count) + count) % count
    }

    /**
     * The card for the vehicle at [vehicleIndex] (wrapped) on the map of
     * [region]: its height against the legal limit, the example stop with
     * the bus full, and the example route's day.
     */
    fun present(vehicleIndex: Int, region: AdvisorRailRegion?, route: BusRouteTelemetry? = null): BusOperatingCardState {
        val all = BusOperatingVehicle.allCases
        val index = wrap(vehicleIndex)
        val vehicle = all[index]
        val profile = BusOperatingProfile.profile(vehicle)
        // Decision 1741: the world's own route when it runs one, else the example.
        val live = route?.takeIf { it.lengthMetres > 0L && it.dailyDepartures > 0L && it.busCount > 0L }
        val routeMetres = live?.lengthMetres?.coerceAtMost(MAX_ROUTE_METRES) ?: ROUTE_METRES
        val departures = live?.dailyDepartures?.coerceAtMost(MAX_DEPARTURES) ?: DEPARTURES
        val buses = live?.busCount?.coerceAtMost(MAX_BUSES) ?: BUSES
        return BusOperatingCardState(
            vehicle = vehicle,
            vehicleIndex = index,
            vehicleCount = all.size,
            profile = profile,
            clearance = clearanceRegion(region)?.let { ClearanceCheck(profile, it) },
            boarding = STOP_BOARDING,
            alighting = STOP_ALIGHTING,
            dwell = BusOperatingAdvisor.dwell(profile, STOP_BOARDING, STOP_ALIGHTING, profile.capacity),
            routeMetres = routeMetres,
            departures = departures,
            buses = buses,
            daily = BusOperatingAdvisor.dailyEstimate(profile, routeMetres, departures, buses),
            liveRoute = live != null,
        )
    }

    /** No bus route is longer than this; a damaged snapshot does not overflow the estimate. */
    private const val MAX_ROUTE_METRES: Long = 1_000_000
    private const val MAX_DEPARTURES: Long = 10_000
    private const val MAX_BUSES: Long = 10_000
}

// MARK: - Aircraft rotation (iOS decision 1407)

data class AirRotationLegRow(
    val origin: String,
    val destination: String,
    val departureText: String,
    val arrivalText: String,
    /** Minutes on the ground before this leg; `null` for the first. */
    val turnMinutes: Long?,
    val minimumTurnMinutes: Long,
)

enum class AirRotationIssueKind {
    INFEASIBLE_TURN, NO_BUFFER, CURFEW, QUIET_HOURS, THIN_CURFEW_MARGIN, OTHER
}

data class AirRotationIssueRow(
    val kind: AirRotationIssueKind,
    /** 1-based. */
    val legNumber: Int,
    val airport: String,
    val timeText: String,
    val minutes: Long,
    val requiredMinutes: Long,
    val blocks: Boolean,
)

data class AirRotationCardState(
    val size: ApronAircraftSize,
    val service: AirRotationAdvisory.ServiceLevel,
    val legs: List<AirRotationLegRow>,
    val issues: List<AirRotationIssueRow>,
    val feasible: Boolean,
    val lateStartMinutes: Long,
    /** The last landing's delay when the first leg leaves [lateStartMinutes] late. */
    val lateFinalDelayMinutes: Long,
    /** Decision 1741: the day is the world's busiest air route rather than the region's example. */
    val live: Boolean = false,
)

object AirRotationPresenter {
    /** The late start the card tries. */
    const val LATE_START_MINUTES: Long = 30

    private fun leg(origin: String, destination: String, departure: Long, arrival: Long) =
        AirRotationAdvisory.RotationLeg(origin, destination, departure, arrival)

    /**
     * One aircraft's example day for the map's region, from the airports
     * of iOS's catalogue; `null` where the catalogue has none (Rovaniemi).
     */
    fun example(region: AirRotationRegionKey): List<AirRotationAdvisory.RotationLeg>? = when (region) {
        // Songshan to Hualien and Taitung and back.
        AirRotationRegionKey.TAIWAN -> listOf(
            leg("tsa", "hun", 450, 495), leg("hun", "tsa", 525, 570),
            leg("tsa", "ttt", 600, 660), leg("ttt", "tsa", 695, 755),
        )
        // Nagasaki and Iki.
        AirRotationRegionKey.KYUSHU -> listOf(
            leg("ngs", "iki", 480, 510), leg("iki", "ngs", 540, 570),
            leg("ngs", "iki", 600, 630), leg("iki", "ngs", 660, 690),
        )
        // Itami to Kumamoto, back, then Kagoshima.
        AirRotationRegionKey.KANSAI -> listOf(
            leg("itm", "kmj", 450, 525), leg("kmj", "itm", 570, 640), leg("itm", "koj", 685, 760),
        )
        // Hong Kong to Taoyuan, back, then Kansai.
        AirRotationRegionKey.HONG_KONG -> listOf(
            leg("hkg", "tpe1", 480, 585), leg("tpe1", "hkg", 675, 780), leg("hkg", "kix", 870, 1_110),
        )
        AirRotationRegionKey.NONE -> null
    }

    /** The aircraft the example day is planned for. */
    fun defaultSize(region: AirRotationRegionKey): ApronAircraftSize = when (region) {
        AirRotationRegionKey.TAIWAN, AirRotationRegionKey.KYUSHU -> ApronAircraftSize.REGIONAL
        AirRotationRegionKey.KANSAI -> ApronAircraftSize.NARROW_BODY
        AirRotationRegionKey.HONG_KONG, AirRotationRegionKey.NONE -> ApronAircraftSize.WIDE_BODY
    }

    fun regionKey(region: AdvisorRailRegion?): AirRotationRegionKey = when (region) {
        null, AdvisorRailRegion.TAIWAN -> AirRotationRegionKey.TAIWAN
        AdvisorRailRegion.KYUSHU -> AirRotationRegionKey.KYUSHU
        AdvisorRailRegion.KANSAI -> AirRotationRegionKey.KANSAI
        AdvisorRailRegion.HONG_KONG -> AirRotationRegionKey.HONG_KONG
        AdvisorRailRegion.ROVANIEMI -> AirRotationRegionKey.NONE
    }

    /** "07:30": a minute of the day as a 24-hour clock. */
    fun clockText(minute: Long): String {
        val clock = AirRotationAdvisory.clock(minute)
        return String.format(Locale.ROOT, "%02d:%02d", clock / 60, clock % 60)
    }

    /** An airport's code as shown: "TPE" for Taoyuan's terminals, else the key in capitals. */
    fun airportCode(key: String): String = (if (key.startsWith("tpe")) "tpe" else key).uppercase(Locale.ROOT)

    /**
     * The card for the region's example day flown by [size] (`null`: the
     * region's own) with [service] on the ground. `null` where there is no
     * example.
     */
    fun present(
        region: AdvisorRailRegion?,
        size: ApronAircraftSize? = null,
        service: AirRotationAdvisory.ServiceLevel = AirRotationAdvisory.ServiceLevel.QUICK,
        live: AirRouteTelemetry? = null,
        liveAirport: AirportTelemetry? = null,
    ): AirRotationCardState? {
        val key = regionKey(region)
        val liveLegs = live?.let { liveDay(it, liveAirport) }
        val legs = liveLegs ?: example(key) ?: return null
        val aircraft = size ?: liveLegs?.let { ApronAircraftSize.entries.firstOrNull { s -> s.raw == live.aircraftSize } } ?: defaultSize(key)
        val result = AirRotationAdvisory.evaluateRotation(legs, aircraft, service)
        val late = AirRotationAdvisory.evaluateRotation(legs, aircraft, service, LATE_START_MINUTES)
        val rows = result.legs.mapIndexed { index, outcome ->
            AirRotationLegRow(
                origin = airportCode(outcome.leg.origin),
                destination = airportCode(outcome.leg.destination),
                departureText = clockText(outcome.leg.departureMinute),
                arrivalText = clockText(outcome.leg.arrivalMinute),
                turnMinutes = if (index == 0) null else outcome.scheduledTurnMinutes,
                minimumTurnMinutes = outcome.minimumTurnMinutes,
            )
        }
        return AirRotationCardState(
            size = aircraft,
            service = service,
            legs = rows,
            issues = result.issues.map(::issueRow),
            feasible = result.isFeasible,
            lateStartMinutes = LATE_START_MINUTES,
            lateFinalDelayMinutes = late.finalArrivalDelayMinutes,
            live = liveLegs != null,
        )
    }

    /** Most legs the live day lays out: two round trips. */
    const val LIVE_MAX_LEGS: Int = 4

    /**
     * Decision 1741: one aircraft's day on the world's air route [route]:
     * out and back from the first hour its airport opens (07:00 when it is
     * not known), each leg its flight time, each turn GameCore's turnaround,
     * up to two round trips or as many legs as its departures each way
     * allow. `null` for a route with no departure or flight time.
     */
    fun liveDay(route: AirRouteTelemetry, airport: AirportTelemetry?): List<AirRotationAdvisory.RotationLeg>? {
        if (route.departures <= 0L || route.flightMinutes <= 0L || route.flightMinutes > MAX_FLIGHT_MINUTES) return null
        val legCount = minOf(LIVE_MAX_LEGS.toLong(), route.departures * 2).toInt()
        val home = route.airportName?.takeIf { it.isNotBlank() } ?: airport?.name ?: return null
        val away = route.destination.takeIf { it.isNotBlank() } ?: return null
        val turn = route.turnaroundMinutes.coerceIn(0L, MAX_FLIGHT_MINUTES)
        var departure = (airport?.firstHour?.coerceIn(0, 23) ?: 7).toLong() * 60
        return List(legCount) { index ->
            val outbound = index % 2 == 0
            val arrival = departure + route.flightMinutes
            val leg = leg(if (outbound) home else away, if (outbound) away else home, departure, arrival)
            departure = arrival + turn
            leg
        }
    }

    private const val MAX_FLIGHT_MINUTES: Long = 24 * 60

    private fun issueRow(issue: AirRotationAdvisory.RotationIssue): AirRotationIssueRow {
        val number = issue.leg + 1
        return when (issue) {
            is AirRotationAdvisory.RotationIssue.InfeasibleTurnaround -> AirRotationIssueRow(
                AirRotationIssueKind.INFEASIBLE_TURN, number, "", "", issue.scheduledMinutes, issue.minimumMinutes, true,
            )
            is AirRotationAdvisory.RotationIssue.NoBuffer ->
                AirRotationIssueRow(AirRotationIssueKind.NO_BUFFER, number, "", "", 0, 0, false)
            is AirRotationAdvisory.RotationIssue.CurfewBreach -> AirRotationIssueRow(
                AirRotationIssueKind.CURFEW, number, airportCode(issue.airport), clockText(issue.minuteOfDay),
                issue.minutesPastClose, 0, true,
            )
            is AirRotationAdvisory.RotationIssue.QuietHours -> AirRotationIssueRow(
                AirRotationIssueKind.QUIET_HOURS, number, airportCode(issue.airport), clockText(issue.minuteOfDay), 0, 0, false,
            )
            is AirRotationAdvisory.RotationIssue.ThinCurfewMargin -> AirRotationIssueRow(
                AirRotationIssueKind.THIN_CURFEW_MARGIN, number, airportCode(issue.airport), "", issue.minutesBeforeClose, 0, false,
            )
            else -> AirRotationIssueRow(AirRotationIssueKind.OTHER, number, "", "", 0, 0, issue.blocksRotation)
        }
    }
}

/** The regions the rotation card has an example day for. */
enum class AirRotationRegionKey { TAIWAN, KYUSHU, KANSAI, HONG_KONG, NONE }

// MARK: - Inputs for decision 1731's freight and signalling cards

object LineSpecialAdvisorInputs {
    /**
     * The freight card's input for a freight line: its trains' length and
     * no cargo weight (the empty wagons are rated), unless decision 1741's
     * [live] snapshot of the line gives its most loaded train's cars and
     * cargo. `null` for a passenger line or no length.
     */
    fun freight(
        line: LineSummary,
        cars: Int?,
        region: AdvisorRailRegion?,
        live: FreightLineTelemetry? = null,
    ): FreightTrainSnapshot? {
        if (!line.isFreight) return null
        // Decision 1741: the line's most loaded train, its cars and its cargo, from GameCore.
        val loaded = live?.takeIf { it.lineIndex == line.index && it.lineId == line.id }?.trains
            ?.filter { it.cars > 0 }
            ?.maxWithOrNull(compareBy<FreightTrainTelemetry> { it.cargoTons }.thenByDescending { it.trainId })
        if (loaded != null) {
            return FreightTrainSnapshot(
                region = region ?: AdvisorRailRegion.TAIWAN,
                assignedLineIsFreight = true,
                leadType = null,
                cars = loaded.cars.toLong(),
                cargoTons = loaded.cargoTons.coerceAtLeast(0L),
            )
        }
        val length = cars?.takeIf { it > 0 } ?: return null
        return FreightTrainSnapshot(
            region = region ?: AdvisorRailRegion.TAIWAN,
            assignedLineIsFreight = true,
            leadType = null,
            cars = length.toLong(),
            cargoTons = 0,
        )
    }

    /** The signalling advisor's country of a region. */
    fun country(region: AdvisorRailRegion?): String = when (region) {
        null, AdvisorRailRegion.TAIWAN -> "TW"
        AdvisorRailRegion.KYUSHU, AdvisorRailRegion.KANSAI -> "JP"
        AdvisorRailRegion.HONG_KONG -> "HK"
        AdvisorRailRegion.ROVANIEMI -> "FI"
    }

    /**
     * The signalling card's input for a line: one straight track between
     * each stop and the next in GameCore's world units, the longest gap
     * selected (the section a fault would hurt most). `null` with fewer
     * than two located stops, or with no gap of any length.
     * [stops] are the scene positions in metres (x, z), in stop order.
     */
    fun signalCorridor(stops: List<Pair<Float, Float>>, region: AdvisorRailRegion?): DegradedSignalSnapshot? {
        if (stops.size < 2) return null
        val units = DegradedSignalNetwork.UNITS_PER_METRE
        val points = stops.map { (x, z) ->
            if (!x.isFinite() || !z.isFinite()) return null
            DegradedSignalPoint((x * units).toLong(), (z * units).toLong())
        }
        val edges = ArrayList<DegradedSignalTrack>(points.size - 1)
        var longest: DegradedSignalTrack? = null
        for (i in 0 until points.size - 1) {
            val a = points[i]
            val b = points[i + 1]
            val dx = (b.x - a.x).toDouble()
            val dy = (b.y - a.y).toDouble()
            val length = kotlin.math.sqrt(dx * dx + dy * dy).toLong()
            if (length <= 0L) continue
            val edge = DegradedSignalTrack(
                id = i + 1L, from = i + 1L, to = i + 2L, lengthUnits = length,
                midpoint = DegradedSignalPoint((a.x + b.x) / 2, (a.y + b.y) / 2),
            )
            edges.add(edge)
            if (longest == null || length > longest.lengthUnits) longest = edge
        }
        val chosen = longest ?: return null
        val nodes = points.mapIndexed { index, point ->
            val id = index + 1L
            DegradedSignalNode(id, point, edges.filter { it.from == id || it.to == id }.map { it.id }.sorted())
        }
        return DegradedSignalSnapshot(
            DegradedSignalNetwork(nodes = nodes, edges = edges, country = country(region)),
            DegradedSignalSingleTrackAdvisor.Target.Edge(chosen.id),
        )
    }
}

private fun roundUpDiv(value: Long, divisor: Long): Long =
    if (divisor <= 0L || value <= 0L) 0L else (value - 1) / divisor + 1
