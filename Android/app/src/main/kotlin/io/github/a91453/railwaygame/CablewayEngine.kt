package io.github.a91453.railwaygame

/*
 * Decision 2163 (iOS decisions 574, 586, 587, 589, 880, 1004 and 1040):
 * cableways (gondola lifts and funiculars) — stops and angle stations, spans,
 * pricing, capacity, operating hours, Monday maintenance, weather/typhoon
 * closure, named and proximity transfers, land feeder catchment, local stop-to-
 * stop trips, cross-mode tourist feeder rides, nearby sightseer rides, midnight
 * settlement, validation and JSON coding. A 1:1 port of GameCore's
 * `Passenger/Cableway.swift`.
 *
 * Everything is nested in [CablewayEngine] so the package gains a single
 * top-level symbol. Reuses [BusRouteEngine], [FerryEngine], [CityLand],
 * [LandDemShare], [LandBlockPosition], [LandBlocksEngine], [StationDemand],
 * [StationDemandEngine], [ModeShift], [WeatherEngine], [HolidaysEngine],
 * [HolidayDisruptions], [GeoAnchor], [Tourism], [Attraction], [TourismFeeder],
 * [GameEconomy], [CompanyAccounts], [WorldRuleModifiers], [LedgerEntry],
 * [LedgerLine], [LedgerItem], [CatalogPlanPoint], [CatalogWorldBounds],
 * [WorldCoordinate], [WorldCoordPlanPoints], [FixedPoint], [OperationsEngine],
 * [GameError], [GameErrorOutcome], [GameTime], [Money], [MoneyEngine] and
 * [MultiRegionJson].
 *
 * Pure values, whole numbers only. GameCore stays the sole authority for a
 * running game; nothing in the app reads this yet. Where Swift traps on
 * overflow this throws [ArithmeticException]. Change iOS first: the tests read
 * and lock the Swift source.
 */

/** Pure rules of `Sources/GameCore/Passenger/Cableway.swift`. */
internal object CablewayEngine {
    /** The most stops a cableway has (`Cableway.maximumStops`). */
    const val MAXIMUM_STOPS: Int = 8

    /** How far a boarding stop may be from a named station (`Cableway.namedTransferReach`): 500 m. */
    const val NAMED_TRANSFER_REACH: Long = 500L * WorldCoordinate.UNITS_PER_METRE

    /** Longest span between two stops: 5 km (`Cableway.maximumLegMetres`). */
    const val MAXIMUM_LEG_METRES: Long = 5_000L

    /** Gondola speed: 5 m/s (`Cableway.metresPerSecond`). */
    const val METRES_PER_SECOND: Long = 5L

    /** Seconds a gondola cabin takes through each intermediate stop (`Cableway.stopPassSeconds`). */
    const val STOP_PASS_SECONDS: Long = 60L

    /** Seconds between gondola cabins (`Cableway.cabinIntervalSeconds`). */
    const val CABIN_INTERVAL_SECONDS: Long = 12L

    /** Seats in a gondola cabin (`Cableway.cabinSeats`). */
    const val CABIN_SEATS: Long = 8L

    /** Minutes waiting for a cabin (`Cableway.waitMinutes`). */
    const val WAIT_MINUTES: Long = 1L

    /** Single-trip fare: NT$180 (`Cableway.fare`). */
    val FARE: Money = Money(18_000L)

    /** Construction prices (`Cableway.stationPrice`, `angleStationPrice`, `pricePerMetre`). */
    val STATION_PRICE: Money = Money(60_000_000L)
    val ANGLE_STATION_PRICE: Money = Money(20_000_000L)
    val PRICE_PER_METRE: Money = Money(150_000L)

    /** Daily running cost per metre of rope: NT$5 (`Cableway.dailyCostPerMetre`). */
    val DAILY_COST_PER_METRE: Money = Money(500L)

    /** Share of stop land riding between stops: 1/4 (`Cableway.localShare`). */
    const val LOCAL_SHARE_NUMERATOR: Long = 1L
    const val LOCAL_SHARE_DENOMINATOR: Long = 4L

    /** Share of stop land riding to the station: 1/2 (`Cableway.riderShare`). */
    const val RIDER_SHARE_NUMERATOR: Long = 1L
    const val RIDER_SHARE_DENOMINATOR: Long = 2L

    /** Distance from a boarding stop within which sight visitors ride (`Cableway.sightseerReach`): 2 km. */
    const val SIGHTSEER_REACH: Long = 2_000L * WorldCoordinate.UNITS_PER_METRE

    /** Sightseer share in thousandths for a full-length rope (`Cableway.sightseerShare`). */
    const val SIGHTSEER_SHARE: Long = 100L

    /** Rope length drawing full [SIGHTSEER_SHARE]: 1,500 m (`Cableway.sightseerFullMetres`). */
    const val SIGHTSEER_FULL_METRES: Long = 1_500L

    /** Days of takings kept (`Cableway.keptDays`). */
    const val KEPT_DAYS: Int = 30

    /** Gondola hourly capacity each way (`Cableway.hourlyCapacity`): 2,400. */
    const val HOURLY_CAPACITY: Long = 3_600L / CABIN_INTERVAL_SECONDS * CABIN_SEATS

