package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2152: 1:1 Android Kotlin unit tests, Swift 6.4.4 golden parity
 * digests, SaveFixtures JSON checks and source-file locks for:
 *
 * 1. `Sources/GameCore/Railway/FairSingleTrack.swift` ([FairSingleTrackEngine])
 * 2. `Sources/GameCore/Railway/HeadwayOvertake.swift` ([HeadwayOvertakeEngine])
 * 3. `Sources/GameCore/Railway/HeldDeparture.swift` ([HeldDepartureEngine])
 * 4. `Sources/GameCore/Railway/FollowingToAnotherBerth.swift` ([FollowingToAnotherBerthEngine])
 * 5. `Sources/GameCore/Railway/FullSingleEnd.swift` ([FullSingleEndEngine])
 * 6. `Sources/GameCore/Railway/SpacingRing.swift` ([SpacingRingEngine])
 */
class SingleTrackHeadwayBerthTest {
    private class Lcg(private var state: ULong) {
        fun nextRaw(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun nextRange(bound: Long): Long = ((nextRaw() shr 33) % bound.toULong()).toLong()

        fun nextInt(bound: Int): Int = nextRange(bound.toLong()).toInt()

        fun nextBool(num: Int = 1, den: Int = 2): Boolean = nextInt(den) < num
    }

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun sha256Lines(lines: List<String>): String =
        sha256Hex(lines.joinToString("\n") + "\n")

    private fun swiftSource(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$name").readText()

    // region Source-file locks, constants and plain-integer guards

    @Test
    fun swiftSourceLocksMatchPortedFiles() {
        val expected = mapOf(
            "FairSingleTrack.swift" to "4f34270b8e43a53d8796c840285bfbf91aeaa2e5acf4e70b2c854fb0d308768b",
            "HeadwayOvertake.swift" to "d5606a0f84c548b2b46e219d1eb611ffdd3b1de19ce8c69d77d721a21c2b453a",
            "HeldDeparture.swift" to "5323cbd33666a3e7beff9127a9923f717a13bd4188e4087876b9d3eb2c665f59",
            "FollowingToAnotherBerth.swift" to "b8639fb8ffd79579fcf94b03697a1271c678b6868b167a0cdf4bbde72575ed68",
            "FullSingleEnd.swift" to "fa6689a84ae9cfc9d159aa11b803a3c02a2f6635e6b4fdc2544e82b2259c7d7e",
            "SpacingRing.swift" to "9549503d02d27fc9a3e1ee59be2e39cf83d57c7d776dda96ab7c6168c3a380a3",
        )
        for ((file, digest) in expected) {
            val stripped = swiftSource(file).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("Swift source lock changed for $file", digest, sha256Hex(stripped))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun int64Const(file: String, name: String): Long =
            Regex("""static let $name: Int64 = ([\d_]+)""")
                .find(swiftSource(file))!!
                .groupValues[1]
                .replace("_", "")
                .toLong()

        assertEquals(int64Const("FairSingleTrack.swift", "turnOwedToHeldAfter"), FairSingleTrackEngine.TURN_OWED_TO_HELD_AFTER)
        assertEquals(int64Const("ScheduledTraffic.swift", "timetabledOvertakeHold"), HeadwayOvertakeEngine.TIMETABLED_OVERTAKE_HOLD)
        assertTrue(swiftSource("HeadwayOvertake.swift").contains("25 * 64_000"))
        assertEquals(1_600_000L, HeadwayOvertakeEngine.OVERTAKE_LOOKAHEAD)
        assertEquals(30L, HeadwayOvertakeEngine.OVERTAKE_CLEARANCE)
        assertEquals(int64Const("HeldDeparture.swift", "strandedAfter"), HeldDepartureEngine.STRANDED_AFTER)
        assertEquals(int64Const("ApproachLocking.swift", "approachReach"), FollowingToAnotherBerthEngine.APPROACH_REACH)
        assertEquals(int64Const("RouteNeeds.swift", "detourAllowance"), FollowingToAnotherBerthEngine.DETOUR_ALLOWANCE)
        assertEquals(1_792_000L, FullSingleEndEngine.SET_OFF_REACH)
        assertTrue(swiftSource("DispatchTier.swift").contains("static let singleHopTrack: Int64 = 1_000 * WorldCoordinate.unitsPerMetre"))
        assertEquals(64_000L, FullSingleEndEngine.SINGLE_HOP_TRACK)
    }

    @Test
    fun enginesAreWholeNumbersAndPlainKotlin() {
        val files = listOf(
            "FairSingleTrackEngine.kt",
            "HeadwayOvertakeEngine.kt",
            "HeldDepartureEngine.kt",
            "FollowingToAnotherBerthEngine.kt",
            "FullSingleEndEngine.kt",
            "SpacingRingEngine.kt",
        )
        for (file in files) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("(?s)/\\*.*?\\*/"), " ")
                .replace(Regex("//.*"), " ")
            val floats = Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList()
            assertEquals("$file must not use floating point", emptyList<String>(), floats)
            val imports = Regex("""\nimport (\S+)""").findAll(code).map { it.groupValues[1] }.toList()
            assertEquals("$file must not import external packages", emptyList<String>(), imports)
        }
    }

    // endregion

    // region 1. FairSingleTrackEngine

    @Test
    fun fairSingleTrackRulesAndBoundaries() {
        val singleFwd = BlockSectionsStretch(InterlockingTraversal(100L, InterlockingDirection.FORWARD), 0L, 1_000L)
        val singleRev = BlockSectionsStretch(InterlockingTraversal(100L, InterlockingDirection.BACKWARD), 0L, 1_000L)
        val platEdge = BlockSectionsStretch(InterlockingTraversal(20L, InterlockingDirection.FORWARD), 0L, 1_000L)

        // Train 1 (westbound, due at 120, held by moving train 3) vs Train 2 (eastbound, due at 180, granted).
        val t1 = FairSingleTrain(
            id = 1L, isPlaced = true, execution = FairSingleExecution.WaitingAtStop(0, 0L),
            closingTime = GameTime(111L), // due = 120
            timetable = listOf(FairSingleStop(1L), FairSingleStop(2L)),
        )
        val t2 = FairSingleTrain(
            id = 2L, isPlaced = true, execution = FairSingleExecution.WaitingAtStop(0, 0L),
            closingTime = GameTime(171L), // due = 180
            timetable = listOf(FairSingleStop(2L), FairSingleStop(1L)),
        )
        val t3 = FairSingleTrain(
            id = 3L, isPlaced = true, execution = FairSingleExecution.TravellingToStop(1, 0L),
            hasReservation = true,
            timetable = listOf(FairSingleStop(1L), FairSingleStop(2L)),
        )
        val req1 = t1.copy(execution = FairSingleExecution.TravellingToStop(1, 0L))
        val req2 = t2.copy(execution = FairSingleExecution.TravellingToStop(1, 0L))

        val ops = object : FairSingleOps {
            override fun departureRequest(train: FairSingleTrain) = when (train.id) {
                1L -> req1
                2L -> req2
                else -> null
            }

            override fun takingDeparture(request: FairSingleTrain) = when (request.id) {
                1L -> FairSingleReserving.Held(3L)
                2L -> FairSingleReserving.Granted(req2)
                else -> FairSingleReserving.Held(99L)
            }

            override fun routeStretches(train: FairSingleTrain) = when (train.id) {
                1L -> FairSingleRouteStretches(listOf(singleFwd, platEdge), moves = true)
                2L -> FairSingleRouteStretches(listOf(singleRev, platEdge), moves = true)
                3L -> FairSingleRouteStretches(listOf(singleFwd), moves = true)
                else -> FairSingleRouteStretches(emptyList(), moves = false)
            }

            override fun authorityLeft(train: FairSingleTrain): Long? = if (train.id == 3L) 500L else null

            override fun hasHolder(request: FairSingleTrain, except: Long): Boolean = request.id == 1L

            override fun isBlockedByAny(request: FairSingleTrain, except: Long, among: Set<Long>): Boolean = 3L in among
        }

        // At now=179 (waited 59s < 60s): held train 1 is not yet owed a turn (decision 784).
        val w59 = FairSingleWorld(true, true, GameTime(179L), listOf(t1, t2, t3), mapOf(2L to setOf(20L)))
        assertNull(FairSingleTrackEngine.trainGoingFirst(w59, 2L, ops))
        assertNull(FairSingleTrackEngine.trainGoingFirstToPlatform(w59, 2L, ops))

        // At now=180 (waited exactly 60s): train 2 gives turn to train 1 for opposite single track (platform == null).
        val w60 = w59.copy(now = GameTime(180L))
        assertEquals(1L, FairSingleTrackEngine.trainGoingFirst(w60, 2L, ops))
        assertNull(FairSingleTrackEngine.trainGoingFirstToPlatform(w60, 2L, ops))

        // If train 3 has authorityLeft == 0, train 3 is NOT on its way -> train 1 is blocked by stuck train 3 -> no turn owed.
        val stuckOps = object : FairSingleOps by ops {
            override fun authorityLeft(train: FairSingleTrain): Long? = if (train.id == 3L) 0L else null
        }
        assertFalse(FairSingleTrackEngine.isOnItsWay(t3, stuckOps))
        assertNull(FairSingleTrackEngine.trainGoingFirst(w60, 2L, stuckOps))

        // Contested platform without opposite-direction track (PB-1, decision 738): realistic on vs off.
        val platOnlyOps = object : FairSingleOps by ops {
            override fun routeStretches(train: FairSingleTrain) = FairSingleRouteStretches(listOf(platEdge), moves = true)
            override fun takingDeparture(request: FairSingleTrain) = FairSingleReserving.Granted(request)
        }
        val t2SameDest = t2.copy(timetable = listOf(FairSingleStop(1L), FairSingleStop(2L)))
        val req2SameDest = t2SameDest.copy(execution = FairSingleExecution.TravellingToStop(1, 0L))
        val platOnlyOps2 = object : FairSingleOps by platOnlyOps {
            override fun departureRequest(train: FairSingleTrain) = when (train.id) {
                1L -> req1
                2L -> req2SameDest
                else -> null
            }
        }
        val wPlatOn = FairSingleWorld(true, realisticOperation = true, GameTime(180L), listOf(t1, t2SameDest), mapOf(2L to setOf(20L)))
        assertEquals(FairSinglePlatformTurn(1L, 2L), FairSingleTrackEngine.trainGoingFirstToPlatform(wPlatOn, 2L, platOnlyOps2))
        val wPlatOff = wPlatOn.copy(realisticOperation = false)
        assertNull(FairSingleTrackEngine.trainGoingFirst(wPlatOff, 2L, platOnlyOps2))

        // Saturating departureDue near Long.MAX_VALUE.
        val satTrain = t1.copy(closingTime = GameTime(Long.MAX_VALUE - 3L))
        assertEquals(GameTime(Long.MAX_VALUE), FairSingleTrackEngine.departureDue(satTrain))
    }

