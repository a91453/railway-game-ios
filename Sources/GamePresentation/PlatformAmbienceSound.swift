import Foundation
import GameCore

/// Decision 1180: background crowd murmur at station platforms (`crowd-murmur.caf`),
/// played while following a train at or calling on a station at 60× or slower,
/// or when the 3D camera looks onto a platform. Never part of the world, never saved.
public struct PlatformAmbienceSound: Hashable, Sendable {
    public let volume: Double
    public let pan: Double

    public static let resource = (name: "crowd-murmur", extension: "caf")

    static let maxDistanceMetres = 120.0
    static let fullDistanceMetres = 20.0
    static let stepDecibels = 1.0
    static let quietestDecibels = -12.0
    static let cabFactor = 0.55

    public init(volume: Double, pan: Double = 0) {
        self.volume = volume
        self.pan = pan
    }

    /// Ambient crowd murmur for a followed `train` in `world` at slow speed (<= 60×).
    public static func of(following train: Train?, in world: GameWorld, isCab: Bool = false) -> PlatformAmbienceSound? {
        guard let train, !world.clock.isPaused,
              world.clock.speed.tenthsPerTick <= GameSpeed.x60.tenthsPerTick,
              let execution = train.execution,
              train.timetable.indices.contains(execution.stop)
        else { return nil }
        let stationID = train.timetable[execution.stop].station
        guard world.station(id: stationID) != nil else { return nil }
        let proximity: Double
        switch execution {
        case .waitingAtStop:
            proximity = 1.0
        case .travellingToStop:
            guard let leftUnits = world.pathDistanceLeft(of: train) else { return nil }
            let leftMetres = Double(leftUnits) / Double(WorldCoordinate.unitsPerMetre)
            guard leftMetres <= maxDistanceMetres else { return nil }
            proximity = min(max((maxDistanceMetres - leftMetres) / (maxDistanceMetres - fullDistanceMetres), 0), 1)
        }
        return quantized(proximity: proximity, pan: 0, isCab: isCab)
    }

    /// Spatial platform crowd murmur heard from the 3D camera near platform points.
    public static func ofCamera(
        _ camera: Map3DCamera,
        platformPoints: [Map3DPoint],
        isCab: Bool = false
    ) -> PlatformAmbienceSound? {
        ofCamera(eye: camera.eye, right: camera.right, platformPoints: platformPoints, isCab: isCab)
    }

    static func ofCamera(
        eye: Map3DPoint,
        right: Map3DPoint,
        platformPoints: [Map3DPoint],
        isCab: Bool = false
    ) -> PlatformAmbienceSound? {
        guard !platformPoints.isEmpty else { return nil }
        var bestDistance = Float.greatestFiniteMagnitude
        var bestOffset = Map3DPoint.zero
        for point in platformPoints {
            let delta = point - eye
            let distance = delta.length
            if distance < bestDistance {
                bestDistance = distance
                bestOffset = delta
            }
        }
        let metres = Double(bestDistance)
        guard metres <= maxDistanceMetres else { return nil }
        let proximity = min(max((maxDistanceMetres - metres) / (maxDistanceMetres - fullDistanceMetres), 0), 1)
        let horizontal = Map3DPoint(bestOffset.x, 0, bestOffset.z)
        let panRaw = horizontal.length > 1 ? Double(horizontal.normalized?.dot(right) ?? 0) : 0
        let pan = (panRaw * 0.6 * 10).rounded() / 10
        return quantized(proximity: proximity, pan: pan, isCab: isCab)
    }

    private static func quantized(proximity: Double, pan: Double, isCab: Bool) -> PlatformAmbienceSound? {
        guard proximity > 0 else { return nil }
        let scaled = isCab ? proximity * cabFactor : proximity
        let decibels = (quietestDecibels * (1 - scaled) / stepDecibels).rounded() * stepDecibels
        let volume = min(1, max(0, pow(10, decibels / 20)))
        return PlatformAmbienceSound(volume: volume, pan: pan)
    }
}
