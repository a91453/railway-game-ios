package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.JapanCrossRegionTransferConstants as Constants
import io.github.a91453.railwaygame.JapanCrossRegionTransferEngine as Engine
import io.github.a91453.railwaygame.JapanCrossRegionTransferRegistry as Registry

/**
 * Decision 2100: Android 1:1 tests for decision 1511
 * (`JapanCrossRegionTransferSpec.kt` and `JapanCrossRegionTransferEngine.kt`).
 *
 * Ports every pure-logic assertion from iOS's
 * `Tests/GamePresentationTests/JapanCrossRegionTransferTests.swift` and adds
 * cross-platform drift guards that read the original Swift spec/engine/test
 * sources, `docs/decisions/1511.md`, and
 * `tools/japan-corridor/cross_region_transfer_audit.py` directly.
 */
class JapanCrossRegionTransferEngineTest {
    private fun link(id: String): JapanCrossRegionTransferLink =
        checkNotNull(Registry.link(id)) { "missing link $id" }

    private fun connection(
        linkID: String,
        arrival: Long = 36_000L,
        delay: Long = 0L,
        gap: Long,
        next: Long? = 4_000L,
        outbound: JapanCrossRegionHoldClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
        peak: Boolean = false,
        accessible: Boolean = false,
    ): JapanCrossRegionConnectionRequest {
        val hub = link(linkID).hubID
        return JapanCrossRegionConnectionRequest(
            hubID = hub,
            linkID = linkID,
            scheduledArrivalSec = arrival,
            actualArrivalSec = arrival + delay,
            scheduledDepartureSec = arrival + gap,
            nextDepartureSec = next?.let { arrival + gap + it },
            outboundClass = outbound,
            peak = peak,
            accessible = accessible,
        )
    }

    private fun evaluate(request: JapanCrossRegionConnectionRequest): JapanCrossRegionConnectionResult =
        Engine.evaluateConnection(request).getOrThrow()

    private fun rejection(request: JapanCrossRegionConnectionRequest): String? =
        Engine.evaluateConnection(request).errorOrNull()?.code

    private fun rejection(request: JapanCrossRegionFareRequest): String? =
        Engine.settleFare(request).errorOrNull()?.code

    private fun fareCase(id: String): JapanCrossRegionFareRequest {
        val item = checkNotNull(Registry.cases.firstOrNull { it.id == id }) { "missing case $id" }
        return (item.input as JapanCrossRegionCaseInput.Fare).request
    }

    // MARK: - Registry (ported from JapanCrossRegionTransferTests.swift)

    @Test
    fun theRegistryHasNineHubsInThreeAreasAndEveryLinkInBounds() {
        assertEquals(
            listOf("tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka", "osaka-umeda", "osaka-namba", "tennoji"),
            Registry.hubs.map { it.id },
        )
        assertEquals(3, Registry.hubs.count { it.metroArea == JapanCrossRegionMetroArea.TOKYO })
        assertEquals(1, Registry.hubs.count { it.metroArea == JapanCrossRegionMetroArea.NAGOYA })
        assertEquals(5, Registry.hubs.count { it.metroArea == JapanCrossRegionMetroArea.KANSAI })
        assertEquals(6, Registry.hubs.count { it.shinkansenHub })
        assertEquals(28, Registry.links.size)
        assertEquals(Registry.links.size, Registry.links.map { it.id }.toSet().size)
        assertEquals(JapanCrossRegionTransferType.entries.toSet(), Registry.typeBounds.map { it.type }.toSet())
        assertEquals(JapanCrossRegionTransferType.entries.toSet(), Registry.links.map { it.type }.toSet())
        for (hub in Registry.hubs) {
            val hubLinks = Registry.links.filter { it.hubID == hub.id }
            assertTrue(hub.id, hubLinks.size >= 2)
            if (hub.shinkansenHub) {
                assertTrue(hub.id, hubLinks.any { it.type == JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE })
            }
        }
        for (l in Registry.links) {
            assertNotNull(l.id, Registry.hub(l.hubID))
            assertTrue(l.id, l.id.startsWith(l.hubID + ":"))
            val bounds = checkNotNull(Registry.bounds(l.type)) { l.id }
            assertTrue(l.id, l.minTransferSec in bounds.minTransferFloorSec..bounds.minTransferCeilingSec)
            assertTrue(l.id, l.peakPenaltySec in 0L..bounds.maxPeakPenaltySec)
            assertTrue(l.id, l.accessibleExtraSec in bounds.minAccessibleExtraSec..bounds.maxAccessibleExtraSec)
        }
        assertEquals(JapanCrossRegionHoldClass.entries, Registry.holdRules.map { it.holdClass })
        assertEquals(12, Registry.scenarios.size)
        assertEquals((1..16).map { "K" + it.toString().padStart(2, '0') }, Registry.cases.map { it.id })
        val listed = Registry.scenarios.flatMap { it.caseIDs }
        assertEquals(Registry.cases.map { it.id }, listed.sorted())
        for (item in Registry.cases) {
            assertEquals(item.id, item.scenarioID, Registry.scenarios.firstOrNull { item.id in it.caseIDs }?.id)
        }
        assertTrue(Registry.provenance.any { it.provenance == JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT })
        assertTrue(Registry.provenance.any { it.provenance == JapanCrossRegionProvenance.EXACT_MATH })
        assertEquals(21, Registry.pending.size)
        assertEquals(Registry.provenance.size, Registry.provenance.map { it.key }.toSet().size)
    }

