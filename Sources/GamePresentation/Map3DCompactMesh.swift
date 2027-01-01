// Decision 2302: a scene mesh's vertices without the place on a surface's
// texture that most of them do not have. A landmark's plain colours, the
// ground, the furniture have none (u and v both 0), yet each took 8 bytes
// for it; and since a chunk is one mesh of its ground, its city and its
// landmarks together, some corner of every one has a place, so no whole
// mesh could go without. Here the places stand in a table of their own,
// after the vertices in the same buffer, with a row for each vertex that
// has one: those come first, so a vertex's number is its row's.

/// Decision 2302: ``Map3DPackedVertex`` less its `u` and `v`; decision 2530:
/// its normal, layer and whether it has a place in one word, 20 bytes:
/// - offset  0 (12 B): `x, y, z` (`Float32 × 3`, `.float3`)
/// - offset 12 ( 4 B): `color` (`UInt32`, `.uchar4Normalized`)
/// - offset 16 ( 4 B): ``packed`` (`UInt32`, `.uint`)
public struct Map3DCompactVertex: Hashable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var color: UInt32
    /// Bits 0–10 ``octX``, 11–21 ``octY``, 22–29 the ``code(layer:)`` of
    /// ``layer``, 30 ``textured``, 31 always 0. `map3dUnpackCompact…` in
    /// Metal take it apart as the properties below do.
    public var packed: UInt32

    public init(_ vertex: Map3DPackedVertex) {
        x = vertex.x
        y = vertex.y
        z = vertex.z
        color = vertex.color
        let oct = Self.oct(x: vertex.octX, y: vertex.octY)
        // The registry and the scene only hold layers that have a code
        // (`Map3DCompactMeshTests`); a new one without is its plain colour.
        let code = Self.code(layer: vertex.layer)
        assert(code != nil, "layer \(vertex.layer) has no code in 8 bits")
        packed = UInt32(bitPattern: oct.x) & 0x7FF | (UInt32(bitPattern: oct.y) & 0x7FF) << 11
            | (code ?? Self.plainCode) << 22 | (vertex.hasPlace ? 1 : 0) << 30
    }

    // MARK: The normal

    /// What 1 is in ``octX`` and ``octY``, -1023 to 1023.
    public static let octSteps: Int32 = 1_023

    /// The octahedral normal's two numbers, of ``octSteps``.
    public var octX: Int16 { Int16(truncatingIfNeeded: Int32(bitPattern: packed << 21) >> 21) }
    public var octY: Int16 { Int16(truncatingIfNeeded: Int32(bitPattern: packed << 10) >> 21) }

    /// The normal the vertex stage has of it.
    public var normal: Map3DPoint {
        Map3DPackedVertex.decodeOctNormal(Float(octX) / Float(Self.octSteps), Float(octY) / Float(Self.octSteps))
    }

    /// A 16-bit octahedral normal in steps of ``octSteps``, the same way
    /// round 0. Each number goes to its nearest step, but where both lie
    /// well to the same side of theirs the one farther off takes its next:
    /// the octahedron's faces are triangles and not squares, and that is the
    /// nearer corner there. At most 0.082° from the normal, 0.121° without.
    static func oct(x: Int16, y: Int16) -> (x: Int32, y: Int32) {
        let whole: Int32 = 32_767
        // Both as distances from 0, in `whole`ths of a step.
        let farX = abs(Int32(x)) * octSteps, farY = abs(Int32(y)) * octSteps
        var stepX = (farX + whole / 2) / whole, stepY = (farY + whole / 2) / whole
        let restX = farX - stepX * whole, restY = farY - stepY * whole
        if (restX < 0) == (restY < 0) {
            let onward: Int32 = restX < 0 ? -1 : 1, sizeX = abs(restX), sizeY = abs(restY)
            if sizeX >= sizeY {
                if 2 * sizeX + sizeY > whole { stepX += onward }
            } else if 2 * sizeY + sizeX > whole {
                stepY += onward
            }
        }
        (stepX, stepY) = (min(stepX, octSteps), min(stepY, octSteps))
        return (x < 0 ? -stepX : stepX, y < 0 ? -stepY : stepY)
    }

    // MARK: The layer

    /// ``Map3DVertex/layer``: -1 and under (``Map3DVertex/plain``…), or a
    /// ``Map3DSurface`` and 64 × its material's place in the textures + 1.
    public var layer: Int16 { Self.layer(code: packed >> 22 & 0xFF) }

    /// 1 when the vertex has a row in ``Map3DCompactMesh/places``; 0 when
    /// its place is (0, 0), which the vertex stage then fills in itself.
    public var textured: Int16 { Int16(packed >> 30 & 1) }

    /// Codes from here on are the layers below 0, as `layer` + 256.
    private static let firstBelowZero: UInt32 = 192
    private static let plainCode: UInt32 = 255
    /// The layers' steps before the first material's.
    private static let stepsBeforeMaterials = Map3DSurface.formConcrete.rawValue

    /// `layer` in 8 bits. A layer goes up to 1,436 (a surface of 29 over a
    /// material of four, in steps of 64 from the 19th on), but only some of
    /// them are one: a code is the surface in its low 5 bits and, over them,
    /// 0 or which material, or a layer below 0. `nil` for any other: a
    /// surface from 32 on, a material that is not one of the five from
    /// ``Map3DSurface/formConcrete`` on, a layer under -64.
    static func code(layer: Int16) -> UInt32? {
        let layer = Int(layer)
        if layer < 0 { return layer >= Int(firstBelowZero) - 256 ? UInt32(layer + 256) : nil }
        let (step, surface) = layer.quotientAndRemainder(dividingBy: Map3DPaint.detailStep)
        guard surface < 32 else { return nil }
        if step == 0 { return UInt32(surface) }
        let material = step - stepsBeforeMaterials
        return (1...5).contains(material) ? UInt32(material << 5 | surface) : nil
    }

    /// The layer whose ``code(layer:)`` is `code`, 0 to 255.
    static func layer(code: UInt32) -> Int16 {
        if code >= firstBelowZero { return Int16(Int(code) - 256) }
        let surface = Int(code & 31), material = Int(code >> 5)
        return Int16(surface + (material > 0 ? (stepsBeforeMaterials + material) * Map3DPaint.detailStep : 0))
    }
}

extension Map3DPackedVertex {
    /// Whether its place on the texture is anything but (0, 0) to the last
    /// bit: a -0 counts as one, so what the shader reads is what it read.
    var hasPlace: Bool { u.bitPattern | v.bitPattern != 0 }
}

/// Decision 2302: a scene mesh as its buffers hold it: the vertices of
/// ``Map3DPackedMesh`` (each once, decision 2267), those with a place on a
/// texture first, at 20 bytes (decision 2530), then the places, 8 bytes
/// each. The triangles are the mesh's, as many and in the same order.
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
    /// when no vertex reads them. A multiple of 4 and, after an odd number
    /// of vertices, not of 8: the shader reads them as `packed_float2`.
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
