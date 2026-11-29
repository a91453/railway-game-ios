import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1051 (the road and rail height plan, phase 2: 「規則分開，查高
/// 共用」): the shared height lookups (``Map3DSurfaces``) answer what the
/// road and the track are drawn on, and every crossing of a road and the
/// track a scene lays is registered (``Map3DCrossings``) as it was ruled.
final class Map3DSurfacesTests: XCTestCase {
    private static let lineY: Int64 = 32_768
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A world 1,024 m square whose ground stands 20 m high, with track
    /// along z = 512 m from 64 m to 960 m, its rails' base `trackHeight`
    /// metres over the sea (as ``Map3DRoadBridgeTests``' world).
    private func world(trackHeight: Int64) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: Self.lineY, z: trackHeight * 64)) }
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        return world
    }

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .secondary) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// `roads` laid on `world` as a real map's are, with its track and
    /// its level crossings.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        builder.addRealLevelCrossings()
        return builder
    }

    /// A road's surface is its bed (or the drawn ground) and its rise, as
    /// its strips are laid: on its bridge's deck over the track, on its
    /// bed on the ground, the terrain off every road; and the road drawn
    /// stands its own lift over it.
    func testARoadsSurfaceIsItsGroundAndItsRise() throws {
        var builder = built(try world(trackHeight: 20),
                            roads: [road([(512, 300), (512, 470)]), road([(512, 470), (512, 554)], level: 1), road([(512, 554), (512, 724)])])
        let along = (x: 0.0, z: 1.0)
        for z in stride(from: 310.0, through: 714, by: 6) {
            let p = Map3DBaseMap.Point(x: 512, z: z), onDeck = z > 470 && z < 554
            let surface = builder.roadSurface(at: p, along: along, onDeck: onDeck)
            let raised = builder.roadRise(at: p, along: along, onDeck: onDeck)
            XCTAssertEqual(surface.height, builder.roadGround(at: p, along: along, onDeck: onDeck) + raised.rise, "at \(z)")
            XCTAssertEqual(surface.kind == .deck, raised.onBridge, "at \(z)")
        }
        let over = builder.roadSurface(at: Map3DBaseMap.Point(x: 512, z: 512), along: along, onDeck: true)
        XCTAssertEqual(over.kind, .deck)
        XCTAssertGreaterThanOrEqual(over.height, 20 + Map3DScene.railLift - Map3DScene.Builder.bedDrop + Map3DRoadBridges.overTrack)
        let drawn = Map3DTrenchTests.heights(over: 512, 512, in: Array(builder.meshes.values) + Array(builder.nearMeshes.values),
                                             colours: [Map3DPalette.road(.secondary)]).max()
        XCTAssertEqual(try XCTUnwrap(drawn), over.height + Map3DScene.Builder.lift(of: .secondary), accuracy: 0.05, "the deck as drawn")
        XCTAssertEqual(builder.roadSurface(at: Map3DBaseMap.Point(x: 512, z: 320), along: along, onDeck: false),
                       Map3DSurfaces.Surface(height: 20, kind: .roadbed))
        XCTAssertEqual(builder.roadSurface(at: Map3DBaseMap.Point(x: 200, z: 200), along: nil, onDeck: false),
                       Map3DSurfaces.Surface(height: builder.drawnGround(x: 200, z: 200), kind: .terrain))
    }

    /// The trench of track 10 m under the ground holds the points beside
    /// it at its floor's height, and none away from it.
    func testACuttingHoldsItsFloor() throws {
        let builder = built(try world(trackHeight: 10), roads: [])
        let cutting = try XCTUnwrap(builder.cutting(at: Map3DBaseMap.Point(x: 500, z: 512)))
        XCTAssertTrue(cutting.ofTrack)
        XCTAssertEqual(cutting.floor, 10 + Map3DScene.railLift - Map3DScene.Builder.bedDrop - Map3DTrenches.floorDrop, accuracy: 0.01)
        XCTAssertEqual(abs(cutting.along.x), 1, accuracy: 0.01, "along the track")
        XCTAssertNil(builder.cutting(at: Map3DBaseMap.Point(x: 500, z: 300)))
    }

    /// Each road crossing the track is registered as decision 391 ruled
    /// it, at the crossing, with the rails' and the ground's heights, and
    /// which of the two gave way; one on the level as the level crossing
    /// laid there.
    func testEachCrossingIsRegisteredAsItWasRuled() throws {
        let expected: [Int64: Map3DRoadBridges.Crossing] = [10: .overDeepCutting, 18: .overCutting, 20: .level, 22: .overEmbankment, 32: .underViaduct]
        for height in [Int64(10), 18, 20, 22, 26, 28, 32] {
            let builder = built(try world(trackHeight: height), roads: [road([(500, 300), (500, 724)]), road([(100, 300), (400, 300)])])
            let ruled = builder.state.roadBridges.crossings.filter { $0.key != .alongside }
            XCTAssertEqual(ruled.values.reduce(0, +), 1, "track at \(height) m: \(ruled)")
            let how = try XCTUnwrap(ruled.keys.first)
            if let want = expected[height] { XCTAssertEqual(how, want, "track at \(height) m") }
            let crossings = builder.state.crossings
            let found = crossings.near(Map3DBaseMap.Point(x: 500, z: 512), within: 3)
            XCTAssertEqual(found.count, 1, "track at \(height) m")
            let crossing = try XCTUnwrap(found.first)
            XCTAssertEqual(crossing.point.x, 500, accuracy: 0.5)
            XCTAssertEqual(crossing.ground, 20, accuracy: 0.01)
            switch how {
            case .level:
                XCTAssertEqual(crossing.kind, .levelCrossing, "track at \(height) m")
                XCTAssertEqual(crossing.gives, .road)
                XCTAssertNil(crossing.how)
                XCTAssertEqual(crossings.count(.levelCrossing), builder.state.streets.crossings.count)
                XCTAssertEqual(crossing.rail, try XCTUnwrap(builder.state.streets.crossings.first).point.y)
            case .underViaduct, .underEmbankment:
                XCTAssertEqual(crossing.kind, .roadUnderTrack, "track at \(height) m")
                XCTAssertEqual(crossing.gives, how == .underViaduct ? .neither : .rail)
            case .overDeepCutting, .overCutting, .overEmbankment:
                XCTAssertEqual(crossing.kind, .roadOverTrack, "track at \(height) m")
                XCTAssertEqual(crossing.gives, how == .overDeepCutting ? .neither : .road)
            case .alongside:
                XCTFail("along the track")
            }
            if how != .level {
                XCTAssertEqual(crossing.how, how)
                XCTAssertEqual(crossing.rail, Float(height) + Map3DScene.railLift, accuracy: 0.01, "the rails' height")
                XCTAssertEqual(crossings.count(.levelCrossing), 0, "track at \(height) m")
            }
            // The road along the track crosses nothing.
            XCTAssertTrue(crossings.near(Map3DBaseMap.Point(x: 250, z: 300), within: 100).isEmpty)
        }
    }

    /// Decision 391's ruling, moved to ``Map3DCrossings``: along the track
    /// first, then a viaduct, a height that is no number on the level, and
    /// a trench asked of only where its rim reaches.
    func testTheRulingOfARoadMeetingTheTrack() {
        func ruled(sine: Float = 1, viaduct: Bool = false, bed: Float, inTrench: Bool = false) -> Map3DRoadBridges.Crossing {
            Map3DCrossings.roadMeetsTrack(sine: sine, viaduct: viaduct, bed: bed, ground: 20, roadLift: 0.3) { inTrench }
        }
        XCTAssertEqual(ruled(sine: 0.4, viaduct: true, bed: 40), .alongside)
        XCTAssertEqual(ruled(viaduct: true, bed: .nan), .underViaduct)
        XCTAssertEqual(ruled(bed: .nan), .level)
        XCTAssertEqual(ruled(bed: 20 - Map3DRoadBridges.overTrack), .overDeepCutting)
        XCTAssertEqual(ruled(bed: 18, inTrench: true), .overCutting)
        XCTAssertEqual(ruled(bed: 18), .level, "no trench there")
        XCTAssertEqual(ruled(bed: 21.5), .overEmbankment)
        XCTAssertEqual(ruled(bed: 20 + Map3DRoadBridges.underViaduct + 0.31), .underEmbankment)
        var asked = false
        _ = Map3DCrossings.roadMeetsTrack(sine: 1, viaduct: false, bed: 30, ground: 20, roadLift: 0.3) { asked = true; return true }
        XCTAssertFalse(asked, "no trench asked of where the bed stands over its rim")
    }
}
