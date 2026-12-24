import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1210: oblique tilt vertical pan perspective compensation, camera
/// roll matrix, train curve lean (`CurveLean`) and tight aircraft take-off /
/// landing follow.
final class Map3DCameraFeelTests: XCTestCase {
    private let train = TrainID(rawValue: 42)
    private let viewport: (width: Float, height: Float) = (390, 844)

    // MARK: - Oblique tilt vertical pan perspective compensation

    func testNadirPanIsUnchangedAtZeroTilt() {
        let camera = Map3DCamera(target: Map3DPoint(100, 0, -200), distance: 1_200, heading: 0, viewport: viewport)
        XCTAssertEqual(camera.tilt, 0)
        XCTAssertEqual(camera.verticalPanCompensation, 1, accuracy: 1e-6)
        let moved = camera.panned(dx: 50, dy: 80)
        let scale = camera.metresPerPoint
        XCTAssertEqual(moved.target.x, 100 - 50 * scale, accuracy: 1e-3)
        XCTAssertEqual(moved.target.z, -200 - 80 * scale, accuracy: 1e-3)
    }

    func testObliquePanCompensatesVerticalForeshorteningOneToOne() throws {
        let tiltsDegrees: [Float] = [0, 35, 42, 60]
        for degrees in tiltsDegrees {
            var camera = Map3DCamera(target: Map3DPoint(200, 0, -100), distance: 300, heading: 0.4, viewport: viewport)
            camera.pitch = degrees * .pi / 180
            let expectedBoost = 1 / cosf(camera.tilt)
            XCTAssertEqual(camera.verticalPanCompensation, expectedBoost, accuracy: 1e-5, "\(degrees)°")

            // Horizontal pan is unaffected by tilt.
            let panX = camera.panned(dx: 40, dy: 0)
            let horizontalDelta = (panX.target - camera.target).length
            XCTAssertEqual(horizontalDelta, 40 * camera.metresPerPoint, accuracy: 1e-3, "\(degrees)° horizontal")

            // Vertical pan tracks the finger 1:1 on screen for small drag.
            let oldTarget = camera.target
            let panY = camera.panned(dx: 0, dy: 1)
            let projected = try XCTUnwrap(panY.viewProjection.project(oldTarget))
            // Screen Y points down, NDC Y points up; +1 pt down = -2 / height in NDC.
            let movedPointsDown = -projected.y * (viewport.height / 2)
            XCTAssertEqual(movedPointsDown, 1.0, accuracy: 0.03, "\(degrees)° finger-to-ground tracking")
        }
    }

    func testSteepPitchPanIsBoundedAndNonFiniteIsIgnored() {
        var steep = Map3DCamera(target: .zero, distance: 120, heading: 0, viewport: viewport)
        steep.pitch = 85 * .pi / 180
        XCTAssertEqual(steep.verticalPanCompensation, 1 / Map3DCamera.panTiltCosineFloor, accuracy: 1e-5)
        let panned = steep.panned(dx: 10, dy: 20)
        XCTAssertTrue(panned.target.x.isFinite && panned.target.z.isFinite)
        XCTAssertEqual(steep.panned(dx: .nan, dy: 10), steep)
        XCTAssertEqual(steep.panned(dx: 10, dy: .infinity), steep)
    }

    // MARK: - Camera roll matrix & flight unwinding

    func testCameraRollRotatesViewOrthonormallyAndBanksHorizon() throws {
        var flat = Map3DCamera(target: Map3DPoint(0, 0, -100), distance: 100, heading: 0, viewport: viewport)
        flat.pitch = 85 * .pi / 180
        var banked = flat
        banked.roll = Map3DFollow.maxCurveLean // +2° clockwise (into right turn)

        // Check orthonormality of upper-left 3x3 rotation block in column-major view matrix.
        let m = banked.view.columns
        let r0 = Map3DPoint(m[0], m[4], m[8])
        let r1 = Map3DPoint(m[1], m[5], m[9])
        let r2 = Map3DPoint(m[2], m[6], m[10])
        XCTAssertEqual(r0.length, 1, accuracy: 1e-5)
        XCTAssertEqual(r1.length, 1, accuracy: 1e-5)
        XCTAssertEqual(r2.length, 1, accuracy: 1e-5)
        XCTAssertEqual(r0.dot(r1), 0, accuracy: 1e-5)
        XCTAssertEqual(r0.dot(r2), 0, accuracy: 1e-5)
        XCTAssertEqual(r1.dot(r2), 0, accuracy: 1e-5)

        // Target stays centred under roll.
        let centre = try XCTUnwrap(banked.viewProjection.project(banked.target))
        XCTAssertEqual(centre.x, 0, accuracy: 1e-4)
        XCTAssertEqual(centre.y, 0, accuracy: 1e-4)

        // Banking right (+roll) raises the right side of the horizon on screen.
        let rightPoint = banked.target + Map3DPoint(50, 0, 0)
        let leftPoint = banked.target + Map3DPoint(-50, 0, 0)
        let rightFlat = try XCTUnwrap(flat.viewProjection.project(rightPoint))
        let rightBanked = try XCTUnwrap(banked.viewProjection.project(rightPoint))
        let leftBanked = try XCTUnwrap(banked.viewProjection.project(leftPoint))
        XCTAssertGreaterThan(rightBanked.y, rightFlat.y + 0.01)
        XCTAssertLessThan(leftBanked.y, rightFlat.y - 0.01)
        XCTAssertNotEqual(flat, banked)
    }

