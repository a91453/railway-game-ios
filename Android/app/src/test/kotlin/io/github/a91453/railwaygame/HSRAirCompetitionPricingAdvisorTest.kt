package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1729: iOS decisions 1578 (`HSRAirCompetitionPricingTests.swift`)
 * and 1616 (`HSRAirCompetitionPricingAdvisorTests.swift`) in Kotlin. The 28
 * pinned signatures and their digest match the Swift ones character for
 * character; the advisor's cases are those iOS pins without a GameWorld.
 */
class HSRAirCompetitionPricingAdvisorTest {
    private val engine = HSRAirCompetitionPricingEngine
    private val advisor = HSRAirCompetitionPricingAdvisor
    private val registry = HSRAirCompetitionPricingRegistry.standard
    private val H = HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN
    private val X = HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS
    private val R = HSRAirCompetitionPricingRailTier.RAPID_REGIONAL
    private val L = HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL
    private val ALL = HSRAirCompetitionPricingServicePattern.ALL_STOP
    private val SEMI = HSRAirCompetitionPricingServicePattern.SEMI_FAST
    private val SUPER = HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS
    private val AIR = HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR
    private val PARALLEL = HSRAirCompetitionPricingRivalMode.PARALLEL_RAIL

    private fun corridor(
        tier: HSRAirCompetitionPricingRailTier = H,
        pattern: HSRAirCompetitionPricingServicePattern = SUPER,
        rival: HSRAirCompetitionPricingRivalMode = AIR,
        rivalTier: HSRAirCompetitionPricingRailTier? = null,
        rivalPattern: HSRAirCompetitionPricingServicePattern? = null,
        km: Long,
        railDelay: Long = 0,
        rivalDelay: Long = 0,
        railFare: Long = 0,
        rivalFare: Long = 0,
        cancel: Long = 0,
        trips: Long = 10_000,
        railMinutes: Long = 0,
    ) = HSRAirCompetitionPricingCase(
        "t", "", tier, pattern, rival, rivalTier, rivalPattern, km, railMinutes, 0,
        railDelay, rivalDelay, railFare, rivalFare, cancel, trips, "",
    )

    private fun priced(testCase: HSRAirCompetitionPricingCase): HSRAirCompetitionPricingQuote =
        (engine.quote(testCase) as HSRAirCompetitionPricingResult.Success).quote

    // MARK: - Engine (decision 1578)

    @Test
    fun registryShapeAndSelfCheck() {
        assertEquals(emptyList<String>(), engine.selfCheck(registry))
        assertEquals(4, registry.tierRules.size)
        assertEquals(HSRAirCompetitionPricingRailTier.entries.toSet(), registry.tierRules.map { it.tier }.toSet())
        assertEquals(6, registry.patternRules.size)
        assertEquals(9, registry.sharePoints.size)
        assertEquals(12, HSRAirCompetitionPricingRegistry.standardScenarios.size)
        assertEquals(16, HSRAirCompetitionPricingRegistry.standardAuditCases.size)
        assertEquals(28, engine.allStandardCases.map { it.id }.toSet().size)
        assertEquals(25L, registry.tierRule(H)?.stationAccessMinutes)
        assertEquals(
            listOf(
                "tier.fareBrackets", "tier.minimumFares", "tier.accessMinutes", "tier.maxKm",
                "pattern.speedsAndSurcharges", "share.timeRatioCurve", "delay.weightPermille", "price.tolerance",
                "price.shareShift", "price.demandSuppression", "typhoon.divert", "satisfaction.weights",
                "scenario.numbers",
            ),
            registry.pendingAssumptions,
        )
        val broken = registry.copy(sharePoints = registry.sharePoints.toMutableList().also { it[4] = it[4].copy(railBps = 9_000) })
        assertFalse(engine.selfCheck(broken).isEmpty())
        val untapered = registry.copy(fareBrackets = registry.fareBrackets.toMutableList().also { it[1] = it[1].copy(unitsPer100Km = 5_000) })
        assertFalse(engine.selfCheck(untapered).isEmpty())
    }

