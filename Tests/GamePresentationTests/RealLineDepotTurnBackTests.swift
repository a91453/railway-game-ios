import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1994 (P1-E1): a depot traced on its real tracks whose lead runs
/// in on a headshunt, the rest of its sidings leaving that track backwards
/// (`RealLineDepotTrace.Berth.turnsBackAt`). It is laid so, and its trains
/// run in, turn round on the headshunt and are put away inside, and come out
/// the same way: on a made-up yard, and on the real tracks of Hashimoto
/// depot. Neither is a depot a player buys.
@MainActor
final class RealLineDepotTurnBackTests: XCTestCase {
    private typealias Trace = RealLineDepotTrace
    private static let metre = RealLineAcquisition.metre

    /// A double track with a depot off it between its first two stations.
    private struct Site {
        let path: WorldPath
        /// Where the stations are, and the lead's turnout, in metres.
        let stations: [Double]
        let junction: Double
        let platform: Int64
        var tandem = false
        let trace: Trace
        let real: [WorldVector]

        /// Which side of the line the depot is on, as `tangent.normal` has it.
        var side: Double {
            let at = path.nearest(real[trace.berths[0].nodes.last!])
            return (real[trace.berths[0].nodes.last!] - path.point(at: at.along)).dot(path.tangent(at: at.along).normal) > 0 ? 1 : -1
        }
    }

    private struct Line {
        let site: Site
        let pieces: [RealLineAcquisition.Piece]
        let depot: RealLineAcquisition.Depot
        /// The piece of the depot's first berth.
        let firstDepotPiece: Int
        let zones: [ClosedRange<Double>]
    }

