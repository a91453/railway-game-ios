package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DCameraFollowClippingRegistry as Spec

/*
 * Decision 2046: iOS's decision 1514 engine
 * (Sources/GamePresentation/Map3DCameraFollowClippingEngine.swift), rule by
 * rule the same. Every function is pure and works on whole numbers alone, so it
 * may be called from any thread. Division truncates toward zero, as Swift's `/`
 * does.
 *
 * Where a sum would leave 64 bits Swift stops the app and Kotlin wraps round:
 * check a height or a place read from a `Float` is finite before rounding it.
 */

/** What rule 1 did to the eye's height. */
internal enum class Map3DCameraGroundOutcome(val rawValue: String) {
    /** The wanted height was safe. */
    CLEAR("clear"),

    /** Raised to the floor over the highest surface. */
    CLAMPED_ABOVE_SURFACE("clampedAboveSurface"),

    /** Lowered under a deck overhead. */
    CLAMPED_BELOW_DECK("clampedBelowDeck"),

    /** The gap under the deck could not hold the eye: it left over the deck. */
    ESCAPE_ABOVE_VIADUCT("escapeAboveViaduct"),
}

internal data class Map3DCameraGroundResult(
    /** The highest of the terrain, the water and the viaduct deck under the eye. */
    val surfaceMm: Long,
    /** [surfaceMm] + `SURFACE_FLOOR_OFFSET_MM`. */
    val floorMm: Long,
    /** From the surface to the underside of the deck overhead; `null` with none. */
    val gapMm: Long?,
    val outcome: Map3DCameraGroundOutcome,
    val altitudeMm: Long,
    /** [altitudeMm] less the wanted height: negative when lowered under a deck. */
    val liftDeltaMm: Long,
)

/** Rule 2's four phases. */
internal enum class Map3DCameraTunnelPhase(val rawValue: String) {
    OUTSIDE_OPEN_AIR("outsideOpenAir"),
    APPROACHING_PORTAL("approachingPortal"),
    INSIDE_TUNNEL_OVERLOOK("insideTunnelOverlook"),
    EXITING_PORTAL("exitingPortal"),
}

/** What the overlook height inside a tunnel stands on. */
internal enum class Map3DCameraOverlookBase(val rawValue: String) {
    RIDGE("ridge"),
    TRACK("track"),
}

internal data class Map3DCameraTunnelResult(
    val phase: Map3DCameraTunnelPhase,
    /** How far into the portal's window, 0 (open air) to 1000 (at or in it). */
    val progressPermille: Long,
    /** The boom as a share of the follow boom. */
    val boomPermille: Long,
    val pitchDecideg: Long,
    /** Inside, the lowest the eye may be; `null` outside. */
    val minAltitudeMm: Long?,
    val overlookBase: Map3DCameraOverlookBase?,
)

internal data class Map3DCameraBoomResult(
    val boomMm: Long,
    val pullbackTriggered: Boolean,
    val pullbackDeltaMm: Long,
    val elevatePitchOverride: Boolean,
    val pitchDecideg: Long,
)

/** How a frame moves toward its target. */
internal enum class Map3DCameraTargetTransition(val rawValue: String) {
    /** The ordinary follow: damped by the mode's gain. */
    CONTINUOUS_DAMP("continuousDamp"),

    /** A target some way off (another train nearby): damped by the slower glide gain. */
    GLIDE_TRANSITION("glideTransition"),

    /** A target far off (another city): cut to it through black. */
    CUT_WITH_FADE("cutWithFade"),
}

internal data class Map3DCameraDampingResult(
    /** The frame's step after holding it to `MIN_DT_MS..MAX_DT_MS`. */
    val dtMs: Long,
    val transition: Map3DCameraTargetTransition,
    val alphaPermille: Long,
    val focusXMm: Long,
    val focusYMm: Long,
    val focusZMm: Long,
    /** The shortest way round to the target's heading, -1799..1800. */
    val yawDeltaDecideg: Long,
    val yawStepDecideg: Long,
    val yawClamped: Boolean,
    val yawDecideg: Long,
    val fadeMs: Long,
)

/** Decision 1514's engine. */
internal object Map3DCameraFollowClippingEngine {
    // Rule 1, the clearance envelope

