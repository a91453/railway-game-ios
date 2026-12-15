import Foundation

// Decision 1514: the integer arithmetic of the camera's clearance envelope,
// tunnel-portal transition, boom pullback and damping. Every function is
// pure and works on `Int` alone (millimetres, tenths of a degree,
// milliseconds, thousandths), so two runs on any machine give the same
// numbers. Division truncates toward zero, as Swift's `/` does; the audit
// script (`tools/map3d-preview/camera_follow_clipping_audit.py`) does the
// same and checks the sixteen worked cases word for word.

/// What rule 1 did to the eye's height.
public enum Map3DCameraGroundOutcome: String, CaseIterable, Sendable, Equatable, Codable {
    /// The wanted height was safe.
    case clear
    /// Raised to the floor over the highest surface.
    case clampedAboveSurface
    /// Lowered under a deck overhead.
    case clampedBelowDeck
    /// The gap under the deck could not hold the eye: it left over the deck.
    case escapeAboveViaduct
}

public struct Map3DCameraGroundResult: Sendable, Equatable, Codable {
    /// The highest of the terrain, the water and the viaduct deck under the eye.
    public let surfaceMm: Int
    /// `surfaceMm + surfaceFloorOffsetMm`.
    public let floorMm: Int
    /// From the surface to the underside of the deck overhead; `nil` with none.
    public let gapMm: Int?
    public let outcome: Map3DCameraGroundOutcome
    public let altitudeMm: Int
    /// `altitudeMm - desiredAltitudeMm`: negative when lowered under a deck.
    public let liftDeltaMm: Int
}

/// Rule 2's four phases.
public enum Map3DCameraTunnelPhase: String, CaseIterable, Sendable, Equatable, Codable {
    case outsideOpenAir
    case approachingPortal
    case insideTunnelOverlook
    case exitingPortal
}

/// What the overlook height inside a tunnel stands on.
public enum Map3DCameraOverlookBase: String, CaseIterable, Sendable, Equatable, Codable {
    case ridge
    case track
}

public struct Map3DCameraTunnelResult: Sendable, Equatable, Codable {
    public let phase: Map3DCameraTunnelPhase
    /// How far into the portal's window, 0 (open air) to 1000 (at or in it).
    public let progressPermille: Int
    /// The boom as a share of the follow boom.
    public let boomPermille: Int
    public let pitchDecideg: Int
    /// Inside, the lowest the eye may be; `nil` outside.
    public let minAltitudeMm: Int?
    public let overlookBase: Map3DCameraOverlookBase?
}

public struct Map3DCameraBoomResult: Sendable, Equatable, Codable {
    public let boomMm: Int
    public let pullbackTriggered: Bool
    public let pullbackDeltaMm: Int
    public let elevatePitchOverride: Bool
    public let pitchDecideg: Int
}

/// How a frame moves toward its target.
public enum Map3DCameraTargetTransition: String, CaseIterable, Sendable, Equatable, Codable {
    /// The ordinary follow: damped by the mode's gain.
    case continuousDamp
    /// A target some way off (another train nearby): damped by the slower glide gain.
    case glideTransition
    /// A target far off (another city): cut to it through black.
    case cutWithFade
}

public struct Map3DCameraDampingResult: Sendable, Equatable, Codable {
    /// The frame's step after holding it to `minDtMs ... maxDtMs`.
    public let dtMs: Int
    public let transition: Map3DCameraTargetTransition
    public let alphaPermille: Int
    public let focusXMm: Int
    public let focusYMm: Int
    public let focusZMm: Int
    /// The shortest way round to the target's heading, `-1_799 ... 1_800`.
    public let yawDeltaDecideg: Int
    public let yawStepDecideg: Int
    public let yawClamped: Bool
    public let yawDecideg: Int
    public let fadeMs: Int
}

/// Decision 1514's engine.
public enum Map3DCameraFollowClippingEngine {
    private typealias Spec = Map3DCameraFollowClippingRegistry

    // MARK: Rule 1, the clearance envelope