    @Test
    fun everyHubHasTheLinesTheTaskNames() {
        val needed = mapOf(
            "tokyo" to setOf("yamanote", "chuo-rapid", "keiyo"),
            "shinagawa" to setOf("yamanote", "keikyu-main"),
            "shin-yokohama" to setOf("yokohama", "sotetsu-tokyu-shin-yokohama"),
            "nagoya" to setOf("jr-central-conventional", "meitetsu-nagoya-main", "kintetsu-nagoya", "higashiyama-sakura-dori", "aonami"),
            "kyoto" to setOf("jr-west-biwako-nara", "kintetsu-kyoto", "karasuma"),
            "shin-osaka" to setOf("jr-kyoto-line", "midosuji"),
            "osaka-umeda" to setOf("hankyu-umeda", "hanshin-main", "midosuji"),
            "osaka-namba" to setOf("hanshin-namba", "midosuji"),
            "tennoji" to setOf("midosuji", "tanimachi", "kintetsu-minami-osaka", "hanwa"),
        )
        for ((hub, lines) in needed) {
            val present = Registry.links.filter { it.hubID == hub }.flatMap { listOf(it.fromLine, it.toLine) }.toSet()
            assertTrue("$hub: ${lines - present}", present.containsAll(lines))
        }
    }

    // MARK: - Transfer time

    @Test
    fun requiredSecondsAddThePeakAndStepFreeExtrasForEachType() {
        assertEquals(540L, link("tokyo:sk-je").minTransferSec)
        for (type in JapanCrossRegionTransferType.entries) {
            val links = Registry.links.filter { it.type == type }
            assertFalse(type.rawValue, links.isEmpty())
            for (l in links) {
                val base = Engine.requiredSec(link = l, peak = false, accessible = false)
                val peak = Engine.requiredSec(link = l, peak = true, accessible = false)
                val accessible = Engine.requiredSec(link = l, peak = false, accessible = true)
                val both = Engine.requiredSec(link = l, peak = true, accessible = true)
                assertEquals(l.id, l.minTransferSec, base)
                assertEquals(l.id, base + l.peakPenaltySec, peak)
                assertEquals(l.id, base + l.accessibleExtraSec, accessible)
                assertEquals(l.id, base + l.peakPenaltySec + l.accessibleExtraSec, both)
                assertTrue(l.id, base <= peak)
                assertTrue(l.id, base < accessible)
                assertTrue(l.id, maxOf(peak, accessible) <= both)
            }
        }
    }

    @Test
    fun peakAndAccessibleModeNeverImproveAConnection() {
        val rank = mapOf(
            JapanCrossRegionConnectionOutcome.COMFORTABLE_CONNECTION to 0,
            JapanCrossRegionConnectionOutcome.TIGHT_CONNECTION to 1,
            JapanCrossRegionConnectionOutcome.HOLD_TRIGGERED to 2,
            JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT to 3,
        )
        for (l in Registry.links) {
            for (delay in 0L..600L step 60L) {
                val plain = evaluate(
                    connection(
                        linkID = l.id,
                        delay = delay,
                        gap = 900L,
                        outbound = JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS,
                    ),
                )
                for ((peak, accessible) in listOf(true to false, false to true, true to true)) {
                    val harder = evaluate(
                        connection(
                            linkID = l.id,
                            delay = delay,
                            gap = 900L,
                            outbound = JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS,
                            peak = peak,
                            accessible = accessible,
                        ),
                    )
                    assertTrue(l.id, harder.marginSec <= plain.marginSec)
                    assertTrue("${l.id} $delay", rank.getValue(harder.outcome) >= rank.getValue(plain.outcome))
                    assertTrue(l.id, harder.netDelaySec >= plain.netDelaySec)
                }
            }
        }
    }

    @Test
    fun theComfortableAndTightBoundaries() {
        // tokyo:sk-jy needs 300 s off-peak.
        assertEquals(JapanCrossRegionConnectionOutcome.COMFORTABLE_CONNECTION, evaluate(connection(linkID = "tokyo:sk-jy", gap = 480L)).outcome)
        assertEquals(JapanCrossRegionConnectionOutcome.TIGHT_CONNECTION, evaluate(connection(linkID = "tokyo:sk-jy", gap = 479L)).outcome)
        assertEquals(JapanCrossRegionConnectionOutcome.TIGHT_CONNECTION, evaluate(connection(linkID = "tokyo:sk-jy", gap = 300L)).outcome)
        val short = evaluate(connection(linkID = "tokyo:sk-jy", gap = 299L, outbound = JapanCrossRegionHoldClass.METROPOLITAN_LOOP))
        assertEquals(JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT, short.outcome)
        assertEquals(-1L, short.marginSec)
    }

