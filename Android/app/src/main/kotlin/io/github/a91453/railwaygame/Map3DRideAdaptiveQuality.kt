package io.github.a91453.railwaygame

import kotlin.math.tan

/**
 * Decision 2009, after iOS's decision 2001: following a train for a long time
 * heats a phone until the frames drop. The views that follow something have
 * four looks, stepped down when the phone cannot keep up for good and tried
 * again a week later; and what would make the whole picture jump (the sun's
 * shadows, the glows, the trains' mirroring) waits until the train stands at a
 * station. Plain Kotlin: the caller tells the frames, the heat and the time.
 */

/** How strong a device's GPU is taken to be. */
internal enum class Map3DDeviceTier {
    LOWER,
    STANDARD,
    HIGHER,
    ;

    companion object {
        /**
         * The media performance class of Android 14, from the autumn of the
         * iPhones [HIGHER] begins with on iOS (the A17 Pro).
         */
        const val HIGHER_PERFORMANCE_CLASS = 34

        /**
         * From the device's [memory] and its maker's
         * `Build.VERSION.MEDIA_PERFORMANCE_CLASS`, 0 where the maker states
         * none: such a device is never taken for [HIGHER]. `null`: not known.
         */
        fun of(memory: DeviceMemoryTier, mediaPerformanceClass: Int): Map3DDeviceTier? = when {
            memory == DeviceMemoryTier.LOW_RAM_4GB -> LOWER
            mediaPerformanceClass >= HIGHER_PERFORMANCE_CLASS -> HIGHER
            memory == DeviceMemoryTier.UNKNOWN -> null
            else -> STANDARD
        }

        /**
         * Whether the device counts as a tablet: its whole display (not the
         * app's window) at least 600 dp across the shorter way. A foldable is a
         * phone open or shut: it cools like one, and [Map3DRideTier.base] must
         * not change with the fold, or the step down kept would be lost.
         */
        fun isTablet(displaySmallestWidthDp: Int, hasHinge: Boolean): Boolean =
            displaySmallestWidthDp >= 600 && !hasHinge
    }
}

/** How the sun's shadow map is drawn. */
internal data class Map3DSunShadowPlan(
    /** Texels a side. */
    val mapSize: Int,
    /** Filament's cascades; no tier changes them. */
    val cascades: Int,
    /** The fewest seconds between two drawings of it. */
    val intervalSeconds: Double,
    /** The compares a lit pixel takes. */
    val taps: Int,
    /** Whether the small street furniture casts its shadow too. */
    val streetFurnitureCasts: Boolean,
) {
    companion object {
        const val LOWERED_MAP_SIZE = 1_024
        const val LOWERED_INTERVAL_SECONDS = 1.0
        const val LOWERED_TAPS = 1
    }
}

/**
 * How much the 3D map draws at most while it follows something. Each tier only
 * takes away from what [RenderTier3D.AUTO] draws, never adds. The order is
 * kept on the device ([Map3DRideRecord]): new tiers need a new key.
 */
