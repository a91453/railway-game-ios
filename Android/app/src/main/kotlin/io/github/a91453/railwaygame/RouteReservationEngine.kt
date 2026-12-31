package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decisions 32, 55, 56, 59, 64, 294, 718, 740,
 * 805, 1125 and 1199): route reservation query rules, waiting-route analysis,
 * contested track resources, and approach-hold checks, a 1:1 port of
 * `Sources/GameCore/Railway/RouteReservation.swift`.
 *
 * Reuses `InterlockingTraversal` (decision 2136), `ApproachLockingResource`,
 * `ApproachLockingNetwork`, `ApproachLockingCover` (decision 2139), and
 * `TrainPosition`.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/**
 * A stretch of one edge that a train covers along [traversal], from [from] to
 * [to], measured in the traversal's direction (`TrackStretch`).
 */
internal data class TrackStretch(
    val traversal: InterlockingTraversal,
    val from: Long,
    val to: Long,
)

/**
 * A train waiting for its route under traffic control (`RouteWait`, Stage V4e,
 * decision 64).
 */
internal data class RouteWait(
    val train: Long,
    /** The train holding its route (`trainHoldingRoute(of:)`). */
    val holder: Long,
    /** Contested resources where the two meet, in resource order (`contestedResources(of:)`). */
    val contested: List<ApproachLockingResource>,
    /** Whether this train is in a deadlock (`deadlockedTrains()`). */
    val isDeadlocked: Boolean,
)

/** A following train's unheld route claim (`GameWorld.claim(of:)`). */
internal data class RouteResClaim(
    val route: Set<ApproachLockingResource>,
    val waiting: Set<ApproachLockingResource>,
)

/** A following train's current movement authority (`GameWorld.authority(of:memo:)`). */
internal data class RouteResAuthority<out Envelopes>(
    val held: Long,
    val envelopes: Envelopes,
)

/** Result of trying a departure under traffic control (`GameWorld.Reserving`). */
internal sealed interface RouteResTaken<out Train> {
    data class Granted<out Train>(val train: Train) : RouteResTaken<Train>
    data class Held(val by: Long) : RouteResTaken<Nothing>
}

/** Result of `GameWorld.awaitedRoute(of:memo:)`. */
internal data class RouteResAwaited(
    val holder: Long,
    val needs: Set<ApproachLockingResource>?,
)

/** What [RouteReservationEngine] reads of a train (`Train`). */
internal data class RouteResTrain(
    val id: Long,
    val position: TrainPosition? = null,
    val reservation: List<ApproachLockingResource> = emptyList(),
)

/** World snapshot read by [RouteReservationEngine] (`GameWorld`). */
internal data class RouteResWorld(
    val network: ApproachLockingNetwork,
    val trains: List<RouteResTrain>,
    val isTrafficControlEnabled: Boolean = false,
    val blockSections: Boolean = false,
) {
    fun train(id: Long): RouteResTrain? = trains.firstOrNull { it.id == id }
}

/** External traffic-control queries evaluated by GameCore for [RouteReservationEngine]. */
internal interface RouteResOps<Plan, Envelopes, Holders> {
    /** `GameWorld.held(_:)`. */
    fun held(train: RouteResTrain): Set<ApproachLockingResource>

    /** `GameWorld.claim(of:)`. */
    fun claim(train: RouteResTrain): RouteResClaim?

    /** `GameWorld.spacingDeadlock()` (decision 805, traffic control off). */
    fun spacingDeadlock(): Map<Long, Long>

    /** `GameWorld.deadlock(memo:)` (keys are deadlocked train IDs). */
    fun deadlock(): Map<Long, Long>

    /** `GameWorld.trafficPlan(memo:)`. */
    fun trafficPlan(): Plan

    /** `GameWorld.currentTrafficWait(_:plan:memo:)?.other`. */
    fun currentTrafficWaitOther(train: RouteResTrain, plan: Plan): Long?

    /** `GameWorld.authority(of:memo:)`. */
    fun authority(train: RouteResTrain): RouteResAuthority<Envelopes>?

    /** `GameWorld.approachLimit(of:holding:_:memo:)`. */
    fun approachLimit(train: RouteResTrain, holding: Long, envelopes: Envelopes): Long?

    /** `GameWorld.followingCover(of:_:memo:)`. */
    fun followingCover(train: RouteResTrain, envelopes: Envelopes): ApproachLockingCover

