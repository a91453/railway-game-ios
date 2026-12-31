package io.github.a91453.railwaygame

/*
 * Decision 2142 (iOS decisions 130, 173, 361, 692, 1800): selling the
 * company's placed buildings back to the city. A 1:1 port of GameCore's
 * `City/BuildingSale.swift`, with the minimal placed-building and city-building
 * value definitions it reads (`PlacedBuilding.swift`, `Building.swift`,
 * `CompanyBuildings.swift`, `Assets.swift`).
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as a [BuildingSaleWorld] snapshot and returns a new world and quote.
 * GameCore remains the one authority for a world's state; nothing in the app
 * reads this yet. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift sources.
 */

/** A point on the plan, in world units (64 units per metre, iOS `PlanPoint`). */
internal data class CityPlanPoint(
    val x: Long,
    val y: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "x" to MultiRegionJson.number(x),
        "y" to MultiRegionJson.number(y),
    )

    companion object {
        fun fromJson(json: JsonValue): CityPlanPoint {
            val members = MultiRegionJsonObject(json)
            return CityPlanPoint(x = members.long("x"), y = members.long("y"))
        }
    }
}

/** How many residents and jobs a building holds (iOS `BuildingCapacity`). */
internal data class CityBuildingCapacity(
    val residents: Long,
    val jobs: Long,
) {
    val total: Long get() = Math.addExact(residents, jobs)
}

/**
 * Every building kind the player can place (iOS `PlacedBuildingKind`,
 * decisions 92, 111, 173, 361, 684 and 1104), in exact Swift case order.
 */
internal enum class CityPlacedBuildingKind(override val rawValue: String) : MultiRegionRawValue {
    HOUSE("house"),
    SHOP("shop"),
    OFFICE("office"),
    WHARF("wharf"),
    MARINA("marina"),
    DEPARTMENT_STORE("departmentStore"),
    HOTEL("hotel"),
    AMUSEMENT_PARK("amusementPark"),
    PARK("park"),
    TEMPLE("temple"),
    SCHOOL("school"),
    HOSPITAL("hospital"),
    NIGHT_MARKET("nightMarket"),
    RAILWAY_MUSEUM("railwayMuseum"),
    MORNING_MARKET("morningMarket"),
    OFFICE_TOWER("officeTower"),
    LEISURE_FARM("leisureFarm"),
    THEATRE("theatre"),
    SPORTS_ARENA("sportsArena"),
    ;

    /** The length of a side, in world units. */
    val side: Long
        get() = when (this) {
            HOUSE -> 1_024L
            SHOP, WHARF, PARK -> 1_536L
            OFFICE, MARINA, HOTEL, TEMPLE, HOSPITAL, NIGHT_MARKET, MORNING_MARKET, OFFICE_TOWER, THEATRE -> 2_048L
            DEPARTMENT_STORE, SCHOOL, LEISURE_FARM, SPORTS_ARENA -> 3_072L
            RAILWAY_MUSEUM -> 4_096L
            AMUSEMENT_PARK -> 7_168L
        }

    /** The land use it belongs to. */
    val use: CityLandUse
        get() = when (this) {
            HOUSE -> CityLandUse.RESIDENTIAL
            SHOP, WHARF, DEPARTMENT_STORE, HOTEL, NIGHT_MARKET, MORNING_MARKET -> CityLandUse.COMMERCIAL
            OFFICE, OFFICE_TOWER -> CityLandUse.OFFICE
            SCHOOL, HOSPITAL -> CityLandUse.CIVIC
            MARINA, AMUSEMENT_PARK, TEMPLE, RAILWAY_MUSEUM, THEATRE, SPORTS_ARENA -> CityLandUse.LEISURE
            LEISURE_FARM -> CityLandUse.AGRICULTURAL
            PARK -> CityLandUse.PARK
        }

    /** Its storeys (decision 94). */
    val floors: Long
        get() = when (this) {
            HOUSE, SHOP, WHARF, MARINA, TEMPLE, RAILWAY_MUSEUM -> 2L
            SCHOOL, THEATRE, SPORTS_ARENA -> 3L
            OFFICE, HOSPITAL -> 6L
            DEPARTMENT_STORE -> 8L
            OFFICE_TOWER -> 12L
            HOTEL -> 14L
            AMUSEMENT_PARK, PARK, NIGHT_MARKET, MORNING_MARKET, LEISURE_FARM -> 1L
        }

    /** Whether it stands on the shore (decision 111). */
    val standsOnShore: Boolean
        get() = this == WHARF || this == MARINA

