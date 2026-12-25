package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

private typealias TrackFoulingMap = Map<BlockSectionsSpan, Set<BlockSectionsSpan>>

/**
 * Decision 2141: the clearance and fouling rules against what GameCore's own
 * `TrackClearance.swift` and `TrackFouling.swift` answered, unmodified, when
 * the same cases ran through them on 2026-12-25 (Swift 6.4.3).
 *
 * The readable cases hold Swift's answers as they are. The random ones make
 * the same case from the same seed on both sides, write every answer down line
 * by line, and compare the FNV-1a of the whole text with that of Swift's.
 */
class TrackClearanceFoulingTest {
    private val clearance = TrackClearanceEngine
    private val fouling = TrackFoulingEngine
    private val straight = TrackClearanceCurve.Straight
    private val far: (Long, Long) -> Long? = { _, _ -> null }

    private fun shape(
        from: Long, to: Long, a: TrackClearancePoint, b: TrackClearancePoint, underground: List<TrackClearanceTunnel> = emptyList(),
    ) = TrackClearanceShape(from, to, straight, checkNotNull(TrackClearanceGeometry.of(a, b)), underground)

    private fun at(x: Long, y: Long, z: Long = 0) = TrackClearancePoint(x, y, z)
    private fun plan(x: Long, y: Long) = CatalogPlanPoint(x, y)

    // MARK: Readable cases, Swift's answers

    @Test
    fun tracksCrossWithEightMetresBetweenThemOrSixWhereBothAreTunnels() {
        // Lower and upper in the open; lower a tunnel; upper a tunnel; both.
        val swift = mapOf(
            0L to listOf(false, false, false, false),
            383L to listOf(false, false, false, false),
            384L to listOf(false, false, false, true),
            511L to listOf(false, false, false, true),
            512L to listOf(true, true, true, true),
        )
        val whole = listOf(TrackClearanceTunnel(0, 4_000))
        for ((gap, answers) in swift) {
            val found = listOf(false to false, true to false, false to true, true to true).map { (lower, upper) ->
                val a = shape(1, 2, at(0, 0), at(4_000, 0), if (lower) whole else emptyList())
                val b = shape(3, 4, at(2_000, -2_000, gap), at(2_000, 2_000, gap), if (upper) whole else emptyList())
                assertEquals("either way round", clearance.isClear(a, b), clearance.isClear(b, a))
                clearance.isClear(a, b)
            }
            assertEquals("$gap apart", answers, found)
        }
    }

    @Test
    fun edgesThatShareANodeMayMeetOnlyNearIt() {
        for ((x, clear) in listOf(1_023L to true, 1_024L to false)) {
            val a = shape(1, 2, at(0, 0), at(4_000, 0))
            assertEquals("sharing a node, $x from it", clear, clearance.isClear(a, shape(3, 1, at(x, -2_000), at(x, 2_000))))
            assertFalse("sharing none", clearance.isClear(a, shape(3, 4, at(x, -2_000), at(x, 2_000))))
        }
    }

    @Test
    fun aRampIsJudgedByItsRoundedHeightWhereTheyMeet() {
        val ramp = shape(1, 2, at(0, 0), at(4_096, 0, 1_024))
        for ((x, height, clear) in listOf(Triple(2_045L, 511L, false), Triple(2_046L, 512L, true))) {
            assertEquals(height, ramp.geometry.height(x))
            assertEquals(clear, clearance.isClear(ramp, shape(3, 4, at(x, -500), at(x, 500))))
        }
    }

    @Test
    fun piecesMeetAtACrossingOrAtEveryEndThatLiesOnTheOther() {
        fun meet(p: CatalogPlanPoint, q: CatalogPlanPoint, r: CatalogPlanPoint, s: CatalogPlanPoint) =
            clearance.meetingPoints(p, q, 100, 201, r, s, 1_000, 1_099).map { it.a to it.b }
        assertEquals(listOf(151L to 1_050L), meet(plan(0, 0), plan(10, 0), plan(5, -5), plan(5, 5)))
        assertEquals(listOf(151L to 1_000L), meet(plan(0, 0), plan(10, 0), plan(5, 0), plan(5, 5)))
        assertEquals(listOf(140L to 1_000L, 201L to 1_059L), meet(plan(0, 0), plan(10, 0), plan(4, 0), plan(14, 0)))
        assertEquals(listOf(201L to 1_000L, 201L to 1_000L), meet(plan(0, 0), plan(10, 0), plan(10, 0), plan(20, 0)))
        assertEquals(emptyList<Pair<Long, Long>>(), meet(plan(0, 0), plan(10, 0), plan(11, 0), plan(20, 0)))
        assertEquals(listOf(151L to 1_050L), meet(plan(0, 0), plan(3, 1), plan(0, 1), plan(3, 0)))
    }

