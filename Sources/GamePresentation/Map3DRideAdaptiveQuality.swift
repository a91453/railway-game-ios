// Decision 2001: following a train for a long time heats an older phone
// until the frames drop. The 3D map already gives way second by second
// (``Map3DThermalPacer``, ``Map3DLoadGovernor``); this adds what lasts: a
// ladder of four looks for the views that follow something, stepped down
// when the phone cannot keep up for good and tried again a week later. And
// what would make the whole picture jump (the sun's shadows, the glows, the
// trains' mirroring) waits until the train stands at a station.
//
// Pure rules: the caller tells the frames, the heat and the time, so the
// same calls always give the same answers.

import GameCore

/// How much the 3D map draws at most while it follows something. Each tier
/// only takes away from what ``Map3DQuality/automatic`` draws, never adds.
public enum Map3DRideTier: Int, CaseIterable, Comparable, Sendable {
    case light, standard, high, ultra

    /// Where a device starts: a phone on ``standard``, one of the highest
    /// GPUs on ``high``, an iPad a tier up from a phone of the same GPU
    /// (but for the oldest).
    public static func base(device: Map3DDeviceTier?, isPad: Bool) -> Map3DRideTier {
        switch device {
        case .higher: isPad ? .ultra : .high
        case .standard: isPad ? .high : .standard
        case .lower, nil: .standard
        }
    }

    /// The most pixels a point. Changes at once.
    public var mostScale: Double { self == .light ? Map3DThermalPacer.hotScale : Map3DThermalPacer.mostScale }

    /// How far, against their own distance, the trees and shrubs keep their
    /// detailed models before their simple ones. Changes at once.
    public var vegetationReach: Float {
        switch self {
        case .ultra: 1
        case .high: 0.85
        case .standard: 0.7
        case .light: 0.45
        }
    }

    /// The sun's shadows drawn where the map would draw `plan`: without the
    /// small street furniture's from ``standard`` down, on the lowered map
    /// on ``light``. Waits for a station (``Map3DRideAdaptiveQuality``).
    public func sunPlan(_ plan: Map3DSunShadow.Plan?) -> Map3DSunShadow.Plan? {
        guard var plan else { return nil }
        if self <= .standard { plan.fine = false }
        if self == .light {
            plan.size = min(plan.size, Map3DSunShadow.loweredSize)
            plan.interval = max(plan.interval, Map3DSunShadow.loweredInterval)
            plan.taps = min(plan.taps, Map3DSunShadow.loweredTaps)
        }
        return plan
    }

    public var lowered: Map3DRideTier { Map3DRideTier(rawValue: rawValue - 1) ?? self }

    public static func < (a: Map3DRideTier, b: Map3DRideTier) -> Bool { a.rawValue < b.rawValue }
}

/// Decision 2001: the look of the views that follow something: its tier,
/// and what of it waits for a station.
public struct Map3DRideAdaptiveQuality: Equatable, Sendable {
    /// What the camera does.
    public enum Motion: Equatable, Sendable {
        /// Follows nothing: the map's own look, no tier.
        case free
        /// Follows something on its way.
        case moving
        /// Follows a train that stands at a station.
        case stoppedAtStation
    }

    /// What changes the light of the whole picture at once, so a change of
    /// it is seen as a flash.
    public struct Lighting: Equatable, Sendable {
        /// `nil`: no sun shadows.
        public var sun: Map3DSunShadow.Plan?
        public var drawsGlows: Bool
        /// ``Map3DReflection/trainStrength(_:lowPower:heat:)``.
        public var trainMaterials: Float

        public init(sun: Map3DSunShadow.Plan?, drawsGlows: Bool, trainMaterials: Float) {
            self.sun = sun
            self.drawsGlows = drawsGlows
            self.trainMaterials = trainMaterials
        }
    }

    /// Where the tier is kept, on the device (not in the save).
    public static let key = "map3DRideTier.v1"
    /// How long a step down is kept before the base tier is tried again.
    public static let retestSeconds: Double = 7 * 24 * 60 * 60
    /// The half seconds in a row the phone cannot keep up, or is hot, before
    /// a step down: 10 s, so ``Map3DLoadGovernor`` has had its turn first.
    public static let heavyWindows = 20
    /// The half seconds in a row far behind, or critically hot, before the
    /// drop straight to ``Map3DRideTier/light``.
    public static let severeWindows = 6

    /// The tier the device starts on.
    public let base: Map3DRideTier
    /// The tier stepped down to, kept from one ride to the next.
    public private(set) var kept: Map3DRideTier
    /// When it last stepped down, in seconds since 1970; `nil` on ``base``.
    public private(set) var steppedDownAt: Double?
    /// The look chosen in Settings: only Automatic is adapted.
    public private(set) var quality: Map3DQuality
    public private(set) var motion = Motion.free
    /// What waits for a station, or for the camera to leave the train.
    public private(set) var pendingLighting: Lighting?
    private var lighting: Lighting?
    /// Whether the next lighting is taken on the way too: the camera only
    /// now flies to the train, or the player has just chosen another look.
    private var takesLightingAtOnce = true
    private var heavy = 0
    private var severe = 0

    /// Starts where `stored` (``stored(system:)``) left off on the same
    /// device and system, else on `base`.
    public init(base: Map3DRideTier, quality: Map3DQuality = .automatic, stored: String? = nil, system: String = "") {
        self.base = base
        self.quality = quality
        kept = base
        let parts = stored?.split(separator: "|", omittingEmptySubsequences: false) ?? []
        guard quality == .automatic, parts.count == 4, Int(parts[0]) == base.rawValue, parts[3] == system,
              let tier = Int(parts[1]).flatMap(Map3DRideTier.init(rawValue:)), tier < base,
              let time = Double(parts[2]), time.isFinite else { return }
        kept = tier
        steppedDownAt = time
    }

