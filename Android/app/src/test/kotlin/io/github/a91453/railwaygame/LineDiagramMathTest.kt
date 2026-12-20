package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI

/** Decision 1715: the train diagram's spacing, window, cadence and live trains. */
class LineDiagramMathTest {
    private fun stop(name: String, x: Float, z: Float = 0f, index: Int = 0) = DiagramStopInput(name, index, x, z)

    private fun assertFinite(diagram: LineDiagram) {
        for (s in diagram.stations) assertTrue(s.y.isFinite() && s.y in 0f..1f)
        for (t in diagram.ticks) assertTrue(t.t.isFinite())
        for (trip in diagram.trips) for (p in trip.points) {
            assertTrue("$p", p.t.isFinite() && p.y.isFinite() && p.t in 0f..1f && p.y in 0f..1f)
        }
        for (live in diagram.liveTrains) assertTrue(live.t.isFinite() && live.y.isFinite())
        assertTrue(diagram.window.span > 0.0)
    }

    @Test
    fun noStop_oneStop_twoStops() {
        val none = LineDiagramMath.build(emptyList(), 3600.0, 6L, 45.0, emptyList())
        assertFalse(none.drawable)
        assertTrue(none.stations.isEmpty() && none.trips.isEmpty())
        assertFinite(none)

        val one = LineDiagramMath.build(listOf(stop("A", 5f)), 3600.0, 6L, 45.0,
            listOf(DiagramTrainInput(1L, 5f, 0f, 0f, true)))
        assertFalse(one.drawable)
        assertEquals(0.5f, one.stations.single().y)
        assertTrue(one.trips.isEmpty())
        assertEquals(0.5f, one.liveTrains.single().y)
        assertNull(one.liveTrains.single().direction)
        assertFinite(one)

        val two = LineDiagramMath.build(listOf(stop("A", 0f), stop("B", 3000f)), 3600.0, 6L, 45.0, emptyList())
        assertTrue(two.drawable)
        assertEquals(listOf(0f, 1f), two.stations.map { it.y })
        assertTrue(two.trips.isNotEmpty())
        assertFinite(two)
    }

    @Test
    fun stations_spacedByDistance_elseEvenly() {
        val proportional = LineDiagramMath.cumulativeDistances(
            listOf(stop("A", 0f), stop("B", 1000f), stop("C", 1000f, 3000f)),
        )
        assertArrayEquals(doubleArrayOf(0.0, 1000.0, 4000.0), proportional, 1e-6)
        assertArrayEquals(floatArrayOf(0f, 0.25f, 1f), LineDiagramMath.stationPositions(proportional), 1e-6f)
        assertTrue(LineDiagramMath.isProportional(proportional))

        // All at one point (no scene positions): evenly.
        val flat = LineDiagramMath.cumulativeDistances(List(5) { stop("S$it", 0f) })
        assertFalse(LineDiagramMath.isProportional(flat))
        assertArrayEquals(floatArrayOf(0f, 0.25f, 0.5f, 0.75f, 1f), LineDiagramMath.stationPositions(flat), 1e-6f)
        val diagram = LineDiagramMath.build(List(5) { stop("S$it", 0f) }, 0.0, 5L, 45.0, emptyList())
        assertFalse(diagram.proportional)
        assertTrue(diagram.trips.isNotEmpty())
        assertFinite(diagram)

        // A position that is not a number adds no length.
        val broken = LineDiagramMath.cumulativeDistances(listOf(stop("A", 0f), stop("B", Float.NaN), stop("C", 100f)))
        assertTrue(broken.all { it.isFinite() })
        assertTrue(LineDiagramMath.stationPositions(broken).all { it.isFinite() && it in 0f..1f })
        assertEquals(0, LineDiagramMath.stationPositions(DoubleArray(0)).size)
    }