    fun resolveGround(input: Map3DCameraGroundInput): Map3DCameraGroundResult {
        var surface = input.terrainHeightMm
        if (input.waterSurfaceMm != null) surface = max(surface, input.waterSurfaceMm)
        if (input.viaductDeckMm != null) surface = max(surface, input.viaductDeckMm)
        val floor = surface + Spec.SURFACE_FLOOR_OFFSET_MM
        val desired = input.desiredAltitudeMm

        fun result(gap: Long?, outcome: Map3DCameraGroundOutcome, altitude: Long) =
            Map3DCameraGroundResult(surface, floor, gap, outcome, altitude, liftDeltaMm = altitude - desired)

        val bottom = input.overheadDeckBottomMm
        if (bottom == null || bottom <= surface) {
            return if (desired < floor) {
                result(null, Map3DCameraGroundOutcome.CLAMPED_ABOVE_SURFACE, floor)
            } else {
                result(null, Map3DCameraGroundOutcome.CLEAR, desired)
            }
        }
        val top = max(bottom, input.overheadDeckTopMm ?: bottom)
        val gap = bottom - surface
        val overDeck = top + Spec.SURFACE_FLOOR_OFFSET_MM
        if (desired >= bottom) {
            // At or over the deck's underside: the deck is the surface.
            return if (desired < overDeck) {
                result(gap, Map3DCameraGroundOutcome.ESCAPE_ABOVE_VIADUCT, overDeck)
            } else {
                result(gap, Map3DCameraGroundOutcome.CLEAR, desired)
            }
        }
        if (gap < Spec.MIN_SANDWICH_GAP_MM) {
            return result(gap, Map3DCameraGroundOutcome.ESCAPE_ABOVE_VIADUCT, max(desired, overDeck))
        }
        val ceiling = bottom - Spec.OVERHEAD_CLEARANCE_MM
        if (desired < floor) return result(gap, Map3DCameraGroundOutcome.CLAMPED_ABOVE_SURFACE, floor)
        if (desired > ceiling) return result(gap, Map3DCameraGroundOutcome.CLAMPED_BELOW_DECK, ceiling)
        return result(gap, Map3DCameraGroundOutcome.CLEAR, desired)
    }

    // Rule 2, the tunnel portal

    fun tunnelPhase(input: Map3DCameraTunnelInput): Map3DCameraTunnelPhase {
        // A negative distance outside is contradictory input: take the safe side.
        if (input.isInsideTunnel || input.distanceToPortalMm < 0) return Map3DCameraTunnelPhase.INSIDE_TUNNEL_OVERLOOK
        if (input.portalAhead) {
            return if (input.distanceToPortalMm < Spec.APPROACH_WINDOW_MM) {
                Map3DCameraTunnelPhase.APPROACHING_PORTAL
            } else {
                Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR
            }
        }
        return if (input.distanceToPortalMm < Spec.EXIT_WINDOW_MM) {
            Map3DCameraTunnelPhase.EXITING_PORTAL
        } else {
            Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR
        }
    }

    fun resolveTunnel(input: Map3DCameraTunnelInput): Map3DCameraTunnelResult {
        val base = clampPitch(input.basePitchDecideg)
        val phase = tunnelPhase(input)
        val progress = when (phase) {
            Map3DCameraTunnelPhase.OUTSIDE_OPEN_AIR -> 0L
            Map3DCameraTunnelPhase.APPROACHING_PORTAL ->
                (Spec.APPROACH_WINDOW_MM - input.distanceToPortalMm) * Spec.PERMILLE_SCALE / Spec.APPROACH_WINDOW_MM
            Map3DCameraTunnelPhase.EXITING_PORTAL ->
                (Spec.EXIT_WINDOW_MM - input.distanceToPortalMm) * Spec.PERMILLE_SCALE / Spec.EXIT_WINDOW_MM
            Map3DCameraTunnelPhase.INSIDE_TUNNEL_OVERLOOK -> Spec.PERMILLE_SCALE
        }
        val boom = Spec.PERMILLE_SCALE - progress * (Spec.PERMILLE_SCALE - Spec.TUNNEL_BOOM_FLOOR_PERMILLE) / Spec.PERMILLE_SCALE
        if (phase != Map3DCameraTunnelPhase.INSIDE_TUNNEL_OVERLOOK) {
            val pitch = clampPitch(base + progress * Spec.TUNNEL_PITCH_BOOST_DECIDEG / Spec.PERMILLE_SCALE)
            return Map3DCameraTunnelResult(phase, progress, boom, pitch, minAltitudeMm = null, overlookBase = null)
        }
        val ridge = input.ridgeHeightMm
        val overlookBase: Map3DCameraOverlookBase
        val baseHeight: Long
        if (ridge != null && ridge >= input.trackHeightMm) {
            overlookBase = Map3DCameraOverlookBase.RIDGE
            baseHeight = ridge
        } else {
            overlookBase = Map3DCameraOverlookBase.TRACK
            baseHeight = input.trackHeightMm
        }
        return Map3DCameraTunnelResult(
            phase, progress, boom,
            pitchDecideg = max(base, Spec.TUNNEL_OVERLOOK_PITCH_DECIDEG),
            minAltitudeMm = baseHeight + Spec.TUNNEL_OVERLOOK_CLEARANCE_MM,
            overlookBase = overlookBase,
        )
    }

