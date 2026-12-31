package io.github.a91453.railwaygame

/*
 * Decision 2216 (Android 1:1 port of ARCHITECTURE decisions 1994 and 2171):
 * `Sources/GameCore/Railway/DepotTurnBack.swift`, rule for rule, over plain
 * values.
 *
 * At many real depots the lead does not reach every siding: it runs in on a
 * headshunt at the end of the yard and the remaining (inside) sidings leave
 * that track backwards. A train runs into a headshunt, turns round and backs
 * onto an inside siding, and comes forward to a headshunt again before leaving
 * for a service run. Decision 2171 caches `deadlockedTrains(memo:)` once per
 * world snapshot `(trains, lines, now)` and borrows step routes while keeping
 * its own fresh track holders.
 *
 * All new types are nested inside [DepotTurnBackEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches.
 * Reuses [DepotEngine], [TandemDepotEngine], [RunDepotEngine] and
 * [RailwayTrainsNetwork] directly without modifying any existing file.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). Where Swift traps on overflow this throws
 * [ArithmeticException]. GameCore stays the sole authority for a running game;
 * change iOS first (tests lock the Swift source SHA-256).
 */

/** Depot internal turn-back (headshunt / inside-siding) rules (`DepotTurnBack.swift`). */
internal object DepotTurnBackEngine {
    // region Constants

    /**
     * Decision 1994: how long before a run it could leave on a train on a
     * headshunt stays there rather than be put away: 15 minutes
     * (`GameWorld.yardStay`).
     */
    const val YARD_STAY: Long = 15L * GameTime.SECONDS_PER_MINUTE

    /** `ServiceDwell.terminalMinimum`, in seconds. */
    const val TERMINAL_MINIMUM_DWELL: Long = DepotEngine.TERMINAL_MINIMUM_DWELL

    /** `LineRun.earliestDispatch`, in seconds. */
    const val EARLIEST_DISPATCH: Long = RunDepotEngine.EARLIEST_DISPATCH

    /** `LineRun.latestDispatch`, in seconds. */
    const val LATEST_DISPATCH: Long = RunDepotEngine.LATEST_DISPATCH

    /** `GameWorld.runDepotLookahead`, in seconds. */
    const val RUN_DEPOT_LOOKAHEAD: Long = RunDepotEngine.RUN_DEPOT_LOOKAHEAD

    // endregion

    // region Data structures

    /** Cache key for [depotYard] (`PathMemo.DepotYardKey`). */
    data class DepotYardKey(
        val station: Long,
        val length: Long,
    )

    /**
     * Decision 1994: a depot with sidings reached only by turning back inside
     * it (`GameWorld.DepotYard`).
     */
    data class DepotYard(
        /**
         * Each inside siding (no way leads there from outside without turning
         * back) mapped to the headshunts it is reached from, in ascending edge
         * ID order.
         */
        val turns: Map<Long, List<Long>>,
        /** Sidings reached neither from outside nor from any headshunt. */
        val cutOff: Set<Long>,
        /** Every headshunt appearing in [turns]. */
        val headshunts: Set<Long>,
    )

    /**
     * Decision 1994: what a yard has left for a train (`GameWorld.YardRoom`).
     */
    data class YardRoom(
        /** Sidings reached from outside that are not headshunts, with a berth now. */
        val plain: MutableSet<Long> = LinkedHashSet(),
        /** Empty headshunts. */
        val headshunts: MutableSet<Long> = LinkedHashSet(),
        /** Headshunts with a berth only behind trains standing there (decision 1725). */
        val behind: MutableSet<Long> = LinkedHashSet(),
        /** Inside sidings with a berth now. */
        val open: MutableSet<Long> = LinkedHashSet(),
        /** How many more trains like it each inside siding takes in the end. */
        val inside: MutableMap<Long, Int> = LinkedHashMap(),
    ) {
        /** Inside sidings with room left that are reached from [headshunt]. */
        fun inside(fromHeadshunt: Long, yard: DepotYard): Set<Long> =
            inside.keys.filterTo(LinkedHashSet()) { yard.turns[it]?.contains(fromHeadshunt) == true }

        /** Takes one place on the lowest-ID inside siding reached from [headshunt], if any. */
        fun takeInside(fromHeadshunt: Long, yard: DepotYard) {
            val siding = inside(fromHeadshunt, yard).minOrNull() ?: return
            val left = inside[siding] ?: return
            if (left > 1) inside[siding] = left - 1 else inside.remove(siding)
        }
    }

    /**
     * Decision 1994: a run that wants a train out of a depot (`GameWorld.YardCall`).
     */
    data class YardCall(
        val at: Long,
        val stop: Long,
        val trip: EmptyTurnBackTrip,
    )

    /**
     * Decision 1994: a train inside [depot] to come forward (`GameWorld.YardMove`).
     */
    data class YardMove(
        val depot: Long,
        val at: Long,
        val index: Int,
        val trip: EmptyTurnBackTrip,
        val forward: DeadlockDetTrain,
        val onward: EmptyTurnBackTrip,
    )

    /**
     * Decision 2171: cached deadlocked train IDs keyed by exact trains, lines
     * and game second (`GameWorld.DeadlockedTrains`).
     */
    data class DeadlockedTrains(
        val trains: List<DeadlockDetTrain>,
        val lines: List<DepotEngine.Line>,
        val now: GameTime,
        val ids: Set<Long>,
    )

    /**
     * Decision 2171: audit counters verifying cached/route-lent deadlock
     * searches against independent uncached searches (`GameWorld.AnswerAudit`).
     */
    class AnswerAudit(
        var deadlocksKept: Int = 0,
        var deadlocksSearched: Int = 0,
    )