    @Test
    fun fairSingleTrackMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_01uL)
        val lines = ArrayList<String>()
        lines += "TURN_OWED_TO_HELD_AFTER=${FairSingleTrackEngine.TURN_OWED_TO_HELD_AFTER}"

        val stationPlatforms = mapOf(
            1L to setOf(10L, 11L),
            2L to setOf(20L, 21L),
        )

        for (w in 0 until 200) {
            val tc = rng.nextBool(9, 10)
            val realistic = rng.nextBool(2, 3)
            val nowSec = when (w) {
                0 -> Long.MAX_VALUE - 2L
                1 -> 1_000L
                else -> 200L + rng.nextRange(200L)
            }
            val count = 3 + rng.nextInt(4)
            val trains = ArrayList<FairSingleTrain>(count)
            val reqMap = HashMap<Long, FairSingleTrain>()
            val takeMap = HashMap<Long, FairSingleReserving>()
            val stretchesMap = HashMap<Long, FairSingleRouteStretches>()
            val authMap = HashMap<Long, Long?>()
            val hasHolderMap = HashMap<Long, Boolean>()
            val blockersMap = HashMap<Long, Set<Long>>()

            for (i in 0 until count) {
                val tid = 1L + i
                val placed = rng.nextBool(9, 10)
                val phase = rng.nextInt(5)
                val exec: FairSingleExecution? = when (phase) {
                    0, 1, 2 -> FairSingleExecution.WaitingAtStop(0, 0L)
                    3 -> FairSingleExecution.TravellingToStop(1, 0L)
                    else -> null
                }
                val closing: GameTime? = if (w == 0 && i == 0) {
                    GameTime(Long.MAX_VALUE - 5L)
                } else if (!rng.nextBool(9, 10)) {
                    null
                } else {
                    when (rng.nextInt(7)) {
                        0 -> GameTime(maxOf(0L, nowSec - 9L - 60L))
                        1 -> GameTime(maxOf(0L, nowSec - 9L - 59L))
                        2 -> GameTime(maxOf(0L, nowSec - 9L - 61L))
                        3 -> GameTime(maxOf(0L, nowSec - 9L - 90L))
                        4 -> GameTime(maxOf(0L, nowSec - 9L))
                        5 -> GameTime(maxOf(0L, nowSec - 9L + 5L))
                        else -> GameTime(maxOf(0L, nowSec - 9L - rng.nextRange(120L)))
                    }
                }
                val destStation = 1L + rng.nextInt(2)
                val tt = listOf(FairSingleStop(1L), FairSingleStop(destStation))
                val hasRes = rng.nextBool(2, 3)
                val t = FairSingleTrain(
                    id = tid,
                    isPlaced = placed,
                    execution = exec,
                    closingTime = closing,
                    timetable = tt,
                    hasReservation = hasRes,
                )
                trains += t

                val authKind = rng.nextInt(3)
                authMap[tid] = when (authKind) {
                    0 -> null
                    1 -> 0L
                    else -> 1_000L
                }

                val hasReq = rng.nextBool(9, 10)
                val moves = rng.nextBool(9, 10)
                val dir = if (rng.nextBool(1, 2)) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD
                val reqStretches = ArrayList<BlockSectionsStretch>()
                if (rng.nextBool(2, 5)) {
                    reqStretches += BlockSectionsStretch(InterlockingTraversal(100L, dir), 0L, 1_000L)
                }
                val platEdge = if (rng.nextBool(4, 5)) destStation * 10L + rng.nextInt(2) else 200L
                reqStretches += BlockSectionsStretch(InterlockingTraversal(platEdge, dir), 0L, 1_000L)
                stretchesMap[tid] = FairSingleRouteStretches(reqStretches, moves)

                if (hasReq) {
                    val req = t.copy(execution = FairSingleExecution.TravellingToStop(1, 0L))
                    reqMap[tid] = req
                    takeMap[tid] = if (rng.nextBool(3, 5)) {
                        FairSingleReserving.Granted(req)
                    } else {
                        FairSingleReserving.Held(1L + rng.nextInt(count))
                    }
                }
                hasHolderMap[tid] = rng.nextBool(4, 5)
                val blk = HashSet<Long>()
                for (j in 0 until count) {
                    if (rng.nextBool(1, 6)) blk += 1L + j
                }
                blockersMap[tid] = blk
            }

            val world = FairSingleWorld(
                isTrafficControlEnabled = tc,
                realisticOperation = realistic,
                now = GameTime(nowSec),
                trains = trains,
                stationPlatforms = stationPlatforms,
            )
            val ops = object : FairSingleOps {
                override fun departureRequest(train: FairSingleTrain) = reqMap[train.id]
                override fun takingDeparture(request: FairSingleTrain) = takeMap[request.id] ?: FairSingleReserving.Held(999L)
                override fun routeStretches(train: FairSingleTrain) = stretchesMap[train.id] ?: FairSingleRouteStretches(emptyList(), false)
                override fun authorityLeft(train: FairSingleTrain) = authMap[train.id]
                override fun hasHolder(request: FairSingleTrain, except: Long) = hasHolderMap[request.id] == true
                override fun isBlockedByAny(request: FairSingleTrain, except: Long, among: Set<Long>): Boolean =
                    blockersMap[request.id].orEmpty().any { it != except && it in among }
            }

            val parts = trains.map { t ->
                val f1 = FairSingleTrackEngine.trainGoingFirst(world, t.id, ops)?.toString() ?: "-"
                val f2 = FairSingleTrackEngine.trainGoingFirstToPlatform(world, t.id, ops)?.let { "${it.train}@${it.station}" } ?: "-"
                val ow = if (FairSingleTrackEngine.isOnItsWay(t, ops)) "1" else "0"
                val bp = FairSingleTrackEngine.boundPlatform(world, t, stretchesMap[t.id]?.stretches.orEmpty())
                    ?.let { "${it.station}:${it.edge}" } ?: "-"
                "${t.id}:$f1/$f2/$ow/$bp"
            }
            lines += "W$w:${parts.joinToString(",")}"
        }

