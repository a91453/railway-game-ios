package io.github.a91453.railwaygame

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.tan

/*
 * Decision 2325: the 3D map's photo mode, as iOS's (decisions 1310, 1414, 2315 and 2322:
 * `Sources/GamePresentation/PhotoModeLook.swift`, `PhotoCameraPresets.swift`,
 * `RailwayGameApp/Views/Map3D/Map3DPhotoMode.swift`): what it has chosen, and how the camera goes
 * there and back. No view and no renderer: the map is behind [PhotoMapPort], so the JVM tests walk it.
 */

/** The 3D map's camera as the photo mode moves it: scene metres, degrees clockwise from north. */
internal data class PhotoCamera3D(
    val targetX: Double,
    val targetY: Double,
    val targetZ: Double,
    val yawDeg: Double,
    val distance: Double,
    /** Its angle above the horizon, held at every distance; `null` leaves it to the map's own tilt ([Map3DTilt]). */
    val pitchDeg: Double? = null,
    /** `null` for the map's own lens. */
    val lens: PhotoLensPreset? = null,
) {
    companion object {
        /** How near and far the photo mode's camera goes ([Map3DFollowEngine.Camera]'s), and the map's own (the pinch), metres. */
        val PHOTO_DISTANCES = Map3DFollowEngine.Camera.NEAREST.toDouble()..Map3DFollowEngine.Camera.FARTHEST.toDouble()
        val MAP_DISTANCES = 110.0..5_200.0

        /** The angles above the horizon a finger turns it between: from straight above, the picture has no up. */
        const val LOWEST_PITCH = 90.0 - Map3DTilt.MOST_TILT
        const val HIGHEST_PITCH = Map3DTilt.PLAN_PITCH

        fun heldPitch(degrees: Double): Double =
            if (degrees.isFinite()) degrees.coerceIn(LOWEST_PITCH, HIGHEST_PITCH) else Map3DTilt.UNKNOWN_ORBIT

        /**
         * [pitchDeg], raised a degree at a time until the eye is [Map3DTilt.CLEARANCE] over the [ground]
         * under it. Ground whose height is not known holds nothing back.
         */
        fun clearPitch(
            pitchDeg: Double, targetX: Double, targetY: Double, targetZ: Double, yawDeg: Double, distance: Double,
            ground: (x: Double, z: Double) -> Double,
        ): Double {
            var clear = heldPitch(pitchDeg)
            val yaw = Math.toRadians(yawDeg)
            while (clear < HIGHEST_PITCH) {
                val pitch = Math.toRadians(clear)
                val back = distance * cos(pitch)
                val under = ground(targetX - back * sin(yaw), targetZ + back * cos(yaw))
                if (!under.isFinite() || targetY + distance * sin(pitch) >= under + Map3DTilt.CLEARANCE) return clear
                clear = minOf(clear + 1.0, HIGHEST_PITCH)
            }
            return clear
        }

        /**
         * How much of the map's own lens' picture is seen through one [lensDegrees] tall, [ownDegrees]
         * the map's: fingers move a long lens that much more slowly, so what they hold stays under them.
         */
        fun reach(lensDegrees: Double, ownDegrees: Double): Double {
            val share = tan(Math.toRadians(lensDegrees / 2)) / tan(Math.toRadians(ownDegrees / 2))
            return if (share.isFinite() && share > 0.0) share else 1.0
        }
    }
}

/** Where the map's camera is now, and what the photo mode needs to know of the map round it. */
internal class PhotoStand(
    val camera: PhotoCamera3D,
    /** The angle above the horizon it is drawn at, and its view's height as an angle. */
    val seenPitchDeg: Double,
    val lensDegrees: Double,
    val viewport: Map3DFollowEngine.Viewport,
    /** It goes with a train: its place is the train's, and a lens only draws with it. */
    val isFollowing: Boolean = false,
    /** The ground's height at a scene x and z, metres; always a number. */
    val ground: (x: Float, z: Float) -> Float = { _, _ -> 0f },
)

/** What the photo mode asks of the 3D map. Used on the main thread. */
internal interface PhotoMapPort {
    /** `null` while the map draws nothing. */
    fun stand(): PhotoStand?

    /** Puts the camera there, and leaves it to the player's fingers from there on. */
    fun show(camera: PhotoCamera3D)

    /** Draws the next frames in [light] with [exposure]. */
    fun light(light: PhotoLightingOverride, exposure: PhotoExposureBias)

    /** The map's own tilt, lens, light and distances again, with the camera where it stands. */
    fun end()

    /** The picture last drawn, as the postcards' rules read it. */
    fun sight(): PhotoSight?
}

/** A camera of the 3D map and what it stands on. */
internal data class PhotoSight(val camera: Map3DFollowEngine.Camera, val place: Sight.Place)

