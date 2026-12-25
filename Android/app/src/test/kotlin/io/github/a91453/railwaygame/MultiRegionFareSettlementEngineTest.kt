package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.FareCabinClass.LIMITED_EXPRESS
import io.github.a91453.railwaygame.FareCabinClass.LOCAL
import io.github.a91453.railwaygame.FareCabinClass.SHINKANSEN_GREEN
import io.github.a91453.railwaygame.FareCabinClass.SHINKANSEN_NON_RESERVED
import io.github.a91453.railwaygame.FareCabinClass.SHINKANSEN_RESERVED
import io.github.a91453.railwaygame.MultiRegionFareSettlementEngine as Engine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2119: `MultiRegionFareSettlementSpec.kt` and
 * `MultiRegionFareSettlementEngine.kt` against iOS decision 1486.
 *
 * The first part is every test of iOS's `MultiRegionFareSettlementTests.swift`
 * under its own name, on the same pinned values. The rest pins every step of
 * every table, compares the tables, types and fields with the Swift sources,
 * and re-reckons [swiftDigests], which the Swift sources themselves printed
 * (`docs/decisions/2119.md` has the program).
 */
class MultiRegionFareSettlementEngineTest {
    /** iOS's `auditPins`: a fare is `[base, express, green, nozomi, total]`. */
    private val auditPins: Map<String, List<Long>> = mapOf(
        "fare-local-1" to listOf(150, 0, 0, 0, 150),
        "fare-local-435" to listOf(870, 0, 0, 0, 870),
        "fare-limitedExpress-1500" to listOf(2_600, 1_580, 0, 0, 4_180),
        "fare-shinkansenNonReserved-5526" to listOf(8_110, 3_500, 0, 0, 11_610),
        "fare-shinkansenReserved-nozomi-5526" to listOf(8_110, 4_030, 0, 530, 12_670),
        "fare-shinkansenGreen-nozomi-11749" to listOf(12_770, 4_500, 7_790, 1_050, 26_110),
        "five-region-fare" to listOf(12_770, 5_030, 0, 1_050, 18_850),
        "five-region-base" to listOf(1_222, 3_511, 1_718, 3_592, 2_727),
        "five-region-surcharge" to listOf(582, 1_672, 818, 1_710, 1_298),
        "five-region-totals" to listOf(1_804, 5_183, 2_536, 5_302, 4_025),
        "five-region-locked-kinds" to listOf(6_561, 5_302, 6_987),
        "kansai-hankyu-sakaisuji" to listOf(843, 157, 1_000),
        "kansai-midosuji-kita-osaka" to listOf(506, 174, 680),
        "kansai-hanshin-kintetsu" to listOf(202, 658, 860),
        "split-7-thirds" to listOf(3, 2, 2),
        "split-13-fifths" to listOf(3, 3, 3, 2, 2),
        "split-997-five-region" to listOf(95, 274, 134, 281, 213),
        "split-7-five-region" to listOf(1, 2, 1, 2, 1),
        "split-13-five-region" to listOf(1, 3, 2, 4, 3),
        "pass-corridor" to listOf(10_263, 19_873, 6_915, 9_949),
        "pass-kansai" to listOf(2_800),
        "money-from-yen" to listOf(0, 21, 42, 63, 125, 288_958, 979_167),
    )

    private val engine = Engine()

    private fun pin(name: String): List<Long> = auditPins.getValue(name)

    private fun parts(fare: FareBreakdown): List<Long> =
        listOf(fare.baseFareYen, fare.expressYen, fare.greenYen, fare.nozomiSupplementYen, fare.totalYen)

    private fun <T> value(outcome: FareSettlementOutcome<T>): T =
        checkNotNull(outcome.getOrNull()) { "refused: ${outcome.errorOrNull()}" }

    private fun fare(distance: Long, cabin: FareCabinClass, nozomi: Boolean = false): FareBreakdown =
        value(engine.calculateFare(distance, cabin, nozomi))

    private fun leg(region: RegionID, operator: String, distance: Long, player: Boolean = false, unlocked: Boolean = true) =
        ThroughJourneyLeg(region, operator, distance, isPlayerOperated = player, isUnlockedRegion = unlocked)

    /** Tokyo to Hakata on the Tokaido and Sanyo Shinkansen, cut at the portals (game test distances, 1,174.9 km in all). */
    private val fiveRegion = listOf(
        leg(RegionID.JP_TOKYO, "jr-central", 1_124L),
        leg(RegionID.JP_NAGOYA, "jr-central", 3_230L),
        leg(RegionID.JP_KANSAI, "jr-central", 1_581L),
        leg(RegionID.JP_SANYO, "jr-west", 3_305L),
        leg(RegionID.FUKUOKA, "jr-west", 2_509L),
    )

    // region Fares (iOS's tests)

    @Test
    fun standardTablesAreValid() {
        assertEquals(emptyList<FareTableIssue>(), engine.validateBrackets())
        assertEquals(emptyList<FareTableIssue>(), JapanFareSchedule.STANDARD.validateBrackets())
    }

    @Test
    fun pinnedFares() {
        assertEquals("the minimum fare", pin("fare-local-1"), parts(fare(1L, LOCAL)))
        assertEquals(pin("fare-local-435"), parts(fare(435L, LOCAL)))
        assertEquals(pin("fare-limitedExpress-1500"), parts(fare(1_500L, LIMITED_EXPRESS)))
        assertEquals(pin("fare-shinkansenNonReserved-5526"), parts(fare(5_526L, SHINKANSEN_NON_RESERVED)))
        assertEquals(pin("fare-shinkansenReserved-nozomi-5526"), parts(fare(5_526L, SHINKANSEN_RESERVED, nozomi = true)))
        assertEquals(pin("fare-shinkansenGreen-nozomi-11749"), parts(fare(11_749L, SHINKANSEN_GREEN, nozomi = true)))
    }

    @Test
    fun faresNeverFallWithDistanceAndClassesKeepTheirOrder() {
        var previous = List(5) { 0L }
        var previousNozomi = List(5) { 0L }
        for (distance in 1L..Engine.MAXIMUM_DISTANCE_TENTHS_KM) {
            val totals = FareCabinClass.entries.map { fare(distance, it).totalYen }
            val nozomi = FareCabinClass.entries.map { fare(distance, it, nozomi = it.isShinkansen).totalYen }
            for (row in listOf(totals, nozomi)) {
                assertTrue(
                    "classes out of order at $distance tenths of a km: $row",
                    row[0] < row[1] && row[1] <= row[2] && row[2] < row[3] && row[3] < row[4],
                )
            }
            for (index in totals.indices) {
                assertTrue(
                    "${FareCabinClass.entries[index]} falls at $distance tenths of a km",
                    totals[index] >= previous[index] && nozomi[index] >= previousNozomi[index],
                )
            }
            previous = totals
            previousNozomi = nozomi
        }
    }

    @Test
    fun nozomiSupplementOnlyOnReservedAndGreenSeats() {
        assertEquals(
            fare(5_526L, SHINKANSEN_NON_RESERVED).copy(isNozomiClass = true),
            fare(5_526L, SHINKANSEN_NON_RESERVED, nozomi = true),
        )
        assertEquals(0L, fare(5_526L, SHINKANSEN_NON_RESERVED, nozomi = true).nozomiSupplementYen)
        assertTrue(fare(5_526L, SHINKANSEN_RESERVED, nozomi = true).nozomiSupplementYen > 0L)
        assertTrue(fare(5_526L, SHINKANSEN_GREEN, nozomi = true).nozomiSupplementYen > 0L)
    }

