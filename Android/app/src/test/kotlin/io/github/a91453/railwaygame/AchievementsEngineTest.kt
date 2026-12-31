package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.AchievementTextCatalog
import java.io.File
import java.io.IOException
import java.nio.file.Files
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2480: tests for the 41-achievement engine, atomic monotonic store,
 * career-goal presenter, trilingual `strings_achievements.xml`, and ECC
 * code-hygiene invariants.
 */
class AchievementsEngineTest {

    // region Fixtures

    private fun economy(
        balanceCents: Long = 10_000_000L,
        unlimitedFunds: Boolean = false,
        managementMode: Boolean = true,
        loanCents: Long = 0L,
        todayFareTrips: Long = 0L,
        yesterdayFareTrips: Long = 0L,
        passengerStationCount: Int = 2,
        trainCount: Int = 1,
    ) = WorldEconomySummary(
        balanceCents = balanceCents,
        unlimitedFunds = unlimitedFunds,
        managementMode = managementMode,
        loanCents = loanCents,
        todayRevenueCents = 0L,
        todayCostCents = 0L,
        yesterdayRevenueCents = 0L,
        yesterdayCostCents = 0L,
        ridersInTransit = 0L,
        waitingTotal = 0L,
        todayFareTrips = todayFareTrips,
        yesterdayFareTrips = yesterdayFareTrips,
        lineCount = 1,
        passengerStationCount = passengerStationCount,
        depotCount = 1,
        trainCount = trainCount,
    )

    private fun line(
        id: Long,
        isRing: Boolean = false,
        isFreight: Boolean = false,
        isHighSpeed: Boolean = false,
        stopCount: Int = 4,
        assignedTrains: Int = 1,
        activeTrains: Int = assignedTrains,
        todayRevenueCents: Long = 0L,
        yesterdayRevenueCents: Long = 0L,
        yesterdayCostCents: Long = 0L,
    ) = LineSummary(
        index = id.toInt(),
        id = id,
        name = "Line $id",
        code = "L$id",
        colorRgb = 0,
        isRing = isRing,
        isFreight = isFreight,
        isHighSpeed = isHighSpeed,
        hasRuns = assignedTrains > 0,
        isOpenNow = true,
        stopCount = stopCount,
        assignedTrains = assignedTrains,
        activeTrains = activeTrains,
        lateTrains = 0,
        maxLatenessSeconds = 0L,
        headwayMinutes = 10L,
        currentRiders = 0L,
        waitingAlongLine = 0L,
        todayBoardings = 0L,
        todayRevenueCents = todayRevenueCents,
        todayCostCents = 0L,
        yesterdayBoardings = 0L,
        yesterdayRevenueCents = yesterdayRevenueCents,
        yesterdayCostCents = yesterdayCostCents,
        recordedPunctualityPermille = 980L,
        runCount = 10,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun stops(vararg entries: Pair<Long, List<Int>>): Map<Long, MiniMapLineStops> =
        entries.associate { (id, indices) -> id to MiniMapLineStops(id, "Line $id", indices) }

    // endregion

    // region 1:1 iOS Swift alignment

    @Test
    fun all41AchievementIdsOrderAndPoints_matchIosExactly() {
        val achSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Achievements.swift").readText()
        val listBody = achSwift
            .substringAfter("public static let all: [Achievement] = [")
            .substringBefore("public static func named")
        val swiftIds = Regex("""(?:count|flag)\("([^"]+)",""").findAll(listBody).map { it.groupValues[1] }.toList()

        assertEquals(41, swiftIds.size)
        assertEquals(41, swiftIds.toSet().size)
        assertEquals(41, AchievementsEngine.TOTAL_COUNT)
        assertEquals("Android IDs and order must match iOS Achievement.all 1:1", swiftIds, AchievementsEngine.all.map { it.id })

        val gcSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/GameCenterMapping.swift").readText()
        val pointsBlock = gcSwift
            .substringAfter("public static let points: [String: Int] = [")
            .substringBefore("]")
        val swiftPoints = Regex(""""([^"]+)":\s*(\d+)""").findAll(pointsBlock)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }

        assertEquals(41, swiftPoints.size)
        assertEquals(850, swiftPoints.values.sum())
        assertEquals(850, AchievementsEngine.TOTAL_POINTS)
        assertEquals(swiftPoints, AchievementsEngine.all.associate { it.id to it.points })

        // Special visibility flags match iOS.
        assertEquals(
            setOf("firstTourists", "tourists100k", "souvenirShop", "fiveStars"),
            AchievementsEngine.all.filter { it.needsTourism }.map { it.id }.toSet(),
        )
        assertEquals(
            setOf("mixedFleet", "longTrain", "fleetInvestment"),
            AchievementsEngine.all.filter { it.needsRollingStockEconomics }.map { it.id }.toSet(),
        )

        // Every achievement has mapped UI string resources.
        assertEquals(swiftIds.toSet(), AchievementTextCatalog.allMappedIds())

        // Honest live vs pending inventory sums to 41.
        val liveCount = AchievementsEngine.all.count { it.evaluationSource == AchievementEvaluationSource.LIVE_ANDROID }
        val pendingCount = AchievementsEngine.all.count { it.evaluationSource == AchievementEvaluationSource.PENDING_C_ABI }
        assertEquals(14, liveCount)
        assertEquals(27, pendingCount)
        assertEquals(41, liveCount + pendingCount)
    }

