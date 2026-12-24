import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1954 (SANTA-DRONE): the sleigh flown by the player: how fast,
/// how high and how far it goes, how it turns and leans, where it is
/// watched from, and what Reduce Motion stills.
final class SantaSleighDroneTests: XCTestCase {
    private typealias Drone = SantaSleighDrone
    private let taipei = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Taipei")!)

    private struct Ground {
        let at: (Double, Double) -> Double
        static var flat: Ground { Ground { _, _ in 20 } }
    }

    /// `drone` flown on for `seconds` at 60 frames a second.
    private func flown(_ drone: Drone, _ seconds: Double, _ controls: Drone.Controls = .init(), map: (x: ClosedRange<Double>, z: ClosedRange<Double>)? = nil,
                       still: Bool = false, ground: Ground = .flat, each: (Drone, Drone) -> Void = { _, _ in }) -> Drone {
        var drone = drone
        for _ in 0..<Int((seconds * 60).rounded()) {
            let last = drone
            drone.step(elapsed: 1.0 / 60, controls: controls, map: map, still: still, ground: ground.at)
            each(last, drone)
        }
        return drone
    }

    // MARK: - Speed and height

    func testItComesToEachOfItsFourSpeedsSmoothly() {
        XCTAssertEqual(Drone.Speed.allCases.map(\.kilometresPerHour), [0, 45, 110, 200])
        var drone = Drone(x: 0, z: 0, ground: 20, heading: 0)
        for speed in Drone.Speed.allCases + Drone.Speed.allCases.reversed() {
            drone.speedAsked = speed
            drone = flown(drone, 8) { last, now in
                XCTAssertLessThanOrEqual(abs(now.speed - last.speed), 0.25, "no jerk")
                XCTAssertTrue((0...Drone.Speed.dash.metresPerSecond + 0.001).contains(now.speed))
            }
            XCTAssertEqual(drone.speed, speed.metresPerSecond, accuracy: 0.001, "\(speed)")
        }
        // Waiting in the air it stays where it is; it still turns.
        let waiting = flown(drone, 5)
        XCTAssertEqual(waiting.x, drone.x, accuracy: 0.001)
        XCTAssertEqual(waiting.z, drone.z, accuracy: 0.001)
        XCTAssertGreaterThan(flown(waiting, 1, .init(turn: 1)).heading, 0.2)
    }

    func testCalledUpItRisesToItsHeightAndTheClimbKeepsToItsRange() {
        XCTAssertEqual(Drone.heights, 35...450)
        let called = Drone(x: 0, z: 0, ground: 20, heading: 0)
        XCTAssertEqual(called.heightOverGround, 35)
        XCTAssertEqual(flown(called, 12).heightOverGround, 110, accuracy: 0.5)
        let up = flown(called, 40, .init(climb: 1)) { _, now in XCTAssertLessThanOrEqual(now.heightOverGround, 450.01) }
        XCTAssertEqual(up.heightOverGround, 450, accuracy: 0.5)
        XCTAssertEqual(up.heightAsked, 450)
        let down = flown(up, 40, .init(climb: -1)) { _, now in XCTAssertGreaterThanOrEqual(now.heightOverGround, 34.999) }
        XCTAssertEqual(down.heightOverGround, 35, accuracy: 0.5)
        // VoiceOver's presses move it too.
        var pressed = flown(called, 12)
        pressed.nudge(climb: Drone.nudgeClimb)
        XCTAssertEqual(flown(pressed, 6).heightOverGround, 130, accuracy: 0.5)
    }

