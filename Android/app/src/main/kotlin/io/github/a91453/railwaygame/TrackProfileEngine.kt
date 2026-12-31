package io.github.a91453.railwaygame

/*
 * Decision 2148 (Android port of ARCHITECTURE decision 30, and decisions
 * 124, 233, 515 and 1709): the vertical dimension of the track network of
 * `Sources/GameCore/Geometry/TrackProfile.swift`, rule for rule. A grade is
 * an exact fraction compared by cross-multiplying, never a floating-point
 * value; an edge's profile is its two vertical curves; an edge's structure
 * says what carries the track, which heights it may take, what it costs and
 * how much clearance it asks of a track over or under it.
 *
 * Pure values: GameCore stays the one authority for a running game. Where
 * Swift stops on a precondition this throws [IllegalArgumentException].
 */

/**
 * A gradient (iOS `TrackGrade`): the rise over a horizontal run, in lowest
 * terms with a positive run. Positive climbs in the direction it is measured.
 *
 * Built from any [rise] and [run] with `run > 0` and `rise != Long.MIN_VALUE`,
 * and kept reduced, as Swift's initializer does.
 */
internal class TrackProfileGrade(rise: Long, run: Long) {
    val rise: Long
    val run: Long

    init {
        require(run > 0 && rise != Long.MIN_VALUE) { "a grade needs a positive run" }
        val divisor = if (rise == 0L) run else WorldCoordFixedPoint.greatestCommonDivisor(rise, run)
        this.rise = rise / divisor
        this.run = run / divisor
    }

    /** The same slope measured the other way. */
    val reversed: TrackProfileGrade get() = TrackProfileGrade(-rise, run)

    /**
     * Whether this grade, up or down, is no steeper than [other], up or down:
     * `|rise| × other.run <= |other.rise| × run`, multiplied in 128 bits so it
     * never overflows.
     */
    fun isNoSteeper(than: TrackProfileGrade): Boolean {
        // Each magnitude is below 2^63 (rise is never Long.MIN_VALUE, run is positive).
        val a = Math.abs(rise)
        val b = than.run
        val c = Math.abs(than.rise)
        val d = run
        val leftHigh = Math.multiplyHigh(a, b)
        val rightHigh = Math.multiplyHigh(c, d)
        return leftHigh < rightHigh || (leftHigh == rightHigh && java.lang.Long.compareUnsigned(a * b, c * d) <= 0)
    }

    override fun equals(other: Any?): Boolean = other is TrackProfileGrade && other.rise == rise && other.run == run

    override fun hashCode(): Int = 31 * rise.hashCode() + run.hashCode()

    override fun toString(): String = "TrackProfileGrade(rise=$rise, run=$run)"

    companion object {
        /** No rise at all. */
        val LEVEL = TrackProfileGrade(0, 1)
    }
}

/**
 * The vertical profile of an edge (iOS `TrackProfile`): how its height changes
 * from its `from` node to its `to` node along the chainage. With no
 * transitions the edge climbs or falls at one grade from end to end; a
 * transition at an end is a vertical curve that long.
 */
internal data class TrackProfile(
    /** The length of the vertical curve at the `from` end, in world units of chainage; 0 for none. */
    val startTransition: Long = 0,
    /** The length of the vertical curve at the `to` end; 0 for none. */
    val endTransition: Long = 0,
) : MultiRegionEncodable {
    /** `{"endTransition", "startTransition"}`, keys sorted as iOS writes them. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "startTransition" to MultiRegionJson.number(startTransition),
        "endTransition" to MultiRegionJson.number(endTransition),
    )

    companion object {
        /** One grade from end to end. */
        val UNIFORM = TrackProfile()

        /** The steepest grade track may have, up or down: 40 in 1000. */
        val MAXIMUM_GRADE = TrackProfileGrade(40, 1_000)

        /** The steepest grade mountain track may have, up or down: 70 in 1000 (decision 515). */
        val MAXIMUM_MOUNTAIN_GRADE = TrackProfileGrade(70, 1_000)

        /** The steepest grade a turnout may stand on, up or down: 25 in 1000 (decision 233). */
        val MAXIMUM_TURNOUT_GRADE = TrackProfileGrade(25, 1_000)

        /** The steepest grade an edge may have: [MAXIMUM_MOUNTAIN_GRADE] for mountain track, else [MAXIMUM_GRADE]. */
        fun maximumGrade(mountain: Boolean): TrackProfileGrade = if (mountain) MAXIMUM_MOUNTAIN_GRADE else MAXIMUM_GRADE

        /**
         * Reads `{"startTransition", "endTransition"}`, both required. Whether
         * the transitions fit the edge is checked with its end nodes, not here.
         */
        fun fromJson(json: JsonValue): TrackProfile {
            val members = MultiRegionJsonObject(json)
            return TrackProfile(startTransition = members.long("startTransition"), endTransition = members.long("endTransition"))
        }

        fun fromJson(text: String): TrackProfile = fromJson(MultiRegionJson.parse(text))
    }
}

