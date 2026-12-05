@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1160 (SPEED-FEEL): at 1× a train runs at its real speed, and
/// the follow camera from behind, above behind and beside it comes nearer
/// through a wider lens the faster it runs, the train as large in the view,
/// so the ground between it and the eye streams past faster.
final class Map3DFollowSpeedFeelTests: XCTestCase {
    private let train = TrainID(rawValue: 7)
    /// A phone held on its side.
    private let viewport: (width: Float, height: Float) = (874, 402)

    /// A train running east at `speed` metres a second, `length` metres
    /// long, its cars' middle at (100, 2, −50).
    private func head(speed: Float, length: Float = 155) -> Map3DTrains.Head {
        let forward = Map3DPoint(1, 0, 0)
        let middle = Map3DPoint(100, 2, -50)
        let nose = middle + forward * (length / 2)
        var head = Map3DTrains.Head(train: train, point: nose + Map3DPoint(0, Map3DTrains.carHeight + Map3DTrains.headClearance, 0),
                                    forward: forward, nose: nose)
        head.middle = middle
        head.length = length
        head.speed = speed
        return head
    }

    private func camera(_ view: Map3DFollow.View, speed: Float, scale: Float = 1, reduceMotion: Bool = false) -> Map3DCamera {
        var follow = Map3DFollow(train: train, view: view)
        follow.scale = scale
        return follow.camera(following: head(speed: speed), from: Map3DCamera(heading: .pi / 2, viewport: viewport),
                             elapsed: 0, turnsAtOnce: true, reduceMotion: reduceMotion)
    }