        assertEquals(201, lines.size)
        assertEquals("W0:1:-/-/0/2:20,2:-/-/0/-,3:-/-/0/-,4:-/-/0/-", lines[1])
        assertEquals("44d994d3d3f7ee247e68f586af5097b96952e2eeb4a07334afb9259ebf88bbfd", sha256Lines(lines))
    }

    // endregion

    // region 2. HeadwayOvertakeEngine

    @Test
    fun headwayOvertakeTrafficVisitJsonAndSaveFixtures() {
        val v1 = HeadwayOvTrafficVisit(station = 2L, stop = 1, cycle = 0L, arrival = GameTime(361L), departure = null)
        val v2 = HeadwayOvTrafficVisit(station = 3L, stop = 2, cycle = 4L, arrival = GameTime(700L), departure = GameTime(745L))
        assertEquals("""{"arrival":361,"cycle":0,"station":2,"stop":1}""", MultiRegionJson.encode(v1))
        assertEquals("""{"arrival":700,"cycle":4,"departure":745,"station":3,"stop":2}""", MultiRegionJson.encode(v2))
        assertEquals(v1, HeadwayOvTrafficVisit.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(v1))))
        assertEquals(v2, HeadwayOvTrafficVisit.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(v2))))
        // Explicit JSON null on optional departure decodes as null (Swift decodeIfPresent).
        val withNull = HeadwayOvTrafficVisit.fromJson(
            MultiRegionJson.parse("""{"arrival":361,"cycle":0,"departure":null,"station":2,"stop":1}"""),
        )
        assertEquals(v1, withNull)

        // Verify directly against SaveFixtures/v9-scheduled-meet.json and v9-scheduled-clearance.json.
        for (fixture in listOf("SaveFixtures/v9-scheduled-meet.json", "SaveFixtures/v9-scheduled-clearance.json")) {
            val root = MultiRegionJsonObject(MultiRegionJson.parse(StringsAndWiringTestSources.repositoryFile(fixture).readText()))
            val worldObj = MultiRegionJsonObject(root.value("world"))
            val trains = worldObj.list("trains") { MultiRegionJsonObject(it) }
            val visits = trains.flatMap { tr ->
                tr.optional("trafficVisits")?.let { MultiRegionJson.list(it, HeadwayOvTrafficVisit::fromJson) }.orEmpty()
            }
            assertTrue("$fixture should have trafficVisits", visits.isNotEmpty())
            for (visit in visits) {
                assertEquals(visit, HeadwayOvTrafficVisit.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(visit))))
            }
        }
    }

    @Test
    fun headwayOvertakeMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_02uL)
        val lines = ArrayList<String>()
        lines += "TIMETABLED_OVERTAKE_HOLD=${HeadwayOvertakeEngine.TIMETABLED_OVERTAKE_HOLD}"

        for (pIdx in 0 until 200) {
            val keepLeft = rng.nextBool(1, 2)
            val hasRunsL1 = rng.nextBool(1, 2)
            val svcCount = 2 + rng.nextInt(4)

            val line1Trains = ArrayList<Long>()
            val line1Pattern0 = ArrayList<Long>()
            val line2Trains = ArrayList<Long>()
            val services = ArrayList<HeadwayOvService>(svcCount)
            val straightEdges = (1..6).associate { it.toLong() to it * 10L }

            val sidingStations = HashSet<Long>()
            for (st in 1..6) {
                if (rng.nextBool(2, 3)) sidingStations += st.toLong()
            }
            val trackFreeThreshold = (1..6).associate { it.toLong() to (1_500L + rng.nextRange(4_000L)) }

            for (s in 0 until svcCount) {
                val tid = 1L + s
                when (rng.nextInt(4)) {
                    0 -> line1Trains += tid
                    1 -> line1Pattern0 += tid
                    2 -> line2Trains += tid
                }
                val periodic = rng.nextBool(1, 8)
                val deadhead = rng.nextBool(1, 8)
                val startSt = 1 + rng.nextInt(2)
                val endSt = minOf(6, startSt + 2 + rng.nextInt(4))
                val points = ArrayList<HeadwayOvPoint>()
                val tt = ArrayList<HeadwayOvStop>()
                var tCur = 100L + rng.nextRange(800L)
                val speedStep = 40L + rng.nextRange(180L)
                var stopIdx = 0
                for (st in startSt..endSt) {
                    val isEnd = st == startSt || st == endSt
                    val calls = isEnd || rng.nextBool(2, 3)
                    val dwell = if (calls) 20L + rng.nextRange(80L) else 0L
                    val arr = tCur
                    val dep = arr + dwell
                    val onLoop = calls && keepLeft && rng.nextBool(1, 3)
                    val berthEdge = st * 10L + if (onLoop) 1L else 0L
                    val dist = if (st == startSt) {
                        0L
                    } else {
                        when (rng.nextInt(6)) {
                            0 -> 25L * 64_000L
                            1 -> 25L * 64_000L + 1L
                            else -> 300_000L + rng.nextRange(500_000L)
                        }
                    }
                    if (calls) {
                        tt += HeadwayOvStop(st.toLong(), GameTime(arr), GameTime(dep))
                        points += HeadwayOvPoint(
                            station = st.toLong(),
                            stop = stopIdx,
                            cycle = 0L,
                            arrival = arr,
                            departure = dep,
                            calls = true,
                            berth = HeadwayOvBerth(InterlockingTraversal(berthEdge, InterlockingDirection.FORWARD)),
                            distance = dist,
                        )
                        stopIdx += 1
                    } else {
                        points += HeadwayOvPoint(
                            station = st.toLong(),
                            stop = stopIdx,
                            cycle = 0L,
                            arrival = arr,
                            departure = arr,
                            calls = false,
                            berth = HeadwayOvBerth(InterlockingTraversal(berthEdge, InterlockingDirection.FORWARD)),
                            distance = dist,
                        )
                    }
                    tCur = dep + speedStep
                }
                val callCount = tt.size
                val execStop = rng.nextInt(callCount)
                val isWaiting = rng.nextBool(1, 2) || execStop == 0
                val exec: HeadwayOvExecution = if (isWaiting) {
                    HeadwayOvExecution.WaitingAtStop(execStop, 0L)
                } else {
                    HeadwayOvExecution.TravellingToStop(execStop, 0L)
                }
                val lateBias = rng.nextRange(200L) - 30L
                val times = if (isWaiting) {
                    HeadwayOvTimes(arrival = GameTime(tt[execStop].arrival.seconds + lateBias), departure = null)
                } else {
                    HeadwayOvTimes(
                        arrival = GameTime(tt[execStop - 1].arrival.seconds),
                        departure = GameTime(tt[execStop - 1].departure.seconds + lateBias),
                    )
                }
                val standingEdge = tt[minOf(execStop, callCount - 1)].station * 10L + rng.nextInt(3)
                val visits = if (rng.nextBool(1, 6) && points.isNotEmpty()) {
                    val vp = points.first()
                    listOf(HeadwayOvTrafficVisit(vp.station, vp.stop, vp.cycle, GameTime(vp.arrival), GameTime(vp.departure)))
                } else {
                    emptyList()
                }
                val train = HeadwayOvTrain(
                    id = tid,
                    position = HeadwayOvPosition(InterlockingTraversal(standingEdge, InterlockingDirection.FORWARD), 100L),
                    execution = exec,
                    times = times,
                    timetable = tt,
                    timetablePeriod = if (periodic) 3_600L else null,
                    isDeadheading = deadhead,
                    trafficVisits = visits,
                )
                services += HeadwayOvService(train, points)
            }

            val world = HeadwayOvWorld(
                lines = listOf(
                    HeadwayOvLine(trains = line1Trains, patternTrains = listOf(line1Pattern0), hasRuns = hasRunsL1),
                    HeadwayOvLine(trains = line2Trains, patternTrains = emptyList(), hasRuns = false),
                ),
                keepLeft = keepLeft,
            )
            val ops = object : HeadwayOvOps {
                override fun keptStraightBerth(plan: HeadwayOvPlan, service: Int, at: Int): HeadwayOvBerth {
                    val st = plan.services[service].points[at].station
                    return HeadwayOvBerth(InterlockingTraversal(straightEdges.getValue(st), InterlockingDirection.FORWARD))
                }

                override fun trafficStraightBerth(service: HeadwayOvService, at: Int) =
                    HeadwayOvBerth(InterlockingTraversal(straightEdges.getValue(service.points[at].station), InterlockingDirection.FORWARD))

                override fun trafficHasSiding(point: HeadwayOvPoint, train: HeadwayOvTrain) = point.station in sidingStations

                override fun overtakeTrackFree(plan: HeadwayOvPlan, service: Int, at: Int, departure: Long): Boolean {
                    val st = plan.services[service].points[at].station
                    return departure <= (trackFreeThreshold[st] ?: 0L)
                }

                override fun scheduledPath(train: HeadwayOvTrain, from: HeadwayOvPosition, toStation: Long, plan: HeadwayOvPlan) = null

                override fun reserving(train: HeadwayOvTrain, following: Boolean) = HeadwayOvReserving.Granted(train)
            }

            val initWaits = if (rng.nextBool(1, 5) && services.isNotEmpty() && services.first().points.isNotEmpty()) {
                val s0 = services.first()
                val p0 = s0.points.last()
                listOf(
                    HeadwayOvScheduledWait(
                        train = s0.train.id, station = p0.station, stop = p0.stop, cycle = p0.cycle,
                        other = 99L, otherStop = 0, otherCycle = 0L,
                        kind = HeadwayOvWaitKind.MEET, departure = GameTime(p0.departure), clearance = 30L, hold = null,
                    ),
                )
            } else {
                emptyList()
            }
            val initialPlan = HeadwayOvPlan(services = services, waits = initWaits)
            val elig = HeadwayOvertakeEngine.headwayEligible(world, initialPlan).joinToString(",")
            val finalPlan = HeadwayOvertakeEngine.planHeadwayOvertakes(world, initialPlan, ops)
            val wStr = finalPlan.waits.joinToString(";") { w ->
                "${w.train}@${w.station}#${w.stop}/${w.cycle}<-${w.other}#${w.otherStop}/${w.otherCycle}:${w.kind.rawValue}:${w.departure.seconds}:${w.clearance}:${w.hold?.toString() ?: "-"}"
            }
            lines += "P$pIdx:E[$elig]W[$wStr]"
        }

        // 150 mid-leg rerouting scenarios
        for (rIdx in 0 until 150) {
            val tc = rng.nextBool(9, 10)
            val blocks = rng.nextBool(1, 2)
            val realTT = rng.nextBool(1, 4)
            val hasHold = rng.nextBool(9, 10)
            val waitKind = if (rng.nextBool(9, 10)) HeadwayOvWaitKind.OVERTAKE else HeadwayOvWaitKind.MEET
            val visited = rng.nextBool(1, 6)
            val slowEndEdge = if (rng.nextBool(2, 3)) 20L else (21L + rng.nextInt(2))
            val slowChosenEdge = if (rng.nextBool(2, 3)) 21L else if (rng.nextBool(1, 2)) 20L else 22L
            val fastAheadEdge = if (rng.nextBool(2, 3)) 21L else if (rng.nextBool(1, 2)) 20L else 22L
            val fastChosenEdge = if (rng.nextBool(2, 3)) 20L else 21L
            val curEnd: Long? = if (rng.nextBool(1, 2)) 500L else 800L
            val chosenEnd: Long? = if (rng.nextBool(1, 2)) 500L else 800L
            val hasChosen = rng.nextBool(9, 10)
            val grantRes = rng.nextBool(2, 3)

            val tSlow = HeadwayOvTrain(
                id = 1L,
                position = HeadwayOvPosition(InterlockingTraversal(10L, InterlockingDirection.FORWARD), 100L),
                movement = HeadwayOvMovement(edges = listOf(15L, slowEndEdge), cursor = 0, end = curEnd),
                execution = HeadwayOvExecution.TravellingToStop(1, 0L),
                timetable = listOf(
                    HeadwayOvStop(1L, GameTime(0L), GameTime(60L)),
                    HeadwayOvStop(2L, GameTime(300L), GameTime(360L)),
                ),
                trafficVisits = if (visited) listOf(HeadwayOvTrafficVisit(2L, 1, 0L, GameTime(250L), null)) else emptyList(),
            )
            val tFast = HeadwayOvTrain(
                id = 2L,
                position = HeadwayOvPosition(InterlockingTraversal(10L, InterlockingDirection.FORWARD), 50L),
                movement = HeadwayOvMovement(edges = listOf(fastAheadEdge, 30L), cursor = 0, end = curEnd),
                execution = HeadwayOvExecution.TravellingToStop(1, 0L),
                timetable = listOf(
                    HeadwayOvStop(1L, GameTime(0L), GameTime(90L)),
                    HeadwayOvStop(3L, GameTime(400L), GameTime(460L)),
                ),
                trafficVisits = if (visited) listOf(HeadwayOvTrafficVisit(2L, 1, 0L, GameTime(260L), null)) else emptyList(),
            )
            val plan = HeadwayOvPlan(
                services = listOf(
                    HeadwayOvService(
                        tSlow,
                        listOf(
                            HeadwayOvPoint(
                                station = 2L, stop = 1, cycle = 0L, arrival = 300L, departure = 360L, calls = true,
                                berth = HeadwayOvBerth(InterlockingTraversal(20L, InterlockingDirection.FORWARD)), distance = 1_000L,
                            ),
                        ),
                    ),
                    HeadwayOvService(
                        tFast,
                        listOf(
                            HeadwayOvPoint(
                                station = 2L, stop = 1, cycle = 0L, arrival = 310L, departure = 310L, calls = false,
                                berth = HeadwayOvBerth(InterlockingTraversal(20L, InterlockingDirection.FORWARD)), distance = 1_000L,
                            ),
                        ),
                    ),
                ),
                waits = listOf(
                    HeadwayOvScheduledWait(
                        train = 1L, station = 2L, stop = 1, cycle = 0L,
                        other = 2L, otherStop = 1, otherCycle = 0L,
                        kind = waitKind, departure = GameTime(360L), clearance = 30L, hold = if (hasHold) 300L else null,
                    ),
                ),
            )
            val world = HeadwayOvWorld(
                lines = listOf(HeadwayOvLine(trains = listOf(1L, 2L), hasRuns = realTT)),
                isTrafficControlEnabled = tc,
                blockSections = blocks,
                stationPlatforms = mapOf(2L to setOf(20L, 21L)),
            )
            val ops = object : HeadwayOvOps {
                override fun keptStraightBerth(plan: HeadwayOvPlan, service: Int, at: Int) =
                    HeadwayOvBerth(InterlockingTraversal(20L, InterlockingDirection.FORWARD))

                override fun trafficStraightBerth(service: HeadwayOvService, at: Int) =
                    HeadwayOvBerth(InterlockingTraversal(20L, InterlockingDirection.FORWARD))

                override fun trafficHasSiding(point: HeadwayOvPoint, train: HeadwayOvTrain) = true
                override fun overtakeTrackFree(plan: HeadwayOvPlan, service: Int, at: Int, departure: Long) = true
                override fun scheduledPath(train: HeadwayOvTrain, from: HeadwayOvPosition, toStation: Long, plan: HeadwayOvPlan): HeadwayOvPath? {
                    if (!hasChosen) return null
                    val edge = if (train.id == 1L) slowChosenEdge else fastChosenEdge
                    return HeadwayOvPath(
                        traversals = listOf(
                            InterlockingTraversal(15L, InterlockingDirection.FORWARD),
                            InterlockingTraversal(edge, InterlockingDirection.FORWARD),
                        ),
                        end = chosenEnd,
                    )
                }

                override fun reserving(train: HeadwayOvTrain, following: Boolean): HeadwayOvReserving =
                    if (grantRes) HeadwayOvReserving.Granted(train) else HeadwayOvReserving.Held(if (following) 88L else 77L)
            }
            val sa = HeadwayOvertakeEngine.standingAsideOnTheWay(world, tSlow, plan, ops)
            val ks = HeadwayOvertakeEngine.keepingStraightOnTheWay(world, tFast, plan, ops)
            fun fmtRes(r: HeadwayOvReserving?): String = when (r) {
                null -> "-"
                is HeadwayOvReserving.Granted -> "G:${r.train.movement.edges.joinToString(".")}@${r.train.movement.end?.toString() ?: "-"}:${r.train.movement.cursor}"
                is HeadwayOvReserving.Held -> "H:${r.by}"
            }
            lines += "R$rIdx:SA=${fmtRes(sa)}|KS=${fmtRes(ks)}"
        }

        assertEquals(351, lines.size)
        assertEquals("P0:E[0,1]W[]", lines[1])
        assertEquals("cee3febe01b20ca59f419a7950772a2270ec115c005299c846bfe4a566930341", sha256Lines(lines))
    }

    // endregion

    // region 3. HeldDepartureEngine

    @Test
    fun heldDepartureStrandingAndDepotBoundaries() {
        val tt = listOf(HeldDepStop(10L, GameTime(120L)), HeldDepStop(20L, GameTime(400L)))
        val train = HeldDepTrain(
            id = 5L,
            isPlaced = true,
            execution = HeldDepExecution.WaitingAtStop(0, 0L),
            closingTime = GameTime(120L), // due = 129
            timetable = tt,
        )
        val idle = HeldDepTrain(id = 6L, isPlaced = true, execution = null)
        val line = HeldDepLine(id = 1L, trains = listOf(5L, 6L), depots = listOf(90L), hasRuns = true)
        val ops = object : HeldDepOps {
            override fun isStranded(train: HeldDepTrain) = train.id == 5L
            override fun hasCurrentTrafficWait(train: HeldDepTrain) = false
            override fun hasDepartureRequest(train: HeldDepTrain) = false
            override fun routeWaits() = listOf(HeldDepRouteWait(5L, 6L))
            override fun runDepotEntryCandidates(line: HeldDepLine) = listOf(1)
            override fun depotEntryCandidates(line: HeldDepLine, stream: HeldDepDispatchStream) = emptyList<Int>()
            override fun emptyRunDepot(line: HeldDepLine, train: HeldDepTrain) = if (train.id == 6L) 90L else null
            override fun depotHasRoom(depot: Long, train: HeldDepTrain) = false
            override fun hasOtherDepotRun(line: HeldDepLine, train: HeldDepTrain, besides: Long) = false
        }

        // At 120 + 1799 = 1919: held as noRoute(20), NOT yet strandedLong.
        val w1919 = HeldDepWorld(isTrafficControlEnabled = true, now = GameTime(1_919L), trains = listOf(train, idle), lines = listOf(line))
        assertEquals(HeldDeparture.NoRoute(20L), HeldDepartureEngine.heldDeparture(w1919, 5L, ops))
        assertEquals(HeldDeparture.DepotFull(90L), HeldDepartureEngine.heldDeparture(w1919, 6L, ops))
        assertEquals(emptyList<Long>(), HeldDepartureEngine.strandedTrains(w1919, ops))

        // At 120 + 1800 = 1920: strandedLong triggers.
        val w1920 = w1919.copy(now = GameTime(1_920L))
        assertEquals(listOf(5L), HeldDepartureEngine.strandedTrains(w1920, ops))

        // With traffic control off: noRoute remains, depotFull disappears.
        val wOff = w1920.copy(isTrafficControlEnabled = false)
        assertEquals(mapOf(5L to HeldDeparture.NoRoute(20L)), HeldDepartureEngine.heldDepartures(wOff, ops))
        assertNull(HeldDepartureEngine.heldDeparture(wOff, 6L, ops))

        // Saturating plus handles negative and positive overflow cleanly.
        assertEquals(GameTime(Long.MAX_VALUE), HeldDepartureEngine.saturatingPlus(GameTime(Long.MAX_VALUE - 5L), 100L))
        assertEquals(GameTime(Long.MIN_VALUE), HeldDepartureEngine.saturatingPlus(GameTime(Long.MIN_VALUE + 5L), -100L))
    }

    @Test
    fun heldDepartureMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_03uL)
        val lines = ArrayList<String>()
        lines += "STRANDED_AFTER=${HeldDepartureEngine.STRANDED_AFTER}"

        for (w in 0 until 200) {
            val tc = rng.nextBool(3, 4)
            val nowSec = when (w) {
                0 -> Long.MAX_VALUE
                1 -> 1_860L
                else -> 100L + rng.nextRange(4_000L)
            }
            val count = 2 + rng.nextInt(5)
            val trains = ArrayList<HeldDepTrain>(count)
            val strandedFlags = HashMap<Long, Boolean>()
            val waitFlags = HashMap<Long, Boolean>()
            val reqFlags = HashMap<Long, Boolean>()
            val emptyDepotMap = HashMap<Long, Long?>()
            val depotRoomMap = mapOf(
                90L to rng.nextBool(1, 2),
                91L to rng.nextBool(1, 2),
            )
            val otherDepotMap = HashMap<Long, Boolean>()

            for (i in 0 until count) {
                val tid = 1L + i
                val placed = rng.nextBool(4, 5)
                val phase = rng.nextInt(3)
                val stopCount = 2 + rng.nextInt(2)
                val stopIdx = rng.nextInt(stopCount)
                val period: Long? = if (rng.nextBool(1, 2)) (if (w == 0) 1_000L else 600L) else null
                val cycle: Long = if (w == 0 && i == 0 && period != null) {
                    (Long.MAX_VALUE - 200L) / 1_000L
                } else if (period != null) {
                    rng.nextRange(3L)
                } else {
                    0L
                }
                val exec: HeldDepExecution? = when (phase) {
                    0 -> HeldDepExecution.WaitingAtStop(stopIdx, cycle)
                    1 -> HeldDepExecution.TravellingToStop(stopIdx, cycle)
                    else -> null
                }
                val tt = (0 until stopCount).map { k ->
                    val baseDep = if (w == 0) 200L else (60L + k * 120L)
                    HeldDepStop(10L + k, GameTime(baseDep))
                }
                val schedDep = tt[stopIdx].departure.seconds + if (period != null) cycle * period else 0L
                val closing: GameTime? = if (!rng.nextBool(4, 5)) {
                    null
                } else if (w == 1 && i == 0) {
                    GameTime(schedDep + 1_800L - 9L)
                } else if (w == 1 && i == 1) {
                    GameTime(schedDep + 1_800L - 8L)
                } else {
                    when (rng.nextInt(4)) {
                        0 -> GameTime(maxOf(0L, nowSec - 9L))
                        1 -> GameTime(maxOf(0L, nowSec - 8L))
                        2 -> GameTime(maxOf(0L, nowSec - 100L))
                        else -> GameTime(Long.MAX_VALUE - 5L)
                    }
                }
                trains += HeldDepTrain(
                    id = tid,
                    isPlaced = placed,
                    execution = exec,
                    closingTime = closing,
                    timetable = tt,
                    timetablePeriod = period,
                )
                strandedFlags[tid] = rng.nextBool(1, 3)
                waitFlags[tid] = rng.nextBool(1, 4)
                reqFlags[tid] = rng.nextBool(1, 3)
                emptyDepotMap[tid] = if (rng.nextBool(3, 4)) 90L + rng.nextInt(2) else null
                otherDepotMap[tid] = rng.nextBool(1, 3)
            }

            val l1HasRuns = rng.nextBool(1, 2)
            val l2IsRing = rng.nextBool(1, 2)
            val l1Trains = trains.take(count / 2).map { it.id }
            val l2Trains = trains.drop(count / 2).map { it.id }
            val l1Depots = if (rng.nextBool(4, 5)) listOf(90L, 91L) else emptyList()
            val l2Depots = if (rng.nextBool(4, 5)) listOf(90L) else emptyList()

            val runCands = mapOf(1L to (0 until count).filter { rng.nextBool(1, 2) })
            val streamCands = HashMap<Long, HashMap<HeldDepDispatchStream, List<Int>>>()
            for (s in 0 until 2) {
                streamCands.getOrPut(1L) { HashMap() }[HeldDepDispatchStream(s, null)] = (0 until count).filter { rng.nextBool(1, 3) }
                streamCands.getOrPut(2L) { HashMap() }[HeldDepDispatchStream(s, null)] = (0 until count).filter { rng.nextBool(1, 3) }
            }
            for (dir in HeldDepRingDirection.entries) {
                streamCands.getOrPut(2L) { HashMap() }[HeldDepDispatchStream(0, dir)] = (0 until count).filter { rng.nextBool(1, 3) }
            }

            val world = HeldDepWorld(
                isTrafficControlEnabled = tc,
                now = GameTime(nowSec),
                trains = trains,
                lines = listOf(
                    HeldDepLine(1L, trains = l1Trains, patternTrains = emptyList(), depots = l1Depots, hasRuns = l1HasRuns, isRing = false),
                    HeldDepLine(
                        2L,
                        trains = l2Trains.take(1),
                        patternTrains = listOf(l2Trains.drop(1)),
                        depots = l2Depots,
                        hasRuns = false,
                        isRing = l2IsRing,
                    ),
                ),
            )
            val ops = object : HeldDepOps {
                override fun isStranded(train: HeldDepTrain) = strandedFlags[train.id] == true
                override fun hasCurrentTrafficWait(train: HeldDepTrain) = waitFlags[train.id] == true
                override fun hasDepartureRequest(train: HeldDepTrain) = reqFlags[train.id] == true
                override fun routeWaits() = listOf(HeldDepRouteWait(1L, 2L, listOf(ApproachLockingResource.Node(1L)), false))
                override fun runDepotEntryCandidates(line: HeldDepLine) = runCands[line.id].orEmpty()
                override fun depotEntryCandidates(line: HeldDepLine, stream: HeldDepDispatchStream) = streamCands[line.id]?.get(stream).orEmpty()
                override fun emptyRunDepot(line: HeldDepLine, train: HeldDepTrain) = emptyDepotMap[train.id]
                override fun depotHasRoom(depot: Long, train: HeldDepTrain) = depotRoomMap[depot] ?: true
                override fun hasOtherDepotRun(line: HeldDepLine, train: HeldDepTrain, besides: Long) = otherDepotMap[train.id] == true
            }

            fun fmtHeld(h: HeldDeparture?): String = when (h) {
                null -> "-"
                is HeldDeparture.NoRoute -> "NR:${h.to}"
                is HeldDeparture.DepotFull -> "DF:${h.depot}"
            }
            val perTrain = trains.joinToString(",") { "${it.id}=${fmtHeld(HeldDepartureEngine.heldDeparture(world, it.id, ops))}" }
            val snap = HeldDepartureEngine.heldDeparturesAndRouteWaits(world, ops)
            val mapStr = snap.held.keys.sorted().joinToString(",") { "$it=${fmtHeld(snap.held[it])}" }
            val strandedStr = HeldDepartureEngine.strandedTrains(world, ops).joinToString(",")
            lines += "W$w:ONE[$perTrain]ALL[$mapStr]RW[${snap.waits.size}]STR[$strandedStr]"
        }

        assertEquals(201, lines.size)
        assertEquals("W0:ONE[1=-,2=-,3=-,4=-]ALL[]RW[1]STR[]", lines[1])
        assertEquals("cc60e501394ffa0dd1bc6659b4ea2309f7d778e5a3df2faaf3d9411f098288df", sha256Lines(lines))
    }

    // endregion

    // region 4. FollowingToAnotherBerthEngine

    @Test
    fun followingToAnotherBerthMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_04uL)
        val lines = ArrayList<String>()
        lines += "APPROACH_REACH=${FollowingToAnotherBerthEngine.APPROACH_REACH},DETOUR_ALLOWANCE=${FollowingToAnotherBerthEngine.DETOUR_ALLOWANCE}"

        for (w in 0 until 200) {
            val tc = rng.nextBool(9, 10)
            val blocks = rng.nextBool(1, 2)
            val spread = rng.nextBool(9, 10)
            val own = when (w) {
                0 -> FollowingToAnotherBerthEngine.APPROACH_REACH
                1 -> FollowingToAnotherBerthEngine.APPROACH_REACH + 1L
                2 -> Long.MAX_VALUE - 100L
                else -> 850_000L + rng.nextRange(250_000L)
            }
            val candPlaced = rng.nextBool(9, 10)
            val stopIdx = if (rng.nextBool(9, 10)) 1 else 5
            val cand = FollowBerthTrain(
                id = 1L,
                length = 2_048L,
                position = if (candPlaced) FollowBerthPosition(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 100L) else null,
                execution = FollowBerthExecution.TravellingToStop(1, 0L),
                timetable = listOf(FollowBerthStop(1L), FollowBerthStop(2L)),
            )
            val trains = ArrayList<FollowBerthTrain>()
            trains += cand
            val stoppingMap = HashMap<Long, FollowBerthStopping>()
            val blockedByTrain = HashMap<Long, Set<ApproachLockingResource>>()
            val otherCount = 1 + rng.nextInt(4)
            for (i in 0 until otherCount) {
                val tid = 2L + i
                val placed = rng.nextBool(9, 10)
                val phase = rng.nextInt(3)
                val dest = if (rng.nextBool(3, 4)) 2L else 3L
                val rate = if (rng.nextBool(1, 2)) 500L else 0L
                val exec: FollowBerthExecution? = when (phase) {
                    0 -> FollowBerthExecution.TravellingToStop(1, 0L)
                    1 -> FollowBerthExecution.WaitingAtStop(1, 0L)
                    else -> null
                }
                trains += FollowBerthTrain(
                    id = tid,
                    length = 1_024L,
                    position = if (placed) FollowBerthPosition(InterlockingTraversal(10L + i, InterlockingDirection.FORWARD), 0L) else null,
                    movementRate = rate,
                    execution = exec,
                    timetable = listOf(FollowBerthStop(1L), FollowBerthStop(dest)),
                )
                val occNode = 100L + rng.nextInt(2)
                val foulNode = 200L + rng.nextInt(2)
                stoppingMap[tid] = FollowBerthStopping(
                    occupied = if (rng.nextBool(3, 4)) listOf(ApproachLockingResource.Node(occNode)) else emptyList(),
                    fouling = if (rng.nextBool(1, 2)) listOf(ApproachLockingResource.Node(foulNode)) else emptyList(),
                )
                blockedByTrain[tid] = setOf(ApproachLockingResource.Node(300L + i))
            }

            val candSet = setOf(ApproachLockingResource.Node(100L), ApproachLockingResource.Node(200L))
            val candCover = FollowBerthCover { it in candSet }

            val berthEdges = listOf(50L, 51L, 52L, 53L)
            val pathDist = HashMap<Long, Long?>()
            val pathAvoidReq = HashMap<Long, ApproachLockingResource?>()
            val pathGoesOn = HashMap<Long, Boolean>()
            val pathSingle = HashMap<Long, Boolean>()
            val pathGrant = HashMap<Long, Boolean>()
            for (e in berthEdges) {
                pathDist[e] = if (rng.nextBool(4, 5)) {
                    when (rng.nextInt(5)) {
                        0 -> 0L
                        1 -> if (own <= Long.MAX_VALUE - 25_600L) own + 25_600L else own
                        2 -> if (own <= Long.MAX_VALUE - 25_601L) own + 25_601L else own
                        3 -> if (own <= Long.MAX_VALUE - 10_000L) own + 10_000L else own - 500L
                        else -> if (own <= Long.MAX_VALUE - 35_000L) maxOf(1L, own - 5_000L + rng.nextRange(35_000L)) else own - rng.nextRange(500L)
                    }
                } else {
                    null
                }
                val avoidRoll = rng.nextInt(4)
                pathAvoidReq[e] = when (avoidRoll) {
                    0 -> null
                    1 -> ApproachLockingResource.Node(100L + rng.nextInt(2))
                    else -> ApproachLockingResource.Node(300L + rng.nextInt(4))
                }
                pathGoesOn[e] = rng.nextBool(4, 5)
                pathSingle[e] = rng.nextBool(1, 4)
                pathGrant[e] = rng.nextBool(3, 4)
            }

            val world = FollowBerthWorld(
                isTrafficControlEnabled = tc,
                blockSections = blocks,
                trains = trains,
                lines = listOf(FollowBerthLine(1L, trains = listOf(1L), isSpreadOut = spread)),
            )
            val ops = object : FollowBerthOps {
                override fun routeLength(train: FollowBerthTrain) = own
                override fun envelopeCover(train: FollowBerthTrain) = candCover
                override fun stopping(train: FollowBerthTrain) = stoppingMap[train.id] ?: FollowBerthStopping(emptyList())
                override fun blockedTrackResources(except: Long, among: Set<Long>): Set<ApproachLockingResource> {
                    val res = HashSet<ApproachLockingResource>()
                    for ((tid, rs) in blockedByTrain) {
                        if (tid != except && tid in among) res.addAll(rs)
                    }
                    return res
                }

                override fun opposingServiceTraversals(candidate: FollowBerthTrain) = emptySet<InterlockingTraversal>()
                override fun berths(station: Long, length: Long) =
                    berthEdges.map { InterlockingTraversal(it, InterlockingDirection.FORWARD) }

                override fun path(
                    from: FollowBerthPosition,
                    toStation: Long,
                    length: Long,
                    avoiding: Set<ApproachLockingResource>,
                    forbidden: Set<InterlockingTraversal>,
                    onlyBerth: InterlockingTraversal,
                ): FollowBerthPath? {
                    val e = onlyBerth.edge
                    val dist = pathDist[e] ?: return null
                    val reqRes = pathAvoidReq[e]
                    if (reqRes != null && reqRes in avoiding) return null
                    return FollowBerthPath(berthEdge = e, distance = dist, tag = e)
                }

                override fun goesOn(candidate: FollowBerthTrain, along: FollowBerthPath, stop: Int) = pathGoesOn[along.tag] == true
                override fun rerouted(candidate: FollowBerthTrain, along: FollowBerthPath, stop: Int, cycle: Long) =
                    candidate.copy(pathTag = along.tag)

                override fun singleTrackAhead(train: FollowBerthTrain) = pathSingle[train.pathTag] == true
                override fun reservingFollowing(train: FollowBerthTrain) =
                    if (pathGrant[train.pathTag] == true) FollowBerthReserving.Granted(train) else FollowBerthReserving.Held(99L)
            }

            val res = FollowingToAnotherBerthEngine.followingToAnotherBerth(world, cand, stopIdx, 0L, ops)
            val kept = FollowingToAnotherBerthEngine.isKeptByATrainBound(world, 2L, cand, candCover, ops)
            lines += "W$w:${res?.let { "T${it.pathTag}" } ?: "-"}/${if (kept) 1 else 0}"
        }

        assertEquals(201, lines.size)
        assertEquals("W0:-/1", lines[1])
        assertEquals("ce7d107e28ec3262db5dbc236faf8fcdc699f666e4152720b417fa89f4227a1a", sha256Lines(lines))
    }

    // endregion

    // region 5. FullSingleEndEngine

    @Test
    fun fullSingleEndDistanceAndStandingPrecedence() {
        val singles = setOf(2L)
        val dbl = BlockSectionsStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L, 100_000L)
        val s64k = BlockSectionsStretch(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L, 64_000L)
        val s1 = BlockSectionsStretch(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L, 1L)
        // Exact 64_000 is NOT strictly greater than singleHopTrack -> null.
        assertNull(FullSingleEndEngine.distanceToSingleTrack(listOf(dbl, s64k), singles))
        // Contiguous 64_000 + 1 = 64_001 -> starts at 100_000.
        assertEquals(100_000L, FullSingleEndEngine.distanceToSingleTrack(listOf(dbl, s64k, s1), singles))
        // Split by double track resets piece -> null.
        assertNull(FullSingleEndEngine.distanceToSingleTrack(listOf(s64k, dbl, s64k), singles))
        // Overflow throws ArithmeticException as Swift traps.
        assertThrows(ArithmeticException::class.java) {
            FullSingleEndEngine.distanceToSingleTrack(
                listOf(
                    BlockSectionsStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L, Long.MAX_VALUE),
                    dbl,
                ),
                singles,
            )
        }
    }

    @Test
    fun fullSingleEndMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_05uL)
        val lines = ArrayList<String>()
        lines += "SET_OFF_REACH=${FullSingleEndEngine.SET_OFF_REACH},SINGLE_HOP_TRACK=${FullSingleEndEngine.SINGLE_HOP_TRACK}"

        for (w in 0 until 200) {
            val blocks = rng.nextBool(9, 10)
            val stopCount = 3 + rng.nextInt(4)
            val effStopCount = if (w == 5) 2 else stopCount
            val stops = (0 until effStopCount).map { 10L + it }
            val hasRuns = rng.nextBool(9, 10)
            val isRing = rng.nextBool(1, 10)
            val isSingle = rng.nextBool(1, 8)
            val deadhead = rng.nextBool(1, 10)

            val forwardDir = rng.nextBool(1, 2)
            val singleHops = BooleanArray(maxOf(0, effStopCount - 1)) { rng.nextBool(2, 3) }
            if (singleHops.isNotEmpty()) {
                if (forwardDir) singleHops[singleHops.lastIndex] = rng.nextBool(9, 10)
                else singleHops[0] = rng.nextBool(9, 10)
            }

            val hereIdx = if (forwardDir) rng.nextInt(maxOf(1, effStopCount - 1)) else (1 + rng.nextInt(maxOf(1, effStopCount - 1)))
            val callIdx = if (forwardDir) minOf(effStopCount - 1, hereIdx + 1) else maxOf(0, hereIdx - 1)
            val lastIdx = if (forwardDir) {
                if (rng.nextBool(9, 10)) effStopCount - 1 else hereIdx
            } else {
                if (rng.nextBool(9, 10)) 0 else hereIdx
            }

            val cand = FullSingleTrain(
                id = 1L,
                length = 1_024L,
                isPlaced = true,
                isDeadheading = deadhead,
                execution = FullSingleExecution.TravellingToStop(1, 0L),
                timetable = listOf(FullSingleStop(stops[hereIdx]), FullSingleStop(stops[callIdx]), FullSingleStop(stops[lastIdx])),
            )

            val singleEdges = setOf(2L)
            val leadLen = when (w) {
                0 -> FullSingleEndEngine.SET_OFF_REACH
                1 -> FullSingleEndEngine.SET_OFF_REACH + 1L
                else -> rng.nextRange(2_000_000L)
            }
            val singleLen1 = when (w) {
                2 -> FullSingleEndEngine.SINGLE_HOP_TRACK
                3 -> FullSingleEndEngine.SINGLE_HOP_TRACK + 1L
                else -> 35_000L + rng.nextRange(50_000L)
            }
            val singleLen2 = if (rng.nextBool(2, 3)) 40_000L else 0L
            val stretches = ArrayList<BlockSectionsStretch>()
            stretches += BlockSectionsStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L, leadLen)
            stretches += BlockSectionsStretch(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L, singleLen1)
            if (singleLen2 > 0L) {
                stretches += BlockSectionsStretch(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L, singleLen2)
            }

            val berthMap = HashMap<Long, List<Long>>()
            for (k in 0 until effStopCount) {
                val cnt = if (w == 6 && k == (if (forwardDir) effStopCount - 1 else 0)) 0 else (1 + rng.nextInt(2))
                berthMap[stops[k]] = (0 until cnt).map { 100L + k * 10L + it }
            }

            val trains = ArrayList<FullSingleTrain>()
            trains += cand
            val bodyMap = HashMap<Long, List<BlockSectionsStretch>>()
            val line1Trains = ArrayList<Long>()
            line1Trains += 1L
            val line2Trains = ArrayList<Long>()
            val otherCount = 1 + rng.nextInt(5)
            val endStopIdx = if (forwardDir) effStopCount - 1 else 0
            for (i in 0 until otherCount) {
                val tid = 2L + i
                val placed = rng.nextBool(9, 10)
                val onLine1 = rng.nextBool(4, 5)
                if (onLine1) line1Trains += tid else line2Trains += tid
                val role = rng.nextInt(5)
                var exec: FullSingleExecution? = null
                var edges: List<Long> = emptyList()
                var tt: List<FullSingleStop> = emptyList()
                var body: List<BlockSectionsStretch> = emptyList()
                val endBerths = berthMap[stops[endStopIdx]].orEmpty()
                when (role) {
                    0 -> {
                        exec = FullSingleExecution.TravellingToStop(0, 0L)
                        endBerths.firstOrNull()?.let { edges = listOf(1L, it) }
                        if (rng.nextBool(1, 2)) {
                            endBerths.firstOrNull()?.let {
                                body = listOf(BlockSectionsStretch(InterlockingTraversal(it, InterlockingDirection.FORWARD), 0L, 100L))
                            }
                        }
                    }
                    1 -> {
                        exec = if (rng.nextBool(1, 2)) null else FullSingleExecution.WaitingAtStop(0, 0L)
                        endBerths.firstOrNull()?.let {
                            body = listOf(BlockSectionsStretch(InterlockingTraversal(it, InterlockingDirection.FORWARD), 0L, 100L))
                        }
                    }
                    2 -> {
                        val atIdx = rng.nextInt(effStopCount)
                        val endIdx = rng.nextInt(effStopCount)
                        exec = FullSingleExecution.WaitingAtStop(0, 0L)
                        tt = listOf(FullSingleStop(stops[atIdx]), FullSingleStop(stops[endIdx]))
                    }
                    3 -> {
                        val prevIdx = rng.nextInt(effStopCount)
                        val atIdx = rng.nextInt(effStopCount)
                        val hasNext = rng.nextBool(1, 2)
                        val nextIdx = rng.nextInt(effStopCount)
                        exec = FullSingleExecution.TravellingToStop(1, 0L)
                        val list = arrayListOf(FullSingleStop(stops[prevIdx]), FullSingleStop(stops[atIdx]))
                        if (hasNext) {
                            val st = if (rng.nextBool(4, 5)) stops[nextIdx] else 999L
                            list += FullSingleStop(st)
                        }
                        tt = list
                    }
                    else -> exec = null
                }
                trains += FullSingleTrain(
                    id = tid,
                    length = 1_024L,
                    isPlaced = placed,
                    execution = exec,
                    movement = FullSingleMovement(edges),
                    timetable = tt,
                )
                bodyMap[tid] = body
            }

            val world = FullSingleWorld(
                blockSections = blocks,
                trains = trains,
                lines = listOf(
                    FullSingleLine(1L, stops, line1Trains, hasRuns = hasRuns, isRing = isRing, singleHops = singleHops.toList()),
                    FullSingleLine(2L, stops, line2Trains, hasRuns = true, isRing = false, singleHops = singleHops.toList()),
                ),
                singleTrackEdges = singleEdges,
            )
            val ops = object : FullSingleOps {
                // The others are on their way: decision 2565's one standing aside has its own test.
                override fun stationsStoppedAt(trainId: Long) = if (trainId == cand.id) listOf(stops[hereIdx]) else emptyList()
                override fun isSingleLine(line: FullSingleLine, length: Long) = isSingle
                override fun berthEdges(station: Long, length: Long) = berthMap[station].orEmpty()
                override fun bodyStretches(train: FullSingleTrain) = bodyMap[train.id].orEmpty()
            }

            val blocker = FullSingleEndEngine.trainFillingTheEnd(world, cand, stretches, ops)
            lines += "W$w:${blocker?.toString() ?: "-"}"
        }

        assertEquals(201, lines.size)
        assertEquals("W0:-", lines[1])
        assertEquals("7662eec69d7b3ffc93bdfa0b52b4d4d3802ee6debe1eab4d01420b157b833550", sha256Lines(lines))
    }

    /** Decision 2565, as `SingleTrackEndTests.testATrainStandingAsideTakesNoneOfTheEndsTracks`: W, S and E with two tracks, one taken. */
    @Test
    fun aTrainStandingAsideTakesNoneOfTheEndsTracks() {
        val single = BlockSectionsStretch(InterlockingTraversal(2L, InterlockingDirection.FORWARD), 0L, 1_024_000L)
        val toE = listOf(FullSingleStop(20L), FullSingleStop(30L))
        fun train(id: Long, execution: FullSingleExecution? = null, edges: List<Long> = emptyList(), timetable: List<FullSingleStop> = emptyList()) =
            FullSingleTrain(id, 1_024L, isPlaced = true, execution = execution, movement = FullSingleMovement(edges), timetable = timetable)
        val out = train(1L, FullSingleExecution.TravellingToStop(1, 0L), timetable = toE)
        fun filling(asideAt: Long, edges: List<Long> = emptyList()): Long? {
            val world = FullSingleWorld(
                blockSections = true,
                trains = listOf(out, train(2L), train(3L, FullSingleExecution.TravellingToStop(1, 0L), edges, toE)),
                lines = listOf(FullSingleLine(1L, listOf(10L, 20L, 30L), listOf(1L, 2L, 3L), hasRuns = true, singleHops = listOf(false, true))),
                singleTrackEdges = setOf(2L),
            )
            val ops = object : FullSingleOps {
                override fun stationsStoppedAt(trainId: Long) = when (trainId) { 1L -> listOf(20L); 2L -> listOf(30L); else -> listOf(asideAt) }
                override fun isSingleLine(line: FullSingleLine, length: Long) = false
                override fun berthEdges(station: Long, length: Long) = if (station == 30L) listOf(300L, 301L) else listOf(station)
                override fun bodyStretches(train: FullSingleTrain) =
                    if (train.id == 2L) listOf(BlockSectionsStretch(InterlockingTraversal(300L, InterlockingDirection.FORWARD), 0L, 100L)) else emptyList()
            }
            return FullSingleEndEngine.trainFillingTheEnd(world, out, listOf(single), ops)
        }
        assertNull(filling(asideAt = 20L))
        assertNull(filling(asideAt = 10L))
        // At no stop of the line, or on its way, it has taken E's other track.
        assertEquals(2L, filling(asideAt = 99L))
        assertEquals(2L, filling(asideAt = 20L, edges = listOf(2L, 301L)))
    }

    // endregion

    // region 6. SpacingRingEngine

    @Test
    fun spacingRingTopologyAndReleaseOrder() {
        // Matches SpacingRingTests.swift cases:
        val stands1 = mapOf(
            6L to SpacingRingStand(13L, SpacingRingHold.BEHIND),
            13L to SpacingRingStand(12L, SpacingRingHold.PASSING),
            12L to SpacingRingStand(6L, SpacingRingHold.ONCOMING_NEARER),
            5L to SpacingRingStand(6L, SpacingRingHold.BEHIND),
            8L to SpacingRingStand(5L, SpacingRingHold.BEHIND),
            20L to SpacingRingStand(21L, SpacingRingHold.BEHIND),
        )
        assertEquals(listOf(listOf(6L, 13L, 12L)), SpacingRingEngine.spacingRings(stands1))

        val stands2 = mapOf(
            9L to SpacingRingStand(7L, SpacingRingHold.BEHIND),
            7L to SpacingRingStand(9L, SpacingRingHold.BEHIND),
            3L to SpacingRingStand(4L, SpacingRingHold.BEHIND),
            4L to SpacingRingStand(5L, SpacingRingHold.BEHIND),
            5L to SpacingRingStand(3L, SpacingRingHold.BEHIND),
            2L to SpacingRingStand(3L, SpacingRingHold.BEHIND),
        )
        assertEquals(listOf(listOf(3L, 4L, 5L), listOf(7L, 9L)), SpacingRingEngine.spacingRings(stands2))
        assertEquals(emptyList<List<Long>>(), SpacingRingEngine.spacingRings(emptyMap()))
        assertFalse(SpacingRingHold.BEHIND.isOrderOnly)
        assertTrue(SpacingRingHold.PASSING.isOrderOnly)
        assertFalse(SpacingRingHold.ONCOMING_ON_TRACK.isOrderOnly)
        assertTrue(SpacingRingHold.ONCOMING_NEARER.isOrderOnly)
    }

    @Test
    fun spacingRingMatchesSwift644GoldenDigest() {
        val rng = Lcg(2152_06uL)
        val lines = ArrayList<String>()
        val holds = listOf(
            SpacingRingHold.BEHIND,
            SpacingRingHold.PASSING,
            SpacingRingHold.ONCOMING_ON_TRACK,
            SpacingRingHold.ONCOMING_NEARER,
        )
        lines += "ORDER_ONLY=" + holds.joinToString("") { if (it.isOrderOnly) "1" else "0" }

        for (w in 0 until 200) {
            val tc = rng.nextBool(1, 5)
            val hasRuns = rng.nextBool(4, 5)
            val count = if (w == 0) 1 else (2 + rng.nextInt(8))
            val trains = ArrayList<SpacingRingTrain>(count)
            val baseHeld = HashMap<Long, SpacingRingHeldUp?>()
            val waivedHeld = HashMap<Long, SpacingRingHeldUp?>()
            val reaches = HashMap<Long, Long>()

            for (i in 0 until count) {
                val tid = 1L + i
                val placed = rng.nextBool(9, 10)
                val rate = if (rng.nextBool(9, 10)) 100L else 0L
                val exec: SpacingRingExecution = if (rng.nextBool(9, 10)) {
                    SpacingRingExecution.TravellingToStop(1, 0L)
                } else {
                    SpacingRingExecution.WaitingAtStop(0, 0L)
                }
                trains += SpacingRingTrain(id = tid, isPlaced = placed, movementRate = rate, execution = exec)
                if (w == 0) {
                    baseHeld[tid] = SpacingRingHeldUp(0L, tid, SpacingRingHold.PASSING)
                    waivedHeld[tid] = null
                    reaches[tid] = 1_000L
                } else {
                    baseHeld[tid] = if (rng.nextBool(4, 5)) {
                        val clr = if (rng.nextBool(4, 5)) 0L else 50L
                        val by = 1L + rng.nextInt(count)
                        val why = holds[rng.nextInt(4)]
                        SpacingRingHeldUp(clr, by, why)
                    } else {
                        null
                    }
                    waivedHeld[tid] = when (rng.nextInt(3)) {
                        0 -> null
                        1 -> SpacingRingHeldUp(10L, 99L, SpacingRingHold.BEHIND)
                        else -> SpacingRingHeldUp(0L, 99L, SpacingRingHold.BEHIND)
                    }
                    reaches[tid] = if (rng.nextBool(4, 5)) 1_000L else 0L
                }
            }

            val world = SpacingRingWorld(isTrafficControlEnabled = tc, hasLineWithRuns = hasRuns, trains = trains)
            val ops = object : SpacingRingOps {
                override fun heldUp(train: SpacingRingTrain, within: Long, waiving: Long?): SpacingRingHeldUp? =
                    if (waiving != null) waivedHeld[train.id] else baseHeld[train.id]
            }

            val stands = SpacingRingEngine.spacingStands(world, ops)
            val rings = SpacingRingEngine.spacingRings(stands)
            val rel = SpacingRingEngine.releasesFromRings(world, stands, ops) { reaches[it.id] ?: 0L }
            val dl = SpacingRingEngine.spacingDeadlock(world, ops)

            val standStr = stands.keys.sorted().joinToString(",") { "$it->${stands.getValue(it).by}" }
            val ringStr = rings.joinToString(";") { it.joinToString("-") }
            val relStr = rel.keys.sorted().joinToString(",") { "$it!${rel.getValue(it)}" }
            val dlStr = dl.keys.sorted().joinToString(",") { "$it->${dl.getValue(it)}" }
            lines += "W$w:S[$standStr]R[$ringStr]W[$relStr]D[$dlStr]"
        }

        assertEquals(201, lines.size)
        assertEquals("W0:S[1->1]R[1]W[]D[1->1]", lines[1])
        assertEquals("99720be4c2f999c731ad8b0ec0722c499f6d0782b00d8cd6287bfa7f1c266ac3", sha256Lines(lines))
    }

    // endregion
}
