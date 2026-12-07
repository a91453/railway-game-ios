import Foundation
import GameCore
import Map3DMeshData

/// FUSE-FLATIRON: the local studio's three triangular flatiron buildings for
/// acute street corners (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/flatiron-buildings-2026-11/revision-1`, #820;
/// lessons in `docs/studio/lessons/flatiron-buildings.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``Map3DFlatironBuildingsMesh``):
/// low-rise shop-house (4 floors), mid-rise office (6 floors) and high-rise
/// cylindrical-corner tower (8 floors).
///
/// The models' own space: metres, +y towards the acute apex, base parallel to
/// x at −y, +z up, ground at z 0, origin at the bounding box's plan centre.
enum Map3DFlatironBuildings {
    enum Variant: String, CaseIterable, Sendable {
        case lowShop = "flatiron-low-shop"
        case midOffice = "flatiron-mid-office"
        case highTower = "flatiron-high-tower"

        /// Bounding width across the base (model X), metres.
        var width: Float {
            switch self {
            case .lowShop: 16
            case .midOffice: 18
            case .highTower: 20
            }
        }

        /// Bounding depth from base to apex (model Y), metres.
        var depth: Float {
            switch self {
            case .lowShop: 20
            case .midOffice: 24
            case .highTower: 26
            }
        }

        /// Total height (model Z), metres.
        var height: Float {
            switch self {
            case .lowShop: 14.2
            case .midOffice: 21.8
            case .highTower: 28.5
            }
        }

        /// Nominal storey count, for ``Map3DLowRise`` height caps.
        var storeys: Int {
            switch self {
            case .lowShop: 4
            case .midOffice: 6
            case .highTower: 8
            }
        }
    }