    // endregion

    // region Live Android evaluation & eligibility guardrails

    @Test
    fun liveAndroidEvaluation_unlocksAll14LiveAchievementsAtExactThresholds_andNeverFakesPendingOnes() {
        val below = AchievementFacts.fromAndroidLive(
            economy = economy(todayFareTrips = 0L, yesterdayFareTrips = 0L, passengerStationCount = 24, trainCount = 19),
            lines = listOf(
                line(1, isRing = true, assignedTrains = 0, activeTrains = 0, stopCount = 19),
                line(2, isHighSpeed = true, assignedTrains = 0, activeTrains = 0, stopCount = 4),
                line(3, isFreight = true, assignedTrains = 2, todayRevenueCents = 0L, yesterdayRevenueCents = 0L),
            ),
            stops = stops(1L to listOf(1, 2), 2L to listOf(2, 3)),
        )
        val evalBelow = AchievementsEngine.evaluate(below, emptyMap(), 1_700_000_000L)
        assertEquals(emptyList<String>(), evalBelow.newlyUnlocked.map { it.id })

        val atThreshold = AchievementFacts.fromAndroidLive(
            economy = economy(
                todayFareTrips = 1_000_000L,
                yesterdayFareTrips = 500L,
                passengerStationCount = 100,
                trainCount = 20,
            ),
            lines = listOf(
                line(1, isRing = true, stopCount = 20, assignedTrains = 1),
                line(2, isHighSpeed = true, stopCount = 6, assignedTrains = 1),
                line(3, stopCount = 5, assignedTrains = 1),
                line(4, isFreight = true, assignedTrains = 1, yesterdayRevenueCents = 50_000L),
            ),
            stops = stops(
                1L to listOf(10, 11, 10),
                2L to listOf(10, 12),
                3L to listOf(10, 13),
                4L to listOf(10, 14),
            ),
        )
        val evalLive = AchievementsEngine.evaluate(atThreshold, emptyMap(), 1_700_000_100L)
        val expectedLiveIds = AchievementsEngine.all
            .filter { it.evaluationSource == AchievementEvaluationSource.LIVE_ANDROID }
            .map { it.id }
        assertEquals(expectedLiveIds, evalLive.newlyUnlocked.map { it.id })
        assertEquals(14, evalLive.unlockedCount)
        // None of the 27 PENDING_C_ABI achievements are ever faked from live Android data.
        val pendingIds = AchievementsEngine.all
            .filter { it.evaluationSource == AchievementEvaluationSource.PENDING_C_ABI }
            .map { it.id }
            .toSet()
        assertTrue(evalLive.newlyUnlocked.none { it.id in pendingIds })
    }

