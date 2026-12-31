package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2159: the six railway & melody rule engines against GameCore's
 * `MelodyShareCode`, `PlayerMelody`, `MountainTrack`, `KeepLeft`,
 * `LineBlockReason` and `LineDispatchHold`: unmodified Swift source SHA-256
 * locks, constant checks, whole-number guards, and cross-platform golden
 * test vectors.
 */
class MelodyAndLineRulesTest {
    private fun swiftSource(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$name").readText()

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    /** Official melody 1's tune with a chord at the end (matching `PlayerMelodyTests.tune`). */
    private val sampleTune: List<PlayerMelNote> = listOf(
        Triple(79L, 0L, 2L),
        Triple(84L, 2L, 2L),
        Triple(88L, 4L, 2L),
        Triple(93L, 6L, 3L),
        Triple(91L, 9L, 1L),
        Triple(89L, 10L, 2L),
        Triple(88L, 12L, 2L),
        Triple(86L, 14L, 2L),
        Triple(89L, 16L, 2L),
        Triple(84L, 18L, 6L),
        Triple(88L, 18L, 6L),
    ).map { (pitch, start, length) ->
        PlayerMelNote(pitch = pitch, start = start * 480L, length = length * 480L)
    }

    // region Cross-platform source locks, constants and pure-integer guards

    @Test
    fun allSixSwiftSourceFilesMatchPortedLocks() {
        val expected = mapOf(
            "MelodyShareCode.swift" to "f274e8da2eb0a54974ff6ef97da3a58fe9a9417d574dde1d25ed8fae777c2f80",
            "PlayerMelody.swift" to "019e95dbc3409e46b4a12fc4686cb1997de22364b65c028d3a66aea625f2ff5b",
            "MountainTrack.swift" to "2285ee731913945f0133f6db9d715170bb734ddfa294c035427017f2f651cf1c",
            "KeepLeft.swift" to "16b10047537293deb0956ae83531ed3b9fb24dc7d8000f4c2ea470c059345b89",
            "LineBlockReason.swift" to "41e474bd56f583c601a7b1b0a2cc1c486028c418b44325d00d9e88d9c39a0ae2",
            "LineDispatchHold.swift" to "5609ad694d7e956d3143f8ed0bfa4da0c0aaba84222476af0b65db84d9df535e",
        )
        for ((file, expectedHash) in expected) {
            val stripped = swiftSource(file).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals(
                "$file changed: carry the change over to Kotlin, then update this lock",
                expectedHash,
                sha256Hex(stripped),
            )
        }
    }

    @Test
    fun constantsMatchUnmodifiedSwiftSources() {
        val share = swiftSource("MelodyShareCode.swift")
        assertTrue(share.contains("prefix = \"ATL1:\""))
        assertTrue(share.contains("payloadVersion: UInt8 = 1"))
        assertTrue(share.contains("maximumNameBytes = 512"))
        assertEquals("ATL1:", MelodyShareCodeEngine.PREFIX)

        val playerMel = swiftSource("PlayerMelody.swift")
        assertTrue(playerMel.contains("ticksPerBeat = 960"))
        assertTrue(playerMel.contains("length = 4 * 3 * ticksPerBeat"))
        assertTrue(playerMel.contains("step = ticksPerBeat / 4"))
        assertTrue(playerMel.contains("pitches = 72...96"))
        assertTrue(playerMel.contains("maximumNotes = 128"))
        assertTrue(playerMel.contains("maximumMelodies = 16"))
        assertEquals(960L, PlayerMelodyEngine.TICKS_PER_BEAT)
        assertEquals(11_520L, PlayerMelodyEngine.LENGTH)
        assertEquals(240L, PlayerMelodyEngine.STEP)
        assertEquals(72L, PlayerMelodyEngine.MIN_PITCH)
        assertEquals(96L, PlayerMelodyEngine.MAX_PITCH)
        assertEquals(128, PlayerMelodyEngine.MAXIMUM_NOTES)
        assertEquals(16, PlayerMelodyEngine.MAXIMUM_MELODIES)

        val mountain = swiftSource("MountainTrack.swift")
        assertTrue(mountain.contains("levelSpeed: Int64 = 85"))
        assertEquals(85L, MountainTrackEngine.LEVEL_SPEED)

        val keepLeft = swiftSource("KeepLeft.swift")
        assertTrue(keepLeft.contains("keepLeftMargin: Int64 = 3_200"))
        assertTrue(keepLeft.contains("sameWaySlope: Int64 = 256"))
        assertEquals(3_200L, KeepLeftEngine.KEEP_LEFT_MARGIN)
        assertEquals(256L, KeepLeftEngine.SAME_WAY_SLOPE)
    }

    @Test
    fun allSixEnginesAreWholeNumberPureKotlin() {
        val engineFiles = listOf(
            "MelodyShareCodeEngine.kt",
            "PlayerMelodyEngine.kt",
            "MountainTrackEngine.kt",
            "KeepLeftEngine.kt",
            "LineBlockReasonEngine.kt",
            "LineDispatchHoldEngine.kt",
        )
        val floatPattern = Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""")
        for (file in engineFiles) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("(?s)/\\*.*?\\*/"), " ")
                .replace(Regex("//.*"), " ")
            assertEquals(
                "$file must not use floating point",
                emptyList<String>(),
                floatPattern.findAll(code).map { it.value }.toList(),
            )
        }
    }

    // endregion

    // region MelodyShareCode

    @Test
    fun shareCodeMatchesCrossPlatformGoldenVectorAndRoundTrips() {
        val expectedCode =
            "ATL1:AQAM5p2_5Y2X55m86LuKC08AAAPAVAPAA8BYB4ADwF0LQAWgWxDgAeBZEsADwFgWgAPAVhpAA8BZHgADwFQhwAtAWCHAC0A-CEEAA7BF"
        val encoded = MelodyShareCodeEngine.encode(name = "  板南發車  ", notes = sampleTune)
        assertEquals(expectedCode, encoded)

        val wrapped = "\n  ${expectedCode.take(12)}\n${expectedCode.drop(12)}  \n"
        assertEquals(
            MelodyShareDecodeResult.Success(MelodyShareDecoded(name = "板南發車", notes = sampleTune)),
            MelodyShareCodeEngine.decode(wrapped),
        )

        val melody = PlayerMelMelody(id = 1L, name = "\u00A0板南發車\u3000", notes = sampleTune)
        assertEquals(expectedCode, MelodyShareCodeEngine.encode(melody))
    }

    @Test
    fun shareCodeRejectsInvalidFormatsChecksumsVersionsNamesAndMelodies() {
        val code = MelodyShareCodeEngine.encode(name = "  板南發車  ", notes = sampleTune)!!
        val tampered = code.toCharArray().also { chars ->
            chars[8] = if (chars[8] == 'A') 'B' else 'A'
        }.concatToString()
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.CHECKSUM_MISMATCH),
            MelodyShareCodeEngine.decode(tampered),
        )

        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT),
            MelodyShareCodeEngine.decode("hello world"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT),
            MelodyShareCodeEngine.decode("ATL2:abc-12345678"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT),
            MelodyShareCodeEngine.decode("ATL1:AQABQQ-+0000001"),
        )
        // Non-zero trailing padding bits in 2-char base64url block ("AR" has low nibble 1).
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_FORMAT),
            MelodyShareCodeEngine.decode("ATL1:AR-00000000"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.UNSUPPORTED_VERSION),
            MelodyShareCodeEngine.decode("ATL1:AgABQQA-206172C0"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_NAME),
            MelodyShareCodeEngine.decode("ATL1:AQAC__4BSAAAAPA-D1DF37DA"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_NAME),
            MelodyShareCodeEngine.decode("ATL1:AQACIAoBSAAAAPA-9ED34DA0"),
        )
        assertEquals(
            MelodyShareDecodeResult.Failure(MelodyShareDecodeError.INVALID_MELODY),
            MelodyShareCodeEngine.decode("ATL1:AQABQQE8AAAA8A-CB973D59"),
        )
        assertNull(MelodyShareCodeEngine.encode(name = "   ", notes = sampleTune))
        assertNull(
            MelodyShareCodeEngine.encode(
                name = "Bad",
                notes = listOf(PlayerMelNote(pitch = 60L, start = 0L, length = 480L)),
            ),
        )
        assertNull(MelodyShareCodeEngine.encode(name = "a".repeat(513), notes = sampleTune))
        assertNotNull(MelodyShareCodeEngine.encode(name = "a".repeat(512), notes = sampleTune))
    }

    // endregion

    // region PlayerMelody

    @Test
    fun playerMelodyValidationMatchesSwiftBoundaries() {
        assertTrue(PlayerMelodyEngine.isValid(sampleTune))
        assertFalse(PlayerMelodyEngine.isValid(emptyList()))

        val full = (0 until 128).map { idx ->
            PlayerMelNote(pitch = 72L + (idx % 25), start = (idx / 25L) * 240L, length = 240L)
        }
        assertTrue(PlayerMelodyEngine.isValid(full))
        val over = full + PlayerMelNote(pitch = 72L, start = 11_280L, length = 240L)
        assertFalse(PlayerMelodyEngine.isValid(over))

        fun one(pitch: Long, start: Long, length: Long) =
            PlayerMelodyEngine.isValid(listOf(PlayerMelNote(pitch = pitch, start = start, length = length)))

        assertTrue(one(72L, 0L, 240L))
        assertTrue(one(96L, 11_280L, 240L))
        assertFalse(one(71L, 0L, 240L))
        assertFalse(one(97L, 0L, 240L))
        assertFalse(one(84L, -240L, 480L))
        assertFalse(one(84L, 120L, 240L))
        assertFalse(one(84L, 0L, 120L))
        assertFalse(one(84L, 0L, 0L))
        assertFalse(one(84L, 11_280L, 480L))

        val duplicate = listOf(
            PlayerMelNote(pitch = 84L, start = 0L, length = 480L),
            PlayerMelNote(pitch = 84L, start = 0L, length = 960L),
        )
        assertFalse(PlayerMelodyEngine.isValid(duplicate))
        assertFalse(PlayerMelodyEngine.isValid(sampleTune.reversed()))
    }

    @Test
    fun playerMelodyCommandsEnforceLimitsOrderAndWorldInvariants() {
        var world = PlayerMelWorld(
            stations = listOf(
                PlayerMelStation(id = 1L, playerMelody = null, departureMelody = null),
                PlayerMelStation(id = 2L, playerMelody = 1L, departureMelody = null),
            ),
            lines = listOf(
                PlayerMelLine(
                    id = 10L,
                    outboundMelody = PlayerMelAssignedDepartureMelody.Player(1L),
                    inboundMelody = PlayerMelAssignedDepartureMelody.Official(PlayerMelOfficialMelody.E),
                ),
            ),
        )
        val firstRes = PlayerMelodyEngine.addPlayerMelody(world, name = "Mine", notes = sampleTune)
        assertTrue(firstRes is PlayerMelAddResult.Added)
        firstRes as PlayerMelAddResult.Added
        assertEquals(1L, firstRes.melody.id)
        assertNull(PlayerMelodyEngine.problem(firstRes.world))
        world = firstRes.world

        val short = sampleTune.take(3)
        val edited = PlayerMelodyEngine.editPlayerMelody(world, id = 1L, name = "Mine too", notes = short)
        assertTrue(edited is PlayerMelUpdateResult.Changed)
        world = (edited as PlayerMelUpdateResult.Changed).world
        assertEquals("Mine too", PlayerMelodyEngine.playerMelody(world, 1L)?.name)
        assertEquals(short, PlayerMelodyEngine.playerMelody(world, 1L)?.notes)

        val second = PlayerMelodyEngine.addPlayerMelody(world, name = "Other", notes = short) as PlayerMelAddResult.Added
        val removed = PlayerMelodyEngine.removePlayerMelody(second.world, id = 1L) as PlayerMelUpdateResult.Changed
        assertNull(removed.world.stations.first { it.id == 2L }.playerMelody)
        assertNull(removed.world.lines.first().outboundMelody)
        assertEquals(
            PlayerMelAssignedDepartureMelody.Official(PlayerMelOfficialMelody.E),
            removed.world.lines.first().inboundMelody,
        )
        val third = PlayerMelodyEngine.addPlayerMelody(removed.world, name = "Third", notes = short) as PlayerMelAddResult.Added
        assertEquals(3L, third.melody.id)

        // Refusals & precedence
        assertEquals(
            PlayerMelAddResult.Refused(PlayerMelRefusal.InvalidName),
            PlayerMelodyEngine.addPlayerMelody(world, name = " ", notes = sampleTune),
        )
        assertEquals(
            PlayerMelAddResult.Refused(PlayerMelRefusal.InvalidMelody),
            PlayerMelodyEngine.addPlayerMelody(world, name = "X", notes = emptyList()),
        )
        assertEquals(
            PlayerMelUpdateResult.Refused(PlayerMelRefusal.UnknownPlayerMelody(99L)),
            PlayerMelodyEngine.editPlayerMelody(world, id = 99L, name = " ", notes = emptyList()),
        )
        assertEquals(
            PlayerMelUpdateResult.Refused(PlayerMelRefusal.InvalidName),
            PlayerMelodyEngine.editPlayerMelody(world, id = 1L, name = " ", notes = emptyList()),
        )
        assertEquals(
            PlayerMelUpdateResult.Refused(PlayerMelRefusal.UnknownPlayerMelody(99L)),
            PlayerMelodyEngine.removePlayerMelody(world, id = 99L),
        )

        var full = PlayerMelWorld()
        for (idx in 0 until PlayerMelodyEngine.MAXIMUM_MELODIES) {
            full = (PlayerMelodyEngine.addPlayerMelody(full, name = "M$idx", notes = sampleTune) as PlayerMelAddResult.Added).world
        }
        assertEquals(
            PlayerMelAddResult.Refused(PlayerMelRefusal.TooManyMelodies),
            PlayerMelodyEngine.addPlayerMelody(full, name = "One more", notes = sampleTune),
        )
        assertEquals(
            PlayerMelAddResult.Refused(PlayerMelRefusal.IDsExhausted),
            PlayerMelodyEngine.addPlayerMelody(
                PlayerMelWorld(nextPlayerMelodyID = Long.MAX_VALUE),
                name = "Max",
                notes = sampleTune,
            ),
        )
    }

    @Test
    fun playerMelodyJsonAndProblemMatchSwift() {
        val melody = PlayerMelMelody(id = 1L, name = "Mine", notes = sampleTune)
        val encoded = MultiRegionJson.encode(melody)
        assertEquals(melody, PlayerMelMelody.fromJson(MultiRegionJson.parse(encoded)))

        val badName = encoded.replace("\"name\":\"Mine\"", "\"name\":\" \"")
        assertThrows(MultiRegionDecodingException::class.java) {
            PlayerMelMelody.fromJson(MultiRegionJson.parse(badName))
        }
        val badPitch = encoded.replace("\"pitch\":84", "\"pitch\":100")
        assertThrows(MultiRegionDecodingException::class.java) {
            PlayerMelMelody.fromJson(MultiRegionJson.parse(badPitch))
        }

        val official = PlayerMelAssignedDepartureMelody.Official(PlayerMelOfficialMelody.E)
        val player = PlayerMelAssignedDepartureMelody.Player(99L)
        assertEquals("""{"official":"e"}""", MultiRegionJson.encode(official))
        assertEquals("""{"player":99}""", MultiRegionJson.encode(player))
        assertEquals(official, PlayerMelAssignedDepartureMelody.fromJson(MultiRegionJson.parse("""{"official":"e"}""")))
        assertEquals(player, PlayerMelAssignedDepartureMelody.fromJson(MultiRegionJson.parse("""{"player":99}""")))
        assertThrows(MultiRegionDecodingException::class.java) {
            PlayerMelAssignedDepartureMelody.fromJson(MultiRegionJson.parse("{}"))
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            PlayerMelAssignedDepartureMelody.fromJson(MultiRegionJson.parse("""{"official":"a","player":1}"""))
        }

        // Problem checks
        assertNotNull(
            PlayerMelodyEngine.problem(
                PlayerMelWorld(
                    playerMelodies = listOf(melody),
                    nextPlayerMelodyID = 1L,
                ),
            ),
        )
        assertNotNull(
            PlayerMelodyEngine.problem(
                PlayerMelWorld(
                    playerMelodies = listOf(melody),
                    nextPlayerMelodyID = 2L,
                    stations = listOf(
                        PlayerMelStation(id = 1L, playerMelody = 1L, departureMelody = PlayerMelOfficialMelody.A),
                    ),
                ),
            ),
        )
        assertNotNull(
            PlayerMelodyEngine.problem(
                PlayerMelWorld(
                    playerMelodies = listOf(melody),
                    nextPlayerMelodyID = 2L,
                    lines = listOf(
                        PlayerMelLine(id = 1L, outboundMelody = PlayerMelAssignedDepartureMelody.Player(99L)),
                    ),
                ),
            ),
        )
    }

    // endregion

    // region MountainTrack

    @Test
    fun mountainTrackGradeSpeedAndLimitsMatchSwift() {
        assertEquals(85L, MountainTrackEngine.speed(TrackProfileGrade.LEVEL))
        assertEquals(45L, MountainTrackEngine.speed(TrackProfile.MAXIMUM_GRADE))
        assertEquals(35L, MountainTrackEngine.speed(TrackProfileGrade(50L, 1_000L)))
        assertEquals(20L, MountainTrackEngine.speed(TrackProfileGrade(625L, 10_000L)))
        assertEquals(20L, MountainTrackEngine.speed(TrackProfileGrade(-625L, 10_000L)))
        assertEquals(15L, MountainTrackEngine.speed(TrackProfile.MAXIMUM_MOUNTAIN_GRADE))
        assertEquals(CurveSpeedLimitEngine.LOWEST, MountainTrackEngine.speed(TrackProfileGrade(1L, 1L)))
        assertEquals(
            CurveSpeedLimitEngine.LOWEST,
            MountainTrackEngine.speed(TrackProfileGrade(Long.MAX_VALUE / 100L, 1L)),
        )

        val alishanGeom = TrackClearanceGeometry.of(
            start = TrackClearancePoint(6_144L, 2_048L, 0L),
            end = TrackClearancePoint(10_240L, 2_048L, 256L),
        )!!
        assertEquals(TrackProfileGrade(1L, 16L), MountainTrackEngine.steepestGrade(alishanGeom))
        assertEquals(
            listOf(TrackSpeedLimit(start = 0L, end = alishanGeom.length, speed = 20L)),
            MountainTrackEngine.speedLimits(alishanGeom, CurveSpeedCurve.Straight, mountain = true),
        )
        assertEquals(
            emptyList<TrackSpeedLimit>(),
            MountainTrackEngine.speedLimits(alishanGeom, CurveSpeedCurve.Straight, mountain = false),
        )
    }

    @Test
    fun lineRunsOnMountainTrackChecksServicesAndRings() {
        val world = MountainTrkWorld(
            edges = listOf(
                MountainTrkEdge(1L, mountain = false),
                MountainTrkEdge(2L, mountain = true),
                MountainTrkEdge(3L, mountain = false),
            ),
            lines = listOf(
                MountainTrkLine(
                    id = 1L,
                    isRing = false,
                    serviceCount = 2,
                    journeys = mapOf(
                        MountainTrkJourneyKey(0) to MountainTrkJourney(startEdge = 1L, legEdges = listOf(1L, 3L)),
                        MountainTrkJourneyKey(1) to MountainTrkJourney(startEdge = 1L, legEdges = listOf(2L)),
                    ),
                ),
                MountainTrkLine(
                    id = 2L,
                    isRing = true,
                    serviceCount = 1,
                    journeys = mapOf(
                        MountainTrkJourneyKey(0, EmptyRunPlatRingDirection.INNER) to
                            MountainTrkJourney(startEdge = 1L, legEdges = listOf(1L, 3L)),
                        MountainTrkJourneyKey(0, EmptyRunPlatRingDirection.OUTER) to
                            MountainTrkJourney(startEdge = 2L, legEdges = listOf(3L)),
                    ),
                ),
                MountainTrkLine(
                    id = 3L,
                    isRing = false,
                    serviceCount = 1,
                    journeys = mapOf(
                        MountainTrkJourneyKey(0) to MountainTrkJourney(startEdge = 1L, legEdges = listOf(3L)),
                    ),
                ),
            ),
        )
        assertTrue(MountainTrackEngine.lineRunsOnMountainTrack(world, 1L))
        assertTrue(MountainTrackEngine.lineRunsOnMountainTrack(world, 2L))
        assertFalse(MountainTrackEngine.lineRunsOnMountainTrack(world, 3L))
        assertFalse(MountainTrackEngine.lineRunsOnMountainTrack(world, 99L))
        assertFalse(
            MountainTrackEngine.lineRunsOnMountainTrack(
                world.copy(edges = world.edges.map { it.copy(mountain = false) }),
                1L,
            ),
        )
    }

    // endregion

    // region KeepLeft

    @Test
    fun keepLeftOrdersDoubleTrackByTangentAndChord() {
        // Mirror of KeepLeftTests.world: straight approach e1 (n1->n2), branching at n2 into
        // north e2 (n2->n3) and south e3 (n2->n4), both with identical eastward end tangent (2048, 0).
        val straightEast = WorldCoordPlanVector(1L, 0L)
        val straightWest = WorldCoordPlanVector(-1L, 0L)
        val nodes = listOf(
            KeepLeftNode(1L, WorldCoordinate(1_024L, 5_120L), listOf(KeepLeftNodeEnd(1L, straightEast))),
            KeepLeftNode(
                2L,
                WorldCoordinate(5_120L, 5_120L),
                listOf(
                    KeepLeftNodeEnd(1L, straightWest, exits = listOf(2L, 3L)),
                    KeepLeftNodeEnd(2L, WorldCoordPlanVector(2_048L, 0L), exits = listOf(1L)),
                    KeepLeftNodeEnd(3L, WorldCoordPlanVector(2_048L, 0L), exits = listOf(1L)),
                ),
            ),
            KeepLeftNode(
                3L,
                WorldCoordinate(9_216L, 4_096L),
                listOf(
                    KeepLeftNodeEnd(2L, straightWest, exits = listOf(4L)),
                    KeepLeftNodeEnd(4L, straightEast, exits = listOf(2L)),
                ),
            ),
            KeepLeftNode(
                4L,
                WorldCoordinate(9_216L, 6_144L),
                listOf(
                    KeepLeftNodeEnd(3L, straightWest, exits = listOf(5L)),
                    KeepLeftNodeEnd(5L, straightEast, exits = listOf(3L)),
                ),
            ),
            KeepLeftNode(5L, WorldCoordinate(30_720L, 4_096L), listOf(KeepLeftNodeEnd(4L, straightWest, exits = listOf(6L)))),
            KeepLeftNode(6L, WorldCoordinate(30_720L, 6_144L), listOf(KeepLeftNodeEnd(5L, straightWest, exits = listOf(7L)))),
            KeepLeftNode(
                7L,
                WorldCoordinate(34_816L, 5_120L),
                listOf(
                    KeepLeftNodeEnd(6L, WorldCoordPlanVector(-2_048L, 0L), exits = listOf(8L)),
                    KeepLeftNodeEnd(7L, WorldCoordPlanVector(-2_048L, 0L), exits = listOf(8L)),
                    KeepLeftNodeEnd(8L, straightEast, exits = listOf(6L, 7L)),
                ),
            ),
            KeepLeftNode(8L, WorldCoordinate(38_912L, 5_120L), listOf(KeepLeftNodeEnd(8L, straightWest))),
        )
        val edges = listOf(
            KeepLeftEdge(1L, 1L, 2L),
            KeepLeftEdge(2L, 2L, 3L),
            KeepLeftEdge(3L, 2L, 4L),
            KeepLeftEdge(4L, 3L, 5L),
            KeepLeftEdge(5L, 4L, 6L),
            KeepLeftEdge(6L, 5L, 7L),
            KeepLeftEdge(7L, 6L, 7L),
            KeepLeftEdge(8L, 7L, 8L),
        )
        val network = KeepLeftNetwork(nodes, edges)
        val fwd = { e: Long -> InterlockingTraversal(e, InterlockingDirection.FORWARD) }
        val bwd = { e: Long -> InterlockingTraversal(e, InterlockingDirection.BACKWARD) }

        assertEquals(
            setOf(fwd(3L)),
            KeepLeftEngine.rightOfLeftmost(network, after = fwd(1L), among = network.transitions(fwd(1L))),
        )
        assertEquals(
            setOf(bwd(6L)),
            KeepLeftEngine.rightOfLeftmost(network, after = bwd(8L), among = network.transitions(bwd(8L))),
        )
        assertEquals(
            emptySet<InterlockingTraversal>(),
            KeepLeftEngine.rightOfLeftmost(network, after = fwd(4L), among = network.transitions(fwd(4L))),
        )
        assertEquals(
            setOf(fwd(2L)),
            KeepLeftEngine.rightOfLeftmost(network, after = fwd(1L), among = network.transitions(fwd(1L)), mirrored = true),
        )
        assertEquals(
            setOf(bwd(7L)),
            KeepLeftEngine.rightOfLeftmost(network, after = bwd(8L), among = network.transitions(bwd(8L)), mirrored = true),
        )
    }

    @Test
    fun keepLeftSameWaySlopeResolvesSCurveCrossoverAndKeepsRightStations() {
        // Mirror of KeepRightTests.testACrossoverStartingAlongTheTrackIsOnTheSideItBendsTo:
        // crossover tangent (2133, 1) differs from straight (6400, 0) by less than 1 in 256, so chord decides.
        val network = KeepLeftNetwork(
            nodes = listOf(
                KeepLeftNode(1L, WorldCoordinate(2_048L, 10_240L), listOf(KeepLeftNodeEnd(1L, WorldCoordPlanVector(8_192L, 0L)))),
                KeepLeftNode(
                    2L,
                    WorldCoordinate(10_240L, 10_240L),
                    listOf(
                        KeepLeftNodeEnd(1L, WorldCoordPlanVector(-8_192L, 0L), exits = listOf(2L, 3L)),
                        KeepLeftNodeEnd(2L, WorldCoordPlanVector(6_400L, 0L), exits = listOf(1L)),
                        KeepLeftNodeEnd(3L, WorldCoordPlanVector(2_133L, 1L), exits = listOf(1L)),
                    ),
                ),
                KeepLeftNode(3L, WorldCoordinate(16_640L, 10_240L), listOf(KeepLeftNodeEnd(2L, WorldCoordPlanVector(-6_400L, 0L)))),
                KeepLeftNode(4L, WorldCoordinate(16_640L, 9_216L), listOf(KeepLeftNodeEnd(3L, WorldCoordPlanVector(-2_133L, 0L)))),
            ),
            edges = listOf(
                KeepLeftEdge(1L, 1L, 2L),
                KeepLeftEdge(2L, 2L, 3L),
                KeepLeftEdge(3L, 2L, 4L),
            ),
        )
        val after = InterlockingTraversal(1L, InterlockingDirection.FORWARD)
        val exits = network.transitions(after)
        assertEquals(
            setOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)),
            KeepLeftEngine.rightOfLeftmost(network, after, exits),
        )
        assertEquals(
            setOf(InterlockingTraversal(3L, InterlockingDirection.FORWARD)),
            KeepLeftEngine.rightOfLeftmost(network, after, exits, mirrored = true),
        )

        val rightLine = KeepLeftLine(id = 1L, stops = listOf(10L, 20L), depots = listOf(30L), keepsRight = true)
        val leftLine = KeepLeftLine(id = 2L, stops = listOf(20L, 40L), keepsRight = false)
        assertTrue(KeepLeftEngine.keepsRight(listOf(rightLine), 10L))
        assertTrue(KeepLeftEngine.keepsRight(listOf(rightLine), 30L))
        assertFalse(KeepLeftEngine.keepsRight(listOf(rightLine, leftLine), 20L))
        assertFalse(KeepLeftEngine.keepsRight(listOf(rightLine, leftLine), 99L))
        assertFalse(KeepLeftEngine.keepsRight(listOf(leftLine), 40L))

        val initial = KeepLeftWorld(network = network, keepLeft = true)
        assertEquals(initial, KeepLeftEngine.setKeepLeft(initial, true))
        assertFalse(KeepLeftEngine.setKeepLeft(initial, false).keepLeft)
    }

    // endregion

    // region LineBlockReason

    private fun simpleLineBlockNetwork(
        closed: Set<Long> = emptySet(),
        closing: Set<Long> = emptySet(),
        depots: Set<Long> = emptySet(),
        removeEdge4: Boolean = false,
        dropStation4Platforms: Boolean = false,
        extraBranchFromNode5: Boolean = false,
    ): LineBlockNetwork {
        // Nodes 1..9 along a straight track; edges 1..8 between i -> i+1 (length 1024).
        val nodes = (1L..9L).map { id ->
            val ends = mutableListOf<InterlockingNodeEnd>()
            if (id > 1L && !(removeEdge4 && id == 5L)) {
                val prev = id - 1L
                val exits = if (id < 9L && !(removeEdge4 && id == 4L)) listOf(id) else emptyList()
                ends += InterlockingNodeEnd(prev, exits)
            }
            if (id < 9L && !(removeEdge4 && id == 4L)) {
                val exits = mutableListOf<Long>()
                if (id > 1L && !(removeEdge4 && id == 5L)) exits += (id - 1L)
                if (extraBranchFromNode5 && id == 5L) {
                    // Wait: edge 9 joins edge 5 (coming from node 6) in the opposite direction.
                }
                ends += InterlockingNodeEnd(id, exits)
            }
            InterlockingNode(id, ends)
        }.toMutableList()
        val edges = (1L..8L).filterNot { removeEdge4 && it == 4L }.map { id ->
            InterlockingEdge(id, id, id + 1L, 1_024L)
        }.toMutableList()
        if (extraBranchFromNode5) {
            // Node 5 (between edge 4 and edge 5): edge 9 leaves node 5 toward node 10, facing west (same as edge 4),
            // so edge 9 joins edge 5 (travelling west from node 6 or going east from node 10 onto edge 5), NOT edge 4.
            nodes[4] = InterlockingNode(
                5L,
                listOf(
                    InterlockingNodeEnd(4L, listOf(5L)),
                    InterlockingNodeEnd(5L, listOf(4L, 9L)),
                    InterlockingNodeEnd(9L, listOf(5L)),
                ),
            )
            nodes += InterlockingNode(10L, listOf(InterlockingNodeEnd(9L, emptyList())))
            edges += InterlockingEdge(9L, 5L, 10L, 1_024L)
        }
        val platforms = mutableListOf(
            LineBlockPlatform(station = 1L, edge = 2L, start = 256L, end = 768L),
            LineBlockPlatform(station = 2L, edge = 4L, start = 256L, end = 768L),
            LineBlockPlatform(station = 3L, edge = 6L, start = 256L, end = 768L),
        )
        if (!dropStation4Platforms) {
            platforms += LineBlockPlatform(station = 4L, edge = 8L, start = 256L, end = 768L)
        }
        if (extraBranchFromNode5) {
            platforms += LineBlockPlatform(station = 5L, edge = 9L, start = 256L, end = 768L)
        }
        return LineBlockNetwork(
            nodes = nodes,
            edges = edges,
            platforms = platforms,
            closedEdges = closed,
            closingEdges = closing,
            depotStations = depots,
        )
    }

    @Test
    fun lineBlockReasonsCoverAllEightCasesAndPrecedence() {
        val noDriveOracle = object : LineBlockOracle {
            override fun drivenParts(world: LineBlockWorld, line: LineBlockLine, service: Int): LineBlockDrivenParts =
                LineBlockDrivenParts(broken = listOf(LineBlockLeg(from = 0, to = 1)))

            override fun canDrive(
                world: LineBlockWorld,
                line: LineBlockLine,
                from: Int,
                to: Int,
                start: LineBlockPosition,
                length: Long,
                routes: List<EmptyRunPlatRoutePreference>,
            ): Boolean = false
        }

        // Unknown line / pattern returns null; drivable returns empty.
        val healthyWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 2L, 3L))),
        )
        assertNull(LineBlockReasonEngine.lineBlocks(healthyWorld, lineId = 99L, oracle = noDriveOracle))
        assertNull(LineBlockReasonEngine.lineBlocks(healthyWorld, lineId = 1L, pattern = 0, oracle = noDriveOracle))
        val drivableOracle = object : LineBlockOracle {
            override fun drivenParts(world: LineBlockWorld, line: LineBlockLine, service: Int) =
                LineBlockDrivenParts(broken = emptyList())

            override fun canDrive(
                world: LineBlockWorld,
                line: LineBlockLine,
                from: Int,
                to: Int,
                start: LineBlockPosition,
                length: Long,
                routes: List<EmptyRunPlatRoutePreference>,
            ) = true
        }
        assertEquals(emptyList<LineBlock>(), LineBlockReasonEngine.lineBlocks(healthyWorld, 1L, oracle = drivableOracle))

        // 1. NoPlatform (checks last stop before first stop).
        val noPlatformWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(dropStation4Platforms = true),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 4L))),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.NoPlatform(4L))),
            LineBlockReasonEngine.lineBlocks(noPlatformWorld, 1L, oracle = noDriveOracle),
        )

        // 2. NotJoined.
        val notJoinedWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(removeEdge4 = true),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 3L))),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.NotJoined)),
            LineBlockReasonEngine.lineBlocks(notJoinedWorld, 1L, oracle = noDriveOracle),
        )

        // 3. ClosedTrack (picks lowest closed/closing edge).
        val closedWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(closed = setOf(5L), closing = setOf(3L)),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 3L))),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.ClosedTrack(3L))),
            LineBlockReasonEngine.lineBlocks(closedWorld, 1L, oracle = noDriveOracle),
        )

        // 4. ThroughDepot (siding edge 4 belongs to depot station 2).
        val depotWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(depots = setOf(2L)),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 3L))),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.ThroughDepot(2L))),
            LineBlockReasonEngine.lineBlocks(depotWorld, 1L, oracle = noDriveOracle),
        )

        // 5. FacesTheOtherWay (station 1 -> station 5 via junction facing west at node 5).
        val facingOtherWayWorld = LineBlockWorld(
            network = simpleLineBlockNetwork(extraBranchFromNode5 = true),
            lines = listOf(LineBlockLine(id = 1L, stops = listOf(1L, 5L))),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.FacesTheOtherWay)),
            LineBlockReasonEngine.lineBlocks(facingOtherWayWorld, 1L, oracle = noDriveOracle),
        )

        // 6. PlatformDoesNotLeadOn vs 7. TurnsRoundWithoutTrafficControl vs 8. Other.
        val arrivalForward = LineBlockPlacement(
            position = LineBlockPosition(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 768L),
        )
        val backwardBerth = LineBlockPosition(InterlockingTraversal(2L, InterlockingDirection.BACKWARD), 1_024L - 256L)
        val turnBackOracle = object : LineBlockOracle {
            override fun drivenParts(world: LineBlockWorld, line: LineBlockLine, service: Int) =
                LineBlockDrivenParts(
                    broken = listOf(LineBlockLeg(0, 1)),
                    arrivals = mapOf(LineBlockLeg(0, 1) to arrivalForward),
                )

            override fun canDrive(
                world: LineBlockWorld,
                line: LineBlockLine,
                from: Int,
                to: Int,
                start: LineBlockPosition,
                length: Long,
                routes: List<EmptyRunPlatRoutePreference>,
            ): Boolean = start.traversal == InterlockingTraversal(2L, InterlockingDirection.BACKWARD)
        }
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.TurnsRoundWithoutTrafficControl)),
            LineBlockReasonEngine.lineBlocks(healthyWorld, 1L, oracle = turnBackOracle),
        )
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.Other)),
            LineBlockReasonEngine.lineBlocks(healthyWorld.copy(isTrafficControlEnabled = true), 1L, oracle = turnBackOracle),
        )

        val otherPlatformOracle = object : LineBlockOracle {
            override fun drivenParts(world: LineBlockWorld, line: LineBlockLine, service: Int) =
                LineBlockDrivenParts(
                    broken = listOf(LineBlockLeg(0, 1)),
                    arrivals = mapOf(LineBlockLeg(0, 1) to arrivalForward),
                )

            override fun canDrive(
                world: LineBlockWorld,
                line: LineBlockLine,
                from: Int,
                to: Int,
                start: LineBlockPosition,
                length: Long,
                routes: List<EmptyRunPlatRoutePreference>,
            ): Boolean = start == backwardBerth
        }
        assertEquals(
            listOf(LineBlock(LineBlockLeg(0, 1), LineBlockReason.PlatformDoesNotLeadOn)),
            LineBlockReasonEngine.lineBlocks(healthyWorld, 1L, oracle = otherPlatformOracle),
        )
    }

    @Test
    fun turnedRoundRestoresOriginalPlacementAcrossMultipleEdges() {
        val network = simpleLineBlockNetwork()
        val multiEdge = LineBlockPlacement(
            position = LineBlockPosition(InterlockingTraversal(3L, InterlockingDirection.FORWARD), 400L),
            trailEdges = listOf(2L, 1L),
            length = 2_000L,
        )
        val turned = LineBlockReasonEngine.turnedRound(network, multiEdge)
        assertEquals(InterlockingTraversal(1L, InterlockingDirection.BACKWARD), turned.position.traversal)
        assertEquals(576L, turned.position.offset)
        assertEquals(listOf(2L, 3L), turned.trailEdges)
        assertEquals(multiEdge, LineBlockReasonEngine.turnedRound(network, turned))
    }

    // endregion

    // region LineDispatchHold

    @Test
    fun lineDispatchHoldCoversAllReasonsAndPrecedence() {
        val line = LineDispHoldLine(
            id = 1L,
            stops = listOf(10L, 20L),
            trains = listOf(100L, 101L),
            depots = listOf(99L),
        )
        val ringLine = LineDispHoldLine(
            id = 2L,
            stops = listOf(10L, 20L, 30L),
            trains = listOf(200L, 201L, 202L),
            isRing = true,
        )

        val defaultOracle = object : LineDispHoldOracle {
            override fun readyTrip(world: LineDispHoldWorld, train: LineDispHoldTrain, line: LineDispHoldLine, service: Int) =
                if (10L in train.stoppedAtStations || world.flexDispatch) LineDispHoldTrip() else null

            override fun plannedService(world: LineDispHoldWorld, line: LineDispHoldLine, service: Int) =
                LineDispHoldPlannedService(trains = 2, headway = 5L)

            override fun isHeadwaySlotDue(
                world: LineDispHoldWorld,
                line: LineDispHoldLine,
                stream: LineDispHoldStream,
                planned: LineDispHoldPlannedService,
                deadhead: Boolean,
                fromLastCall: Boolean,
            ): Boolean = true

            override fun isFirstDepartureRouteHeld(
                world: LineDispHoldWorld,
                train: LineDispHoldTrain,
                line: LineDispHoldLine,
                trip: LineDispHoldTrip,
            ): Boolean = false
        }

        // 1. NotPlaced
        val unplaced = LineDispHoldTrain(id = 100L, isPlaced = false, hasExecution = false, movementRate = 1_024L)
        assertEquals(
            LineDispHoldReason.NotPlaced(10L),
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(unplaced), listOf(line)),
                100L,
                defaultOracle,
            ),
        )

        // 2. Stopped
        val stopped = unplaced.copy(isPlaced = true, movementRate = 0L)
        assertEquals(
            LineDispHoldReason.Stopped,
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(stopped), listOf(line)),
                100L,
                defaultOracle,
            ),
        )

        // 3. In depot -> null
        val inDepot = stopped.copy(movementRate = 1_024L, stoppedAtStations = setOf(99L))
        assertNull(
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(inDepot), listOf(line)),
                100L,
                defaultOracle,
            ),
        )

        // 4. AwayFromFirstStop vs NoRoundTrip
        val away = stopped.copy(movementRate = 1_024L, stoppedAtStations = setOf(20L))
        assertEquals(
            LineDispHoldReason.AwayFromFirstStop(10L),
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(away), listOf(line), flexDispatch = false),
                100L,
                defaultOracle,
            ),
        )
        val noTripOracle = object : LineDispHoldOracle by defaultOracle {
            override fun readyTrip(world: LineDispHoldWorld, train: LineDispHoldTrain, line: LineDispHoldLine, service: Int) = null
        }
        assertEquals(
            LineDispHoldReason.NoRoundTrip(10L),
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(away), listOf(line), flexDispatch = true),
                100L,
                noTripOracle,
            ),
        )

        // 5. ServiceFull on ring (planned=2 => room=1 per direction; train 200 running inner => train 202 blocked with ServiceFull(1, 2)).
        val ringRunningInner = LineDispHoldTrain(id = 200L, isPlaced = true, hasExecution = true, movementRate = 1_024L)
        val ringWaitingInner = LineDispHoldTrain(
            id = 202L,
            isPlaced = true,
            hasExecution = false,
            movementRate = 1_024L,
            stoppedAtStations = setOf(10L),
        )
        assertEquals(
            LineDispHoldReason.ServiceFull(running = 1, planned = 2),
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(ringRunningInner, ringWaitingInner), listOf(ringLine)),
                202L,
                defaultOracle,
            ),
        )

        // Pulling into depot does NOT count toward runningTrains.
        val pullingIn = LineDispHoldTrain(
            id = 101L,
            isPlaced = true,
            hasExecution = true,
            movementRate = 1_024L,
            isDeadheading = true,
            timetableLastStation = 99L,
        )
        val ready = LineDispHoldTrain(
            id = 100L,
            isPlaced = true,
            hasExecution = false,
            movementRate = 1_024L,
            stoppedAtStations = setOf(10L),
        )
        val routeHeldOracle = object : LineDispHoldOracle by defaultOracle {
            override fun isFirstDepartureRouteHeld(
                world: LineDispHoldWorld,
                train: LineDispHoldTrain,
                line: LineDispHoldLine,
                trip: LineDispHoldTrip,
            ) = true
        }
        assertEquals(
            LineDispHoldReason.RouteHeld,
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(ready, pullingIn), listOf(line), isTrafficControlEnabled = true),
                100L,
                routeHeldOracle,
            ),
        )
        assertNull(
            LineDispatchHoldEngine.lineDispatchHold(
                LineDispHoldWorld(0L, listOf(ready, pullingIn), listOf(line), isTrafficControlEnabled = false),
                100L,
                routeHeldOracle,
            ),
        )
    }

    // endregion
}
