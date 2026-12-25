package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of ARCHITECTURE decisions 133, 217 and 1038):
 * the running-side curve speed limit rules of
 * `Sources/GameCore/Railway/CurveSpeedRuns.swift`, rule for rule.
 *
 * Controls the world's `curveSpeedLimits` toggle (clearing derived routing
 * caches only when changed), collects curve speed limits ahead of a placed
 * train or along a planned `TrainPath` via decision 2150's [CurveSpeedNetwork]
 * and [CurveSpeedLimitEngine.merged], and checks whether a train serves a real
 * timetable line.
 *
 * Pure values, exact 64-bit integers. GameCore stays the one authority for a
 * running game; nothing in the app reads this yet. Change iOS first: the tests
 * lock the Swift source.
 */

/** An edge with endpoints, length and forward curve speed limits (`TrackEdge`). */
internal data class CurveSpeedRunEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
    val length: Long,
    val speedLimits: List<TrackSpeedLimit> = emptyList(),
) {
    /** The node a traversal going [direction] ends at (`TrackEdge.end(of:)`). */
    fun end(of: TrackEdgeDirection): TrackNodeID =
        if (of == TrackEdgeDirection.FORWARD) to else from

    /** The traversal of this edge leaving [node], or `null` (`TrackEdge.traversal(leaving:)`). */
    fun traversalLeaving(node: TrackNodeID): TrackTraversal? = when (node) {
        from -> TrackTraversal(id, TrackEdgeDirection.FORWARD)
        to -> TrackTraversal(id, TrackEdgeDirection.BACKWARD)
        else -> null
    }
}

/** Track network slice read by running-side curve speed limit queries (`RailwayNetwork`). */
internal data class CurveSpeedRunNetwork(
    val edges: List<CurveSpeedRunEdge>,
) {
    private val edgesById: Map<TrackEdgeID, CurveSpeedRunEdge> by lazy {
        val map = HashMap<TrackEdgeID, CurveSpeedRunEdge>(edges.size)
        for (edge in edges) map.putIfAbsent(edge.id, edge)
        map
    }

    private val curveNetwork: CurveSpeedNetwork by lazy {
        CurveSpeedNetwork(
            edges.map { edge ->
                CurveSpeedEdge(
                    id = edge.id.number,
                    length = edge.length,
                    speedLimits = edge.speedLimits,
                )
            },
        )
    }

    fun edge(id: TrackEdgeID): CurveSpeedRunEdge? = edgesById[id]

    /**
     * Delegates to decision 2150's [CurveSpeedNetwork.speedLimits] over
     * canonical [TrackTraversal] values.
     */
    fun speedLimits(
        from: TrackTraversal,
        offset: Long,
        through: List<TrackTraversal>,
        distance: Long,
        trailing: Long,
        below: Long = Long.MAX_VALUE,
    ): List<TrackSpeedLimit> = curveNetwork.speedLimits(
        from = from.toInterlocking(),
        offset = offset,
        through = through.map { it.toInterlocking() },
        distance = distance,
        trailing = trailing,
        below = below,
    )
}

/** Where a placed train's head stands on an edge (`TrainPosition.onEdge`). */
internal data class CurveSpeedRunPosition(
    val traversal: TrackTraversal,
    val offset: Long,
)

/** Movement path state read by [CurveSpeedRunsEngine.speedLimitsAhead] (`TrainMovement`). */
internal data class CurveSpeedRunMovement(
    val edges: List<TrackEdgeID> = emptyList(),
    val cursor: Int = 0,
) {
    val remainingEdges: List<TrackEdgeID>
        get() = if (edges.isEmpty()) emptyList() else edges.subList(cursor, edges.size)
}

/** Train snapshot read by running-side curve speed limit queries (`Train`). */
internal data class CurveSpeedRunTrain(
    val id: Long,
    val position: CurveSpeedRunPosition? = null,
    val movement: CurveSpeedRunMovement = CurveSpeedRunMovement(),
    val length: Long = 0L,
    val topSpeed: Long = TrainPerformance.STANDARD.topSpeed,
)

/** Placement read by [CurveSpeedRunsEngine.speedLimits] (`TrainPlacement`). */
internal data class CurveSpeedRunPlacement(
    val position: CurveSpeedRunPosition,
    val trailEdges: List<TrackEdgeID> = emptyList(),
    val length: Long = 0L,
)

