package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.INNER
import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.OUTER
import io.github.a91453.railwaygame.InterlockingDirection.BACKWARD
import io.github.a91453.railwaygame.InterlockingDirection.FORWARD
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficPoint
import io.github.a91453.railwaygame.ScheduledTrafficEngine.TrafficTrain
import io.github.a91453.railwaygame.ServiceLineEngine.LinePattern
import io.github.a91453.railwaygame.ServiceLineEngine.ServiceDay
import io.github.a91453.railwaygame.ServiceLineEngine.ServiceLevel
import io.github.a91453.railwaygame.ServiceLineEngine.ServiceLine
import io.github.a91453.railwaygame.ServiceLineEngine.ServiceWindow
import io.github.a91453.railwaygame.ServiceLineEngine.TargetHeadways
import io.github.a91453.railwaygame.ServiceLineEngine.TrainsInService
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/** SplitMix64, the numbers the Swift harness of decision 2196 drew. */
private class ScheduledServiceRng(seed: Long) {
    private var state = seed.toULong()

    fun next(): ULong {
        state += 0x9E37_79B9_7F4A_7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        return z xor (z shr 31)
    }

    fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

    fun below(bound: Int): Int = int(bound.toLong()).toInt()

    fun range(low: Long, high: Long): Long = low + int(high - low + 1L)

    fun oneIn(bound: Long): Boolean = int(bound) == 0L

    fun <T> pick(list: List<T>): T = list[below(list.size)]

    fun <T> of(vararg items: T): T = pick(items.asList())
}

/** One of the networks GameCore built for the sweeps, as it dumped them. */
private class ScheduledServiceNet(dump: String, val places: List<Long>) {
    val plain: EmptyRunPlatNetwork
    val geometry: KeepLeftNetwork
    val speeds: CurveSpeedNetwork
    val stations: List<DeadlockDetStation>
    val fouling: Map<LoopCrossingResource.Span, Set<LoopCrossingResource.Span>>

    init {
        val (edgeRow, nodeRow, platformRow, stationRow, foulingRow) = dump.trim().lines()
        fun numbers(text: String, by: Char = ',') = text.split(by).filter { it.isNotEmpty() }.map { it.toLong() }
        fun span(text: String) = numbers(text, '.').let { (edge, start, end) -> LoopCrossingResource.Span(edge, start, end) }
        val edges = edgeRow.split(' ').map { row ->
            val parts = row.split(':')
            val limits = parts.drop(4).map { numbers(it, '-') }.map { (start, end, speed) -> TrackSpeedLimit(start, end, speed) }
            parts.take(4).map { it.toLong() }.let { (id, from, to, length) -> InterlockingEdge(id, from, to, length) } to limits
        }
        val nodes = nodeRow.split(' ').map { row ->
            val (id, at, ends) = row.split('@', '=')
            val (x, y, z) = numbers(at)
            KeepLeftNode(
                id.toLong(),
                WorldCoordinate(x, y, z),
                ends.split(';').map { end ->
                    val (edge, way, exits) = end.split('/', '>')
                    KeepLeftNodeEnd(edge.toLong(), numbers(way).let { (dx, dy) -> WorldCoordPlanVector(dx, dy) }, numbers(exits))
                },
            )
        }
        plain = EmptyRunPlatNetwork(
            InterlockingNetwork(nodes.map { node -> InterlockingNode(node.id, node.ends.map { InterlockingNodeEnd(it.edge, it.exits) }) }, edges.map { it.first }),
            platformRow.split(' ').map { numbers(it, ':') }.map { (station, edge, start, end) -> EmptyRunPlatPlatform(station, edge, start, end) },
        )
        geometry = KeepLeftNetwork(nodes, edges.map { (edge, _) -> KeepLeftEdge(edge.id, edge.from, edge.to) })
        speeds = CurveSpeedNetwork(edges.map { (edge, limits) -> CurveSpeedEdge(edge.id, edge.length, limits) })
        stations = stationRow.split(' ').map { numbers(it, ':') }.map { (id, depot) -> DeadlockDetStation(id, depot == 1L) }
        fouling = foulingRow.split(' ').associate { row -> row.split('>').let { (key, near) -> span(key) to near.split(',').mapTo(HashSet(), ::span) } }
    }

    val edges: List<InterlockingEdge> get() = plain.track.edges

    fun length(edge: Long): Long = plain.edge(edge)!!.length
}

/** Random worlds, drawn as the Swift harness draws them. */
private object ScheduledServiceWorlds {
    val nets: List<ScheduledServiceNet> by lazy {
        listOf(
            ScheduledServiceNet(MEET, listOf(24_576L, 139_264L, 253_952L)),
            ScheduledServiceNet(CORRIDOR, listOf(22_000L, 230_000L, 450_000L, 680_000L, 920_000L)),
            ScheduledServiceNet(DOUBLE, listOf(25_000L, 230_000L, 450_000L, 665_000L)),
        )
    }

    /** The world of a sweep with the switches drawn, and no trains or lines. */
    fun bare(rng: ScheduledServiceRng, which: Int): ScheduledTrafficEngine.World {
        val net = nets[which]
        val keepLeft = if (which == 2) !rng.oneIn(4) else rng.oneIn(3)
        val curves = rng.oneIn(2)
        val controlled = !rng.oneIn(8)
        val blocks = rng.oneIn(2)
        val closed = if (rng.oneIn(6)) setOf(1L + rng.int(net.edges.size.toLong())) else emptySet()
        val closing = if (rng.oneIn(6)) setOf(1L + rng.int(net.edges.size.toLong())) - closed else emptySet()
        return ScheduledTrafficEngine.World(
            ServicePathEngine.World(
                DepotEngine.World(net.plain, net.stations, isTrafficControlEnabled = controlled, blockSections = blocks),
                net.geometry, net.speeds, keepLeft, curves, closed = closed, closing = closing, foulingSpans = net.fouling,
            ),
        )
    }

    fun with(world: ScheduledTrafficEngine.World, trains: List<TrafficTrain>, now: GameTime = world.now): ScheduledTrafficEngine.World = world.copy(
        ways = world.ways.copy(base = world.base.copy(trains = trains.map { it.train }, now = now)),
        visits = trains.associate { it.id to it.visits },
    )

    private fun berth(rng: ScheduledServiceRng, world: ScheduledTrafficEngine.World, station: Long, length: Long, forward: Boolean): EmptyRunPlatBerth? {
        val all = ServicePathEngine.berths(world.ways, station, length)
        val going = all.filter { (it.traversal.direction == FORWARD) == forward }
        return if (all.isEmpty()) null else rng.pick(if (rng.oneIn(10) || going.isEmpty()) all else going)
    }

    private fun timetable(rng: ScheduledServiceRng, places: List<Long>): List<EmptyRunPlatScheduledStop> {
        val count = places.size
        val east = rng.oneIn(2)
        var from = if (rng.oneIn(4)) rng.below(count - 1) else 0
        var to = if (rng.oneIn(4)) from + 1 + rng.below(count - 1 - from) else count - 1
        if (!east) {
            from = count - 1 - from
            to = count - 1 - to
        }
        val step = if (east) 1 else -1
        val calls = ArrayList<Pair<Int, Boolean>>()
        var i = from
        while (true) {
            if (i == from || i == to || !rng.oneIn(3)) calls += i to false
            if (i == to) break
            i += step
        }
        if (rng.oneIn(4)) {
            calls[calls.size - 1] = calls.last().first to true
            i = to
            while (i != from) {
                i -= step
                if (i == from || !rng.oneIn(3)) calls += i to false
            }
        }
        val speed = rng.range(35, 85)
        var time = rng.int(14) * 30
        return calls.mapIndexed { n, (place, reverses) ->
            if (n > 0) time += Math.abs(places[place] - places[calls[n - 1].first]) * 3_600 / (64_000 * speed) + rng.range(20, 60)
            val dwell = if (n == 0) 60L else rng.of(0L, 20L, 30L, 45L, 60L, 120L, 300L, 420L)
            EmptyRunPlatScheduledStop(place + 1L, GameTime(time), GameTime(time + dwell), reverses).also { time += dwell }
        }
    }

    private fun stood(train: DeadlockDetTrain, at: EmptyRunPlatBerth): DeadlockDetTrain = train.copy(
        position = EmptyRunPlatPosition(at.traversal, at.offset), trailEdges = emptyList(), movementRate = 1_024L, movementEnd = at.offset,
    )

    fun train(rng: ScheduledServiceRng, world: ScheduledTrafficEngine.World, which: Int, id: Long): TrafficTrain {
        val cars = if (rng.oneIn(8)) 16L else 1L + rng.int(8)
        val performance = rng.pick(TrainPerformanceCatalog.builtIn).performance
        val stops = timetable(rng, nets[which].places)
        val last = stops.size - 1
        val now = world.now.seconds
        val period = if (rng.oneIn(8)) stops[last].departure.seconds + 600L else null
        val cycle = if (period != null) rng.int(2) else 0L
        val deadheading = rng.oneIn(12)
        val kind = rng.int(8)
        val at = if (kind < 4) 0 else 1 + rng.below(last)
        fun forward(stop: Int) = if (stop < last) stops[stop].station < stops[stop + 1].station else stops[stop - 1].station < stops[stop].station
        val arrival = now - rng.range(0, 300)
        var train = DeadlockDetTrain(id, (cars - 1L) * 1_024L, timetable = stops, timetablePeriod = period, performance = performance, isDeadheading = deadheading)
        if (kind < 6) {
            val b = berth(rng, world, stops[at].station, train.length, forward(at)) ?: return TrafficTrain(train)
            train = stood(train, b).copy(
                execution = EmptyRunPlatExecution.WaitingAtStop(at, cycle),
                times = ServiceDwellTimes(GameTime(arrival), closing = if (rng.oneIn(2)) GameTime(now - rng.range(-20, 60)) else null),
            )
        } else if (kind == 6L) {
            val b = berth(rng, world, stops[at - 1].station, train.length, forward(at - 1)) ?: return TrafficTrain(train)
            train = stood(train, b)
            val path = ServicePathEngine.path(world.ways, train.position!!, stops[at].station, train.length) ?: return TrafficTrain(train)
            val n = rng.below(path.traversals.size + 1)
            val on = if (n == 0) b.traversal else path.traversals[n - 1]
            val length = nets[which].length(on.edge)
            val end = if (n == path.traversals.size) path.end ?: length else length
            val low = if (n == 0) b.offset else 0L
            train = train.copy(
                position = EmptyRunPlatPosition(on, rng.range(low, maxOf(end, low))),
                trailEdges = (n - 1 downTo 0).map { if (it == 0) b.traversal.edge else path.traversals[it - 1].edge },
                movementCursor = n,
                movementEdges = path.traversals.map { it.edge },
                movementEnd = path.end,
                execution = EmptyRunPlatExecution.TravellingToStop(at, cycle),
                times = ServiceDwellTimes(GameTime(arrival), departure = GameTime(arrival + rng.range(0, 120))),
            )
        } else {
            train = stood(train, berth(rng, world, stops[last].station, train.length, forward(last)) ?: return TrafficTrain(train))
        }
        val visits = ArrayList<HeadwayOvTrafficVisit>()
        for (stop in 0..(if (kind == 7L) last else at)) {
            if (kind == 6L && stop == at) break
            val came = DepotEngine.scheduledArrival(train, stop, cycle).seconds + rng.int(90)
            val gone = kind == 7L || stop < at
            visits += HeadwayOvTrafficVisit(stops[stop].station, stop, cycle, GameTime(came), if (gone) GameTime(came + rng.int(90)) else null)
        }
        return TrafficTrain(train, visits)
    }

    private fun route(rng: ScheduledServiceRng, world: ScheduledTrafficEngine.World, from: Int, to: Int, lane: LineRunsEngine.RunLane?): LineRoutePreference? {
        val start = rng.pick(ServicePathEngine.berths(world.ways, from + 1L, 0L))
        val end = rng.pick(ServicePathEngine.berths(world.ways, to + 1L, 0L))
        val platform = TrackPlatform.fromEmptyRunPlat(world.network.platformsOf(to + 1L).first { it.edge == end.traversal.edge })
        if (rng.oneIn(4)) return LineRoutePreference(from, to, platform = platform, lane = lane)
        val path = ServicePathEngine.trafficPath(world.ways, EmptyRunPlatPosition(start.traversal, start.offset), to + 1L, 0L, only = end) ?: return null
        return LineRoutePreference(from, to, (listOf(start.traversal) + path.traversals).map(TrackTraversal::fromInterlocking), platform, lane = lane)
    }

    /** [world] with up to three lines its trains may be on. */
    fun lined(rng: ScheduledServiceRng, world: ScheduledTrafficEngine.World, which: Int): ScheduledTrafficEngine.World {
        val count = nets[which].places.size
        var ids = world.trains.map { it.id }
        val lines = ArrayList<LineRoutePreferenceEngine.ServiceLineSnapshot>()
        val right = HashSet<Long>()
        for (l in 1L..rng.int(4)) {
            if (rng.oneIn(4)) right += l
            val mine = ArrayList<Long>()
            val pattern = ArrayList<Long>()
            ids = ids.filter { id ->
                when (rng.int(4)) {
                    0L, 1L -> !mine.add(id)
                    2L -> !pattern.add(id)
                    else -> true
                }
            }
            val hasRuns = rng.oneIn(3)
            val runs = ArrayList<LineRunsEngine.LineRun>()
            val patterns = ArrayList<LineRoutePreferenceEngine.PatternSnapshot>()
            if (hasRuns) {
                val times = (0 until count).map { LineRunsEngine.LineRunTime(it * 300L, it * 300L + 30L) }
                runs += LineRunsEngine.LineRun(0, count - 1, times, lane = if (rng.oneIn(2)) LineRunsEngine.RunLane.EXPRESS else null)
                runs += LineRunsEngine.LineRun(count - 1, 0, times, lane = if (rng.oneIn(2)) LineRunsEngine.RunLane.EXPRESS else null)
            } else if (pattern.isNotEmpty()) {
                patterns += LineRoutePreferenceEngine.PatternSnapshot(if (count > 3) listOf(0, 2, count - 1) else listOf(0, count - 1), trains = pattern.map(::TrainID))
            }
            val routes = ArrayList<LineRoutePreference>()
            for (n in 0 until rng.int(5)) {
                val a = rng.below(count - 1)
                val east = rng.oneIn(2)
                val lane = if (hasRuns && rng.oneIn(2)) LineRunsEngine.RunLane.EXPRESS else null
                route(rng, world, if (east) a else a + 1, if (east) a + 1 else a, lane)?.let { routes += it }
            }
            lines += LineRoutePreferenceEngine.ServiceLineSnapshot(
                l, (1L..count).map(::StationID), routePreferences = routes, trains = (if (hasRuns) (mine + pattern).sorted() else mine).map(::TrainID),
                patterns = patterns, runs = runs,
            )
        }
        val read = lines.map { line ->
            DepotEngine.Line(
                EmptyRunPlatLine(
                    line.id, line.stops.map { it.rawValue }, line.routePreferences.map { it.toEmptyRunPlat() }, trains = line.trains.map { it.rawValue },
                    patterns = line.patterns.map { pattern -> EmptyRunPlatPattern(pattern.calls, trains = pattern.trains.map { it.rawValue }) },
                    runs = line.runs.map { run -> EmptyRunPlatLineRun(run.from, run.to, run.times.map { EmptyRunPlatRunTime(it.arrival, it.departure) }) },
                ),
            )
        }
        return world.copy(ways = world.ways.copy(base = world.base.copy(lines = read), linesKeepingRight = right), lines = lines)
    }

