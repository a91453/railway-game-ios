import GameCore
import GamePresentation
import XCTest

final class PerceivedJourneyTimeTests: XCTestCase {
    func testExtraDelayIsSeparateFromTheOnTimeRideAndWait() throws {
        func scenario(_ delay: Int) throws -> PerceivedJourneyTime {
            try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 900, waitSeconds: 120, extraDelaySeconds: delay))
        }

        let onTime = try scenario(0)
        XCTAssertEqual(onTime.extraDelay.perceivedHundredths, 0)
        XCTAssertEqual(onTime.perceivedHundredths, 106_440)
        let delayed = try scenario(600)
        XCTAssertEqual(delayed.onTimeInVehicle, onTime.onTimeInVehicle)
        XCTAssertEqual(delayed.wait, onTime.wait)
        XCTAssertEqual(delayed.extraDelay.perceivedHundredths, 180_600)
        XCTAssertEqual(delayed.elapsedSeconds - onTime.elapsedSeconds, 600)
        XCTAssertEqual(delayed.perceivedSeconds - onTime.perceivedSeconds, 1_806)
        XCTAssertEqual(delayed.difference(from: onTime).perceivedSeconds, 1_806)
        XCTAssertEqual(try scenario(0), onTime)
    }

    func testAirportWalkReplacesTheStandardWalk() throws {
        let standard = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 0, transferWalk: .standard(seconds: 100), waitSeconds: 0))
        let airport = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 0, transferWalk: .airport(seconds: 100), waitSeconds: 0))
        XCTAssertEqual(standard.airportWalk.seconds, 0)
        XCTAssertEqual(standard.standardWalk.perceivedHundredths, 13_900)
        XCTAssertEqual(airport.standardWalk.seconds, 0)
        XCTAssertEqual(airport.airportWalk.perceivedHundredths, 18_700)
        XCTAssertEqual(airport.elapsedSeconds, standard.elapsedSeconds)
        XCTAssertEqual(airport.perceivedSeconds, 187)
    }

    func testShorterTransferCanFeelLongerThanDirect() throws {
        let direct = try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 1_200, waitSeconds: 0))
        let transfer = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 900, transferWalk: .standard(seconds: 100), waitSeconds: 150))
        let difference = transfer.difference(from: direct)
        XCTAssertEqual(difference.elapsedSeconds, -50)
        XCTAssertEqual(difference.perceivedHundredths, 4_450)
        XCTAssertEqual(difference.perceivedSeconds, 45)
        XCTAssertEqual(direct.difference(from: transfer).perceivedSeconds, -45)
        XCTAssertFalse(difference.isScenarioEstimate)
    }

    func testRoundsOnlyAfterSummingOrComparingHundredths() throws {
        let trip = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 0, transferWalk: .standard(seconds: 1), waitSeconds: 1))
        XCTAssertEqual(trip.perceivedHundredths, 276)
        XCTAssertEqual(trip.perceivedSeconds, 3)
        let baseline = try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 1, waitSeconds: 1))
        XCTAssertEqual(baseline.perceivedSeconds, 2)
        XCTAssertEqual(trip.difference(from: baseline).perceivedHundredths, 39)
        XCTAssertEqual(trip.difference(from: baseline).perceivedSeconds, 0)
    }

    func testNegativeDurationsAndOverflowFailWithoutWrapping() throws {
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: -1, waitSeconds: 0))
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: 0, transferWalk: .airport(seconds: -1), waitSeconds: 0))
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: 0, waitSeconds: -1))
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: 0, waitSeconds: 0, extraDelaySeconds: -1))
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: 0, waitSeconds: 0, extraDelaySeconds: .max))
        XCTAssertNil(PerceivedJourneyTime(onTimeInVehicleSeconds: Int.max / 100, waitSeconds: 1))
        let large = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: Int.max / 100 - 2, transferWalk: .airport(seconds: 1), waitSeconds: 0))
        XCTAssertEqual(large.perceivedSeconds, Int.max / 100)
    }

    /// The first line ends at B. The second starts there or at a linked
    /// station C, a walk away. A direct service connects A and D too.
    private func network(walk: Bool) throws -> (GameWorld, StationID, StationID) {
        var world = try makeWorld(width: 600_000, height: 100_000, balance: 100_000_000)
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 50_000))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 420_000, y: 50_000))
        let edge = try world.buildTrackEdge(from: start, to: end)
        func station(_ name: String, at x: Int64) throws -> StationID {
            let id = try world.buildStation(named: name, at: PlanPoint(x: x, y: 51_000)).id
            try world.addTrackPlatform(id, on: edge, from: x - 2_000, to: x + 2_000)
            return id
        }
        func line(_ name: String, from: StationID, to: StationID) throws {
            let id = try world.createLine(named: name, stops: [from, to]).id
            try world.setLineServiceWindow(id, to: .allDay)
            try world.setLineTrainsInService(id, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        }
        let a = try station("A", at: 20_000)
        let b = try station("B", at: 120_000)
        let c = walk ? try station("C", at: 220_000) : b
        let d = try station("D", at: 320_000)
        if walk { _ = try world.linkTransfer(b, c) }
        try line("First", from: a, to: b)
        try line("Second", from: c, to: d)
        try line("Direct", from: a, to: d)
        world.setEconomyMode(.management)
        try world.setModeShift(.simple)
        return (world, a, d)
    }

    func testPlanEstimateIgnoresTransferPenaltyAndLeavesRoutesAndRevenueAlone() throws {
        let (world, from, to) = try network(walk: false)
        let routes = world.passengerRoutes(from: from, to: to)
        let allocations = world.passengerRouteAllocations(from: from, to: to, count: 100)
        let accounts = world.accounts
        let plan = JourneyPlan(world: world, from: from, to: to)
        let direct = try XCTUnwrap(plan.options.first { $0.transfers == 0 })
        let change = try XCTUnwrap(plan.options.first { $0.transfers == 1 })
        XCTAssertGreaterThan(change.transferMinutes, 0)
        XCTAssertEqual(change.walkMinutes, 0)
        XCTAssertNotNil(change.fare)

        let baseline = try XCTUnwrap(PerceivedJourneyTime(option: direct))
        let estimate = try XCTUnwrap(PerceivedJourneyTime(option: change, extraDelaySeconds: 600))
        XCTAssertTrue(estimate.isScenarioEstimate)
        XCTAssertTrue(estimate.difference(from: baseline).isScenarioEstimate)
        XCTAssertEqual(estimate.onTimeInVehicle.seconds, Int(change.rideMinutes) * 60)
        XCTAssertEqual(estimate.wait.seconds, Int(change.waitMinutes) * 60)
        XCTAssertEqual(estimate.standardWalk.seconds, 0)
        XCTAssertEqual(estimate.airportWalk.seconds, 0)
        XCTAssertEqual(estimate.elapsedSeconds, Int(change.rideMinutes + change.waitMinutes) * 60 + 600)
        XCTAssertEqual(estimate.extraDelay.perceivedHundredths, 180_600)

        XCTAssertEqual(world.passengerRoutes(from: from, to: to), routes)
        XCTAssertEqual(world.passengerRouteAllocations(from: from, to: to, count: 100), allocations)
        XCTAssertEqual(world.modeShift, .simple)
        XCTAssertEqual(world.accounts, accounts)
        XCTAssertEqual(JourneyPlan(world: world, from: from, to: to), plan)
    }

    func testExplicitWalkReplacesPlanMinutesEvenWhenTheLegHasAWalkFlag() throws {
        let (world, from, to) = try network(walk: true)
        let plan = JourneyPlan(world: world, from: from, to: to)
        let change = try XCTUnwrap(plan.options.first { $0.legs.contains(where: \.walksFromPrevious) })
        XCTAssertGreaterThan(change.walkMinutes, 0)
        let estimate = try XCTUnwrap(PerceivedJourneyTime(option: change))
        XCTAssertTrue(estimate.isScenarioEstimate)
        XCTAssertEqual(estimate.standardWalk.seconds, Int(change.walkMinutes) * 60)
        let noWalk = try XCTUnwrap(PerceivedJourneyTime(option: change, transferWalk: .standard(seconds: 0)))
        XCTAssertEqual(noWalk.standardWalk.seconds, 0)
        let airport = try XCTUnwrap(PerceivedJourneyTime(option: change, transferWalk: .airport(seconds: 91)))
        XCTAssertEqual(airport.standardWalk.seconds, 0)
        XCTAssertEqual(airport.airportWalk.seconds, 91)
        XCTAssertEqual(airport.elapsedSeconds, Int(change.rideMinutes + change.waitMinutes) * 60 + 91)
    }
}
