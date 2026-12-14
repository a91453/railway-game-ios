import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class QuadRunPlanTests: XCTestCase {
    private typealias Resolver = QuadRoutePlanResolver
    private typealias Passenger = QuadPassengerFaceResolver

    private struct Fixture {
        let world: GameWorld
        let line: LineID
        let start, main, other, end: QuadRunFace
        let incoming, diverging, outgoing, returning: LineRoutePreference
        let formation = QuadRunFormation(cars: 8, length: 10_240)
        let run = LineRun(from: 2, to: 0, times: [
            .init(arrival: 86_280, departure: 86_280),
            .init(arrival: 86_390, departure: 86_460),
            .init(arrival: 86_620, departure: 86_620)
        ], lane: .local)

        func plan(
            _ key: String = "P", primary: QuadRunFace? = nil, alternate: QuadRunFace? = nil,
            inbound: [LineRoutePreference]? = nil, outbound: [LineRoutePreference]? = nil,
            cars: Int = 8
        ) -> QuadRunPlan {
            let first = primary ?? main
            let viaOther = first.platform == other.platform
            return QuadRunPlan(
                id: .init(rawValue: key), calls: [2, 1, 0], lane: .local,
                formation: .init(cars: cars, length: formation.length), origin: start,
                legs: [
                    .init(primary: first, alternates: alternate.map { [$0] } ?? [],
                          paths: inbound ?? (alternate == nil ? [viaOther ? diverging : incoming] : [incoming, diverging])),
                    .init(primary: end, alternates: [],
                          paths: outbound ?? (alternate == nil ? [viaOther ? returning : outgoing] : [outgoing, returning]))
                ]
            )
        }

        func dispatch(
            _ catalog: inout QuadRunPlanCatalog, _ id: QuadRunPlanID?, train: Int = 1,
            at startTrack: TrackTraversal? = nil, day: Int64 = 7, consist: QuadRunFormation? = nil,
            conditions: QuadRunConditions = .init()
        ) -> Resolver.Decision {
            catalog.dispatch(
                train: .init(rawValue: train), runID: "run-\(train)", serviceDay: day, planID: id, run: run,
                formation: consist ?? formation, at: startTrack ?? start.traversal, in: world, conditions: conditions
            )
        }
    }

    /// A flat, synthetic split and rejoin. The line lists the three
    /// stations in reverse. The loop platform edge itself is laid westward.
    private func fixture() throws -> Fixture {
        var world = try GameWorld(
            bounds: WorldBounds(width: 131_072, height: 65_536),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .normal)
        )
        let stations = try ["Shin-Osaka", "Osaka", "Tsukamoto"].enumerated().map { i, name in
            try world.buildStation(named: name, at: PlanPoint(x: 9_216 + Int64(i) * 20_480, y: 9_216)).id
        }
        func berth(_ index: Int, loop: Bool = false) throws -> (QuadRunFace, TrackNodeID, TrackNodeID) {
            let x = 1_024 + Int64(index) * 20_480
            let y: Int64 = loop ? 4_352 : 4_096
            let west = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
            let east = try world.buildTrackNode(at: WorldCoordinate(x: x + 16_384, y: y))
            let edge = try world.buildTrackEdge(from: loop ? east : west, to: loop ? west : east)
            let p = TrackPlatform(station: stations[index], edge: edge, start: 512, end: loop ? 14_848 : 15_872)
            try world.addTrackPlatform(p.station, on: edge, from: p.start, to: p.end)
            let face = QuadRunFace(platform: p, direction: loop ? .backward : .forward, up: true,
                                   side: "D", maxCars: 8, access: .open)
            return (face, west, east)
        }
        let (start, _, a) = try berth(0)
        let (main, b, c) = try berth(1)
        let (other, d, e) = try berth(1, loop: true)
        let (end, f, _) = try berth(2)
        let straightIn = try world.buildTrackEdge(from: a, to: b)
        let branchIn = try world.buildTrackEdge(from: a, to: d, curve: .cubic(
            PlanPoint(x: 19_456, y: 4_096), PlanPoint(x: 19_456, y: 4_352)))
        let straightOut = try world.buildTrackEdge(from: c, to: f)
        let branchOut = try world.buildTrackEdge(from: e, to: f, curve: .cubic(
            PlanPoint(x: 39_936, y: 4_352), PlanPoint(x: 39_936, y: 4_096)))
        let line = try world.createLine(named: "Test", stops: Array(stations.reversed()))
        func route(_ from: Int, _ origin: QuadRunFace, _ link: TrackEdgeID, _ destination: QuadRunFace) -> LineRoutePreference {
            .init(from: from, to: from - 1, tracks: [origin.traversal, .init(edge: link, direction: .forward), destination.traversal],
                  platform: destination.platform, lane: .local)
        }
        let incoming = route(2, start, straightIn, main)
        try world.setLineRoutePreferences(line.id, to: [
            .init(from: 2, to: 1, platform: other.platform), incoming
        ])
        return Fixture(world: world, line: line.id, start: start, main: main, other: other, end: end,
                       incoming: incoming, diverging: route(2, start, branchIn, other),
                       outgoing: route(1, main, straightOut, end), returning: route(1, other, branchOut, end))
    }

    private func changed(
        _ face: QuadRunFace, up: Bool = true, side: String = "D", cars: Int = 8, access: QuadRunFace.Access = .open
    ) -> QuadRunFace {
        .init(platform: face.platform, direction: face.direction, up: up, side: side, maxCars: cars, access: access)
    }

    private func selected(_ result: Resolver.Decision) throws -> QuadResolvedLeg {
        guard case .selected(let leg) = result else {
            XCTFail("Expected an exact walk, got \(result)")
            throw QuadRunPlanError.invalidPlan(.init(rawValue: "test"))
        }
        return leg
    }

    func testShinOsakaToOsakaSameLocalCallsDifferentPlans() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan(), r = f.plan("R", primary: f.other)
        try catalog.register(p, for: "P1", in: f.world)
        try catalog.register(r, for: "R1", in: f.world)
        XCTAssertEqual(catalog.count, 2)
        XCTAssertEqual(try selected(f.dispatch(&catalog, p.id)).route, f.incoming)
        XCTAssertEqual(try selected(f.dispatch(&catalog, r.id, train: 2)).route, f.diverging)
        XCTAssertEqual(catalog.active.map(\.planID), [p.id, r.id])
    }

    func testMergeOnlyWhenAllPlanFieldsMatchAndReportBothRuns() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan()
        try catalog.register(p, for: "first", in: f.world)
        try catalog.register(p, for: "same", in: f.world)
        XCTAssertEqual(catalog.count, 1)
        for candidate in [f.plan(primary: f.other), f.plan(alternate: f.other), f.plan(cars: 7)] {
            XCTAssertThrowsError(try catalog.register(candidate, for: "second", in: f.world)) {
                XCTAssertEqual($0 as? QuadRunPlanError, .conflict(existingRun: "first", proposedRun: "second",
                                                                 existing: p, proposed: candidate))
            }
            XCTAssertEqual(catalog.plan(p.id), p)
        }
    }

    func testRejectIllegalWalkAndUnusableOrUnconnectedAlternates() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        XCTAssertEqual(QuadRunPlan.maximumAlternates, 3)
        for face in [changed(f.other, up: false), changed(f.other, side: "U"), changed(f.other, cars: 7),
                     changed(f.other, access: .closed), f.main] {
            XCTAssertThrowsError(try catalog.register(f.plan(alternate: face), for: "bad", in: f.world))
        }
        let disconnected = LineRoutePreference(from: 2, to: 1, tracks: [f.start.traversal, f.main.traversal],
                                                platform: f.main.platform, lane: .local)
        let empty = LineRoutePreference(from: 2, to: 1, platform: f.main.platform, lane: .local)
        for candidate in [f.plan(inbound: [empty]), f.plan(inbound: [disconnected]),
                          f.plan(alternate: f.other, inbound: [f.incoming]),
                          f.plan(alternate: f.other, outbound: [f.outgoing])] {
            XCTAssertThrowsError(try catalog.register(candidate, for: "bad", in: f.world))
        }
        XCTAssertEqual(catalog.count, 0)
    }

    func testAssignedPlanNeverFallsThroughToAvailableLegacyRoute() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan(primary: f.other)
        XCTAssertEqual(f.dispatch(&catalog, p.id), .refused(.missingPlan(p.id)))
        try catalog.register(p, for: "R", in: f.world)
        XCTAssertEqual(f.dispatch(&catalog, p.id, at: f.start.traversal.reversed), .refused(.wrongDeparture))
        XCTAssertEqual(f.dispatch(&catalog, p.id, consist: .init(cars: 7, length: 9_000)), .refused(.wrongFormation))
        XCTAssertEqual(f.dispatch(&catalog, p.id, consist: .init(cars: 8, length: 16_000)), .refused(.wrongFormation))
        XCTAssertEqual(f.dispatch(&catalog, p.id, conditions: .init(closed: [f.other.platform])), .refused(.closed(f.other.platform)))
        XCTAssertEqual(f.dispatch(&catalog, p.id, conditions: .init(occupied: [f.other.platform])), .wait(.occupied(f.other.platform)))
        guard case .edge(let number) = f.diverging.tracks[1].edge else { return XCTFail("No link") }
        XCTAssertEqual(f.dispatch(&catalog, p.id, conditions: .init(blockedEdges: [number])), .wait(.blocked(number)))
        XCTAssertTrue(catalog.active.isEmpty)
        XCTAssertEqual(f.dispatch(&catalog, nil), .legacy(f.incoming))
    }

    func testUnassignedOnlyMatchesSameLaneOrSharedOnThisDirectedLeg() throws {
        let f = try fixture()
        let shared = LineRoutePreference(from: 2, to: 1, platform: f.other.platform)
        for lane in [RunLane.local, .express, nil] {
            let expected = lane == .local ? f.incoming : shared
            XCTAssertEqual(Resolver.legacy(from: 2, to: 1, lane: lane, preferences: [shared, f.incoming]), .legacy(expected))
            XCTAssertEqual(Resolver.legacy(from: 2, to: 1, lane: lane, preferences: [f.incoming]),
                           .legacy(lane == .local ? f.incoming : nil))
            XCTAssertEqual(Resolver.legacy(from: 1, to: 2, lane: lane, preferences: [shared, f.incoming]), .legacy(nil))
        }
    }

    func testBothWalksBlockedAndLongConsistCannotUseShortAlternate() throws {
        let f = try fixture()
        let p = f.plan(alternate: f.other)
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        try catalog.register(p, for: "P", in: f.world)
        guard case .edge(let a) = f.incoming.tracks[1].edge,
              case .edge(let b) = f.diverging.tracks[1].edge else { return XCTFail("Missing links") }
        XCTAssertEqual(f.dispatch(&catalog, p.id, conditions: .init(blockedEdges: [a, b])), .wait(.blocked(a)))
        let long = QuadRunFormation(cars: 8, length: 15_000)
        XCTAssertEqual(f.dispatch(&catalog, p.id, consist: long, conditions: .init(occupied: [f.main.platform])),
                       .wait(.occupied(f.main.platform)))
        XCTAssertTrue(catalog.active.isEmpty)
        let chosen = try selected(f.dispatch(&catalog, p.id, conditions: .init(blockedEdges: [a])))
        XCTAssertEqual(chosen.route, f.diverging)
        XCTAssertEqual(catalog.depart(train: .init(rawValue: 1), at: f.start.traversal, in: f.world,
                                      conditions: .init(blockedEdges: [b])), .wait(.blocked(b)))
        XCTAssertEqual(catalog.active.first?.route, f.diverging)
    }

    func testAlternateLockedAcrossMidnightAndNextWalkStartsOnActualFace() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan(alternate: f.other)
        try catalog.register(p, for: "P", in: f.world)
        let train = TrainID(rawValue: 1)
        let leg = try selected(f.dispatch(&catalog, p.id, conditions: .init(occupied: [f.main.platform])))
        XCTAssertEqual(leg.route, f.diverging)
        XCTAssertEqual(try Passenger.resolve(.alighting, on: leg, actual: f.other.platform, conditions: .init()), f.other)
        XCTAssertThrowsError(try Passenger.resolve(.alighting, on: leg, actual: f.main.platform, conditions: .init()))
        var restored = try JSONDecoder().decode(QuadRunPlanCatalog.self, from: JSONEncoder().encode(catalog))
        XCTAssertEqual(restored, catalog)
        XCTAssertEqual(restored.depart(train: train, at: f.start.traversal, in: f.world, conditions: .init()), .selected(leg))
        XCTAssertThrowsError(try restored.arrive(train: train, at: f.main.platform))
        try restored.arrive(train: train, at: f.other.platform)
        XCTAssertEqual(restored.depart(train: train, at: f.main.traversal, in: f.world, conditions: .init()), .refused(.wrongDeparture))
        let onward = try selected(restored.depart(train: train, at: f.other.traversal, in: f.world, conditions: .init()))
        XCTAssertEqual(onward.route, f.returning)
        XCTAssertEqual(try Passenger.resolve(.boarding, on: onward, actual: f.other.platform, conditions: .init()), f.other)
        let saved = try JSONEncoder().encode(restored)
        let decoded = try JSONDecoder().decode(QuadRunPlanCatalog.self, from: saved)
        let active = try XCTUnwrap(decoded.active.first)
        XCTAssertEqual(active.serviceDay, 7)
        XCTAssertEqual(active.planID, p.id)
        XCTAssertEqual(active.currentLegIndex, 1)
        XCTAssertEqual(active.route, f.returning)
        XCTAssertEqual(decoded, restored)
        let corrupt = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: "\"currentLegIndex\":1", with: "\"currentLegIndex\":-1")
        XCTAssertThrowsError(try JSONDecoder().decode(QuadRunPlanCatalog.self, from: Data(corrupt.utf8)))
    }

    func testCannotReplaceUntilLastExecutionFinishesOrCancels() throws {
        let f = try fixture()
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan(), revision = f.plan(primary: f.other)
        try catalog.register(p, for: "P", in: f.world)
        _ = try selected(f.dispatch(&catalog, p.id))
        _ = try selected(f.dispatch(&catalog, p.id, train: 2, day: 8))
        XCTAssertEqual(f.dispatch(&catalog, nil, day: 8), .refused(.alreadyDispatched))
        catalog.cancel(train: .init(rawValue: 2))
        let train = TrainID(rawValue: 1)
        try catalog.arrive(train: train, at: f.main.platform)
        XCTAssertThrowsError(try catalog.register(revision, for: "new", in: f.world, replacing: true)) {
            XCTAssertEqual($0 as? QuadRunPlanError, .inUse(p.id))
        }
        XCTAssertEqual(catalog.plan(p.id), p)
        _ = try selected(catalog.depart(train: train, at: f.main.traversal, in: f.world, conditions: .init()))
        try catalog.arrive(train: train, at: f.end.platform)
        XCTAssertTrue(catalog.active.isEmpty)
        try catalog.register(revision, for: "new", in: f.world, replacing: true)
        XCTAssertEqual(catalog.plan(p.id), revision)
    }

    func testPassengerClosedAndMorningAuthorityAtTheActualCall() throws {
        let f = try fixture()
        let morning = changed(f.other, access: .morningOnly)
        var catalog = QuadRunPlanCatalog(lineID: f.line)
        let p = f.plan(alternate: morning)
        try catalog.register(p, for: "P", in: f.world)
        var conditions = QuadRunConditions(closed: [f.main.platform])
        XCTAssertEqual(f.dispatch(&catalog, p.id, conditions: conditions), .refused(.closed(f.main.platform)))
        conditions.morningEnabled.insert(morning.platform)
        _ = try selected(f.dispatch(&catalog, p.id, conditions: conditions))
        let train = TrainID(rawValue: 1)
        try catalog.arrive(train: train, at: morning.platform)
        let leg = try selected(catalog.depart(train: train, at: morning.traversal, in: f.world, conditions: conditions))
        XCTAssertEqual(try Passenger.resolve(.boarding, on: leg, actual: morning.platform, conditions: conditions), morning)
        for denied in [QuadRunConditions(), QuadRunConditions(closed: [morning.platform], morningEnabled: [morning.platform])] {
            XCTAssertThrowsError(try Passenger.resolve(.boarding, on: leg, actual: morning.platform, conditions: denied)) {
                XCTAssertEqual($0 as? Passenger.Problem, .closed(morning.platform))
            }
        }
    }

    func testTransferEvidenceIsForThisPairOnly() throws {
        let f = try fixture()
        func seconds(_ kind: Passenger.Connection.Kind?, minimum: Int = 0) throws -> Int {
            let evidence = kind.map { Passenger.Connection(from: f.main.platform, to: f.other.platform, kind: $0) }
            return try Passenger.transferSeconds(from: f.main, to: f.other, evidence: evidence, conditions: .init(), minimum: minimum)
        }
        XCTAssertEqual(try seconds(.opposite), 60)
        XCTAssertEqual(try seconds(.crossIsland), 180)
        XCTAssertEqual(try seconds(.changeLevel), 240)
        XCTAssertEqual(try seconds(nil), 180)
        XCTAssertEqual(try seconds(.opposite, minimum: 90), 90)
        let reversed = Passenger.Connection(from: f.other.platform, to: f.main.platform, kind: .opposite)
        XCTAssertEqual(try Passenger.transferSeconds(from: f.main, to: f.other, evidence: reversed, conditions: .init()), 180)
        XCTAssertThrowsError(try Passenger.transferSeconds(from: f.start, to: f.other, evidence: nil, conditions: .init()))
        XCTAssertThrowsError(try Passenger.transferSeconds(from: f.main, to: f.other, evidence: nil, conditions: .init(closed: [f.other.platform])))
    }
}
