import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1184 (Android Spike 3): verifies that the Android app's bundled
/// Taipei 3D landmarks & studio train pack (`Android/app/src/main/assets/scene3d/taipei_pack.m3da`)
/// matches `AndroidScene3DPack.encodeTaipeiPack(for:)` for the demo save.
/// Regenerate with `ANDROID_SCENE3D_WRITE=1 swift test --filter AndroidScene3DPackTests`.
final class AndroidScene3DPackTests: XCTestCase {
    /// The pack the encoder makes for the demo save, and the bundled one
    /// (first rewritten from it when `ANDROID_SCENE3D_WRITE` is set).
    private static func packs() throws -> (expected: Data, actual: Data) {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let saveURL = root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json")
        let world = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: saveURL)).world
        let expected = AndroidScene3DPack.encodeTaipeiPack(for: world)

        let packURL = root.appendingPathComponent("Android/app/src/main/assets/scene3d/taipei_pack.m3da")
        if ProcessInfo.processInfo.environment["ANDROID_SCENE3D_WRITE"] != nil {
            try FileManager.default.createDirectory(at: packURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try expected.write(to: packURL)
        }
        return (expected, try Data(contentsOf: packURL))
    }

    func testTaipeiPackMatchesMap3DLandmarksAndStudioTrains() throws {
        let (expected, actual) = try Self.packs()
        XCTAssertGreaterThan(expected.count, 50_000)

        let summaries = try XCTUnwrap(AndroidScene3DPack.inspect(actual), "taipei_pack.m3da failed binary validation")
        let expectedSummaries = try XCTUnwrap(AndroidScene3DPack.inspect(expected))
        XCTAssertEqual(summaries.map(\.name), expectedSummaries.map(\.name))
        XCTAssertEqual(
            summaries.map(\.name),
            ["taipei_landmarks", "tymetro_2000_cab", "tymetro_2000_mid", "tymetro_1000_cab", "tymetro_1000_mid", "emu3000_cab", "emu3000_mid"]
        )
        for (a, b) in zip(summaries, expectedSummaries) {
            XCTAssertEqual(a.vertexCount, b.vertexCount, "\(a.name) vertex count mismatch; run ANDROID_SCENE3D_WRITE=1")
            XCTAssertEqual(a.indexCount, b.indexCount, "\(a.name) index count mismatch; run ANDROID_SCENE3D_WRITE=1")
            XCTAssertGreaterThan(a.vertexCount, 100)
            XCTAssertEqual(a.indexCount % 3, 0)
            XCTAssertEqual(a.minX, b.minX, accuracy: 0.05)
            XCTAssertEqual(a.maxY, b.maxY, accuracy: 0.05)
        }
        // Taipei 101 rises > 450 m above Taipei basin ground.
        let landmarks = try XCTUnwrap(summaries.first { $0.name == "taipei_landmarks" })
        XCTAssertGreaterThan(landmarks.maxY, 450, "Taipei 101 should rise above 450 m")
    }

    /// Decision 1702: every `Map3DVertex` layer the pack carries has a
    /// `SURF_*` code of its own in `map3d_vertex.mat`; lit passenger glass is
    /// no longer folded into the dark cab glass.
    func testSurfaceCodesSeparateLitGlassRoadPaintAndIce() {
        func code(_ layer: Float) -> UInt8 { AndroidScene3DPack.surfaceCode(for: layer, defaultSurface: 0) }
        XCTAssertEqual(code(Map3DVertex.trainGlass), 12)
        XCTAssertEqual(code(Map3DVertex.transparentGlass), 12)
        XCTAssertEqual(code(Map3DVertex.trainGlassLit), 15)
        XCTAssertEqual(code(Map3DVertex.transparentGlassLit), 15)
        XCTAssertEqual(code(Map3DVertex.roadMarking), 16)
        XCTAssertEqual(code(Map3DVertex.ice), 17)
        // Unchanged codes.
        XCTAssertEqual(code(Map3DVertex.water), 1)
        XCTAssertEqual(code(Map3DVertex.nightLit), 3)
        XCTAssertEqual(code(Map3DVertex.trainSteel), 13)
        XCTAssertEqual(code(Map3DVertex.road), 2)
        XCTAssertEqual(AndroidScene3DPack.surfaceCode(for: -1, defaultSurface: 13), 13)
    }

    /// Decision 1702: the bundled pack's vertices carry the separate glass
    /// codes (meta byte 0), exactly as the encoder writes them today.
    func testBundledPackKeepsLitAndDarkTrainGlassApart() throws {
        let packs = try Self.packs()
        let expected = try XCTUnwrap(Self.surfaceCounts(packs.expected))
        let actual = try XCTUnwrap(Self.surfaceCounts(packs.actual))
        XCTAssertEqual(actual, expected, "taipei_pack.m3da surfaces are stale; run ANDROID_SCENE3D_WRITE=1")
        XCTAssertGreaterThan(actual[12, default: 0], 0, "no dark train glass (12)")
        XCTAssertGreaterThan(actual[15, default: 0], 0, "no lit passenger glass (15)")
        XCTAssertTrue(actual.keys.allSatisfy { $0 <= 17 }, "unknown surface code in \(actual.keys.sorted())")
    }

    // MARK: Decision 2481

    /// Two vertices are one only when all 36 bytes are the same: a different
    /// place, normal, paint, texture place, surface or seed keeps them apart,
    /// and so does -0 beside 0.
    func testOnlyVerticesTheSameToTheBitAreMerged() {
        func vertex(_ change: (inout Map3DVertex) -> Void = { _ in }) -> Map3DVertex {
            var vertex = Map3DVertex(Map3DPoint(1, 0, 3), normal: Map3DPoint(0, 1, 0), color: 0xFF10_2030, u: 0.5, v: 0.25)
            change(&vertex)
            return vertex
        }
        func count(_ other: Map3DVertex, seeds: [UInt8] = []) -> Int {
            let mesh = AndroidScene3DPack.PackedMesh(.init(name: "m", vertices: [vertex(), other], indices: [0, 1, 0], seeds: seeds))
            XCTAssertEqual(mesh.indices, mesh.vertices.count == 1 ? [0, 0, 0] : [0, 1, 0])
            return mesh.vertices.count
        }
        XCTAssertEqual(count(vertex()), 1)
        XCTAssertEqual(count(vertex(), seeds: [17, 17]), 1)
        XCTAssertEqual(count(vertex(), seeds: [17, 34]), 2, "another landmark's")
        let changes: [(String, (inout Map3DVertex) -> Void)] = [
            ("x", { $0.x = $0.x.nextUp }), ("y", { $0.y = -0.0 }), ("z", { $0.z = $0.z.nextUp }),
            ("normal", { ($0.nx, $0.ny) = (0.6, 0.8) }), ("colour", { $0.color ^= 1 }), ("alpha", { $0.color ^= 1 << 24 }),
            ("u", { $0.u = $0.u.nextUp }), ("v", { $0.v = $0.v.nextUp }), ("surface", { $0.layer = Map3DVertex.glowing }),
        ]
        for (name, change) in changes { XCTAssertEqual(count(vertex(change)), 2, name) }
    }

    /// The pack's file is its vertices' and indices' bytes, and no longer
    /// than they are.
    func testTheEncodedBytesAreTheMeshs() throws {
        XCTAssertEqual(MemoryLayout<AndroidScene3DPack.PackedVertex>.stride, AndroidScene3DPack.vertexStrideBytes)
        let vertex = Map3DVertex(Map3DPoint(1, -2, 3), normal: Map3DPoint(0, 0, 1), color: 0x8010_2030, u: 0.5, v: 0.25, layer: Map3DVertex.road)
        let data = AndroidScene3DPack.encode([.init(name: "abcde", vertices: [vertex, vertex, vertex], indices: [0, 1, 2], seeds: [9, 9, 9])])
        func words(_ values: [UInt32]) -> [UInt8] { values.flatMap { value in (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } } }
        let place: [Float] = [1, -2, 3]
        XCTAssertEqual([UInt8](data), AndroidScene3DPack.magic + words([2, 1, 0]) + words([5]) + Array("abcde".utf8) + [0, 0, 0]
            + words((place + place).map(\.bitPattern)) + words([1, 3])
            // The normal (0, 0, 1) is the quaternion (0, 0, 0, 1).
            + words(place.map(\.bitPattern) + [0, 32_767 << 16, 0x8010_2030, Float(0.5).bitPattern, Float(0.25).bitPattern, 2 | 9 << 8])
            + words([0, 0, 0]))
        XCTAssertEqual(AndroidScene3DPack.encode([.init(name: "none", vertices: [], indices: [])]).count, 16 + 8 + 32)
    }

    /// Every triangle of the bundled pack is what it was before the merge,
    /// corner by corner, and its landmarks keep their seeds apart.
    func testTheBundledPacksTrianglesAreUnchangedByTheMerge() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let saveURL = root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json")
        let world = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: saveURL)).world
        let entries = try XCTUnwrap(AndroidScene3DPack.taipeiEntries(for: world))
        for entry in entries { XCTAssertNil(Self.difference(entry), entry.name) }
        let landmarks = try XCTUnwrap(entries.first)
        XCTAssertEqual(Set(AndroidScene3DPack.PackedMesh(landmarks).vertices.map { $0.meta >> 8 }).count,
                       AndroidScene3DPack.bundledTaipeiLandmarks.count)
    }

    /// What is wrong with `entry`'s merged mesh beside the mesh as it was;
    /// `nil` for nothing.
    static func difference(_ entry: AndroidScene3DPack.Entry) -> String? {
        let whole = AndroidScene3DPack.PackedMesh(entry, welding: false), merged = AndroidScene3DPack.PackedMesh(entry)
        guard whole.vertices.count == entry.vertices.count, whole.indices == entry.indices else { return "the whole mesh is not the entry's" }
        guard merged.indices.count == entry.indices.count else { return "\(merged.indices.count) indices, not \(entry.indices.count)" }
        guard merged.vertices.count < whole.vertices.count else { return "nothing merged" }
        guard merged.low == whole.low, merged.high == whole.high else { return "another box" }
        for (corner, index) in entry.indices.enumerated() where merged.vertices[Int(merged.indices[corner])] != whole.vertices[Int(index)] {
            return "corner \(corner) differs"
        }
        // Each first named after all before it: none left over, none twice.
        var next: UInt32 = 0
        for index in merged.indices where index >= next {
            guard index == next else { return "vertex \(next) is out of order" }
            next += 1
        }
        guard Int(next) == merged.vertices.count else { return "\(merged.vertices.count - Int(next)) vertices no triangle names" }
        return nil
    }

    /// A car whose recipe names no glass (the EMU500, the Taipei Metro C341
    /// and Kaohsiung's) has it marked, its saloon's lit at night and its cab's dark, as on iOS.
    func testADrawnCarsGlassIsMarkedAndItsSaloonLit() throws {
        for key in ["emu500Far", "metroC341Far", "kaohsiungFar"] {
            let model = try XCTUnwrap(Map3DTrainSet.byKey[key]?.models().first)
            XCTAssertFalse(Map3DTrainMaterial.marksOwnGlass(model), "\(key) names its glass itself: take another")
            let marked = Map3DTrainMaterial.marked(model).vertices.filter { $0.layer == Map3DVertex.trainGlass }.count
            let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: model)).vertices.count
            let surfaces = AndroidScene3DPack.PackedMesh(AndroidScene3DPack.trainEntry(named: model.name, model: model), welding: false)
                .vertices.reduce(into: [UInt32: Int]()) { $0[$1.meta & 0xFF, default: 0] += 1 }
            XCTAssertEqual(surfaces[15], panes, key)
            XCTAssertEqual(surfaces[12], marked - panes, key)
            XCTAssertGreaterThan(marked, panes, "\(key)'s cab is dark")
        }
    }

    /// Each car has iOS's shade (``Map3DTrainOcclusion/baked(_:)``) to the
    /// bit, but for its lamps and its glass's colour, by which
    /// `TrainBoardAnchors.kt` knows them; its shape and normals are the model's.
    func testACarHasIosShadeAndKeepsItsLampsAndGlass() throws {
        let sets = ["emu500Far", "emu900Far", "hanshin1000Far", "kyushu787Far"]
        for model in try sets.flatMap({ try XCTUnwrap(Map3DTrainSet.byKey[$0], $0).models() }) + [Map3DEMU3000.model(.ed, far: true)] {
            let marked = Map3DTrainMaterial.marked(model), ios = Map3DTrainOcclusion.baked(marked)
            let drawn = AndroidScene3DPack.shaded(marked)
            let glass = Set(marked.vertices.filter { $0.layer == Map3DVertex.trainGlass || $0.layer == Map3DVertex.trainGlassLit }.map(\.color))
            let ownLamps = Map3DTrainLights.marksOwnLamps(model.name)
            var shaded = 0, kept = 0
            for (index, before) in marked.vertices.enumerated() {
                let after = drawn.vertices[index]
                var same = after
                same.color = before.color
                XCTAssertEqual(same, before, "\(model.name) \(index)")
                let isKept = Map3DTrainLights.isLamp(before, ownLamps: ownLamps) || glass.contains(before.color)
                if isKept {
                    XCTAssertEqual(after.color, before.color, "\(model.name) \(index)")
                    kept += 1
                } else {
                    XCTAssertTrue(after.color == ios.vertices[index].color || after.color == before.color, "\(model.name) \(index)")
                    // No paint shaded into a lamp's or the glass's colour.
                    XCTAssertFalse(glass.contains(after.color), "\(model.name) \(index)")
                    XCTAssertFalse(Map3DTrainLights.isLamp(after, ownLamps: ownLamps), "\(model.name) \(index)")
                    if after.color != before.color { shaded += 1 }
                }
            }
            XCTAssertGreaterThan(shaded, marked.vertices.count / 10, model.name)
            XCTAssertGreaterThan(kept, 0, model.name)
        }
    }

    /// How many vertices of each surface code (meta byte 0) an `M3DA` pack holds.
    private static func surfaceCounts(_ data: Data) -> [UInt8: Int]? {
        let bytes = [UInt8](data)
        func u32(_ at: Int) -> Int {
            Int(bytes[at]) | (Int(bytes[at + 1]) << 8) | (Int(bytes[at + 2]) << 16) | (Int(bytes[at + 3]) << 24)
        }
        guard bytes.count >= 16, AndroidScene3DPack.inspect(data) != nil else { return nil }
        var counts: [UInt8: Int] = [:]
        var at = 16
        for _ in 0..<u32(8) {
            let nameLength = u32(at)
            at += 4 + nameLength + (4 - nameLength % 4) % 4 + 24
            let vertexCount = u32(at), indexCount = u32(at + 4)
            at += 8
            for v in 0..<vertexCount {
                counts[bytes[at + v * AndroidScene3DPack.vertexStrideBytes + 32], default: 0] += 1
            }
            at += vertexCount * AndroidScene3DPack.vertexStrideBytes + indexCount * 4
        }
        return counts
    }
}
