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
        for (region, line) in [("hongkong", "hkmtr:SIL"), ("kansai", "jrwest:O"), ("taiwan", "ntdlrt:V")] {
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
}
