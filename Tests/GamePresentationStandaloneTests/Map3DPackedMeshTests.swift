import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2267: a mesh goes to the GPU with each vertex once
/// (``Map3DPackedMesh``): fewer vertices, and to the last bit the same
/// three corners for every triangle, in the same order.
final class Map3DPackedMeshTests: XCTestCase {
    /// The 32 bytes the GPU is given for `vertex`.
    private func bytes(_ vertex: Map3DPackedVertex) -> [UInt8] {
        withUnsafeBytes(of: vertex) { Array($0) }
    }

    /// Holds `mesh` welded against `mesh` sent one for one, both ways:
    /// every corner of every triangle the same bytes, and nothing sent that
    /// no corner had, or twice. Gives both.
    @discardableResult
    private func check(_ mesh: Map3DMesh, _ name: String, file: StaticString = #filePath, line: UInt = #line) -> (plain: Map3DPackedMesh, welded: Map3DPackedMesh) {
        let plain = Map3DPackedMesh(mesh, welding: false), welded = Map3DPackedMesh(mesh, welding: true)
        XCTAssertEqual(plain.indices, mesh.indices, name, file: file, line: line)
        XCTAssertEqual(plain.vertices.count, mesh.vertices.count, name, file: file, line: line)
        XCTAssertEqual(welded.indices.count, mesh.indices.count, "\(name): as many triangles", file: file, line: line)
        guard welded.indices.count == plain.indices.count else { return (plain, welded) }
        XCTAssertTrue(welded.indices.allSatisfy { $0 < welded.vertices.count }, name, file: file, line: line)
        let before = plain.vertices.map(bytes), after = welded.vertices.map(bytes)
        XCTAssertNil(plain.indices.indices.first { before[Int(plain.indices[$0])] != after[Int(welded.indices[$0])] },
                     "\(name): a corner that is not the one it was", file: file, line: line)
        XCTAssertEqual(Set(after).count, after.count, "\(name): a vertex sent twice", file: file, line: line)
        XCTAssertEqual(Set(after), Set(before), "\(name): the same vertices", file: file, line: line)
        return (plain, welded)
    }

    /// Every registered landmark, near and far, stood on a map: the
    /// same triangles from fewer vertices.
    func testEveryLandmarkKeepsItsTriangles() {
        var before = 0, after = 0
        for landmark in Map3DLandmarkRegistry.landmarks {
            for full in [true, false] {
                let mesh = landmark.model(full: full).placed(origin: Map3DPoint(1_234.5, 0, -678.25), ground: 12.5, rotation: 0)
                let (plain, welded) = check(mesh, "\(landmark.id), full \(full)")
                XCTAssertEqual(plain.vertices.count, mesh.indices.count, "\(landmark.id): the decoder's three vertices a face")
                XCTAssertLessThan(welded.vertices.count, plain.vertices.count, "\(landmark.id), full \(full)")
                before += plain.vertices.count
                after += welded.vertices.count
            }
        }
        print("PACKED-MESH-2267 landmarks: \(before) vertices, \(after) once each")
        XCTAssertLessThan(Double(after), 0.8 * Double(before), "a fifth of the vertices or more were doubles")
    }

    /// And the meshes drawn as instances: the landmarks' (decision 1989)
    /// and the city's kit layouts (decision 1437).
    func testTheSharedMeshesKeepTheirTriangles() {
        for prototype in Map3DLandmarkPrototypes.all {
            check(prototype.near, prototype.name)
            check(prototype.far, prototype.name + ", far")
        }
        for (index, prototype) in Map3DCityKitPrototypes.all.enumerated() {
            let welded = check(prototype.mesh, "kit layout \(index)").welded
            XCTAssertEqual(prototype.gpuBytes, welded.gpuBytes)
        }
    }

