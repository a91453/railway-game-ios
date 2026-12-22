package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.hypot

/** Decision 1842: what a finger touches on the network overview, and its zoom and pan. */
class NetworkOverviewHitUnitTest {
    // 10 km by 10 km in 200 by 200 dp: 50 m a dp at the least zoom.
    private val region = MiniMapBounds(0.0, 0.0, 10_000.0, 10_000.0)
    private val size = MiniMapSize(200.0, 200.0)
    private val whole = NetworkOverviewViewport.fit(region, size)
    private val near = 1e-6

    private fun hit(
        x: Double,
        y: Double,
        stations: List<NetworkOverviewStation> = emptyList(),
        trains: List<NetworkOverviewTrain> = emptyList(),
        view: NetworkOverviewViewport = whole,
    ) = NetworkOverviewHitTest.hit(MiniMapPoint(x, y), view, stations, trains)

    @Test
    fun theReachIsThatOfA48DpTarget() {
        assertTrue(NETWORK_OVERVIEW_HIT_RADIUS_DP in 22.0..24.0)
        assertTrue(NETWORK_OVERVIEW_HIT_RADIUS_DP * 2 >= MIN_TOUCH_TARGET_DP.value)
    }

    @Test
    fun aStationComesBeforeATrain_evenOneRightUnderTheFinger() {
        val station = NetworkOverviewStation(7, 5_000.0, 5_000.0) // at (100, 100)
        val train = NetworkOverviewTrain(42L, 6_000.0, 5_000.0) // at (120, 100)
        assertEquals(NetworkOverviewHit.Station(7, 5_000.0, 5_000.0), hit(120.0, 100.0, listOf(station), listOf(train)))
        // Past the station's reach the train is touched.
        assertEquals(NetworkOverviewHit.Train(42L), hit(125.0, 100.0, listOf(station), listOf(train)))
    }

    @Test
    fun theNearestOfAKindIsTouched_andTheFirstOfTwoAsNear() {
        val stations = listOf(NetworkOverviewStation(1, 4_000.0, 5_000.0), NetworkOverviewStation(2, 5_000.0, 5_000.0))
        assertEquals(1, (hit(88.0, 100.0, stations) as NetworkOverviewHit.Station).stationIndex)
        assertEquals(2, (hit(92.0, 100.0, stations) as NetworkOverviewHit.Station).stationIndex)
        assertEquals(1, (hit(90.0, 100.0, stations) as NetworkOverviewHit.Station).stationIndex)
        val trains = listOf(NetworkOverviewTrain(1L, 4_000.0, 5_000.0), NetworkOverviewTrain(2L, 5_000.0, 5_000.0))
        assertEquals(NetworkOverviewHit.Train(2L), hit(99.0, 100.0, trains = trains))
    }

    @Test
    fun onTheRadiusIsATouch_andJustOutsideIsTheGround() {
        val station = listOf(NetworkOverviewStation(0, 5_000.0, 5_000.0))
        val train = listOf(NetworkOverviewTrain(9L, 5_000.0, 5_000.0))
        assertTrue(hit(124.0, 100.0, station) is NetworkOverviewHit.Station)
        assertTrue(hit(124.0, 100.0, trains = train) is NetworkOverviewHit.Train)
        assertEquals(NetworkOverviewHit.Ground(6_205.0, 5_000.0), hit(124.1, 100.0, station))
        assertTrue(hit(124.1, 100.0, trains = train) is NetworkOverviewHit.Ground)
        // The reach is in dp: ten times closer, the same dp is a tenth of the ground.
        val closer = whole.zoomed(10.0)
        assertTrue(hit(124.0, 100.0, station, view = closer) is NetworkOverviewHit.Station)
        val ground = hit(124.1, 100.0, station, view = closer) as NetworkOverviewHit.Ground
        assertEquals(5_120.5, ground.x, near)
    }

    @Test
    fun nothingBuiltAndBrokenInput_doNotCrash() {
        assertEquals(NetworkOverviewHit.Ground(5_000.0, 5_000.0), hit(100.0, 100.0))
        assertNull(hit(Double.NaN, 100.0))
        assertNull(hit(100.0, Double.POSITIVE_INFINITY))
        val broken = listOf(NetworkOverviewStation(0, Double.NaN, 5_000.0))
        assertTrue(hit(100.0, 100.0, broken, listOf(NetworkOverviewTrain(1L, 5_000.0, Double.NaN))) is NetworkOverviewHit.Ground)
        assertTrue(networkOverviewStations(emptyList()).isEmpty())
        assertTrue(networkOverviewTrains(FloatArray(0), 0).isEmpty())
        assertTrue(networkOverviewTrains(FloatArray(0), 5).isEmpty())
        // A tap beside the network flies no further than its edge.
        val wide = NetworkOverviewViewport.fit(region, MiniMapSize(400.0, 200.0))
        assertEquals(NetworkOverviewHit.Ground(0.0, 5_000.0), hit(10.0, 100.0, view = wide))
    }

