package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DepotEngine.Line
import io.github.a91453.railwaygame.DepotEngine.Memo
import io.github.a91453.railwaygame.DepotEngine.Move
import io.github.a91453.railwaygame.DepotEngine.World
import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.INNER
import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.OUTER
import io.github.a91453.railwaygame.InterlockingDirection.BACKWARD
import io.github.a91453.railwaygame.InterlockingDirection.FORWARD
import io.github.a91453.railwaygame.LimitedRunningCurveEngine.RunCurve
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/** SplitMix64, the numbers the Swift harness of decision 2191 drew. */
private class CurvesDepotsRng(seed: Long) {
    private var state = seed.toULong()

    fun next(): ULong {
        state += 0x9E37_79B9_7F4A_7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        return z xor (z shr 31)
    }

    fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

    fun range(low: Long, high: Long): Long = low + int(high - low + 1L)

    fun oneIn(bound: Long): Boolean = int(bound) == 0L

    fun <T> pick(list: List<T>): T = list[int(list.size.toLong()).toInt()]

    fun <T> of(vararg items: T): T = pick(items.asList())
}

/** The hash the stand-ins of both harnesses answer from. */
private fun pickHash(bound: Long, vararg values: Long): Long {
    var h = 0xCBF2_9CE4_8422_2325uL
    for (value in values) {
        h = (h xor value.toULong()) * 0x0000_0100_0000_01B3uL
        h = h xor (h shr 29)
    }
    h = (h xor (h shr 32)) * 0xBF58_476D_1CE4_E5B9uL
    return ((h xor (h shr 32)) % bound.toULong()).toLong()
}

/** One of the networks GameCore built for the sweeps, as it dumped them. */
private class CurvesDepotsNet(dump: String) {
    val network: EmptyRunPlatNetwork
    val stations: List<DeadlockDetStation>
    val traversals: List<InterlockingTraversal>
    val next: Map<InterlockingTraversal, List<InterlockingTraversal>>
    val before: Map<InterlockingTraversal, List<InterlockingTraversal>>
    val platforms: List<EmptyRunPlatPlatform>

    init {
        val (edgeRow, nodeRow, platformRow, stationRow) = dump.trim().lines()
        fun numbers(text: String, by: Char = ',') = text.split(by).filter { it.isNotEmpty() }.map { it.toLong() }
        val edges = edgeRow.split(' ').map { numbers(it, ':') }.map { (id, from, to, length) -> InterlockingEdge(id, from, to, length) }
        val nodes = nodeRow.split(' ').map { row ->
            val (id, ends) = row.split('=')
            InterlockingNode(id.toLong(), ends.split(';').map { end -> end.split('>').let { (edge, exits) -> InterlockingNodeEnd(edge.toLong(), numbers(exits)) } })
        }
        val listed = platformRow.split(' ').map { numbers(it, ':') }.map { (station, edge, start, end) -> EmptyRunPlatPlatform(station, edge, start, end) }
        network = EmptyRunPlatNetwork(InterlockingNetwork(nodes, edges), listed)
        stations = stationRow.split(' ').map { numbers(it, ':') }.map { (id, depot) -> DeadlockDetStation(id, depot == 1L) }
        traversals = edges.flatMap { listOf(InterlockingTraversal(it.id, FORWARD), InterlockingTraversal(it.id, BACKWARD)) }
        next = traversals.associateWith { a -> traversals.filter { b -> network.networkEntry(a, b.edge)?.first == b } }
        before = traversals.associateWith { b -> traversals.filter { b in next.getValue(it) } }
        platforms = listed.sorted()
    }

    fun length(edge: Long): Long = network.edge(edge)!!.length
}

/** Random worlds, drawn as the Swift harness draws them. */
private object CurvesDepotsWorlds {
    val nets: List<CurvesDepotsNet> by lazy { listOf(SPINE, OVAL, THROUGH, OVAL.replace(" 4:0 ", " 4:1 ")).map { CurvesDepotsNet(it) } }

    private fun line(rng: CurvesDepotsRng, which: Int, id: Long, net: CurvesDepotsNet, hasRuns: Boolean, now: Long): Line {
        val ring = which % 2 == 1 && rng.oneIn(2)
        val stops: List<Long> = when {
            which == 3 -> if (ring) listOf(1, 2, 3) else rng.of(listOf(1, 2, 3), listOf(1, 3))
            which == 2 || which == 0 -> rng.of(listOf(1, 3, 4), listOf(1, 3, 6, 4), listOf(4, 3, 1), listOf(3, 4), listOf(1, 3))
            ring -> rng.of(listOf(1, 2, 3, 4), listOf(1, 2, 3))
            else -> rng.of(listOf(1, 2, 3), listOf(4, 1, 2), listOf(1, 3))
        }
        val depots: List<Long> =
            if (which % 2 == 0) rng.of(emptyList(), listOf(2), listOf(5), listOf(2, 5), listOf(5, 2)) else rng.of(emptyList(), listOf(5), listOf(5))
        val laned = rng.oneIn(4)
        fun lane(): EmptyRunPlatLane? = if (laned) rng.of(null, EmptyRunPlatLane.LOCAL, EmptyRunPlatLane.EXPRESS) else null
        val runs = ArrayList<EmptyRunPlatLineRun>()
        val runDays = ArrayList<Long?>()
        var hours: EmptyRunPlatRunHours? = null
        var patterns = emptyList<EmptyRunPlatPattern>()
        val size = stops.size.toLong()
        if (hasRuns) {
            val today = GameTime.floorDivide(now, 86_400L)
            val second = now - today * 86_400L
            repeat(rng.range(1, 14).toInt()) {
                val from = rng.int(size).toInt()
                val way = if (ring) rng.of(INNER, OUTER) else null
                var to = rng.int(size).toInt()
                if (to == from) to = (from + 1) % stops.size
                val lane = lane()
                val count = EmptyRunPlatLineRun(from, to, emptyList(), way = way).calls(stops.size).size
                var at = maxOf(0L, minOf(132_800L, rng.of(second + rng.range(-3_600, 9_000), second + rng.range(-900, 900), rng.range(0, 100_000))))
                val times = List(count) {
                    val leave = at + rng.range(0, 60)
                    EmptyRunPlatRunTime(at, leave).also { at = leave + rng.range(60, 1_500) }
                }
                val days = if (rng.oneIn(3)) rng.range(0, 127).toInt() else 127
                val passes = if (rng.oneIn(12) && count > 2 && way == null) listOf(minOf(from, to) + 1) else emptyList()
                runs += EmptyRunPlatLineRun(from, to, times, days, way, passes, lane)
                runDays += rng.of(null, null, today - 1, today - 1, today, today - 2)
            }
            if (rng.oneIn(6)) hours = EmptyRunPlatRunHours(rng.range(0, 40_000), rng.range(40_000, 100_000))
        } else if (!ring && stops.size > 2 && rng.oneIn(3)) {
            patterns = listOf(EmptyRunPlatPattern(listOf(0, 1)))
        }
        val preferences = ArrayList<EmptyRunPlatRoutePreference>()
        repeat(rng.int(6).toInt()) {
            val from = rng.int(size).toInt()
            val to = rng.int(size).toInt()
            val options = net.platforms.filter { it.station == stops[to] }
            if (from == to || options.isEmpty()) return@repeat
            val platform = rng.pick(options)
            val alternates = if (rng.oneIn(3)) options - platform else emptyList()
            preferences += EmptyRunPlatRoutePreference(from, to, platform = platform, alternates = alternates, lane = lane())
        }
        return Line(EmptyRunPlatLine(id, stops, preferences, patterns, emptyList(), ring, runs, runDays, hours), depots)
    }

    private fun train(
        rng: CurvesDepotsRng,
        net: CurvesDepotsNet,
        id: Long,
        now: Long,
        standing: Boolean,
        line: Line?,
        near: List<InterlockingTraversal>,
    ): DeadlockDetTrain {
        val length = (rng.of(1L, 3L, 4L, 6L, 8L, 10L, 13L) - 1L) * 1_024L
        val performance = rng.of(TrainPerformance.STANDARD, TrainPerformance(3_000, 3_500, 110), TrainPerformance(1_000, 1_500, 60))
        val rate = if (rng.oneIn(14)) 0L else rng.of(1_024L, 20_000L, 64_000L)
        if (rng.oneIn(25)) return DeadlockDetTrain(id, length, movementRate = rate, performance = performance)
        val at: InterlockingTraversal
        val offset: Long
        var end: Long? = null
        val ahead = ArrayList<Long>()
        if (standing && !rng.oneIn(5)) {
            val platform = rng.pick(net.platforms)
            val forward = rng.oneIn(2)
            at = InterlockingTraversal(platform.edge, if (forward) FORWARD else BACKWARD)
            val slots = maxOf(1, TandemDepotEngine.stablingSlots(platform.length, length))
            val back = rng.int(minOf(3, slots).toLong()) * (length + TandemDepotEngine.TANDEM_GAP)
            offset = if (forward) platform.end - back else net.length(platform.edge) - platform.start - back
            end = offset
        } else {
            at = rng.pick(near)
            offset = rng.range(0, net.length(at.edge))
            var last = at
            for (step in 0L until rng.of(0L, 1L, 2L, 4L, 8L, 45L)) {
                val next = net.next.getValue(last)
                if (next.isEmpty()) break
                last = rng.pick(next)
                ahead += last.edge
            }
            if (rng.oneIn(2)) {
                val on = net.platforms.firstOrNull { it.edge == last.edge }
                val size = net.length(last.edge)
                end = when {
                    ahead.isEmpty() -> rng.range(offset, size)
                    on != null -> if (last.direction == FORWARD) on.end else size - on.start
                    else -> rng.range(1, size)
                }
            }
        }
        val trail = ArrayList<Long>()
        var covered = offset
        var behind = at
        while (covered < length) {
            val before = net.before.getValue(behind)
            if (before.isEmpty()) break
            behind = rng.pick(before)
            trail += behind.edge
            covered += net.length(behind.edge)
        }
        val passed = if (rng.oneIn(3)) listOf(at.edge) else emptyList()
        val timetable = ArrayList<EmptyRunPlatScheduledStop>()
        var period: Long? = null
        var execution: EmptyRunPlatExecution? = null
        var times: ServiceDwellTimes? = null
        val stations = net.stations.map { it.id }
        if (!rng.oneIn(5)) {
            var time = maxOf(0L, now + rng.range(-3_600, 1_800))
            for (index in 0L until rng.range(1, 5)) {
                val leave = time + rng.range(0, 120)
                val station = if (index == 0L && rng.oneIn(3)) {
                    line?.depots?.firstOrNull() ?: rng.pick(stations)
                } else if (line != null && !rng.oneIn(5)) {
                    rng.pick(line.stops + line.depots)
                } else {
                    rng.pick(stations)
                }
                timetable += EmptyRunPlatScheduledStop(station, GameTime(time), GameTime(leave), rng.oneIn(5))
                time = leave + rng.range(30, 1_500)
            }
            if (rng.oneIn(4)) period = rng.range(4_000, 9_000)
            if (!standing) {
                val stop = rng.int(timetable.size.toLong()).toInt()
                val cycle = if (period != null) rng.int(2) else 0L
                val waits = ahead.isEmpty() && rng.oneIn(2)
                execution = if (waits) EmptyRunPlatExecution.WaitingAtStop(stop, cycle) else EmptyRunPlatExecution.TravellingToStop(stop, cycle)
                val bound = ahead.lastOrNull()?.let { last -> net.platforms.firstOrNull { it.edge == last } }
                if (!waits && bound != null && rng.oneIn(2)) timetable[stop] = timetable[stop].copy(station = bound.station)
                val here = net.platforms.firstOrNull { it.edge == at.edge }
                if (!waits && stop > 0 && here != null && !rng.oneIn(3)) timetable[stop - 1] = timetable[stop - 1].copy(station = here.station)
                if (!rng.oneIn(6)) {
                    val left = GameTime(maxOf(0L, now - rng.range(0, 900)))
                    times = ServiceDwellTimes(left, departure = if (rng.oneIn(4)) null else left)
                    if (!waits && !rng.oneIn(5)) {
                        val run = rng.range(1, 1_200_000)
                        val least = LimitedRunningCurveEngine.runLeastSeconds(run, performance, emptyList()) ?: 60L
                        times = times.copy(run = ServiceDwellRun(left, run, rng.of(least, least + rng.range(1, 300), maxOf(1L, least - 3L))))
                    }
                }
            }
        }
        return DeadlockDetTrain(
            id, length, EmptyRunPlatPosition(at, offset), trail, rate,
            movementEdges = if (ahead.isEmpty()) emptyList() else passed + ahead,
            movementCursor = if (ahead.isEmpty()) 0 else passed.size,
            movementEnd = end, timetable = timetable, timetablePeriod = period, execution = execution, times = times,
            performance = performance, isDeadheading = rng.oneIn(4),
        )
    }