    @Test
    fun labels_allUpToEight_thenTerminalsAndAnEvenSpread() {
        assertTrue(LineDiagramMath.labelledStations(8).all { it })
        assertTrue(LineDiagramMath.labelledStations(1).all { it })
        assertEquals(0, LineDiagramMath.labelledStations(0).size)
        for (n in 9..60) {
            val labels = LineDiagramMath.labelledStations(n)
            assertTrue(labels.first() && labels.last())
            assertEquals("n=$n", LineDiagramMath.MAX_LABELS, labels.count { it })
        }
        val twenty = LineDiagramMath.labelledStations(20)
        // Gaps between named stations differ by at most one.
        val named = twenty.indices.filter { twenty[it] }
        val gaps = named.zipWithNext { a, b -> b - a }
        assertTrue(gaps.max() - gaps.min() <= 1)
    }

    @Test
    fun window_isAnHourAroundNow_andWrapsAtMidnight() {
        val w = LineDiagramMath.window(8 * 3600.0)
        assertEquals(8 * 3600.0 - 900.0, w.startSeconds, 1e-9)
        assertEquals(8 * 3600.0 + 2700.0, w.endSeconds, 1e-9)
        assertEquals(3600.0, w.span, 1e-9)
        assertEquals(0.25f, w.nowT, 1e-6f)

        // 23:50: the window runs past midnight; ticks keep their clock labels.
        val late = LineDiagramMath.window(23 * 3600.0 + 50 * 60.0)
        val labels = LineDiagramMath.ticks(late).map { it.label }
        assertEquals(listOf("23:45", "00:00", "00:15", "00:30"), labels)
        // 00:05: the window starts before midnight.
        val early = LineDiagramMath.window(300.0)
        assertTrue(early.startSeconds < 0.0)
        assertEquals(listOf("00:00", "00:15", "00:30", "00:45"), LineDiagramMath.ticks(early).map { it.label })
        // 86400 is midnight again, and a whole day later is the same window.
        assertEquals(LineDiagramMath.window(0.0), LineDiagramMath.window(86_400.0))
        assertEquals(LineDiagramMath.window(3600.0), LineDiagramMath.window(3600.0 + 3 * 86_400.0))
        assertEquals(LineDiagramMath.window(86_100.0), LineDiagramMath.window(-300.0))
        // Not a number: midnight.
        assertEquals(LineDiagramMath.window(0.0), LineDiagramMath.window(Double.NaN))
        assertEquals(LineDiagramMath.window(0.0), LineDiagramMath.window(Double.POSITIVE_INFINITY))
        for (t in LineDiagramMath.ticks(late)) assertTrue(t.t in 0f..1f)
    }

    @Test
    fun clock_wraps() {
        assertEquals("00:00", LineDiagramMath.formatClock(0))
        assertEquals("23:59", LineDiagramMath.formatClock(86_399))
        assertEquals("00:00", LineDiagramMath.formatClock(86_400))
        assertEquals("23:45", LineDiagramMath.formatClock(-900))
        assertEquals(0.0, LineDiagramMath.wrapSecondsOfDay(86_400.0), 0.0)
        assertTrue(LineDiagramMath.wrapSecondsOfDay(-1e-12) < 86_400.0)
    }

    @Test
    fun headway_fallsBackAndHasAFloor() {
        assertEquals(360.0, LineDiagramMath.headwaySeconds(6L), 0.0)
        assertEquals(600.0, LineDiagramMath.headwaySeconds(0L), 0.0)
        assertEquals(600.0, LineDiagramMath.headwaySeconds(-4L), 0.0)
        assertTrue(LineDiagramMath.headwaySeconds(1L) >= LineDiagramMath.MIN_HEADWAY_SECONDS)
    }

