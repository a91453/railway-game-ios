import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1927: the Kaohsiung Main Public Library, Building 2 of the
/// Tainan Art Museum and Taipei's Tianhou Temple, the studio's models: as
/// they were passed, over the very ground they were surveyed on, neither
/// in the air nor under the ground, with the real buildings they are made
/// from not drawn again in them and their neighbours kept.
/// (`Map3DLandmarkRegistryTests` holds their hashes, sizes and budgets.)
final class Map3DTainanArtMuseum2Tests: XCTestCase {
    private struct Model {
        let landmark: Map3DLandmarkRegistration
        /// The studio's origin, from which it measured everything.
        let latitude: Double, longitude: Double
        let near: Int, far: Int
        /// The box of its model, metres east and north of that origin and
        /// over its ground.
        let west: Float, east: Float, south: Float, north: Float, top: Float
        /// Its glass.
        let glass: Set<UInt32>
    }

    private static let library = Model(
        landmark: Map3DKaohsiungMainLibrary.registration, latitude: 22.6100657, longitude: 120.3018585, near: 3_590, far: 1_500,
        west: -44.79, east: 44.79, south: -44.63, north: 44.63, top: 48.30,
        glass: [Map3DPalette.r100BreezyRoof, Map3DPalette.tymetroDark, Map3DPalette.tinAwnings[3], Map3DPalette.glazing])
    private static let museum = Model(
        landmark: Map3DTainanArtMuseum2.registration, latitude: 22.9904793, longitude: 120.2015454, near: 4_182, far: 1_800,
        west: -64.45, east: 72.70, south: -61.87, north: 59.52, top: 30, glass: [Map3DPalette.paneSky])
    private static let temple = Model(
        landmark: Map3DTianhouTemple.registration, latitude: 25.0430484, longitude: 121.5063997, near: 2_798, far: 1_198,
        west: -10.99, east: 9.05, south: -16.83, north: 11.85, top: 12.40, glass: [])
    private static let all = [library, museum, temple]

