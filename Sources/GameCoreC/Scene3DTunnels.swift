import GameCore
import Map3DTrackLayout

/// Decision 2403: where the tracks run in tunnels, which the scene's mesh leaves
/// out: what the camera behind a followed train needs to stay in the bore
/// (iOS's `Map3DTrackCover`), and what the bore round that train is made along.
enum Scene3DTunnels {
    /// The points of a tunnel are at least this far apart, in metres: a chord of
    /// a 200 m curve this long is 9 cm off it.
    static let pointStep: Double = 12

    /// Every stretch of tunnel within `radius` metres of (`centerX`, `centerZ`),
    /// as ``worldTunnels3D(_:_:_:_:_:_:)`` writes them.
    /// Decision 2461: as they are drawn, the inner one of two side by side out to the
    /// other's portal (``Map3DTunnelLayout``), as on iOS.
    static func numbers(of network: Scene3DTunnelNetwork, origin: (x: Double, y: Double), centerX: Float, centerZ: Float, radius: Float) -> [Float] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var out: [Float] = []
        for (alignment, spans) in zip(network.edges, network.drawn) {
            let edge = alignment.edge, geometry = alignment.geometry
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let points = thinned(geometry.points(from: span.start, to: min(span.end, geometry.length)), step: pointStep * metre).map {
                    Scene3DTunnelMouths.rail($0, origin: origin)
                }
                guard points.count > 1, points.contains(where: { abs($0.x - centerX) <= radius && abs($0.z - centerZ) <= radius }) else { continue }
                let opens = Map3DTunnelLayout.opens(spans, at: index, of: edge, portals: network.portals)
                out.append(Float(points.count))
                out.append((opens.start ? 1 : 0) + (opens.end ? 2 : 0))
                for point in points {
                    out.append(point.x)
                    out.append(point.y)
                    out.append(point.z)
                }
            }
        }
        return out
    }

    /// `line` without the points closer than `step` to the last one kept; its two ends stay.
    static func thinned(_ line: [WorldCoordinate], step: Double) -> [WorldCoordinate] {
        guard line.count > 2, let first = line.first, let last = line.last else { return line }
        func distance(_ a: WorldCoordinate, _ b: WorldCoordinate) -> Double {
            let x = Double(b.x - a.x), y = Double(b.y - a.y)
            return (x * x + y * y).squareRoot()
        }
        var kept = [first]
        for point in line.dropFirst().dropLast() where distance(kept[kept.count - 1], point) >= step && distance(point, last) >= step / 2 {
            kept.append(point)
        }
        kept.append(last)
        return kept
    }
}

/// Decision 2403: writes the tunnels round (`centerX`, `centerZ`), each as its
/// number of points, which ends open into the daylight (1 its first point, 2 its
/// last, 3 both) and its points at the rails (x, y, z in the scene's metres).
/// Writes nothing when `capacity` is too small, and always returns how many
/// numbers there are.
@c(rg_world_tunnels_3d)
public func worldTunnels3D(
    _ handle: UnsafeMutableRawPointer?,
    _ centerX: Float,
    _ centerZ: Float,
    _ radiusMetres: Float,
    _ out: UnsafeMutablePointer<Float>?,
    _ capacity: Int64
) -> Int64 {
    guard let box = WorldBox.from(handle) else { return 0 }
    let numbers = Scene3DTunnels.numbers(of: box.tunnels, origin: box.sceneOrigin, centerX: centerX, centerZ: centerZ, radius: radiusMetres)
    if let out, capacity >= Int64(numbers.count) {
        for (index, number) in numbers.enumerated() { out[index] = number }
    }
    return Int64(numbers.count)
}

/// Decision 2461: writes where every tunnel of the world opens, as iOS's
/// `Map3DTrackCover.openings` has it: x, y, z of the rails' middle there in the
/// scene's metres. Writes nothing when `capacity` is too small, and always
/// returns how many numbers there are, 0 for a world with no tunnel.
@c(rg_world_tunnel_openings)
public func worldTunnelOpenings(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<Float>?, _ capacity: Int64) -> Int64 {
    guard let box = WorldBox.from(handle) else { return 0 }
    let mouths = box.tunnels.mouths
    if let out, capacity >= Int64(mouths.count * 3) {
        for (index, mouth) in mouths.enumerated() {
            let point = Scene3DTunnelMouths.rail(mouth.position, origin: box.sceneOrigin)
            (out[index * 3], out[index * 3 + 1], out[index * 3 + 2]) = (point.x, point.y, point.z)
        }
    }
    return Int64(mouths.count * 3)
}
