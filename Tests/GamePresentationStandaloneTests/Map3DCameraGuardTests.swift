import GameCore
import GamePresentation
import XCTest

/// Decision 1233: the follow camera kept out of the hill at a tunnel
/// (`Map3DFollow`'s guard), a long `Map3DFlight` flown in two stages, and
/// the view counted from the eye (`Map3DCamera.Relative`) steady 300 km
/// from the map's origin.
final class Map3DCameraGuardTests: XCTestCase {
    private let train = TrainID(rawValue: 7)
    private let viewport: (width: Float, height: Float) = (844, 390)

    /// A train running north (−z) at `z`, the rails at height 20.
    private func pose(z: Float, inTunnel: Bool = false, ground: Float? = nil, speed: Float = 30, curvature: Float? = 0) -> Map3DFollow.Pose {
        let rail = Map3DPoint(100, 20, z)
        return Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: rail + Map3DPoint(0, 0, -4), rail: rail,
                                middle: rail + Map3DPoint(0, 0, 60), length: 120, ground: ground, inTunnel: inTunnel,
                                speed: speed, curvature: curvature)
    }

    /// Where `point` stands from `head`'s front: behind it along the
    /// track, left of the middle line and over the rails.
    private func place(_ point: Map3DPoint, from head: Map3DFollow.Pose) -> (back: Float, left: Float, up: Float) {
        let off = point - head.rail
        let forward = head.forward, left = Map3DPoint(forward.z, 0, -forward.x)
        return (-(off.x * forward.x + off.z * forward.z), off.x * left.x + off.z * left.z, off.y)
    }

    // MARK: - The tunnel guard

    func testTheShareIsNoneInTheOpenAndWholeInATunnel() {
        let portal = Map3DPoint(100, 20, -500)
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: 0), openings: [portal]), 0, "500 m before a portal")
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: 0), openings: []), 0)
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -600, inTunnel: true), openings: []), 1, "in a tunnel, whatever the portals")
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -480), openings: [Map3DPoint(100, 40, -500)]), 0, "a tunnel 20 m over the rails is another's")
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -480), openings: [Map3DPoint(140, 20, -500)]), 0, "a portal 40 m to the side is another line's")
        XCTAssertGreaterThan(Map3DFollow.enclosure(head: pose(z: -480), openings: [Map3DPoint(104, 20, -500)]), 0.4, "the next track's bore shares the wall")
    }

    /// Coming up to a portal the share rises from 0 to 1 without a step,
    /// is 1 as the front reaches it, and a faster train starts sooner.
    func testTheShareRisesSmoothlyBeforeAPortal() {
        let portal = Map3DPoint(100, 20, -500)
        var last: Float = 0
        var z: Float = -400
        while z >= -500 {
            let share = Map3DFollow.enclosure(head: pose(z: z), openings: [portal])
            XCTAssertGreaterThanOrEqual(share, last - 1e-5, "never back out on the way in")
            XCTAssertLessThan(share - last, 0.03, "no step: at most 3 % in a quarter metre")
            last = share
            z -= 0.25
        }
        XCTAssertEqual(last, 1, accuracy: 1e-4, "in as the front reaches the portal")
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -450), openings: [portal]), 0, "30 m/s: from 45 m (1.5 s) out")
        XCTAssertGreaterThan(Map3DFollow.enclosure(head: pose(z: -450, speed: 80), openings: [portal]), 0.3, "80 m/s: from 120 m out")
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -459.9, speed: 0), openings: [portal]), 0, accuracy: 1e-3, "standing: from 40 m out")
    }

    /// Past a portal the share holds until the eye, which trails the
    /// front, is out too, then falls without a step.
    func testTheShareHoldsThenFallsSmoothlyPastAPortal() {
        let portal = Map3DPoint(100, 20, -500)
        let held = Map3DFollow.corridorTrail.upperBound + Map3DFollow.enclosureHold
        XCTAssertEqual(Map3DFollow.enclosure(head: pose(z: -500 - held + 0.5), openings: [portal]), 1, "the eye is still in the bore")
        var last: Float = 1
        var z: Float = -500
        while z >= -600 {
            let share = Map3DFollow.enclosure(head: pose(z: z), openings: [portal])
            XCTAssertLessThanOrEqual(share, last + 1e-5, "never back in on the way out")
            XCTAssertLessThan(last - share, 0.03)
            last = share
            z -= 0.25
        }
        XCTAssertEqual(last, 0, "out 100 m past it")
    }

    func testTheShareMovesNoFasterThanItsSeconds() {
        XCTAssertEqual(Map3DFollow.enclosure(nil, toward: 1, elapsed: 1.0 / 60), 1, "the first frame of a follow: there")
        XCTAssertEqual(Map3DFollow.enclosure(0, toward: 1, elapsed: 0), 1, "no time gone: there")
        let step = Map3DFollow.enclosure(0, toward: 1, elapsed: 1.0 / 60)
        XCTAssertEqual(step, 1 / (60 * Map3DFollow.enclosureSeconds), accuracy: 1e-5)
        XCTAssertEqual(Map3DFollow.enclosure(1, toward: 0, elapsed: 1.0 / 60), 1 - step, accuracy: 1e-5)
        XCTAssertEqual(Map3DFollow.enclosure(0.5, toward: 0.505, elapsed: 1.0 / 60), 0.505, accuracy: 1e-6, "a small move is not held back")
        XCTAssertEqual(Map3DFollow.enclosure(0.2, toward: .nan, elapsed: 1.0 / 60), 0.2 - step, accuracy: 1e-5)
        var share: Float = 0
        for _ in 0..<60 { share = Map3DFollow.enclosure(share, toward: 1, elapsed: 1.0 / 60) }
        XCTAssertEqual(share, 1, "and it arrives")
    }

    /// Any eye is brought within the corridor: behind the front over the
    /// leading car, on the middle line, over the roof and under the wire.
    func testAnyEyeIsBroughtIntoTheCorridor() {
        let head = pose(z: -700, inTunnel: true, ground: 120)
        let eyes = [Map3DPoint(100, 140, -400), Map3DPoint(400, 60, -700), Map3DPoint(-300, 21, -690), Map3DPoint(100, 500, -900),
                    Map3DPoint(100.2, 24.55, -690)]
        for eye in eyes {
            let at = place(Map3DFollow.corridorPoint(nearest: eye, head: head), from: head)
            XCTAssertTrue(Map3DFollow.corridorTrail.contains(at.back), "\(eye): \(at.back) m behind the front")
            XCTAssertLessThanOrEqual(abs(at.left), Map3DFollow.corridorHalfWidth + 1e-3)
            XCTAssertGreaterThanOrEqual(at.up, Map3DTrains.carHeight + Map3DFollow.corridorRoofClearance - 1e-3, "over the roof")
            XCTAssertLessThanOrEqual(at.up, Map3DFollow.corridorTop + 1e-3, "under the wire")
        }
        XCTAssertLessThan(Map3DFollow.corridorTop, Map3DTrackClearance.aboveRail, "inside the structure gauge")
        XCTAssertLessThan(Map3DFollow.corridorHalfWidth, Map3DTrains.carWidth / 2, "inside the car's own width")
        let inside = Map3DPoint(100.2, 24.55, -690)
        XCTAssertEqual((Map3DFollow.corridorPoint(nearest: inside, head: head) - inside).length, 0, accuracy: 1e-3, "a point in it stays")
        // A taller body keeps its clearance.
        var tall = head
        tall.bodyHeight = 4.4
        XCTAssertEqual(place(Map3DFollow.corridorPoint(nearest: eyes[0], head: tall), from: tall).up, 4.4 + Map3DFollow.corridorRoofClearance, accuracy: 1e-3)
    }

    /// On a curve the corridor bends with the track: the eye stays on the
    /// circle the front turns on, a 160 m radius either way.
    func testTheCorridorFollowsTheCurve() {
        for radius: Float in [160, -160, 400, -900] {
            let head = pose(z: -700, inTunnel: true, curvature: 1 / radius)
            // The circle's middle is `radius` to the right of the front.
            let centre = head.rail + Map3DPoint(radius, 0, 0)
            let eye = Map3DFollow.corridorPoint(nearest: Map3DPoint(100, 90, -500), head: head)
            let fromCentre = Map3DPoint(eye.x - centre.x, 0, eye.z - centre.z).length
            XCTAssertEqual(fromCentre, abs(radius), accuracy: 0.02, "radius \(radius)")
            XCTAssertGreaterThan(eye.z, head.rail.z + 7.5, "behind the front")
        }
        // A straight line misses a 160 m curve by 0.45 m at 12 m, and by more the farther.
        let straight = Map3DFollow.corridorPoint(nearest: Map3DPoint(100, 90, -500), head: pose(z: -700, curvature: nil))
        XCTAssertEqual(straight.x, 100, accuracy: 1e-4)
    }

    /// The views from outside the train are guarded; the cab, the window
    /// and a platform's lookout are the camera they were, and so is any
    /// other vehicle's.
    func testOnlyATrainSeenFromOutsideIsGuarded() {
        for view in [Map3DFollow.View.back, .aboveBack, .side, .station] {
            XCTAssertTrue(Map3DFollow(train: train, view: view).guardsTunnels, "\(view)")
        }
        var lookout = Map3DFollow(train: train, view: .station)
        lookout.lookout = Map3DFollow.Lookout(station: StationID(rawValue: 1), eye: Map3DPoint(90, 21, -700))
        XCTAssertFalse(lookout.guardsTunnels)
        XCTAssertFalse(Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 0)).guardsTunnels)
        let head = pose(z: -700, inTunnel: true, ground: 120)
        let was = Map3DCamera(target: .zero, distance: 300, heading: 0.4, viewport: viewport)
        for view in [Map3DFollow.View.cab, .window] {
            let follow = Map3DFollow(train: train, view: view)
            XCTAssertFalse(follow.guardsTunnels)
            let open = follow.camera(following: head, from: was, elapsed: 1.0 / 60)
            XCTAssertEqual(follow.guarded(open, head: head, enclosure: 1), open, "\(view) is in the car already")
        }
        let open = lookout.camera(following: head, from: was, elapsed: 1.0 / 60)
        XCTAssertEqual(lookout.guarded(open, head: head, enclosure: 1), open)
    }

    /// With no enclosure the camera is the open one, bit for bit; in a
    /// tunnel its eye is in the corridor, looking down the bore, through
    /// the lens and with the lean it had.
    func testInATunnelTheEyeIsInTheCorridor() {
        let was = Map3DCamera(target: .zero, distance: 300, heading: 0, viewport: viewport)
        let open = pose(z: -700)
        let head = pose(z: -700, inTunnel: true, ground: 120)
        for view in [Map3DFollow.View.back, .aboveBack, .side, .station] {
            let follow = Map3DFollow(train: train, view: view)
            let plain = follow.camera(following: open, from: was, elapsed: 0, turnsAtOnce: true)
            XCTAssertEqual(follow.guarded(plain, head: open, enclosure: 0), plain, "\(view)")
            var camera = follow.camera(following: head, from: was, elapsed: 0, turnsAtOnce: true)
            camera.roll = 0.02
            XCTAssertGreaterThan(camera.eye.y, 120, "\(view): the open camera rides over the hill (decision 359)")
            let guarded = follow.guarded(camera, head: head, enclosure: 1)
            let at = place(guarded.eye, from: head)
            XCTAssertTrue((Map3DFollow.corridorTrail.lowerBound - 0.01...Map3DFollow.corridorTrail.upperBound + 0.01).contains(at.back), "\(view): \(at.back)")
            XCTAssertLessThanOrEqual(abs(at.left), Map3DFollow.corridorHalfWidth + 0.01, "\(view)")
            XCTAssertGreaterThan(at.up, Map3DTrains.carHeight + 0.8, "\(view)")
            XCTAssertLessThanOrEqual(at.up, Map3DFollow.corridorTop + 0.01, "\(view)")
            // Looking down the bore, ahead of the front, a little down.
            let look = guarded.target - guarded.eye
            XCTAssertLessThan(look.z, 0, "\(view): ahead")
            XCTAssertLessThan(abs(look.x / look.z), 0.03, "\(view): along the track")
            XCTAssertLessThan(look.y, 0)
            XCTAssertGreaterThan(look.y / look.length, -0.12, "\(view): nearly level")
            XCTAssertEqual(guarded.lens, camera.lens, "\(view)")
            XCTAssertEqual(guarded.roll, 0.02, "\(view)")
            XCTAssertEqual(guarded.distance, Map3DCamera.nearest, accuracy: 0.01, "\(view): drawn from as near as the cab")
            XCTAssertLessThanOrEqual(guarded.depthRange.near, 1.21, "\(view): the nearest it draws stays inside the bore")
        }
    }

    /// Drawn far back to see the map, the camera is left over the hill.
    func testACameraDrawnBackOverTheMapIsLeft() {
        // A tablet, the view drawn back as far as it goes.
        let was = Map3DCamera(target: .zero, distance: 300, heading: 0, viewport: (1_366, 1_024))
        let head = pose(z: -700, inTunnel: true, ground: 120)
        var follow = Map3DFollow(train: train, view: .aboveBack)
        follow.scale = Map3DFollow.scales.upperBound
        let far = follow.camera(following: head, from: was, elapsed: 0, turnsAtOnce: true)
        XCTAssertGreaterThan(far.eye.y - 120, Map3DFollow.overviewHeights.upperBound)
        XCTAssertEqual(follow.guarded(far, head: head, enclosure: 1), far)
        XCTAssertEqual(follow.guarded(far, head: head, enclosure: .nan), far)
    }

    /// A train run through a tunnel at 30 m/s, 60 frames a second, the
    /// hill 100 m over the rails inside: the guarded eye never jumps, is
    /// in the bore the whole time the front is, and ends where the open
    /// camera is. The open camera alone jumps the hill's height at the
    /// portal.
    func testThroughATunnelTheEyeNeverJumps() {
        let entry = Map3DPoint(100, 20, -300), exit = Map3DPoint(100, 20, -900)
        for view in [Map3DFollow.View.back, .aboveBack, .side] {
            let follow = Map3DFollow(train: train, view: view)
            var base = Map3DCamera(target: .zero, distance: 300, heading: 0, viewport: viewport)
            var share: Float?
            var lastGuarded: Map3DPoint?, lastOpen: Map3DPoint?
            var worstGuarded: Float = 0, worstOpen: Float = 0
            var z: Float = 0
            var first = true
            while z > -1_200 {
                let inside = z <= -300 && z >= -900
                let head = pose(z: z, inTunnel: inside, ground: inside ? 120 : 20)
                let wanted = Map3DFollow.enclosure(head: head, openings: [entry, exit])
                share = Map3DFollow.enclosure(share, toward: wanted, elapsed: first ? 0 : 1.0 / 60)
                base = follow.camera(following: head, from: base, elapsed: first ? 0 : 1.0 / 60, turnsAtOnce: first)
                let guarded = follow.guarded(base, head: head, enclosure: share ?? 0)
                // Seen from the train, which itself moves half a metre a frame.
                let seen = guarded.eye - head.rail, open = base.eye - head.rail
                if let lastGuarded { worstGuarded = max(worstGuarded, (seen - lastGuarded).length) }
                if let lastOpen { worstOpen = max(worstOpen, (open - lastOpen).length) }
                lastGuarded = seen
                lastOpen = open
                if inside {
                    let at = place(guarded.eye, from: head)
                    XCTAssertLessThanOrEqual(at.up, Map3DFollow.corridorTop + 0.01, "\(view) at \(z): under the bore's roof")
                    XCTAssertLessThanOrEqual(abs(at.left), Map3DFollow.corridorHalfWidth + 0.01, "\(view) at \(z)")
                }
                if z > -200 || z < -1_100 { XCTAssertEqual(guarded, base, "\(view) at \(z): in the open, the open camera") }
                first = false
                z -= 0.5
            }
            XCTAssertGreaterThan(worstOpen, 90, "\(view): unguarded, the camera jumps the hill at the portal")
            XCTAssertLessThan(worstGuarded, 4.5, "\(view): guarded, it moves \(worstGuarded) m a frame at the most")
        }
    }

    // MARK: - The trees right by the eye

    /// A tree is gone within 6 m of its trunk, whole from 10 m, and in
    /// between draws in without a step; the trunk runs from its foot to
    /// its top, so an eye over a wood clears nothing.
    func testATreeRightByTheEyeIsDrawnIn() {
        XCTAssertEqual(Map3DCamera.nearTreeClearance, 6...10)
        let foot = Map3DPoint(200_000, 30, -150_000)
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(3, 2, 4), foot: foot, height: 9), 0, "5 m from the trunk")
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(8, 2, 6), foot: foot, height: 9), 1, "10 m from it")
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(8, 2, 0), foot: foot, height: 9), 0.5, accuracy: 1e-3, "half way")
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(0, 60, 0), foot: foot, height: 9), 1, "51 m over its top")
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(0, 12, 0), foot: foot, height: 9), 0, "3 m over its top")
        XCTAssertEqual(Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(0, -8, 0), foot: foot, height: 9), 0.5, accuracy: 1e-3, "8 m under its foot")
        var last: Float = 0
        for step in 0...200 {
            let share = Map3DCamera.nearTreeShare(eye: foot + Map3DPoint(4 + Float(step) * 0.04, 3, 0), foot: foot, height: 9)
            XCTAssertGreaterThanOrEqual(share, last)
            XCTAssertLessThan(share - last, 0.02, "no pop")
            last = share
        }
        XCTAssertEqual(last, 1)
        XCTAssertEqual(Map3DCamera.nearTreeRow(height: 9), [6, 10, 9, 0])
        XCTAssertEqual(Map3DCamera.nearTreeRow(height: nil), [0, 0, 0, 0])
        XCTAssertEqual(Map3DCamera.nearTreeRow(height: .nan), [0, 0, 0, 0])
        // Not from inside the car; from anywhere else, and on the map's own camera.
        XCTAssertFalse(Map3DFollow.clearsNearTrees(from: .cab))
        XCTAssertFalse(Map3DFollow.clearsNearTrees(from: .window))
        for view in [Map3DFollow.View.back, .aboveBack, .side, .station] { XCTAssertTrue(Map3DFollow.clearsNearTrees(from: view)) }
        XCTAssertTrue(Map3DFollow.clearsNearTrees(from: nil))
        // The trees it is done to are the ones kept off the track.
        XCTAssertFalse(Map3DTrackClearance.vegetationModelHeights.isEmpty)
        XCTAssertGreaterThan(Map3DCamera.nearTreeClearance.lowerBound, Map3DTrackClearance.treeRadius, "none stands nearer a cab than this anyway")
    }

    // MARK: - The flight in two stages

    func testAFlightsStagesStartAndEndTogether() {
        for staged: Float in [0, 0.3, 1] {
            let start = Map3DFlight.stages(at: 0, staged: staged), end = Map3DFlight.stages(at: 1, staged: staged)
            XCTAssertEqual(start.turn, 0)
            XCTAssertEqual(start.tilt, 0)
            XCTAssertEqual(end.turn, 1)
            XCTAssertEqual(end.tilt, 1)
            var last: (turn: Float, tilt: Float) = (0, 0)
            for step in 1...240 {
                let now = Map3DFlight.stages(at: Float(step) / 240, staged: staged)
                XCTAssertGreaterThanOrEqual(now.turn, last.turn - 1e-6, "the turn never goes back")
                XCTAssertGreaterThanOrEqual(now.tilt, last.tilt - 1e-6, "nor the tilt")
                XCTAssertLessThan(now.turn - last.turn, 0.02, "no jerk: under 2 % in a 240th")
                XCTAssertLessThan(now.tilt - last.tilt, 0.02)
                last = now
            }
        }
        // One move, as before: both the whole flight's ease.
        let whole = Map3DFlight.stages(at: 0.5, staged: 0)
        XCTAssertEqual(whole.turn, 0.5, accuracy: 1e-6)
        XCTAssertEqual(whole.tilt, 0.5, accuracy: 1e-6)
        XCTAssertEqual(Map3DFlight.stages(at: .nan, staged: .nan).turn, 1, "a broken clock lands")
    }

    /// In two stages the turn is done in the first 40 % of the time and
    /// the tilt has not begun; the tilt then runs to the end.
    func testTheTurnComesFirstAndTheTiltAfter() {
        XCTAssertEqual(Map3DFlight.turnShare, 0.4)
        let turned = Map3DFlight.stages(at: Map3DFlight.turnShare, staged: 1)
        XCTAssertEqual(turned.turn, 1, accuracy: 1e-6)
        XCTAssertEqual(turned.tilt, 0, accuracy: 1e-6)
        let early = Map3DFlight.stages(at: 0.2, staged: 1)
        XCTAssertEqual(early.turn, 0.5, accuracy: 1e-6, "half the turn at half its share")
        XCTAssertEqual(early.tilt, 0)
        let late = Map3DFlight.stages(at: 0.7, staged: 1)
        XCTAssertEqual(late.turn, 1)
        XCTAssertEqual(late.tilt, 0.5, accuracy: 1e-6, "half the tilt at the middle of the rest")
    }

    /// A flight across the map (which rises over its middle) turns to the
    /// goal's heading first, the shorter way round, and only then comes
    /// down to its tilt; a short hop turns and tilts together as before;
    /// with Reduce Motion both are there at once.
    func testALongFlightTurnsThenTilts() {
        let start = Map3DCamera(target: .zero, distance: 230, heading: 3, viewport: (390, 844))
        var goal = Map3DCamera(target: Map3DPoint(40_000, 0, -90_000), distance: 230, heading: -3, viewport: (390, 844))
        goal.pitch = Map3DFollow.View.back.tilt
        XCTAssertEqual(Map3DFlight.staged(from: start, to: goal), 1, "100 km: in two stages")
        let flight = Map3DFlight(from: start, began: 0, rule: .cameraFlight)
        let turn = Map3DCamera.turnFromNorth(goal.heading - start.heading)
        XCTAssertLessThan(abs(turn), 0.3, "the shorter way, through south")
        let atTurn = flight.camera(toward: goal, at: flight.seconds * Double(Map3DFlight.turnShare))
        XCTAssertEqual(Map3DCamera.turnFromNorth(atTurn.heading - goal.heading), 0, accuracy: 1e-3, "turned by 40 % of the time")
        XCTAssertEqual(atTurn.tilt, start.tilt, accuracy: 1e-3, "and not yet tilting")
        let quarter = flight.camera(toward: goal, at: flight.seconds * 0.2)
        XCTAssertGreaterThan(abs(quarter.heading), 3, "through south, not round by north")
        let later = flight.camera(toward: goal, at: flight.seconds * 0.7)
        XCTAssertEqual(later.tilt, (start.tilt + goal.tilt) / 2, accuracy: 1e-3, "half tilted in the middle of the rest")
        XCTAssertEqual(later.heading, goal.heading, accuracy: 1e-4)
        XCTAssertEqual(flight.camera(toward: goal, at: flight.seconds), goal, "and it lands on the goal")
        // The way and the distance keep the one ease, and the rise over the middle.
        XCTAssertEqual(flight.camera(toward: goal, at: flight.seconds / 2).target.x, 20_000, accuracy: 1)
        XCTAssertGreaterThan(flight.camera(toward: goal, at: flight.seconds / 2).distance, 230 * 8)
        // A short hop: one move.
        let wide = Map3DCamera(target: .zero, distance: 400, heading: 3, viewport: (390, 844))
        var near = Map3DCamera(target: Map3DPoint(50, 0, 0), distance: 400, heading: -3, viewport: (390, 844))
        near.pitch = Map3DFollow.View.back.tilt
        XCTAssertEqual(Map3DFlight.staged(from: wide, to: near), 0)
        let middle = Map3DFlight(from: wide, began: 0, rule: .cameraFlight).camera(toward: near, at: flight.seconds / 2)
        XCTAssertEqual(middle.tilt, (wide.tilt + near.tilt) / 2, accuracy: 1e-3)
        // Reduce Motion: there at once.
        let reduced = Map3DFlight(from: start, began: 0, rule: MotionRule.cameraFlight.running(reduceMotion: true))
        XCTAssertEqual(reduced.camera(toward: goal, at: 0), goal)
    }

    /// Between a hop and a long way the manner changes by degrees, not at
    /// one length of flight.
    func testTheStagingGrowsWithTheWay() {
        let start = Map3DCamera(target: .zero, distance: 400, viewport: (390, 844))
        XCTAssertEqual(Map3DFlight.stagedDip, 1...3)
        var last: Float = 0
        var sawBetween = false
        for metres in stride(from: Float(0), through: 6_000, by: 10) {
            let staged = Map3DFlight.staged(from: start, to: Map3DCamera(target: Map3DPoint(metres, 0, 0), distance: 400, viewport: (390, 844)))
            XCTAssertGreaterThanOrEqual(staged, last)
            XCTAssertLessThan(staged - last, 0.08, "no step at \(metres) m")
            if staged > 0.2, staged < 0.8 { sawBetween = true }
            last = staged
        }
        XCTAssertEqual(last, 1)
        XCTAssertTrue(sawBetween)
    }

    // MARK: - Counted from the eye

    /// The same view of the same things, at the map's origin and 300 km
    /// from it: counted from the eye, every corner falls on the same
    /// point of the screen to a hundredth of a pixel, where the plain
    /// matrix is out by pixels.
    func testTheViewIsSteadyThreeHundredKilometresOut() {
        // 300 km north-east, at a place a float holds exactly.
        let far = Map3DPoint(212_132, 0, -212_132)
        // Corners a float holds exactly out there too (to a 64th of a
        // metre): what is tested is the view, not where the scene's own
        // floats put a corner.
        let corners = [Map3DPoint(1.5, 0.2, -3), Map3DPoint(-0.71875, 1.1, -2.5), Map3DPoint(4, 3.65, -24), Map3DPoint(-12.25, 0, -80),
                       Map3DPoint(30, 12, -160)]
        var worstRelative: Float = 0, worstPlain: Float = 0
        for step in 0..<48 {
            var near = Map3DCamera(target: Map3DPoint(0, 2.5, -62), distance: Map3DCamera.nearest, heading: Float(step) * 0.011 - 0.25, viewport: viewport)
            near.pitch = .pi / 2 - 0.06 - Float(step) * 0.002
            near.lens = Map3DFollow.cabLens
            near.roll = Float(step % 5) * 0.004
            var out = near
            out.target = near.target + far
            let truth = near.relative()
            let relative = out.relative()
            let plain = out.viewProjection
            XCTAssertLessThan((relative.origin - out.eye).length, 0.1, "counted from the eye")
            for corner in corners {
                let want = truth.clip(corner)
                let got = relative.clip(corner + far)
                XCTAssertGreaterThan(want.w, 0.5, "in front of the eye")
                let p = plain.columns, q = corner + far
                let px = p[0] * q.x + p[4] * q.y + p[8] * q.z + p[12], py = p[1] * q.x + p[5] * q.y + p[9] * q.z + p[13]
                let pw = p[3] * q.x + p[7] * q.y + p[11] * q.z + p[15]
                // In pixels: half the view's width and height a unit.
                let dx = (got.x / got.w - want.x / want.w) * viewport.width / 2, dy = (got.y / got.w - want.y / want.w) * viewport.height / 2
                worstRelative = max(worstRelative, (dx * dx + dy * dy).squareRoot())
                let ex = (px / pw - want.x / want.w) * viewport.width / 2, ey = (py / pw - want.y / want.w) * viewport.height / 2
                worstPlain = max(worstPlain, (ex * ex + ey * ey).squareRoot())
                XCTAssertEqual(got.z / got.w, want.z / want.w, accuracy: 1e-5, "and at the same depth")
            }
        }
        XCTAssertLessThan(worstRelative, 0.01, "\(worstRelative) px")
        XCTAssertGreaterThan(worstPlain, 1, "the plain matrix: \(worstPlain) px, what trembled")
    }

    /// At the origin the view counted from the eye is the plain one.
    func testCountedFromTheEyeIsThePlainViewNearTheOrigin() {
        var camera = Map3DCamera(target: Map3DPoint(40, 3, -25), distance: 180, heading: 0.7, viewport: viewport)
        camera.pitch = 1.1
        camera.roll = 0.03
        let relative = camera.relative()
        let plain = camera.viewProjection.columns
        for point in [Map3DPoint(42, 0, -30), Map3DPoint(-60, 14, 110), Map3DPoint(300, 0, -420)] {
            let got = relative.clip(point)
            let want = (plain[0] * point.x + plain[4] * point.y + plain[8] * point.z + plain[12],
                        plain[1] * point.x + plain[5] * point.y + plain[9] * point.z + plain[13],
                        plain[2] * point.x + plain[6] * point.y + plain[10] * point.z + plain[14],
                        plain[3] * point.x + plain[7] * point.y + plain[11] * point.z + plain[15])
            XCTAssertEqual(got.x, want.0, accuracy: 2e-3 * max(1, abs(want.0)))
            XCTAssertEqual(got.y, want.1, accuracy: 2e-3 * max(1, abs(want.1)))
            XCTAssertEqual(got.z, want.2, accuracy: 2e-3 * max(1, abs(want.2)))
            XCTAssertEqual(got.w, want.3, accuracy: 2e-3 * max(1, abs(want.3)))
        }
        // The world behind a cab's interior: the same view, its depth scaled.
        let scaled = camera.relative(depthScale: 0.5).viewProjection.columns, whole = relative.viewProjection.columns
        for index in 0..<16 {
            XCTAssertEqual(scaled[index], index % 4 == 2 ? whole[index] * 0.5 : whole[index], accuracy: 1e-5)
        }
    }

    /// The patterns' place: the eye's less whole wraps, exact, so a
    /// position less the eye plus it is the position, a whole number of
    /// wraps off, anywhere.
    func testThePatternsPlaceWrapsExactly() {
        XCTAssertEqual(Map3DCamera.patternWrap.truncatingRemainder(dividingBy: 24), 0, "the pools' squares")
        XCTAssertEqual(Map3DCamera.patternWrap.truncatingRemainder(dividingBy: 26), 0, "the street lights' squares")
        XCTAssertEqual((Map3DCamera.patternWrap / 1.8).rounded(), Map3DCamera.patternWrap / 1.8, accuracy: 1e-9, "the grain's tiles")
        for target in [Map3DPoint(212_132, 0, -212_132), Map3DPoint(-7_488.5, 0, 14_976), Map3DPoint(3, 0, -3), Map3DPoint(299_999.97, 40, 123_456.79)] {
            let camera = Map3DCamera(target: target, distance: 90, heading: 1.3, viewport: viewport)
            let relative = camera.relative()
            let wrap = Map3DCamera.patternWrap
            for (wrapped, origin) in [(relative.wrapped.x, relative.origin.x), (relative.wrapped.z, relative.origin.z)] {
                XCTAssertLessThanOrEqual(abs(Double(wrapped)), wrap / 2)
                let wraps = (Double(origin) - Double(wrapped)) / wrap
                XCTAssertEqual(wraps, wraps.rounded(), accuracy: 1e-9, "\(origin): a whole number of wraps, with nothing lost")
            }
            XCTAssertEqual(relative.wrapped.y, 0)
        }
    }
}