    // MARK: - Holding a train

    @Test
    fun denseShinkansenAndCityLoopsNeverWaitButLimitedExpressesAndLastTrainsDo() {
        val neverHold = setOf(
            JapanCrossRegionHoldClass.HIGH_DENSITY_SHINKANSEN,
            JapanCrossRegionHoldClass.METROPOLITAN_LOOP,
            JapanCrossRegionHoldClass.URBAN_COMMUTER,
        )
        for (holdClass in JapanCrossRegionHoldClass.entries) {
            val maxHold = Registry.maxHoldSec(holdClass)
            assertTrue(maxHold <= Constants.MAX_HOLD_CAP_SEC)
            // One second late, so one second short.
            val oneShort = evaluate(connection(linkID = "shin-osaka:sk-ja", delay = 1L, gap = 300L, outbound = holdClass))
            if (holdClass in neverHold) {
                assertEquals(holdClass.rawValue, 0L, maxHold)
                assertEquals(holdClass.rawValue, JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT, oneShort.outcome)
                assertEquals(0L, oneShort.holdSec)
                continue
            }
            assertTrue(holdClass.rawValue, maxHold > 0L)
            assertEquals(holdClass.rawValue, JapanCrossRegionConnectionOutcome.HOLD_TRIGGERED, oneShort.outcome)
            assertEquals(1L, oneShort.holdSec)
            // Exactly the longest hold is still held; one more second is not.
            val atLimit = evaluate(connection(linkID = "shin-osaka:sk-ja", delay = maxHold, gap = 300L, outbound = holdClass))
            assertEquals(holdClass.rawValue, JapanCrossRegionConnectionOutcome.HOLD_TRIGGERED, atLimit.outcome)
            assertEquals(maxHold, atLimit.holdSec)
            assertEquals(36_000L + maxHold, atLimit.departureSec - atLimit.passengerWaitSec)
            assertEquals(maxHold, atLimit.netDelaySec)
            val beyond = evaluate(connection(linkID = "shin-osaka:sk-ja", delay = maxHold + 1L, gap = 300L, outbound = holdClass))
            assertEquals(holdClass.rawValue, JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT, beyond.outcome)
        }
        assertTrue(Registry.maxHoldSec(JapanCrossRegionHoldClass.LAST_TRAIN) >= Registry.maxHoldSec(JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS))
        assertTrue(Registry.maxHoldSec(JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS) >= Registry.maxHoldSec(JapanCrossRegionHoldClass.REGIONAL_TRUNK))
    }

    @Test
    fun aRebookedPassengerLeavesOnTheNextTrainOrIsRejected() {
        val rebooked = evaluate(
            connection(
                linkID = "shin-osaka:sk-sk",
                delay = 240L,
                gap = 420L,
                next = 600L,
                outbound = JapanCrossRegionHoldClass.HIGH_DENSITY_SHINKANSEN,
            ),
        )
        assertEquals(JapanCrossRegionConnectionOutcome.MISSED_REBOOK_NEXT, rebooked.outcome)
        assertEquals(36_000L + 1_020L, rebooked.departureSec)
        assertEquals(600L, rebooked.netDelaySec)
        assertEquals(rebooked.departureSec - 36_240L, rebooked.passengerWaitSec)
        // After the last train there is nothing to rebook onto.
        assertEquals(
            "noNextDeparture",
            rejection(
                connection(
                    linkID = "shin-osaka:sk-sk",
                    delay = 240L,
                    gap = 420L,
                    next = null,
                    outbound = JapanCrossRegionHoldClass.HIGH_DENSITY_SHINKANSEN,
                ),
            ),
        )
        // The next train leaves too soon to reach either.
        assertEquals(
            "noReachableDeparture",
            rejection(
                connection(
                    linkID = "tokyo:sk-je",
                    delay = 300L,
                    gap = 600L,
                    next = 60L,
                    outbound = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                ),
            ),
        )
    }

    @Test
    fun connectionRequestsAreRejectedInOrder() {
        val base = connection(linkID = "tokyo:sk-jy", gap = 600L)
        assertEquals("unknownHub", rejection(base.copy(hubID = "nowhere")))
        assertEquals("unknownLink", rejection(base.copy(linkID = "tokyo:sk-xx")))
        assertEquals("linkNotAtHub", rejection(base.copy(hubID = "kyoto")))
        assertEquals("timeOutOfRange", rejection(base.copy(actualArrivalSec = -1L)))
        assertEquals("timeOutOfRange", rejection(base.copy(nextDepartureSec = Constants.MAX_TIME_SEC + 1L)))
        assertEquals("departureBeforeArrival", rejection(base.copy(scheduledDepartureSec = base.scheduledArrivalSec - 1L)))
        assertEquals("invalidNextDeparture", rejection(base.copy(nextDepartureSec = base.scheduledDepartureSec)))
    }

