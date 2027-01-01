import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2302: a scene mesh's vertices without the places on a texture,
/// those of the few that have one in a table after them
/// (``Map3DCompactMesh``): to the last bit what the 32-byte vertices gave
/// the shader, for every corner of every triangle, in the same order.
/// Decision 2530: at 20 bytes, all of it still to the last bit but the
/// normal, which is within 0.09 degrees.
final class Map3DCompactMeshTests: XCTestCase {
    /// A word's fields as the shader takes them out (`extract_bits`, which
    /// carries a signed number's sign up), written apart from the Swift
    /// properties on purpose.
    private static func shaders(_ word: UInt32) -> (octX: Int, octY: Int, layer: Int, textured: Bool) {
        func bits(_ from: UInt32, _ count: UInt32) -> Int { Int(word / (1 << from) % (1 << count)) }
        func signed(_ from: UInt32) -> Int { bits(from, 11) >= 1_024 ? bits(from, 11) - 2_048 : bits(from, 11) }
        let code = bits(22, 8)
        return (signed(0), signed(11), code >= 192 ? code - 256 : code % 32 + (code >= 32 ? (18 + code / 32) * 64 : 0), bits(30, 1) != 0)
    }

    /// The 32-byte vertex that vertex `number` of a buffer holds, read from
    /// its bytes as `map3dCompactVertex` reads them, its normal in 1,023rds.
    /// Every read is where its type may be: `load` traps on one that is not.
    private func vertex(_ number: Int, in buffer: UnsafeRawBufferPointer, placesOffset: Int) -> Map3DPackedVertex {
        func float(_ at: Int) -> Float { buffer.load(fromByteOffset: at, as: Float.self) }
        let at = number * 20, held = Self.shaders(buffer.load(fromByteOffset: at + 16, as: UInt32.self))
        let place = held.textured ? (float(placesOffset + number * 8), float(placesOffset + number * 8 + 4)) : (0, 0)
        var vertex = Map3DPackedVertex(Map3DVertex(Map3DPoint(float(at), float(at + 4), float(at + 8)), normal: Map3DPoint(0, 1, 0),
                                                   color: buffer.load(fromByteOffset: at + 12, as: UInt32.self),
                                                   u: place.0, v: place.1, layer: Float(held.layer)))
        (vertex.octX, vertex.octY) = (Int16(held.octX), Int16(held.octY))
        return vertex
    }

    /// `vertex` with its normal as 20 bytes hold it.
    private static func rounded(_ vertex: Map3DPackedVertex) -> Map3DPackedVertex {
        var vertex = vertex
        let oct = Map3DCompactVertex.oct(x: vertex.octX, y: vertex.octY)
        (vertex.octX, vertex.octY) = (Int16(oct.x), Int16(oct.y))
        return vertex
    }

    private static func degrees(_ a: Map3DPoint, _ b: Map3DPoint) -> Double {
        let (ax, ay, az, bx, by, bz) = (Double(a.x), Double(a.y), Double(a.z), Double(b.x), Double(b.y), Double(b.z))
        let (x, y, z) = (ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx)
        return atan2((x * x + y * y + z * z).squareRoot(), ax * bx + ay * by + az * bz) * 180 / .pi
    }

