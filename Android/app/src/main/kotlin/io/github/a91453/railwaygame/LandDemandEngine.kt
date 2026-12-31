package io.github.a91453.railwaygame

/*
 * Decision 2161 (iOS decisions 73, 75, 77, 91, 94, 98, 129, 139, 146, 157, 319,
 * 361, 728 and 1090): a managed company's stations draw their ridership from
 * the land round them, and the land round well-served stations grows and
 * spreads. A 1:1 port of GameCore's `City/LandDemand.swift`.
 *
 * Pure values and whole numbers: what Swift does to a `GameWorld` in place,
 * [LandDemandEngine] answers as a new [LandDemWorld]. GameCore stays the one
 * authority for a world, and nothing in the app reads this yet. What the Swift
 * file asks of others is given by the caller: the riders buses, ferries,
 * cableways, the outside and high-speed lines bring ([LandDemFeeders]), and what
 * the company's buildings do to the land round them ([LandDemCompany]). Where
 * Swift traps on overflow this throws an [ArithmeticException]. Change iOS
 * first: the tests read the Swift source.
 */

/** The rules of demand from land (iOS `LandDemand`), and those of `Freight` its growth uses. */
internal object LandDemRules {
    /** Trips a day for every 100 residents and jobs of a station's share. */
    const val TRIPS_PER_HUNDRED: Long = 40L

    /** The residents of a cell a growing station builds. */
    const val NEW_CELL_RESIDENTS: Long = 4L

    /** How many residents, and jobs, growth fills a cell to without the city's buildings. */
    const val GROWN_RESIDENTS: Long = 400L
    const val GROWN_JOBS: Long = 1_200L

    /** How many buildings a growing station raises a night, at most. */
    const val UPGRADES_PER_STATION: Int = 2

    /** The share of its trips a station must have served the day before to raise buildings, in thousandths. */
    const val UPGRADE_SERVICE: Long = 800L

    /** The stations its passengers must have reached the day before. */
    const val UPGRADE_REACHED: Long = 1L

    /** How full a city building must be to be raised, in thousandths of its table's main count. */
    const val UPGRADE_FULLNESS: Long = 900L

    /** The station front's radius: 256 m, and how many times its rate a growing station's front grows at. */
    const val STATION_FRONT_RADIUS: Long = 16_384L
    const val STATION_FRONT_GROWTH: Long = 3L

    /** What homes near a school, and near a hospital, take more of the new residents, in tenths of their share. */
    const val SCHOOL_GROWTH_TENTHS: Long = 9L
    const val HOSPITAL_GROWTH_TENTHS: Long = 5L

    /** The floor a ton of building materials builds, in m² (iOS `Freight.floorPerTon`). */
    const val FLOOR_PER_TON: Long = 200L

    /** How many times slower a station short of materials grows that night. */
    const val SHORT_GROWTH_DIVISOR: Long = 4L

    /** The tons brought by train that speed a station's growth, and by how much, in hundredths. */
    const val AMPLE_MATERIALS_THRESHOLD: Long = 500L
    const val AMPLE_GROWTH_BONUS_PERCENT: Long = 25L

    /** The most tons a total may count. */
    const val MAXIMUM_TONS: Long = 1L shl 40

    /** The tons [floors] new storeys of a cell take. */
    fun materials(floors: Long): Long = (floors * CityBuilding.FLOOR_AREA + FLOOR_PER_TON - 1L) / FLOOR_PER_TON

    /** The tons raising a building of [density] one density takes; 0 at D4. */
    fun materialsToRaise(density: CityBuildingDensity): Long = density.next?.let { materials(it.floors - density.floors) } ?: 0L

    /** The tons a new cell takes. */
    val NEW_CELL_MATERIALS: Long = materials(CityBuildingDensity.D1.floors)

    /** A daily growth of [rate] thousandths sped up by ample materials: rounded half up, at least one more. */
    fun ampleGrowthRate(rate: Long): Long =
        if (rate <= 0L) 0L else maxOf(rate + 1L, (rate * (100L + AMPLE_GROWTH_BONUS_PERCENT) + 50L) / 100L)
}

