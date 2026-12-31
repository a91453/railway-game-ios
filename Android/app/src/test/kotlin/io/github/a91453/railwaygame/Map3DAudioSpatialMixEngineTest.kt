package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DAcousticEnvironment.INSIDE_TUNNEL
import io.github.a91453.railwaygame.Map3DAcousticEnvironment.OPEN_AIR
import io.github.a91453.railwaygame.Map3DAcousticEnvironment.STEEL_BRIDGE
import io.github.a91453.railwaygame.Map3DAcousticEnvironment.UNDERGROUND_STATION
import io.github.a91453.railwaygame.Map3DAcousticEnvironment.URBAN_CANYON
import io.github.a91453.railwaygame.Map3DAudioDeviceTier.GB12_PLUS
import io.github.a91453.railwaygame.Map3DAudioDeviceTier.GB4
import io.github.a91453.railwaygame.Map3DAudioDeviceTier.GB6
import io.github.a91453.railwaygame.Map3DAudioDeviceTier.GB8
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.AMBIENT_CITY_NATURE
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.CROSSING_BELL
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.HORN_WHISTLE
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.RAIL_JOINT_ROLL
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.STATION_CHIME_TTS
import io.github.a91453.railwaygame.Map3DAudioSourceCategory.TRACTION_MOTOR
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.pow
import kotlin.math.roundToInt
import io.github.a91453.railwaygame.Map3DAudioSpatialMixEngine as Engine
import io.github.a91453.railwaygame.Map3DAudioSpatialMixRegistry as Registry

/**
 * Decision 2037: Android's mix of the 3D map's sounds, held to iOS's
 * `Map3DAudioSpatialMixSpec.swift` and `Map3DAudioSpatialMixEngine.swift`. The
 * first part is iOS's own tests by their names, the second what can be handed to
 * the engine from outside, the third reads the Swift source.
 */
class Map3DAudioSpatialMixEngineTest {
    private val categories = Map3DAudioSourceCategory.entries
    private val environments = Map3DAcousticEnvironment.entries

    private fun voice(
        id: String, category: Map3DAudioSourceCategory, distance: Int, speed: Int = 0,
        source: Map3DAcousticEnvironment = OPEN_AIR, listener: Map3DAcousticEnvironment = OPEN_AIR,
        occluders: Int = 0, followed: Boolean = false,
    ) = Map3DAudioVoiceInput(id, category, distance, speed, source, listener, occluders, followed)

    private fun gain(
        category: Map3DAudioSourceCategory, distance: Int, speed: Int = 0,
        source: Map3DAcousticEnvironment = OPEN_AIR, listener: Map3DAcousticEnvironment = OPEN_AIR,
    ) = Engine.evaluate(voice("v", category, distance, speed, source, listener)).finalGainPermille

    private fun case(id: String) = Registry.verificationCases.first { it.id == id }
    private fun voices(id: String) = case(id).voices.map { Map3DAudioVoiceInput.parse(it) ?: error(it) }
    private fun Map3DAudioMixResult.playing() = active.map { it.result.sourceID }
    private fun Map3DAudioMixResult.gainOf(id: String) = active.first { it.result.sourceID == id }.mixedGainPermille

    // region iOS's own tests

