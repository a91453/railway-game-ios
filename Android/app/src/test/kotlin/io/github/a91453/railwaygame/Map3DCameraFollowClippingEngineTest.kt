package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DCameraFollowClippingEngine as Engine
import io.github.a91453.railwaygame.Map3DCameraFollowClippingRegistry as Spec

/**
 * Decision 2046: the Android copy of iOS's decision 1514. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/Map3DCameraFollowClippingTests.swift`)
 * with the same numbers, then Android's: the two Swift files read as text and
 * held to the Kotlin ones, and checksums of what the Swift engine answers to
 * 100,000 random questions.
 */
class Map3DCameraFollowClippingEngineTest {
    private fun ground(
        desired: Long, terrain: Long = 0, water: Long? = null, viaduct: Long? = null, bottom: Long? = null, top: Long? = null,
    ) = Engine.resolveGround(Map3DCameraGroundInput(Map3DCameraFollowMode.TRAIN_FOLLOW, desired, terrain, water, viaduct, bottom, top))

    private fun tunnel(
        distance: Long, inside: Boolean = false, ahead: Boolean = true, track: Long = 40_000, ridge: Long? = 160_000, pitch: Long = 300,
    ) = Engine.resolveTunnel(Map3DCameraTunnelInput(distance, inside, ahead, track, ridge, pitch))

    private fun boom(desired: Long, obstacle: Long?, pitch: Long = 300) =
        Engine.resolveBoom(Map3DCameraBoomInput(desired, obstacle, pitch))

    private fun damp(
        mode: Map3DCameraFollowMode = Map3DCameraFollowMode.TRAIN_FOLLOW, dt: Long = 16,
        focus: List<Long> = listOf(0, 0, 0), yaw: Long = 0, target: List<Long> = listOf(0, 0, 0), targetYaw: Long = 0,
    ) = Engine.step(Map3DCameraDampingInput(mode, dt, focus[0], focus[1], focus[2], yaw, target[0], target[1], target[2], targetYaw))

    private fun numbered(prefix: String, count: Int) = (1..count).map { prefix + "$it".padStart(2, '0') }

    // iOS's cases: the registry

    @Test
    fun registryHoldsTogether() {
        assertEquals(emptyList<String>(), Spec.problems())
        assertEquals(12, Spec.SCENARIOS.size)
        assertEquals(16, Spec.CASES.size)
        assertEquals(numbered("V", 16), Spec.CASES.map { it.id })
        assertEquals(numbered("S", 12), Spec.SCENARIOS.map { it.id })
        assertEquals(Map3DCameraClipRegion.entries.toSet(), Spec.SCENARIOS.map { it.region }.toSet())
        assertEquals(Map3DCameraClipFocus.entries.toSet(), Spec.SCENARIOS.map { it.focus }.toSet())
        assertEquals(Spec.CASES.map { it.id }.toSet(), Spec.SCENARIOS.flatMap { it.caseIDs }.toSet())
    }

    @Test
    fun exactMathConstantsAreTheirSums() {
        assertEquals(Spec.MIN_GROUND_CLEARANCE_MM + Spec.NEAR_CLIP_GUARD_RADIUS_MM, Spec.SURFACE_FLOOR_OFFSET_MM)
        assertEquals(3_300L, Spec.SURFACE_FLOOR_OFFSET_MM)
        assertEquals(Spec.SURFACE_FLOOR_OFFSET_MM + Spec.OVERHEAD_CLEARANCE_MM, Spec.MIN_SANDWICH_GAP_MM)
        assertEquals(5_100L, Spec.MIN_SANDWICH_GAP_MM)
        assertEquals(Spec.FULL_CIRCLE_DECIDEG, Spec.HALF_CIRCLE_DECIDEG * 2)
    }

    @Test
    fun constantTableListsEveryValueWithItsProvenance() {
        val names = Spec.CONSTANTS.map { it.name }
        assertEquals(names.toSet().size, names.size)
        assertEquals(31, names.size)
        assertEquals(
            setOf(
                "surfaceFloorOffsetMm", "minSandwichGapMm", "minDtMs", "permilleScale", "msPerSecond",
                "fullCircleDecideg", "halfCircleDecideg", "straightDownPitchDecideg",
            ),
            Spec.CONSTANTS.filter { it.provenance == Map3DCameraClipProvenance.EXACT_MATH }.map { it.name }.toSet(),
        )
        assertEquals(23, Spec.pendingConstants.size)
        assertTrue(Spec.pendingConstants.all { it.provenance == Map3DCameraClipProvenance.GAME_DEFAULT })
        val byName = Spec.CONSTANTS.associate { it.name to it.value }
        assertEquals(2_500L, byName["minGroundClearanceMm"])
        assertEquals(500_000L, byName["snapTeleportThresholdMm"])
        assertEquals(900L, byName["maxYawRateDecidegPerSec"])
    }