    fun world(rng: ScheduledServiceRng, which: Int): ScheduledTrafficEngine.World {
        val empty = bare(rng, which).let { with(it, emptyList(), GameTime(rng.range(0, 1_500))) }
        val count = 2L + rng.int(5)
        return lined(rng, with(empty, (1L..count).map { train(rng, empty, which, it) }), which)
    }

    /** The world a little later: one train gone on or changed. */
    fun later(rng: ScheduledServiceRng, before: ScheduledTrafficEngine.World, which: Int): ScheduledTrafficEngine.World {
        val trains = before.trains.toMutableList()
        val now = GameTime(before.now.seconds + rng.range(1, 90))
        val i = rng.below(trains.size)
        when (rng.int(3)) {
            0L -> Unit
            1L -> trains[i] = train(rng, with(before, trains, now), which, i + 1L)
            else -> {
                val (train, visits) = trains[i]
                val waiting = train.execution as? EmptyRunPlatExecution.WaitingAtStop
                val times = train.times
                if (waiting != null && times != null && waiting.stop + 1 < train.timetable.size) {
                    trains[i] = TrafficTrain(
                        train.copy(execution = EmptyRunPlatExecution.TravellingToStop(waiting.stop + 1, waiting.cycle), times = times.copy(departure = now)),
                        visits.dropLast(1) + visits.takeLast(1).map { it.copy(departure = now) },
                    )
                }
            }
        }
        return with(before, trains, now)
    }

    // The networks, as the game built them: the edges with their speed limits, the nodes with the ends at each,
    // the platforms, the stations, and the spans too close to each span.
    private const val MEET = """
1:1:2:65536 2:2:3:131072 3:3:4:65536 4:2:5:37832:0-10180-70:10180-14572-75:14572-23259-100:23259-27651-75:27651-37832-70 5:5:6:65536 6:6:3:37832:0-10180-70:10180-14572-75:14572-23259-100:23259-27651-75:27651-37832-70
1@8192,32768,0=1/65536,0> 2@73728,32768,0=1/-65536,0>2,4;2/131072,0>1;4/16384,0>1 3@204800,32768,0=2/-131072,0>3;3/65536,0>2,6;6/-16384,0>3 4@270336,32768,0=3/-65536,0> 5@106496,49152,0=4/-16384,0>5;5/65536,0>4 6@172032,49152,0=5/-65536,0>6;6/16384,0>5
1:1:8192:24576 2:2:57344:73728 3:3:40960:57344 2:5:24576:40960
1:0 2:0 3:0
2.0.1024>4.0.1022,4.1022.2044 2.1024.2048>4.0.1022,4.1022.2044,4.2044.3067 2.2048.3072>4.1022.2044,4.2044.3067,4.3067.4089 2.3072.4096>4.2044.3067,4.3067.4089 2.126976.128000>6.33742.34764,6.34764.35787 2.128000.129024>6.33742.34764,6.34764.35787,6.35787.36809 2.129024.130048>6.34764.35787,6.35787.36809,6.36809.37832 2.130048.131072>6.35787.36809,6.36809.37832 4.0.1022>2.0.1024,2.1024.2048 4.1022.2044>2.0.1024,2.1024.2048,2.2048.3072 4.2044.3067>2.1024.2048,2.2048.3072,2.3072.4096 4.3067.4089>2.2048.3072,2.3072.4096 6.33742.34764>2.126976.128000,2.128000.129024 6.34764.35787>2.126976.128000,2.128000.129024,2.129024.130048 6.35787.36809>2.128000.129024,2.129024.130048,2.130048.131072 6.36809.37832>2.129024.130048,2.130048.131072
"""

    private const val CORRIDOR = """
1:1:2:24000 2:2:3:166000 3:3:4:60000 4:3:5:16698:0-6644-65:6644-10053-75:10053-16698-65 5:5:6:28000 6:6:4:16698:0-6644-65:6644-10053-75:10053-16698-65 7:4:7:160000 8:7:8:60000 9:7:9:17044:0-6736-60:6736-10307-70:10307-17044-60 10:9:10:28000 11:10:8:17044:0-6736-60:6736-10307-70:10307-17044-60 12:7:11:17044:0-6736-60:6736-10307-70:10307-17044-60 13:11:12:28000 14:12:8:17044:0-6736-60:6736-10307-70:10307-17044-60 15:8:13:20000 16:13:14:160000 17:14:15:40000 18:13:16:17044:0-6736-60:6736-10307-70:10307-17044-60 19:16:17:144000 20:17:18:40000 21:15:19:20000 22:18:19:20868:0-8309-75:8309-12558-85:12558-20868-75 23:19:20:180000 24:20:21:40000
1@10000,40000,0=1/24000,0> 2@34000,40000,0=1/-24000,0>2;2/166000,0>1 3@200000,40000,0=2/-166000,0>3,4;3/60000,0>2;4/8000,0>2 4@260000,40000,0=3/-60000,0>7;6/-8000,0>7;7/160000,0>3,6 5@216000,44096,0=4/-8000,0>5;5/28000,0>4 6@244000,44096,0=5/-28000,0>6;6/8000,0>5 7@420000,40000,0=7/-160000,0>8,9,12;8/60000,0>7;9/8000,0>7;12/8000,0>7 8@480000,40000,0=8/-60000,0>15;11/-8000,0>15;14/-8000,0>15;15/20000,0>8,11,14 9@436000,35000,0=9/-8000,0>10;10/28000,0>9 10@464000,35000,0=10/-28000,0>11;11/8000,0>10 11@436000,45000,0=12/-8000,0>13;13/28000,0>12 12@464000,45000,0=13/-28000,0>14;14/8000,0>13 13@500000,40000,0=15/-20000,0>16,18;16/160000,0>15;18/8000,0>15 14@660000,40000,0=16/-160000,0>17;17/40000,0>16 15@700000,40000,0=17/-40000,0>21;21/20000,0>17 16@516000,45000,0=18/-8000,0>19;19/144000,0>18 17@660000,45000,0=19/-144000,0>20;20/40000,0>19 18@700000,45000,0=20/-40000,0>22;22/10000,0>20 19@720000,40000,0=21/-20000,0>23;22/-10000,0>23;23/180000,0>21,22 20@900000,40000,0=23/-180000,0>24;24/40000,0>23 21@940000,40000,0=24/-40000,0>
1:1:2000:20000 2:3:20000:40000 2:5:4000:22000 3:8:20000:40000 3:10:5000:24000 3:13:5000:14000 4:17:10000:30000 4:20:10000:30000 5:24:10000:28000
1:0 2:0 3:0 4:0 5:0
3.0.1016>4.0.982,4.982.1964 3.1016.2033>4.0.982,4.982.1964,4.1964.2946 3.2033.3050>4.982.1964,4.1964.2946,4.2946.3928 3.3050.4067>4.1964.2946,4.2946.3928 3.55932.56949>6.12769.13751 3.56949.57966>6.12769.13751,6.13751.14733,6.14733.15715 3.57966.58983>6.13751.14733,6.14733.15715,6.15715.16698 3.58983.60000>6.14733.15715,6.15715.16698 4.0.982>3.0.1016,3.1016.2033 4.982.1964>3.0.1016,3.1016.2033,3.2033.3050 4.1964.2946>3.1016.2033,3.2033.3050,3.3050.4067 4.2946.3928>3.2033.3050,3.3050.4067 6.12769.13751>3.55932.56949,3.56949.57966 6.13751.14733>3.56949.57966,3.57966.58983 6.14733.15715>3.56949.57966,3.57966.58983,3.58983.60000 6.15715.16698>3.57966.58983,3.58983.60000 8.0.1016>9.0.1002,9.1002.2005,12.0.1002,12.1002.2005 8.1016.2033>9.0.1002,9.1002.2005,9.2005.3007,12.0.1002,12.1002.2005,12.2005.3007 8.2033.3050>9.1002.2005,9.2005.3007,12.1002.2005,12.2005.3007 8.56949.57966>11.14036.15038,11.15038.16041,14.14036.15038,14.15038.16041 8.57966.58983>11.14036.15038,11.15038.16041,11.16041.17044,14.14036.15038,14.15038.16041,14.16041.17044 8.58983.60000>11.15038.16041,11.16041.17044,14.15038.16041,14.16041.17044 9.0.1002>8.0.1016,8.1016.2033,12.0.1002,12.1002.2005 9.1002.2005>8.0.1016,8.1016.2033,8.2033.3050,12.0.1002,12.1002.2005,12.2005.3007 9.2005.3007>8.1016.2033,8.2033.3050,12.1002.2005,12.2005.3007 11.14036.15038>8.56949.57966,8.57966.58983,14.14036.15038,14.15038.16041 11.15038.16041>8.56949.57966,8.57966.58983,8.58983.60000,14.14036.15038,14.15038.16041,14.16041.17044 11.16041.17044>8.57966.58983,8.58983.60000,14.15038.16041,14.16041.17044 12.0.1002>8.0.1016,8.1016.2033,9.0.1002,9.1002.2005 12.1002.2005>8.0.1016,8.1016.2033,8.2033.3050,9.0.1002,9.1002.2005,9.2005.3007 12.2005.3007>8.1016.2033,8.2033.3050,9.1002.2005,9.2005.3007 14.14036.15038>8.56949.57966,8.57966.58983,11.14036.15038,11.15038.16041 14.15038.16041>8.56949.57966,8.57966.58983,8.58983.60000,11.14036.15038,11.15038.16041,11.16041.17044 14.16041.17044>8.57966.58983,8.58983.60000,11.15038.16041,11.16041.17044 16.0.1019>18.0.1002,18.1002.2005 16.1019.2038>18.0.1002,18.1002.2005,18.2005.3007 16.2038.3057>18.1002.2005,18.2005.3007 18.0.1002>16.0.1019,16.1019.2038 18.1002.2005>16.0.1019,16.1019.2038,16.2038.3057 18.2005.3007>16.1019.2038,16.2038.3057 21.16000.17000>22.16893.17886,22.17886.18880 21.17000.18000>22.16893.17886,22.17886.18880,22.18880.19874 21.18000.19000>22.17886.18880,22.18880.19874,22.19874.20868 21.19000.20000>22.18880.19874,22.19874.20868 22.16893.17886>21.16000.17000,21.17000.18000 22.17886.18880>21.16000.17000,21.17000.18000,21.18000.19000 22.18880.19874>21.17000.18000,21.18000.19000,21.19000.20000 22.19874.20868>21.18000.19000,21.19000.20000
"""

    private const val DOUBLE = """
1:1:2:30000 2:11:12:30000 3:2:3:30000 4:12:13:30000 5:3:4:130000 6:13:14:130000 7:4:5:60000 8:14:15:60000 9:5:6:160000 10:15:16:160000 11:6:7:60000 12:16:17:60000 13:7:8:140000 14:17:18:140000 15:8:9:30000 16:18:19:30000 17:9:10:30000 18:19:20:30000 19:2:13:30510:0-4974-115:4974-12247-105:12247-18262-125:18262-25535-105:25535-30510-115 20:18:9:30510:0-4974-115:4974-12247-105:12247-18262-125:18262-25535-105:25535-30510-115 21:4:21:17044:0-6736-60:6736-10307-70:10307-17044-60 22:21:22:28000 23:22:5:17044:0-6736-60:6736-10307-70:10307-17044-60 24:14:23:17044:0-6736-60:6736-10307-70:10307-17044-60 25:23:24:28000 26:24:15:17044:0-6736-60:6736-10307-70:10307-17044-60 27:6:25:17044:0-6736-60:6736-10307-70:10307-17044-60 28:25:26:28000 29:26:7:17044:0-6736-60:6736-10307-70:10307-17044-60 30:16:27:17044:0-6736-60:6736-10307-70:10307-17044-60 31:27:28:28000 32:28:17:17044:0-6736-60:6736-10307-70:10307-17044-60
1@10000,40000,0=1/30000,0> 2@40000,40000,0=1/-30000,0>3,19;3/30000,0>1;19/15000,0>1 3@70000,40000,0=3/-30000,0>5;5/130000,0>3 4@200000,40000,0=5/-130000,0>7,21;7/60000,0>5;21/8000,0>5 5@260000,40000,0=7/-60000,0>9;9/160000,0>7,23;23/-8000,0>9 6@420000,40000,0=9/-160000,0>11,27;11/60000,0>9;27/8000,0>9 7@480000,40000,0=11/-60000,0>13;13/140000,0>11,29;29/-8000,0>13 8@620000,40000,0=13/-140000,0>15;15/30000,0>13 9@650000,40000,0=15/-30000,0>17;17/30000,0>15,20;20/-15000,0>17 10@680000,40000,0=17/-30000,0> 11@10000,45000,0=2/30000,0> 12@40000,45000,0=2/-30000,0>4;4/30000,0>2 13@70000,45000,0=4/-30000,0>6;6/130000,0>4,19;19/-15000,0>6 14@200000,45000,0=6/-130000,0>8,24;8/60000,0>6;24/8000,0>6 15@260000,45000,0=8/-60000,0>10;10/160000,0>8,26;26/-8000,0>10 16@420000,45000,0=10/-160000,0>12,30;12/60000,0>10;30/8000,0>10 17@480000,45000,0=12/-60000,0>14;14/140000,0>12,32;32/-8000,0>14 18@620000,45000,0=14/-140000,0>16,20;16/30000,0>14;20/15000,0>14 19@650000,45000,0=16/-30000,0>18;18/30000,0>16 20@680000,45000,0=18/-30000,0> 21@216000,35000,0=21/-8000,0>22;22/28000,0>21 22@244000,35000,0=22/-28000,0>23;23/8000,0>22 23@216000,50000,0=24/-8000,0>25;25/28000,0>24 24@244000,50000,0=25/-28000,0>26;26/8000,0>25 25@436000,35000,0=27/-8000,0>28;28/28000,0>27 26@464000,35000,0=28/-28000,0>29;29/8000,0>28 27@436000,50000,0=30/-8000,0>31;31/28000,0>30 28@464000,50000,0=31/-28000,0>32;32/8000,0>31
1:1:5000:25000 1:2:5000:25000 2:7:20000:40000 2:8:20000:40000 4:17:5000:25000 4:18:5000:25000 2:22:4000:24000 2:25:4000:24000 3:28:4000:24000 3:31:4000:24000
1:0 2:0 3:0 4:0
3.0.1000>19.0.1017,19.1017.2034 3.1000.2000>19.0.1017,19.1017.2034,19.2034.3051 3.2000.3000>19.1017.2034,19.2034.3051,19.3051.4068 3.3000.4000>19.2034.3051,19.3051.4068,19.4068.5085 3.4000.5000>19.3051.4068,19.4068.5085 3.5000.6000>19.4068.5085,19.5085.6102 4.24000.25000>19.24408.25425,19.25425.26442 4.25000.26000>19.25425.26442,19.26442.27459 4.26000.27000>19.25425.26442,19.26442.27459,19.27459.28476 4.27000.28000>19.26442.27459,19.27459.28476,19.28476.29493 4.28000.29000>19.27459.28476,19.28476.29493,19.29493.30510 4.29000.30000>19.28476.29493,19.29493.30510 7.0.1016>21.0.1002,21.1002.2005 7.1016.2033>21.0.1002,21.1002.2005,21.2005.3007 7.2033.3050>21.1002.2005,21.2005.3007 7.56949.57966>23.14036.15038,23.15038.16041 7.57966.58983>23.14036.15038,23.15038.16041,23.16041.17044 7.58983.60000>23.15038.16041,23.16041.17044 8.0.1016>24.0.1002,24.1002.2005 8.1016.2033>24.0.1002,24.1002.2005,24.2005.3007 8.2033.3050>24.1002.2005,24.2005.3007 8.56949.57966>26.14036.15038,26.15038.16041 8.57966.58983>26.14036.15038,26.15038.16041,26.16041.17044 8.58983.60000>26.15038.16041,26.16041.17044 11.0.1016>27.0.1002,27.1002.2005 11.1016.2033>27.0.1002,27.1002.2005,27.2005.3007 11.2033.3050>27.1002.2005,27.2005.3007 11.56949.57966>29.14036.15038,29.15038.16041 11.57966.58983>29.14036.15038,29.15038.16041,29.16041.17044 11.58983.60000>29.15038.16041,29.16041.17044 12.0.1016>30.0.1002,30.1002.2005 12.1016.2033>30.0.1002,30.1002.2005,30.2005.3007 12.2033.3050>30.1002.2005,30.2005.3007 12.56949.57966>32.14036.15038,32.15038.16041 12.57966.58983>32.14036.15038,32.15038.16041,32.16041.17044 12.58983.60000>32.15038.16041,32.16041.17044 15.24000.25000>20.24408.25425,20.25425.26442 15.25000.26000>20.25425.26442,20.26442.27459 15.26000.27000>20.25425.26442,20.26442.27459,20.27459.28476 15.27000.28000>20.26442.27459,20.27459.28476,20.28476.29493 15.28000.29000>20.27459.28476,20.28476.29493,20.29493.30510 15.29000.30000>20.28476.29493,20.29493.30510 16.0.1000>20.0.1017,20.1017.2034 16.1000.2000>20.0.1017,20.1017.2034,20.2034.3051 16.2000.3000>20.1017.2034,20.2034.3051,20.3051.4068 16.3000.4000>20.2034.3051,20.3051.4068,20.4068.5085 16.4000.5000>20.3051.4068,20.4068.5085 16.5000.6000>20.4068.5085,20.5085.6102 19.0.1017>3.0.1000,3.1000.2000 19.1017.2034>3.0.1000,3.1000.2000,3.2000.3000 19.2034.3051>3.1000.2000,3.2000.3000,3.3000.4000 19.3051.4068>3.2000.3000,3.3000.4000,3.4000.5000 19.4068.5085>3.3000.4000,3.4000.5000,3.5000.6000 19.5085.6102>3.5000.6000 19.24408.25425>4.24000.25000 19.25425.26442>4.24000.25000,4.25000.26000,4.26000.27000 19.26442.27459>4.25000.26000,4.26000.27000,4.27000.28000 19.27459.28476>4.26000.27000,4.27000.28000,4.28000.29000 19.28476.29493>4.27000.28000,4.28000.29000,4.29000.30000 19.29493.30510>4.28000.29000,4.29000.30000 20.0.1017>16.0.1000,16.1000.2000 20.1017.2034>16.0.1000,16.1000.2000,16.2000.3000 20.2034.3051>16.1000.2000,16.2000.3000,16.3000.4000 20.3051.4068>16.2000.3000,16.3000.4000,16.4000.5000 20.4068.5085>16.3000.4000,16.4000.5000,16.5000.6000 20.5085.6102>16.5000.6000 20.24408.25425>15.24000.25000 20.25425.26442>15.24000.25000,15.25000.26000,15.26000.27000 20.26442.27459>15.25000.26000,15.26000.27000,15.27000.28000 20.27459.28476>15.26000.27000,15.27000.28000,15.28000.29000 20.28476.29493>15.27000.28000,15.28000.29000,15.29000.30000 20.29493.30510>15.28000.29000,15.29000.30000 21.0.1002>7.0.1016,7.1016.2033 21.1002.2005>7.0.1016,7.1016.2033,7.2033.3050 21.2005.3007>7.1016.2033,7.2033.3050 23.14036.15038>7.56949.57966,7.57966.58983 23.15038.16041>7.56949.57966,7.57966.58983,7.58983.60000 23.16041.17044>7.57966.58983,7.58983.60000 24.0.1002>8.0.1016,8.1016.2033 24.1002.2005>8.0.1016,8.1016.2033,8.2033.3050 24.2005.3007>8.1016.2033,8.2033.3050 26.14036.15038>8.56949.57966,8.57966.58983 26.15038.16041>8.56949.57966,8.57966.58983,8.58983.60000 26.16041.17044>8.57966.58983,8.58983.60000 27.0.1002>11.0.1016,11.1016.2033 27.1002.2005>11.0.1016,11.1016.2033,11.2033.3050 27.2005.3007>11.1016.2033,11.2033.3050 29.14036.15038>11.56949.57966,11.57966.58983 29.15038.16041>11.56949.57966,11.57966.58983,11.58983.60000 29.16041.17044>11.57966.58983,11.58983.60000 30.0.1002>12.0.1016,12.1016.2033 30.1002.2005>12.0.1016,12.1016.2033,12.2033.3050 30.2005.3007>12.1016.2033,12.2033.3050 32.14036.15038>12.56949.57966,12.57966.58983 32.15038.16041>12.56949.57966,12.57966.58983,12.58983.60000 32.16041.17044>12.57966.58983,12.58983.60000
"""
}

