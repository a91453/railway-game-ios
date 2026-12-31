package io.github.a91453.railwaygame

/*
 * Decision 2181 (Android port of decision 951): what a train runs on,
 * `Sources/GameCore/Railway/TrackSystem.swift`, rule for rule. Ordinary track,
 * or the guideway of a straddle monorail, a maglev or a suspended monorail; a
 * guideway is its trains' alone.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Swift changes the world
 * in place where this returns the lines or the edges changed. How a line's
 * trains drive ([MountainTrkJourney], decision 2159) is worked out by GameCore's
 * path search and comes in as a value. The train types are
 * [RollingStockType]'s, whose own table of track kinds is what the app's train
 * choices already show; the tests hold the two to the same answers. Change iOS
 * first: the tests lock the Swift source.
 */

/** What a train runs on (iOS `TrackSystem`). */
internal enum class TrackSystem(
    override val rawValue: String,
    /** The fastest any train runs on it, km/h; `null` on ordinary track, which has no limit of its own. */
    val speedLimit: Long?,
    /** What an edge of it costs, in thousandths of ordinary track carried the same way over the same ground. */
    val costPermille: Long,
) : MultiRegionRawValue {
    /** Two steel rails: every train but the three guideway trains. */
    CONVENTIONAL("conventional", speedLimit = null, costPermille = 1_000),

    /** The straddle monorail's beam. */
    STRADDLE("straddle", speedLimit = 80, costPermille = 1_200),

    /** The maglev's guideway. */
    MAGLEV("maglev", speedLimit = 100, costPermille = 1_600),

    /** The suspended monorail's beam. */
    SUSPENDED("suspended", speedLimit = 75, costPermille = 1_300),
    ;

    /** Whether it is a guideway: anything but ordinary track. */
    val isGuideway: Boolean get() = this != CONVENTIONAL

    companion object {
        /** The track a train of [type] runs on; the standard car (`null`), on ordinary track (`Train.trackSystem`). */
        fun of(type: RollingStockType?): TrackSystem = when (type?.trackSystem) {
            null, RollingStockTrackSystem.CONVENTIONAL -> CONVENTIONAL
            RollingStockTrackSystem.STRADDLE -> STRADDLE
            RollingStockTrackSystem.MAGLEV -> MAGLEV
            RollingStockTrackSystem.SUSPENDED -> SUSPENDED
        }
    }
}

/** A row of the table of which train runs on which track: a system, with mountain track a row of its own (iOS `TrackKind`). */
internal enum class TrackKind(override val rawValue: String, val system: TrackSystem) : MultiRegionRawValue {
    CONVENTIONAL("conventional", TrackSystem.CONVENTIONAL),
    MOUNTAIN("mountain", TrackSystem.CONVENTIONAL),
    STRADDLE("straddle", TrackSystem.STRADDLE),
    MAGLEV("maglev", TrackSystem.MAGLEV),
    SUSPENDED("suspended", TrackSystem.SUSPENDED),
    ;

    companion object {
        /** The kind of track of [system], mountain track or not; only ordinary track is ever mountain track. */
        fun of(system: TrackSystem, mountain: Boolean): TrackKind = when (system) {
            TrackSystem.CONVENTIONAL -> if (mountain) MOUNTAIN else CONVENTIONAL
            TrackSystem.STRADDLE -> STRADDLE
            TrackSystem.MAGLEV -> MAGLEV
            TrackSystem.SUSPENDED -> SUSPENDED
        }
    }
}

/** Which train runs on which track (iOS `TrackCompatibility`). */
internal object TrackCompatibility {
    /** Whether a train of [type] (`null`, the standard car) runs on track of [kind]. */
    fun runs(type: RollingStockType?, kind: TrackKind): Boolean {
        val system = TrackSystem.of(type)
        return when (kind) {
            TrackKind.CONVENTIONAL -> system == TrackSystem.CONVENTIONAL
            TrackKind.MOUNTAIN -> system == TrackSystem.CONVENTIONAL && type?.climbsMountains == true
            TrackKind.STRADDLE, TrackKind.MAGLEV, TrackKind.SUSPENDED -> system == kind.system
        }
    }
}

/** What an edge of a system costs, and whether that overflowed; [value] means nothing when it did. */
internal data class TrackSystemPrice(val value: Long, val overflow: Boolean)

/** An edge as the system rules read it. */
internal data class TrackSystemEdge(
    val id: Long,
    val from: Long,
    val to: Long,
    val mountain: Boolean = false,
    val system: TrackSystem = TrackSystem.CONVENTIONAL,
) {
    /** Its row of the table (`TrackEdge.kind`). */
    val kind: TrackKind get() = TrackKind.of(system, mountain)
}