    @Test
    fun everyStandardCaseMatchesItsSwiftSignature_andTheDigestIsPinned() {
        for (testCase in engine.allStandardCases) {
            assertEquals(testCase.id, testCase.expected, engine.signature(testCase))
        }
        assertEquals(emptyList<String>(), engine.mismatches())
        assertEquals(HSRAirCompetitionPricingRegistry.EXPECTED_DIGEST, engine.signatureDigest())
        assertEquals("d6836b1a6a919710", engine.signatureDigest())
        assertEquals("cbf29ce484222325", engine.fnv1a64(""))
        assertEquals("af63dc4c8601ec8c", engine.fnv1a64("a"))
    }

    @Test
    fun faresTaperAndRiseByTierAndPattern() {
        for (rule in registry.tierRules) {
            for (part in HSRAirCompetitionPricingFarePart.entries) {
                val brackets = registry.brackets(rule.tier, part)
                if (brackets.isEmpty()) continue
                var previous = Long.MAX_VALUE
                for (km in 0 until rule.maxKm) {
                    val step = engine.taperedHundredthsOf(km + 1, brackets) - engine.taperedHundredthsOf(km, brackets)
                    assertTrue("${rule.tier} $part $km", step <= previous)
                    previous = step
                }
            }
        }
        assertEquals(14_080L, engine.railFare(H, SUPER, 515))
        assertEquals(16_140L, engine.airFare(515))
        assertEquals(150L, engine.railFare(L, ALL, 1))
        assertEquals(190L + 520L, engine.railFare(X, ALL, 1))
        val fares = listOf(L to ALL, R to ALL, X to ALL, H to ALL, H to SEMI, H to SUPER).map { engine.railFare(it.first, it.second, 100)!! }
        assertEquals(fares.sorted(), fares)
        assertEquals(fares.size, fares.toSet().size)
        assertNull(engine.railFare(X, SUPER, 100))
    }

    @Test
    fun curveAndDelayWeight() {
        for (point in registry.sharePoints) assertEquals(point.railBps, engine.timeShareBps(point.ratioPermille))
        assertEquals(300L, engine.timeShareBps(99_999))
        assertEquals(8_350L, engine.timeShareBps(900))
        assertEquals(0L, engine.delayPenaltyMinutes(0))
        assertEquals(3L, engine.delayPenaltyMinutes(1))
        assertEquals(36L, engine.delayPenaltyMinutes(12))
        assertEquals(147L, engine.delayPenaltyMinutes(49))
        assertEquals(151L, engine.delayPenaltyMinutes(50))
        assertEquals(1_250L, engine.effectiveTolerancePermille(0))
        assertEquals(1_120L, engine.effectiveTolerancePermille(2))
        assertEquals(970L, engine.effectiveTolerancePermille(12))
        assertEquals(600L, engine.effectiveTolerancePermille(600))
        var previous = priced(corridor(km = 515))
        for (delay in 1L..30L) {
            val next = priced(corridor(km = 515, railDelay = delay))
            assertTrue(next.railShareBps <= previous.railShareBps)
            assertTrue(next.railFareCeiling <= previous.railFareCeiling)
            assertTrue(next.railSatisfactionPermille <= previous.railSatisfactionPermille)
            assertEquals(25L + 144L + engine.delayPenaltyMinutes(delay), next.railPerceivedMinutes)
            previous = next
        }
    }

    @Test
    fun naturalCurveKeepsItsDistanceBands() {
        var previous = Long.MAX_VALUE
        for (km in 150L..3_000L step 50L) {
            val share = engine.naturalRailShareBps(km)!!
            assertTrue("$km", share <= previous)
            previous = share
        }
        var firstHalf: Long? = null
        for (km in 150L..3_000L step 10L) {
            val share = engine.naturalRailShareBps(km)!!
            if (km <= 300) assertTrue("$km", share >= 8_500)
            if (km in 500L..800L) assertTrue("$km: $share", share in 6_000L..8_200L)
            if (km >= 1_600) assertTrue("$km", share <= 3_000)
            if (firstHalf == null && share <= 5_000) firstHalf = km
        }
        assertTrue(engine.naturalRailShareBps(1_300)!! in 4_800L..5_200L)
        assertTrue(firstHalf!! in 1_250L..1_350L)
    }

