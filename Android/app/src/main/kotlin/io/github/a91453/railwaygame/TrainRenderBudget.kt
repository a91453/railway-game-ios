package io.github.a91453.railwaygame

import kotlin.math.cos

/**
 * Decision 1421: which trains the 3D map draws when there are more on the
 * track than it draws at once, and how many train models it keeps. Plain
 * Kotlin, so the choice is tested without a device.
 */

/** How many trains the 3D map draws in one frame. */
internal const val MAX_DRAWN_TRAINS = 96

/** How many train models the 3D map keeps at most, of every kind together. */
internal const val MAX_POOLED_TRAIN_MODELS = 128

/** Train models are made this many at a time, as trains come to need them. */
internal const val TRAIN_MODEL_POOL_STEP = 8

/** At most this many train models are made in one frame, so no frame stalls making them all. */
internal const val TRAIN_MODELS_MADE_PER_FRAME = 16

/** The longest train, 16 cars of 25 m, and what stands out of a car: a head this far out of range may trail one inside. */
internal const val TRAIN_RANGE_MARGIN_METRES = 500f

/**
 * Decision 1883: how far from the point the camera looks at a train's head may
 * be and still be drawn, for a camera [distance] metres from that point and
 * [pitchDeg] above it. From the eye it is iOS's far plane (`Map3DCamera.depthRange`,
 * six times the distance and 4,000 m), and never nearer than where the land has
 * faded into the horizon ([Map3DShaderContract.HORIZON_FADE_OUTER]), so no train
 * goes missing on land still seen. The eye's own distance along the ground and
 * [TRAIN_RANGE_MARGIN_METRES] are added, as rows are measured from that point.
 */
internal fun trainDrawRangeMetres(distance: Double, pitchDeg: Double): Float {
    val fromEye = maxOf(distance * 6.0 + 4_000.0, Map3DShaderContract.HORIZON_FADE_OUTER.toDouble())
    val eyeToFocus = distance * cos(Math.toRadians(pitchDeg))
    return (fromEye + eyeToFocus + TRAIN_RANGE_MARGIN_METRES).toFloat()
}

/**
 * The train models the 3D map has. Decision 1719: [INTERCITY] (the TRA
 * EMU3000) joined the two Airport MRT trains; which one a train is drawn
 * with is [TrainVariantResolver]'s answer from its line, not its number.
 */
internal enum class TrainModelVariant { EXPRESS, COMMUTER, INTERCITY }

/**
 * Picks the rows of [GameCoreNative.trains3d] to draw, at most [maxDrawn].
 * While every train fits, all of them, in their rows' order. With more, the
 * followed train first (it is never left out), then the trains nearest the
 * point the camera looks at, nearest first; trains equally far keep their
 * rows' order. Decision 1883: a train farther than the range asked for is not
 * picked at all, but for the followed one. It keeps its arrays between frames,
 * so a frame allocates nothing once they are large enough.
 */
internal class TrainRenderBudget(val maxDrawn: Int = MAX_DRAWN_TRAINS) {
    init {
        require(maxDrawn > 0) { "maxDrawn must be positive" }
    }

    private val rows = IntArray(maxDrawn)
    private var keys = LongArray(0)

    /** How many rows the last [select] picked. */
    var count: Int = 0
        private set

    /** The row drawn [place]th by the last [select], 0 until [count]. */
    fun rowAt(place: Int): Int {
        require(place in 0 until count) { "place $place of $count" }
        return rows[place]
    }

