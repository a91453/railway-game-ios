package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import io.github.a91453.railwaygame.TimetableAnomalyRerouteConstants as C
import io.github.a91453.railwaygame.TimetableAnomalyRerouteEngine as Engine
import io.github.a91453.railwaygame.TimetableAnomalyRerouteRegistry as Registry

/**
 * Decision 2097: Android 1:1 parity tests for [TimetableAnomalyRerouteRegistry]
 * and [TimetableAnomalyRerouteEngine], porting `TimetableAnomalyRerouteTests.swift`
 * and locking constants, formulas, tiers, reputation rules, scenarios, enums,
 * and all 16 pinned lines directly against the Swift source files, decision 1521,
 * and the Python audit script.
 */
class TimetableAnomalyRerouteEngineTest {

    // Registry

    @Test
    fun registryIsComplete() {
        assertEquals(1521, Registry.DECISION)
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.cases.size)
        assertEquals((1..12).map { "S" + it.toString().padStart(2, '0') }, Registry.scenarios.map { it.id })
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Registry.cases.map { it.id })

        val listed = Registry.scenarios.flatMap { it.caseIds }
        assertEquals(Registry.cases.map { it.id }, listed.sorted())
        for (verificationCase in Registry.cases) {
            val scenario = Registry.scenarios.firstOrNull { it.id == verificationCase.scenarioId }
            assertNotNull(scenario)
            assertTrue(verificationCase.id, scenario!!.caseIds.contains(verificationCase.id))
            assertTrue(verificationCase.id, verificationCase.expected.startsWith(verificationCase.id + " "))
        }

        for (region in TimetableDelayRegion.entries) {
            assertTrue(region.raw, Registry.scenarios.count { it.region == region } >= 2)
        }

        val kinds = mutableSetOf<TimetableAnomalyKind>()
        val inputs = mutableSetOf<String>()
        for (verificationCase in Registry.cases) {
            when (val input = verificationCase.input) {
                is TimetableAnomalyCaseInput.Anomaly -> {
                    inputs.add("anomaly")
                    kinds.addAll(input.observations.map { it.kind })
                }
                is TimetableAnomalyCaseInput.Reroute -> inputs.add("reroute")
                is TimetableAnomalyCaseInput.Refund -> inputs.add("refund")
            }
        }
        assertEquals(setOf("anomaly", "reroute", "refund"), inputs)
        assertEquals(TimetableAnomalyKind.entries.toSet(), kinds)
    }

    @Test
    fun constantsTableMatchesTheConstants() {
        val table = Registry.constants.associateBy { it.name }
        assertEquals("a constant is listed twice", Registry.constants.size, table.size)
        val expected = mapOf(
            "bunchingHeadwayPermille" to (400L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "bunchingMinimumScheduledHeadwaySec" to (180L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "stallWarningSec" to (360L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "deadlockRedLineSec" to (600L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "warningImpactSec" to (300L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "criticalImpactSec" to (900L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "warningAnomalyCount" to (2L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "criticalAnomalyCount" to (3L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "rerouteTriggerDelaySec" to (600L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "waitMinuteWeight" to (2L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "transferPenaltyMin" to (6L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "fareExcessPenaltyMinPerFullFare" to (30L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "maxTransfers" to (3L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "maxDurationPermille" to (2_500L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "maxPenaltyPerIncident" to (25L to TimetableAnomalyValueStatus.GAME_DEFAULT),
            "permilleDenominator" to (1_000L to TimetableAnomalyValueStatus.EXACT_MATH),
            "maximumInputValue" to (1_000_000_000L to TimetableAnomalyValueStatus.EXACT_MATH),
        )
        assertEquals(expected.keys, table.keys)
        for ((name, pair) in expected) {
            assertEquals(name, pair.first, table[name]?.value)
            assertEquals(name, pair.second, table[name]?.status)
        }
        assertTrue(Registry.formulas.all { it.status == TimetableAnomalyValueStatus.EXACT_MATH })
        assertTrue(Registry.refundTierMetadata.all { it.status == TimetableAnomalyValueStatus.GAME_DEFAULT })
        assertTrue(Registry.reputationRuleMetadata.all { it.status == TimetableAnomalyValueStatus.GAME_DEFAULT })
        assertEquals(TimetableDelayServiceCategory.entries.toSet(), Registry.reputationRules.map { it.category }.toSet())
    }

    @Test
    fun refundTiersDoNotOverlap() {
        for (category in TimetableDelayServiceCategory.entries) {
            for (minute in 0L..600L) {
                Engine.refundTier(category, minute)
            }
        }
        val overlapping = Registry.refundTiers + TimetableRefundTier(
            TimetableDelayServiceCategory.FINLAND_RAIL,
            100L,
            null,
            1_000L,
            TimetableRefundBase.WHOLE_FARE,
            false,
            0L,
        )
        assertThrowsRerouteError(TimetableAnomalyRerouteError.OverlappingTiers(TimetableDelayServiceCategory.FINLAND_RAIL, 110L)) {
            Engine.refundTier(TimetableDelayServiceCategory.FINLAND_RAIL, 110L, overlapping)
        }
    }

    // Anomaly detection

    @Test
    fun bunchingBoundaryAt400Permille() {
        val O = TimetableAnomalyObservation
        val at399 = Engine.detect(O.bunching("a", 238L, 95L))!!
        assertEquals(399L, at399.headwayPermille)
        assertEquals(143L, at399.impactSec)
        assertNull(Engine.detect(O.bunching("b", 240L, 96L)))
        assertNotNull(Engine.detect(O.bunching("c", 240L, 95L)))
        assertNull(Engine.detect(O.bunching("d", 179L, 10L)))
        assertNotNull(Engine.detect(O.bunching("e", 180L, 71L)))
        assertNull(Engine.detect(O.bunching("f", 180L, 72L)))
    }

    @Test
    fun sectionStallWarnsAt360Seconds() {
        val O = TimetableAnomalyObservation
        assertNull(Engine.detect(O.stall("a", 359L, false)))
        val at360 = Engine.detect(O.stall("a", 360L, false))!!
        assertEquals(240L, at360.leadSec)
        assertEquals(TimetableAnomalySeverity.WARNING, Engine.classify(listOf(O.stall("a", 360L, false))).severity)
        assertEquals(TimetableAnomalySeverity.WARNING, Engine.classify(listOf(O.stall("a", 599L, false))).severity)
        val at600 = Engine.classify(listOf(O.stall("a", 600L, false)))
        assertEquals(TimetableAnomalySeverity.CRITICAL, at600.severity)
        assertEquals(0L, at600.anomalies.first().leadSec)
        assertEquals(0L, Engine.detect(O.stall("a", 1_000L, false))?.leadSec)
        assertNull(Engine.detect(O.stall("a", 900L, true)))
    }

    @Test
    fun turnaroundAndMissedTransferBoundaries() {
        val O = TimetableAnomalyObservation
        assertNull(Engine.detect(O.turnaround("a", 1_000L, 120L, 1_120L)))
        assertEquals(1L, Engine.detect(O.turnaround("a", 1_001L, 120L, 1_120L))?.impactSec)
        assertNull(Engine.detect(O.transfer("a", 900L, 120L, 990L, 30L)))
        assertEquals(1L, Engine.detect(O.transfer("a", 901L, 120L, 990L, 30L))?.impactSec)
    }

    @Test
    fun severityLadder() {
        val O = TimetableAnomalyObservation
        val turnaround60 = O.turnaround("t", 60L, 0L, 0L)
        assertEquals(TimetableAnomalySeverity.NORMAL, Engine.classify(emptyList()).severity)
        assertEquals(TimetableAnomalySeverity.ADVISORY, Engine.classify(listOf(turnaround60)).severity)
        assertEquals(TimetableAnomalySeverity.ADVISORY, Engine.classify(listOf(O.turnaround("t", 299L, 0L, 0L))).severity)
        assertEquals(TimetableAnomalySeverity.WARNING, Engine.classify(listOf(O.turnaround("t", 300L, 0L, 0L))).severity)
        assertEquals(TimetableAnomalySeverity.WARNING, Engine.classify(listOf(O.turnaround("t", 899L, 0L, 0L))).severity)
        assertEquals(TimetableAnomalySeverity.CRITICAL, Engine.classify(listOf(O.turnaround("t", 900L, 0L, 0L))).severity)
        assertEquals(TimetableAnomalySeverity.WARNING, Engine.classify(listOf(turnaround60, turnaround60)).severity)
        assertEquals(TimetableAnomalySeverity.CRITICAL, Engine.classify(listOf(turnaround60, turnaround60, turnaround60)).severity)
        val report = Engine.classify(listOf(turnaround60, O.stall("s", 900L, true)))
        assertEquals(1, report.anomalies.size)
        assertEquals(TimetableAnomalySeverity.ADVISORY, report.severity)
    }

    @Test
    fun anomalyInputsOutOfRangeAreRefused() {
        val O = TimetableAnomalyObservation
        assertThrowsRerouteError(TimetableAnomalyRerouteError.OutOfRange("stallSec")) {
            Engine.detect(O.stall("a", -1L, false))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.OutOfRange("scheduledHeadwaySec")) {
            Engine.detect(O.bunching("a", C.MAXIMUM_INPUT_VALUE + 1L, 0L))
        }
        Engine.detect(O.bunching("a", C.MAXIMUM_INPUT_VALUE, C.MAXIMUM_INPUT_VALUE))
    }

    // Detours

    private fun candidate(
        id: String,
        inVehicle: Long,
        wait: Long,
        transfers: Long,
        extraFare: Long = 0L,
        kind: TimetableDetourKind = TimetableDetourKind.PARALLEL_RAIL,
    ) = TimetableDetourCandidate(id, kind, inVehicle, wait, transfers, extraFare)

    private fun request(
        candidates: List<TimetableDetourCandidate>,
        trip: Long = 40L,
        fare: Long = 400L,
        delay: Long = 1_200L,
        interrupted: Boolean = false,
    ) = TimetableRerouteRequest(trip, fare, delay, interrupted, candidates)

    @Test
    fun rerouteTriggersAt600SecondsOrInterruption() {
        val options = listOf(candidate("a", 30L, 5L, 1L))
        assertEquals(Engine.RerouteDecision.NotTriggered, Engine.rank(request(options, delay = 599L)).decision)
        assertEquals(emptyList<Engine.RankedDetour>(), Engine.rank(request(options, delay = 599L)).ranked)
        assertEquals(Engine.RerouteDecision.Recommend("a"), Engine.rank(request(options, delay = 600L)).decision)
        assertEquals(Engine.RerouteDecision.Recommend("a"), Engine.rank(request(options, delay = 0L, interrupted = true)).decision)
    }

    @Test
    fun fourTransfersAreUnviableThreeAreNot() {
        val result = Engine.rank(request(listOf(candidate("three", 30L, 5L, 3L), candidate("four", 20L, 2L, 4L))))
        assertEquals(listOf("three"), result.ranked.map { it.routeId })
        assertEquals(listOf(Engine.UnviableDetour("four", Engine.UnviableReason.TRANSFERS)), result.unviable)
    }

    @Test
    fun durationAbove2500PermilleIsUnviable() {
        val result = Engine.rank(request(listOf(candidate("at-limit", 90L, 10L, 1L), candidate("over-limit", 90L, 11L, 1L))))
        assertEquals(listOf("at-limit"), result.ranked.map { it.routeId })
        assertEquals(listOf(Engine.UnviableDetour("over-limit", Engine.UnviableReason.DURATION)), result.unviable)
        assertEquals(
            listOf(Engine.UnviableDetour("both", Engine.UnviableReason.TRANSFERS)),
            Engine.rank(request(listOf(candidate("both", 200L, 10L, 4L)))).unviable,
        )
    }

    @Test
    fun generalizedMinutesAndExtraFarePenalty() {
        assertEquals(30L, Engine.extraFarePenaltyMin(400L, 400L))
        assertEquals(60L, Engine.extraFarePenaltyMin(800L, 400L))
        assertEquals(0L, Engine.extraFarePenaltyMin(13L, 400L))
        assertEquals(1L, Engine.extraFarePenaltyMin(14L, 400L))
        assertEquals(62L, Engine.generalizedMinutes(candidate("x", 27L, 3L, 1L, 330L), 420L))
    }

    @Test
    fun rankingBreaksTiesByTransfersThenRouteId() {
        val options = listOf(
            candidate("zeta", 28L, 0L, 2L),
            candidate("beta", 30L, 2L, 1L),
            candidate("alpha", 26L, 4L, 1L),
        )
        val result = Engine.rank(request(options))
        assertEquals(listOf("alpha", "beta", "zeta"), result.ranked.map { it.routeId })
        assertEquals(setOf(40L), result.ranked.map { it.generalizedMinutes }.toSet())
        assertEquals(Engine.RerouteDecision.Recommend("alpha"), result.decision)
        assertEquals(result.ranked, Engine.rank(request(options.reversed())).ranked)
    }

    @Test
    fun noViableDetourHoldsForOriginal() {
        assertEquals(Engine.RerouteDecision.HoldAndWaitOriginal, Engine.rank(request(listOf(candidate("bus", 200L, 0L, 1L)), interrupted = true)).decision)
        assertEquals(Engine.RerouteDecision.HoldAndWaitOriginal, Engine.rank(request(emptyList(), interrupted = true)).decision)
    }

    @Test
    fun rerouteInputsAreChecked() {
        assertThrowsRerouteError(TimetableAnomalyRerouteError.NonPositiveOriginal("originalTripMin")) {
            Engine.rank(request(emptyList(), trip = 0L))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.NonPositiveOriginal("originalFareMinor")) {
            Engine.rank(request(emptyList(), fare = 0L))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.DuplicateRouteId("a")) {
            Engine.rank(request(listOf(candidate("a", 1L, 1L, 1L), candidate("a", 2L, 2L, 2L))))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.InvalidRouteId("Upper")) {
            Engine.rank(request(listOf(candidate("Upper", 1L, 1L, 1L))))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.InvalidRouteId("")) {
            Engine.rank(request(listOf(candidate("", 1L, 1L, 1L))))
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.OutOfRange("inVehicleMin")) {
            Engine.rank(request(listOf(candidate("a", -1L, 1L, 1L))))
        }
        val big = C.MAXIMUM_INPUT_VALUE
        Engine.rank(request(listOf(candidate("a", big, big, 3L, big)), trip = big, fare = 1L, delay = big))
    }

    // Refunds

    private fun refund(
        region: TimetableDelayRegion,
        category: TimetableDelayServiceCategory,
        minutes: Long,
        fare: Long = 1_000L,
        express: Long = 400L,
    ) = Engine.compensate(TimetableDelayIncident(region, category, minutes, fare, express))

    @Test
    fun refundsAcrossAllFourRegionsAndReputationCap() {
        assertEquals(0L, refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 29L).amountMinor)
        assertEquals(500L, refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 30L).refundPermille)
        assertEquals(747L, refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 30L, fare = 1_495L).amountMinor)
        assertEquals(1_495L, refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 60L, fare = 1_495L).amountMinor)

        val jp119 = refund(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 119L, fare = 14_720L, express = 5_810L)
        assertEquals(0L, jp119.amountMinor)
        assertEquals(TimetableRefundBase.NONE, jp119.base)
        val jp120 = refund(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 120L, fare = 14_720L, express = 5_810L)
        assertEquals(5_810L, jp120.amountMinor)
        assertEquals(TimetableRefundBase.EXPRESS_SURCHARGE, jp120.base)

        for (region in listOf(TimetableDelayRegion.TAIWAN, TimetableDelayRegion.JAPAN, TimetableDelayRegion.HONG_KONG)) {
            val at19 = refund(region, TimetableDelayServiceCategory.URBAN_METRO, 19L)
            assertFalse(at19.issuesCertificate)
            assertEquals(9L, at19.reputationPenaltyPoints)
            val at20 = refund(region, TimetableDelayServiceCategory.URBAN_METRO, 20L)
            assertTrue(at20.issuesCertificate)
            assertEquals(0L, at20.amountMinor)
            assertEquals(15L, at20.reputationPenaltyPoints)
        }

        assertEquals(2_097L, refund(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 60L, fare = 8_390L).amountMinor)
        assertEquals(4_195L, refund(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 120L, fare = 8_390L).amountMinor)

        assertEquals(0L, refund(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 0L).reputationPenaltyPoints)
        assertEquals(24L, refund(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 39L).reputationPenaltyPoints)
        assertEquals(25L, refund(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 40L).reputationPenaltyPoints)
        assertEquals(25L, refund(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 600L).reputationPenaltyPoints)
        assertEquals(25L, refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 1_000L).reputationPenaltyPoints)

        assertThrowsRerouteError(
            TimetableAnomalyRerouteError.RegionCategoryMismatch(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.TAIWAN_INTERCITY),
        ) {
            refund(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 30L)
        }
        assertThrowsRerouteError(TimetableAnomalyRerouteError.OutOfRange("delayMin")) {
            refund(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, -1L)
        }
    }

    // Pinned cases

    @Test
    fun sixteenPinnedCasesComputeTheirLines() {
        assertEquals(emptyList<String>(), Engine.selfCheck())
        for (verificationCase in Registry.cases) {
            assertEquals(verificationCase.expected, Engine.format(verificationCase))
        }
        val wrong = Registry.cases[0].copy(expected = "C01 wrong")
        assertEquals(1, Engine.selfCheck(listOf(wrong)).size)
    }

    @Test
    fun deterministicFormattingAndCrossPlatformSwiftDecisionAuditParity() {
        val first = Registry.cases.map { Engine.format(it) }
        val second = Registry.cases.map { Engine.format(it) }
        assertEquals(first, second)

        val spec = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TimetableAnomalyRerouteSpec.swift").readText()
        val swiftConstants = Regex("""TimetableAnomalyContractConstant\(name: "(\w+)", value: C\.(\w+), unit: "([^"]+)", status: \.(\w+), note: "([^"]+)"\)""")
            .findAll(spec)
            .map {
                val status = if (it.groupValues[4] == "exactMath") TimetableAnomalyValueStatus.EXACT_MATH else TimetableAnomalyValueStatus.GAME_DEFAULT
                val name = it.groupValues[1]
                val value = Registry.constants.first { c -> c.name == name }.value
                TimetableAnomalyContractConstant(name, value, it.groupValues[3], status, it.groupValues[5])
            }
            .toList()
        assertEquals(17, swiftConstants.size)
        assertEquals(swiftConstants, Registry.constants)

        val constBody = Regex("""enum TimetableAnomalyRerouteConstants \{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .find(spec)!!.groupValues[1]
        val swiftConstDefs = Regex("""(?m)^ {4}static let (\w+) = ([\d_]+)$""")
            .findAll(constBody)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(17, swiftConstDefs.size)
        assertEquals(swiftConstDefs, Registry.constants.associate { it.name to it.value })

        val swiftFormulas = Regex("""TimetableAnomalyContractFormula\(id: "(\w+)", expression: "([^"]+)", status: \.(\w+)\)""")
            .findAll(spec)
            .map {
                val status = if (it.groupValues[3] == "exactMath") TimetableAnomalyValueStatus.EXACT_MATH else TimetableAnomalyValueStatus.GAME_DEFAULT
                TimetableAnomalyContractFormula(it.groupValues[1], it.groupValues[2], status)
            }
            .toList()
        assertEquals(11, swiftFormulas.size)
        assertEquals(swiftFormulas, Registry.formulas)

        val swiftExpected = Regex("""expected: "([^"]+)"""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(16, swiftExpected.size)
        assertEquals(swiftExpected, first)

        val swiftEnumBodies = Regex("""enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2] }
        fun swiftCases(name: String): List<String> =
            Regex("""(?m)^ {4}case (\w+)$""").findAll(swiftEnumBodies[name]!!).map { it.groupValues[1] }.toList()

        assertEquals(swiftCases("TimetableAnomalyValueStatus"), TimetableAnomalyValueStatus.entries.map { it.rawValue })
        assertEquals(swiftCases("TimetableAnomalyKind"), TimetableAnomalyKind.entries.map { it.raw })
        assertEquals(swiftCases("TimetableAnomalySeverity"), TimetableAnomalySeverity.entries.map { it.raw })
        assertEquals(swiftCases("TimetableDetourKind"), TimetableDetourKind.entries.map { it.rawValue })
        assertEquals(swiftCases("TimetableDelayRegion"), TimetableDelayRegion.entries.map { it.raw })
        assertEquals(swiftCases("TimetableDelayServiceCategory"), TimetableDelayServiceCategory.entries.map { it.raw })
        assertEquals(swiftCases("TimetableRefundBase"), TimetableRefundBase.entries.map { it.raw })

        val decision = StringsAndWiringTestSources.repositoryFile("docs/decisions/1521.md").readText()
        assertTrue(decision.startsWith("### 1521. "))
        val blocks = decision.split("```text\n")
        assertEquals(2, blocks.size)
        val lines = blocks.last().substringBefore("\n```").split("\n")
        assertEquals(first, lines)

        val audit = StringsAndWiringTestSources.repositoryFile("tools/timetable-checks/timetable_anomaly_reroute_audit.py").readText()
        for (flag in listOf("--check", "--selftest", "--pending")) {
            assertTrue(flag, audit.contains("\"$flag\""))
        }
    }

    @Test
    fun bothKotlinFilesArePureIntegerWithoutPlatformImports() {
        for (name in listOf("TimetableAnomalyRerouteSpec.kt", "TimetableAnomalyRerouteEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name)
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
                .replace(Regex("\"[^\"]*\""), "\"\"")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse("$name has floating-point", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }

    private fun assertThrowsRerouteError(expected: TimetableAnomalyRerouteError, block: () -> Unit) {
        try {
            block()
            fail("expected $expected")
        } catch (actual: TimetableAnomalyRerouteError) {
            assertEquals(expected, actual)
        }
    }
}