    @Test
    fun all27PendingAchievements_evaluateAccuratelyWhenFullFactsAreProvided() {
        // Without hasTourism / hasRollingStockEconomics, those 7 marks remain unlisted and unmet.
        val withoutFlags = AchievementFacts(
            trackMetres = 1_000_000L,
            longestLineMetres = 50_000L,
            hasEarlyLine = true,
            hasOvernightLine = true,
            companyBuildings = 1,
            zonedCellsBuilt = 10,
            tilesBought = 1,
            towerByAStation = true,
            typhoonSeasonOverDebtFree = true,
            completedGold = true,
            completedScenario = "history.pingxi",
            hasTourism = false,
            touristsYesterday = 10L,
            touristsInAYear = 100_000L,
            bestSouvenirShop = 2,
            bestStars = 500,
            subsidiaries = 3,
            subsidiaryKinds = 3,
            bestSubsidiaryProfitCents = AchievementsEngine.BUSINESS_PROFIT_CENTS,
            hasRollingStockEconomics = false,
            trainTypes = 3,
            longestTrainCars = 10,
            rollingStockCostCents = AchievementsEngine.FLEET_INVESTMENT_CENTS,
            yearEndAllA = true,
            profitGrowthYears = 3,
        )
        val evalUnlisted = AchievementsEngine.evaluate(withoutFlags, emptyMap(), 1_700_000_000L)
        val unlockedUnlisted = evalUnlisted.newlyUnlocked.map { it.id }.toSet()
        assertFalse("firstTourists" in unlockedUnlisted)
        assertFalse("tourists100k" in unlockedUnlisted)
        assertFalse("souvenirShop" in unlockedUnlisted)
        assertFalse("fiveStars" in unlockedUnlisted)
        assertFalse("mixedFleet" in unlockedUnlisted)
        assertFalse("longTrain" in unlockedUnlisted)
        assertFalse("fleetInvestment" in unlockedUnlisted)
        assertTrue("pingxi" in unlockedUnlisted)
        assertFalse("liuMingchuan" in unlockedUnlisted)

        // Enabling tourism + rolling stock economics + liuMingchuan unlocks the remaining marks.
        val withFlags = withoutFlags.copy(
            hasTourism = true,
            hasRollingStockEconomics = true,
            completedScenario = "history.liuMingchuan",
        )
        val evalAll = AchievementsEngine.evaluate(withFlags, evalUnlisted.mergedUnlocked, 1_700_000_200L)
        val newly = evalAll.newlyUnlocked.map { it.id }.toSet()
        assertEquals(
            setOf(
                "liuMingchuan",
                "firstTourists",
                "tourists100k",
                "souvenirShop",
                "fiveStars",
                "mixedFleet",
                "longTrain",
                "fleetInvestment",
            ),
            newly,
        )
        assertEquals(27, evalAll.unlockedCount)
    }

    @Test
    fun unlimitedFundsAndEasedRules_blockNewUnlocksWhilePreservingExistingRecords() {
        val base = AchievementFacts(bestDayRiders = 50_000L, trains = 30, stations = 60)
        val existing = mapOf("firstFare" to 1_700_000_000L)

        val cases = listOf(
            base.copy(unlimitedFunds = true) to AchievementIneligibilityReason.UNLIMITED_FUNDS,
            base.copy(easedRules = true) to AchievementIneligibilityReason.EASED_RULES,
            base.copy(wholeTaiwan = true) to AchievementIneligibilityReason.WHOLE_TAIWAN,
            base.copy(wholeMapOpen = true) to AchievementIneligibilityReason.WHOLE_MAP_OPEN,
            base.copy(isDemo = true) to AchievementIneligibilityReason.DEMO_GAME,
            base.copy(isTutorialOrLesson = true) to AchievementIneligibilityReason.TUTORIAL_OR_LESSON,
        )
        for ((facts, expectedReason) in cases) {
            val eval = AchievementsEngine.evaluate(facts, existing, 1_700_000_500L)
            assertEquals(expectedReason, eval.ineligibilityReason)
            assertTrue("Must not unlock under $expectedReason", eval.newlyUnlocked.isEmpty())
            assertEquals("Existing unlocks stay intact", existing, eval.mergedUnlocked)
            assertEquals(1, eval.unlockedCount)
            assertEquals(5, eval.earnedPoints)
        }
    }