    public static func resolveGround(_ input: Map3DCameraGroundInput) -> Map3DCameraGroundResult {
        var surface = input.terrainHeightMm
        if let water = input.waterSurfaceMm { surface = max(surface, water) }
        if let deck = input.viaductDeckMm { surface = max(surface, deck) }
        let floor = surface + Spec.surfaceFloorOffsetMm
        let desired = input.desiredAltitudeMm

        func result(_ gap: Int?, _ outcome: Map3DCameraGroundOutcome, _ altitude: Int) -> Map3DCameraGroundResult {
            Map3DCameraGroundResult(surfaceMm: surface, floorMm: floor, gapMm: gap, outcome: outcome,
                                    altitudeMm: altitude, liftDeltaMm: altitude - desired)
        }

        guard let bottom = input.overheadDeckBottomMm, bottom > surface else {
            return desired < floor ? result(nil, .clampedAboveSurface, floor) : result(nil, .clear, desired)
        }
        let top = max(bottom, input.overheadDeckTopMm ?? bottom)
        let gap = bottom - surface
        let overDeck = top + Spec.surfaceFloorOffsetMm
        if desired >= bottom {
            // At or over the deck's underside: the deck is the surface.
            return desired < overDeck ? result(gap, .escapeAboveViaduct, overDeck) : result(gap, .clear, desired)
        }
        if gap < Spec.minSandwichGapMm {
            return result(gap, .escapeAboveViaduct, max(desired, overDeck))
        }
        let ceiling = bottom - Spec.overheadClearanceMm
        if desired < floor { return result(gap, .clampedAboveSurface, floor) }
        if desired > ceiling { return result(gap, .clampedBelowDeck, ceiling) }
        return result(gap, .clear, desired)
    }

    // MARK: Rule 2, the tunnel portal

    public static func tunnelPhase(_ input: Map3DCameraTunnelInput) -> Map3DCameraTunnelPhase {
        // A negative distance outside is contradictory input: take the safe side.
        if input.isInsideTunnel || input.distanceToPortalMm < 0 { return .insideTunnelOverlook }
        if input.portalAhead {
            return input.distanceToPortalMm < Spec.approachWindowMm ? .approachingPortal : .outsideOpenAir
        }
        return input.distanceToPortalMm < Spec.exitWindowMm ? .exitingPortal : .outsideOpenAir
    }

    public static func resolveTunnel(_ input: Map3DCameraTunnelInput) -> Map3DCameraTunnelResult {
        let base = clampPitch(input.basePitchDecideg)
        let phase = tunnelPhase(input)
        let progress: Int
        switch phase {
        case .outsideOpenAir:
            progress = 0
        case .approachingPortal:
            progress = (Spec.approachWindowMm - input.distanceToPortalMm) * Spec.permilleScale / Spec.approachWindowMm
        case .exitingPortal:
            progress = (Spec.exitWindowMm - input.distanceToPortalMm) * Spec.permilleScale / Spec.exitWindowMm
        case .insideTunnelOverlook:
            progress = Spec.permilleScale
        }
        let boom = Spec.permilleScale - progress * (Spec.permilleScale - Spec.tunnelBoomFloorPermille) / Spec.permilleScale
        guard phase == .insideTunnelOverlook else {
            let pitch = clampPitch(base + progress * Spec.tunnelPitchBoostDecideg / Spec.permilleScale)
            return Map3DCameraTunnelResult(phase: phase, progressPermille: progress, boomPermille: boom,
                                           pitchDecideg: pitch, minAltitudeMm: nil, overlookBase: nil)
        }
        let overlookBase: Map3DCameraOverlookBase
        let baseHeight: Int
        if let ridge = input.ridgeHeightMm, ridge >= input.trackHeightMm {
            overlookBase = .ridge
            baseHeight = ridge
        } else {
            overlookBase = .track
            baseHeight = input.trackHeightMm
        }
        return Map3DCameraTunnelResult(phase: phase, progressPermille: progress, boomPermille: boom,
                                       pitchDecideg: max(base, Spec.tunnelOverlookPitchDecideg),
                                       minAltitudeMm: baseHeight + Spec.tunnelOverlookClearanceMm,
                                       overlookBase: overlookBase)
    }

