import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1933: the Chimei Museum, Anping Old Fort and Shilin's Cixian
/// Temple, the studio's models: as they were passed, over the very ground
/// they were surveyed on, neither in the air nor under the ground wherever
/// the game began, clear of the streets, with the real buildings they are
/// made from not drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DChimeiMuseumTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its highest point, metres east and north of that origin and over
        /// its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// Its floor over the lowest foot of its model.
        let floor: Float
        let glass: Set<UInt32>
        /// The real buildings the map no longer draws there: its own (the
        /// fort's terraces, tower and hall are an outline each; the map has
        /// three of the temple's parts beside the whole of it).
        let replaced: Int
    }

    private static let museum = Model(
        landmark: Map3DChimeiMuseum.registration, latitude: 22.9343946, longitude: 120.2262936, near: 5_984, far: 2_600,
        west: -67.30, east: 102.05, south: -71.70, north: 89.05, tip: (-26.12, 11.08, 42), floor: 2.5,
        glass: [Map3DPalette.tymetroHardware], replaced: 1)
    private static let fort = Model(
        landmark: Map3DAnpingOldFort.registration, latitude: 23.0015414, longitude: 120.1609177, near: 4_182, far: 1_738,
        west: -54.48, east: 51.80, south: -46.84, north: 52.70, tip: (-5.84, 16.97, 28.62), floor: 1.75,
        glass: [Map3DPalette.playerRim], replaced: 4)
    private static let temple = Model(
        landmark: Map3DCixianTemple.registration, latitude: 25.0896045, longitude: 121.5247044, near: 3_194, far: 1_400,
        west: -17.99, east: 21.07, south: -15.82, north: 21.92, tip: (-1.49, 13.64, 13.40), floor: 1.25,
        glass: [], replaced: 4)
    private static let all = [museum, fort, temple]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it, near and far: its box, and its highest point (the
    /// museum's angel, the fort's watchtower, which stands on
    /// OpenStreetMap's node 12184049125, and the temple's western ridge end).
    func testTheyStandAsSurveyed() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            XCTAssertEqual(Map3DLandmarkRegistry.registration(id)?.map, "taiwan")
            let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: item.latitude, longitudeDegrees: item.longitude)))
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
            let origin = frame.worldPosition(latitude: item.latitude, longitude: item.longitude)
            let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let shift = (east: Float((middle.x - origin.x) / metre), north: Float(-(middle.y - origin.y) / metre))
            for full in [true, false] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, id)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.01, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.01, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.01, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.01, "\(id) \(full)")
                let top = try XCTUnwrap(model.vertices.map(\.z).max())
                XCTAssertEqual(top - item.floor, item.tip.up, accuracy: 0.01, "\(id) \(full)")
                let tip = try XCTUnwrap(model.vertices.filter { $0.z > top - 0.005 }.min { $0.x < $1.x })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: item.landmark.id == "tpe-temple-cixian" ? 0.08 : 0.01, "\(id) \(full)")
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: item.landmark.id == "tpe-temple-cixian" ? 0.2 : 0.01, "\(id) \(full)")
            }
        }
    }

    /// Their windows are glass, all upright, lit after dark; nothing of the
    /// temple is.
    func testOnlyTheWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let panes = item.landmark.model(full: full).vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in each
    /// game: at every one of 16 beginnings every foot goes on down into it,
    /// so none is in the air, and it never covers what they stand on.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let models = [near, landmark.model(full: false)]
            var least = Float.infinity, most = -Float.infinity
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
                    map: "taiwan", latitude: landmark.latitude + north / metresPerDegree,
                    longitude: landmark.longitude + east / (metresPerDegree * cos(landmark.latitude * .pi / 180)), half: 300)
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let centre = builder.point(x: place.x, y: place.y, height: 0)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: near, body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth, id)
                for model in models {
                    let feet = model.vertices.filter { $0.z < item.floor - 1 }
                    XCTAssertGreaterThan(feet.count, 5, id)
                    for foot in feet {
                        let ground = builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground
                        least = min(least, ground - foot.z)
                        most = max(most, ground - item.floor)
                    }
                }
            }
            print("DECISION-1933 \(id): its feet at least \(least) m in the ground, the ground at most \(most) m over its floor")
            XCTAssertGreaterThan(least, 0.15, "\(id): in the air")
            // The fort's lowest terrace is 1.3 m over its floor, the
            // museum's ground floor 1 m, the temple's yard 0.1 m.
            XCTAssertLessThan(most, item.landmark.id == "tpe-temple-cixian" ? 0.1 : 0.75, "\(id): in the ground")
        }
    }

    /// No building the game still draws and no street's roadway under
    /// anything of theirs, their own outlines not drawn again, and nothing
    /// else taken from beside them.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            // Each place once: many corners stand over one another.
            let points = Set([true, false].flatMap { landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 140 else { continue }
                    streets += 1
                    let least = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [[Map3DPoint]] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 150 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays.append(ring)
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1933 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 150 m")
            XCTAssertEqual(gone.count, item.replaced, "\(id): its own outlines and no other")
            // Those kept by name, and the stage across Danan Road from the
            // temple (OpenStreetMap way 308417782).
            for spot in landmark.keeps + (id == Self.temple.landmark.id ? [(east: Float(-13.93), north: Float(-36.92))] : []) {
                XCTAssertEqual(stays.filter { Self.inside(spot.east, spot.north, $0) }.count, 1, "\(id): the building at \(spot)")
            }
        }
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
