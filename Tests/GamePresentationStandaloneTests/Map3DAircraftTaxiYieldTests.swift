import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1354 (TAXI-CONFLICT-3D-WIRING): verifies that `Map3DAircraft.Laid`
/// resolves airport ground taxi/pushback conflicts via `AirportTaxiConflictResolver`
/// with per-hour caching, and keeps 3D scene sampling and `FollowAircraft`
/// 100% synchronized without shifting runway times or regressing unconflicted flights.
final class Map3DAircraftTaxiYieldTests: XCTestCase {
    private func point(_ x: Float, _ z: Float) -> Map3DPoint { Map3DPoint(x, 0, z) }

    /// Builds a flat test airfield with a 3,000 m east-west runway, two stands
    /// (stand 0 for the hour's first landing, stand 1 for its first take-off),
    /// and deterministic stand rotation across all three hour lanes.
    private func makeField(
        stands: [(nose: Map3DPoint, forward: Map3DPoint)],
        taxiways: [[Map3DPoint]]
    ) -> Map3DAircraft.Laid.Field {
        var field = Map3DAircraft.Laid.Field(
            seed: 19,
            airports: [0],
            stands: stands.map { .init(nose: $0.nose, forward: $0.forward, room: 57) },
            runways: [.init(a: point(0, 0), b: point(3_000, 0), length: 3_000)],
            wide: 0,
            propeller: 0
        )
        field.layTaxiways(taxiways)
        // Each hour lane gets [0, 1]: slot 0 (first landing) -> stand 0,
        // slot 1 (first take-off) -> stand 1.
        field.rotation = [0, 0, 0, 1, 1, 1]
        return field
    }

    private func makeRoute(id: Int, departureMinute: Int64, flightMinutes: Int64 = 180) -> Map3DAircraft.Route {
        Map3DAircraft.Route(
            id: AirRouteID(rawValue: id),
            airport: 0,
            far: nil,
            kind: .narrowJet,
            minutes: [departureMinute],
            flightMinutes: flightMinutes,
            grounded: false,
            farX: 0,
            farY: 1_000_000,
            homeX: 0,
            homeY: 0
        )
    }

    private func makeTraffic(day: Int64 = 0, routes: [Map3DAircraft.Route]) -> Map3DAircraft.Traffic {
        Map3DAircraft.Traffic(
            day: day,
            landings: [Array(repeating: 0, count: 24)],
            takeOffs: [Array(repeating: 0, count: 24)],
            routes: routes
        )
    }

    /// Crossing airfield: landing A taxis south along x = 1,800 (z: 0 -> 400);
    /// take-off B taxis west along z = 200 (x: 2,100 -> 700), meeting A at (1,800, 200).
    private func crossingField() -> Map3DAircraft.Laid.Field {
        makeField(
            stands: [
                (nose: point(1_800, 455), forward: point(0, 1)),
                (nose: point(2_100, 280), forward: point(0, 1)),
            ],
            taxiways: [
                [point(1_800, 0), point(1_800, 200), point(1_800, 400)],
                [point(2_100, 200), point(1_800, 200), point(700, 200), point(700, 0)],
            ]
        )
    }

    /// Pushback-yield airfield: landing A passes node (1,500, 200) on its way
    /// to stand 0 just as take-off B is due to push back from stand 1 to that node.
    private func pushbackField() -> Map3DAircraft.Laid.Field {
        makeField(
            stands: [
                (nose: point(1_500, 455), forward: point(0, 1)),
                (nose: point(1_500, 120), forward: point(0, -1)),
            ],
            taxiways: [
                [point(1_800, 0), point(1_800, 200), point(1_500, 200), point(1_500, 400)],
                [point(1_500, 200), point(600, 200), point(600, 0)],
            ]
        )
    }