    /// The colours of the mesh's palette indices, in the order given to
    /// `glb_to_swift.py`: terrazzo, redBrick, sidewalk, tankSteel, steel,
    /// concrete, roof, dark, playerRim.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.redBrick, Map3DPalette.sidewalk,
        Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.concrete,
        Map3DPalette.roof, Map3DPalette.dark, Map3DPalette.playerRim,
    ]

    /// Acute corner angle bounds (25° to 70°): cosines of 70° and 25°.
    static let minAngleCosine: Float = 0.34202
    static let maxAngleCosine: Float = 0.90631
    /// Minimum road leg length along each side of an acute intersection, metres.
    static let minimumLegLength: Float = 12

    /// Decodes `variant` (near or `far`); `nil` if the mesh fails to decode.
    static func model(_ variant: Variant, far: Bool = false) -> Map3DModelPack.Model? {
        let name = variant.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Picks the flatiron variant for a city lot of `density` (1–4), respecting
    /// an optional `tallest` storey cap from real neighbouring buildings.
    static func variant(density: Int, tallest: Int? = nil) -> Variant {
        let cap = tallest ?? .max
        if density <= 1 || cap <= 4 { return .lowShop }
        if density == 2 || cap <= 6 { return .midOffice }
        return .highTower
    }

    /// One placed flatiron building on an acute street corner.
    struct Placement: Equatable, Sendable {
        /// Plan centre on the ground (y = 0).
        let centre: Map3DPoint
        /// Unit XZ direction pointing from `centre` toward the acute corner.
        let apexDirection: Map3DPoint
        let variant: Variant

        /// The three corners of the building's triangular footprint in XZ:
        /// apex, base-right, base-left.
        var triangleCorners: [Map3DPoint] {
            let along = Map3DPoint(apexDirection.x, 0, apexDirection.z).normalized ?? Map3DPoint(1, 0, 0)
            let right = along.cross(.up)
            let halfD = variant.depth / 2, halfW = variant.width / 2
            return [
                centre + along * halfD,
                centre - along * halfD + right * halfW,
                centre - along * halfD - right * halfW,
            ]
        }

        /// Oriented bounding box for coarse real-building cover checks.
        var boundingBox: Map3DScene.Builder.StreetHouse {
            let along = Map3DPoint(apexDirection.x, 0, apexDirection.z).normalized ?? Map3DPoint(1, 0, 0)
            return Map3DScene.Builder.StreetHouse(middle: centre, front: along, along: along.cross(.up),
                                                  width: variant.width, depth: variant.depth)
        }

        /// Minimum XZ distance from the triangle footprint to segment `a`–`b`
        /// (0 if the segment enters or crosses the triangle).
        func distance(from a: Map3DPoint, to b: Map3DPoint) -> Float {
            let corners = triangleCorners
            if Self.pointInTriangle(a, corners) || Self.pointInTriangle(b, corners) { return 0 }
            for i in 0..<3 {
                let c = corners[i], d = corners[(i + 1) % 3]
                if StationOutline.cross(a, b, c, d) { return 0 }
            }
            var best = Float.infinity
            for i in 0..<3 {
                let c = corners[i], d = corners[(i + 1) % 3]
                best = min(best, Map3DScene.Builder.distance(c, a, b))
                best = min(best, Map3DScene.Builder.distance(a, c, d))
                best = min(best, Map3DScene.Builder.distance(b, c, d))
            }
            return best
        }

        /// Whether this flatiron's triangle overlaps another flatiron's.
        func overlaps(_ other: Placement) -> Bool {
            let mine = triangleCorners, theirs = other.triangleCorners
            if mine.contains(where: { Self.pointInTriangle($0, theirs) })
                || theirs.contains(where: { Self.pointInTriangle($0, mine) }) { return true }
            for i in 0..<3 {
                let a = mine[i], b = mine[(i + 1) % 3]
                for j in 0..<3 where StationOutline.cross(a, b, theirs[j], theirs[(j + 1) % 3]) { return true }
            }
            return false
        }

        /// Whether this flatiron's triangle overlaps rectangular `house`.
        func overlaps(_ house: Map3DScene.Builder.StreetHouse) -> Bool {
            let mine = triangleCorners, theirs = house.corners
            if mine.contains(where: { Map3DScene.Builder.inside($0, [theirs]) })
                || theirs.contains(where: { Self.pointInTriangle($0, mine) }) { return true }
            for i in 0..<3 {
                let a = mine[i], b = mine[(i + 1) % 3]
                for j in 0..<4 where StationOutline.cross(a, b, theirs[j], theirs[(j + 1) % 4]) { return true }
            }
            return false
        }

        private static func pointInTriangle(_ p: Map3DPoint, _ t: [Map3DPoint]) -> Bool {
            func sign(_ p1: Map3DPoint, _ p2: Map3DPoint, _ p3: Map3DPoint) -> Float {
                (p1.x - p3.x) * (p2.z - p3.z) - (p2.x - p3.x) * (p1.z - p3.z)
            }
            let d1 = sign(p, t[0], t[1]), d2 = sign(p, t[1], t[2]), d3 = sign(p, t[2], t[0])
            let hasNeg = (d1 < 0) || (d2 < 0) || (d3 < 0)
            let hasPos = (d1 > 0) || (d2 > 0) || (d3 > 0)
            return !(hasNeg && hasPos)
        }
    }

    /// An acute road intersection candidate (25°–70°) where a flatiron may stand.
    struct AcuteCorner: Sendable {
        let vertex: Map3DPoint
        let apexDirection: Map3DPoint
        let sinHalf: Float
        let clearance: Float
    }

    /// Finds acute intersections (25°–70°) among fronted road segments indexed
    /// by `indices` in `pieces`.
    static func acuteCorners(in pieces: [(a: Map3DPoint, b: Map3DPoint, half: Float, kind: Map3DBaseMap.RoadKind?, fronted: Bool)],
                             indices: [Int]) -> [AcuteCorner] {
        var corners: [AcuteCorner] = []
        guard indices.count >= 2 else { return corners }
        for i in 0..<(indices.count - 1) {
            let p1 = pieces[indices[i]]
            guard p1.fronted else { continue }
            let v1 = Map3DPoint(p1.b.x - p1.a.x, 0, p1.b.z - p1.a.z)
            let l1 = v1.length
            guard l1 >= minimumLegLength else { continue }
            let u1 = v1 * (1 / l1)
            for j in (i + 1)..<indices.count {
                let p2 = pieces[indices[j]]
                guard p2.fronted else { continue }
                let v2 = Map3DPoint(p2.b.x - p2.a.x, 0, p2.b.z - p2.a.z)
                let l2 = v2.length
                guard l2 >= minimumLegLength else { continue }
                let u2 = v2 * (1 / l2)
                let denom = u1.x * u2.z - u1.z * u2.x
                guard abs(denom) >= 0.34 else { continue }
                let dx = p2.a.x - p1.a.x, dz = p2.a.z - p1.a.z
                let s1 = (dx * u2.z - dz * u2.x) / denom
                let s2 = (dx * u1.z - dz * u1.x) / denom
                guard s1 >= -1.5, s1 <= l1 + 1.5, s2 >= -1.5, s2 <= l2 + 1.5 else { continue }
                let vertex = Map3DPoint(p1.a.x + u1.x * s1, 0, p1.a.z + u1.z * s1)
                var rays1: [Map3DPoint] = []
                if l1 - s1 >= minimumLegLength { rays1.append(u1) }
                if s1 >= minimumLegLength { rays1.append(u1 * -1) }
                var rays2: [Map3DPoint] = []
                if l2 - s2 >= minimumLegLength { rays2.append(u2) }
                if s2 >= minimumLegLength { rays2.append(u2 * -1) }
                let clearance = max(p1.half, p2.half) + 0.6
                for d1 in rays1 {
                    for d2 in rays2 {
                        let cosTheta = d1.x * d2.x + d1.z * d2.z
                        guard cosTheta >= minAngleCosine, cosTheta <= maxAngleCosine,
                              let bisector = (d1 + d2).normalized else { continue }
                        let sinHalf = max(Float(0.01), (1 - cosTheta) / 2).squareRoot()
                        corners.append(AcuteCorner(vertex: vertex, apexDirection: bisector * -1,
                                                   sinHalf: sinHalf, clearance: clearance))
                    }
                }
            }
        }
        return corners
    }

    /// Appends `variant` (near or `far`) into `mesh` at `base` with its +y apex
    /// pointing along level `apexDirection`. Proper rotation (det = +1) keeps
    /// triangle winding and outward normals intact.
    static func append(_ variant: Variant, far: Bool, to mesh: inout Map3DMesh,
                       at base: Map3DPoint, apexDirection: Map3DPoint) {
        guard let decoded = model(variant, far: far) else { return }
        let along = Map3DPoint(apexDirection.x, 0, apexDirection.z).normalized ?? Map3DPoint(1, 0, 0)
        let right = along.cross(.up)
        func turned(_ p: Map3DPoint) -> Map3DPoint {
            along * p.y + Map3DPoint(0, p.z, 0) + right * p.x
        }
        let vertices = decoded.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let tri = vertices[start..<(start + 3)].map { v in
                Map3DVertex(base + turned(v.position),
                            normal: turned(Map3DPoint(v.nx, v.ny, v.nz)),
                            color: v.color, layer: v.layer)
            }
            mesh.appendTriangle(tri)
        }
    }
}

extension Map3DFlatironBuildings {
    static var encoded: [String: String] { Map3DMeshData.Map3DFlatironBuildingsMesh.encoded }
}
