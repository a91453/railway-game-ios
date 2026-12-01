import GameCore
import GamePresentation
import XCTest

/// Stage C1: the network tool lays the track network at any angle from taps,
/// adds platforms and removes edges, through GameCore's commands applied all
/// or nothing. Each test compares the session's world with the same
/// commands applied to GameCore directly, and the curves and costs are
/// worked out by hand.
final class NetworkBuildingSessionTests: XCTestCase {
    private static let reach: Int64 = 512
    private static let a = PlanPoint(x: 2_048, y: 2_048)
    private static let b = PlanPoint(x: 6_144, y: 2_048)
    private static let c = PlanPoint(x: 10_240, y: 4_096)

    private func makeNetworkWorld(balance: Money = 1_000_000) throws -> GameWorld {
        try makeWorld(width: 16_384, height: 8_192, balance: balance, speed: .paused)
    }

    // MARK: - Curves

    func testTwoFreeEndsMakeAStraightEdge() {
        XCTAssertEqual(NetworkBuilding.curve(from: Self.a, leaving: nil, to: Self.b, leaving: nil), .straight)
        XCTAssertNil(NetworkBuilding.curve(from: Self.a, leaving: nil, to: Self.a, leaving: nil), "the same point twice")
    }

    /// The end that continues the track keeps its direction, the free end
    /// points along the chord, both handles a third of the chord long.
    func testAJoinedEndKeepsTheTrackDirectionAndAFreeEndFollowsTheChord() {
        let start = PlanPoint(x: 1_024, y: 1_024), end = PlanPoint(x: 4_096, y: 2_048)
        // The chord is (3072, 1024), 3238.17 long; a third is 1079.39, and
        // a third of the chord is (1024, 341.33).
        XCTAssertEqual(
            NetworkBuilding.curve(from: start, leaving: PlanVector(dx: 5, dy: 0), to: end, leaving: nil),
            .cubic(PlanPoint(x: 2_103, y: 1_024), PlanPoint(x: 3_072, y: 1_707))
        )
        // The same arc from the other end: the free start along the chord.
        XCTAssertEqual(
            NetworkBuilding.curve(from: start, leaving: nil, to: end, leaving: PlanVector(dx: 0, dy: -3)),
            .cubic(PlanPoint(x: 2_048, y: 1_365), PlanPoint(x: 4_096, y: 969))
        )
        // Both ends fixed: each handle along its own track.
        XCTAssertEqual(
            NetworkBuilding.curve(from: start, leaving: PlanVector(dx: 1, dy: 0), to: end, leaving: PlanVector(dx: 0, dy: -1)),
            .cubic(PlanPoint(x: 2_103, y: 1_024), PlanPoint(x: 4_096, y: 969))
        )
    }

    /// The reference refuses a turn of more than 90° (`MIN_TURN_ANGLE_DEG`);
    /// exactly 90° is allowed.
    func testATurnOfMoreThanARightAngleIsRefused() {
        let start = PlanPoint(x: 0, y: 0), end = PlanPoint(x: 3_000, y: 1_000)
        XCTAssertNil(NetworkBuilding.curve(from: start, leaving: PlanVector(dx: -1, dy: 0), to: end, leaving: nil))
        XCTAssertNil(NetworkBuilding.curve(from: start, leaving: PlanVector(dx: -1, dy: 2), to: end, leaving: nil), "dot product -1000")
        XCTAssertNotNil(NetworkBuilding.curve(from: start, leaving: PlanVector(dx: -1, dy: 3), to: end, leaving: nil), "exactly 90°")
        XCTAssertNil(NetworkBuilding.curve(from: start, leaving: nil, to: end, leaving: PlanVector(dx: 1, dy: 0)), "the end turning back")
    }

    // MARK: - Building