    /** The ground it stands on, in m². */
    val footprintArea: Long
        get() {
            val metres = side / BuildingSaleEngine.UNITS_PER_METRE
            return Math.multiplyExact(metres, metres)
        }

    /** Its total floor area, in m². */
    val floorArea: Long get() = Math.multiplyExact(footprintArea, floors)

    /** Who it holds when full (decision 74 / 94 / 361 / 684 / 1104). */
    val capacity: CityBuildingCapacity
        get() = when (this) {
            PARK, TEMPLE, SCHOOL, HOSPITAL, NIGHT_MARKET, RAILWAY_MUSEUM,
            MORNING_MARKET, OFFICE_TOWER, LEISURE_FARM, THEATRE, SPORTS_ARENA,
            -> CityBuildingCapacity(residents = 0L, jobs = 0L)
            else -> {
                val homes = BuildingSaleCityBuilding.homeEighths(use)
                CityBuildingCapacity(
                    residents = floorArea * homes / 8L / BuildingSaleCityBuilding.AREA_PER_RESIDENT,
                    jobs = floorArea * (8L - homes) / 8L / BuildingSaleCityBuilding.AREA_PER_JOB,
                )
            }
        }

    /** How many visual looks it comes in (decisions 361 and 398). */
    val looks: Int
        get() = when (this) {
            PARK, HOTEL -> 3
            TEMPLE, DEPARTMENT_STORE, SCHOOL, HOSPITAL, NIGHT_MARKET -> 2
            else -> 1
        }

    /** Whether it is a company sight (decisions 361 and 684). */
    val isSight: Boolean
        get() = this == TEMPLE || this == NIGHT_MARKET || this == RAILWAY_MUSEUM

    /** Whether it is a venue (decision 1104). */
    val isVenue: Boolean
        get() = when (this) {
            MORNING_MARKET, OFFICE_TOWER, LEISURE_FARM, THEATRE, SPORTS_ARENA -> true
            else -> false
        }

    /** Whether it trades as a subsidiary business rather than letting (decisions 173, 361, 684, 1104). */
    val isSubsidiary: Boolean
        get() = when (this) {
            DEPARTMENT_STORE, HOTEL, AMUSEMENT_PARK, TEMPLE, NIGHT_MARKET, RAILWAY_MUSEUM,
            MORNING_MARKET, OFFICE_TOWER, LEISURE_FARM, THEATRE, SPORTS_ARENA,
            -> true
            else -> false
        }

    /** Whether it brings riders of its own (decisions 533 and 1104). */
    val bringsRiders: Boolean
        get() = this == SCHOOL || this == HOSPITAL || isVenue
}

/** What kind of city building stands on a cell (iOS `BuildingKind`). */
internal enum class BuildingSaleBuildingKind(override val rawValue: String) : MultiRegionRawValue {
    CITY("city"),
    EXISTING_STOCK("existingStock"),
}

/** How tall a city building is: D1 to D4 (iOS `BuildingDensity`). */
internal enum class BuildingSaleBuildingDensity(
    val rawValue: Int,
    val floors: Long,
    val footprintSide: Long,
) {
    D1(1, 2L, 1_280L),
    D2(2, 6L, 1_792L),
    D3(3, 18L, 2_176L),
    D4(4, 40L, 2_560L),
}