    // MARK: - Fares

    @Test
    fun roundDownTenYen() {
        assertEquals(0L, Engine.roundDown10JPY(0L))
        assertEquals(0L, Engine.roundDown10JPY(9L))
        assertEquals(10L, Engine.roundDown10JPY(10L))
        assertEquals(860L, Engine.roundDown10JPY(865L))
        assertEquals(1_000_000L, Engine.roundDown10JPY(1_000_009L))
        for (amount in 0L..2_000L) {
            val rounded = Engine.roundDown10JPY(amount)
            assertEquals(0L, rounded % 10L)
            assertTrue((amount - rounded) in 0L..9L)
        }
    }

    @Test
    fun zeroLeakSplitNeverLosesOrMakesAYen() {
        // Exact same linear congruential sequence as Swift: deterministic, no RNG.
        var state = 1_511uL
        fun next(bound: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toLong()
        }
        repeat(2_000) {
            val count = 1 + next(Constants.MAX_LEGS.toLong()).toInt()
            val weights = List(count) { next(600_000L) }
            val total = next(Constants.MAX_AMOUNT_JPY)
            val primary = next(count.toLong()).toInt()
            val shares = Engine.zeroLeakSplit(total = total, weights = weights, primary = primary)
            assertEquals(count, shares.size)
            assertTrue(shares.all { it >= 0L })
            val weightSum = weights.sum()
            if (weightSum == 0L) {
                assertEquals(List(count) { 0L }, shares)
                return@repeat
            }
            assertEquals(total, shares.sum())
            for (index in shares.indices) {
                if (index != primary) {
                    assertEquals(total * weights[index] / weightSum, shares[index])
                }
            }
        }
        assertEquals(listOf(4L, 3L, 3L), Engine.zeroLeakSplit(total = 10L, weights = listOf(1L, 1L, 1L), primary = 0))
        assertEquals(listOf(3L, 3L, 4L), Engine.zeroLeakSplit(total = 10L, weights = listOf(1L, 1L, 1L), primary = 2))
    }

    @Test
    fun theThreeWaySettlementAddsUpForEveryBaseFare() {
        val template = fareCase("K11")
        for (base in 150L..30_000L step 10L) {
            val settlement = Engine.settleFare(template.copy(baseFareJPY = base)).getOrThrow()
            assertEquals(listOf("jreast", "jrcentral", "osakametro"), settlement.shares.map { it.operatorID })
            assertEquals("$base", settlement.netPassengerFareJPY, settlement.shares.sumOf { it.amountJPY })
            assertEquals(base + 5_810L + 290L, settlement.netPassengerFareJPY)
            assertTrue(settlement.shares.all { it.amountJPY >= 0L })
        }
    }

    @Test
    fun theConnectionDiscountNeedsTheSameDayAShinkansenHubAndBothLegs() {
        val request = fareCase("K09")
        val discounted = Engine.settleFare(request).getOrThrow()
        assertEquals(4_070L + 2_900L + 860L, discounted.netPassengerFareJPY)
        assertEquals(4_070L + 2_900L + 1_730L, Engine.settleFare(request.copy(sameDayTransfer = false)).getOrThrow().netPassengerFareJPY)
        assertEquals(0L, Engine.settleFare(request.copy(hubID = "tennoji")).getOrThrow().discountJPY)
        // Every discounted charge is a whole 10 yen and at most half off rounded down.
        for (charge in 10L..9_990L step 10L) {
            val settlement = Engine.settleFare(request.copy(conventionalExpressJPY = charge)).getOrThrow()
            val conventional = settlement.netPassengerFareJPY - 4_070L - 2_900L
            assertEquals(0L, conventional % 10L)
            assertEquals(Engine.roundDown10JPY(charge / 2L), conventional)
            assertEquals(settlement.netPassengerFareJPY, settlement.shares.sumOf { it.amountJPY })
        }
    }

