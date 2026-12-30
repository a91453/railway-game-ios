package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Drive
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * Decision 2405: the track a run driven by hand goes along on Android and what it is taken over
 * with, ported from `ManualDriveTrack.swift`, `TrainTrackReach.swift` and
 * `ManualDriveRun.takeOver` (`ManualDriveSession.swift`). GameCoreC tells nothing of a run's
 * length, limits or grades, so they are read out of the save GameCore writes; the world itself is
 * never touched. Reading takes a while and the game goes on meanwhile, so what was read is kept as
 * a [ManualDriveLeg] and the run is taken over at the game second it is by then.
 */

/** The track from behind a train's tail to a little past its next stop, tail end first, in world units on the plan. */
internal class ManualDriveTrack(
    private val points: List<Point3D>,
    /** Where the head was when the track was read. */
    val origin: Double,
    /** The stretches in a tunnel, along the track. */
    private val tunnels: List<ClosedFloatingPointRange<Double>>,
) {
    init {
        require(points.size > 1) { "a track needs two points" }
    }

    private val distances = distancesOf(points)
    val length: Double get() = distances.last()

    /** The last point at or before [distance], short of the last one. */
    private fun segment(distance: Double): Int {
        var low = 0
        var high = distances.size - 2
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (distances[middle] <= distance) low = middle else high = middle - 1
        }
        return low
    }

    /** The place [distance] along the track; past either end, straight on from it. */
    fun at(distance: Double): Point3D {
        val index = segment(distance)
        val a = points[index]
        val b = points[index + 1]
        val share = (distance - distances[index]) / (distances[index + 1] - distances[index])
        // The climb is not carried on past the ends.
        val rise = share.coerceIn(0.0, 1.0)
        return Point3D(a.x + (b.x - a.x) * share, a.y + (b.y - a.y) * share, a.z + (b.z - a.z) * rise)
    }

    /** The way the track runs there, radians, +x toward +y (the scene's +x toward +z). */
    fun yaw(distance: Double): Double {
        val index = segment(distance)
        return atan2(points[index + 1].y - points[index].y, points[index + 1].x - points[index].x)
    }

    fun isInTunnel(distance: Double): Boolean = tunnels.any { distance in it }

    /** How far along the track the point nearest ([x], [y]) is; `null` when that is over [ON_TRACK_METRES] away. */
    fun nearest(x: Double, y: Double, within: Double = ON_TRACK_METRES * UNITS): Double? {
        var nearest = Double.POSITIVE_INFINITY
        var along = 0.0
        for (index in 0 until points.size - 1) {
            val a = points[index]
            val b = points[index + 1]
            val abx = b.x - a.x
            val aby = b.y - a.y
            val share = (((x - a.x) * abx + (y - a.y) * aby) / (abx * abx + aby * aby)).coerceIn(0.0, 1.0)
            val dx = x - a.x - abx * share
            val dy = y - a.y - aby * share
            val distance = dx * dx + dy * dy
            if (distance < nearest) {
                nearest = distance
                along = distances[index] + (distances[index + 1] - distances[index]) * share
            }
        }
        return along.takeIf { nearest <= within * within }
    }

    /**
     * How the way climbs under a train [trainLength] world units long, every
     * [ManualDriveEngine.GRADE_STEP_METRES] on from [from]; empty for a level way.
     */
    fun grades(from: Double, trainLength: Double): List<Double> {
        val step = ManualDriveEngine.GRADE_STEP_METRES * UNITS
        val count = (max(0.0, length - from) / step).toInt() + 1
        val body = max(trainLength, UNITS)
        val grades = List(count) { index ->
            val head = min(from + index * step, length)
            val tail = max(0.0, head - body)
            if (head > tail) (height(head) - height(tail)) / (head - tail) else 0.0
        }
        return if (grades.any { it != 0.0 }) grades else emptyList()
    }

    /** The rail's height there in whole world units, as the world keeps it (`DrivenRunTrack.coordinate(at:)`). */
    private fun height(distance: Double): Double {
        val index = segment(distance)
        return points[index].z + DisplayTextEngine.swiftRounded(at(distance).z - points[index].z)
    }

    companion object {
        const val UNITS: Double = 64.0

        /** How much track past the stopping point is read, metres: more than a run may overrun and half a car. */
        const val PAST_STOP_METRES: Long = 120

        /** The world's train is taken to be on the run's track within this of it, metres. */
        const val ON_TRACK_METRES: Double = 20.0

        /** A clear track that ends within this of the stopping point is clear to it, metres. */
        const val CLEAR_TO_STOP_METRES: Double = 5.0

        /** How much track past its tail is read, metres: two cars. */
        private const val BEHIND_METRES = 50L

        internal fun distancesOf(points: List<Point3D>): DoubleArray {
            val distances = DoubleArray(points.size)
            for (index in 1 until points.size) distances[index] = distances[index - 1] + points[index - 1].horizontalDistance(points[index])
            return distances
        }

        /** The track of [train], [remaining] world units short of its stop, and how far along it the stop is; `null` off the track. */
        fun read(train: Train, network: RailwayNetworkEngine.RailwayNetwork, remaining: Long): Pair<ManualDriveTrack, Double>? {
            val position = train.position ?: return null
            val toStop = max(remaining, 1L)
            val back = Walk(network, position) ?: return null
            back.behind(train, Math.addExact(train.length, BEHIND_METRES * WorldCoordinate.UNITS_PER_METRE))
            val front = Walk(network, position) ?: return null
            front.ahead(train, toStop)
            val past = Walk(network, position) ?: return null
            past.ahead(train, toStop + PAST_STOP_METRES * WorldCoordinate.UNITS_PER_METRE)
            if (past.points.size < 2) return null
            val origin = distancesOf(back.points).last()
            val points = back.points.asReversed() + past.points.drop(1)
            val tunnels = back.tunnels.map { origin - it.endInclusive..origin - it.start } + past.tunnels.map { origin + it.start..origin + it.endInclusive }
            return ManualDriveTrack(points, origin, tunnels) to origin + distancesOf(front.points).last()
        }

        /** Goes along [train]'s way from its head, telling [visit] each edge's travelled stretch, until [visit] says no or the track ends. */
        fun goAhead(
            train: Train,
            network: RailwayNetworkEngine.RailwayNetwork,
            visit: (traversal: TrackTraversal, from: Long, length: Long) -> Boolean,
        ): Boolean {
            val position = train.position ?: return true
            var traversal = position.traversal
            var from = position.offset
            val planned = QuadVehiclePoseEngine.World(network, listOf(train)).pathAhead(train.id).iterator()
            while (true) {
                val length = network.lengthOfEdge(traversal.edge) ?: return true
                if (!visit(traversal, from, length)) return false
                val ways = network.transitions(traversal)
                val wanted = if (planned.hasNext()) planned.next() else null
                traversal = ways.firstOrNull { it == wanted } ?: ways.firstOrNull() ?: return true
                from = 0
            }
        }
    }

    /** A walk along the network from a train's head: the points passed, and where it was in a tunnel. */
    private class Walk private constructor(private val network: RailwayNetworkEngine.RailwayNetwork, head: Point3D) {
        val points = arrayListOf(head)
        val tunnels = ArrayList<ClosedFloatingPointRange<Double>>()
        private var walked = 0L

        fun ahead(train: Train, reach: Long) {
            goAhead(train, network) { traversal, from, length ->
                val to = min(length, from + reach - walked)
                along(traversal, from, to)
                walked < reach
            }
        }

        fun behind(train: Train, reach: Long) {
            val position = train.position ?: return
            var traversal = position.traversal
            var from = position.offset
            val trail = train.trailEdges.iterator()
            while (true) {
                along(traversal, from, max(0L, from - (reach - walked)))
                if (walked >= reach) return
                val edge = network.edge(traversal.edge) ?: return
                val node = network.node(edge.start(traversal.direction)) ?: return
                // Its trail first; past it, the lowest numbered edge a train could have come by.
                val id = (if (trail.hasNext()) trail.next() else node.ends.firstOrNull { traversal.edge in it.exits }?.edge) ?: return
                val before = network.edge(id) ?: return
                traversal = before.traversalLeaving(node.id)?.reversed ?: return
                from = before.length
            }
        }

        /** Along [traversal] from [from] to [to], both measured the way it travels; [to] may be the lesser. */
        private fun along(traversal: TrackTraversal, from: Long, to: Long) {
            val geometry = network.geometry(traversal.edge) ?: return
            val isForward = traversal.direction == TrackEdgeDirection.FORWARD
            val a = if (isForward) from else geometry.length - from
            val b = if (isForward) to else geometry.length - to
            val between = geometry.distances.indices.filter { geometry.distances[it] > min(a, b) && geometry.distances[it] < max(a, b) }
            for (index in if (a < b) between else between.asReversed()) add(geometry.points[index])
            add(geometry.location(b).position)
            for (span in network.edge(traversal.edge)?.sectionSpans.orEmpty()) {
                if (span.kind != TrackSectionKind.TUNNEL) continue
                val near = max(span.start, min(a, b))
                val far = min(span.end, max(a, b))
                if (near >= far) continue
                val start = walked + if (a < b) near - a else a - far
                tunnels += start.toDouble()..(start + far - near).toDouble()
            }
            walked += max(a, b) - min(a, b)
        }

        private fun add(coordinate: WorldCoordinate) {
            val point = Point3D(coordinate)
            // The next stretch starts where the last ended.
            if (points.last().horizontalDistance(point) > 0) points += point
        }

        companion object {
            operator fun invoke(network: RailwayNetworkEngine.RailwayNetwork, position: TrainCorePosition): Walk? =
                QuadVehiclePoseEngine.World(network).location(position)?.let { Walk(network, Point3D(it.position)) }
        }
    }
}

