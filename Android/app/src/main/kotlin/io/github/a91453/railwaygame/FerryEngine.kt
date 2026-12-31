package io.github.a91453.railwaygame

/*
 * Decision 2163 (iOS decisions 585, 587 and 589): company ferry routes — piers
 * beside water, straight crossings, boat fleet and timetable/headway schedules,
 * weekend operating hours, typhoon closure, transfer detection, land feeder
 * catchment excluding cableways, pier-to-pier local trips, midnight settlement,
 * validation and JSON coding. A 1:1 port of GameCore's `Passenger/Ferry.swift`.
 *
 * Everything is nested in [FerryEngine] so the package gains a single top-level
 * symbol. Reuses [BusRouteEngine], [AirRouteEngine], [CityLand],
 * [LandDemShare], [LandBlockPosition], [LandBlockTerrain], [LandBlocksEngine],
 * [StationDemand], [StationDemandEngine], [ServiceLineEngine], [ModeShift],
 * [WeatherEngine], [HolidayDisruptions], [GameEconomy], [CompanyAccounts],
 * [WorldRuleModifiers], [LedgerEntry], [LedgerLine], [LedgerItem],
 * [CatalogWorldBounds], [WorldCoordinate], [FixedPoint], [OperationsEngine],
 * [GameError], [GameErrorOutcome], [GameTime], [Money], [MoneyEngine] and
 * [MultiRegionJson].
 *
 * Pure values, whole numbers only. GameCore stays the sole authority for a
 * running game; nothing in the app reads this yet. Where Swift traps on
 * overflow this throws [ArithmeticException]. Change iOS first: the tests read
 * and lock the Swift source.
 */

/** Pure rules of `Sources/GameCore/Passenger/Ferry.swift`. */
internal object FerryEngine {
    /** Most piers and boats a route has (`FerryRoute.maximumPiers`, `maximumBoats`). */
    const val MAXIMUM_PIERS: Int = 8
    const val MAXIMUM_BOATS: Int = 20

    /** Longest crossing between two piers: 30 km (`FerryRoute.maximumLegMetres`). */
    const val MAXIMUM_LEG_METRES: Long = 30_000L

    /** Boat speed under way: 12 km/h (`FerryRoute.metresPerHour`). */
    const val METRES_PER_HOUR: Long = 12_000L

    /** Docking minutes at each pier called at (`FerryRoute.dockMinutes`). */
    const val DOCK_MINUTES: Long = 2L

    /** Construction prices: NT$300,000 a pier and NT$1,000,000 a boat. */
    val PIER_PRICE: Money = Money(30_000_000L)
    val BOAT_PRICE: Money = Money(100_000_000L)

    /** Single-trip fare: NT$40 (`FerryRoute.fare`). */
    val FARE: Money = Money(4_000L)

    /** Boat operating cost per kilometre: NT$300 (`FerryRoute.costPerKilometre`). */
    val COST_PER_KILOMETRE: Money = Money(30_000L)

    /** Riders a boat holds one way (`FerryRoute.capacity`). */
    const val CAPACITY: Long = 99L

    /** Share of pier land riding to the station: 1/2 (`FerryRoute.riderShare`). */
    const val RIDER_SHARE_NUMERATOR: Long = 1L
    const val RIDER_SHARE_DENOMINATOR: Long = 2L

    /** Share of pier land riding between piers: 1/4 (`FerryRoute.localShare`). */
    const val LOCAL_SHARE_NUMERATOR: Long = 1L
    const val LOCAL_SHARE_DENOMINATOR: Long = 4L

    /** Minute of the day a headway's first boat leaves: 07:00 (`FerryRoute.firstDeparture`). */
    const val FIRST_DEPARTURE: Long = 7L * 60L

    /** Days of takings kept (`FerryRoute.keptDays`). */
    const val KEPT_DAYS: Int = 30

