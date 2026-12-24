package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tan
import kotlin.math.tanh

/**
 * Decision 1970: what makes a followed train feel as fast as it runs, as iOS's
 * `Map3DSpeedSense` (decision 1966): the lens that opens with speed, the push of
 * drawing away and braking, the fine tremble, the knock over a set of points and
 * the lean through a curve. Numbers and formulas alone, no Android and no
 * Filament; [SpeedSense3DState] keeps what lasts from frame to frame.
 * With reduced motion none of it moves.
 *
 * Speeds are metres a second, lengths metres, angles degrees.
 */
internal object SpeedSense3D {
    // How fast it feels

    /** The speed that feels fastest of all, whatever the train: 300 km/h. */
    const val REFERENCE_TOP_SPEED = 300f / 3.6f

    /** The top speed taken for a train whose own is not known: 130 km/h. */
    const val DEFAULT_TOP_SPEED = 130f / 3.6f

    /** The share of the feel that is the speed itself, and the share that is how near its own top speed the train runs. */
    const val ABSOLUTE_SHARE = 0.6f
    const val RELATIVE_SHARE = 0.4f

    /** The game's clock past which nothing here moves: at 60 and 600 times the speed jumps every frame. */
    const val FASTEST_CLOCK = 10f

    /**
     * How fast [speed] feels on a train that runs at most [maxSpeed], 0 at [from]
     * and below to 1: 60 % how fast it is of 300 km/h, 40 % how fast it is for this
     * train, so a local at 90 km/h is brisk while a high-speed train at 90 has hardly begun.
     */
    fun blended(speed: Float, maxSpeed: Float?, from: Float): Float {
        if (!speed.isFinite() || speed <= from) return 0f
        val own = maxSpeed?.takeIf { it.isFinite() && it > 0f } ?: DEFAULT_TOP_SPEED
        val cap = max(own, from + 5f)
        val absolute = min((speed - from) / (REFERENCE_TOP_SPEED - from), 1f)
        val relative = min((speed - from) / (cap - from), 1f)
        return ABSOLUTE_SHARE * absolute + RELATIVE_SHARE * relative
    }

    /** [blended], eased at both its ends. */
    fun strength(speed: Float, maxSpeed: Float?, from: Float): Float =
        smoothstep(0f, 1f, blended(speed, maxSpeed, from))

    // The lens

    /** Up to this speed (50 km/h) the lens never moves, so a stopping mark is judged through the same lens all the way in. */
    const val LENS_START_SPEED = 50f / 3.6f

    /** The rail-level view's lens at rest, top to bottom (iOS's cab lens). */
    const val RAIL_LEVEL_LENS = 68f

    /** The widest any lens opens, on a screen held on its side and upright. */
    const val WIDEST_LENS_LANDSCAPE = 84f
    const val WIDEST_LENS_PORTRAIT = 90f

    /**
     * The lens at [speed], from [base] up. It opens by as much as the rail-level
     * view's own does (16° on its side, 22° upright) and never past the widest:
     * the camera behind the train starts from a longer lens, and opened all the
     * way it would make the train less than half as large.
     */
    fun lens(base: Float, speed: Float, maxSpeed: Float?, width: Int, height: Int, reduceMotion: Boolean): Float {
        if (reduceMotion || !speed.isFinite() || speed <= LENS_START_SPEED) return base
        val widest = if (height > width) WIDEST_LENS_PORTRAIT else WIDEST_LENS_LANDSCAPE
        val opens = min(widest - RAIL_LEVEL_LENS, max(widest - base, 0f))
        return base + opens * strength(speed, maxSpeed, LENS_START_SPEED)
    }

    // Drawing away and braking

    /** The accelerations counted, m/s²: past them it is a jump, not a train. */
    const val MOST_BRAKING = 2f
    const val MOST_DRAWING_AWAY = 1.5f

    /** How long the push takes to come and go, seconds. */
    const val ACCELERATION_SECONDS = 0.25f

    /** Metres back for each m/s² of drawing away, and the most. */
    const val BACK_PER_ACCELERATION = 0.1f / 1.2f
    const val MOST_BACK = 0.12f