    /// Head-on corridor airfield: landing A taxis east along (1,800, 200) -> (1,800 + span, 200),
    /// while take-off B taxis west along the exact same segment in reverse.
    private func headOnField(sharedSpan: Float) -> Map3DAircraft.Laid.Field {
        let eastX: Float = 1_800 + sharedSpan
        return makeField(
            stands: [
                (nose: point(eastX, 455), forward: point(0, 1)),
                (nose: point(2_100, 280), forward: point(0, 1)),
            ],
            taxiways: [
                [point(1_800, 0), point(1_800, 200), point(eastX, 200), point(eastX, 400)],
                [point(2_100, 200), point(eastX, 200), point(1_800, 200), point(700, 200), point(700, 0)],
            ]
        )
    }

    private func unheldPlan(for id: Map3DAircraft.FlightID, on field: Map3DAircraft.Laid.Field,
                            day: Int64, hour: Int, traffic: Map3DAircraft.Traffic) throws -> Map3DAircraft.Laid.Planned {
        let flight = try XCTUnwrap(Map3DAircraft.Laid.flights(of: field, day: day, hour: hour, traffic: traffic).first { $0.id == id })
        return try XCTUnwrap(Map3DAircraft.Laid.plan(flight, on: field, northEast: Map3DAircraft.Laid.landsNorthEast(day: day)))
    }

    // MARK: - Crossing hold

    func testTaxiCrossingHoldsYieldingAircraftUpstreamAndKeepsRunwayTime() throws {
        let field = crossingField()
        let laid = Map3DAircraft.Laid(fields: [field])
        // Landing A touches down at 09:00:00 (32,400 s); take-off B rolls at 09:04:00 (32,640 s).
        let arrivalRoute = makeRoute(id: 1, departureMinute: 370)
        let departureRoute = makeRoute(id: 2, departureMinute: 534)
        let traffic = makeTraffic(routes: [arrivalRoute, departureRoute])

        let arrivalID = Map3DAircraft.FlightID(leg: .init(route: arrivalRoute.id, departure: 370, outbound: false, airport: 0), landing: true)
        let departureID = Map3DAircraft.FlightID(leg: .init(route: departureRoute.id, departure: 534, outbound: true, airport: 0), landing: false)

        let taxi = laid.taxiSchedule(of: 0, centerHours: 9, traffic: traffic)
        XCTAssertTrue(taxi.schedule.diagnostics.isEmpty)
        let crossing = try XCTUnwrap(taxi.schedule.conflicts.first { $0.kind == .crossing })
        XCTAssertEqual(crossing.priority, arrivalID)
        XCTAssertEqual(crossing.yielding, departureID)
        XCTAssertNil(taxi.holds[arrivalID], "priority arrival never yields")

        let hold = try XCTUnwrap(taxi.holds[departureID]?.holds.first)
        let clearance = Map3DAircraftStudies.dimensions(.narrowJet).length / 2 + 1.3
        XCTAssertGreaterThanOrEqual(hold.point.x, 1_800 + clearance, "hold line stays clear of crossing")

        // Sample 3D scene during the hold: yielding aircraft remains stationary upstream of (1,800, 200).
        let duringEarly = hold.interval.lowerBound + 0.5
        let duringMid = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        let duringLate = hold.interval.upperBound - 0.5
        for second in [duringEarly, duringMid, duringLate] {
            let drawn = try XCTUnwrap(laid.aircraft(second: second, traffic: traffic).first { $0.flight == departureID })
            XCTAssertEqual(drawn.phase, .taxiOut)
            XCTAssertEqual(drawn.ground.x, hold.point.x, accuracy: 1e-3)
            XCTAssertEqual(drawn.ground.z, hold.point.z, accuracy: 1e-3)
            XCTAssertGreaterThanOrEqual(drawn.ground.x, 1_800 + clearance)
        }

        // Once the priority arrival clears, the yielding departure resumes taxiing past the crossing.
        let resumed = try XCTUnwrap(laid.aircraft(second: hold.interval.upperBound + 10, traffic: traffic).first { $0.flight == departureID })
        XCTAssertEqual(resumed.phase, .taxiOut)
        XCTAssertLessThan(resumed.ground.x, 1_800, "resumed west past the crossing")

        // Runway take-off roll still starts at the exact original scheduled second (32,640 s).
        let unheldDeparture = try unheldPlan(for: departureID, on: field, day: 0, hour: 9, traffic: traffic)
        let rollTime = unheldDeparture.flight.time
        XCTAssertEqual(rollTime, 32_640)
        for offset in [-1.0, 0.5, 5.0, 20.0] {
            let actual = try XCTUnwrap(laid.aircraft(of: departureID, second: rollTime + offset, traffic: traffic))
            let baseline = try XCTUnwrap(Map3DAircraft.Laid.pose(unheldDeparture, second: rollTime + offset))
            XCTAssertEqual(actual.phase, baseline.phase)
            XCTAssertEqual(actual.ground, baseline.ground)
            XCTAssertEqual(actual.height, baseline.height)
        }
        // Priority arrival pose matches unheld baseline at every point.
        let unheldArrival = try unheldPlan(for: arrivalID, on: field, day: 0, hour: 9, traffic: traffic)
        for second in stride(from: 32_400.0, through: 32_520.0, by: 5.0) {
            let actual = try XCTUnwrap(laid.aircraft(of: arrivalID, second: second, traffic: traffic))
            let baseline = try XCTUnwrap(Map3DAircraft.Laid.pose(unheldArrival, second: second))
            XCTAssertEqual(actual.ground, baseline.ground)
            XCTAssertEqual(actual.phase, baseline.phase)
        }
    }

