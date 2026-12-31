import Foundation

/// A train nose tracked for opposite-direction passing aerodynamic cue detection.
public struct TrainPassingTarget: Equatable, Sendable {
    public let id: String
    public let nose: Map3DPoint
    public let forward: Map3DPoint
    /// Known speed in m/s; `nil` estimates speed from nose displacement across frames.
    public let speed: Float?

    public init(id: String, nose: Map3DPoint, forward: Map3DPoint, speed: Float? = nil) {
        self.id = id
        self.nose = nose
        self.forward = forward
        self.speed = speed
    }
}

/// Decision 1968: how an opposing train swept past the followed one, and so
/// how hard its blast of air strikes.
public struct TrainPassingBlast: Hashable, Sendable {
    /// How fast the two closed on each other, in m/s.
    public let closingSpeedMPS: Double
    /// Between the two trains' centre lines, in metres.
    public let lateralMetres: Double
    /// Whether they met in a tunnel, where the air has nowhere to go.
    public let inTunnel: Bool

    /// The closing speeds between which the blast grows: 43 km/h, where
    /// the detector starts, and 594, two high-speed trains.
    static let closingRange = 12.0...165.0
    /// Tracks laid this close, or closer, give the full blast.
    static let fullLateralMetres = 4.0
    static let tunnelShare = 1.35
    static let intensityRange = 0.15...1.0

    public init(closingSpeedMPS: Double, lateralMetres: Double, inTunnel: Bool = false) {
        self.closingSpeedMPS = max(SpeedAcousticEngine.finite(closingSpeedMPS), 0)
        self.lateralMetres = lateralMetres.isFinite ? abs(lateralMetres) : Double(TrainPassingDetector.maxLateralMetres)
        self.inTunnel = inTunnel
    }

    /// How fast, `0...1` over ``closingRange``.
    private var speedShare: Double {
        SpeedAcousticEngine.unit(
            (closingSpeedMPS - Self.closingRange.lowerBound) / (Self.closingRange.upperBound - Self.closingRange.lowerBound)
        )
    }

    /// How hard it strikes, `0.15...1`: with the closing speed, less with
    /// the distance beyond 4 m, 1.35 times as hard in a tunnel.
    public var intensity: Double {
        let near = min(Self.fullLateralMetres / max(lateralMetres, Self.fullLateralMetres), 1)
        let struck = (Self.intensityRange.lowerBound + (1 - Self.intensityRange.lowerBound) * speedShare) * near
        return min(max(struck * (inTunnel ? Self.tunnelShare : 1), Self.intensityRange.lowerBound), Self.intensityRange.upperBound)
    }

    /// The factor on the blast's low note, `0.9...1.3`: higher the faster.
    public var pitch: Double { 0.9 + 0.4 * speedShare }

    /// The factor on the recorded rush's volume, up to 1.
    public var cueGain: Double { 0.35 + 0.65 * intensity }

    /// How fast the recorded rush plays, and where in it it starts, so
    /// that its crest (0.36 s in) falls on the blast's front and it is
    /// over within the blast's 0.6 s.
    public var cueRate: Double { 1.05 + 0.15 * speedShare }
    public static let cueStartSeconds = 0.3
    /// The rush fades in over this, as it starts in its middle.
    public static let cueFadeInSeconds = 0.05

    /// The same meeting, in a tunnel or not.
    public func meeting(inTunnel: Bool) -> TrainPassingBlast {
        TrainPassingBlast(closingSpeedMPS: closingSpeedMPS, lateralMetres: lateralMetres, inTunnel: inTunnel)
    }
}

/// Decision 1968: the last blast ``TrainPassingDetector/step(followed:others:at:isActive:)``
/// saw, for the player of ``SoundCue/passingTrain``: the cue itself says
/// only that a train passed. Taken once, and only while it is fresh.
public enum TrainPassingRelay {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: (blast: TrainPassingBlast, at: Double)?
    static let freshSeconds = 1.0

    static func post(_ blast: TrainPassingBlast, at uptime: Double = ProcessInfo.processInfo.systemUptime) {
        lock.withLock { last = (blast, uptime) }
    }

    /// The blast just posted, `nil` when there is none under a second old.
    public static func take(at uptime: Double = ProcessInfo.processInfo.systemUptime) -> TrainPassingBlast? {
        lock.withLock {
            defer { last = nil }
            guard let last, (0...freshSeconds).contains(uptime - last.at) else { return nil }
            return last.blast
        }
    }
}