/** What a station's share of the land holds (iOS `LandDemand.Share`). */
internal data class LandDemShare(
    val residents: Long = 0L,
    /** Jobs in offices, factories and farms, which commute alike. */
    val officeJobs: Long = 0L,
    /** Jobs in shops, and any in homes. */
    val shopJobs: Long = 0L,
    /** The jobs, pupils and patients of schools, hospitals and public offices. */
    val civicJobs: Long = 0L,
    /** The visitors of sights. */
    val leisureJobs: Long = 0L,
) {
    /** Its jobs of every kind. */
    val jobs: Long get() = Math.addExact(Math.addExact(Math.addExact(officeJobs, shopJobs), civicJobs), leisureJobs)

    /** Its residents and every kind of job. */
    val people: Long get() = Math.addExact(residents, jobs)

    /**
     * The ridership it makes: [LandDemRules.TRIPS_PER_HUNDRED] for every 100
     * people, rounded half up, of the kind most of it is (homes, offices,
     * shops, schools, then sights on a tie); `null` for none.
     */
    val demand: StationDemand?
        get() {
            val trips = minOf(
                StationDemand.MAXIMUM_DAILY_TRIPS,
                Math.addExact(Math.multiplyExact(people, LandDemRules.TRIPS_PER_HUNDRED), 50L) / 100L,
            )
            if (trips <= 0L) return null
            // The first of the most, so the order settles a tie.
            val kind = listOf(
                SubsidiaryDemandKind.RESIDENTIAL to residents,
                SubsidiaryDemandKind.OFFICE to officeJobs,
                SubsidiaryDemandKind.SHOPPING to shopJobs,
                SubsidiaryDemandKind.CIVIC to civicJobs,
                SubsidiaryDemandKind.SCENIC to leisureJobs,
            ).maxBy { it.second }.first
            return StationDemand(kind, trips)
        }

    /**
     * How much a home the share makes its station, in thousandths: its
     * residents' share of its people, 40 % or less a workplace (0) and 85 % or
     * more a home (1000), in proportion between; `null` without people.
     */
    val homeShare: Long?
        get() {
            if (people <= 0L) return null
            val above = Math.subtractExact(Math.multiplyExact(1_000_000L, residents), Math.multiplyExact(400_000L, people))
            return (above / Math.multiplyExact(450L, people)).coerceIn(0L, 1_000L)
        }

    operator fun plus(other: LandDemShare): LandDemShare = LandDemShare(
        Math.addExact(residents, other.residents),
        Math.addExact(officeJobs, other.officeJobs),
        Math.addExact(shopJobs, other.shopJobs),
        Math.addExact(civicJobs, other.civicJobs),
        Math.addExact(leisureJobs, other.leisureJobs),
    )

    /** With [residents] more, and [jobs] more in cells of [use]. */
    fun adding(residents: Long, jobs: Long, use: LandBlockUse): LandDemShare = this + when (use) {
        LandBlockUse.OFFICE, LandBlockUse.INDUSTRIAL, LandBlockUse.AGRICULTURAL -> LandDemShare(residents, officeJobs = jobs)
        LandBlockUse.CIVIC -> LandDemShare(residents, civicJobs = jobs)
        LandBlockUse.LEISURE -> LandDemShare(residents, leisureJobs = jobs)
        LandBlockUse.RESIDENTIAL, LandBlockUse.COMMERCIAL, LandBlockUse.PARK -> LandDemShare(residents, shopJobs = jobs)
    }
}

/** A station, as the land sees it. */
internal data class LandDemStation(
    val id: Long,
    val point: CatalogPlanPoint,
    /** Closed, its catchment goes back to its neighbours (iOS `operationMode == .closed`). */
    val isClosed: Boolean = false,
)

/** A station's passengers, as the land sees them (iOS `StationPassengers`). */
internal data class LandDemPassengers(
    val station: Long,
    val demand: StationDemand? = null,
    /** How many of its passengers have arrived, ever. */
    val arrived: Long = 0L,
    /** Whether the record holds nothing else, so that it goes when its demand does (iOS `isEmpty` but for the demand). */
    val isBare: Boolean = true,
)

/** The building materials a station holds (iOS `StationMaterials`). */
internal data class LandDemMaterials(val tons: Long, val byTrain: Long = 0L)

/** What growth reads and changes of a world's freight (iOS `FreightState`). */
internal data class LandDemFreight(
    /** Whether the city builds with materials. */
    val buildingMaterials: Boolean = false,
    /** Each station's stock; none for a station not listed. */
    val materials: Map<Long, LandDemMaterials> = emptyMap(),
    /** The tons the city has used, ever. */
    val materialsUsed: Long = 0L,
    /** The stations short of materials at the last midnight, ascending. */
    val lastShort: List<Long> = emptyList(),
) {
    fun stock(station: Long): Long = materials[station]?.tons ?: 0L

    /** Whether [station] holds enough brought by train to speed its growth. */
    fun isAmple(station: Long): Boolean =
        buildingMaterials && (materials[station]?.byTrain ?: 0L) >= LandDemRules.AMPLE_MATERIALS_THRESHOLD

    /** With [tons] of [station]'s stock used, what came by train first. */
    fun using(tons: Long, station: Long): LandDemFreight {
        val held = materials[station]
        if (tons <= 0L || held == null) return this
        val left = LandDemMaterials(Math.subtractExact(held.tons, tons), maxOf(0L, held.byTrain - tons))
        return copy(
            materials = if (left.tons == 0L) materials - station else materials + (station to left),
            materialsUsed = minOf(Math.addExact(materialsUsed, tons), LandDemRules.MAXIMUM_TONS),
        )
    }
}

/** The riders other rules bring a station, by station, on the land as it stands. */
internal data class LandDemFeeders(
    /** The land the cableways, ferries and buses bring in. */
    val shares: Map<Long, LandDemShare> = emptyMap(),
    /** The trips of an outside connection (iOS `outsideTrips(among:)`). */
    val outsideTrips: Map<Long, Long> = emptyMap(),
    /** The transfers of a station by real ones (iOS `transferTrips(among:)`). */
    val transferTrips: Map<Long, Long> = emptyMap(),
    /** The people of a high-speed station's hinterland (iOS `highSpeedHinterlands()`). */
    val hinterlands: Map<Long, Long> = emptyMap(),
)

/** What the company's buildings do to the city's land, by the rules of iOS's `CompanyBuildings.swift` and `LandValue.swift`. */
internal interface LandDemCompany {
    /** The ground of a cell they cover, in square world units, 0 to [CityLand.CELL_AREA] (iOS `coveredArea(row:column:)`). */
    fun coveredArea(world: LandDemWorld, row: Long, column: Long): Long = 0L