    /** Result of [yardTargets]: currently free targets and all targets. */
    data class YardTargets(
        val free: Set<Long>,
        val all: Set<Long>,
    )

    /** Result of [yardRun]: the internal trip and ending placement. */
    data class YardRunResult(
        val trip: EmptyTurnBackTrip,
        val end: EmptyRunPlatPlacement,
    )

    /**
     * World slice read by [DepotTurnBackEngine]: [base] plus closed edges
     * (`network.isClosed`, checking `closedEdges` only).
     */
    data class World(
        val base: DepotEngine.World,
        val closedEdges: Set<Long> = emptySet(),
    ) {
        internal val ways: RailwayTrainsNetwork by lazy { RailwayTrainsNetwork(base.network) }

        fun isClosed(edge: Long): Boolean = closedEdges.isNotEmpty() && edge in closedEdges
    }

    /**
     * Per-step memo extending [DepotEngine.Memo] with `depotYards` and
     * decision 2171's `deadlocked` cache.
     */
    open class Memo : DepotEngine.Memo() {
        val depotYards: MutableMap<DepotYardKey, DepotEngine.Kept<DepotYard>> = HashMap()
        var deadlocked: DeadlockedTrains? = null
        var answerAudit: AnswerAudit? = null
    }

    /**
     * Callbacks needed beyond [DepotEngine.Context] for decision 2171's
     * deadlock search and audit verification.
     */
    interface Context : DepotEngine.Context {
        /**
         * Under traffic control, runs `deadlock(memo: &asked)` on a fresh
         * `DirectionMemo` lent the step's routes (decision 1306 / 2171) and
         * returns the deadlocked train IDs.
         */
        fun deadlockWithRoutes(world: World, memo: Memo): Set<Long>

        /**
         * Independent uncached `Set(deadlockedTrains())`: used without traffic
         * control and by [AnswerAudit] to cross-check cached/lent answers.
         */
        fun deadlockedTrainsUncached(world: World): Set<Long>
    }

    /**
     * Builds a [Context] wrapping [base] with all [DepotEngine.Context] yard
     * hooks wired directly to [DepotTurnBackEngine], so [DepotEngine] and
     * [RunDepotEngine] call straight into these rules without circular setup.
     */
    fun wiredContext(
        world: World,
        base: DepotEngine.Context,
        deadlockWithRoutes: (World, Memo) -> Set<Long>,
        deadlockedTrainsUncached: (World) -> Set<Long>,
    ): Context = object : Context, DepotEngine.Context by base {
        override fun deadlockWithRoutes(world: World, memo: Memo): Set<Long> =
            deadlockWithRoutes.invoke(world, memo)

        override fun deadlockedTrainsUncached(world: World): Set<Long> =
            deadlockedTrainsUncached.invoke(world)

        override fun yard(
            world: DepotEngine.World,
            station: Long,
            train: DeadlockDetTrain,
            memo: DepotEngine.Memo,
        ): DepotEngine.Yard? {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            val yard = depotYard(w, station, train.length, m) ?: return null
            return DepotEngine.Yard(yardBerths(w, station, yard, train))
        }

        override fun standsInside(
            world: DepotEngine.World,
            train: DeadlockDetTrain,
            depot: Long,
            memo: DepotEngine.Memo,
        ): Boolean {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return standsInside(w, train, depot, m)
        }

        override fun trainsByWayOut(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            depot: Long,
            memo: DepotEngine.Memo,
        ): List<Long> {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return trainsByWayOut(w, line, depot, m)
        }

        override fun pullOutFromInside(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            train: DeadlockDetTrain,
            depot: Long,
            stop: Long,
            way: EmptyRunPlatRingDirection?,
            memo: DepotEngine.Memo,
        ): EmptyTurnBackTrip? {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return pullOutFromInside(w, line, train, depot, stop, way, m, this)
        }

        override fun trainComingForward(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            memo: DepotEngine.Memo,
        ): DepotEngine.Move? {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return trainComingForward(w, line, m, this)
        }

        override fun trainPuttingAway(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            memo: DepotEngine.Memo,
        ): DepotEngine.Move? {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return trainPuttingAway(w, line, m, this)
        }

        override fun timesToComeForward(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            memo: DepotEngine.Memo,
        ): List<Long> {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return trainsToComeForward(w, line, m, this).map { it.at }
        }

        override fun hasTrainOnAHeadshunt(
            world: DepotEngine.World,
            line: DepotEngine.Line,
            memo: DepotEngine.Memo,
        ): Boolean {
            val w = World(world, closedEdges)
            val m = memo as? Memo ?: Memo()
            return hasTrainOnAHeadshunt(w, line, m)
        }

        private val closedEdges: Set<Long> get() = world.closedEdges
    }

    // endregion

    // region The yard

    /**
     * Decision 1994: the yard of depot [station] for a train [length] long, or
     * `null` when every siding the train fits is reached from outside or none
     * is reached by turning back (`depotYard(_:length:paths:)`).
     */
    fun depotYard(world: World, station: Long, length: Long, memo: Memo): DepotYard? {
        val key = DepotYardKey(station, length)
        memo.depotYards[key]?.let { return it.value }
        val yard = workedOutDepotYard(world, station, length, memo)
        memo.depotYards[key] = DepotEngine.Kept(yard)
        return yard
    }

