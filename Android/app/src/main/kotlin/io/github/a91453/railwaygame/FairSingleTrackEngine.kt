package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decisions 718, 738 and 784): taking turns on
 * single track and contested platforms, a 1:1 port of
 * `Sources/GameCore/Railway/FairSingleTrack.swift` over plain values.
 *
 * A departure that could take its route does not, while another service due to
 * leave a stop has waited longer (earlier doors-closing due time, lower train
 * ID on ties), contests either track in the opposite direction or (under
 * realistic operation) the same destination platform of the same station, and
 * either could go now or has waited at least [FairSingleTrackEngine.TURN_OWED_TO_HELD_AFTER]
 * seconds while held exclusively by trains on their way.
 *
 * GameCore stays the sole authority for a running game. Nothing here mutates
 * world state. Whole numbers only; where Swift traps on 64-bit overflow this
 * throws [ArithmeticException]. Change iOS first: tests lock the Swift source.
 */

/** Execution phase of a train as read by single-track turn rules (`TrainExecution`). */
internal sealed interface FairSingleExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : FairSingleExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : FairSingleExecution
}

/** One entry of a train's timetable (`ScheduledStop`, station field). */
internal data class FairSingleStop(val station: Long)

/** A train snapshot as read by single-track turn rules (`Train`). */
internal data class FairSingleTrain(
    val id: Long,
    /** Whether `train.position != nil`. */
    val isPlaced: Boolean,
    val execution: FairSingleExecution? = null,
    /** `train.times?.closing`: when doors started closing at the stop. */
    val closingTime: GameTime? = null,
    val timetable: List<FairSingleStop> = emptyList(),
    /** Whether `!train.reservation.isEmpty`. */
    val hasReservation: Boolean = false,
)

/** Result of `GameWorld.routeStretches(of:)`. */
internal data class FairSingleRouteStretches(
    val stretches: List<BlockSectionsStretch>,
    val moves: Boolean,
)

/** Result of `GameWorld.takingDeparture(_:memo:)` (`GameWorld.Reserving`). */
internal sealed interface FairSingleReserving {
    data class Granted(val train: FairSingleTrain) : FairSingleReserving

    data class Held(val by: Long) : FairSingleReserving
}

/** Result of `GameWorld.trainGoingFirstToPlatform(before:)`. */
internal data class FairSinglePlatformTurn(val train: Long, val station: Long)

/** Result of `GameWorld.turnOwedFor(_:memo:)`. */
internal data class FairSingleTurnOwed(val train: Long, val platform: Long?)

/** Result of `GameWorld.boundPlatform(of:along:)`. */
internal data class FairSingleBoundPlatform(val station: Long, val edge: Long)

/** World snapshot read by single-track fairness rules (`GameWorld`). */
internal data class FairSingleWorld(
    val isTrafficControlEnabled: Boolean,
    val realisticOperation: Boolean,
    val now: GameTime,
    val trains: List<FairSingleTrain>,
    /** Platform edge IDs of each station (`network.platforms(of:).map(\.edge)`). */
    val stationPlatforms: Map<Long, Set<Long>> = emptyMap(),
) {
    fun train(id: Long): FairSingleTrain? = trains.firstOrNull { it.id == id }
}

/** Route and reservation queries evaluated by GameCore outside `FairSingleTrack.swift`. */
internal interface FairSingleOps {
    /** `departureRequest(of:memo:)`. */
    fun departureRequest(train: FairSingleTrain): FairSingleTrain?

    /** `takingDeparture(_:memo:)`. */
    fun takingDeparture(request: FairSingleTrain): FairSingleReserving

    /** `routeStretches(of:)`. */
    fun routeStretches(train: FairSingleTrain): FairSingleRouteStretches

    /** `authority(of:memo:)?.left`. */
    fun authorityLeft(train: FairSingleTrain): Long?