    @Test
    fun oneAboveTheOtherAlongAStretchKeepsTheMostAnyPointOfItAsks() {
        // 400 apart: enough while both are in a tunnel, not once the lower comes out at 2,048.
        val over = shape(3, 4, at(1_000, 0, 400), at(3_000, 0, 400), listOf(TrackClearanceTunnel(0, 2_000)))
        for ((end, clear) in listOf(2_048L to false, 4_000L to true)) {
            val under = shape(1, 2, at(0, 0), at(4_000, 0), listOf(TrackClearanceTunnel(0, end)))
            assertEquals(clear, clearance.isClear(under, over))
            assertEquals(clear, clearance.isClear(over, under))
        }
    }

    /** Swift's `testTunnelStretchesOfAnAutomaticEdge` and `testAPortalIsNotUnderground`. */
    @Test
    fun aTunnelStretchHoldsTheEdgesEndButNotItsPortal() {
        val kinds = listOf(
            TrackClearanceSectionKind.SURFACE to 2L, TrackClearanceSectionKind.TUNNEL to 3L, TrackClearanceSectionKind.TUNNEL to 1L,
            TrackClearanceSectionKind.VIADUCT to 1L, TrackClearanceSectionKind.TUNNEL to 2L,
        )
        val length = 9 * 1_024L - 100
        assertEquals(
            listOf(TrackClearanceTunnel(2 * 1_024, 6 * 1_024), TrackClearanceTunnel(7 * 1_024, length)),
            TrackClearanceShape.underground(TrackClearanceStructure.AUTOMATIC, kinds.map { TrackClearanceSection(it.first, it.second) }, length),
        )
        for (structure in TrackClearanceStructure.entries) {
            val expected = if (structure == TrackClearanceStructure.TUNNEL) listOf(TrackClearanceTunnel(0, 500)) else emptyList()
            assertEquals(expected, TrackClearanceShape.underground(structure, emptyList(), 500))
        }

        val a = shape(1, 2, at(0, 0), at(8_192, 0), listOf(TrackClearanceTunnel(2_048, 4_096), TrackClearanceTunnel(6_144, 8_192)))
        assertEquals(
            listOf(2_049L, 4_095L, 8_192L),
            listOf(0L, 2_048, 2_049, 4_095, 4_096, 5_000, 6_144, 8_192).filter { a.isUnderground(it) },
        )
    }

    private fun span(edge: Long, start: Long, end: Long) = BlockSectionsSpan(edge, start, end)

    private val partingNodes = listOf(at(0, 0), at(4_000, 0), at(4_000, 200)).mapIndexed { i, p -> TrackClearanceNode(i + 1L, p) }
    private val partingEdges = listOf(TrackClearanceEdge(1, from = 1, to = 2), TrackClearanceEdge(2, from = 1, to = 3))

    @Test
    fun twoTracksPartingAtANodeFoulSpanBySpan() {
        val swift = SWIFT_PARTING.lines()
        assertEquals(swift, text(fouling.workOutFouling(TrackClearanceNetwork(partingNodes, partingEdges))))
        val platform = TrackClearanceNetwork(partingNodes, partingEdges, listOf(BlockSectionsPlatform(1, 2_100, 2_900)))
        assertEquals("a platform cuts the spans", SWIFT_PARTING_WITH_PLATFORM.lines(), text(fouling.workOutFouling(platform)))
    }

