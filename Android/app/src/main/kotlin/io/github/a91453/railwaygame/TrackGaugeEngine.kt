package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of decisions 970, 975, 993, 1028, 1029, 1041,
 * 1102, 1119, 1265, 1855 and 1896): rail gauges, loading gauges, track and
 * train gauges, real-line gauge lookup, line / edge compatibility checks,
 * releasing off-gauge trains, joined-gauge defaults, and pre-v114 gauge laying
 * of `Sources/GameCore/Railway/TrackGauge.swift`, rule for rule.
 *
 * Reuses `TrainID`, `TrackNodeID`, `TrackEdgeID`, `TrackPlatform`,
 * `TrackPieces` (decision 2178), `RollingStockTrackSystem`,
 * `RollingStockRailGauge`, `RollingStockLoadingGauge`, `RollingStockTrackGauge`,
 * `RollingStockTrainGauge` (decision 2126), `EmptyRunPlatRingDirection`
 * (decision 2153), `MountainTrkJourney`, `MountainTrkJourneyKey` (decision
 * 2159) and `MultiRegionJson` (decision 2119). Pure values, exact integers;
 * GameCore stays the sole authority for a running game. Change iOS first: the
 * tests lock the Swift source.
 */

/** How far apart a track's rails are, in millimetres (`RailGauge`, decision 970). */
internal enum class RailGauge(val rawValue: Int) : MultiRegionEncodable {
    /** Alishan Forest Railway's 762 mm. */
    FOREST(762),

    /** Taiwan Railway and Japan conventional lines' 1,067 mm ("Cape gauge"). */
    CAPE(1_067),

    /** Standard gauge, 1,435 mm. */
    STANDARD(1_435),

    /** Finland's 1,524 mm. */
    BROAD(1_524),
    ;

    /** The gauge in millimetres (`RailGauge.millimetres`). */
    val millimetres: Int get() = rawValue

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue.toLong())

    fun toRollingStock(): RollingStockRailGauge = when (this) {
        FOREST -> RollingStockRailGauge.FOREST
        CAPE -> RollingStockRailGauge.CAPE
        STANDARD -> RollingStockRailGauge.STANDARD
        BROAD -> RollingStockRailGauge.BROAD
    }

    companion object {
        fun fromRawValue(rawValue: Int): RailGauge? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromRollingStock(gauge: RollingStockRailGauge): RailGauge = when (gauge) {
            RollingStockRailGauge.FOREST -> FOREST
            RollingStockRailGauge.CAPE -> CAPE
            RollingStockRailGauge.STANDARD -> STANDARD
            RollingStockRailGauge.BROAD -> BROAD
        }

        fun fromJson(json: JsonValue): RailGauge {
            val raw = MultiRegionJson.asLong(json)
            if (raw !in Int.MIN_VALUE..Int.MAX_VALUE) {
                throw MultiRegionDecodingException("RailGauge $raw is out of range.")
            }
            return fromRawValue(raw.toInt())
                ?: throw MultiRegionDecodingException("$raw is not a RailGauge.")
        }

        fun fromJson(text: String): RailGauge = fromJson(MultiRegionJson.parse(text))
    }
}

/** How big a train a track's clearances take (`LoadingGauge`, decision 970). */
internal enum class LoadingGauge(override val rawValue: String) : MultiRegionRawValue {
    CONVENTIONAL("conventional"),
    SHINKANSEN("shinkansen"),
    ;

    fun toRollingStock(): RollingStockLoadingGauge = when (this) {
        CONVENTIONAL -> RollingStockLoadingGauge.CONVENTIONAL
        SHINKANSEN -> RollingStockLoadingGauge.SHINKANSEN
    }