/** What GameCore's other rules answered in the worlds of the sweeps, recorded by the Swift harness. */
private class ScheduledServiceContext(val round: String) : ScheduledTrafficEngine.Context {
    private fun asked(world: ScheduledTrafficEngine.World, train: TrafficTrain): String =
        ANSWERS.getValue(round).split(',')[world.trains.filter { it.position != null }.indexOfFirst { it.id == train.id }]

    override fun berthOpposingParts(
        world: ScheduledTrafficEngine.World,
        train: TrafficTrain,
        memo: ScheduledTrafficEngine.Memo,
    ): ScheduledTrafficEngine.OpposingParts {
        val (against, own) = ANSWERS.getValue("$round.${train.id}").split(';').map { ways ->
            ways.split(',').filter { it.isNotEmpty() }.mapTo(HashSet()) { InterlockingTraversal(it.toLong() / 2L, if (it.toLong() % 2L == 0L) FORWARD else BACKWARD) }
        }
        return ScheduledTrafficEngine.OpposingParts(listOf(against), own)
    }

    override fun waitingRoute(world: ScheduledTrafficEngine.World, train: TrafficTrain, memo: ScheduledTrafficEngine.Memo): ScheduledTrafficEngine.WaitingRoute? =
        asked(world, train)[0].let { if (it == '-') null else ScheduledTrafficEngine.WaitingRoute(it == '1') }

    override fun canMove(world: ScheduledTrafficEngine.World, train: TrafficTrain, memo: ScheduledTrafficEngine.Memo): Boolean = asked(world, train)[1] == '1'

    override fun holderAhead(world: ScheduledTrafficEngine.World, train: TrafficTrain, memo: ScheduledTrafficEngine.Memo): Long? =
        asked(world, train).drop(3).toLongOrNull()

    override fun leavesWithoutRoute(
        world: ScheduledTrafficEngine.World,
        train: TrafficTrain,
        stop: Int,
        cycle: Long,
        memo: ScheduledTrafficEngine.Memo,
    ): Boolean = asked(world, train)[2] == '1'

