import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 1184 (Android Spike 3): verifies that the Android app's bundled
/// Taipei 3D landmarks & studio train pack (`Android/app/src/main/assets/scene3d/taipei_pack.m3da`)
/// matches `AndroidScene3DPack.encodeTaipeiPack(for:)` for the demo save.
/// Regenerate with `ANDROID_SCENE3D_WRITE=1 swift test --filter AndroidScene3DPackTests`.
final class AndroidScene3DPackTests: XCTestCase {
    func testTaipeiPackMatchesMap3DLandmarksAndStudioTrains() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let saveURL = root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json")
        let world = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: saveURL)).world
        let expected = AndroidScene3DPack.encodeTaipeiPack(for: world)
        XCTAssertGreaterThan(expected.count, 50_000)

        let packURL = root.appendingPathComponent("Android/app/src/main/assets/scene3d/taipei_pack.m3da")
        if ProcessInfo.processInfo.environment["ANDROID_SCENE3D_WRITE"] != nil {
            try FileManager.default.createDirectory(at: packURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try expected.write(to: packURL)
        }

        let actual = try Data(contentsOf: packURL)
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
}