    @Test
    fun refusesBadDistancesAndNozomiOffTheShinkansen() {
        assertEquals(FareSettlementError.InvalidDistance, engine.calculateFare(0L, LOCAL, false).errorOrNull())
        assertEquals(FareSettlementError.InvalidDistance, engine.calculateFare(-5L, SHINKANSEN_GREEN, true).errorOrNull())
        assertEquals(
            FareSettlementError.DistanceTooLong,
            engine.calculateFare(Engine.MAXIMUM_DISTANCE_TENTHS_KM + 1L, LOCAL, false).errorOrNull(),
        )
        assertEquals(FareSettlementError.NozomiClassRequiresShinkansen, engine.calculateFare(100L, LOCAL, true).errorOrNull())
        assertEquals(FareSettlementError.NozomiClassRequiresShinkansen, engine.calculateFare(100L, LIMITED_EXPRESS, true).errorOrNull())
    }

    @Test
    fun brokenTablesAreFoundAndRefused() {
        val broken = JapanFareSchedule(
            conventionalBase = listOf(DistanceFareBracket(5L, 1_000L), DistanceFareBracket(5L, 2_000L)),
            conventionalMinimumYen = -1L,
            shinkansenBase = emptyList(),
            shinkansenMinimumYen = 200L,
            limitedExpress = listOf(ExpressSurchargeStep(null, 900L), ExpressSurchargeStep(null, 800L)),
            shinkansenNonReserved = listOf(ExpressSurchargeStep(500L, 1_000L)),
            reservedSeatYen = 530L,
            green = JapanFareTables.green,
            nozomiSupplement = listOf(ExpressSurchargeStep(500L, -1L), ExpressSurchargeStep(null, 10L)),
        )
        assertEquals(
            setOf(
                "conventionalBase.firstBracketNotAtZero", "conventionalBase.boundsNotIncreasing", "conventionalBase.rateIncreasesWithDistance",
                "shinkansenBase.emptyTable", "limitedExpress.openEndNotLast", "limitedExpress.chargeDecreasesWithDistance",
                "shinkansenNonReserved.missingOpenEnd", "nozomiSupplement.negativeAmount", "conventionalMinimumYen.negativeAmount",
            ),
            broken.validateBrackets().map { "${it.table}.${it.problem.rawValue}" }.toSet(),
        )
        assertEquals(FareSettlementError.InvalidFareTables, Engine(broken).calculateFare(100L, LOCAL, false).errorOrNull())
    }

    @Test
    fun overflowIsRefusedNotWrapped() {
        val huge = Engine(
            JapanFareSchedule.STANDARD.copy(
                conventionalBase = listOf(DistanceFareBracket(0L, Long.MAX_VALUE / 2L)),
                reservedSeatYen = Long.MAX_VALUE,
            ),
        )
        assertEquals(FareSettlementError.ArithmeticOverflow, huge.calculateFare(3L, LOCAL, false).errorOrNull())
        assertEquals(FareSettlementError.ArithmeticOverflow, huge.calculateFare(3L, SHINKANSEN_RESERVED, false).errorOrNull())
        assertEquals(
            FareSettlementError.ArithmeticOverflow,
            huge.settleThroughJourney(listOf(leg(RegionID.JP_KANSAI, "hankyu", 3L)), LOCAL, false).errorOrNull(),
        )
        assertNull("weights past a Long", Engine.largestRemainderSplit(10L, listOf(Long.MAX_VALUE, 1L)))
        assertNull(Engine.largestRemainderSplit(-1L, listOf(1L)))
        assertNull(Engine.largestRemainderSplit(1L, listOf(0L, 0L)))
        assertNull(Engine.largestRemainderSplit(1L, listOf(2L, -1L)))
        assertNull(Engine.largestRemainderSplit(1L, emptyList()))
        assertEquals(
            "the largest total splits to the unit",
            listOf(Long.MAX_VALUE / 2L + 1L, Long.MAX_VALUE / 2L),
            Engine.largestRemainderSplit(Long.MAX_VALUE, List(2) { Long.MAX_VALUE / 2L }),
        )
        assertNull(JapanFareYen.money(Long.MAX_VALUE))
        assertNull(JapanFareYen.money(-1L))
        for (price in listOf(Engine.MAXIMUM_PASS_PRICE_YEN + 1L, -1L)) {
            assertEquals(FareSettlementError.InvalidPassPrice, engine.settleRailPass(price, RegionID.JP_KANSAI, emptyList()).errorOrNull())
        }
    }

    @Test
    fun yenToMoneyAtDecision1079sRate() {
        assertEquals(pin("money-from-yen"), listOf(0L, 1L, 2L, 3L, 6L, 13_870L, 47_000L).map { JapanFareYen.money(it)?.amount })
        assertEquals("¥4,800 is NT$1,000", Money(100_000L), JapanFareYen.money(4_800L))
    }

    // endregion

    // region The largest remainder method (iOS's test)

    @Test
    fun largestRemainderOnPrimesIsExact() {
        val five = fiveRegion.map { it.distanceTenthsKm }
        assertEquals("ties go to the earlier part", pin("split-7-thirds"), Engine.largestRemainderSplit(7L, List(3) { 1L }))
        assertEquals(pin("split-13-fifths"), Engine.largestRemainderSplit(13L, List(5) { 1L }))
        assertEquals(pin("split-997-five-region"), Engine.largestRemainderSplit(997L, five))
        assertEquals(pin("split-7-five-region"), Engine.largestRemainderSplit(7L, five))
        assertEquals(pin("split-13-five-region"), Engine.largestRemainderSplit(13L, five))

        val primes = listOf(
            2L, 3L, 5L, 7L, 11L, 13L, 17L, 19L, 23L, 29L, 31L, 37L, 41L, 43L, 47L, 53L, 59L, 61L, 67L, 71L, 73L, 79L, 83L, 89L, 97L, 997L,
            7_919L, 104_729L,
        )
        primes.forEachIndexed { index, total ->
            for (count in 1..8) {
                val weights = List(count) { primes[(index + it * 5) % primes.size] }
                val split = checkNotNull(Engine.largestRemainderSplit(total, weights)) { "no split of $total over $weights" }
                assertEquals("$total over $weights adds up to the yen", total, split.sum())
                split.zip(weights).forEach { (part, weight) ->
                    assertTrue("$total over $weights: a part strays from its share", part - total * weight / weights.sum() in 0L..1L)
                }
            }
        }
    }

    // endregion

    // region Through journeys (iOS's tests)

