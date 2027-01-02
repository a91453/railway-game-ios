package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldEngine.LineID
import io.github.a91453.railwaygame.GameWorldOperationsEngine as Ops
import io.github.a91453.railwaygame.LineAcquisitionEngine as Ledger
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference as Preference
import io.github.a91453.railwaygame.LineRunsEngine.LineRun
import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionRoutes as Routes
import kotlin.math.roundToLong

/** Build on a private copy. Only a completed purchase returns the updated world. */
internal object RealLineAcquisitionBuild {
    data class NodeAt(val piece: Int, val node: Int)
    data class Fold(val edge: Int, val turnout: Int)
    data class Gap(val from: Int, val to: Int)
    data class Piece(
        val nodes: List<WorldCoordinate>, val curves: List<TrackClearanceCurve>, val distances: List<Double>,
        val structure: TrackProfileStructure, val together: Boolean, val ground: List<CatalogPlanPoint>,
        val start: NodeAt? = null, val end: NodeAt? = null, val startsOnTrack: Boolean? = null,
        val crossings: List<Int>? = null, val structures: List<TrackProfileStructure>? = null,
        val mountain: Boolean? = null, val folds: List<Fold>? = null, val gaps: List<Gap>? = null,
        val lane: LineRunsEngine.RunLane? = null, val up: Boolean? = null,
    )
    data class Joining(val line: String, val stop: Int, val at: WorldCoordinate, val inbound: WorldCoordinate? = null)
    data class PieceAt(val piece: Int, val distance: Double)
    data class Stop(
        val name: String, val at: CatalogPlanPoint, val existing: StationID?, val demand: StationDemand, val signal: Boolean? = null,
    )
    data class Platform(val stop: Int, val at: PieceAt, val length: Long)
    data class Start(
        val name: String, val at: PieceAt, val forward: Boolean, val onPlatform: TrackPlatform? = null, val slot: Int? = null,
    )
    data class Depot(
        val name: String, val at: CatalogPlanPoint, val platforms: List<PieceAt>, val length: Long, val lengths: List<Long>? = null,
    )
    data class ThroughService(
        val realLine: String, val lineName: String, val color: GameWorldEngine.LineColor?,
        val beforeJoin: List<StationID>, val ownStops: List<Int>, val runs: List<LineRun>, val cars: Int,
        val trainType: RollingStockType, val trains: List<Start>, val depots: List<StationID>? = null, val takesRuns: List<Int>? = null,
    )
    data class Acquisition(
        val realLine: String, val pieces: List<Piece>, val stops: List<Stop>, val platforms: List<Platform>,
        val lineName: String, val color: GameWorldEngine.LineColor?, val runs: List<LineRun>,
        val trains: List<Start>, val cars: Int, val trainType: RollingStockType?, val dailyRiders: Long,
        val tiles: List<ZoningTile>? = null, val tier: Ledger.Tier? = null,
        val depot: Depot? = null, val moreDepots: List<Depot>? = null, val clearing: List<TrackEdgeID>? = null,
        val ring: Boolean? = null, val joins: Joining? = null, val through: ThroughService? = null,
        /** Decision 2565: turns the world's block sections on, first. */
        val blockSections: Boolean? = null,
    ) {
        val trainsBought get() = trains.size + through?.trains.orEmpty().size
        val weekdayTrains get() = runs.count { it.days and 8 != 0 }
        val metres: Long get() {
            val main = pieces.firstOrNull() ?: return 0
            val length = if (ring == true) {
                pieces.take(3).filterIndexed { i, _ -> i != 1 }.sumOf { it.distances.lastOrNull() ?: 0.0 }
            } else {
                val folded = main.folds.orEmpty().fold(0.0) { sum, fold ->
                    val end = main.distances.getOrNull(fold.edge + 1) ?: return@fold sum
                    val start = main.distances.getOrNull(fold.turnout) ?: return@fold sum
                    sum + end - start
                }
                (main.distances.lastOrNull() ?: 0.0) - folded - 520 * Engine.METRE
            }
            return maxOf(0L, (length / Engine.METRE).toLong())
        }
    }

    data class Price(val land: Money, val building: Money, val trains: Money, val riders: Money) {
        val total get() = land + building + trains + riders
    }
    data class Purchase(val world: GameWorld, val line: LineID, val price: Price)