    // Rule 3, the boom pullback

    fun resolveBoom(input: Map3DCameraBoomInput): Map3DCameraBoomResult {
        val base = clampPitch(input.basePitchDecideg)
        val obstacle = input.nearestObstacleMm
        if (obstacle == null || obstacle >= input.desiredBoomMm + Spec.BUILDING_MARGIN_MM) {
            return Map3DCameraBoomResult(
                input.desiredBoomMm, pullbackTriggered = false, pullbackDeltaMm = 0, elevatePitchOverride = false, pitchDecideg = base,
            )
        }
        val candidate = obstacle - Spec.BUILDING_MARGIN_MM
        val boom = min(input.desiredBoomMm, max(Spec.MIN_SAFE_BOOM_MM, candidate))
        val canyon = candidate < Spec.MIN_SAFE_BOOM_MM
        return Map3DCameraBoomResult(
            boom, pullbackTriggered = true, pullbackDeltaMm = input.desiredBoomMm - boom, elevatePitchOverride = canyon,
            pitchDecideg = if (canyon) max(base, Spec.CANYON_OVERRIDE_PITCH_DECIDEG) else base,
        )
    }

    // Rule 4, damping and the yaw rate limit

    fun clampDt(dtMs: Long): Long = min(max(dtMs, Spec.MIN_DT_MS), Spec.MAX_DT_MS)

    fun alphaPermille(dtMs: Long, gainPermille: Long): Long =
        min(Spec.PERMILLE_SCALE, clampDt(dtMs) * gainPermille / Spec.PERMILLE_SCALE)

    /** A heading in 0 until 3600. */
    fun normalizeYaw(decideg: Long): Long {
        val rest = decideg % Spec.FULL_CIRCLE_DECIDEG
        return if (rest < 0) rest + Spec.FULL_CIRCLE_DECIDEG else rest
    }

    /** The shortest turn, in -1799..1800: an exact half turn goes the positive way (clockwise). */
    fun shortestYawDelta(from: Long, to: Long): Long {
        val delta = normalizeYaw(to - from)
        return if (delta > Spec.HALF_CIRCLE_DECIDEG) delta - Spec.FULL_CIRCLE_DECIDEG else delta
    }

    /**
     * The most the heading turns in one step of [dtMs]: truncated, so the rate
     * is never passed (a step under 2 ms holds the heading).
     */
    fun maxYawStep(dtMs: Long): Long = Spec.MAX_YAW_RATE_DECIDEG_PER_SEC * clampDt(dtMs) / Spec.MS_PER_SECOND

    /**
     * [alphaPermille] of [delta], truncated, but at least one unit toward a
     * target not yet reached, so the damping always arrives.
     */
    fun dampedStep(delta: Long, alphaPermille: Long): Long {
        if (delta == 0L) return 0
        val step = delta * alphaPermille / Spec.PERMILLE_SCALE
        if (step != 0L) return step
        return if (delta > 0) 1 else -1
    }

    /** Whether the target moved continuously, some way, or far. */
    fun classifyJump(dxMm: Long, dyMm: Long, dzMm: Long): Map3DCameraTargetTransition {
        val cut = Spec.CUT_WITH_FADE_THRESHOLD_MM
        // Any axis past the cut threshold is a cut; the squares are then
        // under 3 × 5e6² and cannot overflow.
        if (abs(dxMm) > cut || abs(dyMm) > cut || abs(dzMm) > cut) return Map3DCameraTargetTransition.CUT_WITH_FADE
        val squared = dxMm * dxMm + dyMm * dyMm + dzMm * dzMm
        if (squared > cut * cut) return Map3DCameraTargetTransition.CUT_WITH_FADE
        if (squared > Spec.SNAP_TELEPORT_THRESHOLD_MM * Spec.SNAP_TELEPORT_THRESHOLD_MM) {
            return Map3DCameraTargetTransition.GLIDE_TRANSITION
        }
        return Map3DCameraTargetTransition.CONTINUOUS_DAMP
    }