internal enum class Map3DRideTier(
    /** The most pixels a dp. Changes at once. */
    val mostPixelsPerDp: Float,
    /**
     * How far, against their own distance, trees and shrubs keep their
     * detailed models. They turn simple sooner, never go sooner. Changes at once.
     */
    val vegetationReach: Float,
    /**
     * Decision 2018: a far landmark that looks smaller than this, in dp, is not
     * drawn; 0: every one is. Too small to be seen going. Changes at once.
     */
    val leastLandmarkDp: Float,
) {
    LIGHT(1.5f, 0.45f, 3f),
    STANDARD(2f, 0.7f, 1.5f),
    HIGH(2f, 0.85f, 1f),
    ULTRA(2f, 1f, 0f),
    ;

    /** How far a tree keeps its detailed model, in metres. */
    val treeDetailMetres: Float get() = TREE_DETAIL_METRES * vegetationReach

    /** How far a shrub keeps its detailed model, in metres. */
    val shrubDetailMetres: Float get() = SHRUB_DETAIL_METRES * vegetationReach

    /** One tier down; [LIGHT] stays. */
    val lowered: Map3DRideTier get() = entries[(ordinal - 1).coerceAtLeast(0)]

    /**
     * The share of a screen's pixels each way to draw (Filament's dynamic
     * resolution), on a screen of [density] pixels a dp where the map itself
     * would draw [own] of them.
     */
    fun resolutionScale(density: Float, own: Float = 1f): Float = minOf(own, mostPixelsPerDp / density)

    /**
     * The sun's shadows where the map would draw [plan] (`null`: none).
     * Waits for a station ([Map3DRideAdaptiveQuality.settle]).
     */
    fun sunPlan(plan: Map3DSunShadowPlan?): Map3DSunShadowPlan? = when {
        plan == null -> null
        this >= HIGH -> plan
        this == STANDARD -> plan.copy(streetFurnitureCasts = false)
        else -> plan.copy(
            mapSize = minOf(plan.mapSize, Map3DSunShadowPlan.LOWERED_MAP_SIZE),
            intervalSeconds = maxOf(plan.intervalSeconds, Map3DSunShadowPlan.LOWERED_INTERVAL_SECONDS),
            taps = minOf(plan.taps, Map3DSunShadowPlan.LOWERED_TAPS),
            streetFurnitureCasts = false,
        )
    }

    companion object {
        const val TREE_DETAIL_METRES = 380f
        const val SHRUB_DETAIL_METRES = 200f

        /** Where a device starts: a tablet a tier up from a phone, but for the oldest. */
        fun base(device: Map3DDeviceTier?, isTablet: Boolean): Map3DRideTier = when (device) {
            Map3DDeviceTier.HIGHER -> if (isTablet) ULTRA else HIGH
            Map3DDeviceTier.STANDARD -> if (isTablet) HIGH else STANDARD
            Map3DDeviceTier.LOWER, null -> STANDARD
        }
    }
}

/** A half second's frames, while the map aims for its full rate. */
internal data class Map3DRideLoad(
    val framesPerSecond: Double,
    /** The frames a second aimed for. */
    val aimFps: Int,
    /** A frame's GPU time; 0 when not known. */
    val gpuMilliseconds: Double,
) {
    /** The GPU takes more than its share of a frame's time. */
    val isGpuOver: Boolean get() = gpuMilliseconds > 1_000.0 / aimFps * GPU_BUDGET

    companion object {
        /** 10 ms of a 60 Hz frame's 16.7. */
        const val GPU_BUDGET = 0.6

        /**
         * What [framesPerSecond] say while the map aimed for [targetFps]
         * ([Map3DFramePacer.targetFps]): `null` while the frames are held back
         * on purpose. [gpuFrameNanos] is Filament's `FrameInfo.gpuFrameDuration`,
         * negative while it is not known.
         */
        fun measured(framesPerSecond: Double, targetFps: Int, gpuFrameNanos: Long): Map3DRideLoad? =
            if (targetFps < Map3DFrameRates.FULL_FPS) null
            else Map3DRideLoad(framesPerSecond, targetFps, gpuFrameNanos.coerceAtLeast(0L) / 1_000_000.0)

        /**
         * The middle one of the GPU times known among [nanos], one a frame
         * (Filament gives a negative one for a frame not measured, or not yet);
         * -1 when none is.
         */
        fun medianGpuNanos(nanos: LongArray): Long {
            val known = nanos.filter { it > 0L }.sorted()
            return if (known.isEmpty()) -1L else known[known.size / 2]
        }
    }
}