    /** `GameWorld.trackHolders(memo:)`. */
    fun trackHolders(): Holders

    /** `GameWorld.holder(of:except:holders:)`. */
    fun holder(cover: ApproachLockingCover, exceptTrainId: Long, holders: Holders): Long?

    /** `GameWorld.departureRequest(of:plan:memo:)`. */
    fun departureRequest(train: RouteResTrain, plan: Plan): RouteResTrain?

    /** `GameWorld.takingDeparture(_:memo:)`. */
    fun takingDeparture(departing: RouteResTrain): RouteResTaken<RouteResTrain>

    /** `GameWorld.turnOwed(by:memo:)`. */
    fun turnOwed(granted: RouteResTrain): Long?

    /** `GameWorld.isFollowing(_:memo:)`. */
    fun isFollowing(granted: RouteResTrain): Boolean

    /** `GameWorld.envelopeCover(of:memo:)`. */
    fun envelopeCover(departing: RouteResTrain): ApproachLockingCover

    /** `GameWorld.listedDepartures(of:memo:) != nil` (decision 740). */
    fun hasListedDepartures(departing: RouteResTrain): Boolean
}

/** Route-reservation query rules (`RouteReservation.swift`). */
internal object RouteReservationEngine {
    /**
     * Whether [resource] is in [blocking] or is a span fouling a span in
     * [blocking] (`RailwayNetwork.fouls([resource], blocking)`).
     */
    fun fouls(
        network: ApproachLockingNetwork,
        resource: ApproachLockingResource,
        blocking: Set<ApproachLockingResource>,
    ): Boolean {
        if (resource in blocking) return true
        if (resource !is ApproachLockingResource.Span) return false
        val partners = network.foulingSpans[resource] ?: return false
        return partners.any { it in blocking }
    }

    /** Reserved resources of train [trainId], in resource order (`GameWorld.reservedResources(of:)`). */
    fun reservedResources(world: RouteResWorld, trainId: Long): List<ApproachLockingResource> =
        world.train(trainId)?.reservation.orEmpty()

    /** Held resources of train [trainId], in resource order (`GameWorld.heldResources(of:)`). */
    fun <Plan, Envelopes, Holders> heldResources(
        world: RouteResWorld,
        trainId: Long,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): List<ApproachLockingResource> {
        val train = world.train(trainId) ?: return emptyList()
        return ops.held(train).sorted()
    }

    /** Train holding the route train [trainId] waits for, or `null` (`GameWorld.trainHoldingRoute(of:)`). */
    fun <Plan, Envelopes, Holders> trainHoldingRoute(
        world: RouteResWorld,
        trainId: Long,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): Long? = awaitedRoute(world, trainId, ops)?.holder

    /** Track resources where train [trainId] and its holder meet, in resource order (`GameWorld.contestedResources(of:)`). */
    fun <Plan, Envelopes, Holders> contestedResources(
        world: RouteResWorld,
        trainId: Long,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): List<ApproachLockingResource> =
        awaitedRoute(world, trainId, ops)?.let { contested(world, it, trainId, ops) }.orEmpty()

    /** Every train waiting for its route, in ascending ID order (`GameWorld.routeWaits()`). */
    fun <Plan, Envelopes, Holders> routeWaits(
        world: RouteResWorld,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): List<RouteWait> {
        if (!world.isTrafficControlEnabled) {
            return ops.spacingDeadlock().entries
                .sortedBy { it.key }
                .map { (trainId, holderId) ->
                    RouteWait(train = trainId, holder = holderId, contested = emptyList(), isDeadlocked = true)
                }
        }
        val deadlocked = ops.deadlock().keys
        return world.trains.sortedBy { it.id }.mapNotNull { train ->
            val wait = awaitedRoute(world, train.id, ops) ?: return@mapNotNull null
            RouteWait(
                train = train.id,
                holder = wait.holder,
                contested = contested(world, wait, train.id, ops),
                isDeadlocked = train.id in deadlocked,
            )
        }
    }

