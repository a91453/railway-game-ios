package io.github.a91453.railwaygame

/*
 * Decision 2156 (iOS decisions 94, 95, 142, 146, 147, 173, 499, 727, 736,
 * 1800): the company's buildings. A 1:1 port of GameCore's
 * `City/CompanyBuildings.swift`: what placing one costs (its floor, the right
 * to use its land and buying out the city's buildings in its way, by claim or
 * by area), what the city's buildings claim, the day's rent, upkeep and land
 * tax, demolishing, filling with residents and jobs at midnight, and the
 * night's property row.
 *
 * Pure values, whole numbers only: what Swift reads and mutates on
 * `GameWorld`, this takes as a [CompanyBldgWorld] snapshot and returns new
 * values. Land values come from [LandValueEngine] on the same snapshot. What
 * the Swift file only calls into other files for (`demolishAsset`,
 * `refreshLandDemand`, `settleSubsidiaries`) is reported for the caller, not
 * done here. GameCore remains the one authority; nothing in the app reads this
 * yet. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift sources.
 */

/** The numbers of the company's buildings (iOS `PlacedBuildingRules`, decisions 94, 95, 142). */
internal object CompanyBldgRules {
    /** What a m² of floor costs to build: NT$120 (decision 499). */
    val FLOOR_COST: Money = Money(12_000L)

    /** The day's upkeep in ten-thousandths of the building's cost, rounded up. */
    const val UPKEEP_BASIS_POINTS: Long = 2L

    /** The day's land tax in ten-thousandths of what the land's use cost, rounded half up. */
    const val TAX_BASIS_POINTS: Long = 1L

    /** What demolishing costs, in hundredths of what the building cost. */
    const val DEMOLITION_PERCENT: Long = 10L

    /** How fast a building fills each midnight, in thousandths of its capacity, and empties without service. */
    const val FILL_BASE: Long = 20L
    const val FILL_BY_SERVICE: Long = 80L
    const val EMPTYING: Long = 20L

    /** The side of the square a city building stands on, in the middle of its cell: 40 m. */
    const val CITY_BUILDING_SIDE: Long = 2_560L

    /** With the city's footprints (decision 142), a density's square: 20, 28, 34 and 40 m. */
    fun cityBuildingSide(of: BuildingSaleBuildingDensity): Long = when (of) {
        BuildingSaleBuildingDensity.D1 -> 1_280L
        BuildingSaleBuildingDensity.D2 -> 1_792L
        BuildingSaleBuildingDensity.D3 -> 2_176L
        BuildingSaleBuildingDensity.D4 -> CITY_BUILDING_SIDE
    }

    /** What buying out a city building costs, in hundredths of its value. */
    const val BUY_OUT_PERCENT: Long = 120L

    /** How close track and buildings may come: 2 m (iOS `PlacedBuildingRules.clearance`, PlacedBuilding.swift). */
    const val CLEARANCE: Long = 128L

    /** iOS `WorldCoordinate.unitsPerMetre`. */
    const val UNITS_PER_METRE: Long = 64L
}

/** What placing a building costs a managed company (iOS `PlacedBuildingQuote`, decision 94). */
internal data class CompanyBldgQuote(
    /** The building: its floor at [CompanyBldgRules.FLOOR_COST]. */
    val building: Money,
    /** The right to use the land: the company land value under its centre by its footprint. */
    val land: Money,
    /** Buying out the city's buildings it claims, or the shares of the cells it covers. */
    val buyOut: Money = Money.ZERO,
    /** The cells whose city buildings it buys out and pulls down, by row and then column. */
    val cleared: List<CityCellPosition> = emptyList(),
) {
    val total: Money get() = building + land + buyOut
}

/** A cell of land a building's square covers part of, with the square world units it covers (decision 146). */
internal data class CompanyBldgShare(val cell: CityLandCell, val area: Long)

/** The land value under a building's centre and the station service there (the land value's `S`). */
internal data class CompanyBldgLandTerms(val value: Long, val service: Long)

/** The day's upkeep of a building and the tax on its land. */
internal data class CompanyBldgUpkeep(val upkeep: Money, val tax: Money)