    companion object {
        fun fromRawValue(rawValue: String): LoadingGauge? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromRollingStock(loading: RollingStockLoadingGauge): LoadingGauge = when (loading) {
            RollingStockLoadingGauge.CONVENTIONAL -> CONVENTIONAL
            RollingStockLoadingGauge.SHINKANSEN -> SHINKANSEN
        }

        fun fromJson(json: JsonValue): LoadingGauge = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): LoadingGauge = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * The gauge of an edge of ordinary track: one or more rail gauges (for
 * three-rail track) and its loading gauge (`TrackGauge`, decision 970).
 */
internal data class TrackGauge(
    val rails: Set<RailGauge>,
    val loading: LoadingGauge = LoadingGauge.CONVENTIONAL,
) : MultiRegionEncodable {
    init {
        require(rails.isNotEmpty()) { "A track has at least one rail gauge." }
    }

    constructor(rail: RailGauge, loading: LoadingGauge = LoadingGauge.CONVENTIONAL) :
        this(setOf(rail), loading)

    /** Its rail gauges, narrowest first (`TrackGauge.sortedRails`). */
    val sortedRails: List<RailGauge> get() = rails.sorted()

    /**
     * Command-log code: rail gauges in millimetres narrowest first joined by
     * `+`, plus `"s"` for Shinkansen loading gauge (`TrackGauge.code`).
     */
    val code: String
        get() = sortedRails.joinToString("+") { it.millimetres.toString() } +
            if (loading == LoadingGauge.SHINKANSEN) "s" else ""

    /** Its widest rail gauge (`TrackGauge.widest`). */
    val widest: RailGauge get() = rails.maxOrNull() ?: RailGauge.CAPE

    /** Track taking everything either this or [other] takes (`TrackGauge.merged(with:)`). */
    fun merged(with: TrackGauge): TrackGauge =
        TrackGauge(
            rails = rails + with.rails,
            loading = if (loading >= with.loading) loading else with.loading,
        )

    /** Encodes `{"rails": [...], "loading"?: "shinkansen"}`, omitting conventional loading. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "rails" to MultiRegionJson.array(sortedRails),
        "loading" to if (loading != LoadingGauge.CONVENTIONAL) loading.toJson() else null,
    )

    fun toRollingStock(): RollingStockTrackGauge = RollingStockTrackGauge(
        rails = rails.map { it.toRollingStock() }.toSet(),
        loading = loading.toRollingStock(),
    )

    companion object {
        val CAPE = TrackGauge(RailGauge.CAPE)
        val STANDARD = TrackGauge(RailGauge.STANDARD)
        val SHINKANSEN = TrackGauge(RailGauge.STANDARD, LoadingGauge.SHINKANSEN)
        val FOREST = TrackGauge(RailGauge.FOREST)
        val BROAD = TrackGauge(RailGauge.BROAD)

        /** Default gauge of newly built ordinary track (`TrackGauge.default`). */
        val DEFAULT = CAPE

        /** Gauges offered by the track tool, in order (`TrackGauge.offered`). */
        val OFFERED: List<TrackGauge> = listOf(CAPE, STANDARD, SHINKANSEN, FOREST, BROAD)

        fun fromRollingStock(gauge: RollingStockTrackGauge): TrackGauge = TrackGauge(
            rails = gauge.rails.map(RailGauge::fromRollingStock).toSet(),
            loading = LoadingGauge.fromRollingStock(gauge.loading),
        )

        /**
         * Parses a gauge code (`"1067"`, `"1435s"`, `"1067+1435s"`), returning
         * `null` for any invalid, duplicate or unsorted code (`TrackGauge.init?(code:)`).
         */
        fun fromCode(code: String): TrackGauge? {
            val loading = if (code.endsWith("s")) LoadingGauge.SHINKANSEN else LoadingGauge.CONVENTIONAL
            val text = if (loading == LoadingGauge.SHINKANSEN) code.dropLast(1) else code
            val parts = text.split("+")
            if (parts.isEmpty()) return null
            val gauges = ArrayList<RailGauge>(parts.size)
            for (part in parts) {
                val parsed = part.toIntOrNull()?.let(RailGauge::fromRawValue) ?: return null
                gauges.add(parsed)
            }
            if (gauges.toSet().size != gauges.size || gauges != gauges.sorted()) return null
            return TrackGauge(rails = gauges.toSet(), loading = loading)
        }

        /**
         * The gauge a bought real line is laid at, by its data name
         * (`"tra:PINGXI"`, `"kintetsu:F"`, `"fksubway:N"`), matching Swift's
         * `TrackGauge.ofRealLine(_:)` including `split(separator: ":", maxSplits: 1)`
         * empty-subsequence omission.
         */
        fun ofRealLine(name: String): TrackGauge? {
            val parts = splitOmittingEmpty(name, ':', maxSplits = 1)
            val system = parts.firstOrNull() ?: return null
            return when (system) {
                "tra", "tra_sched", "jrkyushu" -> CAPE
                "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen" ->
                    SHINKANSEN
                "jrwest", "nankai", "jreast" -> CAPE
                "afr", "afr_sched" -> FOREST
                "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "hkmtr",
                "kumamotocity", "nagasakitram", "kagoshimatram",
                "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
                -> STANDARD
                "kintetsu" -> if (parts.size > 1 && parts[1] in KINTETSU_CAPE_LINES) CAPE else STANDARD
                "vr" -> BROAD
                "fksubway" -> if (parts.size > 1 && parts[1] == "N") STANDARD else CAPE
                else -> null
            }
        }

        /**
         * Decodes `{"rails": [1067, 1435], "loading"?: "shinkansen"}`, refusing
         * empty / duplicate / unsorted rails and explicit conventional loading
         * (`TrackGauge.init(from:)`).
         */
        fun fromJson(json: JsonValue): TrackGauge {
            val container = MultiRegionJsonObject(json)
            val rails = container.list("rails", RailGauge::fromJson)
            if (rails.isEmpty() || rails.toSet().size != rails.size || rails != rails.sorted()) {
                throw MultiRegionDecodingException(
                    "A track's rail gauges are at least one, each once, narrowest first.",
                )
            }
            val loading = if ("loading" in container.keys) {
                LoadingGauge.fromJson(container.value("loading"))
            } else {
                LoadingGauge.CONVENTIONAL
            }
            if (loading == LoadingGauge.CONVENTIONAL && "loading" in container.keys) {
                throw MultiRegionDecodingException("A conventional loading gauge is not written.")
            }
            return TrackGauge(rails = rails.toSet(), loading = loading)
        }

        fun fromJson(text: String): TrackGauge = fromJson(MultiRegionJson.parse(text))

        private val KINTETSU_CAPE_LINES = setOf("F", "N", "O", "P")

        /** Matches Swift's `String.split(separator:maxSplits: 1, omittingEmptySubsequences: true)`. */
        private fun splitOmittingEmpty(text: String, separator: Char, maxSplits: Int): List<String> {
            val result = mutableListOf<String>()
            val len = text.length
            var i = 0
            while (i < len && text[i] == separator) i += 1
            while (i < len) {
                if (result.size == maxSplits) {
                    result.add(text.substring(i))
                    break
                }
                val start = i
                while (i < len && text[i] != separator) i += 1
                result.add(text.substring(start, i))
                if (i < len) {
                    if (result.size == maxSplits) {
                        i += 1
                    } else {
                        while (i < len && text[i] == separator) i += 1
                    }
                }
            }
            return result
        }
    }
}

