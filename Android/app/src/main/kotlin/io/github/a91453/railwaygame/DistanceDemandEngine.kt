package io.github.a91453.railwaygame

/*
 * Decision 2135: a 1:1 pure-value Kotlin port of GameCore's
 * `Passenger/DistanceDemand.swift` (decisions 137, 148, 160 and 828), together
 * with the direct helper formulas it composes (`typhoonTrips`, `faredTrips`,
 * tile-edge geometry and equal largest-remainder outside-trip apportionment).
 *
 * - Short trips walk: a pair keeps `NEAR_SHARE` (100‰) up to 500 m, linearly
 *   rising with the floored integer Euclidean distance up to 1,000‰ at 2 km.
 * - Far gravity decay (decision 828): beyond 20 km a destination's attraction
 *   weight scales by `1000 * farDistance^2 / distance^2` rounded half up,
 *   floored at 1‰.
 * - Outside connections: stations within 1 km (`OUTSIDE_MARGIN`) of the map
 *   edge (or of an unowned adjacent tile edge under map expansion) share
 *   `OUTSIDE_TRIPS` (6,000/day) equally, carry the long-distance surcharge
 *   `OUTSIDE_FARE_MULTIPLE * fareBaseline`, and keep full distance/far demand
 *   when paired with an ordinary station (while two outside connections paired
 *   together still apply distance and far decay, decision 148).
 *
 * Pure values and exact integer arithmetic only (`Long`, `Int`): GameCore
 * stays the single authority for game state, and nothing in the app reads this
 * engine yet. Where Swift traps on integer overflow this throws an
 * [ArithmeticException]. Change iOS first: the JVM tests read the Swift source
 * directly.
 */

/** One map expansion tile coordinate (GameCore `MapTile`). */
internal data class DistanceDemandTile(
    val row: Int,
    val column: Int,
) : Comparable<DistanceDemandTile> {
    override fun compareTo(other: DistanceDemandTile): Int =
        compareValuesBy(this, other, DistanceDemandTile::row, DistanceDemandTile::column)
}

/** Ground covered by one tile in world units, clipped at world bounds (GameCore `MapTileArea`). */
internal data class DistanceDemandTileArea(
    val minX: Long,
    val minY: Long,
    val maxX: Long,
    val maxY: Long,
)

/** Owned tiles of an expanding map read for outside-connection edge checks (GameCore `MapExpansion`). */
internal data class DistanceDemandMapExpansion(
    val owned: Set<DistanceDemandTile>,
) {
    fun owns(tile: DistanceDemandTile): Boolean = tile in owned

    companion object {
        /** One map tile side: 2^20 world units (16.384 km, GameCore `MapExpansion.tileLength`). */
        const val TILE_LENGTH: Long = 1L shl 20

        /** The map tile containing [point] (GameCore `MapExpansion.tile(at:)`). */
        fun tileAt(point: CatalogPlanPoint): DistanceDemandTile =
            DistanceDemandTile(row = (point.y / TILE_LENGTH).toInt(), column = (point.x / TILE_LENGTH).toInt())
    }
}

/** Minimal station entry for outside-trip distribution. */
internal data class DistanceDemandStation(
    val id: Long,
    val point: CatalogPlanPoint,
)

/** Toggle flags for distance demand, far gravity decay and outside connections. */
internal data class DistanceDemandConfig(
    val distanceDemand: Boolean = false,
    val farDemand: Boolean = false,
    val outsideConnections: Boolean = false,
)

/** Pure-value snapshot of world geometry and settings read by [DistanceDemandEngine]. */
internal data class DistanceDemandWorld(
    val bounds: CatalogWorldBounds,
    val stations: Map<Long, CatalogPlanPoint>,
    val config: DistanceDemandConfig = DistanceDemandConfig(),
    /** City fare baseline in cents (used to compute [DistanceDemandEngine.outsideFare]). */
    val fareBaseline: Money = Money(225L),
    /** Owned tiles when map expansion is active, or `null` for a whole-map world. */
    val mapExpansion: DistanceDemandMapExpansion? = null,
)

/** Pure-value rules of GameCore's `DistanceDemand.swift`. */
internal object DistanceDemandEngine {
    /** World units per metre (`WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L

    /** Straight-line distance (500 m) up to which a pair keeps only [NEAR_SHARE]. */
    const val NEAR_DISTANCE: Long = 32_000L

