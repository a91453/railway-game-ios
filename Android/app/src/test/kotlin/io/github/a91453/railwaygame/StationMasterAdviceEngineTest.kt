package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2131: verifies [StationMasterAdviceEngine] 1:1 against
 * `Sources/GamePresentation/StationMasterAdvice.swift`, its referenced Swift
 * helpers, and `Translations/Japanese_*.swift`.
 *
 * All Swift parser helpers are `private` with `AdviceSwift` prefixes to avoid
 * any cross-file name collisions in the shared test package.
 */
class StationMasterAdviceEngineTest {
    private val adviceSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/StationMasterAdvice.swift").readText()
    }
    private val landSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/City/Land.swift").readText()
    }
    private val landDemandSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/City/LandDemand.swift").readText()
    }
    private val worldCoordSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Geometry/WorldCoordinate.swift").readText()
    }
    private val freightSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Freight/Freight.swift").readText()
    }
    private val annualTaxesSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/AnnualTaxes.swift").readText()
    }
    private val pingxiSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/PingxiChallenge.swift").readText()
    }
    private val branchSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/BranchLineChallenge.swift").readText()
    }
    private val japaneseTable: Map<String, String> by lazy {
        val dir = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations")
        val map = HashMap<String, String>()
        dir.listFiles { f -> f.name.startsWith("Japanese_") && f.name.endsWith(".swift") }
            ?.sortedBy { it.name }
            ?.forEach { file ->
                file.forEachLine { line ->
                    if ('\t' in line && !line.trimStart().startsWith("//")) {
                        val parts = line.split('\t', limit = 2)
                        map[parts[0]] = parts[1]
                    }
                }
            }
        map
    }

    private fun adviceExtractLong(source: String, name: String): Long {
        val match = Regex("""static let $name(?::\s*Int64)?\s*=\s*(?:Money\()?([0-9_]+)""").find(source)
        assertNotNull("Constant $name missing", match)
        return match!!.groupValues[1].replace("_", "").toLong()
    }

    private fun adviceWorld(
        today: Long = 10,
        isManagementMode: Boolean = true,
        balanceCents: Long = 10_000_000,
        showsInTheRed: Boolean = false,
        edgeCount: Int = 2,
        stations: List<StationMasterStation> = listOf(
            StationMasterStation(1, "Alpha", StationMasterPlanPoint(0, 0)),
            StationMasterStation(2, "Beta", StationMasterPlanPoint(10_000, 0)),
        ),
        lines: List<StationMasterLine> = listOf(
            StationMasterLine(1, "Main", stops = listOf(1, 2), assignedTrains = listOf(1)),
        ),
        trains: List<StationMasterTrain> = listOf(StationMasterTrain(1)),
        days: List<StationMasterDayAccount> = emptyList(),
        alerts: List<StationMasterAlert> = emptyList(),
        typhoons: List<StationMasterTyphoon> = emptyList(),
        demandEvents: List<StationMasterDemandEvent> = emptyList(),
        upcomingHolidays: List<HolidayRun> = emptyList(),
        holidayReview: StationMasterHolidayReview? = null,
        fuelSpell: StationMasterFuelSpell? = null,
        annualTaxes: Boolean = false,
        incomeTaxPayableCents: Long = 0,
        houseTaxPayableCents: Long = 0,
        landTaxPayableCents: Long = 0,
        landDemand: Boolean = false,
        townGrowthPlaces: List<StationMasterTownGrowthPlace> = emptyList(),
        freightLastShortStationIds: List<Long> = emptyList(),
        landRows: Int = 0,
        landColumns: Int = 0,
        landCells: Map<Pair<Int, Int>, StationMasterLandCell> = emptyMap(),
        cityRequests: StationMasterCityRequests? = null,
        attractions: List<StationMasterAttraction>? = null,
        outsideConnections: Boolean = true,
        scenario: StationMasterScenarioState? = null,
        extensionHint: StationMasterExtensionHint? = null,
    ) = StationMasterWorldSnapshot(
        today = today,
        isManagementMode = isManagementMode,
        balanceCents = balanceCents,
        showsInTheRed = showsInTheRed,
        annualTaxes = annualTaxes,
        incomeTaxPayableCents = incomeTaxPayableCents,
        houseTaxPayableCents = houseTaxPayableCents,
        landTaxPayableCents = landTaxPayableCents,
        edgeCount = edgeCount,
        stations = stations,
        lines = lines,
        trains = trains,
        days = days,
        alerts = alerts,
        typhoons = typhoons,
        demandEvents = demandEvents,
        upcomingHolidays = upcomingHolidays,
        holidayReview = holidayReview,
        fuelSpell = fuelSpell,
        landDemand = landDemand,
        townGrowthPlaces = townGrowthPlaces,
        freightLastShortStationIds = freightLastShortStationIds,
        landRows = landRows,
        landColumns = landColumns,
        landCells = landCells,
        cityRequests = cityRequests,
        attractions = attractions,
        outsideConnections = outsideConnections,
        scenario = scenario,
        extensionHint = extensionHint,
    )

    @Test
    fun constantsMatchSwiftSources() {
        assertEquals(adviceExtractLong(adviceSwift, "shortLineStations").toInt(), StationMasterAdviceEngine.SHORT_LINE_STATIONS)
        assertEquals(adviceExtractLong(adviceSwift, "firstLineDays"), StationMasterAdviceEngine.FIRST_LINE_DAYS)
        assertEquals(adviceExtractLong(adviceSwift, "shortSteamCars").toInt(), StationMasterAdviceEngine.SHORT_STEAM_CARS)
        assertEquals(adviceExtractLong(adviceSwift, "welcomeDays"), StationMasterAdviceEngine.WELCOME_DAYS)
        assertEquals(adviceExtractLong(adviceSwift, "taxReminderDays"), StationMasterAdviceEngine.TAX_REMINDER_DAYS)
        assertEquals(adviceExtractLong(adviceSwift, "zoningCells").toInt(), StationMasterAdviceEngine.ZONING_CELLS)
        assertEquals(adviceExtractLong(worldCoordSwift, "unitsPerMetre"), StationMasterAdviceEngine.UNITS_PER_METRE)
        assertEquals(adviceExtractLong(landSwift, "cellLength"), StationMasterAdviceEngine.LAND_CELL_LENGTH)
        assertEquals(adviceExtractLong(landDemandSwift, "upgradeService"), StationMasterAdviceEngine.UPGRADE_SERVICE_PERMILLE)
        assertEquals(adviceExtractLong(freightSwift, "tonsPerCar"), StationMasterAdviceEngine.FREIGHT_TONS_PER_CAR)
        assertEquals(adviceExtractLong(annualTaxesSwift, "incomeTaxDueMonth").toInt(), StationMasterAdviceEngine.INCOME_TAX_DUE_MONTH)
        assertEquals(adviceExtractLong(annualTaxesSwift, "landTaxDueMonth").toInt(), StationMasterAdviceEngine.LAND_TAX_DUE_MONTH)
        assertEquals(400L * StationMasterAdviceEngine.UNITS_PER_METRE, StationMasterAdviceEngine.ZONING_REACH)
        assertEquals(5_000L * StationMasterAdviceEngine.UNITS_PER_METRE, StationMasterAdviceEngine.SIGHT_NEAR_RADIUS)

        assertEquals(adviceExtractLong(pingxiSwift, "ridersTarget"), StationMasterAdviceEngine.PINGXI_RIDERS_TARGET)
        assertEquals(adviceExtractLong(pingxiSwift, "profitTarget"), StationMasterAdviceEngine.PINGXI_PROFIT_TARGET_CENTS)
        val jijiBlock = branchSwift.substringAfter("enum JijiTargets").substringBefore("}")
        val neiwanBlock = branchSwift.substringAfter("enum NeiwanTargets").substringBefore("}")
        assertEquals(adviceExtractLong(jijiBlock, "riders"), StationMasterAdviceEngine.JIJI_RIDERS_TARGET)
        assertEquals(adviceExtractLong(jijiBlock, "profit"), StationMasterAdviceEngine.JIJI_PROFIT_TARGET_CENTS)
        assertEquals(adviceExtractLong(neiwanBlock, "riders"), StationMasterAdviceEngine.NEIWAN_RIDERS_TARGET)
        assertEquals(adviceExtractLong(neiwanBlock, "profit"), StationMasterAdviceEngine.NEIWAN_PROFIT_TARGET_CENTS)
    }

    @Test
    fun japaneseStringsMatchTranslationTableVerbatim() {
        assertEquals(japaneseTable["All running well. Keep it up!"], StationMasterAdviceEngine.allWellText(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["We're in the red. Raise fares, cut a train, or borrow from the bank."], StationMasterAdvice.InDebt.text(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["Welcome! Tap Build, the hammer, and lay some track to begin."], StationMasterAdvice.BuildTrack.text(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["Good track. Now add a platform on it for a station."], StationMasterAdvice.BuildStation.text(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["One station. A line needs a second one along the track."], StationMasterAdvice.BuildSecondStation.text(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["Stations ready. Open Lines and join them into a line."], StationMasterAdvice.CreateLine.text(AdvisorLanguage.JAPANESE))
        assertEquals(japaneseTable["Some riders find a scooter quicker. More trains will win them back."], StationMasterAdvice.ModeShift(1).text(AdvisorLanguage.JAPANESE))

        for (compass in StationMasterCompass.entries) {
            val en = compass.title(AdvisorLanguage.ENGLISH)
            assertEquals("Compass JA for $en", japaneseTable[en], compass.title(AdvisorLanguage.JAPANESE))
        }
        for (reason in StationMasterLineLossKind.entries) {
            val en = reason.title(AdvisorLanguage.ENGLISH)
            assertEquals("LineLossKind JA for $en", japaneseTable[en], reason.title(AdvisorLanguage.JAPANESE))
        }
        for (rating in StationMasterScenarioRating.entries) {
            val en = rating.displayName(AdvisorLanguage.ENGLISH)
            assertEquals("Rating JA for $en", japaneseTable[en], rating.displayName(AdvisorLanguage.JAPANESE))
        }
        for (festival in StationMasterFestivalKind.entries) {
            val en = festival.title(AdvisorLanguage.ENGLISH)
            assertEquals("Festival JA for $en", japaneseTable[en], festival.title(AdvisorLanguage.JAPANESE))
        }
        for (event in StationMasterDemandEventKind.entries) {
            val en = event.title(AdvisorLanguage.ENGLISH)
            assertEquals("DemandEventKind JA for $en", japaneseTable[en], event.title(AdvisorLanguage.JAPANESE))
        }
        val destinations = listOf(
            StationMasterDestination.Zoning(1),
            StationMasterDestination.Line(1),
            StationMasterDestination.Place(StationMasterPlanPoint(0, 0)),
            StationMasterDestination.Station(1),
        )
        for (dest in destinations) {
            val en = dest.actionName(AdvisorLanguage.ENGLISH)
            assertEquals("Destination JA for $en", japaneseTable[en], dest.actionName(AdvisorLanguage.JAPANESE))
        }
    }

    @Test
    fun formattersDestinationsWorryAndCheerFlags() {
        assertEquals("3★", StationMasterAdviceEngine.starsText(300))
        assertEquals("3.5★", StationMasterAdviceEngine.starsText(350))
        assertEquals("3.25★", StationMasterAdviceEngine.starsText(325))
        assertEquals("3.05★", StationMasterAdviceEngine.starsText(305))
        assertEquals("06:00", StationMasterAdviceEngine.clockText(360))
        assertEquals("01:00", StationMasterAdviceEngine.clockText(1_500))
        assertEquals("23:30", StationMasterAdviceEngine.clockText(-30))

        // Destination mapping
        assertEquals(StationMasterDestination.Zoning(3), StationMasterAdvice.ZoneNearStation(3, "A", 4).destination)
        assertEquals(StationMasterDestination.Line(2), StationMasterAdvice.LineLosing(2, "L", StationMasterLineLossKind.LOW_LOAD).destination)
        assertEquals(StationMasterDestination.Line(2), StationMasterAdvice.NoPlaceToPass(2, "L").destination)
        assertEquals(StationMasterDestination.Station(3), StationMasterAdvice.StationFull(3, "A").destination)
        assertEquals(StationMasterDestination.Station(3), StationMasterAdvice.TownGrew(3, "A", 12).destination)
        val pt = StationMasterPlanPoint(100, 200)
        assertEquals(StationMasterDestination.Place(pt), StationMasterAdvice.NewCityRequests(1, 2, 50_000, pt).destination)
        assertNull(StationMasterAdvice.NewCityRequests(1, 2, 50_000, null).destination)
        assertNull(StationMasterAdvice.BuildTrack.destination)
        assertNull(StationMasterAdvice.LineWithoutTrains(1, "L").destination)

        // isWorry / isCheer
        assertTrue(StationMasterAdvice.InDebt.isWorry)
        assertTrue(StationMasterAdvice.TaxDue(1, 5, 10, 100, enough = false).isWorry)
        assertFalse(StationMasterAdvice.TaxDue(1, 5, 10, 100, enough = true).isWorry)
        assertFalse(StationMasterAdvice.CreateLine.isWorry)
        assertTrue(StationMasterAdvice.Underserved(1, "A", 64).isWorry)
        assertFalse(StationMasterAdvice.TownGrew(1, "A", 12).isWorry)
        assertTrue(StationMasterAdvice.TownGrew(1, "A", 12).isCheer)
        assertTrue(StationMasterAdvice.GoalMet("s", 0, listOf("G", "目")).isCheer)
        assertTrue(StationMasterAdvice.ScenarioCompleted(StationMasterScenarioRating.BRONZE).isCheer)
        assertFalse(StationMasterAdvice.InDebt.isCheer)

        // Line losing text (regular + timetable + emptyRuns)
        assertEquals(
            "Main loses money, mostly: trains run nearly empty. Try running trains less often. Tap to open it.",
            StationMasterAdviceEngine.lineLosingText("Main", StationMasterLineLossKind.LOW_LOAD, false, AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "「Main」虧錢，主要是車太多：它照真實時刻表開，每一班都要用到車。點一下打開路線。",
            StationMasterAdviceEngine.lineLosingText("Main", StationMasterLineLossKind.TOO_MANY_TRAINS, true, AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertTrue(
            StationMasterAdviceEngine.lineLosingText("Main", StationMasterLineLossKind.EMPTY_RUNS, true, AdvisorLanguage.ENGLISH)
                .contains("Try stopping trains at the line's ends."),
        )

        // Representative text assertions across cases
        assertEquals(
            "「Main」還沒有列車。打開「路線」幫它配車。",
            StationMasterAdvice.LineWithoutTrains(1, "Main").text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "挑戰完成：金牌！路線照樣營運，繼續加油。",
            StationMasterAdvice.ScenarioCompleted(StationMasterScenarioRating.GOLD).text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "油電價格上漲 18%，持續 11 天。少開一兩列車可以省能源費。",
            StationMasterAdvice.FuelSpell(18, 11).text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "Fuel and power cost 8% less for 9 days.",
            StationMasterAdvice.FuelSpell(-8, 9).text(AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "颱風正在影響 2 個車站，今天那裡的旅客少約 80%。",
            StationMasterAdvice.TyphoonComing(0, 2, 80).text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "A typhoon comes in 1 day, over one of our stations: about 40% fewer passengers there. Run fewer trains, or close those stations for it.",
            StationMasterAdvice.TyphoonComing(1, 1, 40).text(AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "春節結束了：每天 1,234 人次，比連假前多 18%。",
            StationMasterAdvice.HolidayOver(HolidayKind.SPRING_FESTIVAL, 1_234, 18).text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "New Year is over: 900 riders a day, 4% fewer than before it. Were the trains full?",
            StationMasterAdvice.HolidayOver(HolidayKind.NEW_YEAR, 900, -4).text(AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "目標達成：每日運量（人次）！",
            StationMasterAdvice.GoalMet("sandbox.threeTowns", 1, listOf("Riders a day", "每日運量（人次）"))
                .text(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
    }

    @Test
    fun operatingResultAndFirstLineStepsAndDebt() {
        val base = StationMasterDayAccount(day = 1, fareRevenueCents = 100, totalCostCents = 500)
        assertTrue(StationMasterAdviceEngine.lostMoney(base))
        assertFalse(StationMasterAdviceEngine.lostMoney(base.copy(freightRevenueCents = 400)))
        assertTrue(StationMasterAdviceEngine.lostMoney(base.copy(freightRevenueCents = 399)))
        assertFalse(StationMasterAdviceEngine.lostMoney(base.copy(propertyRevenueCents = 400)))
        assertTrue(StationMasterAdviceEngine.lostMoney(base.copy(propertyRevenueCents = 400, propertyCostCents = 1)))

        // Build progression
        assertEquals(StationMasterAdvice.BuildTrack, StationMasterAdviceEngine.advise(adviceWorld(edgeCount = 0, stations = emptyList(), lines = emptyList())))
        assertEquals(StationMasterAdvice.BuildStation, StationMasterAdviceEngine.advise(adviceWorld(edgeCount = 1, stations = emptyList(), lines = emptyList())))
        assertEquals(
            StationMasterAdvice.BuildSecondStation,
            StationMasterAdviceEngine.advise(adviceWorld(stations = listOf(StationMasterStation(1, "A", StationMasterPlanPoint(0, 0))), lines = emptyList())),
        )
        assertEquals(StationMasterAdvice.CreateLine, StationMasterAdviceEngine.advise(adviceWorld(lines = emptyList())))
        assertNull(StationMasterAdviceEngine.advise(adviceWorld()))

        // Free play ignores debt
        assertNull(StationMasterAdviceEngine.advise(adviceWorld(isManagementMode = false, showsInTheRed = true)))
        val hint = StationMasterExtensionHint(StationMasterCompass.EAST, 23, StationMasterPlanPoint(100, 0))
        assertEquals(StationMasterAdvice.InDebtShortLine(hint), StationMasterAdviceEngine.advise(adviceWorld(showsInTheRed = true, extensionHint = hint)))
        val fourStations = (1L..4L).map { StationMasterStation(it, "S$it", StationMasterPlanPoint(it * 1000, 0)) }
        assertEquals(StationMasterAdvice.InDebt, StationMasterAdviceEngine.advise(adviceWorld(stations = fourStations, showsInTheRed = true)))
    }

    @Test
    fun priorityWaterfallMatchesSwiftOrder() {
        val hint = StationMasterExtensionHint(StationMasterCompass.NORTH, 15, StationMasterPlanPoint(0, 9_600))
        val lossDay = StationMasterDayAccount(day = 9, fareRevenueCents = 100, totalCostCents = 1_000)
        val leader = StationMasterLineLossLeader(1, "Main", StationMasterLineLossKind.LOW_LOAD)
        val passLine = StationMasterLine(1, "Main")
        val fullAlert = StationMasterAlert(StationMasterAlertKind.FULL, station = 1)
        val noTrainAlert = StationMasterAlert(StationMasterAlertKind.LINE_WITHOUT_TRAINS, line = 1)
        val crowdedAlert = StationMasterAlert(StationMasterAlertKind.CROWDED, station = 2)
        val typhoon = StationMasterTyphoon(start = 12, dropPermille = 800, coveredStationIds = setOf(1))
        val incomeDue = GameHolidayCalendar.day(0, 5, 31)

        // Short steam trains beats first line losing and debt.
        val steamWorld = adviceWorld(
            today = 10,
            showsInTheRed = true,
            trains = listOf(StationMasterTrain(1, isSteam = true, cars = 7)),
            days = listOf(lossDay),
            scenario = StationMasterScenarioState(id = StationMasterAdviceEngine.LIU_MINGCHUAN_ID, allowsSteam = true, day = 10),
        )
        assertEquals(StationMasterAdvice.ShortSteamTrains(1, "Main"), StationMasterAdviceEngine.advise(steamWorld))

        // First line losing (free-play scenario == nil, <= 30 days, <= 3 stations) beats debt.
        val firstLineWorld = adviceWorld(
            today = 10,
            showsInTheRed = true,
            days = listOf(lossDay),
            typhoons = listOf(typhoon),
            extensionHint = hint,
        )
        assertEquals(StationMasterAdvice.FirstLineLosing(900, hint), StationMasterAdviceEngine.advise(firstLineWorld))

        // Urgent unpaid tax beats full station alert; enough tax waits until after CreateLine / welcome.
        val taxWorld = adviceWorld(
            today = incomeDue - 5,
            balanceCents = 100,
            annualTaxes = true,
            incomeTaxPayableCents = 200,
            alerts = listOf(fullAlert, noTrainAlert, crowdedAlert),
        )
        assertEquals(
            StationMasterAdvice.TaxDue(1, 5, 6, 200, enough = false),
            StationMasterAdviceEngine.advise(taxWorld, { leader }, { passLine }),
        )

        val taxEnoughWorld = taxWorld.copy(balanceCents = 500, alerts = listOf(fullAlert))
        assertEquals(StationMasterAdvice.StationFull(1, "Alpha"), StationMasterAdviceEngine.advise(taxEnoughWorld, { leader }, { passLine }))
        assertEquals(
            StationMasterAdvice.LineWithoutTrains(1, "Main"),
            StationMasterAdviceEngine.advise(taxEnoughWorld.copy(alerts = listOf(noTrainAlert, crowdedAlert)), { leader }, { passLine }),
        )
        assertEquals(
            StationMasterAdvice.NoPlaceToPass(1, "Main"),
            StationMasterAdviceEngine.advise(taxEnoughWorld.copy(alerts = listOf(crowdedAlert)), { leader }, { passLine }),
        )
        assertEquals(
            StationMasterAdvice.LineLosing(1, "Main", StationMasterLineLossKind.LOW_LOAD, false),
            StationMasterAdviceEngine.advise(taxEnoughWorld.copy(alerts = listOf(crowdedAlert)), { leader }, { null }),
        )
        assertEquals(
            StationMasterAdvice.StationCrowded(2, "Beta"),
            StationMasterAdviceEngine.advise(taxEnoughWorld.copy(alerts = listOf(crowdedAlert))),
        )
        assertEquals(
            StationMasterAdvice.TaxDue(1, 5, 6, 200, enough = true),
            StationMasterAdviceEngine.advise(taxEnoughWorld.copy(alerts = emptyList())),
        )
    }

    @Test
    fun eventsGrowthZoningCompassAndTaxLeapYearEdgeCases() {
        // Compass 5/12 and 12/5 tangent cutoffs
        assertEquals(StationMasterCompass.EAST, StationMasterCompass.fromDelta(12, 4))
        assertEquals(StationMasterCompass.NORTHEAST, StationMasterCompass.fromDelta(12, 5))
        assertEquals(StationMasterCompass.NORTH, StationMasterCompass.fromDelta(4, 12))
        assertEquals(StationMasterCompass.NORTHWEST, StationMasterCompass.fromDelta(-5, 12))
        assertEquals(StationMasterCompass.WEST, StationMasterCompass.fromDelta(-12, 0))
        assertEquals(StationMasterCompass.SOUTHWEST, StationMasterCompass.fromDelta(-10, -10))
        assertEquals(StationMasterCompass.SOUTH, StationMasterCompass.fromDelta(0, -10))
        assertEquals(StationMasterCompass.SOUTHEAST, StationMasterCompass.fromDelta(12, -5))

        // Tax due window bounds (1..30) and leap year (game year 2 = 2028)
        val dueYear0 = GameHolidayCalendar.day(0, 5, 31)
        assertNull(StationMasterAdviceEngine.taxDue(adviceWorld(today = dueYear0 - 30, annualTaxes = true, incomeTaxPayableCents = 100)))
        assertEquals(
            StationMasterAdvice.TaxDue(1, 5, 30, 100, enough = true),
            StationMasterAdviceEngine.taxDue(adviceWorld(today = dueYear0 - 29, annualTaxes = true, incomeTaxPayableCents = 100)),
        )
        val landDueLeap = GameHolidayCalendar.day(2, 11, 30)
        assertEquals(
            StationMasterAdvice.TaxDue(3, 11, 1, 500, enough = true),
            StationMasterAdviceEngine.taxDue(adviceWorld(today = landDueLeap, annualTaxes = true, landTaxPayableCents = 500)),
        )

        // Crowd surge tie-break by (start, station) and (boost + 5) / 10 rounding
        val surgeWorld = adviceWorld(
            today = 10,
            demandEvents = listOf(
                StationMasterDemandEvent(StationMasterDemandEventKind.CROWD_SURGE, 2, 5, 12, 13, 255, opensMinute = 1_080, closesMinute = 1_320),
                StationMasterDemandEvent(StationMasterDemandEventKind.CROWD_SURGE, 1, 5, 12, 13, 255, opensMinute = 1_020, closesMinute = 1_260),
            ),
        )
        assertEquals(
            StationMasterAdvice.CrowdSurgeComing(1, "Alpha", 2, 26, 1_020, 1_260),
            StationMasterAdviceEngine.crowdSurge(surgeWorld),
        )

        // Festival truncation (boost / 10) and named festival
        val festivalWorld = adviceWorld(
            today = 10,
            demandEvents = listOf(
                StationMasterDemandEvent(StationMasterDemandEventKind.FESTIVAL, 1, 5, 13, 14, 1_005, festival = StationMasterFestivalKind.LANTERN_FESTIVAL),
                StationMasterDemandEvent(StationMasterDemandEventKind.FESTIVAL, 2, 5, 13, 14, 1_005, festival = StationMasterFestivalKind.LANTERN_FESTIVAL),
            ),
        )
        assertEquals(
            StationMasterAdvice.NamedFestivalComing(StationMasterFestivalKind.LANTERN_FESTIVAL, 3, listOf("Alpha", "Beta"), 100),
            StationMasterAdviceEngine.festival(festivalWorld),
        )

        // City requests only in first 3 days of month, max reward tie-broken by lowest ID
        val monthStart = GameHolidayCalendar.day(0, 2, 1)
        val reqs = StationMasterCityRequests(
            activeCount = 0,
            capacity = 2,
            offers = listOf(
                StationMasterCityOffer(10, 50_000, StationMasterPlanPoint(10, 10)),
                StationMasterCityOffer(5, 50_000, StationMasterPlanPoint(20, 20)),
            ),
        )
        assertEquals(
            StationMasterAdvice.NewCityRequests(1, 2, 50_000, StationMasterPlanPoint(20, 20)),
            StationMasterAdviceEngine.advise(adviceWorld(today = monthStart + 2, cityRequests = reqs)),
        )
        assertNull(StationMasterAdviceEngine.advise(adviceWorld(today = monthStart + 3, cityRequests = reqs)))

        // Growth: underserved < materialsShort < zoneNearStation < townGrew; zoning cancelled if any cell in circle has use
        val growthBase = adviceWorld(
            landDemand = true,
            townGrowthPlaces = listOf(
                StationMasterTownGrowthPlace(1, lastServicePermille = 850, lastGrowthTenths = 12),
                StationMasterTownGrowthPlace(2, lastServicePermille = 850, lastGrowthTenths = 12),
            ),
            landRows = 20,
            landColumns = 20,
            stations = listOf(
                StationMasterStation(1, "Alpha", StationMasterPlanPoint(40_960, 40_960)),
                StationMasterStation(2, "Beta", StationMasterPlanPoint(81_920, 40_960)),
            ),
        )
        val zoned = StationMasterAdviceEngine.advise(growthBase)
        assertTrue(zoned is StationMasterAdvice.ZoneNearStation && zoned.stationId == 1L && zoned.cells >= 4)

        val blocked = growthBase.copy(
            landCells = mapOf((10 to 10) to StationMasterLandCell(10, 10, hasZone = true, zoneHasUse = true)),
        )
        assertEquals(StationMasterAdvice.TownGrew(1, "Alpha", 12), StationMasterAdviceEngine.advise(blocked))

        val matShort = blocked.copy(freightLastShortStationIds = listOf(2))
        assertEquals(StationMasterAdvice.MaterialsShort(2, "Beta"), StationMasterAdviceEngine.advise(matShort))

        val under = matShort.copy(
            townGrowthPlaces = listOf(
                StationMasterTownGrowthPlace(1, lastServicePermille = 790, lastGrowthTenths = 12),
                StationMasterTownGrowthPlace(2, lastServicePermille = 850, lastGrowthTenths = 12),
            ),
        )
        assertEquals(StationMasterAdvice.Underserved(1, "Alpha", 79), StationMasterAdviceEngine.advise(under))

        // Sight unreachable: highest stars, lowest ID tie-break, within 5 km
        val sightWorld = adviceWorld(
            attractions = listOf(
                StationMasterAttraction(10, "Far", "遠方", StationMasterPlanPoint(400_000, 0), 500, false),
                StationMasterAttraction(3, "Castle", "古堡", StationMasterPlanPoint(100_000, 0), 450, false),
                StationMasterAttraction(2, "Shrine", "神社", StationMasterPlanPoint(100_000, 0), 450, false),
            ),
        )
        assertEquals(
            StationMasterAdvice.SightUnreachable(2, "Shrine", "神社", 450, StationMasterAttractionStatus.NO_STATION, true),
            StationMasterAdviceEngine.advise(sightWorld),
        )
    }
}
