import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class OvertakeLoopPriorityAdvisorTests: XCTestCase {
    private typealias Advisor = OvertakeLoopPriorityAdvisor

    /// A and C have loops, B has only the two through tracks. The centres
    /// of the two through tracks are 5 m apart, with an 11 m island on
    /// either side. All three stations lie on the same physical edges.
    private func corridor(tracks: Int = 4, spacing: Int64 = 11, cars: Int = 4,
                          lead: Int64 = 60, freight: Bool = false) throws -> GameWorld {
        var world = try makeWorld(width: 131_072, height: 32_768, balance: 100_000_000)
        let unit = WorldCoordinate.unitsPerMetre
        let xs: [Int64] = [16_384, 49_152, 81_920]
        var stops: [StationID] = []
        for (name, x) in zip(["A", "B", "C"], xs) {
            stops.append(try world.buildStation(named: name, at: PlanPoint(x: x, y: 8_192)).id)
        }
        for (index, dy) in [0, 5, -spacing, 5 + spacing].prefix(tracks).enumerated() {
            let y = 8_192 + dy * unit
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: y))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 123_904, y: y))
            let edge = try world.buildTrackEdge(from: a, to: b)
            for i in stops.indices where index < 2 || i != 1 {
                let half = (i == 0 ? 32 : 80) * unit
                try world.addTrackPlatform(stops[i], on: edge, from: xs[i] - 1_024 - half, to: xs[i] - 1_024 + half)
            }
        }
        let line = try world.createLine(named: "Coast", stops: stops).id
        if freight {
            world.enableFreight()
            try world.setLineFreight(line, to: true)
        }
        let slow = try world.purchaseTrain(named: "L1").id
        try world.setTrainCars(slow, to: cars)
        try world.assignTrain(slow, to: line)
        let local = LineRun(from: 0, to: 2, times: [
            LineRunTime(arrival: 540, departure: 600),
            LineRunTime(arrival: 870, departure: 930),
            LineRunTime(arrival: 1_200, departure: 1_200),
        ])
        let rapid = LineRun(from: 0, to: 2, times: [
            LineRunTime(arrival: 600 + lead, departure: 620 + lead),
            LineRunTime(arrival: 1_020 + lead, departure: 1_020 + lead),
        ], passes: [1])
        if freight {
            let passenger = try world.createLine(named: "Rapid", stops: stops).id
            try world.setLineRuns(line, to: [local])
            try world.setLineRuns(passenger, to: [rapid])
        } else {
            try world.setLineRuns(line, to: [local, rapid])
        }
        return world
    }

    private func report(_ world: GameWorld, line: LineID = LineID(rawValue: 1),
                        language: DisplayLanguage = .english) async -> OvertakeLoopPriorityReport? {
        let sections = TrainDiagram.singleTrackSections(of: line, in: world)
        let diagram = TrainDiagram(world: world, line: line, singleTrack: sections)
        return await Advisor.report(for: diagram, in: world, language: language)
    }

    func testEmptyWorldAndSameClassAreHidden() async throws {
        let empty = await report(try makeWorld())
        XCTAssertNil(empty)
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        let local = try XCTUnwrap(line.runs.first)
        let second = LineRun(from: 0, to: 2, times: local.times.map {
            LineRunTime(arrival: $0.arrival + 120, departure: $0.departure + 120)
        })
        try world.setLineRuns(line.id, to: [local, second])
        let sameClass = await report(world)
        XCTAssertNil(sameClass)
    }

    func testOpposingTrainsAndOneSharedStationAreNotAPair() async throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        let local = try XCTUnwrap(line.runs.first)
        let rapid = try XCTUnwrap(line.runs.last)
        try world.setLineRuns(line.id, to: [local, LineRun(from: 2, to: 0, times: rapid.times, passes: [1])])
        let opposing = await report(world)
        XCTAssertNil(opposing)
        try world.setLineRuns(line.id, to: [local])
        let branch = try world.buildStation(named: "D", at: PlanPoint(x: 110_592, y: 8_192)).id
        let other = try world.createLine(named: "Branch", stops: [line.stops[0], branch]).id
        try world.setLinePerformance(other, to: .tiltingTaroko)
        try world.setLineRuns(other, to: [LineRun(from: 0, to: 1, times: rapid.times)])
        let crossing = await report(world)
        XCTAssertNil(crossing)
    }

    func testRunAheadMarginAndOptionalConnectionAreIndependent() async throws {
        let near = await report(try corridor())
        let pair = try XCTUnwrap(near)
        // 60 + 20 - (600 - 400) - 120 - 30. The 90 s connection
        // window requires ten seconds more than simply letting it pass.
        XCTAssertEqual(pair.decision.expressClearMarginSec, -270)
        XCTAssertEqual(pair.decision.selectedAction, .passThroughRefuge)
        XCTAssertEqual(pair.decision.slowExtraHoldSec, 140)
        XCTAssertEqual(pair.connection?.selectedAction, .timedTransferRefuge)
        XCTAssertEqual(pair.connection?.slowExtraHoldSec, 150)
        XCTAssertNil(pair.warning, "Four 16 m cars fit exactly")
        XCTAssertTrue(pair.corridor.contains("A → C"))
        let far = await report(try corridor(lead: 375))
        XCTAssertEqual(far?.decision.expressClearMarginSec, 45)
        XCTAssertEqual(far?.decision.selectedAction, .escapeToNextRefuge)
        XCTAssertEqual(far?.connection?.selectedAction, .timedTransferRefuge)
    }

    func testThreeTracksOrFourWithoutIslandsCannotOfferATimedTransfer() async throws {
        for world in [try corridor(tracks: 3), try corridor(spacing: 20)] {
            let advice = await report(world)
            XCTAssertEqual(advice?.connection?.statusCode, .degradedTransferBrokenToPassRefuge)
        }
    }

    func testSeparateDirectedTracksDoNotMakeAnOvertake() async throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        let b = world.trackPlatforms(of: line.stops[1])[0]
        let c = world.trackPlatforms(of: line.stops[2])
        func route(_ from: Int, _ to: Int, _ platform: TrackPlatform) -> LineRoutePreference {
            LineRoutePreference(from: from, to: to, tracks: [TrackTraversal(edge: platform.edge, direction: .forward)],
                                platform: platform)
        }
        try world.setLineRoutePreferences(line.id, to: [route(0, 1, b), route(1, 2, c[0]), route(0, 2, c[1])])
        let advice = await report(world)
        XCTAssertNil(advice)
    }

    func testAssignedLimitedExpressPassesWithoutOfferingAConnection() async throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first)
        try world.setLineRuns(line.id, to: [try XCTUnwrap(line.runs.first)])
        let origin = try world.buildStation(named: "Origin", at: PlanPoint(x: 8_192, y: 8_192)).id
        let other = try world.createLine(named: "Intercity", stops: [origin] + line.stops).id
        let fast = try world.purchaseTrain(named: "F7").id
        try world.setTrainType(fast, to: .emu3000)
        try world.setTrainTimetable(fast, to: [
            ScheduledStop(station: origin, arrival: GameTime(seconds: 600), departure: GameTime(seconds: 600)),
            ScheduledStop(station: line.stops[2], arrival: GameTime(seconds: 1_140), departure: GameTime(seconds: 1_140)),
        ])
        try world.assignTrain(fast, to: other)
        let advice = await report(world)
        let pair = try XCTUnwrap(advice)
        XCTAssertTrue(pair.trains.contains("F7 (Limited express)"))
        // A is 1/9 of the way along the fast leg. It passes at 660.
        XCTAssertEqual(pair.decision.slowExtraHoldSec, 120)
        XCTAssertEqual(pair.connection?.statusCode, .degradedTransferBrokenToPassRefuge)
    }

    func testShortSidingAndFreightAcrossLines() async throws {
        let world = try corridor(cars: 5, freight: true)
        for line in world.lines {
            let advice = await report(world, line: line.id)
            let pair = try XCTUnwrap(advice)
            XCTAssertEqual(pair.decision.selectedAction, .skipToNextLongSiding)
            XCTAssertTrue(pair.decision.flags.contains(.sidingLengthExceeded))
            XCTAssertTrue(pair.clearance.contains("80 m"))
            XCTAssertTrue(pair.clearance.contains("64 m"))
            XCTAssertNotNil(pair.warning)
            XCTAssertNil(pair.transfer)
        }
    }

    func testLiveOccupationProtectsTheMainAndBlocksAFullSiding() async throws {
        for mains in [true, false] {
            var world = try corridor()
            let station = try XCTUnwrap(world.stations.first)
            let tracks = world.trackPlatforms(of: station.id)
            for platform in mains ? tracks.prefix(2) : tracks.suffix(2) {
                let id = try world.purchaseTrain(named: "Standing").id
                let traversal = TrackTraversal(edge: platform.edge, direction: .forward)
                try world.placeTrain(id, at: .onEdge(traversal, offset: platform.start + 123))
            }
            let advice = await report(world)
            XCTAssertEqual(advice?.decision.selectedAction, .holdAtUpstreamStation)
            XCTAssertEqual(advice?.decision.statusCode, mains ? .rejectedNoEmergencyMainTrack : .okUpstreamHoldDeadlockGuard)
            XCTAssertNotNil(advice?.warning)
        }
    }

    func testAllLanguagesAndReadOnlyWorld() async throws {
        let world = try corridor(cars: 5)
        let before = world
        var titles = Set<String>()
        for language in DisplayLanguage.allCases {
            let advice = await report(world, language: language)
            let pair = try XCTUnwrap(advice)
            titles.insert(pair.title)
            let texts = [pair.title, pair.corridor, pair.trains, pair.recommendation, pair.timing,
                         try XCTUnwrap(pair.transfer), pair.clearance, try XCTUnwrap(pair.warning)]
            XCTAssertTrue(texts.allSatisfy { !$0.isEmpty && !$0.contains("{0}") })
            XCTAssertTrue(pair.timing.contains("-270"))
            XCTAssertEqual(world, before)
        }
        XCTAssertEqual(titles.count, 3)
    }
}