    @Test
    fun everyCaseRunsItsScenariosRule() {
        for (item in Spec.CASES) {
            assertEquals(item.id, Spec.SCENARIOS.first { it.id == item.scenarioID }.focus, item.input.focus)
        }
    }

    // iOS's cases: rule 1, the clearance envelope

    @Test
    fun highestSurfaceAndFloor() {
        val r = ground(1_000, terrain = -5_000, water = 0, viaduct = null)
        assertEquals(0L, r.surfaceMm)
        assertEquals(3_300L, r.floorMm)
        assertEquals(Map3DCameraGroundOutcome.CLAMPED_ABOVE_SURFACE, r.outcome)
        assertEquals(2_300L, r.liftDeltaMm)
        val onDeck = ground(20_000, terrain = 1_000, water = 2_000, viaduct = 13_000)
        assertEquals(13_000L, onDeck.surfaceMm)
        assertEquals(Map3DCameraGroundOutcome.CLEAR, onDeck.outcome)
        assertEquals(0L, onDeck.liftDeltaMm)
        assertEquals(Map3DCameraGroundOutcome.CLEAR, ground(3_300).outcome)
        assertEquals(Map3DCameraGroundOutcome.CLAMPED_ABOVE_SURFACE, ground(3_299).outcome)
        assertEquals(1L, ground(3_299).liftDeltaMm)
    }

    @Test
    fun sandwichGapBoundary() {
        // A 5100 mm gap holds the eye at exactly 3300 mm, from below and from above.
        val fits = ground(3_000, bottom = 5_100, top = 7_000)
        assertEquals(5_100L, fits.gapMm)
        assertEquals(Map3DCameraGroundOutcome.CLAMPED_ABOVE_SURFACE, fits.outcome)
        assertEquals(3_300L, fits.altitudeMm)
        val pressed = ground(4_000, bottom = 5_100, top = 7_000)
        assertEquals(Map3DCameraGroundOutcome.CLAMPED_BELOW_DECK, pressed.outcome)
        assertEquals(3_300L, pressed.altitudeMm)
        assertEquals(-700L, pressed.liftDeltaMm)
        assertEquals(Map3DCameraGroundOutcome.CLEAR, ground(3_300, bottom = 5_100, top = 7_000).outcome)
        val escapes = ground(4_000, bottom = 5_099, top = 7_000)
        assertEquals(5_099L, escapes.gapMm)
        assertEquals(Map3DCameraGroundOutcome.ESCAPE_ABOVE_VIADUCT, escapes.outcome)
        assertEquals(10_300L, escapes.altitudeMm)
        assertEquals(6_300L, escapes.liftDeltaMm)
    }

    @Test
    fun belowDeckAndInsideOrOverDeck() {
        val below = ground(11_000, bottom = 12_000, top = 14_000)
        assertEquals(Map3DCameraGroundOutcome.CLAMPED_BELOW_DECK, below.outcome)
        assertEquals(10_200L, below.altitudeMm)
        assertEquals(-800L, below.liftDeltaMm)
        assertEquals(Map3DCameraGroundOutcome.CLEAR, ground(10_200, bottom = 12_000, top = 14_000).outcome)
        val inSlab = ground(13_000, bottom = 12_000, top = 14_000)
        assertEquals(Map3DCameraGroundOutcome.ESCAPE_ABOVE_VIADUCT, inSlab.outcome)
        assertEquals(17_300L, inSlab.altitudeMm)
        assertEquals(Map3DCameraGroundOutcome.CLEAR, ground(17_300, bottom = 12_000, top = 14_000).outcome)
        // A deck given by its underside only is taken as thin.
        assertEquals(8_300L, ground(4_000, bottom = 5_000, top = null).altitudeMm)
        // A deck not over the surface is no deck.
        val buried = ground(1_000, terrain = 6_000, bottom = 5_000, top = 5_500)
        assertNull(buried.gapMm)
        assertEquals(9_300L, buried.altitudeMm)
    }

    // iOS's cases: rule 2, the tunnel portal

