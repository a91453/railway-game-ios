package io.github.a91453.railwaygame

/*
 * Decision 2163 (iOS decisions 400, 438, 499, 528, 574, 585 and 587): feeder
 * and city bus routes — timetables and time-of-day schedules, vehicle tiers,
 * road pathfinding, stops/fleet edits, real-route acquisitions, land feeder
 * catchment, city-bus OD trips with distance/mode-shift decay, public-transit
 * operating subsidies, service satisfaction feedback, midnight settlement,
 * validation and JSON coding. A 1:1 port of GameCore's `Passenger/BusRoute.swift`.
 *
 * Everything is nested in [BusRouteEngine] so the package gains a single
 * top-level symbol. Reuses [RoadGrid], [RoadGridEngine], [CityLand],
 * [LandDemShare], [LandBlockPosition], [LandBlocksEngine], [DistanceDemandEngine],
 * [ModeShift], [ModeShiftEngine], [StationDemand], [ServiceLineEngine],
 * [LineAcquisitionEngine], [WeatherEngine], [HolidayDisruptions], [GameEconomy],
 * [CompanyAccounts], [WorldRuleModifiers], [LedgerEntry], [LedgerLine],
 * [LedgerItem], [CatalogPlanPoint], [CatalogWorldBounds], [WorldCoordinate],
 * [FixedPoint], [OperationsEngine], [GoalsEngine], [GameError],
 * [GameErrorOutcome], [GameTime], [Money], [MoneyEngine] and [MultiRegionJson].
 *
 * Pure values, whole numbers only. GameCore stays the sole authority for a
 * running game; nothing in the app reads this yet. Where Swift traps on
 * overflow this throws [ArithmeticException]. Change iOS first: the tests read
 * and lock the Swift source.
 */

/** Pure rules of `Sources/GameCore/Passenger/BusRoute.swift`. */
internal object BusRouteEngine {
    /** How far a stop draws riders on foot: 400 m (`BusRoute.stopReach`). */
    const val STOP_REACH: Long = 400L * WorldCoordinate.UNITS_PER_METRE

    /** A standard bus's speed with its stops: 18 km/h (`BusRoute.metresPerHour`). */
    const val METRES_PER_HOUR: Long = 18_000L

    /** Minutes at the ends of each round trip (`BusRoute.layoverMinutes`). */
    const val LAYOVER_MINUTES: Long = 10L

    /** What a stop and a standard bus cost: NT$30,000 and NT$150,000. */
    val STOP_PRICE: Money = Money(3_000_000L)
    val BUS_PRICE: Money = Money(15_000_000L)

    /** A rider's fare: NT$15 (`BusRoute.fare`). */
    val FARE: Money = Money(1_500L)

    /** Standard bus cost per kilometre: NT$60 (`BusRoute.costPerKilometre`). */
    val COST_PER_KILOMETRE: Money = Money(6_000L)

    /** Share of stop land riding to a station: 1/2 (`BusRoute.riderShare`). */
    const val RIDER_SHARE_NUMERATOR: Long = 1L
    const val RIDER_SHARE_DENOMINATOR: Long = 2L

    /** Riders a standard bus holds one way (`BusRoute.capacity`). */
    const val CAPACITY: Long = 70L

    /** Share of city stop land riding between stops: 1/4 (`BusRoute.localShare`). */
    const val LOCAL_SHARE_NUMERATOR: Long = 1L
    const val LOCAL_SHARE_DENOMINATOR: Long = 4L

    /** Most stops and buses a route may have. */
    const val MAXIMUM_STOPS: Int = 64
    const val MAXIMUM_BUSES: Int = 99

    /** Longest leg a real route may be given: 200 km (`BusRoute.maximumLegMetres`). */
    const val MAXIMUM_LEG_METRES: Long = 200_000L

    /** Days of takings kept (`BusRoute.keptDays`). */
    const val KEPT_DAYS: Int = 30

    /** Daily potential trips threshold for rural public-service subsidy (`BusRoute.ruralDemandThreshold`). */
    const val RURAL_DEMAND_THRESHOLD: Long = 300L

    /** Most road cells settled during a road search (`BusRoute.searchLimit`). */
    const val SEARCH_LIMIT: Int = 65_536

    /** Maximum daily riders accepted by `BusRoute.isValid`. */
    const val MAXIMUM_DAY_RIDERS: Long = ServiceLineEngine.MINUTES_PER_DAY * 2L * 150L

    /** Longest headway set: half a day (`BusService.longestHeadway`). */
    const val LONGEST_HEADWAY: Long = 720L

    /** Most explicit runs a day (`BusService.maximumRuns`). */
    const val MAXIMUM_RUNS: Int = 480

    private val MAXIMUM_DAILY_AMOUNT: Money = Money(OperationsEngine.MAXIMUM_HOURLY)

    /** When a route's buses (or ferry boats) leave the first stop (iOS `BusService`). */
    sealed interface BusService : MultiRegionEncodable {
        data class Every(val minutes: Long) : BusService
        data class Runs(val minutes: List<Long>) : BusService
        data class Schedule(val peak: Long, val offPeak: Long, val low: Long? = null) : BusService

        val isValid: Boolean
            get() = when (this) {
                is Every -> minutes in 1L..LONGEST_HEADWAY
                is Runs -> minutes.size in 1..MAXIMUM_RUNS &&
                    minutes.all { it in 0L until ServiceLineEngine.MINUTES_PER_DAY } &&
                    minutes.zipWithNext().all { (a, b) -> a < b }
                is Schedule -> peak in 1L..LONGEST_HEADWAY &&
                    offPeak in 1L..LONGEST_HEADWAY &&
                    (low == null || low in 1L..LONGEST_HEADWAY)
            }

        /** Target headway in minutes for [level], or `null` when service rests. */
        fun targetMinutes(level: ServiceLineEngine.ServiceLevel): Long? = when (this) {
            is Every -> minutes
            is Runs -> minutesApart
            is Schedule -> when (level) {
                ServiceLineEngine.ServiceLevel.PEAK -> peak
                ServiceLineEngine.ServiceLevel.OFF_PEAK -> offPeak
                ServiceLineEngine.ServiceLevel.LOW -> low
            }
        }

        /** Minutes between departures: headway, runs' average gap, or daytime average. */
        val minutesApart: Long
            get() = when (this) {
                is Every -> minutes
                is Runs -> if (minutes.size < 2) {
                    ServiceLineEngine.MINUTES_PER_DAY
                } else {
                    val gaps = (minutes.size - 1).toLong()
                    val span = Math.subtractExact(minutes.last(), minutes.first())
                    Math.addExact(Math.multiplyExact(span, 2L), gaps) / Math.multiplyExact(2L, gaps)
                }
                is Schedule -> Math.addExact(Math.addExact(peak, offPeak), 1L) / 2L
            }

        override fun toJson(): JsonValue = when (this) {
            is Every -> MultiRegionJson.obj("every" to MultiRegionJson.number(minutes))
            is Runs -> MultiRegionJson.obj("runs" to MultiRegionJson.numbers(minutes))
            is Schedule -> MultiRegionJson.obj(
                "schedule" to MultiRegionJson.obj(
                    "peak" to MultiRegionJson.number(peak),
                    "offPeak" to MultiRegionJson.number(offPeak),
                    "low" to low?.let(MultiRegionJson::number),
                ),
            )
        }