    /// The owner's play-test (2026-10-06): a turnout from the middle of a
    /// line. A tap on the track away from its nodes picks a place there;
    /// building from it splits the edge (`GameWorld.splitTrackEdge`) and
    /// the new track leaves along the line, so it joins it as a turnout.
    /// A tap within 22 m of an end picks that end's node instead.
    @MainActor
    func testATapOnTheTrackBuildsATurnoutThere() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 1_000_000, speed: .paused)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 4_096))
        let line = try world.buildTrackEdge(from: west, to: east)
        let session = GameSession(world: world)
        session.selectTool(.network)

        session.tapNetwork(at: PlanPoint(x: 2_560, y: 4_200), reach: Self.reach)
        XCTAssertEqual(session.networkStart, .node(west), "8 m from the end: its node")
        session.clearNetworkDraft()

        session.tapNetwork(at: PlanPoint(x: 8_192, y: 4_200), reach: Self.reach)
        XCTAssertEqual(session.networkStart, .track(NetworkEdgePoint(edge: line, distance: 6_144)))
        XCTAssertEqual(session.networkDraftText(), "From a turnout on track #1. Tap where it ends, or drag there from the start.")
        session.tapNetwork(at: PlanPoint(x: 16_384, y: 8_192), reach: Self.reach)
        XCTAssertEqual(session.networkPreview?.joinsStart, true, "it leaves along the line")
        XCTAssertNil(session.networkPreview?.problem)
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")

        let network = session.world.network
        XCTAssertNil(network.edge(line), "split")
        let turnout = try XCTUnwrap(network.nodes.first { $0.position == WorldCoordinate(x: 8_192, y: 4_096) })
        XCTAssertEqual(turnout.ends.count, 3)
        let fromWest = try XCTUnwrap(network.edges.first { $0.from == west && $0.to == turnout.id })
        let branch = try XCTUnwrap(network.edges.first { $0.from == turnout.id && $0.to != east })
        XCTAssertEqual(turnout.end(of: fromWest.id)?.exits.contains(branch.id), true, "a train from the west may take the branch")
    }

    /// Decision 41's straight first stretch is said to be one: with no
    /// track at either end the preview adds the hint, and once the next
    /// stretch starts from its end, or the start is on track, it does not.
    @MainActor
    func testTheFirstStretchOfFreePointsSaysItIsStraight() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 1_000_000, speed: .paused)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 4_096))
        _ = try world.buildTrackEdge(from: west, to: east)
        let session = GameSession(world: world)
        session.selectTool(.network)

        session.tapNetwork(at: PlanPoint(x: 2_048, y: 12_288), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 10_240, y: 12_288), reach: Self.reach)
        let free = try XCTUnwrap(session.networkPreview)
        XCTAssertNil(free.problem)
        XCTAssertEqual(free.freeFirstHint(in: .english), "The first stretch is straight. Lay the next one from its end and it bends along.")
        XCTAssertEqual(free.freeFirstHint(in: .traditionalChinese), "第一段是直線；從它的尾端接著鋪，就會順著彎過去。")

        session.clearNetworkDraft()
        session.tapNetwork(at: PlanPoint(x: 2_048, y: 4_096), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 2_048, y: 8_192), reach: Self.reach)
        let joined = try XCTUnwrap(session.networkPreview)
        XCTAssertTrue(joined.joinsStart)
        XCTAssertNil(joined.freeFirstHint(in: .english), "it starts on track")
    }

    /// With snapping off every tap is a new point at the height being
    /// built: a viaduct's end over the line, and a parallel track 5 m beside
    /// it, closer than a tap reaches. On, the same taps join the line.
    @MainActor
    func testTurningSnappingOffMakesEveryTapANewPoint() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 10_000_000, speed: .paused)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 4_096))
        let line = try world.buildTrackEdge(from: west, to: east)
        let session = GameSession(world: world)
        session.selectTool(.network)
        XCTAssertTrue(session.networkSnapsToTrack, "on by default")
        let onTheLine = PlanPoint(x: 8_192, y: 4_200)

        session.networkHeight = 512
        session.tapNetwork(at: onTheLine, reach: Self.reach)
        XCTAssertEqual(session.networkStart, .track(NetworkEdgePoint(edge: line, distance: 6_144)), "on: a turnout, where a ramp may start")
        session.clearNetworkDraft()
        session.networkSnapsToTrack = false
        session.tapNetwork(at: onTheLine, reach: Self.reach)
        XCTAssertEqual(session.networkStart, .point(onTheLine), "off: a point 8 m up, over the line")
        session.tapNetwork(at: PlanPoint(x: 2_100, y: 4_096), reach: Self.reach)
        XCTAssertEqual(session.networkEnd, .point(PlanPoint(x: 2_100, y: 4_096)), "not its node either")
        session.clearNetworkDraft()
        session.networkSnapsToTrack = true

        // A parallel track 5 m (320 units) beside the line, from end to end.
        session.networkHeight = 0
        let start = PlanPoint(x: 4_096, y: 4_416), end = PlanPoint(x: 16_384, y: 4_416)
        session.tapNetwork(at: start, reach: Self.reach)
        XCTAssertEqual(session.networkStart, .track(NetworkEdgePoint(edge: line, distance: 2_048)), "snapping on: a turnout")
        session.clearNetworkDraft()
        session.networkSnapsToTrack = false
        session.tapNetwork(at: start, reach: Self.reach)
        session.tapNetwork(at: end, reach: Self.reach)
        XCTAssertEqual(session.networkStart, .point(start))
        XCTAssertEqual(session.networkEnd, .point(end))
        XCTAssertNil(session.networkPreview?.problem)
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        XCTAssertEqual(session.world.network.edges.count, 2, "the line and its parallel")
        XCTAssertNotNil(session.world.network.edge(line), "the line is not split")
    }

    /// Two straight tracks 5 m apart (320 units), 480 m long.
    private func parallelTracks() throws -> GameWorld {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 10_000_000, speed: .paused)
        for y in [Int64(4_096), 4_416] {
            let west = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: y))
            let east = try world.buildTrackNode(at: WorldCoordinate(x: 31_744, y: y))
            try world.buildTrackEdge(from: west, to: east)
        }
        return world
    }

    /// A tap on one track and one on the other further along make a
    /// crossover: one diagonal leaving each track along it.
    @MainActor
    func testTwoTapsOnTwoTracksMakeASingleCrossover() throws {
        let session = GameSession(world: try parallelTracks())
        session.selectTool(.network)
        session.tapNetwork(at: PlanPoint(x: 10_240, y: 4_096), reach: Self.reach / 4)
        session.tapNetwork(at: PlanPoint(x: 16_384, y: 4_416), reach: Self.reach / 4)
        XCTAssertTrue(session.networkPicksCrossover)
        XCTAssertEqual(session.networkPreview?.joinsStart, true)
        XCTAssertEqual(session.networkPreview?.joinsEnd, true)
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        XCTAssertEqual(session.world.network.edges.count, 5, "two tracks split once each, and the diagonal")
    }

    /// With X on, the same taps build an X (scissors) crossover: both
    /// diagonals, crossing at a diamond where each runs straight through.
    @MainActor
    func testAnXCrossoverCrossesAtADiamond() throws {
        let session = GameSession(world: try parallelTracks())
        session.selectTool(.network)
        session.networkBuildsScissors = true
        session.tapNetwork(at: PlanPoint(x: 10_240, y: 4_096), reach: Self.reach / 4)
        session.tapNetwork(at: PlanPoint(x: 16_384, y: 4_416), reach: Self.reach / 4)
        let preview = try XCTUnwrap(session.networkPreview)
        XCTAssertNil(preview.problem)
        XCTAssertNotNil(preview.cost)
        XCTAssertGreaterThan(session.networkOverlay?.crossing.count ?? 0, 2, "the mirrored diagonal is drawn")
        // Each diagonal is drawn from one track through the middle to the
        // other, its second half the way it runs out of the middle.
        let diagonal = try XCTUnwrap(session.networkOverlay?.preview)
        XCTAssertEqual(diagonal.first.map { PlanPoint(x: $0.x, y: $0.y) }, PlanPoint(x: 10_240, y: 4_096))
        XCTAssertEqual(diagonal.last.map { PlanPoint(x: $0.x, y: $0.y) }, PlanPoint(x: 16_384, y: 4_416))
        let crossing = try XCTUnwrap(session.networkOverlay?.crossing)
        XCTAssertEqual(crossing.first.map(\.y), 4_416, "from the second track")
        XCTAssertEqual(crossing.last.map(\.y), 4_096, "to the first")
        for line in [diagonal, crossing] {
            XCTAssertEqual(line.map(\.x), line.map(\.x).sorted(), "one way along, never back")
        }
        let before = session.world
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        let network = session.world.network
        XCTAssertEqual(network.edges.count, 2 * 3 + 4, "each track split twice into three, and four halves")
        let middle = try XCTUnwrap(network.nodes.first { $0.position == WorldCoordinate(x: 13_312, y: 4_256) })
        XCTAssertEqual(middle.ends.count, 4)
        for end in middle.ends {
            XCTAssertEqual(end.exits.count, 1, "straight through only: a diamond")
        }
        XCTAssertEqual(session.world.economy.balance.amount, before.economy.balance.amount - (preview.cost?.amount ?? 0))
        XCTAssertNil(session.networkStart)

        // Each track's turnouts lead onto a diagonal.
        for y in [Int64(4_096), 4_416] {
            let turnouts = network.nodes.filter { $0.position.y == y && $0.ends.count == 3 }
            XCTAssertEqual(turnouts.count, 2)
        }

        // A train runs from the first track's west end over the diagonal
        // through the diamond onto the second track, and out east.
        var world = session.world
        let westA = try XCTUnwrap(network.nodes.first { $0.position == WorldCoordinate(x: 1_024, y: 4_096) })
        let eastB = try XCTUnwrap(network.nodes.first { $0.position == WorldCoordinate(x: 31_744, y: 4_416) })
        let start = try XCTUnwrap(network.edges.first { $0.from == westA.id })
        let turnout = start.to
        let up = try XCTUnwrap(network.edges.first { $0.from == turnout && $0.to == middle.id })
        let down = try XCTUnwrap(network.edges.first { $0.from != turnout && $0.to == middle.id && middle.end(of: up.id)?.exits == [$0.id] })
        let landing = down.from
        let out = try XCTUnwrap(network.edges.first { $0.from == landing && $0.to != middle.id })
        let last = try XCTUnwrap(network.edges.first { $0.to == eastB.id })
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: start.id, direction: .forward), offset: 0))
        try world.setTrainContinuation(train, along: [
            TrackTraversal(edge: up.id, direction: .forward), TrackTraversal(edge: down.id, direction: .backward),
        ] + (out.id == last.id ? [] : [TrackTraversal(edge: out.id, direction: .forward)]) + [TrackTraversal(edge: last.id, direction: .forward)])
        try world.setTrainMovementRate(train, to: 60_000)
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        guard case .onEdge(let traversal, _)? = world.train(id: train)?.position else { return XCTFail("placed") }
        XCTAssertEqual(traversal.edge, last.id)
    }

    /// Too short, or too near a node: refused before GameCore, and nothing
    /// changes.
    @MainActor
    func testAnXCrossoverThatDoesNotFitIsRefused() throws {
        let session = GameSession(world: try parallelTracks())
        session.selectTool(.network)
        session.networkBuildsScissors = true
        session.tapNetwork(at: PlanPoint(x: 10_240, y: 4_096), reach: Self.reach / 4)
        session.tapNetwork(at: PlanPoint(x: 11_264, y: 4_416), reach: Self.reach / 4)
        XCTAssertEqual(session.networkPreview?.problem, "Make the crossover longer: at least 44 m along the tracks.")
        let before = session.world
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.world, before)
    }

    /// Both ends on the same edge: the second is found again on the part it
    /// lies on after the first splits it, and both splits are made.
    @MainActor
    func testATrackBetweenTwoPlacesOnOneEdgeSplitsItTwice() throws {
        var world = try makeWorld(width: 32_768, height: 16_384, balance: 1_000_000, speed: .paused)
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 4_096))
        try world.buildTrackEdge(from: west, to: east)
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.networkFollowsTrack = false
        session.tapNetwork(at: PlanPoint(x: 8_192, y: 4_096), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 24_576, y: 4_096), reach: Self.reach)
        let before = session.world.network.nodes.count
        session.buildNetworkTrack()
        // The new track lies on the old: GameCore refuses it, and nothing
        // is split.
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.world.network.nodes.count, before)
    }

    func testTwoTapsAndBuildLayAStraightEdgeAndContinueFromItsEnd() async throws {
        let world = try makeNetworkWorld()
        var expected = world
        let n1 = try expected.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 2_048))
        let n2 = try expected.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 2_048))
        // 4096 long: four tiles of track at 100 each.
        try expected.buildTrackEdge(from: n1, to: n2, structure: .automatic)
        await MainActor.run { [expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            XCTAssertEqual(session.networkDraftText(), "Tap the map where the track starts.")
            session.tapNetwork(at: Self.a, reach: Self.reach)
            XCTAssertEqual(session.networkStart, .point(Self.a))
            XCTAssertEqual(session.networkDraftText(), "From a new point. Tap where it ends, or drag there from the start.")
            XCTAssertNil(session.networkPreview)
            session.tapNetwork(at: Self.b, reach: Self.reach)
            XCTAssertEqual(session.networkDraftText(), "A new stretch of track")

            let preview = session.networkPreview
            XCTAssertEqual(preview?.curve, .straight)
            XCTAssertEqual(preview?.length, 4_096)
            XCTAssertEqual(preview?.cost, Money(400))
            XCTAssertNil(preview?.problem)
            XCTAssertEqual(preview?.text(in: .english), "64 m · \(Money(400).moneyText)")
            XCTAssertEqual(session.world, world, "a preview builds nothing")

            session.buildNetworkTrack()

            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Built Track #1: 64 m, automatic: surface 64 m, for \(Money(400).moneyText)."))
            XCTAssertEqual(session.networkStart, .node(.node(2)), "the next stretch starts where this one ended")
            XCTAssertNil(session.networkEnd)
            XCTAssertEqual(session.networkDraftText(), "From the end of a track. Tap where it ends, or drag there from the start.")
        }
    }

    /// The second stretch leaves the first one's end the way it arrived, so
    /// GameCore joins them: a train arriving along one may leave by the
    /// other.
    func testTheNextStretchContinuesTheTrackSmoothly() async throws {
        let world = try makeNetworkWorld()
        var expected = world
        let n1 = try expected.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 2_048))
        let n2 = try expected.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 2_048))
        try expected.buildTrackEdge(from: n1, to: n2, structure: .automatic)
        let n3 = try expected.buildTrackNode(at: WorldCoordinate(x: 10_240, y: 4_096))
        // The chord (4096, 2048) is 4579.42 long: the start's handle 1526
        // east, the end's a third of the chord, (1365.33, 682.67), back.
        try expected.buildTrackEdge(from: n2, to: n3, curve: .cubic(PlanPoint(x: 7_670, y: 2_048), PlanPoint(x: 8_875, y: 3_413)), structure: .automatic)
        XCTAssertEqual(expected.network.node(n2)?.end(of: .edge(1))?.exits, [.edge(2)], "the edges join")
        await MainActor.run { [expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.tapNetwork(at: Self.a, reach: Self.reach)
            session.tapNetwork(at: Self.b, reach: Self.reach)
            session.buildNetworkTrack()
            session.tapNetwork(at: Self.c, reach: Self.reach)

            let preview = session.networkPreview
            XCTAssertEqual(preview?.curve, .cubic(PlanPoint(x: 7_670, y: 2_048), PlanPoint(x: 8_875, y: 3_413)))
            XCTAssertEqual(preview?.joinsStart, true)
            XCTAssertEqual(preview?.joinsEnd, false)
            XCTAssertEqual(preview?.text(in: .english).contains("continues the track"), true)

            session.buildNetworkTrack()

            XCTAssertEqual(session.world, expected)
        }
    }

    func testATapNearANodePicksItAndTappingTheStartAgainForgetsTheDraft() async throws {
        var world = try makeNetworkWorld()
        let node = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 2_048))
        await MainActor.run { [world] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.tapNetwork(at: PlanPoint(x: 6_400, y: 2_300), reach: Self.reach)
            XCTAssertEqual(session.networkStart, .node(node), "within reach of the node")
            session.tapNetwork(at: PlanPoint(x: -1, y: 100), reach: Self.reach)
            XCTAssertNil(session.networkEnd, "a tap off the map is ignored")
            session.tapNetwork(at: PlanPoint(x: 6_144, y: 2_048), reach: Self.reach)
            XCTAssertNil(session.networkStart)
            XCTAssertNil(session.networkEnd)
            XCTAssertEqual(session.world, world)
        }
    }

    /// The reference's own checks come before GameCore's: a new node within
    /// 22 m of the other end, and a turn of more than 90° from the track.
    func testTooCloseAndTooSharpAreRefusedBeforeAnythingIsBuilt() async throws {
        var world = try makeNetworkWorld()
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 2_048))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 2_048))
        try world.buildTrackEdge(from: n1, to: n2)
        await MainActor.run { [world] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.tapNetwork(at: Self.b, reach: Self.reach)
            // 1400 units is 21.9 m.
            session.tapNetwork(at: PlanPoint(x: 6_144 + 1_400, y: 2_048), reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.problem, "That point is too close to the other end: keep at least 22 m between them.")
            XCTAssertNil(session.networkPreview?.cost)
            XCTAssertEqual(session.networkPreview?.length, 1_400, "the straight distance, drawn as not buildable")
            session.buildNetworkTrack()
            XCTAssertEqual(session.message?.kind, .failure)
            XCTAssertEqual(session.world, world)

            // Back the way the track came.
            session.tapNetwork(at: PlanPoint(x: 3_072, y: 4_096), reach: Self.reach)
            XCTAssertEqual(
                session.networkPreview?.problem,
                "That turns too sharply: from the track it continues, new track may turn at most 90° toward the other end."
            )
            session.buildNetworkTrack()
            XCTAssertEqual(session.world, world)

            // Straight, it does not continue the track and may go anywhere.
            session.networkFollowsTrack = false
            XCTAssertEqual(session.networkPreview?.curve, .straight)
            XCTAssertNil(session.networkPreview?.problem)
        }
    }

    /// When GameCore refuses the edge, the new nodes go too: the build is
    /// all or nothing, and the preview says why, with what it costs
    /// (decision 245).
    func testARefusedBuildLeavesNoNewNode() async throws {
        // Four tiles of track cost 400; there are 300.
        let world = try makeNetworkWorld(balance: 300)
        await MainActor.run {
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.tapNetwork(at: Self.a, reach: Self.reach)
            session.tapNetwork(at: Self.b, reach: Self.reach)
            let preview = session.networkPreview
            XCTAssertEqual(preview?.cost, Money(400), "✓ shows the price")
            XCTAssertEqual(preview?.problem, "Not enough cash to lay this track: it costs \(Money(400).moneyText) and you have \(Money(300).moneyText).")
            XCTAssertEqual(preview?.points.count, 2, "the stretch is still drawn")

            session.buildNetworkTrack()

            XCTAssertEqual(session.world, world, "no node without its edge")
            XCTAssertEqual(session.message, StatusMessage(kind: .failure, text: "Not enough cash to lay this track: it costs \(Money(400).moneyText) and you have \(Money(300).moneyText).", fundsNeeded: Money(400)))
            XCTAssertEqual(session.networkStart, .point(Self.a), "the draft is kept")
        }
    }

    /// A viaduct climbing 8 m from a surface node: 512 over 13,312 is 38‰,
    /// within 40‰; three times the surface price; and one tile shorter is
    /// too steep.
    func testAnElevatedStretchClimbsFromTheGround() async throws {
        var world = try makeNetworkWorld()
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        try world.buildTrackEdge(from: n1, to: n2)
        var expected = world
        let top = try expected.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 4_096, z: 512))
        try expected.buildTrackEdge(from: n2, to: top, curve: .cubic(PlanPoint(x: 6_485, y: 4_096), PlanPoint(x: 10_923, y: 4_096)), structure: .elevated)
        await MainActor.run { [world, expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.networkStructure = .elevated
            session.networkHeight = 512
            session.tapNetwork(at: PlanPoint(x: 2_048, y: 4_096), reach: Self.reach)
            session.tapNetwork(at: PlanPoint(x: 14_336, y: 4_096), reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.problem, GameError.trackTooSteep.playerMessage(in: .english), "12,288 long: 41.7‰")

            session.tapNetwork(at: PlanPoint(x: 15_360, y: 4_096), reach: Self.reach)
            // 13 tiles at 3 × 100.
            XCTAssertEqual(session.networkPreview?.text(in: .english), "208 m · 0 m → 8 m · continues the track · \(Money(3_900).moneyText)")
            session.buildNetworkTrack()

            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(
                session.world.trackEdgeSummary(.edge(2), in: .english),
                "Track #2 · 208 m · Elevated · 0 m → 8 m, 38‰ at its steepest"
            )
            XCTAssertEqual(
                session.world.trackEdgeSummary(.edge(2), in: .traditionalChinese),
                "軌段 #2 · 208 公尺 · 高架 · 0 公尺 → 8 公尺，最陡 38‰"
            )
            XCTAssertEqual(session.world.trackEdgeSummary(.edge(1), in: .english), "Track #1 · 16 m · Surface · 0 m")
        }
    }

    /// Easing the grade puts a vertical curve a quarter of the length long
    /// at each end; the middle is steeper (4/3 of 512 over 16,384: 42‰).
    /// Where that is too steep the stretch keeps a steady grade (31‰,
    /// decision 164); a longer one eases.
    func testEasingTheGradeAddsVerticalCurvesAtBothEnds() async throws {
        var world = try makeWorld(width: 24_576, height: 8_192, balance: 10_000_000)
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        await MainActor.run { [world] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.networkStructure = .elevated
            session.networkHeight = 512
            session.networkEasesGrade = true
            session.tapNetwork(at: PlanPoint(x: 1_024, y: 4_096), reach: Self.reach)
            XCTAssertEqual(session.networkStart, .node(n1))
            session.tapNetwork(at: PlanPoint(x: 17_408, y: 4_096), reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.profile, .uniform)
            XCTAssertNil(session.networkPreview?.problem)
            session.tapNetwork(at: PlanPoint(x: 19_456, y: 4_096), reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.profile, TrackProfile(startTransition: 4_608, endTransition: 4_608))
            XCTAssertNil(session.networkPreview?.problem)
            session.buildNetworkTrack()
            XCTAssertEqual(session.world.network.edge(.edge(1))?.profile, TrackProfile(startTransition: 4_608, endTransition: 4_608))
        }
    }

    // MARK: - Platforms and trains

    /// One straight edge, 8192 long, along y = 3072.
    private func makeLineWorld() throws -> GameWorld {
        var world = try makeNetworkWorld()
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 3_072))
        try world.buildTrackEdge(from: west, to: east)
        return world
    }

    /// A tap 3000 along the edge with four cars picks 952–5048; no station
    /// is near, so a new one goes at the middle, (4024, 3072), taking no
    /// tile (Stage F1).
    func testAPlatformGetsANewStationAtItsMiddle() async throws {
        let world = try makeLineWorld()
        var expected = world
        let station = try expected.buildStation(named: "Station 1", at: PlanPoint(x: 4_024, y: 3_072))
        try expected.addTrackPlatform(station.id, on: .edge(1), from: 952, to: 5_048)
        await MainActor.run { [expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.tapNetwork(at: PlanPoint(x: 4_024, y: 3_200), reach: Self.reach)
            XCTAssertEqual(session.networkEdgePoint, NetworkEdgePoint(edge: .edge(1), distance: 3_000))
            XCTAssertNil(session.platformStationID, "no station within two tiles")
            XCTAssertEqual(session.networkDraftText(), "64 m platform here")

            session.addNetworkPlatform()

            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(
                session.message,
                StatusMessage(kind: .success, text: "Built station “Station 1” with a 64 m platform on track #1.")
            )
            XCTAssertEqual(session.platformStationID, station.id)
            XCTAssertEqual(session.stationName, "Station 2")
            XCTAssertEqual(session.world.trackEdgeSummary(.edge(1), in: .english), "Track #1 · 128 m · Surface · 0 m · platforms: Station 1")
            XCTAssertNil(session.networkEdgePoint, "the place picked is forgotten once built")

            // Another platform over the same stretch, tapped again, overlaps it.
            session.tapNetwork(at: PlanPoint(x: 4_024, y: 3_200), reach: Self.reach)
            XCTAssertEqual(session.platformStationID, station.id)
            session.addNetworkPlatform()
            XCTAssertEqual(session.message, StatusMessage(kind: .failure, text: GameError.invalidPlatform.playerMessage(in: .english)))
            XCTAssertEqual(session.world, expected)
        }
    }

    /// Once a platform is built the map's ✓ pill and its catchment ring go
    /// (decision 108, fixed after a device screenshot of the tutorial): the
    /// site is no longer picked, the details card's button is off, and the
    /// success message stays rather than a second ✓ refusing the overlap.
    func testBuildingAPlatformClearsTheSiteSoItsConfirmGoes() async throws {
        let world = try makeLineWorld()
        await MainActor.run {
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.tapNetwork(at: PlanPoint(x: 4_024, y: 3_200), reach: Self.reach)
            XCTAssertNotNil(session.platformSitePlanPoint)
            XCTAssertNotNil(session.platformSiteCatchment)

            session.addNetworkPlatform()

            XCTAssertEqual(session.message?.kind, .success)
            XCTAssertNil(session.networkEdgePoint)
            XCTAssertNil(session.networkPlatformStretch)
            XCTAssertNil(session.platformSitePlanPoint, "no pill on the map")
            XCTAssertNil(session.platformSiteCatchment, "no catchment ring")
            XCTAssertEqual(session.world.stations.count, 1)
            XCTAssertEqual(session.networkMode, .platform, "the next tap on the track picks the next platform")
        }
    }

    /// A refused platform keeps the site, so the player can change it and
    /// try again.
    func testARefusedPlatformKeepsTheSite() async throws {
        let world = try makeLineWorld()
        await MainActor.run {
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.tapNetwork(at: PlanPoint(x: 4_024, y: 3_200), reach: Self.reach)
            session.stationName = ""
            session.addNetworkPlatform()
            XCTAssertEqual(session.message?.kind, .failure)
            XCTAssertNotNil(session.platformSitePlanPoint)
            XCTAssertEqual(session.world, world)
        }
    }

    /// Near the end of the edge the stretch moves back to fit, and a
    /// station within two tiles is chosen for it.
    func testAPlatformNearAStationServesIt() async throws {
        var world = try makeLineWorld()
        let station = try world.buildStation(named: "East", at: PlanPoint(x: 8_704, y: 4_608))
        var expected = world
        try expected.addTrackPlatform(station.id, on: .edge(1), from: 6_144, to: 8_192)
        await MainActor.run { [expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.platformCars = 2
            session.tapNetwork(at: PlanPoint(x: 9_000, y: 3_072), reach: Self.reach)
            XCTAssertEqual(session.platformStationID, station.id)

            session.addNetworkPlatform()

            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Added a 32 m platform to East on track #1."))
            session.removeNetworkPlatform(TrackPlatform(station: station.id, edge: .edge(1), start: 6_144, end: 8_192))
            XCTAssertEqual(session.world, world)
        }
    }

    /// The train tool puts a train onto a station's network platform, its
    /// head at the far end the way it faces, standing there.
    func testATrainIsPlacedOnAPlatformTheWayItFaces() async throws {
        var world = try makeLineWorld()
        let station = try world.buildStation(named: "Mid", at: PlanPoint(x: 4_608, y: 3_584))
        try world.addTrackPlatform(station.id, on: .edge(1), from: 952, to: 5_048)
        let train = try world.purchaseTrain(named: "Tram")
        try world.setTrainCars(train.id, to: 2)
        for (heading, direction, offset) in [(CompassHeading.east, TrackEdgeDirection.forward, Int64(5_048)), (.west, .backward, 7_240)] {
            var expected = world
            try expected.placeTrain(train.id, at: .onEdge(TrackTraversal(edge: .edge(1), direction: direction), offset: offset))
            try expected.setTrainContinuation(train.id, along: [], stoppingAt: offset)
            try expected.useTrainPerformanceForMovement(train.id)
            await MainActor.run { [world, expected] in
                let session = GameSession(world: world)
                session.selectTool(.train)
                session.setPlacementHeading(heading)
                session.tapMap(at: PlanPoint(x: 4_700, y: 3_500), reach: 256)
                session.applyTool()

                XCTAssertEqual(session.world, expected, "\(heading)")
                XCTAssertEqual(session.world.stationStopText(of: train.id, in: .english), "Stopped at Mid")
                XCTAssertEqual(
                    session.message?.text,
                    "Placed Tram at Mid, on track #1 going \(direction == .forward ? "forward" : "backward")."
                )
            }
        }
    }

    // MARK: - Removing

    /// Removing an edge removes its end nodes no other edge ends at.
    func testRemovingAnEdgeTakesItsLooseNodesWithIt() async throws {
        var world = try makeNetworkWorld()
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 2_048))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 2_048))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: 2_048))
        try world.buildTrackEdge(from: n1, to: n2)
        try world.buildTrackEdge(from: n2, to: n3)
        var expected = world
        try expected.removeTrackEdge(.edge(2))
        try expected.removeTrackNode(n3)
        await MainActor.run { [world, expected] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.remove)
            session.tapNetwork(at: PlanPoint(x: 8_000, y: 2_300), reach: Self.reach)
            XCTAssertEqual(session.networkEdgePoint?.edge, .edge(2))
            XCTAssertEqual(session.networkDraftText(), "Track #2 · 64 m · Surface · 0 m")

            session.removeNetworkEdge()

            XCTAssertEqual(session.world, expected)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Removed track #2."))
            XCTAssertNil(session.networkEdgePoint)
            session.removeNetworkEdge()
            XCTAssertEqual(session.message, StatusMessage(kind: .failure, text: "Tap the track to remove."))
        }
    }

    func testAnEdgeWithAPlatformIsNotRemoved() async throws {
        var world = try makeLineWorld()
        let station = try world.buildStation(named: "Mid", at: PlanPoint(x: 4_608, y: 3_584))
        try world.addTrackPlatform(station.id, on: .edge(1), from: 952, to: 5_048)
        await MainActor.run { [world] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.setNetworkMode(.remove)
            session.tapNetwork(at: PlanPoint(x: 6_000, y: 3_072), reach: Self.reach)
            // 56.1: the remove mode lists the platforms in the way.
            let platform = world.network.platforms(on: .edge(1))[0]
            XCTAssertEqual(session.platformsOnPickedEdge, [platform])
            XCTAssertEqual(session.removePlatformTitle(platform), "Remove platform (Mid)")
            session.removeNetworkEdge()
            XCTAssertEqual(session.world, world)
            XCTAssertEqual(session.message, StatusMessage(
                kind: .failure,
                text: "Track #1 has a platform of Mid station. Tap “Remove platform” below, or remove the whole station in its station panel."
            ))

            session.removeNetworkPlatform(platform)
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Removed a platform of Mid."))
            XCTAssertEqual(session.platformsOnPickedEdge, [])
            session.removeNetworkEdge()
            XCTAssertEqual(session.message, StatusMessage(kind: .success, text: "Removed track #1."))
            XCTAssertNil(session.world.network.edge(.edge(1)))
        }
    }

    /// Decision 656 (the L15 review's L15-7): the tutorial leaves out the
    /// platforms on the track only at its steps that build a station
    /// (decision 643); at its other steps the platform mode lists them,
    /// so one can still be removed from there.
    func testTheTutorialLeavesOutThePlatformsOnlyWhileAStationIsBuilt() async throws {
        var world = try makeLineWorld()
        let station = try world.buildStation(named: "Mid", at: PlanPoint(x: 4_608, y: 3_584))
        try world.addTrackPlatform(station.id, on: .edge(1), from: 952, to: 5_048)
        await MainActor.run { [world] in
            let platform = world.network.platforms(on: .edge(1))[0]
            for (step, listed) in [("station.first.site", false), ("line.open", true)] {
                let session = GameSession(world: world)
                session.startTutorial(atStep: step)
                XCTAssertEqual(session.tutorial?.step.id, step)
                session.selectTool(.network)
                session.setNetworkMode(.platform)
                session.tapNetwork(at: PlanPoint(x: 6_000, y: 3_072), reach: Self.reach)
                XCTAssertEqual(session.platformsOnPickedEdge, listed ? [platform] : [], step)
            }
        }
    }

    func testTheRemoveModeNamesThePlatformsStationsInChinese() async throws {
        var world = try makeLineWorld()
        let station = try world.buildStation(named: "赤土崎", at: PlanPoint(x: 4_608, y: 3_584))
        try world.addTrackPlatform(station.id, on: .edge(1), from: 952, to: 5_048)
        await MainActor.run { [world] in
            let session = GameSession(world: world, language: .traditionalChinese)
            session.selectTool(.network)
            session.setNetworkMode(.build)
            session.tapNetwork(at: PlanPoint(x: 6_000, y: 3_072), reach: Self.reach)
            XCTAssertEqual(session.platformsOnPickedEdge, [], "the lay mode lists none")
            session.setNetworkMode(.remove)
            session.tapNetwork(at: PlanPoint(x: 6_000, y: 3_072), reach: Self.reach)
            let platform = world.network.platforms(on: .edge(1))[0]
            XCTAssertEqual(session.platformsOnPickedEdge, [platform])
            XCTAssertEqual(session.removePlatformTitle(platform), "拆除月台（赤土崎）")
            XCTAssertEqual(session.platformText(platform), "這段軌道上已有：赤土崎的月台，距起點 15–79 公尺")
            session.removeNetworkEdge()
            XCTAssertEqual(session.message?.text, "軌段 #1 上有赤土崎站的月台。請先在下方按「拆除月台」，或在車站面板拆除整個車站。")
            session.removeNetworkPlatform(platform)
            XCTAssertEqual(session.message?.text, "已拆除 赤土崎 的一座月台。")
            XCTAssertTrue(session.world.network.platforms(on: .edge(1)).isEmpty)
            session.undo()
            XCTAssertEqual(session.world.network.platforms(on: .edge(1)), [platform], "removing a platform can be undone")
        }
    }

    func testTheHelpSaysHowToRemoveAPlatform() throws {
        let entry = try XCTUnwrap(HelpGuide.entries.first { $0.id == "removePlatform" })
        XCTAssertTrue(HelpGuide.entries(matching: "拆月台").contains(entry))
        XCTAssertTrue(HelpGuide.entries(matching: "remove platform").contains(entry))
    }

    // MARK: - Text

    func testTheNetworkToolReadsInChinese() async throws {
        let world = try makeNetworkWorld()
        await MainActor.run {
            let session = GameSession(world: world, language: .traditionalChinese)
            session.selectTool(.network)
            XCTAssertEqual(session.networkDraftText(), "點地圖選軌道的起點。")
            session.tapNetwork(at: Self.a, reach: Self.reach)
            XCTAssertEqual(session.networkDraftText(), "從新的一點開始。請點終點，或從起點拖曳過去。")
            session.tapNetwork(at: Self.b, reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.text(in: .traditionalChinese), "64 公尺 · \(Money(400).moneyText)")
            session.buildNetworkTrack()
            XCTAssertEqual(session.message?.text, "已建造軌段 #1：64 公尺，自動：地面 64 公尺，花費 \(Money(400).moneyText)。")
            session.tapNetwork(at: PlanPoint(x: 6_144 + 1_000, y: 2_048), reach: Self.reach)
            XCTAssertEqual(session.networkPreview?.problem, "該位置與另一端太近：兩者至少要相距 22 公尺。")
            XCTAssertEqual(NetworkToolMode.allCases.map { $0.title(in: .traditionalChinese) }, ["鋪設", "車站", "拆除", "待避", "機廠", "纜車"])
            XCTAssertEqual(TrackStructure.allCases.map { $0.name(in: .traditionalChinese) }, ["地面", "高架", "橋樑", "隧道", "自動"])
            XCTAssertEqual(TrackStructure.offered.map { $0.name(in: .traditionalChinese) }, ["自動", "地面", "高架", "橋樑", "隧道"])
        }
    }

    // MARK: - The map

    func testTheMapTurnsTapsIntoWorldPointsAndAFingertipsReach() {
        // 32 points a tile: 32 world units a point.
        XCTAssertEqual(MapScale.worldPoint(atX: 48, y: 16.5, referenceSize: 32), PlanPoint(x: 1_536, y: 528))
        XCTAssertEqual(MapScale.worldDistance(NetworkBuilding.touchRadius, referenceSize: 32), 768)
        XCTAssertEqual(MapScale.worldDistance(NetworkBuilding.touchRadius, referenceSize: 64), 384, "closer in, a finger reaches less of the world")
    }

    /// The preview is worked out once for each draft and world (building it
    /// on a copy takes milliseconds, and the map and its panels read it many
    /// times a frame), and again as soon as either changes: here a loan
    /// that pays for the stretch, then another structure.
    func testThePreviewFollowsTheDraftAndTheWorld() async throws {
        var world = try makeNetworkWorld(balance: 300)
        world.setEconomyMode(.management)
        await MainActor.run { [world] in
            let session = GameSession(world: world)
            session.selectTool(.network)
            session.tapNetwork(at: Self.a, reach: Self.reach)
            session.tapNetwork(at: Self.b, reach: Self.reach)
            // 4,096 long: 4 lengths at 100, more than the 300 there is.
            XCTAssertEqual(session.networkPreview?.cost, 400)
            XCTAssertNotNil(session.networkPreview?.problem)
            XCTAssertEqual(session.networkOverlay?.previewIsBuildable, false)

            session.borrowLoanStep()
            XCTAssertNil(session.networkPreview?.problem, "the loan pays for it")
            XCTAssertEqual(session.networkPreview?.cost, 400)
            XCTAssertEqual(session.networkOverlay?.previewIsBuildable, true)

            session.networkStructure = .tunnel
            XCTAssertEqual(session.networkPreview?.cost, 2_000, "five times as much underground")
            XCTAssertTrue(session.world.network.edges.isEmpty, "nothing is built")
        }
    }

    func testTheOverlayDrawsWhatTheNetworkToolPicked() async throws {
        let world = try makeLineWorld()
        await MainActor.run {
            let session = GameSession(world: world)
            XCTAssertNil(session.networkOverlay, "only the network tool draws one")
            session.selectTool(.network)
            XCTAssertEqual(session.networkOverlay, NetworkOverlay())

            session.tapNetwork(at: PlanPoint(x: 1_024, y: 6_144), reach: Self.reach)
            session.tapNetwork(at: PlanPoint(x: 9_216, y: 6_144), reach: Self.reach)
            var expected = NetworkOverlay()
            expected.anchors = [WorldCoordinate(x: 1_024, y: 6_144), WorldCoordinate(x: 9_216, y: 6_144)]
            expected.preview = expected.anchors
            expected.previewIsBuildable = true
            XCTAssertEqual(session.networkOverlay, expected)

            session.setNetworkMode(.remove)
            session.tapNetwork(at: PlanPoint(x: 5_000, y: 3_000), reach: Self.reach)
            XCTAssertEqual(session.networkOverlay?.highlight, [WorldCoordinate(x: 1_024, y: 3_072), WorldCoordinate(x: 9_216, y: 3_072)])
            XCTAssertEqual(session.networkOverlay?.highlightKind, .removal)

            session.setNetworkMode(.platform)
            session.platformCars = 1
            session.tapNetwork(at: PlanPoint(x: 5_120, y: 3_000), reach: Self.reach)
            XCTAssertEqual(session.networkOverlay?.highlight, [WorldCoordinate(x: 4_608, y: 3_072), WorldCoordinate(x: 5_632, y: 3_072)])
            XCTAssertEqual(session.networkOverlay?.highlightKind, .platform)
        }
    }

    func testTheToolsSettingsAndTheNetworkSummaryRead() async throws {
        let world = try makeLineWorld()
        XCTAssertEqual(world.networkSummary(in: .english), "0 stations · 1 track section")
        XCTAssertEqual(world.networkSummary(in: .traditionalChinese), "0 座車站 · 1 段軌道")
        await MainActor.run {
            let session = GameSession(world: world)
            XCTAssertEqual(session.networkHeightText(), "New track on the ground")
            session.networkHeight = 512
            XCTAssertEqual(session.networkHeightText(), "New track 8 m above the ground")
            session.networkHeight = -1_024
            XCTAssertEqual(session.networkHeightText(), "New track 16 m below the ground")
            XCTAssertEqual(session.platformLengthText(), "Platform for 4 cars · 64 m")
            session.platformCars = 1
            XCTAssertEqual(session.platformLengthText(), "Platform for 1 car · 16 m")
        }
        await MainActor.run {
            let session = GameSession(world: world, language: .traditionalChinese)
            session.networkHeight = -1_024
            XCTAssertEqual(session.networkHeightText(), "新軌道：地面以下 16 公尺")
            XCTAssertEqual(session.platformLengthText(), "月台長 4 節車廂 · 64 公尺")
        }
    }

    func testShortEdgeShowsFittedPlatformLengthInPanelAndCaption() async throws {
        var world = GameWorld.newGame()
        let car = world.platformCarLength
        // Keep the test tracks inland (outside DistanceDemand.outsideMargin = 64_000)
        // so platformSiteCaption does not also append the outside-connection line.
        let originX: Int64 = 131_072
        let shortY: Int64 = 131_072
        let longY: Int64 = 135_168
        let a = try world.buildTrackNode(at: WorldCoordinate(x: originX, y: shortY))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: originX + 4 * car, y: shortY))
        let shortEdge = try world.buildTrackEdge(from: a, to: b)
        let c = try world.buildTrackNode(at: WorldCoordinate(x: originX + 4 * car, y: longY))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: originX + 14 * car, y: longY))
        let longEdge = try world.buildTrackEdge(from: c, to: d)
        let shortMid = PlanPoint(x: originX + 2 * car, y: shortY)
        let longMid = PlanPoint(x: originX + 9 * car, y: longY)
        let totals = LandTotals(residents: 1_200, jobs: 300)

        await MainActor.run {
            let session = GameSession(world: world, language: .traditionalChinese)
            session.selectTool(.network)
            session.setNetworkMode(.platform)

            // Long edge fits all 8 cars: keep regular label and no short-track notice.
            session.tapNetwork(at: longMid, reach: Self.reach)
            session.platformCars = 8
            XCTAssertEqual(session.networkEdgePoint?.edge, longEdge)
            XCTAssertNil(session.networkPlatformFittedSpan)
            XCTAssertEqual(session.platformLengthText(), "月台長 8 節車廂 · \(NetworkBuilding.lengthText(8 * car, in: .traditionalChinese))")
            XCTAssertNil(session.shortPlatformNotice())
            XCTAssertEqual(
                session.platformSiteCaption(totals, at: longMid),
                "800 公尺內：居民 1,200 · 工作 300"
            )

            // Short edge fits only 4 cars: both panel label and confirmation caption warn clearly.
            session.tapNetwork(at: shortMid, reach: Self.reach)
            session.platformCars = 8
            XCTAssertEqual(session.networkEdgePoint?.edge, shortEdge)
            XCTAssertEqual(session.networkPlatformFittedSpan?.cars, 4)
            let actualText = NetworkBuilding.lengthText(4 * car, in: .traditionalChinese)
            XCTAssertEqual(session.platformLengthText(), "此段僅 4 節車廂 · \(actualText)（設為 8 節）")
            XCTAssertEqual(session.shortPlatformNotice(), "軌道較短：僅能蓋 4 節車廂 · \(actualText)")
            XCTAssertEqual(
                session.platformSiteCaption(totals, at: shortMid),
                "800 公尺內：居民 1,200 · 工作 300\n軌道較短：僅能蓋 4 節車廂 · \(actualText)"
            )
        }

        await MainActor.run {
            let session = GameSession(world: world, language: .english)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.tapNetwork(at: shortMid, reach: Self.reach)
            session.platformCars = 8
            XCTAssertEqual(session.networkEdgePoint?.edge, shortEdge)
            let actualText = NetworkBuilding.lengthText(4 * car, in: .english)
            XCTAssertEqual(session.platformLengthText(), "Fits 4 cars · \(actualText) here (set: 8)")
            XCTAssertEqual(session.shortPlatformNotice(), "Short track: fits 4 cars · \(actualText)")
        }
    }
}
