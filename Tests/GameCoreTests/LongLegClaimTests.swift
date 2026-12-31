@testable import GameCore
import XCTest

/// Decision 1822: without block sections, a high-speed line's train
/// (decision 1911: or one of any line with runs and no single track between
/// its stops) following another on a leg longer than 14 km claims
/// only its way as far as 14 km ahead of it, not all of it to its stop, so a train due out of the terminus leaves across the
/// throat the follower is still far from.
///
///   P1 ─┐    ┌──────────(the way back, 16 m aside)──────────┐    ┌── Zb
///       K ───┴───────────────── 30 km, M at 20 km ──────────┴─── J ─── N
///   P2 ─┘                                              Y ────────┘└── Z
///
/// The stopping train runs P → M → N from 10:00, the train through P → Z
/// from 10:04, behind it; B runs Zb → Y, over J, at 10:08. `single` leaves
/// the way back out: from K to J is then single track.
final class LongLegClaimTests: XCTestCase {
    /// When each train first stood at its last stop, by minute, and the
    /// minutes any was deadlocked.
    private struct Played: Equatable {
        var stopping: Int64?, through: Int64?, b: Int64?
        var deadlocked: [Int64] = []
    }

    private struct Scene {
        var world: GameWorld
        let n: StationID, z: StationID, y: StationID
        let stopping: TrainID, through: TrainID, b: TrainID

        /// An hour, a minute at a time.
        mutating func play() throws -> Played {
            var arrived: [TrainID: Int64] = [:]
            var deadlocked: [Int64] = []
            for _ in 0..<60 {
                try world.advance(ticks: 1)
                for (train, station) in [(stopping, n), (through, z), (b, y)] where arrived[train] == nil {
                    if world.stationsStoppedAt(by: train).contains(station) { arrived[train] = world.clock.now.minute }
                }
                if world.routeWaits().contains(where: \.isDeadlocked) { deadlocked.append(world.clock.now.minute) }
            }
            XCTAssertEqual(WorldInvariants.violations(in: world), [])
            return Played(stopping: arrived[stopping], through: arrived[through], b: arrived[b], deadlocked: deadlocked)
        }
    }

    private func at(_ minute: Int64) -> LineRunTime {
        LineRunTime(arrival: minute * 60, departure: minute * 60)
    }

