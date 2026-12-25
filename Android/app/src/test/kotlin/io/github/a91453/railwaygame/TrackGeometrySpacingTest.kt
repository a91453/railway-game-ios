package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigInteger
import java.security.MessageDigest

/**
 * Decision 2166: the Android ports of the last four files of GameCore's
 * geometry.
 *
 * - `Geometry/FixedPoint.swift` -> [FixedPoint]
 * - `Geometry/WideInteger.swift` -> [WideInteger]
 * - `Geometry/TrackGeometry.swift` -> [TrackGeometry]
 * - `Geometry/TrackSpacing.swift` -> [TrackSpacing], [TrackSpacingNetwork]
 *
 * 1. The four Swift files are locked (comments and whitespace stripped), and
 *    constants are read from the Swift sources;
 * 2. Hand-worked cases of each rule, with its limits, and what is refused;
 * 3. Swift 6.4.4 golden sweeps: the whole of GameCore, unmodified, was run on
 *    seeded random values; the same seeds here must give the same lines, all
 *    of them (their count and SHA-256).
 */
class TrackGeometrySpacingTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun refused(block: () -> Unit) {
        assertThrows(IllegalArgumentException::class.java) { block() }
    }

    private fun overflows(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    private fun at(x: Long, y: Long, z: Long = 0) = WorldCoordinate(x, y, z)
    private fun plan(x: Long, y: Long) = CatalogPlanPoint(x, y)
    private fun cubic(c1: CatalogPlanPoint, c2: CatalogPlanPoint) = TrackClearanceCurve.Cubic(c1, c2)

    // region 1. Source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "FixedPoint.swift" to "e32e0224c79cc931a679e53ce2d8612edb30ba1e68abd4cfd9b7aff7521c4397",
            "WideInteger.swift" to "5037c5b14a3ba6aaab7187885e93dc9a9f419e0586cc3b6590e846c43735b7f1",
            "TrackGeometry.swift" to "e1d534a0f8514fc914c7ed03a87dc2c5b922fb0201f18e25e5c2d1cd7a616f62",
            "TrackSpacing.swift" to "97ec536c6765c1ea729228a21f0f5fb7a8d65df16ed619325c6c0b9c0f33a071",
        )
        for ((file, expected) in locks) {
            val bare = swift("Geometry/$file").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare))
        }
    }

    @Test
    fun theConstantsAreSwifts() {
        fun constant(file: String, name: String): Long {
            val value = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)(?: << (\d+))?\s""").find(swift(file))) { "$name in $file" }
            return value.groupValues[1].replace("_", "").toLong() shl (value.groupValues[2].toIntOrNull() ?: 0)
        }
        val geometry = "Geometry/TrackGeometry.swift"
        assertEquals(constant(geometry, "minimumSamples"), TrackGeometry.MINIMUM_SAMPLES)
        assertEquals(constant(geometry, "maximumSamples"), TrackGeometry.MAXIMUM_SAMPLES)
        assertEquals(constant(geometry, "sampleSpacing"), TrackGeometry.SAMPLE_SPACING)
        assertEquals(constant(geometry, "maximumRise"), TrackGeometry.MAXIMUM_RISE)
        assertEquals(constant(geometry, "maximumSlopingLength"), TrackGeometry.MAXIMUM_SLOPING_LENGTH)
        assertEquals(constant("Railway/RailwayNetwork.swift", "partingReach"), TrackSpacing.PARTING_REACH)
        assertEquals(constant("Railway/RailwayNetwork.swift", "trackSpacing"), TrackFoulingEngine.TRACK_SPACING)
        assertEquals(constant("Geometry/TrackSpacing.swift", "checkpointStep"), TrackFoulingEngine.CHECKPOINT_STEP)
        assertEquals(constant("Geometry/TrackSpacing.swift", "cellSize"), TrackSpacing.Pieces.CELL_SIZE)
    }

    // endregion

    // region 2. FixedPoint

    @Test
    fun rootsAndHalvesRoundAsSwiftDoes() {
        assertEquals(listOf(0L, 1L, 1L, 1L, 2L), (0L..4L).map(FixedPoint::squareRoot))
        assertEquals(listOf(0L, 1L, 1L, 2L, 2L), (0L..4L).map(FixedPoint::roundedSquareRoot))
        assertEquals(3_037_000_499L, FixedPoint.squareRoot(Long.MAX_VALUE))
        assertEquals(3_037_000_500L, FixedPoint.roundedSquareRoot(Long.MAX_VALUE))
        // Halves go up, toward positive infinity, for either sign.
        assertEquals(listOf(-2L, -1L, -1L, 0L, 0L, 1L, 1L, 2L), (-4L..3L).map { FixedPoint.roundedShift(it, 1) })
        assertEquals(listOf(-2L, -1L, -1L, 0L, 0L, 1L, 1L, 2L), (-4L..3L).map { FixedPoint.roundedDivision(it, 2) })
        assertEquals(listOf(-1L, 0L, 0L, 0L, 1L), (-2L..2L).map { FixedPoint.roundedDivision(it, 3) })
        assertEquals(Long.MAX_VALUE, FixedPoint.roundedProduct(Long.MAX_VALUE, Long.MAX_VALUE, Long.MAX_VALUE))
        assertEquals("a half goes up", 3L, FixedPoint.roundedProduct(5, 1, 2))
        assertEquals(0L, FixedPoint.greatestCommonDivisor(0, 0))
        assertEquals(6L, FixedPoint.greatestCommonDivisor(-12, 18))
        assertEquals(Long.MAX_VALUE, FixedPoint.greatestCommonDivisor(-Long.MAX_VALUE, 0))
    }

    /** Each of these stops Swift, run one at a time there: 15 of the 39 cases. */
    @Test
    fun fixedPointRefusesWhereSwiftTraps() {
        refused { FixedPoint.squareRoot(-1) }
        refused { FixedPoint.roundedSquareRoot(-1) }
        overflows { FixedPoint.roundedShift(Long.MAX_VALUE, 1) }
        refused { FixedPoint.roundedDivision(1, 0) }
        overflows { FixedPoint.roundedDivision(Long.MAX_VALUE / 2 + 1, 1) }
        overflows { FixedPoint.roundedDivision(Long.MAX_VALUE / 2, 2) }
        overflows { FixedPoint.roundedDivision(Long.MIN_VALUE / 2 - 1, 3) }
        overflows { FixedPoint.roundedDivision(-5, Long.MAX_VALUE / 2 + 1) }
        refused { FixedPoint.roundedProduct(-1, 1, 1) }
        refused { FixedPoint.roundedProduct(1, 1, 0) }
        overflows { FixedPoint.roundedProduct(Long.MAX_VALUE, 2, 1) }
        overflows { FixedPoint.roundedProduct(Long.MAX_VALUE, 4, 1) }
        overflows { FixedPoint.roundedProduct(Long.MAX_VALUE, Long.MAX_VALUE - 1, Long.MAX_VALUE - 2) }
        overflows { FixedPoint.greatestCommonDivisor(Long.MIN_VALUE, 1) }
        overflows { FixedPoint.greatestCommonDivisor(0, Long.MIN_VALUE) }
        // Swift only documents this one; no caller shifts by anything else.
        refused { FixedPoint.roundedShift(1, 0) }
        refused { FixedPoint.roundedShift(1, 63) }
    }

    @Test
    fun theEarlierPartialPortsGiveTheSameAnswers() {
        val random = Generator(141)
        repeat(20_000) {
            val n = random.positive()
            assertEquals(FixedPoint.squareRoot(n), WorldCoordFixedPoint.squareRoot(n))
            assertEquals(FixedPoint.roundedSquareRoot(n), WorldCoordFixedPoint.roundedSquareRoot(n))
            assertEquals(FixedPoint.roundedSquareRoot(n), TrackClearanceFixedPoint.roundedSquareRoot(n))
            val m = random.signed(2)
            assertEquals(FixedPoint.greatestCommonDivisor(n, m), WorldCoordFixedPoint.greatestCommonDivisor(n, m))
            val d = 1 + random.below(1L shl 60)
            assertEquals(FixedPoint.roundedDivision(m, d), TrackClearanceFixedPoint.roundedDivision(m, d))
            assertEquals(FixedPoint.roundedProduct(d / 3, n, d), TrackClearanceFixedPoint.roundedProduct(d / 3, n, d))
            assertEquals(FixedPoint.roundedShift(m, 30), TrackClearanceFixedPoint.roundedShift(m, 30))
        }
    }

    // endregion

    // region 2. WideInteger

    private val two64 = BigInteger.ONE.shiftLeft(64)
    private val two128 = BigInteger.ONE.shiftLeft(128)
    private fun big(v: ULong) = BigInteger(v.toString())
    private fun big(v: WideInteger) = big(v.high) * two64 + big(v.low)

    @Test
    fun wordsCarryAndBorrow() {
        val most = WideInteger(ULong.MAX_VALUE, ULong.MAX_VALUE)
        val one = WideInteger.of(1uL)
        assertEquals(WideInteger(1uL, 0uL), WideInteger.of(ULong.MAX_VALUE) + one)
        assertEquals(WideInteger.of(ULong.MAX_VALUE), WideInteger(1uL, 0uL) - one)
        assertEquals(WideInteger.ZERO, most - most)
        assertEquals(WideInteger(ULong.MAX_VALUE - 1uL, 1uL), WideInteger.product(ULong.MAX_VALUE, ULong.MAX_VALUE))
        assertEquals(ULong.MAX_VALUE, most.squareRoot())
        assertEquals(WideInteger(1uL, 1uL), most.dividedRoundingDown(ULong.MAX_VALUE))
        assertEquals("words are compared without a sign", true, WideInteger.of(Long.MAX_VALUE) < WideInteger.of(1uL shl 63))
        assertEquals(Long.MAX_VALUE, WideInteger.of(Long.MAX_VALUE).long)
        assertEquals(most, most.shiftedLeft(0))
        assertEquals(WideInteger.of(3uL), WideInteger(1uL, 1uL shl 63).shiftedRight(63))
    }

    /** Each of these stops Swift, run one at a time there: 16 of the 39 cases. */
    @Test
    fun wideIntegersRefuseWhereSwiftTraps() {
        val most = WideInteger(ULong.MAX_VALUE, ULong.MAX_VALUE)
        val one = WideInteger.of(1uL)
        refused { WideInteger.of(-1L) }
        refused { WideInteger.product(-1L, 1L) }
        overflows { most + one }
        overflows { WideInteger(ULong.MAX_VALUE, 0uL) + WideInteger(1uL, 0uL) }
        refused { one - WideInteger.of(2uL) }
        refused { most.multiplied(2uL) }
        refused { WideInteger(1uL shl 63, ULong.MAX_VALUE).multiplied(2uL) }
        refused { WideInteger(1uL, ULong.MAX_VALUE).multiplied(ULong.MAX_VALUE) }
        refused { one.multiplied(-1L) }
        refused { one.dividedRoundingDown(0uL) }
        refused { one.dividedRoundingDown(-1L) }
        refused { one.shiftedLeft(64) }
        refused { one.shiftedRight(-1) }
        refused { WideInteger(2uL, 0uL).shiftedLeft(63) }
        refused { WideInteger(1uL, 0uL).long }
        refused { WideInteger.of(1uL shl 63).long }
        overflows { WideInteger.divideFullWidth(1uL, 0uL, 1uL) }
        overflows { WideInteger.divideFullWidth(0uL, 1uL, 0uL) }
    }

    /** The written-out 128-bit arithmetic against the library's big integers, overflow included. */
    @Test
    fun wideIntegersAgreeWithBigIntegers() {
        val random = Generator(128)
        // Words of every size, and the ones next to a digit's edges.
        val edges = listOf(0uL, 1uL, 2uL, 0x7FFF_FFFFuL, 0x8000_0000uL, 0xFFFF_FFFFuL, 0x1_0000_0000uL, 1uL shl 63, (1uL shl 63) - 1uL, ULong.MAX_VALUE - 1uL, ULong.MAX_VALUE, 0xFFFF_FFFF_0000_0000uL)
        fun word() = if (random.below(3) == 0L) edges[random.below(edges.size.toLong()).toInt()] else random.word()
        val counts = IntArray(4)
        repeat(60_000) {
            val a = WideInteger(word(), word())
            val b = WideInteger(word(), word())
            val f = word()
            assertEquals(big(a).compareTo(big(b)), a.compareTo(b))
            assertEquals(big(f) * big(a.low), big(WideInteger.product(f, a.low)))
            if (big(a) + big(b) < two128) assertEquals(big(a) + big(b), big(a + b)) else { counts[0]++; overflows { a + b } }
            if (a >= b) assertEquals(big(a) - big(b), big(a - b)) else { counts[1]++; refused { a - b } }
            if (big(a) * big(f) < two128) { counts[2]++; assertEquals(big(a) * big(f), big(a.multiplied(f))) } else refused { a.multiplied(f) }
            if (f > 0uL) assertEquals(big(a) / big(f), big(a.dividedRoundingDown(f)))
            if (a.high < f) {
                counts[3]++
                val (quotient, remainder) = big(a).divideAndRemainder(big(f))
                assertEquals(WideInteger.Division(quotient.toLong().toULong(), remainder.toLong().toULong()), WideInteger.divideFullWidth(a.high, a.low, f))
            }
            val shift = random.below(64).toInt()
            assertEquals(big(a).shiftRight(shift), big(a.shiftedRight(shift)))
            if (big(a).shiftLeft(shift) < two128) assertEquals(big(a).shiftLeft(shift), big(a.shiftedLeft(shift))) else refused { a.shiftedLeft(shift) }
        }
        assertTrue("every case came up: ${counts.toList()}", counts.all { it > 5_000 })
    }

    // endregion

    // region 2. TrackGeometry

    @Test
    fun anEdgeNoTrainCanRunAlongHasNoGeometry() {
        assertNull("no length", TrackGeometry.of(at(5, 5), at(5, 5)))
        assertNull("only a height between its ends", TrackGeometry.of(at(5, 5), at(5, 5, 100)))
        assertNotNull("a unit long", TrackGeometry.of(at(5, 5), at(5, 6)))
        val limit = WorldCoordinate.LIMIT
        assertNotNull(TrackGeometry.of(at(-limit, -limit), at(limit, limit)))
        assertNull(TrackGeometry.of(at(0, 0), at(limit + 1, 0)))
        assertNull(TrackGeometry.of(at(0, 0, -limit - 1), at(9, 0)))
        assertNull("a control point on its end", TrackGeometry.of(at(0, 0), at(1_000, 0), cubic(plan(0, 0), plan(500, 100))))
        assertNull("a control point on its end", TrackGeometry.of(at(0, 0), at(1_000, 0), cubic(plan(500, 100), plan(1_000, 0))))
        assertNull("a control point beyond the limit", TrackGeometry.of(at(0, 0), at(1_000, 0), cubic(plan(limit + 1, 0), plan(500, 0))))
        assertNull("it doubles back on itself", TrackGeometry.of(at(0, 0), at(1_000, 0), cubic(plan(3_000, 0), plan(-2_000, 0))))

        fun ramp(rise: Long, length: Long, t0: Long, t1: Long) = TrackGeometry.of(at(0, 0), at(length, 0, rise), profile = TrackProfile(t0, t1))
        assertNotNull(ramp(100, 1_000, 400, 600))
        assertNull("transitions longer than the edge", ramp(100, 1_000, 400, 601))
        assertNull("no overflow", ramp(100, 1_000, Long.MAX_VALUE, Long.MAX_VALUE))
        assertNull("a transition on a level edge", ramp(0, 1_000, 1, 0))
        assertNull("a negative transition", ramp(100, 1_000, 0, -1))
        assertNotNull(ramp(-(1L shl 13), 1L shl 24, 0, 1L shl 24))
        assertNull("too high", ramp(-(1L shl 13) - 1, 1L shl 24, 0, 0))
        assertNull("too long", ramp(1, (1L shl 24) + 1, 0, 0))
        assertNotNull("a level edge may be longer", ramp(0, (1L shl 24) + 1, 0, 0))
    }

    @Test
    fun aQuarterTurnIsSampledFinely() {
        // A quarter circle of 6,400 (100 m): its length is about 6,400 * pi / 2 = 10,053.
        val turn = checkNotNull(TrackGeometry.of(at(0, 0), at(6_400, 6_400), cubic(plan(3_534, 0), plan(6_400, 2_866))))
        assertEquals("the control polygon is 11,121 long: 256 pieces", 257, turn.points.size)
        assertTrue("${turn.length}", turn.length in 10_000..10_120)
        assertEquals(WorldCoordPlanVector(3_534, 0), turn.startDirection)
        assertEquals(WorldCoordPlanVector(0, -3_534), turn.endDirection)
        val middle = turn.location(turn.length / 2).position
        val radius = FixedPoint.roundedSquareRoot(middle.x * middle.x + (6_400 - middle.y) * (6_400 - middle.y))
        assertTrue("$radius from its centre", radius in 6_390..6_410)
        for (index in 1..turn.distances.lastIndex) assertTrue(turn.distances[index] > turn.distances[index - 1])
    }

    @Test
    fun samplesAreAsManyAsTheCurveIsLong() {
        fun pieces(length: Long) = TrackGeometry.of(at(0, 0), at(length, 0), cubic(plan(length / 4, 0), plan(length / 2, 0)))!!.points.size - 1
        assertEquals(8, pieces(512))
        assertEquals(16, pieces(516))
        assertEquals(1_024, pieces(1L shl 20))
        assertEquals("a longer curve has no more", 1_024, pieces(1L shl 28))
        assertTrue("a short curve drops repeated points", pieces(4) < 8)
        assertEquals("a straight edge is one piece however long", 1, TrackGeometry.of(at(0, 0), at(1L shl 28, 0))!!.points.size - 1)
    }

    @Test
    fun aRampEasesInAndOut() {
        val ramp = checkNotNull(TrackGeometry.of(at(0, 0, 10), at(1_000, 0, 40), profile = TrackProfile(200, 400)))
        // D = 2,000 - 200 - 400 = 1,400: 60 in 1,400 between the transitions.
        assertEquals(TrackProfileGrade(3, 70), ramp.steepestGrade)
        assertEquals(listOf(10L, 11L, 14L, 21L, 31L, 40L), listOf(0L, 100L, 200L, 350L, 600L, 1_000L).map(ramp::height))
        assertEquals(TrackProfileGrade.LEVEL, ramp.grade(0))
        assertEquals(TrackProfileGrade(3, 140), ramp.grade(100))
        assertEquals(TrackProfileGrade(3, 70), ramp.grade(200))
        assertEquals(TrackProfileGrade(3, 140), ramp.grade(800))
        assertEquals(TrackProfileGrade.LEVEL, ramp.grade(1_000))
        fun segments(geometry: TrackGeometry?) = geometry!!.segments.map { Triple(it.kind, it.start, it.end) }
        val kinds = TrackProfileSegment.Kind.entries.associateBy { it.rawValue }
        val transition = kinds.getValue("transition")
        assertEquals(listOf(Triple(transition, 0L, 200L), Triple(kinds["up"], 200L, 600L), Triple(transition, 600L, 1_000L)), segments(ramp))
        assertEquals(listOf(Triple(kinds["down"], 0L, 1_000L)), segments(TrackGeometry.of(at(0, 0, 40), at(1_000, 0))))
        assertEquals(listOf(Triple(kinds["level"], 0L, 1_000L)), segments(TrackGeometry.of(at(0, 0, 40), at(1_000, 0, 40))))
        val curvesOnly = TrackGeometry.of(at(0, 0), at(1_000, 0, 40), profile = TrackProfile(300, 700))
        assertEquals("no steady climb", listOf(Triple(transition, 0L, 300L), Triple(transition, 300L, 1_000L)), segments(curvesOnly))
    }

    @Test
    fun goingBackwardTurnsTheWayAndTheGradeRound() {
        val ramp = checkNotNull(TrackGeometry.of(at(0, 0), at(300, 400, 50)))
        val there = ramp.location(100, InterlockingDirection.FORWARD)
        assertEquals(TrackLocation(at(60, 80, 10), WorldCoordPlanVector(300, 400), TrackProfileGrade(1, 10)), there)
        val back = ramp.location(400, InterlockingDirection.BACKWARD)
        assertEquals(TrackLocation(at(60, 80, 10), WorldCoordPlanVector(-300, -400), TrackProfileGrade(-1, 10)), back)
        assertEquals(listOf(at(60, 80, 10), at(300, 400, 50)), ramp.points(100, 500))
        assertEquals("equal by value", ramp, TrackGeometry.of(at(0, 0), at(300, 400, 50)))
    }

    /**
     * Decision 2183: a part of a slanted edge whose ends round to one place is
     * still a line of two points; as a stretch, which the clearance rules divide
     * by the length of, it has no piece.
     */
    @Test
    fun thePointsOfAShortSlantedPartAreTwo() {
        val slant = checkNotNull(TrackGeometry.of(at(0, 0), at(100, 100)))
        assertEquals(141L, slant.length)
        // 100 x 70 / 141 = 49.6 and 100 x 71 / 141 = 50.4, both rounded to 50.
        assertEquals(listOf(at(50, 50), at(50, 50)), slant.points(70, 71))
        assertEquals(TrackGeometryStretch(listOf(at(50, 50)), listOf(70L)), slant.stretch(70, 71))
        assertEquals(slant.points, slant.points(0, 141))
        val level = checkNotNull(TrackGeometry.of(at(0, 0), at(100, 0)))
        assertEquals(listOf(at(70, 0), at(71, 0)), level.points(70, 71))
        for (geometry in listOf(slant, level)) {
            for (start in 0 until geometry.length) {
                for (end in start + 1..minOf(geometry.length, start + 3)) {
                    val ends = listOf(geometry.location(start).position, geometry.location(end).position)
                    assertEquals(ends, geometry.points(start, end))
                }
            }
        }
    }

    /** Each of these stops Swift, run one at a time there: 8 of the 39 cases, with a pair of one edge. */
    @Test
    fun distancesOffTheEdgeAreRefused() {
        val level = checkNotNull(TrackGeometry.of(at(0, 0), at(100, 0)))
        refused { level.location(101) }
        refused { level.location(-1) }
        refused { level.location(101, InterlockingDirection.BACKWARD) }
        refused { level.height(101) }
        refused { level.grade(-1) }
        refused { level.stretch(5, 5) }
        refused { level.stretch(5, 101) }
        refused { TrackEdgePair.of(1, 1) }
    }

    // endregion

    // region 2. TrackSpacing

    private fun node(id: Long, x: Long, y: Long, z: Long = 0) = TrackClearanceNode(id, TrackClearancePoint(x, y, z))

    private fun network(nodes: List<TrackClearanceNode>, edges: List<TrackClearanceEdge>, exemptions: List<TrackEdgePair> = emptyList()) =
        TrackSpacingNetwork(TrackClearanceNetwork(nodes, edges), exemptions)

    private fun parallel(gap: Long, z: Long = 0, structure: TrackClearanceStructure = TrackClearanceStructure.SURFACE) = network(
        listOf(node(1, 2_048, 8_192), node(2, 14_336, 8_192), node(3, 2_048, 8_192 + gap, z), node(4, 14_336, 8_192 + gap, z)),
        listOf(TrackClearanceEdge(1, 1, 2, structure = structure), TrackClearanceEdge(2, 3, 4, structure = structure)),
    )

    /** Swift's `testParallelTracksKeepFourMetresApart` and `testTracksCloseInPlanMayPassOverEachOtherWithClearance`. */
    @Test
    fun parallelTracksKeepFourMetresApartOrTheClearance() {
        val pair = listOf(TrackEdgePair.of(2, 1))
        assertEquals("255 apart", pair, parallel(255).tooClosePairs())
        assertEquals("256 apart", emptyList<TrackEdgePair>(), parallel(256).tooClosePairs())
        assertEquals("one over the other, 511 up", pair, parallel(0, 511).tooClosePairs())
        assertEquals("one over the other, 512 up", emptyList<TrackEdgePair>(), parallel(0, 512).tooClosePairs())
        val tunnel = TrackClearanceStructure.TUNNEL
        assertEquals("tunnels, 383 up", pair, parallel(128, 383, tunnel).tooClosePairs())
        assertEquals("tunnels, 384 up (decision 1709)", emptyList<TrackEdgePair>(), parallel(128, 384, tunnel).tooClosePairs())
    }

    @Test
    fun aNewEdgeNamesTheLowestNumberedOneItIsTooCloseTo() {
        val three = network(
            listOf(node(1, 0, 0), node(2, 9_000, 0), node(3, 0, 300), node(4, 9_000, 300), node(5, 0, 600), node(6, 9_000, 600)),
            listOf(TrackClearanceEdge(1, 1, 2), TrackClearanceEdge(2, 3, 4), TrackClearanceEdge(3, 5, 6)),
        )
        fun first(y: Long): Long? {
            val geometry = TrackClearanceGeometry.of(TrackClearancePoint(100, y), TrackClearancePoint(8_000, y))!!
            return three.firstTooClose(8, 9, TrackClearanceCurve.Straight, geometry)
        }
        assertEquals(listOf(1L, 2L, 3L, null), listOf(150L, 450L, 855L, 856L).map(::first))
        assertEquals("three tracks 300 apart keep the spacing", emptyList<TrackEdgePair>(), three.tooClosePairs())
        assertNull(three.firstTooClose(2, emptySet()))
        assertNull("no such edge", three.firstTooClose(9, emptySet()))
    }

    /** Swift's `testTracksBesideEachOtherFarAlongTheTrackKeepTheSpacing`. */
    @Test
    fun tracksMayPartWithin512MetresAlongThem() {
        for ((gap, allowed) in listOf(200L to true, 201L to false)) {
            val hairpin = network(
                listOf(node(1, 2_048, 4_096), node(2, 18_332, 4_096), node(3, 18_332, 4_096 + gap), node(4, 2_048, 4_096 + gap)),
                listOf(TrackClearanceEdge(1, 1, 2), TrackClearanceEdge(2, 2, 3), TrackClearanceEdge(3, 3, 4)),
            )
            assertEquals("$gap apart", if (allowed) emptyList() else listOf(TrackEdgePair.of(1, 3)), hairpin.tooClosePairs())
            assertEquals(if (allowed) null else 1L, hairpin.firstTooClose(3, emptySet()))
            assertNull("the other is passed over", hairpin.firstTooClose(3, setOf(1)))
        }
    }

    /** Swift's `testAnEdgeTwoTracksPartByCannotBeRemoved`, and an exempt pair joined within the reach. */
    @Test
    fun removingAnEdgeMayLeaveTwoTooClose() {
        val nodes = listOf(node(1, 8_192, 16_384), node(2, 10_240, 16_384), node(3, 20_480, 16_384), node(4, 20_480, 17_152))
        val edges = listOf(TrackClearanceEdge(1, 1, 2), TrackClearanceEdge(2, 2, 3), TrackClearanceEdge(3, 1, 4))
        val ladder = network(nodes, edges)
        assertEquals(emptyList<TrackEdgePair>(), ladder.tooClosePairs())
        assertEquals(TrackEdgePair.of(2, 3), ladder.firstPairLeftTooClose(1))
        assertNull(ladder.firstPairLeftTooClose(3))
        assertNull("no such edge", ladder.firstPairLeftTooClose(9))
        assertNull("exempt already", network(nodes, edges, listOf(TrackEdgePair.of(2, 3))).firstPairLeftTooClose(1))

        val pair = listOf(TrackEdgePair.of(1, 2))
        val apart = TrackSpacingNetwork(parallel(128).track, pair)
        assertEquals(pair, apart.exemptionsStillTooClose())
        val joined = TrackClearanceNetwork(
            (1L..4L).map { apart.track.node(it)!! }, apart.track.edges + TrackClearanceEdge(3, 2, 4),
        )
        assertEquals(emptyList<TrackEdgePair>(), TrackSpacingNetwork(joined, pair).exemptionsStillTooClose())
        assertEquals("an edge that is gone", emptyList<TrackEdgePair>(), TrackSpacingNetwork(joined, listOf(TrackEdgePair.of(1, 7))).exemptionsStillTooClose())
    }

    @Test
    fun aMemoIsOfOneNetwork() {
        val one = parallel(100)
        assertEquals(2L, one.firstTooClose(1, emptySet(), TrackSpacingMemo(one)))
        refused { one.firstTooClose(1, emptySet(), TrackSpacingMemo(parallel(100))) }
    }

    @Test
    fun aNodeExactlyTheReachAwayIsReached() {
        val line = network(
            listOf(node(1, 0, 0), node(2, 32_768, 0), node(3, 32_769, 0)),
            listOf(TrackClearanceEdge(1, 1, 2), TrackClearanceEdge(2, 2, 3)),
        )
        assertEquals(mapOf(1L to 0L, 2L to 32_768L), line.trackDistances(1, TrackSpacing.PARTING_REACH))
        assertEquals("as if its edge were gone", mapOf(1L to 0L), line.trackDistances(1, TrackSpacing.PARTING_REACH, without = 1))
        assertEquals("a node with no track", mapOf(9L to 0L), line.trackDistances(9, TrackSpacing.PARTING_REACH))
    }

    @Test
    fun eitherEdgeNearTheOthersBoxMayTouchIt() {
        // The second lies in the empty corner of the turn's box: near the box, but no piece of the turn is near it.
        val turn = network(
            listOf(node(1, 0, 0), node(2, 6_400, 6_400), node(3, 200, 6_000), node(4, 600, 6_200), node(5, 9_000, 0), node(6, 9_000, 6_400)),
            listOf(
                TrackClearanceEdge(1, 1, 2, cubic(plan(3_534, 0), plan(6_400, 2_866))),
                TrackClearanceEdge(2, 3, 4), TrackClearanceEdge(3, 5, 6),
            ),
        )
        val memo = TrackSpacingMemo(turn)
        assertTrue(memo.mayTouch(1, 2) && memo.mayTouch(2, 1))
        assertFalse(memo.mayTouch(1, 3) || memo.mayTouch(1, 9))
        assertNull(turn.firstTooClose(1, emptySet(), memo))
    }

    @Test
    fun edgePairsAreOrderedAndHoldTheirEdges() {
        val pair = TrackEdgePair.of(7, 3)
        assertEquals(3L to 7L, pair.first to pair.second)
        assertEquals(pair, TrackEdgePair.of(3, 7))
        assertTrue(3L in pair && 7L in pair)
        assertFalse(5L in pair)
        assertTrue(TrackEdgePair.of(3, 9) > pair && TrackEdgePair.of(2, 99) < pair)
    }

    /** Swift's `testAPieceIsFiledUnderEveryCellAPointCloseToItLiesIn` and the long slanting piece. */
    @Test
    fun aPieceIsFiledUnderEveryCellAPointCloseToItLiesIn() {
        val w = TrackFoulingEngine.TRACK_SPACING
        val random = Generator(0x5BAC_1A6E)
        var close = 0
        repeat(400) { trial ->
            val reach = listOf(64L, 3_000L, 40_000L, 40_000L)[trial % 4]
            val p = plan(random.below(100_001) - 50_000, random.below(100_001) - 50_000)
            val q = plan(if (trial % 7 == 0) p.x else p.x + 1 + random.below(reach), if (trial % 11 == 0) p.y else p.y + random.below(2 * reach) - reach)
            if (p == q) return@repeat
            val filed = TrackSpacing.Pieces.cells(p, q, w)
            assertEquals("no cell twice", filed.size, filed.toSet().size)
            val shape = TrackClearanceShape(
                1, 2, TrackClearanceCurve.Straight,
                TrackClearanceGeometry.of(TrackClearancePoint(p.x, p.y), TrackClearancePoint(q.x, q.y))!!,
            )
            repeat(200) {
                val t = random.below(1_001)
                val point = plan(p.x + (q.x - p.x) * t / 1_000 + random.below(517) - 258, p.y + (q.y - p.y) * t / 1_000 + random.below(517) - 258)
                if (TrackFoulingEngine.closePoint(TrackClearancePoint(point.x, point.y), false, 0, shape) != null) {
                    close++
                    assertTrue("$point close to $p-$q", TrackSpacing.Pieces.Cell.of(point) in filed)
                }
            }
        }
        assertTrue("$close close", close > 20_000)
        val slant = TrackSpacing.Pieces.cells(plan(0, 0), plan(1L shl 25, 1L shl 25), w).size
        assertTrue("$slant: as many as it is long", slant in (1 shl 15)..((1 shl 15) + 2) * 4)
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

    /** SplitMix64, with the same draws as the Swift program that wrote the answers. */
    private class Generator(seed: Long) {
        private var state = seed.toULong()

        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun below(bound: Long): Long = (next() % bound.toULong()).toLong()

        /** A word of any size. */
        fun word(): ULong {
            val value = next()
            return value shr below(64).toInt()
        }

        fun positive(): Long {
            val value = next()
            return (value shr (1 + below(62)).toInt()).toLong()
        }

        fun signed(least: Long): Long {
            val value = next().toLong()
            return value shr (least + below(62 - least)).toInt()
        }

        fun <T> pick(list: List<T>): T = list[below(list.size.toLong()).toInt()]
    }

    /** Counts and hashes the lines Swift printed. */
    private class Lines {
        private val digest = MessageDigest.getInstance("SHA-256")
        var count = 0
            private set

        fun add(vararg parts: Any?) {
            digest.update(parts.joinToString(" ").encodeToByteArray())
            digest.update('\n'.code.toByte())
            count++
        }

        fun assertSwifts(lines: Int, sha256: String) {
            assertEquals(lines to sha256, count to digest.digest().joinToString("") { "%02x".format(it) })
        }
    }

    private fun t(v: WideInteger) = "${v.high}:${v.low}"
    private fun t(p: CatalogPlanPoint) = "${p.x},${p.y}"
    private fun t(p: WorldCoordinate) = "${p.x},${p.y},${p.z}"
    private fun t(v: WorldCoordPlanVector) = "${v.dx},${v.dy}"
    private fun t(g: TrackProfileGrade) = "${g.rise}/${g.run}"
    private fun t(l: TrackLocation) = "${t(l.position)}>${t(l.direction)}>${t(l.grade)}"
    private fun t(p: TrackEdgePair) = "${p.first}-${p.second}"
    private fun t(points: List<WorldCoordinate>, distances: List<Long>) = points.zip(distances).joinToString(" ") { (p, d) -> "${t(p)}@$d" }

    @Test
    fun fixedPointIsSwifts() {
        val r = Generator(29)
        val out = Lines()
        val exact = FixedPoint
        repeat(150_000) {
            val n = r.positive()
            val k = exact.squareRoot(n)
            val square = k * k
            out.add(
                k, exact.roundedSquareRoot(n), exact.squareRoot(square), if (square > 0) exact.squareRoot(square - 1) else 0,
                exact.roundedSquareRoot(square + k), exact.roundedSquareRoot(square + k + 1),
            )
            val m = r.signed(1)
            val s = (1 + r.below(62)).toInt()
            val numerator = r.signed(2)
            val d = 1 + r.below(1L shl (1 + r.below(61)).toInt())
            val small = r.below(41) - 20
            out.add(exact.roundedShift(m, s), exact.roundedDivision(numerator, d), exact.roundedDivision(small, 1 + d % 9))
            val c = maxOf(1, r.positive())
            val a = (r.next() % (c.toULong() + 1uL)).toLong()
            val b = r.positive()
            val x = r.signed(1)
            val y = r.signed(1)
            out.add(exact.roundedProduct(a, b, c), exact.greatestCommonDivisor(x, y), exact.greatestCommonDivisor(x, x / 6 * 4))
        }
        val most = Long.MAX_VALUE
        val square = 3_037_000_499L * 3_037_000_499L
        for (n in listOf(0, 1, 2, 3, 4, most - 1, most, square, square - 1)) out.add(exact.squareRoot(n), exact.roundedSquareRoot(n))
        out.add(
            exact.roundedShift(Long.MIN_VALUE, 1), exact.roundedShift(most - (1L shl 61), 62), exact.roundedDivision(Long.MIN_VALUE / 2, most / 2),
            exact.roundedDivision(most / 2 - 5, 11), exact.roundedProduct(most, most, most), exact.greatestCommonDivisor(most, -most),
        )
        out.assertSwifts(450_010, "8f1642e7510a08d4732074f0f551ccd9b52f622f3bb3e206c9764a24c20dee10")
    }

    @Test
    fun wideIntegersAreSwifts() {
        val r = Generator(33)
        val out = Lines()
        repeat(100_000) { k ->
            fun low(): ULong {
                val v = r.next()
                return when (k % 4) {
                    0 -> ULong.MAX_VALUE - v % 3uL
                    1 -> v % 3uL
                    else -> v
                }
            }
            fun half(): WideInteger {
                val high = r.word() shr 1
                return WideInteger(high, low())
            }
            val a = half()
            val b = half()
            val c = if (k % 3 == 0) WideInteger(a.high, low()) else b
            out.add(t(a + b), t(a + c), t(maxOf(a, c) - minOf(a, c)), a < c, a == c, c < a)
            val u = r.word()
            val v = r.word()
            val p = WideInteger.product(u, v)
            out.add(t(p), t(WideInteger.product((u shr 1).toLong(), (v shr 1).toLong())), t(WideInteger.product(low(), low())))
            val m = WideInteger(r.word() shr 33, low())
            val f = r.word() shr 32
            out.add(t(m.multiplied(f)), t(m.multiplied(f.toLong())))
            val whole = WideInteger(r.word(), low())
            val d = maxOf(1uL, r.word())
            val e = if (k % 5 == 0) ULong.MAX_VALUE - r.next() % 3uL else (1uL shl 63) or r.next()
            out.add(
                t(whole.dividedRoundingDown(d)), t(whole.dividedRoundingDown(e)),
                t(whole.dividedRoundingDown(maxOf(1uL, d shr 1).toLong())), t(p.dividedRoundingDown(maxOf(1uL, v))),
            )
            val s = r.below(64).toInt()
            val fit = WideInteger(r.next() shr s, low())
            out.add(t(fit.shiftedLeft(s)), t(whole.shiftedRight(s)))
            val square = WideInteger.product(u, u)
            out.add(
                whole.squareRoot(), square.squareRoot(), if (u > 0uL) (square - WideInteger.of(1uL)).squareRoot() else 0,
                WideInteger.of(u).squareRoot(),
            )
        }
        val most = WideInteger(ULong.MAX_VALUE, ULong.MAX_VALUE)
        out.add(
            t(most.dividedRoundingDown(1uL)), t(most.dividedRoundingDown(ULong.MAX_VALUE)), most.squareRoot(), t(most.shiftedRight(63)),
            t(most - most), WideInteger.of(Long.MAX_VALUE).long,
        )
        out.assertSwifts(600_001, "7dc2f5572b30b67c5f4f9091d1fffdd3a8c11ee901321036c6f65c3f2da47196")
    }

    @Test
    fun geometriesAreSwifts() {
        val r = Generator(2166)
        val out = Lines()
        val counts = MutableList(4) { 0 }
        val scales = listOf(40L, 600L, 5_000L, 60_000L, 1L shl 23, 1L shl 29)
        val rises = listOf<Long>(0, 0, 0, 1, -7, 130, -200, 1_000, -4_096, 8_192, -8_192, 8_193)
        repeat(5_000) { k ->
            val scale = r.pick(scales)
            fun place(): CatalogPlanPoint {
                val x = r.below(2 * scale + 1) - scale
                return plan(x, r.below(2 * scale + 1) - scale)
            }
            val p = place()
            var q = place()
            if (r.below(30) == 0L) q = p
            if (r.below(60) == 0L) q = plan((1L shl 29) + r.below(2), q.y)
            val z = r.below(4_097) - 2_048
            val start = at(p.x, p.y, z)
            val end = at(q.x, q.y, z + r.pick(rises))
            val kind = r.below(6)
            var curve: TrackClearanceCurve = TrackClearanceCurve.Straight
            val dx = q.x - p.x
            val dy = q.y - p.y
            if (kind == 5L) {
                val c1 = place()
                curve = cubic(c1, place())
            } else if (kind >= 2) {
                val bend = 1 + r.below(8)
                val side = r.below(3) - 1
                val other = r.below(3) - 1
                curve = cubic(
                    plan(p.x + dx / 3 - side * dy / bend / 2, p.y + dy / 3 + side * dx / bend / 2),
                    plan(q.x - dx / 3 - other * dy / bend / 2, q.y - dy / 3 + other * dx / bend / 2),
                )
            }
            val rough = maxOf(Math.abs(dx), Math.abs(dy))
            var profile = TrackProfile.UNIFORM
            if (start.z != end.z || r.below(20) == 0L) {
                when (r.below(5)) {
                    0L -> {
                        val t0 = r.below(rough / 2 + 1)
                        profile = TrackProfile(t0, r.below(rough / 2 + 1))
                    }
                    1L -> profile = TrackProfile(0, r.below(rough + 1))
                    2L -> profile = TrackProfile(r.below(rough + 1), 0)
                    3L -> {
                        val t0 = r.below(rough + 1) - 3
                        profile = TrackProfile(t0, r.below(rough + 1))
                    }
                }
            }
            val g = TrackGeometry.of(start, end, curve, profile)
            assertSameAsClearance(g, start, end, curve, profile)
            if (g == null) {
                counts[0]++
                out.add(k, "nil")
                return@repeat
            }
            counts[1]++
            if (curve != TrackClearanceCurve.Straight) counts[2]++
            if (profile != TrackProfile.UNIFORM) counts[3]++
            out.add(k, t(g.points, g.distances))
            out.add(
                g.length, t(g.startDirection), t(g.endDirection), g.startHeight, g.endHeight, t(g.steepestGrade),
                g.segments.joinToString(" ") { "${it.kind.rawValue}:${it.start}-${it.end}" },
            )
            for (d in listOf(0, g.length, profile.startTransition, g.length - profile.endTransition) + List(6) { r.below(g.length + 1) }) {
                out.add(
                    t(g.location(d)), t(g.location(d, InterlockingDirection.FORWARD)), t(g.location(d, InterlockingDirection.BACKWARD)),
                    g.height(d), t(g.grade(d)),
                )
            }
            val from = r.below(g.length)
            val to = from + 1 + r.below(g.length - from)
            val cut = g.stretch(from, to)
            out.add(t(cut.points, cut.distances))
            out.add(g.points(0, g.length).size)
            val text = MultiRegionJson.encode(TrackGeometryCurves.toJson(curve))
            out.add(text, TrackGeometryCurves.fromJson(text) == curve)
        }
        assertEquals("no geometry, geometries, curved, with transitions", listOf(1_492, 3_508, 2_322, 1_865), counts)
        for (text in CURVE_TEXTS.lines()) {
            out.add(
                try {
                    MultiRegionJson.encode(TrackGeometryCurves.toJson(TrackGeometryCurves.fromJson(text)))
                } catch (_: MultiRegionDecodingException) {
                    "refused"
                },
            )
        }
        out.assertSwifts(54_131, "686b04f49fb6111b425d9d7a74254ff14605f90897dd81245b14977d5b8e745f")
    }

    /** Decision 2183: parts of a unit to four of slanted, curved and sloping edges, 182 of them with both ends in one place. */
    @Test
    fun shortPartsAreSwifts() {
        val r = Generator(2183_04)
        val out = Lines()
        var together = 0
        for (n in 0 until 4_000) {
            val x = r.below(2_001) - 1_000
            val y = r.below(2_001) - 1_000
            val dx = r.below(6_001) - 3_000
            val dy = r.below(6_001) - 3_000
            val rise = if (r.below(3) == 0L) r.below(41) - 20 else 0L
            var curve: TrackClearanceCurve = TrackClearanceCurve.Straight
            if (r.below(3) == 0L) {
                val bend = r.below(801) - 400
                curve = cubic(plan(x + dx / 3 - bend, y + dy / 3 + bend), plan(x + dx * 2 / 3 - bend, y + dy * 2 / 3 + bend))
            }
            val g = TrackGeometry.of(at(x, y), at(x + dx, y + dy, rise), curve)
            if (g == null) {
                out.add(n, "nil")
                continue
            }
            repeat(4) {
                val start = r.below(g.length)
                val end = minOf(g.length, start + 1 + r.below(4))
                val pieces = g.stretch(start, end).points.size
                if (pieces == 1) together++
                out.add(n, start, end, pieces, g.points(start, end).joinToString(";") { t(it) })
            }
        }
        assertEquals(182, together)
        out.assertSwifts(15_979, "f871b1415d7f4e14961c1de853bdee3dc202f9ba2d3ffbb97e3bea18fbd0c060")
    }

    /** The part of this geometry the clearance rules were ported with gives the same line and heights. */
    private fun assertSameAsClearance(
        g: TrackGeometry?, start: WorldCoordinate, end: WorldCoordinate, curve: TrackClearanceCurve, profile: TrackProfile,
    ) {
        fun point(p: WorldCoordinate) = TrackClearancePoint(p.x, p.y, p.z)
        val other = TrackClearanceGeometry.of(point(start), point(end), curve, TrackClearanceProfile(profile.startTransition, profile.endTransition))
        assertEquals(g?.distances, other?.distances)
        assertEquals(g?.points?.map { it.plan }, other?.points)
        if (g == null || other == null) return
        for (d in listOf(0, g.length / 3, g.length / 2, g.length)) assertEquals(point(g.location(d).position), other.position(d))
    }

    private val heights = listOf<Long>(0, 0, 0, 0, 0, 383, 384, 511, 512, -384)
    private val kinds = TrackClearanceSectionKind.entries + List(2) { TrackClearanceSectionKind.TUNNEL }

    private fun carried(r: Generator): Pair<TrackClearanceStructure, List<TrackClearanceSection>> = when (r.below(6)) {
        0L, 1L -> TrackClearanceStructure.TUNNEL to emptyList()
        2L -> TrackClearanceStructure.AUTOMATIC to List((1 + r.below(5)).toInt()) {
            val kind = r.pick(kinds)
            TrackClearanceSection(kind, 1 + r.below(4))
        }
        else -> TrackClearanceStructure.SURFACE to emptyList()
    }

    private fun bent(r: Generator, a: TrackClearancePoint, b: TrackClearancePoint): TrackClearanceCurve {
        if (r.below(3) > 0) return TrackClearanceCurve.Straight
        val y1 = a.y + r.below(1_201) - 600
        val y2 = b.y + r.below(1_201) - 600
        return cubic(plan(a.x + (b.x - a.x) / 3, y1), plan(a.x + 2 * (b.x - a.x) / 3, y2))
    }

    @Test
    fun pairsOfEdgesAreSpacedWhereSwiftSays() {
        val r = Generator(52)
        val out = Lines()
        val counts = MutableList(4) { 0 }
        val w = TrackFoulingEngine.TRACK_SPACING
        repeat(3_000) { k ->
            val reach = listOf(64L, 3_000L, 40_000L, 40_000L)[k % 4]
            val px = r.below(100_001) - 50_000
            val p = plan(px, r.below(100_001) - 50_000)
            val qx = p.x + r.below(2 * reach + 1) - reach
            var q = plan(qx, p.y + r.below(2 * reach + 1) - reach)
            if (k % 7 == 0) q = plan(p.x, q.y)
            if (k % 11 == 0) q = plan(q.x, p.y)
            out.add(TrackSpacing.Pieces.cells(p, q, w).joinToString(" ") { "${it.x},${it.y}" })
        }
        val limit = WorldCoordinate.LIMIT
        val far = TrackSpacing.Pieces.cells(plan(-limit, limit), plan(limit, -limit + 12_345), w)
        val middle = far[far.size / 2]
        out.add(far.size, far.first().x, far.first().y, middle.x, middle.y, far.last().x, far.last().y)
        for (v in listOf<Long>(-1_025, -1_024, -1_023, -1, 0, 1, 1_023, 1_024)) out.add(TrackSpacing.Pieces.Cell.cell(v))
        for (length in listOf<Long>(1, 63, 64, 65, 128, 1_000)) out.add(TrackFoulingEngine.checkpoints(length).joinToString(" "))
        repeat(4_000) { k ->
            val base = r.below(4_000)
            val slope = if (r.below(3) == 0L) r.below(4_001) - 2_000 else 0
            val shapes = List(2) { i ->
                val z = r.pick(heights)
                val x0 = r.below(3_000)
                val y0 = base + if (i == 0) 0 else r.below(700) - 350
                val a = TrackClearancePoint(x0, y0 + slope * x0 / 6_000, z)
                val x1 = x0 + 200 + r.below(9_000)
                val y1 = y0 + slope * x1 / 6_000 + r.below(121) - 60
                val b = TrackClearancePoint(x1, y1, if (r.below(4) == 0L) r.pick(heights) else z)
                val curve = bent(r, a, b)
                val (structure, sections) = carried(r)
                val from = r.below(4)
                val to = r.below(4)
                TrackClearanceGeometry.of(a, b, curve)?.let {
                    TrackClearanceShape(from, to, curve, it, TrackClearanceShape.underground(structure, sections, it.length))
                }
            }.filterNotNull()
            if (shapes.size != 2) {
                counts[0]++
                out.add("nil")
                return@repeat
            }
            val (a, b) = shapes
            val unit = 1 + r.below(12_000)
            val way: (Long, Long) -> Long? = { x, y -> if (k % 3 == 0) null else (x + y) * unit }
            val pa = TrackFoulingPrepared(a)
            val pb = TrackFoulingPrepared(b)
            val spaced = TrackSpacing.isSpaced(a, b, way)
            counts[if (spaced) 1 else 2]++
            out.add(spaced, TrackSpacing.isSpaced(b, a, way), TrackSpacing.isSpaced(pa, pb, way), TrackSpacing.isSpaced(pb, pa, way), a.box.mayComeClose(b.box))
            val found = mutableListOf<String>()
            val whole = TrackSpacing.closePoints(pa, pb) { s, t ->
                found += "$s,$t"
                found.size < 300
            }
            if (found.isNotEmpty()) counts[3]++
            out.add(whole, found.joinToString(" "))
            val pieces = TrackSpacing.Pieces(b, near = a)
            out.add(pieces.indices.joinToString(" "))
            repeat(4) {
                val point = a.geometry.position(r.below(a.geometry.length + 1))
                val underground = r.below(2) == 0L
                out.add(pieces.near(point.plan).joinToString(" "), "|", TrackSpacing.closePieces(point, underground, pieces).joinToString(" "))
            }
        }
        assertEquals("no geometry, spaced, too close, with close points", listOf(0, 3_675, 325, 2_557), counts)
        out.assertSwifts(31_015, "60d2f46f19a7c48249a64f7ec854906dccdaba9d25d3e7882702b79ba20cd12f")
    }

    /** A network laid edge by edge however it lies, as no command would. */
    private inner class Laid(val r: Generator, val out: Lines, val counts: MutableList<Int>) {
        val nodes = mutableListOf<TrackClearanceNode>()
        val edges = mutableListOf<TrackClearanceEdge>()
        var network = network(emptyList(), emptyList())

        private fun newNode(position: TrackClearancePoint) = TrackClearanceNode(nodes.size + 1L, position).also { nodes += it }

        fun lay(exemptions: List<TrackEdgePair>) {
            network = network(nodes.toList(), edges.toList(), exemptions)
        }

        fun add() {
            val kind = r.below(6)
            val from = if (nodes.size > 1 && kind < 4) {
                r.pick(nodes)
            } else {
                val x = r.below(12_000)
                val y = r.below(5) * 150
                val beside = y + r.below(60)
                newNode(TrackClearancePoint(x, beside, r.pick(heights)))
            }
            val a = from.position
            val to = if (nodes.size > 3 && kind < 2) {
                r.pick(nodes)
            } else {
                val long = if (r.below(3) == 0L) 100 + r.below(900) else 3_000 + r.below(22_000)
                val y = a.y + r.below(601) - 300
                newNode(TrackClearancePoint(a.x + long, y, if (r.below(5) == 0L) r.pick(heights) else a.z))
            }
            val curve = bent(r, a, to.position)
            val (structure, sections) = carried(r)
            val g = TrackClearanceGeometry.of(a, to.position, curve)
            if (g == null) {
                out.add("nil")
                return
            }
            val close = network.firstTooClose(from.id, to.id, curve, g, structure, sections)
            val plain = network.firstTooClose(from.id, to.id, curve, g)
            if (close != null) counts[0]++
            if (close != plain) counts[1]++
            val id = edges.size + 1L
            edges += TrackClearanceEdge(id, from.id, to.id, curve, structure = structure, sections = sections)
            lay(network.spacingExemptions)
            out.add("add", id, close ?: "none", plain ?: "none")
        }

        fun ask() {
            val memo = TrackSpacingMemo(network)
            for (edge in edges) {
                val besides = List(2) { 1 + r.below(edges.size.toLong()) }.toSet()
                val alone = network.firstTooClose(edge.id, emptySet(), memo)
                if (alone != null) counts[2]++
                val left = network.firstPairLeftTooClose(edge.id)
                if (left != null) counts[3]++
                val box = network.planBox(edge)!!
                assertEquals("the box of its shape", network.track.shape(edge.id)!!.box, box)
                out.add(
                    "edge", edge.id, alone ?: "none", network.firstTooClose(edge.id, besides) ?: "none", left?.let(::t) ?: "none",
                    t(box.minimum), t(box.maximum), box.lowest, box.highest,
                )
            }
            out.add("absent", network.firstTooClose(999, emptySet()) ?: "none", network.firstPairLeftTooClose(999)?.let(::t) ?: "none")
        }
    }

    @Test
    fun networksKeepTheSpacingWhereSwiftSays() {
        val r = Generator(1896)
        val out = Lines()
        val counts = MutableList(6) { 0 }
        repeat(250) { round ->
            out.add("round", round)
            val laid = Laid(r, out, counts)
            repeat((5 + r.below(9)).toInt()) { laid.add() }
            laid.ask()
            val pairs = laid.network.tooClosePairs()
            counts[4] += pairs.size
            out.add("pairs", pairs.joinToString(" ", transform = ::t))
            laid.lay(pairs)
            laid.ask()
            repeat(4) {
                laid.add()
                val kept = laid.network.exemptionsStillTooClose()
                counts[5] += laid.network.spacingExemptions.size - kept.size
                laid.lay(kept)
                out.add("exempt", kept.joinToString(" ", transform = ::t))
            }
            out.add("pairs", laid.network.tooClosePairs().joinToString(" ", transform = ::t))
            repeat(3) {
                val start = r.pick(laid.nodes).id
                for (reach in listOf(5_000L, 32_768L)) {
                    val ways = laid.network.trackDistances(start, reach)
                    assertEquals("decision 2141's search", ways, TrackFoulingEngine.trackDistances(laid.network.track, start, reach))
                    out.add("ways", ways.toSortedMap().entries.joinToString(" ") { "${it.key}=${it.value}" })
                }
            }
        }
        assertEquals("too close when new, told by its tunnels, too close, left too close, pairs, exemptions dropped", listOf(1_517, 56, 2_600, 932, 1_623, 137), counts)
        out.assertSwifts(11_423, "f3d16bf42d55a5af7acad69801d64795fda5a1e711e9f90cc44eba0d401ca4b9")
    }

    // endregion

    private companion object {
        /** What Swift's `JSONDecoder` was given, a text a line. */
        val CURVE_TEXTS = """
            {}
            []
            null
            "straight"
            {"straight":{}}
            {"straight":{"control1":7}}
            {"straight":null}
            {"straight":[]}
            {"straight":1}
            {"straight":{},"cubic":{"control1":{"x":1,"y":2},"control2":{"x":3,"y":4}}}
            {"straight":{},"other":1}
            {"other":{}}
            {"cubic":{"control1":{"x":1,"y":2},"control2":{"x":3,"y":-4}}}
            {"cubic":{"control1":{"x":1,"y":2}}}
            {"cubic":{"control1":{"x":1,"y":2},"control2":{"x":3}}}
            {"cubic":{"control1":{"x":536870913,"y":2},"control2":{"x":3,"y":4}}}
            {"cubic":{"control1":{"x":-536870912,"y":2},"control2":{"x":3,"y":536870912}},"note":null}
            {"cubic":{"control1":"a","control2":{"x":3,"y":4}}}
            {"Straight":{}}
        """.trimIndent()
    }
}
