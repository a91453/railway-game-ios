import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1934: Hsinchu's East Gate, the Grand Hotel Kaohsiung and the
/// Shihsanhang Museum of Archaeology, the studio's models: as they were
/// passed, over the very ground they were surveyed on, neither in the air
/// nor under the ground wherever the game began, clear of the streets, with
/// the real buildings they are made from not drawn again in them and their
/// neighbours kept. (`Map3DLandmarkRegistryTests` holds their hashes, sizes
/// and budgets.)
final class Map3DHsinchuEastGateTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything: the
        /// centroid of OpenStreetMap's outline.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its highest point farthest north, metres east and north of that
        /// origin and over its floor, and how far the far model's may be
        /// from it.
        let tip: (east: Float, north: Float, up: Float), tipReach: Float
        /// Its floor over the lowest foot of its model.
        let floor: Float
        /// How far the map's ground may come up over that floor.
        let buried: Float
        let glass: Set<UInt32>
    }

    /// The far gate's ridge ends in one point where the near one's is a
    /// swallow's tail, 0.3 m wide.
    private static let gate = Model(
        landmark: Map3DHsinchuEastGate.registration, latitude: 24.8042108, longitude: 120.970256, near: 3_728, far: 1_432,
        west: -4.45, east: 4.45, south: -6.19, north: 6.19, tip: (0, 4.14, 10.78), tipReach: 0.3, floor: 0.25, buried: 0.05, glass: [])
    private static let hotel = Model(
        landmark: Map3DKaohsiungGrandHotel.registration, latitude: 22.6549443, longitude: 120.3464792, near: 4_528, far: 1_876,
        west: -57.94, east: 57.93, south: -34.64, north: 34.64, tip: (-17.56, 9.24, 35.98), tipReach: 0.01, floor: 2, buried: 0.28,
        glass: [Map3DPalette.slateRoofTile])
    private static let museum = Model(
        landmark: Map3DShihsanhangMuseum.registration, latitude: 25.1570135, longitude: 121.4048123, near: 4_358, far: 830,
        west: -43.60, east: 42.77, south: -34.74, north: 45.90, tip: (12.32, 10.40, 26.20), tipReach: 0.01, floor: 1, buried: 0.5,
        glass: [Map3DPalette.paneSky])
    private static let all = [gate, hotel, museum]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it, near and far: its box, and its highest point (the
    /// gate's ridge end, the hotel's north-western one, the lightning rod
    /// over the museum's stair tower). The museum's outline is not even
    /// about its centroid: its registration is 0.42 m west and 5.58 m north
    /// of it, and the model stands where it would without.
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
                let model = landmark.model(full: full), what = "\(id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, id)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.01, what)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.01, what)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.01, what)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.01, what)
                let top = try XCTUnwrap(model.vertices.map(\.z).max())
                XCTAssertEqual(top - item.floor, item.tip.up, accuracy: 0.01, what)
                let tip = try XCTUnwrap(model.vertices.filter { $0.z > top - 0.005 }.max { $0.y < $1.y })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: item.tipReach, what)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: 0.015, what)
            }
        }
    }

    /// Their windows are glass, all upright, lit after dark; nothing of the
    /// gate, an open hall, is.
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
    /// so none is in the air, and it covers no more than a step of them.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            // Each foot once, at its lowest: what the studio stood on or
            // under its ground.
            var feet: [SIMD2<Float>: Float] = [:]
            for vertex in [near, landmark.model(full: false)].flatMap(\.vertices) where vertex.z < item.floor {
                let place = SIMD2(vertex.x, vertex.y)
                feet[place] = min(feet[place] ?? .infinity, vertex.z)
            }
            XCTAssertGreaterThan(feet.count, 8, id)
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
                for (foot, z) in feet {
                    let ground = builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground
                    // The hotel's lowest steps lie on its terrace's base,
                    // whose own corners round them are feet too.
                    if z < item.floor - 0.2 { least = min(least, ground - z) }
                    most = max(most, ground - item.floor)
                }
            }
            print("DECISION-1934 \(id): its feet at least \(least) m in the ground, the ground at most \(most) m over its floor")
            XCTAssertGreaterThan(least, 0.2, "\(id): in the air")
            XCTAssertLessThan(most, item.buried, "\(id): in the ground")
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
                    XCTAssertGreaterThan(least, half + 3, "\(id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

            builder.target = .near
            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays = 0
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 200 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays += 1
                XCTAssertFalse(points.contains { Self.inside($0.x, $0.y, ring) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1934 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays) drawn within 200 m")
            XCTAssertEqual(gone.count, 1, "\(id): its own outline and no other")
            XCTAssertLessThan(try XCTUnwrap(gone.first.map { hypot($0.x, $0.z) }), 20, id)
            XCTAssertGreaterThan(stays, 1, "\(id): its neighbours")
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