    fun startsToday(time: GameTime) = Ledger.firstServiceDay(time) == GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    /** Operations provided by other presentation modules. All mutations target the supplied copy. */
    interface Environment {
        /** Decision 2354: whether the line bought pays no monthly fee (`RealLineLaying.waivesMonthlyFee`): the high-speed demo's. */
        val waivesMonthlyFee: Boolean get() = false
        /** Decision 1754: whether the depots of `RealLineDepotSite.bought` are laid (`RealLineLaying.laysRealDepots`); off, the line's own yards. */
        val laysRealDepots: Boolean get() = true
        fun buyTile(world: GameWorld, tile: ZoningTile): GameErrorOutcome<Unit>
        fun readLand(world: GameWorld)
        fun readGround(world: GameWorld, points: List<CatalogPlanPoint>): GameErrorOutcome<Unit>
        fun edgeUnder(world: GameWorld, at: WorldCoordinate): Pair<TrackEdgeID, Long>? =
            RealLineJoiningEngine.edgeUnder(at, world)?.let { it.edge to it.distance }
        fun stateTrack(world: GameWorld, lay: () -> Unit): GameErrorOutcome<Unit>
        fun stationDemand(world: GameWorld, station: StationID, demand: StationDemand): GameErrorOutcome<Unit>
        fun kyushuFares(world: GameWorld): GameErrorOutcome<Unit>
        fun joinedRoutes(world: GameWorld, plan: Acquisition, stations: List<StationID>): GameErrorOutcome<List<Preference>> {
            val join = plan.joins ?: return GameErrorOutcome.Done(emptyList())
            return RealLineJoiningEngine.routesOnTrack(
                RealLineJoiningEngine.Joining(join.line, join.stop, join.at, join.inbound),
                stations, world, Engine.keepsRight(plan.realLine),
            )
        }
        fun throughRoutes(world: GameWorld, plan: Acquisition, stations: List<StationID>, platforms: Map<Int, List<TrackPlatform>>): GameErrorOutcome<List<Preference>>
        fun corridorPlatforms(world: GameWorld, plan: Acquisition, stations: List<StationID>): List<TrackPlatform>
        fun updateCorridors(world: GameWorld, plan: Acquisition, line: LineID, before: GameWorld): GameErrorOutcome<Unit>
    }

    private class Refusal(val error: GameError) : RuntimeException()
    private fun invalid(): Nothing = throw Refusal(GameError.InvalidTrackGeometry)
    private fun <T> GameErrorOutcome<T>.get(): T = when (this) {
        is GameErrorOutcome.Done -> value
        is GameErrorOutcome.Refused -> throw Refusal(error)
    }

    fun build(plan: Acquisition, before: GameWorld, environment: Environment, recording: Boolean = true): GameErrorOutcome<Purchase> =
        try {
            val draft = before.deepCopy()
            draft.trackEditDepth++
            val purchase = Builder(plan, draft, environment).buildStepByStep(before, recording)
            draft.trackEditDepth--
            GameWorldEngine.DefaultOps.INSTANCE.abandonUnservedPassengers(draft)
            GameErrorOutcome.Done(purchase)
        } catch (failure: Refusal) {
            GameErrorOutcome.Refused(failure.error)
        }

    private class Builder(val plan: Acquisition, val world: GameWorld, val env: Environment) {
        val nodes = mutableListOf<List<TrackNodeID>>()
        val edges = mutableListOf<List<TrackEdgeID>>()
        val platforms = mutableMapOf<Int, MutableList<TrackPlatform>>()
        val shapes = GameWorldEngine.TrackShapes()
        val network = object : Routes.Network {
            override fun length(edge: TrackEdgeID) = world.network.lengthOfEdge(edge)
            override fun transitions(after: TrackTraversal) = world.network.transitions(after)
        }
        val system = plan.realLine.substringBefore(':')
        val stateTrack = Engine.runsOnStateTrack(plan.realLine)
        val movesHandles = plan.realLine in setOf("kumamotocity:B", "jrwest:S", "nankai:NKA", "hanshin:HSN") || plan.pieces.any { it.gaps != null }
        val performance = when {
            system in setOf("kumamotocity", "nagasakitram", "kagoshimatram") -> TrainPerformance.METRO.copy(topSpeed = 40)
            plan.trainType != RollingStockType.HIGH_SPEED -> null
            system == "kyushushinkansen" -> TrainPerformance.HIGH_SPEED.copy(topSpeed = 260)
            system == "tokaidoshinkansen" -> TrainPerformance.HIGH_SPEED.copy(topSpeed = 285)
            else -> TrainPerformance.HIGH_SPEED
        }

