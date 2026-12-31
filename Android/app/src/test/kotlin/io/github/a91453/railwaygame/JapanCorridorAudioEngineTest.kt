package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CorridorAudioPriority.AMBIENCE
import io.github.a91453.railwaygame.CorridorAudioPriority.CABIN_CHIME
import io.github.a91453.railwaygame.CorridorAudioPriority.DEPARTURE_MELODY
import io.github.a91453.railwaygame.CorridorAudioPriority.SAFETY_ALARM
import io.github.a91453.railwaygame.CorridorAudioPriority.STATION_ANNOUNCEMENT
import io.github.a91453.railwaygame.CorridorCameraPerspective.AERIAL_OVERVIEW
import io.github.a91453.railwaygame.CorridorCameraPerspective.CAB_INTERIOR
import io.github.a91453.railwaygame.CorridorCameraPerspective.EXTERIOR_TRACKSIDE
import io.github.a91453.railwaygame.CorridorCameraPerspective.PASSENGER_SALOON
import io.github.a91453.railwaygame.CorridorRailSystemKind.SHINKANSEN
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.BALLAST_OPEN
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.LONG_TUNNEL
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.SLAB_VIADUCT
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.STEEL_TRUSS_BRIDGE
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.STREET_TRAMWAY
import io.github.a91453.railwaygame.CorridorTrackAcousticSurface.UNDERGROUND_METRO
import io.github.a91453.railwaygame.JapanCorridorRegionID.FUKUOKA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_HOKURIKU
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_KANSAI
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_NAGOYA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_SANYO
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_TOKYO
import io.github.a91453.railwaygame.JapanCorridorRegionID.TAIWAN
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.JapanCorridorAudioEngine as Engine
import io.github.a91453.railwaygame.JapanCorridorAudioSpec as Spec

/**
 * Decision 2094: Android 1:1 port of iOS decision 1495 (`JapanCorridorAudioSpec`
 * and `JapanCorridorAudioEngine`).
 *
 * Part 1 mirrors every test of `Tests/GamePresentationTests/JapanCorridorAudioTests.swift`
 * by name and assertion; Part 2 checks extreme inputs and Kotlin-side contracts;
 * Part 3 reads the Swift source files directly and holds every enum, struct,
 * constant, soundscape table, melody row, portal and formula to iOS with zero drift.
 */
class JapanCorridorAudioEngineTest {
    private val speeds = (0..300).toList()
    private val weathers = listOf(0, 250, 500, 750, 1_000)

    private fun mix(
        surface: CorridorTrackAcousticSurface,
        speed: Int,
        camera: CorridorCameraPerspective,
        weather: Int = 0,
    ): CorridorAudioMixFrame =
        Engine.evaluateMix(
            surface = surface,
            speedKmh = speed,
            cameraPerspective = camera,
            weatherHazardLevel = weather,
        )

    // region Part 1: iOS's own tests (`JapanCorridorAudioTests.swift`)

    @Test
    fun sixStructuresAndFourCameras() {
        assertEquals(
            listOf(BALLAST_OPEN, SLAB_VIADUCT, STEEL_TRUSS_BRIDGE, LONG_TUNNEL, UNDERGROUND_METRO, STREET_TRAMWAY),
            CorridorTrackAcousticSurface.entries,
        )
        assertEquals(
            listOf(EXTERIOR_TRACKSIDE, AERIAL_OVERVIEW, CAB_INTERIOR, PASSENGER_SALOON),
            CorridorCameraPerspective.entries,
        )
        assertEquals(
            listOf(LONG_TUNNEL, UNDERGROUND_METRO),
            CorridorTrackAcousticSurface.entries.filter { !it.isOpenAir },
        )
        assertEquals(
            listOf(CAB_INTERIOR, PASSENGER_SALOON),
            CorridorCameraPerspective.entries.filter { it.isInsideTrain },
        )
        for (surface in CorridorTrackAcousticSurface.entries) {
            val profile = surface.profile
            assertTrue("$surface", profile.referenceSpeedKmh > profile.windOnsetKmh)
            assertTrue("$surface", profile.rollingFloorPerMille <= profile.rollingFullPerMille)
            assertTrue("$surface", profile.motorIdlePerMille <= profile.motorFullPerMille)
            for (value in listOf(
                profile.rollingFloorPerMille, profile.rollingFullPerMille, profile.windFullPerMille,
                profile.bridgeResonanceFullPerMille, profile.reverbPerMille, profile.ambientCityPerMille,
                profile.motorIdlePerMille, profile.motorFullPerMille,
            )) {
                assertTrue("$surface", value in Spec.PER_MILLE_RANGE)
            }
        }
        assertEquals(1_000, EXTERIOR_TRACKSIDE.transmission.lowPassPerMille)
    }