    @Test
    fun tunnelPhaseBoundaries() {
        assertEquals(Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR, tunnel(45_000).phase)
        assertEquals(Map3DCameraTunnelPhase.APPROACHING_PORTAL, tunnel(44_999).phase)
        assertEquals(0L, tunnel(44_999).progressPermille)
        assertEquals(Map3DCameraTunnelPhase.APPROACHING_PORTAL, tunnel(0).phase)
        assertEquals(1_000L, tunnel(0).progressPermille)
        assertEquals(450L, tunnel(0).boomPermille)
        assertEquals(500L, tunnel(0).pitchDecideg)
        assertEquals(Map3DCameraTunnelPhase.INSIDE_TUNNEL_OVERLOOK, tunnel(-1).phase)
        assertEquals(Map3DCameraTunnelPhase.INSIDE_TUNNEL_OVERLOOK, tunnel(10, inside = true).phase)
        assertEquals(Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR, tunnel(35_000, ahead = false).phase)
        assertEquals(Map3DCameraTunnelPhase.EXITING_PORTAL, tunnel(34_999, ahead = false).phase)
        assertEquals(450L, tunnel(0, ahead = false).boomPermille)
        assertEquals(Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR, tunnel(40_000, ahead = false).phase)
        assertEquals(Map3DCameraTunnelPhase.APPROACHING_PORTAL, tunnel(40_000, ahead = true).phase)
        val open = tunnel(100_000)
        assertEquals(1_000L, open.boomPermille)
        assertEquals(300L, open.pitchDecideg)
        assertNull(open.minAltitudeMm)
    }

    @Test
    fun insideTunnelOverlookBase() {
        val ridge = tunnel(-500, inside = true, track = 120_000, ridge = 310_000, pitch = 300)
        assertEquals(Map3DCameraOverlookBase.RIDGE, ridge.overlookBase)
        assertEquals(322_000L, ridge.minAltitudeMm)
        assertEquals(750L, ridge.pitchDecideg)
        val none = tunnel(-500, inside = true, track = 85_000, ridge = null)
        assertEquals(Map3DCameraOverlookBase.TRACK, none.overlookBase)
        assertEquals(97_000L, none.minAltitudeMm)
        val lower = tunnel(-500, inside = true, track = 85_000, ridge = 80_000)
        assertEquals(Map3DCameraOverlookBase.TRACK, lower.overlookBase)
        assertEquals(97_000L, lower.minAltitudeMm)
        val level = tunnel(-500, inside = true, track = 85_000, ridge = 85_000)
        assertEquals(Map3DCameraOverlookBase.RIDGE, level.overlookBase)
        assertEquals(97_000L, level.minAltitudeMm)
        assertEquals(820L, tunnel(-500, inside = true, pitch = 820).pitchDecideg)
    }

    // iOS's cases: rule 3, the boom pullback

    @Test
    fun boomPullbackBoundaries() {
        val free = boom(60_000, obstacle = null)
        assertFalse(free.pullbackTriggered)
        assertEquals(60_000L, free.boomMm)
        assertFalse(boom(60_000, obstacle = 61_500).pullbackTriggered)
        val just = boom(60_000, obstacle = 61_499)
        assertTrue(just.pullbackTriggered)
        assertEquals(1L, just.pullbackDeltaMm)
        val ordinary = boom(60_000, obstacle = 30_000, pitch = 350)
        assertEquals(28_500L, ordinary.boomMm)
        assertFalse(ordinary.elevatePitchOverride)
        assertEquals(350L, ordinary.pitchDecideg)
    }

    @Test
    fun canyonPitchOverrideBoundary() {
        val edge = boom(40_000, obstacle = 7_500)
        assertEquals(6_000L, edge.boomMm)
        assertFalse(edge.elevatePitchOverride)
        val canyon = boom(40_000, obstacle = 7_499)
        assertEquals(6_000L, canyon.boomMm)
        assertTrue(canyon.elevatePitchOverride)
        assertEquals(420L, canyon.pitchDecideg)
        assertEquals(34_000L, canyon.pullbackDeltaMm)
        assertEquals(600L, boom(40_000, obstacle = 0, pitch = 600).pitchDecideg)
        assertTrue(boom(40_000, obstacle = -2_000).elevatePitchOverride)
    }

    // iOS's cases: rule 4, damping and the yaw rate limit

