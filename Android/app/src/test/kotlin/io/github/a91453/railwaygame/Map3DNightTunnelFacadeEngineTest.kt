package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DNightTunnelFacadeError as Failure
import io.github.a91453.railwaygame.Map3DNightTunnelFacadeRegistry as Registry
import io.github.a91453.railwaygame.Map3DNightTunnelFacadeTier.DAY
import io.github.a91453.railwaygame.Map3DNightTunnelFacadeTier.DUSK
import io.github.a91453.railwaygame.Map3DNightTunnelFacadeTier.NIGHT
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DNightTunnelFacadeEngine as Engine

/**
 * Decision 2040: the Android copy of iOS's decision 1508. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/Map3DNightTunnelFacadeTests.swift`)
 * with the same numbers, then Android's: the Swift files read as text and held
 * to the Kotlin tables, checksums of what the Swift engine answers to thousands
 * of random questions, every boundary, and a frame that makes no garbage.
 */
class Map3DNightTunnelFacadeEngineTest {
    private fun expectError(expected: Failure, body: () -> Unit) {
        val refused = try {
            body()
            null
        } catch (e: Map3DNightTunnelFacadeException) {
            e.error
        }
        assertEquals(expected, refused)
    }

    private fun path(length: Int, vararg tunnels: Pair<Int, Int>) =
        Map3DNightTunnelFacadeTrackPath(length, tunnels.map { Map3DNightTunnelFacadeTunnelInterval(it.first, it.second) })

