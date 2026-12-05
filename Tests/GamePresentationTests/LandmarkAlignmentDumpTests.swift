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
        for landmark in Map3DLandmarkRegistry.landmarks where !landmark.drapes {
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

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(items).write(to: URL(fileURLWithPath: path))
        print("LANDMARK_ALIGN wrote \(items.count) items to \(path)")
    }
}
