package io.github.a91453.railwaygame

/*
 * Decision 2148 (Android port of ARCHITECTURE decisions 28, 29 and 54): the
 * world's integer frame of `Sources/GameCore/Geometry/WorldCoordinate.swift`,
 * rule for rule. x grows east, y south and z up, from the world's north-west
 * corner at ground level, in world units; a metre is
 * [WorldCoordinate.UNITS_PER_METRE] (64) units.
 *
 * Every coordinate is an integer: floating point never holds a position.
 * A point seen from above is the package's shared [CatalogPlanPoint]; what
 * Swift's `PlanPoint` adds to it is in [WorldCoordPlanPoints]. Where Swift
 * traps on an overflow this throws [ArithmeticException]; within
 * [WorldCoordinate.LIMIT] neither ever overflows. GameCore stays the one
 * authority for a running game: nothing here reads or changes a world.
 */

/** A point in the world, in world units (iOS `WorldCoordinate`). Any values; where one enters a world it must lie within [LIMIT]. */
internal data class WorldCoordinate(
    /** East. */
    val x: Long,
    /** South. */
    val y: Long,
    /** Up. The ground is at 0. */
    val z: Long = 0,
) : MultiRegionEncodable {
    /** Whether every component lies within [LIMIT]. */
    val isWithinLimits: Boolean get() = isWithinLimits(x) && isWithinLimits(y) && isWithinLimits(z)

    /** The point seen from above: its x and y. */
    val plan: CatalogPlanPoint get() = CatalogPlanPoint(x, y)

    /** `{"x", "y", "z"}`, keys sorted as iOS writes them. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "x" to MultiRegionJson.number(x),
        "y" to MultiRegionJson.number(y),
        "z" to MultiRegionJson.number(z),
    )

    companion object {
        /** World units in a metre: the world's one scale (Stage F3d). */
        const val UNITS_PER_METRE: Long = 64

        /**
         * The largest magnitude any component may have. Within it every
         * difference fits in 2^30, every square in 2^60 and the sum of three
         * squares below 2^62, so the geometry never overflows a [Long].
         */
        const val LIMIT: Long = 1L shl 29

        /** Whether [value] lies within [LIMIT], either way. */
        fun isWithinLimits(value: Long): Boolean = -LIMIT <= value && value <= LIMIT

        /** Reads `{"x", "y", "z"}`, all three required, refusing a component beyond [LIMIT] rather than clamping it. */
        fun fromJson(json: JsonValue): WorldCoordinate {
            val members = MultiRegionJsonObject(json)
            val point = WorldCoordinate(x = members.long("x"), y = members.long("y"), z = members.long("z"))
            if (!point.isWithinLimits) throw MultiRegionDecodingException("A world coordinate lies beyond $LIMIT.")
            return point
        }

        fun fromJson(text: String): WorldCoordinate = fromJson(MultiRegionJson.parse(text))
    }
}

/** What iOS's `PlanPoint` adds to the shared [CatalogPlanPoint]: its limits, its vectors and its JSON. */
internal object WorldCoordPlanPoints {
    /** Whether both components lie within [WorldCoordinate.LIMIT]. */
    fun isWithinLimits(point: CatalogPlanPoint): Boolean =
        WorldCoordinate.isWithinLimits(point.x) && WorldCoordinate.isWithinLimits(point.y)

    /** The vector from [other] to [point]: `point.vector(from: other)`. */
    fun vector(point: CatalogPlanPoint, from: CatalogPlanPoint): WorldCoordPlanVector =
        WorldCoordPlanVector(Math.subtractExact(point.x, from.x), Math.subtractExact(point.y, from.y))

    /** `{"x", "y"}`. */
    fun toJson(point: CatalogPlanPoint): JsonValue = MultiRegionJson.obj(
        "x" to MultiRegionJson.number(point.x),
        "y" to MultiRegionJson.number(point.y),
    )

    /** Reads `{"x", "y"}`, both required, refusing a component beyond [WorldCoordinate.LIMIT] rather than clamping it. */
    fun fromJson(json: JsonValue): CatalogPlanPoint {
        val members = MultiRegionJsonObject(json)
        val point = CatalogPlanPoint(members.long("x"), members.long("y"))
        if (!isWithinLimits(point)) throw MultiRegionDecodingException("A plan point lies beyond ${WorldCoordinate.LIMIT}.")
        return point
    }

    fun fromJson(text: String): CatalogPlanPoint = fromJson(MultiRegionJson.parse(text))
}

/**
 * A direction or displacement seen from above, in world units (iOS
 * `PlanVector`). Directions are not normalised: only their way matters, and
 * normalising would need floating point.
 */
internal data class WorldCoordPlanVector(val dx: Long, val dy: Long) {
    /** The same direction, the other way. */
    val reversed: WorldCoordPlanVector get() = WorldCoordPlanVector(Math.negateExact(dx), Math.negateExact(dy))

    val isZero: Boolean get() = dx == 0L && dy == 0L

    /** The dot product; within 2^61 for differences of points within the limit. */
    fun dot(other: WorldCoordPlanVector): Long =
        Math.addExact(Math.multiplyExact(dx, other.dx), Math.multiplyExact(dy, other.dy))

    /** The z component of the cross product, within 2^61 like [dot]. */
    fun cross(other: WorldCoordPlanVector): Long =
        Math.subtractExact(Math.multiplyExact(dx, other.dy), Math.multiplyExact(dy, other.dx))

    /** The length rounded to the nearest unit. */
    val length: Long
        get() = WorldCoordFixedPoint.roundedSquareRoot(Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)))

    /**
     * Whether this direction and [other] point opposite ways, to within
     * [KINK_SLOPE]: their dot product is negative and the cross product at
     * most a sixteenth of its magnitude. Exact integer arithmetic.
     */
    fun isOpposite(other: WorldCoordPlanVector): Boolean {
        val dot = dot(other)
        return dot < 0 && absExact(cross(other)) <= Math.negateExact(dot) / KINK_SLOPE
    }

    companion object {
        /** How far off straight a train may pass at a node: a slope of 1 in 16 (about 3.6 degrees). */
        const val KINK_SLOPE: Long = 16

        private fun absExact(value: Long): Long = if (value < 0) Math.negateExact(value) else value
    }
}

/** The exact integer arithmetic of iOS `FixedPoint` the geometry here stands on. */
internal object WorldCoordFixedPoint {
    /** The largest integer whose square is at most [n], by the binary digit-by-digit method. */
    fun squareRoot(n: Long): Long {
        require(n >= 0) { "squareRoot needs a non-negative value" }
        var remainder = n
        var root = 0L
        var bit = 1L shl 62
        while (bit > remainder) bit = bit shr 2
        while (bit != 0L) {
            if (remainder >= root + bit) {
                remainder -= root + bit
                root = (root shr 1) + bit
            } else {
                root = root shr 1
            }
            bit = bit shr 2
        }
        return root
    }

    /** The square root of [n] rounded to the nearest integer; there is never a tie. */
    fun roundedSquareRoot(n: Long): Long {
        val root = squareRoot(n)
        return if (n - root * root > root) root + 1 else root
    }

    /** The greatest common divisor of |[a]| and |[b]|; 0 for two zeros. */
    fun greatestCommonDivisor(a: Long, b: Long): Long {
        var x = if (a < 0) Math.negateExact(a) else a
        var y = if (b < 0) Math.negateExact(b) else b
        while (y != 0L) {
            val next = x % y
            x = y
            y = next
        }
        return x
    }
}
