package io.github.a91453.railwaygame

/*
 * Decision 2193 (Android 1:1 port of Phase 4.6 Stage T / U2, ARCHITECTURE
 * decisions 32, 56, 57, 207, 212, 278, 294, 308, 344, 562, 571, 577, 718, 740,
 * 808, 816, 836, 849, 850, 877, 881, 885, 886, 910, 980, 1036, 1064, 1071,
 * 1112, 1125, 1199, 1363, 1601, 1626, 1674, 1752, 1822, 1911 and 1994):
 * route reservation needs, departure admission, follower cut-offs, track
 * holders, incremental claim settling, blocked-track queries, and stretch
 * envelopes of `Sources/GameCore/Railway/RouteNeeds.swift`, rule for rule.
 *
 * All new types are nested inside [RouteNeedsEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

internal object RouteNeedsEngine {
    // region Constants

    /**
     * Maximum extra distance over default route for alternative / passing
     * routes: 25,600 units / 400 m (`GameWorld.detourAllowance`, decision 57).
     */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /** Approach reach threshold: 896,000 units / 14 km (`GameWorld.approachReach`). */
    const val APPROACH_REACH: Long = 896_000L

    /** Shared single-track threshold for loop crossings: 256,000 units / 4 km (`GameWorld.crossingSharedTrack`). */
    const val CROSSING_SHARED_TRACK: Long = 256_000L

    /** Empty-run arrival lookahead for line-end claim release: 120 seconds (`arrivesLater`). */
    const val ARRIVES_LATER_SECONDS: Long = 120L

    // endregion

    // region Value & snapshot types

    /** Result of attempting to reserve a route (`GameWorld.Reserving`). */
    sealed interface Reserving {
        data class Granted(val train: Train) : Reserving
        data class Held(val by: TrainID) : Reserving
    }

    /** Half-open index range `[start, end)` matching Swift's `Range<Int>`. */
    data class IndexRange(val start: Int, val end: Int)

    /** A route path returned by station pathfinding (`TrainPath`). */
    data class TrainPath(
        val traversals: List<TrackTraversal>,
        val end: Long?,
        val distance: Long,
    )

    /** A train's placement and length (`TrainPlacement`). */
    data class TrainPlacement(
        val position: TrainCorePosition,
        val trailEdges: List<TrackEdgeID>,
        val length: Long,
    )

    /** Opposing service/line directions read by [alternativeRoute] (`OpposingParts`). */
    data class OpposingParts(
        val defaultWays: Set<TrackTraversal> = emptySet(),
        val directions: List<Set<TrackTraversal>> = emptyList(),
    )

    /** Result of [routeEnvelope] (`(resources: Set<TrackResource>, moves: Bool)`). */
    data class RouteEnvelope(
        val resources: Set<TrackResource>,
        val moves: Boolean,
    )

    /** Result of [routeStretches] (`(stretches: [TrackStretch], moves: Bool)`). */
    data class RouteStretches(
        val stretches: List<RouteResourcesEngine.TrackStretch>,
        val moves: Boolean,
    )

    /** Cache key for line/length queries (`PathMemo.LineAgainst`). */
    data class LineAgainstKey(val line: Long, val length: Long)

    /** Memo of network/line path-level caches (`PathMemo`). */
    class PathMemo {
        val against: MutableMap<LineAgainstKey, Set<TrackTraversal>> = HashMap()
        val planned: MutableMap<LineAgainstKey, Set<TrackEdgeID>> = HashMap()
        val singleLead: MutableMap<TrackEdgeID, Boolean> = HashMap()
        var foulingEnds: ByteArray = ByteArray(0)
    }

    /** Subset of train fields read by `authority(of:memo:)` (`DirectionMemo.AuthorityKey`). */
    data class AuthorityKey(
        val position: TrainCorePosition?,
        val cursor: Int,
        val end: Long?,
        val length: Long,
        val trailEdges: List<TrackEdgeID>,
        val edges: List<TrackEdgeID>,
        val reservation: List<TrackResource>,
    ) {
        companion object {
            fun of(train: Train): AuthorityKey = AuthorityKey(
                position = train.position,
                cursor = train.movement.cursor,
                end = train.movement.end,
                length = train.length,
                trailEdges = train.trailEdges,
                edges = train.movement.edges,
                reservation = train.reservation,
            )
        }
    }

    /** Subset of train fields read by route covers (`DirectionMemo.RouteCoverKey`). */
    data class RouteCoverKey(
        val position: TrainCorePosition?,
        val cursor: Int,
        val end: Long?,
        val length: Long,
        val trailEdges: List<TrackEdgeID>,
        val edges: List<TrackEdgeID>,
    ) {
        companion object {
            fun of(train: Train): RouteCoverKey = RouteCoverKey(
                position = train.position,
                cursor = train.movement.cursor,
                end = train.movement.end,
                length = train.length,
                trailEdges = train.trailEdges,
                edges = train.movement.edges,
            )
        }
    }

    data class CachedAuthority(val key: AuthorityKey, val authority: RouteFollowingEngine.Authority?)
    data class CachedHeld(val train: Train, val held: HeldTrack)
    data class CachedCover(val key: RouteCoverKey, val cover: RouteResourcesEngine.TrackCover)
    data class CachedClaimCover(val train: Train, val cover: RouteResourcesEngine.TrackCover?)
    data class CachedResting(val train: Train, val track: List<TrackResource>)
    data class CachedReserved(val reservation: List<TrackResource>, val reserved: ReservedTrack)
    data class FollowingEntry(val envelopes: RouteFollowingEngine.AuthorityEnvelopes, val cover: RouteResourcesEngine.TrackCover)

    /** Spatial index of currently following trains (`DirectionMemo.FollowingIndex`, decision 1199). */
    class FollowingIndex(
        val trains: MutableList<Train> = mutableListOf(),
        val entries: MutableList<FollowingEntry?> = mutableListOf(),
        val byEdge: MutableMap<TrackEdgeID, MutableList<Int>> = HashMap(),
        val byNode: MutableMap<TrackResource, MutableList<Int>> = HashMap(),
        var count: Int = 0,
    )

    /** Cached failed detour search (`DirectionMemo.NoDetour`, decision 980). */
    data class NoDetour(
        val start: TrainCorePosition,
        val station: StationID,
        val length: Long,
        val refused: List<RouteResourcesEngine.TrackCover>,
    )

    /** Cached held departure witness (`DirectionMemo.HeldDeparture`, decision 980). */
    data class HeldDeparture(
        val candidate: Train,
        val station: StationID,
        val envelope: RouteResourcesEngine.TrackCover,
        val ways: Set<TrackTraversal>,
        val witness: Int,
        val witnessID: TrainID,
    )

    /** Cached holders entry with snapshot trains, covers, holders, and settle time. */
    class HolderEntry(
        val trains: MutableList<Train>,
        val covers: MutableList<RouteResourcesEngine.TrackCover?>,
        var holders: TrackHolders,
        var at: GameTime,
    ) {
        fun copy(): HolderEntry = HolderEntry(
            trains = ArrayList(trains),
            covers = ArrayList(covers),
            holders = holders.copy(),
            at = at,
        )
    }

    /** Audit counters for incremental track holders (`GameWorld.HolderAudit`, tests only). */
    class HolderAudit {
        var updates: Int = 0
        var rebuilds: Int = 0
        var unchanged: Int = 0
        var settledAgain: Int = 0
        val staleClaims: MutableList<GameTime> = mutableListOf()
        var keepsStaleClaims: Boolean = false
        var countsOnly: Boolean = false
    }

    /** Audit counters for cached detour / cut-off answers (`GameWorld.AnswerAudit`, tests only). */
    class AnswerAudit {
        var checked: Int = 0
        var heldNotAsked: Int = 0
        var detoursSearched: Int = 0
        var detoursNotSearched: Int = 0
    }

    /** Working memo passed across route-needs and route-following queries (`DirectionMemo`). */
    class DirectionMemo {
        val holders: MutableList<HolderEntry> = mutableListOf()
        var holderChanges: Int = 0
        val authorities: MutableMap<TrainID, MutableList<CachedAuthority>> = HashMap()
        val heldTracks: MutableMap<TrainID, MutableList<CachedHeld>> = HashMap()
        val routeCovers: MutableMap<TrainID, MutableList<CachedCover>> = HashMap()
        var followingIndex: FollowingIndex? = null
        val claimCovers: MutableMap<TrainID, MutableList<CachedClaimCover>> = HashMap()
        val restingTracks: MutableMap<TrainID, CachedResting> = HashMap()
        var foulingByEdge: Map<TrackEdgeID, List<TrackSpan>>? = null
        val paths: PathMemo = PathMemo()
        val reserved: MutableMap<TrainID, CachedReserved> = HashMap()
        val noDetours: MutableMap<TrainID, NoDetour> = HashMap()
        val heldDepartures: MutableMap<TrainID, HeldDeparture> = HashMap()
    }

    /** World snapshot read by [RouteNeedsEngine] and [RouteFollowingEngine] (`GameWorld`). */
    data class World(
        val network: RailwayNetworkEngine.RailwayNetwork,
        val trains: List<Train> = emptyList(),
        val lines: List<RouteFollowingEngine.ServiceLineSummary> = emptyList(),
        /** Maps existing station ID -> `isDepot` (`null` means station does not exist). */
        val stations: Map<StationID, Boolean> = emptyMap(),
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val realisticOperation: Boolean = false,
        val clockNow: GameTime = GameTime(0L),
        val spacingAllowances: Map<TrainID, Long> = emptyMap(),
        val holderAudit: HolderAudit? = null,
        val answerAudit: AnswerAudit? = null,
    ) {
        fun train(id: TrainID): Train? = trains.firstOrNull { it.id == id }
    }

    /**
     * External GameCore hooks living in sibling Swift modules (approach locking,
     * pathfinding, platform lists, traffic turns, service directions).
     */
    interface Ops {
        fun holdsToItsApproach(train: Train, memo: PathMemo): Boolean = false
        fun hasOpposingTraffic(reverse: Set<TrackTraversal>, candidate: Train, memo: DirectionMemo): Boolean = false
        fun pathAvoidingForbidden(
            from: TrainCorePosition,
            toStation: StationID,
            length: Long,
            avoiding: Set<TrackResource>,
            forbidden: Set<TrackTraversal>,
        ): TrainPath? = null

        fun oneWayAgainst(line: RouteFollowingEngine.ServiceLineSummary, length: Long): Set<TrackTraversal> = emptySet()
        fun plannedEdges(line: RouteFollowingEngine.ServiceLineSummary, length: Long): Set<TrackEdgeID> = emptySet()
        fun pendingRunStarts(
            line: RouteFollowingEngine.ServiceLineSummary,
            from: StationID,
            paths: PathMemo,
        ): List<Long> = emptyList()

        fun isInDepot(train: Train, line: RouteFollowingEngine.ServiceLineSummary): Boolean = false
        fun lateness(trainId: TrainID): Long? = null

        fun trainFillingTheEnd(
            candidate: Train,
            stretches: List<RouteResourcesEngine.TrackStretch>,
            memo: DirectionMemo,
        ): TrainID? = null

        fun followsRealTimetable(train: Train): Boolean = false
        fun approachEnd(train: Train, envelopes: RouteFollowingEngine.AuthorityEnvelopes): Long? = null
        fun approachLimit(train: Train, envelopes: RouteFollowingEngine.AuthorityEnvelopes, paths: PathMemo): Long? = null
        fun reservingApproach(
            candidate: Train,
            envelopes: RouteFollowingEngine.AuthorityEnvelopes,
            limit: Long,
            taking: Long,
            following: Boolean,
            advancingBehindStanding: Boolean,
            memo: DirectionMemo,
        ): Reserving = Reserving.Granted(candidate)

        fun runsOnSingleTrack(
            candidate: Train,
            stretches: List<RouteResourcesEngine.TrackStretch>,
            memo: DirectionMemo,
        ): Boolean = false

        fun crossesAtLoops(candidate: Train): Boolean = false

        /** Decision 1674: the network's single track (`singleTrack(memo:)`). */
        fun singleTrack(paths: PathMemo): Set<TrackEdgeID> = emptySet()
        fun longLegLimit(train: Train, envelopes: RouteFollowingEngine.AuthorityEnvelopes, paths: PathMemo): Long? = null
        fun singleTrackAhead(envelopes: RouteFollowingEngine.AuthorityEnvelopes, paths: PathMemo): Boolean = false
        fun homeLimit(train: Train, envelopes: RouteFollowingEngine.AuthorityEnvelopes): Long? = null
        fun pullOutLeavesBefore(candidate: Train, arrivalOf: Train, paths: PathMemo): Boolean = false
        fun pathMemoized(from: TrainCorePosition, toStation: StationID, length: Long, paths: PathMemo): TrainPath? = null
        fun pathAvoidingBlocked(
            from: TrainCorePosition,
            toStation: StationID,
            length: Long,
            avoiding: BlockedTrack,
            refused: MutableList<RouteResourcesEngine.TrackCover>?,
            forbids: ((TrackTraversal) -> Boolean)?,
        ): TrainPath? = null

        fun turnOwed(granted: Train, memo: DirectionMemo): TrainID? = null
        fun listedDepartures(candidate: Train, paths: PathMemo): List<Train>? = null
        fun yardOfRun(candidate: Train): StationID? = null
        fun followingToAnotherBerth(candidate: Train, stop: Int, cycle: Long, memo: DirectionMemo): Train? = null
        fun takingTheLoopsOtherTrack(candidate: Train, stop: Int, cycle: Long, memo: DirectionMemo): Train? = null
        fun isKeptByATrainBound(
            station: StationID,
            candidate: Train,
            along: RouteResourcesEngine.TrackCover,
            memo: DirectionMemo,
        ): Boolean = false

        fun secondsToScheduledArrival(candidate: Train, stop: Int, cycle: Long, clockNow: GameTime): Long =
            Math.subtractExact(candidate.scheduledArrival(stop, cycle).seconds, clockNow.seconds)

        fun runOf(train: Train, length: Long, scheduled: Long, timetabled: Long): ServiceDwellRun? = null
        fun opposingParts(candidate: Train, memo: DirectionMemo): OpposingParts = OpposingParts()
        fun terminusTraversals(along: TrainPath, station: StationID): Set<TrackTraversal> = emptySet()
        fun firstCallTraversals(along: TrainPath, station: StationID, parts: OpposingParts): Set<TrackTraversal> = emptySet()
        fun assignedLine(world: World, trainId: TrainID, memo: DirectionMemo): RouteFollowingEngine.ServiceLineSummary? =
            world.lines.firstOrNull { trainId in it.trains }

        fun depotHasRoom(depot: StationID, train: Train, paths: PathMemo): Boolean = false
        fun leavingSetsOff(train: Train, stop: Int, cycle: Long, paths: PathMemo): Train? = null
        fun departureDue(train: Train): GameTime? = null
        fun claimLimit(train: Train, authority: RouteFollowingEngine.Authority, paths: PathMemo): Long? = null
        fun claimCoverCustom(
            train: Train,
            authority: RouteFollowingEngine.Authority,
            paths: PathMemo,
        ): RouteResourcesEngine.TrackCover? = null

        companion object {
            val DEFAULT: Ops = object : Ops {}
        }
    }

    // endregion

    // region ReservedTrack, HeldTrack, Claim, Places, TrackHolders, BlockedTrack

    /**
     * A train's reservation indexed for binary search when in resource order
     * (`GameWorld.ReservedTrack`).
     */
    class ReservedTrack(private val ordered: List<TrackResource>) {
        private val unordered: Set<TrackResource>?
        val runs: RouteResourcesEngine.EdgeTable<IndexRange>
        val nodeCount: Int
        val longest: Long

        init {
            val builtRuns = RouteResourcesEngine.EdgeTable<IndexRange>()
            var nodes = 0
            var isSorted = true
            var runStart = 0
            var runEdge: TrackEdgeID? = null
            var maxLen = 0L
            for (index in ordered.indices) {
                if (index > 0 && !(ordered[index - 1] < ordered[index])) {
                    isSorted = false
                    break
                }
                when (val resource = ordered[index]) {
                    is TrackResource.Node -> nodes = index + 1
                    is TrackResource.Span -> {
                        val span = resource.span
                        val spanLen = span.length
                        if (spanLen > maxLen) maxLen = spanLen
                        if (span.edge != runEdge) {
                            if (runEdge != null) builtRuns.append(runEdge, IndexRange(runStart, index))
                            runEdge = span.edge
                            runStart = index
                        }
                    }
                }
            }
            if (isSorted && runEdge != null) {
                builtRuns.append(runEdge, IndexRange(runStart, ordered.size))
            }
            unordered = if (isSorted) null else ordered.toSet()
            runs = if (isSorted) builtRuns else RouteResourcesEngine.EdgeTable()
            nodeCount = if (isSorted) nodes else 0
            longest = maxLen
        }

        /** Whether the reservation is strictly ascending without repeats (`ReservedTrack.isOrdered`). */
        val isOrdered: Boolean get() = unordered == null

        /** Whether this reservation holds every span of [spans] covering `[from, to]` (`containsAll`). */
        fun containsAll(spans: List<TrackSpan>, from: Long, to: Long, length: Long): Boolean {
            var lower = 0
            var upper = spans.size
            while (lower < upper) {
                val middle = (lower + upper) ushr 1
                if (spans[middle].end < from) lower = middle + 1 else upper = middle
            }
            var next: Int? = null
            for (i in lower until spans.size) {
                val span = spans[i]
                if (span.start > to) break
                if (!RouteResourcesEngine.TrackCover.covers(from, to, span, length)) continue
                val resource = TrackResource.Span(span)
                if (next != null && next < ordered.size && ordered[next] == resource) {
                    next += 1
                    continue
                }
                val found = indexOf(resource) ?: return false
                next = found + 1
            }
            return true
        }

        private fun indexOf(resource: TrackResource): Int? {
            if (unordered != null) return if (resource in unordered) ordered.size else null
            val range = when (resource) {
                is TrackResource.Node -> IndexRange(0, nodeCount)
                is TrackResource.Span -> runs[resource.span.edge] ?: return null
            }
            var low = range.start
            var high = range.end
            while (low < high) {
                val middle = (low + high) ushr 1
                if (ordered[middle] < resource) low = middle + 1 else high = middle
            }
            return if (low < range.end && ordered[low] == resource) low else null
        }

        /**
         * Spans of [edge] that may share a point with `[from, to]`, or `null`
         * when unordered (`ReservedTrack.spans(of:from:to:)`).
         */
        fun spans(edge: TrackEdgeID, from: Long, to: Long): List<TrackResource>? {
            if (!isOrdered) return null
            val run = runs[edge] ?: return emptyList()
            fun first(limit: Long, orAt: Boolean): Int {
                var lower = run.start
                var upper = run.end
                while (lower < upper) {
                    val middle = (lower + upper) ushr 1
                    val span = (ordered[middle] as? TrackResource.Span)?.span
                        ?: throw IllegalArgumentException("a run holds spans")
                    if (span.start < limit || (orAt && span.start == limit)) {
                        lower = middle + 1
                    } else {
                        upper = middle
                    }
                }
                return lower
            }
            val startIdx = first(Math.subtractExact(from, longest), orAt = false)
            val endIdx = first(to, orAt = true)
            return if (startIdx < endIdx) ordered.subList(startIdx, endIdx) else emptyList()
        }

        operator fun contains(resource: TrackResource): Boolean = indexOf(resource) != null
    }

    /** Track a train holds: body + fouling nodes + reservation (`GameWorld.HeldTrack`). */
    data class HeldTrack(
        val body: Set<TrackResource>,
        val reservation: List<TrackResource>,
        val reserved: ReservedTrack,
    ) {
        operator fun contains(resource: TrackResource): Boolean = resource in body || resource in reserved
        val resources: List<TrackResource> get() = body.toList() + reservation
    }

    /** Claim of a train following another without block sections (`GameWorld.Claim`). */
    data class Claim(
        val train: TrainID,
        val cover: RouteResourcesEngine.TrackCover,
        val awaited: RouteResourcesEngine.TrackCover,
        val foulingWaiting: MutableList<TrackSpan> = mutableListOf(),
        var rest: List<TrackResource> = emptyList(),
    ) {
        fun routeContains(resource: TrackResource): Boolean = resource in cover
        val route: Set<TrackResource> get() = cover.resources.toSet()

        fun copyDeep(): Claim = Claim(
            train = train,
            cover = cover,
            awaited = awaited,
            foulingWaiting = ArrayList(foulingWaiting),
            rest = rest,
        )
    }

    /** Compact sorted multiset of train places (`GameWorld.Places`). */
    class Places : Iterable<Int> {
        private var first: Int? = null
        private val more: MutableList<Int> = mutableListOf()

        val isEmpty: Boolean get() = first == null

        fun insert(place: Int) {
            val f = first
            if (f == null) {
                first = place
                return
            }
            if (place < f) {
                more.add(0, f)
                first = place
                return
            }
            var index = more.size
            while (index > 0 && more[index - 1] > place) index -= 1
            more.add(index, place)
        }

        fun remove(place: Int) {
            more.removeAll { it == place }
            if (first == place) {
                first = if (more.isNotEmpty()) more.removeAt(0) else null
            }
        }

        fun toIntList(): List<Int> {
            val f = first ?: return emptyList()
            val out = ArrayList<Int>(1 + more.size)
            out.add(f)
            out.addAll(more)
            return out
        }

        fun copy(): Places {
            val c = Places()
            c.first = first
            c.more.addAll(more)
            return c
        }

        override fun iterator(): Iterator<Int> = object : Iterator<Int> {
            private var index = -1
            override fun hasNext(): Boolean = if (index < 0) first != null else index < more.size
            override fun next(): Int {
                val value = if (index < 0) {
                    first ?: throw NoSuchElementException()
                } else {
                    more[index]
                }
                index += 1
                return value
            }
        }
    }

    /** A placed train's body span entry in [TrackHolders.bodies]. */
    data class BodySpan(val place: Int, val span: TrackSpan)

    /** Spatial index of what every train holds and claims (`GameWorld.TrackHolders`). */
    class TrackHolders(
        val ids: List<TrainID>,
        val held: MutableMap<TrainID, HeldTrack>,
        var claims: MutableMap<TrainID, Claim>,
        val tracks: MutableList<HeldTrack?>,
        val fouling: MutableList<List<TrackSpan>>,
        val owners: MutableMap<TrackResource, Places>,
        val runs: MutableMap<TrackEdgeID, MutableList<Int>>,
        val foulingByEdge: Map<TrackEdgeID, List<TrackSpan>>,
        val bodies: MutableMap<TrackEdgeID, MutableList<BodySpan>>,
        val unordered: MutableList<Int>,
        var released: MutableMap<TrainID, MutableSet<TrainID>> = HashMap(),
        var readsTheTime: Boolean = false,
    ) {
        fun copy(): TrackHolders = TrackHolders(
            ids = ids,
            held = HashMap(held),
            claims = claims.mapValuesTo(HashMap()) { it.value.copyDeep() },
            tracks = ArrayList(tracks),
            fouling = ArrayList(fouling),
            owners = owners.mapValuesTo(HashMap()) { it.value.copy() },
            runs = runs.mapValuesTo(HashMap()) { ArrayList(it.value) },
            foulingByEdge = foulingByEdge,
            bodies = bodies.mapValuesTo(HashMap()) { ArrayList(it.value) },
            unordered = ArrayList(unordered),
            released = released.mapValuesTo(HashMap()) { LinkedHashSet(it.value) },
            readsTheTime = readsTheTime,
        )

        /** Incrementally replaces the held track of the train at [place] (`replace(_:with:placed:in:)`). */
        fun replace(place: Int, track: HeldTrack, placed: Boolean, network: RailwayNetworkEngine.RailwayNetwork) {
            tracks[place]?.let { remove(it, place) }
            held[ids[place]] = track
            tracks[place] = if (placed) track else null
            fouling[place] = if (placed) add(track, place, network) else emptyList()
        }

        /** Adds [track] for the placed train at [place] and returns its fouling spans (`add(_:at:in:)`). */
        fun add(track: HeldTrack, place: Int, network: RailwayNetworkEngine.RailwayNetwork): List<TrackSpan> {
            for (resource in track.body) {
                owners.getOrPut(resource) { Places() }.insert(place)
                if (resource is TrackResource.Span) {
                    val list = bodies.getOrPut(resource.span.edge) { mutableListOf() }
                    var index = list.size
                    while (index > 0 && list[index - 1].place > place) index -= 1
                    list.add(index, BodySpan(place, resource.span))
                }
            }
            val foulingHeld = mutableListOf<TrackSpan>()
            for (resource in track.body) {
                if (resource is TrackResource.Span && network.foulingSpans[resource.span] != null) {
                    foulingHeld.add(resource.span)
                }
            }
            if (track.reserved.isOrdered) {
                for (i in 0 until track.reserved.nodeCount) {
                    owners.getOrPut(track.reservation[i]) { Places() }.insert(place)
                }
                for (edge in track.reserved.runs.edges) {
                    insertSorted(place, runs.getOrPut(edge) { mutableListOf() })
                    for (span in foulingByEdge[edge].orEmpty()) {
                        if (TrackResource.Span(span) in track.reserved) foulingHeld.add(span)
                    }
                }
            } else {
                insertSorted(place, unordered)
                for (resource in track.reservation.toSet()) {
                    owners.getOrPut(resource) { Places() }.insert(place)
                    if (resource is TrackResource.Span && network.foulingSpans[resource.span] != null) {
                        foulingHeld.add(resource.span)
                    }
                }
            }
            return foulingHeld
        }

        private fun remove(track: HeldTrack, place: Int) {
            fun disown(resource: TrackResource) {
                val p = owners[resource] ?: return
                p.remove(place)
                if (p.isEmpty) owners.remove(resource)
            }
            for (resource in track.body) {
                disown(resource)
                if (resource is TrackResource.Span) {
                    val list = bodies[resource.span.edge]
                    if (list != null) {
                        list.removeAll { it.place == place }
                        if (list.isEmpty()) bodies.remove(resource.span.edge)
                    }
                }
            }
            if (track.reserved.isOrdered) {
                for (i in 0 until track.reserved.nodeCount) {
                    disown(track.reservation[i])
                }
                for (edge in track.reserved.runs.edges) {
                    val list = runs[edge] ?: continue
                    list.removeAll { it == place }
                    if (list.isEmpty()) runs.remove(edge)
                }
            } else {
                unordered.removeAll { it == place }
                for (resource in track.reservation) {
                    disown(resource)
                }
            }
        }

        /** Structural equivalence check against rebuilt holders (`TrackHolders.matches(_:)`). */
        fun matches(other: TrackHolders): Boolean {
            fun sameHeld(a: HeldTrack?, b: HeldTrack?): Boolean {
                if (a == null || b == null) return a == null && b == null
                return a.body == b.body && a.reservation == b.reservation
            }
            if (ids != other.ids || unordered != other.unordered || runs != other.runs || released != other.released) {
                return false
            }
            if (held.size != other.held.size || held.any { (k, v) -> !sameHeld(v, other.held[k]) }) return false
            if (tracks.size != other.tracks.size || tracks.indices.any { !sameHeld(tracks[it], other.tracks[it]) }) return false
            if (fouling.size != other.fouling.size || fouling.indices.any { fouling[it].sorted() != other.fouling[it].sorted() }) {
                return false
            }
            if (owners.size != other.owners.size) return false
            for ((k, v) in owners) {
                val ov = other.owners[k] ?: return false
                if (ov.toIntList() != v.toIntList()) return false
            }
            if (bodies.size != other.bodies.size || claims.size != other.claims.size) return false
            for ((edge, standing) in bodies) {
                val others = other.bodies[edge] ?: return false
                if (standing.size != others.size) return false
                val cmp = compareBy<BodySpan>({ it.place }, { it.span })
                if (standing.sortedWith(cmp) != others.sortedWith(cmp)) return false
                if (standing.map { it.place } != others.map { it.place }) return false
            }
            for ((id, claim) in claims) {
                val oc = other.claims[id] ?: return false
                if (oc.train != claim.train || oc.foulingWaiting != claim.foulingWaiting ||
                    !oc.cover.matches(claim.cover) || !oc.awaited.matches(claim.awaited)
                ) {
                    return false
                }
            }
            return true
        }

        fun isOther(place: Int, id: TrainID, among: Set<TrainID>?): Boolean =
            tracks[place] != null && ids[place] != id && (among == null || ids[place] in among)

        /** First place holding or fouling [cover] (`TrackHolders.firstHolding(_:except:among:fouling:in:)`). */
        fun firstHolding(
            cover: RouteResourcesEngine.TrackCover,
            except: TrainID,
            among: Set<TrainID>?,
            fouling: Boolean,
            network: RailwayNetworkEngine.RailwayNetwork,
        ): Int? {
            var first = ids.size
            for (node in cover.nodes) {
                val places = owners[node] ?: continue
                for (place in places) {
                    if (place < first && isOther(place, except, among)) first = place
                }
            }
            for (place in unordered) {
                if (place >= first) break
                if (!isOther(place, except, among)) continue
                if (tracks[place]!!.reservation.any { it in cover }) {
                    first = place
                    break
                }
            }
            for (edge in cover.edges) {
                for (body in bodies[edge].orEmpty()) {
                    if (body.place < first && isOther(body.place, except, among) && TrackResource.Span(body.span) in cover) {
                        first = body.place
                    }
                }
                val holding = runs[edge] ?: continue
                val bounds = cover.bounds(edge) ?: continue
                for (place in holding) {
                    if (place >= first) break
                    if (!isOther(place, except, among)) continue
                    val spans = tracks[place]!!.reserved.spans(edge, bounds.low, bounds.high)!!
                    if (spans.any { it in cover }) {
                        first = place
                        break
                    }
                }
            }
            if (fouling) {
                for (place in 0 until first) {
                    if (!isOther(place, except, among)) continue
                    if (this.fouling[place].any { span ->
                            network.foulingSpans.getValue(span).any { TrackResource.Span(it) in cover }
                        }
                    ) {
                        first = place
                        break
                    }
                }
            }
            return if (first < ids.size) first else null
        }

        /** Per-place flags of trains holding or fouling [cover] (`TrackHolders.holding(_:except:fouling:in:)`). */
        fun holding(
            cover: RouteResourcesEngine.TrackCover,
            except: TrainID,
            fouling: Boolean,
            network: RailwayNetworkEngine.RailwayNetwork,
        ): BooleanArray {
            val result = BooleanArray(tracks.size)
            for (node in cover.nodes) {
                val places = owners[node] ?: continue
                for (place in places) {
                    if (isOther(place, except, null)) result[place] = true
                }
            }
            for (place in unordered) {
                if (!result[place] && isOther(place, except, null) && tracks[place]!!.reservation.any { it in cover }) {
                    result[place] = true
                }
            }
            for (edge in cover.edges) {
                for (body in bodies[edge].orEmpty()) {
                    if (!result[body.place] && isOther(body.place, except, null) && TrackResource.Span(body.span) in cover) {
                        result[body.place] = true
                    }
                }
                val heldPlaces = runs[edge] ?: continue
                val bounds = cover.bounds(edge) ?: continue
                for (place in heldPlaces) {
                    if (!result[place] && isOther(place, except, null)) {
                        val spans = tracks[place]!!.reserved.spans(edge, bounds.low, bounds.high)!!
                        if (spans.any { it in cover }) result[place] = true
                    }
                }
            }
            if (fouling) {
                for (place in tracks.indices) {
                    if (!result[place] && isOther(place, except, null)) {
                        if (this.fouling[place].any { span ->
                                network.foulingSpans.getValue(span).any { TrackResource.Span(it) in cover }
                            }
                        ) {
                            result[place] = true
                        }
                    }
                }
            }
            return result
        }

        /** Whether [claim]'s train waits for any resource covered by [forAnyIn] (`TrackHolders.waits(_:forAnyIn:)`). */
        fun waits(claim: Claim, forAnyIn: RouteResourcesEngine.TrackCover): Boolean {
            if (forAnyIn.nodes.any { waits(claim, it) }) return true
            for (edge in forAnyIn.edges) {
                val ours = forAnyIn.bounds(edge) ?: continue
                val theirs = claim.awaited.bounds(edge) ?: continue
                val low = maxOf(ours.low, theirs.low)
                val high = minOf(ours.high, theirs.high)
                class Cursor(val spans: List<TrackResource>, var next: Int = 0)
                val reserved = mutableListOf<Cursor>()
                for (place in runs[edge].orEmpty()) {
                    if (ids[place] != claim.train) {
                        val spans = tracks[place]!!.reserved.spans(edge, low, high)!!
                        reserved.add(Cursor(spans))
                    }
                }
                val hit = forAnyIn.anySpan(edge, from = low, to = high) { span ->
                    val resource = TrackResource.Span(span)
                    if (resource !in claim.awaited) return@anySpan false
                    if (owners[resource]?.any { ids[it] != claim.train } == true) return@anySpan false
                    for (cursor in reserved) {
                        while (cursor.next < cursor.spans.size && cursor.spans[cursor.next] < resource) {
                            cursor.next += 1
                        }
                        if (cursor.next < cursor.spans.size && cursor.spans[cursor.next] == resource) {
                            return@anySpan false
                        }
                    }
                    true
                }
                if (hit) return true
            }
            return false
        }

        /** First train holding, fouling, or waiting for [cover] (`TrackHolders.firstHolder(of:except:in:)`). */
        fun firstHolder(
            cover: RouteResourcesEngine.TrackCover,
            except: TrainID,
            network: RailwayNetworkEngine.RailwayNetwork,
        ): TrainID? {
            var first = firstHolding(cover, except = except, among = null, fouling = true, network = network) ?: ids.size
            for (place in 0 until first) {
                if (!isOther(place, except, null)) continue
                val claim = claims[ids[place]] ?: continue
                if (!binds(claim, except)) continue
                val waited = waits(claim, forAnyIn = cover) || claim.foulingWaiting.any { span ->
                    network.foulingSpans.getValue(span).any { TrackResource.Span(it) in cover }
                }
                if (waited) {
                    first = place
                    break
                }
            }
            return if (first < ids.size) ids[first] else null
        }

        /** Whether train [id] holds any resource of [claim]'s route (`TrackHolders.holdsAny(of:_:)`). */
        fun holdsAny(claim: Claim, id: TrainID): Boolean {
            val own = held[id] ?: return false
            if (own.body.any { claim.routeContains(it) }) return true
            if (!own.reserved.isOrdered) return own.reservation.any { claim.routeContains(it) }
            for (i in 0 until own.reserved.nodeCount) {
                if (claim.routeContains(own.reservation[i])) return true
            }
            for (edge in claim.cover.edges) {
                if (own.reserved.runs[edge] == null) continue
                val bounds = claim.cover.bounds(edge) ?: continue
                val spans = own.reserved.spans(edge, bounds.low, bounds.high)!!
                if (spans.any { claim.routeContains(it) }) return true
            }
            return false
        }

        /** Whether [claim] binds train [id] (`TrackHolders.binds(_:_:)`). */
        fun binds(claim: Claim, id: TrainID): Boolean =
            !holdsAny(claim, id) && !goesFirst(id, before = claim) && released[claim.train]?.contains(id) != true

        private fun goesFirst(id: TrainID, before: Claim): Boolean {
            val own = claims[id] ?: return false
            val ends = own.rest.any { before.routeContains(it) }
            if (ends != before.rest.any { own.routeContains(it) }) return !ends
            return id < before.train
        }

        /** Copy of these holders without claims of [followers] (`TrackHolders.ignoringClaims(of:)`). */
        fun ignoringClaims(followers: Set<TrainID>): TrackHolders = TrackHolders(
            ids = ids,
            held = held,
            claims = claims.filterKeys { it !in followers }.toMutableMap(),
            tracks = tracks,
            fouling = fouling,
            owners = owners,
            runs = runs,
            foulingByEdge = foulingByEdge,
            bodies = bodies,
            unordered = unordered,
            released = released,
            readsTheTime = readsTheTime,
        )

        /** Whether [claim]'s train waits for [resource] (`TrackHolders.waits(_:for:)`). */
        fun waits(claim: Claim, resource: TrackResource): Boolean =
            resource in claim.awaited && !isHeld(resource, except = claim.train, among = null)

        /** Gathered resources waited for by [id], or `null` (`TrackHolders.waiting(of:)`). */
        fun waiting(id: TrainID): Set<TrackResource>? =
            claims[id]?.let { claim ->
                claim.awaited.resources.filterTo(LinkedHashSet()) { !isHeld(it, except = id, among = null) }
            }

        /** Whether [claim] waits for any of [resources] or a span fouling them (`TrackHolders.waits(_:forAnyOf:in:)`). */
        fun waits(
            claim: Claim,
            resources: Set<TrackResource>,
            network: RailwayNetworkEngine.RailwayNetwork,
        ): Boolean {
            if (resources.any { waits(claim, it) }) return true
            return claim.foulingWaiting.any { span ->
                network.foulingSpans.getValue(span).any { TrackResource.Span(it) in resources }
            }
        }

        /** Whether any placed train other than [except] (and in [among]) holds [resource] (`TrackHolders.isHeld`). */
        fun isHeld(resource: TrackResource, except: TrainID, among: Set<TrainID>?): Boolean {
            fun other(place: Int): Boolean = ids[place] != except && (among == null || ids[place] in among)
            if (owners[resource]?.any(::other) == true) return true
            if (resource !is TrackResource.Span) return false
            val holding = runs[resource.span.edge] ?: return false
            return holding.any { other(it) && resource in tracks[it]!!.reserved }
        }

        /** First place below [limit] holding [resource] (`TrackHolders.firstHolder(of:except:below:)`). */
        fun firstHolderBelow(resource: TrackResource, except: TrainID, limit: Int): Int? {
            var first: Int? = null
            val ownerPlaces = owners[resource]
            if (ownerPlaces != null) {
                for (place in ownerPlaces) {
                    if (place < (first ?: limit) && ids[place] != except) first = place
                }
            }
            if (resource is TrackResource.Span) {
                val holding = runs[resource.span.edge]
                if (holding != null) {
                    for (place in holding) {
                        if (place >= (first ?: limit)) break
                        if (ids[place] != except && resource in tracks[place]!!.reserved) {
                            first = place
                            break
                        }
                    }
                }
            }
            return first
        }
    }

    /** Track blocked for train [id] by other trains (`GameWorld.BlockedTrack`). */
    class BlockedTrack(
        val holders: TrackHolders,
        val id: TrainID,
        val among: Set<TrainID>?,
        val waiting: List<Claim>,
    ) {
        operator fun contains(resource: TrackResource): Boolean =
            holders.isHeld(resource, except = id, among = among) || waiting.any { holders.waits(it, resource) }

        val isEmpty: Boolean
            get() = waiting.isEmpty() && holders.ids.indices.none { place ->
                holders.tracks[place] != null && holders.ids[place] != id && (among == null || holders.ids[place] in among)
            }

        /** Whether any track of [cover] is blocked or fouls blocked track (`BlockedTrack.blocks(_:in:)`). */
        fun blocks(cover: RouteResourcesEngine.TrackCover, network: RailwayNetworkEngine.RailwayNetwork): Boolean =
            holders.firstHolding(cover, except = id, among = among, fouling = false, network = network) != null ||
                blocksUnheld(cover, network)

        /**
         * Allocation-free single-stretch [blocks] (`BlockedTrack.blocks(_:in:foulingEnds:)`,
         * decision 1199).
         */
        fun blocks(
            stretch: RouteResourcesEngine.TrackStretch,
            network: RailwayNetworkEngine.RailwayNetwork,
            foulingEnds: ByteArray? = null,
        ): Boolean {
            val edgeID = stretch.traversal.edge
            val edgeIndex = network.edgeIndex(edgeID) ?: return false
            val edge = network.edges[edgeIndex]
            val length = edge.length
            val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
            val low = if (forward) stretch.from else Math.subtractExact(length, stretch.to)
            val high = if (forward) stretch.to else Math.subtractExact(length, stretch.from)
            val hasTable = foulingEnds != null && foulingEnds.size == network.edges.size
            fun isFoulingNode(node: TrackNodeID, from: Boolean): Boolean {
                if (hasTable) return (foulingEnds[edgeIndex].toInt() and (if (from) 1 else 2)) != 0
                val nodeIdx = network.nodeIndex(node) ?: return false
                val ends = network.nodes[nodeIdx].ends
                val endIdx = ends.indexOfFirst { it.edge == edgeID }
                if (endIdx < 0) return false
                val exits = ends[endIdx].exits
                return ends.any { it.edge != edgeID && it.edge !in exits }
            }
            val touchesFrom = (if (forward) stretch.from == 0L else stretch.to == length) ||
                (low < RailwayNetworkEngine.JUNCTION_ZONE && isFoulingNode(edge.from, from = true))
            if (touchesFrom && TrackResource.Node(edge.from) in this) return true
            val touchesTo = (if (forward) stretch.to == length else stretch.from == 0L) ||
                (Math.subtractExact(length, high) < RailwayNetworkEngine.JUNCTION_ZONE && isFoulingNode(edge.to, from = false))
            if (touchesTo && TrackResource.Node(edge.to) in this) return true

            val edgeSpans = network.spans(of = edgeID, length = length)
            fun inEdgeSpans(span: TrackSpan): Boolean {
                var lo = 0
                var hi = edgeSpans.size
                while (lo < hi) {
                    val mid = (lo + hi) ushr 1
                    if (edgeSpans[mid] < span) lo = mid + 1 else hi = mid
                }
                return lo < edgeSpans.size && edgeSpans[lo] == span
            }
            for (place in holders.unordered) {
                if (!holders.isOther(place, id, among)) continue
                for (resource in holders.tracks[place]!!.reservation) {
                    if (resource is TrackResource.Span && resource.span.edge == edgeID &&
                        RouteResourcesEngine.TrackCover.covers(low, high, resource.span, length) &&
                        inEdgeSpans(resource.span)
                    ) {
                        return true
                    }
                }
            }
            for (body in holders.bodies[edgeID].orEmpty()) {
                if (!holders.isOther(body.place, id, among)) continue
                if (RouteResourcesEngine.TrackCover.covers(low, high, body.span, length) && inEdgeSpans(body.span)) {
                    return true
                }
            }
            holders.runs[edgeID]?.let { holding ->
                for (place in holding) {
                    if (!holders.isOther(place, id, among)) continue
                    for (resource in holders.tracks[place]!!.reserved.spans(edgeID, low, high)!!) {
                        if (resource is TrackResource.Span &&
                            RouteResourcesEngine.TrackCover.covers(low, high, resource.span, length) &&
                            inEdgeSpans(resource.span)
                        ) {
                            return true
                        }
                    }
                }
            }
            if (waiting.isNotEmpty()) {
                for (claim in waiting) {
                    val theirs = claim.awaited.bounds(edgeID) ?: continue
                    val lo = maxOf(low, theirs.low)
                    val hi = minOf(high, theirs.high)
                    class Cursor(val spans: List<TrackResource>, var next: Int = 0)
                    val reserved = mutableListOf<Cursor>()
                    for (place in holders.runs[edgeID].orEmpty()) {
                        if (holders.ids[place] != claim.train) {
                            reserved.add(Cursor(holders.tracks[place]!!.reserved.spans(edgeID, lo, hi)!!))
                        }
                    }
                    var lower = 0
                    var upper = edgeSpans.size
                    while (lower < upper) {
                        val mid = (lower + upper) ushr 1
                        if (edgeSpans[mid].end < lo) lower = mid + 1 else upper = mid
                    }
                    for (i in lower until edgeSpans.size) {
                        val span = edgeSpans[i]
                        if (span.start > hi) break
                        if (!RouteResourcesEngine.TrackCover.covers(low, high, span, length)) continue
                        val resource = TrackResource.Span(span)
                        if (resource !in claim.awaited) continue
                        if (holders.owners[resource]?.any { holders.ids[it] != claim.train } == true) continue
                        var heldByOther = false
                        for (cursor in reserved) {
                            while (cursor.next < cursor.spans.size && cursor.spans[cursor.next] < resource) {
                                cursor.next += 1
                            }
                            if (cursor.next < cursor.spans.size && cursor.spans[cursor.next] == resource) {
                                heldByOther = true
                                break
                            }
                        }
                        if (!heldByOther) return true
                    }
                }
            }
            holders.foulingByEdge[edgeID]?.let { fouling ->
                for (span in fouling) {
                    if (RouteResourcesEngine.TrackCover.covers(low, high, span, length) && inEdgeSpans(span)) {
                        if (network.foulingSpans.getValue(span).any { TrackResource.Span(it) in this }) return true
                    }
                }
            }
            return false
        }

        /** Whether unheld track of [cover] is waited for or fouls blocked track (`blocksUnheld`). */
        fun blocksUnheld(cover: RouteResourcesEngine.TrackCover, network: RailwayNetworkEngine.RailwayNetwork): Boolean {
            if (waiting.any { holders.waits(it, forAnyIn = cover) }) return true
            for (edge in cover.edges) {
                for (span in holders.foulingByEdge[edge].orEmpty()) {
                    if (TrackResource.Span(span) in cover &&
                        network.foulingSpans.getValue(span).any { TrackResource.Span(it) in this }
                    ) {
                        return true
                    }
                }
            }
            return false
        }

        /** All blocked resources materialized (`BlockedTrack.resources`). */
        val resources: Set<TrackResource>
            get() {
                val out = LinkedHashSet<TrackResource>()
                for (place in holders.ids.indices) {
                    if (holders.ids[place] == id || (among != null && holders.ids[place] !in among)) continue
                    val track = holders.tracks[place] ?: continue
                    out.addAll(track.body)
                    out.addAll(track.reservation)
                }
                for (claim in waiting) {
                    out.addAll(holders.waiting(claim.train)!!)
                }
                return out
            }
    }

    // endregion

    // region Reserving & departure rules

    /** Reserves a route for [candidate] (`GameWorld.reserving(_:following:)`). */
    fun reserving(
        world: World,
        candidate: Train,
        following: Boolean = false,
        ops: Ops = Ops.DEFAULT,
    ): Reserving = reserving(world, candidate, following, DirectionMemo(), ops)

    /** Memoized [reserving] (`GameWorld.reserving(_:following:memo:)`). */
    fun reserving(
        world: World,
        candidate: Train,
        following: Boolean = false,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Reserving = reservingInternal(world, candidate, following, advancingBehindStanding = false, memo = memo, ops = ops)

    private fun reservingInternal(
        world: World,
        candidate: Train,
        following: Boolean,
        advancingBehindStanding: Boolean,
        memo: DirectionMemo,
        ops: Ops,
    ): Reserving {
        if (!world.isTrafficControlEnabled) return Reserving.Granted(candidate)
        val route = routeStretches(world.network, candidate)
        if (route.moves && world.blockSections) {
            followerCutOff(world, candidate, route.stretches, memo, ops)?.let { return Reserving.Held(it) }
            ops.trainFillingTheEnd(candidate, route.stretches, memo)?.let { return Reserving.Held(it) }
        }
        var precomputedEnvelopes: RouteFollowingEngine.AuthorityEnvelopes? = null
        if (route.moves && world.blockSections &&
            candidate.execution is ServiceDwellExecution.TravellingToStop &&
            ops.followsRealTimetable(candidate)
        ) {
            val envelopes = RouteFollowingEngine.authorityEnvelopes(world, candidate, route.stretches)
            precomputedEnvelopes = envelopes
            val end = ops.approachEnd(candidate, envelopes)
            val limit = if (end != null) ops.approachLimit(candidate, envelopes, memo.paths) else null
            if (end != null && limit != null) {
                opposingApproachCutOff(world, candidate, route.stretches, memo, ops)?.let { return Reserving.Held(it) }
                return ops.reservingApproach(candidate, envelopes, end, limit, following, advancingBehindStanding, memo)
            }
        }
        val foulingEnds = foulingEndsTable(world.network, memo.paths)
        val envelope = RouteResourcesEngine.cover(
            world.network,
            bodyStretches(world.network, candidate) + route.stretches,
            foulingEnds,
        )
        val currentHolder = holder(world.network, envelope, except = candidate.id, holders = trackHolders(world, memo, ops))
        if (currentHolder != null) {
            if (following && route.moves &&
                (world.blockSections || RouteFollowingEngine.routeLength(world, candidate) <= APPROACH_REACH ||
                    !ops.runsOnSingleTrack(candidate, route.stretches, memo))
            ) {
                val limit = if (world.blockSections &&
                    candidate.execution is ServiceDwellExecution.TravellingToStop &&
                    ops.followsRealTimetable(candidate)
                ) {
                    val envelopes = precomputedEnvelopes ?: RouteFollowingEngine.authorityEnvelopes(world, candidate, route.stretches)
                    precomputedEnvelopes = envelopes
                    ops.approachLimit(candidate, envelopes, memo.paths) ?: Long.MAX_VALUE
                } else {
                    Long.MAX_VALUE
                }
                RouteFollowingEngine.followingAuthority(
                    world = world,
                    candidate = candidate,
                    route = envelope,
                    limit = limit,
                    precomputed = precomputedEnvelopes,
                    advancingBehindStanding = advancingBehindStanding,
                    memo = memo,
                    ops = ops,
                )?.let { return Reserving.Granted(it) }
            }
            return Reserving.Held(currentHolder)
        }
        var train = candidate.copy(reservation = if (route.moves) envelope.resources.toSet().sorted() else emptyList())
        if (route.moves && candidate.execution is ServiceDwellExecution.TravellingToStop && ops.followsRealTimetable(candidate)) {
            val envelopes = precomputedEnvelopes ?: RouteFollowingEngine.authorityEnvelopes(world, candidate, route.stretches)
            val isWhole = ops.longLegLimit(candidate, envelopes, memo.paths) != null &&
                ops.singleTrackAhead(envelopes, memo.paths)
            val limit = if (isWhole) {
                ops.homeLimit(candidate, envelopes)
            } else {
                ops.approachLimit(candidate, envelopes, memo.paths)
            }
            if (limit != null) {
                train = train.copy(reservation = RouteFollowingEngine.authorityEnvelope(world.network, envelopes, limit).sorted())
            }
        }
        return Reserving.Granted(train)
    }

    /** Decision 577: whole-route reservation ignoring claims of [followers] (`reserving(_:ignoringClaimsOf:memo:)`). */
    fun reservingIgnoringClaims(
        world: World,
        candidate: Train,
        followers: Set<TrainID>,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Reserving? {
        if (!world.isTrafficControlEnabled || world.blockSections) return null
        val route = routeStretches(world.network, candidate)
        if (!route.moves) return null
        val envelope = RouteResourcesEngine.cover(world.network, bodyStretches(world.network, candidate) + route.stretches)
        val holders = trackHolders(world, memo, ops).ignoringClaims(followers)
        holder(world.network, envelope, except = candidate.id, holders = holders)?.let { return Reserving.Held(it) }
        return Reserving.Granted(candidate.copy(reservation = envelope.resources.toSet().sorted()))
    }

    /** Decision 562 / 1112 / 1199: lowest-ID following train [candidate] would cut off (`followerCutOff`). */
    fun followerCutOff(
        world: World,
        candidate: Train,
        routeStretches: List<RouteResourcesEngine.TrackStretch>? = null,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrainID? {
        val exec = candidate.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        val index = followingIndex(world, memo)
        if (index.count <= 0) return null
        val stretches = routeStretches ?: routeStretches(world.network, candidate).stretches
        val stops = RouteFollowingEngine.stopping(world, candidate, stretches)
        val places = mutableListOf<Int>()
        val seenEdges = mutableListOf<TrackEdgeID>()
        for (resource in stops.occupied) {
            when (resource) {
                is TrackResource.Span -> if (resource.span.edge !in seenEdges) {
                    seenEdges.add(resource.span.edge)
                    index.byEdge[resource.span.edge]?.let(places::addAll)
                }

                is TrackResource.Node -> index.byNode[resource]?.let(places::addAll)
            }
        }
        for (resource in stops.fouling) {
            index.byNode[resource]?.let(places::addAll)
        }
        val result: TrainID?
        if (places.isEmpty()) {
            result = null
        } else {
            if (places.size > 1) places.sort()
            val next = if (candidate.timetable[exec.stop].reverses) null else candidate.callAfter(exec.stop, exec.cycle)
            var standing: List<TrackResource>? = null
            var path: RouteResourcesEngine.TrackCover? = null
            var arrived: Train? = null
            var kept: List<List<TrackResource>>? = null
            var found: TrainID? = null
            var lastPlace = -1
            for (place in places) {
                if (place == lastPlace) continue
                lastPlace = place
                val other = world.trains[place]
                if (other.id == candidate.id || other.position == null) continue
                val entry = index.entries[place] ?: continue
                val (envelopes, route) = entry
                if (!stops.isOn(route)) continue
                if (standing == null) standing = RouteFollowingEngine.occupied(world.network, candidate)
                if (standing.any { it in route }) continue
                if (path == null) {
                    path = RouteResourcesEngine.cover(world.network, stretches, foulingEndsTable(world.network, memo.paths))
                }
                if (RouteFollowingEngine.occupied(world.network, other).any { it in path }) continue
                fun waitsForCandidate(): Boolean {
                    val k = kept ?: keptStanding(world, candidate, standing, memo).also { kept = it }
                    return k.any { track -> track.any { it in route } }
                }
                if (next == null) {
                    if (ops.pullOutLeavesBefore(candidate, other, memo.paths)) continue
                    if (waitsForCandidate()) continue
                    found = other.id
                    break
                }
                if (arrived == null) {
                    val cleared = candidate.copy(reservation = emptyList())
                    var routeLen = 0L
                    for (stretch in stretches) {
                        val delta = Math.subtractExact(stretch.to, stretch.from)
                        val sum = routeLen + delta
                        val overflow = ((routeLen xor sum) and (delta xor sum)) < 0L
                        routeLen = if (overflow) Long.MAX_VALUE else sum
                    }
                    val end = RouteFollowingEngine.travelling(world, cleared, routeLen, memo)
                    arrived = cleared.copy(
                        position = end.position,
                        movement = cleared.movement.copy(cursor = end.cursor),
                    )
                }
                if (followerWaitsInTheWay(
                        world = world,
                        follower = other,
                        train = arrived,
                        station = candidate.timetable[next.stop].station,
                        envelopes = envelopes,
                        paths = memo.paths,
                        ops = ops,
                    ) && !waitsForCandidate()
                ) {
                    found = other.id
                    break
                }
            }
            result = found
        }
        world.answerAudit?.let { audit ->
            audit.checked += 1
            val again = bruteForceFollowerCutOff(world, candidate, memo, ops)
            require(again == result) { "indexed followerCutOff does not match full scan" }
        }
        return result
    }

    /** Decision 1363 / 1601 / 1752 / 2565: opposing train on a long leg's moving approach window (`opposingApproachCutOff`). */
    fun opposingApproachCutOff(
        world: World,
        candidate: Train,
        stretches: List<RouteResourcesEngine.TrackStretch>,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrainID? {
        val index = followingIndex(world, memo)
        if (index.count <= 0) return null
        val places = mutableListOf<Int>()
        val seenEdges = HashSet<TrackEdgeID>()
        val opposingTraversals = HashSet<TrackTraversal>()
        for (stretch in stretches) {
            opposingTraversals.add(stretch.traversal.reversed)
            if (seenEdges.add(stretch.traversal.edge)) {
                index.byEdge[stretch.traversal.edge]?.let(places::addAll)
            }
        }
        if (places.isEmpty()) return null
        if (places.size > 1) places.sort()
        var standing: List<TrackResource>? = null
        var path: RouteResourcesEngine.TrackCover? = null
        var kept: List<List<TrackResource>>? = null
        var reach: Long? = null
        var singles: Set<TrackEdgeID> = emptySet()
        var lastPlace = -1
        for (place in places) {
            if (place == lastPlace) continue
            lastPlace = place
            val other = world.trains[place]
            if (other.id == candidate.id || other.position == null) continue
            val entry = index.entries[place] ?: continue
            if (entry.envelopes.length <= APPROACH_REACH) continue
            if (reach == null) {
                reach = if (ops.crossesAtLoops(candidate) && ops.runsOnSingleTrack(candidate, stretches, memo)) {
                    CROSSING_SHARED_TRACK
                } else {
                    APPROACH_REACH
                }
                if (!world.realisticOperation && ops.crossesAtLoops(candidate)) singles = ops.singleTrack(memo.paths)
            }
            var opposingLength = 0L
            var onSingleTrack = 0L
            for (stretch in entry.envelopes.stretches) {
                if (stretch.traversal !in opposingTraversals) continue
                opposingLength += Math.subtractExact(stretch.to, stretch.from) // matches Swift &+=
                if (stretch.traversal.edge in singles) onSingleTrack += Math.subtractExact(stretch.to, stretch.from)
                if (opposingLength > reach || onSingleTrack > CROSSING_SHARED_TRACK) break
            }
            if (opposingLength <= reach && onSingleTrack <= CROSSING_SHARED_TRACK) continue
            val route = entry.cover
            if (standing == null) standing = RouteFollowingEngine.occupied(world.network, candidate)
            if (standing.any { it in route } && !standsOnTheBerth(other, candidate)) continue
            if (path == null) {
                path = RouteResourcesEngine.cover(world.network, stretches, foulingEndsTable(world.network, memo.paths))
            }
            if (RouteFollowingEngine.occupied(world.network, other).any { it in path }) continue
            if (kept == null) kept = keptStanding(world, candidate, standing, memo)
            if (kept.any { track -> track.any { it in route } }) continue
            return other.id
        }
        return null
    }

    /** Decision 1601: whether [candidate] stands on the final berth edge of [other] (`standsOnTheBerth`). */
    fun standsOnTheBerth(other: Train, candidate: Train): Boolean {
        val berth = other.movement.edges.lastOrNull() ?: return false
        val pos = candidate.position ?: return false
        return pos.traversal.edge == berth
    }

    /** Decision 1199: maintains incremental spatial index of following trains (`followingIndex(memo:)`). */
    fun followingIndex(world: World, memo: DirectionMemo): FollowingIndex {
        fun addEntry(cover: RouteResourcesEngine.TrackCover, place: Int, index: FollowingIndex) {
            for (edge in cover.edges) insertSorted(place, index.byEdge.getOrPut(edge) { mutableListOf() })
            for (node in cover.nodes) insertSorted(place, index.byNode.getOrPut(node) { mutableListOf() })
            index.count += 1
        }
        fun removeEntry(cover: RouteResourcesEngine.TrackCover, place: Int, index: FollowingIndex) {
            for (edge in cover.edges) {
                val list = index.byEdge[edge] ?: continue
                list.removeAll { it == place }
                if (list.isEmpty()) index.byEdge.remove(edge)
            }
            for (node in cover.nodes) {
                val list = index.byNode[node] ?: continue
                list.removeAll { it == place }
                if (list.isEmpty()) index.byNode.remove(node)
            }
            index.count -= 1
        }
        val existing = memo.followingIndex
        if (existing != null && existing.trains.size == world.trains.size) {
            if (existing.trains == world.trains) return existing
            var sameIDs = true
            val differing = mutableListOf<Int>()
            for (place in world.trains.indices) {
                if (existing.trains[place] != world.trains[place]) {
                    if (existing.trains[place].id != world.trains[place].id) {
                        sameIDs = false
                        break
                    }
                    differing.add(place)
                }
            }
            if (sameIDs) {
                for (place in differing) {
                    val oldTrain = existing.trains[place]
                    val newTrain = world.trains[place]
                    existing.trains[place] = newTrain
                    if (AuthorityKey.of(oldTrain) == AuthorityKey.of(newTrain)) continue
                    existing.entries[place]?.let { old ->
                        removeEntry(old.cover, place, existing)
                        existing.entries[place] = null
                    }
                    if (newTrain.position != null) {
                        val auth = RouteFollowingEngine.authority(world, newTrain, memo)
                        if (auth != null) {
                            val cover = followingCover(world, newTrain, auth.envelopes, memo)
                            existing.entries[place] = FollowingEntry(auth.envelopes, cover)
                            addEntry(cover, place, existing)
                        }
                    }
                }
                return existing
            }
        }
        val fresh = FollowingIndex(
            trains = ArrayList(world.trains),
            entries = MutableList(world.trains.size) { null },
        )
        for (place in world.trains.indices) {
            val train = world.trains[place]
            if (train.position == null) continue
            val auth = RouteFollowingEngine.authority(world, train, memo) ?: continue
            val cover = followingCover(world, train, auth.envelopes, memo)
            fresh.entries[place] = FollowingEntry(auth.envelopes, cover)
            addEntry(cover, place, fresh)
        }
        memo.followingIndex = fresh
        return fresh
    }

    private fun bruteForceFollowerCutOff(
        world: World,
        candidate: Train,
        memo: DirectionMemo,
        ops: Ops,
    ): TrainID? {
        val exec = candidate.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        val next = if (candidate.timetable[exec.stop].reverses) null else candidate.callAfter(exec.stop, exec.cycle)
        val standing = RouteFollowingEngine.occupied(world.network, candidate)
        val path = RouteResourcesEngine.cover(world.network, routeStretches(world.network, candidate).stretches)
        var arrived: Train? = null
        var stops: RouteFollowingEngine.Stopping? = null
        var kept: List<List<TrackResource>>? = null
        for (other in world.trains) {
            if (other.id == candidate.id || other.position == null) continue
            val auth = RouteFollowingEngine.authority(world, other, memo) ?: continue
            val route = followingCover(world, other, auth.envelopes, memo)
            if (standing.any { it in route } || RouteFollowingEngine.occupied(world.network, other).any { it in path }) continue
            if (stops == null) stops = RouteFollowingEngine.stopping(world, candidate)
            if (!stops.isOn(route)) continue
            fun waitsForCandidate(): Boolean {
                val k = kept ?: keptStanding(world, candidate, standing, memo).also { kept = it }
                return k.any { track -> track.any { it in route } }
            }
            if (next == null) {
                if (ops.pullOutLeavesBefore(candidate, other, memo.paths)) continue
                if (waitsForCandidate()) continue
                return other.id
            }
            if (arrived == null) {
                val cleared = candidate.copy(reservation = emptyList())
                val end = RouteFollowingEngine.travelling(world, cleared, RouteFollowingEngine.routeLength(world, candidate), memo)
                arrived = cleared.copy(
                    position = end.position,
                    movement = cleared.movement.copy(cursor = end.cursor),
                )
            }
            if (followerWaitsInTheWay(
                    world = world,
                    follower = other,
                    train = arrived,
                    station = candidate.timetable[next.stop].station,
                    envelopes = auth.envelopes,
                    paths = PathMemo(),
                    ops = ops,
                ) && !waitsForCandidate()
            ) {
                return other.id
            }
        }
        return null
    }

    /** Decision 1112: trains stuck transitively waiting behind [candidate] (`keptStanding`). */
    fun keptStanding(
        world: World,
        candidate: Train,
        standing: List<TrackResource>,
        memo: DirectionMemo,
    ): List<List<TrackResource>> {
        data class Waiting(val cover: RouteResourcesEngine.TrackCover, val track: List<TrackResource>)
        val waiting = mutableListOf<Waiting>()
        for (train in world.trains) {
            if (train.id == candidate.id || train.position == null) continue
            if (train.execution !is ServiceDwellExecution.TravellingToStop) continue
            val step = RouteFollowingEngine.travelling(world, train, 1L, memo)
            if (step.position != train.position || step.cursor != train.movement.cursor) continue
            waiting.add(Waiting(envelopeCover(world, train, memo), RouteFollowingEngine.occupied(world.network, train)))
        }
        val kept = mutableListOf<List<TrackResource>>()
        val blocking = mutableListOf(standing)
        while (blocking.isNotEmpty()) {
            val track = blocking.removeAt(blocking.size - 1)
            var index = 0
            while (index < waiting.size) {
                if (track.any { it in waiting[index].cover }) {
                    kept.add(waiting[index].track)
                    blocking.add(waiting[index].track)
                    waiting.removeAt(index)
                } else {
                    index += 1
                }
            }
        }
        return kept
    }

    /** Whether [train] on [follower]'s route goes back past where [follower] will wait (`followerWaitsInTheWay`). */
    fun followerWaitsInTheWay(
        world: World,
        follower: Train,
        train: Train,
        station: StationID,
        envelopes: RouteFollowingEngine.AuthorityEnvelopes,
        paths: PathMemo = PathMemo(),
        ops: Ops = Ops.DEFAULT,
    ): Boolean {
        val pos = train.position ?: return false
        val length = world.network.edge(pos.traversal.edge)?.length ?: return false
        val along = Math.subtractExact(length, pos.offset)
        val rev = pos.traversal.reversed
        val index = envelopes.stretches.indexOfFirst { it.traversal == rev && it.from <= along && along <= it.to }
        if (index < 0) return false
        fun startOf(i: Int): Long = if (i == 0) 0L else envelopes.ends[i - 1]
        val head = Math.subtractExact(Math.addExact(startOf(index), along), envelopes.stretches[index].from)
        var shared = index
        val onward = ops.pathMemoized(pos, station, train.length, paths)
        if (onward != null) {
            for (step in onward.traversals) {
                if (shared <= 0 || envelopes.stretches[shared - 1].traversal != step.reversed) break
                shared -= 1
            }
        }
        if (shared == 0) return true
        val target = Math.subtractExact(head, RouteFollowingEngine.FOLLOWING_GAP)
        return RouteFollowingEngine.blockBoundaryAtOrBefore(world.network, envelopes, target) > startOf(shared)
    }

    /** Departure reservation including fair turn-taking (`GameWorld.reservingDeparture`, decision 57 / 718). */
    fun reservingDeparture(
        world: World,
        candidate: Train,
        memo: DirectionMemo = DirectionMemo(),
        ops: Ops = Ops.DEFAULT,
    ): Reserving {
        val taken = takingDeparture(world, candidate, memo, ops)
        if (taken is Reserving.Granted) {
            ops.turnOwed(taken.train, memo)?.let { return Reserving.Held(it) }
        }
        return taken
    }

    /** Departure reservation before turn-taking (`GameWorld.takingDeparture`, decision 740 / 1626). */
    fun takingDeparture(
        world: World,
        candidate: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Reserving {
        val listed = ops.listedDepartures(candidate, memo.paths)
        if (listed != null) {
            var first: Reserving? = null
            for (departure in listed) {
                val taken = reserving(world, departure, following = true, memo = memo, ops = ops)
                if (taken is Reserving.Granted) return taken
                if (first == null) first = taken
            }
            if (world.blockSections) {
                for (departure in listed) {
                    val taken = reservingInternal(
                        world,
                        departure,
                        following = true,
                        advancingBehindStanding = true,
                        memo = memo,
                        ops = ops,
                    )
                    if (taken is Reserving.Granted) return taken
                }
            }
            return requireNotNull(first) { "listedDepartures returned an empty list" }
        }
        return takingAnyDeparture(world, candidate, memo, ops)
    }

    /** Departure to any platform with held-departure witness cache (`takingAnyDeparture`, decision 980). */
    fun takingAnyDeparture(
        world: World,
        candidate: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Reserving {
        val cachedHolder = stillHolder(world, candidate, memo, ops)
        if (cachedHolder != null) {
            world.answerAudit?.let { audit ->
                audit.heldNotAsked += 1
                val asked = askingAnyDeparture(world, candidate, memo, ops)
                require(asked is Reserving.Held && asked.by == cachedHolder) {
                    "a departure was kept from its way without asking where asking answers otherwise"
                }
            }
            return Reserving.Held(cachedHolder)
        }
        return askingAnyDeparture(world, candidate, memo, ops)
    }

    /** Full departure evaluation (`GameWorld.askingAnyDeparture`). */
    fun askingAnyDeparture(
        world: World,
        candidate: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Reserving {
        val planned = reserving(world, candidate, following = true, memo = memo, ops = ops)
        if (!world.isTrafficControlEnabled || planned !is Reserving.Held) return planned
        val exec = candidate.execution as? ServiceDwellExecution.TravellingToStop ?: return planned
        if (candidate.isDeadheading && ops.yardOfRun(candidate) != null) return planned
        val station = candidate.timetable[exec.stop].station
        if (!stillHasNoDetour(world, candidate, station, memo, ops)) {
            world.answerAudit?.let { it.detoursSearched += 1 }
            val blocked = blockedTrack(except = candidate.id, holders = trackHolders(world, memo, ops))
            val alternative = alternativeRoute(world, candidate, station, avoiding = blocked, keepingNoWay = true, memo = memo, ops = ops)
            if (alternative != null && goesOn(world, candidate, alternative, exec.stop, memo.paths, ops)) {
                val reroutedTrain = rerouted(world, candidate, alternative, exec.stop, exec.cycle, ops)
                val taken = reserving(world, reroutedTrain, following = false, memo = memo, ops = ops)
                if (taken is Reserving.Granted) return taken
            }
            if (!world.blockSections) {
                takingFreeBerthPastStandingTrain(world, candidate, exec.stop, exec.cycle, memo, ops)?.let {
                    return Reserving.Granted(it)
                }
            }
        }
        ops.followingToAnotherBerth(candidate, exec.stop, exec.cycle, memo)?.let { return Reserving.Granted(it) }
        if (!world.blockSections) {
            keepHeld(world, candidate, station, memo, ops)
            return planned
        }
        ops.takingTheLoopsOtherTrack(candidate, exec.stop, exec.cycle, memo)?.let { return Reserving.Granted(it) }
        val standing = world.trains.filter { train ->
            train.execution !is ServiceDwellExecution.TravellingToStop || train.movement.rate <= 0L
        }.mapTo(LinkedHashSet()) { it.id }
        val standingBlocked = blockedTrack(except = candidate.id, among = standing, holders = trackHolders(world, memo, ops))
        if (!standingBlocked.blocks(envelopeCover(world, candidate, memo), world.network)) return planned
        val alternative = alternativeRoute(world, candidate, station, avoiding = standingBlocked, keepingNoWay = false, memo = memo, ops = ops)
        if (alternative != null && goesOn(world, candidate, alternative, exec.stop, memo.paths, ops)) {
            val reroutedTrain = rerouted(world, candidate, alternative, exec.stop, exec.cycle, ops)
            val taken = reserving(world, reroutedTrain, following = true, memo = memo, ops = ops)
            if (taken is Reserving.Granted) return taken
        }
        return reservingInternal(world, candidate, following = true, advancingBehindStanding = true, memo = memo, ops = ops)
    }

    /** Decision 980: cached holder witness check (`stillHolder`). */
    fun stillHolder(
        world: World,
        candidate: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrainID? {
        if (!world.isTrafficControlEnabled || world.blockSections) return null
        val known = memo.heldDepartures[candidate.id] ?: return null
        val asked = candidate.copy(times = known.candidate.times)
        if (asked != known.candidate || known.witness !in world.trains.indices) return null
        val witness = world.trains[known.witness]
        if (witness.id != known.witnessID || witness.position == null) return null
        val holders = trackHolders(world, memo, ops)
        val h = holder(world.network, known.envelope, except = candidate.id, holders = holders) ?: return null
        if (holders.firstHolding(known.envelope, except = candidate.id, among = setOf(known.witnessID), fouling = true, network = world.network) == null) {
            return null
        }
        if (RouteFollowingEngine.isLeading(world, witness, onto = known.envelope, followerWays = { known.ways }, memo = memo.paths, ops = ops)) {
            return null
        }
        if (!stillHasNoDetour(world, candidate, known.station, memo, ops)) return null
        if (ops.isKeptByATrainBound(known.station, candidate, known.envelope, memo)) return null
        return h
    }

    /** Decision 980: records a non-leading witness for a held departure (`keepHeld`). */
    fun keepHeld(
        world: World,
        candidate: Train,
        station: StationID,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ) {
        memo.heldDepartures.remove(candidate.id)
        val known = memo.noDetours[candidate.id] ?: return
        if (known.start != candidate.position || known.station != station || known.length != candidate.length) return
        val route = routeStretches(world.network, candidate)
        if (!route.moves) return
        val stretches = bodyStretches(world.network, candidate) + route.stretches
        val envelope = RouteResourcesEngine.cover(world.network, stretches)
        if (ops.isKeptByATrainBound(station, candidate, envelope, memo)) return
        val ways = stretches.mapTo(LinkedHashSet()) { it.traversal }
        val holding = trackHolders(world, memo, ops).holding(envelope, except = candidate.id, fouling = true, network = world.network)
        fun isStanding(train: Train): Boolean =
            train.execution !is ServiceDwellExecution.TravellingToStop || train.movement.rate <= 0L
        val inTheWay = world.trains.indices.filter {
            holding[it] && world.trains[it].id != candidate.id && world.trains[it].position != null
        }
        val witness = inTheWay.firstOrNull { isStanding(world.trains[it]) }
            ?: inTheWay.firstOrNull {
                !RouteFollowingEngine.isLeading(world, world.trains[it], onto = envelope, followerWays = { ways }, memo = memo.paths, ops = ops)
            }
            ?: return
        memo.heldDepartures[candidate.id] = HeldDeparture(
            candidate = candidate,
            station = station,
            envelope = envelope,
            ways = ways,
            witness = witness,
            witnessID = world.trains[witness].id,
        )
    }

    /** Decision 885: whether [candidate] can continue from [alternative] to its next stop (`goesOn`). */
    fun goesOn(
        world: World,
        candidate: Train,
        alternative: TrainPath,
        stop: Int,
        paths: PathMemo,
        ops: Ops = Ops.DEFAULT,
    ): Boolean {
        val next = stop + 1
        if (next !in candidate.timetable.indices) return true
        val pos = candidate.position ?: return true
        val there = placementAfter(world.network, TrainPlacement(pos, candidate.trailEdges, candidate.length), alternative)
        val station = candidate.timetable[next].station
        return ops.pathMemoized(there.position, station, candidate.length, paths) != null ||
            ops.pathMemoized(turnedRound(world.network, there).position, station, candidate.length, paths) != null
    }

    /** Reroutes [candidate] along [alternative] for `(stop, cycle)` (`GameWorld.rerouted`). */
    fun rerouted(
        world: World,
        candidate: Train,
        alternative: TrainPath,
        stop: Int,
        cycle: Long,
        ops: Ops = Ops.DEFAULT,
    ): Train {
        val followed = followPath(alternative, candidate)
        val previousStop = if (stop == 0) candidate.timetable.size - 1 else stop - 1
        val previousCycle = if (stop == 0) Math.subtractExact(cycle, 1L) else cycle
        val timetabled = Math.subtractExact(
            candidate.scheduledArrival(stop, cycle).seconds,
            candidate.scheduledDeparture(previousStop, previousCycle).seconds,
        )
        // Decision 2565: of real runs too in block sections, as on its own way (decision 306).
        val scheduled = if (world.realisticOperation || (world.blockSections && ops.followsRealTimetable(candidate))) {
            ops.secondsToScheduledArrival(candidate, stop, cycle, world.clockNow)
        } else {
            timetabled
        }
        val newRun = ops.runOf(followed, alternative.distance, scheduled, timetabled)
        val updatedTimes = followed.times?.copy(run = newRun)
        return followed.copy(times = updatedTimes)
    }

    /** Decision 57: shortest direction-safe detour avoiding [avoiding] (`GameWorld.alternativeRoute`). */
    fun alternativeRoute(
        world: World,
        candidate: Train,
        station: StationID,
        avoiding: BlockedTrack,
        keepingNoWay: Boolean = false,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrainPath? {
        val position = candidate.position ?: return null
        val routeLen = RouteFollowingEngine.routeLength(world, candidate)
        val limit = routeLen + DETOUR_ALLOWANCE
        val overflow = ((routeLen xor limit) and (DETOUR_ALLOWANCE xor limit)) < 0L
        val unblocked: TrainPath?
        if (keepingNoWay) {
            val refused = mutableListOf<RouteResourcesEngine.TrackCover>()
            unblocked = ops.pathAvoidingBlocked(position, station, candidate.length, avoiding, refused, null)
            if (unblocked == null) {
                memo.noDetours[candidate.id] = NoDetour(position, station, candidate.length, refused)
            }
        } else {
            unblocked = ops.pathAvoidingBlocked(position, station, candidate.length, avoiding, null, null)
        }
        val free = unblocked ?: return null
        if (!overflow && free.distance > limit) return null
        val parts = ops.opposingParts(candidate, memo)
        val exempt = ops.terminusTraversals(free, station) + ops.firstCallTraversals(free, station, parts)
        val forbids: (TrackTraversal) -> Boolean = { traversal ->
            traversal !in exempt && traversal !in parts.defaultWays && parts.directions.any { traversal.reversed in it }
        }
        if (!runsAlongAny(world.network, free, position, forbids)) return free
        val path = ops.pathAvoidingBlocked(position, station, candidate.length, avoiding, null, forbids) ?: return null
        return if (overflow || path.distance <= limit) path else null
    }

    /** Decision 980: whether every previously refused step of a detour is still blocked (`stillHasNoDetour`). */
    fun stillHasNoDetour(
        world: World,
        candidate: Train,
        station: StationID,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Boolean {
        val known = memo.noDetours[candidate.id] ?: return false
        if (known.start != candidate.position || known.station != station || known.length != candidate.length) return false
        val holders = trackHolders(world, memo, ops)
        var blocked: BlockedTrack? = null
        for (cover in known.refused) {
            if (holders.firstHolding(cover, except = candidate.id, among = null, fouling = false, network = world.network) != null) {
                continue
            }
            val unheld = blocked ?: blockedTrack(except = candidate.id, holders = holders)
            blocked = unheld
            if (!unheld.blocksUnheld(cover, world.network)) {
                memo.noDetours.remove(candidate.id)
                return false
            }
        }
        world.answerAudit?.let { audit ->
            audit.detoursNotSearched += 1
            val checkBlocked = blocked ?: blockedTrack(except = candidate.id, holders = holders)
            require(ops.pathAvoidingBlocked(known.start, station, candidate.length, checkBlocked, null, null) == null) {
                "a way round was not searched for where the search finds one"
            }
        }
        return true
    }

    /** Decision 571: shortest route without direction protection (`GameWorld.counterflowRoute`). */
    fun counterflowRoute(
        world: World,
        candidate: Train,
        station: StationID,
        avoiding: BlockedTrack,
        ops: Ops = Ops.DEFAULT,
    ): TrainPath? {
        val position = candidate.position ?: return null
        val routeLen = RouteFollowingEngine.routeLength(world, candidate)
        val limit = routeLen + DETOUR_ALLOWANCE
        val overflow = ((routeLen xor limit) and (DETOUR_ALLOWANCE xor limit)) < 0L
        val free = ops.pathAvoidingBlocked(position, station, candidate.length, avoiding, null, null) ?: return null
        return if (overflow || free.distance <= limit) free else null
    }

    /** Decision 571: wrong-line move to a free berth past a standing train (`takingFreeBerthPastStandingTrain`). */
    fun takingFreeBerthPastStandingTrain(
        world: World,
        candidate: Train,
        stop: Int,
        cycle: Long,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Train? {
        if (candidate.execution !is ServiceDwellExecution.TravellingToStop) return null
        val currentTrain = world.train(candidate.id) ?: return null
        if (currentTrain.execution !is ServiceDwellExecution.WaitingAtStop) return null
        val call = candidate.timetable[stop].station
        val holders = trackHolders(world, memo, ops)
        val id = holder(
            world.network,
            RouteResourcesEngine.cover(world.network, bodyStretches(world.network, candidate) + routeStretches(world.network, candidate).stretches),
            except = candidate.id,
            holders = holders,
        ) ?: return null
        val other = world.train(id) ?: return null
        if (!RouteFollowingEngine.isStopped(world.network, other, call)) return null
        when (val otherExec = other.execution) {
            null -> {
                val line = ops.assignedLine(world, id, memo)
                if (line != null && line.hasRuns) {
                    if (line.isRing || (call != line.stops.firstOrNull() && call != line.stops.lastOrNull())) return null
                    if (line.depots.any { ops.depotHasRoom(it, other, memo.paths) }) return null
                    val starts = ops.pendingRunStarts(line, call, memo.paths)
                    var due = candidate.scheduledArrival(stop, cycle).seconds
                    val hereExec = currentTrain.execution
                    val late = Math.subtractExact(
                        world.clockNow.seconds,
                        candidate.scheduledDeparture(hereExec.stop, hereExec.cycle).seconds,
                    )
                    due = Math.addExact(due, maxOf(0L, late))
                    if (starts.isEmpty() || starts.any { it <= due }) return null
                }
            }

            is ServiceDwellExecution.WaitingAtStop -> {
                val here = RouteFollowingEngine.stationsStoppedAt(world.network, world.trains, candidate.id)
                if (other.timetable.size <= 1) return null
                if (other.timetable[(otherExec.stop + 1) % other.timetable.size].station !in here) return null
                val leaving = ops.leavingSetsOff(other, otherExec.stop, otherExec.cycle, memo.paths) ?: return null
                val leavingCover = RouteResourcesEngine.cover(
                    world.network,
                    bodyStretches(world.network, leaving) + routeStretches(world.network, leaving).stretches,
                )
                if (holder(world.network, leavingCover, except = id, holders = holders) != candidate.id) return null
            }

            else -> return null
        }
        val way = counterflowRoute(world, candidate, call, blockedTrack(except = candidate.id, holders = holders), ops) ?: return null
        val reroutedTrain = rerouted(world, candidate, way, stop, cycle, ops)
        val res = reserving(world, reroutedTrain, following = false, memo = memo, ops = ops)
        return (res as? Reserving.Granted)?.train
    }

    // endregion

    // region Holder, cover, claim & blocked-track queries

    /** Lowest-ID other train holding, fouling, or waiting for [resources] (`GameWorld.holder(of:except:)`). */
    fun holder(
        world: World,
        resources: Set<TrackResource>,
        except: TrainID,
        memo: DirectionMemo = DirectionMemo(),
        ops: Ops = Ops.DEFAULT,
    ): TrainID? = holder(world.network, resources, except, trackHolders(world, memo, ops))

    /** Materialized resources blocked for [except] (`GameWorld.blockedTrack(except:)`). */
    fun blockedTrackResources(
        world: World,
        except: TrainID,
        memo: DirectionMemo = DirectionMemo(),
        ops: Ops = Ops.DEFAULT,
    ): Set<TrackResource> = blockedTrack(except = except, holders = trackHolders(world, memo, ops)).resources

    /** Builds [HeldTrack] for [train] (`GameWorld.heldTrack(_:)`). */
    fun heldTrack(network: RailwayNetworkEngine.RailwayNetwork, train: Train): HeldTrack =
        heldTrack(network, train, ReservedTrack(train.reservation))

    /** Builds [HeldTrack] with prebuilt [reserved] (`GameWorld.heldTrack(_:reserved:)`). */
    fun heldTrack(
        network: RailwayNetworkEngine.RailwayNetwork,
        train: Train,
        reserved: ReservedTrack,
    ): HeldTrack {
        val body = bodyStretches(network, train)
        val standing = LinkedHashSet<TrackResource>()
        standing.addAll(RouteResourcesEngine.resources(network, body))
        standing.addAll(RouteResourcesEngine.foulingNodes(network, body))
        return HeldTrack(body = standing, reservation = train.reservation, reserved = reserved)
    }

    /** Memoized [ReservedTrack] for [train] (`GameWorld.reservedTrack(of:memo:)`). */
    fun reservedTrack(train: Train, memo: DirectionMemo): ReservedTrack {
        memo.reserved[train.id]?.let { known ->
            if (known.reservation == train.reservation) return known.reserved
        }
        val reserved = ReservedTrack(train.reservation)
        memo.reserved[train.id] = CachedReserved(train.reservation, reserved)
        return reserved
    }

    /** Memoized fouling-ends table (`GameWorld.foulingEndsTable(memo:)`). */
    fun foulingEndsTable(network: RailwayNetworkEngine.RailwayNetwork, paths: PathMemo): ByteArray {
        val count = network.edges.size
        if (paths.foulingEnds.size == count) return paths.foulingEnds
        val table = RouteResourcesEngine.foulingEndsTable(network)
        paths.foulingEnds = table
        return table
    }

    /** Memoized route envelope cover of a following train (`GameWorld.followingCover(of:_:memo:)`). */
    fun followingCover(
        world: World,
        train: Train,
        envelopes: RouteFollowingEngine.AuthorityEnvelopes,
        memo: DirectionMemo,
    ): RouteResourcesEngine.TrackCover {
        val key = RouteCoverKey.of(train)
        memo.routeCovers[train.id]?.firstOrNull { it.key == key }?.let { return it.cover }
        val cover = RouteResourcesEngine.cover(
            world.network,
            bodyStretches(world.network, train) + envelopes.stretches,
            foulingEndsTable(world.network, memo.paths),
        )
        val known = memo.routeCovers.getOrPut(train.id) { mutableListOf() }
        known.add(0, CachedCover(key, cover))
        if (known.size > 4) known.removeAt(known.size - 1)
        return cover
    }

    /** Memoized claim cover of [train] without block sections (`GameWorld.claimCover(of:memo:)`). */
    fun claimCover(
        world: World,
        train: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): RouteResourcesEngine.TrackCover? {
        if (world.blockSections) return null
        memo.claimCovers[train.id]?.firstOrNull { it.train == train }?.let { return it.cover }
        val auth = RouteFollowingEngine.authority(world, train, memo)
        val cover = if (auth != null) {
            val limit = ops.claimLimit(train, auth, memo.paths)
            if (limit != null) {
                RouteResourcesEngine.cover(
                    world.network,
                    approachStretches(world.network, train, auth.envelopes, limit),
                    foulingEndsTable(world.network, memo.paths),
                )
            } else {
                ops.claimCoverCustom(train, auth, memo.paths) ?: followingCover(world, train, auth.envelopes, memo)
            }
        } else {
            null
        }
        val known = memo.claimCovers.getOrPut(train.id) { mutableListOf() }
        known.add(0, CachedClaimCover(train, cover))
        if (known.size > 4) known.removeAt(known.size - 1)
        return cover
    }

    /** Decision 1822: whole route envelope when a claim is trimmed (`GameWorld.claimedRoute(of:memo:)`). */
    fun claimedRoute(
        world: World,
        train: Train,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): RouteResourcesEngine.TrackCover? {
        val auth = RouteFollowingEngine.authority(world, train, memo) ?: return null
        if (ops.claimLimit(train, auth, memo.paths) == null) return null
        return followingCover(world, train, auth.envelopes, memo)
    }

    /** Decision 808: track [train] rests on at the end of its route (`GameWorld.restingTrack(of:memo:)`). */
    fun restingTrack(world: World, train: Train, memo: DirectionMemo): List<TrackResource> {
        memo.restingTracks[train.id]?.let { known ->
            if (known.train == train) return known.track
        }
        val arrived = RouteFollowingEngine.arrived(world, train)
        val track = RouteFollowingEngine.occupied(world.network, arrived) +
            RouteResourcesEngine.foulingNodes(world.network, bodyStretches(world.network, arrived))
        memo.restingTracks[train.id] = CachedResting(train, track)
        return track
    }

    /** Memoized envelope cover of [train] (`GameWorld.envelopeCover(of:memo:)`). */
    fun envelopeCover(world: World, train: Train, memo: DirectionMemo): RouteResourcesEngine.TrackCover {
        val key = RouteCoverKey.of(train)
        memo.routeCovers[train.id]?.firstOrNull { it.key == key }?.let { return it.cover }
        val cover = RouteResourcesEngine.cover(
            world.network,
            bodyStretches(world.network, train) + routeStretches(world.network, train).stretches,
            foulingEndsTable(world.network, memo.paths),
        )
        val known = memo.routeCovers.getOrPut(train.id) { mutableListOf() }
        known.add(0, CachedCover(key, cover))
        if (known.size > 4) known.removeAt(known.size - 1)
        return cover
    }

    /** Memoized [HeldTrack] of [train] (`GameWorld.heldTrack(_:memo:)`). */
    fun heldTrack(world: World, train: Train, memo: DirectionMemo): HeldTrack {
        memo.heldTracks[train.id]?.firstOrNull { it.train == train }?.let { return it.held }
        val held = heldTrack(world.network, train, reservedTrack(train, memo))
        val known = memo.heldTracks.getOrPut(train.id) { mutableListOf() }
        known.add(0, CachedHeld(train, held))
        if (known.size > 4) known.removeAt(known.size - 1)
        return held
    }

    /** Builds [TrackHolders] from scratch (`GameWorld.trackHolders()`). */
    fun trackHolders(world: World, ops: Ops = Ops.DEFAULT): TrackHolders =
        trackHoldersFromAuthorities(world, world.trains.map { RouteFollowingEngine.authority(world, it) }, ops)

    /** Memoized / incremental [TrackHolders] (`GameWorld.trackHolders(memo:)`). */
    fun trackHolders(world: World, memo: DirectionMemo, ops: Ops = Ops.DEFAULT): TrackHolders {
        if (memo.holders.isNotEmpty() && memo.holders[0].trains.size == world.trains.size) {
            val differing = mutableListOf<Int>()
            var sameTrains = true
            for (place in world.trains.indices) {
                if (memo.holders[0].trains[place] != world.trains[place]) {
                    if (memo.holders[0].trains[place].id != world.trains[place].id) {
                        sameTrains = false
                        break
                    }
                    differing.add(place)
                }
            }
            if (sameTrains) {
                if (differing.isEmpty()) return keptHolders(world, memo, ops)
                val many = differing.size > maxOf(1, world.trains.size / 4)
                val hasLaterMatch = memo.holders.size > 1 &&
                    (1 until memo.holders.size).any { memo.holders[it].trains == world.trains }
                if (!many || !hasLaterMatch) {
                    return trackHoldersChangedAt(world, differing, many, memo, ops)
                }
            }
        }
        val matchIdx = (1 until memo.holders.size).firstOrNull { memo.holders[it].trains == world.trains }
        if (matchIdx != null) {
            val entry = memo.holders.removeAt(matchIdx)
            memo.holders.add(0, entry)
            memo.holderChanges += 1
            return keptHolders(world, memo, ops)
        }
        val (covers, holders) = workedOutHolders(world, memo, ops)
        memo.holders.add(0, HolderEntry(ArrayList(world.trains), covers.toMutableList(), holders, world.clockNow))
        if (memo.holders.size > 2) memo.holders.removeAt(memo.holders.size - 1)
        memo.holderChanges += 1
        world.holderAudit?.let { it.rebuilds += 1 }
        return holders
    }

    /** Decision 877: re-settles time-sensitive claims when clock advances (`keptHolders(memo:)`). */
    fun keptHolders(world: World, memo: DirectionMemo, ops: Ops = Ops.DEFAULT): TrackHolders {
        val top = memo.holders[0]
        if (!top.holders.readsTheTime || top.at == world.clockNow || world.holderAudit?.keepsStaleClaims == true) {
            return top.holders
        }
        val entry = memo.holders.removeAt(0)
        val before = if (world.holderAudit != null) entry.holders.released.mapValues { it.value.toSet() } else null
        settleClaims(world, entry.holders, entry.covers, memo, ops)
        entry.at = world.clockNow
        memo.holders.add(0, entry)
        memo.holderChanges += 1
        world.holderAudit?.let { audit ->
            audit.settledAgain += 1
            if (before != null && before != entry.holders.released) audit.staleClaims.add(world.clockNow)
        }
        return entry.holders
    }

    /** Works out holders from every train (`workedOutHolders(memo:)`). */
    fun workedOutHolders(
        world: World,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): Pair<List<RouteResourcesEngine.TrackCover?>, TrackHolders> {
        val tracks = ArrayList<HeldTrack>(world.trains.size)
        val covers = ArrayList<RouteResourcesEngine.TrackCover?>(world.trains.size)
        for (train in world.trains) {
            tracks.add(heldTrack(world, train, memo))
            covers.add(claimCover(world, train, memo, ops))
        }
        val byEdge = memo.foulingByEdge ?: run {
            val computed = if (world.network.foulingSpans.isEmpty()) emptyMap() else foulingSpansByEdge(world.network)
            memo.foulingByEdge = computed
            computed
        }
        return covers to trackHoldersFromParts(world, tracks, covers, byEdge, memo, ops)
    }

    /** Incremental update of holders for changed train places (`trackHolders(changedAt:many:memo:)`). */
    fun trackHoldersChangedAt(
        world: World,
        differing: List<Int>,
        many: Boolean,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrackHolders {
        val entry = if (many) memo.holders[0].copy() else memo.holders.removeAt(0)
        data class Part(val place: Int, val track: HeldTrack, val cover: RouteResourcesEngine.TrackCover?)
        val changed = mutableListOf<Part>()
        for (place in differing) {
            val train = world.trains[place]
            val track = heldTrack(world, train, memo)
            val cover = claimCover(world, train, memo, ops)
            val prev = entry.trains[place]
            val sameWay = prev.movement.edges == train.movement.edges && prev.movement.end == train.movement.end
            entry.trains[place] = train
            val old = entry.holders.held[train.id]
            if ((entry.holders.tracks[place] != null) == (train.position != null) && old != null &&
                old.body == track.body && old.reservation == track.reservation &&
                (cover == null || sameWay) && sameCover(entry.covers[place], cover)
            ) {
                world.holderAudit?.let { it.unchanged += 1 }
                continue
            }
            changed.add(Part(place, track, cover))
        }
        if (many && changed.size > world.trains.size / 2) {
            val tracks = entry.holders.ids.mapTo(ArrayList(entry.holders.ids.size)) { entry.holders.held.getValue(it) }
            for (part in changed) {
                tracks[part.place] = part.track
                entry.covers[part.place] = part.cover
            }
            entry.holders = trackHoldersFromParts(world, tracks, entry.covers, entry.holders.foulingByEdge, memo, ops)
            world.holderAudit?.let { it.rebuilds += 1 }
        } else {
            for (part in changed) {
                entry.covers[part.place] = part.cover
                entry.holders.replace(part.place, part.track, placed = world.trains[part.place].position != null, network = world.network)
            }
            if (!world.blockSections) settleClaims(world, entry.holders, entry.covers, memo, ops)
            world.holderAudit?.let { it.updates += 1 }
        }
        entry.at = world.clockNow
        memo.holders.add(0, entry)
        if (memo.holders.size > 2) memo.holders.removeAt(memo.holders.size - 1)
        memo.holderChanges += 1
        world.holderAudit?.let { audit ->
            if (!audit.countsOnly) {
                val rebuilt = workedOutHolders(world, memo, ops).second
                require(entry.holders.matches(rebuilt)) {
                    "the holders changed in place are not the holders worked out again"
                }
            }
        }
        return entry.holders
    }

    /** Decision 1036: cover equality helper (`sameCover(_:_:)`). */
    fun sameCover(a: RouteResourcesEngine.TrackCover?, b: RouteResourcesEngine.TrackCover?): Boolean {
        if (a == null || b == null) return a == null && b == null
        return a.matches(b)
    }

    /** Spans of each edge that foul spans of others, sorted (`foulingSpansByEdge()`). */
    fun foulingSpansByEdge(network: RailwayNetworkEngine.RailwayNetwork): Map<TrackEdgeID, List<TrackSpan>> {
        val byEdge = HashMap<TrackEdgeID, MutableList<TrackSpan>>()
        for (span in network.foulingSpans.keys) {
            byEdge.getOrPut(span.edge) { mutableListOf() }.add(span)
        }
        return byEdge.mapValues { it.value.sorted() }
    }

    /** Builds [TrackHolders] from precomputed [authorities] (`trackHolders(authorities:)`). */
    fun trackHoldersFromAuthorities(
        world: World,
        authorities: List<RouteFollowingEngine.Authority?>,
        ops: Ops = Ops.DEFAULT,
    ): TrackHolders {
        val memo = DirectionMemo()
        val tracks = world.trains.map { heldTrack(world.network, it) }
        val covers = world.trains.indices.map { i ->
            val train = world.trains[i]
            val auth = authorities[i]
            if (auth != null) {
                val limit = ops.claimLimit(train, auth, memo.paths)
                if (limit != null) {
                    RouteResourcesEngine.cover(world.network, approachStretches(world.network, train, auth.envelopes, limit))
                } else {
                    ops.claimCoverCustom(train, auth, memo.paths)
                        ?: RouteResourcesEngine.cover(world.network, bodyStretches(world.network, train) + auth.envelopes.stretches)
                }
            } else {
                null
            }
        }
        val byEdge = if (world.network.foulingSpans.isEmpty()) emptyMap() else foulingSpansByEdge(world.network)
        return trackHoldersFromParts(world, tracks, covers, byEdge, memo, ops)
    }

    /** Assembles [TrackHolders] from per-train held tracks and covers (`trackHolders(tracks:covers:foulingByEdge:memo:)`). */
    fun trackHoldersFromParts(
        world: World,
        heldTracks: List<HeldTrack>,
        covers: List<RouteResourcesEngine.TrackCover?>,
        foulingByEdge: Map<TrackEdgeID, List<TrackSpan>>,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ): TrackHolders {
        val holders = TrackHolders(
            ids = world.trains.map { it.id },
            held = HashMap(world.trains.size),
            claims = HashMap(),
            tracks = ArrayList(world.trains.size),
            fouling = ArrayList(world.trains.size),
            owners = HashMap(),
            runs = HashMap(),
            foulingByEdge = foulingByEdge,
            bodies = HashMap(),
            unordered = mutableListOf(),
        )
        for (place in world.trains.indices) {
            val train = world.trains[place]
            val track = heldTracks[place]
            holders.held[train.id] = track
            if (train.position == null) {
                holders.tracks.add(null)
                holders.fouling.add(emptyList())
            } else {
                holders.tracks.add(track)
                holders.fouling.add(holders.add(track, place, world.network))
            }
        }
        if (!world.blockSections) settleClaims(world, holders, covers, memo, ops)
        return holders
    }

    /** Recomputes all claims and release maps of [holders] (`GameWorld.settleClaims`). */
    fun settleClaims(
        world: World,
        holders: TrackHolders,
        covers: List<RouteResourcesEngine.TrackCover?>,
        memo: DirectionMemo,
        ops: Ops = Ops.DEFAULT,
    ) {
        holders.claims = HashMap()
        holders.released = HashMap()
        var readsTheTime = false
        val claims = HashMap<TrainID, Claim>()
        for (i in world.trains.indices) {
            val train = world.trains[i]
            val awaited = covers[i] ?: continue
            val claim = Claim(
                train = train.id,
                cover = claimedRoute(world, train, memo, ops) ?: awaited,
                awaited = awaited,
            )
            val exec = train.execution
            if (exec is ServiceDwellExecution.TravellingToStop && train.callAfter(exec.stop, exec.cycle) == null) {
                claim.rest = restingTrack(world, train, memo)
            }
            if (world.network.foulingSpans.isNotEmpty()) {
                for (edge in claim.awaited.edges) {
                    for (span in holders.foulingByEdge[edge].orEmpty()) {
                        if (holders.waits(claim, TrackResource.Span(span))) {
                            claim.foulingWaiting.add(span)
                        }
                    }
                }
            }
            claims[train.id] = claim
        }
        holders.claims = claims
        val released = HashMap<TrainID, MutableSet<TrainID>>()
        val blockedByLeader = HashMap<Int, BooleanArray>()
        val leavingOfLeader = HashMap<Int, BooleanArray?>()
        for (place in world.trains.indices) {
            val train = world.trains[place]
            val claim = claims[train.id] ?: continue
            for (other in holders.fouling.indices) {
                if (other == place) continue
                val spans = holders.fouling[other]
                if (spans.isEmpty()) continue
                if (spans.any { span ->
                        world.network.foulingSpans.getValue(span).any { claim.routeContains(TrackResource.Span(it)) }
                    }
                ) {
                    released.getOrPut(train.id) { LinkedHashSet() }.add(world.trains[other].id)
                }
            }
            if (train.isDeadheading) {
                val bound = destinationStation(train)
                if (bound != null && isLineEnd(world, bound) && arrivesLater(world, train)) {
                    readsTheTime = true
                    for (other in world.trains) {
                        if (other.id == train.id || !isDueToLeave(world, other, ops)) continue
                        val otherExec = other.execution
                        if (otherExec is ServiceDwellExecution.WaitingAtStop && other.timetable[otherExec.stop].station == bound) {
                            released.getOrPut(train.id) { LinkedHashSet() }.add(other.id)
                        }
                    }
                }
            }
            val aheadFlags = holders.holding(claim.cover, except = train.id, fouling = false, network = world.network)
            for (ahead in aheadFlags.indices) {
                if (!aheadFlags[ahead]) continue
                val leader = world.trains[ahead]
                val blocking = blockedByLeader.getOrPut(ahead) {
                    val cover = claims[leader.id]?.cover ?: envelopeCover(world, leader, memo)
                    holders.holding(cover, except = leader.id, fouling = true, network = world.network)
                }
                for (other in blocking.indices) {
                    if (blocking[other] && other != place) {
                        released.getOrPut(train.id) { LinkedHashSet() }.add(world.trains[other].id)
                    }
                }
                if (claims[leader.id] != null) continue
                readsTheTime = true
                val leavingBlocking = if (ahead in leavingOfLeader) {
                    leavingOfLeader[ahead]
                } else {
                    val computed = leavingCover(world, leader, memo.paths, ops)?.let {
                        holders.holding(it, except = leader.id, fouling = true, network = world.network)
                    }
                    leavingOfLeader[ahead] = computed
                    computed
                }
                if (leavingBlocking != null) {
                    for (other in leavingBlocking.indices) {
                        if (!leavingBlocking[other] || other == place) continue
                        val standing = world.trains[other]
                        val freed = if (train.isDeadheading) {
                            standing.execution == null || isDueToLeave(world, standing, ops)
                        } else {
                            !standing.isDeadheading && isDueToLeave(world, standing, ops)
                        }
                        if (freed) released.getOrPut(train.id) { LinkedHashSet() }.add(standing.id)
                    }
                }
            }
        }
        holders.released = released
        holders.readsTheTime = readsTheTime
    }

    /** Decision 836: cover of a service due to leave along its default path (`leavingCover(of:memo:)`). */
    fun leavingCover(world: World, train: Train, paths: PathMemo, ops: Ops = Ops.DEFAULT): RouteResourcesEngine.TrackCover? {
        val exec = train.execution as? ServiceDwellExecution.WaitingAtStop ?: return null
        val due = ops.departureDue(train) ?: return null
        if (due > world.clockNow) return null
        val moved = ops.leavingSetsOff(train, exec.stop, exec.cycle, paths) ?: return null
        return RouteResourcesEngine.cover(
            world.network,
            bodyStretches(world.network, moved) + routeStretches(world.network, moved).stretches,
        )
    }

    /** Decision 881: station of the final call [train] is travelling to (`destinationStation(of:)`). */
    fun destinationStation(train: Train): StationID? {
        val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        if (train.callAfter(exec.stop, exec.cycle) != null) return null
        return train.timetable[exec.stop].station
    }

    /** Decision 881: whether [train] is scheduled to arrive more than 120 seconds from now (`arrivesLater(_:)`). */
    fun arrivesLater(world: World, train: Train): Boolean {
        val exec = train.execution as? ServiceDwellExecution.TravellingToStop ?: return false
        return train.scheduledArrival(exec.stop, exec.cycle).seconds > Math.addExact(world.clockNow.seconds, ARRIVES_LATER_SECONDS)
    }

    /** Decision 881: whether [station] is the first or last stop of a non-ring line with runs (`isLineEnd(_:)`). */
    fun isLineEnd(world: World, station: StationID): Boolean =
        world.lines.any { it.hasRuns && !it.isRing && (it.stops.firstOrNull() == station || it.stops.lastOrNull() == station) }

    /** Decision 850: whether [train] waits at a stop with departure due (`isDueToLeave(_:)`). */
    fun isDueToLeave(world: World, train: Train, ops: Ops = Ops.DEFAULT): Boolean {
        if (train.execution !is ServiceDwellExecution.WaitingAtStop) return false
        val due = ops.departureDue(train) ?: return false
        return due <= world.clockNow
    }

    /** Holder of [cover] from [holders] (`GameWorld.holder(of:except:holders:)`). */
    fun holder(
        network: RailwayNetworkEngine.RailwayNetwork,
        cover: RouteResourcesEngine.TrackCover,
        except: TrainID,
        holders: TrackHolders,
    ): TrainID? = holders.firstHolder(cover, except = except, network = network)

    /** Holder of [resources] set from [holders] (`GameWorld.holder(of:except:holders:)`). */
    fun holder(
        network: RailwayNetworkEngine.RailwayNetwork,
        resources: Set<TrackResource>,
        except: TrainID,
        holders: TrackHolders,
    ): TrainID? {
        var first = holders.ids.size
        for (resource in resources) {
            holders.firstHolderBelow(resource, except = except, limit = first)?.let { first = it }
        }
        for (place in 0 until first) {
            if (holders.ids[place] == except || holders.tracks[place] == null) continue
            if (holders.fouling[place].any { span ->
                    network.foulingSpans.getValue(span).any { TrackResource.Span(it) in resources }
                }
            ) {
                first = place
                break
            }
        }
        for (place in 0 until first) {
            if (holders.ids[place] == except || holders.tracks[place] == null) continue
            val claim = holders.claims[holders.ids[place]] ?: continue
            if (!holders.binds(claim, except)) continue
            if (holders.waits(claim, resources, network)) {
                first = place
                break
            }
        }
        return if (first < holders.ids.size) holders.ids[first] else null
    }

    /** Builds [BlockedTrack] for train [except] (`GameWorld.blockedTrack(except:among:holders:)`). */
    fun blockedTrack(
        except: TrainID,
        among: Set<TrainID>? = null,
        holders: TrackHolders,
    ): BlockedTrack {
        val waiting = mutableListOf<Claim>()
        for (place in holders.ids.indices) {
            val other = holders.ids[place]
            if (other == except || holders.tracks[place] == null || (among != null && other !in among)) continue
            val claim = holders.claims[other] ?: continue
            if (holders.binds(claim, except)) waiting.add(claim)
        }
        return BlockedTrack(holders = holders, id = except, among = among, waiting = waiting)
    }

    // endregion

    // region Held track, route envelope, route stretches & body stretches

    /** Track [train] holds: body + fouling nodes + reservation (`GameWorld.held(_:)`). */
    fun held(network: RailwayNetworkEngine.RailwayNetwork, train: Train): Set<TrackResource> {
        val body = bodyStretches(network, train)
        val out = LinkedHashSet<TrackResource>()
        out.addAll(RouteResourcesEngine.resources(network, body))
        out.addAll(RouteResourcesEngine.foulingNodes(network, body))
        out.addAll(train.reservation)
        return out
    }

    /** Route envelope resources and whether [train] has distance left (`GameWorld.routeEnvelope(of:)`). */
    fun routeEnvelope(network: RailwayNetworkEngine.RailwayNetwork, train: Train): RouteEnvelope {
        if (train.position == null) return RouteEnvelope(emptySet(), false)
        val body = bodyStretches(network, train)
        val route = routeStretches(network, train)
        val out = LinkedHashSet<TrackResource>()
        out.addAll(RouteResourcesEngine.resources(network, body))
        out.addAll(RouteResourcesEngine.resources(network, route.stretches))
        out.addAll(RouteResourcesEngine.foulingNodes(network, body + route.stretches))
        return RouteEnvelope(out, route.moves)
    }

    /** Stretches [train]'s head still covers along its route (`GameWorld.routeStretches(of:)`). */
    fun routeStretches(network: RailwayNetworkEngine.RailwayNetwork, train: Train): RouteStretches {
        val pos = train.position ?: return RouteStretches(emptyList(), false)
        val ahead = RouteFollowingEngine.pathAhead(network, train)
        val length = network.lengthOfEdge(pos.traversal.edge) ?: return RouteStretches(emptyList(), false)
        val followed = ahead.size == train.movement.remainingEdges.size
        fun lastStop(edgeLength: Long): Long = if (followed) (train.movement.end ?: edgeLength) else edgeLength
        val last = ahead.lastOrNull()
        if (last == null) {
            val stop = lastStop(length)
            return RouteStretches(
                stretches = listOf(RouteResourcesEngine.TrackStretch(pos.traversal, pos.offset, maxOf(pos.offset, stop))),
                moves = stop > pos.offset,
            )
        }
        val stretches = ArrayList<RouteResourcesEngine.TrackStretch>(ahead.size + 1)
        stretches.add(RouteResourcesEngine.TrackStretch(pos.traversal, pos.offset, length))
        for (i in 0 until ahead.size - 1) {
            val next = ahead[i]
            val nextLen = requireNotNull(network.lengthOfEdge(next.edge)) { "Unknown edge ${next.edge}" }
            stretches.add(RouteResourcesEngine.TrackStretch(next, 0L, nextLen))
        }
        val lastLen = requireNotNull(network.lengthOfEdge(last.edge)) { "Unknown edge ${last.edge}" }
        stretches.add(RouteResourcesEngine.TrackStretch(last, 0L, lastStop(lastLen)))
        return RouteStretches(stretches, true)
    }

    /** Fast edge filter before computing [bodyStretches] (`GameWorld.bodyMayTouch(_:of:)`). */
    fun bodyMayTouch(edges: Set<TrackEdgeID>, train: Train): Boolean {
        val pos = train.position ?: return false
        return pos.traversal.edge in edges || train.trailEdges.any { it in edges }
    }

    /** Stretches [train]'s body covers from head back to tail (`GameWorld.bodyStretches(of:)`). */
    fun bodyStretches(
        network: RailwayNetworkEngine.RailwayNetwork,
        train: Train,
    ): List<RouteResourcesEngine.TrackStretch> {
        val pos = train.position ?: return emptyList()
        if (network.edge(pos.traversal.edge) == null) return emptyList()
        val stretches = mutableListOf(
            RouteResourcesEngine.TrackStretch(
                traversal = pos.traversal,
                from = maxOf(0L, Math.subtractExact(pos.offset, train.length)),
                to = pos.offset,
            ),
        )
        var remaining = Math.subtractExact(train.length, pos.offset)
        val trail = RouteFollowingEngine.trailTraversals(network, pos.traversal, train.trailEdges).orEmpty()
        for (behind in trail) {
            if (remaining <= 0L) break
            val length = requireNotNull(network.edge(behind.edge)) { "Unknown edge ${behind.edge}" }.length
            stretches.add(
                RouteResourcesEngine.TrackStretch(
                    traversal = behind,
                    from = maxOf(0L, Math.subtractExact(length, remaining)),
                    to = length,
                ),
            )
            remaining = Math.subtractExact(remaining, length)
        }
        return stretches
    }

    // endregion

    // region Pure helper rules shared with RouteNeeds & RouteFollowing

    /** Stretches from [train]'s tail to [distance] along [envelopes] (`GameWorld.approachStretches`). */
    fun approachStretches(
        network: RailwayNetworkEngine.RailwayNetwork,
        train: Train,
        envelopes: RouteFollowingEngine.AuthorityEnvelopes,
        distance: Long,
    ): List<RouteResourcesEngine.TrackStretch> {
        val body = bodyStretches(network, train)
        if (envelopes.stretches.isEmpty()) return body
        val end = RouteFollowingEngine.authorityEnd(envelopes, distance)
        val out = ArrayList<RouteResourcesEngine.TrackStretch>(body.size + end.index + 1)
        out.addAll(body)
        for (i in 0 until end.index) out.add(envelopes.stretches[i])
        out.add(end.part)
        return out
    }

    /** Applies [path] to [train]'s movement (`GameWorld.follow(_:_:)`). */
    fun followPath(path: TrainPath, train: Train): Train =
        train.copy(
            movement = train.movement.copy(
                edges = path.traversals.map { it.edge },
                end = path.end,
                cursor = 0,
            ),
        )

    /** Whether [path] from [start] traverses any traversal matched by [forbids] (`GameWorld.runsAlongAny`). */
    fun runsAlongAny(
        network: RailwayNetworkEngine.RailwayNetwork,
        path: TrainPath,
        start: TrainCorePosition,
        forbids: (TrackTraversal) -> Boolean,
    ): Boolean {
        val firstLength = network.edge(start.traversal.edge)?.length ?: return false
        val firstEnd = if (path.traversals.isEmpty()) (path.end ?: firstLength) else firstLength
        if (firstEnd > start.offset && forbids(start.traversal)) return true
        for (index in path.traversals.indices) {
            val traversal = path.traversals[index]
            val length = network.edge(traversal.edge)?.length ?: continue
            val end = if (index == path.traversals.size - 1) (path.end ?: length) else length
            if (end > 0L && forbids(traversal)) return true
        }
        return false
    }

    /** Placement after following [path] to its end (`GameWorld.placement(_:after:)`). */
    fun placementAfter(
        network: RailwayNetworkEngine.RailwayNetwork,
        placement: TrainPlacement,
        path: TrainPath,
    ): TrainPlacement {
        val last = path.traversals.lastOrNull() ?: placement.position.traversal
        val lastLen = requireNotNull(network.edge(last.edge)) { "Unknown edge ${last.edge}" }.length
        val end = path.end ?: lastLen
        return TrainPlacement(
            position = TrainCorePosition(last, end),
            trailEdges = RouteFollowingEngine.networkTrailAfter(
                network = network,
                old = placement.position.traversal.edge,
                trail = placement.trailEdges,
                entered = path.traversals.map { it.edge },
                offset = end,
                length = placement.length,
            ),
            length = placement.length,
        )
    }

    /** Placement after turning round in place (`GameWorld.turnedRound(_:)`). */
    fun turnedRound(network: RailwayNetworkEngine.RailwayNetwork, placement: TrainPlacement): TrainPlacement {
        val traversal = placement.position.traversal
        val offset = placement.position.offset
        val headLen = requireNotNull(network.edge(traversal.edge)) { "Unknown edge ${traversal.edge}" }.length
        val rest = Math.subtractExact(headLen, offset)
        val back = traversal.reversed
        if (placement.length <= 0L) {
            return TrainPlacement(TrainCorePosition(back, rest), emptyList(), placement.length)
        }
        val trail = RouteFollowingEngine.trailTraversals(network, traversal, placement.trailEdges)
        val tail = trail?.lastOrNull()
            ?: return TrainPlacement(TrainCorePosition(back, Math.addExact(rest, placement.length)), emptyList(), placement.length)
        val between = placement.trailEdges.dropLast(1)
        var before = offset
        for (edgeId in between) {
            val len = requireNotNull(network.edge(edgeId)) { "Unknown edge $edgeId" }.length
            before = Math.addExact(before, len)
        }
        val newHead = TrainCorePosition(tail.reversed, Math.subtractExact(placement.length, before))
        return TrainPlacement(newHead, between.asReversed() + traversal.edge, placement.length)
    }

    private fun insertSorted(place: Int, list: MutableList<Int>) {
        var i = list.size
        while (i > 0 && list[i - 1] > place) i -= 1
        list.add(i, place)
    }

    // endregion
}