/** The kinds of ledger row the company's buildings write (iOS `LedgerEntry.Kind`, those cases only). */
internal enum class CompanyBldgLedgerKind(override val rawValue: String) : MultiRegionRawValue {
    DAILY_PROPERTY("dailyProperty"),
    BUILDING_DEMOLITION("buildingDemolition"),
}

/** The items of their breakdowns (iOS `LedgerItem`, those cases only). */
internal enum class CompanyBldgLedgerItem(override val rawValue: String) : MultiRegionRawValue {
    PROPERTY_RENT("propertyRent"),
    PROPERTY_UPKEEP("propertyUpkeep"),
    PROPERTY_TAX("propertyTax"),
    PROPERTY_DEMOLITION("propertyDemolition"),
}

/** One line of a row's breakdown (iOS `LedgerLine`). */
internal data class CompanyBldgLedgerLine(val item: CompanyBldgLedgerItem, val amount: Money) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("item" to item.toJson(), "amount" to amount.toJson())
}

/** A row for the company's books (iOS `LedgerEntry`), and the day it is booked on. */
internal data class CompanyBldgLedgerRow(
    val kind: CompanyBldgLedgerKind,
    val time: GameTime,
    val amount: Money,
    val breakdown: List<CompanyBldgLedgerLine>,
    val day: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "time" to MultiRegionJson.number(time.seconds),
        "amount" to amount.toJson(),
        "breakdown" to MultiRegionJson.array(breakdown),
    )
}

