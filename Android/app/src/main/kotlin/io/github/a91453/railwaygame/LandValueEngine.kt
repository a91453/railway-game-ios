package io.github.a91453.railwaygame

/*
 * Decision 2156 (iOS decisions 76, 91, 98, 111, 361, 499, 727, 728, 1025):
 * what a cell of land is worth. A 1:1 port of GameCore's
 * `City/LandValue.swift`.
 *
 *     base  = floor(B × D / 1000)                 (× L / 1000 on a real map)
 *     value = clamp(base + 45 × S + 3000 × A + P + C + W + E, 1500, 150000)
 *
 * in cents a m², every rule, number, bound and tie-break as Swift has them.
 *
 * Pure values, whole numbers only: what Swift reads from `GameWorld`, this
 * reads from a [LandValWorld] snapshot. The terrain's "near water" and the
 * real map's land-location factor are read through the snapshot's
 * [LandValWorld.nearWater] and [LandValWorld.locationFactor], as Swift reads
 * them from `Terrain.isNearWater` and `LandLocations.factor`. GameCore remains
 * the one authority; nothing in the app reads this yet. Change iOS first: the
 * tests read the Swift sources.
 */

/** What a cell of land is worth, in cents a m², and its parts (iOS `LandValue`). */
internal data class LandValue(
    /** `clamp(base + every premium, minimum, maximum)`. */
    val value: Long,
    /** `floor(B × D / 1000)`, by its place's factor where it has one (decision 1025). */
    val base: Long,
    /** [LandValueRules.SERVICE_PREMIUM] × S. */
    val servicePremium: Long,
    /** [LandValueRules.ACCESS_PREMIUM] × A. */
    val accessPremium: Long,
    /** The station S and A are measured at, or `null` when none is. */
    val station: Long?,
    /** [LandValueRules.PARK_PREMIUM] near a park, else 0 (decision 91). */
    val parkPremium: Long = 0L,
    /** The company's buildings round it (decisions 98 and 728); below 0 for a factory by homes. */
    val companyPremium: Long = 0L,
    /** [LandValueRules.WATER_PREMIUM] by the water, else 0 (decision 111). */
    val waterPremium: Long = 0L,
    /** Near the company's schools and hospitals, added, else 0 (decision 361's sequel). */
    val civicPremium: Long = 0L,
)

/** The numbers of land value (iOS `LandValueRules`): every amount 3 times the dollar it was written in (decision 499). */
internal object LandValueRules {
    /** B for a cell with no land and no building, in cents a m². */
    const val VACANT_BASE: Long = 3_000L

    /** B for a use, in cents a m². */
    fun base(of: CityLandUse): Long = when (of) {
        CityLandUse.RESIDENTIAL -> 6_000L
        CityLandUse.COMMERCIAL, CityLandUse.LEISURE -> 9_000L
        CityLandUse.OFFICE -> 10_500L
        CityLandUse.INDUSTRIAL -> 4_500L
        CityLandUse.CIVIC -> 7_500L
        CityLandUse.AGRICULTURAL -> 1_800L
        CityLandUse.PARK -> 3_600L
    }

    /** D for a density, in thousandths. */
    fun densityFactor(density: BuildingSaleBuildingDensity): Long = when (density) {
        BuildingSaleBuildingDensity.D1 -> 1_000L
        BuildingSaleBuildingDensity.D2 -> 1_250L
        BuildingSaleBuildingDensity.D3 -> 1_600L
        BuildingSaleBuildingDensity.D4 -> 2_000L
    }

    /** D without a building, in thousandths. */
    const val VACANT_DENSITY_FACTOR: Long = 1_000L

    /** Cents a m² for each point of the best station's score S (0 to 1,000). */
    const val SERVICE_PREMIUM: Long = 45L

    /** Cents a m² for each station the best station reached (0 to 5). */
    const val ACCESS_PREMIUM: Long = 3_000L