    @Test
    fun shortestYawDeltaAcrossNorth() {
        assertEquals(100L, Engine.shortestYawDelta(from = 3_550, to = 50))
        assertEquals(-100L, Engine.shortestYawDelta(from = 50, to = 3_550))
        assertEquals(1_800L, Engine.shortestYawDelta(from = 0, to = 1_800))
        assertEquals(1_800L, Engine.shortestYawDelta(from = 1_800, to = 0))
        assertEquals(-1_799L, Engine.shortestYawDelta(from = 0, to = 1_801))
        assertEquals(0L, Engine.shortestYawDelta(from = 0, to = 3_600))
        assertEquals(3_599L, Engine.normalizeYaw(-1))
        assertEquals(10L, Engine.normalizeYaw(7_210))
        val crossing = damp(yaw = 3_595, targetYaw = 20)
        assertEquals(25L, crossing.yawDeltaDecideg)
        assertEquals(1L, crossing.yawStepDecideg)
        assertEquals(3_596L, crossing.yawDecideg)
        val back = damp(yaw = 5, targetYaw = 3_400)
        assertEquals(-205L, back.yawDeltaDecideg)
        assertEquals(-13L, back.yawStepDecideg)
        assertEquals(3_592L, back.yawDecideg)
    }

    @Test
    fun yawRateLimitPerStep() {
        assertEquals(14L, Engine.maxYawStep(dtMs = 16))
        assertEquals(7L, Engine.maxYawStep(dtMs = 8))
        assertEquals(29L, Engine.maxYawStep(dtMs = 33))
        assertEquals(0L, Engine.maxYawStep(dtMs = 1))
        assertEquals(90L, Engine.maxYawStep(dtMs = 500))
        assertEquals(1L, Engine.clampDt(0))
        assertEquals(100L, Engine.clampDt(250))
        assertEquals(64L, Engine.alphaPermille(dtMs = 16, gainPermille = 4_000))
        assertEquals(1_000L, Engine.alphaPermille(dtMs = 100, gainPermille = 20_000))
        assertEquals(0L, damp(dt = 1, yaw = 0, targetYaw = 900).yawDecideg)
    }

    @Test
    fun halfTurnReversalNeverPassesTheRate() {
        var yaw = 0L
        var elapsed = 0L
        var frames = 0
        while (yaw != 1_800L && frames < 10_000) {
            val r = damp(mode = Map3DCameraFollowMode.CAB_OVERLOOK, dt = 16, yaw = yaw, targetYaw = 1_800)
            assertTrue(abs(r.yawStepDecideg) * Spec.MS_PER_SECOND <= Spec.MAX_YAW_RATE_DECIDEG_PER_SEC * 16)
            assertTrue("a half turn goes the positive way", r.yawStepDecideg >= 0)
            yaw = r.yawDecideg
            elapsed += 16
            frames += 1
        }
        assertEquals(1_800L, yaw)
        assertTrue("180° at 90°/s takes at least 2 s", elapsed * Spec.MAX_YAW_RATE_DECIDEG_PER_SEC >= 1_800 * Spec.MS_PER_SECOND)
    }

    @Test
    fun targetJumpBoundaries() {
        val damped = Map3DCameraTargetTransition.CONTINUOUS_DAMP
        val glides = Map3DCameraTargetTransition.GLIDE_TRANSITION
        val cuts = Map3DCameraTargetTransition.CUT_WITH_FADE
        assertEquals(damped, Engine.classifyJump(500_000, 0, 0))
        assertEquals(glides, Engine.classifyJump(500_001, 0, 0))
        assertEquals(damped, Engine.classifyJump(300_000, 400_000, 0))
        assertEquals(glides, Engine.classifyJump(300_000, 400_001, 0))
        assertEquals(glides, Engine.classifyJump(-5_000_000, 0, 0))
        assertEquals(cuts, Engine.classifyJump(0, -5_000_001, 0))
        assertEquals(cuts, Engine.classifyJump(4_000_000, 4_000_000, 0))
        assertEquals(cuts, Engine.classifyJump(Long.MAX_VALUE / 2, Long.MAX_VALUE / 2, Long.MAX_VALUE / 2))
        val cut = damp(focus = listOf(0, 0, 0), yaw = 900, target = listOf(30_000_000, 12_000_000, 25_000), targetYaw = 2_250)
        assertEquals(cuts, cut.transition)
        assertEquals(400L, cut.fadeMs)
        assertEquals(2_250L, cut.yawDecideg)
        assertEquals(listOf(30_000_000L, 12_000_000L, 25_000L), listOf(cut.focusXMm, cut.focusYMm, cut.focusZMm))
        val glide = damp(dt = 16, target = listOf(600_000, 0, 0))
        assertEquals(glides, glide.transition)
        assertEquals(40L, glide.alphaPermille)
        assertEquals(0L, glide.fadeMs)
    }