    @Test
    fun tracksAreBesideEachOtherUnderTheSpacingAndTheClearance() {
        for ((gap, z, count) in listOf(Triple(255L, 0L, 34), Triple(256L, 0L, 0), Triple(100L, 511L, 34), Triple(100L, 512L, 0))) {
            val a = TrackFoulingPrepared(shape(1, 2, at(0, 0), at(1_000, 0)))
            val b = TrackFoulingPrepared(shape(3, 4, at(0, gap, z), at(1_000, gap, z)))
            assertEquals("$gap apart, $z over", count, fouling.besidePoints(a, b, 512, far).size)
        }
    }

    @Test
    fun aPointExactlyTheSpacingFromASlantedPieceIsNotClose() {
        val slant = shape(1, 2, at(0, 0), at(1_500, 2_000))
        assertNull("256 from it", fouling.closePoint(at(160, 640), false, 0, slant))
        assertEquals(609L, fouling.closePoint(at(161, 640), false, 0, slant))
        assertEquals(607L, fouling.closePoint(at(160, 639), false, 0, slant))
    }

    @Test
    fun aNodeExactlyTheFoulingLengthAwayIsNear() {
        for ((length, reached, near) in listOf(
            Triple(512L, mapOf(1L to 0L, 2L to 512L), setOf(1L, 2L)),
            Triple(513L, mapOf(1L to 0L), setOf(1L)),
        )) {
            val nodes = listOf(0L, length, length + 512).mapIndexed { i, x -> TrackClearanceNode(i + 1L, at(x, 0)) }
            val network = TrackClearanceNetwork(nodes, listOf(TrackClearanceEdge(1, 1, 2), TrackClearanceEdge(2, 2, 3)))
            assertEquals(reached, fouling.trackDistances(network, 1, 512))
            assertEquals(near, fouling.edgesNear(network, setOf(1L)))
            assertEquals(near, fouling.edgesNear(network, 1, 1))
        }
    }

    @Test
    fun heldTrackFoulsTheSameTrackAndTrackBesideIt() {
        val x = span(1, 0, 1_000)
        val y = span(2, 0, 1_001)
        val spans: TrackFoulingMap = mapOf(x to setOf(y), y to setOf(x))
        val node = TrackFoulingResource.Node(1)
        val a = TrackFoulingResource.Span(x)
        val b = TrackFoulingResource.Span(y)
        assertTrue("the same node", fouling.fouls(emptyMap(), setOf(node), setOf(node)))
        assertTrue("spans that foul", fouling.fouls(spans, setOf(a), setOf(b)))
        assertFalse("without fouling only the same track", fouling.fouls(emptyMap(), setOf(a), setOf(b)))
        assertFalse(fouling.fouls(spans, setOf(a), setOf(TrackFoulingResource.Node(2), TrackFoulingResource.Span(span(2, 1_001, 2_002)))))
        assertTrue("listed twice", fouling.fouls(spans, listOf(node, a, a)) { it == b })
        assertFalse(fouling.fouls(spans, emptySet(), setOf(a)))
    }

    @Test
    fun anEdgeNoTrainCanRunAlongHasNoGeometry() {
        assertNull("one place in plan", TrackClearanceGeometry.of(at(5, 5), at(5, 5, 100)))
        assertNull("beyond the limit", TrackClearanceGeometry.of(at(0, 0), at((1L shl 29) + 1, 0)))
        assertNotNull(TrackClearanceGeometry.of(at(0, 0), at(1L shl 29, 0)))
        val onItsEnd = TrackClearanceCurve.Cubic(plan(0, 0), plan(500, 100))
        assertNull("a control point on its end", TrackClearanceGeometry.of(at(0, 0), at(1_000, 0), onItsEnd))
        fun ramp(rise: Long, length: Long, t0: Long, t1: Long) =
            TrackClearanceGeometry.of(at(0, 0), at(length, 0, rise), straight, TrackClearanceProfile(t0, t1))
        assertNotNull(ramp(100, 1_000, 400, 600))
        assertNull("transitions longer than the edge", ramp(100, 1_000, 400, 601))
        assertNull("a transition on a level edge", ramp(0, 1_000, 1, 0))
        assertNull("a negative transition", ramp(100, 1_000, -1, 0))
        assertNotNull(ramp(1L shl 13, 1L shl 24, 0, 0))
        assertNull("too high", ramp((1L shl 13) + 1, 1L shl 24, 0, 0))
        assertNull("too long", ramp(1, (1L shl 24) + 1, 0, 0))
        assertThrows(IllegalArgumentException::class.java) { ramp(100, 1_000, 0, 0)!!.height(1_001) }
    }

