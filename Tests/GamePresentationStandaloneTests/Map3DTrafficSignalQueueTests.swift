import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2345: the queue at a signal and Taiwan's scooter box. Android's
/// `Map3DTrafficSignalQueueEngineTest` has the same tests and the same
/// ``golden`` table, and fails when the two tables differ.
final class Map3DTrafficSignalQueueTests: XCTestCase {
    private typealias Queue = Map3DTrafficSignalQueue
    private typealias Vehicle = Map3DTrafficSignalQueue.Vehicle

    private func junction(_ region: Map3DStreetRegion = .taiwan, _ kind: Map3DBaseMap.RoadKind = .primary, width: Double = 3.2,
                          light: Map3DSignalTiming.Light = .red, elapsed: Double = 0) -> Queue.Junction {
        Queue.Junction(region: region, kind: kind, laneWidth: width, crosswalkStart: 100, speed: 11, light: light, elapsed: elapsed)
    }

    private func scooters(_ count: Int) -> [Vehicle] { Array(repeating: Vehicle(.scooter), count: count) }

    // MARK: The classes

    func testEachClassStandsAndGoesAsItsKind() {
        func check(_ kind: Queue.QueueClass, _ gap: Double, _ reaction: Double, _ first: Double, _ half: Double) {
            XCTAssertEqual([kind.stoppingGap, kind.reactionDelay, kind.firstStartDelay, kind.defaultHalfLength], [gap, reaction, first, half])
        }
        check(.scooter, 0.8, 0.3, 0.6, 0.9)
        check(.car, 2.0, 0.8, 1.0, 2.2)
        check(.heavy, 3.0, 1.2, 1.4, 5.2)
        XCTAssertEqual([Queue.braking, Queue.pulling], [3.0, 2.2])
        XCTAssertEqual(Vehicle(.heavy, halfLength: 6.04).halfLength, 6.04)
    }

    func testEveryStreetModelHasItsClass() {
        let heavy: Set<Map3DStreetModel> = [.bus, .lowFloorBus, .coachBus, .midiBus, .doubleDecker, .minibus, .garbageTruck, .recyclingTruck]
        let onFoot: Set<Map3DStreetModel> = [.walking, .standing, .commuterWalking, .commuterStanding]
        for model in Map3DStreetModel.allCases {
            let expected: Queue.QueueClass? = onFoot.contains(model) ? nil : heavy.contains(model) ? .heavy : model.isScooter ? .scooter : .car
            XCTAssertEqual(Queue.queueClass(of: model), expected, model.rawValue)
        }
        let lorries: Set<Map3DStreetVehiclesWaveB1.Kind> = [.fireTruck, .boxTruck, .semiFlatbed, .towTruck, .dumpTruck]
        for kind in [.ambulance, .logisticsVan, .sedanFar, .compactFar] + Array(lorries) {
            XCTAssertEqual(Queue.queueClass(ofLength: Double(kind.size().length)), lorries.contains(kind) ? .heavy : .car, kind.rawValue)
        }
    }

    // MARK: Flow

    func testTheMeanReactionIsTheMixs() {
        XCTAssertEqual(Queue.averageReactionDelay(for: [.scooter, .car, .heavy, .car]), 3.1 / 4, accuracy: 1e-12)
        XCTAssertEqual(Queue.averageReactionDelay(for: []), 0.8)
    }

    /// What a cycle brings at the headway is over the line before the
    /// shorter green ends, so nobody is left for the next.
    func testAGreenClearsWhatACycleBrings() {
        let mixes: [[Queue.QueueClass]] = [[.scooter], [.car], [.heavy], [.scooter, .car], [.scooter, .scooter, .car, .heavy], [.heavy, .car, .car]]
        for region in [Map3DStreetRegion.taiwan, .hongKong] {
            for speed in [4.5, 8, 11, 15.0] {
                for mix in mixes {
                    let count = Int(Double(Map3DSignalTiming.cycle) / Queue.effectiveHeadway(speed: speed, classes: mix))
                    XCTAssertGreaterThan(count, 0)
                    var at = junction(region, light: .green, elapsed: Double(Map3DPedestrianSignal.window(.cross).count))
                    at.speed = speed
                    let placed = Queue.solve((0..<count).map { Vehicle(mix[$0 % mix.count]) }, at: at)
                    XCTAssertEqual(placed.count, count)
                    for one in placed { XCTAssertLessThan(one.distanceToStopLine, 0, "\(region) \(speed) \(mix) \(one.index)") }
                }
            }
        }
    }

    // MARK: Amber

    func testAVehicleThatCannotStopGoesOnAtAmber() {
        // 12 m/s needs 24 m.
        XCTAssertFalse(Queue.shouldProceedOnYellow(speed: 12, distanceToStopLine: 24))
        XCTAssertFalse(Queue.shouldProceedOnYellow(speed: 12, distanceToStopLine: 24.001))
        XCTAssertTrue(Queue.shouldProceedOnYellow(speed: 12, distanceToStopLine: 23.999))
        XCTAssertFalse(Queue.shouldProceedOnYellow(speed: 0, distanceToStopLine: 0.001))
        XCTAssertTrue(Queue.shouldProceedOnYellow(speed: 0, distanceToStopLine: 0))
        XCTAssertTrue(Queue.shouldProceedOnYellow(speed: 0, distanceToStopLine: -1))
        XCTAssertFalse(Queue.shouldProceedOnYellow(speed: 12, distanceToStopLine: 13, braking: 6))
    }

