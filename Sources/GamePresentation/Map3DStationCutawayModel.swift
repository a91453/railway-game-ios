// Decision 2516: a station's model as the cutaway view draws it (decision
// 1825's rules over decision 1819's model), the same pieces, colours and
// opacities Android's viewer builds (`StationCutawayMesh.kt`, decision
// 1853). Plain arrays, uploaded once: nothing the player chooses builds
// geometry again. No Metal here, so Linux tests what the view draws.

import Foundation

extension Map3DStationCutaway {
    /// One corner as the view's shader reads it: 16 bytes, three floats of
    /// position and four bytes of colour (red first; sRGB, its alpha the
    /// piece's opacity). The colour has its face's shade in it already, so
    /// the view needs no light and no normals.
    public struct Vertex: Hashable, Sendable {
        public var x: Float
        public var y: Float
        public var z: Float
        public var color: UInt32

        public init(_ position: Map3DPoint, color: UInt32) {
            x = position.x
            y = position.y
            z = position.z
            self.color = color
        }

        public var position: Map3DPoint { Map3DPoint(x, y, z) }
    }

    /// One piece ready to upload: three 16-bit indices a triangle.
    public struct PieceMesh: Sendable {
        public let piece: Piece
        public let vertices: [Vertex]
        public let indices: [UInt16]
    }

    /// A station's pieces.
    public struct Model: Sendable {
        public let meshes: [PieceMesh]
        /// Each mesh's piece, in the same order (``Plan/drawOrder(of:in:eye:)``
        /// answers with places in it).
        public let pieces: [Piece]
        /// The switches that have something to put away.
        public let toggles: [PartToggle]

        init(meshes: [PieceMesh]) {
            self.meshes = meshes
            pieces = meshes.map(\.piece)
            let present = Set(pieces.compactMap(\.part.toggle))
            toggles = PartToggle.allCases.filter(present.contains)
        }

        /// The demonstration station's; `nil` when a storey of `plan` has
        /// nothing to draw (its model could not be read), rather than a view
        /// with a storey missing. Takes a moment: call it off the main thread.
        public static func minquanWest(plan: Plan = .minquanWest) -> Model? {
            let meshes = Map3DMinquanWestStation.groups.flatMap { group in
                build(storey: StoreyID(rawValue: group.storey.rawValue), part: group.part.rawValue, material: group.material,
                      color: Map3DMinquanWestStation.colour(of: group.material), points: group.points, triangles: group.triangles, plan: plan)
            }
            let drawn = Set(meshes.map(\.piece.storey))
            return !meshes.isEmpty && plan.storeys.allSatisfy { drawn.contains($0.id) } ? Model(meshes: meshes) : nil
        }

        /// One group of a model as pieces: none for what a view does not
        /// take (``Part/init(modelName:)``). What is looked through is cut in
        /// two along its storey's line, the near side and the far side, so
        /// that each has its own place in the order.
        static func build(storey: StoreyID, part name: String, material: String, color: UInt32, points: [Map3DPoint], triangles: [[Int]],
                          plan: Plan) -> [PieceMesh] {
            guard let part = Part(modelName: name), let level = plan.storey(storey)?.level else { return [] }
            // A face with no area has no way it looks and nothing to show.
            let faces = triangles.filter { face in
                face.count == 3 && face.allSatisfy(points.indices.contains)
                    && (points[face[1]] - points[face[0]]).cross(points[face[2]] - points[face[0]]).normalized != nil
            }
            guard !faces.isEmpty else { return [] }
            let opacity = opacity(part: name, material: material)
            var sides = [faces]
            if opacity < 1 {
                // The upper storeys lie along the first section's line, the
                // transfer hall and what is under it along the second's.
                let across = plan.sections.indices.contains(level <= -2 ? 1 : 0) ? plan.sections[level <= -2 ? 1 : 0] : Map3DPoint(1, 0, 0)
                let reach = points.map(across.dot)
                let middle = ((reach.min() ?? 0) + (reach.max() ?? 0)) / 2
                func isNear(_ face: [Int]) -> Bool { face.reduce(0) { $0 + reach[$1] } / 3 < middle }
                sides = [faces.filter(isNear), faces.filter { !isNear($0) }].filter { !$0.isEmpty }
            }
            return sides.map { mesh($0, points: points, storey: storey, part: part, color: color, opacity: opacity) }
        }

