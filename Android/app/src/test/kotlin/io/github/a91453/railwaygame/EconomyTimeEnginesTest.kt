package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decisions 2164 and 2172: the Android ports of five GameCore files.
 *
 * - `Economy/Money.swift` -> [MoneyEngine] (with decision 2119's [Money])
 * - `Economy/Assets.swift` -> [AssetsEngine]
 * - `Economy/Requests.swift` -> [CityRequestsEngine]
 * - `Time/GameCalendar.swift` -> [GameCalendar]
 * - `Time/GameClock.swift` -> [GameClock]
 *
 * 1. The five Swift files are locked (comments and whitespace stripped), and
 *    constants and enums are read from the Swift sources directly;
 * 2. Hand-worked cases of each rule, with its limits;
 * 3. Swift 6.4.4 golden sweeps: the five unmodified files were compiled with
 *    a stand-in for the parts of `GameWorld` they read and run on seeded
 *    random values; the same seeds here must give the same lines, all of them
 *    (their count and SHA-256).
 */
class EconomyTimeEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun refused(block: () -> Unit) {
        assertThrows(MultiRegionDecodingException::class.java) { block() }
    }

    private fun overflows(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    // region 1. Source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Economy/Money.swift" to "ebdba9c7819cade3ce3fa15ec3ec0dc860866f65de1b494f75ca75ef7aad244c",
            "Economy/Assets.swift" to "16da4a2c6eebd72a82606b9f72a00607b66e8f8e819fec5e7643cfe3859eed8b",
            "Economy/Requests.swift" to "5dc878efb1ffab1b3876fdff500ac3aabfd06dd374efce10bc6bed2c5fe60bdd",
            "Time/GameCalendar.swift" to "0956533ae3bf24562eeafedaa80d0a4d826ddcc16613d6fd3ff7c45be09003e5",
            "Time/GameClock.swift" to "78d642cdd835db530a442dbbc4d9183144fb598814fff469a4390df0a395929f",
        )
        for ((path, expected) in locks) {
            val bare = swift(path).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$path changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare))
        }
    }

    /** The stretch of Accounts.swift the year's statement comes from, which has no port of its own. */
    @Test
    fun theYearsStatementReadsWhatSwiftReads() {
        val accounts = swift("Economy/Accounts.swift")
        val summary = accounts.substringAfter("public struct FinanceSummary").substringBefore("/// The company's accounts")
        val report = accounts.substringAfter("public func report(_ period").substringBefore("static func floorDivide")
        val codable = accounts.substringAfter("extension FinanceSummary: Codable").substringBefore("extension DayAccount: Codable")
        val bare = (summary + report + codable).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals("8955b7507b95fca80dea461e2522f501a5508a36fccf94cd36ed7b60d845248a", sha256(bare))
    }

    @Test
    fun constantsAndEnumsMatchSwift() {
        val assets = swift("Economy/Assets.swift")
        val accounts = swift("Economy/Accounts.swift")
        val requests = swift("Economy/Requests.swift")
        val operations = swift("Economy/Operations.swift")
        val trains = swift("Railway/TrainLength.swift")

        fun cases(source: String, header: String): List<String> =
            Regex("""^\s*case (\w+)$""", RegexOption.MULTILINE).findAll(source.substringAfter(header).substringBefore("public var "))
                .map { it.groupValues[1] }.toList()
        assertEquals(cases(assets, "public enum AssetClass: String"), AssetClass.entries.map { it.rawValue })
        assertEquals(cases(assets, "public enum Kind: String"), BuildingSaleAssetKind.entries.map { it.rawValue })
        assertEquals(
            cases(requests.substringBefore("public struct CityRequest:"), "public enum CityRequestKind: String"),
            CityRequestKind.entries.map { it.rawValue },
        )
        for (kind in BuildingSaleAssetKind.entries) assertEquals(kind.rawValue, kind.lifeDays, kind.assetClass.lifeDays)

        assertTrue(assets.contains("public static let bookYearDays: Int64 = ${AssetClass.BOOK_YEAR_DAYS}"))
        assertTrue(assets.contains("public static let keptCapitalDays = keptDays"))
        assertTrue(accounts.contains("public static let keptDays = ${AssetsEngine.KEPT_CAPITAL_DAYS}"))
        assertTrue(assets.contains("public static let keptYears = ${AssetsEngine.KEPT_YEARS}"))
        assertTrue(assets.contains("public static let maximumAssetCost: Int64 = GameWorld.maximumAccrued"))
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50") && operations.contains("static let maximumBalance: Int64 = 1 << 62"))
        assertTrue(accounts.contains("public static let maximumLoan: Money = 1_500_000_000"))
        assertEquals(1_500_000_000L, AssetsEngine.MAXIMUM_LOAN.amount)
        assertTrue(trains.contains("public static let minimumCars = ${AssetsEngine.MINIMUM_CARS}"))
        assertTrue(trains.contains("public static let maximumCars = ${AssetsEngine.MAXIMUM_CARS}"))

        assertTrue(requests.contains("public static let startingTrust = ${CityRequests.STARTING_TRUST}"))
        assertTrue(requests.contains("public static let maximumTrust = ${CityRequests.MAXIMUM_TRUST}"))
        assertTrue(requests.contains("public static let maximumOffers = ${CityRequests.MAXIMUM_OFFERS}"))
        assertTrue(requests.contains("public static let keptResults = ${CityRequests.KEPT_RESULTS}"))
        assertTrue(requests.contains("public static let reach = Land.catchmentRadius"))
        assertTrue(swift("City/Land.swift").contains("public static let catchmentRadius: Int64 = 51_200"))
        assertEquals(51_200L, CityRequests.REACH)
        assertTrue(swift("City/LandDemand.swift").contains("static let upgradesPerStation = ${CityRequestsEngine.UPGRADES_PER_STATION}"))
        assertTrue(swift("Passenger/Tourism.swift").contains("static let maximumSouvenirLevel = ${CityRequestsEngine.MAXIMUM_SOUVENIR_LEVEL}"))
        assertTrue(swift("Freight/Freight.swift").contains("static let floorPerTon: Int64 = ${CityRequestsEngine.FLOOR_PER_TON}"))
        assertTrue(swift("City/Building.swift").contains("static let floorArea: Int64 = 1_536"))
        assertTrue(accounts.contains("case monthlySubsidy") && accounts.contains("case subsidy"))

        val calendar = swift("Time/GameCalendar.swift")
        assertTrue(calendar.contains("firstRealYear: Int64 = ${GameCalendar.FIRST_REAL_YEAR}"))
        assertTrue(calendar.contains("commonYearDays: Int64 = ${GameCalendar.COMMON_YEAR_DAYS}"))
        assertTrue(calendar.contains("longestYearDays: Int64 = ${GameCalendar.LONGEST_YEAR_DAYS}"))
        val speeds = Regex("""case \.(\w+): (\d+)""").findAll(swift("Time/GameClock.swift").substringAfter("var tenthsPerTick"))
            .associate { it.groupValues[1] to it.groupValues[2].toLong() }
        assertEquals(speeds, GameSpeed.entries.associate { it.rawValue to it.tenthsPerTick })
    }

    // endregion

    // region 2. Money

    @Test
    fun moneyReadsAtTheScaleOfTheSaveAndRefusesWhatWouldNotFit() {
        fun read(amount: Long, scale: Long) = MoneyEngine.fromJson(JsonValue.Number(amount), scale)
        assertEquals(Money(-60_600L), read(-20_200L, 3L))
        assertEquals(Money(Long.MAX_VALUE / 3L * 3L), read(Long.MAX_VALUE / 3L, 3L))
        refused { read(Long.MAX_VALUE / 3L + 1L, 3L) }
        refused { read(Long.MIN_VALUE / 3L - 1L, 3L) }
        assertEquals(Money(Long.MAX_VALUE), MoneyEngine.fromJson(JsonValue.Number(Long.MAX_VALUE)))
        refused { MoneyEngine.fromJson(JsonValue.Text("1")) }
        assertEquals(Money(5L), Money(2L) + Money(3L))
        assertTrue(Money(-1L) < Money.ZERO)
        overflows { Money(Long.MAX_VALUE) + Money(1L) }
        overflows { Money(Long.MIN_VALUE) - Money(1L) }
    }

    // endregion

    // region 2. Calendar and clock

    @Test
    fun dayZeroIsTheFirstOfJanuary2026AndAMonday() {
        assertEquals(GameCalendarDate(0L, 1, 1), GameCalendar.date(ofDay = 0L))
        assertEquals(20_454L, GameCalendar.EPOCH)
        assertEquals(0L, GameCalendar.daysFromCivil(1970L, 1L, 1L))
        assertEquals("a Monday", 1, GameHolidayCalendar.weekday(0L))
        assertEquals(GameCalendarDate(-1L, 12, 31), GameCalendar.date(ofDay = -1L))
        assertEquals(-1L, GameCalendar.monthIndex(ofDay = -1L))
        assertEquals(364L, GameCalendar.dayOfYear(-1L))
        assertEquals(-365L, GameCalendar.firstDay(ofYear = -1L))
    }

    @Test
    fun leapYearsHaveA29February() {
        // 2028 is game year 2; 2100 (74) is common and 2400 (374) leap.
        assertEquals(listOf(false, false, true, false), (0L..3L).map(GameCalendar::isLeap))
        assertFalse(GameCalendar.isLeap(74L))
        assertTrue(GameCalendar.isLeap(374L))
        assertEquals(29, GameCalendar.daysInMonth(2, 2L))
        assertEquals(366L, GameCalendar.daysInYear(2L))
        val leapDay = GameCalendar.day(2L, 2, 29)
        assertEquals(730L + 59L, leapDay)
        assertEquals(GameCalendarDate(2L, 2, 29), GameCalendar.date(ofDay = leapDay))
        assertEquals("on to a common year", GameCalendarDate(3L, 2, 28), GameCalendar.date(ofDay = GameCalendar.dayPlusYears(leapDay, 1L)))
        assertEquals("on to a leap year", GameCalendarDate(6L, 2, 29), GameCalendar.date(ofDay = GameCalendar.dayPlusYears(leapDay, 4L)))
        assertEquals("29 February of a common year runs on", GameCalendar.day(0L, 3, 1), GameCalendar.day(0L, 2, 29))
        assertEquals("the day before the first runs back", GameCalendar.day(0L, 2, 28), GameCalendar.day(0L, 3, 0))
        assertEquals(GameCalendar.day(2L, 2, 29), GameCalendar.lastDay(ofMonth = 2, year = 2L))
    }

    @Test
    fun theCalendarAgreesWithTheHolidaysCalendar() {
        for (day in -200_000L..200_000L step 7L) {
            val date = GameCalendar.date(ofDay = day)
            assertEquals(GameHolidayCalendar.dateOfDay(day), date)
            assertEquals(day, GameCalendar.day(date))
        }
    }

    @Test
    fun theCalendarThrowsWhereSwiftTraps() {
        overflows { GameCalendar.date(ofDay = Long.MAX_VALUE) }
        overflows { GameCalendar.isLeap(Long.MAX_VALUE) }
        overflows { GameCalendar.firstDay(ofYear = Long.MAX_VALUE / 100L) }
        overflows { GameCalendar.firstDayOfMonthIndex(Long.MIN_VALUE) }
        // The lowest day still has a date: its 400 years begin within a `Long`.
        assertTrue(GameCalendar.year(ofDay = Long.MIN_VALUE) < -25_000_000_000_000_000L)
    }

    @Test
    fun gameMinutesRoundDownAlsoBeforeTheFirstSecond() {
        assertEquals(-1L, GameTime(-1L).minute)
        assertEquals(59L, GameTime(-1L).secondOfMinute)
        assertTrue(GameTime(-60L).isWholeMinute)
        assertEquals("no overflow at the lowest time", 52L, GameTime(Long.MIN_VALUE).secondOfMinute)
        assertEquals(GameTime(-120L), GameTime.ofMinutes(-2L))
        overflows { GameTime.ofMinutes(Long.MAX_VALUE / 60L + 1L) }
    }

    @Test
    fun theClockCarriesTenthsAndRemembersItsSpeed() {
        var clock = GameClock(speed = GameSpeed.X1)
        clock = clock.advance(9L)!!
        assertEquals(0L, clock.now.seconds)
        assertEquals(9L, clock.pendingTenths)
        // A pause and faster speeds leave the tenths as they are.
        clock = clock.pause().advance(Long.MAX_VALUE)!!
        assertEquals(9L, clock.pendingTenths)
        assertEquals(GameSpeed.X1, clock.runningSpeed)
        clock = clock.resume().advance(1L)!!
        assertEquals(1L, clock.now.seconds)
        assertEquals(0L, clock.pendingTenths)
        assertEquals(GameSpeed.NORMAL, GameClock().resume().speed)
        assertEquals(GameSpeed.FAST, GameClock(speed = GameSpeed.FAST).setSpeed(GameSpeed.PAUSED).resume().speed)
        assertEquals(601L, clock.setSpeed(GameSpeed.FAST).advance(1L)!!.now.seconds)
        assertThrows(IllegalArgumentException::class.java) { clock.advance(-1L) }
    }

    @Test
    fun theClockRefusesTimeThatWouldNotFit() {
        val late = GameClock(now = GameTime(Long.MAX_VALUE - 60L), speed = GameSpeed.NORMAL)
        assertEquals(Long.MAX_VALUE, late.advance(1L)!!.now.seconds)
        assertNull(late.advance(2L))
        assertNull(late.basicSteps(Long.MAX_VALUE))
        // Every tick there is, at a tenth of a second each, still fits: only the seconds must.
        assertEquals(GameClockSteps(Long.MAX_VALUE / 10L, 7L), GameClock(speed = GameSpeed.X1).basicSteps(Long.MAX_VALUE))
        overflows { late.advanceBasicSteps(61L) }
    }

    // endregion

    // region 2. Assets

    private fun track(owner: Long, cost: Long, days: Long = 0L, depreciation: Long = 0L) =
        AssetRecord(BuildingSaleAssetKind.TRACK, owner, acquired = GameTime.ZERO, cost = Money(cost), depreciation = Money(depreciation), days = days)

    @Test
    fun depreciationIsStraightLineToNothing() {
        // 7,200 days: a cost of 7,201 cents is a cent a day and two on the last.
        var record = track(1L, 7_201L)
        var charged = 0L
        repeat(7_199) {
            val down = record.depreciateOneDay()
            assertEquals(1L, down.charge.amount)
            charged += down.charge.amount
            record = down.record
        }
        val last = record.depreciateOneDay()
        assertEquals(2L, last.charge.amount)
        assertEquals(Money.ZERO, last.record.bookValue)
        assertEquals(7_201L, charged + 2L)
        assertEquals("no day past its life is counted", AssetWriteDown(last.record, Money.ZERO), last.record.depreciateOneDay())
        val land = AssetRecord(BuildingSaleAssetKind.MAP_TILE, 0L, acquired = GameTime.ZERO, cost = Money(500L))
        assertEquals("land is never written down", AssetWriteDown(land, Money.ZERO), land.depreciateOneDay())
    }

    @Test
    fun aPartACentAheadWaitsForItsSchedule() {
        val ahead = track(1L, 7_200L, days = 10L, depreciation = 12L)
        val first = ahead.depreciateOneDay()
        assertEquals(Money.ZERO, first.charge)
        assertEquals(11L, first.record.days)
        assertEquals(Money.ZERO, first.record.depreciateOneDay().charge)
        assertEquals(Money(1L), first.record.depreciateOneDay().record.depreciateOneDay().charge)
    }

    @Test
    fun splittingAndSellingKeepEveryCent() {
        val world = AssetsWorld(accounts = AssetsAccounts(assets = listOf(track(4L, 1_001L, days = 9L, depreciation = 101L))))
        val parts = AssetsEngine.splitTrackAsset(world, 4L, first = 7L to 1L, second = 8L to 2L).accounts.assets
        assertEquals(listOf(track(7L, 333L, 9L, 33L), track(8L, 668L, 9L, 68L)), parts)

        val building = AssetRecord(BuildingSaleAssetKind.BUILDING, 1L, acquired = GameTime.ZERO, cost = Money(900L), depreciation = Money(100L))
        val company = AssetsWorld(economy = GameEconomy(Money(50L)), accounts = AssetsAccounts(assets = listOf(building)))
        val sold = AssetsEngine.sellAsset(company, BuildingSaleAssetKind.BUILDING, 1L, Money(1_000L))
        assertEquals(Money(1_050L), sold.economy.balance)
        assertEquals(BuildingSaleCapitalDay(0L, saleProceeds = Money(1_000L), saleBookValue = Money(800L)), sold.accounts.capitalDays.single())
        val free = AssetsEngine.sellAsset(company.copy(accounts = company.accounts.copy(managed = false)), BuildingSaleAssetKind.BUILDING, 1L, Money(1_000L))
        assertEquals("free play is paid nothing, but the record goes", Money(50L), free.economy.balance)
        assertTrue(free.accounts.assets.isEmpty() && free.accounts.capitalDays.isEmpty())
    }

    @Test
    fun carsComeOffTheLatestRecordFirst() {
        fun cars(count: Long, cost: Long) = AssetRecord(BuildingSaleAssetKind.CARS, 1L, cars = count, acquired = GameTime.ZERO, cost = Money(cost))
        val world = AssetsWorld(accounts = AssetsAccounts(assets = listOf(cars(3L, 100L), cars(2L, 900L))))
        val left = AssetsEngine.removeCarAssets(world, train = 1L, count = 3L)
        assertEquals("a third of the first, rounded down", listOf(cars(2L, 67L)), left.accounts.assets)
        assertEquals(Money(933L), left.accounts.capitalDays.single().writeOff)
    }

    /** Decision 2172: what an extension cost is written down evenly, neither in a lump nor never. */
    @Test
    fun anExtensionMakesTheTrackAsMuchYounger() {
        fun extended(days: Long, depreciation: Long): AssetsWorld {
            val world = AssetsWorld(accounts = AssetsAccounts(assets = listOf(track(1L, 720_000L, days, depreciation))))
            return AssetsEngine.extendTrackAsset(world, 1L, Money(720_000L))
        }

        fun charges(world: AssetsWorld, nights: Int): Set<Long> {
            var record = world.accounts.assets.single()
            val seen = HashSet<Long>()
            repeat(nights) { record = record.depreciateOneDay().also { down -> seen += down.charge.amount }.record }
            assertEquals("all of it by the end of a life", Money.ZERO, record.bookValue)
            assertEquals(7_200L, record.days)
            return seen
        }

        val half = extended(3_600L, 360_000L)
        assertEquals(track(1L, 1_440_000L, 1_800L, 360_000L), half.accounts.assets.single())
        assertEquals("100 a night for the old part and 100 for the new", setOf(200L), charges(half, 5_400))
        val worn = extended(7_200L, 720_000L)
        assertEquals(track(1L, 1_440_000L, 3_600L, 720_000L), worn.accounts.assets.single())
        assertEquals(setOf(200L), charges(worn, 3_600))
        assertEquals(Money(720_000L), worn.accounts.capitalDays.single().capitalSpending)
        val full = half.copy(accounts = half.accounts.copy(assets = half.accounts.assets + track(2L, AssetsEngine.MAXIMUM_ASSET_COST - 1_440_000L)))
        assertEquals("no room on the books: as it was", full.accounts.assets, AssetsEngine.extendTrackAsset(full, 1L, Money(5L)).accounts.assets)
    }

    @Test
    fun capitalMovementsAreKeptInOrderForTwoYearsAndStopAtTheMost() {
        fun AssetsAccounts.borrow(day: Long, amount: Long) = bookCapital(day) { it.copy(borrowed = it.borrowed + Money(amount)) }
        val accounts = AssetsAccounts().borrow(5L, 1L).borrow(3L, 2L).borrow(5L, 4L)
        assertEquals(listOf(3L to 2L, 5L to 5L), accounts.capitalDays.map { it.day to it.borrowed.amount })
        assertEquals("732 days back are gone", listOf(5L, 735L), accounts.borrow(735L, 1L).capitalDays.map { it.day })
        assertEquals(1L shl 50, AssetsAccounts().borrow(0L, 1L shl 50).borrow(0L, 9L).capitalDays.single().borrowed.amount)
    }

    @Test
    fun aYearClosesOnceOnItsLastDayAndBalances() {
        val day = GameCalendar.lastDay(ofMonth = 12, year = 2L)
        assertEquals("a leap year", 1_095L, day)
        val world = AssetsWorld(
            economy = GameEconomy(Money(70_000_000L)),
            accounts = AssetsAccounts(
                assets = listOf(track(1L, 7_200L, days = 1L, depreciation = 1L)),
                days = listOf(AssetsDayAccount(day, fareRevenue = Money(50_000_000L)), AssetsDayAccount(day - 366L, fareRevenue = Money(9L))),
                loan = Money(30_000_000L),
            ),
            clock = GameTime(day * 86_400L),
            annualTaxes = true,
            edges = listOf(1L),
        )
        assertEquals("not a year's last day", world, AssetsEngine.closeYear(world, day - 1L))
        val closed = AssetsEngine.closeYear(world, day)
        val statement = closed.accounts.years.single()
        assertEquals(2L, statement.year)
        assertEquals("the day of the year before is not in it", Money(50_000_000L), statement.income.fareRevenue)
        // NT$500,000: a fifth is 100,000, under half of what is above 120,000.
        assertEquals(Money(10_000_000L), statement.incomeTaxAssessed)
        assertEquals(Money(10_000_000L), statement.closing.taxPayable)
        assertEquals(Money(40_000_000L), statement.afterTaxProfit)
        val sheet = statement.closing
        assertEquals(sheet.totalAssets, sheet.loan + sheet.termLoans + sheet.taxPayable + sheet.equity)
        assertEquals(Money(30_007_199L), sheet.equity)
        assertEquals("closed once", closed, AssetsEngine.closeYear(closed, day))
        assertNull(AssetsEngine.problem(closed))
        assertNull(AssetsEngine.closeYear(world.copy(annualTaxes = false), day).accounts.years.single().incomeTaxAssessed)
    }

    @Test
    fun assetsWithoutARecordAreCounted() {
        val world = AssetsWorld(
            accounts = AssetsAccounts(assets = listOf(track(1L, 5L))),
            edges = listOf(1L, 2L), stations = listOf(AssetsStation(1L)), trains = listOf(AssetsTrain(1L, 4L)),
        )
        assertEquals(3, AssetsEngine.unrecordedAssetCount(world))
    }

    // endregion

    // region 2. The city's requests

    private val opening = CityRequestsStation(1L, CityPlanPoint(5L, 5L), dailyTrips = 1_000L)

    private fun inHand(id: Long, kind: CityRequestKind = CityRequestKind.STATION_RIDERS, target: Long = 1_400L, days: Long = 60L, accepted: Long = 0L) =
        CityRequest(
            id = id, kind = kind, station = if (kind == CityRequestKind.STATION_RIDERS) 1L else null, baseline = 1_000L, target = target,
            reward = Money(60_000_000L), days = days, offeredDay = 0L, acceptedDay = accepted,
        )

    private fun city(requests: CityRequests, day: Long = 0L) =
        CityRequestsWorld(requests = requests, clock = GameTime(day * 86_400L), stations = listOf(opening))

    private fun midnight(world: CityRequestsWorld, day: Long) =
        CityRequestsEngine.judgeCityRequests(world, endingWith = day, time = GameTime(day * 86_400L + 86_340L))

    @Test
    fun trustSetsHowManyRequestsMayBeInHand() {
        assertEquals(listOf(1L, 1L, 2L, 2L, 3L, 3L), (0L..5L).map(CityRequests::capacity))
        val offer = inHand(3L).copy(acceptedDay = null)
        val full = city(CityRequests(1u, trust = 1L, offers = listOf(offer), active = listOf(inHand(1L)), nextID = 4L), day = 7L)
        assertEquals(CityRequestsOutcome.LimitReached(1L), CityRequestsEngine.acceptRequest(full, 3L))
        assertEquals(CityRequestsOutcome.UnknownRequest(9L), CityRequestsEngine.acceptRequest(full, 9L))
        assertEquals(CityRequestsOutcome.NotEnabled, CityRequestsEngine.acceptRequest(CityRequestsWorld(), 3L))
        val trusted = full.copy(requests = full.requests!!.copy(trust = 2L))
        val taken = (CityRequestsEngine.acceptRequest(trusted, 3L) as CityRequestsOutcome.Done).world.requests!!
        assertTrue(taken.offers.isEmpty())
        assertEquals("measured as it is taken", inHand(3L, accepted = 7L).copy(progress = 1_000L), taken.active.last())
        assertEquals(66L, taken.active.last().deadline)
    }

    @Test
    fun decliningAnOfferIsFreeAndGivingUpCostsAStar() {
        val offer = inHand(2L).copy(acceptedDay = null)
        val world = city(CityRequests(1u, trust = 0L, offers = listOf(offer), active = listOf(inHand(1L)), nextID = 3L))
        val declined = (CityRequestsEngine.declineRequest(world, 2L) as CityRequestsOutcome.Done).world.requests!!
        assertTrue(declined.offers.isEmpty() && declined.results.isEmpty())
        val given = (CityRequestsEngine.declineRequest(world, 1L) as CityRequestsOutcome.Done).world.requests!!
        assertFalse(given.results.single().succeeded)
        assertEquals("never below nothing", 0L, given.trust)
        assertEquals(CityRequestsOutcome.UnknownRequest(8L), CityRequestsEngine.declineRequest(world, 8L))
    }

    @Test
    fun aRequestLapsesAfterItsLastDay() {
        // Accepted on day 0 with 60 days: day 59 is its last.
        val world = city(CityRequests(1u, trust = 3L, active = listOf(inHand(1L)), nextID = 2L))
        assertEquals(1, midnight(world, 57L).world.requests!!.active.size)
        val lapsed = midnight(world, 59L).world.requests!!
        assertTrue(lapsed.active.isEmpty())
        assertEquals(CityRequestResult(inHand(1L).copy(progress = 1_000L), succeeded = false, day = 59L), lapsed.results.single())
        assertEquals(2L, lapsed.trust)
        assertEquals(Money.ZERO, lapsed.owed)
        // Taken after midnight, before the day before was settled: kept.
        val early = city(CityRequests(1u, active = listOf(inHand(1L, target = 1L, accepted = 60L)), nextID = 2L))
        assertEquals(early.requests!!.active, midnight(early, 59L).world.requests!!.active)
    }

    @Test
    fun aRequestMetIsPaidOnTheFirstOfTheNextMonth() {
        val world = city(CityRequests(1u, trust = 5L, active = listOf(inHand(1L, target = 1_000L)), nextID = 2L))
            .copy(lines = listOf(CityRequestsLine(isFreight = false, stationsCalled = setOf(1L))))
        val met = midnight(world, 10L)
        assertNull(met.row)
        assertEquals(Money(60_000_000L), met.world.requests!!.owed)
        assertEquals("five stars at most", 5L, met.world.requests.trust)
        assertNull("30 January is no month's end", midnight(met.world, 29L).row)
        val paid = midnight(met.world, 30L)
        assertEquals(CityRequestsLedgerRow(GameTime(30L * 86_400L + 86_340L), Money(60_000_000L), 30L), paid.row)
        assertEquals(Money(60_000_000L), paid.world.economy.balance)
        assertEquals(Money.ZERO, paid.world.requests!!.owed)
        assertEquals(Money(60_000_000L), paid.world.requests.paid)
        val offer = paid.world.requests.offers.single()
        assertEquals("February's offer", CityRequestKind.STATION_RIDERS to 31L, offer.kind to offer.offeredDay)
    }

    @Test
    fun aMonthOffersAtMostThreeOfDifferentKinds() {
        val land = (0 until 20).flatMap { row -> (0 until 20).map { CityLandCell(row, it, CityLandUse.RESIDENTIAL, 40L, 10L) } }
        val far = CityPlanPoint(900_000L, 900_000L)
        val sight = CityRequestsSight(1L, far, expected = { 100L })
        val near = CityPlanPoint(400_000L, 40_000L)
        val world = CityRequestsWorld(
            stations = listOf(CityRequestsStation(1L, near, dailyTrips = 1_000L)),
            lines = listOf(CityRequestsLine(isFreight = false, stationsCalled = setOf(1L))),
            land = land, days = listOf(GameGoalDay(0L, 400L)), shortOfMaterials = listOf(1L), sights = listOf(sight),
        )
        val seen = HashSet<CityRequestKind>()
        for (seed in 0u until 40u) {
            val offers = CityRequestsEngine.setCityRequests(world, seed).requests!!.offers
            assertEquals(3, offers.size)
            assertEquals(3, offers.distinctBy { it.kind }.size)
            assertEquals(listOf(1L, 2L, 3L), offers.map { it.id })
            for (offer in offers) {
                seen += offer.kind
                assertTrue(offer.reward <= CityRequests.MAXIMUM_REWARD)
                when (offer.kind) {
                    CityRequestKind.STATION_RIDERS -> assertEquals(1_400L to 60_000_000L, offer.target to offer.reward.amount)
                    CityRequestKind.NETWORK_RIDERS -> assertEquals(500L, offer.target)
                    // A new cell's 16 tons and two raises of 31, for a week.
                    CityRequestKind.MATERIALS -> assertEquals(546L, offer.target)
                    CityRequestKind.TOURISM -> assertEquals("three fifths of 90 days", 5_400L, offer.target)
                    CityRequestKind.NEW_STATION -> assertEquals(CityRequests.SETTLEMENT_CALLS, offer.target)
                    CityRequestKind.POPULATION -> error("No one lives near the station.")
                }
            }
        }
        assertEquals(5, seen.size)
        assertNull(CityRequestsEngine.setCityRequests(world, null).requests)
    }

    @Test
    fun aSettlementCountsItsBusiestStationOfTheDay() {
        val request = CityRequest(
            id = 1L, kind = CityRequestKind.NEW_STATION, point = CityPlanPoint(0L, 0L), baseline = 3_000L, target = 3L,
            reward = Money(100L), days = 90L, offeredDay = 0L, acceptedDay = 0L,
        )
        var world = CityRequestsWorld(
            requests = CityRequests(1u, active = listOf(request), nextID = 2L),
            stations = listOf(
                CityRequestsStation(1L, CityPlanPoint(51_200L, 0L)),
                CityRequestsStation(2L, CityPlanPoint(51_201L, 0L)),
                CityRequestsStation(3L, CityPlanPoint(0L, 9L)),
            ),
        )
        for (station in listOf(1L, 1L, 2L, 2L, 2L, 3L, 9L)) world = CityRequestsEngine.countRequestCall(world, station)
        assertEquals("800 m counts and a unit more does not", mapOf(1L to 2L, 3L to 1L), world.requests!!.active.single().callsToday)
        val judged = midnight(world, 3L).world.requests!!.active.single()
        assertEquals(2L, judged.progress)
        assertTrue("a midnight clears the day's calls", judged.callsToday.isEmpty())
    }

    /** Decision 2172: free play has no midnight, so calls of an earlier day are forgotten once managed again. */
    @Test
    fun onlyCallsBeforeTodayAreForgotten() {
        val asked = inHand(1L, CityRequestKind.NEW_STATION, target = 10L).copy(point = CityPlanPoint(0L, 0L), callsToday = mapOf(1L to 9L))
        val world = city(CityRequests(1u, active = listOf(asked, inHand(2L).copy(progress = 7L)), nextID = 3L), day = 3L)
        assertEquals("opened today", world, CityRequestsEngine.forgetEarlierRequestCalls(world, GameTime(3L * 86_400L)))
        val forgotten = world.copy(
            requests = world.requests!!.copy(active = listOf(asked.copy(callsToday = emptyMap()), world.requests.active[1])),
        )
        for (opened in listOf(null, GameTime(3L * 86_400L - 1L), GameTime(0L))) {
            assertEquals(forgotten, CityRequestsEngine.forgetEarlierRequestCalls(world, opened))
        }
        assertNull(CityRequestsEngine.forgetEarlierRequestCalls(CityRequestsWorld(), null).requests)
    }

    /** A damaged save's next ID below 1 is refused like any other mistake. */
    @Test
    fun aNextIDBelowOneIsRefused() {
        for (next in listOf(1L, 0L, -5L)) {
            val world = city(CityRequests(1u, active = listOf(inHand(1L)), nextID = next))
            assertEquals("City requests are numbered once each, below the next ID.", CityRequestsEngine.problem(world))
        }
        assertNull(CityRequestsEngine.problem(city(CityRequests(1u, active = listOf(inHand(1L)), nextID = 2L))))
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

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

        fun <T> pick(from: List<T>): T = from[int(from.size.toLong()).toInt()]
    }

    private class Digest {
        private val sha = MessageDigest.getInstance("SHA-256")
        private var count = 0

        fun add(line: String) {
            sha.update("$line\n".encodeToByteArray())
            count += 1
        }

        val result: String get() = "$count " + sha.digest().joinToString("") { "%02x".format(it) }
    }

    private fun json(value: MultiRegionEncodable): String = MultiRegionJson.encode(value)

    private fun json(values: List<MultiRegionEncodable>): String = MultiRegionJson.encode(values)

    private fun read(text: String, decode: (JsonValue) -> MultiRegionEncodable): String =
        try {
            json(decode(MultiRegionJson.parse(text)))
        } catch (_: MultiRegionDecodingException) {
            "refused"
        }

    @Test
    fun moneyAndTimeSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2164_01uL)
        val lo = Long.MIN_VALUE
        val hi = Long.MAX_VALUE
        for (scale in listOf(1L, 3L)) {
            for (a in listOf(lo, lo / 3 - 1, lo / 3, -20_200L, -1L, 0L, 1L, 20_200L, hi / 3, hi / 3 + 1, hi)) {
                digest.add("m $scale $a ${read("$a") { MoneyEngine.fromJson(it, scale) }}")
            }
        }
        val times = mutableListOf(lo, lo + 1, -86_401L, -61L, -60L, -59L, -1L, 0L, 1L, 59L, 60L, 61L, 86_399L, 86_400L, hi - 1, hi)
        repeat(2_000) { times += rng.next().toLong() }
        for (s in times) GameTime(s).let { digest.add("t $s ${it.minute} ${it.secondOfMinute} ${it.isWholeMinute}") }
        fun day(n: Long) {
            val c = GameCalendar.date(ofDay = n)
            digest.add("c $n ${c.year} ${c.month} ${c.day} ${GameCalendar.dayOfYear(n)} ${GameCalendar.monthIndex(ofDay = n)} ${GameCalendar.day(c)}")
        }
        for (n in -150_000L..400_000L) day(n)
        for (y in -500L until 1_200L) {
            digest.add("y $y ${GameCalendar.isLeap(y)} ${GameCalendar.daysInYear(y)} ${GameCalendar.firstDay(ofYear = y)}")
            for (m in 1..12) {
                digest.add("n ${GameCalendar.daysInMonth(m, y)} ${GameCalendar.lastDay(ofMonth = m, year = y)} ${GameCalendar.firstDayOfMonthIndex(12 * y + m - 1)}")
            }
        }
        repeat(20_000) {
            day(rng.int(1L shl 51) - (1L shl 50))
            val small = rng.int(800_000L) - 200_000L
            val years = rng.int(10_001L) - 5_000L
            digest.add("p $small $years ${GameCalendar.dayPlusYears(small, years)}")
            val year = rng.int(3_000L) - 1_000L
            val month = (1L + rng.int(12L)).toInt()
            val dayOfMonth = rng.int(150L).toInt() - 60
            digest.add("o ${GameCalendar.day(year, month, dayOfMonth)}")
        }
        var clock = GameClock()
        val speeds = GameSpeed.entries
        for (i in 0 until 6_000) {
            var note = ""
            fun run() {
                val ticks = if (rng.int(10L) == 0L) hi - rng.int(1_000L) else rng.int(400L)
                note = clock.basicSteps(ticks)?.let { "${it.seconds} ${it.pendingTenths}" } ?: "overflow"
                clock.advance(ticks)?.let { clock = it } ?: run { note += " refused" }
            }
            when (rng.int(8L)) {
                0L -> clock = clock.pause()
                1L -> clock = clock.resume()
                2L, 3L -> clock = clock.setSpeed(rng.pick(speeds))
                4L -> if (rng.int(20L) == 0L) {
                    val near = rng.int(5_000L)
                    clock = GameClock(GameTime(hi - near), rng.pick(speeds))
                } else {
                    run()
                }
                5L -> if (rng.int(20L) == 0L) {
                    val at = rng.int(1L shl 40) - (1L shl 39)
                    clock = GameClock(GameTime(at), rng.pick(speeds))
                } else {
                    run()
                }
                else -> run()
            }
            digest.add("k $i $note ${json(clock)} ${clock.isPaused} ${clock.runningSpeed.rawValue}")
        }
        val names = speeds.map { it.rawValue } + "warp"
        for (a in names) for (b in names) for (t in listOf("", "null", "-1", "0", "9", "10")) {
            val pending = if (t.isEmpty()) "" else ",\"pendingTenths\":$t"
            digest.add("j " + read("{\"now\":-7,\"speed\":\"$a\",\"resumeSpeed\":\"$b\"$pending}", GameClock::fromJson))
        }
        assertEquals("640523 a5537ab39ddc0ae10b5e484fcf23ea93344d12d17e1c78f9cd966fc137cd254f", digest.result)
    }

    /** The kinds there were when Swift worked the sweep's digest out; decision 1854's two are in UndergroundLedgerEngineTest. */
    private val assetKinds = BuildingSaleAssetKind.entries - setOf(BuildingSaleAssetKind.UNDERGROUND_MALL, BuildingSaleAssetKind.VERTICAL_LINK)

    private fun genAssets(rng: SplitMix64): AssetsWorld {
        val balance = rng.int(1_000_000_000L) - 500_000_000L
        val unlimited = rng.int(5L) == 0L
        val managed = rng.int(6L) != 0L
        val annualTaxes = rng.bool()
        val modifiers = if (rng.int(6L) == 0L) WorldRuleModifiers.SANDBOX else WorldRuleModifiers.STANDARD
        val day = rng.int(1_500L)
        val second = rng.int(86_400L)
        val edges = (1L..1L + rng.int(8L)).toList()
        val stations = (1L..1L + rng.int(5L)).map { id ->
            val commerce = rng.int(4L).toInt()
            val steps = rng.int(3L).toInt()
            AssetsStation(id, commerce.takeIf { it != 0 }, steps.takeIf { it != 0 })
        }
        val trains = (1L..1L + rng.int(4L)).map { AssetsTrain(it, 1L + rng.int(16L)) }
        val placed = (1L..rng.int(4L)).map { AssetsPlacedBuilding(it, Money(rng.int(5_000_000L) * 100L)) }
        val attractions = if (rng.bool()) (1L..rng.int(4L)).map { AssetsAttraction(it, rng.int(3L).toInt()) } else null
        val lines = (1L..rng.int(3L)).toList()
        val columns = 1L + rng.int(6L)
        val owned = if (rng.bool()) {
            (0L until 3L).flatMap { row -> (0L until columns).filter { rng.int(3L) != 0L }.map { row to it } }.toSet()
        } else {
            null
        }
        val loan = 30_000_000L * rng.int(51L)
        val term = rng.int(1_000_000_000L)
        return AssetsWorld(
            economy = GameEconomy(Money(balance), unlimitedFunds = unlimited),
            accounts = AssetsAccounts(
                managed = managed, loan = Money(loan), termLoansPrincipal = if (term % 2L == 0L) Money(term) else Money.ZERO,
                incomeTaxPayable = Money(rng.int(1_000_000L)), houseTaxPayable = Money(rng.int(1_000_000L)), landTaxPayable = Money(rng.int(1_000_000L)),
            ),
            clock = GameTime(day * 86_400L + second), annualTaxes = annualTaxes, ruleModifiers = modifiers, edges = edges, stations = stations,
            trains = trains, placedBuildings = placed, attractions = attractions, lines = lines, mapTileColumns = columns, ownedTiles = owned,
        )
    }

    private fun genDay(rng: SplitMix64, day: Long) = AssetsDayAccount(
        day = day,
        fareRevenue = Money(rng.int(90_000_000L)), operatingCost = Money(rng.int(9_000_000L)), maintenanceCost = Money(rng.int(9_000_000L)),
        energyCost = Money(rng.int(9_000_000L)), staffCost = Money(rng.int(9_000_000L)), interestCost = Money(rng.int(900_000L)),
        propertyRevenue = Money(rng.int(3L) * 1_000L), propertyCost = Money(rng.int(3L) * 900L), taxCost = Money(rng.int(3L) * 700L),
        freightRevenue = Money(rng.int(3L) * 5_000L), exportRevenue = Money(rng.int(3L) * 1_100L), storageRent = Money(rng.int(3L) * 1_300L),
    )

    private fun dumpAssets(world: AssetsWorld): String {
        val sheet = AssetsEngine.balanceSheet(world)
        val accounts = world.accounts
        return "${json(accounts.assets)} ${json(accounts.capitalDays)} ${json(accounts.years)} ${world.economy.balance.amount} ${json(sheet)} " +
            "${AssetClass.entries.joinToString(",") { "${sheet[it].bookValue.amount}" }} ${sheet.fixedAssets.amount} ${sheet.totalAssets.amount} " +
            "${sheet.equity.amount} ${accounts.totalAssetCost} ${accounts.retainedEarnings(through = 3L).amount} " +
            "${AssetsEngine.unrecordedAssetCount(world)} ${AssetsEngine.problem(world) ?: "ok"}"
    }

    private fun AssetsWorld.withAccounts(change: (AssetsAccounts) -> AssetsAccounts) = copy(accounts = change(accounts))

    /** A world whose every asset has its records, all within bounds. */
    private fun cleanAssets(rng: SplitMix64): AssetsWorld {
        val world = genAssets(rng).withAccounts { it.copy(managed = true) }
        val today = world.today
        val records = mutableListOf<AssetRecord>()
        fun record(kind: BuildingSaleAssetKind, owner: Long, cars: Long = 0L) {
            val life = kind.assetClass.lifeDays
            val acquired = GameTime(world.clock.seconds - rng.int(80_000L))
            val cost = Money(rng.int(900_000_000L))
            val days = if (life == 0L) 0L else rng.int(life + 1L)
            val depreciation = if (life == 0L) Money.ZERO else WorldRuleModifiers.share(cost, days, life)
            records += AssetRecord(kind, owner, cars, acquired, cost, depreciation, days)
        }
        for (edge in world.edges) record(BuildingSaleAssetKind.TRACK, edge)
        for (station in world.stations) {
            record(BuildingSaleAssetKind.STATION, station.id)
            repeat(station.commerceLevel ?: 0) { record(BuildingSaleAssetKind.STATION_COMMERCE, station.id) }
            repeat(station.expansionSteps ?: 0) { record(BuildingSaleAssetKind.STATION_EXPANSION, station.id) }
        }
        for (train in world.trains) {
            record(BuildingSaleAssetKind.TRAIN, train.id)
            if (train.cars > 1L) record(BuildingSaleAssetKind.CARS, train.id, train.cars - 1L)
        }
        for (building in world.placedBuildings) record(BuildingSaleAssetKind.BUILDING, building.id)
        for (sight in world.attractions.orEmpty()) repeat(sight.souvenir) { record(BuildingSaleAssetKind.SOUVENIR_SHOP, sight.id) }
        for (line in world.lines) record(BuildingSaleAssetKind.ACQUIRED_LINE, line)
        for ((row, column) in world.ownedTiles.orEmpty()) record(BuildingSaleAssetKind.MAP_TILE, row * world.mapTileColumns + column)
        val capital = (0L until 3L).map {
            BuildingSaleCapitalDay(today - (2L - it), repaid = Money(rng.int(1_000L)), saleProceeds = Money(rng.int(2L) * 77L))
        }
        val held = world.withAccounts { it.copy(assets = records, capitalDays = capital) }
        val year = GameCalendar.year(ofDay = today)
        val years = (0L until 2L).map {
            val fares = Money(rng.int(1_000L))
            val rent = Money(rng.int(2L) * 9L)
            val index = year - (2L - it)
            AnnualStatement(
                year = index,
                income = AssetsFinanceSummary(
                    index, fareRevenue = fares, operatingCost = Money(1L), maintenanceCost = Money(2L), energyCost = Money(3L),
                    staffCost = Money(4L), interestCost = Money(5L), storageRent = rent,
                ),
                closing = AssetsEngine.balanceSheet(held),
                incomeTaxAssessed = if (rng.bool()) Money(rng.int(500L)) else null,
            )
        }
        return held.withAccounts { it.copy(years = years) }
    }

    /** [world] with one thing wrong, or just within bounds. */
    private fun mutateAssets(world: AssetsWorld, rng: SplitMix64): AssetsWorld {
        val accounts = world.accounts
        val at = rng.int(accounts.assets.size.toLong()).toInt()
        val record = accounts.assets[at]
        val most = 1L shl 50
        fun changed(change: (AssetRecord) -> AssetRecord) =
            world.withAccounts { it.copy(assets = it.assets.mapIndexed { index, r -> if (index == at) change(r) else r }) }

        fun closing(
            cash: Long = 0L, loan: Long = 0L, term: Long = 0L, tax: Long = 0L, landCost: Long = 0L, landDepreciation: Long = 0L,
            assessed: Long = 1L, index: Long = 0L, fare: Long = 1L,
        ): AssetsWorld {
            val last = accounts.years[1]
            val sheet = last.closing.copy(
                cash = Money(cash), land = AssetClassBalance(Money(landCost), Money(landDepreciation)), loan = Money(loan),
                termLoans = Money(term), taxPayable = Money(tax),
            )
            val income = AssetsFinanceSummary(last.year + index, fareRevenue = Money(fare))
            return world.withAccounts { it.copy(years = listOf(it.years[0], AnnualStatement(last.year, income, sheet, Money(assessed)))) }
        }
        return when (rng.int(28L)) {
            0L -> world.withAccounts { it.copy(assets = it.assets + record) }
            1L -> changed { it.copy(owner = 99L) }
            2L -> changed { it.copy(owner = -1L) }
            3L -> changed { it.copy(cars = it.cars + 1L) }
            4L -> changed { it.copy(cars = 17L) }
            5L -> rng.int(2L).let { more -> changed { it.copy(days = it.kind.assetClass.lifeDays + more) } }
            6L -> changed { it.copy(days = -1L) }
            7L -> changed { it.copy(cost = Money(-1L)) }
            8L -> rng.int(2L).let { more -> changed { it.copy(depreciation = it.cost + Money(more)) } }
            9L -> changed { it.copy(depreciation = Money(-1L)) }
            10L -> rng.int(2L).let { less -> changed { it.copy(cost = Money(most - less * 900_000_000_000L)) } }
            11L -> changed { it.copy(cost = Money(Long.MAX_VALUE)) }
            12L -> world.copy(clock = GameTime(world.clock.seconds - 40_000L))
            13L -> rng.int(2L).let { later ->
                world.withAccounts { it.copy(capitalDays = it.capitalDays + BuildingSaleCapitalDay(it.capitalDays[2].day + later)) }
            }
            14L -> {
                val which = rng.int(3L).toInt()
                val amount = Money(if (rng.bool()) -1L else most + 1L)
                world.withAccounts { it.copy(capitalDays = it.capitalDays.mapIndexed { i, d -> if (i == which) d.copy(writeOff = amount) else d }) }
            }
            15L -> rng.int(2L).toInt().let { which -> world.withAccounts { it.copy(years = it.years + it.years[which]) } }
            16L -> closing(cash = most * 4096L)
            17L -> closing(cash = -most * 4096L - 1L)
            18L -> closing(loan = 1_500_000_000L + rng.int(2L))
            19L -> closing(term = most + rng.int(2L))
            20L -> closing(tax = -rng.int(2L))
            21L -> closing(landCost = 5L, landDepreciation = 5L + rng.int(2L))
            22L -> closing(assessed = -rng.int(2L))
            23L -> closing(index = rng.int(2L))
            24L -> closing(fare = most + rng.int(2L))
            25L -> world.copy(trains = world.trains.mapIndexed { i, train -> if (i == 0) train.copy(cars = train.cars - 1L) else train })
            26L -> accounts.years[1].let { last ->
                val next = AnnualStatement(last.year + 1L + rng.int(3L), last.income, last.closing)
                world.withAccounts { it.copy(years = it.years + next) }
            }
            else -> AssetRecord(rng.pick(assetKinds), 1L, acquired = GameTime.ZERO, cost = Money(100L)).let { more ->
                world.withAccounts { it.copy(assets = it.assets + more) }
            }
        }
    }

    @Test
    fun assetsSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2164_02uL)
        for (kind in assetKinds) digest.add("k ${kind.rawValue} ${kind.assetClass.rawValue} ${kind.assetClass.lifeDays}")
        for (kind in assetKinds) for (cost in listOf(0L, 1L, 99L, 7_201L, 123_456_789L, 1L shl 50)) {
            var record = AssetRecord(kind, 1L, acquired = GameTime.ZERO, cost = Money(cost))
            val line = StringBuilder()
            for (day in 0L..kind.assetClass.lifeDays + 1L) {
                val down = record.depreciateOneDay()
                line.append(' ').append(down.charge.amount)
                record = down.record
            }
            digest.add("l ${kind.rawValue} $cost ${record.days} ${record.depreciation.amount} ${record.bookValue.amount}$line")
        }
        for (n in 0 until 120) {
            var world = genAssets(rng)
            var next = 20L
            for (step in 0 until 45) {
                val op = rng.int(12L)
                val today = world.today
                world = when (op) {
                    0L, 1L -> {
                        val kind = rng.pick(assetKinds)
                        val owner = 1L + rng.int(4L)
                        val cars = if (kind == BuildingSaleAssetKind.CARS) 1L + rng.int(4L) else 0L
                        val cost = when (rng.int(12L)) {
                            0L -> 0L
                            1L -> (1L shl 49) + rng.int(1_000L)
                            else -> rng.int(1_000_000_000L)
                        }
                        AssetsEngine.acquireAsset(world, kind, owner, cars, Money(cost))
                    }
                    2L -> {
                        val edge = 1L + rng.int(8L)
                        AssetsEngine.extendTrackAsset(world, edge, Money(rng.int(100_000_000L)))
                    }
                    3L -> {
                        val kind = rng.pick(assetKinds)
                        AssetsEngine.disposeAsset(world, kind, 1L + rng.int(4L))
                    }
                    4L -> {
                        val owner = 1L + rng.int(4L)
                        AssetsEngine.sellAsset(world, BuildingSaleAssetKind.BUILDING, owner, Money(rng.int(1_000_000_000L)))
                    }
                    5L -> {
                        val edge = 1L + rng.int(8L)
                        val a = 1L + rng.int(10_000L)
                        val b = 1L + rng.int(10_000L)
                        next += 2L
                        AssetsEngine.splitTrackAsset(world, edge, next - 2L to a, next - 1L to b)
                    }
                    6L -> {
                        val train = 1L + rng.int(4L)
                        AssetsEngine.removeCarAssets(world, train, rng.int(7L))
                    }
                    7L -> {
                        val borrowed = rng.int(3L) * 30_000_000L
                        AssetsEngine.bookLoan(world, Money(borrowed), Money(rng.int(3L) * 30_000_000L))
                    }
                    8L -> {
                        val days = 1L + rng.int(400L)
                        var settled = world
                        for (day in today until today + days) {
                            settled = AssetsEngine.closeYear(AssetsEngine.depreciateAssets(settled, day), day)
                        }
                        settled.copy(clock = GameTime(world.clock.seconds + days * 86_400L))
                    }
                    9L -> {
                        val year = GameCalendar.year(ofDay = today) + rng.int(2L)
                        AssetsEngine.closeYear(world, GameCalendar.firstDay(ofYear = year) - 1L - rng.int(2L))
                    }
                    10L -> {
                        val back = rng.int(400L)
                        val day = genDay(rng, today - back)
                        world.withAccounts { it.copy(days = it.days + day) }
                    }
                    else -> {
                        val switched = if (rng.int(4L) == 0L) world.withAccounts { it.copy(managed = !it.managed) } else world
                        switched.copy(clock = GameTime(world.clock.seconds + rng.int(200L) * 86_400L))
                    }
                }
                digest.add("a $n $step $op ${dumpAssets(world)}")
            }
        }
        for (n in 0 until 1_500) {
            val world = cleanAssets(rng)
            if (n < 100) {
                digest.add("r ${dumpAssets(world)}")
                val assets = world.accounts.assets.map { AssetRecord.fromJson(it.toJson(), 3L) }
                val capital = world.accounts.capitalDays.map { AssetsEngine.capitalDayFromJson(it.toJson(), 3L) }
                val years = world.accounts.years.map { AnnualStatement.fromJson(it.toJson(), 3L) }
                digest.add("s ${json(assets)} ${json(capital)} ${json(years)}")
            }
            val before = AssetsEngine.problem(world) ?: "ok"
            digest.add("p $before | ${AssetsEngine.problem(mutateAssets(world, rng)) ?: "ok"}")
        }
        assertEquals("7170 5c8309b83664f6389501042ef33e06e924fdc46929b917b39219872012bd8e89", digest.result)
    }

    private fun genCity(rng: SplitMix64): CityRequestsWorld {
        val side = 20L + rng.int(60L)
        val bounds = CatalogWorldBounds(width = side * 4_096L - rng.int(4_096L), height = side * 4_096L)
        val cells = sortedMapOf<Long, CityLandCell>()
        val tries = 100L + rng.int(900L)
        val row0 = rng.int(side)
        val column0 = rng.int(side)
        for (i in 0L until tries) {
            val near = rng.int(3L) != 0L
            val row = if (near) minOf(side - 1L, row0 + rng.int(20L)) else rng.int(side)
            val column = if (near) minOf(side - 1L, column0 + rng.int(20L)) else rng.int(side)
            val residents = rng.int(60L)
            val jobs = rng.int(40L)
            val use = if (residents + jobs == 0L) CityLandUse.PARK else CityLandUse.RESIDENTIAL
            cells[row * side + column] = CityLandCell(row.toInt(), column.toInt(), use, residents, jobs)
        }
        val stations = (1L..rng.int(6L)).map { id ->
            val point = CityPlanPoint(x = rng.int(bounds.width), y = rng.int(bounds.height))
            val allows = rng.int(8L) != 0L
            CityRequestsStation(id, point, allows, dailyTrips = if (rng.int(5L) == 0L) null else rng.int(4_000L))
        }
        val lines = (1L..rng.int(4L)).map {
            val freight = rng.int(4L) == 0L
            CityRequestsLine(freight, stations.map { it.id }.filterTo(HashSet()) { rng.bool() })
        }
        val sights = if (rng.bool()) {
            (0L until rng.int(4L)).map { i ->
                val souvenir = rng.int(3L).toInt()
                val yesterday = rng.int(400L)
                val served = rng.bool()
                val base = rng.int(300L)
                CityRequestsSight(i + 1L, CityPlanPoint(i * 100L + 7L, 5L), souvenir, yesterday, served) { day -> base + Math.floorDiv(day, 7L) % 5L }
            }
        } else {
            null
        }
        val short = if (rng.bool()) {
            val on = rng.int(4L) != 0L
            (1L..7L).filter { rng.int(3L) == 0L }.takeIf { on }
        } else {
            null
        }
        val day = rng.int(2_000L)
        val clock = GameTime(day * 86_400L + rng.int(86_400L))
        val balance = Money(rng.int(1_000_000L))
        val economy = GameEconomy(balance, unlimitedFunds = rng.int(8L) == 0L)
        val days = if (rng.bool()) listOf(GameGoalDay(day - 1L, rng.int(3_000L))) else emptyList()
        return CityRequestsWorld(
            economy = economy, clock = clock, bounds = bounds, stations = stations, lines = lines, land = cells.values.toList(),
            days = days, shortOfMaterials = short, sights = sights,
        )
    }

    private fun place(point: CityPlanPoint?): String = point?.let { "${it.x},${it.y}" } ?: "nil"

    /** [world]'s requests with one thing wrong, or just within bounds. */
    private fun mutateRequests(world: CityRequestsWorld, rng: SplitMix64): CityRequestsWorld {
        val q = world.requests!!
        val today = world.today
        val most = 1L shl 50
        val op = rng.int(30L)
        val pick = rng.int(1L shl 30).toInt()
        fun List<CityRequest>.one(change: (CityRequest) -> CityRequest) = mapIndexed { i, r -> if (i == pick % size) change(r) else r }
        fun change(change: (CityRequest) -> CityRequest): CityRequests =
            if (q.offers.isNotEmpty() && (pick % 2 == 0 || q.active.isEmpty())) {
                q.copy(offers = q.offers.one(change))
            } else {
                q.copy(active = q.active.one(change))
            }
        val broken = when (op) {
            0L -> q.copy(trust = 6L)
            1L -> q.copy(trust = -1L)
            2L -> q.copy(offers = q.offers + q.offers.take(1))
            3L -> q.copy(nextID = if (pick % 3 == 0) -(pick % 4).toLong() else maxOf(1L, q.nextID - 1L))
            4L -> q.copy(active = q.active + q.active.take(1))
            5L -> q.copy(active = q.active.reversed())
            6L -> change { it.copy(target = 0L) }
            7L -> change { it.copy(days = 0L) }
            8L -> change { it.copy(days = 361L) }
            9L -> change { it.copy(offeredDay = today + 1L) }
            10L -> change { it.copy(reward = Money(3_000_000_100L)) }
            11L -> change { it.copy(reward = Money(-100L)) }
            12L -> change { it.copy(reward = Money(50L)) }
            13L -> change { it.copy(progress = -1L) }
            14L -> change { it.copy(progress = most + 1L) }
            15L -> change { it.copy(baseline = -1L) }
            16L -> change { it.copy(callsToday = mapOf(1L to -1L)) }
            17L -> change { it.copy(acceptedDay = it.offeredDay - 1L) }
            18L -> change { it.copy(acceptedDay = today) }
            19L -> change { it.copy(acceptedDay = null) }
            20L -> change { it.copy(kind = rng.pick(CityRequestKind.entries)) }
            21L -> change { it.copy(point = CityPlanPoint(world.bounds.width, 0L)) }
            22L -> change { it.copy(station = null) }
            23L -> change { it.copy(attraction = 1L) }
            24L -> q.copy(owed = Money(if (rng.bool()) 50L else -100L))
            25L -> q.copy(paid = Money(if (rng.bool()) most + 76L else 150L))
            26L -> q.copy(bestDayTrips = if (rng.bool()) -1L else most + 1L)
            27L -> q.copy(results = q.results + q.results.take(1).flatMap { result -> List(21) { result } })
            28L -> q.copy(active = q.active + q.active.take(1).flatMap { request -> List(4) { request } })
            else -> q
        }
        return world.copy(requests = broken)
    }

    @Test
    fun cityRequestsSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2164_03uL)
        for (trust in 0L..5L) digest.add("t $trust ${CityRequests.capacity(trust)}")
        for (kind in CityRequestKind.entries) digest.add("k ${kind.rawValue} ${CityRequests.days(kind)}")
        digest.add(
            "n ${CityRequestsEngine.DAILY_MATERIALS_NEED} ${CityRequests.REACH} ${CityRequests.MAXIMUM_REWARD.amount} " +
                "${CityRequests.reward(29_999_999L).amount} ${CityRequests.reward(40_000_000L).amount} ${CityRequests.reward(3L, floor = 5L).amount}",
        )
        for (n in 0 until 140) {
            var world = genCity(rng)
            val avoid = if (rng.bool()) listOf(CityPlanPoint(rng.int(world.bounds.width), 40_000L)) else emptyList()
            digest.add("s $n " + (CityRequestsEngine.largestUnservedSettlement(world, avoid)?.let { "${place(it.point)} ${it.people}" } ?: "nil"))
            fun text(outcome: CityRequestsOutcome, done: String): String = when (outcome) {
                is CityRequestsOutcome.Done -> done.also { world = outcome.world }
                CityRequestsOutcome.NotEnabled -> "notEnabled"
                is CityRequestsOutcome.UnknownRequest -> "unknown ${outcome.id}"
                is CityRequestsOutcome.LimitReached -> "limit ${outcome.limit}"
            }
            if (n % 40 == 0) {
                digest.add("e " + text(CityRequestsEngine.acceptRequest(world, 1L), ""))
                digest.add("e " + text(CityRequestsEngine.declineRequest(world, 1L), ""))
            }
            world = CityRequestsEngine.setCityRequests(world, rng.next().toUInt())
            digest.add("0 ${json(world.requests!!)} ${CityRequestsEngine.problem(world) ?: "ok"}")
            for (step in 0 until 130) {
                val today = world.today
                fun anID(of: List<CityRequest>): Long = if (of.isEmpty() || rng.int(8L) == 0L) rng.int(30L) else rng.pick(of).id
                var note = ""
                if (rng.int(4L) == 0L) {
                    val id = anID(world.requests!!.offers)
                    note = text(CityRequestsEngine.acceptRequest(world, id), "accepted $id")
                } else if (rng.int(20L) == 0L) {
                    val id = anID(world.requests!!.offers + world.requests!!.active)
                    note = text(CityRequestsEngine.declineRequest(world, id), "declined $id")
                }
                for (call in 0L until rng.int(60L)) world = CityRequestsEngine.countRequestCall(world, 1L + rng.int(6L))
                if (rng.int(15L) == 0L) {
                    val opened = when (rng.int(3L)) {
                        0L -> null
                        1L -> GameTime(today * 86_400L + rng.int(86_400L))
                        else -> GameTime((today - 1L) * 86_400L + rng.int(86_400L))
                    }
                    world = CityRequestsEngine.forgetEarlierRequestCalls(world, opened)
                    digest.add("f $step ${json(world.requests!!.active)}")
                }
                if (rng.int(3L) == 0L) {
                    val tons = rng.int(120L) - 5L
                    world = CityRequestsEngine.countRequestMaterials(world, tons, station = 1L + rng.int(6L))
                }
                fun change(at: Int, change: (CityRequestsStation) -> CityRequestsStation) {
                    world = world.copy(stations = world.stations.mapIndexed { i, station -> if (i == at) change(station) else station })
                }
                if (rng.int(12L) == 0L && world.stations.isNotEmpty()) {
                    val at = rng.int(world.stations.size.toLong()).toInt()
                    val trips = rng.int(3_000L)
                    change(at) { it.copy(dailyTrips = trips) }
                }
                if (rng.int(12L) == 0L && world.stations.isNotEmpty()) {
                    val at = rng.int(world.stations.size.toLong()).toInt()
                    val point = CityPlanPoint(x = rng.int(world.bounds.width), y = rng.int(world.bounds.height))
                    change(at) { it.copy(point = point) }
                }
                if (rng.int(10L) == 0L && world.stations.isNotEmpty()) {
                    world.requests!!.active.firstOrNull { it.kind == CityRequestKind.NEW_STATION }?.point?.let { asked ->
                        val point = CityPlanPoint(asked.x + rng.int(60_000L), asked.y)
                        change(0) { it.copy(point = point) }
                    }
                }
                if (rng.int(30L) == 0L) world = world.copy(sights = world.sights?.dropLast(1))
                world = world.copy(days = world.days + GameGoalDay(today, rng.int(400L) * rng.int(20L)))
                val measured = world.requests!!.active.joinToString(";") {
                    "${it.id}:${CityRequestsEngine.measure(world, it)}:${place(CityRequestsEngine.location(world, it))}:${it.deadline ?: "nil"}"
                }
                val end = if (rng.int(10L) == 0L) today - 1L else today
                val judged = CityRequestsEngine.judgeCityRequests(world, end, GameTime(end * 86_400L + 86_340L))
                world = judged.world
                digest.add(
                    "d $step $note $measured ${json(world.requests!!)} ${world.economy.balance.amount} ${judged.row?.let(::json) ?: "none"} " +
                        "${CityRequestsEngine.problem(world) ?: "ok"} ${CityRequestsEngine.cityRequest(world, 5L)?.let(::json) ?: "nil"}",
                )
                world = world.copy(clock = GameTime((today + 1L) * 86_400L + rng.int(86_400L)))
            }
            digest.add("s ${json(CityRequests.fromJson(world.requests!!.toJson(), 3L))}")
            repeat(25) { digest.add("p ${CityRequestsEngine.problem(mutateRequests(world, rng)) ?: "ok"}") }
        }
        val base = "\"id\":3,\"kind\":\"newStation\",\"target\":10,\"reward\":100,\"days\":90,\"offeredDay\":4"
        for (extra in listOf(
            "", ",\"x\":5,\"y\":6", ",\"x\":5", ",\"y\":6", ",\"x\":null,\"y\":6", ",\"station\":null", ",\"station\":7,\"attraction\":8",
            ",\"baseline\":null,\"progress\":2", ",\"callsToday\":null", ",\"callsToday\":[]", ",\"callsToday\":[[9,1],[2,3]]",
            ",\"callsToday\":[[2,1],[2,3]]", ",\"callsToday\":[[2]]", ",\"callsToday\":[[2,3,4]]", ",\"acceptedDay\":5",
        )) {
            digest.add("j " + read("{$base$extra}") { CityRequest.fromJson(it) })
        }
        for (text in listOf(
            "{\"seed\":1,\"trust\":1,\"nextID\":1}", "{\"seed\":-1,\"trust\":1,\"nextID\":1}", "{\"seed\":4294967295,\"trust\":9,\"nextID\":0}",
            "{\"seed\":4294967296,\"trust\":1,\"nextID\":1}", "{\"seed\":1,\"trust\":1}",
            "{\"seed\":1,\"trust\":1,\"nextID\":2,\"owed\":null,\"offers\":null,\"paid\":300}",
            "{\"seed\":1,\"trust\":1,\"nextID\":2,\"owed\":3074457345618258603}",
        )) {
            digest.add("j " + read(text) { CityRequests.fromJson(it) } + " " + read(text) { CityRequests.fromJson(it, 3L) })
        }
        assertEquals("23352 49c6c6e013fb3bc1717d13b62830e895f6e5b3bd3c039f2ae72973386d9280b7", digest.result)
    }

    // endregion
}