/** The wheels and body of a real train (`TrainGauge`, decision 970). */
internal data class TrainGauge(
    val rail: RailGauge,
    val loading: LoadingGauge = LoadingGauge.CONVENTIONAL,
) {
    /** Whether this train runs on ordinary track of [gauge] (`TrainGauge.runs(on:)`). */
    fun runs(on: TrackGauge): Boolean = rail in on.rails && loading <= on.loading

    fun toRollingStock(): RollingStockTrainGauge = RollingStockTrainGauge(
        rail = rail.toRollingStock(),
        loading = loading.toRollingStock(),
    )

    companion object {
        val CAPE = TrainGauge(RailGauge.CAPE)
        val STANDARD = TrainGauge(RailGauge.STANDARD)
        val SHINKANSEN = TrainGauge(RailGauge.STANDARD, LoadingGauge.SHINKANSEN)
        val FOREST = TrainGauge(RailGauge.FOREST)

        fun fromRollingStock(gauge: RollingStockTrainGauge): TrainGauge = TrainGauge(
            rail = RailGauge.fromRollingStock(gauge.rail),
            loading = LoadingGauge.fromRollingStock(gauge.loading),
        )
    }
}

/** An edge end at a node as read by [TrackGaugeEngine] (`TrackNodeEnd`). */
internal data class TrackGaugeNodeEnd(
    val edge: TrackEdgeID,
)

