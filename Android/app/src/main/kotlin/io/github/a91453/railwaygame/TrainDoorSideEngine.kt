package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2495 (Android 1:1 port of `Sources/GamePresentation/TrainDoorSideEngine.swift`,
 * extracted from decision 1325's `Sources/GamePresentation/Map3DTrainDoors.swift`, Swift 6.4.4):
 * pure 3D geometry engine that resolves which side(s) of a stopped car face a platform
 * (`LEFT`, `RIGHT`, both for Spanish-solution dual platforms, or empty).
 *
 * Shared single source of truth for 3D door animation and future cab door-side announcements.
 * Pure Kotlin: zero `android.*` / `androidx.*` imports, zero non-null assertions, zero extra
 * dependencies. Uses the exact same IEEE-754 Float32 operation order as Swift; change Swift first
 * (`TrainDoorSideEngineTest` locks `TrainDoorSideEngine.swift` by raw and bare SHA-256 and verifies
 * `Map3DTrainDoors.swift` delegation + cross-platform fixed-seed golden parity).
 *
 * Coordinate-system audit (iOS Metal vs Android Filament):
 * - Scene space on BOTH platforms is identical right-handed metres: `+x` east, `+y` up, `+z` south.
 * - Track transverse vector `across = (-span.z, 0, span.x) / |level|` points to the RIGHT of the
 *   platform polyline's direction (`line[i] -> line[i+1]`), so `offset > 0` lies to the right of
 *   the polyline and `offset < 0` lies to its left (identical to `Map3DMesh.acrossDirections` and
 *   `QuadSceneLayoutEngine.Vec3.horizontalRight`).
 * - Car-local axes differ between renderers:
 *   - iOS Metal (`Map3DTrains.instance`): `+x` forward, `+y` LEFT (column 1, `t[4..6]`), `+z` up.
 *   - Android Filament (`AndroidScene3DPack.trainEntry`, `CarPose3DPlacement.writeCarPoseTransform`,
 *     `UnboughtRealTrainsBridge.buildFilamentCarMatrix`, `FilamentMap3D.placeConsist`):
 *     `+x` forward, `+y` UP (column 1, `t[4..6]`), `+z` RIGHT (column 2, `t[8..10]`).
 *   Therefore, from a Filament 4×4 column-major car matrix, the car's world-space LEFT vector is
 *   the negated column 2: `(-t[8], -t[9], -t[10])` — matching iOS column 1 `(t[4], t[5], t[6])`
 *   even under 180° model flip and track cant (`lean`).
 */

/** One side of a train car where passenger doors can open (`Map3DTrainDoors.Sides` bit positions). */
enum class TrainDoorSide(val rawBit: Int) {
    /** Physical left side of the car as oriented by its transform (`+left`). */
    LEFT(1),

    /** Physical right side of the car as oriented by its transform (`-left`). */
    RIGHT(2),
}

/**
 * Bitmask set of door sides that open at a stop, matching Swift's
 * `Map3DTrainDoors.Sides: OptionSet` (`rawValue`: `0` = none, `1` = left, `2` = right, `3` = both).
 */
data class TrainDoorSides(val rawValue: Int) {
    val isEmpty: Boolean get() = rawValue == 0

    val hasLeft: Boolean get() = (rawValue and TrainDoorSide.LEFT.rawBit) != 0

    val hasRight: Boolean get() = (rawValue and TrainDoorSide.RIGHT.rawBit) != 0

    /** True when both sides open (Spanish-solution dual platforms). */
    val isBoth: Boolean get() = hasLeft && hasRight

    operator fun contains(side: TrainDoorSide): Boolean = (rawValue and side.rawBit) != 0

    fun union(other: TrainDoorSides): TrainDoorSides = TrainDoorSides(rawValue or other.rawValue)

    fun with(side: TrainDoorSide): TrainDoorSides = TrainDoorSides(rawValue or side.rawBit)

    /** Returns the contained sides in deterministic order (`LEFT`, then `RIGHT`). */
    fun toSet(): Set<TrainDoorSide> = when {
        hasLeft && hasRight -> setOf(TrainDoorSide.LEFT, TrainDoorSide.RIGHT)
        hasLeft -> setOf(TrainDoorSide.LEFT)
        hasRight -> setOf(TrainDoorSide.RIGHT)
        else -> emptySet()
    }

    companion object {
        val NONE = TrainDoorSides(0)
        val LEFT = TrainDoorSides(TrainDoorSide.LEFT.rawBit)
        val RIGHT = TrainDoorSides(TrainDoorSide.RIGHT.rawBit)
        val BOTH = TrainDoorSides(TrainDoorSide.LEFT.rawBit or TrainDoorSide.RIGHT.rawBit)

        fun of(vararg sides: TrainDoorSide): TrainDoorSides {
            var mask = 0
            for (side in sides) mask = mask or side.rawBit
            return TrainDoorSides(mask)
        }

        fun of(sides: Iterable<TrainDoorSide>): TrainDoorSides {
            var mask = 0
            for (side in sides) mask = mask or side.rawBit
            return TrainDoorSides(mask)
        }
    }
}

/**
 * A point or vector in 3D scene space in metres (`+x` east, `+y` up, `+z` south),
 * mirroring Swift's `Map3DPoint` operation for operation.
 */
data class ScenePoint3D(val x: Float, val y: Float, val z: Float) {
    val isFinite: Boolean get() = x.isFinite() && y.isFinite() && z.isFinite()

    operator fun plus(other: ScenePoint3D): ScenePoint3D =
        ScenePoint3D(x + other.x, y + other.y, z + other.z)

    operator fun minus(other: ScenePoint3D): ScenePoint3D =
        ScenePoint3D(x - other.x, y - other.y, z - other.z)

    operator fun times(scale: Float): ScenePoint3D =
        ScenePoint3D(x * scale, y * scale, z * scale)

    operator fun unaryMinus(): ScenePoint3D =
        ScenePoint3D(-x, -y, -z)

    fun dot(other: ScenePoint3D): Float =
        x * other.x + y * other.y + z * other.z

    fun cross(other: ScenePoint3D): ScenePoint3D =
        ScenePoint3D(
            y * other.z - z * other.y,
            z * other.x - x * other.z,
            x * other.y - y * other.x,
        )

    val length: Float get() = StrictMath.sqrt(dot(this).toDouble()).toFloat()

    /** The unit vector in the same direction, or `null` when degenerate or non-finite. */
    val normalized: ScenePoint3D?
        get() {
            val size = length
            return if (size > 0f && size.isFinite()) this * (1f / size) else null
        }

    companion object {
        val ZERO = ScenePoint3D(0f, 0f, 0f)
        val UP = ScenePoint3D(0f, 1f, 0f)
    }
}

/**
 * Pure geometry of one platform face, mirroring Swift's `TrainDoorSideEngine.PlatformGuideGeometry`
 * and `Map3DScene.PlatformGuide`: the track's rail-height centreline polyline in scene metres and
 * the signed transverse offset (`> 0` to the right of `line`'s direction `across = (-dz, 0, dx) / |level|`,
 * `< 0` to the left).
 */
data class PlatformGuideGeometry(
    val line: List<ScenePoint3D>,
    val offset: Float,
)

/**
 * Decision 2495: pure 3D train door opening side engine (1:1 port of
 * `Sources/GamePresentation/TrainDoorSideEngine.swift`).
 */
object TrainDoorSideEngine {
    /** Maximum horizontal distance from car centre to platform rail centreline, metres (strictly `< 2.5`). */
    const val MAX_HORIZONTAL_DISTANCE_METRES: Float = 2.5f

    /** Maximum vertical difference between car and platform rail height, metres (strictly `< 1.5`). */
    const val MAX_VERTICAL_DIFFERENCE_METRES: Float = 1.5f

    /** Minimum alignment `abs(across · left)` between platform transverse axis and car left vector (`> 0.8`). */
    const val MIN_ACROSS_DOT_LEFT: Float = 0.8f

    /** Minimum lateral distance from car centre to platform edge, metres (strictly `> 0.3`). */
    const val MIN_LATERAL_METRES: Float = 0.3f

    /** Maximum lateral distance from car centre to platform edge, metres (strictly `< 8.0`). */
    const val MAX_LATERAL_METRES: Float = 8.0f

    private fun least(x: Float, y: Float): Float = if (y < x) y else x

    private fun most(x: Float, y: Float): Float = if (y >= x) y else x

    private fun sqrtf(x: Float): Float = StrictMath.sqrt(x.toDouble()).toFloat()

    /**
     * Extracts the car's world-space left vector from column 1 (`t[4..6]`) of an iOS Metal
     * 4×4 column-major car transform (`Map3DTrains.instance`).
     * Returns `null` when [transform] has fewer than 7 elements or any component is non-finite.
     */
    fun leftVectorFromSwiftTransform(transform: FloatArray): ScenePoint3D? {
        if (transform.size < 7) return null
        val left = ScenePoint3D(transform[4], transform[5], transform[6])
        return if (left.isFinite) left else null
    }

    /**
     * Extracts the car's world-space left vector from an Android Filament 4×4 column-major car
     * transform (`writeCarPoseTransform`, `buildFilamentCarMatrix`, `placeConsist`).
     *
     * Because Android train meshes are converted via `(v.x, v.z, -v.y)` (`AndroidScene3DPack.trainEntry`),
     * column 1 (`t[4..6]`) is car UP and column 2 (`t[8..10]`) is car RIGHT (`-left`). Negating
     * column 2 gives the exact world-space left vector matching iOS column 1, including under
     * 180° model flip and curved-track cant.
     *
     * Returns `null` when [filamentTransform] has fewer than 11 elements or any component is non-finite.
     */
    fun leftVectorFromFilamentTransform(filamentTransform: FloatArray): ScenePoint3D? {
        if (filamentTransform.size < 11) return null
        val left = ScenePoint3D(-filamentTransform[8], -filamentTransform[9], -filamentTransform[10])
        return if (left.isFinite) left else null
    }

    /**
     * Computes the horizontal unit left vector of a level car running from [back] to [front]
     * in scene metres (`+x` east, `+y` up, `+z` south), matching Swift's
     * `TrainDoorSideEngine.leftVector(from:to:)` and `Map3DTrains.instance`.
     */
    fun leftVectorFromEndpoints(back: ScenePoint3D, front: ScenePoint3D): ScenePoint3D {
        val forward = (front - back).normalized ?: ScenePoint3D(0f, 0f, -1f)
        return ScenePoint3D(forward.z, 0f, -forward.x).normalized ?: ScenePoint3D(-1f, 0f, 0f)
    }

    /**
     * Evaluates one platform guide's polyline and signed [offset] against a car at [base] whose
     * world-space left axis is [left]. Exact 1:1 port of Swift's `TrainDoorSideEngine.guideSide`.
     */
    fun guideSide(
        base: ScenePoint3D,
        left: ScenePoint3D,
        line: List<ScenePoint3D>,
        offset: Float,
    ): TrainDoorSide? {
        if (!base.isFinite || !left.isFinite || !offset.isFinite() || line.size < 2) return null
        // Project onto the closest stretch of this platform's track.
        // A platform across a parallel track or on another storey
        // must not open the doors on the far side.
        var best = MAX_HORIZONTAL_DISTANCE_METRES * MAX_HORIZONTAL_DISTANCE_METRES
        var lateral = 0f
        for (i in 0 until line.size - 1) {
            val a = line[i]
            val b = line[i + 1]
            if (!a.isFinite || !b.isFinite) continue
            val span = b - a
            val level = ScenePoint3D(span.x, 0f, span.z)
            val squared = level.dot(level)
            if (!(squared > 0f) || !squared.isFinite()) continue
            val fraction = least(1f, most(0f, (base - a).dot(level) / squared))
            val delta = a + span * fraction - base
            val distance = delta.x * delta.x + delta.z * delta.z
            if (!(distance < best) || !(abs(delta.y) < MAX_VERTICAL_DIFFERENCE_METRES)) continue
            val across = ScenePoint3D(-span.z, 0f, span.x) * (1f / sqrtf(squared))
            if (!(abs(across.dot(left)) > MIN_ACROSS_DOT_LEFT)) continue
            best = distance
            lateral = (delta + across * offset).dot(left)
        }
        if (abs(lateral) > MIN_LATERAL_METRES && abs(lateral) < MAX_LATERAL_METRES) {
            return if (lateral > 0f) TrainDoorSide.LEFT else TrainDoorSide.RIGHT
        }
        return null
    }

    /**
     * Resolves which door side(s) open for a car at [base] with world-space [left] vector against
     * [guides]. Exact 1:1 port of Swift's `TrainDoorSideEngine.sides(at:left:guides:)`.
     */
    fun sides(
        base: ScenePoint3D,
        left: ScenePoint3D,
        guides: List<PlatformGuideGeometry>,
    ): TrainDoorSides {
        if (!base.isFinite || !left.isFinite) return TrainDoorSides.NONE
        var mask = 0
        for (guide in guides) {
            val side = guideSide(base = base, left = left, line = guide.line, offset = guide.offset)
            if (side != null) mask = mask or side.rawBit
        }
        return TrainDoorSides(mask)
    }

    /**
     * Resolves which door side(s) open for a car at [base] with an iOS Metal 4×4 column-major
     * [transform] (`col1 = t[4..6]` is left), matching `Map3DTrainDoors.sides(at:transform:guides:)`.
     */
    fun sides(
        base: ScenePoint3D,
        transform: FloatArray,
        guides: List<PlatformGuideGeometry>,
    ): TrainDoorSides {
        val left = leftVectorFromSwiftTransform(transform) ?: return TrainDoorSides.NONE
        return sides(base = base, left = left, guides = guides)
    }

    /**
     * Resolves which door side(s) open for a car at [base] with an Android Filament 4×4
     * column-major [filamentTransform] (`-col2 = (-t[8], -t[9], -t[10])` is left).
     */
    fun sidesFromFilamentTransform(
        base: ScenePoint3D,
        filamentTransform: FloatArray,
        guides: List<PlatformGuideGeometry>,
    ): TrainDoorSides {
        val left = leftVectorFromFilamentTransform(filamentTransform) ?: return TrainDoorSides.NONE
        return sides(base = base, left = left, guides = guides)
    }

    /**
     * Resolves which door side(s) open for a level car at [base] running from [back] to [front].
     */
    fun sidesFromEndpoints(
        base: ScenePoint3D,
        back: ScenePoint3D,
        front: ScenePoint3D,
        guides: List<PlatformGuideGeometry>,
    ): TrainDoorSides {
        val left = leftVectorFromEndpoints(back = back, front = front)
        return sides(base = base, left = left, guides = guides)
    }
}
