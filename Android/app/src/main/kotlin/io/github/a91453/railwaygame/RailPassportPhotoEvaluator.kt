package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.atan2f
import io.github.a91453.railwaygame.Map3DFollowEngine.atanf
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.rounded
import io.github.a91453.railwaygame.Map3DFollowEngine.tanf
import kotlin.math.abs
import kotlin.math.ceil
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2323: what a camera of the 3D map shows of the postcards' landmarks ([RailPassportLandmarks]):
 * what to do for a picture of one that counts, and which postcards a picture just taken is. The rules
 * are [RailPassportEngine.verdict]'s; this measures the camera's own picture for them, and brings them
 * the buildings and the ground in the way ([RailPassportOccluders]). The same as iOS's decision 2322
 * (`Sources/GamePresentation/RailPassportPhotoEvaluator.swift`), sum by sum.
 *
 * Pure, on values alone; the 3D map's photo mode asks it (decision 2325, [PhotoPostcards]). Change
 * iOS first: the tests hold it to its answers.
 */
internal object RailPassportPhotoEvaluator {
    /** The landmarks and what stands between them and the camera. */
    class Surroundings(
        val landmarks: List<Sight.Landmark>,
        /** The boxes that may hide a landmark from an eye. */
        val occluders: (eye: Point, landmark: Sight.Landmark) -> List<Sight.Occluder> = { _, _ -> emptyList() },
    )

    // region What the picture shows

    /** The steepest a postcard looks down, degrees below level: from farther over a landmark the picture is a map of its roof. */
    const val STEEPEST = 60f

    /** [landmark] in [camera]'s picture. */
    fun framing(landmark: Sight.Landmark, camera: Camera): PostcardShot.Framing {
        val eye = camera.eye
        val matrix = camera.viewProjection
        val tall = tanf(camera.fieldOfViewTall / 2f)
        val aspect = aspect(camera)
        val away = Sight.distance(eye, landmark)
        val middle = matrix.project(landmark.middle)
        val isDrawn = middle != null && abs(middle.x) <= 1f && abs(middle.y) <= 1f
        val isInPicture = -elevation(eye, landmark.middle, away) <= STEEPEST && (isDrawn || isFacing(landmark, camera))
        // Its foot and its top where the picture has them; from so near that they are behind the
        // camera, as from in front of it.
        val sight = (camera.target - eye).normalized ?: Point(0f, -1f, 0f)
        val depth = most((landmark.middle - eye).dot(sight), 1f)
        val top = matrix.project(top(landmark))
        val foot = matrix.project(landmark.foot)
        val height = if (top != null && foot != null) {
            hypotf((top.x - foot.x) * aspect, top.y - foot.y) / 2f
        } else {
            landmark.height / (2f * tall * most(away, 1f))
        }
        return PostcardShot.Framing(isInPicture, most(height, landmark.width / (2f * tall * aspect * depth)))
    }

    /** From right beside a landmark, whose middle is over the picture: whether the camera looks at some part of it. */
    private fun isFacing(landmark: Sight.Landmark, camera: Camera): Boolean {
        val eye = camera.eye
        val away = Sight.distance(eye, landmark)
        val look = elevation(camera)
        val halfWidth = landmark.width / 2f
        val beside = if (away > halfWidth) StrictMath.asin((halfWidth / away).toDouble()).toFloat() * 180f / PI_FLOAT else 180f
        if (!(abs(turn(camera, landmark)) <= beside)) return false
        return look >= elevation(eye, landmark.foot, away) && look <= elevation(eye, top(landmark), away)
    }

    private fun top(landmark: Sight.Landmark): Point = landmark.foot + Point(0f, landmark.height, 0f)

    private fun hypotf(x: Float, y: Float): Float = StrictMath.hypot(x.toDouble(), y.toDouble()).toFloat()

    private fun aspect(camera: Camera): Float = most(camera.viewport.width, 1f) / most(camera.viewport.height, 1f)

