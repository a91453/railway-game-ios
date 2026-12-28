package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Lane
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Place
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Schedule
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.QueueClass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2351: the queues of the streets beside iOS's, from the roads as this
 * map reads them off GameCoreC's mesh to where each vehicle's front is.
 * `street_queue_ios.txt` is what iOS's own `Map3DStreetQueueTests` writes for the
 * same roads (and checks itself by): `R` a town's roads, `X` the first one's stop
 * lines, `Q` its schedules, `P` where each vehicle's front is, how far out and
 * how it is turned, `F` whole frames at 1x and 60x.
 */
class Map3DStreetQueueTest {
    private val ios = checkNotNull(javaClass.classLoader?.getResource("street_queue_ios.txt")).readText().trim().lines().map { it.split(" ") }
    private val areas = mapOf(
        "taipei" to TrafficArea.TAIPEI, "taiwan" to TrafficArea.TAIWAN, "kansai" to TrafficArea.KANSAI, "kyushu" to TrafficArea.KYUSHU,
        "hongKong" to TrafficArea.HONG_KONG, "finland" to TrafficArea.FINLAND, "finlandSummer" to TrafficArea.FINLAND_SUMMER,
    )

    /** Under 45 degrees iOS takes both roads for one main road, this map does not: its lines only. */
    private val sharp = "taipeiSharp"

    private fun rows(kind: String) = ios.filter { it[0] == kind }

    /** Each town's first road, read from a mesh of all of them. */
    private val lanes: Map<String, Lane> = rows("R").groupBy { it[1] }.mapValues { (_, roads) ->
        val land = StreetTraffic3DTest.Land()
        for (road in roads) {
            val (ax, az, bx, bz) = road.subList(3, 7).map { it.toDouble().toFloat() }
            land.road(ax, az, bx, bz, half = road[7].toFloat())
        }
        StreetRoads3D.of(land.solid(), ground = null).lanes(emptyList(), areas.getValue(roads[0][2])).first()
    }

    private val streets = HashMap<Pair<String, String>, Streets>()
    private fun streets(town: String, density: String) =
        streets.getOrPut(town to density) { Streets(listOf(lanes.getValue(town)), Map3DTrafficDensity.valueOf(density.uppercase())) }

    private val queued = lanes.keys - sharp

    /** 60x halves the vehicles, as the map does for itself. */
    private fun limits(speed: Int) = Map3DStreetLimits.from(Map3DStreetDetail.FULL).scaledForSpeed(if (speed == 60) GameSpeed.X60 else GameSpeed.X1)

    @Test
    fun theStopLinesAreWhereIOSPaintsThem() {
        val lines = rows("X").groupBy { it[1] }
        assertEquals(lanes.keys, lines.keys)
        assertEquals(7, lanes.size)
        for ((town, told) in lines) {
            val made = lanes.getValue(town).stops.sortedWith(compareBy({ it.direction }, { it.at }))
            assertEquals(town, told.size, made.size)
            for ((stop, row) in made.zip(told)) {
                val name = row.joinToString(" ")
                assertEquals(name, row[2].toDouble(), stop.at.toDouble(), 1e-4)
                assertEquals(name, row[3].toFloat(), stop.direction, 0f)
                assertEquals(name, row[5].toInt(), stop.group)
                if (town != sharp) assertEquals(name, row[4].uppercase(), stop.road.name)
            }
        }
    }

