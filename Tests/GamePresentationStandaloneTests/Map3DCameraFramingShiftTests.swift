import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1263: the 3D camera drawn through ``CameraFramingShift``
/// (``Map3DCamera/framingShift``): the point looked at moves aside on the
/// screen, and every way the view is worked out (its projection, the one
/// counted from the eye, the cab's, what is in view, a finger's ray, the
/// ground's corners, the sky) moves with it.
final class Map3DCameraFramingShiftTests: XCTestCase {
    private func camera(shift: CameraFramingShift = .none, pitch: Float? = 0.6) -> Map3DCamera {
        var camera = Map3DCamera(target: Map3DPoint(1_250, 0, -830), distance: 300, heading: 0.7, viewport: (1024, 768))
        camera.pitch = pitch
        camera.framingShift = shift
        return camera
    }

    private let left = CameraFramingShift(x: -0.2, y: 0)
    private let up = CameraFramingShift(x: 0, y: 0.14)

    func testTheShiftIsPartOfTheCamerasEquality() {
        XCTAssertNotEqual(camera(), camera(shift: left))
        XCTAssertEqual(camera(shift: left), camera(shift: left))
        XCTAssertNotEqual(camera().hashValue, camera(shift: left).hashValue)
        XCTAssertEqual(Map3DCamera().framingShift, .none)
    }

    func testWithNoShiftTheProjectionIsAsBefore() {
        let m = camera().projection.columns
        XCTAssertEqual(m[8], 0)
        XCTAssertEqual(m[9], 0)
        XCTAssertEqual(m[11], -1)
    }

    func testTheTargetIsDrawnWhereTheShiftSays() throws {
        let plain = try XCTUnwrap(camera().viewProjection.project(camera().target))
        XCTAssertEqual(plain.x, 0, accuracy: 1e-4)
        XCTAssertEqual(plain.y, 0, accuracy: 1e-4)
        let moved = try XCTUnwrap(camera(shift: left).viewProjection.project(camera().target))
        // Negative x moves the subject to the left, away from a panel on the right.
        XCTAssertEqual(moved.x, -0.2, accuracy: 1e-4)
        XCTAssertEqual(moved.y, 0, accuracy: 1e-4)
        let raised = try XCTUnwrap(camera(shift: up).viewProjection.project(camera().target))
        XCTAssertEqual(raised.y, 0.14, accuracy: 1e-4)
        // The depth does not change.
        XCTAssertEqual(moved.z, plain.z, accuracy: 1e-6)
    }

    func testEveryPointMovesByTheSameShift() throws {
        let points = [Map3DPoint(1_300, 4, -800), Map3DPoint(1_180, 0, -900), Map3DPoint(1_260, 30, -700)]
        for point in points {
            let plain = try XCTUnwrap(camera().viewProjection.project(point))
            let moved = try XCTUnwrap(camera(shift: CameraFramingShift(x: -0.2, y: 0.14)).viewProjection.project(point))
            XCTAssertEqual(moved.x - plain.x, -0.2, accuracy: 1e-4)
            XCTAssertEqual(moved.y - plain.y, 0.14, accuracy: 1e-4)
        }
    }

    func testTheViewCountedFromTheEyeMovesAsTheProjectionDoes() throws {
        let shifted = camera(shift: CameraFramingShift(x: -0.18, y: 0.1))
        let relative = shifted.relative()
        for point in [shifted.target, Map3DPoint(1_300, 4, -800), Map3DPoint(1_180, 12, -900)] {
            let expected = try XCTUnwrap(shifted.viewProjection.project(point))
            let clip = relative.clip(point)
            XCTAssertEqual(clip.x / clip.w, expected.x, accuracy: 1e-3)
            XCTAssertEqual(clip.y / clip.w, expected.y, accuracy: 1e-3)
            XCTAssertEqual(clip.z / clip.w, expected.z, accuracy: 1e-4)
        }
        let scaled = shifted.relative(depthScale: 0.99).clip(shifted.target)
        XCTAssertEqual(scaled.x / scaled.w, -0.18, accuracy: 1e-3)
    }

