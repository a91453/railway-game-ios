package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStationLevelsEngine.Entry
import io.github.a91453.railwaygame.Map3DStationLevelsEngine.Line
import io.github.a91453.railwaygame.Map3DStationLevelsEngine.Node
import io.github.a91453.railwaygame.Map3DStationLevelsEngine.Place
import io.github.a91453.railwaygame.Map3DStationLevelsEngine.Site
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2424: the port of `Map3DStationLevels.swift`, held to the compiled Swift's digests. */
class Map3DStationLevelsEngineTest {
    private fun swift(name: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    /** Change the Swift, then this port, then the digests in both tests, then this. */
    @Test
    fun theSwiftIsTheOnePorted() {
        val digest = MessageDigest.getInstance("SHA-256").digest(swift("Map3DStationLevels.swift").toByteArray())
        assertEquals("16486b71c233a13b5fa3ce2cf7f6e3fccd7bc4c63833fefdb6cec9136a30bd1c", digest.joinToString("") { "%02x".format(it) })
    }

    @Test
    fun constantsMatchSwift() {
        val source = swift("Map3DStationLevels.swift")
        for ((name, value) in listOf(
            "margin" to Map3DStationLevelsEngine.MARGIN,
            "ramp" to Map3DStationLevelsEngine.RAMP,
            "highSpeedRamp" to Map3DStationLevelsEngine.HIGH_SPEED_RAMP,
            "shortestRamp" to Map3DStationLevelsEngine.SHORTEST_RAMP,
            "clearance" to Map3DStationLevelsEngine.CLEARANCE,
            "leastClearance" to Map3DStationLevelsEngine.LEAST_CLEARANCE,
            "storey" to Map3DStationLevelsEngine.STOREY,
            "spacing" to Map3DStationLevelsEngine.SPACING,
            "railsShare" to Map3DStationLevelsEngine.RAILS_SHARE,
            "storeysApart" to Map3DStationLevelsEngine.STOREYS_APART,
        )) {
            assertTrue(name, source.contains("static let $name = $value\n"))
        }
    }

    /** `Map3DStationLevelsTests.testTheDigestsAndroidIsHeldTo`. */
    @Test
    fun digestsMatchCompiledSwift() {
        assertEquals(DIGESTS, DIGESTS.indices.map { digest(it + 1L) })
    }

    /** 215 m on a 1.2% slope: level through it, its own height beyond the way back. */
    @Test
    fun aStationOnASlopeIsLevel() {
        val points = (-4..4).map { Place(it * 250.0, 0.0) }
        val line = Line("own", false, points, points.map { 8.0 }, points.map { Node(it.y, it.x) })
        val site = Site("station", 0.0, 0.0, 0.0, 0.0, 107.5, 12.0, 8.85, 0.0, -1_000.0, null)
        val levels = Map3DStationLevelsEngine(listOf(site), listOf(Entry(0, line))) { x, _ -> 0.012 * x }
        fun rail(x: Double) = 0.012 * x + levels.raised(8.0, 0, x + 1_000, 0.012 * x)
        val level = levels.levels.single()
        var x = -999.0
        while (x < 999) {
            if (Math.abs(x) <= 107.5 + Map3DStationLevelsEngine.MARGIN - Map3DStationLevelsEngine.SPACING) assertEquals(level.height, rail(x), 1e-9)
            if (Math.abs(x) > 107.5 + Map3DStationLevelsEngine.MARGIN + Map3DStationLevelsEngine.RAMP + 1) assertEquals(0.012 * x + 8, rail(x), 0.0)
            assertTrue(Math.abs(rail(x + 1) - rail(x)) < 0.021)
            x += 1
        }
        assertFalse(levels.holds(1))
        assertTrue(Map3DStationLevelsEngine(emptyList(), listOf(Entry(0, line))) { _, _ -> 0.0 }.levels.isEmpty())
        assertTrue(Map3DStationLevelsEngine(listOf(site), emptyList()) { _, _ -> 0.0 }.levels.isEmpty())
    }

    /** The model's north is up the map, whose y runs south; a station on the ground is none of the rule's. */
    @Test
    fun aStationsMiddleIsNorthOfItsOrigin() {
        val frame = RealTrainMotionEngine.WorldFrame(GeoAnchor.create(240_000_000, 1_200_000_000)!!, 0.0, 0.0)
        val station = Map3DStationLevelsEngine.Station("station", 24.0, 120.0, 30f, 200f, middleEast = 3f, middleNorth = 10f, railHeight = 8.85f)
        val site = station.site(frame)
        assertNotNull(site)
        assertEquals(site!!.x + 3, site.middleX, 0.0)
        assertEquals(site.y - 10, site.middleY, 0.0)
        assertNull(station.copy(railHeight = 4f).site(frame))
    }

    /** The laid track itself, on ground that climbs 1.2%: level through the station, untouched without one. */
    @Test
    fun theLaidTrackIsLevelThroughAStation() {
        val frame = slopeFrame()
        val builder = slopeBuilder()
        val track = Map3DRealTrainsEngine.RailTrackEntry(
            "tra_sched", Map3DRealTrainsEngine.RailTrackKind.BRIDGE,
            listOf(RealTrainMotionEngine.Coordinate(24.0, 119.985), RealTrainMotionEngine.Coordinate(24.0, 120.015)), listOf(8.0, 8.0),
        )
        val station = Map3DStationLevelsEngine.Station("station", 24.0, 120.0, 215f, 24f, railHeight = 8.85f)
        fun spread(stations: List<Map3DStationLevelsEngine.Station>): Float {
            val laid = builder.realTracks(listOf(track), setOf("tra_sched"), frame, Map3DRealTrainsEngine.PlayerTrack.of(emptyList()), stationLandmarks = stations)
            val ends = laid.segments.getValue("tra_sched").values.flatten().flatMap { listOf(it.a, it.b) }.filter { Math.abs(it.x) <= 107.5f }
            assertTrue(ends.size > 20)
            return ends.maxOf { it.y } - ends.minOf { it.y }
        }
        assertEquals(2.5f, spread(emptyList()), 0.15f)
        assertEquals(0f, spread(listOf(station)), 0.001f)
        assertEquals("rails under half its own are not its", 2.5f, spread(listOf(station.copy(railHeight = 30f))), 0.15f)
    }

    /**
     * The trains nobody has bought run on that track (`Map3DRealTrains.init`): every place a train is put at along
     * the platforms is as level, and at the height over the ground the track has by the station's middle.
     */
    @Test
    fun theTrainsRunLevelThroughAStation() {
        val shape = List(16) { RealTrainMotionEngine.Coordinate(24.0, 119.985 + it * 0.002) }
        val laidShape = RealTrainMotionEngine.RealLineShape.of(shape)!!
        val run = RealTrainMotionEngine.RealTrainRun.of(
            listOf(RealTrainMotionEngine.RealTrainRun.Stop(0.0, 3600, 3600), RealTrainMotionEngine.RealTrainRun.Stop(laidShape.lengthKm, 4200, 4200)),
        )!!
        val line = RealTrainMotionEngine.OperationLine(
            id = "BL", name = "BL", peakHeadwaySec = 300, offpeakHeadwaySec = 300,
            stations = listOf(RealTrainMotionEngine.OperationStation("A", 24.0, 119.985), RealTrainMotionEngine.OperationStation("B", 24.0, 120.015)),
            segmentRunSec = listOf(600), shape = shape,
        )
        val traffic = RealTrainMotionEngine.RealTrainTraffic(
            listOf(
                RealTrainMotionEngine.RealTrainTraffic.Line(
                    system = "trtc", line = line, color = RealTrainMotionEngine.RGB(0, 0x70, 0xBD), shape = laidShape,
                    stationKm = listOf(0.0, laidShape.lengthKm), ringKm = null,
                    schedule = RealTrainMotionEngine.RealTrainTraffic.Schedule.Daily(
                        RealTrainMotionEngine.RealTrainTraffic.Runs.numbered(listOf(run), listOf("201")),
                    ),
                ),
            ),
        )
        val track = Map3DRealTrainsEngine.RailTrackEntry("mrt", Map3DRealTrainsEngine.RailTrackKind.BRIDGE, shape, List(shape.size) { 8.0 })
        val station = Map3DStationLevelsEngine.Station("station", 24.0, 120.0, 215f, 24f, railHeight = 8.85f)
        fun heights(stations: List<Map3DStationLevelsEngine.Station>): List<Float> {
            val trains = slopeBuilder().buildRealTrains(traffic, listOf(track), frame = slopeFrame(), stationLandmarks = stations)
            val places = trains.tracks.single().flatMap { it.lanes.zip(it.shown) }.flatMap { (lane, shown) -> lane.zip(shown) }
                .filter { (at, isShown) -> isShown && Math.abs(at.x) <= 107.5f }.map { (at, _) -> at.y }
            assertTrue(places.size > 20)
            return places
        }
        val sloping = heights(emptyList())
        assertEquals(2.5f, sloping.max() - sloping.min(), 0.25f)
        val level = heights(listOf(station))
        assertEquals(0f, level.max() - level.min(), 0.001f)
        assertEquals(8f + Map3DRealTrainsEngine.RAIL_LIFT, level.first(), 0.05f)
    }

    private fun slopeFrame() = RealTrainMotionEngine.WorldFrame(GeoAnchor.create(240_000_000, 1_200_000_000)!!, 0.0, 0.0)

    /** Ground that climbs 1.2% eastwards, round the station's middle. */
    private fun slopeBuilder(): Map3DRealTrainsEngine.Builder {
        val metre = Map3DRealTrainsEngine.METRE
        val reach = 1_500 * metre
        return Map3DRealTrainsEngine.Builder(
            0.0, 0.0, RealTrainMotionEngine.WorldRegion(-reach, -reach, reach, reach),
            object : Map3DRealTrainsEngine.RealTrackHooks {
                override fun ground(x: Double, y: Double): Float = (0.012 * x / metre).toFloat()
                override fun drawnGround(x: Float, z: Float): Float = 0.012f * x
            },
        )
    }

    private fun digest(seed: Long): String {
        var state = seed * -0x61c8864680b583ebL
        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005L + 1_442_695_040_888_963_407L
            return ((state ushr 33) % bound).toInt()
        }
        var hash = -0x340d631b7bdddcdbL
        fun add(value: Double) {
            var bits = value.toRawBits()
            repeat(8) {
                hash = (hash xor (bits and 0xFF)) * 0x100000001B3L
                bits = bits ushr 8
            }
        }
        val slopeX = (next(61) - 30) / 1_000.0
        val slopeY = (next(61) - 30) / 1_000.0
        val wave = next(5).toDouble()
        val ground: (Double, Double) -> Double = { x, y ->
            val along = x / 400 - Math.floor(x / 400)
            60 + slopeX * x + slopeY * y + wave * along * (1 - along)
        }
        val sites = (0 until 1 + next(3)).map { index ->
            val x = (next(1_600) - 800).toDouble()
            val y = (next(60) - 30).toDouble()
            Site(
                id = "$index", x = x, y = y, middleX = x + (next(21) - 10), middleY = y + (next(21) - 10), halfX = (40 + next(140)).toDouble(),
                halfY = (10 + next(40)).toDouble(), rail = (5 + next(14)).toDouble(), sink = next(4).toDouble(), base = 0.0,
                ceiling = if (next(3) == 0) (9 + next(12)).toDouble() else null,
            )
        }
        val systems = listOf("one", "two", HighSpeedStationHeights.system)
        val lines = (0 until 1 + next(5)).map { number ->
            var at = Place((next(400) - 1_200).toDouble(), (next(80) - 40).toDouble())
            val points = arrayListOf(at)
            var height = next(18).toDouble()
            val heights = arrayListOf(height)
            val nodes = arrayListOf(Node(0.0, next(4).toDouble()))
            repeat(3 + next(12)) {
                at = Place(at.x + (60 + next(200)), at.y + (next(41) - 20))
                height = maxOf(0.0, height + (next(5) - 2) / 2.0)
                points.add(at)
                heights.add(height)
                nodes.add(Node(1.0, next(30).toDouble()))
            }
            Entry(number, Line(systems[next(5) % 3], next(6) == 0, points, heights, nodes))
        }
        val levels = Map3DStationLevelsEngine(sites, lines, ground)
        add(levels.levels.size.toDouble())
        for (level in levels.levels) {
            add(level.height)
            add(level.over)
            add(level.ramp)
            add(level.holds.size.toDouble())
        }
        for ((number, line) in lines) {
            if (line.isTunnel) continue
            for (step in 0 until 40) {
                val along = line.along.last() * step / 39
                add(levels.raised((step % 12).toDouble(), number, along, ground(along - 1_000, line.points[0].y)))
            }
        }
        return "%016x".format(hash)
    }

    private companion object {
        val DIGESTS: List<String> = listOf(
            "f7c8ba91f94a3b8a", "054843836916903f", "872c49038821a541", "3456face904a66a5",
            "a6ce136c49bd0ca2", "dd59b92b2a78f7ce", "a4b7558f02959b45", "56d8cd18f364a265",
            "56d8cd18f364a265", "987551da56bbeac1", "8eaf7f6b0aaec59d", "379a725566af5546",
            "4c9eebc86f26faec", "5839faa3048c5a3b", "958815568319debf", "630fb2cf0eedb600",
            "6099a28d01aff6eb", "b08c59d239463dca", "c78c575940941e05", "56d8cd18f364a265",
            "f4b351529f4a4306", "3a56f5b897830608", "ac12420c0e1bc4cc", "56d8cd18f364a265",
        )
    }
}