    @Test
    fun priceToleranceAndTyphoons() {
        val edge = priced(corridor(km = 515, railFare = 17_600))
        val over = priced(corridor(km = 515, railFare = 17_620))
        assertEquals(edge.timeShareBps, edge.railShareBps)
        assertEquals(HSRAirCompetitionPricingConstants.SHARE_SHIFT_BPS_PER_PERMILLE, edge.railShareBps - over.railShareBps)
        val clamped = priced(corridor(km = 515, railFare = 56_320))
        assertEquals(0L, clamped.railShareBps)
        assertEquals(600L, clamped.demandPermille)
        val full = priced(corridor(km = 1_069, cancel = 1_000))
        assertEquals(10_000L, full.railShareBps)
        assertEquals(0L, full.rivalTrips)
        var last = 0L
        for (cancel in 0L..1_000L step 50L) {
            val next = priced(corridor(km = 1_069, cancel = cancel))
            assertTrue(next.railShareBps >= last)
            last = next.railShareBps
        }
    }

    @Test
    fun deterministicRandomCorridorsConserve() {
        var seed = 1_578uL
        fun next(bound: Int): Long {
            seed = seed * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((seed shr 33) % bound.toULong()).toLong()
        }
        val tiers = HSRAirCompetitionPricingRailTier.entries
        val patterns = HSRAirCompetitionPricingServicePattern.entries
        var count = 0
        repeat(6_000) {
            val air = next(2) == 0L
            val tier = tiers[next(tiers.size).toInt()]
            val pattern = patterns[next(patterns.size).toInt()]
            val rivalTier = if (air) null else tiers[next(tiers.size).toInt()]
            val km = 1 + next(3_000)
            val railDelay = next(60)
            val rivalDelay = next(60)
            val railFare = if (next(3) == 0L) next(60_000) else 0L
            val rivalFare = if (next(3) == 0L) next(60_000) else 0L
            val cancel = if (air && next(4) == 0L) next(1_001) else 0L
            val trips = next(200_000)
            val railMinutes = if (next(4) == 0L) next(900) else 0L
            val testCase = corridor(
                tier, pattern, if (air) AIR else PARALLEL, rivalTier, if (air) null else ALL,
                km, railDelay, rivalDelay, railFare, rivalFare, cancel, trips, railMinutes,
            )
            val quote = (engine.quote(testCase) as? HSRAirCompetitionPricingResult.Success)?.quote ?: return@repeat
            count += 1
            assertTrue(quote.signature, quote.sharesConserve)
            assertTrue(quote.signature, quote.railShareBps in 0L..10_000L)
            assertEquals(quote.signature, testCase.dailyTrips, quote.railTrips + quote.rivalTrips + quote.tripsKeptHome)
            assertTrue(quote.signature, quote.demandPermille in 0L..1_000L)
            assertTrue(quote.signature, quote.railSatisfactionPermille in 0L..1_000L)
            assertTrue(quote.signature, quote.railFareCeiling >= 0L)
            assertEquals(quote.signature, quote.railTrips * quote.railFare, quote.railRevenue)
        }
        assertTrue(count > 1_000)
    }

    @Test
    fun everyRejection() {
        assertEquals("reject:distanceOutOfRange", engine.signature(corridor(km = 0)))
        assertEquals("reject:distanceOutOfRange", engine.signature(corridor(km = 3_001)))
        assertEquals("reject:distanceOutOfRange", engine.signature(corridor(L, ALL, PARALLEL, R, ALL, km = 151)))
        assertEquals("reject:patternNotOffered", engine.signature(corridor(R, SEMI, km = 200)))
        assertEquals("reject:rivalNotOffered", engine.signature(corridor(km = 149)))
        assertEquals("reject:rivalNotOffered", engine.signature(corridor(rivalTier = X, km = 500)))
        assertEquals("reject:rivalNotOffered", engine.signature(corridor(rival = PARALLEL, km = 500)))
        assertEquals("reject:rivalNotOffered", engine.signature(corridor(rival = PARALLEL, rivalTier = L, rivalPattern = ALL, km = 200)))
        assertEquals("reject:invalidMinutes", engine.signature(corridor(km = 500, railDelay = -1)))
        assertEquals("reject:invalidMinutes", engine.signature(corridor(km = 500, railMinutes = 2_001)))
        assertEquals("reject:invalidFare", engine.signature(corridor(km = 500, rivalFare = -1)))
        assertEquals("reject:invalidPermille", engine.signature(corridor(km = 500, cancel = 1_001)))
        assertEquals("reject:invalidTrips", engine.signature(corridor(km = 500, trips = -1)))
    }

