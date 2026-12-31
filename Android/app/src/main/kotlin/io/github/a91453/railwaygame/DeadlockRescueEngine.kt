package io.github.a91453.railwaygame

/*
 * Decision 2153 (Android port of decisions 58 and 910): the deadlock rescue
 * dispatcher phase and rescue-step list of
 * `Sources/GameCore/Railway/DeadlockRescue/DeadlockRescue.swift` (and the
 * ordered step table in `DeadlockRescueList.swift`), rule for rule, over plain
 * values.
 *
 * Once a minute with traffic control enabled, when at least one service is due
 * to leave, stands at a passing place, or any train may be sent out, the
 * dispatcher computes the deadlocked set and runs the rescue steps in ascending
 * `order` until one moves a train or a `GoesOnOnlyIf` guard ends the phase.
 *
 * GameCore stays the only authority for a running game. Nothing here mutates
 * its input world in place; steps return the updated world and moved train ID.
 * Change iOS first: the tests lock the Swift source.
 */

/** One train's entry in a deadlock (`DeadlockRescue.Stuck` value `(candidate: Train, departs: Bool)`). */
internal data class DeadlockResStuckEntry<out Train>(
    val candidate: Train,
    val departs: Boolean,
)

/** Pure outcome of running one rescue step or the entire deadlock phase. */
internal data class DeadlockResOutcome<out World>(
    val world: World,
    val trainId: Long?,
)

/** One step kind in the deadlock rescue pipeline (`DeadlockRescue.Step`, decision 910). */
internal sealed interface DeadlockResStep<World, Train, Memo> {
    /** Moves one train of the deadlock and returns its ID, or `null` to try the next step. */
    data class Rescue<World, Train, Memo>(
        val run: (world: World, stuck: Map<Long, DeadlockResStuckEntry<Train>>, memo: Memo) -> DeadlockResOutcome<World>,
    ) : DeadlockResStep<World, Train, Memo>

    /** Returns whether later steps are tried at all given the deadlock and [serviceDue]. */
    data class GoesOnOnlyIf<World, Train, Memo>(
        val check: (world: World, stuck: Map<Long, DeadlockResStuckEntry<Train>>, serviceDue: Boolean) -> Boolean,
    ) : DeadlockResStep<World, Train, Memo>
}

/** One row of the deadlock rescue list (`DeadlockRescue`, decision 910). */
internal data class DeadlockResRescue<World, Train, Memo>(
    val order: Int,
    val decision: Int,
    val name: String,
    val step: DeadlockResStep<World, Train, Memo>,
) {
    companion object {
        fun <World, Train, Memo> rescue(
            order: Int,
            decision: Int,
            name: String,
            run: (world: World, stuck: Map<Long, DeadlockResStuckEntry<Train>>, memo: Memo) -> DeadlockResOutcome<World>,
        ): DeadlockResRescue<World, Train, Memo> =
            DeadlockResRescue(order, decision, name, DeadlockResStep.Rescue(run))

        fun <World, Train, Memo> goesOnOnlyIf(
            order: Int,
            decision: Int,
            name: String,
            check: (world: World, stuck: Map<Long, DeadlockResStuckEntry<Train>>, serviceDue: Boolean) -> Boolean,
        ): DeadlockResRescue<World, Train, Memo> =
            DeadlockResRescue(order, decision, name, DeadlockResStep.GoesOnOnlyIf(check))
    }
}

/** Static metadata for a row of `DeadlockRescueList.swift`. */
internal data class DeadlockResDescriptor(
    val order: Int,
    val decision: Int,
    val name: String,
    val isGuard: Boolean = false,
)

/** A train snapshot as read by `resolveDeadlock(memo:)`. */
internal data class DeadlockResTrain(
    val id: Long,
    val position: EmptyRunPlatPosition? = null,
    val movementEdges: List<Long> = emptyList(),
    val movementCursor: Int = 0,
    val movementEnd: Long? = null,
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val execution: EmptyRunPlatExecution? = null,
    val closingTime: GameTime? = null,
) {
    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)
}

/** World snapshot read by [DeadlockRescueEngine.resolveDeadlock]. */
internal data class DeadlockResWorld(
    val network: EmptyRunPlatNetwork,
    val trains: List<DeadlockResTrain>,
    val now: GameTime,
    val isTrafficControlEnabled: Boolean,
) {
    private val trainsById: Map<Long, DeadlockResTrain> by lazy {
        val map = HashMap<Long, DeadlockResTrain>(trains.size)
        for (train in trains) map.putIfAbsent(train.id, train)
        map
    }

    fun trainById(id: Long): DeadlockResTrain? = trainsById[id]
}

/** World-derived deadlock detection and send-out callbacks for [DeadlockRescueEngine.resolveDeadlock]. */
internal interface DeadlockResContext<World, Train, Memo> {
    fun anyTrainMayBeSentOut(world: World, memo: Memo): Boolean

    fun deadlock(world: World, memo: Memo): Map<Long, DeadlockResStuckEntry<Train>>
}

/** The deadlock rescue dispatcher rules of decisions 58 and 910 (`DeadlockRescue.swift`). */
internal object DeadlockRescueEngine {
    /** Seconds doors take to close (`ServiceDwell.doorClosing`: 8.3 s rounded up to 9 s). */
    const val DOOR_CLOSING_SECONDS: Long = 9L

