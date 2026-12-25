package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2156: the Android ports of three GameCore files.
 *
 * - `Sources/GameCore/City/CompanyBuildings.swift` -> [CompanyBuildingsEngine]
 * - `Sources/GameCore/City/LandValue.swift` -> [LandValueEngine]
 * - `Sources/GameCore/Economy/Goals.swift` -> [GoalsEngine]
 *
 * 1. The three Swift files are locked (comments and whitespace stripped), and
 *    the constants and enums are read from the Swift sources directly;
 * 2. Hand-worked cases of each rule;
 * 3. Swift 6.4.4 golden sweeps: the three unmodified Swift files were
 *    compiled with a stand-in for the parts of `GameWorld` they read and run
 *    on seeded random worlds; the same seeds here must give the same lines,
 *    line for line (their count and FNV-1a 64 hash).
 */
class CompanyLandValueGoalsTest {
    private fun repoText(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun stripSwift(text: String): String = text.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun fnv64(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    // region 1. Source locks and constants

    @Test
    fun swiftSourceContentLocksMatchAllThreeFiles() {
        val locks = mapOf(
            "Sources/GameCore/City/CompanyBuildings.swift" to "7d51b035cfa82d04",
            "Sources/GameCore/City/LandValue.swift" to "684525177a716892",
            "Sources/GameCore/Economy/Goals.swift" to "539c9e247e9668ed",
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
        val company = repoText("Sources/GameCore/City/CompanyBuildings.swift")
        val landValue = repoText("Sources/GameCore/City/LandValue.swift")
        val goals = repoText("Sources/GameCore/Economy/Goals.swift")
        val placed = repoText("Sources/GameCore/City/PlacedBuilding.swift")
        val land = repoText("Sources/GameCore/City/Land.swift")
        val festivals = repoText("Sources/GameCore/Passenger/TaiwanFestivals.swift")
        val operations = repoText("Sources/GameCore/Economy/Operations.swift")
        val bounds = repoText("Sources/GameCore/World/WorldBounds.swift")
        val coordinate = repoText("Sources/GameCore/Geometry/WorldCoordinate.swift")
        val calendar = repoText("Sources/GameCore/Time/GameCalendar.swift")

        assertTrue(company.contains("public static let floorCost: Money = 12_000"))
        assertEquals(12_000L, CompanyBldgRules.FLOOR_COST.amount)
        assertTrue(company.contains("public static let upkeepBasisPoints: Int64 = ${CompanyBldgRules.UPKEEP_BASIS_POINTS}"))
        assertTrue(company.contains("public static let taxBasisPoints: Int64 = ${CompanyBldgRules.TAX_BASIS_POINTS}"))
        assertTrue(company.contains("public static let demolitionPercent: Int64 = ${CompanyBldgRules.DEMOLITION_PERCENT}"))
        assertTrue(company.contains("public static let fillBase: Int64 = ${CompanyBldgRules.FILL_BASE}"))
        assertTrue(company.contains("public static let fillByService: Int64 = ${CompanyBldgRules.FILL_BY_SERVICE}"))
        assertTrue(company.contains("public static let emptying: Int64 = ${CompanyBldgRules.EMPTYING}"))
        assertTrue(company.contains("public static let cityBuildingSide: Int64 = 2_560"))
        assertTrue(company.contains("public static let buyOutPercent: Int64 = ${CompanyBldgRules.BUY_OUT_PERCENT}"))
        assertTrue(company.contains("case .d1: 1_280") && company.contains("case .d2: 1_792") && company.contains("case .d3: 2_176"))
        assertTrue(placed.contains("public static let clearance: Int64 = ${CompanyBldgRules.CLEARANCE}"))
        assertTrue(placed.contains("let box = (minX: building.minX - c + 1, minY: building.minY - c + 1, maxX: building.maxX + c - 1, maxY: building.maxY + c - 1)"))
        assertTrue(placed.contains("if side <= 0 { below = true }") && placed.contains("if side >= 0 { above = true }"))

        assertTrue(landValue.contains("public static let vacantBase: Int64 = 3_000"))
        assertTrue(landValue.contains("public static let servicePremium: Int64 = ${LandValueRules.SERVICE_PREMIUM}"))
        assertTrue(landValue.contains("public static let accessPremium: Int64 = 3_000"))
        assertTrue(landValue.contains("public static let parkReach: Int64 = 25_600"))
        assertTrue(landValue.contains("public static let waterReach: Int64 = 10_240"))
        assertTrue(landValue.contains("public static let schoolPremium: Int64 = 2_700"))
        assertTrue(landValue.contains("public static let hospitalPremium: Int64 = 1_500"))
        assertTrue(landValue.contains("public static let industryPremiumPerTenth: Int64 = ${LandValueRules.INDUSTRY_PREMIUM_PER_TENTH}"))
        assertTrue(landValue.contains("public static let industryMostTenths: Int64 = ${LandValueRules.INDUSTRY_MOST_TENTHS}"))
        assertTrue(landValue.contains("public static let minimum: Int64 = 1_500"))
        assertTrue(landValue.contains("public static let maximum: Int64 = 150_000"))
        assertTrue(land.contains("public static let catchmentRadius: Int64 = 51_200"))
        assertTrue(land.contains("public static let cellLength: Int64 = 4_096"))

        assertTrue(goals.contains("public static let maximumGoals = ${GameGoalScenario.MAXIMUM_GOALS}"))
        assertTrue(goals.contains("public static let maximumPoints = ${GameGoalScenario.MAXIMUM_POINTS}"))
        assertTrue(goals.contains("public static let maximumDays: Int64 = GameCalendar.firstDay(ofYear: 50)"))
        assertTrue(goals.contains("count >= 1 && count <= 1 << 20"))
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50"))
        assertTrue(bounds.contains("public static let maximumSide: Int64 = 1 << 25"))
        assertEquals(1L shl 25, CatalogWorldBounds.MAXIMUM_SIDE)
        assertTrue(coordinate.contains("public static let limit: Int64 = 1 << 29"))
        assertTrue(calendar.contains("public static let commonYearDays: Int64 = ${GoalsEngine.COMMON_YEAR_DAYS}"))
        assertEquals(18_262L, GameGoalScenario.MAXIMUM_DAYS)

        fun cases(source: String, header: String): List<String> {
            val body = source.substringAfter(header).substringBefore("\n}")
            return Regex("""^\s*case (\w+)""", RegexOption.MULTILINE).findAll(body).map { it.groupValues[1] }.toList()
        }
        assertEquals(cases(land, "public enum LandUse: String"), CityLandUse.entries.map { it.rawValue })
        assertEquals(cases(festivals, "public enum FestivalKind: String"), FestivalKind.entries.map { it.rawValue })
        assertEquals(listOf("gold", "silver", "bronze"), GameGoalScenarioRating.entries.map { it.rawValue })
        assertTrue(goals.contains("case gold, silver, bronze"))
        assertTrue(goals.contains("case connect, dailyRiders, population, tallBuildings, annualNetProfit, equity"))
        assertTrue(goals.contains("case kind, points, radius, count, amount"))
        assertTrue(goals.contains("case id, goals, goldDays, silverDays, deadlineDays, insolvencyDays, trainTypes, events"))
        assertTrue(goals.contains("case scenario, startDay, achieved, insolventDays, outcome"))
        assertTrue(goals.contains("case day, rating, failure"))
    }

    // endregion

    // region 2. Hand-worked cases

    private val bounds = CatalogWorldBounds(16L * 4_096L, 16L * 4_096L)

    @Test
    fun landValueBasesPremiumsAndClampMatchSwift() {
        val empty = LandValWorld(bounds = bounds)
        val vacant = LandValueEngine.landValue(empty, 0, 0)!!
        assertEquals(3_000L, vacant.base)
        assertEquals(3_000L, vacant.value)
        assertNull(vacant.station)
        assertNull(LandValueEngine.landValue(empty, 16, 0))
        assertNull(LandValueEngine.landValue(empty, 0, -1))

        // An office D4 on the cell: 10,500 × 2,000 / 1,000.
        val office = CityLandCell(2, 2, CityLandUse.OFFICE, 10L, 500L)
        val building = BuildingSaleCityBuilding(1L, BuildingSaleBuildingKind.CITY, CityLandUse.OFFICE, BuildingSaleBuildingDensity.D4, listOf(office.position))
        val city = empty.copy(land = listOf(office), buildings = BuildingSaleCityBuildings(listOf(building)))
        assertEquals(21_000L, LandValueEngine.landValue(city, 2, 2)!!.base)
        // Decision 1025: a factor of 2,500 thousandths.
        val located = city.copy(locationFactor = { r, c -> if (r == 2 && c == 2) 2_500L else null })
        assertEquals(52_500L, LandValueEngine.landValue(located, 2, 2)!!.base)
        // Clamped to the most.
        assertEquals(150_000L, LandValueRules.value(base = 149_000L, service = 45_000L, access = 15_000L))
        assertEquals(1_500L, LandValueRules.value(base = 1_000L, service = 0L, access = 0L, company = -2_700L))

        // Two equal stations: the earlier keeps the tie; a closed one serves no one.
        val middle = LandValueEngine.middle(5, 5)
        val stations = listOf(LandValStation(7L, middle), LandValStation(3L, middle), LandValStation(9L, middle, closed = true))
        val served = empty.copy(
            drawsDemandFromLand = true,
            stations = stations,
            townGrowth = listOf(LandValPlace(9L, 1_000L, 5L), LandValPlace(7L, 400L, 2L), LandValPlace(3L, 400L, 4L)),
        )
        val value = LandValueEngine.landValue(served, 5, 5)!!
        assertEquals(7L, value.station)
        assertEquals(45L * 400L, value.servicePremium)
        assertEquals(3_000L * 2L, value.accessPremium)
        assertEquals(0L, LandValueEngine.landValue(served.copy(drawsDemandFromLand = false), 5, 5)!!.servicePremium)

        // Park, water and civic premiums.
        val park = CityLandCell(5, 9, CityLandUse.PARK, 0L, 0L)
        val school = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.SCHOOL, LandValueEngine.middle(8, 5))
        val hospital = BuildingSalePlacedBuilding(2L, CityPlacedBuildingKind.HOSPITAL, LandValueEngine.middle(5, 1))
        val amenities = empty.copy(land = listOf(park), placedBuildings = listOf(school, hospital), nearWater = { r, _ -> r == 5 })
        val near = LandValueEngine.landValue(amenities, 5, 5)!!
        assertEquals(1_800L, near.parkPremium)
        assertEquals(1_800L, near.waterPremium)
        assertEquals(2_700L + 1_500L, near.civicPremium)
        assertEquals(0L, LandValueEngine.landValue(amenities, 15, 15)!!.civicPremium)
    }

    @Test
    fun industryLiftsAndCompanyLandValueMatchSwift() {
        val homes = CityLandCell(4, 4, CityLandUse.RESIDENTIAL, 100L, 0L)
        val factory = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.SHOP, LandValueEngine.middle(4, 6))
        val world = LandValWorld(bounds = bounds, land = listOf(homes), placedBuildings = listOf(factory))
        // A shop by homes lifts them 9 tenths: 2,700.
        assertEquals(2_700L, LandValueEngine.landValue(world, 4, 4)!!.companyPremium)
        val byUse = mapOf(CityLandUse.INDUSTRIAL to listOf(homes.let { LandValueEngine.middle(4, 5) }))
        assertEquals(LandValIndustry(0L, -9L), LandValueEngine.industryTenths(LandValueEngine.middle(4, 4), CityLandUse.RESIDENTIAL, byUse))
        val all = CityLandUse.entries.filter { it != CityLandUse.PARK }.associateWith { listOf(LandValueEngine.middle(4, 4)) }
        assertEquals(14L, LandValueEngine.industryTenths(LandValueEngine.middle(4, 4), CityLandUse.COMMERCIAL, all).lift)

        // Decision 727: a house on vacant land among D4 offices takes their mean base.
        val house = BuildingSalePlacedBuilding(5L, CityPlacedBuildingKind.HOUSE, LandValueEngine.middle(8, 8))
        val cells = mutableListOf<CityLandCell>()
        val offices = mutableListOf<BuildingSaleCityBuilding>()
        for (r in 7..9) for (c in 7..9) {
            if (r == 8 && c == 8) continue
            val cell = CityLandCell(r, c, CityLandUse.OFFICE, 0L, 900L)
            cells.add(cell)
            offices.add(BuildingSaleCityBuilding(offices.size + 1L, BuildingSaleBuildingKind.CITY, CityLandUse.OFFICE, BuildingSaleBuildingDensity.D4, listOf(cell.position)))
        }
        val town = LandValWorld(bounds = bounds, land = cells.sortedBy { it.position }, buildings = BuildingSaleCityBuildings(offices), placedBuildings = listOf(house))
        val own = LandValueEngine.companyLandValue(town, house)!!
        assertEquals(21_000L, own.base)
        assertEquals(21_000L, own.value)
        assertEquals(3_000L, LandValueEngine.landValue(town, 8, 8)!!.base)
    }

    @Test
    fun companyBuildingQuotesRentUpkeepAndDemolitionMatchSwift() {
        val city = LandValWorld(bounds = bounds)
        val free = CompanyBldgWorld(city = city, managed = false)
        val centre = LandValueEngine.middle(3, 3)
        val freeQuote = CompanyBuildingsEngine.placedBuildingQuote(free, CityPlacedBuildingKind.HOUSE, centre)!!
        assertEquals(Money.ZERO, freeQuote.total)
        assertNull(CompanyBuildingsEngine.placedBuildingQuote(free, CityPlacedBuildingKind.HOUSE, CityPlanPoint(-1L, 0L)))

        // A house: 16 m a side, 2 storeys: 512 m² at NT$120, 256 m² at 3,000 cents.
        val managed = CompanyBldgWorld(city = city)
        val quote = CompanyBuildingsEngine.placedBuildingQuote(managed, CityPlacedBuildingKind.HOUSE, centre)!!
        assertEquals(Money(512L * 12_000L), quote.building)
        assertEquals(Money(256L * 3_000L), quote.land)
        assertEquals(Money.ZERO, quote.buyOut)

        // Buying out a cell by area splits the price exactly.
        val cell = CityLandCell(3, 3, CityLandUse.RESIDENTIAL, 300L, 0L)
        val withLand = managed.copy(city = city.copy(land = listOf(cell)))
        val whole = CompanyBuildingsEngine.buyOutPrice(withLand, cell)
        assertEquals(Money(whole.amount / 2L), CompanyBuildingsEngine.buyOutPrice(withLand, cell, LandValWorld.CELL_AREA / 2L))
        assertEquals(whole, CompanyBuildingsEngine.buyOutPrice(withLand, cell, LandValWorld.CELL_AREA))
        assertEquals(Money.ZERO, CompanyBuildingsEngine.buyOutPrice(withLand.copy(managed = false), cell))

        // Upkeep rounds up, tax half up, no tax with the annual taxes.
        val house = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, centre, residents = 8L, buildingCost = Money(10_001L), landCost = Money(15_000L))
        val owned = managed.withPlacedBuildings(listOf(house))
        assertEquals(CompanyBldgUpkeep(Money(3L), Money(2L)), CompanyBuildingsEngine.dailyUpkeep(owned, house))
        assertEquals(Money.ZERO, CompanyBuildingsEngine.dailyUpkeep(owned.copy(annualTaxes = true), house).tax)
        // Rent: 8 × 1000 × 1000 × 3000 / 10^7 = 2,400 cents.
        assertEquals(Money(2_400L), CompanyBuildingsEngine.dailyRent(owned, house))
        val hotel = BuildingSalePlacedBuilding(2L, CityPlacedBuildingKind.HOTEL, LandValueEngine.middle(9, 9), jobs = 10L)
        assertEquals(Money.ZERO, CompanyBuildingsEngine.dailyRent(owned, hotel))
        // Demolition: a tenth of 25,001, rounded up; nothing within the refund window.
        assertEquals(Money(2_501L), CompanyBuildingsEngine.demolitionCost(owned, house))
        val refunding = owned.copy(
            ruleModifiers = WorldRuleModifiers(misbuildRefundWindowSeconds = 600L),
            misbuildRefundLedger = MisbuildRefundLedger().record(MisbuildRefundLedger.Kind.BUILDING, 1L, Money(100L), 0L),
        )
        assertEquals(Money.ZERO, CompanyBuildingsEngine.demolitionCost(refunding, house))

        // Removing: an unknown building, then not enough money.
        assertEquals(
            CompanyBldgResult.Refused(CompanyBldgRefusal.UnknownPlacedBuilding(9L)),
            CompanyBuildingsEngine.removePlacedBuilding(owned, 9L),
        )
        assertEquals(
            CompanyBldgResult.Refused(CompanyBldgRefusal.InsufficientFunds(Money(2_501L), Money(100L))),
            CompanyBuildingsEngine.removePlacedBuilding(owned.copy(balance = Money(100L)), 1L),
        )
        val removed = CompanyBuildingsEngine.removePlacedBuilding(owned.copy(balance = Money(10_000L)), 1L)
        val clearing = (removed as CompanyBldgResult.Done).value
        assertEquals(Money(7_499L), clearing.world.balance)
        assertTrue(clearing.world.placedBuildings.isEmpty())
        assertEquals(listOf(1L), clearing.demolishedOwners)
        assertEquals(
            """{"amount":-2501,"breakdown":[{"amount":-2501,"item":"propertyDemolition"}],"kind":"buildingDemolition","time":0}""",
            MultiRegionJson.encode(clearing.rows.single()),
        )
    }

