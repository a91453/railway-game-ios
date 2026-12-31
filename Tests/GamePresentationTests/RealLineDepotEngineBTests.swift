import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1850 (the real depot engine for Tokyo's maps, part B):
/// - a depot's second real lead (`RealLineDepotTrace.SecondaryLead`) laid as
///   track off its own turnout (`RealLineDepotLayout.SecondTurnout`), so a
///   train from either way along a double track runs straight in and out;
/// - a ring with more than one depot (`RealLineLaying.ringOffer`), its seam
///   clear of each and its trains standing in the nearest;
/// - a depot's leads laid clear of the company's other tracks
///   (`RealLineDepotLayout.OtherTracks`).
/// All on made-up track on flat ground; the real depots are checked by
/// `RealDepotWaveE2Tests`, `RealDepotOSMAlignmentTests` and the census.
@MainActor
final class RealLineDepotEngineBTests: XCTestCase {
    private typealias Trace = RealLineDepotTrace
    private typealias Laid = (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)
    private static let metre = RealLineAcquisition.metre

    // MARK: - A made-up line with a depot between its stations

    private static let origin = WorldVector(x: 500 * metre, y: 1_800 * metre)
    /// Where a point `x` metres along the line and `off` metres to the
    /// second track's side of it is.
    private static func at(_ x: Double, _ off: Double) -> WorldVector {
        path.point(at: x * metre) - path.tangent(at: x * metre).normal * (off * metre)
    }
    private static let path = WorldPath([origin, WorldVector(x: origin.x + 6_800 * metre, y: origin.y)])
    private static let stations = [400.0, 2_400, 4_600, 6_400]
    private static let platform = Int64(80 * metre)

    /// A depot whose two leads leave the line 3,000 and 4,000 m along it,
    /// each way, and meet in one track down to three sidings away from the
    /// line: a triangle, as a depot between two stations has. Its nodes in
    /// metres along the line and off it, as `node` puts them on the map.
    private static func triangle(second: Bool, _ node: (Double, Double) -> Trace.Node) -> (trace: Trace, points: [(Double, Double)]) {
        let lead = [(3_000.0, 5.0), (3_120, 14), (3_240, 40), (3_340, 95), (3_420, 170), (3_460, 260), (3_470, 340), (3_470, 420)]
        let sidings = [
            [(3_470.0, 480.0), (3_470, 620), (3_470, 760)],
            [(3_478, 480), (3_482, 520), (3_482, 620), (3_482, 760)],
            [(3_462, 480), (3_458, 520), (3_458, 620), (3_458, 760)],
        ]
        var points = lead, berths: [Trace.Berth] = []
        for (number, siding) in sidings.enumerated() {
            berths.append(Trace.Berth(way: Int64(100 + number), nodes: Array(lead.indices) + Array(points.count..<(points.count + siding.count))))
            points += siding
        }
        var trace = Trace(root: 1, nodes: points.map(node), berths: berths)
        if second {
            let other = [(4_000.0, 5.0), (3_880, 14), (3_760, 40), (3_640, 95), (3_540, 170), (3_490, 260), (3_472, 320), (3_470, 340)]
            trace = trace.with(secondLead: .init(root: 2, nodes: other.map(node), joinsWay: 100))
            points += other
        }
        return (trace, points)
    }

    private static func triangle(second: Bool) -> (trace: Trace, real: [WorldVector]) {
        let yard = triangle(second: second) { _, _ in .init(0, 0, .surface) }
        return (yard.trace, yard.points.map { at($0.0, $0.1) })
    }

    /// A depot beside the line whose first siding runs through: its far end
    /// back out onto the line.
    private static func through() -> (trace: Trace, real: [WorldVector]) {
        let points = [(3_000.0, 5.0), (3_120, 14), (3_240, 34), (3_320, 40), (3_620, 40), (3_340, 47), (3_380, 48), (3_620, 48)]
        let second = [(3_960.0, 5.0), (3_840, 14), (3_720, 34), (3_620, 40)]
        let trace = Trace(
            root: 1, nodes: points.map { _ in .init(0, 0, .surface) },
            berths: [.init(way: 100, nodes: [0, 1, 2, 3, 4]), .init(way: 101, nodes: [0, 1, 2, 3, 5, 6, 7])]
        ).with(secondLead: .init(root: 2, nodes: second.map { _ in .init(0, 0, .surface) }, joinsWay: 100))
        return (trace, (points + second).map { at($0.0, $0.1) })
    }

    private static let site = RealLineDepotSite(
        line: "test:B", english: "Engine B Depot", chinese: "引擎乙測試機廠", junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: 3, beyond: nil, compact: true
    )

    private struct Line {
        let pieces: [RealLineAcquisition.Piece]
        let depot: RealLineAcquisition.Depot
        /// The pieces of the depot's berths and, past them, its second
        /// lead's and that lead's crossover's.
        let firstDepotPiece: Int
        let turnout: RealLineDepotLayout.SecondTurnout?
        let zones: [ClosedRange<Double>]
    }

    /// The double track from one end to the other, both tracks at each
    /// station, a scissors crossover inside each end, and the depot.
    private static func line(_ yard: (trace: Trace, real: [WorldVector]), others: RealLineDepotLayout.OtherTracks? = nil) throws -> Line {
        let gap = RealLineDepotLayout.gap, ramp = HighSpeedDemo.rampLength, half = Double(platform) / 2
        let zones = stations.map { ($0 * metre - half)...($0 * metre + half) }
        let j = 3_000 * metre
        let turnout = RealLineDepotLayout.secondTurnout(
            of: yard.trace, real: yard.real, along: path, first: (j, false), ramp: ramp, stations: zones, isDouble: { _ in true },
            isClear: { reach in !zones.contains { $0.overlaps(reach) } }
        )
        let marks = [j - gap - ramp, j - gap, j, j + gap, j + gap + ramp]
        let ends = [600.0, 700, 6_100, 6_200].map { $0 * metre }
        let main = RealWorldDemo.TrackPlan(path, forced: [0, path.length] + marks + ends + (turnout?.marks ?? []), avoiding: zones)
        let offset = -HighSpeedDemo.trackOffset
        let second = RealWorldDemo.TrackPlan(beside: main, at: Array(main.nodes.indices), offsets: main.nodes.map { _ in offset }, following: true)
        func node(_ along: Double) throws -> Int { try XCTUnwrap(main.distances.firstIndex { abs($0 - along) < 1 }) }
        func piece(_ plan: RealWorldDemo.TrackPlan, start: RealLineAcquisition.NodeAt? = nil, end: RealLineAcquisition.NodeAt? = nil) -> RealLineAcquisition.Piece {
            RealLineAcquisition.Piece(
                nodes: plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) },
                start: start, end: end, curves: plan.curves, distances: plan.distances, structure: .surface, together: true, ground: []
            )
        }
        var pieces = [piece(main), piece(second)]
        func crossover(from low: Double, to high: Double, ontoSecond: Bool) throws {
            let a = try node(low), b = try node(high)
            pieces.append(piece(
                RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: ontoSecond ? [0, offset] : [offset, 0]),
                start: .init(piece: ontoSecond ? 0 : 1, node: a), end: .init(piece: ontoSecond ? 1 : 0, node: b)
            ))
        }
        // Trains turn back at each end over one crossover; either side of
        // the first lead's turnout stand a depot's two.
        try crossover(from: ends[0], to: ends[1], ontoSecond: false)
        try crossover(from: ends[2], to: ends[3], ontoSecond: true)
        try crossover(from: marks[0], to: marks[1], ontoSecond: true)
        try crossover(from: marks[3], to: marks[4], ontoSecond: false)
        func lineNode(_ along: Double, _ onFirst: Bool) -> RealLineDepotLayout.LineNode? {
            guard let index = try? node(along) else { return nil }
            let plan = onFirst ? main : second
            return (.init(piece: onFirst ? 0 : 1, node: index), WorldVector(plan.nodes[index].point), plan.heights[index], plan.nodes[index].direction.unit)
        }
        let first = pieces.count
        let laid = try XCTUnwrap(RealLineDepotLayout.lay(
            site, traced: yard.trace, real: yard.real, along: path, at: j, from: try XCTUnwrap(lineNode(j, false)), lineHeight: { _ in 0 }, grade: 0.025,
            first: first, length: platform, second: turnout?.track(lineNode), others: others, ground: { _ in 0 }, in: .english
        ))
        return Line(pieces: pieces + laid.pieces, depot: laid.depot, firstDepotPiece: first, turnout: turnout, zones: zones)
    }

    /// A run from one station to another, 200 s apart, from `start`.
    private static func run(_ from: Int, _ to: Int, at start: Int64) -> LineRun {
        let steps = Int64(abs(to - from))
        return LineRun(from: from, to: to, times: (0...steps).map { step in
            let arrival = start + step * 240
            return LineRunTime(arrival: arrival, departure: step == 0 || step == steps ? arrival : arrival + 40)
        })
    }

    /// The line built in an empty world, its trains in the depot and its
    /// `runs` by the stations up the line.
    private static func built(_ line: Line, runs: [LineRun] = [run(0, 3, at: 21_600), run(3, 0, at: 21_600)], trains: Int = 3) throws -> GameWorld {
        var world = try RealLineQuadTrackTests.emptyWorld(keepLeft: false)
        let acquisition = RealLineAcquisition(
            realLine: "test:B", pieces: line.pieces,
            stops: stations.enumerated().map { index, along in
                .init(name: ["A", "B", "C", "D"][index], at: path.point(at: along * metre).plan, existing: nil, demand: StationDemand(kind: .residential, dailyTrips: 0))
            },
            platforms: line.zones.enumerated().flatMap { stop, zone in
                [0, 1].map { .init(stop: stop, at: .init(piece: $0, distance: zone.lowerBound), length: platform) }
            },
            lineName: "Engine B", color: nil, runs: runs,
            trains: line.depot.platforms.prefix(trains).enumerated().map { .init(name: "Train \($0.offset + 1)", at: $0.element, forward: true) },
            cars: 4, dailyRiders: 0, tiles: nil, depot: line.depot
        )
        _ = try RealLineQuadTrackTests.laying(in: world).build(acquisition, in: &world)
        return world
    }

    /// The node of `world` at `node` of piece `piece`.
    private func node(_ line: Line, _ piece: Int, _ node: Int, in world: GameWorld) throws -> TrackNodeID {
        let position = line.pieces[piece].nodes[node]
        return try XCTUnwrap(world.network.nodes.first { $0.position == position }?.id)
    }

    /// The end of the line's track `track` (0 the first, 1 the second),
    /// down the line or up it.
    private func end(_ line: Line, track: Int, up: Bool, in world: GameWorld) throws -> TrackNodeID {
        try node(line, track, up ? line.pieces[track].nodes.count - 1 : 0, in: world)
    }

    private func berths(_ world: GameWorld) throws -> [TrackPlatform] {
        world.network.platforms(of: try XCTUnwrap(world.stations.first(where: \.isDepot)).id)
    }

    // MARK: - T1: the second lead

    /// Off the second track 1 km up the line, the other way, with a
    /// crossover past it: laid as one more piece from a node of that track
    /// to a node of the depot's lead.
    func testTheSecondLeadIsLaidAsTrack() throws {
        let line = try Self.line(Self.triangle(second: true)), metre = Self.metre
        let turnout = try XCTUnwrap(line.turnout)
        XCTAssertEqual(turnout.along / metre, 4_000, accuracy: 1)
        XCTAssertEqual(turnout.way, -1)
        XCTAssertFalse(turnout.onFirst)
        let crossover = try XCTUnwrap(turnout.crossover)
        XCTAssertGreaterThan(crossover.near, turnout.along)
        XCTAssertGreaterThan(crossover.far, crossover.near)

        XCTAssertEqual(line.depot.platforms.count, 3)
        XCTAssertEqual(line.pieces.count - line.firstDepotPiece, 5, "three berths, the second lead and its crossover")
        let lead = line.pieces[line.firstDepotPiece + 3], over = line.pieces[line.firstDepotPiece + 4]
        XCTAssertEqual(lead.start?.piece, 1)
        XCTAssertEqual(lead.nodes.first, lead.start.map { line.pieces[$0.piece].nodes[$0.node] })
        XCTAssertEqual(lead.end?.piece, line.firstDepotPiece)
        XCTAssertEqual(lead.nodes.last, lead.end.map { line.pieces[$0.piece].nodes[$0.node] })
        XCTAssertEqual([over.start?.piece, over.end?.piece], [1, 0])
        // Along the real one: no node of it more than a metre off.
        let real = Self.triangle(second: true), way = WorldPath(real.trace.secondLeadNodes.map { real.real[$0] })
        for node in lead.nodes.dropFirst() {
            XCTAssertLessThan(way.nearest(WorldVector(node.plan)).away / metre, 8)
        }
        for node in lead.nodes.dropFirst().dropLast() where WorldVector(node.plan).y != Self.origin.y {
            let away = way.nearest(WorldVector(node.plan)).away / metre
            XCTAssertLessThan(away, 6.1, "beside the line it keeps 6 m off")
        }
    }

    /// Without a second lead declared, and without a turnout for it, the
    /// depot is what it was, to the last unit.
    func testADepotWithOneLeadIsLaidAsBefore() throws {
        let one = Self.triangle(second: false), two = Self.triangle(second: true)
        XCTAssertNil(RealLineDepotLayout.secondTurnout(
            of: one.trace, real: one.real, along: Self.path, first: (3_000 * Self.metre, false), ramp: HighSpeedDemo.rampLength,
            stations: [], isDouble: { _ in true }, isClear: { _ in true }
        ))
        func lay(_ yard: (trace: Trace, real: [WorldVector]), others: RealLineDepotLayout.OtherTracks?) throws -> Laid {
            try XCTUnwrap(RealLineDepotLayout.lay(
                Self.site, traced: yard.trace, real: yard.real, along: Self.path, at: 3_000 * Self.metre,
                from: (.init(piece: 1, node: 4), Self.at(3_000, 5), 0, Self.path.tangent(at: 0)), lineHeight: { _ in 0 }, grade: 0.025, first: 2,
                length: Self.platform, others: others, ground: { _ in 0 }, in: .english
            ))
        }
        let plain = try lay(one, others: nil)
        XCTAssertEqual(plain.pieces.count, 3)
        // Checked, not laid, where the caller gives it no turnout.
        XCTAssertEqual(try lay(two, others: nil).pieces, plain.pieces)
        // With nothing of the company's near, or with a track crossed clear.
        let world = try RealLineQuadTrackTests.emptyWorld()
        XCTAssertEqual(try lay(one, others: .init(of: world.network, round: one.real)).pieces, plain.pieces)
    }

    /// No room for its turnout or its crossover: the depot keeps its first.
    func testASecondLeadWithNoRoomIsLeftOut() throws {
        let yard = Self.triangle(second: true)
        func turnout(_ blocked: ClosedRange<Double>) -> RealLineDepotLayout.SecondTurnout? {
            RealLineDepotLayout.secondTurnout(
                of: yard.trace, real: yard.real, along: Self.path, first: (3_000 * Self.metre, false), ramp: HighSpeedDemo.rampLength,
                stations: [], isDouble: { _ in true }, isClear: { !$0.overlaps(blocked) }
            )
        }
        XCTAssertNil(turnout((3_990 * Self.metre)...(4_010 * Self.metre)))
        XCTAssertNil(turnout((4_100 * Self.metre)...(4_120 * Self.metre)))
        XCTAssertNotNil(turnout((3_300 * Self.metre)...(3_500 * Self.metre)))
        // On a single track no crossover, off the one track.
        let single = RealLineDepotLayout.secondTurnout(
            of: yard.trace, real: yard.real, along: Self.path, first: (3_000 * Self.metre, true), ramp: HighSpeedDemo.rampLength,
            stations: [], isDouble: { _ in false }, isClear: { _ in true }
        )
        XCTAssertEqual(single?.onFirst, true)
        XCTAssertNil(single?.crossover)
    }

    /// Two leads off the line the same way: with a station between them the
    /// second is left out (a service stood aside in the yard over it would
    /// come back to that station facing the wrong way), without one it is
    /// laid, with its crossover; and leads the two ways round a station are.
    func testASecondLeadTheSameWayPastAStationIsLeftOut() {
        let first = [(3_000.0, 5.0), (3_120, 14), (3_240, 34), (3_400, 60), (3_600, 60)]
        let second = [(2_600.0, 5.0), (2_720, 14), (2_840, 34), (3_000, 52), (3_200, 60), (3_400, 60)]
        let trace = Trace(root: 1, nodes: first.map { _ in .init(0, 0, .surface) }, berths: [.init(way: 100, nodes: [0, 1, 2, 3, 4])])
            .with(secondLead: .init(root: 2, nodes: second.map { _ in .init(0, 0, .surface) }, joinsWay: 100))
        func turnout(_ yard: (trace: Trace, real: [WorldVector]), _ station: ClosedRange<Double>) -> RealLineDepotLayout.SecondTurnout? {
            RealLineDepotLayout.secondTurnout(
                of: yard.trace, real: yard.real, along: Self.path, first: (3_000 * Self.metre, false), ramp: HighSpeedDemo.rampLength,
                stations: [(station.lowerBound * Self.metre)...(station.upperBound * Self.metre)], isDouble: { _ in true }, isClear: { _ in true }
            )
        }
        let sameWay = (trace: trace, real: (first + second).map { Self.at($0.0, $0.1) })
        XCTAssertNil(turnout(sameWay, 2_700...2_900))
        XCTAssertNotNil(turnout(sameWay, 1_700...1_900)?.crossover)
        XCTAssertNotNil(turnout(Self.triangle(second: true), 3_300...3_500))
    }

    /// From every berth straight out either way onto that way's own track,
    /// and from either way straight into every berth, never turning back.
    /// With one lead only, one of the two ways.
    func testATrainRunsStraightInAndOutEitherWay() throws {
        for (second, ways) in [(true, 2), (false, 1)] {
            let line = try Self.line(Self.triangle(second: second)), world = try Self.built(line)
            // Trains keep right: up the line on the first track.
            let out = [try end(line, track: 1, up: false, in: world), try end(line, track: 0, up: true, in: world)]
            for berth in try berths(world) {
                let edge = try XCTUnwrap(world.network.edge(berth.edge))
                let toward = TrackTraversal(edge: berth.edge, direction: .backward)
                let found = out.filter { world.route(from: .onEdge(toward, offset: edge.length - berth.start), to: $0) != nil }
                XCTAssertEqual(found.count, ways, "out of berth on edge \(berth.edge), second lead \(second)")
                let inward = try [(0, false), (1, true)].filter { track, up in
                    let from = try end(line, track: track, up: up, in: world)
                    let first = try XCTUnwrap(world.network.edges.first { $0.from == from || $0.to == from })
                    let start = TrackTraversal(edge: first.id, direction: first.from == from ? .forward : .backward)
                    return world.route(from: .onEdge(start, offset: 0), to: edge.to) != nil
                }
                XCTAssertEqual(inward.count, ways, "into berth on edge \(berth.edge), second lead \(second)")
            }
        }
    }

    /// A second lead that joins the far end of a siding: a train there goes
    /// out either end.
    func testASecondLeadAtASidingsFarEndMakesItRunThrough() throws {
        let line = try Self.line(Self.through()), world = try Self.built(line, trains: 1)
        let lead = line.pieces[line.firstDepotPiece + 2], through = line.pieces[line.firstDepotPiece]
        XCTAssertEqual(lead.end, RealLineAcquisition.NodeAt(piece: line.firstDepotPiece, node: through.nodes.count - 1))
        let berth = try XCTUnwrap(try berths(world).first { $0.edge == TrackEdgeID.edge(
            line.pieces.prefix(line.firstDepotPiece + 1).reduce(0) { $0 + $1.curves.count }
        ) })
        let up = try end(line, track: 0, up: true, in: world), down = try end(line, track: 1, up: false, in: world)
        func reaches(_ direction: TrackEdgeDirection, _ node: TrackNodeID) -> Bool {
            world.route(from: .onEdge(.init(edge: berth.edge, direction: direction), offset: 0), to: node) != nil
        }
        XCTAssertTrue(reaches(.forward, up), "out over the second lead, up the line")
        XCTAssertTrue(reaches(.backward, down), "and back over the first, down it")
    }

    /// A morning's trains out of the depot both ways at once, and back in
    /// at night both ways, with traffic control: every run goes, none is
    /// ever deadlocked, and all are in the depot after the day's last.
    func testTrainsGoInAndOutBothWaysWithoutADeadlock() throws {
        // Up from B to D and down from C to A, over and over through the
        // morning, then nothing.
        let run = Self.run
        let hour: Int64 = 3_600
        let runs = (0..<5).flatMap { turn -> [LineRun] in
            let at = 6 * hour + Int64(turn) * hour
            return [run(1, 3, at), run(2, 0, at + 60), run(3, 0, at + 1_000), run(0, 3, at + 1_000)]
        }
        let line = try Self.line(Self.triangle(second: true))
        var world = try Self.built(line, runs: runs)
        let depot = try XCTUnwrap(world.stations.first(where: \.isDepot)).id
        let service = try XCTUnwrap(world.lines.first)
        let count = line.pieces.prefix(line.firstDepotPiece + 3).reduce(0) { $0 + $1.curves.count }
        let second = Set((1...line.pieces[line.firstDepotPiece + 3].curves.count).map { TrackEdgeID.edge(count + $0) })
        var overSecond = 0
        world.setSpeed(.x1)
        for minute in 0..<(28 * 60) {
            for _ in 0..<6 {
                try world.advance(ticks: 100)
                overSecond += world.trains.count {
                    if case .onEdge(let at, _)? = $0.position { return second.contains(at.edge) }
                    return false
                }
            }
            XCTAssertEqual(world.deadlockedTrains(), [], "minute \(minute)")
        }
        XCTAssertGreaterThan(overSecond, 0, "trains run over the second lead")
        let missed = try XCTUnwrap(world.line(id: service.id)).runDays.filter { $0 == nil }
        XCTAssertEqual(missed.count, 0, "runs never sent")
        XCTAssertEqual(world.trains.count { world.stationsStoppedAt(by: $0.id).contains(depot) }, 3, "all in for the night")
    }

    // MARK: - T3: the company's other tracks

    /// A world with one straight track `height` metres up across the first
    /// lead, 3,400 m along.
    private static func crossed(at height: Double) throws -> GameWorld {
        var world = try RealLineQuadTrackTests.emptyWorld()
        let z = Int64((height * metre).rounded()), a = at(3_180, 230).plan, b = at(3_700, 230).plan
        let from = try world.buildTrackNode(at: .init(x: a.x, y: a.y, z: z)), to = try world.buildTrackNode(at: .init(x: b.x, y: b.y, z: z))
        try world.buildTrackEdge(from: from, to: to, curve: .straight, structure: .automatic)
        return world
    }

    private static func lay(over world: GameWorld?, grade: Double = 0.03, besides: Set<TrackEdgeID> = []) -> Laid? {
        let yard = triangle(second: false)
        return RealLineDepotLayout.lay(
            site, traced: yard.trace, real: yard.real, along: path, at: 3_000 * metre, from: (.init(piece: 1, node: 4), at(3_000, 5), 0, path.tangent(at: 0)),
            lineHeight: { _ in 0 }, grade: grade, first: 2, length: platform,
            others: world.map { .init(of: $0.network, round: yard.real, besides: besides) }, ground: { _ in 0 }, in: .english
        )
    }

    private static func fouls(_ laid: Laid, _ world: GameWorld) -> Int {
        RealLineDepotLayout.OtherTracks(of: world.network, round: triangle(second: false).real).fouls(of: laid.pieces).count
    }

    /// Eight metres over the lead or more, it is laid as without the track;
    /// nearer, it is laid clear under it; where it cannot get down there
    /// and back at its grade, the depot is refused.
    func testALeadKeepsEightMetresFromAnotherLinesTrack() throws {
        let plain = try XCTUnwrap(Self.lay(over: nil))
        for height in [8.0, 9.5, 14] {
            let world = try Self.crossed(at: height)
            XCTAssertEqual(try XCTUnwrap(Self.lay(over: world)).pieces, plain.pieces, "\(height) m up: clear as it is")
        }
        for height in [7.9, 7, 6] {
            let world = try Self.crossed(at: height)
            XCTAssertEqual(Self.fouls(plain, world), 1, "\(height) m up")
            let laid = try XCTUnwrap(Self.lay(over: world), "\(height) m up")
            XCTAssertEqual(Self.fouls(laid, world), 0, "\(height) m up")
            XCTAssertNotEqual(laid.pieces, plain.pieces)
            let lowest = try XCTUnwrap(laid.pieces[0].nodes.map(\.z).min())
            XCTAssertLessThanOrEqual(Double(lowest) / Self.metre, height - 8, "under it by the clearance")
            XCTAssertEqual(laid.pieces[1].nodes.map(\.z), plain.pieces[1].nodes.map(\.z), "the yard where it was")
        }
        // On the level, 8 m either way is more than it can climb there and back.
        XCTAssertNil(Self.lay(over: try Self.crossed(at: 0)), "a crossing on the level is refused")
        XCTAssertNil(Self.lay(over: try Self.crossed(at: 6), grade: 0.004), "and one its grade cannot clear")
        // The line's own track, left there when it was removed, is taken up.
        let own = try Self.crossed(at: 0)
        XCTAssertEqual(try XCTUnwrap(Self.lay(over: own, besides: Set(own.network.edges.map(\.id)))).pieces, plain.pieces)
    }

    /// The other way round, the depot bought first: GameCore keeps a track
    /// laid after it to the same clearance.
    func testATrackLaidAfterTheDepotKeepsTheSameClearance() throws {
        let line = try Self.line(Self.triangle(second: false))
        for (height, clear) in [(7.9, false), (8.0, true)] {
            var world = try Self.built(line)
            let z = Int64((height * Self.metre).rounded()), a = Self.at(3_180, 230).plan, b = Self.at(3_700, 230).plan
            let from = try world.buildTrackNode(at: .init(x: a.x, y: a.y, z: z)), to = try world.buildTrackNode(at: .init(x: b.x, y: b.y, z: z))
            do throws(GameError) {
                try world.buildTrackEdge(from: from, to: to, curve: .straight, structure: .automatic)
                XCTAssertTrue(clear, "\(height) m up is refused")
            } catch {
                guard case .trackConflict = error else { return XCTFail("\(error)") }
                XCTAssertFalse(clear, "\(height) m up is built")
            }
        }
    }

    // MARK: - T2: a ring with more than one depot

    /// The six stations of a made-up ring 1,200 m in radius, by how far
    /// round it each stands (degrees), and the longest stretch between two
    /// first (A to B), then C to D, then E to F.
    private static let ringStations: [(name: String, degrees: Double)] = [("A", 0), ("B", 70), ("C", 120), ("D", 185), ("E", 243), ("F", 303)]
    private static let ringRadius = 1_200.0

    private static func ringWorld() throws -> (world: GameWorld, frame: RealWorldFrame) {
        let anchor = try XCTUnwrap(GeoAnchor(latitude: 226_000_000, longitude: 1_203_000_000))
        let world = GameWorld.newGame(anchor: anchor, bounds: try WorldBounds(width: 1 << 20, height: 1 << 20), balance: Money(100_000_000_000))
        return (world, try XCTUnwrap(RealWorldFrame(world: world)))
    }

    /// Where a point `out` metres outside the ring is, `past` metres along
    /// it from `degrees`.
    private static func round(_ degrees: Double, past: Double = 0, out: Double = 0, in frame: RealWorldFrame) -> (latitude: Double, longitude: Double) {
        let angle = degrees * .pi / 180 + past / ringRadius, radius = ringRadius + out
        let at = frame.worldPosition(east: radius * cos(angle), south: radius * sin(angle))
        let place = frame.coordinate(worldX: at.x, worldY: at.y)
        return (place.latitude, place.longitude)
    }

    /// The ring's drawing and stations as the site's files have them, and
    /// its trains: one each way round past each depot, from the station it comes to
    /// first, every half hour of the morning (as the Kaohsiung Light Rail's), `overnight` standing at each station overnight.
    private static func ring(in frame: RealWorldFrame, overnight: [String: Int]) throws -> (line: RealBranchLine, railways: RealRailways, runs: RealLineRuns, points: [WorldVector]) {
        func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value) }
        let names = ringStations.map(\.name)
        func pair(_ degrees: Double) -> [Double] {
            let at = round(degrees, in: frame)
            return [at.longitude, at.latitude]
        }
        let drawing = stride(from: 0.0, through: 360, by: 1).map { pair($0 == 360 ? 0 : $0) }
        var trains: [[String: Any]] = []
        func train(_ first: Int, _ step: Int, at start: Int) {
            let calls: [[Any]] = (0...names.count).map { call in
                let arrival = start + call * 210
                return [names[(first + step * call + 2 * names.count) % names.count], arrival, call == 0 || call == names.count ? arrival : arrival + 30]
            }
            trains.append(["train": "\(trains.count + 1)", "way": step > 0 ? "inner" : "outer", "calls": calls, "days": Array(0..<7)])
        }
        for turn in 0..<8 {
            for (first, step) in [(1, 1), (0, -1), (3, 1), (2, -1)] { train(first, step, at: 6 * 3_600 + turn * 1_800) }
        }
        let runs = try XCTUnwrap(try RealLineRuns.metroLines(data: json(["lines": [[
            "id": "krtc:C", "stops": names, "loop": true, "overnight": overnight,
            "tracks": Dictionary(uniqueKeysWithValues: names.map { ($0, 2) }), "runs": trains,
        ] as [String: Any]]]))["krtc:C"])
        let railways = try RealRailways(
            lines: json(["features": [["properties": ["sys": "krtc", "name": "Ring", "sortKey": 1, "lineKey": "krtc|C"], "geometry": ["coordinates": drawing]]]]),
            stations: json(["features": ringStations.map { station in
                ["properties": ["sys": "krtc", "name": station.name, "lineKey": "krtc|C"], "geometry": ["coordinates": pair(station.degrees)]] as [String: Any]
            }]),
            names: json(["systems": [String: Any]()]), metroRuns: ["krtc:C": runs]
        )
        let points = ringStations.map { station in
            let at = round(station.degrees, in: frame)
            return WorldVector(frame.worldPosition(latitude: at.latitude, longitude: at.longitude))
        }
        return (RealBranchLine(network: "C", english: "Ring", chinese: "環線", stops: names, system: "krtc", ring: true), railways, runs, points)
    }

    /// The depot above beside the ring, its yard at `degrees` round it,
    /// outside it or inside, its first lead leaving the ring 470 m short of
    /// there and, with `second`, its second 530 m past it.
    private static func ringDepot(_ name: String, at degrees: Double, inside: Bool = false, second: Bool = false, in frame: RealWorldFrame) -> RealLineDepotSite {
        let trace = triangle(second: second) { along, off in
            // As far apart as beside a straight line, on the curve.
            let out = inside ? -off : off, past = (along - 3_470) * ringRadius / (ringRadius + out)
            let at = round(degrees, past: past, out: out, in: frame)
            return .init(at.latitude, at.longitude, .surface)
        }.trace
        return RealLineDepotSite(
            line: "krtc:C", english: "\(name) Depot", chinese: "\(name)機廠", junction: (trace.nodes[0].latitude, trace.nodes[0].longitude), yard: trace.yard,
            sidings: 3, beyond: nil, compact: true, traced: trace
        )
    }

    private static func ringOffer(
        _ depots: [RealLineDepotSite], overnight: [String: Int] = ["A": 1, "B": 1, "C": 1, "D": 1], in world: GameWorld, frame: RealWorldFrame
    ) throws -> RealLineOffer {
        let ring = try ring(in: frame, overnight: overnight)
        let laying = RealLineLaying(
            world: world, railways: ring.railways, traces: nil, language: .traditionalChinese, population: nil, places: nil, water: nil, coverage: nil, heights: nil
        )
        return laying.ringOffer(for: ring.line, runs: ring.runs, points: ring.points, raising: .none, depot: true, depots: depots, railways: ring.railways, frame: frame).offer
    }

    /// How far round the ring `point` is, in degrees.
    private static func degrees(of point: PlanPoint, in frame: RealWorldFrame) -> Double {
        let away = frame.metresFromAnchor(worldX: Double(point.x), worldY: Double(point.y))
        let degrees = atan2(away.south, away.east) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// The seam goes to the longest stretch between two stations with none
    /// of the ring's depots nor their turnouts in it, whichever is first.
    func testARingsSeamKeepsClearOfEveryDepot() throws {
        let (world, frame) = try Self.ringWorld()
        func seam(_ depots: [RealLineDepotSite]) throws -> Double {
            let offer = try Self.ringOffer(depots, overnight: ["A": 1, "D": 1], in: world, frame: frame)
            let bought = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
            XCTAssertEqual(1 + (bought.moreDepots?.count ?? 0), depots.count)
            let ends = bought.pieces[2].nodes
            return Self.degrees(of: try XCTUnwrap(ends.first).plan, in: frame)
        }
        let first = Self.ringDepot("甲", at: 35, second: true, in: frame), second = Self.ringDepot("乙", at: 152, in: frame)
        XCTAssertEqual(try seam([first]), 152.5, accuracy: 3, "C to D, the next longest")
        for depots in [[first, second], [second, first]] {
            XCTAssertEqual(try seam(depots), 273, accuracy: 3, "E to F, the longest left")
        }
        XCTAssertEqual(try seam([first, second, Self.ringDepot("丙", at: 273, in: frame)]), 214, accuracy: 3, "D to E")
    }

    /// Both depots laid and joined to the ring, on either side of it, each
    /// train in the one nearest where it stands overnight; a day round both
    /// ways with no deadlock and no run left out, every train back for the
    /// night in the depot it ends the day by, and out again next morning.
    func testARingWithTwoDepotsRunsFromBoth() throws {
        for inside in [false, true] {
            let (empty, frame) = try Self.ringWorld()
            let depots = [Self.ringDepot("甲", at: 35, second: true, in: frame), Self.ringDepot("乙", at: 152, inside: inside, second: true, in: frame)]
            let offer = try Self.ringOffer(depots, in: empty, frame: frame)
            let bought = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
            var world = empty
            _ = try RealLineQuadTrackTests.laying(in: world).build(bought, in: &world)
            let stations = world.stations.filter(\.isDepot)
            XCTAssertEqual(stations.count, 2)
            var standing: [StationID: Int] = [:]
            for depot in stations {
                XCTAssertEqual(world.network.platforms(of: depot.id).count, 3, depot.name)
                standing[depot.id] = world.trains.count { world.stationsStoppedAt(by: $0.id).contains(depot.id) }
            }
            XCTAssertEqual(standing.values.sorted(), [2, 2], "A's and B's in one, C's and D's in the other")
            // From every berth to every station and back.
            let stops = world.stations.filter { !$0.isDepot }
            for berth in stations.flatMap({ world.network.platforms(of: $0.id) }) {
                let edge = try XCTUnwrap(world.network.edge(berth.edge))
                for stop in stops {
                    let platforms = world.network.platforms(of: stop.id)
                    XCTAssertTrue(platforms.contains { platform in
                        guard let to = world.network.edge(platform.edge)?.to else { return false }
                        return [TrackEdgeDirection.forward, .backward].contains { world.route(from: .onEdge(.init(edge: edge.id, direction: $0), offset: 0), to: to) != nil }
                    }, "\(berth.edge) to \(stop.name)")
                    XCTAssertTrue(platforms.contains { platform in
                        [TrackEdgeDirection.forward, .backward].contains { world.route(from: .onEdge(.init(edge: platform.edge, direction: $0), offset: 0), to: edge.to) != nil }
                    }, "\(stop.name) to \(berth.edge)")
                }
            }
            world.setSpeed(.x1)
            for minute in 0..<(36 * 60) {
                try world.advance(ticks: 600)
                XCTAssertEqual(world.deadlockedTrains(), [], "minute \(minute)")
                if minute == 27 * 60 {
                    XCTAssertEqual(try XCTUnwrap(world.lines.first).runDays.count { $0 == nil }, 0, "runs never sent")
                    for depot in stations {
                        XCTAssertEqual(world.trains.count { world.stationsStoppedAt(by: $0.id).contains(depot.id) }, 2, "\(depot.name) at night")
                    }
                }
            }
        }
    }

    // MARK: - The depots there were

    /// Decision 1850 changes no depot on sale: only four declare a second
    /// lead, and the one of them a purchase lays, Hineno's (decision 2416),
    /// is laid with its first alone (``testHinenoKeepsItsFirstLeadOnly()``).
    func testOnlyFourDepotsHaveASecondLeadAndHinenosAloneIsBought() {
        let second = RealLineDepotSite.onRealTracks.filter { $0.traced?.secondLead != nil }
        XCTAssertEqual(second.map(\.line).sorted(), ["jrwest:R", "krtc:C", "trtc:Y", "tymc:A"])
        XCTAssertEqual(RealLineDepotSite.boughtOnRealTracks.filter { $0.traced?.secondLead != nil }.map(\.line), ["jrwest:R"])
    }

    /// Those four laid on their real tracks: the second lead is one piece
    /// from one of the line's two tracks to a track of the depot's, off the
    /// line within 15 m of its real turnout, and no node of it further than
    /// that from the real lead.
    private func secondLeadIsReal(_ names: [String]) throws {
        for name in names {
            let entry = try XCTUnwrap(RealDepotOSMAlignmentTests.sites[name]), trace = try XCTUnwrap(entry.site.traced)
            let session = try entry.game()
            session.depotsOnRealTracks = true
            session.perform { (world: inout GameWorld) throws(GameError) -> String in
                world.setUnlimitedFunds(true)
                return ""
            }
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == entry.lines[0] }, name)
            let offer = session.realLineOffer(for: line)
            let pieces = try XCTUnwrap(offer.acquisition, offer.problem ?? name).pieces
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            let real = trace.secondLeadNodes.map { index in
                WorldVector(frame.worldPosition(latitude: trace.nodes[index].latitude, longitude: trace.nodes[index].longitude))
            }
            let way = WorldPath(real), reach = 15 * Self.metre
            // Past the line's own tracks, the only piece from one of them
            // into another that is not a crossover between the two.
            let leads = pieces.indices.filter { index in
                let piece = pieces[index]
                guard let start = piece.start, let end = piece.end, start.piece < 2, end.piece > 1, pieces[end.piece].end == nil else { return false }
                return (WorldVector(piece.nodes[0].plan) - real[0]).length < reach
            }
            XCTAssertEqual(leads.count, 1, name)
            let lead = pieces[try XCTUnwrap(leads.first, name)]
            for node in lead.nodes {
                XCTAssertLessThan(way.nearest(WorldVector(node.plan)).away / Self.metre, 15, name)
            }
            let end = try XCTUnwrap(real.last), laid = try XCTUnwrap(lead.nodes.last)
            XCTAssertLessThan((WorldVector(laid.plan) - end).length / Self.metre, 15, "\(name): joins the yard where it really does")
        }
    }

    func testTheSecondLeadsOfTheLightRailDepotAndShisizhangAreTheRealOnes() throws {
        try secondLeadIsReal(["klrt", "shisizhang"])
    }

    func testTheSecondLeadOfLuzhuIsTheRealOne() throws {
        try secondLeadIsReal(["luzhu"])
    }

    /// Hineno's two leads leave the line the same way, the station between
    /// them: its depot is laid as it was, on its real tracks with its first
    /// lead only.
    func testHinenoKeepsItsFirstLeadOnly() throws {
        let entry = try XCTUnwrap(RealDepotOSMAlignmentTests.sites["hineno"])
        let session = try entry.game()
        session.depotsOnRealTracks = true
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == entry.lines[0] })
        let offer = session.realLineOffer(for: line)
        var laying = session.realLineLaying
        laying.depotsOnRealTracks = true
        laying.laysSecondLeads = false
        let bought = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertEqual(bought, laying.offer(for: line).acquisition)
        XCTAssertEqual(bought.depot?.platforms.count, entry.site.traced?.berths.count)
    }

    /// The Kaohsiung Light Rail with its one depot: the same as given it
    /// by name, with no second depot recorded.
    func testTheKaohsiungLightRailKeepsItsOneDepot() throws {
        let session = try RealLineAcquisitionTests.game(round: KaohsiungLightRailTests.id, side: 1 << 21)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == KaohsiungLightRailTests.id })
        let offer = session.realLineOffer(for: line)
        let bought = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertNotNil(bought.depot)
        XCTAssertNil(bought.moreDepots)
    }
}
