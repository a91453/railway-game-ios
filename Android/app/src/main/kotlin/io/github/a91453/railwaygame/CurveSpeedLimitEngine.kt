package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2150 (Android port of decision 217): the curve speed limit rules of
 * `Sources/GameCore/Railway/CurveSpeedLimit.swift`, rule for rule, over plain
 * values.
 *
 * A train running round a curve is limited by V = √(19.4·R) km/h (with R in
 * metres), posted in steps of 5 km/h down, between 15 km/h and 400 km/h
 * exclusive. An edge's limits are derived from its cubic Bézier control
 * polygon at 65 exact integer steps, smoothed over at least 100 m of arc
 * length and posted in up to 8 stretches.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world, and floating point is never used. Where Swift traps on
 * integer overflow this throws [ArithmeticException]. Change iOS first: the
 * tests read the Swift source.
 */

/**
 * A stretch of an edge, or of a run, a train may not pass faster than [speed]
 * km/h (`TrackSpeedLimit`, decision 217).
 *
 * Saved as `{"end", "speed", "start"}` (sorted keys).
 */
internal data class TrackSpeedLimit(
    val start: Long,
    val end: Long,
    val speed: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "start" to MultiRegionJson.number(start),
        "end" to MultiRegionJson.number(end),
        "speed" to MultiRegionJson.number(speed),
    )

    companion object {
        fun fromJson(json: JsonValue): TrackSpeedLimit {
            val members = MultiRegionJsonObject(json)
            return TrackSpeedLimit(
                start = members.long("start"),
                end = members.long("end"),
                speed = members.long("speed"),
            )
        }
    }
}

/** A point in plan (x east, y south), in world units (`PlanPoint`). */
internal data class CurveSpeedPlanPoint(val x: Long, val y: Long) {
    /** The displacement from [other] to this point (`PlanPoint.vector(from:)`). */
    fun vectorFrom(other: CurveSpeedPlanPoint): CurveSpeedPlanVector =
        CurveSpeedPlanVector(Math.subtractExact(x, other.x), Math.subtractExact(y, other.y))
}

/** A displacement in plan, in world units (`PlanVector`). */
internal data class CurveSpeedPlanVector(val dx: Long, val dy: Long) {
    /** The z component of the cross product (`PlanVector.cross(_:)`). */
    fun cross(other: CurveSpeedPlanVector): Long =
        Math.subtractExact(Math.multiplyExact(dx, other.dy), Math.multiplyExact(dy, other.dx))

    /** The length rounded to the nearest world unit (`PlanVector.length`). */
    val length: Long
        get() = CurveSpeedLimitEngine.roundedSquareRoot(
            Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)),
        )
}

/** The shape of an edge seen from above (`TrackCurve`). */
internal sealed interface CurveSpeedCurve {
    data object Straight : CurveSpeedCurve
    data class Cubic(val control1: CurveSpeedPlanPoint, val control2: CurveSpeedPlanPoint) : CurveSpeedCurve
}

/** The ends and horizontal chainage of an edge (`TrackGeometry` as read by curve limits). */
internal data class CurveSpeedGeometry(val points: List<CurveSpeedPlanPoint>, val length: Long) {
    init {
        require(points.isNotEmpty()) { "A track geometry has at least one point." }
    }
}

/** An edge with its precomputed forward curve speed limits (`TrackEdge`). */
internal data class CurveSpeedEdge(
    val id: Long,
    val length: Long,
    val speedLimits: List<TrackSpeedLimit> = emptyList(),
) {
    /**
     * [speedLimits] as a traversal going [direction] meets them, measured from
     * where that traversal starts (`TrackEdge.speedLimits(going:)`).
     */
    fun speedLimits(going: InterlockingDirection): List<TrackSpeedLimit> = when (going) {
        InterlockingDirection.FORWARD -> speedLimits
        InterlockingDirection.BACKWARD -> speedLimits.asReversed().map {
            TrackSpeedLimit(
                start = Math.subtractExact(length, it.end),
                end = Math.subtractExact(length, it.start),
                speed = it.speed,
            )
        }
    }
}

