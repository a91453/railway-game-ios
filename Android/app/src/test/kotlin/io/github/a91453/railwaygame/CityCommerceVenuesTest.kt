package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2142: 1:1 parity tests for [BuildingSaleEngine], [CityDemandEngine],
 * [StationCommerceEngine] and [VenuesEngine] against GameCore's:
 * - `Sources/GameCore/City/BuildingSale.swift`
 * - `Sources/GameCore/City/CityDemand.swift`
 * - `Sources/GameCore/City/StationCommerce.swift`
 * - `Sources/GameCore/City/Venues.swift`
 *
 * Covers:
 * 1. Source-file content locks (comment- and whitespace-stripped FNV-1a 64-bit)
 *    and constant/table checks read directly from the Swift sources;
 * 2. Hand-worked unit tests ported from `BuildingSaleTests.swift`,
 *    `CityDemandTests.swift`, `StationCommerceTests.swift` and `VenuesTests.swift`;
 * 3. Read-only save fixture verification (`v29-building-sale.json`,
 *    `v32-city-demand.json`, `v57-station-commerce.json`, `v118-venues.json`);
 * 4. Swift 6.4 golden parity sweeps compiled directly against the unmodified
 *    four Swift source files.
 */
class CityCommerceVenuesTest {
    private fun repoText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun stripSwift(text: String): String =
        text.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun fnv64(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    // region Source-file content locks and constant guards

    /**
     * Locks all four Swift source files (comments and whitespace stripped).
     * When iOS changes any rule, port the change to Kotlin and update the lock.
     */
    @Test
    fun swiftSourceContentLocksMatchAllFourFiles() {
        val locks = mapOf(
            "Sources/GameCore/City/BuildingSale.swift" to "1ab7d74ff62b9b22",
            "Sources/GameCore/City/CityDemand.swift" to "d3dd071ec59ef5a9",
            "Sources/GameCore/City/StationCommerce.swift" to "eacb9d8ab26d677f",
            "Sources/GameCore/City/Venues.swift" to "ade7992d09ec0764",
        )
        for ((path, expected) in locks) {
            assertEquals(
                "$path changed: carry the change over to Kotlin, then update this lock",
                expected,
                fnv64(stripSwift(repoText(path))),
            )
        }
    }

    @Test
    fun constantsAndEnumsMatchSwiftSources() {
        val buildingSale = repoText("Sources/GameCore/City/BuildingSale.swift")
        val placedBuilding = repoText("Sources/GameCore/City/PlacedBuilding.swift")
        val subsidiary = repoText("Sources/GameCore/City/Subsidiary.swift")
        val land = repoText("Sources/GameCore/City/Land.swift")
        val cityDemand = repoText("Sources/GameCore/City/CityDemand.swift")
        val stationCommerce = repoText("Sources/GameCore/City/StationCommerce.swift")
        val venues = repoText("Sources/GameCore/City/Venues.swift")
        val civic = repoText("Sources/GameCore/Passenger/CivicRiders.swift")
        val operations = repoText("Sources/GameCore/Economy/Operations.swift")

        // BuildingSale + PlacedBuilding + Land constants
        assertTrue(buildingSale.contains("public static let saleLandPercent: Int64 = 95"))
        assertEquals(95L, BuildingSaleEngine.SALE_LAND_PERCENT)
        assertTrue(subsidiary.contains("public static let saleProfitMultiple: Int64 = 6"))
        assertEquals(6L, BuildingSaleEngine.SALE_PROFIT_MULTIPLE)
        assertTrue(placedBuilding.contains("public static let clearance: Int64 = 128"))
        assertEquals(128L, BuildingSaleEngine.CLEARANCE)
        assertTrue(land.contains("public static let cellLength: Int64 = 4_096"))
        assertEquals(4_096L, BuildingSaleEngine.CELL_LENGTH)
        assertTrue(land.contains("public static let maximumPerCell: Int64 = 100_000"))
        assertEquals(100_000L, BuildingSaleEngine.MAXIMUM_PER_CELL)

        val swiftKinds = Regex("""case (\w+)""")
            .findAll(placedBuilding.substringAfter("public enum PlacedBuildingKind").substringBefore("/// The length of a side"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(swiftKinds, CityPlacedBuildingKind.entries.map { it.rawValue })

        val swiftUses = Regex("""case (\w+)""")
            .findAll(land.substringAfter("public enum LandUse").substringBefore("}"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(swiftUses, CityLandUse.entries.map { it.rawValue })

        // CityDemand constants
        assertTrue(cityDemand.contains("static let perResidents: Int64 = 1_000_000"))
        assertEquals(1_000_000L, CityDemand.PER_RESIDENTS)
        assertTrue(cityDemand.contains("static let maximumMix: Int64 = 1_000_000 * perResidents"))
        assertEquals(1_000_000_000_000L, CityDemand.MAXIMUM_MIX)
        assertTrue(cityDemand.contains("public static let gain: Int64 = 10"))
        assertEquals(10L, CityDemand.GAIN)

        // StationCommerce constants
        assertTrue(operations.contains("static let maximumHourly: Int64 = 1 << 40"))
        assertEquals(2L * (1L shl 40), StationCommerceDay.MAXIMUM_PEOPLE)
        assertTrue(stationCommerce.contains("case .convenienceStore: Money(105_000_000)"))
        assertTrue(stationCommerce.contains("case .arcade: Money(945_000_000)"))
        assertTrue(stationCommerce.contains("case .mall: Money(3_750_000_000)"))
        assertTrue(stationCommerce.contains("case .convenienceStore: 75"))
        assertTrue(stationCommerce.contains("case .arcade: 90"))
        assertTrue(stationCommerce.contains("case .mall: 135"))
        assertTrue(stationCommerce.contains("case .convenienceStore: 3_000"))
        assertTrue(stationCommerce.contains("case .arcade: 20_000"))
        assertTrue(stationCommerce.contains("case .mall: 90_000"))
        assertTrue(stationCommerce.contains("case .convenienceStore: Money(18_000)"))
        assertTrue(stationCommerce.contains("case .arcade: Money(90_000)"))
        assertTrue(stationCommerce.contains("case .mall: Money(450_000)"))

        // Venues constants
        assertTrue(civic.contains("public static let schoolReach: Int64 = 768_000"))
        assertEquals(768_000L, VenueRules.SCHOOL_REACH)
        assertTrue(civic.contains("public static let hospitalReach: Int64 = 1_600_000"))
        assertEquals(1_600_000L, VenueRules.HOSPITAL_REACH)
        assertTrue(venues.contains("case .morningMarket: 240"))
        assertTrue(venues.contains("case .officeTower: 360"))
        assertTrue(venues.contains("case .sportsArena: 480"))
        assertTrue(venues.contains("case .morningMarket: 1_500"))
        assertTrue(venues.contains("case .officeTower: 2_500"))
        assertTrue(venues.contains("case .leisureFarm: 10_000"))
        assertTrue(venues.contains("case .theatre: 10_000"))
        assertTrue(venues.contains("case .sportsArena: 6_000"))
    }

    // endregion

    // region 1. BuildingSale unit tests

    private val housePoint = CityPlanPoint(x = 24_000L, y = 30_000L)
    private val cornerPoint = CityPlanPoint(x = 20_580L, y = 28_772L)

    private fun houseWorld(
        residents: Long = 0L,
        jobs: Long = 0L,
        days: Long = 0L,
        cityBuildings: Boolean = false,
        managed: Boolean = true,
        landCells: List<CityLandCell> = listOf(CityLandCell(5, 5, CityLandUse.RESIDENTIAL, 1_000L, 0L)),
    ): BuildingSaleWorld {
        val buildingCost = Money(6_144_000L)
        val landCost = Money(11_289_600L)
        val totalCost = buildingCost + landCost
        val dep = WorldRuleModifiers.share(totalCost, numerator = days, denominator = BuildingSaleEngine.BUILDING_ASSET_LIFE_DAYS)
        val house = BuildingSalePlacedBuilding(
            id = 1L,
            kind = CityPlacedBuildingKind.HOUSE,
            centre = housePoint,
            residents = residents,
            jobs = jobs,
            buildingCost = if (managed) buildingCost else Money.ZERO,
            landCost = if (managed) landCost else Money.ZERO,
        )
        val assets = if (managed) {
            listOf(BuildingSaleAssetRecord(BuildingSaleAssetKind.BUILDING, owner = 1L, cost = totalCost, depreciation = dep, days = days))
        } else {
            emptyList()
        }
        val sortedLand = landCells.sortedWith(compareBy({ it.row }, { it.column }))
        val cityBldgs = if (cityBuildings) BuildingSaleCityBuildings.fitting(sortedLand) else BuildingSaleCityBuildings()
        return BuildingSaleWorld(
            managed = managed,
            clock = GameTime(days * GameTime.SECONDS_PER_DAY),
            balance = Money(1_000_000_000L),
            cityBuildings = cityBuildings,
            placedBuildings = listOf(house),
            assets = assets,
            land = sortedLand,
            buildings = cityBldgs,
        )
    }

    @Test
    fun buildingSaleEmptyAndOccupancyProRataMatchSwift() {
        val fixedLandValue: (BuildingSalePlacedBuilding, List<BuildingSalePlacedBuilding>) -> Long = { _, _ -> 44_100L }

        val emptyQuote = BuildingSaleEngine.saleQuote(houseWorld(), 1L, fixedLandValue)!!
        assertEquals(Money(11_289_600L), emptyQuote.landRight)
        assertEquals(Money(10_725_120L), emptyQuote.land)
        assertEquals(Money(6_144_000L), emptyQuote.buildingBookValue)
        assertEquals(0L, emptyQuote.occupants)
        assertEquals(11L, emptyQuote.capacity)
        assertEquals(0L, emptyQuote.occupancyFactor)
        assertEquals(Money.ZERO, emptyQuote.building)
        assertEquals(Money(10_725_120L), emptyQuote.price)
        assertEquals(Money(17_433_600L), emptyQuote.bookValue)
        assertEquals(Money(-6_708_480L), emptyQuote.gain)
        assertNull(BuildingSaleEngine.saleQuote(houseWorld(), 9L, fixedLandValue))

        // 4 of 11: 8/11 of 6,144,000 = 4,468,363; factor = 727
        val q4 = BuildingSaleEngine.saleQuote(houseWorld(residents = 2L, jobs = 2L), 1L, fixedLandValue)!!
        assertEquals(Money(4_468_363L), q4.building)
        assertEquals(727L, q4.occupancyFactor)

        // 5 of 11: 10/11 of 6,144,000 = 5,585,454
        val q5 = BuildingSaleEngine.saleQuote(houseWorld(residents = 3L, jobs = 2L), 1L, fixedLandValue)!!
        assertEquals(Money(5_585_454L), q5.building)

        // 6 of 11 (>= half): full buildingBookValue and 1000 factor
        val q6 = BuildingSaleEngine.saleQuote(houseWorld(residents = 4L, jobs = 2L), 1L, fixedLandValue)!!
        assertEquals(Money(6_144_000L), q6.building)
        assertEquals(1_000L, q6.occupancyFactor)

        // 11 of 11: no more than half full
        val q11 = BuildingSaleEngine.saleQuote(houseWorld(residents = 9L, jobs = 2L), 1L, fixedLandValue)!!
        assertEquals(Money(10_725_120L + 6_144_000L), q11.price)
    }

    @Test
    fun buildingSaleDepreciationCapitalDayAndZeroCapacitySelfExclusionMatchSwift() {
        val fixedLandValue: (BuildingSalePlacedBuilding, List<BuildingSalePlacedBuilding>) -> Long = { _, _ -> 44_100L }
        val day1 = houseWorld(residents = 4L, jobs = 2L, days = 1L)
        val quote = BuildingSaleEngine.saleQuote(day1, 1L, fixedLandValue)!!
        assertEquals(Money(6_144_000L - 568L), quote.buildingBookValue)
        assertEquals(Money(17_433_600L - 1_614L), quote.bookValue)
        assertEquals(quote.land + Money(6_143_432L), quote.price)

        val withRefund = day1.copy(
            misbuildRefundLedger = MisbuildRefundLedger().record(MisbuildRefundLedger.Kind.BUILDING, 1L, Money(17_433_600L), 0L),
        )
        val change = (BuildingSaleEngine.sellPlacedBuilding(withRefund, 1L, fixedLandValue) as BuildingSaleResult.Done).value
        assertEquals(quote, change.quote)
        assertEquals(day1.balance + quote.price, change.world.balance)
        assertTrue(change.world.placedBuildings.isEmpty())
        assertTrue(change.world.assets.isEmpty())
        assertTrue(change.world.misbuildRefundLedger.isEmpty)
        val capital = change.world.capitalDays.single()
        assertEquals(1L, capital.day)
        assertEquals(quote.price, capital.saleProceeds)
        assertEquals(Money(17_431_986L), capital.saleBookValue)
        assertEquals(Money.ZERO, capital.writeOff)

        // Refused unknown building
        val unknown = BuildingSaleEngine.sellPlacedBuilding(change.world, 1L, fixedLandValue)
        assertEquals(BuildingSaleResult.Refused(BuildingSaleRefusal.UnknownPlacedBuilding(1L)), unknown)

        // Decision 361 sequel: zero-capacity building (park) removes itself before querying land value
        val park = BuildingSalePlacedBuilding(
            id = 5L,
            kind = CityPlacedBuildingKind.PARK,
            centre = housePoint,
            buildingCost = Money(1_000_000L),
            landCost = Money(2_000_000L),
        )
        val parkWorld = BuildingSaleWorld(
            managed = true,
            placedBuildings = listOf(park),
            assets = listOf(BuildingSaleAssetRecord(BuildingSaleAssetKind.BUILDING, 5L, Money(3_000_000L))),
        )
        val parkQuote = BuildingSaleEngine.saleQuote(parkWorld, 5L) { _, active ->
            if (active.any { it.id == 5L }) 50_000L else 20_000L
        }!!
        assertEquals(Money(park.kind.footprintArea * 20_000L), parkQuote.landRight)

        // Decision 173 + 692: subsidiary business value & cap
        val hotel = BuildingSalePlacedBuilding(
            id = 8L,
            kind = CityPlacedBuildingKind.HOTEL,
            centre = housePoint,
            buildingCost = Money(100_000_000L),
            landCost = Money(50_000_000L),
            trailingProfit = Money(40_000_000L), // 6x = 240M > anew (150M)
        )
        val hotelWorld = BuildingSaleWorld(
            managed = true,
            placedBuildings = listOf(hotel),
            assets = listOf(BuildingSaleAssetRecord(BuildingSaleAssetKind.BUILDING, 8L, Money(150_000_000L))),
        )
        val hotelQuote = BuildingSaleEngine.saleQuote(hotelWorld, 8L) { _, _ -> 30_000L }!!
        assertEquals(Money(150_000_000L), hotelQuote.businessValue)
        assertTrue(hotelQuote.businessCapped)
        assertEquals(Money(150_000_000L), hotelQuote.price)

        // Decision 1800: constructionCost modifier scales landRight
        val cheapWorld = hotelWorld.copy(ruleModifiers = WorldRuleModifiers(constructionCostMultiplierPermille = 500L))
        val cheapQuote = BuildingSaleEngine.saleQuote(cheapWorld, 8L) { _, _ -> 30_000L }!!
        assertEquals(Money(hotel.kind.footprintArea * 30_000L / 2L), cheapQuote.landRight)
    }

    @Test
    fun buildingSaleHandOverToCityCasesMatchSwift() {
        val zeroLand: (BuildingSalePlacedBuilding, List<BuildingSalePlacedBuilding>) -> Long = { _, _ -> 0L }

        // 1. Free play sells for nothing and city takes it over
        val freeOffice = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.OFFICE, housePoint, residents = 3L, jobs = 40L)
        val freeWorld = BuildingSaleWorld(managed = false, balance = Money(100L), placedBuildings = listOf(freeOffice))
        assertEquals(Money.ZERO, BuildingSaleEngine.saleQuote(freeWorld, 1L, zeroLand)!!.price)
        val freeSold = (BuildingSaleEngine.sellPlacedBuilding(freeWorld, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertEquals(Money(100L), freeSold.balance)
        assertTrue(freeSold.capitalDays.isEmpty())
        assertEquals(CityLandCell(7, 5, CityLandUse.OFFICE, 3L, 40L), freeSold.landCell(7, 5))

        // 2. Empty cell gets new cell + D1 building
        val wNew = houseWorld(residents = 6L, jobs = 2L, cityBuildings = true)
        val soldNew = (BuildingSaleEngine.sellPlacedBuilding(wNew, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertEquals(CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 6L, 2L), soldNew.landCell(7, 5))
        val newCityBldg = soldNew.buildings.building(7, 5)!!
        assertEquals(BuildingSaleBuildingKind.CITY, newCityBldg.kind)
        assertEquals(CityLandUse.RESIDENTIAL, newCityBldg.use)
        assertEquals(BuildingSaleBuildingDensity.D1, newCityBldg.density)
        assertEquals(soldNew.buildings.all.last().id, newCityBldg.id)

        // 3. Another house in same cell keeps claiming it -> people leave
        val neighbor = BuildingSalePlacedBuilding(2L, CityPlacedBuildingKind.HOUSE, CityPlanPoint(21_900L, 30_000L))
        val wBlocked = wNew.copy(placedBuildings = wNew.placedBuildings + neighbor)
        val soldBlocked = (BuildingSaleEngine.sellPlacedBuilding(wBlocked, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertNull(soldBlocked.landCell(7, 5))
        assertNull(soldBlocked.buildings.building(7, 5))

        // 4. Existing cell fits D1 (40 + 9 = 49 <= 56) -> standing building stays
        val cornerHouse = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, cornerPoint, residents = 9L, jobs = 2L)
        val stayLand = listOf(
            CityLandCell(5, 5, CityLandUse.RESIDENTIAL, 1_000L, 0L),
            CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 40L, 0L),
        )
        val wStay = BuildingSaleWorld(
            managed = false,
            cityBuildings = true,
            placedBuildings = listOf(cornerHouse),
            land = stayLand,
            buildings = BuildingSaleCityBuildings.fitting(stayLand),
        )
        val standingBefore = wStay.buildings.building(7, 5)!!
        val soldStay = (BuildingSaleEngine.sellPlacedBuilding(wStay, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertEquals(CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 49L, 2L), soldStay.landCell(7, 5))
        assertEquals(standingBefore, soldStay.buildings.building(7, 5))

        // 5. Existing cell overflows D1 (50 + 9 = 59 > 56) -> replaced with D2 numbered last
        val upgradeLand = listOf(
            CityLandCell(5, 5, CityLandUse.RESIDENTIAL, 1_000L, 0L),
            CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 50L, 0L),
        )
        val wUpgrade = wStay.copy(land = upgradeLand, buildings = BuildingSaleCityBuildings.fitting(upgradeLand))
        val standingBeforeUp = wUpgrade.buildings.building(7, 5)!!
        val soldUp = (BuildingSaleEngine.sellPlacedBuilding(wUpgrade, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        val upgraded = soldUp.buildings.building(7, 5)!!
        assertEquals(BuildingSaleBuildingDensity.D2, upgraded.density)
        assertTrue(upgraded.id > standingBeforeUp.id)
        assertEquals(59L, soldUp.landCell(7, 5)!!.residents)

        // 6. Park cell takes the sold building's use
        val parkLand = listOf(
            CityLandCell(5, 5, CityLandUse.RESIDENTIAL, 1_000L, 0L),
            CityLandCell(7, 5, CityLandUse.PARK, 0L, 0L),
        )
        val wPark = wStay.copy(
            placedBuildings = listOf(cornerHouse.copy(residents = 3L, jobs = 1L)),
            land = parkLand,
            buildings = BuildingSaleCityBuildings.fitting(parkLand),
        )
        val soldPark = (BuildingSaleEngine.sellPlacedBuilding(wPark, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertEquals(CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 3L, 1L), soldPark.landCell(7, 5))
        assertEquals(CityLandUse.RESIDENTIAL, soldPark.buildings.building(7, 5)!!.use)

        // 7. Marina over water hands people to west bank (14, 9)
        val river = (0 until 24).map { CityCellPosition(row = it, column = 10) }.toSet()
        val marina = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.MARINA, CityPlanPoint(40_960L, 61_440L), residents = 2L, jobs = 30L)
        val wMarina = BuildingSaleWorld(managed = false, cityBuildings = true, placedBuildings = listOf(marina), water = river)
        val soldMarina = (BuildingSaleEngine.sellPlacedBuilding(wMarina, 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertEquals(CityLandCell(14, 9, CityLandUse.LEISURE, 2L, 30L), soldMarina.landCell(14, 9))

        // 8. Empty building leaves no land
        val emptySold = (BuildingSaleEngine.sellPlacedBuilding(houseWorld(cityBuildings = true), 1L, zeroLand) as BuildingSaleResult.Done).value.world
        assertNull(emptySold.landCell(7, 5))
    }

    @Test
    fun buildingSaleCapitalDayJsonAndVersion29FixtureRoundTrip() {
        val empty = BuildingSaleCapitalDay(day = 3L)
        assertEquals("""{"day":3}""", MultiRegionJson.encode(empty))
        val sold = empty.copy(saleProceeds = Money(7L), saleBookValue = Money(9L))
        assertEquals(sold, BuildingSaleCapitalDay.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(sold))))

        val save = MultiRegionJson.parse(repoText("SaveFixtures/v29-building-sale.json")) as JsonValue.Object
        val worldObj = save.members["world"] as JsonValue.Object
        val accountsObj = worldObj.members["accounts"] as JsonValue.Object
        val capitalArray = accountsObj.members["capitalDays"] as JsonValue.Array
        val parsed = capitalArray.items.map(BuildingSaleCapitalDay::fromJson)
        assertEquals(capitalArray, MultiRegionJson.array(parsed))
        val saleDay = parsed.first { it.saleProceeds > Money.ZERO }
        assertEquals(1L, saleDay.day)
        assertTrue(saleDay.saleBookValue > saleDay.saleProceeds)
    }

    // endregion

    // region 2. CityDemand unit tests

    private val demandTown = listOf(
        CityLandCell(5, 5, CityLandUse.RESIDENTIAL, 300L, 0L),
        CityLandCell(5, 6, CityLandUse.COMMERCIAL, 40L, 300L),
        CityLandCell(5, 7, CityLandUse.OFFICE, 0L, 600L),
    )

    @Test
    fun cityMixAndDemandLevelsMatchSwift() {
        val cells = listOf(
            CityLandCell(0, 0, CityLandUse.RESIDENTIAL, 1_000L, 0L),
            CityLandCell(0, 1, CityLandUse.COMMERCIAL, 100L, 300L),
            CityLandCell(0, 2, CityLandUse.OFFICE, 50L, 600L),
            CityLandCell(0, 3, CityLandUse.INDUSTRIAL, 0L, 200L),
            CityLandCell(0, 4, CityLandUse.AGRICULTURAL, 3L, 8L),
            CityLandCell(0, 5, CityLandUse.CIVIC, 10L, 40L),
            CityLandCell(0, 6, CityLandUse.LEISURE, 0L, 30L),
            CityLandCell(0, 7, CityLandUse.PARK, 0L, 0L),
        )
        assertEquals(CityMix(shopJobs = 257_953L, workJobs = 694_754L), CityMix.of(cells))
        assertNull(CityMix.of(listOf(CityLandCell(0, 3, CityLandUse.INDUSTRIAL, 0L, 200L))))
        assertNull(CityMix.of(emptyList()))

        val demand = CityDemand(baseline = CityMix(shopJobs = 400_000L, workJobs = 600_000L))
        assertEquals(
            CityDemand.Levels(homes = -200L, shops = -909L, work = 1_000L),
            demand.levels(now = CityMix(shopJobs = 440_000L, workJobs = 540_000L)),
        )
        assertEquals(1_000L, demand.levels(now = CityMix(shopJobs = 300_000L, workJobs = 600_000L)).shops)
        assertEquals(CityDemand.Levels.NONE, demand.levels(now = CityMix(shopJobs = 400_000L, workJobs = 600_000L)))
        assertEquals(CityDemand.Levels.NONE, demand.levels(now = null))
        assertEquals(CityDemand.Levels.NONE, CityDemand().levels(now = CityMix(1L, 1L)))
        assertEquals(CityDemand.Levels.NONE, CityDemand(CityMix(0L, 0L)).levels(now = CityMix(0L, 0L)))

        val levels = CityDemand.Levels(homes = 1L, shops = 2L, work = 3L)
        assertEquals(1L, levels[CityDemand.Kind.HOMES])
        assertEquals(2L, levels[CityDemand.Kind.SHOPS])
        assertEquals(3L, levels[CityDemand.Kind.WORK])
        assertEquals(
            listOf<Long?>(1L, 2L, 3L, 3L, null, null, null, null),
            listOf(
                CityLandUse.RESIDENTIAL, CityLandUse.COMMERCIAL, CityLandUse.OFFICE, CityLandUse.INDUSTRIAL,
                CityLandUse.AGRICULTURAL, CityLandUse.CIVIC, CityLandUse.LEISURE, CityLandUse.PARK,
            ).map(levels::level),
        )
        assertEquals(15L, CityDemand.scaled(10L, by = 500L))
        assertEquals(0L, CityDemand.scaled(10L, by = -1_000L))
        assertEquals(20L, CityDemand.scaled(10L, by = 1_000L))
    }

    @Test
    fun cityDemandLifecycleAndKeepCityMixMatchSwift() {
        var demand: CityDemand? = null
        assertEquals(CityDemand.Levels.NONE, CityDemandEngine.cityDemandLevels(demand, demandTown))
        demand = CityDemandEngine.setCityDemand(demand, enabled = true, land = demandTown)
        val townMix = CityMix(shopJobs = 882_352L, workJobs = 1_764_705L)
        assertEquals(CityDemand(baseline = townMix), demand)
        assertEquals(CityDemand.Levels.NONE, CityDemandEngine.cityDemandLevels(demand, demandTown))

        val moreHomes = demandTown + CityLandCell(10, 10, CityLandUse.RESIDENTIAL, 34L, 0L)
        val replaced = CityDemandEngine.settleCityMix(demand, moreHomes, replacing = true)
        assertEquals(CityMix(shopJobs = 802_139L, workJobs = 1_604_278L), replaced!!.baseline)
        assertEquals(replaced, CityDemandEngine.settleCityMix(replaced, demandTown, replacing = false))

        // Turning on with no residents waits for first settleCityMix with residents
        var waiting = CityDemandEngine.setCityDemand(null, enabled = true, land = emptyList())
        assertEquals(CityDemand(baseline = null), waiting)
        waiting = CityDemandEngine.settleCityMix(waiting, emptyList())
        assertEquals(CityDemand(baseline = null), waiting)
        waiting = CityDemandEngine.settleCityMix(waiting, demandTown)
        assertEquals(CityDemand(baseline = townMix), waiting)
        assertNull(CityDemandEngine.setCityDemand(waiting, enabled = false, land = demandTown))

        // Decision 88: keepCityMix preserves demand across freshly streamed land blocks
        val block0 = listOf(
            CityLandCell(1, 1, CityLandUse.RESIDENTIAL, 1_000L, 0L),
            CityLandCell(1, 2, CityLandUse.COMMERCIAL, 0L, 400L),
            CityLandCell(1, 3, CityLandUse.OFFICE, 0L, 400L),
        )
        val started = CityDemandEngine.setCityDemand(null, enabled = true, land = block0)!!
        assertEquals(CityMix(shopJobs = 400_000L, workJobs = 400_000L), started.baseline)
        val block1 = listOf(CityLandCell(1, 20, CityLandUse.OFFICE, 10L, 5_000L))
        val kept = CityDemandEngine.keepCityMix(started, fresh = block1, overResidents = 1_000L)!!
        assertEquals(CityMix(shopJobs = 396_039L, workJobs = 5_346_534L), kept.baseline)
        assertEquals(CityDemand.Levels.NONE, CityDemandEngine.cityDemandLevels(kept, block0 + block1))
    }

    @Test
    fun cityDemandJsonAndVersion32FixtureRoundTrip() {
        assertEquals("{}", MultiRegionJson.encode(CityDemand()))
        assertEquals(CityDemand(), CityDemand.fromJson(MultiRegionJson.parse("{}")))
        for (bad in listOf(
            """{"baseline":{"shopJobs":-1,"workJobs":0}}""",
            """{"baseline":{"shopJobs":0,"workJobs":1000000000001}}""",
            """{"baseline":{"shopJobs":1}}""",
        )) {
            assertThrows(bad, MultiRegionDecodingException::class.java) {
                CityDemand.fromJson(MultiRegionJson.parse(bad))
            }
        }

        val save = MultiRegionJson.parse(repoText("SaveFixtures/v32-city-demand.json")) as JsonValue.Object
        val worldObj = save.members["world"] as JsonValue.Object
        val cdJson = worldObj.members["cityDemand"]!!
        val parsed = CityDemand.fromJson(cdJson)
        assertEquals(CityMix(shopJobs = 882_352L, workJobs = 1_764_705L), parsed.baseline)
        assertEquals(MultiRegionJson.encode(cdJson), MultiRegionJson.encode(parsed))
    }

    // endregion

    // region 3. StationCommerce unit tests

    @Test
    fun stationCommerceTakingsAndCommandsMatchSwift() {
        assertEquals(Money.ZERO, StationCommerceLevel.CONVENIENCE_STORE.takings(0L))
        assertEquals(Money(128_500L), StationCommerceLevel.CONVENIENCE_STORE.takings(4_000L))
        assertEquals(Money(1_350_000L), StationCommerceLevel.ARCADE.takings(60_000L))
        assertEquals(Money(4_860_000L), StationCommerceLevel.MALL.takings(60_000L))
        assertEquals(Money(6_075_000L), StationCommerceLevel.MALL.takings(90_000L))
        for (level in StationCommerceLevel.entries) {
            val most = Money(level.centsPerPerson * level.halfPeople)
            assertTrue(level.takings(StationCommerceDay.MAXIMUM_PEOPLE) < most)
            assertTrue(level.takings(Long.MAX_VALUE) < most)
            assertEquals(Money.ZERO, level.takings(-5L))
        }
        assertEquals(4_800_000_000L, StationCommerceLevel.entries.sumOf { it.price.amount })

        var world = StationCommerceWorld(
            balance = Money(6_000_000_000L),
            stations = listOf(
                StationCommerceStation(id = 1L, demand = StationCommerceStationDemand(1_500L)),
                StationCommerceStation(id = 2L),
                StationCommerceStation(id = 3L, isDepot = true),
                StationCommerceStation(id = 4L, isSignal = true),
            ),
        )
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.StationIsDepot(3L)),
            StationCommerceEngine.buildStationCommerce(world, 3L),
        )
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.StationIsSignal(4L)),
            StationCommerceEngine.buildStationCommerce(world, 4L),
        )
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.UnknownStation(99L)),
            StationCommerceEngine.buildStationCommerce(world, 99L),
        )

        val built = (StationCommerceEngine.buildStationCommerce(world, 2L) as StationCommerceResult.Done).value
        world = built.world
        assertEquals(StationCommerceLevel.CONVENIENCE_STORE, world.station(2L)!!.commerce)
        assertEquals(Money(6_000_000_000L - 105_000_000L), world.balance)
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.StationCommerceMaxedOut),
            StationCommerceEngine.buildStationCommerce(world, 2L),
        )

        world = (StationCommerceEngine.upgradeStationCommerce(world, 2L) as StationCommerceResult.Done).value.world
        world = (StationCommerceEngine.upgradeStationCommerce(world, 2L) as StationCommerceResult.Done).value.world
        assertEquals(StationCommerceLevel.MALL, world.station(2L)!!.commerce)
        assertEquals(Money(6_000_000_000L - 4_800_000_000L), world.balance)
        assertEquals(listOf(105_000_000L, 945_000_000L, 3_750_000_000L), world.commerceAssets.map { it.cost.amount })
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.StationCommerceMaxedOut),
            StationCommerceEngine.upgradeStationCommerce(world, 2L),
        )