    @Test
    fun everyFrontIsWhereIOSHasIt() {
        val trips = rows("Q")
        assertEquals(queued.size * 3 * 2, trips.size)
        for (row in trips) {
            val schedule = checkNotNull(streets(row[1], row[2]).schedule(0, row[3].toFloat()))
            val name = row.joinToString(" ")
            assertEquals(name, row[4].toInt(), schedule.count)
            assertEquals(name, row[5].toInt(), schedule.riders.size)
            assertEquals(name, row[6].toDouble(), schedule.way.lap, 0.0)
        }
        val spot = Place()
        var fronts = 0
        for (row in rows("P")) {
            val schedule = checkNotNull(streets(row[1], row[2]).schedule(0, row[3].toFloat()))
            val told = row.drop(5).filter { it.isNotEmpty() }.associate { one -> one.split(":").let { it[0].toInt() to it.drop(1).map(String::toDouble) } }
            for (rider in schedule.riders.indices) {
                val name = row.take(5).joinToString(" ") + " $rider"
                assertEquals(name, rider in told, schedule.place(rider, row[4].toDouble(), spot))
                val (front, out, turn) = told[rider] ?: continue
                assertEquals(name, front, spot.along + schedule.riders[rider].half, 1e-4)
                assertEquals(name, out, spot.out, 1e-4)
                assertEquals(name, turn, spot.turn, 1e-4)
                fronts += 1
            }
        }
        assertTrue("$fronts", fronts > 5_000)
    }

    /** iOS's rows leave out what it draws from its other buffers: the lorries, the regions' taxis. */
    @Test
    fun aWholeFrameIsIOSs() {
        var seen = 0
        for (row in rows("F")) {
            val name = row.take(4).joinToString(" ")
            val lane = lanes.getValue(row[1])
            val middle = FloatArray(5).also { lane.path.at(lane.path.length / 2, it) }
            val speed = row[3].toInt()
            val frame = Map3DStreetLifeEngine.Frame()
            streets(row[1], row[2]).frame(middle[0], middle[2], 300f, 77.25, limits(speed), if (speed == 60) null else 5_000.5, frame)
            val own = (0 until frame.count).filter { StreetVehicleMeshes.NAMES[frame.mesh[it]].let { mesh -> !mesh.startsWith("veh-") && !mesh.startsWith("car-taxi-") } }
            assertEquals(name, row[4].toInt(), own.size)
            assertEquals(name, row[5].toInt(), frame.buses)
            for (one in row.drop(6).filter { it.isNotEmpty() }) {
                val told = one.split(":").map(String::toFloat)
                val at = own.minBy { hypot(frame.places[it * 5] - told[0], frame.places[it * 5 + 2] - told[1]) }
                val made = listOf(frame.places[at * 5], frame.places[at * 5 + 2], frame.places[at * 5 + 3] * frame.size[at], frame.places[at * 5 + 4] * frame.size[at])
                for (axis in 0..3) assertEquals("$name $one $made", told[axis], made[axis], 2e-4f)
                seen += 1
            }
        }
        assertTrue("$seen", seen > 1_000)
    }

    // region What must never be, on every road, at every density

    private fun everySchedule(body: (String, Schedule) -> Unit) {
        for (town in queued) for (density in listOf("sparse", "normal", "busy")) for (direction in listOf(1f, -1f)) {
            body("$town $density $direction", checkNotNull(streets(town, density).schedule(0, direction)))
        }
    }

    private fun halfWidth(kind: QueueClass) = when (kind) {
        QueueClass.SCOOTER -> 0.34
        QueueClass.CAR -> 0.93
        QueueClass.HEAVY -> 1.28
    }

    /** A vehicle's outline: its middle, half its length and width, and its slope across the lane. */
    private class Outline(val along: Double, val out: Double, val half: Double, val wide: Double, slope: Double) {
        val ahead = 1 / sqrt(1 + slope * slope)
        val aside = slope / sqrt(1 + slope * slope)
        fun reach(x: Double, y: Double) = half * abs(ahead * x + aside * y) + wide * abs(-aside * x + ahead * y)

        /** How deep the two are in one another, metres; 0 or less when apart. */
        fun into(other: Outline): Double = listOf(ahead to aside, -aside to ahead, other.ahead to other.aside, -other.aside to other.ahead).minOf { (x, y) ->
            reach(x, y) + other.reach(x, y) - abs((along - other.along) * x + (out - other.out) * y)
        }
    }

