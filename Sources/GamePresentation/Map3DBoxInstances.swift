import GameCore

// Decision 455: the simplified city's boxes (decision 238's `.far`: row
// houses, blocks of flats, offices, the houses along the real roads) kept
// as instances of one box rather than as vertices of their own, as
// mrdoob/slop-newyork (MIT) draws its city: each box is an instance of one
// 1 × 1 × 1 box (`js/buildings.js`). A box of ``Map3DMesh/addBox(base:forward:length:width:height:top:side:topPaint:frontPaint:flankPaint:capped:)``
// took 16–20 vertices of 40 bytes and 24–30 indices of 4 (736–920 bytes);
// an instance takes 88. The app's shader (`map3dBoxVertex`) makes the same
// corners, colours and texture places out of it that `addBox` laid, as
// ``vertices`` does here, where the tests compare them.
//
// Decision 2501: the box itself is in `Map3DGeometry.swift`, whose
// ``Map3DMesh`` keeps them; what is made of one is here.

extension Map3DBoxInstance {
    /// The triangles `addBox` laid for it: two to a face, the top only
    /// when ``capped``.
    public var triangleCount: Int { capped == 1 ? 10 : 8 }

    /// Its top's corners, where decision 342's cones look for the city's
    /// tops (``Map3DSeeThrough/tops(column:row:of:boxes:)``).
    var topCorners: [Map3DPoint] {
        Self.corners(base: base, along: along, length: length, width: width, height: height).up
    }

    /// Each face's colour and layer changed by `change` (decision 370's
    /// look, ``Map3DLook/restyle(_:keeping:strength:)``).
    mutating func restyle(_ change: (UInt32, Int16) -> (UInt32, Int16)) {
        (topColor, topLayer) = change(topColor, topLayer)
        (frontColor, frontLayer) = change(frontColor, frontLayer)
        (rightColor, rightLayer) = change(rightColor, rightLayer)
        (backColor, backLayer) = change(backColor, backLayer)
        (leftColor, leftLayer) = change(leftColor, leftLayer)
    }

    // MARK: What the shader makes of it

    /// The vertices of one box face by face, as `map3dBoxVertex` makes
    /// them: four to a face, its top (only when ``capped``), then its
    /// sides in `addBox`'s order, each counter-clockwise from outside.
    /// The template the app draws every box with is ``faceCorners`` and
    /// ``indices``: a vertex's number tells its face and corner.
    public var vertices: [Map3DVertex] {
        (capped == 0 ? 1..<5 : 0..<5).flatMap { face in (0..<4).map { vertex(face: face, corner: $0) } }
    }

    /// The template's corners, four to a face (top, front, right, back,
    /// left): which end (+1 front, −1 back), which side (+1 right, −1
    /// left) and whether at the top (1) or on the ground (0); its texture
    /// place's `u` and `v` as 0 or 1 of the face's.
    static let faceCorners: [(end: Float, side: Float, up: Float, u: Float, v: Float)] = [
        // Top: front left, back left, back right, front right.
        (1, -1, 1, 0, 0), (-1, -1, 1, 0, 0), (-1, 1, 1, 0, 0), (1, 1, 1, 0, 0),
        // Front: front right, front left, then above them.
        (1, 1, 0, 0, 0), (1, -1, 0, 1, 0), (1, -1, 1, 1, 1), (1, 1, 1, 0, 1),
        // Right: back right, front right.
        (-1, 1, 0, 0, 0), (1, 1, 0, 1, 0), (1, 1, 1, 1, 1), (-1, 1, 1, 0, 1),
        // Back: back left, back right.
        (-1, -1, 0, 0, 0), (-1, 1, 0, 1, 0), (-1, 1, 1, 1, 1), (-1, -1, 1, 0, 1),
        // Left: front left, back left.
        (1, -1, 0, 0, 0), (-1, -1, 0, 1, 0), (-1, -1, 1, 1, 1), (1, -1, 1, 0, 1),
    ]

    /// The template's triangles: two to a face, as `addQuad` lays them.
    public static let indices: [UInt16] = (0..<5).flatMap { face -> [UInt16] in
        let base = UInt16(face * 4)
        return [base, base + 1, base + 2, base, base + 2, base + 3]
    }

    /// Corner `corner` (0–3) of face `face` (0 its top, then front, right,
    /// back, left), as the shader works it out.
    func vertex(face: Int, corner: Int) -> Map3DVertex {
        let template = Self.faceCorners[face * 4 + corner]
        let along = along, across = Map3DPoint(-alongZ, 0, alongX)
        let position = base + along * (template.end * length * 0.5) + across * (template.side * width * 0.5) + Map3DPoint(0, template.up * height, 0)
        let normals = [Map3DPoint.up, along, across, -along, -across]
        let colors = [topColor, frontColor, rightColor, backColor, leftColor]
        let layers = [topLayer, frontLayer, rightLayer, backLayer, leftLayer]
        let place: (u: Float, v: Float)
        switch face {
        case 0: place = topWidth > 0 ? (position.x / topWidth, position.z / topHeight) : (0, 0)
        case 1, 3: place = (template.u * frontU, template.v * frontV)
        default: place = (template.u * flankU, template.v * flankV)
        }
        return Map3DVertex(position, normal: normals[face], color: colors[face], u: place.u, v: place.v, layer: Float(layers[face]))
    }

    /// The boxes as one mesh, as the shader draws them (the app before
    /// it drew instances, and the previews).
    public static func mesh(_ boxes: [Map3DBoxInstance]) -> Map3DMesh {
        var vertices: [Map3DVertex] = [], indices: [UInt32] = []
        vertices.reserveCapacity(boxes.count * 20)
        indices.reserveCapacity(boxes.count * 30)
        for box in boxes {
            let first = UInt32(vertices.count)
            let drawn = box.vertices
            vertices += drawn
            for face in 0..<UInt32(drawn.count / 4) {
                let base = first + face * 4
                indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        return Map3DMesh(vertices: vertices, indices: indices)
    }
}