/** A step down as it is kept on the device, and where it was made. */
internal data class Map3DRideRecord(
    val base: Map3DRideTier,
    val kept: Map3DRideTier,
    /** `System.currentTimeMillis()` of the step down. */
    val steppedDownAtMillis: Long,
    /** The device and its system (`Build.FINGERPRINT`). */
    val system: String,
) {
    fun encode(): String = "${base.ordinal}|${kept.ordinal}|$steppedDownAtMillis|$system"

    companion object {
        /** `null` for anything [encode] would not have written. */
        fun decode(text: String?): Map3DRideRecord? {
            val parts = text?.split('|', limit = 4) ?: return null
            if (parts.size != 4) return null
            return Map3DRideRecord(
                base = tier(parts[0]) ?: return null,
                kept = tier(parts[1]) ?: return null,
                steppedDownAtMillis = parts[2].toLongOrNull()?.takeIf { it > 0L } ?: return null,
                system = parts[3],
            )
        }

        private fun tier(text: String): Map3DRideTier? = text.toIntOrNull()?.let(Map3DRideTier.entries::getOrNull)
    }
}

/**
 * The look of the views that follow something: its tier, and what of it waits
 * for a station. Starts where [store] left off on the same device and
 * [system], else on [base]; [quality] is the player's own choice, not the tier
 * [RuntimeMemoryThermalGuard] makes of it. Main thread only.
 */
