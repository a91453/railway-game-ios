import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DPlayableStep1Tests: XCTestCase {
    // MARK: - Map3DTrainPick

    func testTrainPickHitsHeadAndLongBodySegment() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 200, viewport: (width: 800, height: 600))
        var head = Map3DTrains.Head(
            train: TrainID(rawValue: 7),
            point: Map3DPoint(0, 6, -40),
            forward: Map3DPoint(0, 0, -1),
            nose: Map3DPoint(0, 1, -40)
        )
        head.middle = Map3DPoint(0, 2, 0)
        head.length = 80

        guard let midScreen = camera.screenPoint(of: Map3DPoint(0, 2, 0)),
              let rearScreen = camera.screenPoint(of: Map3DPoint(0, 2, 35)) else {
            XCTFail("Expected train points to project on screen")
            return
        }

        XCTAssertEqual(Map3DTrainPick.pick(atX: midScreen.x, y: midScreen.y, heads: [head], camera: camera), TrainID(rawValue: 7))
        XCTAssertEqual(Map3DTrainPick.pick(atX: rearScreen.x + 8, y: rearScreen.y, heads: [head], camera: camera), TrainID(rawValue: 7))
        XCTAssertNil(Map3DTrainPick.pick(atX: 10, y: 10, heads: [head], camera: camera))
    }

    func testTrainPickSkipsTunnelTrainsUnlessUndergroundVisible() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 180, viewport: (width: 800, height: 600))
        let buried = Map3DTrains.Head(
            train: TrainID(rawValue: 12),
            point: Map3DPoint(0, 4, 0),
            inTunnel: true
        )
        guard let pt = camera.screenPoint(of: buried.point) else {
            XCTFail("Expected buried point to project")
            return
        }

        XCTAssertNil(Map3DTrainPick.pick(atX: pt.x, y: pt.y, heads: [buried], camera: camera, showsUnderground: false))
        XCTAssertEqual(Map3DTrainPick.pick(atX: pt.x, y: pt.y, heads: [buried], camera: camera, showsUnderground: true), TrainID(rawValue: 12))
    }

    func testTrainPickPrefersCloserTrainOnOverlap() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 200, viewport: (width: 800, height: 600))
        let near = Map3DTrains.Head(train: TrainID(rawValue: 1), point: Map3DPoint(0, 5, 10))
        let far = Map3DTrains.Head(train: TrainID(rawValue: 2), point: Map3DPoint(0, 5, 10) + (camera.target - camera.eye).normalized! * 15)
        guard let nearPt = camera.screenPoint(of: near.point) else {
            XCTFail("Expected near point to project")
            return
        }

        XCTAssertEqual(Map3DTrainPick.pick(atX: nearPt.x, y: nearPt.y, heads: [far, near], camera: camera), TrainID(rawValue: 1))
    }

    // MARK: - Map3DAlertProjection

    func testAlertProjectionGroupsSameStationAndFoldsOverflow() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 260, viewport: (width: 800, height: 600))
        let s1 = StationID(rawValue: 1)
        let s2 = StationID(rawValue: 2)
        let s3 = StationID(rawValue: 3)

        let fullBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .full(waiting: 300), station: s1, location: PlanPoint(x: 0, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )
        let shortBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .materialsShort, station: s1, location: PlanPoint(x: 0, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )
        let noTrainBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .lineWithoutTrains(LineID(rawValue: 1)), station: s2, location: PlanPoint(x: 20_000, y: 0)),
            lineName: "R1", trainName: nil, sight: nil, waitReason: nil
        )
        let farBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .crowded(waiting: 90), station: s3, location: PlanPoint(x: 9_000_000, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )

        let anchors = [
            Map3DAlertProjection.Anchor(bubble: shortBubble, position: Map3DPoint(0, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: fullBubble, position: Map3DPoint(0, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: noTrainBubble, position: Map3DPoint(40, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: farBubble, position: Map3DPoint(9000, 26, 0)),
        ]

        let layout = Map3DAlertProjection.layout(anchors: anchors, camera: camera, limit: 1)
        // Only the highest-urgency on-screen group (s1: full + materialsShort) floats on map with +1.
        XCTAssertEqual(layout.onMap.count, 1)
        XCTAssertEqual(layout.onMap[0].bubble.alert.kind, .full(waiting: 300))
        XCTAssertEqual(layout.onMap[0].more, 1)
        // Overflow includes s1's secondary alert, s2's capped on-screen alert, and s3's far alert.
        XCTAssertEqual(layout.folded.count, 3)
        XCTAssertEqual(layout.folded.first?.alert.kind, .lineWithoutTrains(LineID(rawValue: 1)))
    }

    // MARK: - Map3DFramePacing

    func testFramePacingThrottlesOnSheetOrPausedStillCamera() {
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: true, isPaused: false, isCameraStill: false, isFollowing: true),
            Map3DFramePacing.sheetCoveredFPS
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: true, isFollowing: false),
            Map3DFramePacing.pausedIdleFPS
        )
        // Moving camera, unpaused sim, or following a vehicle stays at full base FPS.
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: false, isFollowing: false),
            60
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: false, isCameraStill: true, isFollowing: false),
            60
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: true, isFollowing: true),
            60
        )
        // Never exceeds a low-power base cap.
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 10, coveredBySheet: true, isPaused: true, isCameraStill: true, isFollowing: false),
            10
        )
        XCTAssertTrue(Map3DFramePacing.isThrottled(base: 60, effective: 15))
        XCTAssertFalse(Map3DFramePacing.isThrottled(base: 60, effective: 60))
    }

    func testIdleCameraTrackerDetectsStillnessAndWakesOnActivity() {
        var tracker = Map3DIdleCameraTracker()
        let cam1 = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 300, viewport: (width: 800, height: 600))
        let cam2 = Map3DCamera(target: Map3DPoint(10, 0, 0), distance: 300, viewport: (width: 800, height: 600))

        XCTAssertFalse(tracker.isStill(camera: cam1, at: 10.0))
        XCTAssertFalse(tracker.isStill(camera: cam1, at: 10.5))
        XCTAssertTrue(tracker.isStill(camera: cam1, at: 11.3))

        tracker.noteActivity(at: 11.5)
        XCTAssertFalse(tracker.isStill(camera: cam1, at: 12.0))
        XCTAssertTrue(tracker.isStill(camera: cam1, at: 12.8))

        // Camera move resets stillness immediately.
        XCTAssertFalse(tracker.isStill(camera: cam2, at: 13.0))
        XCTAssertTrue(tracker.isStill(camera: cam2, at: 14.3))
    }

    func testStartIn3DGateRespectsTutorialAndAutomatedTests() {
        XCTAssertTrue(Map3DPlayableSettings.shouldStartIn3D(settingEnabled: true, shows3D: true, hasTutorial: false, isAutomatedTest: false))
        XCTAssertFalse(Map3DPlayableSettings.shouldStartIn3D(settingEnabled: false, shows3D: true, hasTutorial: false, isAutomatedTest: false))
        XCTAssertFalse(Map3DPlayableSettings.shouldStartIn3D(settingEnabled: true, shows3D: false, hasTutorial: false, isAutomatedTest: false))
        XCTAssertFalse(Map3DPlayableSettings.shouldStartIn3D(settingEnabled: true, shows3D: true, hasTutorial: true, isAutomatedTest: false))
        XCTAssertFalse(Map3DPlayableSettings.shouldStartIn3D(settingEnabled: true, shows3D: true, hasTutorial: false, isAutomatedTest: true))
    }
}