    // MARK: Rule 3, the boom pullback

    public static func resolveBoom(_ input: Map3DCameraBoomInput) -> Map3DCameraBoomResult {
        let base = clampPitch(input.basePitchDecideg)
        guard let obstacle = input.nearestObstacleMm, obstacle < input.desiredBoomMm + Spec.buildingMarginMm else {
            return Map3DCameraBoomResult(boomMm: input.desiredBoomMm, pullbackTriggered: false, pullbackDeltaMm: 0,
                                         elevatePitchOverride: false, pitchDecideg: base)
        }
        let candidate = obstacle - Spec.buildingMarginMm
        let boom = min(input.desiredBoomMm, max(Spec.minSafeBoomMm, candidate))
        let canyon = candidate < Spec.minSafeBoomMm
        return Map3DCameraBoomResult(boomMm: boom, pullbackTriggered: true, pullbackDeltaMm: input.desiredBoomMm - boom,
                                     elevatePitchOverride: canyon,
                                     pitchDecideg: canyon ? max(base, Spec.canyonOverridePitchDecideg) : base)
    }

    // MARK: Rule 4, damping and the yaw rate limit

    public static func clampDt(_ dtMs: Int) -> Int {
        min(max(dtMs, Spec.minDtMs), Spec.maxDtMs)
    }

    public static func alphaPermille(dtMs: Int, gainPermille: Int) -> Int {
        min(Spec.permilleScale, clampDt(dtMs) * gainPermille / Spec.permilleScale)
    }

    /// A heading in `0 ..< 3_600`.
    public static func normalizeYaw(_ decideg: Int) -> Int {
        let rest = decideg % Spec.fullCircleDecideg
        return rest < 0 ? rest + Spec.fullCircleDecideg : rest
    }

    /// The shortest turn from `from` to `to`, in `-1_799 ... 1_800`: an
    /// exact half turn goes the positive way (clockwise).
    public static func shortestYawDelta(from: Int, to: Int) -> Int {
        let delta = normalizeYaw(to - from)
        return delta > Spec.halfCircleDecideg ? delta - Spec.fullCircleDecideg : delta
    }

    /// The most the heading turns in one step of `dtMs`: truncated, so the
    /// rate is never passed (a step under 2 ms holds the heading).
    public static func maxYawStep(dtMs: Int) -> Int {
        Spec.maxYawRateDecidegPerSec * clampDt(dtMs) / Spec.msPerSecond
    }

    /// `alphaPermille` of `delta`, truncated, but at least one unit toward a
    /// target not yet reached, so the damping always arrives.
    public static func dampedStep(_ delta: Int, alphaPermille: Int) -> Int {
        if delta == 0 { return 0 }
        let step = delta * alphaPermille / Spec.permilleScale
        if step != 0 { return step }
        return delta > 0 ? 1 : -1
    }

    /// Whether the target moved continuously, some way, or far.
    public static func classifyJump(dxMm: Int, dyMm: Int, dzMm: Int) -> Map3DCameraTargetTransition {
        let cut = Spec.cutWithFadeThresholdMm
        // Any axis past the cut threshold is a cut; the squares are then
        // under 3 × 5e6² and cannot overflow.
        if abs(dxMm) > cut || abs(dyMm) > cut || abs(dzMm) > cut { return .cutWithFade }
        let squared = dxMm * dxMm + dyMm * dyMm + dzMm * dzMm
        if squared > cut * cut { return .cutWithFade }
        if squared > Spec.snapTeleportThresholdMm * Spec.snapTeleportThresholdMm { return .glideTransition }
        return .continuousDamp
    }

