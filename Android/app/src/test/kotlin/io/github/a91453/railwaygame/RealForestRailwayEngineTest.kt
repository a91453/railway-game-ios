package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealForestRailwayEngine.MAIN_LINE
import io.github.a91453.railwaygame.RealForestRailwayEngine.SHENMU_LINE
import io.github.a91453.railwaygame.RealForestRailwayEngine.ZHAOPING_LINE
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealStationService
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest

/** Decision 2463: the Alishan Forest Railway's real trains, from the app's own files, as `RealForestRailwayTests` has them. */
class RealForestRailwayEngineTest {
    private companion object {
        val repository: File = generateSequence(File("").absoluteFile) { it.parentFile }.first { it.resolve("Sources/GamePresentation").isDirectory }
        fun file(name: String): ByteArray = repository.resolve("RailwayGameApp/Resources/RealRailways/$name").readBytes()

        val operations = RailwayOperations(
            systems = mapOf("afr" to RealOperationFiles.system("afr", file("afr.json"))),
            schedules = mapOf("afr" to RealOperationFiles.schedule(file("afr-schedule.json"))),
        )
        val lines: List<RealTrainTraffic.Line> = operations.runningLines("afr").mapNotNull { RealTrainTraffic.buildLine(it, "afr", operations) }
        val day = RealServiceDay(weekday = 3, isHoliday = false)
        val dayBefore = RealServiceDay(weekday = 2, isHoliday = false)

        /** `rail_tracks.json`: every track, and which are the forest railway's. */
        val ways = LinkedHashMap<String, Int>()
        val tracks: List<Map3DRealTrainsEngine.RailTrackEntry> = RealRailwayJson.read(file("rail_tracks.json")) {
            var systems = emptyList<String>()
            val found = ArrayList<Map3DRealTrainsEngine.RailTrackEntry>()
            members { member ->
                when (member) {
                    "systems" -> systems = list(::text)
                    "ways" -> each {
                        var way = ""
                        var system = 0
                        var kind = ""
                        var raw = emptyList<Int>()
                        var isService = false
                        members {
                            when (it) {
                                "way" -> way = text()
                                "system" -> system = int()
                                "kind" -> kind = text()
                                "points" -> raw = list(::int)
                                "v" -> isService = int() == 1
                                else -> skip()
                            }
                        }
                        val points = ArrayList<Coordinate>()
                        val heights = ArrayList<Double>()
                        val at = IntArray(3)
                        for (index in raw.indices step 3) {
                            for (axis in 0..2) at[axis] += raw[index + axis]
                            points += Coordinate(at[1] / 1e6, at[0] / 1e6)
                            heights += at[2] / 10.0
                        }
                        ways[way] = found.size
                        found += Map3DRealTrainsEngine.RailTrackEntry(
                            systems[system],
                            when (kind) {
                                "t" -> Map3DRealTrainsEngine.RailTrackKind.TUNNEL
                                "b" -> Map3DRealTrainsEngine.RailTrackKind.BRIDGE
                                else -> Map3DRealTrainsEngine.RailTrackKind.SURFACE
                            },
                            points, heights, isService,
                        )
                    }
                    else -> skip()
                }
            }
            found
        }

        /** The forest railway's plans of `rail_dispatch.json`, each by its own number. */
        val dispatch: Map3DRealTrainsEngine.Dispatch = RealRailwayJson.read(file("rail_dispatch.json")) {
            var systems = emptyList<String>()
            var stations = emptyList<String>()
            var allPaths = emptyList<List<Map3DRealTrainsEngine.DispatchRun>>()
            val plans = HashMap<String, Pair<List<Int>, List<Int>>>()
            members { member ->
                when (member) {
                    "systems" -> systems = list(::text)
                    "stations" -> stations = list(::text)
                    "paths" -> allPaths = list {
                        val runs = ArrayList<Map3DRealTrainsEngine.DispatchRun>()
                        val numbers = ArrayList<Int>()
                        each { numbers += if (isText()) ways.getValue(text()) else int() }
                        for (index in numbers.indices step 3) runs += Map3DRealTrainsEngine.DispatchRun(numbers[index], numbers[index + 1], numbers[index + 2])
                        runs
                    }
                    "plans" -> each {
                        var system = 0
                        var number = ""
                        var stops = emptyList<Int>()
                        var legs = emptyList<Int>()
                        members {
                            when (it) {
                                "s" -> system = int()
                                "n" -> number = text()
                                "t" -> stops = list(::int)
                                "p" -> legs = list(::int)
                                else -> skip()
                            }
                        }
                        if (systems[system] == "afr_sched") plans[number] = stops to legs
                    }
                    else -> skip()
                }
            }
            object : Map3DRealTrainsEngine.Dispatch {
                override val paths = allPaths
                override fun legs(system: String, number: String, stops: List<Pair<String, Boolean>>, first: Int, last: Int): List<Map3DRealTrainsEngine.DispatchLeg>? {
                    val (at, path) = plans[number] ?: return null
                    if (at.map { stations[it] } != stops.map { Map3DRealTrainsEngine.dispatchStationKey(it.first) }) return null
                    return path.indices.map { Map3DRealTrainsEngine.DispatchLeg(stations[at[it]], stations[at[it + 1]], path[it]) }
                }
            }
        }
    }