        fun existing(at: WorldCoordinate) = world.network.nodes.firstOrNull { it.position == at }?.id
        fun resolve(ref: NodeAt) = nodes.getOrNull(ref.piece)?.getOrNull(ref.node) ?: invalid()

        fun lay(piece: Piece) {
            env.readGround(world, piece.ground).get()
            if (piece.curves.size + 1 != piece.nodes.size) invalid()
            val ids = mutableListOf<TrackNodeID>()
            val moved = mutableMapOf<Int, CatalogPlanPoint>()
            fun gap(i: Int) = piece.gaps.orEmpty().any { it.from <= i && i < it.to }
            for ((i, p) in piece.nodes.withIndex()) {
                val fold = piece.folds?.firstOrNull { it.edge + 1 == i }
                val node = when {
                    ids.isNotEmpty() && piece.gaps.orEmpty().any { it.from < i && i < it.to } -> ids.last()
                    i == 0 && piece.startsOnTrack == true -> existing(p) ?: invalid()
                    i in piece.crossings.orEmpty() -> existing(p) ?: run {
                        val (edge, distance) = env.edgeUnder(world, p) ?: invalid()
                        val split = Ops.splitTrackEdge(world, edge, distance).get()
                        if (movesHandles) world.network.node(split)?.position?.let { moved[i] = CatalogPlanPoint(it.x - p.x, it.y - p.y) }
                        split
                    }
                    i == 0 && piece.start != null -> resolve(piece.start)
                    i == piece.nodes.lastIndex && piece.end != null -> resolve(piece.end)
                    fold != null -> if (fold.edge <= 0) invalid() else ids.getOrNull(fold.turnout) ?: invalid()
                    else -> Ops.buildTrackNode(world, p).get()
                }
                ids.add(node)
            }
            fun handle(point: CatalogPlanPoint, i: Int) = moved[i]?.let { CatalogPlanPoint(point.x + it.x, point.y + it.y) } ?: point
            fun edge(i: Int): RailwayNetworkEngine.TrackEdgePlan {
                val curve = when (val c = piece.curves[i]) {
                    is TrackClearanceCurve.Cubic -> TrackClearanceCurve.Cubic(handle(c.control1, i), handle(c.control2, i + 1))
                    else -> c
                }
                return RailwayNetworkEngine.TrackEdgePlan(
                    ids[i], ids[i + 1], curve, structure = piece.structures?.getOrNull(i) ?: piece.structure,
                    mountain = piece.mountain == true, system = if (system == "kitakyushumonorail") TrackSystem.STRADDLE else null,
                    gauge = TrackGauge.ofRealLine(plan.realLine),
                )
            }
            val built = mutableListOf<TrackEdgeID>()
            if (piece.together) {
                if (piece.folds != null) invalid()
                val laid = mutableMapOf<Int, TrackEdgeID>()
                val stretch = mutableListOf<Int>()
                fun finish() {
                    if (stretch.isEmpty()) return
                    val result = Ops.buildTrackEdges(world, stretch.map(::edge), shapes = shapes).get()
                    for ((i, id) in stretch.zip(result)) laid[i] = id
                    stretch.clear()
                }
                for (i in piece.curves.indices) if (gap(i)) finish() else stretch.add(i)
                finish()
                if (piece.gaps != null && laid.isEmpty()) invalid()
                for (i in piece.curves.indices) built.add(laid[i] ?: built.lastOrNull() ?: laid.values.first())
            } else {
                for (i in piece.curves.indices) {
                    if (built.isNotEmpty() && (gap(i) || piece.folds.orEmpty().any { it.edge == i })) {
                        built.add(built.last())
                    } else {
                        val e = edge(i)
                        built.add(Ops.buildTrackEdge(world, e.from, e.to, e.curve, e.profile, e.structure, e.mountain, e.system, e.gauge, shapes = shapes).get())
                    }
                }
            }
            edges.add(built)
            nodes.add(ids)
        }

