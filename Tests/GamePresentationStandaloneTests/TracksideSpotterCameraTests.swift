import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1319. Scene x is east, z is south and y is height in metres.
final class TracksideSpotterCameraTests: XCTestCase {
    private let train = TrainID(rawValue: 7)
    private let east = Map3DPoint(1, 0, 0)
    private var previous: Map3DCamera {
        var camera = Map3DCamera(target: Map3DPoint(20, 6, -40), distance: 390, heading: 0.4, viewport: (844, 390))
        camera.pitch = 0.7
        camera.lens = 0.9
        camera.lean = 0.2
        camera.roll = -0.05
        camera.framingShift = CameraFramingShift(x: 0.2, y: -0.1)
        return camera
    }

    private func lock(_ ahead: [Map3DPoint] = [.zero, Map3DPoint(220, 0, 0)],
                      tunnel: (Map3DPoint) -> Bool = { _ in false },
                      blocked: (Map3DPoint, Map3DPoint) -> Bool = { _, _ in false }) -> TracksideSpotterCamera {
        TracksideSpotterCamera(train: train, ahead: ahead, ground: { _, _ in 0 }, isInTunnel: tunnel, obstructed: blocked)
    }

    private func frame(nose: Map3DPoint, forward: Map3DPoint, centres: [Map3DPoint], length: Float) -> Map3DTrains.Frame {
        var frame = Map3DTrains.Frame()
        var head = Map3DTrains.Head(train: train, point: nose + .up * (Map3DTrains.carHeight + Map3DTrains.headClearance),
                                    forward: forward, nose: nose)
        head.length = length
        frame.heads = [head]
        frame.cars = centres
        frame.carTrains = Array(repeating: train, count: centres.count)
        return frame
    }

    private func eastbound(_ x: Float) -> Map3DTrains.Frame {
        frame(nose: east * x, forward: east, centres: [10, 30, 50].map { east * (x - $0) }, length: 60)
    }

    /// Check the actual rendered ray. The camera's target can be tens of
    /// metres beyond the passing car because of its minimum distance.
    private func assertLooks(_ camera: Map3DCamera, from eye: Map3DPoint, at rail: Map3DPoint,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual((camera.eye - eye).length, 0, accuracy: 0.0001, file: file, line: line)
        let direction = try XCTUnwrap((camera.target - camera.eye).normalized, file: file, line: line)
        let wanted = try XCTUnwrap((rail + .up * (Map3DTrains.carHeight / 2) - eye).normalized, file: file, line: line)
        XCTAssertEqual((direction - wanted).length, 0, accuracy: 0.0001, file: file, line: line)
    }

    func testApproachPassingCarsAndDepartingTailKeepTheSameEye() throws {
        let spotter = lock()
        XCTAssertEqual(spotter, lock())
        let eye = Map3DPoint(150, 3, -14)
        XCTAssertEqual(spotter.spot?.eye, eye)
        var camera = previous
        for (nose, aim): (Float, Float) in [(0, 0), (130, 130), (150, 150), (180, 150), (210, 150), (250, 190)] {
            camera = spotter.camera(in: eastbound(nose), from: camera)
            try assertLooks(camera, from: eye, at: east * aim)
            XCTAssertGreaterThanOrEqual(camera.distance, Map3DCamera.nearest)
            XCTAssertEqual(camera.roll, 0)
            XCTAssertEqual(camera.lean, 0)
            XCTAssertEqual(camera.lens, previous.lens)
            XCTAssertEqual(camera.framingShift, .none)
        }
    }