    /** Whether they claim a cell with no land on it, where the city puts up nothing (iOS `isClaimedByPlacedBuilding`). */
    fun isClaimed(world: LandDemWorld, row: Long, column: Long): Boolean = false

    /** Whether the city building on a cell cannot be raised for them (iOS `raiseIsBlocked(at:)`). */
    fun isRaiseBlocked(world: LandDemWorld, row: Long, column: Long): Boolean = false

    /** Whether one of their schools, and of their hospitals, stands near [point] (iOS `isNearCivics`). */
    fun nearCivics(world: LandDemWorld, point: CatalogPlanPoint): LandDemCivics = LandDemCivics(school = false, hospital = false)

    /** The tenths their uses round [point] lift land of [use], never negative (iOS `industryTenths(at:of:_:).lift`). */
    fun industryLift(world: LandDemWorld, point: CatalogPlanPoint, use: LandBlockUse): Long = 0L

    /** What the cells at [positions] are worth, in cents a m², one each (iOS `landValues(at:)`). */
    fun landValues(world: LandDemWorld, positions: List<LandBlockPosition>): List<Long> = positions.map { 0L }

    /** The buildings after filling or emptying by the service measured tonight (iOS `fillPlacedBuildings()`). */
    fun filled(world: LandDemWorld): List<PlacedBldg> = world.placed

    /** A world without any. */
    data object None : LandDemCompany
}

/** Whether a school and a hospital of the company stand near. */
internal data class LandDemCivics(val school: Boolean, val hospital: Boolean)

/** The part of a world [LandDemandEngine] reads and changes. */
internal data class LandDemWorld(
    val bounds: CatalogWorldBounds,
    val land: CityLand = CityLand(),
    /** By ascending ID. */
    val stations: List<LandDemStation> = emptyList(),
    /** By ascending station. */
    val passengers: List<LandDemPassengers> = emptyList(),
    /** Whether demand comes from the land. */
    val landDemand: Boolean = true,
    /** Whether the company is managed, not in free play. */
    val isManaged: Boolean = true,
    /** Whether trips follow the tides of homes and workplaces (iOS decision 319). */
    val tidalDemand: Boolean = false,
    /** `null` while town growth is off. */
    val growth: TownGrowth? = null,
    /** Whether the city's buildings are on, and those standing. */
    val cityBuildings: Boolean = false,
    val buildings: CityBuildings = CityBuildings.EMPTY,
    /** The city's demand valves; `null` while they are off. */
    val cityDemand: CityDemand? = null,
    val zones: Zoning = Zoning(),
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    /** The company's buildings, and whether they buy the city out by area (iOS decision 146). */
    val placed: List<PlacedBldg> = emptyList(),
    val areaBuyOut: Boolean = false,
    /** `null` while freight is off. */
    val freight: LandDemFreight? = null,
) {
    /** Whether the land sets the stations' ridership now. */
    val drawsDemandFromLand: Boolean get() = landDemand && isManaged

    /** The stations the land is shared among: all but the closed ones. */
    val landStations: List<LandDemStation> get() = stations.filterNot { it.isClosed }
}

/** A world after a change, and whether the passengers' plan must be worked out again. */
internal data class LandDemChange(val world: LandDemWorld, val forgetsPlan: Boolean)

/** What `LandDemand.swift` adds to `GameWorld`, on values. */
internal object LandDemandEngine {
    // region Sharing the land

    private class Near(val cell: Int, val station: Int, val weight: Long)

    /** `1000 − 1000 d² / R²`: 1 to 1000, nearer more. */
    private fun weight(squared: Long, squaredRadius: Long): Long = 1_000L - squared * 1_000L / squaredRadius

    /**
     * Each station's share of [land], by ID: every cell whose middle lies
     * within [radius] of one or more of [stations] is shared among them by
     * nearness, by the largest remainder, ties to the earlier station, its
     * residents and jobs apart; then each of the [placed] buildings with
     * someone in it, as a point at its centre. A station that reaches nothing
     * has none.
     */
    fun shares(
        land: CityLand,
        stations: List<LandDemStation>,
        placed: List<PlacedBldg> = emptyList(),
        radius: Long = CityLand.CATCHMENT_RADIUS,
    ): Map<Long, LandDemShare> {
        val squaredRadius = Math.multiplyExact(radius, radius)
        val reaching = ArrayList<Near>()
        stations.forEachIndexed { position, station ->
            land.forEachCell(radius, station.point) { index, squared -> reaching.add(Near(index, position, weight(squared, squaredRadius))) }
        }
        // Added by station, so a stable order keeps the stations' in a cell.
        reaching.sortBy { it.cell }
        val byStation = arrayOfNulls<LandDemShare>(stations.size)
        fun share(residents: Long, jobs: Long, use: LandBlockUse, near: List<Near>) {
            // One station has it all, as the largest remainder of one weight gives.
            val people = if (near.size == 1) listOf(residents) else apportion(residents, near.map { it.weight })
            val work = if (near.size == 1) listOf(jobs) else apportion(jobs, near.map { it.weight })
            near.forEachIndexed { offset, entry ->
                byStation[entry.station] = (byStation[entry.station] ?: LandDemShare()).adding(people[offset], work[offset], use)
            }
        }
        var start = 0
        while (start < reaching.size) {
            var end = start + 1
            while (end < reaching.size && reaching[end].cell == reaching[start].cell) end += 1
            val cell = land.cells[reaching[start].cell]
            share(cell.residents, cell.jobs, cell.use, reaching.subList(start, end))
            start = end
        }
        for (building in placed) {
            if (building.residents + building.jobs <= 0L) continue
            val near = ArrayList<Near>()
            stations.forEachIndexed { position, station ->
                val dx = building.centre.x - station.point.x
                val dy = building.centre.y - station.point.y
                val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
                if (squared < squaredRadius) near.add(Near(0, position, weight(squared, squaredRadius)))
            }
            if (near.isNotEmpty()) share(building.residents, building.jobs, LandEngine.use(building.kind.use), near)
        }
        val shares = LinkedHashMap<Long, LandDemShare>()
        byStation.forEachIndexed { position, share -> if (share != null) shares[stations[position].id] = share }
        return shares
    }

