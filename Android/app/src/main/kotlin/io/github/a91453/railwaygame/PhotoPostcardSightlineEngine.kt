package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.atan2f
import io.github.a91453.railwaygame.Map3DFollowEngine.cosf
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.logf
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.sinf
import java.text.Normalizer
import kotlin.math.abs

/**
 * Decision 2320: how to frame a landmark as a postcard does: how far and which way it stands, the
 * lens that fills a comfortable share of the picture with it, whether a train's window can see it,
 * and what stands in the way. The same as iOS's decision 2315
 * (`Sources/GamePresentation/PhotoPostcardSightline.swift`), sum by sum.
 *
 * Mathematics on values alone, in the 3D scene's metres and directions ([Point]): x east, y up,
 * z south. No screen reads it yet. Change iOS first: the tests lock its source.
 */
internal object PhotoPostcardSightlineEngine {
    /** What the picture is of. [of] makes one. */
    @ConsistentCopyVisibility
    data class Landmark private constructor(
        val id: String,
        /** The middle of its foot. */
        val foot: Point,
        val height: Float,
        /** How wide it looks, from the side it is seen from. */
        val width: Float,
    ) {
        /** What the picture is aimed at: halfway up. */
        val middle: Point get() = foot + Point(0f, height / 2f, 0f)

        companion object {
            /** A size that is no size (0, negative, not a number) is a metre. */
            fun of(id: String, foot: Point, height: Float, width: Float): Landmark = Landmark(
                id, foot,
                if (height.isFinite()) most(height, 1f) else 1f,
                if (width.isFinite()) most(width, 1f) else 1f,
            )
        }
    }

    enum class Place {
        /** A stretch of railway in the open. */
        TRACK,

        /** A stretch of railway underground. */
        UNDERGROUND_TRACK,

        /** The free camera, away from any train. */
        FREE,
    }

    /** Where the picture is taken from. */
    data class Viewpoint(val eye: Point, val place: Place)

    /** A box, its sides along the scene's axes, that may stand in the way. [of] makes one. */
    @ConsistentCopyVisibility
    data class Occluder private constructor(val id: String, val minimum: Point, val maximum: Point) {
        companion object {
            /** The box between any two opposite corners. */
            fun of(id: String, a: Point, b: Point): Occluder = Occluder(
                id,
                Point(least(a.x, b.x), least(a.y, b.y), least(a.z, b.z)),
                Point(most(a.x, b.x), most(a.y, b.y), most(a.z, b.z)),
            )
        }
    }

    /** How the picture can be taken. */
    enum class Mode(val rawValue: String) {
        /** From a train's window as it passes. */
        TRAIN_WINDOW("trainWindow"),

        /** Better with the free camera: too far, underground or off the railway. */
        FREE_CAMERA("freeCamera"),
    }

    /** Seen by someone facing the landmark. */
    enum class Side { LEFT, RIGHT }

    /** A step aside that clears the view. */
    data class Sidestep(
        val side: Side,
        /** How far round the landmark to go, degrees, as far from it as before. */
        val degrees: Float,
        /** Where that is. */
        val eye: Point,
    )

    data class Obstruction(
        /** The nearest box in the way. */
        val occluder: String,
        /** The shorter way round everything in the way; `null` when none is within [WIDEST_SIDESTEP]. */
        val sidestep: Sidestep?,
    )

    data class Plan(
        /** Metres on the ground to the landmark's middle. */
        val distance: Float,
        /** Which way it stands, degrees from north through east, 0 up to 360. */
        val bearing: Float,
        /** The focal length that fills [COMFORTABLE_SHARE] of the picture, millimetres, whether or not there is such a lens. */
        val idealFocalLength: Float,
        /** The lens nearest it. */
        val lens: PhotoLensPreset,
        /** How much of the picture the landmark fills with [lens], the fuller of its height and width; over 1 it is cut off. */
        val share: Float,
        val mode: Mode,
        /** `null` for a clear view. */
        val obstruction: Obstruction?,
    )

    /** How much of the picture a landmark comfortably fills. */
    const val COMFORTABLE_SHARE: Float = 0.6f

    /** The farthest a train's window shows a landmark well, metres. */
    const val WINDOW_REACH: Float = 1_000f

    /** The farthest round the landmark a sidestep goes, degrees. */
    const val WIDEST_SIDESTEP: Float = 60f

    /** How far past the edge of what is in the way it goes, degrees. */
    const val SIDESTEP_MARGIN: Float = 2f