/** A city building standing on one or more cells (iOS `Building`). */
internal data class BuildingSaleCityBuilding(
    val id: Long,
    val kind: BuildingSaleBuildingKind,
    val use: CityLandUse,
    val density: BuildingSaleBuildingDensity,
    val cells: List<CityCellPosition>,
) {
    /** What it holds on [cell] (iOS `Building.capacity(on:)`). */
    fun capacity(on: CityLandCell): CityBuildingCapacity {
        val table = tableCapacity(of = use, density = density)
        return when (kind) {
            BuildingSaleBuildingKind.EXISTING_STOCK -> CityBuildingCapacity(
                residents = maxOf(table.residents, on.residents),
                jobs = maxOf(table.jobs, on.jobs),
            )
            BuildingSaleBuildingKind.CITY -> if (use == CityLandUse.RESIDENTIAL) {
                CityBuildingCapacity(residents = table.residents, jobs = maxOf(table.jobs, on.jobs))
            } else {
                CityBuildingCapacity(residents = maxOf(table.residents, on.residents), jobs = table.jobs)
            }
        }
    }

    companion object {
        const val FLOOR_AREA: Long = 1_536L
        const val AREA_PER_RESIDENT: Long = 48L
        const val AREA_PER_JOB: Long = 32L

        fun homeEighths(of: CityLandUse): Long = when (of) {
            CityLandUse.RESIDENTIAL -> 7L
            CityLandUse.COMMERCIAL, CityLandUse.AGRICULTURAL -> 2L
            CityLandUse.OFFICE, CityLandUse.CIVIC, CityLandUse.LEISURE -> 1L
            CityLandUse.INDUSTRIAL, CityLandUse.PARK -> 0L
        }

        fun tableCapacity(of: CityLandUse, density: BuildingSaleBuildingDensity): CityBuildingCapacity {
            if (of == CityLandUse.PARK) return CityBuildingCapacity(residents = 0L, jobs = 0L)
            val floor = FLOOR_AREA * density.floors
            val homes = homeEighths(of)
            return CityBuildingCapacity(
                residents = floor * homes / 8L / AREA_PER_RESIDENT,
                jobs = floor * (8L - homes) / 8L / AREA_PER_JOB,
            )
        }

        fun mainCount(of: CityLandUse, residents: Long, jobs: Long): Long =
            if (of == CityLandUse.RESIDENTIAL) residents else jobs

        fun fitting(cell: CityLandCell, id: Long): BuildingSaleCityBuilding {
            val main = mainCount(of = cell.use, residents = cell.residents, jobs = cell.jobs)
            val density = BuildingSaleBuildingDensity.entries.firstOrNull { candidate ->
                val table = tableCapacity(of = cell.use, density = candidate)
                mainCount(of = cell.use, residents = table.residents, jobs = table.jobs) >= main
            }
            return BuildingSaleCityBuilding(
                id = id,
                kind = if (density == null) BuildingSaleBuildingKind.EXISTING_STOCK else BuildingSaleBuildingKind.CITY,
                use = cell.use,
                density = density ?: BuildingSaleBuildingDensity.D4,
                cells = listOf(cell.position),
            )
        }
    }
}

/** The city's buildings, ordered by ascending ID (iOS `CityBuildings`). */
internal data class BuildingSaleCityBuildings(
    val all: List<BuildingSaleCityBuilding> = emptyList(),
) {
    private val byCell: Map<CityCellPosition, BuildingSaleCityBuilding> = buildMap {
        for (building in all) {
            for (cell in building.cells) put(cell, building)
        }
    }

    val isEmpty: Boolean get() = all.isEmpty()

    fun building(row: Int, column: Int): BuildingSaleCityBuilding? = byCell[CityCellPosition(row = row, column = column)]

    /** Next ID after the last building, or `null` if [Long.MAX_VALUE] is reached. */
    val nextID: Long?
        get() {
            val last = all.lastOrNull() ?: return 1L
            return if (last.id == Long.MAX_VALUE) null else last.id + 1L
        }

    fun remove(on: Set<CityCellPosition>): BuildingSaleCityBuildings {
        val kept = all.filter { building -> building.cells.none { it in on } }
        return if (kept.size == all.size) this else BuildingSaleCityBuildings(kept)
    }

    fun append(building: BuildingSaleCityBuilding): BuildingSaleCityBuildings =
        BuildingSaleCityBuildings(all + building)

    companion object {
        fun fitting(land: List<CityLandCell>): BuildingSaleCityBuildings =
            BuildingSaleCityBuildings(
                land.mapIndexed { index, cell -> BuildingSaleCityBuilding.fitting(cell, id = index + 1L) },
            )
    }
}

/** Fixed asset record kinds (iOS `AssetRecord.Kind`) and their book life in days. */
internal enum class BuildingSaleAssetKind(
    override val rawValue: String,
    val lifeDays: Long,
) : MultiRegionRawValue {
    TRACK("track", 20L * 360L),
    STATION("station", 20L * 360L),
    TRAIN("train", 10L * 360L),
    CARS("cars", 10L * 360L),
    BUILDING("building", 30L * 360L),
    MAP_TILE("mapTile", 0L),
    SOUVENIR_SHOP("souvenirShop", 30L * 360L),
    STATION_COMMERCE("stationCommerce", 30L * 360L),
    STATION_EXPANSION("stationExpansion", 20L * 360L),
    ACQUIRED_LINE("acquiredLine", 20L * 360L),
    UNDERGROUND_MALL("undergroundMall", 30L * 360L),
    VERTICAL_LINK("verticalLink", 20L * 360L),
}

/** One fixed asset record on the company's books (iOS `AssetRecord`). */
internal data class BuildingSaleAssetRecord(
    val kind: BuildingSaleAssetKind,
    val owner: Long,
    val cost: Money,
    val depreciation: Money = Money.ZERO,
    val days: Long = 0L,
    val lifeDays: Long = kind.lifeDays,
) {
    val bookValue: Money get() = cost - depreciation
}