    func testFreeCameraFlightAndHeldClearRoll() {
        var start = Map3DCamera(target: .zero, distance: 200, heading: 0, viewport: viewport)
        start.pitch = Map3DFollow.View.cab.tilt
        start.roll = Map3DFollow.maxCurveLean

        // Exiting follow leaves `pitch == nil`, even if `free` copied `roll`.
        var free = start
        free.pitch = nil
        free.lens = nil
        let flight = Map3DFlight(from: start, began: 0, rule: .cameraFlight)
        let mid = flight.camera(toward: free, at: 0.6)
        XCTAssertEqual(mid.roll, start.roll / 2, accuracy: 1e-4)
        let done = flight.camera(toward: free, at: 1.2)
        XCTAssertEqual(done.roll, 0, accuracy: 1e-6)

        // `held(over:)` also clears stray roll on a free camera (`pitch == nil`).
        let clamped = free.held(over: (-100...100, -100...100))
        XCTAssertEqual(clamped.roll, 0)
    }

    // MARK: - CurveLean in Map3DFollow

    func testCurveLeanRespectsBoundsSignSmoothnessAndReduceMotion() {
        // Stationary or straight -> strictly 0.
        XCTAssertEqual(Map3DFollow.targetCurveLean(curvature: 0.005, speed: 0), 0)
        XCTAssertEqual(Map3DFollow.targetCurveLean(curvature: 0.005, speed: Map3DFollow.curveLeanMinSpeed), 0)
        XCTAssertEqual(Map3DFollow.targetCurveLean(curvature: 0, speed: 50), 0)
        XCTAssertEqual(Map3DFollow.targetCurveLean(curvature: .nan, speed: 30), 0)

        // Right curve (+) -> positive roll; left curve (-) -> negative roll; bounded by ±2°.
        let rightRoll = Map3DFollow.targetCurveLean(curvature: 1 / 400, speed: 25)
        let leftRoll = Map3DFollow.targetCurveLean(curvature: -1 / 400, speed: 25)
        XCTAssertGreaterThan(rightRoll, 0.005)
        XCTAssertEqual(leftRoll, -rightRoll, accuracy: 1e-6)
        let extreme = Map3DFollow.targetCurveLean(curvature: 0.5, speed: 120)
        XCTAssertLessThanOrEqual(abs(extreme), Map3DFollow.maxCurveLean)

        // Cab & tail-follow smoothly filter roll over frames and zero under Reduce Motion.
        for view in [Map3DFollow.View.cab, .back, .aboveBack] {
            let follow = Map3DFollow(train: train, view: view)
            let pose = Map3DFollow.Pose(
                forward: Map3DPoint(0, 0, -1),
                nose: Map3DPoint(0, 2, 0),
                rail: Map3DPoint(0, 2, 0),
                speed: 30,
                curvature: 1 / 500
            )
            var cam = Map3DCamera(target: .zero, distance: 200, heading: 0, viewport: viewport)
            var previousRoll: Float = -1
            for _ in 0..<30 {
                cam = follow.camera(following: pose, from: cam, elapsed: 1 / 60, reduceMotion: false)
                XCTAssertGreaterThan(cam.roll, previousRoll, "\(view) should converge smoothly without jitter")
                XCTAssertLessThanOrEqual(cam.roll, Map3DFollow.maxCurveLean, "\(view) capped at 2°")
                previousRoll = cam.roll
            }
            XCTAssertGreaterThan(cam.roll, 0.01, "\(view) banks noticeably in sustained curve")

            // Reduce Motion immediately zeroes roll.
            let still = follow.camera(following: pose, from: cam, elapsed: 1 / 60, reduceMotion: true)
            XCTAssertEqual(still.roll, 0, "\(view) Reduce Motion zeroes roll")

            // Switching to side or window clears roll back to 0.
            let side = Map3DFollow(train: train, view: .side).camera(following: pose, from: cam, elapsed: 1 / 60)
            XCTAssertEqual(side.roll, 0)
            let window = Map3DFollow(train: train, view: .window).camera(following: pose, from: cam, elapsed: 1 / 60)
            XCTAssertEqual(window.roll, 0)
        }
    }

