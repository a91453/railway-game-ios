import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// `tools/layout-overview/`: writes the meshes the game draws for the
/// player's school, hospital, hotels and department stores on their
/// plots and for the small station
/// kinds, for `render.py` to draw with a depth buffer. Does nothing unless
/// `LAYOUT_OVERVIEW_DIR` names a directory (it is a tool, not a check).
final class LayoutOverviewDumpTests: XCTestCase {
    /// The mesh as `render.py` reads it: little-endian counts, each vertex
    /// x, y (up), z, normal, colour (`Map3DVertex.color`), layer, then the
    /// indices; then the ground pad's colour (0 for none) and the plot's
    /// side in metres. `roof`, when given, stands for the player's roof
    /// colour the game swaps by the building.
    private func write(_ mesh: Map3DMesh, pad: UInt32?, side: Float, roof: UInt32? = nil, to url: URL) throws {
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        put(UInt32(mesh.vertices.count))
        put(UInt32(mesh.indices.count))
        for v in mesh.vertices {
            for value in [v.x, v.y, v.z, v.nx, v.ny, v.nz] { put(value) }
            put(roof != nil && v.color == Map3DPalette.playerRoof ? roof! : v.color)
            put(v.layer)
        }
        for index in mesh.indices { put(index) }
        put(pad ?? 0)
        put(side)
        try data.write(to: url)
    }

    private func station(_ profile: Map3DStationKit.Profile, tier: Int) -> Map3DStationKit.Station {
        Map3DStationKit.Station(id: "s", name: "s", system: "player", latitude: 0, longitude: 0, lines: [],
                                profile: profile, tier: tier, seed: 0, planned: false, isLandmark: false)
    }

