import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1921: Longshan Temple, Xingtian Temple and the Xiahai City God
/// Temple, the local studio's models in place of the simplified city
/// government ones: as surveyed, their yards over the map's ground, clear
/// of the buildings and streets round them, and dark at night but for the
/// light the map gives them. (`Map3DLandmarkRegistryTests` holds their
/// hashes, sizes, far models and budgets.)
final class Map3DTaipeiStudioTemplesTests: XCTestCase {
    struct Temple {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east, north and up of that origin.
        let west: Float, east: Float, south: Float, north: Float, top: Float
        /// Its highest point's middle, metres east and north of it.
        let peak: (east: Float, north: Float)
    }

    static let temples: [Temple] = [
        Temple(landmark: Map3DLongshanTemple.registration, latitude: 25.0371740, longitude: 121.4998949, near: 4_798, far: 1_996,
               west: -25.12, east: 21.10, south: -45.50, north: 42.32, top: 15.25, peak: (-1.365, 11.305)),
        Temple(landmark: Map3DXingtianTemple.registration, latitude: 25.0630501, longitude: 121.5338409, near: 4_196, far: 1_786,
               west: -41.52, east: 40.96, south: -41.03, north: 41.53, top: 16.77, peak: (7.53, 25.93)),
        Temple(landmark: Map3DXiahaiCityGodTemple.registration, latitude: 25.0556098, longitude: 121.5101518, near: 2_382, far: 990,
               west: -11.56, east: 12.75, south: -8.75, north: 6.10, top: 8.45, peak: (8.10, 1.85)),
    ]