    /** How near a landmark's side the camera stands at least, metres. */
    const val NEAREST_TO_SIDE: Float = 5f

    /** A picture's shape when the caller does not say: 3 wide for 2 tall. */
    const val DEFAULT_ASPECT: Float = 1.5f

    /** Full frame's height, millimetres. */
    private const val FRAME_HEIGHT: Float = 24f

    /** Names as Swift compares them: by code point, however an accent is written. */
    val nameOrder: Comparator<String> = Comparator { a, b ->
        if (a == b) 0 else compareCodePoints(composed(a), composed(b))
    }

    /** [name] with each accent in one piece, so equal names are equal strings. */
    fun composed(name: String): String =
        if (Normalizer.isNormalized(name, Normalizer.Form.NFC)) name else Normalizer.normalize(name, Normalizer.Form.NFC)

    private fun compareCodePoints(a: String, b: String): Int {
        var at = 0
        while (at < a.length && at < b.length) {
            val x = a.codePointAt(at)
            val y = b.codePointAt(at)
            if (x != y) return x.compareTo(y)
            at += Character.charCount(x)
        }
        return a.length.compareTo(b.length)
    }

    // region The plan

    /** How to take [landmark] from [viewpoint] on a picture [aspect] wide for 1 tall, with [occluders] standing about. */
    fun plan(
        landmark: Landmark,
        viewpoint: Viewpoint,
        aspect: Float = DEFAULT_ASPECT,
        occluders: List<Occluder> = emptyList(),
    ): Plan {
        val distance = distance(viewpoint.eye, landmark)
        val extent = extent(landmark, aspect)
        val ideal = COMFORTABLE_SHARE * FRAME_HEIGHT * most(distance, 1f) / extent
        val lens = nearestLens(ideal)
        return Plan(
            distance = distance,
            bearing = bearing(viewpoint.eye, landmark),
            idealFocalLength = ideal,
            lens = lens,
            share = lens.focalLength.toFloat() * extent / (FRAME_HEIGHT * most(distance, 1f)),
            mode = mode(distance, viewpoint.place),
            obstruction = obstruction(landmark, viewpoint.eye, occluders),
        )
    }

    /** Metres on the ground from [eye] to the landmark's middle. */
    fun distance(eye: Point, landmark: Landmark): Float =
        StrictMath.hypot((landmark.foot.x - eye.x).toDouble(), (landmark.foot.z - eye.z).toDouble()).toFloat()

    /** Which way the landmark stands from [eye], degrees from north through east, 0 up to 360; 0 from right over it. */
    fun bearing(eye: Point, landmark: Landmark): Float {
        val east = landmark.foot.x - eye.x
        val north = eye.z - landmark.foot.z
        if (east == 0f && north == 0f) return 0f
        val degrees = atan2f(east, north) * 180f / PI_FLOAT
        val turned = if (degrees < 0f) degrees + 360f else degrees
        return if (turned < 360f) turned else 0f // a hair west of north rounds up to 360
    }

    fun mode(distance: Float, place: Place): Mode =
        if (place == Place.TRACK && distance <= WINDOW_REACH) Mode.TRAIN_WINDOW else Mode.FREE_CAMERA

    // endregion

    // region The lens and the distance

    /**
     * The lens nearest [focalLength], by ratio as lenses are told apart (24 to 35 mm is as big a
     * change as 135 to 200); the widest or the longest beyond them.
     */
    fun nearestLens(focalLength: Float): PhotoLensPreset {
        val wanted = logf(most(focalLength, 1f))
        fun gap(lens: PhotoLensPreset): Float = abs(logf(lens.focalLength.toFloat()) - wanted)
        // Not `minBy`, which orders not-a-number: as Swift, only a lens really nearer takes the place.
        return PhotoLensPreset.entries.reduce { best, lens -> if (gap(lens) < gap(best)) lens else best }
    }

    /**
     * How far off [lens] fills [COMFORTABLE_SHARE] of the picture with [landmark], metres on the
     * ground from its middle; never nearer than [NEAREST_TO_SIDE] to its side.
     */
    fun distanceFor(lens: PhotoLensPreset, landmark: Landmark, aspect: Float = DEFAULT_ASPECT): Float = most(
        lens.focalLength.toFloat() * extent(landmark, aspect) / (FRAME_HEIGHT * COMFORTABLE_SHARE),
        landmark.width / 2f + NEAREST_TO_SIDE,
    )