    fun world(rng: CurvesDepotsRng, which: Int): World {
        val net = nets[which]
        val now = rng.of(
            rng.range(0, 40_000),
            rng.range(86_400L * 3, 86_400L * 9),
            rng.range(15_000, 30_000) + 86_400L * 4,
            rng.range(0, 14_400) * 60L,
        )
        val control = rng.oneIn(2)
        val blocks = rng.oneIn(2)
        val flex = rng.oneIn(3)
        val passes = rng.oneIn(3)
        val lines = (1L..rng.range(1, 3)).map { id -> line(rng, which, id, net, hasRuns = !rng.oneIn(4), now = now) }.toMutableList()
        val trains = ArrayList<DeadlockDetTrain>()
        val count = rng.range(2, 11)
        val busy = rng.range(1, 4)
        var near = net.traversals
        if (rng.oneIn(2)) {
            var at = rng.pick(net.traversals)
            val met = arrayListOf(at)
            for (step in 0 until 4) {
                val on = net.next.getValue(at)
                if (on.isEmpty()) break
                at = rng.pick(on)
                met += at
            }
            if (rng.oneIn(2)) met += EmptyRunPlatNetwork.reverseTraversal(at)
            near = met
        }
        for (id in 1L..count) {
            val place = if (rng.oneIn(8)) null else rng.int(lines.size.toLong()).toInt()
            val standing = rng.int(5) >= busy
            trains += train(rng, net, id, now, standing, place?.let { lines[it] }, near)
            if (place == null) continue
            val service = lines[place].service
            val pattern = service.patterns.firstOrNull()
            lines[place] = lines[place].copy(
                service = if (pattern != null && rng.oneIn(3)) {
                    service.copy(patterns = listOf(pattern.copy(trains = pattern.trains + id)))
                } else {
                    service.copy(trains = service.trains + id)
                },
            )
        }
        val today = now / 86_400L
        val acquisitions = if (rng.oneIn(3)) {
            val day = today + rng.range(-1, 1)
            listOf(DepotEngine.Acquisition(1L, if (rng.oneIn(2)) today + 1L else day))
        } else {
            emptyList()
        }
        val allowances = LinkedHashMap<Long, DepotEngine.SpacingAllowance>()
        for (train in trains) {
            if (!rng.oneIn(6)) continue
            val execution = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val left = rng.of(0L, 5_000L, Long.MAX_VALUE)
            allowances[train.id] = DepotEngine.SpacingAllowance(left, if (rng.oneIn(5)) execution.stop + 1 else execution.stop, execution.cycle)
        }
        return World(
            net.network, net.stations, lines, trains, GameTime(now), control, blocks, flex, passes, acquisitions, allowances,
        )
    }

    /** The world with two in three of the trains without a service put away in the depots. */
    fun crowd(rng: CurvesDepotsRng, which: Int): World {
        val net = nets[which]
        val drawn = world(rng, which)
        val near = if (which == 3) 4L else 2L
        val world = drawn.copy(
            lines = drawn.lines.map { it.copy(depots = rng.of(listOf(near, 5L), listOf(5L, near), listOf(near))) },
        )
        val platforms = net.platforms.filter { world.isDepot(it.station) }
        return world.copy(
            trains = world.trains.map { train ->
                if (train.execution != null || rng.oneIn(3)) return@map train
                val platform = rng.pick(platforms)
                val forward = rng.oneIn(2)
                val slots = maxOf(1, TandemDepotEngine.stablingSlots(platform.length, train.length))
                val back = rng.int(minOf(3, slots).toLong()) * (train.length + TandemDepotEngine.TANDEM_GAP)
                val offset = (if (forward) platform.end else net.length(platform.edge) - platform.start) - back
                train.copy(
                    position = EmptyRunPlatPosition(InterlockingTraversal(platform.edge, if (forward) FORWARD else BACKWARD), offset),
                    trailEdges = emptyList(),
                    movementRate = 64_000L,
                    movementCursor = 0,
                    movementEdges = emptyList(),
                    movementEnd = offset,
                )
            },
        )
    }

    // The networks, as the game built them: the edges, the ends at each node, the platforms and the stations.
    // The fourth is the oval with station 4 a depot, whose trains reach a stop either way round.
    private const val SPINE = """
1:1:3:40000 2:2:3:40050 3:3:4:20000 4:3:5:30017 5:5:6:10000 6:6:7:45000 7:6:8:45044 8:5:9:45100 9:4:10:130000 10:10:13:60000 11:10:11:20025 12:11:12:20000 13:12:13:20025 14:10:14:20025 15:14:15:20000 16:15:13:20025 17:13:16:20000 18:16:19:1040000 19:16:17:20025 20:17:18:1000000 21:18:19:20025 22:19:20:20000 23:20:21:60000 24:20:22:60033 25:20:23:60033 26:21:24:20000 27:24:25:30000 28:24:26:30017
1=1> 2=2> 3=1>3,4;2>3;3>1,2;4>1 4=3>9;9>3 5=4>5,8;5>4;8>4 6=5>6,7;6>5;7>5 7=6> 8=7> 9=8> 10=9>10,11,14;10>9;11>9;14>9 11=11>12;12>11 12=12>13;13>12 13=10>17;13>17;16>17;17>10,13,16 14=14>15;15>14 15=15>16;16>15 16=17>18,19;18>17;19>17 17=19>20;20>19 18=20>21;21>20 19=18>22;21>22;22>18,21 20=22>23,24,25;23>22;24>22;25>22 21=23>26;26>23 22=24> 23=25> 24=26>27,28;27>26;28>26 25=27> 26=28>
1:1:2000:16000 1:2:2000:14000 2:6:6000:44000 2:7:6000:40000 2:8:20000:32000 3:10:24000:38000 3:12:3000:17000 3:15:3000:17000 6:18:400000:412000 6:20:380000:392000 4:23:40000:60000 4:24:40000:56000 4:25:40000:54000 5:27:14000:28000 5:28:14000:28000
1:0 2:1 3:0 4:0 5:1 6:0
"""
    private const val OVAL = """
1:1:2:20000 2:2:3:20000 3:3:4:20000 4:4:5:63824 5:5:6:20000 6:6:7:20000 7:7:8:20000 8:8:1:63824 9:1:9:20025 10:9:10:15000 11:10:4:25020 12:3:11:50040 13:11:12:45000 14:11:13:45044 15:8:14:10050 16:14:15:20000 17:15:5:30017
1=1>8;8>1,9;9>8 2=1>2;2>1 3=2>3,12;3>2;12>2 4=3>4;4>3,11;11>4 5=4>5,17;5>4;17>4 6=5>6;6>5 7=6>7;7>6 8=7>8;8>7;15> 9=9>10;10>9 10=10>11;11>10 11=12>13;13>12;14> 12=13> 13=14> 14=15>;16> 15=16>17;17>16
1:1:6000:19000 2:2:2000:15000 3:5:3000:17000 4:6:3000:16000 1:9:6000:19000 2:10:1000:14000 5:13:4000:40000 5:14:10000:26000 4:16:3000:16000 3:17:9000:22000
1:0 2:0 3:0 4:0 5:1
"""

    /** The spine with a depot whose first two sidings join the main line at both ends. */
    private const val THROUGH = """
1:1:3:40000 2:2:3:40050 3:3:4:20000 4:3:5:30017 5:5:6:10000 6:6:7:45000 7:6:8:45044 8:5:9:45100 9:4:10:130000 10:10:13:60000 11:10:11:20025 12:11:12:20000 13:12:13:20025 14:10:14:20025 15:14:15:20000 16:15:13:20025 17:13:16:20000 18:16:19:1040000 19:16:17:20025 20:17:18:1000000 21:18:19:20025 22:19:20:20000 23:20:21:60000 24:20:22:60033 25:20:23:60033 26:21:24:20000 27:24:25:30000 28:24:26:30017 29:7:27:45000 30:8:27:45044 31:27:10:20025
1=1> 2=2> 3=1>3,4;2>3;3>1,2;4>1 4=3>9;9>3 5=4>5,8;5>4;8>4 6=5>6,7;6>5;7>5 7=6>29;29>6 8=7>;30> 9=8> 10=9>10,11,14;10>9,31;11>9,31;14>9;31>10,11 11=11>12;12>11 12=12>13;13>12 13=10>17;13>17;16>17;17>10,13,16 14=14>15;15>14 15=15>16;16>15 16=17>18,19;18>17;19>17 17=19>20;20>19 18=20>21;21>20 19=18>22;21>22;22>18,21 20=22>23,24,25;23>22;24>22;25>22 21=23>26;26>23 22=24> 23=25> 24=26>27,28;27>26;28>26 25=27> 26=28> 27=29>31;30>31;31>29,30
1:1:2000:16000 1:2:2000:14000 2:6:6000:44000 2:7:6000:40000 2:8:20000:32000 3:10:24000:38000 3:12:3000:17000 3:15:3000:17000 6:18:400000:412000 6:20:380000:392000 4:23:40000:60000 4:24:40000:56000 4:25:40000:54000 5:27:14000:28000 5:28:14000:28000
1:0 2:1 3:0 4:0 5:1 6:0
"""
}

/** Decision 2606: the yards of the `plain` worlds' depots as [DepotTurnBackEngine] finds them, which that sweep's own GameCore does. */
private object CurvesDepotsYards : DepotEngine.Yards {
    override fun yard(world: World, station: Long, train: DeadlockDetTrain, memo: Memo): DepotEngine.Yard? {
        val own = DepotTurnBackEngine.World(world)
        val yard = DepotTurnBackEngine.depotYard(own, station, train.length, DepotTurnBackEngine.Memo()) ?: return null
        return DepotEngine.Yard(DepotTurnBackEngine.yardBerths(own, station, yard, train))
    }
}

/**
 * Stand-ins for the rules of other Swift files, the same ones the Swift harness
 * put in their place: each answers from a hash of what it is asked, but for the
 * paths, which are the shortest over the network.
 */
private object CurvesDepotsStandIns : DepotEngine.Context {
    private fun id(t: InterlockingTraversal): Long = t.edge * 2L + if (t.direction == FORWARD) 0L else 1L

    private fun n(way: EmptyRunPlatRingDirection?): Long = if (way == null) 0L else way.ordinal + 1L

    private fun n(lane: EmptyRunPlatLane?): Long = if (lane == null) 0L else lane.ordinal + 1L

    private fun b(value: Boolean): Long = if (value) 1L else 0L

    private fun nodes(count: Long, vararg salt: Long): Set<LoopCrossingResource> =
        (0L until count).mapTo(LinkedHashSet()) { LoopCrossingResource.Node(1L + pickHash(24, *salt, it)) }

    private fun digest(train: DeadlockDetTrain): LongArray {
        val last = train.timetable.lastOrNull()
        val out = longArrayOf(train.id, b(train.isDeadheading), train.timetable.size.toLong(), last?.station ?: 0L, last?.arrival?.seconds ?: 0L)
        val position = train.position ?: return out
        return out + longArrayOf(id(position.traversal), position.offset)
    }

    val berthOrder: Comparator<EmptyRunPlatBerth> = compareBy({ id(it.traversal) }, { it.offset })

    private fun way(network: EmptyRunPlatNetwork, from: EmptyRunPlatPosition, goals: List<EmptyRunPlatBerth>, avoiding: Set<Long>): EmptyRunPlatPath? {
        val (first, offset) = from
        val length = network.edge(first.edge)?.length ?: return null
        val distance = LinkedHashMap<InterlockingTraversal, Long>()
        val behind = HashMap<InterlockingTraversal, InterlockingTraversal>()
        val settled = HashSet<InterlockingTraversal>()
        fun reach(at: InterlockingTraversal, far: Long) {
            val node = network.node(network.edge(at.edge)!!.end(at.direction)) ?: return
            for (edge in node.ends.first { it.edge == at.edge }.exits) {
                if (edge in avoiding) continue
                val entry = network.networkEntry(at, edge)?.first ?: continue
                if (far >= (distance[entry] ?: Long.MAX_VALUE)) continue
                distance[entry] = far
                behind[entry] = at
            }
        }
        reach(first, length - offset)
        while (true) {
            val next = distance.keys.filter { it !in settled }.minWithOrNull(compareBy({ distance.getValue(it) }, { id(it) })) ?: break
            settled += next
            reach(next, distance.getValue(next) + network.edge(next.edge)!!.length)
        }
        fun isHere(berth: EmptyRunPlatBerth) = berth.traversal == first && berth.offset >= offset
        val (cost, berth) = goals.mapNotNull { goal ->
            (if (isHere(goal)) goal.offset - offset else distance[goal.traversal]?.plus(goal.offset))?.let { it to goal }
        }.minWithOrNull(compareBy<Pair<Long, EmptyRunPlatBerth>> { it.first }.thenBy(berthOrder) { it.second }) ?: return null
        if (isHere(berth)) return EmptyRunPlatPath(emptyList(), berth.offset, cost)
        val back = arrayListOf(berth.traversal)
        while (true) {
            val before = behind[back.last()] ?: break
            if (before == first && distance[back.last()] == length - offset) break
            back += before
        }
        return EmptyRunPlatPath(back.reversed(), berth.offset, cost)
    }