    // MARK: - Pushback hold at stand

    func testPushbackYieldKeepsAircraftAtStandUntilClear() throws {
        let field = pushbackField()
        let laid = Map3DAircraft.Laid(fields: [field])
        // Landing A at 09:00:00 (32,400 s); take-off B at 09:05:00 (32,700 s).
        let arrivalRoute = makeRoute(id: 1, departureMinute: 370)
        let departureRoute = makeRoute(id: 2, departureMinute: 535)
        let traffic = makeTraffic(routes: [arrivalRoute, departureRoute])

        let departureID = Map3DAircraft.FlightID(leg: .init(route: departureRoute.id, departure: 535, outbound: true, airport: 0), landing: false)
        let unheldDeparture = try unheldPlan(for: departureID, on: field, day: 0, hour: 9, traffic: traffic)

        let taxi = laid.taxiSchedule(of: 0, centerHours: 9, traffic: traffic)
        XCTAssertTrue(taxi.schedule.diagnostics.isEmpty)
        let conflict = try XCTUnwrap(taxi.schedule.conflicts.first { $0.kind == .pushback })
        XCTAssertEqual(conflict.yielding, departureID)

        let hold = try XCTUnwrap(taxi.holds[departureID]?.holds.first)
        XCTAssertEqual(hold.point.x, unheldDeparture.parked.x, accuracy: 1e-3)
        XCTAssertEqual(hold.point.z, unheldDeparture.parked.z, accuracy: 1e-3)

        // While holding for pushback clearance, the aircraft stays parked at its stand.
        let midHold = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        let heldDrawn = try XCTUnwrap(laid.aircraft(second: midHold, traffic: traffic).first { $0.flight == departureID })
        XCTAssertEqual(heldDrawn.ground.x, unheldDeparture.parked.x, accuracy: 1e-3)
        XCTAssertEqual(heldDrawn.ground.z, unheldDeparture.parked.z, accuracy: 1e-3)
        XCTAssertEqual(heldDrawn.phase, .parked)
        XCTAssertEqual(heldDrawn.stand, unheldDeparture.stand)

        // After the priority arrival clears the apron node, pushback starts and take-off stays on time.
        let pushing = try XCTUnwrap(laid.aircraft(of: departureID, second: hold.interval.upperBound + 5, traffic: traffic))
        XCTAssertEqual(pushing.phase, .pushBack)
        XCTAssertGreaterThan(pushing.ground.z, unheldDeparture.parked.z + 5, "pushing south toward taxiway node")

        let rolling = try XCTUnwrap(laid.aircraft(of: departureID, second: 32_700 + 2, traffic: traffic))
        let baselineRoll = try XCTUnwrap(Map3DAircraft.Laid.pose(unheldDeparture, second: 32_700 + 2))
        XCTAssertEqual(rolling.phase, .takeOffRoll)
        XCTAssertEqual(rolling.ground, baselineRoll.ground)
    }

