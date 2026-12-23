import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1929: Qingshui Temple with its gate on Kangding Road and Taipei
/// Children's Amusement Park, the studio's models: as they were passed,
/// where the real ones stand, neither in the ground nor over it wherever
/// the game began, clear of the streets, with the real buildings they are
/// made from not drawn again in them.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
@MainActor
final class Map3DQingshuiAndChildrensParkTests: XCTestCase {
    private static let temple = Map3DQingshuiTemple.registration
    private static let park = Map3DTaipeiChildrensAmusementPark.registration
    /// The studio's origins, from which it measured everything.
    private static let templeOrigin = (latitude: 25.0402380, longitude: 121.5028041)
    private static let parkOrigin = (latitude: 25.0972488, longitude: 121.514969)
    /// How far the park's model rises a metre to the east, and its floor
    /// over its foot at its middle.
    private static let parkSlope: Float = -0.013
    private static let parkFloor: Float = 3.5
    /// The temple's floor over its foot.
    private static let templeFloor: Float = 1.25
    private static let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    func testTheModelsAreTheStudios() throws {
        for (landmark, near, far, colours) in [(Self.temple, 3_172, 1_398, 14), (Self.park, 4_800, 2_000, 22)] {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
            for (full, triangles) in [(true, near), (false, far)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, triangles, landmark.id)
                if full { XCTAssertEqual(Set(model.vertices.map(\.color)).count, colours, landmark.id) }
                // The temple has no glass; the park's is its deck's shop
                // fronts and its visitor centre's windows, all upright.
                let panes = model.vertices.filter { $0.layer != LandmarkMesh.plain }
                XCTAssertEqual(Set(panes.map(\.color)), landmark.id == Self.park.id ? [Map3DPalette.paneSky] : [], landmark.id)
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, landmark.id)
            }
        }
    }

    /// Each part within a centimetre of where the studio measured it from
    /// its own origin, near and far: the registration's place is the middle
    /// of the model, moved off that origin with it.
    func testEveryPartStandsWhereTheRealOneDoes() throws {
        for full in [true, false] {
            // The gate over the path from Kangding Road, 47 m west of the
            // temple, and the temple.
            let temple = try Self.surveyed(Self.temple, from: Self.templeOrigin, full: full)
            try assertBox(temple.filter { $0.x < -50 }, west: -71.08, east: -67.44, south: 9.58, north: 18.18, "gate \(full)")
            try assertBox(temple.filter { $0.x > -50 }, west: full ? -20.25 : -20.24, east: 22.72, south: -19.46, north: 19.76, "temple \(full)")
            XCTAssertEqual(try XCTUnwrap(temple.filter { $0.x < -50 }.map(\.z).max()), Self.templeFloor + 6.32, accuracy: 0.011)
            XCTAssertEqual(try XCTUnwrap(temple.map(\.z).max()), Self.templeFloor + 11.95, accuracy: 0.011)

            let park = try Self.surveyed(Self.park, from: Self.parkOrigin, full: full)
            try assertBox(park, west: -129.50, east: 140.80, south: -87.50, north: 96.60, "park \(full)")
            // The carousel, and the wheel over the coaster's height.
            let carousel = park.filter { hypot($0.x - 67.1, $0.y - 5.3) < 11 }
            try assertBox(carousel, west: 59.55, east: 74.65, south: full ? -2.20 : -2.25, north: full ? 12.80 : 12.85, "carousel \(full)")
            let wheel = park.filter { $0.z - Self.floor(x: $0.x - 5.65) > 24.5 }
            XCTAssertEqual((try XCTUnwrap(wheel.map(\.x).min()) + XCTUnwrap(wheel.map(\.x).max())) / 2, 36.65, accuracy: 0.01, "wheel \(full)")
            XCTAssertEqual((try XCTUnwrap(wheel.map(\.y).min()) + XCTUnwrap(wheel.map(\.y).max())) / 2, 52.35, accuracy: 0.01, "wheel \(full)")
            XCTAssertEqual(try XCTUnwrap(park.map { $0.z - Self.floor(x: $0.x - 5.65) }.max()), 45, accuracy: 0.02)
        }
    }

    /// The map's ground is triangles between points 64 m apart, laid from
    /// where the game began, so it is a little different under them in
    /// each game: at every one of 16 beginnings the temple's floor and the
    /// park's garden are over the ground (but for 0.3 m under the park's
    /// lowest corner, less than its pond's rim), and every wall and post
    /// goes on down into it.
    func testTheyStandOnTheGroundWhereverTheGameBegan() throws {
        let metresPerDegree = 111_319.49
        for landmark in [Self.temple, Self.park] {
            let isPark = landmark.id == Self.park.id
            let models = [true, false].map { landmark.model(full: $0) }
            for step in 0..<16 {
                let east = Double(step % 4) * 16, north = Double(step / 4) * 16
                var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
                    map: "taiwan", latitude: landmark.latitude + north / metresPerDegree,
                    longitude: landmark.longitude + east / (metresPerDegree * cos(landmark.latitude * .pi / 180)), half: 300)
                let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                let centre = builder.point(x: place.x, y: place.y, height: 0)
                let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: models[0]), origin: centre, rotation: 0)
                let footing = builder.landmarkFooting(of: models[0], body: body, centre: centre, baseHeight: 0, sink: landmark.sink, deck: nil, registration: landmark)
                XCTAssertNil(footing.plinth, landmark.id)
                for model in models {
                    // Its feet: under its floor there is nothing else.
                    let feet = model.vertices.filter { $0.z < (isPark ? Self.parkFloor + Self.parkSlope * $0.x : Self.templeFloor) - 1 }
                    XCTAssertGreaterThan(feet.count, 50, landmark.id)
                    for foot in feet {
                        let ground = builder.drawnGround(x: centre.x + foot.x, z: centre.z - foot.y) - footing.ground
                        let floor = isPark ? Self.floor(x: foot.x) : Self.templeFloor
                        XCTAssertGreaterThan(ground - foot.z, 0.2, "\(landmark.id) \(model.full), begun \(east), \(north): in the air at \(foot.x), \(foot.y)")
                        // The deck and the visitor centre, west, are a
                        // storey's wall and more over the garden.
                        let sunk: Float = !isPark ? 0.02 : foot.x > 10 ? 0.3 : 0.5
                        XCTAssertLessThan(ground - floor, sunk, "\(landmark.id) \(model.full), begun \(east), \(north): in the ground at \(foot.x), \(foot.y)")
                    }
                }
            }
        }
    }

    /// No street through either (the path from Kangding Road goes in
    /// between the gate's pillars, under its beam); the real buildings they
    /// are made from not drawn again (the houses on either side of the
    /// lane from the gate to the temple are), and no other drawn in them, but for
    /// one: the map draws the house behind the temple 2.4 m over the temple's
    /// south-east corner (it was drawn over the model before this one too).
    func testOnTheMap() throws {
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: Self.base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for (landmark, replaced, touching) in [(Self.temple, 4, ["52, -24"]), (Self.park, 19, [])] {
            let id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 300)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            // Each place once: many corners stand over one another.
            let points = Set(landmark.model(full: true).vertices.map { SIMD2($0.x, $0.y) })
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            var streets = 0
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    guard Map3DScene.Builder.distance(.zero, from, to) < 180 else { continue }
                    streets += 1
                    let least = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road")
                }
            }
            XCTAssertGreaterThan(streets, 5, "\(id): the streets round it")

            var hidden = 0, drawnOver: [String] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let ring = building.rings.first, !ring.isEmpty else { continue }
                let outline = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = outline.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(outline.count))
                if !builder.keptByLandmark(outline: outline), builder.underLandmark(middle) || builder.underLandmark(outline: outline) { hidden += 1; continue }
                let xs = outline.map(\.x), ys = outline.map { -$0.z }
                guard let west = xs.min(), let east = xs.max(), let south = ys.min(), let north = ys.max() else { continue }
                let near = points.filter { $0.x > west && $0.x < east && $0.y > south && $0.y < north }
                if near.contains(where: { Self.inside($0.x, $0.y, outline) }) {
                    drawnOver.append("\(Int(middle.x.rounded())), \(Int(-middle.z.rounded()))")
                }
            }
            XCTAssertEqual(hidden, replaced, "\(id): the buildings it stands for")
            XCTAssertEqual(drawnOver, touching, "\(id): the buildings drawn over it")
        }
    }

    /// The park's floor over its foot, `x` metres east of its middle.
    private static func floor(x: Float) -> Float { parkFloor + parkSlope * x }

    /// The model's points, metres east and north of the studio's `origin`
    /// where the game stands it.
    private static func surveyed(_ landmark: Map3DLandmarkRegistration, from origin: (latitude: Double, longitude: Double), full: Bool) throws
        -> [(x: Float, y: Float, z: Float)] {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: origin.latitude, longitudeDegrees: origin.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let start = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let middle = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let shift = (east: Float((middle.x - start.x) / metre), north: Float(-(middle.y - start.y) / metre))
        return landmark.model(full: full).vertices.map { (x: $0.x + shift.east, y: $0.y + shift.north, z: $0.z) }
    }

    private func assertBox(_ points: [(x: Float, y: Float, z: Float)], west: Float, east: Float, south: Float, north: Float, _ what: String) throws {
        XCTAssertEqual(try XCTUnwrap(points.map(\.x).min()), west, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.x).max()), east, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.y).min()), south, accuracy: 0.01, what)
        XCTAssertEqual(try XCTUnwrap(points.map(\.y).max()), north, accuracy: 0.01, what)
    }

    private static func inside(_ x: Float, _ y: Float, _ ring: [Map3DPoint]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (-a.z > y) != (-b.z > y) {
            if x < (b.x - a.x) * (y + a.z) / (a.z - b.z) + a.x { odd.toggle() }
        }
        return odd
    }
}
