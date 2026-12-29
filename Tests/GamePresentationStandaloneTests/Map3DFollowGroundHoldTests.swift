import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2421: the following camera held over the hills and the water and
/// under the road of a double-deck bridge, never against the tunnel guard
/// (decision 1233); and half the track's lean in the cab and out of the
/// windows.
final class Map3DFollowGroundHoldTests: XCTestCase {
    private typealias Hold = Map3DFollowGroundHold
    private let train = TrainID(rawValue: 7)
    private let outside: [Map3DFollow.View] = [.back, .aboveBack, .side]
    private static let portrait: (width: Float, height: Float) = (390, 844), landscape: (width: Float, height: Float) = (844, 390)

    private func pose(x: Float = 0, y: Float = 10, z: Float = 0, heading: Float = .pi / 2, speed: Float = 30, inTunnel: Bool = false,
                      ground: Float? = nil) -> Map3DFollow.Pose {
        let forward = Map3DPoint(sinf(heading), 0, -cosf(heading)), rail = Map3DPoint(x, y, z)
        return Map3DFollow.Pose(forward: forward, nose: rail, rail: rail, middle: rail - forward * 60, length: 120, ground: ground,
                                inTunnel: inTunnel, speed: speed)
    }

    private func start(_ follow: Map3DFollow, _ pose: Map3DFollow.Pose, viewport: (width: Float, height: Float) = portrait) -> Map3DCamera {
        follow.camera(following: pose, from: Map3DCamera(viewport: viewport), elapsed: 0, turnsAtOnce: true)
    }

    /// The frames of a follow, as `Map3DMetalView` moves its camera, each
    /// one held: the camera it would have drawn and the one it draws.
    private func run(_ follow: Map3DFollow, _ poses: [Map3DFollow.Pose], frame: Double = 1 / 60, viewport: (width: Float, height: Float) = portrait,
                     openings: [Map3DPoint] = [], decks: [Map3DUpperDeck] = [], reduceMotion: Bool = false,
                     over ground: @escaping Hold.Ground) -> [(free: Map3DCamera, held: Map3DCamera)] {
        var hold = Hold(), camera = start(follow, poses[0], viewport: viewport), open: Map3DCamera?, enclosure: Float?
        return poses.enumerated().map { index, pose in
            let wanted = follow.guardsTunnels ? Map3DFollow.enclosure(head: pose, openings: openings) : 0
            let elapsed = index == 0 ? 0 : frame
            let share = Map3DFollow.enclosure(enclosure, toward: wanted, elapsed: elapsed)
            var from = camera
            if let open, let enclosure, enclosure > 0 { from = open }
            let next = follow.camera(following: pose, from: from, elapsed: elapsed, turnsAtOnce: index == 0, reduceMotion: reduceMotion)
            open = next
            enclosure = share
            let free = follow.guarded(next, head: pose, enclosure: share)
            camera = hold.held(free, following: follow, pose: pose, at: 100 + Double(index) * frame, openings: openings, decks: decks,
                               reduceMotion: reduceMotion, over: ground)
            return (free, camera)
        }
    }

    // MARK: The ground

    /// On level ground, a viaduct or far off, nothing is done: the very same
    /// camera, whatever the view, the heading, the speed and the pinch.
    func testOverLevelGroundTheCameraIsTheSame() {
        for view in outside {
            for step in 0..<24 {
                var follow = Map3DFollow(train: train, view: view)
                follow.scale = [1, 0.7, 2][step % 3]
                let at = pose(x: Float(step) * 90, y: 10, heading: Float(step) * 0.26 - 3, speed: Float(step) * 4)
                for port in [Self.portrait, Self.landscape] {
                    for frame in run(follow, Array(repeating: at, count: 3), viewport: port, over: { _, _ in (4, nil) }) {
                        XCTAssertEqual(frame.free, frame.held, "\(view) \(step)")
                    }
                }
            }
        }
    }