    companion object {
        val ANSWERS: Map<String, String> by lazy { RECORDED.trim().lines().associate { row -> row.split('=').let { (key, value) -> key to value } } }

        // By round and step, what each train on the track answers: the route it waits for (1 to set off), whether it can move,
        // whether it has no way to go, and the train ahead. With a train too: the ways the others go, and its own.
        private const val RECORDED = """
11.1.1=2,4,5,8,9,12,13,16,17,20,21,28,29,33,34,35,37,38,40,41,49,51,53,60,61,62,63,64,65;
11.2.1=2,4,5,8,9,12,13,16,17,20,21,28,29,33,34,35,37,38,40,41,49,51,53,60,61,62,63,64,65;
16.0.3=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;29,33,37,63,65
16.1.3=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;29,33,37,63,65
16.2.3=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;29,33,37,63,65
21.0=-003,-00-,-001,-005,-004,-001
21.0.1=2,3,4,5,6,7,8,9,10,11,12,13;3,5,7
21.1=-003,-00-,-001,1005,-004,-001
21.1.1=2,3,4,5,6,7,8,9,10,11,12,13;3,5,7
21.2=-003,-00-,1001,1005,-004,1001
21.2.1=2,3,4,5,6,7,8,9,10,11,12,13;3,5,7
21.2.5=2,3,4,5,6,7,8,9,10,11,12,13;3,9,11
27.0.1=2,3,4,5,6,7,9,11,13,14,15,16,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,24,26
27.1.1=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,24,26
27.2.1=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,24,26
31.0.2=2,3,4,5,6,7;2,4
31.1.2=2,3,4,5,6,7;2,4
34.0.3=2,3,4,5,6,7,8,10,12,14,15,18,19,20,21,22,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
34.1.3=2,3,4,5,6,7,8,10,12,14,15,18,19,20,21,22,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
34.2.3=2,3,4,5,6,7,8,10,12,14,15,18,19,20,21,22,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
40.0.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
43.0=1005,-006,-00-,-00-,1001,1002
43.1=1005,-006,-00-,-00-,1001,1002
43.2=1005,-006,-00-,-00-,1001,1002
54.0.2=2,4,5,6,8,9,10,12,13,16,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
54.1.2=2,4,5,6,8,9,10,12,13,16,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
54.2.2=2,4,5,6,8,9,10,12,13,16,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
57.0.1=2,3,4,5,7,8,9,10,11,12,14,15,17,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;3
57.1.1=2,3,4,5,7,8,9,10,11,12,14,15,17,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;3
57.2.1=2,3,4,5,7,8,9,10,11,12,14,15,17,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;3
62.0.1=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
72.0.1=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,40,41,42,43,44,45,46,47,48,49;
74.0.2=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
74.1.2=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
74.2.2=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
75.0.2=2,3,4,5,6,9,11,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,18,20
75.0.5=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6
75.1.2=2,3,4,5,6,9,11,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,18,20
75.1.5=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6
75.2.2=2,3,4,5,6,9,11,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6,14,18,20
75.2.6=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6
77.0.1=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
77.1.1=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
77.2.1=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
77.2.5=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;2,4,6
100.0.2=2,3,4,5,6,7;
100.1.3=2,3,4,5,6,7;4,6
100.2.3=2,3,4,5,6,7;4,6
103.0.2=2,4,8,10,12,14,16,30,36,38,40,44,46,48;2,4,8,10
103.1.2=2,4,8,10,12,14,16,30,36,38,40,44,46,48;2,4,8,10
103.2.2=2,4,8,10,12,14,16,30,36,38,40,44,46,48;2,4,8,10
104.0.1=2,3,4,5,6,7,9,11,13;3,5,7
104.1.1=2,3,4,5,6,7,9,11,13;3,5,7
104.2.1=2,3,4,5,6,7,9,11,13;3,5,7
105.0.1=2,3,4,5,6,7;5,7
105.1.1=2,3,4,5,6,7;5,7
109.0.4=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17,31,33,35,43,47,49
109.0.5=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7
109.1.4=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17,31,33,35,43,47,49
109.1.5=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7
109.2.4=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17,31,33,35,43,47,49
109.2.5=2,3,4,5,7,8,9,10,11,12,13,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7
112.0.3=2,3,4,5,7,8,10,12,14,15,16,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;7,15,19,21,23,31,33,35,43,47,49
112.1.3=2,3,4,5,7,8,10,12,14,15,16,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;7,15,19,21,23,31,33,35,43,47,49
112.2.3=2,3,4,5,7,8,10,12,14,15,16,19,21,23,24,26,28,30,31,33,35,36,37,38,39,40,41,43,44,46,47,48,49;7,15,19,21,23,31,33,35,43,47,49
114.1.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13
114.2.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13
117.2.2=2,4,5,6,8,9,10,12,13,16,17,18,20,21,24,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;
122.2.5=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,50,51,52,53,54,56,58,60,61,62,63,64,65;29,35,41,63,65
131.0.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
131.1.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
131.2.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
146.0.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,18,19,21,25,26,27,29,30,31,33,34,35,37,42,44,46,49,51,53,54,55,56,57,58,59;3,7,11,15,19,55,57
146.1.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,18,19,21,25,26,27,29,30,31,33,34,35,37,42,44,46,49,51,53,54,55,56,57,58,59;3,7,11,15,19,55,57
146.2.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,18,19,21,25,26,27,29,30,31,33,34,35,37,42,44,46,49,51,53,54,55,56,57,58,59;3,7,11,15,19,55,57
149.0=-00-,-00-,-00-,-00-,-00-
149.1=-00-,100-,-00-,-00-,-00-
149.2=-00-,100-,-00-,-00-,-00-
154.0.1=2,3,4,8,12,13,16,17,20,21,28,29,32,33,34,36,37,38,39,40,48,50,52,60,61,62,63,64,65;4,8,12,48,50
154.1.1=2,3,4,8,12,13,16,17,20,21,28,29,32,33,34,36,37,38,39,40,48,50,52,60,61,62,63,64,65;4,8,12,48,50
159.0.2=2,3,4,5,6,7,14,15,16,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;35,43,47,49
159.1.2=2,3,4,5,6,7,14,15,16,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;35,43,47,49
159.2.2=2,3,4,5,6,7,14,15,16,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;35,43,47,49
162.0.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;4,8,12,20,48,50,52,60,62
162.1.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;4,8,12,20,48,50,52,60,62
162.2.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;4,8,12,20,48,50,52,60,62
173.0.3=2,4,5,6,7,8,10,12;4
173.1.3=2,4,5,6,7,8,10,12;4
173.2.3=2,4,5,6,7,8,10,12;4
194.0.6=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
194.1.6=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
194.2.6=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
199.1=-00-,-00-
199.1.2=2,3,4,5,6,7;6,10,12
199.2=-00-,-00-
199.2.2=2,3,4,5,6,7;6,10,12
202.0.4=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;27,29,31,37,39
202.1.4=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;27,29,31,37,39
202.2.4=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;27,29,31,37,39
206.0.4=2,3,4,5,6,7;5,7
206.1.4=2,3,4,5,6,7;5,7
206.2.4=2,3,4,5,6,7;5,7
210.2.5=2,3,4,6,8,10,12,13,16,17,18,20,21,26,28,29,30,32,33,34,35,36,37,39,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;34
227.1.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;15
227.2.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;15
228.1.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,18,19,20,21,22,23,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;21,23,31,33,35,43,47,49
228.2.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,18,19,20,21,22,23,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;21,23,31,33,35,43,47,49
240.0=-00-,-004,-102,-002
240.0.1=2,3,4,5,6,7;6,10,12
240.1=-00-,-004,-102,-002
240.1.1=2,3,4,5,6,7;6,10,12
240.2=-00-,-00-,-102,-00-
240.2.1=2,3,4,5,6,7;6,10,12
252.1=-00-,-00-,-00-
252.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17
252.2=-00-,-00-,-00-
252.2.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17
270.1.1=2,3,4,5,7,8,10,12,14,15,24,25,26,27,28,29,30,31,33,35,36,38,40,43,44,46,47,48,49;2,4,8,10
270.2.1=2,3,4,5,7,8,10,12,14,15,24,25,26,27,28,29,30,31,33,35,36,38,40,43,44,46,47,48,49;10,12,14,24,26,28,30,36,38,40,44,46,48
272.0.3=2,3,4,5,6,7;3,5
272.1.1=2,3,4,5,6,7;3,5,7
272.1.3=2,3,4,5,6,7;3,5
272.2.1=2,3,4,5,6,7;3,5,7
272.2.3=2,3,4,5,6,7;3,5
277.0.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
277.1.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
277.2.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
279.0.2=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,26,30,31,32,34,37,39,41,42,45,46,47,48,49;41,45,47,49
280.0.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14,18,54,56
280.0.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
280.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
282.0.3=2,3,4,5,6,7;5,7
282.1.3=2,3,4,5,6,7;5,7
282.2.3=2,3,4,5,6,7;5,7
282.2.6=2,3,4,5,6,7;2,4
291.1.3=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
291.2.3=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
296.0.1=2,3,4,5,7;5,7
296.1.1=2,3,4,5,7;5,7
296.2.1=2,3,4,5,7;5,7
301.1.6=2,3,4,5,6,7;2,4
301.2.6=2,3,4,5,6,7;2,4
302.0=-00-,-004,-00-,-002,-002
302.1=100-,-004,-00-,1002,1002
302.2=100-,-004,-00-,1002,1002
303.0.4=3,5,7,15,17,31,33,34,35,42,43,46,47,48,49;2,4,6,14,24,26
303.1.4=3,5,7,15,17,31,33,34,35,42,43,46,47,48,49;2,4,6,14,24,26
303.2.4=3,5,7,15,17,31,33,34,35,42,43,46,47,48,49;2,4,6,14,24,26
307.0=-01-,-00-,-00-,-00-,-00-
307.0.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17
307.1=-01-,-00-,100-,-00-,-00-
307.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;3,7,11,15,19,55,57
307.1.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17
307.2=-01-,-00-,100-,-00-,-00-
307.2.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;3,7,11,15,19,55,57
307.2.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17
317.1=-00-,1004,-005,-002,1003,-013
317.2=-00-,1004,-006,-002,-10-,-013
328.0.5=2,3,4,5,6,7,9,11;2,4
328.1.5=2,3,4,5,6,7,9,11;2,4
328.2.5=2,3,4,5,6,7,9,11;2,4
342.0.2=2,3,4,5,6,7;2,4
342.1.2=2,3,4,5,6,7;2,4
342.2.2=2,3,4,5,6,7;2,4
343.0.4=2,3,4,5,7,8,10,12,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;16,30,32,34
343.1.4=2,3,4,5,7,8,10,12,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;16,30,32,34
343.2.4=2,3,4,5,7,8,10,12,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;16,30,32,34
344.0=-00-,-00-,-004,-003,-00-
344.0.5=2,3,4,5,6,7;6,10,12
348.0.1=2,3,4,5,6,7;5,7
348.1.1=2,3,4,5,6,7;5,7
348.2.1=2,3,4,5,6,7;5,7
387.0.5=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
387.1.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
387.2.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
391.0.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16,20,60,62
391.1.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16,20,60,62
391.2.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16,20,60,62
397.0.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,41,54,55,56,57,58,59,60,61,62,63,64,65;27,57,59
397.1.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,41,54,55,56,57,58,59,60,61,62,63,64,65;27,57,59
397.2.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,41,54,55,56,57,58,59,60,61,62,63,64,65;27,57,59
412.0.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
412.1.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
412.2.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
416.0.4=2,3,4,5,6,7;3,5,7
416.1.4=2,3,4,5,6,7;3,5,7
416.2.4=2,3,4,5,6,7;3,5,7
436.2.2=2,3,4,5,6,7;2,4
437.0.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
437.0.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
437.1.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
437.1.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
437.2.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
437.2.4=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
438.0.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;3,7,11,15,19,55,57
438.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,28,29,30,34,35,40,41,54,55,56,57,58,60,61,62,63,64,65;5,9,13,17,21,61,63
452.2.2=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
454.0.2=2,4,5,8,9,12,13,16,17,20,21,25,28,29,30,32,33,34,35,36,37,38,41,60,61,62,63,64,65;15,19,55,57
454.1.2=2,4,5,8,9,12,13,16,17,20,21,25,28,29,30,32,33,34,35,36,37,38,41,60,61,62,63,64,65;15,19,55,57
454.2.2=2,4,5,8,9,12,13,16,17,20,21,25,28,29,32,33,35,36,37,38,41,60,61,62,63,64,65;15,19,55,57
455.1.1=2,3,4,5,6,7;5,7
459.0=-00-,-00-,-105,-00-,-00-,-00-
459.0.6=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,25,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13,49,51
459.1=-00-,-00-,-105,-00-,-00-,-00-
459.1.6=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,25,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13,49,51
459.2=-00-,1005,-10-,-00-,1002,-00-
459.2.6=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13,49,51
472.2.2=2,3,5,6,7,8,10,12;5,7
487.0.3=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6,14,24,26
487.1.3=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6,14,24,26
487.2.3=2,3,4,5,6,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6,14,24,26
499.0.4=2,3,4,5,6,7;2,4,6
499.1.4=2,3,4,5,6,7;2,4,6
499.2.4=2,3,4,5,6,7;2,4,6
524.0.1=2,3,4,5,6,7;5,7
524.1.1=2,3,4,5,6,7;5,7
524.2.1=2,3,4,5,6,7;5,7
524.2.4=2,3,4,5,6,7;2,4,6
533.1.4=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,45,46,47,48,49;10,12,14,24,26
533.2.4=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,45,46,47,48,49;10,12,14,24,26
554.0.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;24,28,32,36
554.1.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;24,28,32,36
571.2.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,39,41,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
579.0.6=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45
579.1.6=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45
579.2.6=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45
582.2.1=2,3,4,5,6,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;41,45,47,49
583.0.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,6,14,16,30,32,34,42,46,48
583.1.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,6,14,16,30,32,34,42,46,48
588.2.1=2,3,5,6,7,8,10,12;5,7
603.0.6=2,3,4,5,6,7,8,10,11,12,13,14,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,38,39,43,45,47,48,50,52,54,55,56,57,58,59,60,61,62,63,64,65;2,12,20,38,48,50,52,60,62
613.0=1006,-00-,-00-,100-,-00-,1001
613.0.5=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;7,15,19,21
613.1=1006,-00-,-00-,-00-,-00-,1001
613.1.5=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,42,43,46,47,48,49;7,15,19,21
613.2=1006,-00-,-00-,100-,-00-,1001
613.2.5=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,42,43,46,47,48,49;7,15,19,21
640.0.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,34,36,37,38,39,40,41,42,44,45,46,47,48,49;34,42,46,48
640.1.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,34,36,37,38,39,40,41,42,44,45,46,47,48,49;34,42,46,48
640.2.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,34,36,37,38,39,40,41,42,44,45,46,47,48,49;34,42,46,48
650.0.1=2,3,4,5,6,7,10,12;
650.1.1=2,3,4,5,6,7,10,12;
650.2.1=2,3,4,5,6,7,10,12;
651.2.1=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,22,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
660.0.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,35,41,63,65
660.1.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,35,41,63,65
660.2.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,35,41,63,65
686.0.4=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;10,14
696.2.1=2,3,4,5,6,7;3,5
697.1=-00-,-005,-00-,-10-,-002,100-
697.2=-00-,-005,-00-,-10-,-002,100-
699.0.2=2,3,4,5,6,7,9,10,11,12,13;2,4,6
699.0.3=2,3,4,5,6,7,9,10,11,12,13;2,4,6
699.1.2=2,3,4,5,6,7,9,10,11,12,13;2,4,6
699.1.3=2,3,4,5,6,7,9,10,11,12,13;2,4,6
699.2.2=2,3,4,5,6,7,9,11,13;2,4,6
699.2.3=2,3,4,5,6,7,9,11,13;2,4,6
708.0.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16
708.1.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16
725.0.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17
725.1.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17
725.1.6=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
725.2.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17
725.2.6=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
736.0.2=2,3,4,5,6,7;3,5,7
736.1.2=2,3,4,5,6,7;3,5,7
737.0.3=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;2,4,8,10
737.0.5=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
737.1.3=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;2,4,8,10
737.1.5=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
737.2.3=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;2,4,8,10
739.0.3=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
739.1.3=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
739.2.3=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
745.0=-00-,-00-,1005,-00-,-003,-00-
745.0.3=2,3,4,5,6,7,9,11,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
745.1.3=2,3,4,5,6,7,8,9,10,11,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
745.2.3=2,3,4,5,6,7,8,9,10,11,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
754.0=-00-,-10-
754.1=-00-,-10-
766.2.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,54,56,58,60,61,62,63,64,65;4,8,12,16
772.0.2=2,3,4,5,7,8,9,10,11,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;21,23,31,37,39,41
772.1.2=2,3,4,5,7,8,9,10,11,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;21,23,31,37,39,41
772.2.2=2,3,4,5,7,8,9,10,11,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;21,23,31,37,39,41
773.2=-00-,-00-
779.0=-00-,-00-,-00-,-00-,-101,-00-
779.0.4=2,3,4,5,6,7,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;11,13,15,25,27
779.1=100-,-00-,-00-,-00-,-101,-00-
779.1.4=2,3,4,5,6,7,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;11,13,15,25,27
779.2=-00-,-00-,-00-,-00-,-103,-00-
779.2.4=2,3,4,5,6,7,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;11,13,15,25,27
793.0.2=2,3,4,5,6,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
793.1.2=2,3,4,5,6,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
793.2.4=2,3,4,5,6,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
795.2.4=2,3,4,5,6,7;2,4
798.0.3=2,3,4,5,6,7,10,12,14,15,16,24,25,26,27,28,29,30,31,32,34,36,37,38,39,40,41,44,45,46,47,48,49;41,45,47,49
798.1.3=2,3,4,5,6,7,10,12,14,15,16,24,25,26,27,28,29,30,31,32,34,36,37,38,39,40,41,44,45,46,47,48,49;41,45,47,49
798.2.3=2,3,4,5,6,7,10,12,14,15,16,18,20,22,24,25,26,27,28,29,30,31,32,34,36,37,38,39,40,41,44,45,46,47,48,49;41,45,47,49
805.0.1=2,3,4,5,7,8,10,12,14,15,16,17,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
805.1.1=2,3,4,5,7,8,10,12,14,15,16,17,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
805.2.1=2,3,4,5,7,8,10,12,14,15,16,17,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
806.0=-004,-00-,-00-,-001
806.0.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,49,51
806.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,49,51,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14,18,22,26,30,34
806.2.1=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,26,27,28,29,30,31,32,33,34,35,36,37,49,51,54,55,56,57,58,59,60,61,62,63,64,65;4,8,12,16
809.0.3=5,9,13,17,21,25,29,33,35,37,41,51,53,61,63,65;5,9,13,17,21,25,29,35,41
810.0.2=;2,4,6,14,16,30,32,34,42,46,48
815.0.3=2,4,5,6,8,9,10,12,13,16,17,18,20,21,25,26,28,29,30,34,35,38,40,41,42,44,46,48,49,50,51,52,53,54,56,58,60,61,62,63,64,65;2,6,10,42,44
815.1.3=2,4,5,6,8,9,10,12,13,16,17,18,20,21,25,26,28,29,30,34,35,38,40,41,42,44,46,48,49,50,51,52,53,54,56,58,60,61,62,63,64,65;2,6,10,42,44
815.2.3=2,3,4,5,6,7,8,9,10,11,12,13,16,17,18,20,21,25,26,28,29,30,34,35,38,40,41,42,43,44,45,46,48,49,50,51,52,53,54,56,58,60,61,62,63,64,65;2,6,10,42,44
819.0.3=2,3,4,5,6,7,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17,31,33,35,43,47,49
819.1.3=2,3,4,5,6,7,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17,31,33,35,43,47,49
819.2.3=2,3,4,5,6,7,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,42,43,46,47,48,49;7,15,17,31,33,35,43,47,49
822.2.5=2,3,4,5,6,7;2,4
838.1=-00-,-00-
838.1.2=2,4,5,6,8,9,10,12,13,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;3,7,11,43,45
840.0.3=2,3,4,5,6,7;2,4
840.1.2=2,3,4,5,6,7;4,6
840.1.3=2,3,4,5,6,7;2,4
840.2.2=2,3,4,5,6,7;4,6
840.2.3=2,3,4,5,6,7;2,4
841.0.1=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
841.0.2=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
841.1.1=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
841.1.2=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
841.2.1=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
841.2.2=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
861.0.1=2,3,4,5,6,7,10,12;2,4
861.1.1=2,3,4,5,6,7,10,12;2,4
861.1.6=2,3,4,5,6,7,10,12;2,4
861.2.1=2,3,4,5,6,7,10,12;2,4
861.2.6=2,3,4,5,6,7,10,12;2,4
863.0.5=2,3,4,5,6,7,8,10,12;2,4,6
863.1.1=2,3,4,5,6,7,8,10,12;2,4
863.2.1=2,3,4,5,6,7,8,10,12;2,4
867.0.4=2,3,4,5,6,7,10,12;6
867.1.4=2,3,4,5,6,7,10,12;6
867.2.4=2,3,4,5,6,7,10,12;6
884.0.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
884.1.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
884.2.2=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
897.0.3=2,4,6,8,10,12,14,16,24,26,28,30,32,34;2,4,8,10
897.1.3=2,4,6,8,10,12,14,16,24,26,28,30,32,34;2,4,8,10
897.2.3=2,4,6,8,10,12,14,16,24,26,28,30,32,34;2,4,8,10
908.2.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
912.0=-10-,-10-,-004,-003,-003
912.0.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,32,33,34,35,36,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,42,44
912.1=-10-,-10-,-004,-003,-003
912.1.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,32,33,34,35,36,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,42,44
917.0.5=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
917.1.5=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
917.2.5=2,3,4,5,7,8,10,12,14,15,19,21,23,24,26,28,30,31,33,35,36,38,40,43,44,46,47,48,49;35,43,47,49
919.0=-002,-001,-00-,-00-
919.1=-002,1001,-00-,-00-
919.2=-002,1001,-00-,-00-
945.0=-00-,-00-
945.1=-00-,-00-
945.2=-00-,-00-
949.0=-00-,-00-,-00-
949.0.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;40,44,46,48
949.0.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;10,12,14,24,26
949.1=-00-,100-,-00-
949.1.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;40,44,46,48
949.2=-00-,100-,-00-
949.2.1=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;40,44,46,48
951.0.5=2,3,4,5,7,8,9,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,50,52,55,57,59,60,61,62,63,64,65;51
951.0.6=2,3,4,7,8,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,49,50,51,52,55,57,59,60,61,62,63,64,65;5,9
951.1.5=2,3,4,5,7,8,9,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,50,52,55,57,59,60,61,62,63,64,65;51
951.1.6=2,3,4,7,8,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,49,50,51,52,55,57,59,60,61,62,63,64,65;5,9
951.2.5=2,3,4,5,7,8,9,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,50,52,55,57,59,60,61,62,63,64,65;51
951.2.6=2,3,4,7,8,11,12,13,15,17,19,20,21,27,28,29,31,32,33,35,36,37,38,39,43,45,47,48,49,50,51,52,55,57,59,60,61,62,63,64,65;5,9
956.0.5=2,3,4,5,7;3,5,7
956.1.5=2,3,4,5,7;3,5,7
956.2.5=2,3,4,5,7;3,5,7
967.0.3=2,3,4,5,6,9,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,45,46,47,48,49;2,4,6
967.1.3=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,45,46,47,48,49;2,4,6
967.2.3=2,3,4,5,6,9,11,13,14,15,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,45,46,47,48,49;2,4,6
973.0.3=2,4,5,6,8,9,10,12,13,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,54,56,58,60,61,62,63,64,65;29,33,37,63,65
973.1.3=2,4,5,6,8,9,10,12,13,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,54,56,58,60,61,62,63,64,65;29,33,37,63,65
984.0.1=2,4,5,6,7;2,4,6
984.0.3=2,4,5,6,7;2,4,6
984.1.2=2,4,5,6,7;2,4
984.1.3=2,4,5,6,7;2,4,6
984.2.2=2,4,5,6,7;2,4
984.2.3=2,4,5,6,7;2,4,6
990.1.4=2,3,4,5,6,7,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
990.2.4=2,3,4,5,6,7,9,11,13,14,15,17,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
1014.0.6=2,3,4,5,6,7,8,10,12;5,7
1014.1.6=2,3,4,5,6,7,8,10,12;5,7
1014.2.5=2,3,4,5,6,7,8,10,12;5,7
1022.1.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,50,52,54,55,56,57,58,59,60,61,62,63,64,65;27,31,35,57,59
1022.2.4=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,50,52,54,55,56,57,58,59,60,61,62,63,64,65;27,31,35,57,59
1029.0.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,22,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;21,25,29,51,53
1030.0.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,14,18,54,56
1030.1.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,14,18,54,56
1030.2.4=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,14,18,54,56
1038.0.3=2,3,4,5,6,7;2,4,6
1038.1.1=2,3,4,5,6,7;2,4
1038.2.1=2,3,4,5,6,7;2,4
1052.1=-00-,-00-,-00-,-00-
1061.0.2=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;29,33,37,63,65
1065.0.4=2,3,4,6,7,8,10,11,12,14,15,16,18,19,20,26,27,28,30,31,34,35,40,54,55,56,57,58,59,60,62,64;27,31,35,57,59
1065.1.4=2,3,4,6,7,8,10,11,12,14,15,16,18,19,20,26,27,28,30,31,34,35,40,54,55,56,57,58,59,60,62,64;27,31,35,57,59
1074.0.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
1074.1.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
1074.2.4=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;3,5,7,15,17
1076.0=-01-,-00-,-01-,-01-,-00-,-00-
1076.0.6=2,3,4,6,7,8,10,11,12,14,15,16,18,19,26,27,30,31,34,35,54,55,56,57,58,59;5,9,13,17
1076.1.6=2,3,4,6,7,8,10,11,12,14,15,16,18,19,26,27,30,31,34,35,54,55,56,57,58,59;5,9,13,17
1076.2.6=2,3,4,6,7,8,10,11,12,14,15,16,18,19,26,27,30,31,34,35,54,55,56,57,58,59;2,6,10,14
1092.0.1=2,3,4,5,6,7;3,5,7
1092.1.1=2,3,4,5,6,7;3,5,7
1092.2.1=2,3,4,5,6,7;3,5,7
1108.2.1=2,3,4,5,7,8,9,10,11,12,14,15,19,21,23,24,26,28,30,31,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49;7,15,19,21,23,31,33,35,43,47,49
1131.0.1=2,3,4,5,6,9,10,11,12,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;
1131.1.1=2,3,4,5,6,9,10,11,12,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;
1131.2.1=2,3,4,5,6,9,10,11,12,13,14,15,18,20,22,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;
1134.0.5=2,3,4,5,6,7,10,12;2,4
1138.0.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,23,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1138.1.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,23,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1138.2.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,23,25,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1155.0.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1155.1.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1155.2.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1166.1.6=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;35,43,47,49
1166.2.6=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;35,43,47,49
1167.2.3=2,4,5,6,8,9,10,12,13,14,16,18,20,21,24,26,28,29,30,34,35,40,41,42,44,49,50,51,52,53,54,56,58,60,61,62,63,64,65;6,10,42,44
1187.0.3=2,3,4,5,6,7;2,4
1187.0.4=2,3,4,5,6,7;2,4
1187.1.3=2,3,4,5,6,7;2,4
1187.1.4=2,3,4,5,6,7;2,4
1187.2.4=2,3,4,5,6,7;2,4
1195.0.4=2,3,4,5,6,7;2,4
1195.1.4=2,3,4,5,6,7;2,4
1195.2.4=2,3,4,5,6,7;2,4
1196.0.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;15,19,55,57
1196.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;15,19,55,57
1196.2.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;15,19,55,57
1198.2.3=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
1200.0.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,37
1200.1.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,37
1200.2.2=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,42,43,46,47,48,49;2,4,8,10
1204.0=-00-,-01-,-00-,-00-,-101,-00-
1204.0.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,37,39,41
1204.0.5=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7
1204.1=-00-,-01-,-00-,-00-,-101,-00-
1204.1.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,37,39,41
1204.1.5=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7
1204.2=-00-,-01-,-00-,-00-,-101,-00-
1204.2.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,37,39,41
1210.0.3=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,40,41,42,43,44,45,46,47,48,49;2,4,6
1210.1.3=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,40,41,42,43,44,45,46,47,48,49;2,4,6
1210.2.3=2,3,4,5,6,7,9,11,13,14,15,16,17,18,20,22,24,25,26,27,28,29,30,31,32,33,34,35,37,39,40,41,42,43,44,45,46,47,48,49;2,4,6
1212.0.5=2,3,4,5,6,7;5,7
1213.0.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;29,33,37,63,65
1213.1.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;29,33,37,63,65
1213.2.5=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,24,26,27,28,29,30,31,32,33,34,35,36,37,54,55,56,57,58,59,60,61,62,63,64,65;29,33,37,63,65
1215.1.2=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,37,39,41,42,43,46,47,48,49;35,43,47,49
1223.0=-00-,-00-,-00-,100-,-00-,-00-
1223.0.1=2,3,4,5,7,8,10,12,14,15,16,17,19,21,23,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,33,35
1223.1=-00-,-00-,-00-,100-,-00-,-00-
1223.1.1=2,3,4,5,7,8,10,12,14,15,16,17,19,21,23,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,33,35
1223.2.1=2,3,4,5,7,8,10,12,14,15,17,19,21,23,24,26,28,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;7,15,17,31,33,35
1228.0.6=2,3,4,5,6,7,14,15,19,21,24,26,28,30,32,34,36,38,40,44,46,48;11,13,15,17
1228.1.6=2,3,4,5,6,7,14,15,19,21,24,26,28,30,32,34,36,38,40,44,46,48;11,13,15,17
1228.2.6=2,3,4,5,6,7,14,15,19,21,24,26,28,30,32,34,36,38,40,44,46,48;11,13,15,17
1236.1.1=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
1236.2.1=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
1239.0.4=2,3,4,5,6,7;3,5,7
1239.1.4=2,3,4,5,6,7;3,5,7
1239.2.4=2,3,4,5,6,7;3,5,7
1252.0.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
1252.1.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
1252.2.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,33,35,43,47,49
1257.0.2=2,3,4,5,7,8,10,12,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1257.1.2=2,3,4,5,7,8,10,12,14,15,17,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1261.0=-01-,100-,-004,-003,-016,-005
1261.1=-01-,100-,-004,1003,1006,-005
1261.2=-01-,100-,-004,1003,-00-,-00-
1278.1.1=2,3,4,5,6,7;2,4
1278.2.1=2,3,4,5,6,7;2,4
1286.0=-00-,-00-,-004,-003,-00-
1286.0.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,39,42,44,46,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17,21,29,33,37,61,63,65
1286.1=-00-,-00-,-004,-003,-00-
1286.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,26,27,28,29,30,31,32,33,34,35,36,37,39,42,44,46,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;5,9,13,17,21,29,33,37,61,63,65
1287.2=-00-,-00-,-00-,-00-,-00-
1291.2=-00-,-00-
1303.0.1=3,5,7,15,25,27,29,31,37,39,41,45,47,49;
1303.1.1=3,5,7,15,25,27,29,31,37,39,41,45,47,49;
1319.0=100-,-00-,-005,-006,-003,-004
1319.0.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1319.1=100-,-00-,-005,-006,1003,1004
1319.1.4=2,3,4,5,6,7,8,10,12,14,15,16,17,24,25,26,27,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1319.2=100-,-00-,-10-,-006,-00-,1004
1319.2.4=2,3,4,5,7,8,10,12,14,15,17,24,25,26,27,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1342.0.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1342.1.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1342.2.3=2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,25,26,27,28,29,30,31,32,33,34,35,36,37,49,51,53,54,55,56,57,58,59,60,61,62,63,64,65;2,6,10,14
1345.0.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
1345.1.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
1345.2.2=2,3,4,5,6,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;2,4,8,10
1347.0=100-,1005,-004,-003,-002
1347.0.4=2,3,4,5,6,7,9,11;3,9,11
1347.1=100-,1005,-004,-003,-002
1347.1.4=2,3,4,5,6,7,9,11;3,9,11
1347.2=1003,1005,-001,-001,-002
1347.2.1=2,3,4,5,6,7,9,11;3,9,11
1347.2.4=2,3,4,5,6,7,9,11;3,9,11
1367.0.1=3,4,7,8,11,12,15,16,19,20,23,27,28,31,32,35,36,60,62,64;17,21,25,29,33,37
1371.0.6=2,3,4,5,6,7;5,7
1376.2.1=2,4,5,6,8,9,10,12,13,14,16,18,20,21,22,24,26,28,29,30,34,35,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;4,8,12,16,20,60,62
1391.0.2=2,3,4,5,6,7,8,10,12,14,15,16,17,18,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1391.1.2=2,3,4,5,6,7,8,10,12,14,15,16,17,18,20,22,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1391.2.2=2,3,4,5,6,7,8,10,12,14,15,16,17,18,20,22,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
1392.0=-01-,-00-,-00-,-00-,100-
1392.0.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;19,27,31,35,45,47,55,57,59
1392.1=-01-,-00-,-00-,-00-,100-
1392.1.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;19,27,31,35,45,47,55,57,59
1392.2=-01-,-00-,-00-,-00-,100-
1392.2.1=2,3,4,8,12,13,17,20,21,28,29,32,33,36,37,38,39,48,50,52,60,61,62,63,64,65;19,27,31,35,45,47,55,57,59
1405.0.3=2,3,4,5,6,7;2,4
1405.1.5=2,3,4,5,6,7;2,4,6
1405.2.5=2,3,4,5,6,7;2,4,6
1413.2.3=2,3,4,5,6,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49;2,4,6,14,24,26
1418.0.3=2,3,4,5,6,7,9,11,13,14,15,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6
1418.0.5=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
1418.1.3=2,3,4,5,6,7,9,11,13,14,15,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6
1418.1.5=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
1418.2.3=2,3,4,5,6,7,9,11,13,14,15,24,25,26,27,28,29,30,31,32,34,37,39,41,42,45,46,47,48,49;2,4,6
1418.2.5=2,3,4,5,6,7,9,11,13,14,15,16,24,25,26,27,28,29,30,31,32,33,34,35,37,39,41,42,43,45,46,47,48,49;41,45,47,49
1419.0.4=2,3,4,5,6,7;2,4
1419.1.4=2,3,4,5,6,7;2,4
1419.2.4=2,3,4,5,6,7;2,4
1425.1.2=2,4,5,6,8,9,10,12,13,14,16,18,20,21,24,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,14,18,22,26,30,34
1425.2.2=2,4,5,6,8,9,10,12,13,14,16,18,20,21,24,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;2,6,10,14,18,22,26,30,34
1427.1.1=2,3,4,5,6,7;5,7
1427.2.1=2,3,4,5,6,7;5,7
1432.0=-10-,-00-,-00-
1432.0.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;17,31,37,39,41
1433.0.2=2,3,4,5,6,7,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,42,43,46,47,48,49;27,29,31,33,35
1433.1.2=2,3,4,5,6,7,11,13,14,15,24,25,26,27,28,29,30,31,32,33,34,35,42,43,46,47,48,49;27,29,31,33,35
1438.0.2=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;2,4,8,10
1438.1.3=2,3,4,5,7,8,10,12,14,15,17,24,26,28,30,31,32,33,34,35,40,42,43,44,46,47,48,49;2,4,8,10
1440.0.5=2,3,4,5,6,7;5,7
1440.1.5=2,3,4,5,6,7;5,7
1449.0.6=2,3,4,5,6,7,8,9,10,11,12,13,16,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;51,53
1449.1.6=2,3,4,5,6,7,8,9,10,11,12,13,16,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;51,53
1449.2.6=2,3,4,5,6,7,8,9,10,11,12,13,16,18,20,21,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;51,53
1451.2.2=2,3,4,5,6,7;2,4
1458.0.2=2,3,4,5,6,7;4
1458.1.2=2,3,4,5,6,7;4
1458.2.2=2,3,4,5,6,7;4
1460.0.3=2,4,5,6,8,9,10,12,13,14,16,17,18,21,25,26,29,30,34,35,41,42,44,46,54,56,58,63,65;5,9,13,17,21,25,29,35,41
1460.1.3=2,4,5,6,8,9,10,12,13,14,16,17,18,21,25,26,29,30,34,35,41,42,44,46,54,56,58,63,65;5,9,13,17,21,25,29,35,41
1460.2.3=2,4,5,6,8,9,10,12,13,14,16,17,18,21,25,26,29,30,33,34,35,37,41,42,44,46,54,56,58,63,65;5,9,13,17,21,25,29,35,41
1462.0.5=2,4,5,6,8,9,10,12,13,14,16,17,18,20,21,22,24,25,26,28,29,30,33,34,35,37,40,41,42,44,46,49,51,53,54,56,58,60,61,62,63,64,65;5,9,13,17
1474.0.5=2,3,4,5,7,8,10,12,14,15,16,17,24,26,28,30,31,32,33,34,35,42,43,46,47,48,49;35,43,47,49
"""
    }
}