/** The slice of a world the company's buildings read and move. */
internal data class CompanyBldgWorld(
    /** The land, the city's and the company's buildings, and what land value reads. */
    val city: LandValWorld = LandValWorld(),
    /** iOS `accounts.mode == .management`. */
    val managed: Boolean = true,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    /** Decision 736: the land is taxed once a year instead of each day. */
    val annualTaxes: Boolean = false,
    val balance: Money = Money.ZERO,
    val unlimitedFunds: Boolean = false,
    val clock: GameTime = GameTime.ZERO,
    val misbuildRefundLedger: MisbuildRefundLedger = MisbuildRefundLedger(),
) {
    val placedBuildings: List<BuildingSalePlacedBuilding> get() = city.placedBuildings

    /** iOS `GameEconomy.canAfford(_:)`. */
    fun canAfford(amount: Money): Boolean = unlimitedFunds || amount <= Money.ZERO || amount <= balance

    /** iOS `GameWorld.dayIndex(of:)`. */
    fun dayIndex(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    fun withPlacedBuildings(buildings: List<BuildingSalePlacedBuilding>): CompanyBldgWorld =
        copy(city = city.copy(placedBuildings = buildings))
}

/** Why a command on the company's buildings is refused (iOS `GameError`, those cases only). */
internal sealed interface CompanyBldgRefusal {
    data class UnknownPlacedBuilding(val id: Long) : CompanyBldgRefusal

    data class InsufficientFunds(val required: Money, val available: Money) : CompanyBldgRefusal
}

/** What pulling the company's buildings down leaves. */
internal data class CompanyBldgClearing(
    /** The world without them, the fees settled. */
    val world: CompanyBldgWorld,
    /** The fee rows written, in order. */
    val rows: List<CompanyBldgLedgerRow>,
    /** Whose building assets the caller demolishes next (iOS `demolishAsset(.building, owner:)`), in order. */
    val demolishedOwners: List<Long>,
    /** Whether the caller refreshes the land's demand (iOS `refreshLandDemand()`). */
    val refreshesLandDemand: Boolean,
)

/** The result of a command on the company's buildings. */
internal sealed interface CompanyBldgResult<out T> {
    data class Done<out T>(val value: T) : CompanyBldgResult<T>

    data class Refused(val reason: CompanyBldgRefusal) : CompanyBldgResult<Nothing>
}

/** The rules of `CompanyBuildings.swift`'s `GameWorld` extension, on values. */
internal object CompanyBuildingsEngine {
    // region Queries

    /** What placing a building of [kind] centred on [centre] costs now, or `null` outside the world. Free play pays nothing. */
    fun placedBuildingQuote(world: CompanyBldgWorld, kind: CityPlacedBuildingKind, centre: CityPlanPoint): CompanyBldgQuote? {
        if (!world.city.contains(centre)) return null
        val candidate = BuildingSalePlacedBuilding(id = 0L, kind = kind, centre = centre)
        val cleared = if (world.city.areaBuyOut) emptyList() else cityCells(world.city, candidate)
        if (!world.managed) {
            return CompanyBldgQuote(building = Money.ZERO, land = Money.ZERO, cleared = cleared.map { it.position })
        }
        // Decision 727: the land round it counts as well.
        val value = LandValueEngine.companyLandValue(world.city, candidate)?.value ?: 0L
        val buyOut = if (world.city.areaBuyOut) {
            cityShares(world.city, candidate).fold(Money.ZERO) { sum, share -> sum + buyOutPrice(world, share.cell, share.area) }
        } else {
            cleared.fold(Money.ZERO) { sum, cell -> sum + buyOutPrice(world, cell) }
        }
        val rules = world.ruleModifiers
        return CompanyBldgQuote(
            building = rules.constructionCost(Money(Math.multiplyExact(kind.floorArea, CompanyBldgRules.FLOOR_COST.amount))),
            land = rules.constructionCost(Money(Math.multiplyExact(kind.footprintArea, value))),
            buyOut = rules.constructionCost(buyOut),
            cleared = cleared.map { it.position },
        )
    }

    /** The cells of land [building]'s square covers part of, by row and then column, each with the area covered. */
    fun cityShares(world: LandValWorld, building: BuildingSalePlacedBuilding): List<CompanyBldgShare> {
        val firstRow = LandValWorld.cellIndex(building.minY)
        val lastRow = LandValWorld.cellIndex(building.maxY - 1L)
        val firstColumn = LandValWorld.cellIndex(building.minX)
        val lastColumn = LandValWorld.cellIndex(building.maxX - 1L)
        val shares = mutableListOf<CompanyBldgShare>()
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                val area = area(building, row, column)
                val cell = world.cell(row, column)
                if (area > 0L && cell != null) shares.add(CompanyBldgShare(cell, area))
            }
        }
        return shares
    }

    /** The ground [building]'s square shares with the cell at [row], [column], in square world units. */
    fun area(building: BuildingSalePlacedBuilding, row: Int, column: Int): Long {
        val length = LandValWorld.CELL_LENGTH
        val minX = column.toLong() * length
        val minY = row.toLong() * length
        val width = minOf(building.maxX, minX + length) - maxOf(building.minX, minX)
        val height = minOf(building.maxY, minY + length) - maxOf(building.minY, minY)
        return if (width > 0L && height > 0L) width * height else 0L
    }

    /** The ground of the cell at [row], [column] the company's buildings cover: at most a cell's. */
    fun coveredArea(world: LandValWorld, row: Int, column: Int): Long {
        if (world.placedBuildings.isEmpty()) return 0L
        val sum = world.placedBuildings.fold(0L) { total, building -> Math.addExact(total, area(building, row, column)) }
        return minOf(LandValWorld.CELL_AREA, sum)
    }

    /** The ground of every cell the company's buildings cover part of (not capped, as Swift's). */
    fun coveredAreas(world: LandValWorld): Map<CityCellPosition, Long> {
        val covered = LinkedHashMap<CityCellPosition, Long>()
        for (building in world.placedBuildings) {
            for (row in LandValWorld.cellIndex(building.minY)..LandValWorld.cellIndex(building.maxY - 1L)) {
                for (column in LandValWorld.cellIndex(building.minX)..LandValWorld.cellIndex(building.maxX - 1L)) {
                    val position = CityCellPosition(row = row, column = column)
                    covered[position] = Math.addExact(covered[position] ?: 0L, area(building, row, column))
                }
            }
        }
        return covered
    }

    /**
     * The cells of land whose city building [building] claims (decision 95),
     * by row and then column: their middle square shares ground with
     * [building]'s square grown by the clearance (touching does not).
     */
    fun cityCells(world: LandValWorld, building: BuildingSalePlacedBuilding): List<CityLandCell> {
        val c = CompanyBldgRules.CLEARANCE
        val firstRow = LandValWorld.cellIndex(building.minY - c)
        val lastRow = LandValWorld.cellIndex(building.maxY + c)
        val firstColumn = LandValWorld.cellIndex(building.minX - c)
        val lastColumn = LandValWorld.cellIndex(building.maxX + c)
        val cells = mutableListOf<CityLandCell>()
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                val cell = world.cell(row, column) ?: continue
                if (claims(building, row, column, cityBuildingSide(world, row, column))) cells.add(cell)
            }
        }
        return cells
    }

    /** The side of the city building's square on the cell at [row], [column] (decisions 95, 142). */
    fun cityBuildingSide(world: LandValWorld, row: Int, column: Int): Long {
        if (!world.cityFootprints) return CompanyBldgRules.CITY_BUILDING_SIDE
        val building = world.buildings.building(row, column)
        if (building != null) return CompanyBldgRules.cityBuildingSide(of = building.density)
        val cell = world.cell(row, column)
        if (cell != null) return cityBuildingSide(world, cell)
        return CompanyBldgRules.cityBuildingSide(of = BuildingSaleBuildingDensity.D1)
    }

    /** The side of the square of the building the city would put up on [cell]. */
    fun cityBuildingSide(world: LandValWorld, cell: CityLandCell): Long {
        if (!world.cityFootprints) return CompanyBldgRules.CITY_BUILDING_SIDE
        return CompanyBldgRules.cityBuildingSide(of = BuildingSaleCityBuilding.fitting(cell, id = 1L).density)
    }

    /** Whether [building] claims the city building of the cell at [row], [column] whose square is [side] across. */
    fun claims(building: BuildingSalePlacedBuilding, row: Int, column: Int, side: Long): Boolean {
        val c = CompanyBldgRules.CLEARANCE
        val inset = (LandValWorld.CELL_LENGTH - side) / 2L
        val minX = column.toLong() * LandValWorld.CELL_LENGTH + inset
        val minY = row.toLong() * LandValWorld.CELL_LENGTH + inset
        val maxX = minX + side
        val maxY = minY + side
        return building.minX - c < maxX && minX < building.maxX + c && building.minY - c < maxY && minY < building.maxY + c
    }

    /**
     * Whether one of the company's buildings claims the cell at [row],
     * [column]: by its square of [side] (or the cell's), or buying out by
     * area (decision 146), only a cell they cover whole.
     */
    fun isClaimedByPlacedBuilding(world: LandValWorld, row: Int, column: Int, side: Long? = null): Boolean {
        if (world.placedBuildings.isEmpty()) return false
        if (world.areaBuyOut) return coveredArea(world, row, column) == LandValWorld.CELL_AREA
        val square = side ?: cityBuildingSide(world, row, column)
        return world.placedBuildings.any { claims(it, row, column, square) }
    }

    /** Whether the city building on [position] cannot be raised: its next density's square would reach a company building. */
    fun raiseIsBlocked(world: LandValWorld, position: CityCellPosition): Boolean {
        if (!world.cityFootprints || world.areaBuyOut || world.placedBuildings.isEmpty()) return false
        val building = world.buildings.building(position.row, position.column) ?: return false
        val next = BuildingSaleBuildingDensity.entries.firstOrNull { it.rawValue == building.density.rawValue + 1 } ?: return false
        return isClaimedByPlacedBuilding(world, position.row, position.column, CompanyBldgRules.cityBuildingSide(of = next))
    }

    /**
     * What buying out the city building on [cell] costs a managed company
     * (decisions 95, 147): [CompanyBldgRules.BUY_OUT_PERCENT] of its floor and
     * its square's land at the cell's land value.
     */
    fun buyOutPrice(world: CompanyBldgWorld, cell: CityLandCell): Money {
        if (!world.managed) return Money.ZERO
        val city = world.city
        val density = city.buildings.building(cell.row, cell.column)?.density
            ?: BuildingSaleCityBuilding.fitting(cell, id = 1L).density
        val ground: Long
        val storey: Long
        val coverage = cell.coverage
        if (coverage != null) {
            ground = LandValWorld.CELL_AREA / (CompanyBldgRules.UNITS_PER_METRE * CompanyBldgRules.UNITS_PER_METRE) * coverage / 100L
            storey = ground
        } else {
            val side = cityBuildingSide(city, cell.row, cell.column) / CompanyBldgRules.UNITS_PER_METRE
            ground = side * side
            storey = BuildingSaleCityBuilding.FLOOR_AREA
        }
        val floor = if (cell.use == CityLandUse.PARK) 0L else Math.multiplyExact(storey, density.floors)
        val value = LandValueEngine.landValue(city, cell.row, cell.column)?.value ?: 0L
        val worth = Math.addExact(
            Math.multiplyExact(floor, CompanyBldgRules.FLOOR_COST.amount),
            Math.multiplyExact(ground, value),
        )
        return Money(Math.multiplyExact(worth, CompanyBldgRules.BUY_OUT_PERCENT) / 100L)
    }

    /** What buying out [covered] square world units of [cell] costs (decision 146): that share, rounded down. */
    fun buyOutPrice(world: CompanyBldgWorld, cell: CityLandCell, covered: Long): Money {
        val whole = buyOutPrice(world, cell).amount
        // The cell's area is 2^24: split the price so its product stays inside 64 bits.
        val high = whole / LandValWorld.CELL_AREA
        val low = whole % LandValWorld.CELL_AREA
        return Money(Math.addExact(Math.multiplyExact(high, covered), Math.multiplyExact(low, covered) / LandValWorld.CELL_AREA))
    }

    /** The company's buildings, in their order, that track along [points] would run through (decision 95). */
    fun placedBuildingsInTheWayOf(world: LandValWorld, points: List<CityPlanPoint>): List<BuildingSalePlacedBuilding> =
        world.placedBuildings.filter { lineComesNear(points, it) }

    /** What clearing [cleared] costs: each one's [demolitionCost]. */
    fun clearingCost(world: CompanyBldgWorld, cleared: List<BuildingSalePlacedBuilding>): Money =
        cleared.fold(Money.ZERO) { sum, building -> sum + demolitionCost(world, building) }

    /** The company land value under [building]'s centre (decision 727) and the station service there. */
    fun landTerms(world: LandValWorld, building: BuildingSalePlacedBuilding): CompanyBldgLandTerms {
        val value = LandValueEngine.companyLandValue(world, building)
        return CompanyBldgLandTerms(value?.value ?: 0L, (value?.servicePremium ?: 0L) / LandValueRules.SERVICE_PREMIUM)
    }

    /**
     * The day's rent of [building]: `floor((R × 1000 + J × 1500) × (1000 +
     * floor(S / 2)) × V / 10,000,000)` cents; none for a subsidiary (decision 173).
     */
    fun dailyRent(world: CompanyBldgWorld, building: BuildingSalePlacedBuilding): Money {
        if (building.kind.isSubsidiary) return Money.ZERO
        val terms = landTerms(world.city, building)
        val base = Math.addExact(Math.multiplyExact(building.residents, 1_000L), Math.multiplyExact(building.jobs, 1_500L))
        val rent = Math.multiplyExact(Math.multiplyExact(base, 1_000L + terms.service / 2L), terms.value) / 10_000_000L
        return world.ruleModifiers.revenue(Money(rent))
    }

    /** The day's upkeep of [building], rounded up, and the tax on its land, rounded half up; no tax with the annual taxes. */
    fun dailyUpkeep(world: CompanyBldgWorld, building: BuildingSalePlacedBuilding): CompanyBldgUpkeep {
        val upkeep = (Math.multiplyExact(building.buildingCost.amount, CompanyBldgRules.UPKEEP_BASIS_POINTS) + 9_999L) / 10_000L
        val tax = if (world.annualTaxes) 0L else (Math.multiplyExact(building.landCost.amount, CompanyBldgRules.TAX_BASIS_POINTS) + 5_000L) / 10_000L
        return CompanyBldgUpkeep(world.ruleModifiers.maintenanceCost(Money(upkeep)), world.ruleModifiers.otherCost(Money(tax)))
    }

    /** What demolishing [building] costs: a tenth of its cost, rounded up; nothing while part of its price would come back (decision 1800). */
    fun demolitionCost(world: CompanyBldgWorld, building: BuildingSalePlacedBuilding): Money {
        if (!world.managed) return Money.ZERO
        val refund = MisbuildRefundEngine.refund(
            world.misbuildRefundLedger, world.ruleModifiers, MisbuildRefundLedger.Kind.BUILDING, building.id, world.clock.seconds,
        )
        if (refund != null) return Money.ZERO
        return world.ruleModifiers.otherCost(Money((Math.multiplyExact(building.cost.amount, CompanyBldgRules.DEMOLITION_PERCENT) + 99L) / 100L))
    }

    // endregion

    // region Commands

    /** Turns the city's footprints on or off (decision 142). */
    fun setCityFootprints(world: CompanyBldgWorld, enabled: Boolean): CompanyBldgWorld =
        world.copy(city = world.city.copy(cityFootprints = enabled))

    /** Turns buying out by area on or off (decision 146). */
    fun setAreaBuyOut(world: CompanyBldgWorld, enabled: Boolean): CompanyBldgWorld =
        world.copy(city = world.city.copy(areaBuyOut = enabled))

    /**
     * Demolishes the company's building [id] (decision 94), paying
     * [demolitionCost]. Refused, checked in this order: an unknown building,
     * or not enough money.
     */
    fun removePlacedBuilding(world: CompanyBldgWorld, id: Long): CompanyBldgResult<CompanyBldgClearing> {
        val building = world.placedBuildings.firstOrNull { it.id == id }
            ?: return CompanyBldgResult.Refused(CompanyBldgRefusal.UnknownPlacedBuilding(id))
        val fee = demolitionCost(world, building)
        if (!world.canAfford(fee)) {
            return CompanyBldgResult.Refused(CompanyBldgRefusal.InsufficientFunds(required = fee, available = world.balance))
        }
        return CompanyBldgResult.Done(clear(world, listOf(building)))
    }

    /**
     * Pulls down [cleared], each for its [demolitionCost] (a ledger row of
     * its own when it costs anything). The caller has checked the money is
     * there, and demolishes their assets and refreshes the land's demand.
     */
    fun clear(world: CompanyBldgWorld, cleared: List<BuildingSalePlacedBuilding>): CompanyBldgClearing {
        if (cleared.isEmpty()) return CompanyBldgClearing(world, emptyList(), emptyList(), refreshesLandDemand = false)
        var current = world
        val rows = mutableListOf<CompanyBldgLedgerRow>()
        val owners = mutableListOf<Long>()
        for (building in cleared) {
            val fee = demolitionCost(current, building)
            if (fee > Money.ZERO) {
                val row = CompanyBldgLedgerRow(
                    kind = CompanyBldgLedgerKind.BUILDING_DEMOLITION,
                    time = current.clock,
                    amount = Money.ZERO - fee,
                    breakdown = listOf(CompanyBldgLedgerLine(CompanyBldgLedgerItem.PROPERTY_DEMOLITION, Money.ZERO - fee)),
                    day = current.dayIndex(current.clock),
                )
                rows.add(row)
                current = write(current, row)
            }
            current = current.withPlacedBuildings(current.placedBuildings.filterNot { it.id == building.id })
            owners.add(building.id)
        }
        return CompanyBldgClearing(current, rows, owners, refreshesLandDemand = true)
    }

    // endregion

    // region Midnight

    /**
     * Fills the company's buildings by tonight's service (decision 94): a
     * served building takes 20 plus up to 80 thousandths of its capacity
     * (at least one), up to its capacity; one no station serves loses 20
     * thousandths of who is there (at least one).
     */
    fun fillPlacedBuildings(world: CompanyBldgWorld): CompanyBldgWorld {
        val filled = world.placedBuildings.map { building ->
            val service = landTerms(world.city, building).service
            val capacity = building.kind.capacity
            fun filled(now: Long, room: Long): Long {
                if (service > 0L) {
                    val share = CompanyBldgRules.FILL_BASE + service * CompanyBldgRules.FILL_BY_SERVICE / 1_000L
                    val step = maxOf(1L, Math.multiplyExact(room, share) / 1_000L)
                    return minOf(room, Math.addExact(now, step))
                }
                return maxOf(0L, now - maxOf(1L, Math.multiplyExact(now, CompanyBldgRules.EMPTYING) / 1_000L))
            }
            building.copy(residents = filled(building.residents, capacity.residents), jobs = filled(building.jobs, capacity.jobs))
        }
        return world.withPlacedBuildings(filled)
    }

    /**
     * Settles day [day]'s rent, upkeep and tax of the company's buildings as
     * one row at [time], the day's last minute; none when all three are
     * nothing. The caller settles the subsidiaries first, as Swift does.
     */
    fun settleProperty(world: CompanyBldgWorld, day: Long, time: GameTime): Pair<CompanyBldgWorld, CompanyBldgLedgerRow?> {
        var rent = Money.ZERO
        var upkeep = Money.ZERO
        var tax = Money.ZERO
        for (building in world.placedBuildings) {
            rent += dailyRent(world, building)
            val costs = dailyUpkeep(world, building)
            upkeep += costs.upkeep
            tax += costs.tax
        }
        if (!(rent > Money.ZERO || upkeep > Money.ZERO || tax > Money.ZERO)) return world to null
        val row = CompanyBldgLedgerRow(
            kind = CompanyBldgLedgerKind.DAILY_PROPERTY,
            time = time,
            amount = rent - upkeep - tax,
            breakdown = listOf(
                CompanyBldgLedgerLine(CompanyBldgLedgerItem.PROPERTY_RENT, rent),
                CompanyBldgLedgerLine(CompanyBldgLedgerItem.PROPERTY_UPKEEP, Money.ZERO - upkeep),
                CompanyBldgLedgerLine(CompanyBldgLedgerItem.PROPERTY_TAX, Money.ZERO - tax),
            ),
            day = day,
        )
        return write(world, row) to row
    }

    // endregion

    // region Track near buildings (iOS PlacedBuilding.swift, which the file calls into)

    /** Whether [point] lies closer than the clearance to [building]'s square. */
    fun isNear(point: CityPlanPoint, building: BuildingSalePlacedBuilding): Boolean {
        val c = CompanyBldgRules.CLEARANCE
        return point.x > building.minX - c && point.x < building.maxX + c && point.y > building.minY - c && point.y < building.maxY + c
    }

    /** Whether the line through [points] comes closer than the clearance to [building]'s square. */
    fun lineComesNear(points: List<CityPlanPoint>, building: BuildingSalePlacedBuilding): Boolean {
        val c = CompanyBldgRules.CLEARANCE
        val box = longArrayOf(building.minX - c + 1L, building.minY - c + 1L, building.maxX + c - 1L, building.maxY + c - 1L)
        if (points.size == 1) return isNear(points[0], building)
        return points.zipWithNext().any { (a, b) -> segmentCrosses(a, b, box) }
    }

    /** Whether the segment from [a] to [b] has a point strictly inside [box] (minX, minY, maxX, maxY) or on its edge. */
    fun segmentCrosses(a: CityPlanPoint, b: CityPlanPoint, box: LongArray): Boolean {
        val (minX, minY, maxX, maxY) = box.toList()
        if (!(maxOf(a.x, b.x) >= minX && minOf(a.x, b.x) <= maxX && maxOf(a.y, b.y) >= minY && minOf(a.y, b.y) <= maxY)) return false
        val dx = Math.subtractExact(b.x, a.x)
        val dy = Math.subtractExact(b.y, a.y)
        var below = false
        var above = false
        for ((x, y) in listOf(minX to minY, maxX to minY, minX to maxY, maxX to maxY)) {
            val side = Math.subtractExact(Math.multiplyExact(dx, y - a.y), Math.multiplyExact(dy, x - a.x))
            if (side <= 0L) below = true
            if (side >= 0L) above = true
        }
        return below && above
    }

    // endregion

    /** iOS `write(_:day:)`: the balance moves by the row, unless funds are unlimited. */
    private fun write(world: CompanyBldgWorld, row: CompanyBldgLedgerRow): CompanyBldgWorld =
        if (world.unlimitedFunds) world else world.copy(balance = world.balance + row.amount)
}