    // MARK: - Head-on shared segment & insufficientSlack fallback

    func testHeadOnSharedSegmentHoldsBeforeEntryAndInsufficientSlackFallsBack() throws {
        // 60 m shared segment: required delay (~20.6 s) fits within the 25 s take-off slack.
        let arrivalRoute = makeRoute(id: 1, departureMinute: 370)
        let departureRoute = makeRoute(id: 2, departureMinute: 534)
        let traffic = makeTraffic(routes: [arrivalRoute, departureRoute])
        let departureID = Map3DAircraft.FlightID(leg: .init(route: departureRoute.id, departure: 534, outbound: true, airport: 0), landing: false)

        let shortField = headOnField(sharedSpan: 60)
        let shortLaid = Map3DAircraft.Laid(fields: [shortField])
        let shortTaxi = shortLaid.taxiSchedule(of: 0, centerHours: 9, traffic: traffic)
        XCTAssertTrue(shortTaxi.schedule.diagnostics.isEmpty)
        XCTAssertTrue(shortTaxi.schedule.conflicts.contains { $0.kind == .headOn && $0.yielding == departureID })
        let hold = try XCTUnwrap(shortTaxi.holds[departureID]?.holds.first)
        let clearance = Map3DAircraftStudies.dimensions(.narrowJet).length / 2 + 1.3
        XCTAssertGreaterThanOrEqual(hold.point.x, 1_860 + clearance)
        let midHold = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        let held = try XCTUnwrap(shortLaid.aircraft(second: midHold, traffic: traffic).first { $0.flight == departureID })
        XCTAssertEqual(held.ground.x, hold.point.x, accuracy: 1e-3)
        XCTAssertGreaterThanOrEqual(held.ground.x, 1_860 + clearance)

        // 100 m shared segment: required delay (~29.5 s) exceeds 25 s slack -> rollback to original pose.
        let longField = headOnField(sharedSpan: 100)
        let longLaid = Map3DAircraft.Laid(fields: [longField])
        let longTaxi = longLaid.taxiSchedule(of: 0, centerHours: 9, traffic: traffic)
        let diagnostic = try XCTUnwrap(longTaxi.schedule.diagnostics.first { $0.flight == departureID })
        XCTAssertEqual(diagnostic.reason, .insufficientSlack)
        XCTAssertNil(longTaxi.holds[departureID], "fallback rolls back all holds for the flight")

        let unheld = try unheldPlan(for: departureID, on: longField, day: 0, hour: 9, traffic: traffic)
        for second in stride(from: 32_430.0, through: 32_660.0, by: 5.0) {
            let actual = try XCTUnwrap(longLaid.aircraft(of: departureID, second: second, traffic: traffic))
            let baseline = try XCTUnwrap(Map3DAircraft.Laid.pose(unheld, second: second))
            XCTAssertEqual(actual.ground, baseline.ground)
            XCTAssertEqual(actual.phase, baseline.phase)
        }
    }

    // MARK: - Zero regression for single or non-conflicting flights

