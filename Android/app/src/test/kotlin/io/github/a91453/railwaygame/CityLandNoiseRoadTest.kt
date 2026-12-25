package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2161: the land, the ridership it makes, the player's buildings, the
 * railway's noise and the roads against GameCore's `Land`, `LandDemand`,
 * `PlacedBuilding`, `RailNoise` and `RoadGrid.swift`: the files locked as they
 * were ported, cases one can follow, save fixtures, and long seeded runs whose
 * answers GameCore itself wrote, compiled as it is.
 */
class CityLandNoiseRoadTest {
    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swift(path: String): String = repository("Sources/GameCore/$path")

    /** FNV-1a, 64 bits, over UTF-8. */
    private class Fingerprint {
        private var value = 14_695_981_039_346_656_037uL
        var lines = 0
            private set

        fun add(text: String): Fingerprint {
            for (byte in text.encodeToByteArray()) value = (value xor byte.toUByte().toULong()) * 1_099_511_628_211uL
            return this
        }

        fun line(text: Any?) {
            add("$text\n")
            lines += 1
        }

        val hex: String get() = value.toString(16).padStart(16, '0')
    }

    /** SplitMix64, as the Swift program that wrote the answers draws. */
    private class Draws(seed: Long) {
        private var state = seed.toULong()

        fun next(count: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % count.toULong()).toLong()
        }

        fun index(count: Int): Int = next(count.toLong()).toInt()

        fun one(among: Long): Boolean = next(among) == 0L