    private fun apportion(total: Long, weights: List<Long>): List<Long> = CivicRidersEngine.apportion(total, weights)

    // endregion

    // region Commands

    /**
     * Turns demand from land on or off. On, a managed company's stations take
     * their ridership from the land at once; off, each keeps what it has. Either
     * way town growth starts again. Nothing changes when it already is.
     */
    fun setLandDemand(
        world: LandDemWorld,
        enabled: Boolean,
        feeders: (LandDemWorld) -> LandDemFeeders = { LandDemFeeders() },
    ): LandDemChange {
        if (enabled == world.landDemand) return LandDemChange(world, forgetsPlan = false)
        return refresh(world.copy(landDemand = enabled, growth = world.growth?.let { TownGrowth() }), feeders)
    }

    /**
     * Gives every station the ridership of its share of the land and of what
     * [feeders] bring it, when the land sets it; a closed station has only what
     * they bring. Passengers already waiting stay.
     */
    fun refresh(world: LandDemWorld, feeders: (LandDemWorld) -> LandDemFeeders = { LandDemFeeders() }): LandDemChange {
        if (!world.drawsDemandFromLand) return LandDemChange(world, forgetsPlan = false)
        val fed = feeders(world)
        val shares = HashMap(shares(world.land, world.landStations, world.placed))
        for ((station, share) in fed.shares) shares[station] = (shares[station] ?: LandDemShare()) + share
        val passengers = world.passengers.toMutableList()
        var changed = false
        for (station in world.stations) {
            val share = shares[station.id]
            val home = if (world.tidalDemand) share?.homeShare else null
            var demand = share?.demand?.let { if (home != null) it.copy(homeShare = home) else it }
            for (trips in listOf(fed.outsideTrips[station.id] ?: 0L, fed.transferTrips[station.id] ?: 0L)) {
                if (trips <= 0L) continue
                demand = StationDemand(
                    kind = demand?.kind ?: SubsidiaryDemandKind.RESIDENTIAL,
                    dailyTrips = minOf(StationDemand.MAXIMUM_DAILY_TRIPS, Math.addExact(demand?.dailyTrips ?: 0L, trips)),
                    homeShare = home,
                )
            }
            val people = fed.hinterlands[station.id] ?: 0L
            if (people > 0L) {
                demand = StationDemand(demand?.kind ?: SubsidiaryDemandKind.RESIDENTIAL, demand?.dailyTrips ?: 0L, people, home)
            }
            val index = passengers.indexOfFirst { it.station == station.id }
            if (index >= 0) {
                if (passengers[index].demand == demand) continue
                passengers[index] = passengers[index].copy(demand = demand)
                if (demand == null && passengers[index].isBare) passengers.removeAt(index)
                changed = true
            } else if (demand != null) {
                val at = passengers.indexOfFirst { it.station > station.id }
                passengers.add(if (at >= 0) at else passengers.size, LandDemPassengers(station.id, demand))
                changed = true
            }
        }
        return LandDemChange(if (changed) world.copy(passengers = passengers) else world, forgetsPlan = changed)
    }

    // endregion

    // region Growth

    /** What [amount] grows by in a day at [rate] thousandths: rounded half up, at least 1 of anything. */
    fun grown(amount: Long, rate: Long): Long =
        if (amount <= 0L || rate <= 0L) 0L else maxOf(1L, Math.addExact(Math.multiplyExact(amount, rate), 500L) / 1_000L)

    /**
     * [amount] shared by [steered], what a share takes beyond both its [room]
     * and its share by [plain] then going to the shares with room left, by
     * [plain]: steering never loses more to the rooms than the plain share.
     */
    fun steeredShares(amount: Long, plain: List<Long>, steered: List<Long>, room: List<Long>): List<Long> {
        val base = apportion(amount, plain)
        val added = apportion(amount, steered).toMutableList()
        var spare = 0L
        for (offset in plain.indices) {
            val most = maxOf(room[offset], base[offset])
            if (added[offset] <= most) continue
            spare = Math.addExact(spare, added[offset] - most)
            added[offset] = most
        }
        // Each round places all of it or fills at least one more cell.
        while (spare > 0L) {
            val open = plain.indices.map { if (added[it] < room[it]) plain[it] else 0L }
            if (open.none { it > 0L }) break
            val shares = apportion(spare, open)
            spare = 0L
            shares.forEachIndexed { offset, extra ->
                if (extra > 0L) {
                    val taken = minOf(extra, room[offset] - added[offset])
                    added[offset] += taken
                    spare += extra - taken
                }
            }
        }
        return added
    }