    /** What takes tourists on from a railway station (iOS `FeederAccess.Feeder`). */
    sealed interface Feeder {
        data class Cableway(val id: Long) : Feeder
        data class Bus(val id: Long) : Feeder
        data class Ferry(val id: Long) : Feeder

        fun toTourismFeeder(): TourismFeeder = when (this) {
            is Cableway -> TourismFeeder.Cableway(id)
            is Bus -> TourismFeeder.Bus(id)
            is Ferry -> TourismFeeder.Ferry(id)
        }

        companion object {
            fun fromTourismFeeder(feeder: TourismFeeder): Feeder = when (feeder) {
                is TourismFeeder.Cableway -> Cableway(feeder.id)
                is TourismFeeder.Bus -> Bus(feeder.id)
                is TourismFeeder.Ferry -> Ferry(feeder.id)
            }
        }
    }

    /** How tourists reach a sight no station serves on foot (iOS `FeederAccess`). */
    data class FeederAccess(val station: Long, val feeder: Feeder)

    /** A cableway's stop: boarding station or angle station (iOS `CablewayStop`). */
    data class CablewayStop(
        val cell: LandBlockPosition,
        val boards: Boolean = true,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "row" to MultiRegionJson.number(cell.row),
            "column" to MultiRegionJson.number(cell.column),
            "angle" to if (!boards) JsonValue.Bool(true) else null,
        )