    /// Decision 1162's later note (LANDMARK-GROUND): Taipei's landmarks
    /// that lay a yard, each on the map's drawn ground round it (a grid of
    /// the drawn heights, in the grass's colour), as it stands
    /// (`<name>-after.bin`) and as it stood on the lowest ground at its
    /// body's corners with no base (`<name>-before.bin`). Does nothing
    /// unless `LANDMARK_GROUND_DIR` names a directory.
    func testWriteTaipeiLandmarksOnTheirGround() throws {
        guard let path = ProcessInfo.processInfo.environment["LANDMARK_GROUND_DIR"] else { throw XCTSkip("LANDMARK_GROUND_DIR not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for landmark in Map3DTaipeiLandmark.allCases where landmark.yard != nil {
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 500)
            let footing = builder.taipeiFooting(landmark, centre: .zero)
            let body = LandmarkMesh.corners(landmark.body, origin: .zero, rotation: landmark.rotation)
            let lowest = body.map { builder.drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
            var after = landmark.model(full: true)
            for base in footing.bases { after.addPlinth(base.ring, top: base.top, bottom: base.bottom, colour: base.colour) }
            let stood = after.placed(origin: .zero, ground: footing.ground, rotation: landmark.rotation)
            let before = landmark.model(full: true).placed(origin: .zero, ground: lowest, rotation: landmark.rotation)
            // The ground under it and 25 m round it.
            let xs = stood.vertices.map(\.x), zs = stood.vertices.map(\.z)
            let x0 = (xs.min() ?? 0) - 25, x1 = (xs.max() ?? 0) + 25, z0 = (zs.min() ?? 0) - 25, z1 = (zs.max() ?? 0) + 25
            let step = max(2, max(x1 - x0, z1 - z0) / 160)
            let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                    points.append(Map3DVertex(Map3DPoint(x, builder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                                       color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            let ground = Map3DMesh(vertices: points, indices: corners)
            for (name, mesh) in [("before", before), ("after", stood)] {
                var whole = ground
                whole.append(mesh)
                try write(whole, pad: nil, side: 0, to: directory.appendingPathComponent("\(landmark)-\(name).bin"))
            }
        }
    }

    /// Decision 1165 (LANDMARK-GROVES): each grove's landmark on the map's
    /// drawn ground (a grid of the drawn heights, in the grass's colour,
    /// 20 m beyond the grove), alone (`<grove>-before.bin`) and with its
    /// grove laid on the ground as the game lays it (`<grove>-after.bin`).
    /// Does nothing unless `LANDMARK_GROVES_DIR` names a directory.
    func testWriteGrovesOnTheirGround() throws {
        guard let path = ProcessInfo.processInfo.environment["LANDMARK_GROVES_DIR"] else { throw XCTSkip("LANDMARK_GROVES_DIR not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for grove in Map3DLandmarkRegistry.landmarks where grove.drapes {
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: grove.map, latitude: grove.latitude,
                                                                                longitude: grove.longitude, half: 500)
            // Every building within 150 m (Wenwu Temple's three halls).
            var stood = Map3DMesh(vertices: [], indices: [])
            for landmark in Map3DLandmarkRegistry.landmarks where !landmark.drapes && landmark.map == grove.map && landmark.station == nil {
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let centre = builder.point(x: place.x, y: place.y, height: 0)
                guard hypot(centre.x, centre.z) < 150 else { continue }
                var model = landmark.model(full: true)
                let body = landmark.body.map { $0.map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) } }
                    ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: model, body: body, centre: centre, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                                      deck: landmark.deck, registration: landmark)
                if let plinth = footing.plinth { model.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour) }
                stood.append(model.placed(origin: centre, ground: footing.ground, rotation: 0))
            }
            let laid = builder.laidGrove(grove.model(full: true), centre: .zero)
            let xs = laid.vertices.map(\.x), zs = laid.vertices.map(\.z)
            let x0 = (xs.min() ?? 0) - 20, x1 = (xs.max() ?? 0) + 20, z0 = (zs.min() ?? 0) - 20, z1 = (zs.max() ?? 0) + 20
            let step = max(1, max(x1 - x0, z1 - z0) / 160)
            let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                    points.append(Map3DVertex(Map3DPoint(x, builder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                              color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            var before = Map3DMesh(vertices: points, indices: corners)
            before.append(stood)
            var after = before
            after.append(laid)
            try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("\(grove.id)-before.bin"))
            try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("\(grove.id)-after.bin"))
        }
    }

    /// Decision 1171: the park kit's scenes round a place of the Taiwan
    /// map, each on the map's drawn ground (a grid of the drawn heights, in
    /// the park's colour, 5 m beyond it), as the game stands it
    /// (`park-<n>.bin`, nearest the place first), and how far the ground
    /// under each rises over its slab. `PARK_GROUND_AT` is the place,
    /// `latitude,longitude`. Does nothing unless `PARK_GROUND_DIR` names a
    /// directory.
    func testWriteParksOnTheirGround() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["PARK_GROUND_DIR"], let at = environment["PARK_GROUND_AT"]?.split(separator: ",").compactMap({ Double($0) }),
              at.count == 2 else { throw XCTSkip("PARK_GROUND_DIR and PARK_GROUND_AT not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tiles = try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: at[0], longitude: at[1], half: 600)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        builder.addParks(map, clearOf: [])
        var scenes: [(mesh: Map3DMesh, bounds: (min: Map3DPoint, max: Map3DPoint), away: Float)] = []
        for mesh in builder.closeMeshes.values {
            guard let bounds = mesh.bounds else { continue }
            let x: Float = (bounds.min.x + bounds.max.x) / 2, z: Float = (bounds.min.z + bounds.max.z) / 2
            scenes.append((mesh, bounds, (x * x + z * z).squareRoot()))
        }
        scenes.sort { $0.away < $1.away }
        for (number, scene) in scenes.enumerated() {
            let mesh = scene.mesh, bounds = scene.bounds
            let x0 = bounds.min.x - 5, x1 = bounds.max.x + 5, z0 = bounds.min.z - 5, z1 = bounds.max.z + 5
            let step: Float = 1
            let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = [], over: Float = -.infinity, low = Float.infinity
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step, y = builder.drawnGround(x: x, z: z)
                    if x >= bounds.min.x, x <= bounds.max.x, z >= bounds.min.z, z <= bounds.max.z { over = max(over, y); low = min(low, y) }
                    points.append(Map3DVertex(Map3DPoint(x, y, z), normal: Map3DPoint(0, 1, 0),
                                              color: Map3DPalette.cover(.park), u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            var whole = Map3DMesh(vertices: points, indices: corners)
            whole.append(mesh)
            print("park-\(number): \(mesh.indices.count / 3) triangles, \(bounds.max.x - bounds.min.x) x \(bounds.max.z - bounds.min.z) m at \((bounds.min.x + bounds.max.x) / 2), \((bounds.min.z + bounds.max.z) / 2); lowest vertex \(bounds.min.y), ground under it \(low) to \(over)")
            try write(whole, pad: nil, side: 0, to: directory.appendingPathComponent("park-\(number).bin"))
        }
    }

    /// Decision 1173: the civic lots' clinic and community hall
    /// (``Map3DScene/Builder/cityKitOffices``), each on the Taiwan map's
    /// drawn ground at the middle of the 64 m cell `CIVIC_GROUND_AT`
    /// (`latitude,longitude`) is in, as the city stands a civic lot there
    /// (``Map3DScene/Builder/addCityKitLayout(_:base:lot:forward:)``), its
    /// front to +x: the ground as a grid of the drawn heights, in the
    /// grass's colour, 6 m beyond the lot (`clinic.bin`, `hall.bin`), and
    /// how the ground under the lot lies against the lot's own level. Does
    /// nothing unless `CIVIC_GROUND_DIR` names a directory.
    func testWriteCivicLotsOnTheirGround() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["CIVIC_GROUND_DIR"], let at = environment["CIVIC_GROUND_AT"]?.split(separator: ",").compactMap({ Double($0) }),
              at.count == 2 else { throw XCTSkip("CIVIC_GROUND_DIR and CIVIC_GROUND_AT not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let offices = Map3DScene.Builder.cityKitOffices
        for (name, lot) in [("clinic", Float(13)), ("hall", 16)] {
            let layout = try XCTUnwrap(offices.first { $0.lot == lot })
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: at[0], longitude: at[1], half: 300)
            let cell = Double(Land.cellLength)
            let x = ((builder.originX / cell).rounded(.down) + 0.5) * cell, y = ((builder.originY / cell).rounded(.down) + 0.5) * cell
            let centre = builder.point(x: x, y: y, height: 0)
            let base = Map3DPoint(centre.x, builder.ground(x: x, y: y), centre.z)
            builder.addCityKitLayout(layout, base: base, lot: lot, forward: Map3DPoint(1, 0, 0))
            let half = lot / 2 + 1, reach = half + 6, step: Float = 1
            let columns = Int((2 * reach / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = [], high = -Float.infinity, low = Float.infinity
            for row in 0...columns {
                for column in 0...columns {
                    let px = base.x - reach + Float(column) * step, pz = base.z - reach + Float(row) * step, py = builder.drawnGround(x: px, z: pz)
                    if abs(px - base.x) <= half, abs(pz - base.z) <= half { high = max(high, py); low = min(low, py) }
                    points.append(Map3DVertex(Map3DPoint(px, py, pz), normal: Map3DPoint(0, 1, 0),
                                              color: Map3DPalette.trackLawn, u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<columns {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            var whole = Map3DMesh(vertices: points, indices: corners)
            var foot = Float.infinity
            for mesh in Array(builder.meshes.values) + Array(builder.closeMeshesWithCityKits.values) {
                foot = min(foot, mesh.vertices.map(\.y).min() ?? .infinity)
                whole.append(mesh)
            }
            print("civic-\(name): lot \(lot) m; ground under it \(low)...\(high) (falls \(high - low) m); its lowest vertex \(foot); "
                  + "the ground rises \(high - foot) m over it and lies \(foot - low) m under it")
            try write(whole, pad: nil, side: 0, to: directory.appendingPathComponent("\(name).bin"))
        }
    }

    /// Decision 1174: a first-batch station study on the map's drawn
    /// ground with the demo's real lines laid round it, as the game
    /// stands it (cut clear of the track): the ground as a grid of the
    /// drawn heights in the grass's colour 40 m beyond it, the study, and
    /// the base map's buildings that still stand round it (in one grey),
    /// `<study>.bin`; and how the ground lies against its foot and how
    /// many of those buildings any part of it stands over.
    /// `STATION_STUDY_GROUND` names the studies (`tra-taichung,tra-nangang`).
    /// Does nothing unless `STATION_STUDY_GROUND_DIR` names a directory.
    @MainActor
    func testWriteStationStudiesOnTheirGround() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["STATION_STUDY_GROUND_DIR"], let ids = environment["STATION_STUDY_GROUND"] else {
            throw XCTSkip("STATION_STUDY_GROUND_DIR or STATION_STUDY_GROUND not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tiles = try Map3DStationExteriorFootprintsTests.tiles.get()
        for id in ids.split(separator: ",").map(String.init) {
            let study = try XCTUnwrap(Map3DStationExteriorBatch1.Station(rawValue: id), id)
            let (_, built) = try await Map3DStationExteriorsTests.built(round: study)
            var builder = built.builder
            let exterior = try XCTUnwrap(builder.state.exteriors.stationExteriors.first { $0.station == .batch1(study) }, id)
            let stood = exterior.near
            let xs = stood.vertices.map(\.x), zs = stood.vertices.map(\.z)
            let x0 = (xs.min() ?? 0) - 40, x1 = (xs.max() ?? 0) + 40, z0 = (zs.min() ?? 0) - 40, z1 = (zs.max() ?? 0) + 40
            let step: Float = 2
            let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                    points.append(Map3DVertex(Map3DPoint(x, builder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                              color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            var whole = Map3DMesh(vertices: points, indices: corners)
            whole.append(stood)
            // The study's plan, metre by metre: every triangle's points.
            var plan = Set<SIMD2<Int32>>()
            for start in stride(from: 0, to: stood.indices.count, by: 3) {
                let a = stood.vertices[Int(stood.indices[start])], b = stood.vertices[Int(stood.indices[start + 1])], c = stood.vertices[Int(stood.indices[start + 2])]
                guard max(a.y, b.y, c.y) > exterior.origin.y + 0.5 else { continue }
                let n = max(1, Int(max(hypotf(b.x - a.x, b.z - a.z), hypotf(c.x - a.x, c.z - a.z), hypotf(c.x - b.x, c.z - b.z)).rounded(.up)))
                for i in 0...n {
                    for j in 0...(n - i) {
                        let u = Float(i) / Float(n), v = Float(j) / Float(n)
                        let x = a.x + (b.x - a.x) * u + (c.x - a.x) * v, z = a.z + (b.z - a.z) * u + (c.z - a.z) * v
                        plan.insert(SIMD2(Int32(x.rounded(.down)), Int32(z.rounded(.down))))
                    }
                }
            }
            // The base map's buildings that still stand: not under the
            // study's outlines (decision 1022), not in a cell the track
            // or a station took.
            let m = Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: builder.originX + Double(x0) * m, minY: builder.originY + Double(z0) * m,
                                     maxX: builder.originX + Double(x1) * m, maxY: builder.originY + Double(z1) * m)
            let cleared = built.stations.union(built.exteriors.values.reduce(into: Set<Map3DScene.ChunkKey>()) { $0.formUnion($1) })
            var standing = 0, covered = 0, deepest: Float = 0
            let grey = Map3DPalette.concreteWalls[0]
            for building in Map3DFootprints(tiles: tiles, frame: built.frame, region: region).buildings {
                guard let ring = building.rings.first, ring.count >= 3 else { continue }
                let scene = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = scene.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(scene.count))
                guard middle.x >= x0, middle.x <= x1, middle.z >= z0, middle.z <= z1 else { continue }
                if exterior.outlines.contains(where: { Map3DStationExteriorFootprintsTests.overlaps(scene, $0) }) { continue }
                let cell = Double(Land.cellLength)
                let key = Map3DScene.ChunkKey(column: Int(((builder.originX + Double(middle.x) * m) / cell).rounded(.down)),
                                              row: Int(((builder.originY + Double(middle.z) * m) / cell).rounded(.down)))
                if cleared.contains(key) { continue }
                standing += 1
                let bx = scene.map(\.x), bz = scene.map(\.z)
                var inside = 0
                for x in Int32((bx.min() ?? 0).rounded(.down))...Int32((bx.max() ?? 0).rounded(.up)) {
                    for z in Int32((bz.min() ?? 0).rounded(.down))...Int32((bz.max() ?? 0).rounded(.up)) where plan.contains(SIMD2(x, z)) {
                        if Map3DStationExterior.distance(from: Map3DPoint(Float(x) + 0.5, 0, Float(z) + 0.5), to: scene) == 0 { inside += 1 }
                    }
                }
                if inside > 0 { covered += 1; deepest = max(deepest, Float(inside)) }
                let height = Float(max(building.storeys, 1)) * 3.3, ground = scene.map { builder.drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
                var box = LandmarkMesh(full: true)
                let flat = scene.map { (x: $0.x, y: $0.z) }
                box.wallBand(flat, ground, flat, ground + height, inside > 0 ? Map3DScene.Builder.barrierRed : grey, LandmarkMesh.plain)
                box.cap(flat, ground + height, inside > 0 ? Map3DScene.Builder.barrierRed : grey)
                // LandmarkMesh is x, y, z up: to the scene's x, up, z.
                let vertices = box.vertices.map { Map3DVertex(Map3DPoint($0.x, $0.z, $0.y), normal: Map3DPoint($0.nx, $0.nz, $0.ny), color: $0.color, u: 0, v: 0, layer: Map3DVertex.plain) }
                whole.append(Map3DMesh(vertices: vertices, indices: box.indices))
            }
            let foot = stood.vertices.map(\.y).min() ?? 0
            let under = stood.vertices.filter { $0.y <= foot + 0.5 }.map { builder.drawnGround(x: $0.x, z: $0.z) }
            let outline = exterior.outlines.flatMap { $0 }.map { builder.drawnGround(x: $0.x, z: $0.z) }
            print("study \(id): kept \(exterior.kept.near) near, \(exterior.kept.far) far; \(exterior.near.triangleCount) and \(exterior.far.triangleCount) triangles; "
                  + "stands at \(exterior.origin.y) m; the ground at its outlines' corners \(outline.min() ?? 0)...\(outline.max() ?? 0) m, "
                  + "under its foot \(under.min() ?? 0)...\(under.max() ?? 0) m (rises \((under.max() ?? foot) - foot) m over it); "
                  + "\(standing) base-map buildings stand in the picture, \(covered) of them under a part of it (the most \(deepest) m2)")
            try write(whole, pad: nil, side: 0, to: directory.appendingPathComponent("\(id).bin"))
        }
    }

    /// Decision 1167: registered landmarks, each on the map's drawn ground
    /// (a grid of the drawn heights, in the grass's colour, 8 m beyond
    /// it), the ground alone (`<id>-before.bin`) and with the landmark
    /// stood on it as the game stands it, its base too
    /// (`<id>-after.bin`): the before-and-after of a model brought into
    /// the game. `LANDMARK_STANDING` names the ids, comma-separated. Does
    /// nothing unless `LANDMARK_STANDING_DIR` names a directory.
    func testWriteRegisteredLandmarksOnTheirGround() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["LANDMARK_STANDING_DIR"], let ids = environment["LANDMARK_STANDING"] else {
            throw XCTSkip("LANDMARK_STANDING_DIR or LANDMARK_STANDING not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for id in ids.split(separator: ",").map(String.init) {
            let landmark = try XCTUnwrap(Map3DLandmarkRegistry.registration(id), id)
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: landmark.map, latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 400)
            var model = landmark.model(full: true)
            let body = landmark.body.map { $0.map { Map3DPoint($0.x, 0, -$0.y) } }
                ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
            let footing = builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                                  deck: landmark.deck, registration: landmark)
            if let plinth = footing.plinth { model.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour) }
            let stood = model.placed(origin: .zero, ground: footing.ground, rotation: 0)
            let xs = stood.vertices.map(\.x), zs = stood.vertices.map(\.z)
            let x0 = (xs.min() ?? 0) - 8, x1 = (xs.max() ?? 0) + 8, z0 = (zs.min() ?? 0) - 8, z1 = (zs.max() ?? 0) + 8
            let step = max(0.5, max(x1 - x0, z1 - z0) / 160)
            let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                    points.append(Map3DVertex(Map3DPoint(x, builder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                              color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            let before = Map3DMesh(vertices: points, indices: corners)
            var after = before
            after.append(stood)
            let lowest = (0...rows).flatMap { row in (0...columns).map { points[row * (columns + 1) + $0].y } }.min() ?? 0
            print("\(id): ground \(lowest)…\(points.map(\.y).max() ?? 0) m, stood at \(footing.ground) m, plinth \(footing.plinth.map { "\($0.bottom)…\($0.top)" } ?? "none")")
            try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("\(id)-before.bin"))
            try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("\(id)-after.bin"))
        }
    }

    /// Decision 1187: Penny's Bay resort line terminus (`hk-resort-station`)
    /// on Hong Kong's `drawnGround` with `hkmtr:DRL` track and platform laid:
    /// `hk-resort-station-before.bin` (terrain, tracks and platform only) and
    /// `hk-resort-station-after.bin` (with the station landmark standing in
    /// place over the north track corridor). Does nothing unless
    /// `HK_RESORT_STATION_GROUND_DIR` names a directory.
    @MainActor
    func testWriteHKResortStationOnItsGround() throws {
        guard let path = ProcessInfo.processInfo.environment["HK_RESORT_STATION_GROUND_DIR"] else {
            throw XCTSkip("HK_RESORT_STATION_GROUND_DIR not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let landmark = Map3DHKResortStation.registration
        let session = try HongKongMapTests.hongKong()
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:DRL" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 300 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)

        func makeBuilder() -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                             region: region, world: session.world, heights: session.heights)
            let snapshot = session.world.railwaySnapshot()
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            builder.addViaducts()
            return builder
        }

        let snapshot = session.world.railwaySnapshot()
        var afterBuilder = makeBuilder()
        let built = afterBuilder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id))
        _ = afterBuilder.addStations(snapshot, frame: frame, shops: false)
        let placed = afterBuilder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let stationMesh = placed.mesh(landmark.model(full: true))

        // Ground grid 24 m around the station on Hong Kong's drawnGround.
        let xs = stationMesh.vertices.map(\.x), zs = stationMesh.vertices.map(\.z)
        let x0 = (xs.min() ?? -45) - 24, x1 = (xs.max() ?? 45) + 24
        let z0 = (zs.min() ?? -20) - 24, z1 = (zs.max() ?? 20) + 24
        let step: Float = 1
        let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
        var points: [Map3DVertex] = [], corners: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                points.append(Map3DVertex(Map3DPoint(x, afterBuilder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                          color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                corners += [a, c, b, b, c, d]
            }
        }
        func clipped(_ meshes: [Map3DMesh]) -> Map3DMesh {
            var vertices: [Map3DVertex] = [], indices: [UInt32] = []
            for mesh in meshes {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])]
                    let b = mesh.vertices[Int(mesh.indices[at + 1])]
                    let c = mesh.vertices[Int(mesh.indices[at + 2])]
                    let mx = (a.x + b.x + c.x) / 3, mz = (a.z + b.z + c.z) / 3
                    guard mx >= x0, mx <= x1, mz >= z0, mz <= z1 else { continue }
                    let base = UInt32(vertices.count)
                    vertices.append(contentsOf: [a, b, c])
                    indices.append(contentsOf: [base, base + 1, base + 2])
                }
            }
            return Map3DMesh(vertices: vertices, indices: indices)
        }

        // Before: terrain + track + platform (no landmark, generic station drawn).
        var beforeBuilder = makeBuilder()
        _ = beforeBuilder.addStations(snapshot, frame: frame, shops: false)
        var before = Map3DMesh(vertices: points, indices: corners)
        before.append(clipped(Array(beforeBuilder.meshes.values) + Array(beforeBuilder.nearMeshes.values) + Array(beforeBuilder.closeMeshes.values)))

        // After: terrain + track + platform + hk-resort-station (no generic station).
        var after = Map3DMesh(vertices: points, indices: corners)
        after.append(clipped(Array(afterBuilder.meshes.values) + Array(afterBuilder.nearMeshes.values) + Array(afterBuilder.closeMeshes.values)))

        print("hk-resort-station terrain dump: ground \(placed.ground) m, centre \(placed.centre), intrusion \(placed.intrusion) m² (\(placed.share * 100) %)")
        try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("hk-resort-station-before.bin"))
        try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("hk-resort-station-after.bin"))
    }

    /// Decision 1192: Takeo-Onsen Station (`jp-station-takeo-onsen`) on
    /// Kyushu's (`fukuoka`) `drawnGround` with `jrkyushu:RK` and
    /// `kyushushinkansen:NK` elevated viaducts and platforms laid:
    /// `jp-station-takeo-onsen-before.bin` (terrain, tracks, viaducts and
    /// platforms only) and `jp-station-takeo-onsen-after.bin` (with the
    /// station landmark standing over the viaduct). Does nothing unless
    /// `TAKEO_ONSEN_STATION_GROUND_DIR` names a directory.
    @MainActor
    func testWriteTakeoOnsenStationOnItsGround() throws {
        guard let path = ProcessInfo.processInfo.environment["TAKEO_ONSEN_STATION_GROUND_DIR"] else {
            throw XCTSkip("TAKEO_ONSEN_STATION_GROUND_DIR not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let landmark = Map3DTakeoOnsenStation.registration
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        for id in [RelayKamomeTests.id, NishiKyushuShinkansenTests.id] {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        }
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 400 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)

        func makeBuilder() -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                             region: region, world: session.world, heights: session.heights)
            let snapshot = session.world.railwaySnapshot()
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            builder.addViaducts()
            return builder
        }

        let snapshot = session.world.railwaySnapshot()
        var afterBuilder = makeBuilder()
        let built = afterBuilder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id))
        _ = afterBuilder.addStations(snapshot, frame: frame, shops: false)
        let placed = afterBuilder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let stationMesh = placed.mesh(landmark.model(full: true))

        // Ground grid 24 m around the station on Kyushu's drawnGround.
        let xs = stationMesh.vertices.map(\.x), zs = stationMesh.vertices.map(\.z)
        let x0 = (xs.min() ?? -85) - 24, x1 = (xs.max() ?? 85) + 24
        let z0 = (zs.min() ?? -70) - 24, z1 = (zs.max() ?? 70) + 24
        let step: Float = 2
        let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
        var points: [Map3DVertex] = [], corners: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                points.append(Map3DVertex(Map3DPoint(x, afterBuilder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                          color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                corners += [a, c, b, b, c, d]
            }
        }
        func clipped(_ meshes: [Map3DMesh]) -> Map3DMesh {
            var vertices: [Map3DVertex] = [], indices: [UInt32] = []
            for mesh in meshes {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])]
                    let b = mesh.vertices[Int(mesh.indices[at + 1])]
                    let c = mesh.vertices[Int(mesh.indices[at + 2])]
                    let mx = (a.x + b.x + c.x) / 3, mz = (a.z + b.z + c.z) / 3
                    guard mx >= x0, mx <= x1, mz >= z0, mz <= z1 else { continue }
                    let base = UInt32(vertices.count)
                    vertices.append(contentsOf: [a, b, c])
                    indices.append(contentsOf: [base, base + 1, base + 2])
                }
            }
            return Map3DMesh(vertices: vertices, indices: indices)
        }

