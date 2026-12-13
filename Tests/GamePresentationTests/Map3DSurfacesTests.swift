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
    private func world(trackHeight: Int64, structure: TrackStructure = .automatic) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: Self.lineY, z: trackHeight * 64)) }
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: structure)
        return world
    }

    /// Decision 1434: ``world(trackHeight:structure:)`` with a station's
    /// platform along its track from 400 m to 600 m east.
    private func platformWorld(trackHeight: Int64, structure: TrackStructure) throws -> GameWorld {
        var world = try world(trackHeight: trackHeight, structure: structure)
        let edge = try XCTUnwrap(world.railwaySnapshot().edges.first?.edge.id)
        let station = try world.buildStation(named: "Middle", at: PlanPoint(x: 500 * 64, y: Self.lineY + 20 * 64)).id
        try world.addTrackPlatform(station, on: edge, from: 336 * 64, to: 536 * 64)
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

    /// ``built(_:roads:)`` with the platforms laid after the track, as a
    /// real map's scene lays them (decision 1434).
    private func builtWithPlatforms(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        return builder
    }

    /// Decision 1434: a minor road along the track each side, its bed
    /// 1 m off where a side platform's back edge stands (its edge
    /// ``Map3DScene/Builder/platformEdge`` and its width
    /// ``Map3DScene/Builder/platformWidth`` from the rails' middle), from
    /// 300 m to 700 m east.
    private var roadsBesidePlatforms: [Map3DBaseMap.Road] {
        let back = Double(Map3DScene.Builder.platformEdge + Map3DScene.Builder.platformWidth)
        let middle = back + 1 + Map3DRoadBed.half(.minor, ramp: false)
        return [-1.0, 1].map { side in road([(300, 512 + side * middle), (700, 512 + side * middle)], kind: .minor) }
    }

    /// Decision 1434: a road along a platform laid on the ground is
    /// registered beside it, at its back edge, every
    /// ``Map3DCrossings/besideSpacing`` or less along it, with the
    /// platform's line's height and the road's bed's, neither having
    /// given way; the road across the track from it is not.
    func testARoadBesideAGroundPlatformIsRegistered() throws {
        var builder = builtWithPlatforms(try platformWorld(trackHeight: 20, structure: .surface), roads: roadsBesidePlatforms)
        let laid = builder.state.platforms.laidPlatforms
        XCTAssertEqual(laid.count, 1, "one side platform")
        let platform = try XCTUnwrap(laid.first)
        XCTAssertEqual(platform.structure, .surface)
        XCTAssertFalse(platform.island)
        let side: Double = platform.offset >= 0 ? 1 : -1, back = Double(abs(platform.offset) + platform.width / 2)
        let roadZ = 512 + side * (back + 1 + Map3DRoadBed.half(.minor, ramp: false))
        let beside = builder.state.crossings.crossings.filter { $0.kind == .roadBesidePlatform }
        XCTAssertEqual(builder.state.crossings.count(.roadBesidePlatform), beside.count)
        // 200 m along: where the road comes beside it and every 20 to 24 m on.
        XCTAssertGreaterThanOrEqual(beside.count, 9)
        XCTAssertLessThanOrEqual(beside.count, 11)
        for crossing in beside {
            XCTAssertEqual(crossing.point.z, 512 + side * back, accuracy: 0.05, "on the platform's back edge, on its side")
            XCTAssertGreaterThanOrEqual(crossing.point.x, 399.5)
            XCTAssertLessThanOrEqual(crossing.point.x, 600.5)
            XCTAssertEqual(crossing.rail, try XCTUnwrap(platform.line.first).y, accuracy: 0.01, "the platform's line")
            XCTAssertEqual(crossing.ground, builder.roadGround(at: Map3DBaseMap.Point(x: crossing.point.x, z: roadZ), along: (1, 0), onDeck: false),
                           accuracy: 0.01, "the road's bed")
            XCTAssertEqual(crossing.ground, 20, accuracy: 0.2)
            XCTAssertEqual(crossing.gives, .neither)
            XCTAssertNil(crossing.how)
        }
        let xs = beside.map(\.point.x).sorted()
        for (a, b) in zip(xs, xs.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b - a, Map3DCrossings.besideSpacing - 0.01, "not registered again sooner")
            XCTAssertLessThanOrEqual(b - a, Map3DCrossings.besideSpacing + Map3DCrossings.besideStep + 0.01, "nor later")
        }
        // Found from anywhere along the platform within the spacing.
        for x in stride(from: 400.0, through: 600, by: 5) {
            XCTAssertFalse(builder.state.crossings.near(Map3DBaseMap.Point(x: x, z: 512 + side * back), within: Map3DCrossings.besideSpacing,
                                                        kinds: [.roadBesidePlatform]).isEmpty, "at \(x) m")
        }
        // Only the beside: nothing else registered for it.
        XCTAssertEqual(builder.state.crossings.count(.levelCrossing) + builder.state.crossings.count(.pierOnRoad)
                       + builder.state.crossings.count(.tramOnRoad), 0)
    }

    /// Decision 1434: no road is registered beside a platform on a
    /// viaduct over it, nor beside one on the ground with the roads far
    /// off or across it (a road across the track meets it, as decision
    /// 391 takes it).
    func testNoRoadBesideARaisedPlatformOrAFarRoad() throws {
        let raised = builtWithPlatforms(try platformWorld(trackHeight: 30, structure: .elevated), roads: roadsBesidePlatforms)
        XCTAssertFalse(raised.state.platforms.laidPlatforms.isEmpty)
        XCTAssertTrue(raised.state.platforms.laidPlatforms.allSatisfy { $0.structure == .elevated })
        XCTAssertEqual(raised.state.crossings.count(.roadBesidePlatform), 0, "on a viaduct")
        let far = [road([(300, 452), (700, 452)], kind: .minor), road([(300, 572), (700, 572)], kind: .minor),
                   road([(605, 300), (605, 724)], kind: .minor)]
        let ground = builtWithPlatforms(try platformWorld(trackHeight: 20, structure: .surface), roads: far)
        XCTAssertEqual(ground.state.platforms.laidPlatforms.count, 1)
        XCTAssertEqual(ground.state.crossings.count(.roadBesidePlatform), 0, "the roads 60 m off, and one across the track past its end")
    }

    /// Decision 1434: of platforms laid along a road, only one on the
    /// ground and not an island's half has the road registered beside
    /// it; in a tunnel, on a viaduct or a bridge, or an island's half,
    /// none. One 380 m long is registered no more than once every
    /// ``Map3DCrossings/besideSpacing``, however finely its line runs.
    func testOnlyAGroundSidePlatformRegistersAndNotOverAndOver() throws {
        var builder = builtWithPlatforms(try world(trackHeight: 20), roads: roadsBesidePlatforms)
        XCTAssertEqual(builder.state.crossings.count(.roadBesidePlatform), 0, "no platform")
        let line = stride(from: 310.0, through: 690, by: 2).map { Map3DPoint(Float($0), 20 + Map3DScene.railLift, 512) }
        let offset = -(Map3DScene.Builder.platformEdge + Map3DScene.Builder.platformWidth / 2)
        func laid(_ structure: TrackStructure, island: Bool = false, onDeck: Bool = false) -> Map3DScene.Builder.LaidPlatform {
            Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 1), line: line, offset: offset, width: Map3DScene.Builder.platformWidth,
                                            structure: structure, island: island, onDeck: onDeck)
        }
        let none = [laid(.tunnel), laid(.elevated, onDeck: true), laid(.bridge), laid(.surface, island: true)]
        builder.registerRoadsBesidePlatforms(none[...])
        XCTAssertEqual(builder.state.crossings.count(.roadBesidePlatform), 0, "in a tunnel, raised or an island's half")
        builder.registerRoadsBesidePlatforms([laid(.surface)][...])
        let beside = builder.state.crossings.crossings.filter { $0.kind == .roadBesidePlatform }
        let length = 380.0
        XCTAssertGreaterThanOrEqual(beside.count, Int(length / Map3DCrossings.besideSpacing) - 1)
        XCTAssertLessThanOrEqual(beside.count, Int(length / Map3DCrossings.besideSpacing) + 1)
        XCTAssertTrue(beside.allSatisfy { abs($0.point.z - (512 + Double(offset) - Double(Map3DScene.Builder.platformWidth) / 2)) < 0.05 })
        XCTAssertEqual(beside.first?.point.x ?? 0, 310, accuracy: 0.01, "where the road comes beside it")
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
