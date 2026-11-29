import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 865's later note (STREET-FURNITURE-FOOT, the height plan's
/// phase 4): what stands beside a road stood on the nearest road's bed,
/// 0.26 m over it, wherever it was: a pole beside a lane (which has no
/// pavement) in the air over the ground, a light under the pavement of a
/// higher road beside its own, a signal in the lanes of the road it does
/// not face. It stands on what the scene draws at its foot now
/// (``Map3DScene/Builder/roadside(at:onDeck:)``).
final class Map3DStreetFurnitureFootTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    /// A world 1,024 m square, level at 20 m, or a hillside climbing east
    /// 16 m a 64 m corner (25 %).
    private func world(hillside: Bool) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        let heights: [Int16] = (0..<(side * side)).map { Int16(hillside ? 20 + 16 * ($0 % side) : 20) }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        return world
    }

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds)
    }

    /// `roads` laid on `world` as a real map's are.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road]) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let map = Map3DBaseMap(roads: roads)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        builder.addTrenches()
        return builder
    }

    private func triangles(_ builder: Map3DScene.Builder) -> [[Map3DVertex]] {
        (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
    }

    /// The feet of the `prop`s standing in `builder`'s scene.
    private func feet(of prop: Map3DProp, in builder: Map3DScene.Builder) throws -> [Map3DPoint] {
        let model = try XCTUnwrap(Map3DScene.Builder.propModels[prop])
        return builder.props.values.flatMap { $0 }.filter { $0.model == model }.map { Map3DPoint($0.transform[12], $0.transform[13], $0.transform[14]) }
    }

    /// The hillside's ground at `x` metres east.
    private func hill(_ x: Float) -> Float { 20 + x / 4 }

    /// A lane has no pavement: the poles beside it stand on the ground,
    /// not a pavement's height over the lane's bed in the air.
    func testAPoleBesideALaneStandsOnTheGround() throws {
        var builder = built(try world(hillside: false), roads: [road([(500, 40), (500, 984)], kind: .minor)])
        let poles = try feet(of: .pole, in: builder)
        XCTAssertGreaterThan(poles.count, 10, "a pole every 38 m")
        for foot in poles {
            XCTAssertEqual(abs(foot.x - 500), 3.1, accuracy: 0.01, "0.6 m past the lane's edge")
            XCTAssertEqual(foot.y, builder.drawnGround(x: foot.x, z: foot.z), accuracy: 0.001, "on the ground at \(foot)")
        }
    }

    /// A lane along a hillside is filled level, a wall down its downhill
    /// side: the poles uphill stand on the ground there; those downhill,
    /// where the ground is a wall's height under the lane, at the lane's
    /// height on a plinth from the ground up to their feet.
    func testAPoleBesideAWalledLaneStandsOnAPlinth() throws {
        var builder = built(try world(hillside: true), roads: [road([(500, 40), (500, 984)], kind: .minor)])
        let all = triangles(builder)
        let bed = hill(502.5) - Map3DRoadBed.slack
        let poles = try feet(of: .pole, in: builder)
        let uphill = poles.filter { $0.x > 500 }, downhill = poles.filter { $0.x < 500 }
        XCTAssertGreaterThan(uphill.count, 5)
        XCTAssertGreaterThan(downhill.count, 5)
        for foot in uphill {
            XCTAssertEqual(foot.y, builder.drawnGround(x: foot.x, z: foot.z), accuracy: 0.001, "on the ground uphill at \(foot)")
        }
        for foot in downhill {
            XCTAssertEqual(foot.y, bed + Map3DScene.Builder.sidewalkLift, accuracy: 0.02, "at the lane's height at \(foot)")
            let concrete = Map3DTrenchTests.heights(over: foot.x, foot.z, in: all, colours: [Map3DPalette.concrete])
            XCTAssertEqual(try XCTUnwrap(concrete.max(), "a plinth under \(foot)"), foot.y, accuracy: 0.001, "the plinth's top under its foot")
            // Out past the foot, and back to the wall under the lane's edge.
            XCTAssertFalse(Map3DTrenchTests.heights(over: foot.x - 0.25, foot.z, in: all, colours: [Map3DPalette.concrete]).isEmpty)
            XCTAssertFalse(Map3DTrenchTests.heights(over: 497.45, foot.z, in: all, colours: [Map3DPalette.concrete]).isEmpty)
        }
        // And down into the ground: its sides reach under the lowest
        // ground under it.
        let sides = all.flatMap { $0 }.filter { $0.color != Map3DPalette.concrete && abs($0.x - 496.6) < 0.01 }
        let foot = try XCTUnwrap(downhill.first)
        let low = sides.filter { abs($0.z - foot.z) < 0.31 }.map(\.y).min()
        XCTAssertLessThan(try XCTUnwrap(low, "its outer side"), hill(496.6), "into the ground")
    }

    /// Two roads side by side: a light planned on one's pavement where
    /// the other's lanes lie steps out to their edge; where there is no
    /// room between the two roads' lanes, none stands. Nothing stands in a
    /// road's lanes.
    func testNothingStandsInARoadsLanes() throws {
        // A tertiary road (7 m of lanes, a light 0.5 m past them) and a
        // lane whose edge lies 0.1 m nearer than the light.
        let stepped = built(try world(hillside: false), roads: [road([(500, 40), (500, 984)], kind: .tertiary),
                                                                 road([(506.4, 40), (506.4, 984)], kind: .minor)])
        let lights = try feet(of: .lamp, in: stepped)
        let between = lights.filter { $0.x > 500 }
        XCTAssertGreaterThan(between.count, 5)
        for foot in between {
            XCTAssertEqual(foot.x, 503.6, accuracy: 0.01, "0.3 m out of the lane, at \(foot)")
            XCTAssertEqual(foot.y, 20 + Map3DScene.Builder.sidewalkLift, accuracy: 0.001, "on the pavement at \(foot)")
        }
        XCTAssertGreaterThan(lights.filter { $0.x < 500 }.count, 5, "the other side's as they were")
        // The lane's edge 1 m inside the light's place: no room.
        let crowded = built(try world(hillside: false), roads: [road([(500, 40), (500, 984)], kind: .tertiary),
                                                                 road([(505.5, 40), (505.5, 984)], kind: .minor)])
        let kept = try feet(of: .lamp, in: crowded)
        XCTAssertTrue(kept.filter { $0.x > 500 }.isEmpty, "none between the two: \(kept.filter { $0.x > 500 })")
        XCTAssertGreaterThan(kept.filter { $0.x < 500 }.count, 5)
        for builder in [stepped, crowded] {
            for foot in builder.props.values.flatMap({ $0 }).map({ Map3DBaseMap.Point(x: Double($0.transform[12]), z: Double($0.transform[14])) }) {
                XCTAssertTrue(builder.state.roadBed.tops(at: foot, onDeck: false).allSatisfy { $0.lane == nil }, "in a road's lanes at \(foot)")
            }
        }
    }

    /// Where two roads' beds overlap at two heights, what stands there
    /// stands on the higher road's pavement (which covers the lower's),
    /// not under it on the nearer road's.
    func testTheHigherRoadsPavementCarriesWhatStandsOnIt() throws {
        var bed = Map3DRoadBed()
        func piece(_ x: Double, level: Float, kind: Map3DBaseMap.RoadKind) -> Map3DRoadBed.Piece {
            Map3DRoadBed.Piece(onBridge: false, half: Map3DRoadBed.half(kind, ramp: false), lanes: Double(kind.width(ramp: false) / 2),
                               lift: Map3DScene.Builder.lift(of: kind), points: [.init(x: x, z: 0), .init(x: x, z: 30)], distances: [0, 30],
                               along: [0, 30], levels: [level, level])
        }
        // A tertiary road at 20 m and a secondary one 9 m east of it at
        // 22 m: the secondary's pavement (502–505) over the tertiary's
        // (503.5–505.5 east of its lanes).
        bed.pieces = [piece(500, level: 20, kind: .tertiary), piece(509, level: 22, kind: .secondary)]
        bed.cells[Map3DRoadBed.key(504, 15)] = [(0, 1), (1, 1)]
        let p = Map3DBaseMap.Point(x: 504, z: 15)
        XCTAssertEqual(bed.level(at: p, along: nil, onDeck: false), 20, "the nearer road's bed")
        let tops = bed.tops(at: p, onDeck: false)
        XCTAssertEqual(tops.count, 2, "both roads' pavements")
        let top = try XCTUnwrap(tops.max { $0.height < $1.height })
        XCTAssertEqual(top.height, 22 + Map3DScene.Builder.sidewalkLift, accuracy: 0.001, "the higher road's pavement")
        XCTAssertNil(top.lane)
        XCTAssertEqual(abs(top.way.z), 1, accuracy: 0.001)
        // In the secondary's lanes (505–513), 0.5 m from their edge, the
        // way out to the west.
        bed.cells[Map3DRoadBed.key(505.5, 15)] = [(0, 1), (1, 1)]
        let inLanes = try XCTUnwrap(bed.tops(at: Map3DBaseMap.Point(x: 505.5, z: 15), onDeck: false).max { $0.height < $1.height })
        XCTAssertEqual(inLanes.height, 22 + Map3DScene.Builder.lift(of: .secondary), accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(inLanes.lane).inside, 0.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(inLanes.lane).out.x, -1, accuracy: 0.001)
        // Past every bed: nothing.
        XCTAssertTrue(bed.tops(at: Map3DBaseMap.Point(x: 520, z: 15), onDeck: false).isEmpty)
    }
}
