import Foundation
@testable import GameCore
@testable import GameCoreC
import XCTest

/// Decision 2606: Android's 3D scene is counted from one place for as long as
/// a world is open, its houses stand on the ground outside Taipei too, and it
/// is kept no longer than it takes to copy it out.
final class Scene3DOriginTests: XCTestCase {
    private func game(_ region: String, _ line: String) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(region.withCString { worldCreateRegionNew($0, 0) })
        XCTAssertEqual(line.withCString { worldBuyLine(handle, $0, nil, nil) }, 0, line)
        return handle
    }

    /// The mesh round `centre` as Kotlin gets it: counted, then copied out.
    private func copied(_ handle: UnsafeMutableRawPointer, round centre: SIMD2<Float>) -> (vertices: [RGVertex3D], indices: [UInt32]) {
        var vertexCount: Int32 = 0, indexCount: Int32 = 0
        XCTAssertEqual(worldSceneMesh(handle, centre.x, centre.y, 800, nil, 0, nil, 0, &vertexCount, &indexCount), 1)
        var vertices = [RGVertex3D](repeating: RGVertex3D(x: 0, y: 0, z: 0, tx: 0, ty: 0, tz: 0, tw: 0, color: 0, u: 0, v: 0, meta: 0), count: Int(vertexCount))
        var indices = [UInt32](repeating: 0, count: Int(indexCount))
        XCTAssertEqual(vertices.withUnsafeMutableBytes { raw in
            worldSceneMesh(handle, centre.x, centre.y, 800, raw.baseAddress, vertexCount, &indices, indexCount, &vertexCount, &indexCount)
        }, 1)
        return (vertices, indices)
    }

    /// Metres from `point` to the nearest edge of a rail drawn in `mesh`, seen from above.
    private func distanceToRails(_ point: SIMD2<Float>, _ mesh: (vertices: [RGVertex3D], indices: [UInt32])) -> Float {
        var nearest = Float.infinity
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = mesh.indices[at..<at + 3].map { mesh.vertices[Int($0)] }
            guard corners.allSatisfy({ $0.color == Scene3DPalette.railTop || $0.color == Scene3DPalette.rail }) else { continue }
            for side in 0..<3 {
                let a = SIMD2(corners[side].x, corners[side].z), b = SIMD2(corners[(side + 1) % 3].x, corners[(side + 1) % 3].z)
                let along = b - a, length = (along * along).sum()
                let t = length > 0 ? min(1, max(0, ((point - a) * along).sum() / length)) : 0
                let away = a + along * t - point
                nearest = min(nearest, (away * away).sum().squareRoot())
            }
        }
        return nearest
    }

    /// A new game's scene is counted from Taipei Main Station or the middle of
    /// its map. Its first station, when a line is bought, was the mesh's origin
    /// from then on, and not its trains': the whole railway was drawn
    /// kilometres from where they ran, until the game was opened again.
    func testTheFirstLineIsDrawnWhereItsTrainsAndStationsAre() throws {
        for (region, line) in [("hongkong", "hkmtr:TCL"), ("kansai", "jrwest:O"), ("taiwan", "ntdlrt:V")] {
            let handle = try game(region, line)
            defer { worldFree(handle) }
            let box = try XCTUnwrap(WorldBox.from(handle))
            var x = 0.0, y = 0.0
            XCTAssertEqual(worldSceneOrigin(handle, &x, &y), 1)
            let first = Scene3DBuilder.sceneOrigin(of: box.world)
            XCTAssertGreaterThan(max(abs(first.x - x), abs(first.y - y)) / 64, 100, "\(line)'s first station is not where the scene began")

            // No rails are drawn round a platform in a tunnel.
            func isOpen(_ station: StationID) -> Bool {
                Scene3DBuilder.platformPlaces(of: station, in: box.world).contains { $0.structure != .tunnel }
            }
            var stations = [Float](repeating: 0, count: box.world.stations.count * 3)
            XCTAssertEqual(Int(rg_world_stations_scene_pos(handle, &stations, Int32(stations.count))), box.world.stations.count)
            let open = try XCTUnwrap(box.world.stations.indices.first { isOpen(box.world.stations[$0].id) }, line)
            let station = SIMD2(stations[open * 3], stations[open * 3 + 2])
            // A station's point is its platforms' middle, between two tracks.
            XCTAssertLessThan(distanceToRails(station, copied(handle, round: station)), 5, "\(line): \(box.world.stations[open].name)")

            var trains = [Float](repeating: 0, count: box.world.trains.count * train3DStride)
            let count = Int(worldTrains3D(handle, &trains, Int32(box.world.trains.count)))
            let seen = (0..<count).filter { at in
                box.world.stationsStoppedAt(by: TrainID(rawValue: Int(trains[at * train3DStride]))).contains(where: isOpen)
            }
            for at in [try XCTUnwrap(seen.first, line), try XCTUnwrap(seen.last, line)] {
                let train = SIMD2(trains[at * train3DStride + 1], trains[at * train3DStride + 3])
                XCTAssertLessThan(distanceToRails(train, copied(handle, round: train)), 5, "\(line): train \(at)")
            }
        }
    }

    func testTheSceneIsLetGoOnceItIsCopiedOut() throws {
        let handle = try XCTUnwrap("taiwan".withCString { worldCreateRegionNew($0, 0) })
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle))
        var vertexCount: Int32 = 0, indexCount: Int32 = 0
        XCTAssertEqual(worldSceneMesh(handle, 0, 0, 800, nil, 0, nil, 0, &vertexCount, &indexCount), 1)
        XCTAssertEqual(box.cachedScene3D?.vertices.count, Int(vertexCount), "counted: kept for the copy")
        let counted = try XCTUnwrap(box.cachedScene3D)
        let first = copied(handle, round: .zero)
        XCTAssertEqual(first.vertices, counted.vertices)
        XCTAssertEqual(first.indices, counted.indices)
        XCTAssertTrue(box.cachedScene3D == nil)
        XCTAssertTrue(box.cachedScene3DKey == nil)
        // Asked for again, it is the same scene.
        XCTAssertEqual(copied(handle, round: .zero).vertices, first.vertices)
        XCTAssertTrue(box.cachedScene3D == nil)
    }

    /// Hills outside Taiwan with a building on every cell of a square.
    private func town() throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 0))
        let side = GroundBlock.side
        try world.setGround(try (0..<2).map { block in
            let heights = (0..<side * side).map { index -> Int16 in
                let x = Double(block * (side - 1) + index % side), y = Double(index / side)
                return Int16(60 + 40 * sin(x / 4) * cos(y / 3))
            }
            return try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: block), heights: heights))
        })
        var number = 0
        for row in 1..<15 {
            for column in 1..<31 {
                number += 1
                world.buildings.append(Building(id: BuildingID(rawValue: number), kind: .city, use: .residential, density: .d1, cells: [CellPosition(row: row, column: column)]))
            }
        }
        return world
    }

    /// The four walls' lowest corners of each box drawn with a house's walls.
    private func houses(_ mesh: Scene3DMesh) -> [[RGVertex3D]] {
        let walls = mesh.vertices.filter { $0.surface == .urbanFloorWall || $0.surface == .urbanCurtainWall }
        return stride(from: 0, to: walls.count - 15, by: 16).map { at in
            let box = walls[at..<at + 16], low = box.map(\.y).min()!
            return box.filter { $0.y == low }
        }
    }

    /// Taipei's river, parks, avenues and landmarks left holes in every other
    /// city's houses, at the same metres from its own origin.
    func testAnotherCityHasItsHousesWhereTaipeiHasItsAvenues() throws {
        let world = try town()
        XCTAssertFalse(Scene3DBuilder.isTaipeiWorld(world))
        let origin = Scene3DBuilder.sceneOrigin(of: world)
        let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_000)
        let under = world.buildings.all.filter { building in
            let cell = building.cells[0]
            let z = (Double(cell.row) + 0.5) * 64 - origin.y / 64
            return abs(z - 215) < 32 || abs(z + 15) < 28
        }
        XCTAssertGreaterThan(under.count, 20)
        XCTAssertEqual(houses(mesh).count, world.buildings.all.count)
    }

    /// On a slope a house's walls began a metre under the ground at its
    /// middle, and hung over the ground at its lowest corner.
    func testAHouseOnASlopeReachesTheGroundAtEachCorner() throws {
        let world = try town(), origin = Scene3DBuilder.sceneOrigin(of: world)
        let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_000)
        var steep = 0
        for house in houses(mesh) {
            let grounds = house.map { corner in
                Scene3DBuilder.groundHeightMetres(world: world, worldX: origin.x + Double(corner.x) * 64, worldY: origin.y + Double(corner.z) * 64)
            }
            XCTAssertEqual(grounds.count, 8)
            XCTAssertLessThanOrEqual(house[0].y, grounds.min()! - 0.49)
            if grounds.max()! - grounds.min()! > 2.5 { steep += 1 }
        }
        XCTAssertGreaterThan(steep, 20)
    }
}