    /** Near a park (decision 91), and how near: 400 m. */
    const val PARK_PREMIUM: Long = 1_800L
    const val PARK_REACH: Long = 25_600L

    /** A zoned cell near the company's buildings (decision 98), and how near their centres: 400 m. */
    const val COMPANY_PREMIUM: Long = 1_800L
    const val COMPANY_REACH: Long = 25_600L

    /** By the water (decision 111), and how near a cell of water's middle: 160 m. */
    const val WATER_PREMIUM: Long = 1_800L
    const val WATER_REACH: Long = 10_240L

    /** Near the company's schools and hospitals (decision 361's sequel), and how near: 400 m. */
    const val SCHOOL_PREMIUM: Long = 2_700L
    const val HOSPITAL_PREMIUM: Long = 1_500L
    const val CIVIC_REACH: Long = 25_600L

    /**
     * Decision 728: how much one of the company's buildings of use [from]
     * within [COMPANY_REACH] lifts the city's land of use [to], in tenths:
     * 9 strong, 5 middling, 3 weak, -9 for a factory by homes, else 0.
     */
    fun industryTenths(from: CityLandUse, to: CityLandUse): Long = when (from) {
        CityLandUse.RESIDENTIAL -> when (to) {
            CityLandUse.COMMERCIAL -> 9L
            CityLandUse.OFFICE, CityLandUse.LEISURE -> 3L
            CityLandUse.CIVIC -> 5L
            else -> 0L
        }
        CityLandUse.COMMERCIAL -> when (to) {
            CityLandUse.RESIDENTIAL -> 9L
            CityLandUse.OFFICE -> 5L
            CityLandUse.LEISURE -> 3L
            else -> 0L
        }
        CityLandUse.OFFICE -> when (to) {
            CityLandUse.RESIDENTIAL -> 5L
            CityLandUse.COMMERCIAL -> 9L
            CityLandUse.CIVIC -> 3L
            else -> 0L
        }
        CityLandUse.INDUSTRIAL -> when (to) {
            CityLandUse.RESIDENTIAL -> -9L
            CityLandUse.COMMERCIAL -> 3L
            CityLandUse.OFFICE -> 5L
            else -> 0L
        }
        CityLandUse.AGRICULTURAL -> when (to) {
            CityLandUse.COMMERCIAL -> 3L
            CityLandUse.INDUSTRIAL, CityLandUse.LEISURE -> 5L
            else -> 0L
        }
        CityLandUse.LEISURE -> when (to) {
            CityLandUse.RESIDENTIAL -> 3L
            CityLandUse.COMMERCIAL -> 9L
            CityLandUse.CIVIC -> 5L
            else -> 0L
        }
        CityLandUse.CIVIC -> when (to) {
            CityLandUse.COMMERCIAL -> 3L
            CityLandUse.LEISURE -> 5L
            else -> 0L
        }
        CityLandUse.PARK -> 0L
    }

    /** Cents a m² for each tenth of [industryTenths]: 300. */
    const val INDUSTRY_PREMIUM_PER_TENTH: Long = 300L

    /** The most the uses round a cell lift it, in tenths: 14. */
    const val INDUSTRY_MOST_TENTHS: Long = 14L

    /** The least and the most a cell is worth, in cents a m². */
    const val MINIMUM: Long = 1_500L
    const val MAXIMUM: Long = 150_000L

    /** A base where its cell lies (decision 1025): `floor(base × factor / 1000)`, or the base without a factor. */
    fun located(base: Long, factor: Long?): Long {
        if (factor == null) return base
        return Math.multiplyExact(base, factor) / 1_000L
    }

    /** `base + service + access + park + company + water + civic` within [MINIMUM] … [MAXIMUM]. */
    fun value(
        base: Long,
        service: Long,
        access: Long,
        park: Long = 0L,
        company: Long = 0L,
        water: Long = 0L,
        civic: Long = 0L,
    ): Long {
        var sum = Math.addExact(base, service)
        for (part in longArrayOf(access, park, company, water, civic)) sum = Math.addExact(sum, part)
        return minOf(MAXIMUM, maxOf(MINIMUM, sum))
    }
}