    @Test
    fun icAndThroughRunningFaresFloorAtZeroAndNeedARule() {
        val request = JapanCrossRegionFareRequest(
            hubID = "osaka-umeda",
            kind = JapanCrossRegionFareKind.IC_MULTI_OPERATOR,
            legs = listOf(
                JapanCrossRegionFareLeg(operatorID = "jrwest", lineID = "jr-kobe-line", role = JapanCrossRegionLegRole.JR_CONVENTIONAL, distanceM = 1_000L, fareJPY = 30L),
                JapanCrossRegionFareLeg(operatorID = "hankyu", lineID = "hankyu-kyoto", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 2_000L, fareJPY = 40L),
            ),
            baseFareJPY = 0L,
            shinkansenExpressJPY = 0L,
            conventionalExpressJPY = 0L,
            sameDayTransfer = false,
        )
        val rules = listOf(JapanCrossRegionTransferDiscountRule(operatorA = "hankyu", operatorB = "jrwest", discountJPY = 100L))
        val free = Engine.settleFare(request, discountRules = rules).getOrThrow()
        assertEquals(0L, free.netPassengerFareJPY)
        assertEquals(70L, free.discountJPY)
        assertEquals(listOf(0L, 0L), free.shares.map { it.amountJPY })

        // IC fares stay in whole yen: no 10-yen rounding.
        val odd = request.copy(legs = listOf(request.legs[0].copy(fareJPY = 421L), request.legs[1]))
        assertEquals(421L + 40L - 50L, Engine.settleFare(odd).getOrThrow().netPassengerFareJPY)

        val through = request.copy(kind = JapanCrossRegionFareKind.PHYSICAL_THROUGH_RUNNING)
        assertEquals("noThroughRunningRule", rejection(through))
        val sameOperatorReq = through.copy(
            legs = listOf(
                JapanCrossRegionFareLeg(operatorID = "jreast", lineID = "yamanote", role = JapanCrossRegionLegRole.JR_CONVENTIONAL, distanceM = 3_000L, fareJPY = 170L),
                JapanCrossRegionFareLeg(operatorID = "jreast", lineID = "keihin-tohoku", role = JapanCrossRegionLegRole.JR_CONVENTIONAL, distanceM = 9_000L, fareJPY = 215L),
            ),
        )
        val sameOperator = Engine.settleFare(sameOperatorReq).getOrThrow()
        assertEquals(230L, sameOperator.netPassengerFareJPY)
        assertEquals(listOf(JapanCrossRegionOperatorShare(operatorID = "jreast", amountJPY = 230L)), sameOperator.shares)
    }

    @Test
    fun fareRequestsAreRejectedInOrder() {
        val base = fareCase("K09")
        assertEquals("unknownHub", rejection(base.copy(hubID = "nowhere")))
        assertEquals("invalidLegCount", rejection(base.copy(legs = emptyList())))
        assertEquals("negativeAmount", rejection(base.copy(shinkansenExpressJPY = -10L)))
        assertEquals("amountOutOfRange", rejection(base.copy(baseFareJPY = Constants.MAX_AMOUNT_JPY + 10L)))
        assertEquals("invalidDistance", rejection(base.copy(legs = listOf(base.legs[0].copy(distanceM = 0L), base.legs[1]))))
        assertEquals(
            "missingJRLeg",
            rejection(base.copy(legs = base.legs.map { it.copy(role = JapanCrossRegionLegRole.OTHER_OPERATOR, fareJPY = 100L) })),
        )
        assertEquals("missingBaseFare", rejection(base.copy(baseFareJPY = 0L)))
        assertEquals("notTenYenUnit", rejection(base.copy(baseFareJPY = 4_071L)))
        assertEquals("unexpectedLegFare", rejection(base.copy(legs = listOf(base.legs[0].copy(fareJPY = 10L), base.legs[1]))))
        assertEquals("expressChargeMismatch", rejection(base.copy(conventionalExpressJPY = 0L)))
        val ic = fareCase("K04")
        assertEquals("unexpectedJRCharge", rejection(ic.copy(baseFareJPY = 10L)))
        assertEquals("invalidLegCount", rejection(ic.copy(legs = ic.legs.take(1))))
    }

    // MARK: - The sixteen standard cases

    @Test
    fun theSixteenStandardCasesMatchCharacterForCharacter() {
        assertTrue("${Engine.mismatches()}", Engine.mismatches().isEmpty())
        for (item in Registry.cases) {
            assertEquals(item.id, item.expected, Engine.signature(Engine.run(item.input)))
        }
        val outcomes = Registry.cases.map { Engine.signature(Engine.run(it.input)).substringBefore("|") }.toSet()
        for (outcome in JapanCrossRegionConnectionOutcome.entries) {
            assertTrue(outcome.rawValue, outcome.rawValue in outcomes)
        }
        assertTrue("fare" in outcomes)
        assertTrue("reject" in outcomes)
        for (item in Registry.cases) {
            val result = Engine.run(item.input)
            if (result is JapanCrossRegionCaseResult.Fare) {
                assertEquals(item.id, result.settlement.netPassengerFareJPY, result.settlement.shares.sumOf { it.amountJPY })
            }
        }
    }