    /** The height, metres, that fills as much of the picture as the landmark's height or its width, whichever fills more. */
    private fun extent(landmark: Landmark, aspect: Float): Float = most(landmark.height, landmark.width / most(aspect, 0.01f))

    // endregion

    // region What stands in the way

    /**
     * What hides the landmark's middle from [eye], and the way round it; `null` for a clear view. A
     * box behind the landmark, one lower than the line of sight and the landmark's own box hide nothing.
     */
    fun obstruction(landmark: Landmark, eye: Point, occluders: List<Occluder>): Obstruction? {
        val others = occluders.filter { nameOrder.compare(it.id, landmark.id) != 0 }
        val first = nearestInTheWay(landmark, eye, others) ?: return null
        val left = sidestep(Side.LEFT, landmark, eye, others)
        val right = sidestep(Side.RIGHT, landmark, eye, others)
        // The left where both are as far.
        val shorter = if (left != null && right != null) (if (right.degrees < left.degrees) right else left) else left ?: right
        return Obstruction(first.id, shorter)
    }

    /** The box the line of sight meets first (the smaller ID of two met at once), before it reaches the landmark's side. */
    private fun nearestInTheWay(landmark: Landmark, eye: Point, occluders: List<Occluder>): Occluder? {
        val reach = 1f - landmark.width / 2f / most(distance(eye, landmark), 1f)
        val line = landmark.middle - eye
        var nearest: Occluder? = null
        var nearestShare = 0f
        for (occluder in occluders) {
            val share = entry(line, eye, occluder) ?: continue
            if (!(share < reach)) continue
            val known = nearest
            if (known != null) {
                if (nearestShare < share) continue
                if (nearestShare == share && nameOrder.compare(known.id, occluder.id) <= 0) continue
            }
            nearest = occluder
            nearestShare = share
        }
        return nearest
    }

    /** How far along [line] from [eye] it goes into the box, as a share of the line; 0 from inside it, `null` when it misses it. */
    private fun entry(line: Point, eye: Point, box: Occluder): Float? {
        var enters = 0f
        var leaves = 1f
        for (axis in 0 until 3) {
            val start = part(eye, axis)
            val along = part(line, axis)
            val low = part(box.minimum, axis)
            val high = part(box.maximum, axis)
            if (along == 0f) {
                if (!(start > low && start < high)) return null
                continue
            }
            val a = (low - start) / along
            val b = (high - start) / along
            enters = most(enters, least(a, b))
            leaves = least(leaves, most(a, b))
        }
        // Along a face or past a corner hides nothing.
        return if (enters < leaves) enters else null
    }

    private fun part(point: Point, axis: Int): Float = when (axis) {
        0 -> point.x
        1 -> point.y
        else -> point.z
    }

    /**
     * Round the landmark to [side], past the edge of each box in the way in turn. Going one way, a
     * box once passed is never in the way again, so there are at most as many turns as boxes.
     */
    private fun sidestep(side: Side, landmark: Landmark, eye: Point, occluders: List<Occluder>): Sidestep? {
        val sign = if (side == Side.RIGHT) 1f else -1f
        val foot = landmark.foot
        // From the landmark: back to the eye, and to the right of whoever faces it.
        val back = Point(eye.x - foot.x, 0f, eye.z - foot.z)
        val right = Point(back.z, 0f, -back.x)
        fun stand(degrees: Float): Point {
            val turn = sign * degrees * PI_FLOAT / 180f
            val from = back * cosf(turn) + right * sinf(turn)
            return Point(foot.x + from.x, eye.y, foot.z + from.z)
        }
        var degrees = 0f
        repeat(occluders.size + 1) {
            val here = stand(degrees)
            val box = nearestInTheWay(landmark, here, occluders) ?: return Sidestep(side, degrees, here)
            // A box round the landmark's middle hides it from every side.
            if (box.minimum.x <= foot.x && foot.x <= box.maximum.x && box.minimum.z <= foot.z && foot.z <= box.maximum.z) return null
            var edge = degrees
            for (x in floatArrayOf(box.minimum.x, box.maximum.x)) {
                for (z in floatArrayOf(box.minimum.z, box.maximum.z)) {
                    val corner = Point(x - foot.x, 0f, z - foot.z)
                    edge = most(edge, sign * atan2f(corner.dot(right), corner.dot(back)) * 180f / PI_FLOAT)
                }
            }
            degrees = edge + SIDESTEP_MARGIN
            if (!(degrees <= WIDEST_SIDESTEP)) return null
        }
        return null
    }

    // endregion
}