    private fun workedOutDepotYard(world: World, station: Long, length: Long, memo: Memo): DepotYard? {
        if (!world.base.isDepot(station)) return null
        val sidings = world.base.network.berths(station, length).mapTo(HashSet()) { it.traversal.edge }.sorted()
        val first = sidings.firstOrNull() ?: return null
        if (sidings.size <= 1) return null
        val sidingSet = sidings.toSet()
        val others = DepotEngine.sidings(world.base, first, memo).filterTo(HashSet()) { it !in sidingSet }
        val reached = LinkedHashSet<Long>()
        val around = LinkedHashMap<Long, Set<Long>>()
        for (siding in sidings) {
            val shut = trackShutIn(world, fromEdge = siding, keepingOff = others)
            if (shut != null) around[siding] = shut else reached += siding
        }
        if (around.isEmpty() || reached.isEmpty()) return null
        val turns = LinkedHashMap<Long, List<Long>>()
        for ((siding, track) in around) {
            val headshunts = reached.filter { it in track }.sorted()
            if (headshunts.isNotEmpty()) turns[siding] = headshunts
        }
        if (turns.isEmpty()) return null
        val cutOff = around.keys.filterTo(LinkedHashSet()) { it !in turns.keys }
        val headshunts = turns.values.flatMapTo(LinkedHashSet()) { it }
        return DepotYard(turns = turns, cutOff = cutOff, headshunts = headshunts)
    }

    /**
     * Decision 1994: edges reachable from [fromEdge] either way without turning
     * straight back, keeping off [keepingOff] and closed track, or `null` when
     * any reached edge carries a platform of a non-depot station
     * (`trackShutIn(from:keepingOff:)`).
     */
    private fun trackShutIn(world: World, fromEdge: Long, keepingOff: Set<Long>): Set<Long>? {
        val seen = HashSet<InterlockingTraversal>()
        val fwd = InterlockingTraversal(fromEdge, InterlockingDirection.FORWARD)
        val bwd = InterlockingTraversal(fromEdge, InterlockingDirection.BACKWARD)
        seen += fwd
        seen += bwd
        val ahead = ArrayList<InterlockingTraversal>()
        ahead += fwd
        ahead += bwd
        while (ahead.isNotEmpty()) {
            val last = ahead.removeAt(ahead.lastIndex)
            for (next in world.ways.transitions(last)) {
                if (next.edge in keepingOff || world.isClosed(next.edge) || !seen.add(next)) continue
                if (world.base.network.platformsOn(next.edge).any { world.base.isPlainStation(it.station) }) {
                    return null
                }
                ahead += next
            }
        }
        return seen.mapTo(LinkedHashSet()) { it.edge }
    }

    /**
     * Decision 1994: the depot inside whose yard [train] runs or ran last, or
     * `null` (`yard(ofRun:)`).
     */
    fun yardOfRun(world: DepotEngine.World, train: DeadlockDetTrain): Long? {
        if (train.timetable.size != 2) return null
        val station = train.timetable[0].station
        if (station != train.timetable[1].station || !world.isDepot(station)) return null
        return station
    }

    /** Edge [train]'s head is on, or `null` when unplaced (`headEdge(of:)`). */
    private fun headEdge(train: DeadlockDetTrain): Long? = train.position?.traversal?.edge

    /**
     * Decision 1994: whether [train] stands on an inside siding of depot
     * [station] (`standsInside(_:depot:paths:)`).
     */
    fun standsInside(world: World, train: DeadlockDetTrain, station: Long, memo: Memo): Boolean {
        val yard = depotYard(world, station, train.length, memo) ?: return false
        val edge = headEdge(train) ?: return false
        return yard.turns[edge] != null
    }

    // endregion

    // region Room

    private data class TurnOrder(val rank: Int, val sent: Long, val id: Long) : Comparable<TurnOrder> {
        override fun compareTo(other: TurnOrder): Int =
            compareValuesBy(this, other, TurnOrder::rank, TurnOrder::sent, TurnOrder::id)
    }