    /// Beside and behind a train on a hillside the eye was in the hill; now
    /// it stands 3.3 m over it, and looks at the same place, the same way
    /// round, through the same lens.
    func testTheEyeIsLiftedOutOfTheHill() throws {
        // A slope climbing to the train's left (−z), where the view from
        // beside stands, and behind it (−x).
        let hill: Hold.Ground = { x, z in (max(0, -z) * 1.2 + max(0, -x) * 0.5 + 5, nil) }
        for view in outside {
            for port in [Self.portrait, Self.landscape] {
                let frames = run(Map3DFollow(train: train, view: view), Array(repeating: pose(speed: 0), count: 240), viewport: port, over: hill)
                let (free, held) = try XCTUnwrap(frames.last)
                let ground = hill(free.eye.x, free.eye.z).land
                if view != .aboveBack { XCTAssertLessThan(free.eye.y, ground, "\(view): in the hill as it was") }
                XCTAssertGreaterThanOrEqual(held.eye.y, min(ground + 3.3, max(free.eye.y, ground)) - 0.02)
                for frame in frames {
                    let floor = hill(frame.held.eye.x, frame.held.eye.z).land
                    XCTAssertGreaterThanOrEqual(frame.held.eye.y, floor + 3.3 - Hold.slack - 0.01, "\(view): never in it on the way")
                    XCTAssertEqual(frame.held.heading, frame.free.heading)
                    XCTAssertEqual(frame.held.roll, frame.free.roll)
                    XCTAssertEqual(frame.held.lens, frame.free.lens)
                    XCTAssertEqual(frame.held.eye.x, frame.free.eye.x, accuracy: 0.01)
                    XCTAssertEqual(frame.held.eye.z, frame.free.eye.z, accuracy: 0.01)
                    let look = (frame.free.target - frame.held.eye).normalized!, way = (frame.held.target - frame.held.eye).normalized!
                    XCTAssertGreaterThan(look.dot(way), 0.99999, "still at the same place")
                }
            }
        }
    }

    /// Over a sea or a lake the water is the ground, the bed under it not.
    func testTheEyeStaysOverTheWater() {
        XCTAssertEqual(Hold.lift(of: 1, land: -8, water: 2), 4.3, accuracy: 0.001)
        XCTAssertEqual(Hold.lift(of: 1, land: -8, water: nil), 0)
        XCTAssertEqual(Hold.lift(of: 5.3, land: -8, water: 2), 0)
        XCTAssertEqual(Hold.lift(of: .nan, land: 0, water: nil), 0)
        // A boat's low view, the water raised to it (a lake in the hills).
        let boat = Map3DFollow(ferry: FerryBoatID(route: FerryRouteID(rawValue: 1), number: 1), view: .side)
        let frames = run(boat, Array(repeating: pose(y: 2, speed: 5), count: 60), over: { _, _ in (-6, 60) })
        XCTAssertLessThan(frames[59].free.eye.y, 60)
        XCTAssertEqual(frames[59].held.eye.y, 63.3, accuracy: 0.05)
    }

    /// Running along broken country at 300 km/h the eye goes over it without
    /// a jump: no frame moves it more than the ground itself does.
    func testTheEyeDoesNotJumpOverBrokenCountry() {
        // The 64 m grid's corners, straight between them.
        let corner: (Int) -> Float = { [0, 18, 6, 40, 34, 52, 8, 0][(($0 % 8) + 8) % 8] }
        let country: Hold.Ground = { x, _ in
            let place = x / 64, low = place.rounded(.down)
            return (corner(Int(low)) + (corner(Int(low) + 1) - corner(Int(low))) * (place - low), nil)
        }
        let poses = (0..<600).map { pose(x: Float($0) * 1.4, speed: 84) }
        for view in outside {
            let frames = run(Map3DFollow(train: train, view: view), poses, viewport: Self.landscape, over: country)
            for (a, b) in zip(frames, frames.dropFirst()) {
                let ground = abs(country(b.held.eye.x, b.held.eye.z).land - country(a.held.eye.x, a.held.eye.z).land)
                XCTAssertLessThanOrEqual(abs(b.held.eye.y - a.held.eye.y), ground + 0.45, "\(view)")
            }
        }
    }

    // MARK: The tunnels

    /// In a tunnel the eye is in its bore, under the hill on purpose: the
    /// very same camera, however high the hill.
    func testInATunnelNothingIsDone() {
        for view in outside {
            let frames = run(Map3DFollow(train: train, view: view), (0..<120).map { pose(x: Float($0), inTunnel: true, ground: 90) }, over: { _, _ in (90, nil) })
            for frame in frames { XCTAssertEqual(frame.free, frame.held, "\(view)") }
        }
        XCTAssertEqual(Hold.openShare(enclosure: 1), 0)
        XCTAssertEqual(Hold.openShare(enclosure: 0), 1)
    }

