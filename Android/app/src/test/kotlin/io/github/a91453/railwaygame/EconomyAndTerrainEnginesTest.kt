package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2182: 1:1 Android ports completing `City/` (18/18) and `Economy/` (17/17).
 *
 * - `City/Terrain.swift` -> [TerrainEngine] (reusing decision 2144's [LandBlockTerrain] / [LandBlockTerrainRun])
 * - `Economy/Fares.swift` -> [EconomyMode], [FareBand], [FareRules]
 * - `Economy/Accounts.swift` -> [CompanyAccounts], [DayAccount], [LedgerEntry], [LedgerItem], [FinancePeriod], [FinanceSummary], [HourlyAccrual], [CrowdingMetrics], [DepotHours]
 * - `Economy/Operations.swift` -> [OperationsEngine]
 * - `Economy/Requests.swift` -> [RequestsEngine] (bridging decision 2164's [CityRequestsEngine] with [GameError] and [CompanyAccounts])
 *
 * 1. All five Swift source files are SHA-256 locked (comments and whitespace stripped), and
 *    constants, enum cases and lookup tables are verified directly against Swift source;
 * 2. Hand-worked unit tests for every module, edge case, JSON rule and arithmetic bound;
 * 3. Four Swift 6.4.4 golden sweeps (35,343 lines total) produced from unmodified `Sources/GameCore/`
 *    and matched line-for-line by count and SHA-256.
 */
class EconomyAndTerrainEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun refused(block: () -> Unit) {
        assertThrows(MultiRegionDecodingException::class.java) { block() }
    }

    private fun overflows(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done<T>).value

    private fun GameErrorOutcome<*>.error(): GameError = (this as GameErrorOutcome.Refused).error

    // region 1. Source locks, enums and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "City/Terrain.swift" to "88e379061593804a539492a5a8a60144abb8d6f7124c7c7bfd5341df65b1c7a9",
            "Economy/Accounts.swift" to "fefce3b4cfd61f0381c3b7b146b31232019d45f83ca9d544dcebab48a258061c",
            "Economy/Fares.swift" to "437fafeb362e221a0dcfdb8db0fa6821dab3c2267f6c1576d76adc0f038235ae",
            "Economy/Operations.swift" to "cb9cd1398e2583c721c4d0803d5fbeac3745ee789d58d3d30a72e836c4c3fb1d",
            "Economy/Requests.swift" to "5dc878efb1ffab1b3876fdff500ac3aabfd06dd374efce10bc6bed2c5fe60bdd",
        )
        for ((path, expected) in locks) {
            assertEquals("$path changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare(swift(path))))
        }
    }

    @Test
    fun constantsEnumsAndTablesMatchSwift() {
        val fares = swift("Economy/Fares.swift")
        val accounts = swift("Economy/Accounts.swift")
        val operations = swift("Economy/Operations.swift")
        val requests = swift("Economy/Requests.swift")
        val lineAcq = swift("Railway/LineAcquisition.swift")
        val depot = swift("Railway/Depot.swift")
        val trainType = swift("Railway/TrainType.swift")

        fun cases(block: String): List<String> =
            Regex("""^\s*case\s+(.+)$""", RegexOption.MULTILINE).findAll(block)
                .flatMap { match -> match.groupValues[1].split(",").map { it.trim() } }
                .filter { it.isNotEmpty() }
                .toList()

        assertEquals(
            cases(fares.substringAfter("public enum EconomyMode: String").substringBefore("}")),
            EconomyMode.entries.map { it.rawValue },
        )
        assertEquals(
            cases(accounts.substringAfter("public enum LedgerItem: String").substringBefore("\n}\n")),
            LedgerItem.entries.map { it.rawValue },
        )
        assertEquals(42, LedgerItem.entries.size)
        assertEquals(
            cases(accounts.substringAfter("public enum Kind: String").substringBefore("\n    }\n")),
            LedgerEntry.Kind.entries.map { it.rawValue },
        )
        assertEquals(28, LedgerEntry.Kind.entries.size)
        assertEquals(
            cases(accounts.substringAfter("public enum FinancePeriod: String").substringBefore("public func index")),
            FinancePeriod.entries.map { it.rawValue },
        )
        assertEquals(
            cases(requests.substringAfter("public enum CityRequestKind: String").substringBefore("\n}\n")),
            CityRequestKind.entries.map { it.rawValue },
        )

        // Fare constants and entire 95-entry demand table parsed directly from Fares.swift.
        assertTrue(fares.contains("public static let standardFare: Money = 1_500"))
        assertEquals(1_500L, FareRules.STANDARD_FARE.amount)
        assertTrue(fares.contains("public static let maximumBands = ${FareRules.MAXIMUM_BANDS}"))
        assertTrue(fares.contains("public static let maximumFare: Money = 3_000_000_000"))
        assertEquals(3_000_000_000L, FareRules.MAXIMUM_FARE.amount)
        assertTrue(fares.contains("public static let maximumMeters: Int64 = 10_000_000"))
        assertEquals(10_000_000L, FareRules.MAXIMUM_METERS)
        assertTrue(fares.contains("static let standardMinimum: Money = 1_500"))
        assertEquals(1_500L, FareRules.STANDARD_MINIMUM.amount)
        assertTrue(fares.contains("public static let demandBaseline: Money = ${FareRules.DEMAND_BASELINE.amount}"))
        val swiftDemandTable = Regex("""\d+""").findAll(
            fares.substringAfter("static let demandTable: [Int64] = [").substringBefore("]"),
        ).map { it.value.toLong() }.toList()
        assertEquals(95, swiftDemandTable.size)
        assertEquals(swiftDemandTable, FareRules.DEMAND_TABLE)

        // Account constants.
        assertTrue(accounts.contains("public static let crowdedWaiting: Int64 = 1_500"))
        assertEquals(1_500L, CrowdingMetrics.CROWDED_WAITING)
        assertTrue(accounts.contains("public static let loanStep: Money = 30_000_000"))
        assertEquals(30_000_000L, CompanyAccounts.LOAN_STEP.amount)
        assertTrue(accounts.contains("public static let maximumLoan: Money = 1_500_000_000"))
        assertEquals(1_500_000_000L, CompanyAccounts.MAXIMUM_LOAN.amount)
        assertTrue(accounts.contains("public static let interestBasisPoints: Int64 = ${CompanyAccounts.INTEREST_BASIS_POINTS}"))
        assertTrue(accounts.contains("public static let interestYearDays: Int64 = ${CompanyAccounts.INTEREST_YEAR_DAYS}"))
        assertTrue(accounts.contains("public static let taxFreeProfit: Money = 30_000_000"))
        assertEquals(30_000_000L, CompanyAccounts.TAX_FREE_PROFIT.amount)
        assertTrue(accounts.contains("public static let taxPercent: Int64 = ${CompanyAccounts.TAX_PERCENT}"))
        assertTrue(accounts.contains("public static let keptEntries = ${CompanyAccounts.KEPT_ENTRIES}"))
        assertTrue(accounts.contains("public static let keptDays = ${CompanyAccounts.KEPT_DAYS}"))

        // Operations & linked constants.
        assertTrue(operations.contains("public static let pricingBalance = Money(1 << 60)"))
        assertEquals(1L shl 60, OperationsEngine.PRICING_BALANCE.amount)
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50"))
        assertEquals(1L shl 50, OperationsEngine.MAXIMUM_ACCRUED)
        assertTrue(operations.contains("static let maximumHourly: Int64 = 1 << 40"))
        assertEquals(1L shl 40, OperationsEngine.MAXIMUM_HOURLY)
        assertTrue(operations.contains("static let maximumDepartures: Int64 = 1 << 30"))
        assertEquals(1L shl 30, OperationsEngine.MAXIMUM_DEPARTURES)
        assertTrue(operations.contains("static let maximumBalance: Int64 = 1 << 62"))
        assertEquals(1L shl 62, OperationsEngine.MAXIMUM_BALANCE)
        assertTrue(lineAcq.contains("public static let stateTrackAccessPermille: Int64 = ${OperationsEngine.STATE_TRACK_ACCESS_PERMILLE}"))
        assertTrue(lineAcq.contains("public static let stateTrackCentsPerKilometre: Int64 = ${OperationsEngine.STATE_TRACK_CENTS_PER_KILOMETRE}"))
        assertTrue(depot.contains("public static let depotSidingDailyFee = Money(120_000)"))
        assertEquals(120_000L, OperationsEngine.DEPOT_SIDING_DAILY_FEE.amount)
        assertTrue(trainType.contains("public static let standardFareClass: Int64 = 1_000"))
        assertEquals(1_000L, OperationsEngine.STANDARD_FARE_CLASS)
    }

    // endregion

    // region 2. Terrain hand-worked tests

    @Test
    fun terrainRunsNearWaterAndBuildingFootprintsWork() {
        val cells = listOf(
            LandBlockPosition(2L, 5L),
            LandBlockPosition(1L, 3L),
            LandBlockPosition(2L, 4L),
            LandBlockPosition(1L, 1L),
            LandBlockPosition(1L, 3L),
        )
        val terrain = TerrainEngine.create(cells)
        assertEquals(
            listOf(LandBlockTerrainRun(1L, 1L, 1L), LandBlockTerrainRun(1L, 3L, 1L), LandBlockTerrainRun(2L, 4L, 2L)),
            terrain.water,
        )
        assertEquals(4L, TerrainEngine.waterCellCount(terrain))
        assertEquals(0L, TerrainEngine.steepCellCount(terrain))
        assertTrue(TerrainEngine.hasWater(terrain, 1L..2L, 3L..4L))
        assertFalse(TerrainEngine.hasWater(terrain, 0L..0L, 0L..10L))

        // Exact 160 m water reach: 2 cells orthogonal (128 m) and (2, 1) (sqrt(5)*64 = 143.1 m) are within 160 m;
        // (2, 2) (sqrt(8)*64 = 181.0 m) and (3, 0) (192 m) are outside.
        val pond = TerrainEngine.create(listOf(LandBlockPosition(5L, 5L)))
        assertTrue(TerrainEngine.isNearWater(pond, 5L, 5L))
        assertTrue(TerrainEngine.isNearWater(pond, 7L, 5L))
        assertTrue(TerrainEngine.isNearWater(pond, 7L, 6L))
        assertFalse(TerrainEngine.isNearWater(pond, 7L, 7L))
        assertFalse(TerrainEngine.isNearWater(pond, 8L, 5L))

        // Building straddling shore (row 4 water, row 5 dry) and steep detection.
        val shore = TerrainEngine.create(
            water = (0L..31L).map { LandBlockPosition(4L, it) },
            steep = listOf(LandBlockPosition(6L, 6L)),
        )
        val wharf = PlacedBldg(1L, CityPlacedBuildingKind.WHARF, CatalogPlanPoint(14_336L, 20_480L))
        assertTrue(TerrainEngine.straddlesShore(shore, wharf))
        assertEquals(LandBlockPosition(4L, 3L), TerrainEngine.waterUnder(shore, wharf))
        assertNull(TerrainEngine.steepUnder(shore, wharf))

        val steepHouse = PlacedBldg(2L, CityPlacedBuildingKind.HOUSE, CatalogPlanPoint(6L * 4_096L + 2_048L, 6L * 4_096L + 2_048L))
        assertEquals(LandBlockPosition(6L, 6L), TerrainEngine.steepUnder(shore, steepHouse))
        assertFalse(TerrainEngine.straddlesShore(shore, steepHouse))
    }

    @Test
    fun terrainCommandsValidationAndJsonRefuseBadInput() {
        val small = CatalogWorldBounds(32L * 4_096L, 24L * 4_096L)
        val withLand = TerrainWorld(
            bounds = small,
            land = CityLand.of(listOf(LandBlockCell(5L, 5L, LandBlockUse.RESIDENTIAL, 100L, 0L))),
        )
        assertEquals(GameError.InvalidTerrain, TerrainEngine.setWater(withLand, listOf(LandBlockPosition(5L, 5L))).error())
        assertEquals(GameError.InvalidTerrain, TerrainEngine.setWater(withLand, listOf(LandBlockPosition(24L, 0L))).error())
        assertEquals(
            GameError.InvalidTerrain,
            TerrainEngine.setWater(withLand, listOf(LandBlockPosition(1L, 1L), LandBlockPosition(1L, 1L))).error(),
        )
        // Land may stand on steep slopes, but steep cannot lie on water.
        val steepOnLand = TerrainEngine.setSteep(withLand, listOf(LandBlockPosition(5L, 5L))).done()
        assertTrue(steepOnLand.terrain.isSteep(5L, 5L))
        assertEquals(GameError.InvalidTerrain, TerrainEngine.setWater(steepOnLand, listOf(LandBlockPosition(5L, 5L))).error())
        // On-demand worlds refuse setWater/setSteep.
        val onDemand = TerrainWorld(bounds = small, landBlocks = emptyList())
        assertEquals(GameError.InvalidTerrain, TerrainEngine.setWater(onDemand, emptyList()).error())
        assertEquals(GameError.InvalidTerrain, TerrainEngine.setSteep(onDemand, emptyList()).error())

        // JSON checks: empty omits both keys; touching or out-of-order runs refused.
        assertEquals("{}", MultiRegionJson.encode(TerrainEngine.toJson(LandBlockTerrain())))
        assertEquals(LandBlockTerrain(), TerrainEngine.fromJson(MultiRegionJson.parse("""{"water":null,"steep":null}""")))
        refused { TerrainEngine.fromJson(MultiRegionJson.parse("""{"water":[{"row":0,"column":0,"count":2},{"row":0,"column":2,"count":1}]}""")) }
        refused { TerrainEngine.fromJson(MultiRegionJson.parse("""{"water":[{"row":0,"column":0,"count":0}]}""")) }
        refused { TerrainEngine.fromJson(MultiRegionJson.parse("""{"water":[{"row":0,"column":9223372036854775807,"count":1}]}""")) }
    }

    // endregion

    // region 2. Fares hand-worked tests

    @Test
    fun faresRulesBandsDemandAndJsonMatchSwift() {
        assertEquals(FareRules.STANDARD_BANDS, FareRules.standardBands(FareRules.STANDARD_FARE))
        assertEquals(List(5) { Money(100L) }, FareRules.standardBands(Money(1L)).map { it.fare })
        assertThrows(IllegalArgumentException::class.java) { FareRules.standardBands(Money.ZERO) }
        assertThrows(IllegalArgumentException::class.java) { FareRules.standardBands(FareRules.MAXIMUM_FARE + Money(1L)) }
        assertThrows(IllegalArgumentException::class.java) { FareRules.demandFactor(Money(100L), baseline = Money.ZERO) }

        assertEquals(1_000L, FareRules.demandFactor(Money.ZERO))
        assertEquals(1_000L, FareRules.demandFactor(Money(-50L)))
        assertEquals(1_000L, FareRules.demandFactor(FareRules.DEMAND_BASELINE))
        assertEquals(10L, FareRules.demandFactor(Money(100_000L)))
        assertEquals(FareRules.STANDARD_MINIMUM, FareRules.charged(Money.ZERO))
        assertEquals(Money(1L), FareRules.charged(Money(1L)))

        // Explicit null for toMeters is rejected; omitted is open-ended.
        val open = FareBand.fromJson(MultiRegionJson.parse("""{"fromMeters":0,"fare":500}"""))
        assertNull(open.toMeters)
        refused { FareBand.fromJson(MultiRegionJson.parse("""{"fromMeters":0,"toMeters":null,"fare":500}""")) }
        // Scale = 3 converts legacy dollar cents.
        val scaled = FareRules.fromJson(MultiRegionJson.parse("""{"mode":"flat","fare":500}"""), scale = 3L)
        assertEquals(FareRules.Flat(Money(1_500L)), scaled)
        refused { FareRules.fromJson(MultiRegionJson.parse("""{"mode":"flat","fare":1000000001}"""), scale = 3L) }
    }

    // endregion

    // region 2. Accounts hand-worked tests

    @Test
    fun accountsReportRetentionPristineAndNullSemanticsMatchSwift() {
        val pristine = CompanyAccounts()
        assertTrue(pristine.isPristine)
        // Mirrors Swift: isPristine does not inspect depotHours.
        assertTrue(pristine.copy(depotHours = listOf(DepotHours(1L, 500L))).isPristine)
        assertFalse(pristine.copy(mode = EconomyMode.MANAGEMENT).isPristine)

        // Retention: 50 entries and 732 days.
        var acc = CompanyAccounts(mode = EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO)
        for (d in 0L..750L) {
            val e = LedgerEntry(
                kind = LedgerEntry.Kind.DAILY_INTEREST,
                time = GameTime(d * GameTime.SECONDS_PER_DAY),
                amount = Money(-100L),
                breakdown = listOf(LedgerLine(LedgerItem.LOAN_INTEREST, Money(-100L))),
            )
            acc = acc.recording(e, day = d).addingTrips(10L, day = d)
        }
        assertEquals(CompanyAccounts.KEPT_ENTRIES, acc.entries.size)
        assertEquals(CompanyAccounts.KEPT_DAYS, acc.days.size)
        assertEquals(19L, acc.days.first().day)
        assertEquals(750L, acc.days.last().day)

        // Cash flows vs profit on FinanceSummary.
        val summary = FinanceSummary(
            index = 0L,
            fareRevenue = Money(10_000L),
            operatingCost = Money(2_000L),
            maintenanceCost = Money(1_000L),
            energyCost = Money(500L),
            staffCost = Money(500L),
            interestCost = Money(200L),
            depreciationCost = Money(300L),
            writeOffCost = Money(100L),
            capitalSpending = Money(4_000L),
            loanBorrowed = Money(5_000L),
            loanRepaid = Money(1_000L),
            propertyRevenue = Money(800L),
            propertyCost = Money(300L),
            saleProceeds = Money(1_200L),
            saleBookValue = Money(900L),
            taxCost = Money(400L),
            freightRevenue = Money(600L),
        )
        assertEquals(Money(4_000L), summary.totalCost)
        assertEquals(Money(7_100L), summary.operatingProfit)
        assertEquals(Money(300L), summary.realizedGain)
        assertEquals(Money(6_800L), summary.profitBeforeTax)
        assertEquals(Money(6_400L), summary.netProfit)
        assertEquals(Money(6_500L), summary.operatingCashFlow)
        assertEquals(Money(-2_800L), summary.investingCashFlow)
        assertEquals(Money(4_000L), summary.financingCashFlow)
        assertEquals(Money(7_700L), summary.netCashFlow)
        assertEquals(summary, FinanceSummary.fromAssetsFinanceSummary(summary.toAssetsFinanceSummary()))

        overflows { CompanyAccounts.floorDivide(Long.MIN_VALUE, -1L) }
        overflows { CompanyAccounts.floorDivide(1L, 0L) }
    }

    // endregion

    // region 2. Operations and Requests hand-worked tests

    @Test
    fun operationsLoansPricingDepotAndRequestsBridgeWork() {
        val baseWorld = OperationsWorld(
            economy = GameEconomy(Money(100_000_000L)),
            accounts = CompanyAccounts(),
            clock = GameTime(30L * GameTime.SECONDS_PER_DAY),
        )
        assertEquals(GameError.LoanNeedsManagement, OperationsEngine.borrow(baseWorld, CompanyAccounts.LOAN_STEP).error())
        val managed = OperationsEngine.setEconomyMode(baseWorld, EconomyMode.MANAGEMENT)
        val borrowed = OperationsEngine.borrow(managed, CompanyAccounts.LOAN_STEP).done()
        assertEquals(CompanyAccounts.LOAN_STEP, borrowed.accounts.loan)
        assertEquals(Money(130_000_000L), borrowed.economy.balance)
        assertEquals(CompanyAccounts.LOAN_STEP, borrowed.accounts.capitalDays.single().borrowed)

        // Repaying in free mode reduces loan and balance without writing a CapitalDay.
        val backFree = OperationsEngine.setEconomyMode(borrowed, EconomyMode.FREE)
        val repaidFree = OperationsEngine.repayLoan(backFree, CompanyAccounts.LOAN_STEP).done()
        assertEquals(Money.ZERO, repaidFree.accounts.loan)
        assertEquals(Money.ZERO, repaidFree.accounts.capitalDays.single().repaid)

        // RequestsEngine maps outcomes to GameErrorOutcome and writes monthlySubsidy to CompanyAccounts.
        val reqOff = RequestsWorld()
        assertEquals(GameError.CityRequestsNotEnabled, RequestsEngine.acceptRequest(reqOff, 1L).error())
        assertEquals(GameError.CityRequestsNotEnabled, RequestsEngine.declineRequest(reqOff, 1L).error())
        val withBestDay = reqOff.copy(
            accounts = CompanyAccounts(
                mode = EconomyMode.MANAGEMENT,
                openedAt = GameTime.ZERO,
                days = listOf(DayAccount(day = 0L, fareTrips = 1_000L)),
            ),
            clock = GameTime(30L * GameTime.SECONDS_PER_DAY + 3_600L),
        )
        val drawn = RequestsEngine.setCityRequests(withBestDay, seed = 42u)
        assertEquals(1_000L, drawn.requests?.bestDayTrips)
        val offer = drawn.requests?.offers?.firstOrNull { it.kind == CityRequestKind.NETWORK_RIDERS }
        assertNotNull(offer)
        val accepted = RequestsEngine.acceptRequest(drawn, offer!!.id).done()
        val withBigDay = accepted.copy(
            accounts = accepted.accounts.copy(
                days = accepted.accounts.days + DayAccount(day = 30L, fareTrips = 2_000L),
            ),
        )
        val midnight = RequestsEngine.judgeCityRequests(
            withBigDay,
            endingWith = 30L,
            time = GameTime(31L * GameTime.SECONDS_PER_DAY - 60L),
        )
        val entry = midnight.entry
        assertNotNull(entry)
        assertEquals(LedgerEntry.Kind.MONTHLY_SUBSIDY, entry!!.kind)
        assertEquals(LedgerItem.SUBSIDY, entry.breakdown.single().item)
        assertTrue(OperationsEngine.isWellFormed(entry))
        assertEquals(entry, midnight.world.accounts.entries.last())
        assertEquals(entry.amount, midnight.world.accounts.days.first { it.day == 30L }.propertyRevenue)
    }

    @Test
    fun operationsRoundTheDepotFeeAndKeepTripsUnderModifiers() {
        // Decision 2194. 1. dailyDepot is in whole dollars under a non-standard maintenanceCostMultiplierPermille.
        val depotWorld = OperationsWorld(
            economy = GameEconomy(Money(10_000_000L)),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO),
            clock = GameTime(GameTime.SECONDS_PER_DAY),
            ruleModifiers = WorldRuleModifiers(maintenanceCostMultiplierPermille = 333L),
            stations = listOf(OperationsStation(1L, CatalogPlanPoint(0L, 0L), isDepot = true, platformCount = 1L)),
        )
        val settled = OperationsEngine.settleAccounts(depotWorld, GameTime(GameTime.SECONDS_PER_DAY))
        val depotRow = settled.accounts.entries.single { it.kind == LedgerEntry.Kind.DAILY_DEPOT }
        assertEquals(Money(-40_000L), depotRow.amount)

        // 2. Under noCosts with zero fareRevenue, settleHour still counts the hour's trips on their day.
        val noCostWorld = OperationsWorld(
            economy = GameEconomy(Money.ZERO),
            accounts = CompanyAccounts(
                mode = EconomyMode.MANAGEMENT,
                openedAt = GameTime.ZERO,
                pending = HourlyAccrual(fareTrips = 42L),
            ),
            clock = GameTime(3_600L),
            ruleModifiers = WorldRuleModifiers(noCosts = true),
        )
        val noCostSettled = OperationsEngine.settleAccounts(noCostWorld, GameTime(3_600L))
        assertEquals(42L, noCostSettled.accounts.days.single().fareTrips)
        assertEquals(0L, noCostSettled.accounts.pending.fareTrips)
        val quietHour = noCostSettled.accounts.entries.single()
        assertEquals(LedgerEntry.Kind.HOURLY_NET, quietHour.kind)
        assertEquals(Money.ZERO, quietHour.amount)
        assertTrue(OperationsEngine.isWellFormed(quietHour))
        // An hour with no trips either still writes nothing.
        val emptyHour = noCostWorld.copy(accounts = noCostWorld.accounts.copy(pending = HourlyAccrual()))
        assertTrue(OperationsEngine.settleAccounts(emptyHour, GameTime(3_600L)).accounts.entries.isEmpty())
    }

    @Test
    fun fixedAssetsCountDepotHourAndRestingInDepotsCoverAllBranches() {
        val linear = OperationsLine(
            id = 2L,
            stops = listOf(1L, 2L, 3L, 2L),
            isRing = false,
            journeyLegDistances = listOf(10_000L, 20_000L, 20_000L, 10_000L),
            serviceMaxTrains = listOf(2L, 1L),
            serviceTrains = listOf(listOf(10L, 11L), listOf(12L)),
            assignedTrains = listOf(10L, 11L, 12L),
            hasDepots = true,
            isStateTrack = true,
        )
        val ring = OperationsLine(
            id = 1L,
            stops = listOf(4L, 5L, 6L),
            isRing = true,
            journeyLegDistances = listOf(5_000L, 6_000L, 7_000L),
            serviceMaxTrains = listOf(1L),
            serviceTrains = listOf(listOf(20L)),
            assignedTrains = listOf(20L),
            hasDepots = true,
            isStateTrack = false,
        )
        val unrunnable = OperationsLine(id = 3L, stops = listOf(7L, 8L), journeyLegDistances = null)
        val trains = listOf(
            OperationsTrain(10L, ratedCapacity = 300L, operatingWeight = 2_400L, inDepotOfLines = setOf(2L)),
            OperationsTrain(11L, ratedCapacity = 300L, operatingWeight = 1_600L, inDepotOfLines = emptySet()),
            OperationsTrain(12L, ratedCapacity = 300L, operatingWeight = 1_200L, inDepotOfLines = setOf(2L)),
            OperationsTrain(20L, ratedCapacity = 300L, operatingWeight = 3_000L, inDepotOfLines = setOf(1L)),
        )

        // Rolling-stock economics OFF: weight = trains * 1000; stateTrack takes 10 permille of linear half-route (30,000 * 10 / 1000 = 300).
        val classic = OperationsWorld(lines = listOf(linear, ring, unrunnable), trains = trains, rollingStockEconomics = false)
        val classicAssets = OperationsEngine.fixedAssets(classic)
        assertEquals(8L, classicAssets.stations)
        assertEquals(18_300L, classicAssets.routeLength)
        assertEquals(4L, classicAssets.trains)
        assertEquals(4_000L, classicAssets.trainWeight)
        val afterClassicHour = OperationsEngine.countDepotHour(classic, classicAssets)
        // Sorted by line ID: line 1 (1 parked, 0 out -> max(0, 1-0)*1000 = 1000), line 2 (2 parked, 1 out -> max(0, 3-1)*1000 = 2000).
        assertEquals(listOf(DepotHours(1L, 1_000L), DepotHours(2L, 2_000L)), afterClassicHour.accounts.depotHours)

        // Rolling-stock economics ON: weights sum individual trains; countDepotHour sums parked weights.
        val rs = classic.copy(rollingStockEconomics = true)
        val rsAssets = OperationsEngine.fixedAssets(rs)
        assertEquals(8_200L, rsAssets.trainWeight)
        var rsAccum = rs
        repeat(24) { rsAccum = OperationsEngine.countDepotHour(rsAccum, rsAssets) }
        assertEquals(listOf(DepotHours(1L, 72_000L), DepotHours(2L, 86_400L)), rsAccum.accounts.depotHours)
        val (cleared, rested) = OperationsEngine.restingInDepots(rsAccum, rsAssets)
        assertTrue(cleared.accounts.depotHours.isEmpty())
        assertEquals(1_600L, rested.trainWeight)
    }

    @Test
    fun requestsEngineDelegationAndTerrainHelpersWork() {
        // Terrain helpers
        val a = TerrainEngine.runs(listOf(LandBlockPosition(0L, 14L), LandBlockPosition(0L, 15L), LandBlockPosition(0L, 16L)))
        val b = TerrainEngine.runs(listOf(LandBlockPosition(0L, 16L), LandBlockPosition(0L, 17L)))
        val merged = TerrainEngine.union(a, b)
        assertEquals(listOf(LandBlockTerrainRun(0L, 14L, 4L)), merged)
        assertTrue(TerrainEngine.contains(merged, 0L, 17L))
        assertFalse(TerrainEngine.contains(merged, 0L, 18L))
        assertEquals(
            listOf(LandBlockTerrainRun(0L, 14L, 2L)),
            TerrainEngine.runsOutside(merged, setOf(LandBlock(0L, 1L))),
        )
        assertEquals(DayPassEngine.suggestedPrice(FareRules.STANDARD.toDayPassFareRules()), Money(4_500L))

        // RequestsEngine full delegation
        val bounds = CatalogWorldBounds(65_536L, 65_536L)
        val world = RequestsWorld(
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO),
            clock = GameTime.ZERO,
            bounds = bounds,
            stations = listOf(CityRequestsStation(1L, CityPlanPoint(4_096L, 4_096L))),
            lines = listOf(CityRequestsLine(isFreight = false, stationsCalled = setOf(1L))),
            land = CityLand.of(listOf(LandBlockCell(12L, 12L, LandBlockUse.RESIDENTIAL, 2_000L, 1_500L))),
            shortOfMaterials = listOf(1L),
        )
        assertTrue(RequestsEngine.isServedStation(world, 1L))
        assertNotNull(RequestsEngine.largestUnservedSettlement(world, emptyList()))
        var drawn = RequestsEngine.setCityRequests(world, seed = 99u)
        assertNull(RequestsEngine.problem(drawn))
        val offers = checkNotNull(drawn.requests).offers
        assertTrue(offers.isNotEmpty())
        assertEquals(offers.first(), RequestsEngine.cityRequest(drawn, offers.first().id))
        // Decline first offer; accept remaining if any and give up -> trust drops from 1 to 0.
        drawn = RequestsEngine.declineRequest(drawn, offers.first().id).done()
        assertEquals(GameError.UnknownCityRequest(offers.first().id), RequestsEngine.declineRequest(drawn, offers.first().id).error())
        val matOffer = checkNotNull(drawn.requests).offers.firstOrNull { it.kind == CityRequestKind.MATERIALS }
        if (matOffer != null) {
            var active = RequestsEngine.acceptRequest(drawn, matOffer.id).done()
            active = RequestsEngine.countRequestMaterials(active, 50L, 1L)
            assertEquals(50L, RequestsEngine.measure(active, checkNotNull(active.requests).active.single()))
            active = RequestsEngine.declineRequest(active, matOffer.id).done()
            assertEquals(0L, checkNotNull(active.requests).trust)
        }
        val newStOffer = RequestsEngine.drawCityRequests(world.copy(requests = CityRequests(seed = 7u)), month = 0L, day = 0L)
            .let { w2 -> checkNotNull(w2.requests).offers.firstOrNull { it.kind == CityRequestKind.NEW_STATION }?.let { w2 to it } }
        if (newStOffer != null) {
            val (w2, offer) = newStOffer
            val accepted = RequestsEngine.acceptRequest(w2, offer.id).done()
            val afterCall = RequestsEngine.countRequestCall(accepted, 1L)
            assertEquals(accepted.requests, afterCall.requests) // Station 1 is > 800 m away
        }
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return z xor (z shr 31)
        }

        fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun bool(): Boolean = (next() and 1uL) == 1uL

        fun <T> pick(list: List<T>): T = list[(next() % list.size.toULong()).toInt()]
    }

    private class Digest {
        private val md = MessageDigest.getInstance("SHA-256")
        var count: Int = 0
            private set

        fun add(line: String) {
            count += 1
            md.update(line.encodeToByteArray())
            md.update(10)
        }

        val result: String
            get() = "$count " + md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun json(value: JsonValue): String = MultiRegionJson.encode(value)

    private fun json(value: MultiRegionEncodable): String = MultiRegionJson.encode(value)

    private fun errText(error: GameError): String = when (error) {
        GameError.InvalidTerrain -> "invalidTerrain"
        GameError.InvalidFareRules -> "invalidFareRules"
        is GameError.UnknownStation -> "unknownStation(${error.station})"
        GameError.LoanNeedsManagement -> "loanNeedsManagement"
        GameError.LoanNeedsLimitedFunds -> "loanNeedsLimitedFunds"
        GameError.InvalidLoanAmount -> "invalidLoanAmount"
        is GameError.InsufficientFunds -> "insufficientFunds(${error.required.amount},${error.available.amount})"
        GameError.CityRequestsNotEnabled -> "cityRequestsNotEnabled"
        is GameError.UnknownCityRequest -> "unknownCityRequest(${error.id})"
        is GameError.CityRequestLimitReached -> "cityRequestLimitReached(${error.limit})"
        else -> "other($error)"
    }

    @Test
    fun terrainSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2182_01uL)

        fun genCells(count: Int, rows: Long, cols: Long): List<LandBlockPosition> =
            List(count) {
                val r = rng.int(rows)
                val c = rng.int(cols)
                LandBlockPosition(r, c)
            }

        repeat(2_000) {
            val wCells = genCells(rng.int(35L).toInt(), 24L, 40L)
            val sCells = genCells(rng.int(25L).toInt(), 24L, 40L)
            var t = TerrainEngine.create(wCells, sCells)
            val qRow = rng.int(28L) - 2L
            val qCol = rng.int(44L) - 2L
            val r0 = rng.int(22L)
            val r1 = r0 + rng.int(5L)
            val c0 = rng.int(36L)
            val c1 = c0 + rng.int(6L)
            val bw = (1L + rng.int(40L)) * 4_096L
            val bh = (1L + rng.int(24L)) * 4_096L
            val bounds = CatalogWorldBounds(bw, bh)
            digest.add(
                "t ${json(TerrainEngine.toJson(t))} ${t.isEmpty} ${TerrainEngine.waterCellCount(t)} ${TerrainEngine.steepCellCount(t)} " +
                    "${t.isWater(qRow, qCol)} ${t.isSteep(qRow, qCol)} " +
                    "${TerrainEngine.hasWater(t, r0..r1, c0..c1)} ${TerrainEngine.isNearWater(t, qRow, qCol)} " +
                    "${TerrainEngine.problem(t, bounds) ?: "ok"}",
            )
            t = TerrainEngine.addWater(t, genCells(rng.int(12L).toInt(), 24L, 40L))
            t = TerrainEngine.addSteep(t, genCells(rng.int(12L).toInt(), 24L, 40L))
            val dropBlocks = (0 until rng.int(4L).toInt()).map {
                val br = rng.int(2L)
                val bc = rng.int(3L)
                LandBlock(br, bc)
            }.toSet()
            t = TerrainEngine.forget(t, dropBlocks)
            digest.add("f ${json(TerrainEngine.toJson(t))} ${TerrainEngine.waterCellCount(t)} ${TerrainEngine.steepCellCount(t)} ${TerrainEngine.isNearWater(t, qRow, qCol)}")
        }

        val probeTerrain = TerrainEngine.create(
            listOf(
                LandBlockPosition(10L, 10L),
                LandBlockPosition(10L, 15L),
                LandBlockPosition(10L, 16L),
                LandBlockPosition(10L, 17L),
            ),
        )
        for (r in 6L..14L) {
            val rowBits = (6L..21L).joinToString("") { if (TerrainEngine.isNearWater(probeTerrain, r, it)) "1" else "0" }
            digest.add("nw $r $rowBits")
        }

        val terrainJsons = listOf(
            "{}",
            "{\"water\":null,\"steep\":null}",
            "{\"water\":[],\"steep\":[]}",
            "{\"water\":[{\"row\":0,\"column\":0,\"count\":3},{\"row\":0,\"column\":4,\"count\":2}]}",
            "{\"water\":[{\"row\":0,\"column\":0,\"count\":3},{\"row\":0,\"column\":3,\"count\":2}]}",
            "{\"water\":[{\"row\":0,\"column\":0,\"count\":3},{\"row\":0,\"column\":2,\"count\":2}]}",
            "{\"water\":[{\"row\":1,\"column\":0,\"count\":1},{\"row\":0,\"column\":5,\"count\":1}]}",
            "{\"water\":[{\"row\":-1,\"column\":0,\"count\":1}]}",
            "{\"water\":[{\"row\":0,\"column\":-1,\"count\":1}]}",
            "{\"water\":[{\"row\":0,\"column\":0,\"count\":0}]}",
            "{\"water\":[{\"row\":0,\"column\":0,\"count\":-2}]}",
            "{\"water\":[{\"row\":0,\"column\":9223372036854775806,\"count\":2}]}",
            "{\"water\":[{\"row\":0,\"column\":9223372036854775806,\"count\":1}]}",
            "{\"steep\":[{\"row\":2,\"column\":5,\"count\":4}]}",
            "{\"water\":[{\"row\":2,\"column\":5,\"count\":4}],\"steep\":[{\"row\":2,\"column\":6,\"count\":1}]}",
        )
        for (txt in terrainJsons) {
            val decoded = try {
                TerrainEngine.fromJson(MultiRegionJson.parse(txt))
            } catch (_: MultiRegionDecodingException) {
                null
            }
            digest.add(if (decoded != null) "tj ok ${json(TerrainEngine.toJson(decoded))}" else "tj refused")
        }

        val small = CatalogWorldBounds(32L * 4_096L, 24L * 4_096L)
        for (n in 0 until 400) {
            val onDemand = rng.int(5L) == 0L
            var world = TerrainWorld(bounds = small, landBlocks = if (onDemand) emptyList() else null)
            if (!onDemand) {
                val landCells = ArrayList<LandBlockCell>()
                val used = HashSet<LandBlockPosition>()
                repeat(rng.int(10L).toInt()) {
                    val r = rng.int(24L)
                    val c = rng.int(32L)
                    val p = LandBlockPosition(r, c)
                    if (used.add(p)) {
                        landCells.add(LandBlockCell(p.row, p.column, LandBlockUse.RESIDENTIAL, 100L, 0L))
                    }
                }
                world = world.copy(land = CityLand.of(landCells))
            }
            val wTry = List(rng.int(16L).toInt()) {
                val r = rng.int(26L) - 1L
                val c = rng.int(34L) - 1L
                LandBlockPosition(r, c)
            }
            val wRes = when (val out = TerrainEngine.setWater(world, wTry)) {
                is GameErrorOutcome.Done -> "ok".also { world = out.value }
                is GameErrorOutcome.Refused -> errText(out.error)
            }
            val sTry = List(rng.int(16L).toInt()) {
                val r = rng.int(26L) - 1L
                val c = rng.int(34L) - 1L
                LandBlockPosition(r, c)
            }
            val sRes = when (val out = TerrainEngine.setSteep(world, sTry)) {
                is GameErrorOutcome.Done -> "ok".also { world = out.value }
                is GameErrorOutcome.Refused -> errText(out.error)
            }
            if (onDemand) {
                val br = rng.int(2L)
                val bc = rng.int(2L)
                val block = LandBlock(br, bc)
                val bw = listOf(LandBlockPosition(block.row * 16L + 2L, block.column * 16L + 3L))
                val bs = listOf(LandBlockPosition(block.row * 16L + 2L, block.column * 16L + 5L))
                val lbw = LandBlockWorld(bounds = world.bounds, terrain = world.terrain, blocks = world.landBlocks)
                val expanded = LandBlocksEngine.expandLand(lbw, listOf(block), emptyList(), bw, bs)
                if (expanded is LandBlockOutcome.Done) {
                    world = world.copy(terrain = expanded.value.world.terrain, landBlocks = expanded.value.world.blocks)
                }
            }
            val kind = rng.pick(CityPlacedBuildingKind.entries)
            val cx = 4_096L + rng.int(28L * 4_096L)
            val cy = 4_096L + rng.int(20L * 4_096L)
            val b = PlacedBldg(1L, kind, CatalogPlanPoint(cx, cy))
            val wu = TerrainEngine.waterUnder(world.terrain, b)?.let { "${it.row},${it.column}" } ?: "nil"
            val su = TerrainEngine.steepUnder(world.terrain, b)?.let { "${it.row},${it.column}" } ?: "nil"
            val sh = TerrainEngine.straddlesShore(world.terrain, b)
            digest.add("gw $n $wRes $sRes ${json(TerrainEngine.toJson(world.terrain))} $wu $su $sh ${TerrainEngine.terrainProblem(world) ?: "ok"}")
        }

        val landOnWater = TerrainWorld(
            bounds = small,
            terrain = TerrainEngine.create(listOf(LandBlockPosition(1L, 1L))),
            land = CityLand.of(listOf(LandBlockCell(1L, 1L, LandBlockUse.RESIDENTIAL, 10L, 0L))),
        )
        digest.add("tp landOnWater ${TerrainEngine.terrainProblem(landOnWater) ?: "ok"}")

        val outsideBlocks = TerrainWorld(
            bounds = CatalogWorldBounds(64L * 4_096L, 64L * 4_096L),
            terrain = TerrainEngine.create(listOf(LandBlockPosition(0L, 15L), LandBlockPosition(0L, 16L))),
            landBlocks = listOf(LandBlock(0L, 0L)),
        )
        digest.add("tp outsideBlocks ${TerrainEngine.terrainProblem(outsideBlocks) ?: "ok"}")

        val steepOnWater = TerrainWorld(
            bounds = small,
            terrain = TerrainEngine.create(listOf(LandBlockPosition(2L, 3L)), listOf(LandBlockPosition(2L, 3L))),
        )
        digest.add("tp steepOnWater ${TerrainEngine.terrainProblem(steepOnWater) ?: "ok"}")

        assertEquals("4427 e2d1f890ef9d897b7ebd33d7d375e3958d280b91091038e374ba939da3ac55fe", digest.result)
    }

    @Test
    fun faresSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2182_02uL)

        for (raw in listOf("\"free\"", "\"management\"", "\"other\"", "null", "1")) {
            val m = try {
                MultiRegionJson.asEnum<EconomyMode>(MultiRegionJson.parse(raw))
            } catch (_: MultiRegionDecodingException) {
                null
            }
            digest.add("em ${m?.let { json(it) } ?: "refused"}")
        }

        val specialBaselines = listOf(1L, 2L, 10L, 50L, 100L, 149L, 150L, 225L, 500L, 1_500L, 2_250L, 3_000L, 10_000L, 1_000_000L, 3_000_000_000L)
        for (b in specialBaselines) {
            digest.add("sb $b ${MultiRegionJson.encode(FareRules.standardBands(Money(b)))}")
        }
        repeat(1_000) {
            val b = 1L + rng.int(FareRules.MAXIMUM_FARE.amount)
            digest.add("sbr $b ${MultiRegionJson.encode(FareRules.standardBands(Money(b)))}")
        }

        fun genBand(from: Long, to: Long?, fare: Long) = FareBand(from, to, Money(fare))
        val handRules = listOf(
            FareRules.Flat(Money(-1L)),
            FareRules.Flat(Money.ZERO),
            FareRules.Flat(Money(1L)),
            FareRules.Flat(FareRules.STANDARD_FARE),
            FareRules.Flat(FareRules.MAXIMUM_FARE),
            FareRules.Flat(FareRules.MAXIMUM_FARE + Money(1L)),
            FareRules.Distance(emptyList()),
            FareRules.Distance(listOf(genBand(0L, null, 0L))),
            FareRules.Distance(listOf(genBand(0L, null, 1_500L))),
            FareRules.Distance(listOf(genBand(1L, null, 1_500L))),
            FareRules.Distance(listOf(genBand(0L, 100L, 1_500L))),
            FareRules.Distance(listOf(genBand(0L, 0L, 100L), genBand(0L, null, 200L))),
            FareRules.Distance(listOf(genBand(0L, 100L, 100L), genBand(100L, 50L, 200L), genBand(50L, null, 300L))),
            FareRules.Distance(listOf(genBand(0L, 100L, 100L), genBand(101L, null, 200L))),
            FareRules.Distance(listOf(genBand(0L, FareRules.MAXIMUM_METERS, 100L), genBand(FareRules.MAXIMUM_METERS, null, 200L))),
            FareRules.Distance(listOf(genBand(0L, FareRules.MAXIMUM_METERS + 1L, 100L), genBand(FareRules.MAXIMUM_METERS + 1L, null, 200L))),
            FareRules.Distance(List(63) { genBand(0L, 0L, 1L) } + genBand(0L, null, 1L)),
            FareRules.Distance(List(64) { genBand(0L, 0L, 1L) } + genBand(0L, null, 1L)),
            FareRules.Distance(FareRules.STANDARD_BANDS),
        )
        for (r in handRules) {
            val d0 = r.fare(0L).amount
            val d6kmMinus1 = r.fare(384_000L * 384_000L - 1L).amount
            val d6km = r.fare(384_000L * 384_000L).amount
            val dBig = r.fare(2_500_000L * 2_500_000L).amount
            digest.add("hr ${r.isValid} $d0 $d6kmMinus1 $d6km $dBig ${FareRules.charged(Money(d0)).amount}")
        }

        repeat(2_000) {
            val count = (1L + rng.int(8L)).toInt()
            val bands = ArrayList<FareBand>(count)
            var cur = 0L
            for (i in 0 until count) {
                val fare = rng.int(5_000L) - if (rng.int(15L) == 0L) 10L else 0L
                if (i == count - 1) {
                    bands.add(FareBand(cur, null, Money(fare)))
                } else {
                    val next = cur + rng.int(10_000L)
                    bands.add(FareBand(cur, next, Money(fare)))
                    cur = next
                }
            }
            val rules = FareRules.Distance(bands)
            val distM = rng.int(80_000L)
            val units = distM * 64L + rng.int(65L) - 32L
            val sq = maxOf(0L, units) * maxOf(0L, units)
            val f = rules.fare(sq)
            digest.add("dr ${rules.isValid} $sq ${f.amount} ${FareRules.charged(f).amount} ${if (rules.isValid) json(rules) else "-"}")
        }

        for (k in 0..100) {
            val fare = Money(k.toLong() * 25L)
            digest.add("dk $k ${FareRules.demandFactor(fare)}")
        }
        repeat(20_000) {
            val base = Money(1L + rng.int(10_000L))
            val fare = Money(rng.int(60_000L) - 500L)
            digest.add("df ${fare.amount} ${base.amount} ${FareRules.demandFactor(fare, base)}")
        }

        val fareJsons = listOf(
            "{\"mode\":\"flat\",\"fare\":1500}",
            "{\"mode\":\"flat\",\"fare\":0}",
            "{\"mode\":\"flat\",\"fare\":-1}",
            "{\"mode\":\"flat\",\"fare\":1000000000}",
            "{\"mode\":\"flat\",\"fare\":1000000001}",
            "{\"mode\":\"unknown\",\"fare\":100}",
            "{\"mode\":\"distance\",\"bands\":[{\"fromMeters\":0,\"fare\":500}]}",
            "{\"mode\":\"distance\",\"bands\":[{\"fromMeters\":0,\"toMeters\":null,\"fare\":500}]}",
            "{\"mode\":\"distance\",\"bands\":[{\"fromMeters\":0,\"toMeters\":6000,\"fare\":1100},{\"fromMeters\":6000,\"fare\":1400}]}",
            "{\"mode\":\"distance\",\"bands\":[{\"fromMeters\":0,\"toMeters\":6000,\"fare\":1100},{\"fromMeters\":7000,\"fare\":1400}]}",
            "{\"mode\":\"distance\",\"bands\":[]}",
        )
        for (txt in fareJsons) {
            for (scale in listOf(1L, 3L)) {
                val r = try {
                    FareRules.fromJson(MultiRegionJson.parse(txt), scale = scale)
                } catch (_: MultiRegionDecodingException) {
                    null
                }
                digest.add(if (r != null) "fj $scale ok ${json(r)}" else "fj $scale refused")
            }
        }

        assertEquals("23162 22ba4e49140fa70c51f64a43493a01eb16af188cd6c88d9cbc47b800d1abba55", digest.result)
    }

    @Test
    fun accountsSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2182_03uL)

        for (period in FinancePeriod.entries) {
            for (day in listOf(-1_000L, -366L, -365L, -8L, -7L, -1L, 0L, 1L, 6L, 7L, 30L, 31L, 58L, 59L, 364L, 365L, 789L, 790L, 1_095L, 1_096L)) {
                val idx = period.index(day)
                digest.add("fp ${period.rawValue} $day $idx ${period.firstDay(idx)} ${period.days(idx)}")
            }
        }
        repeat(5_000) {
            val day = rng.int(150_000L) - 50_000L
            val period = rng.pick(FinancePeriod.entries)
            val idx = period.index(day)
            digest.add("fpr ${period.rawValue} $day $idx ${period.firstDay(idx)} ${period.days(idx)}")
        }
        for (v in listOf(Long.MIN_VALUE, -100L, -7L, -1L, 0L, 1L, 7L, 100L, Long.MAX_VALUE)) {
            for (d in listOf(1L, 2L, 7L, 100L, 86_400L)) {
                digest.add("fd $v $d ${CompanyAccounts.floorDivide(v, d)}")
            }
        }

        val revItems = setOf(
            LedgerItem.FARE_REVENUE, LedgerItem.PROPERTY_RENT, LedgerItem.FREIGHT_REVENUE, LedgerItem.EXPORT_REVENUE,
            LedgerItem.SUBSIDIARY_SALES, LedgerItem.TOURISM_REVENUE, LedgerItem.STATION_COMMERCE_REVENUE, LedgerItem.SUBSIDY,
            LedgerItem.DAY_PASS_SALES, LedgerItem.BUS_FARES, LedgerItem.CABLEWAY_FARES, LedgerItem.FERRY_FARES,
            LedgerItem.AIR_FARES, LedgerItem.DRIVING_BONUS,
        )
        var allDay = DayAccount(day = 10L)
        // The 39 items there were when Swift worked this digest out; decision 1854's are in UndergroundLedgerEngineTest.
        val underground = setOf(LedgerItem.UNDERGROUND_MALL_REVENUE, LedgerItem.UNDERGROUND_MALL_UPKEEP, LedgerItem.VERTICAL_LINK_UPKEEP)
        (LedgerItem.entries - underground).forEachIndexed { idx, item ->
            val amt = (idx + 1).toLong() * 100L
            val signed = Money(if (item in revItems) amt else -amt)
            val entry = LedgerEntry(LedgerEntry.Kind.DAILY_TAX, GameTime.ZERO, signed, listOf(LedgerLine(item, signed)))
            allDay = allDay.adding(entry)
            digest.add("li ${item.rawValue} ${json(allDay)} ${allDay.totalCost.amount}")
        }

        var accounts = CompanyAccounts()
        digest.add("pristine0 ${accounts.isPristine}")
        accounts = accounts.copy(depotHours = listOf(DepotHours(1L, 500L)))
        digest.add("pristineDepotOnly ${accounts.isPristine}")
        accounts = accounts.copy(depotHours = emptyList())

        val hs = ArrayList<HighSpeedFare>()
        for (i in 1L..11L) {
            for (j in (i + 1L)..12L) {
                if ((i + j) % 3L == 0L) {
                    hs.add(HighSpeedFare.between(i, j, Money((i * 100L + j * 10L) * 100L)))
                }
            }
        }
        accounts = accounts.copy(highSpeedFares = hs.sortedBy { it.key })
        for (a in 1L..14L) {
            for (b in 1L..14L) {
                val f = accounts.highSpeedFare(a, b)
                digest.add("hs $a $b ${f?.amount ?: -1L}")
            }
        }

        var acc = CompanyAccounts(mode = EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO)
        for (step in 0 until 250) {
            val day = step.toLong() * 4L
            val rev = Money(rng.int(500L) * 100L)
            val op = Money(rng.int(200L) * 100L)
            val mnt = Money(rng.int(100L) * 100L)
            val cStations = rng.int(5L)
            val cFull = rng.int(3L)
            val cWait = rng.int(3_000L)
            val cLoad = rng.int(1_500L)
            val entry = LedgerEntry(
                kind = LedgerEntry.Kind.HOURLY_NET,
                time = GameTime(day * 86_400L + 3_600L),
                amount = rev - op - mnt,
                breakdown = listOf(
                    LedgerLine(LedgerItem.FARE_REVENUE, rev),
                    LedgerLine(LedgerItem.OPERATING_COST, Money.ZERO - op),
                    LedgerLine(LedgerItem.MAINTENANCE_COST, Money.ZERO - mnt),
                ),
                crowding = CrowdingMetrics(cStations, cFull, cWait, cLoad),
            )
            acc = acc.recording(entry, day = day).addingTrips(rng.int(5_000L), day = day)
            if (rng.bool()) {
                val dep = Money(rng.int(100L) * 100L)
                val wo = Money(rng.int(50L) * 100L)
                val capSpend = Money(rng.int(1_000L) * 100L)
                val bor = Money(rng.int(2L) * 30_000_000L)
                val rep = Money(rng.int(2L) * 30_000_000L)
                val sp = Money(rng.int(400L) * 100L)
                val sbv = Money(rng.int(300L) * 100L)
                acc = acc.copy(capitalDays = acc.capitalDays + BuildingSaleCapitalDay(day, dep, wo, capSpend, bor, rep, sp, sbv))
            }
            if (step % 25 == 24) {
                for (p in FinancePeriod.entries) {
                    val rep = acc.report(p, day = day)
                    fun fmt(s: FinanceSummary): String =
                        "${json(s)}|${s.totalCost.amount},${s.operatingProfit.amount},${s.realizedGain.amount},${s.profitBeforeTax.amount}," +
                            "${s.netProfit.amount},${s.operatingCashFlow.amount},${s.investingCashFlow.amount},${s.financingCashFlow.amount},${s.netCashFlow.amount}"
                    digest.add("rep $step ${p.rawValue} ${fmt(rep.current)} // ${fmt(rep.previous)}")
                }
            }
        }
        digest.add("accFinal ${acc.entries.size} ${acc.days.size} ${json(acc)}")

        val basePending = "\"pending\":{\"departures\":0,\"fareRevenue\":0,\"fareTrips\":0,\"passengers\":0,\"seats\":0,\"trainDistance\":0}"
        val accJsons = listOf(
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"fareRules\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"fareBaseline\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"dayPass\":null,\"openedAt\":0,\"depotHours\":null,\"highSpeedFares\":null,\"termLoans\":null,\"nextTermLoanID\":null,\"incomeTaxPayable\":null,\"houseTaxPayable\":null,\"landTaxPayable\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"openedAt\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"loan\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"assets\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"capitalDays\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"years\":null}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"depotHours\":[{\"line\":1,\"weightHours\":0}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"depotHours\":[{\"line\":2,\"weightHours\":10},{\"line\":1,\"weightHours\":10}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"depotHours\":[{\"line\":1,\"weightHours\":10},{\"line\":2,\"weightHours\":1099511627777}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"depotHours\":[{\"line\":1,\"weightHours\":10},{\"line\":2,\"weightHours\":1099511627776}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"highSpeedFares\":[{\"from\":2,\"to\":1,\"fare\":500}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"highSpeedFares\":[{\"from\":1,\"to\":2,\"fare\":0}]}",
            "{\"mode\":\"free\",$basePending,\"entries\":[],\"days\":[],\"highSpeedFares\":[{\"from\":1,\"to\":2,\"fare\":500},{\"from\":1,\"to\":3,\"fare\":700}]}",
            "{\"mode\":\"management\",\"fareRules\":{\"mode\":\"flat\",\"fare\":500},\"fareBaseline\":100,\"dayPass\":300,$basePending,\"openedAt\":60,\"entries\":[{\"kind\":\"dailyInterest\",\"time\":60,\"amount\":-200,\"breakdown\":[{\"item\":\"loanInterest\",\"amount\":-200}]}],\"days\":[{\"day\":0,\"fareRevenue\":100,\"operatingCost\":50,\"maintenanceCost\":25,\"energyCost\":10,\"staffCost\":5,\"interestCost\":200,\"propertyRevenue\":null,\"taxCost\":null}],\"loan\":10000000,\"depotHours\":[{\"line\":1,\"weightHours\":1000}],\"highSpeedFares\":[{\"from\":1,\"to\":2,\"fare\":1500}],\"termLoans\":[{\"id\":1,\"principal\":10000000,\"interest\":500000,\"rate\":500,\"years\":1,\"borrowedDay\":0}],\"nextTermLoanID\":2,\"incomeTaxPayable\":100,\"houseTaxPayable\":200,\"landTaxPayable\":300}",
        )
        for (txt in accJsons) {
            for (scale in listOf(1L, 3L)) {
                val decoded = try {
                    CompanyAccounts.fromJson(MultiRegionJson.parse(txt), scale = scale)
                } catch (_: MultiRegionDecodingException) {
                    null
                }
                digest.add(if (decoded != null) "aj $scale ok ${json(decoded)}" else "aj $scale refused")
            }
        }

        val dayJsons = listOf(
            "{\"day\":0,\"fareRevenue\":0,\"operatingCost\":0,\"maintenanceCost\":0,\"energyCost\":0,\"staffCost\":0,\"interestCost\":null}",
            "{\"day\":0,\"fareRevenue\":0,\"operatingCost\":0,\"maintenanceCost\":0,\"energyCost\":0,\"staffCost\":0,\"fareTrips\":null}",
            "{\"day\":0,\"fareRevenue\":0,\"operatingCost\":0,\"maintenanceCost\":0,\"energyCost\":0,\"staffCost\":0,\"propertyRevenue\":null,\"freightRevenue\":null,\"exportRevenue\":null,\"storageRent\":null}",
        )
        for (txt in dayJsons) {
            val d = try {
                DayAccount.fromJson(MultiRegionJson.parse(txt))
            } catch (_: MultiRegionDecodingException) {
                null
            }
            digest.add("dj ${d?.let { json(it) } ?: "refused"}")
        }
        val entryJsons = listOf(
            "{\"kind\":\"dailyTax\",\"time\":0,\"amount\":0,\"breakdown\":[],\"crowding\":null}",
            "{\"kind\":\"dailyTax\",\"time\":0,\"amount\":0,\"breakdown\":[]}",
        )
        for (txt in entryJsons) {
            val e = try {
                LedgerEntry.fromJson(MultiRegionJson.parse(txt))
            } catch (_: MultiRegionDecodingException) {
                null
            }
            digest.add("ej ${e?.let { json(it) } ?: "refused"}")
        }

        assertEquals("5442 9437816d3797c4a10f440ca47fa8879f64225490affe2c9434a465a5d9acf7a8", digest.result)
    }

    @Test
    fun operationsAndRequestsSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2182_04uL)

        for (c in listOf(-1_000L, -151L, -150L, -149L, -51L, -50L, -49L, -1L, 0L, 1L, 49L, 50L, 51L, 149L, 150L, 151L, 999_950L)) {
            digest.add("wd $c ${OperationsEngine.wholeDollars(c).amount}")
        }
        repeat(2_000) {
            val num = rng.int(2_000_000_000L) - 1_000_000_000L
            val den = 1L + rng.int(100_000L)
            digest.add("rd $num $den ${OperationsEngine.roundedDollars(num, den).amount}")
        }
        for (step in -2L..52L) {
            val loan = Money(step * 30_000_000L)
            digest.add("li ${loan.amount} ${OperationsEngine.dailyLoanInterest(loan).amount}")
        }
        for (p in listOf(-10_000_000L, 0L, 29_999_999L, 30_000_000L, 30_000_001L, 30_000_099L, 30_000_100L, 30_000_101L, 30_000_199L, 30_000_200L, 50_000_000L, 123_456_789L, 1_000_000_000_000L)) {
            digest.add("dt $p ${OperationsEngine.dailyTax(Money(p)).amount}")
        }
        val classedAmounts = listOf(-500L, 0L, 1L, 499L, 500L, 999L, 1_000L, 1_500L, 123_456L, (1L shl 40) - 1L, 1L shl 40, (1L shl 40) + 5_000L)
        for (fc in listOf(500L, 1_000L, 1_250L, 1_500L, 2_000L, 3_000L)) {
            for (amt in classedAmounts) {
                digest.add("cl $amt $fc ${OperationsEngine.classed(amt, fc)}")
            }
        }
        for (d in listOf(-10L, 0L, 1L, 639L, 640L, 32_000L, 64_000L, 128_000L, 640_000L, 6_400_000L)) {
            val sq = if (d < 0L) d else d * d
            digest.add("sf $sq ${OperationsEngine.stateTrackFare(sq).amount} ${HighSpeedEngine.fare(sq).amount}")
        }

        val freeCosts = WorldRuleConstructionCosts(Money.ZERO, Money.ZERO, Money.ZERO)
        var w = OperationsWorld(
            economy = GameEconomy(Money(100_000_000L), freeCosts),
            stations = listOf(
                OperationsStation(1L, CatalogPlanPoint(10_000L, 10_000L), isOutsideConnection = true),
                OperationsStation(2L, CatalogPlanPoint(200_000L, 200_000L)),
                OperationsStation(3L, CatalogPlanPoint(400_000L, 200_000L)),
            ),
        )
        val s1 = 1L
        val s2 = 2L
        val s3 = 3L
        val s9 = 9L

        digest.add("b0 " + when (val r = OperationsEngine.borrow(w, CompanyAccounts.LOAN_STEP)) {
            is GameErrorOutcome.Done -> "ok".also { w = r.value }
            is GameErrorOutcome.Refused -> errText(r.error)
        })
        digest.add("dfFree ${OperationsEngine.demandFactor(w, s2, s3) ?: "nil"}")

        w = OperationsEngine.setEconomyMode(w, EconomyMode.MANAGEMENT)
        digest.add("opened ${w.accounts.openedAt?.seconds ?: -1L}")
        digest.add("dfUnset ${OperationsEngine.demandFactor(w, s2, s3) ?: "nil"}")

        for (amt in listOf(Money(-30_000_000L), Money.ZERO, Money(15_000_000L), Money(30_000_000L), Money(1_500_000_000L), Money(1_470_000_000L))) {
            when (val r = OperationsEngine.borrow(w, amt)) {
                is GameErrorOutcome.Done -> {
                    w = r.value
                    digest.add("b ${amt.amount} ok ${w.accounts.loan.amount} ${w.economy.balance.amount}")
                }
                is GameErrorOutcome.Refused -> digest.add("b ${amt.amount} ${errText(r.error)}")
            }
        }
        w = OperationsEngine.setUnlimitedFunds(w, true)
        digest.add("bu " + errText(OperationsEngine.borrow(w, CompanyAccounts.LOAN_STEP).error()))
        digest.add("ru " + errText(OperationsEngine.repayLoan(w, CompanyAccounts.LOAN_STEP).error()))
        w = OperationsEngine.setUnlimitedFunds(w, false)
        w = OperationsEngine.setEconomyMode(w, EconomyMode.FREE)
        w = OperationsEngine.repayLoan(w, CompanyAccounts.LOAN_STEP).done()
        digest.add("rf ok ${w.accounts.loan.amount} ${w.economy.balance.amount} ${w.accounts.capitalDays.map { it.repaid.amount }}")
        w = OperationsEngine.setEconomyMode(w, EconomyMode.MANAGEMENT)
        w = OperationsEngine.repayLoan(w, CompanyAccounts.LOAN_STEP).done()
        digest.add("rm ok ${w.accounts.loan.amount} ${w.economy.balance.amount} ${w.accounts.capitalDays.map { it.repaid.amount }}")

        val orig = w
        val pcopy = OperationsEngine.pricingCopy(orig).let { it.copy(economy = (it.economy.spend(Money(12_345L)) as GameEconSpendOutcome.Done).economy) }
        digest.add("paid1 ${OperationsEngine.paid(pcopy, orig)?.economy?.balance?.amount ?: -1L}")
        val pcopyTooMuch = OperationsEngine.pricingCopy(orig).let { it.copy(economy = (it.economy.spend(Money(2_000_000_000L)) as GameEconSpendOutcome.Done).economy) }
        digest.add("paidTooMuch ${OperationsEngine.paid(pcopyTooMuch, orig) != null}")
        val pcopyGain = OperationsEngine.pricingCopy(orig).let { it.copy(economy = it.economy.earn(Money(100L))) }
        digest.add("paidGain ${OperationsEngine.paid(pcopyGain, orig) != null}")
        val tpc = OperationsEngine.trackPreviewCopy(orig)
        digest.add("tpc ${tpc.economy.balance.amount} ${tpc.trackEditDepth}")

        for (bl in listOf(Money.ZERO, Money(1L), Money(1_500L), FareRules.MAXIMUM_FARE, FareRules.MAXIMUM_FARE + Money(1L))) {
            when (val r = OperationsEngine.setFareBaseline(w, bl)) {
                is GameErrorOutcome.Done -> {
                    w = r.value
                    digest.add("bl ${bl.amount} ok")
                }
                is GameErrorOutcome.Refused -> digest.add("bl ${bl.amount} ${errText(r.error)}")
            }
        }
        w = OperationsEngine.setFareBaseline(w, Money(1_500L)).done()
        w = OperationsEngine.setFareRules(w, FareRules.Distance(FareRules.STANDARD_BANDS)).done()
        digest.add("hs1 " + errText(OperationsEngine.setHighSpeedFares(w, listOf(HighSpeedFare.between(s2, s9, Money(900L)))).error()))
        digest.add("hs2 " + errText(OperationsEngine.setHighSpeedFares(w, listOf(HighSpeedFare.between(s2, s2, Money(900L)))).error()))
        w = OperationsEngine.setHighSpeedFares(w, listOf(HighSpeedFare.between(s3, s2, Money(3_000L)))).done()
        for (a in listOf(s1, s2, s3, s9)) {
            for (b in listOf(s1, s2, s3)) {
                for (hsFlag in listOf(false, true)) {
                    for (stFlag in listOf(false, true)) {
                        val f = OperationsEngine.tripFare(w, a, b, highSpeed = hsFlag, stateTrack = stFlag)
                        digest.add("tf $a $b $hsFlag $stFlag ${f?.amount ?: -1L}")
                    }
                }
                val df = OperationsEngine.demandFactor(w, a, b)
                digest.add("dfw $a $b ${df ?: "nil"}")
            }
        }
        w = OperationsEngine.convertHighSpeedFaresToNewTaiwanDollars(w)
        digest.add("convHS ${MultiRegionJson.encode(w.accounts.highSpeedFares)}")

        w = w.copy(
            ruleModifiers = WorldRuleModifiers(revenueMultiplierPermille = 1_250L, maintenanceCostMultiplierPermille = 333L),
            economyDepth = EconomyDepthEngine.setEnabled(null, true, w.clock, seed = 42u).state,
            stations = w.stations.map {
                when (it.id) {
                    s2 -> it.copy(platformHeights = listOf(0L))
                    s3 -> it.copy(platformHeights = listOf(2_560L))
                    else -> it
                }
            },
        )
        val econStations = w.stations.map { EconDepthStation(it.id, it.point.x, it.point.y, it.platformHeights) }
        val climb = EconomyDepthEngine.climbPermille(w.economyDepth, econStations, s2, s3)
        val cf1 = OperationsEngine.chargeFares(w, 17L, s2, s3, highSpeed = true, stateTrack = false, fareClass = 1_350L)
        w = cf1.world
        val cf2 = OperationsEngine.chargeFares(w, 5L, s3, s2, highSpeed = false, stateTrack = true, fareClass = 1_000L)
        w = cf2.world
        digest.add("cf climb=$climb add1=${cf1.added.amount} add2=${cf2.added.amount} pending=${json(w.accounts.pending)}")

        w = w.copy(lineAccounts = LineAccounts())
        w = OperationsEngine.countDeparture(w, 45_000L, 300L, 250L, line = null, operatingPermille = 1_200L)
        digest.add("cd ${json(w.accounts.pending)}")

        // 4c. Real GameWorld settleHour + settleDay + depotHours + crowding + Requests monthlySubsidy + dailyTax
        val simStations = listOf(
            OperationsStation(1L, CatalogPlanPoint(8_192L, 8_192L)),
            OperationsStation(2L, CatalogPlanPoint(24_576L, 8_192L)),
            OperationsStation(3L, CatalogPlanPoint(32_768L, 8_192L)),
            OperationsStation(4L, CatalogPlanPoint(8_192L, 20_480L), isDepot = true, platformCount = 1L),
        )
        val simLine = OperationsLine(
            id = 1L,
            stops = listOf(1L, 2L, 3L),
            isRing = false,
            journeyLegDistances = listOf(12_288L, 12_288L, 12_288L, 12_288L),
            serviceMaxTrains = listOf(2L),
            serviceTrains = listOf(listOf(1L)),
            assignedTrains = listOf(1L),
            hasDepots = false,
            isStateTrack = false,
        )
        var sim = OperationsWorld(
            economy = GameEconomy(Money(100_000_000L), freeCosts),
            accounts = CompanyAccounts(),
            clock = GameTime.ZERO,
            ruleModifiers = WorldRuleModifiers(revenueMultiplierPermille = 1_000L, maintenanceCostMultiplierPermille = 333L),
            stations = simStations,
            lines = listOf(simLine),
            trains = listOf(OperationsTrain(id = 1L, ratedCapacity = 320L)),
            waitingCounts = listOf(1_800L),
            riders = listOf(OperationsRider(train = 1L, count = 332L)),
            lineAccounts = LineAccounts(),
        )
        sim = OperationsEngine.setEconomyMode(sim, EconomyMode.MANAGEMENT)
        sim = OperationsEngine.borrow(sim, Money(60_000_000L)).done()
        sim = OperationsEngine.chargeFares(sim, 30_000L, 1L, 3L).world
        sim = OperationsEngine.countDeparture(sim, 28_672L, 400L, 250L, line = 1L)
        sim = sim.copy(accounts = sim.accounts.copy(depotHours = listOf(DepotHours(1L, 24_000L))))

        var reqSim = sim.copy(
            clock = GameTime(30L * 86_400L + 3_600L),
            accounts = sim.accounts.copy(openedAt = GameTime(30L * 86_400L)),
        )
        reqSim = OperationsEngine.settleAccounts(reqSim, GameTime(30L * 86_400L + 3_600L))
        digest.add("settleH ${reqSim.economy.balance.amount} ${MultiRegionJson.encode(reqSim.accounts.entries)} ${MultiRegionJson.encode(reqSim.accounts.days)}")

        val simBounds = CatalogWorldBounds(65_536L, 65_536L)
        val reqStations = listOf(
            CityRequestsStation(1L, CityPlanPoint(8_192L, 8_192L)),
            CityRequestsStation(2L, CityPlanPoint(24_576L, 8_192L)),
            CityRequestsStation(3L, CityPlanPoint(32_768L, 8_192L)),
            CityRequestsStation(4L, CityPlanPoint(8_192L, 20_480L), allowsService = false),
        )
        val reqLines = listOf(CityRequestsLine(isFreight = false, stationsCalled = setOf(1L, 2L, 3L)))
        val reqLand = CityLand.of(listOf(LandBlockCell(12L, 12L, LandBlockUse.RESIDENTIAL, 2_500L, 1_500L)))
        var reqWorld = RequestsWorld(
            economy = reqSim.economy,
            accounts = reqSim.accounts,
            clock = reqSim.clock,
            bounds = simBounds,
            stations = reqStations,
            lines = reqLines,
            land = reqLand,
        )
        reqWorld = RequestsEngine.setCityRequests(reqWorld, seed = 777u)
        val initialRequests = checkNotNull(reqWorld.requests)
        digest.add("reqInit ${json(initialRequests)}")
        for (offer in initialRequests.offers) {
            val loc = RequestsEngine.location(reqWorld, offer)?.let { "${it.x},${it.y}" } ?: "nil"
            digest.add("reqOffer ${offer.id} ${offer.kind.rawValue} $loc ${RequestsEngine.measure(reqWorld, offer)}")
        }
        val nrOffer = initialRequests.offers.firstOrNull { it.kind == CityRequestKind.NETWORK_RIDERS }
        if (nrOffer != null) {
            reqWorld = RequestsEngine.acceptRequest(reqWorld, nrOffer.id).done()
            reqSim = OperationsEngine.chargeFares(reqSim, 50_000L, 1L, 3L).world
        } else {
            val firstOffer = initialRequests.offers.first()
            reqWorld = RequestsEngine.acceptRequest(reqWorld, firstOffer.id).done()
        }
        reqSim = reqSim.copy(clock = GameTime(31L * 86_400L))
        val dayHooks = OperationsDayHooks(
            judgeCityRequests = { current, endingWith, time ->
                val rw = reqWorld.copy(economy = current.economy, accounts = current.accounts, clock = current.clock)
                val mid = RequestsEngine.judgeCityRequests(rw, endingWith = endingWith, time = time)
                reqWorld = mid.world
                current.copy(economy = mid.world.economy, accounts = mid.world.accounts)
            },
        )
        reqSim = OperationsEngine.settleAccounts(reqSim, GameTime(31L * 86_400L), hooks = dayHooks)
        digest.add(
            "settleDay30 ${reqSim.economy.balance.amount} ${MultiRegionJson.encode(reqSim.accounts.entries)} " +
                "${MultiRegionJson.encode(reqSim.accounts.days)} ${json(checkNotNull(reqWorld.requests))}",
        )
        val yrRep = OperationsEngine.financeReport(reqSim, FinancePeriod.MONTH)
        digest.add("repMonth ${json(yrRep.current)} // ${json(yrRep.previous)}")

        // fuelSpell (day 244, index 892) + annualTaxes = true (with 4 platforms of 4,096 units each)
        val fuelDay = 244L
        val fuelIndex = 892L
        var fuelSim = sim.copy(
            clock = GameTime((fuelDay + 1L) * 86_400L),
            accounts = sim.accounts.copy(openedAt = GameTime(fuelDay * 86_400L + 23L * 3_600L), depotHours = emptyList()),
            annualTaxes = true,
            fuelSpell = { d -> if (d == fuelDay) OperationsFuelSpell(fuelIndex) else null },
        )
        val fuelHooks = OperationsDayHooks(
            settleStationUpkeep = { current, day, time ->
                val state = AnnualTaxesState(annualTaxes = current.annualTaxes)
                val fee = AnnualTaxesEngine.dailyStationUpkeep(state, listOf(4_096L, 4_096L, 4_096L, 4_096L), current.ruleModifiers)
                if (fee > Money.ZERO) {
                    OperationsEngine.write(
                        current,
                        LedgerEntry(
                            kind = LedgerEntry.Kind.DAILY_STATION_UPKEEP,
                            time = time,
                            amount = Money.ZERO - fee,
                            breakdown = listOf(LedgerLine(LedgerItem.STATION_UPKEEP, Money.ZERO - fee)),
                        ),
                        day = day,
                    )
                } else {
                    current
                }
            },
        )
        fuelSim = OperationsEngine.settleAccounts(fuelSim, GameTime((fuelDay + 1L) * 86_400L), hooks = fuelHooks)
        digest.add("fuelAnnual $fuelDay $fuelIndex ${fuelSim.economy.balance.amount} ${MultiRegionJson.encode(fuelSim.accounts.entries)}")

        // 4d. isWellFormed across the 27 kinds there were when Swift worked this digest out;
        // decision 1854's is checked in UndergroundLedgerEngineTest
        val revItems = setOf(
            LedgerItem.FARE_REVENUE, LedgerItem.PROPERTY_RENT, LedgerItem.FREIGHT_REVENUE, LedgerItem.EXPORT_REVENUE,
            LedgerItem.SUBSIDIARY_SALES, LedgerItem.TOURISM_REVENUE, LedgerItem.STATION_COMMERCE_REVENUE, LedgerItem.SUBSIDY,
            LedgerItem.DAY_PASS_SALES, LedgerItem.BUS_FARES, LedgerItem.CABLEWAY_FARES, LedgerItem.FERRY_FARES,
            LedgerItem.AIR_FARES, LedgerItem.DRIVING_BONUS,
        )
        for (kind in LedgerEntry.Kind.entries - LedgerEntry.Kind.DAILY_UNDERGROUND) {
            val items = when (kind) {
                LedgerEntry.Kind.HOURLY_NET -> listOf(LedgerItem.FARE_REVENUE, LedgerItem.OPERATING_COST, LedgerItem.MAINTENANCE_COST)
                LedgerEntry.Kind.DAILY_ENERGY -> listOf(LedgerItem.ROUTE_ENERGY, LedgerItem.TRAIN_ENERGY)
                LedgerEntry.Kind.DAILY_STAFF -> listOf(LedgerItem.STATION_STAFF, LedgerItem.TRAIN_STAFF)
                LedgerEntry.Kind.DAILY_INTEREST -> listOf(LedgerItem.LOAN_INTEREST)
                LedgerEntry.Kind.DAILY_PROPERTY -> listOf(LedgerItem.PROPERTY_RENT, LedgerItem.PROPERTY_UPKEEP, LedgerItem.PROPERTY_TAX)
                LedgerEntry.Kind.BUILDING_DEMOLITION -> listOf(LedgerItem.PROPERTY_DEMOLITION)
                LedgerEntry.Kind.DAILY_TAX -> listOf(LedgerItem.INCOME_TAX)
                LedgerEntry.Kind.HOURLY_FREIGHT -> listOf(LedgerItem.FREIGHT_REVENUE)
                LedgerEntry.Kind.DAILY_SUBSIDIARY -> listOf(LedgerItem.SUBSIDIARY_SALES, LedgerItem.SUBSIDIARY_COST)
                LedgerEntry.Kind.DAILY_TOURISM -> listOf(LedgerItem.TOURISM_REVENUE, LedgerItem.TOURISM_UPKEEP)
                LedgerEntry.Kind.MONTHLY_SUBSIDY -> listOf(LedgerItem.SUBSIDY)
                LedgerEntry.Kind.DAILY_DEPOT -> listOf(LedgerItem.DEPOT_UPKEEP)
                LedgerEntry.Kind.DAILY_STATION_COMMERCE -> listOf(LedgerItem.STATION_COMMERCE_REVENUE, LedgerItem.STATION_COMMERCE_UPKEEP)
                LedgerEntry.Kind.DAILY_DAY_PASS -> listOf(LedgerItem.DAY_PASS_SALES, LedgerItem.DAY_PASS_FARES)
                LedgerEntry.Kind.DAILY_BUSES -> listOf(LedgerItem.BUS_FARES, LedgerItem.BUS_RUNNING)
                LedgerEntry.Kind.DAILY_BUS_SUBSIDY -> listOf(LedgerItem.SUBSIDY)
                LedgerEntry.Kind.DAILY_CABLEWAYS -> listOf(LedgerItem.CABLEWAY_FARES, LedgerItem.CABLEWAY_RUNNING)
                LedgerEntry.Kind.DAILY_FERRIES -> listOf(LedgerItem.FERRY_FARES, LedgerItem.FERRY_RUNNING)
                LedgerEntry.Kind.DAILY_AIR_ROUTES -> listOf(LedgerItem.AIR_FARES, LedgerItem.AIR_RUNNING, LedgerItem.LANDING_FEES)
                LedgerEntry.Kind.DRIVEN_RUN -> listOf(LedgerItem.DRIVING_BONUS)
                LedgerEntry.Kind.ANNUAL_INCOME_TAX -> listOf(LedgerItem.INCOME_TAX)
                LedgerEntry.Kind.ANNUAL_HOUSE_TAX -> listOf(LedgerItem.HOUSE_TAX)
                LedgerEntry.Kind.ANNUAL_LAND_TAX -> listOf(LedgerItem.PROPERTY_TAX)
                LedgerEntry.Kind.DAILY_STATION_UPKEEP -> listOf(LedgerItem.STATION_UPKEEP)
                LedgerEntry.Kind.DAILY_LINE_FEE -> listOf(LedgerItem.LINE_FEE)
                LedgerEntry.Kind.HOURLY_EXPORT -> listOf(LedgerItem.EXPORT_REVENUE)
                LedgerEntry.Kind.DAILY_STORAGE -> listOf(LedgerItem.STORAGE_RENT)
                LedgerEntry.Kind.DAILY_UNDERGROUND -> error("not in this sweep")
            }
            val lines = items.map { item -> LedgerLine(item, Money(if (item in revItems) 500L else -300L)) }
            val sum = lines.fold(Money.ZERO) { acc, line -> acc + line.amount }
            val crowd = if (kind == LedgerEntry.Kind.HOURLY_NET) CrowdingMetrics(1L, 2L, 1_600L, 1_100L) else null
            val good = LedgerEntry(kind, GameTime.ZERO, sum, lines, crowd)
            val badSum = LedgerEntry(kind, GameTime.ZERO, sum + Money(100L), lines, crowd)
            val badSign = LedgerEntry(kind, GameTime.ZERO, Money.ZERO - sum, lines.map { LedgerLine(it.item, Money.ZERO - it.amount) }, crowd)
            val badCrowd = LedgerEntry(kind, GameTime.ZERO, sum, lines, if (kind == LedgerEntry.Kind.HOURLY_NET) null else CrowdingMetrics(0L, 0L, 0L, 0L))
            digest.add(
                "wf ${kind.rawValue} ${OperationsEngine.isWellFormed(good)} ${OperationsEngine.isWellFormed(badSum)} " +
                    "${OperationsEngine.isWellFormed(badSign)} ${OperationsEngine.isWellFormed(badCrowd)}",
            )
        }

        // 4e. accountsProblem across every branch
        fun checkAccProblem(label: String, mutate: (OperationsWorld) -> OperationsWorld) {
            val base = OperationsEngine.setEconomyMode(
                OperationsWorld(clock = GameTime(86_400L * 5L)),
                EconomyMode.MANAGEMENT,
            )
            digest.add("ap $label ${OperationsEngine.accountsProblem(mutate(base)) ?: "ok"}")
        }
        checkAccProblem("ok") { it }
        checkAccProblem("pendingNeg") { it.copy(accounts = it.accounts.copy(pending = it.accounts.pending.copy(fareTrips = -1L))) }
        checkAccProblem("pendingDepHigh") {
            it.copy(accounts = it.accounts.copy(pending = it.accounts.pending.copy(departures = OperationsEngine.MAXIMUM_DEPARTURES + 1L)))
        }
        checkAccProblem("balHigh") { it.copy(economy = GameEconomy(Money(OperationsEngine.MAXIMUM_BALANCE + 1L))) }
        checkAccProblem("fareCents") { it.copy(accounts = it.accounts.copy(pending = it.accounts.pending.copy(fareRevenue = Money(150L)))) }
        checkAccProblem("baseZero") { it.copy(accounts = it.accounts.copy(fareBaseline = Money.ZERO)) }
        checkAccProblem("dayPassBad") { it.copy(accounts = it.accounts.copy(dayPass = Money(50L))) }
        checkAccProblem("dayPassCents") { it.copy(accounts = it.accounts.copy(dayPass = Money(150L))) }
        checkAccProblem("loanNotStep") { it.copy(accounts = it.accounts.copy(loan = Money(100L))) }
        checkAccProblem("loanOverMax") { it.copy(accounts = it.accounts.copy(loan = CompanyAccounts.MAXIMUM_LOAN + CompanyAccounts.LOAN_STEP)) }
        checkAccProblem("taxPayableNeg") { it.copy(accounts = it.accounts.copy(incomeTaxPayable = Money(-1L))) }
        checkAccProblem("entryFuture") {
            val e = LedgerEntry(LedgerEntry.Kind.DAILY_TAX, GameTime(86_400L * 6L), Money(-100L), listOf(LedgerLine(LedgerItem.INCOME_TAX, Money(-100L))))
            it.copy(accounts = it.accounts.copy(entries = listOf(e)))
        }
        checkAccProblem("openedFuture") { it.copy(accounts = it.accounts.copy(openedAt = GameTime(86_400L * 6L))) }
        checkAccProblem("managedNoOpen") { it.copy(accounts = it.accounts.copy(openedAt = null)) }
        checkAccProblem("tooManyEntries") {
            val e = LedgerEntry(LedgerEntry.Kind.DAILY_TAX, GameTime.ZERO, Money(-100L), listOf(LedgerLine(LedgerItem.INCOME_TAX, Money(-100L))))
            it.copy(accounts = it.accounts.copy(entries = List(CompanyAccounts.KEPT_ENTRIES + 1) { e }))
        }
        checkAccProblem("daysOrder") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(2L), DayAccount(2L)))) }
        checkAccProblem("daysFuture") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(6L)))) }
        checkAccProblem("amountRange") {
            val amt = Money(-OperationsEngine.MAXIMUM_ACCRUED - 1L)
            val e = LedgerEntry(LedgerEntry.Kind.DAILY_TAX, GameTime.ZERO, amt, listOf(LedgerLine(LedgerItem.INCOME_TAX, amt)))
            it.copy(accounts = it.accounts.copy(entries = listOf(e)))
        }
        checkAccProblem("tripsNeg") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(1L, fareTrips = -1L)))) }
        checkAccProblem("dayNeg") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(1L, fareRevenue = Money(-100L))))) }
        checkAccProblem("exportOverFreight") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(1L, exportRevenue = Money(100L))))) }
        checkAccProblem("storageOverMaint") { it.copy(accounts = it.accounts.copy(days = listOf(DayAccount(1L, storageRent = Money(100L))))) }
        checkAccProblem("malformedEntry") {
            val e = LedgerEntry(LedgerEntry.Kind.DAILY_TAX, GameTime.ZERO, Money(100L), listOf(LedgerLine(LedgerItem.INCOME_TAX, Money(100L))))
            it.copy(accounts = it.accounts.copy(entries = listOf(e)))
        }

        assertEquals("2312 a21a047e1f464f15198f0ba3d3b314056f45a5eb2de731ba9d8faaea494c69e0", digest.result)
    }

    // endregion
}
