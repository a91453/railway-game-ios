import Foundation
@testable import GameCore
import XCTest

/// Decision 954 (TYMC-DAWN-TAIPEI): with block sections an end of a line
/// with runs keeps through the night the trains its first runs of the
/// morning need, the runs before the first train to come in on a run from
/// the line's other end; the rest go into the depot as before (decision
/// 221: no run within two hours). On the Taoyuan Airport MRT under the
/// realistic rules, the trains left at Taipei Main Station overnight were
/// those that came in once Luzhu's sidings were full, and the runs from
/// Taipei after 06:15 waited for trains out of Luzhu, 30 km away.
///
///   B ── X ──e0 (4.5 km)── J ──e1── PA ── K ──e2── C
///                               └──e3── D (Depot)
///
/// B, the line's first stop, has its platform on `e0`; C, its last, on
/// `e2`. The geometry is ``SurplusRunDepotTests``'.
final class DawnRunDepotTests: XCTestCase {
    private func forward(_ edge: Int) -> TrackTraversal {
        TrackTraversal(edge: .edge(edge + 1), direction: .forward)
    }

    private struct Scene {
        var world: GameWorld
        let line: LineID
        let b: StationID
        let depot: StationID
        let train: TrainID
    }

    /// At 23:00, the line Main calling at B, X, A and C, with a run from
    /// B to C at 05:30 every day and the depot D (one siding); T1, Main's,
    /// at B, traffic control on. With block sections when `blocks`. When
    /// `arriving`, a run from C arrives at B at 05:20 too, in time for the
    /// 05:30. The line runs at 12 km/h, so B is half an hour's empty run
    /// from D, more than ``GameWorld/dawnKeepDepotRun``.
    ///
    /// Decision 1270: at `hour` o'clock, and when `noon`, a run from C
    /// arrives at B at 12:00 every day too: after the 05:30, so B keeps T1
    /// for it.
    private func makeScene(blocks: Bool = true, arriving: Bool = false, hour: Int64 = 23, noon: Bool = false) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 362_496, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: hour * 60), speed: .normal)
        )
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 288_768, y: 8_192))
        let k = try world.buildTrackNode(at: WorldCoordinate(x: 313_344, y: 8_192))
        let c = try world.buildTrackNode(at: WorldCoordinate(x: 337_920, y: 8_192))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 360_448, y: 9_216))
        try world.buildTrackEdge(from: start, to: j) // e0
        try world.buildTrackEdge(from: j, to: k)     // e1
        try world.buildTrackEdge(from: k, to: c)     // e2
        try world.buildTrackEdge(from: k, to: d)     // e3
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 10_240)).id
        try world.addTrackPlatform(b, on: .edge(1), from: 1_024, to: 9_216)
        let x = try world.buildStation(named: "X", at: PlanPoint(x: 104_448, y: 10_240)).id
        try world.addTrackPlatform(x, on: .edge(1), from: 100_000, to: 108_192)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 301_056, y: 10_240)).id
        let cStation = try world.buildStation(named: "C", at: PlanPoint(x: 333_824, y: 10_240)).id
        let depot = try world.buildStation(named: "D", at: PlanPoint(x: 354_304, y: 12_288)).id
        for (station, edge) in [(a, 1), (cStation, 2), (depot, 3)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge + 1))?.length)
            try world.addTrackPlatform(station, on: .edge(edge + 1), from: length - 10_240, to: length - 2_048)
        }
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "Main", stops: [b, x, a, cStation]).id
        func run(at minute: Int64, back: Bool = false) -> LineRun {
            let calls: [(Int64, Int64)] = [(0, 0), (6, 7), (13, 14), (16, 16)]
            let times = calls.map { call in LineRunTime(arrival: (minute + call.0) * 60, departure: (minute + call.1) * 60) }
            return back ? LineRun(from: 3, to: 0, times: times) : LineRun(from: 0, to: 3, times: times)
        }
        var runs = [run(at: 5 * 60 + 30)]
        if arriving { runs.append(run(at: 5 * 60 + 4, back: true)) }
        if noon { runs.append(run(at: 11 * 60 + 44, back: true)) }
        try world.setLineRuns(line, to: runs)
        try world.setLineDepots(line, to: [depot])
        // At 12 km/h B is half an hour from D: an end far from its depot.
        try world.setLinePerformance(line, to: TrainPerformance(acceleration: 700, braking: 1100, topSpeed: 12))
        let id = try world.purchaseTrain(named: "T1").id
        try world.setTrainCars(id, to: 2)
        try world.placeTrain(id, at: .onEdge(forward(0), offset: 9_216))
        try world.setTrainContinuation(id, along: [], stoppingAt: 9_216)
        try world.setTrainMovementRate(id, to: 4_096)
        try world.assignTrain(id, to: line)
        try world.setTrafficControl(true)
        if blocks { world.setBlockSections(true) }
        return Scene(world: world, line: line, b: b, depot: depot, train: id)
    }

    /// The morning's first run from B comes before any train comes in
    /// from C: T1 waits at B through the night and takes it. (Before, it
    /// went into the depot at 23:00, no run leaving within two hours, and
    /// came out again for the run.)
    func testAnEndKeepsTheTrainForItsFirstRun() throws {
        var scene = try makeScene()
        for _ in 0..<(5 * 60) { try scene.world.advance(ticks: 1) } // 04:00
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.train).contains(scene.b), "T1 stayed at B")
        for _ in 0..<(2 * 60) { try scene.world.advance(ticks: 1) } // 06:00
        XCTAssertEqual(try XCTUnwrap(scene.world.line(id: scene.line)).runDays[0], 1, "the 05:30 left")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// A train in from C at 05:20 takes the 05:30: B keeps none, and T1
    /// goes in.
    func testATrainInFromTheOtherEndTakesTheRun() throws {
        var scene = try makeScene(arriving: true)
        for _ in 0..<(5 * 60) { try scene.world.advance(ticks: 1) } // 04:00
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.train).contains(scene.depot), "T1 went into the depot")
    }

    /// Without block sections decision 221 stands: T1 goes in.
    func testWithoutBlockSectionsTheTrainGoesIn() throws {
        var scene = try makeScene(blocks: false)
        for _ in 0..<(5 * 60) { try scene.world.advance(ticks: 1) } // 04:00
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.train).contains(scene.depot), "T1 went into the depot")
    }

    /// Decision 1270: a line bought at 05:00 runs from tomorrow's first
    /// train: no run of today left, so no train comes into B at 12:00
    /// today, and T1, placed at B for tomorrow's 05:30, waits there for it.
    /// (Before, today's 12:00 was counted on for the 05:30, and T1 was one
    /// too many: it went into the depot at 05:00.)
    func testALineBoughtForTomorrowKeepsTheTrainForItsFirstRun() throws {
        var scene = try makeScene(hour: 5, noon: true)
        try scene.world.recordLineAcquisition(line: scene.line, realLine: "test:MAIN", dailyRiders: 0)
        XCTAssertEqual(scene.world.acquisitions.first?.firstServiceDay, 1)
        for _ in 0..<(4 * 60) { try scene.world.advance(ticks: 1) } // 09:00
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.train).contains(scene.b), "T1 stayed at B")
        XCTAssertEqual(scene.world.heldDepartures(), [:])
        for _ in 0..<(21 * 60) { try scene.world.advance(ticks: 1) } // 06:00 tomorrow
        XCTAssertEqual(try XCTUnwrap(scene.world.line(id: scene.line)).runDays[0], 1, "the 05:30 left")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1270: the same purchase read from a save made before the
    /// first day was kept (no `"firstServiceDay"`) is as it was: today's
    /// 12:00 is counted on, and T1 goes in.
    func testAPurchaseSavedBeforeTheFirstDayWasKeptIsAsItWas() throws {
        var scene = try makeScene(hour: 5, noon: true)
        try scene.world.recordLineAcquisition(line: scene.line, realLine: "test:MAIN", dailyRiders: 0)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(scene.world)) as? [String: Any])
        var bought = try XCTUnwrap((object["acquisitions"] as? [[String: Any]])?.first)
        XCTAssertEqual(bought["firstServiceDay"] as? Int, 1)
        bought["firstServiceDay"] = nil
        object["acquisitions"] = [bought]
        var old = try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.acquisitions.first?.firstServiceDay)
        XCTAssertEqual(old.acquisitions.first?.opens, 0)
        for _ in 0..<(4 * 60) { try old.advance(ticks: 1) } // 09:00
        XCTAssertTrue(old.stationsStoppedAt(by: scene.train).contains(scene.depot), "T1 went into the depot")
    }

    /// Decision 1270: a line bought before 04:00 runs today: today's 12:00
    /// comes, as on any day (the purchase keeps no first day).
    func testALineBoughtForTodayCountsOnTodaysRuns() throws {
        var scene = try makeScene(hour: 3, noon: true)
        try scene.world.recordLineAcquisition(line: scene.line, realLine: "test:MAIN", dailyRiders: 0)
        XCTAssertNil(scene.world.acquisitions.first?.firstServiceDay)
        var plain = try makeScene(hour: 3, noon: true).world
        for _ in 0..<(8 * 60) {
            try scene.world.advance(ticks: 1)
            try plain.advance(ticks: 1)
        }
        XCTAssertEqual(scene.world.train(id: scene.train), plain.train(id: scene.train))
        XCTAssertEqual(try XCTUnwrap(scene.world.line(id: scene.line)).runDays[0], 0, "the 05:30 left")
    }

    /// A batch ends where minute by minute does.
    func testABatchEndsWhereMinutesDo() throws {
        for (blocks, arriving) in [(true, false), (true, true), (false, false)] {
            let scene = try makeScene(blocks: blocks, arriving: arriving)
            var single = scene.world
            for _ in 0..<(7 * 60) { try single.advance(ticks: 1) }
            var batched = scene.world
            try batched.advance(ticks: 7 * 60)
            XCTAssertEqual(batched, single, "block sections \(blocks), arriving \(arriving)")
        }
    }
}
