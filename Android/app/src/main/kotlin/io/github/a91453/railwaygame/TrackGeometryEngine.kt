package io.github.a91453.railwaygame

/*
 * Decision 2166 (Android port of ARCHITECTURE decisions 29 and 30): the
 * centre line of a track edge, `Sources/GameCore/Geometry/TrackGeometry.swift`,
 * rule for rule and whole. An edge is shaped in plan by its curve between its
 * two end nodes and in height by its profile; the sampled centre line, the
 * length, the height and grade along it and where a distance along it lies
 * are derived from those integers by fixed rules, never saved.
 *
 * It stands on the ports there already are: [WorldCoordinate] and its plan
 * points and vectors and [TrackProfile] (decision 2148), the curve
 * [TrackClearanceCurve] (decision 2141) and [InterlockingDirection] (iOS
 * `TrackEdgeDirection`). The clearance and fouling rules of decision 2141
 * keep the part of this they were ported with (`TrackClearanceGeometry`);
 * the tests hold the two to the same answers.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game. Where Swift stops on a precondition this throws
 * [IllegalArgumentException].
 */

/** The JSON of a track's curve (iOS `TrackCurve`'s `Codable`), for the shared [TrackClearanceCurve]. */
internal object TrackGeometryCurves {
    /** `{"straight": {}}` or `{"cubic": {"control1", "control2"}}`. */
    fun toJson(curve: TrackClearanceCurve): JsonValue = when (curve) {
        TrackClearanceCurve.Straight -> MultiRegionJson.obj("straight" to MultiRegionJson.obj())
        is TrackClearanceCurve.Cubic -> MultiRegionJson.obj(
            "cubic" to MultiRegionJson.obj(
                "control1" to WorldCoordPlanPoints.toJson(curve.control1),
                "control2" to WorldCoordPlanPoints.toJson(curve.control2),
            ),
        )
    }

    /**
     * Reads exactly one of the two keys; as in Swift, a key that is neither is
     * passed over. Whether the curve makes an edge is checked with its end
     * nodes ([TrackGeometry.of]).
     */
    fun fromJson(json: JsonValue): TrackClearanceCurve {
        val members = MultiRegionJsonObject(json)
        val key = members.keys.singleOrNull { it == "straight" || it == "cubic" }
            ?: throw MultiRegionDecodingException("A curve is exactly one of straight or cubic.")
        val inner = MultiRegionJsonObject(members.value(key))
        if (key == "straight") return TrackClearanceCurve.Straight
        return TrackClearanceCurve.Cubic(
            WorldCoordPlanPoints.fromJson(inner.value("control1")),
            WorldCoordPlanPoints.fromJson(inner.value("control2")),
        )
    }

    fun fromJson(text: String): TrackClearanceCurve = fromJson(MultiRegionJson.parse(text))
}

/** A point on the track and the way the track runs there (iOS `TrackLocation`). */
internal data class TrackLocation(
    val position: WorldCoordinate,
    /** The way along the track, seen from above, not normalised. */
    val direction: WorldCoordPlanVector,
    /** The grade along [direction]: positive when the track climbs that way. */
    val grade: TrackProfileGrade = TrackProfileGrade.LEVEL,
)

/** A stretch of a centre line: its points, and the distance along the edge to each. */
internal data class TrackGeometryStretch(val points: List<WorldCoordinate>, val distances: List<Long>)

/**
 * The centre line of an edge (iOS `TrackGeometry`), made by [of]: sampled
 * points from its `from` node to its `to` node, with the distance along the
 * line to each, and its height along the line.
 */