/** The rows of the sweeps, printed as the Swift harness prints them. */
private object ScheduledServiceDump {
    private val worlds = ScheduledServiceWorlds

    private fun s(v: Long?): String = v?.toString() ?: "-"
    private fun s(v: GameTime?): String = s(v?.seconds)
    private fun s(v: Boolean): String = if (v) "1" else "0"
    private fun s(v: InterlockingTraversal): String = "${v.edge}${if (v.direction == FORWARD) "+" else "~"}"
    private fun s(b: EmptyRunPlatBerth): String = "${s(b.traversal)}@${b.offset}"
    private fun s(p: EmptyRunPlatPosition): String = "${s(p.traversal)}@${p.offset}"
    private fun s(p: EmptyRunPlatPath?): String = if (p == null) "-" else "${p.traversals.joinToString(",") { s(it) }}:${s(p.end)}:${p.distance}"
    private fun ways(v: Set<InterlockingTraversal>): String = v.map { it.edge * 2L + if (it.direction == FORWARD) 0L else 1L }.sorted().joinToString(",")
    private fun s(r: LoopCrossingResource): String = when (r) {
        is LoopCrossingResource.Node -> "n${r.node}"
        is LoopCrossingResource.Span -> "${r.edge}.${r.start}.${r.end}"
    }
    private fun track(r: Set<LoopCrossingResource>): String = r.sorted().joinToString(",") { s(it) }
    private fun s(k: ScheduledOvertakeTracksEngine.TrafficTrack): String = "${s(k.berth)}[${track(k.body)}][${track(k.route)}]"
    private fun s(p: EmptyRunPlatPlacement): String = "${s(p.position)}[${p.trailEdges.joinToString(",")}]"
    private fun s(v: List<TrackSpeedLimit>): String = v.joinToString(",") { "${it.start}-${it.end}-${it.speed}" }
    private fun s(p: TrafficPoint): String =
        "${p.station}/${p.stop}/${p.cycle}/${p.arrival}/${p.departure}/${s(p.calls)}/${s(p.berth)}/${p.distance}/${p.onward}/${p.along}/${s(p.legLimits)}"
    private fun points(p: List<TrafficPoint>): String = p.joinToString(" ") { s(it) }
    private fun s(w: HeadwayOvScheduledWait?): String = if (w == null) {
        "-"
    } else {
        "${w.train}/${w.station}/${w.stop}/${w.cycle}/${w.other}/${w.otherStop}/${w.otherCycle}/${w.kind.rawValue}/${w.departure.seconds}/${w.clearance}/${s(w.hold)}"
    }
    private fun waits(p: ScheduledTrafficEngine.TrafficPlan): String = p.waits.joinToString("|") { s(it) }
    private fun s(p: ScheduledTrafficEngine.TrafficPlan): String = p.services.joinToString("|") { "${it.train.id}:${points(it.points)}" } + "#" + waits(p)
    private fun numbers(v: List<Int>): String = v.joinToString(",")
    private fun ids(v: List<TrainID>): String = v.joinToString(",") { it.rawValue.toString() }
    private fun s(v: ServiceLineEngine.Service?): String = if (v == null) "-" else "${v.trains}x${v.headway}"
    private fun json(v: MultiRegionEncodable): String = MultiRegionJson.encode(v)

