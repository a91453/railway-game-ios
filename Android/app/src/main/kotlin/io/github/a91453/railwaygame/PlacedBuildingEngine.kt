package io.github.a91453.railwaygame

/*
 * Decision 2161 (iOS decisions 92, 94, 95, 111, 130, 146, 160, 173, 361, 684,
 * 689 and 1104): the buildings the player places, at any point of the world,
 * and the checks and price of placing one. A 1:1 port of GameCore's
 * `City/PlacedBuilding.swift`.
 *
 * Pure values and whole numbers: what Swift does to a `GameWorld` in place,
 * [PlacedBuildingEngine] answers as a new [PlacedBldgWorld]. GameCore stays the
 * one authority for a world, and nothing in the app reads this yet. A kind is a
 * [CityPlacedBuildingKind], already the port of iOS's `PlacedBuildingKind`, and
 * an exhibit a [RollingStockType]. The rules of other Swift files (the price, the
 * city's cells in the way, the map tiles owned) are given by the caller as
 * [PlacedBldgCity]. Change iOS first: the tests read the Swift source.
 */

/** The rules of placing a building (iOS `PlacedBuildingRules`). */
internal object PlacedBldgRules {
    /** How far a building keeps from a track's centre line and a station's point: 2 m. */
    const val CLEARANCE: Long = 128L

    /** The most a building may have cost, and the most visitors a day it may count. */
    const val MAXIMUM_ASSET_COST: Long = 1L shl 50
    const val MAXIMUM_VISITORS: Long = 1L shl 50
}

/** A building the player placed: a square of its kind's side centred on [centre] (iOS `PlacedBuilding`). */
internal data class PlacedBldg(
    val id: Long,
    val kind: CityPlacedBuildingKind,
    val centre: CatalogPlanPoint,
    /** Who lives and works in it now. */
    val residents: Long = 0L,
    val jobs: Long = 0L,
    /** What a managed company paid for the building, and for the land under it. */
    val buildingCost: Money = Money.ZERO,
    val landCost: Money = Money.ZERO,
    /** A subsidiary's trading books; empty for the others. */
    val books: SubsidiaryBooks = SubsidiaryBooks(),
    /** Which of its kind's looks it has, 0 for the first. */
    val look: Long = 0L,
    /** A sight's tourists, or a venue's riders, of the day that last ended. */
    val visitors: Long = 0L,
    /** A railway museum's types of train, each once, in the catalog's order. */
    val exhibits: List<RollingStockType> = emptyList(),
) : MultiRegionEncodable {
    /** What was paid for it, together. */
    val cost: Money get() = buildingCost + landCost

    /** The west, north, east and south edges: it covers `minX ..< maxX` by `minY ..< maxY`. */
    val minX: Long get() = centre.x - kind.side / 2L
    val minY: Long get() = centre.y - kind.side / 2L
    val maxX: Long get() = minX + kind.side
    val maxY: Long get() = minY + kind.side

    /** The rows and columns of the land's cells it stands on part of. */
    val rows: LongRange get() = LandEngine.cellIndex(minY)..LandEngine.cellIndex(maxY - 1L)
    val columns: LongRange get() = LandEngine.cellIndex(minX)..LandEngine.cellIndex(maxX - 1L)

    /** Whether it shares any ground with [other]; touching edges do not. */
    fun overlaps(other: PlacedBldg): Boolean =
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY

    /** `{"id", "kind", "centre"}`, and each of the others only when it holds anything. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "kind" to kind.toJson(),
        "centre" to WorldCoordPlanPoints.toJson(centre),
        "residents" to number(residents),
        "jobs" to number(jobs),
        "buildingCost" to number(buildingCost.amount),
        "landCost" to number(landCost.amount),
        "books" to if (books != SubsidiaryBooks()) books.toJson() else null,
        "look" to number(look),
        "visitors" to number(visitors),
        "exhibits" to if (exhibits.isNotEmpty()) MultiRegionJson.texts(exhibits.map { it.code }) else null,
    )

    companion object {
        private fun number(value: Long): JsonValue? = if (value != 0L) MultiRegionJson.number(value) else null

        /** Reads a building; what a save of an older version lacks is 0 or empty. The world's rules are [PlacedBuildingEngine.problem]'s. */
        fun fromJson(json: JsonValue): PlacedBldg {
            val members = MultiRegionJsonObject(json)
            fun count(key: String): Long = members.optional(key)?.let(MultiRegionJson::asLong) ?: 0L
            return PlacedBldg(
                id = members.long("id"),
                kind = members.enum("kind"),
                centre = WorldCoordPlanPoints.fromJson(members.value("centre")),
                residents = count("residents"),
                jobs = count("jobs"),
                buildingCost = Money(count("buildingCost")),
                landCost = Money(count("landCost")),
                books = members.optional("books")?.let(SubsidiaryBooks::fromJson) ?: SubsidiaryBooks(),
                look = count("look"),
                visitors = count("visitors"),
                exhibits = members.optional("exhibits")?.let { list ->
                    MultiRegionJson.list(list) { item ->
                        val code = MultiRegionJson.asText(item)
                        RollingStockType.ofCode(code) ?: throw MultiRegionDecodingException("\"$code\" is not a type of train.")
                    }
                } ?: emptyList(),
            )
        }
    }
}