    @Test
    fun claimsFootprintsFillAndTrackMatchSwift() {
        val cell = CityLandCell(3, 3, CityLandUse.RESIDENTIAL, 40L, 0L)
        val d1 = BuildingSaleCityBuilding(1L, BuildingSaleBuildingKind.CITY, CityLandUse.RESIDENTIAL, BuildingSaleBuildingDensity.D1, listOf(cell.position))
        // A house just touching the 40 m square plus clearance does not claim it; one unit in does.
        val inset = (4_096L - 2_560L) / 2L
        val touching = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, CityPlanPoint(3L * 4_096L + inset - 128L - 512L, 3L * 4_096L + 2_048L))
        val reaching = touching.copy(centre = CityPlanPoint(touching.centre.x + 1L, touching.centre.y))
        assertFalse(CompanyBuildingsEngine.claims(touching, 3, 3, 2_560L))
        assertTrue(CompanyBuildingsEngine.claims(reaching, 3, 3, 2_560L))
        val world = LandValWorld(bounds = bounds, land = listOf(cell), buildings = BuildingSaleCityBuildings(listOf(d1)), placedBuildings = listOf(reaching))
        assertTrue(CompanyBuildingsEngine.isClaimedByPlacedBuilding(world, 3, 3))
        // With footprints, a D1 stands on 20 m and the house no longer reaches it; raising it to D2 (28 m) would not either.
        val footprints = world.copy(cityFootprints = true)
        assertEquals(1_280L, CompanyBuildingsEngine.cityBuildingSide(footprints, 3, 3))
        assertFalse(CompanyBuildingsEngine.isClaimedByPlacedBuilding(footprints, 3, 3))
        assertFalse(CompanyBuildingsEngine.raiseIsBlocked(footprints, cell.position))
        assertEquals(1_280L, CompanyBuildingsEngine.cityBuildingSide(footprints, 9, 9))