    func testNobodyPassesOneThatStoppedAtAmber() {
        // The cars' line is at 94. The first is 6 m from it, the second could
        // stop; the third could not, but the second is in its way.
        let fleet = [Vehicle(.car, coming: (94 - 6 - 2.2, 12)), Vehicle(.car, coming: (94 - 30 - 2.2, 12)), Vehicle(.car, coming: (94 - 40 - 2.2, 20))]
        let placed = Queue.solve(fleet, at: junction(light: .amber, elapsed: 1))
        XCTAssertEqual(placed.map(\.state), [.proceeding, .waiting, .waiting])
        XCTAssertEqual(placed[0].positionAlongLane, 94 - 6 - 2.2 + 12, accuracy: 1e-9)
        // Over the line at red it goes on too; short of it, it stops.
        let red = Queue.solve([Vehicle(.car, coming: (92, 5)), Vehicle(.car, coming: (80, 12))], at: junction(elapsed: 1))
        XCTAssertEqual(red.map(\.state), [.proceeding, .waiting])
    }

    // MARK: Taipei

    /// Four scooters, three cars and a bus, whichever order they came in.
    func testTaipeisWaveOfStarts() {
        let cars = Array(repeating: Vehicle(.car), count: 3), bus = [Vehicle(.heavy, isBus: true)]
        let lined = Queue.solve(scooters(4) + cars + bus, at: junction())
        let wave = [0.6, 0.6, 0.6, 0.9, 1.9, 2.7, 3.5, 4.7]
        for (one, delay) in zip(lined, wave) { XCTAssertEqual(one.launchDelaySeconds, delay, accuracy: 0.01, "\(one.index)") }
        XCTAssertEqual(lined.map(\.isInScooterBox), [true, true, true, true, false, false, false, false])
        // The box's front is 2 m from the crossing, the cars' line 4 m behind
        // it; the second row's tail is 4.4 m back and the first car keeps 2 m.
        let places = [97.1, 97.1, 97.1, 94.5, 89.4, 83, 76.6, 66.2]
        for (one, place) in zip(lined, places) { XCTAssertEqual(one.positionAlongLane, place, accuracy: 1e-9, "\(one.index)") }
        // From the kerb: 3.2 m between three.
        for (one, side) in zip(lined, [3.2 / 3, 0, -3.2 / 3, 3.2 / 3, 0]) { XCTAssertEqual(one.lateralOffset, side, accuracy: 1e-9) }

        let filtered = Queue.solve(cars + bus + scooters(4), at: junction())
        XCTAssertEqual(filtered[0].positionAlongLane, 89.4, accuracy: 1e-9)
        for (one, delay) in zip(filtered, [1.9, 2.7, 3.5, 4.7, 0.6, 0.6, 0.6, 0.9]) { XCTAssertEqual(one.launchDelaySeconds, delay, accuracy: 0.01) }
    }

    func testWithoutScootersTheFirstGoesByItsOwnClass() {
        XCTAssertEqual(Queue.solve([Vehicle(.car), Vehicle(.car)], at: junction()).map(\.launchDelaySeconds), [1.0, 1.8])
        XCTAssertEqual(Queue.solve([Vehicle(.heavy)], at: junction()).map(\.launchDelaySeconds), [1.4])
        // Its front at the cars' line, 6 m from the crossing.
        XCTAssertEqual(Queue.solve([Vehicle(.car)], at: junction())[0].distanceToStopLine, 0, accuracy: 1e-9)
        XCTAssertEqual(junction().carStopLine, 94)
        // One row of scooters leaves the car its gap already.
        XCTAssertEqual(Queue.solve(scooters(3) + [Vehicle(.car)], at: junction())[3].positionAlongLane, 94 - 2.2, accuracy: 1e-9)
    }

    func testTheGreenLetsThemGoInTurn() {
        let fleet = scooters(4) + [Vehicle(.car)]
        let placed = Queue.solve(fleet, at: junction(light: .green, elapsed: 1.6))
        XCTAssertEqual(placed.map(\.state), [.launched, .launched, .launched, .launched, .waiting])
        XCTAssertEqual(placed[0].positionAlongLane, 97.1 + 1.1, accuracy: 1e-9)
        XCTAssertEqual(placed[4].positionAlongLane, 89.4, accuracy: 1e-9)
        // Up to its speed: 5 s to reach 11 m/s, then on at that.
        XCTAssertEqual(Queue.travelled(5, speed: 11), 27.5, accuracy: 1e-9)
        XCTAssertEqual(Queue.travelled(7, speed: 11), 49.5, accuracy: 1e-9)
        XCTAssertEqual(Queue.travelled(-1, speed: 11), 0)
    }

    // MARK: The scooter box

