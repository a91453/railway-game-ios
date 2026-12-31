@testable import GamePresentation
import XCTest

/// Decision 1399. Aircraft meeting at one taxiway junction take it one at
/// a time (decision 1318's reservation), and the one that waits stops with
/// its nose outside the wingtip of the one going through. Each aircraft is
/// drawn as two lines, its fuselage and its wing; no two may come within a
/// margin at any moment. Under decision 1318's hold line (the nose 2.3 m
/// short of the junction) every case below overlapped.
final class AirportTaxiConflictResolverWingtipTests: XCTestCase {
    private typealias Resolver = AirportTaxiConflictResolver

    private func point(_ x: Float, _ z: Float) -> Map3DPoint { Map3DPoint(x, 0, z) }

    private func flight(_ index: Int, _ path: [Map3DPoint], kind: Map3DAircraft.Kind = .regionalJet100,
                        start: Double = 100, slack: Double = 90) -> Resolver.Flight {
        Resolver.Flight(id: .init(field: 7, hours: 0, landing: false, index: index), kind: kind,
                        scheduledSecond: 600, path: path, startSecond: start, slack: slack)
    }

    /// Fuselage (tail to nose) and wing (tip to tip) at `second`, or nil
    /// off the taxi path. These flights have no pushback.
    private func body(_ movement: Resolver.Movement, at second: Double) -> [(Map3DPoint, Map3DPoint)]? {
        let flight = movement.flight
        let taxied = (movement.visualSecond(at: second) - flight.startSecond) * Map3DAircraft.taxiSpeed
        guard taxied >= 0, taxied < Map3DAircraft.Laid.length(of: flight.path) else { return nil }
        let at = Map3DAircraft.Laid.point(on: flight.path, at: taxied)
        let size = Map3DAircraftStudies.dimensions(flight.kind)
        let along = at.forward * (size.length / 2)
        let across = Map3DPoint(at.forward.z, 0, -at.forward.x) * (size.wingspan / 2)
        return [(at.point - along, at.point + along), (at.point - across, at.point + across)]
    }

    private func distance(_ p: Map3DPoint, _ a: Map3DPoint, _ b: Map3DPoint) -> Double {
        let ax = Double(b.x - a.x), az = Double(b.z - a.z), px = Double(p.x - a.x), pz = Double(p.z - a.z)
        let squared = ax * ax + az * az
        let t = squared == 0 ? 0 : min(1, max(0, (px * ax + pz * az) / squared))
        return ((px - ax * t) * (px - ax * t) + (pz - az * t) * (pz - az * t)).squareRoot()
    }

    private func gap(_ a: (Map3DPoint, Map3DPoint), _ b: (Map3DPoint, Map3DPoint)) -> Double {
        func side(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint) -> Double {
            Double(r.z - p.z) * Double(q.x - p.x) - Double(q.z - p.z) * Double(r.x - p.x)
        }
        let d1 = side(b.0, b.1, a.0), d2 = side(b.0, b.1, a.1), d3 = side(a.0, a.1, b.0), d4 = side(a.0, a.1, b.1)
        if d1 != 0, d2 != 0, (d1 > 0) != (d2 > 0), (d3 > 0) != (d4 > 0) { return 0 }
        return min(distance(a.0, b.0, b.1), distance(a.1, b.0, b.1), distance(b.0, a.0, a.1), distance(b.1, a.0, a.1))
    }

    /// The least distance between any two aircraft's lines, sampled every
    /// 0.05 s from second 90 to 240.
    private func closest(_ schedule: Resolver.Schedule) -> Double {
        var least = Double.infinity
        for step in 0...3_000 {
            let second = 90 + Double(step) * 0.05
            let bodies = schedule.movements.map { body($0, at: second) }
            for i in bodies.indices {
                for j in bodies.indices where j > i {
                    guard let a = bodies[i], let b = bodies[j] else { continue }
                    for x in a { for y in b { least = min(least, gap(x, y)) } }
                }
            }
        }
        return least
    }

    /// How long `movement` waits in all.
    private func waited(_ movement: Resolver.Movement) -> Double {
        movement.holds.reduce(0) { $0 + $1.interval.upperBound - $1.interval.lowerBound }
    }

