// Decision 2267: a mesh as it goes to the GPU, each vertex once. The
// landmarks' decoder (``LandmarkMesh/tri(_:_:_:_:_:_:)``) gives every
// triangle three vertices of its own, and what is worked out from a mesh
// (its glow, its seasonal dress, whether it is closed) reads it three
// vertices a face, so the doubles stay until here, the last step before
// the buffers are made. Two triangles of one flat face, in one colour,
// have the same vertex where they meet to the last bit: it is kept once
// and both name it.

/// Decision 2267: ``Map3DMesh`` packed for the GPU (``Map3DPackedVertex``),
/// vertices whose 32 bytes are the same kept once. Its triangles are the
/// mesh's, as many and in the same order, each corner the same 32 bytes, so
/// what the vertex stage is given for them, and every count or range of
/// indices worked out from the mesh (``Map3DScene/Chunk/baseIndexCount``,
/// ``Map3DFarDetail``), holds as it is.
public struct Map3DPackedMesh: Equatable, Sendable {
    /// Whether the meshes sent to the GPU share their vertices; `false`
    /// sends them one for one, as before decision 2267.
    public static let weldsVertices = true

    /// Each once, in the order the mesh first has them.
    public let vertices: [Map3DPackedVertex]
    /// Three to a triangle, in the mesh's order.
    public let indices: [UInt32]

    public init(_ mesh: Map3DMesh, welding: Bool = Map3DPackedMesh.weldsVertices) {
        self.init(vertices: mesh.vertices, indices: mesh.indices, welding: welding)
    }

    init(vertices: [Map3DVertex], indices: [UInt32], welding: Bool = Map3DPackedMesh.weldsVertices) {
        let packed = Map3DPackedVertex.pack(vertices)
        guard welding, let welded = Self.welded(packed) else {
            self.vertices = packed
            self.indices = indices
            return
        }
        self.vertices = welded.vertices
        self.indices = indices.map { welded.places[Int($0)] }
    }

    /// Whether 16-bit indices reach every vertex.
    public var usesUInt16Indices: Bool { Map3DPackedVertex.canUseUInt16Indices(vertexCount: vertices.count) }

    /// The bytes its two buffers take on the GPU, its indices 16-bit where
    /// they fit.
    public var gpuBytes: Int { bytes(anIndex: usesUInt16Indices ? 2 : 4) }

    /// The bytes with every index at 4, as a chunk of more than 65,535
    /// vertices keeps them: what the landmarks' budget counts.
    public var budgetBytes: Int { bytes(anIndex: 4) }

    private func bytes(anIndex index: Int) -> Int {
        vertices.count * MemoryLayout<Map3DPackedVertex>.stride + indices.count * index
    }

    /// `packed` with each vertex once, in the order they first come, and
    /// where each went; `nil` when no two are the same. The bytes are
    /// compared, not the numbers: 0 and -0 are two vertices. The table
    /// (open addressing, at most half full) holds places in the result.
    private static func welded(_ packed: [Map3DPackedVertex]) -> (vertices: [Map3DPackedVertex], places: [UInt32])? {
        guard packed.count > 1 else { return nil }
        var size = 4
        while size < packed.count * 2 { size *= 2 }
        let mask = size - 1, empty = UInt32.max
        var table = [UInt32](repeating: empty, count: size)
        var kept: [Map3DPackedVertex] = []
        kept.reserveCapacity(packed.count)
        var places: [UInt32] = []
        places.reserveCapacity(packed.count)
        for vertex in packed {
            var slot = vertex.bitHash & mask
            while table[slot] != empty, !kept[Int(table[slot])].hasSameBits(as: vertex) { slot = (slot + 1) & mask }
            if table[slot] == empty {
                table[slot] = UInt32(kept.count)
                kept.append(vertex)
            }
            places.append(table[slot])
        }
        guard kept.count < packed.count else { return nil }
        // Kept until its buffer is made, or for good by a test: no more
        // room than it needs.
        return (Map3DMesh.trimmed(kept), places)
    }
}

extension Map3DPackedVertex {
    /// Its 32 bytes as four words.
    private var words: (UInt64, UInt64, UInt64, UInt64) {
        func word(_ low: UInt32, _ high: UInt32) -> UInt64 { UInt64(low) | UInt64(high) << 32 }
        func half(_ low: Int16, _ high: Int16) -> UInt32 {
            UInt32(UInt16(bitPattern: low)) | UInt32(UInt16(bitPattern: high)) << 16
        }
        return (word(x.bitPattern, y.bitPattern), word(z.bitPattern, half(octX, octY)),
                word(color, u.bitPattern), word(v.bitPattern, half(layer, pad)))
    }

    /// Whether the GPU is given the same 32 bytes for both.
    func hasSameBits(as other: Map3DPackedVertex) -> Bool { words == other.words }

    /// A number out of all its bits, not negative.
    fileprivate var bitHash: Int {
        let words = self.words
        var hash: UInt64 = 0x9e37_79b9_7f4a_7c15
        for word in [words.0, words.1, words.2, words.3] {
            hash = (hash ^ word) &* 0xff51_afd7_ed55_8ccd
            hash ^= hash >> 32
        }
        return Int(truncatingIfNeeded: hash >> 1)
    }
}