    @Test
    fun cadence_everyHeadway_eachWay_interleaved() {
        // Two stops 4.5 km apart at 45 km/h: 360 s a run, no stop between.
        val stops = listOf(stop("A", 0f), stop("B", 4500f))
        val now = 10 * 3600.0
        val diagram = LineDiagramMath.build(stops, now, 10L, 45.0, emptyList())
        val window = diagram.window
        val outbound = diagram.trips.filter { it.direction == DiagramDirection.OUTBOUND }
        val inbound = diagram.trips.filter { it.direction == DiagramDirection.INBOUND }
        // 60 minutes, a run every 10: six leaving in the window and the one running into it;
        // inbound, half a headway later, has its first run leave right at the window's start
        // and its last at its very end (a single point, left out).
        assertEquals(7, outbound.size)
        assertEquals(6, inbound.size)
        // Outbound goes down (y up), inbound up.
        for (trip in outbound) assertTrue(trip.points.last().y > trip.points.first().y)
        for (trip in inbound) assertTrue(trip.points.last().y < trip.points.first().y)
        // A whole outbound run inside the window leaves at a multiple of the headway and takes 360 s.
        val whole = outbound.first { it.points.first().y == 0f && it.points.last().y == 1f }
        val leave = window.startSeconds + whole.points.first().t * window.span
        val arrive = window.startSeconds + whole.points.last().t * window.span
        assertEquals(0.0, Math.IEEEremainder(leave, 600.0), 1e-2)
        assertEquals(360.0, arrive - leave, 1e-2)
        // Inbound leaves half a headway later.
        val wholeIn = inbound.first { it.points.first().y == 1f && it.points.last().y == 0f }
        val leaveIn = window.startSeconds + wholeIn.points.first().t * window.span
        assertEquals(0.0, Math.IEEEremainder(leaveIn - 300.0, 600.0), 1e-2)
        assertFinite(diagram)
    }

    @Test
    fun cadence_dwellsAtIntermediateStops() {
        val points = LineDiagramMath.tripPoints(
            departure = 100.0,
            stopY = floatArrayOf(0f, 0.5f, 1f),
            segment = doubleArrayOf(60.0, 90.0),
            dwellSeconds = 30.0,
        )
        assertEquals(listOf(100.0 to 0f, 160.0 to 0.5f, 190.0 to 0.5f, 280.0 to 1f), points)
        assertTrue(LineDiagramMath.tripPoints(0.0, floatArrayOf(0f), doubleArrayOf(), 30.0).isEmpty())
        assertTrue(LineDiagramMath.tripPoints(0.0, floatArrayOf(0f, 1f), doubleArrayOf(1.0, 2.0), 30.0).isEmpty())
    }

    @Test
    fun clipping_cutsAtTheWindowEdges() {
        val window = DiagramWindow(1000.0, 2000.0, 1250.0)
        // Runs from 900 (y 0) to 1100 (y 1): enters halfway.
        val entering = LineDiagramMath.clip(listOf(900.0 to 0f, 1100.0 to 1f), window)
        assertEquals(listOf(DiagramPoint(0f, 0.5f), DiagramPoint(0.1f, 1f)), entering)
        // Runs from 1900 to 2100: leaves halfway.
        val leaving = LineDiagramMath.clip(listOf(1900.0 to 1f, 2100.0 to 0f), window)
        assertEquals(DiagramPoint(0.9f, 1f), leaving.first())
        assertEquals(1f, leaving.last().t, 1e-6f)
        assertEquals(0.5f, leaving.last().y, 1e-6f)
        // Wholly before or after: nothing.
        assertTrue(LineDiagramMath.clip(listOf(0.0 to 0f, 900.0 to 1f), window).isEmpty())
        assertTrue(LineDiagramMath.clip(listOf(2100.0 to 0f, 2300.0 to 1f), window).isEmpty())
        // Not a number: skipped.
        assertTrue(LineDiagramMath.clip(listOf(Double.NaN to 0f, 1500.0 to 1f), window).isEmpty())
        // Spanning the whole window.
        val spanning = LineDiagramMath.clip(listOf(0.0 to 0f, 3000.0 to 1f), window)
        assertEquals(0f, spanning.first().t)
        assertEquals(1f, spanning.last().t)
    }

    @Test
    fun cadence_acrossMidnight_staysInTheWindow() {
        val stops = List(6) { stop("S$it", it * 1500f, index = it) }
        for (now in listOf(0.0, 120.0, 86_000.0, 86_399.0, 86_400.0)) {
            val diagram = LineDiagramMath.build(stops, now, 7L, 45.0, emptyList())
            assertTrue("now=$now", diagram.trips.isNotEmpty())
            assertFinite(diagram)
            // A mark every 15 minutes: five when the window starts on one.
            assertTrue(diagram.ticks.size in 4..5)
        }
    }