    /// Through a hill and out again, frame by frame: in the bore the guard's
    /// camera untouched, no jump at either portal, and never in the hill
    /// once the guard has let go.
    func testBothPortalsArePassedWithoutAJump() {
        // Portals at x 0 and 600; the hill rises steeply over them, 80 m.
        let openings = [Map3DPoint(0, 10, 0), Map3DPoint(600, 10, 0)]
        let hill: Hold.Ground = { x, _ in (x < 0 || x > 600 ? 9 : 9 + min(min(x, 600 - x) * 0.8, 80), nil) }
        for speed in [Float(20), 45, 83] {
            let step = speed / 60
            let poses = (0..<Int(1_500 / step)).map { index -> Map3DFollow.Pose in
                let x = -400 + Float(index) * step
                return pose(x: x, speed: speed, inTunnel: x >= 0 && x <= 600, ground: x >= 0 && x <= 600 ? hill(x, 0).land : nil)
            }
            for view in outside {
                for port in [Self.portrait, Self.landscape] {
                    let frames = run(Map3DFollow(train: train, view: view), poses, viewport: port, openings: openings, over: hill)
                    var lifted = false
                    for index in frames.indices {
                        let frame = frames[index], share = Map3DFollow.enclosure(head: poses[index], openings: openings)
                        if share == 1 { XCTAssertEqual(frame.held.eye.y, frame.free.eye.y, accuracy: 0.001, "\(view) \(speed) in the bore") }
                        if share < 0.5 {
                            XCTAssertGreaterThan(frame.held.eye.y, hill(frame.held.eye.x, frame.held.eye.z).land + 2.6, "\(view) \(speed) in the hill")
                        }
                        lifted = lifted || frame.held != frame.free
                        guard index > 0 else { continue }
                        let before = frames[index - 1]
                        // The hold itself moves the eye in a frame no more
                        // than the slope is steep where the guard's own
                        // camera goes, and ``Hold/slack``.
                        let moved = abs((frame.held.eye.y - frame.free.eye.y) - (before.held.eye.y - before.free.eye.y))
                        XCTAssertLessThan(moved, max(0.8, (frame.free.eye - before.free.eye).length * 0.8 + 0.6), "\(view) \(speed) at \(poses[index].rail.x)")
                    }
                    // Close in, or at 300 km/h, it is out past the portal before the guard lets go.
                    if view == .back, speed < 80, port == Self.portrait { XCTAssertTrue(lifted, "over the hill it came out of") }
                }
            }
        }
    }

    // MARK: The app

    /// The app holds each followed camera with the pose the same frame moved
    /// it by: noted as the view asks for it, read once and forgotten.
    func testTheAppHoldsTheFollowedCameraEveryFrame() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let app = try String(contentsOf: folder.appendingPathComponent("Map3DViewRepresentable.swift"), encoding: .utf8)
        for pose in ["busPose", "cabinPose", "ferryPose", "aircraftPose", "realTrainPose"] {
            XCTAssertTrue(app.contains("view.\(pose) = { [weak coordinator] id in Self.noted(feed.\(pose)(id, in: scene), by: coordinator) }"), pose)
        }
        XCTAssertTrue(app.contains("coordinator?.noteTrain(in: frame.heads)"))
        XCTAssertTrue(app.contains("coordinator.upperDecks = scene.upperDecks(in: world)"))
        XCTAssertTrue(app.contains("let pose = followedPose\n            followedPose = nil"))
        XCTAssertTrue(app.contains("held = followHold.held(camera, following: following, pose: pose, at: time, in: scene, of: world, decks: upperDecks,"))
        let metal = try String(contentsOf: folder.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        let trains = try XCTUnwrap(metal.range(of: "var frame = trains?(camera.eye")), moves = try XCTUnwrap(metal.range(of: "moveCamera(heads: frame?.heads ?? [], at: start)"))
        let asks = try XCTUnwrap(metal.range(of: "onCamera?(camera, start)"))
        XCTAssertLessThan(trains.lowerBound, moves.lowerBound)
        XCTAssertLessThan(moves.lowerBound, asks.lowerBound)
    }

    // MARK: Which cameras