    /**
     * Decision 1994: what of depot [station]'s [yard] is left for [train]
     * (`yardRoom(_:_:for:)`).
     */
    fun yardRoom(world: World, station: Long, yard: DepotYard, train: DeadlockDetTrain): YardRoom {
        val base = world.base
        val use = TandemDepotEngine.depotUse(base, station, besides = train.id).sidings
        val behind: Set<Long> = if (TandemDepotEngine.hasTandemSidings(base, station, train.length)) {
            TandemDepotEngine.tandemBerths(base, station, train).behind.mapTo(HashSet()) { it.traversal.edge }
        } else {
            emptySet()
        }

        fun headshuntOf(candidate: DeadlockDetTrain): Long? {
            val ends = candidate.execution != null && candidate.timetable.lastOrNull()?.station == station
            if (ends) {
                val last = candidate.movementEdges.lastOrNull()
                if (last != null) return if (last in yard.headshunts) last else null
            }
            if (!ends && candidate.execution != null) return null
            val head = headEdge(candidate) ?: return null
            return if (head in yard.headshunts) head else null
        }

        fun sidingOf(candidate: DeadlockDetTrain): Long? {
            val ends = candidate.execution != null && candidate.timetable.lastOrNull()?.station == station
            val edge = (if (ends) candidate.movementEdges.lastOrNull() else null) ?: headEdge(candidate) ?: return null
            return if (yard.turns[edge] != null) edge else null
        }

        val room = YardRoom()
        for (platform in base.network.platformsOf(station)) {
            if (platform.length < train.length || platform.edge in yard.cutOff) continue
            val edge = platform.edge
            val isEmpty = use[edge] == null
            val hasBerth = isEmpty || edge in behind
            when {
                edge in yard.headshunts -> {
                    if (isEmpty) room.headshunts += edge else if (hasBerth) room.behind += edge
                }
                yard.turns[edge] != null -> {
                    if (hasBerth) room.open += edge
                    val there = base.trains.filter { it.id != train.id && sidingOf(it) == edge }
                    if (!there.all { TandemDepotEngine.stablesWith(base, train.id, it.id) }) continue
                    val left = TandemDepotEngine.stablingSlots(platform.length, train.length) - there.size
                    if (left > 0) room.inside[edge] = left
                }
                hasBerth -> {
                    room.plain += edge
                }
            }
        }

        fun turnOf(candidate: DeadlockDetTrain): TurnOrder? {
            if (headshuntOf(candidate) != null) return TurnOrder(0, 0L, candidate.id)
            if (candidate.execution == null || candidate.timetable.lastOrNull()?.station != station ||
                candidate.movementEdges.isNotEmpty() ||
                (yardOfRun(base, candidate) != station && base.isStopped(candidate, station))
            ) {
                return null
            }
            return TurnOrder(1, candidate.times?.arrival?.seconds ?: Long.MAX_VALUE, candidate.id)
        }

        val own = turnOf(train) ?: TurnOrder(2, 0L, train.id)
        val standing = headshuntOf(train)
        val before = base.trains
            .mapNotNull { other ->
                if (other.id == train.id) null else turnOf(other)?.let { it to other }
            }
            .filter { it.first < own }
            .sortedBy { it.first }

        for ((_, other) in before) {
            val headshuntEdge = headshuntOf(other)
            if (headshuntEdge != null) {
                if (headshuntEdge != standing) room.takeInside(headshuntEdge, yard)
                continue
            }
            val head = headEdge(other)
            val headshunts = if (head != null) yard.turns[head] else null
            if (headshunts != null) {
                val taken = headshunts.firstOrNull { it in room.headshunts }
                if (taken != null) room.headshunts.remove(taken)
                continue
            }
            val plain = room.plain.minOrNull()
            if (plain != null) {
                room.plain.remove(plain)
                continue
            }
            val taken = room.headshunts.sorted().firstOrNull { room.inside(it, yard).isNotEmpty() }
                ?: room.headshunts.minOrNull()
            if (taken != null) {
                room.headshunts.remove(taken)
                room.takeInside(taken, yard)
            }
        }
        return room
    }

    /**
     * Decision 1994: sidings of [room] that [train] from outside may run in to
     * (`enterableSidings(_:_:for:of:)`).
     */
    internal fun enterableSidings(
        world: World,
        room: YardRoom,
        yard: DepotYard,
        train: DeadlockDetTrain,
        station: Long,
    ): Set<Long> {
        if (room.plain.isNotEmpty()) return room.plain.toSet()
        val hasRuns = world.base.assignedLine(train.id)?.hasRuns == true
        val empty = room.headshunts.filterTo(LinkedHashSet()) {
            (hasRuns && room.inside(it, yard).isNotEmpty()) || mayStay(world, train, it, yard, station)
        }
        if (empty.isNotEmpty()) return empty
        return room.behind.filterTo(LinkedHashSet()) {
            room.inside(it, yard).isEmpty() && mayStay(world, train, it, yard, station)
        }
    }

    /**
     * Decision 1994: whether [train] may stand overnight on [headshunt] of
     * depot [station] (`mayStay(_:on:_:of:)`).
     */
    internal fun mayStay(
        world: World,
        train: DeadlockDetTrain,
        headshunt: Long,
        yard: DepotYard,
        station: Long,
    ): Boolean {
        val base = world.base
        val use = TandemDepotEngine.depotUse(base, station, besides = train.id).sidings
        return base.trains.all { other ->
            if (other.id == train.id) return@all true
            val ends = other.execution != null && other.timetable.lastOrNull()?.station == station
            val siding = (if (ends) other.movementEdges.lastOrNull() else null) ?: headEdge(other) ?: return@all true
            val headshunts = yard.turns[siding] ?: return@all true
            if (headshunt !in headshunts || headshunts.any { it != headshunt && use[it] == null }) return@all true
            TandemDepotEngine.stablesWith(base, train.id, other.id)
        }
    }

    /**
     * Decision 1994: how many more trains like [train] from outside depot
     * [station] has a siding for in the end (`yardSidingsLeft(_:_:for:)`).
     */
    fun yardSidingsLeft(world: World, station: Long, yard: DepotYard, train: DeadlockDetTrain): Int {
        val room = yardRoom(world, station, yard, train)
        val hasRuns = world.base.assignedLine(train.id)?.hasRuns == true
        val insideCount = if (hasRuns) room.inside.values.sum() else 0
        val headshuntCount = room.headshunts.count { mayStay(world, train, it, yard, station) }
        return Math.addExact(Math.addExact(room.plain.size, insideCount), headshuntCount)
    }

    /**
     * Decision 1994: berths `freeDepotBerths` gives at depot [station] with a
     * [yard], or `null` when none are enterable (`yardBerths(_:_:for:)`).
     */
    fun yardBerths(world: World, station: Long, yard: DepotYard, train: DeadlockDetTrain): Set<EmptyRunPlatBerth>? {
        val base = world.base
        val room = yardRoom(world, station, yard, train)
        if (train.execution != null && yardOfRun(base, train) == station) {
            val siding = headEdge(train)
            if (siding != null) {
                val (free, all) = yardTargets(siding, yard, room)
                if (all.isNotEmpty()) {
                    return yardBerthsOn(base, if (free.isEmpty()) all else free, station, train)
                }
            }
        }
        val sidings = enterableSidings(world, room, yard, train, station)
        val wanted = base.trains.mapNotNullTo(HashSet()) { other ->
            if (other.id == train.id || other.execution == null || other.movementEdges.isNotEmpty() ||
                yardOfRun(base, other) != station
            ) {
                return@mapNotNullTo null
            }
            val head = headEdge(other) ?: return@mapNotNullTo null
            val headshunts = yard.turns[head] ?: return@mapNotNullTo null
            if (headshunts.size == 1) headshunts[0] else null
        }
        val kept = sidings.filterTo(LinkedHashSet()) { it !in wanted }
        val berths = yardBerthsOn(base, if (kept.isEmpty()) sidings else kept, station, train)
        return berths.ifEmpty { null }
    }

