import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 596: the 3D map's street traffic waits at its stop lines while
/// the signal is not green, a queue behind the first, and the pavements'
/// walkers wait at a zebra while its little green man is red or flashing;
/// every place still worked out from the clock alone.
final class Map3DStreetStopTests: XCTestCase {
    private typealias Stops = Map3DStreetStops
    private typealias Point = Map3DBaseMap.Point

    private let everywhere = Map3DBaseMap.Bounds(minX: -10_000, minZ: -10_000, maxX: 10_000, maxZ: 10_000)

    private func road(_ kind: Map3DBaseMap.RoadKind, _ points: [(Double, Double)]) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Point(x: $0.0, z: $0.1) }, bounds: everywhere)
    }

    private func builder() -> Map3DScene.Builder {
        Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                           world: GameWorld.newGame())
    }

    // MARK: The signals' windows

    func testAVehicleGoesOnGreenAndAWalkerBeforeTheFlashing() {
        let main = Stops.Window.driving(.main, group: 0), cross = Stops.Window.driving(.cross, group: 0)
        for second in 0..<Map3DSignalTiming.cycle {
            let time = Double(second) + 0.5
            XCTAssertEqual(main.isOpen(at: time), Map3DSignalTiming.light(.main, at: second) == .green, "\(second)")
            XCTAssertEqual(cross.isOpen(at: time), Map3DSignalTiming.light(.cross, at: second) == .green, "\(second)")
            // The little green man lit and not yet flashing.
            let walk = Stops.Window.walking(.main, group: 0)
            let left = Map3DPedestrianSignal.left(.main, at: second)
            XCTAssertEqual(walk.isOpen(at: time), left.map { $0 > Map3DPedestrianSignal.flashing } ?? false, "\(second)")
        }
        // The group's offset, as the signals read it.
        let late = Stops.Window.driving(.main, group: 2)
        for second in Int64(0)..<140 {
            XCTAssertEqual(late.isOpen(at: Double(second)), Map3DSignalTiming.light(.main, group: 2, at: second) == .green)
        }
        // Next: now when open and late enough; else the next opening and the wait.
        XCTAssertEqual(main.next(from: 10, delay: 2), 10)
        XCTAssertEqual(main.next(from: 0.5, delay: 2), 2)
        XCTAssertEqual(main.next(from: 33.2, delay: 2), 72)
        XCTAssertEqual(cross.next(from: 3, delay: 0), 36)
        XCTAssertEqual(main.next(from: -5, delay: 0), 0)
    }

    func testATripIsWholeCycles() {
        XCTAssertEqual(Stops.lap(moving: 20, stops: 1), 140)
        XCTAssertEqual(Stops.lap(moving: 61, stops: 2), 280)
        for moving in stride(from: 1.0, through: 500, by: 7) {
            for stops in 0...4 {
                let lap = Stops.lap(moving: moving, stops: stops)
                XCTAssertEqual(lap.truncatingRemainder(dividingBy: 70), 0)
                XCTAssertGreaterThanOrEqual(lap, moving + Double(stops) * 70)
            }
        }
    }

    // MARK: Vehicles

    /// A line on a Hong Kong road, `at` its painted middle: no scooter box.
    private func line(_ at: Double, _ road: Map3DSignalTiming.Road, group: Int, speed: Double, region: Map3DStreetRegion = .hongKong) -> Stops.Line {
        Stops.Line(at: at, kind: .primary, region: region, window: .driving(road, group: group), speed: speed)
    }

    func testALoneVehicleStopsAtTheLineUntilGreen() throws {
        let line = line(100, .main, group: 0, speed: 10)
        let way = Stops.Lane(lines: [line], speed: 10, length: 200, room: 3)
        XCTAssertNil(way.track)
        // The painted line is 0.4 m deep: its near edge is what counts,
        // seen from the crossing the far one.
        XCTAssertEqual(line.junction.carStopLine, 100.2, accuracy: 1e-9)
        // Entering at 30 s its front reaches the line at 39.8 s, red (the
        // main road is green 0–32 s): it waits there until 70 s and a second.
        let car = Stops.Rider(kind: .car, half: 2.2, entry: 30, out: 0)
        let trip = way.trips([car])[0]
        let stood = try XCTUnwrap(trip.stood.first)
        XCTAssertEqual(stood.at, 98, accuracy: 1e-9)
        XCTAssertEqual(stood.from, 39.8, accuracy: 1e-9)
        XCTAssertEqual(stood.until, 71 + 10 / Stops.pulling / 2, accuracy: 1e-9)
        XCTAssertEqual(trip.end, stood.until + 10.2, accuracy: 1e-9)
        func place(_ trip: Stops.Lane.Trip, entry: Double, at time: Double) -> Double? {
            way.place(trip.stood[...], entry: entry, out: 0, end: trip.end, at: time)?.along
        }
        XCTAssertEqual(try XCTUnwrap(place(trip, entry: 30, at: 55)), 98, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(place(trip, entry: 30, at: 71)), 98, accuracy: 1e-9, "it goes a second after the green")
        XCTAssertGreaterThan(try XCTUnwrap(place(trip, entry: 30, at: 71.5)), 98)
        XCTAssertEqual(try XCTUnwrap(place(trip, entry: 30, at: 31)), 10, accuracy: 1e-9)
        // Entering at 0 s it is over the line at 10 s, green: it goes on.
        let green = way.trips([Stops.Rider(kind: .car, half: 2.2, entry: 0, out: 0)])[0]
        XCTAssertTrue(green.stood.isEmpty)
        XCTAssertEqual(green.end, 20, accuracy: 1e-9)
        // Gone once it leaves the lane, back at the trip's start a lap on.
        XCTAssertNil(place(green, entry: 0, at: 25))
        XCTAssertEqual(try XCTUnwrap(place(green, entry: 0, at: way.lap + 5)), 50, accuracy: 1e-9)
        // Too near the line at the amber (32 s) to stop: it goes on.
        for (entry, stops) in [(23.2, false), (23.9, true)] {
            XCTAssertEqual(way.trips([Stops.Rider(kind: .car, half: 2.2, entry: entry, out: 0)])[0].stood.isEmpty, !stops, "\(entry)")
        }
    }

    func testTheFirstOfATripQueuesBehindTheLastOfTheTripBefore() throws {
        // Two cars a second apart, the one behind on the trip before's end.
        let way = Stops.Lane(lines: [line(100, .main, group: 0, speed: 10)], speed: 10, length: 200, room: 3)
        let first = Stops.Rider(kind: .car, half: 2.2, entry: 30, out: 0), behind = Stops.Rider(kind: .car, half: 2.2, entry: 31.5 - way.lap, out: 0)
        let trips = way.trips([first, behind])
        let ahead = try XCTUnwrap(trips[0].stood.first), next = try XCTUnwrap(trips[1].stood.first)
        XCTAssertEqual(next.at, ahead.at - 2.2 - 2.0 - 2.2, accuracy: 1e-9)
        XCTAssertEqual(next.until + way.lap, ahead.until + 0.8, accuracy: 1e-9)
        for (a, b) in zip(trips, way.trips([first, behind])) { XCTAssertEqual(a.stood, b.stood) }
    }

    func testTheStreetsTrafficWaitsAtACrossroads() throws {
        var builder = builder(), taken = Set<Map3DScene.ChunkKey>()
        builder.addRoads([road(.primary, [(-300, 0), (0, 0), (300, 0)]), road(.secondary, [(0, -300), (0, 0), (0, 300)])], taking: &taken)
        let lanes = builder.streetLife.lanes
        XCTAssertFalse(lanes.isEmpty)
        // Each lane has a stop line each way, before the junction.
        for lane in lanes {
            XCTAssertEqual(lane.stops.count, 2, "\(lane.path.points.first!)")
            for stop in lane.stops {
                let middle = lane.path.length / 2
                XCTAssertEqual(stop.direction > 0, stop.at < middle)
                XCTAssertGreaterThan(abs(stop.at - middle), 10)
                XCTAssertLessThan(abs(stop.at - middle), 25)
            }
            let roads = Set(lane.stops.map(\.road))
            XCTAssertEqual(roads.count, 1)
            XCTAssertEqual(roads.first, abs(lane.path.points.last!.x - lane.path.points.first!.x) > 1 ? .main : .cross)
        }
        // The pavements cross the other road at its zebras, and walk with
        // their own road's little green man.
        let markings = Map3DRoadMarkings([road(.primary, [(-300, 0), (0, 0), (300, 0)]), road(.secondary, [(0, -300), (0, 0), (0, 300)])])
        for (kind, alongX) in [(Map3DBaseMap.RoadKind.primary, true), (.secondary, false)] {
            let off = kind.width(ramp: false) / 2 + Map3DScene.Builder.sidewalk(of: kind) / 2
            for side: Float in [1, -1] {
                let points = alongX ? [Map3DPoint(-300, 0, side * off), Map3DPoint(300, 0, side * off)]
                                    : [Map3DPoint(side * off, 0, -300), Map3DPoint(side * off, 0, 300)]
                let path = try XCTUnwrap(Map3DStreetLife.Path(points))
                let crossings = Map3DScene.Builder.pavementCrossings(path, crossings: markings.crossings)
                // Across the other road's arm on its side, kerb to kerb.
                XCTAssertEqual(crossings.count, 1, "\(kind) \(side)")
                let other = (alongX ? Map3DBaseMap.RoadKind.secondary : .primary).width(ramp: false)
                for crossing in crossings {
                    XCTAssertEqual(crossing.to - crossing.from, other, accuracy: 0.01)
                    XCTAssertEqual((crossing.to + crossing.from) / 2, 300, accuracy: 0.01)
                    XCTAssertEqual(crossing.road, alongX ? .main : .cross)
                }
            }
        }
        // A frame by the game's clock: vehicles stand at the stop lines
        // while the light is not green; without it, as before.
        let life = builder.streetLife
        let target = Map3DPoint(0, 0, 0)
        let group = Map3DSignalTiming.group(at: Point(x: 0, z: 0))
        // 50 s into the main road's cycle: the main road red.
        let second = Double(50 - Map3DSignalTiming.offset(group) + 70 * 1_000)
        let frame = life.frame(target: target, distance: 150, time: 0, detail: .full, activity: .init(), signals: second)
        XCTAssertGreaterThan(frame.vehicles, 0)
        let before = life.frame(target: target, distance: 150, time: 0, detail: .full, activity: .init())
        XCTAssertGreaterThan(before.vehicles, 0)
        // Along x (the main road) none is in the junction's middle now.
        let inJunction = frame.instances.filter { abs($0.transform[12]) < 8 && abs($0.transform[14]) < 3 && abs($0.transform[0]) > 0.9 }
        XCTAssertTrue(inJunction.isEmpty)
    }

    // MARK: Walkers

    func testAWalkerStepsOntoTheCrossingOnlyWhenTheGreenManIsLit() {
        let crossings = [Map3DStreetLife.Crossing(from: 40, to: 52, road: .main, group: 1),
                         Map3DStreetLife.Crossing(from: 130, to: 140, road: .cross, group: 2)]
        for seed in 0..<30 {
            let r = { (salt: Int32) in Double(map3DRandom(Int32(seed), 3, salt: salt)) }
            let phase = r(1) * 70, start = r(2) * 30
            let walk = Stops.Walk(route: Stops.Route(length: 200, crossings: crossings), start: start, pace: 0.98 + 0.52 * r(3), phase: phase, stepOff: 0.5)
            XCTAssertEqual(walk.lap.truncatingRemainder(dividingBy: 70), 0)
            XCTAssertLessThanOrEqual(walk.end(pace: walk.pace, phase: phase), walk.lap)
            XCTAssertEqual(walk.waits.count, 4)
            var last = walk.place(at: 0, phase: phase)
            XCTAssertEqual(last.at, start, accuracy: 1e-9)
            for step in 1...Int(walk.lap * 10) {
                let time = Double(step) / 10
                let place = walk.place(at: time, phase: phase)
                let moved = Stops.Lane.wrapped(place.at - last.at, walk.route.length)
                XCTAssertLessThanOrEqual(min(moved, walk.route.length - moved), 1.5 * 0.1 + 1e-6, "no jump at \(time)")
                // Onto a crossing (either way) only while it may go.
                for crossing in crossings {
                    let edges = [(Double(crossing.from), true), (2 * 200 - Double(crossing.to), false)]
                    for (edge, _) in edges {
                        let before = Stops.Lane.wrapped(edge - last.at, walk.route.length), after = Stops.Lane.wrapped(place.at - edge, walk.route.length)
                        guard before > 0, before < 1, after < 1, after > 0 else { continue }
                        let window = Stops.Window.walking(crossing.road, group: crossing.group)
                        XCTAssertTrue(window.isOpen(at: phase + time) || window.isOpen(at: phase + time - 1.2), "seed \(seed) at \(time)")
                    }
                }
                last = place
            }
            // Back where it set out at the end of its trip.
            XCTAssertEqual(walk.place(at: walk.lap - 0.01, phase: phase).at, start, accuracy: 1e-6)
        }
    }

    func testTheSameEveryTimeAndStillWithReduceMotion() {
        var builder = builder(), taken = Set<Map3DScene.ChunkKey>()
        builder.addRoads([road(.primary, [(-300, 0), (0, 0), (300, 0)]), road(.secondary, [(0, -300), (0, 0), (0, 300)])], taking: &taken)
        let life = builder.streetLife
        let target = Map3DPoint(0, 0, 0)
        let a = life.frame(target: target, distance: 150, time: 12, detail: .full, activity: .init(), signals: 123_456.5)
        let b = life.frame(target: target, distance: 150, time: 99, detail: .full, activity: .init(), signals: 123_456.5)
        // Places by the game's clock alone (the real one only turns legs).
        XCTAssertEqual(a.instances.filter { $0.model != Map3DStreetLife.models[.walking] && $0.model != Map3DStreetLife.models[.standing] }.map(\.transform),
                       b.instances.filter { $0.model != Map3DStreetLife.models[.walking] && $0.model != Map3DStreetLife.models[.standing] }.map(\.transform))
        // Reduce Motion: as before, everyone where they stand at the start.
        let still = life.frame(target: target, distance: 150, time: 12, still: true, detail: .full, activity: .init(), signals: 123_456.5)
        let before = life.frame(target: target, distance: 150, time: 0, still: true, detail: .full, activity: .init())
        XCTAssertEqual(still.instances.map(\.transform), before.instances.map(\.transform))
    }

    /// The screenshots' junction stands paused at 10:00 and at 20:00, at a
    /// speed whose signals change, so its traffic waits at the lights.
    func testTheScreenshotScenesStandAtTheirHourWithTheLightsChanging() {
        for (scene, hour) in [(ScreenshotScene.streetStop, 10), (.streetStopNight, 20)] {
            let world = scene.make(in: .english)
            XCTAssertTrue(world.clock.isPaused, "\(scene)")
            XCTAssertEqual(world.clock.now.seconds % GameTime.secondsPerDay, Int64(hour * 3_600), "\(scene)")
            XCTAssertTrue(Map3DSignalTiming.changes(at: world.clock.runningSpeed), "\(scene)")
        }
    }
}