/** What is chosen in the photo mode. */
internal data class PhotoLook(
    /** `null` for the lens the map had. */
    val lens: PhotoLensPreset? = null,
    val light: PhotoLightingOverride = PhotoLightingOverride.FOLLOW_WORLD,
    val exposure: PhotoExposureBias = PhotoExposureBias.ZERO,
) {
    /** Whether anything differs from how the mode opened: what Reset undoes. */
    val isChanged: Boolean get() = this != PhotoLook()
}

/** Something said over the photo mode for a few seconds. */
internal data class PhotoNotice(val kind: Kind, val serial: Int, val text: String? = null) {
    enum class Kind {
        /** How the buttons go and come back. */
        HINT,
        SAVED,

        /** The phone did not take the picture; [PhotoNotice.text] is what the passport has of it all the same. */
        NOT_SAVED,

        /** The passport has something new; [PhotoNotice.text] says what. */
        PASSPORT,

        /** The picture is a postcard, but the passport could not keep it; [PhotoNotice.text] says why. */
        PASSPORT_NOT_KEPT,
    }
}

/** The photo mode of the 3D map on the screen. Used on the main thread. */
internal class PhotoMode {
    private var port: PhotoMapPort? = null

    /** The camera as the mode opened, and the angle it was drawn at. */
    private var entry: PhotoCamera3D? = null
    private var entryPitchDeg = 0.0

    /** What is chosen; `null` while the mode is closed. */
    var look by mutableStateOf<PhotoLook?>(null)
        private set
    val isOpen: Boolean get() = look != null

    /** Whether the buttons are shown; a tap on the map puts them away and brings them back. */
    var showsControls by mutableStateOf(true)
        private set

    /**
     * Decision 2333: the composition lines over the map, off at first. A player's way of looking, not the
     * picture's look: [reset] leaves them, and they are as they were left when the mode opens again, until
     * the 3D map closes ([mapGone]).
     */
    var grid by mutableStateOf(PhotoCompositionGrid.OFF)
        private set

    /** The postcard near the camera and the next step to it. */
    var guidance by mutableStateOf<RailPassportPhotoEvaluator.Guidance?>(null)
        private set
    var showsTip by mutableStateOf(false)
        private set
    var notice by mutableStateOf<PhotoNotice?>(null)
        private set
    private var notices = 0

    /** A picture is being taken: the shutter waits. */
    var isTaking by mutableStateOf(false)
        private set

    /** Goes up with every postcard kept: the one near may be collected now. */
    var postcardsKept by mutableIntStateOf(0)
        private set

    /** Opens the mode over [map] where its camera is; `false` when there is no picture to take yet. */
    fun open(map: PhotoMapPort): Boolean {
        if (isOpen) return false
        val stand = map.stand() ?: return false
        port = map
        entry = stand.camera.copy(pitchDeg = null, lens = null)
        entryPitchDeg = PhotoCamera3D.heldPitch(stand.seenPitchDeg)
        look = PhotoLook()
        showsControls = true
        map.show(stand.camera.copy(pitchDeg = entryPitchDeg, lens = null))
        say(PhotoNotice.Kind.HINT)
        return true
    }

    fun toggleControls() {
        if (isOpen) showsControls = !showsControls
    }

    fun showControls() {
        if (isOpen) showsControls = true
    }

    /** Decision 2333: none, the thirds, the thirds and a cross, and round again. */
    fun changeGrid() {
        if (isOpen) grid = grid.next
    }

    /**
     * Takes [lens]: the camera goes nearer or farther so what it looks at stays the same size
     * ([PhotoLensPreset.framing]); `null` for the lens, distance and tilt the mode opened with, where
     * the camera looks now. With a train it keeps its place, and the lens only draws.
     */
    fun choose(lens: PhotoLensPreset?) {
        val chosen = look ?: return
        val map = port ?: return
        val stand = map.stand() ?: return
        val opened = entry ?: return
        look = chosen.copy(lens = lens)
        val now = stand.camera.copy(pitchDeg = PhotoCamera3D.heldPitch(stand.seenPitchDeg), lens = lens)
        map.show(
            when {
                stand.isFollowing -> now
                lens == null -> now.copy(distance = opened.distance, pitchDeg = entryPitchDeg)
                else -> framed(lens, stand, now)
            },
        )
    }

    private fun framed(lens: PhotoLensPreset, stand: PhotoStand, now: PhotoCamera3D): PhotoCamera3D {
        val goal = lens.framing(
            Map3DFollowEngine.Camera(
                target = Point(now.targetX.toFloat(), now.targetY.toFloat(), now.targetZ.toFloat()),
                distance = now.distance.toFloat(),
                heading = Math.toRadians(now.yawDeg).toFloat(),
                viewport = stand.viewport,
                pitch = Math.toRadians(90.0 - stand.seenPitchDeg).toFloat(),
                lens = Math.toRadians(stand.lensDegrees).toFloat(),
            ),
            stand.ground,
        )
        return now.copy(distance = goal.distance.toDouble(), pitchDeg = PhotoCamera3D.heldPitch(90.0 - Math.toDegrees(goal.tilt.toDouble())))
    }