    /// Whatever is asked, it never comes nearer the ground than 35 m: over
    /// a steep hill at its fastest, a cliff, and with a frame lost.
    func testItNeverGoesUnderTheGround() {
        let hills: [(String, (Double, Double) -> Double)] = [
            ("a mountain", { _, z in max(0, 900 - abs(z + 3_000) * 0.7) }),
            ("a cliff", { _, z in z < -1_500 ? 400 : 0 }),
            ("a saw", { x, z in 60 * abs(sin(z / 90)) + 30 * abs(sin(x / 40)) }),
        ]
        for (name, ground) in hills {
            var drone = Drone(x: 0, z: 0, ground: ground(0, 0), heading: 0)
            drone.speedAsked = .dash
            for step in 0..<7_200 {
                drone.step(elapsed: step % 90 == 0 ? 0.7 : 1.0 / 60, controls: .init(turn: step % 700 < 60 ? 1 : (350..<410).contains(step % 700) ? -1 : 0, climb: -1), ground: ground)
                XCTAssertGreaterThanOrEqual(drone.y - ground(drone.x, drone.z), 34.999, "\(name) at \(drone.z)")
            }
            XCTAssertLessThan(drone.z, -3_000, "\(name): it went over")
        }
        // On an even slope it sees coming, it rises in time by itself.
        let slope: (Double, Double) -> Double = { _, z in max(0, (-z - 1_000) * 0.3) }
        var drone = flown(Drone(x: 0, z: 0, ground: 0, heading: 0), 12, .init(climb: -1), ground: Ground(at: slope))
        drone = flown(drone, 60, ground: Ground(at: slope)) { last, now in XCTAssertLessThan(now.y - last.y, 0.6, "no jump") }
        XCTAssertGreaterThan(drone.y, 300)
    }

    /// No ground to read (the map's pieces not there yet): it flies on level.
    func testWithoutAGroundItFliesOnLevel() {
        let drone = flown(Drone(x: 0, z: 0, ground: 20, heading: 0), 12)
        let blind = flown(drone, 3, ground: Ground { _, _ in .nan })
        XCTAssertEqual(blind.y, drone.y, accuracy: 0.5)
        XCTAssertTrue(blind.x.isFinite && blind.z.isFinite && blind.heading.isFinite)
        var still = drone
        still.step(elapsed: .nan, ground: Ground.flat.at)
        still.step(elapsed: -1, ground: Ground.flat.at)
        XCTAssertEqual(still, drone, "no step for no time")
    }

    // MARK: - Turning

    func testItLeansIntoItsTurnsAndRightsItself() {
        var drone = Drone(x: 0, z: 0, ground: 20, heading: 0)
        let first = flown(drone, 0.1, .init(turn: 1))
        let held = flown(drone, 3, .init(turn: 1)) { last, now in
            XCTAssertGreaterThanOrEqual(now.bank, last.bank, "it leans further while held")
            XCTAssertLessThanOrEqual(now.bank, Drone.mostBank)
        }
        XCTAssertLessThan(first.bank, 4 * .pi / 180, "not at once")
        XCTAssertGreaterThan(held.bank, 10 * .pi / 180)
        XCTAssertLessThanOrEqual(held.bank, 15 * .pi / 180)
        XCTAssertGreaterThan(held.heading, 0.5, "clockwise")
        let righted = flown(held, 3) { last, now in XCTAssertLessThanOrEqual(now.bank, last.bank) }
        XCTAssertEqual(righted.bank, 0, accuracy: 0.01)
        XCTAssertEqual(flown(righted, 2).heading, righted.heading, accuracy: 0.01, "and goes straight on")
        XCTAssertLessThan(flown(drone, 3, .init(turn: -1)).bank, -10 * .pi / 180)
        // Slower round the faster it goes, so the city does not swing by.
        drone.speedAsked = .slow
        let slow = flown(drone, 8), slowTurned = flown(slow, 1.5, .init(turn: 1))
        drone.speedAsked = .dash
        let fast = flown(drone, 12), fastTurned = flown(fast, 1.5, .init(turn: 1))
        XCTAssertLessThan(fastTurned.heading, slowTurned.heading)
        // One press of VoiceOver's: 15°, then straight on.
        var pressed = flown(Drone(x: 0, z: 0, ground: 20, heading: 0), 1)
        pressed.nudge(turn: Drone.nudgeTurn)
        XCTAssertEqual(flown(pressed, 6).heading, Drone.nudgeTurn, accuracy: 0.08)
        // The drawn sleigh leans its right side down in a right turn.
        let drawn = held.drawn(originX: 0, originZ: 0, still: false), axes = Map3DAircraft.axes(of: drawn)
        XCTAssertGreaterThan(axes.y.y, 0.1, "its left side up")
        XCTAssertEqual(axes.x.dot(axes.y), 0, accuracy: 0.001)
    }

