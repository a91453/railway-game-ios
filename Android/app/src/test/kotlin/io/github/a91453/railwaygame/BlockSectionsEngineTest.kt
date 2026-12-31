package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2136: the block section rules against the boundary tests of
 * `BlockSectionsTests.swift`, `ClearBlockBoundaryTests.swift` and
 * `TickPerf1199Tests.swift` (all in `Tests/GameCoreTests/`), and a save
 * GameCore wrote. Expected values are the ones those tests work out by hand.
 */
class BlockSectionsEngineTest {
    private val engine = BlockSectionsEngine

    private fun forward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.FORWARD)
    private fun backward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.BACKWARD)

    /** A network of [edges], each end listed at its node; the block rules ask only how many end there. */
    private fun network(
        vararg edges: InterlockingEdge,
        platforms: List<BlockSectionsPlatform> = emptyList(),
        fouling: Map<BlockSectionsSpan, Set<BlockSectionsSpan>> = emptyMap(),
    ): BlockSectionsNetwork {
        val nodes = edges.flatMap { listOf(it.from, it.to) }.distinct().sorted().map { id ->
            InterlockingNode(id, edges.filter { it.from == id || it.to == id }.map { InterlockingNodeEnd(it.id, emptyList()) })
        }
        return BlockSectionsNetwork(InterlockingNetwork(nodes, edges.toList()), platforms, fouling)
    }

    private fun stretch(traversal: InterlockingTraversal, from: Long, to: Long) = BlockSectionsStretch(traversal, from, to)
    private fun route(vararg stretches: BlockSectionsStretch) = BlockSectionsRoute.along(stretches.toList())

    /** `n1 ──e1── n2 ──e2── n3 ──e3── n4`, each edge 200,000 long: blocks bound it at 0, 96,000, 192,000 and 200,000. */
    private val line = network(
        InterlockingEdge(1, from = 1, to = 2, length = 200_000),
        InterlockingEdge(2, from = 2, to = 3, length = 200_000),
        InterlockingEdge(3, from = 3, to = 4, length = 200_000),
    )

    /** From 50,000 along e1 east to 150,000 along e3. */
    private val east = route(stretch(forward(1), 50_000, 200_000), stretch(forward(2), 0, 200_000), stretch(forward(3), 0, 150_000))

    // BlockSectionsTests.swift

    @Test
    fun boundariesAreEachEdgesEndsAndEveryBlockFromItsStart() {
        assertEquals(500_000L, east.length)
        val boundaries = listOf<Long>(46_000, 142_000, 150_000, 246_000, 342_000, 350_000, 446_000)
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, east, 0))
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, east, -1))
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, east, 45_999))
        for ((boundary, next) in boundaries.zipWithNext()) {
            assertEquals(boundary, engine.blockBoundaryAtOrBefore(line, east, boundary))
            assertEquals(boundary, engine.blockBoundaryAtOrBefore(line, east, next - 1))
            assertEquals(next, engine.blockBoundaryAfter(line, east, boundary))
            assertEquals(next, engine.blockBoundaryAfter(line, east, next - 1))
        }
        assertEquals(46_000L, engine.blockBoundaryAfter(line, east, 0))
        assertEquals(46_000L, engine.blockBoundaryAfter(line, east, -5_000))
        assertEquals(446_000L, engine.blockBoundaryAtOrBefore(line, east, 499_999))
        assertEquals(446_000L, engine.blockBoundaryAtOrBefore(line, east, 600_000))
        assertNull("none before the route ends", engine.blockBoundaryAfter(line, east, 446_000))
        assertNull(engine.blockBoundaryAfter(line, east, 600_000))
    }

    /** The same boundaries seen the other way: blocks are counted from an edge's `from` node whichever way it is run. */
    @Test
    fun boundariesAreTheSameTheOtherWay() {
        val west = route(stretch(backward(3), 50_000, 200_000), stretch(backward(2), 0, 200_000), stretch(backward(1), 0, 150_000))
        val back = listOf<Long>(54_000, 150_000, 158_000, 254_000, 350_000, 358_000, 454_000)
        for ((boundary, next) in back.zipWithNext()) {
            assertEquals(boundary, engine.blockBoundaryAtOrBefore(line, west, boundary))
            assertEquals(boundary, engine.blockBoundaryAtOrBefore(line, west, next - 1))
            assertEquals(next, engine.blockBoundaryAfter(line, west, boundary))
        }
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, west, 53_999))
        assertNull(engine.blockBoundaryAfter(line, west, 454_000))
    }

    @Test
    fun aJunctionBoundsNoBlock() {
        val turnout = network(
            InterlockingEdge(1, from = 1, to = 2, length = 200_000),
            InterlockingEdge(2, from = 2, to = 3, length = 200_000),
            InterlockingEdge(3, from = 2, to = 4, length = 200_390),
        )
        val e = route(stretch(forward(1), 50_000, 200_000), stretch(forward(2), 0, 150_000))
        assertEquals(142_000L, engine.blockBoundaryAtOrBefore(turnout, e, 149_999))
        assertEquals(142_000L, engine.blockBoundaryAtOrBefore(turnout, e, 245_999))
        assertEquals(246_000L, engine.blockBoundaryAfter(turnout, e, 142_000))
        assertEquals(246_000L, engine.blockBoundaryAtOrBefore(turnout, e, 246_000))
    }

    /** A whole block that ends within 1,024 of a junction does not count; one just that far does, at either end. */
    @Test
    fun noBlockEndsWithinAJunctionsZone() {
        fun boundary(length: Long): Boolean {
            val edge = InterlockingEdge(1, from = 1, to = 2, length = length)
            val at = network(edge, InterlockingEdge(2, 2, 3, 5_000), InterlockingEdge(3, 2, 4, 5_000))
            return engine.isBlockBoundary(at, edge, 96_000)
        }
        assertFalse(boundary(96_000 + 1_023))
        assertTrue(boundary(96_000 + 1_024))

        val edge = InterlockingEdge(1, from = 1, to = 2, length = 200_000)
        val fromJunction = network(edge, InterlockingEdge(2, 1, 3, 5_000), InterlockingEdge(3, 1, 4, 5_000))
        assertTrue(engine.isJunction(fromJunction, 1))
        assertFalse(engine.isJunction(fromJunction, 2))
        assertFalse("not on the network", engine.isJunction(fromJunction, 99))
        assertFalse(engine.isBlockBoundary(fromJunction, edge, 0))
        assertTrue(engine.isBlockBoundary(fromJunction, edge, 200_000))
        assertFalse(engine.isBlockBoundary(fromJunction, edge, 95_999))
    }

    /**
     * The version 56 save, which GameCore wrote two minutes in: T2 follows T1
     * and T3 follows T2, a block at a time. From where the trains stand, the
     * authority worked out here is the last boundary each one's saved
     * reservation reaches, and the spans are the saved ones.
     */
    @Test
    fun theVersion56SaveHoldsTheSameAuthorities() {
        val world = obj(obj(StyleJson.parse(
            StringsAndWiringTestSources.repositoryFile("SaveFixtures/v56-block-sections.json").readText(),
        ))["world"])
        assertEquals(true, world["blockSections"])
        val platforms = list(obj(world["network"])["platforms"]).map(::obj)
            .map { BlockSectionsPlatform(long(it["edge"]), long(it["start"]), long(it["end"])) }
        val track = BlockSectionsNetwork(line.track, platforms)

        class SavedTrain(val edge: Long, val offset: Long, val edges: List<Long>, val end: Long, val held: List<BlockSectionsSpan>) {
            val route = route(
                stretch(forward(edge), offset, 200_000),
                *edges.map { stretch(forward(it), 0, if (it == edges.last()) end else 200_000) }.toTypedArray(),
            )
            val tail = held.first()

            /** How far ahead of this train's head [chainage] along [on] is; the edges run on from each other. */
            fun ahead(on: Long, chainage: Long) = (on - edge) * 200_000 + chainage - offset
        }

        val trains = list(world["trains"]).map(::obj).map { train ->
            val position = obj(obj(train["position"])["onEdge"])
            val movement = obj(train["movement"])
            assertEquals("forward", position["direction"])
            SavedTrain(
                long(position["edge"]), long(position["offset"]), list(movement["edges"]).map(::long), long(movement["end"]),
                list(train["reservation"]).map(::obj).filter { it["edge"] != null }
                    .map { BlockSectionsSpan(long(it["edge"]), long(it["start"]), long(it["end"])) },
            )
        }
        for (held in trains.map { it.held }) {
            for (span in held) assertTrue("$span", span in track.spans(span.edge))
        }

        // T2 takes e2's block to 96,000, T3 the rest of e1 to its end.
        val expected = listOf(2L to 96_000L, 1L to 200_000L)
        for ((pair, end) in trains.zipWithNext().zip(expected)) {
            val (leader, follower) = pair
            val free = follower.ahead(leader.tail.edge, leader.tail.start)
            val authority = engine.followingAuthority(track, follower.route, free, blockSections = true)
            assertEquals(follower.ahead(end.first, end.second), authority)
            assertTrue(authority <= free - BlockSectionsEngine.FOLLOWING_GAP)
            val last = follower.held.last()
            assertTrue("$last", last.edge == end.first && last.start < end.second && end.second <= last.end)
            // It holds all that is due: the next block is not clear yet.
            val reach = checkNotNull(engine.reachToExtend(track, follower.route, authority, blockSections = true))
            assertTrue(reach > free)
        }
    }

    // ClearBlockBoundaryTests.swift

    /**
     * Decision 287: e1's end is 50 m short of J, where the ramp e6 from the
     * up track, 1 in 20 off the line, is within 4 m of it: no block ends
     * there, and the one 1.5 km back is the last on the way to J. The spans
     * that foul are GameCore's to work out; here, those within 5,120 of J.
     */
    @Test
    fun noBlockEndsWhereATrainFoulsTheRampOfATurnout() {
        val edges = arrayOf(
            InterlockingEdge(1, from = 1, to = 2, length = 384_000),
            InterlockingEdge(2, from = 2, to = 3, length = 3_200),
            InterlockingEdge(3, from = 3, to = 4, length = 6_400),
            InterlockingEdge(4, from = 4, to = 5, length = 64_000),
            InterlockingEdge(5, from = 4, to = 6, length = 38_430),
            InterlockingEdge(6, from = 3, to = 7, length = 6_407),
        )
        val ramp = setOf(BlockSectionsSpan(6, 3_203, 4_118))
        val fouling = (engine.spans(1, 384_000).takeLast(2) + engine.spans(2, 3_200)).associateWith { ramp }
        val e = route(
            stretch(forward(1), 200_000, 384_000), stretch(forward(2), 0, 3_200),
            stretch(forward(3), 0, 6_400), stretch(forward(4), 0, 57_600),
        )

        val track = network(*edges, fouling = fouling)
        assertEquals(88_000L, engine.blockBoundaryAtOrBefore(track, e, 184_000))
        assertEquals(88_000L, engine.blockBoundaryAtOrBefore(track, e, e.length - 1))
        assertNull(engine.blockBoundaryAfter(track, e, 88_000))

        val before = network(*edges)
        assertEquals("without the fouling e1's end bounds one", 184_000L, engine.blockBoundaryAtOrBefore(before, e, 184_000))
        assertEquals(184_000L, engine.blockBoundaryAfter(before, e, 88_000))
    }

    /** On a span's end a train holds both spans, so either one's fouling counts; an empty set is none. */
    @Test
    fun aPointIsClearWhenNoSpanThatReachesItFouls() {
        val edge = InterlockingEdge(1, from = 1, to = 2, length = 4_096)
        val other = setOf(BlockSectionsSpan(2, 0, 1_000))
        val track = network(edge, fouling = mapOf(
            BlockSectionsSpan(1, 1_024, 2_048) to other,
            BlockSectionsSpan(1, 3_072, 4_096) to emptySet(),
        ))
        val fouled = listOf<Long>(0, 1_023, 1_024, 1_025, 2_047, 2_048, 2_049, 3_072, 4_096).filterNot { engine.isClear(track, 1, it) }
        assertEquals(listOf<Long>(1_024, 1_025, 2_047, 2_048), fouled)
    }

    /**
     * Where two edges meet and only the first fouls another track, the second
     * one's start bounds a block. Asked at or before exactly that distance,
     * Swift looks no farther than the edge that ends there; one unit on, and
     * looking ahead, it finds the start. Kept as it is.
     */
    @Test
    fun atAJointOnlyTheEdgeThatEndsThereIsAsked() {
        val fouling = mapOf(engine.spans(1, 200_000).last() to setOf(BlockSectionsSpan(9, 0, 1_000)))
        val track = BlockSectionsNetwork(line.track, foulingSpans = fouling)
        assertEquals(142_000L, engine.blockBoundaryAtOrBefore(track, east, 150_000))
        assertEquals(150_000L, engine.blockBoundaryAtOrBefore(track, east, 150_001))
        assertEquals(150_000L, engine.blockBoundaryAfter(track, east, 142_000))
    }

    /** A route that stops part of the way along an edge, right on a whole block, does not count its own end. */
    @Test
    fun aRoutesEndWithinAnEdgeBoundsNoBlock() {
        val on = route(stretch(forward(1), 50_000, 192_000))
        assertEquals(46_000L, engine.blockBoundaryAtOrBefore(line, on, 142_000))
        assertNull(engine.blockBoundaryAfter(line, on, 46_000))
        val back = route(stretch(backward(1), 4_000, 104_000))
        assertEquals(4_000L, engine.blockBoundaryAtOrBefore(line, back, 100_000))
        assertNull(engine.blockBoundaryAfter(line, back, 4_000))
    }

    // Authority and reach

    @Test
    fun anAuthorityEndsShortOfTheTrackAheadAndAtABoundary() {
        assertEquals(174_400L, engine.followingAuthority(line, east, free = 200_000, blockSections = false))
        assertEquals(150_000L, engine.followingAuthority(line, east, free = 200_000, blockSections = true))
        assertEquals(150_000L, engine.followingAuthority(line, east, free = 175_600, blockSections = true))
        assertEquals(142_000L, engine.followingAuthority(line, east, free = 175_599, blockSections = true))
        assertEquals("less than the gap ahead", -15_600L, engine.followingAuthority(line, east, free = 10_000, blockSections = false))
        assertEquals(0L, engine.followingAuthority(line, east, free = 10_000, blockSections = true))
    }

    @Test
    fun theReachIsTheGapBeyondTheNextBoundary() {
        assertEquals(125_601L, engine.reachToExtend(line, east, held = 100_000, blockSections = false))
        assertEquals(167_600L, engine.reachToExtend(line, east, held = 100_000, blockSections = true))
        assertNull("only the whole route will do", engine.reachToExtend(line, east, held = 446_000, blockSections = true))
        assertEquals(Long.MAX_VALUE, engine.reachToExtend(line, east, held = Long.MAX_VALUE - 25_601, blockSections = false))
        assertNull(engine.reachToExtend(line, east, held = Long.MAX_VALUE - 25_600, blockSections = false))
    }

    /** With exactly the reach clear the authority is the next boundary, and with one less it is still the one held. */
    @Test
    fun clearAsFarAsTheReachIsWhatExtendsTheAuthority() {
        for (held in listOf<Long>(0, 46_000, 142_000, 150_000, 246_000, 342_000, 350_000)) {
            val reach = checkNotNull(engine.reachToExtend(line, east, held, blockSections = true))
            assertEquals(engine.blockBoundaryAfter(line, east, held), engine.followingAuthority(line, east, reach, blockSections = true))
            assertEquals(held, engine.followingAuthority(line, east, reach - 1, blockSections = true))
        }
    }

    @Test
    fun aRouteOfNothingOrOffTheNetworkHasNoBoundary() {
        val none = route()
        assertEquals(0L, none.length)
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, none, 100_000))
        assertNull(engine.blockBoundaryAfter(line, none, 0))
        val unknown = route(stretch(forward(9), 0, 200_000))
        assertEquals(0L, engine.blockBoundaryAtOrBefore(line, unknown, 150_000))
        assertNull(engine.blockBoundaryAfter(line, unknown, 0))
    }

    @Test
    fun aRoutesEndsAddUpAndSaturate() {
        assertEquals(listOf<Long>(150_000, 350_000, 500_000), east.ends)
        val long = stretch(forward(1), 0, Long.MAX_VALUE - 1)
        assertEquals(listOf(Long.MAX_VALUE - 1, Long.MAX_VALUE), route(long, stretch(forward(2), 0, 5)).ends)
        assertThrows(IllegalArgumentException::class.java) { BlockSectionsRoute(listOf(long), emptyList()) }
    }

    // Spans

    @Test
    fun spansAreTheFewestEqualPartsCutAtPlatforms() {
        fun ends(spans: List<BlockSectionsSpan>) = listOf(spans.first().start) + spans.map { it.end }
        assertEquals(listOf<Long>(0, 1_024), ends(engine.spans(1, 1_024)))
        assertEquals(listOf<Long>(0, 512, 1_025), ends(engine.spans(1, 1_025)))
        assertEquals(listOf<Long>(0, 833, 1_666, 2_500), ends(engine.spans(1, 2_500)))
        val platforms = listOf(BlockSectionsPlatform(1, 500, 1_666), BlockSectionsPlatform(1, 1_700, 2_500))
        assertEquals(listOf<Long>(0, 500, 833, 1_666, 1_700, 2_500), ends(engine.spans(1, 2_500, platforms)))
        assertThrows(IllegalArgumentException::class.java) { engine.spans(1, 0) }
    }

    // TickPerf1199Tests.swift

    /** Every boundary on [stretch] up to [limit], gathered and sorted: the plain reading of the rule. */
    private fun everyBoundary(track: BlockSectionsNetwork, stretch: BlockSectionsStretch, limit: Long): List<Long> {
        val edge = track.track.edge(stretch.traversal.edge) ?: return emptyList()
        val forward = stretch.traversal.direction == InterlockingDirection.FORWARD
        val low = stretch.from
        val high = minOf(stretch.to, low + limit)
        val ends = { node: Long -> track.track.nodes.single { it.id == node }.ends.size }
        return (listOf(0, edge.length) + (96_000L until edge.length step 96_000L)).distinct()
            .filter { ends(edge.from) <= 2 || it >= 1_024 }
            .filter { ends(edge.to) <= 2 || edge.length - it >= 1_024 }
            .filter { at -> track.spans(edge.id).none { at in it.start..it.end && !track.foulingSpans[it].isNullOrEmpty() } }
            .map { if (forward) it else edge.length - it }
            .filter { it > low || (it == low && low == 0L) }
            .filter { it <= high && (it < stretch.to || stretch.to == edge.length) }
            .sorted().map { it - low }
    }

    private fun assertMatchesEveryBoundary(track: BlockSectionsNetwork, route: BlockSectionsRoute, distance: Long, label: String) {
        val byStretch = route.stretches.mapIndexed { index, stretch ->
            val start = if (index == 0) 0 else route.ends[index - 1]
            everyBoundary(track, stretch, stretch.to - stretch.from).map { start + it }
        }
        val all = byStretch.flatten()
        // Where two stretches meet, "at or before" asks only the one that ends there, as Swift does.
        val asked = 1 + route.ends.count { it < distance }
        val before = if (distance <= 0) 0 else byStretch.take(asked).flatten().lastOrNull { it <= distance } ?: 0
        assertEquals("$label, at or before $distance", before, engine.blockBoundaryAtOrBefore(track, route, distance))
        assertEquals("$label, after $distance", all.firstOrNull { it > maxOf(distance, 0) }, engine.blockBoundaryAfter(track, route, distance))
    }

    /** Edges shorter than a block, two blocks long and between, with a junction at n3. */
    @Test
    fun blockBoundaryFastPathMatchesExhaustive() {
        val track = network(
            InterlockingEdge(1, from = 1, to = 2, length = 50_000),
            InterlockingEdge(2, from = 2, to = 3, length = 192_000),
            InterlockingEdge(3, from = 3, to = 4, length = 230_000),
            InterlockingEdge(4, from = 3, to = 5, length = 20_360),
        )
        val routes = listOf(
            route(stretch(forward(1), 12_000, 50_000), stretch(forward(2), 0, 192_000), stretch(forward(3), 0, 210_000)),
            route(stretch(backward(3), 15_000, 230_000), stretch(backward(2), 0, 192_000), stretch(backward(1), 0, 40_000)),
        )
        for ((index, route) in routes.withIndex()) {
            for (probe in 0..route.length + 10_000 step 17_321) assertMatchesEveryBoundary(track, route, probe, "route $index")
        }
    }

    /** The same over 400 made-up lines (a fixed sequence): any lengths, junctions, fouled spans, platforms and both ways. */
    @Test
    fun blockBoundariesMatchExhaustiveOnManyLines() {
        var seed = 2_136L
        fun next(bound: Long): Long {
            seed = (seed * 1_103_515_245 + 12_345) and 0x7fff_ffff
            return (seed shr 8) % bound
        }
        val lengths = listOf<Long>(900, 95_999, 96_000, 96_001, 97_023, 97_024, 192_000, 288_000)
        var found = 0
        repeat(400) { round ->
            val count = 1 + next(4)
            val main = (1..count).map { id ->
                val length = if (next(2) == 0L) lengths[next(lengths.size.toLong()).toInt()] else 2_000 + next(400_000)
                InterlockingEdge(id, from = id, to = id + 1, length = length)
            }
            val sidings = (1..count + 1).filter { next(4) == 0L }.map { InterlockingEdge(100 + it, from = it, to = 200 + it, length = 3_000) }
            val platforms = main.filter { it.length > 60_000 && next(3) == 0L }
                .map { BlockSectionsPlatform(it.id, 20_000 + next(5_000), 40_000 + next(5_000)) }
            val fouling = main.flatMap { edge ->
                engine.spans(edge.id, edge.length, platforms.filter { it.edge == edge.id }).filter { next(6) == 0L }
            }.associateWith { setOf(BlockSectionsSpan(999, 0, 1_000)) }
            val track = network(*(main + sidings).toTypedArray(), platforms = platforms, fouling = fouling)

            val eastward = next(2) == 0L
            val inOrder = if (eastward) main else main.reversed()
            val stretches = inOrder.mapIndexed { index, edge ->
                val from = if (index == 0) next(edge.length) else 0
                val to = if (index == inOrder.lastIndex) from + next(edge.length - from + 1) else edge.length
                stretch(if (eastward) forward(edge.id) else backward(edge.id), from, to)
            }
            val route = BlockSectionsRoute.along(stretches)
            val label = "line $round"
            val probes = List(12) { next(route.length + 1_000) } + route.ends + route.ends.map { it - 1 }
            for (probe in probes) assertMatchesEveryBoundary(track, route, probe, label)
            generateSequence(engine.blockBoundaryAfter(track, route, 0)) { engine.blockBoundaryAfter(track, route, it) }.forEach {
                found += 1
                for (probe in it - 1..it + 1) assertMatchesEveryBoundary(track, route, probe, label)
            }
        }
        assertTrue("$found boundaries", found > 400)
    }

    // Cross-platform checks

    private fun swift(path: String) =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$path").readText().replace(Regex("//.*"), "")

    @Test
    fun theConstantsAreSwifts() {
        fun constant(file: String, name: String) = checkNotNull(
            Regex("""static let $name: Int64 = ([\d_]+)\s""").find(swift(file)),
        ) { "$name in $file" }.groupValues[1].replace("_", "").toLong()
        assertEquals(constant("BlockSections.swift", "blockLength"), BlockSectionsEngine.BLOCK_LENGTH)
        assertEquals(constant("RouteFollowing.swift", "followingGap"), BlockSectionsEngine.FOLLOWING_GAP)
        assertEquals(constant("RailwayNetwork.swift", "junctionZone"), BlockSectionsEngine.JUNCTION_ZONE)
        assertEquals(constant("RailwayNetwork.swift", "spanLength"), BlockSectionsEngine.SPAN_LENGTH)
    }

    /** Locks the Swift rules without comments or whitespace: when they change, carry the change over, then update this. */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in swift("BlockSections.swift").replace(Regex("\\s+"), "").encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        assertEquals(
            "BlockSections.swift changed: carry it over, then update this lock",
            "aa3b2f654083349d",
            hash.toString(16).padStart(16, '0'),
        )
    }

    private fun obj(value: Any?): Map<*, *> = value as Map<*, *>
    private fun list(value: Any?): List<*> = value as List<*>
    private fun long(value: Any?): Long = (value as StyleJsonNumber).text.toLong()
}