    fun step(input: Map3DCameraDampingInput): Map3DCameraDampingResult {
        val dt = clampDt(input.dtMs)
        val dx = input.targetXMm - input.focusXMm
        val dy = input.targetYMm - input.focusYMm
        val dz = input.targetZMm - input.focusZMm
        val yaw = normalizeYaw(input.yawDecideg)
        val targetYaw = normalizeYaw(input.targetYawDecideg)
        val yawDelta = shortestYawDelta(from = yaw, to = targetYaw)
        val transition = classifyJump(dx, dy, dz)
        if (transition == Map3DCameraTargetTransition.CUT_WITH_FADE) {
            return Map3DCameraDampingResult(
                dt, transition, alphaPermille = Spec.PERMILLE_SCALE,
                focusXMm = input.targetXMm, focusYMm = input.targetYMm, focusZMm = input.targetZMm,
                yawDeltaDecideg = yawDelta, yawStepDecideg = yawDelta, yawClamped = false, yawDecideg = targetYaw,
                fadeMs = Spec.CUT_FADE_DURATION_MS,
            )
        }
        val gain = if (transition == Map3DCameraTargetTransition.GLIDE_TRANSITION) {
            Spec.GLIDE_DAMPING_GAIN_PERMILLE
        } else {
            Spec.dampingGainPermille(input.mode)
        }
        val alpha = alphaPermille(dt, gain)
        val wanted = dampedStep(yawDelta, alpha)
        val limit = maxYawStep(dt)
        val yawStep = min(max(wanted, -limit), limit)
        return Map3DCameraDampingResult(
            dt, transition, alpha,
            focusXMm = input.focusXMm + dampedStep(dx, alpha),
            focusYMm = input.focusYMm + dampedStep(dy, alpha),
            focusZMm = input.focusZMm + dampedStep(dz, alpha),
            yawDeltaDecideg = yawDelta, yawStepDecideg = yawStep, yawClamped = yawStep != wanted,
            yawDecideg = normalizeYaw(yaw + yawStep), fadeMs = 0,
        )
    }

    // The worked cases

    private fun clampPitch(decideg: Long): Long = min(max(decideg, 0), Spec.STRAIGHT_DOWN_PITCH_DECIDEG)

    /** The case's output line, in the format decision 1514 and its audit print. */
    fun line(item: Map3DCameraClipCase): String = when (val input = item.input) {
        is Map3DCameraGroundInput -> {
            val r = resolveGround(input)
            "${item.id} ground mode=${input.mode.rawValue} surface=${r.surfaceMm} floor=${r.floorMm} " +
                "gap=${r.gapMm ?: "-"} outcome=${r.outcome.rawValue} altitude=${r.altitudeMm} lift=${r.liftDeltaMm}"
        }
        is Map3DCameraTunnelInput -> {
            val r = resolveTunnel(input)
            "${item.id} tunnel phase=${r.phase.rawValue} progress=${r.progressPermille} boom=${r.boomPermille} " +
                "pitch=${r.pitchDecideg} minAltitude=${r.minAltitudeMm ?: "-"} base=${r.overlookBase?.rawValue ?: "-"}"
        }
        is Map3DCameraBoomInput -> {
            val r = resolveBoom(input)
            "${item.id} boom boom=${r.boomMm} pullback=${r.pullbackTriggered} delta=${r.pullbackDeltaMm} " +
                "override=${r.elevatePitchOverride} pitch=${r.pitchDecideg}"
        }
        is Map3DCameraDampingInput -> {
            val r = step(input)
            "${item.id} damping mode=${input.mode.rawValue} dt=${r.dtMs} transition=${r.transition.rawValue} " +
                "alpha=${r.alphaPermille} focus=${r.focusXMm},${r.focusYMm},${r.focusZMm} yawDelta=${r.yawDeltaDecideg} " +
                "yawStep=${r.yawStepDecideg} yawClamped=${r.yawClamped} yaw=${r.yawDecideg} fade=${r.fadeMs}"
        }
    }

    /** Every case's line, in order. */
    fun allLines(): List<String> = Spec.CASES.map(::line)

    /**
     * The cases whose computed line is not the registry's, as "expected /
     * computed" pairs; empty when all sixteen agree. [cases] is an argument only
     * so that a test can hand over a wrong one.
     */
    fun mismatches(cases: List<Map3DCameraClipCase> = Spec.CASES): List<String> = cases.mapNotNull { item ->
        val computed = line(item)
        if (computed == item.expectedLine) null else "${item.expectedLine} / $computed"
    }
}