    /**
     * Canonical deadlock rescue steps of `DeadlockRescueList.swift`, sorted by
     * ascending [DeadlockResDescriptor.order].
     */
    val CANONICAL_RESCUES: List<DeadlockResDescriptor> = listOf(
        DeadlockResDescriptor(order = 100, decision = 740, name = "serviceTakingAnyListedPlatform"),
        DeadlockResDescriptor(order = 200, decision = 58, name = "serviceSettingOffForAPassingPlace"),
        DeadlockResDescriptor(order = 300, decision = 58, name = "onlyWithAServiceDueOrASpare", isGuard = true),
        DeadlockResDescriptor(order = 400, decision = 58, name = "spareSteppingAside"),
        DeadlockResDescriptor(order = 500, decision = 255, name = "serviceTurningBackShort"),
        DeadlockResDescriptor(order = 600, decision = 571, name = "serviceTakingAFreeBerthAgainstTheWay"),
        DeadlockResDescriptor(order = 650, decision = 1363, name = "followingServiceChangingBerth"),
        DeadlockResDescriptor(order = 700, decision = 556, name = "standingAsideServiceTakingAFreeBerth"),
        DeadlockResDescriptor(order = 800, decision = 577, name = "departureIgnoringFollowerClaims"),
        DeadlockResDescriptor(order = 900, decision = 556, name = "runTrainPutOnItsRun"),
        DeadlockResDescriptor(order = 1000, decision = 556, name = "runTrainEmptyToDepot"),
        DeadlockResDescriptor(order = 1050, decision = 1674, name = "runTrainEmptyToALoop"),
        DeadlockResDescriptor(order = 1100, decision = 556, name = "serviceStandingAsideAnyWay"),
        DeadlockResDescriptor(order = 1200, decision = 808, name = "trainClearingADepotRun"),
        DeadlockResDescriptor(order = 1300, decision = 816, name = "runTrainLeavingAFullEnd"),
    ).sortedBy { it.order }

    /** Sorts [rescues] by ascending `order`, matching `GameWorld.deadlockRescues`. */
    fun <World, Train, Memo> orderedRescues(
        rescues: List<DeadlockResRescue<World, Train, Memo>>,
    ): List<DeadlockResRescue<World, Train, Memo>> = rescues.sortedBy { it.order }

    /**
     * Checks `DeadlockRescueListTests` invariants: unique orders, unique names,
     * and every decision positive.
     */
    fun <World, Train, Memo> isValidRescueList(rescues: List<DeadlockResRescue<World, Train, Memo>>): Boolean =
        rescues.map { it.order }.toSet().size == rescues.size &&
            rescues.map { it.name }.toSet().size == rescues.size &&
            rescues.all { it.decision > 0 }

    /**
     * When [train], waiting at a stop with doors closing, is due to leave
     * (`GameWorld.departureDue(of:)`).
     */
    fun departureDue(train: DeadlockResTrain): GameTime? {
        if (train.execution !is EmptyRunPlatExecution.WaitingAtStop) return null
        val closing = train.closingTime ?: return null
        return GameTime(EmptyRunPlatNetwork.saturatingAdd(closing.seconds, DOOR_CLOSING_SECONDS))
    }

    /**
     * Whether [train] has stopped at a passing place on its way to a stop
     * (`GameWorld.isAtPassingPlace(_:)`).
     */
    fun isAtPassingPlace(network: EmptyRunPlatNetwork, train: DeadlockResTrain): Boolean {
        val exec = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: return false
        if (network.standingPoint(train.position, train.remainingEdges, train.movementEnd) == null) return false
        return !network.isStopped(train.position, train.remainingEdges, train.movementEnd, train.timetable[exec.stop].station)
    }

    /** Step 300 guard (`onlyWithAServiceDueOrASpare`, decision 58). */
    fun <Train> onlyWithAServiceDueOrASpare(
        world: DeadlockResWorld,
        stuck: Map<Long, DeadlockResStuckEntry<Train>>,
        serviceDue: Boolean,
    ): Boolean = serviceDue || stuck.keys.any { world.trainById(it)?.execution == null }

    /**
     * Dispatcher deadlock-resolution phase (`GameWorld.resolveDeadlock(memo:)`):
     * tries [rescues] in ascending `order`, stopping at the first step that
     * moves a train or the first `GoesOnOnlyIf` guard that returns `false`.
     */
    fun <Train, Memo> resolveDeadlock(
        world: DeadlockResWorld,
        memo: Memo,
        context: DeadlockResContext<DeadlockResWorld, Train, Memo>,
        rescues: List<DeadlockResRescue<DeadlockResWorld, Train, Memo>>,
    ): DeadlockResOutcome<DeadlockResWorld> {
        if (!world.isTrafficControlEnabled) return DeadlockResOutcome(world, null)
        val serviceDue = world.trains.any { train ->
            if (train.execution is EmptyRunPlatExecution.WaitingAtStop) {
                val due = departureDue(train)
                if (due != null && due <= world.now) return@any true
            }
            isAtPassingPlace(world.network, train)
        }
        if (!serviceDue && !context.anyTrainMayBeSentOut(world, memo)) return DeadlockResOutcome(world, null)
        val stuck = context.deadlock(world, memo)
        var current = world
        for (rescue in orderedRescues(rescues)) {
            when (val step = rescue.step) {
                is DeadlockResStep.Rescue -> {
                    val outcome = step.run(current, stuck, memo)
                    if (outcome.trainId != null) return outcome
                    current = outcome.world
                }
                is DeadlockResStep.GoesOnOnlyIf -> {
                    if (!step.check(current, stuck, serviceDue)) return DeadlockResOutcome(current, null)
                }
            }
        }
        return DeadlockResOutcome(current, null)
    }
}
