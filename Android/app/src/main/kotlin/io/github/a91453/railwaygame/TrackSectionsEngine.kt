package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of ARCHITECTURE decisions 95, 124, 132, 282 and
 * 951): track over the ground — automatic section classification, short-run
 * merging, cut-edge kept sections, earthwork and tall-pier pricing, open
 * stretches, load-time structure checks, long-section profile sampling, and
 * build-card cost breakdown of `Sources/GameCore/Railway/TrackSections.swift`,
 * rule for rule.
 *
 * Reuses `TrackNodeID`, `TrackEdgeID` (decision 2178), `TrackProfileStructure`,
 * `TrackProfileSectionKind`, `TrackProfile`, `WorldCoordinate`,
 * `CatalogPlanPoint` (decision 2148), `TrackClearanceCurve`,
 * `TrackClearanceSectionKind` (decision 2141), `TrackGeometry` (decision
 * 2166), `CatalogWorldBounds`, `WorldBoundsEngine` (decision 2174),
 * `LandEngine` (decision 2170), `GameEconConstructionCosts` (decision 2143),
 * `RollingStockTrackSystem` (decision 2126), `Money` (decision 2119),
 * `GameError` and `GameErrorOutcome` (decision 2174). Pure values, exact
 * 64-bit integers; GameCore stays the sole authority for a running game.
 * Change iOS first: the tests lock the Swift source.
 */

/** What carries a stretch of track (`TrackSectionKind`, decision 124). */
internal enum class TrackSectionKind(override val rawValue: String) : MultiRegionRawValue {
    /** Within [TrackSectionRules.LEVEL] of the ground. */
    SURFACE("surface"),

    /** On a fill above the ground. */
    EMBANKMENT("embankment"),

    /** In a cutting below the ground. */
    CUTTING("cutting"),

    /** On a viaduct over dry land. */
    VIADUCT("viaduct"),

    /** On a bridge, over water or a valley. */
    BRIDGE("bridge"),

    /** Underground. */
    TUNNEL("tunnel"),
    ;

    /** Explicit structure that carries track alike (`TrackSectionKind.structure`). */
    val structure: TrackProfileStructure
        get() = when (this) {
            SURFACE, EMBANKMENT, CUTTING -> TrackProfileStructure.SURFACE
            VIADUCT -> TrackProfileStructure.ELEVATED
            BRIDGE -> TrackProfileStructure.BRIDGE
            TUNNEL -> TrackProfileStructure.TUNNEL
        }

    /** Whether this is one of the three on-ground kinds (`TrackSectionKind.isOnGround`). */
    val isOnGround: Boolean get() = structure == TrackProfileStructure.SURFACE

    fun toProfileSectionKind(): TrackProfileSectionKind = when (this) {
        SURFACE -> TrackProfileSectionKind.SURFACE
        EMBANKMENT -> TrackProfileSectionKind.EMBANKMENT
        CUTTING -> TrackProfileSectionKind.CUTTING
        VIADUCT -> TrackProfileSectionKind.VIADUCT
        BRIDGE -> TrackProfileSectionKind.BRIDGE
        TUNNEL -> TrackProfileSectionKind.TUNNEL
    }

    fun toClearanceSectionKind(): TrackClearanceSectionKind = when (this) {
        SURFACE -> TrackClearanceSectionKind.SURFACE
        EMBANKMENT -> TrackClearanceSectionKind.EMBANKMENT
        CUTTING -> TrackClearanceSectionKind.CUTTING
        VIADUCT -> TrackClearanceSectionKind.VIADUCT
        BRIDGE -> TrackClearanceSectionKind.BRIDGE
        TUNNEL -> TrackClearanceSectionKind.TUNNEL
    }

    companion object {
        /** Kind of an explicit structure's every length (`TrackSectionKind.init(_:)`). */
        fun of(structure: TrackProfileStructure): TrackSectionKind = when (structure) {
            TrackProfileStructure.SURFACE, TrackProfileStructure.AUTOMATIC -> SURFACE
            TrackProfileStructure.ELEVATED -> VIADUCT
            TrackProfileStructure.BRIDGE -> BRIDGE
            TrackProfileStructure.TUNNEL -> TUNNEL
        }

        fun fromRawValue(rawValue: String): TrackSectionKind? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromProfileSectionKind(kind: TrackProfileSectionKind): TrackSectionKind = when (kind) {
            TrackProfileSectionKind.SURFACE -> SURFACE
            TrackProfileSectionKind.EMBANKMENT -> EMBANKMENT
            TrackProfileSectionKind.CUTTING -> CUTTING
            TrackProfileSectionKind.VIADUCT -> VIADUCT
            TrackProfileSectionKind.BRIDGE -> BRIDGE
            TrackProfileSectionKind.TUNNEL -> TUNNEL
        }

        fun fromJson(json: JsonValue): TrackSectionKind = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): TrackSectionKind = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * A run of an automatic edge's pricing lengths carried alike (`TrackSection`
 * in `TrackSections.swift`, named `TrackEdgeSection` to avoid colliding with
 * acoustic `TrackSection`).
 */
