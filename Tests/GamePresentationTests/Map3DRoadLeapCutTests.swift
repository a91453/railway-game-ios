import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1764: a road strip is cut on both sides of where its rise
/// leaps (a bridge's end with no road running on, so no ramp down from
/// it), so the road drawn steps up onto the deck there, as its lanes and
/// the buses on them do, instead of ramping up over the deck's first
/// 64 m (Fukuoka Tenjin's bus audit, 79 points off to 314 after decision
/// 1182's road beds).
final class Map3DRoadLeapCutTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A bridge's west end, where nothing ramps down from it, and the way
    /// along it.
    private struct Bridge {
        let end: Map3DBaseMap.Point
        let dx: Double, dz: Double
        var along: (x: Double, z: Double) {
            let length = (dx * dx + dz * dz).squareRoot()
            return (dx / length, dz / length)
        }

        func at(_ metres: Double) -> Map3DBaseMap.Point {
            Map3DBaseMap.Point(x: end.x + along.x * metres, z: end.z + along.z * metres)
        }
    }

    /// Eight bridges about 70 m long over the river, their ends 4 to 5 m
    /// off its banks, each a little off the last in where it ends and how
    /// it lies: which side of a leap a cut right at it falls on is a
    /// matter of rounding.
    private static let bridges = (0..<8).map { k in
        Bridge(end: .init(x: 225.37 + 0.13 * Double(k), z: 200.11 + 80 * Double(k)), dx: 70 - 0.3 * Double(k), dz: 6 + 0.7 * Double(k))
    }

    /// A level world 1,024 m square at 20 m, a river's water from x 230 to
    /// 290, and over it the bridges, that no road runs on from at either
    /// end, laid as a real map's.
    private func builder() throws -> Map3DScene.Builder {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0),
                                                       heights: Array(repeating: 20, count: side * side)))])
        let roads = Self.bridges.map { bridge in
            Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [bridge.end, .init(x: bridge.end.x + bridge.dx, z: bridge.end.z + bridge.dz)],
                              bounds: Self.bounds, bridgeLevel: 1)
        }
        let river = Map3DBaseMap.Area(cover: .water, rings: [[.init(x: 230, z: 0), .init(x: 290, z: 0), .init(x: 290, z: 1_024), .init(x: 230, z: 1_024)]],
                                      bounds: Self.bounds)
        let map = Map3DBaseMap(areas: [river], roads: roads)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        return builder
    }

    /// The cuts of each way from 4 m short of its end to 64 m past it
    /// (as a strip's first segment is cut) are on both sides of the leap,
    /// a few millimetres apart: one off the deck, at the ground's rise,
    /// and one on it, at the deck's.
    func testAWayIsCutOnBothSidesOfALeap() throws {
        var builder = try builder()
        for (k, bridge) in Self.bridges.enumerated() {
            let along = bridge.along
            let deck = builder.roadRise(at: bridge.at(1), along: along, onDeck: true).rise
            XCTAssertGreaterThan(deck, 2, "bridge \(k) stands over the ground at its end")
            XCTAssertEqual(builder.roadRise(at: bridge.at(-1), along: along, onDeck: true).rise, 0, "nothing ramps down from bridge \(k)'s end")
            let first = bridge.at(-4), last = bridge.at(64)
            let cuts = builder.raisedCuts(from: first, to: last, anchor: bridge.end, along: along, onDeck: true)
            let points = cuts.map { t in Map3DBaseMap.Point(x: first.x + (last.x - first.x) * t, z: first.z + (last.z - first.z) * t) }
            let rises = points.map { builder.roadRise(at: $0, along: along, onDeck: true).rise }
            // Metres from the end, along the way.
            let metres = points.map { ($0.x - bridge.end.x) * along.x + ($0.z - bridge.end.z) * along.z }
            let near = metres.indices.filter { abs(metres[$0]) < 0.01 }
            XCTAssertTrue(near.contains { rises[$0] == 0 }, "bridge \(k): a cut at the ground's rise within 1 cm of the end: \(zip(metres, rises).map { $0 })")
            XCTAssertTrue(near.contains { abs(rises[$0] - deck) < 0.05 }, "bridge \(k): a cut at the deck's rise within 1 cm of the end: \(zip(metres, rises).map { $0 })")
            XCTAssertEqual(cuts, cuts.sorted(), "in order along the way")
        }
    }

    /// The road drawn on each deck a metre, five and twenty metres in from
    /// its end stands at the deck's height, as its lane does there, not on
    /// a straight from the ground at the end to the next cut.
    func testTheRoadDrawnStepsOntoTheDeckWithItsLane() throws {
        var builder = try builder()
        let colour = Map3DPalette.road(.secondary)
        let triangles = (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
        let lanes = builder.streetLife.lanes.flatMap { lane in (0...Int(lane.path.length)).map { lane.path.at(Float($0)).point } }
        XCTAssertFalse(lanes.isEmpty)
        for (k, bridge) in Self.bridges.enumerated() {
            for metres in [1.0, 5.0, 20.0] {
                let p = bridge.at(metres)
                let drawn = try XCTUnwrap(Map3DTrenchTests.heights(over: Float(p.x), Float(p.z), in: triangles, colours: [colour]).max(),
                                          "bridge \(k), \(metres) m in")
                let expected = builder.roadGround(at: p, along: bridge.along, onDeck: true) + Map3DScene.Builder.lift(of: .secondary)
                    + builder.roadRise(at: p, along: bridge.along, onDeck: true).rise
                XCTAssertEqual(drawn, expected, accuracy: 0.15, "the road drawn \(metres) m in from bridge \(k)'s end")
                // A lane: its point nearest `p`.
                let on = lanes.min { hypot($0.x - Float(p.x), $0.z - Float(p.z)) < hypot($1.x - Float(p.x), $1.z - Float(p.z)) }!
                XCTAssertEqual(on.y, drawn, accuracy: 0.5, "a lane \(metres) m in on bridge \(k), on the road drawn")
            }
        }
    }

    /// Decision 2358: a street lifted 8 m at its middle, with no ramp down
    /// from there (a side street at a ramp's mouth it is not lifted to: the
    /// road drawn steps down, cut on both sides of the leap): its lane steps
    /// at the same place, with a point at each height, and is nowhere in the
    /// air between the two.
    func testALaneStepsWhereTheRoadDrawnDoes() throws {
        var builder = try builder()
        let at = Map3DBaseMap.Point(x: 500.3, z: 500.7)
        for along: (x: Double, z: Double) in [(1, 0), (0.6, 0.8)] {
            func point(_ metres: Double) -> Map3DBaseMap.Point { Map3DBaseMap.Point(x: at.x + along.x * metres, z: at.z + along.z * metres) }
            let street = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [point(-60), point(60)], bounds: Self.bounds)
            builder.state.roadBridges.grounds.append((.secondary, street.points, false))
            let number = builder.state.roadBridges.grounds.count - 1
            let ground = builder.roadGround(at: at, along: along, onDeck: false)
            builder.state.roadBridges.joins.append(.init(point: at, along: .init(x: along.x, z: along.z), half: 6, height: ground + 8, plateau: 12.3, grade: 0.06,
                                                         reach: 12.3, roads: [(number, 1)]))
            let low = Map3DRoadBridges.key(at.x - 20, at.z - 20), high = Map3DRoadBridges.key(at.x + 20, at.z + 20)
            for row in low.row...high.row {
                for column in low.column...high.column {
                    builder.state.roadBridges.joinCells[Map3DScene.ChunkKey(column: column, row: row)] = [builder.state.roadBridges.joins.count - 1]
                }
            }
            let before = builder.streetLife.lanes.count
            builder.addStreetLife(street)
            let lane = try XCTUnwrap(builder.streetLife.lanes.dropFirst(before).first)
            // The road drawn: cut at the ground's height and at the lifted
            // one, at the same place.
            let cuts = builder.raisedCuts(from: street.points[0], to: street.points[1], anchor: street.points[0], along: along, onDeck: false).map { Float($0 * 120) }
            let heights = lane.path.points.map(\.y)
            let foot = try XCTUnwrap(heights.min()), top = try XCTUnwrap(heights.max())
            XCTAssertEqual(top - foot, 8, accuracy: 0.05)
            for step in stride(from: Float(0), through: lane.path.length, by: 0.1) {
                let height = lane.path.at(step).point.y
                XCTAssertTrue(min(abs(height - foot), abs(height - top)) < 0.05, "\(step) m along, in the air at \(height)")
                if abs(abs(step - 60) - 12.3) > 0.06 { XCTAssertEqual(height, abs(step - 60) < 12.3 ? top : foot, accuracy: 0.05, "\(step) m along") }
            }
            for edge: Float in [60 - 12.3, 60 + 12.3] {
                XCTAssertGreaterThanOrEqual(cuts.filter { abs($0 - edge) < 0.02 }.count, 2, "the road drawn is cut on both sides of the leap at \(edge): \(cuts)")
            }
        }
    }
}
