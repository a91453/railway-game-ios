import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1935: Chung Tai Chan Monastery and Zhinan Temple's Lingxiao
/// Hall, the studio's models: as they were passed, over the very ground
/// they were surveyed on, their walls down into the ground and their courts
/// clear of it wherever the game began, no street under them, the real
/// buildings they are made from not drawn again in them and their
/// neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DChungTaiChanMonasteryTests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east and north of that origin.
        let west: Float, east: Float, south: Float, north: Float
        /// Its westernmost highest point, metres east and north of that
        /// origin and over its floor.
        let tip: (east: Float, north: Float, up: Float)
        /// Its floor over the lowest foot of its model, at its middle, and
        /// how far that rises a metre east and north.
        let floor: Float
        let slope: (east: Float, north: Float)
        let glass: Set<UInt32>

        /// What the slope adds `x` metres east and `y` north of its middle.
        func lean(_ x: Float, _ y: Float) -> Float { slope.east * x + slope.north * y }
    }

    private static let monastery = Model(
        landmark: Map3DChungTaiChanMonastery.registration, latitude: 24.0092231, longitude: 120.9444806, near: 4_562, far: 1_890,
        west: -109.23, east: 97.64, south: -101.18, north: 122.25, tip: (-35.39, 22.64, 136), floor: 4.17,
        slope: (-0.0094, 0.0111), glass: [Map3DPalette.slateRoofTile])
    private static let temple = Model(
        landmark: Map3DZhinanTemple.registration, latitude: 24.9804021, longitude: 121.5887423, near: 4_180, far: 1_794,
        west: -27.73, east: 27.26, south: -26.91, north: 32.77, tip: (11.28, -8.32, 28.50), floor: 19.5,
        slope: (0, 0), glass: [])
    private static let all = [monastery, temple]

    /// Every triangle kept, and each model within a centimetre of where the
    /// studio measured it, near and far: its box, and its highest point (the
    /// monastery's spire, one end of the temple's ridge). The monastery's
    /// middle is 12 m from the studio's origin: a registration left at that
    /// origin would set it on the drive through its forecourt.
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
                let model = landmark.model(full: full), name = "\(id) \(full)"
                XCTAssertEqual(model.indices.count / 3, full ? item.near : item.far, name)
                let xs = model.vertices.map { $0.x + shift.east }, ys = model.vertices.map { $0.y + shift.north }
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.01, name)
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.01, name)
                let top = try XCTUnwrap(model.vertices.map(\.z).max())
                let tip = try XCTUnwrap(model.vertices.filter { $0.z > top - 0.005 }.min { $0.x < $1.x })
                XCTAssertEqual(tip.x + shift.east, item.tip.east, accuracy: 0.01, name)
                XCTAssertEqual(tip.y + shift.north, item.tip.north, accuracy: 0.01, name)
                XCTAssertEqual(top - item.floor - item.lean(tip.x, tip.y), item.tip.up, accuracy: 0.02, name)
            }
        }
    }

    /// The monastery's windows are glass, all upright though its floors lean
    /// with the ground, lit after dark; nothing of the temple is.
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
    /// game: at every one of 16 beginnings the foot of every wall goes on
    /// down into it, and it is under all of the monastery's paving and the
    /// temple's court before the hall.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id, near = landmark.model(full: true)
            let models = [near, landmark.model(full: false)]
            // Where the ground must not show: the monastery's paving, 1.1 m
            // over its floor; the temple's court from 5 m before its middle
            // to its edge (it faces 12.5° north of west).
            var clear: [(x: Float, y: Float, z: Float)] = []
            if id == Self.monastery.landmark.id {
                clear = near.vertices.filter { $0.color == Map3DPalette.platform && $0.nz > 0.9 && $0.z - item.floor - item.lean($0.x, $0.y) < 1.5 }
                    .map { ($0.x, $0.y, $0.z) }
                XCTAssertGreaterThan(clear.count, 20, id)
            } else {
                let bearing: Float = 12.53 * .pi / 180
                for ahead in stride(from: Float(5), through: 20, by: 2.5) {
                    for across in stride(from: Float(-20), through: 20, by: 2.5) {
                        clear.append((-ahead * cos(bearing) + across * sin(bearing), ahead * sin(bearing) + across * cos(bearing), item.floor))
                    }
                }
            }
            var least = Float.infinity, over = -Float.infinity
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
                    let feet = model.vertices.filter { $0.z - item.lean($0.x, $0.y) < 2 }
                    XCTAssertGreaterThan(feet.count, 5, id)
                    for foot in feet {
                        least = min(least, builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground - foot.z)
                    }
                }
                for spot in clear {
                    over = max(over, builder.drawnGround(x: centre.x + spot.x, z: centre.z - spot.y) - footing.ground - spot.z)
                }
            }
            print("DECISION-1935 \(id): its feet at least \(least) m in the ground, the ground at most \(over) m over its paving")
            XCTAssertGreaterThan(least, 0.2, "\(id): in the air")
            XCTAssertLessThan(over, 0, "\(id): the ground over its paving")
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
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 400)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            // Each place once: many corners stand over one another.
            let points = Set([true, false].flatMap { landmark.model(full: $0).vertices }.map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 250 else { continue }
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
                guard hypot(middle.x, middle.z) < 200 else { continue }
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
            print("DECISION-1935 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 200 m")
            XCTAssertEqual(gone.count, 1, "\(id): its own outline and no other")
            XCTAssertGreaterThan(stays.count, 3, id)
            for spot in landmark.keeps {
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
