import Foundation

// Phase 4a (docs/research/MAP3D_TRAIN_FIRST_TIERING_PERF_ANIM_SPEC_2026-12-03.md §3.4):
// Quality, thermal, Low Power Mode, and Reduce Motion guardrails for rigid-body
// building and trackside micro-animations. Mirrors ``Map3DGlow/draws`` and
// ``Map3DRealFacade/draws`` so every moving scenery part stays strictly bounded
// without touching GameCore, saves, or Metal pipelines.

/// Performance and accessibility guardrails for rigid-body micro-animations
/// (``Map3DTurningPart``, ``Map3DTurningRides``).
public enum Map3DMicroAnim {
    /// Operating mode ordered from fully frozen to full animation.
    public enum Mode: Int, Comparable, CaseIterable, Sendable {
        /// All animated parts hold their canonical rest pose (Reduce Motion, 3D off, critical heat).
        case off = 0
        /// Only railway-functional parts (e.g. level crossing booms) animate; scenery holds rest pose.
        case railwayOnly = 1
        /// Half-budget / tighter-reach degradation mode (lower tier or standard under load/fair heat).
        case reduced = 2
        /// Full tier budget.
        case full = 3

        public static func < (a: Mode, b: Mode) -> Bool { a.rawValue < b.rawValue }
    }

    /// Per-frame active animation limits returned by ``budget(quality:lowPower:heat:tier:overBudget:reduceMotion:)``.
    public struct Budget: Equatable, Sendable {
        public let mode: Mode
        public let maxActiveParts: Int
        public let maxTriangles: Int
        public let reachScale: Float

        public init(mode: Mode, maxActiveParts: Int, maxTriangles: Int, reachScale: Float) {
            self.mode = mode
            self.maxActiveParts = maxActiveParts
            self.maxTriangles = maxTriangles
            self.reachScale = reachScale
        }

        public static let off = Budget(mode: .off, maxActiveParts: 0, maxTriangles: 0, reachScale: 0)

        /// Whether parts in `category` are permitted to animate under this budget.
        public func allowsMotion(of category: Map3DTurningPart.Category) -> Bool {
            switch mode {
            case .off: return false
            case .railwayOnly: return category == .railwayFunctional
            case .reduced, .full: return true
            }
        }

        /// Remaining per-frame budget after an earlier micro-animation emitter
        /// consumes `usage`, so chained emitters share the same frame ceiling.
        public func remaining(after usage: FrameUsage) -> Budget {
            Budget(
                mode: mode,
                maxActiveParts: max(0, maxActiveParts - max(0, usage.activeParts)),
                maxTriangles: max(0, maxTriangles - max(0, usage.activeTriangles)),
                reachScale: reachScale
            )
        }
    }

    /// Accounting summary returned by ``Map3DTurningRides/add(to:pack:eye:second:budget:reach:)``.
    public struct FrameUsage: Equatable, Sendable {
        public var activeParts: Int
        public var activeTriangles: Int
        public var staticParts: Int
        public var culledParts: Int
        public var instancesAdded: Int

        public init(activeParts: Int = 0, activeTriangles: Int = 0, staticParts: Int = 0,
                    culledParts: Int = 0, instancesAdded: Int = 0) {
            self.activeParts = activeParts
            self.activeTriangles = activeTriangles
            self.staticParts = staticParts
            self.culledParts = culledParts
            self.instancesAdded = instancesAdded
        }
    }

    /// Evaluates the micro-animation budget for the current quality setting,
    /// power/thermal state, device tier, load-governor state, and Reduce Motion.
    public static func budget(
        quality: Map3DQuality,
        lowPower: Bool,
        heat: Map3DQuality.Heat,
        tier: Map3DDeviceTier?,
        overBudget: Bool = false,
        reduceMotion: Bool = false
    ) -> Budget {
        guard !reduceMotion, quality != .off, let tier, heat < .critical else {
            return .off
        }
        if quality == .saving || lowPower || heat >= .serious || (tier == .lower && overBudget) {
            return Budget(mode: .railwayOnly, maxActiveParts: 16, maxTriangles: 4_000, reachScale: 0.85)
        }
        switch tier {
        case .lower:
            return Budget(mode: .reduced, maxActiveParts: 24, maxTriangles: 8_000, reachScale: 0.70)
        case .standard:
            if overBudget || heat == .fair {
                return Budget(mode: .reduced, maxActiveParts: 32, maxTriangles: 12_000, reachScale: 0.75)
            }
            return Budget(mode: .full, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 1.0)
        case .higher:
            if overBudget {
                return Budget(mode: .reduced, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 0.85)
            }
            return Budget(mode: .full, maxActiveParts: 120, maxTriangles: 48_000, reachScale: 1.0)
        }
    }

    /// Deterministic cycle phase offset in `[0, 1)` from a placement's ground
    /// coordinates and part index (FNV-1a 32-bit + golden-ratio Weyl sequence).
    /// Identical across launches and platforms so repeated wind turbines, cranes,
    /// or moored boats never move in robotic lockstep.
    public static func phaseOffset(foot: Map3DPoint, partIndex: Int) -> Float {
        guard foot.x.isFinite, foot.z.isFinite else { return 0 }
        var h: UInt32 = 2_166_136_261
        func mix(_ value: Int32) {
            var v = UInt32(bitPattern: value)
            for _ in 0..<4 {
                h ^= v & 0xFF
                h &*= 16_777_619
                v >>= 8
            }
        }
        mix(Int32(clamping: Int64(foot.x.rounded(.down))))
        mix(Int32(clamping: Int64(foot.z.rounded(.down))))
        mix(Int32(clamping: partIndex))
        let frac = (Double(h) * 0.618_033_988_749_894_9).truncatingRemainder(dividingBy: 1)
        return Float(frac < 0 ? frac + 1 : frac)
    }

    /// Deducts active micro-animation triangles from a frame's ``Map3DMotionBudget``
    /// (after trains and route buses, ahead of excess street vehicles), ensuring
    /// total moving geometry stays within `Map3DDeviceTier.triangles`.
    public static func account(_ usage: FrameUsage, in motionBudget: Map3DMotionBudget) -> Map3DMotionBudget {
        var adjusted = motionBudget
        adjusted.signalTriangles += max(usage.activeTriangles, 0)
        return adjusted
    }
}
