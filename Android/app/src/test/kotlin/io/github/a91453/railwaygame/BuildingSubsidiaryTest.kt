package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2145: [BuildingEngine] and [SubsidiaryEngine] against GameCore's
 * `City/Building.swift` and `City/Subsidiary.swift`: the two files locked as
 * they were ported, the constants read from the Swift sources, the cases of
 * `BuildingTests.swift` and `SubsidiaryTests.swift` on values, save fixtures,
 * and long seeded runs whose answers the two Swift files themselves wrote
 * (compiled as they are, beside a stand-in for the parts of `GameWorld` they
 * read).
 */
class BuildingSubsidiaryTest {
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

        fun line(text: String) {
            add(text + "\n")
            lines += 1
        }

        val hex: String get() = value.toString(16).padStart(16, '0')
    }

    /** SplitMix64, as the Swift program that wrote the answers draws. */
    private class Draws(private var state: ULong) {
        fun next(count: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % count.toULong()).toLong()
        }

        fun index(count: Int): Int = next(count.toLong()).toInt()

        fun one(among: Long): Boolean = next(among) == 0L
    }

    private fun assertAnswers(lines: Int, hash: String, answers: Fingerprint) {
        assertEquals(lines, answers.lines)
        assertEquals("the answers are not those Building.swift and Subsidiary.swift gave", hash, answers.hex)
    }

    // region The Swift sources

    @Test
    fun theSwiftFilesAreThoseThatWerePorted() {
        val locks = mapOf("City/Building.swift" to "b0134e9b67db63d1", "City/Subsidiary.swift" to "49b4eb250b7a5afc")
        for ((path, lock) in locks) {
            val code = swift(path).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$path changed: port the change, work the answers out again, then set this lock", lock, Fingerprint().add(code).hex)
        }
    }

    private fun cases(source: String, type: String): List<String> =
        Regex("""(?m)^    case (\w+)""").findAll(source.substringAfter("enum $type:").substringBefore("\n}")).map { it.groupValues[1] }.toList()

    @Test
    fun namesAreThoseOfTheSwiftSources() {
        val building = swift("City/Building.swift")
        assertEquals(cases(swift("City/Land.swift"), "LandUse"), CityBuildingUse.entries.map { it.rawValue })
        assertEquals(cases(building, "BuildingKind"), CityBuildingKind.entries.map { it.rawValue })
        assertEquals(cases(building, "BuildingDensity"), CityBuildingDensity.entries.map { it.name.lowercase() })
        assertEquals(cases(swift("City/PlacedBuilding.swift"), "PlacedBuildingKind"), SubsidiaryBuildingKind.entries.map { it.rawValue })
        assertEquals(cases(swift("Passenger/StationDemand.swift"), "StationDemandKind"), SubsidiaryDemandKind.entries.map { it.rawValue })
        val items = cases(swift("Economy/Accounts.swift"), "LedgerItem")
        assertTrue(items.containsAll(SubsidiaryLedgerItem.entries.map { it.rawValue }))
    }

    /** What the two files read of others, which their locks do not cover. */
    @Test
    fun constantsOfOtherFilesAreThoseOfTheSwiftSources() {
        fun constant(path: String, name: String): Long {
            val found = Regex("""static let $name(?:: Int64)? = ([\d_]+)(?: << (\d+))?""").find(swift(path)) ?: error("$name is not in $path")
            return found.groupValues[1].replace("_", "").toLong() shl (found.groupValues[2].toIntOrNull() ?: 0)
        }
        assertEquals(constant("City/Land.swift", "cellLength"), BuildingEngine.CELL_LENGTH)
        assertEquals(constant("City/Land.swift", "catchmentRadius"), BuildingEngine.CATCHMENT_RADIUS)
        assertEquals(constant("Geometry/WorldCoordinate.swift", "limit"), BuildingEngine.COORDINATE_LIMIT)
        assertEquals(constant("Economy/DayPass.swift", "parkCapture"), SubsidiaryRules.PASS_PARK_CAPTURE)
        assertEquals(constant("Economy/DayPass.swift", "storeCapture"), SubsidiaryRules.PASS_STORE_CAPTURE)
        assertEquals(constant("Economy/DayPass.swift", "hotelStay"), SubsidiaryRules.PASS_HOTEL_STAY)
        assertEquals(constant("Passenger/Tourism.swift", "exhibitsCounted"), SubsidiaryRules.EXHIBITS_COUNTED.toLong())
        assertEquals(constant("City/Subsidiary.swift", "saleProfitMultiple"), SubsidiaryRules.SALE_PROFIT_MULTIPLE)
        assertEquals(constant("City/Subsidiary.swift", "monthsKept"), SubsidiaryRules.MONTHS_KEPT.toLong())
        assertEquals(constant("City/Subsidiary.swift", "maximumAccrued"), SubsidiaryRules.MAXIMUM_ACCRUED)

        val venues = swift("City/Venues.swift")
        fun rates(function: String): Map<String, Long> =
            Regex("""case \.(\w+): ([\d_]+)""").findAll(venues.substringAfter("static func $function(_ kind").substringBefore("default"))
                .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        val trading = SubsidiaryBuildingKind.entries.filter { it.isVenue }
        assertEquals(rates("spend"), trading.associate { it.rawValue to SubsidiaryRules.spend(it) })
        assertEquals(rates("variableCostPercent"), trading.associate { it.rawValue to SubsidiaryRules.variableCostPercent(it) })
    }

    // endregion

    // region The city's buildings

    private fun land(row: Long, column: Long, use: CityBuildingUse, residents: Long, jobs: Long) =
        CityBuildingLandCell(row, column, use, residents, jobs)

    @Test
    fun theTableIsTheStudysRowByRow() {
        val offices = listOf(8L to 84L, 24L to 252L, 72L to 756L, 160L to 1_680L)
        val shops = listOf(16L to 72L, 48L to 216L, 144L to 648L, 320L to 1_440L)
        val table = mapOf(
            CityBuildingUse.RESIDENTIAL to listOf(56L to 12L, 168L to 36L, 504L to 108L, 1_120L to 240L),
            CityBuildingUse.COMMERCIAL to shops,
            CityBuildingUse.OFFICE to offices,
            CityBuildingUse.INDUSTRIAL to listOf(0L to 96L, 0L to 288L, 0L to 864L, 0L to 1_920L),
            CityBuildingUse.CIVIC to offices,
            CityBuildingUse.LEISURE to offices,
            CityBuildingUse.AGRICULTURAL to shops,
            CityBuildingUse.PARK to List(4) { 0L to 0L },
        )
        assertEquals(listOf(2L, 6L, 18L, 40L), CityBuildingDensity.entries.map { it.floors })
        for (use in CityBuildingUse.entries) {
            val rows = CityBuildingDensity.entries.map { CityBuilding.tableCapacity(use, it) }.map { it.residents to it.jobs }
            assertEquals(use.rawValue, table.getValue(use), rows)
        }
    }

    @Test
    fun aCellGetsTheLowestDensityHoldingItsMainCount() {
        fun check(use: CityBuildingUse, residents: Long, jobs: Long, density: CityBuildingDensity, holds: Pair<Long, Long>, stock: Boolean = false) {
            val cell = land(3L, 4L, use, residents, jobs)
            val building = CityBuilding.fitting(cell, 9L)
            val kind = if (stock) CityBuildingKind.EXISTING_STOCK else CityBuildingKind.CITY
            assertEquals(CityBuilding(9L, kind, use, density, listOf(CityBuildingCell(3L, 4L))), building)
            assertEquals("$use $residents / $jobs", CityBuildingHeadcount(holds.first, holds.second), building.capacity(cell))
        }
        check(CityBuildingUse.RESIDENTIAL, 56L, 12L, CityBuildingDensity.D1, 56L to 12L)
        check(CityBuildingUse.RESIDENTIAL, 57L, 0L, CityBuildingDensity.D2, 168L to 36L)
        check(CityBuildingUse.RESIDENTIAL, 1_120L, 0L, CityBuildingDensity.D4, 1_120L to 240L)
        check(CityBuildingUse.RESIDENTIAL, 0L, 5L, CityBuildingDensity.D1, 56L to 12L)
        check(CityBuildingUse.RESIDENTIAL, 100L, 500L, CityBuildingDensity.D2, 168L to 500L)
        check(CityBuildingUse.RESIDENTIAL, 1_121L, 300L, CityBuildingDensity.D4, 1_121L to 300L, stock = true)
        check(CityBuildingUse.RESIDENTIAL, 2_000L, 5L, CityBuildingDensity.D4, 2_000L to 240L, stock = true)
        check(CityBuildingUse.COMMERCIAL, 400L, 100L, CityBuildingDensity.D2, 400L to 216L)
        check(CityBuildingUse.COMMERCIAL, 10L, 1_441L, CityBuildingDensity.D4, 320L to 1_441L, stock = true)
        check(CityBuildingUse.OFFICE, 160L, 84L, CityBuildingDensity.D1, 160L to 84L)
        check(CityBuildingUse.INDUSTRIAL, 0L, 97L, CityBuildingDensity.D2, 0L to 288L)
        check(CityBuildingUse.PARK, 0L, 0L, CityBuildingDensity.D1, 0L to 0L)
    }

    /** `Land.forEachCell` compares squared distances with `<`: a middle exactly 800 m away is outside. */
    @Test
    fun aCatchmentStopsShortOfItsRadius() {
        val corner = CityBuildingWorld(land = listOf(land(0L, 0L, CityBuildingUse.OFFICE, 0L, 5L)))
        val on = BuildingEngine.setCityBuildings(corner, true)
        assertEquals(1, BuildingEngine.catchmentBuildings(on, CatalogPlanPoint(2_048L + 51_199L, 2_048L))!!.size)
        assertEquals(0, BuildingEngine.catchmentBuildings(on, CatalogPlanPoint(2_048L + 51_200L, 2_048L))!!.size)
    }

    private val threeCells = listOf(
        land(0L, 1L, CityBuildingUse.COMMERCIAL, 10L, 2_000L),
        land(0L, 3L, CityBuildingUse.RESIDENTIAL, 57L, 0L),
        land(2L, 0L, CityBuildingUse.OFFICE, 78L, 285L),
    )

    @Test
    fun turningThemOnAndOffPutsThemUpAndTakesThemDown() {
        val off = CityBuildingWorld(land = threeCells)
        assertNull(BuildingEngine.buildingCapacity(off, 0L, 1L))
        val on = BuildingEngine.setCityBuildings(off, true)
        assertEquals(listOf(1L, 2L, 3L), on.buildings.all.map { it.id })
        assertEquals(threeCells.map { it.position }, on.buildings.all.map { it.cells.single() })
        assertNull(BuildingEngine.buildingProblem(on))
        assertSame("already on", on, BuildingEngine.setCityBuildings(on, true))
        assertEquals(off, BuildingEngine.setCityBuildings(on, false))
        assertEquals(CityBuildingHeadcount(320L, 2_000L), BuildingEngine.buildingCapacity(on, CatalogPlanPoint(4_196L, 4_000L)))
        assertNull(BuildingEngine.buildingCapacity(on, 0L, 0L))
        assertNull("west of the world", BuildingEngine.buildingCapacity(on, CatalogPlanPoint(-1L, 0L)))
        assertNull("no such station", BuildingEngine.catchmentBuildings(on, null))
        assertEquals("Buildings need the city's buildings on.", BuildingEngine.buildingProblem(on.copy(enabled = false)))
        assertEquals("A building's use must be its land's.", on.buildings.problem(threeCells.map { it.copy(use = CityBuildingUse.PARK) }))
    }

    @Test
    fun landChangesBringAndTakeTheirBuildings() {
        val on = BuildingEngine.setCityBuildings(CityBuildingWorld(land = threeCells), true)
        val grown = BuildingEngine.addLand(on, land(0L, 2L, CityBuildingUse.RESIDENTIAL, 4L, 0L))
        assertEquals("in its place", listOf(1L, 2L, 3L, 0L), grown.land.map { it.column })
        assertEquals("numbered after every other", 4L, grown.buildings.building(0L, 2L)!!.id)
        val less = BuildingEngine.removeLand(grown, setOf(CityBuildingCell(0L, 3L)))
        assertEquals("the others keep their numbers", listOf(1L, 3L, 4L), less.buildings.all.map { it.id })
        assertNull(BuildingEngine.buildingProblem(less))
        assertSame(less.buildings, less.buildings.remove(setOf(CityBuildingCell(9L, 9L))))
        val claimed = BuildingEngine.replaceLand(less, threeCells) { it.row == 0L }
        assertEquals("numbered from 1 again", listOf(1L), claimed.buildings.all.map { it.id })
        assertEquals(threeCells.takeLast(1), claimed.land)

        val last = CityBuildings.of(on.buildings.all.dropLast(1) + on.buildings.all.last().copy(id = Long.MAX_VALUE))
        val full = on.copy(buildings = last)
        assertNull(last.nextID)
        assertSame("no cell without its building", full, BuildingEngine.addLand(full, land(5L, 5L, CityBuildingUse.PARK, 0L, 0L)))
    }

    @Test
    fun onlyACityBuildingBelowD4IsRaised() {
        val on = BuildingEngine.setCityBuildings(CityBuildingWorld(land = threeCells), true)
        val stock = CityBuildingCell(0L, 1L)
        val homes = CityBuildingCell(0L, 3L)
        assertSame("existing stock", on.buildings, on.buildings.raise(stock))
        assertSame("no building", on.buildings, on.buildings.raise(CityBuildingCell(7L, 7L)))
        val twice = on.buildings.raise(homes).raise(homes)
        assertEquals(on.buildings.all[1].copy(density = CityBuildingDensity.D4), twice.building(0L, 3L))
        assertSame("D4 already", twice, twice.raise(homes))
    }

    @Test
    fun runsOutOfOrderAreRefused() {
        fun read(text: String) = CityBuildings.fromJson(MultiRegionJson.parse(text))
        val run = """{"column":3,"density":[1,2],"id":4,"row":0,"use":"office"}"""
        assertEquals("[$run]", MultiRegionJson.encode(read("[$run]")))
        assertEquals("a city building's kind is left out", "[$run]", MultiRegionJson.encode(read("[${run.dropLast(1)},\"kind\":\"city\"}]")))
        assertEquals(CityBuildings.EMPTY, read("[]"))
        for (broken in listOf(
            "[$run,$run]",
            "[$run,${run.replace("\"id\":4", "\"id\":6")}]",
            "[${run.replace("[1,2]", "[]")}]",
            "[${run.replace("[1,2]", "[5]")}]",
            "[${run.replace("\"id\":4", "\"id\":0")}]",
            "[${run.replace("\"id\":4", "\"id\":${Long.MAX_VALUE}")}]",
            "[${run.replace("\"column\":3", "\"column\":${Long.MAX_VALUE}")}]",
            "[${run.dropLast(1)},\"kind\":\"existingStock\"}]",
            "{}",
        )) assertThrows(broken, MultiRegionDecodingException::class.java) { read(broken) }
    }

    @Test
    fun theSavedCityReadsAndWritesAsItWas() {
        val world = MultiRegionJsonObject(MultiRegionJson.parse(repository("SaveFixtures/v13-city-buildings.json"))).value("world")
        val members = MultiRegionJsonObject(world)
        val cells = members.list("land") { item ->
            val run = MultiRegionJsonObject(item)
            val residents = run.longs("residents")
            val jobs = if ("jobs" in run.keys) run.longs("jobs") else residents.map { 0L }
            residents.indices.map { land(run.long("row"), run.long("column") + it, run.enum("use"), residents[it], jobs[it]) }
        }.flatten()
        val buildings = CityBuildings.fromJson(members.value("buildings"))
        assertEquals(MultiRegionJson.encode(members.value("buildings")), MultiRegionJson.encode(buildings))
        val saved = CityBuildingWorld(members.bool("cityBuildings"), cells, buildings)
        assertNull(BuildingEngine.buildingProblem(saved))
        assertEquals("existing stock keeps its 5,000 jobs", CityBuildingHeadcount(160L, 5_000L), BuildingEngine.buildingCapacity(saved, 0L, 0L))
        // The save's 170 residents grew past the D2 under them; a city building still holds its table's.
        assertEquals(CityBuildingHeadcount(168L, 36L), BuildingEngine.buildingCapacity(saved, 5L, 14L))
    }

    // endregion

    // region A subsidiary's trade

    /** Alpha at the origin with [demand], and Gamma far down the line with none. */
    private fun world(demand: SubsidiaryDemand, vararg buildings: SubsidiaryBuilding) = SubsidiaryWorld(
        stations = listOf(
            SubsidiaryStation(1L, CatalogPlanPoint(0L, 0L), demand),
            SubsidiaryStation(3L, CatalogPlanPoint(200_000L, 0L), null),
        ),
        lines = listOf(SubsidiaryLine(listOf(1L, 3L))),
        buildings = buildings.toList(),
    )

    private fun building(kind: SubsidiaryBuildingKind, x: Long, y: Long, id: Long = 1L) =
        SubsidiaryBuilding(id, kind, CatalogPlanPoint(x, y), cost = Money(76_032_001L))

    private val store = building(SubsidiaryBuildingKind.DEPARTMENT_STORE, 0L, 3_200L)

    @Test
    fun aDepartmentStoreTakesItsShareOfTheStationsTrips() {
        val shops = world(SubsidiaryDemand(SubsidiaryDemandKind.SHOPPING, 1_000L), store)
        // 1,000 × 40‰ × 1.5 × 997‰ = 59.8; the staff 0.04 % of the cost, rounded up.
        assertEquals(SubsidiaryDay(59L, Money(318_600L), Money(207_090L + 30_413L)), SubsidiaryEngine.day(shops, store))
        val offices = world(SubsidiaryDemand(SubsidiaryDemandKind.OFFICE, 1_000L), store)
        assertEquals(39L, SubsidiaryEngine.customers(offices, store))
        val second = building(SubsidiaryBuildingKind.DEPARTMENT_STORE, 0L, 6_400L, id = 2L)
        val shared = shops.copy(buildings = listOf(store, second))
        assertEquals(29L, SubsidiaryEngine.customers(shared, store))
        assertEquals(29L, SubsidiaryEngine.customers(shared, second))
        val free = shops.copy(ruleModifiers = WorldRuleModifiers(noCosts = true, revenueMultiplierPermille = 2_000L))
        assertEquals("twice the takings, no costs", SubsidiaryDay(59L, Money(637_200L), Money.ZERO), SubsidiaryEngine.day(free, store))
    }

    @Test
    fun aStationNoTrainServesDrawsNoOne() {
        val shops = world(SubsidiaryDemand(SubsidiaryDemandKind.SHOPPING, 1_000L), store)
        val closed = shops.stations.map { it.copy(takesPassengers = false) }
        for (unserved in listOf(
            shops.copy(lines = emptyList()),
            shops.copy(lines = listOf(SubsidiaryLine(listOf(1L, 3L), isFreight = true))),
            shops.copy(lines = listOf(SubsidiaryLine(listOf(1L, 3L), calledAt = setOf(3L)))),
            shops.copy(stations = closed),
        )) assertEquals(0L, SubsidiaryEngine.customers(unserved, store))
    }

    @Test
    fun aHotelTakesTheScenicAndIntercityTripsAndTheSightsGuests() {
        val hotel = building(SubsidiaryBuildingKind.HOTEL, 0L, 2_200L)
        val scenic = world(SubsidiaryDemand(SubsidiaryDemandKind.SCENIC, 2_000L), hotel)
        assertEquals(19L, SubsidiaryEngine.customers(scenic, hotel))
        val homes = SubsidiaryDemand(SubsidiaryDemandKind.RESIDENTIAL, 2_000L)
        assertEquals(0L, SubsidiaryEngine.customers(world(homes, hotel), hotel))
        // (2,000 + 1,000,000 × 5‰) × 6‰ × 999‰ = 41.9.
        assertEquals(41L, SubsidiaryEngine.customers(world(homes.copy(hinterland = 1_000_000L), hotel), hotel))
        val sights = listOf(SubsidiarySight(CatalogPlanPoint(0L, 2_200L + 51_200L), 7L), SubsidiarySight(CatalogPlanPoint(0L, 53_401L), 100L))
        assertEquals("the second is a unit too far", 26L, SubsidiaryEngine.customers(scenic.copy(sights = sights), hotel))
    }

    @Test
    fun anAmusementParkTakesTheTripsInReachAndAlongTheLine() {
        val park = building(SubsidiaryBuildingKind.AMUSEMENT_PARK, 3_600L, 4_800L)
        val alone = world(SubsidiaryDemand(SubsidiaryDemandKind.RESIDENTIAL, 1_000L), park)
        assertEquals(29L, SubsidiaryEngine.customers(alone, park))
        val gamma = alone.stations[1].copy(demand = SubsidiaryDemand(SubsidiaryDemandKind.OFFICE, 10_000L))
        val along = alone.copy(stations = listOf(alone.stations[0], gamma))
        // 29.61 + 10,000 × 5‰ × 987‰ = 78.96.
        assertEquals(78L, SubsidiaryEngine.customers(along, park))
        val passed = along.copy(lines = listOf(SubsidiaryLine(listOf(1L, 3L), calledAt = setOf(1L))))
        assertEquals("a stop every train passes", 29L, SubsidiaryEngine.customers(passed, park))
        val passes = alone.copy(stations = listOf(alone.stations[0].copy(passHolders = 100L)))
        assertEquals("a tenth of the pass's holders too", 39L, SubsidiaryEngine.customers(passes, park))
    }

    @Test
    fun overflowThrowsWhereSwiftTraps() {
        val crowd = world(SubsidiaryDemand(SubsidiaryDemandKind.SHOPPING, Long.MAX_VALUE), store)
        assertThrows(ArithmeticException::class.java) { SubsidiaryEngine.customers(crowd, store) }
        assertThrows(ArithmeticException::class.java) { SubsidiaryBooks.monthIndex(Long.MAX_VALUE) }
        val full = SubsidiaryBooks().record(Money(Long.MAX_VALUE), Money.ZERO, 0L)
        assertThrows(ArithmeticException::class.java) { full.record(Money(1L), Money.ZERO, 0L) }
    }

    // endregion

    // region The books

    @Test
    fun midnightBooksTheDayAndWritesOneRow() {
        val house = building(SubsidiaryBuildingKind.HOUSE, 6_000L, 3_000L, id = 2L)
        val shops = world(SubsidiaryDemand(SubsidiaryDemandKind.SHOPPING, 1_000L), store, house)
        val day = SubsidiaryEngine.day(shops, store)
        val settled = SubsidiaryEngine.settle(shops, 0L, GameTime(86_400L))
        assertEquals(SubsidiaryBooks().record(day.sales, day.cost, 0L), settled.buildings[0].books)
        assertEquals("a house keeps no books", house, settled.buildings[1])
        val lines = listOf(SubsidiaryLedgerItem.SALES to day.sales, SubsidiaryLedgerItem.COST to Money(-day.cost.amount))
        assertEquals(SubsidiaryLedgerRow(0L, GameTime(86_400L), day.sales - day.cost, lines), settled.row)
        val freePlay = shops.copy(managed = false)
        assertEquals(SubsidiarySettlement(shops.buildings, null), SubsidiaryEngine.settle(freePlay, 0L, GameTime.ZERO))
        assertNull(SubsidiaryEngine.settle(shops.copy(buildings = listOf(house)), 0L, GameTime.ZERO).row)
    }

    @Test
    fun monthsCloseWithTheCalendarsAndTwelveAreKept() {
        fun first(month: Long) = GameHolidayCalendar.day(month / 12L, (month % 12L).toInt() + 1, 1)
        fun month(sales: Long, cost: Long) = SubsidiaryMonth(Money(sales), Money(cost))
        var books = SubsidiaryBooks().record(Money(100L), Money(40L), 3L).record(Money(100L), Money(40L), 30L)
        assertEquals(month(200L, 80L), books.thisMonth)
        assertEquals(SubsidiaryMonth(), books.lastMonth)
        books = books.record(Money(50L), Money(10L), 31L)
        assertEquals(month(200L, 80L), books.lastMonth)
        assertEquals(month(50L, 10L), books.thisMonth)
        assertEquals(Money(160L), books.totalProfit)
        assertEquals(Money(160L), books.trailingProfit)
        books = books.record(Money(10L), Money.ZERO, first(4L))
        assertEquals(listOf(200L, 50L, 0L, 0L), books.closed.map { it.sales.amount })
        for (index in 5L..20L) books = books.record(Money(index), Money.ZERO, first(index))
        assertEquals((8L..19L).toList(), books.closed.map { it.sales.amount })
        assertEquals(Money((9L..20L).sum()), books.trailingProfit)
    }

    /** The books of version 118's venues and version 87's museum, each a day old, as GameCore settled them. */
    @Test
    fun savedBooksAreTheDayTheRulesGive() {
        var read = 0
        for (fixture in listOf("v46-subsidiary", "v71-park-temple", "v74-school-hospital-night-market", "v87-railway-museum", "v118-venues")) {
            val world = MultiRegionJsonObject(MultiRegionJson.parse(repository("SaveFixtures/$fixture.json"))).value("world")
            for (placed in MultiRegionJsonObject(world).list("placedBuildings") { MultiRegionJsonObject(it) }) {
                val kind = placed.enum<SubsidiaryBuildingKind>("kind")
                assertEquals("$fixture $kind", kind.isSubsidiary, "books" in placed.keys)
                if (!kind.isSubsidiary) continue
                val books = SubsidiaryBooks.fromJson(placed.value("books"))
                assertEquals(MultiRegionJson.encode(placed.value("books")), MultiRegionJson.encode(books))
                assertTrue(books.isValid(kind))
                assertFalse(books.isValid(SubsidiaryBuildingKind.HOUSE))
                read += 1
                // Older saves are in dollars, a third of today's amounts.
                if (fixture != "v87-railway-museum" && fixture != "v118-venues") continue
                val customers = books.totalSales.amount / SubsidiaryRules.spend(kind)
                val building = SubsidiaryBuilding(
                    id = placed.long("id"),
                    kind = kind,
                    centre = CatalogPlanPoint(0L, 0L),
                    cost = Money(placed.long("buildingCost") + placed.long("landCost")),
                    exhibits = if ("exhibits" in placed.keys) placed.texts("exhibits").size else 0,
                    visitors = customers,
                )
                val day = SubsidiaryEngine.day(SubsidiaryWorld(), building)
                assertEquals("$fixture $kind", SubsidiaryDay(customers, books.totalSales, books.totalCost), day)
            }
        }
        assertEquals(11, read)
    }

    @Test
    fun booksMissingAMemberAreRefused() {
        val whole = SubsidiaryBooks().record(Money(3L), Money(2L), 40L).toJson() as JsonValue.Object
        assertEquals(setOf("month", "thisMonth", "closed", "totalSales", "totalCost"), whole.members.keys)
        for (key in whole.members.keys) {
            assertThrows(key, MultiRegionDecodingException::class.java) { SubsidiaryBooks.fromJson(JsonValue.Object(whole.members - key)) }
        }
        assertNotEquals(SubsidiaryBooks(), SubsidiaryBooks.fromJson(whole))
    }

    // endregion

    // region Seeded runs, against the Swift files' own answers

    private fun text(count: CityBuildingHeadcount?): String = count?.let { "${it.residents}/${it.jobs}" } ?: "null"

    private fun Draws.people(): Long = when (next(4L)) {
        0L -> 0L
        1L -> next(130L)
        2L -> next(2_200L)
        else -> next(100_001L)
    }

    private fun Draws.cell(row: Long, column: Long): CityBuildingLandCell {
        val use = CityBuildingUse.entries[index(8)]
        val residents = people()
        return CityBuildingLandCell(row, column, use, residents, people())
    }

    @Test
    fun fourThousandCellsGetTheBuildingSwiftGives() {
        val draws = Draws(1uL)
        val answers = Fingerprint()
        for (use in CityBuildingUse.entries) {
            for (density in CityBuildingDensity.entries) {
                val table = text(CityBuilding.tableCapacity(use, density))
                answers.line("${use.rawValue} ${density.rawValue} ${density.floors} ${CityBuilding.homeEighths(use)} $table")
            }
        }
        for (index in 0L until 4_000L) {
            val cell = draws.cell(index, 3L)
            val built = CityBuilding.fitting(cell, index + 1L)
            val place = built.cells[0]
            answers.line(
                "${cell.use.rawValue} ${cell.residents} ${cell.jobs} ${built.id} ${built.kind.rawValue} ${built.density.rawValue} " +
                    "${place.row},${place.column} ${text(built.capacity(cell))}",
            )
        }
        assertAnswers(4_032, "f03f3bbabac7e8d6", answers)
    }

    @Test
    fun citiesChangedStepByStepAreThoseOfSwift() {
        val draws = Draws(2uL)
        val answers = Fingerprint()
        repeat(120) {
            var world = CityBuildingWorld()
            repeat(40) {
                world = draws.step(world)
                val far = draws.next(140_000L) - 8_000L
                val point = if (draws.one(30L)) {
                    CatalogPlanPoint((1L shl 29) + 1L, 40_000L)
                } else {
                    CatalogPlanPoint(far, draws.next(140_000L) - 8_000L)
                }
                val near = BuildingEngine.catchmentBuildings(world, point)!!.joinToString(",") { "${it.id}" }
                answers.line(
                    "${world.enabled} ${MultiRegionJson.encode(world.buildings)} ${world.buildings.nextID} " +
                        "${BuildingEngine.buildingProblem(world)} ${world.land.size} " +
                        "${text(BuildingEngine.buildingCapacity(world, point))} [$near]",
                )
            }
        }
        assertAnswers(4_800, "ffee545b7d8acfe6", answers)
    }

    private fun Draws.step(world: CityBuildingWorld): CityBuildingWorld = when (next(10L)) {
        0L -> BuildingEngine.setCityBuildings(world, one(2L))
        1L, 2L -> {
            val firstRow = next(20L)
            val firstColumn = next(20L)
            val claimed = one(2L)
            val cells = ArrayList<CityBuildingLandCell>()
            for (row in firstRow until firstRow + 8L) {
                for (column in firstColumn until firstColumn + 8L) if (one(3L)) cells.add(cell(row, column))
            }
            BuildingEngine.replaceLand(world, cells) { claimed && (it.row * 7L + it.column * 3L) % 5L == 0L }
        }
        3L -> BuildingEngine.removeLand(world, List(index(12)) { CityBuildingCell(next(28L), next(28L)) }.toSet())
        4L, 5L -> {
            val cell = cell(next(28L), next(28L))
            if (world.land.any { it.position == cell.position }) world else BuildingEngine.addLand(world, cell)
        }
        6L, 7L, 8L ->
            if (world.land.isEmpty()) world else world.copy(buildings = world.buildings.raise(world.land[index(world.land.size)].position))
        else -> {
            val all = world.buildings.all
            when {
                one(6L) -> world.copy(buildings = CityBuildings.of(all.dropLast(1) + all.takeLast(1).map { it.copy(id = Long.MAX_VALUE) }))
                one(4L) && all.isNotEmpty() -> world.copy(buildings = world.buildings.remove(setOf(all[0].cells[0])))
                else -> world
            }
        }
    }

    @Test
    fun runsReadBackAsInSwift() {
        val draws = Draws(3uL)
        val answers = Fingerprint()
        repeat(4_000) {
            val text = draws.runs()
            val read = try {
                MultiRegionJson.encode(CityBuildings.fromJson(MultiRegionJson.parse(text)))
            } catch (_: MultiRegionDecodingException) {
                "refused"
            }
            answers.line("$text $read")
        }
        assertAnswers(4_000, "bfec31e4920c719b", answers)
    }

    private fun Draws.runs(): String {
        var id = 0L
        return List(1 + index(4)) { it }.joinToString(",", "[", "]") { number ->
            val step = if (one(12L)) 0L else 1L + next(6L)
            if (id < Long.MAX_VALUE - 10L) id += step
            if (one(60L)) id = Long.MAX_VALUE - next(4L)
            var row = if (one(40L)) -1L else next(3L)
            var column = if (one(40L)) -1L else next(9L)
            if (one(30L)) {
                row = 100L + number
                column = Long.MAX_VALUE - next(4L)
            }
            val kind = next(8L)
            val density = List(if (one(25L)) 0 else 1 + index(4)) {
                if (one(60L)) 5L * next(2L) else if (kind == 1L && !one(20L)) 4L else 1L + next(4L)
            }
            val written = when (kind) {
                1L -> ",\"kind\":\"existingStock\""
                2L -> ",\"kind\":\"city\""
                3L -> ",\"kind\":null"
                else -> if (one(60L)) ",\"kind\":\"tower\"" else ""
            }
            val use = if (one(60L)) "castle" else CityBuildingUse.entries[index(2)].rawValue
            val run = "{\"id\":$id,\"row\":$row,\"column\":$column,\"use\":\"$use\",\"density\":[${density.joinToString(",")}]$written}"
            if (id < Long.MAX_VALUE - 10L) id += maxOf(0, density.size - 1)
            run
        }
    }

    @Test
    fun booksKeptDayByDayAreThoseOfSwift() {
        val draws = Draws(4uL)
        val answers = Fingerprint()
        for (kind in SubsidiaryBuildingKind.entries) {
            answers.line("${kind.rawValue} ${kind.isSubsidiary} ${SubsidiaryRules.spend(kind)} ${SubsidiaryRules.variableCostPercent(kind)}")
        }
        repeat(300) {
            var books = SubsidiaryBooks()
            if (draws.one(4L)) {
                val month = draws.next(300L)
                val sales = Money(draws.next(5_000L))
                books = SubsidiaryBooks(month, SubsidiaryMonth(sales, Money(1L)), emptyList(), sales, Money(1L))
            }
            var day = draws.next(3_000L) - 40L
            repeat(40) {
                day += when (draws.next(6L)) {
                    0L -> 0L
                    1L, 2L -> 1L
                    3L -> draws.next(40L)
                    4L -> draws.next(500L)
                    else -> -draws.next(30L)
                }
                val sales = if (draws.one(8L)) 0L else if (draws.one(60L)) 1L shl 50 else draws.next(1_000_000L)
                val cost = if (draws.one(8L)) 0L else draws.next(1_000_000L)
                books = books.record(Money(sales), Money(cost), day)
                answers.line(
                    "$day ${MultiRegionJson.encode(books)} ${books.lastMonth.profit.amount} ${books.trailingProfit.amount} " +
                        "${books.totalProfit.amount} ${books.hasTraded} ${books.isValid(SubsidiaryBuildingKind.HOTEL)} " +
                        "${books.isValid(SubsidiaryBuildingKind.HOUSE)}",
                )
            }
        }
        assertAnswers(12_019, "1434ee6b56b90607", answers)
    }

    @Test
    fun daysOfTradeAreThoseOfSwift() {
        val draws = Draws(5uL)
        val answers = Fingerprint()
        repeat(2_000) {
            var world = draws.tradingWorld()
            var day = draws.next(4_000L)
            repeat(2) {
                for (building in world.buildings) {
                    val trade = SubsidiaryEngine.day(world, building)
                    answers.line(
                        "${building.kind.rawValue} ${SubsidiaryEngine.customers(world, building)} ${trade.customers} " +
                            "${trade.sales.amount} ${trade.cost.amount}",
                    )
                }
                val settled = SubsidiaryEngine.settle(world, day, GameTime((day + 1L) * GameTime.SECONDS_PER_DAY))
                world = world.copy(buildings = settled.buildings)
                val row = settled.row?.let { row ->
                    val lines = row.breakdown.joinToString(" ") { (item, amount) -> "${item.rawValue}=${amount.amount}" }
                    "${row.day} ${row.time.seconds} ${row.amount.amount} $lines"
                }
                answers.line("$row ${world.buildings.joinToString(" ") { MultiRegionJson.encode(it.books) }}")
                day += draws.next(60L)
            }
        }
        assertAnswers(20_156, "e8193b493bd8bdb1", answers)
    }

    private fun Draws.tradingWorld(): SubsidiaryWorld {
        val managed = !one(8L)
        val stationCount = next(9L)
        val stations = List(stationCount.toInt()) { number ->
            val point = CatalogPlanPoint(next(110_000L), next(110_000L))
            val kind = SubsidiaryDemandKind.entries[index(5)]
            val trips = next(20_000L)
            val hinterland = if (one(4L)) next(2_000_000L) else 0L
            val demand = SubsidiaryDemand(kind, trips, hinterland).takeUnless { one(6L) }
            SubsidiaryStation(
                id = number + 1L,
                point = point,
                demand = demand,
                takesPassengers = !one(8L),
                isOutsideConnection = one(5L),
                passHolders = if (one(3L)) next(500L) else 0L,
            )
        }
        val lines = if (stationCount == 0L) emptyList() else List(1 + index(3)) {
            val called = HashSet<Long>()
            val stops = List(2 + index(6)) { (1L + next(stationCount)).also { if (!one(5L)) called.add(it) } }
            SubsidiaryLine(stops, called, isFreight = one(6L))
        }
        val buildings = List(1 + index(7)) { number ->
            val kind = SubsidiaryBuildingKind.entries[if (one(2L)) 5 + index(3) else index(19)]
            SubsidiaryBuilding(
                id = number + 1L,
                kind = kind,
                centre = CatalogPlanPoint(20_000L + next(70_000L), 20_000L + next(70_000L)),
                cost = Money(next(5_000_000_000L)),
                exhibits = index(20),
                visitors = next(5_000L),
            )
        }
        val sights = if (one(3L)) emptyList() else List(index(5)) {
            SubsidiarySight(CatalogPlanPoint(next(110_000L), next(110_000L)), next(200L))
        }
        val rules = if (one(2L)) {
            WorldRuleModifiers(noCosts = one(5L), revenueMultiplierPermille = 200L + next(3_000L))
        } else {
            WorldRuleModifiers.STANDARD
        }
        return SubsidiaryWorld(managed, stations, lines, buildings, sights, rules)
    }

    // endregion
}
