import Foundation

/// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): pure, deterministic per-car
/// tunnel immersion evaluator so each car of a train illuminates sequentially
/// as it enters a tunnel and dims sequentially as it exits, even in daytime.
///
/// The evaluator operates purely on each car's position along its track and
/// feeds into the existing ``Map3DTrainLights`` instanced window / lamp path
/// with zero extra Metal render passes or draw calls.
public enum Map3DTrainTunnelLighting {
    /// Half-width (metres) of the smooth portal transition ramp centred on a
    /// tunnel boundary (`-6 m` outside to `+6 m` inside).
    public static let portalRampHalfSpan: Float = 6
    /// Distance (metres) searched ahead and behind a sample point to locate a
    /// nearby tunnel portal boundary.
    public static let portalSearchRadius: Float = 8
    /// Peak effective interior/lamp lighting strength (0...1) when fully
    /// immersed inside a tunnel in daytime.
    public static let tunnelLightingFloor: Float = 0.94
    /// Minimum effective lighting share before an end car's headlamps or tail
    /// lamps switch on in a tunnel during daytime.
    public static let lampThreshold: Float = 0.05
    /// Minimum visible saloon lighting share when driven solely by tunnel
    /// immersion, avoiding near-black window quads at the ramp's outer tail.
    public static let minimumVisibleLight: Float = 0.02
    /// Maximum vertical separation (metres) between a car and a portal opening
    /// to consider that opening relevant for the fast proximity check.
    private static let portalVerticalTolerance: Float = 6
    /// Binary-search iterations used to pinpoint a portal boundary within
    /// `portalSearchRadius / 256` (~3 cm).
    private static let boundarySearchSteps = 8

    /// Smooth Hermite interpolation from 0 at `low` to 1 at `high`.
    public static func smoothstep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        guard high > low else { return x < low ? 0 : 1 }
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Combined per-car lighting strength (0...1) from ambient city/night
    /// lighting and the car's own tunnel immersion factor.
    public static func effectiveLight(ambientLights: Float, tunnelImmersion: Float) -> Float {
        let ambient = min(max(ambientLights.isFinite ? ambientLights : 0, 0), 1)
        let tunnel = min(max(tunnelImmersion.isFinite ? tunnelImmersion : 0, 0), 1)
        return max(ambient, tunnel * tunnelLightingFloor)
    }

    /// Whether an end car's headlamps or tail lamps should be active given
    /// ambient city/night lighting and that end car's tunnel immersion.
    public static func lampActive(ambientLights: Float, tunnelImmersion: Float) -> Bool {
        if ambientLights.isFinite, ambientLights > 0 { return true }
        return effectiveLight(ambientLights: ambientLights, tunnelImmersion: tunnelImmersion) >= lampThreshold
    }

    /// Smooth tunnel immersion factor (0 in open air, 1 inside a tunnel, 0.5
    /// directly at a portal boundary) at 1D track position `distance` along a
    /// path of total length `length` (metres).
    public static func pointImmersion(
        at distance: Float,
        length: Float,
        isTunnel: (Float) -> Bool
    ) -> Float {
        guard distance.isFinite, length.isFinite, length >= 0 else { return 0 }
        let s = min(max(distance, 0), length)
        let here = isTunnel(s)
        var nearestBoundary: (distance: Float, boundary: Float, leftIsTunnel: Bool)?
        for direction: Float in [-1, 1] {
            let end = min(max(s + direction * portalSearchRadius, 0), length)
            if isTunnel(end) == here { continue }
            var lo = min(s, end)
            var hi = max(s, end)
            let leftIsTunnel = isTunnel(lo)
            for _ in 0..<boundarySearchSteps {
                let mid = (lo + hi) * 0.5
                if isTunnel(mid) == leftIsTunnel { lo = mid } else { hi = mid }
            }
            let boundary = (lo + hi) * 0.5
            let gap = abs(s - boundary)
            if nearestBoundary.map({ gap < $0.distance }) ?? true {
                nearestBoundary = (gap, boundary, leftIsTunnel)
            }
        }
        guard let found = nearestBoundary else { return here ? 1 : 0 }
        let ramp = smoothstep(-portalRampHalfSpan, portalRampHalfSpan, s - found.boundary)
        return found.leftIsTunnel ? 1 - ramp : ramp
    }