internal data class TrackEdgeSection(
    val kind: TrackSectionKind,
    /** How many pricing lengths it covers; at least one. */
    val lengths: Int,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "kind" to kind.toJson(),
        "lengths" to MultiRegionJson.number(lengths.toLong()),
    )

    companion object {
        fun fromJson(json: JsonValue): TrackEdgeSection {
            val container = MultiRegionJsonObject(json)
            return TrackEdgeSection(
                kind = TrackSectionKind.fromJson(container.value("kind")),
                lengths = container.int("lengths"),
            )
        }

        fun fromJson(text: String): TrackEdgeSection = fromJson(MultiRegionJson.parse(text))
    }
}

/** A stretch of an edge carried alike, by distance from its `from` node (`TrackSectionSpan`). */
internal data class TrackSectionSpan(
    val kind: TrackSectionKind,
    val start: Long,
    val end: Long,
)

/** Thresholds and earthwork formula of track over the ground (`TrackSectionRules`, decision 124). */
internal object TrackSectionRules {
    /** Within 2 m of the ground track is surface and no earthwork is paid. */
    const val LEVEL: Long = TrackProfileStructure.EMBANKMENT

    /** Fill higher than 8 m becomes a viaduct. */
    const val HIGHEST_FILL: Long = 512L

    /** A cutting deeper than 11 m becomes a tunnel. */
    const val DEEPEST_CUTTING: Long = 704L

    /** Joining a neighbour, an embankment may reach 15 m. */
    const val JOINED_FILL: Long = 960L

    /** Joining a neighbour, a cutting may reach 20 m. */
    const val JOINED_CUTTING: Long = 1_280L

    /** Maximum height of a viaduct or bridge above the ground: 64 m. */
    const val HIGHEST_DECK: Long = 4_096L

    /** Minimum bridge clearance above water: 4 m. */
    const val WATER_CLEARANCE: Long = 256L

    /** Minimum tunnel depth below water: 10 m. */
    const val UNDER_WATER: Long = 640L

    /** Above 15 m a viaduct or bridge incurs tall-pier extra cost. */
    const val TALL_PIER: Long = 960L

    /** Every 10 m above [TALL_PIER] adds one track price. */
    const val PIER_STEP: Long = 640L

    /** A run of fewer than 4 pricing lengths (64 m) joins a neighbour. */
    const val SHORTEST_RUN: Int = 4

    /** Earthwork numerator divisor (`TrackSectionRules.earthworkDivisor`). */
    const val EARTHWORK_DIVISOR: Long = 3_276_800L

    /** Earthwork numerator for height difference [delta] (`TrackSectionRules.earthwork(_:)`). */
    fun earthwork(delta: Long): Long {
        val absDelta = if (delta < 0L) Math.negateExact(delta) else delta
        val h = Math.subtractExact(absDelta, LEVEL)
        return if (h > 0L) {
            Math.multiplyExact(
                Math.multiplyExact(7L, h),
                Math.addExact(1_280L, Math.multiplyExact(3L, h)),
            )
        } else {
            0L
        }
    }
}

/** One pricing length of an edge, measured at its middle (`TrackPricedLength`). */
internal data class TrackPricedLength(
    val start: Long,
    val end: Long,
    /** Rail height less ground height at the middle. */
    val delta: Long,
    /** Whether the middle lies over water. */
    val isWater: Boolean,
) {
    /** Whether [kind] may carry this length when joining a neighbour (`TrackPricedLength.allows(_:)`). */
    fun allows(kind: TrackSectionKind): Boolean = when (kind) {
        TrackSectionKind.SURFACE, TrackSectionKind.EMBANKMENT, TrackSectionKind.CUTTING ->
            !isWater && delta >= -TrackSectionRules.JOINED_CUTTING && delta <= TrackSectionRules.JOINED_FILL
        TrackSectionKind.VIADUCT ->
            !isWater && delta >= 0L && delta <= TrackSectionRules.HIGHEST_DECK
        TrackSectionKind.BRIDGE ->
            delta >= 0L && delta <= TrackSectionRules.HIGHEST_DECK &&
                (!isWater || delta >= TrackSectionRules.WATER_CLEARANCE)
        TrackSectionKind.TUNNEL ->
            delta <= 0L && (!isWater || delta <= -TrackSectionRules.UNDER_WATER)
    }

    /** On-ground kind determined by [delta] (`TrackPricedLength.groundKind`). */
    val groundKind: TrackSectionKind
        get() = when {
            delta > TrackSectionRules.LEVEL -> TrackSectionKind.EMBANKMENT
            delta < -TrackSectionRules.LEVEL -> TrackSectionKind.CUTTING
            else -> TrackSectionKind.SURFACE
        }
}