/** A train as the system rules read it: its type, and the edges it stands on, its head's first; none when unplaced. */
internal data class TrackSystemTrain(val id: Long, val type: RollingStockType? = null, val edges: List<Long> = emptyList())

/** A line as the system rules read it. */
internal data class TrackSystemLine(
    val id: Long,
    /** The trains of its own service. */
    val trains: List<Long> = emptyList(),
    /** The trains of each of its patterns. */
    val patternTrains: List<List<Long>> = emptyList(),
    val isRing: Boolean = false,
    /** How each service drives, each way round a ring; one left out has no way through. */
    val journeys: Map<MountainTrkJourneyKey, MountainTrkJourney> = emptyMap(),
) {
    /** The line's own service and its patterns. */
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOf(service: Int): List<Long> = if (service == 0) trains else patternTrains[service - 1]

    /** The edges service [service] starts on and runs along, for each way it drives (`edges(of:)`). */
    fun edgesOf(service: Int): List<Set<Long>> {
        val directions = if (isRing) EmptyRunPlatRingDirection.entries else listOf(EmptyRunPlatRingDirection.INNER)
        return directions.mapNotNull { journeys[MountainTrkJourneyKey(service, it)] }
            .map { journey -> setOfNotNull(journey.startEdge) + journey.legEdges }
    }
}

/** The part of a world the system rules read. */
internal data class TrackSystemWorld(
    /** The numbers of the network's nodes, in ascending order. */
    val nodes: List<Long> = emptyList(),
    /** The network's edges, in ascending order. */
    val edges: List<TrackSystemEdge> = emptyList(),
    val trains: List<TrackSystemTrain> = emptyList(),
    val lines: List<TrackSystemLine> = emptyList(),
) {
    private val edgesByID = edges.associateBy { it.id }

    fun edge(id: Long): TrackSystemEdge? = edgesByID[id]
}

/** The rules of decision 951. */
internal object TrackSystemEngine {
    /**
     * What an edge of [system] costs when ordinary track there costs [ordinary],
     * rounded half up, and whether that overflowed (`TrackSystem.price(of:on:)`).
     */
    fun price(ordinary: Long, system: TrackSystem): TrackSystemPrice {
        if (!system.isGuideway) return TrackSystemPrice(ordinary, overflow = false)
        // `GameWorld.share(of:_:_:)` of `costPermille` in 1,000: the whole times first, then the rest.
        val whole = system.costPermille / 1_000
        val rest = system.costPermille % 1_000
        val a = ordinary * whole
        val b = ordinary * rest
        val overflow = !fits(ordinary, whole) || !fits(ordinary, rest)
        return TrackSystemPrice(a + Math.addExact(b, 500L) / 1_000, overflow)
    }

    /**
     * The speed limits along an edge of [geometry] shaped by [curve]: its
     * curves', its grade's on mountain track, and on a guideway the guideway's
     * over the whole of it, merged (`TrackSystem.speedLimits(of:curve:mountain:system:)`).
     */
    fun speedLimits(geometry: TrackClearanceGeometry, curve: CurveSpeedCurve, mountain: Boolean, system: TrackSystem): List<TrackSpeedLimit> {
        val limits = MountainTrackEngine.speedLimits(geometry, curve, mountain)
        val speed = system.speedLimit ?: return limits
        if (geometry.length <= 0) return limits
        return CurveSpeedLimitEngine.merged(limits + TrackSpeedLimit(0, geometry.length, speed), within = geometry.length)
    }

    /**
     * The kinds of track [line] runs on: those of the edges its services start
     * on, run along or stop on; none for a line with no way through
     * (`trackKinds(of:)`).
     */
    fun trackKinds(world: TrackSystemWorld, line: TrackSystemLine): Set<TrackKind> =
        (0 until line.serviceCount).flatMap(line::edgesOf).flatMapTo(mutableSetOf()) { edges -> edges.mapNotNull { world.edge(it)?.kind } }

    /** The kinds of track line [id] runs on; none for a line the world does not have (`trackKinds(ofLine:)`). */
    fun trackKinds(world: TrackSystemWorld, id: Long): Set<TrackKind> =
        world.lines.firstOrNull { it.id == id }?.let { trackKinds(world, it) }.orEmpty()

    /** Whether the network has any guideway (`hasGuideways`). */
    fun hasGuideways(world: TrackSystemWorld): Boolean = world.edges.any { it.system.isGuideway }

    /**
     * Whether a train of [type] may be put on [line]: it runs on every kind of
     * track the line runs on. Mountain track is left to decision 515's own rule
     * (`runs(_:on:)`).
     */
    fun runs(world: TrackSystemWorld, type: RollingStockType?, line: TrackSystemLine): Boolean {
        if (!TrackSystem.of(type).isGuideway && !hasGuideways(world)) return true
        return trackKinds(world, line).all { it == TrackKind.MOUNTAIN || TrackCompatibility.runs(type, it) }
    }

