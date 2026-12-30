import GameCore

/// Decision 2403: where the tracks run in tunnels, which the scene's mesh leaves
/// out: what the camera behind a followed train needs to stay in the bore
/// (iOS's `Map3DTrackCover`), and what the bore round that train is made along.
enum Scene3DTunnels {
    /// The points of a tunnel are at least this far apart, in metres: a chord of
    /// a 200 m curve this long is 9 cm off it.
    static let pointStep: Double = 12

    /// Every stretch of tunnel within `radius` metres of (`centerX`, `centerZ`),
    /// as ``worldTunnels3D(_:_:_:_:_:_:)`` writes them.
    static func numbers(of world: GameWorld, origin: (x: Double, y: Double), centerX: Float, centerZ: Float, radius: Float) -> [Float] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var out: [Float] = []
        for edge in world.network.edges {
            let spans = edge.sectionSpans
            guard spans.contains(where: { $0.kind == .tunnel && $0.end > $0.start }), let geometry = world.trackGeometry(of: edge.id) else { continue }
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let points = thinned(geometry.points(from: span.start, to: min(span.end, geometry.length)), step: pointStep * metre).map {
                    (x: Float((Double($0.x) - origin.x) / metre), y: Float(Double($0.z) / metre) + Scene3DBuilder.railLift,
                     z: Float((Double($0.y) - origin.y) / metre))
                }
                guard points.count > 1, points.contains(where: { abs($0.x - centerX) <= radius && abs($0.z - centerZ) <= radius }) else { continue }
                // As `Map3DScene.Builder.portalEnds`: where an edge's sections change,
                // or at a node where trains come out into the open.
                let opensAtStart = index == 0 ? world.network.isTunnelPortal(edge.from) : spans[index - 1].kind != .tunnel
                let opensAtEnd = index == spans.count - 1 ? world.network.isTunnelPortal(edge.to) : spans[index + 1].kind != .tunnel
                out.append(Float(points.count))
                out.append((opensAtStart ? 1 : 0) + (opensAtEnd ? 2 : 0))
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
    let numbers = Scene3DTunnels.numbers(of: box.world, origin: box.sceneOrigin, centerX: centerX, centerZ: centerZ, radius: radiusMetres)
    if let out, capacity >= Int64(numbers.count) {
        for (index, number) in numbers.enumerated() { out[index] = number }
    }
    return Int64(numbers.count)
}