        fun berth(at: PieceAt, length: Long): Pair<TrackEdgeID, Long> {
            val distances = plan.pieces.getOrNull(at.piece)?.distances ?: invalid()
            val built = edges[at.piece]
            if (built.isEmpty() || distances.size != built.size + 1) invalid()
            val i = distances.indexOfLast { it <= at.distance }.coerceIn(0, built.lastIndex)
            val edge = built[i]
            val size = world.network.lengthOfEdge(edge) ?: 0L
            val raw = (at.distance - distances[i]) / maxOf(distances[i + 1] - distances[i], 1.0) * size
            val offset = if (raw < 0) -(-raw).roundToLong() else raw.roundToLong()
            return edge to if (offset + length > size) maxOf(0L, size - length - 64L) else offset
        }

        fun deferred(body: () -> Unit) {
            Ops.deferringTrackFouling(world) {
                body()
                GameErrorOutcome.Done(Unit)
            }.get()
        }

        fun buildTrack() {
            val lifted = mutableListOf<Triple<Train, LineID?, Int?>>()
            plan.joins?.let { join ->
                val ends = listOfNotNull(existing(join.at), join.inbound?.let(::existing))
                val touching = world.network.edges.filter { it.from in ends || it.to in ends }.map { it.id }.toSet()
                val toUnassign = mutableListOf<TrainID>()
                for (train in world.trains.toList()) {
                    if (train.execution != null || train.reservation.isNotEmpty() || train.position?.traversal?.edge !in touching) continue
                    val line = world.lines.firstOrNull { train.id in it.assignedTrains }
                    val pattern = line?.patterns?.indexOfFirst { train.id in it.trains }?.takeIf { it >= 0 }
                    if (line != null) toUnassign.add(train.id)
                    lifted.add(Triple(train, line?.id, pattern))
                }
                Ops.unassignTrains(world, toUnassign).get()
                for ((train, _, _) in lifted) {
                    Ops.unplaceTrain(world, train.id).get()
                }
            }
            deferred {
                if (stateTrack) env.stateTrack(world) { plan.pieces.forEach(::lay) }.get() else plan.pieces.forEach(::lay)
            }
            for ((train, line, pattern) in lifted) {
                val position = train.position ?: invalid()
                Ops.placeTrain(world, train.id, position).get()
                Ops.setTrainContinuation(world, train.id, emptyList(), position.offset).get()
                Ops.setTrainMovementRate(world, train.id, 512).get()
                if (line != null) Ops.assignTrain(world, train.id, line, pattern).get()
            }
        }

        fun addPlatform(station: StationID, at: PieceAt, length: Long): TrackPlatform {
            val (edge, offset) = berth(at, length)
            Ops.addTrackPlatform(world, station, edge, offset, offset + length).get()
            return TrackPlatform(station.rawValue, edge, offset, offset + length)
        }

        fun buildStations(): List<StationID> {
            for (stop in plan.stops) {
                val station = stop.existing ?: continue
                if (GameWorldEngine.station(world, station) == null) throw Refusal(GameError.UnknownStation(station.rawValue))
            }
            val new = Ops.buildStations(world, plan.stops.filter { it.existing == null }.map { it.name to it.at }).get().iterator()
            val stations = plan.stops.map { stop ->
                stop.existing ?: new.next().id.also { id ->
                    if (stop.signal == true) Ops.setStationSignal(world, id, true).get()
                    else if (world.accounts.mode == EconomyMode.MANAGEMENT && !world.landDemand) env.stationDemand(world, id, stop.demand).get()
                }
            }
            deferred {
                for (p in plan.platforms) {
                    val platform = addPlatform(stations.getOrNull(p.stop) ?: invalid(), p.at, p.length)
                    platforms.getOrPut(stations.lastIndex - p.stop) { mutableListOf() }.add(platform)
                }
            }
            env.readLand(world)
            return stations
        }

