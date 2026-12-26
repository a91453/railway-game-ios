@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2171: a terrace of fewer than three corners, or a landmark's
/// outline of so few, covers no ground. It is left out of the plan of the
/// cuts and walls, and never brings the 3D map down.
final class Map3DLandmarkTerraceGuardTests: XCTestCase {
    private typealias Corner = (x: Float, y: Float, z: Float)

    /// None, one and two corners.
    private static let degenerate: [[Corner]] = [[], [(3, 4, 5)], [(-20, 0, 1), (20, 0, 1)]]
    private static let square: [Corner] = [(-10, -10, 0), (10, -10, 0), (10, 10, 0), (-10, 10, 0)]

    private func landmark(_ terraces: [Map3DLandmarkTerrace], body: [(x: Float, y: Float)]? = nil) -> Map3DLandmarkRegistration {
        Map3DLandmarkRegistration(id: "test", map: "taiwan", latitude: 25.05, longitude: 121.5, sink: 3, palette: [], encoded: [:],
                                  body: body, size: (30, 30, 10), terraces: terraces)
    }

    private func builder(at landmark: Map3DLandmarkRegistration) throws -> (builder: Map3DScene.Builder, world: GameWorld, frame: RealWorldFrame) {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: landmark.latitude, longitudeDegrees: landmark.longitude))
        let world = GameWorld.newGame(anchor: anchor), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let half = 200 * Double(WorldCoordinate.unitsPerMetre)
        let builder = Map3DScene.Builder(
            originX: at.x, originY: at.y, region: WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half),
            world: world, heights: nil
        )
        return (builder, world, frame)
    }

    func testARingWithoutThreeCornersIsNoGround() {
        for ring in Self.degenerate {
            let terrace = Map3DLandmarkTerrace(ring)
            XCTAssertFalse(terrace.isArea)
            for (x, y) in [(Float(0), Float(0)), (3, 4), (-20, 0), (500, 500)] {
                XCTAssertFalse(terrace.holds(x: x, y: y), "\(ring) holds \(x), \(y)")
                XCTAssertEqual(terrace.floor(x: x, y: y), ring.first?.z ?? 0)
            }
        }
        let square = Map3DLandmarkTerrace(Self.square)
        XCTAssertTrue(square.isArea)
        XCTAssertTrue(square.holds(x: 0, y: 0))
        XCTAssertFalse(square.holds(x: 11, y: 0))
        // Three corners in one line: an area of nothing, its first height.
        let flat = Map3DLandmarkTerrace([(0, 0, 2), (5, 0, 2), (10, 0, 2)])
        XCTAssertEqual(flat.floor(x: 5, y: 0), 2)
    }

    /// Beside whole terraces the degenerate ones change nothing that is
    /// planned; alone they cut nothing.
    func testTheyChangeNothingThatIsPlanned() throws {
        let pond: [Corner] = [(12, -10, -1), (20, -10, -1), (20, 10, -1), (12, 10, -1)]
        let bank: [Corner] = [(-24, -10, 1), (-12, -10, 0), (-12, 10, 0), (-24, 10, 1)]
        let whole: [Map3DLandmarkTerrace] = [.init(Self.square), .init(pond, surface: .water), .init(bank, surface: .bank)]
        let empty: [Map3DLandmarkTerrace] = Self.degenerate.flatMap { ring in
            [nil, .water, .stone, .islet, .bank, .stream].map { .init(ring, open: [0], surface: $0) }
        }
        func planned(_ terraces: [Map3DLandmarkTerrace]) throws -> (state: Map3DScene.Builder.LandmarkTerraceState, cells: Set<Map3DScene.ChunkKey>) {
            let landmark = landmark(terraces)
            var (builder, world, frame) = try builder(at: landmark)
            builder.planLandmarkTerraces(world.railwaySnapshot(), frame: frame, of: [landmark])
            builder.seatPropsOnTerraceBeds()
            builder.addTerraceBeds()
            return (builder.state.terraces, builder.terracedCells(frame: frame, of: [landmark]))
        }
        let plain = try planned(whole), mixed = try planned(empty + whole + empty)
        XCTAssertFalse(plain.state.cuts.isEmpty)
        XCTAssertFalse(plain.state.beds.isEmpty)
        XCTAssertFalse(try XCTUnwrap(plain.state.walls["test"]).vertices.isEmpty)
        XCTAssertFalse(plain.cells.isEmpty)
        XCTAssertEqual(mixed.cells, plain.cells)
        XCTAssertEqual(mixed.state.stands, plain.state.stands)
        XCTAssertEqual(mixed.state.ponds, plain.state.ponds)
        XCTAssertEqual(mixed.state.cuts.pieces.map(\.ring), plain.state.cuts.pieces.map(\.ring))
        XCTAssertEqual(mixed.state.beds.map(\.ring), plain.state.beds.map(\.ring))
        XCTAssertEqual(mixed.state.walls["test"]?.vertices, plain.state.walls["test"]?.vertices)
        XCTAssertEqual(mixed.state.walls["test"]?.indices, plain.state.walls["test"]?.indices)

        let alone = try planned(empty)
        XCTAssertTrue(alone.state.cuts.isEmpty)
        XCTAssertTrue(alone.state.beds.isEmpty)
        XCTAssertTrue(alone.state.ponds.isEmpty)
        XCTAssertTrue(alone.cells.isEmpty)
    }

    /// An outline of fewer than three corners is taken as none: the box
    /// round the landmark is asked about instead.
    func testAnOutlineWithoutThreeCornersIsTheBox() throws {
        for (dx, inTheBox) in [(Int64(0), true), (60, false)] {
            let outline = landmark([])
            var (builder, world, frame) = try builder(at: outline)
            let at = frame.worldPosition(latitude: outline.latitude, longitude: outline.longitude), metre = WorldCoordinate.unitsPerMetre
            let x = Int64(at.x) + dx * metre, y = Int64(at.y)
            // From abreast of its middle.
            let south = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
            let north = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y + 40 * metre))
            try world.buildTrackEdge(from: south, to: north)
            builder = try self.builder(at: outline).builder
            let centre = builder.point(x: at.x, y: at.y, height: 0), snapshot = world.railwaySnapshot()
            for body in [nil, [], [(1, 1)], [(-15, 0), (15, 0)]] as [[(x: Float, y: Float)]?] {
                XCTAssertEqual(builder.isClearOfTrack(landmark([], body: body), centre: centre, snapshot: snapshot), !inTheBox, "\(body?.count ?? -1)")
            }
        }
    }

    /// Decision 2231: a body of more than four corners is asked about as it
    /// bends: track in the notch of an L leaves it standing, track through
    /// either arm, or within 4 m of one, does not; track through the middle
    /// of the box round it is in neither.
    func testABentOutlineIsAskedAboutAsItBends() throws {
        let body: [(x: Float, y: Float)] = [(-60, 60), (-30, 60), (-30, -30), (60, -30), (60, -60), (-60, -60)]
        // Metres east and north of its middle, the track 20 m to the south.
        for (east, north, clear) in [(Int64(10), Int64(40), true), (0, 10, true), (-45, 40, false), (30, -35, false), (-27, 40, false), (-20, 40, true)] {
            let outline = landmark([], body: body)
            var (builder, world, frame) = try builder(at: outline)
            let at = frame.worldPosition(latitude: outline.latitude, longitude: outline.longitude), metre = WorldCoordinate.unitsPerMetre
            let x = Int64(at.x) + east * metre, y = Int64(at.y) - north * metre
            let from = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: x, y: y + 20 * metre))
            try world.buildTrackEdge(from: from, to: to)
            builder = try self.builder(at: outline).builder
            let centre = builder.point(x: at.x, y: at.y, height: 0)
            XCTAssertEqual(builder.isClearOfTrack(outline, centre: centre, snapshot: world.railwaySnapshot()), clear, "\(east) \(north)")
        }
    }

    /// A pond of no ground sinks no lake.
    func testAPondWithoutThreeCornersSinksNoLake() {
        let shore = [(-50.0, -50.0), (50, -50), (50, 50), (-50, 50)].map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }
        var map = Map3DBaseMap()
        map.areas = [.init(cover: .water, rings: [shore], bounds: .init(minX: -50, minZ: -50, maxX: 50, maxZ: 50), isLake: true)]
        XCTAssertTrue(map.sinkingLakes(in: [[], [shore[0]], [shore[0], shore[2]]]).areas[0].isLake)
        XCTAssertFalse(map.sinkingLakes(in: [[], shore]).areas[0].isLake)
    }
}