    override fun path(
        world: World,
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>?,
        keepingLeft: Boolean,
        avoiding: Set<Long>?,
        memo: Memo,
    ): EmptyRunPlatPath? {
        val left = if (eligible == null) 2L else b(keepingLeft)
        if (pickHash(14, 1, id(from.traversal), from.offset, toStation, length, left, world.now.seconds) == 0L) return null
        val goals = eligible?.sortedWith(berthOrder) ?: world.network.berths(toStation, length)
        if (!avoiding.isNullOrEmpty()) way(world.network, from, goals, avoiding)?.let { return it }
        return way(world.network, from, goals, emptySet())
    }

    // Decision 2354: asked only for a high-speed line's trains, and these lines are none.
    override fun isPassingLoop(world: World, edge: Long): Boolean = error("no high-speed line here")

    override fun plannedSeconds(world: World, from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: Line): Long? =
        if (pickHash(20, 2, along.distance, line.id) == 0L) null else 20L + along.distance / 700L + line.id * 3L

    override fun emptyRunLane(world: World, train: DeadlockDetTrain, line: Line, station: Long, memo: Memo): EmptyRunPlatLane? =
        listOf(null, EmptyRunPlatLane.LOCAL, EmptyRunPlatLane.EXPRESS)[pickHash(3, 3, train.id, line.id, station, world.now.seconds).toInt()]

    private fun own(world: World, line: Long, station: Long, length: Long, lane: EmptyRunPlatLane?): Set<EmptyRunPlatBerth>? {
        if (pickHash(4, 4, line, station, length, n(lane), world.now.seconds) < 2L) return null
        return world.network.berths(station, length)
            .filterIndexed { place, _ -> pickHash(3, 5, line, station, place.toLong(), world.now.seconds) > 0L }.toSet()
    }

    override fun ownBerths(world: World, line: Line, station: Long, length: Long, lane: EmptyRunPlatLane?, memo: Memo): Set<EmptyRunPlatBerth>? =
        own(world, line.id, station, length, lane)

    override fun ownBerths(world: World, train: DeadlockDetTrain, station: Long, memo: Memo): Set<EmptyRunPlatBerth>? =
        own(world, world.assignedLine(train.id)?.id ?: 0L, station, train.length, null)

    override fun keptToOwnBerths(
        world: World,
        path: EmptyRunPlatPath,
        from: EmptyRunPlatPosition,
        toStation: Long,
        train: DeadlockDetTrain,
        own: Set<EmptyRunPlatBerth>?,
        memo: Memo,
    ): EmptyRunPlatPath {
        if (own == null || EmptyRunPlatBerth(path.traversals.lastOrNull() ?: from.traversal, path.end!!) in own) return path
        return path(world, from, toStation, train.length, own, keepingLeft = true, memo = memo) ?: path
    }

    override fun keepsClear(world: World, other: DeadlockDetTrain, own: Set<EmptyRunPlatBerth>?, station: Long, memo: Memo): Boolean =
        pickHash(3, 6, other.id, station, own?.size?.toLong() ?: -1L) == 0L

    override fun facesRingWay(world: World, placement: EmptyRunPlatPlacement, way: EmptyRunPlatRingDirection, line: Line, stop: Int, memo: Memo): Boolean =
        pickHash(2, 7, id(placement.position.traversal), placement.position.offset, n(way), line.id, stop.toLong(), world.now.seconds) == 0L

    override fun yard(world: World, station: Long, train: DeadlockDetTrain, memo: Memo): DepotEngine.Yard? {
        if (pickHash(5, 8, station, train.length, world.now.seconds) != 0L) return null
        val all = world.network.berths(station, train.length).toSet()
        return DepotEngine.Yard(if (all.isEmpty() || pickHash(3, 9, station, train.id, world.now.seconds) == 0L) null else all)
    }

    override fun standsInside(world: World, train: DeadlockDetTrain, depot: Long, memo: Memo): Boolean =
        pickHash(6, 10, train.id, depot, world.now.seconds) == 0L

    override fun trainsByWayOut(world: World, line: Line, depot: Long, memo: Memo): List<Long> =
        if (pickHash(2, 11, line.id, depot, world.now.seconds) == 0L) line.trains.reversed() else line.trains

    fun trip(world: World, train: DeadlockDetTrain, from: Long, to: Long, salt: Long, back: Boolean = false): EmptyTurnBackTrip {
        val seconds = 60L + pickHash(2_000, salt, train.id, from, to, world.now.seconds)
        return EmptyTurnBackTrip(
            seconds % 2L == 0L,
            train.position ?: EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 0L),
            EmptyTurnBackDeadheadRun(from, to, seconds, back, if (back) seconds / 3L else 0L),
        )
    }

    override fun pullOutFromInside(
        world: World,
        line: Line,
        train: DeadlockDetTrain,
        depot: Long,
        stop: Long,
        way: EmptyRunPlatRingDirection?,
        memo: Memo,
    ): EmptyTurnBackTrip? {
        val h = pickHash(3, 12, train.id, depot, stop, n(way), world.now.seconds)
        return if (h == 0L) null else trip(world, train, depot, if (h == 1L) depot else stop, 12)
    }

    private fun firstMove(world: World, line: Line, of: Long, vararg salt: Long): Move? {
        if (pickHash(of, *salt, line.id, world.now.seconds) != 0L) return null
        val index = line.trains.firstOrNull()?.let { world.trainIndex(it) } ?: return null
        return Move(index, trip(world, world.trains[index], line.stops[0], line.stops[1], salt[0]))
    }

    override fun trainComingForward(world: World, line: Line, memo: Memo): Move? = firstMove(world, line, 6, 13)

    override fun trainPuttingAway(world: World, line: Line, memo: Memo): Move? = firstMove(world, line, 6, 14)

    override fun timesToComeForward(world: World, line: Line, memo: Memo): List<Long> =
        if (pickHash(3, 15, line.id, world.now.seconds) != 0L) {
            emptyList()
        } else {
            listOf(world.now.seconds + pickHash(9_000, 16, line.id, world.now.seconds) - 500L)
        }

    override fun hasTrainOnAHeadshunt(world: World, line: Line, memo: Memo): Boolean = pickHash(4, 17, line.id, world.now.seconds) == 0L

    override fun plannedService(world: World, line: Line, service: Int, at: GameTime, memo: Memo): DepotEngine.Planned? {
        val h = pickHash(700, 18, line.id, service.toLong(), at.seconds / 600L)
        return if (h < 100L) null else DepotEngine.Planned((h % 7L).toInt(), 300L + h)
    }

    override fun nextDispatch(world: World, line: Line, stream: DeadlockDetDispatchStream, planned: DepotEngine.Planned): GameTime? {
        val h = pickHash(
            4_000, 19, line.id, stream.service.toLong(), n(stream.direction), planned.trains.toLong(), planned.headway, world.now.seconds,
        )
        return if (h < 1_000L) null else GameTime(world.now.seconds + h - 1_300L)
    }

    override fun hasReadyTrip(world: World, train: DeadlockDetTrain, line: Line, service: Int, memo: Memo): Boolean =
        pickHash(3, 20, train.id, line.id, service.toLong(), world.now.seconds) == 0L

    override fun nextChange(world: World, line: Line, after: GameTime): GameTime? =
        pickHash(7_000, 21, line.id, after.seconds).let { if (it < 1_400L) null else GameTime(after.seconds + it) }

    override fun firstDeparture(world: World, train: DeadlockDetTrain, trip: EmptyTurnBackTrip, stops: List<Long>): DeadlockDetTrain? {
        val run = trip.deadhead ?: return train
        val now = world.now.seconds
        if (pickHash(10, 22, train.id, run.to, run.seconds, stops.size.toLong(), now) == 0L) return null
        val there = GameTime(now + 42L + run.seconds)
        return train.copy(
            timetable = listOf(
                EmptyRunPlatScheduledStop(run.from, world.now, GameTime(now + 42L)),
                EmptyRunPlatScheduledStop(run.to, there, there),
            ),
        )
    }

    private fun granted(world: World, train: DeadlockDetTrain, of: Long, vararg salt: Long): DeadlockDetReserving {
        val h = pickHash(of * 100L, *salt, *digest(train))
        return if (h < 200L) DeadlockDetReserving.Held(world.trains[h.toInt() % world.trains.size].id) else DeadlockDetReserving.Granted(train)
    }

    override fun reservingDeparture(world: World, train: DeadlockDetTrain, memo: Memo): DeadlockDetReserving = granted(world, train, 4, 23)

    override fun reserving(world: World, train: DeadlockDetTrain, following: Boolean, memo: Memo): DeadlockDetReserving =
        granted(world, train, 3, 24, b(following))

    override fun awaitedRouteHolder(world: World, train: Long, memo: Memo): Long? {
        val h = pickHash(200, 25, train, world.now.seconds)
        return if (h < 60L) null else world.trains[h.toInt() % world.trains.size].id
    }

    override fun awaitedRouteCover(world: World, train: DeadlockDetTrain, memo: Memo): ((LoopCrossingResource) -> Boolean)? =
        if (pickHash(2, 26, train.id, world.now.seconds) == 0L) null else nodes(3, 27, train.id, world.now.seconds)::contains

    override fun heldTrack(world: World, train: DeadlockDetTrain, memo: Memo): DepotEngine.HeldTrack {
        val now = world.now.seconds
        return DepotEngine.HeldTrack(nodes(2, 28, train.id, now).toList(), nodes(pickHash(3, 28, train.id, now), 29, train.id, now).toList())
    }

    override fun held(world: World, train: DeadlockDetTrain): Set<LoopCrossingResource> = nodes(4, 28, train.id, world.now.seconds)

    override fun routeEnvelope(world: World, train: DeadlockDetTrain): Set<LoopCrossingResource> = nodes(5, 30, *digest(train))

    override fun approachEnd(world: World, train: DeadlockDetTrain, along: List<EmptyRunPlatStretch>): Long? =
        if (pickHash(4, 31, train.id, world.now.seconds) == 0L) null else along.size * 1_000L + 5L

    override fun authorityEnvelope(world: World, train: DeadlockDetTrain, along: List<EmptyRunPlatStretch>, to: Long): Set<LoopCrossingResource> =
        nodes(6, 32, to, id(along[0].traversal))

    override fun fouls(world: World, track: Collection<LoopCrossingResource>, isIn: (LoopCrossingResource) -> Boolean): Boolean = track.any(isIn)

    override fun dispatchTier(world: World, line: Line, memo: Memo): DispatchTier =
        if (pickHash(3, 33, line.id, world.now.seconds) == 0L) DispatchTier.MID else DispatchTier.SHORT

    override fun isSpreadOut(world: World, line: Line, memo: Memo): Boolean = pickHash(2, 34, line.id, world.now.seconds) == 0L

    override fun isOnASpreadOutLine(world: World, train: DeadlockDetTrain, memo: Memo): Boolean = pickHash(2, 35, train.id, world.now.seconds) == 0L

    private fun due(world: World, train: DeadlockDetTrain, line: Line, salt: Long, memo: Memo): DeadlockDetTrain? {
        val h = pickHash(200, salt, train.id, line.id, world.now.seconds)
        val position = train.position
        if (h < 100L || position == null) return null
        val path = path(world, position, world.stations[h.toInt() % world.stations.size].id, train.length, memo = memo) ?: return null
        return train.copy(movementEdges = path.traversals.map { it.edge }, movementCursor = 0, movementEnd = path.end, isDeadheading = h % 2L == 0L)
    }

    override fun dueRunDeparture(world: World, train: DeadlockDetTrain, line: Line, memo: Memo): DeadlockDetTrain? = due(world, train, line, 36, memo)

    override fun dueRunPreferredDeparture(world: World, train: DeadlockDetTrain, line: Line, memo: Memo): DeadlockDetTrain? =
        due(world, train, line, 37, memo)

    override fun runSentOut(world: World, line: Line, run: Int, train: DeadlockDetTrain, day: Long, memo: Memo): DeadlockDetTrain? {
        val leaving = line.runs[run]
        if (pickHash(4, 38, train.id, leaving.from.toLong(), leaving.to.toLong(), leaving.times[0].departure) == 0L) return null
        val departure = GameTime(maxOf(world.now.seconds + 42L, leaving.startOnDay(day)))
        if (pickHash(6, 39, train.id, departure.seconds) == 0L) return null
        return train.copy(timetable = listOf(EmptyRunPlatScheduledStop(line.stops[leaving.from], departure, departure)))
    }

    override fun turnedBackForARun(world: World, line: Line, index: Int, memo: Memo): Boolean =
        pickHash(5, 40, line.id, index.toLong(), world.now.seconds) == 0L

    override fun turnBackDepotEntry(world: World, line: Line, index: Int, memo: Memo): DepotEngine.Entry? {
        val h = pickHash(3, 41, line.id, index.toLong(), world.now.seconds)
        if (h == 0L) return null
        return DepotEngine.Entry(trip(world, world.trains[index], line.stops[0], line.depots[0], 41, true), if (h == 1L) null else world.trains[index])
    }

    override fun turnBackRun(world: World, line: Line, train: DeadlockDetTrain, targets: List<Long>, memo: Memo): EmptyTurnBackTrip? =
        if (targets.isEmpty() || pickHash(2, 42, train.id, world.now.seconds) == 0L) null else trip(world, train, line.stops[0], targets[0], 42, true)

    override fun turnBackPullOut(world: World, line: Line, station: Long, soon: List<Long>, ready: List<Long>, memo: Memo): Move? =
        firstMove(world, line, 2, 43, station, soon.size.toLong(), ready.size.toLong())

    override fun turnBackLeads(world: World, line: Line, station: Long, memo: Memo): List<Long> =
        (0L until pickHash(3, 44, station, world.now.seconds)).map { pickHash(4_000, 45, it, station, world.now.seconds) }

    override fun emptyRunWaits(world: World, leaving: DeadlockDetTrain, line: Line, lead: Long, memo: Memo): Boolean =
        pickHash(5, 46, leaving.id, line.id, lead, world.now.seconds) == 0L
}