    @Test
    fun fiveRegionShinkansenSplitsToTheYen() {
        val settled = value(engine.settleThroughJourney(fiveRegion, SHINKANSEN_RESERVED, isNozomiClass = true))
        assertEquals(pin("five-region-fare"), parts(settled.fare))
        assertEquals(11_749L, settled.fare.distanceTenthsKm)
        assertEquals(pin("five-region-base"), settled.allocations.map { it.baseFareYen })
        assertEquals(pin("five-region-surcharge"), settled.allocations.map { it.surchargeYen })
        assertEquals(pin("five-region-totals"), settled.allocations.map { it.totalYen })
        assertEquals("the legs add up to the ticket", settled.fare.totalYen, settled.allocations.sumOf { it.totalYen })
        assertEquals(settled.fare.baseFareYen, settled.allocations.sumOf { it.baseFareYen })
        assertEquals(settled.fare.surchargeYen, settled.allocations.sumOf { it.surchargeYen })
        assertEquals(fiveRegion.map { it.region }, settled.allocations.map { it.region })
        assertEquals(listOf(0, 1, 2, 3, 4), settled.allocations.map { it.legIndex })
        assertEquals("corridor-tokaido-sanyo-shinkansen", settled.corridorID)
        assertEquals("the player runs none of it", settled.fare.totalYen, settled.partnerOperatorRevenueYen)
        assertEquals(0L, settled.playerRevenueYen + settled.externalPartnerRevenueYen)
    }

    private fun kinds(settled: ThroughFareSettlementResult): List<Long> =
        listOf(settled.playerRevenueYen, settled.partnerOperatorRevenueYen, settled.externalPartnerRevenueYen)

    @Test
    fun everyPrimeTotalOverTheFiveRegionsKeepsEveryYen() {
        for (distance in listOf(7L, 13L, 997L, 1_009L, 7_919L)) {
            val legs = fiveRegion.map { it.copy(distanceTenthsKm = it.distanceTenthsKm * distance % 4_999L + 1L) }
            for (cabin in FareCabinClass.entries) {
                val settled = value(engine.settleThroughJourney(legs, cabin, isNozomiClass = cabin.isShinkansen))
                assertEquals("$cabin, $distance", settled.fare.totalYen, settled.allocations.sumOf { it.totalYen })
                assertEquals(settled.fare.totalYen, kinds(settled).sum())
            }
        }
    }

    @Test
    fun kansaiThroughServicesSplitBetweenTwoOperators() {
        val kansai = RegionID.JP_KANSAI
        val pairs = listOf(
            Triple(
                "kansai-hankyu-sakaisuji", "corridor-hankyu-kyoto-sakaisuji",
                listOf(leg(kansai, "hankyu", 435L, player = true), leg(kansai, "osaka-metro", 81L)),
            ),
            Triple(
                "kansai-midosuji-kita-osaka", "corridor-midosuji-kita-osaka-kyuko",
                listOf(leg(kansai, "osaka-metro", 245L), leg(kansai, "kita-osaka-kyuko", 84L, player = true)),
            ),
            Triple(
                "kansai-hanshin-kintetsu", "corridor-hanshin-namba-kintetsu-nara",
                listOf(leg(kansai, "hanshin", 101L, player = true), leg(kansai, "kintetsu", 328L)),
            ),
        )
        for ((name, corridor, legs) in pairs) {
            val settled = value(engine.settleThroughJourney(legs, LOCAL, isNozomiClass = false))
            assertEquals(pin(name), settled.allocations.map { it.totalYen } + settled.fare.totalYen)
            assertEquals(name, corridor, settled.corridorID)
            val player = settled.allocations.filter { it.kind == LegRevenueKind.PLAYER_REVENUE }.sumOf { it.totalYen }
            val partner = settled.allocations.filter { it.kind == LegRevenueKind.PARTNER_OPERATOR_REVENUE }.sumOf { it.totalYen }
            assertEquals(name, listOf(player, partner, 0L), kinds(settled))
            assertEquals(name, settled.fare.totalYen, player + partner)
        }
        val mixed = value(engine.settleThroughJourney(listOf(leg(kansai, "hankyu", 435L), leg(kansai, "kintetsu", 328L)), LOCAL, false))
        assertNull("no corridor takes Hankyu and Kintetsu together", mixed.corridorID)
    }

    @Test
    fun lockedRegionsKeepTheirShareApart() {
        val legs = listOf(
            fiveRegion[0].copy(isUnlockedRegion = false),
            fiveRegion[1].copy(isUnlockedRegion = false),
            fiveRegion[2].copy(isPlayerOperated = true),
            fiveRegion[3],
            fiveRegion[4].copy(isPlayerOperated = true),
        )
        val settled = value(engine.settleThroughJourney(legs, SHINKANSEN_RESERVED, isNozomiClass = true))
        assertEquals(pin("five-region-locked-kinds"), kinds(settled))
        assertEquals(
            listOf(
                LegRevenueKind.EXTERNAL_PARTNER_REVENUE, LegRevenueKind.EXTERNAL_PARTNER_REVENUE, LegRevenueKind.PLAYER_REVENUE,
                LegRevenueKind.PARTNER_OPERATOR_REVENUE, LegRevenueKind.PLAYER_REVENUE,
            ),
            settled.allocations.map { it.kind },
        )
        assertEquals(settled.fare.totalYen, kinds(settled).sum())
        val unlocked = value(engine.settleThroughJourney(fiveRegion, SHINKANSEN_RESERVED, isNozomiClass = true))
        assertEquals(
            "who books a share does not change its size",
            unlocked.allocations.map { it.totalYen }, settled.allocations.map { it.totalYen },
        )
    }

    @Test
    fun refusesJourneysOutOfShape() {
        fun refusal(vararg legs: ThroughJourneyLeg, nozomi: Boolean = false): FareSettlementError? =
            engine.settleThroughJourney(legs.toList(), LOCAL, nozomi).errorOrNull()
        val short = leg(RegionID.JP_KANSAI, "hankyu", 10L)
        assertEquals(FareSettlementError.NoLegs, refusal())
        assertEquals(FareSettlementError.TooManyLegs, engine.settleThroughJourney(List(9) { short }, LOCAL, false).errorOrNull())
        assertNotNull(engine.settleThroughJourney(List(8) { short }, LOCAL, false).getOrNull())
        assertEquals(FareSettlementError.InvalidLegDistance(1), refusal(short, leg(RegionID.JP_KANSAI, "osaka-metro", 0L)))
        assertEquals(FareSettlementError.EmptyOperatorCode(0), refusal(leg(RegionID.JP_KANSAI, "", 10L)))
        assertEquals(FareSettlementError.RegionOutsideJapan(0), refusal(leg(RegionID.TAIWAN, "tra", 10L)))
        assertEquals(
            FareSettlementError.RegionsNotAdjacent(1),
            refusal(leg(RegionID.JP_TOKYO, "jr-central", 10L), leg(RegionID.JP_KANSAI, "jr-central", 10L)),
        )
        assertEquals(
            FareSettlementError.RegionsNotAdjacent(1),
            refusal(leg(RegionID.FUKUOKA, "jr-west", 10L), leg(RegionID.JP_HOKURIKU, "jr-west", 10L)),
        )
        assertEquals(
            FareSettlementError.PlayerOperatedInLockedRegion(0),
            refusal(leg(RegionID.JP_TOKYO, "jr-central", 10L, player = true, unlocked = false)),
        )
        assertEquals(
            FareSettlementError.DistanceTooLong,
            refusal(short.copy(distanceTenthsKm = 30_000L), short.copy(distanceTenthsKm = 20_001L)),
        )
        assertEquals(FareSettlementError.NozomiClassRequiresShinkansen, refusal(short, nozomi = true))
    }