    func testAFullBoxSendsTheRestToTheQueue() {
        XCTAssertEqual(junction().scooterCapacity, 6)
        for (width, capacity) in [(0.5, 2), (0.9, 2), (2.7, 6), (3.5, 6), (3.6, 8), (4.5, 10)] {
            XCTAssertEqual(junction(width: width).scooterCapacity, capacity, "\(width)")
        }
        let placed = Queue.solve([Vehicle(.car)] + scooters(8), at: junction())
        XCTAssertEqual(placed.filter(\.isInScooterBox).map(\.index), [1, 2, 3, 4, 5, 6])
        // Behind the car that was there first, a scooter's gap and wait.
        XCTAssertEqual(placed[7].positionAlongLane, 89.4 - 2.2 - 0.9 - 0.8, accuracy: 1e-9)
        XCTAssertEqual(placed[7].launchDelaySeconds, 1.9 + 0.3, accuracy: 1e-9)
        XCTAssertEqual(placed[8].launchDelaySeconds, 1.9 + 0.6, accuracy: 1e-9)
    }

    func testOnlyTaiwansStreetsHaveABox() {
        for region in [Map3DStreetRegion.hongKong, .japan, .finland] {
            for kind in Map3DBaseMap.RoadKind.allCases { XCTAssertEqual(junction(region, kind).scooterCapacity, 0) }
            let placed = Queue.solve(scooters(2) + [Vehicle(.car)], at: junction(region))
            XCTAssertFalse(placed.contains(where: \.isInScooterBox))
            XCTAssertEqual(junction(region).carStopLine, 98)
            XCTAssertEqual(placed[0].distanceToStopLine, 0, accuracy: 1e-9)
            for (one, delay) in zip(placed, [0.6, 0.9, 1.7]) { XCTAssertEqual(one.launchDelaySeconds, delay, accuracy: 1e-9) }
        }
        for kind in Map3DBaseMap.RoadKind.allCases {
            XCTAssertEqual(junction(.taiwan, kind).scooterBoxDepth, [.primary, .secondary, .tertiary, .minor].contains(kind) ? 4 : 0, "\(kind)")
        }
        var ramp = junction()
        ramp.isRamp = true
        XCTAssertEqual(ramp.scooterCapacity, 0)
        var bare = junction()
        bare.hasSignal = false
        XCTAssertEqual(bare.scooterCapacity, 0)
        bare.elapsed = 5
        XCTAssertEqual(Queue.solve([Vehicle(.car)], at: bare)[0].state, .launched, "nobody is held without signals")
    }

    // MARK: The four rules