    /** Straight-line distance (2 km) from which a pair keeps all of its trips. */
    const val FULL_DISTANCE: Long = 128_000L

    /** Share kept at or below [NEAR_DISTANCE], in thousandths (10%). */
    const val NEAR_SHARE: Long = 100L

    /** Full share in thousandths (100%). */
    const val FULL_SHARE: Long = 1_000L

    /** Distance (1 km) from the map or owned-tile edge defining an outside connection. */
    const val OUTSIDE_MARGIN: Long = 64_000L

    /** Total daily trips introduced from outside the map, split equally among open connections. */
    const val OUTSIDE_TRIPS: Long = 6_000L

    /** Multiple of the city's fare baseline charged on top of trips touching an outside connection. */
    const val OUTSIDE_FARE_MULTIPLE: Long = 1L

    /** Straight-line distance (20 km) up to which destination attraction suffers no gravity decay. */
    const val FAR_DISTANCE: Long = 20_000L * UNITS_PER_METRE

    // region Distance shares

    /**
     * Share of trips kept for [squaredDistance] (world units squared), in
     * thousandths: [NEAR_SHARE] up to [NEAR_DISTANCE], [FULL_SHARE] from
     * [FULL_DISTANCE], and linear in between by the floored integer distance.
     */
    fun share(squaredDistance: Long): Long {
        val distance = Map3DStationWalkEngine.isqrt(maxOf(0L, squaredDistance))
        if (distance <= NEAR_DISTANCE) return NEAR_SHARE
        if (distance >= FULL_DISTANCE) return FULL_SHARE
        return NEAR_SHARE + (FULL_SHARE - NEAR_SHARE) * (distance - NEAR_DISTANCE) / (FULL_DISTANCE - NEAR_DISTANCE)
    }

    /**
     * Decision 828: attraction weight multiplier for [squaredDistance] (world
     * units squared), in thousandths: [FULL_SHARE] up to [FAR_DISTANCE], then
     * `1000 * FAR_DISTANCE^2 / squaredDistance` rounded half up, never below 1.
     */
    fun farShare(squaredDistance: Long): Long {
        val far = FAR_DISTANCE * FAR_DISTANCE
        if (squaredDistance <= far) return FULL_SHARE
        val numerator = Math.addExact(Math.multiplyExact(FULL_SHARE, far), squaredDistance / 2L)
        return maxOf(1L, numerator / squaredDistance)
    }

    // endregion

    // region Commands (pure immutable state transitions)

    fun setDistanceDemand(config: DistanceDemandConfig, enabled: Boolean): DistanceDemandConfig =
        if (config.distanceDemand == enabled) config else config.copy(distanceDemand = enabled)

    fun setDistanceDemand(world: DistanceDemandWorld, enabled: Boolean): DistanceDemandWorld =
        world.copy(config = setDistanceDemand(world.config, enabled))

    fun setFarDemand(config: DistanceDemandConfig, enabled: Boolean): DistanceDemandConfig =
        if (config.farDemand == enabled) config else config.copy(farDemand = enabled)

    fun setFarDemand(world: DistanceDemandWorld, enabled: Boolean): DistanceDemandWorld =
        world.copy(config = setFarDemand(world.config, enabled))

    fun setOutsideConnections(config: DistanceDemandConfig, enabled: Boolean): DistanceDemandConfig =
        if (config.outsideConnections == enabled) config else config.copy(outsideConnections = enabled)

    fun setOutsideConnections(world: DistanceDemandWorld, enabled: Boolean): DistanceDemandWorld =
        world.copy(config = setOutsideConnections(world.config, enabled))

    // endregion

    // region Boundary and outside-connection queries

    /** Area covered by [tile] inside [bounds], clipped at the world's east and south edges. */
    fun mapArea(tile: DistanceDemandTile, bounds: CatalogWorldBounds): DistanceDemandTileArea {
        val length = DistanceDemandMapExpansion.TILE_LENGTH
        return DistanceDemandTileArea(
            minX = tile.column.toLong() * length,
            minY = tile.row.toLong() * length,
            maxX = minOf(bounds.width, (tile.column + 1).toLong() * length),
            maxY = minOf(bounds.height, (tile.row + 1).toLong() * length),
        )
    }

