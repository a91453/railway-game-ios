import Foundation
import GameCore
import GamePresentation
import XCTest

/// ARCHITECTURE decision 201: a leg of a line shown on the map as its trains
/// would drive it, with the way they go and each track's number; the
/// lines' colours with arrows where a line runs one way only; the route
/// menu in the words the map uses.
@MainActor
final class RoutePreviewTests: XCTestCase {
    private static let main = LineID(rawValue: 1)

    /// West and East on a straight single track (edges 1, 2 and 3) with a
    /// passing loop beside the middle edge (edges 4, 5 and 6; the passing
    /// loop of `LineDraftRouteTests`), and a line from West to East.
    private func loopWorld() throws -> GameWorld {
        var world = try makeWorld(width: 36_864, height: 12_288, balance: 100_000_000, speed: .normal)
        for (x, y) in [(1_024, 4_096), (9_216, 4_096), (25_600, 4_096), (33_792, 4_096), (13_312, 6_144), (21_504, 6_144)] as [(Int64, Int64)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        for edge in 1...3 { try world.buildTrackEdge(from: .node(edge), to: .node(edge + 1)) }
        try world.buildTrackEdge(from: .node(2), to: .node(5), curve: .cubic(PlanPoint(x: 11_264, y: 4_096), PlanPoint(x: 11_264, y: 6_144)))
        try world.buildTrackEdge(from: .node(5), to: .node(6))
        try world.buildTrackEdge(from: .node(6), to: .node(3), curve: .cubic(PlanPoint(x: 23_552, y: 6_144), PlanPoint(x: 23_552, y: 4_096)))
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 2_048)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 31_744, y: 2_048)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(east, on: .edge(3), from: 5_120, to: 7_168)
        try world.createLine(named: "Main", stops: [west, east])
        return world
    }

    /// A walk for the leg from `from` to `to` by the loop (`true`) or the
    /// straight track, to the platform at its end. The route menu offers
    /// only each berth's shortest walk, the straight one.
    private func choice(_ world: GameWorld, from: Int, to: Int, byLoop: Bool) throws -> LineRoutePreference {
        let stop = try XCTUnwrap(world.line(id: Self.main)?.stops[to])
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first)
        let east = to == 1
        let edges = byLoop ? [1, 4, 5, 6, 3] : [1, 2, 3]
        let walk = (east ? edges : edges.reversed()).map {
            TrackTraversal(edge: .edge($0), direction: east ? .forward : .backward)
        }
        return LineRoutePreference(from: from, to: to, tracks: walk, platform: platform)
    }

    func testALegIsShownTheWayItsTrainsDriveIt() throws {
        let world = try loopWorld()
        let out = try XCTUnwrap(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1), in: world))
        XCTAssertEqual(out.trackNumbers, [1, 2, 3], "the shorter way, on the straight track")
        XCTAssertTrue(out.pieces.allSatisfy(\.isForward), "out east, the way every edge is built")
        XCTAssertTrue(out.pieces.allSatisfy { $0.start < $0.end })
        XCTAssertTrue(out.followsChoice)
        XCTAssertNotNil(out.focus)
        XCTAssertEqual(out.text(in: .english), "Tracks #1 → #2 → #3, stopping on #3")
        XCTAssertEqual(out.text(in: .traditionalChinese), "經由軌段 #1 → #2 → #3，停在 #3")

        let back = try XCTUnwrap(RoutePreview(.init(line: Self.main, pattern: nil, from: 1, to: 0), in: world))
        XCTAssertEqual(back.trackNumbers, [3, 2, 1])
        XCTAssertTrue(back.pieces.allSatisfy { !$0.isForward }, "back west, against the way the edges are built")

        XCTAssertNil(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 0), in: world), "no such leg")
        XCTAssertNil(RoutePreview(.init(line: Self.main, pattern: 3, from: 0, to: 1), in: world), "no such pattern")
        XCTAssertNil(RoutePreview(.init(line: LineID(rawValue: 9), pattern: nil, from: 0, to: 1), in: world), "no such line")
    }

    func testAChoiceIsShownBeforeItIsPickedAndLeavesTheWorldAlone() throws {
        let world = try loopWorld()
        let loop = try choice(world, from: 0, to: 1, byLoop: true)
        let preview = try XCTUnwrap(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1, choice: .preference(loop)), in: world))
        XCTAssertEqual(preview.trackNumbers, [1, 4, 5, 6, 3], "by the loop")
        XCTAssertTrue(preview.followsChoice)
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences, [], "the preview changed nothing")

        // Picked, the line runs it; automatic goes back to the straight way.
        var picked = world
        try picked.setLineRoutePreferences(Self.main, to: [loop])
        XCTAssertEqual(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1), in: picked)?.trackNumbers, [1, 4, 5, 6, 3])
        XCTAssertEqual(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1, choice: .automatic), in: picked)?.trackNumbers, [1, 2, 3])

        let other = try choice(world, from: 1, to: 0, byLoop: true)
        XCTAssertNil(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1, choice: .preference(other)), in: world), "another leg's choice")
    }

    /// A double line: out by the loop, back by the straight track. The
    /// line's colour has arrows on each, the way it is ridden; where the
    /// line runs both ways, and in a platform where trains turn round,
    /// none.
    func testTheLinesColourSaysWhichWayEachTrackIsRidden() throws {
        var world = try loopWorld()
        XCTAssertTrue(LineMap(world: world).stretches.allSatisfy { $0.way == .both }, "out and back on the same track")

        let out = try choice(world, from: 0, to: 1, byLoop: true)
        let back = try choice(world, from: 1, to: 0, byLoop: false)
        try world.setLineRoutePreferences(Self.main, to: [out, back])
        let stretches = LineMap(world: world).stretches
        func ways(_ edge: Int) -> Set<LineMap.Way> { Set(stretches.filter { $0.edge == .edge(edge) }.map(\.way)) }
        XCTAssertEqual(ways(5), [.forward], "out east on the loop")
        XCTAssertEqual(ways(2), [.backward], "back west on the straight track")
        XCTAssertEqual(ways(1), [.both], "both ways to West")
        XCTAssertEqual(ways(3), [.both], "both ways from East")
    }

    /// A pattern's own route is drawn too, not only the line's own service.
    func testAPatternsRouteIsDrawn() throws {
        var world = try loopWorld()
        _ = try world.addLinePattern(Self.main, calling: [0, 1])
        XCTAssertFalse(LineMap(world: world).stretches.contains { $0.edge == .edge(5) })
        try world.setLineRoutePreferences(Self.main, to: [try choice(world, from: 0, to: 1, byLoop: true)], pattern: 0)
        let stretches = LineMap(world: world).stretches
        XCTAssertEqual(Set(stretches.filter { $0.edge == .edge(5) }.map(\.way)), [.forward], "the pattern runs out by the loop")
        XCTAssertEqual(
            RoutePreview(.init(line: Self.main, pattern: 0, from: 0, to: 1), in: world)?.trackNumbers, [1, 4, 5, 6, 3]
        )
        XCTAssertEqual(RoutePreview(.init(line: Self.main, pattern: nil, from: 0, to: 1), in: world)?.trackNumbers, [1, 2, 3])
    }

    func testTheRouteMenuUsesTheMapsWords() throws {
        let world = try loopWorld()
        let choices = world.lineRouteChoices(Self.main, from: 0, to: 1)
        let platform = try XCTUnwrap(choices.first { $0.tracks.isEmpty })
        XCTAssertEqual(RoutePreview.choiceText(platform, in: .english), "Platform on track #3 · route chosen automatically")
        XCTAssertEqual(RoutePreview.choiceText(platform, in: .traditionalChinese), "月台在股道 #3 · 自動選路")
        XCTAssertEqual(RoutePreview.choiceText(platform, in: .japanese), "ホームは線路 #3 · 進路は自動")
        let loop = try choice(world, from: 0, to: 1, byLoop: true)
        XCTAssertEqual(RoutePreview.choiceText(loop, in: .english), "Tracks #1 → #4 → #5 → #6 → #3 (platform)")
        XCTAssertEqual(RoutePreview.choiceText(loop, in: .traditionalChinese), "軌段 #1 → #4 → #5 → #6 → #3（月台）")
        XCTAssertEqual(RoutePreview.choiceTexts([loop, loop, platform], in: .english), [
            "Tracks #1 → #4 → #5 → #6 → #3 (platform)",
            "Tracks #1 → #4 → #5 → #6 → #3 (platform) (2)",
            "Platform on track #3 · route chosen automatically",
        ])
        XCTAssertEqual(RoutePreview.label(of: .edge(12)), "#12")
        XCTAssertEqual(TrackEdgeID.edge(12).displayText(in: .english), "Track #12")
        XCTAssertEqual(TrackEdgeID.edge(12).displayText(in: .traditionalChinese), "軌段 #12")
    }

    func testTheSessionShowsTheLegJustPickedAndOnlyForTheSelectedLine() throws {
        let world = try loopWorld()
        let session = GameSession(world: world)
        XCTAssertNil(session.routePreview)
        session.selectLine(Self.main)
        session.previewRoute(from: 0, to: 1, pattern: nil)
        XCTAssertEqual(session.routePreview?.trackNumbers, [1, 2, 3])
        XCTAssertTrue(session.isPreviewingRoute(from: 0, to: 1, pattern: nil))
        XCTAssertFalse(session.isPreviewingRoute(from: 1, to: 0, pattern: nil))

        let loop = try choice(world, from: 0, to: 1, byLoop: true)
        session.previewRoute(from: 0, to: 1, pattern: nil, choice: .preference(loop))
        XCTAssertEqual(session.routePreview?.trackNumbers, [1, 4, 5, 6, 3])
        XCTAssertEqual(session.world.line(id: Self.main)?.routePreferences, [])

        session.previewRoute(from: 1, to: 0, pattern: nil)
        session.setSelectedLineRoute(from: 0, to: 1, preference: loop)
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        // Words the player knows, not "physical path" (the PR #526–#626
        // review).
        XCTAssertEqual(session.message?.text, "Updated the tracks the line takes between these stops.")
        XCTAssertEqual(session.routePreviewRequest, .init(line: Self.main, pattern: nil, from: 0, to: 1), "the leg just picked")
        XCTAssertEqual(session.routePreview?.trackNumbers, [1, 4, 5, 6, 3], "as the line now runs it")

        session.endRoutePreview(from: 1, to: 0, pattern: nil)
        XCTAssertNotNil(session.routePreview, "another leg's end leaves it")
        session.endRoutePreview(from: 0, to: 1, pattern: nil)
        XCTAssertNil(session.routePreview)
        session.previewRoute(from: 1, to: 0, pattern: nil)
        session.endRoutePreviews()
        XCTAssertNil(session.routePreview, "the panel closed")
    }

    // MARK: - Lanes of a four-track line (decision 1585)

    /// Four straight tracks side by side, 256 units (4 m) apart, rows 0
    /// to 3 from north to south, each five edges of 4,096 through the same
    /// six columns; row `r`'s edge `i` is edge `5r + i + 1`, so row 0 is
    /// #1–#5, row 1 #6–#10, row 2 #11–#15 and row 3 #16–#20. Between A
    /// and B rows 0 and 1 have two crossovers of the same length as the
    /// straight beside them (#21 from row 0 to row 1, #22 back), so only
    /// the line's preferences keep a train to its row (the network of
    /// `QuadTrackLaneTests`, made shorter). A stands on edge 0 of every
    /// row and B on edge 4, each with a platform on all four; the line
    /// Main calls at A and B.
    private static let quadRows: [Int64] = [4_096, 4_352, 4_608, 4_864]
    private static let quadColumns: [Int64] = [1_024, 5_120, 9_216, 13_312, 17_408, 21_504]

    private func quadWorld() throws -> GameWorld {
        var world = try makeWorld(width: 24_576, height: 10_240, balance: 100_000_000, speed: .normal)
        for y in Self.quadRows {
            for x in Self.quadColumns { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        }
        func node(_ row: Int, _ column: Int) -> TrackNodeID { .node(row * 6 + column + 1) }
        for row in Self.quadRows.indices {
            for index in 0..<5 { try world.buildTrackEdge(from: node(row, index), to: node(row, index + 1)) }
        }
        let (north, south) = (Self.quadRows[0], Self.quadRows[1])
        try world.buildTrackEdge(from: node(0, 1), to: node(1, 2), curve: .cubic(PlanPoint(x: 7_168, y: north), PlanPoint(x: 7_168, y: south))) // 21
        try world.buildTrackEdge(from: node(1, 2), to: node(0, 3), curve: .cubic(PlanPoint(x: 11_264, y: south), PlanPoint(x: 11_264, y: north))) // 22
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 3_072, y: 8_192)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 19_456, y: 8_192)).id
        for row in Self.quadRows.indices {
            try world.addTrackPlatform(a, on: Self.quadEdge(row, 0), from: 1_024, to: 3_072)
            try world.addTrackPlatform(b, on: Self.quadEdge(row, 4), from: 1_024, to: 3_072)
        }
        try world.createLine(named: "Main", stops: [a, b])
        return world
    }

    private static func quadEdge(_ row: Int, _ index: Int) -> TrackEdgeID { .edge(row * 5 + index + 1) }

    /// The numbers of row `row`'s tracks from A to B.
    private static func quadNumbers(ofRow row: Int) -> [Int] { (0..<5).map { index in row * 5 + index + 1 } }

    /// The leg from A to B (`east`) or back along row `row`, the whole
    /// walk to the platform at its end, for the trains of `lane`.
    private func quadChoice(_ world: GameWorld, row: Int, east: Bool = true, lane: RunLane?) throws -> LineRoutePreference {
        let stop = try XCTUnwrap(world.line(id: Self.main)?.stops[east ? 1 : 0])
        let edge = Self.quadEdge(row, east ? 4 : 0)
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first { platform in platform.edge == edge })
        let walk = (east ? Array(0..<5) : (0..<5).reversed()).map { index in
            TrackTraversal(edge: Self.quadEdge(row, index), direction: east ? .forward : .backward)
        }
        return LineRoutePreference(from: east ? 0 : 1, to: east ? 1 : 0, tracks: walk, platform: platform, lane: lane)
    }

    private func quadPreview(_ world: GameWorld, from: Int = 0, to: Int = 1, lane: RunLane?, choice: RoutePreview.Choice = .current) -> RoutePreview? {
        RoutePreview(.init(line: Self.main, pattern: nil, from: from, to: to, lane: lane, choice: choice), in: world)
    }

    /// Each lane's trains are shown on their own pair, the fast pair the
    /// outer or the inner one, out east and back west.
    func testEachLaneIsShownOnItsOwnTracksOfAFourTrackLine() throws {
        for expressOuter in [true, false] {
            let label = "expressOuter \(expressOuter)"
            var world = try quadWorld()
            let (express, local) = expressOuter ? (0, 1) : (1, 0)
            try world.setLineRoutePreferences(Self.main, to: [
                try quadChoice(world, row: express, lane: .express), try quadChoice(world, row: local, lane: .local),
                try quadChoice(world, row: express, east: false, lane: .express), try quadChoice(world, row: local, east: false, lane: .local),
            ])
            let preferences = world.line(id: Self.main)?.routePreferences

            let fast = try XCTUnwrap(quadPreview(world, lane: .express), label)
            XCTAssertEqual(fast.trackNumbers, Self.quadNumbers(ofRow: express), label)
            XCTAssertTrue(fast.pieces.allSatisfy(\.isForward), label)
            XCTAssertTrue(fast.followsChoice, label)
            XCTAssertEqual(fast.request.lane, .express)
            let slow = try XCTUnwrap(quadPreview(world, lane: .local), label)
            XCTAssertEqual(slow.trackNumbers, Self.quadNumbers(ofRow: local), label)

            // Back west the same way, against the way the edges are built.
            let fastBack = try XCTUnwrap(quadPreview(world, from: 1, to: 0, lane: .express), label)
            XCTAssertEqual(fastBack.trackNumbers, Self.quadNumbers(ofRow: express).reversed(), label)
            XCTAssertTrue(fastBack.pieces.allSatisfy { piece in !piece.isForward }, label)
            XCTAssertEqual(quadPreview(world, from: 1, to: 0, lane: .local)?.trackNumbers, Self.quadNumbers(ofRow: local).reversed(), label)

            XCTAssertEqual(world.line(id: Self.main)?.routePreferences, preferences, "\(label): the previews changed nothing")
        }
    }

    func testTheLanesPreviewSaysWhoseTracksItShows() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [try quadChoice(world, row: 0, lane: .express), try quadChoice(world, row: 1, lane: .local)])
        let fast = try XCTUnwrap(quadPreview(world, lane: .express))
        XCTAssertEqual(fast.laneText(in: .english), "Fast trains' tracks")
        XCTAssertEqual(fast.laneText(in: .traditionalChinese), "快車線")
        XCTAssertEqual(fast.laneText(in: .japanese), "急行線")
        XCTAssertEqual(fast.text(in: .english), "Tracks #1 → #2 → #3 → #4 → #5, stopping on #5", "the path's words as before")
        let slow = try XCTUnwrap(quadPreview(world, lane: .local))
        XCTAssertEqual(slow.laneText(in: .english), "Stopping trains' tracks")
        XCTAssertEqual(slow.laneText(in: .traditionalChinese), "慢車線")
        XCTAssertEqual(slow.laneText(in: .japanese), "緩行線")
        XCTAssertEqual(slow.text(in: .traditionalChinese), "經由軌段 #6 → #7 → #8 → #9 → #10，停在 #10")
        XCTAssertNil(try XCTUnwrap(quadPreview(world, lane: nil)).laneText(in: .english), "no lane, no words for one")
    }

    /// A lane whose leg names nothing for it takes the leg's preference of
    /// no lane, never the other lane's; the trains of no lane take only
    /// that one.
    func testALaneFallsBackToTheLegsPreferenceOfNoLaneAndNeverBorrowsAnotherLanes() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [try quadChoice(world, row: 0, lane: .express), try quadChoice(world, row: 3, lane: nil)])
        XCTAssertEqual(quadPreview(world, lane: .express)?.trackNumbers, Self.quadNumbers(ofRow: 0))
        XCTAssertEqual(quadPreview(world, lane: .local)?.trackNumbers, Self.quadNumbers(ofRow: 3), "not the fast trains' row 0")
        XCTAssertEqual(quadPreview(world, lane: nil)?.trackNumbers, Self.quadNumbers(ofRow: 3), "no lane: only the leg's of no lane")

        try world.setLineRoutePreferences(Self.main, to: [try quadChoice(world, row: 1, lane: .local), try quadChoice(world, row: 2, lane: nil)])
        XCTAssertEqual(quadPreview(world, lane: .local)?.trackNumbers, Self.quadNumbers(ofRow: 1))
        XCTAssertEqual(quadPreview(world, lane: .express)?.trackNumbers, Self.quadNumbers(ofRow: 2), "not the stopping trains' row 1")
    }

    /// A lane's choice replaces only that lane's preference: automatic
    /// drops it (its trains fall back to the leg's of no lane), a walk
    /// takes its place, and the other lane's and the one of no lane stay.
    func testALanesChoiceReplacesOnlyItsOwnPreference() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [
            try quadChoice(world, row: 0, lane: .express), try quadChoice(world, row: 1, lane: .local), try quadChoice(world, row: 3, lane: nil),
        ])
        let preferences = world.line(id: Self.main)?.routePreferences
        XCTAssertEqual(quadPreview(world, lane: .express, choice: .automatic)?.trackNumbers, Self.quadNumbers(ofRow: 3), "back to the leg's of no lane")
        XCTAssertEqual(quadPreview(world, lane: .local, choice: .automatic)?.trackNumbers, Self.quadNumbers(ofRow: 3))

        // A walk of no lane is taken as the lane's own; one of the lane too.
        let inner = try XCTUnwrap(quadPreview(world, lane: .local, choice: .preference(try quadChoice(world, row: 2, lane: nil))))
        XCTAssertEqual(inner.trackNumbers, Self.quadNumbers(ofRow: 2))
        XCTAssertTrue(inner.followsChoice)
        XCTAssertEqual(quadPreview(world, lane: .express, choice: .preference(try quadChoice(world, row: 2, lane: .express)))?.trackNumbers, Self.quadNumbers(ofRow: 2))
        XCTAssertEqual(quadPreview(world, lane: nil, choice: .preference(try quadChoice(world, row: 2, lane: nil)))?.trackNumbers, Self.quadNumbers(ofRow: 2))

        // Another lane's choice fits no other lane's leg.
        XCTAssertNil(quadPreview(world, lane: .local, choice: .preference(try quadChoice(world, row: 0, lane: .express))))
        XCTAssertNil(quadPreview(world, lane: .express, choice: .preference(try quadChoice(world, row: 1, lane: .local))))
        XCTAssertNil(quadPreview(world, lane: nil, choice: .preference(try quadChoice(world, row: 0, lane: .express))))

        XCTAssertEqual(quadPreview(world, lane: .express)?.trackNumbers, Self.quadNumbers(ofRow: 0), "as the line runs it")
        XCTAssertEqual(quadPreview(world, lane: .local)?.trackNumbers, Self.quadNumbers(ofRow: 1))
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences, preferences, "the previews changed nothing")
    }

    /// A lane's walk its trains cannot drive (from row 3, where no
    /// crossover reaches row 0's platform) is shown as what they drive
    /// instead.
    func testALanesChoiceThatDoesNotJoinShowsWhatItsTrainsTakeInstead() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [try quadChoice(world, row: 0, lane: .express), try quadChoice(world, row: 1, lane: .local)])
        let stop = try XCTUnwrap(world.line(id: Self.main)?.stops[1])
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first { platform in platform.edge == Self.quadEdge(0, 4) })
        let broken = LineRoutePreference(from: 0, to: 1, tracks: [
            TrackTraversal(edge: Self.quadEdge(3, 0), direction: .forward), TrackTraversal(edge: Self.quadEdge(0, 4), direction: .forward),
        ], platform: platform, lane: .express)
        let preview = try XCTUnwrap(quadPreview(world, lane: .express, choice: .preference(broken)))
        XCTAssertFalse(preview.followsChoice)
        XCTAssertFalse(preview.trackNumbers.isEmpty)
        let path = preview.trackNumbers.map { number in "#\(number)" }.joined(separator: " → ")
        XCTAssertTrue(preview.text(in: .english).hasPrefix("This choice does not join the track the train comes from; it would take: Tracks \(path)"))
        XCTAssertTrue(preview.text(in: .traditionalChinese).hasPrefix("這個選擇接不上列車來的軌道，列車會改走："))
        XCTAssertEqual(quadPreview(world, lane: .local, choice: .preference(try quadChoice(world, row: 1, lane: .local)))?.followsChoice, true)
    }

    /// Only the line's own service has runs, so lanes: a pattern's leg has
    /// no lane's preview.
    func testAPatternHasNoLanesPreview() throws {
        var world = try quadWorld()
        _ = try world.addLinePattern(Self.main, calling: [0, 1])
        XCTAssertNotNil(RoutePreview(.init(line: Self.main, pattern: 0, from: 0, to: 1), in: world))
        XCTAssertNil(RoutePreview(.init(line: Self.main, pattern: 0, from: 0, to: 1, lane: .express), in: world))
    }

    func testTheSessionPreviewsEachLaneOnItsOwn() throws {
        var world = try quadWorld()
        try world.setLineRoutePreferences(Self.main, to: [try quadChoice(world, row: 0, lane: .express), try quadChoice(world, row: 1, lane: .local)])
        let session = GameSession(world: world)
        session.selectLine(Self.main)
        session.previewRoute(from: 0, to: 1, pattern: nil, lane: .express)
        XCTAssertEqual(session.routePreview?.trackNumbers, Self.quadNumbers(ofRow: 0))
        XCTAssertTrue(session.isPreviewingRoute(from: 0, to: 1, pattern: nil, lane: .express))
        XCTAssertFalse(session.isPreviewingRoute(from: 0, to: 1, pattern: nil, lane: .local))
        XCTAssertFalse(session.isPreviewingRoute(from: 0, to: 1, pattern: nil), "the trains of no lane are another preview")

        session.endRoutePreview(from: 0, to: 1, pattern: nil, lane: .local)
        session.endRoutePreview(from: 0, to: 1, pattern: nil)
        XCTAssertNotNil(session.routePreview, "another lane's end leaves it")

        session.previewRoute(from: 0, to: 1, pattern: nil, lane: .local)
        XCTAssertEqual(session.routePreview?.trackNumbers, Self.quadNumbers(ofRow: 1))
        XCTAssertEqual(session.routePreviewRequest, .init(line: Self.main, pattern: nil, from: 0, to: 1, lane: .local))
        session.previewRoute(from: 0, to: 1, pattern: nil, lane: .local, choice: .preference(try quadChoice(world, row: 3, lane: nil)))
        XCTAssertEqual(session.routePreview?.trackNumbers, Self.quadNumbers(ofRow: 3))
        XCTAssertEqual(session.routePreview?.laneText(in: .english), "Stopping trains' tracks")
        XCTAssertEqual(session.world.line(id: Self.main)?.routePreferences, world.line(id: Self.main)?.routePreferences, "the preview changed nothing")

        session.endRoutePreview(from: 0, to: 1, pattern: nil, lane: .local)
        XCTAssertNil(session.routePreview)
    }

    func testMarksAlongAPolyline() {
        let straight = [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 100, y: 0)]
        let marks = PolylineMarks.marks(along: straight, spacing: 40)
        XCTAssertEqual(marks.map(\.point), [ScreenPoint(x: 25, y: 0), ScreenPoint(x: 75, y: 0)])
        XCTAssertTrue(marks.allSatisfy { $0.angle == 0 })
        XCTAssertEqual(PolylineMarks.marks(along: straight, spacing: 400).map(\.point), [ScreenPoint(x: 50, y: 0)], "a short line has one")
        XCTAssertEqual(PolylineMarks.marks(along: straight, spacing: 1, limit: 3).count, 3)
        XCTAssertEqual(PolylineMarks.marks(along: [ScreenPoint(x: 5, y: 5)], spacing: 10), [])

        // Round a corner: down the screen after the first 10 points.
        let corner = [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 10, y: 0), ScreenPoint(x: 10, y: 30)]
        let middle = try? XCTUnwrap(PolylineMarks.middle(of: corner))
        XCTAssertEqual(middle?.point, ScreenPoint(x: 10, y: 10))
        XCTAssertEqual(middle?.angle ?? 0, Double.pi / 2, accuracy: 1e-9)

        // Left of a mark pointing right is up the screen.
        let left = PolylineMarks.shifted(PolylineMarks.Mark(point: ScreenPoint(x: 0, y: 0), angle: 0), by: 5)
        XCTAssertEqual(left.point.x, 0, accuracy: 1e-9)
        XCTAssertEqual(left.point.y, -5, accuracy: 1e-9)
    }

    func testTheHelpGuideSaysWhereTheNumbersAre() throws {
        let entry = try XCTUnwrap(HelpGuide.entries.first { $0.id == "trackNumbers" })
        XCTAssertTrue(HelpGuide.entries(matching: "股道").contains(entry))
        XCTAssertTrue(HelpGuide.entries(matching: "track number").contains(entry))
        XCTAssertTrue(entry.answer(in: .traditionalChinese).contains("軌段 #7"))
    }
}