    fun paths(rounds: IntRange, row: (String) -> Unit) {
        for (round in rounds) {
            val rng = ScheduledServiceRng(1_000L + round)
            val which = rng.below(3)
            val empty = worlds.bare(rng, which)
            val lined = worlds.lined(rng, worlds.with(empty, listOf(worlds.train(rng, empty, which, 1L))), which)
            val w = lined.ways
            val net = worlds.nets[which]
            val count = net.places.size
            val edges = net.edges
            repeat(6) {
                val station = 1L + rng.int(count.toLong())
                val length = rng.of(0L, 0L, 4_096L, 9_216L, 15_360L, 20_000L, 30_000L)
                val edge = rng.pick(edges)
                val way = InterlockingTraversal(edge.id, if (rng.oneIn(2)) FORWARD else BACKWARD)
                val start = EmptyRunPlatPosition(way, if (rng.oneIn(8)) edge.length else if (rng.oneIn(30)) edge.length + 1L else rng.int(edge.length))
                val all = ServicePathEngine.berths(w, station, length)
                val memo = ServicePathEngine.PathMemo()
                row("b $station $length " + all.joinToString(",") { s(it) })
                val found = ServicePathEngine.path(w, start, station, length)
                row("p ${s(start)} ${s(found)} ${s(ServicePathEngine.path(w, start, station, length, memo))}")
                val eligible = all.filterTo(HashSet()) { rng.oneIn(2) }
                val keeping = rng.oneIn(2)
                row("e ${s(ServicePathEngine.path(w, start, station, length, eligible, keeping, memo))}")
                val some = List(4) { rng.pick(edges).id }.toSet()
                row("a ${s(ServicePathEngine.pathAvoidingEdges(w, start, station, length, all.toSet(), keeping, some))}")
                val forbidden = List(4) { InterlockingTraversal(rng.pick(edges).id, if (rng.oneIn(2)) FORWARD else BACKWARD) }.toSet()
                row("f ${s(ServicePathEngine.pathAvoidingEdges(w, start, station, length, forbidden, some))}")
                val berthPenalty = HashMap<EmptyRunPlatBerth, Long>()
                for (b in all) if (rng.oneIn(2)) berthPenalty[b] = rng.of(25_600L, 51_200L, 400_000L)
                val edgePenalty = some.sorted().associateWith { rng.of(25_600L, 76_800L, 1L shl 40) }
                val only = if (all.isEmpty() || rng.oneIn(2)) null else rng.pick(all)
                row(
                    "t ${s(ServicePathEngine.trafficPath(w, start, station, length, berthPenalty, edgePenalty))} " +
                        s(ServicePathEngine.trafficPath(w, start, station, length, berthPenalty, only = only, forbidden = forbidden, keepingLeft = keeping)),
                )
                val far = rng.pick(edges)
                val low = rng.int(far.length)
                val high = rng.range(low, far.length)
                val cover = ServicePathEngine.cover(
                    w, listOf(EmptyRunPlatStretch(InterlockingTraversal(far.id, if (rng.oneIn(2)) FORWARD else BACKWARD), low, high)),
                )
                row("c ${track(cover)}")
                row("h ${s(ServicePathEngine.pathAvoiding(w, start, station, length, cover, if (rng.oneIn(2)) forbidden else emptySet(), only))}")
                if (found != null) {
                    row("r ${s(ServicePathEngine.runsAlongAny(w, found, start) { it in forbidden })}")
                    val there = ServicePathEngine.placementAfter(w, EmptyRunPlatPlacement(start, emptyList(), length), found)
                    row("m ${s(there)} ${s(ServicePathEngine.turnedRound(w, there))}")
                    val run = ServicePathEngine.cover(w, ScheduledTrafficEngine.trafficStretches(lined, start, found))
                    row("o ${run.size} ${s(ServicePathEngine.fouls(w, run, cover))}")
                }
            }
            if (round < 60) {
                row(
                    "l ${edges.joinToString("") { s(ServicePathEngine.isPassingLoop(w, it.id)) }} " +
                        (1L..count).joinToString("") { s(ServicePathEngine.stationAvoidsPassingLoops(w, it)) },
                )
            }
        }
    }

    fun plans(rounds: IntRange, rows: (String) -> Unit, tracks: (String) -> Unit, waits: (String) -> Unit, sent: (String) -> Unit) {
        val traffic = ScheduledTrafficEngine
        for (round in rounds) {
            val rng = ScheduledServiceRng(50_000L + round)
            val which = rng.below(3)
            var w = worlds.world(rng, which)
            val memo = ScheduledTrafficEngine.Memo()
            for (step in 0 until 3) {
                if (step > 0) w = worlds.later(rng, w, which)
                val plan = traffic.trafficPlan(w, memo)
                rows("$round.$step ${s(plan)}")
                for (train in w.trains) waits(s(traffic.pendingTrafficWait(w, train, plan)))
                for (wait in plan.waits) waits("${s(traffic.trafficReleased(w, wait))} ${s(w.train(wait.train)?.let { traffic.trafficHoldEnd(wait, it) })}")
                val context = ScheduledServiceContext("$round.$step")
                if (w.trains.any { traffic.pendingTrafficWait(w, it, plan) != null }) {
                    for (train in w.trains) waits("${s(traffic.currentTrafficWait(w, train, plan, context))} ${s(traffic.isStranded(w, train, context))}")
                }
                for (train in w.trains) {
                    val execution = train.execution ?: continue
                    val position = train.position ?: continue
                    val to = if (execution is EmptyRunPlatExecution.WaitingAtStop) minOf(execution.stop + 1, train.timetable.size - 1) else execution.stop
                    val found = traffic.scheduledPath(w, train, position, train.timetable[to].station, plan, context)
                    sent("$round.$step.${train.id} ${s(found?.path)} ${if (found == null) "" else s(found.seconds)}")
                }
                if (step == 0) tracks(rng, round, w, tracks)
            }
        }
    }

    private fun tracks(rng: ScheduledServiceRng, round: Int, w: ScheduledTrafficEngine.World, row: (String) -> Unit) {
        val traffic = ScheduledTrafficEngine
        val tracks = ScheduledOvertakeTracksEngine
        val plan = traffic.workedOut(w, ScheduledTrafficEngine.Memo(), headwayOvertakes = false)
        row("w ${waits(plan)}")
        if (plan.services.size < 2) return
        val index = ScheduledTrafficEngine.PointIndex(plan)
        row("o " + tracks.trafficOppositeCounts(w, plan).map { (way, n) -> s(way) to n }.sortedBy { it.first }.joinToString(",") { (way, n) -> "$way*$n" })
        for (i in plan.services.indices) {
            row("n ${ways(tracks.trafficNominalDirections(w, plan, i))}")
            for (j in plan.services[i].points.indices) {
                val service = plan.services[i]
                val point = service.points[j]
                row(
                    "s ${s(traffic.trafficHasSiding(w, point, service.train, plan.hasSiding))} ${s(tracks.trafficStraightBerth(w, service, j))} " +
                        s(tracks.trafficAssignedSiding(w, plan, i, j, index)),
                )
                if (round >= 200) continue
                val scanned = plan.copy()
                val late = point.departure + rng.of(0L, 30L, 120L, 600L)
                row("t " + tracks.trafficOvertakeTracks(w, plan, i, j, index).joinToString(" ") { s(it) })
                row("m " + tracks.trafficMoves(w, plan, i, j, index).joinToString(" ") { s(it) })
                row("f ${s(tracks.overtakeTrackFree(w, plan, i, j, late, index))}${s(tracks.overtakeTrackFree(w, scanned, i, j, late))}")
                if (j + 1 < service.points.size) {
                    row("b ${s(traffic.trafficStopBuildable(service, j, late))}")
                    row("g ${points(traffic.applyTrafficAnchor(service, j, late).points)}")
                }
            }
        }
    }

    // region Lines

    private fun counts(rng: ScheduledServiceRng, even: Boolean): TrainsInService {
        fun n() = if (even) 2 * rng.below(6) else rng.below(12)
        return TrainsInService(peak = n(), offPeak = n(), low = n())
    }

    private fun targets(rng: ScheduledServiceRng): TargetHeadways {
        fun n() = if (rng.oneIn(3)) rng.range(2, 40) else null
        return TargetHeadways(peak = n(), offPeak = n(), low = n())
    }

    private fun some(rng: ScheduledServiceRng, part: Long): List<TrainID> = (1L..12L).filter { rng.oneIn(part) }.map(::TrainID)

    private fun legs(rng: ScheduledServiceRng, line: ServiceLine, service: Int): List<LineRoutePreference> {
        val order = line.routes.routeOrder(service)
        val made = ArrayList<LineRoutePreference>()
        repeat(rng.below(4)) {
            val i = rng.below(order.size - 1)
            val edge = TrackEdgeID(1L + rng.int(9))
            val low = rng.int(500)
            val station = line.stops[order[i + 1]].rawValue
            val platform = TrackPlatform(station, edge, low, low + 100L + rng.int(500))
            val way = if (rng.oneIn(2)) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
            val walk = if (rng.oneIn(2)) emptyList() else listOf(TrackTraversal(TrackEdgeID(1L + rng.int(9)), TrackEdgeDirection.FORWARD), TrackTraversal(edge, way))
            val others = if (rng.oneIn(4)) listOf(TrackPlatform(station, TrackEdgeID(10L), 0L, 300L)) else emptyList()
            if (made.none { it.from == order[i] && it.to == order[i + 1] }) made += LineRoutePreference(order[i], order[i + 1], walk, platform, others)
        }
        return made
    }

    private fun line(rng: ScheduledServiceRng): ServiceLine {
        val ring = rng.oneIn(3)
        val n = (if (ring) rng.range(3, 7) else rng.range(2, 7)).toInt()
        val stops = ArrayList<StationID>()
        if (rng.oneIn(2)) {
            (1L..n).mapTo(stops, ::StationID)
        } else {
            while (stops.size < n) {
                val next = StationID(1L + rng.int(6))
                if (stops.lastOrNull() == next || ring && stops.size == n - 1 && stops[0] == next) continue
                stops += next
            }
        }
        var line = ServiceLine(ServiceLineEngine.LineID(1L + rng.int(90)), rng.of("L", "環狀線", "Line 1"), stops, isRing = ring)
        line = line.copy(trains = some(rng, 3), trainsInService = counts(rng, ring), targetHeadways = targets(rng))
        line = line.copy(
            window = if (rng.oneIn(4)) ServiceWindow.AllDay else rng.below(1_440).let { open -> ServiceWindow.Hours(open, open + 1 + rng.below(1_800 - open)) },
        )
        val runs = stops.toSet().size == n && rng.oneIn(3)
        if (!ring && !runs) {
            line = line.copy(
                patterns = List(rng.below(3)) {
                    val calls = (0 until n).filter { rng.oneIn(2) }.let { if (it.size < 2) listOf(0, n - 1) else it }
                    val pattern = LinePattern(calls, trains = some(rng, 6), trainsInService = counts(rng, false), targetHeadways = targets(rng))
                    if (rng.oneIn(2)) pattern.copy(lastDispatch = GameTime(rng.int(90_000))) else pattern
                },
            )
        }
        if (runs) {
            val days = ArrayList<Long?>()
            val made = List(1 + rng.below(3)) { k ->
                val back = !ring && rng.oneIn(2)
                val start = k * 600L + rng.int(500)
                val times = (0 until n).map { LineRunsEngine.LineRunTime(start + it * 200L, start + it * 200L + if (it == n - 1) 0L else 30L) }
                days += if (rng.oneIn(2)) rng.int(40) else null
                LineRunsEngine.LineRun(if (back) n - 1 else 0, if (back) 0 else n - 1, times, way = if (ring) INNER else null)
            }
            line = line.copy(runs = made, runDays = days)
            if (rng.oneIn(3)) line = line.copy(runHours = LineRunsEngine.LineRunHours(rng.int(600), 700L + rng.int(3_000)))
        }
        line = line.copy(routePreferences = legs(rng, line, 0))
        val served = line
        line = line.copy(patterns = line.patterns.mapIndexed { p, pattern -> pattern.copy(routePreferences = legs(rng, served, p + 1)) })
        if (rng.oneIn(2)) line = line.copy(lastDispatch = GameTime(rng.int(90_000)))
        if (ring && rng.oneIn(2)) line = line.copy(outerLastDispatch = GameTime(rng.int(90_000)))
        if (rng.oneIn(3)) line = line.copy(color = rng.pick(ServiceLineEngine.LineColor.PRESETS))
        if (rng.oneIn(3)) line = line.copy(code = ServiceLineEngine.LineCode.of(rng.of("A", "R28", "00Z")))
        line = line.copy(isFreight = rng.oneIn(5), keepsRight = rng.oneIn(5))
        if (rng.oneIn(4)) line = line.copy(deadheadDistance = 1L + rng.int(1_000_000))
        if (rng.oneIn(4)) line = line.copy(dwellSeconds = rng.range(36, 600))
        if (rng.oneIn(3)) line = line.copy(depots = if (rng.oneIn(2)) listOf(StationID(7)) else listOf(StationID(8), StationID(7)))
        if (!ring && !runs) {
            when (rng.int(4)) {
                0L -> line = line.copy(dispatchPattern = DispatchPattern.FromBothEnds, endLastDispatch = if (rng.oneIn(2)) GameTime(rng.int(90_000)) else null)
                1L -> line = line.copy(dispatchPattern = DispatchPattern.Staggered(rng.range(2, 30)), opensPair = rng.oneIn(2))
                else -> Unit
            }
        }
        if (rng.oneIn(4)) line = line.copy(performance = rng.pick(TrainPerformanceCatalog.builtIn).performance)
        if (rng.oneIn(4)) line = line.copy(outboundMelody = AssignedDepartureMelody.Official(rng.pick(DepartureMelody.entries)))
        if (rng.oneIn(4)) line = line.copy(inboundMelody = AssignedDepartureMelody.Player(1L + rng.int(9)))
        return line
    }

    private fun read(text: String): String = try {
        json(ServiceLine.fromJson(text))
    } catch (_: MultiRegionDecodingException) {
        "no"
    }

    private fun edited(text: String, key: String, value: String): String {
        val members = (MultiRegionJson.parse(text) as JsonValue.Object).members.toMutableMap()
        if (value.isEmpty()) members.remove(key) else members[key] = MultiRegionJson.parse(value)
        return MultiRegionJson.encode(JsonValue.Object(members))
    }