/** Path read by [CurveSpeedRunsEngine.speedLimits] (`TrainPath`). */
internal data class CurveSpeedRunPath(
    val traversals: List<TrackTraversal>,
    val end: Long? = null,
    val distance: Long,
)

/** Service line slice read by [CurveSpeedRunsEngine.followsRealTimetable] (`ServiceLine`). */
internal data class CurveSpeedRunLine(
    val id: Long,
    val trains: List<Long> = emptyList(),
    val hasRuns: Boolean = false,
)

/**
 * World slice for running-side curve speed limit queries (`GameWorld`).
 *
 * [cacheGeneration] increments whenever [CurveSpeedRunsEngine.setCurveSpeedLimits]
 * changes [curveSpeedLimits], modelling the reset of `passengerPlan`,
 * `passengerRouteMemo` and `routeMemo`.
 */
internal data class CurveSpeedRunState(
    val curveSpeedLimits: Boolean = false,
    val network: CurveSpeedRunNetwork = CurveSpeedRunNetwork(emptyList()),
    val lines: List<CurveSpeedRunLine> = emptyList(),
    val cacheGeneration: Long = 0L,
)

/** Running-side curve speed limit rules (`CurveSpeedRuns.swift`, decisions 133, 217 and 1038). */
internal object CurveSpeedRunsEngine {
    /**
     * Turns curve speed limits on or off (`GameWorld.setCurveSpeedLimits(_:)`).
     * When the setting actually changes, increments [CurveSpeedRunState.cacheGeneration]
     * to reflect clearing derived passenger and route caches; otherwise leaves
     * state untouched.
     */
    fun setCurveSpeedLimits(state: CurveSpeedRunState, enabled: Boolean): CurveSpeedRunState {
        if (enabled == state.curveSpeedLimits) return state
        return state.copy(
            curveSpeedLimits = enabled,
            cacheGeneration = Math.addExact(state.cacheGeneration, 1L),
        )
    }

    /**
     * Curve speed limits [train] meets over its next [distance] world units
     * along its remaining path, held for its length, strictly below its
     * performance top speed; empty with [CurveSpeedRunState.curveSpeedLimits]
     * off or an unplaced train (`GameWorld.speedLimitsAhead(of:distance:)`).
     */
    fun speedLimitsAhead(
        state: CurveSpeedRunState,
        train: CurveSpeedRunTrain,
        distance: Long,
    ): List<TrackSpeedLimit> {
        if (!state.curveSpeedLimits) return emptyList()
        val pos = train.position ?: return emptyList()
        val traversals = mutableListOf<TrackTraversal>()
        var node = state.network.edge(pos.traversal.edge)?.end(pos.traversal.direction)
        for (id in train.movement.remainingEdges) {
            val at = node ?: break
            val edge = state.network.edge(id) ?: break
            val traversal = edge.traversalLeaving(at) ?: break
            traversals += traversal
            node = edge.end(traversal.direction)
        }
        return state.network.speedLimits(
            from = pos.traversal,
            offset = pos.offset,
            through = traversals,
            distance = distance,
            trailing = train.length,
            below = train.topSpeed,
        )
    }

    /**
     * Curve speed limits strictly below [below] that [placement] meets along
     * [along]; empty with [CurveSpeedRunState.curveSpeedLimits] off
     * (`GameWorld.speedLimits(from:along:below:)`).
     */
    fun speedLimits(
        state: CurveSpeedRunState,
        placement: CurveSpeedRunPlacement,
        along: CurveSpeedRunPath,
        below: Long,
    ): List<TrackSpeedLimit> {
        if (!state.curveSpeedLimits) return emptyList()
        return state.network.speedLimits(
            from = placement.position.traversal,
            offset = placement.position.offset,
            through = along.traversals,
            distance = along.distance,
            trailing = placement.length,
            below = below,
        )
    }

    /**
     * Whether train [trainId] serves a line with real timetable runs
     * (`GameWorld.followsRealTimetable(_:)`, decisions 133 and 1038).
     */
    fun followsRealTimetable(lines: List<CurveSpeedRunLine>, trainId: Long): Boolean {
        for (line in lines) {
            if (line.hasRuns && trainId in line.trains) return true
        }
        return false
    }

    fun followsRealTimetable(state: CurveSpeedRunState, train: CurveSpeedRunTrain): Boolean =
        followsRealTimetable(state.lines, train.id)
}