    /** `holder(of: envelopeCover(of: request), except: except, holders: trackHolders()) != nil`. */
    fun hasHolder(request: FairSingleTrain, except: Long): Boolean

    /** `blockedTrack(except: except, among: among, holders: trackHolders()).blocks(envelopeCover(of: request), in: network)`. */
    fun isBlockedByAny(request: FairSingleTrain, except: Long, among: Set<Long>): Boolean
}

/** Single-track and platform turn-taking rules (decisions 718, 738 and 784). */
internal object FairSingleTrackEngine {
    /**
     * Decision 784: how long a held service must have waited past its doors
     * closing before one that could go gives its turn to it: 60 seconds
     * (`GameWorld.turnOwedToHeldAfter`).
     */
    const val TURN_OWED_TO_HELD_AFTER: Long = 60L

    /** Door closing time in whole seconds (`ServiceDwell.doorClosing`, 9 s). */
    const val DOOR_CLOSING: Long = 9L

    /** `GameWorld.saturating(_:plus:)`. */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime {
        val sum = time.seconds + seconds
        val overflow = (time.seconds xor sum) and (seconds xor sum) < 0L
        return GameTime(if (overflow) (if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE) else sum)
    }

    /** `GameWorld.departureDue(of:)`: when a waiting train's doors have closed. */
    fun departureDue(train: FairSingleTrain): GameTime? {
        if (train.execution !is FairSingleExecution.WaitingAtStop) return null
        val closing = train.closingTime ?: return null
        return saturatingPlus(closing, DOOR_CLOSING)
    }

    /**
     * Decision 718: the train that goes before train [id], whose service is due
     * to leave a stop and could take its route, but gives its turn to one that
     * has waited longer (`GameWorld.trainGoingFirst(before:)`).
     */
    fun trainGoingFirst(world: FairSingleWorld, id: Long, ops: FairSingleOps): Long? {
        if (!world.isTrafficControlEnabled) return null
        val train = world.train(id) ?: return null
        if (!train.isPlaced) return null
        val departing = ops.departureRequest(train) ?: return null
        val granted = (ops.takingDeparture(departing) as? FairSingleReserving.Granted)?.train ?: return null
        return turnOwed(world, granted, ops)
    }

    /**
     * PLATFORM-BOOK PB-1 (decision 738): the train that goes before train [id]
     * because it has waited longer for the platform [id]'s route ends at, with
     * that platform's station (`GameWorld.trainGoingFirstToPlatform(before:)`).
     */
    fun trainGoingFirstToPlatform(world: FairSingleWorld, id: Long, ops: FairSingleOps): FairSinglePlatformTurn? {
        if (!world.isTrafficControlEnabled) return null
        val train = world.train(id) ?: return null
        if (!train.isPlaced) return null
        val departing = ops.departureRequest(train) ?: return null
        val granted = (ops.takingDeparture(departing) as? FairSingleReserving.Granted)?.train ?: return null
        val owed = turnOwedFor(world, granted, ops) ?: return null
        val station = owed.platform ?: return null
        return FairSinglePlatformTurn(owed.train, station)
    }

    /** Decision 718: the train [granted] gives its turn to (`GameWorld.turnOwed(by:memo:)`). */
    fun turnOwed(world: FairSingleWorld, granted: FairSingleTrain, ops: FairSingleOps): Long? =
        turnOwedFor(world, granted, ops)?.train

