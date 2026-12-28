import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2342: the street lights on the elevated roads' parapets
/// (ELEVATED-ROAD-PARAPET-LAMPS), and two link roads lying on each other at
/// one height (LINK-ON-LINK).
final class Map3DRoadParapetLampTests: XCTestCase {
    typealias Point = Map3DBaseMap.Point
    typealias Lamps = Map3DRoadParapetLamps

    /// A world 1,024 m square on ground 20 m high, on the map at `place`.
    private func flatWorld(_ place: (latitude: Double, longitude: Double)? = nil) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        if let place { world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude))) }
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        return world
    }

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .motorway, link: Bool = false, oneway: Bool = false) -> Map3DBaseMap.Road {
        var road = Map3DBaseMap.Road(kind: kind, isRamp: link, points: points.map { Point(x: $0.0, z: $0.1) },
                                     bounds: Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024), bridgeLevel: level)
        road.oneway = oneway
        return road
    }

    /// Streets under everything between x 100 and 900, so a bridge along x
    /// stands at its level's height.
    private var streets: [Map3DBaseMap.Road] {
        stride(from: 100.0, through: 900, by: 100).map { road([($0, 20), ($0, 1_000)], kind: .minor) }
    }

    /// The builder with `roads` laid, their decks, girders and lights.
    private func laid(_ roads: [Map3DBaseMap.Road], in world: GameWorld? = nil) throws -> (builder: Map3DScene.Builder, lamps: [Lamps.Lamp]) {
        let world = try world ?? flatWorld()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 65_536, maxY: 65_536), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadBridges = builder.bridgeDecks(of: Map3DBaseMap(roads: roads), frame: nil)
        return (builder, builder.roadParapetLamps(roads))
    }

    /// The highest face looking up under `p`, over what `meshes` draw.
    private func top(under p: Map3DPoint, in meshes: [Map3DMesh]) -> Float? {
        var best: Float?
        for mesh in meshes {
            for index in stride(from: 0, to: mesh.indices.count, by: 3) {
                let v = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] }
                guard v[0].ny > 0.5 else { continue }
                let d = (v[1].z - v[2].z) * (v[0].x - v[2].x) + (v[2].x - v[1].x) * (v[0].z - v[2].z)
                guard abs(d) > 1e-6 else { continue }
                let a = ((v[1].z - v[2].z) * (p.x - v[2].x) + (v[2].x - v[1].x) * (p.z - v[2].z)) / d
                let b = ((v[2].z - v[0].z) * (p.x - v[2].x) + (v[0].x - v[2].x) * (p.z - v[2].z)) / d
                guard a >= -1e-4, b >= -1e-4, a + b <= 1 + 1e-4 else { continue }
                best = max(best ?? -.infinity, a * v[0].y + b * v[1].y + (1 - a - b) * v[2].y)
            }
        }
        return best
    }

    // MARK: Where they stand

    /// Each stands on the top of the parapet the scene draws, on a level
    /// deck and on one coming down, straight and round a bend.
    func testEachLightStandsOnTheDrawnParapet() throws {
        for (level, line) in [(1, [(60.0, 500.0), (960, 500)]), (2, [(60, 500), (500, 500), (940, 640)]), (3, [(80, 420), (930, 610)])] {
            let roads = [road(line, level: level, kind: .trunk)] + streets
            var (builder, lamps) = try laid(roads)
            XCTAssertGreaterThan(lamps.count, 12, "level \(level)")
            // The lights are in the full detail alone.
            builder.meshes = [:]
            builder.addRoadBridges(roads)
            let drawn = Array(builder.meshes.values)
            for lamp in lamps {
                let parapet = try XCTUnwrap(top(under: lamp.foot, in: drawn), "level \(level): nothing under \(lamp.foot)")
                XCTAssertEqual(lamp.foot.y, parapet, accuracy: 0.03, "level \(level) at \(lamp.foot)")
                XCTAssertGreaterThan(lamp.foot.y - 20, Lamps.lowest)
                // Its arm over the deck: the parapet's height lower there.
                let head = lamp.foot + lamp.inward * Lamps.reach
                XCTAssertEqual(try XCTUnwrap(top(under: head, in: drawn)), lamp.foot.y - Map3DElevatedLook.roadBridge.parapet, accuracy: 0.45)
            }
        }
    }

    /// One over each pier: on a two-way road by turns, on a one-way road
    /// along the side its traffic keeps to.
    func testTheyStandAPiersSpacingApart() throws {
        for oneway in [false, true] {
            let lamps = try laid([road([(60, 500), (960, 500)], level: 1, oneway: oneway)] + streets).lamps.sorted { $0.foot.x < $1.foot.x }
            XCTAssertGreaterThan(lamps.count, 15)
            for (a, b) in zip(lamps, lamps.dropFirst()) {
                XCTAssertEqual(b.foot.x - a.foot.x, 38, accuracy: 0.01)
                XCTAssertEqual(a.foot.z == b.foot.z, oneway)
            }
            // Eastward, keeping right: the south side.
            if oneway { XCTAssertTrue(lamps.allSatisfy { $0.foot.z > 500 }) }
        }
        XCTAssertTrue((30...38).contains(Lamps.spacing))
    }

    /// A viaduct the map cuts into roads, each counted from its own first
    /// point: no two lights on one parapet closer than ``Map3DRoadParapetLamps/apart``.
    func testNoTwoCrowdWhereTheMapCutsAViaduct() throws {
        let cuts = [60.0, 200, 290, 415, 560, 602, 750, 960]
        let roads = zip(cuts, cuts.dropFirst()).map { road([($0, 500), ($1, 500)], level: 1, oneway: true) }
        let lamps = try laid(roads + streets).lamps.sorted { $0.foot.x < $1.foot.x }
        XCTAssertGreaterThan(lamps.count, 12)
        for (a, b) in zip(lamps, lamps.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.foot.x - a.foot.x, Float(Lamps.apart))
            XCTAssertLessThan(b.foot.x - a.foot.x, 100)
        }
        XCTAssertEqual(Lamps.spaced(lamps + lamps.map { .init(foot: $0.foot + Map3DPoint(1, 0, 0), along: $0.along, inward: $0.inward, pool: $0.pool, ring: $0.ring,
                                                               light: $0.light, level: $0.level, place: ($0.place.x + 2, $0.place.z)) }).map(\.place.x), lamps.map(\.place.x))
    }

    /// Two carriageways side by side: no light between them, where no
    /// parapet stands, nor where a link road leaves.
    func testNoneStandsWhereAnotherRoadLiesBeside() throws {
        let north = road([(960, 494), (60, 494)], level: 1, oneway: true), south = road([(60, 506), (960, 506)], level: 1, oneway: true)
        let lamps = try laid([north, south] + streets).lamps
        XCTAssertGreaterThan(lamps.count, 30)
        XCTAssertTrue(lamps.allSatisfy { $0.foot.z < 490 || $0.foot.z > 510 }, "none in the middle")
        let link = road([(400, 506), (640, 530)], level: 1, link: true)
        let joined = try laid([north, south, link] + streets).lamps
        XCTAssertTrue(joined.contains { $0.foot.x > 640 && $0.foot.z > 510 })
        // Where the link's lanes lie on the road's edge or within a metre and a half.
        XCTAssertFalse(joined.contains { (410...470).contains($0.foot.x) && $0.foot.z > 510 }, "none in the gap the link leaves by")
    }

    func testNoneOnWhatIsNoElevatedMainRoad() throws {
        let through = [(60.0, 500.0), (960.0, 500.0)]
        // A street's bridge, a link road's, a road on the ground, and a
        // bridge over nothing, on the ground.
        XCTAssertEqual(try laid([road(through, level: 1, kind: .secondary)] + streets).lamps.count, 0)
        XCTAssertEqual(try laid([road(through, level: 1, link: true)] + streets).lamps.count, 0)
        XCTAssertEqual(try laid([road(through)] + streets).lamps.count, 0)
        XCTAssertEqual(try laid([road(through, level: 1)]).lamps.count, 0)
        // An overpass 100 m long over one street.
        let street = road([(500, 20), (500, 1_000)], kind: .minor)
        XCTAssertEqual(try laid([road([(450, 500), (550, 500)], level: 1), street]).lamps.count, 0)
        XCTAssertGreaterThan(try laid([road([(400, 500), (600, 500)], level: 1), street]).lamps.count, 0)
    }

    /// A storey's viaduct over the other: the lower one has none under it.
    func testNoneReachesIntoTheRoadOverIt() throws {
        let low = road([(60, 500), (960, 500)], level: 1), high = road([(300, 100), (300, 900)], level: 2)
        let lamps = try laid([low, high] + streets).lamps
        XCTAssertFalse(lamps.contains { $0.level == 1 && abs($0.foot.x - 300) < 8 })
        XCTAssertTrue(lamps.contains { $0.level == 1 && abs($0.foot.x - 300) > 30 })
        XCTAssertTrue(lamps.contains { $0.level == 2 })
    }

    /// 青馬大橋 on Hong Kong's map: none from one anchorage to the other,
    /// and the viaducts leading to it have theirs.
    func testNoneOnASuspensionBridge() throws {
        let world = GameWorld.newOverseasGame(try HongKongBaseMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let tower = Map3DSuspensionBridge.tsingMa.towers[1]
        let origin = frame.worldPosition(latitude: tower.latitude, longitude: tower.longitude), reach = 1_900.0 * 64
        let region = WorldRegion(minX: origin.x - reach, minY: origin.y - reach, maxX: origin.x + reach, maxY: origin.y + reach)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: nil)
        let map = Map3DBaseMap(tiles: try HongKongBaseMapTests.tiles(), frame: frame, region: region, originX: origin.x, originY: origin.y)
        builder.state.roadBridges = builder.bridgeDecks(of: map, frame: frame)
        let bridge = try XCTUnwrap(Map3DSuspensionBridge.tsingMa.placed(frame: frame, origin: origin))
        let lamps = builder.roadParapetLamps(map.roads)
        XCTAssertGreaterThan(lamps.count, 40)
        for lamp in lamps {
            let at = bridge.station(x: lamp.foot.x, z: lamp.foot.z)
            XCTAssertFalse(bridge.ends.contains(at.along) && abs(at.across) <= Map3DSuspensionBridge.corridor, "\(at)")
        }
    }

    /// Nor on a landmark's bridge (關渡大橋), which has its own.
    func testNoneOnALandmarksBridge() throws {
        let arch = Map3DGuanduBridge.deck
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: arch.latitude, longitudeDegrees: arch.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let middle = frame.worldPosition(latitude: arch.latitude, longitude: arch.longitude)
        let reach = 900.0 * 64
        var builder = Map3DScene.Builder(originX: middle.x, originY: middle.y, region: WorldRegion(minX: middle.x - reach, minY: middle.y - reach, maxX: middle.x + reach, maxY: middle.y + reach),
                                         world: world)
        let placed = try XCTUnwrap(builder.archBridges().first)
        let ends = [placed.point(along: -700), placed.point(along: 700)]
        let line = Map3DBaseMap.Road(kind: .trunk, isRamp: false, points: ends.map { Point(x: Double($0.x), z: Double($0.z)) },
                                     bounds: Map3DBaseMap.Bounds(minX: -1_000, minZ: -1_000, maxX: 1_000, maxZ: 1_000), bridgeLevel: 1)
        builder.state.roadBridges = builder.bridgeDecks(of: Map3DBaseMap(roads: [line]), frame: frame)
        let lamps = builder.roadParapetLamps([line])
        XCTAssertTrue(builder.standsOnArchBridge(x: placed.point(along: 0).x, z: placed.point(along: 0).z))
        XCTAssertFalse(lamps.contains { builder.standsOnArchBridge(x: $0.foot.x, z: $0.foot.z) })
    }

    // MARK: Their light

    /// Each lit in its region's light, its pool on the deck and no wider
    /// than the parapets, and nothing of them but that light from afar.
    func testTheirLightIsTheRegionsAndStaysOnTheDeck() throws {
        let line = road([(60, 500), (960, 500)], level: 1, oneway: true)
        for (place, main) in [((25.0478, 121.5170), Map3DLampLight.warmLED), ((33.5902, 130.4017), .coolLED), ((34.7025, 135.4959), .coolLED),
                              ((22.3193, 114.1694), .warmLED), ((66.5039, 25.7294), .warmLED)] {
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: place.0, longitudeDegrees: place.1)))
            let (builder, lamps) = try laid([line] + streets, in: world)
            XCTAssertEqual(builder.look.streets.mainLampLight, main)
            XCTAssertGreaterThan(lamps.count, 15, "\(place)")
            // The side its traffic keeps to.
            XCTAssertTrue(lamps.allSatisfy { ($0.foot.z > 500) == !builder.look.streets.keepsLeft })
            for lamp in lamps {
                XCTAssertTrue(lamp.light == main || lamp.light == .sodium && builder.look.streets != .finland)
                XCTAssertEqual(lamp.light, builder.look.streets.lampLight(.motorway, at: lamp.place))
                let deck = lamp.foot.y - Map3DElevatedLook.roadBridge.parapet
                for p in lamp.ring + [lamp.pool] {
                    XCTAssertLessThanOrEqual(abs(p.z - 500), 6.5 - 0.3 + 0.001)
                    XCTAssertEqual(p.y, deck + Map3DShadow.lift, accuracy: 9 * 0.05 + 0.02)
                }
                // Wound as a street light's pool is, or it is not seen from above.
                for (a, b) in zip(lamp.ring, lamp.ring.dropFirst() + lamp.ring.prefix(1)) {
                    XCTAssertGreaterThanOrEqual((a.x - lamp.pool.x) * (b.z - lamp.pool.z) - (a.z - lamp.pool.z) * (b.x - lamp.pool.x), -0.001)
                }
            }
            XCTAssertTrue(builder.farMeshes.values.allSatisfy(\.vertices.isEmpty))
            let near = builder.nearMeshes.values.reduce(0) { $0 + $1.indices.count / 3 }
            XCTAssertLessThanOrEqual(near, lamps.count * 50, "\(near) triangles for \(lamps.count) lights")
            let lit = Set(builder.nearMeshes.values.flatMap(\.vertices).filter { $0.layer == Map3DVertex.glowing }.map { $0.color & 0xFF_FFFF })
            XCTAssertTrue(lit.contains(main.head & 0xFF_FFFF))
            XCTAssertEqual(builder.shadows.values.reduce(0) { $0 + $1.indices.count / 3 }, lamps.count * Map3DProp.poolRing.count)
        }
    }

    // MARK: LINK-ON-LINK

    /// Two links leaving one main road side by side, the shorter coming down
    /// at once: at one height while its middle lies on the other's lanes,
    /// then down no steeper than a ramp.
    func testALinkRoadStaysLevelWithTheLinkItLiesOn() throws {
        let main = road([(60, 500), (964, 500)], level: 1)
        let long = road([(300, 500), (420, 530), (900, 700)], level: 1, link: true)
        let short = road([(420, 530), (520, 562), (600, 620)], level: 1, link: true)
        var (builder, _) = try laid([main, long, short, road([(350, 200), (350, 900)], kind: .minor)])
        let bridges = builder.state.roadBridges
        let piece = try XCTUnwrap(bridges.pieces.firstIndex { $0.points.first?.x == 420 && $0.points.last?.x == 600 })
        let other = try XCTUnwrap(bridges.pieces.firstIndex { $0.isRamp && $0.points.last?.x == 900 })
        var before: Float?, on = 0
        for along in stride(from: 0.0, through: bridges.pieces[piece].travelled(to: Point(x: 600, z: 620)), by: 2.5) {
            let q = bridges.pieces[piece].point(along: along)
            let rise = builder.pieceRise(bridges, piece: piece, at: q)
            let near = zip(bridges.pieces[other].points, bridges.pieces[other].points.dropFirst()).map { Map3DRoadBridges.nearest(q, $0.0, $0.1).distance }.min()!
            if near < 3.2 {
                on += 1
                XCTAssertGreaterThanOrEqual(rise, builder.pieceRise(bridges, piece: other, at: q) - 0.45, "\(along) m along, on the other link")
            }
            if let before { XCTAssertLessThanOrEqual(abs(rise - before), 2.5 * 0.075 + 0.05, "a step at \(along)") }
            before = rise
        }
        XCTAssertGreaterThan(on, 10)
    }
}