    /** Metres forward for each m/s² of braking, and the most. */
    const val FORWARD_PER_BRAKING = 0.04f
    const val MOST_FORWARD = 0.08f

    /** The most the look lifts or dips. */
    const val MOST_NOD = 0.4f

    /** The speeds between which the push comes in: none at a stand. */
    private const val PUSH_FROM = 0.1f
    private const val PUSH_WHOLE = 1.5f

    /** The eye back and the look up when drawing away; the eye forward and the look down when braking. */
    fun push(acceleration: Float, speed: Float): Motion {
        if (!acceleration.isFinite() || !speed.isFinite()) return Motion.STILL
        val a = acceleration.coerceIn(-MOST_BRAKING, MOST_DRAWING_AWAY)
        val moving = smoothstep(PUSH_FROM, PUSH_WHOLE, speed)
        if (moving == 0f || a == 0f) return Motion.STILL
        return if (a > 0f) {
            Motion(forward = -min(a * BACK_PER_ACCELERATION, MOST_BACK) * moving, lift = a / MOST_DRAWING_AWAY * MOST_NOD * moving)
        } else {
            Motion(forward = min(-a * FORWARD_PER_BRAKING, MOST_FORWARD) * moving, lift = a / MOST_BRAKING * MOST_NOD * moving)
        }
    }

    // The tremble

    /** The speed it starts from. */
    const val TREMBLE_START_SPEED = 3f

    /** The most up and down and side to side, metres, and the most the look nods and leans, before [RAIL_LEVEL_TREMBLE]. */
    const val TREMBLE_UP = 0.0068f
    const val TREMBLE_ACROSS = 0.0042f
    const val TREMBLE_NOD = 0.08f
    const val TREMBLE_LEAN = 0.1f

    /** How much more is felt low over the rails. */
    const val RAIL_LEVEL_TREMBLE = 1.15f

    /**
     * The tremble [seconds] into the ride and [metres] along it: the body on its
     * springs (1.7 times a second), the wheels on the rails (4.3), the bogies' slow
     * sway (1.2), and the track's own waves, by how far it has run.
     */
    fun tremble(seconds: Double, metres: Double, strength: Float): Motion {
        if (!(strength > 0f) || !seconds.isFinite() || !metres.isFinite()) return Motion.STILL
        fun wave(turns: Double, phase: Double): Float = sin(2 * PI * (turns - floor(turns)) + phase).toFloat()
        return Motion(
            right = TREMBLE_ACROSS * strength * (0.7f * wave(seconds * 1.2, 0.7) + 0.3f * wave(metres / 41, 0.0)),
            up = TREMBLE_UP * strength *
                (0.52f * wave(seconds * 1.7, 0.0) + 0.3f * wave(seconds * 4.3, 1.1) + 0.18f * wave(metres / 25, 0.4)),
            lift = TREMBLE_NOD * strength * wave(seconds * 1.7, PI / 2),
            roll = TREMBLE_LEAN * strength * wave(seconds * 1.2, 1.3),
        )
    }

    // Over the points

    /** Slower than the first a train passes a set of points with no knock; faster than the second it is a jump. */
    const val KNOCK_FROM_SPEED = 4f
    const val KNOCK_TO_SPEED = 120f

    /** How far the track's curvature (1/m) must have turned from what it was over the last [KNOCK_METRES]. */
    const val KNOCK_CURVATURE = 0.001f
    const val KNOCK_METRES = 12f

    /** No two knocks nearer than this, seconds, and how long one lasts. */
    const val KNOCK_REST = 1.2f
    const val KNOCK_SECONDS = 0.2f

    /** Its height, metres, and its lean, at the most it reaches. */
    const val KNOCK_UP = 0.01f
    const val KNOCK_LEAN = 0.18f

    /** The knock [age] seconds after it began: a wave of 8 a second dying away, 1 at its highest and gone at [KNOCK_SECONDS]. */
    fun knock(age: Float): Float {
        if (!(age >= 0f) || age >= KNOCK_SECONDS) return 0f
        return sin(2 * PI.toFloat() * 8f * age) * exp(-age / 0.055f) * (1f - age / KNOCK_SECONDS) / 0.53342f
    }

    // Through a curve