/** A node of the track network as read by [TrackGaugeEngine] (`TrackNode`). */
internal data class TrackGaugeNode(
    val id: TrackNodeID,
    val ends: List<TrackGaugeNodeEnd> = emptyList(),
)

/** An edge of the track network as read by [TrackGaugeEngine] (`TrackEdge`). */
internal data class TrackGaugeEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
    val mountain: Boolean = false,
    val system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    val gauge: TrackGauge = TrackGauge.DEFAULT,
) {
    val isGuideway: Boolean get() = system != RollingStockTrackSystem.CONVENTIONAL
}

/** Network snapshot read and updated by [TrackGaugeEngine] (`RailwayNetwork`). */
internal data class TrackGaugeNetwork(
    /** Nodes in ascending ID order. */
    val nodes: List<TrackGaugeNode>,
    /** Edges in ascending ID order. */
    val edges: List<TrackGaugeEdge>,
    val platforms: List<TrackPlatform> = emptyList(),
) {
    private val nodesById: Map<TrackNodeID, TrackGaugeNode> by lazy {
        val map = HashMap<TrackNodeID, TrackGaugeNode>(nodes.size)
        for (node in nodes) map.putIfAbsent(node.id, node)
        map
    }

    private val edgesById: Map<TrackEdgeID, TrackGaugeEdge> by lazy {
        val map = HashMap<TrackEdgeID, TrackGaugeEdge>(edges.size)
        for (edge in edges) map.putIfAbsent(edge.id, edge)
        map
    }

    fun node(id: TrackNodeID): TrackGaugeNode? = nodesById[id]

    fun edge(id: TrackEdgeID): TrackGaugeEdge? = edgesById[id]

    /**
     * Gauge of the lowest-numbered ordinary edge ending at [id], or `null`
     * (`RailwayNetwork.gauge(at:)`).
     */
    fun gaugeAt(id: TrackNodeID): TrackGauge? {
        val node = node(id) ?: return null
        return node.ends
            .map { it.edge }
            .sorted()
            .asSequence()
            .mapNotNull { edge(it) }
            .firstOrNull { !it.isGuideway }
            ?.gauge
    }

    fun toTrackPiecesNetwork(): TrackPiecesNetwork = TrackPiecesNetwork(
        nodes = nodes.map { TrackPiecesNode(it.id) },
        edges = edges.map {
            TrackPiecesEdge(
                id = it.id,
                from = it.from,
                to = it.to,
                system = it.system,
                gauge = it.gauge.toRollingStock(),
            )
        },
        platforms = platforms,
    )
}

/** A train snapshot as read by [TrackGaugeEngine] (`Train`). */
internal data class TrackGaugeTrain(
    val id: TrainID,
    val type: TrainType? = null,
    /** Edge under the head when placed, or `null` when unplaced. */
    val headEdge: TrackEdgeID? = null,
    val trailEdges: List<TrackEdgeID> = emptyList(),
) {
    val gauge: TrainGauge? get() = type?.gauge

    val isGuideway: Boolean get() = (type?.trackSystem ?: RollingStockTrackSystem.CONVENTIONAL) != RollingStockTrackSystem.CONVENTIONAL
}

/** A service line snapshot as read and updated by [TrackGaugeEngine] (`ServiceLine`). */
internal data class TrackGaugeLine(
    val id: Long,
    val stops: List<StationID> = emptyList(),
    val patternCalls: List<List<Int>> = emptyList(),
    val trains: List<TrainID> = emptyList(),
    val patternTrains: List<List<TrainID>> = emptyList(),
    val isRing: Boolean = false,
    /** Driven journeys per `(service, ringDirection)` (`GameWorld.journey(of:service:direction:)`). */
    val journeys: Map<MountainTrkJourneyKey, MountainTrkJourney> = emptyMap(),
) {
    val serviceCount: Int get() = 1 + maxOf(patternCalls.size, patternTrains.size)

    fun trainsOfService(service: Int): List<TrainID> =
        if (service == 0) trains else patternTrains.getOrElse(service - 1) { emptyList() }

    fun toTrackPiecesLine(): TrackPiecesLine = TrackPiecesLine(
        stops = stops.map { it.rawValue },
        patternCalls = patternCalls,
        isRing = isRing,
    )
}

