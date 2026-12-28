@testable import GamePresentation
import XCTest

/// Decision 2336: what drives on each place's streets, as the table says.
final class Map3DTrafficMixTests: XCTestCase {
    private static let areas: [(area: Map3DTrafficArea, region: Map3DStreetRegion)] = [
        (.taipei, .taiwan), (.taiwan, .taiwan), (.kansai, .japan), (.kyushu, .japan), (.hongKong, .hongKong), (.finland, .finland), (.finlandSummer, .finland),
    ]

    private func lane(_ area: Map3DTrafficArea, seed: Int32, half: Float = 5.5, perHundred: Float = 4, scooters: Bool = true, buses: Bool = true) throws -> Map3DStreetLife.Lane {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        var lane = Map3DStreetLife.Lane(path: path, half: half, twoWay: true, speed: 11, perHundred: perHundred, scooters: scooters,
                                        seed: (seed &* 1_009, seed &* 9_176 &+ 4), buses: buses)
        lane.taipei = area == .taipei
        lane.kyushu = area == .kyushu
        lane.summer = area == .finlandSummer
        return lane
    }

    // MARK: The table

    func testEveryPlacesTableAddsUpToAHundred() {
        XCTAssertEqual(Self.areas.map(\.area), Map3DTrafficArea.allCases)
        for area in Map3DTrafficArea.allCases {
            XCTAssertEqual(area.mix.shares.reduce(0) { $0 + $1.percent }, 100, "\(area)")
            XCTAssertEqual(Set(area.mix.shares.map(\.kind)).count, area.mix.shares.count, "\(area): each kind once")
            // Its bus draw is never more than the places kept clear of one.
            for scooters in [false, true] {
                for beside in [0, Map3DStreetScooters.beside] {
                    XCTAssertLessThanOrEqual(area.mix.busDraw(scooters: scooters, beside: beside), Map3DStreetLife.busShare, "\(area)")
                }
            }
        }
        // The brief's groups: taxis, cars with the kei ones, SUVs, vans and
        // light trucks with the minibuses, lorries, buses, motorcycles.
        let groups: [[Map3DTrafficKind]] = [[.taxi], [.saloon, .keiWagon], [.suv], [.van, .keiTruck, .minibus], [.heavyTruck], [.bus], [.scooter]]
        let wanted: [Map3DTrafficArea: [Float]] = [
            .taipei: [7, 21, 14, 7, 2, 3, 46], .taiwan: [2, 17, 13, 7, 2, 2, 57],
            .kansai: [6, 44, 14, 18, 12, 3, 3], .kyushu: [3, 46, 14, 19, 13, 2, 3],
            .hongKong: [17, 38, 15, 17, 3, 6, 4], .finland: [3, 48, 30, 11, 6, 2, 0], .finlandSummer: [3, 46, 30, 11, 6, 2, 2],
        ]
        for (area, _) in Self.areas {
            XCTAssertEqual(groups.map { $0.reduce(0) { $0 + area.mix.percent($1) } }, wanted[area], "\(area)")
        }
    }

    func testEachMapIsItsPlace() throws {
        var lane = try lane(.taiwan, seed: 1)
        XCTAssertEqual(Map3DTrafficArea(.taiwan, lane: lane), .taiwan)
        XCTAssertEqual(Map3DTrafficArea(.japan, lane: lane), .kansai)
        (lane.taipei, lane.kyushu, lane.summer) = (true, true, true)
        XCTAssertEqual([.taiwan, .japan, .hongKong, .finland].map { Map3DTrafficArea($0, lane: lane) }, [.taipei, .kyushu, .hongKong, .finlandSummer])
        XCTAssertEqual((1...12).filter(Map3DTrafficArea.isFinnishSummer), [5, 6, 7, 8, 9])
    }

    // MARK: The streets

    /// Every vehicle of long main streets, the ones beside another too.
    private func counts(_ area: Map3DTrafficArea, _ region: Map3DStreetRegion, scooters: Bool = true) throws -> [Map3DTrafficKind: Float] {
        var counts: [Map3DTrafficKind: Float] = [:]
        for seed in Int32(0)..<400 {
            let lane = try lane(area, seed: seed, scooters: scooters)
            let (count, spacing, besides) = try XCTUnwrap(Map3DStreetLife.places(on: lane))
            for index in 0..<count {
                let vehicle = Map3DStreetLife.vehicle(index, of: count, lane: lane, direction: 1, spacing: spacing, buses: true, besides: besides, region: region)
                counts[vehicle.kind, default: 0] += 1
                if vehicle.beside != nil { counts[.scooter, default: 0] += 1 }
            }
        }
        let all = counts.values.reduce(0, +)
        return counts.mapValues { $0 / all * 100 }
    }

    /// Over 32,000 places a place, each kind's share is within a point of
    /// the table's.
    func testEachPlacesStreetsHaveTheTablesMix() throws {
        for (area, region) in Self.areas {
            let counts = try counts(area, region)
            for kind in Map3DTrafficKind.allCases {
                XCTAssertEqual(counts[kind] ?? 0, area.mix.percent(kind), accuracy: 1, "\(area) \(kind)")
            }
            print("MEASURE \(area) " + area.mix.shares.map { "\($0.kind) \($0.percent)→\(((counts[$0.kind] ?? 0) * 10).rounded() / 10)" }.joined(separator: ", "))
            // Without motorcycles the rest keep their proportions.
            let without = try self.counts(area, region, scooters: false), rest = 100 - area.mix.percent(.scooter)
            for kind in Map3DTrafficKind.allCases where kind != .scooter {
                XCTAssertEqual(without[kind] ?? 0, area.mix.percent(kind) / rest * 100, accuracy: 1.5, "\(area) \(kind), no motorcycles")
            }
            XCTAssertNil(without[.scooter])
        }
    }