    func testTheWideningRunsSmoothlyFromEighteenToAHundredAndEightKilometresAnHour() {
        XCTAssertEqual(Map3DFollow.speedFeelStart, 5)
        XCTAssertEqual(Map3DFollow.speedFeelFull, 30)
        for speed: Float in [-3, 0, 3, Map3DFollow.speedFeelStart] {
            XCTAssertEqual(Map3DFollow.speedFeel(speed: speed, most: 1.6), 1, "at \(speed) m/s, as before")
        }
        XCTAssertEqual(Map3DFollow.speedFeel(speed: .nan, most: 1.6), 1)
        XCTAssertEqual(Map3DFollow.speedFeel(speed: Map3DFollow.speedFeelFull, most: 1.6), 1.6, accuracy: 1e-6)
        XCTAssertEqual(Map3DFollow.speedFeel(speed: 300, most: 1.6), 1.6, accuracy: 1e-6, "an aircraft's speed is held at the most")
        let speeds: [Float] = stride(from: 0, through: 80, by: 2).map { $0 }
        let feels = speeds.map { Map3DFollow.speedFeel(speed: $0, most: 1.6) }
        for (a, b) in zip(feels, feels.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b, a)
            XCTAssertLessThan(b - a, 0.08, "no jump between two speeds 2 m/s apart")
        }
        XCTAssertEqual(Map3DFollow.widened(30 * .pi / 180, by: 1) * 180 / .pi, 30, accuracy: 1e-4)
        XCTAssertEqual(Map3DFollow.widened(30 * .pi / 180, by: Map3DFollow.speedFeelBehind) * 180 / .pi, 56.4, accuracy: 0.1)
        XCTAssertEqual(Map3DFollow.widened(58 * .pi / 180, by: Map3DFollow.speedFeelSide) * 180 / .pi, 75.6, accuracy: 0.1)
    }

    /// Decision 1178: an ordinary train at 110 km/h has all of it (decision
    /// 1160 gave it a quarter: 1.16 of 1.6 from behind, 1.07 beside), and one
    /// at 60 km/h more than a third.
    func testAnOrdinaryTrainAtAHundredAndTenKilometresAnHourHasAllOfIt() {
        let ordinary: Float = 110 / 3.6
        XCTAssertEqual(Map3DFollow.speedFeel(speed: ordinary, most: Map3DFollow.speedFeelBehind), 2, accuracy: 1e-6)
        XCTAssertEqual(Map3DFollow.speedFeel(speed: ordinary, most: Map3DFollow.speedFeelSide), 1.4, accuracy: 1e-6)
        XCTAssertGreaterThan(Map3DFollow.speedFeel(speed: 60 / 3.6, most: Map3DFollow.speedFeelBehind), 1.4)
        let still = camera(.side, speed: ordinary, reduceMotion: true), fast = camera(.side, speed: ordinary)
        XCTAssertLessThan(fast.distance, still.distance * 0.72)
    }

    /// A train standing in a station, and one under 36 km/h, are seen as
    /// before in every view: from as far, through the same lens (the lead
    /// of decision 1096 still moves with the speed).
    func testAStandingTrainIsSeenAsBefore() {
        for view in [Map3DFollow.View.back, .aboveBack, .side] {
            XCTAssertEqual(camera(view, speed: 0), camera(view, speed: 0, reduceMotion: true), "\(view)")
            assertSameLook(camera(view, speed: Map3DFollow.speedFeelStart), camera(view, speed: Map3DFollow.speedFeelStart, reduceMotion: true),
                           "\(view)")
        }
    }

    private func assertSameLook(_ a: Map3DCamera, _ b: Map3DCamera, _ message: String, line: UInt = #line) {
        XCTAssertEqual(a.distance, b.distance, accuracy: 1e-4, message, line: line)
        XCTAssertEqual(a.fieldOfViewTall, b.fieldOfViewTall, accuracy: 1e-6, message, line: line)
        XCTAssertEqual((a.eye - b.eye).length, 0, accuracy: 1e-3, message, line: line)
    }

    /// The owner's case: the Kyushu Shinkansen at 190 km/h (53 m/s).
    func testFromBehindAtSpeedTheCameraComesNearerThroughAWiderLensAndTheFrontStaysPut() throws {
        for view in [Map3DFollow.View.back, .aboveBack] {
            let still = camera(view, speed: 53, reduceMotion: true)
            let fast = camera(view, speed: 53)
            // No nearer than the map's nearest.
            let widen = min(Map3DFollow.speedFeel(speed: 53, most: Map3DFollow.speedFeelBehind), still.distance / Map3DCamera.nearest)
            XCTAssertGreaterThan(widen, 1.4)
            XCTAssertGreaterThanOrEqual(fast.distance, Map3DCamera.nearest - 0.001)
            XCTAssertEqual(fast.distance, still.distance / widen, accuracy: 0.01, "\(view): nearer")
            XCTAssertEqual(tanf(fast.fieldOfViewTall / 2), tanf(still.fieldOfViewTall / 2) * widen, accuracy: 1e-4, "\(view): wider")
            // The front, with its lead ahead (decision 1096), sits where it
            // did, and a car's width across it is as wide in the view.
            let lead = Map3DFollow.leadingHeadroom(speed: 53, headingDelta: 0, distance: still.distance, tilt: view.tilt, viewport: viewport)
            XCTAssertGreaterThan(lead, 0)
            let nose = head(speed: 53).pose.rail + Map3DPoint(lead, 0, 0)
            let across = Map3DPoint(0, 0, Map3DTrains.carWidth)
            let a = try XCTUnwrap(still.viewProjection.project(nose)), b = try XCTUnwrap(fast.viewProjection.project(nose))
            XCTAssertEqual(a.x, b.x, accuracy: 0.01, "\(view)")
            XCTAssertEqual(a.y, b.y, accuracy: 0.01, "\(view)")
            let wideStill = try XCTUnwrap(still.viewProjection.project(nose + across)).x - a.x
            let wideFast = try XCTUnwrap(fast.viewProjection.project(nose + across)).x - b.x
            XCTAssertEqual(wideFast / wideStill, 1, accuracy: 0.03, "\(view): the train as large")
            // The ground under the bottom of the view is nearer, so it
            // streams past faster.
            XCTAssertLessThan(fast.eye.y - nose.y, still.eye.y - nose.y, "\(view)")
        }
    }

    func testBesideTheTrainAtSpeedTheEyeComesNearerAndStillLooksAtTheMiddle() throws {
        let still = camera(.side, speed: 53, reduceMotion: true)
        let fast = camera(.side, speed: 53)
        let widen = Map3DFollow.speedFeel(speed: 53, most: Map3DFollow.speedFeelSide)
        let middle = try XCTUnwrap(head(speed: 53).middle) + Map3DPoint(0, Map3DTrains.carHeight / 2, 0)
        XCTAssertEqual((fast.eye - middle).length, (still.eye - middle).length / widen, accuracy: 0.05)
        XCTAssertEqual(tanf(fast.fieldOfViewTall / 2), tanf(Map3DFollow.watchLens / 2) * widen, accuracy: 1e-4)
        let look = try XCTUnwrap((fast.target - fast.eye).normalized), toMiddle = try XCTUnwrap((middle - fast.eye).normalized)
        XCTAssertEqual(look.dot(toMiddle), 1, accuracy: 0.0001, "looking at the middle of the cars")
    }

    /// Pinched in as near as the map's nearest, the camera comes no nearer
    /// and the lens stays as it was.
    func testPinchedToTheNearestNothingChanges() {
        let still = camera(.back, speed: 53, scale: Map3DFollow.scales.lowerBound, reduceMotion: true)
        let fast = camera(.back, speed: 53, scale: Map3DFollow.scales.lowerBound)
        XCTAssertGreaterThanOrEqual(fast.distance, Map3DCamera.nearest - 0.001)
        XCTAssertEqual(fast, still)
    }

    /// Decision 1160: with Reduce Motion the camera does not move with the
    /// speed.
    func testReduceMotionKeepsTheCameraAsBefore() {
        for view in [Map3DFollow.View.back, .aboveBack, .side] {
            let still = camera(view, speed: 0, reduceMotion: true), fast = camera(view, speed: 70, reduceMotion: true)
            XCTAssertEqual(fast.distance, still.distance, accuracy: 1e-4, "\(view)")
            XCTAssertEqual(fast.fieldOfViewTall, still.fieldOfViewTall, accuracy: 1e-6, "\(view)")
        }
    }
}