        fun routes(stations: List<StationID>, runs: List<LineRun>): List<Preference> {
            val joined = if (plan.joins != null) env.joinedRoutes(world, plan, stations).get() else emptyList()
            val join = plan.joins
            if (join != null && plan.realLine in setOf("kumamotocity:B", "nankai:NKA", "hanshin:HSN") && join.stop in stations.indices) {
                val station = stations[join.stop]
                val host = world.acquisitions.firstOrNull { it.realLine == join.line }?.line?.let { GameWorldEngine.line(world, LineID(it)) }
                if (host != null) {
                    val turning = host.runs.indices.filter {
                        val run = host.runs[it]
                        run.from != run.to && run.from in host.stops.indices && run.to in host.stops.indices &&
                            (host.stops[run.from] == station || host.stops[run.to] == station)
                    }
                    if (turning.isNotEmpty() && turning.size < host.runs.size) Ops.removeLineRuns(world, host.id, turning).get()
                }
            }
            val lanes = plan.pieces.mapNotNull { it.lane }.toSet()
            if (plan.ring != true && LineRunsEngine.RunLane.LOCAL in lanes) {
                val tracks = mutableMapOf<TrackEdgeID, Routes.Track>()
                for ((piece, built) in plan.pieces.zip(edges)) {
                    val track = Routes.Track(piece.lane ?: continue, piece.up ?: continue)
                    for (edge in built) tracks[edge] = track
                }
                val standing = platforms.flatMap { (stop, values) ->
                    values.mapNotNull { p -> tracks[p.edge]?.let { Routes.At(stop, it, p) } }
                }
                return Routes.quadRoutePreferences(
                    tracks, standing, runs, stations.size, false, edges.flatten().toSet(),
                    network,
                )
            }
            val kokura = plan.through?.takeIf { it.realLine == "kyushushinkansen:THROUGH" }?.let {
                stations.lastIndex - (it.ownStops.firstOrNull() ?: 1)
            }
            val own = Routes.forLine(
                plan.realLine, platforms, stations.size, plan.ring == true, runs, joined, kokura,
                env.corridorPlatforms(world, plan, stations),
                if (plan.realLine != "jrwest:R") emptySet() else stations.indices.filter {
                    GameWorldEngine.station(world, stations[stations.lastIndex - it])?.name in Engine.hanwaPassingStations
                }.toSet(),
            ) { to ->
                if (plan.pieces.none { it.gaps != null }) return@forLine emptyList()
                val hosts = RealLineJoiningEngine.SharedCorridorSpec.declaredOf(plan.realLine).mapNotNull { spec ->
                    world.acquisitions.firstOrNull { it.realLine == spec.host }?.line?.let { GameWorldEngine.line(world, LineID(it)) }
                }
                RealLineJoiningEngine.routesOnHosts(hosts, to, stations.reversed(), runs, world)
            }
            if (lanes.isEmpty()) return own
            // Decision 2549: a line with a pair of fast tracks outside its own two names the legs of the trains on it beside the others'.
            val fast = plan.pieces.zip(edges).filter { it.first.lane != null }
            val tracks = fast.flatMap { (piece, built) -> built.map { it to (piece.up == true) } }.toMap()
            val ends = fast.flatMap { (piece, _) -> listOfNotNull(piece.start, piece.end) }.map { it.piece }.filter { it != 0 }.flatMap { edges[it] }.toSet()
            return QuadExpressPair.keepingOff(ends, own, platforms) + QuadExpressPair.expressLegs(runs, platforms, tracks, ends)
        }

        /** Decision 2416: [Routes.straightPastTheHost] for line [id] as it now stands. */
        fun keepStraightPastTheHost(id: LineID) {
            val line = GameWorldEngine.line(world, id) ?: invalid()
            val meets = RealLineJoiningEngine.SharedCorridorSpec.declaredOf(plan.realLine).mapNotNull { spec ->
                val merge = spec.merge as? RealLineJoiningEngine.SharedCorridorSpec.Junction.TracesMeet ?: return@mapNotNull null
                val call = spec.calls.firstOrNull() ?: return@mapNotNull null
                Triple(merge.after, call, world.acquisitions.firstOrNull { it.realLine == spec.host }?.track.orEmpty().toSet())
            }
            if (meets.isEmpty()) return
            val names = line.stops.map { GameWorldEngine.station(world, it)?.name.orEmpty() }
            // Not over a loop its trains stand aside on, the shorter way round where the line bends (Higashi-Kaizuka).
            val loops = RealLineJoiningEngine.SharedCorridorSpec.declaredOf(plan.realLine).flatMap { spec ->
                val host = world.acquisitions.firstOrNull { it.realLine == spec.host }?.line?.let { GameWorldEngine.line(world, LineID(it)) }
                    ?: return@flatMap emptyList()
                host.routePreferences
                    .filter { GameWorldEngine.station(world, host.stops[it.to])?.name in Engine.hanwaPassingStations }.map { it.platform.edge }
            }
            val allowed = world.network.edges.map { it.id }.toSet() - loops.toSet()
            val routes = Routes.straightPastTheHost(line.routePreferences, names, meets, allowed, network)
            Ops.setLineRoutePreferences(world, id, routes).get()
        }