    func testTheNoseGoesUpAndDownNoMoreThanTenDegrees() {
        var most = 0.0, least = 0.0
        var drone = flown(Drone(x: 0, z: 0, ground: 20, heading: 0), 10, .init(climb: 1)) { _, now in most = max(most, now.pitch) }
        drone = flown(drone, 10, .init(climb: -1)) { _, now in least = min(least, now.pitch) }
        XCTAssertGreaterThan(most, 5 * .pi / 180)
        XCTAssertLessThanOrEqual(most, 10 * .pi / 180 + 0.0001)
        XCTAssertLessThan(least, -5 * .pi / 180)
        XCTAssertGreaterThanOrEqual(least, -10 * .pi / 180 - 0.0001)
        XCTAssertEqual(flown(drone, 10).pitch, 0, accuracy: 0.02)
    }

    // MARK: - The map's edge

    func testItStaysOverTheMapAndCanTurnBack() {
        let map = (x: 0.0...8_000.0, z: 0.0...6_000.0)
        for heading in stride(from: 0.0, to: 2 * .pi, by: .pi / 6) {
            var drone = Drone(x: 4_000, z: 3_000, ground: 20, heading: heading)
            drone.speedAsked = .dash
            drone = flown(drone, 120, map: map) { _, now in
                XCTAssertTrue(map.x.contains(now.x - Drone.edgeMargin) && map.x.contains(now.x + Drone.edgeMargin))
                XCTAssertTrue(map.z.contains(now.z - Drone.edgeMargin) && map.z.contains(now.z + Drone.edgeMargin))
            }
            XCTAssertTrue(drone.isAtEdge)
            XCTAssertEqual(drone.reading.text(in: .traditionalChinese), "地圖到這裡為止，請轉彎。")
            // Turned half round, it flies away from the edge again.
            var turned = drone
            turned.nudge(turn: .pi * 0.95)
            turned = flown(turned, 40, map: map)
            XCTAssertLessThan(abs(turned.x - 4_000) / 4_000 + abs(turned.z - 3_000) / 3_000 - 0.4,
                              abs(drone.x - 4_000) / 4_000 + abs(drone.z - 3_000) / 3_000)
        }
        // Called outside, or on a map smaller than its margins: inside it.
        let outside = flown(Drone(x: -500, z: 9_000, ground: 20, heading: 0), 0.1, map: map)
        XCTAssertEqual(outside.x, 150)
        XCTAssertEqual(outside.z, 5_850, accuracy: 3)
        let tiny = flown(Drone(x: 0, z: 0, ground: 20, heading: 1), 5, map: (0...200, 0...200))
        XCTAssertEqual(tiny.x, 100)
        XCTAssertEqual(tiny.z, 100)
    }

    // MARK: - Reduce Motion

    /// Still, it goes where it is steered but neither leans, noses up nor
    /// sways; waiting in the air it is drawn at the very same place.
    func testStillItNeitherLeansNorSways() {
        var drone = Drone(x: 0, z: 0, ground: 20, heading: 0)
        drone = flown(drone, 5, .init(turn: 1, climb: 1), still: true) { _, now in
            XCTAssertEqual(now.bank, 0)
            XCTAssertEqual(now.pitch, 0)
            XCTAssertEqual(now.chaseHeading, now.heading, "the camera turns with it")
        }
        XCTAssertGreaterThan(drone.heading, 0.5)
        drone.speedAsked = .hover
        drone = flown(drone, 20, still: true)
        let one = drone.drawn(originX: 0, originZ: 0, still: true), later = flown(drone, 1.3, still: true).drawn(originX: 0, originZ: 0, still: true)
        XCTAssertEqual(one.ground, later.ground)
        XCTAssertEqual(one.height, later.height, accuracy: 0.001)
        // With motion it breathes: a little, never more than it says.
        let swaying = (0..<240).map { flown(drone, Double($0) / 60).drawn(originX: 0, originZ: 0, still: false).height }
        XCTAssertGreaterThan(swaying.max()! - swaying.min()!, 0.2)
        XCTAssertLessThanOrEqual(swaying.max()! - swaying.min()!, 0.52)
    }

