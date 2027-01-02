package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2197: Android 1:1 port of `Sources/GameCore/World/GameWorld.swift`
 * (5,037 lines, Swift 6.4.4) across 4 modular pure-Kotlin engines:
 *
 * 1. [GameWorldEngine] — world state, types, queries, ID allocation, helpers
 * 2. [GameWorldFourTrackEngine] — Decision 1368 four-track binding management
 * 3. [GameWorldOperationsEngine] — track/station/train/service/line/V3 commands & Decision 691 loop extension
 * 4. [GameWorldCodableEngine] — 91-key Codable wire format, LegacyMap, load-time compatibility & invariants
 *
 * Includes Swift source SHA-256 locks (raw and bare), constant parity checks,
 * zero-float / JDK-17 determinism & single-top-level-object guards, 5 seeded
 * Swift 6.4.4 golden sweeps (including 14 real `SaveFixtures/` round-trips),
 * verified Swift quirk parity checks, and dedicated unit tests.
 */
class GameWorldEnginesTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun fixtureText(name: String): String =
        StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readText()

    private fun sha256(text: String): String {
        val hex = "0123456789abcdef"
        val digest = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        val out = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    private fun encodeSorted(world: GameWorldEngine.GameWorld): String =
        GameWorldCodableEngine.encode(world).replace("\\/", "/")

    private fun decodeWorld(raw: String, madeBeforeSpacing: Boolean = false): String = try {
        val w = GameWorldCodableEngine.decode(raw, madeBeforeSpacing = madeBeforeSpacing)
        "OK:" + sha256(encodeSorted(w))
    } catch (_: Exception) {
        "ERR"
    }

    private class SplitMix64(private var state: ULong) {
        fun nextU64(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextLong(bound: Long): Long = (nextU64() % bound.toULong()).toLong()
    }

    private fun fmtErr(error: GameError): String = when (error) {
        is GameError.InvalidMapSize -> "InvalidMapSize(${error.width},${error.height})"
        is GameError.OutOfBounds -> "OutOfBounds(${error.point.x},${error.point.y})"
        GameError.InvalidName -> "InvalidName"
        is GameError.InsufficientFunds -> "InsufficientFunds(${error.required.amount},${error.available.amount})"
        is GameError.UnknownTrain -> "UnknownTrain(${error.train})"
        is GameError.TrainAlreadyPlaced -> "TrainAlreadyPlaced(${error.train})"
        is GameError.TrainNotPlaced -> "TrainNotPlaced(${error.train})"
        GameError.InvalidTrainPosition -> "InvalidTrainPosition"
        GameError.InvalidMovementRate -> "InvalidMovementRate"
        GameError.InvalidContinuation -> "InvalidContinuation"
        GameError.IdsExhausted -> "IdsExhausted"
        GameError.InvalidTimetable -> "InvalidTimetable"
        is GameError.UnknownStation -> "UnknownStation(${error.station})"
        is GameError.TrainServiceActive -> "TrainServiceActive(${error.train})"
        is GameError.TrainServiceNotActive -> "TrainServiceNotActive(${error.train})"
        is GameError.NoTimetable -> "NoTimetable(${error.train})"
        is GameError.TrainNotAtFirstStop -> "TrainNotAtFirstStop(${error.train})"
        is GameError.UnknownLine -> "UnknownLine(${error.line})"
        GameError.InvalidLineStops -> "InvalidLineStops"
        GameError.InvalidTrainPerformance -> "InvalidTrainPerformance"
        GameError.InvalidLineDwell -> "InvalidLineDwell"
        GameError.InvalidDispatchPattern -> "InvalidDispatchPattern"
        GameError.InvalidServiceWindow -> "InvalidServiceWindow"
        GameError.InvalidTrainsInService -> "InvalidTrainsInService"
        GameError.InvalidServiceDay -> "InvalidServiceDay"
        GameError.InvalidHeadway -> "InvalidHeadway"
        is GameError.TrainOnLine -> "TrainOnLine(${error.train})"
        is GameError.TrainNotOnLine -> "TrainNotOnLine(${error.train})"
        GameError.InvalidLinePattern -> "InvalidLinePattern"
        GameError.InvalidLineRoutePreference -> "InvalidLineRoutePreference"
        GameError.InvalidLineRuns -> "InvalidLineRuns"
        is GameError.UnknownLinePattern -> "UnknownLinePattern(${error.index})"
        GameError.InvalidTrainLength -> "InvalidTrainLength"
        is GameError.UnknownTrackNode -> "UnknownTrackNode(${error.node})"
        is GameError.UnknownTrackEdge -> "UnknownTrackEdge(${error.edge})"
        GameError.InvalidTrackGeometry -> "InvalidTrackGeometry"
        is GameError.TrackNodeInUse -> "TrackNodeInUse(${error.node})"
        is GameError.TrackEdgeInUse -> "TrackEdgeInUse(${error.edge})"
        GameError.TrackTooSteep -> "TrackTooSteep"
        GameError.TurnoutTooSteep -> "TurnoutTooSteep"
        GameError.InvalidTrackStructure -> "InvalidTrackStructure"
        is GameError.TrackConflict -> "TrackConflict(${error.edge})"
        is GameError.TrackTooClose -> "TrackTooClose(${error.edge})"
        is GameError.TracksWouldBeTooClose -> "TracksWouldBeTooClose(${error.first},${error.second})"
        is GameError.TrackEdgeHasPlatform -> "TrackEdgeHasPlatform(${error.edge})"
        is GameError.TrackEdgeInLineRoute -> "TrackEdgeInLineRoute(${error.line})"
        GameError.InvalidPlatform -> "InvalidPlatform"
        is GameError.TrackReserved -> "TrackReserved(${error.train})"
        is GameError.TrackClosed -> "TrackClosed(${error.edge})"
        is GameError.TrainsShareTrack -> "TrainsShareTrack(${error.first},${error.second})"
        is GameError.TrainTypeUnavailable -> "TrainTypeUnavailable(${error.type ?: "nil"})"
        is GameError.TrainInService -> "TrainInService(${error.train})"
        is GameError.BuildingOnTrack -> "BuildingOnTrack(${error.edge})"
        GameError.GroundNotLoaded -> "GroundNotLoaded"
        GameError.TrackOverWater -> "TrackOverWater"
        GameError.StructureTooHigh -> "StructureTooHigh"
        GameError.FreightNotEnabled -> "FreightNotEnabled"
        is GameError.MapTileNotOwned -> "MapTileNotOwned(${error.tile.row},${error.tile.column})"
        is GameError.DepotIsLineStop -> "DepotIsLineStop(${error.station})"
        is GameError.NotADepot -> "NotADepot(${error.station})"
        is GameError.DepotInUse -> "DepotInUse(${error.line})"
        is GameError.DepotListedTwice -> "DepotListedTwice(${error.station})"
        is GameError.DepotBlocksLine -> "DepotBlocksLine(${error.line})"
        is GameError.StationIsDepot -> "StationIsDepot(${error.station})"
        is GameError.StationIsSignal -> "StationIsSignal(${error.station})"
        is GameError.StationHasCommerce -> "StationHasCommerce(${error.station})"
        is GameError.StationIsExpanded -> "StationIsExpanded(${error.station})"
        is GameError.TrainCannotClimb -> "TrainCannotClimb(${error.train})"
        is GameError.TrackSystemMismatch -> "TrackSystemMismatch(${error.edge})"
        is GameError.TrainTrackMismatch -> "TrainTrackMismatch(${error.train})"
        is GameError.TrainGaugeMismatch -> "TrainGaugeMismatch(${error.train})"
        is GameError.UnknownPlayerMelody -> "UnknownPlayerMelody(${error.melody})"
        is GameError.OnWater -> "OnWater(${error.row},${error.column})"
        else -> "Other($error)"
    }

    private fun <T> runOutcome(outcome: GameErrorOutcome<T>, fmt: (T) -> String): String = when (outcome) {
        is GameErrorOutcome.Done -> "OK:" + fmt(outcome.value)
        is GameErrorOutcome.Refused -> "ERR:" + fmtErr(outcome.error)
    }

    private fun <T> unwrap(outcome: GameErrorOutcome<T>): T = when (outcome) {
        is GameErrorOutcome.Done -> outcome.value
        is GameErrorOutcome.Refused -> throw AssertionError("Unexpected refusal: ${outcome.error}")
    }

    private fun makeWorld(
        width: Long = 400_000L,
        height: Long = 400_000L,
        balance: Long = 100_000_000_000L,
    ): GameWorldEngine.GameWorld = GameWorldEngine.GameWorld(
        bounds = CatalogWorldBounds(width, height),
        economy = GameEconomy(balance = Money(balance)),
        clock = GameClock(now = GameTime(3_600L)),
    )

    private fun fmtSwiftStringArray(items: List<String>): String =
        "[" + items.joinToString(", ") { "\"$it\"" } + "]"

    private fun fmtSwiftIntArray(items: List<Long>): String =
        "[" + items.joinToString(", ") { "$it" } + "]"

    private fun fmtSwiftIntArrayInt(items: List<Int>): String =
        "[" + items.joinToString(", ") { "$it" } + "]"

    // region 1. Source locks, constants, zero-float / JDK 17 & symbol-isolation guards

    @Test
    fun swiftSourceIsTheOnePorted() {
        val raw = swift("World/GameWorld.swift")
        assertEquals(
            "GameWorld.swift raw content changed: update Kotlin port first, then refresh lock",
            "21ac67ae689487203e29d1bf895016151ccddf04c9ff5411b977d3b465bfce48",
            sha256(raw),
        )
        val bare = raw.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals(
            "GameWorld.swift bare content changed: update Kotlin port first, then refresh lock",
            "dba008383bba79609baed949732df50d868a506f0c17be8ee7de1d7fccc5f0fc",
            sha256(bare),
        )
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: (?:Int64|Int))? = ([\d_]+)""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        assertEquals(
            RailwayNetworkEngine.JUNCTION_ZONE,
            GameWorldEngine.MINIMUM_SPLIT_PIECE,
        )
        assertEquals(
            intConst("World/GameWorld.swift", "loopExtensionMargin"),
            GameWorldEngine.LOOP_EXTENSION_MARGIN,
        )
        assertEquals(
            intConst("Railway/SwitchInterlocking.swift", "switchThrowSeconds"),
            GameWorldEngine.SWITCH_THROW_SECONDS,
        )
        assertEquals(
            intConst("World/LegacyGrid.swift", "tileLength"),
            GameWorldEngine.LEGACY_TILE_LENGTH,
        )
        assertEquals(
            intConst("World/LegacyGrid.swift", "maximumTiles"),
            GameWorldEngine.LEGACY_MAXIMUM_TILES.toLong(),
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "latestClose"),
            GameWorldEngine.SERVICE_WINDOW_LATEST_CLOSE.toLong(),
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "maximum"),
            GameWorldEngine.TRAINS_IN_SERVICE_MAXIMUM.toLong(),
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "dwellMinutes"),
            GameWorldEngine.LINE_DWELL_MINUTES,
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "maximumDwellSeconds"),
            GameWorldEngine.LINE_MAXIMUM_DWELL_SECONDS,
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "terminalDwellMinutes"),
            GameWorldEngine.LINE_TERMINAL_DWELL_MINUTES,
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "minimumHeadwayMinutes"),
            GameWorldEngine.LINE_MINIMUM_HEADWAY_MINUTES,
        )
        assertEquals(
            intConst("Railway/ServiceLine.swift", "maximumLength"),
            GameWorldEngine.LINE_CODE_MAXIMUM_LENGTH.toLong(),
        )
        assertEquals(
            intConst("Railway/RollingStock.swift", "salePercent"),
            GameWorldEngine.ROLLING_STOCK_SALE_PERCENT,
        )
    }

    @Test
    fun enginesArePureIntegerJdk17DeterministicAndSingleTopLevelObject() {
        val engineFiles = mapOf(
            "GameWorldEngine.kt" to "GameWorldEngine",
            "GameWorldFourTrackEngine.kt" to "GameWorldFourTrackEngine",
            "GameWorldOperationsEngine.kt" to "GameWorldOperationsEngine",
            "GameWorldCodableEngine.kt" to "GameWorldCodableEngine",
        )
        val forbidden = Regex("""\b(Double|Float|BreakIterator)\b|java\.time""")
        val topLevelDecl = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:data\s+|sealed\s+|enum\s+|value\s+|abstract\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for ((file, expectedObject) in engineFiles) {
            val src = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$file")
                .readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            val hit = forbidden.find(src)
            assertNull("$file must not use floating point, BreakIterator or java.time (found ${hit?.value})", hit)
            val topLevelNames = topLevelDecl.findAll(src).map { it.groupValues[1] }.toList()
            assertEquals(
                "$file must only declare top-level object $expectedObject to prevent collisions",
                listOf(expectedObject),
                topLevelNames,
            )
        }
    }

    // endregion

    // region 2. Swift 6.4.4 Golden Sweeps (unmodified GameCore)

    @Test
    fun swiftGoldenSweep1InitQueriesIdStations() {
        val out = mutableListOf<String>()
        val rng = SplitMix64(2197_01uL)

        // 1. allocateID & isStrictlyIncreasing
        for (v in listOf(1L, 2L, 100L, Long.MAX_VALUE - 2L, Long.MAX_VALUE - 1L, Long.MAX_VALUE)) {
            out.add(
                "alloc:$v=" + runOutcome(GameWorldEngine.allocateID(v)) { "${it.first},${it.second}" },
            )
        }
        val incCases: List<Pair<List<Long>, Long>> = listOf(
            emptyList<Long>() to 1L,
            emptyList<Long>() to 0L,
            emptyList<Long>() to -1L,
            listOf(1L) to 2L,
            listOf(1L) to 1L,
            listOf(0L) to 5L,
            listOf(1L, 2L, 3L) to 4L,
            listOf(1L, 3L, 2L) to 5L,
            listOf(1L, 2L, 2L) to 5L,
            listOf(1L, 5L) to 5L,
        )
        for ((ids, limit) in incCases) {
            out.add("inc:${fmtSwiftIntArray(ids)}<$limit=${GameWorldEngine.isStrictlyIncreasing(ids, below = limit)}")
        }

        // 2. WorldExtrasBox normalization + ruleModifiers pruning
        val w = makeWorld()
        out.add("extras0:box=${w.worldExtrasBox != null},mods=${w.ruleModifiers == WorldRuleModifiers.STANDARD}")
        val mods = WorldRuleModifiers.STANDARD.copy(
            misbuildRefundPermille = 800,
            misbuildRefundWindowSeconds = 300,
        )
        w.ruleModifiers = mods
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "Taipei", CatalogPlanPoint(10_000L, 10_000L)))
        out.add("extras1:box=${w.worldExtrasBox != null},ledger=${w.misbuildRefundLedger.entries.size},s1=${s1.id.rawValue}")
        w.clock = GameClock(now = GameTime(w.clock.now.seconds + 400L))
        w.ruleModifiers = WorldRuleModifiers.STANDARD
        out.add("extras2:box=${w.worldExtrasBox != null},ledger=${w.misbuildRefundLedger.entries.size}")

        // 3. Name validation (ASCII + Unicode whitespace)
        val names = listOf(
            "", " ", "\t\n\r", "\u00A0", "\u3000", "\u2003\u202F", "A", " 台北 ", "\u3000駅\u00A0",
        )
        for ((idx, nm) in names.withIndex()) {
            val tmp = makeWorld()
            out.add(
                "name$idx=" + runOutcome(GameWorldOperationsEngine.buildStation(tmp, nm, CatalogPlanPoint(100L, 100L))) {
                    "${it.id.rawValue}"
                },
            )
        }

        // 4. Station building, binary search, station(near:within:), buildStations atomic rollback
        val stWorld = makeWorld()
        val batchRes = runOutcome(
            GameWorldOperationsEngine.buildStations(
                stWorld,
                listOf(
                    "Alpha" to CatalogPlanPoint(20_000L, 20_000L),
                    "Beta" to CatalogPlanPoint(30_000L, 20_000L),
                    "Bad" to CatalogPlanPoint(999_999L, 20_000L),
                ),
            ),
        ) { "${it.size}" }
        out.add("batchFail=$batchRes,count=${stWorld.stations.size},bal=${stWorld.economy.balance.amount}")

        val goodBatch = unwrap(
            GameWorldOperationsEngine.buildStations(
                stWorld,
                listOf(
                    "S1" to CatalogPlanPoint(10_000L, 10_000L),
                    "S2" to CatalogPlanPoint(20_000L, 10_000L),
                    "S3" to CatalogPlanPoint(20_000L, 20_000L),
                    "S4" to CatalogPlanPoint(10_000L, 20_000L),
                    "S5" to CatalogPlanPoint(15_000L, 15_000L),
                    "S6" to CatalogPlanPoint(25_000L, 15_000L),
                ),
            ),
        )
        out.add("batchOk=${fmtSwiftIntArray(goodBatch.map { it.id.rawValue })},bal=${stWorld.economy.balance.amount}")
        for (reach in listOf(-1L, 0L, 4_999L, 5_000L, 5_001L, WorldCoordinate.LIMIT, WorldCoordinate.LIMIT + 1L)) {
            val hit = GameWorldEngine.stationNear(stWorld, CatalogPlanPoint(15_000L, 10_000L), within = reach)
            out.add("tie:$reach=${hit?.id?.rawValue ?: 0L}")
        }
        for (i in 0 until 80) {
            val px = rng.nextLong(40_000L)
            val py = rng.nextLong(40_000L)
            val reach = rng.nextLong(15_000L)
            val hit = GameWorldEngine.stationNear(stWorld, CatalogPlanPoint(px, py), within = reach)
            out.add("near$i=${hit?.id?.rawValue ?: 0L}")
        }
        for (sid in 0L..8L) {
            out.add("stById$sid=${GameWorldEngine.station(stWorld, StationID(sid))?.name ?: "nil"}")
        }

        // 5. Station modes, signal, depot, rename, chimes, melodies, removeStation
        out.add("rename=" + runOutcome(GameWorldOperationsEngine.renameStation(stWorld, StationID(1L), "Main")) { "ok" })
        out.add("renameBad=" + runOutcome(GameWorldOperationsEngine.renameStation(stWorld, StationID(1L), "   ")) { "ok" })
        out.add("chime=" + runOutcome(GameWorldOperationsEngine.setStationChime(stWorld, StationID(1L), StationChime.METRO)) { "ok" })
        out.add("melody=" + runOutcome(GameWorldOperationsEngine.setStationDepartureMelody(stWorld, StationID(1L), DepartureMelody.A)) { "ok" })
        out.add("playerMelMissing=" + runOutcome(GameWorldOperationsEngine.setStationPlayerMelody(stWorld, StationID(1L), 99L)) { "ok" })
        out.add("signalOn=" + runOutcome(GameWorldOperationsEngine.setStationSignal(stWorld, StationID(2L), true)) { "ok" })
        out.add("signalModeBlocked=" + runOutcome(GameWorldOperationsEngine.setStationOperationMode(stWorld, StationID(2L), StationOperationMode.NORMAL_FLOW)) { "ok" })
        out.add("signalDepotBlocked=" + runOutcome(GameWorldOperationsEngine.setStationDepot(stWorld, StationID(2L), true)) { "ok" })
        out.add("signalOff=" + runOutcome(GameWorldOperationsEngine.setStationSignal(stWorld, StationID(2L), false)) { "ok" })
        out.add("depotOn=" + runOutcome(GameWorldOperationsEngine.setStationDepot(stWorld, StationID(6L), true)) { "ok" })
        out.add("depotSignalBlocked=" + runOutcome(GameWorldOperationsEngine.setStationSignal(stWorld, StationID(6L), true)) { "ok" })

        val l1 = unwrap(GameWorldOperationsEngine.createLine(stWorld, "L1", listOf(StationID(1L), StationID(2L), StationID(3L))))
        val l2 = unwrap(GameWorldOperationsEngine.createLine(stWorld, "L2", listOf(StationID(3L), StationID(4L))))
        out.add("depotLineStopBlocked=" + runOutcome(GameWorldOperationsEngine.setStationDepot(stWorld, StationID(2L), true)) { "ok" })
        out.add("setLineDepot=" + runOutcome(GameWorldOperationsEngine.setLineDepot(stWorld, l1.id, StationID(6L))) { "ok" })
        out.add("depotInUse=" + runOutcome(GameWorldOperationsEngine.setStationDepot(stWorld, StationID(6L), false)) { "ok" })
        out.add("removeS3=" + runOutcome(GameWorldOperationsEngine.removeStation(stWorld, StationID(3L))) { "ok" })
        val stList = fmtSwiftIntArray(stWorld.stations.map { it.id.rawValue })
        val lnList = fmtSwiftStringArray(
            stWorld.lines.map { "${it.id.rawValue}:${fmtSwiftIntArray(it.stops.map { s -> s.rawValue })}" },
        )
        out.add("afterRemoveS3:stations=$stList,lines=$lnList")
        out.add("l2Gone=${GameWorldEngine.line(stWorld, l2.id) == null}")

        assertEquals(143, out.size)
        assertEquals(
            "65c34a758f8f3f9c427516a9a73d84d8c8c7af9b0d8eb66ce115aa45a7cf01c1",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun swiftGoldenSweep2TracksCurvesPlatformsLoopExt() {
        val out = mutableListOf<String>()
        val rng = SplitMix64(2197_02uL)

        // 1. splitCurve straight & cubic
        for (i in 0 until 40) {
            val x0 = 10_000L + rng.nextLong(50_000L)
            val y0 = 10_000L + rng.nextLong(50_000L)
            val dx = 4_000L + rng.nextLong(20_000L)
            val dy = rng.nextLong(16_000L) - 8_000L
            val p0 = CatalogPlanPoint(x0, y0)
            val p3 = CatalogPlanPoint(x0 + dx, y0 + dy)
            val c1 = CatalogPlanPoint(x0 + dx / 3L, y0 + dy / 3L + rng.nextLong(2_000L) - 1_000L)
            val c2 = CatalogPlanPoint(x0 + dx * 2L / 3L, y0 + dy * 2L / 3L + rng.nextLong(2_000L) - 1_000L)
            val dist = 1_024L + rng.nextLong(maxOf(1L, dx - 2_048L))
            val sSplit = GameWorldOperationsEngine.splitCurve(TrackClearanceCurve.Straight, p0, p3, dist)
            val cSplit = GameWorldOperationsEngine.splitCurve(TrackClearanceCurve.Cubic(c1, c2), p0, p3, dist)
            if (sSplit != null) {
                out.add("sSplit$i=${sSplit.point.x},${sSplit.point.y},${sSplit.chainage}")
            } else {
                out.add("sSplit$i=nil")
            }
            if (cSplit != null) {
                val fDesc = when (val c = cSplit.first) {
                    TrackClearanceCurve.Straight -> "S"
                    is TrackClearanceCurve.Cubic -> "C(${c.control1.x},${c.control1.y},${c.control2.x},${c.control2.y})"
                }
                val sDesc = when (val c = cSplit.second) {
                    TrackClearanceCurve.Straight -> "S"
                    is TrackClearanceCurve.Cubic -> "C(${c.control1.x},${c.control1.y},${c.control2.x},${c.control2.y})"
                }
                out.add("cSplit$i=${cSplit.point.x},${cSplit.point.y},${cSplit.chainage}|$fDesc|$sDesc")
            } else {
                out.add("cSplit$i=nil")
            }
        }

        // 2. platformGrowth sweep
        for (i in 0 until 80) {
            val extra = rng.nextLong(10_000L) - 500L
            val before = rng.nextLong(6_000L) - 200L
            val after = rng.nextLong(6_000L) - 200L
            val g = GameWorldOperationsEngine.platformGrowth(extra, before, after)
            if (g != null) {
                out.add("pg$i=${g.before},${g.after}")
            } else {
                out.add("pg$i=nil")
            }
        }

        // 3. Build network, platforms, splitTrackEdge, trackPlatformRoom
        val w = makeWorld()
        val st1 = unwrap(GameWorldOperationsEngine.buildStation(w, "A", CatalogPlanPoint(60_000L, 50_000L)))
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(50_000L, 50_000L, 0L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(70_000L, 50_000L, 0L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n1, n2))
        out.add("e1:len=${w.network.edge(e1)!!.length},bal=${w.economy.balance.amount}")
        out.add("dupNode=" + runOutcome(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(50_000L, 50_000L, 0L))) { "${it.networkNumber ?: 0L}" })
        out.add("sameEnd=" + runOutcome(GameWorldOperationsEngine.buildTrackEdge(w, n1, n1)) { "${it.networkNumber ?: 0L}" })

        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, st1.id, e1, 4_000L, 10_000L))
        val p1 = GameWorldEngine.trackPlatforms(w, st1.id)[0]
        val room = GameWorldOperationsEngine.trackPlatformRoom(w, p1)
        if (room != null) {
            out.add("p1Room=${room.before},${room.after}")
        }
        out.add("splitOnPlat=" + runOutcome(GameWorldOperationsEngine.splitTrackEdge(w, e1, 6_000L)) { "${it.networkNumber ?: 0L}" })
        out.add("splitRefusal=${GameWorldOperationsEngine.trackEdgeSplitRefusal(w, e1, 6_000L)?.let(::fmtErr) ?: "nil"}")
        out.add("splitRefusalOk=${GameWorldOperationsEngine.trackEdgeSplitRefusal(w, e1, 14_000L)?.let(::fmtErr) ?: "nil"}")
        val splitNode = unwrap(GameWorldOperationsEngine.splitTrackEdge(w, e1, 14_000L))
        val edgesStr = fmtSwiftStringArray(w.network.edges.map { "${it.id.networkNumber ?: 0L}:${it.length}" })
        val platsStr = fmtSwiftStringArray(w.network.platforms.map { "${it.edge.networkNumber ?: 0L}:${it.start}-${it.end}" })
        out.add("splitOk:node=${splitNode.networkNumber ?: 0L},edges=$edgesStr,plats=$platsStr")

        val pMoved = GameWorldEngine.trackPlatforms(w, st1.id)[0]
        unwrap(GameWorldOperationsEngine.extendTrackPlatform(w, st1.id, pMoved.edge, pMoved.start, 2_000L, 12_000L))
        out.add("extPlat=${fmtSwiftStringArray(GameWorldEngine.trackPlatforms(w, st1.id).map { "${it.edge.networkNumber ?: 0L}:${it.start}-${it.end}" })}")

        // 4. Decision 691 StationThroat & extendPlatformLoop
        val lw = makeWorld()
        val ls = unwrap(GameWorldOperationsEngine.buildStation(lw, "LoopSt", CatalogPlanPoint(100_000L, 100_000L)))
        val oNear = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(50_000L, 100_000L, 0L)))
        val tNear = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(80_000L, 100_000L, 0L)))
        val tFar = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(120_000L, 100_000L, 0L)))
        val oFar = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(150_000L, 100_000L, 0L)))
        val lStart = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(90_000L, 100_600L, 0L)))
        val lEnd = unwrap(GameWorldOperationsEngine.buildTrackNode(lw, WorldCoordinate(110_000L, 100_600L, 0L)))

        val eOuterNear = unwrap(GameWorldOperationsEngine.buildTrackEdge(lw, oNear, tNear))
        val eMain = unwrap(GameWorldOperationsEngine.buildTrackEdge(lw, tNear, tFar))
        val eOuterFar = unwrap(GameWorldOperationsEngine.buildTrackEdge(lw, tFar, oFar))
        val cOut = TrackClearanceCurve.Cubic(CatalogPlanPoint(83_333L, 100_000L), CatalogPlanPoint(86_667L, 100_600L))
        val cBack = TrackClearanceCurve.Cubic(CatalogPlanPoint(113_333L, 100_600L), CatalogPlanPoint(116_667L, 100_000L))
        val loopEdges = unwrap(
            GameWorldOperationsEngine.buildTrackEdges(
                lw,
                listOf(
                    RailwayNetworkEngine.TrackEdgePlan(from = tNear, to = lStart, curve = cOut),
                    RailwayNetworkEngine.TrackEdgePlan(from = lStart, to = lEnd),
                    RailwayNetworkEngine.TrackEdgePlan(from = lEnd, to = tFar, curve = cBack),
                ),
            ),
        )
        val eAlong = loopEdges[1]
        unwrap(GameWorldOperationsEngine.addTrackPlatform(lw, ls.id, eMain, 10_000L, 30_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(lw, ls.id, eAlong, 0L, 20_000L))

        val pAlong = GameWorldEngine.trackPlatforms(lw, ls.id).first { it.edge == eAlong }
        val pMain = GameWorldEngine.trackPlatforms(lw, ls.id).first { it.edge == eMain }
        out.add(
            "throat=${GameWorldOperationsEngine.stationThroat(lw, eAlong) != null}," +
                "${GameWorldOperationsEngine.stationThroat(lw, eMain) != null}," +
                "${GameWorldOperationsEngine.stationThroat(lw, eOuterNear) != null}",
        )
        val lr = GameWorldOperationsEngine.platformLoopRoom(lw, pAlong)
        if (lr != null) {
            out.add("loopRoom=${lr.before},${lr.after}")
        }
        out.add(
            "prevInPlace=" + runOutcome(
                GameWorldOperationsEngine.platformLoopExtensionPreview(lw, ls.id, eMain, pMain.start, 8_000L, 32_000L),
            ) { "${it.cost.amount},${it.platforms},${it.movesTurnouts}" },
        )
        out.add(
            "prevSlide=" + runOutcome(
                GameWorldOperationsEngine.platformLoopExtensionPreview(lw, ls.id, eAlong, pAlong.start, -4_000L, 24_000L),
            ) { "${it.cost.amount},${it.platforms},${it.movesTurnouts}" },
        )
        val groundPts = GameWorldOperationsEngine.platformLoopExtensionGround(lw, ls.id, eAlong, pAlong.start, -4_000L, 24_000L)
        out.add("groundPts=${groundPts.size}|${groundPts.take(6).joinToString(";") { "${it.x},${it.y}" }}")
        val balBefore = lw.economy.balance.amount
        out.add(
            "extLoop=" + runOutcome(
                GameWorldOperationsEngine.extendPlatformLoop(lw, ls.id, eAlong, pAlong.start, -4_000L, 24_000L),
            ) { "ok" },
        )
        out.add(
            "afterLoop:spent=${balBefore - lw.economy.balance.amount}," +
                "eMain=${lw.network.edge(eMain)!!.length}," +
                "eAlong=${lw.network.edge(eAlong)!!.length}," +
                "eON=${lw.network.edge(eOuterNear)!!.length}," +
                "eOF=${lw.network.edge(eOuterFar)!!.length}",
        )
        out.add("afterLoopPlats=${fmtSwiftStringArray(GameWorldEngine.trackPlatforms(lw, ls.id).map { "${it.edge.networkNumber ?: 0L}:${it.start}-${it.end}" })}")

        assertEquals(177, out.size)
        assertEquals(
            "b5b5dc3a55dc329c86075ce2310e50e1a2da1f75d8de246547d6141c14888479",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun swiftGoldenSweep3TrainsMovementTcTimetablesLinesV3() {
        val out = mutableListOf<String>()
        val w = makeWorld()
        w.accounts = w.accounts.copy(mode = EconomyMode.MANAGEMENT, openedAt = w.clock.now)
        w.rollingStockEconomics = true
        GameWorldOperationsEngine.setRealCarLengths(w, true)

        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "North", CatalogPlanPoint(10_000L, 10_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(w, "Mid", CatalogPlanPoint(30_000L, 10_000L)))
        val s3 = unwrap(GameWorldOperationsEngine.buildStation(w, "South", CatalogPlanPoint(50_000L, 10_000L)))
        val s4 = unwrap(GameWorldOperationsEngine.buildStation(w, "Yard", CatalogPlanPoint(70_000L, 10_000L)))
        unwrap(GameWorldOperationsEngine.setStationDepot(w, s4.id, true))

        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(0L, 10_000L, 0L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(20_000L, 10_000L, 0L)))
        val n3 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(40_000L, 10_000L, 0L)))
        val n4 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(60_000L, 10_000L, 0L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n1, n2))
        val e2 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n2, n3))
        val e3 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n3, n4))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s1.id, e1, 4_000L, 16_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s2.id, e2, 4_000L, 16_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s3.id, e3, 4_000L, 16_000L))

        val typeA = TrainType.A
        val typeB = TrainType.B
        val t1 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T1", typeA))
        val t2 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T2"))
        out.add("t1:pitch=${t1.carPitch},fc=${t1.fareClass},ll=${t1.loadLimit},bal=${w.economy.balance.amount}")
        out.add("t2:pitch=${t2.carPitch},fc=${t2.fareClass},ll=${t2.loadLimit}")
        unwrap(GameWorldOperationsEngine.setTrainCars(w, t1.id, 4))
        out.add("t1Cars4:bal=${w.economy.balance.amount},len=${GameWorldEngine.train(w, t1.id)!!.length},assets=${w.accounts.assets.size}")
        unwrap(GameWorldOperationsEngine.setTrainType(w, t1.id, typeB))
        val t1After = GameWorldEngine.train(w, t1.id)!!
        out.add("t1RefitB:bal=${w.economy.balance.amount},pitch=${t1After.carPitch},fc=${t1After.fareClass},ll=${t1After.loadLimit},perfTop=${t1After.performance.topSpeed}")
        unwrap(GameWorldOperationsEngine.restoreTrainFactoryPerformance(w, t1.id))
        out.add("t1RestorePerf:top=${GameWorldEngine.train(w, t1.id)!!.performance.topSpeed}")

        unwrap(
            GameWorldOperationsEngine.placeTrain(
                w,
                t1.id,
                TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 14_000L),
            ),
        )
        val pOrig = GameWorldEngine.train(w, t1.id)!!.position
        val trailOrig = GameWorldEngine.train(w, t1.id)!!.trailEdges
        out.add("t1Placed:trail=${fmtSwiftIntArray(trailOrig.map { it.networkNumber ?: 0L })}")
        unwrap(GameWorldOperationsEngine.reverseTrain(w, t1.id))
        unwrap(GameWorldOperationsEngine.reverseTrain(w, t1.id))
        out.add("t1DoubleRev=${GameWorldEngine.train(w, t1.id)!!.position == pOrig && GameWorldEngine.train(w, t1.id)!!.trailEdges == trailOrig}")

        unwrap(
            GameWorldOperationsEngine.setTrainContinuation(
                w,
                t1.id,
                listOf(TrackTraversal(e3, TrackEdgeDirection.FORWARD)),
                10_000L,
            ),
        )
        unwrap(GameWorldOperationsEngine.useTrainPerformanceForMovement(w, t1.id))
        val t1Move = GameWorldEngine.train(w, t1.id)!!.movement
        out.add(
            "t1Rate=${t1Move.rate}," +
                "edges=${fmtSwiftIntArray(t1Move.edges.map { it.networkNumber ?: 0L })}," +
                "end=${t1Move.end ?: -1L}",
        )

        unwrap(
            GameWorldOperationsEngine.placeTrain(
                w,
                t2.id,
                TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 18_000L),
            ),
        )
        out.add("tcConflict=" + runOutcome(GameWorldOperationsEngine.setTrafficControl(w, true)) { "ok" })
        unwrap(GameWorldOperationsEngine.unplaceTrain(w, t2.id))
        unwrap(
            GameWorldOperationsEngine.placeTrain(
                w,
                t2.id,
                TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 10_000L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setTrafficControl(w, true))
        out.add("tcOn:t1Res=${GameWorldEngine.train(w, t1.id)!!.reservation.size},t2Res=${GameWorldEngine.train(w, t2.id)!!.reservation.size}")
        unwrap(GameWorldOperationsEngine.setTrafficControl(w, false))
        out.add("tcOff:t1Res=${GameWorldEngine.train(w, t1.id)!!.reservation.size}")

        unwrap(GameWorldOperationsEngine.unplaceTrain(w, t2.id))
        unwrap(
            GameWorldOperationsEngine.placeTrain(
                w,
                t2.id,
                TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 12_000L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setTrainContinuation(w, t2.id, emptyList(), 12_000L))
        unwrap(
            GameWorldOperationsEngine.setTrainTimetable(
                w,
                t2.id,
                listOf(
                    ScheduledStop(s1.id, GameTime(3_000L), GameTime(3_100L)),
                    ScheduledStop(s2.id, GameTime(4_000L), GameTime(4_100L)),
                ),
                repeatingEvery = 3_600L,
            ),
        )
        unwrap(GameWorldOperationsEngine.startTrainService(w, t2.id))
        val t2Started = GameWorldEngine.train(w, t2.id)!!
        val exec = t2Started.execution
        val execSwiftDesc = when (exec) {
            is ServiceDwellExecution.WaitingAtStop -> "Optional(GameCore.TimetableExecution.waitingAtStop(${exec.stop}, cycle: ${exec.cycle}))"
            is ServiceDwellExecution.TravellingToStop -> "Optional(GameCore.TimetableExecution.travellingToStop(${exec.stop}, cycle: ${exec.cycle}))"
            null -> "nil"
        }
        out.add("t2ServiceStart:exec=$execSwiftDesc,arr=${t2Started.times?.arrival?.seconds ?: -1L}")
        unwrap(GameWorldOperationsEngine.stopTrainService(w, t2.id))
        out.add("t2ServiceStop:exec=${GameWorldEngine.train(w, t2.id)!!.execution == null}")
        unwrap(GameWorldOperationsEngine.unplaceTrain(w, t2.id))
        val balPreSell = w.economy.balance.amount
        unwrap(GameWorldOperationsEngine.sellTrain(w, t2.id))
        out.add("t2Sold:gain=${w.economy.balance.amount - balPreSell},trains=${fmtSwiftIntArray(w.trains.map { it.id.rawValue })}")

        // Service lines
        val line = unwrap(GameWorldOperationsEngine.createLine(w, "Red", listOf(s1.id, s2.id, s3.id)))
        unwrap(GameWorldOperationsEngine.setLineCode(w, line.id, GameWorldEngine.LineCode.of("R1")))
        unwrap(GameWorldOperationsEngine.setLineColor(w, line.id, GameWorldEngine.LineColor.of(0xEF5350)))
        unwrap(GameWorldOperationsEngine.setLineDwell(w, line.id, 90L))
        unwrap(GameWorldOperationsEngine.setLineKeepsRight(w, line.id, true))
        unwrap(GameWorldOperationsEngine.setLineDepots(w, line.id, listOf(s4.id)))
        unwrap(GameWorldOperationsEngine.setLineServiceWindow(w, line.id, GameWorldEngine.ServiceWindow.Hours(300, 1_500)))
        unwrap(GameWorldOperationsEngine.setLineTrainsInService(w, line.id, GameWorldEngine.TrainsInService(5, 3, 1)))
        unwrap(GameWorldOperationsEngine.setLineTargetHeadways(w, line.id, GameWorldEngine.TargetHeadways(4L, 8L, null)))
        val pat = unwrap(GameWorldOperationsEngine.addLinePattern(w, line.id, listOf(0, 2)))
        val pref = LineRoutePreferenceEngine.LineRoutePreference(
            from = 0,
            to = 1,
            tracks = emptyList(),
            platform = GameWorldEngine.trackPlatforms(w, s2.id)[0],
        )
        unwrap(GameWorldOperationsEngine.setLineRoutePreferences(w, line.id, listOf(pref)))
        val dup = unwrap(GameWorldOperationsEngine.duplicateLine(w, line.id, "Red Copy"))
        out.add(
            "dup:id=${dup.id.rawValue},code=${dup.code?.text ?: "nil"},dwell=${dup.dwellSeconds ?: -1L}," +
                "color=${dup.color?.rgb ?: -1},keepsRight=${dup.keepsRight},pats=${dup.patterns.size}",
        )

        unwrap(GameWorldOperationsEngine.reverseLineStops(w, line.id))
        val rev = GameWorldEngine.line(w, line.id)!!
        out.add(
            "rev:stops=${fmtSwiftIntArray(rev.stops.map { it.rawValue })}," +
                "patCalls=${fmtSwiftIntArrayInt(rev.patterns[pat].calls)}," +
                "prefs=${fmtSwiftStringArray(rev.routePreferences.map { "${it.from}->${it.to}" })}",
        )
        unwrap(GameWorldOperationsEngine.removeLinePattern(w, line.id, pat))
        unwrap(GameWorldOperationsEngine.setLineRing(w, line.id, true))
        val ring = GameWorldEngine.line(w, line.id)!!
        out.add(
            "ring:isRing=${ring.isRing}," +
                "tis=${ring.trainsInService.peak}/${ring.trainsInService.offPeak}/${ring.trainsInService.low}," +
                "prefs=${ring.routePreferences.size}",
        )
        unwrap(GameWorldOperationsEngine.setLineRing(w, line.id, false))

        val run1 = LineRunsEngine.LineRun(
            from = 0,
            to = 2,
            times = listOf(
                LineRunsEngine.LineRunTime(21_600L, 21_600L),
                LineRunsEngine.LineRunTime(22_000L, 22_060L),
                LineRunsEngine.LineRunTime(22_500L, 22_500L),
            ),
        )
        val run2 = LineRunsEngine.LineRun(
            from = 2,
            to = 0,
            times = listOf(
                LineRunsEngine.LineRunTime(25_200L, 25_200L),
                LineRunsEngine.LineRunTime(25_600L, 25_660L),
                LineRunsEngine.LineRunTime(26_100L, 26_100L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setLineRuns(w, line.id, listOf(run1, run2)))
        unwrap(GameWorldOperationsEngine.setLineRunHours(w, line.id, LineRunsEngine.LineRunHours(20_000L, 30_000L)))
        unwrap(GameWorldOperationsEngine.removeLineRuns(w, line.id, listOf(0)))
        out.add("runsAfterRem=${GameWorldEngine.line(w, line.id)!!.runs.size}")
        unwrap(GameWorldOperationsEngine.restoreLineRuns(w, line.id, listOf(run1)))
        val restored = GameWorldEngine.line(w, line.id)!!
        out.add(
            "runsAfterRestore=${restored.runs.size}," +
                "days=${fmtSwiftStringArray(restored.runDays.map { it?.toString() ?: "nil" })}",
        )

        unwrap(GameWorldOperationsEngine.setLineStops(w, line.id, listOf(s3.id, s1.id)))
        val edited = GameWorldEngine.line(w, line.id)!!
        out.add(
            "stopsAfterEdit=${fmtSwiftIntArray(edited.stops.map { it.rawValue })}," +
                "hasRuns=${edited.hasRuns}",
        )

        unwrap(GameWorldOperationsEngine.unplaceTrain(w, t1.id))
        unwrap(GameWorldOperationsEngine.assignTrain(w, t1.id, line.id))
        out.add("assigned=${GameWorldEngine.assignedLine(w, t1.id)?.rawValue ?: 0L},pat=${GameWorldEngine.assignedPattern(w, t1.id) ?: -1}")
        unwrap(GameWorldOperationsEngine.unassignTrain(w, t1.id))
        out.add("unassigned=${GameWorldEngine.assignedLine(w, t1.id)?.rawValue ?: 0L}")

        // Stage V3 recordTrafficVisits & recordTrafficDeparture
        val vw = makeWorld()
        val vs1 = unwrap(GameWorldOperationsEngine.buildStation(vw, "V1", CatalogPlanPoint(10_000L, 10_000L)))
        val vn1 = unwrap(GameWorldOperationsEngine.buildTrackNode(vw, WorldCoordinate(5_000L, 10_000L, 0L)))
        val vn2 = unwrap(GameWorldOperationsEngine.buildTrackNode(vw, WorldCoordinate(15_000L, 10_000L, 0L)))
        val ve1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(vw, vn1, vn2))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(vw, vs1.id, ve1, 2_000L, 8_000L))
        val vt1 = unwrap(GameWorldOperationsEngine.purchaseTrain(vw, "VT1"))
        unwrap(
            GameWorldOperationsEngine.placeTrain(
                vw,
                vt1.id,
                TrainCorePosition(TrackTraversal(ve1, TrackEdgeDirection.FORWARD), 8_000L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setTrainContinuation(vw, vt1.id, emptyList(), 8_000L))
        unwrap(
            GameWorldOperationsEngine.setTrainTimetable(
                vw,
                vt1.id,
                listOf(ScheduledStop(vs1.id, GameTime(3_600L), GameTime(3_700L))),
            ),
        )
        unwrap(GameWorldOperationsEngine.startTrainService(vw, vt1.id))
        val berth = RouteFollowingEngine.berths(vw.network, vs1.id, length = 0L).first()
        val plan = GameWorldEngine.TrafficPlan(
            services = listOf(
                GameWorldEngine.TrafficService(
                    train = vw.trains[0],
                    points = listOf(
                        GameWorldEngine.TrafficPoint(
                            station = vs1.id,
                            stop = 0,
                            cycle = 0L,
                            arrival = 3_600L,
                            departure = 3_700L,
                            calls = true,
                            berth = berth,
                            distance = 0L,
                            onward = 0L,
                        ),
                    ),
                ),
            ),
            waits = listOf(
                GameWorldEngine.ScheduledTrafficWait(
                    train = vt1.id,
                    station = vs1.id,
                    stop = 0,
                    cycle = 0L,
                    other = vt1.id,
                    otherStop = 0,
                    otherCycle = 0L,
                    kind = GameWorldEngine.ScheduledTrafficWait.Kind.MEET,
                    departure = GameTime(3_700L),
                    clearance = 0L,
                ),
            ),
        )
        GameWorldOperationsEngine.recordTrafficVisits(vw, plan, before = null)
        out.add(
            "v3Visit=${fmtSwiftStringArray(vw.trains[0].trafficVisits.map { "${it.station}:${it.stop}:${it.cycle}:${it.arrival.seconds}:${it.departure?.seconds ?: -1L}" })}",
        )
        vw.clock = GameClock(now = GameTime(vw.clock.now.seconds + 100L))
        GameWorldOperationsEngine.recordTrafficDeparture(vw, 0)
        out.add(
            "v3Depart=${fmtSwiftStringArray(vw.trains[0].trafficVisits.map { "${it.station}:${it.arrival.seconds}:${it.departure?.seconds ?: -1L}" })}",
        )

        assertEquals(24, out.size)
        assertEquals(
            "c6fb8288437487a4d649095b0fbd4cf5fc2d188a1b10beb0cc32cf7a46c320f9",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun swiftGoldenSweep4CodableLegacyCompatibilityAndSaveFixtures() {
        val out = mutableListOf<String>()

        // 1. Minimal round-trip
        val minimal = makeWorld(width = 65_536L, height = 65_536L, balance = 1_000_000L)
        val minJson = encodeSorted(minimal)
        out.add("minJson=${sha256(minJson)}")
        out.add("minRound=${decodeWorld(minJson)}")

        // 2. LegacyMap cases
        val baseTail = ""","stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":1}"""
        val legacyCases = listOf(
            "occEmpty" to ("""{"map":{"width":2,"height":3,"occupied":[]}""" + baseTail),
            "occEmptyTile" to ("""{"map":{"width":2,"height":2,"occupied":[{"x":0,"y":0,"tile":{"empty":{}}}]}""" + baseTail),
            "occOffMap" to ("""{"map":{"width":2,"height":2,"occupied":[{"x":2,"y":0,"tile":{"empty":{}}}]}""" + baseTail),
            "occTrack" to ("""{"map":{"width":2,"height":2,"occupied":[{"x":0,"y":0,"tile":{"track":{}}}]}""" + baseTail),
            "occStation" to ("""{"map":{"width":2,"height":2,"occupied":[{"x":0,"y":0,"tile":{"station":{}}}]}""" + baseTail),
            "tilesOk" to ("""{"map":{"width":2,"height":1,"tiles":[{"empty":{}},{"empty":{}}]}""" + baseTail),
            "tilesWrongCount" to ("""{"map":{"width":2,"height":1,"tiles":[{"empty":{}}]}""" + baseTail),
            "tilesCrossing" to ("""{"map":{"width":1,"height":1,"tiles":[{"crossing":{}}]}""" + baseTail),
            "tilesUnknown" to ("""{"map":{"width":1,"height":1,"tiles":[{"mars":{}}]}""" + baseTail),
            "bothOccTiles" to ("""{"map":{"width":1,"height":1,"occupied":[],"tiles":[{"empty":{}}]}""" + baseTail),
            "neitherOccTiles" to ("""{"map":{"width":1,"height":1}""" + baseTail),
            "badSizeZero" to ("""{"map":{"width":0,"height":1,"occupied":[]}""" + baseTail),
            "badSizeHuge" to ("""{"map":{"width":1025,"height":1,"occupied":[]}""" + baseTail),
            "bothBoundsMap" to ("""{"bounds":{"width":1024,"height":1024},"map":{"width":1,"height":1,"occupied":[]}""" + baseTail),
            "neitherBoundsMap" to """{"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":1}""",
        )
        for ((label, raw) in legacyCases) {
            out.add("legacy:$label=${decodeWorld(raw)}")
        }

        // 3. Optional-key presence / explicit-false / null / quirk checks
        val baseHead = """{"bounds":{"width":65536,"height":65536},"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":1"""
        val optCases = listOf(
            "weeklyFalse" to (baseHead + ""","weeklyDemand":false}"""),
            "weeklyNull" to (baseHead + ""","weeklyDemand":null}"""),
            "tidalFalse" to (baseHead + ""","tidalDemand":false}"""),
            "tidalNull" to (baseHead + ""","tidalDemand":null}"""),
            "realTransfersFalse" to (baseHead + ""","realTransfers":false}"""),
            "realTransfersNull" to (baseHead + ""","realTransfers":null}"""),
            "realTransfersTrue" to (baseHead + ""","realTransfers":true}"""),
            "acqEmpty" to (baseHead + ""","acquisitions":[]}"""),
            "acqNull" to (baseHead + ""","acquisitions":null}"""),
            "leftEmpty" to (baseHead + ""","leftTrack":[]}"""),
            "quadEmpty" to (baseHead + ""","quadTrackBindings":[]}"""),
            "switchLiesOff" to (baseHead + ""","switchInterlocking":false,"switchLies":[]}"""),
            "switchLiesOnEmpty" to (baseHead + ""","switchInterlocking":true,"switchLies":[]}"""),
            "switchLiesUnsorted" to (baseHead + ""","switchInterlocking":true,"switchLies":[{"node":2,"edges":[1,2]},{"node":1,"edges":[1,2]}]}"""),
            "switchLiesGood" to (baseHead + ""","switchInterlocking":true,"switchLies":[{"node":1,"edges":[1,2]},{"node":2,"edges":[3,4]}]}"""),
            "spacingUnsorted" to """{"bounds":{"width":65536,"height":65536},"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":5,"spacingAllowances":[{"train":2,"stop":0,"cycle":0},{"train":1,"stop":0,"cycle":0}]}""",
            "spacingGood" to """{"bounds":{"width":65536,"height":65536},"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":5,"spacingAllowances":[{"train":1,"stop":0,"cycle":0},{"train":2,"left":500,"stop":1,"cycle":2}]}""",
            "spacingEmpty" to (baseHead + ""","spacingAllowances":[]}"""),
            "nextStationZero" to """{"bounds":{"width":65536,"height":65536},"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":0,"nextTrainID":1}""",
            "nextLineZero" to (baseHead + ""","nextLineID":0}"""),
            "linesNull" to (baseHead + ""","lines":null}"""),
            "orphanAcquiredAssetUnallocated" to (baseHead + ""","accounts":{"mode":"management","fareBaseline":2000,"pending":{"fareRevenue":0,"fareTrips":0,"departures":0,"trainDistance":0,"passengers":0,"seats":0},"openedAt":0,"entries":[],"days":[],"assets":[{"kind":"acquiredLine","owner":99,"acquired":0,"cost":1000,"depreciation":0,"days":0}]}}"""),
            "landBlocksEmpty" to (baseHead + ""","landBlocks":[]}"""),
            "landBlocksNull" to (baseHead + ""","landBlocks":null}"""),
            "landBlocksOverflow" to (baseHead + ""","landBlocks":[{"row":0,"column":0,"count":5}]}"""),
        )
        for ((label, raw) in optCases) {
            out.add("opt:$label=${decodeWorld(raw)}")
        }

        // 4. Real SaveFixtures/*.json direct GameWorld decode -> encode round-trip parity
        val fixtures = listOf(
            "v1-demo-90-minutes.json" to true,
            "v2-demo-90-minutes.json" to true,
            "v4-demo-siding-90-minutes.json" to true,
            "v6-demo-siding-90-minutes.json" to false,
            "v10-line-route-preferences.json" to false,
            "v114-track-gauge.json" to false,
            "v115-whole-map-open.json" to false,
            "v116-land-locations.json" to false,
            "v120-line-run-hours.json" to false,
            "v122-signal-station.json" to false,
            "v128-line-melodies.json" to false,
            "v129-quad-track-lanes.json" to false,
            "v130-quad-track-binding.json" to false,
            "v131-economy-depth.json" to false,
        )
        for ((name, beforeSpacing) in fixtures) {
            val top = MultiRegionJsonObject(MultiRegionJson.parse(fixtureText(name)))
            val worldJson = top.value("world")
            val res = try {
                val decoded = GameWorldCodableEngine.decode(worldJson, madeBeforeSpacing = beforeSpacing)
                "OK:" + sha256(encodeSorted(decoded))
            } catch (_: Exception) {
                "ERR"
            }
            out.add("fix:$name=$res")
        }

        assertEquals(56, out.size)
        assertEquals(
            "dfba56f8382d9b96c935009e793a5ae76e6382ded2c5eb0aa084434eed1eccf6",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun swiftGoldenSweep5Decision1368FourTrackBindings() {
        val out = mutableListOf<String>()
        val w = makeWorld()
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "Q1", CatalogPlanPoint(100_000L, 100_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(w, "Q2", CatalogPlanPoint(120_000L, 100_000L)))

        val edges = mutableListOf<TrackEdgeID>()
        for (k in 0 until 4) {
            val y = 100_000L + k * 600L
            val a = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(80_000L, y, 0L)))
            val b = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(120_000L, y, 0L)))
            edges.add(unwrap(GameWorldOperationsEngine.buildTrackEdge(w, a, b)))
        }
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s1.id, edges[0], 22_000L, 30_000L))

        fun makeBinding(
            id: Long,
            members: List<QuadTrackBindingEngine.Member>,
            faces: List<QuadTrackBindingEngine.StationFace> = emptyList(),
            trackCount: Int = 4,
        ): QuadTrackBindingEngine.QuadTrackBinding = QuadTrackBindingEngine.QuadTrackBinding.of(
            id = QuadTrackBindingEngine.QuadTrackBindingID(id),
            realLine = "DemoQuad",
            arrangement = QuadTrackBindingEngine.Arrangement.DIRECTIONAL_EXPRESS_OUTER,
            trackCount = trackCount,
            members = members,
            stationFaces = faces,
        )

        val goodMembers = edges.mapIndexed { idx, e ->
            QuadTrackBindingEngine.Member(
                edge = e,
                slot = idx,
                range = 0L..40_000L,
                reversed = idx >= 2,
                corridorStart = 0L,
                corridorEnd = 40_000L,
                supportGroup = idx / 2,
            )
        }
        val face1 = QuadTrackBindingEngine.StationFace(
            station = s1.id,
            faceID = "F1",
            edge = edges[0],
            boardRule = QuadTrackBindingEngine.BoardRule.OPEN,
            islandID = "I1",
            maxCars = 10,
        )
        val face2 = QuadTrackBindingEngine.StationFace(
            station = s2.id,
            faceID = "F2",
            edge = edges[1],
            boardRule = QuadTrackBindingEngine.BoardRule.PEAK_ONLY,
        )

        val b2 = makeBinding(2L, listOf(goodMembers[2], goodMembers[3]))
        val b1 = makeBinding(1L, listOf(goodMembers[0], goodMembers[1]), listOf(face1, face2))
        out.add("regB2=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, b2)) { "ok" })
        out.add("regB1=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, b1)) { "ok" })
        out.add("order=${fmtSwiftIntArray(w.quadTrackBindings.map { it.id.rawValue })}")
        out.add(
            "lookup1=${GameWorldFourTrackEngine.quadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(1L)) != null}," +
                "lookup9=${GameWorldFourTrackEngine.quadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(9L)) != null}",
        )

        val dup = makeBinding(1L, listOf(QuadTrackBindingEngine.Member(edges[0], 0, 0L..100L, corridorStart = 0L, corridorEnd = 100L)))
        out.add("errDup=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, dup)) { "ok" })
        val mal = makeBinding(3L, emptyList())
        out.add("errMal=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, mal)) { "ok" })
        val badSlot = makeBinding(3L, listOf(QuadTrackBindingEngine.Member(edges[0], 5, 0L..100L, corridorStart = 0L, corridorEnd = 100L)))
        out.add("errSlot=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, badSlot)) { "ok" })
        val unkEdge = makeBinding(3L, listOf(QuadTrackBindingEngine.Member(TrackEdgeID.edge(99L), 0, 0L..100L, corridorStart = 0L, corridorEnd = 100L)))
        out.add("errUnkEdge=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, unkEdge)) { "ok" })
        val unkStation = makeBinding(
            3L,
            listOf(QuadTrackBindingEngine.Member(edges[0], 0, 0L..100L, corridorStart = 0L, corridorEnd = 100L)),
            listOf(QuadTrackBindingEngine.StationFace(StationID(99L), "X", edges[0])),
        )
        out.add("errUnkSt=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, unkStation)) { "ok" })
        val outside = makeBinding(3L, listOf(QuadTrackBindingEngine.Member(edges[0], 0, 0L..50_000L, corridorStart = 0L, corridorEnd = 50_000L)))
        out.add("errOutside=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, outside)) { "ok" })
        val overlap = makeBinding(3L, listOf(QuadTrackBindingEngine.Member(edges[0], 0, 1_000L..2_000L, corridorStart = 0L, corridorEnd = 1_000L)))
        out.add("errOverlap=" + runOutcome(GameWorldFourTrackEngine.registerQuadTrackBinding(w, overlap)) { "ok" })
        out.add("remMissing=" + runOutcome(GameWorldFourTrackEngine.removeQuadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(99L))) { "ok" })

        unwrap(GameWorldOperationsEngine.splitTrackEdge(w, edges[0], 15_000L))
        val afterSplit = GameWorldFourTrackEngine.quadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(1L))!!
        out.add(
            "afterSplitMembers=${fmtSwiftStringArray(afterSplit.members.map { "${it.edge.networkNumber ?: 0L}:${it.range.first}-${it.range.last}:${it.corridorStart}-${it.corridorEnd}" })}",
        )
        out.add(
            "afterSplitFaces=${fmtSwiftStringArray(afterSplit.stationFaces.map { "${it.station.rawValue}:${it.faceID}->${it.edge.networkNumber ?: 0L}" })}",
        )

        unwrap(GameWorldOperationsEngine.removeStation(w, s2.id))
        out.add(
            "afterRemS2Faces=${fmtSwiftStringArray(GameWorldFourTrackEngine.quadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(1L))!!.stationFaces.map { "${it.station.rawValue}:${it.faceID}" })}",
        )

        unwrap(GameWorldOperationsEngine.removeTrackEdge(w, edges[2]))
        out.add(
            "afterRemE2Count=${w.quadTrackBindings.size}," +
                "b2Members=${GameWorldFourTrackEngine.quadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(2L))?.members?.size ?: -1}",
        )
        unwrap(GameWorldOperationsEngine.removeTrackEdge(w, edges[3]))
        out.add("afterRemE3Count=${w.quadTrackBindings.size},ids=${fmtSwiftIntArray(w.quadTrackBindings.map { it.id.rawValue })}")

        val quadJson = encodeSorted(w)
        out.add("quadJson=${sha256(quadJson)}")
        out.add("quadRound=${decodeWorld(quadJson)}")

        unwrap(GameWorldFourTrackEngine.removeQuadTrackBinding(w, QuadTrackBindingEngine.QuadTrackBindingID(1L)))
        out.add("afterRemB1=${w.quadTrackBindings.size}")

        assertEquals(20, out.size)
        assertEquals(
            "f6095cc4305b1150d1208ad71da7e845acd4e1074eebd9933702fdbc9bd5b607",
            sha256(out.joinToString("\n")),
        )
    }

    // endregion

    // region 3. Dedicated Unit Tests (edge cases, invariants, quirks, rollback, compatibility)

    @Test
    fun deferringTrackFoulingHandlesNestingAndFlushesCorrectly() {
        val w = makeWorld()
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(10_000L, 10_000L, 0L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(20_000L, 10_000L, 0L)))
        val n3 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(30_000L, 10_000L, 0L)))
        val beforeBalance = w.economy.balance

        val res = GameWorldOperationsEngine.deferringTrackFouling(w) {
            unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n1, n2))
            val inner = GameWorldOperationsEngine.deferringTrackFouling(w) {
                GameWorldOperationsEngine.buildTrackEdge(w, n2, n2)
            }
            assertTrue(inner is GameErrorOutcome.Refused)
            GameWorldOperationsEngine.buildTrackEdge(w, n2, n3)
        }
        assertTrue(res is GameErrorOutcome.Done)
        assertEquals(2, w.network.edges.size)
        assertTrue(w.economy.balance.amount < beforeBalance.amount)
    }

    @Test
    fun buildTrackEdgesInheritsGaugeAndRollsBackAtomically() {
        val w = makeWorld()
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(10_000L, 10_000L, 0L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(20_000L, 10_000L, 0L)))
        val n3 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(30_000L, 10_000L, 0L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n1, n2, gauge = TrackGauge.CAPE))
        assertEquals(TrackGauge.CAPE, w.network.edge(e1)!!.gauge)

        val batch = unwrap(
            GameWorldOperationsEngine.buildTrackEdges(
                w,
                listOf(RailwayNetworkEngine.TrackEdgePlan(from = n2, to = n3)),
            ),
        )
        assertEquals(TrackGauge.CAPE, w.network.edge(batch[0])!!.gauge)

        // Atomic rollback when second edge fails
        val n4 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(40_000L, 10_000L, 0L)))
        val edgeCountBefore = w.network.edges.size
        val balBefore = w.economy.balance
        val badBatch = GameWorldOperationsEngine.buildTrackEdges(
            w,
            listOf(
                RailwayNetworkEngine.TrackEdgePlan(from = n3, to = n4),
                RailwayNetworkEngine.TrackEdgePlan(from = n4, to = n4),
            ),
        )
        assertTrue(badBatch is GameErrorOutcome.Refused)
        assertEquals(edgeCountBefore, w.network.edges.size)
        assertEquals(balBefore, w.economy.balance)
    }

    @Test
    fun decision1101AutoHealsWaitingForNoTripAndMadeBeforeSpacingPopulatesExemptions() {
        val w = makeWorld()
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "A", CatalogPlanPoint(10_000L, 10_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(w, "B", CatalogPlanPoint(30_000L, 10_000L)))
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(0L, 10_000L, 0L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(20_000L, 10_000L, 0L)))
        val n3 = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(40_000L, 10_000L, 0L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n1, n2))
        val e2 = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, n2, n3))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s1.id, e1, 4_000L, 16_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, s2.id, e2, 4_000L, 16_000L))

        val line = unwrap(GameWorldOperationsEngine.createLine(w, "RunLine", listOf(s1.id, s2.id)))
        val run = LineRunsEngine.LineRun(
            from = 0,
            to = 1,
            times = listOf(
                LineRunsEngine.LineRunTime(4_000L, 4_000L),
                LineRunsEngine.LineRunTime(4_600L, 4_600L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setLineRuns(w, line.id, listOf(run)))
        val t = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T"))
        unwrap(
            GameWorldOperationsEngine.placeTrain(
                w,
                t.id,
                TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 12_000L),
            ),
        )
        unwrap(GameWorldOperationsEngine.setTrainContinuation(w, t.id, emptyList(), 12_000L))
        unwrap(
            GameWorldOperationsEngine.setTrainTimetable(
                w,
                t.id,
                listOf(
                    ScheduledStop(s1.id, GameTime(3_500L), GameTime(3_550L)),
                    ScheduledStop(s2.id, GameTime(3_900L), GameTime(3_950L)),
                ),
            ),
        )
        unwrap(GameWorldOperationsEngine.startTrainService(w, t.id))

        val raw = GameWorldCodableEngine.encode(w)
        var sentAway = false
        val healingOps = object : GameWorldEngine.DefaultOps() {
            override fun riderProblem(world: GameWorldEngine.GameWorld): String? =
                if (!sentAway) "Passengers ${GameWorldEngine.WAITING_FOR_NO_TRIP}" else null

            override fun sendAwayPassengersWaitingForNoTrip(world: GameWorldEngine.GameWorld) {
                sentAway = true
            }
        }
        val healed = GameWorldCodableEngine.decode(raw, madeBeforeSpacing = true, ops = healingOps)
        assertTrue(sentAway)
        assertEquals(0, healed.network.spacingExemptions.size)
        assertNull(GameWorldCodableEngine.invariantViolation(healed))

        // Verify madeBeforeSpacing populates exemptions when two edges lie closer than TRACK_SPACING
        val closeWorld = makeWorld(width = 65_536L, height = 65_536L)
        val cn1 = closeWorld.network.addNode(WorldCoordinate(10_000L, 10_000L, 0L), next = 2L)
        val cn2 = closeWorld.network.addNode(WorldCoordinate(20_000L, 10_000L, 0L), next = 3L)
        val cn3 = closeWorld.network.addNode(WorldCoordinate(10_000L, 10_100L, 0L), next = 4L)
        val cn4 = closeWorld.network.addNode(WorldCoordinate(20_000L, 10_100L, 0L), next = 5L)
        val g1 = TrackGeometry.of(WorldCoordinate(10_000L, 10_000L, 0L), WorldCoordinate(20_000L, 10_000L, 0L), TrackClearanceCurve.Straight, TrackProfile.UNIFORM)!!
        val g2 = TrackGeometry.of(WorldCoordinate(10_000L, 10_100L, 0L), WorldCoordinate(20_000L, 10_100L, 0L), TrackClearanceCurve.Straight, TrackProfile.UNIFORM)!!
        closeWorld.network.addEdge(cn1, cn2, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g1, next = 2L)
        closeWorld.network.addEdge(cn3, cn4, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g2, next = 3L)
        val closeJson = GameWorldCodableEngine.encode(closeWorld)
        val withExemptions = GameWorldCodableEngine.decode(closeJson, madeBeforeSpacing = true)
        assertEquals(1, withExemptions.network.spacingExemptions.size)
        assertEquals("ERR", decodeWorld(closeJson, madeBeforeSpacing = false))
    }

    @Test
    fun serviceLineAndValueTypesCoverAllBoundaryRules() {
        // LineCode (1..3 ASCII uppercase letters or digits, no whitespace)
        assertNull(GameWorldEngine.LineCode.of(""))
        assertNull(GameWorldEngine.LineCode.of("   "))
        assertNull(GameWorldEngine.LineCode.of("1234"))
        assertNull(GameWorldEngine.LineCode.of("ab"))
        assertEquals("BL1", GameWorldEngine.LineCode.of("BL1")?.text)

        // LineColor
        assertNull(GameWorldEngine.LineColor.of(-1))
        assertNull(GameWorldEngine.LineColor.of(0x100_0000))
        assertEquals(0xFFFFFF, GameWorldEngine.LineColor.of(0xFFFFFF)?.rgb)

        // ServiceWindow
        assertTrue(GameWorldEngine.ServiceWindow.AllDay.isValid)
        assertTrue(GameWorldEngine.ServiceWindow.Hours(300, 1_500).isValid)
        assertFalse(GameWorldEngine.ServiceWindow.Hours(-1, 500).isValid)
        assertFalse(GameWorldEngine.ServiceWindow.Hours(500, 500).isValid)
        assertFalse(GameWorldEngine.ServiceWindow.Hours(500, 2_000).isValid)

        // ServiceDay
        assertTrue(GameWorldEngine.ServiceDay.STANDARD.isValid)
        assertEquals(GameWorldEngine.ServiceLevel.LOW, GameWorldEngine.ServiceDay.STANDARD.level(atMinuteOfDay = 0))
        assertEquals(GameWorldEngine.ServiceLevel.PEAK, GameWorldEngine.ServiceDay.STANDARD.level(atMinuteOfDay = 480))
        assertEquals(GameWorldEngine.ServiceLevel.OFF_PEAK, GameWorldEngine.ServiceDay.STANDARD.level(atMinuteOfDay = 720))
        assertEquals(GameWorldEngine.ServiceLevel.LOW, GameWorldEngine.ServiceDay.STANDARD.level(atMinuteOfDay = 1_380))

        // TargetHeadways
        assertTrue(GameWorldEngine.TargetHeadways.NONE.isValid)
        assertTrue(GameWorldEngine.TargetHeadways(5L, 10L, 15L).isValid)
        assertFalse(GameWorldEngine.TargetHeadways(1L, 10L, null).isValid)
        assertFalse(GameWorldEngine.TargetHeadways(5L, 1_441L, null).isValid)

        // ServiceLine helpers
        val line = GameWorldEngine.ServiceLine(
            id = GameWorldEngine.LineID(1L),
            name = "Test",
            stops = listOf(StationID(1L), StationID(2L), StationID(3L)),
            patterns = listOf(GameWorldEngine.LinePattern(calls = listOf(0, 2))),
        )
        assertEquals(listOf(0, 1, 2, 1, 0), line.routeOrder(service = 0))
        assertEquals(listOf(0, 2, 0), line.routeOrder(service = 1))
        val trimmedPair = line.removingStation(StationID(2L))
        assertNotNull(trimmedPair)
        val trimmed = trimmedPair!!.first
        assertEquals(listOf(StationID(1L), StationID(3L)), trimmed.stops)
        assertEquals(listOf(0, 1), trimmed.patterns[0].calls)
        assertNull(trimmed.removingStation(StationID(1L)))
    }

    @Test
    fun invariantViolationCatchesMalformedWorldStates() {
        val w = makeWorld()
        assertNull(GameWorldCodableEngine.invariantViolation(w))

        // Station out of bounds
        val badStation = w.deepCopy()
        badStation.stations.add(Station(StationID(1L), "Out", CatalogPlanPoint(999_999L, 0L)))
        badStation.nextStationID = 2L
        assertNotNull(GameWorldCodableEngine.invariantViolation(badStation))

        // Non-increasing nextStationID
        val badId = w.deepCopy()
        badId.stations.add(Station(StationID(5L), "Hi", CatalogPlanPoint(100L, 100L)))
        badId.nextStationID = 5L
        assertNotNull(GameWorldCodableEngine.invariantViolation(badId))

        // Unknown station in line
        val badLine = w.deepCopy()
        badLine.lines.add(
            GameWorldEngine.ServiceLine(
                id = GameWorldEngine.LineID(1L),
                name = "Bad",
                stops = listOf(StationID(1L), StationID(2L)),
            ),
        )
        badLine.nextLineID = 2L
        assertNotNull(GameWorldCodableEngine.invariantViolation(badLine))

        // Invalid spacing allowance (train ID >= nextTrainID)
        val badSpacing = w.deepCopy()
        badSpacing.spacingAllowances[TrainID(99L)] = DepotEngine.SpacingAllowance(left = 0L, stop = 0, cycle = 0L)
        assertNotNull(GameWorldCodableEngine.invariantViolation(badSpacing))
    }

    @Test
    fun swiftQuirksAreFaithfullyPreserved() {
        // Decision 2205: duplicateLine copies code and dwellSeconds as it does color/keepsRight/patterns/depots.
        val w = makeWorld()
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "S1", CatalogPlanPoint(10_000L, 10_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(w, "S2", CatalogPlanPoint(20_000L, 10_000L)))
        val line = unwrap(GameWorldOperationsEngine.createLine(w, "Main", listOf(s1.id, s2.id)))
        unwrap(GameWorldOperationsEngine.setLineCode(w, line.id, GameWorldEngine.LineCode.of("M1")))
        unwrap(GameWorldOperationsEngine.setLineDwell(w, line.id, 120L))
        unwrap(GameWorldOperationsEngine.setLineColor(w, line.id, GameWorldEngine.LineColor.of(0x112233)))
        unwrap(GameWorldOperationsEngine.setLineKeepsRight(w, line.id, true))
        val dup = unwrap(GameWorldOperationsEngine.duplicateLine(w, line.id, "Copy"))
        assertEquals("M1", dup.code?.text)
        assertEquals(120L, dup.dwellSeconds)
        assertEquals(0x112233, dup.color?.rgb)
        assertTrue(dup.keepsRight)

        // Quirk 2: setTrainType updates fareClass/loadLimit/carPitch but preserves performance.
        val t = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "Train1", TrainType.A))
        val perfBefore = t.performance
        unwrap(GameWorldOperationsEngine.setTrainType(w, t.id, TrainType.HIGH_SPEED))
        assertEquals(perfBefore, GameWorldEngine.train(w, t.id)!!.performance)
        unwrap(GameWorldOperationsEngine.restoreTrainFactoryPerformance(w, t.id))
        assertEquals(TrainType.HIGH_SPEED.performance, GameWorldEngine.train(w, t.id)!!.performance)
        assertTrue(GameWorldEngine.train(w, t.id)!!.performance != perfBefore)

        // Quirk 3: Decision 315 strips an unallocated acquiredLine asset (owner >= nextLineID) during decode.
        val baseHead = """{"bounds":{"width":65536,"height":65536},"stations":[],"trains":[],"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"track":3000,"station":150000,"train":600000}},"nextStationID":1,"nextTrainID":1"""
        val orphanRaw = baseHead + ""","accounts":{"mode":"management","fareBaseline":2000,"pending":{"fareRevenue":0,"fareTrips":0,"departures":0,"trainDistance":0,"passengers":0,"seats":0},"openedAt":0,"entries":[],"days":[],"assets":[{"kind":"acquiredLine","owner":99,"acquired":0,"cost":1000,"depreciation":0,"days":0}]}}"""
        val decodedOrphan = GameWorldCodableEngine.decode(orphanRaw)
        assertTrue(decodedOrphan.accounts.assets.isEmpty())

        // Quirk 4: switchLies:[] is refused when switchInterlocking is false, accepted when true.
        assertEquals("ERR", decodeWorld(baseHead + ""","switchInterlocking":false,"switchLies":[]}"""))
        assertTrue(decodeWorld(baseHead + ""","switchInterlocking":true,"switchLies":[]}""").startsWith("OK:"))
    }

    @Test
    fun unassignTrainsMatchesSequentialAtomicallyAndCallsAbandonOnce() {
        val w = makeWorld()
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(w, "S1", CatalogPlanPoint(10_000L, 10_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(w, "S2", CatalogPlanPoint(20_000L, 10_000L)))
        val s3 = unwrap(GameWorldOperationsEngine.buildStation(w, "S3", CatalogPlanPoint(30_000L, 10_000L)))
        val l1 = unwrap(GameWorldOperationsEngine.createLine(w, "L1", listOf(s1.id, s2.id, s3.id)))
        val p1 = unwrap(GameWorldOperationsEngine.addLinePattern(w, l1.id, listOf(0, 2)))
        val l2 = unwrap(GameWorldOperationsEngine.createLine(w, "L2", listOf(s2.id, s3.id)))

        val t1 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T1"))
        val t2 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T2"))
        val t3 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T3"))
        val t4 = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "T4"))
        val tUnassigned = unwrap(GameWorldOperationsEngine.purchaseTrain(w, "Idle"))
        unwrap(GameWorldOperationsEngine.assignTrain(w, t1.id, l1.id))
        unwrap(GameWorldOperationsEngine.assignTrain(w, t2.id, l1.id, pattern = p1))
        unwrap(GameWorldOperationsEngine.assignTrain(w, t3.id, l2.id))
        unwrap(GameWorldOperationsEngine.assignTrain(w, t4.id, l2.id))

        var abandonCalls = 0
        val countingOps = object : GameWorldEngine.DefaultOps() {
            override fun abandonUnservedPassengers(world: GameWorldEngine.GameWorld) {
                abandonCalls += 1
                super.abandonUnservedPassengers(world)
            }
        }

        val beforeJson = encodeSorted(w)
        // 1. Empty list is a no-op and calls abandonUnservedPassengers 0 times.
        unwrap(GameWorldOperationsEngine.unassignTrains(w, emptyList(), countingOps))
        assertEquals(0, abandonCalls)
        assertEquals(beforeJson, encodeSorted(w))

        // 2. Failure atomicity & error ordering (unknown, unassigned, duplicates).
        val ghost = TrainID(999L)
        val cases = listOf(
            listOf(ghost) to GameError.UnknownTrain(ghost.rawValue),
            listOf(tUnassigned.id) to GameError.TrainNotOnLine(tUnassigned.id.rawValue),
            listOf(t1.id, ghost) to GameError.UnknownTrain(ghost.rawValue),
            listOf(t1.id, tUnassigned.id) to GameError.TrainNotOnLine(tUnassigned.id.rawValue),
            listOf(t1.id, t1.id) to GameError.TrainNotOnLine(t1.id.rawValue),
            listOf(t2.id, t3.id, t2.id) to GameError.TrainNotOnLine(t2.id.rawValue),
            listOf(t1.id, t1.id, ghost) to GameError.TrainNotOnLine(t1.id.rawValue),
            listOf(ghost, t1.id, t1.id) to GameError.UnknownTrain(ghost.rawValue),
        )
        for ((ids, expectedErr) in cases) {
            val outcome = GameWorldOperationsEngine.unassignTrains(w, ids, countingOps)
            assertEquals("Refusal mismatch for $ids", GameErrorOutcome.Refused(expectedErr), outcome)
            assertEquals("World mutated on failure for $ids", beforeJson, encodeSorted(w))
            assertEquals("abandonUnservedPassengers called on failure for $ids", 0, abandonCalls)
        }

        // 3. Cross-line + pattern mixed batch matches sequential unassignTrain byte-for-byte with 1 abandon call.
        val batchWorld = w.deepCopy()
        val seqWorld = w.deepCopy()
        val toUnassign = listOf(t3.id, t2.id, t1.id)

        abandonCalls = 0
        unwrap(GameWorldOperationsEngine.unassignTrains(batchWorld, toUnassign, countingOps))
        assertEquals(1, abandonCalls)

        abandonCalls = 0
        for (id in toUnassign) {
            unwrap(GameWorldOperationsEngine.unassignTrain(seqWorld, id, countingOps))
        }
        assertEquals(toUnassign.size, abandonCalls)
        assertEquals(encodeSorted(seqWorld), encodeSorted(batchWorld))
        assertNull(GameWorldEngine.assignedLine(batchWorld, t1.id))
        assertNull(GameWorldEngine.assignedLine(batchWorld, t2.id))
        assertNull(GameWorldEngine.assignedLine(batchWorld, t3.id))
        assertEquals(l2.id, GameWorldEngine.assignedLine(batchWorld, t4.id))
    }

    // endregion
}
