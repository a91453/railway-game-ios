import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1605: verifies isometric ink camera framing, terrain clearance,
/// Metal shader hooks, uniform packing, and Photo Mode frame borrow/restore.
final class PhotoModeIsometricInkTests: XCTestCase {
    private static let viewsRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func readView(_ name: String) throws -> String {
        try String(contentsOf: Self.viewsRoot.appendingPathComponent(name), encoding: .utf8)
    }

    func testIsometricAnglesAndNearestStepSnapCleanly() {
        let cfg = Map3DIsometricInkConfig.standard
        XCTAssertEqual(cfg.isometricTiltRadians * 180 / .pi, 90 - 35.264, accuracy: 0.01)
        XCTAssertEqual(cfg.verticalFieldOfViewRadians, cfg.verticalFieldOfViewDegrees * .pi / 180, accuracy: 1e-6)
        XCTAssertEqual(cfg.turnStepCount, 8)
        XCTAssertEqual(cfg.nearestTurnStep(for: 0), 0)
        XCTAssertEqual(cfg.nearestTurnStep(for: 46 * .pi / 180), 1)
        XCTAssertEqual(cfg.nearestTurnStep(for: -44 * .pi / 180), 7)
        XCTAssertEqual(cfg.nearestTurnStep(for: Float.nan), 0)
    }

    func testIsometricCameraPreservesFramingAndClearsHillside() {
        let cfg = Map3DIsometricInkConfig.standard
        let entry = Map3DCamera(target: Map3DPoint(0, 10, 0), distance: 320, heading: 0.1, viewport: (844, 390))
        let flat = cfg.isometricCamera(framing: entry, turnStep: 3) { _, _ in 0 }
        XCTAssertEqual(flat.heading, 135 * .pi / 180, accuracy: 1e-5)
        XCTAssertEqual(flat.lens ?? 0, cfg.verticalFieldOfViewRadians, accuracy: 1e-5)
        XCTAssertEqual(flat.pitch ?? 0, cfg.isometricTiltRadians, accuracy: 1e-5)
        // Target size preservation: distance * tan(fov/2) matches entry.
        let beforeSpan = entry.distance * tanf(entry.fieldOfViewTall / 2)
        let afterSpan = flat.distance * tanf(flat.fieldOfViewTall / 2)
        XCTAssertEqual(afterSpan, beforeSpan, accuracy: 1.0)

        // Elevated terrain underneath eye raises tilt toward vertical to keep clearance.
        let mountain = cfg.isometricCamera(framing: entry, turnStep: 0) { _, _ in 900 }
        XCTAssertLessThan(mountain.pitch ?? .pi, cfg.isometricTiltRadians)
    }

    func testShaderMetalAndMetalViewWireInkUniforms() throws {
        let shader = try readView("Map3DShaders.metal")
        XCTAssertTrue(shader.contains("float4 inkOutline;"))
        XCTAssertTrue(shader.contains("float4 inkColour;"))
        XCTAssertTrue(shader.contains("map3dApplyIsometricInk("))
        let uniformsStart = try XCTUnwrap(shader.range(of: "struct Map3DUniforms {"))
        let uniformsEnd = try XCTUnwrap(shader.range(of: "};", range: uniformsStart.upperBound..<shader.endIndex))
        let uniformsBody = String(shader[uniformsStart.lowerBound..<uniformsEnd.upperBound])
        let inkIdx = try XCTUnwrap(uniformsBody.range(of: "float4 inkColour;")).lowerBound
        let nearIdx = try XCTUnwrap(uniformsBody.range(of: "float4 nearTree;")).lowerBound
        XCTAssertLessThan(inkIdx, nearIdx, "nearTree must remain the final row for Map3DFoliage.writeUniforms")

        let metalView = try readView("Map3DMetalView.swift")
        XCTAssertTrue(metalView.contains("var photoRenderStyle: Map3DPhotoRenderStyle = .standard"))
        XCTAssertTrue(metalView.contains("var isometricInkConfig: Map3DIsometricInkConfig = .standard"))
        XCTAssertTrue(metalView.contains("inkUniformValues()"))

        let photoMode = try readView("Map3DPhotoMode.swift")
        XCTAssertTrue(photoMode.contains("frame?.apply(renderStyle, inkConfig: inkConfig"))
        XCTAssertTrue(photoMode.contains("style: &view.photoRenderStyle"))
    }
}
