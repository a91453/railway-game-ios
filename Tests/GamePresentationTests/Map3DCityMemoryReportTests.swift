import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest
#if canImport(Glibc)
import Glibc
#endif

/// Decision 455: what the 3D scene's city costs, by layer, round Banqiao
/// and Taipei on the high-speed demo: as `Map3DSceneMemoryTests` builds it
/// (the demo, its heights and real railways), and as the app builds it
/// (with the base map, its city tiles, the real footprints and temples).
/// Bytes as the GPU holds them (vertices 40, indices 4); triangles; and
/// what a frame draws of the city from three distances. Only on request:
/// `MAP3D_FRAME_REPORT=1 swift test --filter Map3DCityMemoryReportTests`.
final class Map3DCityMemoryReportTests: XCTestCase {
    struct Layer {
        var vertices = 0
        var indices = 0
        var bytes: Int { vertices * MemoryLayout<Map3DVertex>.stride + indices * MemoryLayout<UInt32>.stride }
    }

    static func report(_ name: String, _ scene: Map3DScene) {
        var base = Layer(), near = Layer(), far = Layer(), close = Layer(), standIn = Layer(), shadows = Layer()
        var props = 0, signs = 0, boxes = 0, boxTriangles = 0
        for chunk in scene.chunks {
            // The base's vertices: those its indices use (the city's follow).
            let baseVertices = chunk.mesh.indices.prefix(chunk.baseIndexCount).max().map { Int($0) + 1 } ?? 0
            base.vertices += baseVertices
            base.indices += chunk.baseIndexCount
            near.vertices += chunk.mesh.vertices.count - baseVertices
            near.indices += chunk.mesh.indices.count - chunk.baseIndexCount
            far.vertices += chunk.far.vertices.count
            far.indices += chunk.far.indices.count
            close.vertices += chunk.close.vertices.count
            close.indices += chunk.close.indices.count
            standIn.vertices += chunk.standIn.vertices.count
            standIn.indices += chunk.standIn.indices.count
            shadows.vertices += chunk.shadows.vertices.count
            shadows.indices += chunk.shadows.indices.count
            boxes += chunk.farBoxes.count
            boxTriangles += chunk.farBoxes.reduce(0) { $0 + $1.triangleCount }
            props += chunk.props.count
            signs += chunk.signs.count
        }
        func mb(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_000_000) }
        let boxBytes = boxes * MemoryLayout<Map3DBoxInstance>.stride
        let total = [base, near, far, close, standIn, shadows].reduce(0) { $0 + $1.bytes } + boxBytes
        print("\(name): \(scene.chunks.count) chunks (\(scene.chunks.filter(\.coarse).count) coarse), meshes \(mb(total))")
        for (label, layer) in [("base (ground, track, roads)", base), ("city in full (.near)", near), ("city simplified (.far)", far),
                               ("close", close), ("stand-ins", standIn), ("shadows", shadows)] {
            print("  \(label): \(layer.vertices) vertices, \(layer.indices / 3) triangles, \(mb(layer.bytes))")
        }
        print("  city simplified's boxes (decision 455): \(boxes) instances, \(boxTriangles) triangles, \(mb(boxBytes))")
        // Decision 455: the simplified city's Metal buffers, its boxes as
        // instances (the app now) and made into vertices (before, as
        // `farWithBoxes`).
        let expanded = scene.chunks.reduce(0) { sum, chunk in
            sum + chunk.farBoxes.reduce(0) { $0 + ($1.capped == 1 ? 20 : 16) * MemoryLayout<Map3DVertex>.stride + $1.triangleCount * 3 * 4 }
        }
        print("  city simplified on the GPU: \(mb(far.bytes + boxBytes)) as instances, \(mb(far.bytes + expanded)) made into vertices")
        print("  props \(props) instances (\(mb(props * 80))), signs \(signs)")
        frame(scene)
        sunLayers(scene)
    }

    /// The city a frame draws from three distances over the scene's middle
    /// (the Metal view's rule: in full near the camera, simplified afar),
    /// and the sun's shadow map drawn for the same camera
    /// (``Map3DSunShadow/region(target:distance:sun:size:)``).
    static func frame(_ scene: Map3DScene) {
        for distance: Float in [280, 1_400, 5_000] {
            let camera = Map3DCamera(target: .zero, distance: distance, viewport: (402, 874))
            let matrix = camera.viewProjection
            var draws = 0, triangles = 0, cityTriangles = 0, farTriangles = 0
            for chunk in scene.chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) {
                let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum, wasDetailed: false)
                let count = detailed ? chunk.mesh.indices.count : chunk.baseIndexCount
                if count > 0 { draws += 1; triangles += count / 3 }
                if detailed { cityTriangles += (chunk.mesh.indices.count - chunk.baseIndexCount) / 3 }
                // Decision 455: its simplified city's vertices and its boxes'
                // instances, a draw each.
                if !detailed { draws += (chunk.far.isEmpty ? 0 : 1) + (chunk.farBoxes.isEmpty ? 0 : 1) }
                if !detailed, !chunk.farIsEmpty { triangles += chunk.farTriangleCount; farTriangles += chunk.farTriangleCount }
            }
            var sun = "no sun map"
            let lighting = Map3DLighting(minute: 10 * 60)
            if let region = Map3DSunShadow.region(target: camera.target, distance: camera.distance, sun: lighting.sunDirection, size: 2048) {
                var sunDraws = 0, sunTriangles = 0, sunCity = 0
                for chunk in scene.chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: region.matrix) {
                    let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum, wasDetailed: false)
                    let count = detailed ? chunk.mesh.indices.count : chunk.baseIndexCount
                    if count > 0 { sunDraws += 1; sunTriangles += count / 3 }
                    if detailed { sunCity += (chunk.mesh.indices.count - chunk.baseIndexCount) / 3 }
                    if !detailed { sunDraws += (chunk.far.isEmpty ? 0 : 1) + (chunk.farBoxes.isEmpty ? 0 : 1) }
                    if !detailed, !chunk.farIsEmpty { sunTriangles += chunk.farTriangleCount; sunCity += chunk.farTriangleCount }
                }
                sun = "sun map \(sunDraws) draws, \(sunTriangles) triangles (city \(sunCity))"
            }
            print("  frame at \(Int(distance)) m: \(draws) chunk draws, \(triangles) triangles (city in full \(cityTriangles), simplified \(farTriangles)); \(sun)")
        }
    }

    /// Decision 456: the sun's shadow map close up, layer by layer: the
    /// ground, track and stations (the base) of every chunk it holds; the
    /// city in full, the kit buildings' boxes and the street furniture of
    /// the chunks drawn in full; and the simplified city those chunks
    /// would draw in their place.
    static func sunLayers(_ scene: Map3DScene) {
        let pack = Map3DModelPack.standard
        var used: [Int: Int] = [:]
        for chunk in scene.chunks { for prop in chunk.props { used[prop.model, default: 0] += 1 } }
        for (model, count) in used.sorted(by: { $0.value > $1.value }) {
            let m = pack.models[model]
            print(String(format: "  street furniture %@: %d, %.2f m wide, %.1f m high, %d triangles", m.name, count,
                         max(m.maximum.x - m.minimum.x, m.maximum.z - m.minimum.z), m.maximum.y - m.minimum.y, m.triangleCount))
        }
        for distance: Float in [120, 280, 600, 1_000] {
            let camera = Map3DCamera(target: .zero, distance: distance, viewport: (402, 874))
            let lighting = Map3DLighting(minute: 10 * 60)
            guard let region = Map3DSunShadow.region(target: camera.target, distance: camera.distance, sun: lighting.sunDirection, size: 2048)
            else { continue }
            var chunks = 0, detailedChunks = 0, base = 0, city = 0, standIn = 0, props = 0, propDraws = 0, far = 0, farDraws = 0
            for chunk in scene.chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: region.matrix) {
                chunks += 1
                base += chunk.baseIndexCount / 3
                let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum, wasDetailed: false)
                guard detailed else { continue }
                detailedChunks += 1
                city += (chunk.mesh.indices.count - chunk.baseIndexCount) / 3
                standIn += chunk.standIn.triangleCount
                props += chunk.props.reduce(0) { $0 + pack.models[$1.model].triangleCount }
                propDraws += Set(chunk.props.map(\.model)).count
                far += chunk.farTriangleCount
                farDraws += (chunk.far.isEmpty ? 0 : 1) + (chunk.farBoxes.isEmpty ? 0 : 1)
            }
            print("  sun map at \(Int(distance)) m: texel \(String(format: "%.2f", region.texel)) m")
            print("  sun map at \(Int(distance)) m: \(chunks) chunks (\(detailedChunks) in full); base \(base) triangles; in full: city \(city), "
                  + "kit boxes \(standIn), street furniture \(props) in \(propDraws) draws; simplified instead: \(far) in \(farDraws) draws")
        }
    }

    /// Decision 1863: what `scene` keeps on the CPU once the view has its
    /// meshes on the GPU, by what it is kept for, and how much less
    /// memory the process holds (Linux).
    static func letGo(_ name: String, _ scene: inout Map3DScene) {
        func mb(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_000_000) }
        let fronts = scene.chunks.reduce(0) {
            $0 + $1.facade.vertices.count * MemoryLayout<Map3DVertex>.stride + $1.facade.indices.count * MemoryLayout<UInt32>.stride
        }
        let before = resident(), start = Date()
        scene.setMeshesAside()
        let seconds = Date().timeIntervalSince(start), aside = resident()
        scene.letGoOfMeshesOnTheGPU()
        let after = resident()
        let faces = scene.chunks.compactMap { $0.letGo?.faces }
        let ground = faces.reduce(0) { $0 + $1.ground.count }, roofs = faces.reduce(0) { $0 + $1.roofs.count }
        let boxes = scene.chunks.reduce(0) { $0 + $1.farBoxes.count } * MemoryLayout<Map3DBoxInstance>.stride
        print("\(name), once drawn: meshes 0.0 MB; the ferries' and coach stops' faces \(mb(faces.reduce(0) { $0 + $1.bytes })) "
              + "(\(ground) of ground by water, \(roofs) of roofs), the far boxes \(mb(boxes)); "
              + "the street fronts, which the view keeps, \(mb(fronts))")
        if let before, let aside, let after {
            print("  the process's resident memory: \(mb(before)) with the meshes, \(mb(aside)) set aside (in \(String(format: "%.1f", seconds)) s), "
                  + "\(mb(after)) let go: \(mb(before - after)) less")
        }
    }

    /// The process's memory of its own that is resident (`RssAnon`: not
    /// the mapped map files), what the allocator holds free given back
    /// first.
    private static func resident() -> Int? {
        #if canImport(Glibc)
        typealias Trim = @convention(c) (Int) -> Int32
        if let trim = dlsym(nil, "malloc_trim") { _ = unsafeBitCast(trim, to: Trim.self)(0) }
        guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8),
              let line = status.split(separator: "\n").first(where: { $0.hasPrefix("RssAnon:") }),
              let kilobytes = line.split(whereSeparator: { !$0.isNumber }).first.flatMap({ Int($0) }) else { return nil }
        return kilobytes * 1_024
        #else
        return nil
        #endif
    }

    func testTheCitysMemory() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let world = try HighSpeedDemoTests.opened.get()
        let railways = try HighSpeedDemoTests.railways()
        let baseMap = Map3DFrameCostReportTests.baseMap
        let tiles = try BaseMapTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let city = CityTileArea.areas(in: baseMap.appendingPathComponent("city"))
        let temples = try RealTemples(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_temples.json")))
        // `MAP3D_FRAME_REPORT_CITY=Taipei`: one of the two, to run them side by side.
        let only = ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT_CITY"]
        for (name, latitude, longitude) in [("Banqiao", 25.0133, 121.4637), ("Taipei", 25.0478, 121.5170)] where only == nil || only == name {
            let focus = try Map3DOpenHereTests.point(latitude, longitude, in: world)
            var start = Date()
            let demo = Map3DScene(world: world, snapshot: world.railwaySnapshot(), focus: focus, heights: HighSpeedDemoTests.heights,
                                  railways: railways)
            Self.report("\(name), as Map3DSceneMemoryTests builds it (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)", demo)
            start = Date()
            var app = Map3DScene(world: world, snapshot: world.railwaySnapshot(), focus: focus, baseMap: tiles, cityTiles: city,
                                 footprints: footprints, heights: HighSpeedDemoTests.heights, railways: railways, temples: temples)
            Self.report("\(name), with the app's files (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)", app)
            Self.letGo("\(name), with the app's files", &app)
        }
    }
}