    /**
     * Midnight's growth of the land from the day that ended, [reached] being how
     * many stations each origin's passengers could reach in that day's plan.
     * Each station growth has seen before gets a rate from yesterday's service;
     * then, by ascending station, each with a positive one raises up to
     * [LandDemRules.UPGRADES_PER_STATION] full buildings, adds residents and
     * jobs to the cells of its catchment and builds one new cell. The ridership
     * then follows the land.
     *
     * While the land does not set the ridership, or town growth is off, all it
     * does is forget the last midnight's shortages.
     */
    fun growLand(
        world: LandDemWorld,
        reached: Map<Long, Long>,
        company: LandDemCompany = LandDemCompany.None,
        feeders: (LandDemWorld) -> LandDemFeeders = { LandDemFeeders() },
    ): LandDemChange {
        val growth = world.growth
        if (growth == null || !world.drawsDemandFromLand) {
            val freight = world.freight
            val cleared = if (freight == null || freight.lastShort.isEmpty()) world else world.copy(freight = freight.copy(lastShort = emptyList()))
            return LandDemChange(cleared, forgetsPlan = false)
        }
        val night = LandDemNight(world, company)
        val places = ArrayList<TownGrowthPlace>()
        val growing = ArrayList<LandDemGrowing>()
        val before = HashMap<Long, Long>()
        for (record in world.passengers) {
            val demand = record.demand ?: continue
            val station = world.stations.firstOrNull { it.id == record.station }
            if (demand.dailyTrips <= 0L || station == null) continue
            before[record.station] = demand.dailyTrips
            val place = growth.places.firstOrNull { it.station == record.station }
            if (place == null) {
                places.add(TownGrowthPlace(record.station, base = demand.dailyTrips, counted = record.arrived))
                continue
            }
            val served = Math.subtractExact(record.arrived, place.counted)
            val stations = reached[record.station] ?: 0L
            val service = TownGrowth.serviceShare(served, demand.dailyTrips)
            val count = TownGrowth.reachedCount(stations)
            places.add(place.copy(counted = record.arrived, lastService = service, lastReached = count))
            val rate = TownGrowth.growth(served, demand.dailyTrips, stations)
            if (rate > 0L) {
                growing.add(LandDemGrowing(station, rate, service >= LandDemRules.UPGRADE_SERVICE && count >= LandDemRules.UPGRADE_REACHED))
            }
        }
        if (growing.isNotEmpty()) night.grow(growing, shares(world.land, world.landStations))
        night.finish()

        val refreshed = refresh(night.world, feeders)
        val trips = HashMap<Long, Long>()
        for (record in refreshed.world.passengers) record.demand?.let { trips[record.station] = it.dailyTrips }
        val measured = places.map { place ->
            val was = before[place.station] ?: return@map place
            val now = trips[place.station] ?: 0L
            place.copy(lastGrowth = ((now - was) * 1_000L / was).coerceIn(-1_000L, 1_000L))
        }
        val grown = refreshed.world.copy(growth = TownGrowth(measured))
        if (grown.placed.isEmpty()) return LandDemChange(grown, refreshed.forgetsPlan)
        // The company's buildings fill or empty by the service measured
        // tonight, and their riders count from now.
        val filled = refresh(grown.copy(placed = company.filled(grown)), feeders)
        return LandDemChange(filled.world, refreshed.forgetsPlan || filled.forgetsPlan)
    }

    // endregion
}

/** A station that grows tonight, at how many thousandths, and whether it raises buildings. */
private class LandDemGrowing(val station: LandDemStation, val rate: Long, val raises: Boolean)

/** One midnight's growth of a world's land, station after station: [world] is the world so far. */
private class LandDemNight(var world: LandDemWorld, private val company: LandDemCompany) {
    /** The city's demand as the midnight begins, once it has a mix; `null` while the valves are off. */
    private val levels: CityDemand.Levels?

    /** The stations short of building materials tonight. */
    private val short = ArrayList<Long>()

    init {
        val demand = world.cityDemand
        if (demand != null) {
            val mix = LandEngine.mix(world.land.cells)
            val settled = if (demand.baseline == null) demand.copy(baseline = mix) else demand
            world = world.copy(cityDemand = settled)
            levels = settled.levels(now = mix)
        } else {
            levels = null
        }
    }

    private val gated: Boolean get() = world.freight?.buildingMaterials == true

    private fun stock(station: LandDemStation): Long = world.freight?.stock(station.id) ?: 0L

    private fun use(tons: Long, station: LandDemStation) {
        world = world.copy(freight = world.freight?.using(tons, station.id))
    }

    private fun allowsGrowth(cell: LandBlockCell): Boolean = ZoningEngine.allowsGrowth(world.zones, cell.row, cell.column)

    fun grow(growing: List<LandDemGrowing>, shares: Map<Long, LandDemShare>) {
        val full = if (world.cityBuildings) fullBuildingCells() else emptySet()
        val raised = HashSet<LandBlockPosition>()
        for (one in growing) {
            val station = one.station
            var isShort = false
            if (one.raises && full.isNotEmpty()) isShort = !raiseBuildings(station, full, raised)
            if (gated && stock(station) < LandDemRules.NEW_CELL_MATERIALS) isShort = true
            if (isShort) short.add(station.id)
            val rate = when {
                isShort -> maxOf(1L, one.rate / LandDemRules.SHORT_GROWTH_DIVISOR)
                world.freight?.isAmple(station.id) == true -> LandDemRules.ampleGrowthRate(one.rate)
                else -> one.rate
            }
            growPeople(station, shares[station.id] ?: LandDemShare(), rate)
            if (!gated) {
                spread(station)
            } else if (stock(station) >= LandDemRules.NEW_CELL_MATERIALS && spread(station)) {
                use(LandDemRules.NEW_CELL_MATERIALS, station)
            }
        }
    }

