package io.github.a91453.railwaygame

/*
 * Decision 2197 (Android 1:1 port of all world commands and operational rules
 * in `Sources/GameCore/World/GameWorld.swift`): track node/edge/platform
 * building, splitting, removal, Decision 691 station-throat loop extension,
 * station management, train purchase/placement/cars/type/sale/movement/path,
 * traffic control, timetables & services, service-line CRUD/patterns/runs/
 * reversal/duplication, and Stage V3 actual traffic visit recording.
 *
 * All new declarations live inside [GameWorldOperationsEngine] to guarantee
 * zero top-level symbol collisions. Pure 64-bit integer arithmetic only (zero
 * Float/Double, zero java.time or BreakIterator). GameCore stays the sole
 * authority for a running game; change iOS first (tests lock the Swift source
 * SHA-256).
 */

internal object GameWorldOperationsEngine {
    // region Internal value types (Decision 691 StationThroat & LoopExtension)

    /** Result of cutting a track curve (`GameWorld.split(_:from:to:near:)`). */
    data class CurveSplit(
        val first: TrackClearanceCurve,
        val second: TrackClearanceCurve,
        val point: CatalogPlanPoint,
        val chainage: Long,
    )

    /** Station tracks between two turnouts (`GameWorld.StationThroat`, decision 691). */
    data class StationThroat(
        val main: RailwayNetworkEngine.TrackEdge,
        val outerNear: RailwayNetworkEngine.TrackEdge,
        val outerFar: RailwayNetworkEngine.TrackEdge,
        val loops: List<Loop>,
    ) {
        data class Loop(
            val out: TrackEdgeID,
            val along: RailwayNetworkEngine.TrackEdge,
            val back: TrackEdgeID,
            val start: TrackNodeID,
            val end: TrackNodeID,
        )

        val tracks: List<TrackEdgeID> get() = listOf(main.id) + loops.map { it.along.id }
        val edges: List<TrackEdgeID> get() = listOf(outerNear.id, main.id, outerFar.id) + loops.flatMap { listOf(it.out, it.along.id, it.back) }
        val nodes: List<TrackNodeID> get() = listOf(main.from, main.to) + loops.flatMap { listOf(it.start, it.end) }

        fun runsWithMain(track: TrackEdgeID): Boolean =
            loops.firstOrNull { it.along.id == track }?.let { it.along.from == it.start } ?: true
    }

    /** Room available to lengthen a platform towards each end of its edge (`(before, after)`). */
    data class PlatformRoom(
        val before: Long,
        val after: Long,
    )

    private data class SplitCut(
        val edge: RailwayNetworkEngine.TrackEdge,
        val geometry: TrackGeometry,
        val start: RailwayNetworkEngine.TrackNode,
        val end: RailwayNetworkEngine.TrackNode,
        val cut: CurveSplit,
    )

    private data class ThroatEnd(
        val outer: RailwayNetworkEngine.TrackEdge,
        val connectors: List<TrackEdgeID>,
    )

    private data class GrowingPlatform(
        val platform: TrackPlatform,
        val forward: Boolean,
        val near: Long,
        val far: Long,
        val roomNear: Long,
        val roomFar: Long,
    ) {
        val before: Long get() = if (forward) near else far
        val after: Long get() = if (forward) far else near
    }

    private data class LoopShift(
        val throat: StationThroat,
        val growing: List<GrowingPlatform>,
        val near: Long,
        val far: Long,
    )

    private data class LoopExtensionPlan(
        val network: RailwayNetworkEngine.RailwayNetwork,
        val prices: MutableList<Pair<Long, Money>> = mutableListOf(),
        val cleared: MutableList<PlacedBldg> = mutableListOf(),
        val replaced: MutableList<Pair<TrackPlatform, TrackPlatform>> = mutableListOf(),
        val grown: MutableMap<TrackEdgeID, QuadTrackBindingEngine.Growth> = LinkedHashMap(),
    ) {
        val price: Money get() = Money(prices.fold(0L) { sum, (_, cost) -> Math.addExact(sum, cost.amount) })
    }

    // endregion

    // region Track network commands

