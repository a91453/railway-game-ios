import Foundation
@testable import GameCore
import XCTest

/// Far demand (decision 828): a station beyond 20 km of an origin draws
/// less of its trips the farther it is. Every expectation is worked out by
/// hand from the rules.
final class FarDemandTests: XCTestCase {
    private let rovaniemi = StationID(rawValue: 1)
    private let muurola = StationID(rawValue: 2)
    private let kemijarvi = StationID(rawValue: 3)

    func testTheShareFallsWithTheSquareOfTheDistanceBeyondTwentyKilometres() {
        func share(_ metres: Int64) -> Int64 {
            let units = metres * WorldCoordinate.unitsPerMetre
            return DistanceDemand.farShare(squaredDistance: units * units)
        }
        XCTAssertEqual(share(0), 1_000)
        XCTAssertEqual(share(20_000), 1_000, "20 km")
        XCTAssertEqual(share(20_300), 971, "400 ÷ 412.09 = 0.9707")
        XCTAssertEqual(share(40_000), 250, "twice as far, a quarter")
        XCTAssertEqual(share(79_000), 64, "400 ÷ 6241 = 0.0641")
        XCTAssertEqual(share(80_000), 63, "62.5 rounds half up")
        XCTAssertEqual(share(10_000_000), 1, "never below 1")
    }

    /// Rovaniemi as decision 828 found it: 1,520 trips a day, Muurola
    /// 20.3 km south drawing 182, Kemijärvi 79 km east drawing 320, a line
    /// to each.
    private func lapland() throws -> GameWorld {
        let x: Int64 = 100_000, metre = WorldCoordinate.unitsPerMetre
        var world = try makeWorld(width: 5_300_000, height: 40_000, balance: 100_000)
        for east in [0, 20_300, 79_000] as [Int64] {
            try world.buildStation(named: "S\(east)", at: PlanPoint(x: x + east * metre, y: 20_000))
        }
        try world.setStationDemand(rovaniemi, to: StationDemand(kind: .residential, dailyTrips: 1_520))
        try world.setStationDemand(muurola, to: StationDemand(kind: .office, dailyTrips: 182))
        try world.setStationDemand(kemijarvi, to: StationDemand(kind: .office, dailyTrips: 320))
        try world.createLine(named: "Muurola", stops: [rovaniemi, muurola])
        return world
    }

    /// ROVANIEMI-PAIR: opening the far line took more than half of the
    /// near line's trips (Kemijärvi's 320 outdrew Muurola's 182 whatever
    /// the distance). With far demand on, Kemijärvi draws 320 × 64 against
    /// Muurola's 182 × 971: 1,520 × 176,722 ÷ 197,202 = 1,362.1 stay with
    /// Muurola, and the unit left over goes to Kemijärvi's 157.86.
    func testAFarLineTakesFewOfANearLinesTrips() throws {
        var world = try lapland()
        XCTAssertFalse(world.farDemand)
        XCTAssertEqual(world.dailyDemand(from: rovaniemi, to: muurola), 1_520)
        try world.createLine(named: "Kemijärvi", stops: [rovaniemi, kemijarvi])
        // Off, as before: 1,520 × 182 ÷ 502 = 551.07; 968.92 + 1.
        XCTAssertEqual([muurola, kemijarvi].map { world.dailyDemand(from: rovaniemi, to: $0) }, [551, 969])

        world.setFarDemand(true)
        XCTAssertTrue(world.farDemand)
        XCTAssertEqual([muurola, kemijarvi].map { world.dailyDemand(from: rovaniemi, to: $0) }, [1_362, 158])
        // The plan releases what the queries give.
        let plan = try XCTUnwrap(world.makePassengerPlan())
        for (index, flow) in plan.flows.enumerated() where flow.origin == rovaniemi {
            let day = plan.hourly[index * 24..<(index + 1) * 24].reduce(0, +)
            XCTAssertEqual(day, world.dailyDemand(from: rovaniemi, to: flow.destination))
        }
        // Muurola alone keeps all of them.
        var alone = try lapland()
        alone.setFarDemand(true)
        XCTAssertEqual(alone.dailyDemand(from: rovaniemi, to: muurola), 1_520)

        world.setFarDemand(false)
        XCTAssertEqual([muurola, kemijarvi].map { world.dailyDemand(from: rovaniemi, to: $0) }, [551, 969])
    }

    // MARK: - With the outside connections (decision 2167)

    private let town = StationID(rawValue: 1)
    private let west = StationID(rawValue: 2)
    private let near = StationID(rawValue: 3)
    private let far = StationID(rawValue: 4)
    private let east = StationID(rawValue: 5)

    /// Town inside the map, sending 900 trips a day; West by the west edge,
    /// 30.8 km from it; Near and Far, 10 km and 40 km east of Town, both
    /// inside; East by the east edge, 81.9 km from West. Far demand and the
    /// outside connections are on, demand by distance is off.
    private func edges() throws -> GameWorld {
        var world = try makeWorld(width: 5_300_000, height: 1_048_576, balance: 100_000)
        for x: Int64 in [2_000_000, 30_000, 2_640_000, 4_560_000, 5_270_000] {
            try world.buildStation(named: "S\(x)", at: PlanPoint(x: x, y: 524_288))
        }
        try world.setStationDemand(town, to: StationDemand(kind: .residential, dailyTrips: 900))
        for station in [west, near, far, east] {
            try world.setStationDemand(station, to: StationDemand(kind: .office, dailyTrips: 300))
        }
        world.setFarDemand(true)
        world.setOutsideConnections(true)
        XCTAssertEqual([town, west, near, far, east].map(world.isOutsideConnection), [false, true, false, false, true])
        return world
    }

