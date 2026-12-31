package io.github.a91453.railwaygame

/*
 * Decision 2119 (iOS decision 1489, MULTI-REGION-DEMAND-OD-SPEC): the
 * reckoning over the values of `MultiRegionDemandODSpec.kt`, a 1:1 port of
 * GameCore's `MultiRegionDemandODEngine.swift`. Pure functions of their
 * arguments, in whole numbers: the same arguments give the same answer on
 * every device, with nothing rounded but by whole-number division, always
 * down.
 */

/**
 * The share at a trip of [effectiveMinutes], read straight between the two
 * knots round it, in whole basis points (rounded so that a longer trip never
 * has a higher share): the first knot's share before it, the last's after it.
 */
internal fun RailAirShareCurve.timeShareBps(effectiveMinutes: Long): Long {
    val first = knots.first()
    val last = knots.last()
    if (effectiveMinutes <= first.minutes) return first.bps
    if (effectiveMinutes >= last.minutes) return last.bps
    for ((lower, upper) in knots.zipWithNext()) {
        if (effectiveMinutes > upper.minutes) continue
        return lower.bps - (lower.bps - upper.bps) * (effectiveMinutes - lower.minutes) / (upper.minutes - lower.minutes)
    }
    return last.bps
}

/** How many travel each corridor, how many of them by train, in which hour, and through which portal. */
internal object MultiRegionDemandODEngine {
    /**
     * The train's time as it feels: [railMinutes] (held within
     * `0..`[MultiRegionDemandODSpec.MAXIMUM_MINUTES]) and the curve's penalty
     * for each change of train ([transferCount], held within
     * `0..`[MultiRegionDemandODSpec.MAXIMUM_TRANSFERS]).
     */
    fun effectiveRailMinutes(railMinutes: Long, transferCount: Long, curve: RailAirShareCurve = RailAirShareCurve.STANDARD): Long =
        clampedMinutes(railMinutes) + clampedTransfers(transferCount) * curve.transferPenaltyMinutes

    /**
     * The train's share of a corridor's travellers, in basis points.
     *
     * Up to the curve's [RailAirShareCurve.contestedFromMinutes] (three hours)
     * it is the curve's share of the felt time alone; past it the airline's
     * door to door time ([airMinutes]) moves it, by the curve's rate for each
     * minute the airline is slower or faster than the train, within its cap,
     * and the share stays between the curve's floor and its share at three
     * hours. So it never rises as the train's time or its changes grow, never
     * falls as the airline's time grows, and stays within the curve's floor
     * and ceiling (`1_500..9_500`).
     */
    fun railModeShareBps(
        railMinutes: Long,
        airMinutes: Long,
        transferCount: Long,
        curve: RailAirShareCurve = RailAirShareCurve.STANDARD,
    ): Long {
        val effective = effectiveRailMinutes(railMinutes, transferCount, curve)
        val timeShare = curve.timeShareBps(effective)
        if (effective <= curve.contestedFromMinutes) return timeShare
        val contestedCeiling = curve.timeShareBps(curve.contestedFromMinutes)
        val cap = curve.airAdjustmentCapBps
        val adjustment = clamp((clampedMinutes(airMinutes) - effective) * curve.airAdjustmentBpsPerMinute, -cap, cap)
        return clamp(timeShare + adjustment, curve.floorBps, contestedCeiling)
    }

    /**
     * How many basis points the train's share gains with no change of train on
     * [pair] at [actualRailMinutes], against [transferCount] changes: `0` or
     * more.
     */
    fun throughServiceGainBps(
        pair: CorridorODPair,
        actualRailMinutes: Long,
        transferCount: Long,
        curve: RailAirShareCurve = RailAirShareCurve.STANDARD,
    ): Long {
        val air = pair.baselineAirDoorToDoorMinutes
        val through = railModeShareBps(actualRailMinutes, air, transferCount = 0L, curve)
        val changing = railModeShareBps(actualRailMinutes, air, transferCount, curve)
        return through - changing
    }