    /**
     * Decision 1994: where a train on [siding] of a yard turns back to
     * (`yardTargets(from:_:room:)`).
     */
    internal fun yardTargets(siding: Long, yard: DepotYard, room: YardRoom): YardTargets {
        val headshunts = yard.turns[siding]
        if (headshunts != null) {
            return YardTargets(
                free = room.headshunts.filterTo(LinkedHashSet()) { it in headshunts },
                all = headshunts.toCollection(LinkedHashSet()),
            )
        }
        val free = room.inside(siding, yard).filterTo(LinkedHashSet()) { it in room.open }
        val all = yard.turns.keys.filterTo(LinkedHashSet()) { siding in yard.turns.getValue(it) }
        return YardTargets(free = free, all = all)
    }

    /** Berths [train] may run to on [sidings] of depot [station] (`yardBerths(on:of:for:)`). */
    private fun yardBerthsOn(
        base: DepotEngine.World,
        sidings: Set<Long>,
        station: Long,
        train: DeadlockDetTrain,
    ): Set<EmptyRunPlatBerth> {
        if (TandemDepotEngine.hasTandemSidings(base, station, train.length)) {
            val berths = TandemDepotEngine.tandemBerths(base, station, train)
            val free = (berths.empty + berths.behind).filterTo(LinkedHashSet()) { it.traversal.edge in sidings }
            if (free.isNotEmpty()) return free
        }
        return base.network.berths(station, train.length).filterTo(LinkedHashSet()) { it.traversal.edge in sidings }
    }

    // endregion

    // region Runs inside the yard

    /**
     * Decision 1994: fastest empty run of [train] of [line] inside depot
     * [station] to one of [sidings], trying `turns = true` before `false`
     * (`yardRun(of:for:in:to:out:paths:)`).
     */
    internal fun yardRun(
        world: World,
        line: DepotEngine.Line,
        train: DeadlockDetTrain,
        station: Long,
        sidings: Set<Long>,
        out: Boolean,
        memo: Memo,
        context: DepotEngine.Context,
    ): YardRunResult? {
        val placement = train.placement
        if (sidings.isEmpty() || placement == null) return null
        val base = world.base
        val eligible = yardBerthsOn(base, sidings, station, train)
        var hasBest = false
        var bestSeconds = 0L
        var bestTurns = false
        var bestEnd: EmptyRunPlatPlacement? = null
        // Swift loops `for turns in [true, false]` — ties go to `true`.
        for (turns in booleanArrayOf(true, false)) {
            val from = if (turns) base.network.turnedRound(placement) else placement
            val path = context.path(base, from.position, station, train.length, eligible = eligible, keepingLeft = true, memo = memo)
                ?: continue
            if (path.distance <= 0L) continue
            val seconds = context.plannedSeconds(base, from, path, line) ?: continue
            if (hasBest && seconds >= bestSeconds) continue
            hasBest = true
            bestSeconds = seconds
            bestTurns = turns
            bestEnd = base.network.placementAfter(from, path)
        }
        val end = bestEnd ?: return null
        val trip = EmptyTurnBackTrip(
            turnsFirst = bestTurns,
            start = placement.position,
            deadhead = EmptyTurnBackDeadheadRun(
                from = station,
                to = station,
                seconds = bestSeconds,
                turnsBack = out,
            ),
        )
        return YardRunResult(trip = trip, end = end)
    }

    /**
     * Decision 1994: way of [train] inside depot [station] out to [stop] for
     * `runPullOut` (`pullOutFromInside(of:for:in:to:way:paths:)`).
     */
    fun pullOutFromInside(
        world: World,
        line: DepotEngine.Line,
        train: DeadlockDetTrain,
        station: Long,
        stop: Long,
        way: EmptyRunPlatRingDirection?,
        memo: Memo,
        context: DepotEngine.Context,
    ): EmptyTurnBackTrip? {
        val yard = depotYard(world, station, train.length, memo) ?: return null
        val siding = headEdge(train) ?: return null
        val headshunts = yard.turns[siding] ?: return null
        val (trip, end) = yardRun(world, line, train, station, headshunts.toSet(), out = true, memo = memo, context = context)
            ?: return null
        val own = trip.deadhead ?: return null
        val there = train.withStand(world.base.network, end)
        val on = DepotEngine.emptyRun(world.base, line, there, listOf(stop), facing = way, memo = memo, context = context)?.deadhead
            ?: return null
        return EmptyTurnBackTrip(
            turnsFirst = trip.turnsFirst,
            start = trip.start,
            deadhead = EmptyTurnBackDeadheadRun(
                from = station,
                to = station,
                seconds = own.seconds,
                turnsBack = true,
                onward = Math.addExact(TERMINAL_MINIMUM_DWELL, on.seconds),
                bound = stop,
            ),
        )
    }