    /** The Swift tests' generator. */
    private class Random(private var state: ULong) {
        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }
    }

    private fun footprints(count: Int, region: Map3DNightTunnelFacadeRegion? = null): List<Map3DNightTunnelFacadeFootprint> {
        val random = Random(1508uL)
        return List(count) {
            Map3DNightTunnelFacadeFootprint(
                region = region ?: Map3DNightTunnelFacadeRegion.fromIndex(random.next(4))!!,
                centreXMillimetres = random.next(4_000_000) - 2_000_000,
                centreZMillimetres = random.next(4_000_000) - 2_000_000,
                floors = 1 + random.next(60),
                widthMillimetres = 6_000 + random.next(40_000),
                depthMillimetres = 6_000 + random.next(40_000),
            )
        }
    }

    // iOS's cases: registry

    @Test
    fun registryIsComplete() {
        assertEquals(1508, Registry.DECISION)
        assertEquals(Map3DNightTunnelFacadeTier.entries.toList(), Registry.TIER_PROFILES.map { it.tier })
        assertEquals(listOf(0, 200, 700), Registry.TIER_PROFILES.map { it.lowerPermille })
        assertEquals(listOf(200, 700, 1001), Registry.TIER_PROFILES.map { it.upperExclusivePermille })
        assertEquals(Map3DNightTunnelFacadeSlot.entries.toList(), Registry.SLOT_SPECS.map { it.slot })
        assertEquals(Map3DNightTunnelFacadeRegion.entries.toList(), Registry.REGION_SPECS.map { it.region })
        assertEquals(12, Registry.SCENARIOS.size)
        assertEquals(12, Registry.SCENARIOS.map { it.id }.toSet().size)
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Registry.STANDARD_CASES.map { it.id })
        assertEquals(
            "every scenario has a case, every case a scenario",
            Registry.SCENARIOS.map { it.id }.toSet(), Registry.STANDARD_CASES.map { it.scenarioID }.toSet(),
        )
        assertEquals(Map3DNightTunnelFacadeCaseKind.entries.toSet(), Registry.STANDARD_CASES.map { it.kind }.toSet())
        assertEquals(Map3DNightTunnelFacadeFocus.entries.toSet(), Registry.SCENARIOS.map { it.focus }.toSet())
        assertEquals(1000, Registry.CAR_BACK_WEIGHT_PERMILLE + Registry.CAR_MID_WEIGHT_PERMILLE + Registry.CAR_FRONT_WEIGHT_PERMILLE)
        assertEquals(2 * Registry.PORTAL_RAMP_HALF_SPAN_MILLIMETRES, Registry.PORTAL_RAMP_SPAN_MILLIMETRES)
        assertTrue(Registry.PORTAL_SEARCH_RADIUS_MILLIMETRES >= Registry.PORTAL_RAMP_HALF_SPAN_MILLIMETRES)

        val keys = Registry.BASIS_ENTRIES.map { it.key }
        assertEquals(keys.size, keys.toSet().size)
        assertEquals(17, Registry.pendingKeys.size)
        for (key in listOf("tunnel.hermite", "facade.fnv1a64", "tier.hysteresisRule", "tunnel.composition")) {
            assertEquals(key, Map3DNightTunnelFacadeBasis.EXACT_MATH, Registry.BASIS_ENTRIES.first { it.key == key }.basis)
        }
        for (key in listOf("tier.thresholds", "tier.hysteresis", "tier.night.litShares", "facade.regionWeights", "budget.degradeFloors")) {
            assertTrue(key, key in Registry.pendingKeys)
        }
    }

    @Test
    fun tierProfilesFollowDecision721AndOrder() {
        val night = Registry.profile(NIGHT)
        assertEquals("decision 721's dim 0.42", 420, night.cityAmbientDimPermille)
        assertEquals("decision 721's trackLit 0.30", 300, night.ballastLitPermille)
        assertEquals("decision 721's platform pool 0.6", 600, night.platformPoolPermille)
        val profiles = Map3DNightTunnelFacadeTier.entries.map(Registry::profile)
        val rising = listOf<(Map3DNightTunnelFacadeTierProfile) -> Int>(
            { it.residentialLitSharePermille }, { it.trainSaloonLightPermille }, { it.headlampPermille },
            { it.taillampPermille }, { it.platformPoolPermille }, { it.ballastLitPermille },
        )
        for (value in rising) assertEquals("never darker towards night", profiles.map(value).sorted(), profiles.map(value))
        assertEquals(profiles.map { it.cityAmbientDimPermille }.sortedDescending(), profiles.map { it.cityAmbientDimPermille })
        assertFalse(Registry.profile(DAY).headlampOn)
        assertFalse(Registry.profile(DAY).taillampOn)
        assertTrue(Registry.profile(DUSK).headlampOn)
        assertTrue(Registry.profile(NIGHT).taillampOn)
        for (value in rising + listOf({ it.cityAmbientDimPermille }, { it.commercialLitSharePermille })) {
            for (profile in profiles) assertTrue(value(profile) in 0..1000)
        }
    }

    // iOS's cases: tiers

    @Test
    fun tierBoundaries() {
        for ((ambient, tier) in listOf(0 to DAY, 199 to DAY, 200 to DUSK, 699 to DUSK, 700 to NIGHT, 1000 to NIGHT)) {
            assertEquals("$ambient", tier, Engine.tier(ambient, null))
            assertEquals("$ambient", tier, Engine.rawTier(ambient))
        }
        expectError(Failure.AMBIENT_OUT_OF_RANGE) { Engine.tier(-1, null) }
        expectError(Failure.AMBIENT_OUT_OF_RANGE) { Engine.tier(1001, NIGHT) }
    }

    @Test
    fun hysteresisStopsFlickerAtDusk() {
        assertEquals(25, Registry.HYSTERESIS_PERMILLE)
        // Wandering round 200 once dusk has come: no flicker back to day.
        val tiers = Engine.tiers(listOf(190, 200) + List(20) { listOf(199, 201, 198, 200, 176) }.flatten())
        assertEquals(DAY, tiers.first())
        assertEquals(setOf(DUSK), tiers.drop(1).toSet())
        // Down at 175 it holds, at 174 it falls.
        assertEquals(DUSK, Engine.tier(175, DUSK))
        assertEquals(DAY, Engine.tier(174, DUSK))
        assertEquals(NIGHT, Engine.tier(675, NIGHT))
        assertEquals(DUSK, Engine.tier(674, NIGHT))
        // Rising is immediate, even two tiers.
        assertEquals(NIGHT, Engine.tier(700, DAY))
        assertEquals(DAY, Engine.tier(150, NIGHT))
        val swept = Engine.tiers((0..1000).toList() + (0..1000).reversed())
        assertEquals(4, swept.zipWithNext().count { it.first != it.second })
    }

    // iOS's cases: tunnel curve

    @Test
    fun hermitePortalIsExactAndSymmetric() {
        assertEquals(0, Engine.hermitePermille(-6_000))
        assertEquals(500, Engine.hermitePermille(0))
        assertEquals(1000, Engine.hermitePermille(6_000))
        assertEquals(0, Engine.hermitePermille(-1_000_000))
        assertEquals(1000, Engine.hermitePermille(1_000_000))
        assertEquals(0, Engine.hermitePermille(Int.MIN_VALUE))
        assertEquals(1000, Engine.hermitePermille(Int.MAX_VALUE))
        var previous = -1
        for (depth in -6_000..6_000) {
            val value = Engine.hermitePermille(depth)
            assertEquals("$depth", 1000, value + Engine.hermitePermille(-depth))
            assertTrue(value >= previous)
            previous = value
            // Within 1‰ of decision 1096's floating-point smoothstep.
            val t = (depth + 6_000) / 12_000.0
            assertTrue(abs(value - 1000 * t * t * (3 - 2 * t)) <= 0.5 + 1e-9)
        }
    }

    @Test
    fun pointImmersionMirrorsEntryAndExit() {
        val p = path(100_000, 40_000 to 90_000)
        for (offset in 0..8_000 step 250) {
            val entryOutside = Engine.pointImmersion(40_000 - offset, p)
            assertEquals("$offset", entryOutside, Engine.pointImmersion(90_000 + offset, p))
            assertEquals(1000, entryOutside + Engine.pointImmersion(40_000 + offset, p))
        }
        assertEquals(1000, Engine.pointImmersion(65_000, p))
        assertEquals(0, Engine.pointImmersion(10_000, p))
        // A tunnel from the path's start has no portal there.
        val fromStart = path(50_000, 0 to 30_000)
        assertEquals(1000, Engine.pointImmersion(0, fromStart))
        assertEquals(500, Engine.pointImmersion(30_000, fromStart))
        expectError(Failure.POSITION_OUT_OF_RANGE) { Engine.pointImmersion(-1, p) }
        expectError(Failure.POSITION_OUT_OF_RANGE) { Engine.pointImmersion(100_001, p) }
    }

    @Test
    fun carsLightOneAfterAnotherWithoutJumps() {
        val p = path(2_500_000, 1_000_000 to 1_900_000)
        fun immersion(head: Int, cars: Int) = Engine.trainLight(0, null, p, head, cars, 20_000, 500).carImmersionPermille
        for (cars in 3..12) {
            val length = cars * 20_500
            for ((portal, entering) in listOf(1_000_000 to true, 1_900_000 to false)) {
                var previous: List<Int>? = null
                for (head in portal - 10_000..portal + length + 10_000 step 100) {
                    val now = immersion(head, cars)
                    for ((front, behind) in now.zipWithNext()) {
                        assertTrue("the leading car changes first", if (entering) front >= behind else front <= behind)
                    }
                    previous?.let { before ->
                        for ((a, b) in now.zip(before)) {
                            assertTrue("no single-step jump", (if (entering) a - b else b - a) in 0..13)
                        }
                    }
                    previous = now
                }
                assertEquals(List(cars) { if (entering) 1000 else 0 }, previous)
            }
        }
    }

    @Test
    fun windowAndLampComposition() {
        assertEquals(940, Engine.effectiveTrainWindowPermille(0, 1000))
        assertEquals(620, Engine.effectiveTrainWindowPermille(620, 500))
        assertEquals(658, Engine.effectiveTrainWindowPermille(620, 700))
        assertEquals("49‰ of tunnel light is under the threshold", 0, Engine.lampPermille(0, 53))
        assertEquals(50, Engine.lampPermille(0, 54))
        assertEquals(940, Engine.lampPermille(800, 1000))
        val p = path(600_000, 100_000 to 500_000)
        val inside = Engine.trainLight(50, null, p, 300_000, 4, 20_000, 500)
        assertEquals(listOf(940, 940, 940, 940), inside.windowPermille)
        assertEquals(940, inside.headlampPermille)
        assertEquals(940, inside.taillampPermille)
        val outside = Engine.trainLight(50, null, p, 80_000, 2, 20_000, 500)
        assertEquals(listOf(0, 0), outside.windowPermille)
        assertEquals(0, outside.headlampPermille)
    }

    // iOS's cases: facade

    @Test
    fun fnv1aKnownVectors() {
        assertEquals(0xcbf2_9ce4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, Engine.fnv1a64("a"))
        assertEquals(0x8594_4171_f739_67e8uL, Engine.fnv1a64("foobar"))
    }

    @Test
    fun facadeIsStableWhateverTheBuildOrder() {
        val buildings = footprints(300)
        val forward = buildings.map(Engine::selectFacade)
        assertEquals(forward, buildings.reversed().map(Engine::selectFacade).reversed())
        val shuffled = buildings.indices.sortedBy { Engine.fnv1a64("order|$it") }.associateWith { Engine.selectFacade(buildings[it]) }
        assertEquals(forward, buildings.indices.map { shuffled[it] })
        // A centre moved within the snapping grid keeps its facade.
        for (building in buildings.take(50)) {
            val snapped = Engine.quantize(building.centreXMillimetres)
            val moved = building.copy(centreXMillimetres = snapped + if (building.centreXMillimetres >= snapped) 249 else -250)
            assertEquals(Engine.selectFacade(building), Engine.selectFacade(moved))
        }
        // Different places, different hashes.
        assertTrue(forward.map { it.hash }.toSet().size > 295)
        assertTrue(forward.map { it.slot }.toSet().size > 4)
    }

    @Test
    fun quantizeRoundsHalfUpOnBothSides() {
        assertEquals(0, Engine.quantize(249))
        assertEquals(500, Engine.quantize(250))
        assertEquals(0, Engine.quantize(-250))
        assertEquals(-500, Engine.quantize(-251))
        assertEquals(-79_000, Engine.quantize(-78_901))
        assertEquals(-1L, Engine.floorDivide(-1, 500))
        assertEquals(-1L, Engine.floorDivide(-500, 500))
    }

    @Test
    fun fourRegionsPickOnlyLegalFacades() {
        for (spec in Registry.REGION_SPECS) {
            assertEquals(Map3DNightTunnelFacadeSlot.entries.size, spec.weightsPermille.size)
            assertEquals("${spec.region}", 1000, spec.weightsPermille.sum())
            assertTrue(spec.weightsPermille.all { it >= 0 })
            for (floors in Registry.FLOORS_RANGE) {
                assertTrue(
                    "${spec.region} at $floors floors",
                    Registry.SLOT_SPECS.any { spec.weight(it.slot) > 0 && floors in it.minFloors..it.maxFloors },
                )
            }
            val seen = mutableSetOf<Map3DNightTunnelFacadeSlot>()
            for (building in footprints(400, spec.region)) {
                val s = Engine.selectFacade(building)
                val slot = Registry.slotSpec(s.slot)
                seen += s.slot
                assertTrue(spec.weight(s.slot) > 0)
                assertTrue(building.floors in slot.minFloors..slot.maxFloors)
                assertTrue(s.storeyMillimetres in 2_700..4_200)
                assertEquals(s.storeyMillimetres * building.floors, s.heightMillimetres)
                assertTrue(s.bayPitchMillimetres in slot.minBayPitchMillimetres..slot.maxBayPitchMillimetres)
                assertEquals(0, (s.bayPitchMillimetres - slot.minBayPitchMillimetres) % Registry.BAY_PITCH_STEP_MILLIMETRES)
                assertTrue(s.sideBayMultiplierPermille in Registry.SIDE_BAY_MULTIPLIERS_PERMILLE)
                if (s.aspectPermille >= Registry.NARROW_SHARE_PERMILLE) assertEquals(1000, s.sideBayMultiplierPermille)
                assertTrue(s.baseColorIndex in 0 until Registry.PALETTE_COUNT)
            }
            assertEquals(spec.region == Map3DNightTunnelFacadeRegion.HONG_KONG, Map3DNightTunnelFacadeSlot.HONG_KONG in seen)
            assertTrue("${spec.region}", seen.size >= 4)
        }
    }

    @Test
    fun litWindowsGrowAsASuperset() {
        val seed = 2_845_077_154u
        assertEquals(0, Engine.litWindowCount(seed, 500, 0))
        assertEquals(500, Engine.litWindowCount(seed, 500, 1000))
        var previous = 0
        for (share in 0..1000 step 20) {
            val count = Engine.litWindowCount(seed, 500, share)
            assertTrue(count >= previous)
            previous = count
        }
        val night = Engine.litWindowCount(seed, 1000, Registry.profile(NIGHT).residentialLitSharePermille)
        assertTrue("about the night share: $night", night in 560..720)
    }

    @Test
    fun tightBudgetDegradesToABoxProxy() {
        val s = Engine.selectFacade(
            Map3DNightTunnelFacadeFootprint(Map3DNightTunnelFacadeRegion.TAIWAN, 5_000, 5_000, 14, 20_000, 18_000),
        )
        val cost = Registry.slotSpec(s.slot)
        val roomy = Engine.budgetDecision(s, 100_000, 100)
        assertFalse(roomy.degradeToBoxProxy)
        assertEquals(cost.vertexCost, roomy.vertices)
        assertEquals(cost.drawCost, roomy.draws)
        val edgeVertices = Registry.DEGRADE_VERTEX_FLOOR + cost.vertexCost
        assertFalse(Engine.budgetDecision(s, edgeVertices, Registry.DEGRADE_DRAW_FLOOR + cost.drawCost).degradeToBoxProxy)
        for ((vertices, draws) in listOf(edgeVertices - 1 to 100, 100_000 to Registry.DEGRADE_DRAW_FLOOR)) {
            val tight = Engine.budgetDecision(s, vertices, draws)
            assertTrue(tight.degradeToBoxProxy)
            assertEquals(Registry.PROXY_VERTEX_COST, tight.vertices)
            assertEquals(Registry.PROXY_DRAW_COST, tight.draws)
            assertEquals(s.baseColorIndex, tight.baseColorIndex)
            assertEquals(s.topWindowBandPermille, tight.topWindowBandPermille)
            assertEquals("the proxy does not hash again", s, tight.selection)
        }
        for (slot in Registry.SLOT_SPECS) assertTrue(slot.vertexCost > Registry.PROXY_VERTEX_COST)
        expectError(Failure.BUDGET_NEGATIVE) { Engine.budgetDecision(s, -1, 10) }
        expectError(Failure.BUDGET_NEGATIVE) { Engine.budgetDecision(s, 10, -1) }
    }

    // iOS's cases: rejection

    @Test
    fun outOfRangeInputIsRefused() {
        fun select(x: Int = 0, floors: Int = 10, width: Int = 12_000) {
            Engine.selectFacade(Map3DNightTunnelFacadeFootprint(Map3DNightTunnelFacadeRegion.TAIWAN, x, 0, floors, width, 12_000))
        }
        expectError(Failure.FLOORS_OUT_OF_RANGE) { select(floors = -3) }
        expectError(Failure.FLOORS_OUT_OF_RANGE) { select(floors = 0) }
        expectError(Failure.FLOORS_OUT_OF_RANGE) { select(floors = 121) }
        expectError(Failure.COORDINATE_OUT_OF_RANGE) { select(x = -1_000_000_001) }
        expectError(Failure.COORDINATE_OUT_OF_RANGE) { select(x = Int.MIN_VALUE) }
        expectError(Failure.FOOTPRINT_OUT_OF_RANGE) { select(width = 1_999) }
        expectError(Failure.FOOTPRINT_OUT_OF_RANGE) { select(width = -12_000) }
        expectError(Failure.PATH_LENGTH_OUT_OF_RANGE) { path(0) }
        expectError(Failure.TUNNEL_INTERVAL_INVALID) { path(10_000, -5 to 100) }
        expectError(Failure.TUNNEL_INTERVAL_INVALID) { path(10_000, 100 to 5_000, 4_000 to 6_000) }
        expectError(Failure.TUNNEL_INTERVAL_INVALID) { path(10_000, 100 to 10_001) }
        val p = path(100_000, 40_000 to 90_000)
        expectError(Failure.POSITION_OUT_OF_RANGE) { Engine.trainLight(0, null, p, 30_000, 2, 20_000, 0) }
        expectError(Failure.CONSIST_INVALID) { Engine.trainLight(0, null, p, 90_000, 0, 20_000, 0) }
        expectError(Failure.CONSIST_INVALID) { Engine.trainLight(0, null, p, 90_000, 2, 20_000, -1) }
        fun evaluate(kind: Map3DNightTunnelFacadeCaseKind, vararg inputs: Int) =
            Engine.evaluate(Map3DNightTunnelFacadeCase("X", "X", kind, inputs.toList(), ""))
        assertEquals("error=caseInputMalformed", evaluate(Map3DNightTunnelFacadeCaseKind.TRAIN, 1, 2))
        assertEquals("error=regionUnknown", evaluate(Map3DNightTunnelFacadeCaseKind.FACADE, 4, 0, 0, 5, 9_000, 9_000))
        assertEquals("error=previousTierOutOfRange", evaluate(Map3DNightTunnelFacadeCaseKind.TIER, 500, 3))
    }

    // iOS's cases: standard cases

    @Test
    fun sixteenStandardCases() {
        for (case in Registry.STANDARD_CASES) assertEquals(case.id, case.expected, Engine.evaluate(case))
    }

    /** iOS's decision has the same table, character for character. */
    @Test
    fun decision1508TableMatchesTheRegistryVerbatim() {
        val text = StringsAndWiringTestSources.repositoryFile("docs/decisions/1508.md").readText()
        assertTrue(text.startsWith("### 1508. Map3D 城市與列車夜景 3 級分級光照"))
        val rows = text.lines().filter { it.startsWith("| C") }
            .map { line -> line.trim('|').split('|').map { it.trim().replace("`", "") } }
        assertEquals(Registry.STANDARD_CASES.map { listOf(it.id, it.scenarioID, it.kind.rawValue, it.expected) }, rows)
        for (key in Registry.pendingKeys) assertTrue(key, "| `$key` | gameDefault |" in text)
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. None of the two files has `//` in a string. */
    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val spec = swift("Map3DNightTunnelFacadeSpec.swift")
    private val engine = swift("Map3DNightTunnelFacadeEngine.swift")

    /** `duskFromPermille` is `DUSK_FROM_PERMILLE`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** The value as Swift would print it, whichever way it was written. */
    private fun swiftValue(literal: String): String {
        val text = literal.trim().replace(Regex("(?<=[0-9a-fA-F])_(?=[0-9a-fA-F])"), "")
        return if (text.startsWith("0x")) text.drop(2).toULong(16).toString() else text
    }

    private fun kotlinValue(field: java.lang.reflect.Field): String {
        field.isAccessible = true
        return when (val value = field.get(null)) {
            is Long -> value.toULong().toString()
            is String -> "\"$value\""
            is IntRange -> "${value.first}...${value.last}"
            else -> "$value"
        }
    }

    private val tableNames = listOf("tierProfiles", "slotSpecs", "regionSpecs", "scenarios", "standardCases", "basisEntries")

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val constants = Regex("""public static let (\w+)(?:: [\w\[\]]+)? = (.+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals("a declaration this test cannot read", Regex("""\bstatic let\b""").findAll(spec).count(), constants.size)
        assertEquals(40, constants.size)
        val fields = Registry::class.java.declaredFields.filter { !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }
            .associateBy { it.name }
        assertEquals("the same constants on both sides", constants.keys.map(::kotlinName).toSet(), fields.keys)
        for ((name, literal) in constants) {
            if (name in tableNames) continue
            assertEquals(name, swiftValue(literal), kotlinValue(fields.getValue(kotlinName(name))))
        }
    }

    private fun swiftRow(type: String, vararg fields: Pair<String, Any>): String =
        "Map3DNightTunnelFacade$type(" + fields.joinToString(", ") { (label, value) ->
            "$label: " + when (value) {
                is String -> "\"$value\""
                is Map3DNightTunnelFacadeTier -> ".${value.rawValue}"
                is Map3DNightTunnelFacadeSlot -> ".${value.rawValue}"
                is Map3DNightTunnelFacadeRegion -> ".${value.rawValue}"
                is Map3DNightTunnelFacadeFocus -> ".${value.rawValue}"
                is Map3DNightTunnelFacadeCaseKind -> ".${value.rawValue}"
                is Map3DNightTunnelFacadeBasis -> ".${value.rawValue}"
                else -> value.toString()
            }
        } + ")"

    /** Every row of every table, written out as Swift and compared with the file. */
    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val kotlin = mapOf(
            "tierProfiles" to Registry.TIER_PROFILES.map {
                swiftRow(
                    "TierProfile", "tier" to it.tier, "lowerPermille" to it.lowerPermille,
                    "upperExclusivePermille" to it.upperExclusivePermille, "cityAmbientDimPermille" to it.cityAmbientDimPermille,
                    "residentialLitSharePermille" to it.residentialLitSharePermille,
                    "commercialLitSharePermille" to it.commercialLitSharePermille,
                    "trainSaloonLightPermille" to it.trainSaloonLightPermille, "headlampPermille" to it.headlampPermille,
                    "taillampPermille" to it.taillampPermille, "platformPoolPermille" to it.platformPoolPermille,
                    "ballastLitPermille" to it.ballastLitPermille,
                )
            },
            "slotSpecs" to Registry.SLOT_SPECS.map {
                swiftRow(
                    "SlotSpec", "slot" to it.slot, "minFloors" to it.minFloors, "maxFloors" to it.maxFloors,
                    "baseStoreyMillimetres" to it.baseStoreyMillimetres, "minBayPitchMillimetres" to it.minBayPitchMillimetres,
                    "maxBayPitchMillimetres" to it.maxBayPitchMillimetres, "vertexCost" to it.vertexCost,
                    "drawCost" to it.drawCost, "topWindowBandPermille" to it.topWindowBandPermille,
                )
            },
            "regionSpecs" to Registry.REGION_SPECS.map {
                swiftRow(
                    "RegionSpec", "region" to it.region, "storeyOffsetMillimetres" to it.storeyOffsetMillimetres,
                    "weightsPermille" to it.weightsPermille,
                )
            },
            "scenarios" to Registry.SCENARIOS.map {
                swiftRow(
                    "Scenario", "id" to it.id, "region" to it.region, "focus" to it.focus,
                    "ambientLightsPermille" to it.ambientLightsPermille, "summary" to it.summary,
                )
            },
            "standardCases" to Registry.STANDARD_CASES.map {
                swiftRow(
                    "Case", "id" to it.id, "scenarioID" to it.scenarioID, "kind" to it.kind, "inputs" to it.inputs,
                    "expected" to it.expected,
                )
            },
            "basisEntries" to Registry.BASIS_ENTRIES.map {
                swiftRow("BasisEntry", "key" to it.key, "basis" to it.basis, "value" to it.value)
            },
        )
        assertEquals(tableNames.toSet(), kotlin.keys)
        for ((name, rows) in kotlin) {
            val table = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)
            assertNotNull(name, table)
            val swiftRows = table!!.groupValues[1].lines().map { it.trim().removeSuffix(",") }.filter { it.isNotEmpty() }
            assertEquals(name, swiftRows.joinToString("\n"), rows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = mapOf(
            "Basis" to Map3DNightTunnelFacadeBasis.entries.map { it.rawValue },
            "Tier" to Map3DNightTunnelFacadeTier.entries.map { it.rawValue },
            "Region" to Map3DNightTunnelFacadeRegion.entries.map { it.rawValue },
            "Slot" to Map3DNightTunnelFacadeSlot.entries.map { it.rawValue },
            "Focus" to Map3DNightTunnelFacadeFocus.entries.map { it.rawValue },
            "CaseKind" to Map3DNightTunnelFacadeCaseKind.entries.map { it.rawValue },
            "Error" to Failure.entries.map { it.rawValue },
        )
        val declared = Regex("""public enum Map3DNightTunnelFacade(\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec + engine).associate { found ->
                found.groupValues[1] to Regex("""(?m)^ {4}case (.+)$""").findAll(found.groupValues[2]).map { it.groupValues[1].trim() }.toList()
            }
        assertEquals(declared, kotlin)
        val constantNames = listOf(Map3DNightTunnelFacadeBasis.entries, Map3DNightTunnelFacadeTier.entries,
            Map3DNightTunnelFacadeRegion.entries, Map3DNightTunnelFacadeSlot.entries, Map3DNightTunnelFacadeFocus.entries,
            Map3DNightTunnelFacadeCaseKind.entries, Failure.entries).flatten().map { it.name }
        assertEquals(kotlin.values.flatten().map(::kotlinName), constantNames)
        for (i in -2..4) {
            assertEquals(Map3DNightTunnelFacadeTier.entries.firstOrNull { it.index == i }, Map3DNightTunnelFacadeTier.fromIndex(i))
            assertEquals(Map3DNightTunnelFacadeRegion.entries.firstOrNull { it.index == i }, Map3DNightTunnelFacadeRegion.fromIndex(i))
        }
    }

    /**
     * The formulas are in the Swift engine's code, which no table shows. Its
     * code without comments and white space has this FNV-1a: when it does not,
     * iOS's engine has changed. Carry the change over to
     * Map3DNightTunnelFacadeEngine.kt, work out [swiftAnswers] again (decision
     * 2040 §4) and only then write the new number here.
     */
    @Test
    fun theSwiftEngineIsTheOneThisWasPortedFrom() {
        assertEquals(
            "iOS's Map3DNightTunnelFacadeEngine.swift changed: port it, then update this lock (decision 2040 §4)",
            "18721193e9ae3597", Engine.fnv1a64(engine.replace(Regex("\\s+"), "")).toString(16),
        )
    }

    /**
     * What the Swift engine answered: the FNV-1a of 5,000 canonical lines of each
     * kind, from [randomInputs] with the generator started at 2040, out-of-range
     * ones among them. Worked out by running the Swift files, not by this code.
     */
    private val swiftAnswers = mapOf(
        Map3DNightTunnelFacadeCaseKind.TIER to "f3648e17edab6e00",
        Map3DNightTunnelFacadeCaseKind.TIER_SEQUENCE to "97a37e293d36f34b",
        Map3DNightTunnelFacadeCaseKind.POINT to "dbf7acc167f6a408",
        Map3DNightTunnelFacadeCaseKind.TRAIN to "154e85357af9fb8d",
        Map3DNightTunnelFacadeCaseKind.FACADE to "47eb5266f8bbbc4f",
        Map3DNightTunnelFacadeCaseKind.BUDGET to "500936fcad779667",
    )

    private fun Random.inputs(kind: Map3DNightTunnelFacadeCaseKind): List<Int> = when (kind) {
        Map3DNightTunnelFacadeCaseKind.TIER -> listOf(next(1_003) - 1, next(5) - 1)
        Map3DNightTunnelFacadeCaseKind.TIER_SEQUENCE -> List(40) { (if (next(2) == 0) 150 else 650) + next(100) }
        Map3DNightTunnelFacadeCaseKind.POINT -> {
            val length = 100_000 + next(100_000)
            val start = next(60_000)
            val end = start + next(40_001)
            listOf(length, start, end) + List(8) { i -> maxOf((if (i % 2 == 0) start else end) + next(20_001) - 10_000, 0) }
        }
        Map3DNightTunnelFacadeCaseKind.TRAIN -> {
            val length = 200_000 + next(200_000)
            val start = next(100_000)
            val end = start + 1 + next(100_000)
            listOf(next(1_001), next(4) - 1, length, start, end, 20_000 + next(200_000), 1 + next(9), 10_000 + next(15_001), next(1_001))
        }
        Map3DNightTunnelFacadeCaseKind.FACADE, Map3DNightTunnelFacadeCaseKind.BUDGET -> {
            val building = listOf(
                if (next(50) == 0) 4 else next(4), next(4_000_001) - 2_000_000, next(4_000_001) - 2_000_000,
                next(123), 1_900 + next(40_000), 1_900 + next(40_000),
            )
            if (kind == Map3DNightTunnelFacadeCaseKind.FACADE) building else building + listOf(4_050 + next(300), 6 + next(8))
        }
    }

    @Test
    fun answersThirtyThousandRandomQuestionsAsSwiftDoes() {
        for (kind in Map3DNightTunnelFacadeCaseKind.entries) {
            val random = Random(2040uL)
            val lines = buildString {
                repeat(5_000) {
                    append(Engine.evaluate(Map3DNightTunnelFacadeCase("", "", kind, random.inputs(kind), ""))).append('\n')
                }
            }
            assertEquals(kind.rawValue, swiftAnswers[kind], Engine.fnv1a64(lines).toString(16))
        }
    }

    /** Four tunnels with gaps down to a millimetre: which portal is the nearest is a choice. */
    @Test
    fun severalTunnelsInARowAnswerAsSwiftDoes() {
        val random = Random(2040uL)
        val lines = buildString {
            repeat(5_000) {
                var end = 0
                val tunnels = Array(4) { i ->
                    val start = end + (if (i == 0) 0 else 1) + random.next(12_000)
                    end = start + 1 + random.next(12_000)
                    start to end
                }
                val p = path(end + random.next(3) * 5_000, *tunnels)
                repeat(8) { append(Engine.pointImmersion(random.next(p.lengthMillimetres + 1), p)).append(' ') }
            }
        }
        assertEquals("3de0745e26f83da1", Engine.fnv1a64(lines).toString(16))
    }

    // Android: across a day, and at every edge

    /** Every share after every tier, against the bands written out by hand. */
    @Test
    fun everyShareAfterEveryTierIsInItsBand() {
        for (ambient in 0..1000) {
            for ((previous, duskFrom, nightFrom) in listOf(
                Triple(null, 200, 700), Triple(DAY, 200, 700), Triple(DUSK, 175, 700), Triple(NIGHT, 175, 675),
            )) {
                val expected = if (ambient >= nightFrom) NIGHT else if (ambient >= duskFrom) DUSK else DAY
                assertEquals("$ambient after $previous", expected, Engine.tier(ambient, previous))
            }
        }
    }

    /**
     * Two days of minutes, the lights coming on over 17:00–20:00 and going out
     * over 05:00–08:00 (times of this test's own) and trembling by 20‰: four
     * changes a day, none of them back.
     */
    @Test
    fun twoDaysOfTremblingLightsChangeTierFourTimesADay() {
        val ambients = (0 until 2 * 1_440).map { minute ->
            val time = minute % 1_440
            val steady = when (time) {
                in 300 until 480 -> 1000 - (time - 300) * 1000 / 180
                in 480 until 1_020 -> 0
                in 1_020 until 1_200 -> (time - 1_020) * 1000 / 180
                else -> 1000
            }
            (steady + if (minute % 2 == 0) 10 else -10).coerceIn(0, 1000)
        }
        val changes = Engine.tiers(ambients).zipWithNext().filter { it.first != it.second }
        val day = listOf(NIGHT to DUSK, DUSK to DAY, DAY to DUSK, DUSK to NIGHT)
        assertEquals(day + day, changes)
        // Without the hysteresis the same lights flicker.
        assertTrue(ambients.map(Engine::rawTier).zipWithNext().count { it.first != it.second } > 8)
    }

    /** The first and last value each limit lets through, and the ones beside them. */
    @Test
    fun everyLimitHoldsAtItsEdge() {
        fun select(x: Int = 0, z: Int = 0, floors: Int = 10, width: Int = 12_000, depth: Int = 12_000) =
            Engine.selectFacade(Map3DNightTunnelFacadeFootprint(Map3DNightTunnelFacadeRegion.HONG_KONG, x, z, floors, width, depth))
        for (edge in listOf(-1_000_000_000, 1_000_000_000)) {
            assertEquals(edge, select(x = edge).quantizedXMillimetres)
            assertEquals(edge, select(z = edge).quantizedZMillimetres)
        }
        expectError(Failure.COORDINATE_OUT_OF_RANGE) { select(x = 1_000_000_001) }
        expectError(Failure.COORDINATE_OUT_OF_RANGE) { select(z = 1_000_000_001) }
        expectError(Failure.COORDINATE_OUT_OF_RANGE) { select(z = -1_000_000_001) }
        select(floors = 1)
        select(floors = 120)
        assertEquals(6, select(width = 2_000, depth = 300_000).aspectPermille)
        assertEquals("a wall's side does not matter", select(width = 9_000, depth = 20_000), select(width = 20_000, depth = 9_000))
        expectError(Failure.FOOTPRINT_OUT_OF_RANGE) { select(depth = 1_999) }
        expectError(Failure.FOOTPRINT_OUT_OF_RANGE) { select(width = 300_001) }
        expectError(Failure.FOOTPRINT_OUT_OF_RANGE) { select(depth = 300_001) }

        val longest = path(1_000_000_000, 999_000_000 to 1_000_000_000)
        expectError(Failure.PATH_LENGTH_OUT_OF_RANGE) { path(1_000_000_001) }
        expectError(Failure.TUNNEL_INTERVAL_INVALID) { path(10_000, 500 to 500) }
        expectError(Failure.TUNNEL_INTERVAL_INVALID) { path(10_000, 100 to 500, 500 to 600) }
        assertEquals("a tunnel to the path's end has no portal there", listOf(Map3DNightTunnelFacadePortal(999_000_000, true)), longest.portals)
        // A tunnel is `[start, end)`, so the path's very last point is outside it, on iOS too.
        assertEquals(listOf(1000, 0), listOf(999_999_999, 1_000_000_000).map { Engine.pointImmersion(it, longest) })
        // The search stops a millimetre past 8 m, where the ramp is flat already.
        val p = path(100_000, 40_000 to 90_000)
        assertEquals(listOf(0, 0, 500, 1000, 1000), listOf(31_999, 32_000, 40_000, 48_000, 48_001).map { Engine.pointImmersion(it, p) })
        assertFalse(p.isTunnel(39_999))
        assertTrue(p.isTunnel(40_000))
        assertTrue(p.isTunnel(89_999))
        assertFalse(p.isTunnel(90_000))
        assertEquals(p, path(100_000, 40_000 to 90_000))
        assertFalse(p == path(100_000, 40_000 to 90_001))

        fun light(head: Int, cars: Int, length: Int, gap: Int) = Engine.trainLight(1000, null, longest, head, cars, length, gap)
        assertEquals(32, light(32 * 42_000 - 2_000, 32, 40_000, 2_000).windowPermille.size)
        light(1_000, 1, 1_000, 0)
        light(1_000_000_000, 1, 1_000, 0)
        expectError(Failure.POSITION_OUT_OF_RANGE) { light(32 * 42_000 - 2_001, 32, 40_000, 2_000) }
        expectError(Failure.POSITION_OUT_OF_RANGE) { light(1_000_000_001, 1, 1_000, 0) }
        expectError(Failure.POSITION_OUT_OF_RANGE) { light(Int.MIN_VALUE, 32, 40_000, 2_000) }
        expectError(Failure.CONSIST_INVALID) { light(900_000_000, 33, 20_000, 0) }
        expectError(Failure.CONSIST_INVALID) { light(900_000_000, 1, 999, 0) }
        expectError(Failure.CONSIST_INVALID) { light(900_000_000, 1, 40_001, 0) }
        expectError(Failure.CONSIST_INVALID) { light(900_000_000, 1, 20_000, 2_001) }
    }

    @Test
    fun aPathKeepsItsTunnelsWhenTheListItCameFromChanges() {
        val tunnels = mutableListOf(Map3DNightTunnelFacadeTunnelInterval(40_000, 90_000))
        val p = Map3DNightTunnelFacadeTrackPath(100_000, tunnels)
        tunnels.clear()
        assertTrue(p.isTunnel(65_000))
        assertEquals(1, p.tunnels.size)
    }

    // Android: what a frame asks for makes no garbage

    /** The hash worked out piece by piece is the hash of the text. */
    @Test
    fun hashesWithoutTheTextAreTheHashesOfTheText() {
        for (region in Map3DNightTunnelFacadeRegion.entries) {
            for (x in listOf(0, 9, -9, 10, -10, 500, -79_000, 1_000_000_000, -1_000_000_000, Int.MAX_VALUE, Int.MIN_VALUE)) {
                assertEquals(
                    Engine.fnv1a64(Engine.hashKey(region, x, -x, 12, 666)), Engine.footprintHash(region, x, -x, 12, 666),
                )
            }
        }
        for (seed in listOf(0u, 7u, 2_845_077_154u, UInt.MAX_VALUE)) {
            val byText = (0 until 1_200).count { Engine.fnv1a64("lit|$seed|$it") % 1000uL < 380uL }
            assertEquals(byText, Engine.litWindowCount(seed, 1_200, 380))
        }
        assertEquals(0, Engine.litWindowCount(7u, 0, 1000))
        assertEquals(0, Engine.litWindowCount(7u, -1, 1000))
        assertEquals(0, Engine.litWindowCount(7u, 100, -1))
    }

    @Test
    fun aKeptBufferGivesTheSameTrainAndIsLeftAloneWhenRefused() {
        val p = path(600_000, 100_000 to 300_000)
        val out = Map3DNightTunnelFacadeTrainLightBuffer()
        assertNull(Engine.trainLightInto(900, null, p, 500_000, 8, 20_000, 500, out))
        assertNull(Engine.trainLightInto(420, DUSK, p, 310_000, 4, 18_000, 600, out))
        val fresh = Engine.trainLight(420, DUSK, p, 310_000, 4, 18_000, 600)
        fun kept() = Map3DNightTunnelFacadeTrainLight(
            out.tier, out.carImmersionPermille.take(out.cars), out.windowPermille.take(out.cars), out.headlampPermille, out.taillampPermille,
        )
        assertEquals(fresh, kept())
        assertEquals(Failure.AMBIENT_OUT_OF_RANGE, Engine.trainLightInto(1001, null, p, 310_000, 4, 18_000, 600, out))
        assertEquals(Failure.CONSIST_INVALID, Engine.trainLightInto(0, null, p, 310_000, 0, 18_000, 600, out))
        // A millimetre off either end, and where a 32-bit sum would wrap: told, not thrown.
        for (head in listOf(4 * 18_600 - 601, 600_001, Int.MIN_VALUE, Int.MAX_VALUE)) {
            assertEquals("$head", Failure.POSITION_OUT_OF_RANGE, Engine.trainLightInto(0, null, p, head, 4, 18_000, 600, out))
        }
        assertEquals("a refused train leaves the last one", fresh, kept())
    }

    @Test
    fun aFrameOfTrainsAllocatesNothing() {
        // android.jar has no java.lang.management, which the test's JVM does.
        val threads = Class.forName("java.lang.management.ManagementFactory").getMethod("getThreadMXBean").invoke(null)
        val allocatedBytes = Class.forName("com.sun.management.ThreadMXBean").getMethod("getThreadAllocatedBytes", Long::class.java)
        @Suppress("DEPRECATION")
        val me = Thread.currentThread().id
        fun allocated() = allocatedBytes.invoke(threads, me) as Long

        val p = path(2_000_000, 0 to 200_000, 500_000 to 900_000, 905_000 to 1_500_000)
        val out = Map3DNightTunnelFacadeTrainLightBuffer()
        var tier: Map3DNightTunnelFacadeTier? = null
        var sum = 0L
        fun frames(count: Int) {
            for (frame in 0 until count) {
                Engine.trainLightInto(frame % 1_001, tier, p, 400_000 + frame * 37 % 1_600_000, 12, 20_000, 500, out)
                tier = out.tier
                sum += out.windowPermille[0] + out.headlampPermille + Engine.litWindowCount(frame.toUInt(), 10, 640)
            }
        }
        frames(100)
        allocated()
        val before = allocated()
        frames(20_000)
        val used = allocated() - before
        assertTrue(sum > 0)
        // Reading the counter makes a few objects of its own; one object a frame would be 320,000 bytes.
        assertTrue("$used bytes in 20,000 frames", used < 20_000)
    }

    @Test
    fun bothFilesArePlainIntegerKotlin() {
        for (name in listOf("Map3DNightTunnelFacadeSpec.kt", "Map3DNightTunnelFacadeEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name).replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it.startsWith("kotlin.math.") })
            assertFalse("$name has a floating-point number", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code.replace(Regex("\"[^\"]*\"|0x[0-9a-f_]+"), "")))
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }
}