/**
 * One of the town growth's places (iOS `TownGrowth.Place`), with what the
 * land value reads of it: its station, the last measured day's service
 * (0 to 1,000) and the stations it reached.
 */
internal data class LandValPlace(val station: Long, val lastService: Long, val lastReached: Long)

/** A station as the land value sees it (iOS `Station`): its point, and whether it is closed (decision 77). */
internal data class LandValStation(val id: Long, val point: CityPlanPoint, val closed: Boolean = false)

/** The slice of a world land value and the company's buildings read. */
internal data class LandValWorld(
    val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
    /** The land, by ascending row and then column (iOS `Land.cells`). */
    val land: List<CityLandCell> = emptyList(),
    /** The city's buildings (iOS `CityBuildings`). */
    val buildings: BuildingSaleCityBuildings = BuildingSaleCityBuildings(),
    /** The company's buildings (iOS `GameWorld.placedBuildings`). */
    val placedBuildings: List<BuildingSalePlacedBuilding> = emptyList(),
    /** Decision 142: a city building's square is its density's. */
    val cityFootprints: Boolean = false,
    /** Decision 146: buying out by area. */
    val areaBuyOut: Boolean = false,
    /** Whether the land sets a managed company's ridership (iOS `drawsDemandFromLand`). */
    val drawsDemandFromLand: Boolean = false,
    /** The town growth's places, in its order, or `null` without town growth. */
    val townGrowth: List<LandValPlace>? = null,
    /** The stations, to look a place's station up by. */
    val stations: List<LandValStation> = emptyList(),
    /** The zoned cells, each with its zone's use (`null` for no development or reserved; iOS `Zoning`). */
    val zones: Map<CityCellPosition, CityLandUse?> = emptyMap(),
    /** iOS `Terrain.isNearWater(row:column:)`. */
    val nearWater: (row: Int, column: Int) -> Boolean = { _, _ -> false },
    /** iOS `LandLocations.factor(row:column:)`. */
    val locationFactor: (row: Int, column: Int) -> Long? = { _, _ -> null },
) {
    private val cellsByPosition: Map<CityCellPosition, CityLandCell> = land.associateBy { it.position }
    private val stationsByID: Map<Long, LandValStation> = stations.associateBy { it.id }

    /** iOS `Land.rows(in:)`. */
    val rows: Int get() = ((bounds.height + CELL_LENGTH - 1L) / CELL_LENGTH).toInt()

    /** iOS `Land.columns(in:)`. */
    val columns: Int get() = ((bounds.width + CELL_LENGTH - 1L) / CELL_LENGTH).toInt()

    /** iOS `Land.cell(row:column:)`. */
    fun cell(row: Int, column: Int): CityLandCell? = cellsByPosition[CityCellPosition(row = row, column = column)]

    fun station(id: Long): LandValStation? = stationsByID[id]

    /** iOS `WorldBounds.contains(_:)`. */
    fun contains(point: CityPlanPoint): Boolean = point.x in 0L until bounds.width && point.y in 0L until bounds.height

    companion object {
        /** iOS `Land.cellLength`: 64 m. */
        const val CELL_LENGTH: Long = 4_096L

        /** iOS `Land.cellArea`: 4,096 m², 2^24 square world units. */
        const val CELL_AREA: Long = CELL_LENGTH * CELL_LENGTH

        /** iOS `Land.catchmentRadius`: 800 m. */
        const val CATCHMENT_RADIUS: Long = 51_200L

        /** iOS `Land.cellIndex(_:)`: rounded down. */
        fun cellIndex(value: Long): Int = BuildingSaleEngine.cellIndex(value)
    }
}