    fun finish() {
        val freight = world.freight ?: return
        if (freight.buildingMaterials) world = world.copy(freight = freight.copy(lastShort = short.sorted()))
    }

    // region Raising buildings

    /**
     * The cells of the city buildings below D4 whose main count is at least
     * [LandDemRules.UPGRADE_FULLNESS] thousandths of the table's; buying out by
     * area, of the table's less the share of the cell the company covers.
     */
    private fun fullBuildingCells(): Set<LandBlockPosition> {
        val full = HashSet<LandBlockPosition>()
        for (cell in world.land.cells) {
            val building = world.buildings.building(cell.row, cell.column) ?: continue
            if (building.kind != CityBuildingKind.CITY || building.density >= CityBuildingDensity.D4) continue
            val table = CityBuilding.tableCapacity(building.use, building.density)
            var main = CityBuilding.mainCount(building.use, table.residents, table.jobs)
            if (world.areaBuyOut) {
                main = main * (CityLand.CELL_AREA - company.coveredArea(world, cell.row, cell.column)) / CityLand.CELL_AREA
            }
            val held = CityBuilding.mainCount(building.use, cell.residents, cell.jobs)
            if (main > 0L && held * 1_000L >= main * LandDemRules.UPGRADE_FULLNESS) full.add(cell.position)
        }
        return full
    }

    /**
     * Raises the first of the [full] buildings of [station]'s catchment none has
     * [raised] tonight, by row and column, those whose use is wanted most first.
     * With building materials each uses the station's: the first it cannot pay
     * for stops the raising. Whether every one was paid for.
     */
    private fun raiseBuildings(station: LandDemStation, full: Set<LandBlockPosition>, raised: MutableSet<LandBlockPosition>): Boolean {
        val wanted = ArrayList<Pair<LandBlockPosition, Long>>()
        world.land.forEachCell(CityLand.CATCHMENT_RADIUS, station.point) { index, _ ->
            val cell = world.land.cells[index]
            val position = cell.position
            if (position in full && position !in raised && allowsGrowth(cell) && !world.terrain.isSteep(cell.row, cell.column) &&
                !company.isRaiseBlocked(world, cell.row, cell.column)
            ) {
                wanted.add(position to (levels?.level(LandEngine.cityUse(cell.use)) ?: 0L))
            }
        }
        // A stable order keeps row and column among equals.
        if (levels != null) wanted.sortByDescending { it.second }
        for ((position, _) in wanted.take(LandDemRules.UPGRADES_PER_STATION)) {
            if (gated) {
                val tons = world.buildings.building(position.row, position.column)?.let { LandDemRules.materialsToRaise(it.density) } ?: 0L
                if (stock(station) < tons) return false
                use(tons, station)
            }
            world = world.copy(buildings = world.buildings.raise(CityBuildingCell(position.row, position.column)))
            raised.add(position)
        }
        return true
    }

    // endregion

    // region Growing the people there are

    /** The cells of a catchment, by their index in the land, with how many times each counts: those of the front more. */
    private class Catchment(val indices: List<Int>, val weights: List<Long>)

    private fun growPeople(station: LandDemStation, share: LandDemShare, rate: Long) {
        val indices = ArrayList<Int>()
        val weights = ArrayList<Long>()
        var front = CityLandTotals()
        var frontOther = 0L
        world.land.forEachCell(CityLand.CATCHMENT_RADIUS, station.point) { index, squared ->
            indices.add(index)
            val inFront = squared < LandDemRules.STATION_FRONT_RADIUS * LandDemRules.STATION_FRONT_RADIUS
            weights.add(if (inFront) LandDemRules.STATION_FRONT_GROWTH else 1L)
            if (inFront) {
                val cell = world.land.cells[index]
                front = LandEngine.adding(front, cell)
                if (kind(cell) == null) frontOther += cell.jobs
            }
        }
        val catchment = Catchment(indices, weights)
        val extra = LandDemRules.STATION_FRONT_GROWTH - 1L
        val residents = LandDemandEngine.grown(Math.addExact(share.residents, front.residents * extra), rate)
        val jobs = LandDemandEngine.grown(Math.addExact(share.jobs, front.jobs * extra), rate)
        val mix = world.cityDemand?.baseline
        if (levels == null || mix == null) {
            fill(catchment, homeGrowth(residents, catchment), jobGrowth(jobs, indices.indices.toList(), catchment))
            return
        }
        val total = Math.addExact(residents, jobs)
        val other = minOf(total, LandDemandEngine.grown(Math.addExact(Math.addExact(share.civicJobs, share.leisureJobs), frontOther * extra), rate))
        val kinds = steeredKinds(total - other, mix, levels, catchment)
        val addedJobs = LongArray(indices.size)
        for ((kind, added) in listOf(CityDemand.Kind.SHOPS to kinds[1], CityDemand.Kind.WORK to kinds[2], null to other)) {
            val members = indices.indices.filter { kind(world.land.cells[indices[it]]) == kind }
            jobGrowth(added, members, catchment).forEachIndexed { offset, one -> addedJobs[members[offset]] = one }
        }
        fill(catchment, homeGrowth(kinds[0], catchment), addedJobs.toList())
    }