    /**
     * How much of [pair] the open regions reach: all of it when both ends and
     * every region between are open, its edge when only one end is (or a
     * region between is not), nothing when neither end is.
     */
    fun access(pair: CorridorODPair, unlockedRegions: RegionUnlockMask): CorridorDemandEstimate.Access {
        val originOpen = pair.origin in unlockedRegions
        val destinationOpen = pair.destination in unlockedRegions
        return when {
            originOpen && destinationOpen && pair.intermediateRegions.all { it in unlockedRegions } -> CorridorDemandEstimate.Access.FULL_OD
            originOpen || destinationOpen -> CorridorDemandEstimate.Access.EXTERNAL_BOUNDARY
            else -> CorridorDemandEstimate.Access.DORMANT
        }
    }

    /**
     * A day's travellers on [pair] and how many of them take a train of
     * [actualRailMinutes] with [transferCount] changes.
     *
     * The day's travellers are the corridor's working day times the day's
     * multiplier; the train takes [railModeShareBps] of them when the whole
     * corridor is open, that times
     * [MultiRegionDemandODSpec.EXTERNAL_BOUNDARY_SHARE_BPS] at an open
     * region's edge, and no one when it is dormant. Each step rounds down.
     */
    fun estimateDailyDemand(
        pair: CorridorODPair,
        actualRailMinutes: Long,
        transferCount: Long,
        unlockedRegions: RegionUnlockMask,
        dayKind: DemandDayKind,
        curve: RailAirShareCurve = RailAirShareCurve.STANDARD,
    ): CorridorDemandEstimate {
        val scale = MultiRegionDemandODSpec.BASIS_POINTS_SCALE
        val minutes = clampedMinutes(actualRailMinutes)
        val transfers = clampedTransfers(transferCount)
        val profile = MultiRegionDemandODSpec.profile(dayKind)
        val total = pair.baseDailyPassengers * profile.dayMultiplierPerTenThousand / scale
        val share = railModeShareBps(minutes, pair.baselineAirDoorToDoorMinutes, transfers, curve)
        val gain = throughServiceGainBps(pair, minutes, transfers, curve)
        val reach = access(pair, unlockedRegions)
        val fullRail = total * share / scale
        val rail = when (reach) {
            CorridorDemandEstimate.Access.FULL_OD -> fullRail
            CorridorDemandEstimate.Access.EXTERNAL_BOUNDARY -> fullRail * MultiRegionDemandODSpec.EXTERNAL_BOUNDARY_SHARE_BPS / scale
            CorridorDemandEstimate.Access.DORMANT -> 0L
        }
        return checkNotNull(
            CorridorDemandEstimate.create(
                origin = pair.origin,
                destination = pair.destination,
                dayKind = dayKind,
                access = reach,
                actualRailMinutes = minutes,
                transferCount = transfers,
                effectiveRailMinutes = effectiveRailMinutes(minutes, transfers, curve),
                railShareBps = share,
                throughServiceGainBps = gain,
                totalTravellers = total,
                railPassengers = rail,
                portalPath = pair.portalPath,
            ),
        ) { "MultiRegionDemandODEngine: the estimate of ${pair.origin.rawValue}–${pair.destination.rawValue} is out of shape" }
    }

    /**
     * [dailyPassengers] spread over the hours of [dayKind] by the largest
     * remainder: each hour first takes its share rounded down, then the
     * travellers left over go one each to the hours with the largest
     * remainders (the earlier hour first on a tie). Every traveller is in
     * exactly one hour, and an hour of weight `0` (the night) has no one.
     * `null` when [dailyPassengers] is outside
     * `0..`[MultiRegionDemandODSpec.MAXIMUM_DAILY_PASSENGERS].
     */
    fun distributeHourly(dailyPassengers: Long, dayKind: DemandDayKind): HourlyDemandSchedule? {
        if (dailyPassengers !in 0L..MultiRegionDemandODSpec.MAXIMUM_DAILY_PASSENGERS) return null
        val scale = MultiRegionDemandODSpec.BASIS_POINTS_SCALE
        val weights = MultiRegionDemandODSpec.profile(dayKind).weightsBps
        val hourly = weights.map { dailyPassengers * it / scale }.toMutableList()
        val remainders = weights.map { dailyPassengers * it % scale }
        val leftOver = (dailyPassengers - hourly.sum()).toInt()
        val order = remainders.indices.sortedWith(compareByDescending<Int> { remainders[it] }.thenBy { it })
        for (hour in order.take(leftOver)) hourly[hour] += 1L
        return HourlyDemandSchedule.create(dayKind, dailyPassengers, hourly)
    }