        // Before: terrain + viaduct track + platforms (no landmark, generic station drawn).
        var beforeBuilder = makeBuilder()
        _ = beforeBuilder.addStations(snapshot, frame: frame, shops: false)
        var before = Map3DMesh(vertices: points, indices: corners)
        before.append(clipped(Array(beforeBuilder.meshes.values) + Array(beforeBuilder.nearMeshes.values) + Array(beforeBuilder.closeMeshes.values)))

        // After: terrain + viaduct track + platforms + jp-station-takeo-onsen (no generic station).
        var after = Map3DMesh(vertices: points, indices: corners)
        after.append(clipped(Array(afterBuilder.meshes.values) + Array(afterBuilder.nearMeshes.values) + Array(afterBuilder.closeMeshes.values)))

        print("jp-station-takeo-onsen terrain dump: ground \(placed.ground) m, rails \(String(describing: placed.rails)), centre \(placed.centre), intrusion \(placed.intrusion) m² (\(placed.share * 100) %)")
        try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-takeo-onsen-before.bin"))
        try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-takeo-onsen-after.bin"))
    }

    /// Decision 1197: Kurume Station (`jp-station-kurume`) on Kyushu's
    /// (`fukuoka`) `drawnGround` with `kyushushinkansen:KS` elevated viaducts
    /// and platforms laid: `jp-station-kurume-before.bin` (terrain, tracks,
    /// viaducts and platforms only) and `jp-station-kurume-after.bin` (with
    /// the station landmark standing over the viaduct). Does nothing unless
    /// `KURUME_STATION_GROUND_DIR` names a directory.
    @MainActor
    func testWriteKurumeStationOnItsGround() throws {
        guard let path = ProcessInfo.processInfo.environment["KURUME_STATION_GROUND_DIR"] else {
            throw XCTSkip("KURUME_STATION_GROUND_DIR not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let landmark = Map3DKurumeStation.registration
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 400 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)

        func makeBuilder() -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                             region: region, world: session.world, heights: session.heights)
            let snapshot = session.world.railwaySnapshot()
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            builder.addViaducts()
            return builder
        }

        let snapshot = session.world.railwaySnapshot()
        var afterBuilder = makeBuilder()
        let built = afterBuilder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id))
        _ = afterBuilder.addStations(snapshot, frame: frame, shops: false)
        let placed = afterBuilder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let stationMesh = placed.mesh(landmark.model(full: true))

        // Ground grid 24 m around the station on Kyushu's drawnGround.
        let xs = stationMesh.vertices.map(\.x), zs = stationMesh.vertices.map(\.z)
        let x0 = (xs.min() ?? -65) - 24, x1 = (xs.max() ?? 65) + 24
        let z0 = (zs.min() ?? -110) - 24, z1 = (zs.max() ?? 110) + 24
        let step: Float = 2
        let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
        var points: [Map3DVertex] = [], corners: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                points.append(Map3DVertex(Map3DPoint(x, afterBuilder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                          color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                corners += [a, c, b, b, c, d]
            }
        }
        func clipped(_ meshes: [Map3DMesh]) -> Map3DMesh {
            var vertices: [Map3DVertex] = [], indices: [UInt32] = []
            for mesh in meshes {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])]
                    let b = mesh.vertices[Int(mesh.indices[at + 1])]
                    let c = mesh.vertices[Int(mesh.indices[at + 2])]
                    let mx = (a.x + b.x + c.x) / 3, mz = (a.z + b.z + c.z) / 3
                    guard mx >= x0, mx <= x1, mz >= z0, mz <= z1 else { continue }
                    let base = UInt32(vertices.count)
                    vertices.append(contentsOf: [a, b, c])
                    indices.append(contentsOf: [base, base + 1, base + 2])
                }
            }
            return Map3DMesh(vertices: vertices, indices: indices)
        }

        // Before: terrain + viaduct track + platforms (no landmark, generic station drawn).
        var beforeBuilder = makeBuilder()
        _ = beforeBuilder.addStations(snapshot, frame: frame, shops: false)
        var before = Map3DMesh(vertices: points, indices: corners)
        before.append(clipped(Array(beforeBuilder.meshes.values) + Array(beforeBuilder.nearMeshes.values) + Array(beforeBuilder.closeMeshes.values)))

        // After: terrain + viaduct track + platforms + jp-station-kurume (no generic station).
        var after = Map3DMesh(vertices: points, indices: corners)
        after.append(clipped(Array(afterBuilder.meshes.values) + Array(afterBuilder.nearMeshes.values) + Array(afterBuilder.closeMeshes.values)))

        print("jp-station-kurume terrain dump: ground \(placed.ground) m, rails \(String(describing: placed.rails)), centre \(placed.centre), intrusion \(placed.intrusion) m² (\(placed.share * 100) %)")
        try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-kurume-before.bin"))
        try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-kurume-after.bin"))
    }

    /// Decision 1200: Kokura Station (`jp-station-kokura`) on Kyushu's
    /// (`fukuoka`) `drawnGround` with `sanyoshinkansen:SY` elevated viaducts
    /// and `jrkyushu:NP` surface tracks/platforms laid:
    /// `jp-station-kokura-before.bin` (terrain, tracks, generic elevated &
    /// surface platforms and generic station) and `jp-station-kokura-after.bin`
    /// (with the station landmark standing in place, generic elevated
    /// platforms suppressed, and conventional surface platforms kept). Does
    /// nothing unless `KOKURA_STATION_GROUND_DIR` names a directory.
    @MainActor
    func testWriteKokuraStationOnItsGround() throws {
        guard let path = ProcessInfo.processInfo.environment["KOKURA_STATION_GROUND_DIR"] else {
            throw XCTSkip("KOKURA_STATION_GROUND_DIR not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let landmark = Map3DKokuraStation.registration
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuyingKokuraLines()
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 450 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)

        func makeBuilder(suppressingLandmarks: Bool) -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                             region: region, world: session.world, heights: session.heights)
            let snapshot = session.world.railwaySnapshot()
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            let realTrains = Map3DScene.realTrains(world: session.world, railways: session.railways, snapshot: snapshot, builder: &builder)
            builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
            builder.addPlatforms(snapshot, frame: frame, suppressed: suppressingLandmarks ? nil : [:])
            builder.addViaducts()
            return builder
        }

        let snapshot = session.world.railwaySnapshot()
        var afterBuilder = makeBuilder(suppressingLandmarks: true)
        let built = afterBuilder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id))
        _ = afterBuilder.addStations(snapshot, frame: frame, shops: false)
        afterBuilder.addPlatformProps()
        let placed = afterBuilder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let stationMesh = placed.mesh(landmark.model(full: true))

        // Ground grid 24 m around the station on Kyushu's drawnGround.
        let xs = stationMesh.vertices.map(\.x), zs = stationMesh.vertices.map(\.z)
        let x0 = (xs.min() ?? -205) - 24, x1 = (xs.max() ?? 205) + 24
        let z0 = (zs.min() ?? -105) - 24, z1 = (zs.max() ?? 105) + 24
        let step: Float = 2
        let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
        var points: [Map3DVertex] = [], corners: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                points.append(Map3DVertex(Map3DPoint(x, afterBuilder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                          color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                corners += [a, c, b, b, c, d]
            }
        }
        func clipped(_ meshes: [Map3DMesh]) -> Map3DMesh {
            var vertices: [Map3DVertex] = [], indices: [UInt32] = []
            for mesh in meshes {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])]
                    let b = mesh.vertices[Int(mesh.indices[at + 1])]
                    let c = mesh.vertices[Int(mesh.indices[at + 2])]
                    let mx = (a.x + b.x + c.x) / 3, mz = (a.z + b.z + c.z) / 3
                    guard mx >= x0, mx <= x1, mz >= z0, mz <= z1 else { continue }
                    let base = UInt32(vertices.count)
                    vertices.append(contentsOf: [a, b, c])
                    indices.append(contentsOf: [base, base + 1, base + 2])
                }
            }
            return Map3DMesh(vertices: vertices, indices: indices)
        }

        // Before: terrain + viaduct/surface tracks + generic platforms & station (no landmark).
        var beforeBuilder = makeBuilder(suppressingLandmarks: false)
        _ = beforeBuilder.addStations(snapshot, frame: frame, shops: false)
        beforeBuilder.addPlatformProps()
        var before = Map3DMesh(vertices: points, indices: corners)
        before.append(clipped(Array(beforeBuilder.meshes.values) + Array(beforeBuilder.nearMeshes.values) + Array(beforeBuilder.closeMeshes.values)))

        // After: terrain + tracks + surface NP platforms + jp-station-kokura (no generic elevated platforms or generic station).
        var after = Map3DMesh(vertices: points, indices: corners)
        after.append(clipped(Array(afterBuilder.meshes.values) + Array(afterBuilder.nearMeshes.values) + Array(afterBuilder.closeMeshes.values)))

        print("jp-station-kokura terrain dump: ground \(placed.ground) m, rails \(String(describing: placed.rails)), centre \(placed.centre), intrusion \(placed.intrusion) m² (\(placed.share * 100) %)")
        try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-kokura-before.bin"))
        try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("jp-station-kokura-after.bin"))
    }

    @MainActor
    private func writeBatch2StationOnItsGround(envKey: String, landmark: Map3DLandmarkRegistration,
                                               start: Int = 0, coverTiles: Bool = false, bundles: [[String]]) throws {
        guard let path = ProcessInfo.processInfo.environment[envKey] else {
            throw XCTSkip("\(envKey) not set")
        }
        try writeStationOnItsGround(directory: URL(fileURLWithPath: path), landmark: landmark,
                                    session: try Map3DStationLandmarksTests.fukuokaSessionBuying(start: start, round: landmark,
                                                                                                  coverTiles: coverTiles, bundles: bundles))
    }

    /// A station landmark on the drawn ground of `session`'s world, with
    /// what is laid round it (`<id>-before.bin` with the game's own
    /// platforms and station, `<id>-after.bin` with the landmark).
    @MainActor
    private func writeStationOnItsGround(directory: URL, landmark: Map3DLandmarkRegistration, session: GameSession) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 450 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)

        func makeBuilder(suppressingLandmarks: Bool) -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                             region: region, world: session.world, heights: session.heights)
            let snapshot = session.world.railwaySnapshot()
            builder.levelGround(under: snapshot)
            builder.fixLevelledSites(frame: frame, under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            let realTrains = Map3DScene.realTrains(world: session.world, railways: session.railways, snapshot: snapshot, builder: &builder)
            builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
            builder.addPlatforms(snapshot, frame: frame, suppressed: suppressingLandmarks ? nil : [:])
            builder.addViaducts()
            return builder
        }

        let snapshot = session.world.railwaySnapshot()
        var afterBuilder = makeBuilder(suppressingLandmarks: true)
        let built = afterBuilder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        XCTAssertTrue(built.contains(landmark.id))
        _ = afterBuilder.addStations(snapshot, frame: frame, shops: false)
        afterBuilder.addPlatformProps()
        let placed = afterBuilder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let near = landmark.model(full: true)
        let stationMesh = placed.mesh(near)

        let xs = stationMesh.vertices.map(\.x), zs = stationMesh.vertices.map(\.z)
        let x0 = (xs.min() ?? -205) - 24, x1 = (xs.max() ?? 205) + 24
        let z0 = (zs.min() ?? -105) - 24, z1 = (zs.max() ?? 105) + 24
        let step: Float = 2
        let columns = Int(((x1 - x0) / step).rounded(.up)), rows = Int(((z1 - z0) / step).rounded(.up))
        var points: [Map3DVertex] = [], corners: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                points.append(Map3DVertex(Map3DPoint(x, afterBuilder.drawnGround(x: x, z: z), z), normal: Map3DPoint(0, 1, 0),
                                          color: Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                corners += [a, c, b, b, c, d]
            }
        }
        func clipped(_ meshes: [Map3DMesh]) -> Map3DMesh {
            var vertices: [Map3DVertex] = [], indices: [UInt32] = []
            for mesh in meshes {
                for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let a = mesh.vertices[Int(mesh.indices[at])]
                    let b = mesh.vertices[Int(mesh.indices[at + 1])]
                    let c = mesh.vertices[Int(mesh.indices[at + 2])]
                    let mx = (a.x + b.x + c.x) / 3, mz = (a.z + b.z + c.z) / 3
                    guard mx >= x0, mx <= x1, mz >= z0, mz <= z1 else { continue }
                    let base = UInt32(vertices.count)
                    vertices.append(contentsOf: [a, b, c])
                    indices.append(contentsOf: [base, base + 1, base + 2])
                }
            }
            return Map3DMesh(vertices: vertices, indices: indices)
        }

        var beforeBuilder = makeBuilder(suppressingLandmarks: false)
        _ = beforeBuilder.addStations(snapshot, frame: frame, shops: false)
        beforeBuilder.addPlatformProps()
        var before = Map3DMesh(vertices: points, indices: corners)
        before.append(clipped(Array(beforeBuilder.meshes.values) + Array(beforeBuilder.nearMeshes.values) + Array(beforeBuilder.closeMeshes.values)))

        var after = Map3DMesh(vertices: points, indices: corners)
        after.append(clipped(Array(afterBuilder.meshes.values) + Array(afterBuilder.nearMeshes.values) + Array(afterBuilder.closeMeshes.values)))

        var levelledFoot = ""
        if let foot = near.footOutline() {
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
                afterBuilder.drawnGround(x: placed.centre.x + $0.x, z: placed.centre.z - $0.y)
            }
            if let low = heights.min(), let high = heights.max() {
                levelledFoot = ", levelledFoot=[\(low)..\(high)], sunk=\(high - (placed.ground + foot.z))"
            }
        }
        print("\(landmark.id) terrain dump: ground \(placed.ground) m, rails \(String(describing: placed.rails)), centre \(placed.centre), intrusion \(placed.intrusion) m² (\(placed.share * 100) %)\(levelledFoot)")
        try write(before, pad: nil, side: 0, to: directory.appendingPathComponent("\(landmark.id)-before.bin"))
        try write(after, pad: nil, side: 0, to: directory.appendingPathComponent("\(landmark.id)-after.bin"))
    }

    @MainActor
    func testWriteTosuStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "TOSU_STATION_GROUND_DIR", landmark: Map3DTosuStation.registration,
                                           bundles: [[RelayKamomeTests.id]])
    }

    @MainActor
    func testWriteKagoshimaChuoStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "KAGOSHIMA_CHUO_STATION_GROUND_DIR", landmark: Map3DKagoshimaChuoStation.registration,
                                           start: KagoshimaTramTests.kagoshima,
                                           bundles: [[KagoshimaTramTests.one, KagoshimaTramTests.two], [KyushuShinkansenTests.id]])
    }

    @MainActor
    func testWriteNagasakiStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "NAGASAKI_STATION_GROUND_DIR", landmark: Map3DNagasakiStation.registration,
                                           start: 3,
                                           bundles: [[NagasakiTramTests.one, NagasakiTramTests.three], [NishiKyushuShinkansenTests.id]])
    }

    @MainActor
    func testWriteOitaStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "OITA_STATION_GROUND_DIR", landmark: Map3DOitaStation.registration,
                                           start: NippoLineTests.oita,
                                           bundles: [[NippoLineTests.north, NippoLineTests.south], [HohiLineTests.id]])
    }

    @MainActor
    func testWriteSagaStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "SAGA_STATION_GROUND_DIR", landmark: Map3DSagaStation.registration,
                                           start: 1,
                                           bundles: [[RelayKamomeTests.id]])
    }

    @MainActor
    func testWriteMiyazakiStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "MIYAZAKI_STATION_GROUND_DIR", landmark: Map3DMiyazakiStation.registration,
                                           start: 7,
                                           bundles: [[NippoLineTests.north, NippoLineTests.south]])
    }

    /// Decision 1284: Kansai's four hero stations on the Kansai map's real
    /// ground with the three lines on sale bought
    /// (`KANSAI_STATIONS_GROUND_DIR`).
    @MainActor
    func testWriteKansaiStationsOnTheirGround() throws {
        guard let path = ProcessInfo.processInfo.environment["KANSAI_STATIONS_GROUND_DIR"] else {
            throw XCTSkip("KANSAI_STATIONS_GROUND_DIR not set")
        }
        let jr = Map3DKansaiStationsTests.jr, midosuji = Map3DKansaiStationsTests.midosuji
        let hankyu = Map3DKansaiStationsTests.hankyu
        // Hankyu first at Hankyu's terminus: the order its rails stand on the landmark's own level.
        for (landmark, start, lines) in [(Map3DOsakaStation.registration, 0, [jr, midosuji, hankyu]),
                                         (Map3DShinOsakaStation.registration, 0, [jr, midosuji, hankyu]),
                                         (Map3DHankyuOsakaUmedaStation.registration, 0, [hankyu, midosuji, jr]),
                                         (Map3DKyotoStation.registration, 1, [jr, midosuji, hankyu]),
                                         // Decision 1293: Kansai's south, the Midosuji Line under three of them.
                                         (Map3DKansaiAirportStation.registration, 0, [midosuji]),
                                         (Map3DNankaiNambaStation.registration, 0, [midosuji]),
                                         (Map3DShinImamiyaStation.registration, 0, [midosuji]),
                                         (Map3DTennojiStation.registration, 0, [midosuji])] {
            if let only = ProcessInfo.processInfo.environment["KANSAI_STATIONS_ONLY"], !only.split(separator: ",").contains(Substring(landmark.id)) {
                continue
            }
            try writeStationOnItsGround(directory: URL(fileURLWithPath: path), landmark: landmark,
                                        session: try Map3DKansaiStationsTests.session(start: start, buying: lines))
        }
    }

    @MainActor
    func testWriteBeppuStationOnItsGround() throws {
        try writeBatch2StationOnItsGround(envKey: "BEPPU_STATION_GROUND_DIR", landmark: Map3DBeppuStation.registration,
                                           start: NippoLineTests.oita,
                                           bundles: [[NippoLineTests.north, NippoLineTests.south]])
    }

    func testWriteTheMeshes() throws {
        guard let path = ProcessInfo.processInfo.environment["LAYOUT_OVERVIEW_DIR"] else { throw XCTSkip("LAYOUT_OVERVIEW_DIR not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Decision 398's sequel: the hotel and department store too, each
        // studio model's colour groups and far versions.
        for kind in [PlacedBuildingKind.school, .hospital, .hotel, .departmentStore, .amusementPark] {
            // 3,072 world units are a school's 46 m (Map3DPlayerSchoolHospitalTests).
            let side = Float(kind.side) * 46 / 3_072
            for (look, layout) in try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind]).enumerated() {
                // A layout whose roofs go by the building, its roofs in the first colour.
                try write(layout.mesh, pad: layout.pad, side: side, roof: layout.recolours ? Map3DScene.Builder.placedRoofs[0] : nil,
                          to: directory.appendingPathComponent("\(kind)-\(look).bin"))
                for (group, variant) in layout.variants.enumerated() {
                    try write(variant.mesh, pad: layout.pad, side: side, to: directory.appendingPathComponent("\(kind)-\(look)-\(group).bin"))
                    try write(variant.far, pad: layout.pad, side: side, to: directory.appendingPathComponent("\(kind)-\(look)-\(group)-far.bin"))
                }
            }
        }
        let stations: [(String, Map3DStationKit.Profile, Int, StationExpansion?, Bool)] = [
            ("hk-2f", .regional, 1, nil, true), ("hk-2f-concourse", .regional, 1, .concourse, true),
            ("hk-2f-hall", .regional, 1, .hall, true), ("hk-1f-hall", .regional, 3, .hall, true),
            ("hk-halt-concourse", .halt, 3, .concourse, true), ("tw-2f-hall", .regional, 1, .hall, false),
        ]
        for (name, profile, tier, expansion, hongKong) in stations {
            var kit = StationKitBuilder()
            kit.hongKong = hongKong
            kit.genericHouse(station(profile, tier: tier), expansion: expansion)
            try write(kit.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-\(name).bin"))
        }
        // Decision 922: Japan's wooden station, a regional one not expanded.
        var wooden = StationKitBuilder()
        wooden.japanese = true
        wooden.genericHouse(station(.regional, tier: 3), expansion: nil)
        try write(wooden.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-jp-wooden.bin"))
        // Its later note (2026-12-02): the modern one, here a station with
        // shops.
        var modern = StationKitBuilder()
        modern.japanese = true
        modern.commerce = .convenienceStore
        modern.genericHouse(station(.regional, tier: 3), expansion: nil)
        try write(modern.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-jp-modern.bin"))
        // Decision 936: Fukuoka's footbridge over two tracks between two
        // side platforms, near and far.
        for far in [false, true] {
            try write(footbridge(.japan, far: far), pad: nil, side: 0,
                      to: directory.appendingPathComponent("footbridge-jp\(far ? "-far" : "").bin"))
        }
    }

    /// A footbridge as `Map3DScene.Builder` lays one: a tower on each of
    /// two side platforms 10.8 m apart, the spans between them, a wall at
    /// each end, a pier between the tracks.
    private func footbridge(_ style: Map3DStationFootbridge.Style, far: Bool) throws -> Map3DMesh {
        typealias Bridge = Map3DStationFootbridge
        let stair = try XCTUnwrap(Bridge.model(style, .stair, far: far)), span = try XCTUnwrap(Bridge.model(style, .span, far: far))
        let pier = try XCTUnwrap(Bridge.model(style, .pier, far: far)), end = try XCTUnwrap(Bridge.model(style, .end, far: far))
        let forward = Map3DPoint(1, 0, 0), right = Map3DPoint(0, 0, 1), top = Map3DScene.Builder.platformHeight
        let leftward: Float = Map3DPoint.up.cross(forward).dot(right) >= 0 ? 1 : -1
        func at(_ lateral: Float, _ height: Float) -> Map3DPoint { Map3DPoint(0, height, 0) + right * lateral }
        let towers: [Float] = [-5.4, 5.4]
        var mesh = Map3DMesh()
        for tower in towers { Bridge.add(stair, to: &mesh, at: at(tower, top) - forward * Bridge.corridorAxis, forward: forward) }
        let spans = Bridge.spans(from: towers[0], to: towers[1])
        for number in 0..<spans.count {
            let lateral = towers[0] + Bridge.towerHalfWidth + spans.length * (Float(number) + 0.5)
            Bridge.add(span, to: &mesh, at: at(lateral, top + Bridge.deck), forward: forward, stretch: spans.length / Bridge.spanLength)
        }
        let outer = Bridge.towerHalfWidth + Bridge.endHalf
        Bridge.add(end, to: &mesh, at: at(towers[0] - outer, top + Bridge.deck), forward: forward * -leftward)
        Bridge.add(end, to: &mesh, at: at(towers[1] + outer, top + Bridge.deck), forward: forward * leftward)
        Bridge.add(pier, to: &mesh, at: at(0, 0), forward: forward)
        return mesh
    }

    /// Decision 1172: a wharf and a marina on the shore nearest a place of
    /// the Taiwan map, each as the game draws it at every distance and
    /// close up, on the map's drawn ground 12 m round its plot (a grid of
    /// the drawn heights, water cells in the water's colour): its middle
    /// on the shore's line (`<kind>-0.bin`) and 6 m inland of it
    /// (`<kind>-6.bin`, part of its water half over the bank).
    /// `SHORE_GROUND_AT` is the place, `latitude,longitude`. Does nothing
    /// unless `SHORE_GROUND_DIR` names a directory.
    func testWriteShoresOnTheirGround() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["SHORE_GROUND_DIR"], let at = environment["SHORE_GROUND_AT"]?.split(separator: ",").compactMap({ Double($0) }),
              at.count == 2 else { throw XCTSkip("SHORE_GROUND_DIR and SHORE_GROUND_AT not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The whole of Taiwan with the land round the place read in, its
        // ground levelled, as the launcher starts a game.
        var world = GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), place = frame.worldPosition(latitude: at[0], longitude: at[1])
        let grid = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        GameSession.readLand(within: WholeTaiwan.landReach, of: [PlanPoint(x: Int64(place.x.rounded()), y: Int64(place.y.rounded()))], in: &world,
                             population: try PopulationGrid(data: RealWorldDataLoadTests.file("taiwan_population", "json")), places: nil, water: grid)
        let cell = Double(Land.cellLength), metre = Map3DScene.Builder.metre, half = 600 * metre
        var scene = Map3DScene.Builder(originX: place.x, originY: place.y,
                                       region: WorldRegion(minX: place.x - half, minY: place.y - half, maxX: place.x + half, maxY: place.y + half),
                                       world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
        scene.state.water.grid = grid
        scene.levelGround(under: world.railwaySnapshot())
        func wet(_ x: Double, _ y: Double) -> Bool { world.isWater(row: Int((y / cell).rounded(.down)), column: Int((x / cell).rounded(.down))) }
        // The shore's line nearest the place: a dry cell with a wet one
        // beside it, the middle of the edge between them and the way
        // inland.
        let row = Int((scene.originY / cell).rounded(.down)), column = Int((scene.originX / cell).rounded(.down))
        var spots: [(x: Double, y: Double, inland: (x: Double, y: Double), away: Double)] = []
        for r in (row - 9)...(row + 9) {
            for c in (column - 9)...(column + 9) where !world.isWater(row: r, column: c) {
                for (dr, dc) in [(0, 1), (0, -1), (1, 0), (-1, 0)] where world.isWater(row: r + dr, column: c + dc) {
                    let x = (Double(c) + 0.5 + Double(dc) * 0.5) * cell, y = (Double(r) + 0.5 + Double(dr) * 0.5) * cell
                    spots.append((x, y, (Double(-dc), Double(-dr)), ((x - scene.originX) * (x - scene.originX) + (y - scene.originY) * (y - scene.originY)).squareRoot()))
                }
            }
        }
        let spot = try XCTUnwrap(spots.min { $0.away < $1.away }, "no shore within 600 m")
        for kind in [PlacedBuildingKind.wharf, .marina] {
            for inland in [0.0, 6.0] {
                var builder = scene
                let x = spot.x + spot.inland.x * inland * metre, y = spot.y + spot.inland.y * inland * metre
                let building = PlacedBuilding(id: PlacedBuildingID(rawValue: 1), kind: kind, centre: PlanPoint(x: Int64(x), y: Int64(y)))
                let centre = builder.point(x: x, y: y, height: 0), side = Float(Double(kind.side) / metre)
                XCTAssertTrue(builder.addPlacedKitBuilding(building, base: Map3DPoint(centre.x, builder.ground(x: x, y: y), centre.z), side: side - 2))
                var drawn = Map3DMesh()
                for mesh in builder.meshes.values { drawn.append(mesh) }
                for mesh in builder.closeMeshes.values { drawn.append(mesh) }
                let reach = side / 2 + 12, step: Float = 1, count = Int((reach * 2 / step).rounded(.up))
                var points: [Map3DVertex] = [], corners: [UInt32] = [], high = -Float.infinity, low = Float.infinity
                for i in 0...count {
                    for j in 0...count {
                        let px = centre.x - reach + Float(j) * step, pz = centre.z - reach + Float(i) * step, py = builder.drawnGround(x: px, z: pz)
                        if abs(px - centre.x) <= side / 2, abs(pz - centre.z) <= side / 2 { high = max(high, py); low = min(low, py) }
                        let water = wet(scene.originX + Double(px) * metre, scene.originY + Double(pz) * metre)
                        points.append(Map3DVertex(Map3DPoint(px, py, pz), normal: Map3DPoint(0, 1, 0),
                                                  color: water ? Map3DPalette.water : Map3DPalette.cover(.grass), u: 0, v: 0, layer: Map3DVertex.plain))
                    }
                }
                for i in 0..<count {
                    for j in 0..<count {
                        let a = UInt32(i * (count + 1) + j), b = a + 1, c = a + UInt32(count + 1), d = c + 1
                        corners += [a, c, b, b, c, d]
                    }
                }
                let bounds = try XCTUnwrap(drawn.bounds)
                var whole = Map3DMesh(vertices: points, indices: corners)
                whole.append(drawn)
                print("\(kind)-\(Int(inland)): \(drawn.triangleCount) triangles, drawn from \(bounds.min.y) to \(bounds.max.y); ground under its plot \(low) to \(high); faces \(builder.seaward(of: building))")
                try write(whole, pad: nil, side: 0, to: directory.appendingPathComponent("\(kind)-\(Int(inland)).bin"))
            }
        }
    }
}