    @Test
    fun progressFormattingAndPercent_areOverflowSafeAndMatchIosFormats() {
        val bigFacts = AchievementFacts(
            bestDayRiders = Long.MAX_VALUE,
            trackMetres = 12_450L,
            bestStars = 450,
            bestSubsidiaryProfitCents = 120_000_000L,
            hasTourism = true,
        )
        val riders1m = AchievementsEngine.named("riders1m")!!
        assertEquals("1,000,000 / 1,000,000", riders1m.progressOf(bigFacts)?.formatText())
        assertEquals(99, AchievementsEngine.percent(riders1m, isUnlocked = false, facts = bigFacts))
        assertEquals(100, AchievementsEngine.percent(riders1m, isUnlocked = true, facts = bigFacts))

        val track50 = AchievementsEngine.named("track50")!!
        assertEquals("12.4 / 50.0 km", track50.progressOf(bigFacts)?.formatText())

        val fiveStars = AchievementsEngine.named("fiveStars")!!
        assertEquals("4.5 / 5.0 ★", fiveStars.progressOf(bigFacts)?.formatText())

        val profit = AchievementsEngine.named("businessProfit")!!
        assertEquals("NT$ 1,200,000 / NT$ 3,000,000", profit.progressOf(bigFacts)?.formatText())

        // Negative values clamp safely to 0.
        val negativeFacts = AchievementFacts.fromAndroidLive(
            economy = economy(todayFareTrips = -50L, yesterdayFareTrips = -10L, passengerStationCount = -5, trainCount = -3),
            lines = listOf(line(1, stopCount = -4, assignedTrains = -1)),
            stops = emptyMap(),
        )
        assertEquals(0L, negativeFacts.bestDayRiders)
        assertEquals(0, negativeFacts.stations)
        assertEquals(0, negativeFacts.trains)
        assertEquals(0, negativeFacts.mostStopsOnALine)
        assertEquals(Long.MIN_VALUE, GoalsAchievementsPresenter.saturatingSubtract(Long.MIN_VALUE, 100L))
        assertEquals(Long.MAX_VALUE, GoalsAchievementsPresenter.saturatingSubtract(Long.MAX_VALUE, -100L))
    }

    // endregion

    // region Atomic persistence & monotonic merge

    private class InMemoryPersistence(
        var content: String? = null,
        var damagedBackup: String? = null,
        var failRead: Boolean = false,
        var failWrite: Boolean = false,
        var failMoveDamaged: Boolean = false,
        var writeCount: Int = 0,
    ) : AchievementsPersistence {
        override fun exists(): Boolean = content != null

        override fun readText(): String {
            if (failRead) throw IOException("simulated read failure")
            return content ?: throw IOException("missing")
        }

        override fun writeTextAtomically(text: String) {
            if (failWrite) throw IOException("simulated disk full")
            content = text
            writeCount += 1
        }

        override fun moveAsideDamaged(): Boolean {
            if (failMoveDamaged) return false
            damagedBackup = content
            content = null
            return true
        }
    }