/** A stretch of an edge's vertical profile, for renderers, from the `from` node toward the `to` node (iOS `TrackProfileSegment`). */
internal data class TrackProfileSegment(val kind: Kind, val start: Long, val end: Long) {
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        LEVEL("level"),
        UP("up"),
        DOWN("down"),

        /** A vertical curve between level and the steady grade. */
        TRANSITION("transition"),
    }
}

/** What carries a stretch of an automatic edge (iOS `TrackSectionKind`, decision 124), in Swift case order. */
internal enum class TrackProfileSectionKind(override val rawValue: String) : MultiRegionRawValue {
    SURFACE("surface"),
    EMBANKMENT("embankment"),
    CUTTING("cutting"),
    VIADUCT("viaduct"),
    BRIDGE("bridge"),
    TUNNEL("tunnel"),
}

/**
 * What carries an edge's track (iOS `TrackStructure`), in Swift case order.
 * Written as its name; any other name is refused.
 */
internal enum class TrackProfileStructure(override val rawValue: String) : MultiRegionRawValue {
    /** On the ground, on a low embankment or in a shallow cutting. */
    SURFACE("surface"),

    /** On a viaduct. */
    ELEVATED("elevated"),

    /** On a bridge. */
    BRIDGE("bridge"),

    /** Underground. */
    TUNNEL("tunnel"),

    /** Whatever the ground under it asks for (decision 124). */
    AUTOMATIC("automatic"),
    ;

    /**
     * Whether this structure can carry track [height] above the ground under
     * it: surface track within [EMBANKMENT] of it, elevated track and bridges
     * at or above it, tunnels at or below it; automatic track is judged
     * length by length.
     */
    fun allows(height: Long): Boolean = when (this) {
        SURFACE -> -EMBANKMENT <= height && height <= EMBANKMENT
        ELEVATED, BRIDGE -> height >= 0
        TUNNEL -> height <= 0
        AUTOMATIC -> true
    }

    /** What track on this structure costs, as a multiple of the cost of track. */
    val costFactor: Long
        get() = when (this) {
            SURFACE, AUTOMATIC -> 1
            ELEVATED -> 3
            BRIDGE -> 4
            TUNNEL -> 5
        }

    companion object {
        /** The clearance where the lower track may carry an overhead line under the upper one's deck: 512 units (8 m). */
        const val OVERHEAD_CLEARANCE: Long = 512

        /** The clearance between two tunnels, one bore over the other: 384 units (6 m) (decision 1709). */
        const val COMPACT_CLEARANCE: Long = 384

        /** The least height difference between two tracks crossing without a shared node, when what carries them is not known. */
        const val CLEARANCE: Long = OVERHEAD_CLEARANCE

        /** How far above or below the ground surface track may run: 128 units (2 m). */
        const val EMBANKMENT: Long = 128

        /** [COMPACT_CLEARANCE] when both stretches are tunnels, else [OVERHEAD_CLEARANCE]; the same either way round. */
        fun requiredClearance(a: TrackProfileSectionKind, b: TrackProfileSectionKind): Long =
            if (a == TrackProfileSectionKind.TUNNEL && b == TrackProfileSectionKind.TUNNEL) COMPACT_CLEARANCE else OVERHEAD_CLEARANCE

        /** The same for two explicit structures; an automatic edge as a whole asks the overhead clearance. */
        fun requiredClearance(a: TrackProfileStructure, b: TrackProfileStructure): Long =
            if (a == TUNNEL && b == TUNNEL) COMPACT_CLEARANCE else OVERHEAD_CLEARANCE

        /** Reads a structure from its name, refusing any other. */
        fun fromJson(json: JsonValue): TrackProfileStructure = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): TrackProfileStructure = fromJson(MultiRegionJson.parse(text))
    }
}