    /**
     * The travellers by train of [estimates] through each portal, each way:
     * one summary for each portal of [portals] that a corridor of
     * [MultiRegionDemandODSpec.corridors] or an estimate crosses, in the order
     * of [portals]. An estimate whose portals do not lead from its origin
     * through [portals] is left out.
     */
    fun portalTrafficSummary(
        estimates: List<CorridorDemandEstimate>,
        portals: List<BorderPortalSpec> = BorderPortalCatalog.japan,
    ): List<PortalTrafficSummary> {
        val eastbound = mutableMapOf<String, Long>()
        val westbound = mutableMapOf<String, Long>()
        for (estimate in estimates) {
            val regions = MultiRegionDemandODSpec.regionsAlong(estimate.portalPath, estimate.origin, portals) ?: continue
            estimate.portalPath.forEachIndexed { index, id ->
                val portal = BorderPortalCatalog.portal(id, portals) ?: return@forEachIndexed
                val way = if (regions[index] == portal.fromRegion) eastbound else westbound
                way[id] = saturatingAdd(way[id] ?: 0L, estimate.railPassengers)
            }
        }
        val crossed = (MultiRegionDemandODSpec.corridors.flatMap { it.portalPath } + estimates.flatMap { it.portalPath }).toSet()
        return portals.filter { it.id in crossed }.mapNotNull { portal ->
            PortalTrafficSummary.create(
                portalID = portal.id,
                fromRegion = portal.fromRegion,
                toRegion = portal.toRegion,
                eastboundPassengers = eastbound[portal.id] ?: 0L,
                westboundPassengers = westbound[portal.id] ?: 0L,
            )
        }
    }