    /** Builds a track network node (`GameWorld.buildTrackNode(at:)`). */
    fun buildTrackNode(
        world: GameWorldEngine.GameWorld,
        position: WorldCoordinate,
    ): GameErrorOutcome<TrackNodeID> {
        if (!WorldBoundsEngine.contains(world.bounds, position.plan)) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        if (!GameWorldEngine.ownsGround(world, position.plan)) {
            return GameErrorOutcome.Refused(GameError.MapTileNotOwned(MapExpansion.tile(position.plan)))
        }
        if (GameWorldEngine.groundHeight(world, position.plan) == null) {
            return GameErrorOutcome.Refused(GameError.GroundNotLoaded)
        }
        if (!GameWorldEngine.isInWorld(world, position) || world.network.hasNode(position)) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val (_, next) = when (val alloc = GameWorldEngine.allocateID(world.network.nextNodeNumber)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        return GameErrorOutcome.Done(world.network.addNode(position, next = next))
    }

    /** Builds a track network edge (`GameWorld.buildTrackEdge(from:to:curve:profile:structure:mountain:system:gauge:)`). */
    fun buildTrackEdge(
        world: GameWorldEngine.GameWorld,
        from: TrackNodeID,
        to: TrackNodeID,
        curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
        profile: TrackProfile = TrackProfile.UNIFORM,
        structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
        mountain: Boolean = false,
        system: TrackSystem? = null,
        gauge: TrackGauge? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
        shapes: GameWorldEngine.TrackShapes? = null,
    ): GameErrorOutcome<TrackEdgeID> {
        val id = when (
            val built = buildTrackEdgeInternal(
                world = world,
                from = from,
                to = to,
                curve = curve,
                profile = profile,
                structure = structure,
                mountain = mountain,
                wanted = system,
                wantedGauge = gauge,
                checksSpacing = true,
                ops = ops,
                shapes = shapes,
            )
        ) {
            is GameErrorOutcome.Done -> built.value
            is GameErrorOutcome.Refused -> return built
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(id)
    }

    /** Builds multiple track edges atomically with deferred spacing (`GameWorld.buildTrackEdges(_:)`). */
    fun buildTrackEdges(
        world: GameWorldEngine.GameWorld,
        plans: List<RailwayNetworkEngine.TrackEdgePlan>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
        shapes: GameWorldEngine.TrackShapes = GameWorldEngine.TrackShapes(),
    ): GameErrorOutcome<List<TrackEdgeID>> {
        val after = world.deepCopy()
        val built = ArrayList<TrackEdgeID>(plans.size)
        val network = world.network
        val joined = plans.asSequence()
            .flatMap { sequenceOf(it.from, it.to) }
            .mapNotNull { network.gauge(it) }
            .firstOrNull()
        after.network.beginDeferringFouling()
        for (plan in plans) {
            val edgeId = when (
                val res = buildTrackEdgeInternal(
                    world = after,
                    from = plan.from,
                    to = plan.to,
                    curve = plan.curve,
                    profile = plan.profile,
                    structure = plan.structure,
                    mountain = plan.mountain,
                    wanted = plan.system,
                    wantedGauge = plan.gauge ?: if (plan.mountain) null else joined,
                    checksSpacing = false,
                    ops = ops,
                    shapes = shapes,
                )
            ) {
                is GameErrorOutcome.Done -> res.value
                is GameErrorOutcome.Refused -> return res
            }
            built.add(edgeId)
        }
        after.network.endDeferringFouling()
        val spacing = GameWorldEngine.toSpacingNetwork(after.network)
        val memo = TrackSpacingMemo(spacing)
        for (id in built) {
            val other = spacing.firstTooClose(id.number, besides = emptySet(), memo = memo)
            if (other != null) return GameErrorOutcome.Refused(GameError.TrackTooClose(other))
        }
        world.assignFrom(after)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(built)
    }

    /** Defers fouling updates across a block (`GameWorld.deferringTrackFouling(_:)`). */
    fun <R> deferringTrackFouling(
        world: GameWorldEngine.GameWorld,
        body: (GameWorldEngine.GameWorld) -> GameErrorOutcome<R>,
    ): GameErrorOutcome<R> {
        world.network.beginDeferringFouling()
        return when (val result = body(world)) {
            is GameErrorOutcome.Done -> {
                world.network.endDeferringFouling(flushing = true)
                result
            }
            is GameErrorOutcome.Refused -> {
                world.network.endDeferringFouling(flushing = world.trackEditDepth == 0)
                result
            }
        }
    }

    private fun buildTrackEdgeInternal(
        world: GameWorldEngine.GameWorld,
        from: TrackNodeID,
        to: TrackNodeID,
        curve: TrackClearanceCurve,
        profile: TrackProfile,
        structure: TrackProfileStructure,
        mountain: Boolean,
        wanted: TrackSystem?,
        wantedGauge: TrackGauge?,
        checksSpacing: Boolean,
        ops: GameWorldEngine.ExternalOps,
        shapes: GameWorldEngine.TrackShapes? = null,
    ): GameErrorOutcome<TrackEdgeID> {
        val start = world.network.node(from) ?: return GameErrorOutcome.Refused(GameError.UnknownTrackNode(from.number))
        val end = world.network.node(to) ?: return GameErrorOutcome.Refused(GameError.UnknownTrackNode(to.number))
        if (from == to || !curve.controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) }) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val geometry = TrackGeometry.of(start.position, end.position, curve, profile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        GameWorldEngine.firstTileNotOwned(world, geometry.points.map { it.plan })?.let {
            return GameErrorOutcome.Refused(GameError.MapTileNotOwned(it))
        }
        if (!geometry.steepestGrade.isNoSteeper(TrackProfile.maximumGrade(mountain))) {
            return GameErrorOutcome.Refused(GameError.TrackTooSteep)
        }
        val sectionsWorld = GameWorldEngine.toTrackSectionsWorld(world, shapes)
        val sections = when (val res = TrackSectionsEngine.sections(sectionsWorld, geometry, structure)) {
            is GameErrorOutcome.Done -> res.value
            is GameErrorOutcome.Refused -> return res
        }
        val joined = listOf(from, to).mapNotNull { world.network.system(it) }
        val system = wanted ?: joined.firstOrNull()?.system ?: TrackSystem.CONVENTIONAL
        joined.firstOrNull { it.system != system }?.let {
            return GameErrorOutcome.Refused(GameError.TrackSystemMismatch(it.edge.number))
        }
        if (mountain && system.isGuideway) {
            return GameErrorOutcome.Refused(GameError.TrackSystemMismatch(0L))
        }
        val gauge = wantedGauge ?: joinedGauge(world, from = from, to = to, mountain = mountain)

        val clearanceGeom = GameWorldEngine.clearanceGeometry(start.position, end.position, curve, profile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        val clearanceStructure = GameWorldEngine.toClearanceStructure(structure)
        val clearanceSections = sections.map { TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong()) }
        val clearanceNet = GameWorldEngine.toClearanceNetwork(world.network, shapes)
        TrackClearanceEngine.firstConflict(
            network = clearanceNet,
            from = from.number,
            to = to.number,
            curve = curve,
            geometry = clearanceGeom,
            structure = clearanceStructure,
            sections = clearanceSections,
        )?.let { return GameErrorOutcome.Refused(GameError.TrackConflict(it)) }

        if (checksSpacing) {
            val spacingNet = TrackSpacingNetwork(clearanceNet, world.network.spacingExemptions)
            spacingNet.firstTooClose(
                from = from.number,
                to = to.number,
                curve = curve,
                geometry = clearanceGeom,
                structure = clearanceStructure,
                sections = clearanceSections,
            )?.let { return GameErrorOutcome.Refused(GameError.TrackTooClose(it)) }
        }
        val (_, next) = when (val alloc = GameWorldEngine.allocateID(world.network.nextEdgeNumber)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        if (world.isTrafficControlEnabled) {
            firstTrainHolding(world, within = listOf(from, to), ops = ops)?.let {
                return GameErrorOutcome.Refused(GameError.TrackReserved(it.rawValue))
            }
        }
        val price = when (
            val cost = TrackSectionsEngine.edgeCost(
                world = sectionsWorld,
                geometry = geometry,
                structure = structure,
                sections = sections,
                system = GameWorldEngine.toRollingStockTrackSystem(system),
            )
        ) {
            is GameErrorOutcome.Done -> cost.value
            is GameErrorOutcome.Refused -> return cost
        }
        val edge = RailwayNetworkEngine.TrackEdge(
            id = TrackEdgeID.edge(0L),
            from = from,
            to = to,
            curve = curve,
            length = geometry.length,
            profile = profile,
            structure = structure,
            sections = sections,
        )
        val open = GameWorldEngine.openStretchesOf(edge, geometry)
        val cleared = world.placedBuildings.filter { building ->
            open.any { PlacedBuildingEngine.comesNear(it, building) }
        }
        checkFunds(world, price, clearing = cleared)?.let { return GameErrorOutcome.Refused(it) }
        when (val spent = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> world.economy = spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        val id = world.network.addEdge(
            from = from,
            to = to,
            curve = curve,
            profile = profile,
            structure = structure,
            sections = sections,
            mountain = mountain,
            system = system,
            gauge = gauge,
            geometry = geometry,
            next = next,
        )
        dropSpacedExemptions(world.network)
        GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.TRACK, owner = id.number, cost = price)
        GameWorldEngine.recordMisbuildPayment(world, MisbuildRefundLedger.Kind.TRACK, owner = id.number, paid = price)
        ops.clearPlacedBuildings(world, cleared)
        return GameErrorOutcome.Done(id)
    }

    /** Sets track systems directly (`GameWorld.setTrackSystems(_:)`). */
    fun setTrackSystems(world: GameWorldEngine.GameWorld, systems: Map<TrackEdgeID, TrackSystem>) {
        world.network.setSystems(systems)
    }

    /** Sets track gauges directly (`GameWorld.setTrackGauges(_:)`). */
    fun setTrackGauges(world: GameWorldEngine.GameWorld, gauges: Map<TrackEdgeID, TrackGauge>) {
        world.network.setGauges(gauges)
    }

    /** Lower-numbered train whose held track would foul if [id] is removed (`GameWorld.firstTrainFouled(removing:)`). */
    private fun firstTrainFouled(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        ops: GameWorldEngine.ExternalOps,
    ): TrainID? {
        val after = world.network.copy()
        after.removeEdge(id)
        if (after.foulingSpans.isEmpty()) return null
        val placed = world.trains.filter { it.position != null }.map { train ->
            train.id to RouteNeedsEngine.held(world.network, train)
        }
        for (j in placed.indices) {
            for (i in 0 until j) {
                if (RouteResourcesEngine.fouls(after, placed[i].second, placed[j].second) &&
                    !RouteResourcesEngine.fouls(world.network, placed[i].second, placed[j].second)
                ) {
                    return placed[i].first
                }
            }
        }
        return null
    }

    /** Removes edge [id] of the track network (`GameWorld.removeTrackEdge(_:)`). */
    fun removeTrackEdge(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (world.network.edge(id) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownTrackEdge(id.number))
        }
        val inUse = world.trains.any { train ->
            train.position?.traversal?.edge == id || id in train.trailEdges
        }
        if (inUse) return GameErrorOutcome.Refused(GameError.TrackEdgeInUse(id.number))
        if (world.network.platformsOn(id).isNotEmpty()) {
            return GameErrorOutcome.Refused(GameError.TrackEdgeHasPlatform(id.number))
        }
        world.trains.firstOrNull { it.execution != null && id in it.movement.remainingEdges }?.let {
            return GameErrorOutcome.Refused(GameError.TrackReserved(it.id.rawValue))
        }
        if (world.isTrafficControlEnabled) {
            world.trains.firstOrNull { train -> train.reservation.any { RouteResourcesEngine.isSpanOf(it, id) } }?.let {
                return GameErrorOutcome.Refused(GameError.TrackReserved(it.id.rawValue))
            }
            firstTrainFouled(world, id, ops)?.let {
                return GameErrorOutcome.Refused(GameError.TrackReserved(it.rawValue))
            }
        }
        GameWorldEngine.toSpacingNetwork(world.network).firstPairLeftTooClose(id.number)?.let { pair ->
            return GameErrorOutcome.Refused(GameError.TracksWouldBeTooClose(pair.first, pair.second))
        }
        world.network.removeEdge(id)
        GameWorldEngine.demolishAsset(world, MisbuildRefundLedger.Kind.TRACK, BuildingSaleAssetKind.TRACK, id.number)
        GameWorldFourTrackEngine.pruneQuadTrackBindings(world)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Splits edge [id] at [distance] into two edges joined at a new node (`GameWorld.splitTrackEdge(_:at:)`). */
    fun splitTrackEdge(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        distance: Long,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<TrackNodeID> {
        val (edge, geometry, start, end, cut) = when (val checked = splitCut(world, id, distance)) {
            is GameErrorOutcome.Done -> checked.value
            is GameErrorOutcome.Refused -> return checked
        }
        val middle = WorldCoordinate(x = cut.point.x, y = cut.point.y, z = geometry.height(cut.chainage))
        val firstProfile = if (middle.z == start.position.z) {
            TrackProfile.UNIFORM
        } else {
            TrackProfile(startTransition = edge.profile.startTransition)
        }
        val secondProfile = if (middle.z == end.position.z) {
            TrackProfile.UNIFORM
        } else {
            TrackProfile(endTransition = edge.profile.endTransition)
        }
        if (!GameWorldEngine.isInWorld(world, middle) ||
            world.network.hasNode(middle) ||
            !cut.first.controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) } ||
            !cut.second.controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) }
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val firstGeometry = TrackGeometry.of(start.position, middle, cut.first, firstProfile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        val secondGeometry = TrackGeometry.of(middle, end.position, cut.second, secondProfile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        if (!firstGeometry.steepestGrade.isNoSteeper(edge.maximumGrade) ||
            !secondGeometry.steepestGrade.isNoSteeper(edge.maximumGrade)
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val unowned = GameWorldEngine.firstTileNotOwned(world, firstGeometry.points.map { it.plan })
            ?: GameWorldEngine.firstTileNotOwned(world, secondGeometry.points.map { it.plan })
        if (unowned != null) return GameErrorOutcome.Refused(GameError.MapTileNotOwned(unowned))

        val sectionsWorld = GameWorldEngine.toTrackSectionsWorld(world)
        val firstSections: List<TrackEdgeSection>
        val secondSections: List<TrackEdgeSection>
        if (edge.structure == TrackProfileStructure.AUTOMATIC) {
            val secEdge = TrackSectionsEdge(
                id = edge.id,
                from = edge.from,
                to = edge.to,
                length = edge.length,
                structure = edge.structure,
                sections = edge.sections,
                system = GameWorldEngine.toRollingStockTrackSystem(edge.system),
                geometry = geometry,
            )
            firstSections = when (val r = TrackSectionsEngine.keptSections(sectionsWorld, secEdge, firstGeometry, fromOffset = 0L)) {
                is GameErrorOutcome.Done -> r.value
                is GameErrorOutcome.Refused -> return r
            }
            secondSections = when (val r = TrackSectionsEngine.keptSections(sectionsWorld, secEdge, secondGeometry, fromOffset = cut.chainage)) {
                is GameErrorOutcome.Done -> r.value
                is GameErrorOutcome.Refused -> return r
            }
        } else {
            firstSections = when (val r = TrackSectionsEngine.sections(sectionsWorld, firstGeometry, edge.structure)) {
                is GameErrorOutcome.Done -> r.value
                is GameErrorOutcome.Refused -> return r
            }
            secondSections = when (val r = TrackSectionsEngine.sections(sectionsWorld, secondGeometry, edge.structure)) {
                is GameErrorOutcome.Done -> r.value
                is GameErrorOutcome.Refused -> return r
            }
        }
        val open = listOf(
            GameWorldEngine.openStretchesOf(
                RailwayNetworkEngine.TrackEdge(
                    id = id,
                    from = edge.from,
                    to = edge.to,
                    curve = cut.first,
                    length = firstGeometry.length,
                    profile = firstProfile,
                    structure = edge.structure,
                    sections = firstSections,
                ),
                firstGeometry,
            ),
            GameWorldEngine.openStretchesOf(
                RailwayNetworkEngine.TrackEdge(
                    id = id,
                    from = edge.from,
                    to = edge.to,
                    curve = cut.second,
                    length = secondGeometry.length,
                    profile = secondProfile,
                    structure = edge.structure,
                    sections = secondSections,
                ),
                secondGeometry,
            ),
        ).flatten()
        if (world.placedBuildings.any { b -> open.any { PlacedBuildingEngine.comesNear(it, b) } }) {
            return GameErrorOutcome.Refused(GameError.BuildingOnTrack(id.number))
        }

        val after = world.network.copy()
        val platforms = after.platformsOn(id).toList()
        for (platform in platforms) {
            val idx = after.platforms.indexOf(platform)
            if (idx >= 0) after.removePlatform(idx)
        }
        val closure = after.closure(id)
        after.removeEdge(id)
        val (_, nodeNext) = when (val a = GameWorldEngine.allocateID(after.nextNodeNumber)) {
            is GameErrorOutcome.Done -> a.value
            is GameErrorOutcome.Refused -> return a
        }
        val node = after.addNode(middle, next = nodeNext)
        val firstClearGeom = GameWorldEngine.clearanceGeometry(start.position, middle, cut.first, firstProfile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        TrackClearanceEngine.firstConflict(
            network = GameWorldEngine.toClearanceNetwork(after),
            from = edge.from.number,
            to = node.number,
            curve = cut.first,
            geometry = firstClearGeom,
            structure = GameWorldEngine.toClearanceStructure(edge.structure),
            sections = firstSections.map { TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong()) },
        )?.let { return GameErrorOutcome.Refused(GameError.TrackConflict(it)) }

        val (_, firstNext) = when (val a = GameWorldEngine.allocateID(after.nextEdgeNumber)) {
            is GameErrorOutcome.Done -> a.value
            is GameErrorOutcome.Refused -> return a
        }
        val first = after.addEdge(
            from = edge.from,
            to = node,
            curve = cut.first,
            profile = firstProfile,
            structure = edge.structure,
            sections = firstSections,
            mountain = edge.mountain,
            system = edge.system,
            gauge = edge.gauge,
            geometry = firstGeometry,
            next = firstNext,
        )
        val secondClearGeom = GameWorldEngine.clearanceGeometry(middle, end.position, cut.second, secondProfile)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        TrackClearanceEngine.firstConflict(
            network = GameWorldEngine.toClearanceNetwork(after),
            from = node.number,
            to = edge.to.number,
            curve = cut.second,
            geometry = secondClearGeom,
            structure = GameWorldEngine.toClearanceStructure(edge.structure),
            sections = secondSections.map { TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong()) },
        )?.let { return GameErrorOutcome.Refused(GameError.TrackConflict(it)) }

        val (_, secondNext) = when (val a = GameWorldEngine.allocateID(after.nextEdgeNumber)) {
            is GameErrorOutcome.Done -> a.value
            is GameErrorOutcome.Refused -> return a
        }
        val second = after.addEdge(
            from = node,
            to = edge.to,
            curve = cut.second,
            profile = secondProfile,
            structure = edge.structure,
            sections = secondSections,
            mountain = edge.mountain,
            system = edge.system,
            gauge = edge.gauge,
            geometry = secondGeometry,
            next = secondNext,
        )
        if (closure != RailwayNetworkEngine.Closure.OPEN) {
            after.setClosure(first, closure)
            after.setClosure(second, closure)
        }
        val spacing = GameWorldEngine.toSpacingNetwork(after)
        val besides = setOf(first.number, second.number)
        for (part in listOf(first, second)) {
            spacing.firstTooClose(part.number, besides = besides)?.let {
                return GameErrorOutcome.Refused(GameError.TrackTooClose(it))
            }
        }
        fun exits(e: TrackEdgeID, n: TrackNodeID, net: RailwayNetworkEngine.RailwayNetwork): Set<TrackEdgeID> =
            net.node(n)?.endOf(e)?.exits?.toSet() ?: emptySet()
        if (exits(first, node, after) != setOf(second) ||
            exits(second, node, after) != setOf(first) ||
            exits(first, edge.from, after) != exits(id, edge.from, world.network) ||
            exits(second, edge.to, after) != exits(id, edge.to, world.network)
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        fun moved(p: TrackPlatform, part: TrackEdgeID, length: Long, offset: Long): TrackPlatform {
            val pEnd = minOf(Math.subtractExact(p.end, offset), length)
            val pStart = maxOf(0L, minOf(Math.subtractExact(p.start, offset), Math.subtractExact(pEnd, p.length)))
            return TrackPlatform(station = p.station, edge = part, start = pStart, end = pEnd)
        }
        for (platform in platforms) {
            val m = if (platform.end <= cut.chainage) {
                moved(platform, first, firstGeometry.length, 0L)
            } else {
                moved(platform, second, secondGeometry.length, cut.chainage)
            }
            if (m.start < 0L || m.start >= m.end || after.platforms.any { it.overlaps(m) }) {
                return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            }
            after.addPlatform(m)
        }
        dropSpacedExemptions(after)
        world.network = after
        GameWorldEngine.splitTrackAsset(
            world = world,
            edge = id.number,
            firstEdge = first.number,
            firstLength = firstGeometry.length,
            secondEdge = second.number,
            secondLength = secondGeometry.length,
        )
        world.misbuildRefundLedger = world.misbuildRefundLedger.splitTrack(
            edge = id.number,
            first = MisbuildRefundLedger.TrackPart(first.number, firstGeometry.length),
            second = MisbuildRefundLedger.TrackPart(second.number, secondGeometry.length),
        )
        splitAcquiredTrack(world, id, first, second)
        GameWorldFourTrackEngine.splitQuadTrackBindings(
            world = world,
            id = id,
            at = cut.chainage,
            firstEdge = first,
            firstLength = firstGeometry.length,
            secondEdge = second,
            secondLength = secondGeometry.length,
        )
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(node)
    }

    /** Fast pre-check refusal for splitting edge [id] at [distance] (`GameWorld.trackEdgeSplitRefusal(_:at:)`). */
    fun trackEdgeSplitRefusal(world: GameWorldEngine.GameWorld, id: TrackEdgeID, distance: Long): GameError? =
        when (val res = splitCut(world, id, distance)) {
            is GameErrorOutcome.Done -> null
            is GameErrorOutcome.Refused -> res.error
        }

    private fun splitCut(world: GameWorldEngine.GameWorld, id: TrackEdgeID, distance: Long): GameErrorOutcome<SplitCut> {
        val edge = world.network.edge(id)
        val geometry = world.network.geometry(id)
        val start = edge?.let { world.network.node(it.from) }
        val end = edge?.let { world.network.node(it.to) }
        if (edge == null || geometry == null || start == null || end == null) {
            return GameErrorOutcome.Refused(GameError.UnknownTrackEdge(id.number))
        }
        val minPiece = GameWorldEngine.MINIMUM_SPLIT_PIECE
        if (distance < minPiece ||
            distance > Math.subtractExact(geometry.length, minPiece) ||
            world.network.spacingExemptions.any { it.first == id.number || it.second == id.number }
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val cut = splitCurve(edge.curve, from = start.position.plan, to = end.position.plan, near = distance)
            ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        if (cut.chainage < edge.profile.startTransition ||
            cut.chainage > Math.subtractExact(geometry.length, edge.profile.endTransition)
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        if (!geometry.steepestGrade.isNoSteeper(TrackProfile.MAXIMUM_TURNOUT_GRADE)) {
            return GameErrorOutcome.Refused(GameError.TurnoutTooSteep)
        }
        world.trains.firstOrNull { train ->
            train.position?.traversal?.edge == id ||
                id in train.trailEdges ||
                id in train.movement.remainingEdges ||
                train.reservation.any { RouteResourcesEngine.isSpanOf(it, id) }
        }?.let { return GameErrorOutcome.Refused(GameError.TrackReserved(it.id.rawValue)) }
        if (world.network.platformsOn(id).any { it.start < cut.chainage && cut.chainage < it.end }) {
            return GameErrorOutcome.Refused(GameError.TrackEdgeHasPlatform(id.number))
        }
        world.lines.firstOrNull { line ->
            (0 until line.serviceCount).any { service ->
                line.routesOfService(service).any { route ->
                    route.platform.edge == id ||
                        route.tracks.any { it.edge == id } ||
                        route.alternates.any { it.edge == id }
                }
            }
        }?.let { return GameErrorOutcome.Refused(GameError.TrackEdgeInLineRoute(it.id.rawValue)) }
        return GameErrorOutcome.Done(SplitCut(edge, geometry, start, end, cut))
    }

    /** Exact integer de Casteljau curve split (`GameWorld.split(_:from:to:near:)`). */
    fun splitCurve(
        curve: TrackClearanceCurve,
        from: CatalogPlanPoint,
        to: CatalogPlanPoint,
        near: Long,
    ): CurveSplit? = when (curve) {
        TrackClearanceCurve.Straight -> {
            val geometry = TrackGeometry.of(
                WorldCoordinate(from.x, from.y, 0L),
                WorldCoordinate(to.x, to.y, 0L),
                TrackClearanceCurve.Straight,
            ) ?: return null
            val pos = geometry.location(near).position
            val point = CatalogPlanPoint(pos.x, pos.y)
            if (point == from || point == to) {
                null
            } else {
                CurveSplit(TrackClearanceCurve.Straight, TrackClearanceCurve.Straight, point, near)
            }
        }
        is TrackClearanceCurve.Cubic -> {
            val c1 = curve.control1
            val c2 = curve.control2
            val polygon = Math.addExact(
                Math.addExact(
                    WorldCoordPlanPoints.vector(c1, from).length,
                    WorldCoordPlanPoints.vector(c2, c1).length,
                ),
                WorldCoordPlanPoints.vector(to, c2).length,
            )
            var count = TrackGeometry.MINIMUM_SAMPLES
            var shift = 9
            while (count < TrackGeometry.MAXIMUM_SAMPLES && Math.multiplyExact(count, TrackGeometry.SAMPLE_SPACING) < polygon) {
                count = Math.multiplyExact(count, 2L)
                shift += 3
            }
            val unit = shift / 3
            fun sample(step: Long): CatalogPlanPoint {
                val rest = count - step
                val w0 = rest * rest * rest
                val w1 = 3L * rest * rest * step
                val w2 = 3L * rest * step * step
                val w3 = step * step * step
                return CatalogPlanPoint(
                    x = FixedPoint.roundedShift(w0 * from.x + w1 * c1.x + w2 * c2.x + w3 * to.x, shift),
                    y = FixedPoint.roundedShift(w0 * from.y + w1 * c1.y + w2 * c2.y + w3 * to.y, shift),
                )
            }
            var hasBest = false
            var bestStep = 0L
            var bestChainage = 0L
            var previous = from
            var travelled = 0L
            var step = 1L
            while (step < count) {
                val here = sample(step)
                travelled = Math.addExact(travelled, WorldCoordPlanPoints.vector(here, previous).length)
                previous = here
                if (!hasBest || absExact(travelled - near) < absExact(bestChainage - near)) {
                    hasBest = true
                    bestStep = step
                    bestChainage = travelled
                }
                step += 1L
            }
            if (!hasBest) return null
            val i = bestStep
            val rest = count - i
            fun linear(a: CatalogPlanPoint, b: CatalogPlanPoint): CatalogPlanPoint = CatalogPlanPoint(
                x = FixedPoint.roundedShift(rest * a.x + i * b.x, unit),
                y = FixedPoint.roundedShift(rest * a.y + i * b.y, unit),
            )
            fun quadratic(a: CatalogPlanPoint, b: CatalogPlanPoint, c: CatalogPlanPoint): CatalogPlanPoint {
                val w0 = rest * rest
                val w1 = 2L * rest * i
                val w2 = i * i
                return CatalogPlanPoint(
                    x = FixedPoint.roundedShift(w0 * a.x + w1 * b.x + w2 * c.x, 2 * unit),
                    y = FixedPoint.roundedShift(w0 * a.y + w1 * b.y + w2 * c.y, 2 * unit),
                )
            }
            val middle = sample(i)
            val first = TrackClearanceCurve.Cubic(linear(from, c1), quadratic(from, c1, c2))
            val second = TrackClearanceCurve.Cubic(quadratic(c1, c2, to), linear(c2, to))
            if (middle == from || middle == to) {
                null
            } else {
                CurveSplit(first, second, middle, bestChainage)
            }
        }
    }

    /** Removes track node [id] (`GameWorld.removeTrackNode(_:)`). */
    fun removeTrackNode(world: GameWorldEngine.GameWorld, id: TrackNodeID): GameErrorOutcome<Unit> {
        val node = world.network.node(id) ?: return GameErrorOutcome.Refused(GameError.UnknownTrackNode(id.number))
        if (node.ends.isNotEmpty()) return GameErrorOutcome.Refused(GameError.TrackNodeInUse(id.number))
        world.network.removeNode(id)
        return GameErrorOutcome.Done(Unit)
    }

    /** Adds a platform for station [stationId] along [edge] (`GameWorld.addTrackPlatform(_:on:from:to:)`). */
    fun addTrackPlatform(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        end: Long,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (GameWorldEngine.station(world, stationId) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(stationId.rawValue))
        }
        if (world.network.edge(edge) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownTrackEdge(edge.number))
        }
        val platform = TrackPlatform(station = stationId.rawValue, edge = edge, start = start, end = end)
        if (!GameWorldEngine.isValidPlatform(world, platform) || world.network.platforms.any { it.overlaps(platform) }) {
            return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        }
        world.trains.firstOrNull { train ->
            if (!isAtPassingPlace(world, train)) return@firstOrNull false
            val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return@firstOrNull false
            if (train.timetable[exec.stop].station != stationId) return@firstOrNull false
            val standing = RouteFollowingEngine.standingPoint(world.network, train) ?: return@firstOrNull false
            standing.first == edge && start <= standing.second && standing.second <= end
        }?.let { return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.id.rawValue)) }
        requireSpansUnheld(world, edge, ops)?.let { return GameErrorOutcome.Refused(it) }

        world.network.addPlatform(platform)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Removes station [stationId]'s platform starting at [start] on [edge] (`GameWorld.removeTrackPlatform(_:on:from:)`). */
    fun removeTrackPlatform(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (GameWorldEngine.station(world, stationId) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(stationId.rawValue))
        }
        val index = world.network.platforms.indexOfFirst {
            it.station == stationId.rawValue && it.edge == edge && it.start == start
        }
        if (index < 0) return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        val platform = world.network.platforms[index]
        world.trains.firstOrNull { serviceNeeds(world, it, platform) }?.let {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.id.rawValue))
        }
        requireSpansUnheld(world, edge, ops)?.let { return GameErrorOutcome.Refused(it) }