/** A bought real line's recorded track edges as read by [TrackGaugeEngine.layGauges] (`LineAcquisition`). */
internal data class TrackGaugeAcquisition(
    val realLine: String,
    val track: List<TrackEdgeID>? = null,
)

/** World snapshot read and updated by [TrackGaugeEngine] (`GameWorld`). */
internal data class TrackGaugeWorld(
    val network: TrackGaugeNetwork,
    val trains: List<TrackGaugeTrain> = emptyList(),
    val lines: List<TrackGaugeLine> = emptyList(),
    val acquisitions: List<TrackGaugeAcquisition> = emptyList(),
) {
    fun line(id: Long): TrackGaugeLine? = lines.firstOrNull { it.id == id }
}

/** Track and train gauge compatibility, release, default and migration rules (`TrackGauge.swift`). */
internal object TrackGaugeEngine {
    /** Rail gauges a train of no real model runs on (`TrackCompatibility.anyModelRails`). */
    val ANY_MODEL_RAILS: Set<RailGauge> = setOf(RailGauge.CAPE, RailGauge.STANDARD, RailGauge.BROAD)

    /**
     * Whether a train of [type] (`null`, the standard car) runs on ordinary
     * track of [onGauge] (`TrackCompatibility.runs(_:onGauge:)`).
     */
    fun runs(type: TrainType?, onGauge: TrackGauge): Boolean {
        val wheels = type?.gauge ?: return onGauge.rails.any { it in ANY_MODEL_RAILS }
        return wheels.runs(on = onGauge)
    }

    /** Ordinary-track gauges [line] runs on (`GameWorld.trackGauges(of:)`). */
    fun trackGauges(world: TrackGaugeWorld, line: TrackGaugeLine): Set<TrackGauge> {
        val gauges = HashSet<TrackGauge>()
        val directions = if (line.isRing) {
            EmptyRunPlatRingDirection.entries
        } else {
            listOf(EmptyRunPlatRingDirection.INNER)
        }
        for (service in 0 until line.serviceCount) {
            for (direction in directions) {
                val journey = line.journeys[MountainTrkJourneyKey(service, direction)] ?: continue
                for (edgeNumber in journeyEdges(journey)) {
                    val edge = world.network.edge(TrackEdgeID.edge(edgeNumber))
                    if (edge != null && !edge.isGuideway) gauges.add(edge.gauge)
                }
            }
        }
        return gauges
    }

    /** Ordinary-track gauges of line [lineId] (`GameWorld.trackGauges(ofLine:)`). */
    fun trackGauges(world: TrackGaugeWorld, lineId: Long): Set<TrackGauge> =
        world.line(lineId)?.let { trackGauges(world, it) } ?: emptySet()

    /**
     * Whether every train of no real model runs on every ordinary edge
     * (`GameWorld.anyModelRunsEverywhere`).
     */
    fun anyModelRunsEverywhere(world: TrackGaugeWorld): Boolean =
        world.network.edges.none { edge ->
            !edge.isGuideway && edge.gauge.rails.none { it in ANY_MODEL_RAILS }
        }

    /** Whether a train of [type] fits the gauges of [line] (`GameWorld.fitsGauge(_:on:)`). */
    fun fitsGauge(world: TrackGaugeWorld, type: TrainType?, line: TrackGaugeLine): Boolean {
        if (type?.gauge == null && anyModelRunsEverywhere(world)) return true
        if (world.network.edges.none { !it.isGuideway && !runs(type, it.gauge) }) return true
        val pieces = TrackPieces(world.network.toTrackPiecesNetwork())
        val laid = pieces.gauges()
        val linePieces = pieces.pieces(line.toTrackPiecesLine())
        if (linePieces.all { piece ->
                laid[piece]?.all { runs(type, TrackGauge.fromRollingStock(it)) } ?: true
            }
        ) {
            return true
        }
        return trackGauges(world, line).all { runs(type, it) }
    }

