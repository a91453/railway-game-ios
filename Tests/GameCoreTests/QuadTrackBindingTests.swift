import Foundation
@testable import GameCore
import XCTest

/// Decision 1368: a four-track binding (``QuadTrackBinding``) records which
/// edges make one corridor and the place across it each takes, saved from
/// version 130, checked against the world, and kept to the track as edges
/// are split, lengthened and taken up and stations removed.
///
/// The network, worked by hand: four straight edges 16,384 units long,
/// 256 apart (4 m, the least spacing), at y 4,096, 4,352, 4,608 and 4,864
/// from x 1,024 to 17,408. Edges 1 and 2 (rows 0 and 1) run east; edges 3
/// and 4 (rows 2 and 3) are built from their east end, so they run west,
/// and their members run against them along the corridor, which runs east
/// from x 1,024 (corridor chainage 0). Station A (1) has platforms from
/// 1,024 to 3,072 on edges 1 and 2, station B (2) from 13,312 to 15,360.
final class QuadTrackBindingTests: XCTestCase {
    typealias Member = QuadTrackBinding.Member
    typealias Face = QuadTrackBinding.StationFace

    static let rows: [Int64] = [4_096, 4_352, 4_608, 4_864]
    static let a = StationID(rawValue: 1), b = StationID(rawValue: 2)
    static let length: Int64 = 16_384
    static let one = QuadTrackBindingID(rawValue: 1), two = QuadTrackBindingID(rawValue: 2)

