import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2351: the street traffic queues at its signals by decision 2345's
/// rules, in the scooter box as it is painted. `street_queue_ios.txt` holds
/// what this code gives on the test's own roads; Android's
/// `Map3DStreetQueueTest` lays the same roads and must give the same.
final class Map3DStreetQueueTests: XCTestCase {
    private typealias Rules = Map3DTrafficSignalQueue
    private typealias Stops = Map3DStreetStops

    // MARK: The roads

    /// A straight road (the first of a town's is the one looked at).
    private struct Road {
        let kind: Map3DBaseMap.RoadKind
        let ax: Double, az: Double, bx: Double, bz: Double
        var half: Float { kind.width(ramp: false) / 2 }
    }

    private struct Town {
        let name: String
        let area: Map3DTrafficArea
        let roads: [Road]

        var region: Map3DStreetRegion {
            switch area {
            case .taipei, .taiwan: .taiwan
            case .kansai, .kyushu: .japan
            case .hongKong: .hongKong
            case .finland, .finlandSummer: .finland
            }
        }
    }

    /// Roads across the one from (ax, az) the way (dx, dz), each `at` metres
    /// along it, turned `degrees` from it.
    private static func town(_ name: String, _ area: Map3DTrafficArea, from a: (Double, Double), way: Double, length: Double,
                             _ crossings: [(at: Double, degrees: Double, kind: Map3DBaseMap.RoadKind)]) -> Town {
        let dx = cos(way * .pi / 180), dz = sin(way * .pi / 180)
        var roads = [Road(kind: .primary, ax: a.0, az: a.1, bx: a.0 + dx * length, bz: a.1 + dz * length)]
        for crossing in crossings {
            let x = a.0 + dx * crossing.at, z = a.1 + dz * crossing.at, turn = (way + crossing.degrees) * .pi / 180
            roads.append(Road(kind: crossing.kind, ax: x - cos(turn) * 150, az: z - sin(turn) * 150, bx: x + cos(turn) * 150, bz: z + sin(turn) * 150))
        }
        return Town(name: name, area: area, roads: roads)
    }

    /// North is −z: the ways go east, south, west and between.
    private static let towns = [
        town("taipeiSlant", .taipei, from: (-250, 20), way: 0, length: 520, [(170, 50, .trunk), (360, 90, .secondary)]),
        town("taipeiSouth", .taipei, from: (30, -240), way: 90, length: 480, [(150, 90, .primary), (330, 120, .tertiary)]),
        town("taiwanShort", .taiwan, from: (200, 40), way: 180, length: 400, [(120, 90, .secondary), (205, 90, .secondary), (290, 90, .tertiary)]),
        town("osaka", .kansai, from: (-200, -200), way: 45, length: 560, [(140, 90, .secondary), (240, 90, .tertiary), (400, 60, .primary)]),
        town("hongKong", .hongKong, from: (240, 180), way: 215, length: 500, [(160, 110, .primary), (320, 90, .secondary)]),
        town("rovaniemi", .finlandSummer, from: (0, 230), way: -80, length: 450, [(220, 65, .primary)]),
        // Under 45° iOS takes both roads for one main road: the lines only.
        town("taipeiSharp", .taipei, from: (-200, 0), way: 0, length: 400, [(200, 25, .primary)]),
    ]

    private static let everywhere = Map3DBaseMap.Bounds(minX: -10_000, minZ: -10_000, maxX: 10_000, maxZ: 10_000)