        companion object {
            fun fromJson(json: JsonValue): BusService {
                val members = MultiRegionJsonObject(json)
                val every = members.optional("every")?.let(MultiRegionJson::asLong)
                val runs = members.optional("runs")?.let { MultiRegionJson.list(it, MultiRegionJson::asLong) }
                val schedule = members.optional("schedule")?.let { raw ->
                    val payload = MultiRegionJsonObject(raw)
                    Schedule(
                        peak = payload.long("peak"),
                        offPeak = payload.long("offPeak"),
                        low = payload.optional("low")?.let(MultiRegionJson::asLong),
                    )
                }
                return when {
                    every != null && runs == null && schedule == null -> Every(every)
                    every == null && runs != null && schedule == null -> Runs(runs)
                    every == null && runs == null && schedule != null -> schedule
                    else -> throw MultiRegionDecodingException("A bus service is a headway, runs, or schedule, one of them.")
                }
            }

            fun fromJson(text: String): BusService = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** One day of a bus route's takings (iOS `BusDay`). */
    data class BusDay(
        val day: Long,
        val riders: Long,
        val fares: Money,
        val cost: Money,
        val subsidy: Money = Money.ZERO,
        val satisfaction: Long? = null,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "day" to MultiRegionJson.number(day),
            "riders" to MultiRegionJson.number(riders),
            "fares" to fares.toJson(),
            "cost" to cost.toJson(),
            "subsidy" to if (subsidy != Money.ZERO) subsidy.toJson() else null,
            "satisfaction" to satisfaction?.let(MultiRegionJson::number),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): BusDay {
                val members = MultiRegionJsonObject(json)
                return BusDay(
                    day = members.long("day"),
                    riders = members.long("riders"),
                    fares = MoneyEngine.required(members, "fares", scale),
                    cost = MoneyEngine.required(members, "cost", scale),
                    subsidy = MoneyEngine.ifPresent(members, "subsidy", scale),
                    satisfaction = members.optional("satisfaction")?.let(MultiRegionJson::asLong),
                )
            }
        }
    }

    /** Where a city bus route, cableway or ferry meets a station (iOS `BusTransfer`). */
    data class BusTransfer(
        val station: Long,
        val stop: Long,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "station" to MultiRegionJson.number(station),
            "stop" to MultiRegionJson.number(stop),
        )