        fun <T> of(vararg values: T): T = values[index(values.size)]
    }

    /** The answers of [run] on draws from [seed] must be the [lines] lines GameCore wrote, as a whole. */
    private fun assertAnswers(seed: Long, lines: Int, hash: String, run: Fingerprint.(Draws) -> Unit) {
        val answers = Fingerprint().apply { run(Draws(seed)) }
        assertEquals(lines, answers.lines)
        assertEquals("the answers are not GameCore's", hash, answers.hex)
    }

    private fun json(value: MultiRegionEncodable?): String = value?.let(MultiRegionJson::encode) ?: "none"

    private fun s(value: Any?): String = value?.toString() ?: "none"

    private fun p(cell: LandBlockPosition?): String = cell?.let { "${it.row}.${it.column}" } ?: "none"

    private fun pts(points: List<CatalogPlanPoint>): String = points.joinToString(" ") { "${it.x}.${it.y}" }

    /** A list of texts as Swift prints one. */
    private fun texts(values: List<String>): String = values.joinToString(", ", "[", "]") { "\"$it\"" }

    // region The Swift sources

    private fun codeHash(source: String): String =
        Fingerprint().add(source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")).hex

    @Test
    fun theSwiftFilesAreThoseThatWerePorted() {
        val locks = mapOf(
            "Land" to "30b1712cbf1db3a1",
            "LandDemand" to "2c524d948cafb298",
            "PlacedBuilding" to "da792f1ef7392ad2",
            "RailNoise" to "58982f20121d1251",
            "RoadGrid" to "b32e59e8d65f5d48",
        )
        for ((file, lock) in locks) {
            assertEquals("$file.swift changed: port the change, work the answers out again, then set this lock", lock, codeHash(swift("City/$file.swift")))
        }
    }

    /** What the five files read of others, ported with them or for the runs below. */
    @Test
    fun thePartsOfOtherFilesAreThoseThatWerePorted() {
        val locks = listOf(
            Triple("City/Building.swift", "mutating func replaceLand(with land: Land)" to "\n    }\n", "0f29a4489196b186"),
            Triple("City/Building.swift", "mutating func addLand(_ cell: LandCell)" to "\n    }\n", "8f41a4b24c889d3a"),
            Triple("City/CityDemand.swift", "mutating func settleCityMix(replacing: Bool = false)" to "\n    }\n", "cdc6732792ab2c76"),
            Triple("City/CompanyBuildings.swift", "extension PlacedBuildingRules" to "\n}\n", "57edc5248ddd1e88"),
            Triple("City/CompanyBuildings.swift", "public func placedBuildingQuote(" to "// MARK: - Commands", "d61aab6ce3be170a"),
            Triple("City/CompanyBuildings.swift", "public func buyOutPrice(of cell: LandCell) -> Money" to "\n    }\n", "76b6884f680d0355"),
            Triple("City/CompanyBuildings.swift", "public func buyOutPrice(of cell: LandCell, covered: Int64)" to "\n    }\n", "fbd7584a545dda15"),
            Triple("City/CompanyBuildings.swift", "mutating func fillPlacedBuildings()" to "\n    }\n", "14add74cfda00d7c"),
            Triple("City/LandValue.swift", "public enum LandValueRules" to "\n}\n", "85f1c263f91d3b79"),
            Triple("City/LandValue.swift", "private func landValueStations()" to "\n}\n", "420cce48d8a40c5a"),
            Triple("City/Terrain.swift", "func isNearWater(row: Int, column: Int) -> Bool" to "\n    }\n", "ea4a15a3fa44473a"),
            Triple("City/Terrain.swift", "func steepUnder(_ building: PlacedBuilding)" to "\n    }\n", "00a14aabf53178e1"),
            Triple("City/Terrain.swift", "func straddlesShore(_ building: PlacedBuilding)" to "\n    }\n", "14563e0d12c027fa"),
            Triple("City/Terrain.swift", "func waterUnder(_ building: PlacedBuilding)" to "\n    }\n", "83215a85543cd16e"),
            Triple("Freight/Freight.swift", "public static let floorPerTon" to "// Selling outside", "673971244f90ddfa"),
            Triple("Freight/Freight.swift", "public static func materials(forFloors floors: Int64)" to "/// The most tons any total", "90d51f596b13b118"),
            Triple("Freight/Freight.swift", "mutating func useMaterials(_ tons: Int64, at station: StationID)" to "\n    }\n", "548ff3b7f0270c94"),
            Triple("Passenger/BusRoute.swift", "public func busRoadMetres(from start: CellPosition, to end: CellPosition)" to "\n    }\n", "76ac52aa22b66556"),
            Triple("Railway/RailwayNetwork.swift", "public func isTunnelPortal(_ id: TrackNodeID)" to "\n    }\n", "13b76e1c688152ae"),
            Triple("Railway/TrackSections.swift", "public var sectionSpans: [TrackSectionSpan]" to "\n    }\n", "03347727673346b7"),
            Triple("Railway/TrackSections.swift", "func openStretches(of geometry: TrackGeometry)" to "\n    }\n", "9d177447a9798ac9"),
            Triple("Railway/TrainType.swift", "public enum TrainTraction" to "\nextension Train {", "7d6e3ebf70f8c971"),
            Triple("World/MapExpansion.swift", "static func townSeed(of tile: MapTile, from seed: UInt32)" to "\n    }\n", "f3aeda996cb86887"),
            Triple("World/MapExpansion.swift", "func firstTileNotOwned(minX: Int64, minY: Int64, maxX: Int64, maxY: Int64)" to "\n    }\n", "5034fd0485963455"),
        )
        for ((path, ends, lock) in locks) {
            val source = swift(path)
            assertTrue("$path has no ${ends.first}", ends.first in source)
            assertEquals("${ends.first} of $path changed", lock, codeHash(source.substringAfter(ends.first).substringBefore(ends.second)))
        }
    }

    @Test
    fun constantsAndNamesAreThoseOfTheSwiftSources() {
        fun constant(path: String, name: String): Long {
            val text = Regex("""static let $name(?:: \w+)? = ([\d_]+(?: << \d+)?)""").find(swift(path))!!.groupValues[1].replace("_", "")
            return text.split(" << ").map { it.toLong() }.let { if (it.size == 2) it[0] shl it[1].toInt() else it[0] }
        }
        val land = "City/Land.swift"
        assertEquals(constant(land, "maximumPerCell"), CityLand.MAXIMUM_PER_CELL)
        assertEquals(constant(land, "catchmentRadius"), CityLand.CATCHMENT_RADIUS)
        assertEquals(constant(land, "farmBelt"), CityLand.FARM_BELT)
        val demand = "City/LandDemand.swift"
        assertEquals(constant(demand, "tripsPerHundred"), LandDemRules.TRIPS_PER_HUNDRED)
        assertEquals(constant(demand, "upgradeFullness"), LandDemRules.UPGRADE_FULLNESS)
        assertEquals(constant("Freight/Freight.swift", "floorPerTon"), LandDemRules.FLOOR_PER_TON)
        assertEquals(constant("Freight/Freight.swift", "maximumTons"), LandDemRules.MAXIMUM_TONS)
        assertEquals(constant("City/PlacedBuilding.swift", "clearance"), PlacedBldgRules.CLEARANCE)
        assertEquals(constant("City/RailNoise.swift", "reach"), RailNoiseRules.REACH)
        assertEquals(constant("City/RailNoise.swift", "deckReach"), RailNoiseRules.DECK_REACH)
        assertEquals(constant("City/RoadGrid.swift", "growthReach"), RoadGrid.GROWTH_REACH)
        assertEquals(constant("Passenger/BusRoute.swift", "searchLimit"), RoadGrid.SEARCH_LIMIT.toLong())

        // One use under three names, each in Swift's order.
        val uses = Regex("""(?m)^    case (\w+)""").findAll(swift(land).substringAfter("public enum LandUse").substringBefore("\n}\n")).map { it.groupValues[1] }.toList()
        assertEquals(uses, LandBlockUse.entries.map { it.rawValue })
        assertEquals(uses, CityLandUse.entries.map { it.rawValue })
        assertEquals(uses, CityBuildingUse.entries.map { it.rawValue })
        assertEquals(CityPlacedBuildingKind.entries.map { it.rawValue }, SubsidiaryBuildingKind.entries.map { it.rawValue })

        // The catalog's order, which a museum's exhibits stand in, and what moves each type.
        val catalog = swift("Railway/TrainTypeCatalog.swift").substringAfter("static let builtIn: [TrainTypeSpec] = [")
        assertEquals(Regex("""\.init\(code: "(\w+)"""").findAll(catalog).map { it.groupValues[1] }.toList(), RollingStockType.entries.map { it.code })
        val types = swift("Railway/TrainType.swift")
        val codes = Regex("""static let (\w+) = TrainType\(listed: "(\w+)"\)""").findAll(types).associate { it.groupValues[1] to it.groupValues[2] }
        val moved = HashMap<String, String>()
        for (case in Regex("""case ((?:\.\w+(?:, )?)+): \.(\w+)""").findAll(types.substringAfter("var traction: TrainTraction {").substringBefore("default:"))) {
            for (name in case.groupValues[1].split(", ")) moved[codes.getValue(name.drop(1))] = case.groupValues[2]
        }
        assertEquals("every type named", 17, moved.size)
        for (type in RollingStockType.entries) {
            val swiftName = moved[type.code] ?: "electricMultiple"
            assertEquals(type.code, swiftName.lowercase(), RailNoiseTraction.of(type).name.replace("_", "").lowercase())
        }
    }

    // endregion

    // region Cases to follow: the land

    private val bounds = CatalogWorldBounds(100_000L, 100_000L)

    private fun home(row: Long, column: Long, residents: Long) = LandBlockCell(row, column, LandBlockUse.RESIDENTIAL, residents, 0L)

    private fun middle(row: Long, column: Long) = LandEngine.middle(row, column)

    @Test
    fun landIsReadByCellAndRadius() {
        val land = CityLand.of(listOf(home(1L, 2L, 30L), LandBlockCell(0L, 5L, LandBlockUse.OFFICE, 1L, 90L), home(1L, 1L, 7L)))
        assertEquals(listOf(0L to 5L, 1L to 1L, 1L to 2L), land.cells.map { it.row to it.column })
        assertEquals(CityLandTotals(38L, 90L), land.totals)
        assertEquals(7L, land.cell(CatalogPlanPoint(4_096L, 8_191L))!!.residents)
        assertNull(land.cell(CatalogPlanPoint(-1L, 4_096L)))
        assertEquals("the middle one side away is not closer", CityLandTotals(7L), land.totals(4_096L, middle(1L, 1L)))
        assertEquals(CityLandTotals(37L), land.totals(4_097L, middle(1L, 1L)))
        assertNull("no such station", LandEngine.landCatchment(land, null))
        assertEquals(land.totals, LandEngine.landCatchment(land, middle(1L, 3L)))
        assertEquals(
            """[{"column":5,"jobs":[90],"residents":[1],"row":0,"use":"office"},{"column":1,"residents":[7,30],"row":1,"use":"residential"}]""",
            json(land),
        )
        assertEquals(land, CityLand.fromJson(MultiRegionJson.parse(json(land))))
    }

    @Test
    fun badLandIsRefusedAndChangesNothing() {
        val world = CityLandWorld(bounds, CityLand.of(listOf(home(1L, 1L, 7L))), terrain = LandBlockTerrain.of(listOf(LandBlockPosition(3L, 3L))))
        val bad = listOf(home(24L, 25L, 1L), home(0L, 0L, 0L), home(3L, 3L, 1L))
        for (cells in bad.map(::listOf) + listOf(listOf(home(2L, 2L, 1L), home(2L, 2L, 2L)))) {
            assertEquals("$cells", LandBlockOutcome.Refused(LandBlockError.InvalidLand), LandEngine.setLand(world, cells))
        }
        val cleared = LandEngine.setLand(world.copy(cityDemand = CityDemand()), emptyList()) as LandBlockOutcome.Done
        assertTrue(cleared.value.land.isEmpty)
        for (text in listOf(
            """[{"column":0,"residents":[],"row":0,"use":"park"}]""",
            """[{"column":0,"jobs":[1],"residents":[1,2],"row":0,"use":"office"}]""",
            """[{"column":1,"residents":[1],"row":0,"use":"office"},{"column":1,"residents":[1],"row":0,"use":"office"}]""",
            """[{"column":0,"residents":[1],"row":0,"use":"moon"}]""",
        )) {
            assertThrows(text, MultiRegionDecodingException::class.java) { CityLand.fromJson(MultiRegionJson.parse(text)) }
        }
    }

    @Test
    fun aSeedDrawsThreeTownsInOppositeQuarters() {
        val centres = LandEngine.townCentres(7u, CatalogWorldBounds.STANDARD)
        val (first, second, third) = centres
        assertEquals(CatalogPlanPoint(524_288L, 524_288L), first)
        assertTrue((second.x > first.x) != (third.x > first.x) && (second.y > first.y) != (third.y > first.y))
        val towns = LandEngine.towns(7u, CatalogWorldBounds.STANDARD)
        assertNull(towns.problem(CatalogWorldBounds.STANDARD))
        assertEquals(towns, LandEngine.towns(7u, CatalogWorldBounds.STANDARD))
        assertFalse(towns == LandEngine.towns(8u, CatalogWorldBounds.STANDARD))
        // The town in the middle of the world is 260 people at its core: 65 residents, 780 jobs.
        val core = towns.cell(first)!!
        assertEquals(65L to 780L, core.residents to core.jobs)

        val wet = LandBlockTerrain.of(listOf(LandBlockPosition(128L, 128L)), listOf(LandBlockPosition(128L, 129L)))
        val founded = LandEngine.foundTowns(CityLandWorld(CatalogWorldBounds.STANDARD, terrain = wet, cityBuildings = true, cityDemand = CityDemand()), 7u)
        assertEquals(towns.cells.filterNot { it.row == 128L && it.column in 128L..129L }, founded.land.cells)
        assertEquals("a building a cell", founded.land.cells.size, founded.buildings.all.size)
        assertEquals(LandEngine.mix(founded.land.cells), founded.cityDemand!!.baseline)
    }

    // endregion

    // region Cases to follow: ridership and growth

    @Test
    fun aShareMakesFortyTripsAHundredOfTheKindMostOfIt() {
        assertNull(LandDemShare().demand)
        assertNull("one person is no trip", LandDemShare(residents = 1L).demand)
        assertEquals(StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 1L), LandDemShare(residents = 2L).demand)
        assertEquals("homes win a tie", SubsidiaryDemandKind.RESIDENTIAL, LandDemShare(50L, 50L, 50L).demand!!.kind)
        assertEquals(StationDemand(SubsidiaryDemandKind.CIVIC, 80L), LandDemShare(50L, civicJobs = 100L, leisureJobs = 50L).demand)
        assertEquals(StationDemand.MAXIMUM_DAILY_TRIPS, LandDemShare(residents = 1L shl 50).demand!!.dailyTrips)
        assertEquals(listOf(0L, 0L, 222L, 1_000L, 1_000L), listOf(0L, 40L, 50L, 85L, 100L).map { LandDemShare(it, 100L - it).homeShare })
        assertNull(LandDemShare().homeShare)
    }

    private fun station(id: Long, row: Long, column: Long, isClosed: Boolean = false) = LandDemStation(id, middle(row, column), isClosed)

    @Test
    fun stationsShareTheLandByNearnessAndAClosedOneGivesItBack() {
        val land = CityLand.of(listOf(home(5L, 5L, 100L), home(5L, 9L, 50L)))
        val world = LandDemWorld(bounds, land, listOf(station(1L, 5L, 5L), station(2L, 5L, 9L)), landDemand = false)
        val on = LandDemandEngine.setLandDemand(world, true)
        assertTrue(on.forgetsPlan)
        // Four cells away weighs 1000 - 1000 x 4² / 12.5², 898 to 1000.
        assertEquals(mapOf(1L to LandDemShare(77L), 2L to LandDemShare(73L)), LandDemandEngine.shares(land, on.world.landStations))
        assertEquals(listOf(31L, 29L), on.world.passengers.map { it.demand!!.dailyTrips })
        assertFalse("nothing new", LandDemandEngine.refresh(on.world).forgetsPlan)
        val closed = LandDemandEngine.refresh(on.world.copy(stations = listOf(station(1L, 5L, 5L), station(2L, 5L, 9L, isClosed = true))))
        assertEquals(listOf(1L to 60L), closed.world.passengers.map { it.station to it.demand!!.dailyTrips })
        val waiting = on.world.copy(passengers = on.world.passengers.map { it.copy(isBare = false) }, land = CityLand())
        assertEquals("their passengers stay", listOf(1L to null, 2L to null), LandDemandEngine.refresh(waiting).world.passengers.map { it.station to it.demand })
        assertSame("free play keeps what it has", world, LandDemandEngine.refresh(world).world)
    }

    @Test
    fun whatOtherRulesBringIsAddedInOrder() {
        val land = CityLand.of(listOf(home(5L, 5L, 100L)))
        val world = LandDemWorld(bounds, land, listOf(station(1L, 5L, 5L), station(2L, 20L, 20L, isClosed = true)), tidalDemand = true)
        val feeders = LandDemFeeders(
            shares = mapOf(1L to LandDemShare(officeJobs = 100L), 2L to LandDemShare(shopJobs = 10L)),
            outsideTrips = mapOf(1L to 7L),
            transferTrips = mapOf(1L to 2L, 2L to 0L),
            hinterlands = mapOf(1L to 9_000L),
        )
        val fed = LandDemandEngine.refresh(world) { feeders }.world.passengers.map { it.demand }
        assertEquals(StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 89L, 9_000L, homeShare = 222L), fed[0])
        assertEquals("a closed station has only what they bring", StationDemand(SubsidiaryDemandKind.SHOPPING, 4L, homeShare = 0L), fed[1])
        val alone = LandDemandEngine.refresh(world.copy(land = CityLand())) { LandDemFeeders(hinterlands = mapOf(1L to 5L)) }.world.passengers.single()
        assertEquals(StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 0L, 5L), alone.demand)
    }

    @Test
    fun aWellServedStationsLandGrowsAndSpreads() {
        val world = LandDemWorld(bounds, CityLand.of(listOf(home(5L, 5L, 390L))), listOf(station(1L, 5L, 5L)), growth = TownGrowth())
        val first = LandDemandEngine.refresh(world).world
        val seen = LandDemandEngine.growLand(first, emptyMap()).world
        assertEquals("the first midnight only looks", TownGrowth(listOf(TownGrowthPlace(1L, base = 156L, counted = 0L))), seen.growth)
        assertEquals(first.land, seen.land)
        val served = seen.copy(passengers = seen.passengers.map { it.copy(arrived = 156L) })
        val grown = LandDemandEngine.growLand(served, mapOf(1L to 1L)).world
        // 11 thousandths a day, three times over at the station's front: 390 x 3 x 11 / 1000 is 13, up to 400.
        assertEquals(listOf(home(4L, 5L, 4L), home(5L, 5L, 400L)), grown.land.cells)
        assertEquals(TownGrowthPlace(1L, 156L, 156L, lastGrowth = 38L, lastService = 1_000L, lastReached = 1L), grown.growth!!.places.single())
        val off = served.copy(growth = null, freight = LandDemFreight(lastShort = listOf(1L)))
        assertEquals("only the shortages are forgotten", off.copy(freight = LandDemFreight()), LandDemandEngine.growLand(off, mapOf(1L to 1L)).world)
    }

    @Test
    fun aFullBuildingIsRaisedButNotOnASlopeOrInTheCompanysWay() {
        class Covering(val area: Long = 0L, val isBlocked: Boolean = false) : LandDemCompany {
            override fun coveredArea(world: LandDemWorld, row: Long, column: Long) = area
            override fun isRaiseBlocked(world: LandDemWorld, row: Long, column: Long) = isBlocked
        }
        fun density(residents: Long, company: Covering, terrain: LandBlockTerrain = LandBlockTerrain()): CityBuildingDensity {
            val cell = home(5L, 5L, residents)
            val trips = LandDemShare(residents).demand!!.dailyTrips
            val world = LandDemWorld(
                bounds, CityLand.of(listOf(cell)), listOf(station(1L, 5L, 5L)), listOf(LandDemPassengers(1L, LandDemShare(residents).demand, arrived = trips)),
                growth = TownGrowth(listOf(TownGrowthPlace(1L, trips, 0L))), cityBuildings = true, buildings = CityBuildings.fitting(listOf(LandEngine.buildingCell(cell))),
                terrain = terrain, areaBuyOut = company.area > 0L,
            )
            return LandDemandEngine.growLand(world, mapOf(1L to 1L), company).world.buildings.building(5L, 5L)!!.density
        }
        // A D1 home holds 56; nine tenths of it is 50.4.
        assertEquals(CityBuildingDensity.D1, density(50L, Covering()))
        assertEquals(CityBuildingDensity.D2, density(51L, Covering()))
        assertEquals(CityBuildingDensity.D1, density(51L, Covering(isBlocked = true)))
        assertEquals(CityBuildingDensity.D1, density(51L, Covering(), LandBlockTerrain.of(emptyList(), listOf(LandBlockPosition(5L, 5L)))))
        // With six parts in 56 covered it holds 50, and 45 is nine tenths of it.
        val part = Covering(CityLand.CELL_AREA * 6L / 56L)
        assertEquals(CityBuildingDensity.D1 to CityBuildingDensity.D2, density(44L, part) to density(45L, part))
    }

    // endregion

    // region Cases to follow: the player's buildings

    private fun at(x: Long, y: Long) = CatalogPlanPoint(x, y)

    private fun refusal(world: PlacedBldgWorld, kind: CityPlacedBuildingKind, centre: CatalogPlanPoint, look: Long = 0L, city: PlacedBldgCity = PlacedBldgCity.None) =
        (PlacedBuildingEngine.buildingPlacement(world, kind, centre, look, city) as? PlacedBldgOutcome.Refused)?.error

    @Test
    fun aBuildingIsRefusedForTheFirstThingInItsWay() {
        val house = CityPlacedBuildingKind.HOUSE
        val network = TrackClearanceNetwork(
            listOf(TrackClearanceNode(1L, TrackClearancePoint(0L, 40_000L)), TrackClearanceNode(2L, TrackClearancePoint(90_000L, 40_000L))),
            listOf(TrackClearanceEdge(1L, 1L, 2L)),
        )
        val terrain = LandBlockTerrain.of(listOf(LandBlockPosition(1L, 1L)), listOf(LandBlockPosition(1L, 3L)))
        val world = PlacedBldgWorld(bounds, terrain = terrain, stations = listOf(LandDemStation(4L, at(60_000L, 60_000L))), network = network, hasTourism = false)
        assertEquals(PlacedBldgError.InvalidLook, refusal(world, house, at(-9L, 0L), look = house.looks.toLong()))
        assertEquals(PlacedBldgError.SightNeedsTourism, refusal(world, CityPlacedBuildingKind.TEMPLE, at(0L, 0L)))
        assertEquals(PlacedBldgError.OutOfBounds(at(511L, 512L)), refusal(world, house, at(511L, 512L)))
        assertNull("the corner itself will do", refusal(world, house, at(512L, 512L)))
        // 512 to its side and 128 of clearance: 640 is clear, 639 not.
        assertEquals(PlacedBldgError.BuildingOnTrack(1L), refusal(world, house, at(20_000L, 40_639L)))
        assertNull(refusal(world, house, at(20_000L, 40_640L)))
        assertEquals(PlacedBldgError.BuildingOnStation(4L), refusal(world, house, at(60_639L, 60_000L)))
        assertNull(refusal(world, house, at(60_640L, 60_000L)))
        assertEquals(PlacedBldgError.OnWater(1L, 1L), refusal(world, house, at(5_000L, 5_000L)))
        assertEquals(PlacedBldgError.OnSteepSlope(1L, 3L), refusal(world, house, at(13_000L, 5_000L)))
        assertEquals(PlacedBldgError.NeedsShore, refusal(world, CityPlacedBuildingKind.WHARF, at(20_000L, 20_000L)))
        assertNull(refusal(world, CityPlacedBuildingKind.WHARF, at(8_192L, 6_000L)))
        assertEquals(PlacedBldgError.IdsExhausted, refusal(world.copy(nextID = Long.MAX_VALUE), house, at(20_000L, 20_000L)))

        val placed = (PlacedBuildingEngine.placeBuilding(world, house, at(20_000L, 20_000L)) as PlacedBldgOutcome.Done).value
        assertEquals(2L, placed.world.nextID)
        assertFalse(placed.refreshesDemand)
        assertEquals(PlacedBldgError.BuildingOverlaps(1L), refusal(placed.world, house, at(21_023L, 20_000L)))
        assertNull("touching shares no ground", refusal(placed.world, house, at(21_024L, 20_000L)))
        val museum = CityPlacedBuildingKind.RAILWAY_MUSEUM
        val open = world.copy(hasTourism = true, ownedTypes = listOf(RollingStockType.A, RollingStockType.STEAM))
        val shown = (PlacedBuildingEngine.placeBuilding(open, museum, at(20_000L, 20_000L)) as PlacedBldgOutcome.Done).value
        assertEquals(open.ownedTypes, shown.building.exhibits)
        assertEquals(PlacedBldgError.MuseumAlreadyBuilt(1L), refusal(shown.world, museum, at(-9L, 0L)))
    }

    @Test
    fun aTunnelIsNotInTheWayButItsOpenEndsAre() {
        val ends = listOf(TrackClearanceNode(1L, TrackClearancePoint(0L, 40_000L)), TrackClearanceNode(2L, TrackClearancePoint(8_192L, 40_000L)))
        fun network(edge: TrackClearanceEdge) = PlacedBldgWorld(bounds, network = TrackClearanceNetwork(ends, listOf(edge)))
        val tunnel = network(TrackClearanceEdge(1L, 1L, 2L, structure = TrackClearanceStructure.TUNNEL))
        assertNull(refusal(tunnel, CityPlacedBuildingKind.HOUSE, at(4_096L, 40_000L)))
        val sections = listOf(
            TrackClearanceSection(TrackClearanceSectionKind.CUTTING, 2L),
            TrackClearanceSection(TrackClearanceSectionKind.TUNNEL, 4L),
            TrackClearanceSection(TrackClearanceSectionKind.SURFACE, 2L),
        )
        val part = network(TrackClearanceEdge(1L, 1L, 2L, structure = TrackClearanceStructure.AUTOMATIC, sections = sections))
        assertNull(refusal(part, CityPlacedBuildingKind.HOUSE, at(4_096L, 40_000L)))
        assertEquals(PlacedBldgError.BuildingOnTrack(1L), refusal(part, CityPlacedBuildingKind.HOUSE, at(1_024L, 40_000L)))
        assertEquals(PlacedBldgError.BuildingOnTrack(1L), refusal(part, CityPlacedBuildingKind.HOUSE, at(7_168L, 40_000L)))
    }

    @Test
    fun aLineThroughACornerTouchesTheBox() {
        fun touches(minX: Long, minY: Long, maxX: Long, maxY: Long) = PlacedBuildingEngine.crosses(at(0L, 0L), at(10L, 10L), minX, minY, maxX, maxY)
        assertTrue("below the line", touches(5L, 0L, 8L, 5L))
        assertFalse(touches(6L, 0L, 9L, 5L))
        assertTrue("above it", touches(0L, 5L, 5L, 8L))
        assertFalse(touches(0L, 6L, 5L, 9L))
    }

    @Test
    fun boughtOutByAreaACellGivesUpTheShareCovered() {
        val land = CityLand.of(listOf(LandBlockCell(2L, 2L, LandBlockUse.COMMERCIAL, 40L, 400L)))
        val town = Town(bounds).apply {
            this.land = land
            areaBuyOut = true
        }
        // A 32 m office in the cell's corner covers a quarter of it.
        val office = town.place(CityPlacedBuildingKind.OFFICE, at(9_216L, 9_216L)) as PlacedBldgOutcome.Done
        assertEquals(10L to 100L, office.value.building.residents to office.value.building.jobs)
        assertEquals(30L to 300L, office.value.world.land.cells.single().let { it.residents to it.jobs })
        assertTrue(office.value.refreshesDemand)
        // The next quarter is a third of what is left.
        val next = town.place(CityPlacedBuildingKind.OFFICE, at(11_264L, 9_216L)) as PlacedBldgOutcome.Done
        assertEquals(10L to 100L, next.value.building.residents to next.value.building.jobs)
    }

    @Test
    fun aManagedCompanyPaysOrIsRefused() {
        val price = object : PlacedBldgCity {
            override fun quote(world: PlacedBldgWorld, kind: CityPlacedBuildingKind, centre: CatalogPlanPoint) =
                PlacedBldgQuote(Money(500L), Money(300L), Money(200L))
        }
        val poor = PlacedBldgWorld(bounds, balance = Money(999L))
        val shop = CityPlacedBuildingKind.SHOP
        assertEquals(PlacedBldgError.InsufficientFunds(Money(1_000L), Money(999L)), refusal(poor, shop, at(9_000L, 9_000L), city = price))
        assertNull(refusal(poor.copy(unlimitedFunds = true), shop, at(9_000L, 9_000L), city = price))
        val done = (PlacedBuildingEngine.placeBuilding(poor.copy(balance = Money(1_000L)), shop, at(9_000L, 9_000L), city = price) as PlacedBldgOutcome.Done).value
        assertEquals(Money.ZERO, done.world.balance)
        assertEquals(Money(500L) to Money(500L), done.building.buildingCost to done.building.landCost)
    }

    // endregion

    // region Cases to follow: the noise

    @Test
    fun levelsAreTheDecisionsTable() {
        assertEquals(1_000_000L, RailNoiseRules.ENERGY[0])
        assertTrue((1..RailNoiseRules.HIGHEST_LEVEL).all { RailNoiseRules.ENERGY[it] > RailNoiseRules.ENERGY[it - 1] })
        fun levels(traction: RailNoiseTraction, freight: Boolean = false, day: Long = 120_000L): List<Int> {
            val emission = RailNoiseSource(traction, freight, dayTrains = day, nightTrains = 0L).level()!!
            return listOf(1_600L, 3_200L, 6_400L, 12_800L, 25_600L).map { RailNoiseEngine.receivedLevel(emission, it) }
        }
        assertEquals(listOf(647, 617, 587, 557, 527), levels(RailNoiseTraction.ELECTRIC_MULTIPLE))
        assertEquals(listOf(697, 667, 637, 607, 577), levels(RailNoiseTraction.DIESEL_MULTIPLE))
        assertEquals(listOf(757, 727, 697, 667, 637), levels(RailNoiseTraction.DIESEL_LOCO_HAULED, freight = true))
        val night = RailNoiseSource(RailNoiseTraction.STEAM, dayTrains = 0L, nightTrains = 100_000L)
        assertEquals("one by night is three by day", night.level(), night.copy(dayTrains = 300_000L, nightTrains = 0L).level())
        assertNull(night.copy(nightTrains = 0L).level())
        val fast = RailNoiseSource(RailNoiseTraction.HIGH_SPEED, isFreight = true, isFast = true, dayTrains = 100_000L, nightTrains = 0L)
        assertEquals(740 to 710, fast.level() to fast.level(slowed = true))
    }

    @Test
    fun theWayToTheListenerTakesItsShare() {
        fun level(kind: TrackClearanceSectionKind, portal: Boolean = false, distance: Long = 1_600L) =
            RailNoiseEngine.receivedLevel(700, distance, kind, portal)
        assertEquals(listOf(700, 700, 650, 730, 730, 0), TrackClearanceSectionKind.entries.map { level(it) })
        assertEquals(730, level(TrackClearanceSectionKind.TUNNEL, portal = true))
        val beyond = RailNoiseRules.DECK_REACH + 1L
        assertEquals("a deck is no louder past 100 m", level(TrackClearanceSectionKind.SURFACE, distance = beyond), level(TrackClearanceSectionKind.VIADUCT, distance = beyond))
        assertEquals(listOf(700, 655, 610, 565), listOf(1_600L, 3_200L, 6_400L, 12_800L).map { RailNoiseEngine.receivedLevel(700, it, soft = true) })
        assertEquals("never nearer than 12.5 m", 730, RailNoiseEngine.receivedLevel(700, 0L))
        assertTrue(RailNoiseEngine.receivedLevel(700, 32_768L) > 0)
        assertEquals("512 m and no further", 0, RailNoiseEngine.receivedLevel(700, 32_769L))
        assertEquals(listOf(0, 30, 80, 110, 150), RailNoiseBarrierRank.entries.map { it.insertionLoss() })
        assertEquals(listOf(0, 15, 40, 110, 150), RailNoiseBarrierRank.entries.map { it.insertionLoss(highRise = true) })
        assertEquals(listOf(0, 1, 1, 2, 3, 4, 5, 5), listOf(549, 550, 599, 600, 650, 700, 750, 1_200).map { RailNoiseBand.of(it).ordinal })
    }

    @Test
    fun runsCountByTheirDaysAndTheHourEachLegLeaves() {
        val track = InterlockingNetwork(
            listOf(InterlockingNode(1L, listOf(InterlockingNodeEnd(1L, emptyList()))), InterlockingNode(2L, listOf(InterlockingNodeEnd(1L, emptyList())))),
            listOf(InterlockingEdge(1L, 1L, 2L, 50_000L)),
        )
        val platforms = listOf(EmptyRunPlatPlatform(1L, 1L, 0L, 512L), EmptyRunPlatPlatform(2L, 1L, 49_488L, 50_000L))
        fun run(hour: Long, days: Int) = EmptyRunPlatLineRun(0, 1, List(2) { EmptyRunPlatRunTime(hour * 3_600L, hour * 3_600L) }, days)
        // Every day at 8, five days a week at 23, one at 26, which is 2 at night.
        val line = EmptyRunPlatLine(1L, listOf(1L, 2L), trains = listOf(1L), runs = listOf(run(8L, 127), run(23L, 0b0111110), run(26L, 1)))
        val service = RailNoiseService(
            EmptyRunPlatNetwork(track, platforms),
            listOf(RailNoiseLine(line, topSpeed = 110L)),
            listOf(RailNoiseTrain(1L, RailNoiseTraction.DIESEL_MULTIPLE, 110L)),
            paths = { _, _, _, start, _ -> if (start.traversal.direction == InterlockingDirection.FORWARD) EmptyRunPlatPath(emptyList(), null, 49_488L) else null },
        )
        val source = RailNoiseSource(RailNoiseTraction.DIESEL_MULTIPLE, dayTrains = 1_000L, nightTrains = 857L)
        assertEquals(listOf(RailNoiseEdgeTraffic(1L, listOf(source))), RailNoiseEngine.railTraffic(service))
        assertEquals("a line without trains sends none", emptyList<Any>(), RailNoiseEngine.railTraffic(service.copy(trains = emptyList())))

        val nodes = listOf(TrackClearanceNode(1L, TrackClearancePoint(10_000L, 50_000L)), TrackClearanceNode(2L, TrackClearancePoint(60_000L, 50_000L)))
        val network = TrackClearanceNetwork(nodes, listOf(TrackClearanceEdge(1L, 1L, 2L)))
        val traffic = RailNoiseEngine.railTraffic(service)
        assertEquals(1_000L, RailNoiseEngine.townDieselSharePermille(network, traffic, listOf(RailNoiseStation(7L, at(30_000L, 50_000L))), 7L))
        assertEquals("too far", 0L, RailNoiseEngine.townDieselSharePermille(network, traffic, listOf(RailNoiseStation(7L, at(30_000L, 120_000L))), 7L))
        assertNull(RailNoiseEngine.townDieselSharePermille(network, traffic, emptyList(), 7L))
        assertTrue(RailNoiseEngine.townDieselSharesPermille(network, traffic, listOf(RailNoiseStation(7L, at(30_000L, 50_000L), isDepot = true))).isEmpty())
        // A cell whose middle is 1,200 from the track, over hard and over soft ground.
        val soft = RailNoiseEngine.railNoiseGrid(RailNoiseWorld(bounds, network), traffic)
        val hard = RailNoiseEngine.railNoiseGrid(RailNoiseWorld(bounds, network, land = CityLand.of(listOf(home(12L, 8L, 5L)))), traffic)
        assertEquals(RailNoiseEngine.level(listOf(source), false)!! + 12, hard.decibels(12L, 8L))
        assertEquals(RailNoiseEngine.level(listOf(source), false)!! + 18, soft.decibels(12L, 8L))
        assertEquals(0, soft.decibels(0L, 0L))
    }

    /** Edges end to end along y, at each of [ends], numbered from 1. */
    private fun straight(y: Long, vararg ends: Long, structures: List<TrackClearanceStructure> = emptyList()) = TrackClearanceNetwork(
        ends.mapIndexed { index, x -> TrackClearanceNode(index + 1L, TrackClearancePoint(x, y)) },
        (1 until ends.size).map { TrackClearanceEdge(it.toLong(), it.toLong(), it + 1L, structure = structures.getOrElse(it - 1) { TrackClearanceStructure.SURFACE }) },
    )

    private val fast = listOf(RailNoiseSource(RailNoiseTraction.HIGH_SPEED, isFast = true, dayTrains = 100_000L, nightTrains = 0L))

    @Test
    fun aTunnelBetweenOpenTracksIsHeardAtBothPortals() {
        val network = straight(50_000L, 10_000L, 30_000L, 50_480L, 70_000L, structures = listOf(TrackClearanceStructure.SURFACE, TrackClearanceStructure.TUNNEL))
        assertEquals(listOf(false, true, true, false), (1L..4L).map { RailNoiseEngine.isTunnelPortal(network, it) })
        val asked = HashSet<Int>()
        RailNoiseEngine.railNoiseGrid(RailNoiseWorld(bounds, network), listOf(RailNoiseEdgeTraffic(2L, fast))) { site ->
            asked.add(site.length)
            RailNoiseBarrierRank.NONE
        }
        assertEquals("the first and the last of its twenty lengths", setOf(0, 19), asked)
    }

    @Test
    fun trackIsQuieterWhereItSlowsTrainsAndACellOnItLiesToItsRight() {
        val traffic = listOf(RailNoiseEdgeTraffic(1L, fast))
        val world = RailNoiseWorld(bounds, straight(50_000L, 10_000L, 50_960L), speedLimits = mapOf(1L to listOf(TrackSpeedLimit(0L, 20_480L, 200L), TrackSpeedLimit(20_480L, 40_960L, 251L))))
        fun levels(world: RailNoiseWorld) = RailNoiseEngine.railNoiseGrid(world, traffic).let { it.decibels(12L, 5L) to it.decibels(12L, 10L) }
        val (before, after) = levels(world)
        assertEquals("without curves' limits", before, after)
        assertEquals(before - 30 to after, levels(world.copy(curveSpeedLimits = true)))

        val along = RailNoiseWorld(bounds, straight(51_200L, 10_000L, 50_960L))
        val walled = RailNoiseEngine.railNoiseGrid(along, traffic) { if (it.side == RailNoiseSide.LEFT) RailNoiseBarrierRank.FULL_ACOUSTIC_TUBE else RailNoiseBarrierRank.NONE }
        val open = RailNoiseEngine.railNoiseGrid(along, traffic)
        assertEquals(open.decibels(12L, 5L), walled.decibels(12L, 5L))
        assertEquals("north of eastbound track is its left", open.decibels(11L, 5L) - 150, walled.decibels(11L, 5L))
    }

    private fun railway(line: RailNoiseLine, trains: Int, platforms: List<EmptyRunPlatPlatform> = emptyList(), paths: RailNoisePaths = RailNoisePaths { _, _, _, _, _ -> null }) =
        RailNoiseService(
            EmptyRunPlatNetwork(
                InterlockingNetwork(
                    (1L..4L).map { InterlockingNode(it, emptyList()) },
                    (1L..3L).map { InterlockingEdge(it, it, it + 1L, 10_000L) },
                ),
                platforms,
            ),
            listOf(line), List(trains) { RailNoiseTrain(it + 1L, RailNoiseTraction.ELECTRIC_MULTIPLE, 110L) }, paths = paths,
        )

    private fun passes(service: RailNoiseService) = RailNoiseEngine.railTraffic(service).associate { it.edge to it.sources.single().let { one -> one.dayTrains to one.nightTrains } }

    private fun ahead(vararg edges: Long, distance: Long = 9_000L) =
        EmptyRunPlatPath(edges.map { InterlockingTraversal(it, InterlockingDirection.FORWARD) }, 5_000L, distance)

    @Test
    fun aHeadwayIsAsWideAsTheTrainsItHasNeed() {
        val start = EmptyRunPlatPosition(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 512L)
        fun line(isRing: Boolean, legs: List<EmptyRunPlatPath>, turnbacks: Set<Int> = emptySet()) = RailNoiseLine(
            EmptyRunPlatLine(1L, listOf(1L, 2L), trains = listOf(1L, 2L, 3L), isRing = isRing), topSpeed = 110L, levelAt = { ServiceLevelKind.PEAK },
            streams = listOf(
                RailNoiseStream(listOf(1L, 2L, 3L), RailNoiseJourney(start, legs, 60L, isRing, turnbacks), mapOf(ServiceLevelKind.PEAK to RailNoisePlan(4L, 5L))),
            ),
        )
        // Four trains both ways are two this way: one every 30 minutes, 960 of the day and 480 of the night.
        assertEquals(mapOf(1L to (32_000L to 16_000L), 2L to (32_000L to 16_000L)), passes(railway(line(isRing = true, listOf(ahead(2L), ahead(1L))), 3)))
        // Out over 1 and 2, back over 2 and 1, and round again at the middle of its four legs.
        val turning = passes(railway(line(isRing = false, listOf(ahead(2L), ahead(1L), ahead(), ahead()), turnbacks = setOf(1)), 3))
        assertEquals("three trains run, one every 20 minutes", mapOf(1L to (144_000L to 72_000L), 2L to (96_000L to 48_000L)), turning)
    }

    @Test
    fun aRunLeavesTheFirstBerthOfEquallyShortWays() {
        val run = EmptyRunPlatLineRun(0, 1, List(2) { EmptyRunPlatRunTime(30_000L, 30_000L) })
        val line = RailNoiseLine(EmptyRunPlatLine(1L, listOf(1L, 2L), trains = listOf(1L), runs = listOf(run)), topSpeed = 110L)
        fun service(back: Long) = railway(line, 1, listOf(EmptyRunPlatPlatform(1L, 1L, 1_000L, 2_000L))) { _, _, _, start, _ ->
            if (start.traversal.direction == InterlockingDirection.FORWARD) ahead(2L) else ahead(3L, distance = back)
        }
        assertEquals(setOf(1L, 2L), passes(service(back = 9_000L)).keys)
        assertEquals(setOf(1L, 3L), passes(service(back = 8_999L)).keys)
    }

    // endregion

    // region Cases to follow: the roads

    private fun cell(row: Long, column: Long) = LandBlockPosition(row, column)

    private fun roads(vararg stations: LandDemStation, towns: List<CatalogPlanPoint> = listOf(middle(10L, 10L))) =
        RoadGridEngine.enableRoads(RoadGridWorld(bounds, stations = stations.toList(), balance = Money(10_000_000L)), towns)

    @Test
    fun aStationRoadIsPaidByTheMetre() {
        val world = roads(station(1L, 10L, 14L), station(2L, 16L, 14L), station(3L, 20L, 10L), station(4L, 11L, 11L))
        assertEquals(9, world.roads!!.cells.size)
        val straight = (RoadGridEngine.buildStationRoad(world, 1L) as RoadGridOutcome.Done).value
        assertEquals(RoadGridStationQuote(listOf(cell(10L, 14L), cell(10L, 13L), cell(10L, 12L)), cell(10L, 11L), 192L, Money(2_880_000L)), straight.quote)
        assertEquals(Money(7_120_000L), straight.world.balance)
        assertEquals(straight.quote.cells.toSet(), straight.world.roads!!.built)
        val corner = (RoadGridEngine.stationRoadQuote(world, 2L) as RoadGridOutcome.Done).value
        assertEquals("three across corners, two straight on", 3L * 90L + 2L * 64L, corner.metres)
        assertEquals(RoadGridOutcome.Refused(RoadGridError.RoadTooFar), RoadGridEngine.stationRoadQuote(world, 3L))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.StationOnRoad(4L)), RoadGridEngine.stationRoadQuote(world, 4L))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.UnknownStation(9L)), RoadGridEngine.stationRoadQuote(world, 9L))
        val wet = world.copy(terrain = LandBlockTerrain.of(listOf(cell(10L, 13L))))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.OnWater(10L, 13L)), RoadGridEngine.buildStationRoad(wet, 1L))
        val poor = world.copy(balance = Money(2_879_999L))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.InsufficientFunds(Money(2_880_000L), poor.balance)), RoadGridEngine.buildStationRoad(poor, 1L))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.RoadsNotEnabled), RoadGridEngine.buildStationRoad(world.copy(roads = null), 1L))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.RoadsEnabled), RoadGridEngine.turnOnRoads(world, emptyList()))
    }

    @Test
    fun theirOwnRoadIsTheirsToTakeUpButForABus() {
        val world = roads(station(1L, 10L, 14L))
        val way = (11L..14L).map { cell(10L, it) }
        val laid = (RoadGridEngine.buildRoad(world, way) as RoadGridOutcome.Done).value
        assertEquals(way.drop(1) to 192L, laid.quote.cells to laid.quote.metres)
        assertTrue(laid.quote.taken.isEmpty())
        val real = (RoadGridEngine.buildRoad(world.copy(isRealMap = true), way) as RoadGridOutcome.Done).value
        assertEquals("on a real map the city's cell is theirs too", way.take(1), real.quote.taken)
        assertEquals(way.toSet(), real.world.roads!!.built)
        assertEquals(RoadGridOutcome.Refused(RoadGridError.InvalidRoads), RoadGridEngine.buildRoad(world, listOf(cell(1L, 1L), cell(1L, 3L))))
        val steep = world.copy(terrain = LandBlockTerrain.of(emptyList(), listOf(cell(10L, 13L))))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.RoadTooSteep(10L, 13L)), RoadGridEngine.buildRoad(steep, way))

        assertEquals(RoadGridOutcome.Refused(RoadGridError.NotOwnRoad(10L, 11L)), RoadGridEngine.removeRoads(laid.world, way))
        val bus = laid.world.copy(busRoutes = listOf(RoadGridBusRoute(5L, listOf(cell(10L, 9L)), station = 1L)))
        assertEquals(RoadGridOutcome.Refused(RoadGridError.RoadInUse(5L)), RoadGridEngine.removeRoads(bus, listOf(cell(10L, 13L))))
        val gone = (RoadGridEngine.removeRoads(laid.world, way.drop(1)) as RoadGridOutcome.Done).value
        assertEquals(world.roads, gone.roads)
        assertEquals(5L * 64L, RoadGridEngine.roadMetres(laid.world.roads!!, cell(10L, 9L), cell(10L, 14L)))
        assertNull(RoadGridEngine.roadMetres(gone.roads!!, cell(10L, 9L), cell(10L, 14L)))
    }

    @Test
    fun aTownsRoadsGrowACellAMonthTowardItsNearestStation() {
        var world = roads(station(1L, 10L, 15L))
        for (column in 12L..15L) {
            world = RoadGridEngine.growRoads(world)
            val grown = world.roads!!
            assertEquals(9L + column - 11L, grown.cells.size.toLong())
            assertTrue(grown.hasRoad(10L, column))
        }
        assertEquals("there", world, RoadGridEngine.growRoads(world))
        val peopled = roads(station(1L, 10L, 15L)).copy(land = CityLand.of(listOf(home(11L, 12L, 5L))))
        assertTrue("where someone lives first", RoadGridEngine.growRoads(peopled).roads!!.hasRoad(11L, 12L))
        val nearest = RoadGrid(cells = setOf(cell(3L, 3L), cell(3L, 5L), cell(5L, 3L)))
        assertEquals(cell(3L, 3L), nearest.nearestRoad(cell(4L, 4L), 3L))
        assertNull(nearest.nearestRoad(cell(20L, 20L), 3L))
        assertEquals("five away both, the lower row", cell(5L, 10L), RoadGrid(cells = setOf(cell(13L, 14L), cell(5L, 10L))).nearestRoad(cell(10L, 10L), 9L))
    }

    // endregion

    // region Saves

    private fun savedWorld(name: String): MultiRegionJsonObject =
        MultiRegionJsonObject(MultiRegionJsonObject(MultiRegionJson.parse(repository("SaveFixtures/$name.json"))).value("world"))

    @Test
    fun saveFixturesReadAndWriteAsTheyWere() {
        val counts = IntArray(3)
        val names = listOf(
            "v46-subsidiary", "v71-park-temple", "v72-roads", "v73-bus-route", "v74-school-hospital-night-market", "v75-city-bus-roads",
            "v107-full-end-south-island", "v107-terminal-platform-wait", "v118-venues",
        )
        for (name in names) {
            val world = savedWorld(name)
            val size = MultiRegionJsonObject(world.value("bounds")).let { CatalogWorldBounds(it.long("width"), it.long("height")) }
            world.optional("land")?.let { saved ->
                val land = CityLand.fromJson(saved)
                assertEquals(name, MultiRegionJson.encode(saved), json(land))
                assertNull(name, land.problem(size))
                counts[0] += land.cells.size
            }
            world.optional("placedBuildings")?.let { saved ->
                val placed = MultiRegionJson.list(saved, PlacedBldg::fromJson)
                assertEquals(name, MultiRegionJson.encode(saved), MultiRegionJson.encode(placed))
                assertNull(name, PlacedBuildingEngine.problem(placed, world.long("nextPlacedBuildingID"), size))
                counts[1] += placed.size
            }
            world.optional("roads")?.let { saved ->
                val roads = RoadGrid.fromJson(saved)
                assertEquals(name, MultiRegionJson.encode(saved), json(roads))
                assertNull(name, roads.problem(size))
                counts[2] += roads.allCells.size
            }
        }
        assertTrue("every kind is in some save: ${counts.toList()}", counts.all { it > 0 })
    }

    // endregion

    // region GameCore's answers: rules on their own

    private fun Draws.source() = RailNoiseSource(
        traction = RailNoiseTraction.entries[index(7)], isFreight = one(2L), isFast = one(2L),
        dayTrains = if (one(4L)) 0L else next(400_000L), nightTrains = if (one(3L)) 0L else next(200_000L),
    )

    @Test
    fun levelsAreGameCores() = assertAnswers(21_611L, 17_201, "1b22be0361fd432c") { d ->
        fun wide() = 1L + d.next(1L shl (1L + d.next(62L)).toInt())
        for (energy in RailNoiseRules.ENERGY) line(energy)
        repeat(4_000) {
            val a = wide()
            val b = wide()
            line("${RailNoiseEngine.decibels(a)} ${RailNoiseEngine.tenLog(a, b)} ${RailNoiseEngine.sum(a, b)}")
            val one = d.source()
            line("${s(one.level())} ${s(one.level(slowed = true))}")
            val list = List(d.index(5)) { d.source() }
            line("${s(RailNoiseEngine.level(list, slowed = false))} ${s(RailNoiseEngine.level(list, slowed = true))}")
            val emission = (d.next(1_300L) - 100L).toInt()
            val distance = d.next(d.of(2_000L, 8_000L, 36_000L))
            val kind = TrackClearanceSectionKind.entries[d.index(6)]
            val portal = d.one(2L)
            val soft = d.one(2L)
            val barrier = RailNoiseBarrierRank.entries[d.index(5)]
            val high = d.one(2L)
            val level = RailNoiseEngine.receivedLevel(emission, distance, kind, portal, soft, barrier, high)
            line("${s(RailNoiseEngine.structureTerm(kind, portal, distance))} ${RailNoiseEngine.distanceLoss(distance, soft)} $level ${RailNoiseBand.of(level).ordinal}")
        }
    }

    @Test
    fun sharesAreGameCores() = assertAnswers(21_612L, 12_000, "c4c7e47ec346ede3") { d ->
        fun count() = if (d.one(3L)) 0L else d.next(d.of(4L, 60L, 5_000L, 300_000L))
        repeat(4_000) {
            val one = LandDemShare(count(), count(), count(), count(), count())
            line("${one.people} ${json(one.demand)} ${s(one.homeShare)}")
            line(LandDemandEngine.grown(d.next(20_000L) - 50L, d.next(40L) - 5L))
            val size = 1 + d.index(8)
            val plain = List(size) { if (d.one(4L)) 0L else d.next(500L) }
            val steered = plain.map { it * (10L + d.next(15L)) }
            val room = List(size) { if (d.one(4L)) 0L else d.next(400L) }
            line(LandDemandEngine.steeredShares(d.next(3_000L), plain, steered, room).joinToString(","))
        }
    }

    private fun Draws.point(span: Long) = CatalogPlanPoint(next(span), next(span))

    private fun Draws.kind() = CityPlacedBuildingKind.entries[index(19)]

    @Test
    fun whatComesNearIsGameCores() = assertAnswers(21_613L, 6_000, "b51c268c11d1b840") { d ->
        repeat(3_000) {
            val span = d.of(4_000L, 12_000L, 40_000L)
            val a = PlacedBldg(1L, d.kind(), d.point(span))
            val b = PlacedBldg(2L, d.kind(), d.point(span))
            val path = List(1 + d.index(4)) { d.point(span) }
            line("${a.minX} ${a.minY} ${a.maxX} ${a.maxY} ${a.overlaps(b)} ${PlacedBuildingEngine.isNear(path[0], a)} ${PlacedBuildingEngine.comesNear(path, a)}")
            val start = d.point(span)
            val end = d.point(span)
            val c1 = d.point(span)
            val c2 = d.point(span)
            val curve = if (d.one(2L)) TrackClearanceCurve.Straight else TrackClearanceCurve.Cubic(c1, c2)
            val structure = TrackClearanceStructure.entries[d.index(4)]
            val shape = TrackClearanceGeometry.of(TrackClearancePoint(start.x, start.y), TrackClearancePoint(end.x, end.y), curve)
            if (shape == null) {
                line("none")
                return@repeat
            }
            val sections = ArrayList<TrackClearanceSection>()
            if (d.one(2L)) {
                var left = ((shape.length + 1_023L) / 1_024L).toInt()
                while (left > 0) {
                    val lengths = 1 + d.index(left)
                    sections.add(TrackClearanceSection(TrackClearanceSectionKind.entries[d.index(6)], lengths.toLong()))
                    left -= lengths
                }
            }
            val edge = TrackClearanceEdge(1L, 1L, 2L, curve, structure = if (sections.isEmpty()) structure else TrackClearanceStructure.AUTOMATIC, sections = sections)
            val open = PlacedBuildingEngine.openStretches(edge, shape)
            val spans = RailNoiseEngine.sectionSpans(edge, shape.length).joinToString(",") { "${it.kind.name.lowercase()} ${it.start} ${it.end}" }
            line("${shape.length} $spans ${open.joinToString("|", transform = ::pts)} ${open.map { PlacedBuildingEngine.comesNear(it, a) }}")
        }
    }

    private fun Draws.bounds(least: Long, span: Long) = CatalogWorldBounds(least + next(span), least + next(span))

    @Test
    fun townsAreGameCores() = assertAnswers(21_614L, 120, "828d931e54bb6eab") { d ->
        repeat(60) {
            val seed = d.next(1L shl 32).toUInt()
            val size = if (d.one(5L)) CatalogWorldBounds.STANDARD else d.bounds(20_000L, 1L shl 20)
            line(json(LandEngine.towns(seed, size)))
            line(pts(LandEngine.townCentres(seed, size)))
        }
    }

    private fun Draws.cell(row: Long, column: Long): LandBlockCell {
        val use = LandBlockUse.entries[index(8)]
        if (use == LandBlockUse.PARK) return LandBlockCell(row, column, use, 0L, 0L, if (one(5L)) next(101L) else null)
        var residents = of(0L, next(50L), next(450L))
        var jobs = of(0L, next(100L), next(1_500L))
        if (residents + jobs == 0L) {
            residents = 1L
            jobs = 2L
        }
        return LandBlockCell(row, column, use, residents, jobs, if (one(5L)) next(101L) else null)
    }

    @Test
    fun landIsGameCores() = assertAnswers(21_615L, 5_280, "6b0d5780172bf4b6") { d ->
        repeat(120) {
            val size = d.bounds(20_000L, 80_000L)
            val rows = LandBlocksEngine.rows(size)
            val columns = LandBlocksEngine.columns(size)
            var land = CityLand((0L until rows).flatMap { row -> (0L until columns).mapNotNull { column -> if (d.one(3L)) d.cell(row, column) else null } })
            line("$rows $columns ${land.totals.residents} ${land.totals.jobs} ${json(land)}")
            line(s(land.problem(size)))
            line(s(land.problem(CatalogWorldBounds(40_000L, 40_000L))))
            repeat(20) {
                val q = CatalogPlanPoint(d.next(140_000L) - 20_000L, d.next(140_000L) - 20_000L)
                val radius = d.next(60_000L) - 2_000L
                val seen = StringBuilder()
                land.forEachCell(radius, q) { index, squared -> seen.append("$index:$squared ") }
                val totals = land.totals(radius, q)
                val under = land.cell(q)?.let { "${it.row}.${it.column}.${it.use.rawValue}.${it.residents}.${it.jobs}.${s(it.coverage)}" }
                line("${s(under)} ${totals.residents} ${totals.jobs} $seen")
            }
            (0L until rows * columns).firstOrNull { land.cell(it / columns, it % columns) == null }?.let { extra ->
                land = land.inserting(d.cell(extra / columns, extra % columns))
                line(json(land))
            }
            repeat(20) {
                val text = d.landRuns()
                line(
                    try {
                        CityLand.fromJson(MultiRegionJson.parse(text)).let { "ok ${json(it)} ${s(it.problem(size))}" }
                    } catch (_: MultiRegionDecodingException) {
                        "refused"
                    },
                )
            }
        }
    }

    /** Runs of land as a save has them, now and then with something wrong. */
    private fun Draws.landRuns(): String {
        val runs = ArrayList<String>()
        var row = 0L
        var column = 0L
        repeat(index(5)) {
            if (one(3L)) {
                row += 1L + next(3L)
                column = next(20L)
            } else {
                column += if (one(12L)) -1L else next(3L)
            }
            val count = if (one(15L)) 0L else 1L + next(3L)
            val use = of("residential", "office", "civic", "park", if (one(6L)) "moon" else "leisure")
            fun list(count: Long, most: Long) = (0L until count).map { if (use == "park" && !one(9L)) 0L else next(most) }.joinToString(",", "[", "]")
            val run = StringBuilder("""{"row":${if (one(40L)) -1L else row},"column":${if (one(60L)) Long.MAX_VALUE else column},"use":"$use","residents":${list(count, 900L)}""")
            if (one(2L)) {
                run.append(""","jobs":${list(if (one(12L)) count + 1L else count, if (one(20L)) 200_000L else 900L)}""")
            } else if (one(5L)) {
                run.append(""","jobs":null""")
            }
            if (one(3L)) run.append(""","coverage":${list(count, if (one(8L)) 130L else 101L)}""")
            runs.add("$run}")
            column += count
        }
        return runs.joinToString(",", "[", "]")
    }

    // endregion

    // region A city of its own

    /**
     * A world as the runs below change it, every part in one place. What the five
     * files ask of `CompanyBuildings.swift` and `LandValue.swift` is ported here,
     * for the tests alone, so that the runs go through the whole of a midnight and
     * of a purchase.
     */
    private class Town(val bounds: CatalogWorldBounds) {
        var land = CityLand()
        var terrain = LandBlockTerrain()
        var cityBuildings = false
        var buildings = CityBuildings.EMPTY
        var cityDemand: CityDemand? = null
        var footprints = false
        var areaBuyOut = false
        var hasTourism = false
        var stations = emptyList<LandDemStation>()
        var placed = emptyList<PlacedBldg>()
        var nextID = 1L
        var balance = Money.ZERO
        var unlimitedFunds = false
        var rules = WorldRuleModifiers()
        var isManaged = false
        var landDemand = false
        var tidalDemand = false
        var growth: TownGrowth? = null
        var zones = Zoning()
        var passengers = emptyList<LandDemPassengers>()
        var freight: LandDemFreight? = null
        var network: TrackClearanceNetwork? = null
        var ownedTiles: List<ZoningTile>? = null
        var ownedTypes = emptyList<RollingStockType>()

        val rows: Long get() = LandBlocksEngine.rows(bounds)
        val columns: Long get() = LandBlocksEngine.columns(bounds)

        val landWorld: CityLandWorld get() = CityLandWorld(bounds, land, null, terrain, cityBuildings, buildings, cityDemand)

        fun take(world: CityLandWorld) {
            land = world.land
            buildings = world.buildings
            cityDemand = world.cityDemand
        }

        /** Whether the company's buildings keep the city's off [cell], land not yet in place. */
        fun keepsOff(cell: LandBlockCell): Boolean = isClaimed(cell.row, cell.column, side(cell))

        val demandWorld: LandDemWorld
            get() = LandDemWorld(
                bounds, land, stations, passengers, landDemand, isManaged, tidalDemand, growth, cityBuildings, buildings, cityDemand, zones, terrain, placed, areaBuyOut, freight,
            )

        fun take(world: LandDemWorld) {
            land = world.land
            passengers = world.passengers
            landDemand = world.landDemand
            growth = world.growth
            buildings = world.buildings
            cityDemand = world.cityDemand
            placed = world.placed
            freight = world.freight
        }

        val placingWorld: PlacedBldgWorld
            get() = PlacedBldgWorld(
                bounds, land, buildings, terrain, stations, network, placed, nextID, balance, unlimitedFunds, hasTourism, areaBuyOut, ownedTypes,
            )

        fun place(kind: CityPlacedBuildingKind, centre: CatalogPlanPoint, look: Long = 0L): PlacedBldgOutcome<PlacedBldgPlaced> {
            val placing = PlacedBuildingEngine.placeBuilding(placingWorld, kind, centre, look, city)
            if (placing is PlacedBldgOutcome.Done) {
                val world = placing.value.world
                land = world.land
                buildings = world.buildings
                placed = world.placed
                nextID = world.nextID
                balance = world.balance
            }
            return placing
        }

        // What a building covers and claims.

        private fun area(building: PlacedBldg, row: Long, column: Long): Long {
            val minX = column * CELL
            val minY = row * CELL
            val width = minOf(building.maxX, minX + CELL) - maxOf(building.minX, minX)
            val height = minOf(building.maxY, minY + CELL) - maxOf(building.minY, minY)
            return if (width > 0L && height > 0L) width * height else 0L
        }

        private fun covered(row: Long, column: Long): Long = minOf(CityLand.CELL_AREA, placed.sumOf { area(it, row, column) })

        private fun side(density: CityBuildingDensity): Long = listOf(1_280L, 1_792L, 2_176L, 2_560L)[density.ordinal]

        private fun fitting(cell: LandBlockCell): CityBuildingDensity = CityBuilding.fitting(LandEngine.buildingCell(cell), 1L).density

        private fun side(cell: LandBlockCell): Long = if (footprints) side(fitting(cell)) else 2_560L

        private fun side(row: Long, column: Long): Long {
            if (!footprints) return 2_560L
            buildings.building(row, column)?.let { return side(it.density) }
            return land.cell(row, column)?.let { side(it) } ?: side(CityBuildingDensity.D1)
        }

        private fun claims(building: PlacedBldg, row: Long, column: Long, side: Long): Boolean {
            val c = PlacedBldgRules.CLEARANCE
            val minX = column * CELL + (CELL - side) / 2L
            val minY = row * CELL + (CELL - side) / 2L
            return building.minX - c < minX + side && minX < building.maxX + c && building.minY - c < minY + side && minY < building.maxY + c
        }

        private fun isClaimed(row: Long, column: Long, side: Long = side(row, column)): Boolean = when {
            placed.isEmpty() -> false
            areaBuyOut -> covered(row, column) == CityLand.CELL_AREA
            else -> placed.any { claims(it, row, column, side) }
        }

        // What land is worth.

        private fun isNear(a: CatalogPlanPoint, b: CatalogPlanPoint): Boolean =
            (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) < 25_600L * 25_600L

        private fun tenths(source: CityLandUse, target: CityLandUse): Long = when (source) {
            CityLandUse.RESIDENTIAL -> when (target) {
                CityLandUse.COMMERCIAL -> 9L
                CityLandUse.OFFICE, CityLandUse.LEISURE -> 3L
                CityLandUse.CIVIC -> 5L
                else -> 0L
            }
            CityLandUse.COMMERCIAL -> when (target) {
                CityLandUse.RESIDENTIAL -> 9L
                CityLandUse.OFFICE -> 5L
                CityLandUse.LEISURE -> 3L
                else -> 0L
            }
            CityLandUse.OFFICE -> when (target) {
                CityLandUse.RESIDENTIAL -> 5L
                CityLandUse.COMMERCIAL -> 9L
                CityLandUse.CIVIC -> 3L
                else -> 0L
            }
            CityLandUse.INDUSTRIAL -> when (target) {
                CityLandUse.RESIDENTIAL -> -9L
                CityLandUse.COMMERCIAL -> 3L
                CityLandUse.OFFICE -> 5L
                else -> 0L
            }
            CityLandUse.AGRICULTURAL -> when (target) {
                CityLandUse.COMMERCIAL -> 3L
                CityLandUse.INDUSTRIAL, CityLandUse.LEISURE -> 5L
                else -> 0L
            }
            CityLandUse.LEISURE -> when (target) {
                CityLandUse.RESIDENTIAL -> 3L
                CityLandUse.COMMERCIAL -> 9L
                CityLandUse.CIVIC -> 5L
                else -> 0L
            }
            CityLandUse.CIVIC -> when (target) {
                CityLandUse.COMMERCIAL -> 3L
                CityLandUse.LEISURE -> 5L
                else -> 0L
            }
            CityLandUse.PARK -> 0L
        }

        /** The tenths the uses round [point] lift land of [target], and those they drop it, each use once. */
        private fun industry(point: CatalogPlanPoint, target: CityLandUse, excluded: Long? = null): Pair<Long, Long> {
            val near = placed.filter { it.id != excluded && isNear(it.centre, point) }.map { it.kind.use }.toSet().map { tenths(it, target) }
            return minOf(14L, near.filter { it > 0L }.sum()) to near.filter { it < 0L }.sum()
        }

        private fun near(point: CatalogPlanPoint) = LandDemCivics(
            school = placed.any { it.kind == CityPlacedBuildingKind.SCHOOL && isNear(it.centre, point) },
            hospital = placed.any { it.kind == CityPlacedBuildingKind.HOSPITAL && isNear(it.centre, point) },
        )

        private class Worth(val base: Long, val service: Long, val rest: Long) {
            val value: Long get() = (base + service * 45L + rest).coerceIn(1_500L, 150_000L)
        }

        private fun base(use: LandBlockUse): Long = when (use) {
            LandBlockUse.RESIDENTIAL -> 6_000L
            LandBlockUse.COMMERCIAL, LandBlockUse.LEISURE -> 9_000L
            LandBlockUse.OFFICE -> 10_500L
            LandBlockUse.INDUSTRIAL -> 4_500L
            LandBlockUse.CIVIC -> 7_500L
            LandBlockUse.AGRICULTURAL -> 1_800L
            LandBlockUse.PARK -> 3_600L
        }

        private fun base(building: CityBuilding): Long =
            base(LandBlockUse.entries[building.use.ordinal]) * listOf(1_000L, 1_250L, 1_600L, 2_000L)[building.density.ordinal] / 1_000L

        private fun worth(row: Long, column: Long, excluded: Long? = null): Worth {
            val building = buildings.building(row, column)
            val use = building?.let { LandBlockUse.entries[it.use.ordinal] } ?: land.cell(row, column)?.use
            val point = LandEngine.middle(row, column)
            val reach = CityLand.CATCHMENT_RADIUS * CityLand.CATCHMENT_RADIUS
            var score = -1L
            var reached = 0L
            for (place in growth?.places.orEmpty()) {
                val station = stations.first { it.id == place.station }
                if (!landDemand || !isManaged || place.lastService <= 0L || station.isClosed) continue
                val squared = (point.x - station.point.x) * (point.x - station.point.x) + (point.y - station.point.y) * (point.y - station.point.y)
                if (squared >= reach) continue
                val one = (1_000L - squared * 1_000L / reach) * place.lastService / 1_000L
                if (one > score) {
                    score = one
                    reached = place.lastReached
                }
            }
            val isByPark = placed.any { it.kind == CityPlacedBuildingKind.PARK && isNear(it.centre, point) } ||
                (row - 6L..row + 6L).any { r ->
                    (column - 6L..column + 6L).any { c -> land.cell(r, c)?.use == LandBlockUse.PARK && isNear(LandEngine.middle(r, c), point) }
                }
            val isZoned = zones.zone(row, column)?.use != null && placed.any { isNear(it.centre, point) }
            val (lift, drop) = use?.let { industry(point, LandEngine.cityUse(it), excluded) } ?: (0L to 0L)
            // Water within two and a half cells.
            val isByWater = (-2L..2L).any { dr -> (-2L..2L).any { dc -> dr * dr + dc * dc <= 6L && terrain.isWater(row + dr, column + dc) } }
            val civics = near(point)
            return Worth(
                base = if (building != null) base(building) else use?.let(::base) ?: 3_000L,
                service = maxOf(0L, score),
                rest = 3_000L * reached + (if (isByPark) 1_800L else 0L) + maxOf(if (isZoned) 1_800L else 0L, lift * 300L) + drop * 300L +
                    (if (isByWater) 1_800L else 0L) + (if (civics.school) 2_700L else 0L) + (if (civics.hospital) 1_500L else 0L),
            )
        }

        /** What the land under [building] is worth to the company: with the mean base round it, when that is more. */
        private fun companyWorth(building: PlacedBldg): Worth {
            val row = LandEngine.cellIndex(building.centre.y)
            val column = LandEngine.cellIndex(building.centre.x)
            val worth = worth(row, column, excluded = building.id)
            val bases = ArrayList<Long>()
            for (r in row - 1L..row + 1L) {
                for (c in column - 1L..column + 1L) {
                    val isOwn = if (areaBuyOut) area(building, r, c) == CityLand.CELL_AREA else claims(building, r, c, side(r, c))
                    if ((r == row && c == column) || r !in 0L until rows || c !in 0L until columns || isOwn || isClaimed(r, c)) continue
                    bases.add(buildings.building(r, c)?.let(::base) ?: 3_000L)
                }
            }
            if (bases.isEmpty() || bases.sum() / bases.size <= worth.base) return worth
            return Worth(bases.sum() / bases.size, worth.service, worth.rest)
        }

        private fun buyOut(cell: LandBlockCell): Long {
            val density = buildings.building(cell.row, cell.column)?.density ?: fitting(cell)
            val side = side(cell.row, cell.column) / WorldCoordinate.UNITS_PER_METRE
            val ground = cell.coverage?.let { 4_096L * it / 100L } ?: (side * side)
            val storey = cell.coverage?.let { ground } ?: CityBuilding.FLOOR_AREA
            val floor = if (cell.use == LandBlockUse.PARK) 0L else storey * density.floors
            return (floor * 12_000L + ground * worth(cell.row, cell.column).value) * 120L / 100L
        }

        private fun filled(building: PlacedBldg): PlacedBldg {
            val service = companyWorth(building).service
            fun count(now: Long, room: Long): Long =
                if (service > 0L) minOf(room, now + maxOf(1L, room * (20L + service * 80L / 1_000L) / 1_000L)) else maxOf(0L, now - maxOf(1L, now * 20L / 1_000L))
            return building.copy(residents = count(building.residents, building.kind.capacity.residents), jobs = count(building.jobs, building.kind.capacity.jobs))
        }

        val city = object : PlacedBldgCity {
            override fun quote(world: PlacedBldgWorld, kind: CityPlacedBuildingKind, centre: CatalogPlanPoint): PlacedBldgQuote? {
                if (!isManaged) return null
                val building = PlacedBldg(0L, kind, centre)
                val out = if (areaBuyOut) {
                    cityShares(world, building).sumOf { share ->
                        buyOut(share.cell).let { it / CityLand.CELL_AREA * share.area + it % CityLand.CELL_AREA * share.area / CityLand.CELL_AREA }
                    }
                } else {
                    cityCells(world, building).sumOf(::buyOut)
                }
                return PlacedBldgQuote(
                    building = rules.constructionCost(Money(kind.floorArea * 12_000L)),
                    land = rules.constructionCost(Money(kind.footprintArea * companyWorth(building).value)),
                    buyOut = rules.constructionCost(Money(out)),
                )
            }

            override fun cityCells(world: PlacedBldgWorld, building: PlacedBldg): List<LandBlockCell> {
                val c = PlacedBldgRules.CLEARANCE
                return (LandEngine.cellIndex(building.minY - c)..LandEngine.cellIndex(building.maxY + c)).flatMap { row ->
                    (LandEngine.cellIndex(building.minX - c)..LandEngine.cellIndex(building.maxX + c)).mapNotNull { column ->
                        world.land.cell(row, column)?.takeIf { claims(building, row, column, side(row, column)) }
                    }
                }
            }

            override fun cityShares(world: PlacedBldgWorld, building: PlacedBldg): List<PlacedBldgShare> = building.rows.flatMap { row ->
                building.columns.mapNotNull { column -> world.land.cell(row, column)?.let { PlacedBldgShare(it, area(building, row, column)) } }
            }

            override fun coveredArea(world: PlacedBldgWorld, row: Long, column: Long): Long = covered(row, column)

            override fun firstTileNotOwned(world: PlacedBldgWorld, building: PlacedBldg): ZoningTile? {
                val owned = ownedTiles ?: return null
                return (building.minY / TILE..(building.maxY - 1L) / TILE)
                    .flatMap { row -> (building.minX / TILE..(building.maxX - 1L) / TILE).map { column -> ZoningTile(row, column) } }
                    .firstOrNull { it !in owned }
            }
        }

        /** The company's buildings in a midnight, each asked of the world the night has come to. */
        val company = object : LandDemCompany {
            private fun <T> on(world: LandDemWorld, ask: Town.() -> T): T {
                take(world)
                return ask()
            }

            override fun coveredArea(world: LandDemWorld, row: Long, column: Long): Long = covered(row, column)

            override fun isClaimed(world: LandDemWorld, row: Long, column: Long): Boolean = on(world) { isClaimed(row, column) }

            override fun isRaiseBlocked(world: LandDemWorld, row: Long, column: Long): Boolean = on(world) {
                val next = buildings.building(row, column)?.density?.next
                footprints && !areaBuyOut && next != null && isClaimed(row, column, side(next))
            }

            override fun nearCivics(world: LandDemWorld, point: CatalogPlanPoint): LandDemCivics = near(point)

            override fun industryLift(world: LandDemWorld, point: CatalogPlanPoint, use: LandBlockUse): Long = industry(point, LandEngine.cityUse(use)).first

            override fun landValues(world: LandDemWorld, positions: List<LandBlockPosition>): List<Long> =
                on(world) { positions.map { worth(it.row, it.column).value } }

            override fun filled(world: LandDemWorld): List<PlacedBldg> = on(world) { placed.map(::filled) }
        }

        companion object {
            const val CELL: Long = CityLand.CELL_LENGTH
            const val TILE: Long = 1L shl 20
        }
    }

    /** Buildings on each of [cells], some of them raised. */
    private fun Draws.buildings(cells: List<LandBlockCell>): CityBuildings {
        var buildings = CityBuildings.fitting(cells.map(LandEngine::buildingCell))
        for (cell in cells) repeat(maxOf(0, index(5) - 2)) { buildings = buildings.raise(CityBuildingCell(cell.row, cell.column)) }
        return buildings
    }

    private fun Draws.town(): Town = Town(bounds(60_000L, 110_000L)).apply {
        balance = Money(if (one(6L)) next(300_000_000L) else 1L shl 45)
        val water = ArrayList<LandBlockPosition>()
        val steep = ArrayList<LandBlockPosition>()
        val cells = ArrayList<LandBlockCell>()
        val dense = 2L + next(5L)
        for (row in 0L until rows) {
            for (column in 0L until columns) {
                val roll = next(24L)
                if (roll == 0L) water.add(LandBlockPosition(row, column)) else if (roll == 1L) steep.add(LandBlockPosition(row, column))
                if (roll != 0L && one(dense)) cells.add(cell(row, column))
            }
        }
        if (!one(4L)) terrain = LandBlockTerrain.of(water, steep)
        land = CityLand(cells)
        footprints = one(2L)
        areaBuyOut = one(2L)
        if (one(2L)) cityDemand = CityDemand(baseline = if (one(3L)) null else CityMix(shopJobs = next(900_000L), workJobs = next(1_500_000L)))
        if (!one(4L)) {
            cityBuildings = true
            buildings = buildings(cells)
        }
        hasTourism = !one(6L)
        stations = List(1 + index(6)) { LandDemStation(it + 1L, CatalogPlanPoint(next(bounds.width), next(bounds.height)), isClosed = one(7L)) }
    }

    private fun text(building: PlacedBldg): String = with(building) {
        "$id.${kind.rawValue}.${centre.x}.${centre.y}.$residents.$jobs.${buildingCost.amount}.${landCost.amount}.$look.${exhibits.joinToString("+") { it.code }}"
    }

    private fun text(error: PlacedBldgError): String = when (error) {
        PlacedBldgError.InvalidLook -> "look"
        PlacedBldgError.SightNeedsTourism -> "tourism"
        is PlacedBldgError.MuseumAlreadyBuilt -> "museum ${error.id}"
        is PlacedBldgError.OutOfBounds -> "out ${error.centre.x} ${error.centre.y}"
        is PlacedBldgError.MapTileNotOwned -> "tile ${error.tile.row} ${error.tile.column}"
        is PlacedBldgError.BuildingOverlaps -> "overlaps ${error.id}"
        is PlacedBldgError.BuildingOnTrack -> "track ${error.edge}"
        is PlacedBldgError.BuildingOnStation -> "station ${error.station}"
        PlacedBldgError.NeedsShore -> "shore"
        is PlacedBldgError.OnWater -> "water ${error.row} ${error.column}"
        is PlacedBldgError.OnSteepSlope -> "steep ${error.row} ${error.column}"
        PlacedBldgError.IdsExhausted -> "ids"
        is PlacedBldgError.InsufficientFunds -> "funds ${error.required.amount} ${error.available.amount}"
    }

    private fun sum(town: Town): String = "${town.land.cells.size} ${town.land.totals.residents} ${town.land.totals.jobs}"

    @Test
    fun newLandIsGameCores() = assertAnswers(21_616L, 741, "208744a81cbc0fd8") { d ->
        repeat(60) {
            val town = d.town()
            repeat(d.index(4)) { town.place(d.kind(), d.point(60_000L)) }
            line("${sum(town)} ${texts(town.placed.map(::text))}")
            town.take(LandEngine.foundTowns(town.landWorld, d.next(1L shl 32).toUInt(), town::keepsOff))
            line("${json(town.land)} ${json(town.buildings)} ${json(town.cityDemand)}")
            repeat(6) {
                var cells = List(1 + d.index(30)) { d.cell(d.next(16L), d.next(16L)) }
                if (!d.one(4L)) cells = cells.distinctBy { it.position }.filterNot { town.terrain.isWater(it.row, it.column) }
                when (val changed = LandEngine.setLand(town.landWorld, cells, town::keepsOff)) {
                    is LandBlockOutcome.Done -> {
                        town.take(changed.value)
                        line("${json(town.land)} ${json(town.buildings)} ${json(town.cityDemand)}")
                    }
                    is LandBlockOutcome.Refused -> line(if (changed.error == LandBlockError.InvalidLand) "land" else "other")
                }
            }
            for (station in town.stations) LandEngine.landCatchment(town.land, station.point)!!.let { line("${it.residents} ${it.jobs}") }
            line(LandEngine.landCatchment(town.land, null) == null)
        }
    }

    private fun Draws.zone(town: Town) = repeat(index(5)) {
        val zone = ZoningZone.entries[index(8)]
        val row = next(town.rows)
        val column = next(town.columns)
        val rows = row..minOf(town.rows - 1L, row + next(10L))
        val columns = column..minOf(town.columns - 1L, column + next(10L))
        val zoned = ZoningEngine.setZone(town.zones, town.bounds, zone, rows, columns, town.terrain)
        if (zoned is LandBlockOutcome.Done) town.zones = zoned.value.zones
    }

    private fun riders(town: Town): String = town.passengers.joinToString(" ") { "${it.station}:${json(it.demand)}:${it.arrived}" }

    @Test
    fun midnightsAreGameCores() = assertAnswers(21_617L, 1_617, "7afa2aa76a456567") { d ->
        repeat(70) {
            val town = d.town()
            d.zone(town)
            repeat(d.index(9)) {
                val placing = town.place(d.kind(), CatalogPlanPoint(d.next(town.bounds.width), d.next(town.bounds.height)))
                if (placing is PlacedBldgOutcome.Done) {
                    val last = town.placed.last()
                    val capacity = last.kind.capacity
                    town.placed = town.placed.dropLast(1) + last.copy(residents = d.next(capacity.residents + 1L), jobs = d.next(capacity.jobs + 1L))
                }
            }
            town.tidalDemand = d.one(2L)
            if (d.one(2L)) town.freight = LandDemFreight(buildingMaterials = !d.one(5L))
            line(riders(town))
            town.take(LandDemandEngine.setLandDemand(town.demandWorld, true).world)
            line("free ${riders(town)}")
            town.growth = if (d.one(12L)) null else TownGrowth()
            town.isManaged = true
            town.take(LandDemandEngine.refresh(town.demandWorld).world)
            line(riders(town))
            line(
                LandDemandEngine.shares(town.land, town.demandWorld.landStations, town.placed).entries.sortedBy { it.key }.joinToString(";") { (id, share) ->
                    "$id ${share.residents} ${share.officeJobs} ${share.shopJobs} ${share.civicJobs} ${share.leisureJobs}"
                },
            )
            repeat(7) {
                val reached = HashMap<Long, Long>()
                town.passengers = town.passengers.map { record ->
                    val served = if (d.one(6L)) 0L else (record.demand?.dailyTrips ?: 0L) * (400L + d.next(700L)) / 1_000L
                    if (!d.one(8L)) reached[record.station] = d.next(9L)
                    record.copy(arrived = record.arrived + served)
                }
                town.freight?.let { freight ->
                    val stock = freight.materials.toMutableMap()
                    for (station in town.stations) {
                        if (!d.one(2L)) continue
                        val tons = 1L + d.next(900L)
                        stock[station.id] = LandDemMaterials(tons, byTrain = d.next(tons + 1L))
                    }
                    town.freight = freight.copy(materials = stock)
                }
                town.take(LandDemandEngine.growLand(town.demandWorld, reached, town.company).world)
                line("${sum(town)} ${riders(town)} ${json(town.growth)} ${json(town.cityDemand)}")
                line(town.placed.joinToString(" ") { "${it.residents}.${it.jobs}" })
                town.freight?.let { freight ->
                    line("${texts(freight.materials.entries.sortedBy { it.key }.map { "${it.key}.${it.value.tons}.${it.value.byTrain}" })} ${freight.materialsUsed} ${freight.lastShort}")
                }
            }
            line("${json(town.land)} ${json(town.buildings)}")
            town.take(LandDemandEngine.setLandDemand(town.demandWorld, false).world)
            line("${riders(town)} ${json(town.growth)}")
        }
    }

    @Test
    fun placingIsGameCores() = assertAnswers(21_618L, 4_730, "9e14d154f5693c89") { d ->
        repeat(110) {
            val town = d.town()
            d.zone(town)
            val size = town.bounds
            town.landDemand = true
            town.growth = TownGrowth(
                town.stations.mapNotNull {
                    if (d.one(4L)) null else TownGrowthPlace(it.id, base = 10L + d.next(400L), counted = 0L, lastService = d.next(1_001L), lastReached = d.next(6L))
                },
            )
            town.isManaged = !d.one(4L)
            town.unlimitedFunds = d.one(10L)
            if (d.one(20L)) town.nextID = Long.MAX_VALUE
            town.rules = WorldRuleModifiers(noCosts = d.one(12L), constructionCostMultiplierPermille = 500L + d.next(1_500L))
            val nodes = ArrayList<TrackClearanceNode>()
            val edges = ArrayList<TrackClearanceEdge>()
            for (z in listOf(d.of(0L, 1_024L, 1_025L, -1_024L), -3_072L)) {
                if (!d.one(2L)) continue
                for (south in listOf(0L, size.height / 2L)) {
                    val point = TrackClearancePoint(6_000L + d.next(size.width - 12_000L), south + 2_000L + d.next(size.height / 2L - 4_000L), z)
                    nodes.add(TrackClearanceNode(nodes.size + 1L, point))
                }
                val structure = when (z) {
                    0L -> TrackClearanceStructure.SURFACE
                    1_024L -> TrackClearanceStructure.ELEVATED
                    1_025L -> TrackClearanceStructure.BRIDGE
                    else -> TrackClearanceStructure.TUNNEL
                }
                edges.add(TrackClearanceEdge(edges.size + 1L, nodes.size - 1L, nodes.size.toLong(), structure = structure))
            }
            town.network = TrackClearanceNetwork(nodes, edges)
            if (d.one(12L)) town.ownedTiles = listOf(ZoningTile(0L, 1L))
            town.ownedTypes = List(d.index(4)) { if (d.one(4L)) null else RollingStockType.entries[d.index(RollingStockType.entries.size)] }.filterNotNull().distinct().sorted()
            line("${town.stations.size} ${nodes.size} ${town.balance.amount}")
            repeat(40) {
                val kind = if (d.one(12L)) CityPlacedBuildingKind.RAILWAY_MUSEUM else d.kind()
                var centre = CatalogPlanPoint(d.next(size.width), d.next(size.height))
                fun near(point: CatalogPlanPoint, reach: Long) = CatalogPlanPoint(point.x + d.next(2L * reach) - reach, point.y + d.next(2L * reach) - reach)
                val choice = d.next(5L)
                if (choice == 0L && town.placed.isNotEmpty()) {
                    centre = near(town.placed[d.index(town.placed.size)].centre, 4_000L)
                } else if (choice == 1L) {
                    centre = near(town.stations[d.index(town.stations.size)].point, 3_000L)
                } else if (choice == 2L && nodes.isNotEmpty()) {
                    val pair = d.index(nodes.size / 2) * 2
                    val along = d.next(1_001L)
                    val from = nodes[pair].position
                    val to = nodes[pair + 1].position
                    centre = CatalogPlanPoint(from.x + (to.x - from.x) * along / 1_000L + d.next(5_000L) - 2_500L, from.y + (to.y - from.y) * along / 1_000L)
                }
                val look = if (d.one(8L)) d.next(4L) - (if (d.one(5L)) 1L else 0L) else 0L
                val plan = when (val planned = PlacedBuildingEngine.buildingPlacement(town.placingWorld, kind, centre, look, town.city)) {
                    is PlacedBldgOutcome.Done -> text(planned.value)
                    is PlacedBldgOutcome.Refused -> text(planned.error)
                }
                when (val done = town.place(kind, centre, look)) {
                    is PlacedBldgOutcome.Done -> line("${plan == text(done.value.building)} $plan ${town.balance.amount} ${sum(town)} ${town.buildings.all.size}")
                    is PlacedBldgOutcome.Refused -> line("${plan == text(done.error)} $plan")
                }
            }
            line("${MultiRegionJson.encode(town.placed)} ${s(PlacedBuildingEngine.problem(town.placed, town.nextID, size))} ${town.nextID}")
            line("${json(town.land)} ${json(town.buildings)}")
        }
    }

    @Test
    fun savedBuildingsAreReadAsGameCoreReadsThem() = assertAnswers(21_619L, 4_000, "6ce6618eb42e765c") { d ->
        fun amount(): Long = when {
            d.one(3L) -> 0L
            d.one(40L) -> if (d.one(2L)) -1L else (1L shl 50) + 1L
            else -> d.next(1L shl 40)
        }
        repeat(4_000) {
            var id = 0L
            val saved = List(d.index(4)) { k ->
                id += if (d.one(40L)) 0L else 1L + d.next(3L)
                val kind = d.kind()
                val text = StringBuilder("""{"id":${if (d.one(80L)) 0L else id},"kind":"${if (d.one(80L)) "castle" else kind.rawValue}"""")
                text.append(""","centre":{"x":${k * 20_000L + d.next(15_000L) + (if (d.one(20L)) 0L else 4_000L)},"y":${if (d.one(100L)) 1L shl 40 else 4_000L + d.next(70_000L)}}""")
                if (d.one(2L)) text.append(""","residents":${d.next(kind.capacity.residents + (if (d.one(15L)) 3L else 1L))}""")
                if (d.one(2L)) text.append(""","jobs":${d.next(kind.capacity.jobs + (if (d.one(15L)) 3L else 1L))}""")
                if (d.one(3L)) text.append(""","buildingCost":${amount()}""")
                if (d.one(3L)) text.append(""","landCost":${if (d.one(30L)) "null" else amount()}""")
                if (d.one(4L)) {
                    val books = if (d.one(3L)) {
                        val month = d.next(40L) - (if (d.one(9L)) 60L else 0L)
                        val total = Money(amount())
                        SubsidiaryBooks(month, SubsidiaryMonth(Money(amount()), Money(d.next(900L))), totalSales = total)
                    } else {
                        SubsidiaryBooks()
                    }
                    text.append(""","books":${json(books)}""")
                }
                if (d.one(3L)) text.append(""","look":${d.next(4L) - (if (d.one(20L)) 1L else 0L)}""")
                if (d.one(4L)) text.append(""","visitors":${amount()}""")
                if (d.one(5L)) {
                    val exhibits = List(d.index(4)) { if (d.one(30L)) "ufo" else RollingStockType.entries[d.index(RollingStockType.entries.size)].code }
                    text.append(exhibits.joinToString(",", ""","exhibits":[""", "]") { "\"$it\"" })
                }
                "$text}"
            }
            val next = id + d.next(12L)
            line(
                try {
                    val read = MultiRegionJson.list(MultiRegionJson.parse(saved.joinToString(",", "[", "]")), PlacedBldg::fromJson)
                    "${MultiRegionJson.encode(read)} ${s(PlacedBuildingEngine.problem(read, next, CatalogWorldBounds(80_000L, 80_000L)))}"
                } catch (_: MultiRegionDecodingException) {
                    "refused"
                },
            )
        }
    }

    // endregion

    // region GameCore's answers: roads

    private fun text(error: RoadGridError): String = when (error) {
        RoadGridError.RoadsEnabled -> "enabled"
        RoadGridError.RoadsNotEnabled -> "off"
        RoadGridError.InvalidRoads -> "invalid"
        is RoadGridError.OnWater -> "water ${error.row} ${error.column}"
        is RoadGridError.RoadTooSteep -> "roadsteep ${error.row} ${error.column}"
        is RoadGridError.NotOwnRoad -> "notown ${error.row} ${error.column}"
        is RoadGridError.RoadInUse -> "inuse ${error.route}"
        is RoadGridError.UnknownStation -> "unknown ${error.id}"
        is RoadGridError.StationOnRoad -> "onroad ${error.id}"
        RoadGridError.RoadTooFar -> "far"
        is RoadGridError.InsufficientFunds -> "funds ${error.required.amount} ${error.available.amount}"
    }

    private fun text(quote: RoadGridStationQuote): String = "${texts(quote.cells.map(::p))} ${p(quote.joins)} ${quote.metres} ${quote.price.amount}"

    @Test
    fun roadsAreGameCores() = assertAnswers(21_620L, 8_752, "40d6109377b69290") { d ->
        repeat(90) {
            val town = d.town()
            val size = town.bounds
            val isRealMap = d.one(3L)
            val rules = WorldRuleModifiers(noCosts = d.one(12L), constructionCostMultiplierPermille = 500L + d.next(1_500L))
            var world = RoadGridWorld(
                size, null, town.terrain, town.land, town.stations, isRealMap = isRealMap, rules = rules, balance = town.balance, unlimitedFunds = d.one(10L),
            )
            fun anyCell(over: Long) = LandBlockPosition(d.next(town.rows + over), d.next(town.columns + over))
            fun change(done: String, outcome: RoadGridOutcome<RoadGridWorld>) = when (outcome) {
                is RoadGridOutcome.Done -> {
                    world = outcome.value
                    line(done)
                }
                is RoadGridOutcome.Refused -> line(text(outcome.error))
            }
            for (step in 0 until 45) {
                when (d.next(9L)) {
                    0L -> {
                        val towns = List(d.index(4)) { CatalogPlanPoint(d.next(size.width + 9_000L) - 3_000L, d.next(size.height + 9_000L) - 3_000L) }
                        if (d.one(3L)) change("on", RoadGridOutcome.Done(RoadGridEngine.enableRoads(world, towns))) else change("turned", RoadGridEngine.turnOnRoads(world, towns))
                    }
                    1L -> {
                        val block = LandBlock(d.next(4L), d.next(4L))
                        val cells = List(d.index(25)) { LandBlockPosition(block.row * 16L + d.next(if (d.one(12L)) 17L else 16L), block.column * 16L + d.next(16L)) }
                        change("set", RoadGridEngine.setRoads(world, cells, listOf(block)))
                    }
                    2L, 3L -> {
                        val id = 1L + d.index(town.stations.size + (if (d.one(9L)) 1 else 0))
                        when (val quoted = RoadGridEngine.stationRoadQuote(world, id)) {
                            is RoadGridOutcome.Done -> line("quote ${text(quoted.value)}")
                            is RoadGridOutcome.Refused -> line(text(quoted.error))
                        }
                        when (val built = RoadGridEngine.buildStationRoad(world, id)) {
                            is RoadGridOutcome.Done -> change(text(built.value.quote), RoadGridOutcome.Done(built.value.world))
                            is RoadGridOutcome.Refused -> line(text(built.error))
                        }
                    }
                    4L, 5L -> {
                        var at = anyCell(if (d.one(20L)) 3L else 0L)
                        world.roads?.let { grid ->
                            if (d.one(2L) && grid.allCells.isNotEmpty()) at = grid.allCells.sorted()[d.index(grid.allCells.size)]
                        }
                        val dr = d.next(3L) - 1L
                        val dc = d.next(3L) - 1L
                        val way = List(d.of(d.index(3), d.index(20), if (d.one(20L)) 300 else 5)) {
                            at.also { at = LandBlockPosition(it.row + (if (d.one(4L)) d.next(3L) - 1L else dr), it.column + (if (d.one(4L)) d.next(3L) - 1L else dc)) }
                        }
                        when (val built = RoadGridEngine.buildRoad(world, way)) {
                            is RoadGridOutcome.Done -> built.value.quote.let { quote ->
                                val text = "${texts(quote.cells.map(::p))} ${quote.metres} ${quote.price.amount} ${texts(quote.taken.map(::p))}"
                                change(text, RoadGridOutcome.Done(built.value.world))
                            }
                            is RoadGridOutcome.Refused -> line(text(built.error))
                        }
                    }
                    6L -> {
                        val own = world.roads?.built?.sorted().orEmpty()
                        if (own.isEmpty()) {
                            line("nothing")
                            continue
                        }
                        var cells = List(1 + d.index(3)) { own[d.index(own.size)] }
                        if (d.one(8L)) cells = cells + anyCell(0L)
                        change("removed", RoadGridEngine.removeRoads(world, cells))
                    }
                    7L -> {
                        repeat(1 + d.index(12)) { world = RoadGridEngine.growRoads(world) }
                        line("grown")
                    }
                    else -> {
                        val grid = world.roads
                        val all = grid?.allCells?.sorted().orEmpty()
                        if (grid == null || all.isEmpty()) {
                            line("nothing")
                            continue
                        }
                        val stops = List(1 + d.index(4)) { all[d.index(all.size)] }
                        val station = if (d.one(2L)) 1L + d.index(town.stations.size) else null
                        var routes = world.busRoutes + RoadGridBusRoute(world.busRoutes.size + 1L, stops, station)
                        if (routes.size > 3) routes = routes.drop(2)
                        world = world.copy(busRoutes = routes)
                        val target = anyCell(0L)
                        val ways = stops.zipWithNext { a, b -> s(RoadGridEngine.roadMetres(grid, a, b)) }
                        line("${texts(ways)} ${p(grid.nearestRoad(target, d.next(12L)))} ${grid.hasRoad(target.row, target.column)}")
                    }
                }
                line("${world.balance.amount} ${json(world.roads)} ${s(world.roads?.problem(size))}")
            }
            line(s(world.roads?.problem(CatalogWorldBounds(50_000L, 50_000L))))
        }
    }

    @Test
    fun boughtTilesRoadsAreGameCores() = assertAnswers(21_621L, 80, "51ed099f80c574f5") { d ->
        repeat(40) {
            val size = d.bounds(1L shl 21, 1L shl 21)
            val tiles = List(1 + d.index(4)) { ZoningTile(d.next(4L), d.next(4L)) }.distinct().sortedWith(compareBy({ it.row }, { it.column }))
            var world = RoadGridWorld(size, ownedTiles = tiles, townSeed = if (d.one(5L)) null else d.next(1L shl 32).toUInt())
            val towns = if (d.one(3L)) emptyList() else listOf(CatalogPlanPoint((tiles[0].column shl 20) + d.next(1L shl 20), (tiles[0].row shl 20) + d.next(1L shl 20)))
            world = (RoadGridEngine.turnOnRoads(world, towns) as RoadGridOutcome.Done).value
            line(json(world.roads))
            line(json(RoadGridEngine.seedBoughtTilesRoads(world).roads))
        }
    }

    @Test
    fun savedRoadsAreReadAsGameCoreReadsThem() = assertAnswers(21_622L, 6_000, "08afe78adcb77d45") { d ->
        fun runs(side: Long): String {
            var row = 0L
            var column = 0L
            return List(d.index(5)) {
                if (d.one(3L)) {
                    row += 1L + d.next(3L)
                    column = d.next(20L)
                } else {
                    column += if (d.one(10L)) 0L else 1L + d.next(3L)
                }
                val count = if (d.one(25L)) d.next(3L) - 1L else 1L + d.next(4L)
                val text = """{"row":${if (d.one(50L)) side else row},"column":${if (d.one(80L)) -1L else column},"count":${if (d.one(80L)) Long.MAX_VALUE else count}}"""
                column += count
                text
            }.joinToString(",", "[", "]")
        }
        repeat(4_000) {
            val members = ArrayList<String>()
            if (!d.one(4L)) members.add(""""cells":${if (d.one(20L)) "null" else runs(8_192L)}""")
            if (d.one(2L)) members.add(""""built":${runs(8_192L)}""")
            if (d.one(2L)) members.add(List(d.index(4)) { """{"row":${d.next(4L)},"column":${d.next(4L)}}""" }.joinToString(",", """"towns":[""", "]"))
            if (d.one(2L)) members.add(""""blocks":${runs(512L)}""")
            line(
                try {
                    val read = RoadGrid.fromJson(MultiRegionJson.parse(members.joinToString(",", "{", "}")))
                    "ok ${json(read)} ${s(read.problem(bounds))}"
                } catch (_: MultiRegionDecodingException) {
                    "refused"
                },
            )
        }
        repeat(2_000) {
            val a = LandBlockPosition(d.next(60L), d.next(60L))
            val b = LandBlockPosition(d.next(60L), d.next(60L))
            line("${RoadGrid.metres(a, b)} ${RoadGrid.squared(a, b)} ${texts(RoadGrid.path(a, b).map(::p))} ${texts(RoadGrid.ring(d.next(4L), a).sorted().map(::p))}")
        }
    }

    // endregion

    // region GameCore's answers: the noise of whole railways

    /** A railway of [RAILWAYS]: GameCore built it, and wrote down what the noise reads of it. */
    private class Railway(private val lines: List<List<String>>) {
        private fun all(kind: String) = lines.filter { it[0] == kind }.map { it.drop(1) }

        private val header = all("world").single()
        val bounds = CatalogWorldBounds(header[0].toLong(), header[1].toLong())
        val curveSpeedLimits = header[2].toBoolean()

        val network = TrackClearanceNetwork(
            all("node").map { (id, x, y, z) -> TrackClearanceNode(id.toLong(), TrackClearancePoint(x.toLong(), y.toLong(), z.toLong())) },
            all("edge").map { edge ->
                val curve = if (edge[3] == "straight") {
                    TrackClearanceCurve.Straight
                } else {
                    edge[3].split(",").map(String::toLong).let { (a, b, c, d) -> TrackClearanceCurve.Cubic(CatalogPlanPoint(a, b), CatalogPlanPoint(c, d)) }
                }
                TrackClearanceEdge(
                    edge[0].toLong(), edge[1].toLong(), edge[2].toLong(), curve, TrackClearanceProfile(edge[4].toLong(), edge[5].toLong()),
                    TrackClearanceStructure.valueOf(edge[6].uppercase()),
                    items(edge[7]).map { it.split(":") }.map { (kind, lengths) -> TrackClearanceSection(TrackClearanceSectionKind.valueOf(kind.uppercase()), lengths.toLong()) },
                )
            },
        )
        val speedLimits = all("edge").associate { edge ->
            edge[0].toLong() to items(edge[8]).map { limit -> limit.split(":").map(String::toLong).let { (start, end, speed) -> TrackSpeedLimit(start, end, speed) } }
        }
        val stations = all("station").map { (id, x, y, depot) -> RailNoiseStation(id.toLong(), CatalogPlanPoint(x.toLong(), y.toLong()), depot.toBoolean()) }

        val service: RailNoiseService

        init {
            val ends = network.edges.flatMap { listOf(it.from to it.id, it.to to it.id) }.groupBy({ it.first }, { it.second })
            val track = InterlockingNetwork(
                ends.map { (node, edges) -> InterlockingNode(node, edges.map { edge -> InterlockingNodeEnd(edge, edges - edge) }) },
                network.edges.map { InterlockingEdge(it.id, it.from, it.to, network.length(it.id)) },
            )
            val platforms = all("platform").map { it.map(String::toLong) }.map { (station, edge, start, end) -> EmptyRunPlatPlatform(station, edge, start, end) }
            val served = ArrayList<RailNoiseLine>()
            val ways = HashMap<String, EmptyRunPlatPath?>()
            for (line in lines) {
                when (line[0]) {
                    "line" -> served.add(
                        RailNoiseLine(
                            EmptyRunPlatLine(
                                line[1].toLong(), numbers(line[5]), trains = numbers(line[6]), isRing = line[4].toBoolean(),
                                runHours = line[7].takeIf { it != "-" }?.split(":")?.map(String::toLong)?.let { (first, last) -> EmptyRunPlatRunHours(first, last) },
                            ),
                            line[2].toLong(), line[3].toBoolean(),
                        ),
                    )
                    "run" -> served.change { one ->
                        val run = EmptyRunPlatLineRun(
                            line[1].toInt(), line[2].toInt(), numbers(line[7]).map { EmptyRunPlatRunTime(it, it) }, line[3].toInt(),
                            EmptyRunPlatRingDirection.entries.firstOrNull { it.rawValue == line[4] }, numbers(line[5]).map(Long::toInt), lane(line[6]),
                        )
                        one.copy(line = one.line.copy(runs = one.line.runs + run))
                    }
                    "levels" -> served.change { one ->
                        val levels = items(line[1]).map { it.split(":") }.flatMap { (level, minutes) -> List(minutes.toInt()) { level(level) } }
                        one.copy(levelAt = levels::get)
                    }
                    "stream" -> served.change { one ->
                        val plans = items(line[2]).map { it.split(":") }.associate { (level, trains, headway) -> level(level) to RailNoisePlan(trains.toLong(), headway.toLong()) }
                        val journey = if (line[3] == "none") {
                            null
                        } else {
                            RailNoiseJourney(position(line[3]), line[7].split(";").map(::path), line[4].toLong(), line[5].toBoolean(), numbers(line[6]).map(Long::toInt).toSet())
                        }
                        one.copy(streams = one.streams + RailNoiseStream(numbers(line[1]), journey, plans))
                    }
                    "path" -> ways["${served.last().line.id} ${line.subList(1, 5).joinToString(" ")}"] = line[5].takeIf { it != "none" }?.let(::path)
                }
            }
            val trains = all("train").map { (id, type, speed) ->
                RailNoiseTrain(id.toLong(), RailNoiseTraction.of(if (type == "-") null else RollingStockType.ofCode(type)!!), speed.toLong())
            }
            service = RailNoiseService(EmptyRunPlatNetwork(track, platforms), served, trains, header[3].toBoolean()) { line, from, to, start, lane ->
                val sign = if (start.traversal.direction == InterlockingDirection.FORWARD) "+" else "-"
                val asked = "${line.id} $from $to ${start.traversal.edge}$sign${start.offset} ${lane?.rawValue ?: "-"}"
                assertTrue("GameCore never asks for the way $asked", asked in ways)
                ways[asked]
            }
        }

        private fun MutableList<RailNoiseLine>.change(change: (RailNoiseLine) -> RailNoiseLine) = add(change(removeAt(lastIndex)))

        private fun items(text: String): List<String> = if (text == "-") emptyList() else text.split(",")

        private fun numbers(text: String): List<Long> = items(text).map(String::toLong)

        private fun lane(text: String): EmptyRunPlatLane? = EmptyRunPlatLane.entries.firstOrNull { it.rawValue == text }

        private fun level(text: String): ServiceLevelKind = when (text) {
            "peak" -> ServiceLevelKind.PEAK
            "offPeak" -> ServiceLevelKind.OFF_PEAK
            "low" -> ServiceLevelKind.LOW
            else -> ServiceLevelKind.CLOSED
        }

        private fun traversal(text: String) =
            InterlockingTraversal(text.dropLast(1).toLong(), if (text.endsWith("+")) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD)

        private fun position(text: String): EmptyRunPlatPosition {
            val sign = text.indexOfFirst { it == '+' || it == '-' }
            return EmptyRunPlatPosition(traversal(text.take(sign + 1)), text.drop(sign + 1).toLong())
        }

        private fun path(text: String): EmptyRunPlatPath = text.split("/").let { (ways, end, distance) ->
            EmptyRunPlatPath(if (ways.isEmpty()) emptyList() else ways.split(",").map(::traversal), end.toLongOrNull(), distance.toLong())
        }
    }

    @Test
    fun wholeRailwaysAreAsLoudAsGameCores() = assertAnswers(21_623L, 88, "7d3620eea5313058") { d ->
        val worlds = RAILWAYS.trim().split("\nend").filter { it.isNotBlank() }.map { world -> Railway(world.trim().lines().map { it.split(" ") }) }
        for (railway in worlds) {
            val traffic = RailNoiseEngine.railTraffic(railway.service)
            line(
                traffic.joinToString(";") { edge ->
                    "${edge.edge} " + edge.sources.joinToString(",") { "${it.traction.ordinal}.${it.isFreight}.${it.isFast}.${it.dayTrains}.${it.nightTrains}" }
                },
            )
            val shares = RailNoiseEngine.townDieselSharesPermille(railway.network, traffic, railway.stations).map { "${it.station}:${it.permille}" }
            fun share(id: Long) = s(RailNoiseEngine.townDieselSharePermille(railway.network, traffic, railway.stations, id))
            line("${texts(shares)} ${texts(railway.stations.map { share(it.id) })} ${share(99L)}")
            var world = RailNoiseWorld(railway.bounds, railway.network, railway.curveSpeedLimits, railway.speedLimits)
            repeat(3) { round ->
                if (round > 0) {
                    val water = ArrayList<LandBlockPosition>()
                    val cells = ArrayList<LandBlockCell>()
                    for (row in 0L until LandBlocksEngine.rows(world.bounds)) {
                        for (column in 0L until LandBlocksEngine.columns(world.bounds)) {
                            if (d.one(9L)) water.add(LandBlockPosition(row, column)) else if (d.one(2L)) cells.add(d.cell(row, column))
                        }
                    }
                    world = world.copy(
                        land = CityLand(cells),
                        terrain = LandBlockTerrain.of(water),
                        buildings = d.buildings(cells),
                        placed = List(12) {
                            val kind = d.kind()
                            PlacedBldg(it + 1L, kind, CatalogPlanPoint(8_000L + d.next(world.bounds.width - 16_000L), 8_000L + d.next(world.bounds.height - 16_000L)))
                        },
                    )
                }
                val grid = RailNoiseEngine.railNoiseGrid(world, traffic) { site ->
                    if (round < 2) {
                        RailNoiseBarrierRank.NONE
                    } else {
                        RailNoiseBarrierRank.entries[((site.edge * 7L + site.length / 5 + (if (site.side == RailNoiseSide.LEFT) 2L else 0L)) % 5L).toInt()]
                    }
                }
                line(grid.cells.joinToString(" ") { "${it.position.row}.${it.position.column}.${it.decibels}.${it.band.ordinal}" })
                line("${grid.decibels(9L, 9L)} ${grid.decibels(-1L, 3L)} ${grid.decibels(3L, 17L)}")
            }
        }
    }

    // endregion

    private companion object {
        /**
         * Eleven railways as GameCore built them, one item a line: automatic track
         * through hills and over hollows with runs or a pattern, track of each kind
         * at a headway, curves that slow fast trains, a ring both ways round, and a
         * stem whose branches make a train turn round. A way is an edge and `+` or
         * `-` for its direction; a path its edges, where it ends and its distance.
         */
        const val RAILWAYS = """
world 200000 110000 false false
node 1 5632 41965 0
node 2 47742 41965 0
node 3 119170 41965 0
node 4 187952 41965 0
edge 1 1 2 straight 0 0 automatic surface:12,embankment:16,surface:1,cutting:13 -
edge 2 2 3 straight 0 0 automatic cutting:12,surface:2,tunnel:31,surface:1,cutting:24 -
edge 3 3 4 straight 0 0 automatic cutting:11,surface:33,embankment:2,viaduct:22 -
platform 1 1 0 512
platform 2 1 41598 42110
platform 3 3 68270 68782
station 1 5632 41965 false
station 2 47742 41965 false
station 3 187952 41965 false
train 1 - 110
line 1 110 false false 1,2,3 1 -
run 0 1 94 - - - 36112,36312
run 1 0 83 - - - 49650,50528
run 0 2 17 - 1 - 90707,91836
run 2 0 73 - 1 - 50778,51219
run 1 2 38 - - - 30894,31293
run 2 1 30 - - - 18390,20051
run 1 0 77 - - - 48733,50319
run 1 0 94 - - - 27750,28214
run 2 0 108 - - - 77808,79446,79835
run 1 0 117 - - - 7309,7574
run 2 0 118 - - - 59947,60458,60696
run 1 2 11 - - - 20743,21959
path 0 1 1+512 - /none/41598
path 0 1 1-42110 - none
path 1 0 1+42110 - none
path 1 0 1-512 - /none/41598
path 0 2 1+512 - 2+,3+/none/181808
path 0 2 1-42110 - none
path 2 0 3+68782 - none
path 2 0 3-512 - 2-,1-/none/181808
path 1 2 1+42110 - 2+,3+/none/140210
path 1 2 1-512 - none
path 2 1 3+68782 - none
path 2 1 3-512 - 2-,1-/512/140210
end
world 200000 110000 false false
node 1 5632 41976 0
node 2 51782 41976 0
node 3 96166 41976 0
node 4 187952 41976 0
edge 1 1 2 straight 0 0 automatic surface:12,cutting:21,surface:2,cutting:11 -
edge 2 2 3 straight 0 0 automatic cutting:6,tunnel:38 -
edge 3 3 4 straight 0 0 automatic cutting:2,surface:4,embankment:1,viaduct:26,embankment:1,surface:5,embankment:51 -
platform 1 1 0 512
platform 2 1 45638 46150
platform 3 3 91274 91786
station 1 5632 41976 false
station 2 51782 41976 false
station 3 187952 41976 false
train 1 - 110
train 2 DR1000 110
line 1 110 false false 1,2,3 1,2 -
run 1 2 5 - - - 37341,38209
run 0 1 28 - - - 42328,43565
run 2 0 115 - - - 58978,60442,60979
run 1 0 91 - - - 87388,88174
run 2 1 80 - - - 19660,19766
run 0 2 54 - - - 14441,14809,15589
run 0 1 42 - - - 6902,7914
run 1 2 121 - - - 66939,68722
run 0 2 47 - 1 - 91415,92236
run 1 0 30 - - - 37506,37677
run 0 2 46 - 1 - 41189,41264
run 1 2 78 - - - 69419,70639
path 1 2 1+46150 - 2+,3+/none/136170
path 1 2 1-512 - none
path 0 1 1+512 - /none/45638
path 0 1 1-46150 - none
path 2 1 3+91786 - none
path 2 1 3-512 - 2-,1-/512/136170
path 1 0 1-512 - /none/45638
path 1 0 1+46150 - none
path 0 2 1+512 - 2+,3+/none/181808
path 0 2 1-46150 - none
end
world 200000 110000 false false
node 1 5632 42591 0
node 2 54515 42591 0
node 3 90171 42591 0
node 4 187952 42591 0
edge 1 1 2 straight 0 0 automatic surface:12,cutting:36 -
edge 2 2 3 straight 0 0 automatic cutting:5,surface:30 -
edge 3 3 4 straight 0 0 automatic surface:13,embankment:1,viaduct:40,embankment:1,surface:2,embankment:34,surface:5 -
platform 1 1 0 512
platform 2 1 48371 48883
platform 3 3 97269 97781
station 1 5632 42591 false
station 2 54515 42591 false
station 3 187952 42591 false
train 1 - 110
train 2 DR1000 110
train 3 STEAM 40
line 1 110 false false 1,2,3 1,2,3 -
run 2 1 76 - - - 21732,22940
run 2 0 12 - - - 54367,55659,57466
run 0 1 62 - - - 34693,35994
run 1 0 17 - - - 89126,89812
run 0 2 85 - - - 63763,64699,65868
run 2 1 120 - - - 14499,14934
run 1 2 119 - - - 88580,89296
run 1 2 1 - - - 91249,92342
run 1 0 46 - - - 21999,22287
run 0 2 52 - 1 express 20572,20793
run 0 2 41 - - - 48756,50610,52329
run 0 1 56 - - - 53337,54742
path 2 1 3+97781 - none
path 2 1 3-512 - 2-,1-/512/133437
path 1 0 1-512 - /none/48371
path 0 1 1+512 - /none/48371
path 0 1 1-48883 - none
path 1 0 1+48883 - none
path 1 2 1+48883 - 2+,3+/none/133437
path 1 2 1-512 - none
path 0 2 1+512 express 2+,3+/none/181808
path 0 2 1-48883 express none
end
world 200000 110000 false false
node 1 5632 38924 0
node 2 50015 38924 0
node 3 112525 38924 0
node 4 187952 38924 0
edge 1 1 2 straight 0 0 automatic surface:11,cutting:1,tunnel:13,viaduct:11,embankment:2,surface:5,embankment:1 -
edge 2 2 3 straight 0 0 automatic viaduct:25,embankment:2,cutting:1,tunnel:34 -
edge 3 3 4 straight 0 0 automatic cutting:2,surface:1,embankment:18,surface:6,cutting:26,surface:21 -
platform 1 1 0 512
platform 2 1 43871 44383
platform 3 3 74915 75427
station 1 5632 38924 false
station 2 50015 38924 false
station 3 187952 38924 false
train 1 - 110
train 2 DR1000 110
train 3 STEAM 40
train 4 PUSHPULL 130
line 1 110 false false 1,2,3 1,2,3,4 21600:79200
run 0 2 78 - - - 34033,35195,35576
run 1 2 116 - - - 24468,25553
run 2 1 9 - - - 46805,47251
run 2 0 97 - - - 82276,83195,84096
run 1 2 110 - - - 11428,11866
run 1 2 103 - - - 53768,54228
run 2 0 26 - 1 - 21744,23080
run 0 1 83 - - - 37984,38201
run 1 0 2 - - - 57348,59082
run 1 2 2 - - - 4115,5255
run 1 2 58 - - - 2791,2961
run 1 0 85 - - - 2979,4518
path 0 1 1+512 - /none/43871
path 1 2 1+44383 - 2+,3+/none/137937
path 0 1 1-44383 - none
path 1 2 1-512 - none
path 2 1 3+75427 - none
path 2 1 3-512 - 2-,1-/512/137937
path 2 0 3+75427 - none
path 2 0 3-512 - 2-,1-/none/181808
path 1 0 1+44383 - none
path 1 0 1-512 - /none/43871
end
world 200000 110000 false false
node 1 5632 42156 0
node 2 52033 42156 0
node 3 112005 42156 0
node 4 187952 42156 0
edge 1 1 2 straight 0 0 automatic surface:11,embankment:1,viaduct:29,embankment:1,surface:4 -
edge 2 2 3 straight 0 0 automatic viaduct:51,embankment:2,surface:2,embankment:4 -
edge 3 3 4 straight 0 0 automatic embankment:13,surface:6,tunnel:23,embankment:27,surface:6 -
platform 1 1 0 512
platform 2 1 45889 46401
platform 3 3 75435 75947
station 1 5632 42156 false
station 2 52033 42156 false
station 3 187952 42156 false
train 1 - 110
train 2 DR1000 110
train 3 STEAM 40
train 4 PUSHPULL 130
train 5 R100CK 100
train 6 - 110
line 1 110 false false 1,2,3 1,2,3,4,5 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 1,2,3,4,5 - 1+512 13 false - /none/45889;2+,3+/none/135919;2-,1-/512/136431;/none/45889
stream 6 - 1+512 10 false - 2+,3+/none/181808;2-,1-/none/182320
end
world 150000 150000 false false
node 1 9000 12000 0
node 2 140000 12900 0
node 3 9000 33000 1024
node 4 132999 33900 1024
node 5 9000 54000 1024
node 6 125998 54900 1024
node 7 9000 75000 -1024
node 8 118997 75900 -1024
node 9 9000 96000 0
node 10 49960 136960 0
edge 1 1 2 straight 0 0 surface - -
edge 2 3 4 straight 0 0 elevated - -
edge 3 5 6 straight 0 0 bridge - -
edge 4 7 8 straight 0 0 tunnel - -
edge 5 9 10 31622,96000,49960,114338 0 0 surface - 0:64364:110
platform 1 1 0 512
platform 2 1 130491 131003
platform 3 2 0 512
platform 4 2 123490 124002
platform 5 3 0 512
platform 6 3 116489 117001
platform 7 4 0 512
platform 8 4 109489 110001
platform 9 5 0 512
platform 10 5 63852 64364
station 1 9000 12000 false
station 2 140000 12900 false
station 3 9000 33000 false
station 4 132999 33900 false
station 5 9000 54000 false
station 6 125998 54900 false
station 7 9000 75000 false
station 8 118997 75900 false
station 9 9000 96000 false
station 10 49960 136960 false
train 1 HSR 300
train 2 HSR 300
train 3 DR1000 110
train 4 STEAM 40
train 5 - 110
train 6 STEAM 40
train 7 PUSHPULL 130
train 8 - 110
train 9 PUSHPULL 130
train 10 R100CK 100
train 11 - 110
train 12 HSR 300
train 13 HSR 300
train 14 HSR 300
line 1 300 false false 1,2 1,2 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 1,2 peak:3:3,offPeak:2:4,low:1:8 1+512 8 false - /none/130491;/none/131003
line 2 110 false false 3,4 3,4,5 -
levels low:420,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 3,4,5 peak:3:3,offPeak:2:5,low:1:9 2+512 9 false - /none/123490;/none/124002
line 3 110 true false 5,6 6,7,8 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 6,7,8 peak:3:3,offPeak:2:4,low:1:8 3+512 8 false - /none/116489;/none/117001
line 4 110 false false 7,8 9,10,11 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 9,10,11 peak:3:3,offPeak:2:4,low:1:8 4+512 8 false - /none/109489;/none/110001
line 5 300 false false 9,10 12,13,14 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 12,13,14 peak:3:3,offPeak:2:4,low:1:7 5+512 7 false - /none/63852;/none/64364
end
world 150000 150000 true false
node 1 9000 12000 0
node 2 140000 12900 0
node 3 9000 33000 1024
node 4 132999 33900 1024
node 5 9000 54000 1024
node 6 125998 54900 1024
node 7 9000 75000 -1024
node 8 118997 75900 -1024
node 9 9000 96000 0
node 10 49960 136960 0
edge 1 1 2 straight 0 0 surface - -
edge 2 3 4 straight 0 0 elevated - -
edge 3 5 6 straight 0 0 bridge - -
edge 4 7 8 straight 0 0 tunnel - -
edge 5 9 10 31622,96000,49960,114338 0 0 surface - 0:64364:110
platform 1 1 0 512
platform 2 1 130491 131003
platform 3 2 0 512
platform 4 2 123490 124002
platform 5 3 0 512
platform 6 3 116489 117001
platform 7 4 0 512
platform 8 4 109489 110001
platform 9 5 0 512
platform 10 5 63852 64364
station 1 9000 12000 false
station 2 140000 12900 false
station 3 9000 33000 false
station 4 132999 33900 false
station 5 9000 54000 false
station 6 125998 54900 false
station 7 9000 75000 false
station 8 118997 75900 false
station 9 9000 96000 false
station 10 49960 136960 false
train 1 HSR 300
train 2 HSR 300
train 3 DR1000 110
train 4 STEAM 40
train 5 - 110
train 6 STEAM 40
train 7 PUSHPULL 130
train 8 - 110
train 9 PUSHPULL 130
train 10 R100CK 100
train 11 - 110
train 12 HSR 300
train 13 HSR 300
train 14 HSR 300
line 1 300 false false 1,2 1,2 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 1,2 peak:3:3,offPeak:2:4,low:1:8 1+512 8 false - /none/130491;/none/131003
line 2 110 false false 3,4 3,4,5 -
levels low:420,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 3,4,5 peak:3:3,offPeak:2:5,low:1:9 2+512 9 false - /none/123490;/none/124002
line 3 110 true false 5,6 6,7,8 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 6,7,8 peak:3:3,offPeak:2:4,low:1:8 3+512 8 false - /none/116489;/none/117001
line 4 110 false false 7,8 9,10,11 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 9,10,11 peak:3:3,offPeak:2:4,low:1:8 4+512 8 false - /none/109489;/none/110001
line 5 300 false false 9,10 12,13,14 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 12,13,14 peak:3:3,offPeak:2:4,low:1:7 5+512 7 false - /none/63852;/none/64364
end
world 72000 52000 false false
node 1 22560 21536 0
node 2 24608 21536 0
node 3 25632 22560 0
node 4 24608 23584 0
node 5 22560 23584 0
node 6 21536 22560 0
edge 1 1 2 straight 0 0 surface - -
edge 2 2 3 25946,21536,25632,21222 0 0 surface - 0:2048:15
edge 3 3 4 25632,23898,25946,23584 0 0 surface - 0:2048:15
edge 4 4 5 straight 0 0 surface - -
edge 5 5 6 21222,23584,21536,23898 0 0 surface - 0:2048:15
edge 6 6 1 21536,21222,21222,21536 0 0 surface - 0:2048:15
platform 1 1 512 1024
platform 2 4 512 1024
platform 3 5 512 1024
station 1 23584 21024 false
station 2 23584 24096 false
station 3 23584 22560 false
train 1 - 110
train 2 STEAM 40
train 3 - 110
line 1 110 false true 1,2,3 1,2,3 -
levels closed:360,low:60,peak:180,offPeak:360,peak:240,offPeak:60,low:180
stream 1,3 peak:4:3,offPeak:2:5,low:2:5 1+1024 5 true - 2+,3+,4+/1024/6144;5+/1024/2048;6+,1+/1024/4096
stream 2 peak:4:3,offPeak:2:5,low:2:5 1-1536 5 true - 6-,5-/1536/4096;4-/1536/2048;3-,2-,1-/1536/6144
end
world 72000 52000 false false
node 1 22560 21536 0
node 2 24608 21536 0
node 3 25632 22560 0
node 4 24608 23584 0
node 5 22560 23584 0
node 6 21536 22560 0
edge 1 1 2 straight 0 0 surface - -
edge 2 2 3 25946,21536,25632,21222 0 0 surface - 0:2048:15
edge 3 3 4 25632,23898,25946,23584 0 0 surface - 0:2048:15
edge 4 4 5 straight 0 0 surface - -
edge 5 5 6 21222,23584,21536,23898 0 0 surface - 0:2048:15
edge 6 6 1 21536,21222,21222,21536 0 0 surface - 0:2048:15
platform 1 1 512 1024
platform 2 4 512 1024
platform 3 5 512 1024
station 1 23584 21024 false
station 2 23584 24096 false
station 3 23584 22560 false
train 1 DR1000 110
train 2 - 110
line 1 110 false true 1,2,3 1,2 -
run 0 0 57 inner - - 58971,60768,61309,61406
run 1 1 4 outer - - 37007,38197,38658,39875
run 2 2 109 inner - - 64403,65713,66515,67274
run 0 0 98 outer - - 90560,91140,91559,92888
run 1 1 63 inner - - 38763,39451,40566,42404
run 2 2 97 outer - - 61762,62406,62470,63165
run 0 0 58 inner - - 7083,7258,8511,8674
run 1 1 5 outer - - 44615,46457,47459,48374
run 2 2 47 inner - - 1061,2542,3700,3805
path 0 1 1+1024 - 2+,3+,4+/1024/6144
path 1 2 4+1024 - 5+/1024/2048
path 2 0 5+1024 - 6+,1+/1024/4096
path 0 1 1-1536 - 6-,5-,4-/1536/6144
path 1 2 4-1536 - 3-,2-,1-,6-,5-/1536/10240
path 2 0 5-1536 - 4-,3-,2-,1-/1536/8192
path 1 0 4+1024 - 5+,6+,1+/1024/6144
path 0 2 1+1024 - 2+,3+,4+,5+/1024/8192
path 2 1 5+1024 - 6+,1+,2+,3+,4+/1024/10240
path 1 0 4-1536 - 3-,2-,1-/1536/6144
path 0 2 1-1536 - 6-,5-/1536/4096
path 2 1 5-1536 - 4-/1536/2048
end
world 130000 90000 false true
node 1 10000 40000 0
node 2 60000 40000 0
node 3 110000 40000 0
node 4 10000 48000 0
edge 1 1 2 straight 0 0 surface - -
edge 2 2 3 straight 0 0 surface - -
edge 3 4 2 30000,48000,40000,40000 0 0 surface - 0:13495:145,13495:19524:160,19524:31211:210,31211:37241:160,37241:50736:145
platform 1 1 0 512
platform 2 2 40000 40512
platform 3 3 0 512
station 1 10000 40000 false
station 2 100000 40000 false
station 3 10000 48000 false
station 4 60000 70000 true
train 1 - 110
train 2 BLUE 100
line 1 110 false false 1,2,3 1,2 -
run 0 2 70 - - - 45305,46874,47651
run 2 0 57 - - - 83260,84892,85689
run 0 1 47 - - - 65703,66611
run 1 2 19 - - - 65347,65985
run 0 2 55 - - - 31028,31174,32086
run 2 0 52 - - - 69629,70454,71032
run 0 1 59 - - - 78620,79060
run 1 2 29 - - - 21408,22008
path 0 1 1+512 - 2+/40512/90000
path 1 2 2+40512 - none
path 1 2 2-9488 - 3-/none/91248
path 0 1 1-50000 - none
path 2 1 3+512 - 2+/40512/90736
path 1 0 2+40512 - none
path 1 0 2-9488 - 1-/none/90512
path 2 1 3-50736 - none
path 1 2 2-10000 - 3-/none/90736
end
world 130000 90000 false false
node 1 10000 40000 0
node 2 60000 40000 0
node 3 110000 40000 0
node 4 10000 48000 0
edge 1 1 2 straight 0 0 surface - -
edge 2 2 3 straight 0 0 surface - -
edge 3 4 2 30000,48000,40000,40000 0 0 surface - 0:13495:145,13495:19524:160,19524:31211:210,31211:37241:160,37241:50736:145
platform 1 1 0 512
platform 2 2 40000 40512
platform 3 3 0 512
station 1 10000 40000 false
station 2 100000 40000 false
station 3 10000 48000 false
station 4 60000 70000 true
train 1 - 110
train 2 BLUE 100
line 1 110 false false 1,2,3 1,2 -
run 0 2 82 - - - 19525,19665,20209
run 2 0 86 - - - 20192,20754,21629
run 0 1 123 - - - 33449,33528
run 1 2 62 - - - 82618,84348
run 0 2 102 - - - 21935,22232,23616
run 2 0 103 - - - 13023,14879,16368
run 0 1 80 - - - 55012,56511
run 1 2 17 - - - 35863,36189
path 0 1 1+512 - 2+/40512/90000
path 1 2 2+40512 - none
path 0 1 1-50000 - none
path 2 1 3+512 - 2+/40512/90736
path 1 0 2+40512 - none
path 2 1 3-50736 - none
path 1 2 2-10000 - 3-/none/90736
end
"""
    }
}