    /// Holds `mesh`'s buffers against its 32-byte vertices'.
    @discardableResult
    private func check(_ mesh: Map3DMesh, _ name: String, welding: Bool = true, file: StaticString = #filePath,
                       line: UInt = #line) -> (packed: Map3DPackedMesh, compact: Map3DCompactMesh) {
        let packed = Map3DPackedMesh(mesh, welding: welding), compact = Map3DCompactMesh(mesh, welding: welding)
        let textured = packed.vertices.filter { $0.u.bitPattern != 0 || $0.v.bitPattern != 0 }.count
        XCTAssertEqual(compact.vertices.count, packed.vertices.count, name, file: file, line: line)
        XCTAssertEqual(compact.places.count, textured, "\(name): a row for each vertex with a place, no other", file: file, line: line)
        XCTAssertTrue(compact.vertices[..<compact.places.count].allSatisfy { $0.textured == 1 }, "\(name): those first", file: file, line: line)
        XCTAssertTrue(compact.vertices[compact.places.count...].allSatisfy { $0.textured == 0 }, "\(name): no other reads the table", file: file, line: line)
        XCTAssertEqual(compact.vertexBytes, packed.vertices.count * 20 + textured * 8, name, file: file, line: line)
        XCTAssertEqual(compact.gpuBytes, packed.gpuBytes - 12 * packed.vertices.count + 8 * textured, name, file: file, line: line)
        XCTAssertEqual(compact.budgetBytes, packed.budgetBytes - 12 * packed.vertices.count + 8 * textured, name, file: file, line: line)
        XCTAssertEqual(compact.placesOffset % 4, 0, name, file: file, line: line)
        XCTAssertEqual(compact.indices.count, packed.indices.count, "\(name): as many triangles", file: file, line: line)
        XCTAssertEqual(compact.usesUInt16Indices, packed.usesUInt16Indices, name, file: file, line: line)
        guard compact.indices.count == packed.indices.count else { return (packed, compact) }
        XCTAssertTrue(compact.indices.allSatisfy { $0 < compact.vertices.count }, name, file: file, line: line)
        // As the renderer writes it, with a mark past its end.
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: compact.vertexBytes + 8, alignment: 16)
        defer { buffer.deallocate() }
        for place in buffer.indices { buffer[place] = 0xA5 }
        if let base = buffer.baseAddress { compact.writeVertices(to: base) }
        XCTAssertTrue(buffer[compact.vertexBytes...].allSatisfy { $0 == 0xA5 }, "\(name): written past its end", file: file, line: line)
        let read = compact.vertices.indices.map { vertex($0, in: UnsafeRawBufferPointer(buffer), placesOffset: compact.placesOffset) }
        XCTAssertNil(packed.indices.indices.first {
            !read[Int(compact.indices[$0])].hasSameBits(as: Self.rounded(packed.vertices[Int(packed.indices[$0])]))
        }, "\(name): a corner that is not the one it was", file: file, line: line)
        return (packed, compact)
    }

    /// As the vertex descriptor and `Map3DCompactVertexIn` lay it out.
    func testTheLayoutIsTheShaders() {
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.stride, 20)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.size, 20)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.alignment, 4)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.x), 0)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.color), 12)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.packed), 16)
        XCTAssertEqual(MemoryLayout<SIMD2<Float>>.stride, 8)
    }

    private func compact(normal: Map3DPoint, layer: Float = Map3DVertex.plain, u: Float = 0) -> Map3DCompactVertex {
        Map3DCompactVertex(Map3DPackedVertex(Map3DVertex(Map3DPoint(1, 2, 3), normal: normal, color: 0xFF01_0203, u: u, layer: layer)))
    }

    /// Decision 2530: normals all over the sphere, its axes, its diagonals
    /// and the octahedron's edges: how far the one held is from the one
    /// given, and that Swift takes it out of the word as the shader does.
    func testTheNormals() {
        var worst = 0.0, sum = 0.0, count = 0.0
        func hold(_ x: Double, _ y: Double, _ z: Double) {
            let length = (x * x + y * y + z * z).squareRoot()
            let normal = Map3DPoint(Float(x / length), Float(y / length), Float(z / length)), held = compact(normal: normal)
            let word = Self.shaders(held.packed)
            if word.octX != Int(held.octX) || word.octY != Int(held.octY) || max(abs(word.octX), abs(word.octY)) > 1_023 || held.packed >> 31 != 0 {
                XCTFail("\(normal): \(word) in the shader, \(held.octX), \(held.octY) in Swift")
            }
            let off = Self.degrees(held.normal, normal)
            (worst, sum, count) = (max(worst, off), sum + off, count + 1)
        }
        let samples = 400_000
        for i in 0..<samples {
            let z = 1 - 2 * (Double(i) + 0.5) / Double(samples), around = Double(i) * 2.399963229728653, across = (1 - z * z).squareRoot()
            hold(across * cos(around), across * sin(around), z)
        }
        for i in 0..<3_600 {
            let (c, s) = (cos(Double(i) * .pi / 1_800), sin(Double(i) * .pi / 1_800))
            hold(c, 0, s)
            hold(c, s, 0)
            hold(0, c, s)
        }
        print("COMPACT-VERTEX-2530 normals: \(Int(count)) held, at most \(worst) degrees off, \(sum / count) on average")
        XCTAssertLessThan(worst, 0.09)
        // What most of a map faces is held exactly: up, down and the axes.
        for axis in [Map3DPoint(1, 0, 0), Map3DPoint(-1, 0, 0), Map3DPoint(0, 1, 0), Map3DPoint(0, -1, 0), Map3DPoint(0, 0, 1), Map3DPoint(0, 0, -1)] {
            let held = compact(normal: axis).normal
            XCTAssertTrue(held.x == axis.x && held.y == axis.y && held.z == axis.z, "\(axis): \(held)")
        }
        // A wall stays upright, and turned half round it faces right away.
        for i in 0..<3_600 {
            let (c, s) = (Float(cos(Double(i) * .pi / 1_800)), Float(sin(Double(i) * .pi / 1_800)))
            XCTAssertEqual(compact(normal: Map3DPoint(c, 0, s)).normal.y, 0, "\(i)")
        }
    }

    /// Every pair of numbers a 16-bit normal may have near the ends and
    /// round 0 stays in 1,023, the same way round 0; and every number the
    /// word may hold comes back with its sign.
    func testTheNormalsNumbers() {
        let ends = [-32_767, -32_766, -32_752, -32_751, -16_384, -33, -32, -17, -16, -15, -1, 0, 1, 15, 16, 17, 32, 33, 16_384, 32_751, 32_752, 32_766, 32_767].map(Int16.init)
        for x in ends {
            for y in ends {
                let held = Map3DCompactVertex.oct(x: x, y: y), turned = Map3DCompactVertex.oct(x: -x, y: -y)
                XCTAssertTrue(abs(held.x) <= 1_023 && abs(held.y) <= 1_023, "\(x), \(y)")
                XCTAssertTrue(turned.x == -held.x && turned.y == -held.y, "\(x), \(y)")
            }
        }
        for (x, held) in [(-32_767, -1_023), (-16, 0), (-32, -1), (0, 0), (16, 0), (32, 1), (32_767, 1_023)] as [(Int16, Int32)] {
            XCTAssertEqual(Map3DCompactVertex.oct(x: x, y: 0).x, held)
            XCTAssertEqual(Map3DCompactVertex.oct(x: 0, y: x).y, held)
        }
        var vertex = compact(normal: .up)
        for number in -1_023...1_023 {
            let bits = UInt32(bitPattern: Int32(number)) & 0x7FF, other = UInt32(bitPattern: Int32(-number)) & 0x7FF
            vertex.packed = bits | other << 11 | 0x7FC0_0000
            XCTAssertTrue(Int(vertex.octX) == number && Int(vertex.octY) == -number, "\(number)")
            XCTAssertTrue(Self.shaders(vertex.packed).octX == number && Self.shaders(vertex.packed).octY == -number, "\(number)")
        }
    }

    /// Every layer a face may have (``Map3DVertex``'s below 0, a surface on
    /// its own and over each material: 1,436 at most) comes back out of its
    /// 8 bits, with a place and without; each of the 256 codes is one layer;
    /// and what has none is told.
    func testTheLayers() {
        var layers = [Map3DVertex.plain, Map3DVertex.glowing, Map3DVertex.water, Map3DVertex.ice, Map3DVertex.curtainGlass, Map3DVertex.roofTiles,
                      Map3DVertex.floorLines, Map3DVertex.towerGlass, Map3DVertex.road, Map3DVertex.floodlit, Map3DVertex.trainGlass,
                      Map3DVertex.trainSteel, Map3DVertex.trainGlassLit, Map3DVertex.transparentGlass, Map3DVertex.transparentGlassLit,
                      Map3DVertex.nightLit, Map3DVertex.roadMarking]
        for surface in Map3DSurface.allCases {
            for material in [nil] + Map3DSurface.materials.map(Optional.some) {
                layers.append(Map3DPaint(surface, .tile(width: 1, height: 1), detail: material).layer)
            }
        }
        XCTAssertEqual(Set(layers).count, 17 + 29 * 5)
        XCTAssertEqual(layers.min(), -21)
        XCTAssertEqual(layers.max(), 1_436)
        for layer in layers {
            for u in [0, 1.5] as [Float] {
                let held = compact(normal: Map3DPoint(-0.6, 0, -0.8), layer: layer, u: u), word = Self.shaders(held.packed)
                XCTAssertEqual(Float(held.layer), layer)
                XCTAssertEqual(Float(word.layer), layer)
                XCTAssertEqual(held.textured, u == 0 ? 0 : 1)
                XCTAssertEqual(word.textured, u != 0)
                XCTAssertEqual(held.normal, compact(normal: Map3DPoint(-0.6, 0, -0.8)).normal)
            }
        }
        for code in 0..<UInt32(256) {
            XCTAssertEqual(Map3DCompactVertex.code(layer: Map3DCompactVertex.layer(code: code)), code)
            XCTAssertEqual(Int(Map3DCompactVertex.layer(code: code)), Self.shaders(code << 22).layer)
        }
        for layer in [-65, 32, 63, 64, 70, 18 * 64, 24 * 64, 19 * 64 + 32, Int16.min, Int16.max] as [Int16] {
            XCTAssertNil(Map3DCompactVertex.code(layer: layer), "\(layer)")
        }
    }

    /// Every registered landmark, near and far, stood on a map; and how
    /// much of each map's has no place on a texture.
    func testEveryLandmarkIsWhatItWas() {
        var maps: [String: (meshes: Int, whole: Int, vertices: Int, textured: Int, wholeVertices: Int)] = [:]
        for landmark in Map3DLandmarkRegistry.landmarks {
            for full in [true, false] {
                let mesh = landmark.model(full: full).placed(origin: Map3DPoint(1_234.5, 0, -678.25), ground: 12.5, rotation: 0)
                let compact = check(mesh, "\(landmark.id), full \(full)").compact
                var map = maps[landmark.map] ?? (0, 0, 0, 0, 0)
                map.meshes += 1
                map.vertices += compact.vertices.count
                map.textured += compact.places.count
                if compact.places.isEmpty { (map.whole, map.wholeVertices) = (map.whole + 1, map.wholeVertices + compact.vertices.count) }
                maps[landmark.map] = map
            }
        }
        for (name, map) in maps.sorted(by: { $0.key < $1.key }) {
            print("COMPACT-MESH-2302 \(name): \(map.vertices) vertices, \(map.textured) with a place; "
                  + "\(map.whole) of \(map.meshes) meshes have none (\(map.wholeVertices) vertices)")
            XCTAssertLessThan(Double(map.textured), 0.1 * Double(map.vertices), "\(name): the measure, few landmarks' vertices have a place")
        }
    }

    /// A vertex with any place keeps it, to the last bit and whatever its
    /// layer; one at (0, 0) needs none, whatever its layer: the shader is
    /// given the (0, 0) it was.
    func testAPlaceIsNeverLost() {
        func vertex(_ x: Float, u: Float, v: Float, layer: Float) -> Map3DVertex {
            Map3DVertex(Map3DPoint(x, 2, 3), normal: Map3DPoint(0.6, 0, -0.8), color: 0x80FF_1234, u: u, v: v, layer: layer)
        }
        let layers = [Map3DVertex.plain, Map3DVertex.glowing, Map3DVertex.trainGlass, Map3DVertex.roofTiles, -5, -9, -12, 3, 1_286, 1_436]
        for layer in layers {
            for (u, v) in [(0, 0), (1.5, 0), (0, 2.5), (-0.0, 0), (0, -0.0), (Float.leastNonzeroMagnitude, 0), (12.25, -7)] as [(Float, Float)] {
                // Those without a place come first, so the table's have to move.
                let mesh = Map3DMesh(vertices: [vertex(0, u: 0, v: 0, layer: layer), vertex(1, u: u, v: v, layer: layer), vertex(2, u: 0, v: 0, layer: -1),
                                                vertex(3, u: v, v: u, layer: layer)], indices: [0, 1, 2, 2, 1, 3])
                let compact = check(mesh, "layer \(layer) at \(u), \(v)").compact
                XCTAssertEqual(compact.places.count, u.bitPattern | v.bitPattern == 0 ? 0 : 2)
            }
        }
    }

    /// The order of the vertices with a place, and of those without, is the
    /// mesh's; nothing moves when they already come so.
    func testTheOrder() {
        func vertex(_ x: Float, textured: Bool) -> Map3DVertex {
            Map3DVertex(Map3DPoint(x, 0, 0), normal: Map3DPoint(0, 1, 0), color: 0, u: textured ? x : 0, v: 0, layer: -1)
        }
        let mixed = check(Map3DMesh(vertices: [vertex(1, textured: false), vertex(2, textured: true), vertex(3, textured: false), vertex(4, textured: true)],
                                    indices: [0, 1, 2, 1, 2, 3]), "mixed").compact
        XCTAssertEqual(mixed.vertices.map(\.x), [2, 4, 1, 3])
        XCTAssertEqual(mixed.places, [SIMD2(2, 0), SIMD2(4, 0)])
        XCTAssertEqual(mixed.indices, [2, 0, 3, 0, 3, 1])
        XCTAssertEqual(mixed.placesOffset, 4 * 20)
        let sorted = check(Map3DMesh(vertices: [vertex(1, textured: true), vertex(2, textured: false), vertex(3, textured: false)], indices: [2, 1, 0]), "sorted").compact
        XCTAssertEqual(sorted.indices, [2, 1, 0])
        let plain = check(Map3DMesh(vertices: (0..<3).map { vertex(Float($0), textured: false) }, indices: [0, 1, 2]), "plain").compact
        XCTAssertEqual(plain.placesOffset, 0, "no table: the slot holds the vertices, and none reads it")
        XCTAssertEqual(plain.gpuBytes, 3 * 20 + 3 * 2)
        // Three vertices: the table on 4 bytes, not 8, and read from there.
        XCTAssertEqual(sorted.placesOffset, 60)
        check(Map3DMesh(vertices: (1..<4).map { vertex(Float($0), textured: true) }, indices: [0, 1, 2]), "all with a place")
        XCTAssertEqual(Map3DCompactMesh(Map3DMesh()).gpuBytes, 0)
        // As the trains' boxes go out every frame: doubles and all.
        let doubled = Map3DMesh(vertices: [vertex(1, textured: false), vertex(1, textured: false), vertex(2, textured: true)], indices: [0, 1, 2])
        XCTAssertEqual(check(doubled, "not welded", welding: false).compact.vertices.count, 3)
        XCTAssertEqual(check(doubled, "welded").compact.vertices.count, 2)
    }

    /// The shader gives a chunk's vertex the place the table has for its
    /// number, else (0, 0), and the rest as it did from 32 bytes. That the
    /// GPU takes a word apart as Swift does is `verify-compact.swift.txt`'s.
    func testTheShaderReadsThem() throws {
        let metal = try source("Map3DShaders.metal")
        XCTAssertTrue(metal.contains("""
        struct Map3DCompactVertexIn {
            float3 position [[attribute(0)]];
            float4 color [[attribute(1)]];
            uint packed [[attribute(2)]];
        };
        """))
        XCTAssertTrue(metal.contains("""

        static inline int2 map3dUnpackCompactOct(uint packed) {
            int bits = as_type<int>(packed);
            return int2(extract_bits(bits, 0u, 11u), extract_bits(bits, 11u, 11u));
        }

        static inline float3 map3dUnpackCompactNormal(uint packed) {
            return map3dDecodeOctNormal(float2(map3dUnpackCompactOct(packed)) / 1023.0);
        }

        // A code from 192 on is a layer below 0, less 256; one under it the surface
        // in its low 5 bits and, over them, which material it has (0: none).
        static inline float map3dUnpackCompactLayer(uint packed) {
            uint code = extract_bits(packed, 22u, 8u);
            if (code >= 192u) { return float(int(code) - 256); }
            uint material = code >> 5u;
            return float((code & 31u) + (material > 0u ? (firstMaterial + material) * 64u : 0u));
        }

        static inline bool map3dUnpackCompactTextured(uint packed) {
            return extract_bits(packed, 30u, 1u) != 0u;
        }
        """))
        XCTAssertTrue(metal.contains("constant uint firstMaterial = \(Map3DSurface.formConcrete.rawValue);"))
        XCTAssertTrue(metal.contains("map3dIsTransparentGlass(map3dUnpackCompactLayer(in.packed)) && !map3dLooksDown(sun)"))
        XCTAssertTrue(metal.contains("""
        vertex Map3DVertexOut map3dCompactVertex(Map3DCompactVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                                 const device packed_float2 *places [[buffer(4)]], uint number [[vertex_id]]) {
            float3 normal = map3dUnpackCompactNormal(in.packed);
            float layer = map3dUnpackCompactLayer(in.packed);
            Map3DVertexOut out;
            out.position = map3dClip(uniforms, in.position);
            out.position = map3dApplyRoadDepthBias(out.position, layer);
            out.color = half3(in.color.rgb);
            out.normal = normal;
            out.world = in.position;
            out.wrapped = map3dWrapped(uniforms, in.position);
            out.surfaceAt = map3dUnpackCompactTextured(in.packed) ? float2(places[number]) : float2(0.0);
            out.layer = layer;
            out.plane = dot(in.position, normal);
            out.lit = 0.0;
            // Decision 2357: a landmark of the skyline (Map3DSkylineBeacons.mark, an
            // alpha of 254 of 255; every other vertex of a chunk is opaque).
            if (in.color.a > 0.9941 && in.color.a < 0.9980) { out.lit = skylineLit; }
            // Decision 2365: a mountain (Map3DHorizonRings.marker, 253 of 255).
            if (in.color.a > 0.9902 && in.color.a < 0.9941) { out.lit = mountainLit; }
            return out;
        }
        """))
    }

    /// The renderer: a stage that reads 20-byte vertices is never given the
    /// 32-byte layout nor the other way round, and the models drawn as
    /// instances, whose stage is the trains', keep 32.
    func testEachStageHasItsOwnLayout() throws {
        let view = try source("Map3DMetalView.swift")
        for line in [
            "compactVertexDescriptor.attributes[0].format = .float3\n", "compactVertexDescriptor.attributes[0].offset = 0\n",
            "compactVertexDescriptor.attributes[1].format = .uchar4Normalized\n", "compactVertexDescriptor.attributes[1].offset = 12\n",
            "compactVertexDescriptor.attributes[2].format = .uint\n", "compactVertexDescriptor.attributes[2].offset = 16\n",
            "compactVertexDescriptor.layouts[0].stride = MemoryLayout<Map3DCompactVertex>.stride",
            "sun.vertexFunction = compactSunVertex\n            sun.vertexDescriptor = compactVertexDescriptor\n",
            "sun.vertexFunction = sunInstanced\n                sun.vertexDescriptor = packedVertexDescriptor\n",
            "vertex: compactShadowVertex,\n                  vertexLayout: compactVertexDescriptor,",
            "makeInstancedMesh(Map3DLandmarkPrototypes.all[index].near, device: device)",
            "makeInstancedMesh(Map3DLandmarkPrototypes.all[index].far, device: device)",
            "makeInstancedMesh(Map3DCityKitPrototypes.all[index].mesh, device: device)",
            "encoder.setVertexBuffer(vertices, offset: 0, index: 0)\n        encoder.setVertexBuffer(vertices, offset: placesOffset, index: 4)\n",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
        XCTAssertFalse(view.contains("compactVertexDescriptor.attributes[3]"))
        // Pipelines kept from the 24-byte layout are not taken up again.
        XCTAssertTrue(view.contains("-p20-") && !view.contains("-p24-"))
        var chunks = 0, instanced = 0
        for call in view.components(separatedBy: "makeSpecializedPipeline(").dropFirst() {
            guard let layout = call.range(of: "vertexLayout: ").map({ call[$0.upperBound...].prefix { $0.isLetter } }) else { continue }
            if call.drop(while: \.isWhitespace).hasPrefix("vertex: compactVertexFunction,") {
                XCTAssertEqual(layout, "compactVertexDescriptor")
                chunks += 1
            } else if call.drop(while: \.isWhitespace).hasPrefix("vertex: instancedFunction,") {
                XCTAssertEqual(layout, "packedVertexDescriptor")
                instanced += 1
            }
        }
        XCTAssertEqual(chunks, 6, "the four of the matrix, seen through, being revealed")
        XCTAssertEqual(instanced, 8, "the four of the matrix, glass, the landmarks' three")
        // In the frame's main pass, every chunk mesh and the trains' boxes
        // go through `bindVertices`, which sets both slots.
        let main = try XCTUnwrap(view.range(of: "func drawIndexedRange(")).lowerBound
        for mesh in ["chunk", "far", "standIn", "close", "facade", "boxes.mesh"] {
            XCTAssertFalse(view[main...].contains("setVertexBuffer(\(mesh).vertices"), mesh)
        }
        XCTAssertEqual(view.components(separatedBy: "Self.bindVertices(").count - 1, 8,
                       "the ranges', the stand-ins', the closest, the fronts, the boxes, the skyline's (decision 2357), the mountains' (decision 2365), and the warm-up's (decision 2311)")
    }

    private func source(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
    }
}