    func testTheCabsProjectionsMoveWithTheWorld() throws {
        let shifted = camera(shift: left)
        let world = try XCTUnwrap((shifted.scaledProjection(depthScale: 0.99) * shifted.view).project(shifted.target))
        XCTAssertEqual(world.x, -0.2, accuracy: 1e-4)
        // The cab's interior, counted from the eye: a point straight ahead.
        let ahead = Map3DPoint(0, 0, 0) + ((shifted.target - shifted.eye).normalized ?? Map3DPoint(0, -1, 0)) * 5
        let cab = try XCTUnwrap(shifted.cabViewProjection().project(ahead))
        XCTAssertEqual(cab.x, -0.2, accuracy: 1e-4)
        let plainCab = try XCTUnwrap(camera().cabViewProjection().project(ahead))
        XCTAssertEqual(plainCab.x, 0, accuracy: 1e-4)
    }

    func testWhatIsInViewFollowsTheShift() throws {
        // A small box just past the left edge of the unshifted view.
        let plain = camera()
        let ray = plain.ray(throughX: -0.06 * 1024, y: 384)
        let along = (plain.target - plain.eye).length
        let centre = ray.point(at: along / ray.direction.length)
        let half = Map3DPoint(0.5, 0.5, 0.5)
        XCTAssertFalse(Map3DCamera.sees(minimum: centre - half, maximum: centre + half, through: plain.viewProjection))
        // The picture moved right by 0.2 brings it in.
        let shifted = camera(shift: CameraFramingShift(x: 0.2, y: 0))
        XCTAssertTrue(Map3DCamera.sees(minimum: centre - half, maximum: centre + half, through: shifted.viewProjection))
    }

    func testAFingersRayStillMeetsWhatIsDrawnUnderIt() throws {
        let shifted = camera(shift: CameraFramingShift(x: -0.2, y: 0.14))
        for point in [shifted.target, Map3DPoint(1_300, 4, -800), Map3DPoint(1_200, 0, -880)] {
            let screen = try XCTUnwrap(shifted.screenPoint(of: point))
            let ray = shifted.ray(throughX: screen.x, y: screen.y)
            // The point's distance from the ray's line.
            let toPoint = point - ray.origin
            let direction = try XCTUnwrap(ray.direction.normalized)
            let off = toPoint - direction * toPoint.dot(direction)
            XCTAssertLessThan(off.length, 0.05, "\(point)")
        }
        // The middle of the screen is no longer the target.
        let middle = shifted.ray(throughX: 512, y: 384)
        let direction = try XCTUnwrap(middle.direction.normalized)
        let toTarget = shifted.target - middle.origin
        XCTAssertGreaterThan((toTarget - direction * toTarget.dot(direction)).length, 10)
    }