/** One day's capital movements, with exact `CapitalDay` JSON format (zero fields omitted). */
internal data class BuildingSaleCapitalDay(
    val day: Long,
    val depreciation: Money = Money.ZERO,
    val writeOff: Money = Money.ZERO,
    val capitalSpending: Money = Money.ZERO,
    val borrowed: Money = Money.ZERO,
    val repaid: Money = Money.ZERO,
    val saleProceeds: Money = Money.ZERO,
    val saleBookValue: Money = Money.ZERO,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "day" to MultiRegionJson.number(day),
        "depreciation" to depreciation.takeIf { it != Money.ZERO }?.toJson(),
        "writeOff" to writeOff.takeIf { it != Money.ZERO }?.toJson(),
        "capitalSpending" to capitalSpending.takeIf { it != Money.ZERO }?.toJson(),
        "borrowed" to borrowed.takeIf { it != Money.ZERO }?.toJson(),
        "repaid" to repaid.takeIf { it != Money.ZERO }?.toJson(),
        "saleProceeds" to saleProceeds.takeIf { it != Money.ZERO }?.toJson(),
        "saleBookValue" to saleBookValue.takeIf { it != Money.ZERO }?.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): BuildingSaleCapitalDay {
            val members = MultiRegionJsonObject(json)
            fun amount(key: String): Money =
                if (key in members.keys) Money.fromJson(members.value(key)) else Money.ZERO
            return BuildingSaleCapitalDay(
                day = members.long("day"),
                depreciation = amount("depreciation"),
                writeOff = amount("writeOff"),
                capitalSpending = amount("capitalSpending"),
                borrowed = amount("borrowed"),
                repaid = amount("repaid"),
                saleProceeds = amount("saleProceeds"),
                saleBookValue = amount("saleBookValue"),
            )
        }
    }
}

/** A company-placed building snapshot for [BuildingSaleEngine] (iOS `PlacedBuilding`). */
internal data class BuildingSalePlacedBuilding(
    val id: Long,
    val kind: CityPlacedBuildingKind,
    val centre: CityPlanPoint,
    val residents: Long = 0L,
    val jobs: Long = 0L,
    val buildingCost: Money = Money.ZERO,
    val landCost: Money = Money.ZERO,
    /** Subsidiary trailing 12-month profit (`books.trailingProfit`); zero for letting buildings. */
    val trailingProfit: Money = Money.ZERO,
) {
    val cost: Money get() = buildingCost + landCost
    val minX: Long get() = Math.subtractExact(centre.x, kind.side / 2L)
    val minY: Long get() = Math.subtractExact(centre.y, kind.side / 2L)
    val maxX: Long get() = Math.addExact(minX, kind.side)
    val maxY: Long get() = Math.addExact(minY, kind.side)
}

/** What selling one of the company's buildings brings in (iOS `PlacedBuildingSaleQuote`, decision 130). */
internal data class PlacedBuildingSaleQuote(
    val landRight: Money,
    val buildingBookValue: Money,
    val occupants: Long,
    val capacity: Long,
    val bookValue: Money,
    val businessValue: Money = Money.ZERO,
    val businessCapped: Boolean = false,
) {
    /** What the land brings: [BuildingSaleEngine.SALE_LAND_PERCENT] of its right, rounded down. */
    val land: Money
        get() = Money(Math.multiplyExact(landRight.amount, BuildingSaleEngine.SALE_LAND_PERCENT) / 100L)

    /**
     * What the building brings: its book value when it is at least half full,
     * else `buildingBookValue × occupants × 2 ÷ capacity` rounded down.
     */
    val building: Money
        get() {
            if (capacity <= 0L || Math.multiplyExact(occupants, 2L) >= capacity) return buildingBookValue
            return WorldRuleModifiers.share(
                buildingBookValue,
                numerator = Math.multiplyExact(occupants, 2L),
                denominator = capacity,
            )
        }

    /** How much of the building's book value the price takes, in thousandths: 1000 at half full or more. */
    val occupancyFactor: Long
        get() {
            if (capacity <= 0L) return 1_000L
            return minOf(1_000L, Math.multiplyExact(occupants, 2_000L) / capacity)
        }

    /** What the land and the building bring together (decision 130). */
    val propertyPrice: Money get() = land + building

    /** What it brings: [propertyPrice], or for a subsidiary that earns more, [businessValue] (decision 173). */
    val price: Money get() = maxOf(propertyPrice, businessValue)

    /** The gain realized, or the loss when negative: the price less the book value. */
    val gain: Money get() = price - bookValue
}

