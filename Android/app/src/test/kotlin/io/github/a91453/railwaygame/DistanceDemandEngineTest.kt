package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2135: [DistanceDemandEngine] against GameCore's
 * `Passenger/DistanceDemand.swift`: Swift source constants, stripped-source
 * drift lock, walking-distance share curve (decision 137), outside-connection
 * edge and map-expansion tile boundaries (decisions 137, 148 and 160),
 * long-distance fare surcharge, far gravity attraction decay (decision 828),
 * typhoon/distance/fare sequential rounding, and real save-fixture verification.
 */
class DistanceDemandEngineTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private val source: String by lazy { swift("Passenger/DistanceDemand.swift") }
    private val engine = DistanceDemandEngine

    private val stationA = 1L
    private val stationB = 2L
    private val stationC = 3L
    private val stationD = 4L

    // region Swift source parity & drift lock

    @Test
    fun constantsMatchSwiftSources() {
        assertTrue(source.contains("public static let nearDistance: Int64 = 32_000\n"))
        assertTrue(source.contains("public static let fullDistance: Int64 = 128_000\n"))
        assertTrue(source.contains("public static let nearShare: Int64 = 100\n"))
        assertTrue(source.contains("public static let outsideMargin: Int64 = 64_000\n"))
        assertTrue(source.contains("public static let outsideTrips: Int64 = 6_000\n"))
        assertTrue(source.contains("public static let outsideFareMultiple: Int64 = 1\n"))
        assertTrue(source.contains("public static let farDistance: Int64 = 20_000 * WorldCoordinate.unitsPerMetre\n"))
        assertTrue(swift("Geometry/WorldCoordinate.swift").contains("public static let unitsPerMetre: Int64 = 64\n"))
        assertTrue(swift("World/MapExpansion.swift").contains("public static let tileLength: Int64 = 1 << 20\n"))

        assertEquals(64L, DistanceDemandEngine.UNITS_PER_METRE)
        assertEquals(32_000L, DistanceDemandEngine.NEAR_DISTANCE)
        assertEquals(128_000L, DistanceDemandEngine.FULL_DISTANCE)
        assertEquals(100L, DistanceDemandEngine.NEAR_SHARE)
        assertEquals(64_000L, DistanceDemandEngine.OUTSIDE_MARGIN)
        assertEquals(6_000L, DistanceDemandEngine.OUTSIDE_TRIPS)
        assertEquals(1L, DistanceDemandEngine.OUTSIDE_FARE_MULTIPLE)
        assertEquals(1_280_000L, DistanceDemandEngine.FAR_DISTANCE)
        assertEquals(1_048_576L, DistanceDemandMapExpansion.TILE_LENGTH)
    }

    /**
     * Stripped-source SHA-256 lock of `Sources/GameCore/Passenger/DistanceDemand.swift`.
     * When this fails, port the Swift change into `DistanceDemandEngine.kt` first,
     * then update this digest.
     */
    @Test
    fun theSwiftFileIsTheOnePorted() {
        val stripped = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(stripped.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }
        assertEquals("465f50388b2b00ee486702a7246e423857a5ead16842a3cf2caad5e8139f13e4", digest)
    }

    @Test
    fun theEngineUsesWholeNumbersAndNoExternalImports() {
        val code = StringsAndWiringTestSources.source("DistanceDemandEngine.kt")
            .replace(Regex("(?s)/\\*.*?\\*/"), " ")
            .replace(Regex("//.*"), " ")
        assertTrue(code.contains("object DistanceDemandEngine"))
        assertEquals(
            emptyList<String>(),
            Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList(),
        )
        assertEquals(
            emptyList<String>(),
            Regex("""\nimport (\S+)""").findAll(code).map { it.groupValues[1] }.toList(),
        )
    }

    // endregion

    // region Walking-distance share (decision 137)

    @Test
    fun shareGrowsLinearlyFromOneTenthAtHalfKilometreToAllAtTwoKilometres() {
        fun shareAt(units: Long): Long = engine.share(units * units)
        assertEquals(100L, engine.share(-100L))
        assertEquals(100L, shareAt(0L))
        assertEquals(100L, shareAt(32_000L))
        assertEquals(100L, shareAt(32_001L))
        assertEquals(100L, shareAt(32_106L))
        assertEquals(101L, shareAt(32_107L))
        assertEquals(550L, shareAt(80_000L))
        assertEquals(850L, shareAt(112_000L))
        assertEquals(999L, shareAt(127_999L))
        assertEquals(1_000L, shareAt(128_000L))
        assertEquals(1_000L, shareAt(1_000_000L))
        // Floored integer square root: 80,000^2 - 1 has distance 79,999 -> share 549.
        assertEquals(549L, engine.share(80_000L * 80_000L - 1L))
    }

    @Test
    fun corridorPairsKeepTheShareOfTheirDistance() {
        // Matches DistanceDemandTests.corridor(): A at 10,000; B +400 m; D +1.75 km; C +4 km.
        var world = DistanceDemandWorld(
            bounds = CatalogWorldBounds(width = 300_000L, height = 20_000L),
            stations = mapOf(
                stationA to CatalogPlanPoint(10_000L, 10_000L),
                stationB to CatalogPlanPoint(35_600L, 10_000L),
                stationC to CatalogPlanPoint(266_000L, 10_000L),
                stationD to CatalogPlanPoint(122_000L, 10_000L),
            ),
        )
        val rawShares = LineAccounts.apportion(1_000L, listOf(1_000L, 1_000L, 1_000L))
        assertEquals(listOf(334L, 333L, 333L), rawShares)
        val destinations = listOf(stationB, stationC, stationD)

        // Off: trips unchanged.
        assertEquals(
            listOf(334L, 333L, 333L),
            destinations.zip(rawShares).map { (dest, trips) -> engine.distancedTrips(trips, stationA, dest, world) },
        )

        // On: 334 * 100‰ = 33.4 -> 33; 333 * 1000‰ = 333; 333 * 850‰ = 283.05 -> 283.
        world = engine.setDistanceDemand(world, true)
        assertTrue(world.config.distanceDemand)
        assertEquals(
            listOf(33L, 333L, 283L),
            destinations.zip(rawShares).map { (dest, trips) -> engine.distancedTrips(trips, stationA, dest, world) },
        )

        // Turning back off restores full trips.
        world = engine.setDistanceDemand(world, false)
        assertEquals(
            listOf(334L, 333L, 333L),
            destinations.zip(rawShares).map { (dest, trips) -> engine.distancedTrips(trips, stationA, dest, world) },
        )
    }

    // endregion

    // region Outside connections & map expansion edges (decisions 137, 148 and 160)

    @Test
    fun edgeInequalitiesAndOutsideTripApportionmentMatchGameCore() {
        val middle = 524_288L
        val bounds = CatalogWorldBounds.STANDARD
        val margin = DistanceDemandEngine.OUTSIDE_MARGIN

        // Exact boundary checks: `< margin` on west/north, `<= margin` on east/south.
        assertTrue(engine.liesByTheEdge(CatalogPlanPoint(margin - 1L, middle), bounds))
        assertFalse(engine.liesByTheEdge(CatalogPlanPoint(margin, middle), bounds))
        assertTrue(engine.liesByTheEdge(CatalogPlanPoint(middle, margin - 1L), bounds))
        assertFalse(engine.liesByTheEdge(CatalogPlanPoint(middle, margin), bounds))
        assertTrue(engine.liesByTheEdge(CatalogPlanPoint(bounds.width - margin, middle), bounds))
        assertFalse(engine.liesByTheEdge(CatalogPlanPoint(bounds.width - margin - 1L, middle), bounds))
        assertTrue(engine.liesByTheEdge(CatalogPlanPoint(middle, bounds.height - margin), bounds))
        assertFalse(engine.liesByTheEdge(CatalogPlanPoint(middle, bounds.height - margin - 1L), bounds))

        // Matches DistanceDemandTests.edgeWorld().
        val stations = mapOf(
            stationA to CatalogPlanPoint(middle + 2_048L, middle + 2_048L), // Town
            stationB to CatalogPlanPoint(30_000L, middle), // West
            stationC to CatalogPlanPoint(bounds.width - 60_000L, middle), // East
        )
        var world = DistanceDemandWorld(bounds = bounds, stations = stations)
        assertFalse(engine.isOutsideConnection(stationB, world))
        assertTrue(engine.outsideTrips(world).isEmpty())

        world = engine.setOutsideConnections(world, true)
        assertEquals(listOf(false, true, true), listOf(stationA, stationB, stationC).map { engine.isOutsideConnection(it, world) })
        assertEquals(mapOf(stationB to 3_000L, stationC to 3_000L), engine.outsideTrips(world))

        // Adding a third outside connection by the north edge splits 6,000 three ways.
        val withNorth = world.copy(stations = stations + (stationD to CatalogPlanPoint(middle, margin - 1L)))
        assertTrue(engine.isOutsideConnection(stationD, withNorth))
        assertEquals(mapOf(stationB to 2_000L, stationC to 2_000L, stationD to 2_000L), engine.outsideTrips(withNorth))

        // 7 outside connections: 6,000 / 7 = 857 remainder 1 -> lowest station ID gets 858.
        val sevenEdge = (10L downTo 4L).map { id -> DistanceDemandStation(id, CatalogPlanPoint(10_000L, middle)) }
        val splitSeven = engine.outsideTrips(sevenEdge, outsideConnections = true, bounds = bounds)
        assertEquals(6_000L, splitSeven.values.sum())
        assertEquals(858L, splitSeven[4L])
        for (id in 5L..10L) assertEquals(857L, splitSeven[id])
    }

    @Test
    fun outsideConnectionsKeepFullTripsWithInteriorButApplyDistanceBetweenTwoOutsideStations() {
        val middle = 524_288L
        val bounds = CatalogWorldBounds.STANDARD
        val north = 4L
        val world = DistanceDemandWorld(
            bounds = bounds,
            stations = mapOf(
                stationA to CatalogPlanPoint(middle + 2_048L, middle + 2_048L), // Town
                stationB to CatalogPlanPoint(30_000L, middle), // West (outside)
                north to CatalogPlanPoint(30_000L, middle + 19_200L), // North (outside, 300 m away)
            ),
            config = DistanceDemandConfig(distanceDemand = true, outsideConnections = true),
            fareBaseline = Money(225L),
        )
        assertTrue(engine.isOutsideConnection(stationB, world))
        assertTrue(engine.isOutsideConnection(north, world))
        assertFalse(engine.isOutsideConnection(stationA, world))

        // Decision 148: two outside connections 300 m apart still keep only 10% (1,667 -> 167; 2,000 -> 200).
        assertEquals(167L, engine.distancedTrips(1_667L, stationB, north, world))
        assertEquals(200L, engine.distancedTrips(2_000L, north, stationB, world))
        // One outside + one interior keeps all trips.
        assertEquals(333L, engine.distancedTrips(333L, stationB, stationA, world))
        assertEquals(200L, engine.distancedTrips(200L, stationA, stationB, world))

        // Outside fare surcharge: one surcharge whether one or both ends are outside.
        assertEquals(Money(225L), engine.outsideFare(world))
        assertEquals(Money(225L), engine.outsideFareSurcharge(stationA, stationB, world))
        assertEquals(Money(225L), engine.outsideFareSurcharge(stationB, stationA, world))
        assertEquals(Money(225L), engine.outsideFareSurcharge(stationB, north, world))
        assertEquals(Money.ZERO, engine.outsideFareSurcharge(stationA, stationA, world))
        assertEquals(Money(1_500L), engine.outsideFare(world.copy(fareBaseline = Money(1_500L))))
        assertEquals(Money.ZERO, engine.outsideFareSurcharge(stationA, stationB, engine.setOutsideConnections(world, false)))
    }

    @Test
    fun mapExpansionMovesOutsideEdgeToOwnedTileBoundary() {
        val tileLength = DistanceDemandMapExpansion.TILE_LENGTH
        val bounds = CatalogWorldBounds(width = 5L * tileLength, height = 5L * tileLength)
        val tile22 = DistanceDemandTile(row = 2, column = 2)
        val tile23 = DistanceDemandTile(row = 2, column = 3)

        // Point near the east edge of tile (2, 2): within 64,000 of tile (2, 2)'s maxX.
        val eastOfTile22 = CatalogPlanPoint(x = 3L * tileLength - 30_000L, y = 2L * tileLength + 500_000L)
        // Point near the west edge of tile (2, 2): within 64,000 of tile (2, 2)'s minX.
        val westOfTile22 = CatalogPlanPoint(x = 2L * tileLength + 30_000L, y = 2L * tileLength + 500_000L)

        // Owning only tile (2, 2): both east and west sides face unowned tiles -> both are edges.
        val singleTile = DistanceDemandMapExpansion(owned = setOf(tile22))
        assertTrue(engine.liesByTheEdge(eastOfTile22, bounds, singleTile))
        assertTrue(engine.liesByTheEdge(westOfTile22, bounds, singleTile))

        // Buying tile (2, 3) closes the east border of tile (2, 2), leaving the west border open.
        val twoTiles = DistanceDemandMapExpansion(owned = setOf(tile22, tile23))
        assertFalse(engine.liesByTheEdge(eastOfTile22, bounds, twoTiles))
        assertTrue(engine.liesByTheEdge(westOfTile22, bounds, twoTiles))

        // Non-multiple bounds clip the last tile's maxX/maxY cleanly.
        val clippedBounds = CatalogWorldBounds(width = tileLength + 200_000L, height = tileLength + 150_000L)
        val area = engine.mapArea(DistanceDemandTile(row = 1, column = 1), clippedBounds)
        assertEquals(
            DistanceDemandTileArea(tileLength, tileLength, tileLength + 200_000L, tileLength + 150_000L),
            area,
        )
    }

    // endregion

    // region Far gravity decay (decision 828) & combined keptTrips

    @Test
    fun farShareFollowsInverseSquareBeyondTwentyKilometres() {
        fun shareAtMetres(metres: Long): Long {
            val units = metres * DistanceDemandEngine.UNITS_PER_METRE
            return engine.farShare(units * units)
        }
        assertEquals(1_000L, shareAtMetres(0L))
        assertEquals(1_000L, shareAtMetres(20_000L))
        assertEquals(971L, shareAtMetres(20_300L))
        assertEquals(250L, shareAtMetres(40_000L))
        assertEquals(64L, shareAtMetres(79_000L))
        assertEquals(63L, shareAtMetres(80_000L)) // 62.5 rounds half up
        assertEquals(1L, shareAtMetres(10_000_000L))
    }

    @Test
    fun farWeightReproducesLaplandCorridorAndRespectsOutsideConnections() {
        val x = 100_000L
        val m = DistanceDemandEngine.UNITS_PER_METRE
        val rovaniemi = 1L
        val muurola = 2L
        val kemijarvi = 3L
        val baseWorld = DistanceDemandWorld(
            bounds = CatalogWorldBounds(width = 5_300_000L, height = 40_000L),
            stations = mapOf(
                rovaniemi to CatalogPlanPoint(x, 20_000L),
                muurola to CatalogPlanPoint(x + 20_300L * m, 20_000L),
                kemijarvi to CatalogPlanPoint(x + 79_000L * m, 20_000L),
            ),
        )

        // Far demand off: weights are 182 and 320 -> 551 and 969.
        val offWeights = listOf(
            engine.farWeight(182L, rovaniemi, muurola, baseWorld),
            engine.farWeight(320L, rovaniemi, kemijarvi, baseWorld),
        )
        assertEquals(listOf(551L, 969L), LineAccounts.apportion(1_520L, offWeights))

        // Far demand on: 182 * 971 = 176,722 vs 320 * 64 = 20,480 -> 1,362 and 158.
        val farOn = engine.setFarDemand(baseWorld, true)
        val onWeights = listOf(
            engine.farWeight(182L, rovaniemi, muurola, farOn),
            engine.farWeight(320L, rovaniemi, kemijarvi, farOn),
        )
        assertEquals(listOf(176_722L, 20_480L), onWeights)
        assertEquals(listOf(1_362L, 158L), LineAccounts.apportion(1_520L, onWeights))

        // Outside connection paired with ordinary station bypasses far gravity decay:
        // the whole attraction, in the same thousandths (decision 2167).
        val edgeFar = DistanceDemandWorld(
            bounds = CatalogWorldBounds(width = 6_000_000L, height = 200_000L),
            stations = mapOf(
                1L to CatalogPlanPoint(10_000L, 100_000L), // West edge (outside)
                2L to CatalogPlanPoint(10_000L + 40_000L * m, 100_000L), // Interior, 40 km east
                3L to CatalogPlanPoint(5_990_000L, 100_000L), // East edge (outside, > 90 km away)
            ),
            config = DistanceDemandConfig(farDemand = true, outsideConnections = true),
        )
        assertEquals(320_000L, engine.farWeight(320L, 1L, 2L, edgeFar))
        assertEquals(320_000L, engine.farWeight(320L, 2L, 1L, edgeFar))
        val expectedBetweenOutside = 320L * engine.farShare(5_980_000L * 5_980_000L)
        assertEquals(320L * 46L, expectedBetweenOutside)
        assertEquals(expectedBetweenOutside, engine.farWeight(320L, 1L, 3L, edgeFar))
        assertTrue("two outside connections still decay below full thousandths scale", expectedBetweenOutside < 320L * DistanceDemandEngine.FULL_SHARE)
    }

    /** Decision 2167: the same world and numbers as GameCore's `FarDemandTests`. */
    @Test
    fun anOutsideConnectionDrawsLikeANearStationOfTheSameAttraction() {
        val town = 1L
        val west = 2L
        val near = 3L
        val far = 4L
        val east = 5L
        val world = DistanceDemandWorld(
            bounds = CatalogWorldBounds(width = 5_300_000L, height = 1_048_576L),
            stations = mapOf(
                town to CatalogPlanPoint(2_000_000L, 524_288L),
                west to CatalogPlanPoint(30_000L, 524_288L), // West edge (outside), 30.8 km from Town
                near to CatalogPlanPoint(2_640_000L, 524_288L), // 10 km from Town
                far to CatalogPlanPoint(4_560_000L, 524_288L), // 40 km from Town
                east to CatalogPlanPoint(5_270_000L, 524_288L), // East edge (outside), 81.9 km from West
            ),
            config = DistanceDemandConfig(farDemand = true, outsideConnections = true),
        )
        assertEquals(
            listOf(false, true, false, false, true),
            listOf(town, west, near, far, east).map { engine.isOutsideConnection(it, world) },
        )

        val fromTown = listOf(west, near, far).map { engine.farWeight(300L, town, it, world) }
        assertEquals(listOf(300_000L, 300_000L, 75_000L), fromTown)
        assertEquals(listOf(400L, 400L, 100L), LineAccounts.apportion(900L, fromTown))

        val fromWest = listOf(engine.farWeight(900L, west, town, world), engine.farWeight(300L, west, east, world))
        assertEquals(listOf(900_000L, 18_000L), fromWest)
        assertEquals(listOf(900L, 18L), LineAccounts.apportion(918L, fromWest))

        // No distance to go by, nothing to draw, and far demand off.
        assertEquals(300_000L, engine.farWeight(300L, town, 99L, world))
        assertEquals(0L, engine.farWeight(0L, town, west, world))
        assertEquals(300L, engine.farWeight(300L, town, west, engine.setFarDemand(world, false)))
        // The largest attraction, whole.
        assertEquals(3_000_000_000_000L, engine.farWeight(3_000_000_000L, town, west, world))
    }

    @Test
    fun keptTripsAppliesTyphoonThenDistanceThenFareInOrder() {
        val world = DistanceDemandWorld(
            bounds = CatalogWorldBounds(width = 300_000L, height = 20_000L),
            stations = mapOf(
                stationA to CatalogPlanPoint(10_000L, 10_000L),
                stationD to CatalogPlanPoint(122_000L, 10_000L), // 1.75 km -> share = 850‰
            ),
            config = DistanceDemandConfig(distanceDemand = true),
        )
        // Typhoon takes min(origin=500, dest=700) = 500‰ -> 333 * 500 / 1000 = 166.5 -> 167.
        // Distance 850‰ -> 167 * 850 / 1000 = 141.95 -> 142.
        // Fare 750‰ -> 142 * 750 / 1000 = 106.5 -> 107.
        val kept = engine.keptTrips(
            trips = 333L,
            originId = stationA,
            destinationId = stationD,
            world = world,
            typhoons = mapOf(stationA to 500L, stationD to 700L),
            fareDemandFactorPermille = 750L,
        )
        assertEquals(107L, kept)
        // Without typhoon or fare factor, matches distancedTrips directly.
        assertEquals(283L, engine.keptTrips(333L, stationA, stationD, world))
    }

    // endregion

    // region Real SaveFixtures verification

    @Test
    fun realSaveFixturesMatchOutsideConnectionsAndMapExpansionRules() {
        // v31-distance-demand.json: Town (interior), West (outside), East (outside).
        val v31Root = MultiRegionJsonObject(
            MultiRegionJson.parse(StringsAndWiringTestSources.repositoryFile("SaveFixtures/v31-distance-demand.json").readText()),
        )
        val v31World = MultiRegionJsonObject(v31Root.value("world"))
        val v31BoundsObj = MultiRegionJsonObject(v31World.value("bounds"))
        val v31Bounds = CatalogWorldBounds(v31BoundsObj.long("width"), v31BoundsObj.long("height"))
        val v31Stations = v31World.list("stations") { entry ->
            val obj = MultiRegionJsonObject(entry)
            val pt = MultiRegionJsonObject(obj.value("point"))
            obj.long("id") to CatalogPlanPoint(pt.long("x"), pt.long("y"))
        }.toMap()
        val v31 = DistanceDemandWorld(
            bounds = v31Bounds,
            stations = v31Stations,
            config = DistanceDemandConfig(
                distanceDemand = v31World.bool("distanceDemand"),
                outsideConnections = v31World.bool("outsideConnections"),
            ),
        )
        assertFalse(engine.isOutsideConnection(1L, v31))
        assertTrue(engine.isOutsideConnection(2L, v31))
        assertTrue(engine.isOutsideConnection(3L, v31))
        assertEquals(mapOf(2L to 3_000L, 3L to 3_000L), engine.outsideTrips(v31))

        // v40-map-expansion.json: owns tiles (2,2) and (2,3); both Middle and East lie well inside their tiles.
        val v40Root = MultiRegionJsonObject(
            MultiRegionJson.parse(StringsAndWiringTestSources.repositoryFile("SaveFixtures/v40-map-expansion.json").readText()),
        )
        val v40World = MultiRegionJsonObject(v40Root.value("world"))
        val v40BoundsObj = MultiRegionJsonObject(v40World.value("bounds"))
        val v40Bounds = CatalogWorldBounds(v40BoundsObj.long("width"), v40BoundsObj.long("height"))
        val v40ExpObj = MultiRegionJsonObject(v40World.value("mapExpansion"))
        val ownedTiles = v40ExpObj.list("owned") { pair ->
            val coords = MultiRegionJson.list(pair, MultiRegionJson::asLong)
            DistanceDemandTile(coords[0].toInt(), coords[1].toInt())
        }.toSet()
        val v40Stations = v40World.list("stations") { entry ->
            val obj = MultiRegionJsonObject(entry)
            val pt = MultiRegionJsonObject(obj.value("point"))
            obj.long("id") to CatalogPlanPoint(pt.long("x"), pt.long("y"))
        }.toMap()
        val v40 = DistanceDemandWorld(
            bounds = v40Bounds,
            stations = v40Stations,
            config = DistanceDemandConfig(outsideConnections = v40World.bool("outsideConnections")),
            mapExpansion = DistanceDemandMapExpansion(ownedTiles),
        )
        assertFalse(engine.isOutsideConnection(1L, v40))
        assertFalse(engine.isOutsideConnection(2L, v40))
        assertTrue(engine.outsideTrips(v40).isEmpty())
    }

    // endregion
}
