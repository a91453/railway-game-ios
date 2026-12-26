import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 391 (the owner, 2026-10-22: 「道路跟鐵道會破圖解決了嗎」「目前道路要不要改照真實高度而不是全部在地面」):
/// every road lay on the ground, its bridges too, so a road bridge over the
/// track ran through the bed. The base map's bridges stand a level (6 m) up
/// now, higher where they cross the track, ramping down to the ground.
final class Map3DRoadBridgeTests: XCTestCase {
    private static let lineY: Int64 = 32_768

    /// A world 1,024 m square whose ground stands 20 m high, `track` along
    /// y = 512 m from 64 m to 960 m, its rails' base `trackHeight` metres
    /// over the sea (the ground's 20 m unless given).
    private func flatWorld(track: Bool, trackHeight: Int64 = 20) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        if track {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: Self.lineY, z: trackHeight * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .secondary) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// `roads` laid on `world` as a real map's are, with its track.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road], areas: [Map3DBaseMap.Area] = [],
                       waterways: [Map3DBaseMap.Waterway] = []) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(areas: areas, roads: roads, waterways: waterways))
        _ = builder.addTrack(snapshot)
        return builder
    }

    private func meshes(_ builder: Map3DScene.Builder) -> [Map3DMesh] {
        Array(builder.meshes.values) + Array(builder.nearMeshes.values)
    }

    /// The highest road surface over scene point (`x`, `z`).
    private func roadTop(_ x: Float, _ z: Float, in meshes: [Map3DMesh], kind: Map3DBaseMap.RoadKind = .secondary) -> Float? {
        Map3DTrenchTests.heights(over: x, z, in: meshes, colours: [Map3DPalette.road(kind)]).max()
    }

    /// Decision 375 (後來, ROAD-OVER-TRACK-CLEARANCE): the girder of a road
    /// bridge over the track is over a train's contact wire, and a
    /// first-level bridge along a viaduct with room under its girder
    /// passes under it (the Danhai light rail's six, lifted over the
    /// viaduct and through its trains).
    func testARoadOverTheTrackKeepsItsGirderOverTheWireAndAFirstLevelPassesUnderAViaduct() {
        let girder = Map3DRoadBridges.overTrack - 0.04 - Map3DElevatedLook.roadBridge.girderDepth
        XCTAssertGreaterThanOrEqual(girder, Map3DTrenches.bridgeDepth, "the girder's underside over the bed")
        XCTAssertGreaterThan(girder - Map3DScene.Builder.bedDrop, Map3DScene.Builder.messengerHeight, "over the wires")
        var track = Map3DTrackCover.Piece(a: Map3DPoint(0, 30, 0), b: Map3DPoint(16, 30, 0), groundA: 15, groundB: 15,
                                          opensBefore: false, opensAfter: false, isTunnel: false)
        track.isViaduct = true
        let a = Map3DBaseMap.Point(x: 0, z: 2), b = Map3DBaseMap.Point(x: 16, z: 3)
        for room: Float in [0, 3, 8.1, 9.4] {
            XCTAssertFalse(Map3DRoadBridges.ridesOver(from: a, to: b, level: 1, track: track, room: room), "a first level with \(room) m under the girder")
        }
        // No room under it (a bridge the railway shares), and a higher
        // level than the room: over the track, as before.
        XCTAssertTrue(Map3DRoadBridges.ridesOver(from: a, to: b, level: 1, track: track, room: -2))
        XCTAssertTrue(Map3DRoadBridges.ridesOver(from: a, to: b, level: 2, track: track, room: 8.1))
        XCTAssertFalse(Map3DRoadBridges.ridesOver(from: a, to: b, level: 2, track: track, room: 16))
        // Decision 2256: across the track, not along it, the way nearer
        // its level: over a low viaduct, under a tall one; a first level
        // never over one with room under it.
        let across = Map3DBaseMap.Point(x: 2, z: 20)
        XCTAssertTrue(Map3DRoadBridges.ridesOver(from: a, to: across, level: 2, track: track, room: 3))
        XCTAssertFalse(Map3DRoadBridges.ridesOver(from: a, to: across, level: 2, track: track, room: 12))
        XCTAssertTrue(Map3DRoadBridges.ridesOver(from: a, to: across, level: 3, track: track, room: 12))
        XCTAssertFalse(Map3DRoadBridges.ridesOver(from: a, to: across, level: 1, track: track, room: 0))
    }

    /// The owner's question: a road bridge over track on the ground clears
    /// a train and its wires, and runs down to the ground at a road's
    /// grade on both sides; piers hold it up, clear of the track, and its
    /// traffic runs over it.
    func testABridgeOverTheTrackClearsATrainAndRampsDown() throws {
        let world = try flatWorld(track: true)
        let builder = built(world, roads: [road([(512, 300), (512, 470)]), road([(512, 470), (512, 554)], level: 1), road([(512, 554), (512, 724)])])
        let meshes = meshes(builder)
        let bed = 20 + Map3DScene.railLift - Map3DScene.Builder.bedDrop
        let lift = Map3DScene.Builder.lift(of: .secondary)
        let over = try XCTUnwrap(roadTop(512, 512, in: meshes))
        XCTAssertGreaterThanOrEqual(over, bed + Map3DRoadBridges.overTrack, "the deck over the track")
        // On the ground away from it, and never steeper than 6 %.
        XCTAssertEqual(try XCTUnwrap(roadTop(512, 310, in: meshes)), 20 + lift, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(roadTop(512, 714, in: meshes)), 20 + lift, accuracy: 0.01)
        var previous = try XCTUnwrap(roadTop(512, 310, in: meshes))
        for z in stride(from: Float(314), through: 714, by: 4) {
            let height = try XCTUnwrap(roadTop(512, z, in: meshes), "a road at \(z)")
            XCTAssertLessThanOrEqual(abs(height - previous), 4 * Map3DRoadBridges.grade(.secondary) + 0.02, "the grade at \(z)")
            previous = height
        }
        // Piers on the ground under the deck, none on the track.
        let concrete = Set([0.92, 0.80, 0.70, 0.86].map { Map3DColor.shaded(Map3DPalette.concrete, Float($0)) })
        let feet = meshes.flatMap(\.vertices).filter {
            concrete.contains($0.color) && abs($0.y - 20) < 0.01 && abs($0.x - 512) < 2 && $0.z > 470 && $0.z < 554
        }
        XCTAssertFalse(feet.isEmpty, "a pier")
        XCTAssertFalse(feet.contains { abs($0.z - 512) < 3 }, "a pier on the track")
        // Its traffic, over the track.
        let lanes = builder.streetLife.lanes.flatMap(\.path.points)
        XCTAssertTrue(lanes.contains { abs($0.x - 512) < 1 && abs($0.z - 512) < 2 && $0.y > bed + Map3DRoadBridges.overTrack }, "the bridge's traffic")
        XCTAssertTrue(lanes.contains { abs($0.x - 512) < 1 && abs($0.z - 320) < 8 && abs($0.y - 20 - lift) < 0.1 }, "on the ground")
    }

    /// Over a road on the ground, a bridge stands 9 m up on the first
    /// level and 6 m more a level (ELEVATED-ROAD-HEIGHT; 6 m a level
    /// before it); over nothing (no road, track or water) and as a culvert (under 20 m) it
    /// stays at the ground; two tiles' pieces of one bridge, meeting end to
    /// end, are one deck with no ramp between.
    func testABridgeStandsALevelUp() throws {
        let world = try flatWorld(track: false)
        let lift = Map3DScene.Builder.lift(of: .secondary)
        var west = road([(100, 200), (300, 200)], level: 2)
        west = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: west.points,
                                 bounds: .init(minX: 0, minZ: 0, maxX: 200, maxZ: 1_024), bridgeLevel: 2)
        let east = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [.init(x: 150, z: 200), .init(x: 400, z: 200)],
                                     bounds: .init(minX: 200, minZ: 0, maxX: 1_024, maxZ: 1_024), bridgeLevel: 2)
        let under = [road([(250, 500), (250, 700)], kind: .minor), road([(260, 100), (260, 300)], kind: .minor)]
        let builder = built(world, roads: [road([(100, 600), (400, 600)], level: 1), road([(500, 800), (515, 800)], level: 1),
                                           road([(100, 900), (400, 900)], level: 1), west, east] + under)
        let meshes = meshes(builder)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 1), 9)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 2), 15)
        XCTAssertEqual(Map3DRoadBridges.rise(ofLevel: 5), 33)
        XCTAssertEqual(try XCTUnwrap(roadTop(250, 600, in: meshes)), 20 + lift + 9, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(roadTop(508, 800, in: meshes)), 20 + lift, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(roadTop(250, 900, in: meshes)), 20 + lift, accuracy: 0.01, "over nothing")
        // The road under it stays on the ground.
        XCTAssertEqual(try XCTUnwrap(roadTop(250, 520, in: meshes, kind: .minor)), 20 + Map3DScene.Builder.lift(of: .minor), accuracy: 0.01)
        for x: Float in [180, 200, 220] {
            XCTAssertEqual(try XCTUnwrap(roadTop(x, 200, in: meshes)), 20 + lift + 15, accuracy: 0.01, "at the tiles' edge, \(x)")
        }
    }

    /// RIVER-BRIDGE-CLEARANCE (decision 391's later note): a bridge over
    /// 50 m of water or more (a river's or a lake's area, a river's or a
    /// canal's line) stands 6 m up over it, whatever map it is on,
    /// and comes down from its banks at its grade; one over a narrow
    /// channel, a stream, or a sea's island (its hole), stays at the
    /// ground.
    func testABridgeOverWaterStandsALevelUp() throws {
        let world = try flatWorld(track: false)
        let lift = Map3DScene.Builder.lift(of: .secondary)
        let all = Self.bounds
        func ring(_ minX: Double, _ minZ: Double, _ maxX: Double, _ maxZ: Double) -> [Map3DBaseMap.Point] {
            [.init(x: minX, z: minZ), .init(x: maxX, z: minZ), .init(x: maxX, z: maxZ), .init(x: minX, z: maxZ)]
        }
        // A river's water from x 230 to 290, the length of the map.
        let river = Map3DBaseMap.Area(cover: .water, rings: [ring(230, 0, 290, 1_024)], bounds: all)
        // A sea round an island from x 600 to 1,000, z 150 to 450.
        let sea = Map3DBaseMap.Area(cover: .water, rings: [ring(560, 100, 1_024, 500), ring(600, 150, 1_000, 450)], bounds: all, isSea: true)
        let canal = Map3DBaseMap.Waterway(kind: .canal, points: [.init(x: 760, z: 520), .init(x: 760, z: 1_024)], bounds: all)
        let stream = Map3DBaseMap.Waterway(kind: .stream, points: [.init(x: 760, z: 0), .init(x: 760, z: 100)], bounds: all)
        let builder = built(world, roads: [road([(100, 700), (400, 700)], level: 1), road([(650, 300), (950, 300)], level: 1),
                                           road([(610, 800), (910, 800)], level: 1), road([(100, 960), (200, 960)], level: 1)],
                            areas: [river, sea], waterways: [canal])
        let meshes = meshes(builder)
        XCTAssertEqual(try XCTUnwrap(roadTop(250, 700, in: meshes)), 20 + lift + Map3DRoadBridges.overWater, accuracy: 0.01, "over the river")
        XCTAssertEqual(Map3DRoadBridges.overWater, 6)
        // A canal's 9 m (a city's drainage channel): crossed at the
        // street's height, as a real street crosses one.
        XCTAssertEqual(try XCTUnwrap(roadTop(760, 800, in: meshes)), 20 + lift, accuracy: 0.01, "over the canal")
        // Off the river, it comes down from its banks at its grade.
        // (Its last hold 10 m inside the bank, level 15 m round it.)
        XCTAssertEqual(try XCTUnwrap(roadTop(330, 700, in: meshes)), 20 + lift + 6 - 35 * Map3DRoadBridges.grade(.secondary), accuracy: 0.3, "off the bank")
        XCTAssertEqual(try XCTUnwrap(roadTop(800, 300, in: meshes)), 20 + lift, accuracy: 0.01, "on the island")
        XCTAssertEqual(try XCTUnwrap(roadTop(150, 960, in: meshes)), 20 + lift, accuracy: 0.01, "beside the river")
        // A stream's line: no water under the bridge.
        let wet = Map3DBaseMap.wetPoints(along: [.init(x: 700, z: 50), .init(x: 820, z: 50)], areas: [], waterways: [stream])
        XCTAssertTrue(wet.isEmpty, "over a stream")
        let canalWet = Map3DBaseMap.wetPoints(along: [.init(x: 700, z: 800), .init(x: 820, z: 800)], areas: [], waterways: [canal])
        XCTAssertEqual(canalWet.map(\.x), [760], "every 10 m, within half the canal's width")
    }

    /// ELEVATED-ROAD-HEIGHT: a bridge's end with no bridge going on comes
    /// down inside the bridge by the 3 m the first level gained, so the
    /// ramp on along the road lands where it did at 6 m a level (left at
    /// 9 m it ran 50 m further into the streets); the deck keeps its whole
    /// height over what it crosses, and nothing is steeper than its grade.
    func testABridgesEndComesDownInsideItSoItsRampLandsWhereItDid() throws {
        let world = try flatWorld(track: false)
        let lift = Map3DScene.Builder.lift(of: .secondary)
        let street = road([(300, 400), (700, 400)], kind: .minor)
        func tops(_ roads: [Map3DBaseMap.Road]) -> (Float) throws -> Float {
            let meshes = meshes(built(world, roads: roads + [street]))
            return { z in try XCTUnwrap(self.roadTop(500, z, in: meshes), "a road at \(z)") - 20 - lift }
        }
        func gentle(_ top: (Float) throws -> Float, from: Float, to: Float) throws {
            var previous = try top(from)
            for z in stride(from: from + 2, through: to, by: 2) {
                let now = try top(z)
                XCTAssertLessThanOrEqual(abs(now - previous), 2 * Map3DRoadBridges.grade(.secondary) + 0.02, "the grade at \(z)")
                previous = now
            }
        }
        // Its ends 100 m either side of the street it crosses, a road on from each.
        var top = tops([road([(500, 150), (500, 300)]), road([(500, 300), (500, 500)], level: 1), road([(500, 500), (500, 700)])])
        for z: Float in [360, 390, 400, 410, 440] { XCTAssertEqual(try top(z), 9, accuracy: 0.05, "over the street, \(z)") }
        // Its last 50 m, at 6 %.
        XCTAssertEqual(try top(475), 7.5, accuracy: 0.15)
        XCTAssertEqual(try top(496), 6.24, accuracy: 0.2)
        // The ramp on: down in 100 m, as from 6 m.
        XCTAssertEqual(try top(550), 3.1, accuracy: 0.3)
        XCTAssertEqual(try top(610), 0, accuracy: 0.02)
        XCTAssertEqual(try top(190), 0, accuracy: 0.02)
        try gentle(top, from: 160, to: 690)
        // An end 30 m past the street comes down only from 10 m past it.
        top = tops([road([(500, 300), (500, 430)], level: 1), road([(500, 430), (500, 700)])])
        XCTAssertEqual(try top(406), 9, accuracy: 0.05)
        XCTAssertEqual(try top(426), 8.04, accuracy: 0.2)
        try gentle(top, from: 402, to: 690)
        // One 200 m past it, where the deck is already on its way down:
        // as much lower, no steeper.
        top = tops([road([(500, 300), (500, 600)], level: 1), road([(500, 600), (500, 800)])])
        XCTAssertEqual(try top(490), 9, accuracy: 0.05)
        XCTAssertEqual(try top(550), 6, accuracy: 0.2)
        XCTAssertEqual(try top(596), 3.24, accuracy: 0.2)
        XCTAssertEqual(try top(660), 0, accuracy: 0.02)
        try gentle(top, from: 402, to: 790)
    }

    /// Decision 391 (續): the app's tiles keep OpenStreetMap's `layer` on
    /// a bridge two levels or more up, so 台北's stacked viaducts (環河、
    /// 市民大道 over the streets and the railway's own crossings) stand 12 m
    /// and 18 m: z14 tiles round Taipei Main and Banqiao.
    func testTheTilesKeepABridgesLayer() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        func tile(_ latitude: Double, _ longitude: Double) -> (x: Int, y: Int) {
            let n = Double(1 << BaseMapTiles.zoom), phi = latitude * .pi / 180
            return (Int((longitude + 180) / 360 * n), Int((1 - log(tan(phi) + 1 / cos(phi)) / .pi) / 2 * n))
        }
        var levels: [Int: Int] = [:]
        for centre in [tile(25.0478, 121.5170), tile(25.0133, 121.4637)] {
            for y in centre.y - 3...centre.y + 3 {
                for x in centre.x - 3...centre.x + 3 {
                    guard let bytes = try tiles.archive.tile(zoom: BaseMapTiles.zoom, x: x, y: y) else { continue }
                    let decoded = try VectorTile(bytes, layers: ["transportation"])
                    for layer in decoded.layers.values {
                        for feature in layer.features where feature.kind == .line { levels[Map3DBaseMap.bridgeLevel(feature), default: 0] += 1 }
                    }
                }
            }
        }
        XCTAssertGreaterThan(levels[1] ?? 0, 100, "\(levels)")
        XCTAssertGreaterThan(levels[2] ?? 0, 10, "two levels up: \(levels)")
        XCTAssertGreaterThan(levels[3] ?? 0, 0, "three levels up: \(levels)")
        print("Map3DRoadBridgeTests: road features by bridge level round Taipei Main and Banqiao: \(levels.sorted { $0.key < $1.key })")
    }

    /// Decision 391 (續篇二, HANDOFF §4.12 第 6 點; the owner: 「路面橋在照高度的時候要不要順便補道路鋪設」):
    /// a road on the ground across track in a cutting or on an embankment
    /// ran into it, cut by the cutting and under the bank. It goes over
    /// now, clear of a train and its wires, ramping up and down at its
    /// grade, unbroken; across track on the level it stays a level
    /// crossing.
    func testARoadCrossingACuttingOrAnEmbankmentGoesOverIt() throws {
        let lift = Map3DScene.Builder.lift(of: .secondary)
        for (height, crossing) in [(Int64(18), Map3DRoadBridges.Crossing.overCutting), (22, .overEmbankment), (20, .level)] {
            let world = try flatWorld(track: true, trackHeight: height)
            let builder = built(world, roads: [road([(500, 300), (500, 724)]), road([(100, 300), (400, 300)])])
            XCTAssertEqual(builder.state.roadBridges.crossings, [crossing: 1], "track at \(height) m")
            let meshes = meshes(builder)
            let bed = Float(height) + Map3DScene.railLift - Map3DScene.Builder.bedDrop
            let over = roadTop(500, 512, in: meshes)
            if crossing == .level {
                XCTAssertEqual(try XCTUnwrap(over, "on the level"), 20 + lift, accuracy: 0.01)
                continue
            }
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(over, "over the track at \(height) m"), bed + Map3DRoadBridges.overTrack, "track at \(height) m")
            // Unbroken, on the ground away from it, never steeper than its grade.
            var previous = try XCTUnwrap(roadTop(500, 310, in: meshes))
            XCTAssertEqual(previous, 20 + lift, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(roadTop(500, 714, in: meshes)), 20 + lift, accuracy: 0.01)
            for z in stride(from: Float(314), through: 714, by: 4) {
                let top = try XCTUnwrap(roadTop(500, z, in: meshes), "a road at \(z), track at \(height) m")
                XCTAssertLessThanOrEqual(abs(top - previous), 4 * Map3DRoadBridges.grade(.secondary) + 0.02, "the grade at \(z)")
                previous = top
            }
            // The road along the track stays on the ground.
            XCTAssertEqual(try XCTUnwrap(roadTop(250, 300, in: meshes)), 20 + lift, accuracy: 0.01)
            // Its traffic over the track.
            let lanes = builder.streetLife.lanes.flatMap(\.path.points)
            XCTAssertTrue(lanes.contains { abs($0.x - 500) < 1 && abs($0.z - 512) < 2 && $0.y > bed + Map3DRoadBridges.overTrack }, "traffic over it")
        }
    }

    /// Decision 1059 (黃竹坑): a road lifted over track on a low bank came
    /// down under the viaduct beside it with a metre of room. Where its
    /// deck or its way down would pass under a viaduct with less than a
    /// road's room, the road stays on the ground and the bank opens over
    /// it; under a viaduct high enough it goes over the bank as before.
    func testARoadThatWouldRiseIntoAViaductStaysOnTheGround() throws {
        let lift = Map3DScene.Builder.lift(of: .secondary)
        for (viaduct, crossing) in [(Int64(33), Map3DRoadBridges.Crossing.underEmbankment), (50, .overEmbankment)] {
            var world = try flatWorld(track: true, trackHeight: 23)
            let nodes = try [64, 960].map { x in
                try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: Self.lineY + 40 * 64, z: viaduct * 64))
            }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .elevated)
            let builder = built(world, roads: [road([(500, 100), (500, 924)])])
            XCTAssertEqual(builder.state.roadBridges.crossings, [crossing: 1, .underViaduct: 1], "a viaduct at \(viaduct) m")
            let meshes = meshes(builder)
            let under = try XCTUnwrap(roadTop(500, 552, in: meshes), "under the viaduct at \(viaduct) m")
            let girder = try XCTUnwrap(builder.trackCover.pieces.first { $0.isViaduct })
            let room = Float(viaduct) + Map3DScene.railLift - Map3DScene.Builder.bedDrop - girder.girderDepth - under
            XCTAssertGreaterThanOrEqual(room, 4.6, "a viaduct at \(viaduct) m")
            if crossing == .underEmbankment {
                XCTAssertEqual(under, 20 + lift, accuracy: 0.01)
                XCTAssertEqual(try XCTUnwrap(roadTop(500, 505, in: meshes)), 20 + lift, accuracy: 0.01, "beside the bank")
                XCTAssertEqual(builder.state.roadBridges.openings.count, 1)
                XCTAssertTrue(builder.state.roadBridges.joins.isEmpty)
            } else {
                XCTAssertGreaterThan(under, 20 + lift + 1, "still on its way down")
            }
        }
    }

    /// HK-ROADS (the owner, 2026-11-18: 「青馬大橋都在海底了」): a deck is
    /// every bridge joined to it, and one that spanned the track in a
    /// cutting anywhere lost every lift, so 青馬大橋 and the interchanges at
    /// both its ends lay on the sea and the ground once the railway under
    /// it was bought. It lies on the ground at the cutting only.
    func testADeckOverACuttingStillStandsOverARoadFarAlongIt() throws {
        let world = try flatWorld(track: true, trackHeight: 10)
        let builder = built(world, roads: [road([(500, 100), (500, 900)], level: 1), road([(300, 150), (700, 150)], kind: .minor)])
        let meshes = meshes(builder)
        let lift = Map3DScene.Builder.lift(of: .secondary)
        // Over the street 362 m from the cutting: a level up.
        XCTAssertEqual(try XCTUnwrap(roadTop(500, 150, in: meshes)), 20 + lift + Map3DRoadBridges.rise(ofLevel: 1), accuracy: 0.05)
        // Over the cutting: at the ground, as decision 375's bridge.
        XCTAssertEqual(try XCTUnwrap(roadTop(500, 512, in: meshes)), 20 + lift, accuracy: 0.05)
        // A street under it within the plateau of the cutting lifts nothing.
        let near = built(world, roads: [road([(500, 100), (500, 900)], level: 1), road([(300, 450), (700, 450)], kind: .minor)])
        XCTAssertEqual(try XCTUnwrap(roadTop(500, 450, in: self.meshes(near))), 20 + lift, accuracy: 0.05)
    }

    /// HK-ROADS: a road bridge running along a viaduct's track, its own
    /// level higher than the room under the girder (青馬大橋's upper deck
    /// over the railway), rides over the track; it was taken to pass under
    /// at every point their lines met and held down under the girder. A
    /// bridge crossing under at an angle keeps under.
    func testARoadBridgeAlongAViaductRidesOverIt() throws {
        let world = try flatWorld(track: true, trackHeight: 32)
        let bed = Float(32) + Map3DScene.railLift - Map3DScene.Builder.bedDrop
        let along = built(world, roads: [road([(100, 508), (500, 516), (900, 508)], level: 3, kind: .motorway)])
        XCTAssertTrue(along.trackCover.pieces.contains(where: \.isViaduct), "the track stands on a viaduct")
        for x in stride(from: Float(150), through: 850, by: 50) {
            let z: Float = x <= 500 ? 508 + (x - 100) / 50 : 516 - (x - 500) / 50
            let top = try XCTUnwrap(roadTop(x, z, in: meshes(along), kind: .motorway), "the road at \(x)")
            // Held every 50 m or nearer, giving way at 5 % between.
            XCTAssertGreaterThanOrEqual(top, bed + Map3DRoadBridges.overTrack - 1.5, "over the track at \(x)")
        }
        // Decision 2256: one crossing it goes the way nearer its own
        // level: a first-level bridge under it, a third-level one over it
        // (under it too before, `Map3DRoadOverpassControlTests`).
        let across = built(world, roads: [road([(500, 300), (500, 724)], level: 1, kind: .motorway)])
        XCTAssertLessThan(try XCTUnwrap(roadTop(500, 512, in: meshes(across), kind: .motorway)), bed, "under the viaduct where it crosses")
    }

    /// TestFlight 113.1's crash (EXC_BREAKPOINT in `addJoins`): a road
    /// crossing a cutting's piece whose bed stands far over the drawn
    /// ground there (the ground under it lower than when the cutting was
    /// found) took a negative reach across the cutting, and the cells it
    /// walked ran backwards. It builds now, and the road gets no join over
    /// a cutting that is not one.
    func testACuttingsBedOverTheGroundBuildsWithoutAJoinOverIt() throws {
        let world = try flatWorld(track: true, trackHeight: 18)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        XCTAssertNotNil(builder.trackCover.trenches.piece(at: Map3DBaseMap.Point(x: 500, z: 512)), "a cutting under the road")
        builder.addGround()
        // The drawn ground far under the bed from here on.
        for key in Array(builder.corners.keys) { builder.corners[key] = -200 }
        _ = builder.addBaseMap(Map3DBaseMap(roads: [road([(500, 300), (480, 724)])]))
        XCTAssertNil(builder.state.roadBridges.crossings[.overCutting])
        XCTAssertEqual(builder.state.roadBridges.crossings.values.reduce(0, +), 1)
        XCTAssertTrue(builder.state.roadBridges.joins.allSatisfy { $0.plateau > 0 && $0.plateau.isFinite })
    }

    /// The concrete of the bridges (girders, parapets, walls, piers).
    private static let concrete = Set([0.92, 0.80, 0.70, 0.86, 1].map { Map3DColor.shaded(Map3DPalette.concrete, Float($0)) })

    /// The owner (2026-10-24): 「想問高架 應該不用那麼多的邊線怎麼感覺道路有超多條圍欄」. Two
    /// decks side by side (a road's two carriageways, mapped apart) are
    /// one deck to look at: a parapet along its outer edges only, none
    /// between them.
    func testDecksSideBySideKeepOnlyTheirOuterParapets() throws {
        let world = try flatWorld(track: false)
        let half = Map3DRoadBridges.half(.secondary)
        let north: Double = 600, south = north + 2 * Double(half)
        let builder = built(world, roads: [road([(100, north), (400, north)], level: 1), road([(400, south), (100, south)], level: 1),
                                           road([(250, 500), (250, 750)], kind: .minor)])
        let meshes = meshes(builder)
        let top = try XCTUnwrap(roadTop(230, Float(north), in: meshes))
        XCTAssertEqual(top, 20 + Map3DScene.Builder.lift(of: .secondary) + 9, accuracy: 0.01, "both decks a level up")
        // Parapets' tops, a metre over the decks.
        let over = top + 0.5
        let parapets: [Float] = meshes.flatMap(\.vertices).filter { (vertex: Map3DVertex) -> Bool in
            Self.concrete.contains(vertex.color) && vertex.x > 100 && vertex.x < 400 && vertex.y > over
        }.map(\.z)
        let outer: (north: Float, south: Float) = (Float(north) - half, Float(south) + half)
        let seam: Float = Float(north) + half
        let between = parapets.filter { abs($0 - seam) < 1 }
        XCTAssertTrue(parapets.contains { abs($0 - outer.north) < 0.5 }, "the outer parapet, north")
        XCTAssertTrue(parapets.contains { abs($0 - outer.south) < 0.5 }, "the outer parapet, south")
        XCTAssertTrue(between.isEmpty, "a parapet between the decks: \(between.count) points")
    }

    /// Decision 391 (later, BRIDGE-MIDDLE-PARAPET): the owner's screenshot
    /// (2026-11-27) of 福岡's two carriageways mapped nearer than a deck's
    /// width, so their decks overlap: each was the other's own road, and
    /// each kept a parapet in the middle of the deck. Only the outer edges
    /// have one now.
    func testOverlappingDecksHaveNoParapetInTheMiddle() throws {
        let world = try flatWorld(track: false)
        let half = Map3DRoadBridges.half(.secondary)
        let north: Double = 600, south = north + Double(half)
        let builder = built(world, roads: [road([(100, north), (400, north)], level: 1), road([(400, south), (100, south)], level: 1),
                                           road([(250, 500), (250, 750)], kind: .minor)])
        let meshes = meshes(builder)
        let top = try XCTUnwrap(roadTop(230, Float(north), in: meshes))
        let parapets: [Float] = meshes.flatMap(\.vertices).filter { (vertex: Map3DVertex) -> Bool in
            Self.concrete.contains(vertex.color) && vertex.x > 100 && vertex.x < 400 && vertex.y > top + 0.5
        }.map(\.z)
        let outer: (north: Float, south: Float) = (Float(north) - half, Float(south) + half)
        XCTAssertTrue(parapets.contains { abs($0 - outer.north) < 0.5 }, "the outer parapet, north")
        XCTAssertTrue(parapets.contains { abs($0 - outer.south) < 0.5 }, "the outer parapet, south")
        let middle = parapets.filter { $0 > outer.north + 1 && $0 < outer.south - 1 }
        XCTAssertTrue(middle.isEmpty, "a parapet on the deck: \(middle.count) points")
    }

    /// A ramp's walls stand only where it is a parapet's height (1 m) or
    /// more over the ground: lower, the road meets the ground it lies on.
    func testARampNearTheGroundHasNoWalls() throws {
        let world = try flatWorld(track: true)
        let builder = built(world, roads: [road([(512, 300), (512, 470)]), road([(512, 470), (512, 554)], level: 1), road([(512, 554), (512, 724)])])
        let lift = Map3DScene.Builder.lift(of: .secondary), half = Map3DRoadBridges.half(.secondary)
        let walls = meshes(builder).flatMap(\.vertices).filter { (vertex: Map3DVertex) -> Bool in
            let offRamp = vertex.z < 470 || vertex.z > 554
            return Self.concrete.contains(vertex.color) && abs(abs(vertex.x - 512) - half) < 0.05 && vertex.y > 20.05 && offRamp
        }
        XCTAssertFalse(walls.isEmpty, "the ramps' walls")
        let lowest: Float = 20 + lift + Map3DElevatedLook.roadBridge.parapet - 0.1
        let low = walls.filter { $0.y < lowest }
        XCTAssertTrue(low.isEmpty, "\(low.count) wall tops under a metre, the lowest \(low.map(\.y).min() ?? 0)")
    }

    /// Roads on the ground, and a bridge left at the ground (over nothing),
    /// draw no parapet or wall.
    func testRoadsOnTheGroundHaveNoParapets() throws {
        let world = try flatWorld(track: false)
        let builder = built(world, roads: [road([(100, 300), (400, 300)]), road([(100, 600), (400, 600)], level: 1), road([(250, 100), (250, 250)])])
        XCTAssertFalse(meshes(builder).flatMap(\.vertices).contains { Self.concrete.contains($0.color) })
    }

    /// Review H4: a road on the ground beside a bridge's end, running
    /// alongside the road that ramps down from it, stays on the ground;
    /// the ramp itself still comes down from the deck, bent as well as
    /// straight (decision 391: the ramp follows the road on from the end).
    func testOnlyTheRoadOnFromABridgesEndRampsDown() throws {
        let world = try flatWorld(track: false)
        let minorLift = Map3DScene.Builder.lift(of: .minor), lift = Map3DScene.Builder.lift(of: .secondary)
        // A bridge over a street, its east end at 400 m a level up (150 m
        // from where it crosses), a straight ramp on east of it.
        let bridge = [road([(100, 300), (400, 300)], level: 1), road([(250, 200), (250, 400)], kind: .minor), road([(400, 300), (700, 300)])]
        for offset in [12.0, 15, 18] {
            // Alongside, from 46 m past the end: a road of its own.
            let side = road([(446, 300 + offset), (700, 300 + offset)], kind: .minor)
            let meshes = meshes(built(world, roads: bridge + [side]))
            for x: Float in [450, 470, 490] {
                XCTAssertEqual(try XCTUnwrap(roadTop(x, 300 + Float(offset), in: meshes, kind: .minor)), 20 + minorLift, accuracy: 0.01,
                               "the road \(offset) m beside the ramp, at \(x)")
            }
            XCTAssertGreaterThan(try XCTUnwrap(roadTop(450, 300, in: meshes)), 20 + lift + 2, "the ramp")
        }
        // A ramp on from the west end bending away, 100 m round.
        let bend = (0...12).map { step -> (Double, Double) in
            let angle = Double(step) * 0.05
            return (100 - 100 * sin(angle), 400 - 100 * cos(angle))
        }
        let meshes = meshes(built(world, roads: [road([(100, 300), (400, 300)], level: 1), road([(250, 200), (250, 400)], kind: .minor), road(bend)]))
        // 30 m round it: some 4 m down from the deck's 6 m.
        let at = (x: Float(100 - 100 * sin(0.3)), z: Float(400 - 100 * cos(0.3)))
        XCTAssertGreaterThan(try XCTUnwrap(roadTop(at.x, at.z, in: meshes)), 20 + lift + 3, "the bent ramp")
    }

    /// Review H6: a junction on the ground under a viaduct running along
    /// its road keeps its paint; none is painted on the deck over it.
    func testAJunctionUnderAViaductKeepsItsPaint() throws {
        let world = try flatWorld(track: false)
        let roads = [road([(100, 600), (500, 600)], level: 1),
                     road([(150, 600), (300, 600), (450, 600)], kind: .primary), road([(300, 400), (300, 600), (300, 800)])]
        let builder = built(world, roads: roads)
        let crosswalks = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.surface == .crosswalk }
        // Across the road under the viaduct, either side of the junction.
        let under = crosswalks.filter { abs($0.z - 600) < 5 && abs($0.x - 300) > 5 && abs($0.x - 300) < 30 }
        XCTAssertFalse(under.isEmpty, "the crossings of the road under the viaduct")
        let ground = Set(under.map { Int(($0.x - 300).sign == .minus ? -1 : 1) })
        XCTAssertEqual(ground, [-1, 1], "both arms along it")
        XCTAssertTrue(under.allSatisfy { $0.y < 20 + 1 }, "on the ground, not the deck")
    }

    /// Review K2-3: the long paint along a road running on from a
    /// bridge's end (the kerb lines and a lane's painted walkway, up to
    /// 64 m a piece) follows its ramp down, each corner at the road's
    /// height there, rather than standing at its middle's height: once
    /// 1.62 m over the ramp at one end and 1.86 m under it at the other.
    func testTheLongPaintFollowsARampDown() throws {
        let world = try flatWorld(track: false)
        // A secondary road and a lane, each a level up over a street and
        // running on east from their bridge's end at 400 m.
        let builder = built(world, roads: [
            road([(100, 300), (400, 300)], level: 1), road([(400, 300), (700, 300)]),
            road([(100, 600), (400, 600)], level: 1, kind: .minor), road([(400, 600), (700, 600)], kind: .minor),
            road([(250, 200), (250, 700)], kind: .minor),
        ])
        let near = Array(builder.nearMeshes.values)
        let meshes = meshes(builder)
        let kerbs: Set<UInt32> = [Map3DScene.Builder.kerbRed, Map3DPalette.centreLine]
        let walkway: Set<UInt32> = [Map3DScene.Builder.walkwayGreen, Map3DScene.Builder.paint]
        let offset = Float(Map3DBaseMap.RoadKind.secondary.width(ramp: false)) / 2 - Float(Map3DRoadMarkings.kerbInset)
        for (z, colours, kind) in [(300 + offset, kerbs, Map3DBaseMap.RoadKind.secondary), (300 - offset, kerbs, .secondary),
                                   (600, walkway, .minor)] {
            let paint = near.flatMap(\.vertices).filter {
                colours.contains($0.color) && $0.x > 401 && $0.x < 690 && (kind == .minor ? abs($0.z - 600) < 3 : abs($0.z - z) < 0.2)
            }
            XCTAssertTrue(paint.contains { $0.x < 440 }, "paint on the ramp by the bridge's end, \(kind)")
            XCTAssertTrue(paint.contains { $0.x > 600 }, "paint on the ground, \(kind)")
            let above = Map3DScene.Builder.centreLineLift - Map3DScene.Builder.lift(of: kind)
            for vertex in paint {
                let top = try XCTUnwrap(roadTop(vertex.x, vertex.z, in: meshes, kind: kind), "the road under \(vertex.x), \(vertex.z)")
                XCTAssertEqual(vertex.y - top, above, accuracy: 0.05, "\(kind) paint at \(vertex.x), \(vertex.z)")
            }
        }
    }

    /// The tallest freeway bridges stand at their real decks: 國姓高架橋's
    /// 265.55 m over the sea at its tallest pier.
    func testTheTallestFreewayBridgeStandsAtItsRealDeck() throws {
        let names = Map3DRoadBridges.tallestFreewayBridges.map(\.name)
        XCTAssertEqual(names.count, 5)
        XCTAssertTrue(names.contains("國六 國姓高架橋 P11"))
        XCTAssertEqual(Map3DRoadBridges.tallestFreewayBridges.map(\.deck).max(), 265.55)
    }

    /// Decision 1065 (amending decision 607): a side street meeting a ramp
    /// standing 0.5–4.5 m over the ground rises to the ramp's height at the
    /// junction and drops back to the ground at its road class's grade once
    /// past the ramp's half-width, without turning into a bridge deck (no
    /// girder); a street meeting a ramp higher than 4.5 m stays on the ground
    /// to pass under.
    func testASideStreetMeetingARampRampsDownAtItsGrade() throws {
        typealias Point = Map3DBaseMap.Point
        let world = try flatWorld(track: false)
        // A one-level bridge over a cross street at x = 350, ending at x = 500
        // (6 m high at its end after its end-dip) with a 6 % ramp along x = 500...700.
        // At x = 550 the ramp stands ~3 m over the ground (inside 0.5–4.5 m);
        // at x = 510 it stands ~5.4 m (above 4.5 m, so a street there passes under).
        var builder = built(world, roads: [
            road([(350, 420), (350, 580)]),
            road([(200, 500), (500, 500)], level: 1),
            road([(500, 500), (510, 500), (550, 500), (700, 500)]),
            road([(550, 500), (550, 512), (590, 560)], kind: .minor),
            road([(510, 460), (510, 540)], kind: .minor),
        ])
        let rampAt550 = builder.roadRise(at: Point(x: 550, z: 500), along: (1, 0), onDeck: false).rise
        XCTAssertGreaterThan(rampAt550, 1.5)
        XCTAssertLessThan(rampAt550, 4.5)
        // Side street at the junction matches the ramp and is not a bridge deck.
        let sideAtJunction = builder.roadRise(at: Point(x: 550, z: 500), along: (0, 1), onDeck: false)
        XCTAssertEqual(sideAtJunction.rise, rampAt550, accuracy: 0.05)
        XCTAssertFalse(sideAtJunction.onBridge)
        // Past the ramp's half-width, it drops at its road class's side-street
        // grade (11 % for minor) and continues smoothly round its bend.
        let plateau = Map3DRoadBridges.half(.secondary, ramp: false)
        let grade = Map3DRoadBridges.sideStreetGrade(.minor)
        let at512 = builder.roadRise(at: Point(x: 550, z: 512), along: (0, 1), onDeck: false).rise
        XCTAssertEqual(at512, max(0, rampAt550 - grade * max(0, 12 - plateau)), accuracy: 0.05)
        // Far along the bend it is back on the ground.
        XCTAssertEqual(builder.roadRise(at: Point(x: 590, z: 560), along: (40 / 62.5, 48 / 62.5), onDeck: false).rise, 0, accuracy: 0.01)
        // Where the ramp stands higher than 4.5 m (at x = 510), the cross street stays on the ground.
        let rampAt510 = builder.roadRise(at: Point(x: 510, z: 500), along: (1, 0), onDeck: false).rise
        XCTAssertGreaterThan(rampAt510, 4.5)
        XCTAssertEqual(builder.roadRise(at: Point(x: 510, z: 500), along: (0, 1), onDeck: false).rise, 0, accuracy: 0.01)
    }

    /// Decision 1764: a side street that, lifted to meet a ramp, would stand
    /// more than 2 m over another street on the ground where that one
    /// meets it stays on the ground (decision 607's step at the ramp, not
    /// a new one in the street, where Taipei Main Station's buses turned
    /// 3.5 m up and down); one that has come down to within 2 m by then is
    /// lifted as before.
    func testASideStreetIsNotLiftedToAStepOverAnotherStreet() throws {
        typealias Point = Map3DBaseMap.Point
        let world = try flatWorld(track: false)
        // The same ramp as above, and two side streets off it: at x = 530
        // (the ramp some 4 m up) with a street ending on it 12 m on, and at
        // x = 540 with one ending on it 45 m on, where it is nearly down.
        var builder = built(world, roads: [
            road([(350, 420), (350, 580)]),
            road([(200, 500), (500, 500)], level: 1),
            road([(500, 500), (510, 500), (550, 500), (700, 500)]),
            road([(530, 500), (530, 580)], kind: .tertiary),
            road([(515, 512), (530, 512)], kind: .minor),
            road([(540, 500), (540, 580)], kind: .tertiary),
            road([(555, 545), (540, 545)], kind: .minor),
        ])
        let rampAt530 = builder.roadRise(at: Point(x: 530, z: 500), along: (1, 0), onDeck: false).rise
        let rampAt540 = builder.roadRise(at: Point(x: 540, z: 500), along: (1, 0), onDeck: false).rise
        XCTAssertTrue(Map3DRoadBridges.sideStreetRise.contains(rampAt530) && Map3DRoadBridges.sideStreetRise.contains(rampAt540), "\(rampAt530), \(rampAt540)")
        let plateau = Map3DRoadBridges.half(.secondary, ramp: false)
        let grade = Map3DRoadBridges.sideStreetGrade(.tertiary)
        XCTAssertGreaterThan(rampAt530 - grade * (12 - plateau), Map3DRoadBridges.sideStreetStep, "lifted, it would stand a step over the street at 12 m")
        XCTAssertEqual(builder.roadRise(at: Point(x: 530, z: 505), along: (0, 1), onDeck: false).rise, 0, accuracy: 0.01, "so it stays on the ground")
        XCTAssertEqual(builder.roadRise(at: Point(x: 530, z: 512), along: (0, 1), onDeck: false).rise, 0, accuracy: 0.01)
        XCTAssertLessThan(rampAt540 - grade * (45 - plateau), Map3DRoadBridges.sideStreetStep)
        XCTAssertEqual(builder.roadRise(at: Point(x: 540, z: 500), along: (0, 1), onDeck: false).rise, rampAt540, accuracy: 0.05, "lifted to meet the ramp")
        XCTAssertEqual(builder.roadRise(at: Point(x: 540, z: 520), along: (0, 1), onDeck: false).rise,
                       max(0, rampAt540 - grade * (20 - plateau)), accuracy: 0.05, "and down at its grade")
    }
}

