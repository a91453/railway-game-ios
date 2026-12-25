package io.github.a91453.railwaygame

/*
 * Decision 2153 (Android port of decision 1363): deadlock rescue step 650 of
 * `Sources/GameCore/Railway/DeadlockRescue/FollowingServiceChangingBerth.swift`,
 * rule for rule, over plain values.
 *
 * When a deadlock forms and a service following others (`!request.departs`) is
 * stopped short of its destination station while another platform at that
 * station stands free, this step diverts the first such service (in ascending
 * train ID order) onto the shortest valid alternative berth within
 * [FollowingServiceChangingBerthEngine.DETOUR_ALLOWANCE] where it can advance
 * at least 1 unit and where standing at that berth frees another train in the
 * deadlock.
 *
 * GameCore stays the only authority for a running game. Nothing here mutates
 * its input world in place; it returns the updated world and diverted train ID.
 * Change iOS first: the tests lock the Swift source.
 */

/** A train snapshot as read and updated by [FollowingServiceChangingBerthEngine]. */
internal data class FollowSvcBerthTrain(
    val id: Long,
    val length: Long = 0L,
    val position: EmptyRunPlatPosition? = null,
    val trailEdges: List<Long> = emptyList(),
    val movementRate: Long = 0L,
    val movementEdges: List<Long> = emptyList(),
    val movementCursor: Int = 0,
    val movementEnd: Long? = null,
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val execution: EmptyRunPlatExecution? = null,
    val hasReservation: Boolean = false,
    /** Opaque tag preserving rerouted/reserved train state across callbacks. */
    val tag: Long = 0L,
) {
    val placement: EmptyRunPlatPlacement?
        get() = position?.let { EmptyRunPlatPlacement(it, trailEdges, length) }

    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)
}

/** World snapshot read and transformed by [FollowingServiceChangingBerthEngine]. */
internal data class FollowSvcBerthWorld(
    val network: EmptyRunPlatNetwork,
    val trains: List<FollowSvcBerthTrain>,
) {
    /** Copy of this world with [train] replacing the entry of the same ID (`GameWorld.replacing(_:)`). */
    fun replacing(train: FollowSvcBerthTrain): FollowSvcBerthWorld {
        val index = trains.indexOfFirst { it.id == train.id }
        if (index < 0) return this
        val updated = trains.toMutableList()
        updated[index] = train
        return copy(trains = updated)
    }
}

/** Result of reserving a route or departure (`GameWorld.Reserving`). */
internal sealed interface FollowSvcBerthReserving {
    data class Granted(val train: FollowSvcBerthTrain) : FollowSvcBerthReserving
    data class Held(val by: Long) : FollowSvcBerthReserving
}

/** Result of advancing a train by a distance (`GameWorld.travelling(_:distance:memo:)`). */
internal data class FollowSvcBerthStep(
    val position: EmptyRunPlatPosition?,
    val cursor: Int,
)

/** Pure result of [FollowingServiceChangingBerthEngine.followingServiceChangingBerth]. */
internal data class FollowSvcBerthResult(
    val world: FollowSvcBerthWorld,
    val trainId: Long?,
)

/** World-derived traffic, reservation and routing callbacks for [FollowingServiceChangingBerthEngine]. */
internal interface FollowSvcBerthContext<Memo, Holders, Blocked, Cover> {
    fun newAsideMemo(): Memo

    fun trackHolders(world: FollowSvcBerthWorld, memo: Memo): Holders

    fun blockedTrack(world: FollowSvcBerthWorld, except: Long, holders: Holders): Blocked

    fun opposingServiceTraversals(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, memo: Memo): Set<InterlockingTraversal>

    fun path(
        world: FollowSvcBerthWorld,
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        avoiding: Blocked,
        forbidden: Set<InterlockingTraversal>,
        only: EmptyRunPlatBerth,
    ): EmptyRunPlatPath?

    fun terminusTraversals(world: FollowSvcBerthWorld, along: EmptyRunPlatPath, toStation: Long): Set<InterlockingTraversal>

    fun goesOn(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, memo: Memo): Boolean

    fun rerouted(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): FollowSvcBerthTrain

    fun reserving(
        world: FollowSvcBerthWorld,
        candidate: FollowSvcBerthTrain,
        following: Boolean,
        memo: Memo,
    ): FollowSvcBerthReserving

    fun travelling(world: FollowSvcBerthWorld, train: FollowSvcBerthTrain, distance: Long, memo: Memo): FollowSvcBerthStep

    fun reservingDeparture(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Memo): FollowSvcBerthReserving

    fun envelopeCover(world: FollowSvcBerthWorld, candidate: FollowSvcBerthTrain, memo: Memo): Cover