    /// Per-car tunnel immersion factor (0...1) evaluated across the car's
    /// back, midpoint and front along a 1D track of total `length` (metres),
    /// weighted `0.25 / 0.50 / 0.25` so each car ramps progressively as it
    /// crosses a portal.
    public static func carImmersion(
        back: Float,
        mid: Float,
        front: Float,
        length: Float,
        isTunnel: (Float) -> Bool
    ) -> Float {
        let a = pointImmersion(at: back, length: length, isTunnel: isTunnel)
        let m = pointImmersion(at: mid, length: length, isTunnel: isTunnel)
        let b = pointImmersion(at: front, length: length, isTunnel: isTunnel)
        return min(max(0.25 * a + 0.5 * m + 0.25 * b, 0), 1)
    }

    /// Per-car tunnel immersion factor (0...1) for a car spanning `front` to
    /// `back` in scene space against `cover` (`Map3DTrackCover`).
    ///
    /// Fast-paths immediately in O(1) when the map has no tunnel portals or no
    /// portal lies near the car, keeping open-air station scenes zero-cost.
    public static func carImmersion(
        front: Map3DPoint,
        back: Map3DPoint,
        inTunnelAtMid: Bool,
        cover: Map3DTrackCover
    ) -> Float {
        let openings = cover.openings
        guard !openings.isEmpty else { return inTunnelAtMid ? 1 : 0 }
        let span = front - back
        let carLength = span.length
        guard carLength > 0.1 else { return inTunnelAtMid ? 1 : 0 }
        let mid = (front + back) * 0.5
        let halfLength = carLength * 0.5
        let reach = halfLength + portalSearchRadius
        let reachSquared = reach * reach
        let nearOpening = openings.contains { opening in
            let dx = opening.x - mid.x
            let dz = opening.z - mid.z
            return dx * dx + dz * dz <= reachSquared && abs(opening.y - mid.y) <= portalVerticalTolerance
        }
        guard nearOpening else { return inTunnelAtMid ? 1 : 0 }

        let dir = span * (1 / carLength)
        let totalWindow = 2 * reach
        return carImmersion(
            back: reach - halfLength,
            mid: reach,
            front: reach + halfLength,
            length: totalWindow
        ) { localDistance in
            let offset = localDistance - reach
            let sample = mid + dir * offset
            if let ground = cover.ground(at: sample) {
                return ground.inTunnel
            }
            return inTunnelAtMid
        }
    }

    /// Per-car tunnel immersion factor (0...1) for a real-timetable train car
    /// spanning `backKm` to `frontKm` along a line of `lineLengthKm` km.
    public static func carImmersion(
        frontKm: Double,
        backKm: Double,
        way: Double,
        lineLengthKm: Double,
        isRing: Bool,
        isTunnel: (Double) -> Bool
    ) -> Float {
        guard lineLengthKm > 0 else { return 0 }
        let stepKm: Double = way >= 0 ? 1.0 / 1_000.0 : -1.0 / 1_000.0
        let midKm = (frontKm + backKm) * 0.5
        let carLengthMetres = Float(abs(frontKm - backKm) * 1_000.0)
        guard carLengthMetres > 0.1 else { return isTunnel(midKm) ? 1 : 0 }
        let halfLength = carLengthMetres * 0.5
        let reach = halfLength + portalSearchRadius
        let totalWindow = 2 * reach
        return carImmersion(
            back: reach - halfLength,
            mid: reach,
            front: reach + halfLength,
            length: totalWindow
        ) { localDistance in
            let offsetMetres = Double(localDistance - reach)
            var km = midKm + offsetMetres * stepKm
            if isRing {
                km = (km.truncatingRemainder(dividingBy: lineLengthKm) + lineLengthKm).truncatingRemainder(dividingBy: lineLengthKm)
            } else {
                km = min(max(km, 0), lineLengthKm)
            }
            return isTunnel(km)
        }
    }
}
