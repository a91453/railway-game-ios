// Decision 2302: a scene mesh's vertices without the place on a surface's
// texture that most of them do not have. A landmark's plain colours, the
// ground, the furniture have none (u and v both 0), yet each took 8 bytes
// for it; and since a chunk is one mesh of its ground, its city and its
// landmarks together, some corner of every one has a place, so no whole
// mesh could go without. Here the places stand in a table of their own,
// after the vertices in the same buffer, with a row for each vertex that
// has one: those come first, so a vertex's number is its row's.

/// Decision 2302: ``Map3DPackedVertex`` less its `u` and `v`, 24 bytes:
/// - offset  0 (12 B): `x, y, z` (`Float32 × 3`)
/// - offset 12 ( 4 B): `octX, octY` (`Int16 × 2`, `.short2Normalized`)
/// - offset 16 ( 4 B): `color` (`UInt32`, `.uchar4Normalized`)
/// - offset 20 ( 4 B): `layer`, `textured` (`Int16 × 2`, `.short2`)
public struct Map3DCompactVertex: Hashable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var octX: Int16
    public var octY: Int16
    public var color: UInt32
    public var layer: Int16
    /// 1 when the vertex has a row in ``Map3DCompactMesh/places``; 0 when
    /// its place is (0, 0), which the vertex stage then fills in itself.
    public var textured: Int16

    public init(_ vertex: Map3DPackedVertex) {
        x = vertex.x
        y = vertex.y
        z = vertex.z
        octX = vertex.octX
        octY = vertex.octY
        color = vertex.color
        layer = vertex.layer
        textured = vertex.hasPlace ? 1 : 0
    }
}

extension Map3DPackedVertex {
    /// Whether its place on the texture is anything but (0, 0) to the last
    /// bit: a -0 counts as one, so what the shader reads is what it read.
    var hasPlace: Bool { u.bitPattern | v.bitPattern != 0 }
}

/// Decision 2302: a scene mesh as its buffers hold it: the vertices of
/// ``Map3DPackedMesh`` (each once, decision 2267), those with a place on a
/// texture first, at 24 bytes, then the places, 8 bytes each. The triangles
/// are the mesh's, as many and in the same order. A vertex with a place
/// takes the 32 bytes it did, one without takes 24.
public struct Map3DCompactMesh: Equatable, Sendable {
    public let vertices: [Map3DCompactVertex]
    /// `u` and `v` of the first so many of ``vertices``.
    public let places: [SIMD2<Float>]
    /// Three to a triangle, in the mesh's order.
    public let indices: [UInt32]

    public init(_ mesh: Map3DMesh, welding: Bool = Map3DPackedMesh.weldsVertices) {
        self.init(Map3DPackedMesh(mesh, welding: welding))
    }

    public init(_ packed: Map3DPackedMesh) {
        let textured = packed.vertices.reduce(0) { $0 + ($1.hasPlace ? 1 : 0) }
        // In the order they came, unless some with a place follow one without.
        guard textured > 0, packed.vertices[..<textured].contains(where: { !$0.hasPlace }) else {
            vertices = packed.vertices.map(Map3DCompactVertex.init)
            places = packed.vertices[..<textured].map { SIMD2($0.u, $0.v) }
            indices = packed.indices
            return
        }
        var first: [Map3DCompactVertex] = [], rest: [Map3DCompactVertex] = [], places: [SIMD2<Float>] = []
        first.reserveCapacity(packed.vertices.count)
        rest.reserveCapacity(packed.vertices.count - textured)
        places.reserveCapacity(textured)
        var moved: [UInt32] = []
        moved.reserveCapacity(packed.vertices.count)
        for vertex in packed.vertices {
            if vertex.hasPlace {
                moved.append(UInt32(first.count))
                first.append(Map3DCompactVertex(vertex))
                places.append(SIMD2(vertex.u, vertex.v))
            } else {
                moved.append(UInt32(textured + rest.count))
                rest.append(Map3DCompactVertex(vertex))
            }
        }
        vertices = first + rest
        self.places = places
        indices = packed.indices.map { moved[Int($0)] }
    }

    /// Whether 16-bit indices reach every vertex.
    public var usesUInt16Indices: Bool { Map3DPackedVertex.canUseUInt16Indices(vertexCount: vertices.count) }

    /// Where ``places`` start in the vertex buffer, in bytes: 0 with none,
    /// when no vertex reads them.
    public var placesOffset: Int { places.isEmpty ? 0 : vertices.count * MemoryLayout<Map3DCompactVertex>.stride }

    /// The vertex buffer's bytes: the vertices, then the places.
    public var vertexBytes: Int {
        vertices.count * MemoryLayout<Map3DCompactVertex>.stride + places.count * MemoryLayout<SIMD2<Float>>.stride
    }

    /// Writes the vertex buffer, ``vertexBytes`` of it, to `buffer`.
    public func writeVertices(to buffer: UnsafeMutableRawPointer) {
        vertices.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { buffer.copyMemory(from: base, byteCount: bytes.count) }
        }
        places.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { (buffer + placesOffset).copyMemory(from: base, byteCount: bytes.count) }
        }
    }

    /// The bytes its two buffers take on the GPU, its indices 16-bit where
    /// they fit.
    public var gpuBytes: Int { vertexBytes + indices.count * (usesUInt16Indices ? 2 : 4) }

    /// The bytes with every index at 4, as a chunk of more than 65,535
    /// vertices keeps them: what the landmarks' budget counts.
    public var budgetBytes: Int { vertexBytes + indices.count * 4 }
}
