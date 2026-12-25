package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of Phase 4.5 Stage S2 & S5, ARCHITECTURE
 * decision 31): the station-stop detection rules of
 * `Sources/GameCore/Railway/StationStop.swift` (together with
 * `trackPlatformsAlongWholeTrain(_:)` from `RailwaySnapshot.swift` that
 * `stationsBesideWholeTrain(_:)` depends on), rule for rule.
 *
 * A train is stopped at a station when its path is spent (no remaining edges
 * and head at `movement.end ?? edge.length`) and its head chainage lies within
 * one of the station's platforms (`start..end`, endpoints inclusive). It
 * stands beside the station with its whole length when, in addition, its body
 * does not leave the head's edge (`trailEdges.isEmpty`) and the whole stretch
 * from tail to head lies inside one of the station's platforms.
 *
 * Pure values, exact 64-bit integers. Where Swift traps on integer overflow
 * this throws [ArithmeticException]. GameCore stays the one authority for a
 * running game; nothing in the app reads this yet. Change iOS first: the tests
 * lock the Swift source.
 */

/** An edge's ID and length as read by station-stop queries (`TrackEdge`). */
internal data class StationStopEdge(
    val id: TrackEdgeID,
    val length: Long,
)

/** Where a placed train's head stands on an edge (`TrainPosition.onEdge`). */
internal data class StationStopPosition(
    val traversal: TrackTraversal,
    val offset: Long,
)

/** Movement path state read by station-stop queries (`TrainMovement`). */
internal data class StationStopMovement(
    val edges: List<TrackEdgeID> = emptyList(),
    val cursor: Int = 0,
    val end: Long? = null,
) {
    /** The edges not yet entered, in order (`TrainMovement.remainingEdges`). */
    val remainingEdges: List<TrackEdgeID>
        get() = if (edges.isEmpty()) emptyList() else edges.subList(cursor, edges.size)
}

/** A train snapshot as read by station-stop queries (`Train`). */
internal data class StationStopTrain(
    val id: Long,
    val position: StationStopPosition? = null,
    val movement: StationStopMovement = StationStopMovement(),
    val trailEdges: List<TrackEdgeID> = emptyList(),
    val length: Long = 0L,
)

/** Edges and platforms of the track network (`RailwayNetwork` slice for station stops). */
internal data class StationStopNetwork(
    val edges: List<StationStopEdge>,
    val platforms: List<TrackPlatform> = emptyList(),
) {
    private val edgesById: Map<TrackEdgeID, StationStopEdge> by lazy {
        val map = HashMap<TrackEdgeID, StationStopEdge>(edges.size)
        for (edge in edges) map.putIfAbsent(edge.id, edge)
        map
    }

    private val orderedPlatforms: List<TrackPlatform> by lazy { platforms.sorted() }

    private val platformsByEdge: Map<TrackEdgeID, List<TrackPlatform>> by lazy {
        orderedPlatforms.groupBy { it.edge }
    }

    private val platformsByStation: Map<Long, List<TrackPlatform>> by lazy {
        orderedPlatforms.groupBy { it.station }
    }

    fun edge(id: TrackEdgeID): StationStopEdge? = edgesById[id]

    fun platformsOn(edge: TrackEdgeID): List<TrackPlatform> = platformsByEdge[edge].orEmpty()

    fun platformsOf(station: Long): List<TrackPlatform> = platformsByStation[station].orEmpty()
}

/** World snapshot read by station-stop queries (`GameWorld`). */
internal data class StationStopWorld(
    val network: StationStopNetwork,
    val trains: List<StationStopTrain>,
) {
    fun train(id: Long): StationStopTrain? = trains.firstOrNull { it.id == id }
}

/** Where a spent-path train stands: its edge and head chainage from `from` (`standingPoint(of:)`). */
internal data class StationStandingPoint(
    val edge: TrackEdgeID,
    val chainage: Long,
)

/** Station-stop and whole-train platform queries (`StationStop.swift`, Stage S5 & decision 31). */
internal object StationStopEngine {
    /**
     * Where [train] stands once its path is spent: its edge and its head's
     * distance along it from the edge's `from` node; `null` for an unplaced
     * train, or one with edges left or short of where its path ends
     * (`GameWorld.standingPoint(of:)`).
     */
    fun standingPoint(network: StationStopNetwork, train: StationStopTrain): StationStandingPoint? {
        val pos = train.position ?: return null
        if (train.movement.remainingEdges.isNotEmpty()) return null
        val edge = network.edge(pos.traversal.edge) ?: return null
        val expected = train.movement.end ?: edge.length
        if (pos.offset != expected) return null
        val chainage = when (pos.traversal.direction) {
            TrackEdgeDirection.FORWARD -> pos.offset
            TrackEdgeDirection.BACKWARD -> Math.subtractExact(edge.length, pos.offset)
        }
        return StationStandingPoint(edge = pos.traversal.edge, chainage = chainage)
    }

    /**
     * Whether [train] is stopped at station [stationId] (`GameWorld.isStopped(_:at:)`).
     */
    fun isStopped(network: StationStopNetwork, train: StationStopTrain, atStation: Long): Boolean {
        val point = standingPoint(network, train) ?: return false
        return network.platformsOn(point.edge).any {
            it.station == atStation && it.start <= point.chainage && point.chainage <= it.end
        }
    }

    /**
     * The stations train [trainId] is stopped at, in ascending ID order
     * (`GameWorld.stationsStoppedAt(by:)`).
     */
    fun stationsStoppedAt(world: StationStopWorld, trainId: Long): List<Long> {
        val train = world.train(trainId) ?: return emptyList()
        val point = standingPoint(world.network, train) ?: return emptyList()
        return world.network.platformsOn(point.edge)
            .filter { it.start <= point.chainage && point.chainage <= it.end }
            .map { it.station }
            .distinct()
            .sorted()
    }

    /**
     * The platforms on the track network that the whole of train [trainId]
     * stands along, in track order (`GameWorld.trackPlatformsAlongWholeTrain(_:)`).
     */
    fun trackPlatformsAlongWholeTrain(world: StationStopWorld, trainId: Long): List<TrackPlatform> {
        val train = world.train(trainId) ?: return emptyList()
        val pos = train.position ?: return emptyList()
        if (train.trailEdges.isNotEmpty()) return emptyList()
        val edge = world.network.edge(pos.traversal.edge) ?: return emptyList()
        val tail: Long
        val head: Long
        when (pos.traversal.direction) {
            TrackEdgeDirection.FORWARD -> {
                tail = Math.subtractExact(pos.offset, train.length)
                head = pos.offset
            }
            TrackEdgeDirection.BACKWARD -> {
                val headChainage = Math.subtractExact(edge.length, pos.offset)
                tail = headChainage
                head = Math.addExact(headChainage, train.length)
            }
        }
        val low = minOf(tail, head)
        val high = maxOf(tail, head)
        return world.network.platformsOn(edge.id).filter { it.start <= low && high <= it.end }
    }

    /**
     * The stations train [trainId] stands beside with its whole length, in
     * ascending ID order (`GameWorld.stationsBesideWholeTrain(_:)`).
     */
    fun stationsBesideWholeTrain(world: StationStopWorld, trainId: Long): List<Long> {
        if (world.train(trainId) == null) return emptyList()
        val alongside = trackPlatformsAlongWholeTrain(world, trainId)
        return stationsStoppedAt(world, trainId).filter { station ->
            alongside.any { it.station == station }
        }
    }
}