    /// Four densities, three details, four places, two speeds.
    func testTheRulesHoldAcrossTheMatrix() {
        let places: [(region: Map3DStreetRegion, mix: [Queue.QueueClass])] = [
            (.taiwan, [.scooter, .car, .scooter, .scooter, .car, .heavy, .scooter, .car]), (.hongKong, [.car, .heavy, .car, .scooter]),
            (.japan, [.car, .car, .heavy, .car, .scooter]), (.finland, [.car, .car, .car, .heavy]),
        ]
        var combinations = 0
        for density in Map3DTrafficDensity.allCases {
            for detail in Map3DStreetDetail.allCases {
                for place in places {
                    for speed in [GameSpeed.x1, .x60] {
                        combinations += 1
                        let count = Int((80 * density.multiplier).rounded())
                        let fleet = (0..<count).map { Vehicle(place.mix[$0 % place.mix.count], isBus: place.mix[$0 % place.mix.count] == .heavy) }
                        for (light, elapsed) in [(Map3DSignalTiming.Light.red, 20.0), (.redAmber, 1), (.green, 0), (.green, 2.5), (.green, 25), (.amber, 1)] {
                            var at = junction(place.region, .secondary, width: 3.5, light: light, elapsed: elapsed)
                            (at.density, at.limits, at.gameSpeed) = (density, Map3DStreetLimits(detail), speed)
                            let placed = Queue.solve(fleet, at: at)
                            let name = "\(density) \(detail) \(place.region) \(speed) \(light) \(elapsed)"
                            XCTAssertEqual(Queue.validateInvariants(placed, at: at), [], name)
                            let most = density == .none ? 0 : speed == .x60 ? detail.vehicles / 2 : detail.vehicles
                            XCTAssertEqual(placed.count, min(count, most), name)
                            // Fast-forward takes none of the buses.
                            let buses = density == .none || detail == .off ? 0 : min(fleet.count(where: \.isBus), Map3DStreetLife.mostBuses)
                            XCTAssertEqual(placed.count(where: \.isBus), buses, name)
                            XCTAssertTrue(placed.allSatisfy { abs($0.lateralOffset) <= at.laneWidth / 2 }, name)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(combinations, 96)
    }

    func testTheCheckFindsEachRuleBroken() {
        func placement(_ index: Int, _ kind: Queue.QueueClass, at position: Double, column: Int? = nil, bus: Bool = false) -> Queue.Placement {
            Queue.Placement(index: index, queueClass: kind, halfLength: kind.defaultHalfLength, isBus: bus, column: column, lateralOffset: 0,
                            positionAlongLane: position, distanceToStopLine: 0, launchDelaySeconds: 0, state: .waiting)
        }
        func broken(_ placements: [Queue.Placement], _ at: Queue.Junction) -> [Queue.Violation] { Queue.validateInvariants(placements, at: at) }
        let at = junction()
        // 6.4 m apart is a car's place; 5 cm less is let go, more is not.
        XCTAssertEqual(broken([placement(0, .car, at: 90), placement(1, .car, at: 83.64)], at), [])
        XCTAssertEqual(broken([placement(0, .car, at: 90), placement(1, .car, at: 83.7)], at), [.init(invariant: .spacing, index: 1)])
        // A car at its line, over the tail of the box's second row.
        XCTAssertEqual(broken([placement(0, .scooter, at: 94.5, column: 0), placement(1, .car, at: 91.8)], at), [.init(invariant: .spacing, index: 1)])
        XCTAssertEqual(broken([placement(0, .car, at: 101)], junction(.japan)),
                       [.init(invariant: .crosswalk, index: 0), .init(invariant: .scooterBox, index: 0)])
        XCTAssertEqual(broken([placement(0, .car, at: 95, column: 0)], at), [.init(invariant: .scooterBox, index: 0)])
        XCTAssertEqual(broken([placement(0, .scooter, at: 80)], at), [.init(invariant: .scooterBox, index: 0)], "the box has room")
        XCTAssertEqual(broken((0..<7).map { placement($0, .scooter, at: 97, column: $0) }, at), [.init(invariant: .scooterBox, index: -1)])
        var none = at
        none.density = .none
        XCTAssertEqual(broken([placement(0, .car, at: 80)], none), [.init(invariant: .limits, index: -1)])
        var one = at
        one.limits = Map3DStreetLimits(people: 0, vehicles: 5, buses: 0)
        XCTAssertEqual(broken([placement(0, .heavy, at: 80, bus: true)], one), [.init(invariant: .limits, index: -1)])
    }

    // MARK: The golden table

    /// Scenario `seed` of the golden table: the same draws on Android.
    private func scenario(_ seed: Int) -> (junction: Queue.Junction, fleet: [Vehicle]) {
        var state = UInt32(seed) &* 2_654_435_761 &+ 2_345
        func draw(_ count: Int) -> Int {
            state = state &* 1_103_515_245 &+ 12_345
            return Int((state >> 16) % UInt32(count))
        }
        let region = [Map3DStreetRegion.taiwan, .hongKong, .japan, .finland][seed % 4]
        // Every eighth is a Taiwanese street full of scooters.
        let crowd = seed % 8 == 4
        let kind = [Map3DBaseMap.RoadKind.primary, .secondary, .tertiary, .minor, .trunk, .motorway][draw(crowd ? 4 : 6)]
        let width = [2.5, 3.0, 3.2, 3.5, 4.5][draw(5)]
        let light = [Map3DSignalTiming.Light.amber, .red, .green, .redAmber][seed / 4 % 4]
        let start = 100 + Double(draw(500)) / 10, elapsed = Double(draw(60)) / 10, speed = 8 + Double(draw(70)) / 10
        var front = start + 1
        let fleet = (0..<(6 + draw(9))).map { _ -> Vehicle in
            let kind: Queue.QueueClass = [.scooter, .scooter, .scooter, crowd ? .scooter : .car, .car, crowd ? .scooter : .heavy][draw(6)]
            let half = kind.defaultHalfLength + Double(draw(5)) / 10
            // At amber they all still come, else one in four.
            let comes = light == .amber || draw(4) == 0, pace = 5 + Double(draw(100)) / 10
            defer { front -= 2 * half + 3 + Double(draw(80)) / 10 }
            return Vehicle(kind, halfLength: half, isBus: kind == .heavy, coming: comes ? (front - half, pace) : nil)
        }
        let at = Queue.Junction(region: region, kind: kind, laneWidth: width, crosswalkStart: start, speed: speed, light: light, elapsed: elapsed)
        return (at, fleet)
    }

    /// A line of the table: the seed, then each vehicle's column (`-` outside
    /// the box), offset, position, start and state.
    private func line(_ seed: Int) -> String {
        let (at, fleet) = scenario(seed)
        return "\(seed)" + Queue.solve(fleet, at: at).map { one in
            "|\(one.column.map(String.init) ?? "-") \(one.lateralOffset) \(one.positionAlongLane) \(one.launchDelaySeconds) \(one.state.rawValue)"
        }.joined()
    }

    func testTheGoldenTableIsAsOnAndroid() {
        let lines = Self.golden.split(separator: "\n")
        XCTAssertEqual(lines.count, 32, (0..<32).map(line).joined(separator: "\n"))
        var full = 0, stopped = 0, wentOn = 0
        for (seed, line) in lines.enumerated() {
            let fields = line.split(separator: "|"), (at, fleet) = scenario(seed), placed = Queue.solve(fleet, at: at)
            XCTAssertEqual(fields[0], "\(seed)")
            XCTAssertEqual(Queue.validateInvariants(placed, at: at), [], "\(seed)")
            guard placed.count == fields.count - 1 else { XCTFail("\(seed): \(placed.count) vehicles"); continue }
            for (one, field) in zip(placed, fields.dropFirst()) {
                let values = field.split(separator: " ").map(String.init), name = "\(seed) \(one.index)"
                XCTAssertEqual(one.column.map(String.init) ?? "-", values[0], name)
                XCTAssertEqual(one.lateralOffset, Double(values[1]) ?? .nan, accuracy: 1e-9, name)
                XCTAssertEqual(one.positionAlongLane, Double(values[2]) ?? .nan, accuracy: 1e-9, name)
                XCTAssertEqual(one.launchDelaySeconds, Double(values[3]) ?? .nan, accuracy: 1e-9, name)
                XCTAssertEqual(one.state.rawValue, values[4], name)
            }
            if at.hasScooterBox, placed.contains(where: { $0.queueClass == .scooter && !$0.isInScooterBox && $0.state == .waiting }) { full += 1 }
            if at.light == .amber {
                stopped += placed.count { $0.state == .waiting }
                wentOn += placed.count { $0.state == .proceeding }
            }
        }
        // What the table is for: a full box, and both ways at amber.
        XCTAssertGreaterThanOrEqual(full, 2)
        XCTAssertGreaterThanOrEqual(stopped, 8)
        XCTAssertGreaterThanOrEqual(wentOn, 8)
    }

    private static let golden = """
    0|- 0.0 150.68 0.0 proceeding|- 0.0 141.57 0.0 proceeding|- 0.0 122.63000000000001 0.0 proceeding|- 0.0 110.89999999999999 1.6 waiting|0 1.0666666666666667 116.60000000000001 0.6 waiting|- 0.0 103.89999999999999 2.4000000000000004 waiting|- 0.0 93.0 3.6000000000000005 waiting|- 0.0 79.5 4.800000000000001 waiting|1 0.0 116.60000000000001 0.6 waiting|2 -1.0666666666666667 116.5 0.6 waiting|- 0.0 70.1 5.6000000000000005 waiting
    1|- 0.0 195.4 0.0 proceeding|- 0.0 192.6 0.0 proceeding|- 0.0 143.6 0.6 waiting|- 0.0 140.29999999999998 0.8999999999999999 waiting|- 0.0 137.39999999999998 1.2 waiting|- 0.0 134.49999999999997 1.5 waiting|- 0.0 131.39999999999998 1.8 waiting|- 0.0 128.19999999999996 2.1 waiting
    2|- 0.0 128.61999999999998 0.0 proceeding|- 0.0 109.53999999999999 0.0 proceeding|- 0.0 102.03999999999999 0.6 waiting|- 0.0 96.63999999999999 1.4 waiting|- 0.0 92.53999999999999 1.7 waiting|- 0.0 89.54 2.0 waiting|- 0.0 79.94000000000001 3.2 waiting|- 0.0 69.94000000000001 4.0 waiting|- 0.0 62.84000000000002 4.8 waiting|- 0.0 55.640000000000015 5.6 waiting|- 0.0 51.04000000000001 5.8999999999999995 waiting|- 0.0 45.54000000000001 6.699999999999999 waiting|- 0.0 38.94000000000002 7.499999999999999 waiting
    3|- 0.0 128.3 0.0 proceeding|- 0.0 121.50000000000001 0.0 proceeding|- 0.0 117.00000000000003 0.0 proceeding|- 0.0 100.60000000000001 1.0 waiting|- 0.0 96.60000000000001 1.3 waiting|- 0.0 87.3 2.5 waiting|- 0.0 79.8 2.8 waiting|- 0.0 70.1 4.0 waiting|- 0.0 60.09999999999999 4.8 waiting|- 0.0 55.79999999999999 5.1 waiting|- 0.0 52.89999999999999 5.3999999999999995 waiting|- 0.0 49.599999999999994 5.699999999999999 waiting
    4|- 0.0 164.6 0.0 proceeding|0 1.0666666666666667 132.79999999999998 0.6 waiting|1 0.0 132.39999999999998 0.6 waiting|2 -1.0666666666666667 132.5 0.6 waiting|0 1.0666666666666667 130.19999999999996 0.8999999999999999 waiting|1 0.0 129.09999999999997 0.8999999999999999 waiting|2 -1.0666666666666667 129.2 0.8999999999999999 waiting|- 0.0 125.99999999999997 1.9 waiting|- 0.0 122.99999999999999 2.1999999999999997 waiting
    5|- 0.0 108.30000000000001 1.0 waiting|- 0.0 101.30000000000001 1.8 waiting|- 0.0 90.7 3.0 waiting|- 0.0 81.3 3.8 waiting|- 0.0 77.39999999999999 4.1 waiting|- 0.0 74.69999999999999 4.3999999999999995 waiting|- 0.0 71.6 4.699999999999999 waiting|- 0.0 61.7 5.8999999999999995 waiting|- 0.0 54.2 6.199999999999999 waiting|- 0.0 51.1 6.499999999999999 waiting|- 0.0 45.699999999999996 7.299999999999999 waiting|- 0.0 35.099999999999994 8.499999999999998 waiting|- 0.0 25.199999999999996 9.299999999999999 waiting|- 0.0 14.099999999999994 10.499999999999998 waiting
    6|- 0.0 140.79999999999998 0.6 waiting|- 0.0 135.39999999999998 1.4 waiting|- 0.0 131.09999999999997 1.7 waiting|- 0.0 125.59999999999997 2.5 waiting|- 0.0 121.09999999999997 2.8 waiting|- 0.0 118.19999999999996 3.0999999999999996 waiting|- 0.0 108.89999999999995 4.3 waiting|- 0.0 101.39999999999995 4.6 waiting|- 0.0 98.29999999999995 4.8999999999999995 waiting|- 0.0 88.89999999999995 6.1 waiting|- 0.0 79.09999999999994 6.8999999999999995 waiting
    7|- 0.0 117.80000000000001 0.6 waiting|- 0.0 112.10000000000002 1.4 waiting|- 0.0 107.60000000000004 1.7 waiting|- 0.0 102.30000000000004 2.5 waiting|- 0.0 91.70000000000003 3.7 waiting|- 0.0 81.90000000000002 4.5 waiting|- 0.0 75.10000000000001 5.3 waiting
    8|- 0.0 99.98400000000001 0.6 launched|- 0.0 88.80000000000001 1.7999999999999998 launched|- 0.0 79.00000000000001 2.5999999999999996 waiting|- 0.0 74.70000000000002 2.8999999999999995 waiting|- 0.0 69.40000000000002 3.6999999999999993 waiting|- 0.0 65.40000000000002 3.999999999999999 waiting
    9|- 0.0 124.316 1.4 launched|- 0.0 116.059 1.7 launched|- 0.0 108.77500000000002 2.5 launched|- 0.0 101.40000000000002 3.3 waiting|- 0.0 97.20000000000002 3.5999999999999996 waiting|- 0.0 94.30000000000001 3.8999999999999995 waiting|- 0.0 84.80000000000001 5.1 waiting|- 0.0 71.20000000000002 6.3 waiting|- 0.0 61.30000000000002 7.1 waiting|- 0.0 56.90000000000002 7.3999999999999995 waiting|- 0.0 51.60000000000002 8.2 waiting
    10|- 0.0 165.67000000000002 0.0 proceeding|- 0.0 135.01100000000002 0.6 launched|- 0.0 113.63100000000001 1.7999999999999998 launched|- 0.0 98.071 2.5999999999999996 launched|- 0.0 91.82400000000001 2.8999999999999995 launched|- 0.0 82.00000000000001 3.6999999999999993 launched|- 0.0 72.58400000000002 4.499999999999999 launched|- 0.0 60.40000000000002 5.699999999999999 launched
    11|- 0.0 162.0 0.0 proceeding|- 0.0 142.85 0.0 proceeding|- 0.0 137.971 0.6 launched|- 0.0 129.93099999999998 1.4 launched|- 0.0 117.69999999999999 2.5999999999999996 waiting|- 0.0 110.1 2.8999999999999995 waiting|- 0.0 106.7 3.1999999999999993 waiting|- 0.0 103.50000000000001 3.499999999999999 waiting|- 0.0 100.40000000000002 3.799999999999999 waiting|- 0.0 94.60000000000002 4.599999999999999 waiting|- 0.0 83.60000000000002 5.799999999999999 waiting|- 0.0 70.00000000000001 6.999999999999999 waiting|- 0.0 63.000000000000014 7.299999999999999 waiting
    12|0 1.0666666666666667 114.6 0.6 waiting|1 0.0 114.7 0.6 waiting|2 -1.0666666666666667 114.7 0.6 waiting|0 1.0666666666666667 111.3 0.8999999999999999 waiting|1 0.0 111.60000000000001 0.8999999999999999 waiting|2 -1.0666666666666667 111.70000000000002 0.8999999999999999 waiting|- 0.0 107.9 1.9 waiting|- 0.0 104.60000000000001 2.1999999999999997 waiting|- 0.0 101.50000000000001 2.4999999999999996 waiting|- 0.0 98.40000000000002 2.7999999999999994 waiting
    13|- 0.0 142.1 0.6 waiting|- 0.0 132.6 1.7999999999999998 waiting|- 0.0 122.5 2.5999999999999996 waiting|- 0.0 118.3 2.8999999999999995 waiting|- 0.0 115.6 3.1999999999999993 waiting|- 0.0 106.39999999999999 4.3999999999999995 waiting|- 0.0 96.6 5.199999999999999 waiting|- 0.0 89.5 5.999999999999999 waiting
    14|- 0.0 122.8 0.6 waiting|- 0.0 113.6 1.7999999999999998 waiting|- 0.0 103.8 2.5999999999999996 waiting|- 0.0 96.8 3.3999999999999995 waiting|- 0.0 92.6 3.6999999999999993 waiting|- 0.0 87.1 4.499999999999999 waiting|- 0.0 82.6 4.799999999999999 waiting|- 0.0 72.8 5.999999999999999 waiting|- 0.0 65.4 6.299999999999999 waiting|- 0.0 55.900000000000006 7.499999999999999 waiting|- 0.0 46.2 8.299999999999999 waiting|- 0.0 39.8 9.1 waiting|- 0.0 35.699999999999996 9.4 waiting|- 0.0 30.39999999999999 10.200000000000001 waiting
    15|- 0.0 98.5 1.0 waiting|- 0.0 94.2 1.3 waiting|- 0.0 89.0 2.1 waiting|- 0.0 82.2 2.9000000000000004 waiting|- 0.0 71.00000000000001 4.1000000000000005 waiting|- 0.0 63.70000000000002 4.4 waiting|- 0.0 60.80000000000002 4.7 waiting|- 0.0 57.90000000000002 5.0 waiting|- 0.0 55.200000000000024 5.3 waiting|- 0.0 49.800000000000026 6.1 waiting
    16|- 0.0 160.51 0.0 proceeding|- 0.0 157.90999999999997 0.0 proceeding|- 0.0 148.50999999999996 0.0 proceeding|- 0.0 134.40999999999997 0.0 proceeding|- 0.0 118.99999999999999 1.4 waiting|- 0.0 105.19999999999999 2.5999999999999996 waiting|- 0.0 95.0 3.3999999999999995 waiting
    17|- 0.0 125.85 0.0 proceeding|- 0.0 118.55 0.0 proceeding|- 0.0 106.6 1.0 waiting|- 0.0 102.39999999999999 1.3 waiting|- 0.0 99.39999999999999 1.6 waiting|- 0.0 96.3 1.9000000000000001 waiting|- 0.0 93.5 2.2 waiting|- 0.0 84.0 3.4000000000000004 waiting|- 0.0 69.9 4.6000000000000005 waiting|- 0.0 59.900000000000006 5.4 waiting|- 0.0 52.800000000000004 6.2 waiting|- 0.0 42.0 7.4 waiting
    18|- 0.0 189.35999999999999 0.0 proceeding|- 0.0 164.45 0.0 proceeding|- 0.0 130.79999999999998 1.4 waiting|- 0.0 123.39999999999998 1.7 waiting|- 0.0 113.89999999999998 2.9 waiting|- 0.0 106.79999999999998 3.1999999999999997 waiting|- 0.0 101.49999999999999 4.0 waiting|- 0.0 97.19999999999999 4.3 waiting|- 0.0 93.99999999999999 4.6 waiting|- 0.0 90.79999999999998 4.8999999999999995 waiting|- 0.0 85.09999999999998 5.699999999999999 waiting
    19|- 0.0 121.42 0.0 proceeding|- 0.0 113.28 0.0 proceeding|- 0.0 106.68 0.0 proceeding|- 0.0 103.48000000000002 0.6 waiting|- 0.0 97.68000000000002 1.4 waiting|- 0.0 93.48000000000002 1.7 waiting|- 0.0 90.58000000000001 2.0 waiting
    20|- 0.0 133.99999999999997 1.9 waiting|- 0.0 126.79999999999998 2.7 waiting|- 0.0 119.89999999999999 3.5 waiting|0 1.0666666666666667 143.0 0.6 waiting|1 0.0 142.89999999999998 0.6 waiting|- 0.0 113.39999999999999 4.3 waiting|2 -1.0666666666666667 143.29999999999998 0.6 waiting|0 1.0666666666666667 139.8 0.8999999999999999 waiting|1 0.0 139.69999999999996 0.8999999999999999 waiting|2 -1.0666666666666667 140.29999999999995 0.8999999999999999 waiting|- 0.0 109.3 4.6 waiting|- 0.0 106.30000000000001 4.8999999999999995 waiting|- 0.0 100.60000000000002 5.699999999999999 waiting
    21|- 0.0 124.1 0.6 waiting|- 0.0 114.99999999999999 1.7999999999999998 waiting|- 0.0 107.89999999999999 2.0999999999999996 waiting|- 0.0 105.1 2.3999999999999995 waiting|- 0.0 99.6 3.1999999999999993 waiting|- 0.0 94.9 3.499999999999999 waiting|- 0.0 91.60000000000001 3.799999999999999 waiting|- 0.0 88.4 4.099999999999999 waiting|- 0.0 78.8 5.299999999999999 waiting
    22|- 0.0 96.8 1.4 waiting|- 0.0 82.99999999999999 2.5999999999999996 waiting|- 0.0 75.59999999999998 2.8999999999999995 waiting|- 0.0 72.59999999999998 3.1999999999999993 waiting|- 0.0 69.69999999999999 3.499999999999999 waiting|- 0.0 66.8 3.799999999999999 waiting|- 0.0 57.3 4.999999999999999 waiting|- 0.0 47.199999999999996 5.799999999999999 waiting
    23|- 0.0 130.4 1.0 waiting|- 0.0 125.90000000000002 1.3 waiting|- 0.0 120.20000000000003 2.1 waiting|- 0.0 115.60000000000004 2.4 waiting|- 0.0 112.50000000000004 2.6999999999999997 waiting|- 0.0 109.30000000000005 2.9999999999999996 waiting|- 0.0 103.60000000000005 3.8 waiting|- 0.0 97.00000000000004 4.6 waiting|- 0.0 93.10000000000004 4.8999999999999995 waiting|- 0.0 90.40000000000003 5.199999999999999 waiting|- 0.0 81.20000000000003 6.3999999999999995 waiting|- 0.0 71.40000000000003 7.199999999999999 waiting|- 0.0 64.60000000000004 7.999999999999999 waiting
    24|- 0.0 132.476 0.6 launched|- 0.0 126.43900000000002 0.8999999999999999 launched|- 0.0 114.07500000000002 1.7 launched|- 0.0 107.964 2.0 launched|- 0.0 92.0 3.2 launched|- 0.0 79.58399999999999 4.0 launched|- 0.0 74.591 4.3 launched|- 0.0 68.41099999999999 5.1 launched|- 0.0 64.49999999999999 5.3999999999999995 waiting|- 0.0 61.89999999999999 5.699999999999999 waiting
    25|- 0.0 144.06 0.0 proceeding|- 0.0 137.26 1.0 waiting|- 0.0 130.65999999999997 1.8 waiting|- 0.0 126.45999999999997 2.1 waiting|- 0.0 121.15999999999997 2.9000000000000004 waiting|- 0.0 114.75999999999996 3.7 waiting
    26|- 0.0 140.46 0.0 proceeding|- 0.0 121.124 1.0 launched|- 0.0 115.471 1.3 launched|- 0.0 111.21600000000001 1.6 launched|- 0.0 107.059 1.9000000000000001 launched|- 0.0 103.2 2.2 launched|- 0.0 92.80000000000001 3.4000000000000004 waiting|- 0.0 85.70000000000002 3.7 waiting|- 0.0 80.00000000000003 4.5 waiting|- 0.0 73.20000000000003 5.3 waiting|- 0.0 66.40000000000003 6.1 waiting|- 0.0 55.60000000000003 7.3 waiting
    27|- 0.0 93.6 1.4 waiting|- 0.0 83.6 2.2 waiting|- 0.0 79.0 2.5 waiting|- 0.0 76.1 2.8 waiting|- 0.0 73.19999999999999 3.0999999999999996 waiting|- 0.0 63.69999999999999 4.3 waiting|- 0.0 56.699999999999996 4.6 waiting|- 0.0 51.4 5.3999999999999995 waiting|- 0.0 44.6 6.199999999999999 waiting|- 0.0 40.10000000000001 6.499999999999999 waiting
    28|- 0.0 116.0 1.9 waiting|0 1.0 125.29999999999998 0.6 waiting|1 0.0 124.89999999999999 0.6 waiting|2 -1.0 125.1 0.6 waiting|0 1.0 122.59999999999998 0.8999999999999999 waiting|1 0.0 121.5 0.8999999999999999 waiting|2 -1.0 121.9 0.8999999999999999 waiting
    29|- 0.0 106.0 0.6 waiting|- 0.0 103.10000000000001 0.8999999999999999 waiting|- 0.0 97.80000000000001 1.7 waiting|- 0.0 93.50000000000001 2.0 waiting|- 0.0 87.90000000000002 2.8 waiting|- 0.0 83.70000000000003 3.0999999999999996 waiting|- 0.0 78.00000000000004 3.8999999999999995 waiting|- 0.0 70.80000000000005 4.699999999999999 waiting|- 0.0 59.80000000000006 5.8999999999999995 waiting|- 0.0 46.000000000000064 7.1 waiting|- 0.0 38.600000000000065 7.3999999999999995 waiting|- 0.0 33.100000000000065 8.2 waiting
    30|- 0.0 128.7 1.4 waiting|- 0.0 121.1 1.7 waiting|- 0.0 115.5 2.5 waiting|- 0.0 111.30000000000001 2.8 waiting|- 0.0 106.00000000000001 3.5999999999999996 waiting|- 0.0 95.20000000000002 4.8 waiting|- 0.0 87.50000000000003 5.1 waiting|- 0.0 84.10000000000004 5.3999999999999995 waiting|- 0.0 74.50000000000004 6.6 waiting
    31|- 0.0 114.1 0.6 waiting|- 0.0 111.1 0.8999999999999999 waiting|- 0.0 101.39999999999999 2.0999999999999996 waiting|- 0.0 93.99999999999999 2.3999999999999995 waiting|- 0.0 90.79999999999998 2.6999999999999993 waiting|- 0.0 85.19999999999997 3.499999999999999 waiting|- 0.0 80.89999999999998 3.799999999999999 waiting|- 0.0 77.69999999999999 4.099999999999999 waiting|- 0.0 72.1 4.899999999999999 waiting|- 0.0 68.0 5.199999999999998 waiting|- 0.0 62.5 5.999999999999998 waiting|- 0.0 57.900000000000006 6.299999999999998 waiting|- 0.0 54.500000000000014 6.599999999999998 waiting|- 0.0 51.10000000000002 6.899999999999998 waiting
    """
}
