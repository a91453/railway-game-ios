import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1864: a train the camera cannot show is not laid, and the
/// picture is the same without it.
final class Map3DTrainSightTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// A six-car train at each of `places` (metres east and south of the
    /// map's corner), each on a short track of its own running east.
    static func world(sideMetres: Int64, trainsAt places: [(x: Int64, y: Int64)]) throws -> GameWorld {
        let metre = WorldCoordinate.unitsPerMetre
        var world = try makeWorld(width: sideMetres * metre, height: sideMetres * metre, balance: 1_000_000_000)
        for (index, place) in places.enumerated() {
            let a = try world.buildTrackNode(at: WorldCoordinate(x: place.x * metre, y: place.y * metre))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: (place.x + 300) * metre, y: place.y * metre))
            let edge = try world.buildTrackEdge(from: a, to: b)
            let train = try world.purchaseTrain(named: "T\(index)").id
            try world.setTrainCars(train, to: 6)
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 250 * metre))
        }
        return world
    }

    /// A camera with everything it draws through said outright.
    private func camera(distance: Float, pitch: Float, heading: Float, lens: Float?, viewport: (Float, Float),
                        shift: CameraFramingShift = .none) -> Map3DCamera {
        var camera = Map3DCamera(distance: distance, heading: heading, viewport: viewport)
        camera.pitch = pitch * .pi / 180
        camera.lens = lens.map { $0 * .pi / 180 }
        camera.framingShift = shift
        return camera
    }

    private func isSeen(_ x: Float, _ y: Float, _ z: Float, _ matrix: Map3DMatrix) -> Bool {
        guard let clip = matrix.project(Map3DPoint(x, y, z)) else { return false }
        return abs(clip.x) <= 1 && abs(clip.y) <= 1 && clip.z >= 0 && clip.z <= 1
    }

    /// The triangles of `mesh` with a corner in the picture, in order.
    private func seen(_ mesh: Map3DMesh, _ matrix: Map3DMatrix) -> [[Map3DVertex]] {
        let shows = mesh.vertices.map { isSeen($0.x, $0.y, $0.z, matrix) }
        return stride(from: 0, to: mesh.indices.count, by: 3).compactMap { first in
            let corners = mesh.indices[first..<first + 3].map(Int.init)
            return corners.contains { shows[$0] } ? corners.map { mesh.vertices[$0] } : nil
        }
    }

    /// The instances of `frame` whose place is in the picture, in order.
    private func seen(_ instances: [Map3DInstance], _ matrix: Map3DMatrix) -> [[Float]] {
        instances.filter { isSeen($0.transform[12], $0.transform[13], $0.transform[14], matrix) }.map { [Float($0.model)] + $0.floats }
    }

    private func assertSamePicture(_ all: Map3DTrains.Frame, _ sighted: Map3DTrains.Frame, _ camera: Map3DCamera, _ name: String) {
        let matrix = camera.viewProjection
        XCTAssertTrue(seen(all.boxes, matrix) == seen(sighted.boxes, matrix), "\(name): the boxes")
        XCTAssertTrue(seen(all.shadows, matrix) == seen(sighted.shadows, matrix), "\(name): the shadows")
        XCTAssertTrue(seen(all.instances, matrix) == seen(sighted.instances, matrix), "\(name): the models")
        func heads(_ frame: Map3DTrains.Frame) -> [Map3DTrains.Head] {
            frame.heads.filter { isSeen($0.point.x, $0.point.y, $0.point.z, matrix) }
        }
        XCTAssertEqual(heads(all), heads(sighted), "\(name): the heads the labels stand over")
    }

    /// 225 trains 3 km apart, seen by the cameras the app has: the same
    /// boxes, shadows, models and heads in the picture, and fewer laid.
    func testThePictureIsTheSame() throws {
        var places: [(x: Int64, y: Int64)] = []
        for index in 0..<225 as Range<Int64> { places.append((x: 2_000 + index % 15 * 3_000, y: 2_000 + index / 15 * 3_000)) }
        let world = try Self.world(sideMetres: 46_000, trainsAt: places)
        let scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let pack = Map3DModelPack.standard
        let phone: (Float, Float) = (844, 390)
        let cameras: [(name: String, camera: Map3DCamera, leavesOut: Bool)] = [
            ("beside a fast train, its lens widest, a panel open",
             camera(distance: 210, pitch: 84, heading: 0.6, lens: 75.6, viewport: (900, 390), shift: .init(x: -0.22, y: 0)), true),
            ("a panel at the bottom", camera(distance: 210, pitch: 80, heading: 2, lens: 58, viewport: (390, 844), shift: .init(x: 0, y: 0.14)), true),
            ("the cab", camera(distance: 60, pitch: 89, heading: -1.1, lens: 68, viewport: phone), true),
            ("leaned over", camera(distance: 300, pitch: 60, heading: 3, lens: nil, viewport: (1_366, 1_024)), true),
            ("over a city", Map3DCamera(distance: 1_200, viewport: (390, 844)), true),
            ("as far out as it goes", Map3DCamera(distance: Map3DCamera.farthest, viewport: phone), false),
        ]
        var pastTheBall = 0
        for (name, camera, leavesOut) in cameras {
            let sight = try XCTUnwrap(Map3DTrains.Sight(eye: camera.eye, target: camera.target))
            XCTAssertEqual(sight.farthest, camera.depthRange.far, accuracy: 0.1, name)
            let all = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: camera.eye)
            let sighted = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: camera.eye, sight: sight)
            assertSamePicture(all, sighted, camera, name)
            // In a corner, farther off than the far plane by over a train.
            let ball = sight.farthest + 120 + Map3DTrains.Sight.spare
            pastTheBall += seen(all.boxes, camera.viewProjection).filter { corners in
                corners.allSatisfy { (Map3DPoint($0.x, $0.y, $0.z) - camera.eye).length > ball }
            }.count
            print("SIGHT-1864: \(name): \(sighted.heads.count) of \(all.heads.count) trains laid")
            XCTAssertEqual(all.heads.count, 225)
            if leavesOut {
                XCTAssertLessThan(sighted.heads.count, all.heads.count / 2, name)
            } else {
                XCTAssertEqual(sighted.heads.count, all.heads.count, name)
            }
        }
        XCTAssertGreaterThan(pastTheBall, 0, "a ball as far as the far plane would have lost some")
    }

    /// The far plane is flat: the wide view's corners show trains farther
    /// from the eye than the plane is, which a ball that size would lose.
    func testTheCornersShowPastTheFarPlanesDistance() throws {
        let camera = camera(distance: 210, pitch: 90, heading: 0, lens: 75.6, viewport: (900, 390), shift: .init(x: -0.22, y: 0))
        let sight = try XCTUnwrap(Map3DTrains.Sight(eye: camera.eye, target: camera.target))
        let far = camera.depthRange.far, matrix = camera.viewProjection
        let ahead = (camera.target - camera.eye).normalized ?? .zero
        // Heading north: +x is to the right.
        let corner = camera.eye + ahead * (far * 0.95) + Map3DPoint(far * 1.9, 0, 0)
        XCTAssertGreaterThan((corner - camera.eye).length, far * 2)
        XCTAssertTrue(isSeen(corner.x, corner.y, corner.z, matrix), "in the picture")
        XCTAssertTrue(sight.mayShow(corner, length: 120))
        // As far straight ahead, to the side or behind: not.
        XCTAssertFalse(sight.mayShow(camera.eye + ahead * (far * 2.1), length: 120))
        XCTAssertFalse(sight.mayShow(camera.eye + Map3DPoint(far * 2.1, 0, 0), length: 120))
        XCTAssertFalse(sight.mayShow(camera.eye - ahead * (far * 2.1), length: 120))
        // A train just past the plane reaches back over it.
        XCTAssertTrue(sight.mayShow(camera.eye + ahead * (far + 119), length: 120))
        XCTAssertNil(Map3DTrains.Sight(eye: camera.eye, target: camera.eye), "no way to look")
    }

    /// The trains the camera moves to or turns after are always laid, as
    /// they are without the sight, however far off.
    func testTheTrainsTheCameraGoesToAreAlwaysLaid() throws {
        var places: [(x: Int64, y: Int64)] = []
        for index in 0..<6 as Range<Int64> { places.append((x: 1_000, y: 1_000 + index * 20_000)) }
        let world = try Self.world(sideMetres: 110_000, trainsAt: places)
        let trains = world.trains.map(\.id)
        let motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let scene = Map3DScene(world: world, focus: (x: 1_000 * Self.metre, y: 1_000 * Self.metre))
        let camera = Map3DCamera(distance: 200)
        let sight = try XCTUnwrap(Map3DTrains.Sight(eye: camera.eye, target: camera.target))
        func frame(sight: Map3DTrains.Sight?, ringed: TrainID? = nil, headlamp: TrainID? = nil, keeping: Set<TrainID> = []) -> Map3DTrains.Frame {
            Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: .standard, eye: camera.eye, ringed: ringed,
                              headlamp: headlamp, sight: sight, keeping: keeping)
        }
        XCTAssertEqual(frame(sight: sight).heads.map(\.train), [trains[0]], "only the one in sight")
        let kept = frame(sight: sight, ringed: trains[2], headlamp: trains[3], keeping: [trains[5]])
        XCTAssertEqual(kept.heads.map(\.train), [trains[0], trains[2], trains[3], trains[5]])
        let all = frame(sight: nil, ringed: trains[2], headlamp: trains[3])
        XCTAssertEqual(all.heads.count, trains.count, "no sight, every train")
        XCTAssertEqual(kept.heads, all.heads.filter { [trains[0], trains[2], trains[3], trains[5]].contains($0.train) })
    }

    /// The meshes have room for every car before the first is laid.
    func testAFramesMeshesHaveRoomForItsCars() throws {
        var places: [(x: Int64, y: Int64)] = []
        for index in 0..<20 as Range<Int64> { places.append((x: 1_000, y: 1_000 + index * 50)) }
        let world = try Self.world(sideMetres: 10_000, trainsAt: places)
        let frame = Map3DTrains.frame(TrainMotion(world: world, time: 0), progress: 1, heights: .init(world: world),
                                      in: Map3DScene(world: world), models: nil, eye: nil)
        XCTAssertEqual(frame.boxes.vertices.count, 20 * 6 * 40, "a body and a band a car")
        XCTAssertEqual(frame.boxes.indices.count, 20 * 6 * 60)
        XCTAssertEqual(frame.shadows.vertices.count, 20 * 6 * 8)
        XCTAssertEqual(frame.shadows.indices.count, 20 * 6 * 30)
        // Room asked for, not doubled into.
        XCTAssertLessThan(frame.boxes.vertices.capacity, 20 * 6 * 40 * 3 / 2)
        XCTAssertLessThan(frame.shadows.indices.capacity, 20 * 6 * 30 * 3 / 2)
    }

    /// The real timetables' trains (decision 339) round Taipei, seen from
    /// 9 km off: the same picture, fewer laid.
    func testTheRealTrainsPictureIsTheSame() throws {
        let latitude = 25.0478, longitude = 121.5170
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: latitude, longitude: longitude)
        let across = Int64(5_000 * WorldCoordinate.unitsPerMetre), x = Int64(at.x), y = Int64(at.y)
        let built = try LineBuilder.line(through: [PlanPoint(x: x - across, y: y + across / 2), PlanPoint(x: x, y: y + across / 3),
                                                   PlanPoint(x: x + across, y: y + across / 2)], in: world)
        let real = try XCTUnwrap(Map3DScene(world: built, focus: (at.x, at.y), railways: try XCTUnwrap(Map3DRealTrainsTests.railways)).realTrains)
        var inPicture = 0
        for heading: Float in [0, 1.5, 3, 4.5] {
            var camera = camera(distance: 210, pitch: 84, heading: heading, lens: 75.6, viewport: (900, 390))
            // Looking in from the edge of what is laid.
            camera.target = Map3DPoint(-4_000 * sinf(heading), 0, 4_000 * cosf(heading))
            let sight = try XCTUnwrap(Map3DTrains.Sight(eye: camera.eye, target: camera.target))
            func frame(_ sight: Map3DTrains.Sight?) -> Map3DTrains.Frame {
                var frame = Map3DTrains.Frame()
                real.add(to: &frame, second: 8 * 3_600, day: RealServiceDay(weekday: 3), dayBefore: RealServiceDay(weekday: 2), models: .standard,
                         eye: camera.eye, sight: sight)
                return frame
            }
            let all = frame(nil), sighted = frame(sight)
            assertSamePicture(all, sighted, camera, "real trains, heading \(heading)")
            print("SIGHT-1864: real trains, heading \(heading): \(sighted.passingTargets.count) of \(all.passingTargets.count) laid")
            inPicture += seen(all.shadows, camera.viewProjection).count
            XCTAssertLessThan(sighted.shadows.vertices.count, all.shadows.vertices.count)
        }
        XCTAssertGreaterThan(inPicture, 0, "some in the pictures")
    }
}