    @Test
    fun standingStillMakesNoRunningNoise() {
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (camera in CorridorCameraPerspective.entries) {
                for (weather in weathers) {
                    for (speed in listOf(0, -1, -300)) {
                        val frame = mix(surface, speed, camera, weather = weather)
                        val at = "$surface $camera $weather $speed"
                        assertEquals(at, 0, frame.rollingNoiseGainPerMille)
                        assertEquals(at, 0, frame.bridgeResonancePerMille)
                        assertEquals(at, 0, frame.windRushGainPerMille)
                    }
                }
            }
        }
    }

    @Test
    fun wheelsAndWindNeverFallAsTheTrainSpeedsUp() {
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (camera in CorridorCameraPerspective.entries) {
                for (weather in weathers) {
                    var previous = mix(surface, 0, camera, weather = weather)
                    for (speed in speeds.drop(1)) {
                        val frame = mix(surface, speed, camera, weather = weather)
                        val at = "$surface $camera $weather $speed km/h"
                        assertTrue(at, frame.rollingNoiseGainPerMille >= previous.rollingNoiseGainPerMille)
                        assertTrue(at, frame.windRushGainPerMille >= previous.windRushGainPerMille)
                        assertTrue(at, frame.bridgeResonancePerMille >= previous.bridgeResonancePerMille)
                        assertTrue(at, frame.motorTractionGainPerMille >= previous.motorTractionGainPerMille)
                        previous = frame
                    }
                    assertTrue("$surface $camera", mix(surface, 1, camera, weather = weather).rollingNoiseGainPerMille > 0)
                }
            }
        }
    }

    @Test
    fun insideTheTrainTheHighNotesAreCut() {
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (weather in weathers) {
                for (speed in 0..300 step 10) {
                    val outside = mix(surface, speed, EXTERIOR_TRACKSIDE, weather = weather).lowPassCutoffHz
                    for (camera in CorridorCameraPerspective.entries.filter { it.isInsideTrain }) {
                        assertTrue(
                            "$surface $camera $weather $speed",
                            mix(surface, speed, camera, weather = weather).lowPassCutoffHz < outside,
                        )
                    }
                    assertTrue(
                        "$surface",
                        mix(surface, speed, PASSENGER_SALOON, weather = weather).lowPassCutoffHz <
                            mix(surface, speed, CAB_INTERIOR, weather = weather).lowPassCutoffHz,
                    )
                }
            }
        }
    }

    @Test
    fun aLongTunnelReverberatesMostAndHearsNoCity() {
        for (camera in CorridorCameraPerspective.entries) {
            for (weather in weathers) {
                for (speed in 0..300 step 5) {
                    val tunnel = mix(LONG_TUNNEL, speed, camera, weather = weather)
                    assertEquals("$camera $weather $speed", 0, tunnel.ambientCityGainPerMille)
                    for (surface in CorridorTrackAcousticSurface.entries) {
                        if (surface == LONG_TUNNEL) continue
                        assertTrue(
                            "$surface $camera $weather $speed",
                            tunnel.tunnelReverbPerMille > mix(surface, speed, camera, weather = weather).tunnelReverbPerMille,
                        )
                    }
                    for (surface in CorridorTrackAcousticSurface.entries.filter { it.isOpenAir }) {
                        assertTrue("$surface $camera", mix(surface, speed, camera, weather = weather).ambientCityGainPerMille > 0)
                    }
                }
            }
        }
    }

    @Test
    fun onlyBridgesAndViaductsRing() {
        for (camera in CorridorCameraPerspective.entries) {
            for (speed in 10..300 step 10) {
                val truss = mix(STEEL_TRUSS_BRIDGE, speed, camera).bridgeResonancePerMille
                assertTrue("$camera $speed", truss > mix(SLAB_VIADUCT, speed, camera).bridgeResonancePerMille)
                for (surface in listOf(BALLAST_OPEN, LONG_TUNNEL, UNDERGROUND_METRO, STREET_TRAMWAY)) {
                    assertEquals("$surface $camera $speed", 0, mix(surface, speed, camera).bridgeResonancePerMille)
                }
            }
        }
    }

    @Test
    fun theWeatherIsHeardOnlyInTheOpen() {
        for (camera in CorridorCameraPerspective.entries) {
            for (surface in CorridorTrackAcousticSurface.entries.filter { !it.isOpenAir }) {
                assertEquals("$surface $camera", mix(surface, 200, camera), mix(surface, 200, camera, weather = 1_000))
            }
            val calm = mix(BALLAST_OPEN, 100, camera)
            val storm = mix(BALLAST_OPEN, 100, camera, weather = 1_000)
            assertTrue("$camera", storm.windRushGainPerMille > calm.windRushGainPerMille)
            assertTrue("$camera", storm.ambientCityGainPerMille < calm.ambientCityGainPerMille)
            assertTrue("$camera", storm.lowPassCutoffHz < calm.lowPassCutoffHz)
        }
    }

    @Test
    fun inputsOutOfRangeAreHeldToIt() {
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (camera in CorridorCameraPerspective.entries) {
                assertEquals("$surface", mix(surface, Spec.SPEED_CEILING_KMH, camera), mix(surface, 900, camera))
                assertEquals("$surface", mix(surface, 120, camera, weather = 0), mix(surface, 120, camera, weather = -40))
                assertEquals("$surface", mix(surface, 120, camera, weather = 1_000), mix(surface, 120, camera, weather = 9_000))
            }
        }
    }

    @Test
    fun twoFramesWorkedOutByHand() {
        assertEquals(
            CorridorAudioMixFrame.create(
                rollingNoiseGainPerMille = 820,
                motorTractionGainPerMille = 448,
                bridgeResonancePerMille = 0,
                tunnelReverbPerMille = 60,
                lowPassCutoffHz = 16_000,
                windRushGainPerMille = 520,
                ambientCityGainPerMille = 480,
            ),
            mix(BALLAST_OPEN, 130, EXTERIOR_TRACKSIDE),
        )
        assertEquals(
            CorridorAudioMixFrame.create(
                rollingNoiseGainPerMille = 394,
                motorTractionGainPerMille = 630,
                bridgeResonancePerMille = 0,
                tunnelReverbPerMille = 368,
                lowPassCutoffHz = 2_790,
                windRushGainPerMille = 294,
                ambientCityGainPerMille = 0,
            ),
            mix(LONG_TUNNEL, 300, CAB_INTERIOR, weather = 700),
        )
    }

    @Test
    fun theSameInputsGiveTheSameMix() {
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (camera in CorridorCameraPerspective.entries) {
                for (speed in 0..300 step 37) {
                    assertEquals(mix(surface, speed, camera, weather = 333), mix(surface, speed, camera, weather = 333))
                }
            }
        }
    }

    @Test
    fun theTunnelPortalsPulse() {
        for (camera in CorridorCameraPerspective.entries) {
            assertEquals(0, Engine.tunnelEntryPulsePerMille(LONG_TUNNEL, 120, camera))
            var previous = 0
            for (speed in 121..300) {
                val pulse = Engine.tunnelEntryPulsePerMille(LONG_TUNNEL, speed, camera)
                assertTrue("$camera $speed", pulse >= previous)
                previous = pulse
            }
            assertTrue("$camera", previous > 0)
            for (surface in CorridorTrackAcousticSurface.entries) {
                if (surface == LONG_TUNNEL) continue
                assertEquals(0, Engine.tunnelEntryPulsePerMille(surface, 300, camera))
            }
        }
        assertEquals(1_000, Engine.tunnelEntryPulsePerMille(LONG_TUNNEL, 300, EXTERIOR_TRACKSIDE))
    }

    @Test
    fun railJointsAndTramGongKeepTime() {
        assertEquals(1_000, Engine.rhythmIntervalMilliseconds(BALLAST_OPEN, 90))
        assertEquals(750, Engine.rhythmIntervalMilliseconds(BALLAST_OPEN, 120))
        assertEquals(1_000, Engine.rhythmIntervalMilliseconds(STREET_TRAMWAY, 20))
        assertEquals(800, Engine.rhythmIntervalMilliseconds(STREET_TRAMWAY, 80))
        for (surface in CorridorTrackAcousticSurface.entries) {
            assertNull("$surface", Engine.rhythmIntervalMilliseconds(surface, 0))
        }
        for (surface in listOf(SLAB_VIADUCT, STEEL_TRUSS_BRIDGE, LONG_TUNNEL, UNDERGROUND_METRO)) {
            assertNull("$surface", Engine.rhythmIntervalMilliseconds(surface, 200))
        }
    }

    @Test
    fun everyRegionHasItsOwnShortOriginalMelodies() {
        assertEquals(listOf(JP_TOKYO, JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA), Spec.regions)
        assertTrue(Spec.regions.all { it.isJapanRegion })
        val assignments = Spec.assignments
        assertEquals(Spec.regions.size * CorridorRailSystemKind.entries.size, assignments.size)
        for (region in Spec.regions) {
            val own = assignments.filter { it.region == region }
            assertEquals("$region", CorridorRailSystemKind.entries, own.map { it.system })
            assertEquals("no two of $region's railways share a style", own.size, own.map { it.tonalStyle }.toSet().size)
            for (system in CorridorRailSystemKind.entries) {
                assertEquals(system, Spec.assignment(region, system)?.system)
            }
        }
        for (assignment in assignments) {
            assertTrue(assignment.melodyID, assignment.melodyID.startsWith("orig-"))
            assertTrue(assignment.melodyID, Spec.isOriginalMelodyID(assignment.melodyID))
            assertTrue(assignment.melodyID, assignment.maxPlaySeconds in 1..12)
            assertTrue(assignment.melodyID, assignment.rootPitch in OriginalChimeAssignment.ROOT_PITCH_RANGE)
            assertTrue(assignment.melodyID, assignment.tempoBPM in OriginalChimeAssignment.TEMPO_RANGE)
            assertEquals(DEPARTURE_MELODY, assignment.priority)
        }
        assertEquals(assignments.size, assignments.map { it.melodyID }.toSet().size)
        assertEquals(assignments.size, assignments.map { it.seedKey }.toSet().size)
        val shinkansen = assignments.filter { it.system == SHINKANSEN }
        assertEquals(
            "each region's Shinkansen sounds unlike the next",
            Spec.regions.size,
            shinkansen.map { it.tonalStyle }.toSet().size,
        )
        assertEquals("orig-jp-tokyo-shinkansen", Spec.assignment(JP_TOKYO, SHINKANSEN)?.melodyID)
        assertNull(Spec.assignment(TAIWAN, SHINKANSEN))
        assertNull(Spec.assignment(JP_HOKURIKU, SHINKANSEN))
        assertEquals(0x811C_9DC5u, Spec.seedKey(""))
    }

    @Test
    fun aCabinChimeGreetsEachRegionAcrossEachPortal() {
        val portals = Spec.corridorPortals
        assertEquals(
            listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east"),
            portals.map { it.id },
        )
        val chimes = Spec.crossRegionCabinChimes
        assertEquals(portals.size * 2, chimes.size)
        for (portal in portals) {
            val entered = chimes.filter { it.portalID == portal.id }.map { it.enteringRegion }
            assertEquals(portal.id, listOf(portal.toRegion, portal.fromRegion), entered)
        }
        for (chime in chimes) {
            assertTrue(chime.melodyID, Spec.isOriginalMelodyID(chime.melodyID))
            assertTrue(chime.melodyID, chime.maxPlaySeconds <= Spec.MAX_MELODY_SECONDS)
            assertEquals(CABIN_CHIME, chime.priority)
            assertEquals(Spec.assignment(chime.enteringRegion, SHINKANSEN)?.tonalStyle, chime.tonalStyle)
        }
        assertEquals(chimes.size, chimes.map { it.melodyID }.toSet().size)
        val melodies = Spec.assignments.map { it.melodyID }.toSet()
        assertTrue(chimes.all { it.melodyID !in melodies })
    }

    @Test
    fun louderSoundsTurnQuieterOnesDownInOrder() {
        assertEquals(
            listOf(AMBIENCE, DEPARTURE_MELODY, CABIN_CHIME, STATION_ANNOUNCEMENT, SAFETY_ALARM),
            CorridorAudioPriority.entries.sorted(),
        )
        for (priority in CorridorAudioPriority.entries) {
            assertEquals(1_000, Engine.duckingGainPerMille(priority, emptyList()))
            assertEquals(1_000, Engine.duckingGainPerMille(priority, listOf(priority)))
            var previous = 1_000
            for (louder in CorridorAudioPriority.entries.filter { it > priority }) {
                val gain = Engine.duckingGainPerMille(priority, listOf(louder))
                assertTrue("$priority under $louder", gain < previous)
                previous = gain
            }
            for (quieter in CorridorAudioPriority.entries.filter { it < priority }) {
                assertEquals(1_000, Engine.duckingGainPerMille(priority, listOf(quieter)))
            }
        }
        assertEquals(1_000, Engine.duckingGainPerMille(SAFETY_ALARM, CorridorAudioPriority.entries))
        assertEquals(60, Engine.duckingGainPerMille(AMBIENCE, listOf(DEPARTURE_MELODY, SAFETY_ALARM)))
        assertEquals(500, Engine.duckingGainPerMille(DEPARTURE_MELODY, listOf(CABIN_CHIME)))
        assertEquals(
            listOf(SAFETY_ALARM, STATION_ANNOUNCEMENT, CABIN_CHIME, DEPARTURE_MELODY, AMBIENCE, AMBIENCE),
            Engine.mixOrder(listOf(AMBIENCE, DEPARTURE_MELODY, SAFETY_ALARM, STATION_ANNOUNCEMENT, CABIN_CHIME, AMBIENCE)),
        )
    }

    /** Android does not serialize these frames; verifies value equality and recreation via [CorridorAudioMixFrame.create] and [OriginalChimeAssignment.create]. */
    @Test
    fun framesAndMelodiesReadBackAsWritten() {
        val frames = CorridorTrackAcousticSurface.entries.flatMap { surface ->
            CorridorCameraPerspective.entries.map { mix(surface, 180, it, weather = 400) }
        }
        assertEquals(
            frames,
            frames.map {
                CorridorAudioMixFrame.create(
                    it.rollingNoiseGainPerMille, it.motorTractionGainPerMille, it.bridgeResonancePerMille,
                    it.tunnelReverbPerMille, it.lowPassCutoffHz, it.windRushGainPerMille, it.ambientCityGainPerMille,
                )
            },
        )
        assertEquals(
            Spec.assignments,
            Spec.assignments.map {
                OriginalChimeAssignment.create(
                    it.region, it.system, it.melodyID, it.tonalStyle, it.rootPitch, it.tempoBPM, it.maxPlaySeconds,
                )
            },
        )
    }

    @Test
    fun outOfShapeDataIsRefused() {
        val goodFrame = CorridorAudioMixFrame.create(1, 2, 3, 4, 5_000, 5, 6)
        assertEquals(CorridorAudioMixFrame(1, 2, 3, 4, 5_000, 5, 6), goodFrame)
        assertNull(CorridorAudioMixFrame.create(1_001, 2, 3, 4, 5_000, 5, 6))
        assertNull(CorridorAudioMixFrame.create(1, 2, 3, 4, 5_000, -1, 6))
        assertNull(CorridorAudioMixFrame.create(1, 2, 3, 4, 30_000, 5, 6))
        assertNull(CorridorAudioMixFrame.create(0, 0, 0, 0, 100, 0, 0))
        assertThrows(IllegalArgumentException::class.java) {
            CorridorAudioMixFrame(1_001, 2, 3, 4, 5_000, 5, 6)
        }

        val goodMelody = OriginalChimeAssignment.create(
            JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 12,
        )
        assertEquals(
            OriginalChimeAssignment(JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 12),
            goodMelody,
        )
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 13))
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 0))
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "station-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 12))
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "orig-Test", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 12))
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 30, 120, 12))
        assertNull(OriginalChimeAssignment.create(JP_TOKYO, SHINKANSEN, "orig-test-melody", ChimeTonalStyle.MAJOR_BRIGHT, 72, 200, 12))
        assertNull(JapanCorridorRegionID.fromRawValue("jp-nowhere"))
        assertFalse(Spec.isOriginalMelodyID("orig-"))
        assertFalse(Spec.isOriginalMelodyID("orig-東京"))
        assertThrows(IllegalArgumentException::class.java) {
            OriginalChimeAssignment(JP_TOKYO, SHINKANSEN, "orig-Test", ChimeTonalStyle.MAJOR_BRIGHT, 72, 120, 12)
        }
    }

    // endregion

    // region Part 2: Extreme bounds and FNV-1a verification

    @Test
    fun extremeInputsNeverOverflowOrLeaveRange() {
        val extreme = listOf(Int.MIN_VALUE, -1_000_000, -1, 0, 1, 120, 300, 360, 1_000_000, Int.MAX_VALUE)
        for (surface in CorridorTrackAcousticSurface.entries) {
            for (camera in CorridorCameraPerspective.entries) {
                for (speed in extreme) {
                    for (weather in extreme) {
                        val frame = mix(surface, speed, camera, weather = weather)
                        assertTrue(frame.rollingNoiseGainPerMille in Spec.PER_MILLE_RANGE)
                        assertTrue(frame.motorTractionGainPerMille in Spec.PER_MILLE_RANGE)
                        assertTrue(frame.bridgeResonancePerMille in Spec.PER_MILLE_RANGE)
                        assertTrue(frame.tunnelReverbPerMille in Spec.PER_MILLE_RANGE)
                        assertTrue(frame.lowPassCutoffHz in CorridorAudioMixFrame.LOW_PASS_RANGE)
                        assertTrue(frame.windRushGainPerMille in Spec.PER_MILLE_RANGE)
                        assertTrue(frame.ambientCityGainPerMille in Spec.PER_MILLE_RANGE)
                    }
                    assertTrue(Engine.tunnelEntryPulsePerMille(surface, speed, camera) in Spec.PER_MILLE_RANGE)
                }
            }
        }
        assertEquals(mix(BALLAST_OPEN, 0, EXTERIOR_TRACKSIDE), mix(BALLAST_OPEN, Int.MIN_VALUE, EXTERIOR_TRACKSIDE))
        assertEquals(mix(BALLAST_OPEN, Spec.SPEED_CEILING_KMH, EXTERIOR_TRACKSIDE), mix(BALLAST_OPEN, Int.MAX_VALUE, EXTERIOR_TRACKSIDE))
        assertEquals(
            Engine.rhythmIntervalMilliseconds(BALLAST_OPEN, Spec.SPEED_CEILING_KMH),
            Engine.rhythmIntervalMilliseconds(BALLAST_OPEN, Int.MAX_VALUE),
        )
        assertNull(Engine.rhythmIntervalMilliseconds(BALLAST_OPEN, Int.MIN_VALUE))
    }

    @Test
    fun seedKeyMatchesStandardFnv1a32IncludingUtf8() {
        // Known FNV-1a 32-bit test vectors (ASCII and multi-byte UTF-8).
        assertEquals(0x811C_9DC5u, Spec.seedKey(""))
        assertEquals(0xE40C_292Cu, Spec.seedKey("a"))
        assertEquals(0xBF9C_F968u, Spec.seedKey("foobar"))
        assertEquals(0xAAFA_8591u, Spec.seedKey("orig-jp-tokyo-shinkansen"))
        assertEquals(0x68DE_A76Fu, Spec.seedKey("東京"))
        // Multi-byte UTF-8: bytes >= 0x80 must be zero-extended, not sign-extended.
        val bytes = "東京".encodeToByteArray()
        assertTrue(bytes.any { it < 0 })
        var expected = 0x811C_9DC5u
        for (b in bytes) {
            expected = (expected xor (b.toInt() and 0xFF).toUInt()) * 0x0100_0193u
        }
        assertEquals(expected, Spec.seedKey("東京"))
    }

    // endregion

    // region Part 3: Held directly to Swift source files (zero drift)

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val specSwift = repository("Sources/GamePresentation/JapanCorridorAudioSpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/JapanCorridorAudioEngine.swift")
    private val iosTestsSwift = repository("Tests/GamePresentationTests/JapanCorridorAudioTests.swift")
    private val multiRegionSwift = repository("Sources/GameCore/World/MultiRegionContracts.swift")

    private fun stripSwift(text: String): String =
        text.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }

    private fun fnv64(text: String): String {
        var digest = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return digest.toString(16)
    }

    private fun upper(name: String): String =
        name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").replace('-', '_').uppercase()

    private fun intValue(text: String): Int = text.replace("_", "").toInt()

    private fun swiftCaseName(rawValue: String): String =
        rawValue.replace(Regex("-([a-z])")) { it.groupValues[1].uppercase() }

    @Test
    fun everyIosAudioTestIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTestsSwift).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(17, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it !in here })
    }

    @Test
    fun regionIdAndJapanPortalsMatchMultiRegionContracts() {
        val regionBlock = Regex("""(?ms)^public enum RegionID\b.*?^}""").find(multiRegionSwift)!!.value
        val cases = all("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""", regionBlock)
            .map { (name, raw) -> name to (raw.ifEmpty { name }) }
        assertEquals(
            cases.map { (name, raw) -> upper(name) to raw },
            JapanCorridorRegionID.entries.map { it.name to it.rawValue },
        )

        val japanSwitch = Regex("""(?s)var isJapanRegion: Bool \{(.*?)\n {4}}""").find(regionBlock)!!.groupValues[1]
        val openSwitch = Regex("""(?s)var isOpenForGameplay: Bool \{(.*?)\n {4}}""").find(regionBlock)!!.groupValues[1]
        val nonJapan = all("""\.(\w+)""", japanSwitch.lines().first { ": false" in it }).map { it[0] }.toSet()
        val openCases = all("""\.(\w+)""", openSwitch.lines().first { ": true" in it }).map { it[0] }.toSet()
        for (region in JapanCorridorRegionID.entries) {
            val swiftCase = swiftCaseName(region.rawValue)
            assertEquals(region.name, swiftCase !in nonJapan, region.isJapanRegion)
            assertEquals(region.name, swiftCase in openCases, region.isOpenForGameplay)
        }

        val portalPattern = Regex(
            """(?s)portal\("([^"]+)", \.(\w+), \.(\w+), [\d_]+, [\d_]+, heading: (\d+),\s*\[([^\]]*)\], tunnel: (nil|"[^"]+"), kmh: (\d+)\)""",
        )
        val iosPortals = portalPattern.findAll(multiRegionSwift).map { match ->
            val (id, fromCase, toCase, heading, systemsRaw, tunnelRaw, kmh) = match.destructured
            val systems = all(""""([^"]+)"""", systemsRaw).map { it[0] }
            val tunnel = if (tunnelRaw == "nil") null else tunnelRaw.removeSurrounding("\"")
            JapanCorridorBorderPortalSpec(
                id = id,
                fromRegion = JapanCorridorRegionID.entries.first { swiftCaseName(it.rawValue) == fromCase },
                toRegion = JapanCorridorRegionID.entries.first { swiftCaseName(it.rawValue) == toCase },
                headingDegrees = heading.toInt(),
                systemIDs = systems,
                tunnelSectionID = tunnel,
                handoverSpeedLimitKmh = kmh.toLong(),
            )
        }.toList()
        assertEquals(5, iosPortals.size)
        assertEquals(iosPortals, JapanCorridorBorderPortalCatalog.japan)
    }

    @Test
    fun allAudioEnumsMatchSwiftOrderAndRawValues() {
        fun parseStringEnum(name: String): List<Pair<String, String>> {
            val block = Regex("""(?ms)^public enum $name: String,.*?^}""").find(specSwift)!!.value
            return all("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""", block)
                .map { (caseName, raw) -> upper(caseName) to (raw.ifEmpty { caseName }) }
        }
        assertEquals(
            parseStringEnum("TrackAcousticSurface"),
            CorridorTrackAcousticSurface.entries.map { it.name to it.rawValue },
        )
        assertEquals(
            parseStringEnum("CorridorCameraPerspective"),
            CorridorCameraPerspective.entries.map { it.name to it.rawValue },
        )
        assertEquals(
            parseStringEnum("CorridorRailSystemKind"),
            CorridorRailSystemKind.entries.map { it.name to it.rawValue },
        )
        assertEquals(
            parseStringEnum("ChimeTonalStyle"),
            ChimeTonalStyle.entries.map { it.name to it.rawValue },
        )

        val priorityBlock = Regex("""(?ms)^public enum CorridorAudioPriority: Int,.*?^}""").find(specSwift)!!.value
        val iosPriorities = all("""(?m)^ {4}case (\w+) = (\d+)$""", priorityBlock)
            .map { (name, value) -> upper(name) to value.toInt() }
        assertEquals(iosPriorities, CorridorAudioPriority.entries.map { it.name to it.rawValue })
    }

    @Test
    fun allAudioConstantsAndTablesMatchSwiftSource() {
        fun parseConst(name: String, source: String): Int =
            intValue(Regex("""public static let $name = ([\d_]+)""").find(source)!!.groupValues[1])

        fun parseRange(name: String, source: String): IntRange {
            val match = Regex("""public static let $name: ClosedRange<Int> = ([\d_]+)\.\.\.([\d_]+)""").find(source)!!
            return intValue(match.groupValues[1])..intValue(match.groupValues[2])
        }

        assertEquals(parseRange("lowPassRange", specSwift), CorridorAudioMixFrame.LOW_PASS_RANGE)
        assertEquals(parseRange("rootPitchRange", specSwift), OriginalChimeAssignment.ROOT_PITCH_RANGE)
        assertEquals(parseRange("tempoRange", specSwift), OriginalChimeAssignment.TEMPO_RANGE)
        assertEquals(parseRange("perMilleRange", specSwift), Spec.PER_MILLE_RANGE)
        assertEquals(parseConst("maxMelodySeconds", specSwift), Spec.MAX_MELODY_SECONDS)
        assertEquals(parseConst("cabinChimeSeconds", specSwift), Spec.CABIN_CHIME_SECONDS)
        assertEquals(parseConst("speedCeilingKmh", specSwift), Spec.SPEED_CEILING_KMH)
        assertEquals(parseConst("tunnelPulseOnsetKmh", engineSwift), Engine.TUNNEL_PULSE_ONSET_KMH)

        val duckingRaw = Regex("""public static let duckingTable: \[Int] = \[([^\]]+)]""").find(engineSwift)!!.groupValues[1]
        assertEquals(all("""([\d_]+)""", duckingRaw).map { intValue(it[0]) }, Engine.duckingTable)

        val regionsRaw = Regex("""public static let regions: \[RegionID] = \[([^\]]+)]""").find(specSwift)!!.groupValues[1]
        assertEquals(
            all("""\.(\w+)""", regionsRaw).map { it[0] },
            Spec.regions.map { swiftCaseName(it.rawValue) },
        )

        // TrackAcousticProfile table (6 rows × 11 fields)
        val profileRows = all("""(?s)case \.(\w+):\s*TrackAcousticProfile\(([^)]+)\)""", specSwift)
        assertEquals(6, profileRows.size)
        for ((surfaceCase, args) in profileRows) {
            val fields = all("""(\w+): ([\d_]+)""", args).associate { it[0] to intValue(it[1]) }
            val surface = CorridorTrackAcousticSurface.fromRawValue(surfaceCase)!!
            val p = surface.profile
            assertEquals(
                surfaceCase,
                mapOf(
                    "rollingFloorPerMille" to p.rollingFloorPerMille,
                    "rollingFullPerMille" to p.rollingFullPerMille,
                    "referenceSpeedKmh" to p.referenceSpeedKmh,
                    "windOnsetKmh" to p.windOnsetKmh,
                    "windFullPerMille" to p.windFullPerMille,
                    "bridgeResonanceFullPerMille" to p.bridgeResonanceFullPerMille,
                    "reverbPerMille" to p.reverbPerMille,
                    "ambientCityPerMille" to p.ambientCityPerMille,
                    "lowPassCutoffHz" to p.lowPassCutoffHz,
                    "motorIdlePerMille" to p.motorIdlePerMille,
                    "motorFullPerMille" to p.motorFullPerMille,
                ),
                fields,
            )
        }

        // CorridorPerspectiveTransmission table (4 rows × 8 fields)
        val cameraRows = all("""(?s)case \.(\w+):\s*CorridorPerspectiveTransmission\(([^)]+)\)""", specSwift)
        assertEquals(4, cameraRows.size)
        for ((cameraCase, args) in cameraRows) {
            val fields = all("""(\w+): ([\d_]+)""", args).associate { it[0] to intValue(it[1]) }
            val camera = CorridorCameraPerspective.fromRawValue(cameraCase)!!
            val t = camera.transmission
            assertEquals(
                cameraCase,
                mapOf(
                    "rollingPerMille" to t.rollingPerMille,
                    "motorPerMille" to t.motorPerMille,
                    "bridgePerMille" to t.bridgePerMille,
                    "reverbPerMille" to t.reverbPerMille,
                    "windPerMille" to t.windPerMille,
                    "ambientPerMille" to t.ambientPerMille,
                    "lowPassPerMille" to t.lowPassPerMille,
                    "tunnelPulsePerMille" to t.tunnelPulsePerMille,
                ),
                fields,
            )
        }

        // 25 departure melody assignments
        val assignmentRows = all(
            """assignment\(\.(\w+), \.(\w+), \.(\w+), root: (\d+), bpm: (\d+), seconds: (\d+)\)""",
            specSwift,
        )
        assertEquals(25, assignmentRows.size)
        assertEquals(
            assignmentRows,
            Spec.assignments.map {
                listOf(
                    swiftCaseName(it.region.rawValue),
                    swiftCaseName(it.system.rawValue),
                    it.tonalStyle.rawValue,
                    "${it.rootPitch}",
                    "${it.tempoBPM}",
                    "${it.maxPlaySeconds}",
                )
            },
        )
    }

    @Test
    fun allAudioStructsAndEngineFunctionsMatchSwift() {
        val structs = all("""(?ms)^public struct (\w+):[^{]*\{(.*?)^}""", specSwift)
        assertEquals(5, structs.size)
        for ((name, body) in structs) {
            val swiftFields = all("""(?m)^ {4}public let (\w+):""", body).map { it[0] }
            val kotlinFields = Class.forName("${javaClass.packageName}.$name").declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(name, swiftFields, kotlinFields)
        }

        val iosEngineFunctions = all("""(?m)^ {4}public static func (\w+)""", engineSwift).map { it[0] }.sorted()
        val kotlinEngineFunctions = Engine::class.java.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name && !it.name.startsWith("get") }
            .map { it.name.substringBefore("-") }
            .sorted()
        assertEquals(iosEngineFunctions, kotlinEngineFunctions)
    }

    /**
     * Drift lock on iOS's Swift sources (comments and whitespace stripped).
     * Red when iOS changes a rule: port the change to Kotlin first, then update these digests.
     */
    @Test
    fun swiftAudioSourcesAreTheOnesPorted() {
        assertEquals("JapanCorridorAudioSpec.swift", IOS_AUDIO_SPEC_DIGEST, fnv64(stripSwift(specSwift)))
        assertEquals("JapanCorridorAudioEngine.swift", IOS_AUDIO_ENGINE_DIGEST, fnv64(stripSwift(engineSwift)))
    }

    @Test
    fun kotlinAudioFilesAreWholeNumberPureKotlin() {
        for (file in listOf("JapanCorridorAudioSpec.kt", "JapanCorridorAudioEngine.kt")) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex("//.*"), "")
            assertFalse(file, Regex("""\b(Double|Float)\b""").containsMatchIn(code))
            assertFalse(file, Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
            assertFalse(file, Regex("""(?<![.\w])\d[\d_]*\.\d""").containsMatchIn(code))
        }
    }

    // endregion

    private companion object {
        const val IOS_AUDIO_SPEC_DIGEST = "23d814d7d1680ede"
        const val IOS_AUDIO_ENGINE_DIGEST = "30b8129f7aa85ddc"
    }
}
