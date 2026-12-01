@testable import GameCore
@testable import GamePresentation
import XCTest

/// FUSE-FLATIRON: studio triangular flatiron buildings on acute street corners
/// (assets-2 #820).
final class Map3DFlatironBuildingsTests: XCTestCase {
    func testAllThreeVariantsDecodeNearAndFarWithExpectedDimensions() throws {
        let expected: [(variant: Map3DFlatironBuildings.Variant, nearTris: Int, farTris: Int)] = [
            (.lowShop, 684, 300),
            (.midOffice, 868, 312),
            (.highTower, 1_660, 796),
        ]
        for entry in expected {
            let near = try XCTUnwrap(Map3DFlatironBuildings.model(entry.variant, far: false), entry.variant.rawValue)
            let far = try XCTUnwrap(Map3DFlatironBuildings.model(entry.variant, far: true), entry.variant.rawValue)
            XCTAssertEqual(near.triangleCount, entry.nearTris, entry.variant.rawValue)
            XCTAssertEqual(far.triangleCount, entry.farTris, entry.variant.rawValue)
            XCTAssertLessThan(far.triangleCount, near.triangleCount / 2, entry.variant.rawValue)
            XCTAssertEqual(near.maximum.x - near.minimum.x, entry.variant.width, accuracy: 0.5, entry.variant.rawValue)
            XCTAssertEqual(near.maximum.y - near.minimum.y, entry.variant.depth, accuracy: 0.5, entry.variant.rawValue)
            XCTAssertEqual(near.maximum.z - near.minimum.z, entry.variant.height, accuracy: 0.5, entry.variant.rawValue)
            XCTAssertEqual(near.minimum.z, 0.0, accuracy: 0.02, entry.variant.rawValue)
        }
    }

    func testVariantSelectionFollowsDensityAndTallestCap() {
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 1), .lowShop)
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 2), .midOffice)
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 3), .highTower)
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 4), .highTower)
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 4, tallest: 4), .lowShop)
        XCTAssertEqual(Map3DFlatironBuildings.variant(density: 4, tallest: 6), .midOffice)
    }

    private func builder(roads: [(points: [Map3DPoint], half: Float, kind: Map3DBaseMap.RoadKind)])
        -> (builder: Map3DScene.Builder, cell: Map3DScene.ChunkKey) {
        let world = GameWorld.newGame()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let cell = Map3DScene.ChunkKey(column: Int(world.bounds.width / 2 / Land.cellLength),
                                       row: Int(world.bounds.height / 2 / Land.cellLength))
        let west = Float(builder.gridLine(cell.column, origin: 0)), north = Float(builder.gridLine(cell.row, origin: 0))
        for road in roads {
            builder.state.baseMap.roadLines.append((road.points.map { $0 + Map3DPoint(west, 0, north) }, road.half))
            builder.state.baseMap.roadKinds.append((road.kind, false))
        }
        builder.state.roadside.streetFrontage = true
        builder.prepareFrontage()
        return (builder, cell)
    }

    func testAcuteCornerPlacesFlatironClearOfRoadsAndRowHouses() throws {
        // Two secondary streets meeting at 45° inside the cell, opening south-east.
        let acuteRoads: [(points: [Map3DPoint], half: Float, kind: Map3DBaseMap.RoadKind)] = [
            ([Map3DPoint(4, 0, 8), Map3DPoint(84, 0, 8)], 3.0, .secondary),
            ([Map3DPoint(4, 0, 8), Map3DPoint(60, 0, 64)], 3.0, .secondary),
        ]
        var (builder, cell) = builder(roads: acuteRoads)
        let laid = builder.layFrontage(cell, density: 1, shops: false, blocked: [])
        XCTAssertEqual(laid.flatirons.count, 1)
        let flatiron = try XCTUnwrap(laid.flatirons.first)
        XCTAssertEqual(flatiron.variant, .lowShop)
        for line in builder.state.baseMap.roadLines {
            XCTAssertGreaterThanOrEqual(flatiron.distance(from: line.points[0], to: line.points[1]), line.half + 0.19)
        }
        for house in laid.houses.map(\.house) {
            XCTAssertFalse(flatiron.overlaps(house))
        }

        // Drawing near uses the studio flatiron mesh; far emits an instanced box silhouette (10 tris uninstanced).
        builder.target = .near
        builder.drawFlatirons(laid.flatirons, column: cell.column, row: cell.row)
        builder.target = .far
        builder.drawFlatirons(laid.flatirons, column: cell.column, row: cell.row)
        let nearTris = builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
        let farTris = builder.farMeshes.values.reduce(0) { $0 + $1.triangleCount }
        XCTAssertEqual(nearTris, 684)
        XCTAssertEqual(farTris, 10)
    }

    func testHighDensityAcuteCornerPlacesHighTower() throws {
        let acuteRoads: [(points: [Map3DPoint], half: Float, kind: Map3DBaseMap.RoadKind)] = [
            ([Map3DPoint(4, 0, 6), Map3DPoint(90, 0, 6)], 3.0, .secondary),
            ([Map3DPoint(4, 0, 6), Map3DPoint(65, 0, 67)], 3.0, .secondary),
        ]
        var (builder, cell) = builder(roads: acuteRoads)
        builder.target = .near
        XCTAssertTrue(builder.addHighDensityFlatirons(column: cell.column, row: cell.row, density: 3, blocked: []))
        let laid = try XCTUnwrap(builder.state.roadside.frontage.laid[cell])
        XCTAssertEqual(laid.flatirons.first?.variant, .highTower)
    }

    func testRightAngleIntersectionProducesNoAcuteCorners() {
        let pieces: [(a: Map3DPoint, b: Map3DPoint, half: Float, kind: Map3DBaseMap.RoadKind?, fronted: Bool)] = [
            (Map3DPoint(0, 0, 0), Map3DPoint(60, 0, 0), 3.0, .secondary, true),
            (Map3DPoint(0, 0, 0), Map3DPoint(0, 0, 60), 3.0, .secondary, true),
        ]
        XCTAssertTrue(Map3DFlatironBuildings.acuteCorners(in: pieces, indices: [0, 1]).isEmpty)
    }
}