    func testCurveLeanInfersTurnRateWhenExplicitCurvatureIsNil() {
        let follow = Map3DFollow(train: train, view: .cab)
        var cam = Map3DCamera(target: .zero, distance: 100, heading: 0, viewport: viewport)
        // Turning clockwise at 0.06 rad/s (~3.4°/s) at 25 m/s without explicit curvature.
        let stepAngle: Float = 0.06 / 60
        for step in 1...20 {
            let heading = Float(step) * stepAngle
            let pose = Map3DFollow.Pose(
                forward: Map3DPoint(sinf(heading), 0, -cosf(heading)),
                nose: .zero,
                rail: .zero,
                speed: 25
            )
            cam = follow.camera(following: pose, from: cam, elapsed: 1 / 60, reduceMotion: false)
        }
        XCTAssertGreaterThan(cam.roll, 0.005)
        XCTAssertLessThanOrEqual(cam.roll, Map3DFollow.maxCurveLean)
    }

    // MARK: - Aircraft tight follow during take-off and landing

    func testAircraftUsesTightFollowOnTakeOffAndLandingAndSmoothFollowOtherwise() {
        func aircraft(phase: Map3DAircraft.Phase, height: Float = 0) -> Map3DAircraft.Drawn {
            Map3DAircraft.Drawn(
                ground: Map3DPoint(500, 5, 200),
                height: height,
                forward: Map3DPoint(1, 0, 0), // heading = +π/2 (east)
                pitch: 0.05,
                kind: .narrowJet,
                livery: 0,
                flying: true,
                flight: .init(field: 7, hours: 10, landing: true, index: 0),
                phase: phase
            )
        }

        // Tight follow phases: approach, landingRoll, takeOffRoll, initial climb (< 150 m).
        for (phase, height) in [
            (Map3DAircraft.Phase.approach, Float(80)),
            (.landingRoll, 0),
            (.takeOffRoll, 0),
            (.climb, 40),
        ] {
            let drawn = aircraft(phase: phase, height: height)
            XCTAssertTrue(Map3DAircraft.usesTightFollow(drawn), "\(phase) @ \(height) m")
            let pose = Map3DAircraft.pose(of: drawn)
            XCTAssertTrue(pose.tightFollow)
            let start = Map3DCamera(target: pose.rail, distance: 300, heading: 0, viewport: viewport)
            let followBack = Map3DFollow(aircraft: drawn.flight!, view: .back, length: 44.51)
            let snappedBack = followBack.camera(following: pose, from: start, elapsed: 1 / 60)
            XCTAssertEqual(snappedBack.heading, .pi / 2, accuracy: 1e-4, "\(phase) back locks heading immediately")
            XCTAssertEqual(snappedBack.roll, 0)

            let followSide = Map3DFollow(aircraft: drawn.flight!, view: .side, length: 44.51)
            let snappedSide = followSide.camera(following: pose, from: start, elapsed: 1 / 60)
            XCTAssertEqual(Map3DCamera.turnFromNorth(snappedSide.heading - (.pi / 2 + Map3DFollow.sideBearing)), 0, accuracy: 1e-3, "\(phase) side locks heading immediately")
        }

        // Smooth follow phases: high climb (>= 150 m), taxiing, pushback, line-up, parked.
        for (phase, height) in [
            (Map3DAircraft.Phase.climb, Map3DAircraft.initialClimbLockHeight + 50),
            (.taxiIn, 0),
            (.taxiOut, 0),
            (.pushBack, 0),
            (.lineUp, 0),
        ] {
            let drawn = aircraft(phase: phase, height: height)
            XCTAssertFalse(Map3DAircraft.usesTightFollow(drawn), "\(phase) @ \(height) m")
            let pose = Map3DAircraft.pose(of: drawn)
            XCTAssertFalse(pose.tightFollow)
            let start = Map3DCamera(target: pose.rail, distance: 300, heading: 0, viewport: viewport)
            let followBack = Map3DFollow(aircraft: drawn.flight!, view: .back, length: 44.51)
            let smooth = followBack.camera(following: pose, from: start, elapsed: 1 / 60)
            XCTAssertEqual(smooth.heading, (.pi / 2) * Map3DFollow.headingShareAFrame, accuracy: 1e-4, "\(phase) eases heading smoothly")
        }
    }
}