    @Test
    fun settlementIsDeterministic() {
        val first = value(engine.settleThroughJourney(fiveRegion, SHINKANSEN_GREEN, isNozomiClass = true))
        val second = value(Engine().settleThroughJourney(fiveRegion, SHINKANSEN_GREEN, isNozomiClass = true))
        assertEquals(first, second)
        assertEquals("the same text", MultiRegionJson.encode(first), MultiRegionJson.encode(second))
        val rides = listOf(RailPassRide(RegionID.JP_SANYO, 13L), RailPassRide(RegionID.JP_KANSAI, 7L))
        assertEquals(engine.settleRailPass(997L, RegionID.JP_KANSAI, rides), engine.settleRailPass(997L, RegionID.JP_KANSAI, rides))
    }

    // endregion

    // region Passes, catalogs and coding (iOS's tests)

    @Test
    fun passSplitsByDistanceRiddenToTheYen() {
        val rides = listOf(
            RailPassRide(RegionID.JP_TOKYO, 1_124L), RailPassRide(RegionID.JP_NAGOYA, 3_230L), RailPassRide(RegionID.JP_KANSAI, 1_581L),
            RailPassRide(RegionID.JP_KANSAI, 87L), RailPassRide(RegionID.JP_SANYO, 1_617L),
        )
        val settled = value(engine.settleRailPass(RailPassProduct.tokaidoSanyoCorridorPass, rides))
        assertEquals(
            "in the order of the regions",
            listOf(RegionID.JP_KANSAI, RegionID.JP_NAGOYA, RegionID.JP_TOKYO, RegionID.JP_SANYO), settled.shares.map { it.region },
        )
        assertEquals("rides in one region add up", listOf(1_668L, 3_230L, 1_124L, 1_617L), settled.shares.map { it.distanceTenthsKm })
        assertEquals(pin("pass-corridor"), settled.shares.map { it.yen })
        assertEquals(47_000L, settled.shares.sumOf { it.yen })
        assertEquals(RegionID.JP_TOKYO, settled.issuingRegion)

        val kansai = value(
            engine.settleRailPass(
                RailPassProduct.kansaiAreaDayPass, listOf(RailPassRide(RegionID.JP_KANSAI, 435L), RailPassRide(RegionID.JP_KANSAI, 81L)),
            ),
        )
        assertEquals(pin("pass-kansai"), kansai.shares.map { it.yen })

        val tie = value(
            engine.settleRailPass(
                7L, RegionID.JP_TOKYO, listOf(RailPassRide(RegionID.JP_TOKYO, 100L), RailPassRide(RegionID.JP_KANSAI, 100L)),
            ),
        )
        assertEquals(listOf(RegionID.JP_KANSAI, RegionID.JP_TOKYO), tie.shares.map { it.region })
        assertEquals("a tie goes to the region earlier in the list of regions", listOf(4L, 3L), tie.shares.map { it.yen })
    }

    @Test
    fun unriddenPassStaysWithTheIssuingRegion() {
        val settled = value(engine.settleRailPass(2_800L, RegionID.JP_KANSAI, emptyList()))
        assertEquals(listOf(RegionPassShare(RegionID.JP_KANSAI, 0L, 2_800L)), settled.shares)
        val free = value(engine.settleRailPass(0L, RegionID.JP_SANYO, listOf(RailPassRide(RegionID.JP_SANYO, 5L))))
        assertEquals(listOf(0L), free.shares.map { it.yen })
    }

    @Test
    fun refusesPassesOutOfShape() {
        fun refusal(issuing: RegionID, vararg rides: RailPassRide) = engine.settleRailPass(100L, issuing, rides.toList()).errorOrNull()
        assertEquals(FareSettlementError.IssuingRegionOutsideJapan, refusal(RegionID.TAIWAN))
        assertEquals(FareSettlementError.InvalidRideDistance(0), refusal(RegionID.JP_KANSAI, RailPassRide(RegionID.JP_KANSAI, 0L)))
        assertEquals(
            FareSettlementError.RideRegionOutsideJapan(1),
            refusal(RegionID.JP_KANSAI, RailPassRide(RegionID.JP_KANSAI, 1L), RailPassRide(RegionID.HONG_KONG, 1L)),
        )
        assertEquals(
            FareSettlementError.RideOutsidePassArea(0),
            engine.settleRailPass(RailPassProduct.kansaiAreaDayPass, listOf(RailPassRide(RegionID.JP_NAGOYA, 10L))).errorOrNull(),
        )
    }

    @Test
    fun corridorsAndPassesAreInShape() {
        val corridors = RailOperatorCorridor.catalog
        assertEquals("each corridor once", corridors.size, corridors.map { it.id }.toSet().size)
        for (corridor in corridors) {
            assertFalse(corridor.id, corridor.operatorCodes.isEmpty())
            assertTrue(corridor.id, corridor.regions.all { it.isJapanRegion })
            for ((a, b) in corridor.regions.zipWithNext()) {
                assertTrue("${corridor.id}: $a to $b crosses a portal", b in BorderPortalCatalog.neighbours(a))
            }
        }
        for (product in RailPassProduct.catalog) {
            assertTrue(product.id, product.issuingRegion in product.coveredRegions)
            assertTrue(product.id, product.priceYen in 1L..Engine.MAXIMUM_PASS_PRICE_YEN)
        }
    }

    private val everyError = listOf(
        FareSettlementError.InvalidDistance, FareSettlementError.DistanceTooLong, FareSettlementError.NozomiClassRequiresShinkansen,
        FareSettlementError.NoLegs, FareSettlementError.TooManyLegs, FareSettlementError.InvalidLegDistance(1),
        FareSettlementError.EmptyOperatorCode(2), FareSettlementError.RegionOutsideJapan(3), FareSettlementError.RegionsNotAdjacent(4),
        FareSettlementError.PlayerOperatedInLockedRegion(5), FareSettlementError.InvalidPassPrice, FareSettlementError.IssuingRegionOutsideJapan,
        FareSettlementError.InvalidRideDistance(6), FareSettlementError.RideRegionOutsideJapan(7), FareSettlementError.RideOutsidePassArea(8),
        FareSettlementError.InvalidFareTables, FareSettlementError.ArithmeticOverflow,
    )

