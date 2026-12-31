package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 2490: comprehensive unit tests for [ContractsFreightPresenter],
 * covering World Rules presets/modifiers, Government & Multi-Region Contracts
 * lifecycle/sorting/deduplication, Freight Express & Industry Chains & Tonnage
 * Advice, defensive numeric guards (0-denominator, >100% clamp, negative days,
 * `NaN`/`Infinity`, zero scientific notation), trilingual verbatim iOS parity,
 * and architectural boundary guards (pure Kotlin, zero `!!`, no nested scroll).
 */
class ContractsFreightPresenterTest {
    private val allLanguages = AdvisorLanguage.entries

    // region 1. World Rules (Standard, Sandbox, Forgiving, Custom, Fixed, Deeper Economy)

    @Test
    fun worldRules_standardPreset_marksStandardAndHighlightsNothing() {
        val standard = ContractsFreightPresenter.buildWorldRules(
            modifiers = WorldRuleModifiers.STANDARD,
            economyDepthEnabled = false,
            isManagedMode = true,
            rulesAreFixed = false,
            language = AdvisorLanguage.ENGLISH,
        )
        assertTrue(standard.isStandard)
        assertEquals(WorldRulePreset.STANDARD, standard.preset)
        assertEquals("Standard", standard.presetTitle)
        assertFalse(standard.easesTheGame)
        assertNull(standard.uncountedWarning)
        assertNull(standard.fixedNotice)
        assertTrue(standard.modifiers.none { it.isModifiedFromStandard })
        assertTrue(standard.modifiers.none { it.easesRule })

        // Matches iOS WorldRules.swift:12-22: noVehicleRetirement alone still classifies as STANDARD.
        val retirementOnly = WorldRuleModifiers(noVehicleRetirement = true)
        assertEquals(WorldRulePreset.STANDARD, WorldRulePreset.of(retirementOnly))
        assertFalse(retirementOnly.easesTheGame())
    }

    @Test
    fun worldRules_sandboxAndForgivingAndCustom_highlightDiffsAndApplyEasingGuard() {
        // Sandbox eases the game, shows uncounted warning, and renders "Free" / "免費" / "無料" (not "空き").
        val sandboxEn = ContractsFreightPresenter.buildWorldRules(
            modifiers = WorldRuleModifiers.SANDBOX,
            economyDepthEnabled = true,
            isManagedMode = true,
            rulesAreFixed = false,
            language = AdvisorLanguage.ENGLISH,
        )
        assertFalse(sandboxEn.isStandard)
        assertEquals(WorldRulePreset.SANDBOX, sandboxEn.preset)
        assertTrue(sandboxEn.easesTheGame)
        assertNotNull(sandboxEn.uncountedWarning)
        assertEquals("Free", sandboxEn.modifiers.first { it.kind == WorldRuleModifierKind.CONSTRUCTION_COST }.valueText)
        assertEquals("Free", sandboxEn.modifiers.first { it.kind == WorldRuleModifierKind.MAINTENANCE_COST }.valueText)

        val sandboxJa = ContractsFreightPresenter.buildWorldRules(
            modifiers = WorldRuleModifiers.SANDBOX,
            economyDepthEnabled = true,
            isManagedMode = true,
            rulesAreFixed = false,
            language = AdvisorLanguage.JAPANESE,
        )
        val jaConstruction = sandboxJa.modifiers.first { it.kind == WorldRuleModifierKind.CONSTRUCTION_COST }
        val jaIncome = sandboxJa.modifiers.first { it.kind == WorldRuleModifierKind.REVENUE }
        assertEquals("無料", jaConstruction.valueText)
        assertEquals("収入", jaIncome.label)

        // Forgiving builder does NOT ease the game (Undo already gives 100% back, iOS WorldRules.swift:100).
        val forgivingZh = ContractsFreightPresenter.buildWorldRules(
            modifiers = WorldRuleModifiers.FORGIVING_BUILDER,
            economyDepthEnabled = false,
            isManagedMode = false,
            rulesAreFixed = true,
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
        )
        assertFalse(forgivingZh.isStandard)
        assertEquals(WorldRulePreset.FORGIVING_BUILDER, forgivingZh.preset)
        assertFalse(forgivingZh.easesTheGame)
        assertNull(forgivingZh.uncountedWarning)
        assertEquals("挑戰與教學的規則固定，不能更改。", forgivingZh.fixedNotice)
        assertEquals("深度經營只在經營模式有效。", forgivingZh.economyDepthDescription)
        val refundRow = forgivingZh.modifiers.first { it.kind == WorldRuleModifierKind.MISBUILD_REFUND }
        assertTrue(refundRow.isModifiedFromStandard)
        assertFalse(refundRow.easesRule)
        assertEquals("75% · 60 秒", refundRow.valueText)

        // Custom stricter rules (50% revenue, 200% construction) do NOT ease the game.
        val harderCustom = WorldRuleModifiers(
            revenueMultiplierPermille = 500L,
            constructionCostMultiplierPermille = 2_000L,
            maintenanceCostMultiplierPermille = 1_500L,
            misbuildRefundWindowSeconds = 3_600L,
            misbuildRefundPermille = 500L,
        )
        val harder = ContractsFreightPresenter.buildWorldRules(
            modifiers = harderCustom,
            economyDepthEnabled = false,
            isManagedMode = true,
            rulesAreFixed = false,
            language = AdvisorLanguage.ENGLISH,
        )
        assertEquals(WorldRulePreset.CUSTOM, harder.preset)
        assertFalse(harder.easesTheGame)
        assertNull(harder.uncountedWarning)
        assertEquals("50%", harder.modifiers.first { it.kind == WorldRuleModifierKind.REVENUE }.valueText)
        assertEquals("200%", harder.modifiers.first { it.kind == WorldRuleModifierKind.CONSTRUCTION_COST }.valueText)
        assertEquals("50% · 1 hour", harder.modifiers.first { it.kind == WorldRuleModifierKind.MISBUILD_REFUND }.valueText)

        // WorldRuleSteps parity.
        assertEquals(listOf(1L, 2L, 3L), WorldRuleSteps.offering(listOf(1L, 3L), 2L))
        assertEquals("33.3%", WorldRuleSteps.shareText(333L, isCost = true, language = AdvisorLanguage.ENGLISH))
        assertEquals("0%", WorldRuleSteps.shareText(-10L, isCost = false, language = AdvisorLanguage.ENGLISH))
        assertEquals("1 day", WorldRuleSteps.windowText(86_400L, AdvisorLanguage.ENGLISH))
        assertEquals("2 hours", WorldRuleSteps.windowText(7_200L, AdvisorLanguage.ENGLISH))
        assertEquals("0 seconds", WorldRuleSteps.windowText(-50L, AdvisorLanguage.ENGLISH))
    }