    /// What to keep on the device; `nil` for nothing (on ``base``).
    public func stored(system: String) -> String? {
        steppedDownAt.map { "\(base.rawValue)|\(kept.rawValue)|\($0)|\(system)" }
    }

    /// The tier drawn now; `nil` while nothing is followed, or the player
    /// has chosen a look of their own.
    public var tier: Map3DRideTier? { motion != .free && quality == .automatic ? kept : nil }

    /// The player chose `quality` in Settings: it shows at once, and a step
    /// down from before is forgotten.
    public mutating func choose(_ quality: Map3DQuality) {
        guard quality != self.quality else { return }
        self.quality = quality
        returnToBase()
        takesLightingAtOnce = true
    }

    /// The camera does `motion` now, at `now` (seconds since 1970). A ride
    /// that begins a week or more after the last step down tries ``base``
    /// again. Whether anything changed, so the look is worked out again.
    @discardableResult
    public mutating func move(_ motion: Motion, at now: Double) -> Bool {
        guard motion != self.motion else { return false }
        if self.motion == .free {
            takesLightingAtOnce = true
            // A clock set back must not keep the step down for longer.
            if let steppedDownAt, now < steppedDownAt || now - steppedDownAt >= Self.retestSeconds { returnToBase() }
        }
        self.motion = motion
        heavy = 0
        severe = 0
        return true
    }

    private mutating func returnToBase() {
        kept = base
        steppedDownAt = nil
        heavy = 0
        severe = 0
    }

    // MARK: - The ladder

    /// How a half second went.
    enum Strain: Int, Comparable {
        case none, heavy, severe

        static func < (a: Strain, b: Strain) -> Bool { a.rawValue < b.rawValue }
    }

    /// Frames missed count only with the GPU over its budget: a tier spares
    /// nothing else, and the game's own work at a high speed would step the
    /// look down for a week. `sample` is `nil` while the frames are held
    /// back on purpose (``Map3DThermalPacer/Pace/governorAim``).
    static func strain(_ sample: Map3DLoadGovernor.Sample?, heat: Map3DQuality.Heat) -> Strain {
        var strain: Strain = heat >= .critical ? .severe : heat >= .serious ? .heavy : .none
        if let sample, sample.aim > 0, sample.isGPUOver {
            if sample.framesPerSecond < sample.aim * 0.5 {
                strain = .severe
            } else if sample.framesPerSecond < sample.aim * 0.75 {
                strain = max(strain, .heavy)
            }
        }
        return strain
    }

    /// Takes a half second's measurement at `now` (seconds since 1970);
    /// whether the tier changed, to be kept (``stored(system:)``). In Low
    /// Power Mode, where the system itself slows the GPU down and the map
    /// draws less already, nothing is learned.
    @discardableResult
    public mutating func record(_ sample: Map3DLoadGovernor.Sample?, heat: Map3DQuality.Heat, lowPower: Bool, at now: Double) -> Bool {
        guard let tier, tier > .light, !lowPower else {
            heavy = 0
            severe = 0
            return false
        }
        let strain = Self.strain(sample, heat: heat)
        heavy = strain >= .heavy ? heavy + 1 : 0
        severe = strain >= .severe ? severe + 1 : 0
        if severe >= Self.severeWindows {
            kept = .light
        } else if heavy >= Self.heavyWindows {
            kept = tier.lowered
        } else {
            return false
        }
        steppedDownAt = now
        heavy = 0
        severe = 0
        return true
    }

    // MARK: - What waits for a station

    /// The lighting to draw when the map's own look, the heat and the GPU's
    /// load ask for `wanted`: that, taken down to the tier's; but on the way
    /// the one drawn already, the new one kept in ``pendingLighting``. A
    /// critically hot phone does not wait.
    public mutating func settle(_ wanted: Lighting, heat: Map3DQuality.Heat) -> Lighting {
        var wanted = wanted
        if let tier { wanted.sun = tier.sunPlan(wanted.sun) }
        if motion == .moving, !takesLightingAtOnce, heat < .critical, let lighting {
            pendingLighting = wanted == lighting ? nil : wanted
            return lighting
        }
        lighting = wanted
        pendingLighting = nil
        takesLightingAtOnce = false
        return wanted
    }
}

extension Map3DFollow {
    /// Decision 2001: what the camera following `follow` does in `world`. A
    /// train stands at a station while it waits at a stop of its timetable;
    /// anything else followed counts as on its way until it is left.
    public static func rideMotion(_ follow: Map3DFollow?, in world: GameWorld) -> Map3DRideAdaptiveQuality.Motion {
        guard let follow else { return .free }
        guard case .train(let id) = follow.subject, case .waitingAtStop? = world.train(id: id)?.execution else { return .moving }
        return .stoppedAtStation
    }
}

extension Map3DPropLOD.Table {
    /// ``drawn(model:chunkDistance:)``, the trees and shrubs turning to
    /// their simple models nearer by `tier`'s ``Map3DRideTier/vegetationReach``.
    /// None of them is left out sooner.
    public func drawn(model: Int, chunkDistance: Float, tier: Map3DRideTier?) -> Int? {
        guard let tier, Map3DFoliage.models[model] != nil else { return drawn(model: model, chunkDistance: chunkDistance) }
        let nearer = min(chunkDistance / tier.vegetationReach, max(chunkDistance, Map3DPropLOD.smallDistance))
        return drawn(model: model, chunkDistance: nearer)
    }
}
