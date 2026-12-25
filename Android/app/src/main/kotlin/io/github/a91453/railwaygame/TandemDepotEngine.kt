package io.github.a91453.railwaygame

/*
 * Decision 2191 (Android 1:1 port of ARCHITECTURE decision 1725,
 * TANDEM-DEPOT-STABLING): `Sources/GameCore/Railway/TandemDepot.swift`, rule for
 * rule, over plain values.
 *
 * A siding long enough holds several trains one behind another. Slot 0 is at
 * the far end the way a train runs in; an empty siding is taken first, then the
 * slot behind trains of the same line's runs; and a train with another between
 * it and the points is boxed in: last in, first out. Nothing is saved.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * world; whole numbers only. Where Swift traps on overflow this throws
 * [ArithmeticException]. Change iOS first: the tests lock the Swift source.
 */

/** Tandem stabling: several trains in a row on one siding of a depot (`TandemDepot.swift`). */
internal object TandemDepotEngine {
    /**
     * How far apart two trains on one siding stand, from the centre of the last
     * car of one to the centre of the first car of the other: 32 m (`tandemGap`).
     */
    const val TANDEM_GAP: Long = 2_048L

    /** A place a train stands at on a siding of a depot (`DepotStablingSlot`). */
    data class StablingSlot(
        val edge: Long,
        /** The way along the edge a train runs in to stand there. */
        val direction: InterlockingDirection,
        /** 0 at the far end the way a train runs in, rising towards where it runs in from. */
        val number: Int,
        /** From where to where along the edge, measured from its `from` node, the train stands. */
        val start: Long,
        val end: Long,
    ) {
        /** How far along its way in a train's head stands there, the edge [length] long (`headOffset(onEdgeOfLength:)`). */
        fun headOffset(length: Long): Long = if (direction == InterlockingDirection.FORWARD) end else length - start
    }

    /** A train standing without a service on a siding, and the part of the edge it lies along. */
    data class Standing(val train: Long, val range: LongRange)

    /** What stands on a siding of a depot and what is bound for it (`SidingUse`). */
    data class SidingUse(
        val standing: List<Standing> = emptyList(),
        /** Whether a train with a service is on it or runs to end its timetable on it. */
        val busy: Boolean = false,
    )

    /** The use of each siding, by its edge, and how many trains on their way in have no siding yet (`depotUse(_:besides:)`). */
    data class DepotUse(val sidings: Map<Long, SidingUse>, val unrouted: Int)

    /** The berths a train may run to now (`tandemBerths(_:for:)`). */
    data class Berths(
        /** Slot 0, either way in, of each siding no train is on or bound for. */
        val empty: List<EmptyRunPlatBerth>,
        /** The slot next to the trains standing on a siding, each way in. */
        val behind: List<EmptyRunPlatBerth>,
        /** How many more sidings have such a berth than trains bound for the depot have no siding yet. */
        val left: Int,
    )

    // region Slots

    /** How many trains [length] long stand one behind another on a platform [platform] long (`stablingSlots(platform:length:)`). */
    fun stablingSlots(platform: Long, length: Long): Int {
        if (length < 0L || platform < length) return 0
        return Math.toIntExact(Math.addExact((platform - length) / Math.addExact(length, TANDEM_GAP), 1L))
    }

    /** The slots of depot [station] for a train [length] long, slot 0 first each way in (`depotStablingSlots(_:length:)`). */
    fun depotStablingSlots(world: DepotEngine.World, station: Long, length: Long): List<StablingSlot> {
        if (!world.isDepot(station) || length < 0L) return emptyList()
        val slots = ArrayList<StablingSlot>()
        for (platform in world.network.platformsOf(station)) {
            val count = stablingSlots(platform.length, length)
            val step = Math.addExact(length, TANDEM_GAP)
            for (number in 0 until count) {
                val end = platform.end - number * step
                slots += StablingSlot(platform.edge, InterlockingDirection.FORWARD, number, end - length, end)
            }
            for (number in 0 until count) {
                val start = platform.start + number * step
                slots += StablingSlot(platform.edge, InterlockingDirection.BACKWARD, number, start, start + length)
            }
        }
        return slots
    }

