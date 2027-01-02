package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2606: [RunSpacingEngine] and [DepotEngine] against GameCore's own
 * answers (`idle_trains_and_full_depots_ios.txt`): a train coming in is not
 * kept off track where one stands without a service, a platform's time gone by
 * is not waited for, and a full depot is none to leave for.
 */
class IdleTrainsAndFullDepotsParityTest {
    private val rows = checkNotNull(javaClass.classLoader?.getResource("idle_trains_and_full_depots_ios.txt")).readText()
        .lines().filterNot { it.startsWith("#") || it.isEmpty() }

    private fun list(text: String): List<Long> = if (text.isEmpty()) emptyList() else text.split(",").map { it.toLong() }

    private fun number(text: String): Long? = if (text == "nil") null else text.toLong()

    private fun line(text: String): DepotEngine.Line {
        val parts = text.split(";")
        return DepotEngine.Line(
            EmptyRunPlatLine(
                id = parts[0].toLong(),
                stops = list(parts[1]),
                trains = list(parts[2]),
                runs = parts[4].split("&").map { run ->
                    val (from, to) = run.substringBefore(":").split(">").map { it.toInt() }
                    EmptyRunPlatLineRun(from, to, run.substringAfter(":").split(",").map { time ->
                        val (arrival, departure) = time.split("-").map { it.toLong() }
                        EmptyRunPlatRunTime(arrival, departure)
                    })
                },
            ),
            depots = list(parts[6]),
        )
    }

    private fun train(text: String): DeadlockDetTrain {
        val parts = text.split(";")
        val (acceleration, braking, topSpeed) = list(parts[13])
        return DeadlockDetTrain(
            id = parts[0].toLong(),
            length = parts[1].toLong(),
            position = parts[2].takeIf { it != "nil" }?.let {
                val (traversal, offset) = it.split("@")
                val way = if (traversal.endsWith("+")) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD
                EmptyRunPlatPosition(InterlockingTraversal(traversal.dropLast(1).toLong(), way), offset.toLong())
            },
            trailEdges = list(parts[3]),
            movementRate = parts[4].toLong(),
            movementEdges = list(parts[5]),
            movementEnd = number(parts[6]),
            execution = parts[7].takeIf { it != "nil" }?.let {
                val (stop, cycle) = it.drop(1).split(",")
                if (it[0] == 'w') EmptyRunPlatExecution.WaitingAtStop(stop.toInt(), cycle.toLong()) else EmptyRunPlatExecution.TravellingToStop(stop.toInt(), cycle.toLong())
            },
            timetable = parts[8].split(",").filter { it.isNotEmpty() }.map { stop ->
                val (station, arrival, departure) = stop.split("@", "-").map { it.toLong() }
                EmptyRunPlatScheduledStop(station, GameTime(arrival), GameTime(departure))
            },
            timetablePeriod = number(parts[9]),
            times = number(parts[10])?.let { arrival ->
                val run = parts[11].takeIf { it != "nil" }?.let(::list)?.let { (start, length, seconds) -> ServiceDwellRun(GameTime(start), length, seconds) }
                ServiceDwellTimes(GameTime(arrival), run = run)
            },
            isDeadheading = parts[12] == "1",
            performance = TrainPerformance(acceleration, braking, topSpeed),
        )
    }

    /** No line here is a high-speed one, whose loops alone are asked about; the yards are the real rule's. */
    private object Rules : DepotEngine.PassingLoops, DepotEngine.Yards {
        override fun isPassingLoop(world: DepotEngine.World, edge: Long): Boolean = error("no high-speed line here")

        override fun yard(world: DepotEngine.World, station: Long, train: DeadlockDetTrain, memo: DepotEngine.Memo): DepotEngine.Yard? {
            val own = DepotTurnBackEngine.World(world)
            val yard = DepotTurnBackEngine.depotYard(own, station, train.length, DepotTurnBackEngine.Memo()) ?: return null
            return DepotEngine.Yard(DepotTurnBackEngine.yardBerths(own, station, yard, train))
        }
    }

    private fun answers(world: DepotEngine.World): String {
        val memo = DepotEngine.Memo()
        val now = world.now.seconds
        val out = ArrayList<String>()
        for (train in world.trains) {
            out += "f" + if (RunSpacingEngine.waitsForPlatform(world, train, memo, Rules)) "1" else "0"
            for (station in world.stations) {
                fun leaving(ready: Long) = DepotEngine.runLeaving(world, train, station.id, ready, memo, Rules)?.toString() ?: "nil"
                out += "l${leaving(now)},${leaving(now + 600L)}"
                if (station.isDepot) out += "r" + if (DepotEngine.depotHasRoom(world, station.id, train, memo, Rules)) "1" else "0"
            }
            for (stop in train.timetable.indices) {
                val times = DepotEngine.platformTimes(world, train, stop, 0L, memo, Rules)
                val waits = DepotEngine.platformWaits(world, train.timetable[stop].station, train, times, memo, Rules)
                out += "p${times.from},${times.until}/" + (waits?.toSortedMap()?.entries?.joinToString(",") { "${it.key}=${it.value}" } ?: "nil")
            }
        }
        out += "s" + RunSpacingEngine.assessSpacing(world, world.now, Rules).toSortedMap().entries.joinToString(",") { "${it.key}:${it.value.left}" }
        return out.joinToString(" ")
    }

    @Test
    fun idleTrainsAndFullDepotsAreGameCores() {
        var shots = 0
        val given = HashSet<String>()
        for ((at, row) in rows.withIndex()) {
            if (!row.startsWith("==")) continue
            val net = GameCoreFinalThreeEngineTest().parseNetwork(rows.subList(at + 1, at + 5).joinToString("\n"))
            val lines = rows[at + 5].removePrefix("L=").split("|").map(::line)
            for ((state, answer) in rows.drop(at + 6).takeWhile { !it.startsWith("==") }.chunked(2)) {
                val trains = state.removePrefix("T=").split("|")
                val days = trains[0].substringAfter("~").split("/").map { line -> line.split(",").map(::number) }
                val world = DepotEngine.World(
                    network = net.network,
                    stations = net.stations,
                    lines = lines.mapIndexed { place, line -> line.copy(service = line.service.copy(runDays = days[place])) },
                    trains = trains.drop(1).map(::train),
                    now = GameTime(trains[0].substringBefore("~").toLong()),
                )
                assertEquals("$row at ${trains[0]}", answer.removePrefix("A="), answers(world))
                shots += 1
                given += answer.removePrefix("A=").split(" ").map { it.take(1) + if (it[0] in "fr") it.drop(1) else "" }
            }
        }
        assertEquals(EXPECTED_SHOTS, shots)
        // Waiting for a platform and not, a depot with room and one without.
        assertTrue(given.toString(), given.containsAll(listOf("f0", "f1", "r0", "r1")))
    }

    private companion object {
        const val EXPECTED_SHOTS = 163
    }
}
