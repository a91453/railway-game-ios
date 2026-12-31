package io.github.a91453.railwaygame

/*
 * Decision 2197 (Android 1:1 port of the decision 1368 four-track binding
 * commands and maintenance hooks in `Sources/GameCore/World/GameWorld.swift`):
 * registering, removing, querying, validating, error-mapping, pruning,
 * splitting and edge-growth tracking of `GameWorld.quadTrackBindings`.
 *
 * All new declarations live inside [GameWorldFourTrackEngine] to guarantee zero
 * top-level symbol collisions. Pure values and exact 64-bit integer arithmetic
 * only (zero Float/Double, zero java.time or BreakIterator). GameCore stays the
 * sole authority for a running game; change iOS first (tests lock the Swift
 * source SHA-256).
 */

internal object GameWorldFourTrackEngine {
    /**
     * Decision 1368: records [binding] on [world] by ascending ID
     * (`GameWorld.registerQuadTrackBinding(_:)`).
     *
     * Refuses in `QuadTrackBinding.Problem` order without mutating [world].
     */
    fun registerQuadTrackBinding(
        world: GameWorldEngine.GameWorld,
        binding: QuadTrackBindingEngine.QuadTrackBinding,
    ): GameErrorOutcome<Unit> {
        quadTrackBindingProblem(world, binding)?.let { problem ->
            return GameErrorOutcome.Refused(gameError(problem))
        }
        val index = world.quadTrackBindings.indexOfFirst { it.id > binding.id }
            .let { if (it >= 0) it else world.quadTrackBindings.size }
        world.quadTrackBindings.add(index, binding)
        return GameErrorOutcome.Done(Unit)
    }

    /**
     * Decision 1368: drops four-track binding [id]; its track stays
     * (`GameWorld.removeQuadTrackBinding(id:)`).
     */
    fun removeQuadTrackBinding(
        world: GameWorldEngine.GameWorld,
        id: QuadTrackBindingEngine.QuadTrackBindingID,
    ): GameErrorOutcome<Unit> {
        val index = world.quadTrackBindings.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        world.quadTrackBindings.removeAt(index)
        return GameErrorOutcome.Done(Unit)
    }

    /** Four-track binding [id], or `null` (`GameWorld.quadTrackBinding(id:)`). */
    fun quadTrackBinding(
        world: GameWorldEngine.GameWorld,
        id: QuadTrackBindingEngine.QuadTrackBindingID,
    ): QuadTrackBindingEngine.QuadTrackBinding? =
        world.quadTrackBindings.firstOrNull { it.id == id }

    /**
     * Why [registerQuadTrackBinding] would refuse [binding] now, or `null`
     * (`GameWorld.quadTrackBindingProblem(_:)`). Pure.
     */
    fun quadTrackBindingProblem(
        world: GameWorldEngine.GameWorld,
        binding: QuadTrackBindingEngine.QuadTrackBinding,
    ): QuadTrackBindingEngine.Problem? = QuadTrackBindingEngine.validateAllProblem(
        bindings = world.quadTrackBindings + binding,
        network = networkSnapshot(world.network),
        stations = world.stations.map { it.id },
    )

    /**
     * Maps a `QuadTrackBinding.Problem` to its `GameError`
     * (`GameWorld.gameError(for:)`).
     */
    fun gameError(problem: QuadTrackBindingEngine.Problem): GameError = when (problem) {
        is QuadTrackBindingEngine.Problem.UnknownEdge -> GameError.UnknownTrackEdge(problem.edge.number)
        is QuadTrackBindingEngine.Problem.UnknownStation -> GameError.UnknownStation(problem.station.rawValue)
        is QuadTrackBindingEngine.Problem.DuplicateID,
        is QuadTrackBindingEngine.Problem.Malformed,
        is QuadTrackBindingEngine.Problem.InvalidSlot,
        is QuadTrackBindingEngine.Problem.RangeOutsideEdge,
        is QuadTrackBindingEngine.Problem.OverlappingMembers,
        -> GameError.InvalidTrackGeometry
    }

