package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.RailSoundscapeWave1Engine as Engine
import io.github.a91453.railwaygame.RailSoundscapeWave1Spec as Spec

/**
 * Decision 2264: [RailSoundscapeWave1Spec] and [RailSoundscapeWave1Engine].
 * Verifies every 48 kHz constant, rolling-stock profile, camera transmission
 * profile, original copyright-free pentatonic/chordal chime sequence, all
 * sixteen standard cases with FNV-1a 64-bit digests, 10,000 random SplitMix64
 * questions, zero floating-point types, and Swift source-sync locks against
 * iOS's `RailSoundscapeWave1Spec.swift`, `RailSoundscapeWave1Engine.swift`, and
 * `RailSoundscapeWave1Tests.swift`.
 */
class RailSoundscapeWave1EngineTest {

    // MARK: - FNV-1a 64-bit & 16 Standard Cases

    @Test
    fun fnv1a64MatchesStandardVectors() {
        assertEquals(0xcbf29ce484222325uL, Spec.fnv1a64(""))
        assertEquals(0xaf63dc4c8601ec8cuL, Spec.fnv1a64("a"))
        assertEquals(0x85944171f73967e8uL, Spec.fnv1a64("foobar"))
    }

    @Test
    fun allSixteenStandardCasesAndCorpusDigestMatchBitForBit() {
        assertEquals(16, Spec.cases.size)
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Spec.cases.map { it.id })
        assertEquals(emptyList<String>(), Engine.verifyAllCases())
        for (worked in Spec.cases) {
            val actual = Engine.answer(worked)
            assertEquals(worked.id, worked.expected, actual)
            assertEquals(worked.id, worked.digest, Spec.fnv1a64(actual))
        }
        assertEquals(Spec.STANDARD_CASES_CORPUS_DIGEST, Engine.casesCorpusDigest())

