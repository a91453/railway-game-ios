package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.IndustryFreightChainEngine as Engine
import io.github.a91453.railwaygame.IndustryFreightChainSpec as Spec

/**
 * Decision 2263: [IndustryFreightChainSpec] and [IndustryFreightChainEngine].
 * Verifies every constant, enum, recipe, campaign chapter, all sixteen
 * standard cases with FNV-1a 64-bit digests, 10,000 random SplitMix64
 * questions, and Swift source-sync locks against iOS's
 * `IndustryFreightChainSpec.swift`, `IndustryFreightChainEngine.swift`, and
 * `IndustryFreightChainTests.swift`.
 */
class IndustryFreightChainEngineTest {

    // MARK: - FNV-1a 64-bit & 16 Standard Cases

    @Test
    fun fnv1a64MatchesStandardVectors() {
        assertEquals(0xcbf29ce484222325uL, Spec.fnv1a64(""))
        assertEquals(0xaf63dc4c8601ec8cuL, Spec.fnv1a64("a"))
        assertEquals(0x85944171f73967e8uL, Spec.fnv1a64("foobar"))
    }

    @Test
    fun allSixteenStandardCasesMatchExpectedAndFnv1a64Digest() {
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Spec.cases.map { it.id })
        for (worked in Spec.cases) {
            val actual = Engine.answer(worked)
            assertEquals(worked.id, worked.expected, actual)
            assertEquals(worked.id, worked.digest, Spec.fnv1a64(actual))
        }
    }

    // MARK: - Domain Rules & Edge Cases

    @Test
    fun activeRegionsNodesRecipesAndChaptersAreComplete() {
        assertEquals(listOf("tw", "hk", "jp-kyushu", "jp-kansai", "fi-rovaniemi"), IndustryFreightRegion.entries.map { it.rawValue })
        assertEquals(listOf("port", "agriculture", "industrial", "warehouse", "forestry"), IndustryFreightNodeKind.entries.map { it.rawValue })
        assertEquals(8, Spec.recipes.size)
        assertEquals(15, Spec.chapters.size)
        assertEquals(IndustryFreightRegion.entries.toSet(), Spec.recipes.mapNotNull { it.region }.toSet())
        val coveredNodes = Spec.recipes.flatMap { r -> r.stages.flatMap { listOf(it.fromNodeKind, it.toNodeKind) } }.toSet()
        assertEquals(IndustryFreightNodeKind.entries.toSet(), coveredNodes)
    }

    @Test
    fun transferBonusAndAntiExploitBoundaries() {
        val portHubStage = IndustryFreightStageSpec(
            0, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
            IndustryFreightCommodity.EXPORT_CONTAINERS, IndustryFreightCommodity.EXPORT_CONTAINERS,
            1_000L, 200L, true,
        )
        assertEquals(0L, Engine.stageTransferBonusPermille(portHubStage, 0L, 2L, true, 0L))
        assertEquals(200L, Engine.stageTransferBonusPermille(portHubStage, 100L, 1L, true, 850L))
        assertEquals(240L, Engine.stageTransferBonusPermille(portHubStage, 100L, 2L, true, 850L))
        assertEquals(240L, Engine.stageTransferBonusPermille(portHubStage, 100L, 3L, true, 0L))
        assertEquals(120L, Engine.stageTransferBonusPermille(portHubStage, 100L, 2L, true, 925L))
        assertEquals(0L, Engine.stageTransferBonusPermille(portHubStage, 100L, 2L, true, 1_000L))
        assertEquals(-50L, Engine.stageTransferBonusPermille(portHubStage, 100L, 4L, true, 1_000L))
        assertEquals(-150L, Engine.stageTransferBonusPermille(portHubStage, 100L, 10L, true, 1_000L))
    }

    @Test
    fun contractGradeAndOvertimeBoundaries() {
        assertEquals(IndustryFreightContractGrade.S, Engine.contractGrade(250L, 0, 1, true))
        assertEquals(IndustryFreightContractGrade.A, Engine.contractGrade(249L, 0, 0, true))
        assertEquals(IndustryFreightContractGrade.A, Engine.contractGrade(300L, 0, 2, true))
        assertEquals(IndustryFreightContractGrade.A, Engine.contractGrade(300L, 0, 0, false))
        assertEquals(IndustryFreightContractGrade.A, Engine.contractGrade(150L, 0, 5, false))
        assertEquals(IndustryFreightContractGrade.B, Engine.contractGrade(149L, 0, 0, true))
        assertEquals(IndustryFreightContractGrade.B, Engine.contractGrade(300L, 1, 0, true))
        assertEquals(IndustryFreightContractGrade.B, Engine.contractGrade(50L, 1, 4, false))
        assertEquals(IndustryFreightContractGrade.C, Engine.contractGrade(49L, 0, 0, true))
        assertEquals(IndustryFreightContractGrade.C, Engine.contractGrade(400L, 2, 0, true))

        val late = Engine.evaluateContract(
            IndustryFreightContractInput(
                chapterID = "hk:chapter:1",
                elapsedDays = 20L,
                deliveredFinalTonsSoFar = 600L,
                stageObservations = listOf(
                    IndustryFreightStageObservation(0, 100L, 100L, 100L),
                    IndustryFreightStageObservation(1, 0L, 100L, 90L),
                ),
            ),
        )!!
        assertEquals(IndustryFreightContractStatus.OVERDUE_FAILED, late.status)
        assertEquals(IndustryFreightContractGrade.UNMET, late.grade)
        assertEquals(0L, late.contractRewardCredits)
        val dl = late.alerts.first { it.kind == IndustryFreightBottleneckKind.DEADLINE_RISK }
        assertEquals(IndustryFreightAlertSeverity.CRITICAL, dl.severity)
        assertEquals(111L, dl.metricPermille)
        assertEquals(0L, dl.shortfallTons)
    }

    @Test
    fun recordMergeAlgebraicLawsAndUtf8Order() {
        val a = listOf(
            IndustryFreightCampaignRecord("zz:\uFF5E", IndustryFreightContractGrade.B, 18L, 500L),
            IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.C, 19L, 600L),
            IndustryFreightCampaignRecord("", IndustryFreightContractGrade.S, 1L, 999L),
        )
        val b = listOf(
            IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.A, 15L, 650L),
            IndustryFreightCampaignRecord("zz:\uD83D\uDE00", IndustryFreightContractGrade.UNMET, 5L, 100L),
        )
        val c = listOf(
            IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.UNMET, 2L, 800L),
            IndustryFreightCampaignRecord("hk:chapter:1", IndustryFreightContractGrade.S, 10L, 550L),
        )
        assertEquals(Engine.mergeRecords(a, b), Engine.mergeRecords(b, a))
        assertEquals(Engine.mergeRecords(Engine.mergeRecords(a, b), c), Engine.mergeRecords(a, Engine.mergeRecords(b, c)))
        val ab = Engine.mergeRecords(a, b)
        assertEquals(ab, Engine.mergeRecords(ab, ab))
        val mergedAll = Engine.mergeRecords(ab, c)
        assertEquals(listOf("hk:chapter:1", "tw:chapter:1", "zz:\uFF5E", "zz:\uD83D\uDE00"), mergedAll.map { it.chapterID })
        val tw1 = mergedAll.first { it.chapterID == "tw:chapter:1" }
        assertEquals(IndustryFreightContractGrade.A, tw1.bestGrade)
        assertEquals(15L, tw1.bestElapsedDays)
        assertEquals(800L, tw1.bestDeliveredTons)
        assertNull(Engine.evaluateContract(IndustryFreightContractInput("unknown:chapter:99", 5L, stageObservations = emptyList())))
    }

    @Test
    fun tenThousandRandomQuestionsMatchIosChecksumsBitForBit() {
        assertEquals(IndustryFreightRandomParity.expectedBatches, IndustryFreightRandomParity.computeBatches())
    }

    // MARK: - 1:1 Swift Source Synchronization Guards

    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val swiftSpec: String by lazy {
        swift("Sources/GamePresentation/IndustryFreightChainSpec.swift").replace(Regex("//.*"), "")
    }
    private val swiftEngine: String by lazy {
        swift("Sources/GamePresentation/IndustryFreightChainEngine.swift").replace(Regex("//.*"), "")
    }
    private val swiftTests: String by lazy {
        swift("Tests/GamePresentationStandaloneTests/IndustryFreightChainTests.swift")
    }

    private fun swiftCamelCase(entry: Enum<*>): String =
        entry.name.lowercase().split("_").reduce { acc, part -> acc + part.replaceFirstChar { it.uppercase() } }

    @Test
    fun everySwiftConstantMatchesKotlinSpec() {
        val declared = Regex("""public static let (\w+): U?Int64 = (-?[0-9a-fx_]+)""")
            .findAll(swiftSpec)
            .associate { match ->
                val raw = match.groupValues[2].replace("_", "")
                val value = if (raw.startsWith("0x")) raw.drop(2).toULong(16).toString() else raw
                match.groupValues[1] to value
            }
        assertEquals(
            mapOf(
                "contractVersion" to Spec.CONTRACT_VERSION.toString(),
                "permilleScale" to Spec.PERMILLE_SCALE.toString(),
                "maxTons" to Spec.MAX_TONS.toString(),
                "maxDays" to Spec.MAX_DAYS.toString(),
                "maxHops" to Spec.MAX_HOPS.toString(),
                "maxCongestionPermille" to Spec.MAX_CONGESTION_PERMILLE.toString(),
                "maxCredits" to Spec.MAX_CREDITS.toString(),
                "hubTransferBonusPermille" to Spec.HUB_TRANSFER_BONUS_PERMILLE.toString(),
                "additionalHopBonusPermille" to Spec.ADDITIONAL_HOP_BONUS_PERMILLE.toString(),
                "maxBonusExtraHops" to Spec.MAX_BONUS_EXTRA_HOPS.toString(),
                "portIntermodalBonusPermille" to Spec.PORT_INTERMODAL_BONUS_PERMILLE.toString(),
                "maxStageTransferBonusPermille" to Spec.MAX_STAGE_TRANSFER_BONUS_PERMILLE.toString(),
                "maxEfficientHops" to Spec.MAX_EFFICIENT_HOPS.toString(),
                "excessHopPenaltyPerHopPermille" to Spec.EXCESS_HOP_PENALTY_PER_HOP_PERMILLE.toString(),
                "minStageTransferModifierPermille" to Spec.MIN_STAGE_TRANSFER_MODIFIER_PERMILLE.toString(),
                "congestionPenaltyStartPermille" to Spec.CONGESTION_PENALTY_START_PERMILLE.toString(),
                "unbrokenChainMinFulfillmentPermille" to Spec.UNBROKEN_CHAIN_MIN_FULFILLMENT_PERMILLE.toString(),
                "starvationWarningPermille" to Spec.STARVATION_WARNING_PERMILLE.toString(),
                "starvationCriticalPermille" to Spec.STARVATION_CRITICAL_PERMILLE.toString(),
                "capacityWarningPermille" to Spec.CAPACITY_WARNING_PERMILLE.toString(),
                "capacityCriticalPermille" to Spec.CAPACITY_CRITICAL_PERMILLE.toString(),
                "saturationWarningPermille" to Spec.SATURATION_WARNING_PERMILLE.toString(),
                "congestionWarningPermille" to Spec.CONGESTION_WARNING_PERMILLE.toString(),
                "congestionCriticalPermille" to Spec.CONGESTION_CRITICAL_PERMILLE.toString(),
                "excessHopCriticalThreshold" to Spec.EXCESS_HOP_CRITICAL_THRESHOLD.toString(),
                "deadlineLagWarningPermille" to Spec.DEADLINE_LAG_WARNING_PERMILLE.toString(),
                "deadlineLagCriticalPermille" to Spec.DEADLINE_LAG_CRITICAL_PERMILLE.toString(),
                "gradeSEarlyMarginPermille" to Spec.GRADE_S_EARLY_MARGIN_PERMILLE.toString(),
                "gradeSMaxWarnings" to Spec.GRADE_S_MAX_WARNINGS.toString(),
                "gradeAEarlyMarginPermille" to Spec.GRADE_A_EARLY_MARGIN_PERMILLE.toString(),
                "gradeBEarlyMarginPermille" to Spec.GRADE_B_EARLY_MARGIN_PERMILLE.toString(),
                "gradeBMaxCriticals" to Spec.GRADE_B_MAX_CRITICALS.toString(),
                "fnvOffsetBasis" to Spec.FNV_OFFSET_BASIS.toString(),
                "fnvPrime" to Spec.FNV_PRIME.toString(),
            ),
            declared,
        )
    }

    @Test
    fun everySwiftEnumMatchesKotlinOrderAndRawValues() {
        fun declaredCases(enumName: String): List<Pair<String, String>> =
            Regex("""(?m)^    case (\w+) = "?([\w-]+)"?$""")
                .findAll(swiftSpec.substringAfter("public enum $enumName:").substringBefore("\n}"))
                .map { it.groupValues[1] to it.groupValues[2] }
                .toList()

        assertEquals(IndustryFreightRegion.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightRegion"))
        assertEquals(IndustryFreightNodeKind.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightNodeKind"))
        assertEquals(IndustryFreightCommodity.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightCommodity"))
        assertEquals(IndustryFreightBottleneckKind.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightBottleneckKind"))
        assertEquals(IndustryFreightAlertSeverity.entries.map { swiftCamelCase(it) to "${it.rawValue}" }, declaredCases("IndustryFreightAlertSeverity"))
        assertEquals(IndustryFreightContractStatus.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightContractStatus"))
        assertEquals(IndustryFreightContractGrade.entries.map { swiftCamelCase(it) to "${it.rawValue}" }, declaredCases("IndustryFreightContractGrade"))
        assertEquals(IndustryFreightChapterUnlockStatus.entries.map { swiftCamelCase(it) to it.rawValue }, declaredCases("IndustryFreightChapterUnlockStatus"))
        assertEquals(IndustryFreightCampaignRank.entries.map { swiftCamelCase(it) to "${it.rawValue}" }, declaredCases("IndustryFreightCampaignRank"))
    }

    @Test
    fun allSixteenSwiftCasesMatchKotlinExpectedStringsAndDigests() {
        val swiftCases = Regex("""expected:\s*"([^"]+)",\s*digest:\s*0x([0-9a-f_]+)""")
            .findAll(swiftSpec)
            .map { it.groupValues[1] to it.groupValues[2].replace("_", "") }
            .toList()
        assertEquals(16, swiftCases.size)
        val kotlinCases = Spec.cases.map { worked ->
            val ans = Engine.answer(worked)
            ans to Spec.fnv1a64(ans).toString(16).padStart(16, '0')
        }
        assertEquals(kotlinCases, swiftCases)
    }

    @Test
    fun swiftTestHoldsIdenticalRandomParityBatchChecksums() {
        val block = swiftTests.substringAfter("static let randomBatchDigests = [").substringBefore("]")
        val swiftDigests = Regex("\"([0-9a-f]{16})\"").findAll(block).map { it.groupValues[1] }.toList()
        assertEquals(10, swiftDigests.size)
        assertEquals(IndustryFreightRandomParity.expectedBatches, swiftDigests)
    }

    @Test
    fun noFloatingPointTypesExistInSwiftOrKotlinContractFiles() {
        val floatPattern = Regex("""\b(Double|Float|CGFloat|Float32|Float64)\b""")
        assertFalse(floatPattern.containsMatchIn(swiftSpec))
        assertFalse(floatPattern.containsMatchIn(swiftEngine))
        assertFalse(floatPattern.containsMatchIn(StringsAndWiringTestSources.source("IndustryFreightChainSpec.kt")))
        assertFalse(floatPattern.containsMatchIn(StringsAndWiringTestSources.source("IndustryFreightChainEngine.kt")))
    }

    @Test
    fun swiftSourceLocksMatchKotlinPort() {
        fun lock(code: String): String = Spec.fnv1a64(code.replace(Regex("\\s+"), "")).toString(16).padStart(16, '0')
        assertEquals(
            "IndustryFreightChainSpec.swift changed: carry the change over to Kotlin, then update this lock",
            "b65a9240aa2de711",
            lock(swiftSpec),
        )
        assertEquals(
            "IndustryFreightChainEngine.swift changed: carry the change over to Kotlin, then update this lock",
            "00f91de65586091c",
            lock(swiftEngine),
        )
    }
}

private object IndustryFreightRandomParity {
    private class SplitMix64(private var state: ULong) {
        fun next(bound: Int): Long {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return ((z xor (z shr 31)) % bound.toULong()).toLong()
        }
    }

    fun computeBatches(): List<String> {
        val rng = SplitMix64(2_263uL)
        val chapters = Spec.chapters
        val grades = IndustryFreightContractGrade.entries
        val regions = IndustryFreightRegion.entries

        return List(10) {
            val block = buildString {
                repeat(1_000) {
                    val chapter = chapters[rng.next(chapters.size).toInt()]
                    val recipe = Spec.recipe(chapter.recipeID)!!
                    val elapsed = rng.next(40) - 3L
                    val priorTons = rng.next(800) - 50L
                    val obsCount = rng.next(recipe.stages.size + 2).toInt()
                    val stageObs = List(obsCount) {
                        IndustryFreightStageObservation(
                            stageIndex = rng.next(recipe.stages.size).toInt(),
                            sourceSupplyTons = rng.next(2_200) - 100L,
                            transportCapacityTons = rng.next(2_200) - 100L,
                            destinationDemandTons = rng.next(2_000) - 50L,
                            destinationStockTons = rng.next(1_500) - 50L,
                            destinationStorageCapTons = rng.next(2_400) - 50L,
                            transferHops = rng.next(10) - 1L,
                            usesDedicatedTransferHub = rng.next(2) == 1L,
                            transferCongestionPermille = rng.next(1_400) - 50L,
                        )
                    }
                    val recCount = rng.next(8).toInt()
                    val recs = List(recCount) {
                        IndustryFreightCampaignRecord(
                            chapterID = chapters[rng.next(chapters.size).toInt()].id,
                            bestGrade = grades[rng.next(grades.size).toInt()],
                            bestElapsedDays = rng.next(35) - 2L,
                            bestDeliveredTons = rng.next(2_000) - 20L,
                        )
                    }
                    val active = regions.filter { rng.next(3) > 0L }.toMutableSet()
                    if (active.isEmpty()) active += chapter.region
                    val worked = IndustryFreightStandardCase(
                        id = "Q",
                        chapterID = chapter.id,
                        elapsedDays = elapsed,
                        deliveredFinalTonsSoFar = priorTons,
                        stageObservations = stageObs,
                        priorCampaignRecords = recs,
                        activeRegions = active,
                        expected = "",
                        digest = 0uL,
                    )
                    val ans = Engine.answer(worked)
                    assertTrue(ans, ans.contains("mass=true"))
                    append(ans).append('\n')
                }
            }
            Spec.fnv1a64(block).toString(16).padStart(16, '0')
        }
    }

    val expectedBatches = listOf(
        "e1d3a26bb8069a5e", "decac6b93d4c8e49", "7e868b203db66dc1", "20c6378cec98f4e3", "e6b653811edc0e2e",
        "eeadfbcf2ac8c13b", "f2d0ae40238ae255", "8d7494e753e7e20f", "1dd90ea7c111298b", "d037d8152cb4f701",
    )
}
