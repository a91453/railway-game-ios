import Foundation
@testable import GameCore
import XCTest

/// The planned flows of the ride legs (``GameWorld/plannedPassengerLegFlows()``)
/// of a direct plan, which names the line each pair rides and no routes
/// (decision 2183): before it they were an empty list, as if nobody rode.
final class PassengerLegFlowTests: XCTestCase {
    private func leg(_ line: Int, _ direction: LineDirection, _ from: Int, _ to: Int) -> PassengerRouteLeg {
        PassengerRouteLeg(line: LineID(rawValue: line), pattern: nil, direction: direction, from: StationID(rawValue: from),
                          to: StationID(rawValue: to), rideSeconds: 60)
    }

    private func flow(
        _ from: Int, _ to: Int, _ line: Int, _ direction: LineDirection, choices: [GameWorld.PassengerPlan.Choice] = []
    ) -> GameWorld.PassengerPlan.Flow {
        .init(origin: StationID(rawValue: from), record: 0, destination: StationID(rawValue: to),
              trip: PassengerTrip(line: LineID(rawValue: line), direction: direction), choices: choices)
    }

    private func hours(_ trips: [Int: Int64]) -> [Int64] {
        (0..<24).map { trips[$0] ?? 0 }
    }

    func testAPairWithoutRoutesRidesItsLine() throws {
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: 0))
        let route = PassengerRoute(legs: [leg(1, .outbound, 1, 2), leg(2, .outbound, 2, 3)], rideMinutes: 2, waitMinutes: 2,
                                   transferSeconds: 0, walkSeconds: 0)
        let changing = try XCTUnwrap(PassengerJourney(origin: StationID(rawValue: 1), route: route))
        let flows = [
            flow(1, 2, 1, .outbound), flow(2, 1, 1, .inbound),
            // A pair with routes goes by them, not by the line named.
            flow(1, 3, 9, .outbound, choices: [.init(journey: changing, weight: 1)]),
            // Two pairs of one leg are added up; one without trips has none.
            flow(1, 2, 1, .outbound), flow(3, 1, 2, .inbound),
        ]
        let hourly = hours([0: 5, 23: 7]) + hours([8: 3]) + hours([8: 4]) + hours([0: 1]) + hours([:])
        world.passengerPlan.plan = .some(GameWorld.PassengerPlan(flows: flows, hourly: hourly))
        let answer = try XCTUnwrap(world.plannedPassengerLegFlows())
        XCTAssertEqual(answer.map { [$0.line.rawValue, $0.from.rawValue, $0.to.rawValue] }, [[1, 2, 1], [1, 1, 2], [2, 2, 3]])
        XCTAssertEqual(answer.map(\.direction), [.inbound, .outbound, .outbound])
        XCTAssertEqual(answer.map(\.hourly), [hours([8: 3]), hours([0: 6, 8: 4, 23: 7]), hours([8: 4])])
    }

    /// A save from before the network plan, whose passengers still ride
    /// direct: 12 pairs with 80,000 trips a day, all on their lines' legs.
    func testADirectSavesTripsAreAllOnItsLines() throws {
        let data = try Data(contentsOf: SavedGameTests.fixtures.appendingPathComponent("v2-demo-90-minutes.json"))
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(world.passengerRoutingMode, .direct)
        try world.advance(ticks: 1)
        let plan = try XCTUnwrap(try XCTUnwrap(world.passengerPlan.plan))
        XCTAssertEqual(plan.flows.count, 12)
        XCTAssertTrue(plan.flows.allSatisfy(\.choices.isEmpty))
        let flows = try XCTUnwrap(world.plannedPassengerLegFlows())
        XCTAssertEqual(flows.flatMap(\.hourly).reduce(0, +), 80_000)
        XCTAssertEqual(plan.hourly.reduce(0, +), 80_000)
        XCTAssertEqual(Set(flows.map { [$0.line.rawValue, $0.from.rawValue, $0.to.rawValue] }),
                       Set(plan.flows.map { [$0.trip.line.rawValue, $0.origin.rawValue, $0.destination.rawValue] }))
        // Only read: the world runs on as it would.
        let before = world
        _ = world.plannedPassengerLegFlows()
        XCTAssertEqual(world, before)
    }
}