    /**
     * Picks among the first [trainRows] of [trains3d]. [followedRow] is the
     * followed train's row, -1 for none; ([focusX], [focusZ]) is where the
     * camera looks, in scene metres; [maxDistanceMetres] is how far from there
     * a train is still drawn (all of them unless given). Gives how many rows
     * it picked.
     */
    fun select(
        trains3d: FloatArray,
        trainRows: Int,
        followedRow: Int,
        focusX: Float,
        focusZ: Float,
        maxDistanceMetres: Float = Float.POSITIVE_INFINITY,
    ): Int {
        val stride = GameCoreNative.TRAIN_3D_STRIDE
        val total = minOf(trainRows, trains3d.size / stride).coerceAtLeast(0)
        val limited = maxDistanceMetres < Float.POSITIVE_INFINITY
        val reach = maxDistanceMetres.coerceAtLeast(0f)
        val reachSquared = reach * reach
        if (keys.size < total) keys = LongArray(total + total / 2)
        var kept = 0
        for (row in 0 until total) {
            if (row == followedRow) {
                keys[kept++] = FOLLOWED_KEY or row.toLong()
                continue
            }
            val base = row * stride
            val dx = trains3d[base + 1] - focusX
            val dz = trains3d[base + 3] - focusZ
            val squared = dx * dx + dz * dz
            // Within the range, or no range: a position that is not a number is in no range.
            if (limited && !(squared <= reachSquared)) continue
            keys[kept++] = (distanceBits(squared).toLong() shl 32) or row.toLong()
        }
        // Distance in the high half, row in the low: nearest first, rows in order among equals.
        // While all of them fit they stay in their rows' order.
        if (kept > maxDrawn) java.util.Arrays.sort(keys, 0, kept)
        count = minOf(kept, maxDrawn)
        for (place in 0 until count) rows[place] = (keys[place] and ROW_MASK).toInt()
        return count
    }

    private companion object {
        const val ROW_MASK = 0xFFFF_FFFFL
        /** Below every distance: the followed train sorts first. */
        const val FOLLOWED_KEY = -1L shl 32

        /**
         * A squared distance as bits that sort as the distance does: those of
         * a float that is not negative already do. A position that is not a
         * number sorts after every real one.
         */
        fun distanceBits(squared: Float): Int = when {
            squared.isNaN() -> Int.MAX_VALUE
            squared <= 0f -> 0
            else -> squared.toRawBits()
        }
    }
}

/**
 * How many models of each kind to keep, when this frame draws [needed] of
 * each and [pooled] are made already. A kind grows to what it needs, rounded
 * up to [step] so models are not made one a frame; none is made before a
 * train needs it. Models are given back only when all kinds together would
 * pass [maxPooled], and then only ones no train uses this frame, from the
 * kind with the most to spare first.
 *
 * No more than [maxNew] models are made in one call (one frame), shared out
 * a model at a time among the kinds that want more; the next frames make the
 * rest. Unless [maxNew] holds it back, the answer never keeps fewer of a
 * kind than [needed], and it never gives back a model a train uses.
 */
internal fun pooledModelTargets(
    pooled: IntArray,
    needed: IntArray,
    maxPooled: Int = MAX_POOLED_TRAIN_MODELS,
    step: Int = TRAIN_MODEL_POOL_STEP,
    maxNew: Int = Int.MAX_VALUE,
): IntArray {
    require(pooled.size == needed.size) { "one count for each kind" }
    require(step > 0) { "step must be positive" }
    require(maxNew >= 0) { "maxNew must not be negative" }
    val targets = IntArray(needed.size) { kind ->
        val want = needed[kind].coerceAtLeast(0)
        maxOf(pooled[kind].coerceAtLeast(0), (want + step - 1) / step * step)
    }
    var excess = targets.sum() - maxPooled
    while (excess > 0) {
        var most = -1
        var spare = 0
        for (kind in targets.indices) {
            val unused = targets[kind] - needed[kind].coerceAtLeast(0)
            if (unused > spare) {
                spare = unused
                most = kind
            }
        }
        if (most < 0) break
        val given = minOf(spare, excess)
        targets[most] -= given
        excess -= given
    }
    var wanted = 0L
    for (kind in targets.indices) wanted += maxOf(0, targets[kind] - pooled[kind].coerceAtLeast(0))
    if (wanted <= maxNew) return targets
    // Too many to make at once: what is there now (less what is given back), and
    // [maxNew] more, one for each kind in turn.
    val paced = IntArray(targets.size) { kind -> minOf(pooled[kind].coerceAtLeast(0), targets[kind]) }
    var left = maxNew
    while (left > 0) {
        for (kind in paced.indices) {
            if (left > 0 && paced[kind] < targets[kind]) {
                paced[kind] += 1
                left -= 1
            }
        }
    }
    return paced
}
