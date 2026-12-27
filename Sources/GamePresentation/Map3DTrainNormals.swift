import Foundation

/// Decision 2268: the way a studio train's corners face, for the light. A
/// mesh carries only its corners, each shared by the triangles round it
/// (`tools/train-models/glb_to_swift.py`), so its decoder
/// (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:cabGlass:lamps:perMetre:smooth:)``)
/// works the normals out. Two painted faces of one colour that meet at less
/// than 35° are one curved surface (a nose, a roof's shoulder): at the
/// corners they share the light runs on from one to the other. Decision
/// 2281: so are two of different colours that meet at less than 25°, a
/// livery's band on one shell. A sharper edge (a door's or a window's frame,
/// a skirt's hem, a box on the roof), glass and lamps stay as hard as they
/// were.
///
/// Only the normals change: the triangles, their order and their corners
/// are what they were, so the door table, the liveries and the lamps still
/// find theirs.
enum Map3DTrainNormals {
    /// cos 35°: faces of one colour whose normals' dot product is over this
    /// are smoothed.
    static let autoSmoothCosThreshold: Float = 0.819152
    /// cos 25°: the same for two painted faces of different colours.
    static let crossColorSmoothCosThreshold: Float = 0.906308

    /// One triangle of a mesh: its corners' indices among the mesh's points.
    struct Face {
        let corners: (Int, Int, Int)
        let color: UInt32
        /// Its own normal, one long.
        let normal: Map3DPoint
        /// The same way, twice its area long: how much it counts for.
        let weight: Map3DPoint
        /// Whether it is painted, not glass and not a lamp.
        let smooths: Bool
    }

    /// The normals of `faces`' corners, three to a face in their order. A
    /// corner's is the sum of the weights of the painted faces that share its
    /// point and are within the threshold (their colours the same or not) of
    /// its face, one long; a corner with no such neighbour facing another way
    /// keeps its face's own to the bit.
    static func smoothed(_ faces: [Face], pointCount: Int) -> [Map3DPoint] {
        // The smoothed faces round each point: `round[start[p]..<start[p + 1]]`.
        var start = [Int](repeating: 0, count: pointCount + 1)
        for face in faces where face.smooths {
            start[face.corners.0 + 1] += 1
            start[face.corners.1 + 1] += 1
            start[face.corners.2 + 1] += 1
        }
        for point in 0..<pointCount { start[point + 1] += start[point] }
        var next = start
        var round = [Int](repeating: 0, count: start[pointCount])
        for (index, face) in faces.enumerated() where face.smooths {
            for point in [face.corners.0, face.corners.1, face.corners.2] {
                round[next[point]] = index
                next[point] += 1
            }
        }
        var normals: [Map3DPoint] = []
        normals.reserveCapacity(faces.count * 3)
        for face in faces {
            guard face.smooths else {
                normals += [face.normal, face.normal, face.normal]
                continue
            }
            for point in [face.corners.0, face.corners.1, face.corners.2] {
                var sum = Map3DPoint(0, 0, 0), turns = false
                for index in round[start[point]..<start[point + 1]] {
                    let other = faces[index]
                    let threshold = other.color == face.color ? autoSmoothCosThreshold : crossColorSmoothCosThreshold
                    guard other.normal.dot(face.normal) > threshold else { continue }
                    sum = sum + other.weight
                    if other.normal != face.normal { turns = true }
                }
                normals.append(turns ? sum.normalized ?? face.normal : face.normal)
            }
        }
        return normals
    }

    /// The way the triangle at `first` itself faces, whatever its corners'
    /// normals: what decides whether it is a side, a roof or an underside.
    /// A flat triangle's is its corners' own, to the bit.
    static func faceNormal(_ vertices: [Map3DVertex], _ first: Int) -> Map3DPoint {
        let a = vertices[first], b = vertices[first + 1], c = vertices[first + 2]
        let own = Map3DPoint(a.nx, a.ny, a.nz), second = Map3DPoint(b.nx, b.ny, b.nz), third = Map3DPoint(c.nx, c.ny, c.nz)
        if own == second, own == third { return own }
        guard let normal = (b.position - a.position).cross(c.position - a.position).normalized else { return own }
        return normal.dot(own + second + third) < 0 ? -normal : normal
    }

    /// Makes the triangle at `first` flat again: a face turned to glass or
    /// lit as a lamp after its mesh was decoded.
    static func flatten(_ vertices: inout [Map3DVertex], _ first: Int) {
        let normal = faceNormal(vertices, first)
        for at in first..<first + 3 { (vertices[at].nx, vertices[at].ny, vertices[at].nz) = (normal.x, normal.y, normal.z) }
    }

    /// The normal `share` of the way from `a`'s to `b`'s, where an edge
    /// between them is cut; a flat triangle's to the bit.
    static func between(_ a: Map3DVertex, _ b: Map3DVertex, at share: Float) -> Map3DPoint {
        let from = Map3DPoint(a.nx, a.ny, a.nz), to = Map3DPoint(b.nx, b.ny, b.nz)
        return from == to ? from : (from + (to - from) * share).normalized ?? from
    }
}