    /** How many trains [length] long depot [station] holds; 0 when it is no depot (`depotStablingCapacity(_:length:)`). */
    fun depotStablingCapacity(world: DepotEngine.World, station: Long, length: Long): Int {
        if (!world.isDepot(station)) return 0
        return world.network.platformsOf(station).fold(0) { sum, platform -> Math.addExact(sum, stablingSlots(platform.length, length)) }
    }

    /** The berths of station [id] beyond those of `berths(of:length:)`: slot 1 and on, each way in (`tandemBerths(of:length:)`). */
    fun tandemBerths(world: DepotEngine.World, id: Long, length: Long): List<EmptyRunPlatBerth> {
        val step = Math.addExact(length, TANDEM_GAP)
        val berths = ArrayList<EmptyRunPlatBerth>()
        for (platform in world.network.platformsOf(id)) {
            if (platform.length - length < step) continue
            if (!world.isDepot(id)) break
            val edge = world.network.edge(platform.edge) ?: break
            for (slot in 1L until stablingSlots(platform.length, length)) {
                berths += EmptyRunPlatBerth(forward(platform.edge), platform.end - slot * step)
                berths += EmptyRunPlatBerth(backward(platform.edge), edge.length - platform.start - slot * step)
            }
        }
        return berths
    }

    /** Whether [station] has a siding that holds two trains [length] long (`hasTandemSidings(_:length:)`). */
    fun hasTandemSidings(world: DepotEngine.World, station: Long, length: Long): Boolean =
        world.network.platformsOf(station).any { it.length - length >= Math.addExact(length, TANDEM_GAP) }