/** The answers of the ports, written out as the Swift harness wrote GameCore's. */
private object CurvesDepotsAnswers {
    private fun t(value: Long?): String = value?.toString() ?: "-"

    private fun t(value: Boolean): String = if (value) "1" else "0"

    private fun t(value: InterlockingTraversal): String = "${value.edge}${if (value.direction == FORWARD) "+" else "~"}"

    private fun t(value: EmptyRunPlatBerth): String = "${t(value.traversal)}@${value.offset}"

    private fun berths(value: List<EmptyRunPlatBerth>): String = value.joinToString(",") { t(it) }

    private fun berths(value: Set<EmptyRunPlatBerth>?): String =
        value?.let { "{" + berths(it.sortedWith(CurvesDepotsStandIns.berthOrder)) + "}" } ?: "-"

    private fun ids(value: Set<Long>): String = value.sorted().joinToString(",", "{", "}")

    private fun t(value: List<Long>): String = value.joinToString(",", "[", "]")

    private fun t(value: EmptyRunPlatPath?): String =
        value?.let { path -> "${path.traversals.joinToString(",") { t(it) }}|${t(path.end)}|${path.distance}" } ?: "-"

    private fun t(value: LongRange?): String = value?.let { "${it.first}..${it.last}" } ?: "-"

    private fun t(value: EmptyTurnBackTrip?): String {
        val run = value?.deadhead ?: return "-"
        return "${t(value.turnsFirst)}/${t(value.start.traversal)}@${value.start.offset}/${run.from}>${run.to}/${run.seconds}/${t(run.turnsBack)}/${run.onward}"
    }

    private fun t(value: Move?): String = value?.let { "${it.index}:${t(it.trip)}" } ?: "-"

    private fun t(value: DeadlockDetTrain?): String = value?.let { train ->
        "${train.id}:${t(train.isDeadheading)}:" + train.timetable.joinToString(",") { "${it.station}/${it.arrival.seconds}/${it.departure.seconds}" }
    } ?: "-"

    private fun t(value: SpacingRingHeldUp?): String = when (value?.why) {
        null -> "-"
        SpacingRingHold.BEHIND -> "${value.clear},${value.by},behind"
        SpacingRingHold.PASSING -> "${value.clear},${value.by},passing"
        SpacingRingHold.ONCOMING_ON_TRACK -> "${value.clear},${value.by},oncomingOnTrack"
        SpacingRingHold.ONCOMING_NEARER -> "${value.clear},${value.by},oncomingNearer"
    }

    // The curves.

    private fun coast(rng: CurvesDepotsRng): TrainPerformance.Coast? =
        if (rng.oneIn(2)) TrainPerformance.Coast(rng.range(0, 400), rng.range(-1, 1_000)) else null

    private fun t(curve: RunningCurveEngine.RunningCurve?, rng: CurvesDepotsRng): String {
        if (curve == null) return "-"
        val out = StringBuilder(
            listOf(
                curve.length, curve.duration, curve.acceleration, curve.braking, curve.coastDeceleration, curve.cruiseSpeed, curve.brakingSpeed,
                curve.accelerationTime, curve.cruiseTime, curve.coastTime, curve.brakingTime, curve.accelerationDistance, curve.cruiseDistance,
                curve.coastDistance,
            ).joinToString(","),
        )
        repeat(4) {
            val time = rng.range(-5, curve.duration + 5L)
            val distance = rng.range(-5, curve.length + 5L)
            out.append(";${curve.distance(time)},${curve.timeAtDistance(distance)}")
        }
        return out.toString()
    }

    private fun t(curve: LimitedRunningCurveEngine.LimitedRunningCurve?, rng: CurvesDepotsRng): String {
        if (curve == null) return "-"
        val out = StringBuilder("${curve.length},${curve.duration},${curve.phases.size}")
        for (it in curve.phases) out.append("|${it.start},${it.time},${it.distance},${it.elapsed},${it.speed},${it.rate}")
        repeat(4) {
            val time = rng.range(-5, curve.duration + 5L)
            val distance = rng.range(-5, curve.length + 5L)
            out.append(";${curve.distance(time)},${curve.timeAtDistance(distance)},${curve.speed(time)}")
        }
        return out.toString()
    }

    private fun limits(rng: CurvesDepotsRng, length: Long): List<TrackSpeedLimit> = List(rng.int(5).toInt()) {
        val start = rng.range(0, maxOf(1L, length))
        val size = rng.range(1, maxOf(1L, length / 3L + 1L))
        TrackSpeedLimit(start, start + size, rng.of(5L, 15L, 25L, 45L, 60L, 75L, 90L, 110L, 130L, 180L, 250L, 320L))
    }.sortedWith(compareBy({ it.start }, { it.end }, { it.speed }))

    fun curves(emit: (String) -> Unit) {
        val rng = CurvesDepotsRng(2_191)
        for (round in 0 until 6_000) {
            val length = rng.of(
                rng.range(1, 200), rng.range(1, 20_000), rng.range(1, 400_000), rng.range(1, 4_000_000), rng.range(1, 60_000_000),
                rng.range(-2, 2), (1L shl 40) + rng.range(-2, 2),
            )
            val performance = if (rng.oneIn(3)) {
                rng.of(TrainPerformance.STANDARD, TrainPerformance(3_000, 3_500, 110), TrainPerformance(2_600, 2_700, 320))
            } else {
                TrainPerformance(
                    rng.range(1, 6_000), rng.range(1, 6_000), rng.range(1, 400),
                    if (rng.oneIn(3)) rng.range(1, 9_000) else null, if (rng.oneIn(3)) rng.range(1, 9_000) else null, coast(rng),
                )
            }
            val least = RunningCurveEngine.leastSeconds(length, performance)
            val limits = limits(rng, minOf(length, 1L shl 24))
            val base = (least ?: 100L) * 1_000L
            val duration = rng.of(
                base, base + rng.range(0, 5_000), base + base / 10L, base * 2L, base - rng.range(1, 3_000), rng.range(-3, 10_000),
                (1L shl 32) + rng.range(-2, 2),
            )
            val out = StringBuilder("$round ${t(least)} ")
            out.append(t(RunningCurveEngine.curve(length, duration, performance), rng)).append(" # ")
            val coast = coast(rng)
            out.append(t(RunningCurveEngine.curve(length, duration, performance.acceleration, performance.braking, performance.topSpeed, coast), rng))
            out.append(" # ").append(t(LimitedRunningCurveEngine.curve(length, duration, performance, limits), rng))
            out.append(" # ${t(LimitedRunningCurveEngine.leastSeconds(length, performance, limits))}")
            out.append(" ${t(LimitedRunningCurveEngine.fastest(length, performance, limits))}")
            val seconds = LimitedRunningCurveEngine.runLeastSeconds(length, performance, limits)
            out.append(" # ${t(seconds)}")
            if (seconds != null) {
                val given = seconds * 1_000L + rng.of(0L, 0L, rng.range(0, 60_000), rng.range(-3_000, 0))
                out.append(" ${t(LimitedRunningCurveEngine.fits(length, given, performance, limits))}")
                val curve = LimitedRunningCurveEngine.runCurve(length, given, performance, limits)
                when (curve) {
                    null -> out.append(" -")
                    is RunCurve.Plain -> out.append(" P ").append(t(curve.curve, rng))
                    is RunCurve.Limited -> out.append(" L ").append(t(curve.curve, rng))
                }
                if (curve != null) repeat(3) { out.append(";${curve.distance(rng.range(-5, given + 5L))},${curve.timeAtDistance(rng.range(-5, length + 5L))}") }
            }
            emit(out.toString())
        }
    }

    // What asks nothing of other files.

    fun plain(rounds: IntRange, emit: (String) -> Unit) {
        for (round in rounds) {
            val rng = CurvesDepotsRng(1_000_000L + round)
            val which = rng.int(2).toInt()
            val world = CurvesDepotsWorlds.world(rng, which)
            emit("== $round $which ${world.now.seconds} ${world.trains.size}")
            plain(world, CurvesDepotsWorlds.nets[which], rng, emit)
        }
    }

    private fun plain(world: World, net: CurvesDepotsNet, rng: CurvesDepotsRng, emit: (String) -> Unit) {
        val memo = Memo()
        val now = world.now.seconds
        for (line in world.lines) {
            val streams = line.dispatchStreams.map { "\"${DepotEngine.runningTrains(world, line, it)}/${line.trainsOf(it)}\"" }
            val out = StringBuilder("line ${line.id} ${world.lines.size} $streams")
            for (station in (line.stops + line.depots).toSortedSet()) {
                out.append(" $station:").append(t(RunDepotEngine.pendingRunStarts(world, line, station)))
                for (way in RunDepotEngine.runWays(line)) {
                    out.append(t(RunDepotEngine.pendingRunStarts(world, line, station, way, memo)))
                    out.append(t(RunDepotEngine.countsSurplus(line, station, way, world.blockSections)))
                }
                out.append(t(RunDepotEngine.endIsFull(world, station, line)))
                out.append(t(RunDepotEngine.depotFeedsAlone(world, station, line, now + rng.range(0, 7_200))))
            }
            emit(out.toString())
        }
        for (station in net.stations.map { it.id }) emit(station(world, net, station, rng, memo))
        val index = RunSpacingEngine.spacingIndex(world)
        emit(
            "index " + index.toSortedMap().entries.joinToString(" ") { "${it.key}:${it.value}" } +
                " ${ids(RunSpacingEngine.standingEdges(world))} ${ids(RunSpacingEngine.movingEdges(world))} ${DepotEngine.depotSidingCount(world)}",
        )
        for (train in world.trains) emit(train(world, net, train, index, rng, memo))
        for (second in longArrayOf(0L, 17L)) {
            val allowances = RunSpacingEngine.assessSpacing(world, GameTime(now / 60L * 60L + second), CurvesDepotsStandIns)
            emit("spacing " + allowances.toSortedMap().entries.joinToString(" ") { (id, it) -> "$id:${it.left},${it.stop},${it.cycle}" })
        }
        val numbers = StringBuilder("numbers")
        repeat(4) {
            val starts = List(rng.int(6).toInt()) { now + rng.range(-3_000, 9_000) }
            val ready = List(rng.int(6).toInt()) { now + rng.range(-3_000, 9_000) }.sorted()
            numbers.append(" ${RunDepotEngine.runsWithoutTrains(starts, ready)},${t(RunDepotEngine.firstRunWithoutTrain(starts, ready))}")
            numbers.append(",${TandemDepotEngine.stablingSlots(rng.range(0, 60_000), rng.range(-2, 12_000))}")
            numbers.append(",${DepotEngine.lead(EmptyTurnBackDeadheadRun(1L, 2L, rng.range(0, 5_000), false, rng.range(0, 100)))}")
            val time = GameTime(rng.of(now, Long.MAX_VALUE - 50L, Long.MIN_VALUE + 50L))
            numbers.append(",${t(DepotEngine.timePlusMinutes(time, rng.of(1L, -1L, 1L shl 60))?.seconds)}")
            numbers.append(",${DepotEngine.minutes(GameTime(rng.of(now, Long.MIN_VALUE + 5L)), GameTime(now + rng.range(0, 400)))}")
        }
        emit(numbers.toString())
    }