internal class Map3DRideAdaptiveQuality(
    val base: Map3DRideTier,
    quality: RenderTier3D,
    private val store: Map3DRideQualityStore,
    private val system: String,
) {
    /** What the camera does. */
    enum class Motion {
        /** Follows nothing: the map's own look, no tier. */
        FREE,

        /** Follows something on its way. */
        MOVING,

        /** Follows a train that stands at a station. */
        STOPPED_AT_STATION,
    }

    /** What changes the light of the whole picture at once, so a change of it is seen as a flash. */
    data class Lighting(
        /** `null`: no sun shadows. */
        val sun: Map3DSunShadowPlan?,
        val drawsGlows: Boolean,
        /** How much the trains' glass and steel mirror, 0 to 1. */
        val trainMirror: Float,
    )

    /** The tier stepped down to, kept from one ride to the next. */
    var kept: Map3DRideTier = base
        private set

    /** The look chosen in Settings: only [RenderTier3D.AUTO] is adapted. */
    var quality: RenderTier3D = quality
        private set

    var motion: Motion = Motion.FREE
        private set

    /** What waits for a station, or for the camera to leave the train. */
    var pendingLighting: Lighting? = null
        private set

    /** When it last stepped down; `null` on [base]. */
    private var steppedDownAtMillis: Long? = null

    /**
     * The lighting drawn; `null` when the next one is taken on the way too: the
     * camera only now goes to the train, or the player has just chosen another look.
     */
    private var lighting: Lighting? = null
    private var heavy = 0
    private var severe = 0

    init {
        if (quality == RenderTier3D.AUTO) {
            val record = Map3DRideRecord.decode(store.load())
            if (record != null && record.base == base && record.system == system && record.kept < base) {
                kept = record.kept
                steppedDownAtMillis = record.steppedDownAtMillis
            }
        } else {
            // Chosen while no map was there to be told.
            store.save(null)
        }
    }

    /** The tier drawn now; `null` while nothing is followed, or the player has chosen a look of their own. */
    val tier: Map3DRideTier? get() = kept.takeIf { motion != Motion.FREE && quality == RenderTier3D.AUTO }

    /** The player chose [quality] in Settings: it shows at once, and a step down from before is forgotten. */
    fun choose(quality: RenderTier3D) {
        if (quality == this.quality) return
        this.quality = quality
        returnToBase()
        lighting = null
    }

    /**
     * The camera does [motion] now, at [nowMillis] (`System.currentTimeMillis()`).
     * A ride that begins a week or more after the last step down tries [base]
     * again. Whether anything changed, so the look is worked out again.
     */
    fun move(motion: Motion, nowMillis: Long): Boolean {
        if (motion == this.motion) return false
        if (this.motion == Motion.FREE) {
            lighting = null
            // A clock set back must not keep the step down for longer.
            steppedDownAtMillis?.let { if (nowMillis < it || nowMillis - it >= RETEST_MILLIS) returnToBase() }
        }
        this.motion = motion
        restartCount()
        return true
    }

    private fun returnToBase() {
        kept = base
        steppedDownAtMillis = null
        restartCount()
        store.save(null)
    }

    private fun restartCount() {
        heavy = 0
        severe = 0
    }

    // MARK: - The ladder

    /**
     * Takes a half second's measurement at [nowMillis]; whether the tier
     * changed (it is kept in [store] already). [load] is `null` while the
     * frames say nothing of the GPU ([Map3DRideLoad.measured], or the scene is
     * still being built). In [powerSave], where the system itself slows the GPU
     * down and the map draws less already, nothing is learned.
     */
    fun record(load: Map3DRideLoad?, thermal: ThermalLevel, powerSave: Boolean, nowMillis: Long): Boolean {
        val tier = tier
        if (tier == null || tier == Map3DRideTier.LIGHT || powerSave) {
            restartCount()
            return false
        }
        val strain = strain(load, thermal)
        heavy = if (strain >= Strain.HEAVY) heavy + 1 else 0
        severe = if (strain >= Strain.SEVERE) severe + 1 else 0
        kept = when {
            severe >= SEVERE_WINDOWS -> Map3DRideTier.LIGHT
            heavy >= HEAVY_WINDOWS -> tier.lowered
            else -> return false
        }
        steppedDownAtMillis = nowMillis
        restartCount()
        store.save(Map3DRideRecord(base, kept, nowMillis, system).encode())
        return true
    }

    // MARK: - What waits for a station

    /**
     * The lighting to draw when the map's own look, the heat and the load ask
     * for [wanted]: that, taken down to the tier's; but on the way the one
     * drawn already, the new one kept in [pendingLighting]. A critically hot
     * phone does not wait.
     */
    fun settle(wanted: Lighting, thermal: ThermalLevel): Lighting {
        val asked = tier?.let { wanted.copy(sun = it.sunPlan(wanted.sun)) } ?: wanted
        val drawn = lighting
        if (drawn != null && motion == Motion.MOVING && thermal < ThermalLevel.CRITICAL) {
            pendingLighting = asked.takeIf { it != drawn }
            return drawn
        }
        lighting = asked
        pendingLighting = null
        return asked
    }

    /** How a half second went. */
    private enum class Strain { NONE, HEAVY, SEVERE }

    companion object {
        /** How long a step down is kept before the base tier is tried again. */
        const val RETEST_MILLIS = 7L * 24 * 60 * 60 * 1_000

        /** The half seconds in a row the phone cannot keep up, or is hot, before a step down: 10 s. */
        const val HEAVY_WINDOWS = 20

        /** The half seconds in a row far behind, or critically hot, before the drop to [Map3DRideTier.LIGHT]: 3 s. */
        const val SEVERE_WINDOWS = 6

        /**
         * Frames missed count only with the GPU over its budget: a tier spares
         * nothing else, and the game's own work at a high speed would step the
         * look down for a week.
         */
        private fun strain(load: Map3DRideLoad?, thermal: ThermalLevel): Strain {
            val gpu = load?.takeIf { it.isGpuOver }
            return when {
                thermal >= ThermalLevel.CRITICAL -> Strain.SEVERE
                gpu != null && gpu.framesPerSecond < gpu.aimFps * 0.5 -> Strain.SEVERE
                thermal >= ThermalLevel.SEVERE -> Strain.HEAVY
                gpu != null && gpu.framesPerSecond < gpu.aimFps * 0.75 -> Strain.HEAVY
                else -> Strain.NONE
            }
        }

        /**
         * What the camera does while it follows something ([isFollowing]) or
         * not. [trainId] is the train followed, `null` for anything that runs
         * without stops of a timetable (a bus, a cable car, a ferry, a plane):
         * that counts as on its way until it is left. [train] is the newest
         * state read of a train, which may still be another one's. A train held
         * at a signal is on its way.
         */
        fun rideMotion(isFollowing: Boolean, trainId: Long?, train: TrainFollowState?): Motion = when {
            !isFollowing -> Motion.FREE
            trainId != null && train?.trainId == trainId && train.isWaitingAtStation -> Motion.STOPPED_AT_STATION
            else -> Motion.MOVING
        }
    }
}

