import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1318. The 36 m jet covers each 180 m approach in 20 game seconds.
final class AirportTaxiConflictResolverTests: XCTestCase {
    private typealias Resolver = AirportTaxiConflictResolver

    private func point(_ x: Float, _ z: Float) -> Map3DPoint { Map3DPoint(x, 0, z) }
    private var eastbound: [Map3DPoint] { [point(-180, 0), point(180, 0)] }
    private var southbound: [Map3DPoint] { [point(0, -180), point(0, 180)] }

    private func flight(_ index: Int, _ path: [Map3DPoint], scheduled: Double = 600, start: Double = 100,
                        slack: Double = 90, push: Map3DPoint? = nil) -> Resolver.Flight {
        Resolver.Flight(id: .init(field: 7, hours: 0, landing: false, index: index), kind: .regionalJet100,
                        scheduledSecond: scheduled, path: path, startSecond: start, slack: slack, pushbackFrom: push)
    }

    func testFourWayCrossingProtectsTheNoseAndTailWithoutASharedVertex() throws {
        let first = flight(9, eastbound, scheduled: 599)
        let second = flight(1, southbound)
        let schedule = Resolver.resolve([second, first])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        XCTAssertEqual(schedule.movements.map(\.flight.id), [first.id, second.id])
        XCTAssertEqual(schedule.conflicts.count, 1)
        let crossing = try XCTUnwrap(schedule.conflicts.first)
        XCTAssertEqual(crossing.kind, .crossing)
        XCTAssertEqual(crossing.priority, first.id)
        XCTAssertEqual(crossing.yielding, second.id)
        XCTAssertEqual(crossing.from, .zero)
        XCTAssertEqual(crossing.reserved.lowerBound, 120 - (18 + 1.3) / 9, accuracy: 1e-9)
        XCTAssertEqual(crossing.reserved.upperBound, 120 + 0.7 * 36 / 9, accuracy: 1e-9)
        XCTAssertEqual(crossing.requested, crossing.reserved)
        XCTAssertGreaterThanOrEqual(crossing.resolved.lowerBound, crossing.reserved.upperBound)

        let winner = try XCTUnwrap(schedule.movements.first)
        let yielding = try XCTUnwrap(schedule.movements.last)
        XCTAssertTrue(winner.holds.isEmpty)
        let hold = try XCTUnwrap(yielding.holds.first)
        XCTAssertLessThanOrEqual(hold.point.z, -19.3)
        XCTAssertEqual(yielding.ground(at: hold.interval.lowerBound), hold.point)
        XCTAssertEqual(winner.ground(at: 120), .zero)
        XCTAssertLessThanOrEqual(try XCTUnwrap(yielding.ground(at: 120)).z, -19.3)
        XCTAssertLessThan(hold.interval.upperBound - hold.interval.lowerBound, second.slack)
    }

    func testEntryExactlyAtReleaseDoesNotWait() {
        let gap = (18 + 1.3 + 0.7 * 36) / 9
        let schedule = Resolver.resolve([flight(1, eastbound), flight(2, southbound, start: 100 + gap, slack: 0)])
        XCTAssertTrue(schedule.conflicts.isEmpty)
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        XCTAssertTrue(schedule.movements.allSatisfy { $0.holds.isEmpty })
    }

