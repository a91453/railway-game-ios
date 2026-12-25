package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decision 1911): following a train ahead to
 * another free berth at the destination station on a spread-out double-track
 * line, a 1:1 port of `Sources/GameCore/Railway/FollowingToAnotherBerth.swift`
 * over plain values.
 *
 * When a train ahead stops on the berth a departing service of a spread-out
 * line would take, the departing service looks for the shortest alternative
 * berth at that station within [FollowingToAnotherBerthEngine.DETOUR_ALLOWANCE],
 * clear of standing trains and of where trains bound for the station will stop,
 * respecting opposing service traversals, continuing to its next call, never
 * over single track, and (under block sections) only on legs longer than
 * [FollowingToAnotherBerthEngine.APPROACH_REACH].
 *
 * GameCore stays the sole authority for a running game. Whole numbers only;
 * no floating point. Change iOS first: tests lock the Swift source.
 */

/** Execution phase of a train (`TrainExecution`). */
internal sealed interface FollowBerthExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : FollowBerthExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : FollowBerthExecution
}

/** One entry of a train's timetable (`ScheduledStop`, station field). */
internal data class FollowBerthStop(val station: Long)

/** Position of a train's head on an edge (`TrainPosition.onEdge`). */
internal data class FollowBerthPosition(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** A train snapshot as read by following-to-another-berth rules (`Train`). */
internal data class FollowBerthTrain(
    val id: Long,
    val length: Long,
    val position: FollowBerthPosition? = null,
    val movementRate: Long = 0L,
    val execution: FollowBerthExecution? = null,
    val timetable: List<FollowBerthStop> = emptyList(),
    /** Optional path tag preserved across rerouting/reserving in pure-value tests. */
    val pathTag: Long = 0L,
)

/** A line snapshot as read by following-to-another-berth rules (`ServiceLine`). */
internal data class FollowBerthLine(
    val id: Long,
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    /** Precomputed `GameWorld.isSpreadOut(_:memo:)`. */
    val isSpreadOut: Boolean = false,
) {
    fun containsTrain(id: Long): Boolean = id in trains || patternTrains.any { id in it }
}

/** Membership predicate over track resources (`TrackCover`). */
internal fun interface FollowBerthCover {
    operator fun contains(resource: ApproachLockingResource): Boolean
}

/**
 * Track a train will stand on and junctions it will foul where its current
 * route ends (`GameWorld.Stopping`, decision 1038).
 */
internal data class FollowBerthStopping(
    val occupied: List<ApproachLockingResource>,
    val fouling: List<ApproachLockingResource> = emptyList(),
) {
    /** `Stopping.isOn(_:)`. */
    fun isOn(route: FollowBerthCover): Boolean =
        occupied.any { it in route } || fouling.any { it in route }
}

/** A candidate path to a specific berth (`TrainPath`, distance and identifier). */
internal data class FollowBerthPath(
    val berthEdge: Long,
    val distance: Long,
    val tag: Long = 0L,
)

/** Reservation outcome (`GameWorld.Reserving`). */
internal sealed interface FollowBerthReserving {
    data class Granted(val train: FollowBerthTrain) : FollowBerthReserving

    data class Held(val by: Long) : FollowBerthReserving
}

/** World snapshot read by following-to-another-berth rules (`GameWorld`). */
internal data class FollowBerthWorld(
    val isTrafficControlEnabled: Boolean,
    val blockSections: Boolean,
    val trains: List<FollowBerthTrain>,
    val lines: List<FollowBerthLine> = emptyList(),
) {
    fun assignedLine(trainId: Long): FollowBerthLine? = lines.firstOrNull { it.containsTrain(trainId) }
}

/** External routing, stopping, blocking and reservation queries. */
internal interface FollowBerthOps {
    /** `routeLength(of:)`. */
    fun routeLength(train: FollowBerthTrain): Long

    /** `envelopeCover(of:memo:)`. */
    fun envelopeCover(train: FollowBerthTrain): FollowBerthCover

    /** `stopping(_:)` of a train bound for the destination station. */
    fun stopping(train: FollowBerthTrain): FollowBerthStopping

    /** `blockedTrack(except: except, among: among, holders: trackHolders()).resources`. */
    fun blockedTrackResources(except: Long, among: Set<Long>): Set<ApproachLockingResource>

    /** `opposingServiceTraversals(for: candidate, memo:)`. */
    fun opposingServiceTraversals(candidate: FollowBerthTrain): Set<InterlockingTraversal>

    /** `berths(of: station, length: length)`: candidate berths in GameCore order. */
    fun berths(station: Long, length: Long): List<InterlockingTraversal>

    /** `path(from: position, toStation: station, length: length, avoiding: taken, forbidden: forbidden, only: berth)`. */
    fun path(
        from: FollowBerthPosition,
        toStation: Long,
        length: Long,
        avoiding: Set<ApproachLockingResource>,
        forbidden: Set<InterlockingTraversal>,
        onlyBerth: InterlockingTraversal,
    ): FollowBerthPath?

    /** `goesOn(candidate, along: way, stop: stop, paths:)`. */
    fun goesOn(candidate: FollowBerthTrain, along: FollowBerthPath, stop: Int): Boolean

    /** `rerouted(candidate, along: way, stop: stop, cycle: cycle)`. */
    fun rerouted(candidate: FollowBerthTrain, along: FollowBerthPath, stop: Int, cycle: Long): FollowBerthTrain

    /** `singleTrackAhead(authorityEnvelopes(of: other), memo:)`. */
    fun singleTrackAhead(train: FollowBerthTrain): Boolean

    /** `reserving(other, following: true, memo:)`. */
    fun reservingFollowing(train: FollowBerthTrain): FollowBerthReserving
}

/** Following a train ahead to another berth at the same station (decision 1911). */
internal object FollowingToAnotherBerthEngine {
    /** Minimum leg length under block sections: 14 km (`GameWorld.approachReach`). */
    const val APPROACH_REACH: Long = ApproachLockingEngine.APPROACH_REACH

    /** Maximum extra distance allowed for an alternative berth: 400 m (`GameWorld.detourAllowance`). */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /**
     * Decision 1911: reroutes [candidate] (setting off for [stop] of [cycle])
     * to another free berth at that station following trains ahead, or returns
     * `null` (`GameWorld.followingToAnotherBerth(_:stop:cycle:memo:)`).
     */
    fun followingToAnotherBerth(
        world: FollowBerthWorld,
        candidate: FollowBerthTrain,
        stop: Int,
        cycle: Long,
        ops: FollowBerthOps,
    ): FollowBerthTrain? {
        if (!world.isTrafficControlEnabled) return null
        val position = candidate.position ?: return null
        if (stop !in candidate.timetable.indices) return null
        val line = world.assignedLine(candidate.id) ?: return null
        if (!line.isSpreadOut) return null
        val own = ops.routeLength(candidate)
        if (world.blockSections && own <= APPROACH_REACH) return null
        val station = candidate.timetable[stop].station
        val bound = trainsBound(world, station, besides = candidate.id, ops = ops)
        if (bound.isEmpty()) return null
        val route = ops.envelopeCover(candidate)
        if (bound.none { it.isOn(route) }) return null
        val still = world.trains.filter { train ->
            !(train.execution is FollowBerthExecution.TravellingToStop && train.movementRate > 0L)
        }.mapTo(HashSet()) { it.id }
        val taken = HashSet(ops.blockedTrackResources(except = candidate.id, among = still))
        for (stopping in bound) {
            taken.addAll(stopping.occupied)
        }
        val limit = own + DETOUR_ALLOWANCE
        val long = (own xor limit) and (DETOUR_ALLOWANCE xor limit) < 0L
        val forbidden = ops.opposingServiceTraversals(candidate)
        val ways = ArrayList<FollowBerthPath>()
        for (berth in ops.berths(station, candidate.length)) {
            val way = ops.path(
                from = position,
                toStation = station,
                length = candidate.length,
                avoiding = taken,
                forbidden = forbidden,
                onlyBerth = berth,
            ) ?: continue
            if (way.distance <= 0L) continue
            if (!long && way.distance > limit) continue
            if (!ops.goesOn(candidate, way, stop)) continue
            ways.add(way)
        }
        for (way in ways.sortedBy { it.distance }) {
            val other = ops.rerouted(candidate, way, stop, cycle)
            if (!ops.singleTrackAhead(other)) {
                val reserved = ops.reservingFollowing(other)
                if (reserved is FollowBerthReserving.Granted) return reserved.train
            }
        }
        return null
    }

    /**
     * Decision 1911: whether a train ahead of [candidate] stops on [route] at
     * [station] (`GameWorld.isKeptByATrainBound(for:_:along:memo:)`).
     */
    fun isKeptByATrainBound(
        world: FollowBerthWorld,
        station: Long,
        candidate: FollowBerthTrain,
        route: FollowBerthCover,
        ops: FollowBerthOps,
    ): Boolean = isOnASpreadOutLine(world, candidate) &&
        trainsBound(world, station, besides = candidate.id, ops = ops).any { it.isOn(route) }

    /** `GameWorld.isOnASpreadOutLine(_:memo:)`. */
    fun isOnASpreadOutLine(world: FollowBerthWorld, candidate: FollowBerthTrain): Boolean =
        world.assignedLine(candidate.id)?.isSpreadOut == true

    /**
     * Where the trains on their way to a call at [station], excluding
     * [besides], will stand there (`GameWorld.trainsBound(for:besides:)`).
     */
    fun trainsBound(
        world: FollowBerthWorld,
        station: Long,
        besides: Long,
        ops: FollowBerthOps,
    ): List<FollowBerthStopping> = world.trains.mapNotNull { other ->
        if (other.id == besides || other.position == null) return@mapNotNull null
        val exec = other.execution as? FollowBerthExecution.TravellingToStop ?: return@mapNotNull null
        if (exec.stop !in other.timetable.indices || other.timetable[exec.stop].station != station) return@mapNotNull null
        ops.stopping(other)
    }
}
