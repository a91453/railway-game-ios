package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Lane
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Path
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Place
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.SignalRoad
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Window
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * Decision 2335: the street traffic's rules beside iOS's. `street_life_ios.txt`
 * is what `Map3DStreetLife` itself gave (on 2026-12-28, as decision 2336 has it, and `S` and `F` with the signals as decision 2351):
 * `V` which vehicle has each place in each area, on a main road, down a lane 5 m
 * wide and where they are close; `S` how far along it is at a time as it waits
 * at the signals, `F` whole frames; `M` and `P` the regions' own vehicles
 * ([StreetRegionalVehiclesTest]).
 */
class Map3DStreetLifeEngineTest {
    private val ios = checkNotNull(javaClass.classLoader?.getResource("street_life_ios.txt")).readText().trim().lines().map { it.split(" ") }

    private fun swift(name: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    private val bent = Path(floatArrayOf(0f, 0f, 0f, 1_200f, 3f, 160f, 2_000f, 0f, 0f))

    private fun lane(
        area: TrafficArea = TrafficArea.TAIWAN, stops: List<Stop> = emptyList(), path: Path = bent, perHundred: Float = 4f, half: Float = 9f,
        seedX: Int = -341, buses: Boolean = true, scooters: Boolean = true,
    ) = Lane(path, half, twoWay = true, speed = 11f, perHundred, scooters, seedX, seedZ = 7, buses, area, stops)

    private val stops = listOf(
        Stop(700f, 1f, SignalRoad.MAIN, 1), Stop(760f, -1f, SignalRoad.MAIN, 1), Stop(1_500f, 1f, SignalRoad.CROSS, 3), Stop(1_560f, -1f, SignalRoad.CROSS, 3),
    )

    private fun hex(colour: Int) = Integer.toHexString(colour)

    @Test
    fun theVehicleOfEveryPlaceIsIOSs_inEveryArea() {
        val rows = ios.filter { it[0] == "V" }
        assertEquals(7 * 2 * (40 + 16 + 16), rows.size)
        assertEquals(TrafficArea.entries.toSet(), rows.map { TrafficArea.valueOf(it[1]) }.toSet())
        for (row in rows) {
            val lane = lane(TrafficArea.valueOf(row[1]), half = row[2].toFloat(), perHundred = row[3].toFloat(), scooters = row[4] == "true", buses = row[5] == "true")
            val (count, spacing) = checkNotNull(Map3DStreetLifeEngine.places(lane, Map3DTrafficDensity.NORMAL))
            val made = Map3DStreetLifeEngine.vehicle(row[7].toInt(), count, lane, row[6].toFloat(), spacing)
            val told = listOf(
                made.kind.swiftName, made.model.swiftName, hex(made.tint), made.beside?.swiftName ?: "-", if (made.beside == null) "-" else hex(made.besideTint),
                "%.5f".format(made.jitter), made.special?.meshKey ?: "-",
            )
            assertEquals(row.take(8).joinToString(" "), row.drop(8), told)
        }
        // Among them every kind the table has but Hong Kong's few minibuses, and every area's own lorry.
        assertEquals((TrafficKind.entries - TrafficKind.MINIBUS).map { it.swiftName }.toSet(), rows.map { it[8] }.toSet())
        assertTrue(rows.map { it[14] }.toSet().containsAll(Map3DStreetLifeEngine.REGIONAL_KINDS.map { it.meshKey }))
    }

    @Test
    fun theWaitsAtTheSignalsAreIOSs() {
        val rows = ios.filter { it[0] == "S" }
        assertEquals(428, rows.size)
        val spot = Place()
        val streets = HashMap<Pair<String, String>, Streets>()
        for (row in rows) {
            val schedule = checkNotNull(
                streets.getOrPut(row[1] to row[2]) { Streets(listOf(lane(TrafficArea.valueOf(row[1]), stops)), parseTrafficDensity(row[2])) }
                    .schedule(0, row[3].toFloat()),
            )
            assertEquals(row[4].toInt(), schedule.count)
            assertEquals(row[5].toDouble(), schedule.way.lap, 0.0)
            val isThere = schedule.place(row[6].toInt(), row[7].toDouble(), spot)
            assertEquals(row.joinToString(" "), row[8] != "-", isThere)
            if (isThere) assertEquals(row.joinToString(" "), row[8].toDouble(), spot.along, 1e-4)
        }
    }

    @Test
    fun aWholeFrameIsIOSs_byTheClockAndByTheSignals() {
        val frames = ios.filter { it[0] == "F" }.groupBy { it.subList(1, 4) }
        val asked = Map3DTrafficDensity.entries.map { TrafficArea.TAIPEI to it } +
            listOf(TrafficArea.KANSAI, TrafficArea.KYUSHU, TrafficArea.HONG_KONG, TrafficArea.FINLAND_SUMMER).map { it to Map3DTrafficDensity.NORMAL }
        for ((area, density) in asked) {
            for (signals in listOf(null, 5_000.5)) {
                val rows = frames[listOf(area.name, "${signals != null}", trafficDensityToStorageKey(density))].orEmpty()
                val frame = Map3DStreetLifeEngine.Frame()
                Streets(listOf(lane(area, stops)), density).frame(900f, 100f, 300f, 77.25, Map3DStreetLimits(0, 100_000, 30), signals, frame)
                assertEquals("$area $signals $density", rows.size, frame.count)
                assertEquals(density == Map3DTrafficDensity.NONE, rows.isEmpty())
                for (row in rows) {
                    val (x, y, z) = row.subList(5, 8).map { it.toFloat() }
                    val at = (0 until frame.count).minBy { hypot(frame.places[it * 5] - x, frame.places[it * 5 + 2] - z) }
                    val told = row.joinToString(" ")
                    assertEquals(told, x, frame.places[at * 5], 0.05f)
                    assertEquals(told, y, frame.places[at * 5 + 1], 0.01f)
                    assertEquals(told, z, frame.places[at * 5 + 2], 0.05f)
                    // iOS's matrix holds the way it faces times its size.
                    assertEquals(told, row[8].toFloat(), frame.places[at * 5 + 3] * frame.size[at], 0.01f)
                    assertEquals(told, row[9].toFloat(), frame.places[at * 5 + 4] * frame.size[at], 0.01f)
                    val mesh = StreetVehicleMeshes.NAMES[frame.mesh[at]]
                    assertEquals(told, row[4], mesh)
                    val red = Integer.reverseBytes(frame.tint[at]) ushr 8
                    if (mesh !in listOf("lowFloorBus", "coachBus", "midiBus")) assertEquals(told, row[10], "%06x".format(red))
                }
            }
        }
    }

    @Test
    fun theFourDensities() {
        val straight = Path(floatArrayOf(0f, 0f, 0f, 2_000f, 0f, 0f))
        fun count(density: Map3DTrafficDensity) =
            Streets(listOf(lane(TrafficArea.KANSAI, path = straight, perHundred = 2f)), density).vehicleCount
        // 40 each way, two ways.
        assertEquals(listOf(0, 32, 80, 120), Map3DTrafficDensity.entries.map(::count))
        assertEquals(listOf(0f, 0.4f, 1f, 1.5f), Map3DTrafficDensity.entries.map { count(it) / 80f })
    }

    @Test
    fun aFrameKeepsWithinTheBudget_theNearestFirst() {
        val roads = (0 until 6).map { lane(path = Path(floatArrayOf(-3_000f, 0f, it * 60f, 3_000f, 0f, it * 60f)), seedX = it * 977) }
        val streets = Streets(roads, Map3DTrafficDensity.BUSY)
        val all = Map3DStreetLifeEngine.Frame()
        streets.frame(0f, 0f, 500f, 12.0, Map3DStreetLimits(0, 10_000, 10_000), null, all)
        for (tier in Map3DDeviceTier.entries) {
            for (step in Map3DLoadStep.entries) {
                val limits = Map3DMotionBudget(tier, step).limits(trafficDensity = Map3DTrafficDensity.BUSY)
                assertTrue(all.count > limits.vehicles)
                val frame = Map3DStreetLifeEngine.Frame()
                streets.frame(0f, 0f, 500f, 12.0, limits, null, frame)
                assertTrue("$tier $step ${frame.count}", frame.count <= limits.vehicles && frame.count >= limits.vehicles * 9 / 10)
                assertTrue(frame.buses <= limits.buses)
                fun away(of: Map3DStreetLifeEngine.Frame, at: Int) = hypot(of.places[at * 5], of.places[at * 5 + 2])
                if (frame.count == 0) continue
                val farthest = (0 until frame.count).maxOf { away(frame, it) }
                assertEquals("every nearer one is there", (0 until all.count).count { away(all, it) <= farthest }, frame.count)
                assertTrue("the last of them has all but gone", frame.size[frame.count - 1] < 0.2f)
            }
            val none = Map3DStreetLifeEngine.Frame()
            streets.frame(0f, 0f, 500f, 12.0, Map3DMotionBudget(tier).limits(trafficDensity = Map3DTrafficDensity.NONE), null, none)
            assertEquals("none at once, before the roads are worked out anew", 0, none.count)
        }
        val high = Map3DStreetLifeEngine.Frame()
        streets.frame(0f, 0f, 1_301f, 12.0, Map3DStreetLimits(0, 100, 10), null, high)
        assertEquals("too high to see any", 0, high.count)
    }

    @Test
    fun trafficKeepsToItsRegionsSide_andNeverGoesBack() {
        val straight = Path(floatArrayOf(0f, 0f, 0f, 2_000f, 0f, 0f))
        for (area in TrafficArea.entries) {
            val region = area.region
            val streets = Streets(listOf(lane(area, path = straight)), Map3DTrafficDensity.NORMAL)
            val frame = Map3DStreetLifeEngine.Frame()
            streets.frame(1_000f, 0f, 300f, 3.0, Map3DStreetLimits(0, 1_000, 30), null, frame)
            assertTrue(frame.count > 20)
            for (at in 0 until frame.count) {
                // Heading east (x up), the right is south (z up); Hong Kong and Japan keep left.
                val right = frame.places[at * 5 + 3] * frame.places[at * 5 + 2] > 0
                assertEquals("$region", region != StreetRegion.HONG_KONG && region != StreetRegion.JAPAN, right)
            }
        }
        val schedule = checkNotNull(Streets(listOf(lane(stops = stops)), Map3DTrafficDensity.NORMAL).schedule(0, 1f))
        var stood = 0
        val spot = Place()
        for (rider in schedule.riders.indices) {
            var last = Double.NaN
            for (tick in 0 until 700) {
                val at = if (schedule.place(rider, tick * 0.5, spot)) spot.along else Double.NaN
                if (!at.isNaN() && !last.isNaN() && at > 1) assertTrue("$rider $tick $last $at", at >= last - 1e-6 || at < 6)
                if (at == last) stood += 1
                last = at
            }
        }
        assertTrue("some wait at the red light", stood > 100)
    }

    @Test
    fun theSignals() {
        assertTrue(Map3DStreetStopsEngine.changes(1) && Map3DStreetStopsEngine.changes(10))
        assertTrue(!Map3DStreetStopsEngine.changes(60) && !Map3DStreetStopsEngine.changes(600))
        for (group in 0 until Map3DStreetStopsEngine.GROUPS) {
            val main = Window.driving(SignalRoad.MAIN, group)
            val cross = Window.driving(SignalRoad.CROSS, group)
            for (second in 0 until 140) assertTrue("never both", !(main.isOpen(second.toDouble()) && cross.isOpen(second.toDouble())))
            assertEquals(32, (0 until 70).count { main.isOpen(it.toDouble()) })
            assertEquals(28, (0 until 70).count { cross.isOpen(it.toDouble()) })
        }
        val timing = swift("Map3DSignalTiming.swift")
        for (number in listOf("cycle: Int64 = 70", "mainAmber: Int64 = 32", "mainRed: Int64 = 35", "crossAmber: Int64 = 64")) assertTrue(number, number in timing)
    }

    /** The numbers iOS's own code has now, so that one changed there is changed here too. */
    @Test
    fun theNumbersAreIOSs() {
        val life = swift("Map3DStreetLife.swift")
        fun number(name: String) = checkNotNull(Regex("""static let $name(?:: \w+)? = ([\d_.]+)""").find(life)) { name }.groupValues[1].replace("_", "").toFloat()
        assertEquals(number("vehiclesFrom"), Map3DStreetLifeEngine.VEHICLES_FROM, 0f)
        assertEquals(number("mostBuses").roundToInt(), Map3DStreetDetail.MOST_BUSES)
        assertTrue("200 + distance * 0.8" in life)
        val cars = Regex("""0x([0-9A-F]{6})""").findAll(life.substringAfter("static let carPaints: [UInt32] = ").substringBefore("]")).map { it.groupValues[1] }.toList()
        assertEquals(cars, Map3DStreetLifeEngine.CAR_PAINTS.map { "%06X".format(Integer.reverseBytes(it) ushr 8) })
        assertEquals(Map3DStreetLifeEngine.MESHES, StreetVehicleMeshes.NAMES.toSet().size)
        val lorries = swift("Map3DStreetVehiclesWaveB1.swift")
        for (kind in SpecialKind.entries - Map3DStreetLifeEngine.REGIONAL_KINDS.toSet()) assertTrue(kind.meshKey, "\"${kind.meshKey}" in lorries || kind.meshKey.removeSuffix("-far") in lorries)
        assertTrue(abs(Map3DStreetLifeEngine.mainRoadSpeed(50f) - 11.11f) < 0.01f)
    }

    /** iOS's lane line is 0.1 m wide; Android's ground had 0.15. */
    @Test
    fun theLaneLineIsAsWideAsOnIOS() {
        val width = checkNotNull(Regex("""laneLineWidth(?:: \w+)? = ([\d.]+)""").find(swift("Map3DRoadMarkings.swift"))).groupValues[1].toDouble()
        assertEquals(0.10, width, 0.0)
        assertEquals(width, Map3DRealGroundEngine.LANE_LINE_WIDTH, 0.0)
        assertEquals(width, Map3DRoadMarkingsEngine.LANE_LINE_WIDTH, 1e-6)
    }
}