    func testItIsOfferedDuringTheEventWithTheDecorationsAndWithMotion() {
        func date(_ month: Int, _ day: Int) -> Date { taipei.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))! }
        XCTAssertTrue(Drone.isOffered(at: date(12, 24), festive: true, still: false, calendar: taipei))
        XCTAssertTrue(Drone.isOffered(at: date(12, 1), festive: true, still: false, calendar: taipei))
        XCTAssertFalse(Drone.isOffered(at: date(12, 24), festive: false, still: false, calendar: taipei))
        XCTAssertFalse(Drone.isOffered(at: date(12, 24), festive: true, still: true, calendar: taipei))
        XCTAssertFalse(Drone.isOffered(at: date(7, 24), festive: true, still: false, calendar: taipei))
    }

    // MARK: - Taken over, drawn and watched

    /// Taken over in the air it goes on from where the pass was, as fast
    /// and the same way: no jump.
    func testTakenOverItGoesOnFromThePass() throws {
        let track = SantaFlight.track(over: Map3DPoint(0, 10, 0), latitude: 25.0478, longitude: 121.5170) { _, _ in 10 }
        let pass = try XCTUnwrap(SantaFlight.drawn(pass: 3, on: track, seconds: 60))
        let heading = Double(atan2(pass.forward.x, -pass.forward.z))
        let origin = (x: 5_000.0, z: 7_000.0)
        let drone = Drone(takingOver: Double(pass.ground.x) + origin.x, z: Double(pass.ground.z) + origin.z,
                          y: Double(pass.ground.y + pass.height), ground: 10, heading: heading, pitch: Double(pass.pitch))
        XCTAssertEqual(drone.speed, Double(SantaFlight.speed))
        XCTAssertEqual(drone.heightAsked, 110, accuracy: 0.01)
        let drawn = drone.drawn(originX: origin.x, originZ: origin.z, still: false)
        XCTAssertEqual(drawn.ground.x, pass.ground.x, accuracy: 0.01)
        XCTAssertEqual(drawn.ground.z, pass.ground.z, accuracy: 0.01)
        XCTAssertEqual(drawn.ground.y + drawn.height, pass.ground.y + pass.height, accuracy: 0.01)
        XCTAssertEqual(drawn.forward.x, pass.forward.x, accuracy: 0.001)
        XCTAssertEqual(drawn.forward.z, pass.forward.z, accuracy: 0.001)
        // A second on, as far as the pass flies.
        let next = flown(drone, 1, ground: Ground { _, _ in 10 })
        XCTAssertEqual(hypot(next.x - drone.x, next.z - drone.z), 36, accuracy: 4.5)
        XCTAssertEqual(next.y, drone.y, accuracy: 0.5)
        // Its flight is no pass's, and is followed as Santa's.
        XCTAssertNotEqual(drawn.flight, pass.flight)
        XCTAssertEqual(drawn.flight, Drone.flight)
        XCTAssertTrue(Map3DAircraft.canFollow(drawn))
        XCTAssertEqual(SantaFlight.followFacts(of: Drone.state, in: .traditionalChinese, speed: nil).name, "聖誕老人的雪橇")
    }

    /// The scene is laid again round another place: the sleigh is drawn at
    /// the same place in the world.
    func testItStaysWhereItIsAsTheSceneMoves() {
        let drone = flown(Drone(x: 9_000, z: 4_000, ground: 20, heading: 1), 3)
        let a = drone.drawn(originX: 9_000, originZ: 4_000, still: true), b = drone.drawn(originX: 6_000, originZ: 5_000, still: true)
        XCTAssertEqual(b.ground.x - a.ground.x, 3_000, accuracy: 0.01)
        XCTAssertEqual(b.ground.z - a.ground.z, -1_000, accuracy: 0.01)
        XCTAssertEqual(a.height, b.height)
    }

    /// Each view shows what it is for, on a phone on its side and an iPad:
    /// the whole team from behind and from beside, the reindeer before
    /// Santa from his seat, always with the horizon in view and level.
    func testTheThreeViewsShowTheSleighAndTheSkyline() throws {
        var drone = flown(Drone(x: 0, z: 0, ground: 20, heading: 0.7), 12)
        XCTAssertEqual(Set(Drone.View.allCases.map(\.follow)).count, 3)
        for viewport in [(Float(844), Float(390)), (1_194, 834), (834, 1_194)] {
            for view in Drone.View.allCases {
                drone.view = view
                let drawn = drone.drawn(originX: 0, originZ: 0, still: true), pose = drone.pose(of: drawn)
                var follow = Map3DFollow(aircraft: Drone.flight, view: view.follow, length: SantaFlight.Model.length)
                follow.scale = 1
                var start = Map3DCamera(target: pose.rail, distance: 400, viewport: viewport)
                start.lean = 0
                let camera = follow.camera(following: pose, from: start, elapsed: 0, turnsAtOnce: true)
                XCTAssertEqual(camera.roll, 0)
                let (origin, x, _, z) = Map3DAircraft.axes(of: drawn)
                func onScreen(_ ahead: Float, _ up: Float) -> Bool {
                    guard let at = camera.screenPoint(of: origin + x * ahead + z * up) else { return false }
                    return at.x >= 0 && at.x <= viewport.0 && at.y >= 0 && at.y <= viewport.1
                }
                let name = "\(view) \(viewport)"
                XCTAssertTrue(onScreen(SantaFlight.Model.length / 2, 1.5), "\(name): the leading reindeer")
                if view != .sleighSeat { XCTAssertTrue(onScreen(-SantaFlight.Model.length / 2, 1), "\(name): the sleigh's back") }
                if view == .sleighSeat { XCTAssertTrue(onScreen(SantaFlight.Model.seat, 2.2), "\(name): Santa's cap") }
                // The horizon: a place far off, level with the eye.
                let eye = camera.eye
                let far = eye + Map3DPoint(sinf(camera.heading), 0, -cosf(camera.heading)) * 3_000
                let horizon = try XCTUnwrap(camera.screenPoint(of: far), name)
                XCTAssertTrue(horizon.y > 0 && horizon.y < viewport.1 / 2, "\(name): \(horizon.y)")
                // The eye off the sleigh's own body.
                XCTAssertGreaterThan((eye - (origin + x * SantaFlight.Model.seat + z * 1.7)).length, 1.5, name)
                XCTAssertGreaterThan(eye.y, 60)
                // A pinch comes nearer; not from the seat.
                let near = follow.zoomed(by: 1.5).camera(following: pose, from: start, elapsed: 0, turnsAtOnce: true)
                XCTAssertEqual((near.eye - pose.rail).length < (eye - pose.rail).length - 1, view != .sleighSeat, name)
            }
        }
    }

    /// The camera behind comes round after the sleigh, smoothly and to the
    /// end; the one in the seat turns with it.
    func testTheCameraBehindComesRoundAfterIt() {
        var drone = flown(Drone(x: 0, z: 0, ground: 20, heading: 0), 5)
        drone = flown(drone, 2, .init(turn: 1))
        XCTAssertGreaterThan(drone.heading - drone.chaseHeading, 0.05)
        XCTAssertLessThan(drone.heading - drone.chaseHeading, 0.3)
        let after = flown(drone, 4)
        XCTAssertEqual(after.chaseHeading, after.heading, accuracy: 0.01)
    }

    func testTheSameStepsGiveTheSameFlight() {
        func fly() -> Drone {
            let drone = Drone(x: 0, z: 0, ground: 20, heading: 2)
            return flown(flown(drone, 4, .init(turn: 1, climb: 1)), 3, .init(turn: -1))
        }
        XCTAssertEqual(fly(), fly())
    }

    func testTheBellsRingFullerTheFasterItGoesInSteps() {
        var drone = Drone(x: 0, z: 0, ground: 20, heading: 0), volumes: [Double] = []
        for speed in Drone.Speed.allCases {
            drone.speedAsked = speed
            drone = flown(drone, 10)
            volumes.append(drone.bells.volume)
        }
        XCTAssertEqual(volumes, volumes.sorted())
        XCTAssertEqual(volumes.first ?? 0, 0.25, accuracy: 0.001)
        XCTAssertLessThanOrEqual(volumes.last ?? 1, 0.7)
        XCTAssertTrue(volumes.allSatisfy { abs($0 * 20 - ($0 * 20).rounded()) < 0.001 })
    }

    /// The controls' words are short, different, and change only as what
    /// they show does.
    func testTheControlsWords() {
        for language in [DisplayLanguage.english, .traditionalChinese] {
            XCTAssertEqual(Set(Drone.Speed.allCases.map { $0.text(in: language) }).count, 4)
            XCTAssertEqual(Set(Drone.View.allCases.map { $0.text(in: language) }).count, 3)
            XCTAssertEqual(Set(Drone.View.allCases.map { $0.hint(in: language) }).count, 3)
        }
        var readings: Set<Int> = []
        let drone = flown(Drone(x: 0, z: 0, ground: 20, heading: 0), 12) { _, now in readings.insert(now.reading.height) }
        XCTAssertLessThanOrEqual(readings.count, 17, "in steps of 5 m")
        XCTAssertEqual(drone.reading.text(in: .traditionalChinese), "離地 110 m")
    }
}
