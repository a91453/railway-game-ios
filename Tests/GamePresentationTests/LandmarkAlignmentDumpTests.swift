import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1175 (LANDMARK-OSM-ALIGN): every landmark and station model
/// the game stands on its real maps, seen from straight above where the
/// game stands it, written out for `tools/landmark-align/align.py` to lay
/// over OpenStreetMap's building outlines. Skipped unless
/// `LANDMARK_ALIGN_OUT` names the JSON file to write; it checks nothing
/// itself (the tool's report does), and the file holds the owner's models
/// in outline, so it is written on the Mac only and never committed.
final class LandmarkAlignmentDumpTests: XCTestCase {
    /// A triangle lower than this over the model's foot is its ground
    /// (a forecourt, a yard), not its building.
    static let above: Float = 0.3

    struct Item: Encodable {
        let id: String
        let kind: String
        let map: String
        let latitude: Double
        let longitude: Double
        /// The game's metres east per degree of longitude and north per
        /// degree of latitude at the item's middle, on its map's frame.
        let eastPerDegree: Double
        let northPerDegree: Double
        let rotation: Float
        let height: Float
        /// Its triangles over its ground seen from above: metres east and
        /// north of its middle, three corners each.
        let triangles: [[Float]]
        /// The convex hull of its foot (within half a metre of its lowest
        /// point), metres east and north.
        let foot: [[Float]]
        /// How it stands on the drawn ground, where the game stands it on
        /// the ground (no station).
        let ground: Ground?
        /// For a station's exterior study: the OpenStreetMap outlines it
        /// was built round, metres east and north.
        let builtOn: [[[Float]]]?
        /// The buildings the game draws round it from its footprint tiles,
        /// before any is left out for it: Overture's (decision 389) with
        /// the official outlines the maps took in (Taichung's city map,
        /// decision 1015; Hong Kong's Lands Department, 729; PLATEAU,
        /// 1001; Finland's survey, 1009). Each outline metres east and
        /// north, and where its storeys came from
        /// (``Map3DFootprints/StoreysFrom``), which names the official ones.
        var footprints: [[[Float]]] = []
        var footprintSources: [Int] = []
        /// For a landmark the registry's rule stands (no station): whether
        /// the game still draws each footprint beside it, by that rule
        /// (decision 791's plan, OLD-PORT-AUDIT's third of the corners,
        /// decision 1018's ``Map3DLandmarkRegistration/replaces``).
        var footprintDrawn: [Bool]?
    }