    private fun station(world: World, net: CurvesDepotsNet, station: Long, rng: CurvesDepotsRng, memo: Memo): String {
        val out = StringBuilder("station $station")
        for (length in longArrayOf(0L, 3_072L, 9_216L, 12_288L)) {
            out.append(" ${TandemDepotEngine.depotStablingCapacity(world, station, length)}")
            out.append(t(TandemDepotEngine.hasTandemSidings(world, station, length))).append(t(DepotEngine.depotFits(world, station, length)))
            for (slot in TandemDepotEngine.depotStablingSlots(world, station, length)) {
                val way = if (slot.direction == FORWARD) "+" else "~"
                out.append("(${slot.edge},$way,${slot.number},${slot.start},${slot.end},${slot.headOffset(net.length(slot.edge))})")
            }
            out.append(berths(TandemDepotEngine.tandemBerths(world, station, length)))
        }
        val use = TandemDepotEngine.depotUse(world, station, rng.range(0, 6))
        out.append(" ${use.unrouted}")
        out.append(
            use.sidings.toSortedMap().entries.joinToString(" ") { (edge, siding) ->
                "$edge:${t(siding.busy)}:" + siding.standing.joinToString(",") { "${it.train}=${t(it.range)}" }
            },
        )
        out.append(" ${ids(RunSpacingEngine.callingPlatforms(world, station))}")
        out.append(" ${ids(DepotEngine.sidings(world, rng.pick(net.network.track.edges).id, memo))}")
        return out.toString()
    }

    private fun train(
        world: World,
        net: CurvesDepotsNet,
        train: DeadlockDetTrain,
        index: Map<Long, List<Long>>,
        rng: CurvesDepotsRng,
        memo: Memo,
    ): String {
        val now = world.now.seconds
        val depots = world.stations.filter { it.isDepot }.map { it.id }
        val out = StringBuilder("train ${train.id} ${t(world.lateness(train.id))} ${world.stationsStoppedAt(train.id)} ")
        out.append(t(DepotEngine.standsInADepot(world, train))).append(t(RunSpacingEngine.waitsForPlatform(world, train, memo, CurvesDepotsYards)))
        out.append(" ${RunSpacingEngine.lookahead(world, train).size}")
        for (line in world.lines) out.append(t(DepotEngine.isInDepot(world, train, line))).append(t(DepotEngine.isPullingIn(train, line)))
        for (edge in net.network.track.edges.map { it.id }) {
            TandemDepotEngine.standingRange(world, train, edge)?.let { out.append(" s$edge=${t(it)}") }
            TandemDepotEngine.endingRange(world, train, edge)?.let { out.append(" e$edge=${t(it)}") }
        }
        for (depot in depots) {
            out.append(" b").append(t(TandemDepotEngine.isBoxedIn(world, train, depot, false)))
            out.append(t(TandemDepotEngine.isBoxedIn(world, train, depot, true))).append(t(RunDepotEngine.cameOutOfDepot(world, train, depot)))
        }
        val station = rng.pick(world.stations).id
        out.append(" l${t(DepotEngine.runLeaving(world, train, station, now + rng.of(0L, rng.range(0, 3_000)), memo, CurvesDepotsYards))}")
        for (depot in depots) {
            if (!TandemDepotEngine.hasTandemSidings(world, depot, train.length)) continue
            val free = TandemDepotEngine.tandemBerths(world, depot, train)
            out.append(" t${berths(free.empty)}/${berths(free.behind)}/${free.left}")
        }
        if (train.timetable.isNotEmpty()) {
            val stop = rng.int(train.timetable.size.toLong()).toInt()
            val times = DepotEngine.platformTimes(world, train, stop, 0L, memo, CurvesDepotsYards)
            out.append(" p${times.from},${times.until}")
            val at = if (rng.oneIn(2)) train.timetable[stop].station else station
            DepotEngine.platformWaits(world, at, train, times, memo, CurvesDepotsYards)
                ?.let { waits -> out.append(" w" + waits.toSortedMap().entries.joinToString(",") { "${it.key}=${it.value}" }) }
        }
        for (distance in listOf(1L, rng.range(1, 60_000), rng.range(1, 2_000_000))) {
            for (near in listOf(null, index)) out.append(" h${t(RunSpacingEngine.heldUp(world, train, distance, CurvesDepotsStandIns, near))}")
        }
        val other = rng.pick(world.trains)
        if (other.id != train.id) {
            out.append(" x").append(t(DepotEngine.comesPast(world, train, other)))
            out.append(t(RunSpacingEngine.catches(world, train, rng.range(0, 50_000), other, rng.range(0, 4_000_000))))
            out.append(t(TandemDepotEngine.stablesWith(world, train.id, other.id)))
        }
        val run = train.times?.run
        val curve = run?.let { RunSpacingEngine.curve(it, train.performance) }
        if (run != null && curve != null) {
            repeat(3) {
                val covered = rng.range(-5, run.length + 5L)
                out.append(" d${t(RunSpacingEngine.runDelay(run, curve, covered, GameTime(run.start.seconds + rng.range(-5, run.seconds + 100L))))}")
            }
        }
        val traversal = train.position?.traversal ?: return out.toString()
        out.append(" y${ids(RunSpacingEngine.platformTrack(world, traversal.edge, memo))}")
        out.append(t(RunSpacingEngine.trainLeavingTowards(world, train, listOf(traversal) + world.pathAhead(train), memo)))
        return out.toString()
    }

    // What asks other files, answered by the stand-ins.

    fun orchestrated(rounds: IntRange, isCrowded: Boolean, emit: (String) -> Unit) {
        for (round in rounds) {
            val rng = CurvesDepotsRng((if (isCrowded) 9_000_000L else 7_000_000L) + round)
            val which = if (!isCrowded) rng.int(2).toInt() else if (rng.oneIn(2)) 3 else 2
            val net = CurvesDepotsWorlds.nets[which]
            val world = if (isCrowded) CurvesDepotsWorlds.crowd(rng, which) else CurvesDepotsWorlds.world(rng, which)
            emit("== $round $which ${world.now.seconds} ${world.trains.size}")
            orchestrated(world, net, rng, emit)
        }
    }

    private fun t(value: RunDepotEngine.LineMove?): String = value?.let { "${it.index}/${it.line.id}/${t(it.trip)}" } ?: "-"

    private fun orchestrated(world: World, net: CurvesDepotsNet, rng: CurvesDepotsRng, emit: (String) -> Unit) {
        val memo = Memo()
        val context = CurvesDepotsStandIns
        emit(
            "way ${ids(RunDepotEngine.trainsInTheWay(world, memo, context))} " +
                RunDepotEngine.heldRunDepartures(world, memo, context).joinToString(" ") { held ->
                    "${held.train}:" + held.needs.map { (it as LoopCrossingResource.Node).node }.sorted().joinToString(",")
                },
        )
        for (line in world.lines) {
            val out = StringBuilder("line ${line.id} ${RunDepotEngine.runDepotEntryCandidates(world, line, memo, context)}")
            out.append(" in ${t(RunDepotEngine.runTrainEnteringDepot(world, line, memo, context))}")
            out.append(" out ${t(RunDepotEngine.runTrainLeavingDepot(world, line, memo, context))}")
            out.append(" move ${t(RunDepotEngine.runDepotMove(world, line, memo, context))}")
            out.append(" ${t(RunDepotEngine.minutesUntilRunDepotMove(world, line, memo, context))}")
            for (stream in line.dispatchStreams) {
                out.append(" s${stream.service} ${t(DepotEngine.trainLeavingDepot(world, line, stream, memo, context))}")
                out.append(" ${t(DepotEngine.trainEnteringDepot(world, line, stream, memo, context))}")
                out.append(" ${DepotEngine.depotEntryCandidates(world, line, stream, memo, context)}")
                out.append(" ${t(DepotEngine.minutesUntilDepotMove(world, line, stream, memo, context))}")
            }
            val train = rng.pick(world.trains)
            for (station in line.stops.toSortedSet()) {
                out.append(" @$station")
                for (way in RunDepotEngine.runWays(line)) {
                    out.append(" ${t(RunDepotEngine.runPullOut(world, line, station, way, memo, context))}")
                    out.append(" ${t(RunDepotEngine.runTrainsReady(world, line, station, way, memo, context))}")
                    if (way != null) out.append(berths(DepotEngine.ringBerths(world, station, way, line, train.length, memo, context)))
                }
                out.append(" ${RunDepotEngine.dawnRunsKept(world, line, station, train, memo, context)}")
                out.append(DepotEngine.ringPullOutWay(world, line, station, memo, context)?.let { if (it == INNER) "i" else "o" } ?: "-")
                out.append(" ${RunDepotEngine.endsWithRoom(world, line, station, train, memo, context)}")
            }
            emit(out.toString())
        }
        emit("clear ${t(RunDepotEngine.depotRunClearing(world, memo, context))}")
        repeat(2) {
            val stuck = world.trains.filter { rng.oneIn(3).also { found -> if (found) rng.oneIn(2) } }.associateBy { it.id }
            emit("end ${t(RunDepotEngine.runTrainToAnotherEnd(world, stuck, memo, context))}")
        }
        val standing = RunSpacingEngine.standingEdges(world)
        val moving = RunSpacingEngine.movingEdges(world)
        for (index in world.trains.indices) emit(orchestrated(world, net, index, standing, moving, rng, memo))
    }

    private fun orchestrated(
        world: World,
        net: CurvesDepotsNet,
        index: Int,
        standing: Set<Long>,
        moving: Set<Long>,
        rng: CurvesDepotsRng,
        memo: Memo,
    ): String {
        val context = CurvesDepotsStandIns
        val now = world.now.seconds
        val train = world.trains[index]
        val out = StringBuilder("train ${train.id}")
        val station = rng.pick(world.stations).id
        val depot = net.platforms.first { world.isDepot(it.station) }.station
        out.append(" ${RunDepotEngine.freeEndBerths(world, station, train, memo, context).let { berths(it) }}")
        out.append(t(RunDepotEngine.endHasRoom(world, station, train, memo, context)))
        out.append(" ${berths(DepotEngine.freeDepotBerths(world, depot, train, memo, context))}")
        out.append(t(DepotEngine.depotHasRoom(world, depot, train, memo, context)))
        for (line in world.lines) {
            val targets = if (rng.oneIn(2)) line.stops else line.depots
            val way = rng.of(null, INNER, OUTER)
            val turning = rng.of(null, null, true, false)
            out.append(" r${t(DepotEngine.emptyRun(world, line, train, targets, way, turning, memo, context))}")
            val start = now + rng.range(-100, 3_000)
            out.append(" ${t(RunDepotEngine.depotIsNear(world, train, line, memo, context))}")
            out.append(t(RunDepotEngine.leavesBeforeBack(world, train, line, start, memo, context)))
            if (!line.hasRuns) continue
            val at = rng.pick(line.stops)
            val first = RunDepotEngine.pendingRunStarts(world, line, at).minOrNull() ?: start
            out.append(t(RunDepotEngine.leavesBeforeIn(world, train, line, at, if (line.isRing) INNER else null, first, memo, context)))
            out.append(" ${t(RunDepotEngine.otherDepotRun(world, line, train, depot, memo, context))}")
            if (line.depots.isNotEmpty()) {
                out.append(" n" + (RunDepotEngine.runDepotEntry(world, line, index, memo, context)?.let { t(it.trip) + t(it.leaving) } ?: "-"))
            }
        }
        out.append(" ${t(RunDepotEngine.trackWanted(world, train, now + rng.range(0, 2_000), memo, context))}")
        val other = rng.pick(world.trains)
        out.append(t(RunDepotEngine.pullOutLeavesBefore(world, train, other, memo, context)))
        val position = train.position
        if (position != null) {
            out.append(" i${t(DepotEngine.pathIntoDepot(world, depot, position, train, memo, context))}")
            val nearest = context.path(world, position, station, train.length, null, true, null, memo)
            if (nearest != null) {
                val kept = DepotEngine.pathOutOfDepot(world, depot, station, position, train, nearest, memo, context)
                out.append(" o" + (kept?.let { t(it.path) + ids(it.standing) } ?: "-"))
                if (train.timetable.isNotEmpty()) {
                    val stop = rng.int(train.timetable.size.toLong()).toInt()
                    val allowed = if (rng.oneIn(5)) net.platforms.filter { it.station == station }.map { it.edge }.drop(1).toSet() else null
                    out.append(" f${t(RunSpacingEngine.freePlatformPath(world, nearest, position, station, train, stop, 0L, allowed, memo, context))}")
                }
            }
        }
        out.append(" g${t(RunSpacingEngine.freePlatformOnTheWay(world, train, standing, moving, memo, context))}")
        // As one sent out of a depot, for the berths it runs to.
        val line = world.lines.firstOrNull { train.id in it.trains } ?: return out.toString()
        val isDeadheading = !rng.oneIn(6)
        val from = if (rng.oneIn(6)) station else depot
        val to = rng.pick(line.stops)
        val sent = train.copy(
            isDeadheading = isDeadheading,
            timetable = listOf(
                EmptyRunPlatScheduledStop(from, world.now, world.now),
                EmptyRunPlatScheduledStop(to, GameTime(now + rng.range(0, 1_500)), GameTime(now + 1_500L)),
            ),
        )
        for (call in line.stops.toSortedSet()) {
            out.append(" c${berths(RunDepotEngine.pullOutBerths(world, sent, 0, call, memo, context))}")
            out.append(berths(RunDepotEngine.intermediatePullOutBerths(world, sent, 0, call, memo, context)))
            out.append(berths(DepotEngine.ringPullOutBerths(world, sent, 0, call, memo, context)))
        }
        out.append(t(RunDepotEngine.pullOutLeavesBefore(world, sent, other, memo, context)))
        return out.toString()
    }
}