    /// The cab, a window, a platform, a vehicle's own camera and a follow
    /// with nothing found are left as they are; another view starts afresh.
    func testOnlyTheViewsFromOutsideAreHeld() {
        let deep: Hold.Ground = { _, _ in (500, nil) }
        var station = Map3DFollow(train: train, view: .station)
        XCTAssertTrue(Hold.holds(station))
        station.lookout = .init(station: StationID(rawValue: 1), eye: Map3DPoint(20, 12, 5))
        for follow in [Map3DFollow(train: train, view: .cab), Map3DFollow(train: train, view: .window), station] {
            let camera = start(follow, pose())
            var hold = Hold()
            XCTAssertEqual(hold.held(camera, following: follow, pose: pose(), at: 1, openings: [], reduceMotion: false, over: deep), camera)
            XCTAssertEqual(hold, Hold())
        }
        let follow = Map3DFollow(train: train), camera = start(follow, pose())
        var hold = Hold()
        XCTAssertNotEqual(hold.held(camera, following: follow, pose: pose(), at: 1, openings: [], reduceMotion: false, over: deep), camera)
        XCTAssertEqual(hold.held(camera, following: follow, pose: nil, at: 2, openings: [], reduceMotion: false, over: deep), camera)
        XCTAssertEqual(hold, Hold(), "forgotten with nothing found")
        XCTAssertEqual(hold.held(camera, following: nil, pose: pose(), at: 3, openings: [], reduceMotion: false, over: deep), camera)
        XCTAssertEqual(hold.held(camera, following: follow, pose: pose(), at: 4, openings: [], reduceMotion: false, over: nil), camera)
        var rigged = pose()
        rigged.rig = .init(anchor: .zero, offset: Map3DPoint(0, 5, 5), heading: 0, lookDown: 0, lens: 1, zooms: false)
        XCTAssertEqual(hold.held(camera, following: follow, pose: rigged, at: 5, openings: [], reduceMotion: false, over: deep), camera)
    }

    /// The held camera is the next frame's start (`Map3DMetalView` reads its
    /// heading back): a train turning over a hill is followed round just as
    /// one over level ground.
    func testTheHeadingDoesNotDrift() {
        let poses = (0..<600).map { pose(heading: Float($0) * 0.004, speed: 20) }
        for view in outside {
            let follow = Map3DFollow(train: train, view: view)
            let hill = run(follow, poses, over: { _, _ in (120, nil) }), level = run(follow, poses, over: { _, _ in (0, nil) })
            for (a, b) in zip(hill, level) { XCTAssertEqual(Map3DCamera.turnFromNorth(a.held.heading - b.held.heading), 0, accuracy: 0.0005, "\(view)") }
        }
    }

    // MARK: Under the road

    /// A straight double-deck bridge 2 km long, as Sky Gate Bridge R.
    private let deck = Map3DUpperDeck.skyGate([Map3DPoint(0, 0, 0), Map3DPoint(1_000, 0, 0), Map3DPoint(2_000, 0, 0)])

    /// How high the railway to it is, as the game lays it.
    private func rails(_ x: Float) -> Float { 10 + min(max(-x, 0), 400) * 0.011 }

    /// Behind a train on the lower deck the eye is under the road, down
    /// before the bridge and up again past it, both ways, without a jump.
    func testBehindTheTrainTheEyeGoesUnderTheRoad() throws {
        for (heading, way) in [(Float.pi / 2, Float(1)), (-.pi / 2, -1)] {
            for port in [Self.portrait, Self.landscape] {
                let poses = (0..<6_000).map { index -> Map3DFollow.Pose in
                    let along = -900 + Float(index) * 0.65, x = way > 0 ? along : 2_000 - along
                    return pose(x: x, y: rails(x), z: 2.5, heading: heading, speed: 39)
                }
                let frames = run(Map3DFollow(train: train), poses, viewport: port, decks: [deck], over: { _, _ in (0, 0) })
                XCTAssertEqual(frames[0].held, frames[0].free, "far before it")
                XCTAssertEqual(try XCTUnwrap(frames.last).held, try XCTUnwrap(frames.last).free, "far past it")
                for (frame, before) in zip(frames.dropFirst(), frames) {
                    XCTAssertLessThan(abs(frame.held.eye.y - before.held.eye.y), 0.6)
                    guard (0...2_000).contains(frame.held.eye.x) else { continue }
                    XCTAssertEqual(frame.held.eye.y, 16.7, accuracy: 0.03, "1.8 m under the soffit at \(frame.held.eye.x)")
                    XCTAssertLessThan(frame.held.target.y, 16.7, "looking down at the train")
                }
            }
        }
    }

    /// From beside, from the road, from a boat under it and drawn far back
    /// the camera is as it was.
    func testNothingElseGoesUnderTheRoad() {
        let sea: Hold.Ground = { _, _ in (0, 0) }
        let middle = pose(x: 1_000, z: 2.5), road = pose(x: 1_000, y: 23, z: 2.5), boat = pose(x: 1_000, y: 0.5, z: 2.5)
        var far = Map3DFollow(train: train)
        far.scale = 4
        far.view = .aboveBack
        let ferry = Map3DFollow(ferry: FerryBoatID(route: FerryRouteID(rawValue: 1), number: 1), view: .aboveBack)
        for (follow, at) in [(Map3DFollow(train: train, view: .side), middle), (Map3DFollow(train: train), road), (ferry, boat), (far, pose(x: 1_000, z: 2.5, speed: 0))] {
            for frame in run(follow, Array(repeating: at, count: 30), decks: [deck], over: sea) { XCTAssertEqual(frame.free, frame.held) }
        }
        let known = run(Map3DFollow(train: train), Array(repeating: middle, count: 120), decks: [deck], over: sea)
        XCTAssertLessThan(known[119].held.eye.y, 17)
        let still = run(Map3DFollow(train: train), [middle, middle], decks: [deck], reduceMotion: true, over: sea)
        XCTAssertEqual(still[0].held.eye.y, 16.7, accuracy: 0.02, "at once with Reduce Motion")
    }