    func testSingleAndNonConflictingFlightsMatchOriginalPositionsExactly() throws {
        let field = crossingField()
        let arrivalRoute = makeRoute(id: 1, departureMinute: 370)
        // Separated by 10 minutes: no ground encounter.
        let laterDepartureRoute = makeRoute(id: 2, departureMinute: 544)

        let singleTraffic = makeTraffic(routes: [arrivalRoute])
        let singleLaid = Map3DAircraft.Laid(fields: [field])
        let arrivalID = Map3DAircraft.FlightID(leg: .init(route: arrivalRoute.id, departure: 370, outbound: false, airport: 0), landing: true)
        let unheldArrival = try unheldPlan(for: arrivalID, on: field, day: 0, hour: 9, traffic: singleTraffic)
        XCTAssertTrue(singleLaid.taxiSchedule(of: 0, centerHours: 9, traffic: singleTraffic).holds.isEmpty)
        for second in stride(from: 32_350.0, through: 32_560.0, by: 5.0) {
            let actual = try XCTUnwrap(singleLaid.aircraft(of: arrivalID, second: second, traffic: singleTraffic))
            let baseline = try XCTUnwrap(Map3DAircraft.Laid.pose(unheldArrival, second: second))
            XCTAssertEqual(actual.ground, baseline.ground)
            XCTAssertEqual(actual.height, baseline.height)
            XCTAssertEqual(actual.forward, baseline.forward)
            XCTAssertEqual(actual.pitch, baseline.pitch)
            XCTAssertEqual(actual.phase, baseline.phase)
        }

        let clearTraffic = makeTraffic(routes: [arrivalRoute, laterDepartureRoute])
        let clearLaid = Map3DAircraft.Laid(fields: [field])
        let departureID = Map3DAircraft.FlightID(leg: .init(route: laterDepartureRoute.id, departure: 544, outbound: true, airport: 0), landing: false)
        let unheldDeparture = try unheldPlan(for: departureID, on: field, day: 0, hour: 9, traffic: clearTraffic)
        let clearTaxi = clearLaid.taxiSchedule(of: 0, centerHours: 9, traffic: clearTraffic)
        XCTAssertTrue(clearTaxi.schedule.conflicts.isEmpty)
        XCTAssertTrue(clearTaxi.holds.isEmpty)
        for second in stride(from: 32_950.0, through: 33_260.0, by: 5.0) {
            let actual = try XCTUnwrap(clearLaid.aircraft(of: departureID, second: second, traffic: clearTraffic))
            let baseline = try XCTUnwrap(Map3DAircraft.Laid.pose(unheldDeparture, second: second))
            XCTAssertEqual(actual.ground, baseline.ground)
            XCTAssertEqual(actual.height, baseline.height)
            XCTAssertEqual(actual.forward, baseline.forward)
            XCTAssertEqual(actual.pitch, baseline.pitch)
            XCTAssertEqual(actual.phase, baseline.phase)
        }
    }

    // MARK: - FollowAircraft synchronization, caching & jump/rewind determinism

