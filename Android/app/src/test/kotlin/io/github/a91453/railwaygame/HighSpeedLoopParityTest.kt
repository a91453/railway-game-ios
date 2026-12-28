package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2354: [RunSpacingEngine]'s rules for a high-speed line against
 * GameCore's own answers (`high_speed_loops_ios.txt`): a calling train keeps to
 * the loop left of the through track and goes back to one that comes free, and
 * a train goes first and is passed in its loop at its next call. The same
 * scenes with ordinary lines answer as before.
 */
class HighSpeedLoopParityTest {
    private class Scene(val tag: String, val keepLeft: Boolean, val net: GameCoreFinalThreeEngineTest.ParsedNet, val lines: List<DepotEngine.Line>)

    private val dump = checkNotNull(javaClass.classLoader?.getResource("high_speed_loops_ios.txt")).readText()

    private fun list(text: String): List<Long> = if (text.isEmpty()) emptyList() else text.split(",").map { it.toLong() }

    private fun number(text: String): Long? = if (text == "nil") null else text.toLong()

    private fun traversal(text: String) = InterlockingTraversal(
        text.dropLast(1).toLong(),
        if (text.endsWith("+")) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD,
    )

    private fun scene(rows: List<String>): Scene {
        val lines = rows[5].removePrefix("L=").split("|").map { text ->
            val (id, stops, trains, highSpeed, runs) = text.split(";")
            val preferences = text.split(";")[5]
            fun span(entry: String): Pair<List<Int>, String> = entry.substringBefore(":").split(">").map { it.toInt() } to entry.substringAfter(":")
            DepotEngine.Line(
                EmptyRunPlatLine(
                    id = id.toLong(),
                    stops = list(stops),
                    routePreferences = preferences.split("&").filter { it.isNotEmpty() }.map { entry ->
                        val (ends, platform) = span(entry)
                        val (station, edge, start, end) = platform.split("@", ":", "..").map { it.toLong() }
                        EmptyRunPlatRoutePreference(ends[0], ends[1], platform = EmptyRunPlatPlatform(station, edge, start, end))
                    },
                    trains = list(trains),
                    runs = runs.split("&").map { entry ->
                        val (ends, times) = span(entry)
                        EmptyRunPlatLineRun(ends[0], ends[1], times.split(",").map { time ->
                            val (arrival, departure) = time.split("-").map { it.toLong() }
                            EmptyRunPlatRunTime(arrival, departure)
                        })
                    },
                ),
                isHighSpeed = highSpeed == "1",
            )
        }
        val net = GameCoreFinalThreeEngineTest().parseNetwork(rows.subList(1, 5).joinToString("\n"))
        return Scene(rows[0], rows[0].endsWith("keepLeft=1"), net, lines)
    }

    private fun train(text: String): DeadlockDetTrain {
        val parts = text.split(";")
        val execution = parts[7].takeIf { it != "nil" }?.let {
            val (stop, cycle) = it.drop(1).split(",")
            if (it[0] == 'w') EmptyRunPlatExecution.WaitingAtStop(stop.toInt(), cycle.toLong()) else EmptyRunPlatExecution.TravellingToStop(stop.toInt(), cycle.toLong())
        }
        val run = parts[11].takeIf { it != "nil" }?.let { list(it) }?.let { (start, length, seconds) -> ServiceDwellRun(GameTime(start), length, seconds) }
        return DeadlockDetTrain(
            id = parts[0].toLong(),
            length = parts[1].toLong(),
            position = parts[2].takeIf { it != "nil" }?.let { EmptyRunPlatPosition(traversal(it.substringBefore("@")), it.substringAfter("@").toLong()) },
            trailEdges = list(parts[3]),
            movementRate = parts[4].toLong(),
            movementEdges = list(parts[5]),
            movementEnd = number(parts[6]),
            timetable = parts[8].split(",").filter { it.isNotEmpty() }.map { stop ->
                val (station, arrival, departure) = stop.split("@", "-").map { it.toLong() }
                EmptyRunPlatScheduledStop(station, GameTime(arrival), GameTime(departure))
            },
            timetablePeriod = number(parts[9]),
            execution = execution,
            times = number(parts[10])?.let { ServiceDwellTimes(GameTime(it), run = run) },
            isDeadheading = parts[12] == "1",
        )
    }

    private class Ways(private val scene: Scene) : DepotEngine.Paths {
        private val memo = ServicePathEngine.PathMemo()

        private fun ways(world: DepotEngine.World) =
            ServicePathEngine.World(base = world, geometry = scene.net.geometry, speeds = scene.net.speeds, keepLeft = scene.keepLeft)