    /// Every triangle kept, and each model where the studio measured it,
    /// within 2 cm, its own ground on the map's at its middle.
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
                XCTAssertEqual(try XCTUnwrap(xs.min()), item.west, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(xs.max()), item.east, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.min()), item.south, accuracy: 0.02, "\(id) \(full)")
                XCTAssertEqual(try XCTUnwrap(ys.max()), item.north, accuracy: 0.02, "\(id) \(full)")
                // The museum's far model is 8 cm lower at its roof's middle.
                let top = try XCTUnwrap(model.vertices.map(\.z).max()) - landmark.sink
                XCTAssertEqual(top, item.top, accuracy: full ? 0.011 : 0.09, "\(id) \(full)")
            }
        }
    }

    /// Their windows are glass, all upright, lit after dark; the museum's
    /// roof of pyramids is not, nor anything of the temple.
    func testOnlyTheWindowsAreGlass() {
        for item in Self.all {
            for full in [true, false] {
                let vertices = item.landmark.model(full: full).vertices
                let panes = vertices.filter { $0.layer != Map3DVertex.plain }
                XCTAssertTrue(panes.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 }, item.landmark.id)
                XCTAssertEqual(Set(panes.map(\.color)), item.glass, "\(item.landmark.id) \(full)")
            }
        }
        let roof = Self.museum.landmark.model(full: true).vertices.filter { $0.color == Map3DPalette.officeWalls[0] }
        XCTAssertGreaterThan(roof.count, 1_000, "the pyramids")
        XCTAssertTrue(roof.allSatisfy { $0.layer == Map3DVertex.plain })
    }

    /// The library's ground floor is open: at a person's height its cores,
    /// drum, columns and stairs stand in the square, and the ways across it
    /// (OpenStreetMap footway 1262810695's end by the drum among them) are
    /// not walled in by a base.
    func testTheLibrarysSquareIsOpen() throws {
        for full in [true, false] {
            let model = Self.library.landmark.model(full: full), sink = Self.library.landmark.sink
            let under = model.vertices.filter { $0.z < sink + 7 }
            for (east, north) in [(Float(0), Float(0)), (0, -20), (-18, -20), (11.9, 27.3)] {
                XCTAssertFalse(under.contains { hypot($0.x - east, $0.y - north) < 1 }, "\(full): at \(east), \(north)")
            }
            // The ceiling under the hung floors is 7.5 m up.
            let ceiling = model.vertices.filter { $0.color == Map3DPalette.concrete && $0.nz < -0.99 && $0.z > sink + 5 }.map(\.z)
            XCTAssertEqual(try XCTUnwrap(ceiling.min()) - sink, 7.5, accuracy: 0.02)
        }
        XCTAssertNil(Self.library.landmark.plinth)
    }

    /// Whatever place the game began at (the drawn ground's triangles fall
    /// from its middle): every foot goes down into the ground, so none is
    /// in the air, and the temple's yard lies level on it.
    func testTheyStandOnTheGround() throws {
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            // The walls' feet, all that is under the studio's ground (the
            // temple's yard starts on it).
            let feet = [true, false].flatMap { landmark.model(full: $0).vertices }.filter { $0.z < max(landmark.sink - 0.5, 0.01) }
            XCTAssertGreaterThan(feet.count, 30, id)
            var gap = Float.infinity, buried: Float = 0
            for (north, east) in [(0.0, 0.0), (0.0002, 0.0001), (-0.0001, 0.0003), (0.0003, -0.0002), (0.01, -0.01), (0.02, 0.013), (-0.03, 0.007)] {
                var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude + north, longitudeDegrees: landmark.longitude + east)))
                try world.mapGround()
                let frame = try XCTUnwrap(RealWorldFrame(world: world)), reach = 200 * Double(WorldCoordinate.unitsPerMetre)
                let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                                 region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                                 world: world, heights: try Map3DPlacementAuditLandmarksTests.taiwanHeights.get())
                XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
                let ground = try XCTUnwrap(builder.state.landmarks.placedGround[id])
                for foot in feet {
                    let over = builder.drawnGround(x: foot.x, z: -foot.y)
                    gap = min(gap, over - (ground + foot.z))
                    buried = max(buried, over - (ground + landmark.sink))
                }
            }
            print("DECISION-1927 \(id): its feet at least \(gap) m in the ground, the ground at most \(buried) m over its floor")
            if landmark.sink > 0 {
                XCTAssertGreaterThan(gap, 0.2, "\(id): in the air")
                XCTAssertLessThan(buried, 1.2, "\(id): its floor in the ground")
            } else {
                XCTAssertEqual(gap, 0, accuracy: 0.05, id)
                XCTAssertEqual(buried, 0, accuracy: 0.05, id)
            }
        }
    }

    /// No building the game still draws and no street's roadway under
    /// anything of theirs, their own outlines not drawn again and nothing
    /// else taken from beside them: before the temple's gate the five
    /// houses on Chengdu Road stay, its library (OpenStreetMap way
    /// 527996178) among them.
    func testOnTheMap() throws {
        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        for item in Self.all {
            let landmark = item.landmark, id = landmark.id
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude, longitude: landmark.longitude, half: 200)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(id), id)
            let points = [true, false].flatMap { landmark.model(full: $0).vertices }.map { (x: $0.x, y: $0.y) }
            builder.target = .near

            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            XCTAssertFalse(map.groundRoads.isEmpty, id)
            for road in map.groundRoads {
                let half = road.kind.width(ramp: road.isRamp) / 2
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let from = Map3DPoint(Float(a.x), 0, Float(a.z)), to = Map3DPoint(Float(b.x), 0, Float(b.z))
                    let least = points.map { Map3DScene.Builder.distance(Map3DPoint($0.x, 0, -$0.y), from, to) }.min() ?? 0
                    XCTAssertGreaterThan(least, half, "\(id): on a \(road.kind) road")
                }
            }

            let placed = Self.triangles(builder)
            var gone: [Map3DPoint] = [], stays: [Map3DPoint] = []
            for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
                let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
                guard hypot(middle.x, middle.z) < 120 else { continue }
                // Drawn by the scene itself, one at a time.
                var alone = builder
                alone.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
                guard Self.triangles(alone) > placed else {
                    gone.append(middle)
                    continue
                }
                stays.append(middle)
                let corners = ring.map { (x: $0.x, y: -$0.z) }
                XCTAssertFalse(points.contains { Self.inside($0, corners) }, "\(id): in the building at \(middle.x), \(-middle.z)")
            }
            print("DECISION-1927 \(id): not drawn \(gone.map { "\($0.x) \(-$0.z)" }), \(stays.count) drawn within 120 m")
            XCTAssertEqual(gone.count, 1, "\(id): its own outline and no other")
            XCTAssertFalse(stays.isEmpty, "\(id): its neighbours")
            for spot in landmark.keeps {
                XCTAssertTrue(stays.contains { hypot($0.x - spot.east, -$0.z - spot.north) < 1.5 }, "\(id): the house at \(spot)")
            }
        }
        XCTAssertEqual(Self.temple.landmark.keeps.count, 5)
    }

    private static func triangles(_ builder: Map3DScene.Builder) -> Int {
        builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }
    }

    private static func inside(_ p: (x: Float, y: Float), _ ring: [(x: Float, y: Float)]) -> Bool {
        var odd = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
            if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { odd.toggle() }
        }
        return odd
    }
}