    // MARK: - Advisor (decision 1616)

    @Test
    fun distanceTierPatternAndDelayReads() {
        assertEquals(0L, advisor.squareRoot(0))
        assertEquals(1L, advisor.squareRoot(1))
        assertEquals(3L, advisor.squareRoot(15))
        assertEquals(4L, advisor.squareRoot(16))
        assertEquals(22_080_000L, advisor.squareRoot(22_080_000L * 22_080_000L))
        assertEquals(64_000L, advisor.UNITS_PER_KILOMETRE)
        assertEquals(345, advisor.kilometres(345L * 64_000L))
        assertEquals(1, advisor.kilometres(0))
        assertEquals(2, advisor.kilometres(96_000)) // 1.5 km, half up
        // iOS: a short line of standard trains is local; a passing pattern rapid; the EMU3000's fare class a limited express.
        assertEquals(L, advisor.tierOf(false, false, false, 0, 40))
        assertEquals(R, advisor.tierOf(false, false, false, 1, 60))
        assertEquals(R, advisor.tierOf(false, false, true, 0, 60))
        assertEquals(X, advisor.tierOf(false, true, true, 0, 100))
        assertEquals(H, advisor.tierOf(true, false, false, 0, 345))
        // Longer than a tier runs: the next that does.
        assertEquals(R, advisor.tierOf(false, false, false, 0, 200))
        assertEquals(X, advisor.tierOf(false, false, false, 0, 345))
        assertEquals(H, advisor.tierOf(false, false, false, 0, 1_500))
        assertNull(advisor.tierOf(true, false, false, 0, 3_001))
        // Patterns: 6 stops, 4 between the ends.
        assertEquals(SUPER, advisor.pattern(H, 3, 6))
        assertEquals(SEMI, advisor.pattern(H, 1, 6))
        assertEquals(ALL, advisor.pattern(H, 0, 6))
        assertEquals(ALL, advisor.pattern(X, 3, 6))
        // Delay: half up, early arrivals already none, capped.
        assertEquals(0, advisor.averageDelayMinutes(0, 0))
        assertEquals(2, advisor.averageDelayMinutes(90, 1))
        assertEquals(1, advisor.averageDelayMinutes(89, 1))
        assertEquals(0, advisor.averageDelayMinutes(29, 1))
        assertEquals(12, advisor.averageDelayMinutes(720 * 3, 3))
        assertEquals(2_000, advisor.averageDelayMinutes(Int.MAX_VALUE.toLong(), 1))
    }

    @Test
    fun defaultFaresAreGameCoresStandardAndHighSpeedFares() {
        val squared = (345L * 64_000L).let { it * it }
        assertEquals(1_500L, advisor.defaultCorridorFareCents(squared, highSpeed = false))
        // 22,080,000 units × 135 / 6,400,000, half up: NT$466.
        assertEquals(46_600L, advisor.highSpeedFareCents(squared))
        assertEquals(46_600L, advisor.defaultCorridorFareCents(squared, highSpeed = true))
        // A short high-speed hop is never under the standard fare.
        assertEquals(1_500L, advisor.defaultCorridorFareCents((5L * 64_000L).let { it * it }, highSpeed = true))
    }

    @Test
    fun aHighSpeedLineIsQuotedAgainstFlights_atTheFareChargedNow() {
        val insight = advisor.insight(7, "Main", 345, H, ALL, 0, CorridorDelaySource.NoRecord, 46_600, 46_600, AdvisorLanguage.ENGLISH)!!
        val expected = priced(advisor.corridorCase(H, ALL, 345, 0, 0))
        assertEquals(345, insight.km)
        assertTrue(insight.comparesWithFlights)
        assertTrue(insight.isPunctual)
        assertEquals(expected.railShareBps.toInt(), insight.railShareBps)
        assertEquals(expected.rivalShareBps.toInt(), insight.rivalShareBps)
        assertEquals(10_000, insight.railShareBps + insight.rivalShareBps)
        assertEquals(0, insight.railDelayPenaltyMinutes)
        assertEquals(1_250, insight.railTolerancePermille)
        assertEquals(46_600L * 1_250 / 1_000 / 100 * 100, insight.health.fareCeilingCents)
        assertEquals(58_200L, insight.health.fareCeilingCents)
        assertEquals(CorridorPricingHealth.Level.PREMIUM_ROOM, insight.health.level)
        assertEquals("Longest line Main: about 345 km, run as all-stations high-speed rail.", insight.corridorText)
        assertEquals("No delays recorded yet, so riders count it as on time.", insight.delayText)
        assertEquals("Riders will pay up to NT$582 end to end; this fare charges NT$466.", insight.healthText)
        val rail = (expected.railShareBps + 50) / 100
        val air = (expected.rivalShareBps + 50) / 100
        assertEquals("Against flights this far: trains about $rail% of travellers, planes $air%.", insight.airText)
    }

