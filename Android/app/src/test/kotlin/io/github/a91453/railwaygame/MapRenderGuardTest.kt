package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2117: Android 1:1 parity tests for [MapRenderGuard] (decision 1239),
 * mirroring all 13 `MapRenderGuard` tests in
 * `Tests/GamePresentationStandaloneTests/MapScaleTests.swift` plus boundary and
 * negative cases, constant checks, and a stripped-source FNV-1a 64-bit lock.
 */
class MapRenderGuardTest {

    private val guardWindow = ScreenFrame(x = 0.0, y = 0.0, width = 400.0, height = 300.0)

    private fun length(points: List<ScreenPoint>): Double =
        points.zipWithNext().fold(0.0) { sum, (a, b) ->
            val dx = b.x - a.x
            val dy = b.y - a.y
            sum + sqrt(dx * dx + dy * dy)
        }

    /** Cut points are worked out, so compared to a millionth of a point. */
    private fun assertRuns(runs: List<MapRenderGuard.DashedRun>, expected: List<MapRenderGuard.DashedRun>) {
        assertEquals("runs", expected.size, runs.size)
        for ((run, wanted) in runs.zip(expected)) {
            assertEquals("points", wanted.points.size, run.points.size)
            for ((point, at) in run.points.zip(wanted.points)) {
                assertEquals(at.x, point.x, 1e-6)
                assertEquals(at.y, point.y, 1e-6)
            }
            assertEquals("phase", wanted.phase, run.phase, 1e-6)
        }
    }

    // MARK: - 1. Thirteen 1:1 Ported Tests from MapScaleTests.swift (Decision 1239)

    @Test
    fun aDashPatternsLengthIsItsDashesAndGapsInTurn() {
        assertEquals(10.0, MapRenderGuard.dashPeriod(listOf(6.0, 4.0)), 0.0)
        assertEquals(6.01, MapRenderGuard.dashPeriod(listOf(0.01, 6.0)), 1e-12)
        assertEquals("an odd pattern comes round after two turns", 10.0, MapRenderGuard.dashPeriod(listOf(5.0)), 0.0)
        assertEquals(0.0, MapRenderGuard.dashPeriod(emptyList()), 0.0)
    }