    /// Near and far, every triangle kept and each model over the very
    /// ground the studio measured, within 2 cm: the registration's place is
    /// the middle of the model, moved off the studio's origin with it.
    func testTheyStandAsSurveyed() throws {
        for temple in Self.temples {
            let landmark = temple.landmark, id = landmark.id
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: temple.latitude, longitudeDegrees: temple.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let origin = frame.worldPosition(latitude: temple.latitude, longitude: temple.longitude)
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let shift = (east: Float((middle.x - origin.x) / metre), north: Float(-(middle.y - origin.y) / metre))
            for full in [true, false] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, full ? temple.near : temple.far, id)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }, zs = model.vertices.map(\.z)
                XCTAssertEqual(try XCTUnwrap(xs.min()), temple.west, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(xs.max()), temple.east, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.min()), temple.south, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.max()), temple.north, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.001, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(zs.max()), temple.top, accuracy: 0.001, "\(id) \(full)")
                let peak = model.vertices.filter { $0.z > temple.top - 0.005 }
                let east = peak.map(\.x), north = peak.map(\.y)
                XCTAssertEqual((east.min()! + east.max()!) / 2 + shift.east, temple.peak.east, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual((north.min()! + north.max()!) / 2 + shift.north, temple.peak.north, accuracy: 0.02, "\(id) \(full)")
            }
        }
    }

    /// The studio marked no glass on them, and none is made of a colour
    /// that is roof as well as window: no face is drawn lit after dark, a
    /// roof least of all.
    func testNoFaceGlows() {
        for temple in Self.temples {
            XCTAssertTrue(temple.landmark.glass.isEmpty && temple.landmark.bandedGlass.isEmpty, temple.landmark.id)
            for full in [true, false] {
                XCTAssertTrue(temple.landmark.model(full: full).vertices.allSatisfy { $0.layer == Map3DVertex.plain }, temple.landmark.id)
            }
        }
    }

    /// The map's ground, level under all three, comes over none of their
    /// yards, whose paving is 6 cm thick at its thinnest, and leaves no
    /// gap under them.
    func testTheirYardsAreOnTheGround() throws {
        for temple in Self.temples {
            let landmark = temple.landmark, model = landmark.model(full: true)
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: landmark.map, latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
            let footing = builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: 0, sink: 0, deck: nil, registration: landmark)
            let foot = try XCTUnwrap(model.footOutline(), landmark.id)
            for at in LandmarkMesh.plinthSamples(foot.ring, step: 2) {
                XCTAssertEqual(builder.drawnGround(x: at.x, z: -at.y), footing.ground, accuracy: 0.05, "\(landmark.id) at \(at)")
            }
            XCTAssertNil(footing.plinth, landmark.id)
        }
    }

    /// No building the game still draws beside them, and no street's
    /// roadway, lies under anything of theirs over the ground.
    func testTheyKeepClearOfTheBuildingsAndStreets() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tiles = try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        for temple in Self.temples {
            let landmark = temple.landmark, id = landmark.id
            let model = landmark.model(full: true), far = landmark.model(full: false)
            // The model from above, 0.25 m a cell: its walls and roofs, and
            // everything of it.
            let body = Plan(model, over: 0.5), whole = Plan(model, over: -1)
            XCTAssertGreaterThan(whole.area, 200, id)
            var drawn = 0
            for footprint in try LandmarkAlignmentDumpTests.footprints(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude)
            where !LandmarkAlignmentDumpTests.leftOut(footprint.ring, far: far, replaces: landmark.replaces) {
                drawn += 1
                let xs = footprint.ring.map { $0[0] }, ys = footprint.ring.map { $0[1] }
                let over = body.area(from: (xs.min()!, ys.min()!), to: (xs.max()!, ys.max()!)) { x, y in Self.inside(x, y, footprint.ring) }
                XCTAssertLessThan(over, 1, "\(id): a building drawn inside it, \(footprint.ring)")
            }
            XCTAssertGreaterThan(drawn, 10, "\(id): the buildings round it")

            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude, longitudeDegrees: landmark.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let region = WorldRegion(minX: at.x - 200 * metre, minY: at.y - 200 * metre, maxX: at.x + 200 * metre, maxY: at.y + 200 * metre)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            XCTAssertGreaterThan(map.groundRoads.count, 3, id)
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let xs = [Float(a.x), Float(b.x)], ys = [Float(-a.z), Float(-b.z)]
                    let over = whole.area(from: (xs.min()! - half, ys.min()! - half), to: (xs.max()! + half, ys.max()! + half)) { x, y in
                        Self.distance(x, y, a, b) < half
                    }
                    XCTAssertEqual(over, 0, "\(id): on a \(road.kind) road")
                }
            }
        }
    }

    /// How far (`x` east, `y` north) lies from the street's line.
    private static func distance(_ x: Float, _ y: Float, _ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> Float {
        let ax = Float(a.x), ay = Float(-a.z), dx = Float(b.x) - ax, dy = Float(-b.z) - ay
        let square = dx * dx + dy * dy
        let t = square > 0 ? min(max(((x - ax) * dx + (y - ay) * dy) / square, 0), 1) : 0
        return hypot(x - ax - dx * t, y - ay - dy * t)
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [[Float]]) -> Bool {
        var odd = false
        var last = ring.count - 1
        for index in ring.indices {
            let a = ring[index], b = ring[last]
            if (a[1] > y) != (b[1] > y), x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] { odd.toggle() }
            last = index
        }
        return odd
    }

    /// The cells the parts of a model over a height cover, seen from above.
    private struct Plan {
        static let cell: Float = 0.25
        private var cells: Set<SIMD2<Int32>> = []
        private let low: SIMD2<Float>, high: SIMD2<Float>

        init(_ model: LandmarkMesh, over: Float) {
            let all = model.vertices.map { SIMD2($0.x, $0.y) }
            low = all.reduce(SIMD2(repeating: .infinity)) { pointwiseMin($0, $1) }
            high = all.reduce(SIMD2(repeating: -.infinity)) { pointwiseMax($0, $1) }
            for start in stride(from: 0, to: model.indices.count, by: 3) {
                let corners = (0..<3).map { model.vertices[Int(model.indices[start + $0])] }
                guard corners.map(\.z).max()! > over else { continue }
                let ring = corners.map { [$0.x, $0.y] }
                let xs = corners.map(\.x), ys = corners.map(\.y)
                for column in Int32((xs.min()! / Self.cell).rounded(.down))...Int32((xs.max()! / Self.cell).rounded(.down)) {
                    for row in Int32((ys.min()! / Self.cell).rounded(.down))...Int32((ys.max()! / Self.cell).rounded(.down))
                    where Map3DTaipeiStudioTemplesTests.inside((Float(column) + 0.5) * Self.cell, (Float(row) + 0.5) * Self.cell, ring) {
                        cells.insert(SIMD2(column, row))
                    }
                }
            }
        }

        var area: Float { Float(cells.count) * Self.cell * Self.cell }

        /// The square metres of it in the box `from` to `to` where `within`
        /// holds.
        func area(from: (x: Float, y: Float), to: (x: Float, y: Float), where within: (Float, Float) -> Bool) -> Float {
            guard from.x <= high.x, to.x >= low.x, from.y <= high.y, to.y >= low.y else { return 0 }
            var count = 0
            for cell in cells {
                let x = (Float(cell.x) + 0.5) * Self.cell, y = (Float(cell.y) + 0.5) * Self.cell
                if x >= from.x, x <= to.x, y >= from.y, y <= to.y, within(x, y) { count += 1 }
            }
            return Float(count) * Self.cell * Self.cell
        }
    }
}