        // Filling: no service, a hundred residents lose 2; served, a step of the room.
        val house = BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, LandValueEngine.middle(8, 8), residents = 100L)
        val empty = CompanyBldgWorld(city = LandValWorld(bounds = bounds, placedBuildings = listOf(house)))
        assertEquals(98L, CompanyBuildingsEngine.fillPlacedBuildings(empty).placedBuildings.single().residents)
        val served = empty.copy(
            city = empty.city.copy(
                drawsDemandFromLand = true,
                stations = listOf(LandValStation(1L, house.centre)),
                townGrowth = listOf(LandValPlace(1L, 1_000L, 1L)),
            ),
        )
        val capacity = CityPlacedBuildingKind.HOUSE.capacity.residents
        assertEquals(minOf(capacity, 100L + maxOf(1L, capacity * 100L / 1_000L)), CompanyBuildingsEngine.fillPlacedBuildings(served).placedBuildings.single().residents)

        // Track: a line passing a whole clearance away is clear, one unit nearer is not.
        val far = house.maxX + 128L
        assertTrue(CompanyBuildingsEngine.placedBuildingsInTheWayOf(empty.city, listOf(CityPlanPoint(far, 0L), CityPlanPoint(far, 60_000L))).isEmpty())
        assertEquals(
            listOf(1L),
            CompanyBuildingsEngine.placedBuildingsInTheWayOf(empty.city, listOf(CityPlanPoint(far - 1L, 0L), CityPlanPoint(far - 1L, 60_000L))).map { it.id },
        )
        assertTrue(CompanyBuildingsEngine.placedBuildingsInTheWayOf(empty.city, listOf(house.centre)).isNotEmpty())
    }

    @Test
    fun goalsRatingJudgementAndJsonMatchSwift() {
        val scenario = GameGoalScenario("sandbox.test", listOf(GameGoal.DailyRiders(10L)), goldDays = 2L, silverDays = 4L, deadlineDays = 6L, insolvencyDays = 2L)
        assertEquals(GameGoalScenarioRating.GOLD, scenario.rating(2L))
        assertEquals(GameGoalScenarioRating.SILVER, scenario.rating(3L))
        assertEquals(GameGoalScenarioRating.BRONZE, scenario.rating(6L))
        assertNull(scenario.rating(7L))
        assertTrue(scenario.isValid(bounds))
        assertFalse(scenario.copy(id = "a".repeat(65)).isValid(bounds))
        assertTrue(scenario.copy(id = "e\u0301".repeat(64)).isValid(bounds))

        val world = GameGoalWorld(bounds = bounds, clock = GameTime(10L * 86_400L + 5L), balance = Money(5L))
        assertEquals(GameGoalStartResult.InvalidScenario, GoalsEngine.startScenario(world.copy(managed = false), scenario))
        val started = (GoalsEngine.startScenario(world, scenario) as GameGoalStartResult.Started).world
        assertEquals(10L, started.scenario!!.startDay)
        assertEquals(1L, GoalsEngine.scenarioDay(started))
        // Riders on day 11 met on its midnight: day 2 of the scenario, gold.
        val judged = GoalsEngine.judgeScenario(started.copy(days = listOf(GameGoalDay(11L, 10L))), 11L)
        assertEquals(GameGoalScenarioOutcome.Completed(11L, GameGoalScenarioRating.GOLD), judged.scenario!!.outcome)
        // Two midnights in the red lose it.
        var red = started.copy(balance = Money(-1L))
        red = GoalsEngine.judgeScenario(red, 10L)
        red = GoalsEngine.judgeScenario(red, 11L)
        assertEquals(GameGoalScenarioOutcome.Failed(11L, GameGoalScenarioFailure.INSOLVENCY), red.scenario!!.outcome)

        // Networks: lines sharing a station, and transfer groups, join.
        val stations = listOf(GameGoalStation(1L, CityPlanPoint(0L, 0L)), GameGoalStation(2L, CityPlanPoint(1_000L, 0L)), GameGoalStation(3L, CityPlanPoint(5_000L, 0L)))
        val net = world.copy(stations = stations, lines = listOf(listOf(1L), listOf(3L)), transferGroups = listOf(listOf(1L, 3L)))
        assertEquals(listOf(1L, 3L), GoalsEngine.connectedStations(net, listOf(CityPlanPoint(0L, 0L), CityPlanPoint(5_000L, 0L)), 100L))
        assertNull(GoalsEngine.connectedStations(net.copy(transferGroups = emptyList()), listOf(CityPlanPoint(0L, 0L), CityPlanPoint(5_000L, 0L)), 100L))

        val json = """{"achieved":[null],"scenario":{"deadlineDays":6,"goals":[{"count":10,"kind":"dailyRiders"}],"goldDays":2,"id":"sandbox.test","insolvencyDays":2,"silverDays":4},"startDay":10}"""
        assertEquals(json, MultiRegionJson.encode(started.scenario))
        assertEquals(started.scenario, GameGoalScenarioState.fromJson(MultiRegionJson.parse(json)))
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps (unmodified Swift source files)

    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun bool(): Boolean = (next() and 1uL) == 1uL
    }

    private class Digest {
        private var value: ULong = 14_695_981_039_346_656_037uL
        var count = 0
            private set

        fun add(line: String) {
            for (byte in "$line\n".encodeToByteArray()) {
                value = (value xor byte.toUByte().toULong()) * 1_099_511_628_211uL
            }
            count += 1
        }

        val result: String get() = "$count ${value.toString(16).padStart(16, '0')}"
    }

    private val uses = CityLandUse.entries
    private val kinds = CityPlacedBuildingKind.entries
    private val densities = BuildingSaleBuildingDensity.entries

    private fun opt(value: Long?): String = value?.toString() ?: "nil"

    private fun lv(v: LandValue?): String {
        if (v == null) return "nil"
        return "${v.value} ${v.base} ${v.servicePremium} ${v.accessPremium} ${v.station ?: "nil"} ${v.parkPremium} ${v.companyPremium} ${v.waterPremium} ${v.civicPremium}"
    }

    private fun genCity(rng: SplitMix64): CompanyBldgWorld {
        val cols = 10 + rng.int(7L).toInt()
        val rows = 10 + rng.int(7L).toInt()
        val width = cols * 4_096L - rng.int(2_048L)
        val height = rows * 4_096L - rng.int(2_048L)
        val managed = rng.int(5L) != 0L
        val cells = mutableListOf<CityLandCell>()
        for (r in 0 until rows) {
            for (c in 0 until cols) {
                if (rng.int(100L) >= 55L) continue
                val use = uses[rng.int(8L).toInt()]
                var residents = 0L
                var jobs = 0L
                if (use != CityLandUse.PARK) {
                    residents = rng.int(3_000L)
                    jobs = rng.int(3_000L)
                    if (residents + jobs == 0L) residents = 1L
                }
                val coverage = if (rng.int(4L) == 0L) rng.int(101L) else null
                cells.add(CityLandCell(r, c, use, residents, jobs, coverage))
            }
        }
        val buildings = mutableListOf<BuildingSaleCityBuilding>()
        for (cell in cells) {
            if (rng.int(3L) != 0L) continue
            val density = densities[rng.int(4L).toInt()]
            buildings.add(BuildingSaleCityBuilding(buildings.size + 1L, BuildingSaleBuildingKind.CITY, cell.use, density, listOf(cell.position)))
        }
        val placed = mutableListOf<BuildingSalePlacedBuilding>()
        val placedCount = rng.int(5L).toInt()
        for (i in 0 until placedCount) {
            val kind = kinds[rng.int(kinds.size.toLong()).toInt()]
            val cx = 2_048L + rng.int(width - 4_096L)
            val cy = 2_048L + rng.int(height - 4_096L)
            val capacity = kind.capacity
            val residents = if (capacity.residents > 0L) rng.int(capacity.residents + 1L) else 0L
            val jobs = if (capacity.jobs > 0L) rng.int(capacity.jobs + 1L) else 0L
            val buildingCost = Money(rng.int(50_000_000L))
            val landCost = Money(rng.int(50_000_000L))
            placed.add(BuildingSalePlacedBuilding(i + 1L, kind, CityPlanPoint(cx, cy), residents, jobs, buildingCost, landCost))
        }
        val cityFootprints = rng.bool()
        val areaBuyOut = rng.int(3L) == 0L
        val stationCount = rng.int(6L).toInt()
        val stations = mutableListOf<LandValStation>()
        for (s in 0 until stationCount) {
            val x = rng.int(width)
            val y = rng.int(height)
            val closed = rng.int(5L) == 0L
            stations.add(LandValStation(s + 1L, CityPlanPoint(x, y), closed))
        }
        var townGrowth: List<LandValPlace>? = null
        if (rng.int(4L) != 0L) {
            val places = mutableListOf<LandValPlace>()
            for (s in 0..stationCount) {
                if (rng.int(3L) == 0L) continue
                val service = if (rng.int(4L) == 0L) 0L else rng.int(1_001L)
                val reached = rng.int(6L)
                places.add(LandValPlace(s + 1L, service, reached))
            }
            townGrowth = places
        }
        val landDemand = rng.int(4L) != 0L
        val zoneUses = listOf(
            CityLandUse.RESIDENTIAL, CityLandUse.COMMERCIAL, CityLandUse.OFFICE, CityLandUse.INDUSTRIAL, CityLandUse.CIVIC, CityLandUse.LEISURE, null, null,
        )
        val zones = LinkedHashMap<CityCellPosition, CityLandUse?>()
        for (r in 0 until rows) {
            for (c in 0 until cols) {
                if (rng.int(6L) != 0L) continue
                zones[CityCellPosition(r, c)] = zoneUses[rng.int(8L).toInt()]
            }
        }
        val water = HashSet<CityCellPosition>()
        for (r in 0 until rows) {
            for (c in 0 until cols) {
                if (rng.int(8L) != 0L) continue
                water.add(CityCellPosition(r, c))
            }
        }
        val factors = HashMap<CityCellPosition, Long>()
        if (rng.bool()) {
            for (r in 0 until rows) {
                for (c in 0 until cols) {
                    if (rng.int(3L) != 0L) continue
                    factors[CityCellPosition(r, c)] = 100L + rng.int(9_901L)
                }
            }
        }
        val city = LandValWorld(
            bounds = CatalogWorldBounds(width, height),
            land = cells,
            buildings = BuildingSaleCityBuildings(buildings),
            placedBuildings = placed,
            cityFootprints = cityFootprints,
            areaBuyOut = areaBuyOut,
            drawsDemandFromLand = landDemand && managed,
            townGrowth = townGrowth,
            stations = stations,
            zones = zones,
            nearWater = { r, c -> CityCellPosition(r, c) in water },
            locationFactor = { r, c -> if (r >= 0 && c >= 0) factors[CityCellPosition(r, c)] else null },
        )
        return CompanyBldgWorld(city = city, managed = managed)
    }

    @Test
    fun landValueSweepMatchesSwiftExactly() {
        val digest = Digest()
        val rng = SplitMix64(2156_01uL)
        for (use in uses) {
            digest.add("t ${use.rawValue} ${LandValueRules.base(use)} " + uses.joinToString(",") { LandValueRules.industryTenths(use, it).toString() })
        }
        digest.add("d " + densities.joinToString(",") { LandValueRules.densityFactor(it).toString() })
        for (w in 0 until 120) {
            val world = genCity(rng).city
            val rows = world.rows
            val cols = world.columns
            digest.add("w $w $rows $cols")
            for (r in 0 until rows) {
                for (c in 0 until cols) digest.add("v $r $c " + lv(LandValueEngine.landValue(world, r, c)))
            }
            digest.add(
                "o " + lv(LandValueEngine.landValue(world, -1, 0)) + " " + lv(LandValueEngine.landValue(world, rows, 0)) + " " +
                    lv(LandValueEngine.landValue(world, 0, cols)),
            )
            val all = LandValueEngine.landValues(world)
            digest.add("all ${all.size} ${all.sumOf { it.value }}")
            val part = LandValueEngine.landValues(world, -3..2, (cols - 2)..(cols + 3))
            digest.add("part " + part.joinToString(",") { it.value.toString() })
            digest.add("far ${LandValueEngine.landValues(world, rows..(rows + 2), 0..3).size}")
            val positions = listOf(
                CityCellPosition(0, 0), CityCellPosition(-1, 2), CityCellPosition(rows - 1, cols - 1), CityCellPosition(3, cols), CityCellPosition(2, 1),
            )
            digest.add("at " + LandValueEngine.landValues(world, positions).joinToString("|") { lv(it) })
            for (building in world.placedBuildings) {
                digest.add("c ${building.id} " + lv(LandValueEngine.companyLandValue(world, building)))
                val byUse = LandValueEngine.companyCentresByUse(world, excluding = building.id)
                digest.add("u " + uses.joinToString(",") { (byUse[it]?.size ?: 0).toString() })
            }
            val civics = LandValueEngine.civics(world)
            val byUseAll = LandValueEngine.companyCentresByUse(world)
            repeat(4) {
                val x = rng.int(world.bounds.width)
                val y = rng.int(world.bounds.height)
                val p = CityPlanPoint(x, y)
                val tenths = uses.joinToString(",") { use ->
                    val t = LandValueEngine.industryTenths(p, use, byUseAll)
                    "${t.lift}/${t.drop}"
                }
                val near = LandValueEngine.isNearCivics(p, civics)
                digest.add("p ${p.x} ${p.y} $tenths ${LandValueEngine.civicPremium(p, civics)} ${near.school} ${near.hospital}")
            }
            val base = rng.int(40_000L)
            val factor = if (rng.bool()) rng.int(10_001L) else null
            val service = rng.int(50_000L)
            val access = rng.int(20_000L)
            val company = rng.int(9_000L) - 3_000L
            digest.add("loc ${LandValueRules.located(base, factor)} ${LandValueRules.value(base = base, service = service, access = access, company = company)}")
        }
        assertEquals("21721 15fe54f0cedf09a9", digest.result)
    }

    private fun rowText(row: CompanyBldgLedgerRow): String =
        "${row.kind.rawValue} ${row.day} ${row.time.seconds} ${row.amount.amount} " +
            row.breakdown.joinToString(",") { "${it.item.rawValue}=${it.amount.amount}" }

    @Test
    fun companyBuildingsSweepMatchesSwiftExactly() {
        val digest = Digest()
        val rng = SplitMix64(2156_02uL)
        for (w in 0 until 150) {
            var world = genCity(rng)
            val noCosts = rng.int(8L) == 0L
            val revenue = listOf(750L, 1_000L, 1_500L)[rng.int(3L).toInt()]
            val construction = listOf(500L, 1_000L, 1_250L, 2_000L)[rng.int(4L).toInt()]
            val maintenance = listOf(800L, 1_000L, 1_200L)[rng.int(3L).toInt()]
            val annualTaxes = rng.bool()
            val balance = Money(rng.int(2_000_000_000L) - 500_000_000L)
            val unlimited = rng.int(7L) == 0L
            val clockDays = rng.int(400L)
            val clock = GameTime(clockDays * 86_400L + rng.int(86_400L))
            var ledger = MisbuildRefundLedger()
            for (building in world.placedBuildings) {
                if (rng.int(4L) == 0L) ledger = ledger.record(MisbuildRefundLedger.Kind.BUILDING, building.id, Money(1_000L), clock.seconds)
            }
            world = world.copy(
                ruleModifiers = WorldRuleModifiers(
                    noCosts = noCosts,
                    revenueMultiplierPermille = revenue,
                    constructionCostMultiplierPermille = construction,
                    maintenanceCostMultiplierPermille = maintenance,
                    misbuildRefundWindowSeconds = 3_600L,
                ),
                annualTaxes = annualTaxes,
                balance = balance,
                unlimitedFunds = unlimited,
                clock = clock,
                misbuildRefundLedger = ledger,
            )
            val city = world.city
            digest.add("w $w")
            repeat(3) {
                val kind = kinds[rng.int(kinds.size.toLong()).toInt()]
                val cx = rng.int(city.bounds.width + 8_192L) - 4_096L
                val cy = rng.int(city.bounds.height + 8_192L) - 4_096L
                val q = CompanyBuildingsEngine.placedBuildingQuote(world, kind, CityPlanPoint(cx, cy))
                if (q != null) {
                    digest.add(
                        "q ${kind.rawValue} $cx $cy ${q.building.amount} ${q.land.amount} ${q.buyOut.amount} ${q.total.amount} " +
                            q.cleared.joinToString(",") { "${it.row}:${it.column}" },
                    )
                } else {
                    digest.add("q ${kind.rawValue} $cx $cy nil")
                }
            }
            for (building in world.placedBuildings) {
                val shares = CompanyBuildingsEngine.cityShares(city, building).joinToString(",") { "${it.cell.row}:${it.cell.column}:${it.area}" }
                val claimed = CompanyBuildingsEngine.cityCells(city, building).joinToString(",") { "${it.row}:${it.column}" }
                val terms = CompanyBuildingsEngine.landTerms(city, building)
                val upkeep = CompanyBuildingsEngine.dailyUpkeep(world, building)
                digest.add(
                    "b ${building.id} $shares | $claimed | ${terms.value} ${terms.service} ${CompanyBuildingsEngine.dailyRent(world, building).amount} " +
                        "${upkeep.upkeep.amount} ${upkeep.tax.amount} ${CompanyBuildingsEngine.demolitionCost(world, building).amount}",
                )
            }
            for (r in 0 until city.rows) {
                for (c in 0 until city.columns) {
                    val raise = CompanyBuildingsEngine.raiseIsBlocked(city, CityCellPosition(r, c))
                    digest.add(
                        "g $r $c ${CompanyBuildingsEngine.coveredArea(city, r, c)} ${CompanyBuildingsEngine.isClaimedByPlacedBuilding(city, r, c)} " +
                            "$raise ${CompanyBuildingsEngine.cityBuildingSide(city, r, c)}",
                    )
                }
            }
            val covered = CompanyBuildingsEngine.coveredAreas(city).entries.sortedBy { it.key }
                .joinToString(",") { "${it.key.row}:${it.key.column}:${it.value}" }
            digest.add("cov $covered")
            for (cell in city.land) {
                val part = rng.int(LandValWorld.CELL_AREA)
                digest.add(
                    "y ${cell.row} ${cell.column} ${CompanyBuildingsEngine.buyOutPrice(world, cell).amount} " +
                        "${CompanyBuildingsEngine.buyOutPrice(world, cell, part).amount} ${CompanyBuildingsEngine.cityBuildingSide(city, cell)}",
                )
            }
            val pointCount = 1 + rng.int(4L).toInt()
            val points = mutableListOf<CityPlanPoint>()
            repeat(pointCount) {
                val x = rng.int(city.bounds.width)
                val y = rng.int(city.bounds.height)
                points.add(CityPlanPoint(x, y))
            }
            digest.add("way " + CompanyBuildingsEngine.placedBuildingsInTheWayOf(city, points).joinToString(",") { it.id.toString() })
            digest.add("clr ${CompanyBuildingsEngine.clearingCost(world, world.placedBuildings).amount}")
            val cleared = CompanyBuildingsEngine.clear(world, world.placedBuildings)
            digest.add(
                "clear ${cleared.world.balance.amount} ${cleared.world.placedBuildings.size} ${cleared.demolishedOwners.joinToString(",")} " +
                    "${if (cleared.refreshesLandDemand) 1 else 0} " +
                    cleared.rows.joinToString(",") { "${it.kind.rawValue}@${it.day}@${it.time.seconds}=${it.amount.amount}" },
            )
            world = CompanyBuildingsEngine.fillPlacedBuildings(world)
            digest.add("fill " + world.placedBuildings.joinToString(",") { "${it.residents}/${it.jobs}" })
            val day = world.dayIndex(world.clock)
            val (settledWorld, settledRow) = CompanyBuildingsEngine.settleProperty(world, day, GameTime(day * 86_400L + 86_340L))
            world = settledWorld
            val recorded = mutableListOf<CompanyBldgLedgerRow>()
            if (settledRow != null) recorded.add(settledRow)
            digest.add("settle ${world.balance.amount} " + (settledRow?.let(::rowText) ?: "none"))
            val target = rng.int(world.placedBuildings.size + 2L)
            var demolished = emptyList<Long>()
            var refreshes = 0
            when (val result = CompanyBuildingsEngine.removePlacedBuilding(world, target)) {
                is CompanyBldgResult.Done -> {
                    world = result.value.world
                    recorded.addAll(result.value.rows)
                    demolished = result.value.demolishedOwners
                    if (result.value.refreshesLandDemand) refreshes += 1
                    digest.add("rm $target ok")
                }
                is CompanyBldgResult.Refused -> when (val reason = result.reason) {
                    is CompanyBldgRefusal.UnknownPlacedBuilding -> digest.add("rm $target unknown ${reason.id}")
                    is CompanyBldgRefusal.InsufficientFunds -> digest.add("rm $target funds ${reason.required.amount} ${reason.available.amount}")
                }
            }
            val last = recorded.lastOrNull()?.let { "${it.kind.rawValue} ${it.amount.amount}" } ?: "none"
            digest.add(
                "after ${world.balance.amount} ${world.placedBuildings.joinToString(",") { it.id.toString() }} ${demolished.joinToString(",")} " +
                    "$refreshes ${recorded.size} $last",
            )
        }
        assertEquals("41525 7612656fb362b31d", digest.result)
    }

    private fun outcomeText(outcome: GameGoalScenarioOutcome?): String = when (outcome) {
        null -> "-"
        is GameGoalScenarioOutcome.Completed -> "c${outcome.day}${outcome.rating.rawValue}"
        is GameGoalScenarioOutcome.Failed -> "f${outcome.day}${outcome.reason.rawValue}"
    }

    private val goalBounds = CatalogWorldBounds(262_144L, 262_144L)

    private fun genGoalWorld(rng: SplitMix64): GameGoalWorld {
        val managed = rng.int(6L) != 0L
        val n = 1 + rng.int(10L).toInt()
        val stations = mutableListOf<GameGoalStation>()
        for (s in 0 until n) {
            val x = rng.int(262_144L)
            val y = rng.int(262_144L)
            stations.add(GameGoalStation(s + 1L, CityPlanPoint(x, y)))
        }
        val lines = mutableListOf<List<Long>>()
        val lineCount = rng.int(5L).toInt()
        repeat(lineCount) {
            val k = rng.int(5L).toInt()
            val stops = mutableListOf<Long>()
            repeat(k) { stops.add(1L + rng.int(n.toLong())) }
            lines.add(stops)
        }
        val groups = mutableListOf<List<Long>>()
        val groupCount = rng.int(3L).toInt()
        repeat(groupCount) {
            val k = 1 + rng.int(4L).toInt()
            val ids = mutableListOf<Long>()
            repeat(k) { ids.add(1L + rng.int(n + 2L)) }
            groups.add(ids)
        }
        val clockDays = rng.int(1_500L)
        val clock = GameTime(clockDays * 86_400L + rng.int(86_400L))
        val days = mutableListOf<GameGoalDay>()
        val dayCount = rng.int(6L).toInt()
        repeat(dayCount) {
            val day = rng.int(1_500L)
            val trips = rng.int(1_000L)
            days.add(GameGoalDay(day, trips))
        }
        if (rng.bool()) {
            val trips = rng.int(1_000L)
            days.add(GameGoalDay(GameTime.floorDivide(clock.seconds, 86_400L) - 1L, trips))
        }
        val years = mutableListOf<GameGoalYear>()
        val yearCount = rng.int(4L).toInt()
        repeat(yearCount) {
            val year = rng.int(5L)
            val profit = rng.int(2_000_000L) - 1_000_000L
            years.add(GameGoalYear(year, Money(profit)))
        }
        val cells = mutableListOf<CityLandCell>()
        val cellCount = rng.int(5L).toInt()
        for (i in 0 until cellCount) {
            val residents = 1L + rng.int(1_000L)
            cells.add(CityLandCell(0, i, CityLandUse.RESIDENTIAL, residents, 0L))
        }
        val buildings = mutableListOf<BuildingSaleCityBuilding>()
        val buildingCount = rng.int(6L).toInt()
        for (i in 0 until buildingCount) {
            val density = densities[rng.int(4L).toInt()]
            buildings.add(BuildingSaleCityBuilding(i + 1L, BuildingSaleBuildingKind.CITY, CityLandUse.RESIDENTIAL, density, listOf(CityCellPosition(1, i))))
        }
        val equity = Money(rng.int(2_000_000L) - 500_000L)
        val balance = Money(rng.int(2_000_000L) - 500_000L)
        return GameGoalWorld(
            managed = managed, bounds = goalBounds, clock = clock, balance = balance, stations = stations, lines = lines,
            transferGroups = groups, days = days, years = years, land = cells, buildings = BuildingSaleCityBuildings(buildings), equity = equity,
        )
    }

    private fun pick(rng: SplitMix64, values: List<Long>, random: Long): Long {
        val index = rng.int(values.size + 1L).toInt()
        return if (index < values.size) values[index] else rng.int(random)
    }

    private fun genGoal(rng: SplitMix64): GameGoal {
        val counts = listOf(0L, 1L, 1L shl 50, (1L shl 50) + 1L, -5L)
        return when (rng.int(6L)) {
            0L -> {
                val pointCount = rng.int(18L).toInt()
                val points = mutableListOf<CityPlanPoint>()
                repeat(pointCount) {
                    val x = pick(rng, listOf(-1L, 0L, 262_143L, 262_144L), 262_144L)
                    val y = pick(rng, listOf(-1L, 0L, 262_143L, 262_144L), 262_144L)
                    points.add(CityPlanPoint(x, y))
                }
                val radius = pick(rng, listOf(0L, 1L, 1L shl 25, (1L shl 25) + 1L), 100_000L)
                GameGoal.Connect(points, radius)
            }
            1L -> GameGoal.DailyRiders(pick(rng, counts, 1_000L))
            2L -> GameGoal.Population(pick(rng, counts, 1_000L))
            3L -> GameGoal.TallBuildings(pick(rng, listOf(0L, 1L, 1L shl 20, (1L shl 20) + 1L), 100L))
            4L -> GameGoal.AnnualNetProfit(Money(pick(rng, counts, 1_000L)))
            else -> GameGoal.Equity(Money(pick(rng, counts, 1_000L)))
        }
    }

    private fun trainType(code: String): RollingStockType = RollingStockType.entries.first { it.code == code }

    private fun genScenario(rng: SplitMix64): GameGoalScenario {
        val id = when (rng.int(6L)) {
            0L -> ""
            1L -> "a".repeat(60 + rng.int(8L).toInt())
            2L -> "站".repeat(60 + rng.int(8L).toInt())
            3L -> "\uD83D\uDC4D\uD83C\uDFFD".repeat(60 + rng.int(8L).toInt())
            4L -> "e\u0301".repeat(60 + rng.int(8L).toInt())
            else -> "sandbox.s${rng.int(1_000L)}"
        }
        val goalCount = if (rng.int(5L) == 0L) rng.int(18L).toInt() else 1 + rng.int(3L).toInt()
        val goals = mutableListOf<GameGoal>()
        repeat(goalCount) { goals.add(genGoal(rng)) }
        val gold = listOf(0L, 1L, 2L, 5L)[rng.int(4L).toInt()]
        val silver = gold + listOf(-1L, 0L, 3L)[rng.int(3L).toInt()]
        var deadline = silver + listOf(-1L, 0L, 7L)[rng.int(3L).toInt()]
        if (rng.int(10L) == 0L) deadline = GameGoalScenario.MAXIMUM_DAYS + rng.int(2L)
        val insolvency = when (rng.int(4L)) {
            0L -> null
            1L -> 0L
            2L -> GameGoalScenario.MAXIMUM_DAYS + rng.int(2L)
            else -> 1L + rng.int(100L)
        }
        val codes = listOf("A", "B", "C", "L", "D")
        val trainTypes = when (rng.int(4L)) {
            0L -> null
            1L -> emptyList()
            2L -> listOf(trainType(codes[rng.int(5L).toInt()]), trainType("L"))
            else -> listOf(trainType("A"), trainType("A"))
        }
        val eventCount = if (rng.int(5L) == 0L) rng.int(18L).toInt() else rng.int(3L).toInt()
        val events = mutableListOf<GameGoalScenarioEvent>()
        repeat(eventCount) {
            val station = 1L + rng.int(12L)
            val dayOfYear = pick(rng, listOf(-1L, 0L, 364L, 365L), 365L)
            val days = pick(rng, listOf(0L, 1L, 30L, 31L), 30L)
            val boost = pick(rng, listOf(0L, 1L, 2_000L, 2_001L), 2_000L)
            val notice = pick(rng, listOf(-1L, 0L, 30L, 31L), 30L)
            val follow = rng.int(6L).toInt()
            val follows = if (follow < FestivalKind.entries.size) FestivalKind.entries[follow] else null
            events.add(GameGoalScenarioEvent(station, dayOfYear, days, boost, notice, follows))
        }
        return GameGoalScenario(id, goals, gold, silver, deadline, insolvency, trainTypes, events)
    }

    private fun genCleanScenario(rng: SplitMix64): GameGoalScenario {
        val idNumber = rng.int(1_000L)
        val goalCount = 1 + rng.int(3L).toInt()
        val goals = mutableListOf<GameGoal>()
        repeat(goalCount) {
            when (rng.int(6L)) {
                0L -> {
                    val pointCount = 2 + rng.int(3L).toInt()
                    val points = mutableListOf<CityPlanPoint>()
                    repeat(pointCount) {
                        val x = rng.int(262_144L)
                        val y = rng.int(262_144L)
                        points.add(CityPlanPoint(x, y))
                    }
                    goals.add(GameGoal.Connect(points, 1L + rng.int(100_000L)))
                }
                1L -> goals.add(GameGoal.DailyRiders(1L + rng.int(1_000L)))
                2L -> goals.add(GameGoal.Population(1L + rng.int(1_000L)))
                3L -> goals.add(GameGoal.TallBuildings(1L + rng.int(100L)))
                4L -> goals.add(GameGoal.AnnualNetProfit(Money(1L + rng.int(1_000L))))
                else -> goals.add(GameGoal.Equity(Money(1L + rng.int(1_000L))))
            }
        }
        val gold = 1L + rng.int(5L)
        val silver = gold + rng.int(5L)
        val deadline = silver + rng.int(5L)
        val insolvency = if (rng.bool()) null else 1L + rng.int(100L)
        val trainTypes = if (rng.bool()) null else listOf(trainType("A"), trainType("L"))
        val eventCount = rng.int(3L).toInt()
        val events = mutableListOf<GameGoalScenarioEvent>()
        repeat(eventCount) {
            val station = 1L + rng.int(12L)
            val dayOfYear = rng.int(365L)
            val days = 1L + rng.int(30L)
            val boost = 1L + rng.int(2_000L)
            val notice = rng.int(31L)
            val follow = rng.int(6L).toInt()
            val follows = if (follow < FestivalKind.entries.size) FestivalKind.entries[follow] else null
            events.add(GameGoalScenarioEvent(station, dayOfYear, days, boost, notice, follows))
        }
        return GameGoalScenario("sandbox.c$idNumber", goals, gold, silver, deadline, insolvency, trainTypes, events)
    }

    private fun mutate(s: GameGoalScenario, rng: SplitMix64): GameGoalScenario = when (rng.int(14L)) {
        0L -> s.copy(id = "")
        1L -> s.copy(id = "a".repeat(65))
        2L -> s.copy(id = "\uD83D\uDC4D\uD83C\uDFFD".repeat(64))
        3L -> s.copy(goals = emptyList())
        4L -> s.copy(goals = List(17) { s.goals[0] })
        5L -> s.copy(goldDays = 0L)
        6L -> s.copy(silverDays = s.goldDays - 1L)
        7L -> s.copy(deadlineDays = GameGoalScenario.MAXIMUM_DAYS + 1L)
        8L -> s.copy(insolvencyDays = 0L)
        9L -> s.copy(trainTypes = emptyList())
        10L -> s.copy(events = s.events + GameGoalScenarioEvent(1L, 365L, 1L, 1L, 0L))
        11L -> s.copy(goals = s.goals + GameGoal.Connect(listOf(CityPlanPoint(1L, 1L)), 5L))
        12L -> s.copy(goals = s.goals + GameGoal.DailyRiders((1L shl 50) + 1L))
        else -> s
    }

    private fun randomOutcome(rng: SplitMix64, days: Long, offset: Long): GameGoalScenarioOutcome? = when (rng.int(3L)) {
        0L -> null
        1L -> {
            val day = rng.int(days) - offset
            GameGoalScenarioOutcome.Completed(day, GameGoalScenarioRating.entries[rng.int(3L).toInt()])
        }
        else -> {
            val day = rng.int(days) - offset
            GameGoalScenarioOutcome.Failed(day, if (rng.bool()) GameGoalScenarioFailure.DEADLINE else GameGoalScenarioFailure.INSOLVENCY)
        }
    }

    @Test
    fun goalsSweepMatchesSwiftExactly() {
        val digest = Digest()
        val rng = SplitMix64(2156_03uL)
        digest.add("max ${GameGoalScenario.MAXIMUM_DAYS} ${GoalsEngine.firstDay(1L)} ${GoalsEngine.firstDay(4L)}")
        for (w in 0 until 400) {
            var world = genGoalWorld(rng)
            if (rng.bool()) {
                val start = rng.int(1_500L)
                world = world.copy(scenario = GameGoalScenarioState(GameGoalScenario("s", listOf(GameGoal.Population(1L)), 1L, 1L, 1L), start))
            }
            val m = 1 + rng.int(4L).toInt()
            val points = mutableListOf<CityPlanPoint>()
            repeat(m) {
                val x = rng.int(262_144L)
                val y = rng.int(262_144L)
                points.add(CityPlanPoint(x, y))
            }
            val radius = 1L + rng.int(200_000L)
            val connected = GoalsEngine.connectedStations(world, points, radius)
            val riders = rng.int(1_200L)
            val population = rng.int(4_000L)
            val tall = rng.int(6L)
            val profit = rng.int(1_500_000L)
            val equity = rng.int(2_000_000L)
            val goals = listOf(
                GameGoal.Connect(points, radius), GameGoal.DailyRiders(riders), GameGoal.Population(population), GameGoal.TallBuildings(tall),
                GameGoal.AnnualNetProfit(Money(profit)), GameGoal.Equity(Money(equity)),
            )
            val met = goals.joinToString("") { if (GoalsEngine.isMet(world, it)) "1" else "0" }
            val connectedText = connected?.joinToString(",") ?: "nil"
            digest.add(
                "a $w $connectedText $met ${GoalsEngine.lastDayTrips(world)} ${GoalsEngine.totalResidents(world)} ${GoalsEngine.tallBuildingCount(world)} " +
                    "${opt(GoalsEngine.scenarioDay(world))} ${GoalsEngine.goalYears(world).joinToString(",") { it.year.toString() }}",
            )
        }
        for (w in 0 until 250) {
            var world = genGoalWorld(rng)
            val goalCount = 1 + rng.int(4L).toInt()
            val goals = mutableListOf<GameGoal>()
            repeat(goalCount) {
                goals.add(
                    when (rng.int(5L)) {
                        0L -> GameGoal.DailyRiders(1L + rng.int(900L))
                        1L -> GameGoal.Population(1L + rng.int(3_000L))
                        2L -> GameGoal.Equity(Money(1L + rng.int(1_500_000L)))
                        3L -> GameGoal.AnnualNetProfit(Money(1L + rng.int(900_000L)))
                        else -> GameGoal.TallBuildings(1L + rng.int(4L))
                    },
                )
            }
            val gold = rng.int(12L)
            val silver = gold + rng.int(10L)
            val deadline = silver + rng.int(10L)
            val insolvency = if (rng.bool()) 1L + rng.int(5L) else null
            val scenario = GameGoalScenario("judge.$w", goals, gold, silver, deadline, insolvency)
            when (val started = GoalsEngine.startScenario(world, scenario)) {
                GameGoalStartResult.InvalidScenario -> {
                    digest.add("start $w invalid")
                    continue
                }
                is GameGoalStartResult.Started -> world = started.world
            }
            val start = world.scenario!!.startDay
            digest.add("start $w $start")
            for (day in (start - 1)..(start + 30)) {
                val balance = Money(if (rng.int(3L) == 0L) -1L - rng.int(1_000L) else rng.int(1_000_000L))
                val trips = rng.int(1_000L)
                world = world.copy(balance = balance, days = world.days + GameGoalDay(day, trips))
                world = world.copy(equity = Money(rng.int(2_000_000L)))
                if (rng.int(4L) == 0L) {
                    val residents = 1L + rng.int(800L)
                    world = world.copy(land = world.land + CityLandCell(5, world.land.size, CityLandUse.RESIDENTIAL, residents, 0L))
                }
                if (rng.int(6L) == 0L) {
                    val year = rng.int(5L)
                    val profit = rng.int(1_000_000L)
                    world = world.copy(years = world.years + GameGoalYear(year, Money(profit)))
                }
                world = GoalsEngine.judgeScenario(world, day)
                world = world.copy(clock = GameTime((day + 1L) * 86_400L + 60L))
                val state = world.scenario!!
                digest.add(
                    "j $day " + state.achieved.joinToString(",") { opt(it) } + " ${state.insolventDays} ${outcomeText(state.outcome)} " +
                        (GoalsEngine.scenarioProblem(world) ?: "ok"),
                )
            }
        }
        for (w in 0 until 400) {
            val world = genGoalWorld(rng)
            val scenario = if (rng.int(3L) == 0L) genScenario(rng) else genCleanScenario(rng)
            val today = world.dayIndex(world.clock)
            val startHigh = rng.int(today + 2L)
            val startLow = rng.int(2L)
            val startDay = startHigh - startLow
            val achieved = MutableList<Long?>(scenario.goals.size) { null }
            if (rng.int(8L) == 0L) achieved.add(null)
            for (index in achieved.indices) {
                if (rng.bool()) achieved[index] = startDay + rng.int(maxOf(1L, today - startDay + 1L))
            }
            val insolventDays = if (rng.int(6L) == 0L) -1L else rng.int(40L)
            var state = GameGoalScenarioState(scenario, startDay, achieved, insolventDays, null)
            val outcome = when (rng.int(4L)) {
                0L -> null
                1L -> {
                    val lastMet = achieved.filterNotNull().maxOrNull() ?: startDay
                    val day = lastMet + rng.int(2L)
                    val rating = if (rng.int(4L) == 0L) {
                        GameGoalScenarioRating.entries[rng.int(3L).toInt()]
                    } else {
                        scenario.rating(state.elapsedDays(day)) ?: GameGoalScenarioRating.BRONZE
                    }
                    GameGoalScenarioOutcome.Completed(day, rating)
                }
                2L -> {
                    val day = startDay + rng.int(maxOf(1L, today - startDay + 2L))
                    GameGoalScenarioOutcome.Failed(day, if (rng.bool()) GameGoalScenarioFailure.DEADLINE else GameGoalScenarioFailure.INSOLVENCY)
                }
                else -> {
                    val day = rng.int(1_700L) - 50L
                    GameGoalScenarioOutcome.Failed(day, if (rng.bool()) GameGoalScenarioFailure.DEADLINE else GameGoalScenarioFailure.INSOLVENCY)
                }
            }
            state = state.copy(outcome = outcome)
            digest.add("p $w ${GoalsEngine.scenarioProblem(world.copy(scenario = state)) ?: "ok"}")
            when (val started = GoalsEngine.startScenario(world.copy(scenario = null), scenario)) {
                GameGoalStartResult.InvalidScenario -> digest.add("s invalid")
                is GameGoalStartResult.Started -> digest.add("s ok ${started.world.scenario!!.startDay}")
            }
        }
        for (w in 0 until 3_000) {
            val scenario = if (w % 2 == 0) genScenario(rng) else mutate(genCleanScenario(rng), rng)
            digest.add("v $w ${scenario.isValid(goalBounds)}")
            if (w % 10 == 0) {
                val startDay = rng.int(100L)
                val achieved = MutableList<Long?>(scenario.goals.size) { null }
                for (index in achieved.indices) {
                    if (rng.bool()) achieved[index] = rng.int(100L)
                }
                val insolventDays = if (rng.int(3L) == 0L) rng.int(5L) else 0L
                val outcome = randomOutcome(rng, 100L, 0L)
                val state = GameGoalScenarioState(scenario, startDay, achieved, insolventDays, outcome)
                val text = MultiRegionJson.encode(state)
                val back = GameGoalScenarioState.fromJson(MultiRegionJson.parse(text))
                digest.add("json $text ${MultiRegionJson.encode(back) == text}")
            }
        }
        for ((index, case) in jsonCases.withIndex()) {
            val (kind, text) = case
            val result = try {
                val json = MultiRegionJson.parse(text)
                "ok " + when (kind) {
                    "goal" -> MultiRegionJson.encode(GameGoal.fromJson(json))
                    "outcome" -> MultiRegionJson.encode(GameGoalScenarioOutcome.fromJson(json))
                    "scenario" -> MultiRegionJson.encode(GameGoalScenario.fromJson(json))
                    else -> MultiRegionJson.encode(GameGoalScenarioState.fromJson(json))
                }
            } catch (_: Exception) {
                "err"
            }
            digest.add("case $index $result")
        }
        assertEquals("10833 27f9d8358bc704a1", digest.result)
    }

    private val jsonCases: List<Pair<String, String>> = listOf(
        "goal" to """{"kind":"connect","points":[{"x":1,"y":2},{"x":3,"y":4}],"radius":5}""",
        "goal" to """{"kind":"dailyRiders","count":10}""",
        "goal" to """{"kind":"population","count":7,"extra":true}""",
        "goal" to """{"kind":"tallBuildings","count":-1}""",
        "goal" to """{"kind":"annualNetProfit","amount":12}""",
        "goal" to """{"kind":"equity","amount":100}""",
        "goal" to """{"kind":"bogus","count":1}""",
        "goal" to """{"kind":"population"}""",
        "goal" to """{"kind":"equity","count":3}""",
        "goal" to """{"kind":"connect","points":[{"x":536870913,"y":0}],"radius":5}""",
        "goal" to """{"kind":"connect","points":[{"x":-536870912,"y":536870912}],"radius":5}""",
        "goal" to """{"count":3}""",
        "outcome" to """{"day":3,"rating":"gold"}""",
        "outcome" to """{"day":3,"failure":"deadline"}""",
        "outcome" to """{"day":3,"rating":"gold","failure":"deadline"}""",
        "outcome" to """{"day":3,"rating":null,"failure":"insolvency"}""",
        "outcome" to """{"day":3,"rating":"gold","failure":null}""",
        "outcome" to """{"day":3}""",
        "outcome" to """{"day":3,"rating":"platinum"}""",
        "outcome" to """{"rating":"gold"}""",
        "scenario" to """{"id":"a","goals":[{"kind":"population","count":5}],"goldDays":1,"silverDays":2,"deadlineDays":3}""",
        "scenario" to """{"id":"a/b","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"insolvencyDays":null,"trainTypes":null,"events":null}""",
        "scenario" to """{"id":"x","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"events":[]}""",
        "scenario" to
            """{"id":"x","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"insolvencyDays":4,"trainTypes":["A","B"],""" +
            """"events":[{"station":2,"dayOfYear":10,"days":3,"boost":500,"notice":7},""" +
            """{"station":3,"dayOfYear":0,"days":1,"boost":1,"notice":0,"follows":"midAutumn"}]}""",
        "scenario" to
            """{"id":"x","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"events":[{"station":2,"dayOfYear":10,"days":3,"boost":500,"notice":7,"follows":"bogus"}]}""",
        "scenario" to
            """{"id":"x","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"events":[{"station":2,"dayOfYear":10,"days":3,"boost":500,"notice":7,"follows":null}]}""",
        "scenario" to """{"id":"x","goals":[],"silverDays":2,"deadlineDays":3}""",
        "scenario" to """{"id":"x","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3,"events":[{"station":2,"days":3,"boost":500,"notice":7}]}""",
        "state" to
            """{"scenario":{"id":"a","goals":[{"kind":"population","count":5},{"kind":"dailyRiders","count":1}],"goldDays":1,"silverDays":2,"deadlineDays":3},""" +
            """"startDay":4,"achieved":[null,5]}""",
        "state" to """{"scenario":{"id":"a","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3},"startDay":4,"achieved":[],"insolventDays":null}""",
        "state" to
            """{"scenario":{"id":"a","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3},"startDay":4,"achieved":[],"insolventDays":0,"outcome":null}""",
        "state" to
            """{"scenario":{"id":"a","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3},"startDay":4,"achieved":[7],"insolventDays":2,""" +
            """"outcome":{"day":6,"failure":"insolvency"}}""",
        "state" to """{"scenario":{"id":"a","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3},"achieved":[]}""",
        "state" to """{"scenario":{"id":"a","goals":[],"goldDays":1,"silverDays":2,"deadlineDays":3},"startDay":4,"achieved":["x"]}""",
    )

    // endregion
}