    /**
     * Decision 1368: keeps only members on standing edges within their lengths,
     * and faces of standing stations and edges; bindings left empty are dropped
     * (`GameWorld.pruneQuadTrackBindings()`).
     */
    fun pruneQuadTrackBindings(world: GameWorldEngine.GameWorld) {
        if (world.quadTrackBindings.isEmpty()) return
        val network = world.network
        val standing = world.stations.mapTo(HashSet()) { it.id }
        val kept = world.quadTrackBindings.mapNotNull { binding ->
            binding.keeping(standing = { edgeId -> network.edge(edgeId)?.length }, stations = standing)
        }
        world.quadTrackBindings = kept.toMutableList()
    }

    /**
     * Decision 1368: updates bindings when edge [id] is split at [cut] into
     * ([firstEdge], [firstLength]) and ([secondEdge], [secondLength])
     * (`GameWorld.splitQuadTrackBindings(_:at:into:_:)`).
     */
    fun splitQuadTrackBindings(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        at: Long,
        firstEdge: TrackEdgeID,
        firstLength: Long,
        secondEdge: TrackEdgeID,
        secondLength: Long,
    ) {
        val affected = world.quadTrackBindings.any { binding ->
            binding.members.any { it.edge == id } || binding.stationFaces.any { it.edge == id }
        }
        if (!affected) return
        val network = world.network
        val parts = listOf(firstEdge, secondEdge)
        fun faceEdge(station: StationID): TrackEdgeID =
            parts.firstOrNull { part -> network.platformsOn(part).any { it.station == station.rawValue } }
                ?: firstEdge
        world.quadTrackBindings = world.quadTrackBindings.map { binding ->
            binding.splitting(
                id = id,
                at = at,
                first = firstEdge,
                firstLength = firstLength,
                second = secondEdge,
                secondLength = secondLength,
                faceEdge = ::faceEdge,
            )
        }.toMutableList()
        pruneQuadTrackBindings(world)
    }

    /**
     * Decision 1368: updates bindings when edges in [was] were reshaped and
     * grown/shrunk by [grown] (`GameWorld.followGrownEdges(_:was:)`).
     */
    fun followGrownEdges(
        world: GameWorldEngine.GameWorld,
        grown: Map<TrackEdgeID, QuadTrackBindingEngine.Growth>,
        was: Map<TrackEdgeID, Long>,
    ) {
        if (world.quadTrackBindings.isEmpty()) return
        val growth = HashMap(grown)
        for (id in was.keys) {
            if (id !in growth) growth[id] = QuadTrackBindingEngine.Growth(from = 0L, to = 0L)
        }
        val lengths = HashMap<TrackEdgeID, Long>(was.size)
        for (id in was.keys) {
            world.network.edge(id)?.let { lengths[id] = it.length }
        }
        world.quadTrackBindings = world.quadTrackBindings.map { binding ->
            binding.following(grown = growth, was = was, lengths = lengths)
        }.toMutableList()
        pruneQuadTrackBindings(world)
    }

    /**
     * Invariant check for `world.quadTrackBindings`
     * (`GameWorld.quadTrackBindingsProblem()`).
     */
    fun quadTrackBindingsProblem(world: GameWorldEngine.GameWorld): String? {
        if (!GameWorldEngine.isStrictlyIncreasing(world.quadTrackBindings.map { it.id.rawValue }, below = Long.MAX_VALUE)) {
            return "Four-track bindings are kept by ascending ID, each once, from 1."
        }
        val problem = QuadTrackBindingEngine.validateAllProblem(
            bindings = world.quadTrackBindings,
            network = networkSnapshot(world.network),
            stations = world.stations.map { it.id },
        )
        if (problem != null) {
            return "Each four-track binding names edges and stations the world has, within its edges, overlapping no other: $problem."
        }
        return null
    }

    private fun networkSnapshot(network: RailwayNetworkEngine.RailwayNetwork): QuadTrackBindingEngine.NetworkSnapshot =
        QuadTrackBindingEngine.NetworkSnapshot(
            edgeLengths = network.edges.associate { it.id to it.length },
        )
}