    /**
     * Decision 1994: [line]'s trains in the order `runPullOut` asks those in
     * depot [station] — headshunt trains first when any train stands inside
     * (`trainsByWayOut(of:from:paths:)`).
     */
    fun trainsByWayOut(world: World, line: DepotEngine.Line, station: Long, memo: Memo): List<Long> {
        val base = world.base
        val first = ArrayList<Long>()
        var inside = false
        for (id in line.trains) {
            val index = base.trainIndex(id) ?: continue
            val train = base.trains[index]
            if (train.execution != null) continue
            val yard = depotYard(world, station, train.length, memo) ?: continue
            val head = headEdge(train) ?: continue
            if (yard.turns[head] != null) {
                inside = true
            } else if (head in yard.headshunts) {
                first += id
            }
        }
        return if (inside && first.isNotEmpty()) first + line.trains.filter { it !in first } else line.trains
    }

    /**
     * Decision 1994: moments by which trains must leave depot [station] from
     * where [train] stands, earliest first (`yardCalls(of:in:for:after:memo:)`).
     */
    internal fun yardCalls(
        world: World,
        line: DepotEngine.Line,
        station: Long,
        train: DeadlockDetTrain,
        after: Long,
        memo: Memo,
        context: DepotEngine.Context,
    ): List<YardCall> {
        val base = world.base
        val now = base.now.seconds
        val calls = ArrayList<YardCall>()
        val seen = HashSet<Long>()
        for (stop in line.stops) {
            if (!seen.add(stop)) continue
            for (way in RunDepotEngine.runWays(line)) {
                val soon = RunDepotEngine.pendingRunStarts(base, line, stop, way, memo)
                    .filter { Math.subtractExact(Math.subtractExact(it, EARLIEST_DISPATCH), RUN_DEPOT_LOOKAHEAD) <= now }
                if (soon.isEmpty()) continue
                val pullOut = RunDepotEngine.runPullOut(base, line, stop, way, memo, context)
                if (pullOut != null && pullOut.trip.deadhead?.from != station) continue
                val trip = DepotEngine.emptyRun(base, line, train, listOf(stop), facing = way, memo = memo, context = context)
                    ?: (if (way == null) context.turnBackRun(base, line, train, listOf(stop), memo) else null)
                    ?: continue
                val run = trip.deadhead ?: continue
                val lead = Math.multiplyExact(DepotEngine.lead(run), GameTime.SECONDS_PER_MINUTE)
                val there = Math.addExact(Math.addExact(now, after), lead)
                val ready = RunDepotEngine.runTrainsReady(base, line, stop, way, memo, context)
                    .map { if (it <= there) Long.MIN_VALUE else it }
                val combinedReady = (ready + arrivalsToCome(base, line, stop, way)).sorted()
                for (start in runsMissingTrains(soon, combinedReady)) {
                    if (Math.addExact(start, LATEST_DISPATCH) < there) continue
                    calls += YardCall(
                        at = Math.subtractExact(Math.subtractExact(start, EARLIEST_DISPATCH), lead),
                        stop = stop,
                        trip = trip,
                    )
                }
            }
        }
        return calls.sortedBy { it.at }
    }

    /**
     * Decision 1994: those of [calls] from a stop with a berth now under
     * traffic control; all without (`withRoom(_:for:paths:)`).
     */
    private fun withRoom(
        world: World,
        calls: List<YardCall>,
        train: DeadlockDetTrain,
        memo: Memo,
        context: DepotEngine.Context,
    ): List<YardCall> {
        if (!world.base.isTrafficControlEnabled) return calls
        return calls.filter { RunDepotEngine.endHasRoom(world.base, it.stop, train, memo, context) }
    }

    /**
     * Decision 1994: arrivals of pending runs of [line] that end at [station]
     * (`arrivalsToCome(of:at:way:)`).
     */
    internal fun arrivalsToCome(
        base: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
    ): List<Long> {
        val now = base.now.seconds
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        val arrivals = ArrayList<Long>()
        for ((index, run) in line.runs.withIndex()) {
            if (line.stops[run.to] != station || (way != null && run.way != way) || !line.sends(run)) continue
            val last = run.times.lastOrNull() ?: continue
            val firstDeparture = run.times[0].departure
            for (day in (today - 1L)..(today + 1L)) {
                if (day < 0L || !run.runsOnDay(day) || line.lastRunDay(index) >= day ||
                    !EmptyRunPlatLineRun.fits(run.lastSecond, day)
                ) {
                    continue
                }
                val start = run.startOnDay(day)
                if (Math.addExact(start, LATEST_DISPATCH) >= now) {
                    arrivals += Math.subtractExact(Math.addExact(start, last.arrival), firstDeparture)
                }
            }
        }
        return arrivals
    }

    /** Whether [train]'s timetable is a two-stop run turning back at its end (`turnsBack(_:)`). */
    private fun turnsBack(train: DeadlockDetTrain): Boolean =
        train.timetable.size == 2 && train.timetable[1].reverses

    /** Whether [train] of [line] is turning back out of a depot (`isTurningBack(_:of:outOfDepot:)`). */
    private fun isTurningBack(
        base: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        outOfDepot: Boolean,
    ): Boolean {
        if (!turnsBack(train) || base.isDepot(train.timetable[0].station) != outOfDepot || yardOfRun(base, train) != null) {
            return false
        }
        if (train.execution != null) return train.isDeadheading
        return base.isStopped(train, train.timetable[1].station) && !DepotEngine.isInDepot(base, train, line)
    }