    fun lines(rounds: IntRange, row: (String) -> Unit, coding: (String) -> Unit) {
        val edits = EDITS.trim().lines().map { it.substringBefore(' ') to it.substringAfter(' ', "") }
        for (round in rounds) {
            val rng = ScheduledServiceRng(200_000L + round)
            val line = line(rng)
            val text = json(line)
            coding(text)
            coding(read(text).let { if (it == text) "same" else it })
            coding(json(line.withoutDispatchTimes))
            repeat(8) {
                val (key, value) = rng.pick(edits)
                coding("$key ${read(edited(text, key, value))}")
            }
            for (id in (1L..6L).map(::StationID)) {
                val left = line.removingStation(id)
                row(if (left == null) "r -" else "r ${numbers(left.droppedPatterns)} ${json(left.line)}")
                row("u ${line.uniqueStop(id) ?: "-"} ${s(line.hasTrainsCalling(id))} ${line.direction(id).rawValue}")
            }
            row(
                "t ${ids(line.assignedTrains)} " + (1L..12L).map(::TrainID).joinToString(" ") {
                    "${way(line.ringDirection(it))}${line.dispatchStream(it)?.service ?: "-"}"
                },
            )
            for (way in EmptyRunPlatRingDirection.entries) {
                row(
                    "w ${ids(line.ringTrains(way))} ${s(line.ringWayRuns(way))} " +
                        line.stops.indices.joinToString(" ") { "${numbers(line.ringCalls(way, it))}/${numbers(line.ringCallsToFirst(way, it))}" },
                )
            }
            for (stream in line.dispatchStreams) {
                val sent = line.recordDispatch(stream, GameTime(777))
                row("d ${stream.service} ${way(stream.direction)} ${ids(line.trainsOf(stream))} ${s(line.lastDispatch(stream))} ${s(sent.lastDispatch(stream))} ${json(sent)}")
            }
            for (level in ServiceLevel.entries) {
                val trip = if (rng.oneIn(6)) rng.int(1L shl 40) else 1L + rng.int(400)
                row("s ${s(line.setsTrains(level))} ${s(line.service(level, trip))}")
                val trips = List(line.serviceCount) { if (rng.oneIn(6)) null else 1L + rng.int(300) }
                val capacities = if (!rng.oneIn(2)) null else trips.map { if (rng.oneIn(4)) null else profile(rng, List(line.stops.size - 1) { if (rng.oneIn(2)) 0L else rng.int(1_500) }, 12) }
                val (plans, loads) = line.services(level, trips, capacities)
                row("p ${plans.joinToString(" ") { s(it) }} ${numbers(loads)}")
            }
            val now = GameTime(rng.of(rng.int(200_000), -rng.int(200_000), Long.MAX_VALUE - rng.int(200_000), Long.MIN_VALUE + rng.int(200_000)))
            val bands = listOf(ServiceDay.Band(0, ServiceLevel.LOW)) + (1 until 1_440).mapNotNull { if (rng.oneIn(400)) ServiceDay.Band(it, rng.pick(ServiceLevel.entries)) else null }
            val day = if (rng.oneIn(2)) ServiceDay.STANDARD else ServiceDay(bands)
            val minute = ServiceLineEngine.minuteOfDay(now)
            row("n ${s(line.nextChange(now, day))} $minute ${day.level(minute).rawValue} ${s(line.window.contains(minute))} ${json(day)}")
            repeat(6) { directions(rng, line, row) }
        }
    }

    private fun way(direction: EmptyRunPlatRingDirection?): String = when (direction) {
        INNER -> "inner"
        OUTER -> "outer"
        null -> "-"
    }

    private fun profile(rng: ScheduledServiceRng, work: List<Long>, headways: Long): LineCapacityEngine.ServiceCapacityProfile =
        LineCapacityEngine.ServiceCapacityProfile(work, 1L + rng.int(headways), rng.oneIn(2))

    private fun directions(rng: ScheduledServiceRng, line: ServiceLine, row: (String) -> Unit) {
        val id = TrainID(1L + rng.int(12))
        val stops = List(rng.below(6)) { k -> ScheduledStop(if (rng.oneIn(8)) StationID(9) else rng.pick(line.stops), GameTime(k * 60L), GameTime(k * 60L)) }
        val period = if (rng.oneIn(3)) 3_600L else null
        val stop = rng.below(7)
        val execution = when (rng.int(3)) {
            0L -> ServiceDwellExecution.WaitingAtStop(stop)
            1L -> ServiceDwellExecution.TravellingToStop(stop)
            else -> null
        }
        val leaving = if (rng.oneIn(2)) rng.range(-1, 6).toInt() else null
        val at = if (rng.oneIn(2)) rng.pick(line.stops) else null
        val way = line.direction(Train(id, "T", timetable = stops, timetablePeriod = period, execution = execution), leaving, at)
        row("v ${way.rawValue} ${line.departureMelody(way)?.let { json(it) } ?: "-"}")
        fun station() = StationID(1L + rng.int(7))
        row("x ${line.direction(station(), station(), if (rng.oneIn(2)) station() else null)?.rawValue ?: "-"}")
    }

    /** Every edit the harness makes to a line's JSON: the member, and what is written over it (nothing: left out). */
    private const val EDITS = """
id
name
window
trainsInService
stops
stops [1]
stops [1,1]
stops [1,2,1]
stops [1,2,3]
ring true
ring false
ring null
keepsRight false
keepsRight true
keepsRight null
freight null
freight false
depot 1
depots [1]
depots [1,1]
depots [2,1]
depot null
dwellSeconds 35
dwellSeconds 36
dwellSeconds 600
dwellSeconds 601
dwellSeconds null
lastDispatch -1
lastDispatch 0
lastDispatch null
outerLastDispatch -1
outerLastDispatch 5
endLastDispatch 5
endLastDispatch -5
endLastDispatch null
opensPair true
opensPair false
runs []
runs
runs null
runDays []
runDays [null]
runDays [-1]
runDays [3]
runDays
runHours {"first":0,"last":1}
runHours {"first":2,"last":1}
runHours {"first":0,"last":172800}
runHours null
trains [2,1]
trains [1,1]
trains []
trains null
code "abc"
code "A12"
code "ABCD"
code ""
code null
color 16777215
color 16777216
color -1
color 0
window "allDay"
window "never"
window {"close":1801,"open":0}
window {"close":1800,"open":1439}
window {"close":1500,"open":1440}
window {"close":5,"open":5}
window {"close":6}
targetHeadways {"peak":1}
targetHeadways {"peak":2}
targetHeadways {"low":1440}
targetHeadways {"low":1441}
targetHeadways {"peak":null}
targetHeadways {}
trainsInService {"low":0,"offPeak":0,"peak":1001}
trainsInService {"low":0,"offPeak":1000,"peak":0}
trainsInService {"low":1,"offPeak":3,"peak":0}
trainsInService {"low":0,"offPeak":0}
trainsInService {"low":-1,"offPeak":0,"peak":0}
deadheadDistance 0
deadheadDistance -1
deadheadDistance 1
deadheadDistance null
dispatchPattern {"kind":"even"}
dispatchPattern {"kind":"fromBothEnds"}
dispatchPattern {"kind":"staggered","minutes":31}
dispatchPattern {"kind":"staggered","minutes":30}
dispatchPattern null
patterns []
patterns [{"calls":[0,0],"trainsInService":{"low":0,"offPeak":0,"peak":0}}]
patterns [{"calls":[0,9],"trainsInService":{"low":0,"offPeak":0,"peak":0}}]
patterns [{"calls":[0,1],"lastDispatch":-1,"trainsInService":{"low":0,"offPeak":0,"peak":0}}]
patterns [{"calls":[0,1],"trains":[3,2],"trainsInService":{"low":0,"offPeak":0,"peak":0}}]
patterns [{"calls":[0,1],"trains":[2,3],"trainsInService":{"low":0,"offPeak":0,"peak":0}}]
patterns
patterns null
routePreferences []
routePreferences null
routePreferences [{"from":0,"platform":{"edge":1,"end":9,"start":0,"station":2},"to":1,"tracks":[]}]
routePreferences [{"from":0,"platform":{"edge":1,"end":9,"start":0,"station":3},"to":2,"tracks":[]}]
performance null
outboundMelody null
outboundMelody {"official":"a"}
inboundMelody {"official":"a","player":1}
id null
id "1"
name 3
"""

    // endregion

    fun sums(rounds: IntRange, row: (String) -> Unit) {
        val traffic = ScheduledTrafficEngine
        val most = Long.MAX_VALUE
        val ends = listOf(Long.MIN_VALUE, Long.MIN_VALUE + 1L, -1L, 0L, 1L, 1_800L, most - 1L, most)
        for (a in ends) {
            for (b in ends) {
                row("d ${traffic.trafficDifference(a, b)} ${traffic.seconds(a, b)}")
                for ((n, d) in listOf(0L to 1L, 1L to 1L, 1L to 3L, 2L to 3L, most - 1L to most, 0L to most, most to most)) row("i ${traffic.trafficInterpolate(a, b, n, d)}")
            }
        }
        val world = worlds.with(worlds.bare(ScheduledServiceRng(0), 1), emptyList()).let { it.copy(ways = it.ways.copy(closed = emptySet(), closing = emptySet())) }
        for (round in rounds) {
            val rng = ScheduledServiceRng(300_000L + round)
            fun any(): Long = rng.int(63).toInt().let { bits -> rng.next().toLong() shr bits }
            val a = any()
            val b = any()
            val d = 1L + (any() and 0x3FFF_FFFF_FFFF_FFFFL)
            val n = (rng.next() % (d + 1L).toULong()).toLong()
            row("i ${traffic.trafficInterpolate(a, b, n, d)} ${traffic.trafficDifference(a, b)}")
            val value = any()
            val by = 1L + rng.int(5_000)
            row(
                "c ${ServiceLine.dividedRoundingUp(value, by)} ${ServiceLine.paired(rng.below(99))} " +
                    "${ServiceLine.headway(by, Math.abs(value shr 1), if (rng.oneIn(2)) by else null)} ${ServiceLine.load(by)}",
            )
            val count = counts(rng, false)
            val target = targets(rng)
            val trip = (if (rng.oneIn(2)) Math.abs(value shr 1) else rng.int(500)) % 1_000_000_000L
            val profile = if (rng.oneIn(2)) profile(rng, emptyList(), 9) else null
            for (level in ServiceLevel.entries) row("s ${s(ServiceLine.service(count, target, level, trip, profile))} ${s(ServiceLine.ringService(count, target, level, trip, profile))}")
            val first = List(rng.below(6)) { (1L..6L).filter { rng.oneIn(2) }.associateWith { it.toInt() } }
            row("p ${traffic.trafficPartners(first).joinToString(";") { numbers(it) }}")
            var time = rng.int(500)
            var along = 0L
            val limits = (0L until rng.int(4)).map { TrackSpeedLimit(it * 100_000L + rng.int(40_000), it * 100_000L + 50_000L + rng.int(40_000), rng.range(40, 110)) }
            val points = List(rng.range(2, 6).toInt()) { k ->
                val distance = if (k == 0) 0L else rng.range(40_000, 200_000)
                along += distance
                if (k > 0) time += distance / rng.range(700, 1_400)
                val calls = k == 0 || rng.oneIn(2)
                val arrival = time
                if (calls) time += rng.range(0, 60)
                TrafficPoint(
                    k % 5 + 1L, k, 0L, arrival, time, calls, EmptyRunPlatBerth(InterlockingTraversal(1L, FORWARD), 0L), distance,
                    onward = 0L, along = along, legLimits = limits,
                )
            }
            val i = rng.below(points.size)
            val j = rng.range(i.toLong(), points.size - 1L).toInt()
            val from = rng.range(-100, 900)
            val to = rng.range(-100, 900)
            row("k ${s(traffic.trafficConflict(world, points, i, j, from, to, rng.oneIn(2), HashMap()))} ${s(traffic.trafficLimits(points, i, j))}")
            val length = rng.range(50_000, 400_000)
            val duration = rng.range(60, 900) * 1_000L
            LimitedRunningCurveEngine.runCurve(length, duration, rng.pick(TrainPerformanceCatalog.builtIn).performance, limits)?.let { curve ->
                row("z " + listOf(0L, 1L, length / 3L, length / 2L, length - 1L, length, length + 1L).joinToString(",") { traffic.trafficTime(curve, it).toString() })
            }
        }
    }
}

/**
 * Decision 2196: the ports of `ScheduledOvertakeTracks.swift`,
 * `ScheduledTraffic.swift`, `ServiceLine.swift` and `ServicePath.swift`,
 * against rows Swift 6.4.4 printed from the unmodified GameCore.
 */
class ScheduledAndServiceEnginesTest {
    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    /** The rows of one sweep, counted and hashed as they come. */
    private class Golden(val name: String) : (String) -> Unit {
        private val digest = MessageDigest.getInstance("SHA-256")
        private var count = 0

        override fun invoke(row: String) {
            count += 1
            digest.update((row + "\n").encodeToByteArray())
        }

        fun check(rows: Int, sha: String) {
            assertEquals("$name rows", rows, count)
            assertEquals(name, sha, digest.digest().joinToString("") { "%02x".format(it) })
        }
    }