    @Test
    fun nobodyRunsIntoAnother() = everySchedule { name, schedule ->
        val spot = Place()
        val step = 0.25
        for (tick in 0 until (schedule.way.lap / step).toInt()) {
            val on = schedule.riders.mapNotNull { rider ->
                if (!schedule.place(schedule.riders.indexOf(rider), tick * step, spot) || spot.along <= 0) return@mapNotNull null
                Outline(spot.along, spot.out, rider.half, halfWidth(rider.kind), spot.turn)
            }.sortedBy { it.along }
            for ((rank, a) in on.withIndex()) {
                for (at in rank + 1 until min(on.size, rank + 8)) assertTrue("$name at ${tick * step}: ${a.along} and ${on[at].along}", a.into(on[at]) <= 0.02)
            }
        }
    }

    @Test
    fun nobodyStandsOnACrossingOrInTheJunction() = everySchedule { name, schedule ->
        assertTrue(name, schedule.keepsClear && schedule.fits)
        for (rider in schedule.riders.indices) for (stand in schedule.stands(rider)) {
            val front = stand.at + schedule.riders[rider].half
            val isFirst = schedule.way.lines.any { abs(it.junction.carStopLine - front) < 1e-6 }
            for (line in schedule.way.lines) {
                val isOn = front > line.junction.frontLine + 1e-6 && (front < line.junction.crosswalkEnd || stand.at - schedule.riders[rider].half < line.clear - 1e-6 && !isFirst)
                assertTrue("$name $rider at $front", !isOn)
            }
        }
    }

    @Test
    fun theBoxHoldsScootersAlone_noMoreThanItHasPlaces() {
        var fullest = 0
        everySchedule { name, schedule ->
            val spot = Place()
            for (line in schedule.way.lines) {
                val junction = line.junction
                fun isIn(front: Double) = front > junction.carStopLine + 1e-6 && front <= junction.frontLine + 1e-6
                val boxed = schedule.riders.indices.flatMap { rider -> schedule.stands(rider).filter { isIn(it.at + schedule.riders[rider].half) }.map { rider to it } }
                if (!junction.hasScooterBox) assertEquals(name, 0, boxed.size)
                for ((rider, stand) in boxed) {
                    assertEquals(name, QueueClass.SCOOTER, schedule.riders[rider].kind)
                    assertTrue("$name $rider", stand.at - schedule.riders[rider].half >= junction.carStopLine - Map3DRoadMarkingsEngine.STOP_DEPTH - 1e-6)
                    assertTrue("$name $rider", abs(stand.out) + halfWidth(QueueClass.SCOOTER) <= junction.laneWidth / 2)
                }
                for (second in 0 until schedule.way.lap.toInt()) {
                    val inside = boxed.map { it.first }.toSet().count { rider ->
                        schedule.place(rider, second.toDouble(), spot)
                        val here = spot.along
                        schedule.place(rider, second + 0.1, spot) && spot.along == here && isIn(here + schedule.riders[rider].half)
                    }
                    assertTrue("$name: $inside at $second", inside <= junction.scooterCapacity)
                    fullest = maxOf(fullest, inside)
                }
            }
        }
        assertEquals("a box that fills", 6, fullest)
    }

    @Test
    fun aFrameKeepsWithinItsLimits_noneAtAllWithoutTraffic() {
        for (town in queued) for (density in Map3DTrafficDensity.entries) for (speed in listOf(1, 60)) {
            val lane = lanes.getValue(town)
            val limits = limits(speed)
            assertEquals(if (speed == 60) 90 else 180, limits.vehicles)
            assertEquals(Map3DStreetLimits.from(Map3DStreetDetail.FULL).buses, limits.buses)
            val frame = Map3DStreetLifeEngine.Frame()
            Streets(List(8) { lane }, density).frame(0f, 0f, 500f, 77.25, limits, if (speed == 60) null else 5_000.5, frame)
            assertTrue("$town $density", frame.count <= limits.vehicles && frame.buses <= limits.buses)
            assertEquals("$town $density", density == Map3DTrafficDensity.NONE, frame.count == 0)
        }
    }

    // endregion
}