    /// Two triangles of a face share the corners they meet at; a corner a
    /// single bit of any field apart stays its own, a zero's sign too.
    func testOnlyTheSameBytesAreOne() {
        let up = Map3DPoint(0, 1, 0), grey = Map3DColor.rgb(0x808080)
        func vertex(_ x: Float, _ z: Float) -> Map3DVertex { Map3DVertex(Map3DPoint(x, 0, z), normal: up, color: grey, layer: Map3DVertex.plain) }
        let (a, b, c, d) = (vertex(1, 1), vertex(2, 1), vertex(2, 2), vertex(1, 2))
        let face = check(Map3DMesh(vertices: [a, b, c, a, c, d], indices: Array(0..<6)), "a face").welded
        XCTAssertEqual(face.vertices, Map3DPackedVertex.pack([a, b, c, d]), "in the order they first come")
        XCTAssertEqual(face.indices, [0, 1, 2, 0, 2, 3])

        let changes: [(inout Map3DVertex) -> Void] = [
            { $0.x = $0.x.nextUp }, { $0.y = -0.0 }, { $0.z = $0.z.nextDown }, { $0.nx = 0.01 }, { $0.nz = 0.01 }, { $0.color ^= 1 },
            { $0.u = .leastNonzeroMagnitude }, { $0.v = -0.0 }, { $0.layer = Map3DVertex.glowing },
        ]
        for (index, change) in changes.enumerated() {
            var other = a
            change(&other)
            let kept = check(Map3DMesh(vertices: [a, b, c, other, b, c], indices: Array(0..<6)), "change \(index)").welded
            XCTAssertEqual(kept.vertices.count, 4, "change \(index)")
            XCTAssertEqual(kept.indices, [0, 1, 2, 3, 1, 2], "change \(index)")
        }
    }

    /// Nothing, a mesh with no doubles, and one whose faces share their
    /// vertices already come out as they are.
    func testMeshesWithNothingToShare() {
        XCTAssertEqual(Map3DPackedMesh(Map3DMesh()).gpuBytes, 0)
        var quad = Map3DMesh()
        quad.addQuad(Map3DPoint(0, 0, 0), Map3DPoint(0, 0, 1), Map3DPoint(1, 0, 1), Map3DPoint(1, 0, 0), color: Map3DColor.rgb(0x445566))
        let (plain, welded) = check(quad, "a quad")
        XCTAssertEqual(plain, welded)
        XCTAssertEqual(welded.gpuBytes, 4 * 32 + 6 * 2)
        XCTAssertEqual(welded.budgetBytes, 4 * 32 + 6 * 4)
    }

    /// A mesh over 65,535 vertices whose doubles bring it under takes
    /// 16-bit indices.
    func testFewerVerticesTakeShorterIndices() {
        let one = (0..<3).map { Map3DVertex(Map3DPoint(Float($0), 0, Float($0 % 2)), normal: Map3DPoint(0, 1, 0), color: 0) }
        let vertices = (0..<30_000).flatMap { _ in one }
        let (plain, welded) = check(Map3DMesh(vertices: vertices, indices: Array(0..<90_000)), "one triangle 30,000 times")
        XCTAssertFalse(plain.usesUInt16Indices)
        XCTAssertTrue(welded.usesUInt16Indices)
        XCTAssertEqual(welded.vertices.count, 3)
        XCTAssertEqual(welded.gpuBytes, 3 * 32 + 90_000 * 2)
    }

    /// What the renderer makes a scene mesh's buffers of is this at 20
    /// bytes a vertex (decision 2530, ``Map3DCompactMesh``), and this as it
    /// is for a mesh drawn as instances, so what the budget counts is what
    /// the GPU holds.
    func testTheRendererSendsIt() throws {
        XCTAssertTrue(Map3DPackedMesh.weldsVertices)
        let view = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift")
        let text = try String(contentsOf: view, encoding: .utf8)
        func body(_ head: String) throws -> Substring {
            let start = try XCTUnwrap(text.range(of: head)).lowerBound
            return text[start..<(try XCTUnwrap(text.range(of: "\n    }\n", range: start..<text.endIndex)).lowerBound)]
        }
        let chunks = try body("static func makeIndexedMesh(_ mesh: Map3DMesh,"), instanced = try body("static func makeInstancedMesh(")
        XCTAssertTrue(chunks.contains("let compact = Map3DCompactMesh(mesh)\n"))
        XCTAssertTrue(chunks.contains("device.makeBuffer(length: compact.vertexBytes, options: .storageModeShared)"))
        XCTAssertTrue(chunks.contains("compact.writeVertices(to: vertices.contents())"))
        XCTAssertTrue(chunks.contains("placesOffset: compact.placesOffset, indices: compact.indices,"))
        XCTAssertTrue(instanced.contains("let packed = Map3DPackedMesh(mesh)\n"))
        XCTAssertTrue(instanced.contains("makeBuffer(packed.vertices, device: device)"))
        XCTAssertTrue(instanced.contains("placesOffset: 0, indices: packed.indices,"))
        for body in [chunks, instanced] {
            XCTAssertFalse(body.contains("mesh.vertices"))
            XCTAssertFalse(body.contains("mesh.indices"))
        }
        XCTAssertTrue(try body("private static func makeIndexedMesh(").contains("packUInt16Indices(indices)"))
    }
}