    private fun kind(cell: LandBlockCell): CityDemand.Kind? = CityDemand.Kind.of(LandEngine.cityUse(cell.use))

    /**
     * [amount] people shared among residents, shop jobs and jobs in work by the
     * city's [mix], each times `1000 + ` its demand; what a kind has no room for
     * goes to those that have, by the mix alone, twice at most.
     */
    private fun steeredKinds(amount: Long, mix: CityMix, levels: CityDemand.Levels, catchment: Catchment): List<Long> {
        // Per thousand residents; a kind the city has any of weighs at least 1.
        fun perThousand(jobs: Long) = if (jobs > 0L) (jobs / 1_000L).coerceIn(1L, 1_000_000L) else 0L
        val plain = listOf(1_000L, perThousand(mix.shopJobs), perThousand(mix.workJobs))
        val steered = plain.zip(listOf(levels.homes, levels.shops, levels.work)) { weight, level -> weight * (1_000L + level) }
        val room = LongArray(3)
        for (index in catchment.indices) {
            val cell = world.land.cells[index]
            if (!allowsGrowth(cell)) continue
            val limits = growthLimits(cell)
            if (cell.residents > 0L) room[0] += maxOf(0L, limits.residents - cell.residents)
            val kind = kind(cell)
            if (cell.jobs > 0L && kind != null) room[if (kind == CityDemand.Kind.SHOPS) 1 else 2] += maxOf(0L, limits.jobs - cell.jobs)
        }
        val kinds = CivicRidersEngine.apportion(amount, steered).toMutableList()
        repeat(2) {
            var spare = 0L
            for (kind in kinds.indices) {
                if (kinds[kind] <= room[kind]) continue
                spare += kinds[kind] - room[kind]
                kinds[kind] = room[kind]
            }
            val open = kinds.indices.map { if (kinds[it] < room[it]) plain[it] else 0L }
            if (spare <= 0L || open.none { it > 0L }) return kinds
            CivicRidersEngine.apportion(spare, open).forEachIndexed { kind, more -> kinds[kind] += more }
        }
        return kinds
    }

    /** Adds to each cell what it was given, up to its limit; a count already there keeps what it has. */
    private fun fill(catchment: Catchment, residents: List<Long>, jobs: List<Long>) {
        val cells = world.land.cells.toMutableList()
        catchment.indices.forEachIndexed { offset, index ->
            val cell = cells[index]
            // Nothing grows on land zoned no development; its share is not added.
            if (!allowsGrowth(cell)) return@forEachIndexed
            val limits = growthLimits(cell)
            cells[index] = cell.copy(
                residents = if (cell.residents >= limits.residents) cell.residents else minOf(limits.residents, cell.residents + residents[offset]),
                jobs = if (cell.jobs >= limits.jobs) cell.jobs else minOf(limits.jobs, cell.jobs + jobs[offset]),
            )
        }
        world = world.copy(land = CityLand(cells))
    }

    /** New [residents] shared among a catchment's cells by their residents, more near a school, a hospital or the company's uses. */
    private fun homeGrowth(residents: Long, catchment: Catchment): List<Long> {
        val cells = catchment.indices.map { world.land.cells[it] }
        val plain = cells.mapIndexed { offset, cell -> Math.multiplyExact(cell.residents, catchment.weights[offset]) }
        val tenths = cells.map { cell ->
            if (!allowsGrowth(cell) || cell.residents >= growthLimits(cell).residents) return@map 0L
            val middle = LandEngine.middle(cell.row, cell.column)
            val near = company.nearCivics(world, middle)
            (if (near.school) LandDemRules.SCHOOL_GROWTH_TENTHS else 0L) + (if (near.hospital) LandDemRules.HOSPITAL_GROWTH_TENTHS else 0L) +
                company.industryLift(world, middle, cell.use)
        }
        return lifted(residents, plain, tenths) { offset ->
            if (allowsGrowth(cells[offset])) maxOf(0L, growthLimits(cells[offset]).residents - cells[offset].residents) else 0L
        }
    }

    /** New [jobs] shared among the [members] of a catchment by their jobs, more where the company's uses round them lift theirs. */
    private fun jobGrowth(jobs: Long, members: List<Int>, catchment: Catchment): List<Long> {
        val cells = members.map { world.land.cells[catchment.indices[it]] }
        val plain = cells.mapIndexed { offset, cell -> Math.multiplyExact(cell.jobs, catchment.weights[members[offset]]) }
        val tenths = cells.map { cell ->
            if (!allowsGrowth(cell) || cell.jobs >= growthLimits(cell).jobs) return@map 0L
            company.industryLift(world, LandEngine.middle(cell.row, cell.column), cell.use)
        }
        return lifted(jobs, plain, tenths) { offset ->
            if (allowsGrowth(cells[offset])) maxOf(0L, growthLimits(cells[offset]).jobs - cells[offset].jobs) else 0L
        }
    }

    /**
     * [amount] shared by [plain], each times `10 +` its [tenths]. With no tenths
     * at all it is the plain share, which every weight times 10 gives too: iOS
     * asks first whether the company has any such building, to the same end.
     */
    private fun lifted(amount: Long, plain: List<Long>, tenths: List<Long>, room: (Int) -> Long): List<Long> {
        if (tenths.all { it == 0L }) return CivicRidersEngine.apportion(amount, plain)
        val steered = plain.mapIndexed { offset, weight -> Math.multiplyExact(weight, 10L + tenths[offset]) }
        return LandDemandEngine.steeredShares(amount, plain, steered, plain.indices.map(room))
    }

