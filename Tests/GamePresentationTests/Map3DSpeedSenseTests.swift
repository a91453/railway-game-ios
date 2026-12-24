import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1966: the sense of speed at 1×. One class for all of it.
final class Map3DSpeedSenseTests: XCTestCase {
    private typealias Sense = Map3DSpeedSense
    private let landscape: (width: Float, height: Float) = (844, 390)
    private let portrait: (width: Float, height: Float) = (390, 844)
    private let local: Float = 110 / 3.6
    private let highSpeed: Float = 300 / 3.6

    private func kmh(_ value: Float) -> Float { value / 3.6 }
    private func degrees(_ radians: Float) -> Float { radians * 180 / .pi }

    private func follow(_ view: Map3DFollow.View = .cab, low: Bool = false) -> Map3DFollow {
        var follow = Map3DFollow(train: TrainID(rawValue: 1), view: view)
        follow.lowCab = low
        return follow
    }

    private func pose(at metres: Float = 0, speed: Float, curvature: Float? = 0, maxSpeed: Float? = 300 / 3.6) -> Map3DFollow.Pose {
        let nose = Map3DPoint(0, 10, -metres)
        return Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: nose, rail: nose, length: 100, speed: speed, curvature: curvature, maxSpeed: maxSpeed)
    }

    /// Runs `state` for `seconds` at 60 frames a second, `speed` and
    /// `curvature` by the seconds gone, and gives each frame's motion.
    @discardableResult
    private func run(_ state: inout Map3DSpeedSenseState, seconds: Double, from metres: inout Float, low: Bool = false, reduceMotion: Bool = false,
                     curvature: (Double) -> Float? = { _ in 0 }, speed: (Double) -> Float) -> [Sense.Motion] {
        let step = 1.0 / 60
        return (0..<Int((seconds / step).rounded())).map { frame in
            let now = Double(frame) * step
            metres += speed(now) * Float(step)
            return state.advance(pose(at: metres, speed: speed(now), curvature: curvature(now)), follow: follow(low: low), elapsed: step,
                                 reduceMotion: reduceMotion)
        }
    }

    // MARK: The lens

    func testTheLensIsLockedToFiftyAndOpensInAnSCurvePastIt() {
        for view in [landscape, portrait] {
            for speed in stride(from: Float(0), through: 50, by: 0.5) {
                for top in [nil, kmh(45), local, highSpeed] {
                    XCTAssertEqual(Sense.cabLens(speed: kmh(speed), maxSpeed: top, viewport: view, reduceMotion: false), Map3DFollow.cabLens, "\(speed) km/h")
                }
            }
            var last = Map3DFollow.cabLens, steps: [Float] = []
            for speed in stride(from: Float(51), through: 300, by: 1) {
                let lens = Sense.cabLens(speed: kmh(speed), maxSpeed: highSpeed, viewport: view, reduceMotion: false)
                XCTAssertGreaterThan(lens, last)
                steps.append(degrees(lens - last))
                last = lens
            }
            XCTAssertLessThan(steps.max() ?? 1, 0.2, "no step in it")
            XCTAssertLessThan(steps[0], 0.01, "eased in")
            XCTAssertLessThan(steps[steps.count - 1], 0.01, "and out")
        }
        XCTAssertEqual(degrees(Map3DFollow.cabLens), 68, accuracy: 0.01)
        let wide = degrees(Sense.cabLens(speed: highSpeed, maxSpeed: highSpeed, viewport: landscape, reduceMotion: false))
        let tall = degrees(Sense.cabLens(speed: highSpeed, maxSpeed: highSpeed, viewport: portrait, reduceMotion: false))
        XCTAssertTrue((82...86).contains(wide), "\(wide)")
        XCTAssertTrue((88...92).contains(tall), "\(tall)")
        // The camera takes it, for a train alone.
        var camera = Map3DCamera(viewport: landscape)
        camera = follow().camera(following: pose(speed: highSpeed), from: camera, elapsed: 0.016)
        XCTAssertEqual(degrees(camera.fieldOfViewTall), 84, accuracy: 0.01)
        let bus = Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 1), view: .cab).camera(following: pose(speed: highSpeed), from: camera, elapsed: 0.016)
        XCTAssertEqual(bus.lens, Map3DFollow.cabLens)
    }

    func testAnOrdinaryTrainIsBriskWhereAHighSpeedTrainIsCalm() {
        let start = Sense.lensStartSpeed
        let ordinary = Sense.blended(speed: kmh(90), maxSpeed: local, from: start)
        let calm = Sense.blended(speed: kmh(90), maxSpeed: highSpeed, from: start)
        XCTAssertEqual(ordinary, 0.36, accuracy: 0.02)
        XCTAssertGreaterThan(Sense.blended(speed: kmh(90), maxSpeed: kmh(90), from: start), 0.45)
        XCTAssertEqual(calm, 0.16, accuracy: 0.01)
        XCTAssertGreaterThan(ordinary, calm * 2)
        XCTAssertEqual(Sense.blended(speed: highSpeed, maxSpeed: highSpeed, from: start), 1, accuracy: 1e-5)
        XCTAssertEqual(Sense.blended(speed: 5_000, maxSpeed: local, from: start), 1, accuracy: 1e-5, "the clock running fast")
        XCTAssertEqual(Sense.absoluteShare + Sense.relativeShare, 1)
        // A top speed not known is 130 km/h; a very low one never divides by nothing.
        XCTAssertEqual(Sense.blended(speed: 25, maxSpeed: nil, from: start), Sense.blended(speed: 25, maxSpeed: 130 / 3.6, from: start))
        for odd in [Float.nan, 0, -3, .infinity] {
            XCTAssertEqual(Sense.blended(speed: 25, maxSpeed: odd, from: start), Sense.blended(speed: 25, maxSpeed: nil, from: start))
        }
        XCTAssertTrue(Sense.blended(speed: 14, maxSpeed: 14, from: start).isFinite)
        XCTAssertEqual(Sense.blended(speed: .nan, maxSpeed: local, from: start), 0)
        XCTAssertNil(pose(speed: 1, maxSpeed: nil).maxSpeed)
        // The real timetables' trains know theirs.
        XCTAssertEqual(Map3DRealTrains.topSpeed(formation: "", system: "thsr_sched", line: "x") ?? 0, 300 / 3.6, accuracy: 0.01)
        XCTAssertNil(Map3DRealTrains.topSpeed(formation: "", system: "none", line: "x"))
    }

    // MARK: The push

    func testDrawingAwayPushesBackAndBrakingForward() {
        let away = Sense.push(acceleration: 1.2, speed: 10)
        XCTAssertEqual(away.forward, -0.1, accuracy: 1e-4)
        XCTAssertGreaterThan(away.lift, 0)
        let most = Sense.push(acceleration: 9, speed: 10)
        XCTAssertEqual(most.forward, -0.12, accuracy: 1e-5)
        XCTAssertEqual(degrees(most.lift), 0.4, accuracy: 1e-3)
        let brake = Sense.push(acceleration: -9, speed: 10)
        XCTAssertEqual(brake.forward, 0.08, accuracy: 1e-5)
        XCTAssertEqual(degrees(brake.lift), -0.4, accuracy: 1e-3)
        for a in [Float(-2), 1.5, .nan] { XCTAssertEqual(Sense.push(acceleration: a, speed: 0.1).forward, 0) }
        XCTAssertLessThan(-most.forward, Map3DFollow.cabLead, "still ahead of the nose")
    }

    func testThePushIsEasedInHeldAndGoneAtAStand() {
        // Driven by hand: 1.2 m/s² from a stand, then braking to a stand.
        var state = Map3DSpeedSenseState(), metres: Float = 0
        let away = run(&state, seconds: 8, from: &metres) { Float($0) * 1.2 }
        XCTAssertEqual(state.acceleration, 1.2, accuracy: 0.05)
        XCTAssertEqual(away.last?.forward ?? 0, -0.1, accuracy: 0.005)
        for (a, b) in zip(away, away.dropFirst()) { XCTAssertLessThan(abs(b.forward - a.forward), 0.01, "no jump") }
        let braking = run(&state, seconds: 9.6, from: &metres) { max(9.6 - Float($0), 0) }
        XCTAssertGreaterThan(braking[240].forward, 0.03)
        XCTAssertLessThan(braking[240].lift, 0)
        for (a, b) in zip(braking, braking.dropFirst()) { XCTAssertLessThan(abs(b.forward - a.forward), 0.012, "no jump") }
        XCTAssertLessThan(abs(braking[571].forward), 0.002, "faded before the stand")
        run(&state, seconds: 0.1, from: &metres) { _ in 0 }
        XCTAssertEqual(state.motion, .still)
        XCTAssertEqual(state.speed, 0)

        // By the timetable: the speed read once a second, the push as even.
        var timed = Map3DSpeedSenseState()
        let steps = run(&timed, seconds: 12, from: &metres) { 10 + Float($0.rounded(.down)) }
        let held = steps[240...].map(\.forward)
        XCTAssertEqual(held.min() ?? 0, -1 / 12, accuracy: 0.004)
        XCTAssertEqual(held.max() ?? 0, -1 / 12, accuracy: 0.004)
        // And cruising again, it goes.
        run(&timed, seconds: 5, from: &metres) { _ in 21 }
        XCTAssertEqual(timed.acceleration, 0, accuracy: 0.01)
    }

    // MARK: The tremble and the knock

    func testTheTrembleIsMillimetresAndNoneAtAStand() {
        var state = Map3DSpeedSenseState(), metres: Float = 0
        for still in run(&state, seconds: 1, from: &metres, speed: { _ in 0.1 }) { XCTAssertEqual(still, .still) }
        for low in [false, true] {
            var fast = Map3DSpeedSenseState()
            run(&fast, seconds: 4, from: &metres, low: low) { _ in self.highSpeed }
            let motions = run(&fast, seconds: 20, from: &metres, low: low) { _ in self.highSpeed }
            let up = motions.map { abs($0.up) }.max() ?? 0, right = motions.map { abs($0.right) }.max() ?? 0
            XCTAssertTrue((0.004...0.008).contains(up), "\(up)")
            XCTAssertTrue((0.002...0.005).contains(right), "\(right)")
            for motion in motions {
                XCTAssertLessThan(degrees(abs(motion.lift)), 0.12)
                XCTAssertLessThan(degrees(abs(motion.roll)), 0.12)
                XCTAssertEqual(motion.forward, 0, accuracy: 1e-3)
            }
        }
        let slow = Sense.strength(speed: 8, maxSpeed: local, from: Sense.trembleStartSpeed)
        XCTAssertGreaterThan(slow, 0)
        XCTAssertLessThan(slow, Sense.strength(speed: 20, maxSpeed: local, from: Sense.trembleStartSpeed))
    }

    func testPointsKnockOnceAndRest() {
        let shape = (0...200).map { Sense.knock(age: Float($0) / 1_000) }
        XCTAssertEqual(shape.max() ?? 0, 1, accuracy: 0.01)
        XCTAssertEqual(shape[0], 0)
        XCTAssertEqual(shape[200], 0)
        XCTAssertLessThan(abs(shape[150]), 0.05, "all but gone")
        XCTAssertTrue((0.008...0.012).contains(Sense.knockUp))
        XCTAssertEqual(degrees(Sense.knockLean), 0.18, accuracy: 1e-4)

        /// The frames a knock is felt in: what the curving track adds to
        /// the same ride on the straight.
        func knocks(speed: Float, seconds: Double = 4, _ curvature: @escaping (Double) -> Float?) -> [(frame: Int, up: Float)] {
            var bent = Map3DSpeedSenseState(), straight = Map3DSpeedSenseState(), a: Float = 0, b: Float = 0
            let one = run(&bent, seconds: seconds, from: &a, curvature: curvature) { _ in speed }
            let other = run(&straight, seconds: seconds, from: &b) { _ in speed }
            return zip(one, other).enumerated().compactMap { frame, pair in
                abs(pair.0.up - pair.1.up) > 1e-5 ? (frame, pair.0.up - pair.1.up) : nil
            }
        }
        // Points of 300 m radius, at 15 m/s, a second in: over a car's length.
        let points = knocks(speed: 15) { Float(min(max(($0 - 1) * 15 / 20, 0), 1) / 300) }
        XCTAssertFalse(points.isEmpty)
        XCTAssertTrue((0.007...0.0105).contains(points.map(\.up).max() ?? 0))
        XCTAssertLessThanOrEqual((points.last?.frame ?? 0) - (points.first?.frame ?? 0), 13, "gone in a fifth of a second")
        // A curve that eases in over 120 m has none, nor a train creeping, nor one with no reading.
        XCTAssertTrue(knocks(speed: 25, seconds: 8) { Float(min($0 * 25 / 120, 1) / 500) }.isEmpty)
        XCTAssertTrue(knocks(speed: 3) { $0 > 1 ? 1 / 300 : 0 }.isEmpty)
        XCTAssertTrue(knocks(speed: 15) { _ in nil }.isEmpty)
        // A ladder of points flicking left and right every 0.3 s: 1.2 s apart at the nearest.
        let ladder = knocks(speed: 15, seconds: 6) { Int($0 / 0.3) % 2 == 0 ? 0 : 1 / 200 }
        var starts: [Int] = []
        for knock in ladder where starts.last.map({ knock.frame - $0 > 14 }) ?? true { starts.append(knock.frame) }
        XCTAssertGreaterThan(starts.count, 2)
        for (a, b) in zip(starts, starts.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 71) }
    }

    /// A paused game's picture stands still, and goes on from there.
    func testAPausedPictureHoldsStill() {
        var state = Map3DSpeedSenseState(), metres: Float = 0
        run(&state, seconds: 3, from: &metres) { _ in 40 }
        let before = state
        for _ in 0..<120 { state.advance(pose(at: metres, speed: 40), follow: follow(), elapsed: 1 / 60, reduceMotion: false) }
        XCTAssertEqual(state, before)
        // Another train, or a long break, starts afresh with no push.
        state.advance(pose(at: 9_000, speed: 10), follow: Map3DFollow(train: TrainID(rawValue: 2), view: .cab), elapsed: 1 / 60, reduceMotion: false)
        XCTAssertEqual(state.speed, 10)
        XCTAssertEqual(state.motion, .still)
        state.advance(pose(at: 9_500, speed: 60), follow: Map3DFollow(train: TrainID(rawValue: 2), view: .cab), elapsed: 5, reduceMotion: false)
        XCTAssertEqual(state.speed, 60)
        XCTAssertEqual(state.acceleration, 0)
    }

    // MARK: The camera

    func testTheMotionTurnsAboutTheEyeInTheCabAlone() {
        let motion = Sense.Motion(forward: -0.1, right: 0.004, up: 0.006, lift: 0.005, roll: 0.002)
        let camera = follow().camera(following: pose(speed: 20), from: Map3DCamera(viewport: landscape), elapsed: 0.016)
        let sensed = follow().sensed(camera, motion: motion)
        let moved = sensed.eye - camera.eye
        XCTAssertEqual(moved.z, 0.1, accuracy: 1e-3, "back, away from north")
        XCTAssertEqual(moved.x, 0.004, accuracy: 1e-3)
        XCTAssertEqual(moved.y, 0.006, accuracy: 1e-3)
        XCTAssertEqual(sensed.tilt - camera.tilt, 0.005, accuracy: 1e-5)
        XCTAssertEqual(sensed.roll - camera.roll, 0.002, accuracy: 1e-6)
        XCTAssertEqual(sensed.lens, camera.lens)
        for view in Map3DFollow.View.allCases where view != .cab { XCTAssertEqual(follow(view).sensed(camera, motion: motion), camera) }
        XCTAssertEqual(Map3DFollow(ferry: FerryBoatID(route: FerryRouteID(rawValue: 1), number: 1), view: .cab).sensed(camera, motion: motion), camera)
        // The curve's lean is the same with the track's curvature given.
        var leaning = camera
        for _ in 0..<240 { leaning = follow().camera(following: pose(speed: 25, curvature: 1 / 600), from: leaning, elapsed: 1 / 60) }
        XCTAssertEqual(leaning.roll, Map3DFollow.targetCurveLean(curvature: 1 / 600, speed: 25), accuracy: 1e-4)
        XCTAssertGreaterThan(leaning.roll, 0)
    }

    func testReduceMotionStillsAllOfIt() {
        for speed in [kmh(40), kmh(120), highSpeed] {
            XCTAssertEqual(Sense.cabLens(speed: speed, maxSpeed: local, viewport: portrait, reduceMotion: true), Map3DFollow.cabLens)
        }
        var state = Map3DSpeedSenseState(), metres: Float = 0
        let motions = run(&state, seconds: 6, from: &metres, reduceMotion: true, curvature: { $0 > 2 ? 1 / 200 : 0 }) { 10 + Float($0) * 1.2 }
        XCTAssertTrue(motions.allSatisfy { $0 == .still })
        // Turned on in the middle of a ride, at once.
        run(&state, seconds: 3, from: &metres) { _ in 40 }
        XCTAssertNotEqual(state.motion, .still)
        XCTAssertEqual(state.advance(pose(at: metres + 1, speed: 40), follow: follow(), elapsed: 1 / 60, reduceMotion: true), .still)
        var camera = Map3DCamera(viewport: landscape)
        camera.roll = 0.02
        let still = follow().camera(following: pose(speed: 40, curvature: 1 / 400), from: camera, elapsed: 0.016, reduceMotion: true)
        XCTAssertEqual(still.roll, 0)
        XCTAssertEqual(still.lens, Map3DFollow.cabLens)
        XCTAssertEqual(Sense.trackRow(follow: follow(), speed: 40, clayOverview: false, reduceMotion: true), [0, 0, 0, 0])
    }

    func testTheLowViewStandsAMetreOverTheRails() {
        XCTAssertTrue((0.98...1.10).contains(Map3DFollow.lowCabEyeHeight))
        XCTAssertFalse(Map3DFollow(train: TrainID(rawValue: 1)).lowCab)
        let start = Map3DCamera(viewport: landscape), at = pose(speed: 10)
        let seat = follow().camera(following: at, from: start, elapsed: 0.016), low = follow(low: true).camera(following: at, from: start, elapsed: 0.016)
        XCTAssertEqual(seat.eye.y - at.nose.y, Map3DFollow.cabEyeHeight, accuracy: 1e-3)
        XCTAssertEqual(low.eye.y - at.nose.y, Map3DFollow.lowCabEyeHeight, accuracy: 1e-3)
        XCTAssertEqual(low.tilt, seat.tilt, "as level, for the signals far ahead")
        XCTAssertEqual(low.eye.z, seat.eye.z, accuracy: 1e-3, "in front of the nose, not in the desk")
        XCTAssertTrue(follow(low: true).standsLow)
        for view in Map3DFollow.View.allCases where view != .cab {
            XCTAssertFalse(follow(view, low: true).standsLow)
            XCTAssertEqual(follow(view, low: true).camera(following: at, from: start, elapsed: 0.016), follow(view).camera(following: at, from: start, elapsed: 0.016))
        }
        var boat = Map3DFollow(ferry: FerryBoatID(route: FerryRouteID(rawValue: 1), number: 1), view: .cab)
        boat.lowCab = true
        XCTAssertFalse(boat.standsLow)
        for language in DisplayLanguage.allCases {
            XCTAssertFalse(Map3DFollow.lowCabText(in: language).isEmpty)
            XCTAssertNotEqual(Map3DFollow.lowCabLabel(in: language), Map3DFollow.lowCabHint(in: language))
        }
    }

    // MARK: The track's rhythm

    func testTheShutterSmearsWhatRunsPast() {
        for beat in Sense.TrackBeat.allCases { XCTAssertEqual(Sense.shutterShare(speed: 0, period: beat.rawValue), 1) }
        var last: Float = 1
        for speed in stride(from: Float(0.5), through: 90, by: 0.5) {
            let sleepers = Sense.shutterShare(speed: speed, period: 0.6)
            XCTAssertLessThanOrEqual(sleepers, last + 1e-6)
            XCTAssertGreaterThanOrEqual(sleepers, 0, "never turned over, so never seen running backwards")
            // Half a sleeper's way a frame at 60 Hz: from there it is none.
            if speed / 60 >= 0.3005 { XCTAssertEqual(sleepers, 0, "\(speed)") }
            last = sleepers
        }
        XCTAssertGreaterThan(Sense.shutterShare(speed: kmh(20), period: 0.6), 0.9)
        XCTAssertGreaterThan(Sense.shutterShare(speed: highSpeed, period: 5), 0.7, "the slabs still go by at 300")
        XCTAssertGreaterThan(Sense.shutterShare(speed: highSpeed, period: 6), 0.7)
        XCTAssertEqual(Sense.trackRow(follow: follow(), speed: 20, clayOverview: false, reduceMotion: false), [20, 1 / 45, 1, 0])
        XCTAssertEqual(Sense.trackRow(follow: follow(low: true), speed: 20, clayOverview: false, reduceMotion: false)[3], Sense.lowCabBeat)
        XCTAssertEqual(Sense.trackRow(follow: follow(.back), speed: 20, clayOverview: false, reduceMotion: false)[2], 1)
        XCTAssertEqual(Sense.trackRow(follow: follow(.side), speed: 20, clayOverview: false, reduceMotion: false)[2], 0.6)
        XCTAssertEqual(Sense.trackRow(follow: follow(), speed: 20, clayOverview: true, reduceMotion: false), [0, 0, 0, 0])
        XCTAssertEqual(Sense.trackRow(follow: nil, speed: 20, clayOverview: false, reduceMotion: false), [0, 0, 0, 0])
        XCTAssertEqual(Sense.trackRow(follow: Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 1)), speed: 20, clayOverview: false, reduceMotion: false), [0, 0, 0, 0])
        XCTAssertTrue((0.06...0.10).contains(Sense.beatStrength * (1 + Sense.lowCabBeat)))
    }

    /// A slab's top says how far along the track it is, with no triangle
    /// more; what is painted is painted as before.
    func testTheTracksFacesSayHowFarAlongTheyAre() {
        let line = [Map3DPoint(0, 0, 0), Map3DPoint(0, 0, -12), Map3DPoint(3, 0, -22)]
        var plain = Map3DMesh(), marked = Map3DMesh()
        plain.addRibbon(along: line, width: 2.4, depth: 0.2, top: 1, side: 2)
        marked.addRibbon(along: line, width: 2.4, depth: 0.2, top: 1, side: 2, beat: .slabs)
        XCTAssertEqual(plain.indices, marked.indices)
        XCTAssertEqual(plain.vertices.map(\.position), marked.vertices.map(\.position))
        let tops = marked.vertices.filter { $0.u != 0 || $0.v != 0 }
        XCTAssertEqual(tops.count, 8, "the two tops alone")
        XCTAssertTrue(tops.allSatisfy { $0.u == 1_029 && $0.layer == Map3DVertex.plain })
        XCTAssertEqual(Set(tops.map { ($0.v * 100).rounded() }), [0, 1_200, 2_244])
        // A tunnel's lining: bare by its metres, painted by its own height.
        var bare = Map3DVertex(.zero, normal: .up, color: 1)
        bare.markRing(at: 30)
        XCTAssertEqual([bare.u, bare.v], [1_030, 30])
        var wall = Map3DVertex(.zero, normal: .up, color: 1, u: 0.4, v: 0.7, layer: Float(Map3DSurface.concrete.rawValue))
        wall.markRing(at: 30)
        XCTAssertEqual([wall.u, wall.v], [1_029, 0.7])
        // What lies under the high-speed line's rails and the metro's.
        var slab = Map3DMesh()
        Map3DTrackKind.addDetails(.slab, along: line, railOffset: 0.75, into: &slab)
        XCTAssertTrue(slab.vertices.contains { $0.u == Sense.TrackBeat.slabs.mark && $0.ny > 0.9 })
    }

    // MARK: The shader and the views

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/\(path)"), encoding: .utf8)
    }

    func testTheShaderDrawsTheSameNumbers() throws {
        let shader = try source("Map3DShaders.metal")
        let start = try XCTUnwrap(shader.range(of: "struct Map3DUniforms {")), end = try XCTUnwrap(shader.range(of: "};", range: start.upperBound..<shader.endIndex))
        var floats = 0, at: Int?
        for field in shader[start.upperBound..<end.lowerBound].split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where field.hasPrefix("float4") {
            if field == "float4 trackSpeed;" { at = floats }
            floats += field.hasPrefix("float4x4") ? 16 : field.contains("[16]") ? 64 : 4
        }
        XCTAssertEqual(floats, 188)
        XCTAssertEqual(at, Sense.uniformOffset)
        // Neither row written over a draw's own touches it.
        let base = (0..<188).map { Float($0) }
        var drawn: [Float] = []
        Map3DFoliage.writeUniforms(into: &drawn, base: base, nearTree: [1, 2, 3, 4], foliage: [Float](repeating: 9, count: 8))
        XCTAssertEqual(Array(drawn[180..<184]), Array(base[180..<184]))
        XCTAssertEqual(Array(drawn[184...]), [1, 2, 3, 4])
        Map3DClayOverviewConfig.writeUniforms(into: &drawn, base: base, clayOverview: .zero)
        XCTAssertEqual(Array(drawn[180...]), Array(base[180...]))

        for line in [
            "constant float3 trackBeatPeriods = {0.6, 5.0, 6.0};",
            "constant float trackBeatStrength = \(Sense.beatStrength);",
            "constant float2 trackBeatMarks = {\(Sense.TrackBeat.slabs.mark), \(Sense.TrackBeat.rings.mark)};",
            "constant float trackBeatWall = \(Sense.TrackBeat.wallMark);",
            "constant float2 trackShutterHolds = {\(Sense.shutterHolds.lowerBound), \(Sense.shutterHolds.upperBound)};",
            "float sinc = u < 1e-4 ? 1.0 : sin(M_PI_F * u) / (M_PI_F * u);",
            "float cycles = uniforms.trackSpeed.x * uniforms.trackSpeed.y / period;",
            "if (enableSurfaceArray && uniforms.trackSpeed.z > 0.0) {",
            "map3dTrackBeat(in.layer, in.surfaceAt, fwidth(in.surfaceAt), in.normal.y, in.world, uniforms)",
            "contrast *= trackGrain;",
        ] { XCTAssertTrue(shader.contains(line), line) }
        XCTAssertEqual(Sense.TrackBeat.allCases.map(\.rawValue), [0.6, 5, 6])
    }

    func testTheViewsAreWired() throws {
        let screen = try source("Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains(".environment(overview)\n                .environment(miniMapCamera)\n"), "the network overview's camera cone (decision 1947)")
        XCTAssertTrue(screen.contains("follow.lowCab = lowCab && ambient == nil && session.manualDrivePhase == nil"))
        let view = try source("Map3DMetalView.swift")
        XCTAssertTrue(view.contains("following?.view == .cab && following?.standsLow != true"), "no desk round an eye under it")
        XCTAssertTrue(view.contains("+ trackUniformValues()\n            + Map3DCamera.nearTreeRow(height: nil)"))
        XCTAssertTrue(view.contains("current.lowCab == follow.lowCab {"))
        XCTAssertTrue(view.contains("speedSense.advance(pose, follow: following, elapsed: elapsed, reduceMotion: stillCamera)"))
        XCTAssertTrue(try source("Map3DViewRepresentable.swift").contains("view.following?.lowCab != follow?.lowCab"))
        // A train driven by hand is drawn with no glide: its speed is the drive's.
        let feed = try source("Map3DTrainFeed.swift")
        XCTAssertTrue(feed.contains("frame.heads[head].speed = Float(live) / 3.6"))
        XCTAssertTrue(feed.contains("frame.heads[head].maxSpeed = reading.maxSpeed"))
        let bars = try source("Map3DFollowBars.swift")
        XCTAssertEqual(bars.components(separatedBy: ".accessibilityIdentifier(\"map3D.follow.lowCab\")").count - 1, 1)
        XCTAssertEqual(bars.components(separatedBy: "Map3DLowCabButton(isOn: $lowCab").count - 1, 1)
    }
}
