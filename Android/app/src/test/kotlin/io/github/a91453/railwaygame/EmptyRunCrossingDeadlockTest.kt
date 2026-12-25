package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.InterlockingDirection.BACKWARD
import io.github.a91453.railwaygame.InterlockingDirection.FORWARD
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2153: 1:1 Android Kotlin tests, compiled Swift 6.4.4 GameCore
 * golden parity scenes and randomized sweeps, Codable JSON parity, constant
 * checks, and comment/whitespace-stripped SHA-256 source locks for:
 *
 * 1. `Sources/GameCore/Railway/EmptyRunPlatforms.swift` ([EmptyRunPlatformsEngine])
 * 2. `Sources/GameCore/Railway/EmptyRunTurnBack.swift` ([EmptyRunTurnBackEngine])
 * 3. `Sources/GameCore/Railway/CrossingAtALoop.swift` ([CrossingAtALoopEngine])
 * 4. `Sources/GameCore/Railway/DeadlockRescue/DeadlockRescue.swift` ([DeadlockRescueEngine])
 * 5. `Sources/GameCore/Railway/DeadlockRescue/FollowingServiceChangingBerth.swift` ([FollowingServiceChangingBerthEngine])
 */
class EmptyRunCrossingDeadlockTest {
    private class SplitMix64(seed: Long) {
        private var state = seed.toULong()