internal object CurvesDepotsDump {
    fun run(what: String, rounds: IntRange, emit: (String) -> Unit) = when (what) {
        "curves" -> CurvesDepotsAnswers.curves(emit)
        "plain" -> CurvesDepotsAnswers.plain(rounds, emit)
        else -> CurvesDepotsAnswers.orchestrated(rounds, what == "crowded", emit)
    }
}

/**
 * Decision 2191: the ports of six files of `Sources/GameCore/Railway/`
 * ([RunningCurveEngine], [LimitedRunningCurveEngine], [DepotEngine],
 * [TandemDepotEngine], [RunDepotEngine], [RunSpacingEngine]) answer as GameCore
 * does.
 *
 * The four golden sweeps are what GameCore, compiled with Swift 6.4.4, printed
 * for the same draws of the same generator. `curves` and `plain` ran it
 * unmodified. `mocked` and `crowded` ran the six files unmodified, with the
 * rules they ask of other files (the paths, the reservations, the dispatch, the
 * yard of a depot) answered by [CurvesDepotsStandIns] on both sides.
 */
class CurvesAndDepotsEnginesTest {
    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    /** Checks the number and the SHA-256 of the lines [what] prints for [rounds]. */
    private fun assertGolden(lines: Int, sha: String, what: String, vararg rounds: IntRange) {
        val digest = MessageDigest.getInstance("SHA-256")
        var count = 0
        for (range in rounds) {
            CurvesDepotsDump.run(what, range) { line ->
                count += 1
                digest.update(line.encodeToByteArray())
                digest.update('\n'.code.toByte())
            }
        }
        assertEquals(lines, count)
        assertEquals(sha, digest.digest().joinToString("") { "%02x".format(it) })
    }