/**
 * Decision 2018: everything the 3D map tells Filament of its look, worked out
 * in one place without Filament. [sun] has been through
 * [Map3DRideAdaptiveQuality.settle], so it never changes while a followed
 * train is on its way; the rest changes at once.
 */
internal data class Map3DFilamentLook(
    /** The tier the guard of decision 1769 lets the map draw: its smoothing, dithering and frame rate. */
    val tier: RenderTier3D,
    /** The share of the screen's pixels each way. */
    val resolutionScale: Float,
    /** [Map3DRideTier.leastLandmarkDp]; 0 while nothing is followed. */
    val leastLandmarkDp: Float,
    /** `null`: no sun shadows. */
    val sun: Map3DSunShadowPlan?,
) {
    companion object {
        /** Texels a side of the shadow map the map itself draws on standard 6 GB+ devices. */
        const val SHADOW_MAP_SIZE = 2_048

        /** Texels a side of the shadow map on 4 GB low-RAM devices (decision 2602). */
        const val LOW_RAM_SHADOW_MAP_SIZE = Map3DSunShadowPlan.LOWERED_MAP_SIZE

        /**
         * Texels a side of the sun shadow map for [memory] and [cascades].
         *
         * Decision 2602: 4 GB devices ([DeviceMemoryTier.LOW_RAM_4GB], which
         * [RuntimeMemoryThermalGuard] also pairs with `cascades <= SHADOW_CASCADES_LOW_RAM`)
         * cap the shadow map at [LOW_RAM_SHADOW_MAP_SIZE] (1024), cutting shadow VRAM by 75%
         * (~12–16 MiB) while leaving 6 GB+ devices at [SHADOW_MAP_SIZE] (2048).
         */
        fun shadowMapSize(
            memory: DeviceMemoryTier,
            cascades: Int = RuntimeMemoryThermalGuard.SHADOW_CASCADES_STANDARD,
        ): Int = when {
            memory == DeviceMemoryTier.LOW_RAM_4GB -> LOW_RAM_SHADOW_MAP_SIZE
            memory == DeviceMemoryTier.UNKNOWN && cascades <= RuntimeMemoryThermalGuard.SHADOW_CASCADES_LOW_RAM ->
                LOW_RAM_SHADOW_MAP_SIZE
            else -> SHADOW_MAP_SIZE
        }

        /**
         * The look now. [chosen] is the player's own choice and [effective] what
         * the guard makes of it on a hot phone or one short of memory, with
         * [cascades] of shadow. Tells [ride] of a new choice.
         */
        fun of(
            ride: Map3DRideAdaptiveQuality,
            chosen: RenderTier3D,
            effective: RenderTier3D,
            cascades: Int,
            thermal: ThermalLevel,
            density: Float,
            memory: DeviceMemoryTier = DeviceMemoryTier.UNKNOWN,
        ): Map3DFilamentLook {
            ride.choose(chosen)
            // What it draws of what a tier may lower. The map has no switch for its
            // glows and always mirrors whole, so neither ever changes.
            val lighting = ride.settle(
                Map3DRideAdaptiveQuality.Lighting(ownSun(effective, cascades, memory), drawsGlows = true, trainMirror = 1f),
                thermal,
            )
            val own = ownScale(effective)
            return Map3DFilamentLook(
                tier = effective,
                resolutionScale = ride.tier?.resolutionScale(tierDensity(density), own) ?: own,
                leastLandmarkDp = ride.tier?.leastLandmarkDp ?: 0f,
                sun = lighting.sun,
            )
        }

        /**
         * Filament redraws its shadow map every frame, and its Java interface has
         * no setting for the compares a pixel takes; no street furniture is drawn.
         */
        private fun ownSun(tier: RenderTier3D, cascades: Int, memory: DeviceMemoryTier): Map3DSunShadowPlan? =
            if (tier == RenderTier3D.LOW_POWER) null
            else Map3DSunShadowPlan(
                mapSize = shadowMapSize(memory, cascades),
                cascades = cascades.coerceIn(1, 4),
                intervalSeconds = 0.0,
                taps = Map3DSunShadowPlan.LOWERED_TAPS,
                streetFurnitureCasts = false,
            )

        private fun ownScale(tier: RenderTier3D): Float = when (tier) {
            RenderTier3D.AUTO -> 1f
            RenderTier3D.BALANCED -> 0.85f
            RenderTier3D.LOW_POWER -> 0.72f
        }

        /**
         * On iOS the map never draws more than 2 pixels a point, so only
         * [Map3DRideTier.LIGHT] draws fewer. This map draws all a screen has, 3 a
         * dp or more: the tiers are measured as if that were 2, or the picture
         * would turn softer as soon as a train is followed.
         */
        private fun tierDensity(density: Float): Float =
            if (density.isFinite() && density > 0f) minOf(density, Map3DRideTier.ULTRA.mostPixelsPerDp) else 1f
    }
}