    /// Every weight of one origin is in the same unit, thousandths of the
    /// attraction: a trip beyond the map draws by the whole of it.
    func testATripBeyondTheMapDrawsByTheWholeAttraction() throws {
        var world = try edges()
        XCTAssertEqual(world.farWeight(300, from: town, to: near), 300_000, "10 km")
        XCTAssertEqual(world.farWeight(300, from: town, to: far), 75_000, "40 km, a quarter")
        XCTAssertEqual(world.farWeight(300, from: town, to: west), 300_000, "30.8 km, but beyond the map")
        XCTAssertEqual(world.farWeight(300, from: west, to: town), 300_000, "the other way too")
        XCTAssertEqual(world.farWeight(300, from: west, to: far), 300_000, "70.8 km, but beyond the map")
        XCTAssertEqual(world.farWeight(300, from: west, to: east), 18_000, "400 ÷ 6703.5 = 0.0597, both outside")
        XCTAssertEqual(world.farWeight(300, from: town, to: StationID(rawValue: 99)), 300_000, "no distance to go by")
        XCTAssertEqual(world.farWeight(0, from: town, to: west), 0)

        world.setFarDemand(false)
        for destination in [west, near, far] {
            XCTAssertEqual(world.farWeight(300, from: town, to: destination), 300, "off, the attraction itself")
        }
    }

    /// Decision 2360: a trip beyond the map is one by both rules of
    /// distance, however near the two stations stand: 1 km from West, inside
    /// the map, it keeps all its trips where any other pair that near keeps
    /// some, and draws by the whole attraction, which demand by distance
    /// leaves as it is.
    func testATripBeyondTheMapIsOneByBothRulesOfDistance() throws {
        var world = try edges()
        let inside = try world.buildStation(named: "Inside", at: PlanPoint(x: 94_000, y: 524_288)).id
        let beside = try world.buildStation(named: "Beside", at: PlanPoint(x: 158_000, y: 524_288)).id
        XCTAssertFalse(world.isOutsideConnection(inside))
        for distance in [false, true] {
            world.setDistanceDemand(distance)
            for (a, b) in [(west, inside), (inside, west), (inside, beside), (beside, inside)] {
                XCTAssertEqual(world.farWeight(300, from: a, to: b), 300_000, "from \(a) to \(b)")
            }
            XCTAssertEqual([world.distancedTrips(900, from: west, to: inside), world.distancedTrips(900, from: inside, to: west)], [900, 900])
            if distance {
                XCTAssertLessThan(world.distancedTrips(900, from: inside, to: beside), 900, "1 km apart, some walk")
            } else {
                XCTAssertEqual(world.distancedTrips(900, from: inside, to: beside), 900)
            }
        }
    }

    /// GAMECORE-DISTANCE-DEMAND-FARWEIGHT-1000X: West drew Town's trips a
    /// thousandth as strongly as Near, whose attraction is the same: 1 of
    /// the 900 against Near's 719.
    func testAnOutsideConnectionDrawsLikeANearStationOfTheSameAttraction() throws {
        var world = try edges()
        try world.createLine(named: "Across", stops: [west, town, near, far])
        // 300,000 : 300,000 : 75,000 of 900.
        XCTAssertEqual([west, near, far].map { world.dailyDemand(from: town, to: $0) }, [400, 400, 100])
        XCTAssertEqual(world.dailyDemands(from: town), [west: 400, near: 400, far: 100])
        // The plan releases what the queries give.
        let plan = try XCTUnwrap(world.makePassengerPlan())
        for (index, flow) in plan.flows.enumerated() {
            let day = plan.hourly[index * 24..<(index + 1) * 24].reduce(0, +)
            XCTAssertEqual(day, world.dailyDemand(from: flow.origin, to: flow.destination))
        }
    }

    /// The other way: the outside's visitors went to the other outside
    /// connection, 81.9 km off, rather than into the town.
    func testTheOutsidesVisitorsGoIntoTheTown() throws {
        var world = try edges()
        try world.setStationDemand(west, to: StationDemand(kind: .residential, dailyTrips: 918))
        try world.createLine(named: "Town", stops: [west, town])
        try world.createLine(named: "Edge", stops: [west, east])
        // Town 900 × 1,000 against East 300 × 60 of 918.
        XCTAssertEqual([town, east].map { world.dailyDemand(from: west, to: $0) }, [900, 18])
    }

    /// The largest attraction, whole, shared among the largest day's trips
    /// stays inside an `Int64`.
    func testTheLargestWeightStaysWithinTheSharesBound() throws {
        let world = try edges()
        let largest = world.farWeight(StationDemand.maximumDailyTrips * 3_000, from: town, to: west)
        XCTAssertEqual(largest, 3_000_000_000_000)
        XCTAssertEqual(GameWorld.apportion(StationDemand.maximumDailyTrips, by: [largest, largest]), [500_000, 500_000])
    }

    func testItSavesOnlyWhenOn() throws {
        var world = try lapland()
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(world), as: UTF8.self).contains("farDemand"))
        world.setFarDemand(true)
        let data = try JSONEncoder().encode(world)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""farDemand":true"#))
        let loaded = try JSONDecoder().decode(GameWorld.self, from: data)
        XCTAssertEqual(loaded, world)
        XCTAssertTrue(loaded.farDemand)
    }
}