    private fun line(id: String) = lines.first { it.line.id == id }
    private fun runs(line: RealTrainTraffic.Line): RealTrainTraffic.Runs = (line.schedule as RealTrainTraffic.Schedule.Daily).runs
    private fun km(name: String, line: RealTrainTraffic.Line) = line.stationKm[line.line.stations.indexOfFirst { it.name == name }]
    private fun metres(a: Coordinate, b: Coordinate) = RealLineShape.haversineKm(a, b) * 1_000

    @Test
    fun swiftSourcesMatchPortedLocks() {
        for ((name, expected) in listOf(
            "RealForestRailway.swift" to "b01992cdea49e49664e3b535e6b392cfd363def5ec1c981be9721516806f02d1",
            "Map3DPushPull.swift" to "0084b4f41830ce8f18faf58cdb31add94555dfa53b966d18b2e27e68aede3691",
            "RealLineZigzag.swift" to "fefdd6da22c9decf1956df72b8e20dfdcd1fa10dde8c314fb64fd33be27d7c89",
        )) {
            val source = repository.resolve("Sources/GamePresentation/$name").readText()
            val bare = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            val sha = MessageDigest.getInstance("SHA-256").digest(bare.encodeToByteArray()).joinToString("") { "%02x".format(it) }
            assertEquals("$name changed: update Kotlin port first, then refresh lock", expected, sha)
        }
    }