    /// Each place's lorries and taxis are its own; decision 1666's vehicles
    /// stand in for vans and lorries only.
    func testEachPlacesOwnVehicles() throws {
        let vans: Set<Map3DStreetVehiclesWaveB1.Kind?> = [nil, .logisticsVan, .ambulance]
        for (area, region) in Self.areas {
            var drawn: [Map3DTrafficKind: Set<Map3DStreetVehiclesWaveB1.Kind?>] = [:], doubleDeckers = 0, buses = 0
            for seed in Int32(0)..<200 {
                let lane = try lane(area, seed: seed)
                for index in 0..<80 {
                    let vehicle = Map3DStreetLife.vehicle(index, of: 80, lane: lane, direction: 1, spacing: 25, buses: true, besides: true, region: region)
                    drawn[vehicle.kind, default: []].insert(vehicle.prototype)
                    if vehicle.kind == .bus { buses += 1 }
                    if vehicle.model == .doubleDecker { doubleDeckers += 1 }
                }
            }
            XCTAssertEqual(drawn[.taxi], [region == .japan ? .japanTaxi : region == .finland ? .finlandTaxi : nil], "\(area)")
            let lorries = try XCTUnwrap(drawn[.heavyTruck])
            XCTAssertTrue(lorries.contains(area.heavyTruck), "\(area)")
            XCTAssertTrue(lorries.isSubset(of: Set([area.heavyTruck, .boxTruck, .semiFlatbed, .dumpTruck, .towTruck, .fireTruck])), "\(area): \(lorries)")
            XCTAssertTrue(try XCTUnwrap(drawn[.van]).isSubset(of: vans), "\(area)")
            for kind in Map3DTrafficKind.allCases where ![.taxi, .heavyTruck, .van].contains(kind) {
                XCTAssertTrue((drawn[kind] ?? []).isSubset(of: [nil]), "\(area) \(kind)")
            }
            XCTAssertEqual(Double(doubleDeckers) / Double(buses), region == .hongKong ? 0.85 : 0, accuracy: 0.05, "\(area)")
        }
    }

    /// No lorry down a street 5 m wide, nor where the vehicles are close.
    func testLorriesKeepToTheRoadsThatHoldThem() throws {
        for (area, region) in Self.areas {
            for (half, spacing) in [(Float(2.5), Float(25)), (5.5, 12)] {
                for seed in Int32(0)..<50 {
                    let lane = try lane(area, seed: seed, half: half)
                    for index in 0..<80 {
                        let vehicle = Map3DStreetLife.vehicle(index, of: 80, lane: lane, direction: 1, spacing: spacing, buses: true, besides: true, region: region)
                        XCTAssertNotEqual(vehicle.kind, .heavyTruck, "\(area)")
                    }
                }
            }
        }
    }

    /// However dense, nothing drawn runs into what is before it.
    func testNoneOverlapsAtAnyDensity() throws {
        for (area, region) in Self.areas {
            for density in Map3DTrafficDensity.allCases {
                for (perHundred, half) in [(Float(4), Float(5.5)), (3, 6.5), (2.4, 3.5)] {
                    for seed in Int32(0)..<40 {
                        let lane = try lane(area, seed: seed, half: half, perHundred: perHundred, buses: half > 4)
                        guard let (count, spacing, besides) = Map3DStreetLife.places(on: lane, density: density) else {
                            XCTAssertEqual(density, .none)
                            continue
                        }
                        let vehicles = (0..<count).map {
                            Map3DStreetLife.vehicle($0, of: count, lane: lane, direction: 1, spacing: spacing, buses: true, besides: besides, region: region)
                        }
                        for index in vehicles.indices {
                            let next = (index + 1) % count, a = vehicles[index], b = vehicles[next]
                            let gap = spacing * (1 + 0.4 * (b.jitter - a.jitter))
                            XCTAssertGreaterThan(gap, a.half + b.half, "\(area) \(density): \(a.kind) \(b.kind) at \(spacing) m")
                        }
                    }
                }
            }
        }
    }

    /// Queued at a red light, a lorry keeps its own length.
    func testLorriesQueueAtTheirLength() throws {
        var lane = try lane(.finland, seed: 3)
        lane.stops = [Map3DStreetLife.Stop(at: 1_000, direction: 1, road: .main, group: 0, kind: .primary)]
        let schedule = try XCTUnwrap(Map3DStreetLife.schedules(of: lane, region: .finland).first)
        let (_, spacing, besides) = try XCTUnwrap(Map3DStreetLife.places(on: lane))
        let vehicles = (0..<schedule.count).map {
            Map3DStreetLife.vehicle($0, of: schedule.count, lane: lane, direction: 1, spacing: spacing, buses: true, besides: besides, region: .finland)
        }
        XCTAssertTrue(vehicles.contains { $0.kind == .heavyTruck })
        for second in stride(from: 0.0, to: 600, by: 7) {
            let on = vehicles.indices.compactMap { slot in schedule.place(slot, at: second).map { (at: Float($0.along), half: vehicles[slot].half) } }.sorted { $0.at < $1.at }
            for (a, b) in zip(on, on.dropFirst()) { XCTAssertGreaterThan(b.at - a.at, a.half + b.half, "at \(second) s") }
        }
    }
}