    fun holder(world: FollowSvcBerthWorld, cover: Cover, except: Long, holders: Holders): Long?
}

/** Deadlock rescue step 650 of decision 1363 (`FollowingServiceChangingBerth.swift`). */
internal object FollowingServiceChangingBerthEngine {
    /** Maximum detour over remaining route length: 400 m (`GameWorld.detourAllowance`). */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /**
     * Diverts the first following service (`!request.departs`) in [stuck] (by
     * ascending train ID) onto another free berth of its destination station
     * that frees at least one other train of [stuck]
     * (`GameWorld.followingServiceChangingBerth(in:memo:)`).
     */
    fun <Memo, Holders, Blocked, Cover> followingServiceChangingBerth(
        world: FollowSvcBerthWorld,
        stuck: Map<Long, DeadlockResStuckEntry<FollowSvcBerthTrain>>,
        memo: Memo,
        context: FollowSvcBerthContext<Memo, Holders, Blocked, Cover>,
    ): FollowSvcBerthResult {
        val holders = context.trackHolders(world, memo)
        for (id in stuck.keys.sorted()) {
            val request = stuck[id]
            if (request == null || request.departs) continue
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val train = world.trains[index]
            val exec = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val position = train.position ?: continue
            val start = train.placement ?: continue
            if (train.movementRate <= 0L) continue
            val stop = exec.stop
            val cycle = exec.cycle
            val station = train.timetable[stop].station

            val taken = HashSet<Long>()
            for (other in world.trains) {
                if (other.id == id) continue
                val otherExec = other.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
                if (other.timetable[otherExec.stop].station != station) continue
                val last = other.movementEdges.lastOrNull()
                if (last != null) {
                    taken.add(last)
                } else {
                    other.position?.traversal?.edge?.let { taken.add(it) }
                }
            }
            val currentBerth = train.movementEdges.lastOrNull()
            val blocked = context.blockedTrack(world, id, holders)
            val forbidden = context.opposingServiceTraversals(world, train, memo)
            val left = world.network.routeLength(train.position, train.remainingEdges, train.movementEnd)
            val limit = EmptyRunPlatNetwork.sumOrNull(left, DETOUR_ALLOWANCE)
            var bestTrain: FollowSvcBerthTrain? = null
            var bestDistance = Long.MAX_VALUE
            for (berth in world.network.berths(station, train.length)) {
                if (berth.traversal.edge in taken || berth.traversal.edge == currentBerth) continue
                val free = context.path(world, position, station, train.length, blocked, emptySet(), berth) ?: continue
                val allowedForbidden = forbidden - context.terminusTraversals(world, free, station)
                val way = context.path(world, position, station, train.length, blocked, allowedForbidden, berth) ?: continue
                if (way.distance <= 0L) continue
                if (limit != null && way.distance > limit) continue
                if (way.distance >= bestDistance) continue
                if (!context.goesOn(world, train, way, stop, memo)) continue
                val rerouted = context.rerouted(world, train, way, stop, cycle)
                val granted = (context.reserving(world, rerouted, following = true, memo) as? FollowSvcBerthReserving.Granted)?.train
                    ?: continue
                val step = context.travelling(world, granted, distance = 1L, memo = memo)
                if (step.position == granted.position && step.cursor == granted.movementCursor) continue
                val there = world.network.placementAfter(start, way)
                val standing = train.copy(
                    position = there.position,
                    trailEdges = there.trailEdges,
                    movementEdges = emptyList(),
                    movementCursor = 0,
                    movementEnd = way.end,
                    hasReservation = false,
                )
                val aside = world.replacing(standing)
                val asideMemo = context.newAsideMemo()
                val asideHolders = context.trackHolders(aside, asideMemo)
                var freed = false
                for ((otherId, otherReq) in stuck) {
                    if (otherId == id) continue
                    if (otherReq.departs) {
                        if (context.reservingDeparture(aside, otherReq.candidate, asideMemo) is FollowSvcBerthReserving.Granted) {
                            freed = true
                        }
                    } else {
                        val cover = context.envelopeCover(aside, otherReq.candidate, asideMemo)
                        if (context.holder(aside, cover, otherId, asideHolders) == null) {
                            freed = true
                        }
                    }
                    if (freed) break
                }
                if (!freed) continue
                bestTrain = granted
                bestDistance = way.distance
            }
            if (bestTrain != null) {
                val updatedTrains = world.trains.toMutableList()
                updatedTrains[index] = bestTrain
                return FollowSvcBerthResult(world.copy(trains = updatedTrains), id)
            }
        }
        return FollowSvcBerthResult(world, null)
    }
}