        val sample = Spec.cases[0]
        val badText = sample.copy(id = "BAD1", expected = "wrong")
        val badDigest = sample.copy(id = "BAD2", digest = sample.digest xor 1uL)
        assertEquals(
            listOf("BAD1: text mismatch", "BAD2: digest mismatch"),
            Engine.verifyAllCases(listOf(badText, badDigest, sample)),
        )
    }

    // MARK: - 48 kHz Baseline, Profiles & Domain Acoustic Rules

    @Test
    fun baseline48kHzConstantsAndProfilesAreComplete() {
        assertEquals(1L, Spec.CONTRACT_VERSION)
        assertEquals(48_000L, Spec.SAMPLE_RATE_HZ)
        assertEquals(24_000L, Spec.NYQUIST_HZ)
        assertEquals(48L, Spec.SAMPLES_PER_MS)
        assertEquals(Spec.FRAME_BLOCK_DURATION_MS * Spec.SAMPLES_PER_MS, Spec.FRAME_BLOCK_SAMPLES)
        assertEquals(343L, Spec.SPEED_OF_SOUND_MPS)

        assertEquals(
            listOf("high-speed-viaduct", "freight-diesel", "commuter-emu", "light-rail"),
            RailSoundscapeVehicleClass.entries.map { it.rawValue },
        )
        assertEquals(
            listOf("exterior-trackside", "exterior-aerial", "cab-interior", "passenger-saloon"),
            RailSoundscapeCameraView.entries.map { it.rawValue },
        )
        assertEquals(RailSoundscapeVehicleClass.entries, Spec.vehicleProfiles.map { it.vehicleClass })
        assertEquals(RailSoundscapeCameraView.entries, Spec.cameraProfiles.map { it.cameraView })

        for (vehicle in RailSoundscapeVehicleClass.entries) {
            val p = Spec.vehicleProfile(vehicle)
            assertEquals(vehicle, p.vehicleClass)
            assertTrue(p.referenceSpeedKmh > p.windOnsetSpeedKmh)
            assertTrue(p.windOnsetSpeedKmh > p.rollingMinSpeedKmh)
            assertTrue(p.exteriorSilenceDistanceM > p.exteriorReferenceDistanceM)
            assertTrue(p.baseOpenAirLowPassHz > p.cabLowPassHz)
            assertTrue(p.cabLowPassHz > p.saloonLowPassHz)
            assertTrue(p.saloonLowPassHz >= Spec.LOW_PASS_MIN_HZ)
            assertTrue(Spec.isOriginalChimeID(p.defaultChimeID))
            assertNotNull(Spec.chimeSequence(p.defaultChimeID))
        }
    }

    @Test
    fun vehicleAcousticSignaturesAreDistinct() {
        val hsr = Engine.solve(
            RailSoundscapeFrameInput(300L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 25L, onViaduct = true),
        )
        assertTrue(hsr.windShearGainPermille > hsr.propulsionGainPermille)
        assertTrue(hsr.windShearGainPermille > hsr.railImpactGainPermille)
        assertTrue(hsr.viaductResonanceGainPermille > hsr.propulsionGainPermille)

        val freightIdle = Engine.solve(
            RailSoundscapeFrameInput(0L, RailSoundscapeVehicleClass.FREIGHT_DIESEL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L),
        )
        val emuIdle = Engine.solve(
            RailSoundscapeFrameInput(0L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L),
        )
        assertEquals(460L, freightIdle.propulsionGainPermille)
        assertEquals(0L, freightIdle.railImpactGainPermille)
        assertTrue(freightIdle.propulsionGainPermille > emuIdle.propulsionGainPermille * 3L)

        val freightCruise = Engine.solve(
            RailSoundscapeFrameInput(90L, RailSoundscapeVehicleClass.FREIGHT_DIESEL, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 30L),
        )
        assertTrue(freightCruise.railImpactGainPermille > freightCruise.windShearGainPermille * 3L)

        val commuter = Engine.solve(
            RailSoundscapeFrameInput(90L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L),
        )
        assertTrue(commuter.propulsionGainPermille > commuter.railImpactGainPermille)
    }

    @Test
    fun interiorLowPassIsStrictlyLowerThanOpenAirExteriorAtAllDistances() {
        for (vehicle in RailSoundscapeVehicleClass.entries) {
            val cab = Engine.solve(RailSoundscapeFrameInput(120L, vehicle, RailSoundscapeCameraView.CAB_INTERIOR, 500L))
            val saloon = Engine.solve(RailSoundscapeFrameInput(120L, vehicle, RailSoundscapeCameraView.PASSENGER_SALOON, 500L))
            assertEquals(0L, cab.effectiveDistanceM)
            assertEquals(0L, cab.propagationDelayMs)
            assertEquals(0L, saloon.propagationDelayMs)
            assertTrue(saloon.lowPassCutoffHz < cab.lowPassCutoffHz)

            for (extView in listOf(RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, RailSoundscapeCameraView.EXTERIOR_AERIAL)) {
                for (dist in listOf(0L, 20L, 200L, 1_500L, 5_000L)) {
                    val ext = Engine.solve(RailSoundscapeFrameInput(120L, vehicle, extView, dist))
                    assertTrue("$vehicle $extView $dist", cab.lowPassCutoffHz < ext.lowPassCutoffHz)
                }
            }
        }
    }

    @Test
    fun tunnelEarlyReflectionDecayAerialMufflingAndDistanceBoundaries() {
        val tunnelTrackside = Engine.solve(
            RailSoundscapeFrameInput(200L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 30L, inTunnel = true, onViaduct = true),
        )
        assertEquals(0L, tunnelTrackside.viaductResonanceGainPermille)
        assertEquals(Spec.TUNNEL_EARLY_REFLECTION_MS, tunnelTrackside.earlyReflectionDelayMs)
        assertEquals(Spec.TUNNEL_EARLY_REFLECTION_MS * 48L, tunnelTrackside.earlyReflectionSamples48k)
        assertEquals(Spec.TUNNEL_REVERB_DECAY_MS, tunnelTrackside.reverbDecayMs)
        assertEquals(Spec.TUNNEL_TRACKSIDE_REVERB_WET_PERMILLE, tunnelTrackside.reverbWetPermille)
        assertEquals(Spec.TUNNEL_TRACKSIDE_LOW_PASS_HZ, tunnelTrackside.lowPassCutoffHz)

        val tunnelAerial = Engine.solve(
            RailSoundscapeFrameInput(200L, RailSoundscapeVehicleClass.HIGH_SPEED_VIADUCT, RailSoundscapeCameraView.EXTERIOR_AERIAL, 30L, inTunnel = true),
        )
        assertEquals(Spec.TUNNEL_AERIAL_MUFFLE_LOW_PASS_HZ, tunnelAerial.lowPassCutoffHz)
        assertTrue(tunnelAerial.masterGainPermille < tunnelTrackside.masterGainPermille)

        assertEquals(0L, Engine.propagationDelayMs(-10L))
        assertEquals(1_000L, Engine.propagationDelayMs(343L))
        assertEquals(48_000L, Engine.propagationDelaySamples48k(343L))

        for (vehicle in RailSoundscapeVehicleClass.entries) {
            val p = Spec.vehicleProfile(vehicle)
            assertEquals(1_000L, Engine.distanceAttenuationPermille(vehicle, p.exteriorReferenceDistanceM))
            assertTrue(Engine.distanceAttenuationPermille(vehicle, p.exteriorSilenceDistanceM - 1L) >= Spec.SILENCE_GAIN_FLOOR_PERMILLE)
            assertEquals(0L, Engine.distanceAttenuationPermille(vehicle, p.exteriorSilenceDistanceM))
            val silent = Engine.solve(
                RailSoundscapeFrameInput(300L, vehicle, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, p.exteriorSilenceDistanceM, onViaduct = true),
            )
            assertFalse(silent.isAudible)
            assertEquals(0L, silent.masterGainPermille)
        }
    }

    @Test
    fun originalChimeSequencesAndSpeedFadeAreValid() {
        assertEquals(5, Spec.chimeSequences.size)
        assertEquals(49, Spec.midiFrequenciesHz.size)
        assertEquals(440L, Spec.midiFrequencyHz(69L))
        assertNull(Spec.midiFrequencyHz(47L))
        assertNull(Spec.midiFrequencyHz(97L))

        for (seq in Spec.chimeSequences) {
            assertTrue(seq.id, Spec.isOriginalChimeID(seq.id))
            assertTrue(seq.id, seq.totalDurationMs <= Spec.MAX_CHIME_DURATION_MS)
            val allowed = seq.scaleKind.allowedSemitoneOffsets.toSet()
            for (note in seq.notes) {
                assertNotNull(Spec.midiFrequencyHz(note.midiNote))
                val interval = ((note.midiNote - seq.rootMidiNote) % 12L + 12L) % 12L
                assertTrue("${seq.id} pitch ${note.midiNote}", interval in allowed)
            }
            val schedule = Engine.chimeSchedule48k(seq.id)
            assertEquals(seq.notes.size, schedule?.size)
        }
        assertNull(Engine.chimeSchedule48k("unknown-melody"))

        val at40 = Engine.solve(RailSoundscapeFrameInput(40L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L, atPlatform = true))
        val at50 = Engine.solve(RailSoundscapeFrameInput(50L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L, atPlatform = true))
        val at60 = Engine.solve(RailSoundscapeFrameInput(60L, RailSoundscapeVehicleClass.COMMUTER_EMU, RailSoundscapeCameraView.EXTERIOR_TRACKSIDE, 20L, atPlatform = true))
        assertEquals(Spec.CHIME_BASE_GAIN_PERMILLE, at40.arrivalChimeGainPermille)
        assertEquals(Spec.CHIME_BASE_GAIN_PERMILLE / 2L, at50.arrivalChimeGainPermille)
        assertEquals(0L, at60.arrivalChimeGainPermille)
        assertNull(at60.activeChimeID)
    }

    @Test
    fun extremeInputsStayBoundedWithoutOverflow() {
        val extremes = listOf(Long.MIN_VALUE, -500L, -1L, 0L, 1L, 50L, 400L, 10_000L, Long.MAX_VALUE)
        for (vehicle in RailSoundscapeVehicleClass.entries) {
            for (camera in RailSoundscapeCameraView.entries) {
                for (speed in extremes) {
                    for (dist in listOf(Long.MIN_VALUE, -1L, 0L, 25L, 1_200L, Long.MAX_VALUE)) {
                        val out = Engine.solve(
                            RailSoundscapeFrameInput(speed, vehicle, camera, dist, inTunnel = dist > 0L, onViaduct = speed > 0L, atPlatform = dist <= 25L),
                        )
                        assertTrue(out.effectiveSpeedKmh in 0L..Spec.MAX_SPEED_KMH)
                        assertTrue(out.effectiveDistanceM in 0L..Spec.MAX_DISTANCE_M)
                        assertTrue(out.masterGainPermille in 0L..Spec.PERMILLE_SCALE)
                        assertTrue(out.lowPassCutoffHz in Spec.LOW_PASS_MIN_HZ..Spec.LOW_PASS_MAX_HZ)
                        assertTrue(out.reverbWetPermille in 0L..Spec.PERMILLE_SCALE)
                        assertEquals(out.earlyReflectionDelayMs * Spec.SAMPLES_PER_MS, out.earlyReflectionSamples48k)
                        assertEquals(out.masterGainPermille > 0L, out.isAudible)
                    }
                }
            }
        }
    }

    @Test
    fun tenThousandRandomQuestionsMatchIosChecksumsBitForBit() {
        assertEquals(RailSoundscapeRandomParity.expectedBatches, RailSoundscapeRandomParity.computeBatches())
    }

    // MARK: - 1:1 Swift Source Synchronization Guards

    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val swiftSpec: String by lazy {
        swift("Sources/GamePresentation/RailSoundscapeWave1Spec.swift").replace(Regex("//.*"), "")
    }
    private val swiftEngine: String by lazy {
        swift("Sources/GamePresentation/RailSoundscapeWave1Engine.swift").replace(Regex("//.*"), "")
    }
    private val swiftTests: String by lazy {
        swift("Tests/GamePresentationStandaloneTests/RailSoundscapeWave1Tests.swift")
    }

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
                "sampleRateHz" to Spec.SAMPLE_RATE_HZ.toString(),
                "nyquistHz" to Spec.NYQUIST_HZ.toString(),
                "samplesPerMs" to Spec.SAMPLES_PER_MS.toString(),
                "frameBlockSamples" to Spec.FRAME_BLOCK_SAMPLES.toString(),
                "frameBlockDurationMs" to Spec.FRAME_BLOCK_DURATION_MS.toString(),
                "permilleScale" to Spec.PERMILLE_SCALE.toString(),
                "speedOfSoundMps" to Spec.SPEED_OF_SOUND_MPS.toString(),
                "maxSpeedKmh" to Spec.MAX_SPEED_KMH.toString(),
                "maxDistanceM" to Spec.MAX_DISTANCE_M.toString(),
                "silenceGainFloorPermille" to Spec.SILENCE_GAIN_FLOOR_PERMILLE.toString(),
                "lowPassMinHz" to Spec.LOW_PASS_MIN_HZ.toString(),
                "lowPassMaxHz" to Spec.LOW_PASS_MAX_HZ.toString(),
                "airAbsorptionHzPerMeter" to Spec.AIR_ABSORPTION_HZ_PER_METER.toString(),
                "airAbsorptionMinLowPassHz" to Spec.AIR_ABSORPTION_MIN_LOW_PASS_HZ.toString(),
                "viaductReverbWetPermille" to Spec.VIADUCT_REVERB_WET_PERMILLE.toString(),
                "viaductEarlyReflectionMs" to Spec.VIADUCT_EARLY_REFLECTION_MS.toString(),
                "viaductReverbDecayMs" to Spec.VIADUCT_REVERB_DECAY_MS.toString(),
                "platformAmbienceBasePermille" to Spec.PLATFORM_AMBIENCE_BASE_PERMILLE.toString(),
                "platformReferenceDistanceM" to Spec.PLATFORM_REFERENCE_DISTANCE_M.toString(),
                "platformSilenceDistanceM" to Spec.PLATFORM_SILENCE_DISTANCE_M.toString(),
                "platformReverbWetPermille" to Spec.PLATFORM_REVERB_WET_PERMILLE.toString(),
                "platformEarlyReflectionMs" to Spec.PLATFORM_EARLY_REFLECTION_MS.toString(),
                "platformReverbDecayMs" to Spec.PLATFORM_REVERB_DECAY_MS.toString(),
                "tunnelTracksideLowPassHz" to Spec.TUNNEL_TRACKSIDE_LOW_PASS_HZ.toString(),
                "tunnelTracksideReverbWetPermille" to Spec.TUNNEL_TRACKSIDE_REVERB_WET_PERMILLE.toString(),
                "tunnelEarlyReflectionMs" to Spec.TUNNEL_EARLY_REFLECTION_MS.toString(),
                "tunnelReverbDecayMs" to Spec.TUNNEL_REVERB_DECAY_MS.toString(),
                "undergroundPlatformEarlyReflectionMs" to Spec.UNDERGROUND_PLATFORM_EARLY_REFLECTION_MS.toString(),
                "undergroundPlatformReverbDecayMs" to Spec.UNDERGROUND_PLATFORM_REVERB_DECAY_MS.toString(),
                "undergroundPlatformReverbWetPermille" to Spec.UNDERGROUND_PLATFORM_REVERB_WET_PERMILLE.toString(),
                "tunnelInteriorLowPassFactorPermille" to Spec.TUNNEL_INTERIOR_LOW_PASS_FACTOR_PERMILLE.toString(),
                "tunnelRollingBoostPermille" to Spec.TUNNEL_ROLLING_BOOST_PERMILLE.toString(),
                "tunnelWindBoostPermille" to Spec.TUNNEL_WIND_BOOST_PERMILLE.toString(),
                "tunnelAerialMuffleGainPermille" to Spec.TUNNEL_AERIAL_MUFFLE_GAIN_PERMILLE.toString(),
                "tunnelAerialMuffleLowPassHz" to Spec.TUNNEL_AERIAL_MUFFLE_LOW_PASS_HZ.toString(),
                "tunnelAerialReverbWetPermille" to Spec.TUNNEL_AERIAL_REVERB_WET_PERMILLE.toString(),
                "tunnelAerialEarlyReflectionMs" to Spec.TUNNEL_AERIAL_EARLY_REFLECTION_MS.toString(),
                "tunnelAerialReverbDecayMs" to Spec.TUNNEL_AERIAL_REVERB_DECAY_MS.toString(),
                "chimeFullMaxSpeedKmh" to Spec.CHIME_FULL_MAX_SPEED_KMH.toString(),
                "chimeFadeOutSpeedKmh" to Spec.CHIME_FADE_OUT_SPEED_KMH.toString(),
                "chimeBaseGainPermille" to Spec.CHIME_BASE_GAIN_PERMILLE.toString(),
                "maxChimeDurationMs" to Spec.MAX_CHIME_DURATION_MS.toString(),
                "midiMinNote" to Spec.MIDI_MIN_NOTE.toString(),
                "midiMaxNote" to Spec.MIDI_MAX_NOTE.toString(),
                "fnvOffsetBasis" to Spec.FNV_OFFSET_BASIS.toString(),
                "fnvPrime" to Spec.FNV_PRIME.toString(),
                "standardCasesCorpusDigest" to Spec.STANDARD_CASES_CORPUS_DIGEST.toString(),
            ),
            declared,
        )
    }

    @Test
    fun everySwiftEnumAndMidiTableMatchesKotlinSpec() {
        fun declaredRawValues(enumName: String): List<String> =
            Regex("""(?m)^    case \w+ = "([\w-]+)"$""")
                .findAll(swiftSpec.substringAfter("public enum $enumName:").substringBefore("\n}"))
                .map { it.groupValues[1] }
                .toList()

        assertEquals(RailSoundscapeVehicleClass.entries.map { it.rawValue }, declaredRawValues("RailSoundscapeVehicleClass"))
        assertEquals(RailSoundscapeCameraView.entries.map { it.rawValue }, declaredRawValues("RailSoundscapeCameraView"))
        assertEquals(RailSoundscapeChimeScaleKind.entries.map { it.rawValue }, declaredRawValues("RailSoundscapeChimeScaleKind"))

        val midiBlock = swiftSpec.substringAfter("midiFrequenciesHz: [Int64] = [").substringBefore("]")
        val swiftMidi = Regex("""[\d_]+""").findAll(midiBlock).map { it.value.replace("_", "").toLong() }.toList()
        assertEquals(swiftMidi, Spec.midiFrequenciesHz)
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
        assertEquals(RailSoundscapeRandomParity.expectedBatches, swiftDigests)
    }

    @Test
    fun noFloatingPointTypesExistInSwiftOrKotlinContractFiles() {
        val floatPattern = Regex("""\b(Double|Float|CGFloat|Float32|Float64)\b""")
        assertFalse(floatPattern.containsMatchIn(swiftSpec))
        assertFalse(floatPattern.containsMatchIn(swiftEngine))
        assertFalse(floatPattern.containsMatchIn(StringsAndWiringTestSources.source("RailSoundscapeWave1Spec.kt")))
        assertFalse(floatPattern.containsMatchIn(StringsAndWiringTestSources.source("RailSoundscapeWave1Engine.kt")))
    }

    @Test
    fun swiftSourceLocksMatchKotlinPort() {
        fun lock(code: String): String = Spec.fnv1a64(code.replace(Regex("\\s+"), "")).toString(16).padStart(16, '0')
        assertEquals(
            "RailSoundscapeWave1Spec.swift changed: carry the change over to Kotlin, then update this lock",
            "0f323f5c01e2ad4d",
            lock(swiftSpec),
        )
        assertEquals(
            "RailSoundscapeWave1Engine.swift changed: carry the change over to Kotlin, then update this lock",
            "185fc6ab84005e88",
            lock(swiftEngine),
        )
    }
}