    /**
     * Whether [point] lies within [OUTSIDE_MARGIN] of the world edge, or — when
     * [mapExpansion] is present (decision 160) — of a side of its tile with no
     * owned tile beyond. Preserves Swift's exact `<` (west/north) and `<=`
     * (east/south) boundary inequalities.
     */
    fun liesByTheEdge(
        point: CatalogPlanPoint,
        bounds: CatalogWorldBounds,
        mapExpansion: DistanceDemandMapExpansion? = null,
    ): Boolean {
        val margin = OUTSIDE_MARGIN
        if (mapExpansion == null) {
            return point.x < margin ||
                point.y < margin ||
                bounds.width - point.x <= margin ||
                bounds.height - point.y <= margin
        }
        val tile = DistanceDemandMapExpansion.tileAt(point)
        val area = mapArea(tile, bounds)
        fun open(row: Int, column: Int): Boolean = !mapExpansion.owns(DistanceDemandTile(row, column))
        return (point.x - area.minX < margin && open(tile.row, tile.column - 1)) ||
            (point.y - area.minY < margin && open(tile.row - 1, tile.column)) ||
            (area.maxX - point.x <= margin && open(tile.row, tile.column + 1)) ||
            (area.maxY - point.y <= margin && open(tile.row + 1, tile.column))
    }

    /** Whether a station placed at [point] would be an outside connection. */
    fun isOutsideConnectionSite(
        point: CatalogPlanPoint,
        outsideConnections: Boolean,
        bounds: CatalogWorldBounds,
        mapExpansion: DistanceDemandMapExpansion? = null,
    ): Boolean = outsideConnections && liesByTheEdge(point = point, bounds = bounds, mapExpansion = mapExpansion)

    fun isOutsideConnectionSite(point: CatalogPlanPoint, world: DistanceDemandWorld): Boolean =
        isOutsideConnectionSite(
            point = point,
            outsideConnections = world.config.outsideConnections,
            bounds = world.bounds,
            mapExpansion = world.mapExpansion,
        )

    /** Whether [stationId] is an outside connection in [world]; `false` if unknown or off. */
    fun isOutsideConnection(stationId: Long, world: DistanceDemandWorld): Boolean {
        if (!world.config.outsideConnections) return false
        val point = world.stations[stationId] ?: return false
        return isOutsideConnectionSite(point, world)
    }

    /** Long-distance surcharge added to trips touching an outside connection (`GameWorld.outsideFare`). */
    fun outsideFare(fareBaseline: Money): Money =
        Money(Math.multiplyExact(OUTSIDE_FARE_MULTIPLE, fareBaseline.amount))

    fun outsideFare(world: DistanceDemandWorld): Money = outsideFare(world.fareBaseline)

    /**
     * Surcharge applied to a trip between [originId] and [destinationId]: one
     * [outsideFare] when either or both ends are outside connections, zero
     * otherwise (`GameWorld.tripFare` surcharge step).
     */
    fun outsideFareSurcharge(originId: Long, destinationId: Long, world: DistanceDemandWorld): Money =
        if (isOutsideConnection(originId, world) || isOutsideConnection(destinationId, world)) {
            outsideFare(world)
        } else {
            Money.ZERO
        }

    // endregion

    // region Deriving demand & outside trips