        companion object {
            fun fromJson(json: JsonValue): BusTransfer {
                val members = MultiRegionJsonObject(json)
                return BusTransfer(station = members.long("station"), stop = members.long("stop"))
            }
        }
    }

    /** A bus route's vehicle tier (iOS `BusVehicleKind`). */
    enum class BusVehicleKind(override val rawValue: String) : MultiRegionRawValue {
        MINIBUS("minibus"),
        STANDARD("standard"),
        ELECTRIC("electric"),
        ARTICULATED("articulated"),
        COACH("coach"),
        ;

        val capacity: Long
            get() = when (this) {
                MINIBUS -> 32L
                STANDARD -> 70L
                ELECTRIC -> 76L
                ARTICULATED -> 150L
                COACH -> 50L
            }

        val seats: Long
            get() = when (this) {
                MINIBUS -> 20L
                STANDARD -> 26L
                ELECTRIC -> 28L
                ARTICULATED -> 46L
                COACH -> 50L
            }

        val metresPerHour: Long
            get() = when (this) {
                MINIBUS -> 20_000L
                STANDARD -> 18_000L
                ELECTRIC -> 19_000L
                ARTICULATED -> 17_000L
                COACH -> 26_000L
            }

        val price: Money
            get() = when (this) {
                MINIBUS -> Money(9_000_000L)
                STANDARD -> Money(15_000_000L)
                ELECTRIC -> Money(24_000_000L)
                ARTICULATED -> Money(32_000_000L)
                COACH -> Money(26_000_000L)
            }

        val costPerKilometre: Money
            get() = when (this) {
                MINIBUS -> Money(3_600L)
                STANDARD -> Money(6_000L)
                ELECTRIC -> Money(4_500L)
                ARTICULATED -> Money(9_600L)
                COACH -> Money(7_200L)
            }

        companion object {
            fun fromJson(json: JsonValue): BusVehicleKind = MultiRegionJson.asEnum(json)
        }
    }

    /** A bus route feeding a station or running between city stops (iOS `BusRoute`). */
    data class BusRoute(
        val id: Long,
        val station: Long? = null,
        val stops: List<LandBlockPosition>,
        val legMetres: List<Long>,
        val service: BusService,
        val buses: Long,
        val vehicle: BusVehicleKind = BusVehicleKind.STANDARD,
        val feederTrips: Long = 0L,
        val feederMinutes: Long = 0L,
        val localTrips: Long = 0L,
        val localMinutes: Long = 0L,
        val transfer: BusTransfer? = null,
        val ridersToday: Long = 0L,
        val riderThousandths: Long = 0L,
        val days: List<BusDay> = emptyList(),
    ) : MultiRegionEncodable {
        /** Road metres from end to end. */
        val metres: Long get() = legMetres.fold(0L, Math::addExact)

        /** Minutes there and back, layovers included, rounded up. */
        val roundTripMinutes: Long
            get() {
                val speed = vehicle.metresPerHour
                val driving = Math.addExact(
                    Math.multiplyExact(Math.multiplyExact(2L, metres), 60L),
                    Math.subtractExact(speed, 1L),
                ) / speed
                return Math.addExact(driving, LAYOVER_MINUTES)
            }

        /** Minutes between buses at [level], bounded by what [buses] can keep; `null` when resting or without buses. */
        fun headway(level: ServiceLineEngine.ServiceLevel): Long? {
            if (buses <= 0L) return null
            val target = service.targetMinutes(level) ?: return null
            val fewest = Math.addExact(roundTripMinutes, Math.subtractExact(buses, 1L)) / buses
            return maxOf(target, fewest)
        }

        /** Effective minutes between buses; `null` with no bus. */
        val headway: Long?
            get() {
                if (buses <= 0L) return null
                val fewest = Math.addExact(roundTripMinutes, Math.subtractExact(buses, 1L)) / buses
                return when (service) {
                    is BusService.Every, is BusService.Runs -> maxOf(service.minutesApart, fewest)
                    is BusService.Schedule -> {
                        val effPeak = maxOf(service.peak, fewest)
                        val effOffPeak = maxOf(service.offPeak, fewest)
                        Math.addExact(Math.addExact(effPeak, effOffPeak), 1L) / 2L
                    }
                }
            }

        /** Departures each way per day. */
        val dailyDepartures: Long
            get() {
                val hw = headway ?: return 0L
                return when (service) {
                    is BusService.Every -> ServiceLineEngine.MINUTES_PER_DAY / hw
                    is BusService.Runs -> {
                        val kept = ServiceLineEngine.MINUTES_PER_DAY / hw
                        minOf(service.minutes.size.toLong(), maxOf(1L, kept))
                    }
                    is BusService.Schedule -> {
                        val bands = ServiceLineEngine.ServiceDay.STANDARD.bands
                        var total = 0L
                        for (index in bands.indices) {
                            val start = bands[index].start.toLong()
                            val end = if (index + 1 < bands.size) bands[index + 1].start.toLong() else ServiceLineEngine.MINUTES_PER_DAY
                            val bandHeadway = headway(bands[index].level)
                            if (bandHeadway != null && bandHeadway > 0L) {
                                total = Math.addExact(total, Math.subtractExact(end, start) / bandHeadway)
                            }
                        }
                        total
                    }
                }
            }

        /** Daily operating cost adjusted for [fuelIndex] and [roadCongestionBump] (thousandths). */
        fun adjustedDailyCost(fuelIndex: Long, roadCongestionBump: Long): Money {
            val energyShare = if (vehicle == BusVehicleKind.ELECTRIC) 150L else 400L
            val energyMultiplier = Math.addExact(
                1_000L,
                Math.multiplyExact(Math.subtractExact(fuelIndex, 1_000L), energyShare) / 1_000L,
            )
            val totalMultiplier = maxOf(500L, Math.addExact(energyMultiplier, roadCongestionBump))
            return Money(Math.addExact(Math.multiplyExact(dailyCost.amount, totalMultiplier), 500L) / 1_000L)
        }

        /** Public-transit operating subsidy for a day with [fares] and [cost]. */
        fun dailySubsidy(fares: Money, cost: Money, extraCoveragePercent: Long = 0L): Money {
            if (dailyDepartures <= 0L || cost <= fares) return Money.ZERO
            val potentialTrips = Math.addExact(feederTrips, localTrips)
            if (potentialTrips <= 0L) return Money.ZERO
            val isRural = potentialTrips < RURAL_DEMAND_THRESHOLD
            var coveragePercent = if (feeds != null) {
                if (isRural) 70L else 35L
            } else {
                if (isRural) 50L else 0L
            }
            if (extraCoveragePercent > 0L) {
                coveragePercent = Math.addExact(coveragePercent, extraCoveragePercent)
            }
            if (coveragePercent <= 0L) return Money.ZERO
            if (vehicle == BusVehicleKind.ELECTRIC) {
                coveragePercent = Math.addExact(coveragePercent, 10L)
            }
            val maxCoverage = if (extraCoveragePercent > 0L) 90L else 80L
            coveragePercent = minOf(maxCoverage, coveragePercent)
            val deficit = Math.subtractExact(cost.amount, fares.amount)
            return Money(Math.multiplyExact(deficit, coveragePercent) / 100L)
        }

        /** Deterministic service satisfaction score (`0..100`). */
        fun satisfactionScore(demandRiders: Long? = null): Int {
            val hw = headway ?: return 0
            if (dailyCapacity <= 0L) return 0
            val headwayPoints = when {
                hw <= 10L -> 40L
                hw in 11L..20L -> 40L - (hw - 10L)
                hw in 21L..30L -> 30L - (hw - 20L)
                hw in 31L..60L -> 20L - (hw - 30L) / 3L
                else -> 5L
            }
            val loadRiders = demandRiders ?: days.lastOrNull()?.riders ?: Math.addExact(feederTrips, localTrips)
            val loadPoints = if (loadRiders > dailyCapacity) {
                10L
            } else {
                val loadPct = Math.multiplyExact(loadRiders, 100L) / dailyCapacity
                when {
                    loadPct <= 65L -> 40L
                    loadPct <= 85L -> 32L
                    else -> 20L
                }
            }
            val comfortPoints = when (vehicle) {
                BusVehicleKind.COACH -> 20L
                BusVehicleKind.ELECTRIC -> 18L
                BusVehicleKind.ARTICULATED -> 14L
                BusVehicleKind.STANDARD -> 12L
                BusVehicleKind.MINIBUS -> if (Math.addExact(feederTrips, localTrips) < RURAL_DEMAND_THRESHOLD) 14L else 10L
            }
            return minOf(100L, maxOf(0L, headwayPoints + loadPoints + comfortPoints)).toInt()
        }

        /** Daily operating cost before disruption adjustments, rounded half up to the cent. */
        val dailyCost: Money
            get() {
                val totalMetres = Math.multiplyExact(Math.multiplyExact(dailyDepartures, 2L), metres)
                return Money(Math.addExact(Math.multiplyExact(totalMetres, vehicle.costPerKilometre.amount), 500L) / 1_000L)
            }

        /** Station this route feeds: its own, or the one a city route meets. */
        val feeds: Long? get() = station ?: transfer?.station

        /** Maximum riders carried per day, both ways. */
        val dailyCapacity: Long get() = Math.multiplyExact(Math.multiplyExact(dailyDepartures, 2L), vehicle.capacity)

        /** Minutes on board from stop [index] to the station, rounded half up. */
        fun rideMinutes(fromStop: Int): Long = rideMinutes(from = fromStop, to = legMetres.size)

        /** Minutes on board between stops [from] and [to], rounded half up. */
        fun rideMinutes(from: Int, to: Int): Long {
            val low = minOf(from, to)
            val high = maxOf(from, to)
            var sum = 0L
            for (i in low until high) sum = Math.addExact(sum, legMetres[i])
            return Math.addExact(Math.multiplyExact(sum, 60L), vehicle.metresPerHour / 2L) / vehicle.metresPerHour
        }

        val isValid: Boolean
            get() {
                val minStops = if (station == null) 2 else 1
                val expectedLegs = stops.size - (if (station == null) 1 else 0)
                return stops.size in minStops..MAXIMUM_STOPS &&
                    legMetres.size == expectedLegs &&
                    (station == null || transfer == null) &&
                    (transfer == null || transfer.stop in 0L until stops.size.toLong()) &&
                    localTrips in 0L..StationDemand.MAXIMUM_DAILY_TRIPS &&
                    localMinutes in 0L..ServiceLineEngine.MINUTES_PER_DAY &&
                    legMetres.all { it in 0L..MAXIMUM_LEG_METRES } &&
                    service.isValid &&
                    buses in 0L..MAXIMUM_BUSES.toLong() &&
                    feederTrips in 0L..StationDemand.MAXIMUM_DAILY_TRIPS &&
                    feederMinutes in 0L..ServiceLineEngine.MINUTES_PER_DAY &&
                    ridersToday in 0L..OperationsEngine.MAXIMUM_HOURLY &&
                    riderThousandths in 0L until 1_000L &&
                    days.size <= KEPT_DAYS &&
                    days.all {
                        it.riders in 0L..MAXIMUM_DAY_RIDERS &&
                            it.fares in Money.ZERO..MAXIMUM_DAILY_AMOUNT &&
                            it.cost in Money.ZERO..MAXIMUM_DAILY_AMOUNT &&
                            it.subsidy in Money.ZERO..MAXIMUM_DAILY_AMOUNT &&
                            (it.satisfaction == null || it.satisfaction in 0L..100L)
                    } &&
                    days.zipWithNext().all { (a, b) -> a.day < b.day }
            }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.number(id),
            "station" to station?.let(MultiRegionJson::number),
            "stops" to JsonValue.Array(
                stops.map { MultiRegionJson.obj("row" to MultiRegionJson.number(it.row), "column" to MultiRegionJson.number(it.column)) },
            ),
            "legMetres" to MultiRegionJson.numbers(legMetres),
            "service" to service.toJson(),
            "buses" to MultiRegionJson.number(buses),
            "vehicle" to if (vehicle != BusVehicleKind.STANDARD) vehicle.toJson() else null,
            "feederTrips" to if (feederTrips != 0L) MultiRegionJson.number(feederTrips) else null,
            "feederMinutes" to if (feederMinutes != 0L) MultiRegionJson.number(feederMinutes) else null,
            "localTrips" to if (localTrips != 0L) MultiRegionJson.number(localTrips) else null,
            "localMinutes" to if (localMinutes != 0L) MultiRegionJson.number(localMinutes) else null,
            "transfer" to transfer?.toJson(),
            "ridersToday" to if (ridersToday != 0L) MultiRegionJson.number(ridersToday) else null,
            "riderThousandths" to if (riderThousandths != 0L) MultiRegionJson.number(riderThousandths) else null,
            "days" to if (days.isEmpty()) null else MultiRegionJson.array(days),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): BusRoute {
                val members = MultiRegionJsonObject(json)
                val id = members.long("id")
                val station = members.optional("station")?.let(MultiRegionJson::asLong)
                val stops = members.list("stops") { stopJson ->
                    val stopObj = MultiRegionJsonObject(stopJson)
                    LandBlockPosition(row = stopObj.long("row"), column = stopObj.long("column"))
                }
                if (stops.size > MAXIMUM_STOPS) {
                    throw MultiRegionDecodingException("A bus route has at most $MAXIMUM_STOPS stops.")
                }
                val legMetres = members.longs("legMetres")
                val service = BusService.fromJson(members.value("service"))
                val buses = members.long("buses")
                val vehicle = members.optional("vehicle")?.let { BusVehicleKind.fromJson(it) } ?: BusVehicleKind.STANDARD
                val feederTrips = members.optional("feederTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val feederMinutes = members.optional("feederMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val localTrips = members.optional("localTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val localMinutes = members.optional("localMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val transfer = members.optional("transfer")?.let(BusTransfer::fromJson)
                val ridersToday = members.optional("ridersToday")?.let(MultiRegionJson::asLong) ?: 0L
                val riderThousandths = members.optional("riderThousandths")?.let(MultiRegionJson::asLong) ?: 0L
                val days = members.optional("days")?.let { MultiRegionJson.list(it) { item -> BusDay.fromJson(item, scale) } }.orEmpty()
                val route = BusRoute(
                    id = id,
                    station = station,
                    stops = stops,
                    legMetres = legMetres,
                    service = service,
                    buses = buses,
                    vehicle = vehicle,
                    feederTrips = feederTrips,
                    feederMinutes = feederMinutes,
                    localTrips = localTrips,
                    localMinutes = localMinutes,
                    transfer = transfer,
                    ridersToday = ridersToday,
                    riderThousandths = riderThousandths,
                    days = days,
                )
                if (!route.isValid) {
                    throw MultiRegionDecodingException(
                        "A bus route has 1 to $MAXIMUM_STOPS stops (a city route 2), a leg for each (a city route's but the last), a service and 0 to $MAXIMUM_BUSES buses.",
                    )
                }
                return route
            }

            fun fromJson(text: String, scale: Long = MoneyEngine.DECODING_SCALE): BusRoute =
                fromJson(MultiRegionJson.parse(text), scale)
        }
    }

    /** Station data read by bus, cableway and ferry feeder calculations. */
    data class StationSnapshot(
        val id: Long,
        val location: CatalogPlanPoint,
        val isClosed: Boolean = false,
        val isDepot: Boolean = false,
    )

    /** Station daily trips record read by `countBusRiders` / `countCablewayRiders` / `countFerryRiders`. */
    data class PassengerDemandSnapshot(
        val station: Long,
        val dailyTrips: Long? = null,
    )

    /** Feeder summary returned by `busFeeders` / `cablewayFeeders` / `ferryFeeders`. */
    data class FeederSummary(val trips: Long, val minutes: Long)

    /** Land collected at one stop or pier (iOS `CityBusStopLand`). */
    data class StopLand(
        val share: LandDemShare = LandDemShare(),
        val walked: Long = 0L,
    )

    /** Part of `GameWorld` read and transformed by [BusRouteEngine]. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val now: GameTime = GameTime.ZERO,
        val land: CityLand = CityLand(),
        val landDemand: Boolean = true,
        val roads: RoadGrid? = null,
        val stations: List<StationSnapshot> = emptyList(),
        val passengers: List<PassengerDemandSnapshot> = emptyList(),
        val busRoutes: List<BusRoute> = emptyList(),
        val nextBusRouteID: Long = 1L,
        val acquisitions: List<LineAcquisitionEngine.LineAcquisition> = emptyList(),
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val accounts: CompanyAccounts = CompanyAccounts(),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        val modeShift: ModeShift? = null,
        val disruptions: HolidayDisruptions? = null,
        val transitDisruptions: Boolean = false,
        val busSubsidies: Boolean = false,
        val busSatisfactionFeedback: Boolean = false,
    ) {
        val drawsDemandFromLand: Boolean get() = landDemand && accounts.mode == EconomyMode.MANAGEMENT
        val landStations: List<StationSnapshot> get() = stations.filterNot { it.isClosed }
    }

    /** Result of [createBusRoute]. */
    data class Created(
        val world: World,
        val route: BusRoute,
        val addedShares: Map<Long, LandDemShare>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of mutating bus commands. */
    data class Change(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of [refreshBusFeeders]. */
    data class Refreshed(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
    )

    // region Shared geometry and share helpers

    /** Bounded deterministic ridership multiplier in thousandths (`850..1_150`, `BusRoute.satisfactionMultiplier`). */
    fun satisfactionMultiplier(score: Int): Long =
        maxOf(850L, minOf(1_150L, Math.addExact(1_000L, Math.multiplyExact(score.toLong() - 70L, 5L))))

    /** Minutes walking [units] in a straight line: 1.25× distance at 75 m/min, rounded half up (`BusRoute.walkMinutes`). */
    fun walkMinutes(units: Long): Long {
        val per = 75L * WorldCoordinate.UNITS_PER_METRE * 4L / 5L
        return Math.addExact(units, per / 2L) / per
    }

    /** Middle of road/land cell [cell] (`GameWorld.middle(of:)`). */
    fun middle(cell: LandBlockPosition): CatalogPlanPoint = CatalogPlanPoint(
        x = Math.addExact(Math.multiplyExact(cell.column, CityLand.CELL_LENGTH), CityLand.CELL_LENGTH / 2L),
        y = Math.addExact(Math.multiplyExact(cell.row, CityLand.CELL_LENGTH), CityLand.CELL_LENGTH / 2L),
    )

    /** Squared straight-line distance in world units (`GameWorld.squaredDistance`). */
    fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /** Scales each field of [share] by `numerator / denominator`, rounded down (`LandDemand.Share.scale`). */
    fun scaleShare(share: LandDemShare, numerator: Long, denominator: Long): LandDemShare = LandDemShare(
        residents = Math.multiplyExact(share.residents, numerator) / denominator,
        officeJobs = Math.multiplyExact(share.officeJobs, numerator) / denominator,
        shopJobs = Math.multiplyExact(share.shopJobs, numerator) / denominator,
        civicJobs = Math.multiplyExact(share.civicJobs, numerator) / denominator,
        leisureJobs = Math.multiplyExact(share.leisureJobs, numerator) / denominator,
    )

    // endregion

    // region Commands

    /** Opens a bus route to [station] (or a city route when `null`) (`GameWorld.createBusRoute`). */
    fun createBusRoute(
        world: World,
        station: Long?,
        stops: List<LandBlockPosition>,
        legMetres: List<Long>? = null,
        service: BusService,
        buses: Long,
        vehicle: BusVehicleKind = BusVehicleKind.STANDARD,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Created> {
        if (world.roads == null) return GameErrorOutcome.Refused(GameError.RoadsNotEnabled)
        if (station != null && world.stations.none { it.id == station }) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(station))
        }
        if (!service.isValid || buses !in 0L..MAXIMUM_BUSES.toLong()) {
            return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        }
        val (id, next) = when (val alloc = allocateID(world.nextBusRouteID)) {
            is GameErrorOutcome.Refused -> return alloc
            is GameErrorOutcome.Done -> alloc.value
        }
        val legs = when (val built = busLegs(world, station, stops, legMetres)) {
            is GameErrorOutcome.Refused -> return built
            is GameErrorOutcome.Done -> built.value
        }
        val route = BusRoute(
            id = id,
            station = station,
            stops = stops,
            legMetres = legs,
            service = service,
            buses = buses,
            vehicle = vehicle,
        )
        if (!route.isValid) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        val plainPrice = Money(
            Math.addExact(
                Math.multiplyExact(STOP_PRICE.amount, stops.size.toLong()),
                Math.multiplyExact(vehicle.price.amount, buses),
            ),
        )
        val afterSpend = when (val spent = spendOnBuses(world, plainPrice)) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val appended = afterSpend.copy(
            busRoutes = afterSpend.busRoutes + route,
            nextBusRouteID = next,
        )
        val refreshed = refreshBusFeeders(appended, excluded = excludedCells)
        val finalRoute = refreshed.world.busRoutes.last()
        return GameErrorOutcome.Done(
            Created(
                world = refreshed.world,
                route = finalRoute,
                addedShares = refreshed.addedShares,
                invalidatesPassengerPlan = true,
            ),
        )
    }

    /** Moves route [id]'s stops (`GameWorld.setBusRouteStops`). */
    fun setBusRouteStops(
        world: World,
        id: Long,
        stops: List<LandBlockPosition>,
        legMetres: List<Long>? = null,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = busRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        val existing = world.busRoutes[index]
        val legs = when (val built = busLegs(world, existing.station, stops, legMetres)) {
            is GameErrorOutcome.Refused -> return built
            is GameErrorOutcome.Done -> built.value
        }
        val added = maxOf(0, stops.size - existing.stops.size)
        val changed = existing.copy(
            stops = stops,
            legMetres = legs,
            transfer = null,
        )
        if (!changed.isValid) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        val afterSpend = when (val spent = spendOnBuses(world, Money(Math.multiplyExact(STOP_PRICE.amount, added.toLong())))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.busRoutes.toMutableList()
        nextRoutes[index] = changed
        val refreshed = refreshBusFeeders(afterSpend.copy(busRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, invalidatesPassengerPlan = true))
    }

    /** Changes route [id]'s bus count (`GameWorld.setBusCount`). */
    fun setBusCount(
        world: World,
        id: Long,
        buses: Long,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = busRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        if (buses !in 0L..MAXIMUM_BUSES.toLong()) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        val existing = world.busRoutes[index]
        if (buses == existing.buses) {
            return GameErrorOutcome.Done(Change(world, emptyMap(), invalidatesPassengerPlan = false))
        }
        val added = maxOf(0L, Math.subtractExact(buses, existing.buses))
        val afterSpend = when (val spent = spendOnBuses(world, Money(Math.multiplyExact(existing.vehicle.price.amount, added)))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.busRoutes.toMutableList()
        nextRoutes[index] = existing.copy(buses = buses)
        val refreshed = refreshBusFeeders(afterSpend.copy(busRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, invalidatesPassengerPlan = true))
    }

    /** Switches route [id]'s vehicle tier (`GameWorld.setBusVehicle`). */
    fun setBusVehicle(
        world: World,
        id: Long,
        vehicle: BusVehicleKind,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = busRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        val existing = world.busRoutes[index]
        if (vehicle == existing.vehicle) {
            return GameErrorOutcome.Done(Change(world, emptyMap(), invalidatesPassengerPlan = false))
        }
        val diff = maxOf(0L, Math.subtractExact(vehicle.price.amount, existing.vehicle.price.amount))
        val afterSpend = when (val spent = spendOnBuses(world, Money(Math.multiplyExact(diff, existing.buses)))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.busRoutes.toMutableList()
        nextRoutes[index] = existing.copy(vehicle = vehicle)
        val refreshed = refreshBusFeeders(afterSpend.copy(busRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, invalidatesPassengerPlan = true))
    }

    /** Sets when route [id]'s buses leave (`GameWorld.setBusRuns`). */
    fun setBusRuns(
        world: World,
        id: Long,
        service: BusService,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = busRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        if (!service.isValid) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        val existing = world.busRoutes[index]
        if (service == existing.service) {
            return GameErrorOutcome.Done(Change(world, emptyMap(), invalidatesPassengerPlan = false))
        }
        val nextRoutes = world.busRoutes.toMutableList()
        nextRoutes[index] = existing.copy(service = service)
        val refreshed = refreshBusFeeders(world.copy(busRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, invalidatesPassengerPlan = true))
    }

    /** Closes route [id] (`GameWorld.removeBusRoute`). */
    fun removeBusRoute(
        world: World,
        id: Long,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = busRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        val nextRoutes = world.busRoutes.toMutableList().apply { removeAt(index) }
        val nextAcquisitions = world.acquisitions.filterNot { it.busRoute == id }
        val refreshed = refreshBusFeeders(
            world.copy(busRoutes = nextRoutes, acquisitions = nextAcquisitions),
            excluded = excludedCells,
        )
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, invalidatesPassengerPlan = true))
    }

    /** Records that route [id] is a bought real bus route (`GameWorld.recordBusAcquisition`). */
    fun recordBusAcquisition(
        world: World,
        id: Long,
        realRoute: String,
        dailyRiders: Long,
    ): GameErrorOutcome<World> {
        if (busRouteIndex(world, id) == null) return GameErrorOutcome.Refused(GameError.UnknownBusRoute(id))
        if (world.acquisitions.any { AirportEngine.sameText(it.realLine, realRoute) || it.busRoute == id }) {
            return GameErrorOutcome.Refused(GameError.LineAlreadyAcquired)
        }
        if (realRoute.isEmpty() ||
            GoalsEngine.characterCount(realRoute) > LineAcquisitionEngine.MAXIMUM_NAME_LENGTH ||
            dailyRiders !in 0L..LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidAcquisition)
        }
        val value = LineAcquisitionEngine.value(dailyRiders)
        val afterSpend = when (val spent = spendOnBuses(world, value)) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val purchase = LineAcquisitionEngine.LineAcquisition.bus(
            realLine = realRoute,
            busRoute = id,
            day = dayIndex(world.now),
            value = world.ruleModifiers.constructionCost(value),
        )
        return GameErrorOutcome.Done(afterSpend.copy(acquisitions = afterSpend.acquisitions + purchase))
    }

    /** Turns daily public-transit operating subsidies on or off (`GameWorld.setBusSubsidies`). */
    fun setBusSubsidies(world: World, enabled: Boolean): World = world.copy(busSubsidies = enabled)

    /** Turns deterministic bus satisfaction scoring and ridership feedback on or off (`GameWorld.setBusSatisfactionFeedback`). */
    fun setBusSatisfactionFeedback(world: World, enabled: Boolean): World = world.copy(busSatisfactionFeedback = enabled)

    // endregion

    // region Queries

    /** Route [id], or `null` (`GameWorld.busRoute(id:)`). */
    fun busRoute(world: World, id: Long): BusRoute? = world.busRoutes.firstOrNull { it.id == id }

    /** Shortest road path in metres within [SEARCH_LIMIT] cells (`GameWorld.busRoadMetres(from:to:)`). */
    fun busRoadMetres(roads: RoadGrid?, from: LandBlockPosition, to: LandBlockPosition): Long? {
        if (roads == null) return null
        return RoadGridEngine.roadMetres(roads, from, to)
    }

    /** Feeders of [origin]: running bus routes, followed by cableways and ferries (`GameWorld.busFeeders(of:)`). */
    fun busFeeders(
        world: World,
        origin: Long,
        cablewayFeeders: List<FeederSummary> = emptyList(),
        ferryFeeders: List<FeederSummary> = emptyList(),
    ): List<FeederSummary> =
        world.busRoutes.mapNotNull { route ->
            if (route.feeds == origin && route.feederTrips > 0L) FeederSummary(route.feederTrips, route.feederMinutes) else null
        } + cablewayFeeders + ferryFeeders

    // endregion

    // region Feeders, transfers, city trips, ridership & settlement

    /** Computes each bus route's feeder land share, transfers and city trips (`GameWorld.refreshBusFeeders(excluding:)`). */
    fun refreshBusFeeders(world: World, excluded: Set<Int> = emptySet()): Refreshed {
        if (world.busRoutes.isEmpty()) return Refreshed(world, emptyMap())
        val fed = world.landStations
        val withTransfers = refreshBusTransfers(world, fed)
        val routes = withTransfers.busRoutes
        val added = LinkedHashMap<Long, LandDemShare>()
        val feederTrips = LongArray(routes.size)
        val feederMinutes = LongArray(routes.size)
        val stopLand = Array<Array<StopLand>>(routes.size) { emptyArray() }
        if (withTransfers.drawsDemandFromLand) {
            val walkable = HashSet<Int>()
            for (station in fed) {
                withTransfers.land.forEachCell(CityLand.CATCHMENT_RADIUS, station.location) { index, _ -> walkable.add(index) }
            }
            val fedIds = fed.mapTo(HashSet()) { it.id }
            val nearest = HashMap<Int, NearestStop>()
            for (position in routes.indices) {
                val route = routes[position]
                if (route.dailyDepartures <= 0L) continue
                if (route.station != null && route.station !in fedIds) continue
                for (stop in route.stops.indices) {
                    val cell = route.stops[stop]
                    withTransfers.land.forEachCell(STOP_REACH, middle(cell)) { index, squared ->
                        if (index in walkable || index in excluded) return@forEachCell
                        val candidate = NearestStop(squared, position, stop)
                        val prev = nearest[index]
                        if (prev == null || candidate < prev) nearest[index] = candidate
                    }
                }
            }
            val shares = Array(routes.size) { LandDemShare() }
            val weighted = LongArray(routes.size)
            for (position in routes.indices) {
                if (routes[position].station == null) {
                    stopLand[position] = Array(routes[position].stops.size) { StopLand() }
                }
            }
            val byStationId = withTransfers.stations.associateBy { it.id }
            for (index in nearest.keys.sorted()) {
                val chosen = nearest.getValue(index)
                val cell = withTransfers.land.cells[index]
                val people = Math.addExact(cell.residents, cell.jobs)
                if (people <= 0L) continue
                val route = routes[chosen.route]
                val walk = walkMinutes(FixedPoint.roundedSquareRoot(chosen.squared))
                if (route.station == null) {
                    val cur = stopLand[chosen.route][chosen.stop]
                    stopLand[chosen.route][chosen.stop] = StopLand(
                        share = cur.share.adding(cell.residents, cell.jobs, cell.use),
                        walked = Math.addExact(cur.walked, Math.multiplyExact(people, walk)),
                    )
                }
                val ride: Long = if (route.station != null) {
                    route.rideMinutes(fromStop = chosen.stop)
                } else {
                    val transfer = route.transfer ?: continue
                    val met = byStationId[transfer.station] ?: continue
                    val at = route.stops[transfer.stop.toInt()]
                    Math.addExact(
                        route.rideMinutes(from = chosen.stop, to = transfer.stop.toInt()),
                        walkMinutes(FixedPoint.roundedSquareRoot(squaredDistance(middle(at), met.location))),
                    )
                }
                val wait = Math.addExact(route.headway!!, 1L) / 2L
                val minutes = minOf(ServiceLineEngine.MINUTES_PER_DAY, Math.addExact(Math.addExact(walk, wait), ride))
                shares[chosen.route] = shares[chosen.route].adding(cell.residents, cell.jobs, cell.use)
                weighted[chosen.route] = Math.addExact(weighted[chosen.route], Math.multiplyExact(people, minutes))
            }
            for (position in routes.indices) {
                val people = shares[position].people
                val scaled = scaleShare(shares[position], RIDER_SHARE_NUMERATOR, RIDER_SHARE_DENOMINATOR)
                val trips = scaled.demand?.dailyTrips
                val feeds = routes[position].feeds
                if (people <= 0L || trips == null || feeds == null) continue
                feederTrips[position] = trips
                feederMinutes[position] = Math.addExact(Math.multiplyExact(weighted[position], 2L), people) / Math.multiplyExact(2L, people)
                added[feeds] = (added[feeds] ?: LandDemShare()) + scaled
            }
        }
        val withFeeders = withTransfers.copy(
            busRoutes = routes.mapIndexed { position, route ->
                route.copy(feederTrips = feederTrips[position], feederMinutes = feederMinutes[position])
            },
        )
        val finalWorld = refreshCityBusTrips(withFeeders, stopLand.map { it.asList() })
        return Refreshed(finalWorld, added)
    }

    /** Updates each city route's transfer station (`GameWorld.refreshBusTransfers(among:)`). */
    fun refreshBusTransfers(world: World, stations: List<StationSnapshot>): World {
        val reach = Math.multiplyExact(STOP_REACH, STOP_REACH)
        val updated = world.busRoutes.map { route ->
            var best: NearestTransfer? = null
            if (route.station == null) {
                for (stop in route.stops.indices) {
                    val point = middle(route.stops[stop])
                    for (station in stations) {
                        if (station.isDepot) continue
                        val squared = squaredDistance(point, station.location)
                        if (squared > reach) continue
                        val candidate = NearestTransfer(squared, station.id, stop)
                        if (best == null || candidate < best) best = candidate
                    }
                }
            }
            route.copy(transfer = best?.let { BusTransfer(station = it.station, stop = it.stop.toLong()) })
        }
        return world.copy(busRoutes = updated)
    }

    /** Computes city bus OD trips between stops (`GameWorld.refreshCityBusTrips(_:)`). */
    fun refreshCityBusTrips(world: World, stopLand: List<List<StopLand>>): World {
        val updated = world.busRoutes.mapIndexed { position, route ->
            val reached = stopLand.getOrNull(position).orEmpty()
            val hw = route.headway
            if (reached.isEmpty() || hw == null) {
                route.copy(localTrips = 0L, localMinutes = 0L)
            } else {
                val result = computeLocalTrips(
                    reached = reached,
                    stopCells = route.stops,
                    shareNumerator = LOCAL_SHARE_NUMERATOR,
                    shareDenominator = LOCAL_SHARE_DENOMINATOR,
                    waitMinutes = Math.addExact(hw, 1L) / 2L,
                    modeShift = world.modeShift,
                    rideMinutes = { from, to -> route.rideMinutes(from, to) },
                )
                route.copy(localTrips = result.first, localMinutes = result.second)
            }
        }
        return world.copy(busRoutes = updated)
    }

    /** Counts riders carried to or from [station] by feeding bus routes (`GameWorld.countBusRiders(_:at:)`). */
    fun countBusRiders(world: World, boarded: Long, station: Long): World {
        if (boarded <= 0L || world.accounts.mode != EconomyMode.MANAGEMENT || world.busRoutes.isEmpty()) return world
        val trips = world.passengers.firstOrNull { it.station == station }?.dailyTrips
        if (trips == null || trips <= 0L) return world
        val updated = world.busRoutes.map { route ->
            if (route.feeds != station || route.feederTrips <= 0L) {
                route
            } else {
                val addedThousandths = Math.multiplyExact(
                    Math.multiplyExact(boarded, minOf(trips, route.feederTrips)),
                    1_000L,
                ) / trips
                val thousandths = Math.addExact(route.riderThousandths, addedThousandths)
                route.copy(
                    ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(route.ridersToday, thousandths / 1_000L)),
                    riderThousandths = thousandths % 1_000L,
                )
            }
        }
        return world.copy(busRoutes = updated)
    }

    /** Settles day [day] for all bus routes (`GameWorld.settleBuses(day:time:)`). */
    fun settleBuses(world: World, day: Long, time: GameTime): World {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.busRoutes.isEmpty()) return world
        val fuelIndex = if (world.transitDisruptions) {
            world.disruptions?.let { WeatherEngine.fuelSpell(it, day)?.index } ?: 1_000L
        } else {
            1_000L
        }
        val congestionBump = if (world.transitDisruptions) {
            world.disruptions?.let { WeatherEngine.roadCongestion(it, day)?.busCostBump } ?: 0L
        } else {
            0L
        }
        val carFreeSpell = if (world.transitDisruptions) {
            world.disruptions?.let { WeatherEngine.carFreeDay(it, day) }
        } else {
            null
        }
        val carFreeBonus = carFreeSpell?.subsidyBonusPercent ?: 0L
        val carFreeBusBoost = carFreeSpell?.demandBoost ?: 0L
        var fares = Money.ZERO
        var cost = Money.ZERO
        var totalSubsidy = Money.ZERO
        val updatedRoutes = world.busRoutes.map { route ->
            val baseDemand = Math.addExact(route.ridersToday, route.localTrips)
            val rawDemand = if (carFreeBusBoost > 0L) {
                Math.addExact(Math.multiplyExact(baseDemand, Math.addExact(1_000L, carFreeBusBoost)), 500L) / 1_000L
            } else {
                baseDemand
            }
            val riders: Long
            val daySatisfaction: Long?
            if (world.busSatisfactionFeedback) {
                val prevScore = route.days.lastOrNull()?.satisfaction?.toInt()
                    ?: route.satisfactionScore(demandRiders = rawDemand)
                val mult = satisfactionMultiplier(prevScore)
                val adjustedDemand = Math.addExact(Math.multiplyExact(rawDemand, mult), 500L) / 1_000L
                riders = minOf(route.dailyCapacity, adjustedDemand)
                daySatisfaction = route.satisfactionScore(demandRiders = adjustedDemand).toLong()
            } else {
                riders = minOf(route.dailyCapacity, rawDemand)
                daySatisfaction = null
            }
            val routeFares = world.ruleModifiers.revenue(Money(Math.multiplyExact(riders, FARE.amount)))
            val rawCost = if (world.transitDisruptions) {
                route.adjustedDailyCost(fuelIndex = fuelIndex, roadCongestionBump = congestionBump)
            } else {
                route.dailyCost
            }
            val routeCost = world.ruleModifiers.otherCost(rawCost)
            val routeSubsidy = if (world.busSubsidies) {
                route.dailySubsidy(fares = routeFares, cost = routeCost, extraCoveragePercent = carFreeBonus)
            } else {
                Money.ZERO
            }
            fares += routeFares
            cost += routeCost
            totalSubsidy += routeSubsidy
            val nextDays = (route.days + BusDay(
                day = day,
                riders = riders,
                fares = routeFares,
                cost = routeCost,
                subsidy = routeSubsidy,
                satisfaction = daySatisfaction,
            )).let { list -> if (list.size > KEPT_DAYS) list.drop(1) else list }
            route.copy(days = nextDays, ridersToday = 0L)
        }
        var current = world.copy(busRoutes = updatedRoutes)
        if (fares > Money.ZERO || cost > Money.ZERO) {
            val entry = LedgerEntry(
                kind = LedgerEntry.Kind.DAILY_BUSES,
                time = time,
                amount = fares - cost,
                breakdown = listOf(
                    LedgerLine(item = LedgerItem.BUS_FARES, amount = fares),
                    LedgerLine(item = LedgerItem.BUS_RUNNING, amount = Money.ZERO - cost),
                ),
            )
            current = current.copy(
                economy = current.economy.settled(entry.amount),
                accounts = current.accounts.recording(entry, day = day),
            )
        }
        if (totalSubsidy > Money.ZERO) {
            val entry = LedgerEntry(
                kind = LedgerEntry.Kind.DAILY_BUS_SUBSIDY,
                time = time,
                amount = totalSubsidy,
                breakdown = listOf(LedgerLine(item = LedgerItem.SUBSIDY, amount = totalSubsidy)),
            )
            current = current.copy(
                economy = current.economy.settled(entry.amount),
                accounts = current.accounts.recording(entry, day = day),
            )
        }
        return current
    }

    /** Save/world invariant check (`GameWorld.busRoutesProblem()`). */
    fun busRoutesProblem(world: World): String? {
        if (world.nextBusRouteID < 1L) return "The next bus route's number is 1 or more."
        if (world.busRoutes.isEmpty()) return null
        if (world.roads == null) return "Bus routes run only on a world's roads."
        val ids = world.stations.mapTo(HashSet()) { it.id }
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        val allGood = world.busRoutes.all { route ->
            val fed = route.station ?: route.transfer?.station
            route.isValid &&
                route.id in 1L until world.nextBusRouteID &&
                (fed == null || fed in ids) &&
                route.stops.all { it.row in rows && it.column in columns }
        } && world.busRoutes.zipWithNext().all { (a, b) -> a.id < b.id }
        if (!allGood) {
            return "Each bus route is well formed, a number handed out, in order, to a station the world has (a city route's transfer too), its stops in the world."
        }
        return null
    }

    // endregion

    // region Shared internal algorithms (also used by CablewayEngine and FerryEngine)

    internal class NearestStop(val squared: Long, val route: Int, val stop: Int) : Comparable<NearestStop> {
        override fun compareTo(other: NearestStop): Int {
            val c1 = squared.compareTo(other.squared)
            if (c1 != 0) return c1
            val c2 = route.compareTo(other.route)
            if (c2 != 0) return c2
            return stop.compareTo(other.stop)
        }
    }

    internal class NearestTransfer(val squared: Long, val station: Long, val stop: Int) : Comparable<NearestTransfer> {
        override fun compareTo(other: NearestTransfer): Int {
            val c1 = squared.compareTo(other.squared)
            if (c1 != 0) return c1
            val c2 = station.compareTo(other.station)
            if (c2 != 0) return c2
            return stop.compareTo(other.stop)
        }
    }

    private class LocalPart(val stop: Int, var whole: Long, val rest: Long)

    /**
     * Computes `(localTrips, localMinutes)` between stops/piers for city buses,
     * cableways and ferries using Swift's exact largest-remainder, truncated
     * distance share and mode-shift rules.
     */
    internal fun computeLocalTrips(
        reached: List<StopLand>,
        stopCells: List<LandBlockPosition>,
        shareNumerator: Long,
        shareDenominator: Long,
        waitMinutes: Long,
        modeShift: ModeShift?,
        rideMinutes: (from: Int, to: Int) -> Long,
    ): Pair<Long, Long> {
        val people = LongArray(reached.size) { reached[it].share.people }
        val walks = LongArray(reached.size) { i ->
            val p = people[i]
            if (p > 0L) Math.addExact(Math.multiplyExact(reached[i].walked, 2L), p) / Math.multiplyExact(2L, p) else 0L
        }
        var total = 0L
        var weighted = 0L
        val fullDistanceSquared = Math.multiplyExact(DistanceDemandEngine.FULL_DISTANCE, DistanceDemandEngine.FULL_DISTANCE)
        for (from in reached.indices) {
            val scaled = scaleShare(reached[from].share, shareNumerator, shareDenominator)
            val trips = scaled.demand?.dailyTrips ?: continue
            val others = people.indices.filter { it != from && people[it] > 0L }
            val sum = others.fold(0L) { acc, idx -> Math.addExact(acc, people[idx]) }
            if (sum <= 0L) continue
            val parts = others.map { idx ->
                val prod = Math.multiplyExact(trips, people[idx])
                LocalPart(stop = idx, whole = prod / sum, rest = prod % sum)
            }
            var left = Math.subtractExact(trips, parts.fold(0L) { acc, p -> Math.addExact(acc, p.whole) })
            val order = parts.indices.sortedWith(compareByDescending<Int> { parts[it].rest }.thenBy { parts[it].stop })
            for (index in order) {
                if (left <= 0L) break
                parts[index].whole = Math.addExact(parts[index].whole, 1L)
                left -= 1L
            }
            for (part in parts) {
                if (part.whole <= 0L) continue
                val squared = squaredDistance(middle(stopCells[from]), middle(stopCells[part.stop]))
                var kept = Math.multiplyExact(part.whole, DistanceDemandEngine.share(squared)) / 1_000L
                val minutes = minOf(
                    ServiceLineEngine.MINUTES_PER_DAY,
                    Math.addExact(
                        Math.addExact(Math.addExact(walks[from], walks[part.stop]), waitMinutes),
                        rideMinutes(from, part.stop),
                    ),
                )
                if (modeShift != null && squared >= fullDistanceSquared) {
                    val units = FixedPoint.roundedSquareRoot(squared)
                    val metres = Math.addExact(units, WorldCoordinate.UNITS_PER_METRE / 2L) / WorldCoordinate.UNITS_PER_METRE
                    val share = modeShift.share(railMinutes = minutes, roadMinutes = ModeShiftEngine.roadMinutes(metres))
                    kept = Math.subtractExact(kept, ModeShiftEngine.lost(kept, share))
                }
                total = Math.addExact(total, kept)
                weighted = Math.addExact(weighted, Math.multiplyExact(kept, minutes))
            }
        }
        if (total <= 0L) return 0L to 0L
        val localTrips = minOf(StationDemand.MAXIMUM_DAILY_TRIPS, total)
        val localMinutes = Math.addExact(Math.multiplyExact(weighted, 2L), total) / Math.multiplyExact(2L, total)
        return localTrips to localMinutes
    }

    private fun allocateID(next: Long): GameErrorOutcome<Pair<Long, Long>> =
        if (next == Long.MAX_VALUE) {
            GameErrorOutcome.Refused(GameError.IdsExhausted)
        } else {
            GameErrorOutcome.Done(next to (next + 1L))
        }

    private fun busRouteIndex(world: World, id: Long): Int? {
        val index = world.busRoutes.indexOfFirst { it.id == id }
        return if (index >= 0) index else null
    }

    private fun busLegs(
        world: World,
        station: Long?,
        stops: List<LandBlockPosition>,
        given: List<Long>?,
    ): GameErrorOutcome<List<Long>> {
        val roads = world.roads ?: return GameErrorOutcome.Refused(GameError.RoadsNotEnabled)
        val minStops = if (station == null) 2 else 1
        val legCount = stops.size - (if (station == null) 1 else 0)
        if (stops.size !in minStops..MAXIMUM_STOPS) return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
        if (given != null) {
            if (given.size != legCount || !given.all { it in 0L..MAXIMUM_LEG_METRES }) {
                return GameErrorOutcome.Refused(GameError.InvalidBusRoute)
            }
        }
        if (!stops.all { it in roads }) return GameErrorOutcome.Refused(GameError.BusStopOffRoad)
        if (given != null) return GameErrorOutcome.Done(given)
        val ends = stops.toMutableList()
        if (station != null) {
            val location = world.stations.firstOrNull { it.id == station }?.location
                ?: return GameErrorOutcome.Refused(GameError.BusStopOffRoad)
            val stationCell = RoadGridEngine.roadCell(location)
            if (stationCell !in roads) return GameErrorOutcome.Refused(GameError.BusStopOffRoad)
            ends.add(stationCell)
        }
        val legs = ArrayList<Long>(legCount)
        for (leg in 0 until legCount) {
            val metres = RoadGridEngine.roadMetres(roads, ends[leg], ends[leg + 1])
                ?: return GameErrorOutcome.Refused(GameError.BusStopsNotConnected(leg.toLong()))
            legs.add(metres)
        }
        return GameErrorOutcome.Done(legs)
    }

    private fun dayIndex(time: GameTime): Long = CompanyAccounts.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    private fun spendOnBuses(world: World, plain: Money): GameErrorOutcome<World> {
        val price = world.ruleModifiers.constructionCost(plain)
        if (price <= Money.ZERO) return GameErrorOutcome.Done(world)
        val spent = when (val outcome = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> outcome.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(required = outcome.required, available = outcome.available))
        }
        val accounts = AirRouteEngine.bookCapitalSpending(world.accounts, dayIndex(world.now), price)
        return GameErrorOutcome.Done(world.copy(economy = spent, accounts = accounts))
    }

    // endregion
}