    @Test
    fun theSwiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "LimitedRunningCurve.swift" to "046081f0f1ea1f344e5987d2574be6db136882d74de391b43e69bf687c2e03b9",
            "RunningCurve.swift" to "3bc8954e908dca03fa85a1f483089d676a1670f592fc9dc64d699a46d2c577c3",
            "Depot.swift" to "bb83c78a98b2f928705dd97e7b6f39206260de603c314c63ace0a1be1dfb89c2",
            "TandemDepot.swift" to "eeb8998036688398311d370cfca0ba6303c9b248c0a89aa45f3c234d9d7c776a",
            "RunDepot.swift" to "1983ad8f62d7c51e69945b6aef87bab9278ff7a4047045d8fa46b8d8f34a3ec3",
            "RunSpacing.swift" to "bcad92566e7d8fc36a90aac07b14b16edbaf0ca3fc9a09585d0a1b2eb6f40428",
        )
        for ((file, sha) in locks) {
            val source = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$file").readText()
            assertEquals(file, sha, sha256(source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")))
        }
    }

    @Test
    fun theConstantsAreGameCores() {
        assertEquals(1_099_511_627_776L, RunningCurveEngine.MAXIMUM_LENGTH)
        assertEquals(4_294_967_296L, RunningCurveEngine.MAXIMUM_DURATION)
        assertEquals(1_048_576L, RunningCurveEngine.MAXIMUM_RATE)
        assertEquals(4_294_967L, RunningCurveEngine.MAXIMUM_SECONDS)
        assertEquals(56_250_000L, RunningCurveEngine.INVERSE_ACCELERATION)
        assertEquals(16_384_000L, RunningCurveEngine.RATIO_DENOMINATOR)
        assertEquals(2_000L, LimitedRunningCurveEngine.MAXIMUM_SPEED)
        assertEquals(56_250_000L, LimitedRunningCurveEngine.INVERSE_RATE)
        assertEquals(45L, LimitedRunningCurveEngine.APPROACH_SPEED_PERCENT)
        assertEquals(4L, LimitedRunningCurveEngine.APPROACH_SHARE)
        assertEquals(960_000L, LimitedRunningCurveEngine.APPROACH_MINIMUM_LENGTH)
        assertEquals(120L, LimitedRunningCurveEngine.APPROACH_MINIMUM_TOP_SPEED)
        assertEquals(180L, DepotEngine.PLATFORM_CLEARANCE)
        assertEquals(300L, DepotEngine.DEPOT_LEAVING)
        assertEquals(2L, DepotEngine.WAITING_LEAD)
        assertEquals(Money(120_000L), DepotEngine.DEPOT_SIDING_DAILY_FEE)
        assertEquals(2_048L, TandemDepotEngine.TANDEM_GAP)
        assertEquals(7_200L, RunDepotEngine.RUN_DEPOT_LOOKAHEAD)
        assertEquals(3_600L, RunDepotEngine.RUN_DEPOT_SURPLUS_LOOKAHEAD)
        assertEquals(1_200L, RunDepotEngine.DAWN_KEEP_DEPOT_RUN)
        assertEquals(8L, RunDepotEngine.FAR_DEPOT_LEAD)
        assertEquals(600L, RunDepotEngine.PULL_OUT_CLEARS_FOLLOWER)
        assertEquals(32, RunSpacingEngine.ONCOMING_LOOKAHEAD)
        assertEquals(1_280_000L, RunSpacingEngine.ONCOMING_REACH)
        assertEquals(3_840_000L, RunSpacingEngine.OVERTAKE_REACH)
        assertEquals(64_000L, RunSpacingEngine.PLATFORM_APPROACH)
        assertEquals(900L, RunSpacingEngine.PLATFORM_HOLD)
    }

    @Test
    fun noEngineComputesInFloatingPointOrAsksTheDevice() {
        val names = listOf("RunningCurve", "LimitedRunningCurve", "Depot", "TandemDepot", "RunDepot", "RunSpacing")
        for (name in names) {
            val path = "Android/app/src/main/kotlin/io/github/a91453/railwaygame/${name}Engine.kt"
            var code = StringsAndWiringTestSources.repositoryFile(path).readText()
                .replace(Regex("/\\*.*?\\*/", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("//.*"), "")
            if (name == "RunSpacing") {
                // GameCore works `catches(_:at:by:from:)` and `isPassedAtItsNextCall(_:at:by:from:)` out in `Double`, and them alone.
                val start = code.indexOf("fun catches(")
                val end = code.indexOf("fun clearAhead(")
                assertTrue(start in 0 until end)
                code = code.removeRange(start, end)
            }
            assertNull(name, Regex("\\b(Float|Double|toFloat|toDouble|sqrt|BreakIterator|Locale|java\\.time|java\\.text|System)\\b").find(code)?.value)
        }
    }

    // GameCore's answers

    @Test
    fun theCurvesAreGameCores() =
        assertGolden(6_000, "b165c55350d0d261c57dc57d440d00af4ad2e12344c570d34106f7c070e2945d", "curves", 0 until 6_000)

    @Test
    fun theDepotsAndTheSpacingAreGameCores() =
        // Decision 2606: 814 lines, each where `runLeaving`, and the platform times and waits worked out from it, know a
        // full depot, or where `assessSpacing` passes a train without a service. IdleTrainsAndFullDepotsParityTest checks
        // both rules against answers GameCore itself printed.
        assertGolden(28_484, "df99d1938fb35ffe0bbccb519b5d7f8a4889f98cc86adb4f5c7645267d4b5add", "plain", 0 until 1_500)

    @Test
    fun theDepotMovesAreGameCoresGivenTheSameAnswersFromOtherFiles() =
        // Decision 2576: `otherDepotRun` and `makingWay` now overflow to another depot with room when traffic control is off.
        // Decision 2606: and 2 lines, where `makingWay` asks `runLeaving` of a train whose depots are full.
        assertGolden(20_135, "bbd8f07cc5202922d3967fc26bc94bb412dee2d627db7b70021f007b332cc591", "mocked", 0 until 1_500)

    @Test
    fun theMovesOfCrowdedDepotsAreGameCoresGivenTheSameAnswersFromOtherFiles() = assertGolden(
        // Decision 2576: `otherDepotRun` and `makingWay` now overflow to another depot with room when traffic control is off.
        20_296, "a0166fb9a9e733b172cebe5858cddd8751d3f47e966b5a62f364d5a2a5df0982", "crowded",
        0 until 1_500,
        // The one draw of some 40,000 in which a train without a service clears the way of another's depot run.
        22_570 until 22_590,
    )

    // The curves

    @Test
    fun theCurvesAgreeWithTheSolverOfDecision2180() {
        val rng = CurvesDepotsRng(2_180)
        var built = 0
        repeat(2_000) {
            val length = rng.range(1, 3_000_000)
            val performance = TrainPerformance(rng.range(200, 5_000), rng.range(200, 5_000), rng.range(20, 320))
            val other = performance.toRollingStockPerformance()
            val least = RunningCurveEngine.leastSeconds(length, performance)
            assertEquals(ServiceRunRunningCurve.leastSeconds(length, other), least)
            val duration = ((least ?: 60L) + rng.range(-2, 200)) * 1_000L
            val mine = RunningCurveEngine.curve(length, duration, performance)
            val theirs = ServiceRunRunningCurve.of(length, duration, other)
            assertEquals(theirs == null, mine == null)
            if (mine == null || theirs == null) return@repeat
            built += 1
            repeat(4) {
                val time = rng.range(-5, duration + 5L)
                val distance = rng.range(-5, length + 5L)
                assertEquals(theirs.distance(time), mine.distance(time))
                assertEquals(theirs.time(distance), mine.timeAtDistance(distance))
            }
        }
        assertTrue(built > 1_500)
    }

    @Test
    fun aCurveStartsAndEndsAtItsStops() {
        val least = RunningCurveEngine.leastSeconds(1_000_000L, TrainPerformance.STANDARD)!!
        assertNull(RunningCurveEngine.curve(1_000_000L, (least - 1L) * 1_000L, TrainPerformance.STANDARD))
        val curve = RunningCurveEngine.curve(1_000_000L, least * 1_000L, TrainPerformance.STANDARD)!!
        assertEquals(0L, curve.distance(0L))
        assertEquals(1_000_000L, curve.distance(least * 1_000L))
        assertEquals(0L, curve.distance(-1L))
        assertEquals(1_000_000L, curve.distance(Long.MAX_VALUE))
        val times = (0L..least).map { curve.distance(it * 1_000L) }
        assertEquals(times.sorted(), times)
        assertNull(RunningCurveEngine.curve(0L, 60_000L, TrainPerformance.STANDARD))
        assertNull(RunningCurveEngine.leastSeconds(RunningCurveEngine.MAXIMUM_LENGTH + 1L, TrainPerformance.STANDARD))
    }

    /**
     * As GameCore answers (Swift 6.4.4): past the longest duration there is no
     * curve, though under limits `fits` still says there is one, until the
     * shift runs out of bits.
     */
    @Test
    fun underLimitsFitsDoesNotKnowTheLongestDuration() {
        val limits = listOf(TrackSpeedLimit(0L, 500_000L, 60L))
        val asked = listOf(100_000L, 1L shl 32, (1L shl 32) + 1L, 1L shl 40, 1L shl 47, 1L shl 48, Long.MAX_VALUE)
        fun answers(under: List<TrackSpeedLimit>) = asked.map {
            LimitedRunningCurveEngine.fits(1_000_000L, it, TrainPerformance.STANDARD, under) to
                (LimitedRunningCurveEngine.runCurve(1_000_000L, it, TrainPerformance.STANDARD, under) != null)
        }
        assertEquals(
            listOf(false to false, true to true, true to false, true to false, false to false, false to false, false to false),
            answers(limits),
        )
        assertEquals(
            listOf(false to false, true to true, false to false, false to false, false to false, false to false, false to false),
            answers(emptyList()),
        )
    }

    @Test
    fun onlyAFastTrainOnALongRunComesUpSlowlyToItsStop() {
        val fast = TrainPerformance(3_000L, 3_500L, 300L)
        val length = LimitedRunningCurveEngine.APPROACH_MINIMUM_LENGTH * 2L
        val least = LimitedRunningCurveEngine.runLeastSeconds(length, fast, emptyList())!!
        val approach = LimitedRunningCurveEngine.approach(length, (least + 60L) * 1_000L, fast, emptyList())!!
        assertEquals(135L, approach.speed)
        assertEquals(length, approach.end)
        assertTrue(length - approach.start <= length / LimitedRunningCurveEngine.APPROACH_SHARE)
        assertNull(LimitedRunningCurveEngine.approach(length, least * 1_000L, fast, emptyList()))
        assertNull(LimitedRunningCurveEngine.approach(length, (least + 60L) * 1_000L, fast.copy(topSpeed = 119L), emptyList()))
        assertNull(LimitedRunningCurveEngine.approach(LimitedRunningCurveEngine.APPROACH_MINIMUM_LENGTH - 1L, 3_600_000L, fast, emptyList()))
    }

    // The depots

    /** The spine: station 2 is a depot, whose edge 6 has a platform from 6,000 to 44,000 of its 45,000. */
    private val spine = CurvesDepotsWorlds.nets[0]

    private fun stabled(id: Long, offset: Long, length: Long = 9_216L) = DeadlockDetTrain(
        id, length, EmptyRunPlatPosition(InterlockingTraversal(6L, FORWARD), offset), movementRate = 64_000L, movementEnd = offset,
    )

    private fun spineWorld(vararg trains: DeadlockDetTrain) = World(spine.network, spine.stations, trains = trains.toList())

    @Test
    fun trainsStandOneBehindAnotherOnALongSiding() {
        assertEquals(1, TandemDepotEngine.stablingSlots(9_216L, 9_216L))
        assertEquals(1, TandemDepotEngine.stablingSlots(20_479L, 9_216L))
        assertEquals(2, TandemDepotEngine.stablingSlots(20_480L, 9_216L))
        assertEquals(0, TandemDepotEngine.stablingSlots(9_215L, 9_216L))
        val world = spineWorld(stabled(1L, 44_000L), stabled(2L, 44_000L - 9_216L - 2_048L))
        assertTrue(TandemDepotEngine.hasTandemSidings(world, 2L, 9_216L))
        assertEquals(34_784L..44_000L, TandemDepotEngine.standingRange(world, world.trains[0], 6L))
        assertEquals(23_520L..32_736L, TandemDepotEngine.standingRange(world, world.trains[1], 6L))
        // Only trains sent out for the same runs do: two of one line's service, not one of another line, or of none.
        fun line(id: Long, vararg trains: Long) = Line(EmptyRunPlatLine(id, listOf(1L, 3L), trains = trains.toList()))
        assertFalse(TandemDepotEngine.stablesWith(world, 1L, 2L))
        assertFalse(TandemDepotEngine.stablesWith(world.copy(lines = listOf(line(1L, 1L), line(2L, 2L))), 1L, 2L))
        assertTrue(TandemDepotEngine.stablesWith(world.copy(lines = listOf(line(1L, 1L, 2L))), 1L, 2L))
    }

    @Test
    fun aTrainBehindAnotherIsBoxedInOnlyTheWayTheOtherStands() {
        val front = stabled(1L, 44_000L)
        val rear = stabled(2L, 44_000L - 9_216L - 2_048L)
        val world = spineWorld(front, rear)
        assertFalse(TandemDepotEngine.isBoxedIn(world, front, 2L, turned = false))
        assertTrue(TandemDepotEngine.isBoxedIn(world, front, 2L, turned = true))
        assertTrue(TandemDepotEngine.isBoxedIn(world, rear, 2L, turned = false))
        assertFalse(TandemDepotEngine.isBoxedIn(world, rear, 2L, turned = true))
        assertFalse(TandemDepotEngine.isBoxedIn(world, rear, 5L, turned = false))
        assertFalse(TandemDepotEngine.isBoxedIn(spineWorld(rear), rear, 2L, turned = false))
    }

    /** The early way out no sweep takes: every one of their worlds has a depot. */
    @Test
    fun aWorldWithoutADepotHasNoSidings() {
        val without = World(spine.network, spine.stations.map { it.copy(isDepot = false) })
        assertEquals(emptySet<Long>(), DepotEngine.sidings(without, 9L, Memo()))
        assertEquals(0L, DepotEngine.depotSidingCount(without))
        val with = spineWorld()
        assertEquals(setOf(6L, 7L, 8L, 27L, 28L), DepotEngine.sidings(with, 9L, Memo()))
        assertEquals(setOf(27L, 28L), DepotEngine.sidings(with, 6L, Memo()))
        assertEquals(5L, DepotEngine.depotSidingCount(with))
    }

    @Test
    fun theRunsNoReadyTrainIsThereForAreCounted() {
        assertEquals(0, RunDepotEngine.runsWithoutTrains(listOf(300L, 100L), listOf(50L, 200L)))
        assertEquals(1, RunDepotEngine.runsWithoutTrains(listOf(300L, 100L), listOf(150L, 200L)))
        assertEquals(100L, RunDepotEngine.firstRunWithoutTrain(listOf(300L, 100L), listOf(150L, 200L)))
        assertNull(RunDepotEngine.firstRunWithoutTrain(emptyList(), emptyList()))
    }

    @Test
    fun timesAtTheEdgeOfTheClockAreGameCores() {
        assertNull(DepotEngine.timePlusMinutes(GameTime(Long.MAX_VALUE - 50L), 1L))
        assertNull(DepotEngine.timePlusMinutes(GameTime.ZERO, 1L shl 60))
        assertEquals(GameTime(-60L), DepotEngine.timePlusMinutes(GameTime.ZERO, -1L))
        val stop = EmptyRunPlatScheduledStop(1L, GameTime(Long.MIN_VALUE), GameTime(Long.MIN_VALUE))
        val late = stabled(1L, 44_000L).copy(timetable = listOf(stop), timetablePeriod = null)
        assertEquals(1L, RunSpacingEngine.secondsToScheduledArrival(spineWorld(late).copy(now = GameTime(5L)), late, 0, 0L))
        // GameCore stops the game where a sum it does not guard overflows; the port throws.
        val far = List(33) { 18L }.plus(9L)
        val world = spineWorld().let { world ->
            val edges = spine.network.track.edges.map { if (it.id == 18L) it.copy(length = Long.MAX_VALUE / 2L) else it }
            world.copy(network = EmptyRunPlatNetwork(InterlockingNetwork(spine.network.track.nodes, edges), spine.network.platforms))
        }
        assertThrows(ArithmeticException::class.java) { RunSpacingEngine.lookahead(world, stabled(1L, 44_000L).copy(movementEdges = far)) }
    }

    @Test
    fun aHoldKeptInASaveReadsBackAsItWas() {
        val held = DepotEngine.SpacingAllowance(5_000L, 3, 1L)
        val free = DepotEngine.SpacingAllowance(Long.MAX_VALUE, 3, 1L)
        for (allowance in listOf(held, free)) assertEquals(allowance, RunSpacingEngine.SavedAllowance(7L, allowance).allowance)
        assertNull(RunSpacingEngine.SavedAllowance(7L, free).left)
        assertTrue(held.isValid)
        assertFalse(held.copy(left = -1L).isValid)
        assertFalse(held.copy(stop = -1).isValid)
        assertFalse(held.copy(cycle = -1L).isValid)
    }

    @Test
    fun aTrainStopsBehindTheTailAheadOfIt() {
        val front = stabled(1L, 44_000L)
        val rear = stabled(2L, 20_000L).copy(movementEnd = 44_000L)
        val run = EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(0L, 0L), EmptyRunPlatRunTime(600L, 600L)))
        val world = spineWorld(front, rear)
            .copy(lines = listOf(Line(EmptyRunPlatLine(1L, listOf(1L, 3L), trains = listOf(1L, 2L), runs = listOf(run), runDays = listOf(null)))))
        assertTrue(RunSpacingEngine.spacingApplies(world))
        assertFalse(RunSpacingEngine.spacingApplies(world.copy(isTrafficControlEnabled = true)))
        assertEquals(14_784L, RunSpacingEngine.clearAhead(world, rear, 50_000L, CurvesDepotsStandIns))
        assertNull(RunSpacingEngine.clearAhead(world, rear, 14_784L, CurvesDepotsStandIns))
        assertNull(RunSpacingEngine.clearAhead(world, front, 50_000L, CurvesDepotsStandIns))
    }

    /**
     * As GameCore answers (Swift 6.4.4): `endHasRoom` counts unique free
     * platform tracks, whereas `endsWithRoom` counts `freeEndBerths.count`
     * (two directions per track), so one free track with one train coming
     * still has `room = 2 - 1 = 1 > 0`.
     */
    @Test
    fun endsWithRoomCountsBerthsAsGameCoreDoes() {
        val occupyingEdge2 = DeadlockDetTrain(
            3L, 0L, EmptyRunPlatPosition(InterlockingTraversal(2L, FORWARD), 14_000L), movementRate = 64_000L, movementEnd = 14_000L,
        )
        val waitingAtEnd4 = DeadlockDetTrain(
            1L, 0L, EmptyRunPlatPosition(InterlockingTraversal(23L, FORWARD), 60_000L), movementRate = 64_000L, movementEnd = 60_000L,
        )
        val comingFromDepot = DeadlockDetTrain(
            2L, 0L, EmptyRunPlatPosition(InterlockingTraversal(6L, FORWARD), 44_000L), movementRate = 64_000L, movementEnd = 44_000L,
            timetable = listOf(
                EmptyRunPlatScheduledStop(2L, GameTime.ZERO, GameTime.ZERO),
                EmptyRunPlatScheduledStop(1L, GameTime(100L), GameTime(100L)),
            ),
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
            isDeadheading = true,
        )
        val line = Line(EmptyRunPlatLine(1L, listOf(1L, 4L), trains = listOf(1L, 2L)), depots = listOf(2L))
        val world = spineWorld(waitingAtEnd4, comingFromDepot, occupyingEdge2).copy(lines = listOf(line))
        val noOwnBerths = object : DepotEngine.Context by CurvesDepotsStandIns {
            override fun ownBerths(world: World, train: DeadlockDetTrain, station: Long, memo: Memo): Set<EmptyRunPlatBerth>? = null
            override fun keepsClear(world: World, other: DeadlockDetTrain, own: Set<EmptyRunPlatBerth>?, station: Long, memo: Memo): Boolean = false
        }
        val memo = Memo()
        val free = RunDepotEngine.freeEndBerths(world, 1L, waitingAtEnd4, memo, noOwnBerths)
        assertEquals(2, free.size)
        assertEquals(1, free.map { it.traversal.edge }.toSet().size)
        assertFalse(RunDepotEngine.endHasRoom(world, 1L, waitingAtEnd4, memo, noOwnBerths))
        assertEquals(listOf(1L), RunDepotEngine.endsWithRoom(world, line, 4L, waitingAtEnd4, memo, noOwnBerths))
    }

    /** Deterministic shortest-path context for Decision 2576 unit tests on [spine]. */
    private fun deterministicSpineContext(
        against: Set<InterlockingTraversal> = emptySet(),
    ): DepotEngine.Context = object : DepotEngine.Context by CurvesDepotsStandIns {
        override fun path(
            world: World,
            from: EmptyRunPlatPosition,
            toStation: Long,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>?,
            keepingLeft: Boolean,
            avoiding: Set<Long>?,
            memo: Memo,
        ): EmptyRunPlatPath? {
            val net = world.network
            val (first, offset) = from
            val firstLength = net.edge(first.edge)?.length ?: return null
            val goals = eligible?.sortedWith(CurvesDepotsStandIns.berthOrder) ?: net.berths(toStation, length)
            val blocked = avoiding.orEmpty()
            val distance = LinkedHashMap<InterlockingTraversal, Long>()
            val behind = HashMap<InterlockingTraversal, InterlockingTraversal>()
            val settled = HashSet<InterlockingTraversal>()
            fun reach(at: InterlockingTraversal, far: Long) {
                val node = net.node(net.edge(at.edge)!!.end(at.direction)) ?: return
                for (edge in node.ends.first { it.edge == at.edge }.exits) {
                    if (edge in blocked) continue
                    val entry = net.networkEntry(at, edge)?.first ?: continue
                    if (far >= (distance[entry] ?: Long.MAX_VALUE)) continue
                    distance[entry] = far
                    behind[entry] = at
                }
            }
            reach(first, firstLength - offset)
            while (true) {
                val next = distance.keys.filter { it !in settled }.minWithOrNull(compareBy({ distance.getValue(it) }, { it.edge })) ?: break
                settled += next
                reach(next, distance.getValue(next) + net.edge(next.edge)!!.length)
            }
            fun isHere(b: EmptyRunPlatBerth) = b.traversal == first && b.offset >= offset
            val (cost, berth) = goals.mapNotNull { goal ->
                (if (isHere(goal)) goal.offset - offset else distance[goal.traversal]?.plus(goal.offset))?.let { it to goal }
            }.minWithOrNull(compareBy<Pair<Long, EmptyRunPlatBerth>> { it.first }.thenBy(CurvesDepotsStandIns.berthOrder) { it.second })
                ?: return null
            if (isHere(berth)) return EmptyRunPlatPath(emptyList(), berth.offset, cost)
            val back = arrayListOf(berth.traversal)
            while (true) {
                val prev = behind[back.last()] ?: break
                if (prev == first && distance[back.last()] == firstLength - offset) break
                back += prev
            }
            return EmptyRunPlatPath(back.reversed(), berth.offset, cost)
        }

        override fun isPassingLoop(world: World, edge: Long): Boolean = edge == 12L || edge == 15L
        override fun oneWayAgainst(world: World, line: Line, length: Long): Set<InterlockingTraversal> = against
        override fun plannedSeconds(world: World, from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: Line): Long = 20L + along.distance / 700L
        override fun emptyRunLane(world: World, train: DeadlockDetTrain, line: Line, station: Long, memo: Memo): EmptyRunPlatLane? = null
        override fun ownBerths(world: World, line: Line, station: Long, length: Long, lane: EmptyRunPlatLane?, memo: Memo): Set<EmptyRunPlatBerth>? = null
        override fun ownBerths(world: World, train: DeadlockDetTrain, station: Long, memo: Memo): Set<EmptyRunPlatBerth>? = null
        override fun yard(world: World, station: Long, train: DeadlockDetTrain, memo: Memo): DepotEngine.Yard? = null
        override fun standsInside(world: World, train: DeadlockDetTrain, depot: Long, memo: Memo): Boolean = false
        override fun awaitedRouteCover(world: World, train: DeadlockDetTrain, memo: Memo): ((LoopCrossingResource) -> Boolean)? = null
        override fun dueRunDeparture(world: World, train: DeadlockDetTrain, line: Line, memo: Memo): DeadlockDetTrain? = null
        override fun turnedBackForARun(world: World, line: Line, index: Int, memo: Memo): Boolean = false
        override fun emptyRunWaits(world: World, leaving: DeadlockDetTrain, line: Line, lead: Long, memo: Memo): Boolean = false
        override fun firstDeparture(world: World, train: DeadlockDetTrain, trip: EmptyTurnBackTrip, stops: List<Long>): DeadlockDetTrain? = train
    }

    /** Decision 2576: with traffic control off, `otherDepotRun` overflows to another depot with room and stops when all are full. */
    @Test
    fun otherDepotRunOverflowsWithoutTrafficControlAndStopsWhenAllFull() {
        val ctx = deterministicSpineContext()
        val waitingAt1 = DeadlockDetTrain(
            1L, 10_000L, EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 16_000L), movementRate = 64_000L, movementEnd = 16_000L,
        )
        // Fill every siding of depot 2 (edges 6, 7, 8) so no room remains even for tandem stabling.
        val fillDepot2 = listOf(
            DeadlockDetTrain(2L, 30_000L, EmptyRunPlatPosition(InterlockingTraversal(6L, FORWARD), 44_000L), movementRate = 64_000L, movementEnd = 44_000L),
            DeadlockDetTrain(3L, 30_000L, EmptyRunPlatPosition(InterlockingTraversal(7L, FORWARD), 40_000L), movementRate = 64_000L, movementEnd = 40_000L),
            DeadlockDetTrain(4L, 11_000L, EmptyRunPlatPosition(InterlockingTraversal(8L, FORWARD), 32_000L), movementRate = 64_000L, movementEnd = 32_000L),
        )
        val run = EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(40_000L, 40_000L), EmptyRunPlatRunTime(41_000L, 41_000L)))
        val line = Line(
            EmptyRunPlatLine(1L, listOf(1L, 4L), trains = listOf(1L, 2L, 3L, 4L), runs = listOf(run), runDays = listOf(null)),
            depots = listOf(2L, 5L),
        )
        val worldOff = spineWorld(waitingAt1, *fillDepot2.toTypedArray()).copy(lines = listOf(line), isTrafficControlEnabled = false)
        assertFalse(DepotEngine.depotHasRoom(worldOff, 2L, waitingAt1, Memo(), ctx))
        assertTrue(DepotEngine.depotHasRoom(worldOff, 5L, waitingAt1, Memo(), ctx))

        // TC off: overflows from full depot 2 to depot 5.
        val overflow = RunDepotEngine.otherDepotRun(worldOff, line, waitingAt1, 2L, Memo(), ctx)
        assertEquals(5L, overflow?.deadhead?.to)

        // TC on (not in trainsInTheWay): unchanged, returns null.
        val worldOn = worldOff.copy(isTrafficControlEnabled = true)
        assertNull(RunDepotEngine.otherDepotRun(worldOn, line, waitingAt1, 2L, Memo(), ctx))

        // TC off with depot 5 also full (edges 27, 28): returns null.
        val fillDepot5 = listOf(
            DeadlockDetTrain(5L, 12_000L, EmptyRunPlatPosition(InterlockingTraversal(27L, FORWARD), 28_000L), movementRate = 64_000L, movementEnd = 28_000L),
            DeadlockDetTrain(6L, 12_000L, EmptyRunPlatPosition(InterlockingTraversal(28L, FORWARD), 28_000L), movementRate = 64_000L, movementEnd = 28_000L),
        )
        val allFull = worldOff.copy(trains = worldOff.trains + fillDepot5)
        assertNull(RunDepotEngine.otherDepotRun(allFull, line, waitingAt1, 2L, Memo(), ctx))
    }

    /** Decision 2576: with traffic control off, `makingWay` overflows to the next depot with room when the nearest is full. */
    @Test
    fun makingWayOverflowsToNextDepotWithRoomWithoutTrafficControl() {
        val ctx = deterministicSpineContext()
        val waitingAt1 = DeadlockDetTrain(
            1L, 10_000L, EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 16_000L), movementRate = 64_000L, movementEnd = 16_000L,
        )
        val fillDepot2 = listOf(
            DeadlockDetTrain(2L, 30_000L, EmptyRunPlatPosition(InterlockingTraversal(6L, FORWARD), 44_000L), movementRate = 64_000L, movementEnd = 44_000L),
            DeadlockDetTrain(3L, 30_000L, EmptyRunPlatPosition(InterlockingTraversal(7L, FORWARD), 40_000L), movementRate = 64_000L, movementEnd = 40_000L),
            DeadlockDetTrain(4L, 11_000L, EmptyRunPlatPosition(InterlockingTraversal(8L, FORWARD), 32_000L), movementRate = 64_000L, movementEnd = 32_000L),
        )
        // Incoming train bound for station 1 edge 1, arriving at t=300 (before train 1 leaves at t=1_800).
        val incoming = DeadlockDetTrain(
            9L, 10_000L, EmptyRunPlatPosition(InterlockingTraversal(9L, BACKWARD), 10_000L),
            movementRate = 64_000L, movementEdges = listOf(3L, 1L), movementCursor = 0, movementEnd = 16_000L,
            timetable = listOf(
                EmptyRunPlatScheduledStop(3L, GameTime(0L), GameTime(0L)),
                EmptyRunPlatScheduledStop(1L, GameTime(300L), GameTime(300L)),
            ),
            execution = EmptyRunPlatExecution.TravellingToStop(1, 0L),
        )
        // Train 1 is needed for a run from station 1 in 30 minutes (within lookahead, so not a surplus entry candidate).
        val run = EmptyRunPlatLineRun(0, 1, listOf(EmptyRunPlatRunTime(1_800L, 1_800L), EmptyRunPlatRunTime(2_400L, 2_400L)))
        val line = Line(
            EmptyRunPlatLine(1L, listOf(1L, 4L), trains = listOf(1L, 2L, 3L, 4L), runs = listOf(run), runDays = listOf(null)),
            depots = listOf(2L, 5L),
        )
        val world = spineWorld(waitingAt1, *fillDepot2.toTypedArray(), incoming).copy(
            now = GameTime(0L), lines = listOf(line), isTrafficControlEnabled = false,
        )
        assertEquals(emptyList<Int>(), RunDepotEngine.runDepotEntryCandidates(world, line, Memo(), ctx))
        val move = RunDepotEngine.runTrainEnteringDepot(world, line, Memo(), ctx)
        assertEquals(0, move?.index)
        assertEquals(5L, move?.trip?.deadhead?.to)
    }

    /** Decision 2576: `freePlatformPath` keeps a through-train off a platform traversal in `oneWayAgainst`. */
    @Test
    fun freePlatformPathAvoidsOneWayAgainstWhenContinuingThrough() {
        val blocker10 = DeadlockDetTrain(
            2L, 10_000L, EmptyRunPlatPosition(InterlockingTraversal(10L, FORWARD), 38_000L), movementRate = 64_000L, movementEnd = 38_000L,
            timetable = listOf(EmptyRunPlatScheduledStop(3L, GameTime(0L), GameTime(1_800L))),
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
        )
        val blocker12 = DeadlockDetTrain(
            3L, 10_000L, EmptyRunPlatPosition(InterlockingTraversal(12L, FORWARD), 17_000L), movementRate = 64_000L, movementEnd = 17_000L,
            timetable = listOf(EmptyRunPlatScheduledStop(3L, GameTime(0L), GameTime(1_800L))),
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
        )
        val start = EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 16_000L)
        val runner = DeadlockDetTrain(
            1L, 10_000L, start, movementRate = 64_000L, movementEnd = 16_000L,
            timetable = listOf(
                EmptyRunPlatScheduledStop(1L, GameTime(0L), GameTime(0L)),
                EmptyRunPlatScheduledStop(3L, GameTime(300L), GameTime(360L)),
                EmptyRunPlatScheduledStop(4L, GameTime(900L), GameTime(900L)),
            ),
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
        )
        val run = EmptyRunPlatLineRun(
            0, 2,
            listOf(EmptyRunPlatRunTime(0L, 0L), EmptyRunPlatRunTime(300L, 360L), EmptyRunPlatRunTime(900L, 900L)),
        )
        val line = Line(EmptyRunPlatLine(1L, listOf(1L, 3L, 4L), trains = listOf(1L, 2L, 3L), runs = listOf(run), runDays = listOf(null)))
        val world = spineWorld(runner, blocker10, blocker12).copy(now = GameTime(0L), lines = listOf(line), isTrafficControlEnabled = false)

        val ctxPlain = deterministicSpineContext()
        val path = ctxPlain.path(world, start, 3L, runner.length, memo = Memo())!!
        assertEquals(12L, path.traversals.last().edge)

        // Without against: diverts onto free platform edge 15.
        val diverted = RunSpacingEngine.freePlatformPath(world, path, start, 3L, runner, 1, 0L, null, Memo(), ctxPlain)
        assertEquals(15L, diverted?.traversals?.last()?.edge)

        // Single-track passing loop (only edge 15 forward in against; approach 9 and exit 17 are two-way):
        // still diverts onto free edge 15 even on a high-speed line (matches CallingLoopPlatformTests).
        val highSpeedWorld = world.copy(lines = listOf(line.copy(isHighSpeed = true)))
        val ctxSingleTrackLoop = deterministicSpineContext(against = setOf(InterlockingTraversal(15L, FORWARD)))
        assertEquals(
            15L,
            RunSpacingEngine.freePlatformPath(highSpeedWorld, path, start, 3L, runner, 1, 0L, null, Memo(), ctxSingleTrackLoop)
                ?.traversals?.last()?.edge,
        )

        // Double-track corridor (approach 9 and exit 17 are one-way forward, edge 15 forward is against):
        val ctxDoubleTrackAgainst = deterministicSpineContext(
            against = setOf(
                InterlockingTraversal(9L, BACKWARD),
                InterlockingTraversal(15L, FORWARD),
                InterlockingTraversal(17L, BACKWARD),
            ),
        )
        // Conventional line with same-direction through track 10 free and loop 12 taken: prefers 10 over wrong-way 15.
        val worldEdge10Free = spineWorld(runner, blocker12).copy(now = GameTime(0L), lines = listOf(line), isTrafficControlEnabled = false)
        assertEquals(
            10L,
            RunSpacingEngine.freePlatformPath(worldEdge10Free, path, start, 3L, runner, 1, 0L, null, Memo(), ctxDoubleTrackAgainst)
                ?.traversals?.last()?.edge,
        )
        // Conventional line with every same-direction platform (10 and 12) taken: falls back to free 15 (matches DepotLadderSpacingTests).
        assertEquals(
            15L,
            RunSpacingEngine.freePlatformPath(world, path, start, 3L, runner, 1, 0L, null, Memo(), ctxDoubleTrackAgainst)
                ?.traversals?.last()?.edge,
        )
        // High-speed line with every same-direction platform taken: never borrows wrong-way edge 15.
        assertNull(RunSpacingEngine.freePlatformPath(highSpeedWorld, path, start, 3L, runner, 1, 0L, null, Memo(), ctxDoubleTrackAgainst))
    }
}
