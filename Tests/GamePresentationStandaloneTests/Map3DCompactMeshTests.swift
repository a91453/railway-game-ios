import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2302: a scene mesh's vertices at 24 bytes, the places on a
/// texture of the few that have one in a table after them
/// (``Map3DCompactMesh``): to the last bit what the 32-byte vertices gave
/// the shader, for every corner of every triangle, in the same order.
final class Map3DCompactMeshTests: XCTestCase {
    /// The 32-byte vertex that vertex `number` of a buffer holds, read from
    /// its bytes as `map3dCompactVertex` reads them.
    private func vertex(_ number: Int, in buffer: UnsafeRawBufferPointer, placesOffset: Int) -> Map3DPackedVertex {
        let held = buffer.loadUnaligned(fromByteOffset: number * 24, as: Map3DCompactVertex.self)
        let place = held.textured != 0 ? buffer.loadUnaligned(fromByteOffset: placesOffset + number * 8, as: SIMD2<Float>.self) : SIMD2(0, 0)
        var vertex = Map3DPackedVertex(Map3DVertex(Map3DPoint(held.x, held.y, held.z), normal: Map3DPoint(0, 1, 0), color: held.color,
                                                   u: place.x, v: place.y, layer: Float(held.layer)))
        (vertex.octX, vertex.octY) = (held.octX, held.octY)
        return vertex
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
        XCTAssertEqual(compact.vertexBytes, packed.vertices.count * 24 + textured * 8, name, file: file, line: line)
        XCTAssertEqual(compact.gpuBytes, packed.gpuBytes - 8 * (packed.vertices.count - textured), name, file: file, line: line)
        XCTAssertEqual(compact.budgetBytes, packed.budgetBytes - 8 * (packed.vertices.count - textured), name, file: file, line: line)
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
            !read[Int(compact.indices[$0])].hasSameBits(as: packed.vertices[Int(packed.indices[$0])])
        }, "\(name): a corner that is not the one it was", file: file, line: line)
        return (packed, compact)
    }

    /// As the vertex descriptor and `Map3DCompactVertexIn` lay it out.
    func testTheLayoutIsTheShaders() {
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.stride, 24)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.size, 24)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.alignment, 4)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.x), 0)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.octX), 12)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.octY), 14)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.color), 16)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.layer), 20)
        XCTAssertEqual(MemoryLayout<Map3DCompactVertex>.offset(of: \.textured), 22)
        XCTAssertEqual(MemoryLayout<SIMD2<Float>>.stride, 8)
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
        let layers = [Map3DVertex.plain, Map3DVertex.glowing, Map3DVertex.trainGlass, Map3DVertex.roofTiles, -5, -9, -12, 3, 70]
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
        XCTAssertEqual(mixed.placesOffset, 4 * 24)
        let sorted = check(Map3DMesh(vertices: [vertex(1, textured: true), vertex(2, textured: false), vertex(3, textured: false)], indices: [2, 1, 0]), "sorted").compact
        XCTAssertEqual(sorted.indices, [2, 1, 0])
        let plain = check(Map3DMesh(vertices: (0..<3).map { vertex(Float($0), textured: false) }, indices: [0, 1, 2]), "plain").compact
        XCTAssertEqual(plain.placesOffset, 0, "no table: the slot holds the vertices, and none reads it")
        XCTAssertEqual(plain.gpuBytes, 3 * 24 + 3 * 2)
        check(Map3DMesh(vertices: (1..<4).map { vertex(Float($0), textured: true) }, indices: [0, 1, 2]), "all with a place")
        XCTAssertEqual(Map3DCompactMesh(Map3DMesh()).gpuBytes, 0)
        // As the trains' boxes go out every frame: doubles and all.
        let doubled = Map3DMesh(vertices: [vertex(1, textured: false), vertex(1, textured: false), vertex(2, textured: true)], indices: [0, 1, 2])
        XCTAssertEqual(check(doubled, "not welded", welding: false).compact.vertices.count, 3)
        XCTAssertEqual(check(doubled, "welded").compact.vertices.count, 2)
    }

    /// The shader gives a chunk's vertex the place the table has for its
    /// number, else (0, 0), and the rest as it did from 32 bytes.
    func testTheShaderReadsThem() throws {
        let metal = try source("Map3DShaders.metal")
        XCTAssertTrue(metal.contains("""
        struct Map3DCompactVertexIn {
            float3 position [[attribute(0)]];
            float2 octNormal [[attribute(1)]];
            float4 color [[attribute(2)]];
            short2 layer [[attribute(3)]];
        };
        """))
        XCTAssertTrue(metal.contains("""
        vertex Map3DVertexOut map3dCompactVertex(Map3DCompactVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                                 const device float2 *places [[buffer(4)]], uint number [[vertex_id]]) {
            float3 normal = map3dDecodeOctNormal(in.octNormal);
            Map3DVertexOut out;
            out.position = map3dClip(uniforms, in.position);
            out.position = map3dApplyRoadDepthBias(out.position, float(in.layer.x));
            out.color = half3(in.color.rgb);
            out.normal = normal;
            out.world = in.position;
            out.wrapped = map3dWrapped(uniforms, in.position);
            out.surfaceAt = in.layer.y != 0 ? places[number] : float2(0.0);
            out.layer = float(in.layer.x);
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

    /// The renderer: a stage that reads 24-byte vertices is never given the
    /// 32-byte layout nor the other way round, and the models drawn as
    /// instances, whose stage is the trains', keep 32.
    func testEachStageHasItsOwnLayout() throws {
        let view = try source("Map3DMetalView.swift")
        for line in [
            "compactVertexDescriptor.attributes[1].format = .short2Normalized", "compactVertexDescriptor.attributes[1].offset = 12",
            "compactVertexDescriptor.attributes[2].format = .uchar4Normalized", "compactVertexDescriptor.attributes[2].offset = 16",
            "compactVertexDescriptor.attributes[3].format = .short2\n", "compactVertexDescriptor.attributes[3].offset = 20",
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