        companion object {
            fun fromJson(json: JsonValue): CablewayStop {
                val members = MultiRegionJsonObject(json)
                val cell = LandBlockPosition(row = members.long("row"), column = members.long("column"))
                val angle = members.optional("angle")?.let { raw ->
                    (raw as? JsonValue.Bool ?: throw MultiRegionDecodingException("\"angle\" is not true or false.")).value
                } ?: false
                return CablewayStop(cell = cell, boards = !angle)
            }
        }
    }

    /** One day of a cableway's takings (iOS `CablewayDay`). */
    data class CablewayDay(
        val day: Long,
        val riders: Long,
        val fares: Money,
        val cost: Money,
        val closed: Boolean,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "day" to MultiRegionJson.number(day),
            "riders" to MultiRegionJson.number(riders),
            "fares" to fares.toJson(),
            "cost" to cost.toJson(),
            "closed" to JsonValue.Bool(closed),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): CablewayDay {
                val members = MultiRegionJsonObject(json)
                return CablewayDay(
                    day = members.long("day"),
                    riders = members.long("riders"),
                    fares = MoneyEngine.required(members, "fares", scale),
                    cost = MoneyEngine.required(members, "cost", scale),
                    closed = members.bool("closed"),
                )
            }
        }
    }

    /** What runs on the cableway (iOS `Cableway.Kind`, decision 1040). */
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        AERIAL("aerial"),
        FUNICULAR("funicular"),
        ;

        val metresPerSecond: Long get() = if (this == AERIAL) METRES_PER_SECOND else 6L

        val stopSeconds: Long get() = if (this == AERIAL) STOP_PASS_SECONDS else 20L

        val hourlyCapacity: Long get() = if (this == AERIAL) HOURLY_CAPACITY else 1_575L

        /** Second of game day [day] it opens. */
        fun opens(day: Long): Long = if (this == AERIAL) 9L * 3_600L else 7L * 3_600L + 1_800L

        /** Second of game day [day] it closes. */
        fun closes(day: Long): Long =
            if (this == AERIAL) {
                Math.addExact(opens(day), Math.multiplyExact(operatingHours(day), 3_600L))
            } else {
                23L * 3_600L
            }

        val restsOnMonday: Boolean get() = this == AERIAL

        val stopsInThunderstorms: Boolean get() = this == AERIAL

        companion object {
            fun fromJson(json: JsonValue): Kind = MultiRegionJson.asEnum(json)
        }
    }

    /** A cableway (iOS `Cableway`). */
    data class Cableway(
        val id: Long,
        val kind: Kind = Kind.AERIAL,
        val stops: List<CablewayStop>,
        val legMetres: List<Long>,
        val feederTrips: Long = 0L,
        val feederMinutes: Long = 0L,
        val localTrips: Long = 0L,
        val localMinutes: Long = 0L,
        val transfer: BusRouteEngine.BusTransfer? = null,
        val meetsNear: CatalogPlanPoint? = null,
        val ridersToday: Long = 0L,
        val riderThousandths: Long = 0L,
        val days: List<CablewayDay> = emptyList(),
    ) : MultiRegionEncodable {
        /** Thousandths of a nearby sight's visitors that ride it. */
        val sightseerPermille: Long
            get() = Math.multiplyExact(SIGHTSEER_SHARE, minOf(metres, SIGHTSEER_FULL_METRES)) / SIGHTSEER_FULL_METRES

        /** Rope metres from end to end. */
        val metres: Long get() = legMetres.fold(0L, Math::addExact)

        /** Most riders carried on game day [day], both ways. */
        fun dailyCapacity(day: Long): Long =
            Math.multiplyExact(
                Math.multiplyExact(kind.hourlyCapacity, Math.subtractExact(kind.closes(day), kind.opens(day))) / 3_600L,
                2L,
            )

        /** Daily operating cost. */
        val dailyCost: Money get() = Money(Math.multiplyExact(metres, DAILY_COST_PER_METRE.amount))

        /** Seconds on board from stop [from] to stop [to]. */
        fun rideSeconds(from: Int, to: Int): Long {
            val low = minOf(from, to)
            val high = maxOf(from, to)
            var sum = 0L
            for (i in low until high) sum = Math.addExact(sum, legMetres[i])
            val speed = kind.metresPerSecond
            val travel = Math.addExact(sum, Math.subtractExact(speed, 1L)) / speed
            val passed = maxOf(0, high - low - 1).toLong()
            return Math.addExact(travel, Math.multiplyExact(passed, kind.stopSeconds))
        }

        /** Minutes on board from stop [from] to stop [to], rounded half up. */
        fun rideMinutes(from: Int, to: Int): Long = Math.addExact(rideSeconds(from, to), 30L) / 60L

        val isValid: Boolean
            get() = stops.size in 2..MAXIMUM_STOPS &&
                legMetres.size == stops.size - 1 &&
                stops.first().boards &&
                stops.last().boards &&
                stops.zipWithNext().all { (a, b) -> a.cell != b.cell } &&
                legMetres.all { it in 1L..MAXIMUM_LEG_METRES } &&
                (transfer == null || (transfer.stop in 0L until stops.size.toLong() && stops[transfer.stop.toInt()].boards)) &&
                feederTrips in 0L..StationDemand.MAXIMUM_DAILY_TRIPS &&
                feederMinutes in 0L..ServiceLineEngine.MINUTES_PER_DAY &&
                localTrips in 0L..StationDemand.MAXIMUM_DAILY_TRIPS &&
                localMinutes in 0L..ServiceLineEngine.MINUTES_PER_DAY &&
                ridersToday >= 0L &&
                riderThousandths in 0L until 1_000L &&
                days.size <= KEPT_DAYS &&
                days.all { it.riders >= 0L && it.fares >= Money.ZERO && it.cost >= Money.ZERO } &&
                days.zipWithNext().all { (a, b) -> a.day < b.day }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.number(id),
            "kind" to if (kind != Kind.AERIAL) kind.toJson() else null,
            "stops" to MultiRegionJson.array(stops),
            "legMetres" to MultiRegionJson.numbers(legMetres),
            "feederTrips" to if (feederTrips != 0L) MultiRegionJson.number(feederTrips) else null,
            "feederMinutes" to if (feederMinutes != 0L) MultiRegionJson.number(feederMinutes) else null,
            "localTrips" to if (localTrips != 0L) MultiRegionJson.number(localTrips) else null,
            "localMinutes" to if (localMinutes != 0L) MultiRegionJson.number(localMinutes) else null,
            "transfer" to transfer?.toJson(),
            "meetsNear" to meetsNear?.let(WorldCoordPlanPoints::toJson),
            "ridersToday" to if (ridersToday != 0L) MultiRegionJson.number(ridersToday) else null,
            "riderThousandths" to if (riderThousandths != 0L) MultiRegionJson.number(riderThousandths) else null,
            "days" to if (days.isEmpty()) null else MultiRegionJson.array(days),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): Cableway {
                val members = MultiRegionJsonObject(json)
                val id = members.long("id")
                val kind = members.optional("kind")?.let(Kind::fromJson) ?: Kind.AERIAL
                val stops = members.list("stops", CablewayStop::fromJson)
                if (stops.size > MAXIMUM_STOPS) {
                    throw MultiRegionDecodingException("A cableway has at most $MAXIMUM_STOPS stops.")
                }
                val legMetres = members.longs("legMetres")
                val feederTrips = members.optional("feederTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val feederMinutes = members.optional("feederMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val localTrips = members.optional("localTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val localMinutes = members.optional("localMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val transfer = members.optional("transfer")?.let(BusRouteEngine.BusTransfer::fromJson)
                val meetsNear = members.optional("meetsNear")?.let(WorldCoordPlanPoints::fromJson)
                val ridersToday = members.optional("ridersToday")?.let(MultiRegionJson::asLong) ?: 0L
                val riderThousandths = members.optional("riderThousandths")?.let(MultiRegionJson::asLong) ?: 0L
                val days = members.optional("days")?.let { MultiRegionJson.list(it) { item -> CablewayDay.fromJson(item, scale) } }.orEmpty()
                val cableway = Cableway(
                    id = id,
                    kind = kind,
                    stops = stops,
                    legMetres = legMetres,
                    feederTrips = feederTrips,
                    feederMinutes = feederMinutes,
                    localTrips = localTrips,
                    localMinutes = localMinutes,
                    transfer = transfer,
                    meetsNear = meetsNear,
                    ridersToday = ridersToday,
                    riderThousandths = riderThousandths,
                    days = days,
                )
                if (!cableway.isValid) {
                    throw MultiRegionDecodingException(
                        "A cableway has 2 to $MAXIMUM_STOPS stops, boarding at both ends, a span of 1 to $MAXIMUM_LEG_METRES m between each two.",
                    )
                }
                return cableway
            }

            fun fromJson(text: String, scale: Long = MoneyEngine.DECODING_SCALE): Cableway =
                fromJson(MultiRegionJson.parse(text), scale)
        }
    }

    /** Part of `GameWorld` read and transformed by [CablewayEngine]. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val now: GameTime = GameTime.ZERO,
        val land: CityLand = CityLand(),
        val landDemand: Boolean = true,
        val stations: List<BusRouteEngine.StationSnapshot> = emptyList(),
        val passengers: List<BusRouteEngine.PassengerDemandSnapshot> = emptyList(),
        val cableways: List<Cableway> = emptyList(),
        val nextCablewayID: Long = 1L,
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val accounts: CompanyAccounts = CompanyAccounts(),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        val modeShift: ModeShift? = null,
        val disruptions: HolidayDisruptions? = null,
        val geoAnchor: GeoAnchor? = null,
        val geoAnchorBounds: CatalogWorldBounds? = null,
        val tourism: Tourism? = null,
    ) {
        val drawsDemandFromLand: Boolean get() = landDemand && accounts.mode == EconomyMode.MANAGEMENT
        val landStations: List<BusRouteEngine.StationSnapshot> get() = stations.filterNot { it.isClosed }

        internal fun weatherWorld(): WeatherEngine.World = WeatherEngine.World(
            disruptions = disruptions,
            bounds = bounds,
            geoAnchor = geoAnchor,
            geoAnchorBounds = geoAnchorBounds,
            now = now,
        )
    }

    /** Result of [createCableway]. */
    data class Created(
        val world: World,
        val cableway: Cableway,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of [removeCableway]. */
    data class Removed(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of [refreshCablewayFeeders]. */
    data class Refreshed(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
    )

    /** Result of [countFeederRides] across cableways, buses and ferries. */
    data class FeederRidesCounted(
        val cableways: List<Cableway>,
        val busRoutes: List<BusRouteEngine.BusRoute>,
        val ferryRoutes: List<FerryEngine.FerryRoute>,
    )

    // region Static formulas

    /** Gondola operating hours on game day [day] (`Cableway.operatingHours(onDay:)`). */
    fun operatingHours(day: Long): Long = if (StationDemandEngine.isWeekend(day)) 13L else 12L

    /** Gondola daily capacity on game day [day], both ways (`Cableway.dailyCapacity(onDay:)`). */
    fun dailyCapacity(day: Long): Long = Math.multiplyExact(Math.multiplyExact(HOURLY_CAPACITY, operatingHours(day)), 2L)

    /** Construction cost of [stops] with [metres] of rope (`Cableway.price(of:metres:)`). */
    fun price(stops: List<CablewayStop>, metres: Long): Money {
        val stations = stops.fold(0L) { sum, stop ->
            Math.addExact(sum, if (stop.boards) STATION_PRICE.amount else ANGLE_STATION_PRICE.amount)
        }
        return Money(Math.addExact(stations, Math.multiplyExact(metres, PRICE_PER_METRE.amount)))
    }

    // endregion

    // region Commands

    /** Builds a cableway through [stops] (`GameWorld.createCableway`). */
    fun createCableway(
        world: World,
        stops: List<CablewayStop>,
        legMetres: List<Long>? = null,
        meetsNear: CatalogPlanPoint? = null,
        kind: Kind = Kind.AERIAL,
    ): GameErrorOutcome<Created> {
        val (id, next) = when (val alloc = allocateID(world.nextCablewayID)) {
            is GameErrorOutcome.Refused -> return alloc
            is GameErrorOutcome.Done -> alloc.value
        }
        val legs = when (val built = cablewayLegs(world, stops, legMetres)) {
            is GameErrorOutcome.Refused -> return built
            is GameErrorOutcome.Done -> built.value
        }
        var cableway = Cableway(id = id, kind = kind, stops = stops, legMetres = legs)
        if (!cableway.isValid) return GameErrorOutcome.Refused(GameError.InvalidCableway)
        if (meetsNear != null) {
            val reach = Math.multiplyExact(NAMED_TRANSFER_REACH, NAMED_TRANSFER_REACH)
            val reachable = stops.any { stop ->
                stop.boards && BusRouteEngine.squaredDistance(BusRouteEngine.middle(stop.cell), meetsNear) <= reach
            }
            if (!reachable) return GameErrorOutcome.Refused(GameError.InvalidCableway)
            cableway = cableway.copy(meetsNear = meetsNear)
        }
        val afterSpend = when (val spent = spendOnCableways(world, price(stops, cableway.metres))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val appended = afterSpend.copy(
            cableways = afterSpend.cableways + cableway,
            nextCablewayID = next,
        )
        val refreshed = refreshCablewayFeeders(appended)
        return GameErrorOutcome.Done(
            Created(
                world = refreshed.world,
                cableway = refreshed.world.cableways.last(),
                addedShares = refreshed.addedShares,
                takenCells = refreshed.takenCells,
                invalidatesPassengerPlan = true,
            ),
        )
    }

    /** Takes cableway [id] down for nothing (`GameWorld.removeCableway`). */
    fun removeCableway(world: World, id: Long): GameErrorOutcome<Removed> {
        val index = cablewayIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownCableway(id))
        val nextCableways = world.cableways.toMutableList().apply { removeAt(index) }
        val refreshed = refreshCablewayFeeders(world.copy(cableways = nextCableways))
        return GameErrorOutcome.Done(
            Removed(
                world = refreshed.world,
                addedShares = refreshed.addedShares,
                takenCells = refreshed.takenCells,
                invalidatesPassengerPlan = true,
            ),
        )
    }

    // endregion

    // region Queries

    /** Cableway [id], or `null` (`GameWorld.cableway(id:)`). */
    fun cableway(world: World, id: Long): Cableway? = world.cableways.firstOrNull { it.id == id }

    /** Whether cableway [id] runs on game day [day] (`GameWorld.cablewayIsOpen(_:onDay:)`). */
    fun cablewayIsOpen(world: World, id: Long, day: Long): Boolean {
        val cw = cableway(world, id) ?: return false
        if (cw.kind.restsOnMonday && StationDemandEngine.weekday(day) == 1 && HolidaysEngine.holiday(world.disruptions, day) == null) {
            return false
        }
        val first = BusRouteEngine.middle(cw.stops[0].cell)
        if (cw.kind.stopsInThunderstorms &&
            WeatherEngine.weather(world.weatherWorld(), day, first) == WeatherEngine.Weather.THUNDERSTORM
        ) {
            return false
        }
        return !WeatherEngine.typhoons(world.disruptions, world.bounds, day).any { it.isActive(day) && it.covers(first) }
    }

    /** Weather of game day [day] at cableway [id]'s first stop, or the map's for none (`GameWorld.weather(onDay:atCableway:)`). */
    fun weatherAtCableway(world: World, day: Long, id: Long): WeatherEngine.Weather {
        val cw = cableway(world, id)
        val weatherWorld = world.weatherWorld()
        return if (cw == null) {
            WeatherEngine.weather(weatherWorld, day)
        } else {
            WeatherEngine.weather(weatherWorld, day, BusRouteEngine.middle(cw.stops[0].cell))
        }
    }

    /** Cableways bringing [origin]'s trips (`GameWorld.cablewayFeeders(of:)`). */
    fun cablewayFeeders(world: World, origin: Long): List<BusRouteEngine.FeederSummary> =
        world.cableways.mapNotNull { cw ->
            if (cw.transfer?.station == origin && cw.feederTrips > 0L) {
                BusRouteEngine.FeederSummary(cw.feederTrips, cw.feederMinutes)
            } else {
                null
            }
        }

    // endregion

    // region Feeders, transfers, local trips, sightseers & settlement

    /** Computes each cableway's land share, taken cells, transfers and local trips (`GameWorld.refreshCablewayFeeders()`). */
    fun refreshCablewayFeeders(world: World): Refreshed {
        if (world.cableways.isEmpty()) return Refreshed(world, emptyMap(), emptySet())
        val fed = world.landStations
        val withTransfers = refreshCablewayTransfers(world, fed)
        val cableways = withTransfers.cableways
        val added = LinkedHashMap<Long, LandDemShare>()
        val taken = LinkedHashSet<Int>()
        val feederTrips = LongArray(cableways.size)
        val feederMinutes = LongArray(cableways.size)
        val stopLand = Array<Array<BusRouteEngine.StopLand>>(cableways.size) { emptyArray() }
        if (withTransfers.drawsDemandFromLand) {
            val walkable = HashSet<Int>()
            for (station in fed) {
                withTransfers.land.forEachCell(CityLand.CATCHMENT_RADIUS, station.location) { index, _ -> walkable.add(index) }
            }
            val nearest = HashMap<Int, BusRouteEngine.NearestStop>()
            for (position in cableways.indices) {
                val cw = cableways[position]
                for (stop in cw.stops.indices) {
                    val point = cw.stops[stop]
                    if (!point.boards) continue
                    withTransfers.land.forEachCell(BusRouteEngine.STOP_REACH, BusRouteEngine.middle(point.cell)) { index, squared ->
                        if (index in walkable) return@forEachCell
                        val candidate = BusRouteEngine.NearestStop(squared, position, stop)
                        val prev = nearest[index]
                        if (prev == null || candidate < prev) nearest[index] = candidate
                    }
                }
            }
            val shares = Array(cableways.size) { LandDemShare() }
            val weighted = LongArray(cableways.size)
            for (position in cableways.indices) {
                stopLand[position] = Array(cableways[position].stops.size) { BusRouteEngine.StopLand() }
            }
            val byStationId = withTransfers.stations.associateBy { it.id }
            for (index in nearest.keys.sorted()) {
                val chosen = nearest.getValue(index)
                val cell = withTransfers.land.cells[index]
                val people = Math.addExact(cell.residents, cell.jobs)
                if (people <= 0L) continue
                taken.add(index)
                val cw = cableways[chosen.route]
                val walk = BusRouteEngine.walkMinutes(FixedPoint.roundedSquareRoot(chosen.squared))
                val cur = stopLand[chosen.route][chosen.stop]
                stopLand[chosen.route][chosen.stop] = BusRouteEngine.StopLand(
                    share = cur.share.adding(cell.residents, cell.jobs, cell.use),
                    walked = Math.addExact(cur.walked, Math.multiplyExact(people, walk)),
                )
                val transfer = cw.transfer ?: continue
                val met = byStationId[transfer.station] ?: continue
                val at = cw.stops[transfer.stop.toInt()].cell
                val ride = Math.addExact(
                    cw.rideMinutes(from = chosen.stop, to = transfer.stop.toInt()),
                    BusRouteEngine.walkMinutes(
                        FixedPoint.roundedSquareRoot(BusRouteEngine.squaredDistance(BusRouteEngine.middle(at), met.location)),
                    ),
                )
                val minutes = minOf(
                    ServiceLineEngine.MINUTES_PER_DAY,
                    Math.addExact(Math.addExact(walk, WAIT_MINUTES), ride),
                )
                shares[chosen.route] = shares[chosen.route].adding(cell.residents, cell.jobs, cell.use)
                weighted[chosen.route] = Math.addExact(weighted[chosen.route], Math.multiplyExact(people, minutes))
            }
            for (position in cableways.indices) {
                val people = shares[position].people
                val scaled = BusRouteEngine.scaleShare(shares[position], RIDER_SHARE_NUMERATOR, RIDER_SHARE_DENOMINATOR)
                val trips = scaled.demand?.dailyTrips
                val feeds = cableways[position].transfer?.station
                if (people <= 0L || trips == null || feeds == null) continue
                feederTrips[position] = trips
                feederMinutes[position] = Math.addExact(Math.multiplyExact(weighted[position], 2L), people) / Math.multiplyExact(2L, people)
                added[feeds] = (added[feeds] ?: LandDemShare()) + scaled
            }
        }
        val withFeeders = withTransfers.copy(
            cableways = cableways.mapIndexed { position, cw ->
                cw.copy(feederTrips = feederTrips[position], feederMinutes = feederMinutes[position])
            },
        )
        val finalWorld = refreshCablewayTrips(withFeeders, stopLand.map { it.asList() })
        return Refreshed(finalWorld, added, taken)
    }

    /** Updates each cableway's transfer station (`GameWorld.refreshCablewayTransfers(among:)`). */
    fun refreshCablewayTransfers(world: World, stations: List<BusRouteEngine.StationSnapshot>): World {
        val reach = Math.multiplyExact(BusRouteEngine.STOP_REACH, BusRouteEngine.STOP_REACH)
        val updated = world.cableways.map { cw ->
            val near = cw.meetsNear
            if (near != null) {
                cw.copy(transfer = namedTransfer(cw, near, stations))
            } else {
                var best: BusRouteEngine.NearestTransfer? = null
                for (stop in cw.stops.indices) {
                    val point = cw.stops[stop]
                    if (!point.boards) continue
                    val middle = BusRouteEngine.middle(point.cell)
                    for (station in stations) {
                        if (station.isDepot) continue
                        val squared = BusRouteEngine.squaredDistance(middle, station.location)
                        if (squared > reach) continue
                        val candidate = BusRouteEngine.NearestTransfer(squared, station.id, stop)
                        if (best == null || candidate < best) best = candidate
                    }
                }
                cw.copy(transfer = best?.let { BusRouteEngine.BusTransfer(station = it.station, stop = it.stop.toLong()) })
            }
        }
        return world.copy(cableways = updated)
    }

    /** Station [cableway] meets when given a named station point [near] (`GameWorld.namedTransfer(of:near:among:)`). */
    fun namedTransfer(
        cableway: Cableway,
        near: CatalogPlanPoint,
        stations: List<BusRouteEngine.StationSnapshot>,
    ): BusRouteEngine.BusTransfer? {
        val reach = Math.multiplyExact(NAMED_TRANSFER_REACH, NAMED_TRANSFER_REACH)
        val boarding = cableway.stops.indices.filter { cableway.stops[it].boards }
        var bestSquared = 0L
        var bestStation = 0L
        var bestStop = 0
        var hasBest = false
        for (station in stations) {
            if (station.isDepot) continue
            var nearestStopSquared = 0L
            var nearestStopIndex = -1
            for (stopIdx in boarding) {
                val sq = BusRouteEngine.squaredDistance(BusRouteEngine.middle(cableway.stops[stopIdx].cell), station.location)
                if (sq > reach) continue
                if (nearestStopIndex < 0 || sq < nearestStopSquared || (sq == nearestStopSquared && stopIdx < nearestStopIndex)) {
                    nearestStopSquared = sq
                    nearestStopIndex = stopIdx
                }
            }
            if (nearestStopIndex < 0) continue
            val nearSquared = BusRouteEngine.squaredDistance(near, station.location)
            if (!hasBest || nearSquared < bestSquared || (nearSquared == bestSquared && station.id < bestStation)) {
                bestSquared = nearSquared
                bestStation = station.id
                bestStop = nearestStopIndex
                hasBest = true
            }
        }
        return if (hasBest) BusRouteEngine.BusTransfer(station = bestStation, stop = bestStop.toLong()) else null
    }

    /** Computes trips between each cableway's stops (`GameWorld.refreshCablewayTrips(_:)`). */
    fun refreshCablewayTrips(world: World, stopLand: List<List<BusRouteEngine.StopLand>>): World {
        val updated = world.cableways.mapIndexed { position, cw ->
            val reached = stopLand.getOrNull(position).orEmpty()
            if (reached.isEmpty()) {
                cw.copy(localTrips = 0L, localMinutes = 0L)
            } else {
                val result = BusRouteEngine.computeLocalTrips(
                    reached = reached,
                    stopCells = cw.stops.map { it.cell },
                    shareNumerator = LOCAL_SHARE_NUMERATOR,
                    shareDenominator = LOCAL_SHARE_DENOMINATOR,
                    waitMinutes = WAIT_MINUTES,
                    modeShift = world.modeShift,
                    rideMinutes = { from, to -> cw.rideMinutes(from, to) },
                )
                cw.copy(localTrips = result.first, localMinutes = result.second)
            }
        }
        return world.copy(cableways = updated)
    }

    /** Counts riders brought to or from [station] by cableways (`GameWorld.countCablewayRiders(_:at:)`). */
    fun countCablewayRiders(world: World, boarded: Long, station: Long): World {
        if (boarded <= 0L || world.accounts.mode != EconomyMode.MANAGEMENT || world.cableways.isEmpty()) return world
        val trips = world.passengers.firstOrNull { it.station == station }?.dailyTrips
        if (trips == null || trips <= 0L) return world
        val updated = world.cableways.map { cw ->
            if (cw.transfer?.station != station || cw.feederTrips <= 0L) {
                cw
            } else {
                val addedThousandths = Math.multiplyExact(
                    Math.multiplyExact(boarded, minOf(trips, cw.feederTrips)),
                    1_000L,
                ) / trips
                val thousandths = Math.addExact(cw.riderThousandths, addedThousandths)
                cw.copy(
                    ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(cw.ridersToday, thousandths / 1_000L)),
                    riderThousandths = thousandths % 1_000L,
                )
            }
        }
        return world.copy(cableways = updated)
    }

    /**
     * Adds tourist feeder rides of the ended day to cableways, bus routes and
     * ferry routes (`GameWorld.countFeederRides(_:)`).
     */
    fun countFeederRides(
        accountsMode: EconomyMode,
        cableways: List<Cableway>,
        busRoutes: List<BusRouteEngine.BusRoute>,
        ferryRoutes: List<FerryEngine.FerryRoute>,
        rides: Map<Feeder, Long>,
    ): FeederRidesCounted {
        if (accountsMode != EconomyMode.MANAGEMENT || rides.isEmpty()) {
            return FeederRidesCounted(cableways, busRoutes, ferryRoutes)
        }
        val nextCableways = cableways.map { cw ->
            val count = rides[Feeder.Cableway(cw.id)]
            if (count != null && count > 0L) {
                cw.copy(ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(cw.ridersToday, count)))
            } else {
                cw
            }
        }
        val nextBuses = busRoutes.map { route ->
            val count = rides[Feeder.Bus(route.id)]
            if (count != null && count > 0L) {
                route.copy(ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(route.ridersToday, count)))
            } else {
                route
            }
        }
        val nextFerries = ferryRoutes.map { route ->
            val count = rides[Feeder.Ferry(route.id)]
            if (count != null && count > 0L) {
                route.copy(ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(route.ridersToday, count)))
            } else {
                route
            }
        }
        return FeederRidesCounted(nextCableways, nextBuses, nextFerries)
    }

    /** Sights assigned to each cableway in order (`GameWorld.cablewaySights()`). */
    fun cablewaySights(world: World): List<List<Attraction>> {
        val sights = Array(world.cableways.size) { ArrayList<Attraction>() }
        val tourism = world.tourism
        if (tourism == null || world.cableways.isEmpty()) return sights.map { it }
        val reach = Math.multiplyExact(SIGHTSEER_REACH, SIGHTSEER_REACH)
        for (attraction in tourism.attractions) {
            var bestSquared = 0L
            var bestCableway = -1
            for (position in world.cableways.indices) {
                val cw = world.cableways[position]
                for (stop in cw.stops) {
                    if (!stop.boards) continue
                    val squared = BusRouteEngine.squaredDistance(BusRouteEngine.middle(stop.cell), attraction.point)
                    if (squared > reach) continue
                    if (bestCableway < 0 || squared < bestSquared || (squared == bestSquared && position < bestCableway)) {
                        bestSquared = squared
                        bestCableway = position
                    }
                }
            }
            if (bestCableway >= 0) sights[bestCableway].add(attraction)
        }
        return sights.map { it }
    }

    /** Sights whose visitors ride cableway [id] (`GameWorld.sights(ofCableway:)`). */
    fun sightsOfCableway(world: World, id: Long): List<Attraction> {
        val position = world.cableways.indexOfFirst { it.id == id }
        if (position < 0) return emptyList()
        return cablewaySights(world)[position]
    }

    /** Sightseer rides on cableway [id] on game day [day] (`GameWorld.cablewaySightseerRides(_:onDay:)`). */
    fun cablewaySightseerRides(
        world: World,
        id: Long,
        day: Long,
        visitorsExpected: (Attraction, Long) -> Long,
    ): Long {
        val position = world.cableways.indexOfFirst { it.id == id }
        if (position < 0) return 0L
        return sightseerRides(world, world.cableways[position], cablewaySights(world)[position], day, visitorsExpected)
    }

    /** Adds sightseer rides of [day] to each cableway's `ridersToday` (`GameWorld.countCablewaySightseers(onDay:)`). */
    fun countCablewaySightseers(
        world: World,
        day: Long,
        visitorsExpected: (Attraction, Long) -> Long,
    ): World {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.cableways.isEmpty() || world.tourism == null) return world
        val sights = cablewaySights(world)
        val updated = world.cableways.mapIndexed { index, cw ->
            val rides = sightseerRides(world, cw, sights[index], day, visitorsExpected)
            if (rides > 0L) {
                cw.copy(ridersToday = minOf(OperationsEngine.MAXIMUM_HOURLY, Math.addExact(cw.ridersToday, rides)))
            } else {
                cw
            }
        }
        return world.copy(cableways = updated)
    }

    /** Settles day [day] for all cableways (`GameWorld.settleCableways(day:time:)`). */
    fun settleCableways(world: World, day: Long, time: GameTime): World {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.cableways.isEmpty()) return world
        var fares = Money.ZERO
        var cost = Money.ZERO
        val updatedCableways = world.cableways.map { cw ->
            val open = cablewayIsOpen(world, cw.id, day)
            val riders = if (open) {
                minOf(cw.dailyCapacity(day), Math.addExact(cw.ridersToday, cw.localTrips))
            } else {
                0L
            }
            val dayFares = world.ruleModifiers.revenue(Money(Math.multiplyExact(riders, FARE.amount)))
            val dayCost = world.ruleModifiers.otherCost(cw.dailyCost)
            fares += dayFares
            cost += dayCost
            val nextDays = (cw.days + CablewayDay(
                day = day,
                riders = riders,
                fares = dayFares,
                cost = dayCost,
                closed = !open,
            )).let { list -> if (list.size > KEPT_DAYS) list.drop(1) else list }
            cw.copy(days = nextDays, ridersToday = 0L)
        }
        val afterCableways = world.copy(cableways = updatedCableways)
        if (fares <= Money.ZERO && cost <= Money.ZERO) return afterCableways
        val entry = LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_CABLEWAYS,
            time = time,
            amount = fares - cost,
            breakdown = listOf(
                LedgerLine(item = LedgerItem.CABLEWAY_FARES, amount = fares),
                LedgerLine(item = LedgerItem.CABLEWAY_RUNNING, amount = Money.ZERO - cost),
            ),
        )
        return afterCableways.copy(
            economy = afterCableways.economy.settled(entry.amount),
            accounts = afterCableways.accounts.recording(entry, day = day),
        )
    }

    /** Save/world invariant check (`GameWorld.cablewaysProblem()`). */
    fun cablewaysProblem(world: World): String? {
        if (world.nextCablewayID < 1L) return "The next cableway's number is 1 or more."
        if (world.cableways.isEmpty()) return null
        val ids = world.stations.mapTo(HashSet()) { it.id }
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        val allGood = world.cableways.all { cw ->
            cw.isValid &&
                cw.id in 1L until world.nextCablewayID &&
                (cw.transfer == null || cw.transfer.station in ids) &&
                cw.stops.all { it.cell.row in rows && it.cell.column in columns }
        } && world.cableways.zipWithNext().all { (a, b) -> a.id < b.id }
        if (!allGood) {
            return "Each cableway is well formed, a number handed out, in order, its stops in the world and its transfer a station the world has."
        }
        return null
    }

    // endregion

    // region Internals

    private fun sightseerRides(
        world: World,
        cableway: Cableway,
        sights: List<Attraction>,
        day: Long,
        visitorsExpected: (Attraction, Long) -> Long,
    ): Long {
        if (sights.isEmpty() || !cablewayIsOpen(world, cableway.id, day)) return 0L
        val permille = cableway.sightseerPermille
        var total = 0L
        for (sight in sights) {
            val oneWay = Math.multiplyExact(visitorsExpected(sight, day), permille) / 1_000L
            total = Math.addExact(total, Math.multiplyExact(2L, oneWay))
        }
        return total
    }

    private fun allocateID(next: Long): GameErrorOutcome<Pair<Long, Long>> =
        if (next == Long.MAX_VALUE) {
            GameErrorOutcome.Refused(GameError.IdsExhausted)
        } else {
            GameErrorOutcome.Done(next to (next + 1L))
        }

    private fun cablewayIndex(world: World, id: Long): Int? {
        val index = world.cableways.indexOfFirst { it.id == id }
        return if (index >= 0) index else null
    }

    private fun cablewayLegs(
        world: World,
        stops: List<CablewayStop>,
        given: List<Long>?,
    ): GameErrorOutcome<List<Long>> {
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        if (stops.size !in 2..MAXIMUM_STOPS || !stops.all { it.cell.row in rows && it.cell.column in columns }) {
            return GameErrorOutcome.Refused(GameError.InvalidCableway)
        }
        if (given != null) {
            if (given.size != stops.size - 1) return GameErrorOutcome.Refused(GameError.InvalidCableway)
            return GameErrorOutcome.Done(given)
        }
        val legs = stops.zipWithNext { a, b ->
            val units = FixedPoint.roundedSquareRoot(
                BusRouteEngine.squaredDistance(BusRouteEngine.middle(a.cell), BusRouteEngine.middle(b.cell)),
            )
            maxOf(1L, Math.addExact(units, WorldCoordinate.UNITS_PER_METRE / 2L) / WorldCoordinate.UNITS_PER_METRE)
        }
        return GameErrorOutcome.Done(legs)
    }

    private fun dayIndex(time: GameTime): Long = CompanyAccounts.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    private fun spendOnCableways(world: World, plain: Money): GameErrorOutcome<World> {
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