/** The slice of a world that [BuildingSaleEngine] reads and updates. */
internal data class BuildingSaleWorld(
    val managed: Boolean = true,
    val unlimitedFunds: Boolean = false,
    val clock: GameTime = GameTime.ZERO,
    val balance: Money = Money.ZERO,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val cityBuildings: Boolean = false,
    val cityFootprints: Boolean = false,
    val areaBuyOut: Boolean = false,
    val placedBuildings: List<BuildingSalePlacedBuilding> = emptyList(),
    val assets: List<BuildingSaleAssetRecord> = emptyList(),
    val capitalDays: List<BuildingSaleCapitalDay> = emptyList(),
    val misbuildRefundLedger: MisbuildRefundLedger = MisbuildRefundLedger(),
    /** Sorted by ascending `(row, column)`. */
    val land: List<CityLandCell> = emptyList(),
    val buildings: BuildingSaleCityBuildings = BuildingSaleCityBuildings(),
    val water: Set<CityCellPosition> = emptySet(),
) {
    fun placedBuilding(id: Long): BuildingSalePlacedBuilding? = placedBuildings.firstOrNull { it.id == id }

    fun landCell(row: Int, column: Int): CityLandCell? {
        val index = firstLandIndex(row, column)
        return if (index < land.size && land[index].row == row && land[index].column == column) land[index] else null
    }

    fun isWater(row: Int, column: Int): Boolean = CityCellPosition(row = row, column = column) in water

    internal fun firstLandIndex(row: Int, column: Int): Int {
        var low = 0
        var high = land.size
        while (low < high) {
            val mid = (low + high) ushr 1
            val cell = land[mid]
            if (cell.row < row || (cell.row == row && cell.column < column)) {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }
}

/** Why a building sale is refused (iOS `GameError.unknownPlacedBuilding`). */
internal sealed interface BuildingSaleRefusal {
    data class UnknownPlacedBuilding(val id: Long) : BuildingSaleRefusal
}

/** Result of a building sale command. */
internal sealed interface BuildingSaleResult<out T> {
    data class Done<out T>(val value: T) : BuildingSaleResult<T>

    data class Refused(val reason: BuildingSaleRefusal) : BuildingSaleResult<Nothing>
}

/** Updated world and realized quote after selling a placed building. */
internal data class BuildingSaleChange(
    val world: BuildingSaleWorld,
    val quote: PlacedBuildingSaleQuote,
)

/** Pure-value rules for quoting, selling and handing over company buildings (iOS `BuildingSale.swift`). */
internal object BuildingSaleEngine {
    /** What a sale pays for the right to use the land, in hundredths (iOS `PlacedBuildingRules.saleLandPercent`). */
    const val SALE_LAND_PERCENT: Long = 95L

    /** Business-value multiple of trailing 12-month profit (iOS `SubsidiaryRules.saleProfitMultiple`). */
    const val SALE_PROFIT_MULTIPLE: Long = 6L

    /** Depreciation life of a building asset in days: 30 book years of 360 days. */
    const val BUILDING_ASSET_LIFE_DAYS: Long = 30L * 360L

    /** A land cell's side in world units: 64 m (iOS `Land.cellLength`). */
    const val CELL_LENGTH: Long = 4_096L

    /** A land cell's ground in square world units: 4,096 m² (iOS `Land.cellArea`). */
    const val CELL_AREA: Long = CELL_LENGTH * CELL_LENGTH

    /** Maximum residents or jobs on one cell (iOS `Land.maximumPerCell`). */
    const val MAXIMUM_PER_CELL: Long = 100_000L

    /** Building clearance in world units: 2 m (iOS `PlacedBuildingRules.clearance`). */
    const val CLEARANCE: Long = 128L

    /** Default city building square side in world units: 40 m (iOS `PlacedBuildingRules.cityBuildingSide`). */
    const val CITY_BUILDING_SIDE: Long = 2_560L

    /** World units per metre (iOS `WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L

    /** Maximum accrued capital-day figure (iOS `GameWorld.maximumAccrued`): 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** Days of capital movements kept (iOS `CompanyAccounts.keptCapitalDays`). */
    const val KEPT_CAPITAL_DAYS: Long = 732L

    /** Cell index of world coordinate [value], rounded down (iOS `Land.cellIndex`). */
    fun cellIndex(value: Long): Int {
        val floor = if (value >= 0L) value / CELL_LENGTH else -((-value + CELL_LENGTH - 1L) / CELL_LENGTH)
        return floor.toInt()
    }

    /**
     * What selling the company's building [id] brings in now (decision 130), or
     * `null` if it does not exist.
     *
     * [landValueOf] supplies `landTerms(of: building).value` (cents/m²) given
     * the building and the active placed-building list. For a zero-capacity
     * building (park, temple, school, hospital, night market, museum, venue),
     * [landValueOf] receives the placed buildings with [id] removed so it does
     * not pay for its own premium (decision 361's sequel).
     */
    fun saleQuote(
        world: BuildingSaleWorld,
        id: Long,
        landValueOf: (building: BuildingSalePlacedBuilding, placedBuildings: List<BuildingSalePlacedBuilding>) -> Long,
    ): PlacedBuildingSaleQuote? {
        val building = world.placedBuilding(id) ?: return null
        val capacity = building.kind.capacity
        val totalCapacity = capacity.total
        val occupants = Math.addExact(building.residents, building.jobs)
        if (!world.managed) {
            return PlacedBuildingSaleQuote(
                landRight = Money.ZERO,
                buildingBookValue = Money.ZERO,
                occupants = occupants,
                capacity = totalCapacity,
                bookValue = Money.ZERO,
            )
        }
        val activeBuildings = if (totalCapacity == 0L) {
            world.placedBuildings.filterNot { it.id == id }
        } else {
            world.placedBuildings
        }
        val value = landValueOf(building, activeBuildings)
        val record = world.assets.firstOrNull { it.kind == BuildingSaleAssetKind.BUILDING && it.owner == id }
        val buildingBookValue = if (record != null) {
            val written = WorldRuleModifiers.share(
                building.buildingCost,
                numerator = record.days,
                denominator = record.lifeDays,
            )
            minOf(record.bookValue, building.buildingCost - written)
        } else {
            Money.ZERO
        }
        val landRight = world.ruleModifiers.constructionCost(
            Money(Math.multiplyExact(building.kind.footprintArea, value)),
        )
        val earned = if (building.kind.isSubsidiary) {
            Money(Math.multiplyExact(maxOf(0L, building.trailingProfit.amount), SALE_PROFIT_MULTIPLE))
        } else {
            Money.ZERO
        }
        val anew = maxOf(building.cost, building.buildingCost + landRight)
        return PlacedBuildingSaleQuote(
            landRight = landRight,
            buildingBookValue = buildingBookValue,
            occupants = occupants,
            capacity = totalCapacity,
            bookValue = record?.bookValue ?: Money.ZERO,
            businessValue = minOf(earned, anew),
            businessCapped = earned > anew,
        )
    }

    /**
     * Sells the company's building [id] (decision 130): removes it, clears its
     * misbuild-refund entry, removes its asset record and books proceeds/book
     * value in management mode, and hands its people over to the city.
     */
    fun sellPlacedBuilding(
        world: BuildingSaleWorld,
        id: Long,
        landValueOf: (building: BuildingSalePlacedBuilding, placedBuildings: List<BuildingSalePlacedBuilding>) -> Long,
    ): BuildingSaleResult<BuildingSaleChange> {
        val building = world.placedBuilding(id)
        val quote = saleQuote(world, id, landValueOf)
        if (building == null || quote == null) {
            return BuildingSaleResult.Refused(BuildingSaleRefusal.UnknownPlacedBuilding(id))
        }
        val withoutBuilding = world.copy(
            placedBuildings = world.placedBuildings.filterNot { it.id == id },
            misbuildRefundLedger = world.misbuildRefundLedger.forget(MisbuildRefundLedger.Kind.BUILDING, owner = id),
        )
        val afterAsset = sellAsset(withoutBuilding, kind = BuildingSaleAssetKind.BUILDING, owner = id, price = quote.price)
        val afterHandOver = handOverToCity(afterAsset, building)
        return BuildingSaleResult.Done(BuildingSaleChange(world = afterHandOver, quote = quote))
    }

    /**
     * The cell of land a sold [building]'s people move to (iOS `handOverCell(of:)`).
     * Assumes [building] has already been removed from [world.placedBuildings].
     */
    fun handOverCell(world: BuildingSaleWorld, building: BuildingSalePlacedBuilding): CityCellPosition? {
        fun takes(row: Int, column: Int): Boolean {
            if (world.isWater(row, column)) return false
            val position = CityCellPosition(row = row, column = column)
            val existing = world.landCell(row, column)
            val side = if (existing != null) {
                val merged = handedOver(building, onto = existing)
                val stands = world.cityBuildings && world.buildings.building(row, column) != null
                if (stands && cityBuildingStays(world, on = merged)) {
                    cityBuildingSide(world, row = row, column = column)
                } else {
                    cityBuildingSide(world, cell = merged)
                }
            } else {
                cityBuildingSide(world, cell = handedOver(building, onto = position))
            }
            return !isClaimedByPlacedBuilding(world, row = row, column = column, side = side)
        }
        val centre = CityCellPosition(row = cellIndex(building.centre.y), column = cellIndex(building.centre.x))
        if (takes(centre.row, centre.column)) return centre
        val firstRow = cellIndex(building.minY)
        val lastRow = cellIndex(Math.subtractExact(building.maxY, 1L))
        val firstColumn = cellIndex(building.minX)
        val lastColumn = cellIndex(Math.subtractExact(building.maxX, 1L))
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                if (takes(row, column)) return CityCellPosition(row = row, column = column)
            }
        }
        return null
    }

    /**
     * Hands a sold [building] over to the city (iOS `handOverToCity(_:)`).
     * Assumes [building] has already been removed from [world.placedBuildings].
     */
    fun handOverToCity(world: BuildingSaleWorld, building: BuildingSalePlacedBuilding): BuildingSaleWorld {
        if (Math.addExact(building.residents, building.jobs) <= 0L) return world
        val position = handOverCell(world, building) ?: return world
        val existing = world.landCell(position.row, position.column)
            ?: return addLand(world, handedOver(building, onto = position))
        val merged = handedOver(building, onto = existing)
        var nextBuildings = world.buildings
        if (!cityBuildingStays(world, on = merged)) {
            val id = nextBuildings.nextID ?: return world
            nextBuildings = nextBuildings
                .remove(on = setOf(position))
                .append(BuildingSaleCityBuilding.fitting(merged, id = id))
        }
        val index = world.land.indexOfFirst { it.position == position }
        if (index < 0) return world.copy(buildings = nextBuildings)
        val updatedLand = world.land.toMutableList().also { it[index] = merged }
        return world.copy(land = updatedLand, buildings = nextBuildings)
    }

    /** Side of the square a city building stands on at `(row, column)` (iOS `cityBuildingSide(row:column:)`). */
    fun cityBuildingSide(world: BuildingSaleWorld, row: Int, column: Int): Long {
        if (!world.cityFootprints) return CITY_BUILDING_SIDE
        world.buildings.building(row, column)?.let { return it.density.footprintSide }
        world.landCell(row, column)?.let { return cityBuildingSide(world, cell = it) }
        return BuildingSaleBuildingDensity.D1.footprintSide
    }

    /** Side of the square of the city building fitted to [cell] (iOS `cityBuildingSide(for:)`). */
    fun cityBuildingSide(world: BuildingSaleWorld, cell: CityLandCell): Long {
        if (!world.cityFootprints) return CITY_BUILDING_SIDE
        return BuildingSaleCityBuilding.fitting(cell, id = 1L).density.footprintSide
    }

    /** Ground [building]'s square shares with cell `(row, column)`, in square world units. */
    fun area(building: BuildingSalePlacedBuilding, row: Int, column: Int): Long {
        val minX = column.toLong() * CELL_LENGTH
        val minY = row.toLong() * CELL_LENGTH
        val width = minOf(building.maxX, minX + CELL_LENGTH) - maxOf(building.minX, minX)
        val height = minOf(building.maxY, minY + CELL_LENGTH) - maxOf(building.minY, minY)
        return if (width > 0L && height > 0L) Math.multiplyExact(width, height) else 0L
    }

    /** Whether [building] claims the city building square of width [side] centered in `(row, column)`. */
    fun claims(building: BuildingSalePlacedBuilding, row: Int, column: Int, side: Long): Boolean {
        val inset = (CELL_LENGTH - side) / 2L
        val minX = column.toLong() * CELL_LENGTH + inset
        val minY = row.toLong() * CELL_LENGTH + inset
        val maxX = minX + side
        val maxY = minY + side
        return building.minX - CLEARANCE < maxX &&
            minX < building.maxX + CLEARANCE &&
            building.minY - CLEARANCE < maxY &&
            minY < building.maxY + CLEARANCE
    }

    /** Whether any remaining company building claims cell `(row, column)` (iOS `isClaimedByPlacedBuilding`). */
    fun isClaimedByPlacedBuilding(
        world: BuildingSaleWorld,
        row: Int,
        column: Int,
        side: Long? = null,
    ): Boolean {
        if (world.placedBuildings.isEmpty()) return false
        if (world.areaBuyOut) {
            val covered = minOf(
                CELL_AREA,
                world.placedBuildings.fold(0L) { sum, other -> Math.addExact(sum, area(other, row, column)) },
            )
            return covered == CELL_AREA
        }
        val resolvedSide = side ?: cityBuildingSide(world, row = row, column = column)
        return world.placedBuildings.any { claims(it, row = row, column = column, side = resolvedSide) }
    }

    /** Whether the standing city building on [on]'s cell stays after merging (iOS `cityBuildingStays(on:)`). */
    fun cityBuildingStays(world: BuildingSaleWorld, on: CityLandCell): Boolean {
        if (!world.cityBuildings) return true
        val standing = world.buildings.building(on.row, on.column) ?: return true
        val holds = standing.capacity(on = on)
        return standing.use == on.use &&
            BuildingSaleCityBuilding.mainCount(on.use, holds.residents, holds.jobs) >=
            BuildingSaleCityBuilding.mainCount(on.use, on.residents, on.jobs)
    }

    private fun handedOver(building: BuildingSalePlacedBuilding, onto: CityCellPosition): CityLandCell =
        CityLandCell(
            row = onto.row,
            column = onto.column,
            use = building.kind.use,
            residents = building.residents,
            jobs = building.jobs,
        )

    private fun handedOver(building: BuildingSalePlacedBuilding, onto: CityLandCell): CityLandCell =
        onto.with(
            use = if (onto.use == CityLandUse.PARK) building.kind.use else onto.use,
            residents = minOf(MAXIMUM_PER_CELL, Math.addExact(onto.residents, building.residents)),
            jobs = minOf(MAXIMUM_PER_CELL, Math.addExact(onto.jobs, building.jobs)),
        )

    private fun addLand(world: BuildingSaleWorld, cell: CityLandCell): BuildingSaleWorld {
        var nextBuildings = world.buildings
        if (world.cityBuildings) {
            val id = nextBuildings.nextID ?: return world
            nextBuildings = nextBuildings.append(BuildingSaleCityBuilding.fitting(cell, id = id))
        }
        val insertAt = world.firstLandIndex(cell.row, cell.column)
        val updatedLand = world.land.toMutableList().also { it.add(insertAt, cell) }
        return world.copy(land = updatedLand, buildings = nextBuildings)
    }

    private fun sellAsset(
        world: BuildingSaleWorld,
        kind: BuildingSaleAssetKind,
        owner: Long,
        price: Money,
    ): BuildingSaleWorld {
        var sold = Money.ZERO
        val keptAssets = mutableListOf<BuildingSaleAssetRecord>()
        for (record in world.assets) {
            if (record.kind == kind && record.owner == owner) {
                sold += record.bookValue
            } else {
                keptAssets.add(record)
            }
        }
        if (!world.managed) return world.copy(assets = keptAssets)
        require(price >= Money.ZERO) { "earn(_:) requires a non-negative amount" }
        val nextBalance = if (world.unlimitedFunds) world.balance else world.balance + price
        val day = GameTime.floorDivide(world.clock.seconds, GameTime.SECONDS_PER_DAY)
        val nextCapital = bookCapital(world.capitalDays, day) { entry ->
            entry.copy(
                saleProceeds = entry.saleProceeds + price,
                saleBookValue = entry.saleBookValue + sold,
            )
        }
        return world.copy(
            balance = nextBalance,
            assets = keptAssets,
            capitalDays = nextCapital,
        )
    }

    private fun bookCapital(
        days: List<BuildingSaleCapitalDay>,
        day: Long,
        change: (BuildingSaleCapitalDay) -> BuildingSaleCapitalDay,
    ): List<BuildingSaleCapitalDay> {
        val list = days.toMutableList()
        val existingIndex = list.indexOfFirst { it.day == day }
        val index = if (existingIndex >= 0) {
            existingIndex
        } else {
            val insertAt = list.indexOfFirst { it.day > day }.let { if (it >= 0) it else list.size }
            list.add(insertAt, BuildingSaleCapitalDay(day = day))
            insertAt
        }
        val updated = change(list[index])
        val limit = Money(MAXIMUM_ACCRUED)
        list[index] = updated.copy(
            depreciation = minOf(updated.depreciation, limit),
            writeOff = minOf(updated.writeOff, limit),
            capitalSpending = minOf(updated.capitalSpending, limit),
            borrowed = minOf(updated.borrowed, limit),
            repaid = minOf(updated.repaid, limit),
            saleProceeds = minOf(updated.saleProceeds, limit),
            saleBookValue = minOf(updated.saleBookValue, limit),
        )
        return list.filter { it.day > day - KEPT_CAPITAL_DAYS }
    }
}