@ConsistentCopyVisibility
internal data class TrackGeometry private constructor(
    /** The `from` node first, the `to` node last, no two neighbours equal in plan; each at the profile's height there. */
    val points: List<WorldCoordinate>,
    /** The distance along the line to each point: 0 first, the edge's length last, strictly increasing. */
    val distances: List<Long>,
    /** The way the track leaves the `from` node, along the edge. */
    val startDirection: WorldCoordPlanVector,
    /** The way the track leaves the `to` node, back along the edge. */
    val endDirection: WorldCoordPlanVector,
    val startHeight: Long,
    val endHeight: Long,
    val profile: TrackProfile,
) {
    /** The length of the edge, measured in plan: the distance a train travels along it. */
    val length: Long get() = distances.last()

    /**
     * Where the point [distance] along the edge from its `from` node lies, and
     * the way the edge runs there, `from` toward `to`; `0 <= distance <= length`.
     *
     * Between two samples the point is interpolated along the piece, rounded,
     * halves up; its height and grade are the profile's own there. At a sample
     * the way is that of the piece after it (at the `to` node, the last piece).
     */
    fun location(distance: Long): TrackLocation {
        require(distance in 0..length) { "location needs a distance along the edge" }
        var low = 0
        var high = distances.size - 2
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (distances[middle] <= distance) low = middle else high = middle - 1
        }
        val a = points[low]
        val b = points[low + 1]
        val piece = distances[low + 1] - distances[low]
        val along = distance - distances[low]
        val position = WorldCoordinate(
            x = a.x + FixedPoint.roundedDivision((b.x - a.x) * along, piece),
            y = a.y + FixedPoint.roundedDivision((b.y - a.y) * along, piece),
            z = height(distance),
        )
        return TrackLocation(position, WorldCoordPlanPoints.vector(b.plan, from = a.plan), grade(distance))
    }

    /**
     * Where the point [distance] along a traversal of the edge lies, and the
     * way a train on it faces: measured from the `from` node going forward,
     * from the `to` node going backward.
     */
    fun location(distance: Long, going: InterlockingDirection): TrackLocation = when (going) {
        InterlockingDirection.FORWARD -> location(distance)
        InterlockingDirection.BACKWARD -> {
            val location = location(Math.subtractExact(length, distance))
            TrackLocation(location.position, location.direction.reversed, location.grade.reversed)
        }
    }

    /** The height of the track [distance] along the edge, rounded, halves up; it never turns back between the ends. */
    fun height(distance: Long): Long {
        require(distance in 0..length) { "height needs a distance along the edge" }
        return height(distance, length, startHeight, endHeight, profile)
    }

    /**
     * The grade of the track [distance] along the edge, toward its `to` node:
     * the exact slope of [height]'s rule there. Level at an end with a
     * transition.
     */
    fun grade(distance: Long): TrackProfileGrade {
        require(distance in 0..length) { "grade needs a distance along the edge" }
        val rise = endHeight - startHeight
        if (rise == 0L) return TrackProfileGrade.LEVEL
        val t0 = profile.startTransition
        val t1 = profile.endTransition
        if (distance < t0) return TrackProfileGrade(2 * rise * distance, t0 * steady)
        if (distance > length - t1) return TrackProfileGrade(2 * rise * (length - distance), t1 * steady)
        return TrackProfileGrade(2 * rise, steady)
    }

    /** The steepest grade anywhere on the edge, toward its `to` node: the steady grade between the transitions. */
    val steepestGrade: TrackProfileGrade
        get() {
            val rise = endHeight - startHeight
            return if (rise == 0L) TrackProfileGrade.LEVEL else TrackProfileGrade(2 * rise, steady)
        }

    /**
     * The profile's stretches from the `from` node to the `to` node: one level
     * stretch for a level edge; otherwise the first transition, the steady
     * climb or fall and the last transition, each where there is one.
     */
    val segments: List<TrackProfileSegment>
        get() {
            val rise = endHeight - startHeight
            if (rise == 0L) return listOf(TrackProfileSegment(TrackProfileSegment.Kind.LEVEL, 0, length))
            val steadyStart = profile.startTransition
            val steadyEnd = length - profile.endTransition
            return buildList {
                if (steadyStart > 0) add(TrackProfileSegment(TrackProfileSegment.Kind.TRANSITION, 0, steadyStart))
                if (steadyEnd > steadyStart) {
                    val kind = if (rise > 0) TrackProfileSegment.Kind.UP else TrackProfileSegment.Kind.DOWN
                    add(TrackProfileSegment(kind, steadyStart, steadyEnd))
                }
                if (steadyEnd < length) add(TrackProfileSegment(TrackProfileSegment.Kind.TRANSITION, steadyEnd, length))
            }
        }

    /** Twice the length less the transitions: at least the length, so positive. */
    private val steady: Long get() = steady(length, profile)

    /**
     * The centre line from [start] to [end] along the edge: the point at
     * [start], every sample strictly between and the point at [end], leaving
     * out a point that falls on the one before it in plan, so that no piece is
     * without length, which the clearance rules divide by;
     * `0 <= start < end <= length`.
     */
    fun stretch(start: Long, end: Long): TrackGeometryStretch {
        require(start in 0..<end && end <= length) { "stretch needs a stretch of the edge" }
        val points = mutableListOf(location(start).position)
        val distances = mutableListOf(start)
        fun add(point: WorldCoordinate, distance: Long) {
            if (point.plan != points.last().plan) {
                points += point
                distances += distance
            }
        }
        for ((index, distance) in this.distances.withIndex()) {
            if (distance > start && distance < end) add(this.points[index], distance)
        }
        add(location(end).position, end)
        return TrackGeometryStretch(points, distances)
    }

    /**
     * The points of [stretch], for renderers, a platform or part of an edge
     * (iOS `points(from:to:)`): always two or more, the two of a stretch too
     * short to tell its ends apart being in one place in plan (decision 2183).
     */
    fun points(start: Long, end: Long): List<WorldCoordinate> {
        val points = stretch(start, end).points
        return if (points.size > 1) points else points + location(end).position
    }

    companion object {
        /**
         * A curve is sampled into the fewest pieces, a power of two between
         * these bounds, that keeps each piece of its control polygon at most
         * [SAMPLE_SPACING] long.
         */
        const val MINIMUM_SAMPLES: Long = 8
        const val MAXIMUM_SAMPLES: Long = 1_024
        const val SAMPLE_SPACING: Long = 64

        /** The largest rise and length a sloping edge may have, so the height rules never overflow. */
        const val MAXIMUM_RISE: Long = 1L shl 13
        const val MAXIMUM_SLOPING_LENGTH: Long = 1L shl 24

        /**
         * The centre line of an edge from [start] to [end] shaped by [curve] in
         * plan and by [profile] in height, or `null` if a train cannot run
         * along it: a point beyond [WorldCoordinate.LIMIT], both ends at one
         * place in plan, a control point on its end, a sampled line that
         * doubles back on itself (two pieces at 90° or more), or a profile that
         * does not fit (a negative transition, transitions longer together than
         * the edge or on a level edge, a sloping edge too high or too long).
         */
        fun of(
            start: WorldCoordinate,
            end: WorldCoordinate,
            curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
            profile: TrackProfile = TrackProfile.UNIFORM,
        ): TrackGeometry? {
            if (!start.isWithinLimits || !end.isWithinLimits || start.plan == end.plan) return null
            val p0 = start.plan
            val p3 = end.plan
            val plan: List<CatalogPlanPoint>
            val startDirection: WorldCoordPlanVector
            val endDirection: WorldCoordPlanVector
            when (curve) {
                TrackClearanceCurve.Straight -> {
                    plan = listOf(p0, p3)
                    startDirection = WorldCoordPlanPoints.vector(p3, from = p0)
                    endDirection = WorldCoordPlanPoints.vector(p0, from = p3)
                }
                is TrackClearanceCurve.Cubic -> {
                    val (c1, c2) = curve
                    if (!WorldCoordPlanPoints.isWithinLimits(c1) || !WorldCoordPlanPoints.isWithinLimits(c2) || c1 == p0 || c2 == p3) return null
                    plan = samples(p0, c1, c2, p3)
                    startDirection = WorldCoordPlanPoints.vector(c1, from = p0)
                    endDirection = WorldCoordPlanPoints.vector(c2, from = p3)
                }
            }
            val distances = ArrayList<Long>(plan.size)
            distances += 0L
            var before: WorldCoordPlanVector? = null
            for (index in 1..plan.lastIndex) {
                val piece = WorldCoordPlanPoints.vector(plan[index], from = plan[index - 1])
                if (before != null && piece.dot(before) <= 0) return null
                distances += distances[index - 1] + piece.length
                before = piece
            }
            val length = distances.last()
            val rise = end.z - start.z
            val t0 = profile.startTransition
            val t1 = profile.endTransition
            if (t0 < 0 || t1 < 0 || t0 > length || t1 > length - t0) return null
            if (rise == 0L) {
                if (t0 != 0L || t1 != 0L) return null
            } else if (Math.abs(rise) > MAXIMUM_RISE || length > MAXIMUM_SLOPING_LENGTH) {
                return null
            }
            val points = plan.mapIndexed { index, point ->
                WorldCoordinate(point.x, point.y, height(distances[index], length, start.z, end.z, profile))
            }
            return TrackGeometry(points, distances, startDirection, endDirection, start.z, end.z, profile)
        }

        /**
         * The sampled points of a cubic curve, repeated neighbours dropped:
         * at `t = i / N` the exact weighted sum over `N³`, rounded, halves up.
         * Every point is within the limit and `N³ <= 2^30`, so a sum is at most
         * 2^59 in magnitude.
         */
        private fun samples(p0: CatalogPlanPoint, c1: CatalogPlanPoint, c2: CatalogPlanPoint, p3: CatalogPlanPoint): List<CatalogPlanPoint> {
            val polygon = WorldCoordPlanPoints.vector(c1, from = p0).length +
                WorldCoordPlanPoints.vector(c2, from = c1).length + WorldCoordPlanPoints.vector(p3, from = c2).length
            var count = MINIMUM_SAMPLES
            var shift = 9 // 3 * log2(count)
            while (count < MAXIMUM_SAMPLES && count * SAMPLE_SPACING < polygon) {
                count *= 2
                shift += 3
            }
            val points = ArrayList<CatalogPlanPoint>(count.toInt() + 1)
            points += p0
            for (step in 1..count) {
                val rest = count - step
                val w0 = rest * rest * rest
                val w1 = 3 * rest * rest * step
                val w2 = 3 * rest * step * step
                val w3 = step * step * step
                val point = CatalogPlanPoint(
                    FixedPoint.roundedShift(w0 * p0.x + w1 * c1.x + w2 * c2.x + w3 * p3.x, shift),
                    FixedPoint.roundedShift(w0 * p0.y + w1 * c1.y + w2 * c2.y + w3 * p3.y, shift),
                )
                if (point != points.last()) points += point
            }
            return points
        }

        private fun steady(length: Long, profile: TrackProfile): Long = 2 * length - profile.startTransition - profile.endTransition

        /**
         * The height [distance] along an edge [length] long from height [start]
         * to height [end] with [profile], which fit. With `R` the rise, `L` the
         * length, `T0` and `T1` the transitions and `D = 2L - T0 - T1`, above
         * the start: `R·s² / (T0·D)` in the first transition, `R·(2s − T0) / D`
         * between them, `R·(T1·D − (L − s)²) / (T1·D)` in the last. Every
         * product stays within 2^62.
         */
        private fun height(distance: Long, length: Long, start: Long, end: Long, profile: TrackProfile): Long {
            val rise = end - start
            if (rise == 0L) return start
            val t0 = profile.startTransition
            val t1 = profile.endTransition
            val steady = steady(length, profile)
            if (distance < t0) return start + FixedPoint.roundedDivision(rise * distance * distance, t0 * steady)
            if (distance > length - t1) {
                val back = length - distance
                return start + FixedPoint.roundedDivision(rise * (t1 * steady - back * back), t1 * steady)
            }
            return start + FixedPoint.roundedDivision(rise * (2 * distance - t0), steady)
        }
    }
}
