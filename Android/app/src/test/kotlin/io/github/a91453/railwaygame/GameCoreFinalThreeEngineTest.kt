package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2216: Android 1:1 port of the final three `Sources/GameCore/`
 * pure rule files (achieving 205/205 = 100.0% GameCore coverage):
 *
 * 1. `Sources/GameCore/Railway/DepotTurnBack.swift` -> [DepotTurnBackEngine]
 *    (including PR #4249 / decision 2171 P2-1 single-search deadlock cache)
 * 2. `Sources/GameCore/Railway/ServiceDirections.swift` -> [ServiceDirectionsEngine]
 * 3. `Sources/GameCore/Railway/WorldAdvance.swift` -> [WorldAdvanceEngine]
 *
 * Verifies:
 * - Raw and bare SHA-256 locks on all 3 Swift sources + constant parity;
 * - Single top-level object isolation and JDK 17 determinism guards;
 * - Three Swift 6.4.4 golden sweeps (527 lines total) generated from the
 *   unmodified `Sources/GameCore/` matching line count and SHA-256 bit-for-bit;
 * - Deep unit tests covering Decision 2171 caching & AnswerAudit, RouteMemo
 *   defensive copying & 20,000-entry eviction, WorldAnswers/HolderStore/LRU,
 *   and every branch/phase ordering of `WorldAdvanceEngine.advance` and
 *   `reachedStations`.
 */
class GameCoreFinalThreeEngineTest {
    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextLong(first: Long, last: Long): Long {
            val span = (last - first).toULong()
            if (span == ULong.MAX_VALUE) return next().toLong()
            val pick = next() % (span + 1uL)
            return first + pick.toLong()
        }

        fun nextInt(first: Int, last: Int): Int = nextLong(first.toLong(), last.toLong()).toInt()
    }

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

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

    private fun bare(source: String): String =
        source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    // region 1. Source locks, constants, zero-collision & determinism guards

    @Test
    fun swiftSourcesMatchRawAndBareSha256Locks() {
        data class Lock(val path: String, val raw: String, val bare: String)
        val locks = listOf(
            Lock(
                path = "Railway/DepotTurnBack.swift",
                raw = "031aef754e77efde7029b5fd7665da80f45085f8d0b91c519e3d417b490a370f",
                bare = "7d579b2b79dfca5de97cbb98cdf86dcb9abad7fe821eacee40e1741ab4118298",
            ),
            Lock(
                path = "Railway/ServiceDirections.swift",
                raw = "a633c3b6704b159cfe369b8542b3c520e5394ea36b49a2251ab7547583b47de6",
                bare = "869dd35b0ece8ccaf6dc3c738dd423ee3b12120b4fe1d219332506fcb91d9fab",
            ),
            Lock(
                path = "Railway/WorldAdvance.swift",
                raw = "f2c93c62847e45b90cf05d447cf1898000743f0599480199d48819a4ac6a08dc",
                bare = "81d8d69b935ee148f59bfcc7ea324dfa07e1ca6b003d86f5cddc34f9c3db8640",
            ),
        )
        for (lock in locks) {
            val source = swift(lock.path)
            assertEquals("${lock.path} raw SHA-256 changed: update Kotlin port first", lock.raw, sha256(source))
            assertEquals("${lock.path} bare SHA-256 changed: update Kotlin port first", lock.bare, sha256(bare(source)))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        val dtb = swift("Railway/DepotTurnBack.swift")
        assertTrue(dtb.contains("static let yardStay: Int64 = 15 * GameTime.secondsPerMinute"))
        assertEquals(15L * 60L, DepotTurnBackEngine.YARD_STAY)
        assertEquals(42L, DepotTurnBackEngine.TERMINAL_MINIMUM_DWELL)
        assertEquals(300L, DepotTurnBackEngine.EARLIEST_DISPATCH)
        assertEquals(1_800L, DepotTurnBackEngine.LATEST_DISPATCH)
        assertEquals(EmptyRunPlatLineRun.LATEST_DISPATCH, DepotTurnBackEngine.LATEST_DISPATCH)
        assertEquals(7_200L, DepotTurnBackEngine.RUN_DEPOT_LOOKAHEAD)

        val sd = swift("Railway/ServiceDirections.swift")
        assertTrue(sd.contains("static let limit = 20_000"))
        assertTrue(sd.contains("if known.count > 4 { known.removeLast() }"))
        assertEquals(20_000, ServiceDirectionsEngine.ROUTE_MEMO_LIMIT)
        assertEquals(4, ServiceDirectionsEngine.TRAIN_LRU_LIMIT)

        val wa = swift("Railway/WorldAdvance.swift")
        assertTrue(wa.contains("day % RoadGrid.growthDays == 0"))
        assertEquals(60L, WorldAdvanceEngine.SECONDS_PER_MINUTE)
        assertEquals(86_400L, WorldAdvanceEngine.SECONDS_PER_DAY)
        assertEquals(30L, WorldAdvanceEngine.ROAD_GROWTH_DAYS)
    }

    @Test
    fun eachNewEngineDeclaresSingleTopLevelObjectAndUsesDeterministicApis() {
        val engineFiles = listOf(
            "DepotTurnBackEngine.kt" to "DepotTurnBackEngine",
            "ServiceDirectionsEngine.kt" to "ServiceDirectionsEngine",
            "WorldAdvanceEngine.kt" to "WorldAdvanceEngine",
        )
        val topLevelDecl = Regex(
            """^(?:public |internal |private )?(?:sealed |data |enum |value )?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        val forbiddenApis = listOf(
            "BreakIterator",
            "java.time",
            "Locale.",
            "Double",
            "Float",
            "System.currentTimeMillis",
            "System.nanoTime",
            "java.util.Random",
            "kotlin.random",
        )
        val blockComment = Regex("""/\*[\s\S]*?\*/""")
        val lineComment = Regex("""//[^\n]*""")
        for ((file, expectedObject) in engineFiles) {
            val text = StringsAndWiringTestSources.source(file)
            val codeOnly = lineComment.replace(blockComment.replace(text, ""), "")
            val decls = topLevelDecl.findAll(codeOnly).map { it.groupValues[1] }.toList()
            assertEquals("$file must declare only $expectedObject at top level", listOf(expectedObject), decls)
            for (api in forbiddenApis) {
                assertFalse("$file must not reference $api", codeOnly.contains(api))
            }
        }
    }

    // endregion

    // region Embedded Swift-built network snapshots & shared helpers

    internal data class ParsedNet(
        val network: EmptyRunPlatNetwork,
        val geometry: KeepLeftNetwork,
        val speeds: CurveSpeedNetwork,
        val stations: List<DeadlockDetStation>,
    )

    internal fun parseNetwork(dump: String): ParsedNet {
        val map = dump.trim().lines().associate { line ->
            val eq = line.indexOf('=')
            if (eq < 0) line to "" else line.substring(0, eq) to line.substring(eq + 1)
        }
        val interlockingNodes = ArrayList<InterlockingNode>()
        val keepLeftNodes = ArrayList<KeepLeftNode>()
        for (token in map.getValue("N").split("|").filter { it.isNotEmpty() }) {
            val at = token.indexOf('@')
            val lb = token.indexOf('[')
            val id = token.substring(0, at).toLong()
            val coords = token.substring(at + 1, lb).split(",")
            val pos = WorldCoordinate(coords[0].toLong(), coords[1].toLong())
            val endsRaw = token.substring(lb + 1, token.length - 1)
            val iEnds = ArrayList<InterlockingNodeEnd>()
            val kEnds = ArrayList<KeepLeftNodeEnd>()
            for (endToken in endsRaw.split(";").filter { it.isNotEmpty() }) {
                val c1 = endToken.indexOf(':')
                val c2 = endToken.indexOf(':', c1 + 1)
                val edgeId = endToken.substring(0, c1).toLong()
                val vec = endToken.substring(c1 + 1, c2).split(",")
                val exitsStr = endToken.substring(c2 + 2, endToken.length - 1)
                val exits = if (exitsStr.isEmpty()) emptyList() else exitsStr.split(",").map { it.toLong() }
                iEnds += InterlockingNodeEnd(edgeId, exits)
                kEnds += KeepLeftNodeEnd(edgeId, WorldCoordPlanVector(vec[0].toLong(), vec[1].toLong()), exits)
            }
            interlockingNodes += InterlockingNode(id, iEnds)
            keepLeftNodes += KeepLeftNode(id, pos, kEnds)
        }

        val interlockingEdges = ArrayList<InterlockingEdge>()
        val keepLeftEdges = ArrayList<KeepLeftEdge>()
        val curveSpeedEdges = ArrayList<CurveSpeedEdge>()
        for (token in map.getValue("E").split("|").filter { it.isNotEmpty() }) {
            val parts = token.split(":")
            val id = parts[0].toLong()
            val arrow = parts[1].split("->")
            val from = arrow[0].toLong()
            val to = arrow[1].toLong()
            val length = parts[2].toLong()
            val limRaw = parts[3].removePrefix("[").removeSuffix("]")
            val limits = if (limRaw.isEmpty()) {
                emptyList()
            } else {
                limRaw.split(",").map { lim ->
                    val at = lim.indexOf('@')
                    val dash = lim.indexOf('-')
                    TrackSpeedLimit(
                        start = lim.substring(0, dash).toLong(),
                        end = lim.substring(dash + 1, at).toLong(),
                        speed = lim.substring(at + 1).toLong(),
                    )
                }
            }
            interlockingEdges += InterlockingEdge(id, from, to, length)
            keepLeftEdges += KeepLeftEdge(id, from, to)
            curveSpeedEdges += CurveSpeedEdge(id, length, limits)
        }

        val platforms = map.getValue("P").split("|").filter { it.isNotEmpty() }.map { token ->
            val at = token.indexOf('@')
            val colon = token.indexOf(':')
            val dots = token.indexOf("..")
            EmptyRunPlatPlatform(
                station = token.substring(0, at).toLong(),
                edge = token.substring(at + 1, colon).toLong(),
                start = token.substring(colon + 1, dots).toLong(),
                end = token.substring(dots + 2).toLong(),
            )
        }

        val stations = map.getValue("S").split("|").filter { it.isNotEmpty() }.map { token ->
            val parts = token.split(":")
            DeadlockDetStation(id = parts[0].toLong(), isDepot = parts[1] == "1")
        }

        return ParsedNet(
            network = EmptyRunPlatNetwork(InterlockingNetwork(interlockingNodes, interlockingEdges), platforms),
            geometry = KeepLeftNetwork(keepLeftNodes, keepLeftEdges),
            speeds = CurveSpeedNetwork(curveSpeedEdges),
            stations = stations,
        )
    }

    private fun fmtTrav(t: InterlockingTraversal): String =
        "${t.edge}${if (t.direction == InterlockingDirection.FORWARD) "+" else "-"}"

    private fun fmtTravSet(s: Set<InterlockingTraversal>): String =
        s.sortedWith(compareBy<InterlockingTraversal>({ it.edge }, { if (it.direction == InterlockingDirection.FORWARD) 0 else 1 }))
            .joinToString(",") { fmtTrav(it) }

    private fun fmtBerth(b: EmptyRunPlatBerth): String = "${fmtTrav(b.traversal)}@${b.offset}"

    private fun fmtBerthSet(s: Set<EmptyRunPlatBerth>?): String {
        if (s == null) return "nil"
        return "[" + s.sortedWith(
            compareBy<EmptyRunPlatBerth>(
                { it.traversal.edge },
                { if (it.traversal.direction == InterlockingDirection.FORWARD) 0 else 1 },
                { it.offset },
            ),
        ).joinToString(",") { fmtBerth(it) } + "]"
    }

    private fun fmtPath(p: EmptyRunPlatPath?): String {
        if (p == null) return "nil"
        return "d=${p.distance};end=${p.end?.toString() ?: "nil"};t=[${p.traversals.joinToString(",") { fmtTrav(it) }}]"
    }

    private fun fmtTrip(t: EmptyTurnBackTrip?): String {
        if (t == null) return "nil"
        val dh = t.deadhead?.let {
            "from=${it.from},to=${it.to},sec=${it.seconds},tb=${it.turnsBack},on=${it.onward},bd=${it.bound?.toString() ?: "nil"}"
        } ?: "nil"
        return "tf=${t.turnsFirst};dh=($dh)"
    }

    private fun fmtYard(y: DepotTurnBackEngine.DepotYard?): String {
        if (y == null) return "nil"
        val turns = y.turns.keys.sorted().joinToString(";") { k ->
            "$k:[${y.turns.getValue(k).joinToString(",")}]"
        }
        val cut = y.cutOff.sorted().joinToString(",")
        val hs = y.headshunts.sorted().joinToString(",")
        return "turns={$turns}|cut=[$cut]|hs=[$hs]"
    }

    private fun fmtRoom(r: DepotTurnBackEngine.YardRoom): String {
        val p = r.plain.sorted().joinToString(",")
        val h = r.headshunts.sorted().joinToString(",")
        val b = r.behind.sorted().joinToString(",")
        val o = r.open.sorted().joinToString(",")
        val i = r.inside.keys.sorted().joinToString(",") { "$it:${r.inside.getValue(it)}" }
        return "p=[$p]|h=[$h]|b=[$b]|o=[$o]|i=[$i]"
    }

    private fun makeRun(from: Int, atMinute: Long): EmptyRunPlatLineRun = EmptyRunPlatLineRun(
        from = from,
        to = 1 - from,
        times = listOf(
            EmptyRunPlatRunTime(arrival = atMinute * 60L, departure = atMinute * 60L),
            EmptyRunPlatRunTime(arrival = (atMinute + 20L) * 60L, departure = (atMinute + 20L) * 60L),
        ),
    )

    private fun makeService(fromMinute: Long, toMinute: Long, every: Long): List<EmptyRunPlatLineRun> {
        val out = ArrayList<EmptyRunPlatLineRun>()
        var m = fromMinute
        while (m <= toMinute) {
            out += makeRun(0, m)
            out += makeRun(1, m + 30L)
            m += every
        }
        return out
    }

    private fun standingTrain(
        id: Long,
        net: EmptyRunPlatNetwork,
        edge: Long,
        offset: Long,
        backward: Boolean = false,
        length: Long = 1_024L,
    ): DeadlockDetTrain {
        val edgeLen = requireNotNull(net.edge(edge)).length
        val dir = if (backward) InterlockingDirection.BACKWARD else InterlockingDirection.FORWARD
        return DeadlockDetTrain(
            id = id,
            length = length,
            position = EmptyRunPlatPosition(InterlockingTraversal(edge, dir), offset),
            movementRate = 1_024L,
            movementEnd = if (offset < edgeLen) offset else null,
        )
    }

    private fun buildDepotContext(
        parsed: ParsedNet,
        dtbWorld: DepotTurnBackEngine.World,
        deadlockIds: () -> Set<Long> = { emptySet() },
        onDeadlockSearch: () -> Unit = {},
    ): DepotTurnBackEngine.Context {
        val servicePathMemo = ServicePathEngine.PathMemo()
        val spWorld = ServicePathEngine.World(
            base = dtbWorld.base,
            geometry = parsed.geometry,
            speeds = parsed.speeds,
            keepLeft = true,
            closed = dtbWorld.closedEdges,
        )
        val baseCtx = object : DepotEngine.Context {
            override fun path(
                world: DepotEngine.World,
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>?,
                keepingLeft: Boolean,
                avoiding: Set<Long>?,
                memo: DepotEngine.Memo,
            ): EmptyRunPlatPath? {
                val w = spWorld.copy(base = world)
                return when {
                    avoiding != null && eligible != null -> ServicePathEngine.pathAvoidingEdges(
                        w, from, toStation, length, eligible, keepingLeft, avoiding,
                    )
                    eligible != null -> ServicePathEngine.path(w, from, toStation, length, eligible, keepingLeft, servicePathMemo)
                    else -> ServicePathEngine.path(w, from, toStation, length, servicePathMemo)
                }
            }

            override fun isPassingLoop(world: DepotEngine.World, edge: Long): Boolean =
                ServicePathEngine.isPassingLoop(spWorld.copy(base = world), edge)

            override fun emptyRunLane(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                line: DepotEngine.Line,
                station: Long,
                memo: DepotEngine.Memo,
            ): EmptyRunPlatLane? = null

            override fun ownBerths(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                station: Long,
                length: Long,
                lane: EmptyRunPlatLane?,
                memo: DepotEngine.Memo,
            ): Set<EmptyRunPlatBerth>? = null

            override fun ownBerths(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                station: Long,
                memo: DepotEngine.Memo,
            ): Set<EmptyRunPlatBerth>? = null

            override fun keptToOwnBerths(
                world: DepotEngine.World,
                path: EmptyRunPlatPath,
                from: EmptyRunPlatPosition,
                toStation: Long,
                train: DeadlockDetTrain,
                own: Set<EmptyRunPlatBerth>?,
                memo: DepotEngine.Memo,
            ): EmptyRunPlatPath = path

            override fun keepsClear(
                world: DepotEngine.World,
                other: DeadlockDetTrain,
                own: Set<EmptyRunPlatBerth>?,
                station: Long,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun plannedSeconds(
                world: DepotEngine.World,
                from: EmptyRunPlatPlacement,
                along: EmptyRunPlatPath,
                line: DepotEngine.Line,
            ): Long? = RunningCurveEngine.leastSeconds(along.distance, TrainPerformance.STANDARD)

            override fun facesRingWay(
                world: DepotEngine.World,
                placement: EmptyRunPlatPlacement,
                way: EmptyRunPlatRingDirection,
                line: DepotEngine.Line,
                stop: Int,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun yard(
                world: DepotEngine.World,
                station: Long,
                train: DeadlockDetTrain,
                memo: DepotEngine.Memo,
            ): DepotEngine.Yard? = null

            override fun standsInside(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                depot: Long,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun trainsByWayOut(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                depot: Long,
                memo: DepotEngine.Memo,
            ): List<Long> = line.trains

            override fun pullOutFromInside(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                train: DeadlockDetTrain,
                depot: Long,
                stop: Long,
                way: EmptyRunPlatRingDirection?,
                memo: DepotEngine.Memo,
            ): EmptyTurnBackTrip? = null

            override fun trainComingForward(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): DepotEngine.Move? = null

            override fun trainPuttingAway(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): DepotEngine.Move? = null

            override fun timesToComeForward(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): List<Long> = emptyList()

            override fun hasTrainOnAHeadshunt(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun plannedService(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                service: Int,
                at: GameTime,
                memo: DepotEngine.Memo,
            ): DepotEngine.Planned? = null

            override fun nextDispatch(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                stream: DeadlockDetDispatchStream,
                planned: DepotEngine.Planned,
            ): GameTime? = null

            override fun hasReadyTrip(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                line: DepotEngine.Line,
                service: Int,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun nextChange(world: DepotEngine.World, line: DepotEngine.Line, after: GameTime): GameTime? = null

            override fun firstDeparture(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                trip: EmptyTurnBackTrip,
                stops: List<Long>,
            ): DeadlockDetTrain? {
                val tt = trip.deadheadTimetable(world.now) ?: return null
                return train.copy(timetable = tt, execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L), isDeadheading = true)
            }

            override fun dispatchTier(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo): DispatchTier =
                DispatchTier.MID

            override fun isSpreadOut(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo): Boolean = false

            override fun isOnASpreadOutLine(world: DepotEngine.World, train: DeadlockDetTrain, memo: DepotEngine.Memo): Boolean = false

            override fun dueRunDeparture(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): DeadlockDetTrain? = null

            override fun dueRunPreferredDeparture(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                line: DepotEngine.Line,
                memo: DepotEngine.Memo,
            ): DeadlockDetTrain? = null

            override fun runSentOut(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                run: Int,
                train: DeadlockDetTrain,
                day: Long,
                memo: DepotEngine.Memo,
            ): DeadlockDetTrain? = null

            override fun turnedBackForARun(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                index: Int,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun turnBackDepotEntry(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                index: Int,
                memo: DepotEngine.Memo,
            ): DepotEngine.Entry? = null

            override fun turnBackRun(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                train: DeadlockDetTrain,
                targets: List<Long>,
                memo: DepotEngine.Memo,
            ): EmptyTurnBackTrip? = null

            override fun turnBackPullOut(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                station: Long,
                soon: List<Long>,
                ready: List<Long>,
                memo: DepotEngine.Memo,
            ): DepotEngine.Move? = null

            override fun turnBackLeads(
                world: DepotEngine.World,
                line: DepotEngine.Line,
                station: Long,
                memo: DepotEngine.Memo,
            ): List<Long> = emptyList()

            override fun emptyRunWaits(
                world: DepotEngine.World,
                leaving: DeadlockDetTrain,
                line: DepotEngine.Line,
                lead: Long,
                memo: DepotEngine.Memo,
            ): Boolean = false

            override fun reservingDeparture(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                memo: DepotEngine.Memo,
            ): DeadlockDetReserving = DeadlockDetReserving.Granted(train)

            override fun reserving(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                following: Boolean,
                memo: DepotEngine.Memo,
            ): DeadlockDetReserving = DeadlockDetReserving.Granted(train)

            override fun awaitedRouteHolder(world: DepotEngine.World, train: Long, memo: DepotEngine.Memo): Long? = null

            override fun awaitedRouteCover(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                memo: DepotEngine.Memo,
            ): ((LoopCrossingResource) -> Boolean)? = null

            override fun heldTrack(world: DepotEngine.World, train: DeadlockDetTrain, memo: DepotEngine.Memo): DepotEngine.HeldTrack =
                DepotEngine.HeldTrack(emptyList(), emptyList())

            override fun held(world: DepotEngine.World, train: DeadlockDetTrain): Set<LoopCrossingResource> = emptySet()

            override fun routeEnvelope(world: DepotEngine.World, train: DeadlockDetTrain): Set<LoopCrossingResource> = emptySet()

            override fun approachEnd(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                along: List<EmptyRunPlatStretch>,
            ): Long? = null

            override fun authorityEnvelope(
                world: DepotEngine.World,
                train: DeadlockDetTrain,
                along: List<EmptyRunPlatStretch>,
                to: Long,
            ): Set<LoopCrossingResource> = emptySet()

            override fun fouls(
                world: DepotEngine.World,
                track: Collection<LoopCrossingResource>,
                isIn: (LoopCrossingResource) -> Boolean,
            ): Boolean = false
        }
        return DepotTurnBackEngine.wiredContext(
            world = dtbWorld,
            base = baseCtx,
            deadlockWithRoutes = { _, _ ->
                onDeadlockSearch()
                deadlockIds()
            },
            deadlockedTrainsUncached = { w ->
                if (!w.base.isTrafficControlEnabled) emptySet() else deadlockIds()
            },
        )
    }

    private val NET_Y1 = """
        N=1@33792,8192[1:-16384,0:[2];2:8192,0:[1]]|2@41984,8192[2:-8192,0:[3,4];3:32768,0:[2];4:16384,-1024:[2]]|3@74752,8192[3:-32768,0:[7,8];7:49152,0:[3];8:16384,1024:[3]]|4@17408,8192[1:16384,0:[]]|5@58368,7168[4:-16384,1024:[5,6];5:16384,-1024:[4];6:16384,-2048:[4]]|6@74752,6144[5:-16384,1024:[]]|7@74752,5120[6:-16384,2048:[]]|8@123904,8192[7:-49152,0:[11];10:-16384,1024:[11];11:8192,0:[7,10]]|9@91136,9216[8:-16384,-1024:[9];9:16384,0:[8]]|10@107520,9216[9:-16384,0:[10];10:16384,-1024:[9]]|11@132096,8192[11:-8192,0:[12,13];12:98304,0:[11];13:16384,1024:[11]]|12@230400,8192[12:-98304,0:[16];15:-16384,1024:[16];16:8192,0:[12,15]]|13@148480,9216[13:-16384,-1024:[14];14:65536,0:[13]]|14@214016,9216[14:-65536,0:[15];15:16384,-1024:[14]]|15@238592,8192[16:-8192,0:[17,18];17:32768,0:[16];18:16384,1024:[16]]|16@271360,8192[17:-32768,0:[]]|17@254976,9216[18:-16384,-1024:[19];19:16384,0:[18]]|18@271360,9216[19:-16384,0:[]]
        E=1:4->1:16384:[]|2:1->2:8192:[]|3:2->3:32768:[]|4:2->5:16416:[]|5:5->6:16416:[]|6:5->7:16512:[]|7:3->8:49152:[]|8:3->9:16416:[]|9:9->10:16384:[]|10:10->8:16416:[]|11:8->11:8192:[]|12:11->12:98304:[]|13:11->13:16416:[]|14:13->14:65536:[]|15:14->12:16416:[]|16:12->15:8192:[]|17:15->16:32768:[]|18:15->17:16416:[]|19:17->18:16384:[]
        P=3@1:1024..2048|3@5:14368..15392|3@6:14464..15488|1@7:20480..28672|1@9:4096..12288|2@17:20480..28672|2@19:4096..12288
        S=1:0|2:0|3:1
    """.trimIndent()

    private val NET_Y2 = """
        N=1@33792,8192[1:-16384,0:[3];2:-16384,1024:[3];3:8192,0:[1,2]]|2@41984,8192[3:-8192,0:[4,5];4:32768,0:[3];5:16384,-1024:[3]]|3@74752,8192[4:-32768,0:[8,9];8:49152,0:[4];9:16384,1024:[4]]|4@17408,8192[1:16384,0:[]]|5@17408,9216[2:16384,-1024:[]]|6@58368,7168[5:-16384,1024:[6,7];6:16384,-1024:[5];7:16384,-2048:[5]]|7@74752,6144[6:-16384,1024:[]]|8@74752,5120[7:-16384,2048:[]]|9@123904,8192[8:-49152,0:[12];11:-16384,1024:[12];12:8192,0:[8,11]]|10@91136,9216[9:-16384,-1024:[10];10:16384,0:[9]]|11@107520,9216[10:-16384,0:[11];11:16384,-1024:[10]]|12@132096,8192[12:-8192,0:[13,14];13:98304,0:[12];14:16384,1024:[12]]|13@230400,8192[13:-98304,0:[17];16:-16384,1024:[17];17:8192,0:[13,16]]|14@148480,9216[14:-16384,-1024:[15];15:65536,0:[14]]|15@214016,9216[15:-65536,0:[16];16:16384,-1024:[15]]|16@238592,8192[17:-8192,0:[18,19];18:32768,0:[17];19:16384,1024:[17]]|17@271360,8192[18:-32768,0:[]]|18@254976,9216[19:-16384,-1024:[20];20:16384,0:[19]]|19@271360,9216[20:-16384,0:[]]
        E=1:4->1:16384:[]|2:5->1:16416:[]|3:1->2:8192:[]|4:2->3:32768:[]|5:2->6:16416:[]|6:6->7:16416:[]|7:6->8:16512:[]|8:3->9:49152:[]|9:3->10:16416:[]|10:10->11:16384:[]|11:11->9:16416:[]|12:9->12:8192:[]|13:12->13:98304:[]|14:12->14:16416:[]|15:14->15:65536:[]|16:15->13:16416:[]|17:13->16:8192:[]|18:16->17:32768:[]|19:16->18:16416:[]|20:18->19:16384:[]
        P=3@1:1024..5120|3@2:1024..5120|3@6:11296..15392|3@7:11392..15488|1@8:20480..28672|1@10:4096..12288|2@18:20480..28672|2@20:4096..12288
        S=1:0|2:0|3:1
    """.trimIndent()

    private val NET_YPLAIN = """
        N=1@33792,8192[1:-16384,0:[2];2:8192,0:[1]]|2@41984,8192[2:-8192,0:[3];3:32768,0:[2,4];4:-16384,-1024:[3]]|3@74752,8192[3:-32768,0:[7,8];7:49152,0:[3];8:16384,1024:[3]]|4@17408,8192[1:16384,0:[]]|5@25600,7168[4:16384,1024:[5,6];5:-16384,-1024:[4];6:-16384,-2048:[4]]|6@9216,6144[5:16384,1024:[]]|7@9216,5120[6:16384,2048:[]]|8@123904,8192[7:-49152,0:[11];10:-16384,1024:[11];11:8192,0:[7,10]]|9@91136,9216[8:-16384,-1024:[9];9:16384,0:[8]]|10@107520,9216[9:-16384,0:[10];10:16384,-1024:[9]]|11@132096,8192[11:-8192,0:[12,13];12:98304,0:[11];13:16384,1024:[11]]|12@230400,8192[12:-98304,0:[16];15:-16384,1024:[16];16:8192,0:[12,15]]|13@148480,9216[13:-16384,-1024:[14];14:65536,0:[13]]|14@214016,9216[14:-65536,0:[15];15:16384,-1024:[14]]|15@238592,8192[16:-8192,0:[17,18];17:32768,0:[16];18:16384,1024:[16]]|16@271360,8192[17:-32768,0:[]]|17@254976,9216[18:-16384,-1024:[19];19:16384,0:[18]]|18@271360,9216[19:-16384,0:[]]
        E=1:4->1:16384:[]|2:1->2:8192:[]|3:2->3:32768:[]|4:2->5:16416:[]|5:5->6:16416:[]|6:5->7:16512:[]|7:3->8:49152:[]|8:3->9:16416:[]|9:9->10:16384:[]|10:10->8:16416:[]|11:8->11:8192:[]|12:11->12:98304:[]|13:11->13:16416:[]|14:13->14:65536:[]|15:14->12:16416:[]|16:12->15:8192:[]|17:15->16:32768:[]|18:15->17:16416:[]|19:17->18:16384:[]
        P=3@1:1024..2048|3@5:14368..15392|3@6:14464..15488|1@7:20480..28672|1@9:4096..12288|2@17:20480..28672|2@19:4096..12288
        S=1:0|2:0|3:1
    """.trimIndent()

    private val NET_YCUT = """
        N=1@33792,8192[1:-16384,0:[2];2:8192,0:[1]]|2@41984,8192[2:-8192,0:[3,4];3:32768,0:[2];4:16384,-1024:[2]]|3@74752,8192[3:-32768,0:[7,8];7:49152,0:[3];8:16384,1024:[3]]|4@17408,8192[1:16384,0:[]]|5@58368,7168[4:-16384,1024:[5];5:16384,-1024:[4]]|6@74752,6144[5:-16384,1024:[]]|7@9216,2048[6:16384,0:[]]|8@25600,2048[6:-16384,0:[]]|9@123904,8192[7:-49152,0:[11];10:-16384,1024:[11];11:8192,0:[7,10]]|10@91136,9216[8:-16384,-1024:[9];9:16384,0:[8]]|11@107520,9216[9:-16384,0:[10];10:16384,-1024:[9]]|12@132096,8192[11:-8192,0:[12,13];12:98304,0:[11];13:16384,1024:[11]]|13@230400,8192[12:-98304,0:[16];15:-16384,1024:[16];16:8192,0:[12,15]]|14@148480,9216[13:-16384,-1024:[14];14:65536,0:[13]]|15@214016,9216[14:-65536,0:[15];15:16384,-1024:[14]]|16@238592,8192[16:-8192,0:[17,18];17:32768,0:[16];18:16384,1024:[16]]|17@271360,8192[17:-32768,0:[]]|18@254976,9216[18:-16384,-1024:[19];19:16384,0:[18]]|19@271360,9216[19:-16384,0:[]]
        E=1:4->1:16384:[]|2:1->2:8192:[]|3:2->3:32768:[]|4:2->5:16416:[]|5:5->6:16416:[]|6:7->8:16384:[]|7:3->9:49152:[]|8:3->10:16416:[]|9:10->11:16384:[]|10:11->9:16416:[]|11:9->12:8192:[]|12:12->13:98304:[]|13:12->14:16416:[]|14:14->15:65536:[]|15:15->13:16416:[]|16:13->16:8192:[]|17:16->17:32768:[]|18:16->18:16416:[]|19:18->19:16384:[]
        P=3@1:1024..2048|3@5:14368..15392|3@6:1024..2048|1@7:20480..28672|1@9:4096..12288|2@17:20480..28672|2@19:4096..12288
        S=1:0|2:0|3:1
    """.trimIndent()

    private val NET_SINGLE = """
        N=1@8192,16384[1:16384,0:[]]|2@24576,16384[1:-16384,0:[2,3];2:16384,0:[1];3:16384,1024:[1]]|3@40960,16384[2:-16384,0:[4];4:24576,0:[2]]|4@40960,17408[3:-16384,-1024:[5];5:24576,0:[3]]|5@65536,16384[4:-24576,0:[6];6:16384,0:[4]]|6@65536,17408[5:-24576,0:[7];7:16384,-1024:[5]]|7@81920,16384[6:-16384,0:[8];7:-16384,1024:[8];8:32768,0:[6,7]]|8@114688,16384[8:-32768,0:[9,10];9:16384,0:[8];10:16384,1024:[8]]|9@131072,16384[9:-16384,0:[11];11:24576,0:[9]]|10@131072,17408[10:-16384,-1024:[12];12:24576,0:[10]]|11@155648,16384[11:-24576,0:[13];13:16384,0:[11]]|12@155648,17408[12:-24576,0:[14];14:16384,-1024:[12]]|13@172032,16384[13:-16384,0:[15];14:-16384,1024:[15];15:32768,0:[13,14]]|14@204800,16384[15:-32768,0:[16,17];16:16384,0:[15];17:16384,1024:[15]]|15@221184,16384[16:-16384,0:[18];18:24576,0:[16]]|16@221184,17408[17:-16384,-1024:[19];19:24576,0:[17]]|17@245760,16384[18:-24576,0:[]]|18@245760,17408[19:-24576,0:[]]
        E=1:1->2:16384:[]|2:2->3:16384:[]|3:2->4:16416:[]|4:3->5:24576:[]|5:4->6:24576:[]|6:5->7:16384:[]|7:6->7:16416:[]|8:7->8:32768:[]|9:8->9:16384:[]|10:8->10:16416:[]|11:9->11:24576:[]|12:10->12:24576:[]|13:11->13:16384:[]|14:12->13:16416:[]|15:13->14:32768:[]|16:14->15:16384:[]|17:14->16:16416:[]|18:15->17:24576:[]|19:16->18:24576:[]
        P=4@1:2048..12288|1@4:4096..20480|1@5:4096..20480|2@11:4096..20480|2@12:4096..20480|3@18:4096..20480|3@19:4096..20480
        S=1:0|2:0|3:0|4:1
    """.trimIndent()

    private val NET_DOUBLE = """
        N=1@8192,16384[1:16384,0:[]]|2@24576,16384[1:-16384,0:[2,24];2:16384,0:[1];24:16384,1024:[1]]|3@40960,16384[2:-16384,0:[4];4:16384,0:[2]]|4@57344,16384[4:-16384,0:[6];6:24576,0:[4,25];25:-16384,1024:[6]]|5@81920,16384[6:-24576,0:[8,26];8:16384,0:[6];26:16384,1024:[6]]|6@98304,16384[8:-16384,0:[10];10:16384,0:[8]]|7@114688,16384[10:-16384,0:[12];12:24576,0:[10,27];27:-16384,1024:[12]]|8@139264,16384[12:-24576,0:[14,28];14:16384,0:[12];28:16384,1024:[12]]|9@155648,16384[14:-16384,0:[16];16:16384,0:[14]]|10@172032,16384[16:-16384,0:[18];18:24576,0:[16,29];29:-16384,1024:[18]]|11@196608,16384[18:-24576,0:[20,30];20:16384,0:[18];30:16384,1024:[18]]|12@212992,16384[20:-16384,0:[22];22:16384,0:[20]]|13@229376,16384[22:-16384,0:[];31:-16384,1024:[]]|14@24576,17408[3:16384,0:[]]|15@40960,17408[3:-16384,0:[5,25];5:16384,0:[3,24];24:-16384,-1024:[5];25:16384,-1024:[3]]|16@57344,17408[5:-16384,0:[7];7:24576,0:[5]]|17@81920,17408[7:-24576,0:[9];9:16384,0:[7]]|18@98304,17408[9:-16384,0:[11,27];11:16384,0:[9,26];26:-16384,-1024:[11];27:16384,-1024:[9]]|19@114688,17408[11:-16384,0:[13];13:24576,0:[11]]|20@139264,17408[13:-24576,0:[15];15:16384,0:[13]]|21@155648,17408[15:-16384,0:[17,29];17:16384,0:[15,28];28:-16384,-1024:[17];29:16384,-1024:[15]]|22@172032,17408[17:-16384,0:[19];19:24576,0:[17]]|23@196608,17408[19:-24576,0:[21];21:16384,0:[19]]|24@212992,17408[21:-16384,0:[23,31];23:16384,0:[21,30];30:-16384,-1024:[23];31:16384,-1024:[21]]|25@229376,17408[23:-16384,0:[]]
        E=1:1->2:16384:[]|2:2->3:16384:[]|3:14->15:16384:[]|4:3->4:16384:[]|5:15->16:16384:[]|6:4->5:24576:[]|7:16->17:24576:[]|8:5->6:16384:[]|9:17->18:16384:[]|10:6->7:16384:[]|11:18->19:16384:[]|12:7->8:24576:[]|13:19->20:24576:[]|14:8->9:16384:[]|15:20->21:16384:[]|16:9->10:16384:[]|17:21->22:16384:[]|18:10->11:24576:[]|19:22->23:24576:[]|20:11->12:16384:[]|21:23->24:16384:[]|22:12->13:16384:[]|23:24->25:16384:[]|24:2->15:16416:[]|25:15->4:16416:[]|26:5->18:16416:[]|27:18->7:16416:[]|28:8->21:16416:[]|29:21->10:16416:[]|30:11->24:16416:[]|31:24->13:16416:[]
        P=4@1:2048..12288|1@6:4096..20480|1@7:4096..20480|2@12:4096..20480|2@13:4096..20480|3@18:4096..20480|3@19:4096..20480
        S=1:0|2:0|3:0|4:1
    """.trimIndent()

    private val NET_RING = """
        N=1@4096,3072[1:1024,0:[8];8:-1338,0:[1]]|2@5120,3072[1:-1024,0:[2];2:1024,0:[1]]|3@6144,3072[2:-1024,0:[3];3:1338,0:[2]]|4@7168,4096[3:0,-1338:[4];4:0,1338:[3]]|5@6144,5120[4:1338,0:[5];5:-1024,0:[4]]|6@5120,5120[5:1024,0:[6];6:-1024,0:[5]]|7@4096,5120[6:1024,0:[7];7:-1338,0:[6]]|8@3072,4096[7:0,1338:[8];8:0,-1338:[7]]|9@3072,2048[9:2048,0:[16];16:-2676,0:[9]]|10@5120,2048[9:-2048,0:[10];10:2048,0:[9]]|11@7168,2048[10:-2048,0:[11];11:2676,0:[10]]|12@9216,4096[11:0,-2676:[12];12:0,2676:[11]]|13@7168,6144[12:2676,0:[13];13:-2048,0:[12]]|14@5120,6144[13:2048,0:[14];14:-2048,0:[13]]|15@3072,6144[14:2048,0:[15];15:-2676,0:[14]]|16@1024,4096[15:0,2676:[16];16:0,-2676:[15]]
        E=1:1->2:1024:[]|2:2->3:1024:[]|3:3->4:2048:[0-2048@15]|4:4->5:2048:[0-2048@15]|5:5->6:1024:[]|6:6->7:1024:[]|7:7->8:2048:[0-2048@15]|8:8->1:2048:[0-2048@15]|9:9->10:2048:[]|10:10->11:2048:[]|11:11->12:4090:[0-4090@25]|12:12->13:4090:[0-4090@25]|13:13->14:2048:[]|14:14->15:2048:[]|15:15->16:4090:[0-4090@25]|16:16->9:4090:[0-4090@25]
        P=1@1:512..1024|2@2:512..1024|3@3:1536..2048|4@5:512..1024|5@6:512..1024|6@7:1536..2048|1@9:1536..2048|2@10:1536..2048|3@11:3578..4090|4@13:1536..2048|5@14:1536..2048|6@15:3578..4090
        S=1:0|2:0|3:0|4:0|5:0|6:0
    """.trimIndent()

    // endregion

    // region 2. Swift 6.4.4 Golden Sweep G1 — DepotTurnBackEngine (178 lines)

    @Test
    fun goldenSweepG1DepotTurnBackMatchesSwift644() {
        val lines = ArrayList<String>(200)
        val y1 = parseNetwork(NET_Y1)
        val y2 = parseNetwork(NET_Y2)
        val yPlain = parseNetwork(NET_YPLAIN)
        val yCut = parseNetwork(NET_YCUT)

        data class Fx(val tag: String, val net: ParsedNet, val leadEdge: Long)
        val fixtures = listOf(
            Fx("y1", y1, leadEdge = 3L),
            Fx("y2", y2, leadEdge = 4L),
            Fx("yPlain", yPlain, leadEdge = 3L),
            Fx("yCut", yCut, leadEdge = 3L),
        )

        // 1. depotYard queries across all topologies, lengths, non-depot, and closed lead
        for (fx in fixtures) {
            val base = DepotEngine.World(network = fx.net.network, stations = fx.net.stations, now = GameTime.ofMinutes(600L))
            val w = DepotTurnBackEngine.World(base)
            val memo = DepotTurnBackEngine.Memo()
            for (len in longArrayOf(512L, 1_024L, 2_048L, 8_192L)) {
                lines += "dy|${fx.tag}|depot|$len|${fmtYard(DepotTurnBackEngine.depotYard(w, 3L, len, memo))}"
            }
            lines += "dy|${fx.tag}|stopB|${fmtYard(DepotTurnBackEngine.depotYard(w, 1L, 1_024L, memo))}"
            val closedWorld = DepotTurnBackEngine.World(base, closedEdges = setOf(fx.leadEdge))
            lines += "dy|${fx.tag}|closedLead|${fmtYard(DepotTurnBackEngine.depotYard(closedWorld, 3L, 1_024L, DepotTurnBackEngine.Memo()))}"
        }

        fun probeYard(label: String, parsed: ParsedNet, w: DepotTurnBackEngine.World, lineId: Long) {
            val memo = DepotTurnBackEngine.Memo()
            val yard = DepotTurnBackEngine.depotYard(w, 3L, 1_024L, memo)
            if (yard == null) {
                lines += "probe|$label|noYard"
                return
            }
            val line = w.base.lines.first { it.id == lineId }
            val ctx = buildDepotContext(parsed, w)
            val byWayOut = DepotTurnBackEngine.trainsByWayOut(w, line, 3L, memo).joinToString(",")
            val onHs = DepotTurnBackEngine.hasTrainOnAHeadshunt(w, line, memo)
            lines += "probe|$label|byOut=[$byWayOut]|onHs=$onHs"
            for (t in w.base.trains) {
                val room = DepotTurnBackEngine.yardRoom(w, 3L, yard, t)
                val left = DepotTurnBackEngine.yardSidingsLeft(w, 3L, yard, t)
                val berths = DepotTurnBackEngine.yardBerths(w, 3L, yard, t)
                val inside = DepotTurnBackEngine.standsInside(w, t, 3L, memo)
                val yor = DepotTurnBackEngine.yardOfRun(w.base, t)?.toString() ?: "nil"
                val po = DepotTurnBackEngine.pullOutFromInside(w, line, t, 3L, 1L, null, memo, ctx)
                lines += "probeT|$label|T${t.id}|in=$inside|yor=$yor|left=$left|room=${fmtRoom(room)}|berths=${fmtBerthSet(berths)}|po=${fmtTrip(po)}"
            }
        }

        val y1Runs = listOf(makeRun(0, 660L), makeRun(0, 675L))

        // Scenario A: y1_sameLine
        run {
            val bIn0 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 5L && it.traversal.direction == InterlockingDirection.FORWARD }
            val bHs0 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 1L && it.traversal.direction == InterlockingDirection.FORWARD }
            val bStop = y1.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
            val t1 = standingTrain(1L, y1.network, 5L, bIn0.offset)
            val t2 = standingTrain(2L, y1.network, 1L, bHs0.offset)
            val t3 = standingTrain(3L, y1.network, bStop.traversal.edge, bStop.offset, backward = true)
            val lineL = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L, 2L, 3L), runs = y1Runs, runDays = listOf(null, null)),
                depots = listOf(3L),
            )
            val w = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y1.network,
                    stations = y1.stations,
                    lines = listOf(lineL),
                    trains = listOf(t1, t2, t3),
                    now = GameTime.ofMinutes(600L),
                    isTrafficControlEnabled = true,
                    blockSections = true,
                ),
            )
            probeYard("y1_sameLine", y1, w, 1L)
            val ctx = buildDepotContext(y1, w)
            val dm = DepotTurnBackEngine.Memo()
            val toFwd = DepotTurnBackEngine.trainsToComeForward(w, lineL, dm, ctx)
            lines += "ttcf|y1_sameLine|[${toFwd.joinToString(";") { "d=${it.depot},at=${it.at},idx=${it.index},trip=${fmtTrip(it.trip)},on=${fmtTrip(it.onward)}" }}]"
            lines += "tcf|y1_sameLine|${DepotTurnBackEngine.trainComingForward(w, lineL, dm, ctx)?.let { "${it.index}:${fmtTrip(it.trip)}" } ?: "nil"}"
            lines += "tpa|y1_sameLine|${DepotTurnBackEngine.trainPuttingAway(w, lineL, dm, ctx)?.let { "${it.index}:${fmtTrip(it.trip)}" } ?: "nil"}"
        }

        // Scenario B: y1_otherLine
        run {
            val bIn0 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 5L && it.traversal.direction == InterlockingDirection.FORWARD }
            val bIn1 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 6L && it.traversal.direction == InterlockingDirection.FORWARD }
            val bStop = y1.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
            val t1 = standingTrain(1L, y1.network, 5L, bIn0.offset)
            val t2 = standingTrain(2L, y1.network, 6L, bIn1.offset)
            val t3 = standingTrain(3L, y1.network, bStop.traversal.edge, bStop.offset, backward = true)
            val lineL = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L, 2L), runs = y1Runs, runDays = listOf(null, null)),
                depots = listOf(3L),
            )
            val lineM = DepotEngine.Line(
                EmptyRunPlatLine(id = 2L, stops = listOf(1L, 2L), trains = listOf(3L), runs = listOf(makeRun(0, 540L)), runDays = listOf(null)),
                depots = listOf(3L),
            )
            val w = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y1.network,
                    stations = y1.stations,
                    lines = listOf(lineL, lineM),
                    trains = listOf(t1, t2, t3),
                    now = GameTime.ofMinutes(600L),
                    isTrafficControlEnabled = true,
                    blockSections = true,
                ),
            )
            probeYard("y1_otherLine", y1, w, 1L)
            probeYard("y1_otherLine_M", y1, w, 2L)
        }

        // Scenario C: y1_noRuns
        run {
            val bStop = y1.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
            val th1 = standingTrain(1L, y1.network, bStop.traversal.edge, bStop.offset, backward = true)
            val lineL = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), runs = y1Runs, runDays = listOf(null, null)),
                depots = listOf(3L),
            )
            val lineH = DepotEngine.Line(
                EmptyRunPlatLine(id = 2L, stops = listOf(1L, 2L), trains = listOf(1L)),
                depots = listOf(3L),
            )
            val w = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y1.network,
                    stations = y1.stations,
                    lines = listOf(lineL, lineH),
                    trains = listOf(th1),
                    now = GameTime.ofMinutes(600L),
                    isTrafficControlEnabled = true,
                    blockSections = true,
                ),
            )
            probeYard("y1_noRuns", y1, w, 2L)
        }

        // Scenario D: y2_tandem
        run {
            val y2Runs = makeService(660L, 900L, 24L)
            val dummyBase = DepotEngine.World(network = y2.network, stations = y2.stations)
            val slotsIn0 = TandemDepotEngine.depotStablingSlots(dummyBase, 3L, 1_024L)
                .filter { it.edge == 6L && it.direction == InterlockingDirection.FORWARD }
                .sortedByDescending { it.end }
            val slotsHs0 = TandemDepotEngine.depotStablingSlots(dummyBase, 3L, 1_024L)
                .filter { it.edge == 1L && it.direction == InterlockingDirection.FORWARD }
                .sortedByDescending { it.end }
            val tt1 = standingTrain(1L, y2.network, 6L, slotsIn0[0].end)
            val tt2 = standingTrain(2L, y2.network, 6L, slotsIn0[1].end)
            val tt3 = standingTrain(3L, y2.network, 1L, slotsHs0[0].end)
            val lineL = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L, 2L, 3L), runs = y2Runs, runDays = List(y2Runs.size) { null }),
                depots = listOf(3L),
            )
            val w = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y2.network,
                    stations = y2.stations,
                    lines = listOf(lineL),
                    trains = listOf(tt1, tt2, tt3),
                    now = GameTime.ofMinutes(600L),
                    isTrafficControlEnabled = true,
                    blockSections = true,
                ),
            )
            probeYard("y2_tandem", y2, w, 1L)
            val ctx = buildDepotContext(y2, w)
            val dm = DepotTurnBackEngine.Memo()
            val toFwd = DepotTurnBackEngine.trainsToComeForward(w, lineL, dm, ctx)
            lines += "ttcf|y2_tandem|[${toFwd.joinToString(";") { "d=${it.depot},at=${it.at},idx=${it.index},trip=${fmtTrip(it.trip)},on=${fmtTrip(it.onward)}" }}]"
            lines += "tpa|y2_tandem|${DepotTurnBackEngine.trainPuttingAway(w, lineL, dm, ctx)?.let { "${it.index}:${fmtTrip(it.trip)}" } ?: "nil"}"
            val firstMove = toFwd.first()
            val wAt = DepotTurnBackEngine.World(w.base.copy(now = GameTime(firstMove.at)))
            val ctxAt = buildDepotContext(y2, wAt)
            lines += "tcf|y2_atMove|${DepotTurnBackEngine.trainComingForward(wAt, lineL, DepotTurnBackEngine.Memo(), ctxAt)?.let { "${it.index}:${fmtTrip(it.trip)}" } ?: "nil"}"
        }

        // Scenario E: y1_activeYardRun & y1_activeYardRun_hsFull
        run {
            val bIn0 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 5L && it.traversal.direction == InterlockingDirection.FORWARD }
            val bStop = y1.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
            val tIn = standingTrain(1L, y1.network, 5L, bIn0.offset)
            val tOut = standingTrain(2L, y1.network, bStop.traversal.edge, bStop.offset, backward = true)
            val lineL = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L, 2L), runs = y1Runs, runDays = listOf(null, null)),
                depots = listOf(3L),
            )
            val now = GameTime.ofMinutes(650L)
            val wPre = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y1.network,
                    stations = y1.stations,
                    lines = listOf(lineL),
                    trains = listOf(tIn, tOut),
                    now = now,
                    isTrafficControlEnabled = true,
                    blockSections = true,
                ),
            )
            val ctxPre = buildDepotContext(y1, wPre)
            val yardTrip = DepotTurnBackEngine.trainComingForward(wPre, lineL, DepotTurnBackEngine.Memo(), ctxPre)
            lines += "e_tcf|${yardTrip?.let { "${it.index}:${fmtTrip(it.trip)}" } ?: "nil"}"
            val dep = GameTime(now.seconds + 42L)
            val arr = GameTime(dep.seconds + 81L)
            val tInActive = tIn.copy(
                timetable = listOf(
                    EmptyRunPlatScheduledStop(3L, now, dep, reverses = true),
                    EmptyRunPlatScheduledStop(3L, arr, arr, reverses = true),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(arrival = now),
                isDeadheading = true,
            )
            val wActive = DepotTurnBackEngine.World(wPre.base.copy(trains = listOf(tInActive, tOut)))
            probeYard("y1_activeYardRun", y1, wActive, 1L)

            val bHs0 = y1.network.berths(3L, 1_024L).first { it.traversal.edge == 1L && it.traversal.direction == InterlockingDirection.FORWARD }
            val tHs = standingTrain(3L, y1.network, 1L, bHs0.offset)
            val lineFull = lineL.copy(service = lineL.service.copy(trains = listOf(1L, 2L, 3L)))
            val wFull = DepotTurnBackEngine.World(
                wPre.base.copy(lines = listOf(lineFull), trains = listOf(tInActive, tOut, tHs)),
            )
            probeYard("y1_activeYardRun_hsFull", y1, wFull, 1L)
        }

        // 3. runsMissingTrains: 120 seeded SplitMix64 trials
        val rng = SplitMix64(0x2216_0001uL)
        val extremes = longArrayOf(Long.MIN_VALUE, Long.MIN_VALUE + 1L, -100L, 0L, 1L, 100L, Long.MAX_VALUE - 1L, Long.MAX_VALUE)
        for (i in 0 until 120) {
            val sCount = rng.nextInt(0, 10)
            val rCount = rng.nextInt(0, 10)
            val starts = ArrayList<Long>(sCount)
            val ready = ArrayList<Long>(rCount)
            repeat(sCount) {
                starts += if (rng.nextInt(0, 5) == 0) extremes[rng.nextInt(0, extremes.size - 1)] else rng.nextLong(-50L, 50L)
            }
            repeat(rCount) {
                ready += if (rng.nextInt(0, 5) == 0) extremes[rng.nextInt(0, extremes.size - 1)] else rng.nextLong(-50L, 50L)
            }
            ready.sort()
            val miss = DepotTurnBackEngine.runsMissingTrains(starts, ready)
            lines += "rmt|$i|[${miss.joinToString(",")}]"
        }

        // 4. Decision 2171 multi-line single-search deadlock cache check under both modes
        for ((blocks, control) in listOf(true to true, false to false)) {
            val l0 = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L), runs = makeService(660L, 900L, 24L)),
                depots = listOf(3L),
            )
            val l1 = DepotEngine.Line(
                EmptyRunPlatLine(id = 2L, stops = listOf(1L, 2L), trains = listOf(2L), runs = makeService(668L, 900L, 24L)),
                depots = listOf(3L),
            )
            val l2 = DepotEngine.Line(
                EmptyRunPlatLine(id = 3L, stops = listOf(1L, 2L), trains = listOf(3L), runs = makeService(676L, 900L, 24L)),
                depots = listOf(3L),
            )
            val w = DepotTurnBackEngine.World(
                DepotEngine.World(
                    network = y2.network,
                    stations = y2.stations,
                    lines = listOf(l0, l1, l2),
                    trains = listOf(
                        standingTrain(1L, y2.network, 1L, 5_120L),
                        standingTrain(2L, y2.network, 2L, 5_120L),
                        standingTrain(3L, y2.network, 6L, 15_392L),
                    ),
                    now = GameTime.ofMinutes(655L),
                    isTrafficControlEnabled = control,
                    blockSections = blocks,
                ),
            )
            var searchCalls = 0
            val ctx = buildDepotContext(y2, w, deadlockIds = { if (control) setOf(1L) else emptySet() }, onDeadlockSearch = { searchCalls += 1 })
            val audit = DepotTurnBackEngine.AnswerAudit()
            val memo = DepotTurnBackEngine.Memo().also { it.answerAudit = audit }
            repeat(3) { DepotTurnBackEngine.isWanted(w, 3L, memo, ctx) }
            assertEquals(1, audit.deadlocksSearched)
            assertEquals(2, audit.deadlocksKept)
            if (control) assertEquals(1, searchCalls) else assertEquals(0, searchCalls)
            lines += "d2171|$blocks|$control|searched=${audit.deadlocksSearched > 0}|kept=${audit.deadlocksKept > 0}|maxOnePerStep=${audit.deadlocksSearched <= 1}"
        }

        assertEquals(178, lines.size)
        assertEquals(
            "b7a0f313c81a5becc4be446cb4e279aadab70278d705f49dc9991738e12c2238",
            sha256(lines.joinToString("\n")),
        )
    }

    // endregion

    // region 3. Swift 6.4.4 Golden Sweep G2 — ServiceDirectionsEngine (127 lines)

    @Test
    fun goldenSweepG2ServiceDirectionsMatchesSwift644() {
        val lines = ArrayList<String>(140)
        val single = parseNetwork(NET_SINGLE)
        val dbl = parseNetwork(NET_DOUBLE)
        val ring = parseNetwork(NET_RING)

        fun makeSingleWorld(keepLeft: Boolean, tc: Boolean, trains: List<DeadlockDetTrain> = emptyList(), baseTrains: List<Long> = emptyList(), exprTrains: List<Long> = emptyList()): ServiceDirectionsEngine.World {
            val line = DepotEngine.Line(
                EmptyRunPlatLine(
                    id = 1L,
                    stops = listOf(1L, 2L, 3L),
                    patterns = listOf(EmptyRunPlatPattern(calls = listOf(0, 2), trains = exprTrains)),
                    trains = baseTrains,
                ),
                depots = listOf(4L),
            )
            val base = DepotEngine.World(
                network = single.network,
                stations = single.stations,
                lines = listOf(line),
                trains = trains,
                now = GameTime.ofMinutes(600L),
                isTrafficControlEnabled = tc,
            )
            val sp = ServicePathEngine.World(base = base, geometry = single.geometry, speeds = single.speeds, keepLeft = keepLeft)
            return ServiceDirectionsEngine.World(pathsWorld = sp, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))
        }

        fun makeDoubleWorld(keepLeft: Boolean, tc: Boolean, trains: List<DeadlockDetTrain> = emptyList(), lineTrains: List<Long> = emptyList()): ServiceDirectionsEngine.World {
            val run = EmptyRunPlatLineRun(
                from = 0,
                to = 2,
                times = listOf(
                    EmptyRunPlatRunTime(600L * 60L, 600L * 60L),
                    EmptyRunPlatRunTime(610L * 60L, 611L * 60L),
                    EmptyRunPlatRunTime(620L * 60L, 620L * 60L),
                ),
            )
            val line = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L, 3L), trains = lineTrains, runs = listOf(run), runDays = listOf(null)),
                depots = listOf(4L),
            )
            val base = DepotEngine.World(
                network = dbl.network,
                stations = dbl.stations,
                lines = listOf(line),
                trains = trains,
                now = GameTime.ofMinutes(600L),
                isTrafficControlEnabled = tc,
            )
            val sp = ServicePathEngine.World(base = base, geometry = dbl.geometry, speeds = dbl.speeds, keepLeft = keepLeft)
            return ServiceDirectionsEngine.World(pathsWorld = sp, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))
        }

        fun makeRingWorld(trains: List<DeadlockDetTrain> = emptyList(), lineTrains: List<Long> = emptyList()): ServiceDirectionsEngine.World {
            val line = DepotEngine.Line(
                EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L, 3L, 4L, 5L, 6L), trains = lineTrains, isRing = true),
            )
            val base = DepotEngine.World(
                network = ring.network,
                stations = ring.stations,
                lines = listOf(line),
                trains = trains,
                now = GameTime.ofMinutes(600L),
                isTrafficControlEnabled = true,
            )
            val sp = ServicePathEngine.World(base = base, geometry = ring.geometry, speeds = ring.speeds, keepLeft = true)
            return ServiceDirectionsEngine.World(pathsWorld = sp, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))
        }

        // 1. oneWayAgainst & plannedEdges across single, double, and ring
        for (keepLeft in booleanArrayOf(true, false)) {
            for (tc in booleanArrayOf(true, false)) {
                val ws = makeSingleWorld(keepLeft, tc)
                val ls = ws.lines[0]
                lines += "owa|single|$keepLeft|$tc|${fmtTravSet(ServiceDirectionsEngine.oneWayAgainst(ws, ls, 1_024L))}"
                lines += "pe|single|$keepLeft|$tc|${ServiceDirectionsEngine.plannedEdges(ws, ls, 1_024L).sorted().joinToString(",")}"

                val wd = makeDoubleWorld(keepLeft, tc)
                val ld = wd.lines[0]
                lines += "owa|double|$keepLeft|$tc|${fmtTravSet(ServiceDirectionsEngine.oneWayAgainst(wd, ld, 1_024L))}"
                lines += "pe|double|$keepLeft|$tc|${ServiceDirectionsEngine.plannedEdges(wd, ld, 1_024L).sorted().joinToString(",")}"
            }
        }
        run {
            val wr = makeRingWorld()
            val lr = wr.lines[0]
            lines += "owa|ring|${fmtTravSet(ServiceDirectionsEngine.oneWayAgainst(wr, lr, 512L))}"
            lines += "pe|ring|${ServiceDirectionsEngine.plannedEdges(wr, lr, 512L).sorted().joinToString(",")}"
        }

        // 2. lineAgainst & lineDirectionPath
        run {
            val bDep = dbl.network.berths(4L, 1_024L).first { it.traversal.direction == InterlockingDirection.FORWARD }
            val d1 = standingTrain(1L, dbl.network, bDep.traversal.edge, bDep.offset)
            val wd = makeDoubleWorld(keepLeft = true, tc = false, trains = listOf(d1), lineTrains = listOf(1L))
            val pm = ServiceDirectionsEngine.PathMemo()
            val nonDh = d1.copy(isDeadheading = false)
            lines += "la|nonDh|${ServiceDirectionsEngine.lineAgainst(wd, nonDh, pm)?.let(::fmtTravSet) ?: "nil"}"
            val dh = d1.copy(isDeadheading = true)
            val against = ServiceDirectionsEngine.lineAgainst(wd, dh, pm)
            lines += "la|dh_tcOff|${against?.let(::fmtTravSet) ?: "nil"}"
            lines += "la|dh_cached|${ServiceDirectionsEngine.lineAgainst(wd, dh, pm)?.let(::fmtTravSet) ?: "nil"}"
            val wdOn = makeDoubleWorld(keepLeft = true, tc = true, trains = listOf(d1), lineTrains = listOf(1L))
            lines += "la|dh_tcOn|${ServiceDirectionsEngine.lineAgainst(wdOn, dh, ServiceDirectionsEngine.PathMemo())?.let(::fmtTravSet) ?: "nil"}"

            val againstSet = requireNotNull(against)
            val wdNoLeft = makeDoubleWorld(keepLeft = false, tc = false, trains = listOf(d1), lineTrains = listOf(1L))
            // dbl.edges[5] in Swift was [eDep] + southEdges[0..10] -> southEdges[4] = edge 10 (node 6->7)
            val standingEdge = setOf(10L)
            for ((tag, stFrom, stTo) in listOf(Triple("CtoA", 3L, 1L), Triple("AtoC", 1L, 3L))) {
                for ((bi, berth) in dbl.network.berths(stFrom, 1_024L).withIndex()) {
                    val start = EmptyRunPlatPosition(berth.traversal, berth.offset)
                    val p = ServicePathEngine.path(wdNoLeft.pathsWorld, start, stTo, 1_024L) ?: continue
                    val rerouted = ServiceDirectionsEngine.lineDirectionPath(wd, p, start, stTo, dh, againstSet)
                    val reroutedAvoid = ServiceDirectionsEngine.lineDirectionPath(wd, p, start, stTo, dh, againstSet, standingEdge)
                    lines += "ldp|$tag|$bi|p=${fmtPath(p)}|r=${fmtPath(rerouted)}|ra=${fmtPath(reroutedAvoid)}"
                }
            }
        }

        // 3. opposingServiceTraversals, opposingParts, berthOpposingParts, hasOpposingTraffic, firstCallTraversals
        run {
            val bA0 = single.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.FORWARD }
            val bA1 = single.network.berths(1L, 1_024L).last { it.traversal.direction == InterlockingDirection.FORWARD }
            val bC0 = single.network.berths(3L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
            val bB0 = single.network.berths(2L, 1_024L).first { it.traversal.direction == InterlockingDirection.FORWARD }

            val tt = listOf(
                EmptyRunPlatScheduledStop(1L, GameTime.ofMinutes(600L), GameTime.ofMinutes(601L)),
                EmptyRunPlatScheduledStop(2L, GameTime.ofMinutes(605L), GameTime.ofMinutes(606L)),
                EmptyRunPlatScheduledStop(3L, GameTime.ofMinutes(610L), GameTime.ofMinutes(612L), reverses = true),
                EmptyRunPlatScheduledStop(2L, GameTime.ofMinutes(616L), GameTime.ofMinutes(617L)),
                EmptyRunPlatScheduledStop(1L, GameTime.ofMinutes(622L), GameTime.ofMinutes(623L), reverses = true),
            )
            val t1 = standingTrain(1L, single.network, bA0.traversal.edge, bA0.offset).copy(
                timetable = tt,
                timetablePeriod = 30L * 60L,
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
            )
            val t2 = standingTrain(2L, single.network, bC0.traversal.edge, bC0.offset, backward = true)
            val t3 = standingTrain(3L, single.network, bB0.traversal.edge, bB0.offset)
            val t4 = standingTrain(4L, single.network, bA1.traversal.edge, bA1.offset)
            val ws = makeSingleWorld(
                keepLeft = true,
                tc = true,
                trains = listOf(t1, t2, t3, t4),
                baseTrains = listOf(4L),
                exprTrains = listOf(2L),
            )
            val dm = ServiceDirectionsEngine.DirectionMemo()
            val singleEdges = longArrayOf(1L, 4L, 5L, 8L, 11L, 12L, 15L, 18L, 19L)
            for (cand in listOf(t1, t2, t3, t4)) {
                val opp = ServiceDirectionsEngine.opposingServiceTraversals(ws, cand, dm)
                val parts = ServiceDirectionsEngine.opposingParts(ws, cand, dm)
                val bparts = ServiceDirectionsEngine.berthOpposingParts(ws, cand, dm)
                val partKeys = parts.directions.indices.map { idx ->
                    val dep = parts.departures[idx]?.let { "${it.station}:${fmtTravSet(it.traversals)}" } ?: "none"
                    "${fmtTravSet(parts.directions[idx])}|$dep"
                }.sorted().joinToString(";")
                val bpartKeys = bparts.directions.indices.map { idx ->
                    val dep = bparts.departures[idx]?.let { "${it.station}:${fmtTravSet(it.traversals)}" } ?: "none"
                    "${fmtTravSet(bparts.directions[idx])}|$dep"
                }.sorted().joinToString(";")
                lines += "opp|wait|T${cand.id}|opp=${fmtTravSet(opp)}|def=${fmtTravSet(parts.defaultWays)}|parts=$partKeys|eq=${partKeys == bpartKeys}"

                for (e in singleEdges) {
                    for (dir in listOf(InterlockingDirection.FORWARD, InterlockingDirection.BACKWARD)) {
                        val tr = InterlockingTraversal(e, dir)
                        val hot = ServiceDirectionsEngine.hasOpposingTraffic(ws, setOf(tr), cand, dm)
                        lines += "hot|wait|T${cand.id}|${fmtTrav(tr)}=$hot"
                    }
                }
                val pos = cand.position
                if (pos != null) {
                    for (st in longArrayOf(1L, 2L, 3L)) {
                        val p = ServicePathEngine.path(ws.pathsWorld, pos, st, cand.length) ?: continue
                        val fct = ServiceDirectionsEngine.firstCallTraversals(p, st, parts)
                        lines += "fct|wait|T${cand.id}|to$st=${fmtTravSet(fct)}"
                    }
                }
                val synthPath = EmptyRunPlatPath(
                    traversals = listOf(
                        InterlockingTraversal(6L, InterlockingDirection.BACKWARD),
                        InterlockingTraversal(4L, InterlockingDirection.BACKWARD),
                        InterlockingTraversal(5L, InterlockingDirection.BACKWARD),
                    ),
                    end = 4_096L,
                    distance = 10_000L,
                )
                val toA = fmtTravSet(ServiceDirectionsEngine.firstCallTraversals(synthPath, 1L, parts))
                val toB = fmtTravSet(ServiceDirectionsEngine.firstCallTraversals(synthPath, 2L, parts))
                lines += "fctSynth|T${cand.id}|toA=$toA|toB=$toB"
            }
        }

        // 4. Ring line opposingServiceTraversals & RouteMemo / WorldAnswers / LRU
        run {
            val b0 = ring.network.berths(1L, 512L)[0]
            val b3 = ring.network.berths(4L, 512L)[0]
            val r1 = standingTrain(1L, ring.network, b0.traversal.edge, b0.offset, length = 512L)
            val r2 = standingTrain(2L, ring.network, b3.traversal.edge, b3.offset, length = 512L)
            val wr = makeRingWorld(trains = listOf(r1, r2), lineTrains = listOf(1L, 2L))
            val dm = ServiceDirectionsEngine.DirectionMemo()
            for (cand in listOf(r1, r2)) {
                lines += "opp|ring|T${cand.id}|${fmtTravSet(ServiceDirectionsEngine.opposingServiceTraversals(wr, cand, dm))}"
            }
            lines += "rm|emptyBefore=${wr.routeMemo.isEmpty}|keepsBefore=${wr.routeMemo.keepsServices}"
            val dispMemo = ServiceDirectionsEngine.DispatchMemoState(directions = dm)
            wr.routeMemo.keep(dm, ServiceDirectionsEngine.RouteMemo.Key.of(wr))
            wr.routeMemo.keep(dispMemo, ServiceDirectionsEngine.RouteMemo.ServiceKey.of(wr))
            lines += "rm|emptyAfter=${wr.routeMemo.isEmpty}|keepsAfter=${wr.routeMemo.keepsServices}"
            val qm = ServiceDirectionsEngine.questionMemo(wr)
            val qdm = ServiceDirectionsEngine.questionDispatchMemo(wr)
            lines += "rm|qmHas=${qm.paths.foundCount >= 0}|qdmHas=${qdm.directions.paths.foundCount >= 0}"
            val ansMemo = ServiceDirectionsEngine.DirectionMemo()
            lines += "wa|before=${ServiceDirectionsEngine.answersHold(wr, ansMemo)}"
            ServiceDirectionsEngine.settleAnswers(wr, ansMemo)
            lines += "wa|settled=${ServiceDirectionsEngine.answersHold(wr, ansMemo)}"
            ansMemo.holderChanges += 1
            lines += "wa|afterHolderChange=${ServiceDirectionsEngine.answersHold(wr, ansMemo)}"
            val store = ServiceDirectionsEngine.HolderStore<Any, Any>()
            ansMemo.exchangeHolders(store)
            lines += "wa|afterExchange=${ansMemo.holderChanges}|store=${store.changes}"
            for (k in 0 until 6) {
                ansMemo.release(r1.copy(movementRate = 100L + k))
            }
            val rates = (ansMemo.released[1L] ?: emptyList()).joinToString(",") { it.movementRate.toString() }
            lines += "lru|rates=[$rates]"
        }

        assertEquals(127, lines.size)
        assertEquals(
            "f0558a431f32aad2ed6122972b050dec2faa37c7254e2893648adf01bb0722b0",
            sha256(lines.joinToString("\n")),
        )
    }

    // endregion

    // region 4. Swift 6.4.4 Golden Sweep G3 — WorldAdvanceEngine (222 lines)

    @Test
    fun goldenSweepG3WorldAdvanceMatchesSwift644() {
        val lines = ArrayList<String>(240)
        val rng = SplitMix64(0x2216_0003uL)

        val extremeSeconds = longArrayOf(
            Long.MIN_VALUE, Long.MIN_VALUE + 1L, Long.MIN_VALUE + 60L,
            -86_401L, -86_400L, -86_399L, -61L, -60L, -59L, -1L,
            0L, 1L, 59L, 60L, 61L, 86_399L, 86_400L, 86_401L,
            Long.MAX_VALUE - 86_400L, Long.MAX_VALUE - 60L, Long.MAX_VALUE - 1L, Long.MAX_VALUE,
        )
        val extremeMinutes = longArrayOf(
            Long.MIN_VALUE, Long.MIN_VALUE / 60L - 1L, Long.MIN_VALUE / 60L, Long.MIN_VALUE / 60L + 1L,
            -1_440L, -1L, 0L, 1L, 1_440L,
            Long.MAX_VALUE / 60L - 1L, Long.MAX_VALUE / 60L, Long.MAX_VALUE / 60L + 1L, Long.MAX_VALUE,
        )

        // 1. 200 seeded time/dayWake/overflow math probes
        for (i in 0 until 200) {
            val s1 = if (i < extremeSeconds.size) extremeSeconds[i] else rng.nextLong(-10_000_000L, 10_000_000L)
            val m = if (i < extremeMinutes.size) extremeMinutes[i] else rng.nextLong(-1_000_000L, 1_000_000L)
            val s2 = if (i < extremeSeconds.size) extremeSeconds[(i * 7 + 3) % extremeSeconds.size] else rng.nextLong(-10_000_000L, 10_000_000L)
            val t1 = GameTime(s1)
            val t2 = GameTime(s2)
            val pm = WorldAdvanceEngine.timePlusMinutes(t1, m)?.seconds?.toString() ?: "nil"
            val mins = WorldAdvanceEngine.minutes(t1, t2)
            val sat = WorldAdvanceEngine.saturatingPlus(t1, m).seconds
            val dIdx = WorldAdvanceEngine.dayIndex(t1)
            val dw = WorldAdvanceEngine.dayWakeMinutes(t1)
            lines += "math|$i|pm=$pm|mins=$mins|sat=$sat|day=$dIdx|dw=$dw"
        }

        // 2. Clock control + x1 pendingTenths + overflow atomicity driven through WorldAdvanceEngine.advance
        val ops = MinimalAdvanceOps()
        val w = MinimalAdvanceWorld(clock = GameClock(now = GameTime(0L), speed = GameSpeed.X1))
        for (step in 1..15) {
            assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 3, ops))
            lines += "x1|$step|now=${w.clock.now.seconds}|pt=${w.clock.pendingTenths}|sp=${w.clock.speed.rawValue}"
        }
        w.clock = WorldAdvanceEngine.pause(w.clock)
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 100, ops))
        lines += "paused|now=${w.clock.now.seconds}|pt=${w.clock.pendingTenths}|sp=${w.clock.speed.rawValue}|run=${w.clock.runningSpeed.rawValue}"
        w.clock = WorldAdvanceEngine.resume(w.clock)
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 5, ops))
        lines += "resumed|now=${w.clock.now.seconds}|pt=${w.clock.pendingTenths}|sp=${w.clock.speed.rawValue}"
        w.clock = WorldAdvanceEngine.setSpeed(w.clock, GameSpeed.NORMAL)
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 2, ops))
        lines += "normal|now=${w.clock.now.seconds}|pt=${w.clock.pendingTenths}|sp=${w.clock.speed.rawValue}"
        w.clock = WorldAdvanceEngine.setSpeed(w.clock, GameSpeed.FAST)
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 1, ops))
        lines += "fast|now=${w.clock.now.seconds}|pt=${w.clock.pendingTenths}|sp=${w.clock.speed.rawValue}"

        val wo = MinimalAdvanceWorld(clock = GameClock(now = GameTime(Long.MAX_VALUE - 30L), speed = GameSpeed.NORMAL))
        val overflowOutcome = WorldAdvanceEngine.advance(wo, 1, ops)
        val threwOverflow = overflowOutcome == GameErrorOutcome.Refused(GameError.ClockOverflow)
        lines += "overflow|threw=$threwOverflow|now=${wo.clock.now.seconds}|pt=${wo.clock.pendingTenths}"

        // 3. Batch vs single-tick equivalence across midnight + reachedStations
        val base = MinimalAdvanceWorld(
            clock = GameClock(now = GameTime(29L * 86_400L + 86_100L), speed = GameSpeed.NORMAL),
            accountsMode = EconomyMode.MANAGEMENT,
            hasTownGrowth = true,
            reachedMap = mapOf(StationID(1L) to 1, StationID(2L) to 1),
        )
        val single = base.copy()
        repeat(20) { assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(single, 1, ops)) }
        val batch = base.copy()
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(batch, 20, ops))
        lines += "batchEq|eq=${single.clock == batch.clock && single.grownCount == batch.grownCount && single.settledMinutes == batch.settledMinutes}|now=${batch.clock.now.seconds}|tg=${batch.grownCount}"

        val wMid = base.copy(clock = GameClock(now = GameTime(30L * 86_400L), speed = GameSpeed.NORMAL))
        val rel = ops.passengerRelease(wMid)
        val rBefore = WorldAdvanceEngine.reachedStations(wMid, GameTime(30L * 86_400L), rel, GameTime(30L * 86_400L - 60L), MinimalPlanCache(), ops)
        val rAt = WorldAdvanceEngine.reachedStations(wMid, GameTime(30L * 86_400L), rel, GameTime(30L * 86_400L), MinimalPlanCache(), ops)
        val rMin = WorldAdvanceEngine.reachedStations(wMid, GameTime(Long.MIN_VALUE), rel, GameTime(Long.MIN_VALUE), MinimalPlanCache(), ops)
        fun fmtReached(m: Map<StationID, Int>): String =
            m.keys.sortedBy { it.rawValue }.joinToString(",") { "${it.rawValue}:${m.getValue(it)}" }
        lines += "reached|before=[${fmtReached(rBefore)}]|at=[${fmtReached(rAt)}]|min=[${fmtReached(rMin)}]"

        assertEquals(222, lines.size)
        assertEquals(
            "9f3a713856e838870b9fee277045941a68fe0560d0a6dcfbc0e65c72991c63d9",
            sha256(lines.joinToString("\n")),
        )
    }

    // endregion

    // region 5. Targeted unit tests for DepotTurnBackEngine (including Decision 2171 P2-1)

    @Test
    fun decision2171DeadlockCacheInvalidatesOnTrainsLinesOrNowAndAuditsParity() {
        val y1 = parseNetwork(NET_Y1)
        val line1 = DepotEngine.Line(
            EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L), runs = listOf(makeRun(0, 660L))),
            depots = listOf(3L),
        )
        val t1 = standingTrain(1L, y1.network, 1L, 2_048L)
        val w1 = DepotTurnBackEngine.World(
            DepotEngine.World(
                network = y1.network,
                stations = y1.stations,
                lines = listOf(line1),
                trains = listOf(t1),
                now = GameTime.ofMinutes(600L),
                isTrafficControlEnabled = true,
            ),
        )
        var searches = 0
        var activeDeadlock = setOf(1L)
        val ctx = buildDepotContext(y1, w1, deadlockIds = { activeDeadlock }, onDeadlockSearch = { searches += 1 })
        val audit = DepotTurnBackEngine.AnswerAudit()
        val memo = DepotTurnBackEngine.Memo().also { it.answerAudit = audit }

        // First call searches once; next 2 calls on identical snapshot reuse cache
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(w1, memo, ctx))
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(w1, memo, ctx))
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(w1, memo, ctx))
        assertEquals(1, searches)
        assertEquals(1, audit.deadlocksSearched)
        assertEquals(2, audit.deadlocksKept)

        // Changing clock.now invalidates cache
        val wNextSec = DepotTurnBackEngine.World(w1.base.copy(now = GameTime(w1.base.now.seconds + 1L)))
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(wNextSec, memo, ctx))
        assertEquals(2, searches)
        assertEquals(2, audit.deadlocksSearched)

        // Changing trains invalidates cache
        val wTrainMoved = DepotTurnBackEngine.World(wNextSec.base.copy(trains = listOf(t1.copy(movementRate = 512L))))
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(wTrainMoved, memo, ctx))
        assertEquals(3, searches)

        // Changing lines invalidates cache
        val line1Changed = line1.copy(service = line1.service.copy(runDays = listOf(0L)))
        val wLineChanged = DepotTurnBackEngine.World(wTrainMoved.base.copy(lines = listOf(line1Changed)))
        assertEquals(setOf(1L), DepotTurnBackEngine.deadlockedTrainsCached(wLineChanged, memo, ctx))
        assertEquals(4, searches)

        // Audit catches mismatch between cached value and independent uncached search
        activeDeadlock = emptySet()
        var auditFailed = false
        try {
            DepotTurnBackEngine.deadlockedTrainsCached(wLineChanged, memo, ctx)
        } catch (_: IllegalArgumentException) {
            auditFailed = true
        }
        assertTrue("AnswerAudit must reject stale/divergent cached deadlocks", auditFailed)
    }

    @Test
    fun mayStayAllowsOtherLineOnOneHeadshuntWhenSecondHeadshuntIsFree() {
        val y2 = parseNetwork(NET_Y2)
        val bIn0 = y2.network.berths(3L, 1_024L).first { it.traversal.edge == 6L && it.traversal.direction == InterlockingDirection.FORWARD }
        val bStop = y2.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
        val tInside = standingTrain(1L, y2.network, 6L, bIn0.offset)
        val tOther = standingTrain(2L, y2.network, bStop.traversal.edge, bStop.offset, backward = true)
        val lineL = DepotEngine.Line(EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L), trains = listOf(1L), runs = listOf(makeRun(0, 660L))), depots = listOf(3L))
        val lineM = DepotEngine.Line(EmptyRunPlatLine(id = 2L, stops = listOf(1L, 2L), trains = listOf(2L), runs = listOf(makeRun(0, 540L))), depots = listOf(3L))
        val wFree = DepotTurnBackEngine.World(
            DepotEngine.World(network = y2.network, stations = y2.stations, lines = listOf(lineL, lineM), trains = listOf(tInside, tOther)),
        )
        val yard = requireNotNull(DepotTurnBackEngine.depotYard(wFree, 3L, 1_024L, DepotTurnBackEngine.Memo()))
        // Headshunt 2 is empty, so another line's train MAY stay on headshunt 1
        assertTrue(DepotTurnBackEngine.mayStay(wFree, tOther, 1L, yard, 3L))
        // Once headshunt 2 is occupied, headshunt 1 is the only way out for tInside -> other line may NOT stay
        val bHs2 = y2.network.berths(3L, 1_024L).first { it.traversal.edge == 2L && it.traversal.direction == InterlockingDirection.FORWARD }
        val tBlocker = standingTrain(3L, y2.network, 2L, bHs2.offset)
        val wBusy = DepotTurnBackEngine.World(wFree.base.copy(trains = listOf(tInside, tOther, tBlocker)))
        assertFalse(DepotTurnBackEngine.mayStay(wBusy, tOther, 1L, yard, 3L))
    }

    // endregion

    // region 6. Targeted unit tests for ServiceDirectionsEngine

    @Test
    fun routeMemoDefensiveCopiesAndEvictionLimitsMatchSwift() {
        val single = parseNetwork(NET_SINGLE)
        val line = DepotEngine.Line(EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L, 3L)))
        val base = DepotEngine.World(network = single.network, stations = single.stations, lines = listOf(line))
        val sp = ServicePathEngine.World(base = base, geometry = single.geometry, speeds = single.speeds, keepLeft = true)
        val w1 = ServiceDirectionsEngine.World(pathsWorld = sp, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))

        // Value equality of RouteMemo is always true (not game state)
        val rmA = ServiceDirectionsEngine.RouteMemo()
        val rmB = ServiceDirectionsEngine.RouteMemo()
        val key = ServiceDirectionsEngine.RouteMemo.Key.of(w1)
        val dm = ServiceDirectionsEngine.DirectionMemo()
        val curveQ = ServiceDirectionsEngine.CurveQuery(1_000L, 10L, TrainPerformance.STANDARD, emptyList())
        dm.curves[curveQ] = "curve-1"
        rmA.keep(dm, key)
        assertEquals(rmA, rmB)
        assertFalse(rmA.isEmpty)
        assertTrue(rmB.isEmpty)
        assertEquals("curve-1", rmA.curve(curveQ)?.value)

        // Dispatch-time changes do not invalidate RouteMemo.Key (`withoutDispatchTimes`)
        val wDispatched = w1.copy(
            lines = listOf(
                w1.lines[0].copy(
                    lastDispatch = GameTime(600L),
                    opensPair = true,
                    deadheadDistance = 12_345L,
                    line = line.copy(service = line.service.copy(runDays = listOf(5L))),
                ),
            ),
            routeMemo = rmA,
        )
        assertEquals(key, ServiceDirectionsEngine.RouteMemo.Key.of(wDispatched))

        // Question memo receives a defensive copy: mutating it never mutates routeMemo
        val qm = ServiceDirectionsEngine.questionMemo(wDispatched)
        assertEquals("curve-1", qm.curves[curveQ])
        qm.curves.clear()
        assertEquals("curve-1", rmA.curve(curveQ)?.value)

        // 20,000-entry bound: <= 20,000 kept, 20,001 evicted
        val dmBig = ServiceDirectionsEngine.DirectionMemo()
        for (i in 0..ServiceDirectionsEngine.ROUTE_MEMO_LIMIT) {
            dmBig.curves[ServiceDirectionsEngine.CurveQuery(i.toLong(), 10L, TrainPerformance.STANDARD, emptyList())] = i
        }
        rmA.keep(dmBig, key)
        assertNull(rmA.curve(ServiceDirectionsEngine.CurveQuery(0L, 10L, TrainPerformance.STANDARD, emptyList())))

        // exchangeRoutes swaps routes & dueRuns while leaving holders & answers untouched
        val m1 = ServiceDirectionsEngine.DirectionMemo()
        val m2 = ServiceDirectionsEngine.DirectionMemo()
        m1.holderChanges = 7
        m2.holderChanges = 2
        m1.curves[curveQ] = "from-m1"
        m1.exchangeRoutes(m2)
        assertEquals(7, m1.holderChanges)
        assertEquals(2, m2.holderChanges)
        assertNull(m1.curves[curveQ])
        assertEquals("from-m1", m2.curves[curveQ])
    }

    @Test
    fun hasOpposingTrafficCatchesManualTrainWaysAndOwnLinePatterns() {
        val single = parseNetwork(NET_SINGLE)
        val bA0 = single.network.berths(1L, 1_024L).first { it.traversal.direction == InterlockingDirection.FORWARD }
        val bB0 = single.network.berths(2L, 1_024L).first { it.traversal.direction == InterlockingDirection.BACKWARD }
        val cand = standingTrain(1L, single.network, bA0.traversal.edge, bA0.offset)
        val manual = standingTrain(2L, single.network, bB0.traversal.edge, bB0.offset, backward = true)
        val line = DepotEngine.Line(
            EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L, 3L), trains = listOf(1L)),
            depots = listOf(4L),
        )
        val base = DepotEngine.World(
            network = single.network,
            stations = single.stations,
            lines = listOf(line),
            trains = listOf(cand, manual),
            isTrafficControlEnabled = true,
        )
        val sp = ServicePathEngine.World(base = base, geometry = single.geometry, speeds = single.speeds, keepLeft = true)
        val w = ServiceDirectionsEngine.World(pathsWorld = sp, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))
        val dm = ServiceDirectionsEngine.DirectionMemo()
        // Manual train has no service plan, but its body lies on bB0.traversal -> hasOpposingTraffic catches it
        assertTrue(ServiceDirectionsEngine.hasOpposingTraffic(w, setOf(bB0.traversal), cand, dm))
        // Candidate's own line (even with no second train placed!) protects its planned tracks under decision 1626
        assertTrue(ServiceDirectionsEngine.hasOpposingTraffic(w, setOf(InterlockingTraversal(8L, InterlockingDirection.FORWARD)), cand, dm))
        // Depot edge 1 has neither manual train nor planned service
        assertFalse(ServiceDirectionsEngine.hasOpposingTraffic(w, setOf(InterlockingTraversal(1L, InterlockingDirection.FORWARD)), cand, dm))
    }

    @Test
    fun lineDirectionPathFallsBackToPenalisingWrongWayWhenNoForbiddenPathExists() {
        val dbl = parseNetwork(NET_DOUBLE)
        val start = EmptyRunPlatPosition(InterlockingTraversal(20L, InterlockingDirection.BACKWARD), 0L)
        val train = standingTrain(1L, dbl.network, 20L, 0L, backward = true).copy(isDeadheading = true)
        val line = DepotEngine.Line(EmptyRunPlatLine(id = 1L, stops = listOf(1L, 2L, 3L), trains = listOf(1L)))
        val base = DepotEngine.World(
            network = dbl.network, stations = dbl.stations, lines = listOf(line), trains = listOf(train),
            isTrafficControlEnabled = false,
        )
        val spNoLeft = ServicePathEngine.World(base = base, geometry = dbl.geometry, speeds = dbl.speeds, keepLeft = false)
        val spKeepLeft = ServicePathEngine.World(base = base, geometry = dbl.geometry, speeds = dbl.speeds, keepLeft = true)
        val w = ServiceDirectionsEngine.World(pathsWorld = spKeepLeft, lines = listOf(ServiceDirectionsEngine.LineConfig(line)))

        val against = setOf(20L, 18L, 16L, 14L, 12L, 10L, 8L, 6L).mapTo(LinkedHashSet()) {
            InterlockingTraversal(it, InterlockingDirection.BACKWARD)
        }
        // Plain path without keep-left stays on the wrong-way north track all the way to station 1.
        val plain = ServicePathEngine.path(spNoLeft, start, 1L, train.length)!!
        assertTrue(InterlockingTraversal(16L, InterlockingDirection.BACKWARD) in plain.traversals)
        // Strict forbidden has no route because 18B is unavoidable before crossover 29.
        assertNull(ServicePathEngine.pathAvoiding(spKeepLeft, start, 1L, train.length, emptySet(), against))
        // Decision 2576 fallback takes 18B then crosses over at 29B onto the westbound south track.
        val rerouted = ServiceDirectionsEngine.lineDirectionPath(w, plain, start, 1L, train, against)!!
        assertTrue(InterlockingTraversal(18L, InterlockingDirection.BACKWARD) in rerouted.traversals)
        assertTrue(InterlockingTraversal(29L, InterlockingDirection.BACKWARD) in rerouted.traversals)
        assertTrue(InterlockingTraversal(7L, InterlockingDirection.BACKWARD) in rerouted.traversals)
        assertFalse(InterlockingTraversal(16L, InterlockingDirection.BACKWARD) in rerouted.traversals)
    }

    // endregion

    // region 7. Targeted unit tests for WorldAdvanceEngine

    private data class MinimalPlanCache(
        override val hasPlan: Boolean = false,
        override val key: String? = null,
        override val day: Long? = null,
    ) : WorldAdvanceEngine.PlanCacheView<String>

    private data class MinimalHeld(override val trainId: TrainID) : WorldAdvanceEngine.HeldDepartureRef

    private data class MinimalAdvanceWorld(
        var clock: GameClock = GameClock(now = GameTime(0L), speed = GameSpeed.NORMAL),
        var routingMode: PaxJourneyRoutingMode = PaxJourneyRoutingMode.DIRECT,
        var hasTownGrowth: Boolean = false,
        var accountsMode: EconomyMode = EconomyMode.FREE,
        var hasDemandEvents: Boolean = false,
        var hasTourism: Boolean = false,
        var hasAirports: Boolean = false,
        var hasAirRoutes: Boolean = false,
        var hasCoachStops: Boolean = false,
        var hasRoads: Boolean = false,
        var hasFreight: Boolean = false,
        var hasWaitingPassengers: Boolean = false,
        var hasClosingEdges: Boolean = false,
        var hasSpacingAllowances: Boolean = false,
        var demandDayOverride: Long? = null,
        var planCache: MinimalPlanCache = MinimalPlanCache(),
        var reachedMap: Map<StationID, Int> = emptyMap(),
        var grownCount: Int = 0,
        var settledMinutes: Int = 0,
        var roadGrowthCalls: Int = 0,
        var prunedAt: MutableList<GameTime> = ArrayList(),
        var trace: MutableList<String> = ArrayList(),
        var routeVersion: Int = 0,
        var routeMemoKept: Int = 0,
        var routeMemoReset: Int = 0,
        var serviceMemoKept: Int = 0,
    )

    private open class MinimalAdvanceOps : WorldAdvanceEngine.AdvanceOps<
        MinimalAdvanceWorld,
        MutableList<String>,
        Int,
        Int,
        String,
        MinimalPlanCache,
        Map<StationID, Int>,
        Int,
        Boolean,
        Int,
        MinimalHeld,
        Int,
        Boolean,
        > {
        override fun clock(world: MinimalAdvanceWorld): GameClock = world.clock
        override fun setClock(world: MinimalAdvanceWorld, clock: GameClock) { world.clock = clock }
        override fun copyWorld(world: MinimalAdvanceWorld): MinimalAdvanceWorld = world.copy(
            prunedAt = ArrayList(world.prunedAt),
            trace = ArrayList(world.trace),
        )
        override fun passengerRoutingMode(world: MinimalAdvanceWorld): PaxJourneyRoutingMode = world.routingMode
        override fun hasTownGrowth(world: MinimalAdvanceWorld): Boolean = world.hasTownGrowth
        override fun accountsMode(world: MinimalAdvanceWorld): EconomyMode = world.accountsMode
        override fun hasDemandEvents(world: MinimalAdvanceWorld): Boolean = world.hasDemandEvents
        override fun hasTourism(world: MinimalAdvanceWorld): Boolean = world.hasTourism
        override fun hasAirports(world: MinimalAdvanceWorld): Boolean = world.hasAirports
        override fun hasAirRoutes(world: MinimalAdvanceWorld): Boolean = world.hasAirRoutes
        override fun hasCoachStops(world: MinimalAdvanceWorld): Boolean = world.hasCoachStops
        override fun hasRoads(world: MinimalAdvanceWorld): Boolean = world.hasRoads
        override fun hasFreight(world: MinimalAdvanceWorld): Boolean = world.hasFreight
        override fun hasWaitingPassengers(world: MinimalAdvanceWorld): Boolean = world.hasWaitingPassengers
        override fun hasClosingEdges(world: MinimalAdvanceWorld): Boolean = world.hasClosingEdges
        override fun hasSpacingAllowances(world: MinimalAdvanceWorld): Boolean = world.hasSpacingAllowances
        override fun clearSpacingAllowances(world: MinimalAdvanceWorld) { world.hasSpacingAllowances = false }
        override fun demandDay(world: MinimalAdvanceWorld): Long? = world.demandDayOverride
        override fun misbuildRefundWindowSeconds(world: MinimalAdvanceWorld): Long = 60L

        override fun newDispatchMemo() = WorldAdvanceEngine.DispatchMemo(mutableListOf<String>())
        override fun routeKey(world: MinimalAdvanceWorld): Int = world.routeVersion
        override fun serviceKey(world: MinimalAdvanceWorld): Int = world.routeVersion
        override fun lendRouteMemo(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>, key: Int) {}
        override fun lendServiceMemo(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>, key: Int) {}
        override fun keepRouteMemo(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>, key: Int) { world.routeMemoKept += 1 }
        override fun resetRouteMemo(world: MinimalAdvanceWorld) { world.routeMemoReset += 1 }
        override fun keepServiceMemo(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>, key: Int) { world.serviceMemoKept += 1 }

        override fun passengerPlan(world: MinimalAdvanceWorld): MinimalPlanCache = world.planCache
        override fun emptyPassengerPlan(): MinimalPlanCache = MinimalPlanCache()
        override fun setPassengerPlan(world: MinimalAdvanceWorld, plan: MinimalPlanCache) { world.planCache = plan }
        override fun passengerPlanKey(world: MinimalAdvanceWorld): String = "day-${WorldAdvanceEngine.dayIndex(world.clock.now)}"
        override fun passengerRelease(world: MinimalAdvanceWorld): Map<StationID, Int>? =
            if (world.reachedMap.isEmpty()) null else world.reachedMap
        override fun reachedStationsOf(release: Map<StationID, Int>): Map<StationID, Int> = release
        override fun keepRemainders(world: MinimalAdvanceWorld, release: Map<StationID, Int>) { world.trace += "keepRemainders" }
        override fun serviceLevels(world: MinimalAdvanceWorld, at: GameTime): Int = 0
        override fun nextLineChangeAfter(world: MinimalAdvanceWorld, after: GameTime): GameTime? = null
        override fun closeTrackTrainsHaveLeft(world: MinimalAdvanceWorld): Boolean = false
        override fun extendAuthorities(world: MinimalAdvanceWorld, memo: MutableList<String>): Boolean = false
        override fun growRoads(world: MinimalAdvanceWorld) { world.roadGrowthCalls += 1; world.trace += "growRoads" }
        override fun growTowns(world: MinimalAdvanceWorld, reached: Map<StationID, Int>) { world.grownCount = reached.size; world.trace += "growTowns:${reached.size}" }
        override fun startDemandEventDay(world: MinimalAdvanceWorld, day: Long) { world.trace += "demandEvent:$day" }
        override fun closeTourismDay(world: MinimalAdvanceWorld, day: Long) { world.trace += "tourism:$day" }
        override fun closeAirportDay(world: MinimalAdvanceWorld, day: Long, at: GameTime) { world.trace += "airport:$day" }
        override fun closeCoachDay(world: MinimalAdvanceWorld, day: Long) { world.trace += "coach:$day" }
        override fun closeVenueDay(world: MinimalAdvanceWorld, day: Long) { world.trace += "venue:$day" }
        override fun tickFreight(world: MinimalAdvanceWorld, at: GameTime) { world.trace += "freight@${at.seconds}" }
        override fun settleAccounts(world: MinimalAdvanceWorld, at: GameTime, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>) { world.settledMinutes += 1; world.trace += "accounts@${at.seconds}" }
        override fun sendWaitingPassengersHome(world: MinimalAdvanceWorld, at: GameTime) { world.trace += "home@${at.seconds}" }
        override fun sendImpatientPassengersAway(world: MinimalAdvanceWorld, at: GameTime) { world.trace += "impatient@${at.seconds}" }
        override fun releasePassengers(world: MinimalAdvanceWorld, at: GameTime, release: Map<StationID, Int>): Map<StationID, Int> { world.trace += "release@${at.seconds}"; return release }
        override fun dispatchTrains(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): Boolean = false
        override fun clearStepTraffic(memo: MutableList<String>) {}
        override fun setStepTraffic(memo: MutableList<String>, traffic: Boolean) {}
        override fun trafficPlan(world: MinimalAdvanceWorld, memo: MutableList<String>): Boolean = false
        override fun memoTrafficKey(memo: MutableList<String>): Int? = 0
        override fun trafficPlanKey(world: MinimalAdvanceWorld): Int = 0
        override fun trafficHasWaits(traffic: Boolean): Boolean = traffic
        override fun recordTrafficVisits(world: MinimalAdvanceWorld, traffic: Boolean, before: List<Int>?) {}
        override fun snapshotTrains(world: MinimalAdvanceWorld): List<Int> = emptyList()
        override fun runServices(world: MinimalAdvanceWorld, at: GameTime, unroutable: MutableSet<TrainID>, held: MutableList<MinimalHeld>, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>) =
            WorldAdvanceEngine.RunServicesResult(changed = false, turningAside = false)
        override fun resolveDeadlock(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? = null
        override fun changeBerth(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? = null
        override fun makeWayForDepot(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? = null
        override fun settingOffToCross(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? = null
        override fun solveRuns(world: MinimalAdvanceWorld) {}
        override fun assessSpacing(world: MinimalAdvanceWorld, start: GameTime, memo: MutableList<String>) {}
        override fun nextServiceEvent(world: MinimalAdvanceWorld, after: GameTime, memo: MutableList<String>): GameTime? = null
        override fun secondsUntilARouteEnds(world: MinimalAdvanceWorld, start: GameTime, within: Long, memo: MutableList<String>): Long? = null
        override fun hasFollowingTrain(world: MinimalAdvanceWorld, memo: MutableList<String>): Boolean = false
        override fun secondsUntilARouteFrees(world: MinimalAdvanceWorld, held: List<MinimalHeld>, start: GameTime, within: Long, moves: MutableMap<Long, Boolean>, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): Long? = null
        override fun secondsUntilTrafficChanges(world: MinimalAdvanceWorld, traffic: Boolean, start: GameTime, within: Long, memo: MutableList<String>): Long? = null
        override fun applyMove(world: MinimalAdvanceWorld, move: Boolean): Boolean = move
        override fun moveTrains(world: MinimalAdvanceWorld, start: GameTime, span: Long, memo: MutableList<String>): Boolean = false
        override fun dropRunsHeldUp(world: MinimalAdvanceWorld, endingAt: GameTime, memo: MutableList<String>): Boolean = false
        override fun recordArrivals(world: MinimalAdvanceWorld): Boolean = false
        override fun wholeMinutesUntilNextServiceEvent(world: MinimalAdvanceWorld, passengersWaiting: Boolean): Long? = null
        override fun minutesUntilNextDispatch(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): Long? = null
        override fun minutesUntilLineWaitsChange(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): Long? = null
        override fun pruneMisbuildRefunds(world: MinimalAdvanceWorld, at: GameTime, windowSeconds: Long) { world.prunedAt += at }
    }

    @Test
    fun advanceExecutesMidnightOrderRoadGrowthDay30AndIdleShortcutCorrectly() {
        val ops = MinimalAdvanceOps()
        // Start at 23:59 on day 29 -> advance 5 ticks (5 minutes): crosses midnight into day 30!
        val w = MinimalAdvanceWorld(
            clock = GameClock(now = GameTime(29L * 86_400L + 86_340L), speed = GameSpeed.NORMAL),
            accountsMode = EconomyMode.MANAGEMENT,
            hasTownGrowth = true,
            hasRoads = true,
            hasDemandEvents = true,
            hasTourism = true,
            hasAirports = true,
            hasCoachStops = true,
            reachedMap = mapOf(StationID(1L) to 2),
        )
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 5, ops))
        assertEquals(GameTime(30L * 86_400L + 240L), w.clock.now)
        assertEquals(1, w.roadGrowthCalls)
        assertEquals(1, w.routeMemoKept)
        assertEquals(1, w.serviceMemoKept)
        assertEquals(listOf(GameTime(30L * 86_400L + 240L)), w.prunedAt)

        // Verify exact midnight phase ordering: growRoads -> growTowns -> demandEvent -> tourism -> airport -> coach -> venue -> keepRemainders -> freight -> accounts
        val midIdx = w.trace.indexOf("growRoads")
        assertTrue(midIdx >= 0)
        assertEquals(
            listOf(
                "growRoads",
                "growTowns:1",
                "demandEvent:30",
                "tourism:29",
                "airport:29",
                "coach:29",
                "venue:29",
                "keepRemainders",
                "freight@2592000",
                "accounts@2592000",
            ),
            w.trace.subList(midIdx, midIdx + 10),
        )
    }

    @Test
    fun advancePrunesRefundsEvenWhenPausedAndResetsRouteMemoOnTrackClosure() {
        val ops = object : MinimalAdvanceOps() {
            override fun closeTrackTrainsHaveLeft(world: MinimalAdvanceWorld): Boolean {
                if (!world.hasClosingEdges) return false
                world.hasClosingEdges = false
                world.routeVersion += 1
                world.trace += "closedTrack@${world.clock.now.seconds}"
                return true
            }
        }
        // Paused 0-second advance still prunes misbuild refunds, does NOT call closeTrackTrainsHaveLeft
        val paused = MinimalAdvanceWorld(
            clock = GameClock(now = GameTime(120L), speed = GameSpeed.PAUSED),
            hasClosingEdges = true,
        )
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(paused, 5, ops))
        assertEquals(listOf(GameTime(120L)), paused.prunedAt)
        assertTrue(paused.hasClosingEdges)
        assertEquals(0, paused.routeMemoKept)
        assertEquals(0, paused.routeMemoReset)

        // Active advance closes track at top of loop, changes routeKey -> resets routeMemo at end
        val active = MinimalAdvanceWorld(
            clock = GameClock(now = GameTime(120L), speed = GameSpeed.NORMAL),
            hasClosingEdges = true,
        )
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(active, 1, ops))
        assertFalse(active.hasClosingEdges)
        assertEquals(1, active.routeMemoReset)
        assertEquals(0, active.routeMemoKept)
        assertEquals(0, active.serviceMemoKept)
    }

    @Test
    fun advancePhase1bShortCircuitsAndTurningAsideForcesOneSecondSpan() {
        val phase1bCalls = ArrayList<String>()
        val movedSpans = ArrayList<Long>()
        val ops = object : MinimalAdvanceOps() {
            override fun runServices(
                world: MinimalAdvanceWorld,
                at: GameTime,
                unroutable: MutableSet<TrainID>,
                held: MutableList<MinimalHeld>,
                memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>,
            ): WorldAdvanceEngine.RunServicesResult {
                held += MinimalHeld(TrainID(7L))
                held += MinimalHeld(TrainID(9L))
                return WorldAdvanceEngine.RunServicesResult(changed = false, turningAside = at.seconds == 0L)
            }

            override fun resolveDeadlock(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? {
                phase1bCalls += "deadlock"
                return null
            }

            override fun changeBerth(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? {
                phase1bCalls += "berth"
                return TrainID(7L)
            }

            override fun makeWayForDepot(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? {
                phase1bCalls += "makeWay"
                return null
            }

            override fun settingOffToCross(world: MinimalAdvanceWorld, memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>): TrainID? {
                phase1bCalls += "cross"
                return null
            }

            override fun secondsUntilARouteFrees(
                world: MinimalAdvanceWorld,
                held: List<MinimalHeld>,
                start: GameTime,
                within: Long,
                moves: MutableMap<Long, Boolean>,
                memo: WorldAdvanceEngine.DispatchMemo<MutableList<String>>,
            ): Long? {
                // Train 7 must have been removed from held when changeBerth resolved it!
                if (start.seconds == 0L) {
                    assertEquals(listOf(TrainID(9L)), held.map { it.trainId })
                }
                return null
            }

            override fun moveTrains(world: MinimalAdvanceWorld, start: GameTime, span: Long, memo: MutableList<String>): Boolean {
                movedSpans += span
                return false
            }
        }
        val w = MinimalAdvanceWorld(clock = GameClock(now = GameTime(0L), speed = GameSpeed.NORMAL))
        assertEquals(GameErrorOutcome.Done(Unit), WorldAdvanceEngine.advance(w, 1, ops))
        // Short-circuited after changeBerth -> makeWayForDepot and settingOffToCross never ran
        assertEquals(listOf("deadlock", "berth"), phase1bCalls)
        // First step forced span=1 due to turningAside, second step took remaining 59 seconds
        assertEquals(listOf(1L, 59L), movedSpans)
        assertEquals(GameTime(60L), w.clock.now)
    }

    @Test
    fun reachedStationsReusesNetworkPlanCacheAtDayMinusOneSecond() {
        var sawReusedPlan = false
        val ops = object : MinimalAdvanceOps() {
            override fun passengerRelease(world: MinimalAdvanceWorld): Map<StationID, Int>? {
                if (world.clock.now.seconds == 86_399L && world.planCache.hasPlan && world.planCache.key == "day-0") {
                    sawReusedPlan = true
                    return mapOf(StationID(10L) to 3)
                }
                return mapOf(StationID(10L) to 1)
            }
        }
        val w = MinimalAdvanceWorld(
            clock = GameClock(now = GameTime(86_400L), speed = GameSpeed.NORMAL),
            routingMode = PaxJourneyRoutingMode.NETWORK,
            hasTownGrowth = true,
            accountsMode = EconomyMode.MANAGEMENT,
            planCache = MinimalPlanCache(hasPlan = true, key = "day-1", day = 1L),
        )
        val ended = MinimalPlanCache(hasPlan = true, key = "day-0", day = 0L)
        val reached = WorldAdvanceEngine.reachedStations(
            world = w,
            endingDayAt = GameTime(86_400L),
            release = mapOf(StationID(10L) to 99),
            workedOutAt = GameTime(86_400L),
            ended = ended,
            ops = ops,
        )
        assertTrue(sawReusedPlan)
        assertEquals(mapOf(StationID(10L) to 3), reached)
        // Original world's clock and planCache remain untouched
        assertEquals(GameTime(86_400L), w.clock.now)
        assertEquals("day-1", w.planCache.key)
    }

    // endregion
}
