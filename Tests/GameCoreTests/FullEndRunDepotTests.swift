@testable import GameCore
import XCTest

/// Decision 1157 (FUKUOKA-NANAKUMA-LATE-40): with block sections, an end
/// of a line with runs whose every platform track is taken, the last of
/// them by a train on its way in, counts a waiting train one too many by the
/// hour's runs (decision 609), as the stops between the ends do
/// (decision 948): the last waiting in ID order goes into the depot
/// before the next train in has to wait outside for a platform.
///
/// Fukuoka's Nanakuma Line under the realistic rules: after the morning
/// peak four trains with no run to take stood an hour on four of
/// Hashimoto's five tracks and the line turned round on the fifth, each
/// train in waiting a station or two back for it.
///
///   D ──e0── N0 ══ e1 (B's first track) ══════ N1 ──e5── C
///             └─e2─ P ──e3 (B's second)── Q ─e4─┘
///
/// Edge `en` is `.edge(n + 1)`.
final class FullEndRunDepotTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let line: LineID
        let b: StationID
        let depot: StationID
        let t1: TrainID
        let t2: TrainID
        let t3: TrainID
    }

    /// At 10:00, the line Main from B to C with the depot D past B: T1 and
    /// T2 wait on B's first track, T2 nearer the depot, its second track
    /// free, T3 at C. Runs leave B at 10:30 and 11:30
    /// (so neither train is one too many by decision 221's count), and one
    /// leaves C for B, which T3 takes: at 10:01 when `arriving`, at 11:50
    /// otherwise.
    private func makeScene(arriving: Bool, blocks: Bool = true) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 362_496, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 600), speed: .normal)
        )
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 8_192))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 69_632, y: 8_192))
        // Within 1 in 16 of straight on at each end of the second track.
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 36_864, y: 9_216))
        let q = try world.buildTrackNode(at: WorldCoordinate(x: 53_248, y: 9_216))
        let c = try world.buildTrackNode(at: WorldCoordinate(x: 200_704, y: 8_192))
        try world.buildTrackEdge(from: d, to: n0)  // e0
        try world.buildTrackEdge(from: n0, to: n1) // e1
        try world.buildTrackEdge(from: n0, to: p)  // e2
        try world.buildTrackEdge(from: p, to: q)   // e3
        try world.buildTrackEdge(from: q, to: n1)  // e4
        try world.buildTrackEdge(from: n1, to: c)  // e5
        let depot = try world.buildStation(named: "D", at: PlanPoint(x: 8_192, y: 10_240)).id
        try world.addTrackPlatform(depot, on: .edge(1), from: 2_048, to: 10_240)
        try world.setStationDepot(depot, to: true)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 45_056, y: 12_288)).id
        try world.addTrackPlatform(b, on: .edge(2), from: 20_480, to: 28_672)
        try world.addTrackPlatform(b, on: .edge(4), from: 4_096, to: 12_288)
        let cStation = try world.buildStation(named: "C", at: PlanPoint(x: 196_608, y: 10_240)).id
        let length = try XCTUnwrap(world.trackEdge(.edge(6))?.length)
        try world.addTrackPlatform(cStation, on: .edge(6), from: length - 10_240, to: length - 2_048)
        let line = try world.createLine(named: "Main", stops: [b, cStation]).id
        func run(from: Int, at minute: Int64) -> LineRun {
            LineRun(from: from, to: 1 - from, times: [0, 8].map { LineRunTime(arrival: (minute + $0) * 60, departure: (minute + $0) * 60) })
        }
        try world.setLineRuns(line, to: [run(from: 1, at: arriving ? 601 : 710), run(from: 0, at: 630), run(from: 0, at: 690)])
        try world.setLineDepots(line, to: [depot])
        var trains: [TrainID] = []
        // T2 behind T1 on B's first track; its second track is free.
        for (name, edge, offset) in [("T1", 2, Int64(28_672)), ("T2", 2, 25_600), ("T3", 6, length - 2_048)] {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: offset))
            try world.setTrainContinuation(id, along: [], stoppingAt: offset)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            trains.append(id)
        }
        try world.setTrafficControl(true)
        if blocks { world.setBlockSections(true) }
        return Scene(world: world, line: line, b: b, depot: depot, t1: trains[0], t2: trains[1], t3: trains[2])
    }

    /// T3 leaves C for B, bound for B's free track, T1 and T2 on the
    /// other: T2, which no run within the hour needs, goes into the depot
    /// while T3 is still on its way, T1 stays for the 10:30, and T3 comes
    /// in, there for the 11:30.
    /// (Before, T2 stood at B until T3 waited outside for its route.)
    func testAtAFullEndATrainNoRunWantsGoesInAsATrainComes() throws {
        var scene = try makeScene(arriving: true)
        for _ in 0..<4 { try scene.world.advance(ticks: 1) }
        let t2 = try XCTUnwrap(scene.world.train(id: scene.t2))
        XCTAssertTrue(t2.isDeadheading || scene.world.stationsStoppedAt(by: scene.t2).contains(scene.depot), "T2 left for the depot")
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t1).contains(scene.b), "T1 stayed at B")
        for _ in 0..<60 { try scene.world.advance(ticks: 1) }
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t2).contains(scene.depot), "T2 is in the depot")
        let line = try XCTUnwrap(scene.world.line(id: scene.line))
        XCTAssertEqual(Array(line.runDays.prefix(2)), [0, 0], "the 10:01 and the 10:30 left")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// With no train on its way in yet, B's two trains wait as before
    /// (decision 948: an end keeps its trains between runs).
    func testWithNoTrainComingBothWait() throws {
        var scene = try makeScene(arriving: false)
        for _ in 0..<20 { try scene.world.advance(ticks: 1) }
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t1).contains(scene.b), "T1 stayed at B")
        XCTAssertTrue(scene.world.stationsStoppedAt(by: scene.t2).contains(scene.b), "T2 stayed at B")
    }

    /// A batch ends where minute by minute does.
    func testABatchEndsWhereMinutesDo() throws {
        let scene = try makeScene(arriving: true)
        var single = scene.world
        for _ in 0..<90 { try single.advance(ticks: 1) }
        var batched = scene.world
        try batched.advance(ticks: 90)
        XCTAssertEqual(batched, single)
    }
}