    /**
     * What is wrong with the tables, empty when nothing is: twenty corridors,
     * every pair of the five regions both ways and each once, no region to
     * itself, each way the same as the other turned round, their portals
     * leading through [portals], their travellers in the promised order; one
     * profile of each kind of day, its 24 hours making exactly `10_000`, none
     * at night, its peaks where promised; and the curve's four-hour wall.
     */
    fun validateAllProfiles(
        corridors: List<CorridorODPair> = MultiRegionDemandODSpec.corridors,
        profiles: List<HourlyWeightProfile> = MultiRegionDemandODSpec.hourlyProfiles,
        curve: RailAirShareCurve = RailAirShareCurve.STANDARD,
        portals: List<BorderPortalSpec> = BorderPortalCatalog.all,
    ): List<String> {
        val problems = mutableListOf<String>()
        val regions = MultiRegionDemandODSpec.corridorRegions
        val expectedCount = regions.size * (regions.size - 1)
        fun find(origin: RegionID, destination: RegionID): CorridorODPair? =
            corridors.firstOrNull { it.origin == origin && it.destination == destination }

        if (corridors.size != expectedCount) problems += "there are ${corridors.size} corridors, not $expectedCount"
        corridors.forEachIndexed { index, pair ->
            val name = "${pair.origin.rawValue}→${pair.destination.rawValue}"
            if (pair.origin == pair.destination) problems += "$name joins a region to itself"
            if (pair.origin !in regions || pair.destination !in regions) problems += "$name leaves the five regions"
            if (corridors.take(index).any { it.origin == pair.origin && it.destination == pair.destination }) {
                problems += "$name is listed twice"
            }
            val walked = MultiRegionDemandODSpec.regionsAlong(pair.portalPath, pair.origin, portals)
            if (walked != pair.regionPath || walked.last() != pair.destination) problems += "$name's portals do not lead there"
            if (pair.transfersWithoutThroughService != pair.regionPath.size - 2L) problems += "$name's changes do not match its regions"
            val back = find(pair.destination, pair.origin)
            if (back == null) {
                problems += "$name has no way back"
            } else if (back.baseDailyPassengers != pair.baseDailyPassengers ||
                back.baselineShinkansenMinutes != pair.baselineShinkansenMinutes ||
                back.baselineAirDoorToDoorMinutes != pair.baselineAirDoorToDoorMinutes ||
                back.portalPath != pair.portalPath.reversed()
            ) {
                problems += "$name differs from its way back"
            }
        }
        for (origin in regions) {
            for (destination in regions) {
                if (origin != destination && find(origin, destination) == null) {
                    problems += "${origin.rawValue}→${destination.rawValue} is missing"
                }
            }
        }
        val rankedBases = listOf(
            RegionID.JP_TOKYO to RegionID.JP_KANSAI,
            RegionID.JP_TOKYO to RegionID.JP_NAGOYA,
            RegionID.JP_KANSAI to RegionID.JP_SANYO,
            RegionID.JP_KANSAI to RegionID.FUKUOKA,
            RegionID.JP_TOKYO to RegionID.JP_SANYO,
            RegionID.JP_TOKYO to RegionID.FUKUOKA,
        ).map { (origin, destination) -> find(origin, destination)?.baseDailyPassengers }
        if (null in rankedBases || !rankedBases.zipWithNext().all { (more, fewer) -> (more ?: 0L) > (fewer ?: 0L) }) {
            problems += "the corridors' travellers are not in the promised order"
        }

        for (kind in DemandDayKind.entries) {
            val matching = profiles.filter { it.dayKind == kind }
            if (matching.size != 1) {
                problems += "${kind.rawValue} has ${matching.size} profiles, not 1"
                continue
            }
            val weights = matching.first().weightsBps
            if (weights.size != MultiRegionDemandODSpec.HOURS_PER_DAY) problems += "${kind.rawValue} has ${weights.size} hours"
            if (weights.sum() != MultiRegionDemandODSpec.BASIS_POINTS_SCALE) problems += "${kind.rawValue}'s hours do not make 10000"
            if (weights.any { it < 0L }) problems += "${kind.rawValue} has an hour below zero"
            if (weights.take(MultiRegionDemandODSpec.FIRST_SERVICE_HOUR).any { it != 0L }) {
                problems += "${kind.rawValue} has travellers at night"
            }
            val peaks = promisedPeaks(kind)
            if (weights.size == MultiRegionDemandODSpec.HOURS_PER_DAY && peaks != null) {
                val (morning, evening) = peaks
                if (peakHour(weights, 6..<12) !in morning) problems += "${kind.rawValue}'s morning peak is out of place"
                if (peakHour(weights, 12..<24) !in evening) problems += "${kind.rawValue}'s evening peak is out of place"
            }
        }
        val weekday = profiles.firstOrNull { it.dayKind == DemandDayKind.WEEKDAY_BUSINESS }
        val holiday = profiles.firstOrNull { it.dayKind == DemandDayKind.GOLDEN_WEEK_PEAK }
        if (weekday != null && holiday != null && holiday.dayMultiplierPerTenThousand <= weekday.dayMultiplierPerTenThousand) {
            problems += "Golden Week is no busier than a working day"
        }

        for ((minutes, bps) in listOf(180L to 8_500L, 240L to 5_500L)) {
            if (curve.timeShareBps(minutes) != bps) problems += "the curve's share at $minutes minutes is not $bps"
        }
        if (curve.ceilingBps != 9_500L || curve.floorBps != 1_500L) {
            problems += "the curve is not 9500 at its top and 1500 at its floor"
        }
        return problems.toList()
    }

    /** The hours each kind of day's morning and evening peaks are promised in. */
    private fun promisedPeaks(kind: DemandDayKind): Pair<IntRange, IntRange>? = when (kind) {
        DemandDayKind.WEEKDAY_BUSINESS -> 7..9 to 17..20
        DemandDayKind.WEEKEND_LEISURE -> 8..11 to 16..19
        DemandDayKind.GOLDEN_WEEK_PEAK -> null
    }

    /** The first hour of [hours] with the highest weight. */
    private fun peakHour(weights: List<Long>, hours: IntRange): Int {
        var best = hours.first
        for (hour in hours) {
            if (weights[hour] > weights[best]) best = hour
        }
        return best
    }

    /** `a + b`, held at the ends of a `Long`. */
    fun saturatingAdd(a: Long, b: Long): Long {
        val sum = a + b
        val overflow = ((a xor sum) and (b xor sum)) < 0L
        return if (overflow) (if (b > 0L) Long.MAX_VALUE else Long.MIN_VALUE) else sum
    }

    private fun clamp(value: Long, lower: Long, upper: Long): Long = minOf(maxOf(value, lower), upper)

    private fun clampedMinutes(minutes: Long): Long = clamp(minutes, 0L, MultiRegionDemandODSpec.MAXIMUM_MINUTES)

    private fun clampedTransfers(transfers: Long): Long = clamp(transfers, 0L, MultiRegionDemandODSpec.MAXIMUM_TRANSFERS)
}