    @Test
    fun cadence_isCapped_andLeftOutForAClosedLine() {
        val stops = listOf(stop("A", 0f), stop("B", 100f))
        val many = LineDiagramMath.trips(
            floatArrayOf(0f, 1f), doubleArrayOf(60.0), 1.0, LineDiagramMath.window(0.0),
        )
        // The floor of a minute between runs, and never more than the cap.
        assertTrue(many.size <= 2 * LineDiagramMath.MAX_TRIPS_PER_DIRECTION)
        assertTrue(many.count { it.direction == DiagramDirection.OUTBOUND } in 60..62)
        val nanHeadway = LineDiagramMath.trips(floatArrayOf(0f, 1f), doubleArrayOf(60.0), Double.NaN, LineDiagramMath.window(0.0))
        assertTrue(nanHeadway.isNotEmpty())
        val closed = LineDiagramMath.build(stops, 0.0, 5L, 45.0, emptyList(), drawCadence = false)
        assertTrue(closed.trips.isEmpty())
        assertTrue(closed.drawable)
    }

    @Test
    fun segmentTimes_followSpeed_withFloorAndFallback() {
        val cumulative = doubleArrayOf(0.0, 4500.0, 4510.0)
        val seconds = LineDiagramMath.segmentSeconds(cumulative, 45.0)
        assertEquals(360.0, seconds[0], 1e-6)
        assertEquals(LineDiagramMath.MIN_SEGMENT_SECONDS, seconds[1], 1e-6)
        // A speed that is not a number uses the commuter speed.
        assertEquals(360.0, LineDiagramMath.segmentSeconds(cumulative, Double.NaN)[0], 1e-6)
        assertEquals(360.0, LineDiagramMath.segmentSeconds(cumulative, 0.0)[0], 1e-6)
        assertArrayEquals(
            doubleArrayOf(LineDiagramMath.FALLBACK_SEGMENT_SECONDS, LineDiagramMath.FALLBACK_SEGMENT_SECONDS),
            LineDiagramMath.segmentSeconds(DoubleArray(3), 45.0),
            0.0,
        )
        assertEquals(0, LineDiagramMath.segmentSeconds(doubleArrayOf(0.0), 45.0).size)
        assertEquals(LineDiagramMath.HIGH_SPEED_KMH, LineDiagramMath.nominalSpeedKmh(true), 0.0)
        assertEquals(LineDiagramMath.COMMUTER_KMH, LineDiagramMath.nominalSpeedKmh(false), 0.0)
    }

    @Test
    fun liveTrains_projectOntoTheLine_withDirection() {
        // An L-shaped line: A (0,0) → B (1000,0) → C (1000,3000).
        val stops = listOf(stop("A", 0f, 0f), stop("B", 1000f, 0f), stop("C", 1000f, 3000f))
        val y = LineDiagramMath.stationPositions(LineDiagramMath.cumulativeDistances(stops))
        val window = LineDiagramMath.window(3600.0)
        // Halfway A–B, heading east (+x, yaw 0): outbound.
        val east = LineDiagramMath.projectTrain(DiagramTrainInput(1L, 500f, 20f, 0f, true), stops, y, window)!!
        assertEquals(0.125f, east.y, 1e-5f)
        assertEquals(DiagramDirection.OUTBOUND, east.direction)
        assertEquals(window.nowT, east.t)
        assertTrue(east.moving)
        // Two-thirds down B–C heading north (−z, yaw −π/2): inbound.
        val north = LineDiagramMath.projectTrain(
            DiagramTrainInput(2L, 1010f, 2000f, (-PI / 2).toFloat(), false), stops, y, window,
        )!!
        assertEquals(0.25f + 0.75f * (2000f / 3000f), north.y, 1e-4f)
        assertEquals(DiagramDirection.INBOUND, north.direction)
        assertFalse(north.moving)
        // Heading across the line: no direction.
        val across = LineDiagramMath.projectTrain(DiagramTrainInput(3L, 500f, 0f, (PI / 2).toFloat(), true), stops, y, window)!!
        assertNull(across.direction)
        // Beyond the ends: clamped to the terminals.
        assertEquals(0f, LineDiagramMath.projectTrain(DiagramTrainInput(4L, -800f, 0f, 0f, true), stops, y, window)!!.y)
        assertEquals(1f, LineDiagramMath.projectTrain(DiagramTrainInput(5L, 1000f, 9000f, 0f, true), stops, y, window)!!.y)
        // Not a number: left out; yaw not a number: no direction.
        assertNull(LineDiagramMath.projectTrain(DiagramTrainInput(6L, Float.NaN, 0f, 0f, true), stops, y, window))
        assertNull(LineDiagramMath.projectTrain(DiagramTrainInput(7L, 100f, 0f, Float.NaN, true), stops, y, window)!!.direction)
        // No stop, or rows that do not match: left out.
        assertNull(LineDiagramMath.projectTrain(DiagramTrainInput(8L, 0f, 0f, 0f, true), emptyList(), FloatArray(0), window))
        assertNull(LineDiagramMath.projectTrain(DiagramTrainInput(9L, 0f, 0f, 0f, true), stops, FloatArray(2), window))
    }

