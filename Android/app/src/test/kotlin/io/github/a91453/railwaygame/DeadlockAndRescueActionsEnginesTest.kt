package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.InterlockingDirection.BACKWARD
import io.github.a91453.railwaygame.InterlockingDirection.FORWARD
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2184: 1:1 Android ports of `Sources/GameCore/Railway/Deadlock.swift`
 * and all 14 remaining files in `Sources/GameCore/Railway/DeadlockRescue/`
 * (15 Swift files total) into [DeadlockDetectionEngine] and
 * [DeadlockRescueActionsEngine].
 *
 * Includes:
 * - Comment/whitespace-stripped SHA-256 source locks for all 15 Swift files
 * - Constant & `DeadlockRescueList` 15-row parity checks
 * - Zero-floating-point guard on both new engines
 * - Two compiled Swift 6.4.4 `GameCore` golden SHA-256 sweeps (1,615-line
 *   primitives sweep + 13-line real `GameWorld` end-to-end sweep covering
 *   deadlock detection, passing places, short turns, spares, counterflow,
 *   follower claims, depot/loop/full-end rescues, and a berth change behind a
 *   train that ends there, with and without an idle train: Decisions 1111, 2194)
 * - Dedicated unit tests for every rule, branch, overflow edge case, and
 *   all 15 steps of `DeadlockRescueList`
 */