/** The network edges read when collecting curve speed limits along a run (`RailwayNetwork`). */
internal data class CurveSpeedNetwork(val edges: List<CurveSpeedEdge>) {
    private val edgesById = edges.associateBy { it.id }

    fun edge(id: Long): CurveSpeedEdge? = edgesById[id]

    /**
     * The curve speed limits a run meets, measured from its start, within
     * `0..distance`: its head sets off [offset] along [first] and goes on
     * through [rest], [distance] in all. Each holds [trailing] farther until
     * the train's tail has left the curve; a curve behind the head at start is
     * not counted. Only limits strictly below [below] are kept, merged in order.
     */
    fun speedLimits(
        from: InterlockingTraversal,
        offset: Long,
        through: List<InterlockingTraversal>,
        distance: Long,
        trailing: Long,
        below: Long = Long.MAX_VALUE,
    ): List<TrackSpeedLimit> {
        val limits = mutableListOf<TrackSpeedLimit>()
        var reached = exactNegate(offset)
        val clampedTrailing = maxOf(0L, trailing)
        for (traversal in listOf(from) + through) {
            if (reached >= distance) break
            val edge = edge(traversal.edge) ?: break
            for (limit in edge.speedLimits(traversal.direction)) {
                if (limit.speed >= below) continue
                val start = maxOf(0L, Math.addExact(reached, limit.start))
                val end = minOf(distance, Math.addExact(Math.addExact(reached, limit.end), clampedTrailing))
                if (start < end) {
                    limits += TrackSpeedLimit(start = start, end = end, speed = limit.speed)
                }
            }
            reached = Math.addExact(reached, edge.length)
        }
        return CurveSpeedLimitEngine.merged(limits, within = distance)
    }

    private fun exactNegate(value: Long): Long {
        if (value == Long.MIN_VALUE) throw ArithmeticException("long overflow")
        return -value
    }
}

/** The curve speed rule of decision 217 (`CurveSpeedLimit`). */
internal object CurveSpeedLimitEngine {
    /** World units in a metre (`WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L

    /** V² ÷ R in km/h² per metre of radius, × 100 (`CurveSpeedLimit.kmhSquaredPerMetre`). */
    const val KMH_SQUARED_PER_METRE: Long = 1_940L

    /** Posted limit step in km/h, rounded down (`CurveSpeedLimit.step`). */
    const val STEP: Long = 5L

    /** Lowest posted limit in km/h (`CurveSpeedLimit.lowest`). */
    const val LOWEST: Long = 15L

    /** Exclusive upper speed bound in km/h; gentler curves have no limit (`CurveSpeedLimit.highest`). */
    const val HIGHEST: Long = 400L

    /** Number of cubic steps curvature is sampled over (`CurveSpeedLimit.steps`). */
    const val STEPS: Long = 64L

    /** Maximum posted stretches along an edge (`CurveSpeedLimit.stretches`). */
    const val STRETCHES: Long = 8L

    /** Minimum track length over which curvature is averaged: 100 m (`CurveSpeedLimit.smoothing`). */
    const val SMOOTHING: Long = 100L * UNITS_PER_METRE

    /** Radius in world units from which a curve has no limit (`CurveSpeedLimit.gentlest`). */
    const val GENTLEST: Long = HIGHEST * HIGHEST * UNITS_PER_METRE * 100L / KMH_SQUARED_PER_METRE + 1L

    /** Exact floor square root for non-negative [n] (`FixedPoint.squareRoot`). */
    fun squareRoot(n: Long): Long {
        require(n >= 0L) { "squareRoot(_:) needs a non-negative value" }
        return Map3DStationWalkEngine.isqrt(n)
    }