    @Test
    fun theDecisionAndTheAuditScriptPinTheSameSignatures() {
        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/1511.md").readText()
        assertTrue(doc.startsWith("### 1511. 日本關西・東京・名古屋跨區轉乘接駁時刻窗"))
        val table = mutableMapOf<String, String>()
        for (line in doc.lines()) {
            if (!line.startsWith("| K")) continue
            val id = line.drop(2).take(3)
            val open = line.lastIndexOf("| `")
            val close = line.lastIndexOf("` |")
            if (open >= 0 && close >= open + 3) {
                table[id] = line.substring(open + 3, close).replace("\\|", "|")
            }
        }
        assertEquals(16, table.size)
        for (item in Registry.cases) {
            assertEquals(item.id, item.expected, table[item.id])
        }
        val digest = Engine.signatureDigest()
        assertEquals(16, digest.length)
        assertEquals("a249e5d88f20947c", digest)
        assertTrue(digest, "`$digest`" in doc)
        val audit = StringsAndWiringTestSources.repositoryFile("tools/japan-corridor/cross_region_transfer_audit.py").readText()
        assertTrue(digest, """PINNED_DIGEST = "$digest"""" in audit)
        for (item in Registry.pending) {
            assertTrue(item.key, "| `${item.key}` | `gameDefault` |" in doc)
        }
    }

    @Test
    fun largeFareAndDistanceSplitDoesNotOverflowLong() {
        // Maximum allowed base fare (1,000,000 JPY) * max leg distance (2,000,000 m) = 2e12,
        // which overflows 32-bit Int but is exact in 64-bit Long.
        val req = JapanCrossRegionFareRequest(
            hubID = "kyoto",
            kind = JapanCrossRegionFareKind.JR_THROUGH_TICKET,
            legs = listOf(
                JapanCrossRegionFareLeg("jrcentral", "tokaido-shinkansen", JapanCrossRegionLegRole.JR_SHINKANSEN, Constants.MAX_LEG_DISTANCE_M, 0L),
                JapanCrossRegionFareLeg("jrwest", "sanin", JapanCrossRegionLegRole.JR_LIMITED_EXPRESS, Constants.MAX_LEG_DISTANCE_M - 1L, 0L),
            ),
            baseFareJPY = Constants.MAX_AMOUNT_JPY,
            shinkansenExpressJPY = Constants.MAX_AMOUNT_JPY,
            conventionalExpressJPY = Constants.MAX_AMOUNT_JPY,
            sameDayTransfer = true,
        )
        val settled = Engine.settleFare(req).getOrThrow()
        assertEquals(2_500_000L, settled.netPassengerFareJPY)
        assertEquals(500_000L, settled.discountJPY)
        assertEquals(settled.netPassengerFareJPY, settled.shares.sumOf { it.amountJPY })
        assertTrue(settled.shares.all { it.amountJPY > 0L })
    }

    // MARK: - Cross-platform zero-drift checks against original Swift sources

    private fun swiftText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val specSwift: String = swiftText("Sources/GamePresentation/JapanCrossRegionTransferSpec.swift")
    private val engineSwift: String = swiftText("Sources/GamePresentation/JapanCrossRegionTransferEngine.swift")
    private val testsSwift: String = swiftText("Tests/GamePresentationTests/JapanCrossRegionTransferTests.swift")

    private fun swiftTypeBody(kind: String, name: String): String {
        val pattern = Regex("""^$kind $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return pattern.findAll(specSwift + "\n" + engineSwift).single().groupValues[1]
    }

    private fun swiftEnumBody(name: String): String = swiftTypeBody("enum", name)

    private fun swiftStaticArrayBody(swift: String, name: String): String {
        val pattern = Regex("""static let $name: \[[^\]]+\] = \[\n(.*?)\n {4}\]""", RegexOption.DOT_MATCHES_ALL)
        val match = checkNotNull(pattern.find(swift)) { "static let $name not found" }
        return match.groupValues[1]
    }

    /** `comfortableMarginSec` -> `COMFORTABLE_MARGIN_SEC`; `maxTransferDiscountJPY` -> `MAX_TRANSFER_DISCOUNT_JPY`. */
    private fun kotlinConstName(swiftName: String): String =
        swiftName
            .replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_")
            .replace(Regex("(?<=[A-Z])(?=[A-Z][a-z])"), "_")
            .uppercase()

    /** Strips numeric underscores outside string literals and collapses whitespace for exact structural comparison. */
    private fun normalizeSwiftLiterals(text: String): String {
        val out = StringBuilder(text.length)
        var inString = false
        var escaped = false
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (inString) {
                out.append(ch)
                if (escaped) {
                    escaped = false
                } else if (ch == '\\') {
                    escaped = true
                } else if (ch == '"') {
                    inString = false
                }
            } else if (ch == '"') {
                inString = true
                out.append(ch)
            } else if (ch == '_' && i > 0 && i + 1 < text.length && text[i - 1].isDigit() && text[i + 1].isDigit()) {
                // drop numeric separator underscore
            } else {
                out.append(ch)
            }
            i += 1
        }
        return out.toString()
            .replace(Regex("\\s+"), " ")
            .replace("( ", "(")
            .replace(" )", ")")
            .replace(", ]", "]")
            .replace(", )", ")")
            .replace("[ ", "[")
            .replace(" ]", "]")
            .trim()
            .removeSuffix(",")
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(testsSwift)
            .map { it.groupValues[1].lowercase() }
            .toSet()
        assertEquals(17, swiftTests.size)
        val kotlinTests = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name.lowercase() }
            .toSet()
        assertEquals(setOf("theregistryroundtripsthroughjson"), swiftTests - kotlinTests)
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val body = swiftEnumBody("JapanCrossRegionTransferConstants")
        val swiftConstants = Regex("""static let (\w+) = ([\d_]+)""")
            .findAll(body)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(10, swiftConstants.size)
        val kotlinFields = Constants::class.java.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }
            .associate { it.name to (it.apply { isAccessible = true }.get(null) as Number).toLong() }
        assertEquals(swiftConstants.keys.map(::kotlinConstName).toSet(), kotlinFields.keys)
        for ((swiftName, expectedValue) in swiftConstants) {
            assertEquals(swiftName, expectedValue, kotlinFields[kotlinConstName(swiftName)])
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlinStringEnums = mapOf(
            "JapanCrossRegionMetroArea" to JapanCrossRegionMetroArea.entries.map { it.rawValue },
            "JapanCrossRegionTransferType" to JapanCrossRegionTransferType.entries.map { it.rawValue },
            "JapanCrossRegionHoldClass" to JapanCrossRegionHoldClass.entries.map { it.rawValue },
            "JapanCrossRegionFareKind" to JapanCrossRegionFareKind.entries.map { it.rawValue },
            "JapanCrossRegionLegRole" to JapanCrossRegionLegRole.entries.map { it.rawValue },
            "JapanCrossRegionProvenance" to JapanCrossRegionProvenance.entries.map { it.rawValue },
            "JapanCrossRegionConnectionOutcome" to JapanCrossRegionConnectionOutcome.entries.map { it.rawValue },
        )
        val declared = Regex("""(?m)^enum (\w+): String""").findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(declared, kotlinStringEnums.keys.toList())
        for ((name, rawValues) in kotlinStringEnums) {
            val swiftCases = Regex("""(?m)^ {4}case (\w+)$""").findAll(swiftEnumBody(name))
                .map { it.groupValues[1] }
                .toList()
            assertEquals(name, swiftCases, rawValues)
        }
        // Also check JapanCrossRegionTransferError cases & .code mapping in order.
        val errorBody = swiftEnumBody("JapanCrossRegionTransferError")
        val swiftErrorCases = Regex("""(?m)^ {4}case (\w+)$""").findAll(errorBody)
            .map { it.groupValues[1] }
            .toList()
        val swiftErrorCodes = Regex("""case \.(\w+): "(\w+)"""").findAll(errorBody)
            .map { it.groupValues[1] to it.groupValues[2] }
            .toList()
        assertEquals(swiftErrorCases, JapanCrossRegionTransferError.entries.map { it.code })
        assertEquals(swiftErrorCodes, JapanCrossRegionTransferError.entries.map { it.code to it.code })
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val types = listOf(
            JapanCrossRegionTransferTypeBounds::class.java,
            JapanCrossRegionHub::class.java,
            JapanCrossRegionTransferLink::class.java,
            JapanCrossRegionHoldRule::class.java,
            JapanCrossRegionFareLeg::class.java,
            JapanCrossRegionTransferDiscountRule::class.java,
            JapanCrossRegionThroughRunningRule::class.java,
            JapanCrossRegionConnectionRequest::class.java,
            JapanCrossRegionFareRequest::class.java,
            JapanCrossRegionStandardCase::class.java,
            JapanCrossRegionScenario::class.java,
            JapanCrossRegionProvenanceItem::class.java,
            JapanCrossRegionConnectionResult::class.java,
            JapanCrossRegionOperatorShare::class.java,
            JapanCrossRegionFareSettlement::class.java,
        )
        val declared = Regex("""(?m)^struct (\w+)""").findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(declared, types.map { it.simpleName })
        for (type in types) {
            val swiftFields = Regex("""(?m)^ {4}(?:let|var) (\w+): [^{\n]+$""")
                .findAll(swiftTypeBody("struct", type.simpleName))
                .map { it.groupValues[1] }
                .toList()
            val kotlinFields = type.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(type.simpleName, swiftFields, kotlinFields)
        }
    }

    @Test
    fun everySwiftTableAndLocalizedCopyMatches() {
        // 1. typeBounds
        val renderedBounds = Registry.typeBounds.joinToString(", ") {
            "JapanCrossRegionTransferTypeBounds(type: .${it.type.rawValue}, minTransferFloorSec: ${it.minTransferFloorSec}, minTransferCeilingSec: ${it.minTransferCeilingSec}, maxPeakPenaltySec: ${it.maxPeakPenaltySec}, minAccessibleExtraSec: ${it.minAccessibleExtraSec}, maxAccessibleExtraSec: ${it.maxAccessibleExtraSec})"
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "typeBounds")), renderedBounds)

        // 2. hubs (including nameJa)
        val renderedHubs = Registry.hubs.joinToString(", ") {
            """JapanCrossRegionHub(id: "${it.id}", metroArea: .${it.metroArea.rawValue}, nameJa: "${it.nameJa}", shinkansenHub: ${it.shinkansenHub})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "hubs")), renderedHubs)