/// Decision 391 on the real map, beside the memory test that opens the
/// same demo.
extension Map3DSceneMemoryTests {
    /// Where the base map's road bridges cross the high-speed demo's track
    /// out of a tunnel, the whole network: each crossing point's road
    /// either clears a train over the bed, keeps under a viaduct's girder,
    /// or spans a cutting at the ground. Before decision 391 every bridge
    /// lay on the ground, through the bed and the embankments.
    func testTheDemosRoadBridgesClearTheTrack() throws {
        let world = try HighSpeedDemoTests.opened.get()
        let tiles = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let snapshot = world.railwaySnapshot()
        let metre = Map3DScene.Builder.metre
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world,
                                         heights: HighSpeedDemoTests.heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let cover = builder.trackCover
        // The 2,048 m squares the track runs through out of a tunnel.
        let side = 2_048.0
        var squares = Set<Map3DScene.ChunkKey>()
        for piece in cover.pieces where !piece.isTunnel {
            for p in [piece.a, piece.b] { squares.insert(Map3DScene.ChunkKey(column: Int((Double(p.x) / side).rounded(.down)), row: Int((Double(p.z) / side).rounded(.down)))) }
        }
        var crossings = 0, overCutting = 0, before: [Float] = [], after: [Float] = []
        let started = Date()
        for square in squares.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
            let region = WorldRegion(minX: Double(square.column) * side * metre, minY: Double(square.row) * side * metre,
                                     maxX: Double(square.column + 1) * side * metre, maxY: Double(square.row + 1) * side * metre)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: 0, originY: 0)
            builder.state.roadBridges = builder.bridgeDecks(of: map, frame: frame)
            for road in map.roads where road.bridgeLevel > 0 {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    guard let (start, end) = Map3DScene.Builder.clipSegment(a, b, to: road.bounds) else { continue }
                    let length = ((end.x - start.x) * (end.x - start.x) + (end.z - start.z) * (end.z - start.z)).squareRoot()
                    guard length > 0.01 else { continue }
                    let along = (x: (end.x - start.x) / length, z: (end.z - start.z) / length)
                    var seen = Set<Int>()
                    let low = Map3DTrackCover.key(x: Float(min(start.x, end.x)), z: Float(min(start.z, end.z)))
                    let high = Map3DTrackCover.key(x: Float(max(start.x, end.x)), z: Float(max(start.z, end.z)))
                    for row in low.row...high.row {
                        for column in low.column...high.column {
                            for index in cover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(index).inserted {
                                let piece = cover.pieces[index]
                                let pa = Map3DBaseMap.Point(x: Double(piece.a.x), z: Double(piece.a.z)), pb = Map3DBaseMap.Point(x: Double(piece.b.x), z: Double(piece.b.z))
                                guard !piece.isTunnel, let share = Map3DRoadBridges.crossing(start, end, pa, pb) else { continue }
                                let at = Map3DBaseMap.Point(x: start.x + (end.x - start.x) * share, z: start.z + (end.z - start.z) * share)
                                let rail = Map3DRoadBridges.nearest(at, pa, pb).point
                                let t = Float(((rail.x - pa.x) * (pb.x - pa.x) + (rail.z - pa.z) * (pb.z - pa.z)) / max((pb.x - pa.x) * (pb.x - pa.x) + (pb.z - pa.z) * (pb.z - pa.z), 1e-9))
                                let bed = piece.a.y + (piece.b.y - piece.a.y) * t - Map3DScene.Builder.bedDrop
                                let ground = builder.drawnGround(x: Float(at.x), z: Float(at.z))
                                crossings += 1
                                if bed <= ground - Map3DRoadBridges.overTrack {
                                    overCutting += 1
                                    continue
                                }
                                let lift = Map3DScene.Builder.lift(of: road.kind)
                                func short(_ top: Float) -> Float? {
                                    if top >= bed + Map3DRoadBridges.overTrack - 0.05 { return nil }
                                    if piece.isViaduct, top <= bed - Map3DRoadBridges.underViaduct + 0.05 { return nil }
                                    return bed + Map3DRoadBridges.overTrack - top
                                }
                                if let depth = short(ground + lift) { before.append(depth) }
                                if let depth = short(ground + lift + builder.roadRise(at: at, along: along, onDeck: true).rise) { after.append(depth) }
                            }
                        }
                    }
                }
            }
        }
        print("Map3DSceneMemoryTests: road bridges over the demo's track, \(squares.count) squares in \(Int(Date().timeIntervalSince(started))) s:",
              "\(crossings) crossings, \(overCutting) over a cutting; laid on the ground \(before.count) short (most \(before.max() ?? 0) m),",
              "raised \(after.count) short (most \(after.max() ?? 0) m)")
        XCTAssertGreaterThan(crossings, 20, "bridges cross the line")
        XCTAssertTrue(after.isEmpty, "\(after.count) crossings short of clearing the track, most \(after.max() ?? 0) m")
    }

    /// Decision 391 (續篇二, HANDOFF §4.12 第 6 點): where the base map's
    /// roads on the ground cross the demo's track out of a tunnel, the
    /// whole network. Before, each on an embankment or in a cutting ran
    /// into it (under the bank, cut by the cutting); now each goes over,
    /// clear of a train over the bed.
    func testTheDemosRoadsOnTheGroundGoOverItsEmbankmentsAndCuttings() throws {
        let world = try HighSpeedDemoTests.opened.get()
        let tiles = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let snapshot = world.railwaySnapshot()
        let metre = Map3DScene.Builder.metre
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world,
                                         heights: HighSpeedDemoTests.heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let side = 2_048.0
        var squares = Set<Map3DScene.ChunkKey>()
        for piece in builder.trackCover.pieces where !piece.isTunnel {
            for p in [piece.a, piece.b] { squares.insert(Map3DScene.ChunkKey(column: Int((Double(p.x) / side).rounded(.down)), row: Int((Double(p.z) / side).rounded(.down)))) }
        }
        var kinds: [Map3DRoadBridges.Crossing: Int] = [:], banks: [Float] = [], short: [Float] = [], unopened = 0
        for square in squares.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
            let region = WorldRegion(minX: Double(square.column) * side * metre, minY: Double(square.row) * side * metre,
                                     maxX: Double(square.column + 1) * side * metre, maxY: Double(square.row + 1) * side * metre)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: 0, originY: 0)
            // The square's own roads on the ground, each crossing counted once.
            var own = builder
            own.state.roadBridges = own.bridgeDecks(of: Map3DBaseMap(roads: map.roads.filter { $0.bridgeLevel == 0 }), frame: frame)
            for (kind, count) in own.state.roadBridges.crossings { kinds[kind, default: 0] += count }
            builder.state.roadBridges = builder.bridgeDecks(of: map, frame: frame)
            for join in own.state.roadBridges.joins {
                let ground = builder.drawnGround(x: Float(join.point.x), z: Float(join.point.z))
                let bed = join.height - Map3DRoadBridges.overTrack
                if bed > ground { banks.append(bed - ground) }
                let rise = builder.roadRise(at: join.point, along: (join.along.x, join.along.z), onDeck: false).rise
                if ground + rise < join.height - 0.05 { short.append(join.height - ground - rise) }
            }
            // Under an embankment tall enough, the road stays on the
            // ground and the bank opens over it.
            for opening in own.state.roadBridges.openings {
                let pieces = own.trackCover.pieces.filter { !$0.isTunnel && Map3DRoadBridges.nearest(opening.point, Map3DBaseMap.Point(x: Double($0.a.x), z: Double($0.a.z)),
                                                                                                 Map3DBaseMap.Point(x: Double($0.b.x), z: Double($0.b.z))).distance < 1 }
                if !pieces.contains(where: { !own.openings(of: [$0.a, $0.b]).spans.isEmpty }) { unopened += 1 }
            }
        }
        banks.sort()
        let quartiles = banks.isEmpty ? [] : [0, 0.25, 0.5, 0.75, 1].map { banks[Int(Float(banks.count - 1) * $0)] }
        print("Map3DSceneMemoryTests: roads on the ground across the demo's track:", kinds.sorted { "\($0.key)" < "\($1.key)" },
              "; embankments gone over, quartiles", quartiles.map { String(format: "%.1f", $0) })
        XCTAssertGreaterThan((kinds[.overCutting] ?? 0) + (kinds[.overEmbankment] ?? 0), 20)
        XCTAssertTrue(short.isEmpty, "\(short.count) crossings short of clearing the track, most \(short.max() ?? 0) m")
        XCTAssertEqual(unopened, 0, "embankments not open over the road under them")
    }
}