    /** Exact nearest-integer square root for non-negative [n] (`FixedPoint.roundedSquareRoot`). */
    fun roundedSquareRoot(n: Long): Long {
        val root = squareRoot(n)
        return if (n - root * root > root) root + 1L else root
    }

    /** `numerator / 2^shift` rounded to nearest integer, halves up (`FixedPoint.roundedShift`). */
    fun roundedShift(numerator: Long, by: Int): Long {
        require(by in 1..62) { "roundedShift needs 0 < shift < 63" }
        return Math.addExact(numerator, 1L shl (by - 1)) shr by
    }

    /** Curvature × 2^40 per world unit for a radius in world units, or 0 for `null` (`CurveSpeedLimit.bend`). */
    fun bend(radius: Long?): Long = if (radius != null) (1L shl 40) / maxOf(1L, radius) else 0L

    /** Posted limit in km/h for a curve of radius [metres], or `null` when at least [HIGHEST]. */
    fun speedForRadiusMetres(metres: Long): Long? {
        if (metres > HIGHEST * HIGHEST) return null
        return speedForSquared(Math.multiplyExact(maxOf(0L, metres), KMH_SQUARED_PER_METRE) / 100L)
    }

    /** Posted limit for a balancing speed whose square is [squared] (`CurveSpeedLimit.speed(squared:)`). */
    fun speedForSquared(squared: Long): Long? {
        val raw = squareRoot(squared)
        if (raw >= HIGHEST) return null
        return maxOf(LOWEST, raw / STEP * STEP)
    }

    /** Posted limit for a radius of [units] world units, or `null` when at least [GENTLEST]. */
    fun speedForRadiusUnits(units: Long): Long? {
        if (units >= GENTLEST) return null
        return speedForSquared(Math.multiplyExact(units, KMH_SQUARED_PER_METRE) / (UNITS_PER_METRE * 100L))
    }

    /** Posted limit at step [i] of a cubic with control polygon vectors [a], [b], [c]. */
    fun speedAt(
        i: Long,
        a: CurveSpeedPlanVector,
        b: CurveSpeedPlanVector,
        c: CurveSpeedPlanVector,
    ): Long? = radiusAt(i, a, b, c)?.let(::speedForRadiusUnits)

    /**
     * Radius in world units at step [i] of the cubic whose control polygon
     * pieces are [a], [b], [c], or `null` where straight or gentler than [GENTLEST].
     */
    fun radiusAt(
        i: Long,
        a: CurveSpeedPlanVector,
        b: CurveSpeedPlanVector,
        c: CurveSpeedPlanVector,
    ): Long? {
        val n = STEPS
        val rest = Math.subtractExact(n, i)
        val restSq = Math.multiplyExact(rest, rest)
        val twoRestI = Math.multiplyExact(Math.multiplyExact(2L, rest), i)
        val iSq = Math.multiplyExact(i, i)
        val d1 = CurveSpeedPlanVector(
            dx = Math.addExact(
                Math.addExact(Math.multiplyExact(restSq, a.dx), Math.multiplyExact(twoRestI, b.dx)),
                Math.multiplyExact(iSq, c.dx),
            ),
            dy = Math.addExact(
                Math.addExact(Math.multiplyExact(restSq, a.dy), Math.multiplyExact(twoRestI, b.dy)),
                Math.multiplyExact(iSq, c.dy),
            ),
        )
        val d2 = CurveSpeedPlanVector(
            dx = Math.addExact(
                Math.multiplyExact(rest, Math.subtractExact(b.dx, a.dx)),
                Math.multiplyExact(i, Math.subtractExact(c.dx, b.dx)),
            ),
            dy = Math.addExact(
                Math.multiplyExact(rest, Math.subtractExact(b.dy, a.dy)),
                Math.multiplyExact(i, Math.subtractExact(c.dy, b.dy)),
            ),
        )
        val (first, shift1) = scaledDown(d1)
        val (second, shift2) = scaledDown(d2)
        val cross = exactAbs(first.cross(second))
        val squared = Math.addExact(Math.multiplyExact(first.dx, first.dx), Math.multiplyExact(first.dy, first.dy))
        if (cross <= 0L || squared <= 0L) return null

        val cubed = BigInteger.valueOf(squared).multiply(BigInteger.valueOf(squareRoot(squared)))
        var numerator = cubed.multiply(BigInteger.valueOf(3L))
        val twoNCubed = BigInteger.valueOf(2L * n * n * n)
        val crossBig = BigInteger.valueOf(cross)
        val gentlestBig = BigInteger.valueOf(GENTLEST)
        val ceiling = gentlestBig.multiply(crossBig).multiply(twoNCubed)
        var exponent = Math.subtractExact(Math.multiplyExact(2L, shift1), shift2)
        while (exponent > 0L) {
            numerator = numerator.shiftLeft(1)
            exponent -= 1L
            if (ceiling < numerator) return null
        }
        val rightShift = minOf(63L, -exponent).toInt()
        val radius = numerator.divide(crossBig).divide(twoNCubed).shiftRight(rightShift)
        if (radius >= gentlestBig) return null
        return radius.longValueExact()
    }