    /// `highSpeed`: whether the line of the train through is a high-speed
    /// one; `tails`: how long the tracks beyond J to N, Z and Zb are.
    private func makeScene(single: Bool = false, highSpeed: Bool = true, blockSections: Bool = false, tails: Int64 = 64_000) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 2_097_152, height: 32_768), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        func node(_ x: Int64, _ y: Int64) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        let k = try node(66_560, 16_384), j = try node(1_986_560, 16_384)
        let p1 = try world.buildTrackEdge(from: node(1_024, 16_384), to: k)
        let west = try node(1_024, 18_432), y0 = try node(1_922_560, 20_480)
        let p2 = try world.buildTrackEdge(from: west, to: k)
        let main = try world.buildTrackEdge(from: k, to: j)
        let toN = try world.buildTrackEdge(from: j, to: node(1_986_560 + tails, 16_384))
        let toZ = try world.buildTrackEdge(from: j, to: node(1_986_560 + tails, 18_432))
        let toY = try world.buildTrackEdge(from: j, to: y0)
        let fromZb = try world.buildTrackEdge(from: node(1_986_560 + tails, 12_288), to: j)
        if !single {
            let back = try node(1_024, 24_576)
            _ = try world.buildTrackEdge(from: y0, to: back)
            _ = try world.buildTrackEdge(from: back, to: west)
        }
        XCTAssertEqual(world.trackEdge(main)?.length, 1_920_000, "30 km")
        func platform(_ station: StationID, _ edge: TrackEdgeID, from: Int64? = nil) throws {
            let start = try from ?? XCTUnwrap(world.trackEdge(edge)?.length) - 10_240
            try world.addTrackPlatform(station, on: edge, from: start, to: start + 8_192)
        }
        func station(_ name: String, _ x: Int64, _ y: Int64) throws -> StationID {
            try world.buildStation(named: name, at: PlanPoint(x: x, y: y)).id
        }
        let p = try station("P", 8_192, 26_624), m = try station("M", 1_350_000, 26_624), y = try station("Y", 1_920_000, 26_624)
        let n = try station("N", 2_080_000, 16_384), z = try station("Z", 2_048_000, 26_624), zb = try station("Zb", 2_048_000, 6_144)
        try platform(p, p1, from: 2_048)
        try platform(p, p2, from: 2_048)
        try platform(m, main, from: 1_280_000)
        try platform(zb, fromZb, from: 2_048)
        for (station, edge) in [(n, toN), (z, toZ), (y, toY)] { try platform(station, edge) }

        let slow = try world.createLine(named: "Stopping", stops: [p, m, n]).id
        try world.setLineRuns(slow, to: [LineRun(from: 0, to: 2, times: [at(600), at(614), at(624)])])
        let fast = try world.createLine(named: "Through", stops: [p, z]).id
        if highSpeed { try world.setLinePerformance(fast, to: .highSpeed) }
        try world.setLineRuns(fast, to: [LineRun(from: 0, to: 1, times: [at(604), at(628)])])
        let out = try world.createLine(named: "Out", stops: [zb, y]).id
        try world.setLineRuns(out, to: [LineRun(from: 0, to: 1, times: [at(608), at(612)])])
        func train(_ name: String, on edge: TrackEdgeID, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let stopping = try train("Stopping", on: p1, line: slow)
        let through = try train("Through", on: p2, line: fast)
        let b = try train("B", on: fromZb, line: out)
        try world.setTrafficControl(true)
        if blockSections { world.setBlockSections(true) }
        return Scene(world: world, n: n, z: z, y: y, stopping: stopping, through: through, b: b)
    }

    /// How far ahead the train through claims at 10:06, on its way behind
    /// the stopping train; `nil` when all its way.
    private func claimed(_ scene: Scene) throws -> Int64? {
        var world = scene.world
        for _ in 595..<606 { try world.advance(ticks: 1) }
        let train = try XCTUnwrap(world.train(id: scene.through))
        let authority = try XCTUnwrap(world.authority(of: train), "it follows the stopping train")
        XCTAssertGreaterThan(authority.envelopes.length, GameWorld.approachReach)
        var memo = GameWorld.PathMemo()
        return world.claimLimit(of: train, authority, memo: &memo)
    }

    /// B leaves on time over J, 25 km ahead of the train through, and all
    /// three arrive. Claiming all its way, that train kept B at Zb until it
    /// had passed J itself.
    func testATrainLeavesTheTerminusAheadOfAFollowerFarOff() throws {
        var scene = try makeScene()
        let far = try XCTUnwrap(claimed(scene))
        XCTAssertLessThanOrEqual(far, GameWorld.approachReach)
        XCTAssertGreaterThan(far, GameWorld.approachReach - 2 * GameWorld.blockLength)
        let arrived = try scene.play()
        XCTAssertLessThanOrEqual(try XCTUnwrap(arrived.b, "B reached Y"), 613)
        XCTAssertNotNil(arrived.stopping)
        XCTAssertNotNil(arrived.through)
        XCTAssertEqual(arrived.deadlocked, [])
    }

    /// Decision 1911: so on any other line with no single track between its
    /// stops. (Before, the train through claimed all its way there, and B
    /// waited for it.)
    func testSoOnALineThatIsNotHighSpeed() throws {
        var scene = try makeScene(highSpeed: false, tails: 48_000)
        XCTAssertEqual(try claimed(scene), try claimed(makeScene(tails: 48_000)))
        let arrived = try scene.play()
        XCTAssertLessThanOrEqual(try XCTUnwrap(arrived.b, "B reached Y"), 613)
        XCTAssertNotNil(arrived.stopping)
        XCTAssertNotNil(arrived.through)
        XCTAssertEqual(arrived.deadlocked, [])
    }

    /// Over single track nothing claims less than all its way, so nothing
    /// comes at it: B waits, and all three arrive, without a deadlock.
    /// Decision 1911: the train through no longer follows the stopping train
    /// there, high-speed line or not: it leaves once that one is off the
    /// single track.
    func testOverSingleTrackItWaitsForTheTrainAhead() throws {
        for highSpeed in [true, false] {
            var scene = try makeScene(single: true, highSpeed: highSpeed)
            var world = scene.world
            for _ in 595..<606 { try world.advance(ticks: 1) }
            XCTAssertEqual(world.stationsStoppedAt(by: scene.through).count, 1, "it waits at P")
            let arrived = try scene.play()
            XCTAssertNotNil(arrived.stopping)
            XCTAssertNotNil(arrived.through)
            XCTAssertNotNil(arrived.b)
            XCTAssertEqual(arrived.deadlocked, [])
        }
    }

    /// With block sections a following train claims nothing (decision 212).
    func testWithBlockSectionsNothingChanges() throws {
        XCTAssertNil(try claimed(makeScene(blockSections: true)))
    }

    /// What a follower claims is asked in two ways, of a stretch and of a
    /// cover (``GameWorld/BlockedTrack``), and both answer the same: when
    /// only one read the shorter claim, a train stood with 25 km of free
    /// line ahead and no train to say it waited for.
    func testAStretchAndItsCoverAreBlockedAlike() throws {
        var world = try makeScene().world
        for _ in 595..<604 { try world.advance(ticks: 1) }
        var blocked = 0, free = 0
        for _ in 604..<612 {
            try world.advance(ticks: 1)
            var memo = GameWorld.DirectionMemo()
            let holders = world.trackHolders(memo: &memo)
            let foulingEnds = world.foulingEndsTable(memo: &memo.paths)
            for train in world.trains {
                let track = world.blockedTrack(except: train.id, holders: holders)
                for edge in world.network.edges {
                    for from in stride(from: Int64(0), to: edge.length, by: 64_000) {
                        let stretch = TrackStretch(traversal: TrackTraversal(edge: edge.id, direction: .forward), from: from, to: min(from + 64_000, edge.length))
                        let answer = track.blocks(stretch, in: world.network, foulingEnds: foulingEnds)
                        XCTAssertEqual(answer, track.blocks(world.cover(of: [stretch], foulingEnds: foulingEnds), in: world.network),
                                       "train \(train.id.rawValue) at \(world.clock.now.minute): \(edge.id) from \(from)")
                        if answer { blocked += 1 } else { free += 1 }
                    }
                }
            }
        }
        XCTAssertGreaterThan(blocked, 0)
        XCTAssertGreaterThan(free, 0)
    }

    /// The same, a minute at a time and at once; and the holders changed in
    /// place are those worked out again, each second of it.
    func testABatchMatchesMinutes() throws {
        for single in [false, true] {
            let scene = try makeScene(single: single)
            var minutes = scene.world, batched = scene.world
            for _ in 0..<45 { try minutes.advance(ticks: 1) }
            try GameWorld.$holderAudit.withValue(GameWorld.HolderAudit()) { try batched.advance(ticks: 45) }
            XCTAssertEqual(batched, minutes)
        }
    }
}
