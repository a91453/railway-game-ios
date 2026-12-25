package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of Phase 4.5 Stage S3, ARCHITECTURE decisions 28
 * and 29, and decision 51): the railway graph value types of
 * `Sources/GameCore/Railway/TrackGraph.swift`, rule for rule.
 *
 * Routes, movement, occupancy and traffic control see the railway as numbered
 * nodes joined by numbered edges, travelled either forward (`from` -> `to`) or
 * backward (`to` -> `from`).
 *
 * Pure values, exact 64-bit integers matching Swift's 64-bit `Int`. GameCore
 * stays the one authority for a running game; nothing in the app reads this
 * yet. Interop helpers connect cleanly with decision 2136's
 * [InterlockingDirection] and [InterlockingTraversal]. Change iOS first: the
 * tests lock the Swift source.
 */

/** A node of the railway graph: a node of the track network (`TrackNodeID`). */
@JvmInline
internal value class TrackNodeID(val number: Long) : Comparable<TrackNodeID> {
    /** The node's number (`TrackNodeID.networkNumber`). */
    val networkNumber: Long? get() = number

    /** By number (`TrackNodeID.<`). */
    override fun compareTo(other: TrackNodeID): Int = number.compareTo(other.number)

    companion object {
        /** The node of the track network with [number] (`.node(number)`). */
        fun node(number: Long): TrackNodeID = TrackNodeID(number)

        fun node(number: Int): TrackNodeID = TrackNodeID(number.toLong())
    }
}

/** An edge of the railway graph: an edge of the track network (`TrackEdgeID`). */
@JvmInline
internal value class TrackEdgeID(val number: Long) : Comparable<TrackEdgeID> {
    /** The edge's number (`TrackEdgeID.networkNumber`). */
    val networkNumber: Long? get() = number

    /** By number (`TrackEdgeID.<`). */
    override fun compareTo(other: TrackEdgeID): Int = number.compareTo(other.number)

    companion object {
        /** The edge of the track network with [number] (`.edge(number)`). */
        fun edge(number: Long): TrackEdgeID = TrackEdgeID(number)

        fun edge(number: Int): TrackEdgeID = TrackEdgeID(number.toLong())
    }
}

/** Which way along an edge: from its `from` node to its `to` node, or back (`TrackEdgeDirection`). */
internal enum class TrackEdgeDirection(override val rawValue: String) : MultiRegionRawValue {
    FORWARD("forward"),
    BACKWARD("backward"),
    ;

    /** The opposite way along the same edge (`TrackEdgeDirection.reversed`). */
    val reversed: TrackEdgeDirection
        get() = if (this == FORWARD) BACKWARD else FORWARD

    /** Converts to decision 2136's [InterlockingDirection]. */
    fun toInterlocking(): InterlockingDirection = when (this) {
        FORWARD -> InterlockingDirection.FORWARD
        BACKWARD -> InterlockingDirection.BACKWARD
    }

    companion object {
        /** Direction for [rawValue], or `null` when unknown. */
        fun fromRawValue(rawValue: String): TrackEdgeDirection? =
            entries.firstOrNull { it.rawValue == rawValue }

        /** Converts from decision 2136's [InterlockingDirection]. */
        fun fromInterlocking(direction: InterlockingDirection): TrackEdgeDirection = when (direction) {
            InterlockingDirection.FORWARD -> FORWARD
            InterlockingDirection.BACKWARD -> BACKWARD
        }

        fun fromJson(json: JsonValue): TrackEdgeDirection = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): TrackEdgeDirection = fromJson(MultiRegionJson.parse(text))
    }
}

/** An edge travelled one way: what a train is on, and what a route is made of (`TrackTraversal`). */
internal data class TrackTraversal(
    val edge: TrackEdgeID,
    val direction: TrackEdgeDirection,
) {
    /** The same edge, the other way (`TrackTraversal.reversed`). */
    val reversed: TrackTraversal
        get() = TrackTraversal(edge = edge, direction = direction.reversed)

    /** Converts to decision 2136's [InterlockingTraversal]. */
    fun toInterlocking(): InterlockingTraversal =
        InterlockingTraversal(edge = edge.number, direction = direction.toInterlocking())

    companion object {
        /** Converts from decision 2136's [InterlockingTraversal]. */
        fun fromInterlocking(traversal: InterlockingTraversal): TrackTraversal =
            TrackTraversal(
                edge = TrackEdgeID(traversal.edge),
                direction = TrackEdgeDirection.fromInterlocking(traversal.direction),
            )
    }
}
