import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1722 (GRADED-VERTICAL-CLEARANCE-PRESENTATION): the laying
/// keeps GameCore's graded clearance (decision 1709,
/// ``TrackStructure/requiredClearance(between:and:)``): a tunnel 6 m and
/// its margin from a tunnel it crosses, any other pair 8 m and the margin
/// as before; a station's tunnels under each other 6 m apart; and the
/// refusal a player reads names the 6 m where both tracks are tunnels.
/// Heights worked out by hand from the rule, 64 units a metre.
@MainActor
final class GradedVerticalClearancePresentationTests: XCTestCase {
    static let metre = RealLineAcquisition.metre

    private func makeWorld() throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)),
            clock: GameClock(speed: .normal)
        )
    }

    /// A straight edge from (x0, y0, z0) to (x1, y1, z1).
    @discardableResult
    private func edge(
        _ x0: Int64, _ y0: Int64, _ z0: Int64, _ x1: Int64, _ y1: Int64, _ z1: Int64, _ structure: TrackStructure, in world: inout GameWorld
    ) throws -> TrackEdgeID {
        let from = try world.buildTrackNode(at: WorldCoordinate(x: x0, y: y0, z: z0))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: x1, y: y1, z: z1))
        return try world.buildTrackEdge(from: from, to: to, structure: structure)
    }

    /// A line's way north across x = 16,384 from y = 8,192 to y = 24,576
    /// (256 m), over flat ground, its first rise level at `height` metres.
    private func way(at height: Double) throws -> (path: WorldPath, rise: TrackRise) {
        let path = WorldPath([WorldVector(x: 16_384, y: 8_192), WorldVector(x: 16_384, y: 24_576)])
        let level = TrackRise.Level(0...path.length, at: height * Self.metre)
        return (path, try XCTUnwrap(TrackRise(path: path, ground: { _ in 0 }, water: { _ in false }, levels: [level])))
    }

    /// The levels the laying keeps a line of first height `height` to,
    /// crossing the track of `world` over flat ground: graded (decision
    /// 1722) and by the whole clearance (as before it).
    private func levels(at height: Double, in world: GameWorld) throws -> (graded: [TrackRise.Level], whole: [TrackRise.Level]) {
        let (path, rise) = try way(at: height)
        return (
            RealLineLaying.crossingLevels(of: world.network, along: path, rise: rise, ground: { _ in 0 }),
            RealLineLaying.crossingLevels(of: world.network, along: path, rise: rise)
        )
    }

    // MARK: - The rule

    func testTheLayingKeepsGameCoresClearanceAndItsMargin() {
        XCTAssertEqual(RealLineLaying.crossingMargin, 2 * Self.metre)
        for a in TrackSectionKind.allCases {
            for b in TrackSectionKind.allCases {
                let expected = (a == .tunnel && b == .tunnel ? 8 : 10) * Self.metre
                XCTAssertEqual(RealLineLaying.keptClearance(between: a, and: b), expected, "\(a) × \(b)")
                XCTAssertEqual(
                    RealLineLaying.keptClearance(between: a, and: b),
                    Double(TrackStructure.requiredClearance(between: a, and: b)) + RealLineLaying.crossingMargin
                )
            }
        }
    }

    /// The lines of every map open before the decision are laid as they
    /// were: none of their systems grades its clearance. Those that do are
    /// the Tokyo map's (decision 1477), not on sale yet.
    func testNoSystemOfAnOpenMapGradesItsClearance() {
        let graded = RealLineLaying.gradedClearanceSystems
        XCTAssertEqual(graded, ["jreast", "keikyu", "keisei", "metro", "mm", "toei", "tokyu"])
        for map in OverseasMap.allCases {
            XCTAssertTrue(graded.isDisjoint(with: map.systems), "\(map)")
        }
        XCTAssertTrue(graded.isDisjoint(with: RealRailways.System.all.map(\.id)), "Taiwan's")
        let tokyo = Set(TokyoWave12WiringSpec.systems)
        XCTAssertTrue(graded.isSubset(of: tokyo), "only the Tokyo map's systems")
        for system in tokyo.subtracting(graded) {
            XCTAssertNotNil(OverseasMap.map(ofSystem: system), "\(system): a Tokyo system left out is one an open map sells")
        }
    }

    // MARK: - Crossing another track (decision 552)

    /// Two deep tunnels: the line, first laid 14 m down, passes under a
    /// tunnel 13 m down. Graded, it is held 8 m under it (6 m and the 2 m
    /// margin), at 21 m; by the whole clearance, 10 m under, at 23 m. Laid
    /// at 21 m, and at 19 m (6 m), GameCore takes the crossing; nearer, not.
    func testATunnelUnderATunnelIsHeldSixMetresAndTheMargin() throws {
        var world = try makeWorld()
        let upper = try edge(8_192, 16_384, -832, 24_576, 16_384, -832, .tunnel, in: &world)
        let found = try levels(at: -14, in: world)
        XCTAssertFalse(found.graded.isEmpty)
        for level in found.graded {
            XCTAssertEqual(level.high, -21 * Self.metre, "13 m + 6 m + 2 m")
            XCTAssertEqual(level.low, -21 * Self.metre - TrackRise.highest)
        }
        XCTAssertEqual(found.whole.count, found.graded.count)
        for level in found.whole { XCTAssertEqual(level.high, -23 * Self.metre, "13 m + 8 m + 2 m, as before") }

        var laid = world
        XCTAssertNoThrow(try edge(16_384, 8_192, -1_344, 16_384, 24_576, -1_344, .tunnel, in: &laid), "21 m down: 8 m under the tunnel")
        let saved = try JSONEncoder().encode(laid)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: saved), laid, "and it loads again")
        var six = world
        XCTAssertNoThrow(try edge(16_384, 8_192, -1_216, 16_384, 24_576, -1_216, .tunnel, in: &six), "what the margin is for: 6 m is still clear")
        var near = world
        XCTAssertThrowsError(try edge(16_384, 8_192, -1_215, 16_384, 24_576, -1_215, .tunnel, in: &near)) {
            XCTAssertEqual($0 as? GameError, .trackConflict(upper))
        }
    }

    /// The line, first laid 13.5 m down, passes over a tunnel 25 m down:
    /// held at least 8 m over it (17 m down) and no higher than a tunnel
    /// of the laying's lies (13 m down), so it stays in its tunnel there.
    func testATunnelOverATunnelStaysInItsTunnel() throws {
        var world = try makeWorld()
        try edge(8_192, 16_384, -1_600, 24_576, 16_384, -1_600, .tunnel, in: &world)
        let found = try levels(at: -13.5, in: world)
        XCTAssertFalse(found.graded.isEmpty)
        for level in found.graded {
            XCTAssertEqual(level.low, -17 * Self.metre, "25 m − 6 m − 2 m")
            XCTAssertEqual(level.high, -13 * Self.metre, "no higher than a tunnel lies")
        }
        for level in found.whole {
            XCTAssertEqual(level.low, -15 * Self.metre)
            XCTAssertEqual(level.high, -15 * Self.metre + TrackRise.highest)
        }
        XCTAssertNoThrow(try edge(16_384, 8_192, -1_216, 16_384, 24_576, -1_216, .automatic, in: &world), "19 m down, 6 m over it")
        XCTAssertEqual(world.network.edges.last?.sections.map(\.kind), [.tunnel], "a tunnel by the ground")
    }

    /// A tunnel under track in the open keeps the whole clearance: under
    /// track on the ground, under a viaduct.
    func testATunnelUnderTrackInTheOpenKeepsEightMetresAndTheMargin() throws {
        for (structure, z) in [(TrackStructure.surface, Int64(0)), (.elevated, 640)] {
            var world = try makeWorld()
            try edge(8_192, 16_384, z, 24_576, 16_384, z, structure, in: &world)
            let found = try levels(at: -14, in: world)
            XCTAssertFalse(found.graded.isEmpty, "\(structure)")
            XCTAssertEqual(found.graded.map(\.high), found.whole.map(\.high), "\(structure)")
            XCTAssertEqual(found.graded.map(\.low), found.whole.map(\.low), "\(structure)")
            for level in found.graded { XCTAssertEqual(level.high, Double(z) - 10 * Self.metre, "\(structure)") }
        }
    }

    /// A line in a cutting (5 m down: not a tunnel, which is deeper than
    /// 11 m) over a tunnel keeps the whole clearance, and GameCore asks it:
    /// a cutting 6 m over a tunnel is refused, 8 m over it is taken.
    func testACuttingOverATunnelKeepsEightMetresAndTheMargin() throws {
        var world = try makeWorld()
        let tunnel = try edge(8_192, 16_384, -1_024, 24_576, 16_384, -1_024, .tunnel, in: &world)
        let found = try levels(at: -5, in: world)
        XCTAssertFalse(found.graded.isEmpty)
        for level in found.graded { XCTAssertEqual(level.low, -6 * Self.metre, "16 m − 8 m − 2 m") }
        XCTAssertEqual(found.graded.map(\.low), found.whole.map(\.low))
        XCTAssertEqual(found.graded.map(\.high), found.whole.map(\.high))

        var six = world
        XCTAssertThrowsError(try edge(16_384, 8_192, -640, 16_384, 24_576, -640, .automatic, in: &six), "10 m down is a cutting, 6 m over the tunnel") {
            XCTAssertEqual($0 as? GameError, .trackConflict(tunnel))
        }
        XCTAssertNoThrow(try edge(16_384, 8_192, -512, 16_384, 24_576, -512, .automatic, in: &world), "8 m over it")
        XCTAssertEqual(world.network.edges.last?.sections.map(\.kind), [.cutting])
    }

    /// A line 14 m down under track in a shallow cutting (8 m down, which
    /// the ground does not make a tunnel) keeps the whole clearance, and
    /// GameCore asks it.
    func testATunnelUnderAShallowCuttingKeepsEightMetresAndTheMargin() throws {
        var world = try makeWorld()
        let cutting = try edge(8_192, 16_384, -512, 24_576, 16_384, -512, .automatic, in: &world)
        XCTAssertEqual(world.network.edge(cutting)?.sections.map(\.kind), [.cutting])
        let found = try levels(at: -14, in: world)
        XCTAssertFalse(found.graded.isEmpty)
        for level in found.graded { XCTAssertEqual(level.high, -18 * Self.metre, "8 m + 8 m + 2 m") }
        var six = world
        XCTAssertThrowsError(try edge(16_384, 8_192, -896, 16_384, 24_576, -896, .tunnel, in: &six), "6 m under a cutting") {
            XCTAssertEqual($0 as? GameError, .trackConflict(cutting))
        }
        XCTAssertNoThrow(try edge(16_384, 8_192, -1_024, 16_384, 24_576, -1_024, .tunnel, in: &world), "8 m under it")
    }

    /// An automatic edge that goes down into the ground is a tunnel only
    /// past its portal, and only clear of the portal is a line under it
    /// held by the tunnels' clearance.
    func testNearAPortalTheWholeClearanceIsKept() throws {
        var world = try makeWorld()
        // 768 m east at 25 in 1000: 19.2 m down at its east end; the
        // ground makes it a tunnel where it is more than 11 m down, from
        // 448 m on (16 m lengths judged at their middles).
        let ramp = try edge(4_096, 16_384, 0, 53_248, 16_384, -1_229, .automatic, in: &world)
        let built = try XCTUnwrap(world.network.edge(ramp))
        let portal = try XCTUnwrap(built.sectionSpans.first { $0.kind == .tunnel }).start
        XCTAssertEqual(portal, 448 * 64)
        XCTAssertEqual(built.sectionSpans.last?.kind, .tunnel)
        let within = Int64(RealLineLaying.crossingReach) + 4 * 64
        XCTAssertFalse(RealLineLaying.isInTunnel(built, at: portal - 64))
        XCTAssertFalse(RealLineLaying.isInTunnel(built, at: portal), "the portal is not in the tunnel")
        XCTAssertFalse(RealLineLaying.isInTunnel(built, at: portal + within - 1), "nor what counts as crossing a path beside it")
        XCTAssertTrue(RealLineLaying.isInTunnel(built, at: portal + within))
        XCTAssertTrue(RealLineLaying.isInTunnel(built, at: built.length), "a tunnel that runs to the edge's end runs to it")
        let surface = try edge(4_096, 32_768, 0, 53_248, 32_768, 0, .surface, in: &world)
        XCTAssertFalse(RealLineLaying.isInTunnel(try XCTUnwrap(world.network.edge(surface)), at: 1_024))
    }

    // MARK: - The storeys of a station (decision 1273)

    private func line(_ id: String, way: WorldVector, tier: Int, level: RealTrackLevel = .underground) -> VerticalInterchangeRule.Line {
        VerticalInterchangeRule.Line(id: id, at: WorldVector(x: 0, y: 0), way: way, level: level, tier: tier, extent: 260 * Self.metre)
    }

    /// Three subways crossing under each other at one station, as Tokyo's
    /// do: 13 m, 19 m and 25 m down, 6 m apart; by the whole clearance
    /// (every map before the decision) 13 m, 21 m and 29 m.
    func testAStationsTunnelsStandSixMetresApart() {
        let lines = [
            line("metro:G", way: WorldVector(x: 1, y: 0), tier: 2),
            line("metro:M", way: WorldVector(x: 0.5, y: 0.866), tier: 1),
            line("toei:E", way: WorldVector(x: -0.5, y: 0.866), tier: 0),
        ]
        let graded = VerticalInterchangeRule.graded.heights(of: lines)
        XCTAssertEqual(graded.issues, [])
        XCTAssertEqual(graded.height(of: "metro:G"), -13 * Self.metre)
        XCTAssertEqual(graded.height(of: "metro:M"), -19 * Self.metre)
        XCTAssertEqual(graded.height(of: "toei:E"), -25 * Self.metre)
        XCTAssertEqual(graded.storeys, 3)
        XCTAssertEqual(VerticalInterchangeRule.graded.heights(of: lines.reversed()).assignments.map(\.height).sorted(), graded.assignments.map(\.height).sorted())
        let whole = VerticalInterchangeRule.standard.heights(of: lines)
        XCTAssertEqual(whole.height(of: "metro:G"), -13 * Self.metre)
        XCTAssertEqual(whole.height(of: "metro:M"), -21 * Self.metre)
        XCTAssertEqual(whole.height(of: "toei:E"), -29 * Self.metre)
    }

    /// Only a tunnel under a tunnel: a tunnel under track on the ground,
    /// and viaducts over each other, stand as by the whole clearance.
    func testTheGradedRuleMovesNothingButATunnelUnderATunnel() {
        let open = [
            line("jreast:JK", way: WorldVector(x: 1, y: 0), tier: 0, level: .ground),
            line("metro:G", way: WorldVector(x: 0, y: 1), tier: 0),
            line("metro:M", way: WorldVector(x: 1, y: 0.1), tier: 0, level: .elevated),
            line("tokyu:TY", way: WorldVector(x: 0.1, y: 1), tier: 1, level: .elevated),
        ]
        let graded = VerticalInterchangeRule.graded.heights(of: open), whole = VerticalInterchangeRule.standard.heights(of: open)
        XCTAssertEqual(graded.assignments, whole.assignments)
        XCTAssertEqual(graded.height(of: "metro:G"), -13 * Self.metre)
        XCTAssertEqual(graded.height(of: "tokyu:TY"), 18 * Self.metre, "a viaduct over a viaduct: 10 m + 8 m")
        XCTAssertEqual(VerticalInterchangeRule.standard.tunnelClearance, 8 * Self.metre)
        XCTAssertEqual(VerticalInterchangeRule.graded.tunnelClearance, 6 * Self.metre)
        XCTAssertEqual(VerticalInterchangeRule.graded.clearance, 8 * Self.metre)
    }

    /// A storey whose height by the graded rule differs from the whole
    /// clearance's stands by the graded rule where the highest tunnel is
    /// a tunnel over the crossing (the ground there no more than a metre
    /// under the station's), and by the whole clearance in a dip, where
    /// the upper track is in a cutting.
    func testAStoreyInADipStandsByTheWholeClearance() {
        let path = WorldPath([WorldVector(x: 0, y: -32_768), WorldVector(x: 0, y: 32_768)])
        let crossing = WorldVector(x: 0, y: 0)
        let storey = RealLineLaying.Storey(
            level: .underground, over: -19 * Self.metre, stations: [WorldVector(x: 0, y: 6_400)], crossings: [crossing],
            whole: -21 * Self.metre, tunnelCrossings: [crossing]
        )
        let span = 30_000.0...34_000.0
        let flat = storey.levelTrack(span, along: path, ground: { _ in 640 }, fallback: 0)
        XCTAssertEqual(flat.low, 640 - 19 * Self.metre)
        XCTAssertEqual(flat.high, flat.low)
        let slight = storey.levelTrack(span, along: path, ground: { $0.y < 3_200 ? 576 : 640 }, fallback: 0)
        XCTAssertEqual(slight.low, 640 - 19 * Self.metre, "a metre down: the upper tunnel is 12 m under it")
        let dip = storey.levelTrack(span, along: path, ground: { $0.y < 3_200 ? 512 : 640 }, fallback: 0)
        XCTAssertEqual(dip.low, 640 - 21 * Self.metre, "2 m down: the upper track is 11 m under it, a cutting")
        let beside = storey.levelTrack(span, along: path, ground: { $0.x > 1_024 ? 448 : 640 }, fallback: 0)
        XCTAssertEqual(beside.low, 640 - 21 * Self.metre, "a dip 32 m beside the crossing counts")
        XCTAssertEqual(flat.range, dip.range, "level as far either way")
        // One with no graded height of its own (every storey before the
        // decision) is not asked.
        let plain = RealLineLaying.Storey(level: .underground, over: -21 * Self.metre, stations: [WorldVector(x: 0, y: 6_400)], crossings: [crossing])
        XCTAssertEqual(plain.levelTrack(span, along: path, ground: { _ in 640 }, fallback: 0).low, 640 - 21 * Self.metre)
    }

    /// The three storeys built at the rule's heights, and a tunnel laid
    /// along under another 6 m down (a corridor on two levels): GameCore
    /// takes every crossing and the tracks one over the other, and what is
    /// built loads again (the decoder asks crossing, spacing and fouling).
    func testTheStoreysAndACorridorOnTwoLevelsAreBuilt() throws {
        var world = try makeWorld()
        try edge(8_192, 16_384, -832, 40_960, 16_384, -832, .tunnel, in: &world)
        try edge(16_384, 8_192, -1_216, 16_384, 24_576, -1_216, .tunnel, in: &world)
        try edge(8_192, 9_000, -1_600, 24_576, 23_800, -1_600, .tunnel, in: &world)
        // Under the first, the same way, 6 m down, clear of the crossings.
        try edge(28_672, 16_384, -1_216, 40_960, 16_384, -1_216, .tunnel, in: &world)
        XCTAssertEqual(world.network.edges.count, 4)
        let saved = try JSONEncoder().encode(world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: saved), world)
        // In the open the same two levels are too near.
        var open = try makeWorld()
        let deck = try edge(28_672, 16_384, 1_024, 40_960, 16_384, 1_024, .elevated, in: &open)
        XCTAssertThrowsError(try edge(28_672, 16_384, 640, 40_960, 16_384, 640, .elevated, in: &open)) {
            XCTAssertTrue([GameError.trackTooClose(deck), .trackConflict(deck)].contains($0 as? GameError), "\($0)")
        }
    }

    // MARK: - A purchase

    /// Where the South Island Line, bought alone on Hong Kong's flat map, is
    /// deepest in its tunnel away from its stations: the middle of the
    /// edge of its track, wholly in a tunnel, farthest from every station.
    private static func tunnelPlace(of id: String) throws -> (at: WorldCoordinate, way: WorldVector) {
        let scout = try RealLineDualGroundTests.game(.hongKong, flat: true, everything: true)
        try RealLineDualGroundTests.buy([id], in: scout)
        let world = scout.world
        let stations = world.stations.map { WorldVector($0.location) }
        var best: (at: WorldCoordinate, way: WorldVector, away: Double)?
        for edgeID in try XCTUnwrap(world.acquisition(of: id)?.track) {
            guard let edge = world.network.edge(edgeID), edge.sectionSpans.allSatisfy({ $0.kind == .tunnel }),
                  let geometry = world.trackGeometry(of: edgeID) else { continue }
            let middle = geometry.location(at: geometry.length / 2).position
            let ahead = geometry.location(at: min(geometry.length, geometry.length / 2 + 640)).position
            let away = stations.map { ($0 - WorldVector(middle.plan)).length }.min() ?? 0
            if away > best?.away ?? 0 { best = (middle, (WorldVector(ahead.plan) - WorldVector(middle.plan)).unit, away) }
        }
        return try XCTUnwrap(best.map { ($0.at, $0.way) })
    }

    /// The South Island Line bought across a tunnel the player built through
    /// its way 3 m over where its own tunnel lies, and how far under that
    /// tunnel its track then passes; with `graded`, the line's system
    /// grading its clearance.
    private static func bought(across structure: TrackStructure, graded: Bool, place: (at: WorldCoordinate, way: WorldVector)) throws -> Double {
        let id = "hkmtr:SIL"
        let session = try RealLineDualGroundTests.game(.hongKong, flat: true, everything: true)
        var world = session.world
        let reach = place.way.normal * (120 * metre), centre = WorldVector(place.at.plan)
        let height = place.at.z + 3 * 64
        func node(_ point: WorldVector) throws -> TrackNodeID {
            try world.buildTrackNode(at: WorldCoordinate(x: Int64(point.x.rounded()), y: Int64(point.y.rounded()), z: height))
        }
        let built = try world.buildTrackEdge(from: try node(centre + reach), to: try node(centre - reach), structure: structure)
        session.world = world
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
        var laying = session.realLineLaying
        laying.gradedSystems = graded ? ["hkmtr"] : []
        let offer = laying.offer(for: line)
        XCTAssertNil(offer.problem, "\(structure) graded \(graded): \(offer.problem ?? "")")
        XCTAssertTrue(session.acquireRealLine(offer), "\(structure) graded \(graded)")
        let across = try XCTUnwrap(session.world.trackGeometry(of: built))
        var least = Double.infinity
        for edgeID in try XCTUnwrap(session.world.acquisition(of: id)?.track) {
            guard let geometry = session.world.trackGeometry(of: edgeID) else { continue }
            for distance in stride(from: Int64(0), through: geometry.length, by: 32) {
                let position = geometry.location(at: distance).position
                let beside = (WorldVector(position.plan) - centre).dot(place.way)
                guard abs(beside) <= 2 * metre, abs((WorldVector(position.plan) - centre).dot(place.way.normal)) <= 100 * metre else { continue }
                least = min(least, Double(across.location(at: across.length / 2).position.z - position.z))
            }
        }
        return least
    }

    /// Through the purchase: a subway whose way a tunnel of the company's
    /// lies across is laid under it, 6 m and the margin down where its
    /// system grades its clearance, 8 m and the margin as before where it
    /// does not, or where what lies across is in a cutting; GameCore
    /// takes each.
    func testALineBoughtAcrossATunnelKeepsTheTunnelsClearance() throws {
        let place = try Self.tunnelPlace(of: "hkmtr:SIL")
        let graded = try Self.bought(across: .tunnel, graded: true, place: place)
        let whole = try Self.bought(across: .tunnel, graded: false, place: place)
        let cutting = try Self.bought(across: .automatic, graded: true, place: place)
        // Measured on 2026-12-21: 7.98 m, 9.98 m and 9.98 m (a node's
        // height is whole units).
        XCTAssertEqual(graded, 8 * Self.metre, accuracy: 0.25 * Self.metre, "6 m and the 2 m margin")
        XCTAssertEqual(whole, 10 * Self.metre, accuracy: 0.25 * Self.metre, "8 m and the margin, as before the decision")
        XCTAssertEqual(cutting, 10 * Self.metre, accuracy: 0.25 * Self.metre, "a cutting across: the whole clearance")
        XCTAssertGreaterThanOrEqual(graded, Double(TrackStructure.compactClearance))
    }

    /// The laying grades the lines of ``RealLineLaying/gradedSystems``
    /// only, not at all once a line was refused so
    /// (``RealLineLaying/gradesClearance``), and the laying of a bundle's
    /// later lines (``RealLineLaying/on(_:)``) as its first's.
    func testOnlyTheSystemsNamedAreGraded() throws {
        let session = try RealLineDualGroundTests.game(.hongKong, flat: true, everything: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:SIL" })
        var laying = session.realLineLaying
        XCTAssertEqual(laying.gradedSystems, RealLineLaying.gradedClearanceSystems)
        XCTAssertFalse(laying.grades(line), "no line on sale today")
        for other in session.buyableRealLines { XCTAssertFalse(laying.grades(other), other.id) }
        laying.gradedSystems = ["hkmtr"]
        XCTAssertTrue(laying.grades(line))
        XCTAssertTrue(laying.on(session.world).grades(line))
        laying.gradesClearance = false
        XCTAssertFalse(laying.grades(line))
        XCTAssertFalse(laying.on(session.world).grades(line))
        let tokyo = RealBranchLine(network: "G", english: "", chinese: "", stops: [], system: "metro")
        XCTAssertTrue(session.realLineLaying.grades(tokyo), "the Tokyo Metro's Ginza Line, when it is sold")
    }

    // MARK: - What the player reads

    func testTheRefusalNamesSixMetresBetweenTunnels() throws {
        XCTAssertEqual(TrackStructure.compactClearance, 6 * 64)
        XCTAssertEqual(TrackStructure.overheadClearance, 8 * 64)
        let crossing = GameError.trackConflict(.edge(4)), beside = GameError.trackTooClose(.edge(6))
        XCTAssertEqual(
            crossing.playerMessage(in: .english, betweenTunnels: true),
            "Both tracks are in tunnels there and would cross without 6 m between them. Pass over or under it, or join the two tracks where they meet."
        )
        XCTAssertEqual(
            crossing.playerMessage(in: .traditionalChinese, betweenTunnels: true),
            "這段軌道會與另一段軌道交叉，兩段都在隧道裡，但高度差不到 6 公尺。請從上方或下方通過，或讓兩段軌道在交會處相接。"
        )
        XCTAssertEqual(
            beside.playerMessage(in: .english, betweenTunnels: true),
            "Both tracks are in tunnels there and would run less than 4 m beside each other. Keep parallel tracks 4 m apart, centre to centre, or pass 6 m over or under."
        )
        XCTAssertEqual(
            beside.playerMessage(in: .traditionalChinese, betweenTunnels: true),
            "這段軌道與另一段軌道並行時距離不到 4 公尺，兩段都在隧道裡。平行的軌道中心之間至少要 4 公尺，或上下相差 6 公尺。"
        )
        for error in [crossing, beside, GameError.trackTooSteep] {
            for language in DisplayLanguage.allCases {
                XCTAssertEqual(error.playerMessage(in: language, betweenTunnels: false), error.playerMessage(in: language), "\(error) \(language)")
            }
        }
        XCTAssertEqual(GameError.trackTooSteep.playerMessage(in: .english, betweenTunnels: true), GameError.trackTooSteep.playerMessage(in: .english))
        // Japanese has its own sentences (decision 1034), not English's.
        for error in [crossing, beside] {
            let japanese = error.playerMessage(in: .japanese, betweenTunnels: true)
            XCTAssertNotEqual(japanese, error.playerMessage(in: .english, betweenTunnels: true))
            XCTAssertTrue(japanese.contains("6 m"), japanese)
            XCTAssertTrue(japanese.contains("トンネル"), japanese)
            XCTAssertTrue(error.playerMessage(in: .japanese).contains("8 m"))
        }
    }

    /// A tunnel the player lays 5 m under a tunnel is told 6 m; under
    /// track in the open, or laid as anything but a tunnel, 8 m as before.
    func testATunnelRefusedForATunnelIsToldSixMetres() throws {
        var world = try makeWorld()
        let tunnel = try edge(8_192, 16_384, -832, 24_576, 16_384, -832, .tunnel, in: &world)
        let open = try edge(8_192, 20_480, 0, 24_576, 20_480, 0, .surface, in: &world)
        func stretch(z: Int64, _ structure: TrackStructure) -> PlayerCommand.TrackStretch {
            let from = WorldCoordinate(x: 16_384, y: 8_192, z: z), to = WorldCoordinate(x: 16_384, y: 24_576, z: z)
            return PlayerCommand.TrackStretch(
                start: .point(from.plan), end: .point(to.plan), from: from, to: to, curve: .straight, profile: .uniform, structure: structure, ground: [from.plan, to.plan]
            )
        }
        func refusal(_ stretch: PlayerCommand.TrackStretch) -> (error: GameError?, text: String) {
            var copy = world
            do {
                _ = try stretch.build(in: &copy, heights: nil)
                return (nil, "")
            } catch {
                return (error, error.playerMessage(building: stretch, in: world, heights: nil, language: .english))
            }
        }
        let six = "Both tracks are in tunnels there and would cross without 6 m between them. Pass over or under it, or join the two tracks where they meet."
        let eight = GameError.trackConflict(tunnel).playerMessage(in: .english)
        XCTAssertTrue(eight.contains("without 8 m"))
        // 5 m under the tunnel (and 18 m under the track in the open).
        let near = refusal(stretch(z: -1_152, .tunnel))
        XCTAssertEqual(near.error, .trackConflict(tunnel))
        XCTAssertEqual(near.text, six)
        // 6 m under it is built.
        XCTAssertNil(refusal(stretch(z: -1_216, .tunnel)).error)
        // 7 m down: 6 m over the tunnel, which is clear, and 7 m under
        // the track in the open, which asks 8 m.
        let shallow = refusal(stretch(z: -448, .tunnel))
        XCTAssertEqual(shallow.error, .trackConflict(open))
        XCTAssertEqual(shallow.text, GameError.trackConflict(open).playerMessage(in: .english))
        XCTAssertEqual(shallow.text, eight)
        // 8 m down: clear of the open track, 5 m over the tunnel.
        let over = refusal(stretch(z: -512, .tunnel))
        XCTAssertEqual(over.error, .trackConflict(tunnel))
        XCTAssertEqual(over.text, six)
        // Left to the ground, 5 m under the tunnel: what carries it is not
        // known before it is built, and it is told 8 m, which is enough.
        let automatic = refusal(stretch(z: -1_152, .automatic))
        XCTAssertEqual(automatic.error, .trackConflict(tunnel))
        XCTAssertEqual(automatic.text, eight)
        XCTAssertFalse(GameError.trackConflict(open).isBetweenTunnels(building: nil, structure: .tunnel, in: world))
        XCTAssertFalse(GameError.trackTooSteep.isBetweenTunnels(building: nil, structure: .tunnel, in: world))
    }
}