private object RailSoundscapeRandomParity {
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
        val rng = SplitMix64(2_264uL)
        val vehicles = RailSoundscapeVehicleClass.entries
        val cameras = RailSoundscapeCameraView.entries

        return List(10) {
            val block = buildString {
                repeat(1_000) {
                    val vehicle = vehicles[rng.next(vehicles.size).toInt()]
                    val camera = cameras[rng.next(cameras.size).toInt()]
                    val speed = rng.next(480) - 30L
                    val distance = rng.next(1_600) - 50L
                    val inTunnel = rng.next(2) == 1L
                    val onViaduct = rng.next(2) == 1L
                    val atPlatform = rng.next(2) == 1L
                    val out = Engine.solve(
                        RailSoundscapeFrameInput(speed, vehicle, camera, distance, inTunnel, onViaduct, atPlatform),
                    )
                    assertEquals(out.masterGainPermille > 0L, out.isAudible)
                    append(Engine.canonicalSummary(out)).append('\n')
                }
            }
            Spec.fnv1a64(block).toString(16).padStart(16, '0')
        }
    }

    val expectedBatches = listOf(
        "504889c91c899c5e", "74038c343f5b891b", "dde081ef75dc9e8b", "93a3ae6968d5e8ec", "13afe7ded25b1f50",
        "6a5e80730068d76b", "6b28ef268c7c1c49", "c2b54ffede50d514", "95b9be95ef6d263a", "b5559644d4105101",
    )
}
