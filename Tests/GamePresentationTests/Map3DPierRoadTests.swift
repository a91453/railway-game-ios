import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1052 (the road audit of 2026-11-29, `a91453/railway-assets-private-2`
/// `docs/audits/road-height-placement-2026-11-29/`, D3): a viaduct's pier
/// stood every span wherever that fell, 25 of them in a road's lanes in the
/// audit's scenes. A pier that would stand in a carriageway is moved along
/// its line, stood beside the road under a wider cap, or made a portal over
/// the road (`Map3DPierRoads`).
@MainActor
final class Map3DPierRoadTests: XCTestCase {
    /// A world 1,024 m square whose ground stands 20 m high, with a track
    /// along each of `lines` (scene z, metres) from x 64 m to 960 m, its
    /// rails' base 32 m over the sea: a viaduct, a pier every 32 m from
    /// x 80 m.
    private func viaductWorld(lines: [Int64]) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        for z in lines {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: z * 64, z: 32 * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind = .secondary, level: Int = 0) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// `roads` laid on `world` as a real map's are, its track over them,
    /// and its viaducts' piers stood.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        builder.addViaducts()
        return builder
    }

    /// How far each pier's foot stands from the middle line of `road`,
    /// seen from above, metres: the nearest first.
    private func gaps(of builder: Map3DScene.Builder, to road: Map3DBaseMap.Road) -> [Double] {
        builder.state.elevated.piers.map { pier in
            zip(road.points, road.points.dropFirst()).map { a, b in
                Map3DRoadBridges.nearest(Map3DBaseMap.Point(x: Double(pier.x), z: Double(pier.z)), a, b).distance
            }.min() ?? .infinity
        }.sorted()
    }

    /// With no road under it, every pier stands where its span puts it,
    /// and nothing is registered.
    func testAPierClearOfTheRoadsStandsWhereItDid() throws {
        let world = try viaductWorld(lines: [512])
        let open = built(world, roads: [])
        let beside = built(world, roads: [road([(100, 540), (900, 540)])])
        XCTAssertEqual(open.state.elevated.piers.count, 28)
        for (pier, x) in zip(open.state.elevated.piers, stride(from: Float(80), through: 944, by: 32)) {
            XCTAssertEqual(pier.x, x, accuracy: 0.01)
            XCTAssertEqual(pier.z, 512, accuracy: 0.01)
            XCTAssertEqual(pier.y, 20, accuracy: 0.01)
        }
        XCTAssertEqual(beside.state.elevated.piers.map(\.x), open.state.elevated.piers.map(\.x))
        XCTAssertEqual(beside.state.elevated.piers.map(\.z), open.state.elevated.piers.map(\.z))
        XCTAssertEqual(beside.state.crossings.count(.pierOnRoad), 0)
        XCTAssertTrue(beside.state.elevated.portals.isEmpty)
    }

    /// A road crossing under the line where a pier would stand (x 496 m):
    /// the pier is moved along the line, off the carriageway, the others
    /// stay, and the crossing is registered as the track's giving way.
    func testAPierInACrossingRoadIsMovedAlongTheLine() throws {
        let world = try viaductWorld(lines: [512])
        let crossing = road([(496, 300), (496, 724)])
        let builder = built(world, roads: [crossing])
        let piers = builder.state.elevated.piers
        XCTAssertEqual(piers.count, 28, "none lost, none added")
        // The secondary road's 4 m either side, and the wall pier's 0.8.
        let nearest = try XCTUnwrap(gaps(of: builder, to: crossing).first)
        XCTAssertGreaterThanOrEqual(nearest, 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertLessThanOrEqual(nearest, 6, "the nearest clear place, not further")
        XCTAssertEqual(piers.filter { abs($0.x - 496) > 8 }.count, 27)
        XCTAssertTrue(piers.allSatisfy { abs($0.z - 512) < 0.01 }, "still under its girder")
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 1)
        let registered = try XCTUnwrap(builder.state.crossings.near(Map3DBaseMap.Point(x: 496, z: 512), within: 1, kinds: [.pierOnRoad]).first)
        XCTAssertEqual(registered.gives, .rail)
        XCTAssertEqual(registered.ground, 20, accuracy: 0.01)
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
    }

    /// A pair's one pier under the middle of two tracks is moved as one.
    func testAPairsPierIsMovedAsOne() throws {
        let world = try viaductWorld(lines: [510, 514])
        let crossing = road([(496, 300), (496, 724)])
        let builder = built(world, roads: [crossing])
        XCTAssertEqual(builder.state.elevated.piers.count, 28, "one pier a pair")
        XCTAssertTrue(builder.state.elevated.piers.allSatisfy { abs($0.z - 512) < 0.01 }, "under the pair's middle")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: crossing).first), 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 1)
    }

    /// A lane running along under the line (3.5 m wide): each pier over it
    /// stands beside it, within the widened cap's reach.
    func testAPierOverALaneAlongTheLineStandsBesideIt() throws {
        let world = try viaductWorld(lines: [512])
        let lane = road([(290, 512), (710, 512)], kind: .service)
        let builder = built(world, roads: [lane])
        let over = builder.state.elevated.piers.filter { $0.x > 290 && $0.x < 710 }
        XCTAssertEqual(over.count, 13)
        for pier in over {
            XCTAssertGreaterThanOrEqual(abs(pier.z - 512), 1.75 + 1.1 + Float(Map3DPierRoads.clear) - 0.001, "off the lane")
            XCTAssertLessThanOrEqual(abs(pier.z - 512), Map3DViaduct.asideReach + 0.001, "its cap still reaches the girder")
        }
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 13)
    }

    /// A street running along under the line (8 m wide, the Wenhu Line
    /// over Muzha Road): each pier over it is a portal, a leg on each
    /// pavement.
    func testAPierOverAStreetAlongTheLineIsAPortal() throws {
        let world = try viaductWorld(lines: [512])
        let street = road([(290, 512), (710, 512)])
        let builder = built(world, roads: [street])
        XCTAssertEqual(builder.state.elevated.portals.count, 13)
        for portal in builder.state.elevated.portals {
            XCTAssertEqual(portal.left.x, portal.right.x, accuracy: 0.01)
            for foot in [portal.left, portal.right] {
                XCTAssertGreaterThanOrEqual(abs(foot.z - 512), 4 + Map3DPierRoads.leg + Float(Map3DPierRoads.clear) - 0.001, "off the carriageway")
                XCTAssertLessThanOrEqual(abs(foot.z - 512), 4 + 3, "on the pavement")
                XCTAssertEqual(foot.y, 20, accuracy: 0.01)
            }
            XCTAssertLessThan(min(portal.left.z, portal.right.z), 512)
            XCTAssertGreaterThan(max(portal.left.z, portal.right.z), 512)
        }
        // No foot in the street's lanes; the piers past its ends as before.
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: street).first), 4 + Double(Map3DPierRoads.leg) + Map3DPierRoads.clear - 0.001)
        XCTAssertEqual(builder.state.elevated.piers.count, 15 + 2 * 13)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 13)
        // The beam across at the girders' height: the street keeps what
        // room the girders give it.
        let meshes = Array(builder.meshes.values) + Array(builder.nearMeshes.values)
        let girderBottom = 32 + Map3DScene.railLift - Map3DScene.Builder.bedDrop - Map3DViaduct.railwayLook.girderDepth
        let under = Map3DTrenchTests.heights(over: 400, 512, in: meshes, colours: [Map3DPalette.concrete])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(under.min(), "the girder over the street"), girderBottom - Map3DPierRoads.beamDrop - 0.01)
    }

    /// A bridge's road over the line's piers is not on the ground: the
    /// piers under it stay.
    func testARoadOnADeckMovesNothing() throws {
        let world = try viaductWorld(lines: [512])
        let builder = built(world, roads: [road([(496, 300), (496, 724)], level: 1)])
        XCTAssertEqual(builder.state.elevated.piers.map(\.x), built(world, roads: []).state.elevated.piers.map(\.x))
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 0)
    }

    /// The foot's reach into a carriageway: a box seen along the way from
    /// the road's middle to it.
    func testAFootsDepthInACarriageway() {
        var roads = Map3DPierRoads()
        roads.add(Map3DBaseMap.Point(x: 0, z: 0), Map3DBaseMap.Point(x: 100, z: 0), half: 4)
        let forward = Map3DPoint(1, 0, 0)
        // Along the road, 1.1 m across: clear from 5.2 m.
        XCTAssertNil(roads.depth(of: Map3DPoint(50, 0, 5.3), forward: forward, halfAlong: 0.8, halfAcross: 1.1))
        XCTAssertEqual(try XCTUnwrap(roads.depth(of: Map3DPoint(50, 0, 4.2), forward: forward, halfAlong: 0.8, halfAcross: 1.1)), 1.0, accuracy: 0.001)
        // Turned across the road, its 0.8 m reaches towards it.
        XCTAssertNil(roads.depth(of: Map3DPoint(50, 0, 5.0), forward: Map3DPoint(0, 0, 1), halfAlong: 0.8, halfAcross: 1.1))
        // Past the road's end, its corner.
        XCTAssertNil(roads.depth(of: Map3DPoint(106, 0, 0), forward: forward, halfAlong: 0.8, halfAcross: 1.1))
        XCTAssertNotNil(roads.depth(of: Map3DPoint(104, 0, 0), forward: forward, halfAlong: 0.8, halfAcross: 1.1))
    }

    /// A point along a line from where it passes nearest another.
    func testAPointAlongALine() throws {
        let line = [Map3DPoint(0, 10, 0), Map3DPoint(10, 10, 0), Map3DPoint(10, 12, 10)]
        let on = try XCTUnwrap(Map3DViaducts.point(along: line, from: Map3DPoint(4, 0, 1), by: 8))
        XCTAssertEqual(on.point.x, 10, accuracy: 0.001)
        XCTAssertEqual(on.point.z, 2, accuracy: 0.001)
        XCTAssertEqual(on.point.y, 10.4, accuracy: 0.001)
        XCTAssertNil(Map3DViaducts.point(along: line, from: Map3DPoint(4, 0, 1), by: -5))
        XCTAssertNil(Map3DViaducts.point(along: line, from: Map3DPoint(4, 0, 1), by: 17))
    }

    /// Decision 1247: a pier standing just past a split piece boundary slides
    /// smoothly across onto its collinear preceding piece when the road blocks
    /// sliding further ahead.
    func testAPierNearASplitPieceEndSlidesAcrossToAdjacentPiece() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 64 * 64, y: 512 * 64, z: 32 * 64))
        let mid = try world.buildTrackNode(at: WorldCoordinate(x: 492 * 64, y: 512 * 64, z: 32 * 64))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 960 * 64, y: 512 * 64, z: 32 * 64))
        try world.buildTrackEdge(from: a, to: mid, structure: .automatic)
        try world.buildTrackEdge(from: mid, to: b, structure: .automatic)
        // Pier at x = 496 sits 4 m east of the split at x = 492. Blocking x = 496..506
        // forces the pier to slide west across x = 492 onto the first piece.
        let westRoad = road([(496, 300), (496, 724)])
        let eastRoad = road([(504, 300), (504, 724)])
        let builder = built(world, roads: [westRoad, eastRoad])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: westRoad).first), 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: eastRoad).first), 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 1)
    }

    /// Decision 1247: when a crossing road and a parallel lane intersect right
    /// under a pier so neither pure slide, pure aside, nor portal at the asked
    /// station clears both, sliding clear of the crossing road and stepping aside
    /// off the parallel lane keeps every pier out of all carriageways.
    func testAPierAtARoadIntersectionSlidesAndStandsBesideLane() throws {
        let world = try viaductWorld(lines: [512])
        let crossing = road([(496, 300), (496, 724)])
        let lane = road([(470, 509.5), (522, 509.5)], kind: .service)
        let builder = built(world, roads: [crossing, lane])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: crossing).first), 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: lane).first), 1.75 + 1.1 + Map3DPierRoads.clear - 0.001)
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 1)
    }
}
