import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 941 (later, LEVEL-CROSSING-REAL-MAP; the owner's IMG_5594, 146:
/// 「已經是最新版 但遊戲還是沒有鋪平交道」): on a real-world map a road of the
/// base map crossing the track on the level ran on under the track's bed,
/// with no deck, barriers or booms: only a seeded street of a map with no
/// base map got a level crossing. Every road on the ground crossing the
/// track on the ground gets one now, the player's track and a real line's.
final class Map3DRealLevelCrossingTests: XCTestCase {
    /// A world 1,024 m square whose ground stands 20 m high, with a track
    /// along each of `lines` (scene z, metres) from x 64 m to 960 m, its
    /// rails' base `trackHeight` metres over the sea.
    private func flatWorld(lines: [Int64], trackHeight: Int64 = 20) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        for z in lines {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: z * 64, z: trackHeight * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .secondary) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// `roads` laid on `world` as a real map's are, with its track (and
    /// `real`, a real line's track on the ground, and `lightRail`, a light
    /// rail's), and the level crossings as the scene lays them.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road], real: [[Map3DPoint]] = [], lightRail: [[Map3DPoint]] = []) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realSurfaceLines = real
        builder.state.realTrains.realLightRailLines = lightRail
        builder.addRealLevelCrossings()
        return builder
    }

    private func meshes(_ builder: Map3DScene.Builder) -> [Map3DMesh] {
        Array(builder.meshes.values) + Array(builder.nearMeshes.values)
    }

    /// The highest road-coloured surface over scene point (`x`, `z`): the
    /// road, or a level crossing's deck and ramps in the road's colour.
    private func roadTop(_ x: Float, _ z: Float, in meshes: [Map3DMesh], kind: Map3DBaseMap.RoadKind = .secondary) -> Float? {
        Map3DTrenchTests.heights(over: x, z, in: meshes, colours: [Map3DPalette.road(kind)]).max()
    }

    /// The owner's screenshot: a road crossing the player's double track on
    /// the level. One crossing over both tracks, its deck over the rails,
    /// its barriers either side, its traffic over the deck, not through the
    /// bed.
    func testARoadCrossingTheTrackOnTheLevelGetsALevelCrossing() throws {
        let world = try flatWorld(lines: [510, 514])
        let builder = built(world, roads: [road([(500, 300), (500, 724)])])
        XCTAssertEqual(builder.state.roadBridges.crossings[.level], 2, "both tracks on the level")
        XCTAssertEqual(builder.state.streets.crossings.count, 1, "one crossing over the double track")
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(crossing.point.x, 500, accuracy: 0.1)
        XCTAssertEqual(crossing.point.z, 512, accuracy: 0.1)
        XCTAssertEqual(crossing.spread, 4, accuracy: 0.1)
        XCTAssertEqual(crossing.kind, .secondary)
        XCTAssertEqual(crossing.gateFeet.map(\.end), [-1, 1], "a barrier each side")
        let rails = Float(20) + Map3DScene.railLift
        XCTAssertEqual(crossing.point.y, rails, accuracy: 0.05)
        // The deck over both tracks, the road on the ground away from it.
        let meshes = meshes(builder)
        for z: Float in [510, 512, 514] {
            XCTAssertEqual(try XCTUnwrap(roadTop(500, z, in: meshes), "the deck at \(z)"), crossing.deckTop, accuracy: 0.05)
        }
        XCTAssertEqual(try XCTUnwrap(roadTop(500, 400, in: meshes)), 20 + Map3DScene.Builder.lift(of: .secondary), accuracy: 0.01)
        // The traffic over the deck and up its ramps, not through the bed.
        let lanes = builder.streetLife.lanes.flatMap(\.path.points).filter { abs($0.x - 500) < 1 }
        let overTrack = lanes.filter { abs($0.z - 512) < 2.5 }
        XCTAssertFalse(overTrack.isEmpty, "traffic over the track")
        XCTAssertTrue(overTrack.allSatisfy { $0.y >= crossing.deckTop - 0.01 }, "traffic over the deck: \(overTrack.map(\.y))")
        let ramp = lanes.filter { abs($0.z - 512) > crossing.deckHalfLength + 1 && abs($0.z - 512) < crossing.rampEnd - 1 }
        XCTAssertFalse(ramp.isEmpty, "traffic on the ramps")
        XCTAssertTrue(ramp.allSatisfy { $0.y > 20 + Map3DScene.Builder.lift(of: .secondary) + 0.05 }, "up the ramps")
    }

    /// A road over the track on a bank or in a cutting goes over it
    /// (decision 391); one passing under a viaduct goes under; one along
    /// the track or ending at it crosses nothing; a motorway never crosses
    /// on the level.
    func testOnlyARoadCrossingTheTrackOnTheLevelGetsOne() throws {
        for height in [Int64(18), 22] {
            let builder = built(try flatWorld(lines: [512], trackHeight: height), roads: [road([(500, 300), (500, 724)])])
            XCTAssertTrue(builder.state.streets.crossings.isEmpty, "track at \(height) m")
        }
        let viaduct = built(try flatWorld(lines: [512], trackHeight: 32), roads: [road([(500, 300), (500, 724)])])
        XCTAssertTrue(viaduct.state.streets.crossings.isEmpty, "under a viaduct")
        let level = try flatWorld(lines: [512])
        XCTAssertTrue(built(level, roads: [road([(100, 520), (900, 524)])]).state.streets.crossings.isEmpty, "along the track")
        XCTAssertTrue(built(level, roads: [road([(500, 300), (500, 511)])]).state.streets.crossings.isEmpty, "ending at the track")
        XCTAssertTrue(built(level, roads: [road([(500, 300), (500, 724)], kind: .motorway)]).state.streets.crossings.isEmpty, "a motorway")
        XCTAssertTrue(built(level, roads: [road([(500, 300), (500, 724)], level: 1)]).state.streets.crossings.isEmpty, "a road bridge")
    }

    /// A real line's track on the ground (decision 402), which the player
    /// has not bought, gets its level crossings too.
    func testARoadCrossingARealLineOnTheLevelGetsALevelCrossing() throws {
        let world = try flatWorld(lines: [])
        let rails = Float(20) + Map3DScene.railLift
        let real = [[Map3DPoint(64, rails, 600), Map3DPoint(960, rails, 600)], [Map3DPoint(64, rails, 604), Map3DPoint(960, rails, 604)]]
        let builder = built(world, roads: [road([(300, 300), (310, 900)], kind: .tertiary)], real: real)
        XCTAssertEqual(builder.state.streets.crossings.count, 1)
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(crossing.point.z, 602, accuracy: 0.2)
        XCTAssertEqual(crossing.spread, 4, accuracy: 0.1)
        XCTAssertEqual(crossing.kind, .tertiary)
        XCTAssertEqual(try XCTUnwrap(roadTop(crossing.point.x, 602, in: meshes(builder), kind: .tertiary)), crossing.deckTop, accuracy: 0.05)
    }

    // MARK: Whose map it is (decision 1936)

    /// Hong Kong's railways have no public level crossing: a road cutting
    /// the player's track there keeps its deck, so its traffic does not run
    /// through the bed, with no post, boom, cabinet or paint; the same
    /// ground in Finland, Japan and Taiwan has each its own post.
    func testHongKongsRailwaysHaveNoLevelCrossings() throws {
        let places: [(region: Map3DStreetRegion, latitude: Double, longitude: Double)] = [
            (.hongKong, 22.4442, 114.1701), (.taiwan, 23.7117, 120.5413), (.finland, 66.4978, 25.7056), (.japan, 33.5906, 130.3989),
        ]
        for place in places {
            var world = try flatWorld(lines: [510, 514])
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude)))
            let builder = built(world, roads: [road([(500, 300), (500, 724)])]), message = "\(place.region)"
            XCTAssertEqual(builder.state.streets.crossings.count, 1, message)
            let crossing = try XCTUnwrap(builder.state.streets.crossings.first, message)
            XCTAssertEqual(crossing.region, place.region)
            let units = Dictionary(uniqueKeysWithValues: Map3DScene.Builder.crossingGateModels.map { ($0.value, $0.key) })
            let standing = builder.props.values.joined().compactMap { units[$0.model] }
            let colours = Set(meshes(builder).flatMap(\.vertices).map(\.color))
            // Decision 1960: the yellow hatching is Taiwan's own; the others
            // keep the rubber panels and, where gated, the white stop lines.
            XCTAssertEqual(colours.contains(Map3DPalette.crossingHatch), place.region == .taiwan, "\(message): the hatching")
            XCTAssertEqual(crossing.isHatched, place.region == .taiwan, message)
            XCTAssertTrue(colours.contains(Map3DScene.Builder.crossingDeck), "\(message): the panels")
            XCTAssertFalse(colours.contains(Map3DScene.Builder.barrierRed), "\(message): a barrier in the meshes")
            let stopLines = builder.nearMeshes.values.flatMap(\.vertices).contains {
                $0.color == Map3DScene.Builder.stopWhite && abs(abs($0.position.z - 512) - (crossing.rampEnd + 1)) < 0.5 && abs($0.position.x - 500) < 12
            }
            XCTAssertEqual(stopLines, place.region != .hongKong, "\(message): the stop lines")
            XCTAssertEqual(try XCTUnwrap(roadTop(500, 512, in: meshes(builder)), message), crossing.deckTop, accuracy: 0.05, message)
            if place.region == .hongKong {
                XCTAssertTrue(crossing.gateFeet.isEmpty && standing.isEmpty, message)
                XCTAssertFalse(crossing.isGated)
            } else {
                XCTAssertEqual(crossing.gateFeet.count, 2, message)
                XCTAssertEqual(standing.filter { $0 == .post(in: place.region) }.count, 2, message)
                XCTAssertEqual(standing.filter { $0 == .taiwanSign }.count, place.region == .taiwan ? 2 : 0, message)
                XCTAssertEqual(standing.filter { $0 == .relayBox }.count, 1, message)
            }
        }
    }

    /// Decision 1960: a real line's heavy railway across a road on the
    /// level: none laid in Hong Kong, one in each of the others; a light
    /// rail's open one laid in all.
    func testARealRailwayInHongKongGetsNoLevelCrossing() throws {
        let rails = Float(20) + Map3DScene.railLift, line = [[Map3DPoint(64, rails, 600), Map3DPoint(960, rails, 600)]]
        for (region, latitude, longitude) in [(Map3DStreetRegion.hongKong, 22.4442, 114.1701), (.taiwan, 23.9, 121.0), (.finland, 66.4978, 25.7056),
                                              (.japan, 33.5906, 130.3989)] {
            var world = try flatWorld(lines: [])
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
            let street = [road([(500, 300), (500, 724)])]
            let railway = built(world, roads: street, real: line).state.streets.crossings
            XCTAssertEqual(railway.count, region == .hongKong ? 0 : 1, "\(region)")
            XCTAssertTrue(railway.allSatisfy { $0.region == region && $0.gateFeet.count == 2 }, "\(region)")
            let tram = built(world, roads: street, lightRail: line).state.streets.crossings
            XCTAssertEqual(tram.count, 1, "\(region)")
            XCTAssertTrue(tram.allSatisfy { $0.isLightRail && $0.gateFeet.isEmpty }, "\(region)")
        }
    }

    /// Taiwan's sign stands beside each post on every kind of road, square
    /// on and at a slant: off the lanes and the pavement, clear of the
    /// tracks, the post and the cabinet, on the traffic's side of the post
    /// and facing it.
    func testTaiwansSignStandsBesideThePost() throws {
        let model = try XCTUnwrap(Map3DScene.Builder.crossingGateModels[.taiwanSign])
        for lines: [Int64] in [[512], [510, 514]] {
            let world = try flatWorld(lines: lines)
            for kind in Map3DBaseMap.RoadKind.allCases where kind != .motorway {
                for lean in [-150.0, 0, 150] {
                    let builder = built(world, roads: [road([(500 - lean, 300), (500 + lean, 724)], kind: kind)]), message = "\(kind), \(lean), \(lines.count) tracks"
                    let crossing = try XCTUnwrap(builder.state.streets.crossings.first, message)
                    let signs = builder.props.values.joined().filter { $0.model == model }
                    XCTAssertEqual(signs.count, 2, message)
                    let cabinet = try relayBoxes(builder).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }
                    for sign in signs {
                        let m = sign.transform, foot = Map3DPoint(m[12], 0, m[14]), from = foot - Map3DPoint(crossing.point.x, 0, crossing.point.z)
                        XCTAssertEqual(m[13], 20, accuracy: 0.3, "\(message): on the ground")
                        for x: Float in [-0.5, 0.5] {
                            let edge = from + Map3DPoint(m[0], 0, m[2]) * x
                            XCTAssertGreaterThanOrEqual(abs(edge.dot(crossing.across)), crossing.halfWidth, "\(message): off the pavement")
                        }
                        for z in lines { XCTAssertGreaterThan(abs(foot.z - Float(z)), 3.5, message) }
                        // A road at a slant: the nearer post, not the way along it.
                        let (end, post) = try XCTUnwrap(crossing.gateFeet.min { (Map3DPoint($0.foot.x, 0, $0.foot.z) - foot).length
                                < (Map3DPoint($1.foot.x, 0, $1.foot.z) - foot).length })
                        XCTAssertGreaterThan((foot - Map3DPoint(post.x, 0, post.z)).length, 1, message)
                        XCTAssertGreaterThan(abs(foot.z - 512), abs(post.z - 512), "\(message): before the post")
                        for box in cabinet { XCTAssertGreaterThan((foot - box).length, 1.5, message) }
                        // Its +y, the faces', away from the track.
                        XCTAssertGreaterThan(Map3DPoint(m[4], 0, m[6]).dot(crossing.along) * end, 0.9, message)
                    }
                }
            }
        }
    }

    // MARK: The relay cabinet (decision 1912)

    private func relayBoxes(_ builder: Map3DScene.Builder) throws -> [Map3DInstance] {
        let model = try XCTUnwrap(Map3DScene.Builder.crossingGateModels[.relayBox])
        return builder.props.keys.sorted().flatMap { builder.props[$0] ?? [] }.filter { $0.model == model }
    }

    /// The corners of `box` on the ground, 1.2 × 0.7 m round its middle.
    private func corners(_ box: Map3DInstance) -> [Map3DPoint] {
        let m = box.transform
        return [(-0.6, -0.35), (0.6, -0.35), (0.6, 0.35), (-0.6, 0.35)].map { (x: Float, y: Float) in
            Map3DPoint(m[0] * x + m[4] * y + m[12], 0, m[2] * x + m[6] * y + m[14])
        }
    }

    /// On every kind of road, square on and at a slant, over one track and
    /// two: one cabinet, off the road and its pavement, clear of every
    /// track, on the ground, clear of the two posts, its door away from the
    /// track; it and the posts stay where the track's cells lose their
    /// street furniture.
    func testOneRelayCabinetStandsClearOfTheTrackAndTheRoad() throws {
        for lines: [Int64] in [[512], [510, 514]] {
            let world = try flatWorld(lines: lines)
            for kind in Map3DBaseMap.RoadKind.allCases where kind != .motorway {
                for lean in [-150.0, 0, 150] {
                    let message = "\(kind), \(lean), \(lines.count) tracks"
                    var builder = built(world, roads: [road([(500 - lean, 300), (500 + lean, 724)], kind: kind)])
                    let crossing = try XCTUnwrap(builder.state.streets.crossings.first, message)
                    let box = try XCTUnwrap(try relayBoxes(builder).first, message)
                    XCTAssertEqual(try relayBoxes(builder).count, 1, message)
                    XCTAssertEqual(box.transform[13], 20, accuracy: 0.01, message)
                    let middle = Map3DPoint(box.transform[12], 0, box.transform[14])
                    for corner in corners(box) {
                        for z in lines { XCTAssertGreaterThan(abs(corner.z - Float(z)), 3, "\(message): on the track") }
                        let across = abs((corner - Map3DPoint(crossing.point.x, 0, crossing.point.z)).dot(crossing.across))
                        XCTAssertGreaterThan(across, crossing.halfWidth + 0.2, "\(message): on the road")
                        for (_, foot) in crossing.gateFeet { XCTAssertGreaterThan((Map3DPoint(foot.x, 0, foot.z) - corner).length, 1, message) }
                    }
                    // Its door, +y, away from the track.
                    XCTAssertGreaterThan(box.transform[6] * (middle.z - 512), 0.99, message)
                    let post = try XCTUnwrap(Map3DScene.Builder.crossingGateModels[.taiwanPost])
                    builder.removeProps(on: Set((0..<16).flatMap { row in (0..<16).map { Map3DScene.ChunkKey(column: $0, row: row) } }))
                    XCTAssertEqual(try relayBoxes(builder).count, 1, message)
                    XCTAssertEqual(builder.props.values.joined().filter { $0.model == post }.count, 2, message)
                }
            }
        }
    }

    /// Where another track or road runs on one side it stands on the other;
    /// with both taken there is none, and the posts stand all the same.
    func testTheRelayCabinetKeepsOffWhatElseIsThere() throws {
        let street = road([(500, 300), (500, 724)])
        func side(_ builder: Map3DScene.Builder) throws -> [Float] {
            XCTAssertTrue(builder.state.streets.crossings.contains { $0.gateFeet.count == 2 })
            return try relayBoxes(builder).map { $0.transform[14] < 512 ? -1 : 1 }
        }
        let world = try flatWorld(lines: [512])
        XCTAssertEqual(try side(built(world, roads: [street])), [-1])
        let north = road([(100, 507), (900, 507)], kind: .minor), south = road([(100, 517), (900, 517)], kind: .minor)
        XCTAssertEqual(try side(built(world, roads: [street, north])), [1], "a road beside the track")
        XCTAssertEqual(try side(built(world, roads: [street, north, south])), [], "one each side")
    }
}