    /** One day of a ferry route's takings (iOS `FerryDay`). */
    data class FerryDay(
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
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): FerryDay {
                val members = MultiRegionJsonObject(json)
                return FerryDay(
                    day = members.long("day"),
                    riders = members.long("riders"),
                    fares = MoneyEngine.required(members, "fares", scale),
                    cost = MoneyEngine.required(members, "cost", scale),
                    closed = members.bool("closed"),
                )
            }
        }
    }

    /** A ferry route (iOS `FerryRoute`). */
    data class FerryRoute(
        val id: Long,
        val piers: List<LandBlockPosition>,
        val legMetres: List<Long>,
        val service: BusRouteEngine.BusService,
        val boats: Long,
        val feederTrips: Long = 0L,
        val feederMinutes: Long = 0L,
        val localTrips: Long = 0L,
        val localMinutes: Long = 0L,
        val transfer: BusRouteEngine.BusTransfer? = null,
        val ridersToday: Long = 0L,
        val riderThousandths: Long = 0L,
        val days: List<FerryDay> = emptyList(),
    ) : MultiRegionEncodable {
        /** Crossing metres from end to end. */
        val metres: Long get() = legMetres.fold(0L, Math::addExact)

        /** Minutes there and back including docking at every pier called at. */
        val roundTripMinutes: Long
            get() {
                val sailing = Math.addExact(
                    Math.multiplyExact(Math.multiplyExact(2L, metres), 60L),
                    Math.subtractExact(METRES_PER_HOUR, 1L),
                ) / METRES_PER_HOUR
                val docking = Math.multiplyExact(Math.multiplyExact(2L, (piers.size - 1).toLong()), DOCK_MINUTES)
                return Math.addExact(sailing, docking)
            }

        /** Minutes between boats; `null` with no boat. */
        val headway: Long?
            get() {
                if (boats <= 0L) return null
                val fewest = Math.addExact(roundTripMinutes, Math.subtractExact(boats, 1L)) / boats
                return maxOf(service.minutesApart, fewest)
            }

        /** Whether a boat leaves on some day of the week (`FerryRoute.sails`, decision 2205). */
        val sails: Boolean get() = (0L until 7L).any { dailyDepartures(it) > 0L }

        /** Departures each way on game day [day]. */
        fun dailyDepartures(day: Long): Long {
            val hw = headway ?: return 0L
            return when (service) {
                is BusRouteEngine.BusService.Every, is BusRouteEngine.BusService.Schedule ->
                    operatingMinutes(day) / hw
                is BusRouteEngine.BusService.Runs ->
                    minOf(service.minutes.size.toLong(), maxOf(1L, ServiceLineEngine.MINUTES_PER_DAY / hw))
            }
        }

        /** Operating cost on game day [day], rounded half up to the cent. */
        fun dailyCost(day: Long): Money {
            val totalMetres = Math.multiplyExact(Math.multiplyExact(dailyDepartures(day), 2L), metres)
            return Money(Math.addExact(Math.multiplyExact(totalMetres, COST_PER_KILOMETRE.amount), 500L) / 1_000L)
        }

        /** Maximum riders carried on game day [day], both ways. */
        fun dailyCapacity(day: Long): Long =
            Math.multiplyExact(Math.multiplyExact(dailyDepartures(day), 2L), CAPACITY)

        /** Minutes on board from pier [from] to pier [to]. */
        fun rideMinutes(from: Int, to: Int): Long {
            val low = minOf(from, to)
            val high = maxOf(from, to)
            var sum = 0L
            for (i in low until high) sum = Math.addExact(sum, legMetres[i])
            val crossing = Math.addExact(Math.multiplyExact(sum, 60L), METRES_PER_HOUR / 2L) / METRES_PER_HOUR
            val docking = Math.multiplyExact(maxOf(0, high - low - 1).toLong(), DOCK_MINUTES)
            return Math.addExact(crossing, docking)
        }

        val isValid: Boolean
            get() = piers.size in 2..MAXIMUM_PIERS &&
                legMetres.size == piers.size - 1 &&
                piers.zipWithNext().all { (a, b) -> a != b } &&
                legMetres.all { it in 1L..MAXIMUM_LEG_METRES } &&
                service.isValid &&
                boats in 0L..MAXIMUM_BOATS.toLong() &&
                (transfer == null || transfer.stop in 0L until piers.size.toLong()) &&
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
            "piers" to JsonValue.Array(
                piers.map { MultiRegionJson.obj("row" to MultiRegionJson.number(it.row), "column" to MultiRegionJson.number(it.column)) },
            ),
            "legMetres" to MultiRegionJson.numbers(legMetres),
            "service" to service.toJson(),
            "boats" to MultiRegionJson.number(boats),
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
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): FerryRoute {
                val members = MultiRegionJsonObject(json)
                val id = members.long("id")
                val piers = members.list("piers") { pierJson ->
                    val pierObj = MultiRegionJsonObject(pierJson)
                    LandBlockPosition(row = pierObj.long("row"), column = pierObj.long("column"))
                }
                if (piers.size > MAXIMUM_PIERS) {
                    throw MultiRegionDecodingException("A ferry route has at most $MAXIMUM_PIERS piers.")
                }
                val legMetres = members.longs("legMetres")
                val service = BusRouteEngine.BusService.fromJson(members.value("service"))
                val boats = members.long("boats")
                val feederTrips = members.optional("feederTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val feederMinutes = members.optional("feederMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val localTrips = members.optional("localTrips")?.let(MultiRegionJson::asLong) ?: 0L
                val localMinutes = members.optional("localMinutes")?.let(MultiRegionJson::asLong) ?: 0L
                val transfer = members.optional("transfer")?.let(BusRouteEngine.BusTransfer::fromJson)
                val ridersToday = members.optional("ridersToday")?.let(MultiRegionJson::asLong) ?: 0L
                val riderThousandths = members.optional("riderThousandths")?.let(MultiRegionJson::asLong) ?: 0L
                val days = members.optional("days")?.let { MultiRegionJson.list(it) { item -> FerryDay.fromJson(item, scale) } }.orEmpty()
                val route = FerryRoute(
                    id = id,
                    piers = piers,
                    legMetres = legMetres,
                    service = service,
                    boats = boats,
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
                        "A ferry route has 2 to $MAXIMUM_PIERS piers, a crossing of 1 to $MAXIMUM_LEG_METRES m between each two, a service and 0 to $MAXIMUM_BOATS boats.",
                    )
                }
                return route
            }

            fun fromJson(text: String, scale: Long = MoneyEngine.DECODING_SCALE): FerryRoute =
                fromJson(MultiRegionJson.parse(text), scale)
        }
    }

    /** Part of `GameWorld` read and transformed by [FerryEngine]. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val now: GameTime = GameTime.ZERO,
        val land: CityLand = CityLand(),
        val landDemand: Boolean = true,
        val terrain: LandBlockTerrain = LandBlockTerrain(),
        val stations: List<BusRouteEngine.StationSnapshot> = emptyList(),
        val passengers: List<BusRouteEngine.PassengerDemandSnapshot> = emptyList(),
        val ferryRoutes: List<FerryRoute> = emptyList(),
        val nextFerryRouteID: Long = 1L,
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val accounts: CompanyAccounts = CompanyAccounts(),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        val modeShift: ModeShift? = null,
        val disruptions: HolidayDisruptions? = null,
    ) {
        val drawsDemandFromLand: Boolean get() = landDemand && accounts.mode == EconomyMode.MANAGEMENT
        val landStations: List<BusRouteEngine.StationSnapshot> get() = stations.filterNot { it.isClosed }
    }

    /** Result of [createFerryRoute]. */
    data class Created(
        val world: World,
        val route: FerryRoute,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of mutating ferry commands. */
    data class Change(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
        val invalidatesPassengerPlan: Boolean,
    )

    /** Result of [refreshFerryFeeders]. */
    data class Refreshed(
        val world: World,
        val addedShares: Map<Long, LandDemShare>,
        val takenCells: Set<Int>,
    )

    // region Static formulas

    /** Minutes a headway's boats sail on game day [day] (`FerryRoute.operatingMinutes(onDay:)`). */
    fun operatingMinutes(day: Long): Long = (if (StationDemandEngine.isWeekend(day)) 13L else 12L) * 60L

    /** Construction cost of [piers] piers and [boats] boats (`FerryRoute.price(piers:boats:)`). */
    fun price(piers: Int, boats: Long): Money = Money(
        Math.addExact(
            Math.multiplyExact(PIER_PRICE.amount, piers.toLong()),
            Math.multiplyExact(BOAT_PRICE.amount, boats),
        ),
    )

    // endregion

    // region Commands

    /** Opens a ferry route through [piers] with [boats] boats (`GameWorld.createFerryRoute`). */
    fun createFerryRoute(
        world: World,
        piers: List<LandBlockPosition>,
        legMetres: List<Long>? = null,
        service: BusRouteEngine.BusService,
        boats: Long,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Created> {
        val (id, next) = when (val alloc = allocateID(world.nextFerryRouteID)) {
            is GameErrorOutcome.Refused -> return alloc
            is GameErrorOutcome.Done -> alloc.value
        }
        val legs = when (val built = ferryLegs(world, piers, legMetres)) {
            is GameErrorOutcome.Refused -> return built
            is GameErrorOutcome.Done -> built.value
        }
        val route = FerryRoute(id = id, piers = piers, legMetres = legs, service = service, boats = boats)
        if (!route.isValid) return GameErrorOutcome.Refused(GameError.InvalidFerryRoute)
        val badPier = piers.firstOrNull { !isPierCell(world, it.row, it.column) }
        if (badPier != null) {
            return GameErrorOutcome.Refused(GameError.PierNotBesideWater(row = badPier.row, column = badPier.column))
        }
        val afterSpend = when (val spent = spendOnFerries(world, price(piers.size, boats))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val appended = afterSpend.copy(
            ferryRoutes = afterSpend.ferryRoutes + route,
            nextFerryRouteID = next,
        )
        val refreshed = refreshFerryFeeders(appended, excluded = excludedCells)
        return GameErrorOutcome.Done(
            Created(
                world = refreshed.world,
                route = refreshed.world.ferryRoutes.last(),
                addedShares = refreshed.addedShares,
                takenCells = refreshed.takenCells,
                invalidatesPassengerPlan = true,
            ),
        )
    }

    /** Changes route [id]'s boat count (`GameWorld.setFerryBoats`). */
    fun setFerryBoats(
        world: World,
        id: Long,
        boats: Long,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = ferryRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownFerryRoute(id))
        if (boats !in 0L..MAXIMUM_BOATS.toLong()) return GameErrorOutcome.Refused(GameError.InvalidFerryRoute)
        val existing = world.ferryRoutes[index]
        if (boats == existing.boats) {
            return GameErrorOutcome.Done(Change(world, emptyMap(), emptySet(), invalidatesPassengerPlan = false))
        }
        val added = maxOf(0L, Math.subtractExact(boats, existing.boats))
        val afterSpend = when (val spent = spendOnFerries(world, Money(Math.multiplyExact(BOAT_PRICE.amount, added)))) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.ferryRoutes.toMutableList()
        nextRoutes[index] = existing.copy(boats = boats)
        val refreshed = refreshFerryFeeders(afterSpend.copy(ferryRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, refreshed.takenCells, invalidatesPassengerPlan = true))
    }

    /** Changes route [id]'s service (`GameWorld.setFerryRuns`). */
    fun setFerryRuns(
        world: World,
        id: Long,
        service: BusRouteEngine.BusService,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = ferryRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownFerryRoute(id))
        if (!service.isValid) return GameErrorOutcome.Refused(GameError.InvalidFerryRoute)
        val existing = world.ferryRoutes[index]
        if (service == existing.service) {
            return GameErrorOutcome.Done(Change(world, emptyMap(), emptySet(), invalidatesPassengerPlan = false))
        }
        val nextRoutes = world.ferryRoutes.toMutableList()
        nextRoutes[index] = existing.copy(service = service)
        val refreshed = refreshFerryFeeders(world.copy(ferryRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, refreshed.takenCells, invalidatesPassengerPlan = true))
    }

    /** Closes route [id] (`GameWorld.removeFerryRoute`). */
    fun removeFerryRoute(
        world: World,
        id: Long,
        excludedCells: Set<Int> = emptySet(),
    ): GameErrorOutcome<Change> {
        val index = ferryRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownFerryRoute(id))
        val nextRoutes = world.ferryRoutes.toMutableList().apply { removeAt(index) }
        val refreshed = refreshFerryFeeders(world.copy(ferryRoutes = nextRoutes), excluded = excludedCells)
        return GameErrorOutcome.Done(Change(refreshed.world, refreshed.addedShares, refreshed.takenCells, invalidatesPassengerPlan = true))
    }

    // endregion

    // region Queries

    /** Route [id], or `null` (`GameWorld.ferryRoute(id:)`). */
    fun ferryRoute(world: World, id: Long): FerryRoute? = world.ferryRoutes.firstOrNull { it.id == id }

    /** Whether a pier can stand on cell ([row], [column]): dry land in bounds with water on one of its 4 sides (`GameWorld.isPierCell`). */
    fun isPierCell(world: World, row: Long, column: Long): Boolean {
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        if (row !in rows || column !in columns || world.terrain.isWater(row, column)) return false
        return (row - 1L in rows && world.terrain.isWater(row - 1L, column)) ||
            (row + 1L in rows && world.terrain.isWater(row + 1L, column)) ||
            (column - 1L in columns && world.terrain.isWater(row, column - 1L)) ||
            (column + 1L in columns && world.terrain.isWater(row, column + 1L))
    }

    /** Whether route [id]'s boats sail on game day [day]: not while a typhoon covers any pier (`GameWorld.ferryRouteIsOpen`). */
    fun ferryRouteIsOpen(world: World, id: Long, day: Long): Boolean {
        val route = ferryRoute(world, id) ?: return false
        val piers = route.piers.map(BusRouteEngine::middle)
        return !WeatherEngine.typhoons(world.disruptions, world.bounds, day).any { typhoon ->
            typhoon.isActive(day) && piers.any { typhoon.covers(it) }
        }
    }

    /** Ferry routes bringing [origin]'s trips (`GameWorld.ferryFeeders(of:)`). */
    fun ferryFeeders(world: World, origin: Long): List<BusRouteEngine.FeederSummary> =
        world.ferryRoutes.mapNotNull { route ->
            if (route.transfer?.station == origin && route.feederTrips > 0L) {
                BusRouteEngine.FeederSummary(route.feederTrips, route.feederMinutes)
            } else {
                null
            }
        }

    // endregion

    // region Feeders, transfers, local trips, ridership & settlement

    /** Computes each sailing ferry route's land share, taken cells, transfers and local trips (`GameWorld.refreshFerryFeeders`). */
    fun refreshFerryFeeders(world: World, excluded: Set<Int> = emptySet()): Refreshed {
        if (world.ferryRoutes.isEmpty()) return Refreshed(world, emptyMap(), emptySet())
        val fed = world.landStations
        val withTransfers = refreshFerryTransfers(world, fed)
        val routes = withTransfers.ferryRoutes
        val added = LinkedHashMap<Long, LandDemShare>()
        val taken = LinkedHashSet<Int>()
        val feederTrips = LongArray(routes.size)
        val feederMinutes = LongArray(routes.size)
        val pierLand = Array<Array<BusRouteEngine.StopLand>>(routes.size) { emptyArray() }
        if (withTransfers.drawsDemandFromLand) {
            val walkable = HashSet<Int>()
            for (station in fed) {
                withTransfers.land.forEachCell(CityLand.CATCHMENT_RADIUS, station.location) { index, _ -> walkable.add(index) }
            }
            val nearest = HashMap<Int, BusRouteEngine.NearestStop>()
            for (position in routes.indices) {
                val route = routes[position]
                if (!route.sails) continue
                for (pier in route.piers.indices) {
                    val cell = route.piers[pier]
                    withTransfers.land.forEachCell(BusRouteEngine.STOP_REACH, BusRouteEngine.middle(cell)) { index, squared ->
                        if (index in walkable || index in excluded) return@forEachCell
                        val candidate = BusRouteEngine.NearestStop(squared, position, pier)
                        val prev = nearest[index]
                        if (prev == null || candidate < prev) nearest[index] = candidate
                    }
                }
            }
            val shares = Array(routes.size) { LandDemShare() }
            val weighted = LongArray(routes.size)
            for (position in routes.indices) {
                pierLand[position] = Array(routes[position].piers.size) { BusRouteEngine.StopLand() }
            }
            val byStationId = withTransfers.stations.associateBy { it.id }
            for (index in nearest.keys.sorted()) {
                val chosen = nearest.getValue(index)
                val cell = withTransfers.land.cells[index]
                val people = Math.addExact(cell.residents, cell.jobs)
                if (people <= 0L) continue
                taken.add(index)
                val route = routes[chosen.route]
                val walk = BusRouteEngine.walkMinutes(FixedPoint.roundedSquareRoot(chosen.squared))
                val cur = pierLand[chosen.route][chosen.stop]
                pierLand[chosen.route][chosen.stop] = BusRouteEngine.StopLand(
                    share = cur.share.adding(cell.residents, cell.jobs, cell.use),
                    walked = Math.addExact(cur.walked, Math.multiplyExact(people, walk)),
                )
                val transfer = route.transfer ?: continue
                val met = byStationId[transfer.station] ?: continue
                val hw = route.headway ?: continue
                val at = route.piers[transfer.stop.toInt()]
                val ride = Math.addExact(
                    route.rideMinutes(from = chosen.stop, to = transfer.stop.toInt()),
                    BusRouteEngine.walkMinutes(
                        FixedPoint.roundedSquareRoot(BusRouteEngine.squaredDistance(BusRouteEngine.middle(at), met.location)),
                    ),
                )
                val wait = Math.addExact(hw, 1L) / 2L
                val minutes = minOf(ServiceLineEngine.MINUTES_PER_DAY, Math.addExact(Math.addExact(walk, wait), ride))
                shares[chosen.route] = shares[chosen.route].adding(cell.residents, cell.jobs, cell.use)
                weighted[chosen.route] = Math.addExact(weighted[chosen.route], Math.multiplyExact(people, minutes))
            }
            for (position in routes.indices) {
                val people = shares[position].people
                val scaled = BusRouteEngine.scaleShare(shares[position], RIDER_SHARE_NUMERATOR, RIDER_SHARE_DENOMINATOR)
                val trips = scaled.demand?.dailyTrips
                val feeds = routes[position].transfer?.station
                if (people <= 0L || trips == null || feeds == null) continue
                feederTrips[position] = trips
                feederMinutes[position] = Math.addExact(Math.multiplyExact(weighted[position], 2L), people) / Math.multiplyExact(2L, people)
                added[feeds] = (added[feeds] ?: LandDemShare()) + scaled
            }
        }
        val withFeeders = withTransfers.copy(
            ferryRoutes = routes.mapIndexed { position, route ->
                route.copy(feederTrips = feederTrips[position], feederMinutes = feederMinutes[position])
            },
        )
        val finalWorld = refreshFerryTrips(withFeeders, pierLand.map { it.asList() })
        return Refreshed(finalWorld, added, taken)
    }

    /** Updates each ferry route's transfer station (`GameWorld.refreshFerryTransfers(among:)`). */
    fun refreshFerryTransfers(world: World, stations: List<BusRouteEngine.StationSnapshot>): World {
        val reach = Math.multiplyExact(BusRouteEngine.STOP_REACH, BusRouteEngine.STOP_REACH)
        val updated = world.ferryRoutes.map { route ->
            var best: BusRouteEngine.NearestTransfer? = null
            for (pier in route.piers.indices) {
                val middle = BusRouteEngine.middle(route.piers[pier])
                for (station in stations) {
                    if (station.isDepot) continue
                    val squared = BusRouteEngine.squaredDistance(middle, station.location)
                    if (squared > reach) continue
                    val candidate = BusRouteEngine.NearestTransfer(squared, station.id, pier)
                    if (best == null || candidate < best) best = candidate
                }
            }
            route.copy(transfer = best?.let { BusRouteEngine.BusTransfer(station = it.station, stop = it.stop.toLong()) })
        }
        return world.copy(ferryRoutes = updated)
    }

    /** Computes trips between each sailing ferry route's piers (`GameWorld.refreshFerryTrips(_:)`). */
    fun refreshFerryTrips(world: World, pierLand: List<List<BusRouteEngine.StopLand>>): World {
        val updated = world.ferryRoutes.mapIndexed { position, route ->
            val reached = pierLand.getOrNull(position).orEmpty()
            val hw = route.headway
            if (reached.isEmpty() || hw == null) {
                route.copy(localTrips = 0L, localMinutes = 0L)
            } else {
                val result = BusRouteEngine.computeLocalTrips(
                    reached = reached,
                    stopCells = route.piers,
                    shareNumerator = LOCAL_SHARE_NUMERATOR,
                    shareDenominator = LOCAL_SHARE_DENOMINATOR,
                    waitMinutes = Math.addExact(hw, 1L) / 2L,
                    modeShift = world.modeShift,
                    rideMinutes = { from, to -> route.rideMinutes(from, to) },
                )
                route.copy(localTrips = result.first, localMinutes = result.second)
            }
        }
        return world.copy(ferryRoutes = updated)
    }

    /** Counts riders brought to or from [station] by ferry routes (`GameWorld.countFerryRiders(_:at:)`). */
    fun countFerryRiders(world: World, boarded: Long, station: Long): World {
        if (boarded <= 0L || world.accounts.mode != EconomyMode.MANAGEMENT || world.ferryRoutes.isEmpty()) return world
        val trips = world.passengers.firstOrNull { it.station == station }?.dailyTrips
        if (trips == null || trips <= 0L) return world
        val updated = world.ferryRoutes.map { route ->
            if (route.transfer?.station != station || route.feederTrips <= 0L) {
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
        return world.copy(ferryRoutes = updated)
    }

    /** Settles day [day] for all ferry routes (`GameWorld.settleFerries(day:time:)`). */
    fun settleFerries(world: World, day: Long, time: GameTime): World {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.ferryRoutes.isEmpty()) return world
        var fares = Money.ZERO
        var cost = Money.ZERO
        val updatedRoutes = world.ferryRoutes.map { route ->
            val open = ferryRouteIsOpen(world, route.id, day)
            val riders = if (open) {
                minOf(route.dailyCapacity(day), Math.addExact(route.ridersToday, route.localTrips))
            } else {
                0L
            }
            val dayFares = world.ruleModifiers.revenue(Money(Math.multiplyExact(riders, FARE.amount)))
            val dayCost = world.ruleModifiers.otherCost(route.dailyCost(day))
            fares += dayFares
            cost += dayCost
            val nextDays = (route.days + FerryDay(
                day = day,
                riders = riders,
                fares = dayFares,
                cost = dayCost,
                closed = !open,
            )).let { list -> if (list.size > KEPT_DAYS) list.drop(1) else list }
            route.copy(days = nextDays, ridersToday = 0L)
        }
        val afterRoutes = world.copy(ferryRoutes = updatedRoutes)
        if (fares <= Money.ZERO && cost <= Money.ZERO) return afterRoutes
        val entry = LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_FERRIES,
            time = time,
            amount = fares - cost,
            breakdown = listOf(
                LedgerLine(item = LedgerItem.FERRY_FARES, amount = fares),
                LedgerLine(item = LedgerItem.FERRY_RUNNING, amount = Money.ZERO - cost),
            ),
        )
        return afterRoutes.copy(
            economy = afterRoutes.economy.settled(entry.amount),
            accounts = afterRoutes.accounts.recording(entry, day = day),
        )
    }

    /** Save/world invariant check (`GameWorld.ferryRoutesProblem()`). */
    fun ferryRoutesProblem(world: World): String? {
        if (world.nextFerryRouteID < 1L) return "The next ferry route's number is 1 or more."
        if (world.ferryRoutes.isEmpty()) return null
        val ids = world.stations.mapTo(HashSet()) { it.id }
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        val allGood = world.ferryRoutes.all { route ->
            route.isValid &&
                route.id in 1L until world.nextFerryRouteID &&
                (route.transfer == null || route.transfer.station in ids) &&
                route.piers.all { it.row in rows && it.column in columns }
        } && world.ferryRoutes.zipWithNext().all { (a, b) -> a.id < b.id }
        if (!allGood) {
            return "Each ferry route is well formed, a number handed out, in order, its piers in the world and its transfer a station the world has."
        }
        return null
    }

    // endregion

    // region Internals

    private fun allocateID(next: Long): GameErrorOutcome<Pair<Long, Long>> =
        if (next == Long.MAX_VALUE) {
            GameErrorOutcome.Refused(GameError.IdsExhausted)
        } else {
            GameErrorOutcome.Done(next to (next + 1L))
        }

    private fun ferryRouteIndex(world: World, id: Long): Int? {
        val index = world.ferryRoutes.indexOfFirst { it.id == id }
        return if (index >= 0) index else null
    }

    private fun ferryLegs(
        world: World,
        piers: List<LandBlockPosition>,
        given: List<Long>?,
    ): GameErrorOutcome<List<Long>> {
        val rows = 0L until LandBlocksEngine.rows(world.bounds)
        val columns = 0L until LandBlocksEngine.columns(world.bounds)
        if (piers.size !in 2..MAXIMUM_PIERS || !piers.all { it.row in rows && it.column in columns }) {
            return GameErrorOutcome.Refused(GameError.InvalidFerryRoute)
        }
        if (given != null) {
            if (given.size != piers.size - 1) return GameErrorOutcome.Refused(GameError.InvalidFerryRoute)
            return GameErrorOutcome.Done(given)
        }
        val legs = piers.zipWithNext { a, b ->
            val units = FixedPoint.roundedSquareRoot(
                BusRouteEngine.squaredDistance(BusRouteEngine.middle(a), BusRouteEngine.middle(b)),
            )
            maxOf(1L, Math.addExact(units, WorldCoordinate.UNITS_PER_METRE / 2L) / WorldCoordinate.UNITS_PER_METRE)
        }
        return GameErrorOutcome.Done(legs)
    }

    private fun dayIndex(time: GameTime): Long = CompanyAccounts.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    private fun spendOnFerries(world: World, plain: Money): GameErrorOutcome<World> {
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