    /**
     * Decision 1994: trains of [line] other than [besides] that take its runs
     * before an inside train (`trainsForward(of:in:besides:paths:)`).
     */
    private fun trainsForward(
        world: World,
        line: DepotEngine.Line,
        station: Long,
        besides: Long?,
        memo: Memo,
    ): Int {
        val base = world.base
        var count = 0
        for (other in line.trains) {
            if (other == besides) continue
            val index = base.trainIndex(other) ?: continue
            val train = base.trains[index]
            if (train.movementRate <= 0L) continue
            if (train.execution != null) {
                if ((yardOfRun(base, train) == station && turnsBack(train)) ||
                    isTurningBack(base, train, line, outOfDepot = true)
                ) {
                    count += 1
                }
            } else {
                val counts = if (base.isStopped(train, station)) {
                    !standsInside(world, train, station, memo)
                } else {
                    isTurningBack(base, train, line, outOfDepot = true)
                }
                if (counts) count += 1
            }
        }
        return count
    }

    /**
     * Decision 1994: for each depot of [line] with trains inside, the first in
     * ID order with a free headshunt and unboxed, with its forward move and
     * wake time (`trainsToComeForward(of:memo:)`).
     */
    fun trainsToComeForward(
        world: World,
        line: DepotEngine.Line,
        memo: Memo,
        context: DepotEngine.Context,
    ): List<YardMove> {
        val base = world.base
        val found = ArrayList<YardMove>()
        for (depot in line.depots) {
            for (id in line.trains) {
                val index = base.trainIndex(id) ?: continue
                val train = base.trains[index]
                if (train.execution != null || train.movementRate <= 0L || !base.isStopped(train, depot)) continue
                val yard = depotYard(world, depot, train.length, memo) ?: continue
                val siding = headEdge(train) ?: continue
                if (yard.turns[siding] == null) continue
                val freeTargets = yardTargets(siding, yard, yardRoom(world, depot, yard, train)).free
                val run = yardRun(world, line, train, depot, freeTargets, out = true, memo = memo, context = context)
                    ?: continue
                if (TandemDepotEngine.isBoxedIn(base, train, depot, run.trip.turnsFirst)) continue
                val there = train.withStand(base.network, run.end)
                val coming = run.trip.deadhead?.let { Math.multiplyExact(DepotEngine.lead(it), GameTime.SECONDS_PER_MINUTE) } ?: 0L
                val calls = withRoom(world, yardCalls(world, line, depot, there, after = coming, memo = memo, context = context), train, memo, context)
                val before = trainsForward(world, line, depot, besides = id, memo = memo)
                if (before < calls.size) {
                    found += YardMove(
                        depot = depot,
                        at = Math.subtractExact(calls[before].at, coming),
                        index = index,
                        trip = run.trip,
                        forward = there,
                        onward = calls[before].trip,
                    )
                }
                break
            }
        }
        return found
    }

    /**
     * Decision 1994: train of [line] to send forward from an inside siding now,
     * or `null` (`trainComingForward(of:memo:)`).
     */
    fun trainComingForward(
        world: World,
        line: DepotEngine.Line,
        memo: Memo,
        context: Context,
    ): DepotEngine.Move? {
        if (!hasYard(world, line, memo)) return null
        val now = world.base.now.seconds
        for (move in trainsToComeForward(world, line, memo, context)) {
            if (move.at > now) continue
            if (!canSetOff(world, world.base.trains[move.index], move.trip, line, memo, context)) continue
            val heldBy = holder(world, move.forward, move.onward, line, memo, context)
            if (heldBy != null && (isWanted(world, move.depot, memo, context) || runsIn(world, heldBy, move.depot, memo, context))) {
                continue
            }
            return DepotEngine.Move(move.index, move.trip)
        }
        return null
    }

    /**
     * Decision 1994: whether train [id] would run in to [depot] now
     * (`runsIn(_:to:memo:)`).
     */
    private fun runsIn(
        world: World,
        id: Long,
        depot: Long,
        memo: Memo,
        context: DepotEngine.Context,
    ): Boolean {
        val base = world.base
        val line = base.lines.firstOrNull { it.hasRuns && id in it.trains } ?: return false
        if (depot !in line.depots) return false
        val index = RunDepotEngine.runDepotEntryCandidates(base, line, memo, context)
            .firstOrNull { base.trains[it].id == id } ?: return false
        val entry = RunDepotEngine.runDepotEntry(base, line, index, memo, context) ?: return false
        if (entry.trip.deadhead?.to != depot) return false
        return canSetOff(world, base.trains[index], entry.trip, line, memo, context)
    }

    /**
     * Decision 1994: train of [line] to put away from a headshunt to an inside
     * siding now, or `null` (`trainPuttingAway(of:memo:)`).
     */
    fun trainPuttingAway(
        world: World,
        line: DepotEngine.Line,
        memo: Memo,
        context: Context,
    ): DepotEngine.Move? {
        if (!hasYard(world, line, memo)) return null
        val base = world.base
        for (depot in line.depots) {
            for (id in line.trains) {
                val index = base.trainIndex(id) ?: continue
                val train = base.trains[index]
                if (train.execution != null || train.movementRate <= 0L || !base.isStopped(train, depot)) continue
                val yard = depotYard(world, depot, train.length, memo) ?: continue
                val siding = headEdge(train) ?: continue
                if (siding !in yard.headshunts) continue
                val trip = puttingAway(world, index, line, depot, yard, siding, memo, context)
                if (trip != null) return DepotEngine.Move(index, trip)
            }
        }
        return null
    }