    /** The most the picture leans into a curve (iOS decision 1210). */
    const val MOST_CURVE_LEAN = 2f
    private const val CURVE_LEAN_FROM_SPEED = 2f
    private const val CURVE_LEAN_WHOLE_SPEED = 8f

    /** How long the lean takes to come and go, seconds. */
    const val CURVE_LEAN_SECONDS = 0.35f

    /** The lean on a track of [curvature] (1/m, positive to the right) at [speed]: positive to the right. */
    fun curveLean(curvature: Float, speed: Float): Float {
        if (!curvature.isFinite() || !speed.isFinite() || speed <= CURVE_LEAN_FROM_SPEED) return 0f
        return MOST_CURVE_LEAN * tanh(curvature * speed * speed) * smoothstep(CURVE_LEAN_FROM_SPEED, CURVE_LEAN_WHOLE_SPEED, speed)
    }

    // The rail-level view

    /** How high its eye stands over the rails, metres. */
    const val RAIL_LEVEL_EYE_HEIGHT = 1.04f

    /** How far before the train's nose it stands, metres: clear of the front car between two of GameCore's ticks. */
    const val RAIL_LEVEL_LEAD = 2f

    /** How far below level it looks (iOS's cab: 4 cm down over 2 m). */
    const val RAIL_LEVEL_LOOK_DOWN = 1.146f

    /** Its near plane, metres: the ground at the bottom of the widest lens is 1 m off. */
    const val RAIL_LEVEL_NEAR = 0.25

    /** The distance of the orbit that looks the same way, for the small map and the station names ([orbitOf]). */
    const val RAIL_LEVEL_REACH = 220.0

    /** What a frame does to the eye: metres along the train's way, to its right and up; the look up, and round to the right. */
    data class Motion(
        val forward: Float = 0f,
        val right: Float = 0f,
        val up: Float = 0f,
        val lift: Float = 0f,
        val roll: Float = 0f,
    ) {
        operator fun plus(other: Motion) =
            Motion(forward + other.forward, right + other.right, up + other.up, lift + other.lift, roll + other.roll)

        companion object {
            val STILL = Motion()
        }
    }

    /** Where a camera stands, what it looks at and which way is up. */
    data class Eye(
        val x: Double, val y: Double, val z: Double,
        val targetX: Double, val targetY: Double, val targetZ: Double,
        val upX: Double = 0.0, val upY: Double = 1.0, val upZ: Double = 0.0,
    )

    /** The rail-level eye before a train whose nose is at ([headX], [railY], [headZ]), heading [yaw] radians (+x toward +z). */
    fun railLevelEye(headX: Double, railY: Double, headZ: Double, yaw: Double): Eye {
        val x = headX + cos(yaw) * RAIL_LEVEL_LEAD
        val y = railY + RAIL_LEVEL_EYE_HEIGHT
        val z = headZ + sin(yaw) * RAIL_LEVEL_LEAD
        val down = Math.toRadians(RAIL_LEVEL_LOOK_DOWN.toDouble())
        return Eye(
            x, y, z,
            targetX = x + cos(yaw) * cos(down) * RAIL_LEVEL_REACH,
            targetY = y - sin(down) * RAIL_LEVEL_REACH,
            targetZ = z + sin(yaw) * cos(down) * RAIL_LEVEL_REACH,
        )
    }

    /**
     * [eye] with [motion] of a train heading [yaw] in it. The lean is the train's:
     * seen from beside, a train leaning into a curve does not tilt the ground, so
     * it counts by how far the camera looks along the train.
     */
    fun sensed(eye: Eye, motion: Motion, yaw: Double): Eye {
        if (motion == Motion.STILL || !yaw.isFinite()) return eye
        val forwardX = cos(yaw)
        val forwardZ = sin(yaw)
        val dx = motion.forward * forwardX - motion.right * forwardZ
        val dz = motion.forward * forwardZ + motion.right * forwardX
        val lookX = eye.targetX - eye.x
        val lookY = eye.targetY - eye.y
        val lookZ = eye.targetZ - eye.z
        val level = hypot(lookX, lookZ)
        if (!(level > 1e-6)) return eye
        val ahead = (lookX * forwardX + lookZ * forwardZ) / level
        // The look lifted about the eye, keeping how far along the ground it reaches.
        val lifted = level * tan(atan2(lookY, level) + Math.toRadians(motion.lift.toDouble()))
        val roll = Math.toRadians(motion.roll * ahead)
        // Up tipped toward the look's own right hand, (-lookZ, 0, lookX).
        return Eye(
            x = eye.x + dx, y = eye.y + motion.up, z = eye.z + dz,
            targetX = eye.targetX + dx, targetY = eye.y + motion.up + lifted, targetZ = eye.targetZ + dz,
            upX = -lookZ / level * sin(roll), upY = cos(roll), upZ = lookX / level * sin(roll),
        )
    }