    // MARK: The same random cases on both sides

    /** SplitMix64, as Swift's tests use it. */
    private class Generator(seed: Long) {
        private var state = seed.toULong()

        fun below(bound: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % bound.toULong()).toLong()
        }

        fun <T> pick(list: List<T>): T = list[below(list.size.toLong()).toInt()]
    }

    private fun fnv(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16).padStart(16, '0')
    }

    /** [counts] says first what kind of case differs, and that the cases cover both answers. */
    private fun assertSwifts(digest: String, lines: Int, counts: List<Int>, found: List<String>, foundCounts: List<Int>) {
        assertEquals(counts, foundCounts)
        assertEquals(lines, found.size)
        assertEquals(digest, fnv(found.joinToString("") { it + "\n" }))
    }

    private fun text(p: CatalogPlanPoint) = "${p.x},${p.y}"
    private fun text(p: TrackClearancePoint) = "${p.x},${p.y},${p.z}"
    private fun text(span: BlockSectionsSpan) = "${span.edge}:${span.start}-${span.end}"
    private fun text(line: TrackClearanceLine) = line.points.zip(line.distances).joinToString(" ") { (p, d) -> "${text(p)}@$d" }
    private fun text(points: List<TrackFoulingPoints>) = points.joinToString(" ") { "${it.a},${it.b}" }
    private val spanOrder = compareBy<BlockSectionsSpan>({ it.edge }, { it.start }, { it.end })

    private fun text(spans: TrackFoulingMap): List<String> = spans.keys.sortedWith(spanOrder).map { span ->
        text(span) + " > " + spans.getValue(span).sortedWith(spanOrder).joinToString(" ") { text(it) }
    }

    @Test
    fun theIntegerArithmeticIsSwifts() {
        val random = Generator(2_141)
        val exact = TrackClearanceFixedPoint
        val lines = List(3_000) { k ->
            val c = 1 + random.below(if (k % 2 == 0) 1L shl 62 else 1_000)
            val a = random.below(c + 1)
            val b = random.below(if (k % 3 == 0) 1L shl 25 else 5_000)
            val m = random.below(1L shl 61) - (1L shl 60)
            val d = 1 + random.below(if (k % 2 == 0) 1L shl 40 else 9)
            val r = random.below(if (k % 2 == 0) 1L shl 62 else 2_000)
            val small = random.below(41) - 20
            "${exact.roundedProduct(a, b, c)} ${exact.roundedDivision(m, d)} ${exact.roundedDivision(small, d)} " +
                "${exact.roundedSquareRoot(r)} ${exact.roundedShift(m, 9 + 3 * (k % 8))}"
        }
        assertSwifts("29bed558c03c4d5a", 3_000, emptyList(), lines, emptyList())
    }

    @Test
    fun productsAreComparedIn128Bits() {
        val random = Generator(128)
        fun big(v: Long) = java.math.BigInteger.valueOf(v)
        var less = 0
        repeat(2_000) { k ->
            val (a, b, c) = List(3) { random.below(if (k % 2 == 0) Long.MAX_VALUE else 1L shl 33) }
            // Half of them next to each other, where the low 64 bits decide.
            val d = if (k % 4 < 2) random.below(1L shl 61) else (big(a) * big(b) / big(maxOf(c, 1))).min(big(Long.MAX_VALUE)).toLong()
            val expected = big(a) * big(b) < big(c) * big(d)
            if (expected) less += 1
            assertEquals("$a * $b < $c * $d", expected, TrackClearanceFixedPoint.isProductLess(a, b, c, d))
        }
        assertTrue("$less less", less in 200..1_800)
    }

    @Test
    fun meetingPointsAreSwifts() {
        val random = Generator(30)
        val counts = MutableList(5) { 0 }
        val lines = mutableListOf<String>()
        for (k in 0..<6_000) {
            var v = List(8) { if (k % 3 == 0) random.below(1L shl 30) - (1L shl 29) else random.below(7) }
            if (k % 3 == 2) {
                // All on one line.
                val x = random.below(4_001) - 2_000
                val y = random.below(4_001) - 2_000
                val origin = v
                v = List(4) { random.below(12) }.flatMap { listOf(origin[0] + x * it, origin[1] + y * it) }
            }
            val (p, q, r, s) = v.chunked(2) { plan(it[0], it[1]) }
            val a0 = random.below(1_000)
            val a1 = a0 + 1 + random.below(5_000)
            val b0 = random.below(1_000)
            val b1 = b0 + 1 + random.below(5_000)
            if (p == q || r == s) continue
            val meetings = clearance.meetingPoints(p, q, a0, a1, r, s, b0, b1)
            counts[meetings.size] += 1
            lines += meetings.joinToString(" ") { "${it.a},${it.b}" }
        }
        assertSwifts("cb8d9f389108ffc3", 5_600, listOf(3_217, 940, 1_078, 332, 33), lines, counts)
    }

    private val heights = listOf<Long>(0, 0, 0, 0, 383, 384, 511, 512, -384, -1_024)
    private val structures = listOf(
        TrackClearanceStructure.SURFACE, TrackClearanceStructure.ELEVATED, TrackClearanceStructure.BRIDGE, TrackClearanceStructure.TUNNEL,
        TrackClearanceStructure.TUNNEL, TrackClearanceStructure.AUTOMATIC, TrackClearanceStructure.AUTOMATIC,
    )
    private val kinds = TrackClearanceSectionKind.entries + List(2) { TrackClearanceSectionKind.TUNNEL }

    private fun position(random: Generator): TrackClearancePoint {
        val x = random.below(6_144)
        val y = random.below(2_048)
        return at(x, y, random.pick(heights))
    }

    private fun curve(random: Generator, a: TrackClearancePoint, b: TrackClearancePoint): TrackClearanceCurve {
        val kind = random.below(5)
        if (kind < 2) return straight
        if (kind == 4L) {
            val (c1, c2) = List(2) {
                val x = random.below(6_144)
                plan(x, random.below(2_048))
            }
            return TrackClearanceCurve.Cubic(c1, c2)
        }
        val y1 = a.y + random.below(769) - 384
        val y2 = b.y + random.below(769) - 384
        return TrackClearanceCurve.Cubic(plan(a.x + (b.x - a.x) / 3, y1), plan(a.x + 2 * (b.x - a.x) / 3, y2))
    }

    private fun profile(random: Generator, a: TrackClearancePoint, b: TrackClearancePoint): TrackClearanceProfile {
        val t0 = random.below(400)
        val t1 = random.below(400)
        val kind = random.below(3)
        return if (a.z == b.z || kind == 0L) TrackClearanceProfile() else TrackClearanceProfile(if (kind == 1L) 0 else t0, t1)
    }

    private fun carried(random: Generator): Pair<TrackClearanceStructure, List<TrackClearanceSection>> {
        val structure = random.pick(structures)
        if (structure != TrackClearanceStructure.AUTOMATIC) return structure to emptyList()
        return structure to List((1 + random.below(5)).toInt()) {
            val kind = random.pick(kinds)
            TrackClearanceSection(kind, 1 + random.below(3))
        }
    }

    @Test
    fun theGeometryTheRulesStandOnIsSwifts() {
        val random = Generator(29)
        val counts = mutableListOf(0, 0)
        val lines = mutableListOf<String>()
        repeat(500) {
            val a = position(random)
            val b = position(random)
            val curve = curve(random, a, b)
            val profile = profile(random, a, b)
            val (structure, sections) = carried(random)
            val g = TrackClearanceGeometry.of(a, b, curve, profile)
            if (g == null) {
                counts[0] += 1
                lines += "nil"
                return@repeat
            }
            counts[1] += 1
            lines += text(TrackClearanceLine(g.points, g.distances))
            val shape = TrackClearanceShape(1, 2, curve, g, TrackClearanceShape.underground(structure, sections, g.length))
            val box = shape.box
            lines += "${text(box.minimum)} ${text(box.maximum)} ${box.lowest} ${box.highest} | " +
                shape.underground.joinToString(" ") { "${it.start}-${it.end}" }
            val probes = listOf(0, g.length) + List(6) { random.below(g.length + 1) } + shape.underground.flatMap { listOf(it.start, it.end) }
            lines += probes.joinToString(" ") { text(g.position(it)) + if (shape.isUnderground(it)) "u" else "" }
            val start = random.below(g.length)
            lines += text(g.stretch(start, start + 1 + random.below(g.length - start)))
            lines += clearance.runs(g.points, (0..<g.points.lastIndex).toList())
                .joinToString(" ") { "${it.pieces.first()}-${it.pieces.last()}:${text(it.minimum)}:${text(it.maximum)}" }
        }
        assertSwifts("2a62f6b6f30f9619", 2_424, listOf(19, 481), lines, counts)
    }

    @Test
    fun pairsOfEdgesAreClearAndBesideEachOtherWhereSwiftSays() {
        val random = Generator(1_709)
        val counts = MutableList(4) { 0 }
        val lines = mutableListOf<String>()
        for (k in 0..<1_500) {
            val nodes = List(4) { position(random) }
            val shapes = List(2) {
                val from = random.below(4)
                val to = random.below(4)
                val (a, b) = nodes[from.toInt()] to nodes[to.toInt()]
                val curve = curve(random, a, b)
                val profile = profile(random, a, b)
                val (structure, sections) = carried(random)
                TrackClearanceGeometry.of(a, b, curve, profile)?.let {
                    TrackClearanceShape(from, to, curve, it, TrackClearanceShape.underground(structure, sections, it.length))
                }
            }.filterNotNull()
            if (shapes.size < 2) {
                counts[0] += 1
                lines += "nil"
                continue
            }
            val (a, b) = shapes
            val clear = clearance.isClear(a, b)
            counts[if (clear) 1 else 2] += 1
            val way: (Long, Long) -> Long? = { x, y -> if (k % 2 == 0) null else (x + y) * 100 }
            val beside = fouling.besidePoints(a, b, 512, way)
            if (beside.isNotEmpty()) counts[3] += 1
            lines += "$clear ${clearance.isClear(b, a)}"
            lines += text(beside)
            lines += text(fouling.besidePoints(TrackFoulingPrepared(a), TrackFoulingPrepared(b), 512, way))
        }
        assertSwifts("69ceffa2cd8ef99b", 3_080, listOf(710, 693, 97, 506), lines, counts)
    }

    /** A network built edge by edge, its fouling kept up after each change as GameCore does. */
    private inner class Built {
        val nodes = mutableListOf<TrackClearanceNode>()
        val edges = mutableListOf<TrackClearanceEdge>()
        val platforms = mutableListOf<BlockSectionsPlatform>()
        var network = TrackClearanceNetwork(emptyList(), emptyList())
        var spans: TrackFoulingMap = emptyMap()

        fun addNode(position: TrackClearancePoint) = TrackClearanceNode(nodes.size + 1L, position).also { nodes += it }

        fun change(changed: Set<Long>?, change: () -> Unit) {
            change()
            network = TrackClearanceNetwork(nodes.toList(), edges.toList(), platforms.toList())
            if (changed != null) spans = fouling.foulingAfterChange(network, spans, changed)
        }

        fun add(edge: TrackClearanceEdge) {
            change(null) { edges += edge }
            spans = fouling.foulingAfterChange(network, spans, fouling.edgesNear(network, edge.from, edge.to) + edge.id)
        }

        fun remove(edge: TrackClearanceEdge) = change(fouling.edgesNear(network, edge.from, edge.to)) {
            edges -= edge
            platforms.removeAll { it.edge == edge.id }
        }
    }

    @Test
    fun networksConflictAndFoulAsSwiftsDoThroughEveryChange() {
        val random = Generator(53)
        val counts = MutableList(6) { 0 }
        val lines = mutableListOf<String>()
        fun numbers(ids: Set<Long>) = ids.sorted().joinToString(" ")
        repeat(40) { round ->
            lines += "round $round"
            val built = Built()
            repeat((8 + random.below(12)).toInt()) { addRandomEdge(random, built, lines, counts) }
            assertEquals("kept up and worked out at once", fouling.workOutFouling(built.network), built.spans)
            counts[2] += built.spans.size
            lines += text(built.spans)
            val pair = clearance.firstConflictingPair(built.network)
            if (pair != null) counts[3] += 1
            lines += if (pair != null) "conflict ${pair.first} ${pair.second}" else "no conflict"
            val boxes = built.edges.map { built.network.shape(it.id)!!.box }
            for (margin in listOf(0L, 256L)) {
                lines += TrackClearanceBox.pairsInReach(boxes, margin).joinToString(" ") { "${it.first},${it.second}" }
            }
            repeat(3) {
                val start = random.pick(built.nodes).id
                for (reach in listOf(512L, 4_096L)) {
                    lines += fouling.trackDistances(built.network, start, reach).toSortedMap().entries.joinToString(" ") { "${it.key}=${it.value}" }
                }
            }
            // 999 is on no network.
            lines += numbers(fouling.edgesNear(built.network, List(3) { random.pick(built.nodes).id }.toSet() + 999))
            repeat(10) {
                val (x, y) = List(2) {
                    listOf(TrackFoulingResource.Node(random.pick(built.nodes).id)) +
                        List(3) { TrackFoulingResource.Span(random.pick(built.network.spans(random.pick(built.edges).id))) }
                }
                val answer = fouling.fouls(built.spans, x.toSet(), y.toSet())
                if (answer) counts[4] += 1
                if (answer && (x intersect y.toSet()).isEmpty()) counts[5] += 1
                lines += "$answer ${fouling.fouls(built.spans, x) { it in y }} ${fouling.fouls(built.spans, y.toSet(), x.toSet())}"
            }
            repeat(3) {
                val edge = random.pick(built.edges)
                lines += "remove ${edge.id} near " + numbers(fouling.edgesNear(built.network, edge.from, edge.to))
                built.remove(edge)
                assertEquals(fouling.workOutFouling(built.network), built.spans)
                lines += text(built.spans)
            }
        }
        assertSwifts("f32d304fe73a1e55", 5_249, listOf(125, 1, 1_090, 38, 253, 117), lines, counts)
    }

    private var nextEdge = 0L

    /** Lays an edge however it lies, crossing and running close to others, as no command would. */
    private fun addRandomEdge(random: Generator, built: Built, lines: MutableList<String>, counts: MutableList<Int>) {
        if (built.edges.isEmpty()) nextEdge = 0
        val kind = random.below(6)
        val from = if (built.nodes.size > 2 && kind < 3) random.pick(built.nodes) else built.addNode(position(random))
        val a = from.position
        val to = if (built.nodes.size > 3 && kind == 0L) {
            random.pick(built.nodes)
        } else {
            val dx = if (random.below(3) == 0L) 60 + random.below(400) else 600 + random.below(3_000)
            val dy = random.below(513) - 256
            val z = if (random.below(4) == 0L) random.pick(heights) else a.z
            built.addNode(at(a.x + dx, a.y + dy, z))
        }
        val b = to.position
        val curve = curve(random, a, b)
        val profile = profile(random, a, b)
        val (structure, sections) = carried(random)
        val hasPlatform = random.below(4) == 0L
        val g = TrackClearanceGeometry.of(a, b, curve, profile)
        if (g == null) {
            lines += "nil"
            return
        }
        val conflict = clearance.firstConflict(built.network, from.id, to.id, curve, g, structure, sections)
        val plain = clearance.firstConflict(built.network, from.id, to.id, curve, g)
        if (conflict != null) counts[0] += 1
        if (conflict != plain) counts[1] += 1
        val id = ++nextEdge
        built.add(TrackClearanceEdge(id, from.id, to.id, curve, profile, structure, sections))
        if (hasPlatform && g.length > 1_100) {
            built.change(setOf(id)) { built.platforms += BlockSectionsPlatform(id, 100, 100 + 1 + random.below(1_000)) }
        }
        lines += "$id ${conflict ?: 0} ${plain ?: 0} near " + fouling.edgesNear(built.network, from.id, to.id).sorted().joinToString(" ")
    }

    // MARK: Cross-platform checks

    private fun swift(path: String) =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText().replace(Regex("//.*"), "")

    @Test
    fun theConstantsAreSwifts() {
        fun constant(file: String, name: String): Long {
            val value = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)(?: << (\d+))?\s""").find(swift(file))) { "$name in $file" }
            return value.groupValues[1].replace("_", "").toLong() shl (value.groupValues[2].toIntOrNull() ?: 0)
        }
        val geometry = "Geometry/TrackGeometry.swift"
        assertEquals(constant("Geometry/TrackProfile.swift", "overheadClearance"), TrackClearanceEngine.OVERHEAD_CLEARANCE)
        assertEquals(constant("Geometry/TrackProfile.swift", "compactClearance"), TrackClearanceEngine.COMPACT_CLEARANCE)
        assertEquals(constant("Railway/RailwayNetwork.swift", "junctionZone"), TrackClearanceEngine.JUNCTION_ZONE)
        assertEquals(constant("Economy/GameEconomy.swift", "trackPricingLength"), TrackClearanceEngine.TRACK_PRICING_LENGTH)
        assertEquals(constant("Geometry/TrackClearance.swift", "runLength"), TrackClearanceEngine.RUN_LENGTH.toLong())
        assertEquals(constant("Railway/RailwayNetwork.swift", "trackSpacing"), TrackFoulingEngine.TRACK_SPACING)
        assertEquals(constant("Geometry/TrackFouling.swift", "foulingLength"), TrackFoulingEngine.FOULING_LENGTH)
        assertEquals(constant("Geometry/TrackSpacing.swift", "checkpointStep"), TrackFoulingEngine.CHECKPOINT_STEP)
        assertEquals(constant("Geometry/WorldCoordinate.swift", "limit"), TrackClearancePoint.LIMIT)
        assertEquals(constant(geometry, "minimumSamples"), TrackClearanceGeometry.MINIMUM_SAMPLES)
        assertEquals(constant(geometry, "maximumSamples"), TrackClearanceGeometry.MAXIMUM_SAMPLES)
        assertEquals(constant(geometry, "sampleSpacing"), TrackClearanceGeometry.SAMPLE_SPACING)
        assertEquals(constant(geometry, "maximumRise"), TrackClearanceGeometry.MAXIMUM_RISE)
        assertEquals(constant(geometry, "maximumSlopingLength"), TrackClearanceGeometry.MAXIMUM_SLOPING_LENGTH)
    }

    /**
     * Locks the Swift the engines are carried over from, without comments or
     * whitespace: when one changes, carry the change over, run the cases above
     * through the new Swift, then update this. The three after the first two are
     * the geometry and spacing the rules stand on.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val locks = mapOf(
            "TrackClearance.swift" to "16f46440567454ba",
            "TrackFouling.swift" to "b25c3b5ce6968514",
            "TrackSpacing.swift" to "71bda0665191bed9",
            "TrackGeometry.swift" to "0d35d247926da63b",
            "FixedPoint.swift" to "d319b1115f2bcff8",
        )
        val now = locks.mapValues { (file, _) -> fnv(swift("Geometry/$file").replace(Regex("\\s+"), "")) }
        assertEquals("Swift changed: carry it over, then update this lock", locks, now)
    }

    private companion object {
        val SWIFT_PARTING = """
            1:0-1000 > 2:0-1001
            1:1000-2000 > 2:1001-2002
            1:2000-3000 > 2:2002-3003
            1:3000-4000 > 2:3003-4005
            2:0-1001 > 1:0-1000
            2:1001-2002 > 1:1000-2000
            2:2002-3003 > 1:2000-3000
            2:3003-4005 > 1:3000-4000
        """.trimIndent()

        val SWIFT_PARTING_WITH_PLATFORM = """
            1:0-1000 > 2:0-1001
            1:1000-2000 > 2:1001-2002
            1:2000-2100 > 2:2002-3003
            1:2100-2900 > 2:2002-3003
            1:2900-3000 > 2:2002-3003
            1:3000-4000 > 2:3003-4005
            2:0-1001 > 1:0-1000
            2:1001-2002 > 1:1000-2000
            2:2002-3003 > 1:2000-2100 1:2100-2900 1:2900-3000
            2:3003-4005 > 1:3000-4000
        """.trimIndent()
    }
}