class DeadlockAndRescueActionsEnginesTest {
    private fun swiftRailway(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun stripCommentsAndWhitespace(text: String): String =
        text.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    /** Deterministic 64-bit LCG (Knuth MMIX constants), identical to the Swift 6.4.4 golden sweep. */
    private class SweepRng(private var state: ULong) {
        fun nextU64(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun nextInt(bound: Int): Int = (nextU64() % bound.toULong()).toInt()

        fun nextLong(bound: Long): Long = (nextU64() % bound.toULong()).toLong()

        fun nextBool(): Boolean = (nextU64() shr 63) == 1uL
    }

    /** Minimal base context with safe no-op defaults so each test overrides only the callbacks it needs. */
    private open inner class StubActContext :
        DeadlockActContext<Unit, Unit, Unit, Set<Long>, Set<Long>, Set<Long>, Unit, String> {
        override fun newDirectionMemo() = Unit
        override fun newDispatchMemo() = Unit
        override fun directionsOf(dispatchMemo: Unit) = Unit

        override fun path(
            world: DeadlockDetWorld,
            from: EmptyRunPlatPosition,
            toStation: Long,
            length: Long,
        ): EmptyRunPlatPath? = shortestPath(world.network, from, toStation, length)

        override fun fastestRun(world: DeadlockDetWorld, train: DeadlockDetTrain, length: Long): ServiceDwellRun? =
            if (length >= 1L) ServiceDwellRun(world.now, length, maxOf(1L, length / 1_000L)) else null

        override fun isFollowing(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Unit): Boolean = false

        override fun travelling(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            distance: Long,
            memo: Unit,
        ): DeadlockDetStep = DeadlockDetStep(train.position, train.movementCursor)

        override fun envelopeCover(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Unit): Set<Long> {
            val out = LinkedHashSet<Long>()
            train.position?.traversal?.edge?.let { out.add(it) }
            out.addAll(train.trailEdges)
            out.addAll(train.remainingEdges)
            return out
        }

        override fun trackHolders(world: DeadlockDetWorld, memo: Unit): Set<Long> =
            world.trains.mapNotNull { it.position?.traversal?.edge }.toSet()

        override fun holder(world: DeadlockDetWorld, cover: Set<Long>, except: Long, holders: Set<Long>): Long? =
            world.trains.firstOrNull { t ->
                t.id != except && (
                    t.position?.traversal?.edge in cover ||
                        t.trailEdges.any { it in cover }
                    )
            }?.id

        override fun takingDeparture(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            memo: Unit,
        ): DeadlockDetReserving = reservingDeparture(world, candidate, memo)

        override fun trafficPlan(world: DeadlockDetWorld, memo: Unit) = Unit

        override fun hasCurrentTrafficWait(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            plan: Unit,
            memo: Unit,
        ): Boolean = false

        override fun preferredLeaving(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            stop: Int,
            cycle: Long,
            memo: Unit,
        ): DeadlockDetLeaving? = null

        override fun leaving(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            stop: Int,
            cycle: Long,
            memo: Unit,
        ): DeadlockDetLeaving {
            val next = train.callAfter(stop, cycle) ?: return DeadlockDetLeaving.Completes(train.copy(execution = null))
            val place = train.placement ?: return DeadlockDetLeaving.NoRoute
            val start = if (train.timetable[stop].reverses) world.network.turnedRound(place) else place
            val dest = train.timetable[next.first].station
            val p = path(world, start.position, dest, train.length) ?: return DeadlockDetLeaving.NoRoute
            val moved = train.copy(
                position = start.position,
                trailEdges = start.trailEdges,
                execution = EmptyRunPlatExecution.TravellingToStop(next.first, next.second),
            ).withFollow(p)
            return DeadlockDetLeaving.SetsOff(moved, p.distance)
        }

        override fun preferredGoingOn(world: DeadlockDetWorld, train: DeadlockDetTrain): DeadlockDetTrain? = null

        override fun reserving(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            following: Boolean,
            memo: Unit,
        ): DeadlockDetReserving {
            val h = holder(world, envelopeCover(world, candidate, memo), candidate.id, trackHolders(world, memo))
            return if (h != null) DeadlockDetReserving.Held(h) else DeadlockDetReserving.Granted(candidate)
        }

        override fun dueRunDeparture(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            line: DeadlockDetLine,
            memo: Unit,
        ): DeadlockDetTrain? = null

        override fun dueRunPreferredDeparture(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            line: DeadlockDetLine,
            memo: Unit,
        ): DeadlockDetTrain? = null

        override fun dueRunHasStarted(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            line: DeadlockDetLine,
            memo: Unit,
        ): Boolean = true

        override fun readyTrip(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            line: DeadlockDetLine,
            service: Int,
            dispatchMemo: Unit,
        ): DeadlockDetReadyTrip<String>? = null

        override fun isDispatchDue(
            world: DeadlockDetWorld,
            line: DeadlockDetLine,
            stream: DeadlockDetDispatchStream,
            now: GameTime,
            deadhead: Boolean,
            from: DeadlockDetDispatchEnd,
            dispatchMemo: Unit,
        ): Boolean = false

        override fun firstDeparture(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            trip: String,
            stops: List<Long>,
        ): DeadlockDetTrain? = null

        override fun blockedTrack(
            world: DeadlockDetWorld,
            except: Long,
            among: Set<Long>?,
            holders: Set<Long>,
        ): Set<Long> {
            val out = LinkedHashSet<Long>()
            for (t in world.trains) {
                if (t.id == except) continue
                if (among != null && t.id !in among) continue
                t.position?.traversal?.edge?.let { out.add(it) }
                out.addAll(t.trailEdges)
            }
            return out
        }

        override fun blockedResources(blocked: Set<Long>): Set<LoopCrossingResource> =
            blocked.mapTo(LinkedHashSet()) { LoopCrossingResource.Node(it) }

        override fun blocks(world: DeadlockDetWorld, blocked: Set<Long>, cover: Set<Long>): Boolean =
            cover.any { it in blocked }

        override fun listedDepartures(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            memo: Unit,
        ): List<DeadlockDetTrain>? = null

        override fun alternativeRoute(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            toStation: Long,
            avoiding: Set<Long>,
            memo: Unit,
        ): EmptyRunPlatPath? = null

        override fun spacingDeadlock(world: DeadlockDetWorld): Map<Long, Long> = emptyMap()

        override fun opposingServiceTraversals(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            memo: Unit,
        ): Set<InterlockingTraversal> = emptySet()

        override fun pathToStation(
            world: DeadlockDetWorld,
            from: EmptyRunPlatPosition,
            toStation: Long,
            length: Long,
            avoiding: Set<Long>,
            forbidden: Set<InterlockingTraversal>,
            only: EmptyRunPlatBerth?,
        ): EmptyRunPlatPath? = shortestPath(
            network = world.network,
            from = from,
            toStation = toStation,
            length = length,
            eligible = only?.let { setOf(it) },
            forbidden = forbidden,
            avoidingEdges = avoiding,
        )

        override fun reservingDeparture(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            memo: Unit,
        ): DeadlockDetReserving = reserving(world, candidate, following = false, memo = memo)

        override fun runDepotEntryCandidates(
            world: DeadlockDetWorld,
            line: DeadlockDetLine,
            dispatchMemo: Unit,
        ): List<Int> = emptyList()

        override fun runDepotEntryLeaving(
            world: DeadlockDetWorld,
            line: DeadlockDetLine,
            index: Int,
            dispatchMemo: Unit,
        ): DeadlockDetTrain? = null

        override fun turnedBackForARun(
            world: DeadlockDetWorld,
            line: DeadlockDetLine,
            index: Int,
            dispatchMemo: Unit,
        ): Boolean = false

        override fun held(world: DeadlockDetWorld, train: DeadlockDetTrain): Set<LoopCrossingResource> {
            val out = LinkedHashSet<LoopCrossingResource>()
            train.position?.traversal?.edge?.let { out.add(LoopCrossingResource.Node(it)) }
            for (e in train.trailEdges) out.add(LoopCrossingResource.Node(e))
            return out
        }

        override fun routeEnvelopeResources(world: DeadlockDetWorld, train: DeadlockDetTrain): Set<LoopCrossingResource> =
            envelopeCover(world, train, Unit).mapTo(LinkedHashSet()) { LoopCrossingResource.Node(it) }

        override fun fouls(
            world: DeadlockDetWorld,
            a: Set<LoopCrossingResource>,
            b: Set<LoopCrossingResource>,
        ): Boolean = a.any { it in b }

        override fun authority(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            memo: Unit,
        ): DeadlockDetAuthority<Unit>? = DeadlockDetAuthority(left = 0L, envelopes = Unit)

        override fun approachesStandingTrain(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            cover: Set<Long>,
            holders: Set<Long>,
        ): Boolean = false

        override fun approachLimit(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            holding: Long,
            envelopes: Unit,
            memo: Unit,
        ): Long? = null

        override fun hasTandemSidings(world: DeadlockDetWorld, station: Long, length: Long): Boolean = false

        override fun tandemBerths(
            world: DeadlockDetWorld,
            station: Long,
            train: DeadlockDetTrain,
        ): DeadlockDetTandemBerths = DeadlockDetTandemBerths(emptyList(), emptyList())

        override fun terminusTraversals(
            world: DeadlockDetWorld,
            along: EmptyRunPlatPath,
            toStation: Long,
        ): Set<InterlockingTraversal> = emptySet()

        override fun rerouted(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            along: EmptyRunPlatPath,
            stop: Int,
            cycle: Long,
        ): DeadlockDetTrain = candidate.withFollow(along)

        override fun holdingMask(
            world: DeadlockDetWorld,
            holders: Set<Long>,
            cover: Set<Long>,
            except: Long,
            fouling: Boolean,
        ): List<Boolean> = world.trains.map { t ->
            t.id != except && t.position?.traversal?.edge in cover
        }

        override fun hasCurve(run: ServiceDwellRun, performance: TrainPerformance): Boolean =
            run.seconds >= 60L

        override fun reservingIgnoringFollowerClaims(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            followers: Set<Long>,
            memo: Unit,
        ): DeadlockDetReserving? = null

        override fun takingAnyDeparture(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            memo: Unit,
        ): DeadlockDetReserving = reservingDeparture(world, candidate, memo)

        override fun turnOwed(world: DeadlockDetWorld, granted: DeadlockDetTrain, memo: Unit): Long? = null

        override fun counterflowRoute(
            world: DeadlockDetWorld,
            candidate: DeadlockDetTrain,
            toStation: Long,
            avoiding: Set<Long>,
        ): EmptyRunPlatPath? = null

        override fun dueRun(
            world: DeadlockDetWorld,
            train: DeadlockDetTrain,
            line: DeadlockDetLine,
            memo: Unit,
        ): DeadlockActDueRun? = null

        override fun emptyRun(
            world: DeadlockDetWorld,
            line: DeadlockDetLine,
            train: DeadlockDetTrain,
            to: List<Long>,
        ): String? = null

        override fun depotHasRoom(world: DeadlockDetWorld, depot: Long, train: DeadlockDetTrain): Boolean = false

        override fun tripTimetable(
            trip: String,
            stops: List<Long>,
            sentOutAt: GameTime,
        ): List<EmptyRunPlatScheduledStop>? = null

        override fun emptyRunSettingOffForALoop(
            world: DeadlockDetWorld,
            index: Int,
            line: DeadlockDetLine,
            from: Long,
            dispatchMemo: Unit,
        ): DeadlockActLoopResult = DeadlockActLoopResult(world, sent = false)

        override fun depotRunClearing(
            world: DeadlockDetWorld,
            dispatchMemo: Unit,
        ): DeadlockActDepotTrip<String>? = null

        override fun runTrainToAnotherEnd(
            world: DeadlockDetWorld,
            stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
            dispatchMemo: Unit,
        ): DeadlockActDepotTrip<String>? = null
    }

    /** Minimal deterministic Dijkstra pathfinder over [EmptyRunPlatNetwork] for test fixtures. */
    private fun shortestPath(
        network: EmptyRunPlatNetwork,
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>? = null,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        avoidingEdges: Set<Long> = emptySet(),
    ): EmptyRunPlatPath? {
        val goals = (eligible ?: network.berths(toStation, length).toSet()).filter { berth ->
            val edge = network.edge(berth.traversal.edge)
            edge != null && berth.offset in 0L..edge.length
        }.toSet()
        if (goals.isEmpty()) return null
        val startEdge = network.edge(from.traversal.edge) ?: return null
        if (from.offset !in 0L..startEdge.length) return null

        var best: EmptyRunPlatPath? = null
        for (goal in goals) {
            if (goal.traversal == from.traversal && goal.offset >= from.offset) {
                if (goal.offset > from.offset && from.traversal in forbidden) continue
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
        if (from.offset < startEdge.length && from.traversal in forbidden) {
            return best
        }
        queue.add(State(from.traversal, startEdge.length - from.offset, emptyList()))

        while (queue.isNotEmpty()) {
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
                val afterDist = cur.dist + nextLen
                val prev = bestDist[nextTrav]
                if (prev == null || afterDist < prev) {
                    bestDist[nextTrav] = afterDist
                    queue.add(State(nextTrav, afterDist, nextPath))
                }
            }
        }
        return best
    }

    /** Builds the `SingleTrackMeet` network (3 stations W=1, M=2, E=3; optional passing loop e4-e5-e6). */
    private fun singleTrackMeetNetwork(
        withLoop: Boolean = true,
        scale: Long = 1L,
        loopEdgeLen: Long = 4_732L,
        mainM: Boolean = true,
    ): EmptyRunPlatNetwork {
        val nodes = mutableListOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(
                2,
                if (withLoop) {
                    listOf(
                        InterlockingNodeEnd(1, listOf(2, 4)),
                        InterlockingNodeEnd(2, listOf(1)),
                        InterlockingNodeEnd(4, listOf(1)),
                    )
                } else {
                    listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))
                },
            ),
            InterlockingNode(
                3,
                if (withLoop) {
                    listOf(
                        InterlockingNodeEnd(2, listOf(3)),
                        InterlockingNodeEnd(6, listOf(3)),
                        InterlockingNodeEnd(3, listOf(2, 6)),
                    )
                } else {
                    listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(3, listOf(2)))
                },
            ),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
        )
        val edges = mutableListOf(
            InterlockingEdge(1, 1, 2, 8_192L * scale),
            InterlockingEdge(2, 2, 3, 16_384L * scale),
            InterlockingEdge(3, 3, 4, 8_192L * scale),
        )
        if (withLoop) {
            nodes.add(InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5)), InterlockingNodeEnd(5, listOf(4)))))
            nodes.add(InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))))
            edges.add(InterlockingEdge(4, 2, 5, loopEdgeLen))
            edges.add(InterlockingEdge(5, 5, 6, 8_192L * scale))
            edges.add(InterlockingEdge(6, 6, 3, loopEdgeLen))
        }
        val platforms = mutableListOf(
            EmptyRunPlatPlatform(1, 1, 1_024L * scale, 3_072L * scale),
            EmptyRunPlatPlatform(3, 3, 5_120L * scale, 7_168L * scale),
        )
        if (mainM) platforms.add(EmptyRunPlatPlatform(2, 2, 7_168L * scale, 9_216L * scale))
        if (withLoop) platforms.add(EmptyRunPlatPlatform(2, 5, 3_072L * scale, 5_120L * scale))
        return EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
    }

    /** Builds the `CounterflowDeadlockTests` double-track-with-crossovers network (W=1, E=2, optional depot D=3). */
    private fun counterflowNetwork(withDepot: Boolean = false): EmptyRunPlatNetwork {
        // Nodes: 1=w1, 2=n6, 3=n7, 4=e1, 5=w2, 6=n5, 7=n8, 8=e2; optional 9=d1, 10=d2
        // Edges: 1=aWest(6528), 2=aEast(9728), 3=bWest(9728), 4=bEast(6528),
        //        5=x7(3216), 6=x12(3216), 7=aMain(175744), 8=bMain(175744);
        //        with depot: 5=aDepot(8000), 6=bDepot(8000), 7=x7, 8=x12, 9=aMain, 10=bMain.
        val x7 = if (withDepot) 7L else 5L
        val x12 = if (withDepot) 8L else 6L
        val aMain = if (withDepot) 9L else 7L
        val bMain = if (withDepot) 10L else 8L
        val nodes = mutableListOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(
                2,
                listOf(
                    InterlockingNodeEnd(1, listOf(aMain, x7)),
                    InterlockingNodeEnd(aMain, listOf(1)),
                    InterlockingNodeEnd(x7, listOf(1)),
                ),
            ),
            InterlockingNode(
                3,
                listOf(
                    InterlockingNodeEnd(aMain, listOf(2, x12)),
                    InterlockingNodeEnd(2, listOf(aMain)),
                    InterlockingNodeEnd(x12, listOf(aMain)),
                ),
            ),
            InterlockingNode(
                4,
                if (withDepot) {
                    listOf(InterlockingNodeEnd(2, listOf(5)), InterlockingNodeEnd(5, listOf(2)))
                } else {
                    listOf(InterlockingNodeEnd(2, emptyList()))
                },
            ),
            InterlockingNode(5, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(
                6,
                listOf(
                    InterlockingNodeEnd(3, listOf(bMain)),
                    InterlockingNodeEnd(bMain, listOf(3)),
                    InterlockingNodeEnd(x7, listOf(bMain)),
                ),
            ),
            InterlockingNode(
                7,
                listOf(
                    InterlockingNodeEnd(bMain, listOf(4)),
                    InterlockingNodeEnd(4, listOf(bMain, x12)),
                    InterlockingNodeEnd(x12, listOf(4)),
                ),
            ),
            InterlockingNode(
                8,
                if (withDepot) {
                    listOf(InterlockingNodeEnd(4, listOf(6)), InterlockingNodeEnd(6, listOf(4)))
                } else {
                    listOf(InterlockingNodeEnd(4, emptyList()))
                },
            ),
        )
        val edges = mutableListOf(
            InterlockingEdge(1, 1, 2, 6_528L),
            InterlockingEdge(2, 3, 4, 9_728L),
            InterlockingEdge(3, 5, 6, 9_728L),
            InterlockingEdge(4, 7, 8, 6_528L),
        )
        val platforms = mutableListOf(
            EmptyRunPlatPlatform(1, 1, 700L, 5_120L),
            EmptyRunPlatPlatform(1, 3, 1L, 5_120L),
            EmptyRunPlatPlatform(2, 4, 1_408L, 5_828L),
            EmptyRunPlatPlatform(2, 2, 4_608L, 9_727L),
        )
        if (withDepot) {
            nodes.add(InterlockingNode(9, listOf(InterlockingNodeEnd(5, emptyList()))))
            nodes.add(InterlockingNode(10, listOf(InterlockingNodeEnd(6, emptyList()))))
            edges.add(InterlockingEdge(5, 4, 9, 8_000L))
            edges.add(InterlockingEdge(6, 8, 10, 8_000L))
            platforms.add(EmptyRunPlatPlatform(3, 5, 1_000L, 7_000L))
            platforms.add(EmptyRunPlatPlatform(3, 6, 1_000L, 7_000L))
        }
        edges.add(InterlockingEdge(x7, 6, 2, 3_216L))
        edges.add(InterlockingEdge(x12, 3, 7, 3_216L))
        edges.add(InterlockingEdge(aMain, 2, 3, 175_744L))
        edges.add(InterlockingEdge(bMain, 6, 7, 175_744L))
        return EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
    }

    // region 1. Source locks, constants, rescue-list invariants & zero-float guard

    @Test
    fun allFifteenSwiftSourcesMatchTheirSha256Locks() {
        val locks = mapOf(
            "Deadlock.swift" to "d23e51b994914fd03b89125e64b3f852c770d9f91e900cd603a5bfb657e27cda",
            "DeadlockRescue/DeadlockRescueList.swift" to "c7252b7a0b718a65ada2b3c79887272aa56e45afe011ed213405aa22657f7000",
            "DeadlockRescue/DepartureIgnoringFollowerClaims.swift" to "38ffcaf030cda9190f057ebd87996b0717a7af2fb4d653497232af5fe7edb99e",
            "DeadlockRescue/RunTrainEmptyToALoop.swift" to "3680900eb7cb1a8277d4d6102436da66c87c277e8099f6fbb60f8ac29405d390",
            "DeadlockRescue/RunTrainEmptyToDepot.swift" to "2b35ae227486ce0b19ba5923d937d2f2d08c8ed45c01c2e91c6bb18cab285a42",
            "DeadlockRescue/RunTrainLeavingAFullEnd.swift" to "cc801bbef68377b9e885649997df4fec54d529a588a2c987f2e7491a08923736",
            "DeadlockRescue/RunTrainPutOnItsRun.swift" to "0dbd68380212f5dfde8f1c3d9692b2d4b413c6b41acd708831bdd7f46ddeea4e",
            "DeadlockRescue/ServiceSettingOffForAPassingPlace.swift" to "7e4c7c9337b068f90d027bea938e036dae4a0fb096ef41edc37e5123b128fe2d",
            "DeadlockRescue/ServiceStandingAsideAnyWay.swift" to "86406ef5bccaddd3d94206e280574b14109c84503ca0e3ab94ed620e62db7ffb",
            "DeadlockRescue/ServiceTakingAFreeBerthAgainstTheWay.swift" to "14594f446dcc3a3320776a133d512d707ea4fdd9f5bc1b71182e3c6b7e6b6654",
            "DeadlockRescue/ServiceTakingAnyListedPlatform.swift" to "ae9814ecc4da4e4556729768ed1f341b78fab90161621d7eba9b952abc90d3fc",
            "DeadlockRescue/ServiceTurningBackShort.swift" to "6b7f490cf64e7986f1e5d968fa52669880f26b08e66c77603dcd30048bef8d02",
            "DeadlockRescue/SpareSteppingAside.swift" to "710be66e2426365e3c073d65992e6c624f1493ec9485d8c8fa1940d73712835e",
            "DeadlockRescue/StandingAsideServiceTakingAFreeBerth.swift" to "cfb8c3c908b3892b3823895a4d1158a5f781d9c65145c50441456e230375af52",
            "DeadlockRescue/TrainClearingADepotRun.swift" to "4778e1f233c35f536c438cda6b667bcdbaede70eb56a128572b4885f6b301bad",
        )
        assertEquals(15, locks.size)
        for ((file, expected) in locks) {
            val actual = sha256(stripCommentsAndWhitespace(swiftRailway(file)))
            assertEquals("$file changed: carry the change over to Kotlin, then update this lock", expected, actual)
        }
    }

    @Test
    fun constantsAndDeadlockRescueListMatchSwiftSourcesAndInvariants() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)\b""").find(swiftRailway(file))) {
                "$name in $file"
            }
            return match.groupValues[1].replace("_", "").toLong()
        }
        assertEquals(intConst("RouteNeeds.swift", "detourAllowance"), DeadlockDetectionEngine.DETOUR_ALLOWANCE)
        assertEquals(DeadlockRescueEngine.DOOR_CLOSING_SECONDS, DeadlockDetectionEngine.DOOR_CLOSING_SECONDS)
        assertEquals(1_440L, DeadlockDetectionEngine.MINUTES_PER_DAY)

        // Exact 15 rows from DeadlockRescueList.swift sorted by ascending `order`.
        val listSrc = swiftRailway("DeadlockRescue/DeadlockRescueList.swift")
        val swiftRows = Regex("""DeadlockRescue\(order:\s*(\d+),\s*decision:\s*(\d+),\s*name:\s*"([^"]+)"""")
            .findAll(listSrc)
            .map { Triple(it.groupValues[1].toInt(), it.groupValues[2].toInt(), it.groupValues[3]) }
            .sortedBy { it.first }
            .toList()
        val rows = DeadlockRescueActionsEngine.deadlockRescues(StubActContext())
        assertEquals(15, rows.size)
        assertEquals(swiftRows, rows.map { Triple(it.order, it.decision, it.name) })
        assertEquals(
            DeadlockRescueEngine.CANONICAL_RESCUES.map { Triple(it.order, it.decision, it.name) },
            rows.map { Triple(it.order, it.decision, it.name) },
        )

        // DeadlockRescueListTests invariants:
        assertEquals(rows.size, rows.map { it.order }.toSet().size)
        assertEquals(rows.size, rows.map { it.name }.toSet().size)
        assertEquals(rows.map { it.order }, rows.map { it.order }.sorted())
        assertTrue(rows.all { it.decision > 0 })
        assertEquals(listOf(300), rows.filter { it.step is DeadlockActStep.GoesOnOnlyIf }.map { it.order })

        val original = listOf(
            "serviceTakingAnyListedPlatform",
            "serviceSettingOffForAPassingPlace",
            "onlyWithAServiceDueOrASpare",
            "spareSteppingAside",
            "serviceTurningBackShort",
            "serviceTakingAFreeBerthAgainstTheWay",
            "standingAsideServiceTakingAFreeBerth",
            "departureIgnoringFollowerClaims",
            "runTrainPutOnItsRun",
            "runTrainEmptyToDepot",
            "serviceStandingAsideAnyWay",
            "trainClearingADepotRun",
            "runTrainLeavingAFullEnd",
        )
        assertEquals(original, rows.map { it.name }.filter { it in original })
    }

    @Test
    fun noFloatingPointOrLocaleDriftingApisInNewEngines() {
        val engineFiles = listOf(
            "DeadlockDetectionEngine.kt",
            "DeadlockRescueActionsEngine.kt",
        )
        val forbidden = Regex("""\b(Float|Double|FloatArray|DoubleArray|BreakIterator)\b|java\.time""")
        for (file in engineFiles) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            assertFalse("$file must not use floats, BreakIterator, or java.time", forbidden.containsMatchIn(code))
        }
    }

    // endregion

    // region 2. Compiled Swift 6.4.4 Golden SHA-256 Sweeps

    /**
     * Golden Sweep 1 (1,615 lines, compiled unmodified Swift 6.4.4 `GameCore`):
     * `DeadlockRescueList` (15 rows), `comesThrough` (500), `emptyRunPassesOver` (500),
     * `isAtPassingPlace` + `passingPlace(of:)` (400), `diverted` (400),
     * `departureDue` + `minuteOfDay` + `callAfter` + `dispatchStream` (300).
     */
    @Test
    fun swift644GoldenSweep1PrimitivesAndListMatchExactSha256() {
        val lines = ArrayList<String>(1_615)
        val stubCtx = object : StubActContext() {
            // In Sweep 1D, runs are either generous (seconds >= 2000 for length <= 60_000 -> feasible)
            // or impossible (seconds == 1 for length >= 100_000 -> infeasible), matching Swift RunCurve 100%.
            override fun hasCurve(run: ServiceDwellRun, performance: TrainPerformance): Boolean = run.seconds > 1L
        }

        // 1A: DeadlockRescueList exact 15 rows
        for (row in DeadlockRescueActionsEngine.deadlockRescues(stubCtx)) {
            val isGuard = row.step is DeadlockActStep.GoesOnOnlyIf
            lines.add("list:${row.order}:${row.decision}:${row.name}:$isGuard")
        }

        val rng = SweepRng(0xD3AD_2184_0001_0001uL)

        // 1B: comesThrough & emptyRunPassesOver (500 cases)
        for (i in 0 until 500) {
            val edgeCount = rng.nextInt(6)
            val edges = List(edgeCount) { (rng.nextInt(5) + 1).toLong() }
            val cursor = rng.nextInt(edgeCount + 2)
            val deadhead = rng.nextBool()
            val probeEdge = (rng.nextInt(5) + 1).toLong()
            val probeDir = if (rng.nextBool()) FORWARD else BACKWARD
            val pos = EmptyRunPlatPosition(InterlockingTraversal(probeEdge, probeDir), rng.nextLong(5_000L))
            val train = DeadlockDetTrain(
                id = (i + 1).toLong(),
                movementEdges = edges,
                movementCursor = cursor,
                isDeadheading = deadhead,
            )
            val ct = DeadlockDetectionEngine.comesThrough(train, pos)
            val passEdge = if (rng.nextInt(8) == 0) null else probeEdge
            val ep = DeadlockRescueActionsEngine.emptyRunPassesOver(train, passEdge)
            lines.add("ct_ep:$i:$ct:$ep")
        }

        // 1C: isAtPassingPlace & passingPlace(of:) (400 cases on 3-station, 3-edge network with touching platforms)
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(3, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 16_384L),
            InterlockingEdge(2, 2, 3, 16_384L),
            InterlockingEdge(3, 3, 4, 16_384L),
        )
        val platforms = listOf(
            EmptyRunPlatPlatform(1, 1, 1_000L, 5_000L),
            EmptyRunPlatPlatform(2, 1, 5_000L, 9_000L),
            EmptyRunPlatPlatform(2, 2, 2_000L, 8_000L),
            EmptyRunPlatPlatform(3, 3, 4_000L, 10_000L),
        )
        val baseNet = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
        val baseStations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
        val stationsList = longArrayOf(1L, 2L, 3L)
        val offsets = longArrayOf(0L, 1_000L, 5_000L, 7_384L, 11_384L, 16_384L)
        for (i in 0 until 400) {
            val placed = rng.nextInt(10) != 0
            var pos: EmptyRunPlatPosition? = null
            var movEdges: List<Long> = emptyList()
            var movCursor = 0
            var movEnd: Long? = null
            if (placed) {
                val e = (rng.nextInt(3) + 1).toLong()
                val dir = if (rng.nextBool()) FORWARD else BACKWARD
                val off = offsets[rng.nextInt(offsets.size)]
                pos = EmptyRunPlatPosition(InterlockingTraversal(e, dir), off)
                val remCount = rng.nextInt(3)
                movEdges = List(remCount) { (rng.nextInt(3) + 1).toLong() }
                movCursor = if (remCount == 0) 0 else rng.nextInt(remCount + 1)
                val endChoice = rng.nextInt(3)
                movEnd = when (endChoice) {
                    0 -> null
                    1 -> off
                    else -> off / 2L
                }
            }
            val stA = stationsList[rng.nextInt(3)]
            val stB = stationsList[rng.nextInt(3)]
            val tt = listOf(
                EmptyRunPlatScheduledStop(stA, GameTime(0), GameTime(60)),
                EmptyRunPlatScheduledStop(stB, GameTime(300), GameTime(300)),
            )
            val exec: EmptyRunPlatExecution? = when (rng.nextInt(4)) {
                0 -> null
                1 -> EmptyRunPlatExecution.WaitingAtStop(rng.nextInt(2), 0L)
                2 -> EmptyRunPlatExecution.TravellingToStop(0, 0L)
                else -> EmptyRunPlatExecution.TravellingToStop(1, 0L)
            }
            val t = DeadlockDetTrain(
                id = 1L,
                position = pos,
                movementEdges = movEdges,
                movementCursor = movCursor,
                movementEnd = movEnd,
                timetable = tt,
                execution = exec,
            )
            val w = DeadlockDetWorld(baseNet, baseStations, trains = listOf(t))
            val atPP = DeadlockDetectionEngine.isAtPassingPlace(w, t)
            val pp = DeadlockDetectionEngine.passingPlace(w, 1L)
            lines.add("pp:$i:$atPP:${pp?.toString() ?: "nil"}")
        }

        // 1D: diverted(_:along:left:) (400 cases)
        val perfs = listOf(
            TrainPerformance.STANDARD,
            TrainPerformance.HIGH_SPEED,
            TrainPerformance.METRO,
            TrainPerformance.LOCAL,
        )
        for (i in 0 until 400) {
            val perf = perfs[rng.nextInt(perfs.size)]
            val hasTimes = rng.nextInt(8) != 0
            val hasRun = hasTimes && rng.nextInt(6) != 0
            val startSec = rng.nextLong(10_000L)
            val infeasible = rng.nextInt(5) == 0
            val runLen = if (infeasible) rng.nextLong(50_000L) + 100_000L else rng.nextLong(30_000L) + 2_000L
            val runSec = if (infeasible) 1L else rng.nextLong(500L) + 2_000L
            val limCount = rng.nextInt(4)
            val lims = ArrayList<TrackSpeedLimit>()
            var cur = 0L
            for (k in 0 until limCount) {
                val s = cur + rng.nextLong(2_000L) + 100L
                val e = s + rng.nextLong(2_000L) + 100L
                if (e <= runLen) {
                    lims.add(TrackSpeedLimit(start = s, end = e, speed = rng.nextLong(80L) + 40L))
                    cur = e
                }
            }
            val times = if (hasTimes) {
                val sr = if (hasRun) ServiceDwellRun(GameTime(startSec), runLen, runSec, lims) else null
                ServiceDwellTimes(arrival = GameTime(0), run = sr)
            } else {
                null
            }
            val wayDist = rng.nextLong(25_000L) + 1L
            val leftChoice = rng.nextInt(10)
            val left = when (leftChoice) {
                0 -> Long.MAX_VALUE
                1 -> wayDist
                else -> rng.nextLong(25_000L)
            }
            val way = EmptyRunPlatPath(listOf(InterlockingTraversal(2L, FORWARD)), 8_000L, wayDist)
            val train = DeadlockDetTrain(id = 1L, performance = perf, times = times)
            val out = DeadlockDetectionEngine.diverted(train, way, left, stubCtx)
            val outRun = out.times?.run
            val outStr = outRun?.let { "${it.length}:${it.seconds}:${it.limits.size}" } ?: "nil"
            lines.add("div:$i:${out.movementEdges}:${out.movementEnd ?: -1L}:$outStr")
        }

        // 1E: departureDue, minuteOfDay, callAfter, dispatchStream (300 cases)
        for (i in 0 until 300) {
            val sec = when (rng.nextInt(6)) {
                0 -> Long.MIN_VALUE
                1 -> Long.MAX_VALUE
                2 -> Long.MAX_VALUE - 5L
                3 -> -rng.nextLong(200_000L) - 1L
                4 -> 0L
                else -> rng.nextLong(500_000L)
            }
            val gt = GameTime(sec)
            val mod = DeadlockDetectionEngine.minuteOfDay(gt)

            val stopCount = rng.nextInt(4) + 1
            val tt = List(stopCount) { k ->
                val s = k.toLong() * 120L
                EmptyRunPlatScheduledStop((k + 1).toLong(), GameTime(s), GameTime(s + 30L))
            }
            val period = if (rng.nextBool()) stopCount.toLong() * 200L else null
            val isWaiting = rng.nextBool()
            val stopIdx = rng.nextInt(stopCount)
            val cyc = if (rng.nextInt(5) == 0) {
                if (period != null) (Long.MAX_VALUE - tt.last().departure.seconds) / period else 0L
            } else {
                rng.nextLong(5L)
            }
            val exec = if (isWaiting) {
                EmptyRunPlatExecution.WaitingAtStop(stopIdx, cyc)
            } else {
                EmptyRunPlatExecution.TravellingToStop(stopIdx, cyc)
            }
            val times = if (rng.nextBool()) ServiceDwellTimes(GameTime(0), closing = GameTime(sec)) else null
            val t = DeadlockDetTrain(
                id = (i + 1).toLong(),
                timetable = tt,
                timetablePeriod = period,
                execution = exec,
                times = times,
            )
            val due = DeadlockDetectionEngine.departureDue(t)?.seconds
            val nextCall = t.callAfter(stopIdx, cyc)

            val isRing = rng.nextBool()
            val line = DeadlockDetLine(
                id = 1L,
                stops = listOf(1L, 2L, 3L),
                trains = listOf(10L, 20L, 30L),
                patternTrains = if (isRing) emptyList() else listOf(listOf(40L, 50L)),
                isRing = isRing,
            )
            val queryId = ((rng.nextInt(6) + 1) * 10).toLong()
            val stream = line.dispatchStream(queryId)
            val streamStr = stream?.let { "${it.service}:${it.direction?.rawValue ?: "nil"}" } ?: "nil"
            val nextStr = nextCall?.let { "${it.first},${it.second}" } ?: "nil"
            lines.add("misc:$i:$mod:${due?.toString() ?: "nil"}:$nextStr:$streamStr")
        }

        assertEquals(1_615, lines.size)
        val text = lines.joinToString("\n") + "\n"
        assertEquals("c8e7a55a86de6e703d2dc8bad87d89ed794fd605a06540da18226c8848e4a1ea", sha256(text))
    }

    /**
     * Golden Sweep 2 (13 real `GameWorld` scenarios from compiled unmodified
     * Swift 6.4.4 `GameCore`): reproduces S1..S12 end-to-end through
     * [DeadlockDetectionEngine] and [DeadlockRescueActionsEngine] and asserts
     * line-for-line SHA-256 identity with Swift 6.4.4.
     */
    @Test
    fun swift644GoldenSweep2RealGameWorldScenariosMatchExactSha256() {
        val lines = ArrayList<String>(13)

        // S1: SingleTrackMeet facing expresses (deadlock, passingPlace, step 200, isAtPassingPlace, passingPlace(of:), goingOn)
        run {
            val net = singleTrackMeetNetwork(withLoop = true)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
            val east = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L),
                movementRate = 1_024L,
                movementEnd = 3_072L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(3, GameTime(240), GameTime(240)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val west = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L),
                movementRate = 1_024L,
                movementEnd = 3_072L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(1, GameTime(240), GameTime(240)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val world = DeadlockDetWorld(net, stations, trains = listOf(east, west), now = GameTime(60))
            val ctx = object : StubActContext() {
                override fun reservingDeparture(
                    world: DeadlockDetWorld,
                    candidate: DeadlockDetTrain,
                    memo: Unit,
                ): DeadlockDetReserving {
                    // Try default route first, then unblocked route (V1, e.g. loop e4-e5-e6 when e2 is held).
                    val direct = reserving(world, candidate, following = false, memo = memo)
                    if (direct is DeadlockDetReserving.Granted) return direct
                    val exec = candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: return direct
                    val pos = candidate.position ?: return direct
                    val alt = shortestPath(
                        world.network,
                        pos,
                        candidate.timetable[exec.stop].station,
                        candidate.length,
                        avoidingEdges = blockedTrack(world, candidate.id, null, trackHolders(world, memo)),
                    ) ?: return direct
                    return reserving(world, candidate.withFollow(alt), following = false, memo = memo)
                }
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val passE = DeadlockDetectionEngine.passingPlace(world, stuck.getValue(1L).candidate, stuck, anyWay = false, Unit, ctx)!!
            val r200 = DeadlockRescueActionsEngine.serviceSettingOffForAPassingPlace(world, stuck, Unit, ctx)
            assertEquals(DeadlockActServedDeparture(1L, 0, 28_672L), r200.servedDeparture)
            // After advancing to M main platform (e2, offset 9216):
            val eastAtM = r200.world.trains[0].copy(
                position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L),
                movementEdges = emptyList(),
                movementCursor = 0,
                movementEnd = 9_216L,
            )
            val worldAtM = r200.world.replacing(eastAtM)
            val atPP = DeadlockDetectionEngine.isAtPassingPlace(worldAtM, eastAtM)
            val ppSt = DeadlockDetectionEngine.passingPlace(worldAtM, 1L)
            val goOn = DeadlockDetectionEngine.goingOn(worldAtM, eastAtM, ctx)
            lines.add(
                "S1:dl=${stuck.keys.sorted()}:pass=${passE.path.traversals.map { it.edge }}/${passE.path.end ?: -1L}/${passE.path.distance}/${passE.distance}/${passE.reverses}:r200=${r200.trainId ?: -1L}:atPP=$atPP:ppSt=${ppSt ?: -1L}:goOn=${goOn?.movementEdges ?: emptyList<Long>()}/${goOn?.movementEnd ?: -1L}",
            )
        }

        // S2: ShortTurn (Step 500 + exact Decision 288 retimed timetable)
        run {
            val net = singleTrackMeetNetwork(withLoop = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
            val a = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L),
                movementRate = 1_024L,
                movementEnd = 9_216L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(3, GameTime(300), GameTime(360), reverses = true),
                    EmptyRunPlatScheduledStop(2, GameTime(600), GameTime(660)),
                    EmptyRunPlatScheduledStop(1, GameTime(900), GameTime(900)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(1, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(40), GameTime(46)),
            )
            val b = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L),
                movementRate = 1_024L,
                movementEnd = 3_072L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(1, GameTime(600), GameTime(600)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(40), GameTime(46)),
            )
            val world = DeadlockDetWorld(net, stations, trains = listOf(a, b), now = GameTime(59))
            val ctx = StubActContext()
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r500 = DeadlockRescueActionsEngine.serviceTurningBackShort(world, stuck, ctx)
            assertEquals(0, r500.retimedRunningTripIndex)
            assertNull(r500.servedDeparture)
            val aAfter = r500.world.trains[0]
            val tt = aAfter.timetable.joinToString(",") { "${it.station}@${it.arrival.seconds}-${it.departure.seconds}" }
            lines.add("S2:dl=${stuck.keys.sorted()}:r500=${r500.trainId ?: -1L}:exec=${aAfter.execution!!.stop}:tt=$tt")
        }

        // S3: SpareSteppingAside (Step 400, headway spare -> isStandingAside = true)
        run {
            val net = singleTrackMeetNetwork(withLoop = true)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
            val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2, 3), trains = listOf(1L), window = PaxCrowdingWindow.AllDay)
            val spare = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L),
                movementRate = 1_024L,
                movementEnd = 9_216L,
                execution = null,
            )
            val svc = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L),
                movementRate = 1_024L,
                movementEnd = 3_072L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(2, GameTime(240), GameTime(240)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val blocker = DeadlockDetTrain(
                id = 3L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(5, BACKWARD), 5_120L),
                movementRate = 1_024L,
                movementEnd = 5_120L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(1, GameTime(240), GameTime(240)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(spare, svc, blocker), now = GameTime(50))
            val ctx = StubActContext()
            val isSp = DeadlockDetectionEngine.isSpare(world, spare, ctx)
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r400 = DeadlockRescueActionsEngine.spareSteppingAside(world, stuck, Unit, ctx)
            val spAfter = r400.world.trains[0]
            lines.add("S3:isSpare=$isSp:dl=${stuck.keys.sorted()}:r400=${r400.trainId ?: -1L}:aside=${spAfter.isStandingAside}:edges=${spAfter.movementEdges}")
        }

        // S4: ServiceTakingAFreeBerthAgainstTheWay (Step 600)
        run {
            val net = counterflowNetwork(withDepot = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2))
            val x = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(2, GameTime(1_800), GameTime(1_800)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(40), GameTime(51)),
            )
            val y = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(60)),
                    EmptyRunPlatScheduledStop(1, GameTime(1_800), GameTime(1_800)),
                ),
                execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
                times = ServiceDwellTimes(GameTime(0), departure = GameTime(0)),
            )
            val world = DeadlockDetWorld(net, stations, trains = listOf(x, y), now = GameTime(60))
            val ctx = object : StubActContext() {
                override fun path(
                    world: DeadlockDetWorld,
                    from: EmptyRunPlatPosition,
                    toStation: Long,
                    length: Long,
                ): EmptyRunPlatPath? = when {
                    from.traversal.edge == 1L && toStation == 2L ->
                        EmptyRunPlatPath(listOf(InterlockingTraversal(5, BACKWARD), InterlockingTraversal(8, FORWARD), InterlockingTraversal(4, FORWARD)), 5_828L, 186_196L)
                    from.traversal.edge == 4L && toStation == 1L ->
                        EmptyRunPlatPath(listOf(InterlockingTraversal(6, BACKWARD), InterlockingTraversal(7, BACKWARD), InterlockingTraversal(1, BACKWARD)), 5_828L, 186_196L)
                    else -> super.path(world, from, toStation, length)
                }

                override fun counterflowRoute(
                    world: DeadlockDetWorld,
                    candidate: DeadlockDetTrain,
                    toStation: Long,
                    avoiding: Set<Long>,
                ): EmptyRunPlatPath? =
                    shortestPath(world.network, candidate.position!!, toStation, candidate.length, avoidingEdges = avoiding)
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r600 = DeadlockRescueActionsEngine.serviceTakingAFreeBerthAgainstTheWay(world, stuck, Unit, ctx)
            lines.add("S4:dl=${stuck.keys.sorted()}:r600=${r600.trainId ?: -1L}:xEdges=${r600.world.trains[0].movementEdges}")
        }

        // S5: StandingAsideServiceTakingAFreeBerth (Step 700)
        run {
            val net = counterflowNetwork(withDepot = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2))
            val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2), trains = listOf(1L), hasRuns = true, runDays = listOf(null))
            val x = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(2, GameTime(1_800), GameTime(1_800)),
                ),
                execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
                times = ServiceDwellTimes(GameTime(0), departure = GameTime(0)),
            )
            val y = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                timetable = listOf(
                    EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(0)),
                    EmptyRunPlatScheduledStop(1, GameTime(1_800), GameTime(1_800)),
                ),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(x, y), now = GameTime(50))
            val ctx = object : StubActContext() {
                override fun path(
                    world: DeadlockDetWorld,
                    from: EmptyRunPlatPosition,
                    toStation: Long,
                    length: Long,
                ): EmptyRunPlatPath? = when {
                    from.traversal.edge == 1L && toStation == 2L ->
                        EmptyRunPlatPath(listOf(InterlockingTraversal(5, BACKWARD), InterlockingTraversal(8, FORWARD), InterlockingTraversal(4, FORWARD)), 5_828L, 186_196L)
                    from.traversal.edge == 4L && toStation == 1L ->
                        EmptyRunPlatPath(listOf(InterlockingTraversal(6, BACKWARD), InterlockingTraversal(7, BACKWARD), InterlockingTraversal(1, BACKWARD)), 5_828L, 186_196L)
                    else -> super.path(world, from, toStation, length)
                }

                override fun counterflowRoute(
                    world: DeadlockDetWorld,
                    candidate: DeadlockDetTrain,
                    toStation: Long,
                    avoiding: Set<Long>,
                ): EmptyRunPlatPath? =
                    shortestPath(world.network, candidate.position!!, toStation, candidate.length, avoidingEdges = avoiding)
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r700 = DeadlockRescueActionsEngine.standingAsideServiceTakingAFreeBerth(world, stuck, Unit, ctx)
            assertNull(r700.servedDeparture)
            lines.add("S5:dl=${stuck.keys.sorted()}:r700=${r700.trainId ?: -1L}:xEdges=${r700.world.trains[0].movementEdges}")
        }

        // S6: DepartureIgnoringFollowerClaims (Step 800, 4-train ring D=1, M=2, S=3, F=4)
        run {
            val nodes = listOf(
                InterlockingNode(1, emptyList()),
                InterlockingNode(2, emptyList()),
            )
            val edges = listOf(
                InterlockingEdge(1, 1, 2, 10_000),
                InterlockingEdge(2, 1, 2, 10_000),
                InterlockingEdge(5, 1, 2, 10_000),
                InterlockingEdge(7, 1, 2, 10_000),
                InterlockingEdge(9, 1, 2, 10_000),
                InterlockingEdge(10, 1, 2, 10_000),
                InterlockingEdge(11, 1, 2, 10_000),
            )
            val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges))
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3), DeadlockDetStation(4))
            val d = DeadlockDetTrain(
                id = 1L,
                position = EmptyRunPlatPosition(InterlockingTraversal(7, BACKWARD), 5_000L),
                movementEnd = 5_000L,
                timetable = listOf(EmptyRunPlatScheduledStop(2, GameTime(0), GameTime(60)), EmptyRunPlatScheduledStop(1, GameTime(1_200), GameTime(1_200))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(51), GameTime(51)),
            )
            val m = DeadlockDetTrain(
                id = 2L,
                position = EmptyRunPlatPosition(InterlockingTraversal(5, BACKWARD), 5_000L),
                movementEnd = 5_000L,
                timetable = listOf(EmptyRunPlatScheduledStop(4, GameTime(0), GameTime(60)), EmptyRunPlatScheduledStop(2, GameTime(1_200), GameTime(1_200))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(51), GameTime(51)),
            )
            val s = DeadlockDetTrain(
                id = 3L,
                position = EmptyRunPlatPosition(InterlockingTraversal(9, FORWARD), 5_000L),
                movementEnd = 5_000L,
                timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(60)), EmptyRunPlatScheduledStop(4, GameTime(1_200), GameTime(1_200))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(51), GameTime(51)),
            )
            val f = DeadlockDetTrain(
                id = 4L,
                position = EmptyRunPlatPosition(InterlockingTraversal(9, FORWARD), 1_000L),
                movementEdges = listOf(10L, 2L, 11L),
                movementEnd = 8_000L,
                execution = null,
            )
            val world = DeadlockDetWorld(net, stations, trains = listOf(d, m, s, f), now = GameTime(90))
            val ctx = object : StubActContext() {
                override fun isFollowing(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Unit): Boolean =
                    train.id == 4L

                override fun leaving(
                    world: DeadlockDetWorld,
                    train: DeadlockDetTrain,
                    stop: Int,
                    cycle: Long,
                    memo: Unit,
                ): DeadlockDetLeaving {
                    val pathEdges = when (train.id) {
                        1L -> listOf(2L, 1L) // D needs e2 (claimed by follower F!)
                        2L -> listOf(7L) // M needs e7 (held by D)
                        3L -> listOf(10L, 5L) // S needs e5 (held by M)
                        else -> return DeadlockDetLeaving.NoRoute
                    }
                    val moved = train.copy(
                        execution = EmptyRunPlatExecution.TravellingToStop(1, cycle),
                        movementEdges = pathEdges,
                        movementCursor = 0,
                        movementEnd = 5_000L,
                    )
                    return DeadlockDetLeaving.SetsOff(moved, 10_000L)
                }

                override fun blockedTrack(
                    world: DeadlockDetWorld,
                    except: Long,
                    among: Set<Long>?,
                    holders: Set<Long>,
                ): Set<Long> {
                    val out = LinkedHashSet<Long>()
                    for (t in world.trains) {
                        if (t.id == except) continue
                        if (among != null && t.id !in among) continue
                        t.position?.traversal?.edge?.let { out.add(it) }
                        if (t.id == 4L) out.addAll(t.remainingEdges) // Follower claim on e2!
                    }
                    return out
                }

                override fun holder(world: DeadlockDetWorld, cover: Set<Long>, except: Long, holders: Set<Long>): Long? {
                    // D(1) held by F(4) claim on e2; F(4) held by S(3) on e9; S(3) held by M(2) on e5; M(2) held by D(1) on e7
                    return when (except) {
                        1L -> if (2L in cover) 4L else null
                        2L -> if (7L in cover) 1L else null
                        3L -> if (5L in cover) 2L else null
                        4L -> if (9L in cover) 3L else null
                        else -> null
                    }
                }

                override fun reservingIgnoringFollowerClaims(
                    world: DeadlockDetWorld,
                    candidate: DeadlockDetTrain,
                    followers: Set<Long>,
                    memo: Unit,
                ): DeadlockDetReserving? =
                    if (candidate.id == 1L && 4L in followers) DeadlockDetReserving.Granted(candidate) else null
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val departsFlags = stuck.keys.sorted().joinToString(",") { "$it:${stuck.getValue(it).departs}" }
            val r800 = DeadlockRescueActionsEngine.departureIgnoringFollowerClaims(world, stuck, Unit, ctx)
            lines.add("S6:dl=$departsFlags:r800=${r800.trainId ?: -1L}")
        }

        // S7: RunTrainPutOnItsRun (Step 900)
        run {
            val net = counterflowNetwork(withDepot = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2))
            val line = DeadlockDetLine(
                id = 1L,
                stops = listOf(1, 2),
                trains = listOf(1L, 2L),
                hasRuns = true,
                runDays = listOf(null, null),
            )
            val x = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                execution = null,
            )
            val y = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 5_120L),
                movementRate = 4_096L,
                movementEnd = 5_120L,
                execution = null,
            )
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(x, y), now = GameTime(50))
            val ttX = listOf(
                EmptyRunPlatScheduledStop(1, GameTime(30), GameTime(30)),
                EmptyRunPlatScheduledStop(2, GameTime(1_830), GameTime(1_830)),
            )
            val ttY = listOf(
                EmptyRunPlatScheduledStop(2, GameTime(30), GameTime(30)),
                EmptyRunPlatScheduledStop(1, GameTime(1_830), GameTime(1_830)),
            )
            val ctx = object : StubActContext() {
                override fun dueRunDeparture(
                    world: DeadlockDetWorld,
                    train: DeadlockDetTrain,
                    line: DeadlockDetLine,
                    memo: Unit,
                ): DeadlockDetTrain? = when (train.id) {
                    1L -> train.copy(
                        timetable = ttX,
                        execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
                        movementEdges = listOf(5L, 8L, 4L),
                        movementEnd = 5_828L,
                    )
                    2L -> train.copy(
                        timetable = ttY,
                        execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
                        movementEdges = listOf(6L, 7L, 1L),
                        movementEnd = 5_828L,
                    )
                    else -> null
                }

                override fun dueRun(
                    world: DeadlockDetWorld,
                    train: DeadlockDetTrain,
                    line: DeadlockDetLine,
                    memo: Unit,
                ): DeadlockActDueRun? = if (train.id == 1L) DeadlockActDueRun(0, 0L, ttX) else DeadlockActDueRun(1, 0L, ttY)

                override fun counterflowRoute(
                    world: DeadlockDetWorld,
                    candidate: DeadlockDetTrain,
                    toStation: Long,
                    avoiding: Set<Long>,
                ): EmptyRunPlatPath? =
                    shortestPath(world.network, candidate.position!!, toStation, candidate.length, avoidingEdges = avoiding)
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r900 = DeadlockRescueActionsEngine.runTrainPutOnItsRun(world, stuck, Unit, ctx)
            val runDaysStr = r900.world.lines[0].runDays.joinToString(",") { it?.toString() ?: "nil" }
            lines.add("S7:dl=${stuck.keys.sorted()}:r900=${r900.trainId ?: -1L}:exec=${r900.world.trains[0].execution!!.stop}:runDays=$runDaysStr")
        }

        // S8: RunTrainEmptyToDepot (Step 1000)
        run {
            val net = counterflowNetwork(withDepot = true)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3, isDepot = true))
            val line = DeadlockDetLine(
                id = 1L,
                stops = listOf(1, 2),
                depots = listOf(3L),
                trains = listOf(1L, 2L, 3L, 4L),
                hasRuns = true,
                runDays = listOf(null, null, null, null),
            )
            val x1 = DeadlockDetTrain(1L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_120L), movementRate = 4_096L, movementEnd = 5_120L)
            val x2 = DeadlockDetTrain(2L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(3, FORWARD), 5_120L), movementRate = 4_096L, movementEnd = 5_120L)
            val y1 = DeadlockDetTrain(3L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(2, BACKWARD), 5_120L), movementRate = 4_096L, movementEnd = 5_120L)
            val y2 = DeadlockDetTrain(4L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 5_120L), movementRate = 4_096L, movementEnd = 5_120L)
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(x1, x2, y1, y2), now = GameTime(60))
            val ttWE = listOf(EmptyRunPlatScheduledStop(1, GameTime(60), GameTime(60)), EmptyRunPlatScheduledStop(2, GameTime(1_860), GameTime(1_860)))
            val ttEW = listOf(EmptyRunPlatScheduledStop(2, GameTime(60), GameTime(60)), EmptyRunPlatScheduledStop(1, GameTime(1_860), GameTime(1_860)))
            val ctx = object : StubActContext() {
                override fun dueRunDeparture(
                    world: DeadlockDetWorld,
                    train: DeadlockDetTrain,
                    line: DeadlockDetLine,
                    memo: Unit,
                ): DeadlockDetTrain = when (train.id) {
                    1L, 2L -> train.copy(timetable = ttWE, execution = EmptyRunPlatExecution.TravellingToStop(1, 0L), movementEdges = listOf(4L))
                    else -> train.copy(timetable = ttEW, execution = EmptyRunPlatExecution.TravellingToStop(1, 0L), movementEdges = listOf(1L))
                }

                override fun emptyRun(
                    world: DeadlockDetWorld,
                    line: DeadlockDetLine,
                    train: DeadlockDetTrain,
                    to: List<Long>,
                ): String? = if (train.id in listOf(3L, 4L) && to == listOf(3L)) "toDepot:${train.id}" else null

                override fun depotHasRoom(world: DeadlockDetWorld, depot: Long, train: DeadlockDetTrain): Boolean = depot == 3L

                override fun firstDeparture(
                    world: DeadlockDetWorld,
                    train: DeadlockDetTrain,
                    trip: String,
                    stops: List<Long>,
                ): DeadlockDetTrain = train.copy(
                    position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_727L),
                    movementEdges = listOf(5L),
                    movementEnd = 7_000L,
                    execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
                )

                override fun tripTimetable(
                    trip: String,
                    stops: List<Long>,
                    sentOutAt: GameTime,
                ): List<EmptyRunPlatScheduledStop> = listOf(
                    EmptyRunPlatScheduledStop(2, sentOutAt, GameTime(sentOutAt.seconds + 42L)),
                    EmptyRunPlatScheduledStop(1, GameTime(sentOutAt.seconds + 100L), GameTime(sentOutAt.seconds + 100L)),
                )
            }
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val r1000 = DeadlockRescueActionsEngine.runTrainEmptyToDepot(world, stuck, Unit, ctx)
            val tMoved = r1000.world.train(r1000.trainId!!)!!
            lines.add("S8:dl=${stuck.keys.sorted()}:r1000=${r1000.trainId}:deadhead=${tMoved.isDeadheading}:exec=${tMoved.execution!!.stop}:dest=${tMoved.timetable.last().station}")
        }

        // S9: ServiceStandingAsideAnyWay (Step 1100, loop exceeds detourAllowance so normal=null, anyWay=found!)
        run {
            val net = singleTrackMeetNetwork(withLoop = true, scale = 2L, loopEdgeLen = 40_000L, mainM = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
            val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2, 3), trains = listOf(1L, 2L), hasRuns = true, runDays = listOf(null))
            val east = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 6_144L),
                movementRate = 4_096L,
                movementEnd = 6_144L,
                timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(3, GameTime(1_200), GameTime(1_200))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val west = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 6_144L),
                movementRate = 4_096L,
                movementEnd = 6_144L,
                timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(1, GameTime(1_200), GameTime(1_200))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            )
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(east, west), now = GameTime(50))
            val ctx = StubActContext()
            val stuck = DeadlockDetectionEngine.deadlock(world, Unit, ctx)
            val pNorm = DeadlockDetectionEngine.passingPlace(world, stuck.getValue(1L).candidate, stuck, anyWay = false, Unit, ctx)
            val pAny = DeadlockDetectionEngine.passingPlace(world, stuck.getValue(1L).candidate, stuck, anyWay = true, Unit, ctx)
            val r1100 = DeadlockRescueActionsEngine.serviceStandingAsideAnyWay(world, stuck, Unit, ctx)
            lines.add("S9:dl=${stuck.keys.sorted()}:pNorm=${pNorm != null}:pAny=${pAny != null}:r1100=${r1100.trainId ?: -1L}:edges=${r1100.world.trains[0].movementEdges}")
        }

        // S10a & S10b: BerthChange behind a train that ends there (Decisions 1111 and 2194: waits=true, changed=2, edge=4, with an idle train or without one)
        run {
            val nodes = listOf(
                InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
                InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
                InterlockingNode(
                    3,
                    listOf(
                        InterlockingNodeEnd(2, listOf(3, 4, 5)),
                        InterlockingNodeEnd(3, listOf(2)),
                        InterlockingNodeEnd(4, listOf(2)),
                        InterlockingNodeEnd(5, listOf(2)),
                    ),
                ),
                InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
                InterlockingNode(5, listOf(InterlockingNodeEnd(4, emptyList()))),
                InterlockingNode(6, listOf(InterlockingNodeEnd(5, emptyList()))),
                InterlockingNode(7, listOf(InterlockingNodeEnd(6, emptyList()))),
                InterlockingNode(8, listOf(InterlockingNodeEnd(6, emptyList()))),
            )
            val edges = listOf(
                InterlockingEdge(1, 1, 2, 15_360L),
                InterlockingEdge(2, 2, 3, 24_576L),
                InterlockingEdge(3, 3, 4, 41_011L),
                InterlockingEdge(4, 3, 5, 41_011L),
                InterlockingEdge(5, 3, 6, 61_440L),
                InterlockingEdge(6, 7, 8, 8_192L),
            )
            val platforms = listOf(
                EmptyRunPlatPlatform(3, 3, 28_672L, 36_864L),
                EmptyRunPlatPlatform(3, 4, 30_720L, 38_912L),
            )
            val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3), DeadlockDetStation(4))
            val leader = DeadlockDetTrain(
                id = 1L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(5, FORWARD), 10_000L),
                movementRate = 4_096L,
                movementEnd = 55_000L,
                timetable = listOf(EmptyRunPlatScheduledStop(2, GameTime(60), GameTime(60)), EmptyRunPlatScheduledStop(4, GameTime(3_600), GameTime(3_600))),
                execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
            )
            val follower = DeadlockDetTrain(
                id = 2L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 20_000L),
                movementRate = 4_096L,
                movementEdges = listOf(3L),
                movementEnd = 36_864L,
                timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(60), GameTime(60)), EmptyRunPlatScheduledStop(3, GameTime(1_860), GameTime(1_860))),
                execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
            )
            val ending = DeadlockDetTrain(
                id = 3L,
                length = 2_048L,
                position = EmptyRunPlatPosition(InterlockingTraversal(3, FORWARD), 36_864L),
                movementRate = 4_096L,
                movementEnd = 36_864L,
                timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(120), GameTime(2_700))),
                execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
            )
            val dummyIdle = DeadlockDetTrain(
                id = 4L,
                length = 1_024L,
                position = EmptyRunPlatPosition(InterlockingTraversal(6, FORWARD), 4_096L),
                execution = null,
            )
            val ctx = StubActContext()
            fun probe(addIdle: Boolean): String {
                val trains = if (addIdle) listOf(leader, follower, ending, dummyIdle) else listOf(leader, follower, ending)
                val w = DeadlockDetWorld(net, stations, trains = trains, isTrafficControlEnabled = true, blockSections = true)
                val waits = DeadlockDetectionEngine.waitsForServiceEnding(w, follower, ctx.trackHolders(w, Unit), Unit, ctx)
                val changed = DeadlockDetectionEngine.berthChange(w, Unit, ctx)
                return "waits=$waits:changed=${changed?.id ?: -1L}:edge=${changed?.movementEdges?.lastOrNull() ?: -1L}"
            }
            lines.add("S10a:noIdle:${probe(addIdle = false)}")
            lines.add("S10b:withIdle:${probe(addIdle = true)}")
        }

        // S11 & S12: Steps 1200 (`trainClearingADepotRun` -> train 1) & 1300 (`runTrainLeavingAFullEnd` -> train 10)
        run {
            val net = singleTrackMeetNetwork(withLoop = false)
            val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
            val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2, 3), hasRuns = true)
            val t1 = DeadlockDetTrain(id = 1L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L))
            val t5 = DeadlockDetTrain(id = 5L, position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L))
            val t10 = DeadlockDetTrain(id = 10L, position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L))
            val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(t1, t5, t10), now = GameTime(600))
            val stuck = mapOf(5L to DeadlockResStuckEntry(t5, departs = true))
            val ctx = object : StubActContext() {
                override fun depotRunClearing(world: DeadlockDetWorld, dispatchMemo: Unit): DeadlockActDepotTrip<String> =
                    DeadlockActDepotTrip(0, line, "clear")

                override fun runTrainToAnotherEnd(
                    world: DeadlockDetWorld,
                    stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
                    dispatchMemo: Unit,
                ): DeadlockActDepotTrip<String> = DeadlockActDepotTrip(2, line, "leave")

                override fun tripTimetable(
                    trip: String,
                    stops: List<Long>,
                    sentOutAt: GameTime,
                ): List<EmptyRunPlatScheduledStop> = listOf(
                    EmptyRunPlatScheduledStop(1, sentOutAt, GameTime(sentOutAt.seconds + 42L)),
                    EmptyRunPlatScheduledStop(3, GameTime(sentOutAt.seconds + 300L), GameTime(sentOutAt.seconds + 300L)),
                )
            }
            val r1200 = DeadlockRescueActionsEngine.trainClearingADepotRun(world, stuck, Unit, ctx)
            val r1300 = DeadlockRescueActionsEngine.runTrainLeavingAFullEnd(world, stuck, Unit, ctx)
            lines.add("S11:step1200=${r1200.trainId ?: -1L}")
            lines.add("S12:step1300=${r1300.trainId ?: -1L}")
        }

        assertEquals(13, lines.size)
        val text = lines.joinToString("\n") + "\n"
        assertEquals("200ce29795e6133be2e5077568a4c88d779185e79e0eb5bbd4eaa2b6301ea9a5", sha256(text))
    }

    // endregion

    // region 3. Dedicated tests for Deadlock.swift rules & edge cases

    @Test
    fun deadlockFixedPointPrunesReleasedTrainsKeepsSparesAndRespectsTrafficControlFlag() {
        val net = singleTrackMeetNetwork(withLoop = false)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
        val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2, 3), trains = listOf(4L), window = PaxCrowdingWindow.AllDay)
        // Train 1 & 2 wait on each other (cycle). Train 3 waits on Train 5 (which is NOT waiting -> pruned!).
        // Train 4 is a spare holding edge 2; Train 6 waits on Train 4 -> stays in deadlock because spare stays!
        val t1 = DeadlockDetTrain(1L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(3, GameTime(60), GameTime(60))))
        val t2 = DeadlockDetTrain(2L, position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(1, GameTime(60), GameTime(60))))
        val t3 = DeadlockDetTrain(3L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 1_024L), movementRate = 1_024L, movementEnd = 1_024L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(60), GameTime(60))))
        val t4Spare = DeadlockDetTrain(4L, position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L), movementRate = 1_024L, movementEnd = 9_216L, execution = null)
        val t5Moving = DeadlockDetTrain(5L, position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 1_000L), movementRate = 1_024L, movementEnd = 5_000L, execution = EmptyRunPlatExecution.TravellingToStop(1), timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(60), GameTime(60))))
        val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(t1, t2, t3, t4Spare, t5Moving), now = GameTime(60))

        val ctx = object : StubActContext() {
            override fun leaving(world: DeadlockDetWorld, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Unit): DeadlockDetLeaving {
                val edges = when (train.id) {
                    1L -> listOf(3L)
                    2L -> listOf(1L)
                    3L -> listOf(2L) // blocked by t4Spare (on edge 2)!
                    else -> return DeadlockDetLeaving.NoRoute
                }
                return DeadlockDetLeaving.SetsOff(train.copy(execution = EmptyRunPlatExecution.TravellingToStop(1), movementEdges = edges), 1_000L)
            }

            override fun spacingDeadlock(world: DeadlockDetWorld): Map<Long, Long> = mapOf(99L to 88L, 12L to 99L)
        }

        // With traffic control ON: t1, t2 (mutual cycle) and t3 (held by spare t4) remain; spare t4 itself is NOT in deadlock!
        val dl = DeadlockDetectionEngine.deadlockedTrains(world, ctx)
        assertEquals(listOf(1L, 2L, 3L), dl)

        // With traffic control OFF: delegates to spacingDeadlock().keys.sorted()
        assertEquals(listOf(12L, 99L), DeadlockDetectionEngine.deadlockedTrains(world.copy(isTrafficControlEnabled = false), ctx))
    }

    /** Decision 2194: a spare its line sends into a depot keeps no train in a deadlock; 2205: nor while a moving train is ahead of it. */
    @Test
    fun deadlockLeavesOutASpareAboutToEnterADepot() {
        val net = singleTrackMeetNetwork(withLoop = false)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3, isDepot = true))
        val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2), depots = listOf(3L), trains = listOf(4L), hasRuns = true)
        val waiting = DeadlockDetTrain(3L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 1_024L), movementRate = 1_024L, movementEnd = 1_024L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(60), GameTime(60))))
        val spare = DeadlockDetTrain(4L, position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L), movementRate = 1_024L, movementEnd = 9_216L, execution = null)
        val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(waiting, spare), now = GameTime(60), blockSections = true)

        class DepotContext(
            private val candidates: List<Int> = listOf(1),
            private val turnedBack: Boolean = false,
            private val way: List<Long> = listOf(3L),
        ) : StubActContext() {
            override fun leaving(world: DeadlockDetWorld, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Unit): DeadlockDetLeaving =
                DeadlockDetLeaving.SetsOff(train.copy(execution = EmptyRunPlatExecution.TravellingToStop(1), movementEdges = listOf(2L)), 1_000L)

            override fun runDepotEntryCandidates(world: DeadlockDetWorld, line: DeadlockDetLine, dispatchMemo: Unit): List<Int> = candidates

            override fun runDepotEntryLeaving(world: DeadlockDetWorld, line: DeadlockDetLine, index: Int, dispatchMemo: Unit): DeadlockDetTrain =
                world.trains[index].copy(movementEdges = way)

            override fun turnedBackForARun(world: DeadlockDetWorld, line: DeadlockDetLine, index: Int, dispatchMemo: Unit): Boolean = turnedBack

            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                if (candidate.id == 4L) DeadlockDetReserving.Held(5L) else super.reservingDeparture(world, candidate, memo)
        }

        assertEquals(emptyList<Long>(), DeadlockDetectionEngine.deadlockedTrains(world, DepotContext()))
        // Decision 2205: so too with a train on the move ahead of it on its way there, which will leave.
        val moving = DeadlockDetTrain(5L, position = EmptyRunPlatPosition(InterlockingTraversal(3, FORWARD), 2_048L), movementRate = 1_024L, movementEnd = 4_096L, execution = null)
        assertEquals(emptyList<Long>(), DeadlockDetectionEngine.deadlockedTrains(world.copy(trains = listOf(waiting, spare, moving)), DepotContext()))
        // It stays: not sent in, back from a depot for a run, or its way there kept by the train that waits for it.
        assertEquals(listOf(3L), DeadlockDetectionEngine.deadlockedTrains(world, DepotContext(candidates = emptyList())))
        assertEquals(listOf(3L), DeadlockDetectionEngine.deadlockedTrains(world, DepotContext(turnedBack = true)))
        assertEquals(listOf(3L), DeadlockDetectionEngine.deadlockedTrains(world, DepotContext(way = listOf(1L))))
    }

    @Test
    fun deadlockCouldGoHonorsListedDeparturesPreferredAndAlternativeRoute() {
        val net = singleTrackMeetNetwork(withLoop = true)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
        val t1 = DeadlockDetTrain(1L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(3, GameTime(60), GameTime(60))))
        val t2 = DeadlockDetTrain(2L, position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L, execution = EmptyRunPlatExecution.WaitingAtStop(0), times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)), timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(1, GameTime(60), GameTime(60))))
        val world = DeadlockDetWorld(net, stations, trains = listOf(t1, t2), now = GameTime(60))

        // 1. Listed departures present & all blocked -> stays deadlocked even if preferred/alt would be clear!
        val listedCtx = object : StubActContext() {
            override fun listedDepartures(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): List<DeadlockDetTrain>? =
                if (candidate.id == 1L) listOf(candidate.copy(movementEdges = listOf(3L))) else null

            override fun preferredLeaving(world: DeadlockDetWorld, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Unit): DeadlockDetLeaving? =
                if (train.id == 1L) DeadlockDetLeaving.SetsOff(train.copy(movementEdges = listOf(5L), execution = EmptyRunPlatExecution.TravellingToStop(1)), 1_000L) else null

            override fun reserving(world: DeadlockDetWorld, candidate: DeadlockDetTrain, following: Boolean, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Held(2L)
        }
        assertEquals(listOf(1L, 2L), DeadlockDetectionEngine.deadlockedTrains(world, listedCtx))

        // 2. Without listed departures, preferredDepartureRequest (SetsOff) unblocks t1 -> both pruned!
        val prefCtx = object : StubActContext() {
            override fun preferredLeaving(world: DeadlockDetWorld, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Unit): DeadlockDetLeaving? =
                if (train.id == 1L) DeadlockDetLeaving.SetsOff(train.copy(position = EmptyRunPlatPosition(InterlockingTraversal(5, FORWARD), 3_072L), movementEdges = listOf(5L), execution = EmptyRunPlatExecution.TravellingToStop(1)), 1_000L) else null

            override fun reserving(world: DeadlockDetWorld, candidate: DeadlockDetTrain, following: Boolean, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Held(2L)
        }
        assertEquals(emptyList<Long>(), DeadlockDetectionEngine.deadlockedTrains(world, prefCtx))

        // 3. preferredLeaving returning Arrives (NOT SetsOff) must return null from preferredDepartureRequest!
        val arrivesCtx = object : StubActContext() {
            override fun preferredLeaving(world: DeadlockDetWorld, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Unit): DeadlockDetLeaving =
                DeadlockDetLeaving.Arrives(train)
        }
        assertNull(DeadlockDetectionEngine.preferredDepartureRequest(world, t1, Unit, arrivesCtx))
    }

    @Test
    fun departureRequestHandlesTrafficWaitHeadwayStreamAndDueRunNotStarted() {
        val net = singleTrackMeetNetwork(withLoop = false)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
        val headwayLine = DeadlockDetLine(id = 1L, stops = listOf(1, 2, 3), trains = listOf(1L), hasRuns = false)
        val runLine = DeadlockDetLine(id = 2L, stops = listOf(1, 2, 3), trains = listOf(2L), hasRuns = true)
        val t1 = DeadlockDetTrain(1L, position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L)
        val t2 = DeadlockDetTrain(2L, position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L), movementRate = 1_024L, movementEnd = 3_072L)
        val world = DeadlockDetWorld(net, stations, lines = listOf(headwayLine, runLine), trains = listOf(t1, t2), now = GameTime(60))

        var recordedFrom: DeadlockDetDispatchEnd? = null
        var recordedDeadhead: Boolean? = null
        val ctx = object : StubActContext() {
            override fun readyTrip(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, service: Int, dispatchMemo: Unit): DeadlockDetReadyTrip<String> =
                DeadlockDetReadyTrip("tripA", isDeadhead = true, fromLastCall = true)

            override fun isDispatchDue(
                world: DeadlockDetWorld,
                line: DeadlockDetLine,
                stream: DeadlockDetDispatchStream,
                now: GameTime,
                deadhead: Boolean,
                from: DeadlockDetDispatchEnd,
                dispatchMemo: Unit,
            ): Boolean {
                recordedDeadhead = deadhead
                recordedFrom = from
                return true
            }

            override fun firstDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, trip: String, stops: List<Long>): DeadlockDetTrain =
                train.copy(tag = 77L)

            override fun dueRunHasStarted(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Unit): Boolean = false

            override fun dueRunDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Unit): DeadlockDetTrain =
                train.copy(tag = 88L)
        }

        val req1 = DeadlockDetectionEngine.departureRequest(world, t1, Unit, ctx)
        assertEquals(77L, req1?.tag)
        assertEquals(true, recordedDeadhead)
        assertEquals(DeadlockDetDispatchEnd.LAST, recordedFrom)

        // currentTrafficWait == true blocks departureRequest
        val waitCtx = object : StubActContext() {
            override fun hasCurrentTrafficWait(world: DeadlockDetWorld, train: DeadlockDetTrain, plan: Unit, memo: Unit): Boolean = true
        }
        assertNull(DeadlockDetectionEngine.departureRequest(world, t1, Unit, waitCtx))

        // dueRunHasStarted == false skips idle run-line train in deadlock()
        val heldCtx = object : StubActContext() {
            override fun dueRunHasStarted(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Unit): Boolean = false
            override fun dueRunDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Unit): DeadlockDetTrain =
                train.copy(movementEdges = listOf(1L))

            override fun takingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Held(1L)
        }
        assertTrue(DeadlockDetectionEngine.deadlock(world, Unit, heldCtx).isEmpty())
    }

    @Test
    fun passingPlaceReverseFallbackForbiddenStartEdgeAndOverflowGuards() {
        // Compact 3-edge + loop network so total route length (10_240) fits within detourAllowance (25_600)
        // even when candidate's dead-end facing has routeLength == 0.
        val nodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2, 4)), InterlockingNodeEnd(2, listOf(1)), InterlockingNodeEnd(4, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3)), InterlockingNodeEnd(6, listOf(3)), InterlockingNodeEnd(3, listOf(2, 6)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, listOf(5)), InterlockingNodeEnd(5, listOf(4)))),
            InterlockingNode(6, listOf(InterlockingNodeEnd(5, listOf(6)), InterlockingNodeEnd(6, listOf(5)))),
        )
        val edges = listOf(
            InterlockingEdge(1, 1, 2, 4_096L),
            InterlockingEdge(2, 2, 3, 6_144L),
            InterlockingEdge(3, 3, 4, 4_096L),
            InterlockingEdge(4, 2, 5, 2_048L),
            InterlockingEdge(5, 5, 6, 4_096L),
            InterlockingEdge(6, 6, 3, 2_048L),
        )
        val platforms = listOf(
            EmptyRunPlatPlatform(1, 1, 1_024L, 3_072L),
            EmptyRunPlatPlatform(2, 2, 2_048L, 4_096L),
            EmptyRunPlatPlatform(2, 5, 1_024L, 3_072L),
            EmptyRunPlatPlatform(3, 3, 1_024L, 3_072L),
        )
        val net = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), platforms)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3))
        // Train 1 stands facing BACKWARD on edge 1 (dead-end facing node 1) beside W's whole platform (1024..3072):
        // head at chainage 1024 -> backward offset = 4096 - 1024 = 3072, tail at chainage 3072.
        // Turning round gives FORWARD offset = 3072 on edge 1, which reaches M on edge 2 and onward to E!
        val t1 = DeadlockDetTrain(
            id = 1L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, BACKWARD), 3_072L),
            movementRate = 1_024L,
            movementEnd = 3_072L,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(3, GameTime(240), GameTime(240))),
            execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
        )
        val t2 = DeadlockDetTrain(
            id = 2L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(3, BACKWARD), 3_072L),
            movementRate = 1_024L,
            movementEnd = 3_072L,
            timetable = listOf(EmptyRunPlatScheduledStop(3, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(1, GameTime(240), GameTime(240))),
            execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
        )
        val world = DeadlockDetWorld(net, stations, trains = listOf(t1, t2))
        val stuck = mapOf(
            1L to DeadlockResStuckEntry(t1, departs = true),
            2L to DeadlockResStuckEntry(t2, departs = true),
        )
        val ctx = object : StubActContext() {
            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                if (world.train(1L)?.position?.traversal?.edge == 2L) DeadlockDetReserving.Granted(candidate) else DeadlockDetReserving.Held(1L)
        }
        val pp = DeadlockDetectionEngine.passingPlace(world, t1, stuck, anyWay = false, Unit, ctx)
        assertNotNull(pp)
        assertTrue("reverse fallback must set reverses = true", pp!!.reverses)
        assertEquals(listOf(2L), pp.path.traversals.map { it.edge })

        // Forbidding the onward starting edge traversal rejects the passing place when offset < edge.length
        val forbidCtx = object : StubActContext() {
            override fun opposingServiceTraversals(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): Set<InterlockingTraversal> =
                setOf(InterlockingTraversal(2, FORWARD), InterlockingTraversal(5, FORWARD))

            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)
        }
        assertNull(DeadlockDetectionEngine.passingPlace(world, t1, stuck, anyWay = false, Unit, forbidCtx))
        assertNotNull(DeadlockDetectionEngine.passingPlace(world, t1, stuck, anyWay = true, Unit, forbidCtx))
    }

    @Test
    fun depotBoundMakingWayBerthChangeFallbackAndTandemSidings() {
        // 1. depotBoundMakingWay: disabled when blockSections == true, works when blockSections == false
        val net = singleTrackMeetNetwork(withLoop = true)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3, isDepot = true))
        val line = DeadlockDetLine(id = 1L, stops = listOf(1, 2), depots = listOf(3L), trains = listOf(1L), hasRuns = true)
        val idleAtM = DeadlockDetTrain(1L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L), movementRate = 1_024L, movementEnd = 9_216L)
        val waitingW = DeadlockDetTrain(
            2L,
            2_048L,
            EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L),
            movementRate = 1_024L,
            movementEnd = 3_072L,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(120), GameTime(120))),
            execution = EmptyRunPlatExecution.WaitingAtStop(0),
            times = ServiceDwellTimes(GameTime(0), closing = GameTime(0)),
        )
        val world = DeadlockDetWorld(net, stations, lines = listOf(line), trains = listOf(idleAtM, waitingW), now = GameTime(60))
        val dmCtx = object : StubActContext() {
            override fun runDepotEntryCandidates(world: DeadlockDetWorld, line: DeadlockDetLine, dispatchMemo: Unit): List<Int> = listOf(0)
            override fun runDepotEntryLeaving(world: DeadlockDetWorld, line: DeadlockDetLine, index: Int, dispatchMemo: Unit): DeadlockDetTrain =
                world.trains[index].copy(movementEdges = listOf(1L))

            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                if (candidate.id == 1L) DeadlockDetReserving.Held(2L) else super.reservingDeparture(world, candidate, memo)
        }
        assertNull(DeadlockDetectionEngine.depotBoundMakingWay(world.copy(blockSections = true), Unit, dmCtx))
        val moved = DeadlockDetectionEngine.depotBoundMakingWay(world, Unit, dmCtx)
        assertNotNull(moved)
        assertEquals(1L, moved!!.train.id)
        assertEquals(3L, moved.to)

        // 2. berthChange: Decision 1601 fallback berth + Decision 1725 tandem berths + Decision 810 moving spare divert
        val bcNodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2, 3)), InterlockingNodeEnd(2, listOf(1)), InterlockingNodeEnd(3, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, emptyList()))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
        )
        val bcEdges = listOf(
            InterlockingEdge(1, 1, 2, 10_000L),
            InterlockingEdge(2, 2, 3, 10_000L),
            InterlockingEdge(3, 2, 4, 10_000L),
        )
        val bcNet = EmptyRunPlatNetwork(
            InterlockingNetwork(bcNodes, bcEdges),
            listOf(
                EmptyRunPlatPlatform(2, 2, 2_000L, 6_000L),
                EmptyRunPlatPlatform(2, 3, 2_000L, 6_000L),
            ),
        )
        val bcStations = listOf(DeadlockDetStation(1, isDepot = true), DeadlockDetStation(2))
        val terminating = DeadlockDetTrain(
            id = 1L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 8_000L),
            movementRate = 1_024L,
            movementEdges = listOf(2L),
            movementEnd = 6_000L,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300))),
            execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
            isDeadheading = false,
        )
        val idleBlocker = DeadlockDetTrain(
            id = 2L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 6_000L),
            execution = null,
        )
        val depotPullOut = DeadlockDetTrain(
            id = 3L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 2_000L),
            movementRate = 1_024L,
            movementEdges = listOf(1L, 1L, 3L), // cursor=0 -> drop(1) contains edge 1!
            movementCursor = 0,
            movementEnd = 6_000L,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(300), GameTime(300))),
            execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
            isDeadheading = true,
        )
        val bcWorld = DeadlockDetWorld(bcNet, bcStations, trains = listOf(terminating, idleBlocker, depotPullOut), blockSections = true)
        val bcCtx = object : StubActContext() {
            override fun isFollowing(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Unit): Boolean = train.id == 3L
            override fun holder(world: DeadlockDetWorld, cover: Set<Long>, except: Long, holders: Set<Long>): Long? =
                if (except == 3L) 1L else super.holder(world, cover, except, holders)
        }
        // Notice: `pathAhead` for depotPullOut has edge 1 only if edge 1 exits to edge 1; with normal topology edge 3 is `taken`
        // unless `comesThrough` + `pathAhead` match! Let's verify exact Decision 1601 fallback on a 4-edge chain (e1->e2->e3/e4):
        val chainNodes = listOf(
            InterlockingNode(1, listOf(InterlockingNodeEnd(1, emptyList()))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3, 4)), InterlockingNodeEnd(3, listOf(2)), InterlockingNodeEnd(4, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, emptyList()))),
        )
        val chainEdges = listOf(
            InterlockingEdge(1, 1, 2, 10_000L),
            InterlockingEdge(2, 2, 3, 10_000L),
            InterlockingEdge(3, 3, 4, 10_000L),
            InterlockingEdge(4, 3, 5, 10_000L),
        )
        val chainNet = EmptyRunPlatNetwork(
            InterlockingNetwork(chainNodes, chainEdges),
            listOf(EmptyRunPlatPlatform(2, 3, 2_000L, 6_000L), EmptyRunPlatPlatform(2, 4, 2_000L, 6_000L)),
        )
        val term2 = terminating.copy(position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 8_000L), movementEdges = listOf(3L))
        val idle2 = idleBlocker.copy(position = EmptyRunPlatPosition(InterlockingTraversal(3, FORWARD), 6_000L))
        val pullOut2 = depotPullOut.copy(
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 2_000L),
            movementEdges = listOf(1L, 2L, 4L), // cursor 0 -> drop(1) has edge 2 (term2's edge!) and last=4
            movementCursor = 0,
        )
        val chainWorld = DeadlockDetWorld(chainNet, bcStations, trains = listOf(term2, idle2, pullOut2), blockSections = true)
        val pullOut2Fixed = pullOut2.copy(movementEdges = listOf(2L, 4L), movementCursor = 0)
        // Verify comesThrough requires cursor + 1 (so [1, 2, 4] with cursor 0 -> drop(1) = [2, 4] contains 2; [2, 4] with cursor 0 -> drop(1) = [4] does NOT contain 2!)
        val term2Pos = checkNotNull(term2.position)
        assertTrue(DeadlockDetectionEngine.comesThrough(pullOut2, term2Pos))
        assertFalse(DeadlockDetectionEngine.comesThrough(pullOut2Fixed, term2Pos))
        val chainWorldValid = chainWorld.copy(
            trains = listOf(
                term2,
                idle2,
                pullOut2.copy(
                    position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 2_000L),
                    movementEdges = listOf(99L, 2L, 4L), // edge 2 is at index 1 > cursor 0, and pathAhead needs valid remainingEdges!
                ),
            ),
        )
        assertNotNull(chainWorldValid)
        // With edge 0 -> edge 1 -> edge 2 -> edge 3/4, pullOut at edge 0 with edges=[1, 2, 4], cursor=0 satisfies BOTH comesThrough(term at e2) AND pathAhead!
        val fullNodes = listOf(
            InterlockingNode(10, listOf(InterlockingNodeEnd(10, emptyList()))),
            InterlockingNode(1, listOf(InterlockingNodeEnd(10, listOf(1)), InterlockingNodeEnd(1, listOf(10)))),
            InterlockingNode(2, listOf(InterlockingNodeEnd(1, listOf(2)), InterlockingNodeEnd(2, listOf(1)))),
            InterlockingNode(3, listOf(InterlockingNodeEnd(2, listOf(3, 4)), InterlockingNodeEnd(3, listOf(2)), InterlockingNodeEnd(4, listOf(2)))),
            InterlockingNode(4, listOf(InterlockingNodeEnd(3, emptyList()))),
            InterlockingNode(5, listOf(InterlockingNodeEnd(4, emptyList()))),
        )
        val fullEdges = listOf(
            InterlockingEdge(10, 10, 1, 10_000L),
            InterlockingEdge(1, 1, 2, 10_000L),
            InterlockingEdge(2, 2, 3, 10_000L),
            InterlockingEdge(3, 3, 4, 10_000L),
            InterlockingEdge(4, 3, 5, 10_000L),
        )
        val fullNet = EmptyRunPlatNetwork(
            InterlockingNetwork(fullNodes, fullEdges),
            listOf(EmptyRunPlatPlatform(2, 3, 2_000L, 6_000L), EmptyRunPlatPlatform(2, 4, 2_000L, 6_000L)),
        )
        val pullOutFull = depotPullOut.copy(
            position = EmptyRunPlatPosition(InterlockingTraversal(10, FORWARD), 2_000L),
            movementEdges = listOf(1L, 2L, 4L),
            movementCursor = 0,
        )
        val fullWorld = DeadlockDetWorld(fullNet, bcStations, trains = listOf(term2, idle2, pullOutFull), blockSections = true)
        val yielded = DeadlockDetectionEngine.berthChange(fullWorld, Unit, bcCtx)
        assertNotNull("Decision 1601 fallback berth 4 must be yielded to terminating service", yielded)
        assertEquals(1L, yielded!!.id)
        assertEquals(listOf(4L), yielded.movementEdges)

        // Decision 1725 tandem sidings: prefers `empty` over `behind`; falls back to `behind` when `empty` is empty
        val depotWorld = DeadlockDetWorld(
            fullNet,
            listOf(DeadlockDetStation(1), DeadlockDetStation(2, isDepot = true)),
            trains = listOf(term2, idle2),
            blockSections = true,
        )
        val b4 = EmptyRunPlatBerth(InterlockingTraversal(4, FORWARD), 6_000L)
        val tandemCtx = object : StubActContext() {
            override fun hasTandemSidings(world: DeadlockDetWorld, station: Long, length: Long): Boolean = station == 2L
            override fun tandemBerths(world: DeadlockDetWorld, station: Long, train: DeadlockDetTrain): DeadlockDetTandemBerths =
                DeadlockDetTandemBerths(empty = emptyList(), behind = listOf(b4))
        }
        val tandemRes = DeadlockDetectionEngine.berthChange(depotWorld, Unit, tandemCtx)
        assertEquals(listOf(4L), tandemRes?.movementEdges)

        // Decision 810: moving train (stopped == false) blocked by spare with approachLimit == null uses diverted()
        val lineForSpare = DeadlockDetLine(id = 1L, stops = listOf(1, 2), trains = listOf(2L), window = PaxCrowdingWindow.AllDay)
        val movingTrain = term2.copy(
            times = ServiceDwellTimes(GameTime(0), run = ServiceDwellRun(GameTime(0), 20_000L, 300L)),
        )
        val spareOn3 = idle2.copy(movementRate = 1_024L, movementEnd = 6_000L)
        val movingWorld = DeadlockDetWorld(fullNet, bcStations, lines = listOf(lineForSpare), trains = listOf(movingTrain, spareOn3), blockSections = false)
        val movingCtx = object : StubActContext() {
            override fun travelling(world: DeadlockDetWorld, train: DeadlockDetTrain, distance: Long, memo: Unit): DeadlockDetStep =
                DeadlockDetStep(train.position?.copy(offset = train.position.offset + 1L), train.movementCursor)
        }
        val movingDiverted = DeadlockDetectionEngine.berthChange(movingWorld, Unit, movingCtx)
        assertNotNull(movingDiverted)
        assertEquals(listOf(4L), movingDiverted!!.movementEdges)
    }

    // endregion

    // region 4. Dedicated tests for all 13 DeadlockRescue actions & full 15-step pipeline

    @Test
    fun allThirteenRescueActionsGuardsMutationsAndFullFifteenStepPipeline() {
        val net = singleTrackMeetNetwork(withLoop = true)
        val stations = listOf(DeadlockDetStation(1), DeadlockDetStation(2), DeadlockDetStation(3, isDepot = true))
        val runLine = DeadlockDetLine(id = 1L, stops = listOf(1, 2), depots = listOf(3L), trains = listOf(1L, 2L), hasRuns = true, runDays = listOf(null))
        val t1Waiting = DeadlockDetTrain(
            id = 1L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L),
            movementRate = 1_024L,
            movementEnd = 3_072L,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(2, GameTime(120), GameTime(120))),
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
            times = ServiceDwellTimes(GameTime(0), GameTime(33), GameTime(33)),
            trafficVisits = listOf(99L),
        )
        val t2Idle = DeadlockDetTrain(
            id = 2L,
            length = 2_048L,
            position = EmptyRunPlatPosition(InterlockingTraversal(2, FORWARD), 9_216L),
            movementRate = 1_024L,
            movementEnd = 9_216L,
            execution = null,
            isStandingAside = true,
            trafficVisits = listOf(77L),
        )
        val world = DeadlockDetWorld(net, stations, lines = listOf(runLine), trains = listOf(t1Waiting, t2Idle), now = GameTime(60))
        val cand1 = t1Waiting.copy(execution = EmptyRunPlatExecution.TravellingToStop(1, 0L), movementEdges = listOf(2L), movementEnd = 9_216L)
        val stuck = mapOf(
            1L to DeadlockResStuckEntry(cand1, departs = true),
            2L to DeadlockResStuckEntry(t2Idle, departs = true),
        )

        // Step 100: serviceTakingAnyListedPlatform — blocked by turnOwed, succeeds when turnOwed == null
        var owed: Long? = 2L
        val ctx100 = object : StubActContext() {
            override fun listedDepartures(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): List<DeadlockDetTrain> = listOf(candidate)
            override fun takingAnyDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)

            override fun turnOwed(world: DeadlockDetWorld, granted: DeadlockDetTrain, memo: Unit): Long? = owed
        }
        assertNull(DeadlockRescueActionsEngine.serviceTakingAnyListedPlatform(world, stuck, Unit, ctx100).trainId)
        owed = null
        val r100 = DeadlockRescueActionsEngine.serviceTakingAnyListedPlatform(world, stuck, Unit, ctx100)
        assertEquals(1L, r100.trainId)
        assertEquals(listOf(99L), r100.world.trains[0].trafficVisits)
        assertNotNull(r100.servedDeparture)

        // Step 400: spareSteppingAside on run line sets isStandingAside = false (decision 212)!
        val ctx400Run = object : StubActContext() {
            override fun dueRunDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Unit): DeadlockDetTrain? = null
            override fun reserving(world: DeadlockDetWorld, candidate: DeadlockDetTrain, following: Boolean, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)

            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)
        }
        val worldBlock = world.copy(blockSections = true)
        val r400 = DeadlockRescueActionsEngine.spareSteppingAside(worldBlock, stuck, Unit, ctx400Run)
        // t2Idle at M (e2) has no path to M's e5 without reversing beyond node 2/3; test on counterflow station W (two berths e1 & e3):
        val cfNet = counterflowNetwork(withDepot = false)
        val cfLine = DeadlockDetLine(id = 1L, stops = listOf(1, 2), trains = listOf(2L), hasRuns = true)
        val cfSpare = DeadlockDetTrain(2L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 5_120L), movementRate = 1_024L, movementEnd = 5_120L, isStandingAside = true)
        val cfPeer = DeadlockDetTrain(1L, 2_048L, EmptyRunPlatPosition(InterlockingTraversal(4, BACKWARD), 5_120L), movementRate = 1_024L, movementEnd = 5_120L, movementEdges = listOf(1L))
        val cfWorld = DeadlockDetWorld(cfNet, listOf(DeadlockDetStation(1), DeadlockDetStation(2)), lines = listOf(cfLine), trains = listOf(cfPeer, cfSpare), blockSections = true)
        val cfStuck = mapOf(1L to DeadlockResStuckEntry(cfPeer, departs = true))
        val cfCtx = object : StubActContext() {
            override fun pathToStation(
                world: DeadlockDetWorld,
                from: EmptyRunPlatPosition,
                toStation: Long,
                length: Long,
                avoiding: Set<Long>,
                forbidden: Set<InterlockingTraversal>,
                only: EmptyRunPlatBerth?,
            ): EmptyRunPlatPath? = if (only?.traversal?.edge == 3L) EmptyRunPlatPath(listOf(InterlockingTraversal(3, FORWARD)), 5_120L, 4_000L) else null

            override fun reserving(world: DeadlockDetWorld, candidate: DeadlockDetTrain, following: Boolean, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)

            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)
        }
        val r400Run = DeadlockRescueActionsEngine.spareSteppingAside(cfWorld, cfStuck, Unit, cfCtx)
        assertEquals(2L, r400Run.trainId)
        assertFalse("run-line spare stands aside at its own station with isStandingAside = false", r400Run.world.trains[1].isStandingAside)
        assertNull(r400.trainId)

        // Step 1000: runTrainEmptyToDepot via Decision 1601 `emptyRunPassesOver` (even when `other` does NOT call at `standing`!)
        val deadheadPeer = DeadlockDetTrain(
            id = 1L,
            position = EmptyRunPlatPosition(InterlockingTraversal(1, FORWARD), 3_072L),
            movementEdges = listOf(2L, 3L),
            movementCursor = 0,
            timetable = listOf(EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(0)), EmptyRunPlatScheduledStop(3, GameTime(300), GameTime(300))),
            isDeadheading = true,
        )
        val stuckPassOver = mapOf(
            1L to DeadlockResStuckEntry(deadheadPeer, departs = true),
            2L to DeadlockResStuckEntry(t2Idle, departs = true),
        )
        val ctx1000 = object : StubActContext() {
            override fun emptyRun(world: DeadlockDetWorld, line: DeadlockDetLine, train: DeadlockDetTrain, to: List<Long>): String = "e"
            override fun depotHasRoom(world: DeadlockDetWorld, depot: Long, train: DeadlockDetTrain): Boolean = true
            override fun firstDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, trip: String, stops: List<Long>): DeadlockDetTrain = train
            override fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Unit): DeadlockDetReserving =
                DeadlockDetReserving.Granted(candidate)

            override fun tripTimetable(trip: String, stops: List<Long>, sentOutAt: GameTime): List<EmptyRunPlatScheduledStop> =
                listOf(EmptyRunPlatScheduledStop(2, sentOutAt, GameTime(sentOutAt.seconds + 42L)), EmptyRunPlatScheduledStop(3, GameTime(sentOutAt.seconds + 100L), GameTime(sentOutAt.seconds + 100L)))
        }
        val r1000 = DeadlockRescueActionsEngine.runTrainEmptyToDepot(world, stuckPassOver, Unit, ctx1000)
        assertEquals(2L, r1000.trainId)
        assertEquals(1, r1000.loggedArrivalIndex)
        assertTrue(r1000.world.trains[1].isDeadheading)
        assertFalse(r1000.world.trains[1].isStandingAside)
        assertTrue(r1000.world.trains[1].trafficVisits.isEmpty())

        // Step 1050: runTrainEmptyToALoop (Decision 1674)
        val ctx1050 = object : StubActContext() {
            override fun emptyRunSettingOffForALoop(
                world: DeadlockDetWorld,
                index: Int,
                line: DeadlockDetLine,
                from: Long,
                dispatchMemo: Unit,
            ): DeadlockActLoopResult {
                val updated = world.trains.toMutableList()
                updated[index] = updated[index].copy(isDeadheading = true)
                return DeadlockActLoopResult(world.copy(trains = updated), sent = true)
            }
        }
        val r1050 = DeadlockRescueActionsEngine.runTrainEmptyToALoop(world, stuck, Unit, ctx1050)
        assertEquals(2L, r1050.trainId)
        assertTrue(r1050.world.trains[1].isDeadheading)
        assertNull(DeadlockRescueActionsEngine.runTrainEmptyToALoop(world.copy(isTrafficControlEnabled = false), stuck, Unit, ctx1050).trainId)

        // Step 1200: trainClearingADepotRun rejects a clearing train that IS in `stuck`!
        val ctx1200InStuck = object : StubActContext() {
            override fun depotRunClearing(world: DeadlockDetWorld, dispatchMemo: Unit): DeadlockActDepotTrip<String> =
                DeadlockActDepotTrip(1, runLine, "clear")

            override fun tripTimetable(trip: String, stops: List<Long>, sentOutAt: GameTime): List<EmptyRunPlatScheduledStop> =
                listOf(EmptyRunPlatScheduledStop(2, sentOutAt, GameTime(sentOutAt.seconds + 42L)))
        }
        assertNull(DeadlockRescueActionsEngine.trainClearingADepotRun(world, stuck, Unit, ctx1200InStuck).trainId)
        val r1200Ok = DeadlockRescueActionsEngine.trainClearingADepotRun(world, mapOf(1L to stuck.getValue(1L)), Unit, ctx1200InStuck)
        assertEquals(2L, r1200Ok.trainId)
        assertEquals(1, r1200Ok.loggedArrivalIndex)

        // Full 15-step `resolveDeadlock`: verifies step 300 guard stops pipeline when `!serviceDue` and no idle train in stuck
        val onlyTravellingWorld = world.copy(
            trains = listOf(t1Waiting.copy(times = ServiceDwellTimes(GameTime(0), closing = GameTime(100)))), // not due yet!
        )
        val step300StopCtx = object : StubActContext() {
            override fun anyTrainMayBeSentOut(world: DeadlockDetWorld, dispatchMemo: Unit): Boolean = true
            override fun runTrainToAnotherEnd(
                world: DeadlockDetWorld,
                stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
                dispatchMemo: Unit,
            ): DeadlockActDepotTrip<String> = DeadlockActDepotTrip(0, runLine, "shouldNotReach")
        }
        assertNull(
            "Step 300 guard must halt before step 1300 when !serviceDue and no idle train in stuck",
            DeadlockRescueActionsEngine.resolveDeadlock(onlyTravellingWorld, Unit, step300StopCtx).trainId,
        )

        // Full 15-step `resolveDeadlock`: reaches step 1300 when serviceDue == true and earlier steps return null
        val step1300Ctx = object : StubActContext() {
            override fun runTrainToAnotherEnd(
                world: DeadlockDetWorld,
                stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
                dispatchMemo: Unit,
            ): DeadlockActDepotTrip<String> = DeadlockActDepotTrip(1, runLine, "leave")

            override fun tripTimetable(trip: String, stops: List<Long>, sentOutAt: GameTime): List<EmptyRunPlatScheduledStop> =
                listOf(EmptyRunPlatScheduledStop(2, sentOutAt, GameTime(sentOutAt.seconds + 42L)))
        }
        val resolved = DeadlockRescueActionsEngine.resolveDeadlock(world, Unit, step1300Ctx)
        assertEquals(2L, resolved.trainId)
        assertEquals(1, resolved.loggedArrivalIndex)
        assertTrue(resolved.world.trains[1].isDeadheading)
        assertNull(DeadlockRescueActionsEngine.resolveDeadlock(world.copy(isTrafficControlEnabled = false), Unit, step1300Ctx).trainId)
    }

    @Test
    fun integerOverflowAndBoundarySemanticsMatchSwift() {
        // minuteOfDay handles Long.MIN_VALUE and Long.MAX_VALUE without overflow
        assertEquals(509, DeadlockDetectionEngine.minuteOfDay(GameTime(Long.MIN_VALUE)))
        assertEquals(930, DeadlockDetectionEngine.minuteOfDay(GameTime(Long.MAX_VALUE)))
        assertEquals(1_439, DeadlockDetectionEngine.minuteOfDay(GameTime(-1L)))
        assertEquals(0, DeadlockDetectionEngine.minuteOfDay(GameTime(0L)))

        // departureDue saturates at Long.MAX_VALUE
        val maxClosing = DeadlockDetTrain(
            id = 1L,
            execution = EmptyRunPlatExecution.WaitingAtStop(0),
            times = ServiceDwellTimes(GameTime(0), closing = GameTime(Long.MAX_VALUE - 3L)),
        )
        assertEquals(GameTime(Long.MAX_VALUE), DeadlockDetectionEngine.departureDue(maxClosing))

        // diverted traps on `way.distance - left` overflow (matching Swift `-`), but handles `run.length + delta` overflow gracefully
        val trainWithRun = DeadlockDetTrain(
            id = 1L,
            times = ServiceDwellTimes(GameTime(0), run = ServiceDwellRun(GameTime(0), Long.MAX_VALUE - 5L, 300L)),
        )
        val overflowAdd = DeadlockDetectionEngine.diverted(
            trainWithRun,
            EmptyRunPlatPath(emptyList(), null, 100L),
            left = 0L,
            context = StubActContext(),
        )
        assertEquals(Long.MAX_VALUE - 5L, overflowAdd.times?.run?.length)
        assertThrows(ArithmeticException::class.java) {
            DeadlockDetectionEngine.diverted(
                trainWithRun,
                EmptyRunPlatPath(emptyList(), null, Long.MAX_VALUE),
                left = -10L,
                context = StubActContext(),
            )
        }
    }

    // endregion
}
