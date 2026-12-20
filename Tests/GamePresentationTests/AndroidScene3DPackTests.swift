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
