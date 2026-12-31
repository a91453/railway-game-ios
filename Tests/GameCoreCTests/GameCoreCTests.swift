import Foundation
import GameCore
@testable import GameCoreC
import GamePresentation
import XCTest

/// GameCore's C interface (decision 1117): the functions the Android app
/// calls give what GameCore and GamePresentation give for the same save.
final class GameCoreCTests: XCTestCase {
    /// The save the Android app carries: the Taoyuan Airport MRT at 16:40
    /// of its first day (`SaveFixtures/README.md`).
    static let save = "v107-terminal-platform-wait.json"

    private func saveData() throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("SaveFixtures").appendingPathComponent(Self.save))
    }

    private func load(_ data: Data) -> (handle: UnsafeMutableRawPointer?, error: String) {
        var error = [CChar](repeating: 0, count: 512)
        let handle = data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        }
        return (handle, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    private func trains(_ handle: UnsafeMutableRawPointer?) -> [[Double]] {
        let count = Int(worldTrains(handle, nil, 0))
        var values = [Double](repeating: 0, count: count * trainStride)
        XCTAssertEqual(Int(worldTrains(handle, &values, Int32(count))), count)
        return (0..<count).map { Array(values[$0 * trainStride..<($0 + 1) * trainStride]) }
    }

    func testTheSaveRunsAsGameCoreRunsIt() throws {
        let data = try saveData()
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let loaded = load(data)
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }

        XCTAssertEqual(worldSeconds(handle), world.clock.now.seconds)
        XCTAssertEqual(worldSetSpeed(handle, 7), 0, "7 tenths a tick is no speed of the game's")
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        world.setSpeed(.x10)
        XCTAssertEqual(worldAdvance(handle, -1), 0)

        // Ten minutes of game time, a tick (a game second) at a time, as
        // the app runs it.
        var moved = false
        let before = trains(handle)
        for _ in 0..<600 {
            XCTAssertEqual(worldAdvance(handle, 1), 1)
            try world.advance(ticks: 1)
        }
        XCTAssertEqual(worldSeconds(handle), world.clock.now.seconds)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let placed = world.trains.filter { $0.position != nil }
        let after = trains(handle)
        XCTAssertEqual(after.count, placed.count)
        XCTAssertGreaterThan(after.count, 5, "the line's afternoon trains")
        for (values, train) in zip(after, placed) {
            let location = try XCTUnwrap(train.position.flatMap(world.location(of:)))
            let place = frame.coordinate(worldX: Double(location.position.x), worldY: Double(location.position.y))
            XCTAssertEqual(values[0], Double(train.id.rawValue))
            XCTAssertEqual(values[1], place.longitude, accuracy: 1e-9)
            XCTAssertEqual(values[2], place.latitude, accuracy: 1e-9)
            XCTAssertTrue((0..<360).contains(values[3]))
            XCTAssertEqual(values[4], trainState(train))
            if let earlier = before.first(where: { $0[0] == values[0] }), earlier[1] != values[1] || earlier[2] != values[2] { moved = true }
        }
        XCTAssertTrue(moved, "trains are running")
        XCTAssertTrue(after.contains { $0[4] == 1 }, "some are on their way")
        XCTAssertTrue(after.contains { $0[4] == 0 }, "some wait at a station")
    }

    func testTheMapTheTrackAndTheStations() throws {
        let data = try saveData()
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let loaded = load(data)
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        var longitude = 0.0, latitude = 0.0
        XCTAssertEqual(worldAnchor(handle, &longitude, &latitude), 1)
        XCTAssertEqual(longitude, frame.anchor.longitudeDegrees)
        XCTAssertEqual(latitude, frame.anchor.latitudeDegrees)

        // The track: nothing is written into a buffer too small.
        let needed = Int(worldTracks(handle, nil, 0))
        let lines = world.network.edges.compactMap { world.trackGeometry(of: $0.id)?.points }
        XCTAssertEqual(needed, lines.reduce(0) { $0 + 1 + 2 * $1.count })
        var values = [Double](repeating: -1, count: needed)
        XCTAssertEqual(Int(worldTracks(handle, &values, Int64(needed - 1))), needed)
        XCTAssertEqual(values.first, -1)
        XCTAssertEqual(Int(worldTracks(handle, &values, Int64(needed))), needed)
        var index = 0
        for points in lines {
            XCTAssertEqual(values[index], Double(points.count))
            let first = frame.coordinate(worldX: Double(points[0].x), worldY: Double(points[0].y))
            XCTAssertEqual(values[index + 1], first.longitude, accuracy: 1e-9)
            XCTAssertEqual(values[index + 2], first.latitude, accuracy: 1e-9)
            index += 1 + 2 * points.count
        }
        XCTAssertEqual(index, needed)

        XCTAssertEqual(Int(worldStationCount(handle)), world.stations.count)
        for (index, station) in world.stations.enumerated() {
            var name = [CChar](repeating: 0, count: 256)
            XCTAssertEqual(worldStation(handle, Int32(index), &longitude, &latitude, &name, Int32(name.count)), station.isDepot ? 2 : 1)
            XCTAssertEqual(String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), station.name)
            let place = frame.coordinate(worldX: Double(station.point.x), worldY: Double(station.point.y))
            XCTAssertEqual(longitude, place.longitude, accuracy: 1e-9)
            XCTAssertEqual(latitude, place.latitude, accuracy: 1e-9)
        }
        XCTAssertEqual(worldStation(handle, Int32(world.stations.count), &longitude, &latitude, nil, 0), 0)

        // A name longer than its buffer is cut at a whole character.
        if let station = world.stations.first(where: { $0.name.utf8.count > $0.name.unicodeScalars.count }),
           let index = world.stations.firstIndex(of: station) {
            var short = [CChar](repeating: 0x7F, count: 5)
            _ = worldStation(handle, Int32(index), &longitude, &latitude, &short, 5)
            let cut = String(decoding: short.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            XCTAssertTrue(station.name.hasPrefix(cut))
            XCTAssertFalse(cut.unicodeScalars.contains("\u{FFFD}"))
        }
    }

    func testWhatIsNotASaveIsRefusedWithAReason() {
        let refused = load(Data(#"{"saveVersion": 1}"#.utf8))
        XCTAssertNil(refused.handle)
        XCTAssertFalse(refused.error.isEmpty)
        XCTAssertNil(load(Data()).handle)
        // No world: every question answers nothing rather than crashing.
        XCTAssertEqual(worldSeconds(nil), 0)
        XCTAssertEqual(worldTrains(nil, nil, 0), 0)
        XCTAssertEqual(worldAdvance(nil, 1), 0)
        XCTAssertEqual(worldTrains3D(nil, nil, 0), 0)
        XCTAssertEqual(worldSceneOrigin(nil, nil, nil), 0)
        XCTAssertEqual(worldSceneMesh(nil, 0, 0, 1000, nil, 0, nil, 0, nil, nil), 0)
        XCTAssertEqual(worldTimeOfDay(nil), 12.0 * 3600.0)
        XCTAssertEqual(worldLighting3D(nil, nil), 0)
        worldFree(nil)
    }

    func testVertex3DLayoutAndTangentQuaternionRoundTrip() {
        XCTAssertEqual(MemoryLayout<RGVertex3D>.stride, 36)
        XCTAssertEqual(MemoryLayout<RGVertex3D>.offset(of: \.u), 24)
        XCTAssertEqual(MemoryLayout<RGVertex3D>.offset(of: \.meta), 32)
        let normals: [(Float, Float, Float)] = [
            (0, 1, 0), (0, -1, 0), (1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1),
            (0.57735, 0.57735, 0.57735), (-0.4, 0.8, -0.44721), (0.3, -0.5, -0.81240),
        ]
        for (nx, ny, nz) in normals {
            let len = (nx * nx + ny * ny + nz * nz).squareRoot()
            let ux = nx / len, uy = ny / len, uz = nz / len
            let q = encodeTangentQuaternion(nx: ux, ny: uy, nz: uz)
            let d = decodeTangentNormal(tx: q.tx, ty: q.ty, tz: q.tz, tw: q.tw)
            let dot = ux * d.nx + uy * d.ny + uz * d.nz
            XCTAssertGreaterThan(dot, 0.9998, "Tangent quaternion normal mismatch for (\(ux),\(uy),\(uz)) -> (\(d.nx),\(d.ny),\(d.nz))")
        }
    }

    func testNonQuadSceneOnlyDrawsTamsuiRiverInTaipei() throws {
        func hasRiver(latitude: Double, longitude: Double) throws -> Bool {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
            let world = GameWorld.newGame(anchor: anchor)
            let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 3000)
            return mesh.vertices.contains { $0.surface == .water }
        }

        XCTAssertFalse(try hasRiver(latitude: 22.67, longitude: 120.49)) // Pingtung
        XCTAssertTrue(try hasRiver(latitude: 25.047, longitude: 121.517)) // Taipei
    }

    func testScene3DBridgeExportsTaipeiMeshAndLive3DTrains() throws {
        let data = try saveData()
        let loaded = load(data)
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }

        var ox = 0.0, oy = 0.0
        XCTAssertEqual(worldSceneOrigin(handle, &ox, &oy), 1)
        XCTAssertGreaterThan(ox, 0)
        XCTAssertGreaterThan(oy, 0)

        // Live 3D trains
        let trainCount = Int(worldTrains3D(handle, nil, 0))
        XCTAssertGreaterThan(trainCount, 5)
        var trains = [Float](repeating: 0, count: trainCount * train3DStride)
        XCTAssertEqual(Int(worldTrains3D(handle, &trains, Int32(trainCount))), trainCount)
        for i in 0..<trainCount {
            let base = i * train3DStride
            XCTAssertTrue(trains[base + 1].isFinite)
            XCTAssertTrue(trains[base + 2].isFinite)
            XCTAssertTrue(trains[base + 3].isFinite)
            XCTAssertTrue(trains[base + 4].isFinite)
            XCTAssertGreaterThanOrEqual(trains[base + 6], 1)
            XCTAssertGreaterThan(trains[base + 7], 5)
        }

        // Two-pass static Taipei 3D mesh export (terrain + viaducts + rails + stations + buildings)
        var vCount: Int32 = 0, iCount: Int32 = 0
        XCTAssertEqual(worldSceneMesh(handle, 0, 0, 6000, nil, 0, nil, 0, &vCount, &iCount), 1)
        XCTAssertGreaterThan(vCount, 5_000)
        XCTAssertGreaterThan(iCount, 7_500)
        XCTAssertEqual(iCount % 3, 0)

        var vertices = [RGVertex3D](repeating: RGVertex3D(x: 0, y: 0, z: 0, tx: 0, ty: 0, tz: 0, tw: 0, color: 0), count: Int(vCount))
        var indices = [UInt32](repeating: 0, count: Int(iCount))
        var vCount2: Int32 = 0, iCount2: Int32 = 0
        let ok = vertices.withUnsafeMutableBytes { vBuf in
            indices.withUnsafeMutableBufferPointer { iBuf in
                worldSceneMesh(handle, 0, 0, 6000, vBuf.baseAddress, vCount, iBuf.baseAddress, iCount, &vCount2, &iCount2)
            }
        }
        XCTAssertEqual(ok, 1)
        XCTAssertEqual(vCount2, vCount)
        XCTAssertEqual(iCount2, iCount)
        XCTAssertTrue(indices.allSatisfy { $0 < UInt32(vCount) })
        XCTAssertTrue(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.u.isFinite && $0.v.isFinite && ($0.color >> 24) == 0xFF })
        let surfaces = Set(vertices.compactMap(\.surface))
        XCTAssertTrue(surfaces.contains(.water))
        XCTAssertTrue(surfaces.contains(.road))
        XCTAssertTrue(surfaces.contains(.nightLit))
        XCTAssertTrue(surfaces.contains(.urbanFloorWall))
        XCTAssertTrue(surfaces.contains(.urbanCurtainWall))
        XCTAssertTrue(surfaces.contains(.concrete))
    }

    func testTimeOfDayAndDayNightLightingMatchesPresentation() throws {
        // Verify Scene3DLighting matches Map3DLighting(minute:) + Map3DNightGlow across dawn, noon, dusk, night.
        for minute in [0.0, 390.0, 720.0, 1050.0, 1110.0, 1230.0] {
            let expected = Map3DLighting(minute: minute)
            let expectedGrade = Map3DNightGlow.grade(for: expected)
            let actual = Scene3DLighting.computeFloats(secondsInDay: minute * 60.0)
            XCTAssertEqual(actual.count, lighting3DFloats)
            XCTAssertEqual(actual[0], expected.sunDirection.x, accuracy: 1e-4)
            XCTAssertEqual(actual[1], expected.sunDirection.y, accuracy: 1e-4)
            XCTAssertEqual(actual[2], expected.sunDirection.z, accuracy: 1e-4)
            XCTAssertEqual(actual[3], expected.lights, accuracy: 1e-4)
            XCTAssertEqual(actual[4], expected.sunLight.x, accuracy: 0.003)
            XCTAssertEqual(actual[5], expected.sunLight.y, accuracy: 0.003)
            XCTAssertEqual(actual[6], expected.sunLight.z, accuracy: 0.003)
            XCTAssertEqual(actual[7], expected.night, accuracy: 1e-4)
            XCTAssertEqual(actual[8], expected.skyLight.x, accuracy: 0.003)
            XCTAssertEqual(actual[9], expected.skyLight.y, accuracy: 0.003)
            XCTAssertEqual(actual[10], expected.skyLight.z, accuracy: 0.003)
            XCTAssertEqual(actual[12], expected.groundLight.x, accuracy: 0.003)
            XCTAssertEqual(actual[13], expected.groundLight.y, accuracy: 0.003)
            XCTAssertEqual(actual[14], expected.groundLight.z, accuracy: 0.003)
            XCTAssertEqual(actual[24], expectedGrade.red, accuracy: 1e-4)
            XCTAssertEqual(actual[25], expectedGrade.green, accuracy: 1e-4)
            XCTAssertEqual(actual[26], expectedGrade.blue, accuracy: 1e-4)
            XCTAssertEqual(actual[27], expectedGrade.warmGlow, accuracy: 1e-4)
        }

        // Check deep-night grade at 20:00 (cool blue B > R and full lights = 1.0).
        let nightCurve = Scene3DLighting.computeFloats(secondsInDay: 20.0 * 3600.0)
        XCTAssertEqual(nightCurve[3], 1.0, accuracy: 1e-4)
        XCTAssertEqual(nightCurve[7], 1.0, accuracy: 1e-4)
        XCTAssertGreaterThan(nightCurve[26], nightCurve[24])

        // Verify worldTimeOfDay + worldLighting3D track Demo save clock (starts 16:40 early dusk).
        let loaded = load(try saveData())
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }

        let initialTod = worldTimeOfDay(handle)
        XCTAssertEqual(initialTod, 16.0 * 3600.0 + 40.0 * 60.0, accuracy: 1.0)
        var lightDay = [Float](repeating: 0, count: lighting3DFloats)
        XCTAssertEqual(worldLighting3D(handle, &lightDay), 1)
        // Decision 2512: as iOS lights the save's place on its date.
        let world = try XCTUnwrap(WorldBox.from(handle)?.world)
        let shown = Map3DLighting(at: world.clock.now, place: Map3DSunPlace(world: world))
        XCTAssertEqual(lightDay[3], shown.lights, accuracy: 1e-3)
        XCTAssertEqual(lightDay[7], shown.night, accuracy: 1e-3)
        XCTAssertGreaterThan(lightDay[3], 0) // dusk lights warming up at 16:40

        // Advance at x6000 by 1 tick (+10 game minutes -> 16:50) and verify clock & dusk ramp advance.
        XCTAssertEqual(worldSetSpeed(handle, 6000), 1)
        XCTAssertEqual(worldAdvance(handle, 1), 1)
        let laterTod = worldTimeOfDay(handle)
        XCTAssertEqual(laterTod, initialTod + 600.0, accuracy: 1.0)
        var lightLater = [Float](repeating: 0, count: lighting3DFloats)
        XCTAssertEqual(worldLighting3D(handle, &lightLater), 1)
        XCTAssertGreaterThan(lightLater[3], lightDay[3])
    }

    /// Decision 1702: `RGVertexSurface` codes match `SURF_*` in
    /// `Android/materials/map3d_vertex.mat`; lit passenger glass, road paint
    /// and ice have codes of their own.
    func testVertexSurfaceCodesMatchTheAndroidMaterial() {
        XCTAssertEqual(RGVertexSurface.trainGlass.rawValue, 12)
        XCTAssertEqual(RGVertexSurface.trainBody.rawValue, 13)
        XCTAssertEqual(RGVertexSurface.concrete.rawValue, 14)
        XCTAssertEqual(RGVertexSurface.trainGlassLit.rawValue, 15)
        XCTAssertEqual(RGVertexSurface.roadMarking.rawValue, 16)
        XCTAssertEqual(RGVertexSurface.ice.rawValue, 17)
        XCTAssertNil(RGVertexSurface(rawValue: 18))
        let meta = RGVertex3D.packMeta(surface: .trainGlassLit, seed: 7)
        XCTAssertEqual(meta & 0xFF, 15)
    }
}