/** Result of surveying an edge over the ground (`GameWorld.survey(_:)`). */
internal data class TrackSectionSurvey(
    val lengths: List<TrackPricedLength>,
    val start: Long,
    val end: Long,
)

/** Result of [TrackSectionsEngine.price] or [TrackSectionsEngine.share]. */
internal data class TrackSectionPrice(
    val value: Long,
    val overflow: Boolean,
)

/** Breakdown of an edge's price into five parts (`TrackCostParts`, decision 124 / 951). */
internal data class TrackCostParts(
    val track: Money,
    val earthwork: Money,
    val viaductsAndBridges: Money,
    val tunnels: Money,
    val guideway: Money = Money.ZERO,
) {
    val total: Money get() = track + earthwork + viaductsAndBridges + tunnels + guideway

    operator fun plus(other: TrackCostParts): TrackCostParts = TrackCostParts(
        track = track + other.track,
        earthwork = earthwork + other.earthwork,
        viaductsAndBridges = viaductsAndBridges + other.viaductsAndBridges,
        tunnels = tunnels + other.tunnels,
        guideway = guideway + other.guideway,
    )

    companion object {
        val ZERO = TrackCostParts(Money.ZERO, Money.ZERO, Money.ZERO, Money.ZERO)
    }
}

/** One point of an edge's long section (`TrackGroundSample`, decision 124 H3). */
internal data class TrackGroundSample(
    val distance: Long,
    val rail: Long,
    val ground: Long,
    val kind: TrackSectionKind,
    val isWater: Boolean,
) {
    /** Rail height above ground (`TrackGroundSample.height`). */
    val height: Long get() = Math.subtractExact(rail, ground)
}

/** An edge's long section and part-by-part cost (`TrackLongSection`, decision 124 H3). */
internal data class TrackLongSection(
    val length: Long,
    val samples: List<TrackGroundSample>,
    val spans: List<TrackSectionSpan>,
    val cost: TrackCostParts,
)

/** An edge snapshot read by [TrackSectionsEngine] (`TrackEdge`). */
internal data class TrackSectionsEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
    val length: Long,
    val structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
    val sections: List<TrackEdgeSection> = emptyList(),
    val system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    val geometry: TrackGeometry? = null,
) {
    /** Stretches carried alike, from `from` (`TrackEdge.sectionSpans`). */
    val sectionSpans: List<TrackSectionSpan>
        get() = TrackSectionsEngine.sectionSpans(length = length, structure = structure, sections = sections)

    /** What carries the edge where it meets [node] (`TrackEdge.kind(at:)`). */
    fun kindAt(node: TrackNodeID): TrackSectionKind {
        val spans = sectionSpans
        return if (node == from) spans[0].kind else spans[spans.size - 1].kind
    }

    /** Stretches of [edgeGeometry] not in a tunnel (`TrackEdge.openStretches(of:)`). */
    fun openStretches(edgeGeometry: TrackGeometry): List<List<CatalogPlanPoint>> {
        if (sections.isEmpty()) {
            return if (structure == TrackProfileStructure.TUNNEL) {
                emptyList()
            } else {
                listOf(edgeGeometry.points.map { it.plan })
            }
        }
        val stretches = mutableListOf<List<CatalogPlanPoint>>()
        for (span in sectionSpans) {
            if (span.kind == TrackSectionKind.TUNNEL) continue
            val pts = edgeGeometry.points(span.start, span.end).map { it.plan }
            if (pts.isNotEmpty()) stretches.add(pts)
        }
        return stretches
    }
}

/** World snapshot read by [TrackSectionsEngine] (`GameWorld`). */
internal data class TrackSectionsWorld(
    val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
    val groundIsMapped: Boolean = false,
    /** Ground height at [point], or `null` when ground has not been read there (`groundHeight(at:)`). */
    val groundHeightAt: (CatalogPlanPoint) -> Long? = { 0L },
    /** Whether terrain cell `(row, column)` is water (`terrain.isWater(row:column:)`). */
    val isWaterCell: (row: Long, column: Long) -> Boolean = { _, _ -> false },
    /** Unmodified base track price (`economy.costs.track.amount`, used in `sections`). */
    val baseTrackPrice: Long = GameEconConstructionCosts.STANDARD.track.amount,
    /** Modifier-adjusted track price (`chargedCosts.track.amount`, used in `edgeCost` & `costParts`). */
    val chargedTrackPrice: Long = baseTrackPrice,
    /** Available balance reported in `InsufficientFunds` on overflow (`economy.balance`). */
    val balance: Money = Money.ZERO,
    val edges: List<TrackSectionsEdge> = emptyList(),
) {
    fun edge(id: TrackEdgeID): TrackSectionsEdge? = edges.firstOrNull { it.id == id }
}