    // MARK: The track's lean

    /// Half the track's lean, or the speed's where that is more, never both;
    /// a track leaning to the left lowers the picture's left side.
    func testTheCabTakesHalfTheLeanOrTheSpeeds() {
        let left = Map3DTrackCant.pose(signedCantMm: 105, profile: .tra), right = Map3DTrackCant.pose(signedCantMm: -105, profile: .tra)
        let most = Map3DTrackCant.pose(signedCantMm: 180, profile: .thsr)
        XCTAssertEqual(Map3DFollow.cantShare, 0.5)
        XCTAssertEqual(Map3DFollow.cabLean(curve: 0, cant: left), -Float(left.rollRadians) / 2)
        XCTAssertEqual(Map3DFollow.cabLean(curve: 0, cant: right), -Map3DFollow.cabLean(curve: 0, cant: left))
        XCTAssertEqual(Map3DFollow.cabLean(curve: 0.03, cant: nil), 0.03)
        XCTAssertEqual(Map3DFollow.cabLean(curve: Map3DFollow.maxCurveLean, cant: Map3DTrackCant.pose(signedCantMm: 20, profile: .tra)), Map3DFollow.maxCurveLean)
        XCTAssertEqual(abs(Map3DFollow.cabLean(curve: Map3DFollow.maxCurveLean, cant: most)), abs(Float(most.rollRadians)) / 2, "not the two together")
        XCTAssertLessThan(abs(Float(most.rollRadians)) / 2, Map3DFollow.mostCabLean)

        // Through the camera: a curve to the right (+), its track leaning to
        // the right, banks the view as the speed does, only more.
        for (cant, curvature) in [(-180.0, Float(0.0002)), (180.0, -0.0002)] {
            var at = pose(speed: 80)
            at.curvature = curvature
            let bare = start(Map3DFollow(train: train, view: .cab), at)
            at.cars = [.init(front: at.nose, back: at.nose - at.forward * 20, lean: Map3DTrackCant.pose(signedCantMm: cant, profile: .thsr))]
            let banked = start(Map3DFollow(train: train, view: .cab), at)
            XCTAssertGreaterThan(banked.roll * curvature, 0)
            XCTAssertGreaterThan(bare.roll * curvature, 0)
            XCTAssertEqual(abs(banked.roll), abs(Float(most.rollRadians)) / 2, accuracy: 1e-5)
            let still = Map3DFollow(train: train, view: .cab).camera(following: at, from: banked, elapsed: 1 / 60, reduceMotion: true)
            XCTAssertEqual(still.roll, 0, "none with Reduce Motion")
        }
    }

    /// Out of a window the horizon stays level: on the inside of the curve
    /// half the lean more of the ground, on the outside of the sky.
    func testTheWindowsLookUpAndDownWithTheLean() {
        let lean = Map3DTrackCant.pose(signedCantMm: 105, profile: .tra), half = Float(lean.rollRadians) / 2
        XCTAssertGreaterThan(half, 0.04)
        var at = pose()
        let level = start(Map3DFollow(train: train, view: .window), at)
        at.cars = [.init(front: at.nose, back: at.nose - at.forward * 20, lean: lean)]
        for side in Map3DFollow.WindowSide.allCases {
            var follow = Map3DFollow(train: train, view: .window)
            follow.windowSide = side
            let camera = start(follow, at)
            XCTAssertEqual(camera.tilt, level.tilt - (side == .left ? half : -half), accuracy: 1e-5, "\(side)")
            XCTAssertEqual(camera.roll, 0)
            let still = follow.camera(following: at, from: camera, elapsed: 1 / 60, reduceMotion: true)
            XCTAssertEqual(still.tilt, level.tilt, "none with Reduce Motion")
        }
        XCTAssertEqual(Map3DFollow.cantLookDown(nil, toLeft: true, reduceMotion: false), 0)
    }
}
