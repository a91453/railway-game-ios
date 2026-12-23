import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1846: a deck's lanes stand on the deck drawn. Decision 1790
/// draws each deck of a stack at its own level's height; the lanes over
/// the same ground kept the nearest deck's, so where two levels run
/// together the cars and buses of one stood on the other's (Hong Kong
/// Mid-Levels' bus audit, 1,023 points off the road to 1,035).
final class Map3DStackedDeckLaneTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A level world 1,024 m square at 20 m with two decks over it, `low`
    /// and `high`, each a road of its own kind.
    private func builder(low: [(Double, Double)], high: [(Double, Double)]) throws -> Map3DScene.Builder {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0),
                                                       heights: Array(repeating: 20, count: side * side)))])
        func deck(_ points: [(Double, Double)], _ kind: Map3DBaseMap.RoadKind, level: Int) -> Map3DBaseMap.Road {
            Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { .init(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
        }
        let map = Map3DBaseMap(roads: [deck(low, .secondary, level: 1), deck(high, .primary, level: 2)])
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(map)
        return builder
    }

    /// Every metre of every lane is on a road of its own kind drawn there.
    private func assertLanesOnTheirDecks(_ builder: Map3DScene.Builder, _ what: String, line: UInt = #line) {
        let triangles = (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
        let colours = [Map3DPalette.road(.secondary), Map3DPalette.road(.primary)]
        XCTAssertEqual(builder.streetLife.lanes.count, 2, what, line: line)
        // The lower road's lane starts below the other's, both clear of
        // where they run together.
        let lanes = builder.streetLife.lanes.sorted { $0.path.at($0.path.length / 8).point.y < $1.path.at($1.path.length / 8).point.y }
        for (lane, colour) in zip(lanes, colours) {
            var off = 0, worst: Float = 0
            for metres in stride(from: Float(10), to: lane.path.length - 10, by: 1) {
                let on = lane.path.at(metres).point
                guard let drawn = Map3DTrenchTests.heights(over: on.x, on.z, in: triangles, colours: [colour]).min(by: { abs($0 - on.y) < abs($1 - on.y) }) else {
                    XCTFail("\(what): no deck drawn under the lane at \(on.x), \(on.z)", line: line)
                    return
                }
                if abs(on.y - drawn) > 0.5 { off += 1 }
                worst = max(worst, abs(on.y - drawn))
            }
            XCTAssertEqual(off, 0, "\(what): metres of a lane more than half a metre off its own deck, \(worst) m at worst", line: line)
        }
    }

    /// Two decks crossing at 10 degrees, within what the height of a road
    /// takes as its own way.
    func testLanesOfDecksCrossingAtASlightAngleKeepTheirOwnLevel() throws {
        assertLanesOnTheirDecks(try builder(low: [(100, 465), (900, 535)], high: [(100, 535), (900, 465)]), "braided")
    }

    /// A deck coming over another and running on along the same line.
    func testLanesOfADeckOverAnotherKeepTheirOwnLevel() throws {
        assertLanesOnTheirDecks(try builder(low: [(100, 500), (900, 500)], high: [(100, 580), (400, 500), (900, 500)]), "double-decker")
    }

    /// Where a road's own level hands over to another's: at and past the
    /// end where the other joins it end to end (Hong Kong Mid-Levels' link
    /// road of `layer` 4 running on as one of `layer` 2 at 22.27778,
    /// 114.15320), nowhere else along it.
    func testALevelHandsOverOnlyWhereAnotherJoinsItsEnd() {
        typealias Point = Map3DBaseMap.Point
        func handsOver(at x: Double, _ pieces: [(from: Double, to: Double, deck: Int, level: Int)], own level: Int) -> Bool {
            var bridges = Map3DRoadBridges()
            bridges.pieces = pieces.map {
                .init(kind: .secondary, points: [Point(x: $0.from, z: 0), Point(x: $0.to, z: 0)], deck: $0.deck, isRamp: true, level: $0.level)
            }
            let p = Point(x: x, z: 0)
            let candidates = pieces.enumerated().compactMap { number, piece -> (deck: Int, distance: Double, piece: Int)? in
                let distance = max(piece.from - x, x - piece.to, 0)
                return distance <= 4 ? (piece.deck, distance, number) : nil
            }
            return Map3DScene.Builder.handsOver(candidates.filter { bridges.pieces[$0.piece].level == level }, of: candidates, in: bridges, at: p)
        }
        // A level 4 road from 0 to 100, going on as a level 2 road.
        let joined = [(from: 0.0, to: 100.0, deck: 0, level: 4), (from: 100.0, to: 200.0, deck: 0, level: 2)]
        XCTAssertFalse(handsOver(at: 50, joined, own: 4), "along it")
        XCTAssertFalse(handsOver(at: 98, joined, own: 4), "2 m short of its end")
        XCTAssertTrue(handsOver(at: 100, joined, own: 4), "at its end")
        XCTAssertTrue(handsOver(at: 100, joined, own: 2), "at the other's")
        XCTAssertTrue(handsOver(at: 103, joined, own: 4), "past its end, over the other")
        // Its own level goes on past a tile's edge, another branching off there.
        let seam = joined + [(from: 100.0, to: 200.0, deck: 0, level: 4)]
        XCTAssertFalse(handsOver(at: 100, seam, own: 4), "its own level goes on")
        // Another deck over it, not joined to it.
        let stacked = [(from: 0.0, to: 100.0, deck: 0, level: 4), (from: 100.0, to: 200.0, deck: 1, level: 5)]
        XCTAssertFalse(handsOver(at: 100, stacked, own: 4), "another deck")
        let over = [(from: 0.0, to: 100.0, deck: 0, level: 4), (from: 0.0, to: 200.0, deck: 0, level: 5)]
        XCTAssertFalse(handsOver(at: 100, over, own: 4), "a deck running over its end")
    }
}