    @Test
    fun fileStore_writesAtomically_mergesMonotonically_andRecoversDamagedJson() {
        val dir = Files.createTempDirectory("achievements-store-test").toFile()
        try {
            val file = File(dir, AchievementsStore.FILE_NAME)
            val store = AchievementsStore(file)

            // Missing file loads cleanly as empty.
            val initial = store.load()
            assertEquals(AchievementsStore.LoadStatus.Missing, initial.status)
            assertTrue(initial.snapshot.unlocked.isEmpty())

            // Record first unlock and confirm atomic file written without leftover .tmp.
            val firstSave = store.recordUnlocks(listOf("firstFare", "unknownFutureMark"), 1_700_000_200L)
            assertEquals(AchievementsStore.SaveStatus.Written, firstSave.status)
            assertTrue(file.isFile)
            assertFalse(File("${file.path}.tmp").exists())

            // Re-recording same ID with a later timestamp keeps earliest timestamp and does not rewrite.
            val duplicate = store.recordUnlocks(listOf("firstFare"), 1_700_000_999L)
            assertEquals(AchievementsStore.SaveStatus.Unchanged, duplicate.status)
            assertEquals(1_700_000_200L, duplicate.snapshot.unlocked["firstFare"])

            // Re-recording with an earlier timestamp updates monotonically to earliest and keeps unknown ID.
            val earlier = store.recordUnlocks(listOf("firstFare", "riders1k"), 1_700_000_100L)
            assertEquals(AchievementsStore.SaveStatus.Written, earlier.status)
            assertEquals(1_700_000_100L, earlier.snapshot.unlocked["firstFare"])
            assertEquals(1_700_000_100L, earlier.snapshot.unlocked["riders1k"])
            assertEquals(1_700_000_200L, earlier.snapshot.unlocked["unknownFutureMark"])

            // Fresh store reads back persisted JSON identically.
            val reloaded = AchievementsStore(file).load()
            assertEquals(AchievementsStore.LoadStatus.Loaded, reloaded.status)
            assertEquals(earlier.snapshot, reloaded.snapshot)

            // Corrupt the file -> moved aside to .damaged without crashing, fresh writes succeed.
            file.writeText("{not valid json!!!")
            val damagedLoad = AchievementsStore(file).load()
            assertEquals(AchievementsStore.LoadStatus.DamagedMovedAside, damagedLoad.status)
            assertEquals(AchievementsStore.Notice.DAMAGED_RESET, damagedLoad.notice)
            assertTrue(damagedLoad.snapshot.unlocked.isEmpty())
            assertTrue(File("${file.path}.damaged").isFile)
            assertFalse(file.exists())

            val recovered = AchievementsStore(file).recordUnlocks(listOf("hub"), 1_700_001_000L)
            assertEquals(AchievementsStore.SaveStatus.Written, recovered.status)
            assertEquals(mapOf("hub" to 1_700_001_000L), AchievementsStore(file).load().snapshot.unlocked)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun store_protectsNewerSchemaVersion_unreadableFile_andDiskWriteFailure() {
        // Newer version is read-only and never overwritten.
        val newerBacking = InMemoryPersistence(content = """{"version":99,"unlocked":{"firstFare":123}}""")
        val newerStore = AchievementsStore(newerBacking)
        val newerLoaded = newerStore.load()
        assertEquals(AchievementsStore.LoadStatus.NewerVersion(99L), newerLoaded.status)
        assertTrue(newerLoaded.isReadOnly)
        assertEquals(AchievementsStore.Notice.NEWER_VERSION, newerLoaded.notice)

        val attempt = newerStore.recordUnlocks(listOf("riders1k"), 1_700_000_000L)
        assertTrue(attempt.status is AchievementsStore.SaveStatus.ReadOnly)
        assertEquals(0, newerBacking.writeCount)
        assertEquals("""{"version":99,"unlocked":{"firstFare":123}}""", newerBacking.content)

        // Damaged file that cannot be moved stays read-only.
        val stuckBacking = InMemoryPersistence(content = "corrupt", failMoveDamaged = true)
        val stuckStore = AchievementsStore(stuckBacking)
        assertEquals(AchievementsStore.LoadStatus.DamagedInPlace, stuckStore.load().status)
        assertTrue(stuckStore.recordUnlocks(listOf("firstFare"), 100L).status is AchievementsStore.SaveStatus.ReadOnly)
        assertEquals(0, stuckBacking.writeCount)

        // Write failure degrades cleanly with WRITE_FAILED notice.
        val fullBacking = InMemoryPersistence(failWrite = true)
        val fullStore = AchievementsStore(fullBacking)
        val evalFail = fullStore.evaluateAndRecord(
            facts = AchievementFacts(bestDayRiders = 5L),
            nowEpochSeconds = 1_700_000_000L,
        )
        assertEquals(AchievementsStore.SaveStatus.Failed, evalFail.saveStatus)
        assertEquals(AchievementsStore.Notice.WRITE_FAILED, evalFail.notice)
        assertEquals(listOf("firstFare"), evalFail.evaluation.newlyUnlocked.map { it.id })
    }

    // endregion

    // region Career milestones & presenter

    @Test
    fun careerMilestones_connectCareerGoalEngineAccurately() {
        // 2 profitable lines -> not yet achieved (needs >= 3).
        val twoProfitable = GoalsAchievementsPresenter.buildCareerMilestones(
            economy = economy(balanceCents = 100_000_000L, loanCents = 20_000_000L),
            lines = listOf(
                line(1, yesterdayRevenueCents = 500_000L, yesterdayCostCents = 200_000L),
                line(2, yesterdayRevenueCents = 400_000L, yesterdayCostCents = 300_000L),
                line(3, isFreight = true, yesterdayRevenueCents = 900_000L, yesterdayCostCents = 100_000L),
            ),
        )
        assertEquals(5, twoProfitable.totalCount)
        val profitCard2 = twoProfitable.milestones.first { it.kind == CareerGoalKind.ALL_LINES_PROFITABLE }
        assertFalse(profitCard2.isAchieved)
        assertEquals(2, profitCard2.profitablePassengerLines)
        assertEquals(2, profitCard2.operatingPassengerLines)
        assertEquals(3L, profitCard2.target)
        assertEquals(CareerMilestoneDataSource.LIVE_ANDROID, profitCard2.dataSource)

        val equityCard = twoProfitable.milestones.first { it.kind == CareerGoalKind.EQUITY }
        assertEquals(80_000_000L, equityCard.current)
        assertEquals(CareerMilestoneDataSource.ESTIMATED_CASH_EQUITY, equityCard.dataSource)
        assertFalse(equityCard.isAchieved)

        // 3 operating passenger lines, one in the red -> still not achieved.
        val threeOneLoss = GoalsAchievementsPresenter.buildCareerMilestones(
            economy = economy(),
            lines = listOf(
                line(1, yesterdayRevenueCents = 500_000L, yesterdayCostCents = 200_000L),
                line(2, yesterdayRevenueCents = 400_000L, yesterdayCostCents = 300_000L),
                line(3, yesterdayRevenueCents = 100_000L, yesterdayCostCents = 250_000L),
            ),
        )
        val profitCardLoss = threeOneLoss.milestones.first { it.kind == CareerGoalKind.ALL_LINES_PROFITABLE }
        assertFalse(profitCardLoss.isAchieved)
        assertEquals(2, profitCardLoss.profitablePassengerLines)
        assertEquals(3, profitCardLoss.operatingPassengerLines)

        // All 5 milestones achieved when full world extras meet thresholds.
        val allMet = GoalsAchievementsPresenter.buildCareerMilestones(
            economy = economy(balanceCents = 500_000_000_000L, loanCents = 0L),
            lines = listOf(
                line(1, yesterdayRevenueCents = 500_000L, yesterdayCostCents = 200_000L),
                line(2, yesterdayRevenueCents = 400_000L, yesterdayCostCents = 300_000L),
                line(3, yesterdayRevenueCents = 600_000L, yesterdayCostCents = 100_000L),
            ),
            extras = CareerMilestoneExtras(
                totalResidents = CareerGoal.DEFAULT_POPULATION_TARGET,
                equityOverrideCents = CareerGoal.DEFAULT_EQUITY_TARGET.amount,
                museumExhibits = CareerGoalEngine.EXHIBITS_COUNTED,
                acquiredRailwayCount = 5,
                remainingAcquirableRealLines = 0L,
            ),
        )
        assertEquals(5, allMet.achievedCount)
        assertEquals(1f, allMet.overallFraction, 0f)
        assertTrue(allMet.milestones.all { it.isAchieved && it.dataSource == CareerMilestoneDataSource.LIVE_ANDROID })
    }

    @Test
    fun achievementsView_filtersByCategoryAndUnlockState_andFormatsUtcDate() {
        val unlocked = mapOf("firstFare" to 1_735_689_600L, "hub" to 1_735_776_000L) // 2025-01-01, 2025-01-02
        val facts = AchievementFacts(bestDayRiders = 500L, mostLinesAtAStation = 3)

        val allView = GoalsAchievementsPresenter.buildAchievementsView(facts, unlocked)
        assertEquals(41, allView.items.size)
        assertEquals(2, allView.unlockedCount)
        assertEquals(20, allView.earnedPoints)
        assertEquals(850, allView.totalPoints)
        assertEquals("2025-01-01", allView.items.first { it.definition.id == "firstFare" }.unlockedDateText)
        assertNull(allView.items.first { it.definition.id == "firstFare" }.progress)
        assertEquals("500 / 1,000", allView.items.first { it.definition.id == "riders1k" }.progressText)

        val unlockedOnly = GoalsAchievementsPresenter.buildAchievementsView(
            facts = facts,
            unlocked = unlocked,
            unlockFilter = AchievementUnlockFilter.UNLOCKED,
        )
        assertEquals(listOf("firstFare", "hub"), unlockedOnly.items.map { it.definition.id })

        val ridershipLocked = GoalsAchievementsPresenter.buildAchievementsView(
            facts = facts,
            unlocked = unlocked,
            selectedCategory = AchievementCategory.RIDERSHIP,
            unlockFilter = AchievementUnlockFilter.LOCKED,
        )
        assertEquals(listOf("riders1k", "riders10k", "riders100k", "riders1m"), ridershipLocked.items.map { it.definition.id })
    }

    // endregion

    // region Trilingual strings & code hygiene guards

    private fun parseStrings(folder: String, fileName: String): Map<String, String> {
        val file = File(StringsAndWiringTestSources.mainDir(), "res/$folder/$fileName")
        assertTrue("Missing ${file.path}", file.isFile)
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = doc.getElementsByTagName("string")
        val out = LinkedHashMap<String, String>()
        for (i in 0 until nodes.length) {
            val node = nodes.item(i)
            val name = node.attributes.getNamedItem("name").nodeValue
            assertFalse("$folder/$fileName defines $name twice", name in out)
            out[name] = node.textContent
        }
        return out
    }

    private val positionalArg = Regex("""%(\d+)\$[sdf]|%(\d+)\$\.\d+f""")

    private fun argumentsOf(text: String): List<String> =
        positionalArg.findAll(text.replace("%%", "")).map { it.value }.sorted().toList()

    @Test
    fun stringsAchievementsXml_has100PercentTrilingualParity_andZeroOverlapWithBaseStrings() {
        val en = parseStrings("values", "strings_achievements.xml")
        val zh = parseStrings("values-zh-rTW", "strings_achievements.xml")
        val ja = parseStrings("values-ja", "strings_achievements.xml")

        // 41 * 3 = 123 achievement texts + chrome/career/filter texts.
        assertTrue("Expected at least 170 achievement/career strings, got ${en.size}", en.size >= 170)
        assertEquals("zh-rTW keys must match EN 100%", en.keys, zh.keys)
        assertEquals("ja keys must match EN 100%", en.keys, ja.keys)

        val baseEn = parseStrings("values", "strings.xml")
        assertEquals("No key collision with strings.xml", emptySet<String>(), en.keys intersect baseEn.keys)

        val bareFormat = Regex("""(?<!%)%[sdf]""")
        val forbiddenTech = listOf("gamecore", "c abi", ".json", ".tmp", "stateflow", "kotlin")
        val forbiddenTerms = listOf("台湾鉄道", "軽鉄", "換乘", "發車間隔", "真實地圖")
        for ((folder, table) in listOf("values" to en, "values-zh-rTW" to zh, "values-ja" to ja)) {
            for ((key, text) in table) {
                assertTrue("$folder/$key is blank", text.isNotBlank())
                assertFalse("$folder/$key uses bare format specifier: $text", bareFormat.containsMatchIn(text))
                assertEquals("$folder/$key format arguments differ from EN", argumentsOf(en.getValue(key)), argumentsOf(text))
                val lower = text.lowercase()
                for (tech in forbiddenTech) {
                    assertFalse("$folder/$key leaks technical term '$tech': $text", tech in lower)
                }
                for (term in forbiddenTerms) {
                    assertFalse("$folder/$key contains prohibited term '$term': $text", term in text)
                }
            }
        }
    }

    @Test
    fun pureKotlinBoundary_zeroBangOperator_noNestedVerticalScroll_andStopsKeyRefresh() {
        // Pure Kotlin files must not import android.* or androidx.*.
        for (path in listOf("AchievementsEngine.kt", "AchievementsStore.kt", "GoalsAchievementsPresenter.kt")) {
            val code = StringsAndWiringTestSources.source(path)
            assertFalse("$path must not import android.*", Regex("""^\s*import\s+android\.""", RegexOption.MULTILINE).containsMatchIn(code))
            assertFalse("$path must not import androidx.*", Regex("""^\s*import\s+androidx\.""", RegexOption.MULTILINE).containsMatchIn(code))
        }

        // ECC 12-point guard: zero `!!` and zero `.single(` across all touched & audited files.
        val audited = listOf(
            "AchievementsEngine.kt",
            "AchievementsStore.kt",
            "GoalsAchievementsPresenter.kt",
            "ui/panels/AchievementsSection.kt",
            "ui/panels/GoalsPanel.kt",
            "CareerGoalEngine.kt",
            "GoalsEngine.kt",
            "NextStepsEngine.kt",
        )
        for (path in audited) {
            val code = StringsAndWiringTestSources.source(path)
            assertFalse("$path must not use !!", "!!" in code)
            assertFalse("$path must not use .single(", ".single(" in code)
        }

        // Neither GoalsPanel nor AchievementsSection may add a nested vertical scroller.
        for (path in listOf("ui/panels/GoalsPanel.kt", "ui/panels/AchievementsSection.kt")) {
            val code = StringsAndWiringTestSources.source(path)
            assertFalse("$path must not nest verticalScroll", "verticalScroll" in code)
            assertFalse("$path must not nest LazyColumn", "LazyColumn" in code)
        }

        // Regression guard for GoalsPanel stop-refresh bug: key on (lineId, stopCount), not just lines.size.
        val goalsPanel = StringsAndWiringTestSources.source("ui/panels/GoalsPanel.kt")
        assertTrue(goalsPanel.contains("lines.map { it.id to it.stopCount }"))
        assertFalse(goalsPanel.contains("LaunchedEffect(lines.size)"))

        // Verify named() helper works cleanly for all 41 achievements.
        for (def in AchievementsEngine.all) {
            assertNotNull("named(${def.id})", AchievementsEngine.named(def.id))
        }
        assertNull(AchievementsEngine.named("doesNotExist"))
    }

    // endregion
}