    @Test
    fun valuesReadBackWhatTheyWrote() {
        val settled = value(engine.settleThroughJourney(fiveRegion, SHINKANSEN_GREEN, isNozomiClass = true))
        assertRoundTrip(settled, ThroughFareSettlementResult::fromJson)
        assertRoundTrip(settled.copy(corridorID = null), ThroughFareSettlementResult::fromJson)
        assertRoundTrip(settled.fare, FareBreakdown::fromJson)
        for (leg in fiveRegion) assertRoundTrip(leg, ThroughJourneyLeg::fromJson)
        assertRoundTrip(JapanFareSchedule.STANDARD, JapanFareSchedule::fromJson)
        assertRoundTrip(engine, Engine::fromJson)
        for (corridor in RailOperatorCorridor.catalog) assertRoundTrip(corridor, RailOperatorCorridor::fromJson)
        for (product in RailPassProduct.catalog) assertRoundTrip(product, RailPassProduct::fromJson)
        val ride = RailPassRide(RegionID.JP_SANYO, 13L)
        assertRoundTrip(ride, RailPassRide::fromJson)
        assertRoundTrip(value(engine.settleRailPass(997L, RegionID.JP_KANSAI, listOf(ride))), RailPassAllocationResult::fromJson)
        for (error in everyError) assertRoundTrip(error, FareSettlementError::fromJson)
        for (problem in FareTableIssue.Problem.entries) assertRoundTrip(FareTableIssue("green", 2, problem), FareTableIssue::fromJson)
        assertRoundTrip(Money(-5L), Money::fromJson)
        assertEquals(
            """["local","limitedExpress","shinkansenNonReserved","shinkansenReserved","shinkansenGreen"]""",
            MultiRegionJson.encode(FareCabinClass.entries),
        )
        val text = """{"region":"jp-kansai","operatorCode":"hankyu","distanceTenthsKm":435,"isPlayerOperated":true,"isUnlockedRegion":true}"""
        assertEquals(leg(RegionID.JP_KANSAI, "hankyu", 435L, player = true), ThroughJourneyLeg.fromJson(MultiRegionJson.parse(text)))
        for (bad in listOf("""{}""", """{"noLegs":{},"tooManyLegs":{}}""", """{"lost":{}}""", """{"regionsNotAdjacent":{}}""", """"noLegs"""")) {
            assertThrows(bad, MultiRegionDecodingException::class.java) { FareSettlementError.fromJson(MultiRegionJson.parse(bad)) }
        }
    }

    // endregion

    // region Boundaries

    /** The fare by distance at each step's last and first tenth of a kilometre, reckoned by hand. */
    @Test
    fun theDistanceFareTurnsAtEachStep() {
        val conventional = listOf(
            62L to 150L, // 148.8 → 149
            63L to 160L, // 151.2 → 152
            100L to 240L, // 10 km: 240 exactly
            101L to 250L, // 241.9 → 242
            400L to 810L, // 40 km: 240 + 570
            401L to 820L, // 811.62 → 812
            3_000L to 5_030L, // 300 km: 810 + 4,212 = 5,022
            3_001L to 5_030L, // 5,023.285 → 5,024
            6_000L to 8_880L, // 600 km: 5,022 + 3,855 = 8,877
            6_001L to 8_880L, // 8,877.705 → 8,878
            50_000L to 39_900L, // 8,877 + 31,020 = 39,897
        )
        for ((distance, yen) in conventional) {
            assertEquals("local, $distance", yen, fare(distance, LOCAL).baseFareYen)
            assertEquals("limited express, $distance", yen, fare(distance, LIMITED_EXPRESS).baseFareYen)
        }
        val shinkansen = listOf(
            1L to 200L, // the minimum
            123L to 200L, // 199.26 → 200
            124L to 210L, // 200.88 → 201
            3_000L to 4_860L, // 300 km exactly
            3_001L to 4_870L, // 4,861.285 → 4,862
            6_000L to 8_720L, // 4,860 + 3,855 = 8,715
            6_001L to 8_720L, // 8,715.705 → 8,716
            50_000L to 39_740L, // 8,715 + 31,020 = 39,735
        )
        for ((distance, yen) in shinkansen) {
            for (cabin in listOf(SHINKANSEN_NON_RESERVED, SHINKANSEN_RESERVED, SHINKANSEN_GREEN)) {
                assertEquals("$cabin, $distance", yen, fare(distance, cabin).baseFareYen)
            }
        }
    }

    /** A trip up to and including a step's end pays it; a tenth of a kilometre more pays the next. */
    @Test
    fun everyChargeTurnsRightAfterItsStepsEnd() {
        val last = Engine.MAXIMUM_DISTANCE_TENTHS_KM
        fun check(name: String, steps: List<Pair<Long, Long>>, charge: (Long) -> Long) {
            var first = 1L
            for ((end, yen) in steps) {
                assertEquals("$name, $first", yen, charge(first))
                assertEquals("$name, $end", yen, charge(end))
                first = end + 1L
            }
        }
        check(
            "limited express",
            listOf(
                500L to 760L, 1_000L to 1_150L, 1_500L to 1_580L, 2_000L to 1_910L, 3_000L to 2_240L, 4_000L to 2_460L, 6_000L to 2_680L,
                last to 2_900L,
            ),
        ) { fare(it, LIMITED_EXPRESS).expressYen }
        val nonReserved = listOf(
            500L to 1_000L, 1_000L to 1_500L, 1_500L to 2_000L, 2_000L to 2_400L, 3_000L to 2_800L, 4_000L to 3_100L, 6_000L to 3_500L,
            8_000L to 3_900L, 10_000L to 4_200L, last to 4_500L,
        )
        check("non-reserved", nonReserved) { fare(it, SHINKANSEN_NON_RESERVED).expressYen }
        check("green's express", nonReserved) { fare(it, SHINKANSEN_GREEN).expressYen }
        check("reserved", nonReserved.map { (end, yen) -> end to yen + 530L }) { fare(it, SHINKANSEN_RESERVED).expressYen }
        check(
            "green",
            listOf(1_000L to 1_300L, 2_000L to 2_800L, 4_000L to 4_190L, 6_000L to 5_400L, 8_000L to 6_600L, last to 7_790L),
        ) { fare(it, SHINKANSEN_GREEN).greenYen }
        val nozomi = listOf(2_000L to 210L, 4_000L to 320L, 6_000L to 530L, 8_000L to 750L, 10_000L to 860L, last to 1_050L)
        for (cabin in listOf(SHINKANSEN_RESERVED, SHINKANSEN_GREEN)) {
            check("$cabin's Nozomi", nozomi) { fare(it, cabin, nozomi = true).nozomiSupplementYen }
            check("$cabin without Nozomi", listOf(last to 0L)) { fare(it, cabin).nozomiSupplementYen }
        }
        check("no green elsewhere", listOf(last to 0L)) { fare(it, SHINKANSEN_RESERVED, nozomi = true).greenYen }
        check("a local pays the fare only", listOf(last to 0L)) { fare(it, LOCAL).surchargeYen }
    }

    @Test
    fun refusalsComeInOrder() {
        val bad = leg(RegionID.TAIWAN, "", 0L, player = true, unlocked = false)
        fun refusal(leg: ThroughJourneyLeg) =
            engine.settleThroughJourney(listOf(leg(RegionID.JP_TOKYO, "jr-central", 1L), leg), LOCAL, true).errorOrNull()
        assertEquals(FareSettlementError.InvalidLegDistance(1), refusal(bad))
        assertEquals(FareSettlementError.EmptyOperatorCode(1), refusal(bad.copy(distanceTenthsKm = 50_000L)))
        assertEquals(FareSettlementError.RegionOutsideJapan(1), refusal(bad.copy(distanceTenthsKm = 50_000L, operatorCode = "x")))
        val far = leg(RegionID.JP_KANSAI, "x", 50_000L, player = true, unlocked = false)
        assertEquals(FareSettlementError.PlayerOperatedInLockedRegion(1), refusal(far))
        assertEquals(FareSettlementError.RegionsNotAdjacent(1), refusal(far.copy(isPlayerOperated = false)))
        assertEquals(FareSettlementError.DistanceTooLong, refusal(far.copy(region = RegionID.JP_NAGOYA, isPlayerOperated = false)))
        assertEquals(
            FareSettlementError.NozomiClassRequiresShinkansen,
            refusal(far.copy(region = RegionID.JP_NAGOYA, isPlayerOperated = false, distanceTenthsKm = 49_999L)),
        )
        assertEquals(
            "a longest leg does not wrap round", FareSettlementError.DistanceTooLong,
            refusal(leg(RegionID.JP_TOKYO, "x", Long.MAX_VALUE)),
        )
    }

    @Test
    fun ridesPastALongAreRefused() {
        val longest = RailPassRide(RegionID.JP_KANSAI, Long.MAX_VALUE)
        for (region in listOf(RegionID.JP_KANSAI, RegionID.JP_NAGOYA)) {
            assertEquals(
                "$region", FareSettlementError.ArithmeticOverflow,
                engine.settleRailPass(7L, RegionID.JP_KANSAI, listOf(longest, RailPassRide(region, 1L))).errorOrNull(),
            )
        }
        assertEquals(listOf(7L), value(engine.settleRailPass(7L, RegionID.JP_KANSAI, listOf(longest))).shares.map { it.yen })
        assertNotNull(engine.settleRailPass(Engine.MAXIMUM_PASS_PRICE_YEN, RegionID.FUKUOKA, emptyList()).getOrNull())
    }

    @Test
    fun splitsGiveNothingToAZeroWeightAndAllToTheOnlyOne() {
        assertEquals(listOf(0L, 5L, 0L), Engine.largestRemainderSplit(5L, listOf(0L, 3L, 0L)))
        assertEquals(listOf(0L, 0L), Engine.largestRemainderSplit(0L, listOf(3L, 4L)))
        assertEquals(listOf(3L, 7L), Engine.largestRemainderSplit(10L, listOf(1L, 2L)))
        assertEquals(listOf(Long.MAX_VALUE), Engine.largestRemainderSplit(Long.MAX_VALUE, listOf(Long.MAX_VALUE)))
    }

    @Test
    fun yenRoundsTheHalfCentUp() {
        // 125 ⁄ 6 cents a yen: a third of a cent falls, a half and two thirds rise.
        assertEquals(listOf(83L, 104L, 125L, 146L, 167L, 188L), (4L..9L).map { JapanFareYen.money(it)?.amount })
        val last = Long.MAX_VALUE / 125L
        assertNotNull(JapanFareYen.money(last))
        assertNull(JapanFareYen.money(last + 1L))
    }

    @Test
    fun moneyAddsComparesAndNeverWraps() {
        assertEquals(Money(5L), Money(2L) + Money(3L))
        assertEquals(Money(-1L), Money(2L) - Money(3L))
        assertTrue(Money(2L) < Money(3L))
        assertEquals(Money(0L), Money.ZERO)
        assertThrows(ArithmeticException::class.java) { Money(Long.MAX_VALUE) + Money(1L) }
        assertThrows(ArithmeticException::class.java) { Money(Long.MIN_VALUE) - Money(1L) }
    }

    @Test
    fun aCorridorAdmitsOnlyItsOwnLegs() {
        val shinkansen = RailOperatorCorridor.catalog.first()
        assertTrue(shinkansen.admits(fiveRegion))
        assertFalse("no legs", shinkansen.admits(emptyList()))
        assertFalse("another operator", shinkansen.admits(fiveRegion + leg(RegionID.JP_KANSAI, "hankyu", 1L)))
        assertFalse("another region", shinkansen.admits(fiveRegion + leg(RegionID.JP_HOKURIKU, "jr-west", 1L)))
    }

    /** iOS asks only which problems are among those found; this is the whole list, in order. */
    @Test
    fun everyTableProblemIsNamedWithItsRow() {
        val rising = JapanFareSchedule(
            conventionalBase = listOf(DistanceFareBracket(0L, 3L), DistanceFareBracket(9L, -1L), DistanceFareBracket(8L, 0L)),
            conventionalMinimumYen = 0L,
            shinkansenBase = listOf(DistanceFareBracket(-1L, 0L)),
            shinkansenMinimumYen = -1L,
            limitedExpress = emptyList(),
            shinkansenNonReserved = listOf(ExpressSurchargeStep(0L, 5L), ExpressSurchargeStep(0L, 5L), ExpressSurchargeStep(7L, 4L)),
            reservedSeatYen = -1L,
            green = listOf(ExpressSurchargeStep(4L, 1L), ExpressSurchargeStep(null, 1L), ExpressSurchargeStep(2L, 1L), ExpressSurchargeStep(null, 1L)),
            nozomiSupplement = listOf(ExpressSurchargeStep(null, 0L)),
        )
        assertEquals(
            listOf(
                "conventionalBase 1 negativeRate", "conventionalBase 2 boundsNotIncreasing", "conventionalBase 2 rateIncreasesWithDistance",
                "shinkansenBase 0 firstBracketNotAtZero", "limitedExpress 0 emptyTable",
                "shinkansenNonReserved 2 missingOpenEnd", "shinkansenNonReserved 0 boundsNotIncreasing",
                "shinkansenNonReserved 1 boundsNotIncreasing", "shinkansenNonReserved 2 chargeDecreasesWithDistance",
                "green 1 openEndNotLast", "shinkansenMinimumYen 0 negativeAmount", "reservedSeatYen 0 negativeAmount",
            ),
            rising.validateBrackets().map { "${it.table} ${it.index} ${it.problem.rawValue}" },
        )
    }

    // endregion

    // region The same answers as the Swift sources gave

    /** Printed by the Swift sources themselves (`docs/decisions/2119.md` §3). */
    private val swiftDigests = mapOf(
        "fares" to "b76c631e46e79b19",
        "journeys" to "3a218692941ec2cf",
        "passes" to "12e7f4f82a06ab83",
        "splits" to "d52b36cd85cc4c62",
        "tables" to "4b7e0784cab70f6c",
        "yen" to "05646d758d7e3f05",
        "fareJson" to "f9d6933514cc9b48",
    )

    private fun check(name: String, seed: Long, body: (MultiRegionDice, MultiRegionDigest) -> Unit) =
        assertEquals(name, swiftDigests.getValue(name), multiRegionDigest(seed, body))

    private fun MultiRegionDigest.add(outcome: FareSettlementOutcome<MultiRegionEncodable>) = add(outcome.getOrNull() ?: outcome.errorOrNull())

    @Test
    fun everyFareIsTheOneSwiftCharges() = check("fares", 0L) { _, digest ->
        for (distance in 0L..50_001L) {
            for (cabin in FareCabinClass.entries) {
                for (nozomi in listOf(false, true)) {
                    val outcome = engine.calculateFare(distance, cabin, nozomi)
                    val fare = outcome.getOrNull()
                    if (fare == null) digest.add(outcome) else digest.add((parts(fare) + fare.surchargeYen).joinToString(","))
                }
            }
        }
    }

    @Test
    fun journeysSettleAsInSwift() = check("journeys", 1_486L) { dice, digest ->
        val operators = listOf("jr-central", "jr-west", "hankyu", "osaka-metro", "kita-osaka-kyuko", "hanshin", "kintetsu")
        repeat(8_000) {
            var region = RegionID.entries[3 + dice.int(6)]
            val legs = List(dice.int(10)) {
                val near = BorderPortalCatalog.neighbours(region)
                val turn = dice.int(40)
                if (turn == 0) {
                    region = RegionID.entries[dice.int(9)]
                } else if (turn < 24 && near.isNotEmpty()) {
                    region = near[dice.int(near.size)]
                }
                val operator = if (dice.int(60) == 0) "" else operators[dice.int(7)]
                val distance = dice.next(9_000L) - 60L
                val player = dice.int(3) == 0
                leg(region, operator, distance, player = player, unlocked = dice.int(9) != 0)
            }
            val cabin = FareCabinClass.entries[dice.int(5)]
            digest.add(engine.settleThroughJourney(legs, cabin, isNozomiClass = dice.int(3) == 0))
        }
    }

    @Test
    fun passesSettleAsInSwift() = check("passes", 1_487L) { dice, digest ->
        fun anyRegion(often: Int) = RegionID.entries[if (dice.int(often) == 0) dice.int(9) else 3 + dice.int(6)]
        repeat(6_000) {
            val price = dice.next(10_100_000L) - 50_000L
            val issuing = anyRegion(12)
            val rides = List(dice.int(7)) {
                val region = anyRegion(30)
                RailPassRide(region, if (dice.int(6) == 0) dice.big() else dice.next(20_000L) - 100L)
            }
            digest.add(engine.settleRailPass(price, issuing, rides))
            for (product in RailPassProduct.catalog) digest.add(engine.settleRailPass(product, rides))
        }
        for (second in listOf(RegionID.JP_KANSAI, RegionID.JP_NAGOYA)) {
            val rides = listOf(RailPassRide(RegionID.JP_KANSAI, Long.MAX_VALUE), RailPassRide(second, 1L))
            digest.add(engine.settleRailPass(7L, RegionID.JP_KANSAI, rides))
        }
    }

    @Test
    fun anySplitIsTheOneSwiftMakes() = check("splits", 1_488L) { dice, digest ->
        repeat(20_000) {
            val total = dice.big() - if (dice.int(50) == 0) 1_000L else 0L
            val same = if (dice.int(5) == 0) dice.big() shr 4 else -1L
            val weights = List(dice.int(9)) {
                when {
                    same >= 0L -> same
                    dice.int(12) == 0 -> 0L
                    else -> (dice.big() shr 3) - if (dice.int(90) == 0) 5L else 0L
                }
            }
            digest.add(Engine.largestRemainderSplit(total, weights)?.joinToString(",", "[", "]") ?: "nil")
        }
    }

    @Test
    fun anyTableIsJudgedAndChargedAsInSwift() = check("tables", 1_492L) { dice, digest ->
        fun base(): List<DistanceFareBracket> {
            var from = if (dice.int(9) == 0) 7L else 0L
            var rate = if (dice.int(9) == 0) dice.big() else dice.next(3_000L)
            return List(if (dice.int(12) == 0) 0 else 1 + dice.int(4)) {
                DistanceFareBracket(from, rate).also {
                    from += if (dice.int(25) == 0) 0L else 1L + dice.next(900L)
                    rate -= when {
                        dice.int(25) == 0 -> -1L
                        rate <= 0L -> 0L
                        else -> dice.next(1L shl 31) % (rate + if (dice.int(12) == 0) 60L else 0L)
                    }
                }
            }
        }
        fun charge(): List<ExpressSurchargeStep> {
            val count = if (dice.int(30) == 0) 0 else 1 + dice.int(4)
            var upTo = if (dice.int(30) == 0) 0L else 1L + dice.next(900L)
            var yen = if (dice.int(40) == 0) -1L else if (dice.int(20) == 0) dice.big() else dice.next(900L)
            return List(count) { index ->
                val open = (index == count - 1) != (dice.int(40) == 0)
                ExpressSurchargeStep(if (open) null else upTo, yen).also {
                    upTo += if (dice.int(40) == 0) 0L else 1L + dice.next(900L)
                    yen = if (dice.int(40) == 0) yen - 1L else if (yen > Long.MAX_VALUE / 2L) yen else yen + dice.next(500L)
                }
            }
        }
        repeat(12_000) {
            // Swift rolls these in the order the fields are written.
            val schedule = JapanFareSchedule(
                conventionalBase = base(),
                conventionalMinimumYen = dice.next(200L) - 3L,
                shinkansenBase = base(),
                shinkansenMinimumYen = dice.next(200L) - 3L,
                limitedExpress = charge(),
                shinkansenNonReserved = charge(),
                reservedSeatYen = if (dice.int(9) == 0) dice.big() else dice.next(600L) - 4L,
                green = charge(),
                nozomiSupplement = charge(),
            )
            digest.add(schedule)
            digest.add(MultiRegionJson.encode(schedule.validateBrackets()))
            for (cabin in FareCabinClass.entries) {
                digest.add(Engine(schedule).calculateFare(1L + dice.next(3_000L), cabin, isNozomiClass = cabin.isShinkansen))
            }
        }
    }

    @Test
    fun yenIsTheMoneySwiftMakesOfIt() = check("yen", 1_493L) { dice, digest ->
        for (yen in -2L..2_000L) digest.add(JapanFareYen.money(yen))
        repeat(4_000) { digest.add(JapanFareYen.money(dice.big())) }
    }

    @Test
    fun theTablesAndErrorsAreTheSameJsonAsSwifts() = check("fareJson", 0L) { _, digest ->
        digest.add(engine)
        digest.add(MultiRegionJson.encode(RailOperatorCorridor.catalog))
        digest.add(MultiRegionJson.encode(RailPassProduct.catalog))
        digest.add(MultiRegionJson.encode(everyError))
        digest.add(ThroughJourneyLeg(RegionID.JP_KANSAI, "a/b\"\\\n\r\t\b\u000C\u0001\u001F\u007Fé東", 1L, true, false))
    }

    // endregion

    // region Drift from the Swift sources

    private val spec = MultiRegionSwift.code("Sources/GameCore/World/MultiRegionFareSettlementSpec.swift")
    private val source = MultiRegionSwift.code("Sources/GameCore/World/MultiRegionFareSettlementEngine.swift")
    private val tests = MultiRegionSwift.code("Tests/GameCoreTests/MultiRegionFareSettlementTests.swift")

    @Test
    fun everySwiftTestAndPinIsHere() {
        MultiRegionSwift.assertSameTests("Tests/GameCoreTests/MultiRegionFareSettlementTests.swift", javaClass)
        val pins = Regex(""""([\w-]+)": \[([\d_, ]+)\],""").findAll(tests)
            .associate { it.groupValues[1] to it.groupValues[2].split(", ").map(MultiRegionSwift::number) }
        assertEquals(22, pins.size)
        assertEquals(pins, auditPins)
    }

    @Test
    fun everySwiftTableIsHereRowByRow() {
        val body = MultiRegionSwift.body(spec, "enum JapanFareTables")
        val tables = Regex("""static let (\w+): \[(\w+)\] = \[(.*?)\n {4}\]""", RegexOption.DOT_MATCHES_ALL).findAll(body)
            .associate { it.groupValues[1] to it.groupValues[3] }
        fun brackets(name: String) = Regex("""DistanceFareBracket\(fromTenthsKm: ([\d_]+), milliYenPerTenthKm: ([\d_]+)\)""")
            .findAll(tables.getValue(name))
            .map { DistanceFareBracket(MultiRegionSwift.number(it.groupValues[1]), MultiRegionSwift.number(it.groupValues[2])) }.toList()
        fun steps(name: String) = Regex("""ExpressSurchargeStep\(upToTenthsKm: ([\d_]+|nil), yen: ([\d_]+)\)""")
            .findAll(tables.getValue(name)).map { found ->
                val end = found.groupValues[1].takeIf { it != "nil" }?.let(MultiRegionSwift::number)
                ExpressSurchargeStep(end, MultiRegionSwift.number(found.groupValues[2]))
            }.toList()
        assertEquals(setOf("conventionalBase", "shinkansenBase", "limitedExpress", "shinkansenNonReserved", "green", "nozomiSupplement"), tables.keys)
        val amounts = Regex("""static let (\w+): Int64 = ([\d_]+)""").findAll(body)
            .associate { it.groupValues[1] to MultiRegionSwift.number(it.groupValues[2]) }
        assertEquals(
            JapanFareSchedule(
                conventionalBase = brackets("conventionalBase"),
                conventionalMinimumYen = amounts.getValue("conventionalMinimumYen"),
                shinkansenBase = brackets("shinkansenBase"),
                shinkansenMinimumYen = amounts.getValue("shinkansenMinimumYen"),
                limitedExpress = steps("limitedExpress"),
                shinkansenNonReserved = steps("shinkansenNonReserved"),
                reservedSeatYen = amounts.getValue("reservedSeatYen"),
                green = steps("green"),
                nozomiSupplement = steps("nozomiSupplement"),
            ),
            JapanFareSchedule.STANDARD,
        )
        assertEquals(amounts.mapKeys { MultiRegionSwift.constantName(it.key) }, MultiRegionSwift.constants(JapanFareTables::class.java))
        val limits = Regex("""static let (maximum\w+)(?:: Int64)? = ([\d_]+)""").findAll(source)
            .associate { MultiRegionSwift.constantName(it.groupValues[1]) to MultiRegionSwift.number(it.groupValues[2]) }
        assertEquals(3, limits.size)
        assertEquals(limits, MultiRegionSwift.constants(Engine::class.java))
    }

    @Test
    fun everySwiftCorridorAndPassIsHere() {
        fun regions(list: String) = Regex("""\.(\w+)""").findAll(list).map { MultiRegionSwift.region(it.groupValues[1]) }.toList()
        val corridors = Regex(
            """RailOperatorCorridor\(\s*id: "([^"]+)", nameJa: "([^"]+)", kind: \.(\w+),\s*operatorCodes: \[([^\]]+)\], regions: \[([^\]]+)\]\s*\)""",
        ).findAll(spec).map {
            val (id, name, kind, operators, regions) = it.destructured
            RailOperatorCorridor(
                id, name, RailOperatorCorridor.Kind.valueOf(MultiRegionSwift.constantName(kind)), MultiRegionSwift.strings(operators), regions(regions),
            )
        }.toList()
        assertEquals(4, corridors.size)
        assertEquals(corridors, RailOperatorCorridor.catalog)
        val passes = Regex(
            """RailPassProduct\(\s*id: "([^"]+)", nameJa: "([^"]+)", priceYen: ([\d_]+), issuingRegion: \.(\w+),\s*coveredRegions: \[([^\]]+)\]\s*\)""",
        ).findAll(spec).map {
            val (id, name, price, issuing, covered) = it.destructured
            RailPassProduct(id, name, MultiRegionSwift.number(price), MultiRegionSwift.region(issuing), regions(covered))
        }.toList()
        assertEquals(2, passes.size)
        assertEquals(passes, RailPassProduct.catalog)
    }

    @Test
    fun everySwiftTypeIsHereWithItsFieldsAndCases() {
        MultiRegionSwift.assertSameStructs(
            spec,
            mapOf(
                "RailOperatorCorridor" to RailOperatorCorridor::class.java,
                "DistanceFareBracket" to DistanceFareBracket::class.java,
                "ExpressSurchargeStep" to ExpressSurchargeStep::class.java,
                "JapanFareSchedule" to JapanFareSchedule::class.java,
                "ThroughJourneyLeg" to ThroughJourneyLeg::class.java,
                "FareBreakdown" to FareBreakdown::class.java,
                "LegRevenueAllocation" to LegRevenueAllocation::class.java,
                "ThroughFareSettlementResult" to ThroughFareSettlementResult::class.java,
                "RailPassRide" to RailPassRide::class.java,
                "RailPassProduct" to RailPassProduct::class.java,
                "RegionPassShare" to RegionPassShare::class.java,
                "RailPassAllocationResult" to RailPassAllocationResult::class.java,
                "FareTableIssue" to FareTableIssue::class.java,
            ),
        )
        MultiRegionSwift.assertSameFields(source, "MultiRegionFareSettlementEngine", Engine::class.java)
        assertEquals(
            setOf("Kind", "FareCabinClass", "JapanFareTables", "LegRevenueKind", "FareSettlementError", "Problem"),
            Regex("""public enum (\w+)""").findAll(spec).map { it.groupValues[1] }.toSet(),
        )
        MultiRegionSwift.assertSameCases(spec, "Kind", RailOperatorCorridor.Kind.entries)
        MultiRegionSwift.assertSameCases(spec, "FareCabinClass", FareCabinClass.entries)
        MultiRegionSwift.assertSameCases(spec, "LegRevenueKind", LegRevenueKind.entries)
        MultiRegionSwift.assertSameCases(spec, "Problem", FareTableIssue.Problem.entries)
        val errors = Regex("""(?m)^ {4}case (\w+)(?:\((\w+): Int\))?$""").findAll(MultiRegionSwift.body(spec, "enum FareSettlementError"))
            .map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(
            errors,
            everyError.map { error ->
                val fields = error.javaClass.declaredFields.map { it.name }.filter { it == "legIndex" || it == "rideIndex" }
                error.code to fields.joinToString()
            },
        )
        assertEquals(errors.size, FareSettlementError::class.java.declaredClasses.count { FareSettlementError::class.java.isAssignableFrom(it) })
    }

    @Test
    fun theFilesUseWholeNumbersOnly() {
        for (name in listOf("MultiRegionFareSettlementSpec", "MultiRegionFareSettlementEngine")) {
            MultiRegionSwift.assertWholeNumbers("$name.kt", StringsAndWiringTestSources.source("$name.kt"))
            MultiRegionSwift.assertWholeNumbers("$name.swift", MultiRegionSwift.text("Sources/GameCore/World/$name.swift"))
        }
    }

    /** As `MultiRegionDemandODEngineTest.theSwiftSourcesAreTheOnesPorted`: port first, change the lock last. */
    @Test
    fun theSwiftSourcesAreTheOnesPorted() {
        assertEquals(
            mapOf("spec" to "ffa236951c76ef5957a5c36dec5ebf5c89c74e312477d2076a489271476adcec", "engine" to "bbeff2a247dabeba60f2a1b1bcbc5cd426c233308af1b8ae462823eeb6649ba2", "tests" to "2555e97c490fb7af9e96ec4b8e6c7b8a3143712fb221a56c975b1243e5ebdd69", "money" to "ebdba9c7819cade3ce3fa15ec3ec0dc860866f65de1b494f75ca75ef7aad244c"),
            mapOf("spec" to spec, "engine" to source, "tests" to tests, "money" to MultiRegionSwift.code("Sources/GameCore/Economy/Money.swift"))
                .mapValues { MultiRegionSwift.lock(it.value) },
        )
    }

    // endregion
}