    func testTheGroundsCornersAreTheScreensCorners() throws {
        let shifted = camera(shift: CameraFramingShift(x: -0.2, y: 0.1))
        let corners = shifted.groundCorners
        let expected: [(Float, Float)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        for (corner, want) in zip(corners, expected) {
            let p = try XCTUnwrap(shifted.viewProjection.project(corner))
            XCTAssertEqual(p.x, want.0, accuracy: 2e-3)
            XCTAssertEqual(p.y, want.1, accuracy: 2e-3)
        }
    }

    func testTheSkyIsToldTheShift() {
        let sky = Map3DSky(Map3DLighting(minute: 12 * 60))
        XCTAssertEqual(Array(sky.floats(camera: camera())[14..<16]), [0, 0])
        XCTAssertEqual(Array(sky.floats(camera: camera(shift: CameraFramingShift(x: -0.2, y: 0.1)))[14..<16]), [-0.2, 0.1])
    }

    // MARK: - Easing

    func testTheShiftEasesToTheGoalAndLands() {
        var shown = CameraFramingShift.none
        let goal = CameraFramingShift(x: -0.2, y: 0)
        shown = shown.eased(toward: goal, elapsed: 1.0 / 60)
        XCTAssertLessThan(shown.x, 0)
        XCTAssertGreaterThan(shown.x, -0.2)
        // Android's 1 - exp(-dt × 10).
        XCTAssertEqual(shown.x, -0.2 * (1 - exp(-10.0 / 60)), accuracy: 1e-12)
        var frames = 1
        while shown != goal, frames < 600 {
            shown = shown.eased(toward: goal, elapsed: 1.0 / 60)
            frames += 1
        }
        XCTAssertEqual(shown, goal)
        // About half a second at 60 frames a second, not seconds.
        XCTAssertLessThan(frames, 60)
        // And back to the middle as the panel closes.
        var back = goal
        for _ in 0..<60 { back = back.eased(toward: .none, elapsed: 1.0 / 60) }
        XCTAssertEqual(back, .none)
    }

    func testReduceMotionJumpsAtOnce() {
        let goal = CameraFramingShift(x: 0.15, y: 0)
        XCTAssertEqual(CameraFramingShift.none.eased(toward: goal, elapsed: 1.0 / 60, reduceMotion: true), goal)
    }

    func testALongPauseStepsAtMostATenthOfASecond() {
        let goal = CameraFramingShift(x: -0.2, y: 0)
        let shown = CameraFramingShift.none.eased(toward: goal, elapsed: 5)
        XCTAssertEqual(shown.x, -0.2 * (1 - exp(-1.0)), accuracy: 1e-12)
        let notFinite = CameraFramingShift.none.eased(toward: goal, elapsed: .nan)
        XCTAssertTrue(notFinite.x.isFinite)
    }

    func testTheGoalIsKeptWithinTheLimit() {
        let far = CameraFramingShift(x: -0.9, y: .infinity)
        XCTAssertEqual(far.clamped, CameraFramingShift(x: -0.30, y: 0))
        XCTAssertEqual(CameraFramingShift.none.eased(toward: far, elapsed: 0, reduceMotion: true), CameraFramingShift(x: -0.30, y: 0))
    }

    // MARK: - The screen's panel

    func testAnIPadsSidePanelMovesThePictureLeft() {
        // 1024 wide: the panel is 380 points (decision 1260).
        let shift = CameraFramingShift.forSidePanel(open: true, screenWidth: 1024, compactHeight: false, rightToLeft: false)
        XCTAssertEqual(shift.x, -(396.0 / 1024 * 0.45), accuracy: 1e-9)
        XCTAssertEqual(shift.y, 0)
        let rightToLeft = CameraFramingShift.forSidePanel(open: true, screenWidth: 1024, compactHeight: false, rightToLeft: true)
        XCTAssertEqual(rightToLeft.x, -shift.x)
        XCTAssertEqual(CameraFramingShift.forSidePanel(open: false, screenWidth: 1024, compactHeight: false, rightToLeft: false), .none)
    }

    func testAPhonesPanelFromTheBottomMovesThePictureUp() {
        let shift = CameraFramingShift.forSidePanel(open: true, screenWidth: 390, compactHeight: false, rightToLeft: false)
        XCTAssertEqual(shift, CameraFramingShift(x: 0, y: 0.14))
    }

    func testAPhoneOnItsSideMovesThePictureFromItsTrailingPanel() {
        // 844 wide: the panel is 300 points, with the rail's 64.
        let shift = CameraFramingShift.forSidePanel(open: true, screenWidth: 844, compactHeight: true, rightToLeft: false)
        XCTAssertEqual(shift.x, -min(max(364.0 / 844 * 0.45, 0.08), 0.22), accuracy: 1e-9)
    }

    // MARK: - The app's wiring (read as text: Metal and UIKit are not built on Linux)

    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent(name), encoding: .utf8)
    }

    func testTheMetalViewEasesTheShiftAfterTheCameraMoves() throws {
        let view = try source("Map3DMetalView.swift")
        let move = try XCTUnwrap(view.range(of: "moveCamera(heads: frame?.heads ?? [], at: start)"))
        let ease = try XCTUnwrap(view.range(of: "easeFramingShift(at: start)"))
        XCTAssertLessThan(move.upperBound, ease.lowerBound, "eased after the flight or follow step makes the camera")
        XCTAssertTrue(view.contains("camera.framingShift = camera.framingShift.eased(toward: framingShiftGoal"))
        XCTAssertTrue(view.contains("UIAccessibility.isReduceMotionEnabled"))
    }

    func testTheScreenPassesItsPanelToTheView() throws {
        let screen = try source("Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("framingShift: framingShift"))
        XCTAssertTrue(screen.contains("CameraFramingShift.forSidePanel(open: map3DScreen.panel != nil"))
        let representable = try source("Map3DViewRepresentable.swift")
        XCTAssertTrue(representable.contains("view.framingShiftGoal = framingShift"))
    }

    func testTheSkyShaderTakesTheShift() throws {
        let shader = try source("Map3DShaders.metal")
        XCTAssertTrue(shader.contains("float2 screen = in.screen - sky.lens.zw;"))
    }
}
