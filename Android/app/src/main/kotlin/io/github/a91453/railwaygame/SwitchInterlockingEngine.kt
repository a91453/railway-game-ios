package io.github.a91453.railwaygame

/*
 * Decision 2136 (Android port of decision 756, SWITCH-THROW): the switch
 * interlocking rules of `Sources/GameCore/Railway/SwitchInterlocking.swift`,
 * rule for rule, over plain values.
 *
 * A switch lies the way the last train went through it. A service leaving a
 * stop whose route holds a switch that lies the other way sets off
 * [SwitchInterlockingEngine.SWITCH_THROW_SECONDS] later: the switches of a
 * route are thrown together, so one or several is the same wait. A switch no
 * train has gone through yet lies the way the first train wants. Nothing
 * waits with switch interlocking or traffic control off.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world: every function takes a snapshot and returns a value. Which
 * train may hold a switch at all is route reservation (decisions 32 and 55),
 * which is not part of that Swift file nor of this one; a train's held nodes
 * come in with [InterlockingTrain.reservedNodes].
 *
 * Node and edge numbers and times are `Long`, as Swift's `Int` and `Int64`
 * are 64 bits.
 */

/** Which way along an edge: from its `from` node to its `to` node, or back. */
internal enum class InterlockingDirection(val rawValue: String) {
    FORWARD("forward"),
    BACKWARD("backward"),
}

/** An edge travelled one way (`TrackTraversal`). */
internal data class InterlockingTraversal(val edge: Long, val direction: InterlockingDirection)

/** An edge's end at a node, and the edges a train arriving along it may leave by (`TrackNodeEnd`). */
internal data class InterlockingNodeEnd(val edge: Long, val exits: List<Long>)

/** A node and the edges that end there (`TrackNode`). */
internal data class InterlockingNode(val id: Long, val ends: List<InterlockingNodeEnd>)

/** An edge between two nodes, [length] world units long (`TrackEdge`). */
internal data class InterlockingEdge(val id: Long, val from: Long, val to: Long, val length: Long) {
    /** The node a train going [direction] along the edge ends at. */
    fun end(direction: InterlockingDirection): Long =
        if (direction == InterlockingDirection.FORWARD) to else from

    /** The way along the edge that leaves [node], or `null` when it does not end there. */
    fun traversalLeaving(node: Long): InterlockingTraversal? = when (node) {
        from -> InterlockingTraversal(id, InterlockingDirection.FORWARD)
        to -> InterlockingTraversal(id, InterlockingDirection.BACKWARD)
        else -> null
    }
}

/** A snapshot of the track network: what the interlocking and block rules read of it. */
internal data class InterlockingNetwork(val nodes: List<InterlockingNode>, val edges: List<InterlockingEdge>) {
    private val nodesByID = nodes.associateBy { it.id }
    private val edgesByID = edges.associateBy { it.id }

    fun node(id: Long): InterlockingNode? = nodesByID[id]

    fun edge(id: Long): InterlockingEdge? = edgesByID[id]
}

/** The way a switch lies: the two edges the last train went through it between, the lower numbered first. */
internal data class SwitchLie(val low: Long, val high: Long) {
    init {
        require(low <= high) { "A switch's lie has its lower numbered edge first." }
    }

    companion object {
        /** The lie of a train going between [a] and [b], in either order. */
        fun between(a: Long, b: Long): SwitchLie = if (a < b) SwitchLie(a, b) else SwitchLie(b, a)
    }
}

/** A switch's lie as a save keeps it: `{"node": n, "edges": [a, b]}`, the edges ascending. */
internal data class SavedSwitchLie(val node: Long, val edges: List<Long>)

/** A switch a train goes through and the way it goes through it. */
internal data class SwitchPassage(val node: Long, val lie: SwitchLie)

/** A run between two stops: when it starts, how long it is and how many seconds it takes (`ServiceRun`). */
internal data class InterlockingRun(val start: Long, val length: Long, val seconds: Long) {
    /** This run set off [by] seconds later (decision 228), at the last second there is when that does not fit. */
    fun delayed(by: Long): InterlockingRun = copy(start = saturatingPlus(start, by))

    private fun saturatingPlus(time: Long, seconds: Long): Long {
        val sum = time + seconds
        val overflowed = (time xor sum) and (seconds xor sum) < 0
        return if (!overflowed) sum else if (seconds < 0) Long.MIN_VALUE else Long.MAX_VALUE
    }
}

/** What the interlocking reads of a train. */
internal data class InterlockingTrain(
    /** Whether its service is on its way to a stop (`TrainExecution.travellingToStop`). */
    val isTravellingToStop: Boolean,
    /** The run it is on, if any. */
    val run: InterlockingRun?,
    /** The edge it stands on and the way it faces, or `null` when it is not placed. */
    val traversal: InterlockingTraversal?,
    /** The edges it has yet to enter, in order. */
    val remainingEdges: List<Long>,
    /** The nodes among the track its route reservation holds. */
    val reservedNodes: Set<Long>,
)

/** The interlocking's part of a world. */
internal data class SwitchInterlockingState(
    /** Whether switches take time to throw (`GameWorld.switchInterlocking`). */
    val isEnabled: Boolean = false,
    /** Whether traffic control is on; without it nothing is interlocked. */
    val isTrafficControlEnabled: Boolean = false,
    /** How each switch a train has gone through lies, by node. */
    val lies: Map<Long, SwitchLie> = emptyMap(),
) {
    /** Whether the rules act at all: only with traffic control on as well. */
    val isActing: Boolean get() = isEnabled && isTrafficControlEnabled
}

