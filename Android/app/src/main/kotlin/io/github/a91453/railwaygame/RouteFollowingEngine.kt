package io.github.a91453.railwaygame

/*
 * Decision 2193 (Android 1:1 port of Phase 4.6 Stage T / Stage U2,
 * ARCHITECTURE decisions 32, 56, 212, 294, 527, 605, 636, 910, 1038, 1170,
 * 1199, 1207 and 1626): following movement authority, envelope construction,
 * reservation extension, leading-train checks, depot-lead holds, station
 * clearing, and arrival stopping rules of
 * `Sources/GameCore/Railway/RouteFollowing.swift`, rule for rule.
 *
 * All new types are nested inside [RouteFollowingEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

internal object RouteFollowingEngine {
    // region Constants

    /**
     * How far short of the track the trains ahead hold a following train's
     * authority ends: 25,600 units / 400 m (`GameWorld.followingGap`, Stage U2).
     */
    const val FOLLOWING_GAP: Long = 25_600L

    /** Station throat reach used by [oneWayToBlock]: 64,000 units / 1 km (`GameWorld.throatReach`). */
    const val THROAT_REACH: Long = 64_000L

    /** Lookahead window for incoming depot runs: 2 hours (`GameWorld.runDepotLookahead`). */
    const val RUN_DEPOT_LOOKAHEAD: Long = 2L * GameTime.SECONDS_PER_HOUR

    /** Latest dispatch offset after scheduled departure: 30 minutes (`LineRun.latestDispatch`). */
    const val LATEST_DISPATCH: Long = 30L * GameTime.SECONDS_PER_MINUTE

    /** Search reach for [isOnlyWay]: 8 km in world units (`8_000 * WorldCoordinate.unitsPerMetre`). */
    const val ONLY_WAY_REACH: Long = 8_000L * WorldCoordinate.UNITS_PER_METRE

    /** Block section length: 96,000 units / 1.5 km (`GameWorld.blockLength`, decision 212). */
    const val BLOCK_LENGTH: Long = 96_000L

    // endregion

    // region Value types

    /**
     * Precomputed route stretches, cumulative saturating distances, and base
     * body+fouling resources of a train (`GameWorld.AuthorityEnvelopes`).
     */
    data class AuthorityEnvelopes(
        val stretches: List<RouteResourcesEngine.TrackStretch>,
        val ends: List<Long>,
        val base: List<TrackResource>,
    ) {
        /** Length of the route (`AuthorityEnvelopes.length`). */
        val length: Long get() = ends.lastOrNull() ?: 0L
    }

    /** Stretch index and prefix part where an authority ends (`GameWorld.authorityEnd(_:to:)`). */
    data class AuthorityEnd(
        val index: Int,
        val part: RouteResourcesEngine.TrackStretch,
    )

    /** A following train's movement authority (`GameWorld.authority(of:)`). */
    data class Authority(
        val left: Long,
        val envelopes: AuthorityEnvelopes,
    )

    /** Pair of predicates testing whether base resources / a stretch are clear (`clearOfBlocked`). */
    data class ClearPredicates(
        val base: (List<TrackResource>) -> Boolean,
        val stretch: (RouteResourcesEngine.TrackStretch) -> Boolean,
    )

    /** Track occupied and fouled where a train stops at the end of its route (`GameWorld.Stopping`). */
    data class Stopping(
        val occupied: List<TrackResource>,
        val fouling: List<TrackResource>,
    ) {
        /** Whether any occupied or fouled resource lies on [route] (`Stopping.isOn(_:)`). */
        fun isOn(route: RouteResourcesEngine.TrackCover): Boolean =
            occupied.any { it in route } || fouling.any { it in route }
    }

    /** Result of advancing a train along its movement path (`GameWorld.travelling(_:distance:)`). */
    data class TravelResult(
        val position: TrainCorePosition,
        val cursor: Int,
    )

    /** Where a train stops for a platform (`GameWorld.Berth`). */
    data class Berth(
        val traversal: TrackTraversal,
        val offset: Long,
    )

    /** Unheld claim of a following train without block sections (`GameWorld.claim(of:)`). */
    data class FollowingClaim(
        val route: Set<TrackResource>,
        val waiting: Set<TrackResource>,
    )

    /** Minimal run descriptor read by depot-lead checks (`LineRun.passes`). */
    data class LineRunSummary(
        val passes: Set<Int> = emptySet(),
    )

    /** Minimal service line snapshot read by following / needs rules (`ServiceLine`). */
    data class ServiceLineSummary(
        val id: Long,
        val stops: List<StationID> = emptyList(),
        val isRing: Boolean = false,
        val trains: List<TrainID> = emptyList(),
        val depots: List<StationID> = emptyList(),
        val runs: List<LineRunSummary> = emptyList(),
    ) {
        val hasRuns: Boolean get() = runs.isNotEmpty()
    }

    // endregion

    // region Authority envelopes & reservation extension

    /** Track [train] needs to advance [distance] along its route (`GameWorld.authorityEnvelope(of:to:)`). */
    fun authorityEnvelope(
        world: RouteNeedsEngine.World,
        train: Train,
        distance: Long,
    ): Set<TrackResource> = authorityEnvelope(world.network, authorityEnvelopes(world, train), distance)

    /** Precomputes [AuthorityEnvelopes] for [train] (`GameWorld.authorityEnvelopes(of:)`). */
    fun authorityEnvelopes(
        world: RouteNeedsEngine.World,
        train: Train,
    ): AuthorityEnvelopes = authorityEnvelopes(world, train, RouteNeedsEngine.routeStretches(world.network, train).stretches)

    /** Precomputes [AuthorityEnvelopes] with [stretches] already computed (`GameWorld.authorityEnvelopes(of:along:)`). */
    fun authorityEnvelopes(
        world: RouteNeedsEngine.World,
        train: Train,
        stretches: List<RouteResourcesEngine.TrackStretch>,
    ): AuthorityEnvelopes {
        val body = RouteNeedsEngine.bodyStretches(world.network, train)
        val base = RouteResourcesEngine.resources(world.network, body) +
            RouteResourcesEngine.foulingNodes(world.network, body)
        val ends = ArrayList<Long>(stretches.size)
        var end = 0L
        for (stretch in stretches) {
            val delta = Math.subtractExact(stretch.to, stretch.from)
            val sum = end + delta
            val overflow = ((end xor sum) and (delta xor sum)) < 0L
            end = if (overflow) Long.MAX_VALUE else sum
            ends.add(end)
        }
        return AuthorityEnvelopes(stretches = stretches, ends = ends, base = base)
    }

    /**
     * The stretch [envelopes] ends in at [distance] and how far into it
     * (`GameWorld.authorityEnd(_:to:)`). Precondition: `envelopes.stretches` is non-empty.
     */
    fun authorityEnd(envelopes: AuthorityEnvelopes, distance: Long): AuthorityEnd {
        require(envelopes.stretches.isNotEmpty()) { "authorityEnd requires at least one stretch" }
        val found = envelopes.ends.indexOfFirst { distance <= it }
        val index = if (found >= 0) found else envelopes.stretches.size - 1
        val stretch = envelopes.stretches[index]
        val start = if (index == 0) 0L else envelopes.ends[index - 1]
        val length = minOf(
            Math.subtractExact(stretch.to, stretch.from),
            maxOf(Math.subtractExact(distance, start), 0L),
        )
        return AuthorityEnd(
            index = index,
            part = RouteResourcesEngine.TrackStretch(
                traversal = stretch.traversal,
                from = stretch.from,
                to = Math.addExact(stretch.from, length),
            ),
        )
    }

    /** Track covered by [envelopes] up to [distance] (`GameWorld.authorityEnvelope(_:to:)`). */
    fun authorityEnvelope(
        network: RailwayNetworkEngine.RailwayNetwork,
        envelopes: AuthorityEnvelopes,
        distance: Long,
    ): Set<TrackResource> {
        val resources = LinkedHashSet(envelopes.base)
        if (envelopes.stretches.isEmpty()) return resources
        val end = authorityEnd(envelopes, distance)
        val stretches = ArrayList<RouteResourcesEngine.TrackStretch>(end.index + 1)
        for (i in 0 until end.index) stretches.add(envelopes.stretches[i])
        stretches.add(end.part)
        resources.addAll(RouteResourcesEngine.resources(network, stretches))
        resources.addAll(RouteResourcesEngine.foulingNodes(network, stretches))
        return resources
    }

    /**
     * Extends [reservation] with [envelopes] from [held] to [distance], in
     * strictly ascending resource order without repeats
     * (`GameWorld.reservation(_:extending:from:to:)`).
     */
    fun reservationExtending(
        network: RailwayNetworkEngine.RailwayNetwork,
        reservation: List<TrackResource>,
        envelopes: AuthorityEnvelopes,
        held: Long,
        distance: Long,
    ): List<TrackResource> {
        val ordered = reservation.zipWithNext().all { (a, b) -> a < b }
        if (!ordered || envelopes.stretches.isEmpty() || envelopes.length == Long.MAX_VALUE || held < 0L || held >= distance) {
            val combined = LinkedHashSet(reservation)
            combined.addAll(authorityEnvelope(network, envelopes, distance))
            return combined.sorted()
        }
        val first = authorityEnd(envelopes, held).index
        val end = authorityEnd(envelopes, distance)
        val pieces = ArrayList<RouteResourcesEngine.TrackStretch>(end.index - first + 1)
        for (index in first..end.index) {
            val stretch = if (index == end.index) end.part else envelopes.stretches[index]
            val start = if (index == 0) 0L else envelopes.ends[index - 1]
            val from = minOf(Math.addExact(stretch.from, maxOf(0L, Math.subtractExact(held, start))), stretch.to)
            pieces.add(RouteResourcesEngine.TrackStretch(traversal = stretch.traversal, from = from, to = stretch.to))
        }
        val addedSet = LinkedHashSet<TrackResource>(envelopes.base.size + pieces.size * 4)
        addedSet.addAll(envelopes.base)
        addedSet.addAll(RouteResourcesEngine.resources(network, pieces))
        addedSet.addAll(RouteResourcesEngine.foulingNodes(network, pieces))
        val added = addedSet.sorted()
        val merged = ArrayList<TrackResource>(reservation.size + added.size)
        var i = 0
        var j = 0
        while (i < reservation.size && j < added.size) {
            val cmp = reservation[i].compareTo(added[j])
            when {
                cmp < 0 -> {
                    merged.add(reservation[i])
                    i += 1
                }

                cmp > 0 -> {
                    merged.add(added[j])
                    j += 1
                }

                else -> {
                    merged.add(reservation[i])
                    i += 1
                    j += 1
                }
            }
        }
        while (i < reservation.size) {
            merged.add(reservation[i])
            i += 1
        }
        while (j < added.size) {
            merged.add(added[j])
            j += 1
        }
        return merged
    }

    /** Whether [envelopes] up to [distance] is clear (`GameWorld.isAuthority(_:to:clearBase:clear:)`). */
    fun isAuthority(
        envelopes: AuthorityEnvelopes,
        distance: Long,
        clearBase: Boolean,
        clear: (RouteResourcesEngine.TrackStretch) -> Boolean,
    ): Boolean {
        if (!clearBase || envelopes.stretches.isEmpty()) return clearBase
        val end = authorityEnd(envelopes, distance)
        for (i in 0 until end.index) {
            if (!clear(envelopes.stretches[i])) return false
        }
        return clear(end.part)
    }

    /** [isAuthority] knowing the first [leading] stretches are clear whole. */
    fun isAuthority(
        envelopes: AuthorityEnvelopes,
        distance: Long,
        clear: (RouteResourcesEngine.TrackStretch) -> Boolean,
        clearBase: Boolean,
        leading: Int,
    ): Boolean {
        if (!clearBase || envelopes.stretches.isEmpty()) return clearBase
        val end = authorityEnd(envelopes, distance)
        if (end.index > leading) return false
        return clear(end.part)
    }

    /** Longest distance from [low] to the route end whose envelope is clear (`longestAuthority`). */
    fun longestAuthority(
        envelopes: AuthorityEnvelopes,
        low: Long,
        clearBase: Boolean,
        clear: (RouteResourcesEngine.TrackStretch) -> Boolean,
    ): Long = longestAuthority(
        envelopes = envelopes,
        low = low,
        limit = null,
        clearBase = clearBase,
        startLeading = 0,
        clear = clear,
    )

    /**
     * Bounded [longestAuthority] starting whole-stretch scan at [startLeading]
     * (`GameWorld.longestAuthority(_:from:upTo:clearBase:startLeading:clear:)`,
     * decision 1199).
     */
    fun longestAuthority(
        envelopes: AuthorityEnvelopes,
        low: Long,
        limit: Long?,
        clearBase: Boolean,
        startLeading: Int,
        clear: (RouteResourcesEngine.TrackStretch) -> Boolean,
    ): Long {
        if (!clearBase) return low
        val maxHigh = if (limit != null) minOf(envelopes.length, limit) else envelopes.length
        if (low >= maxHigh || envelopes.stretches.isEmpty()) return low
        var leading = startLeading
        while (leading < envelopes.stretches.size) {
            if (leading > 0 && envelopes.ends[leading - 1] >= maxHigh) return maxHigh
            if (!clear(envelopes.stretches[leading])) break
            leading += 1
        }
        if (leading == envelopes.stretches.size) return maxHigh
        val stretchStart = if (leading == 0) 0L else envelopes.ends[leading - 1]
        if (stretchStart >= maxHigh) return maxHigh
        val stretchEnd = envelopes.ends[leading]
        var lower = maxOf(low, stretchStart)
        val upperCap = if (stretchEnd < Long.MAX_VALUE && stretchEnd > stretchStart) stretchEnd - 1L else stretchEnd
        var upper = minOf(maxHigh, upperCap)
        if (lower >= upper) return lower
        val stretch = envelopes.stretches[leading]
        val stretchLen = Math.subtractExact(stretch.to, stretch.from)
        while (lower < upper) {
            val middle = Math.addExact(lower, Math.addExact(Math.subtractExact(upper, lower), 1L) / 2L)
            val partLen = minOf(stretchLen, maxOf(Math.subtractExact(middle, stretchStart), 0L))
            val part = RouteResourcesEngine.TrackStretch(
                traversal = stretch.traversal,
                from = stretch.from,
                to = Math.addExact(stretch.from, partLen),
            )
            if (clear(part)) {
                lower = middle
            } else {
                upper = Math.subtractExact(middle, 1L)
            }
        }
        return lower
    }

    /** Whether [reservation] holds all resources and fouling nodes of [stretch] (`GameWorld.reserves(_:all:foulingEnds:)`). */
    fun reserves(
        network: RailwayNetworkEngine.RailwayNetwork,
        reservation: RouteNeedsEngine.ReservedTrack,
        stretch: RouteResourcesEngine.TrackStretch,
        foulingEnds: ByteArray? = null,
    ): Boolean {
        val id = stretch.traversal.edge
        val edgeIndex = network.edgeIndex(id) ?: return true
        val edge = network.edges[edgeIndex]
        val length = edge.length
        val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
        if (stretch.from == 0L && TrackResource.Node(if (forward) edge.from else edge.to) !in reservation) return false
        if (stretch.to == length && TrackResource.Node(if (forward) edge.to else edge.from) !in reservation) return false
        val low = if (forward) stretch.from else Math.subtractExact(length, stretch.to)
        val high = if (forward) stretch.to else Math.subtractExact(length, stretch.from)
        val hasTable = foulingEnds != null && foulingEnds.size == network.edges.size
        if (low < RailwayNetworkEngine.JUNCTION_ZONE) {
            val foulsFrom = if (hasTable) {
                (foulingEnds[edgeIndex].toInt() and 1) != 0
            } else {
                RouteResourcesEngine.isFoulingEnd(network, id, edge.from)
            }
            if (foulsFrom && TrackResource.Node(edge.from) !in reservation) return false
        }
        if (Math.subtractExact(length, high) < RailwayNetworkEngine.JUNCTION_ZONE) {
            val foulsTo = if (hasTable) {
                (foulingEnds[edgeIndex].toInt() and 2) != 0
            } else {
                RouteResourcesEngine.isFoulingEnd(network, id, edge.to)
            }
            if (foulsTo && TrackResource.Node(edge.to) !in reservation) return false
        }
        val spans = network.spans(of = id, length = length)
        return reservation.containsAll(spans, from = low, to = high, length = length)
    }

    /** Predicates testing base resources and single stretches against [blocked] (`GameWorld.clearOfBlocked(_:foulingEnds:)`). */
    fun clearOfBlocked(
        network: RailwayNetworkEngine.RailwayNetwork,
        blocked: RouteNeedsEngine.BlockedTrack,
        foulingEnds: ByteArray? = null,
    ): ClearPredicates = ClearPredicates(
        base = { resources -> !RouteResourcesEngine.fouls(network, resources) { it in blocked } },
        stretch = { stretch -> !blocked.blocks(stretch, network, foulingEnds) },
    )

    // endregion

    // region Movement authority queries

    /** Saturating route length of [train] (`GameWorld.routeLength(of:)`). */
    fun routeLength(world: RouteNeedsEngine.World, train: Train): Long {
        var left = 0L
        for (stretch in RouteNeedsEngine.routeStretches(world.network, train).stretches) {
            val delta = Math.subtractExact(stretch.to, stretch.from)
            val sum = left + delta
            val overflow = ((left xor sum) and (delta xor sum)) < 0L
            left = if (overflow) Long.MAX_VALUE else sum
        }
        return left
    }

    /** Remaining movement authority distance of [train], or `null` (`GameWorld.authorityLeft(of:)`). */
    fun authorityLeft(world: RouteNeedsEngine.World, train: Train): Long? = authority(world, train)?.left

    /** Movement authority and envelopes of a following train, or `null` (`GameWorld.authority(of:)`). */
    fun authority(world: RouteNeedsEngine.World, train: Train): Authority? {
        if (!world.isTrafficControlEnabled || train.reservation.isEmpty()) return null
        return authority(world, train, RouteNeedsEngine.ReservedTrack(train.reservation))
    }

    /** [authority] given a prebuilt [reserved] track (`GameWorld.authority(of:reserved:foulingEnds:)`). */
    fun authority(
        world: RouteNeedsEngine.World,
        train: Train,
        reserved: RouteNeedsEngine.ReservedTrack,
        foulingEnds: ByteArray? = null,
    ): Authority? {
        val route = RouteNeedsEngine.routeStretches(world.network, train)
        val last = route.stretches.lastOrNull() ?: return null
        if (reservesPoint(world.network, reserved, last.traversal, last.to) || !route.moves) return null
        val envelopes = authorityEnvelopes(world, train, route.stretches)
        val holdsBase = envelopes.base.all { it in reserved }
        val holds: (RouteResourcesEngine.TrackStretch) -> Boolean = { stretch ->
            reserves(world.network, reserved, stretch, foulingEnds)
        }
        var leading = 0
        if (holdsBase) {
            while (leading < envelopes.stretches.size && holds(envelopes.stretches[leading])) {
                leading += 1
            }
            if (leading == envelopes.stretches.size) return null
        }
        val left = longestAuthority(
            envelopes = envelopes,
            low = 0L,
            limit = null,
            clearBase = holdsBase,
            startLeading = leading,
            clear = holds,
        )
        return Authority(left = left, envelopes = envelopes)
    }

    private fun reservesPoint(
        network: RailwayNetworkEngine.RailwayNetwork,
        reservation: RouteNeedsEngine.ReservedTrack,
        traversal: TrackTraversal,
        point: Long,
    ): Boolean {
        val edge = network.endsOfEdge(traversal.edge) ?: return true
        val forward = traversal.direction == TrackEdgeDirection.FORWARD
        if (point == 0L && TrackResource.Node(if (forward) edge.from else edge.to) !in reservation) return false
        if (point == edge.length && TrackResource.Node(if (forward) edge.to else edge.from) !in reservation) return false
        val chainage = if (forward) point else Math.subtractExact(edge.length, point)
        if (chainage <= 0L || chainage >= edge.length) return true
        val spans = network.spans(of = traversal.edge, length = edge.length)
        var low = 0
        var high = spans.size
        while (low < high) {
            val mid = (low + high) ushr 1
            if (spans[mid].end < chainage) low = mid + 1 else high = mid
        }
        while (low < spans.size && spans[low].start <= chainage) {
            if (TrackResource.Span(spans[low]) !in reservation) return false
            low += 1
        }
        return true
    }

    /** Whether [train] follows another under traffic control (`GameWorld.isFollowing(_:)`). */
    fun isFollowing(world: RouteNeedsEngine.World, train: Train): Boolean = authorityLeft(world, train) != null

    /** Memoized [authority] (`GameWorld.authority(of:memo:)`). */
    fun authority(
        world: RouteNeedsEngine.World,
        train: Train,
        memo: RouteNeedsEngine.DirectionMemo,
    ): Authority? {
        if (!world.isTrafficControlEnabled || train.reservation.isEmpty()) return null
        val key = RouteNeedsEngine.AuthorityKey.of(train)
        memo.authorities[train.id]?.firstOrNull { it.key == key }?.let { return it.authority }
        val foulingEnds = RouteNeedsEngine.foulingEndsTable(world.network, memo.paths)
        val reserved = RouteNeedsEngine.reservedTrack(train, memo)
        val result = authority(world, train, reserved, foulingEnds)
        val known = memo.authorities.getOrPut(train.id) { mutableListOf() }
        known.add(0, RouteNeedsEngine.CachedAuthority(key, result))
        if (known.size > 4) known.removeAt(known.size - 1)
        return result
    }

    /** Memoized [isFollowing] (`GameWorld.isFollowing(_:memo:)`). */
    fun isFollowing(
        world: RouteNeedsEngine.World,
        train: Train,
        memo: RouteNeedsEngine.DirectionMemo,
    ): Boolean = authority(world, train, memo) != null

    /** Unheld route claim of a following train without block sections (`GameWorld.claim(of:)`). */
    fun claim(world: RouteNeedsEngine.World, train: Train): FollowingClaim? {
        if (world.blockSections || !isFollowing(world, train)) return null
        val route = RouteNeedsEngine.routeEnvelope(world.network, train).resources
        val waiting = LinkedHashSet(route)
        for (other in world.trains) {
            if (other.id != train.id && other.position != null) {
                waiting.removeAll(RouteNeedsEngine.held(world.network, other))
            }
        }
        return FollowingClaim(route = route, waiting = waiting)
    }

    // endregion

    // region Following authority, clearing station, depot lead, leading & stopping

    /**
     * Grants [candidate] partial following authority behind trains ahead, or
     * `null` if it may not follow (`GameWorld.followingAuthority(of:route:limit:envelopes:advancingBehindStanding:memo:)`).
     */
    fun followingAuthority(
        world: RouteNeedsEngine.World,
        candidate: Train,
        route: RouteResourcesEngine.TrackCover,
        limit: Long = Long.MAX_VALUE,
        precomputed: AuthorityEnvelopes? = null,
        advancingBehindStanding: Boolean = false,
        memo: RouteNeedsEngine.DirectionMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Train? {
        val holders = RouteNeedsEngine.trackHolders(world, memo, ops)
        val holding = holders.holding(route, except = candidate.id, fouling = true, network = world.network)
        val standingAt = mutableListOf<StationID>()
        for (place in world.trains.indices) {
            val other = world.trains[place]
            if (other.id == candidate.id || other.position == null) continue
            if (!holding[place] && !holderWaitedForBy(world.network, route, except = candidate.id, waitedForBy = other, holders = holders)) {
                continue
            }
            if (isLeading(world, other, onto = route, forFollower = candidate, memo = memo.paths, ops = ops)) continue
            val exec = other.execution
            if (!advancingBehindStanding || !world.isTrafficControlEnabled || !world.blockSections ||
                exec !is ServiceDwellExecution.WaitingAtStop || other.movement.rate <= 0L ||
                other.callAfter(exec.stop, exec.cycle) == null
            ) {
                return null
            }
            val call = other.timetable[exec.stop]
            if (call.reverses || !isStopped(world.network, other, call.station)) return null
            val candidateWays = ways(world, candidate)
            if (ways(world, other).any { it.reversed in candidateWays }) return null
            standingAt.add(call.station)
        }
        val blocked = RouteNeedsEngine.blockedTrack(except = candidate.id, holders = holders)
        val envelopes = precomputed ?: authorityEnvelopes(world, candidate)
        val clear = clearOfBlocked(world.network, blocked, RouteNeedsEngine.foulingEndsTable(world.network, memo.paths))
        val free = longestAuthority(envelopes, low = 0L, clearBase = clear.base(envelopes.base), clear = clear.stretch)
        val following = followingAuthorityDistance(world.network, world.blockSections, envelopes, free)
        val authorityDist = if (standingAt.isNotEmpty() && limit < following) {
            blockBoundaryAtOrBefore(world.network, envelopes, limit)
        } else {
            minOf(following, limit)
        }
        if (authorityDist < 1L) return null
        if (!world.blockSections && standsAgainstTheLine(world, candidate, envelopes, authorityDist, memo, ops)) return null
        if (world.blockSections && standsOnDepotLead(world, candidate, envelopes, authorityDist, memo, ops)) return null
        val train = candidate.copy(reservation = authorityEnvelope(world.network, envelopes, authorityDist).sorted())
        if (standingAt.isNotEmpty()) {
            val held = authority(world, train, memo)?.left ?: return null
            if (held < authorityDist ||
                !clearsStation(world, train, envelopes, authorityDist, memo) ||
                (held != authorityDist && !clearsStation(world, train, envelopes, held, memo)) ||
                !oneWayToBlock(world, candidate, envelopes, authorityDist, standingAt, memo, ops)
            ) {
                return null
            }
        }
        return train
    }

    /** Decision 1626: checks whether stopping at [distance] clears station platforms, turnouts, and fouling spans. */
    fun clearsStation(
        world: RouteNeedsEngine.World,
        train: Train,
        envelopes: AuthorityEnvelopes,
        distance: Long,
        memo: RouteNeedsEngine.DirectionMemo,
    ): Boolean {
        if (distance <= train.length) return false
        val startPos = train.position ?: return false
        val end = travelling(world, train, distance, memo)
        val entered = train.movement.edges.subList(train.movement.cursor, end.cursor)
        val stopped = train.copy(
            position = end.position,
            trailEdges = networkTrailAfter(
                network = world.network,
                old = startPos.traversal.edge,
                trail = train.trailEdges,
                entered = entered,
                offset = end.position.offset,
                length = train.length,
            ),
        )
        val body = RouteNeedsEngine.bodyStretches(world.network, stopped)
        if (body.isEmpty() || RouteResourcesEngine.foulingNodes(world.network, body).isNotEmpty()) return false
        for (stretch in body) {
            val id = stretch.traversal.edge
            val edge = world.network.endsOfEdge(id) ?: return false
            val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
            val low = if (forward) stretch.from else Math.subtractExact(edge.length, stretch.to)
            val high = if (forward) stretch.to else Math.subtractExact(edge.length, stretch.from)
            if (low < RailwayNetworkEngine.JUNCTION_ZONE && (world.network.node(edge.from)?.ends?.size ?: 0) > 2) {
                return false
            }
            if (Math.subtractExact(edge.length, high) < RailwayNetworkEngine.JUNCTION_ZONE &&
                (world.network.node(edge.to)?.ends?.size ?: 0) > 2
            ) {
                return false
            }
            if (world.network.platformsOn(id).any { it.start <= high && low <= it.end }) return false
        }
        val occupiedSet = RouteResourcesEngine.resources(world.network, body).toSet()
        if (occupiedSet.any { it in envelopes.base }) return false
        for (resource in occupiedSet) {
            if (resource is TrackResource.Span && !world.network.foulingSpans[resource.span].isNullOrEmpty()) {
                return false
            }
        }
        return true
    }

    /** Decision 1626: verifies one-way track to block with separate return path from [stations]. */
    fun oneWayToBlock(
        world: RouteNeedsEngine.World,
        candidate: Train,
        envelopes: AuthorityEnvelopes,
        distance: Long,
        stations: List<StationID>,
        memo: RouteNeedsEngine.DirectionMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean {
        val origin = stationsStoppedAt(world.network, world.trains, candidate.id).firstOrNull() ?: return false
        val end = authorityEnd(envelopes, distance)
        val reverse = LinkedHashSet<TrackTraversal>()
        for (index in 0..end.index) {
            val stretch = if (index == end.index) end.part else envelopes.stretches[index]
            if (index == 0 &&
                Math.subtractExact(stretch.to, stretch.from) <= THROAT_REACH &&
                envelopes.ends[index] < Math.subtractExact(distance, candidate.length) &&
                world.network.transitions(stretch.traversal).size > 1 &&
                world.network.platformsOn(stretch.traversal.edge).any { it.station == origin.rawValue }
            ) {
                continue
            }
            if (stretch.to > stretch.from) reverse.add(stretch.traversal.reversed)
        }
        if (reverse.isEmpty() || ops.hasOpposingTraffic(reverse, candidate, memo)) return false
        return stations.all { station ->
            station != origin && berths(world.network, station, candidate.length).any { berth ->
                val start = TrainCorePosition(berth.traversal, berth.offset)
                ops.pathAvoidingForbidden(start, origin, candidate.length, emptySet(), reverse) != null
            }
        }
    }

    /** Decision 636: whether stopping at [authority] leaves [candidate] on one-way track against its line. */
    fun standsAgainstTheLine(
        world: RouteNeedsEngine.World,
        candidate: Train,
        envelopes: AuthorityEnvelopes,
        authority: Long,
        memo: RouteNeedsEngine.DirectionMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean {
        if (authority >= envelopes.length) return false
        val line = world.lines.firstOrNull { it.hasRuns && candidate.id in it.trains } ?: return false
        val key = RouteNeedsEngine.LineAgainstKey(line.id, candidate.length)
        val against = memo.paths.against[key] ?: ops.oneWayAgainst(line, candidate.length).also {
            memo.paths.against[key] = it
        }
        if (against.isEmpty() || RouteNeedsEngine.bodyStretches(world.network, candidate).any { it.traversal in against }) {
            return false
        }
        val tail = Math.subtractExact(authority, candidate.length)
        var start = 0L
        for (i in envelopes.stretches.indices) {
            val stretch = envelopes.stretches[i]
            val end = envelopes.ends[i]
            if (start >= authority) break
            if (end > tail && end > start && stretch.traversal in against) return true
            start = end
        }
        return false
    }

    /** Decision 1170 / 1207: whether an empty pull-out would stop on or foul a single depot lead. */
    fun standsOnDepotLead(
        world: RouteNeedsEngine.World,
        candidate: Train,
        envelopes: AuthorityEnvelopes,
        authority: Long,
        memo: RouteNeedsEngine.DirectionMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean {
        if (authority >= envelopes.length || !candidate.isDeadheading) return false
        val first = candidate.timetable.firstOrNull() ?: return false
        if (world.stations[first.station] != true) return false
        val pos = candidate.position ?: return false
        if (world.network.platformsOn(pos.traversal.edge).none { it.station == first.station.rawValue }) return false
        val line = world.lines.firstOrNull { it.hasRuns && candidate.id in it.trains } ?: return false
        if (line.runs.any { it.passes.isNotEmpty() }) return false
        val key = RouteNeedsEngine.LineAgainstKey(line.id, candidate.length)
        val planned = memo.paths.planned[key] ?: ops.plannedEdges(line, candidate.length).also {
            memo.paths.planned[key] = it
        }
        val onto = envelopes.stretches.indexOfFirst { it.traversal.edge in planned }
        if (onto <= 0) return false
        val lead = RouteNeedsEngine.bodyStretches(world.network, candidate) + envelopes.stretches.subList(0, onto)
        val joins = envelopes.stretches[onto - 1].traversal.edge
        val single = memo.paths.singleLead[joins] ?: run {
            val edges = lead.map { it.traversal.edge }.toSet().filterTo(LinkedHashSet()) { edge ->
                world.network.platformsOn(edge).none { it.station == first.station.rawValue }
            }
            val junction = world.network.endNode(envelopes.stretches[onto - 1].traversal)
            val result = if (junction != null) isOnlyWay(world.network, first.station, edges, junction) else false
            memo.paths.singleLead[joins] = result
            result
        }
        if (!single || !depotHasIncoming(world, first.station, except = candidate.id, ops = ops)) return false
        val cleared = candidate.copy(reservation = emptyList())
        val end = travelling(world, cleared, authority, memo)
        val standing = cleared.copy(
            position = end.position,
            movement = cleared.movement.copy(cursor = end.cursor),
        )
        val leadTrack = LinkedHashSet<TrackResource>()
        leadTrack.addAll(RouteResourcesEngine.resources(world.network, lead))
        leadTrack.addAll(RouteResourcesEngine.foulingNodes(world.network, lead))
        return RouteResourcesEngine.fouls(world.network, RouteNeedsEngine.held(world.network, standing), leadTrack)
    }

    /** Decision 1207: whether any other train wants to enter [depot] now or is about to return to it. */
    fun depotHasIncoming(
        world: RouteNeedsEngine.World,
        depot: StationID,
        except: TrainID,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean {
        if (world.trains.any {
                it.id != except && it.execution != null && it.isDeadheading && it.timetable.lastOrNull()?.station == depot
            }
        ) {
            return true
        }
        val now = world.clockNow.seconds
        for (line in world.lines) {
            if (!line.hasRuns || depot !in line.depots) continue
            val startsByStation = HashMap<StationID, List<Long>>()
            val tempPaths = RouteNeedsEngine.PathMemo()
            fun starts(station: StationID): List<Long> =
                startsByStation.getOrPut(station) { ops.pendingRunStarts(line, station, tempPaths) }
            for (otherID in line.trains) {
                if (otherID == except) continue
                val other = world.train(otherID) ?: continue
                if (other.position == null || other.movement.rate <= 0L) continue
                if (other.execution != null && other.isDeadheading) continue
                if (other.execution == null) {
                    if (ops.isInDepot(other, line)) continue
                    val at = stationsStoppedAt(world.network, world.trains, otherID).firstOrNull() ?: continue
                    if (world.stations[at] != false) continue
                    val horizon = Math.addExact(now, RUN_DEPOT_LOOKAHEAD)
                    if (starts(at).none { it <= horizon }) return true
                } else {
                    val last = other.timetable.lastOrNull() ?: continue
                    if (world.stations[last.station] != false) continue
                    val late = maxOf(0L, ops.lateness(otherID) ?: 0L)
                    val arrSec = last.arrival.seconds
                    val arrSum = arrSec + late
                    val arrOverflow = ((arrSec xor arrSum) and (late xor arrSum)) < 0L
                    val arrival = if (arrOverflow) Long.MAX_VALUE else arrSum
                    val horSum = arrival + RUN_DEPOT_LOOKAHEAD
                    val horOverflow = ((arrival xor horSum) and (RUN_DEPOT_LOOKAHEAD xor horSum)) < 0L
                    val horizon = if (horOverflow) Long.MAX_VALUE else horSum
                    if (starts(last.station).none { Math.addExact(it, LATEST_DISPATCH) >= arrival && it <= horizon }) {
                        return true
                    }
                }
            }
        }
        return false
    }

    /** Decision 1170: whether [lead] is [depot]'s only way to the line within 8 km of [junction]. */
    fun isOnlyWay(
        network: RailwayNetworkEngine.RailwayNetwork,
        depot: StationID,
        lead: Set<TrackEdgeID>,
        junction: TrackNodeID,
    ): Boolean {
        val reach = ONLY_WAY_REACH
        val best = HashMap<TrackNodeID, Long>()
        best[junction] = 0L
        val open = ArrayList<Pair<TrackNodeID, Long>>()
        open.add(junction to 0L)
        while (open.isNotEmpty()) {
            val (node, distance) = open.removeAt(open.size - 1)
            val ends = network.node(node)?.ends ?: continue
            for (end in ends) {
                if (end.edge in lead) continue
                if (network.platformsOn(end.edge).any { it.station == depot.rawValue }) return false
                val edge = network.endsOfEdge(end.edge) ?: continue
                val next = if (edge.from == node) edge.to else edge.from
                val far = Math.addExact(distance, edge.length)
                if (far > reach || far >= (best[next] ?: Long.MAX_VALUE)) continue
                best[next] = far
                open.add(next to far)
            }
        }
        return true
    }

    /** Whether [other] waits for any resource of [route] (`GameWorld.holder(of:except:waitedForBy:holders:)`). */
    fun holderWaitedForBy(
        network: RailwayNetworkEngine.RailwayNetwork,
        route: RouteResourcesEngine.TrackCover,
        except: TrainID,
        waitedForBy: Train,
        holders: RouteNeedsEngine.TrackHolders,
    ): Boolean {
        val claim = holders.claims[waitedForBy.id] ?: return false
        if (!holders.binds(claim, except)) return false
        if (holders.waits(claim, forAnyIn = route)) return true
        return claim.foulingWaiting.any { span ->
            network.foulingSpans.getValue(span).any { TrackResource.Span(it) in route }
        }
    }

    /** Traversals [follower] stands on and travels along (`GameWorld.ways(of:)`). */
    fun ways(world: RouteNeedsEngine.World, follower: Train): Set<TrackTraversal> {
        val out = LinkedHashSet<TrackTraversal>()
        for (s in RouteNeedsEngine.bodyStretches(world.network, follower)) out.add(s.traversal)
        for (s in RouteNeedsEngine.routeStretches(world.network, follower).stretches) out.add(s.traversal)
        return out
    }

    /** Whether [train] leads the way along [onto] for [forFollower] (`GameWorld.isLeading(_:onto:for:memo:)`). */
    fun isLeading(
        world: RouteNeedsEngine.World,
        train: Train,
        onto: RouteResourcesEngine.TrackCover,
        forFollower: Train,
        memo: RouteNeedsEngine.PathMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean = isLeading(world, train, onto = onto, followerWays = { ways(world, forFollower) }, memo = memo, ops = ops)

    /** [isLeading] with lazy [followerWays] (`GameWorld.isLeading(_:onto:followerWays:memo:)`). */
    fun isLeading(
        world: RouteNeedsEngine.World,
        train: Train,
        onto: RouteResourcesEngine.TrackCover,
        followerWays: () -> Set<TrackTraversal>,
        memo: RouteNeedsEngine.PathMemo,
        ops: RouteNeedsEngine.Ops = RouteNeedsEngine.Ops.DEFAULT,
    ): Boolean {
        val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return false
        if (train.movement.rate <= 0L) return false
        if (!RouteNeedsEngine.routeStretches(world.network, train).moves) return false
        if (!world.blockSections && isFollowing(world, train) && !ops.holdsToItsApproach(train, memo)) return false
        val w = followerWays()
        for (stretch in RouteNeedsEngine.bodyStretches(world.network, train) + RouteNeedsEngine.routeStretches(world.network, train).stretches) {
            if (stretch.traversal.reversed in w) return false
        }
        if (stopsOn(world, onto, train)) {
            return !train.timetable[exec.stop].reverses && train.callAfter(exec.stop, exec.cycle) != null
        }
        return true
    }

    /** Whether [train] stops on [route] (`GameWorld.stopsOn(_:_:fouling:)`). */
    fun stopsOn(
        world: RouteNeedsEngine.World,
        route: RouteResourcesEngine.TrackCover,
        train: Train,
        fouling: Boolean = true,
    ): Boolean = stopping(world, train, stretches = null, fouling = fouling).isOn(route)

    /** Track [train] occupies and fouls at the end of its route (`GameWorld.stopping(_:along:fouling:)`). */
    fun stopping(
        world: RouteNeedsEngine.World,
        train: Train,
        stretches: List<RouteResourcesEngine.TrackStretch>? = null,
        fouling: Boolean = true,
    ): Stopping {
        val atEnd = arrived(world, train, stretches)
        val occ = occupied(world.network, atEnd)
        val foul = if (fouling) {
            RouteResourcesEngine.foulingNodes(world.network, RouteNeedsEngine.bodyStretches(world.network, atEnd))
        } else {
            emptyList()
        }
        return Stopping(occupied = occ, fouling = foul)
    }

    /** [train] moved to the end of its route with reservation cleared (`GameWorld.arrived(_:along:)`). */
    fun arrived(
        world: RouteNeedsEngine.World,
        train: Train,
        stretches: List<RouteResourcesEngine.TrackStretch>? = null,
    ): Train {
        val cleared = train.copy(reservation = emptyList())
        val distance = if (stretches != null) {
            var left = 0L
            for (stretch in stretches) {
                val delta = Math.subtractExact(stretch.to, stretch.from)
                val sum = left + delta
                val overflow = ((left xor sum) and (delta xor sum)) < 0L
                left = if (overflow) Long.MAX_VALUE else sum
            }
            left
        } else {
            routeLength(world, cleared)
        }
        val end = travelling(world, cleared, distance)
        return cleared.copy(
            position = end.position,
            movement = cleared.movement.copy(cursor = end.cursor),
        )
    }

    // endregion

    // region Pure network movement & block-section helpers

    /** Entry traversal and length when entering [into] after [after], or `null` (`networkEntry(after:into:)`). */
    fun networkEntry(
        network: RailwayNetworkEngine.RailwayNetwork,
        after: TrackTraversal,
        into: TrackEdgeID,
    ): Pair<TrackTraversal, Long>? {
        val node = network.endNode(after) ?: return null
        val exits = network.exits(at = node, arrivingBy = after.edge) ?: return null
        if (into !in exits) return null
        val next = network.traversalLeaving(edge = into, node = node) ?: return null
        val len = network.lengthOfEdge(into) ?: return null
        return next to len
    }

    /** Traversals behind [behind] along [trail], or `null` (`trailTraversals(behind:trail:)`). */
    fun trailTraversals(
        network: RailwayNetworkEngine.RailwayNetwork,
        behind: TrackTraversal,
        trail: List<TrackEdgeID>,
    ): List<TrackTraversal>? {
        val first = network.endsOfEdge(behind.edge) ?: return null
        var node = if (behind.direction == TrackEdgeDirection.FORWARD) first.from else first.to
        val result = ArrayList<TrackTraversal>(trail.size)
        for (id in trail) {
            val ends = network.endsOfEdge(id) ?: return null
            val leaving = when (node) {
                ends.from -> TrackTraversal(id, TrackEdgeDirection.FORWARD)
                ends.to -> TrackTraversal(id, TrackEdgeDirection.BACKWARD)
                else -> return null
            }
            val traversal = leaving.reversed
            result.add(traversal)
            node = if (traversal.direction == TrackEdgeDirection.FORWARD) ends.from else ends.to
        }
        return result
    }

    /** Edges behind the head after moving from [old] via [entered] to [offset] (`networkTrail(after:trail:entered:offset:length:)`). */
    fun networkTrailAfter(
        network: RailwayNetworkEngine.RailwayNetwork,
        old: TrackEdgeID,
        trail: List<TrackEdgeID>,
        entered: List<TrackEdgeID>,
        offset: Long,
        length: Long,
    ): List<TrackEdgeID> {
        if (length <= 0L) return emptyList()
        val combined = ArrayList<TrackEdgeID>(trail.size + 1 + entered.size)
        for (i in trail.size - 1 downTo 0) combined.add(trail[i])
        combined.add(old)
        combined.addAll(entered)
        val historyEnd = combined.size - 1
        var covered = offset
        val result = mutableListOf<TrackEdgeID>()
        for (i in historyEnd - 1 downTo 0) {
            if (covered >= length) break
            val edgeId = combined[i]
            result.add(edgeId)
            val edgeLen = requireNotNull(network.lengthOfEdge(edgeId)) { "Edge $edgeId is not on the network." }
            covered = Math.addExact(covered, edgeLen)
        }
        return result
    }

    /** Traversals [train] will enter after its current edge (`pathAhead(of:)`). */
    fun pathAhead(network: RailwayNetworkEngine.RailwayNetwork, train: Train): List<TrackTraversal> {
        val pos = train.position ?: return emptyList()
        var current = pos.traversal
        val result = mutableListOf<TrackTraversal>()
        for (nextEdge in train.movement.remainingEdges) {
            val entered = networkEntry(network, current, nextEdge) ?: break
            result.add(entered.first)
            current = entered.first
        }
        return result
    }

    /** Sorted resources occupied by [train] (`GameWorld.occupied(_:)`). */
    fun occupied(network: RailwayNetworkEngine.RailwayNetwork, train: Train): List<TrackResource> =
        RouteResourcesEngine.resources(network, RouteNeedsEngine.bodyStretches(network, train)).toSet().sorted()

    /** Advances placed [train] up to [distance] (`GameWorld.travelling(_:distance:memo:)`). */
    fun travelling(
        world: RouteNeedsEngine.World,
        train: Train,
        distance: Long,
        memo: RouteNeedsEngine.DirectionMemo? = null,
    ): TravelResult {
        val auth = if (memo != null) authority(world, train, memo) else authority(world, train)
        var effective = if (auth != null) minOf(distance, auth.left) else distance
        world.spacingAllowances[train.id]?.let { allowance ->
            if (allowance < effective) effective = maxOf(0L, allowance)
        }
        val pos = requireNotNull(train.position) { "travelling requires a placed train" }
        val edgeLen = requireNotNull(world.network.lengthOfEdge(pos.traversal.edge)) {
            "Edge ${pos.traversal.edge} is not on the network"
        }
        val travel = TrainMovementEngine.travel(
            traversal = pos.traversal.toInterlocking(),
            offset = pos.offset,
            length = edgeLen,
            distance = effective,
            edges = train.movement.edges.map { it.number },
            cursor = train.movement.cursor,
            end = train.movement.end,
            enter = { arrival, nextNum ->
                networkEntry(world.network, TrackTraversal.fromInterlocking(arrival), TrackEdgeID.edge(nextNum))
                    ?.let { (t, len) -> TrainMovementEntry(t.toInterlocking(), len) }
            },
        )
        return TravelResult(
            position = TrainCorePosition(
                traversal = TrackTraversal.fromInterlocking(travel.position.traversal),
                offset = travel.position.offset,
            ),
            cursor = travel.cursor,
        )
    }

    /** Berths of [station] fitting [length] (`GameWorld.berths(of:length:)`). */
    fun berths(network: RailwayNetworkEngine.RailwayNetwork, station: StationID, length: Long): List<Berth> {
        val out = mutableListOf<Berth>()
        for (platform in network.platformsOf(station)) {
            if (platform.length < length) continue
            val edge = network.edge(platform.edge) ?: continue
            out.add(Berth(TrackTraversal(platform.edge, TrackEdgeDirection.FORWARD), platform.end))
            out.add(Berth(TrackTraversal(platform.edge, TrackEdgeDirection.BACKWARD), Math.subtractExact(edge.length, platform.start)))
        }
        return out
    }

    /** Standing point of [train] once its path is spent, or `null` (`GameWorld.standingPoint(of:)`). */
    fun standingPoint(network: RailwayNetworkEngine.RailwayNetwork, train: Train): Pair<TrackEdgeID, Long>? {
        val pos = train.position ?: return null
        if (train.movement.remainingEdges.isNotEmpty()) return null
        val edge = network.edge(pos.traversal.edge) ?: return null
        if (pos.offset != (train.movement.end ?: edge.length)) return null
        val chainage = if (pos.traversal.direction == TrackEdgeDirection.FORWARD) {
            pos.offset
        } else {
            Math.subtractExact(edge.length, pos.offset)
        }
        return pos.traversal.edge to chainage
    }

    /** Stations train [id] is stopped at, ascending (`GameWorld.stationsStoppedAt(by:)`). */
    fun stationsStoppedAt(
        network: RailwayNetworkEngine.RailwayNetwork,
        trains: List<Train>,
        id: TrainID,
    ): List<StationID> {
        val train = trains.firstOrNull { it.id == id } ?: return emptyList()
        val (edge, chainage) = standingPoint(network, train) ?: return emptyList()
        return network.platformsOn(edge)
            .filter { it.start <= chainage && chainage <= it.end }
            .map { StationID(it.station) }
            .toSet()
            .sorted()
    }

    /** Whether [train] is stopped at [station] (`GameWorld.isStopped(_:at:)`). */
    fun isStopped(network: RailwayNetworkEngine.RailwayNetwork, train: Train, station: StationID): Boolean {
        val (edge, chainage) = standingPoint(network, train) ?: return false
        return network.platformsOn(edge).any { it.station == station.rawValue && it.start <= chainage && chainage <= it.end }
    }

    /** Following authority distance from [free] (`GameWorld.followingAuthority(_:free:)`, BlockSections.swift). */
    fun followingAuthorityDistance(
        network: RailwayNetworkEngine.RailwayNetwork,
        blockSections: Boolean,
        envelopes: AuthorityEnvelopes,
        free: Long,
    ): Long {
        val authority = Math.subtractExact(free, FOLLOWING_GAP)
        return if (blockSections) blockBoundaryAtOrBefore(network, envelopes, authority) else authority
    }

    /** Farthest block boundary at or before [distance], or 0 (`GameWorld.blockBoundary(_:atOrBefore:)`). */
    fun blockBoundaryAtOrBefore(
        network: RailwayNetworkEngine.RailwayNetwork,
        envelopes: AuthorityEnvelopes,
        distance: Long,
    ): Long {
        if (distance <= 0L || envelopes.stretches.isEmpty()) return 0L
        val found = envelopes.ends.indexOfFirst { distance <= it }
        val last = if (found >= 0) found else envelopes.stretches.size - 1
        val clamped = minOf(distance, envelopes.length)
        for (index in last downTo 0) {
            val start = if (index == 0) 0L else envelopes.ends[index - 1]
            val limit = if (index == last) Math.subtractExact(clamped, start) else Math.subtractExact(envelopes.ends[index], start)
            val along = lastBoundary(network, envelopes.stretches[index], limit)
            if (along != null) return Math.addExact(start, along)
        }
        return 0L
    }

    private fun isBlockBoundary(
        network: RailwayNetworkEngine.RailwayNetwork,
        chainage: Long,
        id: TrackEdgeID,
        from: TrackNodeID,
        to: TrackNodeID,
        length: Long,
    ): Boolean {
        if ((network.node(from)?.ends?.size ?: 0) > 2 && chainage < RailwayNetworkEngine.JUNCTION_ZONE) return false
        if ((network.node(to)?.ends?.size ?: 0) > 2 && Math.subtractExact(length, chainage) < RailwayNetworkEngine.JUNCTION_ZONE) {
            return false
        }
        if (chainage != 0L && chainage != length && chainage % BLOCK_LENGTH != 0L) return false
        val spans = network.spans(of = id, length = length)
        var low = 0
        var high = spans.size
        while (low < high) {
            val mid = (low + high) ushr 1
            if (spans[mid].end < chainage) low = mid + 1 else high = mid
        }
        while (low < spans.size && spans[low].start <= chainage) {
            if (!network.foulingSpans[spans[low]].isNullOrEmpty()) return false
            low += 1
        }
        return true
    }

    private fun lastBoundary(
        network: RailwayNetworkEngine.RailwayNetwork,
        stretch: RouteResourcesEngine.TrackStretch,
        limit: Long,
    ): Long? {
        val id = stretch.traversal.edge
        val edge = network.endsOfEdge(id) ?: return null
        val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
        val low = stretch.from
        val high = if (limit >= Math.subtractExact(stretch.to, low)) stretch.to else Math.addExact(low, limit)
        if (low > high) return null
        val length = edge.length
        val maxP = if (stretch.to == length) high else minOf(high, Math.subtractExact(stretch.to, 1L))
        val minP = if (low == 0L) 0L else Math.addExact(low, 1L)
        if (minP > maxP) return null
        fun check(p: Long): Boolean = isBlockBoundary(
            network = network,
            chainage = if (forward) p else Math.subtractExact(length, p),
            id = id,
            from = edge.from,
            to = edge.to,
            length = length,
        )
        if (maxP == length && check(length)) return Math.subtractExact(length, low)
        val step = BLOCK_LENGTH
        if (forward) {
            var p = (minOf(maxP, Math.subtractExact(length, 1L)) / step) * step
            val floor = maxOf(minP, step)
            while (p >= floor) {
                if (check(p)) return Math.subtractExact(p, low)
                p -= step
            }
        } else {
            val minGap = maxOf(1L, Math.subtractExact(length, maxP))
            var block = ((Math.addExact(minGap, step - 1L)) / step) * step
            val maxBlock = minOf(Math.subtractExact(length, 1L), Math.subtractExact(length, minP))
            while (block <= maxBlock) {
                val p = Math.subtractExact(length, block)
                if (check(p)) return Math.subtractExact(p, low)
                block = Math.addExact(block, step)
            }
        }
        if (minP == 0L && check(0L)) return Math.subtractExact(0L, low)
        return null
    }

    // endregion
}
