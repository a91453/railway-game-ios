package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.floor

/**
 * Decision 1883: how often the 3D map draws, and when its sun turns. Plain
 * Kotlin, so both are tested without a device. The rates follow iOS's
 * `Map3DFramePacing`, with a middle rate for a covered map and a hot or
 * power-saving phone.
 */
internal object Map3DFrameRates {
    /** Touched, moving, or following a train in a running game. */
    const val FULL_FPS = 60

    /**
     * The game running under a camera at rest (its trains take a new place only
     * ten times a second), behind an open panel, on a phone saving power or
     * getting hot, or at the low-power tier.
     */
    const val REDUCED_FPS = 30

    /** The game paused and the camera at rest. */
    const val IDLE_FPS = 20

    /** The game paused and the camera at rest, behind an open panel. */
    const val COVERED_IDLE_FPS = 15

    /** How long after the last touch or camera movement the camera counts as at rest. */
    const val REST_DELAY_NANOS = 800_000_000L

    /** The refresh rate assumed when the display does not tell one. */
    const val DEFAULT_REFRESH_HZ = 60f

    /**
     * The frames a second to aim for. A touch is answered at full rate even on
     * a hot phone or behind a panel; only the low-power tier (the player's own
     * choice, or the guard of decision 1769) holds it down. A [following] camera
     * scrolls the whole picture, so it does not count as at rest while the game
     * runs, not even when its train stands at a station.
     */
    fun targetFps(
        touched: Boolean,
        cameraMoving: Boolean,
        following: Boolean,
        gamePaused: Boolean,
        covered: Boolean,
        savingPower: Boolean,
        lowPowerTier: Boolean,
    ): Int = when {
        gamePaused && !touched && !cameraMoving -> if (covered) COVERED_IDLE_FPS else IDLE_FPS
        lowPowerTier -> REDUCED_FPS
        touched -> FULL_FPS
        covered || savingPower -> REDUCED_FPS
        cameraMoving || following -> FULL_FPS
        else -> REDUCED_FPS
    }

    /**
     * The least time between two drawn frames for [targetFps] on a display of
     * [refreshHz]. Frames are drawn every whole number of refreshes, so they
     * are evenly spaced, and never fewer than asked for: 60 on a 120 Hz display
     * is every second refresh, on a 90 Hz one every refresh. Half a refresh is
     * taken off, so a frame that comes a little early is not put off by one.
     */
    fun frameIntervalNanos(targetFps: Int, refreshHz: Float): Long {
        val hz = if (refreshHz.isFinite() && refreshHz >= 1f) refreshHz else DEFAULT_REFRESH_HZ
        // The tenth: 59.94 Hz is 60, not a little less than one refresh a frame.
        val refreshes = floor(hz / targetFps.coerceAtLeast(1) + 0.1f).coerceAtLeast(1f)
        return ((refreshes - 0.5) * 1_000_000_000.0 / hz).toLong()
    }

    /** Whether the phone is hot enough, or saving power, to draw less often. */
    fun isSavingPower(powerSaveMode: Boolean, thermalLevel: ThermalLevel): Boolean =
        powerSaveMode || thermalLevel.code >= ThermalLevel.MODERATE.code
}

/**
 * Decides at each display refresh whether the 3D map draws. It is told of
 * touches, and sees for itself when the camera moves, so whatever moves it
 * (a finger, a key, the small map, a followed train) brings the full rate
 * back at the very next refresh. It allocates nothing. Main thread only.
 */
internal class Map3DFramePacer {
    /** The rate the last [isFrameDue] aimed for. */
    var targetFps: Int = Map3DFrameRates.FULL_FPS
        private set

    private var lastTouchNanos = NEVER
    private var lastMotionNanos = NEVER
    private var lastDrawnNanos = NEVER

    private var seenX = Double.NaN
    private var seenY = Double.NaN
    private var seenZ = Double.NaN
    private var seenYaw = Double.NaN
    private var seenPitch = Double.NaN
    private var seenDistance = Double.NaN

    /** The player's finger, pen, wheel or key moved the map, or rests on it. */
    fun noteTouch(nowNanos: Long) {
        lastTouchNanos = nowNanos
    }

    /** Something other than the camera needs the full rate for a moment: the map opened, or its size changed. */
    fun noteMotion(nowNanos: Long) {
        lastMotionNanos = nowNanos
    }