/// Decision 1180: detects when an opposing train sweeps past the followed train
/// at speed in 3D view (`SoundCue/passingTrain`), firing once per crossing.
public struct TrainPassingDetector: Sendable {
    static let oppositeDotMax: Float = -0.5
    static let minClosingSpeedMPS: Float = 12.0
    static let maxVerticalMetres: Float = 6.0
    static let maxLateralMetres: Float = 14.0
    static let triggerAheadRange: ClosedRange<Float> = -6.0...22.0
    static let cooldownSeconds: Double = 6.0

    private var previousTargets: [String: (nose: Map3DPoint, time: Double)] = [:]
    private var lastAhead: [String: Float] = [:]
    private var lastTrigger: [String: Double] = [:]

    public init() {}

    public mutating func reset() {
        previousTargets.removeAll()
        lastAhead.removeAll()
        lastTrigger.removeAll()
    }

    /// Evaluates `followed` against `others` at timestamp `time`, returning `true`
    /// if a new close opposite crossing began this step. Decision 1968:
    /// and leaves its blast in ``TrainPassingRelay``.
    public mutating func step(
        followed: TrainPassingTarget?,
        others: [TrainPassingTarget],
        at time: Double,
        isActive: Bool
    ) -> Bool {
        guard let blast = stepEvent(followed: followed, others: others, at: time, isActive: isActive) else { return false }
        TrainPassingRelay.post(blast)
        return true
    }

    /// Decision 1968: as ``step(followed:others:at:isActive:)``, giving how
    /// the crossing that began this step strikes, the hardest when several
    /// did, `nil` for none.
    public mutating func stepEvent(
        followed: TrainPassingTarget?,
        others: [TrainPassingTarget],
        at time: Double,
        isActive: Bool,
        inTunnel: Bool = false
    ) -> TrainPassingBlast? {
        guard isActive, let followed else {
            reset()
            return nil
        }
        defer {
            var nextPrevious: [String: (nose: Map3DPoint, time: Double)] = [followed.id: (followed.nose, time)]
            for other in others where other.id != followed.id {
                nextPrevious[other.id] = (other.nose, time)
            }
            previousTargets = nextPrevious
        }

        guard let f = horizontalUnit(followed.forward) else { return nil }
        let v1 = resolvedSpeed(for: followed, at: time)
        var hardest: TrainPassingBlast?

        var nextAhead: [String: Float] = [:]
        for other in others where other.id != followed.id {
            guard let g = horizontalUnit(other.forward) else { continue }
            let headingDot = f.x * g.x + f.z * g.z
            guard headingDot <= Self.oppositeDotMax else { continue }

            let delta = other.nose - followed.nose
            guard abs(delta.y) <= Self.maxVerticalMetres else { continue }

            let ahead = delta.x * f.x + delta.z * f.z
            nextAhead[other.id] = ahead
            let lateralX = delta.x - ahead * f.x
            let lateralZ = delta.z - ahead * f.z
            let lateral = hypot(lateralX, lateralZ)
            guard lateral <= Self.maxLateralMetres else { continue }

            let v2 = resolvedSpeed(for: other, at: time)
            guard v1 >= 2.0 || v2 >= 5.0 else { continue }
            let closing = v1 - v2 * headingDot
            guard closing >= Self.minClosingSpeedMPS else { continue }

            let cooldownClear = lastTrigger[other.id].map { time - $0 >= Self.cooldownSeconds } ?? true
            let wasBeforeWindow = lastAhead[other.id].map { $0 > Self.triggerAheadRange.upperBound } ?? true
            let crossed = Self.triggerAheadRange.contains(ahead) && (cooldownClear || wasBeforeWindow)
            if crossed {
                lastTrigger[other.id] = time
                let blast = TrainPassingBlast(closingSpeedMPS: Double(closing), lateralMetres: Double(lateral), inTunnel: inTunnel)
                if blast.intensity > hardest?.intensity ?? 0 { hardest = blast }
            }
        }
        lastAhead = nextAhead
        return hardest
    }

    private func resolvedSpeed(for target: TrainPassingTarget, at time: Double) -> Float {
        if let speed = target.speed, speed > 0 { return speed }
        guard let prev = previousTargets[target.id] else { return 0 }
        let dt = time - prev.time
        guard dt > 0.005, dt < 1.0 else { return 0 }
        return (target.nose - prev.nose).length / Float(dt)
    }

    private func horizontalUnit(_ vector: Map3DPoint) -> Map3DPoint? {
        let flat = Map3DPoint(vector.x, 0, vector.z)
        return flat.normalized
    }
}