    /** [fitsGauge] for line [lineId]; `true` when unknown (`GameWorld.fitsGauge(_:ofLine:)`). */
    fun fitsGauge(world: TrackGaugeWorld, type: TrainType?, lineId: Long): Boolean =
        world.line(lineId)?.let { fitsGauge(world, type, it) } ?: true

    /** Whether [train] fits the gauges of every ordinary edge in [edges] (`GameWorld.fitsGauge(_:over:)`). */
    fun fitsGauge(world: TrackGaugeWorld, train: TrackGaugeTrain, edges: Iterable<TrackEdgeID>): Boolean {
        if (train.gauge == null && anyModelRunsEverywhere(world)) return true
        return edges.all { id ->
            val edge = world.network.edge(id)
            if (edge == null || edge.isGuideway) true else runs(train.type, edge.gauge)
        }
    }

    /**
     * Line indices whose journeys must be driven to check whether their
     * assigned trains stay on their gauges (`GameWorld.linesToDriveForGauges(_:)`).
     */
    fun linesToDriveForGauges(world: TrackGaugeWorld, types: Map<TrainID, TrainType?>): List<Int> {
        val pieces = TrackPieces(world.network.toTrackPiecesNetwork())
        val laid = pieces.gauges()
        return world.lines.indices.filter { index ->
            val line = world.lines[index]
            val assignedIds = line.trains + line.patternTrains.flatten()
            val assigned = assignedIds.filter { it in types }.map { types[it] }.toSet()
            if (assigned.isEmpty()) return@filter false
            pieces.pieces(line.toTrackPiecesLine()).any { piece ->
                laid[piece]?.any { gauge ->
                    val trackGauge = TrackGauge.fromRollingStock(gauge)
                    assigned.any { !runs(it, trackGauge) }
                } == true
            }
        }
    }

    /**
     * Removes from each line every ordinary-track train that no longer fits
     * the line's gauges (`GameWorld.releaseTrainsOffTheirGauge()`).
     */
    fun releaseTrainsOffTheirGauge(world: TrackGaugeWorld): TrackGaugeWorld {
        val hasReal = world.trains.any { it.gauge != null && !it.isGuideway }
        if (!hasReal && anyModelRunsEverywhere(world)) return world
        val types = HashMap<TrainID, TrainType?>()
        for (train in world.trains) {
            if (!train.isGuideway) types[train.id] = train.type
        }
        val toDrive = linesToDriveForGauges(world, types)
        if (toDrive.isEmpty()) return world
        val updatedLines = world.lines.toMutableList()
        var changed = false
        for (index in toDrive) {
            val line = updatedLines[index]
            val gauges = trackGauges(world, line)
            if (gauges.isEmpty()) continue
            fun stays(id: TrainID): Boolean {
                if (id !in types) return true
                val type = types[id]
                return gauges.all { runs(type, it) }
            }
            val allAssigned = line.trains + line.patternTrains.flatten()
            if (allAssigned.all(::stays)) continue
            updatedLines[index] = line.copy(
                trains = line.trains.filter(::stays),
                patternTrains = line.patternTrains.map { pattern -> pattern.filter(::stays) },
            )
            changed = true
        }
        return if (changed) world.copy(lines = updatedLines) else world
    }

    /**
     * Default gauge of a new ordinary edge between [from] and [to]
     * (`GameWorld.joinedGauge(from:to:mountain:)`).
     */
    fun joinedGauge(
        network: TrackGaugeNetwork,
        from: TrackNodeID,
        to: TrackNodeID,
        mountain: Boolean,
    ): TrackGauge {
        if (mountain) return TrackGauge.FOREST
        network.gaugeAt(from)?.let { return it }
        network.gaugeAt(to)?.let { return it }
        return TrackGauge.DEFAULT
    }