    /** Exact squared straight-line distance in world units between [from] and [to]. */
    fun squaredDistance(from: CatalogPlanPoint, to: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(from.x, to.x)
        val dy = Math.subtractExact(from.y, to.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /** Squared straight-line distance between two stations, or `null` if either is missing. */
    fun squaredDistance(originId: Long, destinationId: Long, stations: Map<Long, CatalogPlanPoint>): Long? {
        val a = stations[originId] ?: return null
        val b = stations[destinationId] ?: return null
        return squaredDistance(a, b)
    }

    /**
     * Keeps the walking-distance share of [trips] from [originId] to
     * [destinationId], rounded half up, while `distanceDemand` is on. A pair
     * with exactly one outside connection keeps all of its trips; a pair with
     * both ends outside still applies its distance share (decision 148).
     */
    fun distancedTrips(trips: Long, originId: Long, destinationId: Long, world: DistanceDemandWorld): Long {
        if (!world.config.distanceDemand || trips <= 0L) return trips
        if (isOutsideConnection(originId, world) != isOutsideConnection(destinationId, world)) return trips
        val squared = squaredDistance(originId, destinationId, world.stations) ?: return trips
        return Math.addExact(Math.multiplyExact(trips, share(squared)), 500L) / FULL_SHARE
    }

    /**
     * Decision 828: scales destination attraction [weight] by [farShare] while
     * `farDemand` is on; unchanged when off or non-positive. Between an outside
     * connection and an ordinary station the whole attraction draws, in the same
     * thousandths as every other pair's (`weight * FULL_SHARE`, decision 2167).
     */
    fun farWeight(weight: Long, originId: Long, destinationId: Long, world: DistanceDemandWorld): Long {
        if (!world.config.farDemand || weight <= 0L) return weight
        val squared = squaredDistance(originId, destinationId, world.stations)
        if (squared == null || isOutsideConnection(originId, world) != isOutsideConnection(destinationId, world)) {
            return Math.multiplyExact(weight, FULL_SHARE)
        }
        return Math.multiplyExact(weight, farShare(squared))
    }

    /**
     * Applies today's typhoon multiplier (the smaller of origin and destination
     * multipliers, default 1,000‰), rounded half up (`GameWorld.typhoonTrips`).
     */
    fun typhoonTrips(trips: Long, originId: Long, destinationId: Long, multipliers: Map<Long, Long>): Long {
        val left = minOf(multipliers[originId] ?: FULL_SHARE, multipliers[destinationId] ?: FULL_SHARE)
        return if (left == FULL_SHARE) trips else Math.addExact(Math.multiplyExact(trips, left), 500L) / FULL_SHARE
    }

    /**
     * Applies fare elasticity factor in thousandths, rounded half up
     * (`GameWorld.faredTrips`), or leaves [trips] unchanged when `null` or `<= 0`.
     */
    fun faredTrips(trips: Long, fareDemandFactorPermille: Long?): Long {
        if (trips <= 0L || fareDemandFactorPermille == null) return trips
        return Math.addExact(Math.multiplyExact(trips, fareDemandFactorPermille), 500L) / FULL_SHARE
    }

    /**
     * Trips kept after typhoon suppression, distance walk share, and fare
     * elasticity in Swift's exact sequential rounding order (`GameWorld.keptTrips`).
     */
    fun keptTrips(
        trips: Long,
        originId: Long,
        destinationId: Long,
        world: DistanceDemandWorld,
        typhoons: Map<Long, Long> = emptyMap(),
        fareDemandFactorPermille: Long? = null,
    ): Long {
        val afterTyphoon = typhoonTrips(trips, originId, destinationId, typhoons)
        val afterDistance = distancedTrips(afterTyphoon, originId, destinationId, world)
        return faredTrips(afterDistance, fareDemandFactorPermille)
    }

    /**
     * Daily outside trips apportioned equally among all outside connections in
     * [stations] (ascending station ID receives any remainder first via
     * largest-remainder apportionment). Empty when [outsideConnections] is off
     * or no station lies by the edge.
     */
    fun outsideTrips(
        stations: List<DistanceDemandStation>,
        outsideConnections: Boolean,
        bounds: CatalogWorldBounds,
        mapExpansion: DistanceDemandMapExpansion? = null,
    ): Map<Long, Long> {
        if (!outsideConnections) return emptyMap()
        val connections = stations
            .filter { liesByTheEdge(point = it.point, bounds = bounds, mapExpansion = mapExpansion) }
            .map { it.id }
            .sorted()
        if (connections.isEmpty()) return emptyMap()
        val shares = LineAccounts.apportion(OUTSIDE_TRIPS, List(connections.size) { 1L })
        val result = LinkedHashMap<Long, Long>(connections.size)
        for (index in connections.indices) {
            result[connections[index]] = shares[index]
        }
        return result
    }

    fun outsideTrips(world: DistanceDemandWorld): Map<Long, Long> = outsideTrips(
        stations = world.stations.entries.map { (id, point) -> DistanceDemandStation(id, point) },
        outsideConnections = world.config.outsideConnections,
        bounds = world.bounds,
        mapExpansion = world.mapExpansion,
    )

    // endregion
}