    static func world() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 20_480, height: 10_240),
                                  economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
                                  clock: GameClock(speed: .normal))
        for y in rows {
            try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: y))
            try world.buildTrackNode(at: WorldCoordinate(x: 17_408, y: y))
        }
        for row in 0..<4 {
            let west = TrackNodeID.node(2 * row + 1), east = TrackNodeID.node(2 * row + 2)
            try world.buildTrackEdge(from: row < 2 ? west : east, to: row < 2 ? east : west)
        }
        _ = try world.buildStation(named: "A", at: PlanPoint(x: 3_072, y: 8_192))
        _ = try world.buildStation(named: "B", at: PlanPoint(x: 15_360, y: 8_192))
        for edge in [TrackEdgeID.edge(1), .edge(2)] {
            try world.addTrackPlatform(a, on: edge, from: 1_024, to: 3_072)
            try world.addTrackPlatform(b, on: edge, from: 13_312, to: 15_360)
        }
        return world
    }

    /// Fast, stopping, stopping, fast (the fast pair outside). Edge 3's
    /// member is only the middle half of it: from 4,096 to 12,288 along
    /// it, x 13,312 back to 5,120, corridor 4,096 to 12,288.
    static func binding(_ id: QuadTrackBindingID = one) -> QuadTrackBinding {
        QuadTrackBinding(id: id, realLine: "test:QUAD", arrangement: .directionalExpressOuter, members: [
            Member(edge: .edge(4), slot: 3, range: 0...length, reversed: true, corridorStart: 0, corridorEnd: length),
            Member(edge: .edge(1), slot: 0, range: 0...length, corridorStart: 0, corridorEnd: length),
            Member(edge: .edge(2), slot: 1, range: 0...length, corridorStart: 0, corridorEnd: length, supportGroup: 1),
            Member(edge: .edge(3), slot: 2, range: 4_096...12_288, reversed: true, corridorStart: 4_096, corridorEnd: 12_288, supportGroup: 1),
        ], stationFaces: [
            Face(station: b, faceID: "B-1", edge: .edge(1), boardRule: .peakOnly),
            Face(station: a, faceID: "A-1", edge: .edge(1), islandID: "A-I", maxCars: 12),
            Face(station: a, faceID: "A-2", edge: .edge(2), islandID: "A-I"),
            Face(station: a, faceID: "A-4", edge: .edge(4), boardRule: .closed),
        ])
    }

    /// A six-track stretch with no line, no faces and one member: the
    /// first quarter of edge 3, touching (not overlapping) the binding's.
    static func sixTrack() -> QuadTrackBinding {
        QuadTrackBinding(id: two, arrangement: .byLineLocalLeft, trackCount: 6, members: [
            Member(edge: .edge(3), slot: 5, range: 0...4_096, reversed: true, corridorStart: 12_288, corridorEnd: length),
        ])
    }

    // MARK: - Holding

    func testABindingIsKeptInOrderAndShownToRenderers() throws {
        var world = try Self.world()
        XCTAssertEqual(world.quadTrackBindings, [])
        XCTAssertEqual(world.railwaySnapshot().quadTrackBindings, [])
        try world.registerQuadTrackBinding(Self.sixTrack())
        try world.registerQuadTrackBinding(Self.binding())
        XCTAssertEqual(world.quadTrackBindings.map(\.id), [Self.one, Self.two], "by ascending ID")
        let binding = try XCTUnwrap(world.quadTrackBinding(id: Self.one))
        XCTAssertEqual(binding.members.map(\.slot), [0, 1, 2, 3], "by slot")
        XCTAssertEqual(binding.stationFaces.map(\.faceID), ["A-1", "A-2", "A-4", "B-1"], "by station and face")
        XCTAssertEqual(binding.edges, [.edge(1), .edge(2), .edge(3), .edge(4)])
        XCTAssertNil(world.quadTrackBinding(id: QuadTrackBindingID(rawValue: 3)))
        // What renderers read is the world's, and every edge it names is
        // among the snapshot's edges.
        let snapshot = world.railwaySnapshot()
        XCTAssertEqual(snapshot.quadTrackBindings, world.quadTrackBindings)
        let edges = Set(snapshot.edges.map(\.edge.id))
        XCTAssertTrue(snapshot.quadTrackBindings.allSatisfy { $0.members.allSatisfy { edges.contains($0.edge) } && $0.stationFaces.allSatisfy { edges.contains($0.edge) } })
        // Removed, its track stays.
        try world.removeQuadTrackBinding(id: Self.two)
        XCTAssertEqual(world.quadTrackBindings, [Self.binding()])
        XCTAssertEqual(world.network.edges.count, 4)
        let before = world
        XCTAssertThrowsError(try world.removeQuadTrackBinding(id: Self.two)) { XCTAssertEqual($0 as? GameError, .invalidTrackGeometry) }
        XCTAssertEqual(world, before)
    }

    /// Each refusal names its problem, and the world is unchanged.
    func testABindingThatCannotBeIsRefused() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        let before = world
        func member(_ edge: Int = 3, slot: Int = 0, range: ClosedRange<Int64> = 0...4_096) -> Member {
            Member(edge: .edge(edge), slot: slot, range: range, corridorStart: 0, corridorEnd: 4_096)
        }
        func binding(_ members: [Member], id: Int = 2, tracks: Int = 4, faces: [Face] = [], realLine: String? = nil) -> QuadTrackBinding {
            QuadTrackBinding(id: QuadTrackBindingID(rawValue: id), realLine: realLine, arrangement: .directionalExpressInner, trackCount: tracks,
                             members: members, stationFaces: faces)
        }
        let id = Self.two
        let cases: [(QuadTrackBinding, QuadTrackBinding.Problem, GameError, String)] = [
            (binding([member(99)]), .unknownEdge(.edge(99)), .unknownTrackEdge(.edge(99)), "an edge the network does not have"),
            (binding([member()], faces: [Face(station: Self.a, faceID: "X", edge: .edge(98))]), .unknownEdge(.edge(98)), .unknownTrackEdge(.edge(98)), "a face's edge"),
            (binding([member()], faces: [Face(station: StationID(rawValue: 9), faceID: "X", edge: .edge(3))]), .unknownStation(StationID(rawValue: 9)),
             .unknownStation(StationID(rawValue: 9)), "a station the world does not have"),
            (binding([member(1, range: 0...(Self.length + 1))], id: 3), .rangeOutsideEdge(.edge(1)), .invalidTrackGeometry, "past the edge's end"),
            (binding([member(range: -1...4_096)]), .malformed(id), .invalidTrackGeometry, "before the edge's start"),
            (binding([member(range: 512...512)]), .malformed(id), .invalidTrackGeometry, "no length"),
            (binding([]), .malformed(id), .invalidTrackGeometry, "no members"),
            (binding([member()], id: 0), .malformed(QuadTrackBindingID(rawValue: 0)), .invalidTrackGeometry, "an ID below 1"),
            (binding([member()], tracks: 5), .malformed(id), .invalidTrackGeometry, "five tracks"),
            (binding([member(slot: 4)]), .invalidSlot(id, slot: 4), .invalidTrackGeometry, "slot 4 of four tracks"),
            (binding([member(slot: -1)], tracks: 6), .invalidSlot(id, slot: -1), .invalidTrackGeometry, "slot -1"),
            (binding([Member(edge: .edge(3), slot: 0, range: 0...4_096, corridorStart: 9, corridorEnd: 9)]), .malformed(id), .invalidTrackGeometry, "no corridor"),
            (binding([Member(edge: .edge(3), slot: 0, range: 0...4_096, corridorStart: 0, corridorEnd: 9, supportGroup: -1)]), .malformed(id), .invalidTrackGeometry,
             "a negative support group"),
            (binding([member()], faces: [Face(station: Self.a, faceID: "X", edge: .edge(3)), Face(station: Self.a, faceID: "X", edge: .edge(1))]),
             .malformed(id), .invalidTrackGeometry, "a face twice at a station"),
            (binding([member()], faces: [Face(station: Self.a, faceID: "", edge: .edge(3))]), .malformed(id), .invalidTrackGeometry, "a face with no name"),
            (binding([member()], faces: [Face(station: Self.a, faceID: "X", edge: .edge(3), maxCars: 0)]), .malformed(id), .invalidTrackGeometry, "no cars"),
            (binding([member()], realLine: ""), .malformed(id), .invalidTrackGeometry, "an empty line name"),
            (binding([member(), member(slot: 1, range: 2_048...6_144)]), .overlappingMembers(.edge(3)), .invalidTrackGeometry, "two of its own overlapping"),
            (binding([member(3, range: 4_000...4_200)]), .overlappingMembers(.edge(3)), .invalidTrackGeometry, "overlapping another binding's"),
            (binding([member(1, range: 100...200)], id: 1), .duplicateID(Self.one), .invalidTrackGeometry, "an ID registered"),
        ]
        for (refused, problem, error, label) in cases {
            XCTAssertEqual(world.quadTrackBindingProblem(refused), problem, label)
            XCTAssertThrowsError(try world.registerQuadTrackBinding(refused), label) { XCTAssertEqual($0 as? GameError, error, label) }
            XCTAssertEqual(world, before, "\(label): the world is unchanged")
        }
        // By itself against the network too.
        XCTAssertThrowsError(try binding([member(99)]).validate(in: world.network, stations: world.stations)) {
            XCTAssertEqual($0 as? QuadTrackBinding.Problem, .unknownEdge(.edge(99)))
        }
        XCTAssertNoThrow(try Self.binding().validate(in: world.network, stations: world.stations))
        // Touching is not overlapping, and six tracks have slots 4 and 5.
        XCTAssertNil(world.quadTrackBindingProblem(Self.sixTrack()))
        XCTAssertNil(world.quadTrackBindingProblem(binding([member(3, range: 0...4_096), member(3, slot: 1, range: 12_288...Self.length)], tracks: 6)))
        try world.registerQuadTrackBinding(Self.sixTrack())
        XCTAssertEqual(world.quadTrackBindings.count, 2)
    }

    // MARK: - Following the track

    /// Split, each member on the edge goes to its part by distance; one
    /// across the cut becomes two, its corridor cut in proportion, each
    /// keeping its slot, way and support. Faces go to the part with
    /// their station's platform.
    func testASplitEdgesMembersFollowByDistance() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        try world.registerQuadTrackBinding(Self.sixTrack())
        func parts(at node: TrackNodeID) throws -> (TrackEdgeID, TrackEdgeID) {
            let first = try XCTUnwrap(world.network.edges.first { $0.to == node }).id
            let second = try XCTUnwrap(world.network.edges.first { $0.from == node }).id
            return (first, second)
        }
        // Edge 1, whole in the binding, with A's platform on its first
        // half and B's on its second.
        let (e1a, e1b) = try parts(at: world.splitTrackEdge(.edge(1), at: 8_192))
        XCTAssertEqual([e1a, e1b].map { world.network.edge($0)?.length }, [8_192, 8_192])
        // Edge 3, built from its east end: the binding's member from 4,096
        // to 12,288 along it, and the six-track one from 0 to 4,096.
        let (e3a, e3b) = try parts(at: world.splitTrackEdge(.edge(3), at: 8_192))
        let binding = try XCTUnwrap(world.quadTrackBinding(id: Self.one))
        XCTAssertEqual(binding.members, [
            Member(edge: e1a, slot: 0, range: 0...8_192, corridorStart: 0, corridorEnd: 8_192),
            Member(edge: e1b, slot: 0, range: 0...8_192, corridorStart: 8_192, corridorEnd: Self.length),
            Member(edge: .edge(2), slot: 1, range: 0...Self.length, corridorStart: 0, corridorEnd: Self.length, supportGroup: 1),
            // Against its edge: the second part (x 9,216 back to 5,120)
            // is the corridor's first stretch.
            Member(edge: e3b, slot: 2, range: 0...4_096, reversed: true, corridorStart: 4_096, corridorEnd: 8_192, supportGroup: 1),
            Member(edge: e3a, slot: 2, range: 4_096...8_192, reversed: true, corridorStart: 8_192, corridorEnd: 12_288, supportGroup: 1),
            Member(edge: .edge(4), slot: 3, range: 0...Self.length, reversed: true, corridorStart: 0, corridorEnd: Self.length),
        ])
        XCTAssertEqual(binding.stationFaces.map(\.edge), [e1a, .edge(2), .edge(4), e1b], "A's on the first part, B's on the second")
        XCTAssertEqual(world.quadTrackBinding(id: Self.two)?.members,
                       [Member(edge: e3a, slot: 5, range: 0...4_096, reversed: true, corridorStart: 12_288, corridorEnd: Self.length)])
        XCTAssertNil(world.quadTrackBindingsProblem())
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world, world)
        XCTAssertEqual(world.railwaySnapshot().quadTrackBindings, world.quadTrackBindings)
    }

    /// The split by itself: the corridor is cut in proportion, rounded
    /// down; a part rounded shorter than the cut ends where it ends; a
    /// piece with no length goes.
    func testASplitCutsTheCorridorInProportion() {
        let binding = QuadTrackBinding(id: Self.one, arrangement: .byLineExpressLeft, members: [
            Member(edge: .edge(7), slot: 0, range: 1_000...5_000, corridorStart: 0, corridorEnd: 1_001),
            Member(edge: .edge(7), slot: 1, range: 1_000...5_000, reversed: true, corridorStart: 0, corridorEnd: 1_001),
            Member(edge: .edge(7), slot: 2, range: 1_999...2_000, corridorStart: 0, corridorEnd: 1),
        ], stationFaces: [Face(station: Self.a, faceID: "A", edge: .edge(7))])
        let split = binding.splitting(.edge(7), at: 2_000, into: .edge(8), length: 1_999, .edge(9), length: 3_000) { _ in .edge(9) }
        XCTAssertEqual(split.members, [
            Member(edge: .edge(8), slot: 0, range: 1_000...1_999, corridorStart: 0, corridorEnd: 250),
            Member(edge: .edge(9), slot: 0, range: 0...3_000, corridorStart: 250, corridorEnd: 1_001),
            Member(edge: .edge(9), slot: 1, range: 0...3_000, reversed: true, corridorStart: 0, corridorEnd: 751),
            Member(edge: .edge(8), slot: 1, range: 1_000...1_999, reversed: true, corridorStart: 751, corridorEnd: 1_001),
        ], "slot 2's piece on the first part was rounded away")
        XCTAssertEqual(split.stationFaces.map(\.edge), [.edge(9)])
        XCTAssertEqual(split.id, binding.id)
        XCTAssertEqual(split.arrangement, .byLineExpressLeft)
    }

    /// Decision 1433 (review L53 P3-3): a short corridor across a long
    /// edge's cut, whose share in proportion rounds down to nothing, still
    /// gives each piece of track at least 1 unit of it, either way along
    /// its edge; a corridor 1 unit long goes whole to the longer piece.
    /// Before, the first piece of each was dropped, and the track there
    /// was in no binding. The world holds the result.
    func testASplitNeverRoundsAPieceOfTrackOutOfTheCorridor() throws {
        var world = try Self.world()
        // From 7,000 along each edge to its end, cut at 8,192: 1,192 of
        // 9,384 units before the cut, so a corridor 3 long gave the first
        // piece 3 × 1,192 / 9,384 = 0 of it. Edge 4's member, from 0 to
        // 9,000, has most of its track before the cut.
        try world.registerQuadTrackBinding(QuadTrackBinding(id: Self.one, arrangement: .directionalExpressOuter, members: [
            Member(edge: .edge(1), slot: 0, range: 7_000...Self.length, corridorStart: 0, corridorEnd: 3),
            Member(edge: .edge(2), slot: 1, range: 7_000...Self.length, corridorStart: 0, corridorEnd: 1),
            Member(edge: .edge(3), slot: 2, range: 7_000...Self.length, reversed: true, corridorStart: 0, corridorEnd: 3, supportGroup: 1),
            Member(edge: .edge(4), slot: 3, range: 0...9_000, reversed: true, corridorStart: 0, corridorEnd: 1),
        ]))
        var parts: [(TrackEdgeID, TrackEdgeID)] = []
        for edge in 1...4 {
            let node = try world.splitTrackEdge(.edge(edge), at: 8_192)
            let first = try XCTUnwrap(world.network.edges.first { $0.to == node }).id
            let second = try XCTUnwrap(world.network.edges.first { $0.from == node }).id
            XCTAssertEqual([first, second].map { world.network.edge($0)?.length }, [8_192, 8_192])
            parts.append((first, second))
        }
        let binding = try XCTUnwrap(world.quadTrackBinding(id: Self.one))
        XCTAssertEqual(Set(binding.members), [
            Member(edge: parts[0].0, slot: 0, range: 7_000...8_192, corridorStart: 0, corridorEnd: 1),
            Member(edge: parts[0].1, slot: 0, range: 0...8_192, corridorStart: 1, corridorEnd: 3),
            // 1 unit cannot be cut in two: the longer piece keeps it.
            Member(edge: parts[1].1, slot: 1, range: 0...8_192, corridorStart: 0, corridorEnd: 1),
            // Against its edge: the first part holds the corridor's end.
            Member(edge: parts[2].0, slot: 2, range: 7_000...8_192, reversed: true, corridorStart: 2, corridorEnd: 3, supportGroup: 1),
            Member(edge: parts[2].1, slot: 2, range: 0...8_192, reversed: true, corridorStart: 0, corridorEnd: 2, supportGroup: 1),
            Member(edge: parts[3].0, slot: 3, range: 0...8_192, reversed: true, corridorStart: 0, corridorEnd: 1),
        ])
        XCTAssertNil(binding.formProblem())
        XCTAssertNoThrow(try binding.validate(in: world.network, stations: world.stations))
        XCTAssertNil(world.quadTrackBindingsProblem())
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world, world)
    }

    /// Decision 1433, the split by itself: a piece with track keeps at
    /// least 1 unit of the corridor; a corridor 1 unit long goes to the
    /// piece with more track; a piece a part was rounded too short to
    /// hold gives its corridor to the other.
    func testASplitKeepsEveryPieceOfTrackInTheCorridor() {
        let binding = QuadTrackBinding(id: Self.one, arrangement: .byLineExpressLeft, members: [
            Member(edge: .edge(7), slot: 0, range: 0...3_000, corridorStart: 0, corridorEnd: 1),
            Member(edge: .edge(7), slot: 1, range: 1_999...4_000, reversed: true, corridorStart: 10, corridorEnd: 20),
            Member(edge: .edge(7), slot: 2, range: 1_000...5_000, corridorStart: 0, corridorEnd: 2),
        ])
        let split = binding.splitting(.edge(7), at: 2_000, into: .edge(8), length: 1_999, .edge(9), length: 3_000) { _ in .edge(9) }
        XCTAssertEqual(split.members, [
            // 1,999 units of track before the cut against 1,000 after.
            Member(edge: .edge(8), slot: 0, range: 0...1_999, corridorStart: 0, corridorEnd: 1),
            // The first part ends at 1,999, where this member starts.
            Member(edge: .edge(9), slot: 1, range: 0...2_000, reversed: true, corridorStart: 10, corridorEnd: 20),
            // 2 × 1,000 / 4,000 rounds to 0; each piece keeps 1.
            Member(edge: .edge(8), slot: 2, range: 1_000...1_999, corridorStart: 0, corridorEnd: 1),
            Member(edge: .edge(9), slot: 2, range: 0...3_000, corridorStart: 1, corridorEnd: 2),
        ])
        XCTAssertNil(split.formProblem())
    }

    /// A lengthened platform loop's edges keep their IDs and grow at
    /// their ends: a member from an end still runs from it, the rest move
    /// with the growth at the `from` end, and one left with no length goes.
    func testMembersFollowAnEdgeThatGrew() {
        let binding = QuadTrackBinding(id: Self.one, arrangement: .directionalExpressOuter, members: [
            Member(edge: .edge(1), slot: 0, range: 0...1_000, corridorStart: 0, corridorEnd: 1_000),
            Member(edge: .edge(1), slot: 0, range: 1_000...3_000, corridorStart: 1_000, corridorEnd: 3_000),
            Member(edge: .edge(1), slot: 0, range: 3_000...4_000, corridorStart: 3_000, corridorEnd: 4_000),
            Member(edge: .edge(2), slot: 1, range: 0...4_000, corridorStart: 0, corridorEnd: 4_000),
        ])
        let grown = binding.following(grown: [.edge(1): (500, 250)], was: [.edge(1): 4_000], lengths: [.edge(1): 4_750])
        XCTAssertEqual(grown.members.map(\.range), [0...1_500, 1_500...3_500, 3_500...4_750, 0...4_000])
        let shrunk = binding.following(grown: [.edge(1): (-1_200, 0)], was: [.edge(1): 4_000], lengths: [.edge(1): 2_800])
        XCTAssertEqual(shrunk.members.map(\.range), [0...1_800, 1_800...2_800, 0...4_000])
        XCTAssertEqual(shrunk.members.map(\.corridorStart), [1_000, 3_000, 0], "the corridor is the corridor's")
    }

    /// An edge taken up leaves no member or face on it; a binding with no
    /// member left goes, and with it the key in the save. A station
    /// removed leaves no face of it.
    func testTakingUpTrackOrAStationLeavesNothingNamingIt() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        try world.registerQuadTrackBinding(Self.sixTrack())
        try world.removeTrackEdge(.edge(4))
        var binding = try XCTUnwrap(world.quadTrackBinding(id: Self.one))
        XCTAssertEqual(binding.members.map(\.slot), [0, 1, 2])
        XCTAssertEqual(binding.stationFaces.map(\.faceID), ["A-1", "A-2", "B-1"], "A's fenced face on edge 4 went with it")
        try world.removeStation(Self.b)
        binding = try XCTUnwrap(world.quadTrackBinding(id: Self.one))
        XCTAssertEqual(binding.stationFaces.map(\.faceID), ["A-1", "A-2"])
        XCTAssertEqual(binding.members.count, 3, "the track stays")
        try world.removeTrackEdge(.edge(3))
        XCTAssertNil(world.quadTrackBinding(id: Self.two), "its only member was on edge 3")
        XCTAssertEqual(world.quadTrackBinding(id: Self.one)?.edges, [.edge(1), .edge(2)])
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
        for edge in [TrackEdgeID.edge(1), .edge(2)] {
            for platform in world.network.platforms(on: edge) {
                try world.removeTrackPlatform(platform.station, on: edge, from: platform.start)
            }
            try world.removeTrackEdge(edge)
        }
        XCTAssertEqual(world.quadTrackBindings, [])
        XCTAssertEqual(world.railwaySnapshot().quadTrackBindings, [])
        let saved = String(decoding: try JSONEncoder().encode(SavedGame(world: world)), as: UTF8.self)
        XCTAssertFalse(saved.contains("quadTrackBindings"), "written only when there are some")
    }

    /// Decision 528's track left: a bought line removed leaves its track,
    /// and its binding with it while the track stands; bought again, the
    /// binding is the same; taken up, nothing names the track.
    func testALineRemovedLeavesItsBindingWithItsTrack() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        func buy(_ name: String) throws -> LineID {
            let line = try world.createLine(named: name, stops: [Self.a, Self.b]).id
            try world.setLineRuns(line, to: [LineRun(from: 0, to: 1, times: [LineRunTime(arrival: 600, departure: 600), LineRunTime(arrival: 900, departure: 900)])])
            try world.recordLineAcquisition(line: line, realLine: "test:QUAD", dailyRiders: 0, track: (1...4).map(TrackEdgeID.edge))
            return line
        }
        let first = try buy("Quad")
        try world.removeLine(first)
        XCTAssertEqual(world.leftTrack, [LeftTrack(realLine: "test:QUAD", edges: (1...4).map(TrackEdgeID.edge))])
        XCTAssertEqual(world.quadTrackBindings, [Self.binding()], "the track stands, so its binding does")
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
        _ = try buy("Again")
        XCTAssertEqual(world.leftTrack, [])
        XCTAssertEqual(world.quadTrackBindings, [Self.binding()])
        try world.removeTrackEdge(.edge(4))
        try world.removeTrackEdge(.edge(3))
        XCTAssertEqual(world.quadTrackBinding(id: Self.one)?.edges, [.edge(1), .edge(2)])
        XCTAssertEqual(world.acquisition(of: "test:QUAD")?.track, (1...4).map(TrackEdgeID.edge), "the purchase's own record is decision 528's")
        XCTAssertNil(world.quadTrackBindingsProblem())
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
    }

    // MARK: - Saved

    /// What a binding writes: keys left out where they hold what a binding
    /// without them reads as.
    func testABindingIsSavedAsWholeNumbers() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(String(decoding: try encoder.encode(Self.sixTrack()), as: UTF8.self),
                       #"{"arrangement":"byLineLocalLeft","id":2,"members":[{"corridorEnd":16384,"corridorStart":12288,"edge":3,"range":[0,4096],"reversed":true,"slot":5}],"trackCount":6}"#)
        let face = Face(station: Self.a, faceID: "A-1", edge: .edge(1), islandID: "A-I", maxCars: 12)
        XCTAssertEqual(String(decoding: try encoder.encode(face), as: UTF8.self), #"{"edge":1,"faceID":"A-1","islandID":"A-I","maxCars":12,"station":1}"#)
        for binding in [Self.binding(), Self.sixTrack()] {
            XCTAssertEqual(try JSONDecoder().decode(QuadTrackBinding.self, from: encoder.encode(binding)), binding)
        }
        func refuses(_ json: String, _ label: String) {
            XCTAssertThrowsError(try JSONDecoder().decode(QuadTrackBinding.self, from: Data(json.utf8)), label)
        }
        let member = #"{"corridorEnd":9,"corridorStart":0,"edge":3,"range":[0,9],"slot":0}"#
        func one(_ member: String, faces: String = "", realLine: String = "") -> String {
            #"{"arrangement":"byLineLocalLeft","id":2,"members":["# + member + "]" + faces + realLine + "}"
        }
        XCTAssertNoThrow(try JSONDecoder().decode(QuadTrackBinding.self, from: Data(one(member).utf8)))
        refuses(#"{"arrangement":"byLineLocalLeft","id":2,"members":[]}"#, "no members")
        refuses(one(member).replacingOccurrences(of: "byLineLocalLeft", with: "sideways"), "an arrangement there is not")
        refuses(one(member, faces: #","stationFaces":[]"#), "faces written with none")
        refuses(one(member, realLine: #","realLine":null"#), "an explicit null")
        refuses(one(member.replacingOccurrences(of: #""slot":0"#, with: #""slot":4"#)), "slot 4")
        refuses(one(member.replacingOccurrences(of: "[0,9]", with: "[0,9,10]")), "a range of three")
        refuses(one(member.replacingOccurrences(of: "[0,9]", with: "[9,0]")), "a range backwards")
        refuses(one(member.replacingOccurrences(of: #""slot""#, with: #""reversed":false,"slot""#)), "reversed written when not")
        refuses(one(member, faces: #","stationFaces":[{"boardRule":"open","edge":3,"faceID":"X","station":1}]"#), "open written")
    }

    /// A world reads its bindings only as it writes them: none without
    /// the key, never an empty list or `null`, by ascending ID, naming only
    /// edges and stations it has, overlapping nowhere.
    func testAWorldReadsOnlyBindingsItCouldHold() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        try world.registerQuadTrackBinding(Self.sixTrack())
        let data = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, world)
        func refuses(_ label: String, _ change: (inout [Any]?) -> Void) throws {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var saved = try XCTUnwrap(object["world"] as? [String: Any])
            var bindings = saved["quadTrackBindings"] as? [Any]
            change(&bindings)
            if let bindings { saved["quadTrackBindings"] = bindings } else { saved["quadTrackBindings"] = NSNull() }
            object["world"] = saved
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: object)), label)
        }
        try refuses("null") { $0 = nil }
        try refuses("empty") { $0 = [] }
        try refuses("out of order") { $0?.reverse() }
        try refuses("twice") { $0 = [$0![0], $0![0]] }
        try refuses("an edge it does not have") { bindings in
            var first = bindings![0] as! [String: Any]
            var members = first["members"] as! [[String: Any]]
            members[0]["edge"] = 99
            first["members"] = members
            bindings![0] = first
        }
        try refuses("a station it does not have") { bindings in
            var first = bindings![0] as! [String: Any]
            var faces = first["stationFaces"] as! [[String: Any]]
            faces[0]["station"] = 9
            first["stationFaces"] = faces
            bindings![0] = first
        }
        try refuses("past its edge") { bindings in
            var first = bindings![0] as! [String: Any]
            var members = first["members"] as! [[String: Any]]
            members[0]["range"] = [0, Self.length + 1]
            first["members"] = members
            bindings![0] = first
        }
        try refuses("overlapping") { bindings in
            var second = bindings![1] as! [String: Any]
            var members = second["members"] as! [[String: Any]]
            members[0]["range"] = [0, 4_097]
            second["members"] = members
            bindings![1] = second
        }
    }

    /// Version 129's fixture, saved before bindings, reads with none and
    /// writes none.
    func testAVersion129SaveHasNoBindings() throws {
        let url = SavedGameTests.fixtures.appendingPathComponent("v129-quad-track-lanes.json")
        let game = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: url))
        XCTAssertEqual(game.world.quadTrackBindings, [])
        XCTAssertEqual(game.world.railwaySnapshot().quadTrackBindings, [])
        let again = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        XCTAssertEqual(again["saveVersion"] as? Int, 132)
        XCTAssertNil((again["world"] as? [String: Any])?["quadTrackBindings"])
    }

    /// Version 130's fixture (`SaveFixtures/v130-quad-track-binding.json`):
    /// the four tracks with both bindings, three minutes in. It loads,
    /// keeps both bindings and runs on as the world it was saved from.
    func testTheVersion130SaveKeepsItsBindings() throws {
        var world = try Self.world()
        try world.registerQuadTrackBinding(Self.binding())
        try world.registerQuadTrackBinding(Self.sixTrack())
        try world.advance(ticks: 3)
        let url = SavedGameTests.fixtures.appendingPathComponent("v130-quad-track-binding.json")
        if ProcessInfo.processInfo.environment["QUAD_TRACK_BINDING_SAVE_NEW"] == "1" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try (encoder.encode(SavedGame(world: world)) + Data("\n".utf8)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 130)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.quadTrackBindings, [Self.binding(), Self.sixTrack()])
        XCTAssertEqual(loaded.railwaySnapshot().quadTrackBindings, loaded.quadTrackBindings)
        try loaded.advance(ticks: 10)
        try world.advance(ticks: 10)
        XCTAssertEqual(loaded, world)
    }
}