        fun buildDepots(line: LineID): List<StationID> {
            val depots = (listOfNotNull(plan.depot) + plan.moreDepots.orEmpty()).map { depot ->
                val id = Ops.buildStation(world, depot.name, depot.at).get().id
                deferred {
                    for ((index, at) in depot.platforms.withIndex()) addPlatform(id, at, depot.lengths?.get(index) ?: depot.length)
                }
                Ops.setStationDepot(world, id, true).get()
                id
            }
            if (depots.isNotEmpty()) Ops.setLineDepots(world, line, depots).get()
            return depots
        }

        fun trains(line: LineID, starts: List<Start>, cars: Int, type: RollingStockType?, through: Boolean) {
            val n = starts.size
            Ops.setLineTrainsInService(world, line, GameWorldEngine.TrainsInService(n, n, n)).get()
            val tram = !through && system in setOf("kumamotocity", "nagasakitram", "kagoshimatram")
            val length = if (tram) 26 * 64L else maxOf(
                (cars + 1) * TrainLengthEngine.CAR_LENGTH, cars * TrainLengthEngine.carPitch(type, world.realCarLengths),
            )
            for (start in starts) {
                val train = if (type == null) Ops.purchaseTrain(world, start.name).get()
                else Ops.purchaseTrain(world, start.name, TrainType.fromRollingStockType(type)).get()
                Ops.setTrainCars(world, train.id, cars).get()
                if (!through && performance != null && performance != TrainPerformance.HIGH_SPEED) {
                    Ops.setTrainPerformance(world, train.id, performance).get()
                }
                val (on, at) = start.onPlatform?.let {
                    if (it !in world.network.platforms) invalid()
                    it.edge to it.start
                } ?: berth(start.at, length)
                var offset = if (start.forward) at + length else (world.network.lengthOfEdge(on) ?: 0L) - at
                if (!through && start.forward) {
                    val platform = start.onPlatform ?: world.network.platforms.firstOrNull {
                        it.edge == on && it.start <= at + 64L && at <= it.end
                    }
                    // Swift compares the ID prefix with the data-system key here.
                    if (start.slot == null && system == "tra_sched" && platform != null &&
                        GameWorldEngine.station(world, StationID(platform.station))?.isDepot == false
                    ) offset = maxOf(offset, platform.end)
                    if (start.slot != null && start.onPlatform == null) {
                        val standing = GameWorldEngine.train(world, train.id) ?: invalid()
                        offset = (platform ?: invalid()).end - start.slot * (standing.length + 2048L)
                    }
                }
                val direction = if (start.forward) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                Ops.placeTrain(world, train.id, TrainCorePosition(TrackTraversal(on, direction), offset)).get()
                Ops.setTrainContinuation(world, train.id, emptyList(), offset).get()
                Ops.setTrainMovementRate(world, train.id, 512).get()
                Ops.assignTrain(world, train.id, line).get()
            }
        }

        fun throughService(stations: List<StationID>, depots: List<StationID>): LineID? {
            val service = plan.through ?: return null
            val join = plan.joins ?: return null
            val stops = service.beforeJoin + service.ownStops.map { stations.getOrNull(it) ?: invalid() }
            val id = Ops.createLine(world, service.lineName, stops).get().id
            service.color?.let { Ops.setLineColor(world, id, it).get() }
            Ops.setLineServiceWindow(world, id, GameWorldEngine.ServiceWindow.AllDay).get()
            Ops.setLinePerformance(world, id, TrainPerformance.HIGH_SPEED).get()
            Ops.setLineRuns(world, id, service.runs).get()
            val routes = env.throughRoutes(world, plan, stops, platforms).get()
            val host = world.acquisitions.firstOrNull { it.realLine == join.line }?.line
            if (host != null && !service.takesRuns.isNullOrEmpty()) Ops.removeLineRuns(world, LineID(host), service.takesRuns).get()
            Ops.setLineRoutePreferences(world, id, routes).get()
            val combined = if (service.realLine == "tokaidoshinkansen:THROUGH") depots + service.depots.orEmpty() else service.depots.orEmpty()
            if (combined.isNotEmpty()) Ops.setLineDepots(world, id, combined).get()
            trains(id, service.trains, service.cars, service.trainType, true)
            return id
        }