        private static func mesh(_ faces: [[Int]], points: [Map3DPoint], storey: StoreyID, part: Part, color: UInt32, opacity: Float) -> PieceMesh {
            struct Corner: Hashable {
                let point: Int
                let shade: Float
            }
            let alpha = UInt32((opacity * 255).rounded()) << 24
            var known: [Corner: UInt16] = [:]
            var vertices: [Vertex] = []
            var indices: [UInt16] = []
            indices.reserveCapacity(faces.count * 3)
            for face in faces {
                let shade = shade(points[face[0]], points[face[1]], points[face[2]])
                for point in face {
                    // A corner is kept once for each shade it is seen in.
                    let corner = Corner(point: point, shade: shade)
                    if let index = known[corner] {
                        indices.append(index)
                        continue
                    }
                    let index = UInt16(vertices.count)
                    known[corner] = index
                    vertices.append(Vertex(points[point], color: Map3DColor.shaded(color, shade) & 0x00FF_FFFF | alpha))
                    indices.append(index)
                }
            }
            var low = vertices[0].position, high = low
            for vertex in vertices {
                low = Map3DPoint(min(low.x, vertex.x), min(low.y, vertex.y), min(low.z, vertex.z))
                high = Map3DPoint(max(high.x, vertex.x), max(high.y, vertex.y), max(high.z, vertex.z))
            }
            return PieceMesh(piece: Piece(storey: storey, part: part, bounds: Bounds(low, high), opacity: opacity), vertices: vertices, indices: indices)
        }

        /// How bright a face is: the tops brightest, the undersides darkest,
        /// the sides by the way they face; in 255 steps.
        static func shade(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint) -> Float {
            guard let n = (b - a).cross(c - a).normalized else { return 1 }
            let side = 0.78 + 0.10 * (0.6 * n.x + 0.8 * n.z)
            let level: Float = n.y >= 0 ? 1 : 0.62
            let up = abs(n.y)
            return ((side * (1 - up) + level * up) * 255).rounded() / 255
        }

        /// How much of a group shows: the shell and the covers are faint,
        /// the glass lets most through, what people walk on and hold is
        /// whole.
        static func opacity(part: String, material: String) -> Float {
            switch part {
            case "dwall": 0.16
            case "wall": 0.30
            case "ceil", "mep": 0.12
            case "roof" where material == "white": 0.30
            default: glass.contains(material) ? 0.30 : 1
            }
        }

        private static let glass: Set<String> = ["roofglass", "pavglass", "glass", "gateO", "liftglass"]
    }

    // MARK: - The walk

    /// The walk as a rod along each leg of `line`, `halfWidth` metres to
    /// each side and past each end, so that the corners meet:
    /// ``legVertices`` corners a leg, joined by ``walkIndices(legs:)``.
    public static func walkVertices(_ line: Polyline, halfWidth: Float = 0.6, color: UInt32) -> [Vertex] {
        zip(line.points, line.points.dropFirst()).flatMap { from, to -> [Vertex] in
            let way = (to - from).normalized ?? Map3DPoint(1, 0, 0)
            // Level and across the leg; any level way across an upright one.
            let across = Map3DPoint(-way.z, 0, way.x).normalized ?? Map3DPoint(1, 0, 0)
            let over = across.cross(way)
            let sides: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            return [from - way * halfWidth, to + way * halfWidth].flatMap { middle in
                sides.map { Vertex(middle + across * ($0.0 * halfWidth) + over * ($0.1 * halfWidth), color: color) }
            }
        }
    }

    public static let legVertices = 8

    public static func walkIndices(legs: Int) -> [UInt16] {
        let box: [UInt16] = [
            0, 1, 2, 0, 2, 3, 4, 6, 5, 4, 7, 6,
            0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2, 2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0,
        ]
        return (0..<max(legs, 0)).flatMap { leg in box.map { $0 + UInt16(leg * legVertices) } }
    }

    /// The light that runs along the walk, around the origin.
    public static func walkLight(radius: Float = 2.4, color: UInt32, rings: Int = 8, sides: Int = 12) -> (vertices: [Vertex], indices: [UInt16]) {
        var vertices: [Vertex] = [], indices: [UInt16] = []
        for ring in 0...rings {
            for side in 0...sides {
                let down = Float.pi * Float(ring) / Float(rings), round = 2 * Float.pi * Float(side) / Float(sides)
                let level = sinf(down)
                vertices.append(Vertex(Map3DPoint(level * cosf(round), cosf(down), level * sinf(round)) * radius, color: color))
                guard ring < rings, side < sides else { continue }
                let a = UInt16(ring * (sides + 1) + side), b = a + UInt16(sides + 1)
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        return (vertices, indices)
    }
}
