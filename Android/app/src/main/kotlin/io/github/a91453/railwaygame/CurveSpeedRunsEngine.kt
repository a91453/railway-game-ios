package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of ARCHITECTURE decisions 133, 217, 1038 and 2439):
 * the running-side curve speed limit rules of
 * `Sources/GameCore/Railway/CurveSpeedRuns.swift`, rule for rule.
 *
 * Controls the world's `curveSpeedLimits` toggle (clearing derived routing
 * caches only when changed), collects curve speed limits ahead of a placed
 * train or along a planned `TrainPath` via decision 2150's [CurveSpeedNetwork]
 * and [CurveSpeedLimitEngine.merged], checks whether a train serves a real
 * timetable line, and finds the whole leg a train held up on its way is on
 * (decision 2439). `resumedRun(of:over:)`, which builds its new run, is
 * [WorldDispatchEngine.resumedRun].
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

    /** The node a traversal going [of] starts from (`TrackEdge.start(of:)`). */
    fun start(of: TrackEdgeDirection): TrackNodeID = end(of.reversed)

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
    val platforms: List<TrackPlatform> = emptyList(),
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
     * The traversals behind a train whose head travels [head], for its trail
     * edges [trail] in order, or `null` where one does not exist or does not
     * end there (`GameWorld.trailTraversals(behind:trail:)`).
     */
    fun trailTraversals(head: TrackTraversal, trail: List<TrackEdgeID>): List<TrackTraversal>? {
        var node = (edge(head.edge) ?: return null).start(head.direction)
        val traversals = ArrayList<TrackTraversal>(trail.size)
        for (id in trail) {
            val edge = edge(id) ?: return null
            val traversal = (edge.traversalLeaving(node) ?: return null).reversed
            traversals += traversal
            node = edge.start(traversal.direction)
        }
        return traversals
    }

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
    val trailEdges: List<TrackEdgeID> = emptyList(),
)

/** The whole leg a train is on: its length and the curve limits it met (`GameWorld.wholeLeg(of:since:left:)`). */
internal data class CurveSpeedRunLeg(
    val length: Long,
    val limits: List<TrackSpeedLimit>,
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
        return state.network.speedLimits(
            from = pos.traversal,
            offset = pos.offset,
            through = traversalsAhead(state, train),
            distance = distance,
            trailing = train.length,
            below = train.topSpeed,
        )
    }

    /**
     * The rest of the path of [train] after the edge its head is on, as far as
     * its track is there (`GameWorld.traversalsAhead(of:)`).
     */
    private fun traversalsAhead(state: CurveSpeedRunState, train: CurveSpeedRunTrain): List<TrackTraversal> {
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
        return traversals
    }

    /**
     * Decision 2439: the whole leg [train] is on, with [left] world units of
     * its route to go, from where it set off from [station], where it turned
     * round when [reverses] (`GameWorld.wholeLeg(of:since:left:)`).
     *
     * Nothing saved says where it set off, so it is found again behind the
     * train: along the edges it has entered or its body lies on, whichever
     * goes farther, and from there by [wayBack], the shortest path from the
     * given end of an edge to a berth of [station]
     * (`path(from:toStation:length:eligible:keepingLeft:avoiding:)`). `null`
     * with [CurveSpeedRunState.curveSpeedLimits] off, and when no such way is
     * left.
     */
    fun wholeLeg(
        state: CurveSpeedRunState,
        train: CurveSpeedRunTrain,
        station: StationID,
        reverses: Boolean,
        left: Long,
        wayBack: (from: TrackTraversal, offset: Long) -> List<TrackTraversal>?,
    ): CurveSpeedRunLeg? {
        if (!state.curveSpeedLimits) return null
        val network = state.network
        val pos = train.position ?: return null
        val cursor = train.movement.cursor
        val entered = train.movement.edges.subList(0, cursor).dropLast(1)
        val known = if (train.trailEdges.size > entered.size) train.trailEdges else entered.reversed()
        val behind = network.trailTraversals(pos.traversal, known) ?: return null
        // From the head's edge back.
        var way = listOf(pos.traversal) + behind
        fun length(of: TrackTraversal): Long = requireNotNull(network.edge(of.edge)) { "Unknown edge ${of.edge}" }.length
        // Where its head may have set off: at the end of a platform, or,
        // turned round there, where its tail had stood.
        val platforms = network.platforms.filter { it.station == station.rawValue && it.length >= train.length }
        fun setOff(on: TrackTraversal, upTo: Long): Long? = platforms.filter { it.edge == on.edge }.flatMap { platform ->
            val berth = if (on.direction == TrackEdgeDirection.FORWARD) platform.end else length(on) - platform.start
            val turned = berth - (platform.length - train.length)
            if (reverses) listOf(turned) else listOf(berth, turned)
        }.filter { it <= upTo }.maxOrNull()
        // It set off from before the first edge it entered.
        var from: Long? = null
        for (index in cursor until way.size) {
            val found = setOff(way[index], upTo = if (index == 0) pos.offset else length(way[index])) ?: continue
            from = found
            way = way.subList(0, index + 1)
            break
        }
        if (from == null) {
            val last = way.last()
            val back = wayBack(last.reversed, length(last))
            val first = back?.lastOrNull()?.reversed
            if (first != null) {
                way = way + back.map { it.reversed }
                from = setOff(first, upTo = length(first))
            }
        }
        if (from == null) return null
        val gone = way.drop(1).fold(pos.offset - from) { sum, traversal -> sum + length(traversal) }
        val whole = LineRunsEngine.addReportingOverflow(gone, left) ?: return null
        if (gone < 0L) return null
        return CurveSpeedRunLeg(
            length = whole,
            limits = network.speedLimits(
                from = way.last(),
                offset = from,
                through = way.dropLast(1).reversed() + traversalsAhead(state, train),
                distance = whole,
                trailing = train.length,
                below = train.topSpeed,
            ),
        )
    }

    /**
     * Whether a route ending on [end] at offset [to] ends at a platform of
     * other stations than [station] only (`GameWorld.endsElsewhere(_:than:)`).
     */
    fun endsElsewhere(network: CurveSpeedRunNetwork, end: TrackTraversal, to: Long, station: StationID): Boolean {
        val length = network.edge(end.edge)?.length ?: return false
        val chainage = if (end.direction == TrackEdgeDirection.FORWARD) to else length - to
        val there = network.platforms.filter { it.edge == end.edge && it.start <= chainage && chainage <= it.end }
        return there.isNotEmpty() && there.none { it.station == station.rawValue }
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