        fun record(id: LineID, realLine: String, riders: Long, tier: Ledger.Tier, laid: List<TrackEdgeID>?, state: Boolean) {
            val snapshot = Ledger.WorldSnapshot(
                now = world.clock.now, economy = world.economy, ruleModifiers = world.ruleModifiers,
                accounts = world.accounts, lineAccounts = world.lineAccounts,
                lines = world.lines.map { Ledger.LineSnapshot(it.id.rawValue, it.runs.size, it.runDays) },
                standingEdges = world.network.edges.map { it.id }.toSet(),
                acquisitions = world.acquisitions, leftTrack = world.leftTrack,
            )
            when (val result = Ledger.recordLineAcquisition(snapshot, id.rawValue, realLine, riders, tier, laid, state, Money(if (env.waivesMonthlyFee) 0L else Engine.monthlyFee(realLine)))) {
                is Ledger.RecordResult.Failed -> throw Refusal(result.error)
                is Ledger.RecordResult.Ok -> {
                    val after = result.world
                    world.economy = after.economy
                    world.accounts = after.accounts
                    world.acquisitions = after.acquisitions.toMutableList()
                    world.leftTrack = after.leftTrack.toMutableList()
                    for ((line, updated) in world.lines.zip(after.lines)) line.runDays = updated.runDays
                }
            }
        }

        fun buildStepByStep(before: GameWorld, recording: Boolean): Purchase {
            // Decision 2565: first, so its trains set off by them.
            if (plan.blockSections == true) world.blockSections = true
            val opening = world.economy.balance
            plan.tiles?.let {
                for (tile in it) env.buyTile(world, tile).get()
                env.readLand(world)
            }
            val landed = world.economy.balance
            plan.clearing?.let { RealLineAcquisitionRebuild.clear(world, it).get() }
            val standing = world.network.edges.map { it.id }.toSet()
            buildTrack()
            val stations = buildStations()
            val line = Ops.createLine(world, plan.lineName, stations.reversed()).get().id
            plan.color?.let { Ops.setLineColor(world, line, it).get() }
            Ops.setLineServiceWindow(world, line, GameWorldEngine.ServiceWindow.AllDay).get()
            performance?.let { Ops.setLinePerformance(world, line, it).get() }
            if (system == "kyushushinkansen") env.kyushuFares(world).get()
            if (plan.ring == true) Ops.setLineRing(world, line, true).get()
            val runs = plan.runs.map { Routes.turned(it, stations.lastIndex) }
            Ops.setLineRuns(world, line, runs).get()
            Ops.setLineRoutePreferences(world, line, routes(stations, runs)).get()
            if (Engine.keepsRight(plan.realLine)) Ops.setLineKeepsRight(world, line, true).get()
            env.updateCorridors(world, plan, line, before).get()
            val depots = buildDepots(line)
            val built = world.economy.balance
            trains(line, plan.trains, plan.cars, plan.trainType, false)
            if (plan.pieces.any { it.gaps != null }) keepStraightPastTheHost(line)
            val through = throughService(stations, depots)
            val bought = world.economy.balance
            if (recording) {
                val others = world.acquisitions.flatMap { it.track.orEmpty() }.toSet()
                val laid = world.network.edges.map { it.id }.filter { it !in standing && it !in others }
                record(line, plan.realLine, plan.dailyRiders, plan.tier ?: Ledger.Tier.BRANCH, laid.ifEmpty { null }, stateTrack)
                if (through != null) record(through, checkNotNull(plan.through).realLine, 0, Ledger.Tier.METRO, null, false)
            }
            return Purchase(world, line, Price(opening - landed, landed - built, built - bought, bought - world.economy.balance))
        }
    }
}