/** Track section classification, survey, pricing and long-section rules (`TrackSections.swift`). */
internal object TrackSectionsEngine {
    /** Cost permille per [RollingStockTrackSystem], matching `TrackSystem.costPermille` (decision 951). */
    fun systemCostPermille(system: RollingStockTrackSystem): Long = when (system) {
        RollingStockTrackSystem.CONVENTIONAL -> 1_000L
        RollingStockTrackSystem.STRADDLE -> 1_200L
        RollingStockTrackSystem.MAGLEV -> 1_600L
        RollingStockTrackSystem.SUSPENDED -> 1_300L
    }

    /** Mirrors `TrackSystem.price(of:on:)`. */
    fun trackSystemPrice(ordinary: Long, system: RollingStockTrackSystem): TrackSectionPrice {
        if (system == RollingStockTrackSystem.CONVENTIONAL) {
            return TrackSectionPrice(value = ordinary, overflow = false)
        }
        return share(track = ordinary, numerator = systemCostPermille(system), divisor = 1_000L)
    }

    /** Stretches carried alike for an edge of [length], [structure] and [sections] (`TrackEdge.sectionSpans`). */
    fun sectionSpans(
        length: Long,
        structure: TrackProfileStructure,
        sections: List<TrackEdgeSection>,
    ): List<TrackSectionSpan> {
        if (sections.isEmpty()) {
            return listOf(TrackSectionSpan(kind = TrackSectionKind.of(structure), start = 0L, end = length))
        }
        val spans = ArrayList<TrackSectionSpan>(sections.size)
        var lengths = 0L
        for (section in sections) {
            val start = Math.multiplyExact(lengths, GameEconConstructionCosts.TRACK_PRICING_LENGTH)
            lengths = Math.addExact(lengths, section.lengths.toLong())
            val end = minOf(length, Math.multiplyExact(lengths, GameEconConstructionCosts.TRACK_PRICING_LENGTH))
            spans.add(TrackSectionSpan(kind = section.kind, start = start, end = end))
        }
        return spans
    }

    /** Surveys [geometry]'s pricing lengths and end deltas (`GameWorld.survey(_:)`). */
    fun survey(world: TrackSectionsWorld, geometry: TrackGeometry): GameErrorOutcome<TrackSectionSurvey> {
        val priced = GameEconConstructionCosts.TRACK_PRICING_LENGTH
        val count = maxOf(1L, Math.addExact(geometry.length, priced - 1L) / priced)
        val mapped = world.groundIsMapped
        fun deltaAt(distance: Long): Pair<Long, CatalogPlanPoint>? {
            val point = geometry.location(distance).position
            val ground = world.groundHeightAt(point.plan) ?: return null
            return Math.subtractExact(point.z, ground) to point.plan
        }
        val lengths = ArrayList<TrackPricedLength>(count.toInt())
        var index = 0L
        while (index < count) {
            val start = Math.multiplyExact(index, priced)
            val end = minOf(geometry.length, Math.multiplyExact(index + 1L, priced))
            val middleDelta = deltaAt((start + end) / 2L)
                ?: return GameErrorOutcome.Refused(GameError.GroundNotLoaded)
            val (delta, point) = middleDelta
            val isWater = mapped && world.isWaterCell(LandEngine.cellIndex(point.y), LandEngine.cellIndex(point.x))
            lengths.add(TrackPricedLength(start = start, end = end, delta = delta, isWater = isWater))
            index += 1L
        }
        val startDelta = deltaAt(0L)?.first ?: return GameErrorOutcome.Refused(GameError.GroundNotLoaded)
        val endDelta = deltaAt(geometry.length)?.first ?: return GameErrorOutcome.Refused(GameError.GroundNotLoaded)
        return GameErrorOutcome.Done(TrackSectionSurvey(lengths = lengths, start = startDelta, end = endDelta))
    }