    @Test
    fun aShortLocalLineIsSetAgainstAParallelLine() {
        val local = advisor.insight(1, "Branch", 40, L, ALL, 0, CorridorDelaySource.NoRecord, 1_500, 1_500, AdvisorLanguage.ENGLISH)!!
        assertFalse(local.comparesWithFlights)
        assertNull(local.airText)
        assertEquals(CorridorPricingHealth.Level.PREMIUM_ROOM, local.health.level)
        // A tier that does not run that far is no corridor.
        assertNull(advisor.insight(1, "Branch", 400, L, ALL, 0, CorridorDelaySource.NoRecord, 1_500, 1_500, AdvisorLanguage.ENGLISH))
        // No fare, no quote.
        assertNull(advisor.insight(1, "Branch", 40, L, ALL, 0, CorridorDelaySource.NoRecord, 0, 0, AdvisorLanguage.ENGLISH))
    }

    @Test
    fun aDelayedCorridorFeelsLongerAndHoldsALowerFare() {
        val onTime = priced(advisor.corridorCase(H, SUPER, 515, 0, 0))
        val late = priced(advisor.corridorCase(H, SUPER, 515, 12, 0))
        assertEquals(36L, late.railDelayPenaltyMinutes)
        assertTrue(late.railTolerancePermille < onTime.railTolerancePermille)
        assertTrue(late.railFareCeiling < onTime.railFareCeiling)
        assertTrue(late.railShareBps < onTime.railShareBps)
        assertTrue(late.railSatisfactionPermille < onTime.railSatisfactionPermille)
        val text = advisor.delayText(12, 36, CorridorDelaySource.FinishedTrips(10), AdvisorLanguage.ENGLISH)
        assertTrue(text, text.contains("12 min") && text.contains("36 min"))
        assertTrue(advisor.delayText(1, 3, CorridorDelaySource.TrainsRunning(2), AdvisorLanguage.ENGLISH).startsWith("On time"))
        val insight = advisor.insight(3, "Main", 515, H, SUPER, 12, CorridorDelaySource.TrainsRunning(4), 10_000, 10_000, AdvisorLanguage.ENGLISH)!!
        assertFalse(insight.isPunctual)
        assertEquals(970, insight.health.tolerancePermille)
        assertEquals(9_700L, insight.health.fareCeilingCents)
        assertEquals(CorridorPricingHealth.Level.OVER_CEILING, insight.health.level)
        assertEquals("Average delay 12 min feels like 36 min to riders, about three times as long.", insight.delayText)
    }

    @Test
    fun aFareAboveTheToleranceIsWarnedAndLosesShare() {
        val now = advisor.insight(1, "Main", 345, X, ALL, 0, CorridorDelaySource.NoRecord, 1_500, 1_500, AdvisorLanguage.ENGLISH)!!
        val dear = advisor.insight(1, "Main", 345, X, ALL, 0, CorridorDelaySource.NoRecord, 1_500, 3_000, AdvisorLanguage.ENGLISH)!!
        assertEquals(3_000L, dear.health.fareProposedCents)
        assertEquals(CorridorPricingHealth.Level.OVER_CEILING, dear.health.level)
        assertTrue(dear.railShareBps < now.railShareBps)
        assertTrue(dear.demandPermille < now.demandPermille)
        assertTrue(dear.healthText, dear.healthText.contains("expect fewer riders"))
        assertEquals("This fare, NT$30 end to end, is above the NT$18 riders will pay: expect fewer riders.", dear.healthText)
        // The rail fare the engine priced is the reference moved by the same ratio.
        val reference = HSRAirCompetitionPricingEngine.railFare(X, ALL, 345)!!
        val quoted = priced(advisor.corridorCase(X, ALL, 345, 0, reference * 2))
        assertEquals(quoted.railShareBps.toInt(), dear.railShareBps)
    }