    /** Where the camera is now; a change since the last movement seen counts as moving. */
    fun observeCamera(
        nowNanos: Long,
        targetX: Double,
        targetY: Double,
        targetZ: Double,
        yawDeg: Double,
        pitchDeg: Double,
        distance: Double,
    ) {
        val still = abs(targetX - seenX) <= STILL_METRES &&
            abs(targetY - seenY) <= STILL_METRES &&
            abs(targetZ - seenZ) <= STILL_METRES &&
            abs(yawDeg - seenYaw) <= STILL_DEGREES &&
            abs(pitchDeg - seenPitch) <= STILL_DEGREES &&
            abs(distance - seenDistance) <= STILL_METRES
        if (still) return
        seenX = targetX
        seenY = targetY
        seenZ = targetZ
        seenYaw = yawDeg
        seenPitch = pitchDeg
        seenDistance = distance
        lastMotionNanos = nowNanos
    }

    /** Whether to draw at this refresh; `true` counts as drawn. */
    fun isFrameDue(
        frameTimeNanos: Long,
        refreshHz: Float,
        following: Boolean,
        gamePaused: Boolean,
        covered: Boolean,
        savingPower: Boolean,
        lowPowerTier: Boolean,
    ): Boolean {
        targetFps = Map3DFrameRates.targetFps(
            touched = isRecent(lastTouchNanos, frameTimeNanos),
            cameraMoving = isRecent(lastMotionNanos, frameTimeNanos),
            following = following,
            gamePaused = gamePaused,
            covered = covered,
            savingPower = savingPower,
            lowPowerTier = lowPowerTier,
        )
        if (lastDrawnNanos != NEVER) {
            val since = frameTimeNanos - lastDrawnNanos
            // A clock that went back draws rather than waits.
            if (since >= 0L && since < Map3DFrameRates.frameIntervalNanos(targetFps, refreshHz)) return false
        }
        lastDrawnNanos = frameTimeNanos
        return true
    }

    /** A touch may be stamped a little after the refresh it is drawn at. */
    private fun isRecent(atNanos: Long, nowNanos: Long): Boolean =
        atNanos != NEVER && nowNanos - atNanos < Map3DFrameRates.REST_DELAY_NANOS

    private companion object {
        const val NEVER = Long.MIN_VALUE
        const val STILL_METRES = 0.01
        const val STILL_DEGREES = 0.01
    }
}

/**
 * The direction the sun's light and shadows have now. GameCore's sun turns a
 * little at every tick; the light turns only once it is [TURN_DEGREES] behind:
 * about one game minute by day, more often at dawn and dusk when it turns
 * faster, and never through the night. When the camera has gone far, the sun is
 * brought up to date with it, where the change is not seen.
 */
internal class SunDirectionHold {
    var x = 0f
        private set
    var y = 0f
        private set
    var z = 0f
        private set

    private var held = false
    private var heldAtX = 0.0
    private var heldAtZ = 0.0

    /**
     * Takes the sun's direction now (a unit vector) and where the camera looks,
     * in scene metres. `true` when [x], [y], [z] changed and the light must turn.
     */
    fun update(sunX: Float, sunY: Float, sunZ: Float, cameraX: Double, cameraZ: Double): Boolean {
        if (!sunX.isFinite() || !sunY.isFinite() || !sunZ.isFinite()) return false
        val dx = sunX - x
        val dy = sunY - y
        val dz = sunZ - z
        val turned = dx * dx + dy * dy + dz * dz
        val goneX = cameraX - heldAtX
        val goneZ = cameraZ - heldAtZ
        val far = goneX * goneX + goneZ * goneZ >= CAMERA_JUMP_METRES * CAMERA_JUMP_METRES
        if (held && !far && turned < TURN_CHORD_SQUARED) return false
        heldAtX = cameraX
        heldAtZ = cameraZ
        if (held && turned == 0f) return false
        held = true
        x = sunX
        y = sunY
        z = sunZ
        return true
    }

    companion object {
        /** What the sun turns in about one game minute by day (0.20° at noon, 0.30° at seven). */
        const val TURN_DEGREES = 0.25

        /** Farther than this from where the sun was last set, the camera shows another place. */
        const val CAMERA_JUMP_METRES = 2_000.0

        /** The squared distance between two unit vectors [TURN_DEGREES] apart. */
        private const val TURN_CHORD_SQUARED = 1.9038e-5f
    }
}