/** The rules of decision 756. */
internal object SwitchInterlockingEngine {
    /** How long the switches of a route take to throw, in game seconds. */
    const val SWITCH_THROW_SECONDS = 4L

    /**
     * Turns switch interlocking on or off. Turned off, every switch forgets
     * how it lies; turned on again, each lies the way the next train wants.
     */
    fun settingEnabled(state: SwitchInterlockingState, enabled: Boolean): SwitchInterlockingState {
        if (enabled == state.isEnabled) return state
        return state.copy(isEnabled = enabled, lies = if (enabled) state.lies else emptyMap())
    }

    /**
     * When [train], a service's that has left a stop, may start along its
     * route because the switches of it are being thrown; `null` when it is
     * not waiting for them at [now].
     */
    fun switchesThrownUntil(state: SwitchInterlockingState, train: InterlockingTrain?, now: Long): Long? {
        if (!state.isActing || train == null || !train.isTravellingToStop) return null
        return train.run?.start?.takeIf { it > now }
    }

    /** Whether [node] is a switch: a train arriving along one of its edges could leave by two or more. */
    fun isSwitch(network: InterlockingNetwork, node: Long): Boolean =
        network.node(node)?.ends?.any { it.exits.size > 1 } ?: false

    /**
     * The switches a train on [from] goes through as it enters [entering] in
     * turn, each with the way it goes through it, in order. Stops at an edge
     * that is not on the network or does not join.
     */
    fun switchesPassed(
        network: InterlockingNetwork,
        from: InterlockingTraversal,
        entering: List<Long>,
    ): List<SwitchPassage> {
        var node = network.edge(from.edge)?.end(from.direction) ?: return emptyList()
        var previous = from.edge
        val passed = mutableListOf<SwitchPassage>()
        for (edge in entering) {
            val entered = network.edge(edge) ?: break
            val on = entered.traversalLeaving(node) ?: break
            if (isSwitch(network, node)) passed += SwitchPassage(node, SwitchLie.between(previous, edge))
            node = entered.end(on.direction)
            previous = edge
        }
        return passed
    }

    /** The switches a train went through as it moved from [from] into [entering] now lie the way it went. */
    fun notingSwitches(
        state: SwitchInterlockingState,
        network: InterlockingNetwork,
        from: InterlockingTraversal,
        entering: List<Long>,
    ): SwitchInterlockingState {
        if (!state.isActing || entering.isEmpty()) return state
        return state.copy(lies = state.lies + switchesPassed(network, from, entering).associate { it.node to it.lie })
    }

    /**
     * The run of [train], which has just set off from a stop, started
     * [SWITCH_THROW_SECONDS] later, when a switch it holds on its route lies
     * the other way; `null` when it need not wait. A switch no train has gone
     * through lies the way it wants.
     */
    fun runAfterThrowingSwitches(
        state: SwitchInterlockingState,
        network: InterlockingNetwork,
        train: InterlockingTrain,
    ): InterlockingRun? {
        if (!state.isActing || !train.isTravellingToStop) return null
        val run = train.run ?: return null
        val traversal = train.traversal ?: return null
        if (train.reservedNodes.isEmpty()) return null
        val thrown = switchesPassed(network, traversal, train.remainingEdges).any { (node, lie) ->
            node in train.reservedNodes && state.lies[node].let { it != null && it != lie }
        }
        return if (thrown) run.delayed(by = SWITCH_THROW_SECONDS) else null
    }

    /** The switches' lies as a save keeps them, by node. */
    fun savedSwitchLies(state: SwitchInterlockingState): List<SavedSwitchLie> =
        state.lies.entries.sortedBy { it.key }.map { (node, lie) -> SavedSwitchLie(node, listOf(lie.low, lie.high)) }

    /**
     * The lies of [saved], or `null` when they are not ordered by node, one
     * each, with two ascending edges, every number from 1.
     */
    fun switchLies(saved: List<SavedSwitchLie>): Map<Long, SwitchLie>? {
        if (!saved.zipWithNext().all { (one, next) -> one.node < next.node }) return null
        val lies = LinkedHashMap<Long, SwitchLie>()
        for ((node, edges) in saved) {
            if (node < 1 || edges.size != 2 || edges[0] < 1 || edges[0] >= edges[1]) return null
            lies[node] = SwitchLie(edges[0], edges[1])
        }
        return lies
    }

    /**
     * The interlocking a save holds, or `null` when the save is to be refused
     * (`GameWorld.init(from:)`): lies, even an empty list of them, are kept
     * only with switch interlocking on. [saved] is `null` when the save has
     * none.
     */
    fun loadedState(
        isEnabled: Boolean,
        isTrafficControlEnabled: Boolean,
        saved: List<SavedSwitchLie>?,
    ): SwitchInterlockingState? {
        if (saved == null) return SwitchInterlockingState(isEnabled, isTrafficControlEnabled)
        if (!isEnabled) return null
        val lies = switchLies(saved) ?: return null
        return SwitchInterlockingState(isEnabled, isTrafficControlEnabled, lies)
    }
}