        fun below(bound: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % bound.toULong()).toLong()
        }
    }

    private fun fnv1a(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun swiftRailway(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$path").readText()

    private fun stripCommentsAndWhitespace(text: String): String =
        text.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    /** Minimal deterministic Dijkstra pathfinder over [EmptyRunPlatNetwork] matching GameCore's shortest-path contract. */
    private fun shortestPath(
        network: EmptyRunPlatNetwork,
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>? = null,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        avoidingEdges: Set<Long> = emptySet(),
    ): EmptyRunPlatPath? {
        val goals = (eligible ?: network.berths(toStation, length).toSet())
            .filter { berth ->
                val edge = network.edge(berth.traversal.edge)
                edge != null && berth.offset in 0L..edge.length
            }
            .toSet()
        if (goals.isEmpty()) return null
        val startEdge = network.edge(from.traversal.edge) ?: return null
        if (from.offset !in 0L..startEdge.length) return null

        // Check same-edge berth ahead of offset first.
        var best: EmptyRunPlatPath? = null
        for (goal in goals) {
            if (goal.traversal == from.traversal && goal.offset >= from.offset) {
                val dist = goal.offset - from.offset
                val end = if (goal.offset == startEdge.length) null else goal.offset
                val candidate = EmptyRunPlatPath(emptyList(), end, dist)
                if (best == null || candidate.distance < best.distance) best = candidate
            }
        }
        if (best != null && best.distance == 0L) return best

        data class State(val traversal: InterlockingTraversal, val dist: Long, val traversals: List<InterlockingTraversal>)

        val bestDist = HashMap<InterlockingTraversal, Long>()
        val queue = ArrayDeque<State>()
        queue.add(State(from.traversal, startEdge.length - from.offset, emptyList()))

        while (queue.isNotEmpty()) {
            // Small graphs: extract min distance deterministically.
            var minIdx = 0
            for (i in 1 until queue.size) {
                if (queue[i].dist < queue[minIdx].dist) minIdx = i
            }
            val cur = queue.removeAt(minIdx)
            if (best != null && cur.dist >= best.distance) continue
            val curEdge = network.edge(cur.traversal.edge) ?: continue
            val endNode = network.node(curEdge.end(cur.traversal.direction)) ?: continue
            val exits = endNode.ends.firstOrNull { it.edge == cur.traversal.edge }?.exits.orEmpty()
            for (nextEdgeId in exits.sorted()) {
                if (nextEdgeId in avoidingEdges) continue
                val entry = network.networkEntry(cur.traversal, nextEdgeId) ?: continue
                val nextTrav = entry.first
                val nextLen = entry.second
                if (nextTrav in forbidden) continue
                val nextPath = cur.traversals + nextTrav
                for (goal in goals) {
                    if (goal.traversal == nextTrav) {
                        val totalDist = cur.dist + goal.offset
                        val end = if (goal.offset == nextLen) null else goal.offset
                        if (best == null || totalDist < best.distance) {
                            best = EmptyRunPlatPath(nextPath, end, totalDist)
                        }
                    }
                }
                val endDist = cur.dist + nextLen
                val prev = bestDist[nextTrav]
                if (prev == null || endDist < prev) {
                    bestDist[nextTrav] = endDist
                    queue.add(State(nextTrav, endDist, nextPath))
                }
            }
        }
        return best
    }

    private fun fmtBerths(berths: Set<EmptyRunPlatBerth>?): String {
        if (berths == null) return "nil"
        return berths.map {
            "${it.traversal.edge}${if (it.traversal.direction == FORWARD) "+" else "-"}@${it.offset}"
        }.sorted().joinToString(",")
    }

    // region Module 1: EmptyRunPlatformsEngine

    /** Exact Swift 6.4.4 `EmptyRunOwnPlatformsTests` Scene S1A (Rule 1 at M, Rule 2 at A, W/Depot/Express nil). */
    @Test
    fun emptyRunPlatformsMatchesSwiftSceneS1A() {
        // Edge lengths from compiled Swift S1A: 1:19456 2:10240 3:20506 4:20506 5:20506 6:20506 7:32832 8:26624 9:19483
        val edgeLengths = longArrayOf(0, 19_456, 10_240, 20_506, 20_506, 20_506, 20_506, 32_832, 26_624, 19_483)
        // Nodes: 1=start, 2=n, 3=j, 4=xm, 5=xa, 6=s, 7=lm1, 8=la, 9=lm2, 10=d
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(
                2,
                listOf(
                    InterlockingNodeEnd(1, listOf(2)),
                    InterlockingNodeEnd(9, listOf(2)),
                    InterlockingNodeEnd(2, listOf(1, 9)),
                ),
            ),
            InterlockingNode(
                3,
                listOf(
                    InterlockingNodeEnd(2, listOf(3, 5)),
                    InterlockingNodeEnd(3, listOf(2)),
                    InterlockingNodeEnd(5, listOf(2)),
                ),
            ),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, listOf(4)), InterlockingNodeEnd(4, listOf(3)))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, emptyList()))),
            InterlockingNode(
                6,
                listOf(
                    InterlockingNodeEnd(5, listOf(6, 8)),
                    InterlockingNodeEnd(6, listOf(5)),
                    InterlockingNodeEnd(8, listOf(5)),
                ),
            ),
            InterlockingNode(7, listOf(InterlockingNodeEnd(6, listOf(7)), InterlockingNodeEnd(7, listOf(6)))),
            InterlockingNode(8, listOf(InterlockingNodeEnd(7, emptyList()))),
            InterlockingNode(9, listOf(InterlockingNodeEnd(8, emptyList()))),
            InterlockingNode(10, listOf(InterlockingNodeEnd(9, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, edgeLengths[1]),
            InterlockingEdge(2, 2, 3, edgeLengths[2]),
            InterlockingEdge(3, 3, 4, edgeLengths[3]),
            InterlockingEdge(4, 4, 5, edgeLengths[4]),
            InterlockingEdge(5, 3, 6, edgeLengths[5]),
            InterlockingEdge(6, 6, 7, edgeLengths[6]),
            InterlockingEdge(7, 7, 8, edgeLengths[7]),
            InterlockingEdge(8, 6, 9, edgeLengths[8]),
            InterlockingEdge(9, 10, 2, edgeLengths[9]),
        )
        // Stations: W=1, M=2, A=3, Depot=4
        fun plat(station: Long, edge: Int): EmptyRunPlatPlatform {
            val len = edgeLengths[edge]
            val (from, to) = if (edge == 9) 1_024L to 9_216L else (len - 10_240L) to (len - 2_048L)
            return EmptyRunPlatPlatform(station, edge.toLong(), from, to)
        }
        val p1 = plat(1, 1)
        val p3 = plat(2, 3)
        val p6 = plat(2, 6)
        val p8 = plat(2, 8)
        val p4 = plat(3, 4)
        val p7 = plat(3, 7)
        val p9 = plat(4, 9)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(p1, p3, p6, p8, p4, p7, p9))
        val local = EmptyRunPlatLine(
            id = 1,
            stops = listOf(3, 2, 1), // [A, M, W]
            routePreferences = listOf(
                EmptyRunPlatRoutePreference(from = 0, to = 1, platform = p6, alternates = listOf(p8)),
                EmptyRunPlatRoutePreference(from = 2, to = 1, platform = p6, alternates = listOf(p8)),
                EmptyRunPlatRoutePreference(from = 1, to = 0, platform = p7),
            ),
            trains = listOf(1),
            runs = listOf(
                EmptyRunPlatLineRun(
                    from = 0,
                    to = 2,
                    times = listOf(0, 1, 2).map { EmptyRunPlatRunTime((610L + it * 10L) * 60L, (610L + it * 10L) * 60L) },
                ),
            ),
            runDays = listOf(null),
        )
        val express = EmptyRunPlatLine(
            id = 2,
            stops = listOf(3, 2, 1),
            runs = listOf(
                EmptyRunPlatLineRun(
                    from = 0,
                    to = 2,
                    times = listOf(0, 1, 2).map { EmptyRunPlatRunTime((1_380L + it * 10L) * 60L, (1_380L + it * 10L) * 60L) },
                ),
            ),
            runDays = listOf(null),
        )
        val t1 = EmptyRunPlatTrain(
            id = 1,
            length = 1_024,
            position = EmptyRunPlatPosition(InterlockingTraversal(9, FORWARD), p9.end),
            movementRate = 4_096,
            movementEnd = p9.end,
        )
        val world = EmptyRunPlatWorld(
            network = network,
            stationIsDepot = mapOf(1L to false, 2L to false, 3L to false, 4L to true),
            lines = listOf(local, express),
            trains = listOf(t1),
            now = GameTime(590L * 60L),
            isTrafficControlEnabled = true,
        )
        val ctx = object : EmptyRunPlatContext {
            override fun path(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                keepingLeft: Boolean,
                memo: EmptyRunPlatMemo,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, eligible)

            override fun oneWayAgainst(line: EmptyRunPlatLine, length: Long): Set<InterlockingTraversal> = emptySet()

            override fun trafficPath(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                forbidden: Set<InterlockingTraversal>,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, eligible, forbidden)

            override fun platformList(train: EmptyRunPlatTrain, stop: Int, memo: EmptyRunPlatMemo): List<EmptyRunPlatPlatform>? = null

            override fun rerouted(candidate: EmptyRunPlatTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): EmptyRunPlatTrain =
                candidate.copy(movementEdges = along.traversals.map { it.edge }, movementEnd = along.end, movementCursor = 0)
        }

        val memo = EmptyRunPlatMemo()
        // Exact Swift 6.4.4 golden answers:
        assertEquals("6+@18458,6-@10240,8+@24576,8-@10240", fmtBerths(EmptyRunPlatformsEngine.ownBerths(world, local, 2, 0, null, memo, ctx)))
        assertEquals("7+@30784,7-@10240", fmtBerths(EmptyRunPlatformsEngine.ownBerths(world, local, 3, 0, null, memo, ctx)))
        assertEquals("nil", fmtBerths(EmptyRunPlatformsEngine.ownBerths(world, local, 1, 0, null, memo, ctx)))
        assertEquals("nil", fmtBerths(EmptyRunPlatformsEngine.ownBerths(world, local, 4, 0, null, memo, ctx)))
        assertEquals("nil", fmtBerths(EmptyRunPlatformsEngine.ownBerths(world, express, 3, 0, null, memo, ctx)))
        val bb = EmptyRunPlatformsEngine.berthBound(network, t1)!!
        assertEquals("9+@9216", "${bb.traversal.edge}+@${bb.offset}")

        // keptToOwnBerths & endsAtOwnBerth & berthEndingAt
        val ownA = EmptyRunPlatformsEngine.ownBerths(world, local, 3, 1_024, null, memo, ctx)!!
        val startPos = t1.position!!
        val toWrong = shortestPath(network, startPos, 3, 1_024, setOf(EmptyRunPlatBerth(InterlockingTraversal(4, FORWARD), p4.end)))!!
        assertFalse(EmptyRunPlatformsEngine.endsAtOwnBerth(network, toWrong, startPos, ownA))
        assertTrue(EmptyRunPlatformsEngine.endsAtOwnBerth(network, toWrong, startPos, null))
        val kept = EmptyRunPlatformsEngine.keptToOwnBerths(world, toWrong, startPos, 3, t1, ownA, memo, ctx)
        assertTrue(EmptyRunPlatformsEngine.endsAtOwnBerth(network, kept, startPos, ownA))
        assertEquals(7L, EmptyRunPlatformsEngine.berthEndingAt(network, kept, startPos.traversal)?.traversal?.edge)
    }

    /** Decision 1398: two platforms on one edge (`ownDepartures` platform-by-platform, `berthBound` edge cases). */
    @Test
    fun emptyRunPlatformsTriesEachOwnPlatformOnSharedEdgeAndChecksBerthBound() {
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2, 3)), InterlockingNodeEnd(2, listOf(1)), InterlockingNodeEnd(3, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, emptyList()))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 10_000),
            InterlockingEdge(2, 2, 3, 20_000),
            InterlockingEdge(3, 2, 4, 20_000),
        )
        val pA = EmptyRunPlatPlatform(1, 1, 1_024, 3_072)
        val pNear = EmptyRunPlatPlatform(2, 2, 1_024, 3_072)
        val pFar = EmptyRunPlatPlatform(2, 2, 9_216, 11_264)
        val pOther = EmptyRunPlatPlatform(2, 3, 9_216, 11_264)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(pA, pNear, pFar, pOther))

        fun buildWorld(ownNear: Boolean): EmptyRunPlatWorld {
            val pref = if (ownNear) {
                EmptyRunPlatRoutePreference(0, 1, platform = pNear, alternates = listOf(pFar))
            } else {
                EmptyRunPlatRoutePreference(0, 1, platform = pFar, alternates = listOf(pOther))
            }
            val line = EmptyRunPlatLine(
                id = 1,
                stops = listOf(1, 2),
                routePreferences = listOf(pref),
                trains = listOf(1),
                runs = listOf(EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(82_800, 82_800), EmptyRunPlatRunTime(83_400, 83_400)))),
                runDays = listOf(null),
            )
            val train = EmptyRunPlatTrain(
                id = 1,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072),
                movementRate = 1_024,
                movementEdges = listOf(2),
                movementEnd = pNear.end,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(2, GameTime(600), GameTime(600)),
                ),
                execution = EmptyRunPlatExecution.TravellingToStop(1),
                isDeadheading = true,
            )
            return EmptyRunPlatWorld(network, mapOf(1L to false, 2L to false), listOf(line), listOf(train), GameTime(0), true)
        }

        val ctx = object : EmptyRunPlatContext {
            override fun path(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                keepingLeft: Boolean,
                memo: EmptyRunPlatMemo,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, eligible)

            override fun oneWayAgainst(line: EmptyRunPlatLine, length: Long): Set<InterlockingTraversal> = emptySet()

            override fun trafficPath(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                forbidden: Set<InterlockingTraversal>,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, eligible, forbidden)

            override fun platformList(train: EmptyRunPlatTrain, stop: Int, memo: EmptyRunPlatMemo): List<EmptyRunPlatPlatform>? = null

            override fun rerouted(candidate: EmptyRunPlatTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): EmptyRunPlatTrain =
                candidate.copy(movementEdges = along.traversals.map { it.edge }, movementEnd = along.end, movementCursor = 0)
        }

        // ownNear = false: bound for `near` (not own!) -> tried `far` then `other`, NEVER as bound.
        val w1 = buildWorld(ownNear = false)
        val memo1 = EmptyRunPlatMemo()
        val astray = w1.trains[0]
        assertEquals(EmptyRunPlatBerth(InterlockingTraversal(2, FORWARD), pNear.end), EmptyRunPlatformsEngine.berthBound(network, astray))
        val tried1 = EmptyRunPlatformsEngine.ownDepartures(w1, astray, 1, 0, memo1, ctx)!!
        assertEquals(listOf(2L, 3L), tried1.map { it.movementEdges.last() })
        assertEquals(listOf(pFar.end, pOther.end), tried1.map { it.movementEnd })

        // Bound for `far` (own): kept first, then `other`.
        val right = astray.copy(movementEnd = pFar.end)
        val triedRight = EmptyRunPlatformsEngine.ownDepartures(w1, right, 1, 0, memo1, ctx)!!
        assertEquals(right, triedRight.first())
        assertEquals(listOf(pFar.end, pOther.end), triedRight.map { it.movementEnd })
        assertNull(EmptyRunPlatformsEngine.ownDepartures(w1, right.copy(isDeadheading = false), 1, 0, memo1, ctx))

        // ownNear = true: two own platforms along one edge -> both tried in order!
        val w2 = buildWorld(ownNear = true)
        val memo2 = EmptyRunPlatMemo()
        val tried2 = EmptyRunPlatformsEngine.ownDepartures(w2, w2.trains[0], 1, 0, memo2, ctx)!!
        assertEquals(listOf(pNear.end, pFar.end), tried2.map { it.movementEnd })

        // berthBound edge cases: to end of edge, broken path, unplaced.
        val toEnd = astray.copy(movementEnd = null)
        assertEquals(EmptyRunPlatBerth(InterlockingTraversal(2, FORWARD), 20_000L), EmptyRunPlatformsEngine.berthBound(network, toEnd))
        assertNull(EmptyRunPlatformsEngine.berthBound(network, astray.copy(movementEdges = listOf(99))))
        assertNull(EmptyRunPlatformsEngine.berthBound(network, astray.copy(position = null)))
    }

    /** Decision 1398: `keepsClear`, lane narrowing intersection, and `ownWay` with `oneWayAgainst` memoization. */
    @Test
    fun emptyRunPlatformsKeepsClearAndOneWayAgainstMemo() {
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()), InterlockingNodeEnd(2, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, emptyList()), InterlockingNodeEnd(2, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 10_000),
            InterlockingEdge(2, 1, 2, 10_000),
        )
        val p1 = EmptyRunPlatPlatform(1, 1, 1_000, 4_000)
        val p2 = EmptyRunPlatPlatform(1, 2, 1_000, 4_000)
        val p1B = EmptyRunPlatPlatform(2, 1, 6_000, 9_000)
        val p2B = EmptyRunPlatPlatform(2, 2, 6_000, 9_000)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(p1, p2, p1B, p2B))
        val line = EmptyRunPlatLine(
            id = 1,
            stops = listOf(1, 2),
            routePreferences = listOf(
                EmptyRunPlatRoutePreference(0, 1, platform = p1B, alternates = listOf(p1B), lane = EmptyRunPlatLane.LOCAL),
            ),
            trains = listOf(1, 2),
            runs = listOf(
                EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(600, 600), EmptyRunPlatRunTime(900, 900)), lane = EmptyRunPlatLane.LOCAL),
                EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(780, 780), EmptyRunPlatRunTime(1_080, 1_080)), lane = EmptyRunPlatLane.EXPRESS),
            ),
            runDays = listOf(null, null),
        )
        val t1 = EmptyRunPlatTrain(
            id = 1,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 4_000),
            movementRate = 1_024,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(60)),
                EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1),
            isDeadheading = false,
        )
        val world = EmptyRunPlatWorld(network, mapOf(1L to false, 2L to false), listOf(line), listOf(t1), GameTime(0), true)
        val ownEdge1 = setOf(
            EmptyRunPlatBerth(InterlockingTraversal(1, FORWARD), p1B.end),
            EmptyRunPlatBerth(InterlockingTraversal(1, BACKWARD), 10_000L - p1B.start),
        )
        var againstCalls = 0
        val ctx = object : EmptyRunPlatContext {
            override fun path(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                keepingLeft: Boolean,
                memo: EmptyRunPlatMemo,
            ): EmptyRunPlatPath? = EmptyRunPlatPath(listOf(InterlockingTraversal(1, FORWARD)), p1B.end, 5_000)

            override fun oneWayAgainst(line: EmptyRunPlatLine, length: Long): Set<InterlockingTraversal> {
                againstCalls += 1
                return setOf(InterlockingTraversal(1, BACKWARD))
            }

            override fun trafficPath(
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                eligible: Set<EmptyRunPlatBerth>,
                forbidden: Set<InterlockingTraversal>,
            ): EmptyRunPlatPath? = EmptyRunPlatPath(listOf(InterlockingTraversal(1, FORWARD)), p1B.end, 5_500)

            override fun platformList(train: EmptyRunPlatTrain, stop: Int, memo: EmptyRunPlatMemo): List<EmptyRunPlatPlatform>? =
                listOf(p2B)

            override fun rerouted(candidate: EmptyRunPlatTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): EmptyRunPlatTrain = candidate
        }
        val memo = EmptyRunPlatMemo()
        // Service bound for p2B keeps clear of ownEdge1; with null own -> false; traffic control off -> false.
        assertTrue(EmptyRunPlatformsEngine.keepsClear(world, t1, ownEdge1, 2, memo, ctx))
        assertFalse(EmptyRunPlatformsEngine.keepsClear(world, t1, null, 2, memo, ctx))
        assertFalse(EmptyRunPlatformsEngine.keepsClear(world.copy(isTrafficControlEnabled = false), t1, ownEdge1, 2, memo, ctx))

        // ownWay caches both oneWayAgainst and trafficPath query.
        val pos = t1.position!!
        val wPath1 = EmptyRunPlatformsEngine.ownWay(world, pos, 2, t1, ownEdge1, memo, ctx)
        val wPath2 = EmptyRunPlatformsEngine.ownWay(world, pos, 2, t1, ownEdge1, memo, ctx)
        assertEquals(5_500L, wPath1?.distance)
        assertEquals(wPath1, wPath2)
        assertEquals(1, againstCalls)
    }

    /** 300-case randomized sweep matching compiled Swift 6.4.4 `emptyRunLane`, `hasLanes`, `preferences` and `lateness`. */
    @Test
    fun emptyRunLaneSweepMatchesSwift644() {
        val rng = SplitMix64(2153_01L)
        val nodes = (1L..5L).map { id ->
            val ends = buildList {
                if (id > 1L) add(InterlockingNodeEnd(id - 1L, if (id < 5L) listOf(id) else emptyList()))
                if (id < 5L) add(InterlockingNodeEnd(id, if (id > 1L) listOf(id - 1L) else emptyList()))
            }
            InterlockingNode(id, ends)
        }
        val edges = (1L..4L).map { InterlockingEdge(it, it, it + 1L, 16_384L) }
        val platforms = (1L..4L).map { EmptyRunPlatPlatform(it, it, 2_048L, 10_240L) }
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
        val p2 = platforms[1]
        val p3 = platforms[2]
        val p4 = platforms[3]
        val stationMap = mapOf(1L to false, 2L to false, 3L to false, 4L to false)
        val dummyCtx = object : EmptyRunPlatContext {
            override fun path(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, eligible: Set<EmptyRunPlatBerth>,
                keepingLeft: Boolean, memo: EmptyRunPlatMemo,
            ): EmptyRunPlatPath? = null

            override fun oneWayAgainst(line: EmptyRunPlatLine, length: Long): Set<InterlockingTraversal> = emptySet()

            override fun trafficPath(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, eligible: Set<EmptyRunPlatBerth>,
                forbidden: Set<InterlockingTraversal>,
            ): EmptyRunPlatPath? = null

            override fun platformList(train: EmptyRunPlatTrain, stop: Int, memo: EmptyRunPlatMemo): List<EmptyRunPlatPlatform>? = null

            override fun rerouted(candidate: EmptyRunPlatTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): EmptyRunPlatTrain = candidate
        }

        val linesOut = ArrayList<String>(300)
        val laneCounts = intArrayOf(0, 0, 0)
        for (k in 0 until 300) {
            val nowSec = rng.below(10L * 86_400L)
            val tc = rng.below(2L) == 1L
            val runCount = (1L + rng.below(6L)).toInt()
            val runs = ArrayList<EmptyRunPlatLineRun>(runCount)
            val runDays = ArrayList<Long?>(runCount)
            for (r in 0 until runCount) {
                val fromStop = rng.below(2L).toInt()
                val toStop = 3
                val express = rng.below(2L) == 1L
                val passes = if (express && fromStop == 0) listOf(2) else emptyList()
                val laneRoll = rng.below(3L)
                val lane = when (laneRoll) {
                    0L -> null
                    1L -> EmptyRunPlatLane.LOCAL
                    else -> EmptyRunPlatLane.EXPRESS
                }
                val dep0 = rng.below(86_400L)
                val callsCount = (toStop - fromStop + 1) - passes.size
                val times = (0 until callsCount).map { c ->
                    val t = dep0 + c.toLong() * 300L
                    EmptyRunPlatRunTime(t, t + 30L)
                }
                val days = if (rng.below(3L) == 0L) (1L + rng.below(127L)).toInt() else EmptyRunPlatLineRun.EVERY_DAY
                runs.add(EmptyRunPlatLineRun(fromStop, toStop, times, days = days, passes = passes, lane = lane))
                val rdRoll = rng.below(5L)
                val today = GameTime.floorDivide(nowSec, GameTime.SECONDS_PER_DAY)
                val rd = if (rdRoll < 3L) null else today - 1L + (rdRoll - 3L)
                runDays.add(rd)
            }
            val runHours = if (rng.below(3L) == 0L) {
                val hFirst = rng.below(43_200L)
                val hLast = hFirst + rng.below(43_200L)
                EmptyRunPlatRunHours(hFirst, hLast)
            } else {
                null
            }
            val hasLanedPref = rng.below(5L) != 0L
            val prefs = mutableListOf(
                EmptyRunPlatRoutePreference(0, 1, platform = p2, lane = if (hasLanedPref) EmptyRunPlatLane.LOCAL else null),
                EmptyRunPlatRoutePreference(1, 2, platform = p3, lane = null),
                EmptyRunPlatRoutePreference(1, 3, platform = p4, lane = if (hasLanedPref) EmptyRunPlatLane.EXPRESS else null),
            )
            if (rng.below(2L) == 1L) {
                prefs.add(EmptyRunPlatRoutePreference(0, 1, platform = p2, lane = if (hasLanedPref) EmptyRunPlatLane.EXPRESS else null))
            }
            val targetStop = rng.below(2L).toInt()
            val targetStation = targetStop.toLong() + 1L
            val askTrainIdx = rng.below(4L).toInt()

            val trains = (0 until 4).map { tIdx ->
                val mode = rng.below(5L)
                val edge = (if (mode == 0L) targetStop else (tIdx + 1) % 4).toLong() + 1L
                val pos = EmptyRunPlatPosition(InterlockingTraversal(edge, FORWARD), 10_240L)
                when (mode) {
                    2L -> {
                        val arr = nowSec - 600L + rng.below(72_000L)
                        EmptyRunPlatTrain(
                            id = tIdx.toLong() + 1L,
                            position = pos,
                            movementRate = 1_024L,
                            movementEnd = 10_240L,
                            timetable = listOf(
                                EmptyRunPlatScheduledStop(4L, GameTime(nowSec - 1_200L), GameTime(nowSec - 1_100L)),
                                EmptyRunPlatScheduledStop(targetStation, GameTime(arr), GameTime(arr)),
                            ),
                            execution = EmptyRunPlatExecution.TravellingToStop(1),
                            isDeadheading = true,
                        )
                    }
                    3L -> {
                        val arr = nowSec - 600L + rng.below(72_000L)
                        val actualDep = nowSec - 1_100L + rng.below(1_200L)
                        EmptyRunPlatTrain(
                            id = tIdx.toLong() + 1L,
                            position = pos,
                            movementRate = 1_024L,
                            movementEnd = 10_240L,
                            timetable = listOf(
                                EmptyRunPlatScheduledStop(4L, GameTime(nowSec - 1_200L), GameTime(nowSec - 1_100L)),
                                EmptyRunPlatScheduledStop(targetStation, GameTime(arr), GameTime(arr)),
                            ),
                            execution = EmptyRunPlatExecution.TravellingToStop(1),
                            times = EmptyRunPlatServiceTimes(GameTime(nowSec - 1_200L), departure = GameTime(actualDep)),
                        )
                    }
                    4L -> EmptyRunPlatTrain(
                        id = tIdx.toLong() + 1L,
                        position = pos,
                        movementRate = 0L,
                        movementEnd = 10_240L,
                    )
                    else -> EmptyRunPlatTrain(
                        id = tIdx.toLong() + 1L,
                        position = pos,
                        movementRate = 1_024L,
                        movementEnd = 10_240L,
                    )
                }
            }
            val line = EmptyRunPlatLine(
                id = 1L,
                stops = listOf(1L, 2L, 3L, 4L),
                routePreferences = prefs,
                trains = listOf(1L, 2L, 3L, 4L),
                runs = runs,
                runDays = runDays,
                runHours = runHours,
            )
            val world = EmptyRunPlatWorld(network, stationMap, listOf(line), trains, GameTime(nowSec), tc)
            val memo = EmptyRunPlatMemo()
            val hl = EmptyRunPlatformsEngine.hasLanes(line, memo)
            val res = EmptyRunPlatformsEngine.emptyRunLane(world, trains[askTrainIdx], line, targetStation, memo, dummyCtx)
            val prefL = EmptyRunPlatformsEngine.preferences(line.routePreferences, line, EmptyRunPlatLane.LOCAL)
                .joinToString(",") { "${it.from}>${it.to}:${it.lane?.rawValue ?: "-"}" }
            val prefE = EmptyRunPlatformsEngine.preferences(line.routePreferences, line, EmptyRunPlatLane.EXPRESS)
                .joinToString(",") { "${it.from}>${it.to}:${it.lane?.rawValue ?: "-"}" }
            val lateStr = trains.joinToString(",") { EmptyRunPlatformsEngine.lateness(it, world.now)?.toString() ?: "n" }
            when (res) {
                null -> laneCounts[0] += 1
                EmptyRunPlatLane.LOCAL -> laneCounts[1] += 1
                EmptyRunPlatLane.EXPRESS -> laneCounts[2] += 1
            }
            linesOut.add("$k|$hl|${res?.rawValue ?: "nil"}|$prefL|$prefE|$lateStr")
        }
        assertEquals(listOf(251, 14, 35), laneCounts.toList())
        assertEquals("381bd89b67d11162", fnv1a(linesOut.joinToString("\n") + "\n"))
    }

    // endregion

    // region Module 2: EmptyRunTurnBackEngine

    /** Exact Swift 6.4.4 `EmptyRunTurnBackTests` Scene S2A (B -> M! -> Depot and Depot -> M! -> B). */
    @Test
    fun emptyRunTurnBackMatchesSwiftSceneS2A() {
        // Edge lengths from compiled Swift S2A: 1:49152 2:128000 3:40960 4:16416 5:16416 6:16384
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(
                2, // J: e1(west) and e4(depot) merge into e2(east)
                listOf(
                    InterlockingNodeEnd(1, listOf(2)),
                    InterlockingNodeEnd(4, listOf(2)),
                    InterlockingNodeEnd(2, listOf(1, 4)),
                ),
            ),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(3, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5)), InterlockingNodeEnd(5, listOf(4)))),
            InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))),
            InterlockingNode(7, listOf(InterlockingNodeEnd(6, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 49_152),
            InterlockingEdge(2, 2, 3, 128_000),
            InterlockingEdge(3, 3, 4, 40_960),
            InterlockingEdge(4, 5, 2, 16_416),
            InterlockingEdge(5, 6, 5, 16_416),
            InterlockingEdge(6, 6, 7, 16_384),
        )
        // Stations: B=1, M=2, C=3, Depot=4
        val pB = EmptyRunPlatPlatform(1, 1, 1_024, 9_216)
        val pM = EmptyRunPlatPlatform(2, 2, 25_600, 33_792)
        val pC = EmptyRunPlatPlatform(3, 3, 40_960 - 10_240, 40_960 - 2_048)
        val pD = EmptyRunPlatPlatform(4, 6, 16_384 - 10_240, 16_384 - 2_048)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(pB, pM, pC, pD))
        val line = EmptyTurnBackLine(id = 1, stops = listOf(1, 2, 3), depots = listOf(4), trains = listOf(1), hasRuns = true)
        val tB = EmptyTurnBackTrain(
            id = 1,
            length = 1_024,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 9_216),
            movementRate = 256,
            movementEnd = 9_216,
        )
        val world = EmptyTurnBackWorld(
            network = network,
            stationIsDepot = mapOf(1L to false, 2L to false, 3L to false, 4L to true),
            lines = listOf(line),
            trains = listOf(tB),
            now = GameTime(600L * 60L),
            isTrafficControlEnabled = true,
        )
        // Exact Swift S2A leg planned seconds by distance:
        // B->M (first=73728): 95s, M->Depot (second=80944): 98s -> onward = 42 + 98 = 140s
        // Depot->M (first=80944): 98s, M->B (second=73728 + 1024): 99s -> onward = 42 + 99 = 141s
        fun s2aSeconds(from: EmptyRunPlatPlacement, path: EmptyRunPlatPath): Long = when {
            from.position.traversal.edge == 1L && path.traversals.lastOrNull()?.edge == 2L -> 95L
            from.position.traversal.edge == 2L && path.traversals.lastOrNull()?.edge == 6L -> 98L
            from.position.traversal.edge == 6L && path.traversals.lastOrNull()?.edge == 2L -> 98L
            from.position.traversal.edge == 2L && path.traversals.lastOrNull()?.edge == 1L -> 99L
            else -> 200L
        }
        val ctx = object : EmptyTurnBackContext {
            override fun path(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, eligible: Set<EmptyRunPlatBerth>?,
                keepingLeft: Boolean, memo: EmptyTurnBackMemo,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, eligible)

            override fun plannedSeconds(from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: EmptyTurnBackLine): Long =
                s2aSeconds(from, along)

            override fun freeEndBerths(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo): List<EmptyRunPlatBerth> =
                network.berths(station, train.length)

            override fun firstDeparture(train: EmptyTurnBackTrain, trip: EmptyTurnBackTrip, stops: List<Long>): EmptyTurnBackTrain? =
                trip.deadheadTimetable(world.now)?.let { tt ->
                    train.copy(timetable = tt, execution = EmptyRunPlatExecution.TravellingToStop(1), isDeadheading = true)
                }

            override fun emptyRun(line: EmptyTurnBackLine, train: EmptyTurnBackTrain, to: List<Long>, memo: EmptyTurnBackMemo): EmptyTurnBackTrip? {
                val pos = train.position ?: return null
                val here = network.stationsStoppedAt(train.position, train.remainingEdges, train.movementEnd).firstOrNull() ?: return null
                for (target in to) {
                    val p = shortestPath(network, pos, target, train.length) ?: continue
                    return EmptyTurnBackTrip(false, pos, EmptyTurnBackDeadheadRun(here, target, 99L))
                }
                return null
            }

            override fun pendingRunStarts(line: EmptyTurnBackLine, station: Long, memo: EmptyTurnBackMemo): List<Long> =
                if (station == 1L) listOf(690L * 60L) else emptyList()
        }

        val memo = EmptyTurnBackMemo()
        // Exact Swift 6.4.4 golden answers:
        assertEquals("2+@33792", fmtBerths(EmptyRunTurnBackEngine.turnBackBerths(world, 2, listOf(4), 1_024, memo, ctx)))
        assertEquals(0, EmptyRunTurnBackEngine.turnBackBerths(world, 1, listOf(4), 1_024, memo, ctx).size)

        val toDepot = EmptyRunTurnBackEngine.turnBackRun(world, line, tB, listOf(4), memo, ctx)!!
        val rd = toDepot.deadhead!!
        assertEquals(1L, rd.from)
        assertEquals(2L, rd.to)
        assertEquals(4L, rd.bound)
        assertFalse(toDepot.turnsFirst)
        assertEquals(95L, rd.seconds)
        assertEquals(140L, rd.onward)
        assertTrue(rd.turnsBack)
        assertEquals(6L, EmptyRunTurnBackEngine.lead(rd))

        val entry = EmptyRunTurnBackEngine.turnBackDepotEntry(world, line, 0, memo, ctx)!!
        assertNotNull(entry.leaving)
        assertEquals(1, EmptyRunTurnBackEngine.depotSidingsLeft(world, 4, tB, memo, ctx))

        // Leaving train keeps to turn-back berths at M; turnsBack & isTurningBack & yard exclusion!
        val leaving = entry.leaving!!
        assertTrue(EmptyRunTurnBackEngine.turnsBack(leaving))
        assertTrue(EmptyRunTurnBackEngine.isTurningBack(world, leaving, line, outOfDepot = false))
        assertFalse(EmptyRunTurnBackEngine.isTurningBack(world, leaving, line, outOfDepot = true))
        assertEquals(
            "2+@33792",
            fmtBerths(EmptyRunTurnBackEngine.turnBackBerths(world, leaving, 0, 2, tB.position!!, memo, ctx)),
        )
        // Decision 1994: run turning back inside depot (4 -> 4) is excluded from isTurningBack!
        val yardRun = leaving.copy(
            timetable = listOf(
                EmptyRunPlatScheduledStop(4, GameTime(0), GameTime(42)),
                EmptyRunPlatScheduledStop(4, GameTime(100), GameTime(100), reverses = true),
            ),
        )
        assertEquals(4L, EmptyRunTurnBackEngine.yardOfRun(world, yardRun))
        assertFalse(EmptyRunTurnBackEngine.isTurningBack(world, yardRun, line, outOfDepot = true))

        // Out of depot for B:
        val tD = tB.copy(position = EmptyRunPlatPosition(InterlockingTraversal(6, FORWARD), pD.end), movementEnd = pD.end)
        val wOut = world.copy(trains = listOf(tD))
        val outTrip = EmptyRunTurnBackEngine.turnBackRun(wOut, line, tD, listOf(1), memo, ctx)!!
        val ro = outTrip.deadhead!!
        assertEquals(4L, ro.from)
        assertEquals(2L, ro.to)
        assertEquals(1L, ro.bound)
        assertTrue(outTrip.turnsFirst)
        assertEquals(98L, ro.seconds)
        assertEquals(141L, ro.onward)

        val pullOut = EmptyRunTurnBackEngine.turnBackPullOut(wOut, line, 1, listOf(690L * 60L), emptyList(), memo, ctx)!!
        assertEquals(0, pullOut.index)
        assertEquals(listOf(360L), EmptyRunTurnBackEngine.turnBackLeads(wOut, line, 1, memo, ctx))

        // Out-of-depot turnback berths for leaving depot -> M: after turning round (`turnsFirst == true`),
        // C is directly reachable while B is behind the points, so only B is targeted (`2+@33792`).
        val leavingOut = outTrip.deadheadTimetable(wOut.now)!!.let { tt ->
            tD.copy(timetable = tt, execution = EmptyRunPlatExecution.TravellingToStop(1), isDeadheading = true)
        }
        val turnedOutStart = network.turnedRound(tD.placement!!).position
        assertEquals(
            "2+@33792",
            fmtBerths(EmptyRunTurnBackEngine.turnBackBerths(wOut, leavingOut, 0, 2, turnedOutStart, memo, ctx)),
        )

        // Train standing at M after turning back out of depot is wanted for run from B at 11:30 (690m), within 2h lookahead from 10:00 (600m)!
        val stoodAtM = leavingOut.copy(
            position = EmptyRunPlatPosition(InterlockingTraversal(2, BACKWARD), 128_000L - pM.start),
            movementEnd = 128_000L - pM.start,
            execution = null,
            isDeadheading = false,
        )
        val wAtM = wOut.copy(trains = listOf(stoodAtM))
        assertTrue(EmptyRunTurnBackEngine.turnedBackForARun(wAtM, line, 0, memo, ctx))
        assertFalse(EmptyRunTurnBackEngine.turnedBackForARun(wAtM.copy(now = GameTime(0L)), line, 0, memo, ctx))

        // Deadhead timetable overflow returns null.
        assertNull(toDepot.deadheadTimetable(GameTime(Long.MAX_VALUE)))
    }

    /** Tests tandem/yard sidings override, boxed-in skip, inside-siding skip, and coming-train berth cap. */
    @Test
    fun emptyRunTurnBackHandlesDepotOccupancyBoxedInAndYardOverrides() {
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, emptyList()))),
        )
        val edges = listOf(InterlockingEdge(1, 1, 2, 10_000), InterlockingEdge(2, 2, 3, 10_000))
        val p1 = EmptyRunPlatPlatform(1, 1, 1_000, 5_000)
        val pD = EmptyRunPlatPlatform(2, 2, 1_000, 5_000)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(p1, pD))
        val line = EmptyTurnBackLine(id = 1, stops = listOf(1), depots = listOf(2), trains = listOf(1, 2), hasRuns = true)
        val t1 = EmptyTurnBackTrain(1, 1_000, EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_000), movementRate = 1_000, movementEnd = 5_000)
        val t2 = EmptyTurnBackTrain(
            2, 1_000, EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 2_000), movementRate = 1_000,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(42)),
                EmptyRunPlatScheduledStop(2, GameTime(200), GameTime(200)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1),
        )
        val world = EmptyTurnBackWorld(network, mapOf(1L to false, 2L to true), listOf(line), listOf(t1, t2), GameTime(0), true)
        val memo = EmptyTurnBackMemo()
        val stdCtx = object : EmptyTurnBackContext {
            override fun path(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, eligible: Set<EmptyRunPlatBerth>?,
                keepingLeft: Boolean, memo: EmptyTurnBackMemo,
            ): EmptyRunPlatPath? = null

            override fun plannedSeconds(from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: EmptyTurnBackLine): Long? = null
            override fun freeEndBerths(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo): List<EmptyRunPlatBerth> = emptyList()
            override fun firstDeparture(train: EmptyTurnBackTrain, trip: EmptyTurnBackTrip, stops: List<Long>): EmptyTurnBackTrain? = null
            override fun emptyRun(line: EmptyTurnBackLine, train: EmptyTurnBackTrain, to: List<Long>, memo: EmptyTurnBackMemo): EmptyTurnBackTrip? = null
        }
        // Standard: 1 siding, 0 taken, 1 coming -> 0 left.
        assertEquals(0, EmptyRunTurnBackEngine.depotSidingsLeft(world, 2, t1, memo, stdCtx))
        // Tandem override takes precedence over standard, yard override takes precedence over tandem.
        val tandemCtx = object : EmptyTurnBackContext by stdCtx {
            override fun tandemSidingsLeft(station: Long, train: EmptyTurnBackTrain): Int = 2
        }
        assertEquals(2, EmptyRunTurnBackEngine.depotSidingsLeft(world, 2, t1, memo, tandemCtx))
        val yardCtx = object : EmptyTurnBackContext by tandemCtx {
            override fun yardSidingsLeft(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo): Int = 5
        }
        assertEquals(5, EmptyRunTurnBackEngine.depotSidingsLeft(world, 2, t1, memo, yardCtx))
    }

    /** 300-case randomized sweep matching compiled Swift 6.4.4 `lead(of:)` and `runsWithoutTrains`. */
    @Test
    fun emptyRunTurnBackMathSweepMatchesSwift644() {
        val rng = SplitMix64(2153_02L)
        val linesOut = ArrayList<String>(300)
        for (k in 0 until 300) {
            val sec = rng.below(7_200L)
            val onward = rng.below(3_600L)
            val run = EmptyTurnBackDeadheadRun(1, 2, sec, turnsBack = onward > 0L, onward = onward, bound = if (onward > 0L) 3L else null)
            val leadMin = EmptyRunTurnBackEngine.lead(run)
            val sCount = rng.below(8L).toInt()
            val rCount = rng.below(8L).toInt()
            val starts = List(sCount) { rng.below(200L) }
            val ready = List(rCount) { rng.below(200L) }.sorted()
            val missing = EmptyRunTurnBackEngine.runsWithoutTrains(starts, ready)
            linesOut.add("$k|$leadMin|$missing")
        }
        assertEquals("f6e04350943be684", fnv1a(linesOut.joinToString("\n") + "\n"))
    }

    // endregion

    // region Module 3: CrossingAtALoopEngine

    /** 150-graph randomized sweep (2,670 edges, 820 bridges) matching compiled Swift 6.4.4 Tarjan `singleTrack(memo:)`. */
    @Test
    fun singleTrackTarjanSweepMatchesSwift644() {
        val rng = SplitMix64(2153_03L)
        val linesOut = ArrayList<String>(150)
        var totalEdges = 0
        var totalBridges = 0
        for (k in 0 until 150) {
            val segs = (2L + rng.below(7L)).toInt()
            var nextNode = 0L
            fun addNode(): Long = ++nextNode
            val spine = List(segs + 1) { addNode() }
            var nextEdge = 0L
            val edges = ArrayList<InterlockingEdge>()
            fun addE(a: Long, b: Long) {
                edges.add(InterlockingEdge(++nextEdge, a, b, 10_000L))
            }
            for (i in 0 until segs) {
                when (rng.below(6L)) {
                    0L -> if (i == 0) addE(spine[i], spine[i + 1])
                    1L -> addE(spine[i], spine[i + 1])
                    2L -> {
                        addE(spine[i], spine[i + 1])
                        val l1 = addNode()
                        val l2 = addNode()
                        addE(spine[i], l1)
                        addE(l1, l2)
                        addE(l2, spine[i + 1])
                    }
                    3L -> {
                        addE(spine[i], spine[i + 1])
                        val sp = addNode()
                        addE(spine[i], sp)
                    }
                    4L -> {
                        addE(spine[i], spine[i + 1])
                        val a1 = addNode()
                        val a2 = addNode()
                        val b1 = addNode()
                        val b2 = addNode()
                        addE(spine[i], a1); addE(a1, a2); addE(a2, spine[i + 1])
                        addE(spine[i], b1); addE(b1, b2); addE(b2, spine[i + 1])
                    }
                    else -> {
                        addE(spine[i], spine[i + 1])
                        val s1 = addNode()
                        val s2 = addNode()
                        val s3 = addNode()
                        val s4 = addNode()
                        val s5 = addNode()
                        addE(spine[i], s1); addE(s1, s2)
                        addE(s2, s3); addE(s3, s5)
                        addE(s2, s4); addE(s4, s5)
                    }
                }
            }
            val nodes = (1L..nextNode).map { InterlockingNode(it, emptyList()) }
            val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges))
            val memo = LoopCrossingMemo()
            val bridges = CrossingAtALoopEngine.singleTrack(net, memo).sorted()
            // Cached result must match identically.
            assertEquals(bridges, CrossingAtALoopEngine.singleTrack(net, memo).sorted())
            totalEdges += edges.size
            totalBridges += bridges.size
            val edgeDesc = edges.joinToString(",") { "${it.id}:${it.from}-${it.to}" }
            linesOut.add("$k|$edgeDesc|${bridges.joinToString(",")}")
        }
        assertEquals(2_670, totalEdges)
        assertEquals(820, totalBridges)
        assertEquals("6952572f48ab2d0f", fnv1a(linesOut.joinToString("\n") + "\n"))
    }

    /** Exact Swift 6.4.4 Scene S3A plus `settingOffToCross`, `emptyRunSettingOffForALoop` and `takingTheLoopsOtherTrack`. */
    @Test
    fun crossingAtALoopMatchesSwiftSceneS3AAndAllBranches() {
        // Exact S3A corridor: A(e1) - e2(970_000) - Loop M(e3=40_000, e4+e5+e6) - e7(960_000) - B(e8=20_000)
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3, 4)), InterlockingNodeEnd(3, listOf(2)), InterlockingNodeEnd(4, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, listOf(7)), InterlockingNodeEnd(6, listOf(7)), InterlockingNodeEnd(7, listOf(3, 6)))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5)), InterlockingNodeEnd(5, listOf(4)))),
            InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))),
            InterlockingNode(7, listOf(InterlockingNodeEnd(7, listOf(8)), InterlockingNodeEnd(8, listOf(7)))),
            InterlockingNode(8, listOf(InterlockingNodeEnd(8, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 20_000),
            InterlockingEdge(2, 2, 3, 970_000),
            InterlockingEdge(3, 3, 4, 40_000),
            InterlockingEdge(4, 3, 5, 10_013),
            InterlockingEdge(5, 5, 6, 20_000),
            InterlockingEdge(6, 6, 4, 10_013),
            InterlockingEdge(7, 4, 7, 960_000),
            InterlockingEdge(8, 7, 8, 20_000),
        )
        val pA = EmptyRunPlatPlatform(1, 1, 2_048, 10_240)
        val pM1 = EmptyRunPlatPlatform(2, 3, 15_000, 25_000)
        val pM2 = EmptyRunPlatPlatform(2, 5, 5_000, 15_000)
        val pB = EmptyRunPlatPlatform(3, 8, 2_048, 10_240)
        val network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(pA, pM1, pM2, pB))
        val line = LoopCrossingLine(id = 1, stops = listOf(1, 2, 3), depots = listOf(99), trains = listOf(1, 2), hasRuns = true, runDays = listOf(null, null))
        val tE = LoopCrossingTrain(
            id = 1,
            length = 1_024,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 10_240),
            movementRate = 4_096,
            movementEdges = listOf(2, 3, 7, 8),
            movementEnd = 10_240,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(600L * 60L), GameTime(600L * 60L)),
                EmptyRunPlatScheduledStop(3, GameTime(630L * 60L), GameTime(630L * 60L)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1),
        )
        val tW = LoopCrossingTrain(
            id = 2,
            length = 1_024,
            position = EmptyRunPlatPosition(InterlockingTraversal(8, BACKWARD), 20_000 - 2_048),
            movementRate = 4_096,
            movementEnd = 20_000 - 2_048,
        )
        val world = LoopCrossingWorld(
            network = network,
            stationIsDepot = mapOf(1L to false, 2L to false, 3L to false, 99L to true),
            lines = listOf(line),
            trains = listOf(tE, tW),
            now = GameTime(600L * 60L),
            isTrafficControlEnabled = true,
            blockSections = true,
        )
        val opposingSet = setOf(
            InterlockingTraversal(2, BACKWARD),
            InterlockingTraversal(7, BACKWARD),
        )
        val ctx = object : LoopCrossingContext {
            override fun opposingDirections(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): List<Set<InterlockingTraversal>> =
                listOf(opposingSet)

            override fun plannedEdges(line: LoopCrossingLine, length: Long): Set<Long> = setOf(1, 2, 3, 7, 8)

            override fun blockedTrack(except: Long, memo: LoopCrossingMemo): Any = Unit

            override fun opposingServiceTraversals(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): Set<InterlockingTraversal> = emptySet()

            override fun pathToBerth(
                from: EmptyRunPlatPosition, toStation: Long, length: Long, blocked: Any,
                forbidden: Set<InterlockingTraversal>, only: EmptyRunPlatBerth,
            ): EmptyRunPlatPath? = shortestPath(network, from, toStation, length, setOf(only), forbidden)

            override fun passingContinuation(from: EmptyRunPlatPlacement, toStation: Long): LoopCrossingContinuation? {
                val p = shortestPath(network, from.position, toStation, from.length) ?: return null
                return LoopCrossingContinuation(from, p)
            }

            override fun reserving(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving =
                LoopCrossingReserving.Granted(candidate)

            override fun occupied(standing: LoopCrossingTrain): List<LoopCrossingResource> =
                standing.position?.let { listOf(LoopCrossingResource.Span(it.traversal.edge, 0, it.offset)) }.orEmpty()

            override fun envelopeCover(other: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingCover = LoopCrossingCover { false }

            override fun pendingRunStarts(line: LoopCrossingLine, station: Long, memo: LoopCrossingMemo): List<Long> =
                listOf(600L * 60L)
        }

        val memo = LoopCrossingMemo()
        // Exact Swift 6.4.4 S3A golden answers:
        assertEquals(listOf(1L, 2L, 7L, 8L), CrossingAtALoopEngine.singleTrack(network, memo).sorted())
        assertTrue(CrossingAtALoopEngine.isSingleLine(world, line, 1_024, memo, ctx))
        assertEquals(3, CrossingAtALoopEngine.stopPast(network, 0, listOf(2, 3, 7, 8), line))
        assertEquals(-1, CrossingAtALoopEngine.stopPast(network, 2, listOf(7, 5, 2, 1), line))
        assertNull(CrossingAtALoopEngine.stopPast(network, 0, listOf(2), line))
        assertTrue(CrossingAtALoopEngine.everyTrackIsTaken(world, 1, line))
        assertFalse(CrossingAtALoopEngine.everyTrackIsTaken(world, 2, line))
        assertFalse(CrossingAtALoopEngine.everyTrackIsTaken(world, 1, line.copy(isRing = true)))
        assertFalse(CrossingAtALoopEngine.aTrainComesInBeforeOneLeaves(world, 1, line, memo, ctx))
        assertTrue(CrossingAtALoopEngine.crossesAtLoops(world, tE))
        assertFalse(CrossingAtALoopEngine.crossesAtLoops(world, tE.copy(isDeadheading = true)))
        assertTrue(
            CrossingAtALoopEngine.crossesAtLoops(
                world,
                tE.copy(isDeadheading = true, timetable = listOf(EmptyRunPlatScheduledStop(99, GameTime(0), GameTime(0)))),
            ),
        )

        val cp = CrossingAtALoopEngine.crossingPlace(world, tE, 1, line, memo, ctx)!!
        assertEquals(listOf(InterlockingTraversal(2, FORWARD), InterlockingTraversal(3, FORWARD)), cp.path.traversals)
        assertEquals(25_000L, cp.path.end)
        assertEquals(1_004_760L, cp.path.distance)
        assertEquals(1_990_000L, cp.distance)

        // Exact crossingSharedTrack boundary: 256_000 -> false, 256_001 -> true.
        assertFalse(
            CrossingAtALoopEngine.runsOnSingleTrack(
                world,
                tE,
                listOf(EmptyRunPlatStretch(InterlockingTraversal(2, FORWARD), 0, CrossingAtALoopEngine.CROSSING_SHARED_TRACK)),
                memo,
                ctx,
            ),
        )
        assertTrue(
            CrossingAtALoopEngine.runsOnSingleTrack(
                world,
                tE,
                listOf(EmptyRunPlatStretch(InterlockingTraversal(2, FORWARD), 0, CrossingAtALoopEngine.CROSSING_SHARED_TRACK + 1L)),
                memo,
                ctx,
            ),
        )

        // isSingleLine exact 50/50 boundary: alone == all - alone -> false; alone == all - alone + 1 -> true.
        val halfNet = EmptyRunPlatNetwork(
            InterlockingNetwork(
                listOf(
                    InterlockingNode(1, emptyList()),
                    InterlockingNode(2, emptyList()),
                    InterlockingNode(3, emptyList()),
                ),
                listOf(
                    InterlockingEdge(1, 1, 2, 10_000), // bridge
                    InterlockingEdge(2, 2, 3, 5_000), // parallel -> not bridge
                    InterlockingEdge(3, 2, 3, 5_000), // parallel -> not bridge
                ),
            ),
        )
        val halfWorld = world.copy(network = halfNet)
        val halfCtx = object : LoopCrossingContext by ctx {
            override fun plannedEdges(line: LoopCrossingLine, length: Long): Set<Long> = setOf(1, 2, 3)
        }
        assertFalse(CrossingAtALoopEngine.isSingleLine(halfWorld, line, 0, LoopCrossingMemo(), halfCtx))
        val overHalfNet = EmptyRunPlatNetwork(
            InterlockingNetwork(
                halfNet.track.nodes,
                listOf(
                    InterlockingEdge(1, 1, 2, 10_001),
                    InterlockingEdge(2, 2, 3, 5_000),
                    InterlockingEdge(3, 2, 3, 5_000),
                ),
            ),
        )
        assertTrue(CrossingAtALoopEngine.isSingleLine(world.copy(network = overHalfNet), line, 0, LoopCrossingMemo(), halfCtx))

        // settingOffToCross: (1) waiting service sets off for loop and emits servedDeparture.
        val waitingE = tE.copy(execution = EmptyRunPlatExecution.WaitingAtStop(0), movementEdges = emptyList(), movementEnd = 10_240)
        val wWait = world.copy(trains = listOf(waitingE, tW))
        val setOffCtx = object : LoopCrossingContext by ctx {
            override fun departureRequest(train: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingTrain? =
                if (train.id == 1L) tE.copy(times = LoopCrossingServiceTimes(GameTime(600L * 60L))) else null

            override fun takingDeparture(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving =
                LoopCrossingReserving.Held(2L)

            override fun fastestRun(aside: LoopCrossingTrain, distance: Long): LoopCrossingServiceRun =
                LoopCrossingServiceRun(GameTime(600L * 60L), distance, 400L)
        }
        val res1 = CrossingAtALoopEngine.settingOffToCross(wWait, LoopCrossingMemo(), setOffCtx)
        assertEquals(1L, res1.trainId)
        assertEquals(LoopCrossingServedDeparture(1L, 0, 1_990_000L), res1.servedDeparture)
        assertEquals(listOf(2L, 3L), res1.world.trains[0].movementEdges)
        assertEquals(400L, res1.world.trains[0].times?.run?.seconds)

        // settingOffToCross: (2) idle train with due run held is put on run and updates runDays.
        val idleE = waitingE.copy(execution = null, timetable = emptyList(), isStandingAside = true, hasTrafficVisits = true)
        val wIdle = world.copy(trains = listOf(idleE, tW))
        val dueCtx = object : LoopCrossingContext by setOffCtx {
            override fun dueRun(train: LoopCrossingTrain, line: LoopCrossingLine, memo: LoopCrossingMemo): LoopCrossingDueRun? =
                if (train.id == 1L) LoopCrossingDueRun(0, 5L, tE.timetable) else null

            override fun sentOut(train: LoopCrossingTrain, timetable: List<EmptyRunPlatScheduledStop>, memo: LoopCrossingMemo): LoopCrossingTrain = tE
        }
        val res2 = CrossingAtALoopEngine.settingOffToCross(wIdle, LoopCrossingMemo(), dueCtx)
        assertEquals(1L, res2.trainId)
        assertEquals(0, res2.loggedArrivalIndex)
        assertEquals(EmptyRunPlatExecution.WaitingAtStop(0, 0L), res2.world.trains[0].execution)
        assertFalse(res2.world.trains[0].isStandingAside)
        assertFalse(res2.world.trains[0].hasTrafficVisits)
        assertEquals(5L, res2.world.lines[0].runDays[0])

        // settingOffToCross: (3) idle train with no due run at full end + inbound train -> emptyRunSettingOffForALoop!
        val inboundW = tW.copy(
            timetable = listOf(
                EmptyRunPlatScheduledStop(3, GameTime(590L * 60L), GameTime(590L * 60L)),
                EmptyRunPlatScheduledStop(1, GameTime(599L * 60L), GameTime(599L * 60L)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1),
        )
        val wEmpty = world.copy(trains = listOf(idleE, inboundW))
        val emptyCtx = object : LoopCrossingContext by setOffCtx {
            override fun runDepotEntryCandidates(line: LoopCrossingLine, memo: LoopCrossingMemo): List<Int> = listOf(0)
            override fun runDepotEntry(line: LoopCrossingLine, index: Int, memo: LoopCrossingMemo): LoopCrossingDepotEntry =
                LoopCrossingDepotEntry(tE.copy(times = LoopCrossingServiceTimes(GameTime(600L * 60L))))

            override fun reservingDeparture(leaving: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving =
                LoopCrossingReserving.Held(2L)
        }
        val res3 = CrossingAtALoopEngine.settingOffToCross(wEmpty, LoopCrossingMemo(), emptyCtx)
        assertEquals(1L, res3.trainId)
        assertEquals(0, res3.loggedArrivalIndex)
        assertEquals(LoopCrossingServedDeparture(1L, 0, 1_990_000L), res3.servedDeparture)
        assertTrue(res3.world.trains[0].isDeadheading)

        // takingTheLoopsOtherTrack: diverts from e3 (conflicting with follower cover) to e5 (loop).
        val candM = tE.copy(
            movementEdges = listOf(2, 3),
            movementEnd = 25_000L,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(600L * 60L), GameTime(600L * 60L)),
                EmptyRunPlatScheduledStop(2, GameTime(615L * 60L), GameTime(615L * 60L)),
            ),
        )
        val loopCtx = object : LoopCrossingContext by ctx {
            override fun followerCutOff(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): Long = 2L
            override fun followingCovers(memo: LoopCrossingMemo): Map<Int, LoopCrossingCover> =
                mapOf(1 to LoopCrossingCover { it is LoopCrossingResource.Span && it.edge == 3L })

            override fun routeResourcesAndFoulingNodes(stretches: List<EmptyRunPlatStretch>): List<LoopCrossingResource> =
                stretches.map { LoopCrossingResource.Span(it.traversal.edge, it.from, it.to) }
        }
        val diverted = CrossingAtALoopEngine.takingTheLoopsOtherTrack(world, candM, 1, 0, LoopCrossingMemo(), loopCtx)!!
        assertEquals(listOf(2L, 4L, 5L), diverted.movementEdges)
        assertEquals(15_000L, diverted.movementEnd)
        // Without block sections -> null.
        assertNull(CrossingAtALoopEngine.takingTheLoopsOtherTrack(world.copy(blockSections = false), candM, 1, 0, LoopCrossingMemo(), loopCtx))
    }

    // endregion

    // region Module 4: DeadlockRescueEngine

    @Test
    fun deadlockRescueListAndPipelineMatchSwift() {
        // Exact 15 rows from compiled Swift GameWorld.deadlockRescues:
        val swiftRows = listOf(
            Triple(100, 740, "serviceTakingAnyListedPlatform"),
            Triple(200, 58, "serviceSettingOffForAPassingPlace"),
            Triple(300, 58, "onlyWithAServiceDueOrASpare"),
            Triple(400, 58, "spareSteppingAside"),
            Triple(500, 255, "serviceTurningBackShort"),
            Triple(600, 571, "serviceTakingAFreeBerthAgainstTheWay"),
            Triple(650, 1363, "followingServiceChangingBerth"),
            Triple(700, 556, "standingAsideServiceTakingAFreeBerth"),
            Triple(800, 577, "departureIgnoringFollowerClaims"),
            Triple(900, 556, "runTrainPutOnItsRun"),
            Triple(1000, 556, "runTrainEmptyToDepot"),
            Triple(1050, 1674, "runTrainEmptyToALoop"),
            Triple(1100, 556, "serviceStandingAsideAnyWay"),
            Triple(1200, 808, "trainClearingADepotRun"),
            Triple(1300, 816, "runTrainLeavingAFullEnd"),
        )
        assertEquals(swiftRows, DeadlockRescueEngine.CANONICAL_RESCUES.map { Triple(it.order, it.decision, it.name) })
        assertEquals(listOf(300), DeadlockRescueEngine.CANONICAL_RESCUES.filter { it.isGuard }.map { it.order })

        val nodes = listOf(InterlockingNode(1, emptyList()), InterlockingNode(2, emptyList()))
        val edges = listOf(InterlockingEdge(1, 1, 2, 10_000))
        val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listOf(EmptyRunPlatPlatform(1, 1, 1_000, 3_000)))

        val waitingDue = DeadlockResTrain(
            id = 1,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_000),
            movementEnd = 3_000,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(60))),
            execution = EmptyRunPlatExecution.WaitingAtStop(0),
            closingTime = GameTime(51), // 51 + 9 = 60 <= 60 -> due!
        )
        val waitingNotDue = waitingDue.copy(id = 2, closingTime = GameTime(52))
        val passing = DeadlockResTrain(
            id = 3,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_000),
            movementEnd = 3_000,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1),
        )
        assertEquals(GameTime(60), DeadlockRescueEngine.departureDue(waitingDue))
        assertEquals(GameTime(Long.MAX_VALUE), DeadlockRescueEngine.departureDue(waitingDue.copy(closingTime = GameTime(Long.MAX_VALUE))))
        assertTrue(DeadlockRescueEngine.isAtPassingPlace(net, passing))
        assertFalse(DeadlockRescueEngine.isAtPassingPlace(net, passing.copy(movementEdges = listOf(1))))

        var sendOutAsked = 0
        var deadlockAsked = 0
        val trace = ArrayList<String>()
        val ctx = object : DeadlockResContext<DeadlockResWorld, DeadlockResTrain, Unit> {
            override fun anyTrainMayBeSentOut(world: DeadlockResWorld, memo: Unit): Boolean {
                sendOutAsked += 1
                return world.trains.any { it.id == 99L }
            }

            override fun deadlock(world: DeadlockResWorld, memo: Unit): Map<Long, DeadlockResStuckEntry<DeadlockResTrain>> {
                deadlockAsked += 1
                return world.trains.associate { it.id to DeadlockResStuckEntry(it, departs = it.execution != null) }
            }
        }
        // Provide out-of-order steps to verify sorting by `order`!
        val rescues = listOf(
            DeadlockResRescue.rescue<DeadlockResWorld, DeadlockResTrain, Unit>(400, 58, "step400") { w, _, _ ->
                trace.add("400")
                DeadlockResOutcome(w, 400L)
            },
            DeadlockResRescue.goesOnOnlyIf<DeadlockResWorld, DeadlockResTrain, Unit>(300, 58, "guard300") { w, stuck, due ->
                trace.add("300:$due")
                DeadlockRescueEngine.onlyWithAServiceDueOrASpare(w, stuck, due)
            },
            DeadlockResRescue.rescue<DeadlockResWorld, DeadlockResTrain, Unit>(100, 740, "step100") { w, _, _ ->
                trace.add("100")
                DeadlockResOutcome(w, null)
            },
        )
        assertTrue(DeadlockRescueEngine.isValidRescueList(rescues))
        assertFalse(DeadlockRescueEngine.isValidRescueList(rescues + rescues.first()))

        // 1. Traffic control off -> returns null without asking sendOut or deadlock.
        val wOff = DeadlockResWorld(net, listOf(waitingDue), GameTime(60), isTrafficControlEnabled = false)
        assertNull(DeadlockRescueEngine.resolveDeadlock(wOff, Unit, ctx, rescues).trainId)
        assertEquals(0, sendOutAsked)
        assertEquals(0, deadlockAsked)

        // 2. Service due -> short-circuits anyTrainMayBeSentOut, runs 100 -> 300(true) -> 400 (returns 400L).
        val wDue = DeadlockResWorld(net, listOf(waitingDue), GameTime(60), isTrafficControlEnabled = true)
        assertEquals(400L, DeadlockRescueEngine.resolveDeadlock(wDue, Unit, ctx, rescues).trainId)
        assertEquals(0, sendOutAsked)
        assertEquals(1, deadlockAsked)
        assertEquals(listOf("100", "300:true", "400"), trace)

        // 3. Not due and sendOut false -> returns null before deadlock.
        trace.clear()
        val wNotDue = DeadlockResWorld(net, listOf(waitingNotDue), GameTime(60), isTrafficControlEnabled = true)
        assertNull(DeadlockRescueEngine.resolveDeadlock(wNotDue, Unit, ctx, rescues).trainId)
        assertEquals(1, sendOutAsked)
        assertEquals(1, deadlockAsked)
        assertEquals(emptyList<String>(), trace)

        // 4. Not due, sendOut true, no spare in stuck -> guard 300 stops pipeline before 400!
        val wGuardStops = DeadlockResWorld(net, listOf(waitingNotDue.copy(id = 99L)), GameTime(60), isTrafficControlEnabled = true)
        assertNull(DeadlockRescueEngine.resolveDeadlock(wGuardStops, Unit, ctx, rescues).trainId)
        assertEquals(listOf("100", "300:false"), trace)

        // 5. Not due, sendOut true, idle spare (execution == null) in stuck -> guard 300 allows step 400!
        trace.clear()
        val spare = DeadlockResTrain(id = 99L, execution = null)
        val wSpare = DeadlockResWorld(net, listOf(spare), GameTime(60), isTrafficControlEnabled = true)
        assertEquals(400L, DeadlockRescueEngine.resolveDeadlock(wSpare, Unit, ctx, rescues).trainId)
        assertEquals(listOf("100", "300:false", "400"), trace)
    }

    // endregion

    // region Module 5: FollowingServiceChangingBerthEngine

    /** Exact Swift 6.4.4 Scene S5 (`TaitungDeadlockRescueTests` / `SingleTrackMeet`: loop=2048 rescues train 2, loop=51200 returns null). */
    @Test
    fun followingServiceChangingBerthMatchesSwiftSceneS5() {
        fun runScene(edge4Len: Long): FollowSvcBerthResult {
            val nodes = listOf(
                InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
                InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2, 4)), InterlockingNodeEnd(2, listOf(1)), InterlockingNodeEnd(4, listOf(1)))),
                InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(6, listOf(3)), InterlockingNodeEnd(3, listOf(2, 6)))),
                InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
                InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5)), InterlockingNodeEnd(5, listOf(4)))),
                InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))),
            )
            val edges = listOf(
                InterlockingEdge(1, 1, 2, 8_192),
                InterlockingEdge(2, 2, 3, 16_384),
                InterlockingEdge(3, 3, 4, 8_192),
                InterlockingEdge(4, 2, 5, edge4Len),
                InterlockingEdge(5, 5, 6, 8_192),
                InterlockingEdge(6, 6, 3, edge4Len),
            )
            val platforms = listOf(
                EmptyRunPlatPlatform(1, 1, 1_024, 3_072),
                EmptyRunPlatPlatform(2, 2, 7_168, 9_216),
                EmptyRunPlatPlatform(2, 5, 3_072, 5_120),
                EmptyRunPlatPlatform(3, 3, 5_120, 7_168),
            )
            val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
            // After 1 minute advance in Swift S5, follower stands on e1 at offset 8_191 so routeLenF = (8_192 - 8_191) + 9_216 = 9_217!
            val blocker = FollowSvcBerthTrain(
                id = 1,
                length = 1_024,
                position = EmptyRunPlatPosition(InterlockingTraversal(2, BACKWARD), 9_216),
                movementRate = 1_024,
                movementEnd = 9_216,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(1, GameTime(300), GameTime(300)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0),
            )
            val follower = FollowSvcBerthTrain(
                id = 2,
                length = 1_024,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 8_191),
                movementRate = 1_024,
                movementEdges = listOf(2),
                movementEnd = 9_216,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300)),
                ),
                execution = EmptyRunPlatExecution.TravellingToStop(1),
                hasReservation = true,
            )
            assertEquals(9_217L, net.routeLength(follower.position, follower.remainingEdges, follower.movementEnd))

            val world = FollowSvcBerthWorld(net, listOf(blocker, follower))
            val stuck = mapOf(
                1L to DeadlockResStuckEntry(blocker, departs = true),
                2L to DeadlockResStuckEntry(follower, departs = false),
            )
            val ctx = object : FollowSvcBerthContext<Unit, Set<Long>, Set<Long>, Set<Long>> {
                override fun newAsideMemo() = Unit

                override fun trackHolders(world: FollowSvcBerthWorld, memo: Unit): Set<Long> =
                    world.trains.mapNotNull { it.position?.traversal?.edge }.toSet()

                override fun blockedTrack(world: FollowSvcBerthWorld, except: Long, holders: Set<Long>): Set<Long> =
                    world.trains.filter { it.id != except }.mapNotNull { it.position?.traversal?.edge }.toSet()

                override fun opposingServiceTraversals(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, memo: Unit): Set<InterlockingTraversal> =
                    emptySet()

                override fun path(
                    world: FollowSvcBerthWorld,
                    from: EmptyRunPlatPosition,
                    toStation: Long,
                    length: Long,
                    avoiding: Set<Long>,
                    forbidden: Set<InterlockingTraversal>,
                    only: EmptyRunPlatBerth,
                ): EmptyRunPlatPath? = shortestPath(world.network, from, toStation, length, setOf(only), forbidden, avoiding)

                override fun terminusTraversals(world: FollowSvcBerthWorld, along: EmptyRunPlatPath, toStation: Long): Set<InterlockingTraversal> =
                    emptySet()

                override fun goesOn(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, memo: Unit): Boolean =
                    true

                override fun rerouted(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): FollowSvcBerthTrain =
                    train.copy(movementEdges = along.traversals.map { it.edge }, movementEnd = along.end, movementCursor = 0)

                override fun reserving(
                    world: FollowSvcBerthWorld,
                    candidate: FollowSvcBerthTrain,
                    following: Boolean,
                    memo: Unit,
                ): FollowSvcBerthReserving = FollowSvcBerthReserving.Granted(candidate)

                override fun travelling(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, distance: Long, memo: Unit): FollowSvcBerthStep =
                    FollowSvcBerthStep(train.position?.copy(offset = (train.position.offset) + distance), train.movementCursor)

                override fun reservingDeparture(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Unit): FollowSvcBerthReserving {
                    // Blocker (id=1) is freed iff no other train occupies edge 1.
                    val e1Occupied = world.trains.any { it.id != candidate.id && it.position?.traversal?.edge == 1L }
                    return if (e1Occupied) FollowSvcBerthReserving.Held(2L) else FollowSvcBerthReserving.Granted(candidate)
                }

                override fun envelopeCover(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Unit): Set<Long> =
                    setOf(1L)

                override fun holder(world: FollowSvcBerthWorld, cover: Set<Long>, except: Long, holders: Set<Long>): Long? =
                    world.trains.firstOrNull { it.id != except && it.position?.traversal?.edge in cover }?.id
            }
            return FollowingServiceChangingBerthEngine.followingServiceChangingBerth(world, stuck, Unit, ctx)
        }

        // Exact Swift 6.4.4 golden answers:
        // loopOffset=2048 -> edge4Len=4732 -> rescued=2, newEdges=[4, 5], newEnd=5120
        val ok = runScene(edge4Len = 4_732L)
        assertEquals(2L, ok.trainId)
        assertEquals(listOf(4L, 5L), ok.world.trains[1].movementEdges)
        assertEquals(5_120L, ok.world.trains[1].movementEnd)

        // loopOffset=51200 -> edge4Len=51530 -> exceeds detourAllowance (25_600) -> rescued=null, unchanged
        val tooFar = runScene(edge4Len = 51_530L)
        assertNull(tooFar.trainId)
        assertEquals(listOf(2L), tooFar.world.trains[1].movementEdges)
        assertEquals(9_216L, tooFar.world.trains[1].movementEnd)
    }

    /** Verifies `taken` filtering, no-progress `travelling` rejection, `!otherReq.departs` freeing, and ascending train ID order. */
    @Test
    fun followingServiceChangingBerthRespectsTakenNoProgressAndNonDepartingPeer() {
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2, 3)), InterlockingNodeEnd(2, listOf(1)), InterlockingNodeEnd(3, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, emptyList()))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 10_000),
            InterlockingEdge(2, 2, 3, 10_000),
            InterlockingEdge(3, 2, 4, 10_000),
        )
        val net = EmptyRunPlatNetwork(
            InterlockingNetwork(nodes, edges),
            listOf(EmptyRunPlatPlatform(2, 2, 1_000, 5_000), EmptyRunPlatPlatform(2, 3, 1_000, 5_000)),
        )
        val tt = listOf(
            EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
            EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300)),
        )
        val t1 = FollowSvcBerthTrain(1, 0, EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 9_000), movementRate = 1_000, movementEdges = listOf(2), movementEnd = 5_000, timetable = tt, execution = EmptyRunPlatExecution.TravellingToStop(1))
        val t2 = FollowSvcBerthTrain(2, 0, EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 4_000), movementRate = 1_000, movementEdges = emptyList(), movementEnd = 5_000, timetable = tt, execution = EmptyRunPlatExecution.TravellingToStop(1))
        val world = FollowSvcBerthWorld(net, listOf(t1, t2))
        val stuck = mapOf(
            1L to DeadlockResStuckEntry(t1, departs = false),
            2L to DeadlockResStuckEntry(t2, departs = false),
        )
        var allowMove = false
        val ctx = object : FollowSvcBerthContext<Unit, Unit, Unit, Set<Long>> {
            override fun newAsideMemo() = Unit
            override fun trackHolders(world: FollowSvcBerthWorld, memo: Unit) = Unit
            override fun blockedTrack(world: FollowSvcBerthWorld, except: Long, holders: Unit) = Unit
            override fun opposingServiceTraversals(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, memo: Unit): Set<InterlockingTraversal> = emptySet()
            override fun path(
                world: FollowSvcBerthWorld, from: EmptyRunPlatPosition, toStation: Long, length: Long,
                avoiding: Unit, forbidden: Set<InterlockingTraversal>, only: EmptyRunPlatBerth,
            ): EmptyRunPlatPath? = shortestPath(world.network, from, toStation, length, setOf(only))

            override fun terminusTraversals(world: FollowSvcBerthWorld, along: EmptyRunPlatPath, toStation: Long): Set<InterlockingTraversal> = emptySet()
            override fun goesOn(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, memo: Unit): Boolean = true
            override fun rerouted(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): FollowSvcBerthTrain =
                train.copy(movementEdges = along.traversals.map { it.edge }, movementEnd = along.end, movementCursor = 0)

            override fun reserving(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, following: Boolean, memo: Unit): FollowSvcBerthReserving =
                FollowSvcBerthReserving.Granted(candidate)

            override fun travelling(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, distance: Long, memo: Unit): FollowSvcBerthStep =
                if (allowMove) {
                    FollowSvcBerthStep(train.position?.copy(offset = train.position.offset + 1L), train.movementCursor)
                } else {
                    FollowSvcBerthStep(train.position, train.movementCursor)
                }

            override fun reservingDeparture(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Unit): FollowSvcBerthReserving =
                FollowSvcBerthReserving.Held(1L)

            override fun envelopeCover(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Unit): Set<Long> = setOf(1L)

            override fun holder(world: FollowSvcBerthWorld, cover: Set<Long>, except: Long, holders: Unit): Long? =
                world.trains.firstOrNull { it.id != except && it.position?.traversal?.edge in cover }?.id
        }
        // When travelling(distance: 1) makes no progress -> null!
        assertNull(FollowingServiceChangingBerthEngine.followingServiceChangingBerth(world, stuck, Unit, ctx).trainId)
        // Once it can move, t1 diverts onto edge 3 and frees non-departing t2!
        allowMove = true
        val res = FollowingServiceChangingBerthEngine.followingServiceChangingBerth(world, stuck, Unit, ctx)
        assertEquals(1L, res.trainId)
        assertEquals(listOf(3L), res.world.trains[0].movementEdges)
        // If another train is already travelling to edge 3 (`taken`), edge 3 is skipped -> null!
        val t3 = FollowSvcBerthTrain(3, 0, EmptyRunPlatPosition(InterlockingTraversal(3, FORWARD), 1_000), movementRate = 1_000, movementEdges = emptyList(), movementEnd = 5_000, timetable = tt, execution = EmptyRunPlatExecution.TravellingToStop(1))
        assertNull(FollowingServiceChangingBerthEngine.followingServiceChangingBerth(world.copy(trains = listOf(t1, t2, t3)), stuck, Unit, ctx).trainId)
    }

    // endregion

    // region Codable JSON parity with compiled Swift 6.4.4

    @Test
    fun jsonEncodingAndDecodingMatchSwift644() {
        val pA = EmptyRunPlatPlatform(7, 3, 1_024, 9_216)
        val pB = EmptyRunPlatPlatform(7, 5, 2_048, 10_240)
        val prefPlain = EmptyRunPlatRoutePreference(0, 1, platform = pA)
        val prefFull = EmptyRunPlatRoutePreference(
            from = 1,
            to = 2,
            tracks = listOf(InterlockingTraversal(2, BACKWARD), InterlockingTraversal(3, FORWARD)),
            platform = pA,
            alternates = listOf(pB),
            lane = EmptyRunPlatLane.EXPRESS,
        )
        val pos = EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 512)
        val execW0 = EmptyRunPlatExecution.WaitingAtStop(2, 0)
        val execT3 = EmptyRunPlatExecution.TravellingToStop(1, 3)

        val swiftPlatform = """{"edge":3,"end":9216,"start":1024,"station":7}"""
        val swiftPrefPlain = """{"from":0,"platform":{"edge":3,"end":9216,"start":1024,"station":7},"to":1,"tracks":[]}"""
        val swiftPrefFull = """{"alternates":[{"edge":5,"end":10240,"start":2048,"station":7}],"from":1,"lane":"express","platform":{"edge":3,"end":9216,"start":1024,"station":7},"to":2,"tracks":[{"edge":2,"forward":false},{"edge":3,"forward":true}]}"""
        val swiftPos = """{"onEdge":{"direction":"backward","edge":4,"offset":512}}"""
        val swiftExecW0 = """{"phase":"waiting","stop":2}"""
        val swiftExecT3 = """{"cycle":3,"phase":"travelling","stop":1}"""

        assertEquals(swiftPlatform, MultiRegionJson.encode(pA))
        assertEquals(pA, EmptyRunPlatPlatform.fromJson(MultiRegionJson.parse(swiftPlatform)))
        assertEquals(swiftPrefPlain, MultiRegionJson.encode(prefPlain))
        assertEquals(prefPlain, EmptyRunPlatRoutePreference.fromJson(MultiRegionJson.parse(swiftPrefPlain)))
        assertEquals(swiftPrefFull, MultiRegionJson.encode(prefFull))
        assertEquals(prefFull, EmptyRunPlatRoutePreference.fromJson(MultiRegionJson.parse(swiftPrefFull)))
        assertEquals(swiftPos, MultiRegionJson.encode(pos))
        assertEquals(pos, EmptyRunPlatPosition.fromJson(MultiRegionJson.parse(swiftPos)))
        assertEquals(swiftExecW0, MultiRegionJson.encode(execW0))
        assertEquals(execW0, EmptyRunPlatExecution.fromJson(MultiRegionJson.parse(swiftExecW0)))
        assertEquals(swiftExecT3, MultiRegionJson.encode(execT3))
        assertEquals(execT3, EmptyRunPlatExecution.fromJson(MultiRegionJson.parse(swiftExecT3)))

        // Malformed inputs rejected as Swift's Codable rejects them:
        assertThrows(MultiRegionDecodingException::class.java) {
            EmptyRunPlatPlatform.fromJson(MultiRegionJson.parse("""{"edge":0,"end":100,"start":0,"station":1}"""))
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            EmptyRunPlatRoutePreference.fromJson(
                MultiRegionJson.parse("""{"from":1,"to":1,"tracks":[],"platform":{"edge":3,"end":9216,"start":1024,"station":7}}"""),
            )
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            EmptyRunPlatPosition.fromJson(MultiRegionJson.parse("""{"atNode":1}"""))
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            EmptyRunPlatExecution.fromJson(MultiRegionJson.parse("""{"phase":"waiting","stop":-1}"""))
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            EmptyRunPlatExecution.fromJson(MultiRegionJson.parse("""{"phase":"unknown","stop":0}"""))
        }
    }

    // endregion

    // region Cross-platform constant & Swift source content locks

    @Test
    fun constantsAndRescueListMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val m = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)\b""").find(swiftRailway(file))) { "$name in $file" }
            return m.groupValues[1].replace("_", "").toLong()
        }
        assertEquals(intConst("ApproachLocking.swift", "approachReach"), CrossingAtALoopEngine.APPROACH_REACH)
        assertEquals(intConst("ApproachLocking.swift", "approachHold"), CrossingAtALoopEngine.APPROACH_HOLD)
        assertTrue(swiftRailway("CrossingAtALoop.swift").contains("static let crossingSharedTrack: Int64 = approachHold"))
        assertEquals(CrossingAtALoopEngine.APPROACH_HOLD, CrossingAtALoopEngine.CROSSING_SHARED_TRACK)
        assertEquals(intConst("RouteNeeds.swift", "detourAllowance"), CrossingAtALoopEngine.DETOUR_ALLOWANCE)
        assertEquals(CrossingAtALoopEngine.DETOUR_ALLOWANCE, FollowingServiceChangingBerthEngine.DETOUR_ALLOWANCE)
        assertEquals(intConst("LineRoutePreference.swift", "maximumAlternates").toInt(), EmptyRunPlatRoutePreference.MAXIMUM_ALTERNATES)
        assertTrue(swiftRailway("LineRuns.swift").contains("public static let everyDay = 0b111_1111"))
        assertEquals(0b111_1111, EmptyRunPlatLineRun.EVERY_DAY)
        assertEquals(42L, EmptyRunTurnBackEngine.TERMINAL_MINIMUM_DWELL)
        assertEquals(300L, EmptyRunTurnBackEngine.EARLIEST_DISPATCH)
        assertEquals(1_800L, EmptyRunPlatLineRun.LATEST_DISPATCH)
        assertEquals(7_200L, EmptyRunTurnBackEngine.RUN_DEPOT_LOOKAHEAD)
        assertEquals(9L, DeadlockRescueEngine.DOOR_CLOSING_SECONDS)

        // Verify DeadlockRescueList.swift rows match DeadlockRescueEngine.CANONICAL_RESCUES.
        val listSrc = swiftRailway("DeadlockRescue/DeadlockRescueList.swift")
        val swiftSteps = Regex("""DeadlockRescue\(order:\s*(\d+),\s*decision:\s*(\d+),\s*name:\s*"([^"]+)"""")
            .findAll(listSrc)
            .map { Triple(it.groupValues[1].toInt(), it.groupValues[2].toInt(), it.groupValues[3]) }
            .sortedBy { it.first }
            .toList()
        assertEquals(swiftSteps, DeadlockRescueEngine.CANONICAL_RESCUES.map { Triple(it.order, it.decision, it.name) })
    }

    /**
     * Locks the five Swift files these engines port, stripped of `//` comments
     * and whitespace (SHA-256). When Swift changes, bring the change over to
     * Kotlin, re-verify parity against compiled Swift, then update this lock.
     */
    @Test
    fun theFiveSwiftFilesMatchTheirContentLocks() {
        val locks = mapOf(
            "EmptyRunPlatforms.swift" to "362e97819e09900aaf54da1a74de00ae076739e2317ccc60f1ec7b43dc6a999b",
            "EmptyRunTurnBack.swift" to "9532d4a7ec879b1a63c052bbb640eeca29db5019b060ecfb784a048a3737843e",
            "CrossingAtALoop.swift" to "4ac447180c4f7fbc6689170c725b10d192d676e6810008bf7b2cd2bcfa7036fa",
            "DeadlockRescue/DeadlockRescue.swift" to "c8405bc37c4c719784a82c1ea1601a6c8f0157d05fd26ff284582ba28cf9270d",
            "DeadlockRescue/FollowingServiceChangingBerth.swift" to "e8a7f9b444e6de5d61c7dbfd4e66b348f43237363480c4b85a693d18588dd052",
        )
        val actual = locks.mapValues { (file, _) -> sha256Hex(stripCommentsAndWhitespace(swiftRailway(file))) }
        assertEquals("Swift changed: carry it over to Kotlin, re-verify parity, then update this lock", locks, actual)
    }

    @Test
    fun theFiveEnginesUseWholeNumbersOnly() {
        val engines = listOf(
            "EmptyRunPlatformsEngine.kt",
            "EmptyRunTurnBackEngine.kt",
            "CrossingAtALoopEngine.kt",
            "DeadlockRescueEngine.kt",
            "FollowingServiceChangingBerthEngine.kt",
        )
        for (file in engines) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("(?s)/\\*.*?\\*/"), " ")
                .replace(Regex("//.*"), " ")
            assertEquals(
                "No floating point in $file",
                emptyList<String>(),
                Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList(),
            )
        }
    }

    // endregion
}