    // endregion

    // region 2. Defensive numeric guards (0-denominator, >100% clamp, negative days, NaN, overflow)

    @Test
    fun numericGuards_zeroDenominatorOver100ClampNegativeDaysAndNaNSafe() {
        // 0-denominator & negative inputs
        assertEquals(0L, ContractsFreightFormatting.safeProgressPermille(50L, 0L))
        assertEquals(0L, ContractsFreightFormatting.safeProgressPermille(50L, -10L))
        assertEquals(0L, ContractsFreightFormatting.safeProgressPermille(-5L, 100L))
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(50L, 0L), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(50L, -10L), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(-5L, 100L), 0f)

        // >100% clamp & huge values without Long overflow
        assertEquals(1_000L, ContractsFreightFormatting.safeProgressPermille(500L, 100L))
        assertEquals(1f, ContractsFreightFormatting.safeProgressFraction(500L, 100L), 0f)
        assertEquals(500L, ContractsFreightFormatting.safeProgressPermille(Long.MAX_VALUE / 2L, Long.MAX_VALUE - 1L))
        assertEquals(1f, ContractsFreightFormatting.safeProgressFractionFromPermille(5_000L), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFractionFromPermille(-500L), 0f)

        // Floating-point NaN / Infinity guards
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(Double.NaN), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(Double.POSITIVE_INFINITY), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(Double.NEGATIVE_INFINITY), 0f)
        assertEquals(1f, ContractsFreightFormatting.safeProgressFraction(2.5), 0f)
        assertEquals(0f, ContractsFreightFormatting.safeProgressFraction(-0.25), 0f)

        // Remaining days never negative, never overflows
        assertEquals(0L, ContractsFreightFormatting.safeRemainingDays(deadlineDay = 10L, referenceDay = 25L))
        assertEquals(0L, ContractsFreightFormatting.safeRemainingDays(deadlineDay = Long.MIN_VALUE, referenceDay = 100L))
        assertEquals(Long.MAX_VALUE, ContractsFreightFormatting.safeRemainingDays(deadlineDay = Long.MAX_VALUE, referenceDay = Long.MIN_VALUE))
        assertEquals(31L, ContractsFreightFormatting.safeDaysUntilNextMonth(0L))
        assertEquals(28L, ContractsFreightFormatting.safeDaysUntilNextMonth(31L))
        assertEquals(0L, ContractsFreightFormatting.safeDaysUntilNextMonth(Long.MAX_VALUE))

        // Money & tonnage formatting: zero scientific notation, zero NaN/Infinity
        assertEquals("0 t", ContractsFreightFormatting.formatTons(Double.NaN, AdvisorLanguage.ENGLISH))
        assertEquals("0 噸", ContractsFreightFormatting.formatTons(Double.POSITIVE_INFINITY, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("0 t", ContractsFreightFormatting.formatTons(Double.NEGATIVE_INFINITY, AdvisorLanguage.JAPANESE))
        assertEquals("0 t", ContractsFreightFormatting.formatTons(-42L, AdvisorLanguage.ENGLISH))
        val bigTons = ContractsFreightFormatting.formatTons(12_345_678.4, AdvisorLanguage.ENGLISH)
        assertEquals("12,345,678 t", bigTons)
        assertFalse(bigTons.contains('E') || bigTons.contains('e'))

        val hugeCents = ContractsFreightFormatting.sanitizeNonNegativeDollarsToCents(1.5e9)
        val hugeMoney = ContractsFreightFormatting.formatMoney(hugeCents, AdvisorLanguage.ENGLISH)
        assertEquals("NT$ 1,500,000,000", hugeMoney)
        assertFalse(hugeMoney.contains('E') || hugeMoney.contains('e'))
        assertEquals(0L, ContractsFreightFormatting.sanitizeNonNegativeDollarsToCents(Double.NaN))
        assertEquals(0L, ContractsFreightFormatting.sanitizeNonNegativeDollarsToCents(Double.POSITIVE_INFINITY))
        assertEquals("+25%", ContractsFreightFormatting.formatSignedPermillePercent(250L))
        assertEquals("-15%", ContractsFreightFormatting.formatSignedPermillePercent(-150L))
        assertEquals("+12.5%", ContractsFreightFormatting.formatSignedPermillePercent(125L))
        assertEquals("0%", ContractsFreightFormatting.formatSignedPermillePercent(0L))
    }

    // endregion

    // region 3. Government Contracts 1:1 iOS Parity, Empty State, Deduplication & Multi-Region Sorting

    @Test
    fun contractsBoard_emptyState_rendersCleanlyInAllThreeLanguages() {
        for (lang in allLanguages) {
            val board = ContractsFreightPresenter.buildContractsBoard(
                economyDepth = null,
                nowSeconds = 0L,
                language = lang,
            )
            assertFalse(board.isDeeperEconomyEnabled)
            assertTrue(board.isEmpty)
            assertTrue(board.offers.isEmpty())
            assertTrue(board.active.isEmpty())
            assertTrue(board.claimable.isEmpty())
            assertTrue(board.results.isEmpty())
            assertTrue(board.hasRoom)
            assertNull(board.punctualityText)
            assertTrue(board.emptyOffersText.isNotBlank())
            assertTrue(board.helpText.isNotBlank())
        }
    }

    @Test
    fun governmentContracts_matchesIosTextProgressDaysAndRuralEstimate() {
        val hillLine = GovernmentContractsLine(
            id = 1L,
            stops = listOf(1L, 2L),
            days = listOf(
                GovernmentContractsLineDay(day = 2L, profit = Money(-90_000_000L)), // outside 7-day window on day 10
                GovernmentContractsLineDay(day = 8L, profit = Money(-4_000_000L)),
                GovernmentContractsLineDay(day = 9L, profit = Money(-2_000_000L)),
            ),
        )
        val offerRural = GovernmentContract(
            id = 10L,
            kind = GovernmentContractKind.RURAL_BRANCH,
            line = 1L,
            reward = Money(900_000_000L),
            offeredDay = 10L,
        )
        val estimated = ContractsFreightPresenter.estimatedRuralSubsidy(
            contract = offerRural,
            line = hillLine,
            today = 10L,
            regionMultiplier = 1L,
        )
        assertEquals(Money(270_000_000L), estimated)

        // Active rural branch + low emission at day 91 (matching iOS GovernmentContractsTextTests)
        val activeRural = GovernmentContract(
            id = 1L,
            kind = GovernmentContractKind.RURAL_BRANCH,
            line = 1L,
            reward = Money(900_000_000L),
            offeredDay = 0L,
            acceptedAt = 600L * 60L,
            progress = 88L,
            shortDays = 2L,
            earned = Money(1_000_000L),
            runsToday = 5L,
        )
        val activeLowEmission = GovernmentContract(
            id = 2L,
            kind = GovernmentContractKind.LOW_EMISSION,
            line = 1L,
            reward = Money(1_500_000_000L),
            offeredDay = 0L,
            acceptedAt = 600L * 60L,
            progress = 15L,
        )
        val offerAirport = GovernmentContract(
            id = 3L,
            kind = GovernmentContractKind.AIRPORT_LINK,
            airport = 1L,
            reward = Money(1_500_000_000L),
            offeredDay = 91L,
        )
        val depth = EconomyDepth(
            seed = 7u,
            regionMultiplier = 1L,
            startedDay = 0L,
            offer = offerAirport,
            active = listOf(activeRural, activeLowEmission),
            owed = Money(1_000_000L),
            paid = Money(5_000_000L),
            punctualityPaid = Money(2_500_000L),
            nextID = 4L,
        )
        val board = ContractsFreightPresenter.buildContractsBoard(
            economyDepth = depth,
            nowSeconds = 91L * GameTime.SECONDS_PER_DAY,
            lineNames = mapOf(1L to "Hill"),
            airportNames = mapOf(1L to TrilingualLabel("Shanhai Airport", "山海機場", "山海空港")),
            contractLines = listOf(hillLine),
            language = AdvisorLanguage.ENGLISH,
        )
        assertFalse(board.hasRoom)
        assertEquals("In hand 2 of 2", board.handText)
        assertEquals("Subsidies so far NT$ 50,000 (due on the 1st: NT$ 10,000)", board.totalsText)
        assertEquals("Punctuality bonuses so far NT$ 25,000", board.punctualityText)

        // Offer blocked because capacity is full (2/2)
        val airportCard = board.offers.first()
        assertEquals("Airport link reward: Shanhai Airport", airportCard.title)
        assertFalse(airportCard.canAccept)
        assertEquals(ContractStatus.OFFER, airportCard.status)

        // Active cards sorted by soonest deadline first: lowEmission (30 days left) before rural (90 days left)
        assertEquals(2, board.active.size)
        val clean = board.active[0]
        val rural = board.active[1]
        assertEquals(30L, clean.daysLeft)
        assertEquals(500L, clean.progressPermille)
        assertEquals(0.5f, clean.progressFraction, 1e-6f)
        assertEquals("15 / 30 days in a row", clean.progressText)
        assertNull(clean.warningText)

        assertEquals(90L, rural.daysLeft)
        assertEquals(500L, rural.progressPermille)
        assertEquals("Today 5 / 16 runs · 88 days met", rural.progressText)
        assertEquals("Earned so far NT$ 10,000", rural.earnedText)
        assertEquals("Too few trains for 2 days: it ends after 3 in a row.", rural.warningText)

        // On acceptance day (day 0), full duration remains
        val day0Board = ContractsFreightPresenter.buildContractsBoard(
            economyDepth = EconomyDepth(seed = 7u, regionMultiplier = 1L, startedDay = 0L, active = listOf(activeLowEmission)),
            nowSeconds = 600L * 60L,
            lineNames = mapOf(1L to "Hill"),
            language = AdvisorLanguage.ENGLISH,
        )
        assertEquals(GovernmentContracts.days(GovernmentContractKind.LOW_EMISSION), day0Board.active.first().daysLeft)
    }

    @Test
    fun contractsBoard_deduplicatesAndSortsSingleAndMultiRegionContractsAndGuardsBoundaries() {
        // Active contract that already met goal (>100% progress) -> CLAIMABLE & clamped to 1.0f
        val claimableGov = GovernmentContract(
            id = 1L,
            kind = GovernmentContractKind.AIRPORT_LINK,
            airport = 1L,
            reward = Money(300_000_000L),
            offeredDay = 0L,
            acceptedAt = 0L,
            progress = 99L, // > 7 required -> clamp to 100%
        )
        // Stale offer with duplicate ID 1 -> must be dropped in favor of active ID 1
        val duplicateOffer = claimableGov.copy(acceptedAt = null, progress = 0L)
        // Overdue active contract past deadline -> daysLeft clamped to 0, status EXPIRED
        val overdueGov = GovernmentContract(
            id = 2L,
            kind = GovernmentContractKind.LOW_EMISSION,
            line = 1L,
            reward = Money(100_000_000L),
            offeredDay = 0L,
            acceptedAt = 0L,
            progress = 3L,
        )
        // Results include active ID 1 (must be excluded), duplicate ID 5 (must appear once), and 7 distinct past results (cap 5)
        val pastResults = (3L..9L).map { id ->
            val c = GovernmentContract(
                id = id,
                kind = GovernmentContractKind.AIRPORT_LINK,
                airport = 1L,
                reward = Money(5_000_000L),
                offeredDay = 0L,
                acceptedAt = 0L,
                earned = if (id == 9L) Money(5_000_000L) else Money.ZERO,
            )
            GovernmentContractResult(contract = c, succeeded = id == 9L, day = id)
        } + GovernmentContractResult(contract = claimableGov, succeeded = true, day = 10L) +
            GovernmentContractResult(contract = overdueGov.copy(id = 5L), succeeded = false, day = 2L)

        val depth = EconomyDepth(
            seed = 7u,
            regionMultiplier = 1L,
            startedDay = 0L,
            offer = duplicateOffer,
            active = listOf(claimableGov, claimableGov.copy(progress = 10L), overdueGov),
            results = pastResults,
            nextID = 12L,
        )

        // Regional industry freight contracts: duplicate chapter ID + linkedGovId duplicate + valid completed/claimable
        val c01 = IndustryFreightChainSpec.cases.first { it.id == "C01" }
        val c06 = IndustryFreightChainSpec.cases.first { it.id == "C06" }
        val regionalEntries = listOf(
            RegionalFreightContractEntry(
                input = IndustryFreightContractInput(c01.chapterID, c01.elapsedDays, 0L, c01.stageObservations),
                isRewardClaimed = false,
            ),
            // Duplicate of tw:chapter:1 already claimed -> COMPLETED wins over CLAIMABLE
            RegionalFreightContractEntry(
                input = IndustryFreightContractInput(c01.chapterID, c01.elapsedDays, 0L, c01.stageObservations),
                isRewardClaimed = true,
            ),
            // Active chapter with explicit penalty
            RegionalFreightContractEntry(
                input = IndustryFreightContractInput(c06.chapterID, c06.elapsedDays, c06.deliveredFinalTonsSoFar, c06.stageObservations),
                isRewardClaimed = false,
                penaltyCents = 5_000_000L,
            ),
            // Linked to single-region government contract ID 1 -> must be deduplicated away
            RegionalFreightContractEntry(
                input = IndustryFreightContractInput("jp-kansai:chapter:1", 10L, 0L, emptyList()),
                linkedGovernmentContractId = 1L,
            ),
        )

        // Border portal contracts over MultiRegionContractsEngine (including 0-denominator target & negative days)
        val portal = MultiRegionContractsEngine.BorderPortalCatalog.japan.first()
        val flow = MultiRegionContractsEngine.RegionStatisticalSnapshot.PortalFlow.create(
            portalID = portal.id,
            outboundPassengers = 1_200L,
            inboundPassengers = 800L,
            headways = emptyList(),
        )
        assertNotNull(flow)
        val snapshot = MultiRegionContractsEngine.RegionStatisticalSnapshot.create(
            regionID = portal.fromRegion,
            capturedAtSeconds = 100L,
            dailyRevenue = Money(10_000_000L),
            dailyOperatingCost = Money(5_000_000L),
            cityGrowthRate = 10L,
            lineMetrics = emptyList(),
            portalFlows = listOfNotNull(flow),
        )
        val portalEntries = listOf(
            BorderPortalContractEntry(
                id = "portal-active",
                portal = portal,
                snapshot = snapshot,
                targetDailyPassengers = 0L, // 0 denominator -> must safely yield 0f progress!
                reward = Money(80_000_000L),
                penalty = Money(2_500_000L),
                deadlineDay = 250L,
            ),
            // Duplicate portal ID with expired deadline vs active -> ACTIVE beats EXPIRED
            BorderPortalContractEntry(
                id = "portal-active",
                portal = portal,
                snapshot = snapshot,
                targetDailyPassengers = 5_000L,
                reward = Money(80_000_000L),
                deadlineDay = 100L, // expired at day 200
            ),
        )

        val board = ContractsFreightPresenter.buildContractsBoard(
            economyDepth = depth,
            nowSeconds = 200L * GameTime.SECONDS_PER_DAY, // day 200: overdueGov deadline was day 120
            lineNames = mapOf(1L to "Pingxi Line"),
            airportNames = mapOf(1L to TrilingualLabel("Songshan Airport", "松山機場", "松山空港")),
            regionalFreightContracts = regionalEntries,
            borderPortalContracts = portalEntries,
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
        )

        // Duplicate offer ID 1 removed
        assertTrue(board.offers.isEmpty())
        // Claimable ID 1 clamped to 100%
        assertEquals(1, board.claimable.size)
        val claimCard = board.claimable.first()
        assertEquals(1_000L, claimCard.progressPermille)
        assertEquals(1f, claimCard.progressFraction, 0f)
        assertEquals(ContractStatus.CLAIMABLE, claimCard.status)

        // Overdue gov contract ID 2 has 0 days left (not negative!) and EXPIRED status
        val overdueCard = board.cards.first { it.governmentContractId == 2L }
        assertEquals(0L, overdueCard.daysLeft)
        assertEquals(ContractStatus.EXPIRED, overdueCard.status)

        // Linked multi-region contract jp-kansai:chapter:1 was deduplicated out
        assertTrue(board.cards.none { it.contractId == "jp-kansai:chapter:1" })

        // Duplicate tw:chapter:1 kept once as COMPLETED
        val twCards = board.cards.filter { it.contractId == c01.chapterID }
        assertEquals(1, twCards.size)
        assertEquals(ContractStatus.COMPLETED, twCards.first().status)

        // Active hk:chapter:1 carries formatted negative penalty
        val hkCard = board.cards.first { it.contractId == c06.chapterID }
        assertEquals(ContractStatus.ACTIVE, hkCard.status)
        assertEquals("NT$ -50,000", hkCard.penaltyText)

        // Border portal contract deduplicated and 0-denominator yielded 0f progress
        val portalCards = board.cards.filter { it.contractId == "portal-active" }
        assertEquals(1, portalCards.size)
        assertEquals(0f, portalCards.first().progressFraction, 0f)
        assertEquals(ContractStatus.ACTIVE, portalCards.first().status)
        assertEquals("NT$ -25,000", portalCards.first().penaltyText)

        // Stable keys are 100% unique across the entire unified list
        assertEquals(board.cards.size, board.cards.map { it.stableKey }.toSet().size)

        // Status bucket ordering strictly monotonic: CLAIMABLE -> ACTIVE -> OFFER -> COMPLETED -> EXPIRED
        val bucketOrder = board.cards.map {
            when (it.status) {
                ContractStatus.CLAIMABLE -> 0
                ContractStatus.ACTIVE -> 1
                ContractStatus.OFFER -> 2
                ContractStatus.COMPLETED -> 3
                ContractStatus.EXPIRED -> 4
            }
        }
        assertEquals(bucketOrder.sorted(), bucketOrder)
    }

    // endregion

    // region 4. Freight Express, Industry Chains, Tonnage Advice, Empty State & Invalid Inputs

    @Test
    fun freightExpress_emptyStates_distinguishNoFreightFromNoYards() {
        val noFreightEn = ContractsFreightPresenter.buildFreightExpress(
            freightWorld = null,
            language = AdvisorLanguage.ENGLISH,
        )
        assertFalse(noFreightEn.hasFreight)
        assertTrue(noFreightEn.isEmpty)
        assertEquals("This game has no freight.", noFreightEn.emptyStateText)
        assertNull(noFreightEn.totalsSummaryText)

        val noYardsZh = ContractsFreightPresenter.buildFreightExpress(
            freightWorld = FreightEngine.World(freight = FreightEngine.State()),
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
        )
        assertTrue(noYardsZh.hasFreight)
        assertTrue(noYardsZh.isEmpty)
        assertEquals("先在車站蓋貨運場，才能把路線改成貨運。", noYardsZh.emptyStateText)
        assertTrue(noYardsZh.expressHelpText.contains("40%") && noYardsZh.expressHelpText.contains("3 倍"))
    }

    @Test
    fun freightExpress_integratesFreightEngineChainsTonnageAdvisorAndNaNGuards() {
        val stationA = FreightEngine.Station(
            id = 1L,
            point = CatalogPlanPoint(10_000L, 10_000L),
            isOutsideConnection = true,
        )
        val stationB = FreightEngine.Station(
            id = 2L,
            point = CatalogPlanPoint(80_000L, 10_000L),
            isOutsideConnection = false,
        )
        val yardA = ExpressCargoYard(
            station = 1L,
            stock = 600L,
            product = ExpressCargoKind.GOODS,
            isExpress = true,
        )
        val yardB = ExpressCargoYard(
            station = 2L,
            stock = 1_200L,
            product = ExpressCargoKind.MATERIALS,
            isExpress = false,
        )
        val load = ExpressCargoTrainLoad(
            train = 10L,
            groups = listOf(
                ExpressCargoGroup(origin = 1L, kind = ExpressCargoKind.GOODS, loadedHour = 5L, tons = 120L),
            ),
        )
        val freightState = FreightEngine.State(
            facilities = listOf(yardA, yardB),
            loads = listOf(load),
            pendingRevenue = Money(45_000_000L),
            produced = 2_400L,
            delivered = 480L,
            spilled = 0L,
            lost = 0L,
            buildingMaterials = true,
            materials = listOf(FreightEngine.StationMaterials(station = 2L, tons = 3_500L, byTrain = 3_200L)),
            materialsReceived = 3_500L,
            pendingExport = Money(12_000_000L),
            exportedToday = 100L,
            exported = 400L,
        )
        val world = FreightEngine.World(
            freight = freightState,
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
            stations = listOf(stationA, stationB),
            lines = listOf(FreightEngine.Line(id = 7L, isFreight = true, trains = listOf(10L))),
            trains = listOf(FreightEngine.Train(id = 10L, cars = 4L, calls = listOf(1L, 2L))),
        )
        val c01 = IndustryFreightChainSpec.cases.first { it.id == "C01" }
        val snapshot = ContractsFreightPresenter.present(
            input = ContractsFreightInput(
                ruleModifiers = WorldRuleModifiers.STANDARD,
                freightWorld = world,
                stationNames = mapOf(1L to "Keelung Port", 2L to "Taipei Yard"),
                freightLineNames = mapOf(7L to "North Express Freight"),
                telemetryDailyTons = Double.NaN, // must not corrupt computed tons
                telemetryDailyRevenueDollars = Double.POSITIVE_INFINITY, // must not corrupt revenue
                industryChains = listOf(IndustryFreightChainInput("tw:recipe:port-industrial-export", c01.stageObservations)),
                industryCampaignRecords = listOf(IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.S, 14L, 684L)),
                consistAdvisors = listOf(
                    FreightConsistAdvisorInput(
                        id = "ok-consist",
                        lineName = "North Express Freight",
                        region = AdvisorRailRegion.TAIWAN,
                        leadType = FreightLeadTrainType.E500_CHU_KUANG,
                        cars = 20L,
                        cargoTons = 800L,
                    ),
                    FreightConsistAdvisorInput(
                        id = "invalid-consist",
                        lineName = "Bad Consist",
                        region = AdvisorRailRegion.TAIWAN,
                        cars = 0L, // invalid -> graceful unavailable fallback
                        cargoTons = -10L,
                    ),
                ),
            ),
            language = AdvisorLanguage.ENGLISH,
        )

        val freight = snapshot.freight
        assertFalse(freight.isEmpty)
        assertTrue(freight.hasFreight)
        assertEquals(1, freight.activeExpressYardCount)
        assertEquals(2, freight.totalYardCount)
        assertEquals(1, freight.expressTrainsOnBoardCount)
        assertEquals(120L, freight.expressOnBoardTons)
        assertEquals("120 t", freight.formattedExpressOnBoardTons)
        assertNotNull(freight.totalsSummaryText)
        assertTrue(freight.totalsSummaryText.orEmpty().contains("Sold outside: 400 t (100 t today)."))

        // Express yard at port produces 200 t/day * 40% = 80 t/day
        val expressYard = freight.yards.first { it.stationId == 1L }
        assertTrue(expressYard.isExpress)
        assertEquals("Express cargo", expressYard.expressBadgeLabel)
        assertEquals(80L, expressYard.dailySupplyTons)
        assertEquals(600f / 2_000f, expressYard.occupancyFraction, 1e-6f)

        // Storage rent on 3,200 t by train (200 t over 3,000 free * NT$10 = NT$2,000)
        assertEquals(200_000L, freight.storageRentCents)
        assertEquals("NT$ 2,000", freight.formattedStorageRent)
        assertEquals("NT$ 120,000", freight.formattedExportRevenue)

        // Active freight line carrying 120 t of 160 t (4 cars * 40 t)
        val lineRow = freight.lines.single()
        assertTrue(lineRow.carriesExpress)
        assertEquals("Carrying 120 t of 160 t on 1 train.", lineRow.carryingText)
        assertEquals(0.75f, lineRow.loadFraction, 1e-6f)

        // Industry supply chain evaluated via IndustryFreightChainEngine (C01: finalOutput=684)
        val chainRow = freight.industryChains.single()
        assertEquals(684L, chainRow.finalOutputTons)
        assertTrue(chainRow.isChainUnbroken)
        assertEquals("Freight Apprentice", freight.campaignRankTitle)
        assertEquals(1, freight.campaignCompletedChapters)
        assertEquals(15, freight.campaignTotalChapters)

        // Tonnage & siding advice: valid + invalid graceful fallback
        assertEquals(2, freight.consistAdvices.size)
        val okAdvice = freight.consistAdvices[0]
        assertTrue(okAdvice.isAvailable)
        assertNotNull(okAdvice.tonnageText)
        assertNotNull(okAdvice.shuntingText)
        val badAdvice = freight.consistAdvices[1]
        assertFalse(badAdvice.isAvailable)
        assertEquals("No estimate for this consist", badAdvice.tractionText)

        // Never contains NaN or Infinity anywhere in formatted text
        val allText = listOfNotNull(
            freight.formattedDailyTotalSupplyTons,
            freight.formattedExpressOnBoardTons,
            freight.formattedFreightRevenue,
            freight.formattedExportRevenue,
            freight.formattedStorageRent,
            freight.totalsSummaryText,
            freight.accessibilityText,
        ).joinToString(" ")
        assertFalse(allText.contains("NaN"))
        assertFalse(allText.contains("Infinity"))
    }

    // endregion

    // region 5. Verbatim iOS Trilingual Provenance & Pure-Kotlin / UI Guardrails

    @Test
    fun trilingualOutputs_matchApprovedIosSourcesVerbatim() {
        val repo = findRepositoryRoot()
        val worldRulesSwift = File(repo, "Sources/GamePresentation/WorldRules.swift").readText()
        val contractsSwift = File(repo, "Sources/GamePresentation/GovernmentContractsText.swift").readText()
        val freightSwift = File(repo, "Sources/GamePresentation/FreightText.swift").readText()
        val economySwift = File(repo, "Sources/GamePresentation/EconomyText.swift").readText()
        val displaySwift = File(repo, "Sources/GamePresentation/DisplayText.swift").readText()
        val jpAll = File(repo, "Sources/GamePresentation/Translations")
            .listFiles()
            ?.filter { it.name.startsWith("Japanese_") && it.extension == "swift" }
            ?.joinToString("\n") { it.readText() }
            .orEmpty()

        // Spot-check core EN / ZH / JA strings against actual iOS source files.
        val depth = EconomyDepth(
            seed = 1u,
            regionMultiplier = 1L,
            startedDay = 0L,
            offer = GovernmentContract(
                id = 1L,
                kind = GovernmentContractKind.LOW_EMISSION,
                line = 1L,
                reward = Money(1_500_000_000L),
                offeredDay = 0L,
            ),
        )
        val input = ContractsFreightInput(
            ruleModifiers = WorldRuleModifiers.SANDBOX,
            rulesAreFixed = true,
            economyDepth = depth,
            lineNames = mapOf(1L to "Line A"),
            freightWorld = null,
        )

        val en = ContractsFreightPresenter.present(input, AdvisorLanguage.ENGLISH)
        val zh = ContractsFreightPresenter.present(input, AdvisorLanguage.TRADITIONAL_CHINESE)
        val ja = ContractsFreightPresenter.present(input, AdvisorLanguage.JAPANESE)

        // All three languages produce distinct localized strings for titles and help text.
        assertEquals(3, setOf(en.worldRules.presetExplanation, zh.worldRules.presetExplanation, ja.worldRules.presetExplanation).size)
        assertEquals(3, setOf(en.contracts.sectionTitle, zh.contracts.sectionTitle, ja.contracts.sectionTitle).size)
        assertEquals(3, setOf(en.contracts.helpText, zh.contracts.helpText, ja.contracts.helpText).size)
        assertEquals(3, setOf(en.freight.expressHelpText, zh.freight.expressHelpText, ja.freight.expressHelpText).size)
        assertEquals(3, setOf(en.freight.emptyStateText, zh.freight.emptyStateText, ja.freight.emptyStateText).size)

        // Verbatim matches in iOS Swift files and Japanese translation shards.
        assertTrue(worldRulesSwift.contains(en.worldRules.presetTitle))
        assertTrue(worldRulesSwift.contains(zh.worldRules.presetTitle))
        assertTrue(jpAll.contains("\t${ja.worldRules.presetTitle}"))

        assertTrue(economySwift.contains(en.worldRules.uncountedWarning.orEmpty()))
        assertTrue(economySwift.contains(zh.worldRules.uncountedWarning.orEmpty()))
        assertTrue(jpAll.contains("\t${ja.worldRules.uncountedWarning.orEmpty()}"))

        assertTrue(contractsSwift.contains(en.contracts.sectionTitle))
        assertTrue(contractsSwift.contains(zh.contracts.sectionTitle))
        assertTrue(jpAll.contains("\t${ja.contracts.sectionTitle}"))

        assertTrue(contractsSwift.contains(en.contracts.helpText))
        assertTrue(contractsSwift.contains(zh.contracts.helpText))
        assertTrue(jpAll.contains("\t${ja.contracts.helpText}"))

        assertTrue(contractsSwift.contains(en.contracts.emptyOffersText))
        assertTrue(contractsSwift.contains(zh.contracts.emptyOffersText))
        assertTrue(jpAll.contains("\t${ja.contracts.emptyOffersText}"))

        assertTrue(displaySwift.contains(en.freight.emptyStateText.orEmpty()))
        assertTrue(displaySwift.contains(zh.freight.emptyStateText.orEmpty()))
        assertTrue(jpAll.contains("\t${ja.freight.emptyStateText.orEmpty()}"))

        assertTrue(freightSwift.contains("The yard makes"))
        assertTrue(freightSwift.contains("產量只有平常的"))
        assertTrue(jpAll.contains("生産量はふだんの{0}%になりますが"))
    }

    @Test
    fun architectureGuards_pureKotlinZeroBangNoNestedScrollAndThemeContrastSafe() {
        val mainDir = StringsAndWiringTestSources.mainDir()
        val presenterFile = File(mainDir, "kotlin/io/github/a91453/railwaygame/ContractsFreightPresenter.kt")
        val sectionFile = File(mainDir, "kotlin/io/github/a91453/railwaygame/ui/panels/ContractsFreightSection.kt")
        assertTrue("ContractsFreightPresenter.kt exists", presenterFile.isFile)
        assertTrue("ContractsFreightSection.kt exists", sectionFile.isFile)

        val presenterText = presenterFile.readText()
        val sectionText = sectionFile.readText()

        // Pure Kotlin boundary: zero android.* / androidx.* imports in Presenter
        val presenterImports = presenterText.lines().filter { it.trimStart().startsWith("import ") }
        assertTrue(
            "Presenter must not import android.* or androidx.*: $presenterImports",
            presenterImports.none { it.contains("android.") || it.contains("androidx.") },
        )

        // Zero !! operator in both production files (comments stripped)
        for ((name, text) in listOf(presenterFile.name to presenterText, sectionFile.name to sectionText)) {
            val codeLines = text.lines().filterNot { line ->
                val t = line.trim()
                t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")
            }
            assertTrue("$name must contain zero `!!` operators", codeLines.none { it.contains("!!") })
            assertTrue("$name must contain zero `.single(` calls", codeLines.none { it.contains(".single(") })
        }

        // Compose panel guardrails: no nested vertical scrolling, no fill-only amber/gold text, no Color.White
        val sectionCode = sectionText.lines()
            .filterNot { line ->
                val t = line.trim()
                t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")
            }
            .joinToString("\n")
        assertFalse("No nested verticalScroll", sectionCode.contains("verticalScroll("))
        assertFalse("No nested LazyColumn", sectionCode.contains("LazyColumn("))
        assertFalse("No fill-only accentAmber", Regex("""\bc\.accentAmber\b""").containsMatchIn(sectionCode))
        assertFalse("No fill-only accentGoldCta", Regex("""\bc\.accentGoldCta\b""").containsMatchIn(sectionCode))
        assertFalse("No hard-coded Color.White", sectionCode.contains("Color.White"))
    }

    private fun findRepositoryRoot(): File {
        var dir: File? = StringsAndWiringTestSources.mainDir().canonicalFile
        while (dir != null) {
            if (File(dir, "Sources/GamePresentation/WorldRules.swift").isFile) return dir
            dir = dir.parentFile
        }
        error("Repository root not found from ${File(".").canonicalPath}")
    }

    // endregion
}
