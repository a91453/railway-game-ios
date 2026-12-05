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
    /// if a new close opposite crossing began this step.
    public mutating func step(
        followed: TrainPassingTarget?,
        others: [TrainPassingTarget],
        at time: Double,
        isActive: Bool
    ) -> Bool {
        guard isActive, let followed else {
            reset()
            return false
        }
        defer {
            var nextPrevious: [String: (nose: Map3DPoint, time: Double)] = [followed.id: (followed.nose, time)]
            for other in others where other.id != followed.id {
                nextPrevious[other.id] = (other.nose, time)
            }
            previousTargets = nextPrevious
        }

        guard let f = horizontalUnit(followed.forward) else { return false }
        let v1 = resolvedSpeed(for: followed, at: time)
        var triggered = false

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
                triggered = true
            }
        }
        lastAhead = nextAhead
        return triggered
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