/** Where the 3D scene's origin is in the world: scene metres are world units less it, over 64. */
internal data class ManualDriveScene(val originX: Double, val originY: Double) {
    fun x(point: Point3D): Double = (point.x - originX) / ManualDriveTrack.UNITS
    fun y(point: Point3D): Double = point.z / ManualDriveTrack.UNITS + RAIL_LIFT
    fun z(point: Point3D): Double = (point.y - originY) / ManualDriveTrack.UNITS

    companion object {
        /** `Scene3DBuilder.railLift`. */
        const val RAIL_LIFT: Double = 0.85

        /** From a train's head in the world and where GameCore drew it at that same moment. */
        fun of(head: WorldCoordinate, sceneX: Double, sceneZ: Double): ManualDriveScene =
            ManualDriveScene(head.x - sceneX * ManualDriveTrack.UNITS, head.y - sceneZ * ManualDriveTrack.UNITS)
    }
}

/** A run of a train to its next stop as the world had it when it was read: enough to take it over a little later. */
internal class ManualDriveLeg(
    val train: Train,
    /** The game second it was read at. */
    private val readAt: Long,
    private val run: ServiceRun,
    private val curve: ServiceRunCurve,
    val track: ManualDriveTrack,
    /** Where along [track] the stop is. */
    private val stop: Double,
    val scene: ManualDriveScene,
    private val rail: ManualDriveEngine.Rail,
    private val network: RailwayNetworkEngine.RailwayNetwork,
    private val isTrafficControlled: Boolean,
) {
    /** The game second the train really left at, which tells one leg from the next. */
    val departure: Long = train.times?.departure?.seconds ?: run.start.seconds

    sealed interface TakeOver {
        /** [origin]: where along the track the run begins. */
        class Taken(val drive: Drive, val origin: Double) : TakeOver

        /** Under 300 m are left, or it has arrived: the next run is waited for. */
        data object TooNear : TakeOver

        /** Faster than it could still be stopped from by hand; it may not be a moment later. */
        data object TooFast : TakeOver
    }

    private fun covered(at: Long): Long = min(run.length, curve.distance(max(0L, at - run.start.seconds) * 1_000))

    /** Where along [track] the world's own train is at game second [at]. */
    fun along(at: Long): Double = track.origin + (covered(at) - covered(readAt))

    /** Takes the run over at game second [now] (`ManualDriveRun.takeOver`). */
    fun takeOver(now: Long, assists: Boolean, protects: Boolean): TakeOver {
        val elapsed = max(0L, now - run.start.seconds)
        val covered = covered(now)
        if (elapsed >= run.seconds || run.length - covered < SHORTEST_METRES * WorldCoordinate.UNITS_PER_METRE) return TakeOver.TooNear
        val units = ManualDriveTrack.UNITS
        val limits = run.limits.filter { it.end > covered }.map {
            ManualDriveEngine.Limit((it.start - covered) / units, (it.end - covered) / units, it.speed / 3.6)
        }
        val origin = along(now)
        val performance = ManualDriveEngine.Train.of(train.performance, train.type)
        val timetable = ManualDriveEngine.Course(
            stop = (stop - origin) / units, limits = limits, scheduled = (run.seconds - elapsed).toDouble(),
            grades = track.grades(origin, train.length.toDouble()), rail = rail,
        )
        val allowance = ManualDriveEngine.allowance(performance, timetable, timetableSpeeds(elapsed))
        val drive = Drive(
            train = performance, course = timetable.copy(scheduled = timetable.scheduled + allowance),
            speed = speedAt(elapsed), assists = assists, protects = protects,
        )
        val allowed = drive.pattern()
        if (allowed != null && drive.speed > allowed.speed) return TakeOver.TooFast
        drive.setSignal(clearEnd(train)?.let { it - (origin - track.origin) / units })
        return TakeOver.Taken(drive, origin)
    }

    /** How fast the timetable's train runs in each second from [elapsed] to its arrival, m/s. */
    private fun timetableSpeeds(elapsed: Long): List<Double> {
        var last = curve.distance(elapsed * 1_000)
        return (elapsed + 1..run.seconds).map { second ->
            val now = curve.distance(second * 1_000)
            ((now - last) / ManualDriveTrack.UNITS).also { last = now }
        }
    }

    /** `GameWorld.trainSpeedKMH(of:)`, in m/s: over the second around it. */
    private fun speedAt(elapsed: Long): Double {
        if (elapsed <= 0) return 0.0
        val first = max(0L, elapsed * 1_000 - 500)
        val last = min(curve.duration, elapsed * 1_000 + 500)
        if (last <= first) return 0.0
        return (curve.distance(last) - curve.distance(first)) * 1_000.0 / (ManualDriveTrack.UNITS * (last - first))
    }

    /**
     * How many metres past where [track] was read the way kept clear for [latest], this train as the
     * world has it now, ends (`ManualDriveTrack.clearEnd(in:)`); `null` when it is clear to the stop, and
     * whenever the world does not say.
     */
    fun clearEnd(latest: Train): Double? {
        if (!isTrafficControlled || latest.execution != train.execution || latest.execution !is ServiceDwellExecution.TravellingToStop) return null
        val head = latest.position?.let { QuadVehiclePoseEngine.World(network).location(it) }?.position ?: return null
        val headAlong = track.nearest(head.x.toDouble(), head.y.toDouble()) ?: return null
        val reserved = latest.reservation.filterIsInstance<TrackResource.Span>().map { it.span }.groupBy { it.edge }
        if (reserved.isEmpty()) return null
        var clear = 0L
        val most = max(0.0, track.length - headAlong).toLong() + 1
        var isHeld = false
        ManualDriveTrack.goAhead(latest, network) { traversal, from, length ->
            var reach = from
            val spans = reserved[traversal.edge].orEmpty()
                .map { if (traversal.direction == TrackEdgeDirection.FORWARD) it.start to it.end else length - it.end to length - it.start }
                .sortedBy { it.first }
            for ((start, end) in spans) {
                if (end <= reach) continue
                if (start > reach) break
                reach = end
            }
            clear += max(0L, min(reach, length) - from)
            isHeld = reach < length
            !isHeld && clear < most
        }
        // The track's end is no signal, nor is the end of what was read.
        if (!isHeld) return null
        val end = headAlong + clear
        return if (end < stop - ManualDriveTrack.CLEAR_TO_STOP_METRES * ManualDriveTrack.UNITS) (end - track.origin) / ManualDriveTrack.UNITS else null
    }

    /**
     * [cars], as GameCore stands them now, stood along [track] instead with the head at [head]: each its
     * pitch long less half a gap at either end, the first half a car ahead of the head. A car's lean is left
     * out: it is the track's where the world's own train is.
     */
    fun stand(cars: List<CarPose3DV1>, head: Double): List<CarPose3DV1> {
        val pitch = train.carPitch.toDouble()
        val trim = min(CAR_GAP, pitch / 2) / 2
        return cars.map { car ->
            val front = head + pitch / 2 - car.carIndex * pitch - trim
            val back = front + 2 * trim - pitch
            val a = track.at(front)
            val b = track.at(back)
            val hidden = listOf(front, back).count(track::isInTunnel)
            car.copy(
                tunnelVisibilityRaw = when (hidden) {
                    0 -> TunnelVisibility.VISIBLE
                    1 -> TunnelVisibility.PARTIAL
                    else -> TunnelVisibility.HIDDEN
                }.rawValue,
                flags = car.flags and (1 shl CarPose3DV1.CANT_SPAN_SHIFT) - 1,
                frontX = scene.x(a).toFloat(), frontY = scene.y(a).toFloat(), frontZ = scene.z(a).toFloat(),
                backX = scene.x(b).toFloat(), backY = scene.y(b).toFloat(), backZ = scene.z(b).toFloat(),
            )
        }
    }

    companion object {
        /** A run is taken over only with this much of it left, metres. */
        const val SHORTEST_METRES: Long = 300

        /** `QuadCarPoseStream.defaultGap`, world units. */
        private const val CAR_GAP = 0.6 * ManualDriveTrack.UNITS
    }
}