    /** The limits along an edge from [start] to [end] shaped by [curve], [length] long. */
    fun limits(
        from: CurveSpeedPlanPoint,
        to: CurveSpeedPlanPoint,
        curve: CurveSpeedCurve,
        length: Long,
    ): List<TrackSpeedLimit> {
        if (curve !is CurveSpeedCurve.Cubic || length <= 0L) return emptyList()
        val c1 = curve.control1
        val c2 = curve.control2
        val a = c1.vectorFrom(from)
        val b = c2.vectorFrom(c1)
        val c = to.vectorFrom(c2)
        val n = STEPS
        val radii = (0L..n).map { i -> radiusAt(i, a, b, c) }
        if (radii.none { it != null }) return emptyList()

        val reached = LongArray(n.toInt() + 1)
        reached[0] = 0L
        var previous = from
        for (i in 1L..n) {
            val rest = n - i
            val w0 = rest * rest * rest
            val w1 = 3L * rest * rest * i
            val w2 = 3L * rest * i * i
            val w3 = i * i * i
            val point = CurveSpeedPlanPoint(
                x = roundedShift(
                    Math.addExact(
                        Math.addExact(Math.multiplyExact(w0, from.x), Math.multiplyExact(w1, c1.x)),
                        Math.addExact(Math.multiplyExact(w2, c2.x), Math.multiplyExact(w3, to.x)),
                    ),
                    by = 18,
                ),
                y = roundedShift(
                    Math.addExact(
                        Math.addExact(Math.multiplyExact(w0, from.y), Math.multiplyExact(w1, c1.y)),
                        Math.addExact(Math.multiplyExact(w2, c2.y), Math.multiplyExact(w3, to.y)),
                    ),
                    by = 18,
                ),
            )
            reached[i.toInt()] = Math.addExact(reached[i.toInt() - 1], point.vectorFrom(previous).length)
            previous = point
        }
        val chords = reached[n.toInt()]
        if (chords <= 0L) return emptyList()

        val lengthBig = BigInteger.valueOf(length)
        val chordsBig = BigInteger.valueOf(chords)
        val along = LongArray(n.toInt() + 1) { index ->
            BigInteger.valueOf(reached[index]).multiply(lengthBig).divide(chordsBig).longValueExact()
        }
        val bends = LongArray(n.toInt()) { k ->
            Math.addExact(bend(radii[k]), bend(radii[k + 1])) / 2L
        }
        val speeds = Array<Long?>(n.toInt() + 1) { i ->
            var low = i
            var high = i
            while (Math.subtractExact(along[high], along[low]) < SMOOTHING && (low > 0 || high < n.toInt())) {
                if (low > 0) low -= 1
                if (high < n.toInt()) high += 1
            }
            var turned = BigInteger.ZERO
            for (k in low until high) {
                turned = turned.add(
                    BigInteger.valueOf(bends[k]).multiply(BigInteger.valueOf(Math.subtractExact(along[k + 1], along[k]))),
                )
            }
            val span = Math.subtractExact(along[high], along[low])
            if (span <= 0L) {
                null
            } else {
                val mean = turned.divide(BigInteger.valueOf(span)).longValueExact()
                if (mean <= 0L) null else speedForRadiusUnits((1L shl 40) / mean)
            }
        }

        val result = mutableListOf<TrackSpeedLimit>()
        val group = (n / STRETCHES).toInt()
        var first = 0
        while (first < n.toInt()) {
            val last = first + group
            var minSpeed: Long? = null
            for (idx in first..last) {
                val candidate = speeds[idx]
                if (candidate != null && (minSpeed == null || candidate < minSpeed)) {
                    minSpeed = candidate
                }
            }
            if (minSpeed != null && along[first] < along[last]) {
                val prev = result.lastOrNull()
                if (prev != null && prev.end == along[first] && prev.speed == minSpeed) {
                    result[result.lastIndex] = TrackSpeedLimit(start = prev.start, end = along[last], speed = minSpeed)
                } else {
                    result += TrackSpeedLimit(start = along[first], end = along[last], speed = minSpeed)
                }
            }
            first += group
        }
        return result
    }

