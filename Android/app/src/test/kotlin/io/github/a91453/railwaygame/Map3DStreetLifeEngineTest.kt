package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Lane
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Path
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.SignalRoad
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Window
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * Decision 2335: the street traffic's rules beside iOS's. `street_life_ios.txt`
 * is what `Map3DStreetLife` itself gave (on 2026-12-28): `V` which vehicle has
 * each place in each region, `S` how far along it is at a time as it waits at
 * the signals, `F` whole frames.
 */
class Map3DStreetLifeEngineTest {
    private val ios = checkNotNull(javaClass.classLoader?.getResource("street_life_ios.txt")).readText().trim().lines().map { it.split(" ") }

    private fun swift(name: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    private val bent = Path(floatArrayOf(0f, 0f, 0f, 1_200f, 3f, 160f, 2_000f, 0f, 0f))

    private fun lane(
        taipei: Boolean = false, stops: List<Stop> = emptyList(), path: Path = bent, perHundred: Float = 4f, half: Float = 9f,
        seedX: Int = -341, buses: Boolean = true,
    ) = Lane(path, half, twoWay = true, speed = 11f, perHundred, scooters = true, seedX, seedZ = 7, buses, taipei, stops)

    private val stops = listOf(
        Stop(700f, 1f, SignalRoad.MAIN, 1), Stop(760f, -1f, SignalRoad.MAIN, 1), Stop(1_500f, 1f, SignalRoad.CROSS, 3), Stop(1_560f, -1f, SignalRoad.CROSS, 3),
    )

    private fun hex(colour: Int) = Integer.toHexString(colour)

    @Test
    fun theVehicleOfEveryPlaceIsIOSs_inEveryRegion() {
        val rows = ios.filter { it[0] == "V" }
        assertEquals(400, rows.size)
        assertEquals(StreetRegion.entries.toSet(), rows.map { StreetRegion.valueOf(it[1]) }.toSet())
        for (row in rows) {
            val lane = lane(taipei = row[2] == "true")
            val made = Map3DStreetLifeEngine.vehicle(row[4].toInt(), 70, lane, row[3].toFloat(), 25f, StreetRegion.valueOf(row[1]))
            val told = listOf(
                made.model.swiftName, hex(made.tint), made.beside?.swiftName ?: "-", if (made.beside == null) "-" else hex(made.besideTint),
                "%.5f".format(made.jitter), made.special?.meshKey ?: "-", if (made.special == null) "-" else hex(made.specialTint),
            )
            assertEquals(row.take(5).joinToString(" "), row.drop(5), told)
        }
        // Among them all kinds there are, but for a few rare ones.
        assertTrue(rows.map { it[5] }.toSet().size >= 15)
        assertTrue(rows.count { it[10] != "-" } >= 5)
    }

    @Test
    fun theWaitsAtTheSignalsAreIOSs() {
        val rows = ios.filter { it[0] == "S" }
        assertTrue(rows.size > 300)
        val streets = Map3DTrafficDensity.entries.associateWith { Streets(listOf(lane(taipei = true, stops = stops)), StreetRegion.TAIWAN, it) }
        for (row in rows) {
            val density = parseTrafficDensity(row[1])
            val schedule = checkNotNull(streets.getValue(density).schedule(0, row[2].toFloat()))
            assertEquals(row[3].toInt(), schedule.count)
            assertEquals(row[4].toDouble(), schedule.way.lap, 0.0)
            val at = schedule.position(row[5].toInt(), row[6].toDouble())
            if (row[7] == "-") assertTrue(row.joinToString(" "), at.isNaN()) else assertEquals(row.joinToString(" "), row[7].toDouble(), at, 0.01)
        }
    }

    @Test
    fun aWholeFrameIsIOSs_byTheClockAndByTheSignals() {
        for (signals in listOf(null, 5_000.5)) {
            for (density in Map3DTrafficDensity.entries) {
                val rows = ios.filter { it[0] == "F" && it[1] == "${signals != null}" && it[2] == trafficDensityToStorageKey(density) }
                val frame = Map3DStreetLifeEngine.Frame()
                Streets(listOf(lane(taipei = true, stops = stops)), StreetRegion.TAIWAN, density)
                    .frame(900f, 100f, 300f, 77.25, Map3DStreetLimits(0, 100_000, 30), signals, frame)
                assertEquals("$signals $density", rows.size, frame.count)
                assertEquals(density == Map3DTrafficDensity.NONE, rows.isEmpty())
                for (row in rows) {
                    val (x, y, z) = row.subList(4, 7).map { it.toFloat() }
                    val at = (0 until frame.count).minBy { hypot(frame.places[it * 5] - x, frame.places[it * 5 + 2] - z) }
                    val told = row.joinToString(" ")
                    assertEquals(told, x, frame.places[at * 5], 0.05f)
                    assertEquals(told, y, frame.places[at * 5 + 1], 0.01f)
                    assertEquals(told, z, frame.places[at * 5 + 2], 0.05f)
                    // iOS's matrix holds the way it faces times its size.
                    assertEquals(told, row[7].toFloat(), frame.places[at * 5 + 3] * frame.size[at], 0.01f)
                    assertEquals(told, row[8].toFloat(), frame.places[at * 5 + 4] * frame.size[at], 0.01f)
                    val mesh = StreetVehicleMeshes.NAMES[frame.mesh[at]]
                    assertEquals(told, row[3], mesh)
                    val red = Integer.reverseBytes(frame.tint[at]) ushr 8
                    if (mesh !in listOf("lowFloorBus", "coachBus", "midiBus")) assertEquals(told, row[9], "%06x".format(red))
                }
            }
        }
    }

    @Test
    fun theFourDensities() {
        val straight = Path(floatArrayOf(0f, 0f, 0f, 2_000f, 0f, 0f))
        fun count(density: Map3DTrafficDensity) =
            Streets(listOf(lane(path = straight, perHundred = 2f)), StreetRegion.JAPAN, density).vehicleCount
        // 40 each way, two ways.
        assertEquals(listOf(0, 32, 80, 120), Map3DTrafficDensity.entries.map(::count))
        assertEquals(listOf(0f, 0.4f, 1f, 1.5f), Map3DTrafficDensity.entries.map { count(it) / 80f })
    }

    @Test
    fun aFrameKeepsWithinTheBudget_theNearestFirst() {
        val roads = (0 until 6).map { lane(path = Path(floatArrayOf(-3_000f, 0f, it * 60f, 3_000f, 0f, it * 60f)), seedX = it * 977) }
        val streets = Streets(roads, StreetRegion.TAIWAN, Map3DTrafficDensity.BUSY)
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

    /** What share of 24,000 places each region gives: as `docs/decisions/2313.md` has them for iOS. */
    @Test
    fun theVehiclesOfEachRegion() {
        fun shares(region: StreetRegion, taipei: Boolean = false): Map<StreetModel, Float> {
            val count = HashMap<StreetModel, Int>()
            var all = 0
            for (road in 0 until 60) {
                val lane = lane(taipei = taipei, seedX = road * 1_009, buses = false)
                for (index in 0 until 400) {
                    val made = Map3DStreetLifeEngine.vehicle(index, 400, lane, 1f, 25f, region)
                    for (model in listOfNotNull(made.model, made.beside)) {
                        count.merge(model, 1, Int::plus)
                        all += 1
                    }
                }
            }
            return count.mapValues { it.value / all.toFloat() }
        }
        fun Map<StreetModel, Float>.of(vararg models: StreetModel) = models.sumOf { (this[it] ?: 0f).toDouble() }.toFloat()
        val scooters = StreetModel.entries.filter { it.isScooter }.toTypedArray()

        val taipei = shares(StreetRegion.TAIWAN, taipei = true)
        assertEquals(0.46f, taipei.of(*scooters), 0.015f)
        assertEquals(0.54f / 8, taipei.of(StreetModel.YELLOW_TAXI), 0.01f)
        val taiwan = shares(StreetRegion.TAIWAN)
        assertEquals(0.57f, taiwan.of(*scooters), 0.015f)
        assertEquals(0.02f, taiwan.of(StreetModel.YELLOW_TAXI), 0.006f)
        val hongKong = shares(StreetRegion.HONG_KONG)
        assertEquals(0.17f, hongKong.of(StreetModel.TAXI), 0.01f)
        assertEquals(0.02f, hongKong.of(StreetModel.MINIBUS), 0.006f)
        assertEquals(0.03f, hongKong.of(*scooters), 0.006f)
        val japan = shares(StreetRegion.JAPAN)
        assertEquals(0.97f * 0.30f, japan.of(StreetModel.KEI_WAGON, StreetModel.KEI_TRUCK), 0.015f)
        assertEquals(0.04f, japan.of(StreetModel.YELLOW_TAXI), 0.008f)
        val finland = shares(StreetRegion.FINLAND)
        assertEquals("no one rides in the cold", 0f, finland.of(*scooters), 0f)
        assertEquals(0.50f, finland.of(StreetModel.SUV), 0.015f)
        assertEquals("only Hong Kong's", 0f, listOf(taipei, taiwan, japan, finland).maxOf { it.of(StreetModel.TAXI, StreetModel.MINIBUS) }, 0f)
        assertEquals("only Japan's", 0f, listOf(taipei, taiwan, hongKong, finland).maxOf { it.of(StreetModel.KEI_WAGON, StreetModel.KEI_TRUCK) }, 0f)
    }

    @Test
    fun trafficKeepsToItsRegionsSide_andNeverGoesBack() {
        val straight = Path(floatArrayOf(0f, 0f, 0f, 2_000f, 0f, 0f))
        for (region in StreetRegion.entries) {
            val streets = Streets(listOf(lane(path = straight)), region, Map3DTrafficDensity.NORMAL)
            val frame = Map3DStreetLifeEngine.Frame()
            streets.frame(1_000f, 0f, 300f, 3.0, Map3DStreetLimits(0, 1_000, 30), null, frame)
            assertTrue(frame.count > 20)
            for (at in 0 until frame.count) {
                // Heading east (x up), the right is south (z up); Hong Kong and Japan keep left.
                val right = frame.places[at * 5 + 3] * frame.places[at * 5 + 2] > 0
                assertEquals("$region", region != StreetRegion.HONG_KONG && region != StreetRegion.JAPAN, right)
            }
        }
        val schedule = checkNotNull(Streets(listOf(lane(stops = stops)), StreetRegion.TAIWAN, Map3DTrafficDensity.NORMAL).schedule(0, 1f))
        var stood = 0
        for (slot in 0 until schedule.count) {
            var last = Double.NaN
            for (tick in 0 until 700) {
                val at = schedule.position(slot, tick * 0.5)
                if (!at.isNaN() && !last.isNaN() && at >= 0 && at > 1) assertTrue("$slot $tick $last $at", at >= last - 1e-6 || at < 6)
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
        for (kind in SpecialKind.entries) assertTrue(kind.meshKey, "\"${kind.meshKey}" in lorries || kind.meshKey.removeSuffix("-far") in lorries)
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