    /** Contested resources for [wait] of train [trainId] (`GameWorld.contested(_:for:)`). */
    fun <Plan, Envelopes, Holders> contested(
        world: RouteResWorld,
        wait: RouteResAwaited,
        trainId: Long,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): List<ApproachLockingResource> {
        val needs = wait.needs ?: return emptyList()
        val holder = world.train(wait.holder) ?: return emptyList()
        val blocking = HashSet(ops.held(holder))
        val claim = ops.claim(holder)
        if (claim != null) {
            val ownHeld = world.train(trainId)?.let { ops.held(it) }.orEmpty()
            if (ownHeld.none { it in claim.route }) {
                blocking.addAll(claim.waiting)
            }
        }
        return needs.filter { fouls(world.network, it, blocking) }.sorted()
    }

    /**
     * Whether [train], with block sections, already holds its route as far as
     * its approach limit lets it hold (`GameWorld.holdsItsApproach(_:memo:)`,
     * decision 1125).
     */
    fun <Plan, Envelopes, Holders> holdsItsApproach(
        world: RouteResWorld,
        train: RouteResTrain,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): Boolean {
        if (!world.blockSections) return false
        val auth = ops.authority(train) ?: return false
        val limit = ops.approachLimit(train, auth.held, auth.envelopes) ?: return false
        return auth.held >= limit
    }

    /**
     * Train holding the route train [trainId] waits for and the track that
     * route needs (`null` needs for a scheduled, turn-owed, or list-only wait;
     * `GameWorld.awaitedRoute(of:memo:)`).
     */
    fun <Plan, Envelopes, Holders> awaitedRoute(
        world: RouteResWorld,
        trainId: Long,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): RouteResAwaited? {
        if (!world.isTrafficControlEnabled) return null
        val train = world.train(trainId) ?: return null
        if (train.position == null) return null
        val plan = ops.trafficPlan()
        ops.currentTrafficWaitOther(train, plan)?.let { return RouteResAwaited(holder = it, needs = null) }
        ops.authority(train)?.let { auth ->
            if (world.blockSections) {
                val limit = ops.approachLimit(train, auth.held, auth.envelopes)
                if (limit != null && auth.held >= limit) return null
            }
            val route = ops.followingCover(train, auth.envelopes)
            val holderId = ops.holder(route, trainId, ops.trackHolders()) ?: return null
            return RouteResAwaited(holder = holderId, needs = route.resources)
        }
        val departing = ops.departureRequest(train, plan) ?: return null
        val taken = ops.takingDeparture(departing)
        if (taken is RouteResTaken.Granted) {
            ops.turnOwed(taken.train)?.let { return RouteResAwaited(holder = it, needs = null) }
            if (!ops.isFollowing(taken.train) || holdsItsApproach(world, taken.train, ops)) return null
        }
        val route = ops.envelopeCover(departing)
        ops.holder(route, trainId, ops.trackHolders())?.let {
            return RouteResAwaited(holder = it, needs = route.resources)
        }
        if (ops.hasListedDepartures(departing) && taken is RouteResTaken.Held) {
            return RouteResAwaited(holder = taken.by, needs = null)
        }
        return null
    }

    /**
     * Route cover of [train]'s awaited route without materializing span sets
     * (`GameWorld.awaitedRouteCover(of:plan:memo:)`, decision 1199).
     */
    fun <Plan, Envelopes, Holders> awaitedRouteCover(
        world: RouteResWorld,
        train: RouteResTrain,
        plan: Plan,
        ops: RouteResOps<Plan, Envelopes, Holders>,
    ): ApproachLockingCover? {
        if (!world.isTrafficControlEnabled || train.position == null) return null
        if (ops.currentTrafficWaitOther(train, plan) != null) return null
        ops.authority(train)?.let { auth ->
            if (world.blockSections) {
                val limit = ops.approachLimit(train, auth.held, auth.envelopes)
                if (limit != null && auth.held >= limit) return null
            }
            val route = ops.followingCover(train, auth.envelopes)
            return if (ops.holder(route, train.id, ops.trackHolders()) != null) route else null
        }
        val departing = ops.departureRequest(train, plan) ?: return null
        val taken = ops.takingDeparture(departing)
        if (taken is RouteResTaken.Granted) {
            if (ops.turnOwed(taken.train) != null) return null
            if (!ops.isFollowing(taken.train) || holdsItsApproach(world, taken.train, ops)) return null
        }
        val route = ops.envelopeCover(departing)
        return if (ops.holder(route, train.id, ops.trackHolders()) != null) route else null
    }
}