/** The company's schools' and hospitals' centres (decision 361's sequel). */
internal data class LandValCivics(val schools: List<CityPlanPoint>, val hospitals: List<CityPlanPoint>)

/** The company's buildings' centres: all of them in a zoned world, and by use, parks left out (decisions 98, 728). */
internal data class LandValCompanies(val zoned: List<CityPlanPoint>, val byUse: Map<CityLandUse, List<CityPlanPoint>>)

/** The tenths the company's buildings lift a cell (at most 14), and drop it (decision 728). */
internal data class LandValIndustry(val lift: Long, val drop: Long)

/** Whether a point lies near one of the company's schools, and one of its hospitals. */
internal data class LandValNearCivics(val school: Boolean, val hospital: Boolean)

/** A station that can set a value: its ID, point, service and stations reached. */
internal data class LandValScoredStation(val id: Long, val point: CityPlanPoint, val service: Long, val reached: Long)

/** The rules of `LandValue.swift`'s `GameWorld` extension, on values. */
internal object LandValueEngine {
    // region Queries

    /** What the cell at [row], [column] is worth, or `null` outside the world. */
    fun landValue(world: LandValWorld, row: Int, column: Int): LandValue? {
        if (row !in 0 until world.rows || column !in 0 until world.columns) return null
        return landValue(world, row, column, stations(world), parks(world), companies(world), civics(world))
    }

    /** What every cell of the world is worth, by row and then column. */
    fun landValues(world: LandValWorld): List<LandValue> =
        landValues(world, rows = 0..(world.rows - 1), columns = 0..(world.columns - 1))