        override fun path(
            world: DepotEngine.World,
            from: EmptyRunPlatPosition,
            toStation: Long,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>?,
            keepingLeft: Boolean,
            avoiding: Set<Long>?,
            memo: DepotEngine.Memo,
        ): EmptyRunPlatPath? {
            check(avoiding == null) { "no depot in these scenes" }
            return if (eligible != null) {
                ServicePathEngine.path(ways(world), from, toStation, length, eligible, keepingLeft, this.memo)
            } else {
                ServicePathEngine.path(ways(world), from, toStation, length, this.memo)
            }
        }

        override fun isPassingLoop(world: DepotEngine.World, edge: Long): Boolean = ServicePathEngine.isPassingLoop(ways(world), edge)
    }

    private fun text(path: EmptyRunPlatPath?): String = path?.let { found ->
        "${found.distance}/${found.end ?: "nil"}/" +
            found.traversals.joinToString(",") { "${it.edge}${if (it.direction == InterlockingDirection.FORWARD) "+" else "-"}" }
    } ?: "nil"

    private fun answers(scene: Scene, world: DepotEngine.World): String {
        val ways = Ways(scene)
        val memo = DepotEngine.Memo()
        val standing = RunSpacingEngine.standingEdges(world)
        val moving = RunSpacingEngine.movingEdges(world)
        val out = ArrayList<String>()
        for (train in world.trains) {
            out += "h" + (RunSpacingEngine.heldUp(world, train, 1_000_000L, ways)?.let { "${it.clear},${it.by},${it.why.name.lowercase()}" } ?: "nil")
            out += "w" + text(RunSpacingEngine.freePlatformOnTheWay(world, train, standing, moving, memo, ways))
            val start = train.position
            val next = when (val execution = train.execution) {
                is EmptyRunPlatExecution.TravellingToStop -> execution.stop to execution.cycle
                is EmptyRunPlatExecution.WaitingAtStop -> train.callAfter(execution.stop, execution.cycle)
                null -> null
            }
            if (start != null && next != null) {
                val station = train.timetable[next.first].station
                val way = ways.path(world, start, station, train.length, memo = memo)
                if (way != null) {
                    val free = RunSpacingEngine.freePlatformPath(world, way, start, station, train, next.first, next.second, memo = memo, paths = ways)
                    out += "p${text(way)}>${text(free)}"
                }
            }
            for (other in world.trains) {
                if (other.id == train.id) continue
                for (near in longArrayOf(0L, 9_000L)) {
                    for (far in 0L..400_000L step 50_000L) {
                        val catches = RunSpacingEngine.catches(world, train, near, other, far)
                        val passed = RunSpacingEngine.isPassedAtItsNextCall(world, train, near, other, far, ways)
                        out += (if (catches) "1" else "0") + (if (passed) "1" else "0")
                    }
                }
            }
        }
        return out.joinToString(" ")
    }

    @Test
    fun theHighSpeedRulesAreGameCores() {
        var shots = 0
        val given = HashSet<String>()
        val rows = dump.lines().filterNot { it.startsWith("#") || it.isEmpty() }
        for ((at, row) in rows.withIndex()) {
            if (!row.startsWith("==")) continue
            val scene = scene(rows.subList(at, at + 6))
            for ((state, answer) in rows.drop(at + 6).takeWhile { !it.startsWith("==") }.chunked(2)) {
                val trains = state.removePrefix("T=").split("|")
                val days = trains[0].substringAfter("~").split("/").map { line -> line.split(",").map(::number) }
                val world = DepotEngine.World(
                    network = scene.net.network,
                    stations = scene.net.stations,
                    lines = scene.lines.mapIndexed { place, line -> line.copy(service = line.service.copy(runDays = days[place])) },
                    trains = trains.drop(1).map(::train),
                    now = GameTime(trains[0].substringBefore("~").toLong()),
                )
                assertEquals("${scene.tag} at ${trains[0]}", answer.removePrefix("A="), answers(scene, world))
                shots += 1
                given += answer.removePrefix("A=").split(" ").map { if (it.length == 2) it else it.replace(Regex("[^a-z>]+"), " ") }
            }
        }
        assertEquals(EXPECTED_SHOTS, shots)
        // Caught and passed at its next call, caught and waiting for it, and neither.
        assertTrue(given.toString(), given.containsAll(listOf("00", "10", "11")))
        assertTrue(given.toString(), given.any { it.endsWith("passing") })
    }

    private companion object {
        const val EXPECTED_SHOTS = 114
    }
}
