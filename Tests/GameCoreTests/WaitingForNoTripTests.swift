import Foundation
@testable import GameCore
import XCTest

/// Decision 1101: 0.6.0 (157) let passengers wait at a stop of a line with
/// runs for a train going a way every run passes it (decision 605), and the
/// world's check refused every save made while they waited. Their routes
/// now leave such stops out, and a save holding them loads, the group sent
/// away and counted as abandoned. The network is ``LocalPassTests``': West,
/// A, Middle, B and East.
final class WaitingForNoTripTests: XCTestCase {
    private func at(_ seconds: Int64, _ dwell: Int64 = 0) -> LineRunTime { LineRunTime(arrival: seconds, departure: seconds + dwell) }

    private let callingEverywhere = [
        LineRun(from: 0, to: 4, times: [0, 180, 420, 660, 900].map { LineRunTime(arrival: $0, departure: $0) }),
        LineRun(from: 4, to: 0, times: [1_200, 1_380, 1_620, 1_860, 2_100].map { LineRunTime(arrival: $0, departure: $0) }),
    ]
    /// Out calling everywhere; back calling only at East, Middle and West.
    private var backPassingAAndB: [LineRun] {
        [callingEverywhere[0], LineRun(from: 4, to: 0, times: [at(1_200), at(1_620), at(2_100)], passes: [3, 1])]
    }

    private func world(runs: [LineRun]) throws -> (world: GameWorld, line: LineID, stations: [StationID]) {
        var (world, line, ids) = try LocalPassTests.world()
        world.setPassengerRoutingMode(.network)
        try world.setLineRuns(line, to: runs)
        // Two trains standing at West, as in ``PassingRunTests``.
        for (i, edge) in [1, 6].enumerated() {
            let id = try world.purchaseTrain(named: "T\(i + 1)").id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: 14_336))
            try world.setTrainContinuation(id, along: [], stoppingAt: 14_336)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: line)
        }
        // Within the line's hours (from 06:00), when its runs are planned.
        world.clock = GameClock(now: GameTime(minutes: 420), speed: .normal)
        return (world, line, ids)
    }

    func testAStretchLeavesOutTheStopsEveryRunThatWayPasses() throws {
        let (world, line, _) = try world(runs: backPassingAAndB)
        let served = try XCTUnwrap(world.line(id: line))
        XCTAssertEqual(served.runStretchCalls(outbound: true), [[0, 1, 2, 3, 4]])
        XCTAssertEqual(served.runStretchCalls(outbound: false), [[0, 2, 4]])
        let plain = try XCTUnwrap(self.world(runs: callingEverywhere).world.line(id: line))
        XCTAssertEqual(plain.runStretchCalls(outbound: false), plain.runStretches(outbound: false).map { Array($0) },
                       "without passes, every stop of each stretch, as before")
    }

    func testNoRouteWaitsForATrainThatPassesItsStop() throws {
        let (world, _, ids) = try world(runs: backPassingAAndB)
        let (west, a, middle, east) = (ids[0], ids[1], ids[2], ids[4])
        for route in world.passengerRoutes(from: a, to: west) + world.passengerRoutes(from: east, to: a) {
            XCTAssertFalse(route.legs.contains { $0.direction == .inbound && ($0.from == a || $0.to == a) },
                           "no train going back calls at A")
        }
        let back = try XCTUnwrap(world.passengerRoutes(from: east, to: west).first)
        XCTAssertEqual(back.legs.map(\.from), [east])
        XCTAssertFalse(world.passengerRoutes(from: middle, to: west).isEmpty, "Middle is called at going back")
    }

    /// A save made while a group waited at A for a train back to West
    /// loads; the group leaves, counted as abandoned at A.
    func testASaveWithPassengersWaitingForNoTripLoads() throws {
        var (world, line, ids) = try world(runs: callingEverywhere)
        let (west, a) = (ids[0], ids[1])
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: west).first)
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: route))
        XCTAssertEqual(journey.legs.map(\.direction), [.inbound])
        try world.setLineRuns(line, to: backPassingAAndB)
        if !world.passengers.contains(where: { $0.station == a }) {
            world.passengers.insert(StationPassengers(station: a), at: world.passengers.firstIndex { $0.station > a } ?? world.passengers.count)
        }
        let record = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[record].release(4, along: journey, at: GameTime(minutes: 419))
        XCTAssertNotNil(world.passengerProblem(), "the world as 157 left it")
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 4)

        let loaded = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))

        XCTAssertNil(loaded.passengerProblem())
        let ledger = loaded.passengerLedger(of: a)
        XCTAssertEqual(ledger.released, 4)
        XCTAssertEqual(ledger.waiting, 0)
        XCTAssertEqual(ledger.abandoned, 4)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(loaded)), loaded, "and saves again as it loaded")
    }

    /// Decision 2194: where only passengers changing trains waited, the
    /// station keeps no record once they are sent away: the world loaded
    /// saves and loads again (a record with nothing in it is refused).
    func testAStationOnlyTransfersWaitedAtKeepsNoRecord() throws {
        var (world, line, ids) = try world(runs: callingEverywhere)
        let (middle, b, east) = (ids[2], ids[3], ids[4])
        // Out from Middle to East, then back from East to B, where no train
        // going back calls any more.
        let legs = [("outbound", middle, east), ("inbound", east, b)].map {
            ["line": line.rawValue, "direction": $0.0, "from": $0.1.rawValue, "to": $0.2.rawValue] as [String: Any]
        }
        func journey(at leg: Int) throws -> PassengerJourney {
            let object: [String: Any] = ["origin": middle.rawValue, "destination": b.rawValue, "legs": legs, "current": leg]
            return try JSONDecoder().decode(PassengerJourney.self, from: JSONSerialization.data(withJSONObject: object))
        }
        try world.setLineRuns(line, to: backPassingAAndB)
        world.passengers = []
        var origin = StationPassengers(station: middle), transfer = StationPassengers(station: east)
        origin.release(4, along: try journey(at: 0), at: GameTime(minutes: 419))
        XCTAssertEqual(origin.abandonGroups { _ in false }.map(\.count), [4], "they ride to East")
        _ = transfer.enqueueTransfer(4, along: try journey(at: 1), at: GameTime(minutes: 419), readyAt: GameTime(minutes: 419))
        world.passengers = [origin, transfer]
        XCTAssertNotNil(world.passengerProblem())

        let loaded = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))

        XCTAssertEqual(loaded.passengers.map(\.station), [middle], "nothing is left to keep at East")
        XCTAssertEqual(loaded.passengerLedger(of: middle).abandoned, 4)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(loaded)), loaded, "and saves again as it loaded")
    }

    /// A save the check refuses for anything else is still refused.
    func testOtherProblemsAreStillRefused() throws {
        var (world, _, ids) = try world(runs: callingEverywhere)
        world.passengers.insert(StationPassengers(station: StationID(rawValue: 999)), at: world.passengers.count)
        _ = ids
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)))
    }
}
