import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// BRIDGE-LANDMARK-DECK: a landmark road bridge
/// (``Map3DLandmarkRegistration/deck``) stands with its road level with the
/// drawn ground at its ends, and the real map's own bridge under it is
/// left out (``Map3DBaseMap/leavingOut(_:)``).
final class Map3DLandmarkBridgeDeckTests: XCTestCase {
    /// The owner's IMG_5675 (2026-11-27): Rovaniemi's Lumberjack's Candle
    /// stood on the lowest ground under its corners, its road 4–5 m over
    /// the banks' roads, the map's own bridge drawn under it. Its road now
    /// meets the banks, and the map's bridge is gone.
    func testTheCandleBridgesRoadMeetsTheBanks() throws {
        let ground = try OverseasGround(city: .rovaniemi, pack: XCTUnwrap(HongKongRailwaysTests.pack(.rovaniemi)))
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let bridge = Map3DRovaniemiCandleBridge.registration
        let deck = try XCTUnwrap(bridge.deck)
        let at = frame.worldPosition(latitude: bridge.latitude, longitude: bridge.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), half = 400.0
        let region = WorldRegion(minX: at.x - half * metre, minY: at.y - half * metre, maxX: at.x + half * metre, maxY: at.y + half * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: bridge.model(full: true), deck: deck))
        XCTAssertGreaterThan(hypot(ends[0].x - ends[1].x, ends[0].y - ends[1].y), 290, "the deck's two ends")
        let banks = ends.map { builder.drawnGround(x: $0.x, z: -$0.y) }
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(bridge.id))
        let road = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.arcade && hypot($0.x, $0.z) < 170 }
        let top = try XCTUnwrap(road.map(\.y).max())
        for bank in banks { XCTAssertEqual(top, bank, accuracy: 1.5, "its road against a bank's ground") }

        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        func near(_ points: [Map3DBaseMap.Point]) -> Bool {
            hypot((points[0].x + points[points.count - 1].x) / 2, (points[0].z + points[points.count - 1].z) / 2) < 100
        }
        XCTAssertGreaterThanOrEqual(map.roads.filter { $0.bridgeLevel > 0 && near($0.points) }.count, 2, "the map's bridge over the Kemijoki")
        let left = map.leavingOut(builder.landmarkDecks(frame: frame))
        XCTAssertTrue(left.roads.filter { $0.bridgeLevel > 0 && near($0.points) }.isEmpty)
        XCTAssertTrue(left.bridges.filter { near($0.points) }.isEmpty)
        XCTAssertEqual(left.roads.filter { $0.bridgeLevel == 0 }.count, map.roads.filter { $0.bridgeLevel == 0 }.count, "the roads on the ground stay")
        XCTAssertLessThan(map.roads.count - left.roads.count, 6, "only the bridge under it")
    }

    // MARK: Decision 2237: over the water, the roads onto it

    /// A bridge landmark's surroundings as the scene lays them: the whole
    /// map's water level, the map's own bridge left out, the roads' beds.
    private struct Laid {
        var builder: Map3DScene.Builder
        let frame: RealWorldFrame
        let map: Map3DBaseMap
        let left: Map3DBaseMap
    }

    private static let taiwanWater = Result {
        try WaterGrid(data: Data(contentsOf: BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_water.json")))
    }

    /// `half` metres round `landmark`, or round a point `off` metres east
    /// and south of it, its middle the scene's origin either way. Taiwan's
    /// 64 m grid lies `shift` metres off the bridge.
    private static func laid(_ landmark: Map3DLandmarkRegistration, half: Double = 450, off: (east: Double, south: Double) = (0, 0),
                             shift: Double = 0) throws -> Laid {
        var world: GameWorld
        let heights: HeightGrid?, water: WaterGrid?, cities: [Data]
        if landmark.map == "taiwan" {
            world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + shift / 111_000,
                                                                      longitudeDegrees: landmark.longitude + shift / 101_000)))
            (heights, water, cities) = try (Map3DPlacementAuditLandmarksTests.taiwanHeights.get(), taiwanWater.get(), [])
        } else {
            let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get()
            world = GameWorld.newOverseasGame(ground)
            (heights, water, cities) = (ground.heights, ground.water, ground.baseMaps)
        }
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let x = at.x + off.east * metre, y = at.y + off.south * metre
        let region = WorldRegion(minX: x - half * metre, minY: y - half * metre, maxX: x + half * metre, maxY: y + half * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
        builder.state.water.grid = water
        let snapshot = world.railwaySnapshot()
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        let tiles = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: cities)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        let left = map.leavingOut(builder.landmarkDecks(frame: frame))
        builder.state.roadGrade = builder.gradeMotorways(of: left)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.state.roadBed = builder.roadBed(of: left)
        return Laid(builder: builder, frame: frame, map: map, left: left)
    }

    /// How high `landmark`'s 0 stands, its middle at the scene's origin.
    private static func foot(_ landmark: Map3DLandmarkRegistration, _ builder: inout Map3DScene.Builder) -> Float {
        let model = landmark.model(full: true)
        let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
        return builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                       deck: landmark.deck, registration: landmark).ground
    }

    private static let bridges = Map3DLandmarkRegistry.landmarks.filter { $0.deck != nil && Map3DPlacementAuditLandmarksTests.hasGround($0) }

    /// The owner's report (2026-12-26): Togetsukyo lay on the Katsura, its
    /// ten piers under it, for its ends were set on the water's 64 m cells;
    /// the roads ended 6 and 8 m over it. Its deck is on the banks now, its
    /// piers stand in the river, and the built mesh does both.
    func testTogetsukyoStandsOverTheKatsura() throws {
        let bridge = Map3DKyotoTogetsukyo.registration, deck = try XCTUnwrap(bridge.deck)
        var laid = try Self.laid(bridge)
        let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: bridge.model(full: true), deck: deck))
        let water = laid.builder.drawnGround(x: 0, z: 0), banks = ends.map { laid.builder.bankGround(x: $0.x, z: -$0.y) }
        for end in ends { XCTAssertEqual(laid.builder.drawnGround(x: end.x, z: -end.y), water, accuracy: 0.01, "its ends are in the water's cells") }
        let road = Self.foot(bridge, &laid.builder) + deck
        print("DECISION-2237 Togetsukyo: water \(water), banks \(banks), deck \(road)")
        XCTAssertGreaterThan(road, water + 5.3, "its deck over the river as over its bed")
        XCTAssertEqual(road, (banks[0] + banks[1]) / 2, accuracy: 0.01)
        for bank in banks { XCTAssertEqual(road, bank, accuracy: 1.2) }

        XCTAssertTrue(laid.builder.addHongKongLandmarks(frame: laid.frame).contains(bridge.id))
        for meshes in [laid.builder.nearMeshes, laid.builder.farMeshes] {
            let vertices = meshes.values.flatMap(\.vertices).filter { abs($0.z) < 70 && abs($0.x) < 14 }
            XCTAssertLessThan(try XCTUnwrap(vertices.map(\.y).min()), water, "its piers end over the water")
            XCTAssertGreaterThan(vertices.filter { $0.y > water + 1 && $0.y < water + 5 }.count, 100, "its piers are under it")
            // Its pavements, the length of the deck.
            let pavements = vertices.filter { $0.color == Map3DPalette.concrete && $0.y > road - 1 }
            XCTAssertGreaterThan(try XCTUnwrap(pavements.map(\.y).min()), water + 5, "its deck is in the water")
        }
    }

    /// Every bridge landmark: its deck over the water between its ends and
    /// nowhere lower than it stood on the drawn ground; no pier or abutment
    /// ends in the air, near or far. Bitan's on four of the ways the 64 m
    /// grid may lie under it.
    func testNoDeckIsUnderWaterAndNoPierHangs() throws {
        XCTAssertGreaterThanOrEqual(Self.bridges.count, 9)
        for bridge in Self.bridges {
            for shift in bridge.map == "taiwan" ? [0.0, 16, 32, 48] : [0] {
                var laid = try Self.laid(bridge, half: 300, shift: shift)
                let deck = try XCTUnwrap(bridge.deck), model = bridge.model(full: true), name = "\(bridge.id) \(shift)"
                let ends = try XCTUnwrap(bridge.levelDeckEnds ?? Map3DScene.Builder.deckEnds(of: model, deck: deck)), ground = Self.foot(bridge, &laid.builder)
                let drawn = ends.map { laid.builder.drawnGround(x: $0.x, z: -$0.y) }
                XCTAssertGreaterThanOrEqual(ground, max((drawn[0] + drawn[1]) / 2 - deck, bridge.baseHeight) - bridge.sink - 0.01, name)
                let grid = laid.builder.groundGrid()
                var over = Float.infinity
                for step in 0...32 {
                    let t = Float(step) / 32, x = ends[0].x + (ends[1].x - ends[0].x) * t, y = ends[0].y + (ends[1].y - ends[0].y) * t
                    if let water = grid.waterLevel(x: x, z: -y, world: laid.builder.world) { over = min(over, ground + deck - water) }
                }
                XCTAssertGreaterThanOrEqual(over, 0, "\(name): its deck under water")
                for full in [true, false] {
                    let own = bridge.model(full: full), stood = laid.builder.reachingGround(own, centre: .zero, ground: ground)
                    let foot = try XCTUnwrap(own.vertices.map(\.z).min())
                    var hangs: Float = 0, moved = 0
                    for (before, after) in zip(own.vertices, stood.vertices) {
                        XCTAssertEqual(SIMD2(before.x, before.y), SIMD2(after.x, after.y))
                        if before.z != after.z { moved += 1 }
                        guard before.z <= foot + Map3DScene.Builder.bridgeFootBand else { XCTAssertEqual(before.z, after.z, name); continue }
                        hangs = max(hangs, ground + after.z - laid.builder.drawnGround(x: after.x, z: -after.y))
                    }
                    print("DECISION-2237 \(name) \(full ? "near" : "far"): deck \(ground + deck), \(over) m over its water, \(moved) of its feet let down")
                    // Within the band the foot is read in.
                    XCTAssertLessThanOrEqual(hangs, Map3DScene.Builder.bridgeFootBand, "\(name) \(full): a foot in the air")
                }
            }
        }
    }

    /// The roads onto Togetsukyo, the Candle, the Tenmon Bridge and Bitan's
    /// end at their decks' height, where the map's own bridge began, and
    /// climb to them as measured (rounded up): the Tenmon Bridge's west
    /// road goes over the hill beside it, 45 % without the bridge.
    func testTheRoadsComeOntoTheDecks() throws {
        for (id, roads, steepest) in [("kansai-kyoto-togetsukyo", 2, Float(0.10)), ("rovaniemi-candle-bridge", 4, 0.15),
                                      ("jp-bridges-tenmon", 2, 0.65), ("tw-bitan-bridge", 1, 0.16), ("jp-landmark-shin-aso-ohashi", 2, 0.13)] {
            let bridge = try XCTUnwrap(Map3DLandmarkRegistry.registration(id))
            var laid = try Self.laid(bridge)
            let bed = laid.builder.state.roadBed, foot = Self.foot(bridge, &laid.builder)
            XCTAssertEqual(bed.deckEnds.count, roads, id)
            // Each end of the map's bridge that was left out has its road.
            for gone in laid.map.bridges where !laid.left.bridges.contains(where: { $0.points == gone.points }) {
                for end in [gone.points[0], gone.points[gone.points.count - 1]] {
                    XCTAssertTrue(bed.deckEnds.contains { hypot($0.x - end.x, $0.z - end.z) < 1 }, "\(id): no road at \(end)")
                }
            }
            var most: Float = 0
            for end in bed.deckEnds {
                // Decision 2300: of a climbing deck, its nearer end's height.
                let level = foot + (bridge.deckEnds.min { hypot(Double($0.east) - end.x, Double($0.north) + end.z) < hypot(Double($1.east) - end.x, Double($1.north) + end.z) }?.height ?? bridge.deck ?? 0)
                let piece = try XCTUnwrap(bed.pieces.first { piece in !piece.onBridge && [piece.points[0], piece.points[piece.points.count - 1]].contains { hypot($0.x - end.x, $0.z - end.z) < 0.01 } })
                let starts = hypot(piece.points[0].x - end.x, piece.points[0].z - end.z) < 0.01, length = piece.distances[piece.distances.count - 1]
                func height(_ metres: Double) -> Float {
                    Map3DRoadBed.level(along: piece.along, levels: piece.levels, at: starts ? metres : length - metres) + piece.lift
                }
                XCTAssertEqual(height(0), level, accuracy: 0.05, "\(id): the road against the deck")
                for metres in stride(from: 0.0, to: min(length, 120) - 4, by: 4) { most = max(most, abs(height(metres + 4) - height(metres)) / 4) }
            }
            print("DECISION-2237 \(id): \(bed.deckEnds.count) roads onto its deck, its foot at \(foot) m, at most \(most * 100) %")
            XCTAssertLessThan(most, steepest, "\(id): too steep")
        }
    }

    /// A block of the scene beside Togetsukyo, its middle outside, leaves
    /// the map's bridge out and lays the road up to the deck as the whole
    /// scene does.
    func testABlockBesideTheBridgeLaysItsRoadAlike() throws {
        let bridge = Map3DKyotoTogetsukyo.registration
        let whole = try Self.laid(bridge), block = try Self.laid(bridge, half: 200, off: (0, -260))
        XCTAssertFalse(block.builder.contains(x: block.builder.originX, y: block.builder.originY))
        let end = try XCTUnwrap(whole.builder.state.roadBed.deckEnds.min { $0.z < $1.z })
        XCTAssertTrue(block.builder.state.roadBed.deckEnds.contains { hypot($0.x - end.x, $0.z - end.z) < 0.01 })
        XCTAssertFalse(block.left.bridges.contains { $0.points.allSatisfy { abs($0.x) < 14 && abs($0.z) < 82 } })
        var compared = 0
        for piece in whole.builder.state.roadBed.pieces where !piece.onBridge {
            for (at, level) in zip(piece.along, piece.levels) {
                let p = piece.point(at: at)
                guard hypot(p.x - end.x, p.z - end.z) < 80, abs(p.x) < 200, p.z > -460, p.z < -60,
                      let other = block.builder.state.roadBed.pieces.first(where: { $0.points == piece.points && $0.kind == piece.kind }) else { continue }
                XCTAssertEqual(Map3DRoadBed.level(along: other.along, levels: other.levels, at: at), level, accuracy: 0.02)
                compared += 1
            }
        }
        XCTAssertGreaterThan(compared, 5)
    }

    /// The way along the roads from a bridge: over the shorter of two ways
    /// round, no further than its limit.
    func testTheWayAlongTheRoads() {
        let links: [Int: [Map3DRoadReach.Link]] = [
            0: [.init(at: 50, road: 1, there: 0), .init(at: 100, road: 2, there: 30)],
            1: [.init(at: 0, road: 0, there: 50), .init(at: 20, road: 2, there: 0)],
            2: [.init(at: 30, road: 0, there: 100), .init(at: 0, road: 1, there: 20), .init(at: 200, road: 3, there: 0)],
        ]
        let reach = Map3DRoadReach(from: 0, at: 0, limit: 200, links: links)
        XCTAssertEqual(reach.distance(on: 0, at: 60), 60)
        XCTAssertEqual(reach.distance(on: 1, at: 10), 60)
        XCTAssertEqual(reach.distance(on: 2, at: 0), 70)
        XCTAssertEqual(reach.distance(on: 2, at: 40), 110)
        XCTAssertNil(reach.distance(on: 3, at: 0))
    }
}