    /** The orbit camera that looks as the rail-level [eye] does, for whoever draws from [CameraOrbitalState]. */
    fun orbitOf(eye: Eye, yaw: Double, lens: Float, width: Int, height: Int): CameraOrbitalState = CameraOrbitalState(
        targetX = eye.targetX,
        targetY = eye.targetY,
        targetZ = eye.targetZ,
        yawDeg = Math.toDegrees(yaw) + 90.0,
        pitchDeg = RAIL_LEVEL_LOOK_DOWN.toDouble(),
        distance = RAIL_LEVEL_REACH,
        viewportWidth = width,
        viewportHeight = height,
        verticalFovDeg = lens.toDouble(),
    )

    fun smoothstep(low: Float, high: Float, x: Float): Float {
        if (!(high > low)) return if (x < low) 0f else 1f
        val t = ((x - low) / (high - low)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    /** How much of the way to go is gone after [elapsed] seconds of an ease that takes [seconds]. */
    fun ease(elapsed: Float, seconds: Float): Float = 1f - exp(-elapsed / seconds)
}

/** Decision 1970: what of [SpeedSense3D] lasts from frame to frame, one for the 3D map, stepped once a drawn frame. */
internal class SpeedSense3DState {
    private var trainId: Long? = null
    private var lastSpeed = 0f
    private var sinceChange = 0f
    private var changeLasted = 0f
    private var heldAcceleration = 0f
    private var seconds = 0.0
    private var metres = 0.0
    private var settledCurvature: Float? = null
    private var sinceKnock = Float.POSITIVE_INFINITY
    private var knockSide = 0f
    private var lean = 0f

    /** The acceleration as felt, eased, m/s². */
    var acceleration = 0f
        private set

    /** The train's speed as the lens and the tremble follow it, eased; 0 with nothing to feel. */
    var speed = 0f
        private set

    /** What this frame does to the eye. */
    var motion = SpeedSense3D.Motion.STILL
        private set

    fun reset() {
        trainId = null
        lastSpeed = 0f
        sinceChange = 0f
        changeLasted = 0f
        heldAcceleration = 0f
        seconds = 0.0
        metres = 0.0
        settledCurvature = null
        sinceKnock = Float.POSITIVE_INFINITY
        knockSide = 0f
        lean = 0f
        acceleration = 0f
        speed = 0f
        motion = SpeedSense3D.Motion.STILL
    }

    /**
     * A step of [elapsed] seconds for train [id] (`null`: none followed) running
     * at [readSpeed] on a track of [curvature] (1/m, positive to the right).
     * [clock] is how many game seconds pass in one: 0 (paused) holds the picture
     * where it is, and past [SpeedSense3D.FASTEST_CLOCK] nothing is felt.
     */
    fun advance(
        id: Long?,
        readSpeed: Float,
        maxSpeed: Float?,
        curvature: Float?,
        elapsed: Float,
        clock: Float,
        railLevel: Boolean,
        reduceMotion: Boolean,
    ): SpeedSense3D.Motion {
        if (id == null || reduceMotion) {
            reset()
            return motion
        }
        val felt = clock <= SpeedSense3D.FASTEST_CLOCK
        val read = if (felt && readSpeed.isFinite()) max(readSpeed, 0f) else 0f
        if (trainId != id || !elapsed.isFinite() || elapsed < 0f || elapsed >= LONGEST_STEP) {
            // Another train, or a break in the frames: from its speed now, with no push.
            reset()
            trainId = id
            lastSpeed = read
            speed = read
            settledCurvature = curvature
            return motion
        }
        if (!(clock > 0f) || elapsed == 0f) return motion

        // GameCore's speed changes once a game second: the change over the game time it
        // took, held until the next is due.
        sinceChange += elapsed * clock
        if (!felt) {
            heldAcceleration = 0f
            lastSpeed = 0f
            sinceChange = 0f
            changeLasted = 0f
        } else if (abs(read - lastSpeed) > 0.001f) {
            val took = min(sinceChange, 2f)
            heldAcceleration =
                ((read - lastSpeed) / took).coerceIn(-SpeedSense3D.MOST_BRAKING, SpeedSense3D.MOST_DRAWING_AWAY)
            lastSpeed = read
            changeLasted = took
            sinceChange = 0f
        } else if (sinceChange > changeLasted * 1.5f) {
            heldAcceleration = 0f
        }
        val ease = SpeedSense3D.ease(elapsed, SpeedSense3D.ACCELERATION_SECONDS)
        acceleration += (heldAcceleration - acceleration) * ease
        speed += (read - speed) * ease
        if (read <= AT_A_STAND && speed <= AT_A_STAND) speed = read

        seconds += elapsed
        // The clock running fast must not make noise of the track's waves.
        metres += min(read * clock, SpeedSense3D.KNOCK_TO_SPEED).toDouble() * elapsed

        sinceKnock += elapsed
        if (curvature != null && curvature.isFinite()) {
            val settled = settledCurvature ?: curvature
            val turned = curvature - settled
            if (abs(turned) > SpeedSense3D.KNOCK_CURVATURE && sinceKnock >= SpeedSense3D.KNOCK_REST &&
                read in SpeedSense3D.KNOCK_FROM_SPEED..SpeedSense3D.KNOCK_TO_SPEED
            ) {
                sinceKnock = 0f
                knockSide = if (turned > 0f) -1f else 1f
                settledCurvature = curvature
            } else {
                settledCurvature = settled + turned * SpeedSense3D.ease(read * clock * elapsed, SpeedSense3D.KNOCK_METRES)
            }
        } else {
            settledCurvature = null
        }

        if (read <= AT_A_STAND) {
            lean = 0f
            motion = SpeedSense3D.Motion.STILL
            return motion
        }
        lean += (SpeedSense3D.curveLean(curvature ?: 0f, speed) - lean) * SpeedSense3D.ease(elapsed, SpeedSense3D.CURVE_LEAN_SECONDS)
        val strength = SpeedSense3D.strength(speed, maxSpeed, SpeedSense3D.TREMBLE_START_SPEED) *
            (if (railLevel) SpeedSense3D.RAIL_LEVEL_TREMBLE else 1f)
        val tremble = SpeedSense3D.tremble(seconds, metres, strength)
        val knock = SpeedSense3D.knock(sinceKnock)
        motion = SpeedSense3D.push(acceleration, speed) +
            // From 220 m behind, a tremble of the look would shake the whole picture: only the eye trembles there.
            (if (railLevel) tremble else tremble.copy(lift = 0f, roll = 0f)) +
            SpeedSense3D.Motion(
                up = SpeedSense3D.KNOCK_UP * knock,
                roll = lean + (if (railLevel) SpeedSense3D.KNOCK_LEAN * knock * knockSide else 0f),
            )
        return motion
    }

    private companion object {
        /** A longer break between two frames starts afresh, seconds. */
        const val LONGEST_STEP = 0.5f

        /** Up to this speed the train stands, m/s. */
        const val AT_A_STAND = 0.1f
    }
}

/**
 * Decision 1970: the followed train's nose between GameCore's ticks. The world
 * gives a train a new place ten times a second; at 300 km/h that is 8 m, which a
 * camera low over the rails would show as jumps. This goes on at the speed of
 * the last tick, frame by frame, and eases onto each new place. It also tells
 * how the track turns, for the lean and the knock.
 */
internal class RailLevelRide {
    private var trainId: Long? = null
    private var tickX = 0.0
    private var tickY = 0.0
    private var tickZ = 0.0
    private var tickYaw = 0.0
    private var sinceTick = 0f
    private var velocityX = 0.0
    private var velocityY = 0.0
    private var velocityZ = 0.0
    private var turnedMetres = 0.0
    private var turnedRadians = 0.0

    var x = 0.0
        private set
    var y = 0.0
        private set
    var z = 0.0
        private set

    /** The way it heads, radians, +x toward +z. */
    var yaw = 0.0
        private set

    /** How the track turns under it, 1/m, positive to the right; `null` until it has run far enough to tell. */
    var curvature: Float? = null
        private set

    fun reset() {
        trainId = null
        curvature = null
    }

    /**
     * Train [id]'s nose at ([headX], [headY], [headZ]) heading [heading], [elapsed]
     * seconds after the last frame. [isNewTick]: GameCore has ticked since.
     */
    fun advance(id: Long, headX: Double, headY: Double, headZ: Double, heading: Double, isNewTick: Boolean, elapsed: Float) {
        if (!headX.isFinite() || !headY.isFinite() || !headZ.isFinite() || !heading.isFinite()) return
        val moved = hypot(headX - tickX, headZ - tickZ)
        val turned = turn(tickYaw, heading)
        // Another train, a jump of the world's clock, or a train that turned back: there at once.
        if (trainId != id || moved > LONGEST_TICK || abs(turned) > SHARPEST_TURN || !elapsed.isFinite() || elapsed !in 0f..0.5f) {
            trainId = id
            x = headX; y = headY; z = headZ; yaw = heading
            tickX = headX; tickY = headY; tickZ = headZ; tickYaw = heading
            velocityX = 0.0; velocityY = 0.0; velocityZ = 0.0
            sinceTick = 0f
            turnedMetres = 0.0
            turnedRadians = 0.0
            curvature = null
            return
        }
        sinceTick += elapsed
        if (isNewTick) {
            velocityX = (headX - tickX) / TICK_SECONDS
            velocityY = (headY - tickY) / TICK_SECONDS
            velocityZ = (headZ - tickZ) / TICK_SECONDS
            sinceTick = 0f
            tickX = headX; tickY = headY; tickZ = headZ; tickYaw = heading
            turnedMetres += moved
            turnedRadians += turned
            if (turnedMetres >= CURVATURE_METRES) {
                curvature = (turnedRadians / turnedMetres).toFloat()
                turnedMetres = 0.0
                turnedRadians = 0.0
            }
        } else if (sinceTick > 2 * TICK_SECONDS) {
            // The ticks stopped coming: it does not run on by itself.
            velocityX = 0.0; velocityY = 0.0; velocityZ = 0.0
        }
        val ahead = min(sinceTick, TICK_SECONDS)
        val ease = SpeedSense3D.ease(elapsed, EASE_SECONDS)
        x = eased(x + velocityX * elapsed, tickX + velocityX * ahead, ease)
        y = eased(y + velocityY * elapsed, tickY + velocityY * ahead, ease)
        z = eased(z + velocityZ * elapsed, tickZ + velocityZ * ahead, ease)
        yaw += turn(yaw, tickYaw) * SpeedSense3D.ease(elapsed, TURN_SECONDS)
    }

    private fun eased(from: Double, to: Double, share: Float): Double = from + (to - from) * share

    /** The short way round from [from] to [to], radians. */
    private fun turn(from: Double, to: Double): Double {
        val turn = (to - from) % (2 * PI)
        return when {
            turn > PI -> turn - 2 * PI
            turn < -PI -> turn + 2 * PI
            else -> turn
        }
    }

    private companion object {
        /** How far apart GameCore's ticks are, seconds ([GameSession]'s loop). */
        const val TICK_SECONDS = 0.1f

        /** Farther than this in one tick (300 km/h at five times the clock) it is not run after, metres. */
        const val LONGEST_TICK = 42.0
        const val SHARPEST_TURN = 0.5

        /** How long it takes onto a new place and a new heading, seconds. */
        const val EASE_SECONDS = 0.2f
        const val TURN_SECONDS = 0.15f

        /** The way run over which the track's turning is measured, metres. */
        const val CURVATURE_METRES = 5.0
    }
}