    /**
     * Computes edge gauge updates for a pre-version-114 save
     * (`GameWorld.layGauges()`): returns only edges whose gauge changes.
     */
    fun layGauges(world: TrackGaugeWorld): Map<TrackEdgeID, TrackGauge> {
        val needs = HashMap<TrackEdgeID, TrackGauge>()
        fun note(gauge: TrackGauge, id: TrackEdgeID) {
            val edge = world.network.edge(id) ?: return
            if (edge.isGuideway) return
            needs[id] = needs[id]?.merged(gauge) ?: gauge
        }
        fun gaugeOf(wheels: TrainGauge): TrackGauge = TrackGauge(wheels.rail, loading = wheels.loading)

        for (acquisition in world.acquisitions) {
            val track = acquisition.track ?: continue
            val real = TrackGauge.ofRealLine(acquisition.realLine) ?: continue
            for (edge in track) note(real, edge)
        }
        val wheels = HashMap<TrainID, TrainGauge>()
        for (train in world.trains) {
            if (train.isGuideway) continue
            val gauge = train.gauge ?: continue
            wheels[train.id] = gauge
            val head = train.headEdge ?: continue
            val asTrack = gaugeOf(gauge)
            note(asTrack, head)
            for (edge in train.trailEdges) note(asTrack, edge)
        }
        if (wheels.isNotEmpty()) {
            for (line in world.lines) {
                val directions = if (line.isRing) {
                    EmptyRunPlatRingDirection.entries
                } else {
                    listOf(EmptyRunPlatRingDirection.INNER)
                }
                for (service in 0 until line.serviceCount) {
                    val running = line.trainsOfService(service).mapNotNull { wheels[it] }.toSet()
                    if (running.isEmpty()) continue
                    for (direction in directions) {
                        val journey = line.journeys[MountainTrkJourneyKey(service, direction)] ?: continue
                        for (edgeNumber in journeyEdges(journey)) {
                            val edgeId = TrackEdgeID.edge(edgeNumber)
                            for (trainGauge in running) note(gaugeOf(trainGauge), edgeId)
                        }
                    }
                }
            }
        }
        if (needs.isEmpty() && world.network.edges.none { it.mountain }) return emptyMap()

        val piece = IntArray(world.network.nodes.size) { it }
        fun root(start: Int): Int {
            var index = start
            while (piece[index] != index) index = piece[index]
            return index
        }
        val place = HashMap<TrackNodeID, Int>(world.network.nodes.size)
        for ((index, node) in world.network.nodes.withIndex()) {
            place[node.id] = index
        }
        for (edge in world.network.edges) {
            if (edge.isGuideway) continue
            val from = place[edge.from] ?: continue
            val to = place[edge.to] ?: continue
            val a = root(from)
            val b = root(to)
            if (a != b) piece[maxOf(a, b)] = minOf(a, b)
        }
        val pieces = HashMap<Int, TrackGauge>()
        for (edge in world.network.edges) {
            val need = needs[edge.id] ?: continue
            val node = place[edge.from] ?: continue
            val key = root(node)
            pieces[key] = pieces[key]?.merged(need) ?: need
        }

        val laid = HashMap<TrackEdgeID, TrackGauge>()
        for (edge in world.network.edges) {
            if (edge.isGuideway) continue
            val gauge = needs[edge.id]
                ?: place[edge.from]?.let { pieces[root(it)] }
                ?: if (edge.mountain) TrackGauge.FOREST else TrackGauge.DEFAULT
            if (gauge != edge.gauge) laid[edge.id] = gauge
        }
        return laid
    }

    /** Applies [layGauges] to [world] and returns the updated world. */
    fun applyLayGauges(world: TrackGaugeWorld): TrackGaugeWorld {
        val laid = layGauges(world)
        if (laid.isEmpty()) return world
        val updatedEdges = world.network.edges.map { edge ->
            val next = laid[edge.id]
            if (next != null && next != edge.gauge && !edge.isGuideway) edge.copy(gauge = next) else edge
        }
        return world.copy(network = world.network.copy(edges = updatedEdges))
    }

    private fun journeyEdges(journey: MountainTrkJourney): Set<Long> {
        val result = HashSet<Long>(journey.legEdges.size + 1)
        journey.startEdge?.let { result.add(it) }
        result.addAll(journey.legEdges)
        return result
    }
}