    @Test
    fun dampingReachesItsTargetExactly() {
        assertEquals(1L, Engine.dampedStep(3, alphaPermille = 64))
        assertEquals(-1L, Engine.dampedStep(-3, alphaPermille = 64))
        assertEquals(0L, Engine.dampedStep(0, alphaPermille = 64))
        assertEquals(-64L, Engine.dampedStep(-1_000, alphaPermille = 64))
        var focus = listOf(0L, 0L, 0L)
        val target = listOf(12_345L, -6_789L, 250L)
        var frames = 0
        while (focus != target && frames < 10_000) {
            val r = damp(focus = focus, target = target)
            assertEquals(Map3DCameraTargetTransition.CONTINUOUS_DAMP, r.transition)
            focus = listOf(r.focusXMm, r.focusYMm, r.focusZMm)
            frames += 1
        }
        assertEquals(target, focus)
        assertTrue("$frames frames", frames < 400)
        val still = damp(focus = listOf(5, 5, 5), yaw = 100, target = listOf(5, 5, 5), targetYaw = 100)
        assertEquals(listOf(5L, 5L, 5L, 100L), listOf(still.focusXMm, still.focusYMm, still.focusZMm, still.yawDecideg))
        assertFalse(still.yawClamped)
    }

    @Test
    fun modesHaveTheirGains() {
        val away = listOf(1_000L, 0L, 0L)
        assertEquals(96L, damp(mode = Map3DCameraFollowMode.FREE_ORBIT, target = away).alphaPermille)
        assertEquals(64L, damp(mode = Map3DCameraFollowMode.TRAIN_FOLLOW, target = away).alphaPermille)
        assertEquals(128L, damp(mode = Map3DCameraFollowMode.CAB_OVERLOOK, target = away).alphaPermille)
        assertEquals(32L, damp(mode = Map3DCameraFollowMode.TRAIN_FOLLOW, dt = 8, target = away).alphaPermille)
    }

    // iOS's cases: the sixteen worked cases