    /**
     * Whether [train] may stand on or run over [edges] by hand: each is of its
     * system. A guideway train a line that runs on ordinary track still holds
     * from before save version 112 may also be on ordinary track
     * (`runs(_:over:)`).
     */
    fun runsOver(world: TrackSystemWorld, train: TrackSystemTrain, edges: Iterable<Long>): Boolean {
        val system = TrackSystem.of(train.type)
        if (!system.isGuideway && !hasGuideways(world)) return true
        val others = edges.mapNotNull { world.edge(it)?.system }.toSet() - system
        if (others.isEmpty()) return true
        if (!system.isGuideway || others != setOf(TrackSystem.CONVENTIONAL)) return false
        val line = world.lines.firstOrNull { line -> (0 until line.serviceCount).any { train.id in line.trainsOf(it) } } ?: return false
        return TrackKind.CONVENTIONAL in trackKinds(world, line)
    }

    /**
     * The world's lines after each that runs on a guideway let go every train of
     * another system (`releaseTrainsOffTheirSystem()`). A guideway train on a
     * line that runs on ordinary track only is left.
     */
    fun releasingTrainsOffTheirSystem(world: TrackSystemWorld): List<TrackSystemLine> {
        if (!hasGuideways(world)) return world.lines
        val systems = world.trains.associate { it.id to TrackSystem.of(it.type) }
        return world.lines.map { line ->
            if (line.trains.isEmpty() && line.patternTrains.all { it.isEmpty() }) return@map line
            val guideways = trackKinds(world, line).map { it.system }.filter { it.isGuideway }.toSet()
            if (guideways.isEmpty()) return@map line
            fun stays(id: Long): Boolean = guideways == setOf(systems[id] ?: TrackSystem.CONVENTIONAL)
            line.copy(trains = line.trains.filter(::stays), patternTrains = line.patternTrains.map { it.filter(::stays) })
        }
    }

    /**
     * The edges that become a guideway, and of which system, in a world from
     * before save version 112, where every edge is ordinary track
     * (`layGuideways()`).
     *
     * A piece of the network (the edges joined to each other through their
     * nodes) becomes the guideway of one system when a line whose trains are all
     * of that system runs on it, or a train of it stands on it, and nothing else
     * does: no other system's line or train, and no mountain track. Any other
     * piece stays ordinary track. A line with no train decides nothing.
     */
    fun layingGuideways(world: TrackSystemWorld): Map<Long, TrackSystem> {
        val systems = world.trains.associate { it.id to TrackSystem.of(it.type) }
        if (systems.values.none { it.isGuideway }) return emptyMap()

        // Each piece of the network, by its lowest node's place in the list.
        val piece = world.nodes.indices.toList().toIntArray()
        fun root(start: Int): Int {
            var index = start
            while (piece[index] != index) index = piece[index]
            return index
        }
        val place = world.nodes.withIndex().associate { (index, node) -> node to index }
        for (edge in world.edges) {
            val a = root(place[edge.from] ?: continue)
            val b = root(place[edge.to] ?: continue)
            if (a != b) piece[maxOf(a, b)] = minOf(a, b)
        }
        fun pieceOf(edge: Long): Int? = world.edge(edge)?.let { place[it.from] }?.let(::root)

        // Every system that runs on each piece.
        val found = mutableMapOf<Int, MutableSet<TrackSystem>>()
        fun note(system: TrackSystem, edge: Long) {
            found.getOrPut(pieceOf(edge) ?: return) { mutableSetOf() } += system
        }
        for (edge in world.edges) if (edge.mountain) note(TrackSystem.CONVENTIONAL, edge.id)
        for (train in world.trains) for (edge in train.edges) note(TrackSystem.of(train.type), edge)
        for (line in world.lines) {
            for (service in 0 until line.serviceCount) {
                val running = line.trainsOf(service).mapTo(mutableSetOf()) { systems[it] ?: TrackSystem.CONVENTIONAL }
                for (edge in line.edgesOf(service).flatten()) for (system in running) note(system, edge)
            }
        }

        return buildMap {
            for (edge in world.edges) {
                val system = found[pieceOf(edge.id) ?: continue]?.singleOrNull() ?: continue
                if (system.isGuideway) put(edge.id, system)
            }
        }
    }

    /** Whether `a * b` fits a `Long`. */
    private fun fits(a: Long, b: Long): Boolean = Math.multiplyHigh(a, b) == (a * b) shr 63
}