    func testBackwardTraversalUsesTheDrawnNoseAndTravelSide() throws {
        var world = try makeWorld(width: 81_920, height: 32_768, balance: 100_000_000)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: 16_384))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let id = try world.purchaseTrain(named: "West").id
        try world.setTrainCars(id, to: 3)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .backward), offset: 12_800))
        let scene = Map3DScene(world: world)
        let frame = Map3DTrains.frame(TrainMotion(world: world, time: 0), progress: 1, heights: .init(world: world),
                                      in: scene, models: nil, eye: nil)
        let nose = try XCTUnwrap(frame.heads.first?.nose)
        let spotter = TracksideSpotterCamera(train: id, in: world, scene: scene)
        let spot = try XCTUnwrap(spotter.spot)
        XCTAssertEqual(spot.rail.x, nose.x - 150, accuracy: 0.01)
        XCTAssertEqual(spot.eye.z, nose.z + 14, accuracy: 0.01)
        XCTAssertEqual(spot.eye.y, 3, accuracy: 0.01)
        try assertLooks(spotter.camera(in: frame, from: previous), from: spot.eye, at: nose)
    }

    func testOnlyPlannedTrackUpToTheStopCanHostTheObserver() throws {
        var world = try makeWorld(width: 81_920, height: 32_768, balance: 100_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 16_384))
        let c = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: 16_384))
        let first = try world.buildTrackEdge(from: a, to: b)
        let next = try world.buildTrackEdge(from: b, to: c)
        let id = try world.purchaseTrain(named: "Local").id
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 12_288))
        let scene = Map3DScene(world: world)
        // Only 64 m of the current edge remain. A drawing extension
        // beyond it is not evidence that the train will take that route.
        XCTAssertNil(TracksideSpotterCamera(train: id, in: world, scene: scene).spot)
        let continuation = [TrackTraversal(edge: next, direction: .forward)]
        try world.setTrainContinuation(id, along: continuation, stoppingAt: 32 * WorldCoordinate.unitsPerMetre)
        XCTAssertNil(TracksideSpotterCamera(train: id, in: world, scene: scene).spot)
        try world.setTrainContinuation(id, along: continuation)
        let spot = try XCTUnwrap(TracksideSpotterCamera(train: id, in: world, scene: scene).spot)
        XCTAssertGreaterThan(spot.rail.x, scene.point(worldX: 18_432, worldY: 16_384, height: 0).x)
    }

    func testApproachIntoATunnelRejectsEvenAnEyeOutsideTheBore() throws {
        var world = try makeWorld(width: 81_920, height: 32_768, balance: 100_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let portal = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: 16_384))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 16_384, z: -256))
        let surface = try world.buildTrackEdge(from: a, to: portal)
        let tunnel = try world.buildTrackEdge(from: portal, to: b, structure: .tunnel)
        let id = try world.purchaseTrain(named: "Local").id
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: surface, direction: .forward), offset: 5_120))
        try world.setTrainContinuation(id, along: [TrackTraversal(edge: tunnel, direction: .forward)])
        let scene = Map3DScene(world: world)
        let frame = Map3DTrains.frame(TrainMotion(world: world, time: 0), progress: 1, heights: .init(world: world),
                                      in: scene, models: nil, eye: nil)
        XCTAssertFalse(try XCTUnwrap(frame.heads.first).inTunnel)
        let spotter = TracksideSpotterCamera(train: id, in: world, scene: scene)
        XCTAssertNil(spotter.spot)
        XCTAssertEqual(spotter.camera(in: frame, from: previous), previous)
    }

    func testTightCurveUsesArcLengthLocalTangentAndCarPositions() throws {
        // A 90 m approach then 60 m south. The same XZ sample twice
        // represents the join of two track edges.
        let bend = Map3DPoint(90, 0, 0)
        let spotter = lock([.zero, bend, bend, Map3DPoint(90, 0, 180)])
        let spot = try XCTUnwrap(spotter.spot)
        XCTAssertEqual(spot.rail, Map3DPoint(90, 0, 60))
        XCTAssertEqual(spot.eye, Map3DPoint(104, 3, 60))
        // The front has turned east again, but the trailing cars are
        // still travelling south past the observer.
        let passing = frame(nose: Map3DPoint(120, 0, 80), forward: east,
                            centres: [Map3DPoint(110, 0, 80), Map3DPoint(90, 0, 80), Map3DPoint(90, 0, 60),
                                      Map3DPoint(90, 0, 40)], length: 80)
        try assertLooks(spotter.camera(in: passing, from: previous), from: spot.eye, at: spot.rail)
    }

    func testPanCrossesPiByTheShortArcInBothDirections() throws {
        let spotter = lock()
        let eye = try XCTUnwrap(spotter.spot?.eye)
        // One metre before the nose arrives and one metre after the
        // rear clears. These bearings straddle south, about 8° apart.
        let before = eastbound(149), after = eastbound(211)
        for (a, b) in [(before, after), (after, before)] {
            let start = spotter.camera(in: a, from: previous)
            let end = spotter.camera(in: b, from: start)
            XCTAssertGreaterThan(abs(end.heading - start.heading), 6)
            let half = spotter.camera(in: b, from: start, elapsed: 0.1 * log(2.0))
            XCTAssertEqual(abs(half.heading), .pi, accuracy: 0.0001)
            XCTAssertEqual((half.eye - eye).length, 0, accuracy: 0.0001)
        }
    }

    func testTiltAndPanAreTimeBasedAndDoNotMoveTheObserver() throws {
        let spotter = lock()
        let eye = try XCTUnwrap(spotter.spot?.eye)
        let initial = spotter.camera(in: eastbound(0), from: previous)
        let close = eastbound(150)
        let goal = spotter.camera(in: close, from: initial, elapsed: 0, reduceMotion: true)
        let dt = 0.1 * log(2.0)
        let half = spotter.camera(in: close, from: initial, elapsed: dt)
        XCTAssertLessThan(goal.tilt, half.tilt)
        XCTAssertEqual(half.tilt, (goal.tilt + initial.tilt) / 2, accuracy: 0.0001)
        let first = spotter.camera(in: close, from: initial, elapsed: dt / 2)
        let second = spotter.camera(in: close, from: first, elapsed: dt / 2)
        XCTAssertEqual(second.heading, half.heading, accuracy: 0.0001)
        XCTAssertEqual(second.tilt, half.tilt, accuracy: 0.0001)
        XCTAssertEqual((second.eye - eye).length, 0, accuracy: 0.0001)
        XCTAssertEqual(spotter.camera(in: close, from: initial, elapsed: .nan), initial)
        XCTAssertEqual(spotter.camera(in: close, from: initial, elapsed: 0), initial)
    }

    func testReversePassTracksTheRearThroughChangingHeight() throws {
        func rail(_ x: Float) -> Map3DPoint { Map3DPoint(x, (x - 100) / 50, 0) }
        let spotter = TracksideSpotterCamera(train: train, ahead: [rail(300), rail(100)],
                                             ground: { _, _ in 1 }, isInTunnel: { _ in false }, obstructed: { _, _ in false })
        let eye = Map3DPoint(150, 4, 14)
        XCTAssertEqual(spotter.spot?.eye, eye)
        XCTAssertEqual(spotter.spot?.rail, Map3DPoint(150, 1, 0))
        let westbound = frame(nose: rail(80), forward: -east, centres: [rail(90), rail(110), rail(130)],
                              length: (rail(140) - rail(80)).length)
        try assertLooks(spotter.camera(in: westbound, from: previous), from: eye, at: rail(140))
    }

    func testChecksBuildingsAtEyeAndObstructionsAlongTheApproach() {
        // A building containing the preferred eye, then a thin wall
        // hiding just the midpoint of the approach from the other side.
        let spotter = lock(blocked: { eye, target in
            Map3DSeeThrough.segment(from: eye, to: target, meets: Map3DPoint(145, 0, -18), Map3DPoint(155, 8, -10))
                || Map3DSeeThrough.segment(from: eye, to: target, meets: Map3DPoint(112, 0, 5), Map3DPoint(113, 8, 9))
        })
        XCTAssertEqual(spotter.spot?.eye, Map3DPoint(135, 3, -14))
        let otherSide = lock(tunnel: { $0.z < 0 })
        XCTAssertEqual(otherSide.spot?.eye, Map3DPoint(150, 3, 14))
        let narrowGap = lock(blocked: { eye, _ in eye.y < 3.5 || abs(eye.z) < 16 })
        XCTAssertEqual(narrowGap.spot?.eye, Map3DPoint(150, 3.5, -16))
    }

    func testTunnelNoSightlineAndShortTrackKeepTheWholePreviousPose() {
        let noSpots = [
            lock(tunnel: { $0.z == 0 && $0.x >= 120 }),
            lock(tunnel: { $0 == .zero }),
            lock(tunnel: { (60...90).contains($0.x) }),
            lock(blocked: { _, target in target.x == 0 }),
            lock(blocked: { eye, target in eye.x == target.x }),
            lock([.zero, east * 119]),
            lock([.zero, .zero]),
            lock([.zero, Map3DPoint(200, .nan, 0)]),
            lock([])
        ]
        for spotter in noSpots {
            XCTAssertNil(spotter.spot)
            XCTAssertEqual(spotter.camera(in: eastbound(0), from: previous), previous)
        }
        XCTAssertEqual(lock([.zero, east * 120]).spot?.rail, east * 120)
    }

    func testLostTrainNeverSwitchesToAnotherTrainOrMovesTheCamera() {
        let spotter = lock()
        var frame = eastbound(100)
        frame.heads[0] = Map3DTrains.Head(train: TrainID(rawValue: 8), point: .zero)
        XCTAssertEqual(spotter.camera(in: frame, from: previous), previous)
        XCTAssertEqual(spotter.camera(in: Map3DTrains.Frame(), from: previous), previous)
        frame.heads[0] = Map3DTrains.Head(train: train, point: .zero, inTunnel: true)
        XCTAssertEqual(spotter.camera(in: frame, from: previous), previous)
    }
}