        // 3. links (all 28)
        val renderedLinks = Registry.links.joinToString(", ") {
            """JapanCrossRegionTransferLink(id: "${it.id}", hubID: "${it.hubID}", fromLine: "${it.fromLine}", fromOperator: "${it.fromOperator}", toLine: "${it.toLine}", toOperator: "${it.toOperator}", type: .${it.type.rawValue}, minTransferSec: ${it.minTransferSec}, peakPenaltySec: ${it.peakPenaltySec}, accessibleExtraSec: ${it.accessibleExtraSec})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "links")), renderedLinks)

        // 4. holdRules
        val renderedHoldRules = Registry.holdRules.joinToString(", ") {
            "JapanCrossRegionHoldRule(holdClass: .${it.holdClass.rawValue}, maxHoldSec: ${it.maxHoldSec})"
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "holdRules")), renderedHoldRules)

        // 5. transferDiscountRules
        val renderedDiscounts = Registry.transferDiscountRules.joinToString(", ") {
            """JapanCrossRegionTransferDiscountRule(operatorA: "${it.operatorA}", operatorB: "${it.operatorB}", discountJPY: ${it.discountJPY})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "transferDiscountRules")), renderedDiscounts)

        // 6. throughRunningRules
        val renderedThrough = Registry.throughRunningRules.joinToString(", ") {
            """JapanCrossRegionThroughRunningRule(id: "${it.id}", lineA: "${it.lineA}", operatorA: "${it.operatorA}", lineB: "${it.lineB}", operatorB: "${it.operatorB}", duplicateBaseDeductionJPY: ${it.duplicateBaseDeductionJPY})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "throughRunningRules")), renderedThrough)

        // 7. scenarios (all 12, including titleJa)
        val renderedScenarios = Registry.scenarios.joinToString(", ") {
            val hubs = it.hubIDs.joinToString(", ", prefix = "[", postfix = "]") { h -> "\"$h\"" }
            val cases = it.caseIDs.joinToString(", ", prefix = "[", postfix = "]") { c -> "\"$c\"" }
            """JapanCrossRegionScenario(id: "${it.id}", titleJa: "${it.titleJa}", hubIDs: $hubs, caseIDs: $cases)"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "scenarios")), renderedScenarios)

        // 8. cases (all 16 inputs + pinned expected signatures)
        val renderedCases = Registry.cases.joinToString(", ") { item ->
            val inputText = when (val input = item.input) {
                is JapanCrossRegionCaseInput.Connection -> {
                    val r = input.request
                    val next = r.nextDepartureSec?.toString() ?: "nil"
                    """.connection(JapanCrossRegionConnectionRequest(hubID: "${r.hubID}", linkID: "${r.linkID}", scheduledArrivalSec: ${r.scheduledArrivalSec}, actualArrivalSec: ${r.actualArrivalSec}, scheduledDepartureSec: ${r.scheduledDepartureSec}, nextDepartureSec: $next, outboundClass: .${r.outboundClass.rawValue}, peak: ${r.peak}, accessible: ${r.accessible}))"""
                }
                is JapanCrossRegionCaseInput.Fare -> {
                    val r = input.request
                    val legs = r.legs.joinToString(", ", prefix = "[", postfix = "]") { l ->
                        """JapanCrossRegionFareLeg(operatorID: "${l.operatorID}", lineID: "${l.lineID}", role: .${l.role.rawValue}, distanceM: ${l.distanceM}, fareJPY: ${l.fareJPY})"""
                    }
                    """.fare(JapanCrossRegionFareRequest(hubID: "${r.hubID}", kind: .${r.kind.rawValue}, legs: $legs, baseFareJPY: ${r.baseFareJPY}, shinkansenExpressJPY: ${r.shinkansenExpressJPY}, conventionalExpressJPY: ${r.conventionalExpressJPY}, sameDayTransfer: ${r.sameDayTransfer}))"""
                }
            }
            """JapanCrossRegionStandardCase(id: "${item.id}", scenarioID: "${item.scenarioID}", input: $inputText, expected: "${item.expected}")"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "cases")), renderedCases)

        // 9. provenance (all 38 items + exact notes)
        val renderedProvenance = Registry.provenance.joinToString(", ") {
            """JapanCrossRegionProvenanceItem(key: "${it.key}", provenance: .${it.provenance.rawValue}, note: "${it.note}")"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "provenance")), renderedProvenance)
    }

    /**
     * Full-source FNV-1a lock of the comment- and whitespace-stripped Swift files.
     * When iOS changes either file, this fails immediately so Android ports the
     * change and updates the lock together.
     */
    @Test
    fun swiftSourceFilesMatchPortedLock() {
        fun lock(code: String): String = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals(
            "JapanCrossRegionTransferSpec.swift changed: port the change to Kotlin, then update this lock",
            "98357e1b98adee83",
            lock(specSwift),
        )
        assertEquals(
            "JapanCrossRegionTransferEngine.swift changed: port the change to Kotlin, then update this lock",
            "bbd5705803e55e25",
            lock(engineSwift),
        )
    }
}
