import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1635. Use real track, platform and closure commands. The expected
/// seconds and train pairs below are independent of the production calculator.
@MainActor
final class DegradedSignalSingleTrackAdvisorTests: XCTestCase {
    private typealias Advisor = DegradedSignalSingleTrackAdvisor

    private func railway() throws -> GameWorld {
        var world = try makeWorld(width: 400_000, height: 80_000, balance: 5_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 40_000))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 355_600, y: 40_000))
        try world.buildTrackEdge(from: a, to: b) // 5,400 m
        return world
    }

    private func read(_ world: GameWorld, _ target: Advisor.Target = .edge(.edge(1)),
                      in language: DisplayLanguage = .english) throws -> Advisor {
        try XCTUnwrap(Advisor.make(.init(world: world), target: target, language: language))
    }

    func testEmptyWorldUnrelatedToolsAndMissingTrackHideTheCard() throws {
        let empty = try makeWorld()
        XCTAssertNil(try Advisor.make(.init(world: empty), target: .network, language: .english))
        let session = GameSession(world: try railway(), language: .english)
        XCTAssertNil(Advisor.request(for: session))
        XCTAssertNil(try Advisor.make(.init(world: session.world), target: .edge(.edge(999)), language: .english))
        session.tapMap(at: PlanPoint(x: 60_000, y: 40_000), reach: 256)
        XCTAssertEqual(Advisor.request(for: session)?.target, .edge(.edge(1)))
        session.selectTool(.bus)
        XCTAssertNil(Advisor.request(for: session))
        session.selectTool(.network)
        session.setNetworkMode(.cableway)
        XCTAssertNil(Advisor.request(for: session))
    }

    func testMapControlsSightRunningAndFirstBus() throws {
        // 5,400 m at 25 km/h takes 777.6 s. Round up before adding 60 s.
        // Three trains each way at 180 s spacing with two 240 s handovers
        // take 2,876 s per cycle, so 10,800 / 2,876 gives 3 pairs per hour.
        let cases: [(Int64, Int64, Int, Int, Int, Int)] = [
            (250_478_000, 1_215_170_000, 25, 838, 3, 60), // Taiwan
            (222_819_000, 1_141_582_000, 22, 944, 3, 30), // Hong Kong
            (346_930_000, 1_355_020_000, 25, 838, 3, 45), // Japan
            (665_039_000, 257_294_000, 35, 616, 4, 60),   // Finland
        ]
        var world = try railway()
        for (latitude, longitude, cap, seconds, pairs, delay) in cases {
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude)))
            let advice = try read(world)
            XCTAssertEqual(advice.current.mode, .normal)
            XCTAssertEqual(advice.sightKmh, cap)
            XCTAssertEqual(advice.activationMin, delay)
            XCTAssertEqual(advice.comparisons.map(\.mode), [.restrictiveSight, .substituteBlock, .fullClosureBusBridge])
            let sight = try XCTUnwrap(advice.comparisons.first)
            XCTAssertEqual(sight.speedKmh, cap)
            XCTAssertEqual(sight.traverseSec, seconds)
            XCTAssertEqual(sight.pairsPerHour, pairs)
            XCTAssertTrue(advice.bus.contains("\(delay) min"))
            XCTAssertTrue(advice.bus.contains("70%"))
        }
    }

    func testConfirmationRequiredAndClosureOverridesAnyFault() throws {
        let section = Advisor.Section(region: .japan, lineClass: .shinkansen, lengthM: 3_200,
                                      lineSpeedKmh: 285, usableTracks: 1)
        let sight = try section.estimate(failed: 3, in: .english)
        XCTAssertEqual(sight.mode, .restrictiveSight)
        XCTAssertEqual(sight.speedKmh, 30)
        XCTAssertEqual(try section.estimate(failed: 2, confirmed: true, in: .english).mode, .restrictiveSight)
        let token = try section.estimate(failed: 3, confirmed: true, in: .english)
        XCTAssertEqual(token.mode, .substituteBlock)
        XCTAssertEqual(token.speedKmh, 45)
        XCTAssertEqual(token.traverseSec, 376)
        XCTAssertEqual(token.pairsPerHour, 5) // Decision 1559, C03
        let closed = try section.estimate(failed: 3, confirmed: true, closed: true, in: .english)
        XCTAssertEqual(closed.mode, .fullClosureBusBridge)
        XCTAssertEqual(closed.speedKmh, 0)
        XCTAssertNil(closed.traverseSec)
        XCTAssertEqual(closed.pairsPerHour, 0)
    }

    func testStationAndSignalUseTheirOwnPlatformAndNetworkUsesTheClosedTrack() throws {
        var world = try railway()
        let station = try world.buildStation(named: "A", at: PlanPoint(x: 30_000, y: 40_512)).id
        XCTAssertNil(try Advisor.make(.init(world: world), target: .station(station), language: .english))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 50_000))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 74_000, y: 50_000))
        let local = try world.buildTrackEdge(from: a, to: b)
        try world.addTrackPlatform(station, on: local, from: 18_000, to: 22_000)
        XCTAssertEqual(try read(world, .station(station)).edge, local)
        try world.setStationSignal(station, to: true)
        let session = GameSession(world: world, language: .english)
        session.selectStation(station)
        XCTAssertEqual(Advisor.request(for: session)?.target, .station(station))
        XCTAssertEqual(try read(world, .station(station)).current.traverseSec, 33)
        try world.closeTrack(local)
        XCTAssertEqual(try read(world, .station(station)).current.mode, .fullClosureBusBridge)
        XCTAssertEqual(try read(world, .network).edge, local)
        XCTAssertEqual(try read(world).current.mode, .normal)
        session.selectTool(.network)
        session.setNetworkMode(.remove)
        XCTAssertEqual(Advisor.request(for: session)?.target, .network)
        session.tapNetwork(at: PlanPoint(x: 40_000, y: 50_000), reach: 256)
        XCTAssertEqual(Advisor.request(for: session)?.target, .edge(local))
    }

    func testOneOfTwoTracksClosedStillHasCapacity() throws {
        var world = try railway()
        let y = 40_000 + DoubleTrack.spacing
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 355_600, y: y))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: y))
        let other = try world.buildTrackEdge(from: a, to: b)
        try world.closeTrack(.edge(1))
        let single = try read(world)
        XCTAssertEqual(single.edge, other)
        XCTAssertEqual(single.current.pairsPerHour, 6)
        XCTAssertEqual(single.current.mode, .normal)
        try world.closeTrack(other)
        let closed = try read(world)
        XCTAssertEqual(closed.current.mode, .fullClosureBusBridge)
        XCTAssertNil(closed.current.traverseSec)
        XCTAssertEqual(closed.current.pairsPerHour, 0)
        XCTAssertTrue(closed.comparisons.isEmpty)
    }

    func testOccupiedSignalIsNotAFaultAndPendingClosureStopsNewEntries() throws {
        var world = try railway()
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 50_000))
        XCTAssertEqual(try read(world).current.mode, .normal)
        try world.closeTrack(.edge(1))
        XCTAssertTrue(world.isTrackClosing(.edge(1)))
        let advice = try read(world)
        XCTAssertTrue(advice.section.contains("Closing"))
        XCTAssertEqual(advice.current.pairsPerHour, 0)
    }

    func testLowerLineSpeedAndCancelledRequest() async throws {
        let slow = Advisor.Section(region: .finland, lineClass: .conventional, lengthM: 101,
                                   lineSpeedKmh: 15, usableTracks: 1)
        let estimate = try slow.estimate(failed: 1, in: .english)
        XCTAssertEqual(estimate.speedKmh, 15)
        XCTAssertEqual(estimate.traverseSec, 85)

        let session = GameSession(world: try railway(), language: .english)
        session.tapMap(at: PlanPoint(x: 90_000, y: 40_000), reach: 256)
        let request = try XCTUnwrap(Advisor.request(for: session))
        let snapshot = Advisor.Snapshot(world: session.world)
        let task = Task { @MainActor in
            await Advisor.advisory(snapshot, request: request)
        }
        task.cancel()
        let cancelled = await task.value
        XCTAssertNil(cancelled)
    }

    func testAllLanguagesAndBackgroundReadLeaveTheWorldUntouched() async throws {
        let world = try railway()
        var titles = Set<String>()
        for language in DisplayLanguage.allCases {
            let session = GameSession(world: world, language: language)
            session.tapMap(at: PlanPoint(x: 90_000, y: 40_000), reach: 256)
            let before = session.world
            let request = try XCTUnwrap(Advisor.request(for: session))
            let result = await Advisor.advisory(.init(world: session.world), request: request)
            let advice = try XCTUnwrap(result)
            let labels = [advice.title, advice.section, advice.comparisonTitle, advice.token, advice.bus]
                + ([advice.current] + advice.comparisons).flatMap { [$0.title, $0.metrics] }
            XCTAssertTrue(labels.allSatisfy { !$0.isEmpty && !$0.contains("{0}") })
            if language == .japanese {
                XCTAssertTrue(advice.token.contains("通票"))
                XCTAssertTrue(advice.bus.contains("バス"))
            }
            titles.insert(advice.title)
            XCTAssertEqual(session.world, before)
            XCTAssertEqual(advice, try read(before, in: language))
        }
        XCTAssertEqual(titles.count, 3)
    }
}
