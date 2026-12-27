import Foundation
import GameCore

/// Decision 2322: what may stand between the camera and a landmark, as the
/// boxes ``PhotoPostcardSightline`` asks for: the real buildings' own
/// outlines (as the cableways and the trackside camera ask, decision 1319),
/// the drawn city's boxes, and the ground where it rises into the view.
extension RailPassportPhotoEvaluator {
    /// Nothing this near the eye hides a landmark, metres: the camera
    /// itself stands clear of it, and a train at a platform is under its
    /// station's own roof.
    private static let clearOfEye: Float = 15

    static func occluders(between eye: Map3DPoint, and landmark: Sight.Landmark, in world: GameWorld, scene: Map3DScene,
                          ground: Map3DPick.Ground) -> [Sight.Occluder] {
        let aim = landmark.middle
        let low = Map3DPoint(min(eye.x, aim.x), 0, min(eye.z, aim.z)), high = Map3DPoint(max(eye.x, aim.x), 0, max(eye.z, aim.z))
        let a = scene.worldPosition(of: low), b = scene.worldPosition(of: high)
        let lots = Map3DScene.Builder.placedSquares(world, region: WorldRegion(minX: a.x, minY: a.y, maxX: b.x, maxY: b.y),
                                                    originX: scene.originX, originY: scene.originY)
        var boxes: [Sight.Occluder] = []
        if let tiles = scene.footprintTiles {
            for (i, roof) in Map3DCableRoofs(tiles: tiles, world: world, scene: scene, legs: [(eye, aim)], squares: lots).roofs.enumerated() {
                // Asked of the whole building: the landmark's own outline is
                // no slice of it in the way.
                guard !isRound(roof.ring, landmark.foot) else { continue }
                boxes += Self.boxes(of: roof.ring, top: roof.top, id: "building-\(i)")
            }
        }
        for chunk in scene.chunks where chunk.maximum.x >= low.x && chunk.minimum.x <= high.x && chunk.maximum.z >= low.z && chunk.minimum.z <= high.z {
            for (i, box) in chunk.farBoxes.enumerated() {
                let bounds = box.bounds
                guard bounds.max.x >= low.x, bounds.min.x <= high.x, bounds.max.z >= low.z, bounds.min.z <= high.z else { continue }
                boxes.append(.init(id: "city-\(chunk.column)-\(chunk.row)-\(i)", bounds.min, bounds.max))
            }
        }
        boxes = boxes.filter { !isPassedOver($0, from: eye, to: landmark) }
        if let hill = hill(between: eye, and: landmark, ground: ground) { boxes.append(hill) }
        return boxes
    }

    /// Whether `box` is left out: at the camera, or the landmark's own
    /// ground, which the map draws with the landmark.
    static func isPassedOver(_ box: Sight.Occluder, from eye: Map3DPoint, to landmark: Sight.Landmark) -> Bool {
        func distance(_ point: Map3DPoint) -> Float {
            hypotf(max(box.minimum.x - point.x, 0, point.x - box.maximum.x), max(box.minimum.z - point.z, 0, point.z - box.maximum.z))
        }
        return distance(eye) < clearOfEye || distance(landmark.foot) <= 0
    }

    /// Whether the outline goes round `point`, by its sides along the map's axes.
    static func isRound(_ ring: [(x: Float, z: Float)], _ point: Map3DPoint) -> Bool {
        guard let minX = ring.map(\.x).min(), let maxX = ring.map(\.x).max(), let minZ = ring.map(\.z).min(), let maxZ = ring.map(\.z).max() else { return false }
        return (minX...maxX).contains(point.x) && (minZ...maxZ).contains(point.z)
    }

    /// The first ground the line of sight meets before the landmark, as a
    /// box round where it does.
    static func hill(between eye: Map3DPoint, and landmark: Sight.Landmark, ground: Map3DPick.Ground) -> Sight.Occluder? {
        let line = landmark.middle - eye
        let ray = Map3DRay(origin: eye, direction: line), reach = line.length - landmark.width / 2
        guard reach > clearOfEye, eye.y > ground(eye.x, eye.z), let t = Map3DPick.under(along: ray, ground: ground, within: reach) else { return nil }
        // As wide as one square of the ground's heights.
        let at = ray.point(at: t), half: Float = 32
        return .init(id: "ground", Map3DPoint(at.x - half, at.y - 1_000, at.z - half), Map3DPoint(at.x + half, at.y + 1, at.z + half))
    }

    /// A building's outline as boxes along the map's axes: one where it
    /// stands along them, and else slices of it, so that a street beside a
    /// building turned across the map stays open.
    static func boxes(of ring: [(x: Float, z: Float)], top: Float, id: String) -> [Sight.Occluder] {
        let xs = ring.map(\.x), zs = ring.map(\.z)
        guard ring.count >= 3, let minX = xs.min(), let maxX = xs.max(), let minZ = zs.min(), let maxZ = zs.max(), maxX > minX, maxZ > minZ else { return [] }
        func box(_ x: ClosedRange<Float>, _ z: ClosedRange<Float>) -> Sight.Occluder {
            .init(id: id, Map3DPoint(x.lowerBound, top - 1_000, z.lowerBound), Map3DPoint(x.upperBound, top, z.upperBound))
        }
        var area: Float = 0
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            area += (a.x - minX) * (b.z - minZ) - (b.x - minX) * (a.z - minZ)
        }
        let slices = min(12, Int(((maxZ - minZ) / 6).rounded(.up)))
        guard abs(area) / 2 < 0.85 * (maxX - minX) * (maxZ - minZ), slices > 1 else { return [box(minX...maxX, minZ...maxZ)] }
        return (0..<slices).compactMap { slice in
            let from = minZ + (maxZ - minZ) * Float(slice) / Float(slices), to = minZ + (maxZ - minZ) * Float(slice + 1) / Float(slices)
            var low = Float.infinity, high = -Float.infinity
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                guard max(a.z, b.z) >= from, min(a.z, b.z) <= to else { continue }
                // Where the wall is inside the slice.
                for z in [min(max(a.z, from), to), min(max(b.z, from), to)] {
                    let x = a.z == b.z ? nil : a.x + (b.x - a.x) * (z - a.z) / (b.z - a.z)
                    for x in x.map({ [$0] }) ?? [a.x, b.x] {
                        low = min(low, x)
                        high = max(high, x)
                    }
                }
            }
            return low < high ? box(low...high, from...to) : nil
        }
    }
}