/** Decision 2018: which far landmarks a [Map3DRideTier] leaves out. */
internal object Map3DFarLandmark {
    /** One left out comes back only this much larger, so it does not flicker at the edge. */
    const val RETURN_SHARE = 1.1f

    /** How many dp something 1 m wide at 1 m takes on a view [heightPx] high through a lens of [lensDegrees] up and down. */
    fun dpPerRadian(heightPx: Int, density: Float, lensDegrees: Float): Float =
        (heightPx / density / (2.0 * tan(Math.toRadians(lensDegrees / 2.0)))).toFloat()

    /**
     * Whether to draw one [metres] across, [away] metres from the eye, where
     * [leastDp] is the least that is drawn. Drawn whenever that cannot be told.
     */
    fun isDrawn(wasDrawn: Boolean, metres: Float, away: Double, dpPerRadian: Float, leastDp: Float): Boolean {
        if (leastDp <= 0f || !(away > 0.0)) return true
        val dp = metres * dpPerRadian / away
        if (!dp.isFinite()) return true
        return dp >= if (wasDrawn) leastDp else leastDp * RETURN_SHARE
    }
}

/**
 * Decision 2018: the half second of frames [Map3DRideAdaptiveQuality.record]
 * judges. Frames at two rates in one would read as frames that cannot keep up,
 * so the lowest rate aimed for counts. Main thread only.
 */
internal class Map3DRideWindow {
    private var lowestTargetFps = Int.MAX_VALUE

    /** A display refresh came while the map aimed for [targetFps], drawn or not. */
    fun aimed(targetFps: Int) {
        lowestTargetFps = minOf(lowestTargetFps, targetFps)
    }

    fun restart() {
        lowestTargetFps = Int.MAX_VALUE
    }

    /** What [frames] drawn in [elapsedNanos] say; `null`: nothing (see [Map3DRideLoad.measured]), or there is no land yet. */
    fun load(frames: Int, elapsedNanos: Long, gpuFrameNanos: Long, hasLand: Boolean): Map3DRideLoad? {
        if (!hasLand || elapsedNanos <= 0L || lowestTargetFps == Int.MAX_VALUE) return null
        return Map3DRideLoad.measured(frames * 1_000_000_000.0 / elapsedNanos, lowestTargetFps, gpuFrameNanos)
    }
}
