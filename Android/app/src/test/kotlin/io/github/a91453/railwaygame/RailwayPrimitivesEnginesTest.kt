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
 * Decision 2178: 1:1 Android ports of 10 Railway primitive rule engines from
 * `Sources/GameCore/Railway/`:
 *
 * 1. `EmptyRunWaits.swift` -> [EmptyRunWaitsEngine]
 * 2. `TrainLength.swift` -> [TrainLengthEngine]
 * 3. `CurveSpeedRuns.swift` -> [CurveSpeedRunsEngine]
 * 4. `TrainLineIndex.swift` -> [TrainLineIndex], [TrainLineIndexEngine]
 * 5. `TrainPerformanceCatalog.swift` -> [TrainPerformance], [TrainPerformanceSpec], [TrainPerformanceCatalog]
 * 6. `StationStop.swift` -> [StationStopEngine]
 * 7. `TrackPlatform.swift` -> [TrackPlatform]
 * 8. `StationSounds.swift` -> [StationChime], [DepartureMelody], [AssignedDepartureMelody]
 * 9. `TrackPieces.swift` -> [TrackPieces]
 * 10. `TrackGraph.swift` -> [TrackNodeID], [TrackEdgeID], [TrackEdgeDirection], [TrackTraversal]
 *
 * Includes Swift source SHA-256 locks, constant parity checks, zero-float guard,
 * real SaveFixtures JSON verification, interop checks with earlier ports, and
 * five Swift 6.4.4 golden SHA-256 sweep locks covering all 10 modules.
 */
class RailwayPrimitivesEnginesTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun fixture(name: String): JsonValue =
        MultiRegionJson.parse(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readText())

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun <T> decodeOrNull(block: () -> T): T? = try {
        block()
    } catch (_: MultiRegionDecodingException) {
        null
    }

    private fun optStr(value: Any?): String = value?.toString() ?: "nil"

    /** Deterministic 64-bit LCG (Knuth MMIX constants), identical to the Swift sweep. */
    private class SweepRng(private var state: ULong) {
        fun nextU64(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun nextInt(bound: Int): Int = (nextU64() % bound.toULong()).toInt()

        fun nextLong(bound: Long): Long = (nextU64() % bound.toULong()).toLong()

        fun nextBool(): Boolean = (nextU64() shr 63) == 1uL

        fun nextSigned(): Long = nextU64().toLong()
    }

    // region 1. Source locks, constants and zero-float guard

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "EmptyRunWaits.swift" to "5a68c4bb8160b32d45166923f6baba60579708582f65d91c8422af7a1a056d39",
            "TrainLength.swift" to "80e328e25cc567d8ecdc95cdda657a33a8699e38d89a855533ae9c129105130c",
            "CurveSpeedRuns.swift" to "b75edfddceb8d6877fa02524188c4a37951e29383e141e4bdc42bc75acba0cea",
            "TrainLineIndex.swift" to "40dea4c2aad7401bb02c0ccf1a06f368d8ec8d34caa71dd02c3a22171c9a9659",
            "TrainPerformanceCatalog.swift" to "c50e82748f0cf4b4360a3e01e87d9ea6bfd2d7f8eef2ef5fa18c9fb1af04c9f3",
            "StationStop.swift" to "d4828882434a42b14ac891a1e9713530844ef299cb745786cc5dd02c60cdafe9",
            "TrackPlatform.swift" to "84079e46b9b8e7c74bcb01886e6d3db205982bfb3337a7b42da71388d9128492",
            "StationSounds.swift" to "985726a49a3b973d5f06f1ba6b8ee6ac363a0da7259164865709a708dd920cee",
            "TrackPieces.swift" to "c810dca494414a2b5972c6e8db296a175ec1d4a4f12fdb76aebe5b6606b4035b",
            "TrackGraph.swift" to "6b670a6403a5bd2f217a26962e48c7207e37da160cfc2139ae400b2818ffb6cc",
        )
        for ((file, expected) in locks) {
            val bare = swift("Railway/$file").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare))
        }
    }

    @Test
    fun constantsAndCatalogCodesMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: Int64)? = ([\d_]+)(?: << (\d+))?(?: \* GameTime\.secondsPerMinute)?\s""")
                    .find(swift(file)),
            ) { "$name in $file" }
            val raw = match.groupValues[1].replace("_", "").toLong()
            val shift = match.groupValues[2].toIntOrNull()
            return when {
                shift != null -> raw shl shift
                match.value.contains("GameTime.secondsPerMinute") -> raw * GameTime.SECONDS_PER_MINUTE
                else -> raw
            }
        }

        assertEquals(intConst("Railway/EmptyRunWaits.swift", "emptyRunWaitsForLate"), EmptyRunWaitsEngine.EMPTY_RUN_WAITS_FOR_LATE)
        assertEquals(intConst("Railway/RunDepot.swift", "farDepotLead"), EmptyRunWaitsEngine.FAR_DEPOT_LEAD)
        assertEquals(intConst("Railway/TrainLength.swift", "carLength"), TrainLengthEngine.CAR_LENGTH)
        assertEquals(intConst("Railway/TrainLength.swift", "minimumCars").toInt(), TrainLengthEngine.MINIMUM_CARS)
        assertEquals(intConst("Railway/TrainLength.swift", "maximumCars").toInt(), TrainLengthEngine.MAXIMUM_CARS)
        assertEquals(intConst("Railway/TrainLength.swift", "realStandardCarLength"), TrainLengthEngine.REAL_STANDARD_CAR_LENGTH)
        assertEquals(intConst("Railway/RunningCurve.swift", "maximumRate"), TrainPerformance.MAXIMUM_RATE)

        // Built-in performance catalog codes in exact Swift order
        val perfCodes = Regex("""\.init\(code: "([^"]+)"""")
            .findAll(swift("Railway/TrainPerformanceCatalog.swift"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(perfCodes, TrainPerformanceCatalog.builtIn.map { it.code })

        // Built-in train type catalog codes in exact Swift order
        val typeCodes = Regex("""\.init\(code: "([^"]+)"""")
            .findAll(swift("Railway/TrainTypeCatalog.swift"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(typeCodes, RollingStockType.entries.map { it.code })

        // StationChime and DepartureMelody cases from StationSounds.swift
        val soundsSrc = swift("Railway/StationSounds.swift")
        val chimeBlock = soundsSrc.substringAfter("public enum StationChime").substringBefore("}")
        val chimes = Regex("""case (\w+)""").findAll(chimeBlock).map { it.groupValues[1] }.toList()
        assertEquals(chimes, StationChime.entries.map { it.rawValue })

        val melodyBlock = soundsSrc.substringAfter("public enum DepartureMelody").substringBefore("}")
        val melodies = Regex("""case (\w+)""").findAll(melodyBlock).map { it.groupValues[1] }.toList()
        assertEquals(melodies, DepartureMelody.entries.map { it.rawValue })
    }

    @Test
    fun noFloatingPointInNewEngines() {
        val engineFiles = listOf(
            "TrackGraphEngine.kt",
            "TrackPlatformEngine.kt",
            "StationSoundsEngine.kt",
            "TrainLengthEngine.kt",
            "TrainPerformanceCatalogEngine.kt",
            "TrainLineIndexEngine.kt",
            "StationStopEngine.kt",
            "CurveSpeedRunsEngine.kt",
            "TrackPiecesEngine.kt",
            "EmptyRunWaitsEngine.kt",
        )
        val forbidden = Regex("""\b(Float|Double|FloatArray|DoubleArray)\b""")
        for (file in engineFiles) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            assertFalse("$file must not use floating point", forbidden.containsMatchIn(code))
        }
    }

    // endregion

    // region 2. Hand-worked unit tests, interop, overflows and SaveFixtures

    @Test
    fun trackGraphInteropAndProperties() {
        val node1 = TrackNodeID.node(1)
        val node2 = TrackNodeID.node(2L)
        assertTrue(node1 < node2)
        assertEquals(1L, node1.networkNumber)

        val edge5 = TrackEdgeID.edge(5)
        assertEquals(5L, edge5.networkNumber)
        assertEquals(TrackEdgeDirection.BACKWARD, TrackEdgeDirection.FORWARD.reversed)
        assertEquals(TrackEdgeDirection.FORWARD, TrackEdgeDirection.BACKWARD.reversed)
        assertEquals(TrackEdgeDirection.FORWARD, TrackEdgeDirection.fromRawValue("forward"))
        assertNull(TrackEdgeDirection.fromRawValue("FORWARD"))

        val traversal = TrackTraversal(edge5, TrackEdgeDirection.FORWARD)
        assertEquals(TrackTraversal(edge5, TrackEdgeDirection.BACKWARD), traversal.reversed)
        assertEquals(traversal, TrackTraversal.fromInterlocking(traversal.toInterlocking()))
        assertEquals(InterlockingTraversal(5L, InterlockingDirection.FORWARD), traversal.toInterlocking())
    }

    @Test
    fun trackPlatformOrderOverlapsOverflowAndInterop() {
        val p1 = TrackPlatform(station = 1L, edge = TrackEdgeID.edge(1), start = 0L, end = 1_024L)
        val p2 = TrackPlatform(station = 2L, edge = TrackEdgeID.edge(1), start = 1_024L, end = 2_048L)
        val p3 = TrackPlatform(station = 3L, edge = TrackEdgeID.edge(1), start = 512L, end = 1_536L)
        assertEquals(1_024L, p1.length)
        assertTrue(p1 < p2)
        assertFalse("touching endpoints do not overlap", p1.overlaps(p2))
        assertTrue(p1.overlaps(p3))
        assertTrue(p3.overlaps(p2))
        assertEquals(p1, TrackPlatform.fromEmptyRunPlat(p1.toEmptyRunPlat()))
        assertThrows(ArithmeticException::class.java) {
            TrackPlatform(1L, TrackEdgeID.edge(1), Long.MIN_VALUE, 1L).length
        }
    }

    @Test
    fun stationSoundsInteropAndSaveFixtures() {
        // Interop with PlayerMelodyEngine types
        for (melody in DepartureMelody.entries) {
            assertEquals(melody, DepartureMelody.fromPlayerMelOfficial(melody.toPlayerMelOfficial()))
            val assigned: AssignedDepartureMelody = AssignedDepartureMelody.Official(melody)
            assertEquals(assigned, AssignedDepartureMelody.fromPlayerMelAssigned(assigned.toPlayerMelAssigned()))
        }
        val playerAssigned: AssignedDepartureMelody = AssignedDepartureMelody.Player(7L)
        assertEquals(playerAssigned, AssignedDepartureMelody.fromPlayerMelAssigned(playerAssigned.toPlayerMelAssigned()))

        // Real SaveFixtures: v109-station-sounds.json, v110-more-melodies.json, v128-line-melodies.json
        val v109World = MultiRegionJsonObject(MultiRegionJsonObject(fixture("v109-station-sounds.json")).value("world"))
        val v109Stations = v109World.list("stations") { MultiRegionJsonObject(it) }
        assertEquals(StationChime.METRO, StationChime.fromJson(v109Stations[0].value("chime")))
        assertEquals(DepartureMelody.B, DepartureMelody.fromJson(v109Stations[1].value("departureMelody")))
        val v109Platforms = MultiRegionJsonObject(v109World.value("network")).list("platforms", TrackPlatform::fromJson)
        assertTrue(v109Platforms.isNotEmpty())
        for (platform in v109Platforms) {
            assertEquals(platform, TrackPlatform.fromJson(platform.toJson()))
        }

        val v110World = MultiRegionJsonObject(MultiRegionJsonObject(fixture("v110-more-melodies.json")).value("world"))
        val v110Stations = v110World.list("stations") { MultiRegionJsonObject(it) }
        assertEquals(DepartureMelody.E, DepartureMelody.fromJson(v110Stations[0].value("departureMelody")))
        assertEquals(DepartureMelody.B, DepartureMelody.fromJson(v110Stations[1].value("departureMelody")))

        val v128World = MultiRegionJsonObject(MultiRegionJsonObject(fixture("v128-line-melodies.json")).value("world"))
        val v128Line = v128World.list("lines") { MultiRegionJsonObject(it) }.single()
        assertEquals(AssignedDepartureMelody.Player(1L), AssignedDepartureMelody.fromJson(v128Line.value("outboundMelody")))
        assertEquals(AssignedDepartureMelody.Official(DepartureMelody.E), AssignedDepartureMelody.fromJson(v128Line.value("inboundMelody")))
    }

    @Test
    fun trainLengthAndPerformanceCatalogFixturesAndInterop() {
        // Real SaveFixture v62-real-car-length.json
        val v62World = MultiRegionJsonObject(MultiRegionJsonObject(fixture("v62-real-car-length.json")).value("world"))
        val v62Trains = v62World.list("trains") { MultiRegionJsonObject(it) }
        val thsr = v62Trains[0]
        val thsrType = RollingStockType.ofCode(thsr.text("type"))
        assertEquals(RollingStockType.HIGH_SPEED, thsrType)
        assertEquals(thsr.long("carPitch"), TrainLengthEngine.carPitch(thsrType, real = true))
        assertTrue(TrainLengthEngine.isCarPitch(thsr.long("carPitch")))
        assertEquals(11L * 1_600L, TrainLengthEngine.length(thsr.int("cars"), thsr.long("carPitch")))
        val thsrPerf = TrainPerformance.fromJson(thsr.value("performance"))
        assertEquals(TrainPerformance.HIGH_SPEED, thsrPerf)
        assertTrue(thsrPerf.isHighSpeed)
        assertEquals(TrainPerformanceCatalog.spec("highSpeed")?.performance, thsrPerf)

        val metro = v62Trains[1]
        assertEquals(metro.long("carPitch"), TrainLengthEngine.carPitch(RollingStockType.ofCode(metro.text("type")), real = true))
        val standard = v62Trains[2]
        assertEquals(standard.long("carPitch"), TrainLengthEngine.carPitch(null, real = true))

        // Every catalog performance is unique (decision 952) and valid
        assertEquals(27, TrainPerformanceCatalog.builtIn.size)
        assertEquals(27, TrainPerformanceCatalog.builtIn.map { it.performance }.toSet().size)
        for (spec in TrainPerformanceCatalog.builtIn) {
            assertTrue(spec.code, spec.performance.isValid)
            assertEquals(spec, TrainPerformanceCatalog.spec(spec.code))
            assertEquals(spec.performance, TrainPerformance.fromRollingStockPerformance(spec.performance.toRollingStockPerformance()))
        }
        // Verify RollingStockType presets match TrainPerformance
        for (type in RollingStockType.entries) {
            val rsPerf = type.performance ?: continue
            val tp = TrainPerformance.fromRollingStockPerformance(rsPerf)
            assertTrue(type.code, tp.isValid)
            assertNotNull(type.code, TrainPerformanceCatalog.builtIn.firstOrNull { it.performance == tp })
        }

        // Overflow trap matches Swift
        assertThrows(ArithmeticException::class.java) {
            TrainLengthEngine.length(Long.MAX_VALUE, TrainLengthEngine.CAR_LENGTH)
        }
    }

    @Test
    fun curveSpeedToggleCacheGenerationAndEmptyRunWaitsAtTheEndOfTime() {
        val state0 = CurveSpeedRunState(curveSpeedLimits = false, cacheGeneration = 0L)
        val sameOff = CurveSpeedRunsEngine.setCurveSpeedLimits(state0, enabled = false)
        assertEquals(0L, sameOff.cacheGeneration)
        val turnedOn = CurveSpeedRunsEngine.setCurveSpeedLimits(sameOff, enabled = true)
        assertTrue(turnedOn.curveSpeedLimits)
        assertEquals(1L, turnedOn.cacheGeneration)
        val sameOn = CurveSpeedRunsEngine.setCurveSpeedLimits(turnedOn, enabled = true)
        assertEquals(1L, sameOn.cacheGeneration)
        val turnedOff = CurveSpeedRunsEngine.setCurveSpeedLimits(sameOn, enabled = false)
        assertFalse(turnedOff.curveSpeedLimits)
        assertEquals(2L, turnedOff.cacheGeneration)

        // Near Long.MAX_VALUE the seconds a run is due in stop at the most, where now + lead * 60 overflowed (decision 2183)
        val e1 = TrackEdgeID.edge(1)
        val e2 = TrackEdgeID.edge(2)
        val stopNet = StationStopNetwork(
            edges = listOf(StationStopEdge(e1, 20_000L), StationStopEdge(e2, 20_000L)),
            platforms = listOf(
                TrackPlatform(1L, e1, 2_000L, 6_000L),
                TrackPlatform(2L, e2, 2_000L, 6_000L),
            ),
        )
        val standing = StationStopTrain(
            id = 1L,
            position = StationStopPosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 6_000L),
            movement = StationStopMovement(end = 6_000L),
        )
        val world = EmptyRunWaitsWorld(
            isTrafficControlEnabled = true,
            blockSections = false,
            clockNow = GameTime(Long.MAX_VALUE - 10L),
            stationStopWorld = StationStopWorld(stopNet, listOf(standing)),
        )
        val coming = EmptyRunWaitsRun(1, 0, listOf(EmptyRunWaitsRunTime(600L, 600L), EmptyRunWaitsRunTime(660L, 660L)))
        val line = EmptyRunWaitsLine(id = 1L, stops = listOf(1L, 2L), runs = listOf(coming))
        val leaving = EmptyRunWaitsTrain(id = 1L, movementEdges = listOf(e2))
        fun waits(now: Long, lead: Long) =
            EmptyRunWaitsEngine.emptyRunWaits(world.copy(clockNow = GameTime(now)), leaving, line, lead, singleHops = { listOf(true) })
        for (margin in listOf(0L, 10L, 1_199L, 1_200L)) assertFalse("no run fits so late", waits(Long.MAX_VALUE - margin, 20L))
        assertFalse(waits(Long.MAX_VALUE, Long.MAX_VALUE))
        assertTrue("however far the depot", waits(300L, Long.MAX_VALUE))

        // Verify EmptyRunWaits convenience overload wired to DispatchTierEngine.singleHops
        val dtNet = DispatchTierNetwork(
            edges = listOf(
                DispatchTierEdge(1L, 1L, 2L, 80_000L),
                DispatchTierEdge(2L, 2L, 3L, 80_000L),
            ),
        )
        val dtLine = DispatchTierLine(id = 1L, stops = listOf(1L, 2L))
        val dtJourney = DispatchTierJourney(
            isRing = false,
            start = DispatchTierPosition(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 6_000L),
            legs = listOf(
                DispatchTierLeg(
                    DispatchTierPath(
                        traversals = listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)),
                        end = 6_000L,
                        distance = 80_000L,
                    ),
                ),
            ),
        )
        val dtWorld = DispatchTierWorld(dtNet, listOf(dtLine), mapOf(1L to dtJourney))
        val runWorld = world.copy(clockNow = GameTime(36_000L))
        val runLine = line.copy(
            runs = listOf(
                EmptyRunWaitsRun(
                    from = 1,
                    to = 0,
                    times = listOf(
                        EmptyRunWaitsRunTime(36_000L, 36_000L),
                        EmptyRunWaitsRunTime(36_600L, 36_600L),
                    ),
                ),
            ),
        )
        assertTrue(
            EmptyRunWaitsEngine.emptyRunWaits(
                world = runWorld,
                leaving = leaving,
                line = runLine,
                lead = 20L,
                dispatchTierWorld = dtWorld,
                dispatchTierLine = dtLine,
            ),
        )
    }

    @Test
    fun trainLineIndexHandlesDuplicateIdsPatternsRingsAndMutableListIsolation() {
        val index = TrainLineIndex()
        val lines = mutableListOf(
            TrainLineIndexLine(id = 10L, trains = listOf(1L), patternTrains = listOf(listOf(2L)), isRing = false),
            TrainLineIndexLine(id = 10L, trains = listOf(3L), isRing = true),
            TrainLineIndexLine(id = 20L, trains = listOf(3L, 4L), patternTrains = listOf(listOf(5L)), isRing = true),
        )
        assertEquals(0, TrainLineIndexEngine.assignedLineIndex(1L, lines, index))
        assertEquals(0, TrainLineIndexEngine.assignedLineIndex(2L, lines, index))
        // Train 3 first appears on duplicate line ID 10 at index 1 -> maps to first index with ID 10 (index 0)
        assertEquals(0, TrainLineIndexEngine.assignedLineIndex(3L, lines, index))
        assertEquals(10L, TrainLineIndexEngine.assignedLine(3L, lines, index)?.id)
        assertEquals(2, TrainLineIndexEngine.assignedLineIndex(4L, lines, index))
        assertEquals(2, TrainLineIndexEngine.assignedLineIndex(5L, lines, index))
        assertNull(TrainLineIndexEngine.assignedLineIndex(99L, lines, index))
        // Ring membership includes only base `trains` of ring lines, not pattern trains
        assertFalse(index.isOnRing(1L, lines))
        assertTrue(index.isOnRing(3L, lines))
        assertTrue(index.isOnRing(4L, lines))
        assertFalse(index.isOnRing(5L, lines))

        // Mutating the caller's list in place must still be detected by the value snapshot
        lines.removeAt(0)
        assertNull(TrainLineIndexEngine.assignedLineIndex(1L, lines, index))
        assertEquals(0, TrainLineIndexEngine.assignedLineIndex(3L, lines, index))
        assertEquals(1, TrainLineIndexEngine.assignedLineIndex(4L, lines, index))
    }

    @Test
    fun trackPiecesHandlesUnionFindMultiPatternsAndGuidewayGauges() {
        val n1 = TrackNodeID.node(1)
        val n2 = TrackNodeID.node(2)
        val n3 = TrackNodeID.node(3)
        val n4 = TrackNodeID.node(4)
        val n5 = TrackNodeID.node(5)
        val n6 = TrackNodeID.node(6)
        val e1 = TrackEdgeID.edge(1)
        val e2 = TrackEdgeID.edge(2)
        val e3 = TrackEdgeID.edge(3)
        val e4 = TrackEdgeID.edge(4)
        val net = TrackPiecesNetwork(
            nodes = listOf(n1, n2, n3, n4, n5, n6).map(::TrackPiecesNode),
            edges = listOf(
                TrackPiecesEdge(e1, n1, n2, RollingStockTrackSystem.CONVENTIONAL, RollingStockTrackGauge.CAPE),
                TrackPiecesEdge(e2, n2, n3, RollingStockTrackSystem.CONVENTIONAL, RollingStockTrackGauge.STANDARD),
                TrackPiecesEdge(e3, n4, n5, RollingStockTrackSystem.MAGLEV, RollingStockTrackGauge.SHINKANSEN),
                TrackPiecesEdge(e4, n6, n6, RollingStockTrackSystem.STRADDLE, RollingStockTrackGauge.CAPE),
            ),
            platforms = listOf(
                TrackPlatform(1L, e1, 0L, 1_000L),
                TrackPlatform(2L, e2, 0L, 1_000L),
                TrackPlatform(3L, e3, 0L, 1_000L),
            ),
        )
        val pieces = TrackPieces(net)
        assertEquals(0, pieces.piece(e1))
        assertEquals(0, pieces.piece(e2))
        assertEquals(3, pieces.piece(e3))
        assertEquals(5, pieces.piece(e4))
        assertNull(pieces.piece(TrackEdgeID.edge(99)))

        // Base service A-B-C spans disconnected pieces (empty), but pattern A-B lies on piece 0
        val line = TrackPiecesLine(stops = listOf(1L, 2L, 3L), patternCalls = listOf(listOf(0, 1)))
        assertEquals(setOf(0), pieces.pieces(line))
        // Ring line ignores pattern calls and requires all stops on one piece
        assertEquals(emptySet<Int>(), pieces.pieces(line.copy(isRing = true)))
        // Only conventional track appears in gauges(); guideway-only pieces (3 and 5) are omitted
        assertEquals(
            mapOf(0 to setOf(RollingStockTrackGauge.CAPE, RollingStockTrackGauge.STANDARD)),
            pieces.gauges(),
        )
    }

    @Test
    fun stationStopDistinguishesHeadStoppedFromWholeTrainBeside() {
        val e1 = TrackEdgeID.edge(1)
        val net = StationStopNetwork(
            edges = listOf(StationStopEdge(e1, 10_000L)),
            platforms = listOf(
                TrackPlatform(1L, e1, 1_000L, 3_000L),
                TrackPlatform(2L, e1, 3_000L, 5_000L),
            ),
        )
        // Forward train of length 2_500 with head at 3_000: stopped at stations 1 & 2,
        // tail is at 500 (before station 1 start 1_000) -> beside neither with whole length.
        val longForward = StationStopTrain(
            id = 1L,
            position = StationStopPosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_000L),
            movement = StationStopMovement(end = 3_000L),
            length = 2_500L,
        )
        // Backward train of length 2_000 with head at offset 7_000 (chainage 3_000):
        // tail extends backward to chainage 5_000 -> whole body [3_000, 5_000] fits station 2 only!
        val fitBackward = StationStopTrain(
            id = 2L,
            position = StationStopPosition(TrackTraversal(e1, TrackEdgeDirection.BACKWARD), 7_000L),
            movement = StationStopMovement(end = 7_000L),
            length = 2_000L,
        )
        val world = StationStopWorld(net, listOf(longForward, fitBackward))
        assertEquals(listOf(1L, 2L), StationStopEngine.stationsStoppedAt(world, 1L))
        assertEquals(emptyList<Long>(), StationStopEngine.stationsBesideWholeTrain(world, 1L))
        assertEquals(listOf(1L, 2L), StationStopEngine.stationsStoppedAt(world, 2L))
        assertEquals(listOf(2L), StationStopEngine.stationsBesideWholeTrain(world, 2L))
    }

    @Test
    fun curveSpeedRunsBreaksOnDisconnectedEdgeAndChecksRealTimetable() {
        val n1 = TrackNodeID.node(1)
        val n2 = TrackNodeID.node(2)
        val n3 = TrackNodeID.node(3)
        val n4 = TrackNodeID.node(4)
        val e1 = TrackEdgeID.edge(1)
        val e2 = TrackEdgeID.edge(2)
        val net = CurveSpeedRunNetwork(
            listOf(
                CurveSpeedRunEdge(e1, n1, n2, 10_000L, listOf(TrackSpeedLimit(2_000L, 6_000L, 75L))),
                CurveSpeedRunEdge(e2, n3, n4, 10_000L, listOf(TrackSpeedLimit(0L, 5_000L, 50L))),
            ),
        )
        val state = CurveSpeedRunState(
            curveSpeedLimits = true,
            network = net,
            lines = listOf(
                CurveSpeedRunLine(id = 1L, trains = listOf(10L), hasRuns = false),
                CurveSpeedRunLine(id = 2L, trains = listOf(11L), hasRuns = true),
            ),
        )
        val train = CurveSpeedRunTrain(
            id = 10L,
            position = CurveSpeedRunPosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 0L),
            movement = CurveSpeedRunMovement(edges = listOf(e2)),
            length = 1_000L,
            topSpeed = 110L,
        )
        // e2 does not join n2, so only e1's limit (extended by train length 1_000) is returned
        assertEquals(
            listOf(TrackSpeedLimit(2_000L, 7_000L, 75L)),
            CurveSpeedRunsEngine.speedLimitsAhead(state, train, 20_000L),
        )
        assertFalse(CurveSpeedRunsEngine.followsRealTimetable(state, train))
        assertTrue(CurveSpeedRunsEngine.followsRealTimetable(state.lines, 11L))
    }

    @Test
    fun emptyRunWaitsSkipsLazySingleHopsWhenFastGuardsFail() {
        val e1 = TrackEdgeID.edge(1)
        val e2 = TrackEdgeID.edge(2)
        val net = StationStopNetwork(
            edges = listOf(StationStopEdge(e1, 10_000L), StationStopEdge(e2, 10_000L)),
            platforms = listOf(
                TrackPlatform(1L, e1, 1_000L, 4_000L),
                TrackPlatform(2L, e2, 1_000L, 4_000L),
            ),
        )
        val standing = StationStopTrain(
            id = 1L,
            position = StationStopPosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 4_000L),
            movement = StationStopMovement(end = 4_000L),
        )
        val baseWorld = EmptyRunWaitsWorld(
            isTrafficControlEnabled = true,
            blockSections = false,
            clockNow = GameTime(36_000L),
            stationStopWorld = StationStopWorld(net, listOf(standing)),
        )
        val line = EmptyRunWaitsLine(id = 1L, stops = listOf(1L, 2L))
        val leaving = EmptyRunWaitsTrain(id = 1L, movementEdges = listOf(e2))

        var calls = 0
        val probe: () -> List<Boolean> = {
            calls += 1
            listOf(true)
        }
        assertFalse(EmptyRunWaitsEngine.emptyRunWaits(baseWorld.copy(isTrafficControlEnabled = false), leaving, line, 20L, probe))
        assertFalse(EmptyRunWaitsEngine.emptyRunWaits(baseWorld.copy(blockSections = true), leaving, line, 20L, probe))
        assertFalse(EmptyRunWaitsEngine.emptyRunWaits(baseWorld, leaving, line.copy(isRing = true), 20L, probe))
        assertFalse(EmptyRunWaitsEngine.emptyRunWaits(baseWorld, leaving, line, 7L, probe))
        assertFalse(EmptyRunWaitsEngine.emptyRunWaits(baseWorld, leaving.copy(movementEdges = emptyList()), line, 20L, probe))
        assertEquals("lazy singleHops must not run when earlier guards fail", 0, calls)
    }

    // endregion

    // region 3. Swift 6.4.4 golden SHA-256 parity sweeps

    @Test
    fun swiftParitySweepGroup1GraphPlatformSounds() {
        val out = mutableListOf<String>()
        val rng = SweepRng(2178_01uL)

        // 1a. TrackGraph
        val specialIds = listOf(Long.MIN_VALUE, -1_000_000L, -1L, 0L, 1L, 2L, 100L, Long.MAX_VALUE)
        for (a in specialIds) {
            for (b in specialIds) {
                val na = TrackNodeID.node(a)
                val nb = TrackNodeID.node(b)
                val ea = TrackEdgeID.edge(a)
                val eb = TrackEdgeID.edge(b)
                out += "G:$a:$b:${na < nb}:${na == nb}:${optStr(na.networkNumber)}:${ea < eb}:${ea == eb}:${optStr(ea.networkNumber)}"
            }
        }
        repeat(500) {
            val a = rng.nextSigned()
            val b = rng.nextSigned()
            val na = TrackNodeID.node(a)
            val nb = TrackNodeID.node(b)
            val ea = TrackEdgeID.edge(a)
            val eb = TrackEdgeID.edge(b)
            val d1 = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
            val d2 = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
            val t1 = TrackTraversal(ea, d1)
            val t2 = TrackTraversal(eb, d2)
            out += "GR:${na < nb}:${ea < eb}:${d1.rawValue}:${d1.reversed.rawValue}:${t1.reversed == t2}:${t1.reversed.reversed == t1}"
        }
        for (dir in listOf(TrackEdgeDirection.FORWARD, TrackEdgeDirection.BACKWARD)) {
            val enc = MultiRegionJson.encode(dir)
            val dec = decodeOrNull { TrackEdgeDirection.fromJson(enc) }
            out += "GD:${dir.rawValue}:$enc:${dec == dir}"
        }
        for (raw in listOf("\"forward\"", "\"backward\"", "\"\"", "\"FORWARD\"", "\"left\"", "null", "123", "{}")) {
            val dec = decodeOrNull { TrackEdgeDirection.fromJson(raw) }
            out += "GDJ:$raw:${dec?.rawValue ?: "ERR"}"
        }

        // 1b. TrackPlatform
        val plats = mutableListOf(
            TrackPlatform(1L, TrackEdgeID.edge(1), 0L, 100L),
            TrackPlatform(2L, TrackEdgeID.edge(1), 100L, 200L),
            TrackPlatform(1L, TrackEdgeID.edge(1), 50L, 150L),
            TrackPlatform(1L, TrackEdgeID.edge(1), 50L, 50L),
            TrackPlatform(1L, TrackEdgeID.edge(1), 0L, 0L),
            TrackPlatform(1L, TrackEdgeID.edge(1), 100L, 100L),
            TrackPlatform(2L, TrackEdgeID.edge(1), 0L, 100L),
            TrackPlatform(1L, TrackEdgeID.edge(2), 0L, 100L),
            TrackPlatform(-5L, TrackEdgeID.edge(1), -100L, 50L),
        )
        repeat(250) {
            val st = rng.nextLong(10L) - 2L
            val ed = rng.nextLong(5L) + 1L
            val s = rng.nextLong(500L) - 50L
            val e = s + rng.nextLong(300L) - 20L
            plats += TrackPlatform(st, TrackEdgeID.edge(ed), s, e)
        }
        for (i in 0 until 2_000) {
            val p = plats[rng.nextInt(plats.size)]
            val q = plats[rng.nextInt(plats.size)]
            out += "TP:$i:${p.length}:${p < q}:${q < p}:${p == q}:${p.overlaps(q)}:${q.overlaps(p)}"
        }
        for (p in plats) {
            val enc = MultiRegionJson.encode(p)
            val dec = decodeOrNull { TrackPlatform.fromJson(enc) }
            out += "TPJ:$enc:${dec == p}"
        }
        val badPlatJsons = listOf(
            """{"station":1,"edge":0,"start":0,"end":100}""",
            """{"station":1,"edge":-1,"start":0,"end":100}""",
            """{"station":0,"edge":1,"start":0,"end":100}""",
            """{"station":-5,"edge":1,"start":200,"end":100}""",
            """{"station":1,"edge":1,"start":0,"end":100,"extra":7}""",
            """{"edge":1,"start":0,"end":100}""",
            """{"station":1,"start":0,"end":100}""",
            """{"station":1,"edge":1,"end":100}""",
            """{"station":1,"edge":1,"start":0}""",
            """{"station":1,"edge":null,"start":0,"end":100}""",
            """{"station":"1","edge":1,"start":0,"end":100}""",
            """[]""",
            """null""",
        )
        for (j in badPlatJsons) {
            val p = decodeOrNull { TrackPlatform.fromJson(j) }
            if (p != null) {
                out += "TPB:OK:${p.station}:${p.edge.networkNumber ?: -999}:${p.start}:${p.end}"
            } else {
                out += "TPB:ERR"
            }
        }

        // 1c. StationSounds
        for (chime in StationChime.entries) {
            val enc = MultiRegionJson.encode(chime)
            val dec = decodeOrNull { StationChime.fromJson(enc) }
            out += "SC:${chime.rawValue}:$enc:${dec == chime}"
        }
        for (raw in listOf("\"local\"", "\"metro\"", "\"tourist\"", "\"\"", "\"LOCAL\"", "\"bell\"", "null", "1")) {
            out += "SCJ:$raw:${decodeOrNull { StationChime.fromJson(raw) }?.rawValue ?: "ERR"}"
        }
        for (mel in DepartureMelody.entries) {
            val enc = MultiRegionJson.encode(mel)
            val dec = decodeOrNull { DepartureMelody.fromJson(enc) }
            out += "DM:${mel.rawValue}:$enc:${dec == mel}"
        }
        for (raw in listOf("\"a\"", "\"f\"", "\"g\"", "\"A\"", "\"\"", "null", "0")) {
            out += "DMJ:$raw:${decodeOrNull { DepartureMelody.fromJson(raw) }?.rawValue ?: "ERR"}"
        }
        val assigned = mutableListOf<AssignedDepartureMelody>()
        for (mel in DepartureMelody.entries) assigned += AssignedDepartureMelody.Official(mel)
        for (id in listOf(Long.MIN_VALUE, -100L, -1L, 0L, 1L, 16L, 999_999L, Long.MAX_VALUE)) {
            assigned += AssignedDepartureMelody.Player(id)
        }
        for (a in assigned) {
            val enc = MultiRegionJson.encode(a)
            val dec = decodeOrNull { AssignedDepartureMelody.fromJson(enc) }
            out += "AM:$enc:${dec == a}"
        }
        val assignedJsons = listOf(
            """{}""",
            """{"official":"a"}""",
            """{"official":"f"}""",
            """{"player":1}""",
            """{"player":0}""",
            """{"player":-7}""",
            """{"official":"a","player":1}""",
            """{"official":"a","extra":99}""",
            """{"player":5,"extra":"ok"}""",
            """{"other":1}""",
            """{"official":null}""",
            """{"player":null}""",
            """{"official":"g"}""",
            """{"player":"1"}""",
            """{"official":"a","player":null}""",
            """[]""",
            """"a"""",
            """42""",
            """null""",
        )
        for (j in assignedJsons) {
            val a = decodeOrNull { AssignedDepartureMelody.fromJson(j) }
            out += when (a) {
                is AssignedDepartureMelody.Official -> "AMJ:OK:O:${a.melody.rawValue}"
                is AssignedDepartureMelody.Player -> "AMJ:OK:P:${a.id}"
                null -> "AMJ:ERR"
            }
        }

        assertEquals(GROUP1_LINES, out.size)
        assertEquals(GROUP1_SHA256, sha256(out.joinToString("\n", postfix = "\n")))
    }

    @Test
    fun swiftParitySweepGroup2LengthPerformance() {
        val out = mutableListOf<String>()
        val rng = SweepRng(2178_02uL)

        // 2a. TrainLength
        out += "TL:C:${TrainLengthEngine.CAR_LENGTH}:${TrainLengthEngine.MINIMUM_CARS}:${TrainLengthEngine.MAXIMUM_CARS}:${TrainLengthEngine.REAL_STANDARD_CAR_LENGTH}"
        for (real in listOf(false, true)) {
            out += "TL:P:nil:$real:${TrainLengthEngine.carPitch(null, real)}"
            for (type in RollingStockType.entries) {
                out += "TL:P:${type.code}:$real:${TrainLengthEngine.carPitch(type, real)}:${TrainLengthEngine.carLength(type)}"
            }
        }
        for (pitch in 0L..2_000L) {
            out += "TL:I:$pitch:${TrainLengthEngine.isCarPitch(pitch)}"
        }
        for (pitch in listOf(Long.MIN_VALUE, -1_024L, -1L, 2_001L, 10_000L, Long.MAX_VALUE)) {
            out += "TL:IE:$pitch:${TrainLengthEngine.isCarPitch(pitch)}"
        }
        val validPitches = (
            listOf(TrainLengthEngine.CAR_LENGTH, TrainLengthEngine.REAL_STANDARD_CAR_LENGTH) +
                RollingStockType.entries.map { TrainLengthEngine.carLength(it) }
            ).toSet().sorted()
        for (pitch in validPitches) {
            for (cars in listOf(0, 1, 2, 3, 4, 8, 12, 16, 100)) {
                out += "TL:L:$cars:$pitch:${TrainLengthEngine.length(cars, pitch)}"
            }
        }
        repeat(500) {
            val m = rng.nextLong(100L)
            val d = rng.nextLong(10L)
            out += "TL:W:$m:$d:${TrainLengthEngine.worldUnits(m, d)}"
        }

        // 2b. TrainPerformanceCatalog & TrainPerformance
        out += "TP:COUNT:${TrainPerformanceCatalog.builtIn.size}"
        for ((idx, row) in TrainPerformanceCatalog.builtIn.withIndex()) {
            val p = row.performance
            val enc = MultiRegionJson.encode(p)
            val dec = decodeOrNull { TrainPerformance.fromJson(enc) }
            val looked = TrainPerformanceCatalog.spec(row.code)
            out += "TP:ROW:$idx:${row.code}:${p.acceleration}:${p.braking}:${p.topSpeed}:" +
                "${optStr(p.alternativeAcceleration)}:${optStr(p.alternativeBraking)}:" +
                "${optStr(p.coast?.deceleration)}:${optStr(p.coast?.speedRatio)}:" +
                "${p.isValid}:${p.isHighSpeed}:$enc:${dec == p}:${looked == row}"
        }
        for (unknown in listOf("", "Standard", "STANDARD", "hsr", "taroko ", "unknown", "emu3001")) {
            out += "TP:UNK:$unknown:${TrainPerformanceCatalog.spec(unknown) == null}"
        }

        val rateSamples = listOf(
            -100L, -1L, 0L, 1L, 450L, 1_400L, 1_500L, 2_000L, 2_700L, 300L,
            TrainPerformance.MAXIMUM_RATE - 1L, TrainPerformance.MAXIMUM_RATE, TrainPerformance.MAXIMUM_RATE + 1L,
        )
        val ratioSamples = listOf(-10L, -1L, 0L, 1L, 450L, 999L, 1_000L, 1_001L)
        for (i in 0 until 2_000) {
            val acc = if (i < 50) {
                rateSamples[rng.nextInt(rateSamples.size)]
            } else if (rng.nextInt(5) == 0) {
                rateSamples[rng.nextInt(rateSamples.size)]
            } else {
                rng.nextLong(5_000L) + 1L
            }
            val brk = if (rng.nextInt(5) == 0) rateSamples[rng.nextInt(rateSamples.size)] else rng.nextLong(5_000L) + 1L
            val top = if (rng.nextInt(5) == 0) rateSamples[rng.nextInt(rateSamples.size)] else rng.nextLong(500L) + 1L
            val altA = if (rng.nextInt(3) == 0) rateSamples[rng.nextInt(rateSamples.size)] else null
            val altB = if (rng.nextInt(3) == 0) rateSamples[rng.nextInt(rateSamples.size)] else null
            val coast = if (rng.nextInt(3) == 0) {
                val decel = when {
                    rng.nextInt(3) == 0 -> brk
                    rng.nextInt(3) == 0 -> brk - 1L
                    else -> rateSamples[rng.nextInt(rateSamples.size)]
                }
                val ratio = ratioSamples[rng.nextInt(ratioSamples.size)]
                TrainPerformance.Coast(decel, ratio)
            } else {
                null
            }
            val perf = TrainPerformance(acc, brk, top, altA, altB, coast)
            val enc = MultiRegionJson.encode(perf)
            val dec = decodeOrNull { TrainPerformance.fromJson(enc) }
            out += "TP:S:$i:${perf.isValid}:${perf.isHighSpeed}:${dec == perf}:$enc"
        }
        for (top in listOf(1L, 100L, 299L, 300L, 301L, 500L, TrainPerformance.MAXIMUM_RATE)) {
            val p = TrainPerformance(
                acceleration = 1_400L,
                braking = 1_500L,
                topSpeed = top,
                alternativeAcceleration = 2_000L,
                alternativeBraking = 2_700L,
                coast = TrainPerformance.Coast(450L, 450L),
            )
            out += "TP:HS:$top:${p.isValid}:${p.isHighSpeed}"
        }
        val nullJsons = listOf(
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"alternativeAcceleration":null}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"alternativeBraking":null}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"coast":null}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110}""",
            """{"acceleration":0,"braking":2500,"topSpeed":110}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"coast":{"deceleration":2500,"speedRatio":500}}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"coast":{"deceleration":2499,"speedRatio":999}}""",
            """{"acceleration":1500,"braking":2500,"topSpeed":110,"coast":{"deceleration":2499,"speedRatio":1000}}""",
        )
        for (j in nullJsons) {
            out += "TP:NJ:${decodeOrNull { TrainPerformance.fromJson(j) } != null}"
        }

        assertEquals(GROUP2_LINES, out.size)
        assertEquals(GROUP2_SHA256, sha256(out.joinToString("\n", postfix = "\n")))
    }

    @Test
    fun swiftParitySweepGroup3LineIndexPieces() {
        val out = mutableListOf<String>()
        val rng = SweepRng(2178_03uL)

        // 3a. TrainLineIndex
        for (scenario in 0 until 300) {
            val idx = TrainLineIndex()
            var currentLines = emptyList<TrainLineIndexLine>()
            for (step in 0 until 8) {
                if (step == 0 || rng.nextInt(5) != 0) {
                    val lineCount = rng.nextInt(6)
                    val nextLines = mutableListOf<TrainLineIndexLine>()
                    for (li in 0 until lineCount) {
                        val lineId = if (li > 0 && rng.nextInt(4) == 0) {
                            nextLines[rng.nextInt(nextLines.size)].id
                        } else {
                            rng.nextInt(6).toLong() + 1L
                        }
                        val baseCount = rng.nextInt(4)
                        val baseTrains = List(baseCount) { rng.nextInt(12).toLong() + 1L }
                        val patCount = rng.nextInt(3)
                        val patTrains = List(patCount) {
                            val ptCount = rng.nextInt(3)
                            List(ptCount) { rng.nextInt(12).toLong() + 1L }
                        }
                        val isRing = rng.nextInt(3) == 0
                        nextLines += TrainLineIndexLine(
                            id = lineId,
                            trains = baseTrains,
                            patternTrains = patTrains,
                            isRing = isRing,
                        )
                    }
                    currentLines = nextLines
                }
                val parts = mutableListOf<String>()
                for (tid in listOf(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 9L, 10L, 11L, 12L, 99L)) {
                    val i = TrainLineIndexEngine.assignedLineIndex(tid, currentLines, idx)
                    val r = idx.isOnRing(tid, currentLines)
                    parts += "${optStr(i)}/${if (r) 1 else 0}"
                }
                out += "TLI:$scenario:$step:${parts.joinToString(",")}"
            }
        }

        // 3b. TrackPieces
        val systems = listOf(
            RollingStockTrackSystem.CONVENTIONAL,
            RollingStockTrackSystem.CONVENTIONAL,
            RollingStockTrackSystem.CONVENTIONAL,
            RollingStockTrackSystem.STRADDLE,
            RollingStockTrackSystem.MAGLEV,
            RollingStockTrackSystem.SUSPENDED,
        )
        val gauges = listOf(
            RollingStockTrackGauge.CAPE,
            RollingStockTrackGauge.STANDARD,
            RollingStockTrackGauge.SHINKANSEN,
            RollingStockTrackGauge.FOREST,
            RollingStockTrackGauge.BROAD,
            RollingStockTrackGauge(
                setOf(RollingStockRailGauge.CAPE, RollingStockRailGauge.STANDARD),
                RollingStockLoadingGauge.SHINKANSEN,
            ),
            RollingStockTrackGauge(
                setOf(RollingStockRailGauge.FOREST, RollingStockRailGauge.CAPE),
                RollingStockLoadingGauge.CONVENTIONAL,
            ),
        )
        for (netIdx in 0 until 250) {
            val nodeCount = rng.nextInt(18) + 2
            val nodePositions = mutableListOf<WorldCoordinate>()
            val nodes = mutableListOf<TrackPiecesNode>()
            for (n in 0 until nodeCount) {
                nodePositions += WorldCoordinate(n.toLong() * 65_536L, (n % 4).toLong() * 32_768L)
                nodes += TrackPiecesNode(TrackNodeID.node(n + 1))
            }
            val edgeCount = rng.nextInt(25)
            val edges = mutableListOf<TrackPiecesEdge>()
            val edgeLengths = HashMap<TrackEdgeID, Long>()
            var nextEdge = 1L
            repeat(edgeCount) {
                val a = rng.nextInt(nodeCount)
                var b = rng.nextInt(nodeCount)
                if (a == b) b = (a + 1) % nodeCount
                val geom = TrackGeometry.of(nodePositions[a], nodePositions[b])
                if (geom != null) {
                    val sys = systems[rng.nextInt(systems.size)]
                    val gauge = gauges[rng.nextInt(gauges.size)]
                    val eid = TrackEdgeID.edge(nextEdge)
                    nextEdge += 1L
                    edges += TrackPiecesEdge(eid, nodes[a].id, nodes[b].id, sys, gauge)
                    edgeLengths[eid] = geom.length
                }
            }
            val platforms = mutableListOf<TrackPlatform>()
            val usedOnEdge = HashMap<TrackEdgeID, Long>()
            for (st in 1L..6L) {
                val pCount = if (edges.isEmpty()) 0 else rng.nextInt(4)
                repeat(pCount) {
                    val eid = edges[rng.nextInt(edges.size)].id
                    val cur = usedOnEdge[eid] ?: 0L
                    val eLen = edgeLengths[eid]
                    if (eLen != null && cur + 1_024L <= eLen) {
                        platforms += TrackPlatform(st, eid, cur, cur + 1_024L)
                        usedOnEdge[eid] = cur + 1_024L
                    }
                }
            }
            val net = TrackPiecesNetwork(nodes, edges, platforms)
            val pieces = TrackPieces(net)
            val edgeStr = (edges.map { it.id } + TrackEdgeID.edge(999)).joinToString(",") { optStr(pieces.piece(it)) }
            val stStr = (1L..7L).joinToString(";") { st ->
                pieces.pieces(ofStation = st).sorted().joinToString(".")
            }
            val lineStrs = mutableListOf<String>()
            repeat(8) {
                val stopCount = rng.nextInt(5) + 2
                val stops = List(stopCount) { rng.nextInt(6).toLong() + 1L }
                val isRing = rng.nextInt(4) == 0
                val patCalls = mutableListOf<List<Int>>()
                if (!isRing && stopCount >= 3 && rng.nextBool()) {
                    patCalls += listOf(0, stopCount - 1)
                    if (rng.nextBool()) {
                        patCalls += listOf(0, 1)
                    }
                }
                val line = TrackPiecesLine(stops = stops, patternCalls = patCalls, isRing = isRing)
                lineStrs += pieces.pieces(line).sorted().joinToString(".")
            }
            val gMap = pieces.gauges()
            val gaugeStr = gMap.keys.sorted().joinToString(";") { k ->
                "$k=" + gMap.getValue(k).map { it.code }.sorted().joinToString("|")
            }
            out += "TPN:$netIdx:E[$edgeStr]:S[$stStr]:L[${lineStrs.joinToString("/")}]:G[$gaugeStr]"
        }

        assertEquals(GROUP3_LINES, out.size)
        assertEquals(GROUP3_SHA256, sha256(out.joinToString("\n", postfix = "\n")))
    }

    @Test
    fun swiftParitySweepGroup4StationStopCurveSpeed() {
        val out = mutableListOf<String>()
        val rng = SweepRng(2178_04uL)

        // 4a. StationStop: 250 worlds
        for (wIdx in 0 until 250) {
            val edgeCount = rng.nextInt(5) + 1
            val edges = mutableListOf<StationStopEdge>()
            for (e in 0 until edgeCount) {
                val len = (rng.nextLong(20L) + 4L) * 1_024L
                edges += StationStopEdge(TrackEdgeID.edge(e + 1), len)
            }
            val stationCount = rng.nextInt(5) + 1
            val stationIds = (1L..stationCount.toLong()).toList()
            val platforms = mutableListOf<TrackPlatform>()
            for (edge in edges) {
                var pos = if (rng.nextBool()) 0L else rng.nextLong(2_048L)
                while (pos + 1_024L <= edge.length) {
                    val pLen = minOf(edge.length - pos, (rng.nextLong(6L) + 1L) * 1_024L)
                    val sid = stationIds[rng.nextInt(stationIds.size)]
                    platforms += TrackPlatform(sid, edge.id, pos, pos + pLen)
                    pos += pLen + if (rng.nextBool()) 0L else rng.nextLong(2_048L)
                }
            }
            val net = StationStopNetwork(edges, platforms)
            val trains = mutableListOf<StationStopTrain>()
            for (tid in 1L..10L) {
                val cars = rng.nextInt(6) + 1
                val carPitch = if (rng.nextBool()) TrainLengthEngine.CAR_LENGTH else TrainLengthEngine.REAL_STANDARD_CAR_LENGTH
                val trainLen = TrainLengthEngine.length(cars, carPitch)
                var position: StationStopPosition? = null
                var movement = StationStopMovement()
                var trailEdges = emptyList<TrackEdgeID>()
                if (rng.nextInt(6) != 0) {
                    val ei = rng.nextInt(edges.size)
                    val eid = if (rng.nextInt(12) == 0) TrackEdgeID.edge(999) else edges[ei].id
                    val len = edges[ei].length
                    val dir = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                    val mode = rng.nextInt(5)
                    val offset: Long
                    var end: Long? = null
                    when (mode) {
                        0 -> {
                            offset = len
                            end = null
                        }
                        1 -> {
                            offset = rng.nextLong(len + 1L)
                            end = offset
                        }
                        2 -> {
                            offset = rng.nextLong(len + 1L)
                            end = rng.nextLong(len + 1L)
                        }
                        3 -> {
                            val p = net.platformsOn(edges[ei].id).firstOrNull()
                            if (p != null) {
                                val ch = if (rng.nextBool()) p.start else p.end
                                offset = if (dir == TrackEdgeDirection.FORWARD) ch else len - ch
                                end = if (offset == len) null else offset
                            } else {
                                offset = len
                                end = null
                            }
                        }
                        else -> {
                            offset = 0L
                            end = 0L
                        }
                    }
                    position = StationStopPosition(TrackTraversal(eid, dir), offset)
                    val remMode = rng.nextInt(3)
                    movement = when (remMode) {
                        0 -> StationStopMovement(edges = emptyList(), cursor = 0, end = end)
                        1 -> StationStopMovement(edges = listOf(edges[0].id), cursor = 1, end = end)
                        else -> StationStopMovement(edges = listOf(edges[0].id), cursor = 0, end = end)
                    }
                    if (rng.nextInt(4) == 0) {
                        trailEdges = listOf(edges[0].id)
                    }
                }
                trains += StationStopTrain(tid, position, movement, trailEdges, trainLen)
            }
            val world = StationStopWorld(net, trains)
            val parts = mutableListOf<String>()
            for (tid in (1L..10L).toList() + 99L) {
                val train = world.train(tid)
                val sp = train?.let { StationStopEngine.standingPoint(net, it) }
                val spStr = sp?.let { "${it.edge.networkNumber ?: -1}@${it.chainage}" } ?: "nil"
                val stopped = StationStopEngine.stationsStoppedAt(world, tid).joinToString(".")
                val isStopBits = stationIds.joinToString("") { sid ->
                    if (train != null && StationStopEngine.isStopped(net, train, sid)) "1" else "0"
                }
                val along = StationStopEngine.trackPlatformsAlongWholeTrain(world, tid)
                    .joinToString(",") { "${it.station}:${it.start}-${it.end}" }
                val beside = StationStopEngine.stationsBesideWholeTrain(world, tid).joinToString(".")
                parts += "$spStr|$stopped|$isStopBits|$along|$beside"
            }
            out += "SS:$wIdx:${parts.joinToString(";")}"
        }

        // 4b. CurveSpeedRuns toggle + curved chain
        run {
            var s = CurveSpeedRunState()
            out += "CSR:TOG0:${s.curveSpeedLimits}"
            s = CurveSpeedRunsEngine.setCurveSpeedLimits(s, false)
            out += "CSR:TOG1:${s.curveSpeedLimits}"
            s = CurveSpeedRunsEngine.setCurveSpeedLimits(s, true)
            out += "CSR:TOG2:${s.curveSpeedLimits}"
            s = CurveSpeedRunsEngine.setCurveSpeedLimits(s, true)
            out += "CSR:TOG3:${s.curveSpeedLimits}"
            s = CurveSpeedRunsEngine.setCurveSpeedLimits(s, false)
            out += "CSR:TOG4:${s.curveSpeedLimits}"
        }

        run {
            val r1 = 300L * 64L
            val k1 = r1 * 5_523L / 10_000L
            val r2 = 600L * 64L
            val k2 = r2 * 5_523L / 10_000L
            val r3 = 150L * 64L
            val k3 = r3 * 5_523L / 10_000L
            val p0 = WorldCoordinate(65_536L, 65_536L)
            val p1 = WorldCoordinate(p0.x + 64_000L, p0.y)
            val p2 = WorldCoordinate(p1.x + r1, p1.y + r1)
            val p3 = WorldCoordinate(p2.x, p2.y + 32_000L)
            val p4 = WorldCoordinate(p3.x + r2, p3.y + r2)
            val p5 = WorldCoordinate(p4.x + r3, p4.y - r3)
            val p6 = WorldCoordinate(65_536L, 500_000L)
            val p7 = WorldCoordinate(129_536L, 500_000L)

            fun makeEdge(
                id: Int,
                fromId: Int,
                toId: Int,
                start: WorldCoordinate,
                end: WorldCoordinate,
                curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
            ): CurveSpeedRunEdge {
                val geom = checkNotNull(TrackGeometry.of(start, end, curve))
                val csCurve = when (curve) {
                    TrackClearanceCurve.Straight -> CurveSpeedCurve.Straight
                    is TrackClearanceCurve.Cubic -> CurveSpeedCurve.Cubic(
                        CurveSpeedPlanPoint(curve.control1.x, curve.control1.y),
                        CurveSpeedPlanPoint(curve.control2.x, curve.control2.y),
                    )
                }
                val limits = CurveSpeedLimitEngine.limits(
                    from = CurveSpeedPlanPoint(start.x, start.y),
                    to = CurveSpeedPlanPoint(end.x, end.y),
                    curve = csCurve,
                    length = geom.length,
                )
                return CurveSpeedRunEdge(
                    id = TrackEdgeID.edge(id),
                    from = TrackNodeID.node(fromId),
                    to = TrackNodeID.node(toId),
                    length = geom.length,
                    speedLimits = limits,
                )
            }

            val e1 = makeEdge(1, 1, 2, p0, p1)
            val e2 = makeEdge(
                2, 2, 3, p1, p2,
                TrackClearanceCurve.Cubic(CatalogPlanPoint(p1.x + k1, p1.y), CatalogPlanPoint(p2.x, p2.y - k1)),
            )
            val e3 = makeEdge(3, 3, 4, p2, p3)
            val e4 = makeEdge(
                4, 4, 5, p3, p4,
                TrackClearanceCurve.Cubic(CatalogPlanPoint(p3.x, p3.y + k2), CatalogPlanPoint(p4.x - k2, p4.y)),
            )
            val e5 = makeEdge(
                5, 5, 6, p4, p5,
                TrackClearanceCurve.Cubic(CatalogPlanPoint(p4.x + k3, p4.y), CatalogPlanPoint(p5.x, p5.y + k3)),
            )
            val e6 = makeEdge(6, 7, 8, p6, p7)
            val chain = listOf(e1.id, e2.id, e3.id, e4.id, e5.id)
            val allEdges = listOf(e1, e2, e3, e4, e5, e6)
            val net = CurveSpeedRunNetwork(allEdges)
            for (e in allEdges) {
                val lims = e.speedLimits.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }
                out += "CSR:EDGE:${e.id.networkNumber}:${e.from.networkNumber}:${e.to.networkNumber}:${e.length}:[$lims]"
            }
            var state = CurveSpeedRunState(curveSpeedLimits = false, network = net)
            val topSpeeds = listOf(40L, 60L, 75L, 80L, 105L, 110L, 135L, 300L)
            for (q in 0 until 400) {
                state = CurveSpeedRunsEngine.setCurveSpeedLimits(state, q % 5 != 0)
                val forward = rng.nextBool()
                val startIdx = rng.nextInt(chain.size)
                val startEdge = chain[startIdx]
                val startLen = net.edge(startEdge)!!.length
                val dir = if (forward) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                val offset = rng.nextLong(startLen + 1L)
                val remLen = rng.nextInt(5)
                val rem = mutableListOf<TrackEdgeID>()
                var curIdx = startIdx
                for (step in 0 until remLen) {
                    if (rng.nextInt(10) == 0) {
                        rem += if (rng.nextBool()) e6.id else TrackEdgeID.edge(999)
                        break
                    }
                    val nextIdx = if (forward) curIdx + 1 else curIdx - 1
                    if (nextIdx in chain.indices) {
                        rem += chain[nextIdx]
                        curIdx = nextIdx
                    } else {
                        break
                    }
                }
                val prefixCount = rng.nextInt(3)
                val fullEdges = List(prefixCount) { e6.id } + rem
                val cursor = if (fullEdges.isEmpty()) 0 else prefixCount
                val cars = rng.nextInt(12) + 1
                val carPitch = if (rng.nextBool()) TrainLengthEngine.CAR_LENGTH else TrainLengthEngine.REAL_STANDARD_CAR_LENGTH
                val trainLen = TrainLengthEngine.length(cars, carPitch)
                val top = topSpeeds[rng.nextInt(topSpeeds.size)]
                val pos = if (rng.nextInt(15) != 0) CurveSpeedRunPosition(TrackTraversal(startEdge, dir), offset) else null
                val train = CurveSpeedRunTrain(
                    id = q.toLong() + 1L,
                    position = pos,
                    movement = CurveSpeedRunMovement(fullEdges, cursor),
                    length = trainLen,
                    topSpeed = top,
                )
                val dist = rng.nextLong(250_000L)
                val ahead = CurveSpeedRunsEngine.speedLimitsAhead(state, train, dist)
                val aheadStr = ahead.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }

                val pathTraversals = mutableListOf<TrackTraversal>()
                var node = net.edge(startEdge)?.end(dir)
                for (id in rem) {
                    val at = node ?: break
                    val edge = net.edge(id) ?: break
                    val tr = edge.traversalLeaving(at) ?: break
                    pathTraversals += tr
                    node = edge.end(tr.direction)
                }
                val placement = CurveSpeedRunPlacement(
                    position = CurveSpeedRunPosition(TrackTraversal(startEdge, dir), offset),
                    length = trainLen,
                )
                val path = CurveSpeedRunPath(traversals = pathTraversals, end = null, distance = dist)
                val along = CurveSpeedRunsEngine.speedLimits(state, placement, path, below = top)
                val alongStr = along.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }
                out += "CSR:Q:$q:A[$aheadStr]:P[$alongStr]"
            }
        }

        // 4c. followsRealTimetable: 200 scenarios
        for (s in 0 until 200) {
            val lCount = rng.nextInt(5)
            val lines = List(lCount) { li ->
                val hasRuns = rng.nextBool()
                val tCount = rng.nextInt(4)
                val trains = List(tCount) { rng.nextInt(8).toLong() + 1L }
                CurveSpeedRunLine(id = li.toLong() + 1L, trains = trains, hasRuns = hasRuns)
            }
            val bits = (1L..9L).joinToString("") { tid ->
                if (CurveSpeedRunsEngine.followsRealTimetable(lines, tid)) "1" else "0"
            }
            out += "CSR:RT:$s:$bits"
        }

        assertEquals(GROUP4_LINES, out.size)
        assertEquals(GROUP4_SHA256, sha256(out.joinToString("\n", postfix = "\n")))
    }

    @Test
    fun swiftParitySweepGroup5EmptyRunWaits() {
        val out = mutableListOf<String>()
        val rng = SweepRng(2178_05uL)

        val edges = (1..6).map { TrackEdgeID.edge(it) }
        val stations = (1L..6L).toList()
        val extraStation = 7L
        val basePlatforms = (0 until 6).map { i ->
            TrackPlatform(stations[i], edges[i], 2_000L, 6_000L)
        } + TrackPlatform(extraStation, edges[2], 0L, 2_000L)
        val baseNet = StationStopNetwork(
            edges = edges.map { StationStopEdge(it, 20_000L) },
            platforms = basePlatforms,
        )
        val latestSecond = 2L * GameTime.SECONDS_PER_DAY

        for (idx in 0 until 400) {
            val tc = rng.nextInt(8) != 0
            val block = rng.nextInt(8) == 0
            val day = if (rng.nextInt(10) == 0) 0L else rng.nextLong(14L)
            val secInDay = rng.nextLong(GameTime.SECONDS_PER_DAY)
            val clockNow = GameTime(day * GameTime.SECONDS_PER_DAY + secInDay)

            val isRing = rng.nextInt(12) == 0
            val runHours = if (rng.nextInt(4) == 0) {
                val f = rng.nextLong(60_000L)
                val l = f + rng.nextLong(40_000L)
                EmptyRunWaitsRunHours(f, l)
            } else {
                null
            }
            val runCount = rng.nextInt(6)
            val runs = List(runCount) {
                val rFrom = rng.nextInt(6)
                var rTo = rng.nextInt(6)
                if (rTo == rFrom) rTo = (rFrom + 1) % 6
                val mode = rng.nextInt(5)
                val dep = when (mode) {
                    0 -> maxOf(0L, minOf(latestSecond - 100L, secInDay + rng.nextLong(4_000L) - 1_500L))
                    1 -> maxOf(0L, minOf(latestSecond - 100L, secInDay - EmptyRunWaitsEngine.EMPTY_RUN_WAITS_FOR_LATE + rng.nextLong(5L) - 2L))
                    2 -> maxOf(0L, minOf(latestSecond - 100L, secInDay + GameTime.SECONDS_PER_DAY + rng.nextLong(1_200L) - 600L))
                    3 -> maxOf(0L, minOf(latestSecond - 100L, secInDay + 8L * 60L + rng.nextLong(1_800L)))
                    else -> rng.nextLong(latestSecond - 100L)
                }
                val daysMask = if (rng.nextBool()) EmptyRunWaitsRun.EVERY_DAY else rng.nextInt(127) + 1
                EmptyRunWaitsRun(
                    from = rFrom,
                    to = rTo,
                    times = listOf(EmptyRunWaitsRunTime(dep, dep), EmptyRunWaitsRunTime(dep + 60L, dep + 60L)),
                    days = daysMask,
                )
            }
            val line = EmptyRunWaitsLine(id = 1L, stops = stations, isRing = isRing, runs = runs, runHours = runHours)

            val standStop = rng.nextInt(7)
            val standing = if (standStop < 6) {
                StationStopTrain(
                    id = 1L,
                    position = StationStopPosition(TrackTraversal(edges[standStop], TrackEdgeDirection.FORWARD), 6_000L),
                    movement = StationStopMovement(end = 6_000L),
                )
            } else {
                StationStopTrain(id = 1L)
            }
            val dirMode = rng.nextInt(4)
            val moveEdges = mutableListOf<TrackEdgeID>()
            if (standStop < 6) {
                when (dirMode) {
                    0 -> {
                        val span = rng.nextInt(6 - standStop)
                        for (k in 1..maxOf(1, span)) {
                            if (standStop + k < 6) moveEdges += edges[standStop + k]
                        }
                    }
                    1 -> {
                        val span = rng.nextInt(standStop + 1)
                        for (k in 1..maxOf(1, span)) {
                            if (standStop - k >= 0) moveEdges += edges[standStop - k]
                        }
                    }
                    2 -> {
                        if (standStop + 1 < 6) moveEdges += edges[standStop + 1]
                        if (standStop - 1 >= 0) moveEdges += edges[standStop - 1]
                    }
                }
            }
            val leaving = EmptyRunWaitsTrain(id = 1L, movementEdges = moveEdges)
            val hopMask = rng.nextInt(32)
            val singleHops = List(5) { (hopMask and (1 shl it)) != 0 }
            val leads = listOf(0L, 7L, 8L, 9L, 20L, 45L)
            val lead = leads[rng.nextInt(leads.size)]
            val world = EmptyRunWaitsWorld(
                isTrafficControlEnabled = tc,
                blockSections = block,
                clockNow = clockNow,
                stationStopWorld = StationStopWorld(baseNet, listOf(standing)),
            )
            val waits = EmptyRunWaitsEngine.emptyRunWaits(world, leaving, line, lead) { singleHops }
            out += "ERW:$idx:${if (waits) 1 else 0}"
        }

        // Targeted boundary tests
        val nowSec = 10L * 3_600L
        val standing = StationStopTrain(
            id = 1L,
            position = StationStopPosition(TrackTraversal(edges[0], TrackEdgeDirection.FORWARD), 6_000L),
            movement = StationStopMovement(end = 6_000L),
        )
        val leaving = EmptyRunWaitsTrain(id = 1L, movementEdges = listOf(edges[1], edges[2]))
        val baseWorld = EmptyRunWaitsWorld(
            isTrafficControlEnabled = true,
            blockSections = false,
            clockNow = GameTime(nowSec),
            stationStopWorld = StationStopWorld(baseNet, listOf(standing)),
        )
        val lead = 20L
        for (delta in listOf(-601L, -600L, -599L, 0L, 1_199L, 1_200L, 1_201L)) {
            val dep = nowSec + delta
            val line = EmptyRunWaitsLine(
                id = 1L,
                stops = stations,
                runs = listOf(
                    EmptyRunWaitsRun(2, 0, listOf(EmptyRunWaitsRunTime(dep, dep), EmptyRunWaitsRunTime(dep + 60L, dep + 60L))),
                ),
            )
            val w = EmptyRunWaitsEngine.emptyRunWaits(baseWorld, leaving, line, lead) { List(5) { true } }
            out += "ERW:DUE:$delta:${if (w) 1 else 0}"
        }
        for ((rf, rt) in listOf(0 to 1, 1 to 0, 1 to 2, 2 to 1, 2 to 3, 3 to 2, 3 to 4, 4 to 3, 4 to 5)) {
            val line = EmptyRunWaitsLine(
                id = 1L,
                stops = stations,
                runs = listOf(
                    EmptyRunWaitsRun(rf, rt, listOf(EmptyRunWaitsRunTime(nowSec, nowSec), EmptyRunWaitsRunTime(nowSec + 60L, nowSec + 60L))),
                ),
            )
            val w = EmptyRunWaitsEngine.emptyRunWaits(baseWorld, leaving, line, lead) { List(5) { true } }
            out += "ERW:DIR:$rf->$rt:${if (w) 1 else 0}"
        }

        // Probe #1: today - 2 midnight rollover (waits since decision 2183)
        run {
            val now2 = 2L * GameTime.SECONDS_PER_DAY + 120L
            val w2 = baseWorld.copy(clockNow = GameTime(now2))
            val dep = 2L * GameTime.SECONDS_PER_DAY - 120L
            val line = EmptyRunWaitsLine(
                id = 1L,
                stops = stations,
                runs = listOf(
                    EmptyRunWaitsRun(2, 0, listOf(EmptyRunWaitsRunTime(dep, dep), EmptyRunWaitsRunTime(dep + 60L, dep + 60L)), days = 1 shl 1),
                ),
            )
            val waits = EmptyRunWaitsEngine.emptyRunWaits(w2, leaving, line, 20L) { List(5) { true } }
            assertTrue("mirrors Swift (today - 2)...(today + 1)", waits)
            out += "ERW:PROBE_TODAY_MINUS_2:${if (waits) 1 else 0}"
        }

        // Probe #2: shared platform boundary where lower-ID station is not on line (waits since decision 2183)
        run {
            val st3 = StationStopTrain(
                id = 1L,
                position = StationStopPosition(TrackTraversal(edges[2], TrackEdgeDirection.FORWARD), 2_000L),
                movement = StationStopMovement(end = 2_000L),
            )
            val w3 = baseWorld.copy(stationStopWorld = StationStopWorld(baseNet, listOf(st3)))
            val lv3 = EmptyRunWaitsTrain(id = 1L, movementEdges = listOf(edges[3], edges[4]))
            val line = EmptyRunWaitsLine(
                id = 1L,
                stops = listOf(extraStation, stations[3], stations[4]),
                runs = listOf(
                    EmptyRunWaitsRun(2, 0, listOf(EmptyRunWaitsRunTime(nowSec, nowSec), EmptyRunWaitsRunTime(nowSec + 60L, nowSec + 60L))),
                ),
            )
            val stopped = StationStopEngine.stationsStoppedAt(w3.stationStopWorld, st3.id)
            val waits = EmptyRunWaitsEngine.emptyRunWaits(w3, lv3, line, 20L) { List(2) { true } }
            assertEquals(listOf(3L, 7L), stopped)
            assertTrue("the station the line calls at counts", waits)
            out += "ERW:PROBE_FIRST_STATION:$stopped:${if (waits) 1 else 0}"
        }

        // Probe #3: near Long.MAX_VALUE: -2_000 fits (true), -1_500 fails fits(onDay:) (false)
        for (margin in listOf(2_000L, 1_500L)) {
            val nowMax = Long.MAX_VALUE - margin
            val w4 = baseWorld.copy(clockNow = GameTime(nowMax))
            val rem = nowMax - GameTime.floorDivide(nowMax, GameTime.SECONDS_PER_DAY) * GameTime.SECONDS_PER_DAY
            val line = EmptyRunWaitsLine(
                id = 1L,
                stops = stations,
                runs = listOf(
                    EmptyRunWaitsRun(2, 0, listOf(EmptyRunWaitsRunTime(rem, rem), EmptyRunWaitsRunTime(rem + 60L, rem + 60L))),
                ),
            )
            val waits = EmptyRunWaitsEngine.emptyRunWaits(w4, leaving, line, 20L) { List(5) { true } }
            assertEquals(margin == 2_000L, waits)
            out += "ERW:NEAR_MAX:$margin:${if (waits) 1 else 0}"
        }

        assertEquals(GROUP5_LINES, out.size)
        assertEquals(GROUP5_SHA256, sha256(out.joinToString("\n", postfix = "\n")))
    }

    // endregion

    companion object {
        private const val GROUP1_LINES = 2_903
        private const val GROUP1_SHA256 = "6b04bf2e5e64a84afa84347c0c95adae18e7400b3bda41559656e4af484a9722"
        private const val GROUP2_LINES = 4_779
        private const val GROUP2_SHA256 = "91077f31c10c326e4575366a54273af545d2ae0594bba6c4235299369ef841c7"
        private const val GROUP3_LINES = 2_650
        private const val GROUP3_SHA256 = "131168b76ca8c6757b4578ff5c4d8461c5755c54b946ab1ccbfb884622ef6b58"
        private const val GROUP4_LINES = 861
        private const val GROUP4_SHA256 = "51145f0568019786d703d807c19d674727340cfc4924626873b74f152c511d03"
        private const val GROUP5_LINES = 420
        private const val GROUP5_SHA256 = "270a1c10773562e4da323347e10fc0a585111ce48e4eb3309c824212bc100b7b"
    }
}