    func testArrivalCountsRolloutAgainstSlackAndUsesItsOwnLength() throws {
        let landing = Map3DAircraft.Laid.Flight(time: 50, landing: true, runway: 0, kind: .longHaulWide, livery: 0,
                                                stand: 0, id: .init(field: 7, hours: 0, landing: true, index: 1))
        var plan = Map3DAircraft.Laid.Planned(flight: landing, from: .zero, to: point(3_000, 0), forward: point(1, 0), length: 3_000)
        XCTAssertNil(Resolver.Flight(plan))
        plan.stop = 30
        plan.rolled = 20
        plan.path = eastbound
        plan.total = 360
        let arrival = try XCTUnwrap(Resolver.Flight(plan))
        XCTAssertEqual(arrival.startSecond, 100)
        XCTAssertEqual(arrival.slack, 600 - 30 - 20 - 40)
        let schedule = Resolver.resolve([arrival, flight(2, southbound)])
        let crossing = try XCTUnwrap(schedule.conflicts.first)
        let length = Double(Map3DAircraftStudies.dimensions(.longHaulWide).length)
        XCTAssertEqual(crossing.reserved.upperBound, 120 + 0.7 * length / 9, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(crossing.resolved.lowerBound, crossing.reserved.upperBound)
    }

    func testHeadOnTrafficReservesTheWholeSharedEdgeBeforeEntry() throws {
        let a = flight(1, [point(-90, -90), point(-90, 0), point(90, 0), point(90, -90)])
        let b = flight(2, [point(90, 90), point(90, 0), point(-90, 0), point(-90, 90)])
        let schedule = Resolver.resolve([b, a])
        let edge = try XCTUnwrap(schedule.conflicts.first { $0.kind == .headOn })
        XCTAssertEqual(edge.from, point(90, 0))
        XCTAssertEqual(edge.to, point(-90, 0))
        XCTAssertEqual(edge.reserved.lowerBound, 110 - 19.3 / 9, accuracy: 1e-9)
        XCTAssertEqual(edge.reserved.upperBound, 130 + 25.2 / 9, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(edge.resolved.lowerBound, edge.reserved.upperBound)
        let waiting = try XCTUnwrap(schedule.movements.last)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(waiting.ground(at: 120)).z, 19.3)
    }

    func testHeadOnAlongPartOfAnEdgeWithDifferentGroundSamples() throws {
        // Same centre line, with a millimetre of rounding and another
        // ground-height sample in the middle of the westbound path.
        let west = flight(2, [point(90, 90), point(90, 0.001), Map3DPoint(0, 1, 0.002),
                              point(-90, 0.001), point(-90, 90)])
        let schedule = Resolver.resolve([west, flight(1, eastbound)])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        let edge = try XCTUnwrap(schedule.conflicts.first { $0.kind == .headOn && $0.from.x == 90 })
        XCTAssertEqual(edge.reserved.upperBound, 130 + 25.2 / 9, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(edge.resolved.lowerBound, edge.reserved.upperBound)
        XCTAssertEqual(schedule.movements.last?.holds.count, 1)
    }

    func testOpposingPushbacksKeepTheTurnNodeReservedUntilTheTailLeaves() throws {
        let a = flight(1, [.zero, point(0, 180)], push: point(-40, 0))
        let b = flight(2, [.zero, point(0, -180)], push: point(40, 0))
        let schedule = Resolver.resolve([b, a])
        let push = try XCTUnwrap(schedule.conflicts.first { $0.kind == .pushback })
        XCTAssertEqual(push.reserved.lowerBound, 100 + (40 - 19.3) / 2, accuracy: 1e-9)
        XCTAssertEqual(push.reserved.upperBound, 100 + 20 + 40 + 25.2 / 9, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(push.resolved.lowerBound, push.reserved.upperBound)
        let winner = try XCTUnwrap(schedule.movements.first)
        let waiting = try XCTUnwrap(schedule.movements.last)
        XCTAssertEqual(winner.ground(at: 140), .zero)
        XCTAssertEqual(waiting.ground(at: 140), b.pushbackFrom)
        XCTAssertTrue(schedule.diagnostics.isEmpty)
    }

    func testBlockedExitKeepsTheHoldUpstreamOfBothJunctions() throws {
        // The second junction lies only 18 m beyond the first, too close
        // for the 36 m jet to stop there without blocking the first.
        let a = flight(1, southbound)
        let b = flight(2, [point(18, -180), point(18, 180)], start: 106)
        let schedule = Resolver.resolve([a, b, flight(3, eastbound)])
        let through = try XCTUnwrap(schedule.movements.last)
        XCTAssertEqual(through.holds.count, 1)
        XCTAssertLessThanOrEqual(try XCTUnwrap(through.holds.first).point.x, -19.3)
        XCTAssertLessThanOrEqual(try XCTUnwrap(through.ground(at: 125)).x, -19.3)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(through.ground(at: 130)).x, 0)
        XCTAssertTrue(schedule.conflicts.allSatisfy { !$0.reserved.overlaps($0.resolved) })
    }

    func testAStartJunctionBlocksAHoldOnlyWhileStillOccupied() throws {
        let atStart = [point(-30, -180), point(-30, 180)]
        let crossing = flight(2, southbound, start: 83)
        let shortApproach = flight(3, [point(-30, 0), point(150, 0)])
        // The first jet is still taxiing, but passed the starting point
        // at second 85. Only the crossing 30 m on at second 103 matters.
        let clear = Resolver.resolve([flight(1, atStart, start: 65), crossing, shortApproach])
        XCTAssertTrue(clear.diagnostics.isEmpty)
        let waiting = try XCTUnwrap(clear.movements.last)
        XCTAssertLessThanOrEqual(try XCTUnwrap(waiting.ground(at: 103)).x, -19.3)

        let blocked = Resolver.resolve([flight(1, atStart, start: 80), crossing, shortApproach])
        let diagnostic = try XCTUnwrap(blocked.diagnostics.first)
        XCTAssertEqual(diagnostic.flight, shortApproach.id)
        XCTAssertEqual(diagnostic.reason, .noHoldPoint)
        XCTAssertTrue(try XCTUnwrap(blocked.movements.last).holds.isEmpty)
    }

    func testZeroSlackAndExactBudgetKeepTheOriginalClock() throws {
        let a = flight(1, eastbound)
        let blocked = Resolver.resolve([a, flight(2, southbound, slack: 0)])
        let required = try XCTUnwrap(blocked.diagnostics.first).requiredDelay
        XCTAssertGreaterThan(required, 0)
        for slack in [0, required] {
            let b = flight(2, southbound, slack: slack)
            let schedule = Resolver.resolve([b, a])
            XCTAssertEqual(schedule.diagnostics.count, 1)
            let diagnostic = try XCTUnwrap(schedule.diagnostics.first)
            XCTAssertEqual(diagnostic.flight, b.id)
            XCTAssertEqual(diagnostic.reason, .insufficientSlack)
            XCTAssertEqual(diagnostic.availableSlack, slack)
            let untouched = try XCTUnwrap(schedule.movements.last)
            XCTAssertTrue(untouched.holds.isEmpty)
            XCTAssertEqual(untouched.visualSecond(at: 120), 120)
            XCTAssertEqual(untouched.ground(at: 120), .zero)
        }
    }

    func testLaterConflictAfterFirstDelayRollsBackTheEntirePlanIfSlackRunsOut() throws {
        let a = flight(1, southbound)
        // Initially clear. Waiting for a at x = 0 puts c in b's way at x = 90.
        let b = flight(2, [point(90, -180), point(90, 180)], start: 116)
        let c = flight(3, eastbound, slack: 7)
        let schedule = Resolver.resolve([a, b, c])
        let diagnostic = try XCTUnwrap(schedule.diagnostics.first)
        XCTAssertEqual(diagnostic.flight, c.id)
        XCTAssertGreaterThan(diagnostic.requiredDelay, c.slack)
        let untouched = try XCTUnwrap(schedule.movements.last)
        XCTAssertTrue(untouched.holds.isEmpty)
        XCTAssertEqual(untouched.ground(at: 130), point(90, 0))

        let room = Resolver.resolve([a, b, flight(3, eastbound)])
        XCTAssertTrue(room.diagnostics.isEmpty)
        let held = try XCTUnwrap(room.movements.last)
        XCTAssertEqual(held.holds.count, 2)
        XCTAssertTrue(room.conflicts.allSatisfy { !$0.reserved.overlaps($0.resolved) })
        XCTAssertLessThan(try XCTUnwrap(held.ground(at: 136)).x, 90 - 19.3)
        XCTAssertEqual(held.visualSecond(at: 155), 155)
    }

    func testJumpingAcrossMidnightMatchesContinuousPositionsAndTiedPriorities() throws {
        let a = flight(1, eastbound, scheduled: 86_500, start: 86_380)
        let b = flight(2, southbound, scheduled: 86_500, start: 86_380)
        let c = flight(3, [point(-108, -144), point(108, 144)], scheduled: 86_500, start: 86_380)
        let schedule = Resolver.resolve([b, c, a])
        XCTAssertEqual(schedule.movements.map(\.flight.id), [a.id, b.id, c.id])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        let last = try XCTUnwrap(schedule.movements.last)
        let hold = try XCTUnwrap(last.holds.first)
        XCTAssertGreaterThan(hold.interval.upperBound - hold.interval.lowerBound, 9)
        let replay = (0...60).map { offset in
            schedule.movements.map { $0.ground(at: 86_380 + Double(offset)) }
        }
        for offset in [35, 0, 22, 60, 20, 29, 22] {
            let jumped = Resolver.resolve([c, a, b])
            XCTAssertEqual(jumped, schedule)
            XCTAssertEqual(jumped.movements.map { $0.ground(at: 86_380 + Double(offset)) }, replay[offset])
        }
    }

    func testCompanyTaxiHoldLeavesTheRunwayTimeTimetableAndTakingsAlone() throws {
        let world = ScreenshotScene.airRouteSongshan.make(in: .traditionalChinese)
        let routes = world.airRoutes, balance = world.economy.balance
        let route = try XCTUnwrap(Map3DAircraft.Traffic(world: world).routes.first)
        let minutes = world.airRouteDepartureMinutes(route.id)
        let leg = Map3DAircraft.Leg(route: route.id, departure: try XCTUnwrap(minutes.first), outbound: true, airport: route.airport)
        let roll = route.runwaySecond(of: leg, landing: false)
        let departure = Map3DAircraft.Laid.Flight(time: roll, landing: false, runway: 0, kind: route.kind, livery: 3,
                                                  stand: 0, id: .init(leg: leg, landing: false))
        var plan = Map3DAircraft.Laid.Planned(flight: departure, from: .zero, to: point(3_000, 0), forward: point(1, 0), length: 3_000)
        plan.rolled = 0
        plan.path = eastbound
        plan.parked = point(-180, -40)
        plan.node = point(-180, 0)
        plan.push = 20
        plan.total = 360
        plan.taxi = 40
        let company = try XCTUnwrap(Resolver.Flight(plan))
        XCTAssertEqual(company.startSecond, roll - 125)
        XCTAssertEqual(company.slack, 25)
        let earlier = flight(1, southbound, scheduled: roll - 1, start: roll - 65)
        let movement = try XCTUnwrap(Resolver.resolve([company, earlier]).movements.last)
        XCTAssertEqual(movement.flight.id, departure.id)
        let hold = try XCTUnwrap(movement.holds.first)
        let during = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        XCTAssertEqual(Map3DAircraft.Laid.pose(plan, second: movement.visualSecond(at: during))?.ground, hold.point)
        XCTAssertEqual(movement.visualSecond(at: roll), roll)
        XCTAssertEqual(movement.flight.scheduledSecond, route.runwaySecond(of: leg, landing: false))
        XCTAssertEqual(world.airRouteDepartureMinutes(route.id), minutes)
        XCTAssertEqual(world.airRoutes, routes)
        XCTAssertEqual(world.economy.balance, balance)
    }

    func testTiedCompanyFlightsUseLegFieldsAndReserveAStoppedAircraft() throws {
        func leg(_ route: Int, _ path: [Map3DPoint], start: Double) -> Resolver.Flight {
            let leg = Map3DAircraft.Leg(route: AirRouteID(rawValue: route), departure: 0, outbound: true, airport: 1)
            return Resolver.Flight(id: .init(leg: leg, landing: false), kind: .regionalJet100, scheduledSecond: 600,
                                   path: path, startSecond: start, slack: 60)
        }
        let first = leg(1, southbound, start: 100)
        let second = leg(2, eastbound, start: 100)
        // Second holds just before x = -20, so it still occupies this
        // crossing at 124 even though its original tail cleared by 121.
        let third = leg(3, [point(-20, -180), point(-20, 180)], start: 104)
        let schedule = Resolver.resolve([third, second, first])
        XCTAssertEqual(schedule.movements.map(\.flight.id), [first.id, second.id, third.id])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        let conflict = try XCTUnwrap(schedule.conflicts.first { $0.yielding == third.id })
        XCTAssertEqual(conflict.priority, second.id)
        XCTAssertTrue(conflict.reserved.contains(124))
        XCTAssertFalse(conflict.reserved.overlaps(conflict.resolved))
    }
}