    public static func step(_ input: Map3DCameraDampingInput) -> Map3DCameraDampingResult {
        let dt = clampDt(input.dtMs)
        let dx = input.targetXMm - input.focusXMm
        let dy = input.targetYMm - input.focusYMm
        let dz = input.targetZMm - input.focusZMm
        let yaw = normalizeYaw(input.yawDecideg)
        let targetYaw = normalizeYaw(input.targetYawDecideg)
        let yawDelta = shortestYawDelta(from: yaw, to: targetYaw)
        let transition = classifyJump(dxMm: dx, dyMm: dy, dzMm: dz)
        if transition == .cutWithFade {
            return Map3DCameraDampingResult(dtMs: dt, transition: transition, alphaPermille: Spec.permilleScale,
                                            focusXMm: input.targetXMm, focusYMm: input.targetYMm, focusZMm: input.targetZMm,
                                            yawDeltaDecideg: yawDelta, yawStepDecideg: yawDelta, yawClamped: false,
                                            yawDecideg: targetYaw, fadeMs: Spec.cutFadeDurationMs)
        }
        let gain = transition == .glideTransition ? Spec.glideDampingGainPermille : Spec.dampingGainPermille(for: input.mode)
        let alpha = alphaPermille(dtMs: dt, gainPermille: gain)
        let wanted = dampedStep(yawDelta, alphaPermille: alpha)
        let limit = maxYawStep(dtMs: dt)
        let yawStep = min(max(wanted, -limit), limit)
        return Map3DCameraDampingResult(dtMs: dt, transition: transition, alphaPermille: alpha,
                                        focusXMm: input.focusXMm + dampedStep(dx, alphaPermille: alpha),
                                        focusYMm: input.focusYMm + dampedStep(dy, alphaPermille: alpha),
                                        focusZMm: input.focusZMm + dampedStep(dz, alphaPermille: alpha),
                                        yawDeltaDecideg: yawDelta, yawStepDecideg: yawStep, yawClamped: yawStep != wanted,
                                        yawDecideg: normalizeYaw(yaw + yawStep), fadeMs: 0)
    }

    // MARK: The worked cases

    private static func clampPitch(_ decideg: Int) -> Int {
        min(max(decideg, 0), Spec.straightDownPitchDecideg)
    }

    private static func text(_ value: Int?) -> String {
        value.map(String.init) ?? "-"
    }

    /// The case's output line, in the format the decision and the audit print.
    public static func line(for item: Map3DCameraClipCase) -> String {
        switch item.input {
        case .ground(let input):
            let r = resolveGround(input)
            return "\(item.id) ground mode=\(input.mode.rawValue) surface=\(r.surfaceMm) floor=\(r.floorMm) "
                + "gap=\(text(r.gapMm)) outcome=\(r.outcome.rawValue) altitude=\(r.altitudeMm) lift=\(r.liftDeltaMm)"
        case .tunnel(let input):
            let r = resolveTunnel(input)
            return "\(item.id) tunnel phase=\(r.phase.rawValue) progress=\(r.progressPermille) boom=\(r.boomPermille) "
                + "pitch=\(r.pitchDecideg) minAltitude=\(text(r.minAltitudeMm)) base=\(r.overlookBase?.rawValue ?? "-")"
        case .boom(let input):
            let r = resolveBoom(input)
            return "\(item.id) boom boom=\(r.boomMm) pullback=\(r.pullbackTriggered) delta=\(r.pullbackDeltaMm) "
                + "override=\(r.elevatePitchOverride) pitch=\(r.pitchDecideg)"
        case .damping(let input):
            let r = step(input)
            return "\(item.id) damping mode=\(input.mode.rawValue) dt=\(r.dtMs) transition=\(r.transition.rawValue) "
                + "alpha=\(r.alphaPermille) focus=\(r.focusXMm),\(r.focusYMm),\(r.focusZMm) yawDelta=\(r.yawDeltaDecideg) "
                + "yawStep=\(r.yawStepDecideg) yawClamped=\(r.yawClamped) yaw=\(r.yawDecideg) fade=\(r.fadeMs)"
        }
    }

    /// Every case's line, in order.
    public static func allLines() -> [String] {
        Spec.cases.map(line(for:))
    }

    /// The cases whose computed line is not the registry's, as
    /// "<expected>" / "<computed>" pairs; empty when all sixteen agree.
    public static func mismatches() -> [String] {
        Spec.cases.compactMap { item in
            let computed = line(for: item)
            return computed == item.expectedLine ? nil : "\(item.expectedLine) / \(computed)"
        }
    }
}