    /**
     * [turnOwed] with why: `platform` is the station whose platform both routes
     * end at when contesting a platform (decision 738), or `null` when
     * contesting track in the opposite direction (decision 718)
     * (`GameWorld.turnOwedFor(_:memo:)`).
     */
    fun turnOwedFor(world: FairSingleWorld, granted: FairSingleTrain, ops: FairSingleOps): FairSingleTurnOwed? {
        if (!world.isTrafficControlEnabled) return null
        val waiting = world.train(granted.id) ?: return null
        if (waiting.execution !is FairSingleExecution.WaitingAtStop) return null
        val due = departureDue(waiting) ?: return null
        val route = ops.routeStretches(granted)
        if (!route.moves) return null
        var against: Set<InterlockingTraversal>? = null
        var stuck: Set<Long>? = null
        var firstDue: GameTime? = null
        var firstId = 0L
        var firstPlatform: Long? = null
        val platform = if (world.realisticOperation) boundPlatform(world, granted, route.stretches) else null
        for (other in world.trains) {
            if (other.id == granted.id || !other.isPlaced) continue
            if (other.execution !is FairSingleExecution.WaitingAtStop) continue
            val otherDue = departureDue(other) ?: continue
            if (otherDue > world.now) continue
            if (!(otherDue < due || (otherDue == due && other.id < granted.id))) continue
            // Only the longest waiting of them is named.
            val bestDue = firstDue
            if (bestDue != null && (bestDue < otherDue || (bestDue == otherDue && firstId < other.id))) continue
            val request = ops.departureRequest(other) ?: continue
            val wanted = ops.routeStretches(request)
            if (!wanted.moves) continue
            if (against == null) {
                against = route.stretches.mapTo(HashSet()) { reversedTraversal(it.traversal) }
            }
            val contested: Long? = if (wanted.stretches.any { it.traversal in against }) {
                null
            } else if (platform != null) {
                val theirs = boundPlatform(world, request, wanted.stretches)
                if (theirs != null && theirs.station == platform.station && theirs.edge == platform.edge) {
                    platform.station
                } else {
                    continue
                }
            } else {
                continue
            }
            if (ops.takingDeparture(request) is FairSingleReserving.Held) {
                // Decision 784: only once it has waited a minute.
                if (Math.subtractExact(world.now.seconds, otherDue.seconds) < TURN_OWED_TO_HELD_AFTER) continue
                // Held by trains on their way only.
                if (!ops.hasHolder(request, other.id)) continue
                if (stuck == null) {
                    stuck = world.trains.filter { !isOnItsWay(it, ops) }.mapTo(HashSet()) { it.id }
                }
                if (ops.isBlockedByAny(request, other.id, stuck)) continue
            }
            firstDue = otherDue
            firstId = other.id
            firstPlatform = contested
        }
        return if (firstDue != null) FairSingleTurnOwed(firstId, firstPlatform) else null
    }

    /**
     * Decision 738: the station and platform edge where [train]'s route ends,
     * when bound for a stop and the last stretch is a platform of that stop's
     * station (`GameWorld.boundPlatform(of:along:)`).
     */
    fun boundPlatform(
        world: FairSingleWorld,
        train: FairSingleTrain,
        stretches: List<BlockSectionsStretch>,
    ): FairSingleBoundPlatform? {
        val exec = train.execution as? FairSingleExecution.TravellingToStop ?: return null
        if (exec.stop !in train.timetable.indices) return null
        val last = stretches.lastOrNull() ?: return null
        val station = train.timetable[exec.stop].station
        val platforms = world.stationPlatforms[station] ?: return null
        if (last.traversal.edge !in platforms) return null
        return FairSingleBoundPlatform(station, last.traversal.edge)
    }

    /**
     * Whether [train] is on its way along a route and can move on now
     * (`GameWorld.isOnItsWay(_:memo:)`).
     */
    fun isOnItsWay(train: FairSingleTrain, ops: FairSingleOps): Boolean {
        if (train.execution !is FairSingleExecution.TravellingToStop || !train.hasReservation) return false
        val authorityLeft = ops.authorityLeft(train)
        if (authorityLeft != null) return authorityLeft > 0L
        return ops.routeStretches(train).moves
    }

    private fun reversedTraversal(traversal: InterlockingTraversal): InterlockingTraversal =
        InterlockingTraversal(
            traversal.edge,
            if (traversal.direction == InterlockingDirection.FORWARD) {
                InterlockingDirection.BACKWARD
            } else {
                InterlockingDirection.FORWARD
            },
        )
}