    @Test
    fun aDotOutsideTheViewIsNotTouched() {
        val closer = whole.zoomed(10.0) // 90..110 % of the middle: 4500..5500
        val outside = listOf(NetworkOverviewStation(0, 5_550.0, 5_000.0)) // 10 dp past the right edge
        assertTrue(hit(199.0, 100.0, outside, view = closer) is NetworkOverviewHit.Ground)
    }

    @Test
    fun depotsAndStationsWithNoPlaceHaveNoDot() {
        val stations = networkOverviewStations(
            listOf(
                StationPlace("A", 121.0, 25.0, false, sceneX = 1f, sceneZ = 2f, index = 0),
                StationPlace("Depot", 121.0, 25.0, true, sceneX = 1f, sceneZ = 2f, index = 1),
                StationPlace("X", 121.0, 25.0, false, sceneX = Float.NaN, sceneZ = 2f, index = 2),
            ),
        )
        assertEquals(listOf(NetworkOverviewStation(0, 1.0, 2.0)), stations)
    }

    @Test
    fun screenAndWorldAreEachOthersInverse_zoomedAndPanned() {
        val view = whole.zoomed(6.0, MiniMapPoint(30.0, 170.0)).panned(-12.0, 7.0)
        for (p in listOf(MiniMapPoint(0.0, 0.0), MiniMapPoint(200.0, 200.0), MiniMapPoint(33.0, 141.0))) {
            val world = view.worldPoint(p)
            val back = view.screenPoint(world.x, world.y)
            assertTrue(hypot(back.x - p.x, back.y - p.y) < near)
        }
    }

    @Test
    fun zoomKeepsWhatIsUnderTheFinger_andStaysBetweenItsLimits() {
        val focus = MiniMapPoint(60.0, 120.0)
        val under = whole.worldPoint(focus)
        val closer = whole.zoomed(4.0, focus)
        assertEquals(4.0, closer.zoom, near)
        assertEquals(under.x, closer.worldPoint(focus).x, near)
        assertEquals(under.y, closer.worldPoint(focus).y, near)

        assertEquals(NETWORK_OVERVIEW_MIN_ZOOM, whole.zoomed(0.01).zoom, near)
        val closest = whole.zoomed(1e9)
        assertEquals(whole.maxZoom, closest.zoom, near)
        assertEquals(NETWORK_OVERVIEW_CLOSEST_METRES_PER_DP, 1 / closest.scale, near)
        // Zoomed all the way out the network is in the middle again.
        assertEquals(whole, closest.panned(400.0, 400.0).zoomed(1e-9))
        for (bad in listOf(0.0, -1.0, Double.NaN, Double.POSITIVE_INFINITY)) assertEquals(whole, whole.zoomed(bad))
    }

    @Test
    fun panStopsAtTheNetworksEdge_andDoesNothingWithAllOfItInView() {
        assertEquals(whole, whole.panned(50.0, -50.0))
        val closer = whole.zoomed(2.0)
        val corner = closer.panned(1e6, 1e6)
        assertEquals(0.0, corner.visible.minX, near)
        assertEquals(0.0, corner.visible.minY, near)
        assertEquals(10_000.0, closer.panned(-1e6, -1e6).visible.maxX, near)
        assertEquals(closer, closer.panned(Double.NaN, 1.0))
        // A finger 10 dp to the right shows 250 m more on the left.
        assertEquals(closer.centerX - 250.0, closer.panned(10.0, 0.0).centerX, near)
    }

    @Test
    fun anotherRoomKeepsThePlaceAndTheZoom() {
        val view = whole.zoomed(4.0).panned(-20.0, 30.0)
        val taller = view.resized(MiniMapSize(200.0, 600.0))
        assertEquals(view.zoom, taller.zoom, near)
        assertEquals(view.centerX, taller.centerX, near)
        assertEquals(view, view.resized(MiniMapSize(0.0, 100.0)))
        assertEquals(view, view.resized(size))
        // Opened before its size is known, it shows the whole network once it is.
        assertEquals(whole, NetworkOverviewViewport.fit(region, MiniMapSize(0.0, 0.0)).resized(size))
    }

    @Test
    fun aNetworkOfOneStationHasAZoomToo() {
        val point = NetworkOverviewViewport.fit(MiniMapBounds(5.0, 5.0, 5.0, 5.0), size)
        assertTrue(point.scale.isFinite() && point.scale > 0)
        assertTrue(point.maxZoom >= 4.0)
        val at = point.screenPoint(5.0, 5.0)
        assertEquals(100.0, at.x, near)
        assertEquals(100.0, at.y, near)
    }
}