    /** How far up [point] is seen from [eye], [away] metres off on the ground, degrees. */
    private fun elevation(eye: Point, point: Point, away: Float): Float = atan2f(point.y - eye.y, most(away, 0.01f)) * 180f / PI_FLOAT

    /** How far up [camera] looks, degrees. */
    private fun elevation(camera: Camera): Float = camera.tilt * 180f / PI_FLOAT - 90f

    /** How far to turn [camera] to the right to face [landmark], degrees, −180 to 180. */
    private fun turn(camera: Camera, landmark: Sight.Landmark): Float {
        val off = Sight.bearing(camera.eye, landmark) - camera.heading * 180f / PI_FLOAT
        return StrictMath.IEEEremainder(off.toDouble(), 360.0).toFloat()
    }

    fun shot(landmark: Sight.Landmark, camera: Camera, place: Sight.Place, occluders: List<Sight.Occluder> = emptyList()): PostcardShot =
        PostcardShot(
            landmark, Sight.Viewpoint(camera.eye, place), camera.heading * 180f / PI_FLOAT,
            Sight.nearestLens(12f / tanf(camera.fieldOfViewTall / 2f)), aspect(camera), occluders, framing(landmark, camera),
        )

    /** The engine's verdict, asking what stands in the way only of a picture that is a postcard but for that. */
    fun verdict(landmark: Sight.Landmark, camera: Camera, place: Sight.Place, around: Surroundings): PostcardVerdict {
        fun verdict(boxes: List<Sight.Occluder>) = RailPassportEngine.verdict(shot(landmark, camera, place, boxes))
        val clear = verdict(emptyList())
        if (clear != PostcardVerdict.Accepted) return clear
        var boxes = around.occluders(camera.eye, landmark)
        var verdict = verdict(boxes)
        // The way round is reckoned from the buildings on this line alone: look along the new one
        // too, until nothing new is in its way.
        repeat(SIDESTEP_LOOKS) {
            val way = (verdict as? PostcardVerdict.Hidden)?.obstruction?.sidestep ?: return verdict
            boxes = boxes + around.occluders(way.eye, landmark)
            val again = verdict(boxes)
            if (again == verdict) return verdict
            verdict = again
        }
        val hidden = verdict as? PostcardVerdict.Hidden ?: return verdict
        return PostcardVerdict.Hidden(hidden.obstruction.copy(sidestep = null))
    }

    private const val SIDESTEP_LOOKS = 5

    // endregion

    // region While framing

    /** What to do next for a postcard. */
    sealed interface Step {
        /** Press the shutter. */
        data object Ready : Step
        data object Underground : Step

        /** Metres to go nearer, at least. */
        data class TooFar(val metres: Int) : Step
        data object TooSmall : Step
        data object CutOff : Step

        /** The landmark is to a side. */
        data class Turn(val side: Sight.Side, val degrees: Int) : Step
        data object TiltUp : Step
        data object TiltDown : Step

        /** The camera is all but over it. */
        data object LookFromLower : Step

        /** Go round the landmark to [side]; from a train there is no going round, nor where all is built up. */
        data class Blocked(val side: Sight.Side?, val degrees: Int) : Step
    }

    data class Guidance(
        val spot: PostcardSpot,
        val isCollected: Boolean,
        val step: Step,
        /** Whether the camera rides with a train. */
        val isOnTrain: Boolean,
    )

    /** How far off a landmark is still said to be near, metres: past [RailPassportEngine.FARTHEST], where it is too far for a picture. */
    const val GUIDANCE_REACH = 6_000f

    private class Candidate(val landmark: Sight.Landmark, val spot: PostcardSpot, val shown: Int, val held: Int, val away: Float) {
        fun isBefore(other: Candidate): Boolean = when {
            shown != other.shown -> shown < other.shown
            held != other.held -> held < other.held
            else -> away < other.away
        }
    }