        val demolished = (StationCommerceEngine.demolishStationCommerce(world, 2L) as StationCommerceResult.Done).value
        assertNull(demolished.world.station(2L)!!.commerce)
        assertEquals(world.balance, demolished.world.balance)
        assertTrue(demolished.world.commerceAssets.isEmpty())
        assertEquals(Money(4_800_000_000L), demolished.capitalBooking!!.writeOff)
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.NoStationCommerce(2L)),
            StationCommerceEngine.demolishStationCommerce(demolished.world, 2L),
        )
        assertEquals(
            StationCommerceResult.Refused(StationCommerceRefusal.NoStationCommerce(2L)),
            StationCommerceEngine.upgradeStationCommerce(demolished.world, 2L),
        )
    }

    @Test
    fun stationCommerceSettlementClosedStationAndVersion57Fixture() {
        val accounts = LineAccounts(
            flows = listOf(
                StationFlowDay(station = 2L, day = 0L, boarded = 3_000L, alighted = 3_000L, transferred = 2_000L),
                StationFlowDay(station = 5L, day = 0L, boarded = 500L, alighted = 500L, transferred = 0L),
            ),
        )
        val world = StationCommerceWorld(
            balance = Money(1_000_000L),
            lineAccounts = accounts,
            stations = listOf(
                StationCommerceStation(id = 2L, commerce = StationCommerceLevel.CONVENIENCE_STORE),
                StationCommerceStation(id = 4L, commerce = StationCommerceLevel.CONVENIENCE_STORE),
                StationCommerceStation(id = 5L, operationMode = StationCommerceOperationMode.CLOSED, commerce = StationCommerceLevel.CONVENIENCE_STORE),
            ),
        )
        // Station 2: 3000 + 3000 - 2000 = 4000 people -> NT$1,285 (128_500 cents)
        val day2 = StationCommerceEngine.stationCommerceDay(world, id = 2L, onDay = 0L)
        assertEquals(4_000L, day2.people)
        assertEquals(Money(128_500L), day2.takings)
        assertEquals(Money(18_000L), day2.upkeep)
        assertEquals(Money(110_500L), day2.net)
        // Closed station takes nothing even though flow record exists
        assertEquals(0L, StationCommerceEngine.stationCommercePeople(world, id = 5L, onDay = 0L))

        val settled = StationCommerceEngine.settleStationCommerce(world, day = 0L, time = GameTime(GameTime.SECONDS_PER_DAY))
        val entry = settled.entry!!
        assertEquals("dailyStationCommerce", entry.kind)
        assertEquals(Money(128_500L - 3L * 18_000L), entry.amount)
        assertEquals(listOf(Money(128_500L), Money(-3L * 18_000L)), entry.breakdown.map { it.amount })
        assertEquals(world.balance + entry.amount, settled.world.balance)

        // Without line accounts: twice scaled trips
        val noAccounts = StationCommerceWorld(
            stations = listOf(StationCommerceStation(id = 1L, demand = StationCommerceStationDemand(1_500L))),
        )
        assertEquals(3_000L, StationCommerceEngine.stationCommercePeople(noAccounts, id = 1L, onDay = 0L))

        // JSON and SaveFixtures/v57-station-commerce.json
        assertEquals("3", MultiRegionJson.encode(StationCommerceLevel.MALL))
        assertEquals(StationCommerceLevel.MALL, StationCommerceLevel.fromJson(MultiRegionJson.parse("3")))
        assertThrows(MultiRegionDecodingException::class.java) { StationCommerceLevel.fromJson(MultiRegionJson.parse("4")) }
        assertFalse(StationCommerceEngine.isValidStationCommerce(StationCommerceStation(id = 1L, isDepot = true, commerce = StationCommerceLevel.CONVENIENCE_STORE)))

        val save = MultiRegionJson.parse(repoText("SaveFixtures/v57-station-commerce.json")) as JsonValue.Object
        val stations = ((save.members["world"] as JsonValue.Object).members["stations"] as JsonValue.Array).items
        val stationB = stations.map { it as JsonValue.Object }.first { MultiRegionJson.asLong(it.members["id"]!!) == 2L }
        assertEquals(StationCommerceLevel.MALL, StationCommerceLevel.fromJson(stationB.members["commerce"]!!))
    }

    // endregion

    // region 4. Venues unit tests

    @Test
    fun venueCatalogSchedulesAndDayFactorsMatchSwift() {
        assertEquals(VenueRules.VENUES, CityPlacedBuildingKind.entries.filter { it.isVenue })
        for (kind in VenueRules.VENUES) {
            assertTrue(kind.isSubsidiary)
            assertTrue(kind.bringsRiders)
            assertFalse(kind.isSight)
            assertEquals(CityBuildingCapacity(0L, 0L), kind.capacity)
            assertEquals(1, kind.looks)
            assertFalse(kind.standsOnShore)
            assertEquals(24, VenueRules.outbound(kind).size)
            assertEquals(24, VenueRules.back(kind).size)
        }
        assertEquals(listOf(2_048L, 2_048L, 3_072L, 2_048L, 3_072L), VenueRules.VENUES.map { it.side })
        assertEquals(listOf(1L, 12L, 1L, 3L, 3L), VenueRules.VENUES.map { it.floors })
        assertEquals(
            listOf(CityLandUse.COMMERCIAL, CityLandUse.OFFICE, CityLandUse.AGRICULTURAL, CityLandUse.LEISURE, CityLandUse.LEISURE),
            VenueRules.VENUES.map { it.use },
        )
        fun busiest(hours: List<Long>): Int = hours.indices.maxBy { hours[it] }
        assertEquals(listOf(6, 8, 10, 19, 18), VenueRules.VENUES.map { busiest(VenueRules.outbound(it)) })
        assertEquals(listOf(8, 18, 16, 22, 21), VenueRules.VENUES.map { busiest(VenueRules.back(it)) })

        val site = CityPlanPoint(31_000L, 26_768L)
        fun exp(kind: CityPlacedBuildingKind, day: Long) = VenuesEngine.venueRidersExpected(kind, site, day)
        assertEquals(listOf(0L, 240L, 312L, 312L), listOf(0L, 1L, 5L, 6L).map { exp(CityPlacedBuildingKind.MORNING_MARKET, it) })
        assertEquals(listOf(360L, 360L, 54L, 0L), listOf(0L, 4L, 5L, 6L).map { exp(CityPlacedBuildingKind.OFFICE_TOWER, it) })
        assertEquals(listOf(0L, 240L, 312L, 312L), listOf(0L, 3L, 4L, 5L).map { exp(CityPlacedBuildingKind.THEATRE, it) })
        assertEquals(listOf(38L, 38L, 480L, 480L, 480L), listOf(0L, 3L, 4L, 5L, 6L).map { exp(CityPlacedBuildingKind.SPORTS_ARENA, it) })

        val sunday = VenueRules.tourismDayFactor(weekday = 0, holiday = false)
        assertEquals(sunday, VenueRules.dayFactor(CityPlacedBuildingKind.LEISURE_FARM, 0, false, VenueWeather.CLEAR))
        assertEquals(sunday * 700L / 1_000L, VenueRules.dayFactor(CityPlacedBuildingKind.LEISURE_FARM, 0, false, VenueWeather.RAIN))
        assertEquals(sunday * 400L / 1_000L, VenueRules.dayFactor(CityPlacedBuildingKind.LEISURE_FARM, 0, false, VenueWeather.THUNDERSTORM))
        assertEquals(1_300L, VenueRules.dayFactor(CityPlacedBuildingKind.MORNING_MARKET, 1, true, VenueWeather.CLEAR))
        assertEquals(1_300L, VenueRules.dayFactor(CityPlacedBuildingKind.THEATRE, 1, true, VenueWeather.CLEAR))
        assertEquals(0L, VenueRules.dayFactor(CityPlacedBuildingKind.OFFICE_TOWER, 2, true, VenueWeather.CLEAR))
        assertEquals(1_000L, VenueRules.dayFactor(CityPlacedBuildingKind.SPORTS_ARENA, 2, true, VenueWeather.CLEAR))
    }

    @Test
    fun venueHourlyFlowsCloseDayAndVersion118FixtureMatchSwift() {
        val home = 1L
        val foot = 2L
        val site = CityPlanPoint(31_000L, 26_768L)
        val sources = listOf(
            VenueSourceStation(home, CityPlanPoint(10_000L, 32_768L), residents = 0L, dailyTrips = 10_000L),
            VenueSourceStation(foot, CityPlanPoint(30_000L, 32_768L), residents = 0L, dailyTrips = 0L),
        )

        // Office tower on Monday: 250 workers
        val tower = VenuePlacedBuilding(1L, CityPlacedBuildingKind.OFFICE_TOWER, site)
        val officeFlows = VenuesEngine.computeVenueFlows(listOf(tower), sources, { foot }, onDay = 0L)
        assertEquals(250L, officeFlows.arrivals[1L])
        assertEquals(listOf(50L, 125L, 75L), officeFlows.hourly(home, foot).subList(7, 10))
        assertEquals(listOf(50L, 100L, 75L, 25L), officeFlows.hourly(foot, home).subList(17, 21))

        // Sports arena on Friday: 480 fans leaving 48 / 336 / 96 over 20..22
        val arena = VenuePlacedBuilding(2L, CityPlacedBuildingKind.SPORTS_ARENA, site)
        val arenaFlows = VenuesEngine.computeVenueFlows(listOf(arena), sources, { foot }, onDay = 4L)
        assertEquals(480L, arenaFlows.arrivals[2L])
        assertEquals(listOf(48L, 336L, 96L), arenaFlows.hourly(foot, home).subList(20, 23))

        // Morning market on Tuesday: 240 shoppers over 5..8
        val market = VenuePlacedBuilding(3L, CityPlacedBuildingKind.MORNING_MARKET, site)
        val marketFlows = VenuesEngine.computeVenueFlows(listOf(market), sources, { foot }, onDay = 1L)
        assertEquals(240L, marketFlows.arrivals[3L])
        assertEquals(listOf(48L, 96L, 72L, 24L), marketFlows.hourly(home, foot).subList(5, 9))

        // Shut on Monday: morning market + theatre draw 0
        val shutFlows = VenuesEngine.computeVenueFlows(
            listOf(market, VenuePlacedBuilding(4L, CityPlacedBuildingKind.THEATRE, site)),
            sources,
            { foot },
            onDay = 0L,
        )
        assertTrue(shutFlows.arrivals.isEmpty())

        // Visitors validation
        assertTrue(VenuesEngine.isValidVisitors(CityPlacedBuildingKind.THEATRE, 0L))
        assertFalse(VenuesEngine.isValidVisitors(CityPlacedBuildingKind.THEATRE, -1L))
        assertFalse(VenuesEngine.isValidVisitors(CityPlacedBuildingKind.HOUSE, 1L))

        // SaveFixtures/v118-venues.json
        val save = MultiRegionJson.parse(repoText("SaveFixtures/v118-venues.json")) as JsonValue.Object
        val placedJson = ((save.members["world"] as JsonValue.Object).members["placedBuildings"] as JsonValue.Array).items
        val venues = placedJson.map(VenuePlacedBuilding::fromJson)
        assertEquals(VenueRules.VENUES, venues.map { it.kind })
        assertEquals(listOf(0L, 250L, 125L, 0L, 38L), venues.map { it.visitors })
        for (v in venues) assertTrue(VenuesEngine.isValidVisitors(v.kind, v.visitors))
    }

    // endregion

    // region 5. Swift 6.4 golden parity sweeps (unmodified Swift source files)

    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int64(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun bool(): Boolean = (next() and 1uL) == 1uL
    }

    private class FnvDigest {
        private var value: ULong = 14_695_981_039_346_656_037uL

        fun add(line: String) {
            for (byte in "$line\n".encodeToByteArray()) {
                value = (value xor byte.toUByte().toULong()) * 1_099_511_628_211uL
            }
        }

        val hex: String get() = value.toString(16).padStart(16, '0')
    }

    @Test
    fun buildingSale250StepSweepMatchesSwiftExactly() {
        val rng = SplitMix64(2142_01uL)
        val digest = FnvDigest()
        val kinds = CityPlacedBuildingKind.entries
        val uses = CityLandUse.entries

        for (step in 0 until 250) {
            val managed = rng.int64(5L) != 0L
            val unlimited = rng.int64(7L) == 0L
            val balance = Money(rng.int64(10_000_000_000L))
            val clock = GameTime(rng.int64(400L) * 86_400L + rng.int64(86_400L))
            val cityBuildings = rng.bool()
            val cityFootprints = rng.bool()
            val areaBuyOut = rng.int64(4L) == 0L
            val modifiers = WorldRuleModifiers(
                noCosts = rng.int64(8L) == 0L,
                revenueMultiplierPermille = 1_000L,
                constructionCostMultiplierPermille = listOf(500L, 1_000L, 1_250L, 2_000L)[rng.int64(4L).toInt()],
                maintenanceCostMultiplierPermille = 1_000L,
            )

            val count = rng.int64(4L).toInt() + 1
            val placed = mutableListOf<BuildingSalePlacedBuilding>()
            val assets = mutableListOf<BuildingSaleAssetRecord>()
            for (i in 1..count) {
                val kind = kinds[rng.int64(kinds.size.toLong()).toInt()]
                val cx = 20_480L + rng.int64(16_384L)
                val cy = 20_480L + rng.int64(16_384L)
                val cap = kind.capacity
                val b = BuildingSalePlacedBuilding(
                    id = i.toLong(),
                    kind = kind,
                    centre = CityPlanPoint(cx, cy),
                    residents = if (cap.residents > 0L) rng.int64(cap.residents + 1L) else 0L,
                    jobs = if (cap.jobs > 0L) rng.int64(cap.jobs + 1L) else 0L,
                    buildingCost = Money(rng.int64(500_000_000L)),
                    landCost = Money(rng.int64(500_000_000L)),
                    trailingProfit = Money(rng.int64(300_000_000L) - 50_000_000L),
                )
                placed.add(b)
                if (rng.int64(6L) != 0L) {
                    val days = rng.int64(10_801L)
                    val totalCost = b.cost
                    val dep = WorldRuleModifiers.share(totalCost, numerator = days, denominator = 10_800L)
                    assets.add(BuildingSaleAssetRecord(BuildingSaleAssetKind.BUILDING, i.toLong(), totalCost, dep, days))
                }
            }

            val cellMap = linkedMapOf<CityCellPosition, CityLandCell>()
            repeat(rng.int64(6L).toInt()) {
                val r = 4 + rng.int64(7L).toInt()
                val c = 4 + rng.int64(7L).toInt()
                val use = uses[rng.int64(uses.size.toLong()).toInt()]
                val res = if (use == CityLandUse.PARK) 0L else rng.int64(120L)
                val jobs = if (use == CityLandUse.PARK) 0L else rng.int64(120L)
                cellMap[CityCellPosition(r, c)] = CityLandCell(r, c, use, res, jobs)
            }
            val land = cellMap.values.sortedWith(compareBy({ it.row }, { it.column }))
            val bldgs = if (cityBuildings) BuildingSaleCityBuildings.fitting(land) else BuildingSaleCityBuildings()
            val water = mutableSetOf<CityCellPosition>()
            repeat(rng.int64(4L).toInt()) {
                val r = 4 + rng.int64(7L).toInt()
                val c = 4 + rng.int64(7L).toInt()
                if (CityCellPosition(r, c) !in cellMap) water.add(CityCellPosition(r, c))
            }

            val world = BuildingSaleWorld(
                managed = managed,
                unlimitedFunds = unlimited,
                clock = clock,
                balance = balance,
                ruleModifiers = modifiers,
                cityBuildings = cityBuildings,
                cityFootprints = cityFootprints,
                areaBuyOut = areaBuyOut,
                placedBuildings = placed,
                assets = assets,
                land = land,
                buildings = bldgs,
                water = water,
            )

            val landValueOf: (BuildingSalePlacedBuilding, List<BuildingSalePlacedBuilding>) -> Long = { target, active ->
                val base = 15_000L + BuildingSaleEngine.cellIndex(target.centre.x).toLong() * 313L +
                    BuildingSaleEngine.cellIndex(target.centre.y).toLong() * 197L
                val bonus = active.count {
                    it.kind == CityPlacedBuildingKind.PARK ||
                        it.kind == CityPlacedBuildingKind.SCHOOL ||
                        it.kind == CityPlacedBuildingKind.HOSPITAL
                }.toLong() * 2_500L
                base + bonus
            }

            val targetId = rng.int64((count + 1).toLong()) + 1L
            val quote = BuildingSaleEngine.saleQuote(world, targetId, landValueOf)
            if (quote != null) {
                digest.add(
                    "S$step:Q:${quote.landRight.amount},${quote.land.amount},${quote.buildingBookValue.amount}," +
                        "${quote.building.amount},${quote.occupancyFactor},${quote.propertyPrice.amount}," +
                        "${quote.businessValue.amount},${quote.businessCapped},${quote.price.amount}," +
                        "${quote.bookValue.amount},${quote.gain.amount}",
                )
            } else {
                digest.add("S$step:Q:nil")
            }

            when (val res = BuildingSaleEngine.sellPlacedBuilding(world, targetId, landValueOf)) {
                is BuildingSaleResult.Done -> {
                    val w = res.value.world
                    val landSummary = w.land.joinToString(";") { "${it.row},${it.column},${it.use.rawValue},${it.residents},${it.jobs}" }
                    val bldgSummary = w.buildings.all.joinToString(";") { "${it.id},${it.kind.rawValue},${it.use.rawValue},${it.density.rawValue}" }
                    val capSummary = w.capitalDays.joinToString(";") { "${it.day}:${it.saleProceeds.amount}:${it.saleBookValue.amount}" }
                    val pbIds = w.placedBuildings.map { it.id }
                    digest.add(
                        "S$step:OK:${res.value.quote.price.amount}:B=${w.balance.amount}:PB=$pbIds:" +
                            "A=${w.assets.size}:C=$capSummary:L=$landSummary:CB=$bldgSummary",
                    )
                }
                is BuildingSaleResult.Refused -> {
                    val refusal = res.reason as BuildingSaleRefusal.UnknownPlacedBuilding
                    digest.add("S$step:ERR:unknownPlacedBuilding(${refusal.id})")
                }
            }
        }
        assertEquals("88a68510171344c8", digest.hex)
    }

    @Test
    fun cityDemand300StepSweepMatchesSwiftExactly() {
        val rng = SplitMix64(2142_02uL)
        val digest = FnvDigest()
        val uses = CityLandUse.entries

        var demand: CityDemand? = null
        var land = listOf<CityLandCell>()

        fun randomCells(maxCount: Int): List<CityLandCell> {
            val n = rng.int64((maxCount + 1).toLong()).toInt()
            return List(n) { i ->
                val use = uses[rng.int64(uses.size.toLong()).toInt()]
                val res = if (use == CityLandUse.PARK) 0L else rng.int64(5_000L)
                val jobs = if (use == CityLandUse.PARK) 0L else rng.int64(8_000L)
                CityLandCell(row = i / 10, column = i % 10, use = use, residents = res, jobs = jobs)
            }
        }

        for (step in 0 until 300) {
            when (rng.int64(7L).toInt()) {
                0 -> demand = CityDemandEngine.setCityDemand(demand, rng.bool(), land)
                1 -> land = randomCells(8)
                2 -> demand = CityDemandEngine.settleCityMix(demand, land, replacing = rng.bool())
                3 -> {
                    val fresh = randomCells(5)
                    val prevResidents = land.sumOf { it.residents }
                    demand = CityDemandEngine.keepCityMix(demand, fresh = fresh, overResidents = prevResidents)
                    land = land + fresh
                }
                4 -> {
                    val hugeResidents = (rng.int64(5_000_000L) + 1L) * 1_000L
                    val fresh = listOf(
                        CityLandCell(99, 99, uses[rng.int64(uses.size.toLong()).toInt()], rng.int64(100_000L), rng.int64(100_000L)),
                    )
                    demand = CityDemandEngine.keepCityMix(demand, fresh = fresh, overResidents = hugeResidents)
                }
                5 -> {
                    val amt = rng.int64(100_000L)
                    val lvl = rng.int64(2_001L) - 1_000L
                    digest.add("D$step:SCALED:${CityDemand.scaled(amt, by = lvl)}")
                }
                else -> {
                    val lv = CityDemandEngine.cityDemandLevels(demand, land)
                    val byUse = uses.joinToString(",") { lv.level(it)?.toString() ?: "nil" }
                    digest.add("D$step:USE:$byUse")
                }
            }
            val lv = CityDemandEngine.cityDemandLevels(demand, land)
            val jsonStr = demand?.let(MultiRegionJson::encode) ?: "nil"
            digest.add("D$step:$jsonStr:${lv.homes},${lv.shops},${lv.work}")
        }
        assertEquals("090cb69b70ae0212", digest.hex)
    }

    @Test
    fun stationCommerce250StepSweepMatchesSwiftExactly() {
        val rng = SplitMix64(2142_03uL)
        val digest = FnvDigest()

        val probePeople = listOf(
            Long.MIN_VALUE, -500L, -1L, 0L, 1L, 7L, 100L, 2_999L, 3_000L, 4_000L,
            19_999L, 20_000L, 60_000L, 89_999L, 90_000L, 500_000L,
            StationCommerceDay.MAXIMUM_PEOPLE - 1L, StationCommerceDay.MAXIMUM_PEOPLE, Long.MAX_VALUE,
        )
        for (level in StationCommerceLevel.entries) {
            val vals = probePeople.joinToString(",") { level.takings(it).amount.toString() }
            digest.add("TAKINGS:${level.rawValue}:${level.price.amount}:${level.centsPerPerson}:${level.halfPeople}:${level.upkeep.amount}:$vals")
        }

        val scaleTrips: (Long, Long, Long) -> Long = { trips, sid, day ->
            val boost = if (day % 7L == 0L) 250L else 0L
            val drop = if ((day + sid) % 5L == 0L) 100L else 0L
            StationCommerceEngine.scaledTrips(trips, holidayBoost = boost, weatherDrop = drop)
        }

        var world = StationCommerceWorld(
            balance = Money(10_000_000_000L),
            stations = listOf(
                StationCommerceStation(id = 1L, demand = StationCommerceStationDemand(1_500L)),
                StationCommerceStation(id = 2L, demand = StationCommerceStationDemand(25_000L)),
                StationCommerceStation(id = 3L, isDepot = true),
                StationCommerceStation(id = 4L, isSignal = true),
                StationCommerceStation(id = 5L, operationMode = StationCommerceOperationMode.CLOSED, demand = StationCommerceStationDemand(4_000L)),
            ),
        )
        var capitalDays = mutableListOf<StationCommerceCapitalBooking>()

        fun applyBooking(booking: StationCommerceCapitalBooking?) {
            if (booking == null) return
            val existing = capitalDays.indexOfFirst { it.day == booking.day }
            if (existing >= 0) {
                val cur = capitalDays[existing]
                capitalDays[existing] = cur.copy(
                    capitalSpending = minOf(cur.capitalSpending + booking.capitalSpending, Money(1L shl 50)),
                    writeOff = minOf(cur.writeOff + booking.writeOff, Money(1L shl 50)),
                )
            } else {
                val insertAt = capitalDays.indexOfFirst { it.day > booking.day }.let { if (it >= 0) it else capitalDays.size }
                capitalDays.add(insertAt, booking)
            }
            capitalDays = capitalDays.filter { it.day > booking.day - 732L }.toMutableList()
        }

        fun formatRefusal(refusal: StationCommerceRefusal): String = when (refusal) {
            is StationCommerceRefusal.UnknownStation -> "unknownStation(${refusal.id})"
            is StationCommerceRefusal.StationIsDepot -> "stationIsDepot(${refusal.id})"
            is StationCommerceRefusal.StationIsSignal -> "stationIsSignal(${refusal.id})"
            is StationCommerceRefusal.NoStationCommerce -> "noStationCommerce(${refusal.id})"
            StationCommerceRefusal.StationCommerceMaxedOut -> "stationCommerceMaxedOut"
            is StationCommerceRefusal.InsufficientFunds ->
                "insufficientFunds(${refusal.required.amount},${refusal.available.amount})"
        }

        for (step in 0 until 250) {
            val sid = rng.int64(6L) + 1L
            val day = rng.int64(30L)
            world = world.copy(clock = GameTime(day * 86_400L + rng.int64(86_400L)))
            when (rng.int64(10L).toInt()) {
                0 -> when (val res = StationCommerceEngine.buildStationCommerce(world, sid)) {
                    is StationCommerceResult.Done -> {
                        world = res.value.world
                        applyBooking(res.value.capitalBooking)
                        digest.add("C$step:BUILD:OK:$sid")
                    }
                    is StationCommerceResult.Refused -> digest.add("C$step:BUILD:ERR:${formatRefusal(res.reason)}")
                }
                1 -> when (val res = StationCommerceEngine.upgradeStationCommerce(world, sid)) {
                    is StationCommerceResult.Done -> {
                        world = res.value.world
                        applyBooking(res.value.capitalBooking)
                        digest.add("C$step:UP:OK:$sid")
                    }
                    is StationCommerceResult.Refused -> digest.add("C$step:UP:ERR:${formatRefusal(res.reason)}")
                }
                2 -> when (val res = StationCommerceEngine.demolishStationCommerce(world, sid)) {
                    is StationCommerceResult.Done -> {
                        world = res.value.world
                        applyBooking(res.value.capitalBooking)
                        digest.add("C$step:DEL:OK:$sid")
                    }
                    is StationCommerceResult.Refused -> digest.add("C$step:DEL:ERR:${formatRefusal(res.reason)}")
                }
                3 -> world = world.copy(managed = rng.bool(), unlimitedFunds = rng.int64(5L) == 0L)
                4 -> {
                    val weekly = rng.bool()
                    val accounts = if (rng.bool()) {
                        LineAccounts(
                            flows = listOf(
                                StationFlowDay(1L, day, rng.int64(10_000L), rng.int64(10_000L), rng.int64(2_000L)),
                                StationFlowDay(2L, day, rng.int64(90_000L), rng.int64(90_000L), rng.int64(15_000L)),
                                StationFlowDay(5L, day, 5_000L, 5_000L, 0L),
                            ),
                        )
                    } else {
                        null
                    }
                    world = world.copy(weeklyDemand = weekly, lineAccounts = accounts)
                }
                5 -> world = world.copy(
                    ruleModifiers = WorldRuleModifiers(
                        noCosts = rng.int64(6L) == 0L,
                        revenueMultiplierPermille = listOf(500L, 1_000L, 1_500L, 2_000L)[rng.int64(4L).toInt()],
                        constructionCostMultiplierPermille = listOf(500L, 1_000L, 1_500L)[rng.int64(3L).toInt()],
                        maintenanceCostMultiplierPermille = listOf(0L, 500L, 1_000L, 2_000L)[rng.int64(4L).toInt()],
                    ),
                )
                6 -> {
                    val override = if (rng.bool()) StationCommerceLevel.entries[rng.int64(3L).toInt()] else null
                    val d = StationCommerceEngine.stationCommerceDay(world, sid, override, day, scaleTrips)
                    digest.add("C$step:DAY:$sid:${override?.rawValue ?: 0}:${d.people},${d.takings.amount},${d.upkeep.amount},${d.net.amount}")
                }
                7 -> world = world.copy(balance = Money(rng.int64(6_000_000_000L)))
                else -> {
                    val settled = StationCommerceEngine.settleStationCommerce(world, day, GameTime((day + 1L) * 86_400L), scaleTrips)
                    world = settled.world
                    val entry = settled.entry
                    if (entry != null) {
                        val lines = entry.breakdown.joinToString(",") { "${it.item.rawValue}=${it.amount.amount}" }
                        digest.add("C$step:SETTLE:${entry.amount.amount}:$lines")
                    } else {
                        digest.add("C$step:SETTLE:NONE")
                    }
                }
            }
            val stState = world.stations.joinToString(",") { "${it.id}=${it.commerce?.rawValue ?: 0}" }
            val assetsSummary = world.commerceAssets.joinToString(",") { "${it.owner}:${it.cost.amount}" }
            val capSummary = capitalDays.lastOrNull()?.let { "${it.day}:${it.capitalSpending.amount}:${it.writeOff.amount}" } ?: "none"
            digest.add("C$step:STATE:${world.balance.amount}:$stState:A=[$assetsSummary]:C=$capSummary")
        }
        assertEquals("727dadb0de97e951", digest.hex)
    }

    @Test
    fun venuesExhaustiveMatrixAndDaySweepMatchSwiftExactly() {
        val digest = FnvDigest()
        for (kind in CityPlacedBuildingKind.entries) {
            val out = VenueRules.outbound(kind).joinToString(",")
            val back = VenueRules.back(kind).joinToString(",")
            digest.add(
                "V:KIND:${kind.rawValue}:${kind.isVenue}:${VenueRules.riders(kind)}:" +
                    "${VenueRules.residentsPerRider(kind)}:${VenueRules.reach(kind)}:" +
                    "${VenueRules.spend(kind)}:${VenueRules.variableCostPercent(kind)}:O=$out:B=$back",
            )
            for (weekday in 0..6) {
                for (holiday in listOf(false, true)) {
                    for (weather in VenueWeather.entries) {
                        val f = VenueRules.dayFactor(kind, weekday, holiday, weather)
                        digest.add("V:DF:${kind.rawValue}:$weekday:$holiday:${weather.rawValue}:$f")
                    }
                }
            }
        }

        val isHoliday: (Long) -> Boolean = { day -> day % 17L == 0L }
        val weatherAt: (Long, CityPlanPoint) -> VenueWeather = { day, pt ->
            val idx = (((day * 3L + pt.x / 1_000L + pt.y / 1_000L) % 3L + 3L) % 3L).toInt()
            VenueWeather.entries[idx]
        }
        val pt = CityPlanPoint(31_000L, 26_768L)
        for (day in -3L..365L) {
            val vals = CityPlacedBuildingKind.entries.joinToString(",") {
                VenuesEngine.venueRidersExpected(it, pt, day, isHoliday, weatherAt).toString()
            }
            digest.add("V:EXP:$day:$vals")
        }

        var buildings = listOf(
            VenuePlacedBuilding(1L, CityPlacedBuildingKind.MORNING_MARKET, pt, visitors = 10L),
            VenuePlacedBuilding(2L, CityPlacedBuildingKind.OFFICE_TOWER, pt, visitors = 20L),
            VenuePlacedBuilding(3L, CityPlacedBuildingKind.TEMPLE, pt, visitors = 77L),
            VenuePlacedBuilding(4L, CityPlacedBuildingKind.SPORTS_ARENA, pt, visitors = 30L),
        )
        val arrivalsOnDay: (Long) -> Map<Long, Long> = { day ->
            mapOf(1L to (day * 11L + 5L), 2L to (day * 13L + 7L), 3L to 999L)
        }
        buildings = VenuesEngine.closeVenueDay(buildings, day = -1L, arrivalsOnDay = arrivalsOnDay)
        digest.add("V:CLOSE:-1:${buildings.map { it.visitors }}")
        buildings = VenuesEngine.closeVenueDay(buildings, day = 5L, arrivalsOnDay = arrivalsOnDay)
        digest.add("V:CLOSE:5:${buildings.map { it.visitors }}")
        val now = GameTime(6L * 86_400L + 120L)
        for (b in buildings) {
            for (qDay in listOf(4L, 5L, 6L)) {
                val c = VenuesEngine.venueCustomers(b, onDay = qDay, now = now, currentArrivalsOnDay = arrivalsOnDay)
                digest.add("V:CUST:${b.id}:$qDay:$c")
            }
        }
        assertEquals("38dd671c1cb7c170", digest.hex)
    }

    @Test
    fun edgeCasesAcrossAllFourEnginesMatchSwift() {
        // 1. BuildingSale: maximumPerCell clamp, exhausted city building ID, areaBuyOut full-cell claim
        val fullCell = CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 99_995L, 99_998L)
        val house = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, cornerPoint, residents = 9L, jobs = 5L)
        val maxWorld = BuildingSaleWorld(managed = false, cityBuildings = false, placedBuildings = listOf(house), land = listOf(fullCell))
        val maxSold = (BuildingSaleEngine.sellPlacedBuilding(maxWorld, 1L) { _, _ -> 0L } as BuildingSaleResult.Done).value.world
        assertEquals(CityLandCell(7, 5, CityLandUse.RESIDENTIAL, 100_000L, 100_000L), maxSold.landCell(7, 5))

        val exhausted = BuildingSaleWorld(
            managed = false,
            cityBuildings = true,
            placedBuildings = listOf(house),
            buildings = BuildingSaleCityBuildings(
                listOf(BuildingSaleCityBuilding(Long.MAX_VALUE, BuildingSaleBuildingKind.CITY, CityLandUse.RESIDENTIAL, BuildingSaleBuildingDensity.D1, listOf(CityCellPosition(0, 0)))),
            ),
        )
        val exhaustedSold = (BuildingSaleEngine.sellPlacedBuilding(exhausted, 1L) { _, _ -> 0L } as BuildingSaleResult.Done).value.world
        assertNull("exhausted building IDs leave land unchanged", exhaustedSold.landCell(7, 5))

        // 2. CityDemand: keepCityMix saturates cleanly at MAXIMUM_MIX without 64-bit overflow
        val maxed = CityDemandEngine.keepCityMix(
            CityDemand(CityMix(CityDemand.MAXIMUM_MIX, 500_000L)),
            fresh = listOf(CityLandCell(0, 0, CityLandUse.COMMERCIAL, 0L, 1_000L)),
            overResidents = 10_000_000L,
        )!!
        val maxedBase = maxed.baseline!!
        assertEquals(CityDemand.MAXIMUM_MIX, maxedBase.shopJobs)
        assertEquals(500_000L, maxedBase.workJobs)

        // 3. StationCommerce: noCosts produces null settlement row; explicit level override on closed station charges upkeep only
        val sandboxWorld = StationCommerceWorld(
            balance = Money(100L),
            ruleModifiers = WorldRuleModifiers.SANDBOX,
            stations = listOf(StationCommerceStation(id = 1L, commerce = StationCommerceLevel.CONVENIENCE_STORE)),
        )
        assertNull(StationCommerceEngine.settleStationCommerce(sandboxWorld, day = 0L, time = GameTime(86_400L)).entry)
        val closedOverride = StationCommerceEngine.stationCommerceDay(
            StationCommerceWorld(stations = listOf(StationCommerceStation(id = 1L, operationMode = StationCommerceOperationMode.CLOSED))),
            id = 1L,
            level = StationCommerceLevel.ARCADE,
            onDay = 0L,
        )
        assertEquals(0L, closedOverride.people)
        assertEquals(Money.ZERO, closedOverride.takings)
        assertEquals(Money(90_000L), closedOverride.upkeep)

        // 4. Venues: two venues within 800 m share riders; typhoon zeroes a venue's riders
        val site = CityPlanPoint(31_000L, 26_768L)
        val nearby = CityPlanPoint(31_500L, 26_768L)
        val sources = listOf(VenueSourceStation(1L, CityPlanPoint(10_000L, 32_768L), residents = 0L, dailyTrips = 10_000L))
        val pair = listOf(
            VenuePlacedBuilding(1L, CityPlacedBuildingKind.OFFICE_TOWER, site),
            VenuePlacedBuilding(2L, CityPlacedBuildingKind.OFFICE_TOWER, nearby),
        )
        val shared = VenuesEngine.computeVenueFlows(pair, sources, { 2L }, onDay = 0L)
        assertEquals(125L, shared.arrivals[1L])
        assertEquals(125L, shared.arrivals[2L])
        val typhooned = VenuesEngine.computeVenueFlows(pair, sources, { 2L }, onDay = 0L, typhoonCovers = { _, _ -> true })
        assertTrue(typhooned.arrivals.isEmpty())
    }

    // endregion
}