/** Why a building cannot be placed (the cases of iOS `GameError` that placing one throws). */
internal sealed interface PlacedBldgError {
    data object InvalidLook : PlacedBldgError
    data object SightNeedsTourism : PlacedBldgError
    data class MuseumAlreadyBuilt(val id: Long) : PlacedBldgError
    data class OutOfBounds(val centre: CatalogPlanPoint) : PlacedBldgError
    data class MapTileNotOwned(val tile: ZoningTile) : PlacedBldgError
    data class BuildingOverlaps(val id: Long) : PlacedBldgError
    data class BuildingOnTrack(val edge: Long) : PlacedBldgError
    data class BuildingOnStation(val station: Long) : PlacedBldgError
    data object NeedsShore : PlacedBldgError
    data class OnWater(val row: Long, val column: Long) : PlacedBldgError
    data class OnSteepSlope(val row: Long, val column: Long) : PlacedBldgError
    data object IdsExhausted : PlacedBldgError
    data class InsufficientFunds(val required: Money, val available: Money) : PlacedBldgError
}

/** What a command gives: a value, or why it changed nothing. */
internal sealed interface PlacedBldgOutcome<out T> {
    data class Done<out T>(val value: T) : PlacedBldgOutcome<T>
    data class Refused(val error: PlacedBldgError) : PlacedBldgOutcome<Nothing>
}

/** What a building costs a managed company: itself, the land, and buying the city out (iOS `PlacedBuildingQuote`). */
internal data class PlacedBldgQuote(val building: Money, val land: Money, val buyOut: Money = Money.ZERO) {
    val total: Money get() = building + land + buyOut
}

/** A cell of the city's land a building covers [area] of, in square world units. */
internal data class PlacedBldgShare(val cell: LandBlockCell, val area: Long)

/** What placing a building asks of iOS's `CompanyBuildings.swift` and `MapExpansion.swift`. */
internal interface PlacedBldgCity {
    /** The price of [kind] at [centre]; `null` for nothing to pay (iOS `placedBuildingQuote(_:at:)`). */
    fun quote(world: PlacedBldgWorld, kind: CityPlacedBuildingKind, centre: CatalogPlanPoint): PlacedBldgQuote? = null

    /** The city's cells [building] claims whole (iOS `cityCells(claimedBy:)`). */
    fun cityCells(world: PlacedBldgWorld, building: PlacedBldg): List<LandBlockCell> = emptyList()