    /// Whether the game leaves the footprint `ring` (metres east and north
    /// of the landmark's middle) undrawn for a landmark whose far model is
    /// `far`, stood at its middle unturned, replacing `replaces`.
    static func leftOut(_ ring: [[Float]], far: LandmarkMesh, replaces: [(east: Float, north: Float)], keeps: [(east: Float, north: Float)] = []) -> Bool {
        let plan = LandmarkPlan(far.placed(origin: .zero, ground: 0, rotation: 0))
        let points = ring.map { Map3DPoint($0[0], 0, -$0[1]) }
        let middle = points.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(points.count))
        let reach = Map3DLandmarkRegistration.replacedReach
        let replaced = replaces.contains { abs(middle.x - $0.east) <= reach && abs(middle.z + $0.north) <= reach }
        // Decision 1927: one the landmark keeps, by a point inside it.
        let outline = points.map { (x: Double($0.x), y: Double($0.z)) }
        let kept = keeps.contains { Map3DOceanParkRides.contains(outline, x: Double($0.east), y: Double(-$0.north)) }
        return !kept && (plan.covers(middle) || points.filter(plan.covers).count * 3 >= points.count) || replaced
    }

    /// How far round an item the game's footprints are read (metres).
    static let reach: Double = 160

    /// The app's footprint tiles: Taiwan's and every map pack's.
    static let tiles = Result { () throws -> FootprintTiles in
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let resources = root.appendingPathComponent("RailwayGameApp/Resources")
        let packs = try FileManager.default.contentsOfDirectory(at: resources.appendingPathComponent("MapPacks"), includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("buildings.pmtiles") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.path < $1.path }
        return try FootprintTiles(data: Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                  cities: packs.map { try Data(contentsOf: $0, options: .alwaysMapped) })
    }

    /// The game's footprints whose middle is within ``reach`` of the
    /// place, metres east and north of it.
    static func footprints(map: String, latitude: Double, longitude: Double) throws -> [(ring: [[Float]], source: Int)] {
        let (_, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: map, latitude: latitude, longitude: longitude, half: 50)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let region = WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        return Map3DFootprints(tiles: try tiles.get(), frame: frame, region: region).buildings.compactMap { building in
            guard let ring = building.rings.first, ring.count >= 3 else { return nil }
            let middle = (x: ring.map(\.x).reduce(0, +) / Double(ring.count), y: ring.map(\.y).reduce(0, +) / Double(ring.count))
            guard abs(middle.x - at.x) <= reach * metre, abs(middle.y - at.y) <= reach * metre else { return nil }
            return (ring.map { [round(Float(($0.x - at.x) / metre)), round(Float(-($0.y - at.y) / metre))] }, building.storeysFrom.rawValue)
        }
    }

    struct Ground: Encodable {
        /// The highest drawn ground under its foot over its foot.
        let sunk: Float
        /// Its foot over the lowest drawn ground under it.
        let shown: Float
        let based: Bool
        /// Written into the ground test as sunk on purpose.
        let byDesign: Bool
        /// Its foot set on a podium this high over the map's datum
        /// (``Map3DLandmarkRegistration/baseHeight``), or this far into its
        /// hillside (``Map3DLandmarkRegistration/sink``).
        var baseHeight: Float = 0
        var sink: Float = 0
    }

    static func round(_ value: Float) -> Float { (value * 100).rounded() / 100 }

    /// The item's metres per degree: how far its map's frame moves a
    /// thousandth of a degree north and east of it.
    static func scale(map: String, latitude: Double, longitude: Double) throws -> (east: Double, north: Double) {
        let (_, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: map, latitude: latitude, longitude: longitude, half: 50)
        let metre = Double(WorldCoordinate.unitsPerMetre), step = 0.001
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let north = frame.worldPosition(latitude: latitude + step, longitude: longitude)
        let east = frame.worldPosition(latitude: latitude, longitude: longitude + step)
        return ((east.x - at.x) / metre / step, -(north.y - at.y) / metre / step)
    }

    /// The parts of `model` over its ground, turned `rotation` degrees as
    /// ``LandmarkMesh/placed(origin:ground:rotation:)`` turns it and moved
    /// `shift` metres east and north.
    static func outline(of model: LandmarkMesh, rotation: Float, shift: (e: Float, n: Float) = (0, 0))
        -> (triangles: [[Float]], foot: [[Float]], height: Float)? {
        guard let low = model.vertices.map(\.z).min(), let high = model.vertices.map(\.z).max(),
              let foot = model.footOutline() else { return nil }
        let r = rotation * .pi / 180, c = cos(r), s = sin(r)
        func turned(_ x: Float, _ y: Float) -> [Float] { [round(x * c - y * s + shift.e), round(x * s + y * c + shift.n)] }
        var triangles: [[Float]] = []
        for start in stride(from: 0, to: model.indices.count, by: 3) {
            let corners = (0..<3).map { model.vertices[Int(model.indices[start + $0])] }
            guard corners.map(\.z).max()! > low + above else { continue }
            triangles.append(corners.flatMap { turned($0.x, $0.y) })
        }
        return (triangles, foot.ring.map { turned($0.x, $0.y) }, round(high - low))
    }

    func testWriteLandmarkOutlines() throws {
        guard let path = ProcessInfo.processInfo.environment["LANDMARK_ALIGN_OUT"] else { throw XCTSkip("LANDMARK_ALIGN_OUT not set") }
        var items: [Item] = []
        func add(id: String, kind: String, map: String, latitude: Double, longitude: Double, rotation: Float, model: LandmarkMesh,
                 shift: (e: Float, n: Float) = (0, 0), ground: Ground?) throws {
            guard let outline = Self.outline(of: model, rotation: rotation, shift: shift) else { return }
            let scale = try Self.scale(map: map, latitude: latitude, longitude: longitude)
            items.append(Item(id: id, kind: kind, map: map, latitude: latitude, longitude: longitude, eastPerDegree: scale.east,
                              northPerDegree: scale.north, rotation: rotation, height: outline.height, triangles: outline.triangles,
                              foot: outline.foot, ground: ground, builtOn: nil))
        }

        // The registry (decision 895): no turn; stations stand by their rails.
        let standings = Dictionary(try Map3DPlacementAuditLandmarksTests.standings.get().map { ($0.landmark.id, $0) }) { first, _ in first }
        let byDesign = Map3DLandmarkGroundTests.sunkByDesign
        for landmark in Map3DLandmarkRegistry.landmarks where !landmark.drapes && Map3DPlacementAuditLandmarksTests.hasGround(landmark) {
            let ground = standings[landmark.id].map {
                Ground(sunk: Self.round($0.sunk - max(landmark.sink, 0)), shown: Self.round($0.shown), based: $0.based,
                       byDesign: byDesign.contains(landmark.id), baseHeight: landmark.baseHeight, sink: landmark.sink)
            }
            try add(id: landmark.id, kind: landmark.station == nil ? "registry" : "station", map: landmark.map, latitude: landmark.latitude,
                    longitude: landmark.longitude, rotation: 0, model: landmark.model(full: true), ground: ground)
        }

        // Taipei's (decision 370), turned.
        let taipei = Dictionary(try Map3DLandmarkGroundTests.taipeiOver().map { ($0.id, $0.over) }) { first, _ in first }
        for landmark in Map3DTaipeiLandmark.allCases {
            let id = "\(landmark)"
            let ground = taipei[id].map { Ground(sunk: Self.round($0), shown: 0, based: landmark.yard != nil, byDesign: byDesign.contains(id)) }
            try add(id: id, kind: "taipei", map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude,
                    rotation: landmark.rotation, model: landmark.model(full: true), ground: ground)
        }

        // Hong Kong's made before the registry (decision 791).
        let hongKong = Dictionary(try Map3DLandmarkGroundTests.hongKongOver().map { ($0.id, $0.over) }) { first, _ in first }
        for landmark in Map3DHongKongLandmark.allCases {
            let ground = hongKong[landmark.rawValue].map {
                Ground(sunk: Self.round($0), shown: 0, based: false, byDesign: false, baseHeight: landmark.baseHeight)
            }
            try add(id: landmark.rawValue, kind: "hongkong", map: "hongkong", latitude: landmark.latitude, longitude: landmark.longitude,
                    rotation: 0, model: landmark.model(full: true), ground: ground)
        }

        // Sun Moon Lake's (its boats float on the water; the pier is not
        // slid to the drawn shore here).
        for landmark in Map3DSunMoonLandmark.all where landmark.model != .boat {
            let origin = landmark.origin(anchor: .zero)
            try add(id: "sunmoon-" + landmark.name, kind: "sunmoon", map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude,
                    rotation: landmark.rotation + landmark.turn, model: landmark.model.mesh(full: true), shift: (origin.x, -origin.z), ground: nil)
        }

        // The stations' exterior studies (decisions 625, 626, 929): at
        // their origin, unturned, in the scene's axes (z south).
        for study in Map3DExteriorStudy.allCases {
            let mesh = study.sceneMesh(detail: .near)
            guard let low = mesh.vertices.map(\.y).min(), let high = mesh.vertices.map(\.y).max() else { continue }
            var triangles: [[Float]] = []
            var foot: [LandmarkMesh.P2] = []
            for start in stride(from: 0, to: mesh.indices.count, by: 3) {
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                for corner in corners where corner.y <= low + 0.5 { foot.append((corner.x, -corner.z)) }
                guard corners.map(\.y).max()! > low + Self.above else { continue }
                triangles.append(corners.flatMap { [Self.round($0.x), Self.round(-$0.z)] })
            }
            let origin = study.origin
            let scale = try Self.scale(map: "taiwan", latitude: origin.latitude, longitude: origin.longitude)
            items.append(Item(id: study.rawValue, kind: "exterior", map: "taiwan", latitude: origin.latitude, longitude: origin.longitude,
                              eastPerDegree: scale.east, northPerDegree: scale.north, rotation: 0, height: Self.round(high - low),
                              triangles: triangles, foot: LandmarkMesh.convexHull(foot).map { [Self.round($0.x), Self.round($0.y)] },
                              ground: nil, builtOn: study.outlines.map { $0.map { [Self.round($0.0), Self.round($0.1)] } }))
        }

        for index in items.indices {
            let found = try Self.footprints(map: items[index].map, latitude: items[index].latitude, longitude: items[index].longitude)
            items[index].footprints = found.map(\.ring)
            items[index].footprintSources = found.map(\.source)
            let id = items[index].id
            if let landmark = Map3DLandmarkRegistry.registration(id), landmark.station == nil {
                let far = landmark.model(full: false)
                items[index].footprintDrawn = found.map { !Self.leftOut($0.ring, far: far, replaces: landmark.replaces, keeps: landmark.keeps) }
            } else if items[index].kind == "hongkong", let landmark = Map3DHongKongLandmark(rawValue: id) {
                let far = landmark.model(full: false)
                items[index].footprintDrawn = found.map { !Self.leftOut($0.ring, far: far, replaces: []) }
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(items).write(to: URL(fileURLWithPath: path))
        print("LANDMARK_ALIGN wrote \(items.count) items to \(path)")
    }
}