    @Test fun registryIsComplete() {
        assertEquals(categories, Registry.sources.map { it.category })
        assertEquals(environments, Registry.environments.map { it.environment })
        assertEquals(Map3DAudioDeviceTier.entries, Registry.deviceQuotas.map { it.tier })
        assertEquals(listOf(12, 18, 24, 32), Map3DAudioDeviceTier.entries.map(Registry::maxActiveVoices))
        assertEquals(listOf(INSIDE_TUNNEL, UNDERGROUND_STATION), Registry.environments.filter { it.isEnclosed }.map { it.environment })
        assertEquals(
            mapOf(
                HORN_WHISTLE to 100, STATION_CHIME_TTS to 90, CROSSING_BELL to 80,
                TRACTION_MOTOR to 55, RAIL_JOINT_ROLL to 45, AMBIENT_CITY_NATURE to 20,
            ),
            Registry.sources.associate { it.category to it.priority },
        )
        assertEquals(75, Registry.FOLLOWED_TRAIN_PRIORITY)
        for (profile in Registry.sources) {
            assertTrue("$profile", profile.refDistanceM > 0 && profile.refDistanceM < profile.maxAudibleDistanceM)
        }
        // The lookups go by the enums' order.
        for (category in categories) assertEquals(category, Registry.source(category).category)
        for (environment in environments) assertEquals(environment, Registry.environment(environment).environment)

        assertEquals(12, Registry.scenarios.map { it.id }.toSet().size)
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.verificationCases.map { it.id }.toSet().size)
        assertEquals(16, Registry.verificationCases.size)
        assertEquals(Registry.scenarios.map { it.id }.toSet(), Registry.verificationCases.map { it.scenarioID }.toSet())
        for (case in Registry.verificationCases) assertEquals(case.id, case.kind == Map3DAudioCaseKind.MIX, case.deviceTier != null)
        val regions = Registry.scenarios.map { it.region }.toSet()
        assertTrue(regions.containsAll(listOf("taiwan", "hongkong", "rovaniemi")))
        assertTrue(regions.any { it in listOf("jp-tokyo", "jp-kansai", "fukuoka") })
    }

    @Test fun tunablesDescribeTheRegistryAndPendingIsEveryGameDefault() {
        val actual = mutableMapOf(
            "gainCeilingPermille" to Registry.GAIN_CEILING_PERMILLE,
            "silenceDeciDb" to Registry.SILENCE_DECI_DB,
            "bridgeResonanceBoostPermille" to Registry.BRIDGE_RESONANCE_BOOST_PERMILLE,
            "openAirLowPassHz" to Registry.OPEN_AIR_LOW_PASS_HZ,
            "occlusionStepHz" to Registry.OCCLUSION_STEP_HZ,
            "occlusionFloorHz" to Registry.OCCLUSION_FLOOR_HZ,
            "muffledLowPassHz" to Registry.MUFFLED_LOW_PASS_HZ,
            "muffledGainPermille" to Registry.MUFFLED_GAIN_PERMILLE,
            "enclosedLowPassHz" to Registry.ENCLOSED_LOW_PASS_HZ,
            "enclosedReverbWetPermille" to Registry.ENCLOSED_REVERB_WET_PERMILLE,
            "followedTrainPriority" to Registry.FOLLOWED_TRAIN_PRIORITY,
            "duckTriggerPermille" to Registry.DUCK_TRIGGER_PERMILLE,
            "duckGainPermille" to Registry.DUCK_GAIN_PERMILLE,
            "urbanCanyon.openReverbWetPermille" to Registry.environment(URBAN_CANYON).openReverbWetPermille,
        )
        for (profile in Registry.sources) {
            val name = profile.category.rawValue
            actual["$name.refDistanceM"] = profile.refDistanceM
            actual["$name.maxAudibleDistanceM"] = profile.maxAudibleDistanceM
            actual["$name.priority"] = profile.priority
            if (profile.fullSpeedKmh > 0) {
                actual["$name.minSpeedKmh"] = profile.minSpeedKmh
                actual["$name.fullSpeedKmh"] = profile.fullSpeedKmh
                actual["$name.stationaryFloorPermille"] = profile.stationaryFloorPermille
            }
        }
        for (quota in Registry.deviceQuotas) actual["maxActiveVoices.${quota.tier.rawValue}"] = quota.maxActiveVoices
        assertEquals(actual, Registry.tunables.associate { it.key to it.value })
        assertEquals("no key twice", actual.size, Registry.tunables.size)

        val exact = Registry.tunables.filter { it.basis == Map3DAudioValueBasis.EXACT_MATH }.map { it.key }
        assertEquals(listOf("gainCeilingPermille", "silenceDeciDb"), exact)
        assertEquals(Registry.tunables.map { it.key } - exact.toSet(), Registry.pendingItems.map { it.key })
    }

    @Test fun distanceBoundariesOfEverySource() {
        for (profile in Registry.sources) {
            val category = profile.category
            val (ref, last) = profile.refDistanceM to profile.maxAudibleDistanceM
            fun at(distance: Int) = Engine.distanceGainPermille(category, distance)
            assertEquals("$category", 1_000, at(0))
            assertEquals("$category", 1_000, at(ref))
            assertTrue("$category", at(ref + 1) < 1_000)
            assertEquals("$category", if (profile.rolloff == Map3DAudioRolloff.LINEAR) 0 else 1_000 * ref / last, at(last))
            assertEquals("$category", 0, at(last + 1))
            assertEquals("$category", 0, gain(category, last + 1, 200))
            assertEquals("$category", -600, Engine.attenuationDeciDb(gain(category, last + 1, 200)))
            val curve = (0..last + 10).map(::at)
            assertTrue("$category", curve.zipWithNext().all { (near, far) -> far in 0..near })
        }
        assertEquals(875, Engine.distanceGainPermille(CROSSING_BELL, 40))
        assertEquals(25, Engine.distanceGainPermille(HORN_WHISTLE, 2_000))
        assertEquals(0, Engine.distanceGainPermille(HORN_WHISTLE, 2_001))
        assertEquals(1_000, Engine.distanceGainPermille(TRACTION_MOTOR, -5))
    }

    @Test fun stoppedTrainRollsSilentlyAndTheMotorKeepsItsFloor() {
        assertEquals(0, Engine.speedFactorPermille(RAIL_JOINT_ROLL, 0))
        assertEquals(0, Engine.speedFactorPermille(RAIL_JOINT_ROLL, 2))
        assertTrue(Engine.speedFactorPermille(RAIL_JOINT_ROLL, 3) > 0)
        assertEquals(0, gain(RAIL_JOINT_ROLL, 1, 0))
        assertEquals("a stopped train on a bridge does not rumble", 0, gain(RAIL_JOINT_ROLL, 1, 0, source = STEEL_BRIDGE))
        assertEquals(150, Engine.speedFactorPermille(TRACTION_MOTOR, 0))
        assertEquals(150, gain(TRACTION_MOTOR, 12, 0))
        assertEquals(1_000, Engine.speedFactorPermille(TRACTION_MOTOR, 160))
        assertEquals(1_000, Engine.speedFactorPermille(TRACTION_MOTOR, 400))
        for (category in listOf(TRACTION_MOTOR, RAIL_JOINT_ROLL)) {
            val curve = (0..320).map { Engine.speedFactorPermille(category, it) }
            assertTrue("$category", curve.zipWithNext().all { (slow, fast) -> fast >= slow })
        }
        for (category in listOf(CROSSING_BELL, STATION_CHIME_TTS, HORN_WHISTLE, AMBIENT_CITY_NATURE)) {
            assertEquals("$category", 1_000, Engine.speedFactorPermille(category, 0))
            assertEquals("$category", 1_000, Engine.speedFactorPermille(category, 300))
        }
    }

    @Test fun steelBridgeBoostIsCappedAtOneThousand() {
        val near = Engine.spatialGain(RAIL_JOINT_ROLL, 10, 130, STEEL_BRIDGE)
        assertEquals(200, near.bridgeBoostPermille)
        assertEquals(1_000, near.spatialGainPermille)
        val motor = Engine.spatialGain(TRACTION_MOTOR, 10, 130, STEEL_BRIDGE)
        assertEquals(840, motor.speedFactorPermille)
        assertEquals(1_000, motor.spatialGainPermille)
        assertEquals(192 + 200, Engine.spatialGain(RAIL_JOINT_ROLL, 60, 100, STEEL_BRIDGE).spatialGainPermille)
        assertEquals(192, Engine.spatialGain(RAIL_JOINT_ROLL, 60, 100, OPEN_AIR).spatialGainPermille)
        assertEquals(0, Engine.spatialGain(CROSSING_BELL, 60, 0, STEEL_BRIDGE).bridgeBoostPermille)
        assertEquals("nor beyond its range", 0, Engine.spatialGain(RAIL_JOINT_ROLL, 501, 130, STEEL_BRIDGE).spatialGainPermille)
        for (distance in 0..600) for (speed in 0..300 step 30) for (category in categories) {
            assertTrue(Engine.spatialGain(category, distance, speed, STEEL_BRIDGE).spatialGainPermille in 0..1_000)
        }
    }

    @Test fun tunnelUndergroundAndBuildingFilters() {
        val muffled = Map3DAcousticFilter(lowPassCutoffHz = 1_200, reverbWetPermille = 0, gainPermille = 350)
        assertEquals(muffled, Engine.acousticFilter(INSIDE_TUNNEL, OPEN_AIR, 0))
        assertEquals(muffled, Engine.acousticFilter(INSIDE_TUNNEL, STEEL_BRIDGE, 3))
        assertEquals(muffled, Engine.acousticFilter(OPEN_AIR, INSIDE_TUNNEL, 0))
        assertEquals(muffled, Engine.acousticFilter(UNDERGROUND_STATION, URBAN_CANYON, 0))

        val enclosed = Map3DAcousticFilter(lowPassCutoffHz = 6_500, reverbWetPermille = 450, gainPermille = 1_000)
        assertEquals(enclosed, Engine.acousticFilter(INSIDE_TUNNEL, INSIDE_TUNNEL, 0))
        assertEquals(enclosed, Engine.acousticFilter(UNDERGROUND_STATION, UNDERGROUND_STATION, 2))
        assertEquals(enclosed, Engine.acousticFilter(INSIDE_TUNNEL, UNDERGROUND_STATION, 0))

        val cutoffs = (0..10).map { Engine.acousticFilter(OPEN_AIR, OPEN_AIR, it).lowPassCutoffHz }
        assertEquals(listOf(18_000, 15_500, 13_000, 10_500, 8_000, 5_500, 3_000, 2_200, 2_200, 2_200, 2_200), cutoffs)
        assertEquals(2_200, Engine.acousticFilter(OPEN_AIR, OPEN_AIR, 99).lowPassCutoffHz)
        assertEquals(Map3DAcousticFilter(10_500, 150, 1_000), Engine.acousticFilter(OPEN_AIR, URBAN_CANYON, 3))
        assertEquals(Map3DAcousticFilter(18_000, 0, 1_000), Engine.acousticFilter(STEEL_BRIDGE, OPEN_AIR, 0))
        assertEquals("the camera's surroundings ring, not the source's", 0, Engine.acousticFilter(URBAN_CANYON, OPEN_AIR, 0).reverbWetPermille)
        assertEquals(157 * 350 / 1_000, gain(TRACTION_MOTOR, 80, 90, source = INSIDE_TUNNEL))
    }

    @Test fun attenuationTableAndFormatting() {
        // Every entry, from its own formula.
        assertEquals((0..60).map { (1_000_000 * 10.0.pow(-it / 20.0)).roundToInt() }, Registry.decibelTablePpm)
        for ((gain, deciDb) in mapOf(1_000 to 0, 1_200 to 0, 501 to -60, 100 to -200, 1 to -600, 0 to -600, -1 to -600)) {
            assertEquals("$gain", deciDb, Engine.attenuationDeciDb(gain))
        }
        val curve = (0..1_000).map(Engine::attenuationDeciDb)
        assertTrue(curve.zipWithNext().all { (quiet, loud) -> quiet <= loud })
        assertTrue(curve.all { it in -600..0 })
        for ((value, text) in mapOf(0 to "0.0", -5 to "-0.5", -123 to "-12.3", -600 to "-60.0", 15 to "1.5")) {
            assertEquals(text, Engine.formatDeciDb(value))
        }
    }

    @Test fun gb4ShinjukuKeepsMelodyFollowedTrainAndNearestCrossing() {
        val case = case("C01-shinjuku-gb4-36-voices")
        val voices = voices(case.id)
        assertEquals(36, voices.size)
        val mix = Engine.mix(voices, GB4)
        assertEquals(12, mix.maxActiveVoices)
        assertEquals(12, mix.active.size)
        assertEquals(34, mix.audibleCount)
        assertEquals(listOf("xing-far-2", "xing-far-3"), mix.silent.map { it.sourceID })
        val kept = mix.playing()
        assertEquals(listOf("chime-shinjuku-p14", "xing-okubo-1", "follow-e235-motor", "follow-e235-rail"), kept.take(4))
        assertFalse(mix.active.any { it.result.category == RAIL_JOINT_ROLL && !it.result.input.isFollowedTrain })
        assertFalse(mix.active.any { it.result.category == AMBIENT_CITY_NATURE })
        assertTrue(mix.culled.any { it.sourceID == "chuo-rapid-01-rail" })
        assertTrue(mix.duckingActive)
        assertEquals(650, mix.bgmDuckPermille)

        // The same voices in any order give the same mix.
        assertEquals(kept, Engine.mix(voices.reversed(), GB4).playing())
        for (shift in listOf(1, 7, 13, 29)) {
            assertEquals(case.expected, Engine.lines(Engine.mix(voices.drop(shift) + voices.take(shift), GB4)))
        }

        // Larger devices keep more, in the same order.
        val gb8 = Engine.mix(voices, GB8)
        assertEquals(24, gb8.active.size)
        assertEquals(kept, gb8.playing().take(12))
        assertEquals(32, Engine.mix(voices, GB12_PLUS).active.size)
    }

    @Test fun tieBreakIsByIdAfterRankAndDistance() {
        val mix = Engine.mix(voices("C16-kansai-gb6-tie-break"), GB6)
        val kept = mix.playing()
        assertEquals(
            listOf("xing-kyoto-a", "xing-kyoto-b", "xing-kyoto-c", "xing-kyoto-d", "follow-kansai-motor", "follow-kansai-rail"),
            kept.subList(1, 7),
        )
        assertEquals("ambient-kansai-2", kept.last())
        assertEquals(listOf("ambient-kansai-3", "ambient-kansai-4"), mix.culled.map { it.sourceID })

        val b = Engine.evaluate(voice("b-id", TRACTION_MOTOR, 50, 60))
        val a = Engine.evaluate(voice("a-id", TRACTION_MOTOR, 50, 60))
        assertTrue(Engine.precedes(a, b))
        assertFalse(Engine.precedes(b, a))
        assertFalse("not before itself", Engine.precedes(a, a))
        assertTrue(Engine.precedes(Engine.evaluate(voice("z-id", TRACTION_MOTOR, 49, 60)), a))
        assertEquals(100, Engine.evaluate(voice("horn", HORN_WHISTLE, 900, followed = true)).priority)
        assertEquals(75, Engine.evaluate(voice("m", TRACTION_MOTOR, 900, 10, followed = true)).priority)
        assertEquals(80, Engine.evaluate(voice("x", CROSSING_BELL, 20, followed = true)).priority)
    }

    @Test fun duckingBoundaryIsFiveHundredPermille() {
        for (category in listOf(STATION_CHIME_TTS, HORN_WHISTLE)) {
            assertFalse(Engine.isDuckTrigger(category, 499))
            assertTrue(Engine.isDuckTrigger(category, 500))
        }
        for (category in listOf(CROSSING_BELL, TRACTION_MOTOR, RAIL_JOINT_ROLL, AMBIENT_CITY_NATURE)) {
            assertFalse(Engine.isDuckTrigger(category, 1_000))
        }
        assertEquals(500, gain(STATION_CHIME_TTS, 115))
        assertEquals(494, gain(STATION_CHIME_TTS, 116))

        val ambient = voice("bed", AMBIENT_CITY_NATURE, 300)
        val on = Engine.mix(listOf(voice("tts", STATION_CHIME_TTS, 115), ambient), GB4)
        assertTrue(on.duckingActive)
        assertEquals(650, on.bgmDuckPermille)
        assertEquals(714 * 650 / 1_000, on.gainOf("bed"))
        assertEquals("the announcement itself is not ducked", 500, on.gainOf("tts"))

        val off = Engine.mix(listOf(voice("tts", STATION_CHIME_TTS, 116), ambient), GB4)
        assertFalse(off.duckingActive)
        assertEquals(1_000, off.bgmDuckPermille)
        assertEquals(714, off.gainOf("bed"))

        // What lost its slot does not duck: only what plays counts.
        val crowd = (0 until 12).map { voice("horn-$it", HORN_WHISTLE, 1_000 + it) } + voice("chime", STATION_CHIME_TTS, 10)
        val pool = Engine.mix(crowd, GB4)
        assertEquals(listOf("chime"), pool.culled.map { it.sourceID })
        assertFalse(pool.duckingActive)
    }

    @Test fun sixteenVerificationCasesMatchVerbatim() {
        assertEquals(emptyList<String>(), Engine.verifyAllCases())
        for (case in Registry.verificationCases) assertEquals(case.id, case.expected, Engine.lines(case))
        val case = case("C02-sanli-tunnel-muffled")
        val broken = case.copy(expected = case.expected.map { it.replace("lp=1200Hz", "lp=1300Hz") })
        val second = case.copy(expected = listOf(case.expected[0], "x"))
        val short = case.copy(expected = case.expected.take(1))
        val unreadable = case.copy(voices = listOf("x"))
        val noDevice = case.copy(kind = Map3DAudioCaseKind.MIX)
        assertEquals(
            listOf("differs at line 1", "differs at line 2", "differs at line 2", "cannot be read", "cannot be read").map { "${case.id}: $it" },
            Engine.verifyAllCases(listOf(broken, second, case, short, unreadable, noDevice)),
        )
    }

    @Test fun caseTextMatchesTheAuditScript() {
        val hex = Regex("(?m)^CASE_LINES_FNV1A64 = 0x([0-9A-F]+)$").find(repository("tools/map3d-preview/audio_spatial_mix_audit.py"))
        assertEquals(hex!!.groupValues[1].toULong(16), Engine.caseTextDigest())
    }

    @Test fun decisionListsEveryCaseScenarioAndValue() {
        val decision = repository("docs/decisions/1517.md")
        for (case in Registry.verificationCases) assertTrue(case.id, "`${case.id}`" in decision)
        for (scenario in Registry.scenarios) assertTrue(scenario.id, "`${scenario.id}`" in decision)
        for (tunable in Registry.tunables) {
            val value = Regex("""\| `${Regex.escape(tunable.key)}` \| (-?[\d_]+) \| (\w+) \| (\w+) \|""").find(decision)?.destructured
            val (number, unit, basis) = value ?: error(tunable.key)
            assertEquals(tunable.key, Triple(tunable.value, tunable.unit, tunable.basis.rawValue), Triple(int(number), unit, basis))
        }
    }

    @Test fun voiceSpecParsing() {
        assertEquals(
            voice("a-1", HORN_WHISTLE, 12, 3, STEEL_BRIDGE, URBAN_CANYON, 2, followed = true),
            Map3DAudioVoiceInput.parse("a-1|hornWhistle|12|3|steelBridge|urbanCanyon|2|1"),
        )
        for (spec in listOf(
            "a|hornWhistle|12|3|steelBridge|urbanCanyon|2",
            "a|horn|12|3|openAir|openAir|0|0",
            "a|hornWhistle|-1|3|openAir|openAir|0|0",
            "a|hornWhistle|1|3|openAir|cave|0|0",
            "a|hornWhistle|1|3|openAir|openAir|0|2",
            "|hornWhistle|1|3|openAir|openAir|0|0",
            "列車|hornWhistle|1|3|openAir|openAir|0|0",
        )) assertNull(spec, Map3DAudioVoiceInput.parse(spec))
    }

    /** iOS's test also writes the values as JSON and back; here nothing is written. */
    @Test fun codableRoundTripAndDeterminism() {
        val voices = voices("C12-taipei-tts-duck-on")
        assertEquals(Engine.mix(voices, GB4), Engine.mix(voices("C12-taipei-tts-duck-on"), GB4))
    }

    /** A test added on iOS turns this red until it is here too. */
    @Test fun everyIosTestIsHere() {
        val here = javaClass.declaredMethods.map { it.name.lowercase() }.toSet()
        val ios = Regex("""func test(\w+)\(\)""").findAll(repository("Tests/GamePresentationTests/Map3DAudioSpatialMixTests.swift"))
            .map { it.groupValues[1] }.toList()
        assertEquals(15, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it.lowercase() !in here })
    }

    // endregion

    // region What can be handed in from outside

    /** Whatever the numbers, no result leaves its range: the ceiling is what keeps a sound from hurting. */
    @Test fun noInputLeavesTheRange() {
        val counts = listOf(Int.MIN_VALUE, -1, 0, 1, 7, 1_000, 858_994, 1_717_987, Int.MAX_VALUE)
        for (category in categories) for (distance in counts) for (speed in counts) for (source in environments) for (listener in environments) {
            for (occluders in counts) {
                val result = Engine.evaluate(voice("v", category, distance, speed, source, listener, occluders))
                assertTrue("$result", result.finalGainPermille in 0..1_000)
                assertTrue("$result", result.filter.lowPassCutoffHz in 1_200..18_000)
                assertTrue("$result", result.filter.reverbWetPermille in 0..450)
                assertTrue("$result", Engine.attenuationDeciDb(result.finalGainPermille) in -600..0)
            }
        }
    }

    /** At 1,717,987 buildings a product of 32 bits comes round to a cutoff above the open air's; iOS's has 64. */
    @Test fun moreBuildingsNeverOpenTheSoundAgain() {
        for (occluders in listOf(7, 858_994, 1_717_987, Int.MAX_VALUE)) {
            assertEquals("$occluders", 2_200, Engine.acousticFilter(OPEN_AIR, OPEN_AIR, occluders).lowPassCutoffHz)
        }
        for (occluders in listOf(-1, Int.MIN_VALUE)) {
            assertEquals("$occluders", 18_000, Engine.acousticFilter(OPEN_AIR, OPEN_AIR, occluders).lowPassCutoffHz)
        }
    }

    @Test fun aDistanceOrSpeedBelowNothingIsNothing() {
        for (category in categories) {
            assertEquals(Engine.distanceGainPermille(category, 0), Engine.distanceGainPermille(category, Int.MIN_VALUE))
            assertEquals(Engine.speedFactorPermille(category, 0), Engine.speedFactorPermille(category, Int.MIN_VALUE))
            assertEquals(0, Engine.distanceGainPermille(category, Int.MAX_VALUE))
        }
    }

    /** The engine keeps nothing between calls: at a portal the sound is the new place's at once, and back again. */
    @Test fun aPortalChangesTheSoundAtOnceAndNothingIsLeftOfIt() {
        fun at(train: Map3DAcousticEnvironment, camera: Map3DAcousticEnvironment) = Engine.evaluate(voice("m", TRACTION_MOTOR, 40, 80, train, camera))
        val outside = at(OPEN_AIR, OPEN_AIR)
        val ahead = at(INSIDE_TUNNEL, OPEN_AIR)
        val inside = at(INSIDE_TUNNEL, INSIDE_TUNNEL)
        assertEquals(outside.spatial.spatialGainPermille * 350 / 1_000, ahead.finalGainPermille)
        assertEquals(outside.finalGainPermille, inside.finalGainPermille)
        assertEquals("either way round", ahead.filter, at(OPEN_AIR, INSIDE_TUNNEL).filter)
        repeat(100) {
            assertEquals(ahead, at(INSIDE_TUNNEL, OPEN_AIR))
            assertEquals(outside, at(OPEN_AIR, OPEN_AIR))
        }
    }

    @Test fun nothingAndSilenceMakeAnEmptyMix() {
        val none = Engine.mix(emptyList(), GB4)
        assertEquals(Map3DAudioMixResult(GB4, 12, 0, emptyList(), emptyList(), emptyList(), false, 1_000), none)
        assertEquals(listOf("mix tier=gb4 max=12 voices=0 audible=0 silent=0 active=0 culled=0 duck=off bgm=1000‰", "culled=-", "silent=-"), Engine.lines(none))
        val stopped = Engine.mix((1..40).map { voice("rail-$it", RAIL_JOINT_ROLL, 5, 0, followed = true) }, GB4)
        assertEquals(0, stopped.audibleCount)
        assertEquals(40, stopped.silent.size)
    }

    @Test fun manyTrainsShareTheQuotaAndEveryVoiceIsCountedOnce() {
        val trains = (0 until 300).flatMap { train ->
            listOf(TRACTION_MOTOR, RAIL_JOINT_ROLL, HORN_WHISTLE).map { voice("t$train-${it.rawValue}", it, train * 9, train % 200, followed = train == 40) }
        } + voice("bed", AMBIENT_CITY_NATURE, 50)
        for (tier in Map3DAudioDeviceTier.entries) {
            val mix = Engine.mix(trains, tier)
            assertEquals(Registry.maxActiveVoices(tier), mix.active.size)
            assertEquals(trains.size, mix.voiceCount)
            assertEquals(trains.map { it.sourceID }.sorted(), (mix.playing() + (mix.culled + mix.silent).map { it.sourceID }).sorted())
            assertTrue((mix.active.map { it.result } + mix.culled).zipWithNext().all { (first, next) -> Engine.precedes(first, next) })
            assertTrue(mix.culled.all { it.finalGainPermille > 0 } && mix.silent.all { it.finalGainPermille == 0 })
        }
    }

    /** iOS compares UTF-8 bytes. Kotlin's own order is UTF-16's, where the emoji comes first. */
    @Test fun idsAreInTheOrderOfTheirBytes() {
        fun ids(vararg ids: String) = Engine.mix(ids.map { voice(it, CROSSING_BELL, 60) }, GB12_PLUS).playing()
        assertEquals(listOf("", "Z", "a", "a-1", "é", "列車", "～", "🚃", "🚄"), ids("🚄", "～", "🚃", "列車", "a-1", "é", "a", "Z", ""))
        assertTrue("～" > "🚃")
    }

    @Test fun textThatIsNotACountIsNotRead() {
        fun spec(number: String) = "a|hornWhistle|$number|3|openAir|openAir|0|0"
        for (number in listOf("NaN", "Infinity", "nan", "1.5", "1e3", "", " 1", "1 ", "-1", "--1", "0x10", "1_000", "１２", "١٢", "99999999999999999999")) {
            assertNull(number, Map3DAudioVoiceInput.parse(spec(number)))
        }
        // As Swift's Int(_:).
        assertEquals(12, Map3DAudioVoiceInput.parse(spec("+12"))?.distanceM)
        assertEquals(0, Map3DAudioVoiceInput.parse(spec("-0"))?.distanceM)
        assertNull(Map3DAudioVoiceInput.parse(""))
        assertNull(Map3DAudioVoiceInput.parse("a|hornWhistle|1|3|openAir|openAir|0|0|"))
    }

    // endregion

    // region Held to iOS's source

    private val spec = repository("Sources/GamePresentation/Map3DAudioSpatialMixSpec.swift")
    private val engine = repository("Sources/GamePresentation/Map3DAudioSpatialMixEngine.swift")

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun int(text: String) = text.replace("_", "").toInt()
    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()
    private fun quoted(text: String) = all("\"([^\"]*)\"", text).map { it[0] }

    /** `gb12Plus` as Kotlin writes a constant: `GB12_PLUS`. */
    private fun constant(name: String) = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    /** The rows of a table of [spec], what each one's initializer is given. */
    private fun rows(type: String) = all("""(?m)^ {8}$type\((.*)\),$""", spec).map { it[0].replace(Regex("""(?<=\d)_(?=\d)"""), "") }

    /** Every constant is iOS's, and there is none here that iOS has not. */
    @Test fun theConstantsAreIoss() {
        val ios = all("""(?m)^    public static let (\w+) = (-?[\d_]+)$""", spec).associate { constant(it[0]) to int(it[1]) }
        val here = Registry::class.java.declaredFields.filter { it.type == Int::class.javaPrimitiveType && "$" !in it.name }
            .associate { it.name to it.getInt(null) }
        assertEquals(13, ios.size)
        assertEquals(ios, here)
    }

    @Test fun theTablesAreIoss() {
        assertEquals(
            rows("Map3DAudioSourceProfile"),
            Registry.sources.map {
                "category: .${it.category.rawValue}, refDistanceM: ${it.refDistanceM}, maxAudibleDistanceM: ${it.maxAudibleDistanceM}, " +
                    "minSpeedKmh: ${it.minSpeedKmh}, fullSpeedKmh: ${it.fullSpeedKmh}, stationaryFloorPermille: ${it.stationaryFloorPermille}, " +
                    "rolloff: .${it.rolloff.rawValue}, priority: ${it.priority}"
            },
        )
        assertEquals(
            rows("Map3DAcousticEnvironmentProfile"),
            Registry.environments.map { "environment: .${it.environment.rawValue}, isEnclosed: ${it.isEnclosed}, openReverbWetPermille: ${it.openReverbWetPermille}" },
        )
        assertEquals(rows("Map3DAudioDeviceQuota"), Registry.deviceQuotas.map { "tier: .${it.tier.rawValue}, maxActiveVoices: ${it.maxActiveVoices}" })
        val table = spec.substringAfter("decibelTablePpm: [Int] = [").substringBefore("]")
        assertEquals(all("""([\d_]+)""", table).map { int(it[0]) }, Registry.decibelTablePpm)
    }

    @Test fun theNamedValuesAndScenariosAreIoss() {
        val tunables = all("""Map3DAudioTunable\(key: "([^"]+)", value: (-?[\d_]+), unit: "([^"]+)", basis: \.(\w+), note: "([^"]*)"\)""", spec)
        assertEquals(42, tunables.size)
        assertEquals(tunables.map { it.toMutableList().apply { this[1] = "${int(this[1])}" } }, Registry.tunables.map { listOf(it.key, "${it.value}", it.unit, it.basis.rawValue, it.note) })
        val scenarios = rows("Map3DAudioScenario").map(::quoted)
        assertEquals(scenarios, Registry.scenarios.map { listOf(it.id, it.region, it.title, it.summary) })
    }

    @Test fun theVerificationCasesAreIoss() {
        val cases = spec.substringAfter("verificationCases: [Map3DAudioVerificationCase] = [").split("Map3DAudioVerificationCase(\n").drop(1).map { text ->
            fun after(label: String) = text.substringAfter("$label: ")
            listOf(
                quoted(after("id"))[0], quoted(after("scenarioID"))[0],
                after("kind").substringBefore(","), after("deviceTier").substringBefore(","),
                quoted(after("voices").substringBefore("\n            ]")), quoted(after("expected").substringBefore("\n            ]")),
            )
        }
        assertEquals(cases, Registry.verificationCases.map {
            listOf(it.id, it.scenarioID, ".${it.kind.rawValue}", it.deviceTier?.let { tier -> ".${tier.rawValue}" } ?: "nil", it.voices, it.expected)
        })
    }

    @Test fun theKindsAreIoss() {
        val ios = all("""(?s)public enum (\w+): String,[^{]*\{(.*?)\n\}""", spec).associate { (name, body) -> name to all("""(?m)^    case (\w+)$""", body).map { it[0] } }
        val here = mapOf(
            "Map3DAudioSourceCategory" to categories.map { it.name to it.rawValue },
            "Map3DAudioRolloff" to Map3DAudioRolloff.entries.map { it.name to it.rawValue },
            "Map3DAcousticEnvironment" to environments.map { it.name to it.rawValue },
            "Map3DAudioDeviceTier" to Map3DAudioDeviceTier.entries.map { it.name to it.rawValue },
            "Map3DAudioValueBasis" to Map3DAudioValueBasis.entries.map { it.name to it.rawValue },
            "Map3DAudioCaseKind" to Map3DAudioCaseKind.entries.map { it.name to it.rawValue },
        )
        assertEquals(ios.mapValues { (_, cases) -> cases.map { constant(it) to it } }, here)
    }

    /** A field, a type or a function new on iOS (a height, a side, the weather) turns this red until it is ported. */
    @Test fun everyPublicNameIsHere() {
        val types = all("""(?s)public struct (\w+):[^{]*\{(.*?)\n\}""", spec + engine)
        assertEquals(12, types.size)
        for ((name, body) in types) {
            val stored = all("""(?m)^    public let (\w+):""", body).map { it[0] }
            val fields = Class.forName("${javaClass.packageName}.$name").declaredFields.filter { !Modifier.isStatic(it.modifiers) }.map { it.name }
            assertEquals(name, stored, fields)
        }
        fun functions(text: String) = all("""(?m)^    public static func (\w+)""", text).map { it[0] }.sorted()
        fun functions(type: Class<*>) = type.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name && !it.name.startsWith("get") }.map { it.name.substringBefore("-") }.sorted()
        assertEquals(functions(engine), functions(Engine::class.java))
        assertEquals(functions(spec), functions(Registry::class.java))
    }

    /**
     * iOS's formulas (its engine down to the verification text, without comments
     * and spaces) are the ones ported. Red: port what changed there, then put the
     * new number here.
     */
    @Test fun theFormulasAreTheOnesPorted() {
        val formulas = engine.substringAfter("public enum Map3DAudioSpatialMixEngine {").substringBefore("// MARK: 4.")
        val code = formulas.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertTrue("isDuckTrigger" in code && "Map3DAudioMixResult(tier:tier" in code)
        var digest = 0xCBF29CE484222325uL
        for (byte in code.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        assertEquals(IOS_FORMULAS, digest.toString(16))
    }

    // endregion

    private companion object {
        const val IOS_FORMULAS = "ead6d69de6bede5b"
    }
}