    /** The city's cells [building] covers part of, and how much of each (iOS `cityShares(coveredBy:)`). */
    fun cityShares(world: PlacedBldgWorld, building: PlacedBldg): List<PlacedBldgShare> = emptyList()

    /** The ground of a cell the company's buildings cover already (iOS `coveredArea(row:column:)`). */
    fun coveredArea(world: PlacedBldgWorld, row: Long, column: Long): Long = 0L

    /** The first map tile of [building]'s square the company does not own (iOS `firstTileNotOwned(minX:minY:maxX:maxY:)`). */
    fun firstTileNotOwned(world: PlacedBldgWorld, building: PlacedBldg): ZoningTile? = null

    /** Free play on a whole map without a city. */
    data object None : PlacedBldgCity
}

/** The part of a world [PlacedBuildingEngine] reads and changes. */
internal data class PlacedBldgWorld(
    val bounds: CatalogWorldBounds,
    val land: CityLand = CityLand(),
    val buildings: CityBuildings = CityBuildings.EMPTY,
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    /** By ascending ID. */
    val stations: List<LandDemStation> = emptyList(),
    val network: TrackClearanceNetwork? = null,
    /** By ascending ID, each below [nextID]. */
    val placed: List<PlacedBldg> = emptyList(),
    val nextID: Long = 1L,
    val balance: Money = Money.ZERO,
    val unlimitedFunds: Boolean = false,
    /** Whether the world has tourism, which a sight's customers come from. */
    val hasTourism: Boolean = true,
    /** Whether the company's buildings buy the city out by area (iOS decision 146). */
    val areaBuyOut: Boolean = false,
    /** The types of train the company owns, in the catalog's order (iOS `ownedTrainTypes()`). */
    val ownedTypes: List<RollingStockType> = emptyList(),
)

/**
 * A world with [building] placed. The caller books what was [paid] as the
 * building's asset and misbuild payment, and works the stations' ridership out
 * again when [refreshesDemand].
 */
internal data class PlacedBldgPlaced(
    val world: PlacedBldgWorld,
    val building: PlacedBldg,
    val paid: Money,
    val refreshesDemand: Boolean,
)

/** What `PlacedBuilding.swift` adds to `GameWorld`, on values. */
internal object PlacedBuildingEngine {
    /** Who moves into a building out of a cell it covers part of; [isLast] when it covers the last of its ground. */
    private class Move(val cell: LandBlockCell, val residents: Long, val jobs: Long, val isLast: Boolean)

    private class Plan(
        val building: PlacedBldg,
        val total: Money,
        val next: Long,
        val cleared: List<LandBlockCell>,
        val moved: List<Move>,
    )

    // region Placing

    /**
     * Places a building of [kind] centred on [centre], in its [look], and pays
     * for it. The city's cells it claims are pulled down, their people moving in
     * up to what it holds; buying out by area, each cell it covers part of gives
     * up that share of its people and stays, but for one it finishes covering.
     *
     * Refused, checked in the order of [PlacedBldgError]'s cases.
     */
    fun placeBuilding(
        world: PlacedBldgWorld,
        kind: CityPlacedBuildingKind,
        centre: CatalogPlanPoint,
        look: Long = 0L,
        city: PlacedBldgCity = PlacedBldgCity.None,
    ): PlacedBldgOutcome<PlacedBldgPlaced> = when (val planned = plan(world, kind, centre, look, city)) {
        is PlacedBldgOutcome.Refused -> planned
        is PlacedBldgOutcome.Done -> PlacedBldgOutcome.Done(placed(world, planned.value))
    }

    /** The building [placeBuilding] would put up, or why it would not, without the world it leaves (iOS decision 488). */
    fun buildingPlacement(
        world: PlacedBldgWorld,
        kind: CityPlacedBuildingKind,
        centre: CatalogPlanPoint,
        look: Long = 0L,
        city: PlacedBldgCity = PlacedBldgCity.None,
    ): PlacedBldgOutcome<PlacedBldg> = when (val planned = plan(world, kind, centre, look, city)) {
        is PlacedBldgOutcome.Refused -> planned
        is PlacedBldgOutcome.Done -> PlacedBldgOutcome.Done(planned.value.building)
    }