    /**
     * The postcard the camera is nearest to taking, and the next step to it: one in the picture first,
     * then one not collected, then the nearest. `null` with none about.
     */
    fun nearestGuidance(camera: Camera, place: Sight.Place, around: Surroundings, progress: RailPassportProgress): Guidance? {
        val eye = camera.eye
        var best: Candidate? = null
        for (landmark in around.landmarks) {
            val away = Sight.distance(eye, landmark)
            val spot = PostcardCatalogue.spot(landmark.id)
            if (!(away <= GUIDANCE_REACH) || spot == null) continue
            val isNear = away <= RailPassportEngine.FARTHEST
            val shown = if (isNear && framing(landmark, camera).isInPicture) 0 else if (isNear) 1 else 2
            val candidate = Candidate(landmark, spot, shown, if (spot.id in progress.postcards) 1 else 0, away)
            if (best == null || candidate.isBefore(best)) best = candidate
        }
        val nearest = best ?: return null
        val verdict = verdict(nearest.landmark, camera, place, around)
        return Guidance(nearest.spot, nearest.held == 1, step(verdict, nearest.landmark, camera, place), place != Sight.Place.FREE)
    }

    private fun step(verdict: PostcardVerdict, landmark: Sight.Landmark, camera: Camera, place: Sight.Place): Step = when (verdict) {
        PostcardVerdict.Accepted, PostcardVerdict.NoPostcard -> Step.Ready
        PostcardVerdict.Underground -> Step.Underground
        PostcardVerdict.TooFar -> {
            val over = Sight.distance(camera.eye, landmark) - RailPassportEngine.FARTHEST
            Step.TooFar(maxOf(100, ceil(over / 100f).toInt() * 100))
        }
        PostcardVerdict.TooSmall -> Step.TooSmall
        PostcardVerdict.CutOff -> Step.CutOff
        is PostcardVerdict.Hidden -> {
            val way = verdict.obstruction.sidestep.takeIf { place == Sight.Place.FREE }
            if (way == null) Step.Blocked(null, 0) else Step.Blocked(way.side, toFive(ceil(way.degrees / 5f)))
        }
        PostcardVerdict.NotInPicture -> {
            val up = elevation(camera.eye, landmark.middle, Sight.distance(camera.eye, landmark))
            val turn = turn(camera, landmark)
            val halfPicture = atanf(tanf(camera.fieldOfViewTall / 2f) * aspect(camera)) * 180f / PI_FLOAT
            when {
                -up > STEEPEST -> Step.LookFromLower
                abs(turn) > halfPicture * 0.9f -> Step.Turn(if (turn > 0f) Sight.Side.RIGHT else Sight.Side.LEFT, toFive(rounded(abs(turn) / 5f)))
                up > elevation(camera) -> Step.TiltUp
                else -> Step.TiltDown
            }
        }
    }

    /** That many fives of degrees, as a hand turns a map; never none. */
    private fun toFive(fives: Float): Int = maxOf(5, fives.toInt() * 5)

    // endregion

    // region The shutter

    data class Capture(
        /** The postcards the picture is, collected before or not, in the catalogue's order. */
        val postcards: List<PostcardSpot>,
        val progress: RailPassportProgress,
        /** What is new, in the order to celebrate it; empty for none. */
        val events: List<RailPassportEvent>,
    )

    /** Every postcard a picture taken by [camera] is, and the passport with them in it. */
    fun evaluateCapture(camera: Camera, place: Sight.Place, around: Surroundings, progress: RailPassportProgress): Capture {
        val taken = around.landmarks.filter { verdict(it, camera, place, around) == PostcardVerdict.Accepted }.map { it.id }.toSet()
        val postcards = PostcardCatalogue.spots.filter { it.id in taken }
        val after = postcards.fold(progress) { kept, spot -> kept.recording(spot.id) }
        return Capture(postcards, after, RailPassportEngine.events(progress, after))
    }

    // endregion
}