    @Test
    fun aDashedLineInViewWholeIsDrawnAsItWas() {
        // Small maps, and anything in view whole: one run of every point
        // from the line's start at phase 0, which is the stroke of before.
        val line = listOf(ScreenPoint(20.0, 30.0), ScreenPoint(200.0, 30.0), ScreenPoint(380.0, 280.0))
        assertEquals(
            listOf(MapRenderGuard.DashedRun(points = line, phase = 0.0)),
            MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 12.0, period = 10.0),
        )
        // In the margin counts as in view.
        val nearby = listOf(ScreenPoint(-10.0, -10.0), ScreenPoint(410.0, 310.0))
        assertEquals(
            listOf(MapRenderGuard.DashedRun(points = nearby, phase = 0.0)),
            MapRenderGuard.dashedRuns(nearby, window = guardWindow, margin = 12.0, period = 10.0),
        )
    }

    @Test
    fun aDashedLinePastTheViewIsCutAndItsDashesStayWhereTheyWere() {
        // 993 points of it are before the view's margin: the cut starts 3
        // points into a 10-point pattern, where the whole line's dashes are.
        val line = listOf(ScreenPoint(-1_003.0, 100.0), ScreenPoint(5_000.0, 100.0))
        assertRuns(
            MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 10.0, period = 10.0),
            listOf(MapRenderGuard.DashedRun(points = listOf(ScreenPoint(-10.0, 100.0), ScreenPoint(410.0, 100.0)), phase = 3.0)),
        )
        // The map moved 4 points left: the dashes moved 4 points with it.
        val moved = line.map { ScreenPoint(it.x - 4.0, it.y) }
        assertRuns(
            MapRenderGuard.dashedRuns(moved, window = guardWindow, margin = 10.0, period = 10.0),
            listOf(MapRenderGuard.DashedRun(points = listOf(ScreenPoint(-10.0, 100.0), ScreenPoint(410.0, 100.0)), phase = 7.0)),
        )
    }

    @Test
    fun aCutRunsPhaseIsHowFarAlongTheWholeLineItStartsRoundItsBends() {
        // In by the left edge after 100 points, round a bend, out by the bottom.
        val line = listOf(ScreenPoint(-100.0, 50.0), ScreenPoint(200.0, 50.0), ScreenPoint(200.0, 1_000.0))
        assertRuns(
            MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 0.0, period = 7.0),
            listOf(
                MapRenderGuard.DashedRun(
                    points = listOf(ScreenPoint(0.0, 50.0), ScreenPoint(200.0, 50.0), ScreenPoint(200.0, 300.0)),
                    phase = 2.0,
                ),
            ),
        )
    }

    @Test
    fun aDashedLineThatLeavesAndComesBackIsARunEachTimeWithNoLineBetween() {
        // Up out of the view, along 100 points outside, and down into it again.
        val line = listOf(
            ScreenPoint(50.0, 50.0),
            ScreenPoint(50.0, -500.0),
            ScreenPoint(150.0, -500.0),
            ScreenPoint(150.0, 50.0),
        )
        assertRuns(
            MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 0.0, period = 8.0),
            listOf(
                MapRenderGuard.DashedRun(points = listOf(ScreenPoint(50.0, 50.0), ScreenPoint(50.0, 0.0)), phase = 0.0),
                // 550 + 100 + 500 points along the whole line: 1,150, 6 past a pattern's start.
                MapRenderGuard.DashedRun(points = listOf(ScreenPoint(150.0, 0.0), ScreenPoint(150.0, 50.0)), phase = 6.0),
            ),
        )
    }

    @Test
    fun onlyTheDashesInViewAreMadeHoweverLongTheLine() {
        // A waiting train's link, or a tunnel, across a whole country at
        // the closest zoom: 1,600 km is 6.4 million points, 640,000 dashes
        // of a 10-point pattern. What is stroked is the view's diagonal.
        val line = listOf(ScreenPoint(-3_000_000.0, -2_250_000.0), ScreenPoint(2_120_000.0, 1_590_000.0))
        assertEquals(6_400_000.0, length(line), 1.0)
        val runs = MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 12.0, period = 10.0)
        assertEquals(1, runs.size)
        val drawnLength = runs.sumOf { length(it.points) }
        assertTrue(drawnLength <= 500.0 + 2.0 * 12.0 * sqrt(2.0) + 0.001)
        for (point in runs.flatMap { it.points }) {
            assertTrue("$point", point.x in -12.001..412.001 && point.y in -12.001..312.001)
        }
        // A line that never comes near the view makes nothing.
        val away = listOf(ScreenPoint(-3_000_000.0, 900.0), ScreenPoint(2_000_000.0, 900.0))
        assertTrue(MapRenderGuard.dashedRuns(away, window = guardWindow, margin = 12.0, period = 10.0).isEmpty())
        // Nor one that only touches the margin's corner.
        val touching = listOf(ScreenPoint(-24.0, 0.0), ScreenPoint(0.0, -24.0))
        assertTrue(MapRenderGuard.dashedRuns(touching, window = guardWindow, margin = 12.0, period = 10.0).isEmpty())
    }

    @Test
    fun everyCutRunStaysInTheGrownWindowAndStartsWhereItIsAlongTheLine() {
        // A long zigzag through and round the view, checked point by point
        // against the distance walked along the whole line.
        val line = (0 until 400).map { step ->
            val x = step.toDouble() * 37.0 - 6_000.0
            val y = if (step % 2 == 0) -250.0 + (step % 7).toDouble() * 90.0 else 420.0 - (step % 5).toDouble() * 110.0
            ScreenPoint(x, y)
        }
        val period = 11.5
        val margin = 9.0
        val runs = MapRenderGuard.dashedRuns(line, window = guardWindow, margin = margin, period = period)
        assertTrue(runs.size > 3)

        // How far along the whole line a point on it is.
        fun along(point: ScreenPoint): Double? {
            var walked = 0.0
            for ((a, b) in line.zipWithNext()) {
                val side = length(listOf(a, b))
                val part = length(listOf(a, point))
                if (abs(part + length(listOf(point, b)) - side) < 1e-7) return walked + part
                walked += side
            }
            return null
        }

        var last = -1.0
        for (run in runs) {
            assertTrue(run.points.size > 1)
            for (point in run.points) {
                assertTrue(
                    "$point",
                    point.x in (-margin - 1e-6)..(400.0 + margin + 1e-6) &&
                        point.y in (-margin - 1e-6)..(300.0 + margin + 1e-6),
                )
            }
            val start = checkNotNull(along(run.points[0])) { "a run starts on the line" }
            assertTrue("runs come in the line's order and never overlap", start > last)
            last = start + length(run.points)
            assertEquals(start % period, run.phase, 1e-6)
        }
        assertTrue(runs.sumOf { length(it.points) } < length(line) / 5.0)
    }

    @Test
    fun aPointThatIsNotANumberNeverReachesTheRenderer() {
        val line = listOf(
            ScreenPoint(10.0, 10.0),
            ScreenPoint(Double.NaN, 20.0),
            ScreenPoint(30.0, 30.0),
            ScreenPoint(40.0, 40.0),
            ScreenPoint(Double.POSITIVE_INFINITY, 40.0),
            ScreenPoint(60.0, 60.0),
            ScreenPoint(1e200, 60.0),
            ScreenPoint(70.0, 70.0),
            ScreenPoint(70.0, 70.0),
            ScreenPoint(80.0, 80.0),
        )
        val runs = MapRenderGuard.dashedRuns(line, window = guardWindow, margin = 12.0, period = 10.0)
        assertEquals(
            listOf(
                listOf(ScreenPoint(30.0, 30.0), ScreenPoint(40.0, 40.0)),
                // The repeated point adds nothing.
                listOf(ScreenPoint(70.0, 70.0), ScreenPoint(80.0, 80.0)),
            ),
            runs.map { it.points },
        )
        for (run in runs) {
            assertTrue(run.phase.isFinite() && run.phase >= 0.0 && run.phase < 10.0)
        }
        assertTrue(MapRenderGuard.dashedRuns(listOf(ScreenPoint(5.0, 5.0)), window = guardWindow, margin = 12.0, period = 10.0).isEmpty())
        assertTrue(MapRenderGuard.dashedRuns(emptyList(), window = guardWindow, margin = 12.0, period = 10.0).isEmpty())
        // An undashed line cut the same way has no phase.
        val solid = MapRenderGuard.dashedRuns(
            listOf(ScreenPoint(-503.0, 9.0), ScreenPoint(900.0, 9.0)),
            window = guardWindow,
            margin = 0.0,
            period = 0.0,
        )
        assertRuns(
            solid,
            listOf(MapRenderGuard.DashedRun(points = listOf(ScreenPoint(0.0, 9.0), ScreenPoint(400.0, 9.0)), phase = 0.0)),
        )
    }

    @Test
    fun aRingTheViewCanHoldStaysACircle() {
        // A station's 800 m at the phone's opening zoom is some 200 points
        // across: nothing changes for it.
        assertTrue(MapRenderGuard.drawsRingWhole(diameter = 400.0, window = guardWindow))
        assertFalse(MapRenderGuard.drawsRingWhole(diameter = 400.5, window = guardWindow))
        assertNull(MapRenderGuard.ringRuns(ScreenPoint(200.0, 150.0), radius = 200.0, window = guardWindow, margin = 12.0, period = 10.0))
        assertNull(MapRenderGuard.ringRuns(ScreenPoint(5_000.0, 150.0), radius = 100.0, window = guardWindow, margin = 12.0, period = 10.0))
    }

    @Test
    fun aRingLargerThanTheViewIsOnlyItsArcsInView() {
        // 800 m at the closest zoom: 3,200 points of radius, 20,106 round,
        // some 2,000 dashes. Its left side runs down through the view.
        val center = ScreenPoint(3_300.0, 150.0)
        val radius = 3_200.0
        val runs = checkNotNull(MapRenderGuard.ringRuns(center, radius = radius, window = guardWindow, margin = 12.0, period = 10.0))
        assertEquals(1, runs.size)
        val drawn = runs.sumOf { length(it.points) }
        assertTrue(drawn > 300.0)
        assertTrue("the 300 points of the view's height and its margins, of 20,106", drawn < 330.0)
        for (run in runs) {
            for (point in run.points) {
                assertTrue("$point", point.x in -12.001..412.001 && point.y in -12.001..312.001)
                val dx = point.x - center.x
                val dy = point.y - center.y
                assertEquals("on the ring to a twentieth of a point", radius, sqrt(dx * dx + dy * dy), 0.051)
            }
            assertTrue(run.points.size < 80)
            // Its dashes are where the whole ring's are: the ring starts
            // at its rightmost point and runs by the bottom, so this arc
            // (bottom to top on the left) starts just under half way round.
            val first = run.points[0]
            assertEquals(312.0, first.y, 0.001)
            val sine = (first.y - center.y) / radius
            // The angle from the leftmost point back to the cut, small: asin by its series.
            val back = sine + sine * sine * sine / 6.0 + 3.0 * sine * sine * sine * sine * sine / 40.0
            val arc = radius * (PI - back)
            val offset = abs(run.phase - (arc % 10.0))
            assertTrue("within a fifth of a point of the true circle's dashes", min(offset, 10.0 - offset) < 0.2)
        }
        // Wholly round the view, none of its edge in it: nothing to stroke.
        val round = checkNotNull(MapRenderGuard.ringRuns(ScreenPoint(200.0, 150.0), radius = 3_200.0, window = guardWindow, margin = 12.0, period = 10.0))
        assertTrue(round.isEmpty())
        // Not a number: nothing, and never a circle.
        assertEquals(
            emptyList<MapRenderGuard.DashedRun>(),
            MapRenderGuard.ringRuns(ScreenPoint(Double.NaN, 0.0), radius = 3_200.0, window = guardWindow, margin = 12.0, period = 10.0),
        )
        assertEquals(
            emptyList<MapRenderGuard.DashedRun>(),
            MapRenderGuard.ringRuns(center, radius = Double.POSITIVE_INFINITY, window = guardWindow, margin = 12.0, period = 10.0),
        )
    }

    @Test
    fun aRingsDashesStartAtItsRightmostPoint() {
        // The rightmost point in view: the ring starts there at phase 0 and
        // comes back to it, two arcs that meet where its dashes start and
        // end.
        val runs = checkNotNull(
            MapRenderGuard.ringRuns(
                center = ScreenPoint(200.0 - 3_200.0, 150.0),
                radius = 3_200.0,
                window = guardWindow,
                margin = 0.0,
                period = 10.0,
            ),
        )
        assertEquals(2, runs.size)
        assertEquals(0.0, runs.first().phase, 0.0)
        assertEquals(ScreenPoint(200.0, 150.0), runs.first().points.first())
        assertEquals(ScreenPoint(200.0, 150.0), runs.last().points.last())
    }

    @Test
    fun marksOffTheViewAreNotLaidOut() {
        val marks = listOf(
            ScreenPoint(200.0, 150.0),
            ScreenPoint(-40.0, 150.0),
            ScreenPoint(-60.0, 150.0),
            ScreenPoint(9_000.0, 150.0),
            ScreenPoint(200.0, 349.0),
            ScreenPoint(200.0, -2_000_000.0),
        )
        assertEquals(listOf(0, 1, 4), MapRenderGuard.shownMarks(marks, window = guardWindow, reach = 50.0))
        assertEquals(listOf(0), MapRenderGuard.shownMarks(marks, window = guardWindow, reach = 0.0))
        assertEquals(emptyList<Int>(), MapRenderGuard.shownMarks(emptyList(), window = guardWindow, reach = 50.0))
        assertEquals(emptyList<Int>(), MapRenderGuard.shownMarks(listOf(ScreenPoint(Double.NaN, 1.0)), window = guardWindow, reach = 50.0))
    }

    @Test
    fun ofTooManyMarksInViewTheOnesNearestTheMiddleAreKeptInTheirOrder() {
        // A row of 200 across the view: the 64 round its middle.
        val row = (0 until 200).map { ScreenPoint(it.toDouble() * 2.0, 150.0) }
        val shown = MapRenderGuard.shownMarks(row, window = guardWindow, reach = 51.0)
        assertEquals(MapRenderGuard.MARK_LIMIT, shown.size)
        assertEquals((68..131).toList(), shown)
        assertEquals(listOf(99, 100, 101), MapRenderGuard.shownMarks(row, window = guardWindow, reach = 51.0, limit = 3))
        assertEquals(emptyList<Int>(), MapRenderGuard.shownMarks(row, window = guardWindow, reach = 51.0, limit = 0))
        // Up to the limit, every one in view, as before.
        val few = row.take(64)
        assertEquals((0 until 64).toList(), MapRenderGuard.shownMarks(few, window = guardWindow, reach = 51.0))
    }

    // MARK: - 2. Additional Boundary & Negative Tests

    @Test
    fun degenerateWindowMarginAndPeriodBoundaries() {
        val horizontal = listOf(ScreenPoint(-100.0, 50.0), ScreenPoint(500.0, 50.0))

        // Negative window width/height with zero margin -> empty.
        assertTrue(
            MapRenderGuard.dashedRuns(
                horizontal,
                window = ScreenFrame(0.0, 0.0, -10.0, 300.0),
                margin = 0.0,
                period = 10.0,
            ).isEmpty(),
        )
        assertTrue(
            MapRenderGuard.dashedRuns(
                horizontal,
                window = ScreenFrame(0.0, 0.0, Double.NaN, 300.0),
                margin = 10.0,
                period = 10.0,
            ).isEmpty(),
        )

        // Negative or NaN margin clamps to 0.
        assertRuns(
            MapRenderGuard.dashedRuns(horizontal, window = guardWindow, margin = -25.0, period = 10.0),
            listOf(MapRenderGuard.DashedRun(listOf(ScreenPoint(0.0, 50.0), ScreenPoint(400.0, 50.0)), phase = 0.0)),
        )
        assertRuns(
            MapRenderGuard.dashedRuns(horizontal, window = guardWindow, margin = Double.NaN, period = 10.0),
            listOf(MapRenderGuard.DashedRun(listOf(ScreenPoint(0.0, 50.0), ScreenPoint(400.0, 50.0)), phase = 0.0)),
        )

        // Negative or NaN period yields phase 0.
        assertRuns(
            MapRenderGuard.dashedRuns(
                listOf(ScreenPoint(-103.0, 50.0), ScreenPoint(500.0, 50.0)),
                window = guardWindow,
                margin = 0.0,
                period = -5.0,
            ),
            listOf(MapRenderGuard.DashedRun(listOf(ScreenPoint(0.0, 50.0), ScreenPoint(400.0, 50.0)), phase = 0.0)),
        )
        assertRuns(
            MapRenderGuard.dashedRuns(
                listOf(ScreenPoint(-103.0, 50.0), ScreenPoint(500.0, 50.0)),
                window = guardWindow,
                margin = 0.0,
                period = Double.NaN,
            ),
            listOf(MapRenderGuard.DashedRun(listOf(ScreenPoint(0.0, 50.0), ScreenPoint(400.0, 50.0)), phase = 0.0)),
        )

        // Axis-aligned segments outside left/right/top/bottom edges (p == 0 && q < 0) produce nothing.
        assertTrue(
            MapRenderGuard.dashedRuns(
                listOf(ScreenPoint(-1.0, 0.0), ScreenPoint(-1.0, 300.0)),
                window = guardWindow,
                margin = 0.0,
                period = 10.0,
            ).isEmpty(),
        )
        assertTrue(
            MapRenderGuard.dashedRuns(
                listOf(ScreenPoint(0.0, 301.0), ScreenPoint(400.0, 301.0)),
                window = guardWindow,
                margin = 0.0,
                period = 10.0,
            ).isEmpty(),
        )
    }

    @Test
    fun ringSidesBoundsPortraitWindowAndNonFiniteGuards() {
        assertEquals(48, MapRenderGuard.ringSides(Double.NaN))
        assertEquals(48, MapRenderGuard.ringSides(Double.POSITIVE_INFINITY))
        assertEquals(48, MapRenderGuard.ringSides(0.0))
        assertEquals(48, MapRenderGuard.ringSides(0.05))
        assertEquals(48, MapRenderGuard.ringSides(10.0))
        assertEquals(562, MapRenderGuard.ringSides(3_200.0))
        // Huge finite radius caps cleanly at 720 without 32-bit Int overflow.
        assertEquals(720, MapRenderGuard.ringSides(1e12))
        assertEquals(720, MapRenderGuard.ringSides(1e300))

        // Portrait viewport uses its taller axis as the whole-circle threshold.
        val portrait = ScreenFrame(0.0, 0.0, 300.0, 600.0)
        assertTrue(MapRenderGuard.drawsRingWhole(600.0, portrait))
        assertFalse(MapRenderGuard.drawsRingWhole(600.5, portrait))
        assertNull(MapRenderGuard.ringRuns(ScreenPoint(150.0, 300.0), radius = 300.0, window = portrait, margin = 0.0, period = 10.0))
        assertNotNull(MapRenderGuard.ringRuns(ScreenPoint(150.0, 300.0), radius = 301.0, window = portrait, margin = 0.0, period = 10.0))

        // Non-finite center y or x returns empty list (never null).
        assertEquals(
            emptyList<MapRenderGuard.DashedRun>(),
            MapRenderGuard.ringRuns(ScreenPoint(200.0, Double.NaN), radius = 3_200.0, window = guardWindow, margin = 0.0, period = 10.0),
        )
        assertEquals(
            emptyList<MapRenderGuard.DashedRun>(),
            MapRenderGuard.ringRuns(ScreenPoint(Double.NEGATIVE_INFINITY, 150.0), radius = 3_200.0, window = guardWindow, margin = 0.0, period = 10.0),
        )
    }

    @Test
    fun shownMarksHandlesNegativeReachNegativeLimitTiesAndNonFinitePoints() {
        val points = listOf(
            ScreenPoint(190.0, 150.0), // index 0, dist 10 from (200, 150)
            ScreenPoint(210.0, 150.0), // index 1, dist 10 from (200, 150)
            ScreenPoint(200.0, 140.0), // index 2, dist 10 from (200, 150)
            ScreenPoint(-5.0, 150.0), // index 3, outside when reach <= 0
            ScreenPoint(Double.POSITIVE_INFINITY, 150.0), // index 4, excluded
            ScreenPoint(200.0, Double.NEGATIVE_INFINITY), // index 5, excluded
            ScreenPoint(200.0, Double.NaN), // index 6, excluded
        )
        // Negative or NaN reach clamps to 0.
        assertEquals(listOf(0, 1, 2), MapRenderGuard.shownMarks(points, window = guardWindow, reach = -10.0))
        assertEquals(listOf(0, 1, 2), MapRenderGuard.shownMarks(points, window = guardWindow, reach = Double.NaN))
        // Negative limit clamps to 0.
        assertEquals(emptyList<Int>(), MapRenderGuard.shownMarks(points, window = guardWindow, reach = 10.0, limit = -5))
        // Equidistant tie breaks by lower index.
        assertEquals(listOf(0), MapRenderGuard.shownMarks(points, window = guardWindow, reach = 0.0, limit = 1))
        assertEquals(listOf(0, 1), MapRenderGuard.shownMarks(points, window = guardWindow, reach = 0.0, limit = 2))
    }

    // MARK: - 3. Cross-Platform Zero-Drift Checks against Swift Sources

    private fun fnv1a64(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftMapRenderGuardTestAndConstantIsHere() {
        val swiftTestsFile = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationStandaloneTests/MapScaleTests.swift").readText()
        val guardSection = swiftTestsFile
            .substringAfter("// MARK: - Decision 1239")
            .substringBefore("private final class RecordingProjection")
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(guardSection)
            .map { it.groupValues[1].lowercase() }
            .toSet()
        assertEquals(13, swiftTests.size)
        val kotlinTests = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name.lowercase() }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - kotlinTests)

        val swiftSource = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapRenderGuard.swift").readText()
        assertTrue("static let ringTolerance = 0.05" in swiftSource)
        assertTrue("public static let markLimit = 64" in swiftSource)
        assertTrue("min(720, max(48," in swiftSource)
        assertEquals(0.05, MapRenderGuard.RING_TOLERANCE, 0.0)
        assertEquals(64, MapRenderGuard.MARK_LIMIT)
        assertEquals(48, MapRenderGuard.MIN_RING_SIDES)
        assertEquals(720, MapRenderGuard.MAX_RING_SIDES)
    }

    @Test
    fun mapRenderGuardHasNoAndroidImportsAndMatchesSwiftLock() {
        val kotlinSource = StringsAndWiringTestSources.source("MapRenderGuard.kt")
        assertFalse(kotlinSource.contains("import android."))
        assertFalse(kotlinSource.contains("import androidx."))

        val swiftSource = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapRenderGuard.swift").readText()
        val stripped = swiftSource.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals(
            "MapRenderGuard.swift changed: port the change to Kotlin, then update this lock",
            "dc5da38e5125a5be",
            fnv1a64(stripped),
        )
    }
}