    private fun placed(world: PlacedBldgWorld, plan: Plan): PlacedBldgPlaced {
        val movers = plan.moved.filter { !it.isLast && it.residents + it.jobs > 0L }.associateBy { it.cell.position }
        // A cell the company now covers whole is its own: the city keeps no land there.
        val gone = plan.cleared.mapTo(HashSet()) { it.position }
        plan.moved.filter { it.isLast }.mapTo(gone) { it.cell.position }
        val changes = movers.isNotEmpty() || gone.isNotEmpty()
        val land = if (!changes) {
            world.land
        } else {
            CityLand(
                world.land.cells.filterNot { it.position in gone }.map { cell ->
                    movers[cell.position]?.let { cell.copy(residents = cell.residents - it.residents, jobs = cell.jobs - it.jobs) } ?: cell
                },
            )
        }
        return PlacedBldgPlaced(
            world = world.copy(
                land = land,
                buildings = world.buildings.remove(gone.mapTo(HashSet()) { CityBuildingCell(it.row, it.column) }),
                placed = world.placed + plan.building,
                nextID = plan.next,
                balance = if (world.unlimitedFunds) world.balance else world.balance - plan.total,
            ),
            building = plan.building,
            paid = plan.total,
            refreshesDemand = changes,
        )
    }

    /** [placeBuilding]'s checks, in their order, and what it puts up and changes. */
    private fun plan(
        world: PlacedBldgWorld,
        kind: CityPlacedBuildingKind,
        centre: CatalogPlanPoint,
        look: Long,
        city: PlacedBldgCity,
    ): PlacedBldgOutcome<Plan> {
        fun refused(error: PlacedBldgError) = PlacedBldgOutcome.Refused(error)
        if (look !in 0L until kind.looks) return refused(PlacedBldgError.InvalidLook)
        // A sight's only customers are tourists.
        if (kind.isSight && !world.hasTourism) return refused(PlacedBldgError.SightNeedsTourism)
        if (kind == CityPlacedBuildingKind.RAILWAY_MUSEUM) {
            world.placed.firstOrNull { it.kind == kind }?.let { return refused(PlacedBldgError.MuseumAlreadyBuilt(it.id)) }
        }
        val candidate = PlacedBldg(world.nextID, kind, centre)
        if (!lies(candidate, world.bounds)) return refused(PlacedBldgError.OutOfBounds(centre))
        city.firstTileNotOwned(world, candidate)?.let { return refused(PlacedBldgError.MapTileNotOwned(it)) }
        world.placed.firstOrNull { it.overlaps(candidate) }?.let { return refused(PlacedBldgError.BuildingOverlaps(it.id)) }
        edgeInTheWay(world.network, candidate)?.let { return refused(PlacedBldgError.BuildingOnTrack(it)) }
        world.stations.firstOrNull { isNear(it.point, candidate) }?.let { return refused(PlacedBldgError.BuildingOnStation(it.id)) }
        if (kind.standsOnShore) {
            if (!straddlesShore(world.terrain, candidate)) return refused(PlacedBldgError.NeedsShore)
        } else {
            firstUnder(candidate, world.terrain::isWater)?.let { return refused(PlacedBldgError.OnWater(it.row, it.column)) }
        }
        firstUnder(candidate, world.terrain::isSteep)?.let { return refused(PlacedBldgError.OnSteepSlope(it.row, it.column)) }
        if (world.nextID == Long.MAX_VALUE) return refused(PlacedBldgError.IdsExhausted)
        val quote = city.quote(world, kind, centre) ?: PlacedBldgQuote(Money.ZERO, Money.ZERO)
        val total = quote.total
        if (!world.unlimitedFunds && total > Money.ZERO && total > world.balance) {
            return refused(PlacedBldgError.InsufficientFunds(total, world.balance))
        }
        val cleared = if (world.areaBuyOut) emptyList() else city.cityCells(world, candidate)
        // Each covered cell's people go in the share of the ground the
        // company's buildings left that this one covers, as its price does.
        val moved = if (!world.areaBuyOut) {
            emptyList()
        } else {
            city.cityShares(world, candidate).map { share ->
                val cell = share.cell
                val left = CityLand.CELL_AREA - city.coveredArea(world, cell.row, cell.column)
                Move(cell, cell.residents * share.area / left, cell.jobs * share.area / left, isLast = share.area == left)
            }
        }
        val capacity = kind.capacity
        val building = candidate.copy(
            residents = minOf(capacity.residents, cleared.sumOf { it.residents } + moved.sumOf { it.residents }),
            jobs = minOf(capacity.jobs, cleared.sumOf { it.jobs } + moved.sumOf { it.jobs }),
            buildingCost = quote.building,
            landCost = quote.land + quote.buyOut,
            look = look,
            exhibits = if (kind == CityPlacedBuildingKind.RAILWAY_MUSEUM) world.ownedTypes else emptyList(),
        )
        return PlacedBldgOutcome.Done(Plan(building, total, world.nextID + 1L, cleared, moved))
    }