        world.network.removePlatform(index)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Lengthens station [stationId]'s platform in place on [edge] (`GameWorld.extendTrackPlatform`, decision 687). */
    fun extendTrackPlatform(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        toStart: Long,
        end: Long,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (GameWorldEngine.station(world, stationId) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(stationId.rawValue))
        }
        val index = world.network.platforms.indexOfFirst {
            it.station == stationId.rawValue && it.edge == edge && it.start == start
        }
        if (index < 0) return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        val old = world.network.platforms[index]
        val longer = TrackPlatform(station = stationId.rawValue, edge = edge, start = toStart, end = end)
        if (toStart > old.start ||
            old.end > end ||
            longer.length <= old.length ||
            !GameWorldEngine.isValidPlatform(world, longer) ||
            world.network.platforms.any { it != old && it.overlaps(longer) }
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        }
        world.trains.firstOrNull { train ->
            if (!isAtPassingPlace(world, train)) return@firstOrNull false
            val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return@firstOrNull false
            if (train.timetable[exec.stop].station != stationId) return@firstOrNull false
            val standing = RouteFollowingEngine.standingPoint(world.network, train) ?: return@firstOrNull false
            standing.first == edge &&
                toStart <= standing.second && standing.second <= end &&
                !(old.start <= standing.second && standing.second <= old.end)
        }?.let { return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.id.rawValue)) }
        requireSpansUnheld(world, edge, ops)?.let { return GameErrorOutcome.Refused(it) }

        world.network.replacePlatform(index, longer)
        for (line in world.lines) {
            line.routePreferences = line.routePreferences.map { it.replacing(old, longer) }
            for (pattern in line.patterns) {
                pattern.routePreferences = pattern.routePreferences.map { it.replacing(old, longer) }
            }
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Available level room to lengthen [platform] on its own edge (`GameWorld.trackPlatformRoom(of:)`, decision 687). */
    fun trackPlatformRoom(world: GameWorldEngine.GameWorld, platform: TrackPlatform): PlatformRoom? {
        if (platform !in world.network.platforms) return null
        val geometry = world.network.geometry(platform.edge) ?: return null
        val others = world.network.platformsOn(platform.edge).filter { it != platform }
        var low = others.filter { it.end <= platform.start }.maxOfOrNull { it.end } ?: 0L
        var high = others.filter { it.start >= platform.end }.minOfOrNull { it.start } ?: geometry.length
        val level = geometry.height(platform.start)
        var known = platform.start
        while (low < known) {
            val middle = low + (known - low) / 2L
            if (geometry.height(middle) == level) known = middle else low = middle + 1L
        }
        known = platform.end
        while (known < high) {
            val middle = known + (high - known + 1L) / 2L
            if (geometry.height(middle) == level) known = middle else high = middle - 1L
        }
        return PlatformRoom(before = platform.start - low, after = high - platform.end)
    }

    // endregion

    // region Decision 691: StationThroat & Platform Loop Extension

    private fun isLevelStraight(world: GameWorldEngine.GameWorld, edge: RailwayNetworkEngine.TrackEdge): Boolean {
        if (edge.profile != TrackProfile.UNIFORM || edge.from == edge.to) return false
        val from = world.network.node(edge.from) ?: return false
        val to = world.network.node(edge.to) ?: return false
        if (from.position.z != to.position.z) return false
        val cubic = edge.curve as? TrackClearanceCurve.Cubic ?: return true
        val line = WorldCoordPlanPoints.vector(to.position.plan, from.position.plan)
        val a = WorldCoordPlanPoints.vector(cubic.control1, from.position.plan)
        val b = WorldCoordPlanPoints.vector(cubic.control2, from.position.plan)
        val along = line.dot(line)
        val twoLen = Math.multiplyExact(2L, line.length)
        return absExact(a.cross(line)) <= twoLen &&
            absExact(b.cross(line)) <= twoLen &&
            a.dot(line) > 0L &&
            a.dot(line) < b.dot(line) &&
            b.dot(line) < along
    }

    private fun throatEnd(world: GameWorldEngine.GameWorld, main: RailwayNetworkEngine.TrackEdge, id: TrackNodeID): ThroatEnd? {
        val node = world.network.node(id) ?: return null
        if (node.ends.size < 3) return null
        val exits = node.endOf(main.id)?.exits ?: return null
        if (exits.size != 1) return null
        val outer = world.network.edge(exits[0]) ?: return null
        if (!isLevelStraight(world, outer)) return null
        val connectors = node.ends.map { it.edge }.filter { it != main.id && it != outer.id }
        if (!connectors.all { node.endOf(it)?.exits == listOf(outer.id) }) return null
        val outerExits = node.endOf(outer.id)?.exits?.toSet() ?: emptySet()
        if (outerExits != (connectors + main.id).toSet()) return null
        return ThroatEnd(outer = outer, connectors = connectors)
    }

    private fun stationThroatMain(world: GameWorldEngine.GameWorld, main: RailwayNetworkEngine.TrackEdge): StationThroat? {
        if (!isLevelStraight(world, main)) return null
        val near = throatEnd(world, main, main.from) ?: return null
        val far = throatEnd(world, main, main.to) ?: return null
        if (near.connectors.size != far.connectors.size) return null
        val nearNode = world.network.node(main.from)?.position?.plan ?: return null
        val farNode = world.network.node(main.to)?.position?.plan ?: return null
        val way = WorldCoordPlanPoints.vector(farNode, nearNode)
        fun isOnLine(point: CatalogPlanPoint, a: CatalogPlanPoint, b: CatalogPlanPoint): Boolean {
            val line = WorldCoordPlanPoints.vector(b, a)
            return absExact(WorldCoordPlanPoints.vector(point, a).cross(line)) <= Math.multiplyExact(2L, line.length)
        }
        val beyondNearId = if (near.outer.from == main.from) near.outer.to else near.outer.from
        val beyondFarId = if (far.outer.from == main.to) far.outer.to else far.outer.from
        val beyondNear = world.network.node(beyondNearId)?.position?.plan ?: return null
        val beyondFar = world.network.node(beyondFarId)?.position?.plan ?: return null
        if (!isOnLine(nearNode, beyondNear, farNode) || !isOnLine(farNode, nearNode, beyondFar)) return null

        val backs = far.connectors.toHashSet()
        val loops = ArrayList<StationThroat.Loop>(near.connectors.size)
        for (out in near.connectors) {
            val outEdge = world.network.edge(out) ?: return null
            val startId = if (outEdge.from == main.from) outEdge.to else outEdge.from
            val start = world.network.node(startId) ?: return null
            if (start.ends.size != 2) return null
            val along = start.ends.firstOrNull { it.edge != out }?.let { world.network.edge(it.edge) } ?: return null
            if (!isLevelStraight(world, along)) return null
            val endId = if (along.from == startId) along.to else along.from
            val end = world.network.node(endId) ?: return null
            if (end.ends.size != 2) return null
            val back = end.ends.firstOrNull { it.edge != along.id }?.edge ?: return null
            if (!backs.remove(back)) return null
            val beside = WorldCoordPlanPoints.vector(end.position.plan, start.position.plan)
            if (beside.dot(way) <= 0L || absExact(beside.cross(way)) > Math.multiplyExact(beside.length, way.length) / 256L) {
                return null
            }
            loops.add(StationThroat.Loop(out = out, along = along, back = back, start = startId, end = endId))
        }
        val throat = StationThroat(main = main, outerNear = near.outer, outerFar = far.outer, loops = loops)
        if (throat.edges.toSet().size != throat.edges.size ||
            throat.nodes.toSet().size != throat.nodes.size ||
            world.network.spacingExemptions.any { pair -> throat.edges.any { it.number == pair.first || it.number == pair.second } }
        ) {
            return null
        }
        return throat
    }

    /** The station throat [id] belongs to, or `null` (`GameWorld.stationThroat(of:)`). */
    fun stationThroat(world: GameWorldEngine.GameWorld, id: TrackEdgeID): StationThroat? {
        val edge = world.network.edge(id) ?: return null
        stationThroatMain(world, edge)?.let { return it }
        val from = world.network.node(edge.from) ?: return null
        val to = world.network.node(edge.to) ?: return null
        if (from.ends.size != 2 || to.ends.size != 2) return null
        val out = from.ends.firstOrNull { it.edge != id }?.let { world.network.edge(it.edge) } ?: return null
        val back = to.ends.firstOrNull { it.edge != id }?.let { world.network.edge(it.edge) } ?: return null
        val outTurnout = if (out.from == edge.from) out.to else out.from
        val backTurnout = if (back.from == edge.to) back.to else back.from
        val turnouts = setOf(outTurnout, backTurnout)
        for (end in world.network.node(outTurnout)?.ends.orEmpty()) {
            val main = world.network.edge(end.edge) ?: continue
            if (setOf(main.from, main.to) != turnouts || main.id == out.id || main.id == back.id) continue
            val throat = stationThroatMain(world, main) ?: continue
            if (throat.loops.any { it.along.id == id }) return throat
        }
        return null
    }

    private fun reach(world: GameWorldEngine.GameWorld, throat: StationThroat, near: Boolean): Long {
        val outer = if (near) throat.outerNear else throat.outerFar
        val node = if (near) throat.main.from else throat.main.to
        var r = outer.length - GameWorldEngine.MINIMUM_SPLIT_PIECE
        for (platform in world.network.platformsOn(outer.id)) {
            r = minOf(r, if (outer.from == node) platform.start else outer.length - platform.end)
        }
        return maxOf(0L, r - GameWorldEngine.LOOP_EXTENSION_MARGIN)
    }

    /** Available loop-extension room beyond [platform]'s edge ends (`GameWorld.platformLoopRoom(of:)`, decision 691). */
    fun platformLoopRoom(world: GameWorldEngine.GameWorld, platform: TrackPlatform): PlatformRoom? {
        if (platform !in world.network.platforms) return null
        val throat = stationThroat(world, platform.edge) ?: return null
        val near = reach(world, throat, near = true)
        val far = reach(world, throat, near = false)
        return if (throat.runsWithMain(platform.edge)) PlatformRoom(near, far) else PlatformRoom(far, near)
    }

    /** Splits [extra] platform growth across [before] and [after] room (`GameWorld.platformGrowth(_:before:after:)`, decision 687). */
    fun platformGrowth(extra: Long, before: Long, after: Long): PlatformRoom? {
        if (extra <= 0L || before < 0L || after < 0L || extra - before > after) return null
        var first = minOf(before, extra / 2L)
        var second = extra - first
        if (second > after) {
            second = after
            first = extra - second
        }
        return PlatformRoom(before = first, after = second)
    }

    private fun loopShift(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        newStart: Long,
        newEnd: Long,
    ): GameErrorOutcome<LoopShift> {
        if (GameWorldEngine.station(world, stationId) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownStation(stationId.rawValue))
        }
        val limit = 1L shl 40
        val old = world.network.platforms.firstOrNull {
            it.station == stationId.rawValue && it.edge == edge && it.start == start
        }
        val throat = if (old != null && -limit < newStart && newStart <= old.start && old.end <= newEnd && newEnd < limit && newEnd - newStart > old.length) {
            stationThroat(world, edge)
        } else {
            null
        }
        if (old == null || throat == null) return GameErrorOutcome.Refused(GameError.InvalidPlatform)

        val reachNear = reach(world, throat, near = true)
        val reachFar = reach(world, throat, near = false)
        val length = newEnd - newStart
        fun room(p: TrackPlatform): Triple<Boolean, Long, Long>? {
            val r = trackPlatformRoom(world, p) ?: return null
            val forward = throat.runsWithMain(p.edge)
            return Triple(forward, if (forward) r.before else r.after, if (forward) r.after else r.before)
        }
        val own = room(old) ?: return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        val before = old.start - newStart
        val after = newEnd - old.end
        val asked = GrowingPlatform(
            platform = old,
            forward = own.first,
            near = if (own.first) before else after,
            far = if (own.first) after else before,
            roomNear = own.second,
            roomFar = own.third,
        )
        if (asked.near > asked.roomNear + reachNear || asked.far > asked.roomFar + reachFar) {
            return GameErrorOutcome.Refused(GameError.InvalidPlatform)
        }
        val growing = mutableListOf(asked)
        for (track in throat.tracks) {
            if (track == edge) continue
            val partners = world.network.platformsOn(track).filter { it.station == stationId.rawValue }
            if (partners.size != 1 || partners[0].length >= length) continue
            val pRoom = room(partners[0]) ?: continue
            val mostNear = pRoom.second + reachNear
            val mostFar = pRoom.third + reachFar
            val growth = if (partners[0].length == old.length && asked.near <= mostNear && asked.far <= mostFar) {
                PlatformRoom(asked.near, asked.far)
            } else {
                platformGrowth(length - partners[0].length, before = mostNear, after = mostFar) ?: continue
            }
            growing.add(
                GrowingPlatform(
                    platform = partners[0],
                    forward = pRoom.first,
                    near = growth.before,
                    far = growth.after,
                    roomNear = pRoom.second,
                    roomFar = pRoom.third,
                ),
            )
        }
        val near = growing.maxOfOrNull { it.near - it.roomNear } ?: 0L
        val far = growing.maxOfOrNull { it.far - it.roomFar } ?: 0L
        return GameErrorOutcome.Done(
            LoopShift(
                throat = throat,
                growing = growing,
                near = if (near > 0L) near + GameWorldEngine.LOOP_EXTENSION_MARGIN else 0L,
                far = if (far > 0L) far + GameWorldEngine.LOOP_EXTENSION_MARGIN else 0L,
            ),
        )
    }

    private fun slid(
        world: GameWorldEngine.GameWorld,
        node: TrackNodeID,
        outer: RailwayNetworkEngine.TrackEdge,
        distance: Long,
    ): WorldCoordinate? {
        val here = world.network.node(node)?.position ?: return null
        val geometry = world.network.geometry(outer.id) ?: return null
        if (distance > geometry.length) return null
        if (distance <= 0L) return here
        val point = geometry.location(if (outer.from == node) distance else geometry.length - distance).position
        return WorldCoordinate(x = point.x, y = point.y, z = here.z)
    }

    private fun loopExtensionPlan(
        world: GameWorldEngine.GameWorld,
        shift: LoopShift,
    ): GameErrorOutcome<LoopExtensionPlan> {
        val throat = shift.throat
        val ids = throat.edges
        val olds = ids.mapNotNull { world.network.edge(it) }
        val near = slid(world, throat.main.from, throat.outerNear, shift.near)
        val far = slid(world, throat.main.to, throat.outerFar, shift.far)
        val nearNow = world.network.node(throat.main.from)?.position
        val farNow = world.network.node(throat.main.to)?.position
        if (olds.size != ids.size || near == null || far == null || nearNow == null || farNow == null) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }
        val nearWay = WorldCoordPlanPoints.vector(near.plan, nearNow.plan)
        val farWay = WorldCoordPlanPoints.vector(far.plan, farNow.plan)
        fun movePoint(p: CatalogPlanPoint, w: WorldCoordPlanVector) = CatalogPlanPoint(p.x + w.dx, p.y + w.dy)
        fun moveCurve(c: TrackClearanceCurve, w: WorldCoordPlanVector): TrackClearanceCurve = when (c) {
            TrackClearanceCurve.Straight -> TrackClearanceCurve.Straight
            is TrackClearanceCurve.Cubic -> TrackClearanceCurve.Cubic(movePoint(c.control1, w), movePoint(c.control2, w))
        }

        val plan = LoopExtensionPlan(network = world.network.copy())
        val idSet = ids.toHashSet()
        val platforms = world.network.platforms.filter { it.edge in idSet }
        for (platform in platforms) {
            val idx = plan.network.platforms.indexOf(platform)
            if (idx >= 0) plan.network.removePlatform(idx)
        }
        for (id in ids) plan.network.removeEdge(id, updatingFouling = false)
        val curves = HashMap<TrackEdgeID, TrackClearanceCurve>()
        val positions = mutableListOf(throat.main.from to near, throat.main.to to far)
        plan.grown[throat.main.id] = QuadTrackBindingEngine.Growth(shift.near, shift.far)
        plan.grown[throat.outerNear.id] = if (throat.outerNear.from == throat.main.from) {
            QuadTrackBindingEngine.Growth(-shift.near, 0L)
        } else {
            QuadTrackBindingEngine.Growth(0L, -shift.near)
        }
        plan.grown[throat.outerFar.id] = if (throat.outerFar.from == throat.main.to) {
            QuadTrackBindingEngine.Growth(-shift.far, 0L)
        } else {
            QuadTrackBindingEngine.Growth(0L, -shift.far)
        }
        for (loop in throat.loops) {
            val start = world.network.node(loop.start)?.position
            val end = world.network.node(loop.end)?.position
            val out = world.network.edge(loop.out)
            val back = world.network.edge(loop.back)
            if (start == null || end == null || out == null || back == null) {
                return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            }
            val startPlan = movePoint(start.plan, nearWay)
            val endPlan = movePoint(end.plan, farWay)
            positions.add(loop.start to WorldCoordinate(startPlan.x, startPlan.y, start.z))
            positions.add(loop.end to WorldCoordinate(endPlan.x, endPlan.y, end.z))
            curves[loop.out] = moveCurve(out.curve, nearWay)
            curves[loop.back] = moveCurve(back.curve, farWay)
            plan.grown[loop.along.id] = if (loop.along.from == loop.start) {
                QuadTrackBindingEngine.Growth(shift.near, shift.far)
            } else {
                QuadTrackBindingEngine.Growth(shift.far, shift.near)
            }
        }
        for ((node, pos) in positions) {
            if (!GameWorldEngine.isInWorld(world, pos)) return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            plan.network.moveNode(node, pos)
        }
        if (!positions.all { moved -> plan.network.nodes.count { it.position == moved.second } == 1 }) {
            return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
        }

        val sectionsWorld = GameWorldEngine.toTrackSectionsWorld(world)
        val geometries = HashMap<TrackEdgeID, Pair<TrackGeometry, List<TrackEdgeSection>>>()
        for (old in olds) {
            val from = plan.network.node(old.from) ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            val to = plan.network.node(old.to) ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            var curve = curves[old.id] ?: old.curve
            if (curves[old.id] == null && old.curve is TrackClearanceCurve.Cubic) {
                val a = from.position.plan
                val b = to.position.plan
                curve = TrackClearanceCurve.Cubic(
                    CatalogPlanPoint(a.x + (b.x - a.x) / 3L, a.y + (b.y - a.y) / 3L),
                    CatalogPlanPoint(a.x + (b.x - a.x) * 2L / 3L, a.y + (b.y - a.y) * 2L / 3L),
                )
            }
            if (!curve.controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) }) {
                return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            }
            val geometry = TrackGeometry.of(from.position, to.position, curve, old.profile)
                ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            if (!geometry.steepestGrade.isNoSteeper(old.maximumGrade)) {
                return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            }
            GameWorldEngine.firstTileNotOwned(world, geometry.points.map { it.plan })?.let {
                return GameErrorOutcome.Refused(GameError.MapTileNotOwned(it))
            }
            val sections = when (val s = TrackSectionsEngine.sections(sectionsWorld, geometry, old.structure)) {
                is GameErrorOutcome.Done -> s.value
                is GameErrorOutcome.Refused -> return s
            }
            val clearanceGeom = GameWorldEngine.clearanceGeometry(from.position, to.position, curve, old.profile)
                ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            TrackClearanceEngine.firstConflict(
                network = GameWorldEngine.toClearanceNetwork(plan.network),
                from = old.from.number,
                to = old.to.number,
                curve = curve,
                geometry = clearanceGeom,
                structure = GameWorldEngine.toClearanceStructure(old.structure),
                sections = sections.map { TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong()) },
            )?.let { return GameErrorOutcome.Refused(GameError.TrackConflict(it)) }

            plan.network.restoreEdge(old, curve = curve, sections = sections, geometry = geometry)
            val oldClosure = world.network.closure(old.id)
            if (oldClosure != RailwayNetworkEngine.Closure.OPEN) {
                plan.network.setClosure(old.id, oldClosure)
            }
            geometries[old.id] = geometry to sections
        }
        val spacing = GameWorldEngine.toSpacingNetwork(plan.network)
        for (id in ids) {
            spacing.firstTooClose(id.number, besides = emptySet())?.let {
                return GameErrorOutcome.Refused(GameError.TrackTooClose(it))
            }
        }
        val touched = olds.flatMapTo(HashSet()) { listOf(it.from, it.to) }
        for (id in touched) {
            val before = world.network.node(id) ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            val after = plan.network.node(id) ?: return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            if (before.ends.size != after.ends.size) return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
            for (i in before.ends.indices) {
                if (before.ends[i].edge != after.ends[i].edge || before.ends[i].exits.toSet() != after.ends[i].exits.toSet()) {
                    return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
                }
            }
        }
        for (platform in platforms) {
            val length = plan.network.edge(platform.edge)?.length ?: continue
            val grown = plan.grown[platform.edge] ?: QuadTrackBindingEngine.Growth(0L, 0L)
            var pStart = platform.start + grown.from
            var pEnd = platform.end + grown.from
            val longer = shift.growing.firstOrNull { it.platform == platform }
            if (longer != null) {
                pStart -= longer.before
                pEnd += longer.after
                if (pStart <= 4L * GameWorldEngine.LOOP_EXTENSION_MARGIN) pStart = 0L
                if (length - pEnd <= 4L * GameWorldEngine.LOOP_EXTENSION_MARGIN) pEnd = length
                if (pEnd - pStart < platform.length + longer.before + longer.after) {
                    return GameErrorOutcome.Refused(GameError.InvalidPlatform)
                }
            } else {
                pEnd = minOf(pEnd, length)
                pStart = maxOf(0L, minOf(pStart, pEnd - platform.length))
            }
            val moved = TrackPlatform(station = platform.station, edge = platform.edge, start = pStart, end = pEnd)
            if (pStart < 0L || pStart >= pEnd || pEnd > length || plan.network.platforms.any { it.overlaps(moved) }) {
                return GameErrorOutcome.Refused(GameError.InvalidPlatform)
            }
            plan.network.addPlatform(moved)
            if (moved != platform) plan.replaced.add(platform to moved)
        }
        dropSpacedExemptions(plan.network)
        val changed = ids.toHashSet()
        for (i in 0 until throat.nodes.size - 1) {
            val a = throat.nodes[i]
            val b = throat.nodes[i + 1]
            changed.addAll(world.network.edgesNear(a, b))
            changed.addAll(plan.network.edgesNear(a, b))
        }
        plan.network.refreshFouling(changed)

        for (loop in throat.loops) {
            var newTotal = 0L
            var oldTotal = 0L
            for (id in listOf(loop.out, loop.along.id, loop.back)) {
                val edge = world.network.edge(id)
                val was = world.network.geometry(id)
                val now = geometries[id]
                if (edge == null || was == null || now == null) {
                    return GameErrorOutcome.Refused(GameError.InvalidTrackGeometry)
                }
                val sys = GameWorldEngine.toRollingStockTrackSystem(edge.system)
                val oldCost = when (val c = TrackSectionsEngine.edgeCost(sectionsWorld, was, edge.structure, edge.sections, sys)) {
                    is GameErrorOutcome.Done -> c.value.amount
                    is GameErrorOutcome.Refused -> return c
                }
                val newCost = when (val c = TrackSectionsEngine.edgeCost(sectionsWorld, now.first, edge.structure, now.second, sys)) {
                    is GameErrorOutcome.Done -> c.value.amount
                    is GameErrorOutcome.Refused -> return c
                }
                oldTotal = Math.addExact(oldTotal, oldCost)
                val (sum, overflow) = addReportingOverflow(newTotal, newCost)
                if (overflow) {
                    return GameErrorOutcome.Refused(GameError.InsufficientFunds(Money(Long.MAX_VALUE), world.economy.balance))
                }
                newTotal = sum
                val open = GameWorldEngine.openStretchesOf(
                    RailwayNetworkEngine.TrackEdge(
                        id = id,
                        from = edge.from,
                        to = edge.to,
                        curve = curves[id] ?: edge.curve,
                        length = now.first.length,
                        profile = edge.profile,
                        structure = edge.structure,
                        sections = now.second,
                    ),
                    now.first,
                )
                for (building in world.placedBuildings) {
                    if (building !in plan.cleared && open.any { PlacedBuildingEngine.comesNear(it, building) }) {
                        plan.cleared.add(building)
                    }
                }
            }
            plan.prices.add(loop.along.id.number to Money(maxOf(0L, newTotal - oldTotal)))
        }
        var sumPrices = 0L
        for ((_, cost) in plan.prices) {
            val (s, ov) = addReportingOverflow(sumPrices, cost.amount)
            sumPrices = if (ov) Long.MAX_VALUE else s
        }
        if (sumPrices >= Long.MAX_VALUE) {
            return GameErrorOutcome.Refused(GameError.InsufficientFunds(Money(Long.MAX_VALUE), world.economy.balance))
        }
        return GameErrorOutcome.Done(plan)
    }

    /** Preview of `extendPlatformLoop` (`GameWorld.platformLoopExtensionPreview`, decision 691). */
    fun platformLoopExtensionPreview(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        toStart: Long,
        end: Long,
    ): GameErrorOutcome<GameWorldEngine.PlatformLoopExtensionPreview> {
        val shift = when (val s = loopShift(world, stationId, edge, start, toStart, end)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        if (shift.near <= 0L && shift.far <= 0L) {
            return GameErrorOutcome.Done(
                GameWorldEngine.PlatformLoopExtensionPreview(
                    cost = Money.ZERO,
                    platforms = shift.growing.size,
                    movesTurnouts = false,
                ),
            )
        }
        val plan = when (val p = loopExtensionPlan(world, shift)) {
            is GameErrorOutcome.Done -> p.value
            is GameErrorOutcome.Refused -> return p
        }
        val (total, overflow) = addReportingOverflow(plan.price.amount, GameWorldEngine.clearingCost(world, plan.cleared).amount)
        return GameErrorOutcome.Done(
            GameWorldEngine.PlatformLoopExtensionPreview(
                cost = Money(if (overflow) Long.MAX_VALUE else total),
                platforms = shift.growing.size,
                movesTurnouts = true,
            ),
        )
    }

    /** Ground points touched by `extendPlatformLoop` (`GameWorld.platformLoopExtensionGround`, decision 691). */
    fun platformLoopExtensionGround(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        toStart: Long,
        end: Long,
    ): List<CatalogPlanPoint> {
        val shift = (loopShift(world, stationId, edge, start, toStart, end) as? GameErrorOutcome.Done)?.value
            ?: return emptyList()
        val points = mutableListOf<CatalogPlanPoint>()
        val throat = shift.throat
        val ends = listOf(
            Quad(throat.main.from, throat.outerNear, shift.near, true),
            Quad(throat.main.to, throat.outerFar, shift.far, false),
        )
        for (item in ends) {
            if (item.distance <= 0L) continue
            val here = world.network.node(item.turnout)?.position?.plan ?: continue
            var along = 0L
            while (true) {
                along = minOf(item.distance, along + GameEconConstructionCosts.TRACK_PRICING_LENGTH / 2L)
                val there = slid(world, item.turnout, item.outer, along)?.plan ?: break
                val way = WorldCoordPlanPoints.vector(there, here)
                for (loop in throat.loops) {
                    val beside = world.network.node(if (item.near) loop.start else loop.end)?.position?.plan ?: continue
                    val moved = CatalogPlanPoint(beside.x + way.dx, beside.y + way.dy)
                    points.add(moved)
                    points.add(CatalogPlanPoint((moved.x + there.x) / 2L, (moved.y + there.y) / 2L))
                }
                if (along == item.distance) break
            }
        }
        return points
    }

    private data class Quad(
        val turnout: TrackNodeID,
        val outer: RailwayNetworkEngine.TrackEdge,
        val distance: Long,
        val near: Boolean,
    )

    private fun lengthen(
        world: GameWorldEngine.GameWorld,
        growing: List<GrowingPlatform>,
        ops: GameWorldEngine.ExternalOps,
    ): GameErrorOutcome<Unit> {
        for (longer in growing) {
            val p = longer.platform
            val res = extendTrackPlatform(
                world = world,
                stationId = StationID(p.station),
                edge = p.edge,
                start = p.start,
                toStart = p.start - longer.before,
                end = p.end + longer.after,
                ops = ops,
            )
            if (res is GameErrorOutcome.Refused) return res
        }
        return GameErrorOutcome.Done(Unit)
    }

    /** Lengthens station platforms, sliding turnouts out when needed (`GameWorld.extendPlatformLoop`, decision 691). */
    fun extendPlatformLoop(
        world: GameWorldEngine.GameWorld,
        stationId: StationID,
        edge: TrackEdgeID,
        start: Long,
        toStart: Long,
        end: Long,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val shift = when (val s = loopShift(world, stationId, edge, start, toStart, end)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        if (shift.near <= 0L && shift.far <= 0L) {
            val after = world.deepCopy()
            val res = lengthen(after, shift.growing, ops)
            if (res is GameErrorOutcome.Refused) return res
            world.assignFrom(after)
            return GameErrorOutcome.Done(Unit)
        }
        val plan = when (val p = loopExtensionPlan(world, shift)) {
            is GameErrorOutcome.Done -> p.value
            is GameErrorOutcome.Refused -> return p
        }
        val edges = shift.throat.edges.toHashSet()
        val nodes = shift.throat.nodes
        val ends = mutableListOf<Pair<Int, Long>>()
        for ((index, train) in world.trains.withIndex()) {
            val pos = train.position ?: continue
            val holds = pos.traversal.edge in edges ||
                train.trailEdges.any { it in edges } ||
                train.reservation.any { res -> edges.any { RouteResourcesEngine.isSpanOf(res, it) } } ||
                (
                    world.isTrafficControlEnabled &&
                        RouteNeedsEngine.held(world.network, train).any { res ->
                            edges.any { RouteResourcesEngine.isSpanOf(res, it) } ||
                                nodes.any { RouteResourcesEngine.isWithinJunctionZone(world.network, res, it) }
                        }
                    )
            if (holds) return GameErrorOutcome.Refused(GameError.TrackReserved(train.id.rawValue))
            val pathEnd = train.movement.end ?: continue
            val last = train.movement.remainingEdges.lastOrNull() ?: continue
            val grown = plan.grown[last] ?: continue
            if (grown.from == 0L && grown.to == 0L) continue
            var node = world.network.edge(pos.traversal.edge)?.end(pos.traversal.direction)
            var forward: Boolean? = null
            for (eId in train.movement.remainingEdges) {
                val e = world.network.edge(eId)
                val here = node
                if (e == null || here == null || (e.from != here && e.to != here)) {
                    return GameErrorOutcome.Refused(GameError.TrackReserved(train.id.rawValue))
                }
                forward = e.from == here
                node = if (forward) e.to else e.from
            }
            val moved = pathEnd + if (forward == true) grown.from else grown.to
            val newLength = plan.network.edge(last)?.length
            if (newLength == null || moved <= 0L || moved >= newLength) {
                return GameErrorOutcome.Refused(GameError.TrackReserved(train.id.rawValue))
            }
            ends.add(index to moved)
        }
        checkFunds(world, plan.price, clearing = plan.cleared)?.let { return GameErrorOutcome.Refused(it) }
        when (val spent = world.economy.spend(plan.price)) {
            is GameEconSpendOutcome.Done -> world.economy = spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        val was = LinkedHashMap<TrackEdgeID, Long>()
        for (id in shift.throat.edges) {
            if (id !in was) world.network.edge(id)?.let { was[id] = it.length }
        }
        world.network = plan.network
        GameWorldFourTrackEngine.followGrownEdges(world, plan.grown, was)
        for ((old, new) in plan.replaced) {
            for (line in world.lines) {
                line.routePreferences = line.routePreferences.map { it.replacing(old, new) }
                for (pattern in line.patterns) {
                    pattern.routePreferences = pattern.routePreferences.map { it.replacing(old, new) }
                }
            }
        }
        for ((index, movedEnd) in ends) {
            val t = world.trains[index]
            world.trains[index] = t.copy(movement = t.movement.copy(end = movedEnd))
        }
        for ((edgeNumber, cost) in plan.prices) {
            GameWorldEngine.extendTrackAsset(world, edgeNumber, cost)
            GameWorldEngine.recordMisbuildPayment(world, MisbuildRefundLedger.Kind.TRACK, edgeNumber, cost)
        }
        ops.clearPlacedBuildings(world, plan.cleared)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    // endregion

    // region Station commands

    /** Builds a station at [point] (`GameWorld.buildStation(named:at:)`). */
    fun buildStation(
        world: GameWorldEngine.GameWorld,
        name: String,
        at: CatalogPlanPoint,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Station> {
        val station = when (val added = addStation(world, name, at, ops)) {
            is GameErrorOutcome.Done -> added.value
            is GameErrorOutcome.Refused -> return added
        }
        ops.refreshLandDemand(world)
        return GameErrorOutcome.Done(station)
    }

    /** Builds multiple stations atomically, refreshing land demand once (`GameWorld.buildStations(_:)`, decision 1919). */
    fun buildStations(
        world: GameWorldEngine.GameWorld,
        plans: List<Pair<String, CatalogPlanPoint>>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<List<Station>> {
        if (plans.isEmpty()) return GameErrorOutcome.Done(emptyList())
        val after = world.deepCopy()
        val built = ArrayList<Station>(plans.size)
        for ((name, point) in plans) {
            when (val added = addStation(after, name, point, ops)) {
                is GameErrorOutcome.Done -> built.add(added.value)
                is GameErrorOutcome.Refused -> return added
            }
        }
        ops.refreshLandDemand(after)
        world.assignFrom(after)
        return GameErrorOutcome.Done(built)
    }

    /** Internal station creation without refreshing land demand (`GameWorld.addStation(named:at:)`). */
    fun addStation(
        world: GameWorldEngine.GameWorld,
        name: String,
        at: CatalogPlanPoint,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Station> {
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        if (!WorldBoundsEngine.contains(world.bounds, at)) return GameErrorOutcome.Refused(GameError.OutOfBounds(at))
        if (!GameWorldEngine.ownsGround(world, at)) {
            return GameErrorOutcome.Refused(GameError.MapTileNotOwned(MapExpansion.tile(at)))
        }
        val row = LandEngine.cellIndex(at.y)
        val column = LandEngine.cellIndex(at.x)
        if (world.ground.isMapped && world.terrain.isWater(row, column)) {
            return GameErrorOutcome.Refused(GameError.OnWater(row, column))
        }
        val (id, nextId) = when (val alloc = GameWorldEngine.allocateID(world.nextStationID)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        val cleared = GameWorldEngine.placedBuildingsInTheWayOf(world, listOf(at))
        val price = world.chargedCosts.station
        checkFunds(world, price, clearing = cleared)?.let { return GameErrorOutcome.Refused(it) }
        when (val spent = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> world.economy = spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        ops.clearPlacedBuildings(world, cleared)

        val station = Station(id = StationID(id), name = name, point = at)
        world.nextStationID = nextId
        world.stations.add(station)
        GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.STATION, owner = id, cost = price)
        GameWorldEngine.recordMisbuildPayment(world, MisbuildRefundLedger.Kind.STATION, owner = id, paid = price)
        return GameErrorOutcome.Done(station)
    }

    /** Makes station [id] a depot or ordinary station (`GameWorld.setStationDepot(_:to:)`, decision 209). */
    fun setStationDepot(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        isDepot: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        if (world.stations[index].isDepot == isDepot) return GameErrorOutcome.Done(Unit)
        if (isDepot) {
            if (world.stations[index].isSignal) return GameErrorOutcome.Refused(GameError.StationIsSignal(id.rawValue))
            if (world.lines.any { id in it.stops }) return GameErrorOutcome.Refused(GameError.DepotIsLineStop(id.rawValue))
            if (world.stations[index].commerce != null) return GameErrorOutcome.Refused(GameError.StationHasCommerce(id.rawValue))
            if (world.stations[index].expansion != null) return GameErrorOutcome.Refused(GameError.StationIsExpanded(id.rawValue))
            if (world.underground[id] != null) return GameErrorOutcome.Refused(GameError.StationHasUnderground(id.rawValue))
            firstLineBlocked(world, index, ops)?.let {
                return GameErrorOutcome.Refused(GameError.DepotBlocksLine(it.rawValue))
            }
        } else {
            world.lines.firstOrNull { id in it.depots }?.let {
                return GameErrorOutcome.Refused(GameError.DepotInUse(it.id.rawValue))
            }
        }
        val updated = world.stations[index].copy(isDepot = isDepot)
        if (isDepot && updated.transferPoints > 0L) {
            world.stations[index] = updated.copy(transferPoints = 0L)
            world.clearPassengerPlan()
            ops.refreshLandDemand(world)
        } else {
            world.stations[index] = updated
            if (world.busRoutes.isNotEmpty() || world.cableways.isNotEmpty() || world.ferryRoutes.isNotEmpty()) {
                world.clearPassengerPlan()
                ops.refreshLandDemand(world)
            }
        }
        return GameErrorOutcome.Done(Unit)
    }

    private fun firstLineBlocked(
        world: GameWorldEngine.GameWorld,
        stationIndex: Int,
        ops: GameWorldEngine.ExternalOps,
    ): GameWorldEngine.LineID? {
        val near = GameWorldEngine.linesOnTrack(world, world.stations[stationIndex].id)
        if (near.isEmpty()) return null
        val changed = world.deepCopy()
        changed.stations[stationIndex] = changed.stations[stationIndex].copy(isDepot = true)
        return near.firstOrNull { line ->
            (0 until line.serviceCount).any { service ->
                !ops.hasLineJourney(changed, line, service) && ops.hasLineJourney(world, line, service)
            }
        }?.id
    }

    fun setStationCommerce(world: GameWorldEngine.GameWorld, level: StationCommerceLevel?, atIndex: Int) {
        world.stations[atIndex] = world.stations[atIndex].copy(commerce = level)
    }

    fun setStationExpansion(world: GameWorldEngine.GameWorld, expansion: StationExpansionTier?, atIndex: Int) {
        world.stations[atIndex] = world.stations[atIndex].copy(expansion = expansion)
    }

    fun setTransferPoints(world: GameWorldEngine.GameWorld, points: Long, atIndex: Int) {
        world.stations[atIndex] = world.stations[atIndex].copy(transferPoints = points)
    }

    /** Sets a line's single depot or none (`GameWorld.setLineDepot(_:to:)`). */
    fun setLineDepot(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        depot: StationID?,
    ): GameErrorOutcome<Unit> = setLineDepots(world, id, depot?.let { listOf(it) } ?: emptyList())

    /** Sets a line's depots (`GameWorld.setLineDepots(_:to:)`, decision 221). */
    fun setLineDepots(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        depots: List<StationID>,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        for ((position, depot) in depots.withIndex()) {
            if (depots.subList(0, position).contains(depot)) {
                return GameErrorOutcome.Refused(GameError.DepotListedTwice(depot.rawValue))
            }
            val station = GameWorldEngine.station(world, depot)
                ?: return GameErrorOutcome.Refused(GameError.UnknownStation(depot.rawValue))
            if (!station.isDepot) return GameErrorOutcome.Refused(GameError.NotADepot(depot.rawValue))
        }
        world.lines[index].depots = depots.toList()
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets station [id]'s operation mode (`GameWorld.setStationOperationMode(_:to:)`). */
    fun setStationOperationMode(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        mode: StationOperationMode,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        if (world.stations[index].operationMode == mode) return GameErrorOutcome.Done(Unit)
        if (world.stations[index].isSignal) return GameErrorOutcome.Refused(GameError.StationIsSignal(id.rawValue))
        changeOperationMode(world, index, mode, ops)
        return GameErrorOutcome.Done(Unit)
    }

    /** Makes station [id] a signal station or ordinary again (`GameWorld.setStationSignal(_:to:)`, decision 1153). */
    fun setStationSignal(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        isSignal: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        if (world.stations[index].isSignal == isSignal) return GameErrorOutcome.Done(Unit)
        if (isSignal) {
            if (world.stations[index].isDepot) return GameErrorOutcome.Refused(GameError.StationIsDepot(id.rawValue))
            if (world.stations[index].commerce != null) return GameErrorOutcome.Refused(GameError.StationHasCommerce(id.rawValue))
            if (world.stations[index].expansion != null) return GameErrorOutcome.Refused(GameError.StationIsExpanded(id.rawValue))
            if (world.underground[id] != null) return GameErrorOutcome.Refused(GameError.StationHasUnderground(id.rawValue))
            if (world.stations[index].transferPoints > 0L) {
                setTransferPoints(world, 0L, index)
                world.clearPassengerPlan()
            }
        }
        world.stations[index] = world.stations[index].copy(isSignal = isSignal)
        val mode = if (isSignal) StationOperationMode.CLOSED else StationOperationMode.NORMAL_FLOW
        if (world.stations[index].operationMode != mode) {
            changeOperationMode(world, index, mode, ops)
        } else {
            ops.refreshLandDemand(world)
        }
        return GameErrorOutcome.Done(Unit)
    }

    private fun changeOperationMode(
        world: GameWorldEngine.GameWorld,
        index: Int,
        mode: StationOperationMode,
        ops: GameWorldEngine.ExternalOps,
    ) {
        val id = world.stations[index].id
        world.stations[index] = world.stations[index].copy(operationMode = mode)
        if (mode == StationOperationMode.CLOSED) {
            ops.abandonPassengersWaitingAt(world, id)
        }
        ops.abandonUnservedPassengers(world)
        ops.refreshLandDemand(world)
    }

    /** Demolishes station [id] and cleans every reference (`GameWorld.removeStation(_:)`, decision 83). */
    fun removeStation(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val stationIndex = world.stations.indexOfFirst { it.id == id }
        if (stationIndex < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        val platforms = world.network.platforms.filter { it.station == id.rawValue }
        fun touches(group: BoardingEngine.RidingGroup): Boolean =
            group.origin == id.rawValue ||
                group.destination == id.rawValue ||
                (group.journey?.legs?.any { it.from == id.rawValue || it.to == id.rawValue } == true)
        val runLines = world.lines.filter { it.hasRuns && id in it.stops }.mapTo(HashSet()) { it.id }
        world.trains.firstOrNull { train ->
            (train.execution != null && train.timetable.any { it.station == id }) ||
                (train.execution != null && GameWorldEngine.assignedLine(world, train.id)?.let { it in runLines } == true) ||
                platforms.any { serviceNeeds(world, train, it) } ||
                world.riders.any { it.train == train.id.rawValue && it.groups.any(::touches) }
        }?.let { return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.id.rawValue)) }
        for (platform in platforms) {
            requireSpansUnheld(world, platform.edge, ops)?.let { return GameErrorOutcome.Refused(it) }
        }

        ops.abandonPassengersWaitingAt(world, id)
        for (i in world.passengers.indices) {
            val rec = world.passengers[i]
            if (rec.station == id.rawValue) continue
            val abandoned = rec.abandonGroups { it.journey?.origin != id.rawValue }.record
            val keptRemainders = abandoned.remainders.filterNot { it.destination == id.rawValue }
            world.passengers[i] = abandoned.with(remainders = keptRemainders)
        }
        world.passengers.removeAll { it.station == id.rawValue }
        forgetFreight(world, id)
        forgetAirportDepartures(world, id)
        world.passengerRouteBalances.removeAll { balance ->
            balance.origin == id.rawValue ||
                balance.destination == id.rawValue ||
                balance.journeys.any { j -> j.legs.any { it.from == id.rawValue || it.to == id.rawValue } }
        }

        for (i in world.network.platforms.indices.reversed()) {
            if (world.network.platforms[i].station == id.rawValue) world.network.removePlatform(i)
        }
        for (i in world.lines.indices.reversed()) {
            if (id !in world.lines[i].stops) continue
            val removed = world.lines[i].removingStation(id)
            if (removed == null) {
                val lineId = world.lines[i].id
                world.lineAccounts = LineAccountsEngine.removeLine(world.lineAccounts, lineId.rawValue)
                GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.ACQUIRED_LINE, lineId.rawValue)
                forgetAcquisition(world, lineId)
                world.lines.removeAt(i)
            } else {
                val (line, dropped) = removed
                world.lines[i] = line
                for (pattern in dropped.asReversed()) {
                    ops.reindexPassengerJourneys(world, line.id, pattern)
                }
            }
        }
        for (line in world.lines) {
            line.depots = line.depots.filterNot { it == id }
        }
        for (i in world.trains.indices) {
            val t = world.trains[i]
            if (t.execution == null && t.timetable.any { it.station == id }) {
                val newTimetable = t.timetable.filterNot { it.station == id }
                world.trains[i] = t.copy(
                    timetable = newTimetable,
                    timetablePeriod = if (newTimetable.isEmpty()) null else t.timetablePeriod,
                    trafficVisits = emptyList(),
                )
            } else {
                world.trains[i] = t.copy(trafficVisits = t.trafficVisits.filterNot { it.station == id.rawValue })
            }
        }
        val groupIdx = world.transferGroups.indexOfFirst { id.rawValue in it.stations }
        if (groupIdx >= 0) {
            val keptStations = world.transferGroups[groupIdx].stations.filterNot { it == id.rawValue }
            if (keptStations.size < 2) {
                world.transferGroups.removeAt(groupIdx)
            } else {
                world.transferGroups[groupIdx] = world.transferGroups[groupIdx].copy(stations = keptStations)
            }
        }
        world.demandEvents = world.demandEvents?.let { schedule ->
            schedule.copy(events = schedule.events.filterNot { it.station == id.rawValue })
        }
        world.townGrowth = world.townGrowth?.let { growth ->
            growth.copy(places = growth.places.filterNot { it.station == id.rawValue })
        }
        val closingBuses = world.busRoutes.filter { it.station == id }.mapTo(HashSet()) { it.id }
        world.busRoutes.removeAll { it.id in closingBuses }
        world.acquisitions.removeAll { it.busRoute?.let { r -> r in closingBuses } ?: false }
        for (i in world.cableways.indices) {
            if (world.cableways[i].transferStation == id) {
                world.cableways[i] = world.cableways[i].clearingTransfer()
            }
        }
        for (i in world.ferryRoutes.indices) {
            if (world.ferryRoutes[i].transferStation == id) {
                world.ferryRoutes[i] = world.ferryRoutes[i].clearingTransfer()
            }
        }
        world.stations.removeAt(stationIndex)
        GameWorldFourTrackEngine.pruneQuadTrackBindings(world)
        world.lineAccounts = LineAccountsEngine.removeStation(world.lineAccounts, id.rawValue)
        GameWorldEngine.demolishAsset(world, MisbuildRefundLedger.Kind.STATION, BuildingSaleAssetKind.STATION, id.rawValue)
        GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.STATION_COMMERCE, id.rawValue)
        GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.STATION_EXPANSION, id.rawValue)
        // Decision 1854: and what is under it.
        UndergroundLedgerEngine.forget(world, id)

        ops.abandonUnservedPassengers(world)
        ops.refreshLandDemand(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Renames station [id] (`GameWorld.renameStation(_:to:)`). */
    fun renameStation(world: GameWorldEngine.GameWorld, id: StationID, name: String): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        world.stations[index] = world.stations[index].copy(name = name)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets station [id]'s arrival chime (`GameWorld.setStationChime(_:to:)`, decision 866). */
    fun setStationChime(world: GameWorldEngine.GameWorld, id: StationID, chime: StationChime?): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        world.stations[index] = world.stations[index].copy(chime = chime)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets station [id]'s official departure melody, clearing any player melody (`GameWorld.setStationDepartureMelody`). */
    fun setStationDepartureMelody(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        melody: DepartureMelody?,
    ): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        world.stations[index] = world.stations[index].copy(departureMelody = melody, playerMelody = null)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets station [id]'s player melody, clearing any official melody (`GameWorld.setStationPlayerMelody`). */
    fun setStationPlayerMelody(
        world: GameWorldEngine.GameWorld,
        id: StationID,
        melody: Long?,
    ): GameErrorOutcome<Unit> {
        val index = world.stations.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownStation(id.rawValue))
        if (melody != null && world.playerMelodies.none { it.id == melody }) {
            return GameErrorOutcome.Refused(GameError.UnknownPlayerMelody(melody))
        }
        world.stations[index] = world.stations[index].copy(playerMelody = melody, departureMelody = null)
        return GameErrorOutcome.Done(Unit)
    }

    /** Clears all station/line references to deleted player melody [melodyId] (`GameWorld.stopPlaying(_:)`). */
    fun stopPlaying(world: GameWorldEngine.GameWorld, melodyId: Long) {
        for (i in world.stations.indices) {
            if (world.stations[i].playerMelody == melodyId) {
                world.stations[i] = world.stations[i].copy(playerMelody = null)
            }
        }
        val player = AssignedDepartureMelody.Player(melodyId)
        for (line in world.lines) {
            if (line.outboundMelody == player) line.outboundMelody = null
            if (line.inboundMelody == player) line.inboundMelody = null
        }
    }

    // endregion

    // region Train commands

    /** Purchases a new train of the era's default type (`GameWorld.purchaseTrain(named:)`). */
    fun purchaseTrain(world: GameWorldEngine.GameWorld, name: String): GameErrorOutcome<Train> =
        buyTrain(world, name, world.eraTrainType)

    /** Purchases a new train of [type] (`GameWorld.purchaseTrain(named:as:)`, decision 180). */
    fun purchaseTrain(world: GameWorldEngine.GameWorld, name: String, type: TrainType): GameErrorOutcome<Train> {
        val allowed = world.scenario?.scenario?.trainTypes
        if (allowed != null && type.toRollingStockType() !in allowed) {
            return GameErrorOutcome.Refused(GameError.TrainTypeUnavailable(type.rawValue))
        }
        return buyTrain(world, name, type)
    }

    private fun buyTrain(world: GameWorldEngine.GameWorld, name: String, type: TrainType?): GameErrorOutcome<Train> {
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        val (id, nextId) = when (val alloc = GameWorldEngine.allocateID(world.nextTrainID)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        val price = GameWorldEngine.purchaseCost(world, type, cars = 1)
        when (val spent = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> world.economy = spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        var train = Train(id = TrainID(id), name = name)
        if (type != null) {
            train = train.withType(type).copy(performance = type.performance ?: TrainPerformance.STANDARD)
        }
        train = train.copy(carPitch = TrainLengthEngine.carPitch(type?.toRollingStockType(), world.realCarLengths))
        world.nextTrainID = nextId
        world.trains.add(train)
        GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.TRAIN, owner = id, cost = price)
        return GameErrorOutcome.Done(train)
    }

    /** Places an unplaced train on the track (`GameWorld.placeTrain(_:at:)`). */
    fun placeTrain(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        position: TrainCorePosition,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (world.trains[index].position != null) return GameErrorOutcome.Refused(GameError.TrainAlreadyPlaced(id.rawValue))
        if (!GameWorldEngine.isOnTrack(world, position)) return GameErrorOutcome.Refused(GameError.InvalidTrainPosition)

        val current = world.trains[index]
        val length = current.length
        if (length != 0L && position.offset <= 0L) return GameErrorOutcome.Refused(GameError.InvalidTrainPosition)
        val trainsNet = GameWorldEngine.toRailwayTrainsNetwork(world.network)
        val trailLongs = trainsNet.trailBehind(
            GameWorldEngine.toInterlockingTraversal(position.traversal),
            offset = position.offset,
            length = length,
        ) ?: return GameErrorOutcome.Refused(GameError.InvalidTrainPosition)
        val trail = trailLongs.map(TrackEdgeID::edge)
        val candidate = current.copy(position = position, trailEdges = trail)
        val occupiedEdges = listOf(position.traversal.edge) + trail
        if (!candidate.climbsMountains && occupiedEdges.any { edgeId -> world.network.edge(edgeId)?.mountain == true }) {
            return GameErrorOutcome.Refused(GameError.TrainCannotClimb(id.rawValue))
        }
        if (!runsOver(world, candidate, occupiedEdges, ops)) {
            return GameErrorOutcome.Refused(GameError.TrainTrackMismatch(id.rawValue))
        }
        if (!fitsGaugeOver(world, candidate, occupiedEdges)) {
            return GameErrorOutcome.Refused(GameError.TrainGaugeMismatch(id.rawValue))
        }
        return admit(world, candidate, index, ops)
    }

    /** Sets how many cars an unplaced train has (`GameWorld.setTrainCars(_:to:)`). */
    fun setTrainCars(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        cars: Int,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (cars !in TrainLengthEngine.MINIMUM_CARS..TrainLengthEngine.MAXIMUM_CARS) {
            return GameErrorOutcome.Refused(GameError.InvalidTrainLength)
        }
        if (world.trains[index].position != null) {
            return GameErrorOutcome.Refused(GameError.TrainAlreadyPlaced(id.rawValue))
        }
        val added = (cars - world.trains[index].cars).toLong()
        if (added > 0L) {
            val carPrice = if (world.rollingStockEconomics) {
                GameWorldEngine.rollingStockPricing(world.trains[index].type).eachCar
            } else {
                world.economy.costs.car
            }
            val (plain, overflow) = multiplyReportingOverflow(carPrice.amount, added)
            if (overflow) {
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(Money(Long.MAX_VALUE), world.economy.balance))
            }
            val price = world.ruleModifiers.constructionCost(Money(plain)).amount
            if (price > 0L) {
                when (val spent = world.economy.spend(Money(price))) {
                    is GameEconSpendOutcome.Done -> world.economy = spent.economy
                    is GameEconSpendOutcome.InsufficientFunds ->
                        return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
                }
                GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.CARS, owner = id.rawValue, cars = added.toInt(), cost = Money(price))
            }
        } else if (added < 0L) {
            GameWorldEngine.removeCarAssets(world, trainOwner = id.rawValue, count = (-added).toInt())
        }
        world.trains[index] = world.trains[index].copy(cars = cars)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Changes an unplaced train's car type (`GameWorld.setTrainType(_:to:)`). */
    fun setTrainType(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        type: TrainType?,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (world.trains[index].position != null) {
            return GameErrorOutcome.Refused(GameError.TrainAlreadyPlaced(id.rawValue))
        }
        val allowed = world.scenario?.scenario?.trainTypes
        if (allowed != null && (type == null || type.toRollingStockType() !in allowed)) {
            return GameErrorOutcome.Refused(GameError.TrainTypeUnavailable(type?.rawValue))
        }
        val assigned = GameWorldEngine.assignedLine(world, id)?.let { GameWorldEngine.line(world, it) }
        if (!(type?.climbsMountains ?: false) && assigned != null && runsOnMountainTrack(world, assigned, ops)) {
            return GameErrorOutcome.Refused(GameError.TrainCannotClimb(id.rawValue))
        }
        val newSystem = type?.trackSystem ?: RollingStockTrackSystem.CONVENTIONAL
        if (newSystem != world.trains[index].trackSystem && assigned != null && !runsOnLine(world, type, assigned, ops)) {
            return GameErrorOutcome.Refused(GameError.TrainTrackMismatch(id.rawValue))
        }
        if (type?.gauge != world.trains[index].gauge && assigned != null && !fitsGaugeOnLine(world, type, assigned, ops)) {
            return GameErrorOutcome.Refused(GameError.TrainGaugeMismatch(id.rawValue))
        }
        if (world.rollingStockEconomics && world.trains[index].type != type) {
            val cars = world.trains[index].cars
            val price = GameWorldEngine.purchaseCost(world, type, cars)
            val tradeIn = GameWorldEngine.trainSaleQuote(world, id)
            val fee = GameWorldEngine.rollingStockRefitFee(price, tradeIn)
            if (!world.economy.canAfford(fee)) {
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(fee, world.economy.balance))
            }
            val owner = id.rawValue
            val proceeds = minOf(tradeIn, price)
            val trainPart = GameWorldEngine.rollingStockSalePrice(GameWorldEngine.bookValue(world, BuildingSaleAssetKind.TRAIN, owner))
            val trainShare = if (tradeIn > Money.ZERO) {
                WorldRuleModifiers.share(trainPart, numerator = proceeds.amount, denominator = tradeIn.amount)
            } else {
                Money.ZERO
            }
            GameWorldEngine.sellAsset(world, BuildingSaleAssetKind.TRAIN, owner, trainShare)
            GameWorldEngine.sellAsset(world, BuildingSaleAssetKind.CARS, owner, proceeds - trainShare)
            world.economy = world.economy.settled(Money(Math.negateExact(price.amount)))
            val firstCar = GameWorldEngine.purchaseCost(world, type, cars = 1)
            GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.TRAIN, owner = owner, cost = firstCar)
            if (cars > 1) {
                GameWorldEngine.acquireAsset(world, BuildingSaleAssetKind.CARS, owner = owner, cars = cars - 1, cost = price - firstCar)
            }
        }
        val updated = world.trains[index].withType(type).copy(
            carPitch = TrainLengthEngine.carPitch(type?.toRollingStockType(), world.realCarLengths),
        )
        world.trains[index] = updated
        return GameErrorOutcome.Done(Unit)
    }

    /** Turns real car lengths on or off (`GameWorld.setRealCarLengths(_:)`, decision 227). */
    fun setRealCarLengths(world: GameWorldEngine.GameWorld, enabled: Boolean) {
        world.realCarLengths = enabled
    }

    /** Sells an idle unplaced train (`GameWorld.sellTrain(_:)`, decision 180). */
    fun sellTrain(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (!GameWorldEngine.canSellTrain(world, id)) {
            return GameErrorOutcome.Refused(GameError.TrainInService(id.rawValue))
        }
        val owner = id.rawValue
        GameWorldEngine.sellAsset(
            world,
            BuildingSaleAssetKind.TRAIN,
            owner,
            GameWorldEngine.rollingStockSalePrice(GameWorldEngine.bookValue(world, BuildingSaleAssetKind.TRAIN, owner)),
        )
        GameWorldEngine.sellAsset(
            world,
            BuildingSaleAssetKind.CARS,
            owner,
            GameWorldEngine.rollingStockSalePrice(GameWorldEngine.bookValue(world, BuildingSaleAssetKind.CARS, owner)),
        )
        ops.abandonRiders(world, id)
        loseCargo(world, id)
        world.trains.removeAt(index)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Takes a placed train off the track (`GameWorld.unplaceTrain(_:)`). */
    fun unplaceTrain(world: GameWorldEngine.GameWorld, id: TrainID): GameErrorOutcome<Unit> {
        val (index, _) = when (val m = manuallyControlledTrain(world, id)) {
            is GameErrorOutcome.Done -> m.value
            is GameErrorOutcome.Refused -> return m
        }
        world.trains[index] = world.trains[index].copy(
            position = null,
            trafficVisits = emptyList(),
            movement = TrainCoreMovement.IDLE,
            trailEdges = emptyList(),
            reservation = emptyList(),
        )
        return GameErrorOutcome.Done(Unit)
    }

    /** Turns a placed train around where it stands (`GameWorld.reverseTrain(_:)`). */
    fun reverseTrain(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val (index, position) = when (val m = manuallyControlledTrain(world, id)) {
            is GameErrorOutcome.Done -> m.value
            is GameErrorOutcome.Refused -> return m
        }
        val current = world.trains[index]
        val trainsNet = GameWorldEngine.toRailwayTrainsNetwork(world.network)
        val reversed = trainsNet.reversed(
            EmptyRunPlatPlacement(
                position = EmptyRunPlatPosition(
                    traversal = GameWorldEngine.toInterlockingTraversal(position.traversal),
                    offset = position.offset,
                ),
                trailEdges = current.trailEdges.map { it.number },
                length = current.length,
            ),
        )
        val newPos = TrainCorePosition(
            traversal = GameWorldEngine.fromInterlockingTraversal(reversed.position.traversal),
            offset = reversed.position.offset,
        )
        val candidate = current.copy(
            position = newPos,
            trailEdges = reversed.trailEdges.map(TrackEdgeID::edge),
            movement = current.movement.copy(edges = emptyList(), cursor = 0, end = null),
        )
        return admit(world, candidate, index, ops)
    }

    /** Sets manual movement rate in world units per minute (`GameWorld.setTrainMovementRate(_:to:)`). */
    fun setTrainMovementRate(world: GameWorldEngine.GameWorld, id: TrainID, rate: Long): GameErrorOutcome<Unit> {
        val (index, _) = when (val p = placedTrain(world, id)) {
            is GameErrorOutcome.Done -> p.value
            is GameErrorOutcome.Refused -> return p
        }
        if (rate < 0L) return GameErrorOutcome.Refused(GameError.InvalidMovementRate)
        val t = world.trains[index]
        world.trains[index] = t.copy(movement = t.movement.copy(rate = rate))
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets manual movement rate from train's topSpeed km/h (`GameWorld.useTrainPerformanceForMovement(_:)`). */
    fun useTrainPerformanceForMovement(world: GameWorldEngine.GameWorld, id: TrainID): GameErrorOutcome<Unit> {
        val (index, _) = when (val p = placedTrain(world, id)) {
            is GameErrorOutcome.Done -> p.value
            is GameErrorOutcome.Refused -> return p
        }
        val speed = world.trains[index].performance.topSpeed
        val minutesPerHour = GameTime.SECONDS_PER_HOUR / GameTime.SECONDS_PER_MINUTE
        val rate = speed * WorldCoordinate.UNITS_PER_METRE * 1_000L / minutesPerHour
        val t = world.trains[index]
        world.trains[index] = t.copy(movement = t.movement.copy(rate = rate))
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets train's running performance (`GameWorld.setTrainPerformance(_:to:)`). */
    fun setTrainPerformance(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        performance: TrainPerformance,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (world.trains[index].execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(id.rawValue))
        }
        if (!performance.isValid) return GameErrorOutcome.Refused(GameError.InvalidTrainPerformance)
        world.trains[index] = world.trains[index].copy(performance = performance)
        return GameErrorOutcome.Done(Unit)
    }

    /** Restores train's type factory performance (`GameWorld.restoreTrainFactoryPerformance(_:)`, decision 961). */
    fun restoreTrainFactoryPerformance(world: GameWorldEngine.GameWorld, id: TrainID): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val factory = world.trains[index].factoryPerformance ?: return GameErrorOutcome.Done(Unit)
        if (world.trains[index].performance == factory) return GameErrorOutcome.Done(Unit)
        if (world.trains[index].execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(id.rawValue))
        }
        world.trains[index] = world.trains[index].copy(performance = factory)
        return GameErrorOutcome.Done(Unit)
    }

    /** Replaces a placed train's explicit continuation path (`GameWorld.setTrainContinuation(_:along:stoppingAt:)`). */
    fun setTrainContinuation(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        traversals: List<TrackTraversal>,
        stoppingAt: Long? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val (index, position) = when (val m = manuallyControlledTrain(world, id)) {
            is GameErrorOutcome.Done -> m.value
            is GameErrorOutcome.Refused -> return m
        }
        var arrival = position.traversal
        for (next in traversals) {
            if (next !in world.network.transitions(arrival)) {
                return GameErrorOutcome.Refused(GameError.InvalidContinuation)
            }
            arrival = next
        }
        if (stoppingAt != null) {
            val edgeLength = world.network.edge(arrival.edge)!!.length
            val minEnd = if (traversals.isEmpty()) position.offset else 1L
            if (stoppingAt >= edgeLength || stoppingAt < minEnd) {
                return GameErrorOutcome.Refused(GameError.InvalidContinuation)
            }
        }
        val current = world.trains[index]
        if (!current.climbsMountains && traversals.any { world.network.edge(it.edge)?.mountain == true }) {
            return GameErrorOutcome.Refused(GameError.TrainCannotClimb(id.rawValue))
        }
        val edgeIds = traversals.map { it.edge }
        if (!runsOver(world, current, edgeIds, ops)) {
            return GameErrorOutcome.Refused(GameError.TrainTrackMismatch(id.rawValue))
        }
        if (!fitsGaugeOver(world, current, edgeIds)) {
            return GameErrorOutcome.Refused(GameError.TrainGaugeMismatch(id.rawValue))
        }
        val candidate = current.copy(
            movement = current.movement.copy(
                edges = edgeIds,
                cursor = 0,
                end = stoppingAt,
            ),
        )
        return admit(world, candidate, index, ops)
    }

    /** Sets track closure and resets route caches (`GameWorld.setTrackClosure(_:_:)`). */
    fun setTrackClosure(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        closure: RailwayNetworkEngine.Closure,
    ) {
        world.network.setClosure(id, closure)
        world.clearRouteCaches()
    }

    private fun admit(
        world: GameWorldEngine.GameWorld,
        candidate: Train,
        index: Int,
        ops: GameWorldEngine.ExternalOps,
    ): GameErrorOutcome<Unit> {
        val closureWorld = GameWorldEngine.toTrackClosureWorld(world)
        TrackClosureEngine.closedTrack(
            world = closureWorld,
            candidate = GameWorldEngine.toTrackClosureTrain(candidate),
            current = GameWorldEngine.toTrackClosureTrain(world.trains[index]),
        )?.let { return GameErrorOutcome.Refused(GameError.TrackClosed(it.number)) }

        val rnWorld = GameWorldEngine.toRouteNeedsWorld(world)
        val rnOps = ops.routeNeedsOps(world)
        return when (val res = RouteNeedsEngine.reserving(rnWorld, candidate, following = false, ops = rnOps)) {
            is RouteNeedsEngine.Reserving.Granted -> {
                world.trains[index] = res.train
                GameErrorOutcome.Done(Unit)
            }
            is RouteNeedsEngine.Reserving.Held ->
                GameErrorOutcome.Refused(GameError.TrackReserved(res.by.rawValue))
        }
    }

    // endregion

    // region Traffic control & timetables

    /** Turns traffic control on or off (`GameWorld.setTrafficControl(_:)`). */
    fun setTrafficControl(
        world: GameWorldEngine.GameWorld,
        enabled: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (!enabled) {
            world.isTrafficControlEnabled = false
            for (i in world.trains.indices) {
                world.trains[i] = world.trains[i].copy(reservation = emptyList())
            }
            ops.abandonUnservedPassengers(world)
            return GameErrorOutcome.Done(Unit)
        }
        if (world.isTrafficControlEnabled) return GameErrorOutcome.Done(Unit)
        val needs = mutableListOf<Triple<Int, Set<TrackResource>, Boolean>>()
        for (i in world.trains.indices) {
            if (world.trains[i].position == null) continue
            val env = RouteNeedsEngine.routeEnvelope(world.network, world.trains[i])
            val earlier = needs.firstOrNull { RouteResourcesEngine.fouls(world.network, it.second, env.resources) }
            if (earlier != null) {
                return GameErrorOutcome.Refused(
                    GameError.TrainsShareTrack(world.trains[earlier.first].id.rawValue, world.trains[i].id.rawValue),
                )
            }
            needs.add(Triple(i, env.resources, env.moves))
        }
        world.isTrafficControlEnabled = true
        for ((idx, resources, moves) in needs) {
            if (moves) {
                world.trains[idx] = world.trains[idx].copy(reservation = resources.sorted())
            }
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Replaces a train's timetable (`GameWorld.setTrainTimetable(_:to:repeatingEvery:)`). */
    fun setTrainTimetable(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        stops: List<ScheduledStop>,
        repeatingEvery: Long? = null,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (GameWorldEngine.assignedLine(world, id) != null) {
            return GameErrorOutcome.Refused(GameError.TrainOnLine(id.rawValue))
        }
        if (world.trains[index].execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(id.rawValue))
        }
        if (!ScheduledStop.isTimetable(stops, period = repeatingEvery)) {
            return GameErrorOutcome.Refused(GameError.InvalidTimetable)
        }
        stops.firstOrNull { GameWorldEngine.station(world, it.station) == null }?.let {
            return GameErrorOutcome.Refused(GameError.UnknownStation(it.station.rawValue))
        }
        world.trains[index] = world.trains[index].copy(
            trafficVisits = emptyList(),
            timetable = stops.toList(),
            timetablePeriod = repeatingEvery,
        )
        return GameErrorOutcome.Done(Unit)
    }

    /** Starts running a train's timetable service (`GameWorld.startTrainService(_:)`). */
    fun startTrainService(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val train = world.trains[index]
        if (GameWorldEngine.assignedLine(world, id) != null) {
            return GameErrorOutcome.Refused(GameError.TrainOnLine(id.rawValue))
        }
        if (train.execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(id.rawValue))
        }
        val first = train.timetable.firstOrNull() ?: return GameErrorOutcome.Refused(GameError.NoTimetable(id.rawValue))
        if (train.position == null) return GameErrorOutcome.Refused(GameError.TrainNotPlaced(id.rawValue))
        if (!RouteFollowingEngine.isStopped(world.network, train, first.station)) {
            return GameErrorOutcome.Refused(GameError.TrainNotAtFirstStop(id.rawValue))
        }
        world.trains[index] = train.copy(
            trafficVisits = emptyList(),
            isStandingAside = false,
            execution = ServiceDwellExecution.WaitingAtStop(stop = 0, cycle = train.startingCycle(world.clock.now)),
            times = ServiceDwellTimes(arrival = world.clock.now),
        )
        ops.logArrival(world, index)
        return GameErrorOutcome.Done(Unit)
    }

    /** Stops a train's timetable service (`GameWorld.stopTrainService(_:)`). */
    fun stopTrainService(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (GameWorldEngine.assignedLine(world, id) != null) {
            return GameErrorOutcome.Refused(GameError.TrainOnLine(id.rawValue))
        }
        if (world.trains[index].execution == null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceNotActive(id.rawValue))
        }
        world.trains[index] = world.trains[index].copy(
            execution = null,
            isDeadheading = false,
            times = null,
            trafficVisits = emptyList(),
        )
        ops.abandonRiders(world, id)
        ops.interruptTrip(world, id)
        return GameErrorOutcome.Done(Unit)
    }

    // endregion

    // region Service line commands

    /** Creates a new service line (`GameWorld.createLine(named:stops:)`). */
    fun createLine(
        world: GameWorldEngine.GameWorld,
        name: String,
        stops: List<StationID>,
    ): GameErrorOutcome<GameWorldEngine.ServiceLine> {
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        requireLineStops(world, stops)?.let { return GameErrorOutcome.Refused(it) }
        val (id, nextId) = when (val alloc = GameWorldEngine.allocateID(world.nextLineID)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        val line = GameWorldEngine.ServiceLine(
            id = GameWorldEngine.LineID(id),
            name = name,
            stops = stops.toList(),
            performance = world.eraTrainType?.performance ?: TrainPerformance.STANDARD,
        )
        world.nextLineID = nextId
        world.lines.add(line)
        world.clearPassengerPlan()
        return GameErrorOutcome.Done(line)
    }

    /** Removes service line [id] (`GameWorld.removeLine(_:)`). */
    fun removeLine(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val wasHighSpeed = world.lines[index].isHighSpeed
        world.lines.removeAt(index)
        world.lineAccounts = LineAccountsEngine.removeLine(world.lineAccounts, id.rawValue)
        GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.ACQUIRED_LINE, id.rawValue)
        forgetAcquisition(world, id)
        ops.abandonUnservedPassengers(world)
        if (wasHighSpeed) ops.refreshLandDemand(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Replaces line [id]'s stops, remapping patterns and route preferences (`GameWorld.setLineStops(_:to:)`). */
    fun setLineStops(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        stops: List<StationID>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        requireLineStops(world, stops, ring = world.lines[index].isRing)?.let { return GameErrorOutcome.Refused(it) }
        val moved = GameWorldEngine.ServiceLine.stopIndices(from = world.lines[index].stops, to = stops)
        val changed = world.lines[index].deepCopy()
        changed.stops = stops.toList()
        for (p in changed.patterns.indices) {
            val calls = changed.patterns[p].calls.mapNotNull { moved[it] }.sorted()
            if (calls.size != changed.patterns[p].calls.size || !GameWorldEngine.LinePattern.isCallList(calls, stops.size)) {
                return GameErrorOutcome.Refused(GameError.InvalidLinePattern)
            }
            changed.patterns[p].calls = calls
        }
        changed.routePreferences = changed.movedRoutes(changed.routePreferences, service = 0, by = moved)
        for (p in changed.patterns.indices) {
            changed.patterns[p].routePreferences = changed.movedRoutes(changed.patterns[p].routePreferences, service = p + 1, by = moved)
        }
        if (world.lines[index].hasRuns) {
            world.lines[index].trains.firstOrNull { GameWorldEngine.train(world, it)?.execution != null }?.let {
                return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.rawValue))
            }
        }
        val target = world.lines[index]
        target.stops = stops.toList()
        target.patterns = changed.patterns
        target.routePreferences = changed.routePreferences
        val hadRuns = target.hasRuns
        target.runs = emptyList()
        target.runDays = emptyList()
        target.runHours = null
        if (hadRuns) {
            val order = target.routeOrder(service = 0)
            target.routePreferences = target.routePreferences.filter { target.isValidRoute(it, order) }
        }
        ops.abandonUnservedPassengers(world)
        if (target.isHighSpeed) ops.refreshLandDemand(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Reverses the order of line [id]'s stops (`GameWorld.reverseLineStops(_:)`, decisions 80, 134, 172, 309, 535). */
    fun reverseLineStops(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (!world.flexDispatch) {
            world.lines[index].assignedTrains.firstOrNull()?.let {
                return GameErrorOutcome.Refused(GameError.TrainOnLine(it.rawValue))
            }
        } else if (world.lines[index].isRing) {
            world.lines[index].trains.firstOrNull { GameWorldEngine.train(world, it)?.execution != null }?.let {
                return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.rawValue))
            }
        }
        val line = world.lines[index].deepCopy()
        val last = line.stops.size - 1
        fun reversed(routes: List<LineRoutePreferenceEngine.LineRoutePreference>) =
            routes.map { it.between(last - it.from, last - it.to) }
        line.stops = line.stops.asReversed()
        line.routePreferences = reversed(line.routePreferences)
        for (p in line.patterns.indices) {
            line.patterns[p].calls = line.patterns[p].calls.asReversed().map { last - it }
            line.patterns[p].routePreferences = reversed(line.patterns[p].routePreferences)
        }
        if (line.isRing) {
            val tmp = line.lastDispatch
            line.lastDispatch = line.outerLastDispatch
            line.outerLastDispatch = tmp
        } else if (line.dispatchPattern == DispatchPattern.FromBothEnds) {
            val tmp = line.lastDispatch
            line.lastDispatch = line.endLastDispatch
            line.endLastDispatch = tmp
        }
        val priorOutbound = line.outboundMelody
        line.outboundMelody = line.inboundMelody
        line.inboundMelody = priorOutbound
        line.runs = line.runs.map { run ->
            LineRunsEngine.LineRun(
                from = last - run.from,
                to = last - run.to,
                times = run.times,
                days = run.days,
                way = run.way?.let {
                    if (it == EmptyRunPlatRingDirection.INNER) EmptyRunPlatRingDirection.OUTER else EmptyRunPlatRingDirection.INNER
                },
                passes = run.passes.map { last - it },
                lane = run.lane,
            )
        }
        world.lines[index] = line
        for (i in world.passengers.indices) {
            world.passengers[i] = world.passengers[i].reverseDirections(id.rawValue)
        }
        for (i in world.riders.indices) {
            val r = world.riders[i]
            world.riders[i] = r.copy(
                groups = r.groups.map { g ->
                    BoardingEngine.RidingGroup(
                        origin = g.origin,
                        destination = g.destination,
                        count = g.count,
                        journey = g.journey?.reversingDirections(id.rawValue),
                    )
                },
            )
        }
        for (i in world.passengerRouteBalances.indices) {
            val b = world.passengerRouteBalances[i]
            world.passengerRouteBalances[i] = PaxJourneyRouteBalance(
                origin = b.origin,
                destination = b.destination,
                journeys = b.journeys.map { it.reversingDirections(id.rawValue) },
                weights = b.weights,
                balances = b.balances,
            )
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets real-timetable runs on line [id] (`GameWorld.setLineRuns(_:to:)`, decision 133). */
    fun setLineRuns(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        runs: List<LineRunsEngine.LineRun>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (!world.lines[index].canHave(runs)) return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
        world.lines[index].trains.firstOrNull { GameWorldEngine.train(world, it)?.execution != null }?.let {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(it.rawValue))
        }
        val line = world.lines[index]
        line.runs = runs.toList()
        line.runDays = List(runs.size) { null }
        val hours = line.runHours
        if (hours != null && runs.none { hours.contains(it) }) line.runHours = null
        val order = line.routeOrder(service = 0)
        line.routePreferences = line.routePreferences.filter { line.isValidRoute(it, order) }
        if (runs.isNotEmpty()) {
            line.dispatchPattern = DispatchPattern.Even
            line.endLastDispatch = null
            line.opensPair = false
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Removes specific runs from line [id] while preserving others (`GameWorld.removeLineRuns(_:at:)`, decision 1126). */
    fun removeLineRuns(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        indices: List<Int>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val removed = indices.toHashSet()
        val runs = world.lines[index].runs
        if (runs.isEmpty() || !removed.all { it in runs.indices } || removed.size >= runs.size) {
            return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
        }
        val days = world.lines[index].runDays
        val kept = runs.indices.filter { it !in removed }
        world.lines[index].runs = kept.map { runs[it] }
        world.lines[index].runDays = kept.map { if (it in days.indices) days[it] else null }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Restores runs back onto line [id] in departure order (`GameWorld.restoreLineRuns(_:adding:)`, decision 1350). */
    fun restoreLineRuns(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        added: List<LineRunsEngine.LineRun>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val runs = world.lines[index].runs.toMutableList()
        if (runs.isEmpty() || added.isEmpty() || !world.lines[index].canHave(runs + added)) {
            return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
        }
        val sent = world.lines[index].runDays
        val days = runs.indices.map { if (it in sent.indices) sent[it] else null }.toMutableList()
        val done = LineAcquisitionEngine.firstServiceDay(world.clock.now) - 1L
        for (run in added) {
            val leaves = run.times.firstOrNull()?.departure ?: 0L
            val at = runs.indexOfFirst { (it.times.firstOrNull()?.departure ?: 0L) > leaves }
                .let { if (it >= 0) it else runs.size }
            runs.add(at, run)
            days.add(at, if (done >= 0L) done else null)
        }
        world.lines[index].runs = runs
        world.lines[index].runDays = days
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Marks every run of line [lineIndex] done through [day] (`GameWorld.setRunsDone(ofLine:through:)`). */
    fun setRunsDone(world: GameWorldEngine.GameWorld, lineIndex: Int, through: Long?) {
        world.lines[lineIndex].runDays = List(world.lines[lineIndex].runs.size) { through }
    }

    /** Duplicates line [id] as a new line named [name] without trains (`GameWorld.duplicateLine(_:named:)`). */
    fun duplicateLine(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        name: String,
    ): GameErrorOutcome<GameWorldEngine.ServiceLine> {
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        val origIndex = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val original = world.lines[origIndex]
        val (newId, nextId) = when (val alloc = GameWorldEngine.allocateID(world.nextLineID)) {
            is GameErrorOutcome.Done -> alloc.value
            is GameErrorOutcome.Refused -> return alloc
        }
        val copy = GameWorldEngine.ServiceLine(
            id = GameWorldEngine.LineID(newId),
            name = name,
            stops = original.stops.toList(),
            routePreferences = original.routePreferences.toList(),
            performance = original.performance,
            window = original.window,
            trainsInService = original.trainsInService,
            targetHeadways = original.targetHeadways,
            depots = original.depots.toList(),
            dispatchPattern = original.dispatchPattern,
            patterns = original.patterns.map { p ->
                p.deepCopy().apply {
                    trains = emptyList()
                    lastDispatch = null
                }
            },
            isRing = original.isRing,
            color = original.color,
            code = original.code,
            dwellSeconds = original.dwellSeconds,
            isFreight = original.isFreight,
            keepsRight = original.keepsRight,
            runs = original.runs.toList(),
            runDays = List(original.runs.size) { null },
            runHours = original.runHours,
            outboundMelody = original.outboundMelody,
            inboundMelody = original.inboundMelody,
        )
        world.nextLineID = nextId
        world.lines.add(copy)
        world.clearPassengerPlan()
        return GameErrorOutcome.Done(copy)
    }

    /** Converts line [id] to or from a ring (`GameWorld.setLineRing(_:to:)`, decision 49). */
    fun setLineRing(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        isRing: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val line = world.lines[index]
        if (isRing) {
            if (!GameWorldEngine.ServiceLine.isRingStopList(line.stops)) {
                return GameErrorOutcome.Refused(GameError.InvalidLineStops)
            }
            if (line.patterns.isNotEmpty()) return GameErrorOutcome.Refused(GameError.InvalidLinePattern)
            if (!line.isRing && line.hasRuns) return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
            val c = line.trainsInService
            line.trainsInService = GameWorldEngine.TrainsInService(
                peak = GameWorldEngine.ServiceLine.paired(c.peak),
                offPeak = GameWorldEngine.ServiceLine.paired(c.offPeak),
                low = GameWorldEngine.ServiceLine.paired(c.low),
            )
            line.dispatchPattern = DispatchPattern.Even
            line.endLastDispatch = null
            line.opensPair = false
        } else {
            if (line.isRing && line.hasRuns) return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
            line.outerLastDispatch = null
        }
        if (line.isRing != isRing) line.routePreferences = emptyList()
        line.isRing = isRing
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Replaces route preferences for a line or pattern (`GameWorld.setLineRoutePreferences`). */
    fun setLineRoutePreferences(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
        pattern: Int? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        if (pattern != null && pattern !in world.lines[index].patterns.indices) {
            return GameErrorOutcome.Refused(GameError.UnknownLinePattern(pattern.toLong()))
        }
        val changed = world.lines[index].deepCopy()
        if (pattern != null) {
            changed.patterns[pattern].routePreferences = routes.toList()
        } else {
            changed.routePreferences = routes.toList()
        }
        if (!changed.validRoutePreferences) return GameErrorOutcome.Refused(GameError.InvalidLineRoutePreference)
        world.lines[index] = changed
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s planning performance (`GameWorld.setLinePerformance(_:to:)`). */
    fun setLinePerformance(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        performance: TrainPerformance,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (!performance.isValid) return GameErrorOutcome.Refused(GameError.InvalidTrainPerformance)
        val wasHighSpeed = world.lines[index].isHighSpeed
        world.lines[index].performance = performance
        ops.abandonUnservedPassengers(world)
        if (world.lines[index].isHighSpeed != wasHighSpeed) {
            world.clearPassengerPlan()
            ops.refreshLandDemand(world)
        }
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s intermediate dwell in seconds (`GameWorld.setLineDwell(_:seconds:)`, decision 207). */
    fun setLineDwell(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        seconds: Long?,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (seconds != null && seconds !in GameWorldEngine.LINE_DWELL_RANGE) {
            return GameErrorOutcome.Refused(GameError.InvalidLineDwell)
        }
        world.lines[index].dwellSeconds = seconds
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s dispatch pattern (`GameWorld.setLineDispatchPattern(_:to:)`, decision 309). */
    fun setLineDispatchPattern(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        pattern: DispatchPattern,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val line = world.lines[index]
        if (!pattern.isValid ||
            (pattern != DispatchPattern.Even && (line.isRing || line.hasRuns)) ||
            (pattern == DispatchPattern.FromBothEnds && !world.flexDispatch)
        ) {
            return GameErrorOutcome.Refused(GameError.InvalidDispatchPattern)
        }
        if (pattern == line.dispatchPattern) return GameErrorOutcome.Done(Unit)
        line.dispatchPattern = pattern
        line.endLastDispatch = null
        line.opensPair = false
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s service window (`GameWorld.setLineServiceWindow(_:to:)`). */
    fun setLineServiceWindow(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        window: GameWorldEngine.ServiceWindow,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (!window.isValid) return GameErrorOutcome.Refused(GameError.InvalidServiceWindow)
        world.lines[index].window = window
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets active run hours filter on line [id] (`GameWorld.setLineRunHours(_:to:)`, decision 1150). */
    fun setLineRunHours(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        hours: LineRunsEngine.LineRunHours?,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        if (hours == null) {
            world.lines[index].runHours = null
            ops.abandonUnservedPassengers(world)
            return GameErrorOutcome.Done(Unit)
        }
        if (!world.lines[index].hasRuns) return GameErrorOutcome.Refused(GameError.InvalidLineRuns)
        if (!hours.isValid || world.lines[index].runs.none { hours.contains(it) }) {
            return GameErrorOutcome.Refused(GameError.InvalidServiceWindow)
        }
        world.lines[index].runHours = hours
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets trains-in-service counts for a line or pattern (`GameWorld.setLineTrainsInService`). */
    fun setLineTrainsInService(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        trains: GameWorldEngine.TrainsInService,
        pattern: Int? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val (index, service) = when (val s = lineService(world, id, pattern)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        if (!trains.isValid) return GameErrorOutcome.Refused(GameError.InvalidTrainsInService)
        if (world.lines[index].isRing) {
            world.lines[index].trainsInService = GameWorldEngine.TrainsInService(
                peak = GameWorldEngine.ServiceLine.paired(trains.peak),
                offPeak = GameWorldEngine.ServiceLine.paired(trains.offPeak),
                low = GameWorldEngine.ServiceLine.paired(trains.low),
            )
        } else if (service == 0) {
            world.lines[index].trainsInService = trains
        } else {
            world.lines[index].patterns[service - 1].trainsInService = trains
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets world service day bands (`GameWorld.setServiceDay(_:)`). */
    fun setServiceDay(
        world: GameWorldEngine.GameWorld,
        day: GameWorldEngine.ServiceDay,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (!day.isValid) return GameErrorOutcome.Refused(GameError.InvalidServiceDay)
        world.serviceDay = day
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets target headways for a line or pattern (`GameWorld.setLineTargetHeadways`). */
    fun setLineTargetHeadways(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        headways: GameWorldEngine.TargetHeadways,
        pattern: Int? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val (index, service) = when (val s = lineService(world, id, pattern)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        if (!headways.isValid) return GameErrorOutcome.Refused(GameError.InvalidHeadway)
        if (service == 0) {
            world.lines[index].targetHeadways = headways
        } else {
            world.lines[index].patterns[service - 1].targetHeadways = headways
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Adds a pattern to line [id] (`GameWorld.addLinePattern(_:calling:)`). */
    fun addLinePattern(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        calls: List<Int>,
    ): GameErrorOutcome<Int> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val line = world.lines[index]
        if (line.isRing || line.hasRuns || !GameWorldEngine.LinePattern.isCallList(calls, line.stops.size)) {
            return GameErrorOutcome.Refused(GameError.InvalidLinePattern)
        }
        val updated = line.patterns.toMutableList()
        updated.add(GameWorldEngine.LinePattern(calls = calls.toList()))
        line.patterns = updated
        return GameErrorOutcome.Done(updated.size - 1)
    }

    /** Removes a pattern from line [id] (`GameWorld.removeLinePattern(_:at:)`). */
    fun removeLinePattern(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        pattern: Int,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val (index, service) = when (val s = lineService(world, id, pattern)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        val updated = world.lines[index].patterns.toMutableList()
        updated.removeAt(service - 1)
        world.lines[index].patterns = updated
        ops.reindexPassengerJourneys(world, id, pattern)
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Assigns train [trainId] to [lineId] or its [pattern] (`GameWorld.assignTrain(_:to:pattern:)`). */
    fun assignTrain(
        world: GameWorldEngine.GameWorld,
        trainId: TrainID,
        lineId: GameWorldEngine.LineID,
        pattern: Int? = null,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        val index = when (val idx = trainIndex(world, trainId)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val (target, service) = when (val s = lineService(world, lineId, pattern)) {
            is GameErrorOutcome.Done -> s.value
            is GameErrorOutcome.Refused -> return s
        }
        if (GameWorldEngine.assignedLine(world, trainId) != null) {
            return GameErrorOutcome.Refused(GameError.TrainOnLine(trainId.rawValue))
        }
        if (world.trains[index].execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(trainId.rawValue))
        }
        if (!world.trains[index].climbsMountains && runsOnMountainTrack(world, world.lines[target], ops)) {
            return GameErrorOutcome.Refused(GameError.TrainCannotClimb(trainId.rawValue))
        }
        if (!runsOnLine(world, world.trains[index].type, world.lines[target], ops)) {
            return GameErrorOutcome.Refused(GameError.TrainTrackMismatch(trainId.rawValue))
        }
        if (!fitsGaugeOnLine(world, world.trains[index].type, world.lines[target], ops)) {
            return GameErrorOutcome.Refused(GameError.TrainGaugeMismatch(trainId.rawValue))
        }
        if (service == 0) {
            val roster = world.lines[target].trains.toMutableList()
            val pos = roster.indexOfFirst { it > trainId }.let { if (it >= 0) it else roster.size }
            roster.add(pos, trainId)
            world.lines[target].trains = roster
        } else {
            val roster = world.lines[target].patterns[service - 1].trains.toMutableList()
            val pos = roster.indexOfFirst { it > trainId }.let { if (it >= 0) it else roster.size }
            roster.add(pos, trainId)
            world.lines[target].patterns[service - 1].trains = roster
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Takes train [trainId] off its line (`GameWorld.unassignTrain(_:)`). */
    fun unassignTrain(
        world: GameWorldEngine.GameWorld,
        trainId: TrainID,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        when (val idx = trainIndex(world, trainId)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val assigned = GameWorldEngine.assignedLine(world, trainId)
        val index = world.lines.indexOfFirst { it.id == assigned }
        if (index < 0) return GameErrorOutcome.Refused(GameError.TrainNotOnLine(trainId.rawValue))
        world.lines[index].trains = world.lines[index].trains.filterNot { it == trainId }
        for (p in world.lines[index].patterns) {
            p.trains = p.trains.filterNot { it == trainId }
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /**
     * Takes trains [trainIds] off their lines, checking waiting passengers and
     * stranded riders once at the end (`GameWorld.unassignTrains(_:)`, decision 2535).
     * Empty [trainIds] is a no-op. All or nothing on refusal.
     */
    fun unassignTrains(
        world: GameWorldEngine.GameWorld,
        trainIds: List<TrainID>,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (trainIds.isEmpty()) return GameErrorOutcome.Done(Unit)
        val lineIndexByTrain = HashMap<TrainID, Int>()
        for (index in world.lines.indices) {
            val line = world.lines[index]
            for (train in line.trains) {
                lineIndexByTrain[train] = index
            }
            for (pattern in line.patterns) {
                for (train in pattern.trains) {
                    lineIndexByTrain[train] = index
                }
            }
        }
        val affectedLines = HashMap<Int, HashSet<TrainID>>()
        val seen = HashSet<TrainID>(trainIds.size)
        for (id in trainIds) {
            when (val idx = trainIndex(world, id)) {
                is GameErrorOutcome.Done -> idx.value
                is GameErrorOutcome.Refused -> return idx
            }
            val lineIndex = lineIndexByTrain[id]
            if (lineIndex == null || !seen.add(id)) {
                return GameErrorOutcome.Refused(GameError.TrainNotOnLine(id.rawValue))
            }
            affectedLines.getOrPut(lineIndex) { HashSet() }.add(id)
        }
        for (lineIndex in world.lines.indices) {
            val removed = affectedLines[lineIndex] ?: continue
            val line = world.lines[lineIndex]
            line.trains = line.trains.filterNot { it in removed }
            for (p in line.patterns) {
                p.trains = p.trains.filterNot { it in removed }
            }
        }
        ops.abandonUnservedPassengers(world)
        return GameErrorOutcome.Done(Unit)
    }

    /** Unassigns non-climbing trains from lines running on mountain track (`GameWorld.releaseTrainsThatCannotClimb()`). */
    fun releaseTrainsThatCannotClimb(
        world: GameWorldEngine.GameWorld,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ) {
        if (world.network.edges.none { it.mountain }) return
        val climbers = world.trains.filter { it.climbsMountains }.mapTo(HashSet()) { it.id }
        for (line in world.lines) {
            val assigned = line.trains + line.patterns.flatMap { it.trains }
            if (assigned.none { it !in climbers } || !runsOnMountainTrack(world, line, ops)) continue
            line.trains = line.trains.filter { it in climbers }
            for (p in line.patterns) {
                p.trains = p.trains.filter { it in climbers }
            }
        }
    }

    /** Sets line [id]'s directional departure melody (`GameWorld.setLineDepartureMelody`, decision 1195). */
    fun setLineDepartureMelody(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        direction: GameWorldEngine.LineDirection,
        melody: AssignedDepartureMelody?,
    ): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        if (melody is AssignedDepartureMelody.Player && world.playerMelodies.none { it.id == melody.id }) {
            return GameErrorOutcome.Refused(GameError.UnknownPlayerMelody(melody.id))
        }
        when (direction) {
            GameWorldEngine.LineDirection.OUTBOUND -> world.lines[index].outboundMelody = melody
            GameWorldEngine.LineDirection.INBOUND -> world.lines[index].inboundMelody = melody
        }
        return GameErrorOutcome.Done(Unit)
    }

    /** Renames line [id] (`GameWorld.renameLine(_:to:)`). */
    fun renameLine(world: GameWorldEngine.GameWorld, id: GameWorldEngine.LineID, name: String): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        if (!GameWorldEngine.isValidName(name)) return GameErrorOutcome.Refused(GameError.InvalidName)
        world.lines[index].name = name
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s colour (`GameWorld.setLineColor(_:to:)`). */
    fun setLineColor(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        color: GameWorldEngine.LineColor?,
    ): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        world.lines[index].color = color
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s badge code (`GameWorld.setLineCode(_:to:)`, decision 216). */
    fun setLineCode(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        code: GameWorldEngine.LineCode?,
    ): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        world.lines[index].code = code
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s right-hand running flag (`GameWorld.setLineKeepsRight(_:to:)`, decision 564). */
    fun setLineKeepsRight(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        keepsRight: Boolean,
    ): GameErrorOutcome<Unit> {
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        world.lines[index].keepsRight = keepsRight
        return GameErrorOutcome.Done(Unit)
    }

    /** Sets line [id]'s freight flag (`GameWorld.setLineFreight(_:to:)`, decision 155). */
    fun setLineFreight(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        isFreight: Boolean,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameErrorOutcome<Unit> {
        if (isFreight && world.freight == null) return GameErrorOutcome.Refused(GameError.FreightNotEnabled)
        val index = world.lines.indexOfFirst { it.id == id }
        if (index < 0) return GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
        if (world.lines[index].isFreight == isFreight) return GameErrorOutcome.Done(Unit)
        world.lines[index].assignedTrains.firstOrNull()?.let {
            return GameErrorOutcome.Refused(GameError.TrainOnLine(it.rawValue))
        }
        val wasHighSpeed = world.lines[index].isHighSpeed
        world.lines[index].isFreight = isFreight
        world.clearPassengerPlan()
        ops.abandonUnservedPassengers(world)
        if (world.lines[index].isHighSpeed != wasHighSpeed) ops.refreshLandDemand(world)
        return GameErrorOutcome.Done(Unit)
    }

    // endregion

    // region Stage V3 traffic visit recording

    /** Records actual traffic visits needed by [plan] (`GameWorld.recordTrafficVisits(_:before:)`). */
    fun recordTrafficVisits(
        world: GameWorldEngine.GameWorld,
        plan: GameWorldEngine.TrafficPlan,
        before: List<Train>?,
    ) {
        if (plan.waits.isEmpty()) return
        val serviceIndexByTrain = HashMap<TrainID, Int>(plan.services.size)
        for (i in plan.services.indices) {
            serviceIndexByTrain[plan.services[i].train.id] = i
        }
        val waitsByTrain = HashMap<TrainID, MutableList<GameWorldEngine.ScheduledTrafficWait>>()
        for (w in plan.waits) {
            waitsByTrain.getOrPut(w.train) { mutableListOf() }.add(w)
            if (w.other != w.train) {
                waitsByTrain.getOrPut(w.other) { mutableListOf() }.add(w)
            }
        }
        val rnWorld = GameWorldEngine.toRouteNeedsWorld(world)
        for (index in world.trains.indices) {
            val train = world.trains[index]
            val serviceIdx = serviceIndexByTrain[train.id] ?: continue
            val trainWaits = waitsByTrain[train.id]
            val needed = if (trainWaits != null) {
                plan.services[serviceIdx].points.filter { p ->
                    trainWaits.any { w ->
                        w.station == p.station && (
                            (w.train == train.id && w.stop == p.stop && w.cycle == p.cycle) ||
                                (w.other == train.id && w.otherStop == p.stop && w.otherCycle == p.cycle)
                            )
                    }
                }
            } else {
                emptyList()
            }
            val visits = train.trafficVisits.toMutableList()
            if (needed.isNotEmpty()) {
                val old = if (before != null) {
                    if (index < before.size && before[index].id == train.id) {
                        before[index]
                    } else {
                        before.firstOrNull { it.id == train.id }
                    }
                } else {
                    null
                }
                var oldStretches: List<RouteResourcesEngine.TrackStretch>? = null
                var movedDistance: Long? = null
                for (point in needed) {
                    var arrival: GameTime? = null
                    var departure: GameTime? = null
                    val execution = train.execution
                    if (execution != null &&
                        execution.cycle == point.cycle &&
                        execution.stop == point.stop &&
                        RouteFollowingEngine.isStopped(world.network, train, point.station)
                    ) {
                        arrival = if (point.calls) train.times?.arrival else world.clock.now
                    }
                    val oldExec = old?.execution
                    if (old != null && oldExec != null) {
                        val fromStop = oldExec.stop
                        val belongs = oldExec.cycle == point.cycle &&
                            (fromStop == point.stop || (point.calls && fromStop + 1 == point.stop))
                        if (belongs) {
                            if (movedDistance == null) {
                                if (old.position == train.position && old.movement == train.movement) {
                                    movedDistance = 0L
                                } else {
                                    val stretches = RouteNeedsEngine.routeStretches(world.network, old).stretches
                                    oldStretches = stretches
                                    var oldLen = 0L
                                    for (s in stretches) {
                                        val (sum, ov) = addReportingOverflow(oldLen, s.to - s.from)
                                        oldLen = if (ov) Long.MAX_VALUE else sum
                                    }
                                    movedDistance = maxOf(0L, oldLen - RouteFollowingEngine.routeLength(rnWorld, train))
                                }
                            }
                            val moved = movedDistance
                            val stretches = oldStretches
                            if (moved > 0L && stretches != null) {
                                val stationBerths = RouteFollowingEngine.berths(world.network, point.station, train.length)
                                var distance = 0L
                                for (stretch in stretches) {
                                    for (berth in stationBerths) {
                                        if (berth.traversal != stretch.traversal) continue
                                        val reach = distance + berth.offset - stretch.from
                                        if (berth.offset >= stretch.from && berth.offset <= stretch.to && reach > 0L && reach <= moved) {
                                            arrival = world.clock.now
                                            if (!(RouteFollowingEngine.standingPoint(world.network, train) != null &&
                                                    RouteFollowingEngine.isStopped(world.network, train, point.station))
                                            ) {
                                                departure = world.clock.now
                                            }
                                        }
                                    }
                                    distance += stretch.to - stretch.from
                                }
                            }
                        }
                    }
                    val found = visits.indexOfFirst {
                        it.station == point.station.rawValue && it.stop == point.stop && it.cycle == point.cycle
                    }
                    if (found >= 0) {
                        if (departure != null) visits[found] = visits[found].copy(departure = departure)
                    } else if (arrival != null) {
                        visits.add(
                            HeadwayOvTrafficVisit(
                                station = point.station.rawValue,
                                stop = point.stop,
                                cycle = point.cycle,
                                arrival = arrival,
                                departure = departure,
                            ),
                        )
                    }
                }
            }
            if (visits.size > 1) {
                visits.sortWith(compareBy<HeadwayOvTrafficVisit> { it.cycle }.thenBy { it.stop }.thenBy { it.station })
            }
            if (visits.isNotEmpty()) {
                val latest = train.execution?.cycle ?: visits.last().cycle
                visits.removeAll { it.cycle < latest - 1L }
            }
            world.trains[index] = train.copy(trafficVisits = visits)
        }
    }

    /** Records actual departure on open visits for train [index] (`GameWorld.recordTrafficDeparture(_:)`). */
    fun recordTrafficDeparture(world: GameWorldEngine.GameWorld, index: Int) {
        val train = world.trains[index]
        val execution = train.execution ?: return
        var changed = false
        val updated = train.trafficVisits.map { visit ->
            if (visit.departure == null &&
                visit.cycle == execution.cycle &&
                visit.stop == execution.stop &&
                RouteFollowingEngine.isStopped(world.network, train, StationID(visit.station))
            ) {
                changed = true
                visit.copy(departure = world.clock.now)
            } else {
                visit
            }
        }
        if (changed) world.trains[index] = train.copy(trafficVisits = updated)
    }

    // endregion

    // region Internal validation & helper rules

    internal fun lineIndex(world: GameWorldEngine.GameWorld, id: GameWorldEngine.LineID): GameErrorOutcome<Int> {
        val index = world.lines.indexOfFirst { it.id == id }
        return if (index >= 0) GameErrorOutcome.Done(index) else GameErrorOutcome.Refused(GameError.UnknownLine(id.rawValue))
    }

    private fun lineService(
        world: GameWorldEngine.GameWorld,
        id: GameWorldEngine.LineID,
        pattern: Int?,
    ): GameErrorOutcome<Pair<Int, Int>> {
        val index = when (val idx = lineIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val service = world.lines[index].service(pattern)
            ?: return GameErrorOutcome.Refused(GameError.UnknownLinePattern((pattern ?: 0).toLong()))
        return GameErrorOutcome.Done(index to service)
    }

    private fun requireLineStops(
        world: GameWorldEngine.GameWorld,
        stops: List<StationID>,
        ring: Boolean = false,
    ): GameError? {
        val ok = if (ring) GameWorldEngine.ServiceLine.isRingStopList(stops) else GameWorldEngine.ServiceLine.isStopList(stops)
        if (!ok) return GameError.InvalidLineStops
        stops.firstOrNull { GameWorldEngine.station(world, it) == null }?.let {
            return GameError.UnknownStation(it.rawValue)
        }
        stops.firstOrNull { GameWorldEngine.station(world, it)?.isDepot == true }?.let {
            return GameError.DepotIsLineStop(it.rawValue)
        }
        return null
    }

    private fun trainIndex(world: GameWorldEngine.GameWorld, id: TrainID): GameErrorOutcome<Int> {
        val index = GameWorldEngine.trainIndexFast(world, id)
        return if (index != null) GameErrorOutcome.Done(index) else GameErrorOutcome.Refused(GameError.UnknownTrain(id.rawValue))
    }

    private fun placedTrain(world: GameWorldEngine.GameWorld, id: TrainID): GameErrorOutcome<Pair<Int, TrainCorePosition>> {
        val index = when (val idx = trainIndex(world, id)) {
            is GameErrorOutcome.Done -> idx.value
            is GameErrorOutcome.Refused -> return idx
        }
        val pos = world.trains[index].position ?: return GameErrorOutcome.Refused(GameError.TrainNotPlaced(id.rawValue))
        return GameErrorOutcome.Done(index to pos)
    }

    private fun manuallyControlledTrain(
        world: GameWorldEngine.GameWorld,
        id: TrainID,
    ): GameErrorOutcome<Pair<Int, TrainCorePosition>> {
        val (index, pos) = when (val p = placedTrain(world, id)) {
            is GameErrorOutcome.Done -> p.value
            is GameErrorOutcome.Refused -> return p
        }
        if (world.trains[index].execution != null) {
            return GameErrorOutcome.Refused(GameError.TrainServiceActive(id.rawValue))
        }
        return GameErrorOutcome.Done(index to pos)
    }

    internal fun isAtPassingPlace(world: GameWorldEngine.GameWorld, train: Train): Boolean {
        val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return false
        if (RouteFollowingEngine.standingPoint(world.network, train) == null) return false
        return !RouteFollowingEngine.isStopped(world.network, train, train.timetable[exec.stop].station)
    }

    internal fun pathEndsAtBerth(world: GameWorldEngine.GameWorld, train: Train, stationId: StationID): Boolean {
        val pos = train.position ?: return false
        val remaining = train.movement.remainingEdges
        val lastEdge = remaining.lastOrNull() ?: pos.traversal.edge
        val length = world.network.edge(lastEdge)?.length ?: return false
        val end = train.movement.end ?: length
        val berths = RouteFollowingEngine.berths(world.network, stationId, train.length)
        var last: TrackTraversal? = pos.traversal
        for (edge in remaining) {
            last = last?.let { arrival -> world.network.transitions(arrival).firstOrNull { it.edge == edge } }
        }
        if (last == null) return berths.any { it.traversal.edge == lastEdge && it.offset == end }
        return RouteFollowingEngine.Berth(traversal = last, offset = end) in berths
    }

    private fun serviceNeeds(world: GameWorldEngine.GameWorld, train: Train, platform: TrackPlatform): Boolean {
        val exec = train.execution ?: return false
        val pos = train.position ?: return false
        val edge = world.network.edge(pos.traversal.edge) ?: return false
        val call = train.timetable[exec.stop].station
        val chainage = if (pos.traversal.direction == TrackEdgeDirection.FORWARD) pos.offset else edge.length - pos.offset
        val headOn = pos.traversal.edge == platform.edge && platform.start <= chainage && chainage <= platform.end
        return when (exec) {
            is ServiceDwellExecution.WaitingAtStop -> platform.station == call.rawValue && headOn
            is ServiceDwellExecution.TravellingToStop -> {
                if (isAtPassingPlace(world, train)) return headOn || platform.station == call.rawValue
                if ((train.movement.remainingEdges.lastOrNull() ?: pos.traversal.edge) != platform.edge) return false
                platform.station == call.rawValue ||
                    (!pathEndsAtBerth(world, train, call) && pathEndsAtBerth(world, train, StationID(platform.station)))
            }
        }
    }

    private fun requireSpansUnheld(
        world: GameWorldEngine.GameWorld,
        edge: TrackEdgeID,
        @Suppress("UNUSED_PARAMETER") ops: GameWorldEngine.ExternalOps,
    ): GameError? {
        if (!world.isTrafficControlEnabled) return null
        val holder = world.trains.firstOrNull { train ->
            RouteNeedsEngine.held(world.network, train).any { RouteResourcesEngine.isSpanOf(it, edge) }
        }
        return holder?.let { GameError.TrackReserved(it.id.rawValue) }
    }

    private fun firstTrainHolding(
        world: GameWorldEngine.GameWorld,
        within: List<TrackNodeID>,
        @Suppress("UNUSED_PARAMETER") ops: GameWorldEngine.ExternalOps,
    ): TrainID? = RouteResourcesEngine.firstTrainHolding(
        network = world.network,
        trains = world.trains,
        within = within,
    ) { train -> RouteNeedsEngine.held(world.network, train) }

    private fun checkFunds(world: GameWorldEngine.GameWorld, price: Money, clearing: List<PlacedBldg>): GameError? {
        val (total, overflow) = addReportingOverflow(price.amount, GameWorldEngine.clearingCost(world, clearing).amount)
        return if (!overflow && world.economy.canAfford(Money(total))) {
            null
        } else {
            GameError.InsufficientFunds(Money(if (overflow) Long.MAX_VALUE else total), world.economy.balance)
        }
    }

    private fun joinedGauge(world: GameWorldEngine.GameWorld, from: TrackNodeID, to: TrackNodeID, mountain: Boolean): TrackGauge {
        if (mountain) return TrackGauge.FOREST
        for (node in listOf(from, to)) {
            world.network.gauge(node)?.let { return it }
        }
        return TrackGauge.DEFAULT
    }

    private fun dropSpacedExemptions(network: RailwayNetworkEngine.RailwayNetwork) {
        if (network.spacingExemptions.isEmpty()) return
        val kept = GameWorldEngine.toSpacingNetwork(network).exemptionsStillTooClose()
        network.exemptFromSpacing(kept)
    }

    private fun splitAcquiredTrack(
        world: GameWorldEngine.GameWorld,
        id: TrackEdgeID,
        first: TrackEdgeID,
        second: TrackEdgeID,
    ) {
        val snap = LineAcquisitionEngine.WorldSnapshot(
            acquisitions = world.acquisitions,
            leftTrack = world.leftTrack,
            standingEdges = world.network.edges.mapTo(HashSet()) { it.id },
        )
        val updated = LineAcquisitionEngine.splitAcquiredTrack(snap, id, first, second)
        world.acquisitions = updated.acquisitions.toMutableList()
        world.leftTrack = updated.leftTrack.toMutableList()
    }

    private fun forgetAcquisition(world: GameWorldEngine.GameWorld, lineId: GameWorldEngine.LineID) {
        val snap = LineAcquisitionEngine.WorldSnapshot(
            acquisitions = world.acquisitions,
            leftTrack = world.leftTrack,
            standingEdges = world.network.edges.mapTo(HashSet()) { it.id },
        )
        val updated = LineAcquisitionEngine.forgetAcquisition(snap, lineId.rawValue)
        world.acquisitions = updated.acquisitions.toMutableList()
        world.leftTrack = updated.leftTrack.toMutableList()
    }

    private fun forgetFreight(world: GameWorldEngine.GameWorld, stationId: StationID) {
        val state = world.freight ?: return
        val updated = FreightEngine.forgetFreight(FreightEngine.World(freight = state), stationId.rawValue)
        world.freight = updated.freight
    }

    private fun loseCargo(world: GameWorldEngine.GameWorld, trainId: TrainID) {
        val state = world.freight ?: return
        val updated = FreightEngine.loseCargo(FreightEngine.World(freight = state), trainId.rawValue)
        world.freight = updated.freight
    }

    private fun forgetAirportDepartures(world: GameWorldEngine.GameWorld, stationId: StationID) {
        val depth = world.economyDepthState ?: return
        if (stationId.rawValue !in depth.airportDepartures) return
        val updated = LinkedHashMap(depth.airportDepartures)
        updated.remove(stationId.rawValue)
        world.economyDepthState = depth.copy(airportDepartures = updated)
    }

    private fun runsOnMountainTrack(
        world: GameWorldEngine.GameWorld,
        line: GameWorldEngine.ServiceLine,
        ops: GameWorldEngine.ExternalOps,
    ): Boolean {
        if (world.network.edges.none { it.mountain }) return false
        val directions = if (line.isRing) GameWorldEngine.RingDirection.entries else listOf(GameWorldEngine.RingDirection.INNER)
        for (service in 0 until line.serviceCount) {
            for (dir in directions) {
                val edges = ops.lineJourneyEdges(world, line, service, dir) ?: continue
                if (edges.any { world.network.edge(it)?.mountain == true }) return true
            }
        }
        return false
    }

    private fun trackKindsOf(
        world: GameWorldEngine.GameWorld,
        line: GameWorldEngine.ServiceLine,
        ops: GameWorldEngine.ExternalOps,
    ): Set<TrackKind> {
        val kinds = HashSet<TrackKind>()
        val directions = if (line.isRing) GameWorldEngine.RingDirection.entries else listOf(GameWorldEngine.RingDirection.INNER)
        for (service in 0 until line.serviceCount) {
            for (dir in directions) {
                val edges = ops.lineJourneyEdges(world, line, service, dir) ?: continue
                for (edgeId in edges) {
                    val e = world.network.edge(edgeId) ?: continue
                    val kind = when (e.system) {
                        TrackSystem.CONVENTIONAL -> if (e.mountain) TrackKind.MOUNTAIN else TrackKind.CONVENTIONAL
                        TrackSystem.STRADDLE -> TrackKind.STRADDLE
                        TrackSystem.MAGLEV -> TrackKind.MAGLEV
                        TrackSystem.SUSPENDED -> TrackKind.SUSPENDED
                    }
                    kinds.add(kind)
                }
            }
        }
        return kinds
    }

    private fun runsOnLine(
        world: GameWorldEngine.GameWorld,
        type: TrainType?,
        line: GameWorldEngine.ServiceLine,
        ops: GameWorldEngine.ExternalOps,
    ): Boolean {
        val system = GameWorldEngine.fromRollingStockTrackSystem(type?.trackSystem ?: RollingStockTrackSystem.CONVENTIONAL)
        val hasGuideways = world.network.edges.any { it.system.isGuideway }
        if (!system.isGuideway && !hasGuideways) return true
        val rsType = type?.toRollingStockType()
        return trackKindsOf(world, line, ops).all { kind ->
            kind == TrackKind.MOUNTAIN || TrackCompatibility.runs(rsType, kind)
        }
    }

    private fun runsOver(
        world: GameWorldEngine.GameWorld,
        train: Train,
        edges: List<TrackEdgeID>,
        ops: GameWorldEngine.ExternalOps,
    ): Boolean {
        val system = GameWorldEngine.fromRollingStockTrackSystem(train.trackSystem)
        val hasGuideways = world.network.edges.any { it.system.isGuideway }
        if (!system.isGuideway && !hasGuideways) return true
        val others = edges.mapNotNull { world.network.edge(it)?.system }.toHashSet()
        others.remove(system)
        if (others.isEmpty()) return true
        if (!system.isGuideway || others != setOf(TrackSystem.CONVENTIONAL)) return false
        val line = GameWorldEngine.assignedLine(world, train.id)?.let { GameWorldEngine.line(world, it) } ?: return false
        return TrackKind.CONVENTIONAL in trackKindsOf(world, line, ops)
    }

    private fun anyModelRunsEverywhere(world: GameWorldEngine.GameWorld): Boolean =
        world.network.edges.none { !it.system.isGuideway && it.gauge == TrackGauge.FOREST }

    private fun fitsGaugeOnLine(
        world: GameWorldEngine.GameWorld,
        type: TrainType?,
        line: GameWorldEngine.ServiceLine,
        ops: GameWorldEngine.ExternalOps,
    ): Boolean {
        if (type?.gauge == null && anyModelRunsEverywhere(world)) return true
        if (world.network.edges.none { !it.system.isGuideway && !TrackGaugeEngine.runs(type, it.gauge) }) return true
        val pieces = TrackPieces(GameWorldEngine.toTrackPiecesNetwork(world.network))
        val laid = pieces.gauges()
        val linePieces = pieces.pieces(TrackPiecesLine(stops = line.stops.map { it.rawValue }))
        if (linePieces.all { piece -> laid[piece]?.all { g -> TrackGaugeEngine.runs(type, TrackGauge.fromRollingStock(g)) } ?: true }) {
            return true
        }
        val gauges = HashSet<TrackGauge>()
        val directions = if (line.isRing) GameWorldEngine.RingDirection.entries else listOf(GameWorldEngine.RingDirection.INNER)
        for (service in 0 until line.serviceCount) {
            for (dir in directions) {
                val edges = ops.lineJourneyEdges(world, line, service, dir) ?: continue
                for (edgeId in edges) {
                    val e = world.network.edge(edgeId) ?: continue
                    if (!e.system.isGuideway) gauges.add(e.gauge)
                }
            }
        }
        return gauges.all { TrackGaugeEngine.runs(type, it) }
    }

    private fun fitsGaugeOver(world: GameWorldEngine.GameWorld, train: Train, edges: List<TrackEdgeID>): Boolean {
        if (train.gauge == null && anyModelRunsEverywhere(world)) return true
        return edges.all { id ->
            val edge = world.network.edge(id)
            edge == null || edge.system.isGuideway || TrackGaugeEngine.runs(train.type, edge.gauge)
        }
    }

    private fun absExact(v: Long): Long = if (v < 0L) Math.negateExact(v) else v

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

    // endregion
}