    /** The limits of an edge with centre line [geometry], shaped by [curve]. */
    fun limits(of: CurveSpeedGeometry, curve: CurveSpeedCurve): List<TrackSpeedLimit> =
        limits(from = of.points.first(), to = of.points.last(), curve = curve, length = of.length)

    /**
     * [limits] clipped to `0..within` and made disjoint: each stretch keeps
     * the lowest limit covering it, in order, with touching same-speed
     * neighbours joined (`CurveSpeedLimit.merged(_:within:)`).
     */
    fun merged(limits: List<TrackSpeedLimit>, within: Long): List<TrackSpeedLimit> {
        val kept = limits.mapNotNull { limit ->
            val start = maxOf(0L, limit.start)
            val end = minOf(within, limit.end)
            if (start < end && limit.speed >= 1L) TrackSpeedLimit(start, end, limit.speed) else null
        }.sortedBy { it.start }
        if (kept.isEmpty()) return emptyList()

        val cuts = LongArray(kept.size * 2)
        for (idx in kept.indices) {
            cuts[idx * 2] = kept[idx].start
            cuts[idx * 2 + 1] = kept[idx].end
        }
        cuts.sort()

        val merged = mutableListOf<TrackSpeedLimit>()
        val active = mutableListOf<TrackSpeedLimit>()
        var next = 0
        var start = cuts[0]
        for (idx in 1 until cuts.size) {
            val end = cuts[idx]
            if (end <= start) continue
            while (next < kept.size && kept[next].start <= start) {
                active += kept[next]
                next += 1
            }
            active.removeAll { it.end <= start }
            val speed = active.minOfOrNull { it.speed }
            if (speed != null) {
                val last = merged.lastOrNull()
                if (last != null && last.end == start && last.speed == speed) {
                    merged[merged.lastIndex] = TrackSpeedLimit(start = last.start, end = end, speed = speed)
                } else {
                    merged += TrackSpeedLimit(start = start, end = end, speed = speed)
                }
            }
            start = end
        }
        return merged
    }

    private fun scaledDown(vector: CurveSpeedPlanVector): Pair<CurveSpeedPlanVector, Long> {
        var dx = vector.dx
        var dy = vector.dy
        var shift = 0L
        val limit = 1L shl 24
        while (exactAbs(dx) > limit || exactAbs(dy) > limit) {
            dx /= 2L
            dy /= 2L
            shift += 1L
        }
        return CurveSpeedPlanVector(dx, dy) to shift
    }

    private fun exactAbs(value: Long): Long {
        if (value == Long.MIN_VALUE) throw ArithmeticException("long overflow")
        return if (value < 0L) -value else value
    }
}