    // endregion

    // region What stands in the way

    /** The building numbered [id], or `null`. */
    fun placedBuilding(placed: List<PlacedBldg>, id: Long): PlacedBldg? = placed.firstOrNull { it.id == id }

    /** Whether [building]'s whole square lies in [bounds]. */
    fun lies(building: PlacedBldg, bounds: CatalogWorldBounds): Boolean =
        building.minX >= 0L && building.minY >= 0L && building.maxX <= bounds.width && building.maxY <= bounds.height

    /** Whether [point] lies closer than the clearance to [building]'s square. */
    fun isNear(point: CatalogPlanPoint, building: PlacedBldg): Boolean {
        val c = PlacedBldgRules.CLEARANCE
        return point.x > building.minX - c && point.x < building.maxX + c && point.y > building.minY - c && point.y < building.maxY + c
    }

    /** The lowest numbered edge whose open centre line comes closer than the clearance to [building]'s square, or `null`. */
    private fun edgeInTheWay(network: TrackClearanceNetwork?, building: PlacedBldg): Long? =
        network?.edges?.firstOrNull { edge ->
            val geometry = network.shape(edge.id)?.geometry
            geometry != null && openStretches(edge, geometry).any { comesNear(it, building) }
        }?.id

    /** The centre line of [edge] but where it is in a tunnel, a list of points for each stretch (iOS `openStretches(of:)`). */
    fun openStretches(edge: TrackClearanceEdge, geometry: TrackClearanceGeometry): List<List<CatalogPlanPoint>> {
        if (edge.structure == TrackClearanceStructure.TUNNEL) return emptyList()
        if (edge.sections.isEmpty()) return listOf(geometry.points)
        return RailNoiseEngine.sectionSpans(edge, geometry.length)
            .filter { it.kind != TrackClearanceSectionKind.TUNNEL }
            .map { geometry.stretch(it.start, it.end).points }
    }

    /** Whether the line through [points] comes closer than the clearance to [building]'s square. */
    fun comesNear(points: List<CatalogPlanPoint>, building: PlacedBldg): Boolean {
        if (points.size == 1) return isNear(points[0], building)
        val c = PlacedBldgRules.CLEARANCE - 1L
        return (1 until points.size).any {
            crosses(points[it - 1], points[it], building.minX - c, building.minY - c, building.maxX + c, building.maxY + c)
        }
    }