    @Test
    fun theAirOfferSaysHowTrainsWouldShareACorridorOf150KmOrMore() {
        assertNull(advisor.airRouteRailCompetitionHint(149, null, SUPER, 0, AdvisorLanguage.ENGLISH))
        assertNull(advisor.airRouteRailCompetitionHint(3_001, null, SUPER, 0, AdvisorLanguage.ENGLISH))
        val natural = engine.naturalRailShareBps(1_300)!!
        val benchmark = advisor.airRouteRailCompetitionHint(1_300, null, SUPER, 0, AdvisorLanguage.ENGLISH)!!
        assertTrue(benchmark, benchmark.contains("on-time direct"))
        assertTrue(benchmark, benchmark.contains("about ${(natural + 50) / 100}%"))
        assertTrue(benchmark, benchmark.contains("planes ${(10_000 - natural + 50) / 100}%"))
        val own = advisor.airRouteRailCompetitionHint(345, "Main", ALL, 0, AdvisorLanguage.ENGLISH)!!
        assertTrue(own, own.contains("like Main"))
        val share = priced(advisor.corridorCase(H, ALL, 345, 0, 0)).railShareBps
        assertTrue(own, own.contains("about ${(share + 50) / 100}%"))
    }

    @Test
    fun everySentenceHasChineseAndJapanese() {
        val ja = advisor.insight(1, "Main", 345, H, ALL, 0, CorridorDelaySource.NoRecord, 46_600, 10_000_000, AdvisorLanguage.JAPANESE)!!
        for (line in listOf(ja.corridorText, ja.delayText, ja.healthText, ja.airText ?: "")) {
            assertFalse(line, line.contains("riders") || line.contains("Longest"))
            assertFalse(line, line.contains("新幹線"))
            assertFalse(line, line.contains("折返し"))
        }
        assertTrue(ja.corridorText, ja.corridorText.contains("高速鉄道"))
        assertTrue(ja.healthText, ja.healthText.contains("利用者が減る見込みです。"))
        assertFalse(ja.healthText, ja.healthText.contains("：利用者が減ります"))
        val zh = advisor.insight(1, "Main", 345, H, ALL, 0, CorridorDelaySource.NoRecord, 46_600, 46_600, AdvisorLanguage.TRADITIONAL_CHINESE)!!
        assertTrue(zh.corridorText, zh.corridorText.contains("高速鐵路"))
        assertEquals("最長的路線 Main：約 345 公里，以高速鐵路站站停計。", zh.corridorText)
        assertEquals("旅客全程最多願意付 NT$582；這個票價收 NT$466。", zh.healthText)
        val ownJA = advisor.airRouteRailCompetitionHint(345, "Main", ALL, 0, AdvisorLanguage.JAPANESE)!!
        assertTrue(ownJA, ownJA.contains("高速鉄道") && !ownJA.contains("新幹線"))
        val ownZH = advisor.airRouteRailCompetitionHint(345, "Main", ALL, 0, AdvisorLanguage.TRADITIONAL_CHINESE)!!
        assertTrue(ownZH, ownZH.contains("高速鐵路"))
        val directJA = advisor.airRouteRailCompetitionHint(500, null, SUPER, 0, AdvisorLanguage.JAPANESE)!!
        assertTrue(directJA, directJA.contains("高速鉄道") && !directJA.contains("新幹線"))
        val directZH = advisor.airRouteRailCompetitionHint(500, null, SUPER, 0, AdvisorLanguage.TRADITIONAL_CHINESE)!!
        assertTrue(directZH, directZH.contains("高速鐵路直達車"))
        for (language in AdvisorLanguage.entries) {
            for (tier in HSRAirCompetitionPricingRailTier.entries) {
                for (pattern in HSRAirCompetitionPricingServicePattern.entries) {
                    assertNotNull(advisor.tierText(tier, pattern, language).takeIf { it.isNotBlank() })
                }
            }
        }
    }
}