    /// The line's two tracks, one crossover inside each end and one either
    /// side of the depot's turnout, and the depot off the second track.
    private static func line(_ site: Site) throws -> Line? {
        let gap = RealLineDepotLayout.gap, ramp = HighSpeedDemo.rampLength, half = Double(site.platform) / 2, path = site.path
        let zones = site.stations.map { ($0 * metre - half)...($0 * metre + half) }
        let j = site.junction * metre
        let marks = [j - gap - ramp, j - gap, j, j + gap, j + gap + ramp]
        let first = site.stations[0] * metre + half + 60 * metre, last = site.stations.last! * metre - half - 60 * metre
        let ends = [first, first + ramp, last - ramp, last]
        let main = RealWorldDemo.TrackPlan(path, forced: [0, path.length] + marks + ends, avoiding: zones)
        let offset = site.side * HighSpeedDemo.trackOffset
        let second = RealWorldDemo.TrackPlan(beside: main, at: Array(main.nodes.indices), offsets: main.nodes.map { _ in offset }, following: true)
        func node(_ along: Double) throws -> Int { try XCTUnwrap(main.distances.firstIndex { abs($0 - along) < 1 }) }
        func piece(_ plan: RealWorldDemo.TrackPlan, start: RealLineAcquisition.NodeAt? = nil, end: RealLineAcquisition.NodeAt? = nil) -> RealLineAcquisition.Piece {
            RealLineAcquisition.Piece(
                nodes: plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) },
                start: start, end: end, curves: plan.curves, distances: plan.distances, structure: .surface, together: true, ground: []
            )
        }
        var pieces = [piece(main), piece(second)]
        for (low, high, ontoSecond) in [(ends[0], ends[1], false), (ends[2], ends[3], true), (marks[0], marks[1], true), (marks[3], marks[4], false)] {
            let a = try node(low), b = try node(high)
            pieces.append(piece(
                RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: ontoSecond ? [0, offset] : [offset, 0]),
                start: .init(piece: ontoSecond ? 0 : 1, node: a), end: .init(piece: ontoSecond ? 1 : 0, node: b)
            ))
        }
        let turnout = try node(j)
        guard let laid = RealLineDepotLayout.lay(
            .init(line: "test:N", english: "Depot", chinese: "測試機廠", junction: (0, 0), yard: ((0, 0), (0, 0)), sidings: site.trace.berths.count, beyond: nil, compact: true),
            traced: site.trace, real: site.real, along: path, at: j,
            from: (.init(piece: 1, node: turnout), WorldVector(second.nodes[turnout].point), second.heights[turnout], second.nodes[turnout].direction.unit),
            lineHeight: { _ in 0 }, grade: 0.03, first: pieces.count, length: site.platform, tandem: site.tandem, ground: { _ in 0 }, in: .english
        ) else { return nil }
        return Line(site: site, pieces: pieces + laid.pieces, depot: laid.depot, firstDepotPiece: pieces.count, zones: zones)
    }

    /// The line built in a world of its own, one train on each of the last
    /// `trains` of the depot's platforms, the inside ones, and `runs`.
    private static func built(_ line: Line, trains: Int, runs: [LineRun], blockSections: Bool) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_048_576, height: 262_144),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)), clock: GameClock(speed: .normal)
        )
        world.setKeepLeft(true)
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        let names = ["A", "B", "C"]
        let acquisition = RealLineAcquisition(
            realLine: "test:N", pieces: line.pieces,
            stops: line.site.stations.enumerated().map {
                .init(name: names[$0], at: line.site.path.point(at: $1 * metre).plan, existing: nil, demand: StationDemand(kind: .residential, dailyTrips: 0))
            },
            platforms: line.zones.enumerated().flatMap { stop, zone in
                [0, 1].map { .init(stop: stop, at: .init(piece: $0, distance: zone.lowerBound), length: line.site.platform) }
            },
            lineName: "Turn back", color: nil, runs: runs,
            trains: line.depot.platforms.suffix(trains).enumerated().map { .init(name: "Train \($0.offset + 1)", at: $0.element, forward: true) },
            cars: 2, dailyRiders: 0, tiles: nil, depot: line.depot
        )
        _ = try RealLineQuadTrackTests.laying(in: world).build(acquisition, in: &world)
        return world
    }

    /// The depot of `world`, and its yard for a train of the line.
    private static func yard(_ world: GameWorld) throws -> (depot: StationID, yard: GameWorld.DepotYard) {
        let depot = try XCTUnwrap(world.stations.first(where: \.isDepot)).id
        var paths = GameWorld.PathMemo()
        return (depot, try XCTUnwrap(world.depotYard(depot, length: try XCTUnwrap(world.trains.first).length, paths: &paths)))
    }

    // MARK: - A made-up yard

    /// Off a straight line, 3,000 m along it: the lead, two tracks on from
    /// it, H1 and H2, and `inside` tracks that leave H1 backwards, one off
    /// another, back beside the lead. In metres along the line and off it.
    private static func madeUp(inside: Int, turnsBackAt: Int? = 6) -> Site {
        let points = [
            (3_000.0, 5.0), (3_120, 14), (3_240, 34), (3_340, 52), (3_420, 60), (3_480, 60), (3_560, 60), (3_900, 60),
            (3_520, 57), (3_560, 53), (3_900, 53),
            (3_520, 63), (3_480, 67), (3_440, 69), (3_200, 69),
            (3_400, 74), (3_360, 76), (3_120, 76),
        ]
        let path = WorldPath([WorldVector(x: 500 * metre, y: 1_800 * metre), WorldVector(x: 7_300 * metre, y: 1_800 * metre)])
        let berths = [
            Trace.Berth(way: 1, nodes: [0, 1, 2, 3, 4, 5, 6, 7]), Trace.Berth(way: 2, nodes: [0, 1, 2, 3, 4, 5, 8, 9, 10]),
            Trace.Berth(way: 3, nodes: [0, 1, 2, 3, 4, 5, 6, 11, 12, 13, 14], turnsBackAt: turnsBackAt),
            Trace.Berth(way: 4, nodes: [0, 1, 2, 3, 4, 5, 6, 11, 12, 13, 15, 16, 17], turnsBackAt: turnsBackAt),
        ]
        return Site(
            path: path, stations: [1_800, 4_600, 6_400], junction: 3_000, platform: Int64(48 * metre),
            trace: Trace(root: 1, nodes: points.map { _ in .init(0, 0, .surface) }, berths: Array(berths.prefix(2 + inside))),
            real: points.map { path.point(at: $0.0 * metre) + path.tangent(at: $0.0 * metre).normal * ($0.1 * metre) }
        )
    }

    /// The tracks that leave H1 backwards are laid from its switch back
    /// beside the lead, and the yard is read off them: reached by turning
    /// round on H1 alone.
    func testATrackIsLaidBackFromTheHeadshunt() throws {
        let line = try XCTUnwrap(Self.line(Self.madeUp(inside: 2))), metre = Self.metre, first = line.firstDepotPiece
        XCTAssertEqual(line.pieces.count - first, 4)
        XCTAssertEqual(line.depot.platforms.count, 4)
        let back = line.pieces[first + 2]
        let start = try XCTUnwrap(back.start)
        XCTAssertEqual(start.piece, first, "off the first headshunt")
        let at = WorldVector(line.pieces[start.piece].nodes[start.node].plan)
        XCTAssertLessThan((at - line.site.real[6]).length / metre, 1, "at its switch")
        XCTAssertLessThan(back.nodes[1].x, back.nodes[0].x, "back the way the lead came")
        XCTAssertGreaterThan(line.pieces[first].nodes[start.node + 1].x, back.nodes[0].x, "the headshunt runs on")
        for node in back.nodes.dropFirst() {
            let away = WorldPath(line.site.trace.berths[2].nodes.suffix(5).map { line.site.real[$0] }).nearest(WorldVector(node.plan)).away
            XCTAssertLessThan(away / metre, 1)
        }

        let world = try Self.built(line, trains: 2, runs: Self.service(line.site, every: 12), blockSections: true)
        let (depot, yard) = try Self.yard(world)
        let sidings = world.network.platforms(of: depot).map(\.edge)
        XCTAssertEqual(yard.turns.count, 2)
        XCTAssertEqual(yard.headshunts.count, 1)
        XCTAssertEqual(yard.cutOff, [])
        XCTAssertEqual(Set(yard.turns.keys).union(yard.headshunts).count, 3)
        XCTAssertEqual(sidings.count, 4)
    }

    /// The same tracks without the turn named are no way a train runs, and
    /// neither is one named at another switch than where they part.
    func testATurnIsLaidOnlyWhereItsSwitchIs() throws {
        XCTAssertNotNil(try Self.line(Self.madeUp(inside: 1)))
        XCTAssertNil(try Self.line(Self.madeUp(inside: 1, turnsBackAt: 5)))
        XCTAssertNil(try Self.line(Self.madeUp(inside: 1, turnsBackAt: 99)))
    }

    // MARK: - Hashimoto

    /// The nodes of the real tracks (© OpenStreetMap contributors, ODbL;
    /// Kyushu extract of 2026-12-24): the lead off the Nanakuma Line at node
    /// 3002090757, the three tracks it runs on to at the south end, and
    /// seven of those that leave one of these backwards, up the yard. Three
    /// of them leave another over the other half of a scissors crossover
    /// too, which the game does not lay: its two halves cross at no node.
    private static let hashimotoNodes: [(Double, Double)] = [
        (33.5545271, 130.3217931), (33.5544424, 130.3218830), (33.5543531, 130.3219810), (33.5542717, 130.3220851),
        (33.5541228, 130.3222741), (33.5540181, 130.3223884), (33.5538169, 130.3226754), (33.5534548, 130.3232038),
        (33.5533575, 130.3233392), (33.5532447, 130.3234693), (33.5530994, 130.3235579), (33.5527954, 130.3236812),
        (33.5526434, 130.3236946), (33.5524847, 130.3236893), (33.5522634, 130.3236544), (33.5520131, 130.3235847),
        (33.5517135, 130.3235042), (33.5512642, 130.3233460), (33.5503520, 130.3229949), (33.5499362, 130.3227561),
        (33.5490845, 130.3224812), (33.5487761, 130.3224222), (33.5485787, 130.3224074), (33.5483505, 130.3223812),
        (33.5469536, 130.3222205), (33.5486774, 130.3223886), (33.5485829, 130.3223589), (33.5483560, 130.3223408),
        (33.5481818, 130.3222738), (33.5469633, 130.3221391), (33.5481516, 130.3224147), (33.5469479, 130.3222683),
        (33.5487112, 130.3223323), (33.5490154, 130.3223589), (33.5493061, 130.3223939), (33.5496447, 130.3224971),
        (33.5498126, 130.3225492), (33.5500100, 130.3226059), (33.5501363, 130.3226515), (33.5503826, 130.3227287),
        (33.5505735, 130.3227801), (33.5506991, 130.3228225), (33.5509566, 130.3229063), (33.5511949, 130.3229679),
        (33.5527172, 130.3234372), (33.5510025, 130.3228446), (33.5511634, 130.3228822), (33.5527415, 130.3233771),
        (33.5507681, 130.3227491), (33.5509487, 130.3227783), (33.5510362, 130.3227935), (33.5527460, 130.3233194),
        (33.5510161, 130.3227291), (33.5511994, 130.3227761), (33.5527619, 130.3232468), (33.5487696, 130.3223710),
        (33.5490320, 130.3224141), (33.5492636, 130.3224448), (33.5494625, 130.3224985), (33.5496403, 130.3225530),
        (33.5498297, 130.3226111), (33.5500181, 130.3226688), (33.5503050, 130.3227480), (33.5506428, 130.3229262),
        (33.5508786, 130.3230549), (33.5511033, 130.3231556), (33.5526792, 130.3236438), (33.5506008, 130.3228482),
        (33.5508964, 130.3229296), (33.5527080, 130.3234857), (33.5509237, 130.3230123), (33.5511209, 130.3231128),
        (33.5526901, 130.3235956),
    ]
    private static let hashimotoLead = Array(0...21)
    private static let hashimotoBerths: [Trace.Berth] = {
        let by190 = hashimotoLead + [25, 26, 27, 28], north = [32, 33, 34, 35, 36, 37, 38, 39]
        let over = hashimotoLead + [25, 26, 55, 56, 57, 58, 59, 60, 61, 62]
        return [
            .init(way: 168_923_184, nodes: hashimotoLead + [22, 23, 24]),
            .init(way: 168_923_190, nodes: by190 + [29]),
            .init(way: 168_923_179, nodes: hashimotoLead + [22, 23, 30, 31]),
            .init(way: 168_923_190, nodes: by190 + north + [40, 41, 42, 43, 44], turnsBackAt: 25),
            .init(way: 168_923_695, nodes: by190 + north + [40, 41, 45, 46, 47], turnsBackAt: 25),
            .init(way: 168_923_705, nodes: by190 + north + [48, 49, 50, 51], turnsBackAt: 25),
            .init(way: 168_923_710, nodes: by190 + north + [48, 52, 53, 54], turnsBackAt: 25),
            .init(way: 168_923_187, nodes: over + [63, 64, 65, 66], turnsBackAt: 23),
            .init(way: 168_923_183, nodes: over + [67, 68, 69], turnsBackAt: 23),
            .init(way: 168_923_181, nodes: over + [67, 70, 71, 72], turnsBackAt: 23),
        ]
    }()
    /// The Nanakuma Line from that node on, towards Hashimoto.
    private static let nanakuma: [(Double, Double)] = [
        (33.5545271, 130.3217931), (33.5544826, 130.3218714), (33.5543965, 130.3219864), (33.5541902, 130.3222918),
        (33.5538305, 130.3228927), (33.5536638, 130.3232145), (33.5535189, 130.3235376), (33.5533844, 130.3238784),
        (33.5533215, 130.3240577), (33.5532070, 130.3244134), (33.5531598, 130.3246026), (33.5530826, 130.3249446),
        (33.5529760, 130.3254899), (33.5529263, 130.3258767), (33.5528893, 130.3264252), (33.5528725, 130.3271829),
        (33.5528703, 130.3281243), (33.5528636, 130.3283148), (33.5528502, 130.3285065), (33.5528401, 130.3286849),
        (33.5528132, 130.3288713), (33.5527876, 130.3290363), (33.5525250, 130.3300234), (33.5520253, 130.3319183),
        (33.5517638, 130.3328986), (33.5515190, 130.3338723),
    ]

    /// Hashimoto's tracks off the real line, made straight
    /// 1,300 m before the lead's turnout and 5 km after the last node: the
    /// real line ends just past it, inside the terminal's own points
    /// (P1-E2), where the game lays no lead yet.
    private static func hashimoto() -> Site {
        let root = hashimotoNodes[0]
        func at(_ point: (Double, Double)) -> WorldVector {
            let scale = 111_320 * metre
            return WorldVector(
                x: 1_800 * metre + (point.1 - root.1) * scale * cos(root.0 * .pi / 180), y: 1_300 * metre - (point.0 - root.0) * scale
            )
        }
        let on = nanakuma.map(at), before = (on[0] - on[1]).unit, after = (on[on.count - 1] - on[on.count - 2]).unit
        let path = WorldPath([on[0] + before * (1_300 * metre)] + on + [on[on.count - 1] + after * (5_000 * metre)])
        return Site(
            path: path, stations: [300, 2_800, 5_000], junction: 1_300, platform: Int64(48 * metre), tandem: true,
            trace: Trace(root: 3_002_090_757, nodes: hashimotoNodes.map { .init($0.0, $0.1, .surface) }, berths: hashimotoBerths), real: hashimotoNodes.map(at)
        )
    }

    /// Runs each way between the ends every `every` minutes from 6:00 to
    /// 22:00, twice as many from 7:00 to 9:00 and from 17:00 to 19:00.
    private static func service(_ site: Site, every: Int64) -> [LineRun] {
        let last = site.stations.count - 1
        func run(_ from: Int, _ to: Int, at minute: Int64) -> LineRun {
            LineRun(from: from, to: to, times: stride(from: from, through: to, by: to > from ? 1 : -1).map { stop in
                // A kilometre in two minutes.
                let arrival = minute * 60 + Int64(abs(site.stations[stop] - site.stations[from]) / 1_000 * 120)
                return LineRunTime(arrival: arrival, departure: stop == from || stop == to ? arrival : arrival + 40)
            })
        }
        let all = stride(from: Int64(360), through: 1_320, by: Int(every)).flatMap { minute -> [Int64] in
            (420..<540).contains(minute) || (1_020..<1_140).contains(minute) ? [minute, minute + every / 2] : [minute]
        }
        return all.flatMap { [run(0, last, at: $0), run(last, 0, at: $0 + 2)] }
    }

    /// All ten tracks are laid where they really are, and the yard read off
    /// them: seven reached by turning round on one headshunt, the other two
    /// straight from the lead.
    func testHashimotosRealTracksAreLaid() throws {
        let site = Self.hashimoto(), line = try XCTUnwrap(try Self.line(site))
        XCTAssertEqual(line.depot.platforms.count, 10)
        var furthest = 0.0
        for (number, berth) in site.trace.berths.enumerated() {
            let real = WorldPath(berth.nodes.map { site.real[$0] })
            for node in line.pieces[line.firstDepotPiece + number].nodes.dropFirst() {
                furthest = max(furthest, real.nearest(WorldVector(node.plan)).away / Self.metre)
            }
        }
        XCTAssertLessThan(furthest, 3, "metres off the real tracks")
        let yard = try Self.yard(try Self.built(line, trains: 1, runs: Self.service(site, every: 12), blockSections: true)).yard
        XCTAssertEqual(yard.turns.count, 7)
        XCTAssertEqual(yard.headshunts.count, 1)
        XCTAssertEqual(yard.cutOff, [])
    }

    // MARK: - Days of service

    /// Two days with a train on each of the line's inside tracks at first:
    /// every run is sent, none late, and no train waits for another. Those
    /// inside come forward over the headshunt for their runs, and are put
    /// away again as the peaks end and at night.
    private func checkTwoDays(_ site: Site, blockSections: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let laid = try XCTUnwrap(try Self.line(site), file: file, line: line)
        let inside = site.trace.berths.count { $0.turnsBackAt != nil }
        var world = try Self.built(laid, trains: inside, runs: Self.service(site, every: 12), blockSections: blockSections)
        let (depot, yard) = try Self.yard(world)
        var sent = 0, forward = 0, putAway = 0, before: [TrainID: [ScheduledStop]] = [:]
        for minute in 1...2_880 {
            try world.advance(ticks: 1)
            XCTAssertEqual(world.deadlockedTrains(), [], "minute \(minute)", file: file, line: line)
            for train in world.trains where train.timetable != before[train.id, default: []] {
                before[train.id] = train.timetable
                guard train.execution != nil else { continue }
                if world.yard(ofRun: train) != nil {
                    if train.timetable[1].reverses { forward += 1 } else { putAway += 1 }
                } else if !train.isDeadheading {
                    sent += 1
                    XCTAssertLessThan(world.clock.now.seconds - train.timetable[0].departure.seconds, 5 * 60, "minute \(minute)", file: file, line: line)
                }
            }
            if minute % 1_440 == 180 {
                XCTAssertEqual(world.trains.count { world.isStopped($0, at: depot) }, inside, "all in for the night", file: file, line: line)
            }
        }
        XCTAssertEqual(sent, 2 * world.lines[0].runs.count, file: file, line: line)
        XCTAssertGreaterThan(forward, 0, file: file, line: line)
        XCTAssertGreaterThan(putAway, 0, file: file, line: line)
        XCTAssertEqual(yard.turns.count, inside, file: file, line: line)
    }

    func testTwoDaysAtTheMadeUpYard() throws {
        for blocks in [true, false] { try checkTwoDays(Self.madeUp(inside: 2), blockSections: blocks) }
    }

    func testTwoDaysAtHashimoto() throws {
        for blocks in [true, false] { try checkTwoDays(Self.hashimoto(), blockSections: blocks) }
    }
}