    @Test
    fun workedCasesMatchTheRegistryWordForWord() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        assertEquals(Spec.CASES.map { it.expectedLine }, Engine.allLines())
        for (item in Spec.CASES) assertTrue(item.id, item.expectedLine.startsWith(item.id + " "))
    }

    @Test
    fun workedCasesMatchTheDecisionWordForWord() {
        val text = StringsAndWiringTestSources.repositoryFile("docs/decisions/1514.md").readText()
        assertTrue(text.startsWith("### 1514. "))
        var inside = false
        val lines = mutableListOf<String>()
        for (line in text.lines()) {
            if (line.startsWith("```")) {
                inside = !inside
            } else if (inside && Regex("V.. .+").matches(line)) {
                lines += line
            }
        }
        assertEquals(lines, Engine.allLines())
        for (constant in Spec.pendingConstants) {
            assertTrue("the decision does not list ${constant.name}", "`${constant.name}`" in text)
        }
    }

    @Test
    fun auditScriptSitsBesideTheDecision() {
        val text = StringsAndWiringTestSources.repositoryFile("tools/map3d-preview/camera_follow_clipping_audit.py").readText()
        for (constant in Spec.CONSTANTS) {
            assertTrue("the audit does not know ${constant.name}", "\"${constant.name}\": " in text)
        }
    }

    /** iOS's `testDeterministicAndCodable`, without the `Codable` half: nothing here is saved or sent. */
    @Test
    fun theSameQuestionHasTheSameAnswer() {
        assertEquals(Engine.allLines(), Engine.allLines())
        val target = listOf(10L, 0L, 0L)
        assertEquals(damp(target = target, targetYaw = 10), damp(target = target, targetYaw = 10))
    }

    // Android: the checks themselves notice what is wrong

    @Test
    fun aBrokenRegistryIsReported() {
        fun case(index: Int, change: (Map3DCameraClipCase) -> Map3DCameraClipCase) =
            Spec.CASES.mapIndexed { i, item -> if (i == index) change(item) else item }
        fun scenario(index: Int, change: (Map3DCameraClipScenario) -> Map3DCameraClipScenario) =
            Spec.SCENARIOS.mapIndexed { i, item -> if (i == index) change(item) else item }

        val twice = Spec.CONSTANTS + Spec.CONSTANTS.first { it.name == "minDtMs" }
        assertEquals(listOf("constant minDtMs listed twice"), Spec.problems(constants = twice))
        assertEquals(
            listOf("11 scenarios, not 12", "V10 names unknown scenario S12"), Spec.problems(scenarios = Spec.SCENARIOS.dropLast(1)),
        )
        assertEquals(listOf("15 cases, not 16", "S10 lists V16, which is not its case"), Spec.problems(cases = Spec.CASES.dropLast(1)))
        assertEquals(
            listOf("duplicate scenario id", "V10 names unknown scenario S12", "S11 lists V10, which is not its case"),
            Spec.problems(scenarios = scenario(11) { it.copy(id = "S11") }),
        )
        assertEquals(
            listOf("duplicate case id", "case 2 is V01, not V02", "V01 line does not start with its id", "S01 lists V02, which is not its case"),
            Spec.problems(cases = case(1) { it.copy(id = "V01") }),
        )
        assertEquals(
            listOf("a region has no scenario"), Spec.problems(scenarios = scenario(7) { it.copy(region = Map3DCameraClipRegion.JAPAN) }),
        )
        assertEquals(
            listOf("a rule has no scenario", "V11 runs another rule than S11", "V12 runs another rule than S05"),
            Spec.problems(
                scenarios = Spec.SCENARIOS.map {
                    if (it.focus == Map3DCameraClipFocus.BOOM_PULLBACK) it.copy(focus = Map3DCameraClipFocus.DAMPING) else it
                },
            ),
        )
        assertEquals(
            listOf("S08 does not list V04", "S08 has no case"), Spec.problems(scenarios = scenario(7) { it.copy(caseIDs = emptyList()) }),
        )
        for ((desired, isInRange) in listOf(17_999L to false, 18_000L to true, 119_999L to true, 120_000L to false)) {
            assertEquals(
                "$desired", if (isInRange) emptyList() else listOf("V11 boom outside 18000 ..< 120000"),
                Spec.problems(cases = case(10) { it.copy(input = Map3DCameraBoomInput(desired, 30_000, 350)) }),
            )
        }
        assertEquals(
            listOf("V01 gives only one side of the overhead deck"),
            Spec.problems(cases = case(0) { it.copy(input = (it.input as Map3DCameraGroundInput).copy(overheadDeckTopMm = null)) }),
        )
        val wrong = Spec.CASES[10].copy(expectedLine = "V11 something else")
        assertEquals(listOf("V11 something else / ${Spec.CASES[10].expectedLine}"), Engine.mismatches(listOf(Spec.CASES[0], wrong)))
    }

    // Android: the Swift files say the same

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val kotlinFiles = listOf("Map3DCameraFollowClippingSpec.kt", "Map3DCameraFollowClippingEngine.kt")
    private val spec = swift("Map3DCameraFollowClippingSpec.swift")
    private val engine = swift("Map3DCameraFollowClippingEngine.swift")

    /** `minDtMs` as Kotlin writes a constant: `MIN_DT_MS`. */
    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val constants = Regex("""public static let (\w+) = ([\d_]+)\n""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        val tables = Regex("""public static let (\w+): \[\w+] = \[\n""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(listOf("constants", "scenarios", "cases"), tables)
        assertEquals(31, constants.size)
        val declarations = Regex("""\bstatic let\b""").findAll(spec + engine).count()
        assertEquals("a declaration this test cannot read", declarations, constants.size + tables.size)
        val kotlin = Spec::class.java.declaredFields.filter { it.type == Long::class.javaPrimitiveType }
            .associate { it.name to it.getLong(null) }
        assertEquals(constants.mapKeys { kotlinName(it.key) }, kotlin)
        assertEquals("the table of constants", constants, Spec.CONSTANTS.associate { it.name to it.value })
    }

    /** A Kotlin row written out as Swift, field by field in order. */
    private fun swiftLiteral(value: Any?): String = when (value) {
        null -> "nil"
        is String -> "\"$value\""
        is Long, is Boolean -> "$value"
        is List<*> -> value.joinToString(", ", "[", "]") { swiftLiteral(it) }
        is Enum<*> -> "." + value.javaClass.getMethod("getRawValue").invoke(value)
        is Map3DCameraGroundInput -> ".ground(${swiftInit(value)})"
        is Map3DCameraTunnelInput -> ".tunnel(${swiftInit(value)})"
        is Map3DCameraBoomInput -> ".boom(${swiftInit(value)})"
        is Map3DCameraDampingInput -> ".damping(${swiftInit(value)})"
        else -> error("no Swift for $value")
    }

    private fun swiftInit(row: Any): String = row.javaClass.declaredFields
        .filter { !it.isSynthetic && !Modifier.isStatic(it.modifiers) }
        .joinToString(", ", ".init(", ")") { field ->
            field.isAccessible = true
            "${field.name}: ${swiftLiteral(field.get(row))}"
        }

    /** Every row of the three tables, compared with the file but for its line breaks and `_` in numbers. */
    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val kotlin = mapOf(
            "constants" to Spec.CONSTANTS.map { swiftInit(it).replace("value: ${it.value}", "value: ${it.name}") },
            "scenarios" to Spec.SCENARIOS.map(::swiftInit),
            "cases" to Spec.CASES.map(::swiftInit),
        )
        for ((name, rows) in kotlin) {
            val table = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.groupValues[1]
            val swiftRows = table.split(Regex("""(?m)^ {8}(?=\.init\()""")).drop(1).map { row ->
                row.trim().removeSuffix(",").replace(Regex("\\s+"), " ").replace("( ", "(").replace(" )", ")")
                    .replace(Regex("""(?<=\d)_(?=\d)"""), "")
            }
            assertEquals(name, swiftRows.joinToString("\n"), rows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = listOf(
            Map3DCameraFollowMode.entries, Map3DCameraClipProvenance.entries, Map3DCameraClipUnit.entries, Map3DCameraClipFocus.entries,
            Map3DCameraClipRegion.entries, Map3DCameraGroundOutcome.entries, Map3DCameraTunnelPhase.entries,
            Map3DCameraOverlookBase.entries, Map3DCameraTargetTransition.entries,
        ).associate { entries -> entries.first().javaClass.simpleName to entries.map { swiftLiteral(it).drop(1) to it.name } }
        val declared = Regex("""public enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + engine)
            .associate { found ->
                found.groupValues[1] to Regex("""(?m)^ *case (.+)$""").findAll(found.groupValues[2])
                    .map { it.groupValues[1].trim() }.map { it to kotlinName(it) }.toList()
            }
        assertEquals(declared, kotlin)
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val declared = Regex("""public struct (\w+)[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + engine).associate { found ->
            found.groupValues[1] to Regex("""public (?:let|var) (\w+): (.+)""").findAll(found.groupValues[2])
                .map { "${it.groupValues[1]}: ${it.groupValues[2].trim()}" }.toList()
        }
        val sources = kotlinFiles.joinToString("\n") { StringsAndWiringTestSources.source(it) }
        val kotlin = Regex("""data class (\w+)\(\n(.*?)\n\)""", RegexOption.DOT_MATCHES_ALL).findAll(sources).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ {4}val (\w+): (.+),$""").findAll(found.groupValues[2]).map {
                val type = it.groupValues[2].replace("Long", "Int").replace("Boolean", "Bool").replace("List<String>", "[String]")
                "${it.groupValues[1]}: $type"
            }.toList()
        }
        assertEquals(11, declared.size)
        assertEquals(declared, kotlin)
    }

    /**
     * The rules are in Swift's functions, which no table shows. Each one's FNV-1a
     * without comments and white space: when one differs, iOS changed it. Carry
     * the change over to Kotlin, work out [swiftAnswers] again (decision 2046 §4)
     * and only then write the new number here.
     */
    private val swiftFunctions = mapOf(
        "focus" to "b2572a8b2632a61b",
        "dampingGainPermille" to "681e61776ae9fbd6",
        "pendingConstants" to "39d7d312cf8ba340",
        "problems" to "49d5fbce17fbcc70",
        "resolveGround" to "1d2ba51edac9af0c",
        "tunnelPhase" to "82b7df576813fee9",
        "resolveTunnel" to "184ad641f634041f",
        "resolveBoom" to "720790b085a6c15c",
        "clampDt" to "17721d4a1df88b0c",
        "alphaPermille" to "34be0c05afc88141",
        "normalizeYaw" to "7bd301fdf61161b6",
        "shortestYawDelta" to "126780feaba46d9a",
        "maxYawStep" to "11dd815c35fc4405",
        "dampedStep" to "d1c1153fd289a40f",
        "classifyJump" to "2ce7cf34997778d5",
        "step" to "371b54f6ce2ada64",
        "clampPitch" to "8fdf401a3d81ff00",
        "text" to "7f67ddfe160179c8",
        "line" to "be12d932461efcbf",
        "allLines" to "a307db15129c2958",
        "mismatches" to "8e4b89e4f7f4e487",
    )

    @Test
    fun everySwiftFunctionIsTheOneThisWasPortedFrom() {
        val functions = Regex("""(?ms)^ {4}(?:public |private )?(?:static )?(?:func|var) (\w+)\b.*?\n {4}}$""")
            .findAll(spec + engine).map { it.groupValues[1] to fnv(it.value.replace(Regex("\\s+"), "")) }.toList()
        assertEquals("a name twice", functions.size, functions.toMap().size)
        assertEquals(
            "iOS changed a rule: port it, then update this lock (decision 2046 §4)",
            swiftFunctions.entries.joinToString("\n") { "${it.key} ${it.value}" }, functions.joinToString("\n") { "${it.first} ${it.second}" },
        )
    }

    private fun fnv(text: String): String = Map3DNightTunnelFacadeEngine.fnv1a64(text).toString(16)

    // Android: the Swift engine's own answers

    /**
     * What the Swift engine answered: the FNV-1a of 25,000 lines for each rule,
     * asked [question] from a generator started at 2046. Worked out by running
     * the Swift files with the program in decision 2046 §4, not by this code.
     */
    private val swiftAnswers = mapOf(
        Map3DCameraClipFocus.GROUND_CLEARANCE to "1e50b0b0ad395d8",
        Map3DCameraClipFocus.TUNNEL_PORTAL to "24206c09d276e3dd",
        Map3DCameraClipFocus.BOOM_PULLBACK to "2ea8d67f527c258b",
        Map3DCameraClipFocus.DAMPING to "544c4dc340f631c7",
    )

    private class Random(private var state: ULong) {
        fun next(bound: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toLong()
        }

        fun mode() = Map3DCameraFollowMode.entries[next(3).toInt()]
    }

    /** Heights on a 100 mm grid with a millimetre either side, so that the limits are met often. */
    private fun question(focus: Map3DCameraClipFocus, r: Random): Map3DCameraClipCaseInput = when (focus) {
        Map3DCameraClipFocus.GROUND_CLEARANCE -> {
            val mode = r.mode()
            val terrain = r.next(60) * 1_000 - 10_000
            val water = if (r.next(3) == 0L) terrain + r.next(41) * 100 - 2_000 else null
            val viaduct = if (r.next(3) == 0L) terrain + r.next(101) * 100 - 1_000 else null
            val bottom = if (r.next(4) == 0L) null else terrain + r.next(161) * 100 - 2_000 + r.next(3) - 1
            val thickness = if (r.next(4) == 0L) null else r.next(41) * 100 - 500
            val desired = terrain + r.next(301) * 100 - 5_000 + r.next(3) - 1
            val top = if (bottom == null || thickness == null) null else bottom + thickness
            Map3DCameraGroundInput(mode, desired, terrain, water, viaduct, bottom, top)
        }
        Map3DCameraClipFocus.TUNNEL_PORTAL -> {
            val distance = r.next(111) * 500 - 5_000 + r.next(3) - 1
            val inside = r.next(5) == 0L
            val ahead = r.next(2) == 0L
            val track = r.next(200) * 1_000
            val ridge = if (r.next(3) == 0L) null else track + (r.next(4) - 1) * r.next(100_000)
            Map3DCameraTunnelInput(distance, inside, ahead, track, ridge, basePitchDecideg = r.next(1_101) - 100)
        }
        Map3DCameraClipFocus.BOOM_PULLBACK -> {
            val desired = if (r.next(8) == 0L) r.next(9_000) else 18_000 + r.next(102_000)
            val obstacle = when (r.next(6)) {
                0L -> null
                1L -> desired + 1_500 + r.next(5) - 2
                2L -> 7_500 + r.next(5) - 2
                else -> r.next(130_000) - 5_000
            }
            Map3DCameraBoomInput(desired, obstacle, basePitchDecideg = r.next(1_101) - 100)
        }
        Map3DCameraClipFocus.DAMPING -> {
            val mode = r.mode()
            val dt = r.next(131) - 10
            val reach = listOf(5L, 2_000L, 600_000L, 5_500_000L)[r.next(4).toInt()]
            val focusAt = List(3) { r.next(2_000_000_001) - 1_000_000_000 }
            val target = focusAt.map { it + r.next(2 * reach + 1) - reach }
            val yaw = r.next(9_001) - 2_700
            val targetYaw = if (r.next(4) == 0L) yaw + r.next(41) - 20 else r.next(9_001) - 2_700
            Map3DCameraDampingInput(mode, dt, focusAt[0], focusAt[1], focusAt[2], yaw, target[0], target[1], target[2], targetYaw)
        }
    }

    @Test
    fun answersAHundredThousandRandomQuestionsAsSwiftDoes() {
        for (focus in Map3DCameraClipFocus.entries) {
            val random = Random(2046uL)
            val lines = buildString {
                repeat(25_000) { append(Engine.line(Map3DCameraClipCase("Q$it", "", question(focus, random), ""))).append('\n') }
            }
            assertEquals(focus.rawValue, swiftAnswers[focus], fnv(lines))
        }
    }

    @Test
    fun bothFilesArePlainIntegerKotlin() {
        for (name in kotlinFiles) {
            val code = StringsAndWiringTestSources.source(name).replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("\"[^\"]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("kotlin.math.", "io.github.a91453.railwaygame.Map3DCamera")
            assertTrue("$name imports $imports", imports.all { name -> allowed.any(name::startsWith) })
            assertFalse("$name has a floating-point number", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }
}