    @Test
    fun liveTrains_onStopsAtOnePoint_areFinite() {
        val stops = List(3) { stop("S$it", 50f, 50f) }
        val y = LineDiagramMath.stationPositions(LineDiagramMath.cumulativeDistances(stops))
        val live = LineDiagramMath.projectTrain(DiagramTrainInput(1L, 60f, 60f, 0f, true), stops, y, LineDiagramMath.window(0.0))!!
        assertTrue(live.y.isFinite())
        assertNull(live.direction)
    }

    @Test
    fun trainsOnLine_readsTheFrameRows() {
        val stride = GameCoreNative.TRAIN_3D_STRIDE
        val trains = FloatArray(3 * stride)
        for (i in 0 until 3) {
            val b = i * stride
            trains[b] = (i + 1).toFloat()
            trains[b + 1] = 100f * i
            trains[b + 2] = 7f
            trains[b + 3] = 50f * i
            trains[b + 4] = 0.5f * i
            trains[b + 5] = if (i == 1) 0f else 1f
        }
        val lineOf = mapOf(1L to 2, 2L to 2, 3L to 0)
        val onLine = LineDiagramMath.trainsOnLine(trains, 3, 2) { lineOf[it] }
        assertEquals(
            listOf(
                DiagramTrainInput(1L, 0f, 0f, 0f, true),
                DiagramTrainInput(2L, 100f, 50f, 0.5f, false),
            ),
            onLine,
        )
        assertTrue(LineDiagramMath.trainsOnLine(trains, 3, 5) { lineOf[it] }.isEmpty())
        assertEquals(1, LineDiagramMath.trainsOnLine(trains, 1, 2) { lineOf[it] }.size)
        assertTrue(LineDiagramMath.trainsOnLine(trains, 99, 0) { lineOf[it] }.size == 1)
    }

    @Test
    fun manyStops_fullDiagram_isFiniteAndLabelled() {
        val stops = List(30) { stop("Station $it", it * 800f, (it % 3) * 200f, index = it) }
        val trains = List(12) { DiagramTrainInput(it.toLong(), it * 2000f, 100f, if (it % 2 == 0) 0f else PI.toFloat(), it % 3 != 0) }
        val diagram = LineDiagramMath.build(stops, 17 * 3600.0 + 1234.5, 4L, 45.0, trains)
        assertEquals(30, diagram.stations.size)
        assertEquals(LineDiagramMath.MAX_LABELS, diagram.stations.count { it.labelled })
        assertEquals(12, diagram.liveTrains.size)
        assertTrue(diagram.proportional)
        assertEquals(240.0, diagram.headwaySeconds, 0.0)
        // Station rows go down the line in order.
        assertTrue(diagram.stations.zipWithNext().all { (a, b) -> a.y <= b.y })
        assertFinite(diagram)
    }
}