    fun choose(light: PhotoLightingOverride) {
        relight { it.copy(light = light) }
    }

    /** [steps] thirds of a stop brighter, or darker under 0. */
    fun adjustExposure(steps: Int) {
        relight { it.copy(exposure = it.exposure.adjusted(steps)) }
    }

    /** 0 EV again: a tap on the dial's figure. */
    fun zeroExposure() {
        relight { it.copy(exposure = PhotoExposureBias.ZERO) }
    }

    private fun relight(change: (PhotoLook) -> PhotoLook) {
        val chosen = look ?: return
        val next = change(chosen)
        if (next == chosen) return
        look = next
        port?.light(next.light, next.exposure)
    }

    /** The lens the mode opened with, 0 EV and the game's own light; the mode stays open. */
    fun reset() {
        val chosen = look ?: return
        if (chosen.lens != null) choose(null)
        relight { PhotoLook(lens = it.lens) }
    }

    /** The lens and the exposure that suit [spot]'s postcard; the hour is the player's to choose. */
    fun apply(spot: PostcardSpot) {
        val chosen = look ?: return
        if (chosen.lens != spot.recommendedLens) choose(spot.recommendedLens)
        relight { it.copy(exposure = spot.recommendedEV) }
    }

    fun isApplied(spot: PostcardSpot): Boolean = look?.let { it.lens == spot.recommendedLens && it.exposure == spot.recommendedEV } == true

    /** A tip stays open while its postcard is the one near. */
    fun guide(next: RailPassportPhotoEvaluator.Guidance?) {
        if (!isOpen) return
        if (next?.spot != guidance?.spot) showsTip = false
        guidance = next
    }

    fun toggleTip() {
        if (guidance != null) showsTip = !showsTip
    }

    /** Whether a picture may be taken now; if so, none other may until [taken]. */
    fun beginTaking(): Boolean {
        if (!isOpen || isTaking) return false
        isTaking = true
        return true
    }

    /**
     * What became of the picture: whether it is among the phone's own ([isSaved]), and what the passport
     * says of it. A postcard collected before gives nothing to celebrate, so it is told as saved.
     */
    fun taken(isSaved: Boolean, kept: RailPassportStore.SaveResult?, language: AdvisorLanguage) {
        isTaking = false
        if (!isOpen) return
        val news = kept?.let { RailPassportPresenter.text(it, language) }
        val isKept = kept?.status == RailPassportStore.SaveStatus.Written
        if (isKept) postcardsKept += 1
        when {
            !isSaved -> say(PhotoNotice.Kind.NOT_SAVED, news)
            news == null -> say(PhotoNotice.Kind.SAVED)
            else -> say(if (isKept) PhotoNotice.Kind.PASSPORT else PhotoNotice.Kind.PASSPORT_NOT_KEPT, news)
        }
    }

    private fun say(kind: PhotoNotice.Kind, text: String? = null) {
        notices += 1
        notice = PhotoNotice(kind, notices, text)
    }

    /** The notice numbered [serial] has been up long enough. */
    fun sayNothing(serial: Int) {
        if (notice?.serial == serial) notice = null
    }

    /**
     * Ends the mode: the camera stands where it did as the mode opened, with its own lens and tilt, in
     * the game's own light. With a train, it stays with the train.
     */
    fun close() {
        val map = port
        val opened = entry
        if (map != null && opened != null) {
            val stand = map.stand()
            val goesWithTrain = stand?.isFollowing == true
            map.show(
                if (stand != null && goesWithTrain) {
                    opened.copy(targetX = stand.camera.targetX, targetY = stand.camera.targetY, targetZ = stand.camera.targetZ)
                } else {
                    opened
                },
            )
            map.end()
        }
        clear()
    }

    /** Another map or game is under the mode: its own lens, tilt and light, and no place of the last one's. */
    fun worldChanged() {
        if (isOpen) port?.end()
        clear()
    }

    /** The map itself is gone, and with it all that was lent to it. */
    fun mapGone() {
        clear()
        grid = PhotoCompositionGrid.OFF
    }

    private fun clear() {
        port = null
        entry = null
        look = null
        showsControls = true
        guidance = null
        showsTip = false
        notice = null
        isTaking = false
    }

    companion object {
        /** How long a notice stays up. */
        const val NOTICE_MILLIS = 4_000L

        /** How often the camera is looked at for the postcards while it moves. */
        const val GUIDE_MILLIS = 600L

        /** The angle a [PhotoLensPreset] draws with, degrees. */
        fun lensDegrees(lens: PhotoLensPreset): Double = lens.verticalFieldOfView.toDouble() * 180.0 / PI_FLOAT.toDouble()
    }
}