    func testCrossingHoldsOutsideTheWingtipAndPassesAfterRelease() throws {
        for (first, second) in [(Map3DAircraft.Kind.regionalJet100, Map3DAircraft.Kind.regionalJet100), (.wideJet, .narrowJet)] {
            let east = flight(1, [point(-180, 0), point(180, 0)], kind: first)
            let south = flight(2, [point(0, -180), point(0, 180)], kind: second)
            let schedule = Resolver.resolve([south, east])
            XCTAssertTrue(schedule.diagnostics.isEmpty)
            // Both reach the junction at second 120: the tie goes by
            // flight number, and the second never goes first.
            XCTAssertEqual(schedule.movements.map(\.flight.id), [east.id, south.id])
            let crossing = try XCTUnwrap(schedule.conflicts.first)
            XCTAssertEqual(crossing.priority, east.id)
            XCTAssertFalse(crossing.reserved.overlaps(crossing.resolved))
            let winner = try XCTUnwrap(schedule.movements.first)
            let waiting = try XCTUnwrap(schedule.movements.last)
            XCTAssertTrue(winner.holds.isEmpty)
            XCTAssertEqual(waiting.holds.count, 1)
            let hold = try XCTUnwrap(waiting.holds.first)

            // The nose waits outside the passing wingtip.
            let nose = Double(-hold.point.z) - Double(Map3DAircraftStudies.dimensions(second).length) / 2
            let wingtip = Double(Map3DAircraftStudies.dimensions(first).wingspan) / 2
            XCTAssertGreaterThanOrEqual(nose, wingtip + Map3DAircraft.wingtipClearance - 0.01)
            let during = (hold.interval.lowerBound + hold.interval.upperBound) / 2
            XCTAssertEqual(try XCTUnwrap(waiting.ground(at: during)), hold.point)

            // Released when decision 1318 released it: it reaches the
            // junction exactly the wait later than planned.
            let wait = crossing.reserved.upperBound - crossing.requested.lowerBound
            XCTAssertEqual(hold.interval.upperBound - hold.interval.lowerBound, wait, accuracy: 1e-9)
            XCTAssertEqual(waiting.visualSecond(at: hold.interval.upperBound + 5), hold.interval.upperBound + 5 - wait, accuracy: 1e-9)
            XCTAssertGreaterThan(try XCTUnwrap(waiting.ground(at: hold.interval.upperBound + 10)).z, 0, "through the junction")

            XCTAssertGreaterThan(closest(schedule), 4, "\(first) and \(second)")
        }
    }

    func testOpposingTurnsIntoOneJunctionTakeItInTurn() throws {
        // From the west turning south, and from the east turning north.
        let west = flight(1, [point(-180, 0), .zero, point(0, 180)])
        let east = flight(2, [point(180, 0), .zero, point(0, -180)])
        let schedule = Resolver.resolve([east, west])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        XCTAssertEqual(schedule.movements.map(\.flight.id), [west.id, east.id])
        XCTAssertTrue(try XCTUnwrap(schedule.movements.first).holds.isEmpty)
        let waiting = try XCTUnwrap(schedule.movements.last)
        let hold = try XCTUnwrap(waiting.holds.first)
        XCTAssertEqual(waiting.holds.count, 1)
        XCTAssertGreaterThanOrEqual(hold.point.x, 18 + 15.005 + 4.5 - 0.01)
        XCTAssertEqual(hold.point.z, 0, accuracy: 1e-3)
        // After the release it has turned north through the junction.
        XCTAssertLessThan(try XCTUnwrap(waiting.ground(at: hold.interval.upperBound + 15)).z, 0)
        XCTAssertGreaterThan(closest(schedule), 4)
    }

    func testThreeAircraftConvergingOnOneJunctionAllPassWithoutDeadlock() throws {
        // Three taxiways through one junction, 60° apart, each aircraft
        // reaching it at second 120.
        let s: Float = 155.88457
        let first = flight(1, [point(-180, 0), point(180, 0)], kind: .narrowJet)
        let second = flight(2, [point(-90, -s), point(90, s)], kind: .regionalJet100)
        let third = flight(3, [point(90, -s), point(-90, s)], kind: .wideJet)
        let schedule = Resolver.resolve([third, first, second])
        XCTAssertTrue(schedule.diagnostics.isEmpty)
        XCTAssertEqual(schedule.movements.map(\.flight.id), [first.id, second.id, third.id])
        XCTAssertEqual(schedule.movements.map(\.holds.count), [0, 1, 1])
        XCTAssertTrue(schedule.conflicts.allSatisfy { !$0.reserved.overlaps($0.resolved) })
        // The third waits for both and goes last.
        let last = try XCTUnwrap(schedule.movements.last), middle = schedule.movements[1]
        XCTAssertGreaterThan(waited(last), waited(middle))
        // Each reaches the end of its way: nobody is left waiting.
        for movement in schedule.movements {
            let end = movement.flight.startSecond + Map3DAircraft.Laid.length(of: movement.flight.path) / Map3DAircraft.taxiSpeed + waited(movement)
            let near = try XCTUnwrap(movement.ground(at: end - 0.05))
            XCTAssertLessThan((near - movement.flight.path[movement.flight.path.count - 1]).length, 1)
            XCTAssertNil(movement.ground(at: end + 0.05))
        }
        XCTAssertGreaterThan(closest(schedule), 1)
        // Any order in, the same schedule out.
        XCTAssertEqual(Resolver.resolve([second, third, first]), schedule)
    }
}
