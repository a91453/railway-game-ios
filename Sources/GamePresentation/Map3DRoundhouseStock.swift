import Foundation

/// Decision 581, later: the locomotives standing in the Changhua
/// Roundhouse. They are scenery, drawn with the roundhouse, not trains the
/// player runs. Each stall keeps the same locomotive every time; none is
/// picked at random.
///
/// A locomotive stands on a stall's centre line (decision 1154's model
/// leaves every stall open, its piers on the outline's front), its front
/// towards the turntable and through the doorway, the rest under the roof,
/// as the real roundhouse's engines wait with their noses at the open
/// doors.
enum Map3DRoundhouseStock {
    /// The locomotives the roundhouse keeps: the depot's diesels. No
    /// electric one, the model draws no overhead wire; no steam one yet,
    /// the steam locomotive then measured standing 4.76 m on the rails,
    /// above decision 581's 4.50 m lintel (decision 1154's is 5.29 m).
    enum Kind: CaseIterable, Sendable {
        /// The R100 in TRA orange (``Map3DR100``).
        case r100
        /// The R200 (``Map3DR200``), the newer diesel.
        case r200

        /// The locomotive, wheels at 0, its front +x, its left +y: its
        /// own far model when `far`.
        func model(far: Bool) -> Map3DModelPack.Model {
            switch self {
            case .r100: Map3DR100.model(far: far)
            case .r200: Map3DR200.model(far: far)
            }
        }
    }

    /// Which stall (1 = east … 12 = west, as decision 581 numbers them)
    /// holds which locomotive, and how far its front stands out of the
    /// doorway, in metres. No two side by side, so the noses keep apart.
    static let parked: [(stall: Int, kind: Kind, out: Float)] = [
        (1, .r100, 2.0),
        (4, .r200, 2.0),
        (10, .r100, 2.0),
        (12, .r200, 2.0),
    ]

    /// The rails' top above the ground, where the wheels stand (decision
    /// 1154's stall rails on their bed).
    static let railTop: Float = 0.19

    /// The middle of stall `stall`'s track, in degrees round the
    /// roundhouse's focus.
    static func axis(ofStall stall: Int) -> Float {
        let bounds = LandmarkMesh.roundhouseStallBounds
        return 0.5 * (bounds[stall - 1] + bounds[stall])
    }

    /// The radius from the focus of the locomotive's own origin, so that its
    /// front stands `out` metres outside the doorway.
    static func originRadius(stall: Int, front: Float, out: Float) -> Float {
        LandmarkMesh.roundhouseStallRIn[stall - 1] - out + front
    }

    /// The locomotives in the roundhouse model's own space (as
    /// ``Map3DTaipeiLandmark/model(full:)``: +x east, +y north, +z up,
    /// metres round the roundhouse's middle): close by in full, far off
    /// their own far models.
    static func model(full: Bool) -> LandmarkMesh {
        var mesh = LandmarkMesh(full: full)
        let focus = LandmarkMesh.roundhouseFocus
        for spot in parked {
            let deg = axis(ofStall: spot.stall), rad = deg * .pi / 180
            let outward = (x: cos(rad), y: sin(rad))
            let model = spot.kind.model(far: !full)
            let r0 = originRadius(stall: spot.stall, front: model.maximum.x, out: spot.out)
            let origin = (x: focus.x + r0 * outward.x, y: focus.y + r0 * outward.y)
            // Its front (+x) inwards, towards the turntable.
            let c = -outward.x, s = -outward.y
            let base = UInt32(mesh.vertices.count)
            for v in model.vertices {
                let x = origin.x + v.x * c - v.y * s, y = origin.y + v.x * s + v.y * c
                // Parked: its lamps are not lit.
                let layer = v.layer == Map3DVertex.glowing ? Map3DVertex.plain : v.layer
                mesh.vertices.append(Map3DVertex(Map3DPoint(x, y, v.z + railTop),
                                                 normal: Map3DPoint(v.nx * c - v.ny * s, v.nx * s + v.ny * c, v.nz),
                                                 color: v.color, u: v.u, v: v.v, layer: layer))
            }
            mesh.indices += (0 ..< UInt32(model.vertices.count)).map { base + $0 }
        }
        return mesh
    }
}

extension LandmarkMesh {
    /// Decision 581: the focus the 12 stalls radiate from, the middle of
    /// OpenStreetMap's turntable (way 220285048) from way 220285047's
    /// bounding-box middle.
    static let roundhouseFocus: P2 = (6.64, -32.91)

    /// Decision 1154: the 13 pier angles (degrees round the focus)
    /// bounding stalls 1…12, east to west: the fan's two ends on
    /// OpenStreetMap's outline, and between them midway between the
    /// stall tracks' bearings (`tools/landmarks/changhua_roundhouse.py`).
    static let roundhouseStallBounds: [Float] = [
        55.64, 64.37, 72.18, 79.95, 88.58,
        97.26, 105.65, 113.25, 121.36,
        130.10, 139.27, 148.71, 157.50,
    ]

    /// Decision 1154: each stall's doorway radius, the piers' faces on
    /// the outline's front, at the stall's middle.
    static let roundhouseStallRIn: [Float] = [
        28.50, 28.68, 28.84, 28.80,
        28.87, 28.98, 29.37, 29.49,
        29.45, 29.56, 29.90, 30.42,
    ]

    /// Decision 1154: each stall's back wall's radius, the old model's
    /// depth on the outline (stalls 5–8's addition reaches 58 m behind).
    static let roundhouseStallROut: [Float] = [
        52.11, 52.26, 52.20, 52.41,
        52.48, 52.48, 52.48, 52.48,
        52.55, 52.51, 52.70, 52.88,
    ]
}