    /**
     * Sections of [geometry] carried by [structure], or refusal in Swift's
     * exact order (`GameWorld.sections(of:structure:)`).
     */
    fun sections(
        world: TrackSectionsWorld,
        geometry: TrackGeometry,
        structure: TrackProfileStructure,
    ): GameErrorOutcome<List<TrackEdgeSection>> {
        val surveyed = when (val result = survey(world, geometry)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        if (structure != TrackProfileStructure.AUTOMATIC) {
            val ends = listOf(surveyed.start, surveyed.end) + surveyed.lengths.map { it.delta }
            if (!ends.all { structure.allows(it) }) {
                return GameErrorOutcome.Refused(GameError.InvalidTrackStructure)
            }
            if ((structure == TrackProfileStructure.ELEVATED || structure == TrackProfileStructure.BRIDGE) &&
                ends.any { it > TrackSectionRules.HIGHEST_DECK }
            ) {
                return GameErrorOutcome.Refused(GameError.StructureTooHigh)
            }
            val kind = TrackSectionKind.of(structure)
            if (!surveyed.lengths.all { !it.isWater || it.allows(kind) }) {
                return GameErrorOutcome.Refused(GameError.TrackOverWater)
            }
            return GameErrorOutcome.Done(emptyList())
        }
        return automaticSections(surveyed.lengths, price = world.baseTrackPrice)
    }

    /**
     * Kept sections for a cut part [part] of automatic [edge] starting at
     * [fromOffset] (`GameWorld.keptSections(of:part:from:)`, decision 282).
     */
    fun keptSections(
        world: TrackSectionsWorld,
        edge: TrackSectionsEdge,
        part: TrackGeometry,
        fromOffset: Long,
    ): GameErrorOutcome<List<TrackEdgeSection>> {
        val surveyed = when (val result = survey(world, part)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        val spans = edge.sectionSpans
        val result = mutableListOf<TrackEdgeSection>()
        for (length in surveyed.lengths) {
            val start = minOf(Math.addExact(fromOffset, length.start), edge.length - 1L)
            val end = maxOf(start + 1L, minOf(Math.addExact(fromOffset, length.end), edge.length))
            val middle = (start + end) / 2L
            val under = spans.filter { it.start < end && start < it.end }
            val candidates = buildList {
                if (under.any { it.kind == TrackSectionKind.TUNNEL }) add(TrackSectionKind.TUNNEL)
                for (span in under) {
                    if (span.start <= middle && middle < span.end) add(span.kind)
                }
                for (span in under) add(span.kind)
            }
            val dry = TrackPricedLength(start = length.start, end = length.end, delta = length.delta, isWater = false)
            val kept = candidates.firstOrNull { dry.allows(it) }
                ?: return GameErrorOutcome.Refused(GameError.InvalidTrackStructure)
            val kind = if (kept.isOnGround) length.groundKind else kept
            val last = result.lastOrNull()
            if (last != null && last.kind == kind) {
                result[result.size - 1] = TrackEdgeSection(kind = kind, lengths = last.lengths + 1)
            } else {
                result.add(TrackEdgeSection(kind = kind, lengths = 1))
            }
        }
        return GameErrorOutcome.Done(result)
    }

    /** Automatic section selection and short-run merging (`GameWorld.automaticSections(_:price:)`). */
    fun automaticSections(
        lengths: List<TrackPricedLength>,
        price: Long,
    ): GameErrorOutcome<List<TrackEdgeSection>> {
        require(lengths.isNotEmpty()) { "automaticSections requires at least one pricing length" }
        val kinds = ArrayList<TrackSectionKind>(lengths.size)
        for (length in lengths) {
            val delta = length.delta
            if (length.isWater) {
                if (delta >= TrackSectionRules.WATER_CLEARANCE && delta <= TrackSectionRules.HIGHEST_DECK) {
                    kinds.add(TrackSectionKind.BRIDGE)
                } else if (delta <= -TrackSectionRules.UNDER_WATER) {
                    kinds.add(TrackSectionKind.TUNNEL)
                } else {
                    return GameErrorOutcome.Refused(
                        if (delta > TrackSectionRules.HIGHEST_DECK) {
                            GameError.StructureTooHigh
                        } else {
                            GameError.TrackOverWater
                        },
                    )
                }
            } else if (delta > TrackSectionRules.HIGHEST_FILL) {
                if (delta > TrackSectionRules.HIGHEST_DECK) {
                    return GameErrorOutcome.Refused(GameError.StructureTooHigh)
                }
                kinds.add(TrackSectionKind.VIADUCT)
            } else if (delta < -TrackSectionRules.DEEPEST_CUTTING) {
                kinds.add(TrackSectionKind.TUNNEL)
            } else {
                kinds.add(length.groundKind)
            }
        }

        fun family(kind: TrackSectionKind): TrackSectionKind =
            if (kind.isOnGround) TrackSectionKind.SURFACE else kind

        fun runs(): List<IntRange> {
            val result = mutableListOf<IntRange>()
            var start = 0
            for (index in 1..kinds.size) {
                if (index == kinds.size || family(kinds[index]) != family(kinds[start])) {
                    result.add(start until index)
                    start = index
                }
            }
            return result
        }

        fun cost(range: IntRange, asKind: TrackSectionKind): Long {
            val pieces = range.map { index ->
                lengths[index] to (if (asKind.isOnGround) lengths[index].groundKind else asKind)
            }
            return price(pieces = pieces, track = price, extras = true).value
        }

        val stuck = HashSet<Int>()
        while (true) {
            val all = runs()
            val candidateIndex = all.indexOfFirst { run ->
                (run.last - run.first + 1) < TrackSectionRules.SHORTEST_RUN && run.first !in stuck
            }
            if (candidateIndex < 0 || all.size <= 1) break
            val run = all[candidateIndex]
            val choices = mutableListOf<TrackSectionKind>()
            if (candidateIndex > 0) choices.add(family(kinds[all[candidateIndex - 1].first]))
            if (candidateIndex < all.size - 1) choices.add(family(kinds[all[candidateIndex + 1].first]))
            val legal = choices.filter { kind -> run.all { idx -> lengths[idx].allows(kind) } }
            val dearest = legal.maxOfOrNull { cost(run, it) }
            if (dearest == null) {
                stuck.add(run.first)
                continue
            }
            val chosen = legal.firstOrNull { cost(run, it) == dearest } ?: continue
            for (idx in run) {
                kinds[idx] = if (chosen.isOnGround) lengths[idx].groundKind else chosen
            }
            stuck.clear()
        }

        val sections = mutableListOf<TrackEdgeSection>()
        for (kind in kinds) {
            val last = sections.lastOrNull()
            if (last != null && last.kind == kind) {
                sections[sections.size - 1] = TrackEdgeSection(kind = kind, lengths = last.lengths + 1)
            } else {
                sections.add(TrackEdgeSection(kind = kind, lengths = 1))
            }
        }
        return GameErrorOutcome.Done(sections)
    }

    /**
     * Exact price of [pieces] at [track] per pricing length, with optional
     * earthwork and tall-pier extras (`GameWorld.price(of:track:extras:)`).
     */
    fun price(
        pieces: List<Pair<TrackPricedLength, TrackSectionKind>>,
        track: Long,
        extras: Boolean,
    ): TrackSectionPrice {
        var base = 0L
        var earth = 0L
        var piers = 0L
        var overflow = false
        for ((length, kind) in pieces) {
            val (nextBase, baseOverflow) = addReportingOverflow(base, kind.structure.costFactor)
            overflow = overflow || baseOverflow
            base = nextBase
            if (!extras) continue
            if (kind.isOnGround) {
                val (nextEarth, earthOverflow) = addReportingOverflow(earth, TrackSectionRules.earthwork(length.delta))
                overflow = overflow || earthOverflow
                earth = nextEarth
            } else if ((kind == TrackSectionKind.VIADUCT || kind == TrackSectionKind.BRIDGE) &&
                length.delta > TrackSectionRules.TALL_PIER
            ) {
                val (nextPiers, pierOverflow) = addReportingOverflow(
                    piers,
                    Math.subtractExact(length.delta, TrackSectionRules.TALL_PIER),
                )
                overflow = overflow || pierOverflow
                piers = nextPiers
            }
        }
        var total = 0L
        val (main, mainOverflow) = multiplyReportingOverflow(track, base)
        overflow = overflow || mainOverflow
        val (sumMain, sumMainOverflow) = addReportingOverflow(total, main)
        overflow = overflow || sumMainOverflow
        total = sumMain

        val earthShare = share(track, earth, TrackSectionRules.EARTHWORK_DIVISOR)
        overflow = overflow || earthShare.overflow
        val (sumEarth, sumEarthOverflow) = addReportingOverflow(total, earthShare.value)
        overflow = overflow || sumEarthOverflow
        total = sumEarth

        val pierShare = share(track, piers, TrackSectionRules.PIER_STEP)
        overflow = overflow || pierShare.overflow
        val (sumPiers, sumPiersOverflow) = addReportingOverflow(total, pierShare.value)
        overflow = overflow || sumPiersOverflow
        total = sumPiers

        return TrackSectionPrice(value = total, overflow = overflow)
    }

    /**
     * `track * numerator / divisor` rounded half up without multiplying the
     * whole numerator, matching `GameWorld.share(of:_:_:)`.
     */
    fun share(track: Long, numerator: Long, divisor: Long): TrackSectionPrice {
        val whole = numerator / divisor
        val rest = numerator % divisor
        val (a, overflowA) = multiplyReportingOverflow(track, whole)
        val (b, overflowB) = multiplyReportingOverflow(track, rest)
        val roundedRest = Math.addExact(b, divisor / 2L) / divisor
        return TrackSectionPrice(value = a + roundedRest, overflow = overflowA || overflowB)
    }

    /** Each pricing length paired with the kind carrying it (`GameWorld.pricedPieces`). */
    fun pricedPieces(
        world: TrackSectionsWorld,
        geometry: TrackGeometry,
        structure: TrackProfileStructure,
        sections: List<TrackEdgeSection>,
    ): GameErrorOutcome<List<Pair<TrackPricedLength, TrackSectionKind>>> {
        val surveyed = when (val result = survey(world, geometry)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        val spans = sectionSpans(length = geometry.length, structure = structure, sections = sections)
        val fallback = TrackSectionKind.of(structure)
        val pairs = surveyed.lengths.map { length ->
            val kind = spans.firstOrNull { it.start <= length.start && length.start < it.end }?.kind ?: fallback
            length to kind
        }
        return GameErrorOutcome.Done(pairs)
    }

    /** Cost of an edge of [geometry], [structure], [sections] and [system] (`GameWorld.edgeCost`). */
    fun edgeCost(
        world: TrackSectionsWorld,
        geometry: TrackGeometry,
        structure: TrackProfileStructure,
        sections: List<TrackEdgeSection>,
        system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    ): GameErrorOutcome<Money> {
        val pieces = when (val result = pricedPieces(world, geometry, structure, sections)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        val extras = structure == TrackProfileStructure.AUTOMATIC || world.groundIsMapped
        val ordinary = price(pieces = pieces, track = world.chargedTrackPrice, extras = extras)
        if (ordinary.overflow || ordinary.value < 0L) {
            return GameErrorOutcome.Refused(GameError.InsufficientFunds(Money(Long.MAX_VALUE), world.balance))
        }
        val systemPrice = trackSystemPrice(ordinary.value, system)
        if (systemPrice.overflow || systemPrice.value < 0L) {
            return GameErrorOutcome.Refused(GameError.InsufficientFunds(Money(Long.MAX_VALUE), world.balance))
        }
        return GameErrorOutcome.Done(Money(systemPrice.value))
    }

    /** Load-time structure validation (`GameWorld.structureProblem(of:geometry:)`). */
    fun structureProblem(
        world: TrackSectionsWorld,
        edge: TrackSectionsEdge,
        geometry: TrackGeometry,
    ): String? {
        if (!world.groundIsMapped && edge.structure != TrackProfileStructure.AUTOMATIC) {
            if (!edge.structure.allows(geometry.startHeight) || !edge.structure.allows(geometry.endHeight)) {
                return "Track edge ${edge.id.number}'s structure cannot carry it at its heights."
            }
            return null
        }
        val surveyed = when (val result = survey(world, geometry)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused ->
                return "Track edge ${edge.id.number} runs where the world has not read the ground."
        }
        val dry = surveyed.lengths.map { TrackPricedLength(it.start, it.end, it.delta, isWater = false) }
        if (edge.structure == TrackProfileStructure.AUTOMATIC) {
            val spans = edge.sectionSpans
            val ok = dry.all { length ->
                spans.firstOrNull { it.start <= length.start && length.start < it.end }
                    ?.let { length.allows(it.kind) }
                    ?: false
            }
            if (!ok) {
                return "Track edge ${edge.id.number}'s sections do not suit the ground under it."
            }
            return null
        }
        val heights = listOf(surveyed.start, surveyed.end) + dry.map { it.delta }
        val deckOk = edge.structure == TrackProfileStructure.SURFACE ||
            edge.structure == TrackProfileStructure.TUNNEL ||
            heights.all { it <= TrackSectionRules.HIGHEST_DECK }
        if (!heights.all { edge.structure.allows(it) } || !deckOk) {
            return "Track edge ${edge.id.number}'s structure cannot carry it at its heights above the ground."
        }
        return null
    }

    /** Build-preview edge price (`GameWorld.trackEdgePrice`, decision 132). */
    fun trackEdgePrice(
        world: TrackSectionsWorld,
        from: WorldCoordinate,
        to: WorldCoordinate,
        curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
        profile: TrackProfile = TrackProfile.UNIFORM,
        structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
        mountain: Boolean = false,
        system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    ): GameErrorOutcome<Money> {
        val controlPoints = when (curve) {
            TrackClearanceCurve.Straight -> emptyList()
            is TrackClearanceCurve.Cubic -> listOf(curve.control1, curve.control2)
        }
        if (from == to || !controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) }) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val geometry = TrackGeometry.of(from, to, curve, profile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        if (!geometry.steepestGrade.isNoSteeper(TrackProfile.maximumGrade(mountain))) {
            return GameErrorOutcome.Refused(GameError.TrackTooSteep)
        }
        val edgeSections = when (val result = sections(world, geometry, structure)) {
            is GameErrorOutcome.Done -> result.value
            is GameErrorOutcome.Refused -> return result
        }
        return edgeCost(world, geometry, structure, edgeSections, system)
    }

    /** Long section and part-by-part cost of edge [edgeId] (`GameWorld.longSection(of:)`). */
    fun longSection(world: TrackSectionsWorld, edgeId: TrackEdgeID): TrackLongSection? {
        val edge = world.edge(edgeId) ?: return null
        val geometry = edge.geometry ?: return null
        val pieces = (pricedPieces(world, geometry, edge.structure, edge.sections) as? GameErrorOutcome.Done)?.value
            ?: return null
        val cost = costParts(
            pieces = pieces,
            trackPrice = world.chargedTrackPrice,
            extras = edge.structure == TrackProfileStructure.AUTOMATIC || world.groundIsMapped,
            system = edge.system,
        ) ?: return null
        val spans = edge.sectionSpans
        fun sample(distance: Long, kind: TrackSectionKind): TrackGroundSample? {
            val point = geometry.location(distance).position
            val ground = world.groundHeightAt(point.plan) ?: return null
            val isWater = world.groundIsMapped &&
                world.isWaterCell(LandEngine.cellIndex(point.y), LandEngine.cellIndex(point.x))
            return TrackGroundSample(
                distance = distance,
                rail = point.z,
                ground = ground,
                kind = kind,
                isWater = isWater,
            )
        }
        val samples = ArrayList<TrackGroundSample>(pieces.size + 2)
        val first = sample(0L, spans[0].kind) ?: return null
        samples.add(first)
        for ((length, kind) in pieces) {
            val middle = (length.start + length.end) / 2L
            val rail = geometry.height(middle)
            samples.add(
                TrackGroundSample(
                    distance = middle,
                    rail = rail,
                    ground = Math.subtractExact(rail, length.delta),
                    kind = kind,
                    isWater = length.isWater,
                ),
            )
        }
        val last = sample(geometry.length, spans[spans.size - 1].kind) ?: return null
        samples.add(last)
        return TrackLongSection(length = geometry.length, samples = samples, spans = spans, cost = cost)
    }

    /** Part-by-part cost breakdown (`GameWorld.costParts(of:extras:system:)`). */
    fun costParts(
        pieces: List<Pair<TrackPricedLength, TrackSectionKind>>,
        trackPrice: Long,
        extras: Boolean,
        system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    ): TrackCostParts? {
        var lengths = 0L
        var structures = 0L
        var tunnels = 0L
        var earth = 0L
        var piers = 0L
        var overflow = false
        for ((length, kind) in pieces) {
            val (nextLengths, lOv) = addReportingOverflow(lengths, 1L)
            overflow = overflow || lOv
            lengths = nextLengths
            val past = kind.structure.costFactor - 1L
            if (kind == TrackSectionKind.TUNNEL) {
                val (nextTunnels, tOv) = addReportingOverflow(tunnels, past)
                overflow = overflow || tOv
                tunnels = nextTunnels
            } else {
                val (nextStructures, sOv) = addReportingOverflow(structures, past)
                overflow = overflow || sOv
                structures = nextStructures
            }
            if (!extras) continue
            if (kind.isOnGround) {
                val (nextEarth, eOv) = addReportingOverflow(earth, TrackSectionRules.earthwork(length.delta))
                overflow = overflow || eOv
                earth = nextEarth
            } else if ((kind == TrackSectionKind.VIADUCT || kind == TrackSectionKind.BRIDGE) &&
                length.delta > TrackSectionRules.TALL_PIER
            ) {
                val (nextPiers, pOv) = addReportingOverflow(
                    piers,
                    Math.subtractExact(length.delta, TrackSectionRules.TALL_PIER),
                )
                overflow = overflow || pOv
                piers = nextPiers
            }
        }
        fun times(count: Long): Long {
            val (value, carry) = multiplyReportingOverflow(trackPrice, count)
            overflow = overflow || carry
            return value
        }
        fun shareOf(numerator: Long, divisor: Long): Long {
            val result = share(trackPrice, numerator, divisor)
            overflow = overflow || result.overflow
            return result.value
        }
        val (bridges, bridgesOv) = addReportingOverflow(times(structures), shareOf(piers, TrackSectionRules.PIER_STEP))
        overflow = overflow || bridgesOv
        val ordinary = TrackCostParts(
            track = Money(times(lengths)),
            earthwork = Money(shareOf(earth, TrackSectionRules.EARTHWORK_DIVISOR)),
            viaductsAndBridges = Money(bridges),
            tunnels = Money(times(tunnels)),
        )
        var total = 0L
        for (part in listOf(ordinary.track, ordinary.earthwork, ordinary.viaductsAndBridges, ordinary.tunnels)) {
            val (nextTotal, tOv) = addReportingOverflow(total, part.amount)
            overflow = overflow || tOv
            total = nextTotal
        }
        if (overflow) return null
        val systemPrice = trackSystemPrice(total, system)
        if (systemPrice.overflow) return null
        return TrackCostParts(
            track = ordinary.track,
            earthwork = ordinary.earthwork,
            viaductsAndBridges = ordinary.viaductsAndBridges,
            tunnels = ordinary.tunnels,
            guideway = Money(Math.subtractExact(systemPrice.value, total)),
        )
    }

    private fun addReportingOverflow(a: Long, b: Long): Pair<Long, Boolean> {
        val sum = a + b
        val overflow = ((a xor sum) and (b xor sum)) < 0L
        return sum to overflow
    }

    private fun multiplyReportingOverflow(a: Long, b: Long): Pair<Long, Boolean> {
        val product = a * b
        val high = Math.multiplyHigh(a, b)
        val overflow = high != (product shr 63)
        return product to overflow
    }
}