    /** What the cells of [rows] × [columns] are worth, by row and then column, those outside the world left out. */
    fun landValues(world: LandValWorld, rows: IntRange, columns: IntRange): List<LandValue> {
        val firstRow = maxOf(0, rows.first)
        val lastRow = minOf(world.rows - 1, rows.last)
        val firstColumn = maxOf(0, columns.first)
        val lastColumn = minOf(world.columns - 1, columns.last)
        if (firstRow > lastRow || firstColumn > lastColumn) return emptyList()
        val stations = stations(world)
        val parks = parks(world)
        val companies = companies(world)
        val civics = civics(world)
        val values = ArrayList<LandValue>((lastRow - firstRow + 1) * (lastColumn - firstColumn + 1))
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                values.add(landValue(world, row, column, stations, parks, companies, civics))
            }
        }
        return values
    }

    /** What the cells at [positions] are worth, in that order, those outside the world left out. */
    fun landValues(world: LandValWorld, positions: List<CityCellPosition>): List<LandValue> {
        val rows = world.rows
        val columns = world.columns
        val stations = stations(world)
        val parks = parks(world)
        val companies = companies(world)
        val civics = civics(world)
        return positions.mapNotNull { position ->
            if (position.row !in 0 until rows || position.column !in 0 until columns) {
                null
            } else {
                landValue(world, position.row, position.column, stations, parks, companies, civics)
            }
        }
    }

    // endregion

    // region What the values read

    /** The open stations with a measured service, in the places' order; none while the land does not set ridership. */
    fun stations(world: LandValWorld): List<LandValScoredStation> {
        val growth = world.townGrowth
        if (!world.drawsDemandFromLand || growth == null) return emptyList()
        return growth.mapNotNull { place ->
            val station = world.station(place.station)
            if (place.lastService <= 0L || station == null || station.closed) {
                null
            } else {
                LandValScoredStation(place.station, station.point, place.lastService, place.lastReached)
            }
        }
    }

    /** The middles of the parks by their row, and the centres of the company's parks by the row they lie in. */
    fun parks(world: LandValWorld): Map<Int, List<CityPlanPoint>> {
        val parks = LinkedHashMap<Int, MutableList<CityPlanPoint>>()
        for (cell in world.land) {
            if (cell.use != CityLandUse.PARK) continue
            parks.getOrPut(cell.row) { mutableListOf() }.add(middle(cell.row, cell.column))
        }
        for (building in world.placedBuildings) {
            if (building.kind != CityPlacedBuildingKind.PARK) continue
            parks.getOrPut(LandValWorld.cellIndex(building.centre.y)) { mutableListOf() }.add(building.centre)
        }
        return parks
    }

    /** The company's buildings' centres, none zoned in a world without zones; and by use, parks left out. */
    fun companies(world: LandValWorld): LandValCompanies = LandValCompanies(
        zoned = if (world.zones.isEmpty()) emptyList() else world.placedBuildings.map { it.centre },
        byUse = companyCentresByUse(world),
    )

    /** The centres of the company's buildings by their use, parks (and [excluding]) left out (decision 728). */
    fun companyCentresByUse(world: LandValWorld, excluding: Long? = null): Map<CityLandUse, List<CityPlanPoint>> {
        val byUse = LinkedHashMap<CityLandUse, MutableList<CityPlanPoint>>()
        for (building in world.placedBuildings) {
            if (building.kind.use == CityLandUse.PARK || building.id == excluding) continue
            byUse.getOrPut(building.kind.use) { mutableListOf() }.add(building.centre)
        }
        return byUse
    }

    /**
     * The tenths the company's buildings [byUse] lift land of use [target]
     * whose middle is [point] (decision 728): each use within reach once, the
     * lifts added up to [LandValueRules.INDUSTRY_MOST_TENTHS], and the drops.
     */
    fun industryTenths(point: CityPlanPoint, target: CityLandUse, byUse: Map<CityLandUse, List<CityPlanPoint>>): LandValIndustry {
        if (byUse.isEmpty()) return LandValIndustry(0L, 0L)
        val reach = LandValueRules.COMPANY_REACH * LandValueRules.COMPANY_REACH
        var lift = 0L
        var drop = 0L
        // In LandUse's order, so the sum never depends on a map's.
        for (source in CityLandUse.entries) {
            val tenths = LandValueRules.industryTenths(from = source, to = target)
            val centres = byUse[source]
            if (tenths == 0L || centres == null) continue
            val near = centres.any { centre -> isWithin(point, centre, reach) }
            if (!near) continue
            if (tenths > 0L) lift += tenths else drop += tenths
        }
        return LandValIndustry(minOf(lift, LandValueRules.INDUSTRY_MOST_TENTHS), drop)
    }

    /** The centres of the company's schools and of its hospitals (decision 361's sequel). */
    fun civics(world: LandValWorld): LandValCivics = LandValCivics(
        schools = world.placedBuildings.filter { it.kind == CityPlacedBuildingKind.SCHOOL }.map { it.centre },
        hospitals = world.placedBuildings.filter { it.kind == CityPlacedBuildingKind.HOSPITAL }.map { it.centre },
    )

    /** Whether [point] lies within [LandValueRules.CIVIC_REACH] of a school's centre, and of a hospital's. */
    fun isNearCivics(point: CityPlanPoint, civics: LandValCivics): LandValNearCivics {
        val reach = LandValueRules.CIVIC_REACH * LandValueRules.CIVIC_REACH
        fun near(centres: List<CityPlanPoint>): Boolean = centres.any { centre -> isWithin(point, centre, reach) }
        return LandValNearCivics(near(civics.schools), near(civics.hospitals))
    }

    /** What [point] is worth more near the company's schools and hospitals: several of a kind count once. */
    fun civicPremium(point: CityPlanPoint, civics: LandValCivics): Long {
        val near = isNearCivics(point, civics)
        return (if (near.school) LandValueRules.SCHOOL_PREMIUM else 0L) +
            (if (near.hospital) LandValueRules.HOSPITAL_PREMIUM else 0L)
    }

    // endregion

    // region The value of a cell

    private fun landValue(
        world: LandValWorld,
        row: Int,
        column: Int,
        stations: List<LandValScoredStation>,
        parks: Map<Int, List<CityPlanPoint>>,
        companies: LandValCompanies,
        civics: LandValCivics,
    ): LandValue {
        var base: Long
        // Decision 728: the use the uses round it lift, none for empty land.
        var use: CityLandUse? = null
        val building = world.buildings.building(row, column)
        val cell = world.cell(row, column)
        if (building != null) {
            base = LandValueRules.base(of = building.use) * LandValueRules.densityFactor(building.density) / 1_000L
            use = building.use
        } else if (cell != null) {
            base = LandValueRules.base(of = cell.use) * LandValueRules.VACANT_DENSITY_FACTOR / 1_000L
            use = cell.use
        } else {
            base = LandValueRules.VACANT_BASE * LandValueRules.VACANT_DENSITY_FACTOR / 1_000L
        }
        // Decision 1025: where the cell lies, on a map of real places.
        base = LandValueRules.located(base, world.locationFactor(row, column))
        val length = LandValWorld.CELL_LENGTH
        val x = column.toLong() * length + length / 2L
        val y = row.toLong() * length + length / 2L
        val point = CityPlanPoint(x, y)
        val reach = LandValWorld.CATCHMENT_RADIUS * LandValWorld.CATCHMENT_RADIUS
        var bestID: Long? = null
        var bestScore = 0L
        var bestReached = 0L
        for (station in stations) {
            val dx = Math.subtractExact(x, station.point.x)
            val dy = Math.subtractExact(y, station.point.y)
            val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
            if (squared >= reach) continue
            val weight = 1_000L - squared * 1_000L / reach
            val score = Math.multiplyExact(weight, station.service) / 1_000L
            // In the places' order, so a tie keeps the earlier.
            if (bestID == null || score > bestScore) {
                bestID = station.id
                bestScore = score
                bestReached = station.reached
            }
        }
        val service = Math.multiplyExact(LandValueRules.SERVICE_PREMIUM, if (bestID == null) 0L else bestScore)
        val access = Math.multiplyExact(LandValueRules.ACCESS_PREMIUM, if (bestID == null) 0L else bestReached)
        // Only the rows within the reach can hold a park near enough.
        val parkReach = LandValueRules.PARK_REACH * LandValueRules.PARK_REACH
        val parkRows = (LandValueRules.PARK_REACH / LandValWorld.CELL_LENGTH).toInt()
        val nearPark = ((row - parkRows)..(row + parkRows)).any { parkRow ->
            parks[parkRow]?.any { park -> isWithin(point, park, parkReach) } ?: false
        }
        val park = if (nearPark) LandValueRules.PARK_PREMIUM else 0L
        // Decision 98: a zoned cell near the company's buildings.
        val companyReach = LandValueRules.COMPANY_REACH * LandValueRules.COMPANY_REACH
        val nearCompany = companies.zoned.isNotEmpty() &&
            world.zones[CityCellPosition(row = row, column = column)] != null &&
            companies.zoned.any { centre -> isWithin(point, centre, companyReach) }
        // Decision 728: the uses round it, the more of the two, and the drops on top.
        val industry = use?.let { industryTenths(point, it, companies.byUse) } ?: LandValIndustry(0L, 0L)
        val company = maxOf(
            if (nearCompany) LandValueRules.COMPANY_PREMIUM else 0L,
            industry.lift * LandValueRules.INDUSTRY_PREMIUM_PER_TENTH,
        ) + industry.drop * LandValueRules.INDUSTRY_PREMIUM_PER_TENTH
        // Decision 111: by the water.
        val water = if (world.nearWater(row, column)) LandValueRules.WATER_PREMIUM else 0L
        // Decision 361's sequel: near the company's schools and hospitals.
        val civic = civicPremium(point, civics)
        return LandValue(
            value = LandValueRules.value(base, service, access, park, company, water, civic),
            base = base,
            servicePremium = service,
            accessPremium = access,
            station = bestID,
            parkPremium = park,
            companyPremium = company,
            waterPremium = water,
            civicPremium = civic,
        )
    }

    // endregion

    // region Decision 727: what the company's building's land is worth

    /**
     * What the land under [building]'s centre is worth to the company
     * (decision 727): the cell's value with its base raised to the floor of
     * the mean base of the eight cells round it, when that is more. A cell
     * the company's buildings ([building] among them) claim, and one outside
     * the world, does not count. `null` outside the world.
     */
    fun companyLandValue(world: LandValWorld, building: BuildingSalePlacedBuilding): LandValue? {
        val row = LandValWorld.cellIndex(building.centre.y)
        val column = LandValWorld.cellIndex(building.centre.x)
        if (row !in 0 until world.rows || column !in 0 until world.columns) return null
        // Decision 728: a building does not lift its own land.
        val companies = LandValCompanies(
            zoned = companies(world).zoned,
            byUse = companyCentresByUse(world, excluding = building.id),
        )
        val value = landValue(world, row, column, stations(world), parks(world), companies, civics(world))
        val rows = world.rows
        val columns = world.columns
        var sum = 0L
        var count = 0L
        for (r in (row - 1)..(row + 1)) {
            for (c in (column - 1)..(column + 1)) {
                if (r == row && c == column) continue
                if (r !in 0 until rows || c !in 0 until columns ||
                    claimsForItsLand(world, building, r, c) ||
                    CompanyBuildingsEngine.isClaimedByPlacedBuilding(world, r, c)
                ) {
                    continue
                }
                val city = world.buildings.building(r, c)
                val base = if (city != null) {
                    LandValueRules.base(of = city.use) * LandValueRules.densityFactor(city.density) / 1_000L
                } else {
                    LandValueRules.VACANT_BASE * LandValueRules.VACANT_DENSITY_FACTOR / 1_000L
                }
                // Decision 1025: each where it lies.
                sum = Math.addExact(sum, LandValueRules.located(base, world.locationFactor(r, c)))
                count += 1L
            }
        }
        if (count <= 0L || sum / count <= value.base) return value
        val base = sum / count
        return LandValue(
            value = LandValueRules.value(
                base = base,
                service = value.servicePremium,
                access = value.accessPremium,
                park = value.parkPremium,
                company = value.companyPremium,
                water = value.waterPremium,
                civic = value.civicPremium,
            ),
            base = base,
            servicePremium = value.servicePremium,
            accessPremium = value.accessPremium,
            station = value.station,
            parkPremium = value.parkPremium,
            companyPremium = value.companyPremium,
            waterPremium = value.waterPremium,
            civicPremium = value.civicPremium,
        )
    }

    /** Whether [building], placed or not, claims the cell at [row], [column] as the placed ones are asked. */
    private fun claimsForItsLand(world: LandValWorld, building: BuildingSalePlacedBuilding, row: Int, column: Int): Boolean {
        if (world.areaBuyOut) return CompanyBuildingsEngine.area(building, row, column) == LandValWorld.CELL_AREA
        return CompanyBuildingsEngine.claims(building, row, column, CompanyBuildingsEngine.cityBuildingSide(world, row, column))
    }

    // endregion

    /** iOS `LandCell.middle`. */
    fun middle(row: Int, column: Int): CityPlanPoint = CityPlanPoint(
        x = column.toLong() * LandValWorld.CELL_LENGTH + LandValWorld.CELL_LENGTH / 2L,
        y = row.toLong() * LandValWorld.CELL_LENGTH + LandValWorld.CELL_LENGTH / 2L,
    )

    private fun isWithin(point: CityPlanPoint, centre: CityPlanPoint, squaredReach: Long): Boolean {
        val dx = Math.subtractExact(point.x, centre.x)
        val dy = Math.subtractExact(point.y, centre.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) < squaredReach
    }
}