    /** `RealForestRailwayTests.testTheSameAsAndroid`: the same lines, places and runs, to a millimetre. */
    @Test
    fun theSameAsIos() {
        fun micro(value: Double) = Math.round(value * 1_000_000).toString()
        val text = StringBuilder()
        for (line in lines) {
            text.append("L|${line.line.id}|${line.line.name}|${micro(line.shape.lengthKm)}|${line.shape.points.size}\n")
            for ((station, km) in line.line.stations.zip(line.stationKm)) text.append("S|${station.name}|${micro(km)}\n")
            text.append("T|" + line.line.turnsBackAt.joinToString(",", transform = ::micro) + "\n")
            var step = 0
            while (step * 0.25 <= line.shape.lengthKm) {
                val at = line.shape.coordinate(step * 0.25)
                text.append("P|${micro(at.latitude)}|${micro(at.longitude)}\n")
                step += 1
            }
            val runs = runs(line)
            for ((index, run) in runs.runs.withIndex()) {
                text.append("R|${runs.key(index)}|${run.yieldsAtEnd}|" + run.stops.joinToString(";") { "${micro(it.km)},${it.arrival},${it.departure}" } + "\n")
            }
        }
        var hash = 0xcbf29ce484222325uL
        for (byte in text.toString().encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        assertEquals("8cba6185f34e4eac", hash.toString(16))
    }

    @Test
    fun eachTrainRunsOnItsOwnLine() {
        assertEquals(50, operations.schedule("afr")!!.trains.size)
        assertEquals(setOf("1", "2", "5", "8"), runs(line(MAIN_LINE)).keys!!.toSet())
        assertEquals((31..54).map(Int::toString).toSet(), runs(line(ZHAOPING_LINE)).keys!!.toSet())
        assertEquals((100..121).map(Int::toString).toSet(), runs(line(SHENMU_LINE)).keys!!.toSet())
        for (line in lines) {
            val formation = Map3DRealTrainsEngine.formation("afr", line.line)
            for (number in runs(line).keys!!) {
                val drawn = Map3DRealTrainsEngine.formation(formation, "afr", number, null, emptySet())
                assertEquals(if (line.line.id == MAIN_LINE && number.toInt() % 2 == 1) "alishanEvi" else "ALISHAN", drawn.key)
            }
        }
    }

    @Test
    fun noTrainJumps() {
        for (line in lines) {
            for ((index, run) in runs(line).runs.withIndex()) {
                var last: Coordinate? = null
                for (second in run.start..run.end) {
                    val place = run.place(second.toDouble())
                    if (place == null) {
                        assertTrue(run.yieldsAtEnd && second == run.end)
                        continue
                    }
                    val at = line.shape.coordinate(place.km)
                    last?.let { assertTrue("${runs(line).key(index)} $second", metres(it, at) < 12.5) }
                    last = at
                }
            }
        }
    }

    @Test
    fun theLocomotiveStaysAtItsEnd() {
        val main = line(MAIN_LINE)
        val turns = main.line.turnsBackAt
        for ((km, pushed) in listOf(
            10.0 to true, turns[0] - 0.1 to true, turns[0] + 0.1 to false, turns[1] - 0.1 to false,
            turns[1] + 0.1 to true, turns[2] - 0.1 to true, turns[2] + 0.1 to false,
        )) {
            assertEquals("up $km", pushed, Map3DRealTrainsEngine.isPushed(main, km, 1.0))
            assertEquals("down $km", !pushed, Map3DRealTrainsEngine.isPushed(main, km, -1.0))
        }
        assertFalse(Map3DRealTrainsEngine.isPushed(line(SHENMU_LINE), 0.5, 1.0))
        assertTrue(Map3DRealTrainsEngine.isPushed(line(ZHAOPING_LINE), 0.5, 1.0))
        assertFalse(Map3DRealTrainsEngine.isPushed(main.copy(system = "thsr"), 10.0, 1.0))
        val turned = Map3DRealTrainsEngine.lastFirst(listOf(Map3DRealTrainsEngine.LaidCar(0.0, 0.010, 4), Map3DRealTrainsEngine.LaidCar(0.0105, 0.013, 5)))
        assertEquals(listOf(5, 4), turned.map { it.model })
        assertEquals(0.0, turned[0].start, 1e-12)
        assertEquals(0.0235, turned[1].start + turned[1].length, 1e-12)
        assertTrue(Map3DRealTrainsEngine.lastFirst(emptyList()).isEmpty())
    }

    @Test
    fun theStationCardsNextTrains() {
        fun next(station: String, hour: Int) = operations.service(station, "afr_sched", hour * 3_600, day, dayBefore)
            .filterIsInstance<RealStationService.Next>().flatMap { it.trains }
        val chiayi = next("嘉義", 6)
        assertEquals(mapOf("十字路" to 32_400, "阿里山" to 36_000), chiayi.associate { it.destination to it.second })
        assertEquals(setOf("阿里山林鐵本線"), chiayi.map { it.lineName }.toSet())
        assertEquals(setOf(MAIN_LINE, ZHAOPING_LINE, SHENMU_LINE), next("阿里山", 9).map { it.line }.toSet())
        assertEquals(setOf(SHENMU_LINE), next("神木", 9).map { it.line }.toSet())
        assertTrue(next("第一分道", 9).isEmpty())
        assertTrue(next("祝山", 9).isEmpty())
    }

    @Test
    fun boughtItsTrainsAreThePlayers() {
        fun left(bought: Set<String>) = RealTrainTraffic.create(operations, bought) { true }.lines.map { it.line.id }.toSet()
        assertEquals(setOf(MAIN_LINE, SHENMU_LINE, ZHAOPING_LINE), left(emptySet()))
        assertEquals(setOf(ZHAOPING_LINE), left(setOf("afr:AFR_ALISHAN")))
        assertEquals(setOf("trtc:BR"), RealForestRailwayEngine.realLines(setOf("trtc:BR")))
    }

    @Test
    fun lessThanTheWholeFile() {
        assertTrue(RealForestRailwayEngine.runningLines(emptyList()).isEmpty())
        val bare = operations.lines("afr").filter { !it.id.startsWith("AFR_YARD") }
        assertEquals(bare, RealForestRailwayEngine.runningLines(bare))
        assertTrue(RailwayOperations(systems = emptyMap()).runningLines("afr").isEmpty())
        assertNull(RealForestRailwayEngine.runs(emptyList(), emptyList(), line(MAIN_LINE).line, emptyList(), 0.0))
        assertNull(RealForestRailwayEngine.Course.of(emptyList(), tracks, true))
        assertNull(Map3DRealTrainsEngine.Laid().pointOnTrack(0f, emptyList()))
        assertThrows(RealRailwayFileException::class.java) { RealOperationFiles.schedule("{\"trains\":[]}".encodeToByteArray()) }
        assertThrows(RealRailwayFileException::class.java) { RealOperationFiles.system("afr", "{\"system\":\"AFR\"}".encodeToByteArray()) }
        val odd = RealOperationFiles.system("x", """{"lines":[{"id":"A","name":"A","color":null,"segs":[{"run":5},{}],"shape":[[1,2],[3]],"stations":[]}]}""".encodeToByteArray())
        assertEquals("X", odd.name)
        assertEquals(listOf(5, null), odd.lines[0].segmentRunSec)
        assertTrue("a point that is no place drops the shape", odd.lines[0].shape.isEmpty())
    }

    /** Round each turnback and each end, trains 5 and 8 whole on their assigned track, second by second. */
    @Test
    fun theTrainsOnThe3dMap() {
        val main = line(MAIN_LINE)
        for (name in listOf("嘉義", "第二分道", "二萬平", "神木", "阿里山")) {
            val station = main.line.stations.first { it.name == name }
            val real = realTrains(main, station.latitude, station.longitude)
            val stationKm = km(name, main)
            val cars = List(6) { Map3DRealTrainsEngine.LaidCar(it * 0.0126, 0.0124, null) }
            val runs = runs(main)
            for (number in listOf("5", "8")) {
                val run = runs.runs[runs.keys!!.indexOf(number)]
                val legs = real.legs[0].getValue(number)
                var last: List<Map3DFollowEngine.Point>? = null
                var seen = 0
                for (second in run.start..run.end) {
                    val place = run.place(second.toDouble())
                    if (place == null || Math.abs(place.km - stationKm) >= 0.3) {
                        last = null
                        continue
                    }
                    val way = if (place.towardKm >= place.km) 1.0 else -1.0
                    val front = place.km + way * 0.0378
                    val points = cars.map { car ->
                        val at = real.railPoint(0, front - way * (car.start + car.length / 2), way, null, legs)
                        assertNotNull("$name $number $second", at)
                        at!!
                    }
                    val order = if (Map3DRealTrainsEngine.isPushed(main, place.km, way)) points.reversed() else points
                    for ((a, b) in order.zipWithNext()) assertTrue("$name $number $second in one piece", (a - b).length < 13.5f)
                    val turns = main.line.turnsBackAt.any { Math.abs(it - place.km) < 0.1 }
                    last?.zip(order)?.forEach { (a, b) -> assertTrue("$name $number $second jumps ${(a - b).length}", (a - b).length < if (turns) 11f else 7.5f) }
                    last = order
                    seen += 1
                }
                assertTrue("$name $number", seen > 60)
            }
        }
    }

    /** The line's real trains within 1.5 km of a place, as the 3D map builds them there. */
    private fun realTrains(line: RealTrainTraffic.Line, latitude: Double, longitude: Double): Map3DRealTrainsEngine.RealTrains {
        val anchor = GeoAnchor.create(Math.round(latitude * 1e7), Math.round(longitude * 1e7))!!
        val frame = RealTrainMotionEngine.WorldFrame.of(anchor, CatalogWorldBounds(262_144L, 262_144L))
        val at = frame.worldPosition(latitude, longitude)
        val reach = 1_500.0 * WorldCoordinate.UNITS_PER_METRE
        val builder = Map3DRealTrainsEngine.Builder(at.x, at.y, RealTrainMotionEngine.WorldRegion(at.x - reach, at.y - reach, at.x + reach, at.y + reach))
        return builder.buildRealTrains(RealTrainTraffic(listOf(line)), tracks, dispatch, operations, frame = frame)
    }
}