    private fun puttingAway(
        world: World,
        index: Int,
        line: DepotEngine.Line,
        depot: Long,
        yard: DepotYard,
        siding: Long,
        memo: Memo,
        context: Context,
    ): EmptyTurnBackTrip? {
        val base = world.base
        val train = base.trains[index]
        val freeTargets = yardTargets(siding, yard, yardRoom(world, depot, yard, train)).free
        val run = yardRun(world, line, train, depot, freeTargets, out = false, memo = memo, context = context)
            ?: return null
        if (TandemDepotEngine.isBoxedIn(base, train, depot, run.trip.turnsFirst)) return null
        val before = trainsForward(world, line, depot, besides = train.id, memo = memo)
        val stayLimit = Math.addExact(base.now.seconds, YARD_STAY)
        var soon = yardCalls(world, line, depot, train, after = 0L, memo = memo, context = context)
            .filter { it.at <= stayLimit }
        if (soon.size > before && isWanted(world, depot, memo, context)) {
            soon = withRoom(world, soon, train, memo, context)
                .filter { canSetOff(world, train, it.trip, line, memo, context) }
        }
        if (soon.size > before || !canSetOff(world, train, run.trip, line, memo, context)) return null
        return run.trip
    }

    /**
     * Decision 1994: whether [depot] is wanted by a train outside that has no
     * siding or is in a deadlock (`isWanted(_:memo:)`).
     */
    internal fun isWanted(
        world: World,
        depot: Long,
        memo: Memo,
        context: Context,
    ): Boolean {
        val base = world.base
        val served = base.lines.filter { it.hasRuns && depot in it.depots }
        for (line in served) {
            for (index in RunDepotEngine.runDepotEntryCandidates(base, line, memo, context)) {
                val train = base.trains[index]
                if (DepotEngine.depotHasRoom(base, depot, train, memo, context)) continue
                if (DepotEngine.emptyRun(base, line, train, line.depots, memo = memo, context = context)?.deadhead?.to == depot) {
                    return true
                }
            }
        }
        val stuck = deadlockedTrainsCached(world, memo, context)
        return stuck.isNotEmpty() && served.any { line -> line.trains.any { it in stuck } }
    }

    /**
     * Decision 2171: deadlocked trains cached once per `(trains, lines, now)`
     * snapshot, borrowing step routes under traffic control while keeping
     * independent track holders (`deadlockedTrains(memo:)`).
     */
    internal fun deadlockedTrainsCached(world: World, memo: Memo, context: Context): Set<Long> {
        val base = world.base
        val known = memo.deadlocked
        if (known != null && known.now == base.now && known.trains == base.trains && known.lines == base.lines) {
            memo.answerAudit?.let { audit ->
                audit.deadlocksKept += 1
                require(known.ids == context.deadlockedTrainsUncached(world)) {
                    "the deadlocked trains kept are not those searched for again"
                }
            }
            return known.ids
        }
        val ids = if (base.isTrafficControlEnabled) {
            context.deadlockWithRoutes(world, memo)
        } else {
            context.deadlockedTrainsUncached(world)
        }
        memo.answerAudit?.let { audit ->
            audit.deadlocksSearched += 1
            require(ids == context.deadlockedTrainsUncached(world)) {
                "the deadlocked trains found with the step's paths are not those found without"
            }
        }
        memo.deadlocked = DeadlockedTrains(trains = base.trains, lines = base.lines, now = base.now, ids = ids)
        return ids
    }

    /**
     * Whether a train of [line] stands on a headshunt without a service with an
     * inside siding left for it (`hasTrainOnAHeadshunt(of:paths:)`).
     */
    fun hasTrainOnAHeadshunt(world: World, line: DepotEngine.Line, memo: Memo): Boolean {
        val base = world.base
        for (depot in line.depots) {
            for (id in line.trains) {
                val index = base.trainIndex(id) ?: continue
                val train = base.trains[index]
                if (train.execution != null || train.movementRate <= 0L) continue
                val yard = depotYard(world, depot, train.length, memo) ?: continue
                val siding = headEdge(train) ?: continue
                if (siding !in yard.headshunts) continue
                if (yardRoom(world, depot, yard, train).inside(siding, yard).isNotEmpty()) return true
            }
        }
        return false
    }

    /** Whether some depot of [line] has a yard for its trains (`hasYard(_:paths:)`). */
    private fun hasYard(world: World, line: DepotEngine.Line, memo: Memo): Boolean {
        val base = world.base
        if (!line.hasRuns || base.now.seconds < 0L) return false
        for (depot in line.depots) {
            for (id in line.trains) {
                val index = base.trainIndex(id) ?: continue
                if (depotYard(world, depot, base.trains[index].length, memo) != null) return true
            }
        }
        return false
    }

    private fun canSetOff(
        world: World,
        train: DeadlockDetTrain,
        trip: EmptyTurnBackTrip,
        line: DepotEngine.Line,
        memo: Memo,
        context: DepotEngine.Context,
    ): Boolean = holder(world, train, trip, line, memo, context) == null

    private fun holder(
        world: World,
        train: DeadlockDetTrain,
        trip: EmptyTurnBackTrip,
        line: DepotEngine.Line,
        memo: Memo,
        context: DepotEngine.Context,
    ): Long? {
        val base = world.base
        if (!base.isTrafficControlEnabled) return null
        val leaving = context.firstDeparture(base, train, trip, line.stops) ?: return null
        val reserved = context.reservingDeparture(base, leaving, memo)
        return (reserved as? DeadlockDetReserving.Held)?.by
    }

    /**
     * Decision 1994: those of [starts] (sorted ascending) that find no train in
     * [ready] (`runsMissingTrains(_:ready:)`).
     */
    fun runsMissingTrains(starts: List<Long>, ready: List<Long>): List<Long> {
        var next = 0
        return starts.sorted().filter { start ->
            if (next < ready.size && ready[next] <= start) {
                next += 1
                false
            } else {
                true
            }
        }
    }

    // endregion
}