    @Test
    fun theSwiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "ScheduledOvertakeTracks.swift" to "4f2f34175e47eb30ea3e604e913653fc9596ff92065294c59f4ddda203664a67",
            // Decision 2543: Swift boxed TrafficParts plan-level caches into an immutable Sendable reference (no algorithm change; JVM objects are already heap references).
            "ScheduledTraffic.swift" to "2fb6235e888bdabc1dea4486328fdac619507b14327a7e77070bb87517312a74",
            "ServiceLine.swift" to "a37881afdb78869e4e610ce74fcf584400a38383e37557a6297827e06ed6e00d",
            "ServicePath.swift" to "df2a16d3373050cef500da8f67a947607970e41d7f36056dddacb584dd63d7b5",
        )
        for ((file, sha) in locks) {
            val source = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$file").readText()
            assertEquals(file, sha, sha256(source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")))
        }
    }

    @Test
    fun pathsAreThoseSwiftFinds() {
        val rows = Golden("paths")
        ScheduledServiceDump.paths(0 until 600, rows)
        rows.check(32_874, "4309ee6ba1dce2eaea669d50f4df2f50b028606e23a50037f1fa71660f8be8cb")
    }

    @Test
    fun plansTracksAndWaysAreThoseSwiftWorksOut() {
        val plans = Golden("plans")
        val tracks = Golden("tracks")
        val waits = Golden("waits")
        val sent = Golden("sent")
        ScheduledServiceDump.plans(0 until 1_500, plans, tracks, waits, sent)
        plans.check(4_500, "2dfa82dfe13a7c88dbeea6d13da79be324b1d9b31634505579ad02286f77010e")
        tracks.check(37_530, "9a48ae87d5447f8ce9e46c82b975e1d10326887550eea2ca17e3be578291ddca")
        waits.check(19_209, "ef931fa9738f5fa41557f6990189091b56f4f8f40b9cf350a12862b808ef247d")
        sent.check(15_373, "8cb34950b06a6bf92d88390193ea3ad9f362d1539495e6540e64cc1e14e121c9")
    }

    @Test
    fun linesAreThoseSwiftHas() {
        val rows = Golden("lines")
        val coding = Golden("coding")
        ScheduledServiceDump.lines(0 until 400, rows, coding)
        rows.check(14_322, "55835a1df0980b049b47c88f32f29901f652fb4633fc1b6896e0c93ef8c3b8ee")
        coding.check(4_400, "b6eb14546ac7078e124106a9f78d041241f04568808a69cb7f48829f6a09adc3")
    }

    @Test
    fun sumsAreSwiftsToTheirExtremes() {
        val rows = Golden("sums")
        ScheduledServiceDump.sums(0 until 1_500, rows)
        rows.check(12_257, "7fb4e45c378a928cf80e0101932d4aa50327d806fc1e8d242da8347810d96b26")
    }

    @Test
    fun constantsAreGameCores() {
        assertEquals(64_000_000L, ServicePathEngine.STANDING_PENALTY)
        assertEquals(1_000L, ServicePathEngine.WRONG_WAY_PENALTY)
        assertEquals(25_600L, ServicePathEngine.PASSING_LOOP_PENALTY)
        assertEquals(300L, ScheduledTrafficEngine.TIMETABLED_OVERTAKE_HOLD)
        assertEquals(25_600L, ScheduledTrafficEngine.STATION_PENALTY)
        assertEquals(51_200L, ScheduledTrafficEngine.MISMATCH_PENALTY)
        assertEquals(25_600L, ScheduledTrafficEngine.DETOUR_ALLOWANCE)
        assertEquals(2, ScheduledTrafficEngine.KEPT_SHAPES)
        assertEquals(1_440L, ServiceLineEngine.MINUTES_PER_DAY)
        assertEquals(1L, ServiceLineEngine.DWELL_MINUTES)
        assertEquals(600L, ServiceLineEngine.MAXIMUM_DWELL_SECONDS)
        assertEquals(2L, ServiceLineEngine.TERMINAL_DWELL_MINUTES)
        assertEquals(2L, ServiceLineEngine.MINIMUM_HEADWAY_MINUTES)
        assertEquals(720, ServiceLineEngine.SEGMENT_CAPACITY)
        assertEquals(1_800, ServiceWindow.LATEST_CLOSE)
        assertEquals(1_000, TrainsInService.MAXIMUM)
        assertEquals(3, ServiceLineEngine.LineCode.MAXIMUM_LENGTH)
    }

    @Test
    fun nothingDependsOnTheMachine() {
        for (name in listOf("ScheduledOvertakeTracks", "ScheduledTraffic", "ServiceLine", "ServicePath")) {
            val code = StringsAndWiringTestSources.repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/${name}Engine.kt").readText()
                .replace(Regex("/\\*.*?\\*/", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("//.*"), "")
            assertNull(name, Regex("\\b(Float|Double|toFloat|toDouble|sqrt|BreakIterator|Locale|java\\.time|java\\.text|System|Random)\\b").find(code)?.value)
        }
    }

    // region Traffic

    private val net = ScheduledServiceWorlds.nets[0]

    private fun world(vararg trains: DeadlockDetTrain, control: Boolean = true) = ScheduledTrafficEngine.World(
        ServicePathEngine.World(
            DepotEngine.World(net.plain, net.stations, trains = trains.toList(), isTrafficControlEnabled = control),
            net.geometry, net.speeds, foulingSpans = net.fouling,
        ),
    )

    private fun stop(station: Long, arrival: Long, departure: Long) = EmptyRunPlatScheduledStop(station, GameTime(arrival), GameTime(departure))

    private fun waiting(id: Long, edge: Long, way: InterlockingDirection, offset: Long, vararg stops: EmptyRunPlatScheduledStop) = DeadlockDetTrain(
        id, 0L, EmptyRunPlatPosition(InterlockingTraversal(edge, way), offset), movementRate = 1_024L, movementEnd = offset, timetable = stops.toList(),
        execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L), times = ServiceDwellTimes(GameTime.ZERO),
    )

    private val east = waiting(1L, 1L, FORWARD, 24_576L, stop(1L, 0L, 60L), stop(3L, 660L, 720L))
    private val west = waiting(2L, 3L, BACKWARD, 24_576L, stop(3L, 0L, 120L), stop(2L, 400L, 460L), stop(1L, 760L, 820L))

    /** GameCore's `testMeetUsesTheStationAtTheEndOfTheSingleTrack`. */
    @Test
    fun aMeetIsAtTheStationWhereTheSingleTrackEnds() {
        val wait = ScheduledTrafficEngine.scheduledTrafficWaits(world(east, west)).single()
        assertEquals(1L, wait.train)
        assertEquals(2L, wait.other)
        assertEquals(2L, wait.station)
        assertEquals(HeadwayOvWaitKind.MEET, wait.kind)
        assertEquals(20L, wait.clearance)
        assertEquals(420L, wait.departure.seconds)
        // GameCore's `testTerminalMeetUsesThirtySecondsOfClearance`.
        val ends = west.copy(timetable = listOf(stop(3L, 0L, 120L), stop(2L, 400L, 400L)))
        val last = ScheduledTrafficEngine.scheduledTrafficWaits(world(east, ends)).single()
        assertEquals(30L, last.clearance)
        assertEquals(430L, last.departure.seconds)
    }

    @Test
    fun withoutTrafficControlNothingIsPlanned() {
        val plan = ScheduledTrafficEngine.trafficPlan(world(east, west, control = false))
        assertTrue(plan.services.isEmpty())
        assertTrue(plan.waits.isEmpty())
        assertTrue(ScheduledTrafficEngine.scheduledTrafficWaits(world(east)).isEmpty())
    }

    /** As GameCore's `testAFirstCallOnTheMainIsNotAnAvailableOvertakingBerth`, on longer track: the times are those Swift 6.4.4 gave here. */
    @Test
    fun aTrainOnTheMainAtItsFirstCallIsNotOvertaken() {
        for (onLoop in listOf(false, true)) {
            val slow = waiting(1L, if (onLoop) 5L else 2L, FORWARD, if (onLoop) 40_960L else 73_728L, stop(2L, 0L, 30L), stop(3L, 540L, 660L))
            val fast = waiting(2L, 1L, FORWARD, 24_576L, stop(1L, 0L, 0L), stop(3L, 480L, 600L))
            val waits = ScheduledTrafficEngine.scheduledTrafficWaits(world(slow, fast))
            if (!onLoop) {
                assertTrue(waits.isEmpty())
                continue
            }
            val wait = waits.single()
            assertEquals(HeadwayOvWaitKind.OVERTAKE, wait.kind)
            assertEquals(1L, wait.train)
            assertEquals(272L, wait.departure.seconds)
            assertEquals(30L, wait.clearance)
        }
    }

    @Test
    fun aPlanIsKeptWhileNothingItReadsChangesAndIsAsFreshWhenItDoes() {
        val memo = ScheduledTrafficEngine.Memo()
        val before = world(east, west)
        val plan = ScheduledTrafficEngine.trafficPlan(before, memo)
        assertSame(plan, ScheduledTrafficEngine.trafficPlan(world(east, west), memo))
        val left = east.copy(execution = EmptyRunPlatExecution.TravellingToStop(1, 0L), times = ServiceDwellTimes(GameTime.ZERO, departure = GameTime(65L)))
        val later = world(left, west)
        val kept = ScheduledTrafficEngine.trafficPlan(later, memo)
        val fresh = ScheduledTrafficEngine.trafficPlan(later)
        assertEquals(fresh.waits, kept.waits)
        assertEquals(fresh.services, kept.services)
        val step = ScheduledTrafficEngine.TrafficPlan()
        memo.stepTraffic = step
        assertSame(step, ScheduledTrafficEngine.trafficPlan(later, memo))
    }

    /** Decision 2606, as GameCore's `testRunsThatAreOverAreLetGo`: each round's timetables are an hour on, so every run is new. */
    @Test
    fun runsThatAreOverAreLetGo() {
        fun DeadlockDetTrain.later(hours: Long) = copy(
            timetable = timetable.map { it.copy(arrival = GameTime(it.arrival.seconds + hours * 3_600L), departure = GameTime(it.departure.seconds + hours * 3_600L)) },
        )
        val memo = ScheduledTrafficEngine.Memo()
        for (round in 0L until 500L) {
            val now = world(east.later(round), west.later(round))
            val plan = ScheduledTrafficEngine.workedOut(now, memo)
            assertEquals(2, plan.services.size)
            assertTrue("round $round: ${memo.parts.points.size}", memo.parts.points.size <= ScheduledTrafficEngine.LEAST_KEPT_RUNS)
            assertTrue("round $round: ${memo.parts.nominalCount}", memo.parts.nominalCount <= ScheduledTrafficEngine.LEAST_KEPT_RUNS)
            if (round % 50L == 0L) {
                val fresh = ScheduledTrafficEngine.trafficPlan(now)
                assertEquals(fresh.waits, plan.waits)
                assertEquals(fresh.services, plan.services)
            }
        }
    }

    @Test
    fun aCopiedPlanChangesAlone() {
        val plan = ScheduledTrafficEngine.trafficPlan(world(east, west))
        val copy = plan.copy()
        copy.waits.clear()
        copy.services.removeAt(0)
        assertEquals(1, plan.waits.size)
        assertEquals(2, plan.services.size)
    }

    /**
     * As GameCore answers (Swift 6.4.4, run on the unmodified source): with
     * the next station's track closed, the other track is a siding going
     * forward and not going backward, for `trafficHasSiding` looks at the
     * `to` end of the edge after it whichever way it is entered.
     */
    @Test
    fun aSidingBeforeClosedTrackIsSeenGoingForwardOnly() {
        for ((closed, way, expected) in listOf(Triple(3L, FORWARD, true), Triple(1L, BACKWARD, false))) {
            val open = world()
            val shut = open.copy(ways = open.ways.copy(closed = setOf(closed)))
            val main = ServicePathEngine.berths(shut.ways, 2L, 0L).first { it.traversal == InterlockingTraversal(2L, way) }
            val train = TrafficTrain(DeadlockDetTrain(1L, 0L, timetable = listOf(stop(2L, 0L, 0L), stop(closed, 0L, 0L))))
            val point = TrafficPoint(2L, 0, 0L, 0L, 0L, true, main, 0L, 0L)
            assertEquals(expected, ScheduledTrafficEngine.trafficHasSiding(shut, point, train, HashMap()))
        }
    }

    // endregion

    // region Paths

    /** Holds [held], and what fouls it, as `BlockedTrack` does. */
    private class Held(val world: ServicePathEngine.World, val held: Set<LoopCrossingResource>) : ServicePathEngine.BlockedTrack {
        override val isEmpty: Boolean get() = held.isEmpty()

        override fun blocks(cover: Set<LoopCrossingResource>): Boolean = ServicePathEngine.fouls(world, cover, held)
    }

    @Test
    fun trackHeldByOthersIsAvoidedEitherWayItIsGiven() {
        val ways = world().ways
        val start = EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 24_576L)
        fun held(edge: Long) = ServicePathEngine.cover(ways, listOf(EmptyRunPlatStretch(InterlockingTraversal(edge, FORWARD), 50_000L, 60_000L)))
        for (blocked in listOf(emptySet(), held(2L), held(2L) + held(5L))) {
            val byTrack = ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, Held(ways, blocked))
            assertEquals(ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, blocked), byTrack)
            val asked = ServicePathEngine.pathAvoidingRefused(ways, start, 3L, 0L, Held(ways, blocked))
            assertEquals(byTrack, asked.path)
            assertEquals(blocked.isEmpty(), asked.refused.isEmpty())
            assertTrue(asked.refused.all { ServicePathEngine.fouls(ways, it, blocked) })
        }
        val free = Held(ways, emptySet())
        assertEquals(listOf(2L, 3L), ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, free)!!.traversals.map { it.edge })
        assertEquals(listOf(4L, 5L, 6L, 3L), ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, Held(ways, held(2L)))!!.traversals.map { it.edge })
        assertEquals(listOf(4L, 5L, 6L, 3L), ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, free) { it.edge == 2L }!!.traversals.map { it.edge })
        assertNull(ServicePathEngine.pathAvoiding(ways, start, 3L, 0L, Held(ways, held(2L) + held(5L))))
    }

    /** GameCore stops the game where a cost overflows; the port throws. */
    @Test
    fun aCostTooGreatToAddThrows() {
        val ways = world().ways
        val start = EmptyRunPlatPosition(InterlockingTraversal(1L, FORWARD), 24_576L)
        assertThrows(ArithmeticException::class.java) {
            ServicePathEngine.trafficPath(ways, start, 3L, 0L, edgePenalty = mapOf(1L to Long.MAX_VALUE, 2L to Long.MAX_VALUE, 4L to Long.MAX_VALUE))
        }
    }

    // endregion

    // region Lines

    private fun line(stops: Int, ring: Boolean = false) =
        ServiceLine(ServiceLineEngine.LineID(1L), "L", (1L..stops).map(::StationID), isRing = ring)

    @Test
    fun aRingsLapsStartAtAnyStop() {
        val ring = line(4, ring = true).copy(trains = listOf(TrainID(1), TrainID(2), TrainID(3)))
        assertEquals(listOf(2, 3, 0, 1, 2), ring.ringCalls(INNER, 2))
        assertEquals(listOf(2, 1, 0, 3, 2), ring.ringCalls(OUTER, 2))
        assertEquals(listOf(0, 1, 2, 3, 4), ring.ringCalls(INNER, 4))
        assertEquals(INNER, ring.ringDirection(TrainID(1)))
        assertEquals(OUTER, ring.ringDirection(TrainID(2)))
        assertNull(ring.ringDirection(TrainID(9)))
        assertEquals(listOf(TrainID(1), TrainID(3)), ring.ringTrains(INNER))
        for (from in listOf(-1, 5)) assertThrows(IllegalArgumentException::class.java) { ring.ringCalls(INNER, from) }
        assertThrows(IllegalArgumentException::class.java) { ring.ringCalls(OUTER, 4) }
        assertThrows(IllegalArgumentException::class.java) { ring.ringCallsToFirst(INNER, 5) }
    }

    @Test
    fun aLineLosesTheStationTakenAwayAndNoneWhenTooFewAreLeft() {
        assertEquals(listOf(1L, 3L), assertNotNullValue(line(3).removingStation(StationID(2))).line.stops.map { it.rawValue })
        assertNull(line(2).removingStation(StationID(2)))
        assertNull(line(3, ring = true).removingStation(StationID(2)))
    }

    private fun <T : Any> assertNotNullValue(value: T?): T {
        assertNotNull(value)
        return value!!
    }

    /** Swift's `Int` has 64 bits: a long round trip is shared between more trains than 32 hold. */
    @Test
    fun trainsAreCountedAsWideAsSwifts() {
        val every = TargetHeadways(peak = 2L)
        val lap = 1L shl 40
        assertEquals(ServiceLineEngine.Service(1L shl 39, 2L), ServiceLine.service(TrainsInService.NONE, every, ServiceLevel.PEAK, lap))
        assertEquals(ServiceLineEngine.Service(1L shl 40, 2L), ServiceLine.ringService(TrainsInService.NONE, every, ServiceLevel.PEAK, lap))
        assertNull(ServiceLine.service(TrainsInService.NONE, TargetHeadways.NONE, ServiceLevel.PEAK, lap))
    }

    @Test
    fun valuesOutsideTheirRangeAreRefused() {
        assertNull(ServiceLineEngine.LineColor.of(-1L))
        assertNull(ServiceLineEngine.LineColor.of(0x100_0000L))
        assertNull(ServiceLineEngine.LineCode.of("ABCD"))
        assertNull(ServiceLineEngine.LineCode.of(""))
        assertTrue(ServiceWindow.Hours(1_439, 1_800).isValid)
        assertFalse(ServiceWindow.Hours(0, 1_801).isValid)
        assertFalse(ServiceWindow.Hours(60, 60).isValid)
        // Open until 1:00 the next morning.
        assertTrue(ServiceWindow.Hours(300, 1_500).contains(59))
        assertFalse(ServiceWindow.Hours(300, 1_500).contains(60))
        assertFalse(ServiceDay(emptyList()).isValid)
        assertThrows(IllegalArgumentException::class.java) { ServiceDay(emptyList()).level(0) }
        assertEquals(1_439, ServiceLineEngine.minuteOfDay(GameTime(-1L)))
        val text = MultiRegionJson.encode(line(2))
        assertEquals(line(2), ServiceLine.fromJson(text))
        assertThrows(MultiRegionDecodingException::class.java) { ServiceLine.fromJson(text.replace("\"stops\":[1,2]", "\"stops\":[1,1]")) }
    }

    // endregion
}