    private func path(_ road: Road) throws -> Map3DStreetLife.Path {
        try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(Float(road.ax), 0, Float(road.az)), Map3DPoint(Float(road.bx), 0, Float(road.bz))]))
    }

    /// The stop lines painted on a town's first road, and it as a lane.
    private func lane(_ town: Town) throws -> Map3DStreetLife.Lane { try laid(town).lane }

    private func laid(_ town: Town) throws -> (lane: Map3DStreetLife.Lane, markings: Map3DRoadMarkings) {
        let main = town.roads[0], length = hypot(main.bx - main.ax, main.bz - main.az)
        typealias Point = Map3DBaseMap.Point
        var points = [Point(x: main.ax, z: main.az)]
        var roads: [Map3DBaseMap.Road] = []
        for cross in town.roads.dropFirst() {
            let middle = Point(x: (cross.ax + cross.bx) / 2, z: (cross.az + cross.bz) / 2)
            points.append(middle)
            roads.append(Map3DBaseMap.Road(kind: cross.kind, isRamp: false, points: [Point(x: cross.ax, z: cross.az), middle, Point(x: cross.bx, z: cross.bz)],
                                           bounds: Self.everywhere))
        }
        points.append(Point(x: main.bx, z: main.bz))
        points.sort { hypot($0.x - main.ax, $0.z - main.az) < hypot($1.x - main.ax, $1.z - main.az) }
        roads.insert(Map3DBaseMap.Road(kind: main.kind, isRamp: false, points: points, bounds: Self.everywhere), at: 0)
        let markings = Map3DRoadMarkings(roads, region: town.region), path = try path(main)
        XCTAssertEqual(Double(path.length), length, accuracy: 1e-3)
        var lane = Map3DStreetLife.Lane(path: path, half: main.half, twoWay: true, speed: min(15, max(4.5, 50 * 0.8 / 3.6)), perHundred: 4, scooters: true,
                                        seed: (Int32(main.ax.rounded()), Int32(main.az.rounded())), buses: true)
        lane.taipei = town.area == .taipei
        lane.kyushu = town.area == .kyushu
        lane.summer = town.area == .finlandSummer
        XCTAssertEqual(Map3DTrafficArea(town.region, lane: lane), town.area)
        lane.stops = Map3DScene.Builder.laneStops(path, stops: markings.stops)
        return (lane, markings)
    }

    // MARK: The whole of every trip

    /// Half a vehicle's width as drawn, metres, at the most.
    private static func halfWidth(_ kind: Rules.QueueClass) -> Double { kind == .scooter ? 0.34 : kind == .car ? 0.93 : 1.28 }

    /// What was seen of the trips, and what of it should never be.
    private struct Tally {
        var stood = 0, boxed = 0, broken: [String] = []
        mutating func add(_ text: @autoclosure () -> String) { if broken.count < 5 { broken.append(text()) } }
    }

    /// How deep two boxes, each its middle, half length, half width and
    /// slope, are in one another (0 when apart).
    private static func overlap(_ a: (Double, Double, Double, Double, Double), _ b: (Double, Double, Double, Double, Double)) -> Double {
        var least = Double.infinity
        for slope in [a.4, b.4] {
            let size = (1 + slope * slope).squareRoot(), axis = (1 / size, slope / size)
            for way in [axis, (-axis.1, axis.0)] {
                func reach(_ c: (Double, Double, Double, Double, Double)) -> Double {
                    let size = (1 + c.4 * c.4).squareRoot(), along = (1 / size, c.4 / size)
                    return c.2 * abs(along.0 * way.0 + along.1 * way.1) + c.3 * abs(-along.1 * way.0 + along.0 * way.1)
                }
                let off = abs((a.0 - b.0) * way.0 + (a.1 - b.1) * way.1)
                least = min(least, reach(a) + reach(b) - off)
            }
        }
        return max(least, 0)
    }

    /// Steps through a whole lap: nobody runs into another, crosses a line
    /// at red it could stop at, stands on a crossing or in the box who may
    /// not, jumps, goes back or slides.
    private func follow(_ schedule: Stops.Schedule, step: Double = 0.1, into tally: inout Tally, name: String) {
        let way = schedule.way, count = schedule.riders.count
        func kind(_ rider: Int) -> Rules.QueueClass { schedule.riders[rider].kind }
        func half(_ rider: Int) -> Double { schedule.riders[rider].half }
        func box(_ rider: Int, _ place: Stops.Place) -> (Double, Double, Double, Double, Double) {
            (place.along, place.out, half(rider), Self.halfWidth(kind(rider)), place.turn)
        }
        if !schedule.fits { tally.add("\(name): a trip outlasts its lap") }
        if schedule.count > 1, !schedule.keepsClear { tally.add("\(name): a queue reaches over the junction behind it") }
        var last = (0..<count).map { schedule.place($0, at: 0) }
        // Each rider's front and speed as each line's light last left green.
        var amber = [Int: (front: Double, speed: Double)]()
        for tick in 1...Int((way.lap / step).rounded()) {
            let time = Double(tick) * step, now = (0..<count).map { schedule.place($0, at: time) }
            let order = now.indices.filter { (now[$0]?.along ?? -1) > 0 }.sorted { now[$0]!.along < now[$1]!.along }
            for (rank, a) in order.enumerated() {
                for b in order[(rank + 1)...] {
                    let apart = now[b]!.along - now[a]!.along
                    if apart > 16 { break }
                    guard apart < half(a) + half(b) + 1 else { continue }
                    let deep = Self.overlap(box(a, now[a]!), box(b, now[b]!))
                    if deep > 0.02 { tally.add("\(name) at \(time): \(kind(a)) \(a) \(now[a]!) is \(deep) into \(kind(b)) \(b) \(now[b]!)") }
                }
            }
            for rider in now.indices {
                guard let here = now[rider], let was = last[rider] else { continue }
                for (number, line) in way.lines.enumerated() where line.window.isOpen(at: time - step) && !line.window.isOpen(at: time) {
                    amber[rider * 64 + number] = (here.along + half(rider), (here.along - was.along) / step)
                }
                guard was.along > 0 else { continue }
                let moved = here.along - was.along, front = here.along + half(rider), name = "\(name) at \(time): \(kind(rider)) \(rider)"
                if moved > way.speed * step + 1e-6 || moved < -1e-9 { tally.add("\(name) moves \(moved)") }
                if abs(here.out - was.out) > 1.45 * moved + 1e-6 { tally.add("\(name) slides \(here.out - was.out) in \(moved)") }
                for (number, line) in way.lines.enumerated() {
                    let key = rider * 64 + number, junction = line.junction
                    // A scooter may roll through an empty box before it.
                    let own = kind(rider) == .scooter ? junction.frontLine : junction.carStopLine
                    if was.along + half(rider) <= own + 1e-6, front > own + 1e-6, !line.window.isOpen(at: time - step / 2) {
                        // The light changes within a step: so much is let go.
                        let at = amber[key] ?? (-.infinity, 0)
                        if !Rules.shouldProceedOnYellow(speed: at.speed + 3 * step, distanceToStopLine: junction.carStopLine - at.front - 3 * step) {
                            tally.add("\(name) crosses line \(number) at red, at amber \(at) of \(own)")
                        }
                    }
                    guard moved == 0 else { continue }
                    // The first of a queue may be longer than a short block.
                    let isFirst = way.lines.contains { abs($0.junction.carStopLine - front) < 1e-6 }
                    if front > junction.frontLine + 1e-6, front < junction.crosswalkEnd || here.along - half(rider) < line.clear - 1e-6 && !isFirst {
                        tally.add("\(name) stands on crossing \(number)")
                    }
                    if junction.hasScooterBox, front > junction.carStopLine + 1e-6, front <= junction.frontLine + 1e-6 {
                        // Its tail by the stop line's back edge at the farthest.
                        if kind(rider) != .scooter || here.along - half(rider) < junction.carStopLine - Map3DRoadMarkings.stopDepth - 1e-6
                            || abs(here.out) + Self.halfWidth(.scooter) > junction.laneWidth / 2 { tally.add("\(name) is not in its box at \(here)") }
                    }
                }
                if moved == 0 { tally.stood += 1 }
            }
            for line in way.lines where line.junction.hasScooterBox {
                let inside = order.count { rider in
                    let front = now[rider]!.along + half(rider)
                    return now[rider] == last[rider] && front > line.junction.carStopLine + 1e-6 && front <= line.junction.frontLine + 1e-6
                }
                tally.boxed = max(tally.boxed, inside)
                if inside > line.junction.scooterCapacity { tally.add("\(name) at \(time): \(inside) in the box") }
            }
            last = now
        }
    }

    func testNobodyRunsIntoAnotherOnTheTownsRoads() throws {
        for town in Self.towns {
            let lane = try lane(town)
            XCTAssertTrue(Map3DStreetLife.schedules(of: lane, region: town.region, density: .none).isEmpty)
            for density in Map3DTrafficDensity.allCases where density != .none {
                var tally = Tally()
                let schedules = Map3DStreetLife.schedules(of: lane, region: town.region, density: density)
                XCTAssertEqual(schedules.count, 2)
                for schedule in schedules { follow(schedule, into: &tally, name: "\(town.name) \(density) \(schedule.direction)") }
                XCTAssertEqual(tally.broken, [])
                XCTAssertGreaterThan(tally.stood, 1_000, "most wait somewhere")
                if town.region == .taiwan { XCTAssertGreaterThan(tally.boxed, 3, "\(town.name) \(density)") }
            }
        }
    }

    /// Roads of every class in every region, their junctions anywhere from
    /// 45 m apart, by `seed`: the 160 of them, or those of `numbers`.
    private func schedulesOnAnyRoad(seed: UInt64, numbers: ClosedRange<Int> = 0...159, _ body: (Stops.Schedule, String) -> Void) throws {
        var state = seed
        func next(_ range: Range<Int>) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + Int((state >> 33) % UInt64(range.count))
        }
        for number in 0...numbers.upperBound {
            let region = [Map3DStreetRegion.taiwan, .taiwan, .japan, .hongKong, .finland][number % 5]
            let kind = [Map3DBaseMap.RoadKind.primary, .secondary, .tertiary, .trunk][next(0..<4)], half = kind.width(ramp: false) / 2
            let before = Map3DRoadMarkings.approach(clear: Double(next(35..<90)) / 10, boxed: Rules.hasScooterBox(kind, in: region)).stop
            var stops: [Map3DStreetLife.Stop] = [], at = Double(next(60..<200))
            for _ in 0..<next(1..<5) {
                let group = next(0..<4), road: Map3DSignalTiming.Road = next(0..<2) == 0 ? .main : .cross
                stops.append(Map3DStreetLife.Stop(at: Float(at - before), direction: 1, road: road, group: group, kind: kind))
                stops.append(Map3DStreetLife.Stop(at: Float(at + before), direction: -1, road: road, group: group, kind: kind))
                at += Double(next(45..<260))
            }
            let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(Float(at), 0, 0)]))
            var lane = Map3DStreetLife.Lane(path: path, half: half, twoWay: next(0..<8) > 0, speed: Float(next(45..<150)) / 10, perHundred: Float(next(10..<60)) / 10,
                                            scooters: true, seed: (Int32(number * 977), 7), buses: next(0..<2) == 0)
            lane.taipei = number % 2 == 0
            lane.stops = stops
            let density = [Map3DTrafficDensity.sparse, .normal, .busy][next(0..<3)]
            guard numbers.contains(number) else { continue }
            for schedule in Map3DStreetLife.schedules(of: lane, region: region, density: density) {
                body(schedule, "\(number) \(region) \(kind) \(density) \(schedule.direction) at \(lane.speed)")
            }
        }
    }

    /// By a fixed seed; another with `STREET_QUEUE_SEED`.
    func testNobodyRunsIntoAnotherOnAnyRoad() throws {
        var broken: [String] = [], full = 0, seen = 0
        try schedulesOnAnyRoad(seed: ProcessInfo.processInfo.environment["STREET_QUEUE_SEED"].flatMap(UInt64.init) ?? 2_351) { schedule, name in
            var tally = Tally()
            follow(schedule, step: 0.25, into: &tally, name: name)
            broken += tally.broken.prefix(1)
            seen += 1
            if tally.boxed == 6 { full += 1 }
        }
        XCTAssertEqual(broken, [])
        // Some 30 or more, by the seed.
        XCTAssertGreaterThan(full, 20, "boxes that fill")
        XCTAssertGreaterThan(seen, 280)
    }

    /// Roads on which one scooter came to rest before the one it follows and
    /// ran into it: between two lines too near one another to get up to
    /// speed, and the second of two side by side in a long queue.
    func testAScooterRestsNoSoonerThanTheOneAhead() throws {
        for (seed, number) in [(UInt64(2_099_811), 51), (2_199_802, 30), (1_036_799_555, 121), (298_607_893, 56), (1_168_643_598, 1)] {
            var tally = Tally()
            try schedulesOnAnyRoad(seed: seed, numbers: number...number) { schedule, name in follow(schedule, step: 0.25, into: &tally, name: name) }
            XCTAssertEqual(tally.broken, [], "\(seed)")
            XCTAssertGreaterThan(tally.stood, 1_000)
        }
    }

    // MARK: The paint

    /// Every scooter of the box is wholly within the white frame painted
    /// there and the cars stop behind it.
    func testTheBoxIsThePaintedOne() throws {
        for kind in [Map3DBaseMap.RoadKind.primary, .secondary, .tertiary] {
            let town = Town(name: "\(kind)", area: .taiwan, roads: [Road(kind: kind, ax: -250, az: 0, bx: 250, bz: 0), Road(kind: .primary, ax: 0, az: -150, bx: 0, bz: 150)])
            let (lane, markings) = try laid(town)
            // The frame of the traffic going +x: x of its two ends, z of its sides.
            let marks = markings.marks.filter { $0.kind == .scooterBox(turn: false) && $0.along.x > 0.99 }
            XCTAssertEqual(marks.count, 3)
            let near = marks.map { $0.centre.x - $0.length / 2 }.min()!, far = marks.map { $0.centre.x + $0.length / 2 }.max()!
            let inner = marks.map { $0.centre.z - $0.width / 2 }.min()!, outer = marks.map { $0.centre.z + $0.width / 2 }.max()!
            let stop = try XCTUnwrap(markings.marks.first { $0.kind == .stopLine && $0.along.x > 0.99 })
            let crossing = try XCTUnwrap(markings.marks.first { $0.kind == .crosswalk && $0.along.x > 0.99 })
            XCTAssertEqual(far - near, 4, accuracy: 1e-9)
            XCTAssertEqual(near, stop.centre.x + stop.length / 2, accuracy: 1e-9, "from the cars' line on")
            let carSide = Double(Map3DStreetLife.sides(of: lane).car)
            var boxed = 0, cars = 0
            for schedule in Map3DStreetLife.schedules(of: lane, density: .busy) where schedule.direction > 0 {
                XCTAssertEqual(schedule.way.lines[0].junction.frontLine - 250, far, accuracy: 1e-4)
                XCTAssertEqual(schedule.way.lines[0].junction.carStopLine - 250, near, accuracy: 1e-4)
                for (rider, one) in schedule.riders.enumerated() {
                    for stand in schedule.stands(rider) {
                        let front = stand.at + one.half - 250
                        XCTAssertLessThanOrEqual(front, crossing.centre.x - crossing.length / 2 - Map3DRoadMarkings.stopGap + 1e-4, "off the crossing")
                        guard front > near + 1e-4 else {
                            if one.kind != .scooter { cars += 1 }
                            continue
                        }
                        boxed += 1
                        XCTAssertEqual(one.kind, .scooter)
                        // Two rows are 4.4 m: the frame and the depth of the cars' line, which is its back.
                        XCTAssertGreaterThanOrEqual(front - 2 * one.half, stop.centre.x - stop.length / 2 - 1e-4)
                        XCTAssertGreaterThan(carSide + stand.out - Self.halfWidth(.scooter), inner)
                        XCTAssertLessThan(carSide + stand.out + Self.halfWidth(.scooter), outer)
                    }
                }
            }
            XCTAssertGreaterThan(boxed, 5)
            XCTAssertGreaterThan(cars, 5)
        }
    }

    /// The queue at a line is decision 2345's: who stands where and goes
    /// when, for those already waiting as the green comes on.
    func testTheQueueIsTheRules() {
        for (region, kinds) in [(Map3DStreetRegion.taiwan, "sscshcsssc"), (.hongKong, "chcs"), (.japan, "hcch"), (.finland, "ccc")] {
            let line = Stops.Line(at: 200, kind: .primary, region: region, window: .driving(.main, group: 0), speed: 11)
            let way = Stops.Lane(lines: [line], speed: 11, length: 400, room: 2.25)
            // Red from 32 s: all reach the line between 36 and 60 s.
            let fleet = kinds.map { $0 == "s" ? Rules.QueueClass.scooter : $0 == "c" ? .car : .heavy }
            let riders = fleet.enumerated().map { number, kind in
                Stops.Rider(kind: kind, half: kind.defaultHalfLength, entry: 36 + 2.4 * Double(number) - 200 / 11, out: kind == .scooter ? way.track ?? 1.1 : 0)
            }
            let trips = way.trips(riders)
            var junction = line.junction
            junction.light = .green
            let placed = Rules.solve(fleet.map { Rules.Vehicle($0) }, at: junction)
            var boxed: [Double] = []
            for one in placed {
                guard let stand = trips[one.index].stood.first else { return XCTFail("\(region) \(one.index) does not stop") }
                XCTAssertEqual(stand.at, one.positionAlongLane, accuracy: 1e-9, "\(region) \(one.index)")
                if one.isInScooterBox { boxed.append(stand.out) } else { XCTAssertEqual(stand.out, one.queueClass == .scooter && way.track == nil ? 1.1 : 0) }
                XCTAssertEqual(stand.until - stand.pull, 70 + one.launchDelaySeconds, accuracy: 1e-9, "\(region) \(one.index)")
            }
            // The same places across the box, taken from the far side in.
            XCTAssertEqual(boxed.sorted(), placed.filter(\.isInScooterBox).map(\.lateralOffset).sorted())
        }
    }

    /// 180, 90 and none: the frame's limits hold with the queue, at `60×` by
    /// half and never by a bus.
    func testTheLimitsHold() throws {
        for town in Self.towns.prefix(6) {
            var life = Map3DStreetLife()
            life.region = town.region
            var lanes: [Map3DStreetLife.Lane] = []
            for density in Map3DTrafficDensity.allCases {
                var lane = try lane(town)
                lane.schedules = Map3DStreetLife.schedules(of: lane, region: town.region, density: density)
                lanes.append(lane)
                life.lanes = [Map3DStreetLife.Lane](repeating: lane, count: 8)
                life.density = density
                for (detail, most) in [(Map3DStreetDetail.full, 180), (.reduced, 90)] {
                    let limits = Map3DStreetLimits(detail)
                    XCTAssertEqual(limits.vehicles, most)
                    for speed in [GameSpeed.x1, .x60] {
                        let scaled = limits.scaledForSpeed(speed), path = lane.path
                        XCTAssertEqual(scaled.vehicles, speed == .x60 ? most / 2 : most)
                        XCTAssertEqual(scaled.buses, limits.buses)
                        let frame = life.frame(target: path.at(path.length / 2).point, distance: 500, time: 77.25, detail: detail, activity: .init(),
                                               limits: scaled, signals: speed == .x60 ? nil : 5_000.5)
                        XCTAssertLessThanOrEqual(frame.vehicles, scaled.vehicles)
                        XCTAssertLessThanOrEqual(frame.buses, scaled.buses)
                        if density == .none { XCTAssertEqual(frame.vehicles, 0) } else { XCTAssertGreaterThan(frame.vehicles, 20) }
                    }
                }
            }
        }
    }

    // MARK: Beside Android

    private static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Android/app/src/test/resources/street_queue_ios.txt")

    /// `R` the towns' roads, `X` the first one's stop lines, `Q` its
    /// schedules, `P` where each vehicle's front is, how far out and how it
    /// is turned, `F` whole frames at 1× and 60×.
    private func rows() throws -> [String] {
        func text(_ value: Double) -> String { String(format: "%.6f", value) }
        var rows: [String] = []
        for town in Self.towns {
            for road in town.roads {
                rows.append("R \(town.name) \(town.area) \(text(road.ax)) \(text(road.az)) \(text(road.bx)) \(text(road.bz)) \(road.half)")
            }
            var lane = try lane(town)
            for stop in lane.stops { rows.append("X \(town.name) \(stop.at) \(Int(stop.direction)) \(stop.road) \(stop.group)") }
            guard town.name != "taipeiSharp" else { continue }
            for density in Map3DTrafficDensity.allCases {
                lane.schedules = Map3DStreetLife.schedules(of: lane, region: town.region, density: density)
                for schedule in lane.schedules {
                    let name = "\(town.name) \(density) \(Int(schedule.direction))"
                    rows.append("Q \(name) \(schedule.count) \(schedule.riders.count) \(schedule.way.lap)")
                    for time in stride(from: 3.7, to: schedule.way.lap, by: 23.3) {
                        rows.append("P \(name) \(time) " + schedule.riders.indices.compactMap { rider in
                            schedule.place(rider, at: time).map { place in
                                "\(rider):" + [place.along + schedule.riders[rider].half, place.out, place.turn].map { String(format: "%.5f", $0) }.joined(separator: ":")
                            }
                        }.joined(separator: " "))
                    }
                }
                var life = Map3DStreetLife()
                life.region = town.region
                life.lanes = [lane]
                life.density = density
                for speed in [GameSpeed.x1, .x60] {
                    let middle = lane.path.at(lane.path.length / 2).point
                    let frame = life.frame(target: middle, distance: 300, time: 77.25, detail: .full, activity: .init(),
                                           limits: Map3DStreetLimits(.full).scaledForSpeed(speed), signals: speed == .x60 ? nil : 5_000.5)
                    rows.append("F \(town.name) \(density) \(speed == .x60 ? 60 : 1) \(frame.vehicles) \(frame.buses) " + frame.instances.map {
                        [$0.transform[12], $0.transform[14], $0.transform[0], $0.transform[2]].map { String(format: "%.4f", $0) }.joined(separator: ":")
                    }.sorted().joined(separator: " "))
                }
            }
        }
        return rows
    }

    /// Each number within a tenth of a millimetre. To write the file anew
    /// after a change of the rules, run with `STREET_QUEUE_WRITE=1`.
    func testTheSameAsAndroids() throws {
        let made = try rows()
        if ProcessInfo.processInfo.environment["STREET_QUEUE_WRITE"] != nil {
            try (made.joined(separator: "\n") + "\n").write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        let told = try String(contentsOf: Self.fixture, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(made.count, told.count)
        for (a, b) in zip(made, told) where a != b {
            let a = a.split { $0 == " " || $0 == ":" }, b = b.split { $0 == " " || $0 == ":" }
            XCTAssertTrue(a.count == b.count && zip(a, b).allSatisfy { x, y in
                x == y || Double(x).flatMap { x in Double(y).map { abs(x - $0) < 1e-4 } } ?? false
            }, "\(b.prefix(5))")
        }
    }
}
