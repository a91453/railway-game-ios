import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2256: Taiwan's elevated roads held up where a reference says
/// they are viaducts, a high road crossing over a low railway viaduct
/// (ROAD-OVER-LOW-VIADUCT), and a link road's bridge level with its main
/// road while it lies on it (LINK-DECK-DIP).
final class Map3DRoadOverpassControlTests: XCTestCase {
    typealias Point = Map3DBaseMap.Point

    /// A world 1,024 m square on ground 20 m high, tracks along `tracks`:
    /// their z and their height over the sea, metres.
    private func flatWorld(tracks: [(z: Int64, height: Int64)] = []) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        for track in tracks {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: track.z * 64, z: track.height * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private func road(_ points: [(Double, Double)], level: Int = 0, kind: Map3DBaseMap.RoadKind = .motorway, link: Bool = false) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: link, points: points.map { Point(x: $0.0, z: $0.1) },
                          bounds: Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024), bridgeLevel: level)
    }

    private func decks(_ world: GameWorld, _ roads: [Map3DBaseMap.Road], frame: RealWorldFrame? = nil) -> (builder: Map3DScene.Builder, bridges: Map3DRoadBridges) {
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.addGround()
        let bridges = builder.bridgeDecks(of: Map3DBaseMap(roads: roads), frame: frame)
        builder.state.roadBridges = bridges
        return (builder, bridges)
    }

    private static let bed = Float(32) + Map3DScene.railLift - Map3DScene.Builder.bedDrop - 20

    // MARK: ROAD-OVER-LOW-VIADUCT

    /// A third-level road crossing a low viaduct square on clears its
    /// trains, stays up on both sides of it, and a first-level one passes
    /// under its girder.
    func testAHighRoadCrossesOverALowViaductAndALowOneUnderIt() throws {
        let world = try flatWorld(tracks: [(512, 32)])
        for level in [2, 3] {
            var (builder, bridges) = decks(world, [road([(500, 60), (500, 964)], level: level)])
            XCTAssertTrue(builder.trackCover.pieces.contains(where: \.isViaduct))
            for z in stride(from: 80.0, through: 940, by: 20) {
                let rise = builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: z))
                // The level's own near the track, no hole (it comes down
                // to its ends from there on).
                if abs(z - 512) <= 80 { XCTAssertGreaterThanOrEqual(rise, Map3DRoadBridges.rise(ofLevel: level) - 0.01, "level \(level) at \(z)") }
            }
            XCTAssertGreaterThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: 512)), Self.bed + Map3DRoadBridges.overTrack - 0.05)
        }
        var (builder, bridges) = decks(world, [road([(500, 60), (500, 964)], level: 1)])
        XCTAssertLessThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: 512)), Self.bed - Map3DRoadBridges.underViaduct + 0.05)
    }

    /// Under a tall viaduct, whose girder is nearer its level than the top
    /// of its trains, a second-level road still passes.
    func testASecondLevelRoadPassesUnderATallViaduct() throws {
        let world = try flatWorld(tracks: [(512, 44)])
        let street = road([(300, 440), (700, 440)], kind: .minor)
        var (builder, bridges) = decks(world, [road([(500, 60), (500, 964)], level: 2), street])
        XCTAssertLessThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: 512)), Self.bed + 12 - Map3DRoadBridges.underViaduct + 0.05)
        XCTAssertGreaterThan(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: 512)), 9)
    }

    /// Two tracks side by side, one a little too high for the road's level
    /// to ride over by itself: over both, never over one and through the
    /// other's trains.
    func testARoadRidesOverBothTracksOfAPair() throws {
        // The heights either side of where a second-level road changes its
        // mind, found from the rule itself.
        let rise = Map3DRoadBridges.rise(ofLevel: 2)
        let turn = rise + (Map3DRoadBridges.underViaduct - Map3DRoadBridges.overTrack) / 2 - Map3DScene.railLift + Map3DScene.Builder.bedDrop + 20
        let low = Int64(turn.rounded(.down)), high = low + 1
        let world = try flatWorld(tracks: [(500, low), (520, high)])
        var (builder, bridges) = decks(world, [road([(500, 60), (500, 964)], level: 2)])
        XCTAssertTrue(bridges.decks[0].bounds.allSatisfy(\.isFloor), "no ceiling between the two")
        for (z, height) in [(500.0, low), (520.0, high)] {
            let bed = Float(height) + Map3DScene.railLift - Map3DScene.Builder.bedDrop - 20
            XCTAssertGreaterThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: z)), bed + Map3DRoadBridges.overTrack - 0.05, "over the track at \(z)")
        }
    }

    /// One deck of a high road over the viaduct and a street's bridge
    /// joined to it far off, which passes under the viaduct: neither is
    /// dragged to the other's height at the track.
    func testALowBridgeOfTheSameDeckStaysUnderTheViaduct() throws {
        let world = try flatWorld(tracks: [(512, 32)])
        // The street leaves the high road's end at z = 60 and comes back
        // under the track 400 m east of it.
        let roads = [road([(300, 60), (300, 964)], level: 3), road([(300, 60), (700, 60), (700, 964)], level: 1, kind: .secondary)]
        var (builder, bridges) = decks(world, roads)
        XCTAssertEqual(bridges.pieces[0].deck, bridges.pieces[1].deck, "one deck")
        XCTAssertGreaterThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 300, z: 512)), Self.bed + Map3DRoadBridges.overTrack - 0.05)
        XCTAssertLessThanOrEqual(builder.pieceRise(bridges, piece: 1, at: Point(x: 700, z: 512)), Self.bed - Map3DRoadBridges.underViaduct + 0.05)
        for z in stride(from: 440.0, through: 580, by: 20) {
            XCTAssertGreaterThanOrEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 300, z: z)), 20.99, "the high road at \(z)")
        }
    }

    // MARK: LINK-DECK-DIP

    /// A link road leaving a viaduct at a slant: level with the main road
    /// as long as it lies on its surface, however short the way from there
    /// to its open end is, then down no steeper than a ramp.
    func testALinkRoadStaysLevelWithItsMainRoadWhileItLiesOnIt() throws {
        let world = try flatWorld()
        for run in [90.0, 150, 260] {
            let main = road([(60, 500), (964, 500)], level: 1)
            // 1 in 10 away from the main road's line.
            let link = road([(400, 500), (400 + run, 500 + run / 10)], level: 1, link: true)
            let beyond = road([(400 + run, 500 + run / 10), (900, 500 + run / 10)], link: true)
            let street = road([(520, 200), (520, 800)], kind: .minor)
            var (builder, bridges) = decks(world, [main, link, beyond, street])
            let piece = try XCTUnwrap(bridges.pieces.firstIndex(where: \.isRamp)), other = try XCTUnwrap(bridges.pieces.firstIndex { !$0.isRamp })
            let touching = Double(Map3DRoadBridges.half(.motorway))
            var before: Float?, lowest = Float.infinity
            for along in stride(from: 0.0, through: run, by: 2) {
                let q = bridges.pieces[piece].point(along: along)
                let rise = builder.pieceRise(bridges, piece: piece, at: q), level = builder.pieceRise(bridges, piece: other, at: Point(x: q.x, z: 500))
                if q.z - 500 < touching - 1 {
                    XCTAssertEqual(rise, level, accuracy: 0.4, "\(run) m link, \(along) m along, on the main road")
                }
                if let before {
                    XCTAssertLessThanOrEqual(rise, before + 0.05, "\(run) m link rises again at \(along)")
                    XCTAssertLessThanOrEqual(before - rise, 2 * 0.075 + 0.02, "\(run) m link too steep at \(along)")
                }
                before = rise
                lowest = min(lowest, rise)
            }
            if run == 260 { XCTAssertLessThan(lowest, 7, "a long link still comes down inside its bridge") }
        }
    }

    /// The other way round: a bridge's own end still comes down inside it,
    /// so its ramp does not run further into the streets.
    func testABridgesOwnEndStillComesDown() throws {
        let world = try flatWorld()
        var (builder, bridges) = decks(world, [road([(400, 500), (600, 500)], level: 1), road([(500, 200), (500, 800)], kind: .minor)])
        XCTAssertEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 401, z: 500)), 6, accuracy: 0.2)
        XCTAssertEqual(builder.pieceRise(bridges, piece: 0, at: Point(x: 500, z: 500)), 9, accuracy: 0.01)
    }

    // MARK: The reference points

    func testTheTableIsWholeAndInTaiwan() throws {
        let region = try XCTUnwrap(Map3DRoadOverpassControlPoints.regions.first)
        XCTAssertEqual(region.count, 12_391)
        let all = Map3DRoadOverpassControlPoints.points(latitudes: 21.8...25.4, longitudes: 119.9...122.1)
        XCTAssertEqual(all.count, 12_391)
        XCTAssertTrue(all.allSatisfy { (5...27).contains($0.rise) && (21.8...25.4).contains($0.latitude) && (119.9...122.1).contains($0.longitude) })
        XCTAssertEqual(Set(all.map { "\($0.latitude) \($0.longitude)" }).count, all.count, "no point twice")
        // Taipei has them, the sea and Hong Kong do not.
        XCTAssertGreaterThan(Map3DRoadOverpassControlPoints.points(latitudes: 25.04...25.05, longitudes: 121.53...121.54).count, 10)
        XCTAssertTrue(Map3DRoadOverpassControlPoints.points(latitudes: 23.0...23.01, longitudes: 119.95...119.96).isEmpty)
        XCTAssertTrue(Map3DRoadOverpassControlPoints.points(latitudes: 22.2...22.5, longitudes: 113.9...114.3).isEmpty)
    }

    /// Decision 2346: a range wholly beside a table finds nothing in it,
    /// even with points in every edge square and corner. Clamped to the
    /// table, it found those of the nearest edge.
    func testARangeBesideATableDoesNotFindItsEdgeSquares() {
        // A point in the middle of squares 0, 200 and 400 north by 0, 100
        // and 255 east, but not the middle one (the same table on Android).
        let region = Map3DRoadOverpassControlPoints.Region(
            latitude: 3_000, longitude: 13_000,
            encoded: "AAAAAUmfPgAAZAFJnz4AAP8BSZ8+yAAAAUmfPsgA/wFJnz6QAQABSZ8+kAFkAUmfPpAB/wFJnz4=")
        func count(_ latitudes: ClosedRange<Double>, _ longitudes: ClosedRange<Double>) -> Int {
            Map3DRoadOverpassControlPoints.points(in: [region], latitudes: latitudes, longitudes: longitudes).count
        }
        XCTAssertEqual(region.count, 8)
        for (side, latitudes, longitudes) in [
            ("south", 29.0...29.995, 129.0...134.0), ("north", 34.015...35.0, 129.0...134.0),
            ("west", 29.0...35.0, 129.0...129.995), ("east", 29.0...35.0, 132.565...134.0),
            ("south-west", 29.0...29.5, 129.0...129.5), ("north-east", 34.5...35.0, 133.0...134.0),
            ("far", 66.4...66.6, 25.6...25.8),
        ] {
            XCTAssertEqual(count(latitudes, longitudes), 0, side)
        }
        // The edges themselves are still looked up, and the whole table is.
        XCTAssertEqual(count(29.0...30.005, 129.0...134.0), 3, "row 0")
        XCTAssertEqual(count(34.005...35.0, 129.0...134.0), 3, "row 400")
        XCTAssertEqual(count(29.0...35.0, 129.0...130.005), 3, "column 0")
        XCTAssertEqual(count(29.0...35.0, 132.555...134.0), 3, "column 255")
        XCTAssertEqual(count(29.0...35.0, 129.0...134.0), 8)
    }

    /// Two tables side by side, Kyushu's west and east of 131.10° E: each
    /// answers for its own side, and a range over both finds every point
    /// once. The bits are what `tools/road-overpass` and Android have too.
    func testTablesSideBySideKeepToTheirOwnSides() {
        typealias Controls = Map3DRoadOverpassControlPoints
        let west = Controls.Region(latitude: 3_090, longitude: 12_940, encoded: "DwGoAbVVYRABqQJuPhfpxj4=")
        let east = Controls.Region(latitude: 3_090, longitude: 13_110, encoded: "EAEAAg8AF2qhaBEBAQH7DSc=")
        func bits(_ regions: [Controls.Region], _ longitudes: ClosedRange<Double>) -> [[UInt64]] {
            Controls.points(in: regions, latitudes: 33.6...33.65, longitudes: longitudes)
                .map { [$0.latitude.bitPattern, $0.longitude.bitPattern, UInt64($0.rise.bitPattern)] }
        }
        let western: [[UInt64]] = [
            [0x4040_cf13_6a40_0fbb, 0x4060_62ab_b44e_50c6, 0x41a8_0000],
            [0x4040_cf98_73ff_ac1d, 0x4060_6333_0941_c821, 0x4160_0000],
            [0x4040_d000_a7c5_ac47, 0x4060_62ea_4a8c_154d, 0x4110_0000],
        ]
        let eastern: [[UInt64]] = [
            [0x4040_cf98_73ff_ac1d, 0x4060_6333_3333_3333, 0x4170_0000],
            [0x4040_d06e_19b9_0eaa, 0x4060_635e_f1fd_debe, 0x4120_0000],
            [0x4040_d10a_137f_38c5, 0x4060_6397_4e65_bea1, 0x41d8_0000],
        ]
        XCTAssertEqual(bits([west, east], 131.0...131.095), western)
        XCTAssertEqual(bits([west, east], 131.105...131.2), eastern)
        XCTAssertEqual(bits([west, east], 131.0...131.2), western + eastern)
        XCTAssertEqual(bits([east, west], 131.0...131.2), eastern + western, "in the tables' order")
        // Taiwan's table beside them neither gives nor takes any.
        XCTAssertEqual(bits(Controls.regions + [west, east], 131.0...131.2), western + eastern)
        let taiwan = Controls.points(in: Controls.regions + [west, east], latitudes: 21.8...25.4, longitudes: 119.9...122.1)
        XCTAssertEqual(taiwan.count, 12_391)
        XCTAssertEqual(taiwan, Controls.points(latitudes: 21.8...25.4, longitudes: 119.9...122.1))
    }

    /// A viaduct crossing nothing lay on the ground; where the reference
    /// has it up, it is held up, smoothly, at most at its own level; a
    /// link road and a scene with no place on the Earth are left alone.
    func testTheReferenceHoldsUpAViaductThatCrossesNothing() throws {
        let control = try XCTUnwrap(Map3DRoadOverpassControlPoints.points(latitudes: 25.04...25.05, longitudes: 121.53...121.54).max { $0.rise < $1.rise })
        XCTAssertGreaterThan(control.rise, 9)
        let world = try flatWorld()
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: control.latitude, longitudeDegrees: control.longitude))
        let frame = RealWorldFrame(anchor: anchor, bounds: world.bounds)
        let bridge = road([(112, 512), (912, 512)], level: 1)
        var (plain, without) = decks(world, [bridge])
        XCTAssertEqual(plain.pieceRise(without, piece: 0, at: Point(x: 512, z: 512)), 0, "on the ground without a place")
        var (builder, held) = decks(world, [bridge], frame: frame)
        XCTAssertEqual(builder.pieceRise(held, piece: 0, at: Point(x: 512, z: 512)), 9, accuracy: 0.01, "its own level, not the reference's \(control.rise) m")
        var before: Float?
        for x in stride(from: 112.0, through: 912, by: 4) {
            let rise = builder.pieceRise(held, piece: 0, at: Point(x: x, z: 512))
            XCTAssertLessThanOrEqual(rise, 9.01)
            if let before { XCTAssertLessThanOrEqual(abs(rise - before), 4 * 0.05 + 0.01, "a step at \(x)") }
            before = rise
        }
        let link = decks(world, [road([(112, 512), (912, 512)], level: 1, link: true)], frame: frame)
        XCTAssertTrue(link.bridges.decks.allSatisfy(\.controls.isEmpty))
    }

    /// The reference never outweighs the track: under a viaduct the road
    /// keeps under its girder, over it, over its trains.
    func testTheReferenceGivesWayToTheTrack() throws {
        let control = try XCTUnwrap(Map3DRoadOverpassControlPoints.points(latitudes: 25.04...25.05, longitudes: 121.53...121.54).max { $0.rise < $1.rise })
        let world = try flatWorld(tracks: [(512, 32)])
        let frame = RealWorldFrame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: control.latitude, longitudeDegrees: control.longitude)), bounds: world.bounds)
        var (low, under) = decks(world, [road([(512, 112), (512, 912)], level: 1)], frame: frame)
        XCTAssertFalse(under.decks[0].controls.isEmpty)
        XCTAssertLessThanOrEqual(low.pieceRise(under, piece: 0, at: Point(x: 512, z: 512)), Self.bed - Map3DRoadBridges.underViaduct + 0.05)
        var (high, over) = decks(world, [road([(512, 112), (512, 912)], level: 3)], frame: frame)
        XCTAssertGreaterThanOrEqual(high.pieceRise(over, piece: 0, at: Point(x: 512, z: 512)), Self.bed + Map3DRoadBridges.overTrack - 0.05)
    }
}