    func testFollowAircraftAndSceneRenderMatchExactlyWithCachedResolution() throws {
        let field = crossingField()
        let laid = Map3DAircraft.Laid(fields: [field])
        let arrivalRoute = makeRoute(id: 1, departureMinute: 370)
        let departureRoute = makeRoute(id: 2, departureMinute: 534)
        let traffic = makeTraffic(routes: [arrivalRoute, departureRoute])
        let departureID = Map3DAircraft.FlightID(leg: .init(route: departureRoute.id, departure: 534, outbound: true, airport: 0), landing: false)

        let hold = try XCTUnwrap(laid.taxiSchedule(of: 0, centerHours: 9, traffic: traffic).holds[departureID]?.holds.first)
        XCTAssertEqual(laid.resolvedTaxiBatches, 1)

        // Step forward, rewind, and jump across 40 frames within the same hour:
        // cache hits prevent per-frame O(N²) recomputation, and FollowAircraft
        // stays bit-for-bit aligned with the 3D scene's sampled aircraft.
        let samples = (0..<30).map { hold.interval.lowerBound - 5 + Double($0) * 1.0 }
            + [hold.interval.upperBound - 0.25, hold.interval.lowerBound + 0.25, hold.interval.lowerBound + 2.0,
               hold.interval.upperBound + 8.0, hold.interval.lowerBound + 2.0]
        for second in samples {
            let sceneDrawn = try XCTUnwrap(laid.aircraft(second: second, traffic: traffic).first { $0.flight == departureID })
            let followed = try XCTUnwrap(laid.followed(departureID, second: second, traffic: traffic))
            XCTAssertEqual(followed.drawn.ground, sceneDrawn.ground, "at \(second)")
            XCTAssertEqual(followed.drawn.forward, sceneDrawn.forward, "at \(second)")
            XCTAssertEqual(followed.drawn.height, sceneDrawn.height, "at \(second)")
            XCTAssertEqual(followed.drawn.phase, sceneDrawn.phase, "at \(second)")
            XCTAssertEqual(Map3DAircraft.pose(of: followed.drawn).rail, Map3DAircraft.pose(of: sceneDrawn).rail, "at \(second)")
        }
        XCTAssertEqual(laid.resolvedTaxiBatches, 1, "resolved once for the hour, never per frame")

        // Jumping directly to a hold second on a fresh Laid gives the exact same pose,
        // and the 3D frame instance transform matches the followed aircraft's ground point.
        let midHold = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        let fresh = Map3DAircraft.Laid(fields: [field])
        let jumped = try XCTUnwrap(fresh.followed(departureID, second: midHold, traffic: traffic))
        let streamed = try XCTUnwrap(laid.followed(departureID, second: midHold, traffic: traffic))
        XCTAssertEqual(jumped.drawn.ground, streamed.drawn.ground)
        XCTAssertEqual(jumped.drawn.forward, streamed.drawn.forward)

        let pack = Map3DModelPack(models: Map3DAircraft.drawn)
        let nearNarrow = try XCTUnwrap(pack.index(of: Map3DAircraft.name(.narrowJet)))
        var frame = Map3DTrains.Frame()
        laid.add(to: &frame, pack: pack, second: midHold, traffic: traffic, eye: hold.point + Map3DPoint(0, 60, 120), following: departureID)
        XCTAssertTrue(frame.instances.contains {
            $0.model == nearNarrow
                && abs($0.transform[12] - streamed.drawn.ground.x) < 1e-3
                && abs($0.transform[14] - streamed.drawn.ground.z) < 1e-3
        }, "3D frame instance matches FollowAircraft position while holding")

        // Changing company routes changes routesKey and triggers a fresh cached resolution.
        let updatedTraffic = makeTraffic(routes: [arrivalRoute, makeRoute(id: 2, departureMinute: 544)])
        _ = laid.aircraft(second: midHold, traffic: updatedTraffic)
        XCTAssertEqual(laid.resolvedTaxiBatches, 2)
    }

    // MARK: - Cross-midnight boundary

    func testCrossMidnightConflictResolvesAcrossHourBoundary() throws {
        let field = crossingField()
        let laid = Map3DAircraft.Laid(fields: [field])
        // Landing A touches down at 23:59:00 on day 0 (86,340 s, hour 23);
        // take-off B rolls at 00:03:00 on day 1 (86,580 s, hour 24).
        let arrivalRoute = makeRoute(id: 1, departureMinute: 1_269)
        let departureRoute = makeRoute(id: 2, departureMinute: 1_433)
        let traffic = makeTraffic(day: 0, routes: [arrivalRoute, departureRoute])

        let departureID = Map3DAircraft.FlightID(leg: .init(route: departureRoute.id, departure: 1_433, outbound: true, airport: 0), landing: false)
        let taxi = laid.taxiSchedule(of: 0, centerHours: 24, traffic: traffic)
        XCTAssertTrue(taxi.schedule.diagnostics.isEmpty)
        let hold = try XCTUnwrap(taxi.holds[departureID]?.holds.first)

        let clearance = Map3DAircraftStudies.dimensions(.narrowJet).length / 2 + 1.3
        let midHold = (hold.interval.lowerBound + hold.interval.upperBound) / 2
        let sceneDrawn = try XCTUnwrap(laid.aircraft(second: midHold, traffic: traffic).first { $0.flight == departureID })
        let followed = try XCTUnwrap(laid.followed(departureID, second: midHold, traffic: traffic))
        XCTAssertGreaterThanOrEqual(sceneDrawn.ground.x, 1_800 + clearance)
        XCTAssertEqual(followed.drawn.ground, sceneDrawn.ground)
        XCTAssertEqual(followed.drawn.phase, .taxiOut)

        // Take-off roll still begins at 00:03:00 (86,580 s) on day 1.
        let rolling = try XCTUnwrap(laid.aircraft(of: departureID, second: 86_580 + 2, traffic: traffic))
        XCTAssertEqual(rolling.phase, .takeOffRoll)
    }
}