/** What a save says of a train a player wants to drive. */
internal class ManualDriveReading(
    val train: Train,
    /** Its run to its next stop; `null` while it stands at one. */
    val leg: ManualDriveLeg?,
    /** Whether it leaves again after the stop it is at or runs to. */
    val hasMoreStops: Boolean,
) {
    companion object {
        private val SAVED = JsonOutline.of(
            "world" to JsonOutline.of(
                "clock" to JsonOutline.of("now" to JsonOutline.WHOLE),
                "network" to JsonOutline.WHOLE,
                "trains" to JsonOutline.WHOLE,
                "trafficControl" to JsonOutline.WHOLE,
                "disruptions" to JsonOutline.WHOLE,
                "geoAnchor" to JsonOutline.WHOLE,
            ),
        )
        private val SAVED_TRAINS = JsonOutline.of("world" to JsonOutline.of("trains" to JsonOutline.WHOLE))

        /**
         * Train [trainId] in [save], drawn by GameCore at ([sceneX], [sceneZ]) at that moment; `null` for one with
         * no timetable, off the track, or in a save that does not read.
         */
        fun of(save: ByteArray, trainId: Long, sceneX: Double, sceneZ: Double): ManualDriveReading? = try {
            read(save, trainId, sceneX, sceneZ)
        } catch (_: MultiRegionDecodingException) {
            null
        } catch (_: ArithmeticException) {
            null
        }

        /** Train [trainId] alone, for a look at what is kept clear for it now ([ManualDriveLeg.clearEnd]). */
        fun trainOf(save: ByteArray, trainId: Long): Train? = try {
            (SAVED_TRAINS.read(save) as? JsonValue.Object)?.obj("world")?.let { train(it, trainId) }
        } catch (_: MultiRegionDecodingException) {
            null
        }

        private fun train(world: JsonValue.Object, trainId: Long): Train? =
            world.objects("trains")?.firstOrNull { it.long("id") == trainId }?.let { Train.fromJson(it) }

        private fun read(save: ByteArray, trainId: Long, sceneX: Double, sceneZ: Double): ManualDriveReading? {
            val world = (SAVED.read(save) as? JsonValue.Object)?.obj("world") ?: return null
            val now = world.obj("clock")?.long("now") ?: return null
            val train = train(world, trainId) ?: return null
            val execution = train.execution ?: return null
            if (train.position == null) return null
            val hasMoreStops = execution.stop + 1 < train.timetable.size || train.timetablePeriod != null
            if (execution !is ServiceDwellExecution.TravellingToStop || train.times?.run == null) return ManualDriveReading(train, null, hasMoreStops)
            val network = RailwayNetworkEngine.RailwayNetwork.fromJson(world.members["network"] ?: return null)
            val scene = sceneOf(train, network, sceneX, sceneZ) ?: return null
            val leg = leg(train, network, now, scene, rail(world, now), isTrafficControlled = world.bool("trafficControl") == true) ?: return null
            return ManualDriveReading(train, leg, hasMoreStops)
        }

        /** The scene of a [world] whose train [trainId] GameCore drew at ([sceneX], [sceneZ]); every train of it is in the same one. */
        fun sceneOf(world: GameWorldEngine.GameWorld, trainId: Long, sceneX: Double, sceneZ: Double): ManualDriveScene? =
            GameWorldEngine.train(world, TrainID(trainId))?.let { sceneOf(it, world.network, sceneX, sceneZ) }

        private fun sceneOf(train: Train, network: RailwayNetworkEngine.RailwayNetwork, sceneX: Double, sceneZ: Double): ManualDriveScene? =
            train.position?.let { QuadVehiclePoseEngine.World(network).location(it) }?.let { ManualDriveScene.of(it.position, sceneX, sceneZ) }

        /** The run [train] of [world] is on; `null` while it stands at a stop. */
        fun legOf(train: Train, world: GameWorldEngine.GameWorld, scene: ManualDriveScene): ManualDriveLeg? {
            val now = world.clock.now.seconds
            return leg(train, world.network, now, scene, rail(world.disruptions, world.geoAnchor, now), world.isTrafficControlEnabled)
        }

        private fun leg(
            train: Train, network: RailwayNetworkEngine.RailwayNetwork, now: Long, scene: ManualDriveScene, rail: ManualDriveEngine.Rail,
            isTrafficControlled: Boolean,
        ): ManualDriveLeg? {
            val run = train.times?.run
            if (train.execution !is ServiceDwellExecution.TravellingToStop || run == null) return null
            val service = ServiceRun(run.start, run.length, run.seconds, run.limits)
            val curve = service.curve(train.performance.toRollingStockPerformance()) ?: return null
            val covered = min(run.length, curve.distance(max(0L, now - run.start.seconds) * 1_000))
            val (track, stop) = ManualDriveTrack.read(train, network, run.length - covered) ?: return null
            return ManualDriveLeg(
                train = train, readAt = now, run = service, curve = curve, track = track, stop = stop, scene = scene, rail = rail,
                network = network, isTrafficControlled = isTrafficControlled,
            )
        }

        /** The rail's grip under the world's weather today (`ManualDrive.Rail.init(world:)`). */
        private fun rail(world: JsonValue.Object, now: Long): ManualDriveEngine.Rail {
            val disruptions = world.obj("disruptions")?.let(HolidayDisruptions::fromJson)
            return rail(disruptions, world.obj("geoAnchor")?.let(GeoAnchorEngine::fromJson), now)
        }

        private fun rail(disruptions: HolidayDisruptions?, anchor: GeoAnchor?, now: Long): ManualDriveEngine.Rail {
            if (disruptions == null) return ManualDriveEngine.Rail.DRY
            val sky = WeatherEngine.World(disruptions = disruptions, geoAnchor = anchor)
            val today = now.floorDiv(GameTime.SECONDS_PER_DAY)
            val isTyphoon = WeatherEngine.typhoons(sky, today).any { it.isActive(today) }
            return rail(if (isTyphoon) null else WeatherEngine.weather(sky, today), isSnowy = anchor != null && anchor.latitude >= SNOW_LATITUDE)
        }

        /** [weather] `null` for a typhoon; [isSnowy] on a map under snow. */
        internal fun rail(weather: WeatherEngine.Weather?, isSnowy: Boolean): ManualDriveEngine.Rail = when {
            weather == WeatherEngine.Weather.CLEAR -> ManualDriveEngine.Rail.DRY
            isSnowy -> ManualDriveEngine.Rail.SNOW
            weather == WeatherEngine.Weather.RAIN -> ManualDriveEngine.Rail.WET
            else -> ManualDriveEngine.Rail.STORM
        }

        /** `Map3DRegionLook.snow`: from 60° north, ten-millionths of a degree. */
        private const val SNOW_LATITUDE = 600_000_000L
    }
}
