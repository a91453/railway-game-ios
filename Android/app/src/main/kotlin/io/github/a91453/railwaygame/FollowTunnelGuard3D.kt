package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Follow
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Pose
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Decision 2403: keeps the camera behind a followed train out of the hill, by the rules
 * iOS's view reads each frame ([Map3DFollowEngine.enclosure] and `Follow.guarded`): drawn
 * into the bore before the train goes in, let go after it is out, a move and never a cut.
 */
internal class FollowTunnelGuard3D {
    /** The tunnels round the drawn land; `null` with none. */
    var tunnels: Tunnels3D? = null

    /** How far into the bore the eye is, 0 in the open to 1; `null` with no train followed. */
    var share: Float? = null
        private set
    private var trainId: Long? = null

    /** Whether the eye is drawn any of the way into a bore. */
    val isInside: Boolean get() = (share ?: 0f) > 0f

    /** How far the followed train wants it drawn in: over 0 in a tunnel and near its mouth. */
    var wanted = 0f
        private set

    fun reset() {
        share = null
        trainId = null
        wanted = 0f
    }

    /**
     * A frame of followed train [id], [elapsed] seconds after the last, whose nose is at [ride]
     * running at [speed] metres a second over a ground [ground] high there: [open] (the orbit
     * camera, [distance] from what it looks at, facing [yawDeg], [pitchDeg] under level) as the
     * guard lets it stand. With [isGuarded] false (the rail-level view) it only keeps [wanted].
     */
    fun step(
        id: Long, ride: RailLevelRide, speed: Float, ground: Double, open: SpeedSense3D.Eye,
        distance: Double, yawDeg: Double, pitchDeg: Double, elapsed: Float, isGuarded: Boolean,
    ): SpeedSense3D.Eye {
        val nose = Point(ride.x.toFloat(), ride.y.toFloat(), ride.z.toFloat())
        val head = Pose(
            forward = Point(cos(ride.yaw).toFloat(), 0f, sin(ride.yaw).toFloat()),
            nose = nose,
            rail = nose,
            ground = ground.toFloat().takeIf { it.isFinite() },
            inTunnel = tunnels?.isInTunnel(nose) == true,
            speed = speed,
            curvature = ride.curvature,
        )
        wanted = Map3DFollowEngine.enclosure(head, tunnels?.openings ?: emptyList())
        if (!isGuarded) {
            share = null
            trainId = null
            return open
        }
        // A train just followed: there at once, as a flight lands.
        val before = if (trainId == id) share else null
        trainId = id
        val now = Map3DFollowEngine.enclosure(before, toward = wanted, elapsed = elapsed.toDouble())
        share = now
        if (!(now > 0f)) return open
        val camera = Camera(
            target = Point(open.targetX.toFloat(), open.targetY.toFloat(), open.targetZ.toFloat()),
            distance = distance.toFloat(),
            heading = Math.toRadians(yawDeg).toFloat(),
            viewport = VIEWPORT,
            pitch = (PI / 2 - Math.toRadians(pitchDeg)).toFloat(),
        )
        val inside = Follow.train(TrainID(id), Map3DFollowEngine.View.ABOVE_BACK).guarded(camera, head, now)
        if (inside === camera) return open
        val eye = inside.eye
        return SpeedSense3D.Eye(
            eye.x.toDouble(), eye.y.toDouble(), eye.z.toDouble(),
            inside.target.x.toDouble(), inside.target.y.toDouble(), inside.target.z.toDouble(),
        )
    }

    /**
     * When the bore round the followed train is made anew: its nose more than [REMAKE_METRES]
     * from where the last one was made, or another land's tunnels.
     */
    class BoreKeeper {
        private var madeOf: Tunnels3D? = null
        private var madeX = 0.0
        private var madeZ = 0.0

        /** Whether one is to be made at ([x], [z]); it is then held to be. */
        fun needs(tunnels: Tunnels3D, x: Double, z: Double): Boolean {
            if (madeOf === tunnels && hypot(x - madeX, z - madeZ) <= REMAKE_METRES) return false
            madeOf = tunnels
            madeX = x
            madeZ = z
            return true
        }

        fun reset() {
            madeOf = null
        }
    }

    companion object {
        /** Well inside [Tunnels3D.REACH], so the end of the bore stays far off. */
        const val REMAKE_METRES = 160.0

        /** The guard reads no size of the view. */
        private val VIEWPORT = Map3DFollowEngine.Viewport(390f, 844f)
    }
}