extension Map3DCityMemoryReportTests {
    /// Decision 455: how many of the real footprints round Banqiao and
    /// Taipei are rectangles (one ring of four corners), and how far their
    /// corners lie from the box round them.
    func testHowManyFootprintsAreRectangles() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let world = try HighSpeedDemoTests.opened.get()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let baseMap = Map3DFrameCostReportTests.baseMap
        let tiles = try FootprintTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        for (name, latitude, longitude) in [("Banqiao", 25.0133, 121.4637), ("Taipei", 25.0478, 121.5170)] {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            let half = 6_000 * metre
            let footprints = Map3DFootprints(tiles: tiles, frame: frame, region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half))
            var four = 0, within = [0.02: 0, 0.1: 0, 0.2: 0, 0.5: 0], corners = 0, holes = 0
            for building in footprints.buildings {
                let outline = building.rings[0].map { Map3DPoint(Float(($0.x - at.x) / metre), 0, Float(($0.y - at.y) / metre)) }
                corners += outline.count
                if building.rings.count > 1 { holes += 1; continue }
                guard outline.count == 4 else { continue }
                four += 1
                let box = Map3DScene.Builder.orientedBox(outline)
                let (ground, _) = Map3DBoxInstance.corners(base: box.centre, along: box.along, length: box.length, width: box.width, height: 1)
                let off = outline.map { p in ground.map { Map3DPoint(p.x - $0.x, 0, p.z - $0.z).length }.min() ?? 0 }.max() ?? 0
                for limit in within.keys where Double(off) <= limit { within[limit, default: 0] += 1 }
            }
            print("\(name): \(footprints.buildings.count) footprints, \(corners) corners, \(holes) with holes, \(four) of four corners; within 2 cm of their box \(within[0.02]!), 10 cm \(within[0.1]!), 20 cm \(within[0.2]!), 50 cm \(within[0.5]!)")
        }
    }
}