    /**
     * What [cell] grows to at most: its building's capacity with the city's
     * buildings on, else the fixed limits; buying out by area, less the share
     * of the cell the company's buildings cover, rounded down.
     */
    private fun growthLimits(cell: LandBlockCell): CityBuildingHeadcount {
        val building = if (world.cityBuildings) world.buildings.building(cell.row, cell.column) else null
        val limits = building?.capacity(LandEngine.buildingCell(cell))
            ?: CityBuildingHeadcount(LandDemRules.GROWN_RESIDENTS, LandDemRules.GROWN_JOBS)
        if (!world.areaBuyOut) return limits
        val open = CityLand.CELL_AREA - company.coveredArea(world, cell.row, cell.column)
        if (open >= CityLand.CELL_AREA) return limits
        return CityBuildingHeadcount(limits.residents * open / CityLand.CELL_AREA, limits.jobs * open / CityLand.CELL_AREA)
    }

    // endregion

    // region Spreading

    /** An empty cell a station may build on, how far it is, and what it is zoned for. */
    private class Site(val squared: Long, val position: LandBlockPosition, val zone: ZoningZone)

    /**
     * Builds the new cell of a growing [station], on an empty cell of its
     * catchment that is dry, not steep and not claimed by the company: the
     * zoned one worth most (then the nearest, then by row and column), its use
     * not in negative demand, or else a cell beside people, the nearest: a
     * home, or the use most in demand. Whether it built one.
     */
    private fun spread(station: LandDemStation): Boolean {
        val point = station.point
        val radius = CityLand.CATCHMENT_RADIUS
        val rows = maxOf(0L, LandEngine.cellIndex(point.y - radius))..
            minOf(LandBlocksEngine.rows(world.bounds) - 1L, LandEngine.cellIndex(point.y + radius))
        val columns = maxOf(0L, LandEngine.cellIndex(point.x - radius))..
            minOf(LandBlocksEngine.columns(world.bounds) - 1L, LandEngine.cellIndex(point.x + radius))
        if (rows.isEmpty() || columns.isEmpty()) return false
        val zoned = !world.zones.isEmpty && world.zones.hasZone(rows, columns)
        var best: Site? = null
        val candidates = ArrayList<Site>()
        for (row in rows) {
            for (column in columns) {
                val middle = LandEngine.middle(row, column)
                val dx = middle.x - point.x
                val dy = middle.y - point.y
                val squared = dx * dx + dy * dy
                if (squared >= radius * radius || world.land.cell(row, column) != null || company.isClaimed(world, row, column) ||
                    world.terrain.isWater(row, column) || world.terrain.isSteep(row, column)
                ) {
                    continue
                }
                val zone = if (zoned) world.zones.zone(row, column) else null
                if (zone != null) {
                    val use = zone.use
                    if (use != null && (levels?.level(LandEngine.cityUse(use)) ?: 0L) >= 0L) {
                        candidates.add(Site(squared, LandBlockPosition(row, column), zone))
                    }
                    continue
                }
                // By row and then column, so a tie keeps the first.
                if (candidates.isNotEmpty() || (best != null && best.squared <= squared) || !isBesidePeople(row, column)) continue
                best = Site(squared, LandBlockPosition(row, column), ZoningZone.RESIDENTIAL)
            }
        }
        if (candidates.isNotEmpty()) {
            val values = company.landValues(world, candidates.map { it.position })
            var chosen = 0
            for (index in 1 until candidates.size) {
                if (values[index] > values[chosen] ||
                    (values[index] == values[chosen] && candidates[index].squared < candidates[chosen].squared)
                ) {
                    chosen = index
                }
            }
            build(candidates[chosen].position, candidates[chosen].zone)
            return true
        }
        val site = best ?: return false
        var zone = ZoningZone.RESIDENTIAL
        if (levels != null) {
            // Homes unless shops or work is wanted more, and at all.
            var most = maxOf(0L, levels.homes)
            for ((kind, level) in listOf(ZoningZone.COMMERCIAL to levels.shops, ZoningZone.OFFICE to levels.work)) {
                if (level > most) {
                    zone = kind
                    most = level
                }
            }
        }
        build(site.position, zone)
        return true
    }

    /** Whether someone lives or works north, south, east or west of a cell: a park there has no one. */
    private fun isBesidePeople(row: Long, column: Long): Boolean =
        listOf(row - 1L to column, row + 1L to column, row to column - 1L, row to column + 1L).any { (r, c) ->
            world.land.cell(r, c)?.let { it.residents + it.jobs > 0L } == true
        }

    /** Adds a new cell of [zone] with its building; neither when no number is left for the building (iOS `addLand(_:)`). */
    private fun build(position: LandBlockPosition, zone: ZoningZone) {
        val counts = zone.newCell
        val cell = LandBlockCell(position.row, position.column, zone.use!!, counts.residents, counts.jobs)
        if (world.cityBuildings) {
            val id = world.buildings.nextID ?: return
            world = world.copy(buildings = world.buildings.append(CityBuilding.fitting(LandEngine.buildingCell(cell), id)))
        }
        world = world.copy(land = world.land.inserting(cell))
    }

    // endregion
}