    private fun forward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.FORWARD)

    private fun backward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.BACKWARD)

    // endregion

    // region Who stands where

    /** `low...high`, which stops when [low] is above [high]. */
    private fun closed(low: Long, high: Long): LongRange {
        require(low <= high) { "a range runs from its lower bound up" }
        return low..high
    }

    /** The part of [edge] the body of [train] lies along now, or `null` when none of it does (`standingRange(of:on:)`). */
    fun standingRange(world: DepotEngine.World, train: DeadlockDetTrain, edge: Long): LongRange? {
        val head = train.position?.traversal ?: return null
        if (head.edge != edge && edge !in train.trailEdges) return null
        val length = world.network.edge(edge)?.length ?: return null
        var range: LongRange? = null
        for (stretch in world.bodyStretches(train)) {
            if (stretch.traversal.edge != edge) continue
            val part = if (stretch.traversal.direction == InterlockingDirection.FORWARD) {
                closed(stretch.from, stretch.to)
            } else {
                closed(length - stretch.to, length - stretch.from)
            }
            range = range?.let { minOf(it.first, part.first)..maxOf(it.last, part.last) } ?: part
        }
        return range
    }

    /**
     * The part of [edge] the body of [train], on its way, will lie along once
     * its path is spent, when its path ends there; the whole edge when the way
     * it comes along it cannot be told (`endingRange(of:on:)`).
     */
    fun endingRange(world: DepotEngine.World, train: DeadlockDetTrain, edge: Long): LongRange? {
        val traversal = train.position?.traversal ?: return null
        val length = world.network.edge(edge)?.length ?: return null
        val last = if (train.remainingEdges.isEmpty()) {
            if (traversal.edge != edge) return null
            traversal
        } else {
            if (train.movementEdges.last() != edge) return null
            world.pathAhead(train).lastOrNull()?.takeIf { it.edge == edge } ?: return closed(0L, length)
        }
        val head = train.movementEnd ?: length
        val tail = maxOf(0L, head - train.length)
        return if (last.direction == InterlockingDirection.FORWARD) closed(tail, head) else closed(length - head, length - tail)
    }

    /** The use of each siding of depot [station] by the trains other than [besides] (`depotUse(_:besides:)`). */
    fun depotUse(world: DepotEngine.World, station: Long, besides: Long): DepotUse {
        val edges = world.network.platformsOf(station).mapTo(LinkedHashSet()) { it.edge }
        val standing = LinkedHashMap<Long, MutableList<Standing>>()
        val busy = LinkedHashSet<Long>()
        var unrouted = 0
        for (other in world.trains) {
            if (other.id == besides || other.position == null) continue
            var touches = false
            if (world.bodyMayTouch(edges, other)) {
                for (edge in edges) {
                    val range = standingRange(world, other, edge) ?: continue
                    touches = true
                    if (other.execution == null) standing.getOrPut(edge) { ArrayList() } += Standing(other.id, range) else busy += edge
                }
            }
            if (other.execution == null || other.timetable.lastOrNull()?.station != station) continue
            val last = other.movementEdges.lastOrNull()
            if (last != null && last in edges) busy += last else if (!touches) unrouted += 1
        }
        return DepotUse((standing.keys + busy).associateWith { SidingUse(standing[it].orEmpty(), it in busy) }, unrouted)
    }

    /** Whether trains [a] and [b] are sent out for the same runs (`stablesWith(_:_:)`). */
    fun stablesWith(world: DepotEngine.World, a: Long, b: Long): Boolean {
        val line = world.assignedLine(a) ?: return false
        if (world.assignedLine(b)?.id != line.id) return false
        return line.hasRuns || line.dispatchStreamOf(a) == line.dispatchStreamOf(b)
    }

    // endregion

    // region Running in

    /** The berths of depot [station], one with a siding for two, that [train] may run to now (`tandemBerths(_:for:)`). */
    fun tandemBerths(world: DepotEngine.World, station: Long, train: DeadlockDetTrain): Berths {
        val use = depotUse(world, station, besides = train.id)
        val step = Math.addExact(train.length, TANDEM_GAP)
        val empty = ArrayList<EmptyRunPlatBerth>()
        val behind = ArrayList<EmptyRunPlatBerth>()
        val sidings = HashSet<Long>()
        for (platform in world.network.platformsOf(station)) {
            if (platform.length < train.length) continue
            val edge = world.network.edge(platform.edge) ?: continue
            val siding = use.sidings[platform.edge]
            if (siding?.busy == true) continue
            val standing = siding?.standing.orEmpty()
            if (standing.isEmpty()) {
                empty += EmptyRunPlatBerth(forward(platform.edge), platform.end)
                empty += EmptyRunPlatBerth(backward(platform.edge), edge.length - platform.start)
                sidings += platform.edge
                continue
            }
            val slots = stablingSlots(platform.length, train.length).toLong()
            if (slots <= 1L || !standing.all { stablesWith(world, train.id, it.train) }) continue
            fun slot(clearing: Long): Long = if (clearing <= 0L) 0L else (clearing + step - 1L) / step
            // Running in forward, every train beyond its head; backward, every
            // train before it.
            val ahead = slot(platform.end - (standing.minOf { it.range.first } - TANDEM_GAP))
            if (ahead < slots) {
                behind += EmptyRunPlatBerth(forward(platform.edge), platform.end - ahead * step)
                sidings += platform.edge
            }
            val back = slot(standing.maxOf { it.range.last } + TANDEM_GAP - platform.start)
            if (back < slots) {
                behind += EmptyRunPlatBerth(backward(platform.edge), edge.length - (platform.start + back * step))
                sidings += platform.edge
            }
        }
        return Berths(empty, behind, sidings.size - use.unrouted)
    }

    // endregion

    // region Running out

    /**
     * Whether [train], standing without a service on a siding of [depot],
     * cannot leave it the way it would set off, as it stands or [turned] round,
     * for another train between it and that end (`isBoxedIn(_:at:turned:)`).
     */
    fun isBoxedIn(world: DepotEngine.World, train: DeadlockDetTrain, depot: Long, turned: Boolean): Boolean {
        val (traversal, offset) = train.position ?: return false
        val length = world.network.edge(traversal.edge)?.length ?: return false
        val isForward = traversal.direction == InterlockingDirection.FORWARD
        val chainage = if (isForward) offset else length - offset
        val hasRoom = world.network.platformsOn(traversal.edge).any {
            it.station == depot && chainage in it.start..it.end && it.length - train.length >= TANDEM_GAP
        }
        if (!hasRoom) return false
        val own = standingRange(world, train, traversal.edge) ?: return false
        // Turned round with its tail on another edge, nothing of this siding
        // lies ahead of it.
        if (turned && offset < train.length) return false
        val leavesForward = isForward != turned
        val edges = setOf(traversal.edge)
        for (other in world.trains) {
            if (other.id == train.id) continue
            val ending = if (other.execution != null) endingRange(world, other, traversal.edge) else null
            val range = ending ?: (if (world.bodyMayTouch(edges, other)) standingRange(world, other, traversal.edge) else null) ?: continue
            if (if (leavesForward) range.first > own.last else range.last < own.first) return true
        }
        return false
    }

    // endregion
}