    /**
     * Whether the segment from [a] to [b] has a point in the box or on its edge,
     * exactly: their extents overlap, and the box's corners do not all lie
     * strictly on one side of the line.
     */
    fun crosses(a: CatalogPlanPoint, b: CatalogPlanPoint, minX: Long, minY: Long, maxX: Long, maxY: Long): Boolean {
        if (maxOf(a.x, b.x) < minX || minOf(a.x, b.x) > maxX || maxOf(a.y, b.y) < minY || minOf(a.y, b.y) > maxY) return false
        val dx = b.x - a.x
        val dy = b.y - a.y
        var below = false
        var above = false
        for ((x, y) in listOf(minX to minY, maxX to minY, minX to maxY, maxX to maxY)) {
            val side = Math.subtractExact(Math.multiplyExact(dx, y - a.y), Math.multiplyExact(dy, x - a.x))
            if (side <= 0L) below = true
            if (side >= 0L) above = true
        }
        return below && above
    }

    /** The first cell under any part of [building]'s square that is [marked], by row and then column (iOS `waterUnder(_:)`, `steepUnder(_:)`). */
    fun firstUnder(building: PlacedBldg, marked: (Long, Long) -> Boolean): LandBlockPosition? {
        for (row in building.rows) for (column in building.columns) if (marked(row, column)) return LandBlockPosition(row, column)
        return null
    }

    /** Whether [building]'s square has both water and land under it (iOS `straddlesShore(_:)`). */
    fun straddlesShore(terrain: LandBlockTerrain, building: PlacedBldg): Boolean =
        firstUnder(building, terrain::isWater) != null && firstUnder(building) { row, column -> !terrain.isWater(row, column) } != null

    // endregion

    /** Why [placed] buildings, numbered below [nextID], break the rules of a world of [bounds], or `null` (iOS `placedBuildingProblem()`). */
    fun problem(placed: List<PlacedBldg>, nextID: Long, bounds: CatalogWorldBounds): String? {
        val isAscending = (1 until placed.size).all { placed[it - 1].id < placed[it].id }
        if (!isAscending || (placed.lastOrNull()?.id ?: 0L) >= nextID || (placed.firstOrNull()?.id ?: 1L) < 1L) {
            return "Placed building IDs must be unique, ascending and below nextPlacedBuildingID."
        }
        val costs = 0L..PlacedBldgRules.MAXIMUM_ASSET_COST
        placed.forEachIndexed { index, building ->
            val id = building.id
            if (!lies(building, bounds)) return "Placed building $id does not lie wholly in the world."
            for (before in 0 until index) {
                if (placed[before].overlaps(building)) return "Placed buildings ${placed[before].id} and $id share ground."
            }
            val kind = building.kind
            val capacity = kind.capacity
            if (building.residents !in 0L..capacity.residents || building.jobs !in 0L..capacity.jobs ||
                // Each part within range first, so their sum cannot overflow.
                building.buildingCost.amount !in costs || building.landCost.amount !in costs || building.cost.amount !in costs
            ) {
                return "Placed building $id holds more than it may or cost out of range."
            }
            if (!building.books.isValid(SubsidiaryBuildingKind.entries[kind.ordinal])) {
                return "Placed building $id has trading books out of range."
            }
            val visitors = if (kind.isSight || kind.isVenue) PlacedBldgRules.MAXIMUM_VISITORS else 0L
            if (building.look !in 0L until kind.looks || building.visitors !in 0L..visitors) {
                return "Placed building $id has a look or visitors out of range."
            }
            val exhibits = building.exhibits
            if ((kind != CityPlacedBuildingKind.RAILWAY_MUSEUM && exhibits.isNotEmpty()) ||
                !(1 until exhibits.size).all { exhibits[it - 1].ordinal < exhibits[it].ordinal }
            ) {
                return "Placed building $id has exhibits it may not."
            }
        }
        if (placed.count { it.kind == CityPlacedBuildingKind.RAILWAY_MUSEUM } > 1) return "A world has one railway museum at most."
        return null
    }
}
